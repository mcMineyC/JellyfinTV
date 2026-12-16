// FRKDialog: generic dialog form (alerts, confirmations, settings forms).

#import "FRKit.h"

// ---- fields and buttons ------------------------------------------------------
@interface FRKFormField ()
@property (nonatomic, readwrite) FRKFieldType type;
@end

@implementation FRKFormField

+ (instancetype)fieldOfType:(FRKFieldType)type key:(NSString *)key caption:(NSString *)caption {
    FRKFormField *f = [[FRKFormField alloc] init];
    f.type = type; f.key = key; f.caption = caption;
    f.min = 0; f.max = 1; f.step = 0.1;
    return f;
}

+ (instancetype)textField:(NSString *)key caption:(NSString *)caption placeholder:(NSString *)placeholder text:(NSString *)text {
    FRKFormField *f = [self fieldOfType:FRKFieldText key:key caption:caption];
    f.placeholder = placeholder; f.value = text ?: @"";
    return f;
}

+ (instancetype)secureField:(NSString *)key caption:(NSString *)caption placeholder:(NSString *)placeholder text:(NSString *)text {
    FRKFormField *f = [self fieldOfType:FRKFieldSecure key:key caption:caption];
    f.placeholder = placeholder; f.value = text ?: @"";
    return f;
}

+ (instancetype)sliderField:(NSString *)key caption:(NSString *)caption min:(double)min max:(double)max step:(double)step value:(double)value {
    FRKFormField *f = [self fieldOfType:FRKFieldSlider key:key caption:caption];
    f.min = min; f.max = max; f.step = step; f.value = @(value);
    return f;
}

+ (instancetype)toggleField:(NSString *)key caption:(NSString *)caption on:(BOOL)on {
    FRKFormField *f = [self fieldOfType:FRKFieldToggle key:key caption:caption];
    f.value = @(on);
    return f;
}

+ (instancetype)choiceField:(NSString *)key caption:(NSString *)caption options:(NSArray *)options selected:(NSString *)selected {
    FRKFormField *f = [self fieldOfType:FRKFieldChoice key:key caption:caption];
    f.options = options;
    f.value = [options containsObject:selected] ? selected : (options.firstObject ?: @"");
    return f;
}

@end

@implementation FRKDialogButton
+ (instancetype)buttonWithTitle:(NSString *)title style:(FRKButtonStyle)style action:(BOOL (^)(NSDictionary *))action {
    FRKDialogButton *b = [[FRKDialogButton alloc] init];
    b.title = title; b.style = style; b.action = action;
    return b;
}
@end

// ---- toggle / choice row -----------------------------------------------------
@interface FRKFormRow : UIView
@property (nonatomic) BOOL frkFocused;
- (instancetype)initWithFrame:(CGRect)frame caption:(NSString *)caption;
- (void)frkShowToggle:(BOOL)on;
- (void)frkShowChoice:(NSString *)text;
@end

@implementation FRKFormRow {
    UILabel *_caption, *_value;
    UIView *_track, *_knob;
    BOOL _toggle, _on;
}

- (instancetype)initWithFrame:(CGRect)frame caption:(NSString *)caption {
    if ((self = [super initWithFrame:frame])) {
        self.layer.cornerRadius = FRKP(8);
        self.layer.borderColor = [UIColor whiteColor].CGColor;
        CGSize s = frame.size;
        CGFloat pad = FRKP(20);
        _caption = FRKLabel(FRKFont(20), FRKColorDim, 1);
        _caption.text = caption;
        _caption.frame = CGRectMake(pad, 0, FRKP(220), s.height);
        [self addSubview:_caption];
        _value = FRKLabel(FRKFont(24), FRKColorText, 1);
        _value.textAlignment = NSTextAlignmentRight;
        [self addSubview:_value];
        _track = [[UIView alloc] initWithFrame:CGRectMake(s.width - pad - FRKP(64), (s.height - FRKP(30)) / 2, FRKP(64), FRKP(30))];
        _track.layer.cornerRadius = FRKP(15);
        _track.hidden = YES;
        [self addSubview:_track];
        _knob = [[UIView alloc] initWithFrame:CGRectMake(FRKP(3), FRKP(3), FRKP(24), FRKP(24))];
        _knob.backgroundColor = [UIColor whiteColor];
        _knob.layer.cornerRadius = FRKP(12);
        [_track addSubview:_knob];
        [self frkRefresh];
    }
    return self;
}

- (void)frkShowToggle:(BOOL)on {
    _toggle = YES; _on = on;
    [self frkRefresh];
}

- (void)frkShowChoice:(NSString *)text {
    _toggle = NO;
    _value.text = [NSString stringWithFormat:@"◀\uFE0E  %@  ▶\uFE0E", text ?: @""];
    [self frkRefresh];
}

