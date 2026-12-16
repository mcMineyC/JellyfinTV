// FRKShelves: stacked horizontal shelves of tiles. Extracted from JellyfinTV's Home screen.

#import "FRKit.h"

@implementation FRKShelfSection
+ (instancetype)sectionWithKey:(NSString *)key title:(NSString *)title items:(NSArray *)items style:(FRKTileStyle)style {
    FRKShelfSection *s = [[FRKShelfSection alloc] init];
    s.key = key; s.title = title; s.items = items; s.style = style;
    return s;
}
@end

@interface FRKShelfRow : NSObject
@property (nonatomic, strong) FRKShelfSection *section;
@property (nonatomic, strong) UIView *view, *strip;
@property (nonatomic, strong) NSMutableArray *tiles;
@property (nonatomic) NSInteger col;
@property (nonatomic) CGFloat y;
@end
@implementation FRKShelfRow
@end

@implementation FRKShelves {
    UIView *_scroller;
    NSMutableArray *_rows;
    NSInteger _row;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.clipsToBounds = YES;
        _frkInset = FRKP(60);
        _frkFocused = YES;
        _scroller = [[UIView alloc] initWithFrame:self.bounds];
        [self addSubview:_scroller];
        _rows = [NSMutableArray array];
    }
    return self;
}

// The shelves take whatever room the owner gives them; resizing keeps the focused row in place.
- (void)setFrame:(CGRect)frame {
    [super setFrame:frame];
    if (!_rows) return;
    CGRect f = _scroller.frame;
    f.size = self.bounds.size;
    _scroller.frame = f;
    [self frkRefocus:NO];
}

- (NSArray *)frkSections { return [_rows valueForKey:@"section"]; }
- (FRKShelfSection *)frkFocusedSection { return _row < (NSInteger)_rows.count ? ((FRKShelfRow *)_rows[_row]).section : nil; }
- (NSInteger)frkFocusedIndex { return _row < (NSInteger)_rows.count ? ((FRKShelfRow *)_rows[_row]).col : 0; }
- (id)frkFocusedItem {
    FRKShelfSection *s = self.frkFocusedSection;
    NSInteger i = self.frkFocusedIndex;
    return s && i >= 0 && i < (NSInteger)s.items.count ? s.items[i] : nil;
}

- (void)setFrkFocused:(BOOL)focused {
    _frkFocused = focused;
    [self frkRefocus:NO];
}

- (void)frkSetSections:(NSArray *)sections {
    // Remember where focus was so a refresh doesn't move it.
    FRKShelfRow *cur = _row < (NSInteger)_rows.count ? _rows[_row] : nil;
    NSString *curKey = cur.section.key;
    NSMutableDictionary *cols = [NSMutableDictionary dictionary];
    for (FRKShelfRow *r in _rows) if (r.section.key) cols[r.section.key] = @(r.col);
    for (FRKShelfRow *r in _rows) [r.view removeFromSuperview];
    [_rows removeAllObjects];

    CGFloat y = FRKP(8), width = _scroller.bounds.size.width;
    for (FRKShelfSection *sec in sections) {
        if (!sec.items.count) continue;
        FRKShelfRow *row = [[FRKShelfRow alloc] init];
        row.section = sec;
        row.col = MIN(sec.key ? [cols[sec.key] integerValue] : 0, (NSInteger)sec.items.count - 1);
        CGSize ts = [FRKTile sizeForStyle:sec.style];
        CGFloat h = FRKP(40) + ts.height + FRKP(34);
        row.y = y;
        row.view = [[UIView alloc] initWithFrame:CGRectMake(0, y, width, h)];
        UILabel *t = FRKLabel(FRKFont(22), FRKColorText, 1);
        t.text = sec.title;
        t.frame = CGRectMake(_frkInset, 0, width - 2 * _frkInset, FRKP(28));
        [row.view addSubview:t];
        row.strip = [[UIView alloc] initWithFrame:CGRectMake(0, FRKP(46), width, ts.height)];
        [row.view addSubview:row.strip];
        row.tiles = [NSMutableArray array];
        CGFloat x = _frkInset;
        for (id item in sec.items) {
            FRKTile *tile = _frkMakeTile ? _frkMakeTile(sec.style) : [[FRKTile alloc] initWithStyle:sec.style];
            tile.frame = CGRectMake(x, 0, ts.width, ts.height);
            if (_frkConfigureTile) _frkConfigureTile(tile, item, sec);
            [row.strip addSubview:tile];
            [row.tiles addObject:tile];
            x += ts.width + FRKP(24);
        }
        [_scroller addSubview:row.view];
        [_rows addObject:row];
        y += h;
    }
    _row = 0;
    for (NSUInteger i = 0; i < _rows.count; i++) if ([((FRKShelfRow *)_rows[i]).section.key isEqualToString:curKey]) _row = i;
    [self frkRefocus:NO];
}

