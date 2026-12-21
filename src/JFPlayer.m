// Video player: FRKit's FRKPlayer (AVPlayer, so VideoToolbox hardware H.264 decode on the A5, plus the
// overlay, seeking and keys) with the Jellyfin parts added here: the server decides (from our device
// profile) whether the file is direct-played or transcoded/remuxed into HLS; playback is reported to it;
// the last video is remembered for Home; episodes roll into the next one.

#import "JF.h"

// ---- last video --------------------------------------------------------------
// One per profile, keyed by the profile's user Id: {userId: {item, position, ...}}.
// JSON rather than a plist: item dictionaries come from the server and can hold nulls.
#define JF_LAST_VIDEO @"/var/mobile/Library/Preferences/org.jellyfin.atv3.lastvideo.json"
NSString *const JFVideoChanged = @"JFVideoChanged";
static NSMutableDictionary *gJFLastVideos;

static NSMutableDictionary *JFLastVideos(void) {
    if (!gJFLastVideos) {
        gJFLastVideos = [NSMutableDictionary dictionary];
        NSData *d = [NSData dataWithContentsOfFile:JF_LAST_VIDEO];
        id j = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
        if ([j isKindOfClass:[NSDictionary class]] && [j[@"item"] isKindOfClass:[NSDictionary class]]) {
            if (JFStr(j[@"userId"]).length) gJFLastVideos[JFStr(j[@"userId"])] = j;   // the pre-profiles file: one video
        } else if ([j isKindOfClass:[NSDictionary class]]) {
            [j enumerateKeysAndObjectsUsingBlock:^(id k, id v, BOOL *stop) {
                if ([v isKindOfClass:[NSDictionary class]] && [v[@"item"] isKindOfClass:[NSDictionary class]]) gJFLastVideos[k] = v;
            }];
        }
    }
    return gJFLastVideos;
}

NSDictionary *JFLastVideo(void) {
    NSString *uid = [JFAPI shared].userId;
    return uid.length ? JFLastVideos()[uid] : nil;
}

static void JFStoreLastVideo(NSDictionary *v) {
    NSString *uid = [JFAPI shared].userId;
    if (!uid.length) return;
    NSMutableDictionary *all = JFLastVideos();
    NSDictionary *old = all[uid];
    BOOL changed = !!v != !!old || ![JFStr(v[@"item"][@"Id"]) isEqualToString:JFStr(old[@"item"][@"Id"])];
    if (v) all[uid] = v; else [all removeObjectForKey:uid];
    // Drop videos of profiles that no longer exist.
    NSMutableSet *keep = [NSMutableSet setWithArray:[[JFAccounts shared].all valueForKey:@"key"]];
    [keep addObject:uid];
    for (NSString *k in all.allKeys) if (![keep containsObject:k]) [all removeObjectForKey:k];
    if (all.count) {
        NSData *d = [NSJSONSerialization dataWithJSONObject:all options:0 error:nil];
        if (![d writeToFile:JF_LAST_VIDEO atomically:YES]) JFLog(@"could not write %@", JF_LAST_VIDEO);
    } else {
        [[NSFileManager defaultManager] removeItemAtPath:JF_LAST_VIDEO error:NULL];
    }
    if (changed) [[NSNotificationCenter defaultCenter] postNotificationName:JFVideoChanged object:nil];
}

void JFClearLastVideo(void) { if (JFLastVideo()) JFStoreLastVideo(nil); }

@interface JFPlayer ()
- (void)jfSetBitrate:(NSInteger)bps;
@end

// The player currently open (it takes remote-control commands), if any.
static __weak JFPlayer *gJFActivePlayer;
JFPlayer *JFActivePlayer(void) { return gJFActivePlayer; }

