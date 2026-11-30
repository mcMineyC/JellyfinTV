// 4-digit profile PIN: entry pad (verify, or new + confirm) and the PIN settings menu.
// The remote has no number keys, so digits are picked from a phone-style 3x4 keypad
// (1-9, then blank, 0, delete) with the arrows, and Select enters one. A Bluetooth
// keyboard or the iOS Remote app can type digits too.

#import "JF.h"

#define JF_PIN_LEN 4
#define JF_PIN_DEL 10
#define JF_PIN_NONE -1

// What's at a keypad cell: 1-9 in rows 0-2, then (nothing, 0, delete) in row 3.
static NSInteger JFPinKeyAt(NSInteger row, NSInteger col) {
    if (row < 3) return row * 3 + col + 1;
    return col == 0 ? JF_PIN_NONE : col == 1 ? 0 : JF_PIN_DEL;
}

@implementation JFPinPad {
    NSString *_title;
    JFAccount *_account;
    JFPinMode _mode;
    void (^_done)(NSString *);
    NSMutableString *_entry;
    NSString *_first;                 // New mode: the first entry, waiting for the confirmation
    NSInteger _row, _col;             // focused keypad cell
    UILabel *_titleLabel, *_message;
    NSMutableArray *_dots, *_keys;
    UIView *_dotRow;
    BOOL _finished;
}

- (instancetype)initWithTitle:(NSString *)title account:(JFAccount *)account mode:(JFPinMode)mode
                         done:(void (^)(NSString *))done {
    if ((self = [super init])) {
        _title = [title copy]; _account = account; _mode = mode; _done = [done copy];
        _entry = [NSMutableString string];
        _row = 1; _col = 1;           // on 5, the middle: fewest presses to anything
    }
    return self;
}

- (void)jfBuild {
    CGSize s = self.jfRoot.bounds.size;
    _titleLabel = JFLabel(JFLightFont(34), JFColorText, 1);
    _titleLabel.textAlignment = NSTextAlignmentCenter;
    _titleLabel.frame = CGRectMake(JFP(60), JFP(70), s.width - JFP(120), JFP(46));
    _titleLabel.text = _title;
    [self.jfRoot addSubview:_titleLabel];

    CGFloat dot = JFP(22), dgap = JFP(28), dw = JF_PIN_LEN * dot + (JF_PIN_LEN - 1) * dgap;
    _dotRow = [[UIView alloc] initWithFrame:CGRectMake((s.width - dw) / 2, JFP(140), dw, dot)];
    [self.jfRoot addSubview:_dotRow];
    _dots = [NSMutableArray array];
    for (int i = 0; i < JF_PIN_LEN; i++) {
        UIView *d = [[UIView alloc] initWithFrame:CGRectMake(i * (dot + dgap), 0, dot, dot)];
        d.layer.cornerRadius = dot / 2;
        d.layer.borderWidth = JFP(2);
        d.layer.borderColor = JFColorDim.CGColor;
        [_dotRow addSubview:d];
        [_dots addObject:d];
    }

    // _keys is indexed by key value: 0-9, then JF_PIN_DEL.
    CGFloat k = JFP(80), kgap = JFP(16), gw = 3 * k + 2 * kgap, x0 = (s.width - gw) / 2, y0 = JFP(228);
    _keys = [NSMutableArray arrayWithCapacity:11];
    for (NSInteger i = 0; i <= JF_PIN_DEL; i++) [_keys addObject:[NSNull null]];
    for (NSInteger row = 0; row < 4; row++) {
        for (NSInteger col = 0; col < 3; col++) {
            NSInteger v = JFPinKeyAt(row, col);
            if (v == JF_PIN_NONE) continue;
            UILabel *l = JFLabel(v == JF_PIN_DEL ? JFFont(26) : JFFont(34), JFColorText, 1);
            l.textAlignment = NSTextAlignmentCenter;
            l.text = v == JF_PIN_DEL ? @"⌫" : [NSString stringWithFormat:@"%ld", (long)v];
            l.frame = CGRectMake(x0 + col * (k + kgap), y0 + row * (k + kgap), k, k);
            l.layer.cornerRadius = JFP(8);
            l.layer.backgroundColor = JFColorCard.CGColor;
            [self.jfRoot addSubview:l];
            _keys[v] = l;
        }
    }

    _message = JFLabel(JFFont(20), JFColorDim, 1);
    _message.textAlignment = NSTextAlignmentCenter;
    _message.frame = CGRectMake(JFP(60), JFP(176), s.width - JFP(120), JFP(30));
    [self.jfRoot addSubview:_message];

    UILabel *hint = JFLabel(JFFont(16), JFColorDim, 1);
    hint.textAlignment = NSTextAlignmentCenter;
    hint.text = @"Arrows: Choose      Select: Enter digit      Play/Pause: Delete      Menu: Cancel";
    hint.frame = CGRectMake(0, s.height - JFP(62), s.width, JFP(22));
    [self.jfRoot addSubview:hint];

    _message.text = _mode == JFPinNew ? @"Choose a 4-digit PIN." : @"";
    [self jfRefresh:NO];
}

