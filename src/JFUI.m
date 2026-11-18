// Shared UI: metrics, image loading, the base screen (remote events), tiles.

#import "JF.h"

// ---- metrics & style ---------------------------------------------------------
CGSize JFScreenSize(void) {
    static CGSize size; static dispatch_once_t once;
    dispatch_once(&once, ^{
        Class w = BRC(BRWindow);
        if (w) size = [w interfaceFrame].size;
        if (size.width < 100 || size.height < 100) size = [UIScreen mainScreen].bounds.size;
        JFLog(@"interface %.0fx%.0f screen scale %.1f", size.width, size.height, [UIScreen mainScreen].scale);
    });
    return size;
}

CGFloat JFP(CGFloat v) { return floor(v * JFScreenSize().height / 720.0 + 0.5); }
// Named fonts on purpose: the system UI font has no usable glyphs inside
// AppleTV.app on 8.4.x (renders as missing-glyph boxes).
UIFont *JFFont(CGFloat s) { return [UIFont fontWithName:@"HelveticaNeue" size:JFP(s)] ?: [UIFont systemFontOfSize:JFP(s)]; }
UIFont *JFBoldFont(CGFloat s) { return [UIFont fontWithName:@"HelveticaNeue-Medium" size:JFP(s)] ?: [UIFont boldSystemFontOfSize:JFP(s)]; }
UIFont *JFLightFont(CGFloat s) { return [UIFont fontWithName:@"HelveticaNeue-Light" size:JFP(s)] ?: JFFont(s); }

UIColor *JFRGB(uint32_t hex) {
    return [UIColor colorWithRed:((hex >> 16) & 0xff) / 255.0 green:((hex >> 8) & 0xff) / 255.0
                            blue:(hex & 0xff) / 255.0 alpha:1];
}

UILabel *JFLabel(UIFont *font, UIColor *color, NSInteger lines) {
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectZero];
    l.font = font; l.textColor = color; l.numberOfLines = lines;
    l.backgroundColor = [UIColor clearColor];
    l.lineBreakMode = NSLineBreakByTruncatingTail;
    return l;
}

// ---- images ------------------------------------------------------------------
static char kJFImageURLKey;

@implementation JFImages

+ (NSCache *)cache {
    static NSCache *c; static dispatch_once_t once;
    dispatch_once(&once, ^{
        c = [[NSCache alloc] init];
        c.totalCostLimit = 48 * 1024 * 1024;   // decoded bytes; the box has 512MB total
    });
    return c;
}

+ (NSURLSession *)session {
    static NSURLSession *s; static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration defaultSessionConfiguration];
        cfg.HTTPMaximumConnectionsPerHost = 4;
        cfg.timeoutIntervalForRequest = 30;
        cfg.URLCache = [[NSURLCache alloc] initWithMemoryCapacity:0 diskCapacity:64 * 1024 * 1024
                                                         diskPath:@"JellyfinTVImages"];
        s = [NSURLSession sessionWithConfiguration:cfg];
    });
    return s;
}

// Decode off the main thread so scrolling stays smooth on the single-core A5.
+ (UIImage *)decode:(NSData *)data {
    UIImage *img = [UIImage imageWithData:data];
    if (!img) return nil;
    CGSize size = img.size;
    if (size.width < 1 || size.height < 1) return nil;
    UIGraphicsBeginImageContextWithOptions(size, YES, 1);
    [img drawInRect:CGRectMake(0, 0, size.width, size.height)];
    UIImage *out = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return out ?: img;
}

+ (void)load:(NSURL *)url into:(UIImageView *)view {
    objc_setAssociatedObject(view, &kJFImageURLKey, url, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!url) { view.image = nil; return; }
    UIImage *cached = [[self cache] objectForKey:url];
    if (cached) { view.image = cached; return; }
    view.image = nil;
    __weak UIImageView *weakView = view;
    [[[self session] dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        if (err || !data.length || [(NSHTTPURLResponse *)resp statusCode] != 200) return;
        UIImage *img = [self decode:data];
        if (!img) return;
        [[self cache] setObject:img forKey:url cost:(NSUInteger)(img.size.width * img.size.height * 4)];
        dispatch_async(dispatch_get_main_queue(), ^{
            UIImageView *v = weakView;
            if (!v || ![objc_getAssociatedObject(v, &kJFImageURLKey) isEqual:url]) return;
            v.image = img;
            v.alpha = 0;
            [UIView animateWithDuration:0.2 animations:^{ v.alpha = 1; }];
        });
    }] resume];
}