JFPlayer *JFResumeLastVideo(void) {
    NSDictionary *v = JFLastVideo();
    if (!v) return nil;
    id (^num)(NSString *) = ^id(NSString *k) { return [v[k] isKindOfClass:[NSNumber class]] ? v[k] : nil; };
    JFPlayer *p = [[JFPlayer alloc] initWithItem:v[@"item"] startSeconds:[num(@"position") doubleValue]
                                      audioIndex:num(@"audioIndex") subtitleIndex:num(@"subtitleIndex")];
    if ([num(@"bitrate") integerValue] > 0) [p jfSetBitrate:[num(@"bitrate") integerValue]];
    return p;
}

@implementation JFPlayer {
    NSDictionary *_item;
    NSNumber *_audioIndex, *_subtitleIndex;
    NSInteger _bitrate;
    BOOL _forceTranscode, _retried;

    NSString *_playSessionId, *_mediaSourceId, *_playMethod, *_playLabel;
    NSArray *_streams;
    NSNumber *_defaultAudio, *_defaultSub;   // what the server picked when we didn't choose
    NSTimeInterval _lastReport;
}

- (instancetype)initWithItem:(NSDictionary *)item startSeconds:(double)start
                  audioIndex:(NSNumber *)audio subtitleIndex:(NSNumber *)subtitle {
    if ((self = [super initWithURL:nil title:nil subtitle:nil])) {
        _audioIndex = audio; _subtitleIndex = subtitle;
        _bitrate = [JFAPI shared].maxBitrate;
        self.frkStartSeconds = start;
        self.frkHint = @"◀\uFE0E ▶\uFE0E Seek      Select: Pause      ▼\uFE0E Audio, Subtitles & Quality      Menu: Stop";
        [self jfShowItem:item];
    }
    return self;
}

- (void)jfSetBitrate:(NSInteger)bps { _bitrate = bps; }

- (void)jfShowItem:(NSDictionary *)item {
    _item = item;
    BOOL episode = [JFItemType(item) isEqualToString:@"Episode"];
    self.frkTitle = episode && item[@"SeriesName"] ? JFStr(item[@"SeriesName"]) : JFStr(item[@"Name"]);
    self.frkSubtitle = episode ? JFItemSubtitle(item, FRKTileThumb) : JFItemMeta(item);
    self.frkArtURL = JFImageURL(item, FRKTileThumb, FRKP(420));      // for Now Playing
    self.frkDuration = [item[@"RunTimeTicks"] doubleValue] / 1e7;
}

// Keep the on-disk "last video" in step with what's playing. A finished video
// is dropped; one that never started leaves the previous session alone.
- (void)jfSaveSession {
    if (self.frkHasEnded) {
        if ([JFStr(JFLastVideo()[@"item"][@"Id"]) isEqualToString:JFStr(_item[@"Id"])]) JFClearLastVideo();
        return;
    }
    if (!self.frkStarted || self.frkHasFailed) return;
    NSMutableDictionary *v = [@{@"item": _item, @"position": @(self.frkPosition), @"duration": @(self.frkDuration),
                                @"bitrate": @(_bitrate), @"userId": [JFAPI shared].userId ?: @""} mutableCopy];
    if (_audioIndex) v[@"audioIndex"] = _audioIndex;
    if (_subtitleIndex) v[@"subtitleIndex"] = _subtitleIndex;
    JFStoreLastVideo(v);
}

- (void)frkAppear:(BOOL)first {
    if (first) {
        gJFActivePlayer = self;
        [[JFMusic shared] stop];
    }
    [super frkAppear:first];
}

