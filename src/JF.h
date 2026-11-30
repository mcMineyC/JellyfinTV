#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>
#import "BackRow.h"

#define JF_VERSION @"1.0.0"

// ---- runtime / logging -------------------------------------------------------
void JFLog(NSString *fmt, ...) NS_FORMAT_FUNCTION(1, 2);
BOOL JFRuntimeReady(void);
NSBundle *JFBundle(void);

// ---- metrics & style ---------------------------------------------------------
// All layout is authored for a 1280x720 canvas and scaled to the real interface.
CGSize JFScreenSize(void);
CGFloat JFP(CGFloat v);              // scale a 720p design value
UIFont *JFFont(CGFloat size);        // size in 720p points
UIFont *JFBoldFont(CGFloat size);
UIFont *JFLightFont(CGFloat size);
UIColor *JFRGB(uint32_t hex);
#define JFColorBG     JFRGB(0x101014)
#define JFColorCard   JFRGB(0x23232b)
#define JFColorAccent JFRGB(0x00a4dc)
#define JFColorText   [UIColor whiteColor]
#define JFColorDim    JFRGB(0x9a9aa6)
UILabel *JFLabel(UIFont *font, UIColor *color, NSInteger lines);

// ---- Jellyfin API ------------------------------------------------------------
typedef void (^JFDone)(id json, NSError *error);

@interface JFAPI : NSObject
+ (JFAPI *)shared;
@property (nonatomic, copy) NSString *baseURL, *token, *userId, *userName, *serverName;
@property (nonatomic, readonly) NSString *deviceId;
// settings
@property (nonatomic) NSInteger maxBitrate;     // bits per second
@property (nonatomic) BOOL surround;            // allow AC3 5.1 passthrough
@property (nonatomic) BOOL directPlay;          // allow direct play of compatible files
- (BOOL)signedIn;
- (void)save;
- (void)signOut;
- (void)GET:(NSString *)path params:(NSDictionary *)params done:(JFDone)done;
- (void)POST:(NSString *)path params:(NSDictionary *)params body:(id)body done:(JFDone)done;
- (void)DELETE:(NSString *)path params:(NSDictionary *)params done:(JFDone)done;
- (NSString *)urlFor:(NSString *)path params:(NSDictionary *)params;
- (NSDictionary *)deviceProfile;
// Probes an address the user typed; tries sensible scheme/port variants.
- (void)probeServer:(NSString *)address done:(void (^)(NSString *baseURL, NSString *name, NSError *error))done;
// UDP broadcast discovery; calls back on main queue once per server found.
- (void)discover:(void (^)(NSString *address, NSString *name))found;
@end

NSString *JFErrorText(NSError *e);

// ---- item helpers (items are BaseItemDto dictionaries) -----------------------
typedef NS_ENUM(NSInteger, JFTileStyle) { JFTilePoster, JFTileThumb, JFTileSquare, JFTileAction };

NSString *JFStr(id v);                       // nil-safe string
NSString *JFItemType(NSDictionary *item);
NSString *JFItemTitle(NSDictionary *item, JFTileStyle style);
NSString *JFItemSubtitle(NSDictionary *item, JFTileStyle style);
NSString *JFItemMeta(NSDictionary *item);    // "2019 · 1h 52m · PG-13"
NSString *JFDuration(double seconds);        // "1h 52m"
NSString *JFClock(double seconds);           // "1:02:03"
double JFProgress(NSDictionary *item);       // 0..1 played fraction
BOOL JFPlayed(NSDictionary *item);
BOOL JFIsPlayable(NSDictionary *item);       // video
BOOL JFIsMusic(NSDictionary *item);          // album, artist, song, genre or audio playlist
NSString *JFArtists(NSDictionary *item);     // "Artist A, Artist B"
NSURL *JFImageURL(NSDictionary *item, JFTileStyle style, CGFloat width);
NSURL *JFBackdropURL(NSDictionary *item);

// ---- images ------------------------------------------------------------------
@interface JFImages : NSObject
+ (void)load:(NSURL *)url into:(UIImageView *)view;   // cancels/ignores stale loads
// Decodes straight to a px-sized aspect-fill bitmap with rounded corners baked in, so the
// view needs no clipping or scaling (no offscreen passes while scrolling).
+ (void)load:(NSURL *)url into:(UIImageView *)view size:(CGSize)px radius:(CGFloat)radius;
@end

// ---- screens -----------------------------------------------------------------
typedef NS_ENUM(NSInteger, JFKey) {
    JFKeyNone, JFKeyUp, JFKeyDown, JFKeyLeft, JFKeyRight, JFKeySelect, JFKeyMenu,
    JFKeyPlayPause, JFKeySelectHold, JFKeyFwd, JFKeyRew,
};

@interface JFScreen : BRController
@property (nonatomic, readonly) UIView *jfRoot;       // full-screen container
- (void)jfBuild;                                      // once, before first display
- (void)jfAppear:(BOOL)first;                         // pushed (first) or exhumed
- (void)jfDisappear:(BOOL)final;                      // buried, or popped (final)
- (BOOL)jfKey:(JFKey)key repeat:(BOOL)isRepeat;       // return YES if handled
- (void)jfKeyUp:(JFKey)key;                           // button released
- (void)jfText:(NSString *)text;                      // typed on a keyboard / Remote app
- (BOOL)jfWantsRepeat:(JFKey)key;
- (void)jfPush:(BRController *)screen;
- (void)jfPop;
- (void)jfBusy:(BOOL)busy;
- (void)jfNotice:(NSString *)text;                    // centered message (nil clears)
- (void)jfToast:(NSString *)text;                     // transient
- (BOOL)jfAlive;                                      // still on the stack
@end

