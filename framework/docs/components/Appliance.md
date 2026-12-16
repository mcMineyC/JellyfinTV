# FRKAppliance

The main-menu entry: what AppleTV.app loads from `Appliances/<Name>.frappliance`. Subclass it, override
`+frkConfig`, and name the subclass as `NSPrincipalClass` in `Info.plist`. Selecting the icon opens your
root screen full screen.

`#import "UI/FRKAppliance.h"` (or `FRKit.h`). Gallery: the "Example" icon itself.

## Screenshot

![main menu with the Example icon](../images/appliance.png)

The main menu with the example's icon. (The capture script does not move the highlight, so another entry
may be focused.)

## Example

```objc
@interface MyAppliance : FRKAppliance
@end

@implementation MyAppliance
+ (FRKApplianceConfig *)frkConfig {
    FRKApplianceConfig *c = [[FRKApplianceConfig alloc] init];
    c.name = @"My App";                                          // label under the icon
    c.identifier = @"myapp";                                     // category identifier
    c.fallbackKey = @"com.apple.frontrow.appliance.myapp";       // used if the bundle has no identifier
    c.topShelfImageName = @"TopShelf";                           // optional TopShelf.png in the bundle
    c.preferredOrder = 2;
    c.makeRootScreen = ^FRKScreen *{ return [[MyHome alloc] init]; };     // or: c.rootScreenClass = [MyHome class];
    return c;
}
@end

__attribute__((constructor))
static void MyAppInit(void) {
    @autoreleasepool { FRKRuntimeStart([FRKConfig configWithAppName:@"MyApp"], nil); }
}
```

## Features

| Feature | Details |
|---|---|
| Name and identifier | `name`, `identifier`; one category, so one icon |
| Bundle key | the bundle identifier from `Info.plist`, else `fallbackKey` |
| Root screen | `makeRootScreen` (a block) or `rootScreenClass`; pushed full screen when the entry is selected |
| Only one copy | with `rootScreenClass`, selecting the icon while an instance is already on the stack doesn't push another |
| Top shelf | `topShelfImageName` names a PNG in the bundle shown above the menu while the icon is highlighted |
| Icon | `AppIcon.png` in the bundle; `tools/install.sh` (and the example Makefile) copy it where the main menu reads it |
| Ordering | `preferredOrder` |
| Strings | `stringsFileName` for a localised strings file |
| Boot safety | the appliance returns nil if `FRKRuntimeStart` didn't succeed, so a crash loop leaves the Apple TV UI alone (see `02-architecture.md`) |

## Notes

- BackRow embeds whatever the appliance returns under its category bar. The appliance returns a blank
  placeholder and pushes your real root screen on top; the root screen's Menu handling pops both.
- `FRKRuntimeStart` must run from a constructor so the toolkit classes are reparented onto BackRow before
  AppleTV.app uses them.
