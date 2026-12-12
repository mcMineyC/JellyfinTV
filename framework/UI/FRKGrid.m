// Poster grid with paged loading and recycled tiles (data sets can be thousands of items).
// Data comes from a loader block; items are opaque objects handed to configure/select blocks.

#import "FRKit.h"

@implementation FRKGrid {
    NSString *_title;
    UILabel *_header, *_count;
    UIView *_clip, *_scroller;
    NSMutableDictionary *_items;        // index -> item
    NSMutableSet *_pagesLoading, *_pagesLoaded;
    NSMutableDictionary *_tiles;        // index -> visible FRKTile
    NSMutableArray *_pool;
    NSInteger _total, _focus, _cols, _topRow;
    NSUInteger _gen;
    CGSize _tileSize;
    CGFloat _gapX, _rowH, _left;
}

- (instancetype)initWithTitle:(NSString *)title loader:(FRKGridLoader)loader {
    if ((self = [super init])) {
        _title = [title copy];
        _frkLoader = [loader copy];
        _frkColumns = 6;
        _frkPageSize = 60;
    }
    return self;
}

- (NSInteger)frkFocusIndex { return _focus; }
- (id)frkItemAtIndex:(NSInteger)index { return _items[@(index)]; }

- (void)frkBuild {
    [super frkBuild];       // runs the frkOnBuild block, if any
    CGSize s = self.frkRoot.bounds.size;
    _header = FRKLabel(FRKLightFont(34), FRKColorText, 1);
    _header.text = _title;
    _header.frame = CGRectMake(FRKP(60), FRKP(34), s.width - FRKP(420), FRKP(44));
    [self.frkRoot addSubview:_header];
    _count = FRKLabel(FRKFont(18), FRKColorDim, 1);
    _count.textAlignment = NSTextAlignmentRight;
    _count.frame = CGRectMake(s.width - FRKP(360), FRKP(44), FRKP(300), FRKP(26));
    [self.frkRoot addSubview:_count];

    _tileSize = [FRKTile sizeForStyle:_frkTileStyle];
    _cols = MAX(1, _frkColumns);
    _left = FRKP(60);
    _gapX = _cols > 1 ? floor((s.width - 2 * _left - _cols * _tileSize.width) / (_cols - 1)) : 0;
    _rowH = _tileSize.height + FRKP(30);
    _clip = [[UIView alloc] initWithFrame:CGRectMake(0, FRKP(96), s.width, s.height - FRKP(96))];
    _clip.clipsToBounds = YES;
    [self.frkRoot addSubview:_clip];
    _scroller = [[UIView alloc] initWithFrame:_clip.bounds];
    [_clip addSubview:_scroller];
    _tiles = [NSMutableDictionary dictionary];
    _pool = [NSMutableArray array];
    [self frkReload];
}

- (void)frkConfigure:(FRKTile *)tile item:(id)item {
    if (_frkConfigureTile) _frkConfigureTile(tile, item);
}

- (void)frkReload {
    if (!_tiles) return;                // not built yet: frkBuild loads
    _gen++;
    _items = [NSMutableDictionary dictionary];
    _pagesLoading = [NSMutableSet set];
    _pagesLoaded = [NSMutableSet set];
    for (FRKTile *t in _tiles.allValues) { t.hidden = YES; [self frkConfigure:t item:nil]; [t setFrkLit:NO animated:NO]; [_pool addObject:t]; }
    [_tiles removeAllObjects];
    _total = 0; _focus = 0; _topRow = 0;
    _count.text = @"";
    [self frkNotice:nil];
    [self frkBusy:YES];
    [self frkLoadPage:0];
}

- (void)frkAppear:(BOOL)first {
    [super frkAppear:first];
    // Refresh the state of what's on screen after coming back.
    if (!first && _total > 0) {
        NSInteger page = _focus / _frkPageSize;
        [_pagesLoaded removeObject:@(page)];
        [self frkLoadPage:page];
    }
}

