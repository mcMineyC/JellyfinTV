// Poster grid with paged loading and recycled tiles (libraries can be thousands of items).

#import "JF.h"

#define JF_PAGE 60

@implementation JFGrid {
    NSString *_title, *_path;
    NSMutableDictionary *_params;
    UILabel *_header, *_count;
    UIView *_clip, *_scroller;
    NSMutableDictionary *_items;        // index -> item
    NSMutableSet *_pagesLoading, *_pagesLoaded;
    NSMutableDictionary *_tiles;        // index -> visible JFTile
    NSMutableArray *_pool;
    NSInteger _total, _focus, _cols, _topRow;
    NSUInteger _gen;
    CGSize _tileSize;
    CGFloat _gapX, _rowH, _left;
    NSString *_sortBy, *_sortOrder;
    BOOL _unplayedOnly;
}

- (instancetype)initWithTitle:(NSString *)title path:(NSString *)path params:(NSDictionary *)params {
    if ((self = [super init])) {
        _title = [title copy]; _path = [path copy];
        _params = [params mutableCopy];
        _sortBy = @"SortName"; _sortOrder = @"Ascending";
    }
    return self;
}

- (void)jfSortBy:(NSString *)sortBy order:(NSString *)order { _sortBy = [sortBy copy]; _sortOrder = [order copy]; }

- (void)jfBuild {
    CGSize s = self.jfRoot.bounds.size;
    _header = JFLabel(JFLightFont(34), JFColorText, 1);
    _header.text = _title;
    _header.frame = CGRectMake(JFP(60), JFP(34), s.width - JFP(420), JFP(44));
    [self.jfRoot addSubview:_header];
    _count = JFLabel(JFFont(18), JFColorDim, 1);
    _count.textAlignment = NSTextAlignmentRight;
    _count.frame = CGRectMake(s.width - JFP(360), JFP(44), JFP(300), JFP(26));
    [self.jfRoot addSubview:_count];

    _tileSize = [JFTile sizeForStyle:_jfTileStyle];
    _cols = 6;
    _left = JFP(60);
    _gapX = floor((s.width - 2 * _left - _cols * _tileSize.width) / (_cols - 1));
    _rowH = _tileSize.height + JFP(30);
    _clip = [[UIView alloc] initWithFrame:CGRectMake(0, JFP(96), s.width, s.height - JFP(96))];
    _clip.clipsToBounds = YES;
    [self.jfRoot addSubview:_clip];
    _scroller = [[UIView alloc] initWithFrame:_clip.bounds];
    [_clip addSubview:_scroller];
    _tiles = [NSMutableDictionary dictionary];
    _pool = [NSMutableArray array];
    [self jfReset];
}

- (void)jfReset {
    _gen++;
    _items = [NSMutableDictionary dictionary];
    _pagesLoading = [NSMutableSet set];
    _pagesLoaded = [NSMutableSet set];
    for (JFTile *t in _tiles.allValues) { t.hidden = YES; t.jfItem = nil; [t setJfLit:NO animated:NO]; [_pool addObject:t]; }
    [_tiles removeAllObjects];
    _total = 0; _focus = 0; _topRow = 0;
    _count.text = @"";
    [self jfNotice:nil];
    [self jfBusy:YES];
    [self jfLoadPage:0];
}

- (void)jfAppear:(BOOL)first {
    // Refresh watched/progress state of what's on screen after coming back.
    if (!first && _total > 0) {
        NSInteger page = _focus / JF_PAGE;
        [_pagesLoaded removeObject:@(page)];
        [self jfLoadPage:page];
    }
}

- (void)jfLoadPage:(NSInteger)page {
    if (page < 0 || [_pagesLoading containsObject:@(page)] || [_pagesLoaded containsObject:@(page)]) return;
    if (_total > 0 && page * JF_PAGE >= _total) return;
    [_pagesLoading addObject:@(page)];
    NSMutableDictionary *p = [_params mutableCopy];
    p[@"StartIndex"] = @(page * JF_PAGE); p[@"Limit"] = @(JF_PAGE);
    p[@"EnableTotalRecordCount"] = @"true";
    if (!p[@"searchTerm"]) { p[@"SortBy"] = _sortBy; p[@"SortOrder"] = _sortOrder; }
    if (_unplayedOnly) p[@"Filters"] = @"IsUnplayed";
    NSUInteger gen = _gen;
    [[JFAPI shared] GET:_path params:p done:^(id json, NSError *error) {
        if (gen != self->_gen) return;
        [self->_pagesLoading removeObject:@(page)];
        [self jfBusy:NO];
        NSArray *arr = [json isKindOfClass:[NSDictionary class]] ? json[@"Items"] : nil;
        if (![arr isKindOfClass:[NSArray class]]) {
            if (!self->_total) [self jfNotice:[NSString stringWithFormat:@"Could not load.\n%@", JFErrorText(error)]];
            return;
        }
        [self->_pagesLoaded addObject:@(page)];
        self->_total = MAX([json[@"TotalRecordCount"] integerValue], (NSInteger)(page * JF_PAGE + arr.count));
        for (NSUInteger i = 0; i < arr.count; i++) {
            NSInteger idx = page * JF_PAGE + i;
            self->_items[@(idx)] = arr[i];
            JFTile *t = self->_tiles[@(idx)];
            if (t) t.jfItem = arr[i];
        }
        self->_count.text = [NSString stringWithFormat:@"%ld item%@", (long)self->_total, self->_total == 1 ? @"" : @"s"];
        if (!self->_total) [self jfNotice:@"Nothing here."];
        if (self->_focus >= self->_total) self->_focus = MAX(0, self->_total - 1);
        [self jfUpdate:NO];
    }];
}