@end

// ---- base screen -------------------------------------------------------------
static NSString *gJFPendingToast;
static NSTimeInterval gJFPendingToastAt;
void JFToastNext(NSString *text) { gJFPendingToast = [text copy]; gJFPendingToastAt = [NSDate timeIntervalSinceReferenceDate]; }

@implementation JFScreen {
    UIView *_jfRoot;
    CALayer *_jfHost;
    BOOL _jfBuilt, _jfOnStack;
    UIActivityIndicatorView *_jfSpinner;
    UILabel *_jfNoticeLabel, *_jfToastLabel;
    NSTimer *_jfRepeatTimer;
    JFKey _jfRepeatKey;
    int _jfRepeatCount;
}

- (id)init {
    if ((self = [super init])) {
        CGSize size = JFScreenSize();
        self.backgroundColor = JFColorBG;
        self.opaque = YES;
        _jfRoot = [[UIView alloc] initWithFrame:CGRectMake(0, 0, size.width, size.height)];
        _jfRoot.backgroundColor = JFColorBG;
        _jfRoot.clipsToBounds = YES;
        // Host our UIKit tree as a sublayer, not a subview: BackRow treats every
        // subview of a control as a BRControl (focus, activation) and would send
        // BackRow-only messages to plain UIViews.
        // A plain CALayer (no delegate) sits in between because BackRow also
        // walks sublayers and messages each layer's delegate view.
        _jfHost = [CALayer layer];
        _jfHost.frame = _jfRoot.frame;
        [_jfHost addSublayer:_jfRoot.layer];
        [self.layer addSublayer:_jfHost];
    }
    return self;
}

// BackRow layers use a bottom-left origin (geometryFlipped). Undo that for our
// tree so UIKit's top-left layout and text render the right way up.
- (void)jfFixFlip {
    CALayer *parent = _jfHost.superlayer;
    if (!parent) return;
    BOOL flipped = NO;
    for (CALayer *l = parent; l; l = l.superlayer) if (l.geometryFlipped) flipped = !flipped;
    if (_jfHost.geometryFlipped != flipped) {
        _jfHost.geometryFlipped = flipped;
        JFLog(@"%@ root geometryFlipped=%d", [self class], flipped);
    }
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self jfFixFlip];
}

- (UIView *)jfRoot { return _jfRoot; }
- (BOOL)jfAlive { return _jfOnStack; }

- (void)jfEnsureBuilt {
    if (_jfBuilt) return;
    _jfBuilt = YES;
    @try { [self jfBuild]; }
    @catch (NSException *e) { JFLog(@"build %@ failed: %@ %@", [self class], e, e.callStackSymbols); }
}

// Subclass hooks.
- (void)jfBuild {}
- (void)jfAppear:(BOOL)first {}
- (void)jfDisappear:(BOOL)final {}
- (BOOL)jfKey:(JFKey)key repeat:(BOOL)isRepeat { return NO; }
- (void)jfKeyUp:(JFKey)key {}
- (void)jfText:(NSString *)text {}
- (BOOL)jfWantsRepeat:(JFKey)key {
    return key == JFKeyUp || key == JFKeyDown || key == JFKeyLeft || key == JFKeyRight;
}

// ---- BackRow lifecycle ----
- (void)layoutSubcontrols {
    [super layoutSubcontrols];
    CGSize size = JFScreenSize();
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    _jfHost.frame = CGRectMake(0, 0, size.width, size.height);
    _jfRoot.frame = _jfHost.bounds;
    [CATransaction commit];
    [self jfFixFlip];
}

- (void)wasPushed {
    [super wasPushed];
    _jfOnStack = YES;
    [self jfFixFlip];
    [self jfEnsureBuilt];
    @try { [self jfAppear:YES]; } @catch (NSException *e) { JFLog(@"appear %@: %@", [self class], e); }
}

- (void)wasExhumed {
    [super wasExhumed];
    @try { [self jfAppear:NO]; } @catch (NSException *e) { JFLog(@"appear %@: %@", [self class], e); }
    if (gJFPendingToast && [NSDate timeIntervalSinceReferenceDate] - gJFPendingToastAt < 10) [self jfToast:gJFPendingToast];
    gJFPendingToast = nil;
}

- (void)wasBuried {
    [self jfStopRepeat];
    @try { [self jfDisappear:NO]; } @catch (NSException *e) { JFLog(@"disappear %@: %@", [self class], e); }
    [super wasBuried];
}

