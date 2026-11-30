// The appliance: what AppleTV.app loads from Appliances/JellyfinTV.frappliance.

#import "JF.h"

@interface JFBundleAnchor : NSObject
@end
@implementation JFBundleAnchor
@end

NSBundle *JFBundle(void) { return [NSBundle bundleForClass:[JFBundleAnchor class]]; }

// ---- appliance info ----------------------------------------------------------
@interface JFApplianceInfo : BRApplianceInfo
@end

@implementation JFApplianceInfo
- (NSString *)key { return [JFBundle() bundleIdentifier] ?: @"com.apple.frontrow.appliance.jellyfintv"; }
- (NSString *)name { return @"Jellyfin"; }
- (id)localizedStringsFileName { return @"jellyfintv"; }
@end

// ---- top shelf ---------------------------------------------------------------
// Shown above the main menu while our icon is highlighted.
@interface JFTopShelfController : NSObject
@end

@implementation JFTopShelfController
- (void)selectCategoryWithIdentifier:(id)identifier {}
- (void)refresh {}
- (id)jfShelf {
    @try {
        BRTopShelfView *shelf = [[BRC(BRTopShelfView) alloc] init];
        UIImage *logo = [UIImage imageWithContentsOfFile:[JFBundle() pathForResource:@"TopShelf" ofType:@"png"]];
        if (logo && [shelf respondsToSelector:@selector(setCustomLogoControl:)]) {
            BRControl *holder = [[BRC(BRControl) alloc] init];
            UIImageView *iv = [[UIImageView alloc] initWithImage:logo];
            iv.contentMode = UIViewContentModeScaleAspectFit;
            iv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            holder.frame = CGRectMake(0, 0, logo.size.width, logo.size.height);
            iv.frame = holder.bounds;
            [holder addSubview:iv];
            [shelf setCustomLogoControl:holder];
        }
        return shelf;
    } @catch (NSException *e) {
        JFLog(@"top shelf failed: %@", e);
        return nil;
    }
}
- (id)topShelfView { return [self jfShelf]; }
- (id)mainMenuShelfView { return [self jfShelf]; }
@end

// ---- appliance ---------------------------------------------------------------
@interface JFAppliance : BRBaseAppliance
@end

@implementation JFAppliance {
    JFTopShelfController *_jfShelf;
    NSArray *_jfCategories;
    JFApplianceInfo *_jfInfo;
}

- (id)init { return [self initWithApplianceInfo:nil]; }

- (id)initWithApplianceInfo:(id)info {
    if (!JFRuntimeReady()) return nil;
    if ((self = [super initWithApplianceInfo:info])) {
        _jfShelf = [[JFTopShelfController alloc] init];
        _jfInfo = [[JFApplianceInfo alloc] init];
        id cat = [BRC(BRApplianceCategory) categoryWithName:@"Jellyfin" identifier:@"jellyfin" preferredOrder:0];
        _jfCategories = cat ? @[cat] : @[];
        JFLog(@"appliance init info=%@", info);
    }
    return self;
}

- (id)applianceInfo { return _jfInfo; }
- (id)applianceCategories { return _jfCategories; }
- (id)topShelfController { return _jfShelf; }
- (id)identifierForContentAlias:(id)alias { return @"jellyfin"; }
- (BOOL)handleObjectSelection:(id)object userInfo:(id)userInfo { return YES; }
- (BOOL)handlePlay:(id)item userInfo:(id)userInfo { return NO; }

- (id)controllerForIdentifier:(id)identifier args:(id)args {
    JFLog(@"controllerForIdentifier:%@", identifier);
    @try {
        // beigelist would embed whatever we return under its category bar. Show
        // a blank placeholder there and put the real home screen full screen on
        // top; the Menu handlers of JFProfiles and JFHome pop both.
        dispatch_async(dispatch_get_main_queue(), ^{
            id stack = [[BRC(BRApplicationStackManager) performSelector:@selector(singleton)] performSelector:@selector(stack)];
            for (id c in [stack controllers]) if ([c isKindOfClass:[JFProfiles class]]) return;
            [stack pushController:[[JFProfiles alloc] init]];
        });
        return [[JFScreen alloc] init];
    } @catch (NSException *e) {
        JFLog(@"home failed: %@ %@", e, e.callStackSymbols);
        return nil;
    }
}

@end
