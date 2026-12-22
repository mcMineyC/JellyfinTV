// App start-up: configures the toolkit runtime when AppleTV.app loads the bundle.

#import "JF.h"

__attribute__((constructor))
static void JFRuntimeInit(void) {
    @autoreleasepool {
        FRKConfig *config = [FRKConfig configWithAppName:@"JellyfinTV"];
        config.displayName = @"Jellyfin";       // in Now Playing, also in other apps
        config.debugPrefix = @"jf";             // Caches/jfdebug, jfcmd, jfsnap.jpg: what tools/drive.sh expects
        // "Open Jellyfin" in Now Playing. The switcher signs the profile out (and stops its music), so skip it
        // while a profile is active.
        config.makeHomeScreen = ^BRController *{
            return [JFAccounts shared].active ? [[JFHome alloc] init] : [[JFProfiles alloc] init];
        };
        FRKRuntimeStart(config, nil);

        // App-specific debug commands (the toolkit provides snap, key, hold, wait, stack, and FRKPlayer adds vframe).
        [FRKDebug registerCommand:@"open" handler:^(NSArray *args) {
            [FRKApplicationStack() pushController:[[JFProfiles alloc] init]];     // the profile switcher
        }];
    }
}
