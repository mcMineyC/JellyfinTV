// "Who's watching?": FRKProfilePicker filled with the saved accounts (one per account per server).
// It is the first screen of the app; choosing a profile opens that profile's Home.

#import "JF.h"

// ---- navigation --------------------------------------------------------------
// Leave the app: pop past beigelist's category wrapper straight to the main menu. Music
// stops too, and so does the remote-control link (the session would otherwise look
// controllable from the dashboard). Works from any screen above the switcher.
void JFExitApp(JFScreen *from) {
    [[JFAccounts shared] deactivate];
    BRControllerStack *stack = [from stack];
    NSArray *cs = [stack controllers];
    NSUInteger i = [cs indexOfObject:from];
    while (i != NSNotFound && i > 0) {
        id c = cs[--i];
        if (![NSStringFromClass([c class]) hasPrefix:@"BL"] && ![c isKindOfClass:[JFScreen class]]) {
            [stack popToController:c];
            return;
        }
    }
    [from jfPop];
}

void JFMenuExit(JFScreen *from) {
    if ([JFAPI shared].lockExit) {
        [from jfToast:@"Exit is locked. Choose Exit in Settings or the More row to leave Jellyfin."];
        return;
    }
    JFExitApp(from);
}

static JFProfiles *JFFindProfiles(JFScreen *from) {
    for (id c in [[from stack] controllers]) if ([c isKindOfClass:[JFProfiles class]]) return c;
    return nil;
}

void JFShowProfiles(JFScreen *from) {
    JFProfiles *p = JFFindProfiles(from);
    if (p) [[from stack] popToController:p];
    else [from jfPush:[[JFProfiles alloc] init]];
}

@interface JFProfiles ()
- (void)jfOpenWhenShown:(JFAccount *)account;
@end

void JFOpenProfile(JFScreen *from, JFAccount *account) {
    JFProfiles *p = JFFindProfiles(from);
    BRControllerStack *stack = [from stack];
    if (!p) { [[JFAccounts shared] activate:account]; [from jfPush:[[JFHome alloc] init]]; return; }
    // Screens above the switcher (sign-in, PIN pad) go first. The switcher opens the
    // profile as it comes back, after it has dropped whatever profile was active.
    [p jfOpenWhenShown:account];
    if ([stack peekController] == p) [p jfAppear:NO];
    else [stack popToController:p];
}

// ---- switcher ----------------------------------------------------------------
@implementation JFProfiles {
    BOOL _refreshed;
    JFAccount *_opening;
}

- (instancetype)init {
    if ((self = [super init])) {
        self.frkLogoText = @"Jellyfin";
        self.frkEmptyHeading = @"Welcome to Jellyfin";
        self.frkEmptyHint = @"Select Add Profile to sign in to your Jellyfin server.";
        self.frkAddDetail = @"Sign in to a server";
    }
    return self;
}

- (void)jfOpenWhenShown:(JFAccount *)account { _opening = account; }

- (NSArray *)frkProfiles {
    self.frkHint = [NSString stringWithFormat:@"Select: Open      Play/Pause: Manage profile      %@",
                    [JFAPI shared].lockExit ? @"Menu: Exit locked" : @"Menu: Exit"];
    NSMutableArray *out = [NSMutableArray array];
    for (JFAccount *a in [JFAccounts shared].all) {
        FRKProfile *p = [FRKProfile profileWithKey:a.key name:a.userName
                                            detail:a.needsSignIn ? @"Signed out: sign in again" : (a.serverName ?: a.baseURL ?: @"")];
        p.imageURL = [a avatarURL:FRKP(176)];          // the tile's picture size
        p.colorIndex = a.avatarColor;
        p.locked = a.hasPin;
        p.alert = a.needsSignIn;
        p.object = a;
        [out addObject:p];
    }
    return out;
}

