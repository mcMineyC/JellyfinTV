// FRKMenu: option list built from blocks, used for settings and pickers.

#import "FRKit.h"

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
