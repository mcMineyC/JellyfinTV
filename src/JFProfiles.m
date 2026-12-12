// "Who's watching?": a row of profiles (one per account per server) and Add Profile.
// It is the first screen of the app; choosing a profile opens that profile's Home.

#import "JF.h"

// ---- avatars -----------------------------------------------------------------
UIImage *JFAvatarImage(NSString *name, NSInteger color, CGSize px, CGFloat radius) {
    static NSCache *cache; static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [[NSCache alloc] init]; });
    NSString *key = [NSString stringWithFormat:@"%@|%ld|%.0fx%.0f|%.0f", name, (long)color, px.width, px.height, radius];
    UIImage *hit = [cache objectForKey:key];
    if (hit) return hit;

    // Saturated, dark enough for white text. JFAccounts gives each profile its own entry.
    static const uint32_t palette[] = { 0xe50914, 0x0071eb, 0x2a9d48, 0xf5a623, 0x8e44ad, 0x00a4dc,
                                        0xd35400, 0x16a085, 0xc0392b, 0x2c3e9f, 0x7f8c2a, 0xb03a7c };
    uint32_t base = palette[(NSUInteger)MAX(0, color) % JFAvatarColorCount];

    UIGraphicsBeginImageContextWithOptions(px, NO, 1);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGRect r = CGRectMake(0, 0, px.width, px.height);
    [[UIBezierPath bezierPathWithRoundedRect:r cornerRadius:radius] addClip];
    // A soft top-to-bottom shade so the flat colour has some depth.
    CGFloat cr = ((base >> 16) & 0xff) / 255.0, cg = ((base >> 8) & 0xff) / 255.0, cb = (base & 0xff) / 255.0;
    CGFloat comps[] = { MIN(1, cr * 1.15 + 0.05), MIN(1, cg * 1.15 + 0.05), MIN(1, cb * 1.15 + 0.05), 1,
                        cr * 0.65, cg * 0.65, cb * 0.65, 1 };
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGGradientRef grad = CGGradientCreateWithColorComponents(cs, comps, NULL, 2);
    CGContextDrawLinearGradient(ctx, grad, CGPointZero, CGPointMake(0, px.height), 0);
    CGGradientRelease(grad); CGColorSpaceRelease(cs);

    NSString *initial = name.length ? [[name substringToIndex:[name rangeOfComposedCharacterSequenceAtIndex:0].length] uppercaseString] : @"?";
    UIFont *font = [UIFont fontWithName:@"HelveticaNeue-Medium" size:floor(px.height * 0.48)] ?: [UIFont boldSystemFontOfSize:floor(px.height * 0.48)];
    NSDictionary *attrs = @{NSFontAttributeName: font, NSForegroundColorAttributeName: [UIColor whiteColor]};
    CGSize ts = [initial sizeWithAttributes:attrs];
    [initial drawAtPoint:CGPointMake((px.width - ts.width) / 2, (px.height - ts.height) / 2) withAttributes:attrs];
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    if (img) [cache setObject:img forKey:key];
    return img;
}

// A small padlock, drawn so it doesn't depend on a glyph AppleTV.app's fonts may lack.
static CALayer *JFLockBadge(CGFloat size) {
    CALayer *badge = [CALayer layer];
    badge.frame = CGRectMake(0, 0, size, size);
    badge.cornerRadius = size / 2;
    badge.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.75].CGColor;
    CGFloat bw = size * 0.44, bh = size * 0.32, bx = (size - bw) / 2, by = size * 0.47;
    CAShapeLayer *body = [CAShapeLayer layer];
    body.path = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(bx, by, bw, bh) cornerRadius:size * 0.05].CGPath;
    body.fillColor = [UIColor whiteColor].CGColor;
    [badge addSublayer:body];
    CGFloat sw = bw * 0.62, sx = (size - sw) / 2, top = size * 0.2;
    UIBezierPath *shackle = [UIBezierPath bezierPath];
    [shackle moveToPoint:CGPointMake(sx, by)];
    [shackle addLineToPoint:CGPointMake(sx, top + sw / 2)];
    [shackle addArcWithCenter:CGPointMake(size / 2, top + sw / 2) radius:sw / 2 startAngle:M_PI endAngle:0 clockwise:YES];
    [shackle addLineToPoint:CGPointMake(sx + sw, by)];
    CAShapeLayer *arc = [CAShapeLayer layer];
    arc.path = shackle.CGPath;
    arc.fillColor = nil;
    arc.strokeColor = [UIColor whiteColor].CGColor;
    arc.lineWidth = MAX(1.5, size * 0.08);
    [badge addSublayer:arc];
    return badge;
}

