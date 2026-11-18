// Server selection, sign-in (Quick Connect or password) and settings.

#import "JF.h"

static void JFPopToHome(JFScreen *from) {
    BRControllerStack *stack = [from stack];
    for (id c in [stack controllers]) {
        if ([c isKindOfClass:[JFHome class]]) { [stack popToController:c]; return; }
    }
    [from jfPop];
}

static void JFFinishAuth(JFScreen *from, id json, NSError *error) {
    NSDictionary *d = [json isKindOfClass:[NSDictionary class]] ? json : nil;
    NSString *token = JFStr(d[@"AccessToken"]), *uid = JFStr(d[@"User"][@"Id"]);
    if (!token.length || !uid.length) {
        [from jfBusy:NO];
        [from jfToast:error ? JFErrorText(error) : @"Sign-in failed."];
        return;
    }
    JFAPI *api = [JFAPI shared];
    api.token = token; api.userId = uid; api.userName = JFStr(d[@"User"][@"Name"]);
    [api save];
    JFLog(@"signed in as %@", api.userName);
    JFPopToHome(from);
}

// ---- Quick Connect -----------------------------------------------------------
@interface JFQuickConnect : JFScreen
@end

@implementation JFQuickConnect {
    NSString *_secret;
    NSTimer *_timer;
    BOOL _checking;
}

- (void)jfAppear:(BOOL)first {
    [self jfNotice:@"Starting Quick Connect…"];
    [[JFAPI shared] POST:@"/QuickConnect/Initiate" params:nil body:nil done:^(id json, NSError *error) {
        if (![self jfAlive]) return;
        NSString *code = [json isKindOfClass:[NSDictionary class]] ? JFStr(json[@"Code"]) : @"";
        if (!code.length) {
            [self jfNotice:[NSString stringWithFormat:@"Quick Connect isn't available on this server.\n%@", error ? JFErrorText(error) : @""]];
            return;
        }
        self->_secret = JFStr(json[@"Secret"]);
        [self jfNotice:[NSString stringWithFormat:
            @"Quick Connect\n\n%@\n\nOn a device that's already signed in, open\nJellyfin → your profile → Quick Connect and enter this code.", code]];
        self->_timer = [NSTimer scheduledTimerWithTimeInterval:3 target:self selector:@selector(jfPoll) userInfo:nil repeats:YES];
    }];
}

- (void)jfDisappear:(BOOL)final { [_timer invalidate]; _timer = nil; }

- (void)jfPoll {
    if (_checking || !_secret.length) return;
    _checking = YES;
    [[JFAPI shared] GET:@"/QuickConnect/Connect" params:@{@"secret": _secret} done:^(id json, NSError *error) {
        self->_checking = NO;
        if (![self jfAlive] || ![json isKindOfClass:[NSDictionary class]] || ![json[@"Authenticated"] boolValue]) return;
        [self->_timer invalidate]; self->_timer = nil;
        [[JFAPI shared] POST:@"/Users/AuthenticateWithQuickConnect" params:nil body:@{@"Secret": self->_secret}
                        done:^(id auth, NSError *err) { JFFinishAuth(self, auth, err); }];
    }];
}

@end

// ---- sign-in -----------------------------------------------------------------
static void JFPasswordSignIn(JFScreen *from, NSString *user) {
    __weak JFScreen *weakFrom = from;
    NSString *title = [NSString stringWithFormat:@"Password for %@", user];
    [from jfPush:[[JFKeyboard alloc] initWithTitle:title text:@"" secure:YES done:^(NSString *pw) {
        JFScreen *f = weakFrom;
        if (!f) return;
        [f jfBusy:YES];
        [[JFAPI shared] POST:@"/Users/AuthenticateByName" params:nil body:@{@"Username": user, @"Pw": pw ?: @""}
                        done:^(id json, NSError *error) { [f jfBusy:NO]; JFFinishAuth(f, json, error); }];
    }]];
}

static JFScreen *JFSignInScreen(void) {
    JFAPI *api = [JFAPI shared];
    JFMenu *m = [[JFMenu alloc] initWithTitle:[NSString stringWithFormat:@"Sign in to %@", api.serverName.length ? api.serverName : @"Jellyfin"]];
    __weak JFMenu *menu = m;
    NSMutableArray *users = [NSMutableArray array];
    m.jfFooter = api.baseURL;
    m.jfItemsBlock = ^NSArray *{
        NSMutableArray *items = [NSMutableArray array];
        [items addObject:[JFMenuItem title:@"Quick Connect" value:@"no typing" action:^{ [menu jfPush:[[JFQuickConnect alloc] init]]; }]];
        for (NSDictionary *u in users) {
            NSString *name = JFStr(u[@"Name"]);
            BOOL needsPw = [u[@"HasPassword"] boolValue];
            [items addObject:[JFMenuItem title:name value:needsPw ? @"" : @"no password" action:^{
                JFMenu *mm = menu; if (!mm) return;
                if (needsPw) { JFPasswordSignIn(mm, name); return; }
                [mm jfBusy:YES];
                [[JFAPI shared] POST:@"/Users/AuthenticateByName" params:nil body:@{@"Username": name, @"Pw": @""}
                                done:^(id json, NSError *error) { [mm jfBusy:NO]; JFFinishAuth(mm, json, error); }];
            }]];
        }
        [items addObject:[JFMenuItem title:@"Sign in with username…" value:@"" action:^{
            [menu jfPush:[[JFKeyboard alloc] initWithTitle:@"Username" text:@"" secure:NO done:^(NSString *name) {
                JFMenu *mm = menu;
                if (!mm || !name.length) return;
                dispatch_async(dispatch_get_main_queue(), ^{ JFPasswordSignIn(mm, name); });
            }]];
        }]];
        return items;
    };
    [api GET:@"/Users/Public" params:nil done:^(id json, NSError *error) {
        if ([json isKindOfClass:[NSArray class]]) { [users setArray:json]; [menu jfReload]; }
    }];
    return m;
}

