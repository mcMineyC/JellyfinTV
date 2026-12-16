// FRKPlayer: generic full-screen video player. AVPlayer does the work, which on the A5 means
// VideoToolbox hardware H.264 decode. Controls are an overlay that can be switched off entirely.

#import "FRKit.h"
#include <unistd.h>

static void *kFRKPlayerCtx = &kFRKPlayerCtx;
static __weak FRKPlayer *gFRKActivePlayer;      // target of the debug `vframe` command

NSString *FRKClockString(double seconds) {
    if (!isfinite(seconds) || seconds < 0) seconds = 0;
    long t = (long)seconds, h = t / 3600, m = (t % 3600) / 60, s = t % 60;
    return h ? [NSString stringWithFormat:@"%ld:%02ld:%02ld", h, m, s] : [NSString stringWithFormat:@"%ld:%02ld", m, s];
}

@implementation FRKPlayer {
    NSURL *_url;
    AVPlayer *_player;
    AVPlayerItem *_item;
    AVPlayerLayer *_layer;
    AVPlayerItemVideoOutput *_debugOutput;
    NSTimer *_tick;
    NSUInteger _gen;
    BOOL _observing, _started, _paused, _ended, _failed, _stopped, _initialSeek, _seeking, _resumeOnAppear;
    double _duration, _seekTarget, _lastPos;
    int _seekStreak;
    NSTimeInterval _overlayUntil, _lastMoved, _lastActivity;

    UIView *_overlay, *_barBack, *_barFill, *_barKnob;
    UILabel *_titleLabel, *_subLabel, *_elapsed, *_remaining, *_state, *_hintLabel;
}

- (instancetype)initWithURL:(NSURL *)url title:(NSString *)title subtitle:(NSString *)subtitle {
    if ((self = [super init])) {
        _url = url;
        _frkTitle = [title copy];
        _frkSubtitle = [subtitle copy];
        _frkShowsControls = YES;
        _frkAutoPlay = YES;
        _frkSeekStep = 10;
        _frkControlsTimeout = 5;
        _frkKeepsScreenAwake = YES;
    }
    return self;
}

- (void)dealloc {
    [_tick invalidate];
    [self frkTeardown];
}

// ---- state ----
- (double)frkDuration { return _duration; }
- (BOOL)frkPaused { return _paused; }
- (BOOL)frkStarted { return _started; }

- (double)frkPosition {
    if (_seeking) return _seekTarget;
    // Until the jump to the resume point lands, currentTime is 0.
    if (!_player || !_started || _initialSeek) return _frkStartSeconds;
    double t = CMTimeGetSeconds(_player.currentTime);
    return isfinite(t) ? MAX(0, t) : _frkStartSeconds;
}

- (void)setFrkTitle:(NSString *)title { _frkTitle = [title copy]; _titleLabel.text = _frkTitle; }
- (void)setFrkSubtitle:(NSString *)subtitle { _frkSubtitle = [subtitle copy]; _subLabel.text = _frkSubtitle; }
- (void)setFrkHint:(NSString *)hint { _frkHint = [hint copy]; _hintLabel.text = [self frkHintText]; }

- (void)setFrkShowsControls:(BOOL)show {
    _frkShowsControls = show;
    if (!show) _overlay.hidden = YES;
    else if (_started) [self frkShowControls:3];
}

- (NSString *)frkHintText {
    if (_frkHint) return _frkHint;
    NSString *options = _frkOnOptions ? @"      ▼\uFE0E Options" : @"";
    return [NSString stringWithFormat:@"◀\uFE0E ▶\uFE0E Seek      Select: Pause%@      Menu: Stop", options];
}