// ---- stream setup (FRKPlayer asks when it opens) ----
- (void)frkResolveURL:(void (^)(NSURL *, NSError *))done {
    JFAPI *api = [JFAPI shared];
    BOOL direct = api.directPlay && !_forceTranscode && _bitrate >= api.maxBitrate;
    NSMutableDictionary *profile = [[api deviceProfile] mutableCopy];
    profile[@"MaxStreamingBitrate"] = @(_bitrate);
    if (!direct) profile[@"DirectPlayProfiles"] = @[];
    NSMutableDictionary *body = [@{
        @"UserId": api.userId, @"DeviceProfile": profile, @"MaxStreamingBitrate": @(_bitrate),
        @"StartTimeTicks": @((long long)(self.frkStartSeconds * 1e7)),
        @"EnableDirectPlay": @(direct), @"EnableDirectStream": @YES, @"EnableTranscoding": @YES,
        @"AllowVideoStreamCopy": @YES, @"AllowAudioStreamCopy": @YES, @"AutoOpenLiveStream": @YES,
    } mutableCopy];
    if (_audioIndex) body[@"AudioStreamIndex"] = _audioIndex;
    if (_subtitleIndex) body[@"SubtitleStreamIndex"] = _subtitleIndex;
    if (_mediaSourceId) body[@"MediaSourceId"] = _mediaSourceId;
    if (access("/var/mobile/Library/Caches/jfdebug", F_OK) == 0) {
        NSData *j = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
        [j writeToFile:@"/var/mobile/Library/Caches/jfplaybackinfo.json" atomically:YES];
    }
    void (^fail)(NSString *) = ^(NSString *message) {
        done(nil, [NSError errorWithDomain:@"JFPlayer" code:1 userInfo:@{NSLocalizedDescriptionKey: message ?: @""}]);
    };

    NSString *path = [NSString stringWithFormat:@"/Items/%@/PlaybackInfo", JFStr(_item[@"Id"])];
    [api POST:path params:@{@"userId": api.userId} body:body done:^(id json, NSError *error) {
        NSArray *sources = [json isKindOfClass:[NSDictionary class]] ? json[@"MediaSources"] : nil;
        if (![sources isKindOfClass:[NSArray class]] || !sources.count) {
            NSString *code = [json isKindOfClass:[NSDictionary class]] ? JFStr(json[@"ErrorCode"]) : @"";
            fail(code.length ? [@"The server can't play this item: " stringByAppendingString:code] : JFErrorText(error));
            return;
        }
        NSDictionary *src = sources[0];
        self->_playSessionId = JFStr(json[@"PlaySessionId"]);
        self->_mediaSourceId = JFStr(src[@"Id"]);
        self->_streams = [src[@"MediaStreams"] isKindOfClass:[NSArray class]] ? src[@"MediaStreams"] : @[];
        self->_defaultAudio = [src[@"DefaultAudioStreamIndex"] isKindOfClass:[NSNumber class]] ? src[@"DefaultAudioStreamIndex"] : nil;
        self->_defaultSub = [src[@"DefaultSubtitleStreamIndex"] isKindOfClass:[NSNumber class]] ? src[@"DefaultSubtitleStreamIndex"] : @(-1);
        if ([src[@"RunTimeTicks"] doubleValue] > 0) self.frkDuration = [src[@"RunTimeTicks"] doubleValue] / 1e7;

        NSString *url = nil;
        NSString *transcode = JFStr(src[@"TranscodingUrl"]);
        // Jellyfin 12.x can answer "no direct play" (and a progressive transcode URL that iOS 8 can't
        // open) for files this Apple TV plays natively. Decide on the file's own streams instead.
        BOOL serverOK = [src[@"SupportsDirectPlay"] boolValue];
        BOOL localOK = !serverOK && direct && [self jfCanDirectPlay:src];
        if (localOK) JFLog(@"server said no direct play; streams are compatible, playing the file as-is");
        if (direct && (serverOK || localOK)) {
            NSString *container = [[JFStr(src[@"Container"]) componentsSeparatedByString:@","] firstObject];
            url = [api urlFor:[NSString stringWithFormat:@"/Videos/%@/stream.%@", JFStr(self->_item[@"Id"]), container.length ? container : @"mp4"]
                       params:@{@"static": @"true", @"mediaSourceId": self->_mediaSourceId, @"api_key": api.token,
                                @"deviceId": api.deviceId, @"playSessionId": self->_playSessionId}];
            self->_playMethod = @"DirectPlay";
            self->_playLabel = @"Direct Play (file streamed as-is)";
        } else if (transcode.length) {
            url = [api.baseURL stringByAppendingString:transcode];
            // Use the media playlist directly. Jellyfin's master playlist declares
            // CODECS="…,ac-3" (rejected by iOS 8's AVPlayer with -12925, although it
            // plays AC-3 fine) and adds VIDEO-RANGE / trickplay entries iOS 8 predates.
            url = [url stringByReplacingOccurrencesOfString:@"/master.m3u8" withString:@"/main.m3u8"];
            // Jellyfin 12.x ignores our HLS TranscodingProfile and hands back a progressive
            // /videos/{id}/stream URL, which iOS 8's AVPlayer can't open. Build the HLS remux
            // URL ourselves. Stream copy is allowed, so H.264 and AC-3/AAC are repackaged into
            // MPEG-TS segments, not re-encoded (an MKV with H.264+AC-3 uses almost no CPU).
            NSRange prog = [url rangeOfString:@"/stream?"];
            if (prog.location != NSNotFound && [url rangeOfString:@"m3u8"].location == NSNotFound) {
                url = [url stringByReplacingCharactersInRange:prog withString:@"/main.m3u8?"];
                url = [url stringByAppendingFormat:@"&VideoCodec=h264&AudioCodec=%@&SegmentContainer=ts&SegmentLength=6"
                           @"&MinSegments=2&BreakOnNonKeyFrames=false&AllowVideoStreamCopy=true&AllowAudioStreamCopy=true"
                           @"&TranscodingMaxAudioChannels=%@&MaxStreamingBitrate=%ld&CopyTimestamps=false",
                           api.surround ? @"ac3,aac" : @"ac3,aac", api.surround ? @"6" : @"2", (long)self->_bitrate];
                JFLog(@"server gave a progressive URL; using HLS remux instead");
            }
            // Jellyfin reports both remuxes and real transcodes as "Transcode"; the
            // reasons in the URL tell us which streams it actually re-encodes.
            NSString *reasons = @"";
            NSRange r = [transcode rangeOfString:@"TranscodeReasons="];
            if (r.location != NSNotFound) {
                reasons = [[transcode substringFromIndex:NSMaxRange(r)] componentsSeparatedByString:@"&"][0];
                reasons = [reasons stringByRemovingPercentEncoding] ?: reasons;
            }
            BOOL video = NO, audio = NO;
            for (NSString *reason in [reasons componentsSeparatedByString:@","]) {
                if ([reason rangeOfString:@"Audio"].location != NSNotFound) audio = YES;
                else if ([reason rangeOfString:@"Video"].location != NSNotFound || [reason rangeOfString:@"Subtitle"].location != NSNotFound ||
                         [reason rangeOfString:@"Bitrate"].location != NSNotFound || [reason rangeOfString:@"RefFrames"].location != NSNotFound) video = YES;
            }
            self->_playMethod = @"Transcode";
            self->_playLabel = video ? @"Transcode (server re-encodes video)"
                             : audio ? @"Remux (video copied, audio converted)" : @"Remux (video and audio copied)";
            JFLog(@"transcode reasons: %@", reasons);
        }
        if (!url) { fail(@"The server didn't offer a stream this Apple TV can play."); return; }
        JFLog(@"play %@ via %@ (bitrate cap %ld) %@", JFStr(self->_item[@"Name"]), self->_playMethod, (long)self->_bitrate,
              [url componentsSeparatedByString:@"?"][0]);
        done([NSURL URLWithString:url], nil);
    }];
}

