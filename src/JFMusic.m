// Music: the playback engine (keeps playing while you browse), the album /
// playlist track list, the Now Playing screen and the music library menu.
//
// Songs are asked for with the same PlaybackInfo call as video. MP3, AAC, ALAC
// and WAV are streamed as-is; anything else (FLAC, Opus, Vorbis…) is converted
// by the server to AAC over HLS, which iOS 8's AVPlayer plays.

#import "JF.h"

NSString *const JFMusicChanged = @"JFMusicChanged";
static void *kJFMusicCtx = &kJFMusicCtx;

#define JF_TRACK_FIELDS @"PrimaryImageAspectRatio,ParentId"

static NSArray *JFItemsOf(id json) {
    NSArray *a = [json isKindOfClass:[NSDictionary class]] ? json[@"Items"] : json;
    return [a isKindOfClass:[NSArray class]] ? a : nil;
}

// ---- engine ------------------------------------------------------------------
@implementation JFMusic {
    NSArray *_original;              // the queue in its unshuffled order
    NSMutableArray *_queue;
    NSInteger _index;
    BOOL _active, _paused, _started, _ended, _forceTranscode, _retried;
    AVPlayer *_player;
    AVPlayerItem *_playerItem;
    BOOL _observing;
    NSString *_playSessionId, *_mediaSourceId, *_playMethod;
    NSUInteger _gen, _failures;
    NSTimer *_tick;
    NSTimeInterval _lastReport, _lastActivity, _lastMoved;
    double _lastPos, _duration;
    BOOL _seekPending;
    double _seekTarget;
}

+ (JFMusic *)shared {
    static JFMusic *m; static dispatch_once_t once;
    dispatch_once(&once, ^{ m = [[JFMusic alloc] init]; });
    return m;
}

- (NSArray *)queue { return [_queue copy] ?: @[]; }
- (NSInteger)index { return _index; }
- (BOOL)active { return _active; }
- (BOOL)paused { return _paused; }
- (double)duration { return _duration; }
- (NSDictionary *)current { return _active && _index >= 0 && _index < (NSInteger)_queue.count ? _queue[_index] : nil; }

- (BOOL)loading {
    if (!_active) return NO;
    if (!_started || _seekPending) return YES;
    return !_paused && _player.rate == 0 && !_playerItem.playbackLikelyToKeepUp;
}

- (double)position {
    if (_seekPending) return _seekTarget;
    if (!_player || !_started) return 0;
    double t = CMTimeGetSeconds(_player.currentTime);
    return isfinite(t) ? MAX(0, t) : 0;
}

- (void)jfChanged {
    [[NSNotificationCenter defaultCenter] postNotificationName:JFMusicChanged object:self];
}

// ---- queue ----
- (void)play:(NSArray *)items index:(NSInteger)index shuffle:(BOOL)shuffle {
    NSDictionary *first = index >= 0 && index < (NSInteger)items.count ? items[index] : nil;
    NSMutableArray *list = [NSMutableArray array];
    for (id it in items)       // playlists can mix in videos; skip them
        if ([it isKindOfClass:[NSDictionary class]] && [JFItemType(it) isEqualToString:@"Audio"]) [list addObject:it];
    if (!list.count) return;
    JFClearLastVideo();        // music takes over the Home now-playing bar
    [self jfStopRemote];
    _error = nil;
    _original = [list copy];
    _queue = list;
    NSUInteger start = first ? [list indexOfObjectIdenticalTo:first] : NSNotFound;
    _index = start == NSNotFound ? 0 : start;
    _shuffle = shuffle;
    if (shuffle) [self jfShuffleKeepingCurrent:first != nil];
    _failures = 0;
    [self jfStartTrack];
}

- (void)jfShuffleKeepingCurrent:(BOOL)keep {
    NSDictionary *cur = keep && _index < (NSInteger)_queue.count ? _queue[_index] : nil;
    NSMutableArray *rest = [_original mutableCopy];
    if (cur) [rest removeObjectIdenticalTo:cur];
    for (NSUInteger i = rest.count; i > 1; i--)
        [rest exchangeObjectAtIndex:i - 1 withObjectAtIndex:arc4random_uniform((u_int32_t)i)];
    if (cur) [rest insertObject:cur atIndex:0];
    _queue = rest;
    _index = 0;
}

- (void)setShuffle:(BOOL)on {
    if (on == _shuffle) return;
    _shuffle = on;
    if (!_queue.count) return;
    if (on) [self jfShuffleKeepingCurrent:YES];
    else {
        NSDictionary *cur = _queue[_index];
        _queue = [_original mutableCopy];
        NSUInteger i = [_queue indexOfObjectIdenticalTo:cur];
        _index = i == NSNotFound ? 0 : i;
    }
    [self jfChanged];
}

- (void)setRepeat:(JFRepeat)repeat { _repeat = repeat; [self jfChanged]; }

- (void)next {
    if (!_active) return;
    if (_index + 1 < (NSInteger)_queue.count) _index++;
    else if (_repeat == JFRepeatAll) _index = 0;
    else return;
    [self jfStopRemote];
    [self jfStartTrack];
}

