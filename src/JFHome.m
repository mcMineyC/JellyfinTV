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
        if ([ct isEqualToString:@"music"]) return JFMusicLibraryScreen(item);
        if ([ct isEqualToString:@"livetv"] || [ct isEqualToString:@"books"]) return nil;
        if ([ct isEqualToString:@"movies"]) { p[@"IncludeItemTypes"] = @"Movie"; p[@"Recursive"] = @"true"; }
        else if ([ct isEqualToString:@"tvshows"]) { p[@"IncludeItemTypes"] = @"Series"; p[@"Recursive"] = @"true"; }
        else if ([ct isEqualToString:@"boxsets"]) { p[@"IncludeItemTypes"] = @"BoxSet"; p[@"Recursive"] = @"true"; }
        else if ([ct isEqualToString:@"musicvideos"]) { p[@"IncludeItemTypes"] = @"MusicVideo"; p[@"Recursive"] = @"true"; }
        JFGrid *g = [[JFGrid alloc] initWithTitle:name path:@"/Items" params:p];
        g.jfSortable = YES;
        return g;
    }
    if ([type isEqualToString:@"Series"] || [type isEqualToString:@"Season"]) return [[JFList alloc] initWithParent:item];
    // Music. Albums are folders too, so this comes before the generic folder case.
    // Servers often leave a playlist's MediaType unset, so every playlist starts as a
    // track list; JFTracks swaps itself for a plain grid when it holds no songs.
    if ([type isEqualToString:@"MusicAlbum"] || [type isEqualToString:@"Playlist"])
        return [[JFTracks alloc] initWithParent:item];
    if ([type isEqualToString:@"Audio"]) return [[JFNowPlaying alloc] initWithItems:@[item] index:0 shuffle:NO];
    if ([type isEqualToString:@"MusicArtist"] || [type isEqualToString:@"MusicGenre"]) {
        BOOL artist = [type isEqualToString:@"MusicArtist"];
        NSDictionary *p = @{@"userId": uid, artist ? @"AlbumArtistIds" : @"GenreIds": iid, @"IncludeItemTypes": @"MusicAlbum",
                            @"Recursive": @"true", @"Fields": JF_LIST_FIELDS};
        JFGrid *g = [[JFGrid alloc] initWithTitle:name path:@"/Items" params:p];
        g.jfTileStyle = JFTileSquare; g.jfMusic = YES; g.jfSortable = YES;
        if (artist) [g jfSortBy:@"ProductionYear,SortName" order:@"Descending"];
        return g;
    }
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

// ---- now-playing bar ---------------------------------------------------------
// Full-width strip at the top of Home: the music while it plays, otherwise the
// last video watched (kept across leaving the player and the app) to resume.
@interface JFNowBar : UIView
@property (nonatomic, readonly) BOOL jfVideo;     // showing the last video, not music
- (void)jfRefresh;
- (void)setJfLit:(BOOL)lit animated:(BOOL)animated;
@end

@implementation JFNowBar {
    UIImageView *_art;
    UILabel *_kicker, *_title, *_sub, *_time, *_hint;
    UIView *_track, *_fill;
    NSString *_shownId;
}

+ (CGFloat)height { return JFP(116); }
+ (BOOL)jfHasContent { return [JFMusic shared].current != nil || JFLastVideo() != nil; }

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = JFColorCard;
        self.layer.cornerRadius = JFP(6);
        self.layer.borderColor = [UIColor whiteColor].CGColor;
        self.clipsToBounds = YES;
        _art = [[UIImageView alloc] init];
        _art.contentMode = UIViewContentModeScaleAspectFill;
        _art.clipsToBounds = YES;
        _art.backgroundColor = JFColorBG;
        _art.layer.cornerRadius = JFP(4);
        [self addSubview:_art];
        _kicker = JFLabel(JFBoldFont(14), JFColorAccent, 1);
        [self addSubview:_kicker];
        _title = JFLabel(JFFont(24), JFColorText, 1);
        [self addSubview:_title];
        _sub = JFLabel(JFFont(17), JFColorDim, 1);
        [self addSubview:_sub];
        _time = JFLabel(JFFont(18), JFColorText, 1);
        _time.textAlignment = NSTextAlignmentRight;
        [self addSubview:_time];
        _hint = JFLabel(JFFont(15), JFColorDim, 1);
        _hint.textAlignment = NSTextAlignmentRight;
        _hint.hidden = YES;
        [self addSubview:_hint];
        _track = [[UIView alloc] init];
        _track.backgroundColor = [[UIColor whiteColor] colorWithAlphaComponent:0.18];
        _track.layer.cornerRadius = JFP(2);
        [self addSubview:_track];
        _fill = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 0, JFP(4))];
        _fill.backgroundColor = JFColorAccent;
        _fill.layer.cornerRadius = JFP(2);
        [_track addSubview:_fill];
        [self jfLayoutFor:NO];
        [self jfRefresh];
    }
    return self;
}

