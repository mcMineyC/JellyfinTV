// Runtime glue: placeholder superclasses, re-parenting onto the real BackRow
// classes, logging, and a boot-loop guard.

#import "JF.h"
#include <sys/stat.h>

// ---- placeholder superclasses ----------------------------------------------
// These exist only so the bundle links and so the ObjC runtime accepts our
// subclasses when the image is mapped. They are never instantiated.
@implementation BRControl
- (BOOL)brEventAction:(BREvent *)e { return NO; }
- (void)layoutSubcontrols {}
- (void)controlWasActivated {}
- (void)controlWasDeactivated {}
- (void)setAcceptsFocus:(BOOL)a {}
@end
@implementation BRController
- (id)init { return [super init]; }
- (void)wasPushed {}
- (void)wasPopped {}
- (void)wasBuried {}
- (void)wasExhumed {}
- (BRControllerStack *)stack { return nil; }
- (BOOL)recreateOnReselect { return NO; }
@end
@implementation BRApplianceInfo
- (NSString *)key { return nil; }
- (NSString *)name { return nil; }
- (NSDictionary *)info { return nil; }
@end
@implementation BRBaseAppliance
- (id)init { return [super init]; }
- (id)initWithApplianceInfo:(id)info { return [super init]; }
- (id)applianceInfo { return nil; }
@end

// ---- logging ---------------------------------------------------------------
#define JF_LOG_PATH "/var/mobile/Library/Logs/JellyfinTV.log"

void JFLog(NSString *fmt, ...) {
    va_list ap; va_start(ap, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    NSLog(@"[JellyfinTV] %@", msg);
    static dispatch_queue_t q; static dispatch_once_t once;
    dispatch_once(&once, ^{
        q = dispatch_queue_create("jf.log", DISPATCH_QUEUE_SERIAL);
        struct stat st;
        if (stat(JF_LOG_PATH, &st) == 0 && st.st_size > 512 * 1024) unlink(JF_LOG_PATH);
    });
    NSTimeInterval t = [NSDate timeIntervalSinceReferenceDate];
    dispatch_async(q, ^{
        FILE *f = fopen(JF_LOG_PATH, "a");
        if (!f) return;
        fprintf(f, "%.3f %s\n", t, msg.UTF8String);
        fclose(f);
    });
}

// ---- re-parenting ------------------------------------------------------------
// objc2 class layout: { isa, superclass, cache..., data }. We overwrite the
// superclass slot of the class and its metaclass while the class is still
// unrealized (nothing has messaged it yet), so the runtime computes ivar
// offsets and method caches against the real BackRow superclass.
static BOOL JFReparent(void *clsSym, void *metaSym, const char *name, const char *superName) {
    Class realSuper = objc_getClass(superName);
    if (!realSuper) { JFLog(@"reparent %s: missing %s", name, superName); return NO; }
    ((void **)clsSym)[1] = (__bridge void *)realSuper;
    ((void **)metaSym)[1] = (__bridge void *)object_getClass(realSuper);
    return YES;
}

#define JF_REPARENT(cls, sup) do { \
    extern void *jf_c_##cls __asm("_OBJC_CLASS_$_" #cls); \
    extern void *jf_m_##cls __asm("_OBJC_METACLASS_$_" #cls); \
    ok &= JFReparent(&jf_c_##cls, &jf_m_##cls, #cls, #sup); } while (0)

static BOOL gReady = NO;
static NSUncaughtExceptionHandler *gPrevHandler;
static void JFUncaught(NSException *e) {
    // Written synchronously: the process is about to die.
    FILE *f = fopen("/var/mobile/Library/Logs/JellyfinTV.log", "a");
    if (f) {
        fprintf(f, "UNCAUGHT %s: %s\n%s\n", e.name.UTF8String, e.reason.UTF8String,
                [[e.callStackSymbols componentsJoinedByString:@"\n"] UTF8String]);
        fclose(f);
    }
    if (gPrevHandler) gPrevHandler(e);
}
BOOL JFRuntimeReady(void) { return gReady; }

#define JF_BOOT_PATH "/var/mobile/Library/Caches/JellyfinTV.boot"

__attribute__((constructor)) static void JFRuntimeInit(void) {
    @autoreleasepool {
        // Boot-loop guard: if we were loaded 3 times without surviving 30s,
        // stay inert so a bug here cannot take the whole Apple TV UI down.
        int boots = 0;
        FILE *f = fopen(JF_BOOT_PATH, "r");
        if (f) { fscanf(f, "%d", &boots); fclose(f); }
        if (boots >= 3) {
            NSLog(@"[JellyfinTV] disabled after %d failed starts; delete %s to re-enable", boots, JF_BOOT_PATH);
            return;
        }
        f = fopen(JF_BOOT_PATH, "w");
        if (f) { fprintf(f, "%d\n", boots + 1); fclose(f); }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            unlink(JF_BOOT_PATH);
        });

        BOOL ok = YES;
        JF_REPARENT(JFApplianceInfo, BRApplianceInfo);
        JF_REPARENT(JFAppliance, BRBaseAppliance);
        JF_REPARENT(JFScreen, BRController);
        gReady = ok;
        if (ok) { extern void JFDebugStart(void); JFDebugStart(); }
        gPrevHandler = NSGetUncaughtExceptionHandler();
        NSSetUncaughtExceptionHandler(JFUncaught);

        Class a = objc_getClass("JFAppliance"), s = objc_getClass("JFScreen");
        JFLog(@"loaded: ok=%d JFAppliance<%s JFScreen<%s os=%@", ok,
              class_getName(class_getSuperclass(a)), class_getName(class_getSuperclass(s)),
              [BRC(ATVVersionInfo) currentOSVersion]);
    }
}
