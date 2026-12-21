// Music: FRKit's audio queue (FRKAudioQueue) set up for Jellyfin, the album / playlist track list and the
// music library menu. The Now Playing screen is FRKit's FRKNowPlaying. The queue publishes itself to
// FRKMediaCenter, so other apps on the box can show and control it.
//
// Songs are asked for with the same PlaybackInfo call as video. MP3, AAC, ALAC
// and WAV are streamed as-is; anything else (FLAC, Opus, Vorbis…) is converted
// by the server to AAC over HLS, which iOS 8's AVPlayer plays.

#import "JF.h"

#define JF_TRACK_FIELDS @"PrimaryImageAspectRatio,ParentId"

static NSArray *JFItemsOf(id json) {
    NSArray *a = [json isKindOfClass:[NSDictionary class]] ? json[@"Items"] : json;
    return [a isKindOfClass:[NSArray class]] ? a : nil;
}

// ---- engine ------------------------------------------------------------------
// The server's play session for the song being played; reports go against it.
static NSString *sSessionId, *sSourceId, *sMethod;

static void JFMusicReport(FRKAudioQueue *q, NSString *path, NSDictionary *item) {
    NSDictionary *b = @{
        @"ItemId": JFStr(item[@"Id"]), @"MediaSourceId": sSourceId ?: @"", @"PlaySessionId": sSessionId,
        @"PositionTicks": @((long long)(q.position * 1e7)), @"IsPaused": @(q.paused), @"IsMuted": @NO,
        @"CanSeek": @YES, @"PlayMethod": sMethod ?: @"Transcode",
    };
    [[JFAPI shared] POST:path params:nil body:b done:nil];
}

// Attempt 0 lets the server choose direct play; a retry (the file looked compatible but wasn't) asks it to convert.
static void JFMusicResolve(FRKAudioQueue *q, NSDictionary *item, NSInteger attempt, FRKAudioResolved done) {
    JFAPI *api = [JFAPI shared];
    BOOL direct = api.directPlay && attempt == 0;
    NSMutableDictionary *profile = [[api deviceProfile] mutableCopy];
    if (!direct) profile[@"DirectPlayProfiles"] = @[];
    NSDictionary *body = @{
        @"UserId": api.userId ?: @"", @"DeviceProfile": profile, @"MaxStreamingBitrate": @(api.maxBitrate),
        @"StartTimeTicks": @0, @"EnableDirectPlay": @(direct), @"EnableDirectStream": @YES,
        @"EnableTranscoding": @YES, @"AllowAudioStreamCopy": @YES,
    };
    NSString *iid = JFStr(item[@"Id"]);
    [api POST:[NSString stringWithFormat:@"/Items/%@/PlaybackInfo", iid] params:@{@"userId": api.userId ?: @""} body:body
         done:^(id json, NSError *error) {
        NSArray *sources = [json isKindOfClass:[NSDictionary class]] ? json[@"MediaSources"] : nil;
        if (![sources isKindOfClass:[NSArray class]] || !sources.count) {
            NSString *code = [json isKindOfClass:[NSDictionary class]] ? JFStr(json[@"ErrorCode"]) : @"";
            done(nil, code.length ? [@"The server can't play this song: " stringByAppendingString:code] : JFErrorText(error), NO);
            return;
        }
        NSDictionary *src = sources[0];
        sSessionId = JFStr(json[@"PlaySessionId"]);
        sSourceId = JFStr(src[@"Id"]);
        NSString *url = nil, *transcode = JFStr(src[@"TranscodingUrl"]);
        if (direct && [src[@"SupportsDirectPlay"] boolValue]) {
            NSString *container = [[JFStr(src[@"Container"]) componentsSeparatedByString:@","] firstObject];
            url = [api urlFor:[NSString stringWithFormat:@"/Audio/%@/stream.%@", iid, container.length ? container : @"mp3"]
                       params:@{@"static": @"true", @"mediaSourceId": sSourceId, @"api_key": api.token ?: @"",
                                @"deviceId": api.deviceId, @"playSessionId": sSessionId}];
            sMethod = @"DirectPlay";
        } else if (transcode.length) {
            // Same as video: the media playlist, not the master one iOS 8 is picky about.
            url = [[api.baseURL stringByAppendingString:transcode] stringByReplacingOccurrencesOfString:@"/master.m3u8"
                                                                                              withString:@"/main.m3u8"];
            sMethod = @"Transcode";
        }
        if (!url) { done(nil, @"The server didn't offer a stream this Apple TV can play.", NO); return; }
        JFLog(@"music: %@ via %@ %@", JFStr(item[@"Name"]), sMethod, [url componentsSeparatedByString:@"?"][0]);
        done([NSURL URLWithString:url], nil, ![sMethod isEqualToString:@"Transcode"]);
    }];
}