// Client-side direct-play check against the Apple TV 3 limits (same as the device profile).
- (BOOL)jfCanDirectPlay:(NSDictionary *)src {
    NSSet *containers = [NSSet setWithObjects:@"mp4", @"m4v", @"mov", nil];
    BOOL okContainer = NO;
    for (NSString *c in [[JFStr(src[@"Container"]) lowercaseString] componentsSeparatedByString:@","])
        if ([containers containsObject:c]) okContainer = YES;
    if (!okContainer) return NO;
    JFAPI *api = [JFAPI shared];
    NSInteger maxCh = api.surround ? 6 : 2;
    NSSet *audioOK = api.surround ? [NSSet setWithObjects:@"aac", @"ac3", nil] : [NSSet setWithObject:@"aac"];
    BOOL video = NO, audio = NO;
    for (NSDictionary *st in src[@"MediaStreams"]) {
        NSString *type = JFStr(st[@"Type"]), *codec = [JFStr(st[@"Codec"]) lowercaseString];
        if ([type isEqualToString:@"Video"] && ![st[@"IsExternal"] boolValue]) {
            if (video || [JFStr(st[@"Codec"]) length] == 0) continue;   // cover art streams etc.
            if ([JFStr(st[@"Type"]) isEqualToString:@"Video"] && [st[@"IsInterlaced"] boolValue]) return NO;
            if (![codec isEqualToString:@"h264"]) return NO;
            NSString *prof = [JFStr(st[@"Profile"]) lowercaseString];
            if (prof.length && ![@[@"high", @"main", @"baseline", @"constrained baseline"] containsObject:prof]) return NO;
            if ([st[@"Level"] doubleValue] > 41) return NO;
            if ([st[@"BitDepth"] integerValue] > 8) return NO;
            if ([st[@"Width"] integerValue] > 1920 || [st[@"Height"] integerValue] > 1080) return NO;
            double fps = [st[@"RealFrameRate"] doubleValue] ?: [st[@"AverageFrameRate"] doubleValue];
            if (fps > 30.5) return NO;
            video = YES;
        } else if ([type isEqualToString:@"Audio"]) {
            // Only the default (or first) audio track matters: that's what AVPlayer picks.
            if (audio) continue;
            if (![audioOK containsObject:codec]) return NO;
            if ([st[@"Channels"] integerValue] > maxCh) return NO;
            audio = YES;
        }
    }
    // A selected subtitle would need burning in, which means transcoding.
    if (_subtitleIndex && _subtitleIndex.integerValue >= 0) return NO;
    return video;
}

