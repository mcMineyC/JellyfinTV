// Remote control: the Jellyfin dashboard (and any other client) can pause, seek, stop,
// skip and message this Apple TV, as it can a web client.
//
// The server only delivers commands over its WebSocket (/socket), and iOS 8 has no
// WebSocket API, so the connection is the toolkit's FRKWebSocketClient (framework/Net).
// Jellyfin 12 refuses ?api_key= on /socket, so the token goes in the Authorization header,
// which 10.x accepts too.

#import "JF.h"

@implementation JFRemote {
    FRKWebSocketClient *_client;
    NSUInteger _session;            // bumped on start/stop: late replies from an old session are dropped
}

+ (JFRemote *)shared {
    static JFRemote *r; static dispatch_once_t once;
    dispatch_once(&once, ^{ r = [[JFRemote alloc] init]; });
    return r;
}

- (BOOL)connected { return _client.connected; }

- (void)start {
    [self stop];
    if (![JFAPI shared].signedIn) return;
    _session++;
    __weak JFRemote *me = self;
    _client = [[FRKWebSocketClient alloc] initWithBuilder:^FRKWebSocketRequest *{
        JFAPI *api = [JFAPI shared];
        if (!api.signedIn) return nil;
        NSString *base = api.baseURL;
        NSString *ws = [base hasPrefix:@"https://"] ? [@"wss://" stringByAppendingString:[base substringFromIndex:8]]
                                                    : [@"ws://" stringByAppendingString:[base substringFromIndex:MIN(base.length, (NSUInteger)7)]];
        NSString *dev = [api.deviceId stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
        NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"%@/socket?deviceId=%@", ws, dev]];
        if (!url.host) { FRKLog(@"remote: bad socket address %@", ws); return nil; }
        return [FRKWebSocketRequest requestWithURL:url
                                           headers:@{@"Authorization": [api authHeaderForToken:api.token deviceId:api.deviceId]}];
    }];
    _client.keepAliveMessage = @"{\"MessageType\":\"KeepAlive\"}";
    _client.onWillConnect = ^{ [me jfPostCapabilities]; };
    _client.onConnect = ^{ FRKLog(@"remote: connected to %@", [JFAPI shared].baseURL); };
    _client.onDisconnect = ^(NSString *reason, NSTimeInterval retryIn) {
        FRKLog(@"remote: disconnected (%@); retrying in %.0fs", reason, retryIn);
    };
    _client.onMessage = ^(NSString *text) { [me jfMessage:text]; };
    _client.keepAliveGuard = ^BOOL{
        // Left the app with the Home button (no Menu pop reached us): let go of the session.
        BOOL inApp = NO;
        @try {
            for (id c in [FRKApplicationStack() controllers]) if ([c isKindOfClass:[FRKScreen class]]) inApp = YES;
        } @catch (NSException *e) { inApp = YES; }
        if (!inApp && ![JFMusic shared].active) {
            FRKLog(@"remote: app no longer on screen; disconnecting");
            [[JFAccounts shared] deactivate];
            return NO;
        }
        return YES;
    };
    [_client start];
}

- (void)stop {
    _session++;
    [_client stop];
    _client = nil;
}

// Tell the server what this client can do. Without SupportsMediaControl the dashboard
// shows the session but offers no controls.
- (void)jfPostCapabilities {
    NSDictionary *caps = @{
        @"PlayableMediaTypes": @[@"Video", @"Audio"],
        @"SupportedCommands": @[@"DisplayMessage", @"SetRepeatMode", @"SetShuffleQueue"],
        @"SupportsMediaControl": @YES,
        @"SupportsPersistentIdentifier": @YES,
    };
    [[JFAPI shared] POST:@"/Sessions/Capabilities/Full" params:nil body:caps done:^(id json, NSError *error) {
        if (error) FRKLog(@"remote: capabilities failed: %@", JFErrorText(error));
    }];
}

