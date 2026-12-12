// FRKit networking: JSON HTTP client, WebSocket (RFC 6455 over NSStream; iOS 8 has none),
// a reconnecting WebSocket client, and UDP broadcast discovery.
// See docs/05-networking.md.

#import <Foundation/Foundation.h>

// ---- HTTP --------------------------------------------------------------------
typedef void (^FRKHTTPDone)(id json, NSError *error);   // always on the main queue

@interface FRKHTTPClient : NSObject
- (instancetype)init;
// Status errors have this domain and code = HTTP status. Default @"FRKHTTP".
@property (nonatomic, copy) NSString *errorDomain;
@property (nonatomic) NSTimeInterval defaultTimeout;     // 20
// Body: a JSON-serialisable object or nil. Response: parsed JSON or nil.
- (void)request:(NSString *)method url:(NSString *)url headers:(NSDictionary *)headers body:(id)body
        timeout:(NSTimeInterval)timeout done:(FRKHTTPDone)done;
// base + path + "?a=b&c=d", every value percent-encoded.
+ (NSString *)urlWithBase:(NSString *)base path:(NSString *)path params:(NSDictionary *)params;
+ (NSString *)encode:(id)value;
@end

// ---- WebSocket ---------------------------------------------------------------
// ws:// and wss://, masked text frames out, text/ping/close in, fragmented messages joined.
// Runs on the main run loop. Handlers are called on the main thread.
@interface FRKWebSocket : NSObject
- (instancetype)initWithURL:(NSURL *)url headers:(NSDictionary *)headers;
@property (nonatomic, copy) void (^onOpen)(void);
@property (nonatomic, copy) void (^onText)(NSString *text);
@property (nonatomic, copy) void (^onClose)(NSString *reason);   // not called after -close
- (void)open;
- (void)send:(NSString *)text;
- (void)close;
@end

@interface FRKWebSocketRequest : NSObject
@property (nonatomic, strong) NSURL *url;
@property (nonatomic, copy) NSDictionary *headers;
+ (instancetype)requestWithURL:(NSURL *)url headers:(NSDictionary *)headers;
@end

// Keeps a socket open: reconnects with exponential backoff, sends keep-alives.
@interface FRKWebSocketClient : NSObject
// `builder` runs for every connection attempt; return nil to give up (the client stops).
- (instancetype)initWithBuilder:(FRKWebSocketRequest *(^)(void))builder;
@property (nonatomic, copy) void (^onWillConnect)(void);                       // before each attempt
@property (nonatomic, copy) void (^onConnect)(void);
@property (nonatomic, copy) void (^onMessage)(NSString *text);
@property (nonatomic, copy) void (^onDisconnect)(NSString *reason, NSTimeInterval retryIn);
// Each keep-alive tick asks first; return NO to skip sending (the block may stop the client).
@property (nonatomic, copy) BOOL (^keepAliveGuard)(void);
@property (nonatomic, copy) NSString *keepAliveMessage;                        // sent on every tick
@property (nonatomic) NSTimeInterval keepAliveInterval;                        // seconds once open; 30 default, 0 = none
@property (nonatomic) NSTimeInterval minBackoff, maxBackoff;                   // 2 and 60
@property (nonatomic, readonly) BOOL connected;                                // open and keep-alive running
- (void)start;                                                                 // restarts if running
- (void)stop;
- (void)send:(NSString *)text;
- (void)setKeepAliveEvery:(NSTimeInterval)seconds;                             // reschedule while running (min 5 s)
- (void)sendKeepAliveNow;
@end

// ---- UDP broadcast discovery ---------------------------------------------------
@interface FRKDiscovery : NSObject
// Sends `message` as a broadcast on `port` for `rounds` rounds (1 s receive window each) on a
// background queue; calls `found` on the main queue for every reply datagram.
+ (void)broadcast:(NSString *)message port:(uint16_t)port rounds:(int)rounds found:(void (^)(NSData *reply))found;
@end
