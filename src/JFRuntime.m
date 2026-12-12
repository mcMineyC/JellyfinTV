// App start-up: configures the toolkit runtime when AppleTV.app loads the bundle.

#import "JF.h"

__attribute__((constructor))
static void JFRuntimeInit(void) {
    @autoreleasepool {
        FRKConfig *config = [FRKConfig configWithAppName:@"JellyfinTV"];
        config.debugPrefix = @"jf";             // Caches/jfdebug, jfcmd, jfsnap.jpg: what tools/drive.sh expects
        FRKRuntimeStart(config, nil);

        // App-specific debug commands (the toolkit provides snap, key, hold, wait, stack).
        [FRKDebug registerCommand:@"open" handler:^(NSArray *args) {
            [FRKApplicationStack() pushController:[[JFProfiles alloc] init]];     // the profile switcher
        }];
        [FRKDebug registerCommand:@"vframe" handler:^(NSArray *args) {
            [[NSNotificationCenter defaultCenter] postNotificationName:@"JFDebugVideoFrame" object:nil];
        }];
    }
}