// Square album art for music, a 16:9 still for video; the text follows the art.
- (void)jfLayoutFor:(BOOL)video {
    _jfVideo = video;
    CGFloat h = self.bounds.size.height, w = self.bounds.size.width, pad = JFP(12), as = h - 2 * pad;
    CGFloat aw = video ? round(as * 16 / 9) : as;
    _art.frame = CGRectMake(pad, pad, aw, as);
    CGFloat x = pad + aw + JFP(20), rw = JFP(420), tw = w - x - rw - JFP(20);
    _kicker.frame = CGRectMake(x, pad + JFP(2), tw, JFP(18));
    _title.frame = CGRectMake(x, pad + JFP(22), tw, JFP(32));
    _sub.frame = CGRectMake(x, pad + JFP(56), tw, JFP(22));
    _time.frame = CGRectMake(w - rw - JFP(20), pad + JFP(14), rw, JFP(26));
    _hint.frame = CGRectMake(w - rw - JFP(20), pad + JFP(50), rw, JFP(22));
    _track.frame = CGRectMake(x, h - pad - JFP(6), w - x - JFP(20), JFP(4));
}

- (void)jfRefresh {
    JFMusic *m = [JFMusic shared];
    NSDictionary *cur = m.current, *video = cur ? nil : JFLastVideo();
    if (!cur && !video) return;
    NSDictionary *item = cur ?: video[@"item"];
    NSString *iid = JFStr(item[@"Id"]);
    if (!!video != _jfVideo || ![iid isEqualToString:_shownId]) {
        _shownId = iid;
        if (!!video != _jfVideo) [self jfLayoutFor:!!video];
        _art.image = nil;
        [JFImages load:JFImageURL(item, video ? JFTileThumb : JFTileSquare, _art.bounds.size.width) into:_art];
        if (video) {
            BOOL episode = [JFItemType(item) isEqualToString:@"Episode"];
            _title.text = episode && item[@"SeriesName"] ? JFStr(item[@"SeriesName"]) : JFStr(item[@"Name"]);
            _sub.text = episode ? JFItemSubtitle(item, JFTileThumb) : JFItemMeta(item);
        } else {
            _title.text = JFStr(item[@"Name"]);
            NSString *artist = JFArtists(item), *album = JFStr(item[@"Album"]);
            _sub.text = artist.length && album.length ? [NSString stringWithFormat:@"%@  ·  %@", artist, album] : artist.length ? artist : album;
        }
    }
    double pos, dur;
    if (video) {
        pos = [video[@"position"] doubleValue];
        dur = [video[@"duration"] doubleValue];
        if (dur <= 0) dur = [item[@"RunTimeTicks"] doubleValue] / 1e7;
        _kicker.text = @"CONTINUE WATCHING";
        _hint.text = @"Select or Play/Pause: Resume";
        _time.text = dur > 0 ? [NSString stringWithFormat:@"%@ left", JFClock(MAX(0, dur - pos))] : JFClock(pos);
    } else {
        pos = m.position; dur = m.duration;
        NSString *state = m.loading ? @"LOADING" : m.paused ? @"PAUSED" : @"NOW PLAYING";
        _hint.text = [NSString stringWithFormat:@"Select: Open      Play/Pause: %@      ◀\uFE0E ▶\uFE0E Skip", m.paused ? @"Play" : @"Pause"];
        _kicker.text = [NSString stringWithFormat:@"%@   ·   %ld OF %lu", state, (long)m.index + 1, (unsigned long)m.queue.count];
        _time.text = dur > 0 ? [NSString stringWithFormat:@"%@ / %@", JFClock(pos), JFClock(dur)] : JFClock(pos);
    }
    CGFloat tw = _track.bounds.size.width;
    _fill.frame = CGRectMake(0, 0, dur > 0 ? tw * MAX(0, MIN(1, pos / dur)) : 0, _track.bounds.size.height);
}

