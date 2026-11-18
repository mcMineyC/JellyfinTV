// Detail page for a playable item: artwork, synopsis, play/resume, track selection.

#import "JF.h"

@implementation JFDetail {
    NSDictionary *_item;
    BOOL _full;
    UIImageView *_backdrop, *_poster;
    UILabel *_title, *_meta, *_tech, *_overview;
    UIView *_buttonBar;
    NSMutableArray *_buttons;   // UILabel
    NSMutableArray *_actions;   // NSString ids
    NSInteger _focus;
    NSNumber *_audioIndex, *_subtitleIndex;   // nil = server default; subtitle -1 = off
}

- (instancetype)initWithItem:(NSDictionary *)item {
    if ((self = [super init])) _item = item;
    return self;
}

- (void)jfBuild {
    CGSize s = self.jfRoot.bounds.size;
    _backdrop = [[UIImageView alloc] initWithFrame:self.jfRoot.bounds];
    _backdrop.contentMode = UIViewContentModeScaleAspectFill;
    _backdrop.clipsToBounds = YES;
    [self.jfRoot addSubview:_backdrop];
    UIView *dim = [[UIView alloc] initWithFrame:self.jfRoot.bounds];
    dim.backgroundColor = [JFColorBG colorWithAlphaComponent:0.78];
    [self.jfRoot addSubview:dim];

    BOOL episode = [JFItemType(_item) isEqualToString:@"Episode"];
    CGSize ps = episode ? CGSizeMake(JFP(400), JFP(225)) : CGSizeMake(JFP(280), JFP(420));
    _poster = [[UIImageView alloc] initWithFrame:CGRectMake(JFP(70), JFP(90), ps.width, ps.height)];
    _poster.contentMode = UIViewContentModeScaleAspectFill;
    _poster.clipsToBounds = YES;
    _poster.backgroundColor = JFColorCard;
    _poster.layer.cornerRadius = JFP(4);
    [self.jfRoot addSubview:_poster];

    CGFloat x = JFP(70) + ps.width + JFP(50), w = s.width - x - JFP(70);
    _title = JFLabel(JFLightFont(40), JFColorText, 2);
    _title.frame = CGRectMake(x, JFP(84), w, JFP(100));
    [self.jfRoot addSubview:_title];
    _meta = JFLabel(JFFont(20), JFRGB(0xd0d0d8), 1);
    [self.jfRoot addSubview:_meta];
    _tech = JFLabel(JFFont(16), JFColorDim, 1);
    [self.jfRoot addSubview:_tech];
    _overview = JFLabel(JFFont(20), JFRGB(0xd8d8e0), 0);
    [self.jfRoot addSubview:_overview];
    _buttonBar = [[UIView alloc] initWithFrame:CGRectMake(JFP(70), s.height - JFP(130), s.width - JFP(140), JFP(56))];
    [self.jfRoot addSubview:_buttonBar];
    [self jfRender];
}