- (void)frkPlaybackFailed:(NSError *)error {
    if (self.frkHasFailed) return;
    JFLog(@"playback error (%@): %@", _playMethod, error);
    double pos = self.frkPosition;
    // A direct-play failure usually means the file isn't as compatible as its
    // metadata claimed. Let the server transcode it instead.
    if (!_retried && ![_playMethod isEqualToString:@"Transcode"]) {
        _retried = YES; _forceTranscode = YES;
        [self jfStopRemote];
        [self frkReopenAt:pos > 1 ? pos : self.frkStartSeconds];
        return;
    }
    [self jfStopRemote];
    [super frkPlaybackFailed:error];
}

- (void)frkFail:(NSError *)error {
    [self jfStopRemote];
    [super frkFail:error];
}

// Tell the server we're done (so it records progress and kills its transcoder).
- (void)jfStopRemote {
    if (!_playSessionId.length) return;
    JFAPI *api = [JFAPI shared];
    if (self.frkStarted) [self jfReport:@"Stopped"];
    if (![_playMethod isEqualToString:@"DirectPlay"])
        [api DELETE:@"/Videos/ActiveEncodings" params:@{@"deviceId": api.deviceId, @"playSessionId": _playSessionId} done:nil];
    _playSessionId = nil;
}

- (void)frkWillStop:(double)pos {
    // Jellyfin keeps no resume point for less than 5% watched (its default
    // "Minimum resume percentage"), nor for videos under 5 minutes. Say so,
    // rather than letting the video silently drop out of Continue Watching.
    double duration = self.frkDuration;
    if (self.frkStarted && !self.frkHasEnded && !self.frkHasFailed && duration >= 300 && pos >= 10 && pos < duration * 0.05) {
        FRKToastNext([NSString stringWithFormat:@"No resume point saved: Jellyfin only keeps one after 5%% of a video (%@ of this one).",
                      JFDuration(duration * 0.05)]);
        JFLog(@"stopped at %.0fs of %.0fs: under the server's resume threshold", pos, duration);
    }
    [self jfSaveSession];
    if (gJFActivePlayer == self) gJFActivePlayer = nil;
    [self jfStopRemote];
    [super frkWillStop:pos];
}