- (void)previous {
    if (!_active) return;
    if (self.position > 3 || (_index == 0 && _repeat != JFRepeatAll)) { [self seekTo:0]; return; }
    _index = _index > 0 ? _index - 1 : (NSInteger)_queue.count - 1;
    [self jfStopRemote];
    [self jfStartTrack];
}

- (void)jumpTo:(NSInteger)index {
    if (!_active || index < 0 || index >= (NSInteger)_queue.count) return;
    _index = index;
    [self jfStopRemote];
    [self jfStartTrack];
}

// What happens when a song finishes by itself.
- (void)jfAdvance {
    [self jfStopRemote];
    if (_repeat == JFRepeatOne) { [self jfStartTrack]; return; }
    if (_index + 1 < (NSInteger)_queue.count) { _index++; [self jfStartTrack]; return; }
    if (_repeat == JFRepeatAll) {
        if (_shuffle) [self jfShuffleKeepingCurrent:NO];
        _index = 0;
        [self jfStartTrack];
        return;
    }
    [self stop];
}

- (void)stop {
    if (!_active && !_player) return;
    _gen++;
    [self jfStopRemote];
    [self jfTeardown];
    _active = NO; _paused = NO; _started = NO; _seekPending = NO;
    _queue = nil; _original = nil; _index = 0;
    [_tick invalidate]; _tick = nil;
    [[AVAudioSession sharedInstance] setActive:NO withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation error:NULL];
    JFLog(@"music stopped");
    [self jfChanged];
}

// ---- transport ----
- (void)togglePause {
    if (!_player || !_started) return;
    _paused = !_paused;
    if (_paused) [_player pause]; else [_player play];
    [self jfReport:@"Progress"];
    [self jfChanged];
}

- (void)seekTo:(double)seconds {
    if (!_player || !_started) return;
    double target = MAX(0, _duration > 0 ? MIN(seconds, _duration - 1) : seconds);
    _seekPending = YES; _seekTarget = target;
    NSUInteger gen = _gen;
    [_player seekToTime:CMTimeMakeWithSeconds(target, 600) completionHandler:^(BOOL finished) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (gen != self->_gen || self->_seekTarget != target) return;   // superseded
            self->_seekPending = NO;
            self->_lastMoved = [NSDate timeIntervalSinceReferenceDate];
            if (!self->_paused) [self->_player play];
            [self jfReport:@"Progress"];
        });
    }];
}

// ---- stream setup ----
- (void)jfStartTrack {
    _retried = NO; _forceTranscode = NO;
    [self jfOpen];
}

- (void)jfOpen {
    NSUInteger gen = ++_gen;
    NSDictionary *item = _queue[_index];
    JFAPI *api = [JFAPI shared];
    [self jfTeardown];
    if (!_active) {
        NSError *e = nil;
        [[AVAudioSession sharedInstance] setCategory:AVAudioSessionCategoryPlayback error:&e];
        [[AVAudioSession sharedInstance] setActive:YES error:&e];
    }
    _active = YES; _started = NO; _ended = NO; _paused = NO; _seekPending = NO; _error = nil;
    _duration = [item[@"RunTimeTicks"] doubleValue] / 1e7;
    _lastPos = 0; _lastMoved = [NSDate timeIntervalSinceReferenceDate];
    if (!_tick) _tick = [NSTimer scheduledTimerWithTimeInterval:1 target:self selector:@selector(jfTick) userInfo:nil repeats:YES];
    [self jfChanged];

    BOOL direct = api.directPlay && !_forceTranscode;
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
        if (gen != self->_gen) return;
        NSArray *sources = [json isKindOfClass:[NSDictionary class]] ? json[@"MediaSources"] : nil;
        if (![sources isKindOfClass:[NSArray class]] || !sources.count) {
            NSString *code = [json isKindOfClass:[NSDictionary class]] ? JFStr(json[@"ErrorCode"]) : @"";
            [self jfTrackFailed:code.length ? [@"The server can't play this song: " stringByAppendingString:code] : JFErrorText(error)];
            return;
        }
        NSDictionary *src = sources[0];
        self->_playSessionId = JFStr(json[@"PlaySessionId"]);
        self->_mediaSourceId = JFStr(src[@"Id"]);
        if ([src[@"RunTimeTicks"] doubleValue] > 0) self->_duration = [src[@"RunTimeTicks"] doubleValue] / 1e7;
        NSString *url = nil, *transcode = JFStr(src[@"TranscodingUrl"]);
        if (direct && [src[@"SupportsDirectPlay"] boolValue]) {
            NSString *container = [[JFStr(src[@"Container"]) componentsSeparatedByString:@","] firstObject];
            url = [api urlFor:[NSString stringWithFormat:@"/Audio/%@/stream.%@", iid, container.length ? container : @"mp3"]
                       params:@{@"static": @"true", @"mediaSourceId": self->_mediaSourceId, @"api_key": api.token ?: @"",
                                @"deviceId": api.deviceId, @"playSessionId": self->_playSessionId}];
            self->_playMethod = @"DirectPlay";
        } else if (transcode.length) {
            // Same as video: the media playlist, not the master one iOS 8 is picky about.
            url = [[api.baseURL stringByAppendingString:transcode] stringByReplacingOccurrencesOfString:@"/master.m3u8"
                                                                                              withString:@"/main.m3u8"];
            self->_playMethod = @"Transcode";
        }
        if (!url) { [self jfTrackFailed:@"The server didn't offer a stream this Apple TV can play."]; return; }
        JFLog(@"music: %@ via %@ %@", JFStr(self->_queue[self->_index][@"Name"]), self->_playMethod, [url componentsSeparatedByString:@"?"][0]);
        [self jfStartURL:[NSURL URLWithString:url]];
    }];
}

