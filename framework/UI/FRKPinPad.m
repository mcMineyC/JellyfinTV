// PIN entry pad: verify, or new + confirm. The remote has no number keys, so digits are picked
// from a phone-style 3x4 keypad (1-9, then blank, 0, delete) with the arrows, and Select enters
// one. A Bluetooth keyboard or the iOS Remote app can type digits too.
// The pad knows nothing about accounts: a validate block decides what a correct PIN is.

#import "FRKit.h"

#define FRK_PIN_DEL 10
#define FRK_PIN_NONE -1

// What's at a keypad cell: 1-9 in rows 0-2, then (nothing, 0, delete) in row 3.
static NSInteger FRKPinKeyAt(NSInteger row, NSInteger col) {
    if (row < 3) return row * 3 + col + 1;
    return col == 0 ? FRK_PIN_NONE : col == 1 ? 0 : FRK_PIN_DEL;
}

@implementation FRKPinPad {
    NSString *_title;
    FRKPinMode _mode;
    BOOL (^_validate)(NSString *);
    void (^_done)(NSString *);
    NSMutableString *_entry;
    NSString *_first;                 // New mode: the first entry, waiting for the confirmation
    NSInteger _row, _col;             // focused keypad cell
    UILabel *_titleLabel, *_message;
    NSMutableArray *_dots, *_keys;
    UIView *_dotRow;
    BOOL _finished;
}

- (instancetype)initWithTitle:(NSString *)title mode:(FRKPinMode)mode
                     validate:(BOOL (^)(NSString *))validate done:(void (^)(NSString *))done {
    if ((self = [super init])) {
        _title = [title copy]; _mode = mode; _validate = [validate copy]; _done = [done copy];
        _entry = [NSMutableString string];
        _frkLength = 4;
        _row = 1; _col = 1;           // on 5, the middle: fewest presses to anything
    }
    return self;
}

- (void)frkBuild {
    [super frkBuild];       // runs the frkOnBuild block, if any
    CGSize s = self.frkRoot.bounds.size;
    NSInteger len = MAX(1, _frkLength);
    _titleLabel = FRKLabel(FRKLightFont(34), FRKColorText, 1);
    _titleLabel.textAlignment = NSTextAlignmentCenter;
    _titleLabel.frame = CGRectMake(FRKP(60), FRKP(70), s.width - FRKP(120), FRKP(46));
    _titleLabel.text = _title;
    [self.frkRoot addSubview:_titleLabel];

    CGFloat dot = FRKP(22), dgap = FRKP(28), dw = len * dot + (len - 1) * dgap;
    _dotRow = [[UIView alloc] initWithFrame:CGRectMake((s.width - dw) / 2, FRKP(140), dw, dot)];
    [self.frkRoot addSubview:_dotRow];
    _dots = [NSMutableArray array];
    for (NSInteger i = 0; i < len; i++) {
        UIView *d = [[UIView alloc] initWithFrame:CGRectMake(i * (dot + dgap), 0, dot, dot)];
        d.layer.cornerRadius = dot / 2;
        d.layer.borderWidth = FRKP(2);
        d.layer.borderColor = FRKColorDim.CGColor;
        [_dotRow addSubview:d];
        [_dots addObject:d];
    }

    // _keys is indexed by key value: 0-9, then FRK_PIN_DEL.
    CGFloat k = FRKP(80), kgap = FRKP(16), gw = 3 * k + 2 * kgap, x0 = (s.width - gw) / 2, y0 = FRKP(228);
    _keys = [NSMutableArray arrayWithCapacity:11];
    for (NSInteger i = 0; i <= FRK_PIN_DEL; i++) [_keys addObject:[NSNull null]];
    for (NSInteger row = 0; row < 4; row++) {
        for (NSInteger col = 0; col < 3; col++) {
            NSInteger v = FRKPinKeyAt(row, col);
            if (v == FRK_PIN_NONE) continue;
            UILabel *l = FRKLabel(v == FRK_PIN_DEL ? FRKFont(26) : FRKFont(34), FRKColorText, 1);
            l.textAlignment = NSTextAlignmentCenter;
            l.text = v == FRK_PIN_DEL ? @"⌫" : [NSString stringWithFormat:@"%ld", (long)v];
            l.frame = CGRectMake(x0 + col * (k + kgap), y0 + row * (k + kgap), k, k);
            l.layer.cornerRadius = FRKP(8);
            l.layer.backgroundColor = FRKColorCard.CGColor;
            [self.frkRoot addSubview:l];
            _keys[v] = l;
        }
    }

    _message = FRKLabel(FRKFont(20), FRKColorDim, 1);
    _message.textAlignment = NSTextAlignmentCenter;
    _message.frame = CGRectMake(FRKP(60), FRKP(176), s.width - FRKP(120), FRKP(30));
    [self.frkRoot addSubview:_message];

    UILabel *hint = FRKLabel(FRKFont(16), FRKColorDim, 1);
    hint.textAlignment = NSTextAlignmentCenter;
    hint.text = @"Arrows: Choose      Select: Enter digit      Play/Pause: Delete      Menu: Cancel";
    hint.frame = CGRectMake(0, s.height - FRKP(62), s.width, FRKP(22));
    [self.frkRoot addSubview:hint];

    _message.text = _mode == FRKPinNew ? [NSString stringWithFormat:@"Choose a %ld-digit PIN.", (long)len] : @"";
    [self frkRefresh:NO];
}

