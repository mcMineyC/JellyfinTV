// Minimal RFC 6455 WebSocket client on NSStream (iOS 8 has no WebSocket API;
// NSURLSessionWebSocketTask is iOS 13+). ws:// and wss://, masked text frames out,
// text/ping/close in, fragmented messages joined.

#import "FRKit.h"
#include <CommonCrypto/CommonDigest.h>

@implementation FRKWebSocketRequest
+ (instancetype)requestWithURL:(NSURL *)url headers:(NSDictionary *)headers {
    FRKWebSocketRequest *r = [[FRKWebSocketRequest alloc] init];
    r.url = url; r.headers = headers;
    return r;
}
@end

@interface FRKWebSocket () <NSStreamDelegate>
@end

@implementation FRKWebSocket {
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
    if (!r || !w) { if (r) CFRelease(r); if (w) CFRelease(w); [self frkEnd:@"could not create streams"]; return; }
    _in = CFBridgingRelease(r); _out = CFBridgingRelease(w);
    if (tls) {
        [_in setProperty:NSStreamSocketSecurityLevelNegotiatedSSL forKey:NSStreamSocketSecurityLevelKey];
        [_out setProperty:NSStreamSocketSecurityLevelNegotiatedSSL forKey:NSStreamSocketSecurityLevelKey];
    }
    _in.delegate = self; _out.delegate = self;
    [_in scheduleInRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    [_out scheduleInRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    [_in open]; [_out open];
    _connectTimer = [NSTimer scheduledTimerWithTimeInterval:12 target:self selector:@selector(frkConnectTimeout) userInfo:nil repeats:NO];
}

- (void)frkConnectTimeout { if (!_open) [self frkEnd:@"connect timed out"]; }

- (void)frkSendHandshake {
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
    [self frkFlush];
}

- (void)frkFlush {
    while (_tx.length && _out.hasSpaceAvailable) {
        NSInteger n = [_out write:_tx.bytes maxLength:_tx.length];
        if (n <= 0) break;
        [_tx replaceBytesInRange:NSMakeRange(0, n) withBytes:NULL length:0];
    }
}

- (void)frkFrame:(uint8_t)opcode payload:(NSData *)payload {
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
    [self frkFlush];
}

- (void)send:(NSString *)text {
    if (!_open) return;
    [self frkFrame:0x1 payload:[text dataUsingEncoding:NSUTF8StringEncoding]];
}

- (void)close {
    if (_closed) return;
    if (_open) [self frkFrame:0x8 payload:[NSData data]];
    self.onClose = nil;          // closed on purpose: no reconnect
    [self frkEnd:@"closed"];
}

- (void)frkEnd:(NSString *)reason {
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

- (BOOL)frkHandshakeReply {
    const char *sep = "\r\n\r\n";
    NSRange r = [_rx rangeOfData:[NSData dataWithBytes:sep length:4] options:0 range:NSMakeRange(0, _rx.length)];
    if (r.location == NSNotFound) return NO;
    NSString *head = [[NSString alloc] initWithData:[_rx subdataWithRange:NSMakeRange(0, r.location)] encoding:NSUTF8StringEncoding];
    [_rx replaceBytesInRange:NSMakeRange(0, NSMaxRange(r)) withBytes:NULL length:0];
    NSArray *lines = [head componentsSeparatedByString:@"\r\n"];
    if (![lines.firstObject hasPrefix:@"HTTP/1.1 101"]) { [self frkEnd:lines.firstObject ?: @"bad reply"]; return NO; }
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
    if (!ok) { [self frkEnd:@"bad Sec-WebSocket-Accept"]; return NO; }
    _open = YES;
    [_connectTimer invalidate]; _connectTimer = nil;
    if (self.onOpen) self.onOpen();
    return YES;
}

- (void)frkParse {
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
        if (n > 4 * 1024 * 1024) { [self frkEnd:@"frame too large"]; return; }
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
            case 0x8: [self frkFrame:0x8 payload:[NSData data]]; [self frkEnd:@"server closed"]; return;
            case 0x9: [self frkFrame:0xA payload:payload]; break;
            default: break;
        }
    }
}

- (void)stream:(NSStream *)s handleEvent:(NSStreamEvent)ev {
    switch (ev) {
        case NSStreamEventHasSpaceAvailable:
            if (!_handshakeSent) [self frkSendHandshake]; else [self frkFlush];
            break;
        case NSStreamEventHasBytesAvailable: {
            uint8_t buf[8192];
            while (_in.hasBytesAvailable) {
                NSInteger n = [_in read:buf maxLength:sizeof(buf)];
                if (n <= 0) break;
                [_rx appendBytes:buf length:n];
            }
            if (!_open && ![self frkHandshakeReply]) break;
            [self frkParse];
            break;
        }
        case NSStreamEventErrorOccurred: [self frkEnd:s.streamError.localizedDescription ?: @"stream error"]; break;
        case NSStreamEventEndEncountered: [self frkEnd:@"connection ended"]; break;
        default: break;
    }
}

- (void)dealloc { _in.delegate = nil; _out.delegate = nil; [_in close]; [_out close]; [_connectTimer invalidate]; }

@end