// ---- profile tile ------------------------------------------------------------
@interface JFProfileTile : UIView
@property (nonatomic, strong) JFAccount *account;   // nil: the Add Profile tile
- (void)setLit:(BOOL)lit animated:(BOOL)animated;
@end

@implementation JFProfileTile {
    UIView *_frame;
    UIImageView *_image;
    UILabel *_name, *_server;
    CALayer *_lock;
    BOOL _lit;
}

+ (CGFloat)side { return JFP(176); }
+ (CGSize)size { return CGSizeMake(JFP(210), [self side] + JFP(84)); }

- (instancetype)initWithAccount:(JFAccount *)account {
    CGSize s = [JFProfileTile size];
    if ((self = [super initWithFrame:CGRectMake(0, 0, s.width, s.height)])) {
        _account = account;
        CGFloat side = [JFProfileTile side], radius = JFP(10);
        _frame = [[UIView alloc] initWithFrame:CGRectMake((s.width - side) / 2, 0, side, side)];
        _frame.layer.cornerRadius = radius;
        _frame.layer.borderColor = [UIColor whiteColor].CGColor;
        [self addSubview:_frame];
        _image = [[UIImageView alloc] initWithFrame:_frame.bounds];
        _image.contentMode = UIViewContentModeScaleToFill;
        [_frame addSubview:_image];

        _name = JFLabel(JFFont(22), JFColorDim, 1);
        _name.textAlignment = NSTextAlignmentCenter;
        _name.frame = CGRectMake(0, side + JFP(16), s.width, JFP(28));
        [self addSubview:_name];
        _server = JFLabel(JFFont(15), JFRGB(0x6c6c78), 1);
        _server.textAlignment = NSTextAlignmentCenter;
        _server.frame = CGRectMake(0, side + JFP(46), s.width, JFP(20));
        [self addSubview:_server];

        if (account) {
            CGSize px = _frame.bounds.size;
            _image.image = JFAvatarImage(account.userName, account.avatarColor, px, radius);
            NSURL *u = [account avatarURL:px.width];
            if (u) {
                // The drawn avatar stays until the picture arrives.
                UIImage *fallback = _image.image;
                [JFImages load:u into:_image size:px radius:radius];
                if (!_image.image) _image.image = fallback;
            }
            _name.text = account.userName ?: @"";
            _server.text = account.needsSignIn ? @"Signed out: sign in again" : (account.serverName ?: account.baseURL ?: @"");
            if (account.needsSignIn) { _server.textColor = JFColorAccent; _frame.alpha = 0.55; }
            if (account.hasPin) {
                CGFloat b = JFP(38);
                _lock = JFLockBadge(b);
                _lock.position = CGPointMake(side - b / 2 - JFP(8), side - b / 2 - JFP(8));
                [_frame.layer addSublayer:_lock];
            }
        } else {
            // Add Profile: an outlined square with a plus.
            _frame.layer.borderWidth = JFP(2);
            _frame.layer.borderColor = JFRGB(0x4a4a56).CGColor;
            CGFloat len = side * 0.36, th = JFP(6);
            for (int i = 0; i < 2; i++) {
                UIView *bar = [[UIView alloc] initWithFrame:i ? CGRectMake(0, 0, th, len) : CGRectMake(0, 0, len, th)];
                bar.backgroundColor = JFColorDim;
                bar.layer.cornerRadius = th / 2;
                bar.center = CGPointMake(side / 2, side / 2);
                bar.tag = 7;
                [_frame addSubview:bar];
            }
            _name.text = @"Add Profile";
            _server.text = @"Sign in to a server";
        }
    }
    return self;
}

