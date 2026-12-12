// A WebSocket that stays connected: rebuilds the request on every attempt, reconnects with
// exponential backoff, sends keep-alives, and ignores callbacks from stale sockets.

#import "FRKit.h"

@implementation FRKWebSocketClient {
    FRKWebSocketRequest *(^_builder)(void);
    FRKWebSocket *_socket;
    NSUInteger _gen;
    NSTimer *_keepAliveTimer;
    NSTimeInterval _backoff;
    BOOL _wanted, _open;
}

- (instancetype)initWithBuilder:(FRKWebSocketRequest *(^)(void))builder {
    if ((self = [super init])) {
        _builder = [builder copy];
        _keepAliveInterval = 30;
        _minBackoff = 2; _maxBackoff = 60;
    }
    return self;
}

- (BOOL)connected { return _open; }

- (void)start {
    [self stop];
    _wanted = YES;
    _backoff = _minBackoff;
    [self frkConnect];
}

- (void)stop {
    _wanted = NO; _open = NO;
    _gen++;
    [_keepAliveTimer invalidate]; _keepAliveTimer = nil;
    [_socket close]; _socket = nil;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(frkConnect) object:nil];
}

- (void)send:(NSString *)text { [_socket send:text]; }

- (void)frkConnect {
    if (!_wanted) return;
    NSUInteger gen = ++_gen;
    if (_onWillConnect) _onWillConnect();
    FRKWebSocketRequest *req = _builder ? _builder() : nil;
    if (!req.url.host) {
        if (req) FRKLog(@"websocket: bad address %@", req.url);
        _wanted = NO;
        return;
    }
    FRKWebSocket *s = [[FRKWebSocket alloc] initWithURL:req.url headers:req.headers];
    __weak FRKWebSocketClient *me = self;
    s.onOpen = ^{
        FRKWebSocketClient *c = me; if (!c || gen != c->_gen) return;
        c->_open = YES;
        c->_backoff = c->_minBackoff;
        if (c->_keepAliveInterval > 0) [c setKeepAliveEvery:c->_keepAliveInterval];
        if (c->_onConnect) c->_onConnect();
    };
    s.onText = ^(NSString *text) {
        FRKWebSocketClient *c = me; if (!c || gen != c->_gen) return;
        if (c->_onMessage) c->_onMessage(text);
    };
    s.onClose = ^(NSString *reason) {
        FRKWebSocketClient *c = me; if (!c || gen != c->_gen) return;
        NSTimeInterval retry = c->_backoff;
        c->_open = NO;
        [c->_keepAliveTimer invalidate]; c->_keepAliveTimer = nil;
        c->_socket = nil;
        if (c->_onDisconnect) c->_onDisconnect(reason, retry);
        [c performSelector:@selector(frkConnect) withObject:nil afterDelay:retry];
        c->_backoff = MIN(c->_maxBackoff, c->_backoff * 2);
    };
    _socket = s;
    [s open];
}

- (void)setKeepAliveEvery:(NSTimeInterval)seconds {
    _keepAliveInterval = MAX(5, seconds);
    [_keepAliveTimer invalidate];
    _keepAliveTimer = nil;
    if (!_open) return;
    _keepAliveTimer = [NSTimer scheduledTimerWithTimeInterval:_keepAliveInterval target:self
                                                     selector:@selector(sendKeepAliveNow) userInfo:nil repeats:YES];
}

- (void)sendKeepAliveNow {
    if (_keepAliveGuard && !_keepAliveGuard()) return;
    if (_keepAliveMessage.length) [_socket send:_keepAliveMessage];
}

- (void)dealloc { [_keepAliveTimer invalidate]; [NSObject cancelPreviousPerformRequestsWithTarget:self]; }

@end
