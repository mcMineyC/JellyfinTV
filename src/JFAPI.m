// Jellyfin HTTP client, persisted session/settings, server discovery, device profile.

#import "JF.h"
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <unistd.h>
#include <fcntl.h>

#define JF_PREFS @"/var/mobile/Library/Preferences/org.jellyfin.atv3.plist"

NSString *JFStr(id v) {
    if ([v isKindOfClass:[NSString class]]) return v;
    if ([v respondsToSelector:@selector(stringValue)]) return [v stringValue];
    return @"";
}

NSString *JFErrorText(NSError *e) {
    if (!e) return @"Unknown error";
    if ([e.domain isEqualToString:@"JFHTTP"]) {
        if (e.code == 401) return @"Not authorized. Check your username and password.";
        return [NSString stringWithFormat:@"The server returned an error (%ld).", (long)e.code];
    }
    return e.localizedDescription ?: @"Network error";
}

static NSString *JFEnc(id v) {
    static NSCharacterSet *allowed; static dispatch_once_t once;
    dispatch_once(&once, ^{
        allowed = [NSCharacterSet characterSetWithCharactersInString:
                   @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"];
    });
    return [JFStr(v) stringByAddingPercentEncodingWithAllowedCharacters:allowed];
}

@implementation JFAPI {
    NSURLSession *_session;
}

+ (JFAPI *)shared {
    static JFAPI *api; static dispatch_once_t once;
    dispatch_once(&once, ^{ api = [[JFAPI alloc] init]; });
    return api;
}

- (instancetype)init {
    if ((self = [super init])) {
        NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        cfg.timeoutIntervalForRequest = 20;
        cfg.HTTPMaximumConnectionsPerHost = 4;
        cfg.URLCache = nil;
        _session = [NSURLSession sessionWithConfiguration:cfg];

        // The session itself is no longer kept here: JFAccounts owns the profiles and
        // fills the session in. Old single-account fields are left for its migration.
        NSDictionary *p = [NSDictionary dictionaryWithContentsOfFile:JF_PREFS] ?: @{};
        _legacyDeviceId = p[@"deviceId"];
        if (!_legacyDeviceId.length) _legacyDeviceId = [[[NSUUID UUID] UUIDString] lowercaseString];
        _deviceId = _legacyDeviceId;
        _maxBitrate = [p[@"maxBitrate"] integerValue] ?: 20000000;
        _surround = p[@"surround"] ? [p[@"surround"] boolValue] : NO;
        _directPlay = p[@"directPlay"] ? [p[@"directPlay"] boolValue] : YES;
        if (!p[@"deviceId"]) [self save];
    }
    return self;
}

- (BOOL)signedIn { return _baseURL.length && _token.length && _userId.length; }

- (void)save {
    NSMutableDictionary *p = [NSMutableDictionary dictionary];
    p[@"deviceId"] = _legacyDeviceId;
    p[@"maxBitrate"] = @(_maxBitrate);
    p[@"surround"] = @(_surround);
    p[@"directPlay"] = @(_directPlay);
    if (![p writeToFile:JF_PREFS atomically:YES]) JFLog(@"could not write %@", JF_PREFS);
}

- (void)clearSession {
    _baseURL = nil; _token = nil; _userId = nil; _userName = nil; _serverName = nil;
    _deviceId = _legacyDeviceId;
}

- (NSString *)authHeaderForToken:(NSString *)token deviceId:(NSString *)deviceId {
    NSMutableString *h = [NSMutableString stringWithFormat:
        @"MediaBrowser Client=\"Jellyfin for Apple TV 3\", Device=\"Apple TV\", DeviceId=\"%@\", Version=\"%@\"",
        deviceId ?: _legacyDeviceId, JF_VERSION];
    if (token.length) [h appendFormat:@", Token=\"%@\"", token];
    return h;
}

- (NSString *)authHeader { return [self authHeaderForToken:_token deviceId:_deviceId]; }

static NSString *JFURL(NSString *base, NSString *path, NSDictionary *params) {
    NSMutableString *u = [NSMutableString stringWithFormat:@"%@%@", base ?: @"", path];
    __block BOOL first = [path rangeOfString:@"?"].location == NSNotFound;
    [params enumerateKeysAndObjectsUsingBlock:^(id k, id v, BOOL *stop) {
        [u appendFormat:@"%@%@=%@", first ? @"?" : @"&", JFEnc(k), JFEnc(v)];
        first = NO;
    }];
    return u;
}

- (NSString *)urlFor:(NSString *)path params:(NSDictionary *)params { return JFURL(_baseURL, path, params); }

- (void)send:(NSString *)method url:(NSString *)urlString body:(id)body timeout:(NSTimeInterval)timeout done:(JFDone)done {
    [self send:method url:urlString body:body timeout:timeout auth:[self authHeader] done:done];
}

- (void)request:(NSString *)method base:(NSString *)base path:(NSString *)path params:(NSDictionary *)params
          token:(NSString *)token deviceId:(NSString *)deviceId timeout:(NSTimeInterval)timeout done:(JFDone)done {
    [self send:method url:JFURL(base, path, params) body:nil timeout:timeout auth:[self authHeaderForToken:token deviceId:deviceId] done:done];
}

- (void)send:(NSString *)method url:(NSString *)urlString body:(id)body timeout:(NSTimeInterval)timeout
        auth:(NSString *)auth done:(JFDone)done {
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) {
        if (done) done(nil, [NSError errorWithDomain:@"JF" code:1 userInfo:@{NSLocalizedDescriptionKey: @"Invalid server address"}]);
        return;
    }
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = method;
    req.timeoutInterval = timeout;
    [req setValue:auth forHTTPHeaderField:@"Authorization"];
    [req setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    if (body) {
        req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:NULL];
        [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    }
    [[_session dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        id json = nil;
        NSInteger status = [(NSHTTPURLResponse *)resp statusCode];
        if (!err && (status < 200 || status >= 300)) {
            err = [NSError errorWithDomain:@"JFHTTP" code:status userInfo:nil];
            JFLog(@"HTTP %ld %@ %@", (long)status, method, url.path);
        } else if (err) {
            JFLog(@"net error %@ %@: %@", method, url.path, err.localizedDescription);
        } else if (data.length) {
            json = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
        }
        if (done) dispatch_async(dispatch_get_main_queue(), ^{ done(json, err); });
    }] resume];
}

