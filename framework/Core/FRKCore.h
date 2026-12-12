// FRKit core: runtime start-up, logging, theme and metrics.
// See docs/02-architecture.md and docs/07-theming-and-images.md.

#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import "FRKBackRow.h"

// ---- logging -----------------------------------------------------------------
// Writes to NSLog and, once FRKRuntimeStart has run, to the app's log file.
void FRKLog(NSString *fmt, ...) NS_FORMAT_FUNCTION(1, 2);

// ---- runtime -----------------------------------------------------------------
@interface FRKConfig : NSObject
// Short identifier, e.g. @"MyApp". Everything below derives from it unless set.
@property (nonatomic, copy) NSString *appName;
@property (nonatomic, copy) NSString *logPath;          // /var/mobile/Library/Logs/<appName>.log
@property (nonatomic, copy) NSString *bootGuardPath;    // /var/mobile/Library/Caches/<appName>.boot
@property (nonatomic, copy) NSString *debugPrefix;      // lowercased appName; files are Caches/<prefix>debug, <prefix>cmd ...
@property (nonatomic, copy) NSString *imageCacheName;   // <appName>Images (disk cache folder of FRKImages)
@property (nonatomic) NSInteger maxBootFailures;        // 3: loads that did not survive 30 s before the app disables itself
+ (instancetype)configWithAppName:(NSString *)appName;
@end

// Call once from an `__attribute__((constructor))` function in the appliance bundle.
// - boot-loop guard (the app stays inert after `maxBootFailures` crashed starts)
// - re-parents FRKScreen, FRKAppliance and FRKApplianceInfo onto the real BackRow classes
// - installs the uncaught-exception logger, starts the debug channel if its flag file exists
// `extra` (optional) runs before the toolkit is marked ready; use FRK_REPARENT there for your own
// direct BackRow subclasses. Returns NO when the app must stay inert.
BOOL FRKRuntimeStart(FRKConfig *config, BOOL (^extra)(void));
BOOL FRKRuntimeReady(void);
FRKConfig *FRKRuntimeConfig(void);
NSBundle *FRKBundle(void);                      // the appliance bundle
BRControllerStack *FRKApplicationStack(void);   // the stack of the Apple TV UI (may be nil)

// objc2 class layout: { isa, superclass, ... }. Overwrites the superclass of a class that is still
// unrealized. Use through FRK_REPARENT(MyClass, BRSuperclass).
BOOL FRKReparent(void *clsSym, void *metaSym, const char *name, const char *superName);
#define FRK_REPARENT(cls, sup) ({ \
    extern void *frk_c_##cls __asm("_OBJC_CLASS_$_" #cls); \
    extern void *frk_m_##cls __asm("_OBJC_METACLASS_$_" #cls); \
    FRKReparent(&frk_c_##cls, &frk_m_##cls, #cls, #sup); })

// ---- theme & metrics ---------------------------------------------------------
// All layout is authored for a 1280x720 canvas and scaled to the real interface.
@interface FRKTheme : NSObject
+ (FRKTheme *)shared;
@property (nonatomic, strong) UIColor *background, *card, *accent, *text, *dim;
// Named fonts on purpose: the system UI font has no usable glyphs inside AppleTV.app on 8.4.x.
@property (nonatomic, copy) NSString *regularFontName, *mediumFontName, *lightFontName;
@property (nonatomic) CGFloat designHeight;     // 720
@end

CGSize FRKScreenSize(void);
CGFloat FRKP(CGFloat v);                        // scale a 720p design value
UIFont *FRKFont(CGFloat size);                  // size in 720p points
UIFont *FRKBoldFont(CGFloat size);
UIFont *FRKLightFont(CGFloat size);
UIColor *FRKRGB(uint32_t hex);
UILabel *FRKLabel(UIFont *font, UIColor *color, NSInteger lines);

#define FRKColorBG     ([FRKTheme shared].background)
#define FRKColorCard   ([FRKTheme shared].card)
#define FRKColorAccent ([FRKTheme shared].accent)
#define FRKColorText   ([FRKTheme shared].text)
#define FRKColorDim    ([FRKTheme shared].dim)
