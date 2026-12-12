// FRKit UI: screens, widgets, images, appliance base. Every widget is configured with blocks.
// See docs/03-screens-and-callbacks.md and docs/04-widgets.md.

#import "Core/FRKCore.h"

// ---- images ------------------------------------------------------------------
@interface FRKImages : NSObject
// Disk cache folder name (inside Caches). FRKRuntimeStart sets it from FRKConfig.imageCacheName.
@property (class, nonatomic, copy) NSString *diskCacheName;
+ (void)load:(NSURL *)url into:(UIImageView *)view;   // cancels/ignores stale loads
// Decodes straight to a px-sized aspect-fill bitmap with rounded corners baked in, so the
// view needs no clipping or scaling (no offscreen passes while scrolling).
+ (void)load:(NSURL *)url into:(UIImageView *)view size:(CGSize)px radius:(CGFloat)radius;
@end

// ---- screens -----------------------------------------------------------------
typedef NS_ENUM(NSInteger, FRKKey) {
    FRKKeyNone, FRKKeyUp, FRKKeyDown, FRKKeyLeft, FRKKeyRight, FRKKeySelect, FRKKeyMenu,
    FRKKeyPlayPause, FRKKeySelectHold, FRKKeyFwd, FRKKeyRew,
};

@class FRKScreen;

// The base of every screen. Configure it with blocks, or subclass and override the frk* hooks.
// Every member is `frk`-prefixed: a screen is a BackRow control (a UIView) with many private members.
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

// ---- rows and menus ----------------------------------------------------------
// A reusable vertical list of text rows with a moving highlight.
@interface FRKRows : UIView
@property (nonatomic) NSInteger frkIndex;
- (void)frkSetTitles:(NSArray *)titles values:(NSArray *)values;
- (void)frkMove:(NSInteger)index animated:(BOOL)animated;
- (NSInteger)frkCount;
@end

@interface FRKMenuItem : NSObject
@property (nonatomic, copy) NSString *title, *value;
@property (nonatomic, copy) void (^action)(void);
+ (FRKMenuItem *)title:(NSString *)title value:(NSString *)value action:(void (^)(void))action;
@end

// Option list for settings and pickers. The items block runs on every appear and after each
// selection, so rows can show live values.
@interface FRKMenu : FRKScreen
- (instancetype)initWithTitle:(NSString *)title;
+ (instancetype)menuWithTitle:(NSString *)title items:(NSArray *(^)(void))items;
@property (nonatomic, copy) NSString *frkFooter;
@property (nonatomic) NSInteger frkFocus;                       // initial row; set before pushing
@property (nonatomic, copy) NSArray *(^frkItemsBlock)(void);    // array of FRKMenuItem
- (void)frkReload;
@end

// ---- keyboard ----------------------------------------------------------------
// On-screen keyboard driven by the remote. Also accepts a Bluetooth keyboard or the iOS Remote app.
@interface FRKKeyboard : FRKScreen
- (instancetype)initWithTitle:(NSString *)title text:(NSString *)text secure:(BOOL)secure
                         done:(void (^)(NSString *text))done;
@property (nonatomic, copy) void (^frkOnChange)(NSString *text);   // after every edit
@end

// ---- PIN pad -----------------------------------------------------------------
typedef NS_ENUM(NSInteger, FRKPinMode) { FRKPinVerify, FRKPinNew };

// Four dots over a phone-style 3x4 keypad. Verify: `validate` decides whether an entry is right
// (nil accepts anything); `done` gets the PIN once it is accepted. New: asks twice; `done` gets
// the PIN once both entries match. `done` decides where the stack goes next (default: pop).
@interface FRKPinPad : FRKScreen
- (instancetype)initWithTitle:(NSString *)title mode:(FRKPinMode)mode
                     validate:(BOOL (^)(NSString *pin))validate
                         done:(void (^)(NSString *pin))done;
@property (nonatomic) NSInteger frkLength;      // digits, default 4; set before pushing
@end

// ---- tiles and grids ---------------------------------------------------------
typedef NS_ENUM(NSInteger, FRKTileStyle) { FRKTilePoster, FRKTileThumb, FRKTileSquare, FRKTileAction };

@interface FRKTile : UIView
+ (CGSize)sizeForStyle:(FRKTileStyle)style;
+ (CGSize)artSizeForStyle:(FRKTileStyle)style;
- (instancetype)initWithStyle:(FRKTileStyle)style;
@property (nonatomic, readonly) FRKTileStyle frkStyle;
@property (nonatomic) BOOL frkLit;
- (void)setFrkLit:(BOOL)lit animated:(BOOL)animated;
// Everything optional. `progress` 0..1 draws a bar when strictly between 0.01 and 0.99.
// An action tile only shows `placeholder`. All nil clears the tile.
- (void)frkSetTitle:(NSString *)title subtitle:(NSString *)subtitle placeholder:(NSString *)placeholder
           imageURL:(NSURL *)imageURL progress:(double)progress badge:(NSString *)badge;
@end

typedef void (^FRKGridPageDone)(NSArray *items, NSInteger total, NSError *error);
typedef void (^FRKGridLoader)(NSInteger start, NSInteger limit, FRKGridPageDone done);

// Poster grid with paged loading and recycled tiles (data sets can be thousands of items).
// The grid knows nothing about your data: it asks `frkLoader` for pages and hands items to blocks.
@interface FRKGrid : FRKScreen
- (instancetype)initWithTitle:(NSString *)title loader:(FRKGridLoader)loader;
@property (nonatomic, copy) FRKGridLoader frkLoader;
@property (nonatomic) FRKTileStyle frkTileStyle;                  // set before pushing
@property (nonatomic) NSInteger frkColumns;                       // 6
@property (nonatomic) NSInteger frkPageSize;                      // 60
@property (nonatomic, copy) FRKTile *(^frkMakeTile)(FRKTileStyle style);          // custom tile class
@property (nonatomic, copy) void (^frkConfigureTile)(FRKTile *tile, id item);     // item nil = clear
@property (nonatomic, copy) void (^frkOnSelect)(FRKGrid *grid, id item, NSInteger index);
@property (nonatomic, copy) void (^frkOnOptions)(FRKGrid *grid);  // Play/Pause (when set)
@property (nonatomic, copy) NSString *(^frkCountText)(NSInteger total);
@property (nonatomic, copy) NSString *(^frkErrorText)(NSError *error);
@property (nonatomic, readonly) NSInteger frkFocusIndex;
- (id)frkItemAtIndex:(NSInteger)index;                            // nil if not loaded
- (void)frkReload;                                                // start over from page 0
@end

// ---- appliance ---------------------------------------------------------------
@interface FRKApplianceConfig : NSObject
@property (nonatomic, copy) NSString *name;                // main menu name
@property (nonatomic, copy) NSString *identifier;          // category identifier, e.g. @"myapp"
@property (nonatomic, copy) NSString *fallbackKey;         // appliance key if the bundle has no identifier
@property (nonatomic, copy) NSString *stringsFileName;     // optional
@property (nonatomic, copy) NSString *topShelfImageName;   // optional PNG (without extension) in the bundle
@property (nonatomic) float preferredOrder;
// The first screen. Pushed full screen when the menu entry is selected, unless one is already there.
@property (nonatomic) Class rootScreenClass;
@property (nonatomic, copy) FRKScreen *(^makeRootScreen)(void);   // alternative to the class
@end

// Subclass it, override +frkConfig, and name the subclass as NSPrincipalClass in Info.plist.
@interface FRKAppliance : BRBaseAppliance
+ (FRKApplianceConfig *)frkConfig;
@end