- (void)GET:(NSString *)path params:(NSDictionary *)params done:(JFDone)done {
    [self send:@"GET" url:[self urlFor:path params:params] body:nil timeout:20 done:done];
}
- (void)POST:(NSString *)path params:(NSDictionary *)params body:(id)body done:(JFDone)done {
    [self send:@"POST" url:[self urlFor:path params:params] body:body timeout:20 done:done];
}
- (void)DELETE:(NSString *)path params:(NSDictionary *)params done:(JFDone)done {
    [self send:@"DELETE" url:[self urlFor:path params:params] body:nil timeout:20 done:done];
}

// ---- server probing ----------------------------------------------------------
- (void)probeServer:(NSString *)address done:(void (^)(NSString *, NSString *, NSError *))done {
    NSString *a = [address stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    while ([a hasSuffix:@"/"]) a = [a substringToIndex:a.length - 1];
    NSMutableArray *candidates = [NSMutableArray array];
    if ([a rangeOfString:@"://"].location != NSNotFound) {
        [candidates addObject:a];
    } else {
        BOOL hasPort = [a rangeOfString:@":"].location != NSNotFound;
        NSRange slash = [a rangeOfString:@"/"];
        NSString *host = slash.location == NSNotFound ? a : [a substringToIndex:slash.location];
        NSString *rest = slash.location == NSNotFound ? @"" : [a substringFromIndex:slash.location];
        if (hasPort) {
            [candidates addObject:[NSString stringWithFormat:@"http://%@", a]];
            [candidates addObject:[NSString stringWithFormat:@"https://%@", a]];
        } else {
            [candidates addObject:[NSString stringWithFormat:@"http://%@:8096%@", host, rest]];
            [candidates addObject:[NSString stringWithFormat:@"http://%@", a]];
            [candidates addObject:[NSString stringWithFormat:@"https://%@", a]];
        }
    }
    [self probe:candidates index:0 lastError:nil done:done];
}

- (void)probe:(NSArray *)candidates index:(NSUInteger)i lastError:(NSError *)last
         done:(void (^)(NSString *, NSString *, NSError *))done {
    if (i >= candidates.count) { done(nil, nil, last); return; }
    NSString *base = candidates[i];
    [self send:@"GET" url:[base stringByAppendingString:@"/System/Info/Public"] body:nil timeout:6 done:^(id json, NSError *error) {
        if ([json isKindOfClass:[NSDictionary class]] && json[@"Id"]) {
            done(base, JFStr(json[@"ServerName"]), nil);
        } else {
            NSError *e = error ?: [NSError errorWithDomain:@"JF" code:2 userInfo:@{NSLocalizedDescriptionKey: @"That address is not a Jellyfin server."}];
            [self probe:candidates index:i + 1 lastError:e done:done];
        }
    }];
}

// ---- discovery ---------------------------------------------------------------
- (void)discover:(void (^)(NSString *, NSString *))found {
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        int s = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
        if (s < 0) return;
        int yes = 1;
        setsockopt(s, SOL_SOCKET, SO_BROADCAST, &yes, sizeof(yes));
        struct timeval tv = { .tv_sec = 1, .tv_usec = 0 };
        setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
        struct sockaddr_in to = { 0 };
        to.sin_len = sizeof(to); to.sin_family = AF_INET; to.sin_port = htons(7359);
        to.sin_addr.s_addr = INADDR_BROADCAST;
        const char *msg = "who is JellyfinServer?";
        NSMutableSet *seen = [NSMutableSet set];
        for (int round = 0; round < 4; round++) {
            sendto(s, msg, strlen(msg), 0, (struct sockaddr *)&to, sizeof(to));
            for (;;) {
                char buf[2048];
                ssize_t n = recv(s, buf, sizeof(buf), 0);
                if (n <= 0) break;
                NSDictionary *j = [NSJSONSerialization JSONObjectWithData:[NSData dataWithBytes:buf length:n] options:0 error:NULL];
                if (![j isKindOfClass:[NSDictionary class]]) continue;
                NSString *addr = JFStr(j[@"Address"]), *name = JFStr(j[@"Name"]);
                if (!addr.length || [seen containsObject:addr]) continue;
                [seen addObject:addr];
                dispatch_async(dispatch_get_main_queue(), ^{ found(addr, name); });
            }
        }
        close(s);
    });
}

