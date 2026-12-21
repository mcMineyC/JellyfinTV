// Series -> seasons, Season -> episodes: FRKMediaListScreen (rows on the right, artwork and description of
// the focused row on the left), fed from the Jellyfin API.

#import "JF.h"

@implementation JFList {
    NSDictionary *_parent;
    NSArray *_children;
    BOOL _episodes;
}

- (instancetype)initWithParent:(NSDictionary *)parent {
    if ((self = [super init])) {
        _parent = parent;
        _episodes = [JFItemType(parent) isEqualToString:@"Season"];
        self.frkBackdropURL = JFBackdropURL(parent);
        self.frkTitle = _episodes ? [NSString stringWithFormat:@"%@  ·  %@", JFStr(parent[@"SeriesName"]), JFStr(parent[@"Name"])]
                                  : JFStr(parent[@"Name"]);
    }
    return self;
}

- (void)frkAppear:(BOOL)first { [super frkAppear:first]; [self jfLoad]; }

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
        if (!self->_children) {
            // Start on the first unplayed row.
            for (NSUInteger i = 0; i < arr.count; i++) if (!JFPlayed(arr[i])) { self.frkInitialIndex = i; break; }
        }
        self->_children = arr;
        if (!arr.count) { [self frkNotice:@"Nothing here."]; return; }
        [self frkReload];
    }];
}

- (NSArray *)frkItems {
    NSMutableArray *items = [NSMutableArray array];
    for (NSDictionary *it in _children) {
        NSString *t = JFStr(it[@"Name"]);
        if (_episodes && it[@"IndexNumber"]) t = [NSString stringWithFormat:@"%@.  %@", it[@"IndexNumber"], t];
        NSString *v = @"";
        double p = JFProgress(it);
        NSInteger unplayed = [it[@"UserData"][@"UnplayedItemCount"] integerValue];
        if (JFPlayed(it)) v = @"✓";
        else if (p > 0.01) v = [NSString stringWithFormat:@"%d%%", (int)(p * 100)];
        else if (unplayed > 0) v = [NSString stringWithFormat:@"%ld", (long)unplayed];
        FRKListItem *row = [FRKListItem key:JFStr(it[@"Id"]) title:t value:v action:nil];
        row.object = it;
        [items addObject:row];
    }
    return items;
}

- (void)frkFocusChanged:(FRKListItem *)item {
    [super frkFocusChanged:item];
    NSDictionary *it = item.object;
    if (!it) return;
    CGFloat lw = self.frkSideWidth;
    CGSize as = _episodes ? CGSizeMake(lw, lw * 9 / 16) : CGSizeMake(FRKP(220), FRKP(330));
    [self frkShowArtSoon:JFImageURL(it, _episodes ? FRKTileThumb : FRKTilePoster, as.width) size:as
                   title:JFStr(it[@"Name"])
                    meta:_episodes ? JFItemMeta(it) : JFItemSubtitle(it, FRKTilePoster)
                    body:JFStr(it[@"Overview"])];
}

- (void)frkSelect:(FRKListItem *)item {
    NSDictionary *it = item.object;
    FRKScreen *n = JFScreenForItem(it);
    if (n) [self frkPush:n]; else if (it) [self frkToast:@"Books and photos aren't supported on Apple TV."];
}

- (BOOL)frkPlayPause:(FRKListItem *)item {
    NSDictionary *it = item.object;
    if (JFIsPlayable(it)) {
        double pos = [it[@"UserData"][@"PlaybackPositionTicks"] doubleValue] / 1e7;
        [self frkPush:[[JFPlayer alloc] initWithItem:it startSeconds:pos audioIndex:nil subtitleIndex:nil]];
    }
    return YES;
}

@end
