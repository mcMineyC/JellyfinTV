// Remote control: the Jellyfin dashboard (and any other client) can pause, seek, stop,
// skip and message this Apple TV, as it can a web client.
//
// The server only delivers commands over its WebSocket (/socket), and iOS 8 has no
// WebSocket API, so JFSocket is a small RFC 6455 client on NSStream. Jellyfin 12
// refuses ?api_key= on /socket, so the token goes in the Authorization header,
// which 10.x accepts too.

#import "JF.h"
#include <CommonCrypto/CommonDigest.h>

// ---- WebSocket ---------------------------------------------------------------
@interface JFSocket : NSObject <NSStreamDelegate>
- (instancetype)initWithURL:(NSURL *)url headers:(NSDictionary *)headers;
@property (nonatomic, copy) void (^onOpen)(void);
@property (nonatomic, copy) void (^onText)(NSString *text);
@property (nonatomic, copy) void (^onClose)(NSString *reason);
- (void)open;
- (void)send:(NSString *)text;
- (void)close;
@end

@implementation JFSocket {
    NSURL *_url;
    NSDictionary *_headers;
    NSInputStream *_in;
    NSOutputStream *_out;
    NSMutableData *_rx, *_tx, *_message;
    NSString *_key;
    BOOL _open, _closed, _handshakeSent;
    NSTimer *_connectTimer;
}

- (instancetype)initWithURL:(NSURL *)url headers:(NSDictionary *)headers {
    if ((self = [super init])) {
        _url = url; _headers = headers;
        _rx = [NSMutableData data]; _tx = [NSMutableData data]; _message = [NSMutableData data];
    }
    return self;
}

