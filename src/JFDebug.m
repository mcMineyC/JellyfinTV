// Development-only remote control over SSH. Inactive unless the file
// /var/mobile/Library/Caches/jfdebug exists. Commands are written one per
// line to /var/mobile/Library/Caches/jfcmd and run in order:
//   snap            screenshot -> /var/mobile/Library/Caches/jfsnap.jpg
//   key <action>    press+release a remote action (BRRemoteAction code)
//   hold <action> <seconds>
//   wait <seconds>
//   open            push the Jellyfin profile switcher
//   stack           log the controller stack
// tools/drive.sh wraps this from the Mac.

#import "JF.h"
#include <dlfcn.h>
#include <objc/message.h>

#define JF_DBG_FLAG "/var/mobile/Library/Caches/jfdebug"
#define JF_DBG_CMD  @"/var/mobile/Library/Caches/jfcmd"
#define JF_DBG_SNAP @"/var/mobile/Library/Caches/jfsnap.jpg"
#define JF_DBG_DONE @"/var/mobile/Library/Caches/jfcmd.done"

static void JFDbgPost(int action, int value) {
    id ev = ((id (*)(Class, SEL, int, int))objc_msgSend)(BRC(BREvent), @selector(eventWithAction:value:), action, value);
    id app = [BRC(BRApplication) performSelector:@selector(sharedApplication)];
    [app performSelector:@selector(postEvent:) withObject:ev];
}

static void JFDbgSnap(void) {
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
    [UIImageJPEGRepresentation(img, 0.6) writeToFile:JF_DBG_SNAP atomically:YES];
    JFLog(@"dbg snap %@", NSStringFromCGSize(img.size));
}

static id JFDbgStack(void) {
    id mgr = [BRC(BRApplicationStackManager) performSelector:@selector(singleton)];
    return [mgr performSelector:@selector(stack)];
}

static void JFDbgPoll(void);

static void JFDbgRun(NSArray *lines, NSUInteger i) {
    if (i >= lines.count) {
        [@"done" writeToFile:JF_DBG_DONE atomically:YES encoding:NSUTF8StringEncoding error:nil];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 0.3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ JFDbgPoll(); });
        return;
    }
    NSArray *w = [[lines[i] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]
                  componentsSeparatedByString:@" "];
    NSString *c = w[0];
    double delay = 0.35;
    @try {
        if ([c isEqualToString:@"snap"]) JFDbgSnap();
        else if ([c isEqualToString:@"key"] && w.count > 1) {
            int a = [w[1] intValue];
            JFDbgPost(a, 1);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 0.08 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ JFDbgPost(a, 0); });
        } else if ([c isEqualToString:@"hold"] && w.count > 2) {
            int a = [w[1] intValue]; double s = [w[2] doubleValue];
            JFDbgPost(a, 1);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, s * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ JFDbgPost(a, 0); });
            delay = s + 0.3;
        } else if ([c isEqualToString:@"wait"] && w.count > 1) delay = [w[1] doubleValue];
        else if ([c isEqualToString:@"open"]) [JFDbgStack() pushController:[[JFProfiles alloc] init]];
        else if ([c isEqualToString:@"vframe"]) [[NSNotificationCenter defaultCenter] postNotificationName:@"JFDebugVideoFrame" object:nil];
        else if ([c isEqualToString:@"stack"]) JFLog(@"dbg stack %@", [JFDbgStack() controllers]);
        else if (c.length) JFLog(@"dbg unknown command %@", lines[i]);
    } @catch (NSException *e) {
        JFLog(@"dbg %@ failed: %@", lines[i], e);
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delay * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ JFDbgRun(lines, i + 1); });
}

static void JFDbgPoll(void) {
    NSString *cmd = [NSString stringWithContentsOfFile:JF_DBG_CMD encoding:NSUTF8StringEncoding error:nil];
    if (cmd) {
        [[NSFileManager defaultManager] removeItemAtPath:JF_DBG_CMD error:nil];
        [[NSFileManager defaultManager] removeItemAtPath:JF_DBG_DONE error:nil];
        JFDbgRun([cmd componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]], 0);
        return;   // JFDbgRun reschedules polling when the batch finishes
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 0.3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ JFDbgPoll(); });
}

void JFDebugStart(void) {
    if (access(JF_DBG_FLAG, F_OK) != 0) return;
    JFLog(@"debug channel active");
    dispatch_async(dispatch_get_main_queue(), ^{ JFDbgPoll(); });
}