- (void)setFrkFocused:(BOOL)focused { _frkFocused = focused; [self frkRefresh]; }

- (void)frkRefresh {
    CGSize s = self.bounds.size;
    CGFloat pad = FRKP(20), cap = FRKP(220);
    _track.hidden = !_toggle;
    if (_toggle) {
        _value.text = _on ? @"On" : @"Off";
        _value.frame = CGRectMake(pad + cap, 0, s.width - 2 * pad - cap - FRKP(80), s.height);
        _track.backgroundColor = _on ? FRKColorAccent : [[UIColor whiteColor] colorWithAlphaComponent:0.22];
        _knob.frame = CGRectMake(_on ? FRKP(37) : FRKP(3), FRKP(3), FRKP(24), FRKP(24));
    } else {
        _value.frame = CGRectMake(pad + cap, 0, s.width - 2 * pad - cap, s.height);
    }
    self.backgroundColor = _frkFocused ? FRKRGB(0x3a3a46) : FRKColorCard;
    self.layer.borderWidth = _frkFocused ? FRKP(3) : 0;
}

@end

// ---- the dialog --------------------------------------------------------------
@implementation FRKDialog {
    NSString *_title, *_message, *_errorText;
    NSArray *_fields, *_buttons;
    NSMutableDictionary *_values;
    NSMutableArray *_rowViews, *_buttonViews;
    UILabel *_errorLabel;
    NSInteger _focus, _button;          // _focus == _fields.count means the button row
}

+ (instancetype)dialogWithTitle:(NSString *)title message:(NSString *)message fields:(NSArray *)fields buttons:(NSArray *)buttons {
    FRKDialog *d = [[self alloc] init];
    d->_title = [title copy];
    d->_message = [message copy];
    d->_fields = [fields copy] ?: @[];
    d->_buttons = buttons.count ? [buttons copy]
                : @[[FRKDialogButton buttonWithTitle:@"OK" style:FRKButtonDefault action:nil]];
    d->_values = [NSMutableDictionary dictionary];
    NSUInteger i = 0;
    for (FRKFormField *f in d->_fields) {
        if (!f.key.length) f.key = [NSString stringWithFormat:@"field%lu", (unsigned long)i];
        if (f.value) d->_values[f.key] = f.value;
        i++;
    }
    // Start on the first field, or (with no fields) on the first default-style button.
    d->_focus = 0;
    for (NSUInteger b = 0; b < d->_buttons.count; b++)
        if (((FRKDialogButton *)d->_buttons[b]).style == FRKButtonDefault) { d->_button = b; break; }
    return d;
}

+ (instancetype)alertWithTitle:(NSString *)title message:(NSString *)message {
    return [self dialogWithTitle:title message:message fields:nil buttons:nil];
}

+ (instancetype)confirmWithTitle:(NSString *)title message:(NSString *)message confirmTitle:(NSString *)confirmTitle
                     destructive:(BOOL)destructive handler:(void (^)(BOOL))handler {
    FRKDialogButton *cancel = [FRKDialogButton buttonWithTitle:@"Cancel" style:FRKButtonCancel action:^BOOL(NSDictionary *v) {
        if (handler) handler(NO);
        return YES;
    }];
    FRKDialogButton *ok = [FRKDialogButton buttonWithTitle:confirmTitle ?: @"OK"
                                                     style:destructive ? FRKButtonDestructive : FRKButtonDefault
                                                    action:^BOOL(NSDictionary *v) {
        if (handler) handler(YES);
        return YES;
    }];
    FRKDialog *d = [self dialogWithTitle:title message:message fields:nil buttons:@[cancel, ok]];
    // A destructive confirm starts on Cancel, so a stray Select doesn't do the damage.
    d->_button = destructive ? 0 : 1;
    d.frkOnCancel = ^(FRKDialog *dlg) { if (handler) handler(NO); };      // Menu counts as Cancel
    return d;
}

- (NSDictionary *)frkValues { return [_values copy]; }
- (void)frkDismiss { if ([self frkAlive]) [self frkPop]; }

- (void)frkSetError:(NSString *)text {
    _errorText = [text copy];
    _errorLabel.text = _errorText;
}