- (void)open {
    BOOL tls = [_url.scheme isEqualToString:@"wss"];
    NSInteger port = _url.port ? _url.port.integerValue : (tls ? 443 : 80);
    CFReadStreamRef r = NULL; CFWriteStreamRef w = NULL;
    CFStreamCreatePairWithSocketToHost(NULL, (__bridge CFStringRef)_url.host, (UInt32)port, &r, &w);
    if (!r || !w) { if (r) CFRelease(r); if (w) CFRelease(w); [self jfEnd:@"could not create streams"]; return; }
    _in = CFBridgingRelease(r); _out = CFBridgingRelease(w);
    if (tls) {
        [_in setProperty:NSStreamSocketSecurityLevelNegotiatedSSL forKey:NSStreamSocketSecurityLevelKey];
        [_out setProperty:NSStreamSocketSecurityLevelNegotiatedSSL forKey:NSStreamSocketSecurityLevelKey];
    }
    _in.delegate = self; _out.delegate = self;
    [_in scheduleInRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    [_out scheduleInRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    [_in open]; [_out open];
    _connectTimer = [NSTimer scheduledTimerWithTimeInterval:12 target:self selector:@selector(jfConnectTimeout) userInfo:nil repeats:NO];
}

- (void)jfConnectTimeout { if (!_open) [self jfEnd:@"connect timed out"]; }

- (void)jfSendHandshake {
    _handshakeSent = YES;
    uint8_t nonce[16];
    for (int i = 0; i < 16; i++) nonce[i] = (uint8_t)arc4random_uniform(256);
    _key = [[NSData dataWithBytes:nonce length:16] base64EncodedStringWithOptions:0];
    NSString *path = _url.path.length ? _url.path : @"/";
    if (_url.query.length) path = [path stringByAppendingFormat:@"?%@", _url.query];
    NSString *host = _url.port ? [NSString stringWithFormat:@"%@:%@", _url.host, _url.port] : _url.host;
    NSMutableString *req = [NSMutableString stringWithFormat:
        @"GET %@ HTTP/1.1\r\nHost: %@\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
        @"Sec-WebSocket-Key: %@\r\nSec-WebSocket-Version: 13\r\n", path, host, _key];
    [_headers enumerateKeysAndObjectsUsingBlock:^(id k, id v, BOOL *stop) { [req appendFormat:@"%@: %@\r\n", k, v]; }];
    [req appendString:@"\r\n"];
    [_tx appendData:[req dataUsingEncoding:NSUTF8StringEncoding]];
    [self jfFlush];
}

- (void)jfFlush {
    while (_tx.length && _out.hasSpaceAvailable) {
        NSInteger n = [_out write:_tx.bytes maxLength:_tx.length];
        if (n <= 0) break;
        [_tx replaceBytesInRange:NSMakeRange(0, n) withBytes:NULL length:0];
    }
}

- (void)jfFrame:(uint8_t)opcode payload:(NSData *)payload {
    if (_closed) return;
    NSMutableData *f = [NSMutableData data];
    uint8_t b0 = 0x80 | opcode;
    [f appendBytes:&b0 length:1];
    NSUInteger n = payload.length;
    if (n < 126) { uint8_t b = 0x80 | (uint8_t)n; [f appendBytes:&b length:1]; }
    else if (n <= 0xffff) { uint8_t b[3] = { 0x80 | 126, (uint8_t)(n >> 8), (uint8_t)n }; [f appendBytes:b length:3]; }
    else {
        uint8_t b[9] = { 0x80 | 127 };
        for (int i = 0; i < 8; i++) b[8 - i] = (uint8_t)((unsigned long long)n >> (8 * i));
        [f appendBytes:b length:9];
    }
    uint8_t mask[4];
    for (int i = 0; i < 4; i++) mask[i] = (uint8_t)arc4random_uniform(256);
    [f appendBytes:mask length:4];
    const uint8_t *p = payload.bytes;
    NSMutableData *masked = [NSMutableData dataWithLength:n];
    uint8_t *m = masked.mutableBytes;
    for (NSUInteger i = 0; i < n; i++) m[i] = p[i] ^ mask[i % 4];
    [f appendData:masked];
    [_tx appendData:f];
    [self jfFlush];
}

- (void)send:(NSString *)text {
    if (!_open) return;
    [self jfFrame:0x1 payload:[text dataUsingEncoding:NSUTF8StringEncoding]];
}

- (void)close {
    if (_closed) return;
    if (_open) [self jfFrame:0x8 payload:[NSData data]];
    self.onClose = nil;          // closed on purpose: no reconnect
    [self jfEnd:@"closed"];
}

- (void)jfEnd:(NSString *)reason {
    if (_closed) return;
    _closed = YES; _open = NO;
    [_connectTimer invalidate]; _connectTimer = nil;
    for (NSStream *s in @[_in ?: [NSNull null], _out ?: [NSNull null]]) {
        if ((id)s == [NSNull null]) continue;
        s.delegate = nil;
        [s removeFromRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
        [s close];
    }
    _in = nil; _out = nil;
    void (^cb)(NSString *) = self.onClose;
    self.onClose = nil;
    if (cb) cb(reason);
}

- (BOOL)jfHandshakeReply {
    const char *sep = "\r\n\r\n";
    NSRange r = [_rx rangeOfData:[NSData dataWithBytes:sep length:4] options:0 range:NSMakeRange(0, _rx.length)];
    if (r.location == NSNotFound) return NO;
    NSString *head = [[NSString alloc] initWithData:[_rx subdataWithRange:NSMakeRange(0, r.location)] encoding:NSUTF8StringEncoding];
    [_rx replaceBytesInRange:NSMakeRange(0, NSMaxRange(r)) withBytes:NULL length:0];
    NSArray *lines = [head componentsSeparatedByString:@"\r\n"];
    if (![lines.firstObject hasPrefix:@"HTTP/1.1 101"]) { [self jfEnd:lines.firstObject ?: @"bad reply"]; return NO; }
    // Sec-WebSocket-Accept = base64(SHA1(key + GUID)).
    NSString *expect;
    {
        NSData *in = [[_key stringByAppendingString:@"258EAFA5-E914-47DA-95CA-C5AB0DC85B11"] dataUsingEncoding:NSUTF8StringEncoding];
        unsigned char md[CC_SHA1_DIGEST_LENGTH];
        CC_SHA1(in.bytes, (CC_LONG)in.length, md);
        expect = [[NSData dataWithBytes:md length:sizeof(md)] base64EncodedStringWithOptions:0];
    }
    BOOL ok = NO;
    for (NSString *l in lines) {
        NSRange c = [l rangeOfString:@":"];
        if (c.location == NSNotFound) continue;
        if ([[[l substringToIndex:c.location] lowercaseString] isEqualToString:@"sec-websocket-accept"])
            ok = [[[l substringFromIndex:c.location + 1] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]] isEqualToString:expect];
    }
    if (!ok) { [self jfEnd:@"bad Sec-WebSocket-Accept"]; return NO; }
    _open = YES;
    [_connectTimer invalidate]; _connectTimer = nil;
    if (self.onOpen) self.onOpen();
    return YES;
}

- (void)jfParse {
    while (!_closed && _rx.length >= 2) {
        const uint8_t *b = _rx.bytes;
        BOOL fin = b[0] & 0x80, masked = b[1] & 0x80;
        uint8_t op = b[0] & 0x0f;
        unsigned long long n = b[1] & 0x7f;
        NSUInteger at = 2;
        if (n == 126) { if (_rx.length < 4) return; n = ((NSUInteger)b[2] << 8) | b[3]; at = 4; }
        else if (n == 127) {
            if (_rx.length < 10) return;
            n = 0; for (int i = 0; i < 8; i++) n = (n << 8) | b[2 + i];
            at = 10;
        }
        if (n > 4 * 1024 * 1024) { [self jfEnd:@"frame too large"]; return; }
        NSUInteger maskAt = at;
        if (masked) at += 4;
        if (_rx.length < at + n) return;
        NSMutableData *payload = [[_rx subdataWithRange:NSMakeRange(at, (NSUInteger)n)] mutableCopy];
        if (masked) {
            uint8_t *p = payload.mutableBytes;
            for (NSUInteger i = 0; i < n; i++) p[i] ^= b[maskAt + i % 4];
        }
        [_rx replaceBytesInRange:NSMakeRange(0, at + (NSUInteger)n) withBytes:NULL length:0];
        switch (op) {
            case 0x0: case 0x1: case 0x2:
                if (op != 0x0) [_message setLength:0];
                [_message appendData:payload];
                if (fin && (op == 0x1 || op == 0x0)) {
                    NSString *text = [[NSString alloc] initWithData:_message encoding:NSUTF8StringEncoding];
                    [_message setLength:0];
                    if (text && self.onText) self.onText(text);
                }
                break;
            case 0x8: [self jfFrame:0x8 payload:[NSData data]]; [self jfEnd:@"server closed"]; return;
            case 0x9: [self jfFrame:0xA payload:payload]; break;
            default: break;
        }
    }
}

- (void)stream:(NSStream *)s handleEvent:(NSStreamEvent)ev {
    switch (ev) {
        case NSStreamEventHasSpaceAvailable:
            if (!_handshakeSent) [self jfSendHandshake]; else [self jfFlush];
            break;
        case NSStreamEventHasBytesAvailable: {
            uint8_t buf[8192];
            while (_in.hasBytesAvailable) {
                NSInteger n = [_in read:buf maxLength:sizeof(buf)];
                if (n <= 0) break;
                [_rx appendBytes:buf length:n];
            }
            if (!_open && ![self jfHandshakeReply]) break;
            [self jfParse];
            break;
        }
        case NSStreamEventErrorOccurred: [self jfEnd:s.streamError.localizedDescription ?: @"stream error"]; break;
        case NSStreamEventEndEncountered: [self jfEnd:@"connection ended"]; break;
        default: break;
    }
}

- (void)dealloc { _in.delegate = nil; _out.delegate = nil; [_in close]; [_out close]; [_connectTimer invalidate]; }

@end

// ---- remote control ----------------------------------------------------------
@implementation JFRemote {
    JFSocket *_socket;
    NSUInteger _gen;
    NSTimer *_keepAlive;
    NSTimeInterval _keepAliveEvery;
    NSTimeInterval _backoff;
    BOOL _wanted;
}

+ (JFRemote *)shared {
    static JFRemote *r; static dispatch_once_t once;
    dispatch_once(&once, ^{ r = [[JFRemote alloc] init]; });
    return r;
}

- (BOOL)connected { return _socket != nil && _keepAlive != nil; }

- (void)start {
    [self stop];
    JFAPI *api = [JFAPI shared];
    if (!api.signedIn) return;
    _wanted = YES;
    _backoff = 2;
    [self jfConnect];
}

- (void)stop {
    _wanted = NO;
    _gen++;
    [_keepAlive invalidate]; _keepAlive = nil;
    [_socket close]; _socket = nil;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(jfConnect) object:nil];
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
        if (error) JFLog(@"remote: capabilities failed: %@", JFErrorText(error));
    }];
}

