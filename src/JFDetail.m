// Detail page for a playable item: FRKDetailScreen filled from the Jellyfin item, with play/resume,
// audio and subtitle choice, watched toggle and a jump to the season.

#import "JF.h"

@implementation JFDetail {
    NSDictionary *_item;
    BOOL _full;
    NSNumber *_audioIndex, *_subtitleIndex;   // nil = server default; subtitle -1 = off
}

- (instancetype)initWithItem:(NSDictionary *)item {
    if ((self = [super init])) {
        _item = item;
        if ([JFItemType(item) isEqualToString:@"Episode"]) self.frkPosterSize = CGSizeMake(FRKP(400), FRKP(225));
        [self jfFill];
    }
    return self;
}

- (void)frkAppear:(BOOL)first {
    [super frkAppear:first];
    // Coming back from the player: give its "stopped" report a moment to land
    // so the refreshed resume point is the final one.
    if (!first) {
        __weak JFDetail *me = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1.2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [me jfRefresh]; });
        return;
    }
    [self jfRefresh];
}

- (void)jfRefresh {
    if (![self frkAlive]) return;
    NSString *path = [@"/Items/" stringByAppendingString:JFStr(_item[@"Id"])];
    [[JFAPI shared] GET:path params:@{@"userId": [JFAPI shared].userId} done:^(id json, NSError *error) {
        if (![json isKindOfClass:[NSDictionary class]]) {
            if (!self->_full) [self frkToast:JFErrorText(error)];
            return;
        }
        self->_item = json; self->_full = YES;
        [self jfFill];
        [self frkRender];
    }];
}

- (NSArray *)jfStreams:(NSString *)type {
    NSArray *sources = _item[@"MediaSources"];
    NSArray *streams = [sources isKindOfClass:[NSArray class]] && sources.count ? sources[0][@"MediaStreams"] : _item[@"MediaStreams"];
    NSMutableArray *out = [NSMutableArray array];
    if ([streams isKindOfClass:[NSArray class]])
        for (NSDictionary *st in streams) if ([JFStr(st[@"Type"]) isEqualToString:type]) [out addObject:st];
    return out;
}

static NSString *JFStreamName(NSDictionary *st) {
    NSString *n = JFStr(st[@"DisplayTitle"]);
    if (!n.length) n = JFStr(st[@"Language"]);
    if (!n.length) n = [NSString stringWithFormat:@"Track %@", st[@"Index"]];
    return n;
}

// The item into the screen's properties.
- (void)jfFill {
    BOOL episode = [JFItemType(_item) isEqualToString:@"Episode"];
    self.frkBackdropURL = JFBackdropURL(_item);
    self.frkPosterURL = JFImageURL(_item, episode ? FRKTileThumb : FRKTilePoster, self.frkPosterSize.width);
    self.frkTitle = episode && _item[@"SeriesName"]
        ? [NSString stringWithFormat:@"%@\n%@", JFStr(_item[@"SeriesName"]), JFStr(_item[@"Name"])] : JFStr(_item[@"Name"]);
    self.frkMeta = JFItemMeta(_item);

    NSMutableArray *tech = [NSMutableArray array];
    NSDictionary *v = [[self jfStreams:@"Video"] firstObject], *a = [[self jfStreams:@"Audio"] firstObject];
    if (v) [tech addObject:JFStr(v[@"DisplayTitle"])];
    if (a) [tech addObject:JFStr(a[@"DisplayTitle"])];
    NSArray *genres = _item[@"Genres"];
    if ([genres isKindOfClass:[NSArray class]] && genres.count)
        [tech addObject:[[genres subarrayWithRange:NSMakeRange(0, MIN(3u, genres.count))] componentsJoinedByString:@", "]];
    self.frkTech = [tech componentsJoinedByString:@"   ·   "];
    self.frkOverview = JFStr(_item[@"Overview"]);

    __weak JFDetail *me = self;
    NSMutableArray *buttons = [NSMutableArray array];
    double pos = [_item[@"UserData"][@"PlaybackPositionTicks"] doubleValue] / 1e7;
    if (pos > 1) [buttons addObject:[FRKDetailButton key:@"resume" title:[NSString stringWithFormat:@"▶\uFE0E  Resume from %@", JFClock(pos)]
                                                 action:^{ [me jfPlayFrom:pos]; }]];
    [buttons addObject:[FRKDetailButton key:@"play" title:pos > 1 ? @"Start Over" : @"▶\uFE0E  Play" action:^{ [me jfPlayFrom:0]; }]];
    NSArray *audio = [self jfStreams:@"Audio"], *subs = [self jfStreams:@"Subtitle"];
    if (audio.count > 1) {
        NSString *name = @"Default";
        for (NSDictionary *st in audio) if (_audioIndex && [st[@"Index"] isEqual:_audioIndex]) name = JFStreamName(st);
        [buttons addObject:[FRKDetailButton key:@"audio" title:[@"Audio: " stringByAppendingString:name] action:^{ [me jfPick:YES]; }]];
    }
    if (subs.count) {
        NSString *name = _subtitleIndex ? @"Off" : @"Default";
        for (NSDictionary *st in subs) if (_subtitleIndex && [st[@"Index"] isEqual:_subtitleIndex]) name = JFStreamName(st);
        [buttons addObject:[FRKDetailButton key:@"subs" title:[@"Subtitles: " stringByAppendingString:name] action:^{ [me jfPick:NO]; }]];
    }
    [buttons addObject:[FRKDetailButton key:@"played" title:JFPlayed(_item) ? @"Mark Unwatched" : @"Mark Watched"
                                     action:^{ [me jfTogglePlayed]; }]];
    if (episode && _item[@"SeasonId"]) [buttons addObject:[FRKDetailButton key:@"season" title:@"Season" action:^{ [me jfOpenSeason]; }]];
    self.frkButtons = buttons;
}