- (void)jfStartURL:(NSURL *)url {
    if (!url) { [self jfTrackFailed:@"Bad stream address."]; return; }
    _playerItem = [AVPlayerItem playerItemWithURL:url];
    [_playerItem addObserver:self forKeyPath:@"status" options:0 context:kJFMusicCtx];
    _observing = YES;
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(jfEnded:) name:AVPlayerItemDidPlayToEndTimeNotification object:_playerItem];
    [nc addObserver:self selector:@selector(jfItemFailed:) name:AVPlayerItemFailedToPlayToEndTimeNotification object:_playerItem];
    _player = [AVPlayer playerWithPlayerItem:_playerItem];
    _player.actionAtItemEnd = AVPlayerActionAtItemEndPause;
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context != kJFMusicCtx) { [super observeValueForKeyPath:keyPath ofObject:object change:change context:context]; return; }
    dispatch_async(dispatch_get_main_queue(), ^{
        if (object != self->_playerItem) return;
        if (self->_playerItem.status == AVPlayerItemStatusReadyToPlay && !self->_started) {
            self->_started = YES;
            self->_failures = 0;
            self->_error = nil;
            double d = CMTimeGetSeconds(self->_playerItem.duration);
            if (isfinite(d) && d > 1) self->_duration = d;
            [self->_player play];
            [self jfReport:@"Start"];
            [self jfChanged];
        } else if (self->_playerItem.status == AVPlayerItemStatusFailed) {
            [self jfPlaybackError:self->_playerItem.error];
        }
    });
}

- (void)jfItemFailed:(NSNotification *)n {
    NSError *e = n.userInfo[AVPlayerItemFailedToPlayToEndTimeErrorKey];
    id item = n.object;
    dispatch_async(dispatch_get_main_queue(), ^{ if (item == self->_playerItem) [self jfPlaybackError:e]; });
}

- (void)jfPlaybackError:(NSError *)error {
    JFLog(@"music playback error (%@): %@", _playMethod, error);
    // A file whose metadata looked compatible but isn't: let the server convert it.
    if (!_retried && ![_playMethod isEqualToString:@"Transcode"]) {
        _retried = YES; _forceTranscode = YES;
        [self jfStopRemote];
        [self jfOpen];
        return;
    }
    [self jfTrackFailed:error.localizedDescription ?: @"Playback failed."];
}

// Skip a song that won't play; give up after several in a row.
- (void)jfTrackFailed:(NSString *)message {
    JFLog(@"music: skipping track: %@", message);
    [self jfStopRemote];
    [self jfTeardown];
    _failures++;
    BOOL more = _index + 1 < (NSInteger)_queue.count || _repeat == JFRepeatAll;
    if (_failures >= MIN((NSUInteger)3, (NSUInteger)_queue.count) || !more) {
        _error = [message copy];       // set first: Now Playing reads it when stop notifies
        [self stop];
        return;
    }
    _index = (_index + 1) % (NSInteger)_queue.count;
    [self jfStartTrack];
    _error = [message copy];           // jfOpen cleared it; Now Playing says why a song was skipped
    [self jfChanged];
}

- (void)jfEnded:(NSNotification *)n {
    id item = n.object;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (item && item != self->_playerItem) return;
        if (!self->_active || !self->_started || self->_ended) return;
        self->_ended = YES;            // guards against a second end signal
        [self jfAdvance];
    });
}

- (void)jfTeardown {
    if (_observing) { [_playerItem removeObserver:self forKeyPath:@"status" context:kJFMusicCtx]; _observing = NO; }
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc removeObserver:self name:AVPlayerItemDidPlayToEndTimeNotification object:nil];
    [nc removeObserver:self name:AVPlayerItemFailedToPlayToEndTimeNotification object:nil];
    [_player pause];
    _player = nil; _playerItem = nil;
}

