// On-screen keyboard driven by the remote. Also accepts text typed from a
// Bluetooth keyboard or the iOS Remote app.

#import "FRKit.h"

static NSArray *FRKKeyRows(int page) {
    NSArray *special = @[@"⇧", @"#+=", @"space", @"⌫", @"clear", @"Done"];
    if (page == 2) return @[@[@"1", @"2", @"3", @"4", @"5", @"6", @"7", @"8", @"9", @"0"],
                            @[@"!", @"#", @"$", @"%", @"&", @"*", @"(", @")", @"+", @"="],
                            @[@":", @";", @"/", @"?", @"\\", @"'", @"\"", @"~", @"_", @"-"],
                            @[@",", @".", @"<", @">", @"[", @"]", @"{", @"}", @"|", @"^"], special];
    NSArray *rows = @[@"1234567890", @"qwertyuiop", @"asdfghjkl-", @"zxcvbnm.:/"];
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *r in rows) {
        NSMutableArray *keys = [NSMutableArray array];
        for (NSUInteger i = 0; i < r.length; i++) {
            NSString *k = [r substringWithRange:NSMakeRange(i, 1)];
            [keys addObject:page == 1 ? [k uppercaseString] : k];
        }
        [out addObject:keys];
    }
    [out addObject:special];
    return out;
}

@implementation FRKKeyboard {
    NSString *_title;
    NSMutableString *_text;
    BOOL _secure;
    void (^_done)(NSString *);
    UILabel *_header, *_field, *_hint;
    UIView *_keysView;
    NSMutableArray *_views;     // rows of UILabel
    NSArray *_rows;
    int _page;                  // 0 lower, 1 upper, 2 symbols
    NSInteger _r, _c;
}

- (instancetype)initWithTitle:(NSString *)title text:(NSString *)text secure:(BOOL)secure done:(void (^)(NSString *))done {
    if ((self = [super init])) {
        _title = [title copy];
        _text = [NSMutableString stringWithString:text ?: @""];
        _secure = secure; _done = [done copy];
        _r = 1; _c = 0;
    }
    return self;
}

- (void)frkBuild {
    [super frkBuild];       // runs the frkOnBuild block, if any
    CGSize s = self.frkRoot.bounds.size;
    CGFloat w = FRKP(820), x = floor((s.width - w) / 2);
    _header = FRKLabel(FRKLightFont(32), FRKColorText, 1);
    _header.textAlignment = NSTextAlignmentCenter;
    _header.text = _title;
    _header.frame = CGRectMake(x, FRKP(56), w, FRKP(44));
    [self.frkRoot addSubview:_header];
    _field = FRKLabel(FRKFont(28), FRKColorText, 1);
    _field.backgroundColor = FRKColorCard;
    _field.textAlignment = NSTextAlignmentCenter;
    _field.lineBreakMode = NSLineBreakByTruncatingHead;
    _field.layer.cornerRadius = FRKP(6);
    _field.clipsToBounds = YES;
    _field.frame = CGRectMake(x, FRKP(124), w, FRKP(60));
    [self.frkRoot addSubview:_field];
    _keysView = [[UIView alloc] initWithFrame:CGRectMake(x, FRKP(220), w, FRKP(380))];
    [self.frkRoot addSubview:_keysView];
    _hint = FRKLabel(FRKFont(17), FRKColorDim, 1);
    _hint.textAlignment = NSTextAlignmentCenter;
    _hint.text = @"Play/Pause: Done   ·   You can also type with the Remote app or a Bluetooth keyboard";
    _hint.frame = CGRectMake(FRKP(60), s.height - FRKP(80), s.width - FRKP(120), FRKP(24));
    [self.frkRoot addSubview:_hint];
    [self frkLayoutKeys];
    [self frkShowText];
}