- (void)frkRefocus:(BOOL)animated {
    if (!_rows.count) return;
    _row = MAX(0, MIN(_row, (NSInteger)_rows.count - 1));
    FRKShelfRow *cur = _rows[_row];
    CGFloat width = _scroller.bounds.size.width;
    void (^move)(void) = ^{
        // The focused shelf rises to the top; its strip slides sideways to keep the tile on screen.
        CGRect f = self->_scroller.frame;
        f.origin.y = -cur.y + FRKP(8);
        self->_scroller.frame = f;
        FRKTile *tile = cur.tiles[cur.col];
        CGRect sf = cur.strip.frame;
        CGFloat left = CGRectGetMinX(tile.frame) + sf.origin.x, right = CGRectGetMaxX(tile.frame) + sf.origin.x;
        if (right > width - self->_frkInset) sf.origin.x -= right - (width - self->_frkInset);
        else if (left < self->_frkInset) sf.origin.x += self->_frkInset - left;
        cur.strip.frame = sf;
    };
    if (animated) [UIView animateWithDuration:0.2 delay:0 options:UIViewAnimationOptionBeginFromCurrentState animations:move completion:nil];
    else move();
    for (FRKShelfRow *r in _rows)
        for (NSUInteger i = 0; i < r.tiles.count; i++)
            [r.tiles[i] setFrkLit:(_frkFocused && r == cur && (NSInteger)i == r.col) animated:animated];
}

- (BOOL)frkKey:(FRKKey)key repeat:(BOOL)isRepeat {
    if (!_rows.count) return NO;
    FRKShelfRow *cur = _rows[_row];
    switch (key) {
        case FRKKeyUp:
            if (_row > 0) { _row--; [self frkRefocus:YES]; }
            else if (_frkOnEdge) _frkOnEdge(self, key, isRepeat);
            return YES;
        case FRKKeyDown:
            if (_row + 1 < (NSInteger)_rows.count) { _row++; [self frkRefocus:YES]; }
            else if (_frkOnEdge) _frkOnEdge(self, key, isRepeat);
            return YES;
        case FRKKeyLeft:
            if (cur.col > 0) { cur.col--; [self frkRefocus:YES]; }
            else if (_frkOnEdge) _frkOnEdge(self, key, isRepeat);
            return YES;
        case FRKKeyRight:
            if (cur.col + 1 < (NSInteger)cur.section.items.count) { cur.col++; [self frkRefocus:YES]; }
            else if (_frkOnEdge) _frkOnEdge(self, key, isRepeat);
            return YES;
        case FRKKeySelect:
            if (_frkOnSelect) _frkOnSelect(self, cur.section, cur.section.items[cur.col], cur.col);
            return YES;
        case FRKKeyPlayPause:
            if (_frkOnOptions) { _frkOnOptions(self); return YES; }
            return NO;
        default:
            return NO;
    }
}

@end
