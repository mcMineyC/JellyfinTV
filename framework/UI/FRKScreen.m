// FRKScreen: the base screen. Hosts a UIKit view tree inside a BackRow controller, turns remote
// events into FRKKey callbacks, and provides overlays (spinner, notice, toast).

#import "FRKit.h"

static NSString *gPendingToast;
static NSTimeInterval gPendingToastAt;
void FRKToastNext(NSString *text) { gPendingToast = [text copy]; gPendingToastAt = [NSDate timeIntervalSinceReferenceDate]; }

@implementation FRKScreen {
    UIView *_frkRoot;
    CALayer *_frkHost;
    BOOL _frkBuilt, _frkOnStack;
    UIActivityIndicatorView *_frkSpinner;
    UILabel *_frkNoticeLabel, *_frkToastLabel;
    NSTimer *_frkRepeatTimer;
    FRKKey _frkRepeatKey;
    int _frkRepeatCount;
}

+ (instancetype)screenWithBuild:(void (^)(FRKScreen *))build {
    FRKScreen *s = [[self alloc] init];
    s.frkOnBuild = build;
    return s;
}

- (id)init {
    if ((self = [super init])) {
        CGSize size = FRKScreenSize();
        self.backgroundColor = FRKColorBG;
        self.opaque = YES;
        _frkRoot = [[UIView alloc] initWithFrame:CGRectMake(0, 0, size.width, size.height)];
        _frkRoot.backgroundColor = FRKColorBG;
        _frkRoot.clipsToBounds = YES;
        // Host our UIKit tree as a sublayer, not a subview: BackRow treats every
        // subview of a control as a BRControl (focus, activation) and would send
        // BackRow-only messages to plain UIViews.
        // A plain CALayer (no delegate) sits in between because BackRow also
        // walks sublayers and messages each layer's delegate view.
        _frkHost = [CALayer layer];
        _frkHost.frame = _frkRoot.frame;
        [_frkHost addSublayer:_frkRoot.layer];
        [self.layer addSublayer:_frkHost];
    }
    return self;
}

// BackRow layers use a bottom-left origin (geometryFlipped). Undo that for our
// tree so UIKit's top-left layout and text render the right way up.
- (void)frkFixFlip {
    CALayer *parent = _frkHost.superlayer;
    if (!parent) return;
    BOOL flipped = NO;
    for (CALayer *l = parent; l; l = l.superlayer) if (l.geometryFlipped) flipped = !flipped;
    if (_frkHost.geometryFlipped != flipped) {
        _frkHost.geometryFlipped = flipped;
        FRKLog(@"%@ root geometryFlipped=%d", [self class], flipped);
    }
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self frkFixFlip];
}

- (UIView *)frkRoot { return _frkRoot; }
- (BOOL)frkAlive { return _frkOnStack; }

- (void)frkEnsureBuilt {
    if (_frkBuilt) return;
    _frkBuilt = YES;
    @try { [self frkBuild]; }
    @catch (NSException *e) { FRKLog(@"build %@ failed: %@ %@", [self class], e, e.callStackSymbols); }
}

// Subclass hooks. The defaults call the matching block.
- (void)frkBuild { if (_frkOnBuild) _frkOnBuild(self); }
- (void)frkAppear:(BOOL)first { if (_frkOnAppear) _frkOnAppear(self, first); }
- (void)frkDisappear:(BOOL)final { if (_frkOnDisappear) _frkOnDisappear(self, final); }
- (BOOL)frkKey:(FRKKey)key repeat:(BOOL)isRepeat { return _frkOnKey ? _frkOnKey(self, key, isRepeat) : NO; }
- (void)frkKeyUp:(FRKKey)key { if (_frkOnKeyUp) _frkOnKeyUp(self, key); }
- (void)frkText:(NSString *)text { if (_frkOnText) _frkOnText(self, text); }
- (BOOL)frkWantsRepeat:(FRKKey)key {
    if (_frkWantsRepeat) return _frkWantsRepeat(self, key);
    return key == FRKKeyUp || key == FRKKeyDown || key == FRKKeyLeft || key == FRKKeyRight;
}