// ---- view ----
- (void)frkBuild {
    [super frkBuild];
    CGSize s = self.frkRoot.bounds.size;
    self.frkRoot.backgroundColor = [UIColor blackColor];
    _layer = [AVPlayerLayer layer];
    _layer.frame = self.frkRoot.bounds;
    _layer.videoGravity = AVLayerVideoGravityResizeAspect;
    _layer.actions = @{@"contents": [NSNull null], @"bounds": [NSNull null], @"position": [NSNull null]};
    [self.frkRoot.layer addSublayer:_layer];

    _overlay = [[UIView alloc] initWithFrame:self.frkRoot.bounds];
    _overlay.hidden = YES;
    [self.frkRoot addSubview:_overlay];
    CAGradientLayer *grad = [CAGradientLayer layer];
    grad.frame = CGRectMake(0, s.height - FRKP(260), s.width, FRKP(260));
    grad.colors = @[(id)[UIColor clearColor].CGColor, (id)[[UIColor blackColor] colorWithAlphaComponent:0.85].CGColor];
    [_overlay.layer addSublayer:grad];

    CGFloat x = FRKP(80), w = s.width - FRKP(160);
    _titleLabel = FRKLabel(FRKFont(28), FRKColorText, 1);
    _titleLabel.frame = CGRectMake(x, s.height - FRKP(190), w - FRKP(200), FRKP(36));
    _titleLabel.text = _frkTitle;
    [_overlay addSubview:_titleLabel];
    _subLabel = FRKLabel(FRKFont(18), FRKRGB(0xc8c8d0), 1);
    _subLabel.frame = CGRectMake(x, s.height - FRKP(152), w - FRKP(200), FRKP(24));
    _subLabel.text = _frkSubtitle;
    [_overlay addSubview:_subLabel];
    _state = FRKLabel(FRKFont(20), FRKColorText, 1);
    _state.textAlignment = NSTextAlignmentRight;
    _state.frame = CGRectMake(x + w - FRKP(260), s.height - FRKP(186), FRKP(260), FRKP(30));
    [_overlay addSubview:_state];

    _barBack = [[UIView alloc] initWithFrame:CGRectMake(x, s.height - FRKP(112), w, FRKP(6))];
    _barBack.backgroundColor = [[UIColor whiteColor] colorWithAlphaComponent:0.3];
    _barBack.layer.cornerRadius = FRKP(3);
    [_overlay addSubview:_barBack];
    _barFill = [[UIView alloc] initWithFrame:CGRectMake(x, s.height - FRKP(112), 0, FRKP(6))];
    _barFill.backgroundColor = FRKColorAccent;
    _barFill.layer.cornerRadius = FRKP(3);
    [_overlay addSubview:_barFill];
    _barKnob = [[UIView alloc] initWithFrame:CGRectMake(0, 0, FRKP(16), FRKP(16))];
    _barKnob.backgroundColor = [UIColor whiteColor];
    _barKnob.layer.cornerRadius = FRKP(8);
    [_overlay addSubview:_barKnob];

    _elapsed = FRKLabel(FRKFont(18), FRKColorText, 1);
    _elapsed.frame = CGRectMake(x, s.height - FRKP(96), FRKP(200), FRKP(24));
    [_overlay addSubview:_elapsed];
    _remaining = FRKLabel(FRKFont(18), FRKColorText, 1);
    _remaining.textAlignment = NSTextAlignmentRight;
    _remaining.frame = CGRectMake(x + w - FRKP(200), s.height - FRKP(96), FRKP(200), FRKP(24));
    [_overlay addSubview:_remaining];
    _hintLabel = FRKLabel(FRKFont(15), FRKColorDim, 1);
    _hintLabel.textAlignment = NSTextAlignmentCenter;
    _hintLabel.text = [self frkHintText];
    _hintLabel.frame = CGRectMake(x, s.height - FRKP(56), w, FRKP(20));
    [_overlay addSubview:_hintLabel];
}

- (void)frkAppear:(BOOL)first {
    [super frkAppear:first];
    if (first) {
        gFRKActivePlayer = self;
        NSError *e = nil;
        [[AVAudioSession sharedInstance] setCategory:AVAudioSessionCategoryPlayback error:&e];
        [[AVAudioSession sharedInstance] setActive:YES error:&e];
        _tick = [NSTimer scheduledTimerWithTimeInterval:0.5 target:self selector:@selector(frkTick) userInfo:nil repeats:YES];
        [self frkRegisterDebug];
        [self frkOpen];
    } else if (_player && !_failed && _resumeOnAppear) {
        // Back from a screen pushed over the player (e.g. an options menu).
        _paused = NO;
        [_player play];
        [self frkShowControls:4];
    }
}

- (void)frkDisappear:(BOOL)final {
    if (final) [self frkShutdown];
    else if (_player) {
        _resumeOnAppear = _started && !_paused && !_failed;
        _paused = YES;
        [_player pause];
    }
    [super frkDisappear:final];
}

// ---- stream setup ----
- (void)frkLoadURL:(NSURL *)url title:(NSString *)title subtitle:(NSString *)subtitle startSeconds:(double)start {
    _url = url;
    self.frkTitle = title;
    self.frkSubtitle = subtitle;
    _frkStartSeconds = start;
    _duration = 0;
    _stopped = NO;
    if (_layer) [self frkOpen];       // otherwise frkAppear: opens it
}