// ---- view ----
- (void)frkBuild {
    [super frkBuild];
    CGSize s = self.frkRoot.bounds.size;
    CGFloat cardW = MIN(FRKP(800), s.width - FRKP(120)), pad = FRKP(40), cw = cardW - 2 * pad;
    CGFloat rowH = FRKP(60), gap = FRKP(12);
    _rowViews = [NSMutableArray array];
    _buttonViews = [NSMutableArray array];

    CGFloat msgH = 0;
    if (_message.length)
        msgH = ceil([_message boundingRectWithSize:CGSizeMake(cw, CGFLOAT_MAX) options:NSStringDrawingUsesLineFragmentOrigin
                                        attributes:@{NSFontAttributeName: FRKFont(20)} context:nil].size.height) + FRKP(4);
    CGFloat h = pad + FRKP(44);
    if (msgH) h += FRKP(12) + msgH;
    if (_fields.count) h += FRKP(20) + _fields.count * (rowH + gap) - gap + FRKP(8) + FRKP(28);
    h += FRKP(24) + FRKP(56) + pad;
    CGFloat cardH = MIN(h, s.height - FRKP(40));
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(floor((s.width - cardW) / 2), floor((s.height - cardH) / 2), cardW, cardH)];
    card.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.35];
    card.layer.cornerRadius = FRKP(14);
    card.layer.borderColor = FRKRGB(0x3a3a46).CGColor;
    card.layer.borderWidth = FRKP(2);
    [self.frkRoot addSubview:card];

    CGFloat y = pad;
    UILabel *title = FRKLabel(FRKLightFont(34), FRKColorText, 1);
    title.textAlignment = NSTextAlignmentCenter;
    title.text = _title;
    title.frame = CGRectMake(pad, y, cw, FRKP(44));
    [card addSubview:title];
    y += FRKP(44);
    if (msgH) {
        y += FRKP(12);
        UILabel *msg = FRKLabel(FRKFont(20), FRKColorDim, 0);
        msg.textAlignment = NSTextAlignmentCenter;
        msg.text = _message;
        msg.frame = CGRectMake(pad, y, cw, msgH);
        [card addSubview:msg];
        y += msgH;
    }

    __weak FRKDialog *me = self;
    if (_fields.count) {
        y += FRKP(20);
        for (FRKFormField *f in _fields) {
            CGRect frame = CGRectMake(pad, y, cw, rowH);
            UIView *view = nil;
            switch (f.type) {
                case FRKFieldText: case FRKFieldSecure: {
                    FRKTextField *t = [[FRKTextField alloc] initWithFrame:frame];
                    t.frkCaption = f.caption; t.frkPlaceholder = f.placeholder;
                    t.frkSecure = f.type == FRKFieldSecure; t.frkMaxLength = f.maxLength;
                    t.frkText = _values[f.key];
                    t.frkOnChange = ^(FRKTextField *field, NSString *text) { [me frkChanged:f value:text]; };
                    view = t;
                    break;
                }
                case FRKFieldSlider: {
                    FRKSlider *sl = [[FRKSlider alloc] initWithFrame:frame];
                    sl.frkCaption = f.caption; sl.frkMin = f.min; sl.frkMax = f.max; sl.frkStep = f.step;
                    sl.frkFormat = f.format;
                    sl.frkValue = [_values[f.key] doubleValue];
                    sl.frkOnChange = ^(FRKSlider *slider, double v) { [me frkChanged:f value:@(v)]; };
                    view = sl;
                    break;
                }
                case FRKFieldToggle: case FRKFieldChoice: {
                    FRKFormRow *row = [[FRKFormRow alloc] initWithFrame:frame caption:f.caption];
                    view = row;
                    break;
                }
            }
            [card addSubview:view];
            [_rowViews addObject:view];
            [self frkShowValueOf:f];
            y += rowH + gap;
        }
        y += -gap + FRKP(8);
        _errorLabel = FRKLabel(FRKFont(18), FRKRGB(0xff6b6b), 1);
        _errorLabel.textAlignment = NSTextAlignmentCenter;
        _errorLabel.text = _errorText;
        _errorLabel.frame = CGRectMake(pad, y, cw, FRKP(28));
        [card addSubview:_errorLabel];
        y += FRKP(28);
    }

    y += FRKP(24);
    CGFloat bw = MIN(FRKP(220), (cw - (_buttons.count - 1) * FRKP(20)) / _buttons.count);
    CGFloat total = _buttons.count * bw + (_buttons.count - 1) * FRKP(20), bx = pad + (cw - total) / 2;
    for (FRKDialogButton *b in _buttons) {
        UIView *v = [[UIView alloc] initWithFrame:CGRectMake(bx, y, bw, FRKP(56))];
        v.layer.cornerRadius = FRKP(8);
        v.layer.borderColor = [UIColor whiteColor].CGColor;
        UILabel *l = FRKLabel(FRKFont(22), FRKColorText, 1);
        l.textAlignment = NSTextAlignmentCenter;
        l.text = b.title;
        l.frame = v.bounds;
        l.tag = 1;
        [v addSubview:l];
        [card addSubview:v];
        [_buttonViews addObject:v];
        bx += bw + FRKP(20);
    }
    [self frkRefocus];
}

- (void)frkAppear:(BOOL)first {
    [super frkAppear:first];
    [self frkRefocus];
}

