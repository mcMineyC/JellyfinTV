// Video player. AVPlayer does the work, which means VideoToolbox hardware H.264
// decode on the A5. The server decides (from our device profile) whether the
// file is direct-played or transcoded/remuxed into HLS.

#import "JF.h"

static void *kJFItemCtx = &kJFItemCtx;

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
    double _start;
    NSNumber *_audioIndex, *_subtitleIndex;
    NSInteger _bitrate;
    BOOL _forceTranscode;

    AVPlayer *_player;
    AVPlayerItem *_playerItem;
    AVPlayerItemVideoOutput *_jfDebugOutput;
    double _lastPos;
    NSNumber *_defaultAudio, *_defaultSub;   // what the server picked when we didn't choose
    NSTimeInterval _lastMoved;
    AVPlayerLayer *_layer;
    id _timeObserver;
    BOOL _observing;

    NSString *_playSessionId, *_mediaSourceId, *_playMethod, *_playLabel;
    NSArray *_streams;
    double _duration;
    BOOL _started, _paused, _stopped, _ended, _failed, _retried;
    NSUInteger _gen;
    NSTimer *_tick;
    NSTimeInterval _lastReport, _lastActivity;

    // seeking
    BOOL _seeking, _initialSeek;   // _initialSeek: jumping to the resume point before playback starts
    double _seekTarget;
    int _seekStreak;

    // overlay
    UIView *_overlay, *_barBack, *_barFill, *_barKnob;
    UILabel *_titleLabel, *_subLabel, *_elapsed, *_remaining, *_state, *_hint;
    NSTimeInterval _overlayUntil;
}

- (instancetype)initWithItem:(NSDictionary *)item startSeconds:(double)start
                  audioIndex:(NSNumber *)audio subtitleIndex:(NSNumber *)subtitle {
    if ((self = [super init])) {
        _item = item; _start = start; _audioIndex = audio; _subtitleIndex = subtitle;
        _bitrate = [JFAPI shared].maxBitrate;
    }
    return self;
}

- (void)jfSetBitrate:(NSInteger)bps { _bitrate = bps; }

// Keep the on-disk "last video" in step with what's playing. A finished video
// is dropped; one that never started leaves the previous session alone.
- (void)jfSaveSession {
    if (_ended) {
        if ([JFStr(JFLastVideo()[@"item"][@"Id"]) isEqualToString:JFStr(_item[@"Id"])]) JFClearLastVideo();
        return;
    }
    if (!_started || _failed) return;
    NSMutableDictionary *v = [@{@"item": _item, @"position": @([self jfPosition]), @"duration": @(_duration),
                                @"bitrate": @(_bitrate), @"userId": [JFAPI shared].userId ?: @""} mutableCopy];
    if (_audioIndex) v[@"audioIndex"] = _audioIndex;
    if (_subtitleIndex) v[@"subtitleIndex"] = _subtitleIndex;
    JFStoreLastVideo(v);
}