- (void)frkRefresh:(BOOL)animated {
    for (NSUInteger i = 0; i < _dots.count; i++) {
        UIView *d = _dots[i];
        BOOL on = i < _entry.length;
        d.backgroundColor = on ? FRKColorText : [UIColor clearColor];
        d.layer.borderColor = (on ? FRKColorText : FRKColorDim).CGColor;
    }
    for (NSUInteger i = 0; i < _keys.count; i++) {
        UILabel *k = _keys[i];
        BOOL lit = (NSInteger)i == FRKPinKeyAt(_row, _col);
        k.layer.backgroundColor = (lit ? FRKColorAccent : FRKColorCard).CGColor;
        void (^apply)(void) = ^{ k.transform = lit ? CGAffineTransformMakeScale(1.12, 1.12) : CGAffineTransformIdentity; };
        if (animated) [UIView animateWithDuration:0.12 animations:apply]; else apply();
    }
}

- (void)frkShake {
    CAKeyframeAnimation *a = [CAKeyframeAnimation animationWithKeyPath:@"transform.translation.x"];
    a.values = @[@0, @(-FRKP(16)), @(FRKP(16)), @(-FRKP(10)), @(FRKP(10)), @0];
    a.duration = 0.35;
    [_dotRow.layer addAnimation:a forKey:@"shake"];
}

- (void)frkFinish:(NSString *)pin {
    if (_finished) return;
    _finished = YES;
    void (^done)(NSString *) = _done;
    _done = nil;
    // The caller usually moves on to another screen; it decides where the stack goes.
    if (done) done(pin); else [self frkPop];
}

- (void)frkDigit:(NSInteger)d {
    if (_finished) return;
    if (d == FRK_PIN_NONE) return;
    if (d == FRK_PIN_DEL) { if (_entry.length) [_entry deleteCharactersInRange:NSMakeRange(_entry.length - 1, 1)]; [self frkRefresh:YES]; return; }
    if ((NSInteger)_entry.length >= _frkLength) return;
    [_entry appendFormat:@"%ld", (long)d];
    [self frkRefresh:YES];
    if ((NSInteger)_entry.length < _frkLength) return;

    NSString *pin = [_entry copy];
    // Let the last dot show before acting on it.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (self->_finished || ![self frkAlive]) return;
        [self->_entry setString:@""];
        if (self->_mode == FRKPinVerify) {
            if (!self->_validate || self->_validate(pin)) { [self frkFinish:pin]; return; }
            self->_message.text = @"Wrong PIN. Try again.";
            self->_message.textColor = FRKRGB(0xff6b6b);
            [self frkShake];
        } else if (!self->_first) {
            self->_first = pin;
            self->_titleLabel.text = @"Enter the PIN again";
            self->_message.text = @"";
        } else if ([self->_first isEqualToString:pin]) {
            [self frkFinish:pin];
            return;
        } else {
            self->_first = nil;
            self->_titleLabel.text = self->_title;
            self->_message.text = [NSString stringWithFormat:@"The PINs didn't match. Choose a %ld-digit PIN.", (long)self->_frkLength];
            self->_message.textColor = FRKRGB(0xff6b6b);
            [self frkShake];
        }
        [self frkRefresh:NO];
    });
}

- (BOOL)frkKey:(FRKKey)key repeat:(BOOL)isRepeat {
    switch (key) {
        case FRKKeyUp: case FRKKeyDown: case FRKKeyLeft: case FRKKeyRight: [self frkMoveFocus:key]; return YES;
        case FRKKeySelect: if (!isRepeat) [self frkDigit:FRKPinKeyAt(_row, _col)]; return YES;
        case FRKKeyPlayPause: [self frkDigit:FRK_PIN_DEL]; return YES;
        case FRKKeyMenu: return NO;          // back
        default: return YES;
    }
}

// Moves stop at the edges. The empty cell left of 0 is never focused: Down from 7
// lands on 0, and Left from 0 stays put.
- (void)frkMoveFocus:(FRKKey)key {
    NSInteger r = _row, c = _col;
    if (key == FRKKeyUp) r--; else if (key == FRKKeyDown) r++;
    else if (key == FRKKeyLeft) c--; else c++;
    if (r < 0 || r > 3 || c < 0 || c > 2) return;
    if (FRKPinKeyAt(r, c) == FRK_PIN_NONE) { if (key == FRKKeyLeft) return; c = 1; }
    _row = r; _col = c;
    [self frkRefresh:YES];
}

// Puts the focus on the key for v (a typed digit, or delete).
- (void)frkFocusKey:(NSInteger)v {
    for (NSInteger r = 0; r < 4; r++)
        for (NSInteger c = 0; c < 3; c++)
            if (FRKPinKeyAt(r, c) == v) { _row = r; _col = c; }
}

- (void)frkText:(NSString *)text {
    for (NSUInteger i = 0; i < text.length; i++) {
        unichar c = [text characterAtIndex:i];
        if (c >= '0' && c <= '9') { [self frkFocusKey:c - '0']; [self frkDigit:c - '0']; }
        else if (c == 8 || c == 127) [self frkDigit:FRK_PIN_DEL];
    }
}

@end