- (void)jfConnect {
    if (!_wanted) return;
    JFAPI *api = [JFAPI shared];
    if (!api.signedIn) return;
    NSUInteger gen = ++_gen;
    [self jfPostCapabilities];
    NSString *base = api.baseURL;
    NSString *ws = [base hasPrefix:@"https://"] ? [@"wss://" stringByAppendingString:[base substringFromIndex:8]]
                                                : [@"ws://" stringByAppendingString:[base substringFromIndex:MIN(base.length, (NSUInteger)7)]];
    NSString *dev = [api.deviceId stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"%@/socket?deviceId=%@", ws, dev]];
    if (!url.host) { JFLog(@"remote: bad socket address %@", ws); return; }
    JFSocket *s = [[JFSocket alloc] initWithURL:url headers:@{@"Authorization": [api authHeaderForToken:api.token deviceId:api.deviceId]}];
    __weak JFRemote *me = self;
    s.onOpen = ^{
        JFRemote *r = me; if (!r || gen != r->_gen) return;
        JFLog(@"remote: connected to %@", url.host);
        r->_backoff = 2;
        [r jfStartKeepAlive:30];
    };
    s.onText = ^(NSString *text) { JFRemote *r = me; if (r && gen == r->_gen) [r jfMessage:text]; };
    s.onClose = ^(NSString *reason) {
        JFRemote *r = me; if (!r || gen != r->_gen) return;
        JFLog(@"remote: disconnected (%@); retrying in %.0fs", reason, r->_backoff);
        [r->_keepAlive invalidate]; r->_keepAlive = nil;
        r->_socket = nil;
        [r performSelector:@selector(jfConnect) withObject:nil afterDelay:r->_backoff];
        r->_backoff = MIN(60, r->_backoff * 2);
    };
    _socket = s;
    [s open];
}