// ---- view ----
- (void)jfBuild {
    CGSize s = self.jfRoot.bounds.size;
    self.jfRoot.backgroundColor = [UIColor blackColor];
    _layer = [AVPlayerLayer layer];
    _layer.frame = self.jfRoot.bounds;
    _layer.videoGravity = AVLayerVideoGravityResizeAspect;
    _layer.actions = @{@"contents": [NSNull null], @"bounds": [NSNull null], @"position": [NSNull null]};
    [self.jfRoot.layer addSublayer:_layer];

    _overlay = [[UIView alloc] initWithFrame:self.jfRoot.bounds];
    [self.jfRoot addSubview:_overlay];
    CAGradientLayer *grad = [CAGradientLayer layer];
    grad.frame = CGRectMake(0, s.height - JFP(260), s.width, JFP(260));
    grad.colors = @[(id)[UIColor clearColor].CGColor, (id)[[UIColor blackColor] colorWithAlphaComponent:0.85].CGColor];
    [_overlay.layer addSublayer:grad];

    CGFloat x = JFP(80), w = s.width - JFP(160);
    _titleLabel = JFLabel(JFFont(28), JFColorText, 1);
    _titleLabel.frame = CGRectMake(x, s.height - JFP(190), w - JFP(200), JFP(36));
    [_overlay addSubview:_titleLabel];
    _subLabel = JFLabel(JFFont(18), JFRGB(0xc8c8d0), 1);
    _subLabel.frame = CGRectMake(x, s.height - JFP(152), w - JFP(200), JFP(24));
    [_overlay addSubview:_subLabel];
    _state = JFLabel(JFFont(20), JFColorText, 1);
    _state.textAlignment = NSTextAlignmentRight;
    _state.frame = CGRectMake(x + w - JFP(260), s.height - JFP(186), JFP(260), JFP(30));
    [_overlay addSubview:_state];

    _barBack = [[UIView alloc] initWithFrame:CGRectMake(x, s.height - JFP(112), w, JFP(6))];
    _barBack.backgroundColor = [[UIColor whiteColor] colorWithAlphaComponent:0.3];
    _barBack.layer.cornerRadius = JFP(3);
    [_overlay addSubview:_barBack];
    _barFill = [[UIView alloc] initWithFrame:CGRectMake(x, s.height - JFP(112), 0, JFP(6))];
    _barFill.backgroundColor = JFColorAccent;
    _barFill.layer.cornerRadius = JFP(3);
    [_overlay addSubview:_barFill];
    _barKnob = [[UIView alloc] initWithFrame:CGRectMake(0, 0, JFP(16), JFP(16))];
    _barKnob.backgroundColor = [UIColor whiteColor];
    _barKnob.layer.cornerRadius = JFP(8);
    [_overlay addSubview:_barKnob];

    _elapsed = JFLabel(JFFont(18), JFColorText, 1);
    _elapsed.frame = CGRectMake(x, s.height - JFP(96), JFP(200), JFP(24));
    [_overlay addSubview:_elapsed];
    _remaining = JFLabel(JFFont(18), JFColorText, 1);
    _remaining.textAlignment = NSTextAlignmentRight;
    _remaining.frame = CGRectMake(x + w - JFP(200), s.height - JFP(96), JFP(200), JFP(24));
    [_overlay addSubview:_remaining];
    _hint = JFLabel(JFFont(15), JFColorDim, 1);
    _hint.textAlignment = NSTextAlignmentCenter;
    _hint.text = @"◀\uFE0E ▶\uFE0E Seek      Select: Pause      ▼\uFE0E Audio, Subtitles & Quality      Menu: Stop";
    _hint.frame = CGRectMake(x, s.height - JFP(56), w, JFP(20));
    [_overlay addSubview:_hint];

    BOOL episode = [JFItemType(_item) isEqualToString:@"Episode"];
    _titleLabel.text = episode && _item[@"SeriesName"] ? JFStr(_item[@"SeriesName"]) : JFStr(_item[@"Name"]);
    _subLabel.text = episode ? JFItemSubtitle(_item, JFTileThumb) : JFItemMeta(_item);
    _duration = [_item[@"RunTimeTicks"] doubleValue] / 1e7;
}

- (void)jfAppear:(BOOL)first {
    if (first) {
        gJFActivePlayer = self;
        [[JFMusic shared] stop];
        NSError *e = nil;
        [[AVAudioSession sharedInstance] setCategory:AVAudioSessionCategoryPlayback error:&e];
        [[AVAudioSession sharedInstance] setActive:YES error:&e];
        _tick = [NSTimer scheduledTimerWithTimeInterval:0.5 target:self selector:@selector(jfTick) userInfo:nil repeats:YES];
        [self jfOpen];
    } else if (_player && !_failed) {
        // Back from the options menu.
        _paused = NO;
        [_player play];
        [self jfShowOverlay:4];
    }
}

- (void)jfDisappear:(BOOL)final {
    if (final) [self jfShutdown];
    else if (_player) { _paused = YES; [_player pause]; [self jfReport:@"Progress"]; }
}

- (void)dealloc { [self jfTeardownPlayer]; [_tick invalidate]; }

