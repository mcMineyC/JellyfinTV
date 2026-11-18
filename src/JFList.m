// JFList: seasons of a series / episodes of a season, with artwork and synopsis.
// JFMenu: plain option list used for settings and pickers.

#import "JF.h"

// A reusable vertical list of text rows with a moving highlight.
@interface JFRows : UIView
@property (nonatomic) NSInteger jfIndex;
- (void)jfSetTitles:(NSArray *)titles values:(NSArray *)values;
- (void)jfMove:(NSInteger)index animated:(BOOL)animated;
- (NSInteger)jfCount;
@end

@implementation JFRows {
    UIView *_scroller, *_highlight;
    NSMutableArray *_rows;
    CGFloat _rowH;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.clipsToBounds = YES;
        _rowH = JFP(52);
        _scroller = [[UIView alloc] initWithFrame:self.bounds];
        [self addSubview:_scroller];
        _highlight = [[UIView alloc] initWithFrame:CGRectZero];
        _highlight.backgroundColor = JFColorAccent;
        _highlight.layer.cornerRadius = JFP(6);
        [_scroller addSubview:_highlight];
        _rows = [NSMutableArray array];
    }
    return self;
}

- (NSInteger)jfCount { return _rows.count; }

- (void)jfSetTitles:(NSArray *)titles values:(NSArray *)values {
    for (UIView *v in _rows) [v removeFromSuperview];
    [_rows removeAllObjects];
    CGFloat w = self.bounds.size.width;
    for (NSUInteger i = 0; i < titles.count; i++) {
        UIView *row = [[UIView alloc] initWithFrame:CGRectMake(0, i * _rowH, w, _rowH)];
        NSString *value = i < values.count ? values[i] : @"";
        CGFloat vw = value.length ? MIN(w * 0.45, [value sizeWithAttributes:@{NSFontAttributeName: JFFont(20)}].width + JFP(4)) : 0;
        UILabel *t = JFLabel(JFFont(22), JFColorText, 1);
        t.text = titles[i];
        t.frame = CGRectMake(JFP(18), 0, w - JFP(36) - vw - (vw ? JFP(12) : 0), _rowH);
        [row addSubview:t];
        if (vw) {
            UILabel *v = JFLabel(JFFont(20), JFRGB(0xd0d0d8), 1);
            v.text = value; v.textAlignment = NSTextAlignmentRight;
            v.frame = CGRectMake(w - JFP(18) - vw, 0, vw, _rowH);
            [row addSubview:v];
        }
        [_scroller addSubview:row];
        [_rows addObject:row];
    }
    _highlight.hidden = _rows.count == 0;
    _jfIndex = MAX(0, MIN(_jfIndex, (NSInteger)_rows.count - 1));
    [self jfMove:_jfIndex animated:NO];
}

- (void)jfMove:(NSInteger)index animated:(BOOL)animated {
    if (!_rows.count) return;
    _jfIndex = MAX(0, MIN(index, (NSInteger)_rows.count - 1));
    CGFloat h = self.bounds.size.height, total = _rows.count * _rowH;
    CGFloat y = _jfIndex * _rowH, off = -_scroller.frame.origin.y;
    if (y < off + _rowH) off = y - _rowH;
    if (y + 2 * _rowH > off + h) off = y + 2 * _rowH - h;
    off = MAX(0, MIN(off, MAX(0, total - h)));
    void (^apply)(void) = ^{
        self->_scroller.frame = CGRectMake(0, -off, self.bounds.size.width, MAX(total, h));
        self->_highlight.frame = CGRectMake(0, y + JFP(3), self.bounds.size.width, self->_rowH - JFP(6));
    };
    if (animated) [UIView animateWithDuration:0.12 delay:0 options:UIViewAnimationOptionBeginFromCurrentState animations:apply completion:nil];
    else apply();
}

@end

// ---- JFList ------------------------------------------------------------------
@implementation JFList {
    NSDictionary *_parent;
    NSArray *_children;
    UIImageView *_backdrop, *_art;
    UILabel *_header, *_name, *_meta, *_overview;
    JFRows *_rows;
    BOOL _episodes;
}

- (instancetype)initWithParent:(NSDictionary *)parent {
    if ((self = [super init])) {
        _parent = parent;
        _episodes = [JFItemType(parent) isEqualToString:@"Season"];
    }
    return self;
}