- (void)jfStartKeepAlive:(NSTimeInterval)every {
    _keepAliveEvery = MAX(5, every);
    [_keepAlive invalidate];
    _keepAlive = [NSTimer scheduledTimerWithTimeInterval:_keepAliveEvery target:self selector:@selector(jfKeepAlive) userInfo:nil repeats:YES];
}

- (void)jfKeepAlive {
    // Left the app with the Home button (no Menu pop reached us): let go of the session.
    BOOL inApp = NO;
    @try {
        id stack = [[BRC(BRApplicationStackManager) performSelector:@selector(singleton)] performSelector:@selector(stack)];
        for (id c in [stack controllers]) if ([c isKindOfClass:[JFScreen class]]) inApp = YES;
    } @catch (NSException *e) { inApp = YES; }
    if (!inApp && ![JFMusic shared].active) { JFLog(@"remote: app no longer on screen; disconnecting"); [[JFAccounts shared] deactivate]; return; }
    [_socket send:@"{\"MessageType\":\"KeepAlive\"}"];
}

// ---- incoming ----
static JFScreen *JFTopScreen(void) {
    @try {
        id stack = [[BRC(BRApplicationStackManager) performSelector:@selector(singleton)] performSelector:@selector(stack)];
        id top = [stack peekController];
        return [top isKindOfClass:[JFScreen class]] ? top : nil;
    } @catch (NSException *e) { return nil; }
}