// ---- stream setup ----
- (void)jfOpen {
    NSUInteger gen = ++_gen;
    JFAPI *api = [JFAPI shared];
    [self jfTeardownPlayer];
    _failed = NO; _ended = NO; _started = NO;
    [self jfNotice:nil];
    [self jfBusy:YES];
    _state.text = @"Loading…";
    [self jfShowOverlay:1e9];

    BOOL direct = api.directPlay && !_forceTranscode && _bitrate >= api.maxBitrate;
    NSMutableDictionary *profile = [[api deviceProfile] mutableCopy];
    profile[@"MaxStreamingBitrate"] = @(_bitrate);
    if (!direct) profile[@"DirectPlayProfiles"] = @[];
    NSMutableDictionary *body = [@{
        @"UserId": api.userId, @"DeviceProfile": profile, @"MaxStreamingBitrate": @(_bitrate),
        @"StartTimeTicks": @((long long)(_start * 1e7)),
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

    NSString *path = [NSString stringWithFormat:@"/Items/%@/PlaybackInfo", JFStr(_item[@"Id"])];
    [api POST:path params:@{@"userId": api.userId} body:body done:^(id json, NSError *error) {
        if (gen != self->_gen || self->_stopped) return;
        NSArray *sources = [json isKindOfClass:[NSDictionary class]] ? json[@"MediaSources"] : nil;
        if (![sources isKindOfClass:[NSArray class]] || !sources.count) {
            NSString *code = [json isKindOfClass:[NSDictionary class]] ? JFStr(json[@"ErrorCode"]) : @"";
            [self jfFail:code.length ? [@"The server can't play this item: " stringByAppendingString:code] : JFErrorText(error)];
            return;
        }
        NSDictionary *src = sources[0];
        self->_playSessionId = JFStr(json[@"PlaySessionId"]);
        self->_mediaSourceId = JFStr(src[@"Id"]);
        self->_streams = [src[@"MediaStreams"] isKindOfClass:[NSArray class]] ? src[@"MediaStreams"] : @[];
        self->_defaultAudio = [src[@"DefaultAudioStreamIndex"] isKindOfClass:[NSNumber class]] ? src[@"DefaultAudioStreamIndex"] : nil;
        self->_defaultSub = [src[@"DefaultSubtitleStreamIndex"] isKindOfClass:[NSNumber class]] ? src[@"DefaultSubtitleStreamIndex"] : @(-1);
        if ([src[@"RunTimeTicks"] doubleValue] > 0) self->_duration = [src[@"RunTimeTicks"] doubleValue] / 1e7;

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
        if (!url) { [self jfFail:@"The server didn't offer a stream this Apple TV can play."]; return; }
        JFLog(@"play %@ via %@ (bitrate cap %ld) %@", JFStr(self->_item[@"Name"]), self->_playMethod, (long)self->_bitrate,
              [url componentsSeparatedByString:@"?"][0]);
        [self jfStartURL:[NSURL URLWithString:url]];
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

- (void)jfStartURL:(NSURL *)url {
    if (!url) { [self jfFail:@"Bad stream address."]; return; }
    _playerItem = [AVPlayerItem playerItemWithURL:url];
    [_playerItem addObserver:self forKeyPath:@"status" options:0 context:kJFItemCtx];
    _observing = YES;
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(jfEnded:) name:AVPlayerItemDidPlayToEndTimeNotification object:_playerItem];
    [nc addObserver:self selector:@selector(jfItemFailed:) name:AVPlayerItemFailedToPlayToEndTimeNotification object:_playerItem];
    _player = [AVPlayer playerWithPlayerItem:_playerItem];
    _player.actionAtItemEnd = AVPlayerActionAtItemEndPause;
    _layer.player = _player;
    if (access("/var/mobile/Library/Caches/jfdebug", F_OK) == 0) {
        // Development aid: lets tools/drive.sh grab a decoded frame ("vframe"),
        // since screen captures don't include the hardware video layer.
        _jfDebugOutput = [[AVPlayerItemVideoOutput alloc] initWithPixelBufferAttributes:
                          @{(id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA)}];
        [_playerItem addOutput:_jfDebugOutput];
        [nc removeObserver:self name:@"JFDebugVideoFrame" object:nil];
        [nc addObserver:self selector:@selector(jfDebugFrame) name:@"JFDebugVideoFrame" object:nil];
    }
}

- (void)jfDebugFrame {
    CMTime t = _playerItem.currentTime;
    CVPixelBufferRef pb = [_jfDebugOutput copyPixelBufferForItemTime:t itemTimeForDisplay:NULL];
    if (!pb) { JFLog(@"vframe: no frame at %.2f", CMTimeGetSeconds(t)); return; }
    CVPixelBufferLockBaseAddress(pb, kCVPixelBufferLock_ReadOnly);
    size_t w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb);
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(CVPixelBufferGetBaseAddress(pb), w, h, 8, CVPixelBufferGetBytesPerRow(pb), cs,
                                             kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst);
    CGImageRef img = CGBitmapContextCreateImage(ctx);
    [UIImageJPEGRepresentation([UIImage imageWithCGImage:img], 0.6) writeToFile:@"/var/mobile/Library/Caches/jfvframe.jpg" atomically:YES];
    CGImageRelease(img); CGContextRelease(ctx); CGColorSpaceRelease(cs);
    CVPixelBufferUnlockBaseAddress(pb, kCVPixelBufferLock_ReadOnly);
    CVPixelBufferRelease(pb);
    JFLog(@"vframe %zux%zu at %.2f presentationSize=%@", w, h, CMTimeGetSeconds(t), NSStringFromCGSize(_playerItem.presentationSize));
    for (AVPlayerItemTrack *tr in _playerItem.tracks) {
        AVAssetTrack *a = tr.assetTrack;
        NSMutableArray *codecs = [NSMutableArray array];
        for (id fd in a.formatDescriptions) {
            FourCharCode c = CMFormatDescriptionGetMediaSubType((__bridge CMFormatDescriptionRef)fd);
            [codecs addObject:[NSString stringWithFormat:@"%c%c%c%c", (char)(c >> 24), (char)(c >> 16), (char)(c >> 8), (char)c]];
            if ([a.mediaType isEqualToString:AVMediaTypeAudio]) {
                const AudioStreamBasicDescription *asbd = CMAudioFormatDescriptionGetStreamBasicDescription((__bridge CMAudioFormatDescriptionRef)fd);
                if (asbd) [codecs addObject:[NSString stringWithFormat:@"%uch %.0fHz", (unsigned)asbd->mChannelsPerFrame, asbd->mSampleRate]];
            }
        }
        JFLog(@"  track %@ enabled=%d %@", a.mediaType, tr.enabled, [codecs componentsJoinedByString:@" "]);
    }
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context != kJFItemCtx) { [super observeValueForKeyPath:keyPath ofObject:object change:change context:context]; return; }
    dispatch_async(dispatch_get_main_queue(), ^{
        if (object != self->_playerItem || self->_stopped) return;
        if (self->_playerItem.status == AVPlayerItemStatusReadyToPlay && !self->_started) {
            self->_started = YES;
            JFLog(@"ready to play: duration %.0fs", CMTimeGetSeconds(self->_playerItem.duration));
            double d = CMTimeGetSeconds(self->_playerItem.duration);
            if (isfinite(d) && d > 1) self->_duration = d;
            void (^go)(void) = ^{
                if (self->_stopped) return;
                self->_paused = NO;
                [self->_player play];
                [self jfReport:@"Start"];
                [self jfShowOverlay:5];
            };
            if (self->_start > 1) {
                self->_initialSeek = YES;
                [self->_player seekToTime:CMTimeMakeWithSeconds(self->_start, 600) completionHandler:^(BOOL finished) {
                    dispatch_async(dispatch_get_main_queue(), ^{ self->_initialSeek = NO; go(); });
                }];
            } else go();
        } else if (self->_playerItem.status == AVPlayerItemStatusFailed) {
            [self jfPlaybackError:self->_playerItem.error];
        }
    });
}

- (void)jfItemFailed:(NSNotification *)n {
    NSError *e = n.userInfo[AVPlayerItemFailedToPlayToEndTimeErrorKey];
    dispatch_async(dispatch_get_main_queue(), ^{ [self jfPlaybackError:e]; });
}

- (void)jfPlaybackError:(NSError *)error {
    if (_stopped || _failed) return;
    JFLog(@"playback error (%@): %@", _playMethod, error);
    double pos = [self jfPosition];
    if (pos > 1) _start = pos;
    // A direct-play failure usually means the file isn't as compatible as its
    // metadata claimed. Let the server transcode it instead.
    if (!_retried && ![_playMethod isEqualToString:@"Transcode"]) {
        _retried = YES; _forceTranscode = YES;
        [self jfStopRemote];
        [self jfOpen];
        return;
    }
    [self jfFail:[NSString stringWithFormat:@"Playback failed.\n%@", error.localizedDescription ?: @""]];
}

- (void)jfFail:(NSString *)message {
    _failed = YES;
    [self jfBusy:NO];
    [self jfStopRemote];
    [self jfTeardownPlayer];
    _overlay.hidden = YES;
    [self jfNotice:[NSString stringWithFormat:@"%@\n\nPress Menu to go back.", message]];
}

- (void)jfTeardownPlayer {
    if (_observing) { [_playerItem removeObserver:self forKeyPath:@"status" context:kJFItemCtx]; _observing = NO; }
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];   // by name: BackRow has its own observers on us
    [nc removeObserver:self name:AVPlayerItemDidPlayToEndTimeNotification object:nil];
    [nc removeObserver:self name:AVPlayerItemFailedToPlayToEndTimeNotification object:nil];
    [nc removeObserver:self name:@"JFDebugVideoFrame" object:nil];
    _jfDebugOutput = nil;
    [_player pause];
    _layer.player = nil;
    _player = nil; _playerItem = nil;
}

// Tell the server we're done (so it records progress and kills its transcoder).
- (void)jfStopRemote {
    if (!_playSessionId.length) return;
    JFAPI *api = [JFAPI shared];
    if (_started) [self jfReport:@"Stopped"];
    if (![_playMethod isEqualToString:@"DirectPlay"])
        [api DELETE:@"/Videos/ActiveEncodings" params:@{@"deviceId": api.deviceId, @"playSessionId": _playSessionId} done:nil];
    _playSessionId = nil;
}

- (void)jfShutdown {
    if (_stopped) return;
    // Jellyfin keeps no resume point for less than 5% watched (its default
    // "Minimum resume percentage"), nor for videos under 5 minutes. Say so,
    // rather than letting the video silently drop out of Continue Watching.
    double pos = [self jfPosition];
    if (_started && !_ended && !_failed && _duration >= 300 && pos >= 10 && pos < _duration * 0.05) {
        JFToastNext([NSString stringWithFormat:@"No resume point saved: Jellyfin only keeps one after 5%% of a video (%@ of this one).",
                     JFDuration(_duration * 0.05)]);
        JFLog(@"stopped at %.0fs of %.0fs: under the server's resume threshold", pos, _duration);
    }
    [self jfSaveSession];
    _stopped = YES;
    if (gJFActivePlayer == self) gJFActivePlayer = nil;
    [_tick invalidate]; _tick = nil;
    [self jfStopRemote];
    [self jfTeardownPlayer];
    [[AVAudioSession sharedInstance] setActive:NO withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation error:NULL];
}

// ---- reporting ----
- (double)jfPosition {
    if (_seeking) return _seekTarget;
    // Until the jump to the resume point lands, currentTime is 0; reporting that
    // on an early stop would wipe the server's resume position.
    if (!_player || !_started || _initialSeek) return _start;
    double t = CMTimeGetSeconds(_player.currentTime);
    return isfinite(t) ? MAX(0, t) : _start;
}

- (void)jfReport:(NSString *)kind {
    if (!_playSessionId.length) return;
    [self jfSaveSession];
    _lastReport = [NSDate timeIntervalSinceReferenceDate];
    NSMutableDictionary *b = [@{
        @"ItemId": JFStr(_item[@"Id"]), @"MediaSourceId": _mediaSourceId ?: @"", @"PlaySessionId": _playSessionId,
        @"PositionTicks": @((long long)([self jfPosition] * 1e7)), @"IsPaused": @(_paused), @"IsMuted": @NO,
        @"CanSeek": @YES, @"PlayMethod": _playMethod ?: @"Transcode",
    } mutableCopy];
    if (_audioIndex) b[@"AudioStreamIndex"] = _audioIndex;
    if (_subtitleIndex) b[@"SubtitleStreamIndex"] = _subtitleIndex;
    NSString *path = [kind isEqualToString:@"Start"] ? @"/Sessions/Playing"
                   : [kind isEqualToString:@"Stopped"] ? @"/Sessions/Playing/Stopped" : @"/Sessions/Playing/Progress";
    [[JFAPI shared] POST:path params:nil body:b done:nil];
}

- (void)jfTick {
    if (_stopped) return;
    // If BackRow tore us down without a pop (e.g. Menu held to go home), stop playing.
    if (self.window == nil && _player && ![[self stack] controllers].count) { [self jfShutdown]; return; }
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    BOOL playing = _player && _started && !_paused && !_failed;
    if (playing) {
        if (now - _lastReport > 10) [self jfReport:@"Progress"];
        if (now - _lastActivity > 20) {       // keep the screensaver away while a video is running
            _lastActivity = now;
            @try {
                [[BRC(ATVScreenSaverManager) singleton] _updateActivity:nil];
                [BRC(BRBackgroundTaskManager) holdOffBackgroundTasks];
            } @catch (NSException *e) {}
        }
        // iOS 8's AVPlayer doesn't resume by itself after a stall.
        if (_player.rate == 0 && !_seeking && !_ended &&
            (_playerItem.playbackLikelyToKeepUp || _playerItem.playbackBufferFull)) [_player play];
        // Server transcodes often end a little short of the advertised duration,
        // so the end notification never comes. Treat a stall at the very end as the end.
        double pos = [self jfPosition];
        if (fabs(pos - _lastPos) > 0.05 || _seeking) { _lastPos = pos; _lastMoved = now; }
        else if (!_ended && _duration > 0 && _duration - pos < 15 && now - _lastMoved > 4) {
            JFLog(@"stream stopped %.1fs before its end; treating as finished", _duration - pos);
            [self jfEnded:nil];
        }
        [self jfBusy:(_player.rate == 0 || !_playerItem.playbackLikelyToKeepUp) && !_ended];
    } else if (_started) {
        [self jfBusy:NO];
    }
    if (!_overlay.hidden) [self jfUpdateOverlay];
    if (now > _overlayUntil && playing && !_seeking && !_overlay.hidden) {
        [UIView animateWithDuration:0.3 animations:^{ self->_overlay.alpha = 0; }
                         completion:^(BOOL f) { if (self->_overlay.alpha == 0) self->_overlay.hidden = YES; }];
    }
}

// ---- overlay ----
- (void)jfShowOverlay:(NSTimeInterval)seconds {
    if (_failed) return;
    _overlayUntil = [NSDate timeIntervalSinceReferenceDate] + seconds;
    _overlay.hidden = NO;
    _overlay.alpha = 1;
    [self jfUpdateOverlay];
}

- (void)jfUpdateOverlay {
    double pos = [self jfPosition], dur = MAX(_duration, 1);
    double frac = MAX(0, MIN(1, pos / dur));
    CGRect b = _barBack.frame;
    _barFill.frame = CGRectMake(b.origin.x, b.origin.y, b.size.width * frac, b.size.height);
    _barKnob.center = CGPointMake(b.origin.x + b.size.width * frac, CGRectGetMidY(b));
    _elapsed.text = JFClock(pos);
    _remaining.text = _duration > 0 ? [@"-" stringByAppendingString:JFClock(MAX(0, _duration - pos))] : @"";
    if (_started) _state.text = _seeking ? @"Seeking" : _paused ? @"Paused" : _ended ? @"Finished" : @"";
}

// ---- transport ----
- (void)jfTogglePause {
    if (!_player || !_started) return;
    if (_ended) return;
    _paused = !_paused;
    if (_paused) [_player pause]; else [_player play];
    [self jfReport:@"Progress"];
    [self jfShowOverlay:_paused ? 1e9 : 3];
}

- (void)jfSeekBy:(double)delta repeat:(BOOL)isRepeat {
    if (!_player || !_started || _duration <= 0) return;
    // Holding the button accelerates: 10s steps become 30s, then 60s.
    _seekStreak = isRepeat ? _seekStreak + 1 : 0;
    double mult = _seekStreak > 25 ? 6 : _seekStreak > 8 ? 3 : 1;
    if (!_seeking) { _seekTarget = [self jfPosition]; _seeking = YES; }
    _seekTarget = MAX(0, MIN(_duration - 5, _seekTarget + delta * mult));
    _ended = NO;
    [self jfShowOverlay:1e9];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(jfCommitSeek) object:nil];
    [self performSelector:@selector(jfCommitSeek) withObject:nil afterDelay:0.7];
}

