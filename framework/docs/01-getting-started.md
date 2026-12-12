# 01 Getting started

## Build

Add the toolkit to your appliance Makefile after defining `SDK`, `CFLAGS` and `OBJS`:

```make
FRK_DIR  := framework
include $(FRK_DIR)/framework.mk
CFLAGS   += $(FRK_CFLAGS)      # -I$(FRK_DIR)
OBJS     += $(FRK_OBJS)        # every framework/*/*.m, built into build/obj/frk/
```

Make your own objects depend on `$(FRK_HDRS)` so header edits rebuild them:

```make
build/obj/%.o: src/%.m $(FRK_HDRS) | $(SDK)
	clang $(CFLAGS) -c $< -o $@
```

`framework.mk` only adds a pattern rule for the toolkit objects; it does not touch your default
target. `FRK_LDFLAGS` lists the system frameworks the toolkit needs (Foundation, UIKit,
QuartzCore, CoreGraphics); add them to your link line (JellyfinTV's Makefile already links them).

The toolkit is compiled into your bundle (appliances are single `-bundle` binaries). It is
built with ARC, like the app.

## Info.plist

Point `NSPrincipalClass` at your `FRKAppliance` subclass. The remaining keys are the usual
BackRow appliance keys (`FRApplianceName`, `FRApplianceDataSourceType`, `FRRemoteAppliance`, ...);
copy them from `framework/example/Info.plist`.

## Minimal appliance

```objc
#import "FRKit.h"

@interface MyAppliance : FRKAppliance
@end

@implementation MyAppliance
+ (FRKApplianceConfig *)frkConfig {
    FRKApplianceConfig *c = [[FRKApplianceConfig alloc] init];
    c.name = @"My App";
    c.identifier = @"myapp";
    c.fallbackKey = @"com.apple.frontrow.appliance.myapp";
    c.makeRootScreen = ^FRKScreen *{ return [FRKMenu menuWithTitle:@"Hello" items:^NSArray *{
        return @[[FRKMenuItem title:@"Say hi" value:nil action:^{ FRKToastNext(@"Hi"); }]];
    }]; };
    return c;
}
@end

__attribute__((constructor))
static void MyAppInit(void) {
    @autoreleasepool {
        FRKRuntimeStart([FRKConfig configWithAppName:@"MyApp"], nil);
    }
}
```

`FRKRuntimeStart` must run from a constructor in the bundle so the toolkit classes are
reparented onto BackRow before AppleTV.app uses them. See [02-architecture.md](02-architecture.md).

The complete version is `framework/example/`.