// ---- reporting ----
- (void)jfReport:(NSString *)kind {
    if (!_playSessionId.length) return;
    [self jfSaveSession];
    _lastReport = [NSDate timeIntervalSinceReferenceDate];
    NSMutableDictionary *b = [@{
        @"ItemId": JFStr(_item[@"Id"]), @"MediaSourceId": _mediaSourceId ?: @"", @"PlaySessionId": _playSessionId,
        @"PositionTicks": @((long long)(self.frkPosition * 1e7)), @"IsPaused": @(self.frkPaused), @"IsMuted": @NO,
        @"CanSeek": @YES, @"PlayMethod": _playMethod ?: @"Transcode",
    } mutableCopy];
    if (_audioIndex) b[@"AudioStreamIndex"] = _audioIndex;
    if (_subtitleIndex) b[@"SubtitleStreamIndex"] = _subtitleIndex;
    NSString *path = [kind isEqualToString:@"Start"] ? @"/Sessions/Playing"
                   : [kind isEqualToString:@"Stopped"] ? @"/Sessions/Playing/Stopped" : @"/Sessions/Playing/Progress";
    [[JFAPI shared] POST:path params:nil body:b done:nil];
}

- (void)frkReady { [self jfReport:@"Start"]; [super frkReady]; }
- (void)frkStateChanged { [self jfReport:@"Progress"]; [super frkStateChanged]; }

- (void)frkProgress:(double)position {
    if (!self.frkPaused && [NSDate timeIntervalSinceReferenceDate] - _lastReport > 10) [self jfReport:@"Progress"];
    [super frkProgress:position];
}

// ---- end: roll into the next episode, otherwise go back ----
- (void)frkEnded {
    if (![JFItemType(_item) isEqualToString:@"Episode"] || !_item[@"SeriesId"]) { [self frkPop]; return; }
    JFAPI *api = [JFAPI shared];
    NSString *path = [NSString stringWithFormat:@"/Shows/%@/Episodes", JFStr(_item[@"SeriesId"])];
    __weak JFPlayer *me = self;
    [api GET:path params:@{@"userId": api.userId, @"startItemId": JFStr(_item[@"Id"]), @"Limit": @"2", @"Fields": @"Overview"}
        done:^(id json, NSError *error) {
        JFPlayer *p = me;
        if (![p frkAlive]) return;
        NSArray *eps = [json isKindOfClass:[NSDictionary class]] ? json[@"Items"] : nil;
        if (![eps isKindOfClass:[NSArray class]] || eps.count < 2) { [p frkPop]; return; }
        NSDictionary *next = eps[1];
        JFLog(@"next episode: %@", JFStr(next[@"Name"]));
        [p jfSaveSession];             // clears the finished episode from Home
        [p jfStopRemote];
        p->_mediaSourceId = nil; p->_audioIndex = nil; p->_subtitleIndex = nil; p->_retried = NO; p->_forceTranscode = NO;
        [p jfShowItem:next];
        [p frkReopenAt:0];
    }];
}

// ---- options (Down / Select-hold) ----
- (BOOL)frkHasOptions { return YES; }
- (void)frkShowOptions { [self jfOptions]; }

- (void)jfRestartWith:(void (^)(void))change {
    double pos = self.frkPosition;
    [self jfStopRemote];
    change();
    _retried = NO;
    [self frkReopenAt:pos];
    [[self stack] popToController:self];
}

- (NSArray *)jfStreamsOfType:(NSString *)type {
    NSMutableArray *out = [NSMutableArray array];
    for (NSDictionary *st in _streams) if ([JFStr(st[@"Type"]) isEqualToString:type]) [out addObject:st];
    return out;
}

