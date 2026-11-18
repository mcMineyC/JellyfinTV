// Home: stacked shelves (Continue Watching, Next Up, Libraries, Latest...).

#import "JF.h"

#define JF_LIST_FIELDS @"PrimaryImageAspectRatio,Overview,ChildCount"

JFScreen *JFScreenForItem(NSDictionary *item) {
    NSString *type = JFItemType(item), *iid = JFStr(item[@"Id"]);
    NSString *name = JFStr(item[@"Name"]);
    if (!iid.length) return nil;
    NSString *uid = [JFAPI shared].userId ?: @"";
    if ([type isEqualToString:@"CollectionFolder"] || [type isEqualToString:@"UserView"]) {
        NSString *ct = [JFStr(item[@"CollectionType"]) lowercaseString];
        NSMutableDictionary *p = [@{@"userId": uid, @"ParentId": iid, @"Fields": JF_LIST_FIELDS} mutableCopy];
        if ([ct isEqualToString:@"music"] || [ct isEqualToString:@"livetv"] || [ct isEqualToString:@"books"]) return nil;
        if ([ct isEqualToString:@"movies"]) { p[@"IncludeItemTypes"] = @"Movie"; p[@"Recursive"] = @"true"; }
        else if ([ct isEqualToString:@"tvshows"]) { p[@"IncludeItemTypes"] = @"Series"; p[@"Recursive"] = @"true"; }
        else if ([ct isEqualToString:@"boxsets"]) { p[@"IncludeItemTypes"] = @"BoxSet"; p[@"Recursive"] = @"true"; }
        else if ([ct isEqualToString:@"musicvideos"]) { p[@"IncludeItemTypes"] = @"MusicVideo"; p[@"Recursive"] = @"true"; }
        JFGrid *g = [[JFGrid alloc] initWithTitle:name path:@"/Items" params:p];
        g.jfSortable = YES;
        return g;
    }
    if ([type isEqualToString:@"Series"] || [type isEqualToString:@"Season"]) return [[JFList alloc] initWithParent:item];
    if (JFIsPlayable(item)) return [[JFDetail alloc] initWithItem:item];
    if ([item[@"IsFolder"] boolValue] || [type isEqualToString:@"BoxSet"] || [type isEqualToString:@"Playlist"]) {
        NSDictionary *p = @{@"userId": uid, @"ParentId": iid, @"Fields": JF_LIST_FIELDS};
        return [[JFGrid alloc] initWithTitle:name path:@"/Items" params:p];
    }
    return nil;
}

@interface JFShelf : NSObject
@property (nonatomic, copy) NSString *key, *title;
@property (nonatomic, copy) NSArray *items;
@property (nonatomic) JFTileStyle style;
@property (nonatomic, strong) UIView *view, *strip;
@property (nonatomic, strong) NSMutableArray *tiles;
@property (nonatomic) NSInteger col;
@property (nonatomic) CGFloat y;
@end
@implementation JFShelf
@end

@implementation JFHome {
    UILabel *_logo, *_who;
    UIView *_scroller;
    NSMutableArray *_shelves;
    NSInteger _row;
    NSUInteger _loadGen;
    BOOL _loading;
}

- (void)jfBuild {
    CGSize s = self.jfRoot.bounds.size;
    _logo = JFLabel(JFLightFont(34), JFColorText, 1);
    _logo.text = @"Jellyfin";
    _logo.frame = CGRectMake(JFP(60), JFP(34), JFP(400), JFP(44));
    [self.jfRoot addSubview:_logo];
    _who = JFLabel(JFFont(18), JFColorDim, 1);
    _who.textAlignment = NSTextAlignmentRight;
    _who.frame = CGRectMake(s.width - JFP(660), JFP(44), JFP(600), JFP(26));
    [self.jfRoot addSubview:_who];
    UIView *clip = [[UIView alloc] initWithFrame:CGRectMake(0, JFP(96), s.width, s.height - JFP(96))];
    clip.clipsToBounds = YES;
    [self.jfRoot addSubview:clip];
    _scroller = [[UIView alloc] initWithFrame:clip.bounds];
    [clip addSubview:_scroller];
    _shelves = [NSMutableArray array];
}

- (void)jfAppear:(BOOL)first {
    JFAPI *api = [JFAPI shared];
    if (!api.signedIn) {
        [self jfClear];
        _who.text = @"";
        [self jfNotice:@"Welcome to Jellyfin\n\nPress Select to connect to your server."];
        return;
    }
    _who.text = [NSString stringWithFormat:@"%@  ·  %@", api.userName ?: @"", api.serverName ?: @""];
    [self jfReload];
}

- (void)jfClear {
    for (JFShelf *sh in _shelves) [sh.view removeFromSuperview];
    [_shelves removeAllObjects];
    _row = 0;
}