// ---- device profile ----------------------------------------------------------
// Apple TV 3 (A5): H.264 up to High@4.1 1080p30, 8-bit; AAC, and AC-3 over HDMI.
// Anything else is transcoded or remuxed by the server into H.264 HLS.
- (NSDictionary *)deviceProfile {
    // Surround goes out as AC-3, which the Apple TV passes through over HDMI/optical;
    // multichannel AAC would only be downmixed, so AAC is capped at stereo below.
    NSString *audio = _surround ? @"ac3,aac" : @"aac";
    NSString *channels = _surround ? @"6" : @"2";
    NSDictionary *(^cond)(NSString *, NSString *, NSString *) = ^(NSString *c, NSString *p, NSString *v) {
        return @{@"Condition": c, @"Property": p, @"Value": v, @"IsRequired": @NO};
    };
    return @{
        @"Name": @"Apple TV 3",
        @"MaxStreamingBitrate": @(_maxBitrate),
        @"MaxStaticBitrate": @(_maxBitrate),
        @"MusicStreamingTranscodingBitrate": @192000,
        // Music: what iOS 8's AVPlayer decodes itself. FLAC, Opus, Vorbis, WMA… become AAC over HLS.
        @"DirectPlayProfiles": _directPlay ? @[
            @{@"Type": @"Video", @"Container": @"mp4,m4v,mov", @"VideoCodec": @"h264", @"AudioCodec": audio},
            @{@"Type": @"Audio", @"Container": @"mp3", @"AudioCodec": @"mp3"},
            @{@"Type": @"Audio", @"Container": @"aac", @"AudioCodec": @"aac"},
            @{@"Type": @"Audio", @"Container": @"m4a,m4b,mp4,mov", @"AudioCodec": @"aac,alac"},
            @{@"Type": @"Audio", @"Container": @"wav", @"AudioCodec": @"pcm_s16le,pcm_s24le"},
        ] : @[],
        @"TranscodingProfiles": @[
            @{@"Type": @"Video", @"Container": @"ts", @"Protocol": @"hls", @"Context": @"Streaming",
              @"VideoCodec": @"h264", @"AudioCodec": audio, @"MaxAudioChannels": channels,
              @"MinSegments": @2, @"BreakOnNonKeyFrames": @NO},
            @{@"Type": @"Audio", @"Container": @"ts", @"Protocol": @"hls", @"Context": @"Streaming",
              @"AudioCodec": @"aac", @"MaxAudioChannels": @"2", @"MinSegments": @1, @"BreakOnNonKeyFrames": @YES},
        ],
        @"ContainerProfiles": @[],
        @"CodecProfiles": @[
            @{@"Type": @"Video", @"Codec": @"h264", @"Conditions": @[
                cond(@"EqualsAny", @"VideoProfile", @"high|main|baseline|constrained baseline"),
                cond(@"LessThanEqual", @"VideoLevel", @"41"),
                cond(@"LessThanEqual", @"VideoBitDepth", @"8"),
                cond(@"LessThanEqual", @"Width", @"1920"),
                cond(@"LessThanEqual", @"Height", @"1080"),
                cond(@"LessThanEqual", @"VideoFramerate", @"30"),
                cond(@"NotEquals", @"IsInterlaced", @"true"),
            ]},
            @{@"Type": @"VideoAudio", @"Conditions": @[
                cond(@"LessThanEqual", @"AudioChannels", channels),
            ]},
            @{@"Type": @"VideoAudio", @"Codec": @"aac", @"Conditions": @[
                cond(@"LessThanEqual", @"AudioChannels", @"2"),
            ]},
            // Multichannel music is downmixed to stereo by the server.
            @{@"Type": @"Audio", @"Conditions": @[
                cond(@"LessThanEqual", @"AudioChannels", @"2"),
                cond(@"LessThanEqual", @"AudioSampleRate", @"96000"),
            ]},
        ],
        // No subtitle delivery profiles: the server burns the selected subtitle in.
        @"SubtitleProfiles": @[],
    };
}