JFScreen *JFLoginScreen(void (^done)(void)) {
    JFMenu *m = [[JFMenu alloc] initWithTitle:@"Connect to Server"];
    __weak JFMenu *menu = m;
    NSMutableArray *found = [NSMutableArray array];
    m.jfFooter = @"Looking for Jellyfin servers on your network…";

    void (^connect)(NSString *) = ^(NSString *address) {
        JFMenu *mm = menu; if (!mm) return;
        [mm jfBusy:YES];
        [[JFAPI shared] probeServer:address done:^(NSString *base, NSString *name, NSError *error) {
            [mm jfBusy:NO];
            if (!base) { [mm jfToast:[NSString stringWithFormat:@"Couldn't connect to %@\n%@", address, JFErrorText(error)]]; return; }
            JFAPI *api = [JFAPI shared];
            api.baseURL = base; api.serverName = name; api.token = nil; api.userId = nil;
            [api save];
            JFLog(@"server %@ (%@)", base, name);
            [mm jfPush:JFSignInScreen()];
        }];
    };
    m.jfItemsBlock = ^NSArray *{
        NSMutableArray *items = [NSMutableArray array];
        for (NSDictionary *s in found)
            [items addObject:[JFMenuItem title:s[@"name"] value:s[@"address"] action:^{ connect(s[@"address"]); }]];
        NSString *last = [JFAPI shared].baseURL;
        if (last.length && ![[found valueForKey:@"address"] containsObject:last])
            [items addObject:[JFMenuItem title:@"Last used server" value:last action:^{ connect(last); }]];
        [items addObject:[JFMenuItem title:@"Enter server address…" value:@"" action:^{
            [menu jfPush:[[JFKeyboard alloc] initWithTitle:@"Server address (e.g. 192.168.1.10)" text:@"" secure:NO done:^(NSString *text) {
                if (text.length) dispatch_async(dispatch_get_main_queue(), ^{ connect(text); });
            }]];
        }]];
        return items;
    };
    [[JFAPI shared] discover:^(NSString *address, NSString *name) {
        [found addObject:@{@"address": address, @"name": name.length ? name : address}];
        menu.jfFooter = @"";
        [menu jfReload];
    }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (!found.count && menu) {
            menu.jfFooter = @"No servers found automatically (discovery only works on the same subnet).\nChoose “Enter server address…”.";
            [menu jfReload];
        }
    });
    return m;
}

// ---- settings ----------------------------------------------------------------
NSString *JFBitrateName(NSInteger bps) {
    return [NSString stringWithFormat:@"%ld Mbps", (long)(bps / 1000000)];
}

JFScreen *JFSettingsScreen(void) {
    JFMenu *m = [[JFMenu alloc] initWithTitle:@"Settings"];
    __weak JFMenu *menu = m;
    m.jfFooter = [NSString stringWithFormat:@"Jellyfin for Apple TV 3  ·  v%@\n%@", JF_VERSION, [JFAPI shared].baseURL ?: @""];
    m.jfItemsBlock = ^NSArray *{
        JFAPI *api = [JFAPI shared];
        NSArray *rates = @[@2000000, @4000000, @8000000, @12000000, @20000000, @40000000];
        return @[
            [JFMenuItem title:@"Maximum quality" value:JFBitrateName(api.maxBitrate) action:^{
                NSUInteger i = [rates indexOfObject:@(api.maxBitrate)];
                api.maxBitrate = [rates[(i == NSNotFound ? 4 : (i + 1) % rates.count)] integerValue];
                [api save];
            }],
            [JFMenuItem title:@"Audio" value:api.surround ? @"Surround (AC-3 5.1)" : @"Stereo" action:^{
                api.surround = !api.surround; [api save];
            }],
            [JFMenuItem title:@"Direct play compatible files" value:api.directPlay ? @"On" : @"Off (always transcode)" action:^{
                api.directPlay = !api.directPlay; [api save];
            }],
            [JFMenuItem title:@"Signed in as" value:api.userName ?: @"" action:nil],
            [JFMenuItem title:@"Sign out" value:@"" action:^{
                [[JFAPI shared] signOut];
                JFMenu *mm = menu; if (mm) JFPopToHome(mm);
            }],
        ];
    };
    return m;
}
