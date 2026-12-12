// Runtime glue: configuration, logging, re-parenting onto the real BackRow classes, boot-loop guard.

#import "FRKit.h"
#include <sys/stat.h>

// ---- configuration -----------------------------------------------------------
@implementation FRKConfig

+ (instancetype)configWithAppName:(NSString *)appName {
    FRKConfig *c = [[FRKConfig alloc] init];
    c.appName = appName;
    c.logPath = [NSString stringWithFormat:@"/var/mobile/Library/Logs/%@.log", appName];
    c.bootGuardPath = [NSString stringWithFormat:@"/var/mobile/Library/Caches/%@.boot", appName];
    c.debugPrefix = appName.lowercaseString;
    c.imageCacheName = [appName stringByAppendingString:@"Images"];
    c.maxBootFailures = 3;
    return c;
}

@end

static FRKConfig *gConfig;
FRKConfig *FRKRuntimeConfig(void) { return gConfig; }

// ---- logging -----------------------------------------------------------------
void FRKLog(NSString *fmt, ...) {
    va_list ap; va_start(ap, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    NSString *tag = gConfig.appName ?: @"FRKit";
    NSLog(@"[%@] %@", tag, msg);
    NSString *path = gConfig.logPath;
    if (!path.length) return;
    static dispatch_queue_t q; static dispatch_once_t once;
    dispatch_once(&once, ^{
        q = dispatch_queue_create("frk.log", DISPATCH_QUEUE_SERIAL);
        struct stat st;
        if (stat(path.fileSystemRepresentation, &st) == 0 && st.st_size > 512 * 1024) unlink(path.fileSystemRepresentation);
    });
    NSTimeInterval t = [NSDate timeIntervalSinceReferenceDate];
    dispatch_async(q, ^{
        FILE *f = fopen(path.fileSystemRepresentation, "a");
        if (!f) return;
        fprintf(f, "%.3f %s\n", t, msg.UTF8String);
        fclose(f);
    });
}

// ---- bundle and stack --------------------------------------------------------
@interface FRKBundleAnchor : NSObject
@end
@implementation FRKBundleAnchor
@end

NSBundle *FRKBundle(void) { return [NSBundle bundleForClass:[FRKBundleAnchor class]]; }

BRControllerStack *FRKApplicationStack(void) {
    @try {
        id mgr = [BRC(BRApplicationStackManager) performSelector:@selector(singleton)];
        return [mgr performSelector:@selector(stack)];
    } @catch (NSException *e) { return nil; }
}

// ---- re-parenting ------------------------------------------------------------
// objc2 class layout: { isa, superclass, cache..., data }. We overwrite the superclass slot of the
// class and its metaclass while the class is still unrealized (nothing has messaged it yet), so the
// runtime computes ivar offsets and method caches against the real BackRow superclass.
BOOL FRKReparent(void *clsSym, void *metaSym, const char *name, const char *superName) {
    Class realSuper = objc_getClass(superName);
    if (!realSuper) { FRKLog(@"reparent %s: missing %s", name, superName); return NO; }
    ((void **)clsSym)[1] = (__bridge void *)realSuper;
    ((void **)metaSym)[1] = (__bridge void *)object_getClass(realSuper);
    return YES;
}

static BOOL gReady = NO;
static NSUncaughtExceptionHandler *gPrevHandler;

static void FRKUncaught(NSException *e) {
    // Written synchronously: the process is about to die.
    FILE *f = gConfig.logPath.length ? fopen(gConfig.logPath.fileSystemRepresentation, "a") : NULL;
    if (f) {
        fprintf(f, "UNCAUGHT %s: %s\n%s\n", e.name.UTF8String, e.reason.UTF8String,
                [[e.callStackSymbols componentsJoinedByString:@"\n"] UTF8String]);
        fclose(f);
    }
    if (gPrevHandler) gPrevHandler(e);
}

BOOL FRKRuntimeReady(void) { return gReady; }

BOOL FRKRuntimeStart(FRKConfig *config, BOOL (^extra)(void)) {
    gConfig = config;
    NSString *guard = config.bootGuardPath;
    // Boot-loop guard: if we were loaded N times without surviving 30 s, stay inert so a bug here
    // cannot take the whole Apple TV UI down.
    if (guard.length) {
        int boots = 0;
        FILE *f = fopen(guard.fileSystemRepresentation, "r");
        if (f) { fscanf(f, "%d", &boots); fclose(f); }
        if (boots >= (config.maxBootFailures > 0 ? config.maxBootFailures : 3)) {
            NSLog(@"[%@] disabled after %d failed starts; delete %@ to re-enable", config.appName, boots, guard);
            return NO;
        }
        f = fopen(guard.fileSystemRepresentation, "w");
        if (f) { fprintf(f, "%d\n", boots + 1); fclose(f); }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            unlink(guard.fileSystemRepresentation);
        });
    }

    BOOL ok = YES;
    ok &= FRK_REPARENT(FRKApplianceInfo, BRApplianceInfo);
    ok &= FRK_REPARENT(FRKAppliance, BRBaseAppliance);
    ok &= FRK_REPARENT(FRKScreen, BRController);
    if (extra) ok &= extra();
    gReady = ok;
    FRKImages.diskCacheName = config.imageCacheName;
    gPrevHandler = NSGetUncaughtExceptionHandler();
    NSSetUncaughtExceptionHandler(FRKUncaught);
    if (ok) [FRKDebug start];

    Class a = objc_getClass("FRKAppliance"), s = objc_getClass("FRKScreen");
    FRKLog(@"loaded: ok=%d FRKAppliance<%s FRKScreen<%s os=%@", ok,
           class_getName(class_getSuperclass(a)), class_getName(class_getSuperclass(s)),
           [BRC(ATVVersionInfo) currentOSVersion]);
    return ok;
}
