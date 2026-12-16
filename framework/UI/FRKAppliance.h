// FRKAppliance: the main-menu entry. See docs/components/Appliance.md.
// Subclass it, override +frkConfig, and name the subclass as NSPrincipalClass in Info.plist.

#import "UI/FRKScreen.h"

@interface FRKApplianceConfig : NSObject
@property (nonatomic, copy) NSString *name;                // main menu name
@property (nonatomic, copy) NSString *identifier;          // category identifier, e.g. @"myapp"
@property (nonatomic, copy) NSString *fallbackKey;         // appliance key if the bundle has no identifier
@property (nonatomic, copy) NSString *stringsFileName;     // optional
@property (nonatomic, copy) NSString *topShelfImageName;   // optional PNG (without extension) in the bundle
@property (nonatomic) float preferredOrder;
// The first screen. Pushed full screen when the menu entry is selected, unless one is already there.
@property (nonatomic) Class rootScreenClass;
@property (nonatomic, copy) FRKScreen *(^makeRootScreen)(void);   // alternative to the class
@end

@interface FRKAppliance : BRBaseAppliance
+ (FRKApplianceConfig *)frkConfig;
@end