- (void)setJfLit:(BOOL)lit animated:(BOOL)animated {
    self.layer.borderWidth = lit ? JFP(3) : 0;
    self.backgroundColor = lit ? JFRGB(0x30303a) : JFColorCard;
    _hint.hidden = !lit;
}

@end

@implementation JFHome {
    UILabel *_logo, *_who;
    UIView *_scroller;
    NSMutableArray *_shelves;
    NSInteger _row;
    NSUInteger _loadGen;
    BOOL _loading;
    UIView *_clip;
    JFNowBar *_bar;            // pinned under the header: music playing, or the last video
    BOOL _barFocus;
    NSTimer *_barTimer;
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
    _clip = [[UIView alloc] initWithFrame:CGRectMake(0, JFP(96), s.width, s.height - JFP(96))];
    _clip.clipsToBounds = YES;
    [self.jfRoot addSubview:_clip];
    _scroller = [[UIView alloc] initWithFrame:_clip.bounds];
    [_clip addSubview:_scroller];
    _bar = [[JFNowBar alloc] initWithFrame:CGRectMake(JFP(60), JFP(96), s.width - JFP(120), [JFNowBar height])];
    _bar.hidden = YES;
    [self.jfRoot addSubview:_bar];
    _shelves = [NSMutableArray array];
}

// Show or hide the bar; the shelves take whatever room is left below it.
- (void)jfLayoutBar {
    BOOL on = [JFAPI shared].signedIn && [JFNowBar jfHasContent];
    if (on == !_bar.hidden) { if (on) [_bar jfRefresh]; return; }
    CGSize s = self.jfRoot.bounds.size;
    CGFloat top = on ? JFP(96) + [JFNowBar height] + JFP(22) : JFP(96);
    _bar.hidden = !on;
    if (on) [_bar jfRefresh];
    else _barFocus = NO;
    _clip.frame = CGRectMake(0, top, s.width, s.height - top);
    CGRect f = _scroller.frame;
    f.size.height = _clip.bounds.size.height;
    _scroller.frame = f;
    [self jfFocus:NO];
}

- (void)jfAppear:(BOOL)first {
    if (first) {
        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        [nc addObserver:self selector:@selector(jfMusicChanged) name:JFMusicChanged object:nil];
        [nc addObserver:self selector:@selector(jfMusicChanged) name:JFVideoChanged object:nil];
    }
    [_barTimer invalidate];
    _barTimer = [NSTimer scheduledTimerWithTimeInterval:1 target:self selector:@selector(jfBarTick) userInfo:nil repeats:YES];
    JFAPI *api = [JFAPI shared];
    if (!api.signedIn) {
        [self jfClear];
        _who.text = @"";
        [self jfNotice:@"No profile is selected.\n\nPress Select to choose one."];
        return;
    }
    _who.text = [NSString stringWithFormat:@"%@  ·  %@", api.userName ?: @"", api.serverName ?: @""];
    [self jfLayoutBar];
    [self jfReload];
}

- (void)jfDisappear:(BOOL)final {
    [_barTimer invalidate]; _barTimer = nil;
    if (final) {
        [[NSNotificationCenter defaultCenter] removeObserver:self name:JFMusicChanged object:nil];
        [[NSNotificationCenter defaultCenter] removeObserver:self name:JFVideoChanged object:nil];
    }
}

- (void)jfBarTick { if (!_bar.hidden && [JFNowBar jfHasContent]) [_bar jfRefresh]; }

- (void)dealloc { [_barTimer invalidate]; }