- (void)jfBuild {
    CGSize s = self.jfRoot.bounds.size;
    _backdrop = [[UIImageView alloc] initWithFrame:self.jfRoot.bounds];
    _backdrop.contentMode = UIViewContentModeScaleAspectFill;
    _backdrop.clipsToBounds = YES;
    [self.jfRoot addSubview:_backdrop];
    UIView *dim = [[UIView alloc] initWithFrame:self.jfRoot.bounds];
    dim.backgroundColor = [JFColorBG colorWithAlphaComponent:0.86];
    [self.jfRoot addSubview:dim];
    [JFImages load:JFBackdropURL(_parent) into:_backdrop];

    _header = JFLabel(JFLightFont(34), JFColorText, 1);
    _header.text = _episodes ? [NSString stringWithFormat:@"%@  ·  %@", JFStr(_parent[@"SeriesName"]), JFStr(_parent[@"Name"])]
                             : JFStr(_parent[@"Name"]);
    _header.frame = CGRectMake(JFP(60), JFP(34), s.width - JFP(120), JFP(44));
    [self.jfRoot addSubview:_header];

    CGFloat lw = JFP(430);
    _art = [[UIImageView alloc] initWithFrame:CGRectZero];
    _art.contentMode = UIViewContentModeScaleAspectFill;
    _art.clipsToBounds = YES;
    _art.backgroundColor = JFColorCard;
    _art.layer.cornerRadius = JFP(4);
    [self.jfRoot addSubview:_art];
    _name = JFLabel(JFBoldFont(22), JFColorText, 2);
    [self.jfRoot addSubview:_name];
    _meta = JFLabel(JFFont(17), JFColorDim, 1);
    [self.jfRoot addSubview:_meta];
    _overview = JFLabel(JFFont(17), JFRGB(0xc8c8d0), 0);
    [self.jfRoot addSubview:_overview];
    _rows = [[JFRows alloc] initWithFrame:CGRectMake(JFP(60) + lw + JFP(50), JFP(104), s.width - lw - JFP(170), s.height - JFP(140))];
    [self.jfRoot addSubview:_rows];
}

- (void)jfAppear:(BOOL)first { [self jfLoad]; }

- (void)jfLoad {
    JFAPI *api = [JFAPI shared];
    NSString *path; NSDictionary *params;
    if (_episodes) {
        path = [NSString stringWithFormat:@"/Shows/%@/Episodes", JFStr(_parent[@"SeriesId"])];
        params = @{@"userId": api.userId, @"seasonId": JFStr(_parent[@"Id"]), @"Fields": @"Overview,PrimaryImageAspectRatio"};
    } else {
        path = [NSString stringWithFormat:@"/Shows/%@/Seasons", JFStr(_parent[@"Id"])];
        params = @{@"userId": api.userId, @"Fields": @"Overview,ChildCount,PrimaryImageAspectRatio"};
    }
    if (!_children) [self jfBusy:YES];
    [api GET:path params:params done:^(id json, NSError *error) {
        [self jfBusy:NO];
        NSArray *arr = [json isKindOfClass:[NSDictionary class]] ? json[@"Items"] : nil;
        if (![arr isKindOfClass:[NSArray class]]) {
            if (!self->_children) [self jfNotice:[NSString stringWithFormat:@"Could not load.\n%@", JFErrorText(error)]];
            return;
        }
        BOOL firstLoad = self->_children == nil;
        self->_children = arr;
        if (!arr.count) { [self jfNotice:@"Nothing here."]; return; }
        NSMutableArray *titles = [NSMutableArray array], *values = [NSMutableArray array];
        NSInteger firstUnplayed = -1;
        for (NSUInteger i = 0; i < arr.count; i++) {
            NSDictionary *it = arr[i];
            NSString *t = JFStr(it[@"Name"]);
            if (self->_episodes && it[@"IndexNumber"]) t = [NSString stringWithFormat:@"%@.  %@", it[@"IndexNumber"], t];
            [titles addObject:t];
            NSString *v = @"";
            double p = JFProgress(it);
            NSInteger unplayed = [it[@"UserData"][@"UnplayedItemCount"] integerValue];
            if (JFPlayed(it)) v = @"✓";
            else if (p > 0.01) v = [NSString stringWithFormat:@"%d%%", (int)(p * 100)];
            else if (unplayed > 0) v = [NSString stringWithFormat:@"%ld", (long)unplayed];
            [values addObject:v];
            if (firstUnplayed < 0 && !JFPlayed(it)) firstUnplayed = i;
        }
        if (firstLoad && firstUnplayed > 0) self->_rows.jfIndex = firstUnplayed;
        [self->_rows jfSetTitles:titles values:values];
        [self jfShowInfo];
    }];
}

