// Minimal FRKit appliance: an icon in the main menu that opens one screen saying "Hello world!".
// Build from framework/example with `make`. See ../docs/01-getting-started.md.

#import "FRKit.h"

// Menu goes back: an FRKScreen pops itself when no key block handles Menu.
static FRKScreen *MakeHome(void) {
    return [FRKScreen screenWithBuild:^(FRKScreen *screen) {
        CGSize s = screen.frkRoot.bounds.size;

        UILabel *title = FRKLabel(FRKLightFont(36), FRKColorText, 1);
        title.textAlignment = NSTextAlignmentCenter;
        title.text = @"Example";
        title.frame = CGRectMake(0, FRKP(60), s.width, FRKP(48));
        [screen.frkRoot addSubview:title];

        UILabel *hello = FRKLabel(FRKFont(64), FRKColorText, 1);
        hello.textAlignment = NSTextAlignmentCenter;
        hello.text = @"Hello world!";
        hello.frame = CGRectMake(0, (s.height - FRKP(90)) / 2, s.width, FRKP(90));
        [screen.frkRoot addSubview:hello];
    }];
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
        FRKRuntimeStart([FRKConfig configWithAppName:@"ExampleTV"], nil);
    }
}