- (void)jfRefresh:(BOOL)animated {
    for (NSUInteger i = 0; i < _dots.count; i++) {
        UIView *d = _dots[i];
        BOOL on = i < _entry.length;
        d.backgroundColor = on ? JFColorText : [UIColor clearColor];
        d.layer.borderColor = (on ? JFColorText : JFColorDim).CGColor;
    }
    for (NSUInteger i = 0; i < _keys.count; i++) {
        UILabel *k = _keys[i];
        BOOL lit = (NSInteger)i == JFPinKeyAt(_row, _col);
        k.layer.backgroundColor = (lit ? JFColorAccent : JFColorCard).CGColor;
        void (^apply)(void) = ^{ k.transform = lit ? CGAffineTransformMakeScale(1.12, 1.12) : CGAffineTransformIdentity; };
        if (animated) [UIView animateWithDuration:0.12 animations:apply]; else apply();
    }
}

- (void)jfShake {
    CAKeyframeAnimation *a = [CAKeyframeAnimation animationWithKeyPath:@"transform.translation.x"];
    a.values = @[@0, @(-JFP(16)), @(JFP(16)), @(-JFP(10)), @(JFP(10)), @0];
    a.duration = 0.35;
    [_dotRow.layer addAnimation:a forKey:@"shake"];
}

- (void)jfFinish:(NSString *)pin {
    if (_finished) return;
    _finished = YES;
    void (^done)(NSString *) = _done;
    _done = nil;
    // The caller usually moves on to another screen; it decides where the stack goes.
    if (done) done(pin); else [self jfPop];
}

- (void)jfDigit:(NSInteger)d {
    if (_finished) return;
    if (d == JF_PIN_NONE) return;
    if (d == JF_PIN_DEL) { if (_entry.length) [_entry deleteCharactersInRange:NSMakeRange(_entry.length - 1, 1)]; [self jfRefresh:YES]; return; }
    if (_entry.length >= JF_PIN_LEN) return;
    [_entry appendFormat:@"%ld", (long)d];
    [self jfRefresh:YES];
    if (_entry.length < JF_PIN_LEN) return;

    NSString *pin = [_entry copy];
    // Let the last dot show before acting on it.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (self->_finished || ![self jfAlive]) return;
        [self->_entry setString:@""];
        if (self->_mode == JFPinVerify) {
            if ([self->_account checkPin:pin]) { [self jfFinish:pin]; return; }
            self->_message.text = @"Wrong PIN. Try again.";
            self->_message.textColor = JFRGB(0xff6b6b);
            [self jfShake];
        } else if (!self->_first) {
            self->_first = pin;
            self->_titleLabel.text = @"Enter the PIN again";
            self->_message.text = @"";
        } else if ([self->_first isEqualToString:pin]) {
            [self jfFinish:pin];
            return;
        } else {
            self->_first = nil;
            self->_titleLabel.text = self->_title;
            self->_message.text = @"The PINs didn't match. Choose a 4-digit PIN.";
            self->_message.textColor = JFRGB(0xff6b6b);
            [self jfShake];
        }
        [self jfRefresh:NO];
    });
}