- (void)frkOpen {
    ++_gen;
    [self frkTeardown];
    _failed = NO; _ended = NO; _started = NO; _seeking = NO; _initialSeek = NO; _paused = NO;
    [self frkNotice:nil];
    if (!_url) {
        [self frkFail:[NSError errorWithDomain:@"FRKPlayer" code:1
                                      userInfo:@{NSLocalizedDescriptionKey: @"No video address."}]];
        return;
    }
    [self frkBusy:YES];
    _state.text = @"Loading…";
    _overlayUntil = [NSDate timeIntervalSinceReferenceDate] + 1e9;
    if (_frkShowsControls) { _overlay.hidden = NO; _overlay.alpha = 1; [self frkUpdateOverlay]; }

    _item = [AVPlayerItem playerItemWithURL:_url];
    [_item addObserver:self forKeyPath:@"status" options:0 context:kFRKPlayerCtx];
    _observing = YES;
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(frkItemEnded:) name:AVPlayerItemDidPlayToEndTimeNotification object:_item];
    [nc addObserver:self selector:@selector(frkItemFailed:) name:AVPlayerItemFailedToPlayToEndTimeNotification object:_item];
    _player = [AVPlayer playerWithPlayerItem:_item];
    _player.actionAtItemEnd = AVPlayerActionAtItemEndPause;
    _layer.player = _player;
    if ([FRKDebug enabled]) {
        // Screen captures don't include the hardware video layer; this lets `vframe` grab a decoded frame.
        _debugOutput = [[AVPlayerItemVideoOutput alloc] initWithPixelBufferAttributes:
                        @{(id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA)}];
        [_item addOutput:_debugOutput];
    }
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context != kFRKPlayerCtx) { [super observeValueForKeyPath:keyPath ofObject:object change:change context:context]; return; }
    dispatch_async(dispatch_get_main_queue(), ^{
        if (object != self->_item || self->_stopped) return;
        if (self->_item.status == AVPlayerItemStatusReadyToPlay && !self->_started) {
            self->_started = YES;
            double d = CMTimeGetSeconds(self->_item.duration);
            if (isfinite(d) && d > 1) self->_duration = d;
            FRKLog(@"player ready: duration %.0fs", self->_duration);
            void (^go)(void) = ^{
                if (self->_stopped) return;
                self->_paused = !self->_frkAutoPlay;
                if (self->_frkAutoPlay) [self->_player play];
                if (self->_frkOnReady) self->_frkOnReady(self, self->_duration);
                [self frkShowControls:self->_paused ? 1e9 : self->_frkControlsTimeout];
            };
            if (self->_frkStartSeconds > 1) {
                self->_initialSeek = YES;
                [self->_player seekToTime:CMTimeMakeWithSeconds(self->_frkStartSeconds, 600) completionHandler:^(BOOL finished) {
                    dispatch_async(dispatch_get_main_queue(), ^{ self->_initialSeek = NO; go(); });
                }];
            } else go();
        } else if (self->_item.status == AVPlayerItemStatusFailed) {
            [self frkFail:self->_item.error];
        }
    });
}

- (void)frkItemEnded:(NSNotification *)n {
    dispatch_async(dispatch_get_main_queue(), ^{ [self frkFinish]; });
}

- (void)frkItemFailed:(NSNotification *)n {
    NSError *e = n.userInfo[AVPlayerItemFailedToPlayToEndTimeErrorKey];
    dispatch_async(dispatch_get_main_queue(), ^{ [self frkFail:e]; });
}

- (void)frkFinish {
    if (_stopped || _ended) return;
    _ended = YES;
    if (_frkOnEnd) _frkOnEnd(self); else [self frkPop];
}

- (void)frkFail:(NSError *)error {
    if (_stopped || _failed) return;
    FRKLog(@"player error: %@", error);
    _failed = YES;
    [self frkBusy:NO];
    [self frkTeardown];
    _overlay.hidden = YES;
    if (_frkOnError) _frkOnError(self, error);
    else [self frkNotice:[NSString stringWithFormat:@"Playback failed.\n%@\n\nPress Menu to go back.",
                          error.localizedDescription ?: @""]];
}

- (void)frkTeardown {
    if (_observing) { [_item removeObserver:self forKeyPath:@"status" context:kFRKPlayerCtx]; _observing = NO; }
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];   // by name: BackRow has its own observers on us
    [nc removeObserver:self name:AVPlayerItemDidPlayToEndTimeNotification object:nil];
    [nc removeObserver:self name:AVPlayerItemFailedToPlayToEndTimeNotification object:nil];
    _debugOutput = nil;
    [_player pause];
    _layer.player = nil;
    _player = nil; _item = nil;
}

