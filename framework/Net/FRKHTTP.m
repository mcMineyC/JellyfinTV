// JSON-over-HTTP client and UDP broadcast discovery.

#import "FRKit.h"
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <unistd.h>

@implementation FRKHTTPClient {
    NSURLSession *_session;
}

- (instancetype)init {
    if ((self = [super init])) {
        NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        cfg.timeoutIntervalForRequest = 20;
        cfg.HTTPMaximumConnectionsPerHost = 4;
        cfg.URLCache = nil;
        _session = [NSURLSession sessionWithConfiguration:cfg];
        _errorDomain = @"FRKHTTP";
        _defaultTimeout = 20;
    }
    return self;
}

+ (NSString *)encode:(id)v {
    static NSCharacterSet *allowed; static dispatch_once_t once;
    dispatch_once(&once, ^{
        allowed = [NSCharacterSet characterSetWithCharactersInString:
                   @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"];
    });
    NSString *s = [v isKindOfClass:[NSString class]] ? v : ([v respondsToSelector:@selector(stringValue)] ? [v stringValue] : @"");
    return [s stringByAddingPercentEncodingWithAllowedCharacters:allowed];
}

+ (NSString *)urlWithBase:(NSString *)base path:(NSString *)path params:(NSDictionary *)params {
    NSMutableString *u = [NSMutableString stringWithFormat:@"%@%@", base ?: @"", path ?: @""];
    __block BOOL first = [path rangeOfString:@"?"].location == NSNotFound;
    [params enumerateKeysAndObjectsUsingBlock:^(id k, id v, BOOL *stop) {
        [u appendFormat:@"%@%@=%@", first ? @"?" : @"&", [self encode:k], [self encode:v]];
        first = NO;
    }];
    return u;
}

- (void)request:(NSString *)method url:(NSString *)urlString headers:(NSDictionary *)headers body:(id)body
        timeout:(NSTimeInterval)timeout done:(FRKHTTPDone)done {
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) {
        if (done) done(nil, [NSError errorWithDomain:@"FRK" code:1 userInfo:@{NSLocalizedDescriptionKey: @"Invalid address"}]);
        return;
    }
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = method;
    req.timeoutInterval = timeout > 0 ? timeout : _defaultTimeout;
    [headers enumerateKeysAndObjectsUsingBlock:^(id k, id v, BOOL *stop) { [req setValue:v forHTTPHeaderField:k]; }];
    if (![req valueForHTTPHeaderField:@"Accept"]) [req setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    if (body) {
        req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:NULL];
        [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    }
    NSString *domain = _errorDomain;
    [[_session dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        id json = nil;
        NSInteger status = [(NSHTTPURLResponse *)resp statusCode];
        if (!err && (status < 200 || status >= 300)) {
            err = [NSError errorWithDomain:domain code:status userInfo:nil];
            FRKLog(@"HTTP %ld %@ %@", (long)status, method, url.path);
        } else if (err) {
            FRKLog(@"net error %@ %@: %@", method, url.path, err.localizedDescription);
        } else if (data.length) {
            json = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
        }
        if (done) dispatch_async(dispatch_get_main_queue(), ^{ done(json, err); });
    }] resume];
}

@end

@implementation FRKDiscovery

+ (void)broadcast:(NSString *)message port:(uint16_t)port rounds:(int)rounds found:(void (^)(NSData *))found {
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        int s = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
        if (s < 0) return;
        int yes = 1;
        setsockopt(s, SOL_SOCKET, SO_BROADCAST, &yes, sizeof(yes));
        struct timeval tv = { .tv_sec = 1, .tv_usec = 0 };
        setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
        struct sockaddr_in to = { 0 };
        to.sin_len = sizeof(to); to.sin_family = AF_INET; to.sin_port = htons(port);
        to.sin_addr.s_addr = INADDR_BROADCAST;
        const char *msg = message.UTF8String;
        for (int round = 0; round < rounds; round++) {
            sendto(s, msg, strlen(msg), 0, (struct sockaddr *)&to, sizeof(to));
            for (;;) {
                char buf[2048];
                ssize_t n = recv(s, buf, sizeof(buf), 0);
                if (n <= 0) break;
                NSData *reply = [NSData dataWithBytes:buf length:n];
                dispatch_async(dispatch_get_main_queue(), ^{ found(reply); });
            }
        }
        close(s);
    });
}

@end