// ---- incoming ----
static FRKScreen *JFTopScreen(void) {
    @try {
        id top = [FRKApplicationStack() peekController];
        return [top isKindOfClass:[FRKScreen class]] ? top : nil;
    } @catch (NSException *e) { return nil; }
}

- (void)jfMessage:(NSString *)text {
    NSDictionary *msg = [NSJSONSerialization JSONObjectWithData:[text dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    if (![msg isKindOfClass:[NSDictionary class]]) return;
    NSString *type = JFStr(msg[@"MessageType"]);
    id data = msg[@"Data"];
    if ([type isEqualToString:@"ForceKeepAlive"]) {
        // Data is the server's timeout in seconds; answer well inside it.
        [_client setKeepAliveEvery:[data doubleValue] > 0 ? [data doubleValue] / 2 : 30];
        [_client sendKeepAliveNow];
        return;
    }
    if ([type isEqualToString:@"KeepAlive"]) return;
    NSDictionary *d = [data isKindOfClass:[NSDictionary class]] ? data : @{};
    FRKLog(@"remote: %@ %@", type, d[@"Command"] ?: d[@"Name"] ?: d[@"PlayCommand"] ?: @"");
    @try {
        if ([type isEqualToString:@"Playstate"]) [self jfPlaystate:d];
        else if ([type isEqualToString:@"GeneralCommand"]) [self jfGeneral:d];
        else if ([type isEqualToString:@"Play"]) [self jfPlay:d];
    } @catch (NSException *e) { FRKLog(@"remote: %@ failed: %@", type, e); }
}

- (void)jfPlaystate:(NSDictionary *)d {
    NSString *cmd = JFStr(d[@"Command"]);
    double seek = [d[@"SeekPositionTicks"] doubleValue] / 1e7;
    JFPlayer *p = JFActivePlayer();
    if (p) {
        if ([cmd isEqualToString:@"PlayPause"]) [p jfRemotePause:nil];
        else if ([cmd isEqualToString:@"Pause"]) [p jfRemotePause:@YES];
        else if ([cmd isEqualToString:@"Unpause"]) [p jfRemotePause:@NO];
        else if ([cmd isEqualToString:@"Stop"]) [p jfRemoteStop];
        else if ([cmd isEqualToString:@"Seek"]) [p jfRemoteSeek:seek];
        else if ([cmd isEqualToString:@"Rewind"]) [p jfRemoteSeekBy:-10];
        else if ([cmd isEqualToString:@"FastForward"]) [p jfRemoteSeekBy:10];
        else if ([cmd isEqualToString:@"NextTrack"]) [p jfRemoteNext];
        else if ([cmd isEqualToString:@"PreviousTrack"]) [p jfRemoteSeek:0];
        return;
    }
    JFMusic *m = [JFMusic shared];
    if (!m.active) return;
    if ([cmd isEqualToString:@"PlayPause"]) [m togglePause];
    else if ([cmd isEqualToString:@"Pause"]) { if (!m.paused) [m togglePause]; }
    else if ([cmd isEqualToString:@"Unpause"]) { if (m.paused) [m togglePause]; }
    else if ([cmd isEqualToString:@"Stop"]) [m stop];
    else if ([cmd isEqualToString:@"NextTrack"]) [m next];
    else if ([cmd isEqualToString:@"PreviousTrack"]) [m previous];
    else if ([cmd isEqualToString:@"Seek"]) [m seekTo:seek];
    else if ([cmd isEqualToString:@"Rewind"]) [m seekTo:MAX(0, m.position - 10)];
    else if ([cmd isEqualToString:@"FastForward"]) [m seekTo:m.position + 10];
}

- (void)jfGeneral:(NSDictionary *)d {
    NSString *name = JFStr(d[@"Name"]);
    NSDictionary *args = [d[@"Arguments"] isKindOfClass:[NSDictionary class]] ? d[@"Arguments"] : @{};
    if ([name isEqualToString:@"DisplayMessage"]) {
        NSString *h = JFStr(args[@"Header"]), *t = JFStr(args[@"Text"]);
        NSString *msg = h.length && t.length ? [NSString stringWithFormat:@"%@\n%@", h, t] : (h.length ? h : t);
        if (msg.length) [JFTopScreen() frkToast:msg];
    } else if ([name isEqualToString:@"SetRepeatMode"]) {
        NSString *mode = JFStr(args[@"RepeatMode"]);
        [JFMusic shared].repeat = [mode isEqualToString:@"RepeatAll"] ? JFRepeatAll : [mode isEqualToString:@"RepeatOne"] ? JFRepeatOne : JFRepeatOff;
    } else if ([name isEqualToString:@"SetShuffleQueue"]) {
        [JFMusic shared].shuffle = [JFStr(args[@"ShuffleMode"]) isEqualToString:@"Shuffle"];
    }
}

// "Play on this device" from another client: videos open the player, songs the music queue.
- (void)jfPlay:(NSDictionary *)d {
    NSArray *ids = [d[@"ItemIds"] isKindOfClass:[NSArray class]] ? d[@"ItemIds"] : nil;
    if (!ids.count) return;
    NSString *how = JFStr(d[@"PlayCommand"]);
    if (![how isEqualToString:@"PlayNow"] && ![how isEqualToString:@"PlayShuffle"] && how.length) {
        [JFTopScreen() frkToast:[NSString stringWithFormat:@"“%@” from another device isn't supported here.", how]];
        return;
    }
    double start = [d[@"StartPositionTicks"] doubleValue] / 1e7;
    NSInteger startIndex = [d[@"StartIndex"] integerValue];
    JFAPI *api = [JFAPI shared];
    NSUInteger session = _session;
    [api GET:@"/Items" params:@{@"userId": api.userId ?: @"", @"Ids": [ids componentsJoinedByString:@","],
                                @"Fields": @"Overview,PrimaryImageAspectRatio,ParentId"} done:^(id json, NSError *error) {
        if (session != self->_session) return;
        NSArray *items = [json isKindOfClass:[NSDictionary class]] ? json[@"Items"] : nil;
        if (![items isKindOfClass:[NSArray class]] || !items.count) return;
        // /Items returns them in its own order; keep the order the sender asked for.
        NSMutableDictionary *byId = [NSMutableDictionary dictionary];
        for (NSDictionary *it in items) byId[JFStr(it[@"Id"])] = it;
        NSMutableArray *ordered = [NSMutableArray array];
        for (id i in ids) if (byId[JFStr(i)]) [ordered addObject:byId[JFStr(i)]];
        if (!ordered.count) return;     // none of the requested Ids came back (e.g. Id formatting differs)
        NSDictionary *first = ordered[MIN(MAX(0, startIndex), (NSInteger)ordered.count - 1)];
        FRKScreen *top = JFTopScreen();
        if (!top) return;
        if (JFIsPlayable(first)) {
            JFPlayer *old = JFActivePlayer();
            if (old) [old jfRemoteStop];
            JFPlayer *p = [[JFPlayer alloc] initWithItem:first startSeconds:start audioIndex:nil subtitleIndex:nil];
            dispatch_async(dispatch_get_main_queue(), ^{ [JFTopScreen() frkPush:p]; });
        } else if ([JFItemType(first) isEqualToString:@"Audio"]) {
            [[JFMusic shared] play:ordered index:[ordered indexOfObject:first] shuffle:[how isEqualToString:@"PlayShuffle"]];
            if (![top isKindOfClass:[JFNowPlaying class]])
                [top frkPush:[[JFNowPlaying alloc] initWithItems:nil index:0 shuffle:NO]];
        } else {
            [top frkToast:@"That item can't be played from another device."];
        }
    }];
}

@end
