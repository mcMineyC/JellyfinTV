// The FRKit gallery appliance: an "Example" icon in the main menu that opens a menu of every component
// and, under each, one scene per feature (see Scenes.m). Build from framework/example with `make`.
// `tools/capture-docs.sh` drives it over SSH to take the screenshots used in docs/images/.

#import "Gallery.h"

static FRKScreen *MakeGroupMenu(NSString *group) {
    FRKMenu *menu = [FRKMenu menuWithTitle:group items:nil];
    __weak FRKMenu *weak = menu;
    menu.frkItemsBlock = ^NSArray *{
        NSMutableArray *items = [NSMutableArray array];
        for (NSDictionary *scene in GalleryScenes()) {
            if (![scene[@"group"] isEqualToString:group]) continue;
            [items addObject:[FRKMenuItem title:scene[@"title"] value:@"›" action:^{
                GallerySceneBuilder build = scene[@"build"];
                [weak frkPush:build()];
            }]];
        }
        return items;
    };
    menu.frkFooter = [NSString stringWithFormat:@"docs/components/%@.md", [group substringFromIndex:3]];
    return menu;
}

static FRKScreen *MakeHome(void) {
    FRKMenu *menu = [FRKMenu menuWithTitle:@"FRKit Gallery" items:nil];
    __weak FRKMenu *weak = menu;
    menu.frkItemsBlock = ^NSArray *{
        NSMutableArray *items = [NSMutableArray array];
        for (NSString *group in GalleryGroups()) {
            [items addObject:[FRKMenuItem title:group value:@"›" action:^{ [weak frkPush:MakeGroupMenu(group)]; }]];
        }
        return items;
    };
    menu.frkFooter = @"One scene per component feature";
    return menu;
}

@interface ExampleAppliance : FRKAppliance
@end

@implementation ExampleAppliance
+ (FRKApplianceConfig *)frkConfig {
    FRKApplianceConfig *c = [[FRKApplianceConfig alloc] init];
    c.name = @"Example";
    c.identifier = @"example";
    c.fallbackKey = @"com.apple.frontrow.appliance.exampletv";
    c.makeRootScreen = ^FRKScreen *{ return MakeHome(); };
    return c;
}
@end

__attribute__((constructor))
static void ExampleInit(void) {
    @autoreleasepool {
        if (!FRKRuntimeStart([FRKConfig configWithAppName:@"ExampleTV"], nil)) return;
        // Debug channel command: `scene <id>` pushes a scene on top of whatever is showing.
        [FRKDebug registerCommand:@"scene" handler:^(NSArray *args) {
            NSDictionary *scene = args.count ? GalleryScene(args[0]) : nil;
            if (!scene) { FRKLog(@"scene: unknown id %@", args.firstObject); return; }
            GallerySceneBuilder build = scene[@"build"];
            [FRKApplicationStack() pushController:build()];
        }];
    }
}
