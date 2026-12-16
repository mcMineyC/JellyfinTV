// FRKSlider: horizontal slider view driven by the remote's Left and Right.

#import "FRKit.h"

@implementation FRKSlider {
    UILabel *_captionLabel, *_valueLabel;
    UIView *_track, *_fill, *_knob;
    int _streak;
}

+ (CGFloat)frkDefaultHeight { return FRKP(60); }

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _frkMin = 0; _frkMax = 1; _frkStep = 0.1; _frkValue = 0; _frkShowsValue = YES;
        self.layer.cornerRadius = FRKP(8);
        self.layer.borderColor = [UIColor whiteColor].CGColor;
        _captionLabel = FRKLabel(FRKFont(20), FRKColorDim, 1);
        [self addSubview:_captionLabel];
        _valueLabel = FRKLabel(FRKFont(22), FRKColorText, 1);
        _valueLabel.textAlignment = NSTextAlignmentRight;
        [self addSubview:_valueLabel];
        _track = [[UIView alloc] init];
        _track.backgroundColor = [[UIColor whiteColor] colorWithAlphaComponent:0.22];
        _track.layer.cornerRadius = FRKP(4);
        [self addSubview:_track];
        _fill = [[UIView alloc] init];
        _fill.backgroundColor = FRKColorAccent;
        _fill.layer.cornerRadius = FRKP(4);
        [_track addSubview:_fill];
        _knob = [[UIView alloc] init];
        _knob.backgroundColor = [UIColor whiteColor];
        [self addSubview:_knob];
        [self frkRefresh];
    }
    return self;
}

- (void)setFrame:(CGRect)frame { [super setFrame:frame]; [self frkRefresh]; }

- (double)frkSnap:(double)v {
    if (_frkStep > 0) v = _frkMin + round((v - _frkMin) / _frkStep) * _frkStep;
    return MAX(_frkMin, MIN(_frkMax, v));
}

- (void)setFrkValue:(double)v { _frkValue = [self frkSnap:v]; [self frkRefresh]; }
- (void)setFrkMin:(double)v { _frkMin = v; _frkValue = [self frkSnap:_frkValue]; [self frkRefresh]; }
- (void)setFrkMax:(double)v { _frkMax = v; _frkValue = [self frkSnap:_frkValue]; [self frkRefresh]; }
- (void)setFrkStep:(double)v { _frkStep = v; _frkValue = [self frkSnap:_frkValue]; [self frkRefresh]; }
- (void)setFrkCaption:(NSString *)c { _frkCaption = [c copy]; [self frkRefresh]; }
- (void)setFrkShowsValue:(BOOL)b { _frkShowsValue = b; [self frkRefresh]; }
- (void)setFrkFocused:(BOOL)f { _frkFocused = f; [self frkRefresh]; }

- (NSString *)frkValueText {
    if (_frkFormat) return _frkFormat(_frkValue);
    int decimals = 0;
    if (_frkStep > 0 && _frkStep < 1) decimals = MIN(3, (int)ceil(-log10(_frkStep) - 1e-9));
    return [NSString stringWithFormat:@"%.*f", decimals, _frkValue];
}

- (void)frkRefresh {
    CGSize s = self.bounds.size;
    CGFloat pad = FRKP(20), cap = _frkCaption.length ? FRKP(220) : 0, val = _frkShowsValue ? FRKP(110) : 0;
    _captionLabel.text = _frkCaption;
    _captionLabel.frame = CGRectMake(pad, 0, cap, s.height);
    _valueLabel.hidden = !_frkShowsValue;
    _valueLabel.text = [self frkValueText];
    _valueLabel.frame = CGRectMake(s.width - pad - val, 0, val, s.height);
    CGFloat x = pad + cap, w = MAX(FRKP(40), s.width - 2 * pad - cap - val - (val ? FRKP(16) : 0));
    CGFloat th = FRKP(8);
    _track.frame = CGRectMake(x, (s.height - th) / 2, w, th);
    double range = _frkMax - _frkMin, frac = range > 0 ? (_frkValue - _frkMin) / range : 0;
    frac = MAX(0, MIN(1, frac));
    _fill.frame = CGRectMake(0, 0, w * frac, th);
    CGFloat k = _frkFocused ? FRKP(30) : FRKP(22);
    _knob.layer.cornerRadius = k / 2;
    _knob.frame = CGRectMake(x + w * frac - k / 2, (s.height - k) / 2, k, k);
    self.backgroundColor = _frkFocused ? FRKRGB(0x3a3a46) : FRKColorCard;
    self.layer.borderWidth = _frkFocused ? FRKP(3) : 0;
}

- (BOOL)frkKey:(FRKKey)key repeat:(BOOL)isRepeat {
    int dir = (key == FRKKeyLeft || key == FRKKeyRew) ? -1 : (key == FRKKeyRight || key == FRKKeyFwd) ? 1 : 0;
    if (!dir) return NO;
    _streak = isRepeat ? _streak + 1 : 0;
    double step = _frkStep > 0 ? _frkStep : (_frkMax - _frkMin) / 20;
    double old = _frkValue;
    self.frkValue = _frkValue + dir * step * (_streak > 10 ? 5 : 1);
    if (_frkValue != old && _frkOnChange) _frkOnChange(self, _frkValue);
    return YES;
}

@end