- (void)wasPopped {
    [self jfStopRepeat];
    _jfOnStack = NO;
    @try { [self jfDisappear:YES]; } @catch (NSException *e) { JFLog(@"disappear %@: %@", [self class], e); }
    [super wasPopped];
}

- (void)controlWasDeactivated {
    [self jfStopRepeat];
    [super controlWasDeactivated];
}

- (BOOL)recreateOnReselect { return NO; }

- (void)jfPush:(BRController *)screen {
    if (!screen) return;
    [self jfStopRepeat];
    [[self stack] pushController:screen];
}

- (void)jfPop {
    [self jfStopRepeat];
    BRControllerStack *stack = [self stack];
    if ([stack peekController] == self) [stack popController];
    else [stack removeController:self];
}

// ---- events ----
static JFKey JFKeyForAction(int action) {
    switch (action) {
        case kBRUp: return JFKeyUp;
        case kBRDown: return JFKeyDown;
        case kBRLeft: return JFKeyLeft;
        case kBRRight: return JFKeyRight;
        case kBRSelect: return JFKeySelect;
        case kBRMenu: return JFKeyMenu;
        case kBRPlayPause: case kBRPause: case kBRPlay2: return JFKeyPlayPause;
        case kBRSelectHold: return JFKeySelectHold;
        case kBRFastFwd: case kBRFastFwd2: case kBRSkipFwd: return JFKeyFwd;
        case kBRRewind: case kBRRewind2: case kBRSkipBack: return JFKeyRew;
        default: return JFKeyNone;
    }
}

- (void)jfStopRepeat {
    [_jfRepeatTimer invalidate];
    _jfRepeatTimer = nil;
    _jfRepeatKey = JFKeyNone;
}

- (void)jfRepeatFire:(NSTimer *)timer {
    if (_jfRepeatKey == JFKeyNone || !_jfOnStack || ++_jfRepeatCount > 400) { [self jfStopRepeat]; return; }
    @try { [self jfKey:_jfRepeatKey repeat:YES]; }
    @catch (NSException *e) { JFLog(@"key repeat: %@", e); [self jfStopRepeat]; return; }
    if (_jfRepeatCount == 1) {
        // After the initial delay, settle into a steady repeat rate.
        [_jfRepeatTimer invalidate];
        _jfRepeatTimer = [NSTimer scheduledTimerWithTimeInterval:0.11 target:self selector:@selector(jfRepeatFire:)
                                                        userInfo:nil repeats:YES];
    }
}

- (BOOL)brEventAction:(BREvent *)event {
    @try {
        int action = [event remoteAction], value = [event value];
        JFKey key = JFKeyForAction(action);
        static int debug = -1;
        if (debug < 0) debug = access("/var/mobile/Library/Caches/jfdebug", F_OK) == 0;
        if (debug) JFLog(@"event action=%d value=%d orig=%u dict=%@", action, value, [event originator], [event eventDictionary]);

        // Text typed on a Bluetooth keyboard or the iOS Remote app.
        if (action == kBRKeyPress || action == kBRKeyPress42) {
            if (value == 1) {
                id s = [event eventDictionary][@"kBRKeyEventCharactersKey"];
                if ([s isKindOfClass:[NSString class]] && [s length]) { [self jfText:s]; return YES; }
            }
            return [super brEventAction:event];
        }
        if (key == JFKeyNone) return [super brEventAction:event];

        if (value != 1) {                       // key released
            if (key == _jfRepeatKey) [self jfStopRepeat];
            [self jfKeyUp:key];
            // Swallow every release, Menu included: the Menu press already
            // popped a screen, and passing the release on to BackRow would pop
            // the screen underneath as well.
            return YES;
        }

        [self jfStopRepeat];
        BOOL handled = [self jfKey:key repeat:NO];
        if (handled && [self jfWantsRepeat:key] && _jfOnStack) {
            _jfRepeatKey = key; _jfRepeatCount = 0;
            _jfRepeatTimer = [NSTimer scheduledTimerWithTimeInterval:0.45 target:self selector:@selector(jfRepeatFire:)
                                                            userInfo:nil repeats:NO];
        }
        if (handled) return YES;
        if (key == JFKeyMenu) { [self jfPop]; return YES; }        // default: back
        return YES;                                                 // swallow: no system focus engine here
    } @catch (NSException *e) {
        JFLog(@"event failed in %@: %@ %@", [self class], e, e.callStackSymbols);
        return YES;
    }
}