- (void)jfReload {
    if (_loading) return;
    _loading = YES;
    NSUInteger gen = ++_loadGen;
    JFAPI *api = [JFAPI shared];
    NSString *uid = api.userId;
    if (!_shelves.count) { [self jfNotice:nil]; [self jfBusy:YES]; }

    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    dispatch_group_t group = dispatch_group_create();
    __block NSError *firstError = nil;
    void (^fetch)(NSString *, NSString *, NSDictionary *) = ^(NSString *key, NSString *path, NSDictionary *params) {
        dispatch_group_enter(group);
        [api GET:path params:params done:^(id json, NSError *error) {
            if (error && !firstError) firstError = error;
            NSArray *items = [json isKindOfClass:[NSDictionary class]] ? json[@"Items"] : json;
            if ([items isKindOfClass:[NSArray class]]) out[key] = items;
            dispatch_group_leave(group);
        }];
    };
    NSString *img = @"Primary,Backdrop,Thumb";
    fetch(@"resume", @"/UserItems/Resume", @{@"userId": uid, @"Limit": @"16", @"MediaTypes": @"Video",
                                             @"Fields": JF_LIST_FIELDS, @"EnableImageTypes": img});
    fetch(@"nextup", @"/Shows/NextUp", @{@"userId": uid, @"Limit": @"16", @"Fields": JF_LIST_FIELDS,
                                         @"EnableImageTypes": img});
    dispatch_group_enter(group);
    [api GET:@"/UserViews" params:@{@"userId": uid} done:^(id json, NSError *error) {
        if (error && !firstError) firstError = error;
        NSArray *views = [json isKindOfClass:[NSDictionary class]] ? json[@"Items"] : nil;
        if ([views isKindOfClass:[NSArray class]]) {
            out[@"views"] = views;
            for (NSDictionary *v in views) {
                NSString *ct = [JFStr(v[@"CollectionType"]) lowercaseString];
                if (![ct isEqualToString:@"movies"] && ![ct isEqualToString:@"tvshows"] && ct.length) continue;
                fetch([@"latest:" stringByAppendingString:JFStr(v[@"Id"])], @"/Items/Latest",
                      @{@"userId": uid, @"ParentId": JFStr(v[@"Id"]), @"Limit": @"16", @"Fields": JF_LIST_FIELDS});
            }
        }
        dispatch_group_leave(group);
    }];

    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        self->_loading = NO;
        if (gen != self->_loadGen || ![[JFAPI shared] signedIn]) return;
        [self jfBusy:NO];
        if (!out[@"views"]) {
            if (!self->_shelves.count)
                [self jfNotice:[NSString stringWithFormat:@"Could not reach the server.\n%@\n\nPress Select to retry, or Play/Pause for settings.", JFErrorText(firstError)]];
            return;
        }
        [self jfShow:out];
    });
}

- (void)jfShow:(NSDictionary *)data {
    // Remember where focus was so a refresh doesn't move it.
    JFShelf *cur = _row < (NSInteger)_shelves.count ? _shelves[_row] : nil;
    NSString *curKey = cur.key;
    NSMutableDictionary *cols = [NSMutableDictionary dictionary];
    for (JFShelf *sh in _shelves) cols[sh.key] = @(sh.col);
    [self jfClear];
    [self jfNotice:nil];

    void (^add)(NSString *, NSString *, NSArray *, JFTileStyle) = ^(NSString *key, NSString *title, NSArray *items, JFTileStyle style) {
        if (!items.count) return;
        JFShelf *sh = [[JFShelf alloc] init];
        sh.key = key; sh.title = title; sh.items = items; sh.style = style;
        sh.col = MIN([cols[key] integerValue], (NSInteger)items.count - 1);
        [self->_shelves addObject:sh];
    };
    add(@"resume", @"Continue Watching", data[@"resume"], JFTileThumb);
    add(@"nextup", @"Next Up", data[@"nextup"], JFTileThumb);
    add(@"views", @"My Media", data[@"views"], JFTileThumb);
    for (NSDictionary *v in data[@"views"]) {
        NSString *key = [@"latest:" stringByAppendingString:JFStr(v[@"Id"])];
        add(key, [NSString stringWithFormat:@"Latest in %@", JFStr(v[@"Name"])], data[key], JFTilePoster);
    }
    add(@"actions", @"More", @[@{@"Name": @"Search", @"_action": @"search"},
                               @{@"Name": @"Settings", @"_action": @"settings"}], JFTileAction);

    CGFloat y = JFP(8), width = _scroller.bounds.size.width;
    for (JFShelf *sh in _shelves) {
        CGSize ts = [JFTile sizeForStyle:sh.style];
        CGFloat h = JFP(40) + ts.height + JFP(34);
        sh.y = y;
        sh.view = [[UIView alloc] initWithFrame:CGRectMake(0, y, width, h)];
        UILabel *t = JFLabel(JFFont(22), JFColorText, 1);
        t.text = sh.title;
        t.frame = CGRectMake(JFP(60), 0, width - JFP(120), JFP(28));
        [sh.view addSubview:t];
        sh.strip = [[UIView alloc] initWithFrame:CGRectMake(0, JFP(46), width, ts.height)];
        [sh.view addSubview:sh.strip];
        sh.tiles = [NSMutableArray array];
        CGFloat x = JFP(60);
        for (NSDictionary *item in sh.items) {
            JFTile *tile = [[JFTile alloc] initWithStyle:sh.style];
            tile.frame = CGRectMake(x, 0, ts.width, ts.height);
            tile.jfItem = item;
            [sh.strip addSubview:tile];
            [sh.tiles addObject:tile];
            x += ts.width + JFP(24);
        }
        [_scroller addSubview:sh.view];
        y += h;
    }
    _row = 0;
    for (NSUInteger i = 0; i < _shelves.count; i++) if ([[_shelves[i] key] isEqualToString:curKey]) _row = i;
    [self jfFocus:NO];
}

