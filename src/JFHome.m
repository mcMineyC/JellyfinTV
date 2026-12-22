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

// ---- now-playing bar ---------------------------------------------------------
// FRKit's now-playing strip at the top of Home: the music while it plays, otherwise the
// last video watched (kept across leaving the player and the app) to resume.
@interface JFNowBar : FRKNowBar
@property (nonatomic, readonly) BOOL jfVideo;     // showing the last video, not music
+ (BOOL)jfHasContent;
- (void)jfRefresh;
@end

@implementation JFNowBar

+ (BOOL)jfHasContent { return [JFMusic shared].current != nil || JFLastVideo() != nil; }

- (void)jfRefresh {
    _jfVideo = NO;
    if ([self frkShowAudioQueue]) return;
    NSDictionary *video = JFLastVideo();
    if (!video) return;
    _jfVideo = YES;
    NSDictionary *item = video[@"item"];
    BOOL episode = [JFItemType(item) isEqualToString:@"Episode"];
    double pos = [video[@"position"] doubleValue], dur = [video[@"duration"] doubleValue];
    if (dur <= 0) dur = [item[@"RunTimeTicks"] doubleValue] / 1e7;
    CGFloat artW = round(([FRKNowBar frkHeight] - FRKP(24)) * 16 / 9);
    [self frkSetArt:JFImageURL(item, FRKTileThumb, artW) wide:YES kicker:@"CONTINUE WATCHING"
              title:episode && item[@"SeriesName"] ? JFStr(item[@"SeriesName"]) : JFStr(item[@"Name"])
           subtitle:episode ? JFItemSubtitle(item, FRKTileThumb) : JFItemMeta(item)
               time:dur > 0 ? [NSString stringWithFormat:@"%@ left", JFClock(MAX(0, dur - pos))] : JFClock(pos)
               hint:@"Select or Play/Pause: Resume"
           progress:dur > 0 ? pos / dur : 0];
}

@end

@implementation JFHome {
    UILabel *_logo, *_who;
    FRKShelves *_shelfView;    // the shelves (toolkit component); focus moves to the bar through its edge block
    NSUInteger _loadGen;
    BOOL _loading;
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
    _shelfView = [[FRKShelves alloc] initWithFrame:CGRectMake(0, JFP(96), s.width, s.height - JFP(96))];
    __weak JFHome *me = self;
    _shelfView.frkMakeTile = ^FRKTile *(FRKTileStyle style) { return [[JFTile alloc] initWithStyle:style]; };
    _shelfView.frkConfigureTile = ^(FRKTile *tile, id item, FRKShelfSection *section) { ((JFTile *)tile).jfItem = item; };
    _shelfView.frkOnSelect = ^(FRKShelves *shelves, FRKShelfSection *section, id item, NSInteger index) { [me jfSelect:item]; };
    _shelfView.frkOnOptions = ^(FRKShelves *shelves) { [me jfPush:JFSettingsScreen()]; };
    _shelfView.frkOnEdge = ^(FRKShelves *shelves, FRKKey key, BOOL isRepeat) {
        // Up from the top shelf goes to the bar; a held Up stops at the top shelf.
        JFHome *h = me;
        if (h && key == FRKKeyUp && !isRepeat && !h->_bar.hidden) { h->_barFocus = YES; [h jfFocus:YES]; }
    };
    [self.jfRoot addSubview:_shelfView];
    _bar = [[JFNowBar alloc] initWithFrame:CGRectMake(JFP(60), JFP(96), s.width - JFP(120), [FRKNowBar frkHeight])];
    _bar.hidden = YES;
    [self.jfRoot addSubview:_bar];
}

// Show or hide the bar; the shelves take whatever room is left below it.
- (void)jfLayoutBar {
    BOOL on = [JFAPI shared].signedIn && [JFNowBar jfHasContent];
    if (on == !_bar.hidden) { if (on) [_bar jfRefresh]; return; }
    CGSize s = self.jfRoot.bounds.size;
    CGFloat top = on ? JFP(96) + [FRKNowBar frkHeight] + JFP(22) : JFP(96);
    _bar.hidden = !on;
    if (on) [_bar jfRefresh];
    else _barFocus = NO;
    _shelfView.frame = CGRectMake(0, top, s.width, s.height - top);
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
    [_shelfView frkSetSections:@[]];
}