// ---- reporting ----
- (void)jfReport:(NSString *)kind {
    if (!_playSessionId.length || !_queue.count) return;
    _lastReport = [NSDate timeIntervalSinceReferenceDate];
    NSDictionary *b = @{
        @"ItemId": JFStr(_queue[_index][@"Id"]), @"MediaSourceId": _mediaSourceId ?: @"", @"PlaySessionId": _playSessionId,
        @"PositionTicks": @((long long)(self.position * 1e7)), @"IsPaused": @(_paused), @"IsMuted": @NO,
        @"CanSeek": @YES, @"PlayMethod": _playMethod ?: @"Transcode",
    };
    NSString *path = [kind isEqualToString:@"Start"] ? @"/Sessions/Playing"
                   : [kind isEqualToString:@"Stopped"] ? @"/Sessions/Playing/Stopped" : @"/Sessions/Playing/Progress";
    [[JFAPI shared] POST:path params:nil body:b done:nil];
}

// Tell the server the song is over (records the play, stops any conversion).
- (void)jfStopRemote {
    if (!_playSessionId.length) return;
    JFAPI *api = [JFAPI shared];
    [self jfReport:@"Stopped"];
    if (![_playMethod isEqualToString:@"DirectPlay"])
        [api DELETE:@"/Videos/ActiveEncodings" params:@{@"deviceId": api.deviceId, @"playSessionId": _playSessionId} done:nil];
    _playSessionId = nil;
}

- (void)jfTick {
    if (!_active || !_player || !_started || _paused || _ended) return;
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (now - _lastReport > 10) [self jfReport:@"Progress"];
    if (now - _lastActivity > 20) {        // don't let the box go to sleep mid-album
        _lastActivity = now;
        @try { [BRC(BRBackgroundTaskManager) holdOffBackgroundTasks]; } @catch (NSException *e) {}
    }
    if (_seekPending) { _lastMoved = now; return; }
    // iOS 8's AVPlayer doesn't resume by itself after a stall.
    if (_player.rate == 0 && (_playerItem.playbackLikelyToKeepUp || _playerItem.playbackBufferFull)) [_player play];
    // Converted streams can end a little short of the advertised length, so the
    // end notification never arrives. A stall right at the end is the end.
    double pos = self.position;
    if (fabs(pos - _lastPos) > 0.05) { _lastPos = pos; _lastMoved = now; }
    else if (_duration > 0 && _duration - pos < 6 && now - _lastMoved > 3) {
        JFLog(@"music: stream stopped %.1fs before its end; treating as finished", _duration - pos);
        [self jfEnded:nil];
    }
}

@end

// ---- track list ----------------------------------------------------------------
@implementation JFTracks {
    NSDictionary *_parent;
    BOOL _playlist;
    NSArray *_tracks, *_actions;
    UIImageView *_backdrop, *_art;
    UILabel *_header, *_artist, *_meta;
    JFRows *_rows;
}

- (instancetype)initWithParent:(NSDictionary *)parent {
    if ((self = [super init])) {
        _parent = parent;
        _playlist = [JFItemType(parent) isEqualToString:@"Playlist"];
        _actions = _playlist ? @[@"play", @"shuffle"] : @[@"play", @"shuffle", @"mix"];
    }
    return self;
}

- (void)jfBuild {
    CGSize s = self.jfRoot.bounds.size;
    _backdrop = [[UIImageView alloc] initWithFrame:self.jfRoot.bounds];
    _backdrop.contentMode = UIViewContentModeScaleAspectFill;
    _backdrop.clipsToBounds = YES;
    [self.jfRoot addSubview:_backdrop];
    UIView *dim = [[UIView alloc] initWithFrame:self.jfRoot.bounds];
    dim.backgroundColor = [JFColorBG colorWithAlphaComponent:0.88];
    [self.jfRoot addSubview:dim];
    [JFImages load:JFBackdropURL(_parent) ?: JFImageURL(_parent, JFTileSquare, JFP(360)) into:_backdrop];

    _header = JFLabel(JFLightFont(34), JFColorText, 1);
    _header.text = JFStr(_parent[@"Name"]);
    _header.frame = CGRectMake(JFP(60), JFP(34), s.width - JFP(120), JFP(44));
    [self.jfRoot addSubview:_header];

    CGFloat lw = JFP(360), x = JFP(60), y = JFP(110);
    _art = [[UIImageView alloc] initWithFrame:CGRectMake(x, y, lw, lw)];
    _art.contentMode = UIViewContentModeScaleAspectFill;
    _art.clipsToBounds = YES;
    _art.backgroundColor = JFColorCard;
    _art.layer.cornerRadius = JFP(4);
    [self.jfRoot addSubview:_art];
    [JFImages load:JFImageURL(_parent, JFTileSquare, lw) into:_art];
    y += lw + JFP(20);
    _artist = JFLabel(JFBoldFont(22), JFColorText, 2);
    _artist.frame = CGRectMake(x, y, lw, JFP(56));
    [self.jfRoot addSubview:_artist];
    _meta = JFLabel(JFFont(17), JFColorDim, 2);
    [self.jfRoot addSubview:_meta];
    [self jfRenderInfo];

    _rows = [[JFRows alloc] initWithFrame:CGRectMake(x + lw + JFP(50), JFP(104), s.width - lw - JFP(170), s.height - JFP(140))];
    [self.jfRoot addSubview:_rows];
}