@end

// ---- item helpers ------------------------------------------------------------
NSString *JFItemType(NSDictionary *item) { return JFStr(item[@"Type"]); }

NSString *JFDuration(double s) {
    long m = lround(s / 60.0);
    if (m < 60) return [NSString stringWithFormat:@"%ldm", MAX(m, 1L)];
    return [NSString stringWithFormat:@"%ldh %ldm", m / 60, m % 60];
}

NSString *JFClock(double s) {
    long t = (long)MAX(0, s);
    if (t >= 3600) return [NSString stringWithFormat:@"%ld:%02ld:%02ld", t / 3600, (t / 60) % 60, t % 60];
    return [NSString stringWithFormat:@"%ld:%02ld", t / 60, t % 60];
}

static NSString *JFEpisodeCode(NSDictionary *item) {
    id s = item[@"ParentIndexNumber"], e = item[@"IndexNumber"];
    if (s && e) return [NSString stringWithFormat:@"S%@:E%@", s, e];
    if (e) return [NSString stringWithFormat:@"E%@", e];
    return @"";
}

NSString *JFItemTitle(NSDictionary *item, JFTileStyle style) {
    if ([JFItemType(item) isEqualToString:@"Episode"] && style != JFTileSquare && item[@"SeriesName"])
        return JFStr(item[@"SeriesName"]);
    return JFStr(item[@"Name"]);
}

