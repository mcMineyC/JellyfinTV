// FRKRows: a vertical list of text rows with a moving highlight.
// FRKMenu: option list built from blocks, used for settings and pickers.

#import "FRKit.h"

@implementation FRKRows {
    UIView *_scroller, *_highlight;
    NSMutableArray *_rows;
    CGFloat _rowH;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.clipsToBounds = YES;
        _rowH = FRKP(52);
        _scroller = [[UIView alloc] initWithFrame:self.bounds];
        [self addSubview:_scroller];
        _highlight = [[UIView alloc] initWithFrame:CGRectZero];
        _highlight.backgroundColor = FRKColorAccent;
        _highlight.layer.cornerRadius = FRKP(6);
        [_scroller addSubview:_highlight];
        _rows = [NSMutableArray array];
    }
    return self;
}

- (NSInteger)frkCount { return _rows.count; }

- (void)frkSetTitles:(NSArray *)titles values:(NSArray *)values {
    for (UIView *v in _rows) [v removeFromSuperview];
    [_rows removeAllObjects];
    CGFloat w = self.bounds.size.width;
    for (NSUInteger i = 0; i < titles.count; i++) {
        UIView *row = [[UIView alloc] initWithFrame:CGRectMake(0, i * _rowH, w, _rowH)];
        NSString *value = i < values.count ? values[i] : @"";
        CGFloat vw = value.length ? MIN(w * 0.45, [value sizeWithAttributes:@{NSFontAttributeName: FRKFont(20)}].width + FRKP(4)) : 0;
        UILabel *t = FRKLabel(FRKFont(22), FRKColorText, 1);
        t.text = titles[i];
        t.frame = CGRectMake(FRKP(18), 0, w - FRKP(36) - vw - (vw ? FRKP(12) : 0), _rowH);
        [row addSubview:t];
        if (vw) {
            UILabel *v = FRKLabel(FRKFont(20), FRKRGB(0xd0d0d8), 1);
            v.text = value; v.textAlignment = NSTextAlignmentRight;
            v.frame = CGRectMake(w - FRKP(18) - vw, 0, vw, _rowH);
            [row addSubview:v];
        }
        [_scroller addSubview:row];
        [_rows addObject:row];
    }
    _highlight.hidden = _rows.count == 0;
    _frkIndex = MAX(0, MIN(_frkIndex, (NSInteger)_rows.count - 1));
    [self frkMove:_frkIndex animated:NO];
}

- (void)frkMove:(NSInteger)index animated:(BOOL)animated {
    if (!_rows.count) return;
    _frkIndex = MAX(0, MIN(index, (NSInteger)_rows.count - 1));
    CGFloat h = self.bounds.size.height, total = _rows.count * _rowH;
    CGFloat y = _frkIndex * _rowH, off = -_scroller.frame.origin.y;
    if (y < off + _rowH) off = y - _rowH;
    if (y + 2 * _rowH > off + h) off = y + 2 * _rowH - h;
    off = MAX(0, MIN(off, MAX(0, total - h)));
    void (^apply)(void) = ^{
        self->_scroller.frame = CGRectMake(0, -off, self.bounds.size.width, MAX(total, h));
        self->_highlight.frame = CGRectMake(0, y + FRKP(3), self.bounds.size.width, self->_rowH - FRKP(6));
    };
    if (animated) [UIView animateWithDuration:0.12 delay:0 options:UIViewAnimationOptionBeginFromCurrentState animations:apply completion:nil];
    else apply();
}

@end

// ---- FRKMenu -----------------------------------------------------------------
@implementation FRKMenuItem
+ (FRKMenuItem *)title:(NSString *)title value:(NSString *)value action:(void (^)(void))action {
    FRKMenuItem *i = [[FRKMenuItem alloc] init];
    i.title = title ?: @""; i.value = value ?: @""; i.action = action;
    return i;
}
@end

@implementation FRKMenu {
    NSString *_title;
    UILabel *_header, *_footer;
    FRKRows *_rows;
    NSArray *_items;
}

- (instancetype)initWithTitle:(NSString *)title {
    if ((self = [super init])) _title = [title copy];
    return self;
}

+ (instancetype)menuWithTitle:(NSString *)title items:(NSArray *(^)(void))items {
    FRKMenu *m = [[self alloc] initWithTitle:title];
    m.frkItemsBlock = items;
    return m;
}

- (void)frkBuild {
    [super frkBuild];       // runs the frkOnBuild block, if any
    CGSize s = self.frkRoot.bounds.size;
    CGFloat w = FRKP(760), x = floor((s.width - w) / 2);
    _header = FRKLabel(FRKLightFont(36), FRKColorText, 1);
    _header.textAlignment = NSTextAlignmentCenter;
    _header.text = _title;
    _header.frame = CGRectMake(x, FRKP(60), w, FRKP(48));
    [self.frkRoot addSubview:_header];
    _rows = [[FRKRows alloc] initWithFrame:CGRectMake(x, FRKP(140), w, s.height - FRKP(290))];
    _rows.frkIndex = _frkFocus;
    [self.frkRoot addSubview:_rows];
    _footer = FRKLabel(FRKFont(18), FRKColorDim, 3);
    _footer.textAlignment = NSTextAlignmentCenter;
    _footer.frame = CGRectMake(x, s.height - FRKP(130), w, FRKP(80));
    _footer.text = _frkFooter;
    [self.frkRoot addSubview:_footer];
}

- (void)setFrkFooter:(NSString *)footer { _frkFooter = [footer copy]; _footer.text = footer; }

- (void)frkAppear:(BOOL)first { [self frkReload]; [super frkAppear:first]; }

- (void)frkReload {
    if (!_rows) return;
    _items = _frkItemsBlock ? _frkItemsBlock() : @[];
    [_rows frkSetTitles:[_items valueForKey:@"title"]
                 values:[_items valueForKey:@"value"]];
}

- (BOOL)frkKey:(FRKKey)key repeat:(BOOL)isRepeat {
    if (!_items.count) return [super frkKey:key repeat:isRepeat];
    switch (key) {
        case FRKKeyUp: [_rows frkMove:_rows.frkIndex - 1 animated:YES]; return YES;
        case FRKKeyDown: [_rows frkMove:_rows.frkIndex + 1 animated:YES]; return YES;
        case FRKKeySelect: {
            FRKMenuItem *item = _items[_rows.frkIndex];
            if (item.action) item.action();
            if ([self frkAlive]) [self frkReload];
            return YES;
        }
        default: return [super frkKey:key repeat:isRepeat];
    }
}

@end