- (void)jfRenderInfo {
    CGFloat x = _artist.frame.origin.x, w = _artist.frame.size.width, y = _artist.frame.origin.y;
    _artist.text = _playlist ? @"Playlist" : JFStr(_parent[@"AlbumArtist"]);
    CGFloat ah = _artist.text.length ? [_artist sizeThatFits:CGSizeMake(w, JFP(56))].height : 0;
    _artist.frame = CGRectMake(x, y, w, ah);
    NSMutableArray *parts = [NSMutableArray array];
    if (!_playlist && _parent[@"ProductionYear"]) [parts addObject:JFStr(_parent[@"ProductionYear"])];
    if (_tracks) {
        double total = 0;
        for (NSDictionary *t in _tracks) total += [t[@"RunTimeTicks"] doubleValue] / 1e7;
        [parts addObject:[NSString stringWithFormat:@"%lu song%@", (unsigned long)_tracks.count, _tracks.count == 1 ? @"" : @"s"]];
        if (total > 0) [parts addObject:JFDuration(total)];
    }
    _meta.text = [parts componentsJoinedByString:@"  ·  "];
    _meta.frame = CGRectMake(x, y + ah + (ah ? JFP(6) : 0), w, JFP(48));
}

- (void)jfAppear:(BOOL)first {
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(jfRenderRows) name:JFMusicChanged object:nil];
    if (first) [self jfLoad]; else [self jfRenderRows];
}

- (void)jfDisappear:(BOOL)final {
    [[NSNotificationCenter defaultCenter] removeObserver:self name:JFMusicChanged object:nil];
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
    [self jfBusy:YES];
    [api GET:path params:params done:^(id json, NSError *error) {
        [self jfBusy:NO];
        NSArray *arr = JFItemsOf(json);
        if (!arr) { [self jfNotice:[NSString stringWithFormat:@"Could not load.\n%@", JFErrorText(error)]]; return; }
        NSMutableArray *songs = [NSMutableArray array];
        for (NSDictionary *it in arr) if ([JFItemType(it) isEqualToString:@"Audio"]) [songs addObject:it];
        if (!songs.count && arr.count && self->_playlist) {
            // A video playlist: show it the way other folders are shown.
            JFGrid *g = [[JFGrid alloc] initWithTitle:JFStr(self->_parent[@"Name"]) path:@"/Items"
                                               params:@{@"userId": api.userId, @"ParentId": iid, @"Fields": @"PrimaryImageAspectRatio,Overview,ChildCount"}];
            if ([self jfAlive]) [[self stack] swapController:g];
            return;
        }
        self->_tracks = songs;
        if (!songs.count) { [self jfNotice:@"No songs here."]; return; }
        [self jfRenderInfo];
        [self jfRenderRows];
    }];
}

- (void)jfRenderRows {
    if (!_tracks.count) return;
    NSMutableArray *titles = [NSMutableArray array], *values = [NSMutableArray array];
    for (NSString *a in _actions) {
        [titles addObject:[a isEqualToString:@"play"] ? @"▶︎  Play" : [a isEqualToString:@"shuffle"] ? @"Shuffle" : @"Instant Mix"];
        [values addObject:@""];
    }
    BOOL discs = NO;
    NSMutableSet *seen = [NSMutableSet set];
    for (NSDictionary *t in _tracks) {
        if ([t[@"ParentIndexNumber"] integerValue] > 1) discs = YES;
        [seen addObject:[NSString stringWithFormat:@"%@-%@", t[@"ParentIndexNumber"], t[@"IndexNumber"]]];
    }
    // Badly tagged albums (every song "track 1") get numbered by position instead.
    BOOL tagged = seen.count == _tracks.count;
    NSString *albumArtist = JFStr(_parent[@"AlbumArtist"]);
    NSString *playing = JFStr([JFMusic shared].current[@"Id"]);
    for (NSUInteger i = 0; i < _tracks.count; i++) {
        NSDictionary *t = _tracks[i];
        NSString *num;
        if (_playlist || !tagged || !t[@"IndexNumber"]) num = [NSString stringWithFormat:@"%lu", (unsigned long)i + 1];
        else if (discs) num = [NSString stringWithFormat:@"%@-%02ld", t[@"ParentIndexNumber"] ?: @1, (long)[t[@"IndexNumber"] integerValue]];
        else num = JFStr(t[@"IndexNumber"]);
        NSString *title = [NSString stringWithFormat:@"%@.  %@", num, JFStr(t[@"Name"])];
        NSString *artist = JFArtists(t);
        if (artist.length && (_playlist || ![artist isEqualToString:albumArtist])) title = [title stringByAppendingFormat:@"  —  %@", artist];
        [titles addObject:title];
        double secs = [t[@"RunTimeTicks"] doubleValue] / 1e7;
        NSString *v = secs > 0 ? JFClock(secs) : @"";
        if (playing.length && [JFStr(t[@"Id"]) isEqualToString:playing]) v = [@"♪  " stringByAppendingString:v];
        [values addObject:v];
    }
    [_rows jfSetTitles:titles values:values];
}