__attribute__((constructor))
static void JFMusicSetup(void) {
    @autoreleasepool {
        FRKAudioQueue *q = [FRKAudioQueue shared];
        q.frkPrepare = ^NSArray *(NSArray *items) {
            NSMutableArray *list = [NSMutableArray array];
            for (id it in items)       // playlists can mix in videos; skip them
                if ([it isKindOfClass:[NSDictionary class]] && [JFItemType(it) isEqualToString:@"Audio"]) [list addObject:it];
            if (list.count) JFClearLastVideo();        // music takes over the Home now-playing bar
            return list;
        };
        q.frkResolver = ^(FRKAudioQueue *queue, id item, NSInteger attempt, FRKAudioResolved done) {
            JFMusicResolve(queue, item, attempt, done);
        };
        q.frkDescriber = ^FRKMediaInfo *(NSDictionary *item) {
            FRKMediaInfo *i = [[FRKMediaInfo alloc] init];
            i.title = JFStr(item[@"Name"]);
            i.artist = JFArtists(item);
            i.album = JFStr(item[@"Album"]);
            i.detail = item[@"ProductionYear"] ? JFStr(item[@"ProductionYear"]) : nil;
            i.artURL = JFImageURL(item, FRKTileSquare, FRKP(420));
            i.backdropURL = JFBackdropURL(item);
            i.duration = [item[@"RunTimeTicks"] doubleValue] / 1e7;
            return i;
        };
        q.frkOnEvent = ^(FRKAudioQueue *queue, FRKAudioEvent event, NSDictionary *item) {
            if (!sSessionId.length) return;
            if (event == FRKAudioStart) { JFMusicReport(queue, @"/Sessions/Playing", item); return; }
            if (event == FRKAudioProgress) { JFMusicReport(queue, @"/Sessions/Playing/Progress", item); return; }
            // Stop: the song is over. Records the play and stops any conversion.
            JFAPI *api = [JFAPI shared];
            JFMusicReport(queue, @"/Sessions/Playing/Stopped", item);
            if (![sMethod isEqualToString:@"DirectPlay"])
                [api DELETE:@"/Videos/ActiveEncodings" params:@{@"deviceId": api.deviceId, @"playSessionId": sSessionId} done:nil];
            sSessionId = nil;
        };
    }
}

// ---- track list ----------------------------------------------------------------
// Album or playlist: FRKMediaListScreen with the cover fixed on the left, Play / Shuffle / Instant Mix and
// the songs on the right.
@implementation JFTracks {
    NSDictionary *_parent;
    BOOL _playlist;
    NSArray *_tracks;
}

- (instancetype)initWithParent:(NSDictionary *)parent {
    if ((self = [super init])) {
        _parent = parent;
        _playlist = [JFItemType(parent) isEqualToString:@"Playlist"];
        self.frkTitle = JFStr(parent[@"Name"]);
        self.frkSideWidth = FRKP(360);
        self.frkBackdropDim = 0.88;
        self.frkBackdropURL = JFBackdropURL(parent) ?: JFImageURL(parent, FRKTileSquare, FRKP(360));
        [self jfRenderInfo];
    }
    return self;
}

- (void)jfRenderInfo {
    NSMutableArray *parts = [NSMutableArray array];
    if (!_playlist && _parent[@"ProductionYear"]) [parts addObject:JFStr(_parent[@"ProductionYear"])];
    if (_tracks) {
        double total = 0;
        for (NSDictionary *t in _tracks) total += [t[@"RunTimeTicks"] doubleValue] / 1e7;
        [parts addObject:[NSString stringWithFormat:@"%lu song%@", (unsigned long)_tracks.count, _tracks.count == 1 ? @"" : @"s"]];
        if (total > 0) [parts addObject:JFDuration(total)];
    }
    CGFloat side = FRKP(360);
    [self frkShowArt:JFImageURL(_parent, FRKTileSquare, side) size:CGSizeMake(side, side)
               title:_playlist ? @"Playlist" : JFStr(_parent[@"AlbumArtist"])
                meta:[parts componentsJoinedByString:@"  ·  "] body:nil];
}

- (void)frkAppear:(BOOL)first {
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(frkReload) name:FRKAudioQueueChanged object:nil];
    [super frkAppear:first];
    if (first) [self jfLoad];
}

- (void)frkDisappear:(BOOL)final {
    [[NSNotificationCenter defaultCenter] removeObserver:self name:FRKAudioQueueChanged object:nil];
    [super frkDisappear:final];
}

