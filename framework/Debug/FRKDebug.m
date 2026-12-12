// Development-only remote control over SSH. Inactive unless <Caches>/<prefix>debug exists.
// Commands are written one per line to <Caches>/<prefix>cmd and run in order:
//   snap                    screenshot -> <Caches>/<prefix>snap.jpg
//   key <action>            press+release a remote action (BRRemoteAction code)
//   hold <action> <seconds>
//   wait <seconds>
//   stack                   log the controller stack
// plus whatever the app registered with +registerCommand:handler:.
// <prefix>cmd.done is written when a batch finishes. tools/drive.sh wraps this from the Mac.

#import "FRKit.h"
#include <dlfcn.h>
#include <objc/message.h>

static NSMutableDictionary *gCommands;
static BOOL gEnabled;

static NSString *FRKDbgPath(NSString *suffix) {
    return [NSString stringWithFormat:@"/var/mobile/Library/Caches/%@%@", FRKRuntimeConfig().debugPrefix ?: @"frk", suffix];
}

static void FRKDbgPost(int action, int value) {
    id ev = ((id (*)(Class, SEL, int, int))objc_msgSend)(BRC(BREvent), @selector(eventWithAction:value:), action, value);
    id app = [BRC(BRApplication) performSelector:@selector(sharedApplication)];
    [app performSelector:@selector(postEvent:) withObject:ev];
}

static void FRKDbgSnap(void) {
    UIImage *img = nil;
    UIImage *(*create)(void) = dlsym(RTLD_DEFAULT, "_UICreateScreenUIImage");
    if (create) img = CFBridgingRelease((__bridge CFTypeRef)create());
    if (!img) {
        CGImageRef (*get)(void) = dlsym(RTLD_DEFAULT, "UIGetScreenImage");
        if (get) { CGImageRef r = get(); if (r) { img = [UIImage imageWithCGImage:r]; CGImageRelease(r); } }
    }
    if (!img) {
        CALayer *root = [BRC(BRWindow) performSelector:@selector(rootLayer)];
        CGSize s = root.bounds.size;
        UIGraphicsBeginImageContextWithOptions(s, YES, 1);
        [root renderInContext:UIGraphicsGetCurrentContext()];
        img = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
    }
    [UIImageJPEGRepresentation(img, 0.6) writeToFile:FRKDbgPath(@"snap.jpg") atomically:YES];
    FRKLog(@"dbg snap %@", NSStringFromCGSize(img.size));
}

static void FRKDbgPoll(void);

static void FRKDbgRun(NSArray *lines, NSUInteger i) {
    if (i >= lines.count) {
        [@"done" writeToFile:FRKDbgPath(@"cmd.done") atomically:YES encoding:NSUTF8StringEncoding error:nil];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 0.3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ FRKDbgPoll(); });
        return;
    }
    NSMutableArray *w = [[[lines[i] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]
                          componentsSeparatedByString:@" "] mutableCopy];
    NSString *c = w[0];
    [w removeObjectAtIndex:0];
    double delay = 0.35;
    @try {
        void (^custom)(NSArray *) = gCommands[c];
        if ([c isEqualToString:@"snap"]) FRKDbgSnap();
        else if ([c isEqualToString:@"key"] && w.count > 0) {
            int a = [w[0] intValue];
            FRKDbgPost(a, 1);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 0.08 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ FRKDbgPost(a, 0); });
        } else if ([c isEqualToString:@"hold"] && w.count > 1) {
            int a = [w[0] intValue]; double s = [w[1] doubleValue];
            FRKDbgPost(a, 1);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, s * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ FRKDbgPost(a, 0); });
            delay = s + 0.3;
        } else if ([c isEqualToString:@"wait"] && w.count > 0) delay = [w[0] doubleValue];
        else if ([c isEqualToString:@"stack"]) FRKLog(@"dbg stack %@", [FRKApplicationStack() controllers]);
        else if (custom) custom(w);
        else if (c.length) FRKLog(@"dbg unknown command %@", lines[i]);
    } @catch (NSException *e) {
        FRKLog(@"dbg %@ failed: %@", lines[i], e);
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delay * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ FRKDbgRun(lines, i + 1); });
}

static void FRKDbgPoll(void) {
    NSString *cmdPath = FRKDbgPath(@"cmd");
    NSString *cmd = [NSString stringWithContentsOfFile:cmdPath encoding:NSUTF8StringEncoding error:nil];
    if (cmd) {
        [[NSFileManager defaultManager] removeItemAtPath:cmdPath error:nil];
        [[NSFileManager defaultManager] removeItemAtPath:FRKDbgPath(@"cmd.done") error:nil];
        FRKDbgRun([cmd componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]], 0);
        return;   // FRKDbgRun reschedules polling when the batch finishes
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 0.3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ FRKDbgPoll(); });
}

@implementation FRKDebug

+ (void)registerCommand:(NSString *)name handler:(void (^)(NSArray *))handler {
    if (!gCommands) gCommands = [NSMutableDictionary dictionary];
    gCommands[name] = [handler copy];
}

+ (BOOL)enabled { return gEnabled; }

+ (void)start {
    if (access(FRKDbgPath(@"debug").fileSystemRepresentation, F_OK) != 0) return;
    gEnabled = YES;
    FRKLog(@"debug channel active");
    dispatch_async(dispatch_get_main_queue(), ^{ FRKDbgPoll(); });
}

@end
