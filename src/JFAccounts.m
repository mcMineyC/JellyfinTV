// Profiles: every account signed in on every server, saved on disk, one of them
// active at a time. The active one is copied into JFAPI, which all screens use.

#import "JF.h"
#include <CommonCrypto/CommonDigest.h>

// JSON rather than a plist: values copied from the server can be null.
#define JF_ACCOUNTS @"/var/mobile/Library/Preferences/org.jellyfin.atv3.accounts.json"
#define JF_PREFS    @"/var/mobile/Library/Preferences/org.jellyfin.atv3.plist"

// The profiles file, as one JSON document (framework/Storage).
static FRKJSONStore *JFAccountsStore(void) {
    static FRKJSONStore *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [[FRKJSONStore alloc] initWithPath:JF_ACCOUNTS]; });
    return s;
}

NSString *const JFAccountChanged = @"JFAccountChanged";

static NSString *JFNonEmpty(id v) { NSString *s = JFStr(v); return s.length ? s : nil; }

@implementation JFAccount

+ (NSArray *)jfKeys {
    return @[@"key", @"baseURL", @"serverId", @"serverName", @"userId", @"userName", @"token", @"deviceId", @"imageTag", @"pinHash"];
}

+ (JFAccount *)fromDict:(NSDictionary *)d {
    if (![d isKindOfClass:[NSDictionary class]]) return nil;
    JFAccount *a = [[JFAccount alloc] init];
    for (NSString *k in [self jfKeys]) [a setValue:JFNonEmpty(d[k]) forKey:k];
    a.lastUsed = [d[@"lastUsed"] doubleValue];
    a.avatarColor = d[@"avatarColor"] ? [d[@"avatarColor"] integerValue] : -1;
    if (!a.key.length) a.key = a.userId;
    return a.key.length && a.baseURL.length && a.token.length ? a : nil;
}

- (NSDictionary *)dict {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    for (NSString *k in [JFAccount jfKeys]) { id v = [self valueForKey:k]; if (v) d[k] = v; }
    d[@"lastUsed"] = @(_lastUsed);
    d[@"avatarColor"] = @(_avatarColor);
    return d;
}

