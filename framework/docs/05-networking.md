# 05 Networking

Header: `Net/FRKNet.h`.

## FRKHTTPClient

JSON over HTTP. The completion always runs on the main queue.

```objc
FRKHTTPClient *http = [[FRKHTTPClient alloc] init];
http.errorDomain = @"MyHTTP";            // status errors: this domain, code = HTTP status
NSString *url = [FRKHTTPClient urlWithBase:@"http://host:8096" path:@"/Items"
                                    params:@{@"Limit": @20}];
[http request:@"GET" url:url headers:@{@"X-Token": token} body:nil timeout:0
         done:^(id json, NSError *error) { ... }];
```

- Body: a JSON-serialisable object or nil; response: parsed JSON or nil.
- `timeout` 0 uses `defaultTimeout` (20 s).
- Non-2xx responses become `NSError` in `errorDomain`. JellyfinTV sets `JFHTTP`, so its existing 401
  checks keep working.
- Ephemeral session, no URL cache, 4 connections per host.
- `+urlWithBase:path:params:` percent-encodes every value; `+encode:` is available on its own.

## FRKWebSocket

RFC 6455 over NSStream (iOS 8 has no WebSocket API): `ws://` and `wss://`, masked text frames out,
text/ping/close in, fragmented messages joined. Runs on the main run loop; handlers are called on the
main thread. `onClose` is not called after `-close`.

## FRKWebSocketClient

Keeps a socket open: reconnects with exponential backoff (`minBackoff` 2 s, `maxBackoff` 60 s) and
sends keep-alives (`keepAliveInterval` 30 s, 0 = none).

```objc
FRKWebSocketClient *ws = [[FRKWebSocketClient alloc] initWithBuilder:^FRKWebSocketRequest *{
    return [FRKWebSocketRequest requestWithURL:url headers:nil];   // nil = give up, client stops
}];
ws.onMessage = ^(NSString *text) { ... };
ws.keepAliveMessage = @"{\"MessageType\":\"KeepAlive\"}";
[ws start];
```

The builder runs for every attempt, so tokens and addresses can change between reconnects.
`keepAliveGuard` is asked on each tick; return NO to skip it.

## FRKDiscovery

UDP broadcast: sends `message` to the broadcast address on `port` for `rounds` rounds (1 s receive
window each) on a background queue, and calls `found` on the main queue for every reply datagram.