// Shows a toast on whichever screen comes back into view next (e.g. after the player closes).
void JFToastNext(NSString *text);

@interface JFTile : UIView
+ (CGSize)sizeForStyle:(JFTileStyle)style;
- (instancetype)initWithStyle:(JFTileStyle)style;
@property (nonatomic, strong) NSDictionary *jfItem;   // nil shows a placeholder
@property (nonatomic) BOOL jfLit;
- (void)setJfLit:(BOOL)lit animated:(BOOL)animated;
@end

@interface JFHome : JFScreen
@end

@interface JFGrid : JFScreen
- (instancetype)initWithTitle:(NSString *)title path:(NSString *)path params:(NSDictionary *)params;
@property (nonatomic) BOOL jfSortable;
@property (nonatomic) BOOL jfMusic;                   // music sort options, no "unwatched" filter
@property (nonatomic) JFTileStyle jfTileStyle;        // poster (default) or square; set before pushing
- (void)jfSortBy:(NSString *)sortBy order:(NSString *)order;
@end

// A reusable vertical list of text rows with a moving highlight.
@interface JFRows : UIView
@property (nonatomic) NSInteger jfIndex;
- (void)jfSetTitles:(NSArray *)titles values:(NSArray *)values;
- (void)jfMove:(NSInteger)index animated:(BOOL)animated;
- (NSInteger)jfCount;
@end

// Rows on the right, artwork + description of the focused row on the left.
@interface JFList : JFScreen
- (instancetype)initWithParent:(NSDictionary *)parent;   // Series -> seasons, Season -> episodes
@end

// ---- music -------------------------------------------------------------------
typedef NS_ENUM(NSInteger, JFRepeat) { JFRepeatOff, JFRepeatAll, JFRepeatOne };
extern NSString *const JFMusicChanged;       // posted on track, queue or play-state changes

// The music engine. It lives outside any screen so music keeps playing while
// you browse; starting a video or leaving the app stops it.
@interface JFMusic : NSObject
+ (JFMusic *)shared;
@property (nonatomic, readonly) NSArray *queue;
@property (nonatomic, readonly) NSInteger index;
@property (nonatomic, readonly) NSDictionary *current;   // nil when stopped
@property (nonatomic, readonly) BOOL active, paused, loading;
@property (nonatomic) BOOL shuffle;
@property (nonatomic) JFRepeat repeat;
@property (nonatomic, readonly) double position, duration;
@property (nonatomic, readonly, copy) NSString *error;   // why playback last stopped, if it failed
// index -1 with shuffle starts at a random track.
- (void)play:(NSArray *)items index:(NSInteger)index shuffle:(BOOL)shuffle;
- (void)togglePause;
- (void)next;
- (void)previous;
- (void)jumpTo:(NSInteger)index;
- (void)seekTo:(double)seconds;
- (void)stop;
@end

// Album or audio playlist: artwork on the left, Play / Shuffle and the tracks on the right.
@interface JFTracks : JFScreen
- (instancetype)initWithParent:(NSDictionary *)parent;
@end

@interface JFNowPlaying : JFScreen
// items nil: just show what's playing.
- (instancetype)initWithItems:(NSArray *)items index:(NSInteger)index shuffle:(BOOL)shuffle;
@end

JFScreen *JFMusicLibraryScreen(NSDictionary *library);

@interface JFMenuItem : NSObject
@property (nonatomic, copy) NSString *title, *value;
@property (nonatomic, copy) void (^action)(void);
+ (JFMenuItem *)title:(NSString *)title value:(NSString *)value action:(void (^)(void))action;
@end

@interface JFMenu : JFScreen
- (instancetype)initWithTitle:(NSString *)title;
@property (nonatomic, copy) NSString *jfFooter;
@property (nonatomic) NSInteger jfFocus;                     // initial row; set before pushing
@property (nonatomic, copy) NSArray *(^jfItemsBlock)(void);   // re-evaluated on every appear
- (void)jfReload;
@end

@interface JFKeyboard : JFScreen
- (instancetype)initWithTitle:(NSString *)title text:(NSString *)text secure:(BOOL)secure
                         done:(void (^)(NSString *text))done;
@end

@interface JFDetail : JFScreen
- (instancetype)initWithItem:(NSDictionary *)item;
@end

@interface JFPlayer : JFScreen
- (instancetype)initWithItem:(NSDictionary *)item startSeconds:(double)start
                  audioIndex:(NSNumber *)audio subtitleIndex:(NSNumber *)subtitle;
@end

// The last video played, kept on disk so it survives backing out of the player
// and leaving the app; Home shows it in the now-playing bar. Starting another
// video or music replaces it, finishing the video or signing out clears it.
// Keys: item, position, duration, audioIndex, subtitleIndex, bitrate.
extern NSString *const JFVideoChanged;
NSDictionary *JFLastVideo(void);              // nil if none (or another user's)
void JFClearLastVideo(void);
JFPlayer *JFResumeLastVideo(void);            // nil if none

// ---- flows -------------------------------------------------------------------
JFScreen *JFScreenForItem(NSDictionary *item);    // nil if unsupported
JFScreen *JFLoginScreen(void (^done)(void));
JFScreen *JFSettingsScreen(void);
NSString *JFBitrateName(NSInteger bps);
