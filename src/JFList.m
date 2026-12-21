// Series -> seasons, Season -> episodes: rows on the right, artwork and description of the
// focused row on the left. (The generic rows and menu widgets live in FRKit/UI/FRKRows.m and FRKMenu.m.)

#import "JF.h"

@implementation JFList {
    NSDictionary *_parent;
    NSArray *_children;
    UIImageView *_backdrop, *_art;
    UILabel *_header, *_name, *_meta, *_overview;
    FRKRows *_rows;
    BOOL _episodes;
}

- (instancetype)initWithParent:(NSDictionary *)parent {
    if ((self = [super init])) {
        _parent = parent;
        _episodes = [JFItemType(parent) isEqualToString:@"Season"];
    }
    return self;
}

- (void)frkBuild {
    CGSize s = self.frkRoot.bounds.size;
    _backdrop = [[UIImageView alloc] initWithFrame:self.frkRoot.bounds];
    _backdrop.contentMode = UIViewContentModeScaleAspectFill;
    _backdrop.clipsToBounds = YES;
    [self.frkRoot addSubview:_backdrop];
    UIView *dim = [[UIView alloc] initWithFrame:self.frkRoot.bounds];
    dim.backgroundColor = [FRKColorBG colorWithAlphaComponent:0.86];
    [self.frkRoot addSubview:dim];
    [FRKImages load:JFBackdropURL(_parent) into:_backdrop];

    _header = FRKLabel(FRKLightFont(34), FRKColorText, 1);
    _header.text = _episodes ? [NSString stringWithFormat:@"%@  ·  %@", JFStr(_parent[@"SeriesName"]), JFStr(_parent[@"Name"])]
                             : JFStr(_parent[@"Name"]);
    _header.frame = CGRectMake(FRKP(60), FRKP(34), s.width - FRKP(120), FRKP(44));
    [self.frkRoot addSubview:_header];

    CGFloat lw = FRKP(430);
    _art = [[UIImageView alloc] initWithFrame:CGRectZero];
    _art.contentMode = UIViewContentModeScaleAspectFill;
    _art.clipsToBounds = YES;
    _art.backgroundColor = FRKColorCard;
    _art.layer.cornerRadius = FRKP(4);
    [self.frkRoot addSubview:_art];
    _name = FRKLabel(FRKBoldFont(22), FRKColorText, 2);
    [self.frkRoot addSubview:_name];
    _meta = FRKLabel(FRKFont(17), FRKColorDim, 1);
    [self.frkRoot addSubview:_meta];
    _overview = FRKLabel(FRKFont(17), FRKRGB(0xc8c8d0), 0);
    [self.frkRoot addSubview:_overview];
    _rows = [[FRKRows alloc] initWithFrame:CGRectMake(FRKP(60) + lw + FRKP(50), FRKP(104), s.width - lw - FRKP(170), s.height - FRKP(140))];
    [self.frkRoot addSubview:_rows];
}

- (void)frkAppear:(BOOL)first { [self jfLoad]; }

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
    if (!_children) [self frkBusy:YES];
    [api GET:path params:params done:^(id json, NSError *error) {
        [self frkBusy:NO];
        NSArray *arr = [json isKindOfClass:[NSDictionary class]] ? json[@"Items"] : nil;
        if (![arr isKindOfClass:[NSArray class]]) {
            if (!self->_children) [self frkNotice:[NSString stringWithFormat:@"Could not load.\n%@", JFErrorText(error)]];
            return;
        }
        BOOL firstLoad = self->_children == nil;
        self->_children = arr;
        if (!arr.count) { [self frkNotice:@"Nothing here."]; return; }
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
        if (firstLoad && firstUnplayed > 0) self->_rows.frkIndex = firstUnplayed;
        [self->_rows frkSetTitles:titles values:values];
        [self jfShowInfo];
    }];
}

- (void)jfShowInfo {
    if (_rows.frkIndex >= (NSInteger)_children.count) return;
    NSDictionary *it = _children[_rows.frkIndex];
    CGFloat x = FRKP(60), y = FRKP(110), lw = FRKP(430);
    CGSize as = _episodes ? CGSizeMake(lw, lw * 9 / 16) : CGSizeMake(FRKP(220), FRKP(330));
    _art.frame = CGRectMake(x, y, as.width, as.height);
    [FRKImages load:JFImageURL(it, _episodes ? FRKTileThumb : FRKTilePoster, as.width) into:_art];
    y += as.height + FRKP(18);
    _name.text = JFStr(it[@"Name"]);
    CGFloat nh = [_name sizeThatFits:CGSizeMake(lw, FRKP(60))].height;
    _name.frame = CGRectMake(x, y, lw, nh); y += nh + FRKP(6);
    _meta.text = _episodes ? JFItemMeta(it) : JFItemSubtitle(it, FRKTilePoster);
    _meta.frame = CGRectMake(x, y, lw, FRKP(22)); y += FRKP(30);
    _overview.text = JFStr(it[@"Overview"]);
    CGFloat maxH = self.frkRoot.bounds.size.height - y - FRKP(40);
    CGFloat oh = MIN(maxH, [_overview sizeThatFits:CGSizeMake(lw, CGFLOAT_MAX)].height);
    _overview.frame = CGRectMake(x, y, lw, MAX(0, oh));
}

- (void)jfInfoSoon {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(jfShowInfo) object:nil];
    [self performSelector:@selector(jfShowInfo) withObject:nil afterDelay:0.15];
}

- (BOOL)frkKey:(FRKKey)key repeat:(BOOL)isRepeat {
    if (!_children.count) return NO;
    NSDictionary *it = _children[_rows.frkIndex];
    switch (key) {
        case FRKKeyUp: [_rows frkMove:_rows.frkIndex - 1 animated:YES]; [self jfInfoSoon]; return YES;
        case FRKKeyDown: [_rows frkMove:_rows.frkIndex + 1 animated:YES]; [self jfInfoSoon]; return YES;
        case FRKKeySelect: { FRKScreen *n = JFScreenForItem(it); if (n) [self frkPush:n]; else if (it) [self frkToast:@"Books and photos aren't supported on Apple TV."]; return YES; }
        case FRKKeyPlayPause:
            if (JFIsPlayable(it)) {
                double pos = [it[@"UserData"][@"PlaybackPositionTicks"] doubleValue] / 1e7;
                [self frkPush:[[JFPlayer alloc] initWithItem:it startSeconds:pos audioIndex:nil subtitleIndex:nil]];
            }
            return YES;
        default: return NO;
    }
}

@end