- (void)jfCommitSeek {
    if (!_seeking || !_player) { _seeking = NO; return; }
    double target = _seekTarget;
    NSUInteger gen = _gen;
    [self jfBusy:YES];
    [_player seekToTime:CMTimeMakeWithSeconds(target, 600) completionHandler:^(BOOL finished) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (gen != self->_gen || self->_stopped) return;
            if (fabs(self->_seekTarget - target) > 0.01) return;   // a newer seek is pending
            self->_seeking = NO;
            if (!self->_paused) [self->_player play];
            [self jfReport:@"Progress"];
            [self jfShowOverlay:3];
        });
    }];
}

- (void)jfEnded:(NSNotification *)n {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self->_stopped || self->_ended) return;
        self->_ended = YES;
        [self jfPlayNextOrClose];
    });
}

// After an episode, roll into the next one; otherwise go back.
- (void)jfPlayNextOrClose {
    if (![JFItemType(_item) isEqualToString:@"Episode"] || !_item[@"SeriesId"]) { [self jfPop]; return; }
    JFAPI *api = [JFAPI shared];
    NSString *path = [NSString stringWithFormat:@"/Shows/%@/Episodes", JFStr(_item[@"SeriesId"])];
    [api GET:path params:@{@"userId": api.userId, @"startItemId": JFStr(_item[@"Id"]), @"Limit": @"2", @"Fields": @"Overview"}
        done:^(id json, NSError *error) {
        if (self->_stopped) return;
        NSArray *eps = [json isKindOfClass:[NSDictionary class]] ? json[@"Items"] : nil;
        if (![eps isKindOfClass:[NSArray class]] || eps.count < 2) { [self jfPop]; return; }
        NSDictionary *next = eps[1];
        JFLog(@"next episode: %@", JFStr(next[@"Name"]));
        [self jfStopRemote];
        self->_item = next; self->_start = 0; self->_mediaSourceId = nil;
        self->_audioIndex = nil; self->_subtitleIndex = nil; self->_retried = NO; self->_forceTranscode = NO;
        self->_seeking = NO;
        self->_titleLabel.text = JFStr(next[@"SeriesName"]);
        self->_subLabel.text = JFItemSubtitle(next, JFTileThumb);
        self->_duration = [next[@"RunTimeTicks"] doubleValue] / 1e7;
        [self jfOpen];
    }];
}