// ---- overlays ----
- (void)jfBusy:(BOOL)busy {
    if (busy && !_jfSpinner) {
        _jfSpinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhiteLarge];
        _jfSpinner.center = CGPointMake(_jfRoot.bounds.size.width / 2, _jfRoot.bounds.size.height / 2);
        [_jfRoot addSubview:_jfSpinner];
    }
    if (busy) { [_jfRoot bringSubviewToFront:_jfSpinner]; [_jfSpinner startAnimating]; }
    else [_jfSpinner stopAnimating];
}

- (void)jfNotice:(NSString *)text {
    if (!_jfNoticeLabel) {
        _jfNoticeLabel = JFLabel(JFLightFont(26), JFColorDim, 0);
        _jfNoticeLabel.textAlignment = NSTextAlignmentCenter;
        _jfNoticeLabel.frame = CGRectInset(_jfRoot.bounds, JFP(160), JFP(140));
        [_jfRoot addSubview:_jfNoticeLabel];
    }
    _jfNoticeLabel.text = text;
    _jfNoticeLabel.hidden = text.length == 0;
    [_jfRoot bringSubviewToFront:_jfNoticeLabel];
}

- (void)jfToast:(NSString *)text {
    if (!_jfToastLabel) {
        _jfToastLabel = JFLabel(JFFont(20), JFColorText, 2);
        _jfToastLabel.textAlignment = NSTextAlignmentCenter;
        _jfToastLabel.backgroundColor = [JFRGB(0x000000) colorWithAlphaComponent:0.85];
        _jfToastLabel.layer.cornerRadius = JFP(8);
        _jfToastLabel.clipsToBounds = YES;
        [_jfRoot addSubview:_jfToastLabel];
    }
    CGSize rs = _jfRoot.bounds.size;
    _jfToastLabel.text = text;
    _jfToastLabel.frame = CGRectMake(rs.width * 0.2, rs.height - JFP(130), rs.width * 0.6, JFP(64));
    [_jfRoot bringSubviewToFront:_jfToastLabel];
    _jfToastLabel.alpha = 1;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(jfHideToast) object:nil];
    [self performSelector:@selector(jfHideToast) withObject:nil afterDelay:text.length > 60 ? 6.0 : 3.0];
}

- (void)jfHideToast {
    [UIView animateWithDuration:0.3 animations:^{ self->_jfToastLabel.alpha = 0; }];
}

- (void)dealloc {
    [_jfRepeatTimer invalidate];
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
}

@end

// ---- tile --------------------------------------------------------------------
@implementation JFTile {
    JFTileStyle _style;
    UIView *_art;               // scaled as a unit when focused
    UIImageView *_image;
    UILabel *_placeholder, *_title, *_sub, *_badge;
    UIView *_progressBack, *_progressFill;
    BOOL _lit;
    NSDictionary *_item;
}

+ (CGSize)artSizeForStyle:(JFTileStyle)style {
    switch (style) {
        case JFTilePoster: return CGSizeMake(JFP(160), JFP(240));
        case JFTileThumb:  return CGSizeMake(JFP(272), JFP(153));
        case JFTileSquare: return CGSizeMake(JFP(180), JFP(180));
        case JFTileAction: return CGSizeMake(JFP(220), JFP(90));
    }
    return CGSizeZero;
}

+ (CGSize)sizeForStyle:(JFTileStyle)style {
    CGSize a = [self artSizeForStyle:style];
    return CGSizeMake(a.width, a.height + (style == JFTileAction ? 0 : JFP(56)));
}