- (void)jfPlayFrom:(double)pos {
    [self frkPush:[[JFPlayer alloc] initWithItem:_item startSeconds:pos audioIndex:_audioIndex subtitleIndex:_subtitleIndex]];
}

- (void)jfOpenSeason {
    NSDictionary *season = @{@"Type": @"Season", @"Id": JFStr(_item[@"SeasonId"]), @"SeriesId": JFStr(_item[@"SeriesId"]),
                             @"SeriesName": JFStr(_item[@"SeriesName"]), @"Name": JFStr(_item[@"SeasonName"])};
    [self frkPush:[[JFList alloc] initWithParent:season]];
}

- (void)jfPick:(BOOL)audio {
    __weak JFDetail *me = self;
    FRKMenu *m = [[FRKMenu alloc] initWithTitle:audio ? @"Audio" : @"Subtitles"];
    if (!audio) m.frkFooter = @"Subtitles are burned into the picture by the server, which requires transcoding.";
    m.frkItemsBlock = ^NSArray *{
        JFDetail *d = me;
        if (!d) return @[];
        NSNumber *cur = audio ? d->_audioIndex : d->_subtitleIndex;
        NSMutableArray *items = [NSMutableArray array];
        void (^choose)(NSNumber *) = ^(NSNumber *idx) {
            JFDetail *d2 = me; if (!d2) return;
            if (audio) d2->_audioIndex = idx; else d2->_subtitleIndex = idx;
            [d2 jfFill];
            [d2 frkRender];
            [[d2 stack] popToController:d2];
        };
        [items addObject:[FRKMenuItem title:@"Default" value:cur ? @"" : @"✓" action:^{ choose(nil); }]];
        if (!audio) [items addObject:[FRKMenuItem title:@"Off" value:[cur isEqual:@(-1)] ? @"✓" : @"" action:^{ choose(@(-1)); }]];
        for (NSDictionary *st in [d jfStreams:audio ? @"Audio" : @"Subtitle"]) {
            NSNumber *idx = st[@"Index"];
            [items addObject:[FRKMenuItem title:JFStreamName(st) value:[cur isEqual:idx] ? @"✓" : @"" action:^{ choose(idx); }]];
        }
        return items;
    };
    [self frkPush:m];
}

- (void)jfTogglePlayed {
    BOOL played = JFPlayed(_item);
    NSString *path = [@"/UserPlayedItems/" stringByAppendingString:JFStr(_item[@"Id"])];
    NSDictionary *p = @{@"userId": [JFAPI shared].userId};
    JFDone done = ^(id json, NSError *error) {
        if (error) { [self frkToast:JFErrorText(error)]; return; }
        [self jfRefresh];
    };
    if (played) [[JFAPI shared] DELETE:path params:p done:done];
    else [[JFAPI shared] POST:path params:p body:nil done:done];
}

@end