// ---- options ----
- (void)jfRestartWith:(void (^)(void))change {
    double pos = [self jfPosition];
    [self jfStopRemote];
    change();
    _start = pos; _seeking = NO; _retried = NO;
    [self jfTeardownPlayer];
    [[self stack] popToController:self];   // jfAppear:NO runs, but the player is gone, so it's a no-op
    [self jfOpen];
}

- (NSArray *)jfStreamsOfType:(NSString *)type {
    NSMutableArray *out = [NSMutableArray array];
    for (NSDictionary *st in _streams) if ([JFStr(st[@"Type"]) isEqualToString:type]) [out addObject:st];
    return out;
}

- (JFMenu *)jfTrackMenu:(BOOL)audio {
    __weak JFPlayer *me = self;
    JFMenu *m = [[JFMenu alloc] initWithTitle:audio ? @"Audio" : @"Subtitles"];
    if (!audio) m.jfFooter = @"Subtitles are burned into the picture by the server.";
    m.jfItemsBlock = ^NSArray *{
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
        if (!audio) [items addObject:[JFMenuItem title:@"Off" value:[cur isEqual:@(-1)] ? @"✓" : @"" action:^{ choose(@(-1)); }]];
        for (NSDictionary *st in [p jfStreamsOfType:audio ? @"Audio" : @"Subtitle"]) {
            NSNumber *idx = st[@"Index"];
            NSString *name = JFStr(st[@"DisplayTitle"]);
            if (!name.length) name = [NSString stringWithFormat:@"Track %@", idx];
            BOOL on = cur ? [cur isEqual:idx] : (audio && [st[@"IsDefault"] boolValue]);   // cur falls back to the server's pick
            [items addObject:[JFMenuItem title:name value:on ? @"✓" : @"" action:^{ choose(idx); }]];
        }
        return items;
    };
    return m;
}

