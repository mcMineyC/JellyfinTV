// FRKit debug channel: drive and screenshot the app over SSH. Inactive unless the flag file
// <Caches>/<prefix>debug exists (prefix = FRKConfig.debugPrefix). See docs/08-debugging.md.
//
// Commands are written one per line to <Caches>/<prefix>cmd and run in order. Built in:
//   snap | key <action> | hold <action> <seconds> | wait <seconds> | stack
// Apps add their own with +registerCommand:handler:.

#import <Foundation/Foundation.h>

@interface FRKDebug : NSObject
// `args` holds the words after the command name. Runs on the main thread.
+ (void)registerCommand:(NSString *)name handler:(void (^)(NSArray *args))handler;
+ (BOOL)enabled;                 // the flag file existed at start-up
+ (void)start;                   // called by FRKRuntimeStart
@end