- (void)jfLoad {
    JFAPI *api = [JFAPI shared];
    NSString *iid = JFStr(_parent[@"Id"]), *path;
    NSDictionary *params;
    if (_playlist) {
        path = [NSString stringWithFormat:@"/Playlists/%@/Items", iid];
        params = @{@"userId": api.userId, @"Fields": JF_TRACK_FIELDS};
    } else {
        path = @"/Items";
        params = @{@"userId": api.userId, @"ParentId": iid, @"IncludeItemTypes": @"Audio", @"Recursive": @"true",
                   @"SortBy": @"ParentIndexNumber,IndexNumber,SortName", @"Fields": JF_TRACK_FIELDS};
    }
    [self frkBusy:YES];
    [api GET:path params:params done:^(id json, NSError *error) {
        [self frkBusy:NO];
        NSArray *arr = JFItemsOf(json);
        if (!arr) { [self frkNotice:[NSString stringWithFormat:@"Could not load.\n%@", JFErrorText(error)]]; return; }
        NSMutableArray *songs = [NSMutableArray array];
        for (NSDictionary *it in arr) if ([JFItemType(it) isEqualToString:@"Audio"]) [songs addObject:it];
        if (!songs.count && arr.count && self->_playlist) {
            // A video playlist: show it the way other folders are shown.
            JFGrid *g = [[JFGrid alloc] initWithTitle:JFStr(self->_parent[@"Name"]) path:@"/Items"
                                               params:@{@"userId": api.userId, @"ParentId": iid, @"Fields": @"PrimaryImageAspectRatio,Overview,ChildCount"}];
            if ([self frkAlive]) [[self stack] swapController:g];
            return;
        }
        self->_tracks = songs;
        if (!songs.count) { [self frkNotice:@"No songs here."]; return; }
        [self jfRenderInfo];
        [self frkReload];
    }];
}

- (NSArray *)frkItems {
    if (!_tracks.count) return @[];
    __weak JFTracks *me = self;
    NSArray *tracks = _tracks;
    NSMutableArray *items = [NSMutableArray array];
    [items addObject:[FRKListItem key:@"play" title:@"▶︎  Play" value:@"" action:^{ [me jfPlay:tracks index:0 shuffle:NO]; }]];
    [items addObject:[FRKListItem key:@"shuffle" title:@"Shuffle" value:@"" action:^{ [me jfPlay:tracks index:-1 shuffle:YES]; }]];
    if (!_playlist) [items addObject:[FRKListItem key:@"mix" title:@"Instant Mix" value:@"" action:^{ [me jfInstantMix]; }]];

    BOOL discs = NO;
    NSMutableSet *seen = [NSMutableSet set];
    for (NSDictionary *t in _tracks) {
        if ([t[@"ParentIndexNumber"] integerValue] > 1) discs = YES;
        [seen addObject:[NSString stringWithFormat:@"%@-%@", t[@"ParentIndexNumber"], t[@"IndexNumber"]]];
    }
    // Badly tagged albums (every song "track 1") get numbered by position instead.
    BOOL tagged = seen.count == _tracks.count;
    NSString *albumArtist = JFStr(_parent[@"AlbumArtist"]);
    NSString *playing = JFStr([FRKAudioQueue shared].current[@"Id"]);
    for (NSUInteger i = 0; i < _tracks.count; i++) {
        NSDictionary *t = _tracks[i];
        NSString *num;
        if (_playlist || !tagged || !t[@"IndexNumber"]) num = [NSString stringWithFormat:@"%lu", (unsigned long)i + 1];
        else if (discs) num = [NSString stringWithFormat:@"%@-%02ld", t[@"ParentIndexNumber"] ?: @1, (long)[t[@"IndexNumber"] integerValue]];
        else num = JFStr(t[@"IndexNumber"]);
        NSString *title = [NSString stringWithFormat:@"%@.  %@", num, JFStr(t[@"Name"])];
        NSString *artist = JFArtists(t);
        if (artist.length && (_playlist || ![artist isEqualToString:albumArtist])) title = [title stringByAppendingFormat:@"  —  %@", artist];
        double secs = [t[@"RunTimeTicks"] doubleValue] / 1e7;
        NSString *v = secs > 0 ? JFClock(secs) : @"";
        if (playing.length && [JFStr(t[@"Id"]) isEqualToString:playing]) v = [@"♪  " stringByAppendingString:v];
        // Keyed by position: a playlist can hold the same song twice.
        [items addObject:[FRKListItem key:[NSString stringWithFormat:@"t%lu", (unsigned long)i] title:title value:v
                                   action:^{ [me jfPlay:tracks index:i shuffle:NO]; }]];
    }
    return items;
}

// Selecting plays; the list is redrawn by the queue's change notice instead.
- (void)frkSelect:(FRKListItem *)item { if (item.action) item.action(); }
- (BOOL)frkPlayPause:(FRKListItem *)item { [self frkSelect:item]; return YES; }