// Shows the stored value of a field in its row.
- (void)frkShowValueOf:(FRKFormField *)f {
    NSUInteger i = [_fields indexOfObject:f];
    if (i == NSNotFound || i >= _rowViews.count) return;
    id view = _rowViews[i];
    id v = _values[f.key];
    if (f.type == FRKFieldToggle) [(FRKFormRow *)view frkShowToggle:[v boolValue]];
    else if (f.type == FRKFieldChoice) [(FRKFormRow *)view frkShowChoice:v];
}

- (void)frkChanged:(FRKFormField *)f value:(id)v {
    _values[f.key] = v ?: @"";
    if (_frkOnChange) _frkOnChange(self, f, v);
}

- (void)frkRefocus {
    NSInteger nF = _fields.count;
    for (NSInteger i = 0; i < nF && i < (NSInteger)_rowViews.count; i++) {
        BOOL on = i == _focus;
        id view = _rowViews[i];
        if ([view isKindOfClass:[FRKTextField class]]) [(FRKTextField *)view setFrkFocused:on];
        else if ([view isKindOfClass:[FRKSlider class]]) [(FRKSlider *)view setFrkFocused:on];
        else [(FRKFormRow *)view setFrkFocused:on];
    }
    for (NSUInteger j = 0; j < _buttonViews.count; j++) {
        UIView *v = _buttonViews[j];
        FRKDialogButton *b = _buttons[j];
        BOOL on = _focus == nF && (NSInteger)j == _button;
        v.backgroundColor = on ? (b.style == FRKButtonDestructive ? FRKRGB(0xc23a3a) : FRKColorAccent) : FRKColorCard;
        v.layer.borderWidth = on ? FRKP(3) : 0;
        UILabel *l = (UILabel *)[v viewWithTag:1];
        l.textColor = on ? FRKColorText : b.style == FRKButtonDestructive ? FRKRGB(0xff6b6b)
                    : b.style == FRKButtonCancel ? FRKColorDim : FRKColorText;
    }
}

// ---- keys ----
- (void)frkPressButton {
    FRKDialogButton *b = _buttons[_button];
    BOOL dismiss = b.action ? b.action([_values copy]) : YES;
    if (dismiss) [self frkDismiss];
}

- (void)frkStepChoice:(FRKFormField *)f by:(NSInteger)delta wrap:(BOOL)wrap {
    NSArray *opts = f.options;
    if (!opts.count) return;
    NSInteger i = [opts indexOfObject:_values[f.key]];
    if (i == NSNotFound) i = 0;
    NSInteger n = i + delta, count = opts.count;
    if (wrap) n = (n % count + count) % count; else n = MAX(0, MIN(count - 1, n));
    if (n == i) return;
    [self frkChanged:f value:opts[n]];
    [self frkShowValueOf:f];
}

- (void)frkSetToggle:(FRKFormField *)f on:(BOOL)on {
    if ([_values[f.key] boolValue] == on) return;
    [self frkChanged:f value:@(on)];
    [self frkShowValueOf:f];
}

- (BOOL)frkKey:(FRKKey)key repeat:(BOOL)isRepeat {
    if ([super frkKey:key repeat:isRepeat]) return YES;
    NSInteger nF = _fields.count;
    BOOL onButtons = _focus == nF;
    FRKFormField *field = onButtons ? nil : _fields[_focus];
    switch (key) {
        case FRKKeyUp:
            if (_focus > 0) { _focus--; [self frkRefocus]; }
            return YES;
        case FRKKeyDown:
            if (_focus < nF) { _focus++; [self frkRefocus]; }
            return YES;
        case FRKKeyLeft: case FRKKeyRight: {
            int dir = key == FRKKeyLeft ? -1 : 1;
            if (onButtons) {
                _button = MAX(0, MIN((NSInteger)_buttons.count - 1, _button + dir));
                [self frkRefocus];
            } else if (field.type == FRKFieldSlider) {
                [(FRKSlider *)_rowViews[_focus] frkKey:key repeat:isRepeat];
            } else if (field.type == FRKFieldToggle) {
                [self frkSetToggle:field on:dir > 0];
            } else if (field.type == FRKFieldChoice) {
                [self frkStepChoice:field by:dir wrap:NO];
            }
            return YES;
        }
        case FRKKeySelect:
            if (onButtons) [self frkPressButton];
            else if (field.type == FRKFieldText || field.type == FRKFieldSecure)
                [(FRKTextField *)_rowViews[_focus] frkEditFrom:self title:field.caption];
            else if (field.type == FRKFieldToggle) [self frkSetToggle:field on:![_values[field.key] boolValue]];
            else if (field.type == FRKFieldChoice) [self frkStepChoice:field by:1 wrap:YES];
            return YES;
        case FRKKeyMenu:
            if (_frkOnCancel) _frkOnCancel(self);
            return NO;                                  // the screen pops itself
        default:
            return NO;
    }
}

@end
