# FRKit

A source-level toolkit for building Apple TV 3 appliances (Apple TV Software 7.x, iOS 8.4.x, armv7, jailbroken) on top of BackRow. It was factored out of JellyfinTV: everything in that app that is not Jellyfin-specific lives here, configured with blocks instead of subclassing.

## What's in it

| Folder | Provides |
|---|---|
| `Core/` | Runtime start-up and boot-loop guard, logging, theme and 720p-scaled metrics, BackRow declarations |
| `UI/` | `FRKScreen` base class, menu, keyboard, PIN pad, tile, paged poster grid, image loader, appliance base class |
| `Net/` | JSON HTTP client, WebSocket (RFC 6455), reconnecting WebSocket client, UDP broadcast discovery |
| `Storage/` | `FRKSettings` (plist with defaults) and `FRKJSONStore` (atomic JSON file) |
| `Debug/` | SSH-driven debug channel: screenshots, key presses, custom commands |
| `example/` | A minimal working appliance |
| `docs/` | Full documentation |

Class and function prefix is `FRK`. Members of screen subclasses use `frk`, because a BackRow controller is a UIView with many private members.

## Quick start

1. Include the build rules in your Makefile, after defining `SDK`, `CFLAGS` and `OBJS`:

   ```make
   FRK_DIR := framework
   include $(FRK_DIR)/framework.mk
   CFLAGS  += $(FRK_CFLAGS)
   OBJS    += $(FRK_OBJS)
   ```

2. Import the umbrella header:

   ```objc
   #import "FRKit.h"
   ```

3. Subclass `FRKAppliance`, name it as `NSPrincipalClass` in `Info.plist`, and start the runtime from a constructor:

   ```objc
   @interface MyAppliance : FRKAppliance
   @end

   @implementation MyAppliance
   + (FRKApplianceConfig *)frkConfig {
       FRKApplianceConfig *c = [[FRKApplianceConfig alloc] init];
       c.name = @"My App";
       c.identifier = @"myapp";
       c.fallbackKey = @"com.apple.frontrow.appliance.myapp";
       c.makeRootScreen = ^FRKScreen *{
           return [FRKMenu menuWithTitle:@"Hello" items:^NSArray *{
               return @[[FRKMenuItem title:@"Say hi" value:nil action:^{ FRKToastNext(@"Hi"); }]];
           }];
       };
       return c;
   }
   @end

   __attribute__((constructor))
   static void MyAppInit(void) {
       @autoreleasepool { FRKRuntimeStart([FRKConfig configWithAppName:@"MyApp"], nil); }
   }
   ```

A complete version, with settings, keyboard, PIN pad and a paged grid, is in `example/`.

## Requirements

- Xcode Command Line Tools and `ldid`
- The iOS 9.3 SDK, fetched by the repository's `tools/setup-sdk.sh` into `vendor/sdk`
- A jailbroken Apple TV 3 to run it on

The toolkit is compiled into your appliance bundle; there is no separate library to install.

## Documentation

Start with [docs/README.md](docs/README.md). Topics: getting started, architecture, screens and callbacks, widgets, networking, storage, theming and images, debugging, and migrating from the old `JF*` names.

## Status

Compile-checked (syntax and type, clang against the iOS 9.3 SDK, 0 errors and 0 warnings via `bash tools/check-compile.sh`), but not yet run on a device. See `REFACTOR_PROGRESS.md` in the repository root for the on-device checklist.