- (void)jfAppear:(BOOL)first {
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
    if (![self jfAlive]) return;
    NSString *path = [@"/Items/" stringByAppendingString:JFStr(_item[@"Id"])];
    [[JFAPI shared] GET:path params:@{@"userId": [JFAPI shared].userId} done:^(id json, NSError *error) {
        if (![json isKindOfClass:[NSDictionary class]]) {
            if (!self->_full) [self jfToast:JFErrorText(error)];
            return;
        }
        self->_item = json; self->_full = YES;
        [self jfRender];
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

- (void)jfRender {
    CGSize s = self.jfRoot.bounds.size;
    BOOL episode = [JFItemType(_item) isEqualToString:@"Episode"];
    [JFImages load:JFBackdropURL(_item) into:_backdrop];
    [JFImages load:JFImageURL(_item, episode ? JFTileThumb : JFTilePoster, _poster.bounds.size.width) into:_poster];

    CGFloat x = _title.frame.origin.x, w = _title.frame.size.width, y = JFP(84);
    _title.text = episode && _item[@"SeriesName"]
        ? [NSString stringWithFormat:@"%@\n%@", JFStr(_item[@"SeriesName"]), JFStr(_item[@"Name"])] : JFStr(_item[@"Name"]);
    CGFloat th = [_title sizeThatFits:CGSizeMake(w, JFP(110))].height;
    _title.frame = CGRectMake(x, y, w, th); y += th + JFP(12);
    _meta.text = JFItemMeta(_item);
    _meta.frame = CGRectMake(x, y, w, JFP(26)); y += JFP(32);

    NSMutableArray *tech = [NSMutableArray array];
    NSDictionary *v = [[self jfStreams:@"Video"] firstObject], *a = [[self jfStreams:@"Audio"] firstObject];
    if (v) [tech addObject:JFStr(v[@"DisplayTitle"])];
    if (a) [tech addObject:JFStr(a[@"DisplayTitle"])];
    NSArray *genres = _item[@"Genres"];
    if ([genres isKindOfClass:[NSArray class]] && genres.count)
        [tech addObject:[[genres subarrayWithRange:NSMakeRange(0, MIN(3u, genres.count))] componentsJoinedByString:@", "]];
    _tech.text = [tech componentsJoinedByString:@"   ·   "];
    _tech.frame = CGRectMake(x, y, w, JFP(22)); y += JFP(38);

    _overview.text = JFStr(_item[@"Overview"]);
    CGFloat maxH = s.height - JFP(160) - y;
    CGFloat oh = MIN(maxH, [_overview sizeThatFits:CGSizeMake(w, CGFLOAT_MAX)].height);
    _overview.frame = CGRectMake(x, y, w, MAX(0, oh));

    // Buttons.
    for (UIView *b in _buttons) [b removeFromSuperview];
    _buttons = [NSMutableArray array]; _actions = [NSMutableArray array];
    double pos = [_item[@"UserData"][@"PlaybackPositionTicks"] doubleValue] / 1e7;
    void (^add)(NSString *, NSString *) = ^(NSString *aid, NSString *text) {
        UILabel *l = JFLabel(JFFont(20), JFColorText, 1);
        l.text = text; l.textAlignment = NSTextAlignmentCenter;
        l.layer.cornerRadius = JFP(6); l.clipsToBounds = YES;
        [self->_buttonBar addSubview:l];
        [self->_buttons addObject:l]; [self->_actions addObject:aid];
    };
    if (pos > 1) add(@"resume", [NSString stringWithFormat:@"▶\uFE0E  Resume from %@", JFClock(pos)]);
    add(@"play", pos > 1 ? @"Start Over" : @"▶\uFE0E  Play");
    NSArray *audio = [self jfStreams:@"Audio"], *subs = [self jfStreams:@"Subtitle"];
    if (audio.count > 1) {
        NSString *name = @"Default";
        for (NSDictionary *st in audio) if (_audioIndex && [st[@"Index"] isEqual:_audioIndex]) name = JFStreamName(st);
        add(@"audio", [@"Audio: " stringByAppendingString:name]);
    }
    if (subs.count) {
        NSString *name = _subtitleIndex ? @"Off" : @"Default";
        for (NSDictionary *st in subs) if (_subtitleIndex && [st[@"Index"] isEqual:_subtitleIndex]) name = JFStreamName(st);
        add(@"subs", [@"Subtitles: " stringByAppendingString:name]);
    }
    add(@"played", JFPlayed(_item) ? @"Mark Unwatched" : @"Mark Watched");
    if (episode && _item[@"SeasonId"]) add(@"season", @"Season");

    CGFloat bx = 0, maxW = _buttonBar.bounds.size.width;
    for (UILabel *l in _buttons) {
        CGFloat bw = MIN(JFP(330), [l.text sizeWithAttributes:@{NSFontAttributeName: l.font}].width + JFP(40));
        if (bx + bw > maxW) bw = MAX(0, maxW - bx);
        l.frame = CGRectMake(bx, 0, bw, _buttonBar.bounds.size.height);
        bx += bw + JFP(14);
    }
    _focus = MAX(0, MIN(_focus, (NSInteger)_buttons.count - 1));
    [self jfLight];
}

- (void)jfLight {
    for (NSUInteger i = 0; i < _buttons.count; i++)
        [_buttons[i] setBackgroundColor:(NSInteger)i == _focus ? JFColorAccent : [JFColorCard colorWithAlphaComponent:0.9]];
}

- (void)jfPick:(NSString *)kind {
    __weak JFDetail *me = self;
    BOOL audio = [kind isEqualToString:@"audio"];
    JFMenu *m = [[JFMenu alloc] initWithTitle:audio ? @"Audio" : @"Subtitles"];
    if (!audio) m.jfFooter = @"Subtitles are burned into the picture by the server, which requires transcoding.";
    m.jfItemsBlock = ^NSArray *{
        JFDetail *d = me;
        if (!d) return @[];
        NSNumber *cur = audio ? d->_audioIndex : d->_subtitleIndex;
        NSMutableArray *items = [NSMutableArray array];
        void (^choose)(NSNumber *) = ^(NSNumber *idx) {
            JFDetail *d2 = me; if (!d2) return;
            if (audio) d2->_audioIndex = idx; else d2->_subtitleIndex = idx;
            [[d2 stack] popToController:d2];
        };
        [items addObject:[JFMenuItem title:@"Default" value:cur ? @"" : @"✓" action:^{ choose(nil); }]];
        if (!audio) [items addObject:[JFMenuItem title:@"Off" value:[cur isEqual:@(-1)] ? @"✓" : @"" action:^{ choose(@(-1)); }]];
        for (NSDictionary *st in [d jfStreams:audio ? @"Audio" : @"Subtitle"]) {
            NSNumber *idx = st[@"Index"];
            [items addObject:[JFMenuItem title:JFStreamName(st) value:[cur isEqual:idx] ? @"✓" : @"" action:^{ choose(idx); }]];
        }
        return items;
    };
    [self jfPush:m];
}

- (void)jfTogglePlayed {
    BOOL played = JFPlayed(_item);
    NSString *path = [@"/UserPlayedItems/" stringByAppendingString:JFStr(_item[@"Id"])];
    NSDictionary *p = @{@"userId": [JFAPI shared].userId};
    JFDone done = ^(id json, NSError *error) {
        if (error) { [self jfToast:JFErrorText(error)]; return; }
        [self jfRefresh];
    };
    if (played) [[JFAPI shared] DELETE:path params:p done:done];
    else [[JFAPI shared] POST:path params:p body:nil done:done];
}

- (BOOL)jfKey:(JFKey)key repeat:(BOOL)isRepeat {
    switch (key) {
        case JFKeyLeft: if (_focus > 0) { _focus--; [self jfLight]; } return YES;
        case JFKeyRight: if (_focus + 1 < (NSInteger)_buttons.count) { _focus++; [self jfLight]; } return YES;
        case JFKeyUp: case JFKeyDown: return YES;
        case JFKeyPlayPause:
        case JFKeySelect: {
            if (!_actions.count) return YES;
            NSString *a = key == JFKeyPlayPause ? _actions[0] : _actions[_focus];
            if ([a isEqualToString:@"resume"] || [a isEqualToString:@"play"]) {
                double pos = [a isEqualToString:@"resume"] ? [_item[@"UserData"][@"PlaybackPositionTicks"] doubleValue] / 1e7 : 0;
                [self jfPush:[[JFPlayer alloc] initWithItem:_item startSeconds:pos audioIndex:_audioIndex subtitleIndex:_subtitleIndex]];
            } else if ([a isEqualToString:@"audio"] || [a isEqualToString:@"subs"]) {
                [self jfPick:a];
            } else if ([a isEqualToString:@"played"]) {
                [self jfTogglePlayed];
            } else if ([a isEqualToString:@"season"]) {
                NSDictionary *season = @{@"Type": @"Season", @"Id": JFStr(_item[@"SeasonId"]), @"SeriesId": JFStr(_item[@"SeriesId"]),
                                         @"SeriesName": JFStr(_item[@"SeriesName"]), @"Name": JFStr(_item[@"SeasonName"])};
                [self jfPush:[[JFList alloc] initWithParent:season]];
            }
            return YES;
        }
        default: return NO;
    }
}

@end