- (void)frkShutdown {
    if (_stopped) return;
    double pos = [self frkPosition];
    _stopped = YES;
    if (gFRKActivePlayer == self) gFRKActivePlayer = nil;
    [_tick invalidate]; _tick = nil;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(frkCommitSeek) object:nil];
    [self frkTeardown];
    [[AVAudioSession sharedInstance] setActive:NO withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation error:NULL];
    if (_frkOnStop) _frkOnStop(self, pos);
}

// ---- periodic work ----
- (void)frkTick {
    if (_stopped) return;
    // If BackRow tore us down without a pop (e.g. Menu held to go home), stop playing.
    if (self.window == nil && _player && ![[self stack] controllers].count) { [self frkShutdown]; return; }
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    BOOL playing = _player && _started && !_paused && !_failed;
    if (playing) {
        if (_frkKeepsScreenAwake && now - _lastActivity > 20) {
            _lastActivity = now;
            @try {
                [[BRC(ATVScreenSaverManager) singleton] _updateActivity:nil];
                [BRC(BRBackgroundTaskManager) holdOffBackgroundTasks];
            } @catch (NSException *e) {}
        }
        // iOS 8's AVPlayer doesn't resume by itself after a stall.
        if (_player.rate == 0 && !_seeking && !_ended &&
            (_item.playbackLikelyToKeepUp || _item.playbackBufferFull)) [_player play];
        // Some streams end a little short of their advertised duration and never post the end
        // notification. Treat a stall at the very end as the end.
        double pos = [self frkPosition];
        if (fabs(pos - _lastPos) > 0.05 || _seeking) { _lastPos = pos; _lastMoved = now; }
        else if (!_ended && _duration > 0 && _duration - pos < 15 && now - _lastMoved > 4) {
            FRKLog(@"player: stream stopped %.1fs before its end; treating as finished", _duration - pos);
            [self frkFinish];
        }
        [self frkBusy:(_player.rate == 0 || !_item.playbackLikelyToKeepUp) && !_ended];
    } else if (_started) {
        [self frkBusy:NO];
    }
    if (_started && _frkOnProgress) _frkOnProgress(self, [self frkPosition], _duration, _paused);
    if (!_overlay.hidden) [self frkUpdateOverlay];
    if (now > _overlayUntil && playing && !_seeking && !_overlay.hidden) {
        [UIView animateWithDuration:0.3 animations:^{ self->_overlay.alpha = 0; }
                         completion:^(BOOL f) { if (self->_overlay.alpha == 0) self->_overlay.hidden = YES; }];
    }
}

// ---- overlay ----
- (void)frkShowControls:(NSTimeInterval)seconds {
    if (!_frkShowsControls || _failed || !_overlay) return;
    _overlayUntil = [NSDate timeIntervalSinceReferenceDate] + seconds;
    _overlay.hidden = NO;
    _overlay.alpha = 1;
    [self frkUpdateOverlay];
}

- (void)frkUpdateOverlay {
    double pos = [self frkPosition], dur = MAX(_duration, 1);
    double frac = MAX(0, MIN(1, pos / dur));
    CGRect b = _barBack.frame;
    _barFill.frame = CGRectMake(b.origin.x, b.origin.y, b.size.width * frac, b.size.height);
    _barKnob.center = CGPointMake(b.origin.x + b.size.width * frac, CGRectGetMidY(b));
    _elapsed.text = FRKClockString(pos);
    _remaining.text = _duration > 0 ? [@"-" stringByAppendingString:FRKClockString(MAX(0, _duration - pos))] : @"";
    if (_started) _state.text = _seeking ? @"Seeking" : _paused ? @"Paused" : _ended ? @"Finished" : @"";
}

// ---- transport ----
- (void)frkPlay { if (_paused) [self frkTogglePause]; }
- (void)frkPause { if (!_paused) [self frkTogglePause]; }

- (void)frkTogglePause {
    if (!_player || !_started || _ended) return;
    _paused = !_paused;
    if (_paused) [_player pause]; else [_player play];
    [self frkShowControls:_paused ? 1e9 : 3];
}

- (void)frkSeekBy:(double)delta { [self frkSeek:delta repeat:NO]; }