- (void)jfMusicChanged { if ([self jfAlive]) [self jfLayoutBar]; }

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
                if (![ct isEqualToString:@"movies"] && ![ct isEqualToString:@"tvshows"] && ![ct isEqualToString:@"music"] && ct.length) continue;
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
        BOOL music = [[JFStr(v[@"CollectionType"]) lowercaseString] isEqualToString:@"music"];
        add(key, [NSString stringWithFormat:@"Latest in %@", JFStr(v[@"Name"])], data[key], music ? JFTileSquare : JFTilePoster);
    }
    add(@"actions", @"More", @[@{@"Name": @"Search", @"_action": @"search"},
                               @{@"Name": @"Switch Profile", @"_action": @"profiles"},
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
    [_bar setJfLit:_barFocus && !_bar.hidden animated:animated];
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
            [sh.tiles[i] setJfLit:(!self->_barFocus && sh == cur && (NSInteger)i == sh.col) animated:animated];
}

// Leave the app: pop past beigelist's category wrapper straight to the main menu.
// Music stops too, since nothing outside the app could pause it, and so does the
// remote-control link (the session would otherwise look controllable from the dashboard).
- (void)jfExit {
    [[JFAccounts shared] deactivate];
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
        if (key == JFKeySelect) { JFShowProfiles(self); return YES; }
        return NO;
    }
    if (_barFocus && !_bar.hidden && _bar.jfVideo) {
        switch (key) {
            case JFKeySelect: case JFKeyPlayPause: {
                JFPlayer *p = JFResumeLastVideo();
                if (p) [self jfPush:p];
                return YES;
            }
            case JFKeyDown: if (_shelves.count) { _barFocus = NO; [self jfFocus:YES]; } return YES;
            default: return YES;
        }
    }
    if (_barFocus && !_bar.hidden) {
        JFMusic *m = [JFMusic shared];
        switch (key) {
            case JFKeySelect: [self jfPush:[[JFNowPlaying alloc] initWithItems:nil index:0 shuffle:NO]]; return YES;
            case JFKeyPlayPause: [m togglePause]; [_bar jfRefresh]; return YES;
            case JFKeyLeft: if (!isRepeat) [m previous]; return YES;
            case JFKeyRight: if (!isRepeat) [m next]; return YES;
            case JFKeyDown: if (_shelves.count) { _barFocus = NO; [self jfFocus:YES]; } return YES;
            default: return YES;
        }
    }
    if (!_shelves.count) {
        if (key == JFKeyPlayPause) { [self jfPush:JFSettingsScreen()]; return YES; }
        if (key == JFKeySelect) { [self jfReload]; return YES; }
        if (key == JFKeyUp && !_bar.hidden) { _barFocus = YES; [self jfFocus:YES]; return YES; }
        return NO;
    }
    JFShelf *cur = _shelves[_row];
    if (key == JFKeyPlayPause) { [self jfPush:JFSettingsScreen()]; return YES; }
    switch (key) {
        case JFKeyUp:
            if (_row > 0) { _row--; [self jfFocus:YES]; }
            else if (!_bar.hidden && !isRepeat) { _barFocus = YES; [self jfFocus:YES]; }   // a held Up stops at the top row
            return YES;
        case JFKeyDown: if (_row + 1 < (NSInteger)_shelves.count) { _row++; [self jfFocus:YES]; } return YES;
        case JFKeyLeft: if (cur.col > 0) { cur.col--; [self jfFocus:YES]; } return YES;
        case JFKeyRight: if (cur.col + 1 < (NSInteger)cur.items.count) { cur.col++; [self jfFocus:YES]; } return YES;
        case JFKeySelect: {
            NSDictionary *item = cur.items[cur.col];
            NSString *action = item[@"_action"];
            if ([action isEqualToString:@"settings"]) { [self jfPush:JFSettingsScreen()]; return YES; }
            if ([action isEqualToString:@"profiles"]) { JFShowProfiles(self); return YES; }
            if ([action isEqualToString:@"search"]) {
                __weak JFHome *me = self;
                [self jfPush:[[JFKeyboard alloc] initWithTitle:@"Search" text:@"" secure:NO done:^(NSString *text) {
                    if (!text.length) return;
                    NSDictionary *p = @{@"userId": [JFAPI shared].userId, @"searchTerm": text, @"Recursive": @"true",
                                        @"IncludeItemTypes": @"Movie,Series,Episode,BoxSet,MusicAlbum,MusicArtist,Audio", @"Fields": JF_LIST_FIELDS};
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
