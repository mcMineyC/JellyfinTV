// JFGrid: the toolkit's paged grid (framework/UI/FRKGrid.m) fed from a Jellyfin /Items query,
// with the sort and filter menu.

#import "JF.h"

@implementation JFGrid {
    NSString *_path;
    NSMutableDictionary *_params;
    NSString *_sortBy, *_sortOrder;
    BOOL _unplayedOnly;
}

- (instancetype)initWithTitle:(NSString *)title path:(NSString *)path params:(NSDictionary *)params {
    if ((self = [super initWithTitle:title loader:nil])) {
        _path = [path copy];
        _params = [params mutableCopy];
        _sortBy = @"SortName"; _sortOrder = @"Ascending";
        __weak JFGrid *me = self;
        self.frkLoader = ^(NSInteger start, NSInteger limit, FRKGridPageDone done) {
            [me jfLoadFrom:start limit:limit done:done];
        };
        self.frkMakeTile = ^FRKTile *(FRKTileStyle style) { return [[JFTile alloc] initWithStyle:style]; };
        self.frkConfigureTile = ^(FRKTile *tile, id item) { ((JFTile *)tile).jfItem = item; };
        self.frkErrorText = ^NSString *(NSError *error) { return JFErrorText(error); };
        self.frkOnSelect = ^(FRKGrid *grid, id item, NSInteger index) {
            JFScreen *next = JFScreenForItem(item);
            if (next) [grid frkPush:next];
            else [grid frkToast:@"Books and photos aren't supported on Apple TV."];
        };
    }
    return self;
}

- (void)jfSortBy:(NSString *)sortBy order:(NSString *)order { _sortBy = [sortBy copy]; _sortOrder = [order copy]; }

- (JFTileStyle)jfTileStyle { return self.frkTileStyle; }
- (void)setJfTileStyle:(JFTileStyle)style { self.frkTileStyle = style; }

- (void)setJfSortable:(BOOL)sortable {
    _jfSortable = sortable;
    // Play/Pause opens the sort & filter menu on sortable grids.
    self.frkOnOptions = sortable ? ^(FRKGrid *grid) { [(JFGrid *)grid jfOptions]; } : nil;
}

- (void)jfLoadFrom:(NSInteger)start limit:(NSInteger)limit done:(FRKGridPageDone)done {
    NSMutableDictionary *p = [_params mutableCopy];
    p[@"StartIndex"] = @(start); p[@"Limit"] = @(limit);
    p[@"EnableTotalRecordCount"] = @"true";
    if (!p[@"searchTerm"]) { p[@"SortBy"] = _sortBy; p[@"SortOrder"] = _sortOrder; }
    if (_unplayedOnly) p[@"Filters"] = @"IsUnplayed";
    [[JFAPI shared] GET:_path params:p done:^(id json, NSError *error) {
        NSDictionary *d = [json isKindOfClass:[NSDictionary class]] ? json : nil;
        NSArray *arr = d[@"Items"];
        done([arr isKindOfClass:[NSArray class]] ? arr : nil, [d[@"TotalRecordCount"] integerValue], error);
    }];
}

- (void)jfOptions {
    __weak JFGrid *me = self;
    FRKMenu *m = [[FRKMenu alloc] initWithTitle:@"Sort & Filter"];
    m.frkItemsBlock = ^NSArray *{
        JFGrid *g = me;
        if (!g) return @[];
        NSMutableArray *items = [NSMutableArray array];
        NSArray *sorts = g->_jfMusic
            ? @[@[@"Name", @"SortName", @"Ascending"], @[@"Artist", @"AlbumArtist,SortName", @"Ascending"],
                @[@"Year", @"ProductionYear,SortName", @"Descending"], @[@"Date Added", @"DateCreated", @"Descending"],
                @[@"Random", @"Random", @"Ascending"]]
            : @[@[@"Name", @"SortName", @"Ascending"], @[@"Date Added", @"DateCreated", @"Descending"],
                @[@"Release Date", @"PremiereDate", @"Descending"], @[@"Rating", @"CommunityRating", @"Descending"],
                @[@"Random", @"Random", @"Ascending"]];
        for (NSArray *s in sorts) {
            [items addObject:[FRKMenuItem title:[@"Sort by " stringByAppendingString:s[0]]
                                          value:[g->_sortBy isEqualToString:s[1]] ? @"✓" : @""
                                         action:^{ JFGrid *g2 = me; if (!g2) return; g2->_sortBy = s[1]; g2->_sortOrder = s[2]; [g2 frkReload]; [g2 jfPopTop]; }]];
        }
        if (!g->_jfMusic)
            [items addObject:[FRKMenuItem title:@"Unwatched only" value:g->_unplayedOnly ? @"On" : @"Off"
                                         action:^{ JFGrid *g2 = me; if (!g2) return; g2->_unplayedOnly = !g2->_unplayedOnly; [g2 frkReload]; [g2 jfPopTop]; }]];
        return items;
    };
    [self frkPush:m];
}

- (void)jfPopTop { [[self stack] popToController:self]; }

@end