- (void)jfShowInfo {
    if (_rows.jfIndex >= (NSInteger)_children.count) return;
    NSDictionary *it = _children[_rows.jfIndex];
    CGFloat x = JFP(60), y = JFP(110), lw = JFP(430);
    CGSize as = _episodes ? CGSizeMake(lw, lw * 9 / 16) : CGSizeMake(JFP(220), JFP(330));
    _art.frame = CGRectMake(x, y, as.width, as.height);
    [JFImages load:JFImageURL(it, _episodes ? JFTileThumb : JFTilePoster, as.width) into:_art];
    y += as.height + JFP(18);
    _name.text = JFStr(it[@"Name"]);
    CGFloat nh = [_name sizeThatFits:CGSizeMake(lw, JFP(60))].height;
    _name.frame = CGRectMake(x, y, lw, nh); y += nh + JFP(6);
    _meta.text = _episodes ? JFItemMeta(it) : JFItemSubtitle(it, JFTilePoster);
    _meta.frame = CGRectMake(x, y, lw, JFP(22)); y += JFP(30);
    _overview.text = JFStr(it[@"Overview"]);
    CGFloat maxH = self.jfRoot.bounds.size.height - y - JFP(40);
    CGFloat oh = MIN(maxH, [_overview sizeThatFits:CGSizeMake(lw, CGFLOAT_MAX)].height);
    _overview.frame = CGRectMake(x, y, lw, MAX(0, oh));
}

- (void)jfInfoSoon {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(jfShowInfo) object:nil];
    [self performSelector:@selector(jfShowInfo) withObject:nil afterDelay:0.15];
}

- (BOOL)jfKey:(JFKey)key repeat:(BOOL)isRepeat {
    if (!_children.count) return NO;
    NSDictionary *it = _children[_rows.jfIndex];
    switch (key) {
        case JFKeyUp: [_rows jfMove:_rows.jfIndex - 1 animated:YES]; [self jfInfoSoon]; return YES;
        case JFKeyDown: [_rows jfMove:_rows.jfIndex + 1 animated:YES]; [self jfInfoSoon]; return YES;
        case JFKeySelect: { JFScreen *n = JFScreenForItem(it); if (n) [self jfPush:n]; else if (it) [self jfToast:@"Music, books and photos aren't supported on Apple TV."]; return YES; }
        case JFKeyPlayPause:
            if (JFIsPlayable(it)) {
                double pos = [it[@"UserData"][@"PlaybackPositionTicks"] doubleValue] / 1e7;
                [self jfPush:[[JFPlayer alloc] initWithItem:it startSeconds:pos audioIndex:nil subtitleIndex:nil]];
            }
            return YES;
        default: return NO;
    }
}

@end

// ---- JFMenu ------------------------------------------------------------------
@implementation JFMenuItem
+ (JFMenuItem *)title:(NSString *)title value:(NSString *)value action:(void (^)(void))action {
    JFMenuItem *i = [[JFMenuItem alloc] init];
    i.title = title ?: @""; i.value = value ?: @""; i.action = action;
    return i;
}
@end

@implementation JFMenu {
    NSString *_title;
    UILabel *_header, *_footer;
    JFRows *_rows;
    NSArray *_items;
}

- (instancetype)initWithTitle:(NSString *)title {
    if ((self = [super init])) _title = [title copy];
    return self;
}

- (void)jfBuild {
    CGSize s = self.jfRoot.bounds.size;
    CGFloat w = JFP(760), x = floor((s.width - w) / 2);
    _header = JFLabel(JFLightFont(36), JFColorText, 1);
    _header.textAlignment = NSTextAlignmentCenter;
    _header.text = _title;
    _header.frame = CGRectMake(x, JFP(60), w, JFP(48));
    [self.jfRoot addSubview:_header];
    _rows = [[JFRows alloc] initWithFrame:CGRectMake(x, JFP(140), w, s.height - JFP(290))];
    [self.jfRoot addSubview:_rows];
    _footer = JFLabel(JFFont(18), JFColorDim, 3);
    _footer.textAlignment = NSTextAlignmentCenter;
    _footer.frame = CGRectMake(x, s.height - JFP(130), w, JFP(80));
    _footer.text = _jfFooter;
    [self.jfRoot addSubview:_footer];
}

- (void)setJfFooter:(NSString *)footer { _jfFooter = [footer copy]; _footer.text = footer; }

- (void)jfAppear:(BOOL)first { [self jfReload]; }

- (void)jfReload {
    if (!_rows) return;
    _items = _jfItemsBlock ? _jfItemsBlock() : @[];
    [_rows jfSetTitles:[_items valueForKey:@"title"]
                values:[_items valueForKey:@"value"]];
}

- (BOOL)jfKey:(JFKey)key repeat:(BOOL)isRepeat {
    if (!_items.count) return NO;
    switch (key) {
        case JFKeyUp: [_rows jfMove:_rows.jfIndex - 1 animated:YES]; return YES;
        case JFKeyDown: [_rows jfMove:_rows.jfIndex + 1 animated:YES]; return YES;
        case JFKeySelect: {
            JFMenuItem *item = _items[_rows.jfIndex];
            if (item.action) item.action();
            if ([self jfAlive]) [self jfReload];
            return YES;
        }
        default: return NO;
    }
}

@end