- (CGRect)jfFrameFor:(NSInteger)idx {
    NSInteger r = idx / _cols, c = idx % _cols;
    return CGRectMake(_left + c * (_tileSize.width + _gapX), JFP(14) + r * _rowH, _tileSize.width, _tileSize.height);
}

- (void)jfUpdate:(BOOL)animated {
    if (_total <= 0) return;
    NSInteger row = _focus / _cols, rows = (_total + _cols - 1) / _cols;
    NSInteger visibleRows = MAX(1, (NSInteger)(_clip.bounds.size.height / _rowH));
    NSInteger oldTop = _topRow;
    if (row < _topRow) _topRow = row;
    if (row >= _topRow + visibleRows) _topRow = row - visibleRows + 1;

    // Materialise tiles for both the old and new viewport so the scroll animates cleanly.
    NSInteger firstRow = MAX(0, MIN(oldTop, _topRow) - 1);
    NSInteger lastRow = MIN(rows - 1, MAX(oldTop, _topRow) + visibleRows + 1);
    NSInteger first = firstRow * _cols, last = MIN(_total - 1, lastRow * _cols + _cols - 1);
    for (NSNumber *k in _tiles.allKeys) {
        NSInteger i = k.integerValue;
        if (i < first || i > last) {
            JFTile *t = _tiles[k];
            [t setJfLit:NO animated:NO];
            t.hidden = YES;          // pooled tiles stay in the scroller; re-adding views costs more
            t.jfItem = nil;
            [_pool addObject:t];
            [_tiles removeObjectForKey:k];
        }
    }
    for (NSInteger i = first; i <= last; i++) {
        JFTile *t = _tiles[@(i)];
        if (!t) {
            t = _pool.lastObject;
            if (t) [_pool removeLastObject]; else t = [[JFTile alloc] initWithStyle:self->_jfTileStyle];
            t.frame = [self jfFrameFor:i];
            t.jfItem = _items[@(i)];
            if (t.superview != _scroller) [_scroller addSubview:t];
            t.hidden = NO;
            _tiles[@(i)] = t;
        }
        [t setJfLit:(i == _focus) animated:animated];
    }
    [self jfLoadPage:first / JF_PAGE];
    [self jfLoadPage:last / JF_PAGE];
    [self jfLoadPage:(MIN(_total - 1, _focus + 3 * _cols)) / JF_PAGE];

    CGRect f = _scroller.frame;
    f.origin.y = -_topRow * _rowH;
    f.size.height = rows * _rowH + JFP(40);
    if (animated && oldTop != _topRow)
        [UIView animateWithDuration:0.2 delay:0 options:UIViewAnimationOptionBeginFromCurrentState
                         animations:^{ self->_scroller.frame = f; } completion:nil];
    else _scroller.frame = f;
}

- (void)jfOptions {
    __weak JFGrid *me = self;
    JFMenu *m = [[JFMenu alloc] initWithTitle:@"Sort & Filter"];
    m.jfItemsBlock = ^NSArray *{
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
            [items addObject:[JFMenuItem title:[@"Sort by " stringByAppendingString:s[0]]
                                         value:[g->_sortBy isEqualToString:s[1]] ? @"✓" : @""
                                        action:^{ JFGrid *g2 = me; if (!g2) return; g2->_sortBy = s[1]; g2->_sortOrder = s[2]; [g2 jfReset]; [g2 jfPopTop]; }]];
        }
        if (!g->_jfMusic)
            [items addObject:[JFMenuItem title:@"Unwatched only" value:g->_unplayedOnly ? @"On" : @"Off"
                                        action:^{ JFGrid *g2 = me; if (!g2) return; g2->_unplayedOnly = !g2->_unplayedOnly; [g2 jfReset]; [g2 jfPopTop]; }]];
        return items;
    };
    [self jfPush:m];
}

- (void)jfPopTop { [[self stack] popToController:self]; }

- (BOOL)jfKey:(JFKey)key repeat:(BOOL)isRepeat {
    if (key == JFKeyPlayPause && _jfSortable) { [self jfOptions]; return YES; }
    if (_total <= 0) return NO;
    NSInteger f = _focus;
    switch (key) {
        case JFKeyLeft: if (f % _cols > 0) f--; break;
        case JFKeyRight: if (f % _cols < _cols - 1 && f + 1 < _total) f++; break;
        case JFKeyUp: if (f - _cols >= 0) f -= _cols; break;
        case JFKeyDown:
            if (f + _cols < _total) f += _cols;
            else if (f / _cols < (_total - 1) / _cols) f = _total - 1;
            break;
        case JFKeySelect: {
            NSDictionary *item = _items[@(_focus)];
            JFScreen *next = item ? JFScreenForItem(item) : nil;
            if (next) [self jfPush:next];
            else if (item) [self jfToast:@"Books and photos aren't supported on Apple TV."];
            return YES;
        }
        default: return NO;
    }
    if (f != _focus) { _focus = f; [self jfUpdate:YES]; }
    return YES;
}

@end