- (BOOL)jfKey:(JFKey)key repeat:(BOOL)isRepeat {
    switch (key) {
        case JFKeyUp: case JFKeyDown: case JFKeyLeft: case JFKeyRight: [self jfMove:key]; return YES;
        case JFKeySelect: if (!isRepeat) [self jfDigit:JFPinKeyAt(_row, _col)]; return YES;
        case JFKeyPlayPause: [self jfDigit:JF_PIN_DEL]; return YES;
        case JFKeyMenu: return NO;          // back
        default: return YES;
    }
}

// Moves stop at the edges. The empty cell left of 0 is never focused: Down from 7
// lands on 0, and Left from 0 stays put.
- (void)jfMove:(JFKey)key {
    NSInteger r = _row, c = _col;
    if (key == JFKeyUp) r--; else if (key == JFKeyDown) r++;
    else if (key == JFKeyLeft) c--; else c++;
    if (r < 0 || r > 3 || c < 0 || c > 2) return;
    if (JFPinKeyAt(r, c) == JF_PIN_NONE) { if (key == JFKeyLeft) return; c = 1; }
    _row = r; _col = c;
    [self jfRefresh:YES];
}

// Puts the focus on the key for v (a typed digit, or delete).
- (void)jfFocusKey:(NSInteger)v {
    for (NSInteger r = 0; r < 4; r++)
        for (NSInteger c = 0; c < 3; c++)
            if (JFPinKeyAt(r, c) == v) { _row = r; _col = c; }
}

- (void)jfText:(NSString *)text {
    for (NSUInteger i = 0; i < text.length; i++) {
        unichar c = [text characterAtIndex:i];
        if (c >= '0' && c <= '9') { [self jfFocusKey:c - '0']; [self jfDigit:c - '0']; }
        else if (c == 8 || c == 127) [self jfDigit:JF_PIN_DEL];
    }
}

@end

// ---- settings ----------------------------------------------------------------
JFScreen *JFPinSettingsScreen(JFAccount *account) {
    JFMenu *m = [[JFMenu alloc] initWithTitle:[NSString stringWithFormat:@"PIN for %@", account.userName]];
    __weak JFMenu *wm = m;
    m.jfFooter = @"The PIN is asked for when this profile is chosen. It doesn't change the account's Jellyfin password.";
    // Back to this menu once a PIN screen is done.
    void (^back)(NSString *) = ^(NSString *toast) {
        JFMenu *mm = wm; if (!mm) return;
        [[mm stack] popToController:mm];
        [mm jfReload];
        if (toast) [mm jfToast:toast];
    };
    void (^choose)(void) = ^{
        JFMenu *mm = wm; if (!mm) return;
        [mm jfPush:[[JFPinPad alloc] initWithTitle:@"Choose a PIN" account:account mode:JFPinNew done:^(NSString *pin) {
            [account setPin:pin];
            [[JFAccounts shared] save];
            back(@"PIN saved.");
        }]];
    };
    // Changing or removing an existing PIN needs the current one first.
    void (^verified)(void (^)(void)) = ^(void (^then)(void)) {
        JFMenu *mm = wm; if (!mm) return;
        [mm jfPush:[[JFPinPad alloc] initWithTitle:@"Enter the current PIN" account:account mode:JFPinVerify done:^(NSString *pin) {
            JFMenu *m2 = wm; if (!m2) return;
            [[m2 stack] popToController:m2];
            dispatch_async(dispatch_get_main_queue(), then);
        }]];
    };
    m.jfItemsBlock = ^NSArray *{
        if (!account.hasPin)
            return @[[JFMenuItem title:@"Set a PIN" value:@"" action:choose]];
        return @[
            [JFMenuItem title:@"Change PIN" value:@"" action:^{ verified(choose); }],
            [JFMenuItem title:@"Remove PIN" value:@"" action:^{
                verified(^{ [account setPin:nil]; [[JFAccounts shared] save]; back(@"PIN removed."); });
            }],
        ];
    };
    return m;
}
