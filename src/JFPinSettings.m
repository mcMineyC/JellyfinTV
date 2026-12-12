// Profile PIN: adapts the toolkit's PIN pad (framework/UI/FRKPinPad.m) to a JFAccount, plus the
// screen where a PIN is set, changed or removed.

#import "JF.h"

@implementation FRKPinPad (JFAccount)

- (instancetype)initWithTitle:(NSString *)title account:(JFAccount *)account mode:(FRKPinMode)mode
                         done:(void (^)(NSString *pin))done {
    return [self initWithTitle:title mode:mode
                      validate:^BOOL(NSString *pin) { return [account checkPin:pin]; }
                          done:done];
}

@end

JFScreen *JFPinSettingsScreen(JFAccount *account) {
    FRKMenu *m = [[FRKMenu alloc] initWithTitle:[NSString stringWithFormat:@"PIN for %@", account.userName]];
    __weak FRKMenu *wm = m;
    m.frkFooter = @"The PIN is asked for when this profile is chosen. It doesn't change the account's Jellyfin password.";
    // Back to this menu once a PIN screen is done.
    void (^back)(NSString *) = ^(NSString *toast) {
        FRKMenu *mm = wm; if (!mm) return;
        [[mm stack] popToController:mm];
        [mm frkReload];
        if (toast) [mm frkToast:toast];
    };
    void (^choose)(void) = ^{
        FRKMenu *mm = wm; if (!mm) return;
        [mm frkPush:[[FRKPinPad alloc] initWithTitle:@"Choose a PIN" account:account mode:FRKPinNew done:^(NSString *pin) {
            [account setPin:pin];
            [[JFAccounts shared] save];
            back(@"PIN saved.");
        }]];
    };
    // Changing or removing an existing PIN needs the current one first.
    void (^verified)(void (^)(void)) = ^(void (^then)(void)) {
        FRKMenu *mm = wm; if (!mm) return;
        [mm frkPush:[[FRKPinPad alloc] initWithTitle:@"Enter the current PIN" account:account mode:FRKPinVerify done:^(NSString *pin) {
            FRKMenu *m2 = wm; if (!m2) return;
            [[m2 stack] popToController:m2];
            dispatch_async(dispatch_get_main_queue(), then);
        }]];
    };
    m.frkItemsBlock = ^NSArray *{
        if (!account.hasPin)
            return @[[FRKMenuItem title:@"Set a PIN" value:@"" action:choose]];
        return @[
            [FRKMenuItem title:@"Change PIN" value:@"" action:^{ verified(choose); }],
            [FRKMenuItem title:@"Remove PIN" value:@"" action:^{
                verified(^{ [account setPin:nil]; [[JFAccounts shared] save]; back(@"PIN removed."); });
            }],
        ];
    };
    return m;
}