- (void)jfOptions {
    __weak JFPlayer *me = self;
    JFMenu *m = [[JFMenu alloc] initWithTitle:@"Playback Options"];
    __weak JFMenu *menu = m;
    m.jfItemsBlock = ^NSArray *{
        JFPlayer *p = me; if (!p) return @[];
        NSMutableArray *items = [NSMutableArray array];
        if ([p jfStreamsOfType:@"Audio"].count > 1)
            [items addObject:[JFMenuItem title:@"Audio" value:@"›" action:^{ [menu jfPush:[me jfTrackMenu:YES]]; }]];
        if ([p jfStreamsOfType:@"Subtitle"].count)
            [items addObject:[JFMenuItem title:@"Subtitles" value:@"›" action:^{ [menu jfPush:[me jfTrackMenu:NO]]; }]];
        for (NSNumber *rate in @[@40000000, @20000000, @12000000, @8000000, @4000000, @2000000, @1000000]) {
            NSInteger bps = rate.integerValue;
            [items addObject:[JFMenuItem title:[@"Quality: up to " stringByAppendingString:JFBitrateName(bps)]
                                         value:bps == p->_bitrate ? @"✓" : @""
                                        action:^{ JFPlayer *p2 = me; if (p2) [p2 jfRestartWith:^{ p2->_bitrate = bps; }]; }]];
        }
        return items;
    };
    m.jfFooter = [NSString stringWithFormat:@"Now playing via %@", _playLabel ?: _playMethod ?: @"—"];
    [self jfPush:m];
}