- (void)setLit:(BOOL)lit animated:(BOOL)animated {
    _lit = lit;
    void (^apply)(void) = ^{
        CGFloat k = lit ? 1.1 : 1.0;
        self->_frame.transform = CGAffineTransformMakeScale(k, k);
        CGFloat dy = lit ? self->_frame.bounds.size.height * 0.05 : 0;
        self->_name.transform = CGAffineTransformMakeTranslation(0, dy);
        self->_server.transform = CGAffineTransformMakeTranslation(0, dy);
    };
    if (_account) {
        _frame.layer.borderWidth = lit ? JFP(4) : 0;
    } else {
        _frame.layer.borderColor = (lit ? [UIColor whiteColor] : JFRGB(0x4a4a56)).CGColor;
        _frame.layer.borderWidth = lit ? JFP(4) : JFP(2);
        for (UIView *v in _frame.subviews) if (v.tag == 7) v.backgroundColor = lit ? JFColorText : JFColorDim;
    }
    _name.textColor = lit ? JFColorText : JFColorDim;
    if (lit) [self.superview bringSubviewToFront:self];
    if (animated) [UIView animateWithDuration:0.15 delay:0 options:UIViewAnimationOptionBeginFromCurrentState
                                   animations:apply completion:nil];
    else apply();
}

@end

// ---- navigation --------------------------------------------------------------
// Leave the app: pop past beigelist's category wrapper straight to the main menu. Music
// stops too, and so does the remote-control link (the session would otherwise look
// controllable from the dashboard). Works from any screen above the switcher.
void JFExitApp(JFScreen *from) {
    [[JFAccounts shared] deactivate];
    BRControllerStack *stack = [from stack];
    NSArray *cs = [stack controllers];
    NSUInteger i = [cs indexOfObject:from];
    while (i != NSNotFound && i > 0) {
        id c = cs[--i];
        if (![NSStringFromClass([c class]) hasPrefix:@"BL"] && ![c isKindOfClass:[JFScreen class]]) {
            [stack popToController:c];
            return;
        }
    }
    [from jfPop];
}

void JFMenuExit(JFScreen *from) {
    if ([JFAPI shared].lockExit) {
        [from jfToast:@"Exit is locked. Choose Exit in Settings or the More row to leave Jellyfin."];
        return;
    }
    JFExitApp(from);
}

static JFProfiles *JFFindProfiles(JFScreen *from) {
    for (id c in [[from stack] controllers]) if ([c isKindOfClass:[JFProfiles class]]) return c;
    return nil;
}

void JFShowProfiles(JFScreen *from) {
    JFProfiles *p = JFFindProfiles(from);
    if (p) [[from stack] popToController:p];
    else [from jfPush:[[JFProfiles alloc] init]];
}

@interface JFProfiles ()
- (void)jfOpenWhenShown:(JFAccount *)account;
@end

void JFOpenProfile(JFScreen *from, JFAccount *account) {
    JFProfiles *p = JFFindProfiles(from);
    BRControllerStack *stack = [from stack];
    if (!p) { [[JFAccounts shared] activate:account]; [from jfPush:[[JFHome alloc] init]]; return; }
    // Screens above the switcher (sign-in, PIN pad) go first. The switcher opens the
    // profile as it comes back, after it has dropped whatever profile was active.
    [p jfOpenWhenShown:account];
    if ([stack peekController] == p) [p jfAppear:NO];
    else [stack popToController:p];
}

// ---- switcher ----------------------------------------------------------------
@implementation JFProfiles {
    UILabel *_heading, *_hint;
    UIView *_strip;
    NSMutableArray *_tiles;
    NSInteger _focus;
    NSString *_focusKey;
    BOOL _refreshed;
    JFAccount *_opening;
}

- (void)jfOpenWhenShown:(JFAccount *)account { _opening = account; }