NSString *JFItemSubtitle(NSDictionary *item, JFTileStyle style) {
    NSString *type = JFItemType(item);
    if ([type isEqualToString:@"Episode"]) {
        NSString *code = JFEpisodeCode(item);
        return code.length ? [NSString stringWithFormat:@"%@ · %@", code, JFStr(item[@"Name"])] : JFStr(item[@"Name"]);
    }
    if ([type isEqualToString:@"Series"]) {
        NSString *y = JFStr(item[@"ProductionYear"]);
        if ([JFStr(item[@"Status"]) isEqualToString:@"Continuing"] && y.length) return [y stringByAppendingString:@" – Present"];
        return y;
    }
    if ([type isEqualToString:@"Season"]) {
        id n = item[@"ChildCount"];
        return n ? [NSString stringWithFormat:@"%@ episodes", n] : @"";
    }
    if ([type isEqualToString:@"MusicAlbum"]) {
        NSString *a = JFStr(item[@"AlbumArtist"]);
        return a.length ? a : JFStr(item[@"ProductionYear"]);
    }
    if ([type isEqualToString:@"Audio"]) return JFArtists(item);
    if ([type isEqualToString:@"MusicArtist"] || [type isEqualToString:@"MusicGenre"]) return @"";
    if (item[@"ProductionYear"]) return JFStr(item[@"ProductionYear"]);
    return @"";
}

NSString *JFItemMeta(NSDictionary *item) {
    NSMutableArray *parts = [NSMutableArray array];
    if ([JFItemType(item) isEqualToString:@"Episode"]) {
        NSString *code = JFEpisodeCode(item);
        if (code.length) [parts addObject:code];
        NSString *date = JFStr(item[@"PremiereDate"]);
        if (date.length >= 10) [parts addObject:[date substringToIndex:10]];
    } else if (item[@"ProductionYear"]) {
        [parts addObject:JFStr(item[@"ProductionYear"])];
    }
    double ticks = [item[@"RunTimeTicks"] doubleValue];
    if (ticks > 0) [parts addObject:JFDuration(ticks / 1e7)];
    if ([JFStr(item[@"OfficialRating"]) length]) [parts addObject:JFStr(item[@"OfficialRating"])];
    if (item[@"CommunityRating"]) [parts addObject:[NSString stringWithFormat:@"★ %.1f", [item[@"CommunityRating"] doubleValue]]];
    return [parts componentsJoinedByString:@"  ·  "];
}

double JFProgress(NSDictionary *item) {
    NSDictionary *ud = item[@"UserData"];
    double pct = [ud[@"PlayedPercentage"] doubleValue];
    if (pct > 0) return MIN(1.0, pct / 100.0);
    double pos = [ud[@"PlaybackPositionTicks"] doubleValue], run = [item[@"RunTimeTicks"] doubleValue];
    return (pos > 0 && run > 0) ? MIN(1.0, pos / run) : 0;
}

BOOL JFPlayed(NSDictionary *item) { return [item[@"UserData"][@"Played"] boolValue]; }

BOOL JFIsPlayable(NSDictionary *item) {
    static NSSet *types; static dispatch_once_t once;
    dispatch_once(&once, ^{ types = [NSSet setWithObjects:@"Movie", @"Episode", @"Video", @"MusicVideo", @"Trailer", @"Recording", nil]; });
    return [types containsObject:JFItemType(item)] || [JFStr(item[@"MediaType"]) isEqualToString:@"Video"];
}

BOOL JFIsMusic(NSDictionary *item) {
    static NSSet *types; static dispatch_once_t once;
    dispatch_once(&once, ^{ types = [NSSet setWithObjects:@"MusicAlbum", @"MusicArtist", @"Audio", @"MusicGenre", nil]; });
    NSString *type = JFItemType(item);
    return [types containsObject:type] ||
           ([type isEqualToString:@"Playlist"] && [JFStr(item[@"MediaType"]) isEqualToString:@"Audio"]);
}

