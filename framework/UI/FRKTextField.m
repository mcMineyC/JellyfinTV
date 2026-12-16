// FRKTextField: single-line text field display, edited through FRKKeyboard.

#import "FRKit.h"

@implementation FRKTextField {
    UILabel *_captionLabel, *_valueLabel;
}

+ (CGFloat)frkDefaultHeight { return FRKP(60); }

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        // Layer rounding and borders, no clipsToBounds (a mask costs an offscreen pass).
        self.layer.cornerRadius = FRKP(8);
        self.layer.borderColor = [UIColor whiteColor].CGColor;
        _captionLabel = FRKLabel(FRKFont(20), FRKColorDim, 1);
        [self addSubview:_captionLabel];
        _valueLabel = FRKLabel(FRKFont(24), FRKColorText, 1);
        [self addSubview:_valueLabel];
        [self frkRefresh];
    }
    return self;
}

- (void)setFrame:(CGRect)frame { [super setFrame:frame]; [self frkRefresh]; }

- (void)setFrkText:(NSString *)text { _frkText = [text copy]; [self frkRefresh]; }
- (void)setFrkCaption:(NSString *)caption { _frkCaption = [caption copy]; [self frkRefresh]; }
- (void)setFrkPlaceholder:(NSString *)placeholder { _frkPlaceholder = [placeholder copy]; [self frkRefresh]; }
- (void)setFrkSecure:(BOOL)secure { _frkSecure = secure; [self frkRefresh]; }
- (void)setFrkFocused:(BOOL)focused { _frkFocused = focused; [self frkRefresh]; }

- (void)frkRefresh {
    CGSize s = self.bounds.size;
    CGFloat pad = FRKP(20), cap = _frkCaption.length ? FRKP(220) : 0;
    _captionLabel.text = _frkCaption;
    _captionLabel.frame = CGRectMake(pad, 0, cap, s.height);
    _valueLabel.frame = CGRectMake(pad + cap, 0, s.width - 2 * pad - cap, s.height);
    BOOL empty = _frkText.length == 0;
    if (empty) {
        _valueLabel.text = _frkPlaceholder ?: @"";
        _valueLabel.textColor = FRKColorDim;
    } else {
        _valueLabel.text = _frkSecure ? [@"" stringByPaddingToLength:_frkText.length withString:@"•" startingAtIndex:0] : _frkText;
        _valueLabel.textColor = FRKColorText;
    }
    self.backgroundColor = _frkFocused ? FRKRGB(0x3a3a46) : FRKColorCard;
    self.layer.borderWidth = _frkFocused ? FRKP(3) : 0;
}

- (void)frkEditFrom:(FRKScreen *)screen title:(NSString *)title {
    __weak FRKTextField *me = self;
    NSString *heading = title.length ? title : (_frkCaption ?: @"");
    FRKKeyboard *kb = [[FRKKeyboard alloc] initWithTitle:heading text:_frkText ?: @"" secure:_frkSecure
                                                    done:^(NSString *text) {
        FRKTextField *f = me;
        if (!f) return;
        if (f->_frkMaxLength > 0 && text.length > (NSUInteger)f->_frkMaxLength) text = [text substringToIndex:f->_frkMaxLength];
        f.frkText = text;
        if (f->_frkOnChange) f->_frkOnChange(f, f->_frkText);
    }];
    [screen frkPush:kb];
}

@end