- (void)frkLayoutKeys {
    for (NSArray *row in _views) for (UIView *v in row) [v removeFromSuperview];
    _views = [NSMutableArray array];
    _rows = FRKKeyRows(_page);
    CGFloat w = _keysView.bounds.size.width, rowH = FRKP(70), gap = FRKP(8);
    for (NSUInteger r = 0; r < _rows.count; r++) {
        NSArray *keys = _rows[r];
        CGFloat kw = (w - gap * (keys.count - 1)) / keys.count;
        NSMutableArray *vrow = [NSMutableArray array];
        for (NSUInteger c = 0; c < keys.count; c++) {
            UILabel *l = FRKLabel(r == _rows.count - 1 ? FRKFont(20) : FRKFont(28), FRKColorText, 1);
            l.textAlignment = NSTextAlignmentCenter;
            l.text = keys[c];
            l.layer.cornerRadius = FRKP(6);
            l.clipsToBounds = YES;
            l.frame = CGRectMake(floor(c * (kw + gap)), r * (rowH + gap), floor(kw), rowH);
            [_keysView addSubview:l];
            [vrow addObject:l];
        }
        [_views addObject:vrow];
    }
    [self frkHighlight];
}

- (void)frkHighlight {
    _r = MAX(0, MIN(_r, (NSInteger)_rows.count - 1));
    _c = MAX(0, MIN(_c, (NSInteger)[_rows[_r] count] - 1));
    for (NSUInteger r = 0; r < _views.count; r++)
        for (NSUInteger c = 0; c < [_views[r] count]; c++) {
            UILabel *l = _views[r][c];
            BOOL on = (NSInteger)r == _r && (NSInteger)c == _c;
            l.backgroundColor = on ? FRKColorAccent : FRKColorCard;
        }
}

- (void)frkShowText {
    NSString *shown = _text;
    if (_secure && _text.length) {
        // Show the last character so remote typing can be verified.
        shown = [[@"" stringByPaddingToLength:_text.length - 1 withString:@"•" startingAtIndex:0]
                 stringByAppendingString:[_text substringFromIndex:_text.length - 1]];
    }
    _field.text = [shown stringByAppendingString:@"▏"];
    if (_frkOnChange) _frkOnChange([_text copy]);
}

- (void)frkFinish {
    void (^done)(NSString *) = _done;
    NSString *text = [_text copy];
    _done = nil;
    [self frkPop];
    if (done) done(text);
}

- (void)frkText:(NSString *)text {
    for (NSUInteger i = 0; i < text.length; i++) {
        unichar ch = [text characterAtIndex:i];
        if (ch == '\r' || ch == '\n') { [self frkFinish]; return; }
        if (ch == 0x7f || ch == 0x08) { if (_text.length) [_text deleteCharactersInRange:NSMakeRange(_text.length - 1, 1)]; }
        else if (ch >= 0x20 && ch < 0xF700) [_text appendFormat:@"%C", ch];
    }
    [self frkShowText];
}

- (void)frkPress {
    NSString *k = _rows[_r][_c];
    if (_r == (NSInteger)_rows.count - 1) {
        if ([k isEqualToString:@"⇧"]) { _page = _page == 1 ? 0 : 1; [self frkLayoutKeys]; }
        else if ([k isEqualToString:@"#+="]) { _page = _page == 2 ? 0 : 2; [self frkLayoutKeys]; }
        else if ([k isEqualToString:@"space"]) [_text appendString:@" "];
        else if ([k isEqualToString:@"⌫"]) { if (_text.length) [_text deleteCharactersInRange:NSMakeRange(_text.length - 1, 1)]; }
        else if ([k isEqualToString:@"clear"]) [_text setString:@""];
        else if ([k isEqualToString:@"Done"]) { [self frkFinish]; return; }
    } else {
        [_text appendString:k];
        if (_page == 1) { _page = 0; [self frkLayoutKeys]; }   // shift applies to one letter
    }
    [self frkShowText];
}

- (BOOL)frkKey:(FRKKey)key repeat:(BOOL)isRepeat {
    NSInteger n = [_rows[_r] count];
    switch (key) {
        case FRKKeyLeft: _c = (_c + n - 1) % n; break;
        case FRKKeyRight: _c = (_c + 1) % n; break;
        case FRKKeyUp: case FRKKeyDown: {
            NSInteger nr = _r + (key == FRKKeyUp ? -1 : 1);
            if (nr < 0 || nr >= (NSInteger)_rows.count) return YES;
            // Keep the horizontal position proportional between rows of different widths.
            NSInteger nn = [_rows[nr] count];
            _c = (NSInteger)(((double)_c + 0.5) / n * nn);
            _r = nr;
            break;
        }
        case FRKKeySelect: [self frkPress]; return YES;
        case FRKKeyPlayPause: [self frkFinish]; return YES;
        default: return NO;
    }
    [self frkHighlight];
    return YES;
}

@end