NSString *JFArtists(NSDictionary *item) {
    NSArray *a = item[@"Artists"];
    if ([a isKindOfClass:[NSArray class]] && a.count) return [a componentsJoinedByString:@", "];
    return JFStr(item[@"AlbumArtist"]);
}

static NSURL *JFImg(NSString *itemId, NSString *type, NSString *tag, int w, int h) {
    if (!itemId.length) return nil;
    NSMutableDictionary *p = [@{@"quality": @"85"} mutableCopy];
    if (w) p[@"fillWidth"] = @(w);
    if (h) p[@"fillHeight"] = @(h);
    if (tag.length) p[@"tag"] = tag;
    NSString *path = [NSString stringWithFormat:@"/Items/%@/Images/%@", itemId, type];
    return [NSURL URLWithString:[[JFAPI shared] urlFor:path params:p]];
}

NSURL *JFImageURL(NSDictionary *item, JFTileStyle style, CGFloat width) {
    if (!item[@"Id"]) return nil;
    int w = (int)ceil(width);
    NSString *iid = JFStr(item[@"Id"]);
    NSDictionary *tags = [item[@"ImageTags"] isKindOfClass:[NSDictionary class]] ? item[@"ImageTags"] : @{};
    NSString *type = JFItemType(item);
    if (style == JFTileThumb) {
        int h = w * 9 / 16;
        if ([type isEqualToString:@"Episode"] && tags[@"Primary"]) return JFImg(iid, @"Primary", tags[@"Primary"], w, h);
        if (tags[@"Thumb"]) return JFImg(iid, @"Thumb", tags[@"Thumb"], w, h);
        NSArray *bd = item[@"BackdropImageTags"];
        if ([bd isKindOfClass:[NSArray class]] && bd.count) return JFImg(iid, @"Backdrop", bd[0], w, h);
        if (item[@"ParentThumbItemId"] && item[@"ParentThumbImageTag"])
            return JFImg(JFStr(item[@"ParentThumbItemId"]), @"Thumb", item[@"ParentThumbImageTag"], w, h);
        NSArray *pbd = item[@"ParentBackdropImageTags"];
        if (item[@"ParentBackdropItemId"] && [pbd isKindOfClass:[NSArray class]] && pbd.count)
            return JFImg(JFStr(item[@"ParentBackdropItemId"]), @"Backdrop", pbd[0], w, h);
        if (tags[@"Primary"]) return JFImg(iid, @"Primary", tags[@"Primary"], w, h);
        return nil;
    }
    int h = style == JFTileSquare ? w : w * 3 / 2;
    if (style == JFTilePoster && [type isEqualToString:@"Episode"] && item[@"SeriesId"] && item[@"SeriesPrimaryImageTag"])
        return JFImg(JFStr(item[@"SeriesId"]), @"Primary", item[@"SeriesPrimaryImageTag"], w, h);
    if (tags[@"Primary"]) return JFImg(iid, @"Primary", tags[@"Primary"], w, h);
    // Songs usually have no artwork of their own; use the album's.
    if (item[@"AlbumId"] && item[@"AlbumPrimaryImageTag"])
        return JFImg(JFStr(item[@"AlbumId"]), @"Primary", item[@"AlbumPrimaryImageTag"], w, h);
    return nil;
}

NSURL *JFBackdropURL(NSDictionary *item) {
    int w = (int)JFScreenSize().width;
    NSArray *bd = item[@"BackdropImageTags"];
    if ([bd isKindOfClass:[NSArray class]] && bd.count) return JFImg(JFStr(item[@"Id"]), @"Backdrop", bd[0], w, 0);
    NSArray *pbd = item[@"ParentBackdropImageTags"];
    if (item[@"ParentBackdropItemId"] && [pbd isKindOfClass:[NSArray class]] && pbd.count)
        return JFImg(JFStr(item[@"ParentBackdropItemId"]), @"Backdrop", pbd[0], w, 0);
    return nil;
}