- (void)jfBuild {
    CGSize s = self.jfRoot.bounds.size;
    UILabel *logo = JFLabel(JFLightFont(30), JFColorDim, 1);
    logo.text = @"Jellyfin";
    logo.frame = CGRectMake(JFP(60), JFP(34), JFP(300), JFP(40));
    [self.jfRoot addSubview:logo];
    _heading = JFLabel(JFLightFont(46), JFColorText, 1);
    _heading.textAlignment = NSTextAlignmentCenter;
    _heading.frame = CGRectMake(0, JFP(150), s.width, JFP(60));
    [self.jfRoot addSubview:_heading];
    _strip = [[UIView alloc] initWithFrame:CGRectMake(0, JFP(260), s.width, [JFProfileTile size].height + JFP(30))];
    [self.jfRoot addSubview:_strip];
    _hint = JFLabel(JFFont(16), JFColorDim, 1);
    _hint.textAlignment = NSTextAlignmentCenter;
    _hint.frame = CGRectMake(0, s.height - JFP(80), s.width, JFP(22));
    [self.jfRoot addSubview:_hint];
    _tiles = [NSMutableArray array];
}

- (void)jfAppear:(BOOL)first {
    // Nothing belongs to a profile while the switcher is up: no music, no remote link.
    [[JFAccounts shared] deactivate];
    if (_opening) {
        JFAccount *a = _opening;
        _opening = nil;
        _focusKey = a.key;
        [self jfRebuild];
        [[JFAccounts shared] activate:a];
        BRControllerStack *stack = [self stack];
        dispatch_async(dispatch_get_main_queue(), ^{
            if ([stack peekController] == self) [stack pushController:[[JFHome alloc] init]];
        });
        return;
    }
    if (first) {
        // Start on the profile used last.
        JFAccount *recent = nil;
        for (JFAccount *a in [JFAccounts shared].all) if (!recent || a.lastUsed > recent.lastUsed) recent = a;
        _focusKey = recent.key;
    }
    [self jfRebuild];
    if (!_refreshed || !first) {
        _refreshed = YES;
        __weak JFProfiles *me = self;
        [[JFAccounts shared] refresh:^{ JFProfiles *p = me; if ([p jfAlive]) [p jfRebuild]; }];
    }
}

- (void)jfRebuild {
    NSArray *accounts = [JFAccounts shared].all;
    for (UIView *t in _tiles) [t removeFromSuperview];
    [_tiles removeAllObjects];
    for (JFAccount *a in accounts) [_tiles addObject:[[JFProfileTile alloc] initWithAccount:a]];
    [_tiles addObject:[[JFProfileTile alloc] initWithAccount:nil]];

    _heading.text = accounts.count ? @"Who's watching?" : @"Welcome to Jellyfin";
    _hint.text = accounts.count ? [NSString stringWithFormat:@"Select: Open      Play/Pause: Manage profile      %@",
                                   [JFAPI shared].lockExit ? @"Menu: Exit locked" : @"Menu: Exit"]
                                : @"Select Add Profile to sign in to your Jellyfin server.";

    CGSize ts = [JFProfileTile size];
    CGFloat gap = JFP(28), total = _tiles.count * ts.width + (_tiles.count - 1) * gap;
    CGFloat x = MAX(JFP(60), (_strip.bounds.size.width - total) / 2);
    _focus = (NSInteger)_tiles.count - 1;
    for (NSUInteger i = 0; i < _tiles.count; i++) {
        JFProfileTile *t = _tiles[i];
        t.frame = CGRectMake(x, JFP(14), ts.width, ts.height);
        [_strip addSubview:t];
        x += ts.width + gap;
        NSString *k = t.account ? t.account.key : @"+";
        if ([k isEqualToString:_focusKey]) _focus = i;
    }
    if (!_focusKey && accounts.count) _focus = 0;
    [self jfFocus:NO];
}