- (void)jfPlay:(NSArray *)items index:(NSInteger)index shuffle:(BOOL)shuffle {
    [self jfPush:[[JFNowPlaying alloc] initWithItems:items index:index shuffle:shuffle]];
}

- (void)jfInstantMix {
    JFAPI *api = [JFAPI shared];
    [self jfBusy:YES];
    NSString *path = [NSString stringWithFormat:@"/Items/%@/InstantMix", JFStr(_parent[@"Id"])];
    [api GET:path params:@{@"userId": api.userId, @"Limit": @"100", @"Fields": JF_TRACK_FIELDS} done:^(id json, NSError *error) {
        [self jfBusy:NO];
        NSArray *arr = JFItemsOf(json);
        if (!arr.count) { [self jfToast:error ? JFErrorText(error) : @"The server couldn't make a mix from this."]; return; }
        if ([self jfAlive]) [self jfPlay:arr index:0 shuffle:NO];
    }];
}

- (BOOL)jfKey:(JFKey)key repeat:(BOOL)isRepeat {
    if (!_tracks.count) return NO;
    switch (key) {
        case JFKeyUp: [_rows jfMove:_rows.jfIndex - 1 animated:YES]; return YES;
        case JFKeyDown: [_rows jfMove:_rows.jfIndex + 1 animated:YES]; return YES;
        case JFKeySelect: case JFKeyPlayPause: {
            NSInteger i = _rows.jfIndex;
            if (i < (NSInteger)_actions.count) {
                NSString *a = _actions[i];
                if ([a isEqualToString:@"play"]) [self jfPlay:_tracks index:0 shuffle:NO];
                else if ([a isEqualToString:@"shuffle"]) [self jfPlay:_tracks index:-1 shuffle:YES];
                else [self jfInstantMix];
            } else {
                [self jfPlay:_tracks index:i - _actions.count shuffle:NO];
            }
            return YES;
        }
        default: return NO;
    }
}

@end

// ---- now playing ---------------------------------------------------------------
@implementation JFNowPlaying {
    NSArray *_items;
    NSInteger _start;
    BOOL _shuffle;
    UIImageView *_backdrop, *_art;
    UILabel *_title, *_artist, *_album, *_status, *_elapsed, *_remaining, *_next, *_hint;
    UIView *_barBack, *_barFill;
    NSTimer *_timer;
    NSString *_shownId, *_shownError;
    BOOL _hadTrack;
    // Left/Right: a tap changes song, holding seeks.
    JFKey _held;
    BOOL _holdSeeking;
    double _seekTarget;
    int _seekStreak;
}

- (instancetype)initWithItems:(NSArray *)items index:(NSInteger)index shuffle:(BOOL)shuffle {
    if ((self = [super init])) { _items = items; _start = index; _shuffle = shuffle; }
    return self;
}

- (void)jfBuild {
    CGSize s = self.jfRoot.bounds.size;
    _backdrop = [[UIImageView alloc] initWithFrame:self.jfRoot.bounds];
    _backdrop.contentMode = UIViewContentModeScaleAspectFill;
    _backdrop.clipsToBounds = YES;
    [self.jfRoot addSubview:_backdrop];
    UIView *dim = [[UIView alloc] initWithFrame:self.jfRoot.bounds];
    dim.backgroundColor = [JFColorBG colorWithAlphaComponent:0.86];
    [self.jfRoot addSubview:dim];

    CGFloat as = JFP(420), ax = JFP(100), ay = floor((s.height - as) / 2) - JFP(20);
    _art = [[UIImageView alloc] initWithFrame:CGRectMake(ax, ay, as, as)];
    _art.contentMode = UIViewContentModeScaleAspectFill;
    _art.clipsToBounds = YES;
    _art.backgroundColor = JFColorCard;
    _art.layer.cornerRadius = JFP(6);
    [self.jfRoot addSubview:_art];

    CGFloat x = ax + as + JFP(60), w = s.width - x - JFP(90);
    _status = JFLabel(JFFont(17), JFColorDim, 1);
    _status.frame = CGRectMake(x, ay + JFP(10), w, JFP(24));
    [self.jfRoot addSubview:_status];
    _title = JFLabel(JFLightFont(40), JFColorText, 2);
    [self.jfRoot addSubview:_title];
    _artist = JFLabel(JFFont(24), JFRGB(0xd8d8e0), 1);
    [self.jfRoot addSubview:_artist];
    _album = JFLabel(JFFont(20), JFColorDim, 1);
    [self.jfRoot addSubview:_album];

    CGFloat by = ay + as - JFP(70);
    _barBack = [[UIView alloc] initWithFrame:CGRectMake(x, by, w, JFP(6))];
    _barBack.backgroundColor = [[UIColor whiteColor] colorWithAlphaComponent:0.25];
    _barBack.layer.cornerRadius = JFP(3);
    [self.jfRoot addSubview:_barBack];
    _barFill = [[UIView alloc] initWithFrame:CGRectMake(x, by, 0, JFP(6))];
    _barFill.backgroundColor = JFColorAccent;
    _barFill.layer.cornerRadius = JFP(3);
    [self.jfRoot addSubview:_barFill];
    _elapsed = JFLabel(JFFont(18), JFColorText, 1);
    _elapsed.frame = CGRectMake(x, by + JFP(16), JFP(200), JFP(24));
    [self.jfRoot addSubview:_elapsed];
    _remaining = JFLabel(JFFont(18), JFColorText, 1);
    _remaining.textAlignment = NSTextAlignmentRight;
    _remaining.frame = CGRectMake(x + w - JFP(200), by + JFP(16), JFP(200), JFP(24));
    [self.jfRoot addSubview:_remaining];
    _next = JFLabel(JFFont(18), JFColorDim, 1);
    _next.frame = CGRectMake(x, ay + as + JFP(4), w, JFP(24));
    [self.jfRoot addSubview:_next];

    _hint = JFLabel(JFFont(15), JFColorDim, 1);
    _hint.textAlignment = NSTextAlignmentCenter;
    _hint.text = @"Select: Pause      ◀︎ ▶︎ Previous / Next (hold to seek)      ▼︎ Queue & Options      Menu: Back";
    _hint.frame = CGRectMake(JFP(60), s.height - JFP(50), s.width - JFP(120), JFP(20));
    [self.jfRoot addSubview:_hint];
}

