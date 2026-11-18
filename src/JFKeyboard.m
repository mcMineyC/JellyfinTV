// On-screen keyboard driven by the remote. Also accepts text typed from a
// Bluetooth keyboard or the iOS Remote app.

#import "JF.h"

static NSArray *JFKeyRows(int page) {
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

@implementation JFKeyboard {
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

- (void)jfBuild {
    CGSize s = self.jfRoot.bounds.size;
    CGFloat w = JFP(820), x = floor((s.width - w) / 2);
    _header = JFLabel(JFLightFont(32), JFColorText, 1);
    _header.textAlignment = NSTextAlignmentCenter;
    _header.text = _title;
    _header.frame = CGRectMake(x, JFP(56), w, JFP(44));
    [self.jfRoot addSubview:_header];
    _field = JFLabel(JFFont(28), JFColorText, 1);
    _field.backgroundColor = JFColorCard;
    _field.textAlignment = NSTextAlignmentCenter;
    _field.lineBreakMode = NSLineBreakByTruncatingHead;
    _field.layer.cornerRadius = JFP(6);
    _field.clipsToBounds = YES;
    _field.frame = CGRectMake(x, JFP(124), w, JFP(60));
    [self.jfRoot addSubview:_field];
    _keysView = [[UIView alloc] initWithFrame:CGRectMake(x, JFP(220), w, JFP(380))];
    [self.jfRoot addSubview:_keysView];
    _hint = JFLabel(JFFont(17), JFColorDim, 1);
    _hint.textAlignment = NSTextAlignmentCenter;
    _hint.text = @"Play/Pause: Done   ·   You can also type with the Remote app or a Bluetooth keyboard";
    _hint.frame = CGRectMake(JFP(60), s.height - JFP(80), s.width - JFP(120), JFP(24));
    [self.jfRoot addSubview:_hint];
    [self jfLayoutKeys];
    [self jfShowText];
}

- (void)jfLayoutKeys {
    for (NSArray *row in _views) for (UIView *v in row) [v removeFromSuperview];
    _views = [NSMutableArray array];
    _rows = JFKeyRows(_page);
    CGFloat w = _keysView.bounds.size.width, rowH = JFP(70), gap = JFP(8);
    for (NSUInteger r = 0; r < _rows.count; r++) {
        NSArray *keys = _rows[r];
        CGFloat kw = (w - gap * (keys.count - 1)) / keys.count;
        NSMutableArray *vrow = [NSMutableArray array];
        for (NSUInteger c = 0; c < keys.count; c++) {
            UILabel *l = JFLabel(r == _rows.count - 1 ? JFFont(20) : JFFont(28), JFColorText, 1);
            l.textAlignment = NSTextAlignmentCenter;
            l.text = keys[c];
            l.layer.cornerRadius = JFP(6);
            l.clipsToBounds = YES;
            l.frame = CGRectMake(floor(c * (kw + gap)), r * (rowH + gap), floor(kw), rowH);
            [_keysView addSubview:l];
            [vrow addObject:l];
        }
        [_views addObject:vrow];
    }
    [self jfHighlight];
}

- (void)jfHighlight {
    _r = MAX(0, MIN(_r, (NSInteger)_rows.count - 1));
    _c = MAX(0, MIN(_c, (NSInteger)[_rows[_r] count] - 1));
    for (NSUInteger r = 0; r < _views.count; r++)
        for (NSUInteger c = 0; c < [_views[r] count]; c++) {
            UILabel *l = _views[r][c];
            BOOL on = (NSInteger)r == _r && (NSInteger)c == _c;
            l.backgroundColor = on ? JFColorAccent : JFColorCard;
        }
}

- (void)jfShowText {
    NSString *shown = _text;
    if (_secure && _text.length) {
        // Show the last character so remote typing can be verified.
        shown = [[@"" stringByPaddingToLength:_text.length - 1 withString:@"•" startingAtIndex:0]
                 stringByAppendingString:[_text substringFromIndex:_text.length - 1]];
    }
    _field.text = [shown stringByAppendingString:@"▏"];
}

- (void)jfFinish {
    void (^done)(NSString *) = _done;
    NSString *text = [_text copy];
    _done = nil;
    [self jfPop];
    if (done) done(text);
}

- (void)jfText:(NSString *)text {
    for (NSUInteger i = 0; i < text.length; i++) {
        unichar ch = [text characterAtIndex:i];
        if (ch == '\r' || ch == '\n') { [self jfFinish]; return; }
        if (ch == 0x7f || ch == 0x08) { if (_text.length) [_text deleteCharactersInRange:NSMakeRange(_text.length - 1, 1)]; }
        else if (ch >= 0x20 && ch < 0xF700) [_text appendFormat:@"%C", ch];
    }
    [self jfShowText];
}

- (void)jfPress {
    NSString *k = _rows[_r][_c];
    if (_r == (NSInteger)_rows.count - 1) {
        if ([k isEqualToString:@"⇧"]) { _page = _page == 1 ? 0 : 1; [self jfLayoutKeys]; }
        else if ([k isEqualToString:@"#+="]) { _page = _page == 2 ? 0 : 2; [self jfLayoutKeys]; }
        else if ([k isEqualToString:@"space"]) [_text appendString:@" "];
        else if ([k isEqualToString:@"⌫"]) { if (_text.length) [_text deleteCharactersInRange:NSMakeRange(_text.length - 1, 1)]; }
        else if ([k isEqualToString:@"clear"]) [_text setString:@""];
        else if ([k isEqualToString:@"Done"]) { [self jfFinish]; return; }
    } else {
        [_text appendString:k];
        if (_page == 1) { _page = 0; [self jfLayoutKeys]; }   // shift applies to one letter
    }
    [self jfShowText];
}

- (BOOL)jfKey:(JFKey)key repeat:(BOOL)isRepeat {
    NSInteger n = [_rows[_r] count];
    switch (key) {
        case JFKeyLeft: _c = (_c + n - 1) % n; break;
        case JFKeyRight: _c = (_c + 1) % n; break;
        case JFKeyUp: case JFKeyDown: {
            NSInteger nr = _r + (key == JFKeyUp ? -1 : 1);
            if (nr < 0 || nr >= (NSInteger)_rows.count) return YES;
            // Keep the horizontal position proportional between rows of different widths.
            NSInteger nn = [_rows[nr] count];
            _c = (NSInteger)(((double)_c + 0.5) / n * nn);
            _r = nr;
            break;
        }
        case JFKeySelect: [self jfPress]; return YES;
        case JFKeyPlayPause: [self jfFinish]; return YES;
        default: return NO;
    }
    [self jfHighlight];
    return YES;
}

@end