- (NSString *)jfHash:(NSString *)pin {
    NSData *in = [[NSString stringWithFormat:@"%@:%@", _key, pin] dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char md[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(in.bytes, (CC_LONG)in.length, md);
    NSMutableString *hex = [NSMutableString string];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [hex appendFormat:@"%02x", md[i]];
    return hex;
}

- (BOOL)hasPin { return _pinHash.length > 0; }
- (BOOL)checkPin:(NSString *)pin { return !self.hasPin || [[self jfHash:pin ?: @""] isEqualToString:_pinHash]; }
- (void)setPin:(NSString *)pin { _pinHash = pin.length ? [self jfHash:pin] : nil; }

- (NSURL *)avatarURL:(CGFloat)px {
    if (!_imageTag.length || !_baseURL.length) return nil;
    int w = (int)ceil(px);
    NSString *u = [NSString stringWithFormat:@"%@/Users/%@/Images/Primary?tag=%@&fillWidth=%d&fillHeight=%d&quality=90",
                   _baseURL, _userId, _imageTag, w, w];
    return [NSURL URLWithString:u];
}

- (NSString *)description { return [NSString stringWithFormat:@"<%@ on %@>", _userName, _serverName ?: _baseURL]; }

@end

// A colour no other profile has (while there are colours left), so two profiles with
// the same initial still look different. Starts from a hash of the user Id.
static void JFPickColor(JFAccount *a, NSArray *all) {
    if (a.avatarColor >= 0) return;
    NSMutableIndexSet *used = [NSMutableIndexSet indexSet];
    for (JFAccount *o in all) if (o != a && o.avatarColor >= 0) [used addIndex:o.avatarColor % JFAvatarColorCount];
    NSUInteger h = 5381;
    for (NSUInteger i = 0; i < a.key.length; i++) h = h * 33 + [a.key characterAtIndex:i];
    NSInteger start = h % JFAvatarColorCount;
    for (NSInteger i = 0; i < JFAvatarColorCount; i++) {
        NSInteger c = (start + i) % JFAvatarColorCount;
        if (![used containsIndex:c]) { a.avatarColor = c; return; }
    }
    a.avatarColor = start;
}

@implementation JFAccounts {
    NSMutableArray *_all;
    JFAccount *_active;
    NSString *_pendingDeviceId;
}

+ (JFAccounts *)shared {
    static JFAccounts *a; static dispatch_once_t once;
    dispatch_once(&once, ^{ a = [[JFAccounts alloc] init]; });
    return a;
}

- (instancetype)init {
    if ((self = [super init])) {
        _all = [NSMutableArray array];
        id j = [JFAccountsStore() load];
        if ([j isKindOfClass:[NSDictionary class]] && [j[@"accounts"] isKindOfClass:[NSArray class]]) {
            for (NSDictionary *ad in j[@"accounts"]) { JFAccount *a = [JFAccount fromDict:ad]; if (a) [_all addObject:a]; }
            BOOL picked = NO;
            for (JFAccount *a in _all) if (a.avatarColor < 0) { JFPickColor(a, _all); picked = YES; }
            if (picked) [self save];
        } else {
            [self jfMigrate];
        }
        JFLog(@"profiles: %@", _all);
    }
    return self;
}

// Before profiles, the one session lived in the settings plist. It becomes the first
// profile, keeping its DeviceId so the server still accepts its token.
- (void)jfMigrate {
    NSDictionary *p = [NSDictionary dictionaryWithContentsOfFile:JF_PREFS];
    JFAccount *a = [JFAccount fromDict:@{@"baseURL": p[@"baseURL"] ?: @"", @"token": p[@"token"] ?: @"",
                                         @"userId": p[@"userId"] ?: @"", @"userName": p[@"userName"] ?: @"",
                                         @"serverName": p[@"serverName"] ?: @"",
                                         @"deviceId": [JFAPI shared].legacyDeviceId ?: @""}];
    if (a) { JFPickColor(a, _all); [_all addObject:a]; JFLog(@"profiles: migrated %@", a); }
    [self save];
    [[JFAPI shared] save];      // rewrites the plist without the old session fields
}

- (NSArray *)all { return [_all copy]; }
- (JFAccount *)active { return _active; }

- (void)save {
    NSMutableArray *list = [NSMutableArray array];
    for (JFAccount *a in _all) [list addObject:[a dict]];
    [JFAccountsStore() save:@{@"accounts": list}];
}

- (void)beginAddWithBase:(NSString *)baseURL serverName:(NSString *)name {
    [self deactivate];
    JFAPI *api = [JFAPI shared];
    _pendingDeviceId = [[[NSUUID UUID] UUIDString] lowercaseString];
    api.baseURL = baseURL; api.serverName = name; api.deviceId = _pendingDeviceId;
}

- (JFAccount *)addFromAuth:(NSDictionary *)auth {
    JFAPI *api = [JFAPI shared];
    NSDictionary *user = [auth[@"User"] isKindOfClass:[NSDictionary class]] ? auth[@"User"] : @{};
    NSString *uid = JFStr(user[@"Id"]), *token = JFStr(auth[@"AccessToken"]);
    if (!uid.length || !token.length || !api.baseURL.length) return nil;
    JFAccount *a = nil;
    for (JFAccount *x in _all) if ([x.key isEqualToString:uid]) a = x;
    if (!a) { a = [[JFAccount alloc] init]; a.key = uid; a.avatarColor = -1; JFPickColor(a, _all); [_all addObject:a]; }
    a.userId = uid;
    a.token = token;
    a.deviceId = api.deviceId ?: _pendingDeviceId;
    a.baseURL = api.baseURL;
    a.serverName = JFNonEmpty(api.serverName) ?: a.serverName;
    a.serverId = JFNonEmpty(auth[@"ServerId"]) ?: JFNonEmpty(user[@"ServerId"]) ?: a.serverId;
    a.userName = JFNonEmpty(user[@"Name"]) ?: a.userName;
    a.imageTag = JFNonEmpty(user[@"PrimaryImageTag"]);
    a.needsSignIn = NO;
    _pendingDeviceId = nil;
    [self save];
    JFLog(@"profiles: added %@", a);
    return a;
}

- (void)activate:(JFAccount *)a {
    if (!a) return;
    if (_active && _active != a) [self deactivate];
    _active = a;
    JFAPI *api = [JFAPI shared];
    api.baseURL = a.baseURL; api.token = a.token; api.userId = a.userId;
    api.userName = a.userName; api.serverName = a.serverName;
    api.deviceId = a.deviceId ?: api.legacyDeviceId;
    a.lastUsed = [NSDate timeIntervalSinceReferenceDate];
    [self save];
    JFLog(@"profiles: active %@", a);
    [[JFRemote shared] start];
    [[NSNotificationCenter defaultCenter] postNotificationName:JFAccountChanged object:a];
}

- (void)deactivate {
    // Music and the remote-control link belong to the profile that started them.
    [[JFMusic shared] stop];
    [[JFRemote shared] stop];
    BOOL had = _active != nil;
    _active = nil;
    [[JFAPI shared] clearSession];
    if (had) [[NSNotificationCenter defaultCenter] postNotificationName:JFAccountChanged object:nil];
}

- (void)remove:(JFAccount *)a {
    if (!a) return;
    if (_active == a) [self deactivate];
    // Sign the token out on its server (best effort: the server may be gone).
    [[JFAPI shared] request:@"POST" base:a.baseURL path:@"/Sessions/Logout" params:nil token:a.token
                   deviceId:a.deviceId timeout:8 done:nil];
    [_all removeObject:a];
    [self save];
    JFLog(@"profiles: removed %@", a);
}

- (void)refresh:(void (^)(void))done {
    dispatch_group_t g = dispatch_group_create();
    __block BOOL changed = NO;
    for (JFAccount *a in [_all copy]) {
        dispatch_group_enter(g);
        NSString *path = [NSString stringWithFormat:@"/Users/%@", a.userId];
        [[JFAPI shared] request:@"GET" base:a.baseURL path:path params:nil token:a.token deviceId:a.deviceId
                        timeout:8 done:^(id json, NSError *error) {
            if ([json isKindOfClass:[NSDictionary class]]) {
                NSString *name = JFNonEmpty(json[@"Name"]), *tag = JFNonEmpty(json[@"PrimaryImageTag"]);
                if ((name && ![name isEqualToString:a.userName]) || !(tag == a.imageTag || [tag isEqualToString:a.imageTag]) || a.needsSignIn) changed = YES;
                if (name) a.userName = name;
                a.imageTag = tag;
                a.needsSignIn = NO;
            } else if ([error.domain isEqualToString:@"JFHTTP"] && error.code == 401) {
                if (!a.needsSignIn) changed = YES;
                a.needsSignIn = YES;
                JFLog(@"profiles: %@ was signed out by its server", a);
            }
            dispatch_group_leave(g);
        }];
    }
    dispatch_group_notify(g, dispatch_get_main_queue(), ^{
        if (changed) [self save];
        if (done) done();
    });
}

@end