- (instancetype)initWithStyle:(JFTileStyle)style {
    CGSize total = [JFTile sizeForStyle:style], art = [JFTile artSizeForStyle:style];
    if ((self = [super initWithFrame:CGRectMake(0, 0, total.width, total.height)])) {
        _style = style;
        _art = [[UIView alloc] initWithFrame:CGRectMake(0, 0, art.width, art.height)];
        _art.backgroundColor = JFColorCard;
        _art.clipsToBounds = YES;
        _art.layer.cornerRadius = JFP(4);
        _art.layer.borderColor = [UIColor whiteColor].CGColor;
        [self addSubview:_art];

        _placeholder = JFLabel(style == JFTileAction ? JFFont(22) : JFFont(17), style == JFTileAction ? JFColorText : JFColorDim, 3);
        _placeholder.textAlignment = NSTextAlignmentCenter;
        _placeholder.frame = CGRectInset(_art.bounds, JFP(10), JFP(8));
        [_art addSubview:_placeholder];

        if (style != JFTileAction) {
            _image = [[UIImageView alloc] initWithFrame:_art.bounds];
            _image.contentMode = UIViewContentModeScaleAspectFill;
            _image.clipsToBounds = YES;
            [_art addSubview:_image];

            _progressBack = [[UIView alloc] initWithFrame:CGRectMake(0, art.height - JFP(5), art.width, JFP(5))];
            _progressBack.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.6];
            _progressFill = [[UIView alloc] initWithFrame:CGRectZero];
            _progressFill.backgroundColor = JFColorAccent;
            [_progressBack addSubview:_progressFill];
            [_art addSubview:_progressBack];

            _badge = JFLabel(JFBoldFont(14), JFColorText, 1);
            _badge.textAlignment = NSTextAlignmentCenter;
            _badge.backgroundColor = JFColorAccent;
            _badge.layer.cornerRadius = JFP(12);
            _badge.clipsToBounds = YES;
            [_art addSubview:_badge];

            _title = JFLabel(JFFont(17), JFColorDim, 1);
            _title.frame = CGRectMake(0, art.height + JFP(10), art.width, JFP(22));
            [self addSubview:_title];
            _sub = JFLabel(JFFont(14), JFColorDim, 1);
            _sub.frame = CGRectMake(0, art.height + JFP(32), art.width, JFP(18));
            [self addSubview:_sub];
        }
    }
    return self;
}

- (NSDictionary *)jfItem { return _item; }

- (void)setJfItem:(NSDictionary *)item {
    if (_item == item) return;
    _item = item;
    CGSize art = _art.bounds.size;
    if (_style == JFTileAction) { _placeholder.text = JFStr(item[@"Name"]); return; }
    _title.text = item ? JFItemTitle(item, _style) : @"";
    _sub.text = item ? JFItemSubtitle(item, _style) : @"";
    _placeholder.text = item ? JFStr(item[@"Name"]) : @"";
    [JFImages load:(item ? JFImageURL(item, _style, art.width) : nil) into:_image];

    BOOL music = item && JFIsMusic(item);   // play counts make poor badges for songs and albums
    double p = item && !music ? JFProgress(item) : 0;
    _progressBack.hidden = !(p > 0.01 && p < 0.99);
    _progressFill.frame = CGRectMake(0, 0, art.width * p, _progressBack.bounds.size.height);

    NSDictionary *ud = item[@"UserData"];
    NSInteger unplayed = [ud[@"UnplayedItemCount"] integerValue];
    NSString *badge = nil;
    if (music) badge = nil;
    else if (unplayed > 0) badge = unplayed > 99 ? @"99+" : [NSString stringWithFormat:@"%ld", (long)unplayed];
    else if (item && JFPlayed(item)) badge = @"✓";
    _badge.hidden = badge == nil;
    if (badge) {
        _badge.text = badge;
        CGFloat bw = MAX(JFP(24), [badge sizeWithAttributes:@{NSFontAttributeName: _badge.font}].width + JFP(12));
        _badge.frame = CGRectMake(art.width - bw - JFP(6), JFP(6), bw, JFP(24));
    }
}

- (BOOL)jfLit { return _lit; }
- (void)setJfLit:(BOOL)lit { [self setJfLit:lit animated:NO]; }

- (void)setJfLit:(BOOL)lit animated:(BOOL)animated {
    if (_lit == lit) return;
    _lit = lit;
    void (^apply)(void) = ^{
        CGFloat s = self->_style == JFTileThumb ? 1.07 : 1.09;
        self->_art.transform = lit ? CGAffineTransformMakeScale(s, s) : CGAffineTransformIdentity;
        // Keep the labels below the enlarged artwork.
        CGFloat dy = lit ? self->_art.bounds.size.height * (s - 1) / 2 : 0;
        self->_title.transform = CGAffineTransformMakeTranslation(0, dy);
        self->_sub.transform = CGAffineTransformMakeTranslation(0, dy);
    };
    _art.layer.borderWidth = lit ? JFP(3) : 0;
    _title.textColor = lit ? JFColorText : JFColorDim;
    if (_style == JFTileAction) _art.backgroundColor = lit ? JFColorAccent : JFColorCard;
    if (lit) [self.superview bringSubviewToFront:self];
    if (animated) [UIView animateWithDuration:0.15 delay:0 options:UIViewAnimationOptionBeginFromCurrentState
                                   animations:apply completion:nil];
    else apply();
}

@end
