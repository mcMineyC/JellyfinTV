// The appliance: what AppleTV.app loads from Appliances/JellyfinTV.frappliance.
// All the BackRow plumbing is in the toolkit's FRKAppliance; this only describes the app.

#import "JF.h"

@interface JFAppliance : FRKAppliance
@end

@implementation JFAppliance

+ (FRKApplianceConfig *)frkConfig {
    FRKApplianceConfig *c = [[FRKApplianceConfig alloc] init];
    c.name = @"Jellyfin";
    c.identifier = @"jellyfin";
    c.fallbackKey = @"com.apple.frontrow.appliance.jellyfintv";
    c.stringsFileName = @"jellyfintv";
    c.topShelfImageName = @"TopShelf";
    c.rootScreenClass = [JFProfiles class];
    return c;
}

@end