- (void)frkAppear:(BOOL)first {
    // Nothing belongs to a profile while the switcher is up: no music, no remote link.
    [[JFAccounts shared] deactivate];
    if (_opening) {
        JFAccount *a = _opening;
        _opening = nil;
        self.frkFocusKey = a.key;
        [self frkReload];
        [[JFAccounts shared] activate:a];
        BRControllerStack *stack = [self stack];
        dispatch_async(dispatch_get_main_queue(), ^{
            if ([stack peekController] == self) [stack pushController:[[JFHome alloc] init]];
        });
        return;
    }
    if (first) {
        // Start on the profile used last.
        JFAccount *recent = nil;
        for (JFAccount *a in [JFAccounts shared].all) if (!recent || a.lastUsed > recent.lastUsed) recent = a;
        self.frkFocusKey = recent.key;
    }
    [super frkAppear:first];          // rebuilds the tiles
    if (!_refreshed || !first) {
        _refreshed = YES;
        __weak JFProfiles *me = self;
        [[JFAccounts shared] refresh:^{ JFProfiles *p = me; if ([p frkAlive]) [p frkReload]; }];
    }
}

- (void)frkAdd { [self frkPush:JFLoginScreen()]; }

- (void)frkChoose:(FRKProfile *)profile {
    JFAccount *a = profile.object;
    __weak JFProfiles *me = self;
    void (^open)(void) = ^{
        JFProfiles *p = me; if (!p) return;
        if (a.needsSignIn) {
            // The server dropped this sign-in. Sign in again; the profile (and its PIN) stays.
            [[JFAccounts shared] beginAddWithBase:a.baseURL serverName:a.serverName];
            [p frkPush:JFSignInScreen()];
            return;
        }
        JFOpenProfile(p, a);
    };
    if (!a.hasPin) { open(); return; }
    [self frkPush:[[FRKPinPad alloc] initWithTitle:[NSString stringWithFormat:@"Enter the PIN for %@", a.userName]
                                           account:a mode:FRKPinVerify done:^(NSString *pin) { open(); }]];
}

- (void)frkManage:(FRKProfile *)profile {
    JFAccount *a = profile.object;
    __weak JFProfiles *me = self;
    FRKMenu *m = [[FRKMenu alloc] initWithTitle:[NSString stringWithFormat:@"%@ on %@", a.userName, a.serverName ?: a.baseURL]];
    __weak FRKMenu *wm = m;
    m.frkFooter = a.baseURL;
    m.frkItemsBlock = ^NSArray *{
        return @[
            [FRKMenuItem title:@"Profile PIN" value:a.hasPin ? @"On  ›" : @"Off  ›" action:^{
                [wm frkPush:JFPinSettingsScreen(a)];
            }],
            [FRKMenuItem title:@"Remove profile" value:@"" action:^{
                FRKMenu *mm = wm; if (!mm) return;
                void (^confirm)(void) = ^{
                    FRKMenu *c = [[FRKMenu alloc] initWithTitle:[NSString stringWithFormat:@"Remove %@?", a.userName]];
                    c.frkFooter = @"This signs the profile out of its server. You can add it again later.";
                    __weak FRKMenu *wc = c;
                    c.frkItemsBlock = ^NSArray *{
                        return @[[FRKMenuItem title:@"Remove" value:@"" action:^{
                                     [[JFAccounts shared] remove:a];
                                     JFProfiles *p = me; if (p && wc) [[wc stack] popToController:p];
                                 }],
                                 [FRKMenuItem title:@"Cancel" value:@"" action:^{ [wc frkPop]; }]];
                    };
                    [mm frkPush:c];
                };
                if (!a.hasPin) { confirm(); return; }
                [mm frkPush:[[FRKPinPad alloc] initWithTitle:@"Enter the current PIN" account:a mode:FRKPinVerify
                                                        done:^(NSString *pin) { FRKMenu *m2 = wm; if (m2) { [[m2 stack] popToController:m2]; confirm(); } }]];
            }],
        ];
    };
    [self frkPush:m];
}

- (BOOL)frkKey:(FRKKey)key repeat:(BOOL)isRepeat {
    if (key == FRKKeyMenu) { JFMenuExit(self); return YES; }
    return [super frkKey:key repeat:isRepeat];
}

@end