// ---- BackRow lifecycle ----
- (void)layoutSubcontrols {
    [super layoutSubcontrols];
    CGSize size = FRKScreenSize();
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    _frkHost.frame = CGRectMake(0, 0, size.width, size.height);
    _frkRoot.frame = _frkHost.bounds;
    [CATransaction commit];
    [self frkFixFlip];
}

- (void)wasPushed {
    [super wasPushed];
    _frkOnStack = YES;
    [self frkFixFlip];
    [self frkEnsureBuilt];
    @try { [self frkAppear:YES]; } @catch (NSException *e) { FRKLog(@"appear %@: %@", [self class], e); }
}

- (void)wasExhumed {
    [super wasExhumed];
    @try { [self frkAppear:NO]; } @catch (NSException *e) { FRKLog(@"appear %@: %@", [self class], e); }
    if (gPendingToast && [NSDate timeIntervalSinceReferenceDate] - gPendingToastAt < 10) [self frkToast:gPendingToast];
    gPendingToast = nil;
}

- (void)wasBuried {
    [self frkStopRepeat];
    @try { [self frkDisappear:NO]; } @catch (NSException *e) { FRKLog(@"disappear %@: %@", [self class], e); }
    [super wasBuried];
}

- (void)wasPopped {
    [self frkStopRepeat];
    _frkOnStack = NO;
    @try { [self frkDisappear:YES]; } @catch (NSException *e) { FRKLog(@"disappear %@: %@", [self class], e); }
    [super wasPopped];
}

- (void)controlWasDeactivated {
    [self frkStopRepeat];
    [super controlWasDeactivated];
}

- (BOOL)recreateOnReselect { return NO; }

- (void)frkPush:(BRController *)screen {
    if (!screen) return;
    [self frkStopRepeat];
    [[self stack] pushController:screen];
}

- (void)frkPop {
    [self frkStopRepeat];
    BRControllerStack *stack = [self stack];
    if ([stack peekController] == self) [stack popController];
    else [stack removeController:self];
}

// ---- events ----
static FRKKey FRKKeyForAction(int action) {
    switch (action) {
        case kBRUp: return FRKKeyUp;
        case kBRDown: return FRKKeyDown;
        case kBRLeft: return FRKKeyLeft;
        case kBRRight: return FRKKeyRight;
        case kBRSelect: return FRKKeySelect;
        case kBRMenu: return FRKKeyMenu;
        case kBRPlayPause: case kBRPause: case kBRPlay2: return FRKKeyPlayPause;
        case kBRSelectHold: return FRKKeySelectHold;
        case kBRFastFwd: case kBRFastFwd2: case kBRSkipFwd: return FRKKeyFwd;
        case kBRRewind: case kBRRewind2: case kBRSkipBack: return FRKKeyRew;
        default: return FRKKeyNone;
    }
}

- (void)frkStopRepeat {
    [_frkRepeatTimer invalidate];
    _frkRepeatTimer = nil;
    _frkRepeatKey = FRKKeyNone;
}

- (void)frkRepeatFire:(NSTimer *)timer {
    if (_frkRepeatKey == FRKKeyNone || !_frkOnStack || ++_frkRepeatCount > 400) { [self frkStopRepeat]; return; }
    @try { [self frkKey:_frkRepeatKey repeat:YES]; }
    @catch (NSException *e) { FRKLog(@"key repeat: %@", e); [self frkStopRepeat]; return; }
    if (_frkRepeatCount == 1) {
        // After the initial delay, settle into a steady repeat rate.
        [_frkRepeatTimer invalidate];
        _frkRepeatTimer = [NSTimer scheduledTimerWithTimeInterval:0.11 target:self selector:@selector(frkRepeatFire:)
                                                         userInfo:nil repeats:YES];
    }
}