- (void)frkLoadPage:(NSInteger)page {
    if (!_frkLoader || page < 0 || [_pagesLoading containsObject:@(page)] || [_pagesLoaded containsObject:@(page)]) return;
    if (_total > 0 && page * _frkPageSize >= _total) return;
    [_pagesLoading addObject:@(page)];
    NSUInteger gen = _gen;
    NSInteger pageSize = _frkPageSize;
    _frkLoader(page * pageSize, pageSize, ^(NSArray *arr, NSInteger total, NSError *error) {
        if (gen != self->_gen) return;
        [self->_pagesLoading removeObject:@(page)];
        [self frkBusy:NO];
        if (![arr isKindOfClass:[NSArray class]]) {
            if (!self->_total) {
                NSString *why = self->_frkErrorText ? self->_frkErrorText(error) : (error.localizedDescription ?: @"");
                [self frkNotice:[NSString stringWithFormat:@"Could not load.\n%@", why]];
            }
            return;
        }
        [self->_pagesLoaded addObject:@(page)];
        self->_total = MAX(total, (NSInteger)(page * pageSize + arr.count));
        for (NSUInteger i = 0; i < arr.count; i++) {
            NSInteger idx = page * pageSize + i;
            self->_items[@(idx)] = arr[i];
            FRKTile *t = self->_tiles[@(idx)];
            if (t) [self frkConfigure:t item:arr[i]];
        }
        self->_count.text = self->_frkCountText ? self->_frkCountText(self->_total)
            : [NSString stringWithFormat:@"%ld item%@", (long)self->_total, self->_total == 1 ? @"" : @"s"];
        if (!self->_total) [self frkNotice:@"Nothing here."];
        if (self->_focus >= self->_total) self->_focus = MAX(0, self->_total - 1);
        [self frkUpdate:NO];
    });
}

- (CGRect)frkFrameFor:(NSInteger)idx {
    NSInteger r = idx / _cols, c = idx % _cols;
    return CGRectMake(_left + c * (_tileSize.width + _gapX), FRKP(14) + r * _rowH, _tileSize.width, _tileSize.height);
}

- (void)frkUpdate:(BOOL)animated {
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
            FRKTile *t = _tiles[k];
            [t setFrkLit:NO animated:NO];
            t.hidden = YES;          // pooled tiles stay in the scroller; re-adding views costs more
            [self frkConfigure:t item:nil];
            [_pool addObject:t];
            [_tiles removeObjectForKey:k];
        }
    }
    for (NSInteger i = first; i <= last; i++) {
        FRKTile *t = _tiles[@(i)];
        if (!t) {
            t = _pool.lastObject;
            if (t) [_pool removeLastObject];
            else t = _frkMakeTile ? _frkMakeTile(_frkTileStyle) : [[FRKTile alloc] initWithStyle:_frkTileStyle];
            t.frame = [self frkFrameFor:i];
            [self frkConfigure:t item:_items[@(i)]];
            if (t.superview != _scroller) [_scroller addSubview:t];
            t.hidden = NO;
            _tiles[@(i)] = t;
        }
        [t setFrkLit:(i == _focus) animated:animated];
    }
    [self frkLoadPage:first / _frkPageSize];
    [self frkLoadPage:last / _frkPageSize];
    [self frkLoadPage:(MIN(_total - 1, _focus + 3 * _cols)) / _frkPageSize];

    CGRect f = _scroller.frame;
    f.origin.y = -_topRow * _rowH;
    f.size.height = rows * _rowH + FRKP(40);
    if (animated && oldTop != _topRow)
        [UIView animateWithDuration:0.2 delay:0 options:UIViewAnimationOptionBeginFromCurrentState
                         animations:^{ self->_scroller.frame = f; } completion:nil];
    else _scroller.frame = f;
}

- (BOOL)frkKey:(FRKKey)key repeat:(BOOL)isRepeat {
    if (key == FRKKeyPlayPause && _frkOnOptions) { _frkOnOptions(self); return YES; }
    if (_total <= 0) return [super frkKey:key repeat:isRepeat];
    NSInteger f = _focus;
    switch (key) {
        case FRKKeyLeft: if (f % _cols > 0) f--; break;
        case FRKKeyRight: if (f % _cols < _cols - 1 && f + 1 < _total) f++; break;
        case FRKKeyUp: if (f - _cols >= 0) f -= _cols; break;
        case FRKKeyDown:
            if (f + _cols < _total) f += _cols;
            else if (f / _cols < (_total - 1) / _cols) f = _total - 1;
            break;
        case FRKKeySelect: {
            id item = _items[@(_focus)];
            if (item && _frkOnSelect) _frkOnSelect(self, item, _focus);
            return YES;
        }
        default: return [super frkKey:key repeat:isRepeat];
    }
    if (f != _focus) { _focus = f; [self frkUpdate:YES]; }
    return YES;
}

@end
