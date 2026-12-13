// FRKScreen: the base of every screen, plus the FRKKey enum. See docs/components/Screen.md.
//
// Configure a screen with blocks, or subclass and override the frk* hooks. Every member is
// `frk`-prefixed: a screen is a BackRow control (a UIView) with many private members.

#import "Core/FRKCore.h"

typedef NS_ENUM(NSInteger, FRKKey) {
    FRKKeyNone, FRKKeyUp, FRKKeyDown, FRKKeyLeft, FRKKeyRight, FRKKeySelect, FRKKeyMenu,
    FRKKeyPlayPause, FRKKeySelectHold, FRKKeyFwd, FRKKeyRew,
};

@class FRKScreen;

@interface FRKScreen : BRController
@property (nonatomic, readonly) UIView *frkRoot;                  // full-screen container for your views

// Callback hooks (all optional). Subclass hooks below run first and call these by default.
@property (nonatomic, copy) void (^frkOnBuild)(FRKScreen *screen);                       // once, before first display
@property (nonatomic, copy) void (^frkOnAppear)(FRKScreen *screen, BOOL first);          // pushed (first) or exhumed
@property (nonatomic, copy) void (^frkOnDisappear)(FRKScreen *screen, BOOL final);       // buried, or popped (final)
@property (nonatomic, copy) BOOL (^frkOnKey)(FRKScreen *screen, FRKKey key, BOOL isRepeat); // YES = handled
@property (nonatomic, copy) void (^frkOnKeyUp)(FRKScreen *screen, FRKKey key);
@property (nonatomic, copy) void (^frkOnText)(FRKScreen *screen, NSString *text);        // keyboard / Remote app
@property (nonatomic, copy) BOOL (^frkWantsRepeat)(FRKScreen *screen, FRKKey key);       // default: arrows

+ (instancetype)screenWithBuild:(void (^)(FRKScreen *screen))build;

// Subclass hooks.
- (void)frkBuild;
- (void)frkAppear:(BOOL)first;
- (void)frkDisappear:(BOOL)final;
- (BOOL)frkKey:(FRKKey)key repeat:(BOOL)isRepeat;        // Menu not handled = pop
- (void)frkKeyUp:(FRKKey)key;
- (void)frkText:(NSString *)text;
- (BOOL)frkWantsRepeat:(FRKKey)key;

// Navigation and overlays.
- (void)frkPush:(BRController *)screen;
- (void)frkPop;
- (void)frkBusy:(BOOL)busy;
- (void)frkNotice:(NSString *)text;                      // centered message (nil clears)
- (void)frkToast:(NSString *)text;                       // transient
- (BOOL)frkAlive;                                        // still on the stack
@end

// Shows a toast on whichever screen comes back into view next (e.g. after a player closes).
void FRKToastNext(NSString *text);
