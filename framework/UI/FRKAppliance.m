// The appliance base class: what AppleTV.app loads from Appliances/<Name>.frappliance.
// An app subclasses FRKAppliance, overrides +frkConfig, and names the subclass as NSPrincipalClass.

#import "FRKit.h"

@implementation FRKApplianceConfig
@end

// ---- appliance info ----------------------------------------------------------
@interface FRKApplianceInfo : BRApplianceInfo
@property (nonatomic, strong) FRKApplianceConfig *frkConfig;
@end

@implementation FRKApplianceInfo
- (NSString *)key { return [FRKBundle() bundleIdentifier] ?: _frkConfig.fallbackKey; }
- (NSString *)name { return _frkConfig.name; }
- (id)localizedStringsFileName { return _frkConfig.stringsFileName; }
@end

// ---- top shelf ---------------------------------------------------------------
// Shown above the main menu while our icon is highlighted.
@interface FRKTopShelfController : NSObject
@property (nonatomic, copy) NSString *imageName;
@end

@implementation FRKTopShelfController
- (void)selectCategoryWithIdentifier:(id)identifier {}
- (void)refresh {}
- (id)frkShelf {
    @try {
        BRTopShelfView *shelf = [[BRC(BRTopShelfView) alloc] init];
        NSString *path = _imageName.length ? [FRKBundle() pathForResource:_imageName ofType:@"png"] : nil;
        UIImage *logo = path ? [UIImage imageWithContentsOfFile:path] : nil;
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
        FRKLog(@"top shelf failed: %@", e);
        return nil;
    }
}
- (id)topShelfView { return [self frkShelf]; }
- (id)mainMenuShelfView { return [self frkShelf]; }
@end

// ---- appliance ---------------------------------------------------------------
@implementation FRKAppliance {
    FRKTopShelfController *_frkShelf;
    NSArray *_frkCategories;
    FRKApplianceInfo *_frkInfo;
    FRKApplianceConfig *_frkConfig;
}

+ (FRKApplianceConfig *)frkConfig { return [[FRKApplianceConfig alloc] init]; }

- (id)init { return [self initWithApplianceInfo:nil]; }

- (id)initWithApplianceInfo:(id)info {
    if (!FRKRuntimeReady()) return nil;
    if ((self = [super initWithApplianceInfo:info])) {
        _frkConfig = [[self class] frkConfig];
        _frkShelf = [[FRKTopShelfController alloc] init];
        _frkShelf.imageName = _frkConfig.topShelfImageName;
        _frkInfo = [[FRKApplianceInfo alloc] init];
        _frkInfo.frkConfig = _frkConfig;
        id cat = [BRC(BRApplianceCategory) categoryWithName:_frkConfig.name identifier:_frkConfig.identifier
                                             preferredOrder:_frkConfig.preferredOrder];
        _frkCategories = cat ? @[cat] : @[];
        FRKLog(@"appliance init info=%@", info);
    }
    return self;
}

- (id)applianceInfo { return _frkInfo; }
- (id)applianceCategories { return _frkCategories; }
- (id)topShelfController { return _frkShelf; }
- (id)identifierForContentAlias:(id)alias { return _frkConfig.identifier; }
- (BOOL)handleObjectSelection:(id)object userInfo:(id)userInfo { return YES; }
- (BOOL)handlePlay:(id)item userInfo:(id)userInfo { return NO; }

- (id)controllerForIdentifier:(id)identifier args:(id)args {
    FRKLog(@"controllerForIdentifier:%@", identifier);
    @try {
        FRKApplianceConfig *cfg = _frkConfig;
        // beigelist would embed whatever we return under its category bar. Show a blank
        // placeholder there and put the real root screen full screen on top; the root screen's
        // Menu handling pops both.
        dispatch_async(dispatch_get_main_queue(), ^{
            id stack = FRKApplicationStack();
            if (cfg.rootScreenClass)
                for (id c in [stack controllers]) if ([c isKindOfClass:cfg.rootScreenClass]) return;
            FRKScreen *root = cfg.makeRootScreen ? cfg.makeRootScreen() : [[cfg.rootScreenClass alloc] init];
            if (root) [stack pushController:root];
        });
        return [[FRKScreen alloc] init];
    } @catch (NSException *e) {
        FRKLog(@"home failed: %@ %@", e, e.callStackSymbols);
        return nil;
    }
}

@end