- (void)jfFocus:(BOOL)animated {
    if (!_shelves.count) return;
    JFShelf *cur = _shelves[_row];
    CGFloat width = _scroller.bounds.size.width;
    void (^move)(void) = ^{
        CGRect f = self->_scroller.frame;
        f.origin.y = -cur.y + JFP(8);
        self->_scroller.frame = f;
        JFTile *tile = cur.tiles[cur.col];
        CGRect sf = cur.strip.frame;
        CGFloat left = CGRectGetMinX(tile.frame) + sf.origin.x, right = CGRectGetMaxX(tile.frame) + sf.origin.x;
        if (right > width - JFP(60)) sf.origin.x -= right - (width - JFP(60));
        else if (left < JFP(60)) sf.origin.x += JFP(60) - left;
        cur.strip.frame = sf;
    };
    if (animated) [UIView animateWithDuration:0.2 delay:0 options:UIViewAnimationOptionBeginFromCurrentState animations:move completion:nil];
    else move();
    for (JFShelf *sh in _shelves)
        for (NSUInteger i = 0; i < sh.tiles.count; i++)
            [sh.tiles[i] setJfLit:(sh == cur && (NSInteger)i == sh.col) animated:animated];
}

// Leave the app: pop past beigelist's category wrapper straight to the main menu.
- (void)jfExit {
    BRControllerStack *stack = [self stack];
    NSArray *cs = [stack controllers];
    NSUInteger i = [cs indexOfObject:self];
    while (i != NSNotFound && i > 0) {
        id c = cs[--i];
        if (![NSStringFromClass([c class]) hasPrefix:@"BL"] && ![c isKindOfClass:[JFScreen class]]) {
            [stack popToController:c];
            return;
        }
    }
    [self jfPop];
}

- (BOOL)jfKey:(JFKey)key repeat:(BOOL)isRepeat {
    JFAPI *api = [JFAPI shared];
    if (key == JFKeyMenu) { [self jfExit]; return YES; }
    if (!api.signedIn) {
        if (key == JFKeySelect) { [self jfPush:JFLoginScreen(nil)]; return YES; }
        return NO;
    }
    if (key == JFKeyPlayPause) { [self jfPush:JFSettingsScreen()]; return YES; }
    if (!_shelves.count) {
        if (key == JFKeySelect) { [self jfReload]; return YES; }
        return NO;
    }
    JFShelf *cur = _shelves[_row];
    switch (key) {
        case JFKeyUp: if (_row > 0) { _row--; [self jfFocus:YES]; } return YES;
        case JFKeyDown: if (_row + 1 < (NSInteger)_shelves.count) { _row++; [self jfFocus:YES]; } return YES;
        case JFKeyLeft: if (cur.col > 0) { cur.col--; [self jfFocus:YES]; } return YES;
        case JFKeyRight: if (cur.col + 1 < (NSInteger)cur.items.count) { cur.col++; [self jfFocus:YES]; } return YES;
        case JFKeySelect: {
            NSDictionary *item = cur.items[cur.col];
            NSString *action = item[@"_action"];
            if ([action isEqualToString:@"settings"]) { [self jfPush:JFSettingsScreen()]; return YES; }
            if ([action isEqualToString:@"search"]) {
                __weak JFHome *me = self;
                [self jfPush:[[JFKeyboard alloc] initWithTitle:@"Search" text:@"" secure:NO done:^(NSString *text) {
                    if (!text.length) return;
                    NSDictionary *p = @{@"userId": [JFAPI shared].userId, @"searchTerm": text, @"Recursive": @"true",
                                        @"IncludeItemTypes": @"Movie,Series,Episode,BoxSet", @"Fields": JF_LIST_FIELDS};
                    JFGrid *g = [[JFGrid alloc] initWithTitle:[NSString stringWithFormat:@"Results for “%@”", text] path:@"/Items" params:p];
                    dispatch_async(dispatch_get_main_queue(), ^{ [me jfPush:g]; });
                }]];
                return YES;
            }
            JFScreen *next = JFScreenForItem(item);
            if (next) [self jfPush:next];
            else [self jfToast:@"This library type isn't supported on Apple TV."];
            return YES;
        }
        default: return NO;
    }
}

@end