- (void)jfMessage:(NSString *)text {
    NSDictionary *msg = [NSJSONSerialization JSONObjectWithData:[text dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    if (![msg isKindOfClass:[NSDictionary class]]) return;
    NSString *type = JFStr(msg[@"MessageType"]);
    id data = msg[@"Data"];
    if ([type isEqualToString:@"ForceKeepAlive"]) {
        // Data is the server's timeout in seconds; answer well inside it.
        [self jfStartKeepAlive:[data doubleValue] > 0 ? [data doubleValue] / 2 : 30];
        [self jfKeepAlive];
        return;
    }
    if ([type isEqualToString:@"KeepAlive"]) return;
    NSDictionary *d = [data isKindOfClass:[NSDictionary class]] ? data : @{};
    JFLog(@"remote: %@ %@", type, d[@"Command"] ?: d[@"Name"] ?: d[@"PlayCommand"] ?: @"");
    @try {
        if ([type isEqualToString:@"Playstate"]) [self jfPlaystate:d];
        else if ([type isEqualToString:@"GeneralCommand"]) [self jfGeneral:d];
        else if ([type isEqualToString:@"Play"]) [self jfPlay:d];
    } @catch (NSException *e) { JFLog(@"remote: %@ failed: %@", type, e); }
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
        if (msg.length) [JFTopScreen() jfToast:msg];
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
        [JFTopScreen() jfToast:[NSString stringWithFormat:@"“%@” from another device isn't supported here.", how]];
        return;
    }
    double start = [d[@"StartPositionTicks"] doubleValue] / 1e7;
    NSInteger startIndex = [d[@"StartIndex"] integerValue];
    JFAPI *api = [JFAPI shared];
    NSUInteger gen = _gen;
    [api GET:@"/Items" params:@{@"userId": api.userId ?: @"", @"Ids": [ids componentsJoinedByString:@","],
                                @"Fields": @"Overview,PrimaryImageAspectRatio,ParentId"} done:^(id json, NSError *error) {
        if (gen != self->_gen) return;
        NSArray *items = [json isKindOfClass:[NSDictionary class]] ? json[@"Items"] : nil;
        if (![items isKindOfClass:[NSArray class]] || !items.count) return;
        // /Items returns them in its own order; keep the order the sender asked for.
        NSMutableDictionary *byId = [NSMutableDictionary dictionary];
        for (NSDictionary *it in items) byId[JFStr(it[@"Id"])] = it;
        NSMutableArray *ordered = [NSMutableArray array];
        for (id i in ids) if (byId[JFStr(i)]) [ordered addObject:byId[JFStr(i)]];
        NSDictionary *first = ordered[MIN(MAX(0, startIndex), (NSInteger)ordered.count - 1)];
        JFScreen *top = JFTopScreen();
        if (!top) return;
        if (JFIsPlayable(first)) {
            JFPlayer *old = JFActivePlayer();
            if (old) [old jfRemoteStop];
            JFPlayer *p = [[JFPlayer alloc] initWithItem:first startSeconds:start audioIndex:nil subtitleIndex:nil];
            dispatch_async(dispatch_get_main_queue(), ^{ [JFTopScreen() jfPush:p]; });
        } else if ([JFItemType(first) isEqualToString:@"Audio"]) {
            [[JFMusic shared] play:ordered index:[ordered indexOfObject:first] shuffle:[how isEqualToString:@"PlayShuffle"]];
            if (![top isKindOfClass:[JFNowPlaying class]])
                [top jfPush:[[JFNowPlaying alloc] initWithItems:nil index:0 shuffle:NO]];
        } else {
            [top jfToast:@"That item can't be played from another device."];
        }
    }];
}

@end