- (void)jfAppear:(BOOL)first {
    if (first && _items.count) {
        [[JFMusic shared] play:_items index:_start shuffle:_shuffle];
        _items = nil;
    }
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(jfRender) name:JFMusicChanged object:nil];
    [_timer invalidate];
    _timer = [NSTimer scheduledTimerWithTimeInterval:0.5 target:self selector:@selector(jfProgress) userInfo:nil repeats:YES];
    [self jfRender];
}

- (void)jfDisappear:(BOOL)final {
    [[NSNotificationCenter defaultCenter] removeObserver:self name:JFMusicChanged object:nil];
    [_timer invalidate]; _timer = nil;
    _held = JFKeyNone; _holdSeeking = NO;
}

- (void)dealloc { [_timer invalidate]; }

- (void)jfRender {
    JFMusic *m = [JFMusic shared];
    NSDictionary *cur = m.current;
    if (!cur) {
        // The queue ran out or was stopped: go back, unless there's an error to read.
        if (_hadTrack && !m.error.length && [self jfAlive] && [[self stack] peekController] == self) {
            __weak JFNowPlaying *me = self;
            dispatch_async(dispatch_get_main_queue(), ^{ JFNowPlaying *np = me; if ([np jfAlive] && ![JFMusic shared].current) [np jfPop]; });
            return;
        }
        for (UIView *v in @[_art, _title, _artist, _album, _status, _barBack, _barFill, _elapsed, _remaining, _next, _hint]) v.hidden = YES;
        [self jfNotice:m.error.length ? [NSString stringWithFormat:@"Playback stopped.\n%@\n\nPress Menu to go back.", m.error]
                                      : @"Nothing is playing."];
        return;
    }
    _hadTrack = YES;
    [self jfNotice:nil];
    for (UIView *v in @[_art, _title, _artist, _album, _status, _barBack, _barFill, _elapsed, _remaining, _next, _hint]) v.hidden = NO;

    NSString *iid = JFStr(cur[@"Id"]);
    if (![iid isEqualToString:_shownId]) {
        _shownId = iid;
        _holdSeeking = NO;
        [JFImages load:JFImageURL(cur, JFTileSquare, _art.bounds.size.width) into:_art];
        [JFImages load:JFBackdropURL(cur) ?: JFImageURL(cur, JFTileSquare, _art.bounds.size.width) into:_backdrop];
        CGFloat x = _status.frame.origin.x, w = _status.frame.size.width, y = CGRectGetMaxY(_status.frame) + JFP(12);
        _title.text = JFStr(cur[@"Name"]);
        CGFloat th = [_title sizeThatFits:CGSizeMake(w, JFP(110))].height;
        _title.frame = CGRectMake(x, y, w, th); y += th + JFP(10);
        _artist.text = JFArtists(cur);
        _artist.frame = CGRectMake(x, y, w, JFP(30)); y += JFP(36);
        NSString *album = JFStr(cur[@"Album"]);
        if (album.length && cur[@"ProductionYear"]) album = [album stringByAppendingFormat:@"  ·  %@", cur[@"ProductionYear"]];
        _album.text = album;
        _album.frame = CGRectMake(x, y, w, JFP(26));
    }
    NSArray *q = m.queue;
    NSDictionary *up = m.index + 1 < (NSInteger)q.count ? q[m.index + 1] : (m.repeat == JFRepeatAll && q.count > 1 ? q[0] : nil);
    NSString *upArtist = up ? JFArtists(up) : @"";
    _next.text = up ? [NSString stringWithFormat:@"Up next:  %@%@", JFStr(up[@"Name"]), upArtist.length ? [@"  —  " stringByAppendingString:upArtist] : @""] : @"";
    if (m.error.length && ![m.error isEqualToString:_shownError])
        [self jfToast:[@"Skipped a song that wouldn't play: " stringByAppendingString:m.error]];
    _shownError = m.error;
    [self jfProgress];
}