- (void)jfPlay:(NSArray *)items index:(NSInteger)index shuffle:(BOOL)shuffle {
    if (items.count) [self frkPush:[[JFNowPlaying alloc] initWithItems:items index:index shuffle:shuffle]];
}

- (void)jfInstantMix {
    JFAPI *api = [JFAPI shared];
    [self frkBusy:YES];
    NSString *path = [NSString stringWithFormat:@"/Items/%@/InstantMix", JFStr(_parent[@"Id"])];
    [api GET:path params:@{@"userId": api.userId, @"Limit": @"100", @"Fields": JF_TRACK_FIELDS} done:^(id json, NSError *error) {
        [self frkBusy:NO];
        NSArray *arr = JFItemsOf(json);
        if (!arr.count) { [self frkToast:error ? JFErrorText(error) : @"The server couldn't make a mix from this."]; return; }
        if ([self frkAlive]) [self jfPlay:arr index:0 shuffle:NO];
    }];
}

@end

// ---- music library ---------------------------------------------------------------
static JFGrid *JFMusicGrid(NSString *title, NSString *path, NSDictionary *params, BOOL sortable) {
    JFGrid *g = [[JFGrid alloc] initWithTitle:title path:path params:params];
    g.jfTileStyle = JFTileSquare;
    g.jfMusic = YES;
    g.jfSortable = sortable;
    return g;
}

JFScreen *JFMusicLibraryScreen(NSDictionary *library) {
    NSString *lid = JFStr(library[@"Id"]), *name = JFStr(library[@"Name"]);
    JFMenu *menu = [[JFMenu alloc] initWithTitle:name.length ? name : @"Music"];
    __weak JFMenu *wm = menu;
    menu.jfItemsBlock = ^NSArray *{
        NSString *uid = [JFAPI shared].userId ?: @"";
        NSString *fields = @"PrimaryImageAspectRatio,ChildCount";
        NSMutableArray *items = [NSMutableArray array];
        // Our music, or else whatever another app is playing.
        FRKMediaSession *other = [JFMusic shared].active ? nil : [FRKMediaCenter current];
        if ([JFMusic shared].active || other)
            [items addObject:[JFMenuItem title:@"Now Playing" value:other ? other.name : @"›" action:^{
                [wm jfPush:[[JFNowPlaying alloc] initWithItems:nil index:0 shuffle:NO]];
            }]];
        [items addObject:[JFMenuItem title:@"Albums" value:@"›" action:^{
            [wm jfPush:JFMusicGrid(@"Albums", @"/Items", @{@"userId": uid, @"ParentId": lid, @"IncludeItemTypes": @"MusicAlbum",
                                                          @"Recursive": @"true", @"Fields": fields}, YES)];
        }]];
        [items addObject:[JFMenuItem title:@"Artists" value:@"›" action:^{
            [wm jfPush:JFMusicGrid(@"Artists", @"/Artists/AlbumArtists", @{@"userId": uid, @"ParentId": lid, @"Fields": fields}, NO)];
        }]];
        [items addObject:[JFMenuItem title:@"Genres" value:@"›" action:^{
            [wm jfPush:JFMusicGrid(@"Genres", @"/MusicGenres", @{@"userId": uid, @"ParentId": lid, @"Fields": fields}, NO)];
        }]];
        [items addObject:[JFMenuItem title:@"Playlists" value:@"›" action:^{
            [wm jfPush:JFMusicGrid(@"Playlists", @"/Items", @{@"userId": uid, @"IncludeItemTypes": @"Playlist",
                                                             @"Recursive": @"true", @"Fields": fields}, NO)];
        }]];
        [items addObject:[JFMenuItem title:@"Shuffle All" value:@"" action:^{
            JFMenu *m = wm; if (!m) return;
            [m jfBusy:YES];
            [[JFAPI shared] GET:@"/Items" params:@{@"userId": uid, @"ParentId": lid, @"IncludeItemTypes": @"Audio", @"Recursive": @"true",
                                                   @"SortBy": @"Random", @"Limit": @"300", @"Fields": JF_TRACK_FIELDS}
                           done:^(id json, NSError *error) {
                JFMenu *m2 = wm; if (!m2) return;
                [m2 jfBusy:NO];
                NSArray *songs = JFItemsOf(json);
                if (!songs.count) { [m2 jfToast:error ? JFErrorText(error) : @"No songs in this library."]; return; }
                if ([m2 jfAlive]) [m2 jfPush:[[JFNowPlaying alloc] initWithItems:songs index:0 shuffle:NO]];
            }];
        }]];
        return items;
    };
    return menu;
}