- (void)jfReload {
    if (_loading) return;
    _loading = YES;
    NSUInteger gen = ++_loadGen;
    JFAPI *api = [JFAPI shared];
    NSString *uid = api.userId;
    if (!_shelfView.frkSections.count) { [self jfNotice:nil]; [self jfBusy:YES]; }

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
            if (!self->_shelfView.frkSections.count)
                [self jfNotice:[NSString stringWithFormat:@"Could not reach the server.\n%@\n\nPress Select to retry, or Play/Pause for settings.", JFErrorText(firstError)]];
            return;
        }
        [self jfShow:out];
    });
}

- (void)jfShow:(NSDictionary *)data {
    [self jfNotice:nil];
    NSMutableArray *sections = [NSMutableArray array];
    void (^add)(NSString *, NSString *, NSArray *, JFTileStyle) = ^(NSString *key, NSString *title, NSArray *items, JFTileStyle style) {
        if (items.count) [sections addObject:[FRKShelfSection sectionWithKey:key title:title items:items style:style]];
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
                               @{@"Name": @"Settings", @"_action": @"settings"},
                               @{@"Name": @"Exit", @"_action": @"exit"}], JFTileAction);
    // The shelves keep focus where it was (matched by section key) across the refresh.
    [_shelfView frkSetSections:sections];
    [self jfFocus:NO];
}

- (void)jfFocus:(BOOL)animated {
    [_bar setFrkLit:_barFocus && !_bar.hidden animated:animated];
    _shelfView.frkFocused = !_barFocus;
    [_shelfView frkRefocus:animated];
}

// Leaving the app is JFExitApp (JFProfiles.m): the exit item and, unless the user turned on
// "Prevent accidental exit" in Settings, Menu.

// A shelf item was selected.
- (void)jfSelect:(NSDictionary *)item {
    NSString *action = item[@"_action"];
    if ([action isEqualToString:@"settings"]) { [self jfPush:JFSettingsScreen()]; return; }
    if ([action isEqualToString:@"profiles"]) { JFShowProfiles(self); return; }
    if ([action isEqualToString:@"exit"]) { JFExitApp(self); return; }
    if ([action isEqualToString:@"search"]) {
        __weak JFHome *me = self;
        [self jfPush:[[JFKeyboard alloc] initWithTitle:@"Search" text:@"" secure:NO done:^(NSString *text) {
            if (!text.length) return;
            NSDictionary *p = @{@"userId": [JFAPI shared].userId, @"searchTerm": text, @"Recursive": @"true",
                                @"IncludeItemTypes": @"Movie,Series,Episode,BoxSet,MusicAlbum,MusicArtist,Audio", @"Fields": JF_LIST_FIELDS};
            JFGrid *g = [[JFGrid alloc] initWithTitle:[NSString stringWithFormat:@"Results for “%@”", text] path:@"/Items" params:p];
            dispatch_async(dispatch_get_main_queue(), ^{ [me jfPush:g]; });
        }]];
        return;
    }
    JFScreen *next = JFScreenForItem(item);
    if (next) [self jfPush:next];
    else [self jfToast:@"This library type isn't supported on Apple TV."];
}

- (BOOL)jfKey:(JFKey)key repeat:(BOOL)isRepeat {
    JFAPI *api = [JFAPI shared];
    if (key == JFKeyMenu) { JFMenuExit(self); return YES; }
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
            case JFKeyDown: if (_shelfView.frkSections.count) { _barFocus = NO; [self jfFocus:YES]; } return YES;
            default: return YES;
        }
    }
    if (_barFocus && !_bar.hidden) {
        if ([_bar frkAudioKey:key repeat:isRepeat]) return YES;      // Play/Pause, Left/Right
        switch (key) {
            case JFKeySelect: [self jfPush:[[JFNowPlaying alloc] initWithItems:nil index:0 shuffle:NO]]; return YES;
            case JFKeyDown: if (_shelfView.frkSections.count) { _barFocus = NO; [self jfFocus:YES]; } return YES;
            default: return YES;
        }
    }
    if (!_shelfView.frkSections.count) {
        if (key == JFKeyPlayPause) { [self jfPush:JFSettingsScreen()]; return YES; }
        if (key == JFKeySelect) { [self jfReload]; return YES; }
        if (key == JFKeyUp && !_bar.hidden) { _barFocus = YES; [self jfFocus:YES]; return YES; }
        return NO;
    }
    // Arrows, Select (jfSelect:) and Play/Pause (settings) are handled by the shelves; Up from the
    // top shelf reaches the bar through the shelves' edge block (see jfBuild).
    return [_shelfView frkKey:key repeat:isRepeat];
}

@end