- (void)frkSeek:(double)delta repeat:(BOOL)isRepeat {
    if (!_player || !_started || _duration <= 0) return;
    // Holding the button accelerates: single steps become 3x, then 6x.
    _seekStreak = isRepeat ? _seekStreak + 1 : 0;
    double mult = _seekStreak > 25 ? 6 : _seekStreak > 8 ? 3 : 1;
    if (!_seeking) { _seekTarget = [self frkPosition]; _seeking = YES; }
    _seekTarget = MAX(0, MIN(_duration - 5, _seekTarget + delta * mult));
    _ended = NO;
    [self frkShowControls:1e9];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(frkCommitSeek) object:nil];
    [self performSelector:@selector(frkCommitSeek) withObject:nil afterDelay:0.7];
}

- (void)frkSeekTo:(double)seconds {
    if (!_player || !_started || _duration <= 0) return;
    _seekTarget = MAX(0, MIN(_duration - 5, seconds));
    _seeking = YES; _ended = NO;
    [self frkShowControls:1e9];
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(frkCommitSeek) object:nil];
    [self frkCommitSeek];
}

- (void)frkCommitSeek {
    if (!_seeking || !_player) { _seeking = NO; return; }
    double target = _seekTarget;
    NSUInteger gen = _gen;
    [self frkBusy:YES];
    [_player seekToTime:CMTimeMakeWithSeconds(target, 600) completionHandler:^(BOOL finished) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (gen != self->_gen || self->_stopped) return;
            if (fabs(self->_seekTarget - target) > 0.01) return;   // a newer seek is pending
            self->_seeking = NO;
            if (!self->_paused) [self->_player play];
            [self frkShowControls:3];
        });
    }];
}

// ---- keys ----
- (BOOL)frkWantsRepeat:(FRKKey)key {
    return key == FRKKeyLeft || key == FRKKeyRight || key == FRKKeyFwd || key == FRKKeyRew;
}

- (BOOL)frkKey:(FRKKey)key repeat:(BOOL)isRepeat {
    if ([super frkKey:key repeat:isRepeat]) return YES;      // a frkOnKey block gets first say
    if (_failed) return NO;                                  // Menu pops
    switch (key) {
        case FRKKeySelect: case FRKKeyPlayPause: [self frkTogglePause]; return YES;
        case FRKKeyLeft: case FRKKeyRew: [self frkSeek:-_frkSeekStep repeat:isRepeat]; return YES;
        case FRKKeyRight: case FRKKeyFwd: [self frkSeek:_frkSeekStep repeat:isRepeat]; return YES;
        case FRKKeyUp: [self frkShowControls:_frkControlsTimeout]; return YES;
        case FRKKeyDown: case FRKKeySelectHold:
            if (_frkOnOptions) { if (_started) _frkOnOptions(self); }
            else [self frkShowControls:_frkControlsTimeout];
            return YES;
        default: return NO;                                  // Menu: stop
    }
}

// ---- debug ----
- (void)frkRegisterDebug {
    if (![FRKDebug enabled]) return;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [FRKDebug registerCommand:@"vframe" handler:^(NSArray *args) { [gFRKActivePlayer frkDebugFrame]; }];
    });
}

- (void)frkDebugFrame {
    if (!_debugOutput || !_item) { FRKLog(@"vframe: no player output"); return; }
    CMTime t = _item.currentTime;
    CVPixelBufferRef pb = [_debugOutput copyPixelBufferForItemTime:t itemTimeForDisplay:NULL];
    if (!pb) { FRKLog(@"vframe: no frame at %.2f", CMTimeGetSeconds(t)); return; }
    CVPixelBufferLockBaseAddress(pb, kCVPixelBufferLock_ReadOnly);
    size_t w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb);
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(CVPixelBufferGetBaseAddress(pb), w, h, 8, CVPixelBufferGetBytesPerRow(pb), cs,
                                             kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst);
    CGImageRef img = CGBitmapContextCreateImage(ctx);
    NSString *prefix = FRKRuntimeConfig().debugPrefix ?: @"frk";
    NSString *path = [NSString stringWithFormat:@"/var/mobile/Library/Caches/%@vframe.jpg", prefix];
    [UIImageJPEGRepresentation([UIImage imageWithCGImage:img], 0.7) writeToFile:path atomically:YES];
    CGImageRelease(img); CGContextRelease(ctx); CGColorSpaceRelease(cs);
    CVPixelBufferUnlockBaseAddress(pb, kCVPixelBufferLock_ReadOnly);
    CVPixelBufferRelease(pb);
    FRKLog(@"vframe %zux%zu at %.2f -> %@", w, h, CMTimeGetSeconds(t), path);
}

@end