- (FRKMenu *)jfTrackMenu:(BOOL)audio {
    __weak JFPlayer *me = self;
    FRKMenu *m = [[FRKMenu alloc] initWithTitle:audio ? @"Audio" : @"Subtitles"];
    if (!audio) m.frkFooter = @"Subtitles are burned into the picture by the server.";
    m.frkItemsBlock = ^NSArray *{
        JFPlayer *p = me; if (!p) return @[];
        NSNumber *cur = audio ? (p->_audioIndex ?: p->_defaultAudio) : (p->_subtitleIndex ?: p->_defaultSub);
        NSMutableArray *items = [NSMutableArray array];
        void (^choose)(NSNumber *) = ^(NSNumber *idx) {
            JFPlayer *p2 = me; if (!p2) return;
            [p2 jfRestartWith:^{
                if (audio) p2->_audioIndex = idx; else p2->_subtitleIndex = idx;
                p2->_forceTranscode = YES;      // track changes are applied by the server
            }];
        };
        if (!audio) [items addObject:[FRKMenuItem title:@"Off" value:[cur isEqual:@(-1)] ? @"✓" : @"" action:^{ choose(@(-1)); }]];
        for (NSDictionary *st in [p jfStreamsOfType:audio ? @"Audio" : @"Subtitle"]) {
            NSNumber *idx = st[@"Index"];
            NSString *name = JFStr(st[@"DisplayTitle"]);
            if (!name.length) name = [NSString stringWithFormat:@"Track %@", idx];
            BOOL on = cur ? [cur isEqual:idx] : (audio && [st[@"IsDefault"] boolValue]);   // cur falls back to the server's pick
            [items addObject:[FRKMenuItem title:name value:on ? @"✓" : @"" action:^{ choose(idx); }]];
        }
        return items;
    };
    return m;
}

- (void)jfOptions {
    __weak JFPlayer *me = self;
    FRKMenu *m = [[FRKMenu alloc] initWithTitle:@"Playback Options"];
    __weak FRKMenu *menu = m;
    m.frkItemsBlock = ^NSArray *{
        JFPlayer *p = me; if (!p) return @[];
        NSMutableArray *items = [NSMutableArray array];
        if ([p jfStreamsOfType:@"Audio"].count > 1)
            [items addObject:[FRKMenuItem title:@"Audio" value:@"›" action:^{ [menu frkPush:[me jfTrackMenu:YES]]; }]];
        if ([p jfStreamsOfType:@"Subtitle"].count)
            [items addObject:[FRKMenuItem title:@"Subtitles" value:@"›" action:^{ [menu frkPush:[me jfTrackMenu:NO]]; }]];
        for (NSNumber *rate in @[@40000000, @20000000, @12000000, @8000000, @4000000, @2000000, @1000000]) {
            NSInteger bps = rate.integerValue;
            [items addObject:[FRKMenuItem title:[@"Quality: up to " stringByAppendingString:JFBitrateName(bps)]
                                         value:bps == p->_bitrate ? @"✓" : @""
                                        action:^{ JFPlayer *p2 = me; if (p2) [p2 jfRestartWith:^{ p2->_bitrate = bps; }]; }]];
        }
        return items;
    };
    m.frkFooter = [NSString stringWithFormat:@"Now playing via %@", _playLabel ?: _playMethod ?: @"—"];
    [self frkPush:m];
}

// ---- remote control (JFRemote) ----
- (void)jfRemotePause:(NSNumber *)pause {
    if (!self.frkStarted || self.frkHasEnded) return;
    if (!pause || pause.boolValue != self.frkPaused) [self frkTogglePause];
}

- (void)jfRemoteSeek:(double)seconds { [self frkSeekTo:seconds]; }
- (void)jfRemoteSeekBy:(double)delta { [self frkSeekTo:self.frkPosition + delta]; }

- (void)jfRemoteNext {
    if (!self.frkStarted || self.frkHasEnded) return;
    [self frkFinish];      // as if the episode had finished, without marking it played
}

- (void)jfRemoteStop {
    // Close the options menu too, if it's open over the player.
    BRControllerStack *stack = [self stack];
    if ([stack peekController] != self) [stack popToController:self];
    [self frkPop];
}

@end