- (void)jfFocus:(BOOL)animated {
    // Wider than the screen: slide the row so the focused tile stays in view.
    JFProfileTile *cur = _tiles[_focus];
    _focusKey = cur.account ? cur.account.key : @"+";
    CGFloat w = self.jfRoot.bounds.size.width, shift = 0;
    CGFloat first = CGRectGetMinX([_tiles[0] frame]), last = CGRectGetMaxX([_tiles.lastObject frame]);
    if (last - first > w - JFP(120)) {
        shift = w / 2 - CGRectGetMidX(cur.frame);
        shift = MIN(shift, JFP(60) - first);
        shift = MAX(shift, w - JFP(60) - last);
    }
    void (^move)(void) = ^{ self->_strip.transform = CGAffineTransformMakeTranslation(shift, 0); };
    if (animated) [UIView animateWithDuration:0.2 delay:0 options:UIViewAnimationOptionBeginFromCurrentState animations:move completion:nil];
    else move();
    for (NSUInteger i = 0; i < _tiles.count; i++) [_tiles[i] setLit:(NSInteger)i == _focus animated:animated];
}

- (void)jfAdd {
    [self jfPush:JFLoginScreen()];
}

- (void)jfChoose:(JFAccount *)a {
    __weak JFProfiles *me = self;
    void (^open)(void) = ^{
        JFProfiles *p = me; if (!p) return;
        if (a.needsSignIn) {
            // The server dropped this sign-in. Sign in again; the profile (and its PIN) stays.
            [[JFAccounts shared] beginAddWithBase:a.baseURL serverName:a.serverName];
            [p jfPush:JFSignInScreen()];
            return;
        }
        JFOpenProfile(p, a);
    };
    if (!a.hasPin) { open(); return; }
    [self jfPush:[[JFPinPad alloc] initWithTitle:[NSString stringWithFormat:@"Enter the PIN for %@", a.userName]
                                         account:a mode:JFPinVerify done:^(NSString *pin) { open(); }]];
}

- (void)jfManage:(JFAccount *)a {
    __weak JFProfiles *me = self;
    JFMenu *m = [[JFMenu alloc] initWithTitle:[NSString stringWithFormat:@"%@ on %@", a.userName, a.serverName ?: a.baseURL]];
    __weak JFMenu *wm = m;
    m.jfFooter = a.baseURL;
    m.jfItemsBlock = ^NSArray *{
        return @[
            [JFMenuItem title:@"Profile PIN" value:a.hasPin ? @"On  ›" : @"Off  ›" action:^{
                [wm jfPush:JFPinSettingsScreen(a)];
            }],
            [JFMenuItem title:@"Remove profile" value:@"" action:^{
                JFMenu *mm = wm; if (!mm) return;
                void (^confirm)(void) = ^{
                    JFMenu *c = [[JFMenu alloc] initWithTitle:[NSString stringWithFormat:@"Remove %@?", a.userName]];
                    c.jfFooter = @"This signs the profile out of its server. You can add it again later.";
                    __weak JFMenu *wc = c;
                    c.jfItemsBlock = ^NSArray *{
                        return @[[JFMenuItem title:@"Remove" value:@"" action:^{
                                     [[JFAccounts shared] remove:a];
                                     JFProfiles *p = me; if (p && wc) [[wc stack] popToController:p];
                                 }],
                                 [JFMenuItem title:@"Cancel" value:@"" action:^{ [wc jfPop]; }]];
                    };
                    [mm jfPush:c];
                };
                if (!a.hasPin) { confirm(); return; }
                [mm jfPush:[[JFPinPad alloc] initWithTitle:@"Enter the current PIN" account:a mode:JFPinVerify
                                                      done:^(NSString *pin) { JFMenu *m2 = wm; if (m2) { [[m2 stack] popToController:m2]; confirm(); } }]];
            }],
        ];
    };
    [self jfPush:m];
}

- (BOOL)jfKey:(JFKey)key repeat:(BOOL)isRepeat {
    JFProfileTile *cur = _tiles[_focus];
    switch (key) {
        case JFKeyLeft: if (_focus > 0) { _focus--; [self jfFocus:YES]; } return YES;
        case JFKeyRight: if (_focus + 1 < (NSInteger)_tiles.count) { _focus++; [self jfFocus:YES]; } return YES;
        case JFKeySelect:
            if (cur.account) [self jfChoose:cur.account]; else [self jfAdd];
            return YES;
        case JFKeyPlayPause:
            if (cur.account) [self jfManage:cur.account];
            return YES;
        case JFKeyMenu: JFMenuExit(self); return YES;
        default: return YES;
    }
}

@end