- (BOOL)brEventAction:(BREvent *)event {
    @try {
        int action = [event remoteAction], value = [event value];
        FRKKey key = FRKKeyForAction(action);
        if ([FRKDebug enabled]) FRKLog(@"event action=%d value=%d orig=%u dict=%@", action, value, [event originator], [event eventDictionary]);

        // Text typed on a Bluetooth keyboard or the iOS Remote app.
        if (action == kBRKeyPress || action == kBRKeyPress42) {
            if (value == 1) {
                id s = [event eventDictionary][@"kBRKeyEventCharactersKey"];
                if ([s isKindOfClass:[NSString class]] && [s length]) { [self frkText:s]; return YES; }
            }
            return [super brEventAction:event];
        }
        if (key == FRKKeyNone) return [super brEventAction:event];

        if (value != 1) {                       // key released
            if (key == _frkRepeatKey) [self frkStopRepeat];
            [self frkKeyUp:key];
            // Swallow every release, Menu included: the Menu press already
            // popped a screen, and passing the release on to BackRow would pop
            // the screen underneath as well.
            return YES;
        }

        [self frkStopRepeat];
        BOOL handled = [self frkKey:key repeat:NO];
        if (handled && [self frkWantsRepeat:key] && _frkOnStack) {
            _frkRepeatKey = key; _frkRepeatCount = 0;
            _frkRepeatTimer = [NSTimer scheduledTimerWithTimeInterval:0.45 target:self selector:@selector(frkRepeatFire:)
                                                             userInfo:nil repeats:NO];
        }
        if (handled) return YES;
        if (key == FRKKeyMenu) { [self frkPop]; return YES; }       // default: back
        return YES;                                                 // swallow: no system focus engine here
    } @catch (NSException *e) {
        FRKLog(@"event failed in %@: %@ %@", [self class], e, e.callStackSymbols);
        return YES;
    }
}

// ---- overlays ----
- (void)frkBusy:(BOOL)busy {
    if (busy && !_frkSpinner) {
        _frkSpinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhiteLarge];
        _frkSpinner.center = CGPointMake(_frkRoot.bounds.size.width / 2, _frkRoot.bounds.size.height / 2);
        [_frkRoot addSubview:_frkSpinner];
    }
    if (busy) { [_frkRoot bringSubviewToFront:_frkSpinner]; [_frkSpinner startAnimating]; }
    else [_frkSpinner stopAnimating];
}

- (void)frkNotice:(NSString *)text {
    if (!_frkNoticeLabel) {
        _frkNoticeLabel = FRKLabel(FRKLightFont(26), FRKColorDim, 0);
        _frkNoticeLabel.textAlignment = NSTextAlignmentCenter;
        _frkNoticeLabel.frame = CGRectInset(_frkRoot.bounds, FRKP(160), FRKP(140));
        [_frkRoot addSubview:_frkNoticeLabel];
    }
    _frkNoticeLabel.text = text;
    _frkNoticeLabel.hidden = text.length == 0;
    [_frkRoot bringSubviewToFront:_frkNoticeLabel];
}

- (void)frkToast:(NSString *)text {
    if (!_frkToastLabel) {
        _frkToastLabel = FRKLabel(FRKFont(20), FRKColorText, 2);
        _frkToastLabel.textAlignment = NSTextAlignmentCenter;
        _frkToastLabel.backgroundColor = [FRKRGB(0x000000) colorWithAlphaComponent:0.85];
        _frkToastLabel.layer.cornerRadius = FRKP(8);
        _frkToastLabel.clipsToBounds = YES;
        [_frkRoot addSubview:_frkToastLabel];
    }
    CGSize rs = _frkRoot.bounds.size;
    _frkToastLabel.text = text;
    _frkToastLabel.frame = CGRectMake(rs.width * 0.2, rs.height - FRKP(130), rs.width * 0.6, FRKP(64));
    [_frkRoot bringSubviewToFront:_frkToastLabel];
    _frkToastLabel.alpha = 1;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(frkHideToast) object:nil];
    [self performSelector:@selector(frkHideToast) withObject:nil afterDelay:text.length > 60 ? 6.0 : 3.0];
}

- (void)frkHideToast {
    [UIView animateWithDuration:0.3 animations:^{ self->_frkToastLabel.alpha = 0; }];
}

- (void)dealloc {
    [_frkRepeatTimer invalidate];
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
}

@end
