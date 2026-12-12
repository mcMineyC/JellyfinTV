// FRKTile: artwork tile with title, subtitle, progress bar and badge. Data-agnostic.

#import "FRKit.h"

@implementation FRKTile {
    FRKTileStyle _style;
    UIView *_art;               // scaled as a unit when focused
    UIImageView *_image;
    UILabel *_placeholder, *_title, *_sub, *_badge;
    UIView *_progressBack, *_progressFill;
    BOOL _lit;
}

+ (CGSize)artSizeForStyle:(FRKTileStyle)style {
    switch (style) {
        case FRKTilePoster: return CGSizeMake(FRKP(160), FRKP(240));
        case FRKTileThumb:  return CGSizeMake(FRKP(272), FRKP(153));
        case FRKTileSquare: return CGSizeMake(FRKP(180), FRKP(180));
        case FRKTileAction: return CGSizeMake(FRKP(220), FRKP(90));
    }
    return CGSizeZero;
}

+ (CGSize)sizeForStyle:(FRKTileStyle)style {
    CGSize a = [self artSizeForStyle:style];
    return CGSizeMake(a.width, a.height + (style == FRKTileAction ? 0 : FRKP(56)));
}

- (FRKTileStyle)frkStyle { return _style; }

- (instancetype)initWithStyle:(FRKTileStyle)style {
    CGSize total = [FRKTile sizeForStyle:style], art = [FRKTile artSizeForStyle:style];
    if ((self = [super initWithFrame:CGRectMake(0, 0, total.width, total.height)])) {
        _style = style;
        _art = [[UIView alloc] initWithFrame:CGRectMake(0, 0, art.width, art.height)];
        // No clipsToBounds anywhere in a tile: a rounded mask costs an offscreen render pass
        // per tile per frame, which is what made the grids stutter on the A5. Backgrounds and
        // borders round without a mask, and artwork comes with its corners baked in.
        _art.backgroundColor = FRKColorCard;
        _art.layer.cornerRadius = FRKP(4);
        _art.layer.borderColor = [UIColor whiteColor].CGColor;
        [self addSubview:_art];

        _placeholder = FRKLabel(style == FRKTileAction ? FRKFont(22) : FRKFont(17), style == FRKTileAction ? FRKColorText : FRKColorDim, 3);
        _placeholder.textAlignment = NSTextAlignmentCenter;
        _placeholder.frame = CGRectInset(_art.bounds, FRKP(10), FRKP(8));
        [_art addSubview:_placeholder];

        if (style != FRKTileAction) {
            _image = [[UIImageView alloc] initWithFrame:_art.bounds];
            _image.contentMode = UIViewContentModeScaleToFill;   // decoded at exactly this size
            [_art addSubview:_image];

            CGFloat inset = FRKP(6), ph = FRKP(5);
            _progressBack = [[UIView alloc] initWithFrame:CGRectMake(inset, art.height - inset - ph, art.width - 2 * inset, ph)];
            _progressBack.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.6];
            _progressBack.layer.cornerRadius = ph / 2;
            _progressFill = [[UIView alloc] initWithFrame:CGRectZero];
            _progressFill.backgroundColor = FRKColorAccent;
            _progressFill.layer.cornerRadius = ph / 2;
            [_progressBack addSubview:_progressFill];
            [_art addSubview:_progressBack];

            _badge = FRKLabel(FRKBoldFont(14), FRKColorText, 1);
            _badge.textAlignment = NSTextAlignmentCenter;
            // Layer background, not UILabel's: the latter only rounds with a mask on iOS 8.
            _badge.layer.backgroundColor = FRKColorAccent.CGColor;
            _badge.layer.cornerRadius = FRKP(12);
            [_art addSubview:_badge];

            _title = FRKLabel(FRKFont(17), FRKColorDim, 1);
            _title.frame = CGRectMake(0, art.height + FRKP(10), art.width, FRKP(22));
            _title.backgroundColor = FRKColorBG; _title.opaque = YES;     // no blending
            [self addSubview:_title];
            _sub = FRKLabel(FRKFont(14), FRKColorDim, 1);
            _sub.frame = CGRectMake(0, art.height + FRKP(32), art.width, FRKP(18));
            _sub.backgroundColor = FRKColorBG; _sub.opaque = YES;
            [self addSubview:_sub];
        }
    }
    return self;
}

- (void)frkSetTitle:(NSString *)title subtitle:(NSString *)subtitle placeholder:(NSString *)placeholder
           imageURL:(NSURL *)imageURL progress:(double)progress badge:(NSString *)badge {
    CGSize art = _art.bounds.size;
    _placeholder.text = placeholder ?: @"";
    if (_style == FRKTileAction) return;
    _title.text = title ?: @"";
    _sub.text = subtitle ?: @"";
    [FRKImages load:imageURL into:_image size:art radius:_art.layer.cornerRadius];

    _progressBack.hidden = !(progress > 0.01 && progress < 0.99);
    _progressFill.frame = CGRectMake(0, 0, _progressBack.bounds.size.width * progress, _progressBack.bounds.size.height);

    _badge.hidden = badge.length == 0;
    if (badge.length) {
        _badge.text = badge;
        CGFloat bw = MAX(FRKP(24), [badge sizeWithAttributes:@{NSFontAttributeName: _badge.font}].width + FRKP(12));
        _badge.frame = CGRectMake(art.width - bw - FRKP(6), FRKP(6), bw, FRKP(24));
    }
}

- (BOOL)frkLit { return _lit; }
- (void)setFrkLit:(BOOL)lit { [self setFrkLit:lit animated:NO]; }

- (void)setFrkLit:(BOOL)lit animated:(BOOL)animated {
    if (_lit == lit) return;
    _lit = lit;
    void (^apply)(void) = ^{
        CGFloat s = self->_style == FRKTileThumb ? 1.07 : 1.09;
        self->_art.transform = lit ? CGAffineTransformMakeScale(s, s) : CGAffineTransformIdentity;
        // Keep the labels below the enlarged artwork.
        CGFloat dy = lit ? self->_art.bounds.size.height * (s - 1) / 2 : 0;
        self->_title.transform = CGAffineTransformMakeTranslation(0, dy);
        self->_sub.transform = CGAffineTransformMakeTranslation(0, dy);
    };
    _art.layer.borderWidth = lit ? FRKP(3) : 0;
    _title.textColor = lit ? FRKColorText : FRKColorDim;
    if (_style == FRKTileAction) _art.backgroundColor = lit ? FRKColorAccent : FRKColorCard;
    if (lit) [self.superview bringSubviewToFront:self];
    if (animated) [UIView animateWithDuration:0.15 delay:0 options:UIViewAnimationOptionBeginFromCurrentState
                                   animations:apply completion:nil];
    else apply();
}

@end