- (void)jfProgress {
    JFMusic *m = [JFMusic shared];
    if (!m.current) return;
    double dur = m.duration, pos = _holdSeeking ? _seekTarget : m.position;
    double frac = dur > 0 ? MAX(0, MIN(1, pos / dur)) : 0;
    CGRect b = _barBack.frame;
    _barFill.frame = CGRectMake(b.origin.x, b.origin.y, b.size.width * frac, b.size.height);
    _elapsed.text = JFClock(pos);
    _remaining.text = dur > 0 ? [@"-" stringByAppendingString:JFClock(MAX(0, dur - pos))] : @"";
    NSMutableArray *st = [NSMutableArray array];
    [st addObject:[NSString stringWithFormat:@"%ld of %lu", (long)m.index + 1, (unsigned long)m.queue.count]];
    if (_holdSeeking) [st addObject:@"Seeking"];
    else if (m.loading) [st addObject:@"Loading…"];
    else if (m.paused) [st addObject:@"Paused"];
    if (m.shuffle) [st addObject:@"Shuffle"];
    if (m.repeat == JFRepeatAll) [st addObject:@"Repeat"];
    if (m.repeat == JFRepeatOne) [st addObject:@"Repeat One"];
    _status.text = [st componentsJoinedByString:@"   ·   "];
}

- (void)jfOptions {
    __weak JFNowPlaying *me = self;
    JFMenu *menu = [[JFMenu alloc] initWithTitle:@"Queue"];
    void (^back)(void) = ^{ JFNowPlaying *np = me; if (np) [[np stack] popToController:np]; };
    menu.jfItemsBlock = ^NSArray *{
        JFMusic *m = [JFMusic shared];
        NSMutableArray *items = [NSMutableArray array];
        [items addObject:[JFMenuItem title:@"Shuffle" value:m.shuffle ? @"On" : @"Off" action:^{
            m.shuffle = !m.shuffle;
        }]];
        NSString *rep = m.repeat == JFRepeatAll ? @"All" : m.repeat == JFRepeatOne ? @"One" : @"Off";
        [items addObject:[JFMenuItem title:@"Repeat" value:rep action:^{ m.repeat = (m.repeat + 1) % 3; }]];
        [items addObject:[JFMenuItem title:@"Stop Playback" value:@"" action:^{
            back();
            dispatch_async(dispatch_get_main_queue(), ^{ [m stop]; });
        }]];
        NSArray *q = m.queue;
        for (NSUInteger i = 0; i < q.count; i++) {
            NSString *artist = JFArtists(q[i]);
            NSString *t = artist.length ? [NSString stringWithFormat:@"%@  —  %@", JFStr(q[i][@"Name"]), artist] : JFStr(q[i][@"Name"]);
            [items addObject:[JFMenuItem title:t value:(NSInteger)i == m.index ? @"♪" : @""
                                        action:^{ back(); [m jumpTo:i]; }]];
        }
        return items;
    };
    menu.jfFocus = 3 + [JFMusic shared].index;    // start on the current song
    [self jfPush:menu];
}

- (BOOL)jfWantsRepeat:(JFKey)key { return key == JFKeyLeft || key == JFKeyRight; }

- (BOOL)jfKey:(JFKey)key repeat:(BOOL)isRepeat {
    JFMusic *m = [JFMusic shared];
    if (!m.current) return NO;                   // Menu pops
    switch (key) {
        case JFKeySelect: case JFKeyPlayPause: [m togglePause]; [self jfProgress]; return YES;
        case JFKeyLeft: case JFKeyRight: {
            if (!isRepeat) { _held = key; _holdSeeking = NO; _seekStreak = 0; return YES; }
            if (key != _held || m.duration <= 0 || m.loading) return YES;
            if (!_holdSeeking) { _holdSeeking = YES; _seekTarget = m.position; }
            _seekStreak++;
            double step = _seekStreak > 40 ? 10 : _seekStreak > 15 ? 5 : 2;
            _seekTarget = MAX(0, MIN(m.duration - 1, _seekTarget + (key == JFKeyLeft ? -step : step)));
            [self jfProgress];
            return YES;
        }
        case JFKeyFwd: [m next]; return YES;
        case JFKeyRew: [m previous]; return YES;
        case JFKeyDown: case JFKeySelectHold: [self jfOptions]; return YES;
        case JFKeyUp: return YES;
        default: return NO;
    }
}

- (void)jfKeyUp:(JFKey)key {
    if (key != _held || (key != JFKeyLeft && key != JFKeyRight)) return;
    _held = JFKeyNone;
    JFMusic *m = [JFMusic shared];
    if (_holdSeeking) { [m seekTo:_seekTarget]; _holdSeeking = NO; }
    else if (key == JFKeyLeft) [m previous];
    else [m next];
    [self jfProgress];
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
        if ([JFMusic shared].active)
            [items addObject:[JFMenuItem title:@"Now Playing" value:@"›" action:^{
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