// ---- remote control (JFRemote) ----
- (void)jfRemotePause:(NSNumber *)pause {
    if (!_player || !_started || _ended) return;
    if (!pause || pause.boolValue != _paused) [self jfTogglePause];
}

- (void)jfRemoteSeek:(double)seconds {
    if (!_player || !_started || _duration <= 0) return;
    _seekTarget = MAX(0, MIN(_duration - 5, seconds));
    _seeking = YES; _ended = NO;
    [self jfShowOverlay:1e9];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(jfCommitSeek) object:nil];
    [self jfCommitSeek];
}

- (void)jfRemoteSeekBy:(double)delta { [self jfRemoteSeek:(_seeking ? _seekTarget : [self jfPosition]) + delta]; }

- (void)jfRemoteNext {
    if (!_started || _ended) return;
    _ended = YES;      // as if the episode had finished, without marking it played
    [self jfPlayNextOrClose];
}

- (void)jfRemoteStop {
    // Close the options menu too, if it's open over the player.
    BRControllerStack *stack = [self stack];
    if ([stack peekController] != self) [stack popToController:self];
    [self jfPop];
}

// ---- keys ----
- (BOOL)jfWantsRepeat:(JFKey)key { return key == JFKeyLeft || key == JFKeyRight || key == JFKeyFwd || key == JFKeyRew; }

- (BOOL)jfKey:(JFKey)key repeat:(BOOL)isRepeat {
    if (_failed) return NO;                  // Menu pops
    switch (key) {
        case JFKeySelect: case JFKeyPlayPause: [self jfTogglePause]; return YES;
        case JFKeyLeft: case JFKeyRew: [self jfSeekBy:-10 repeat:isRepeat]; return YES;
        case JFKeyRight: case JFKeyFwd: [self jfSeekBy:10 repeat:isRepeat]; return YES;
        case JFKeyUp: [self jfShowOverlay:5]; return YES;
        case JFKeyDown: case JFKeySelectHold: if (_started) [self jfOptions]; return YES;
        case JFKeyMenu:
            // First Menu press while the overlay is pinned by a pause just stops, same as otherwise.
            return NO;
        default: return NO;
    }
}

@end
