#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>
#import "FRKit.h"           // the reusable toolkit: the FRKit submodule
#import "JFCompat.h"        // old JF* names for the toolkit (temporary, see JFCompat.h)

#define JF_VERSION @"1.0.0"

// Generic pieces (runtime, logging, metrics, screens, menus, keyboard, PIN pad, tiles, grids,
// images, WebSocket, HTTP, settings storage, debug channel) live in FRKit/. What follows is
// Jellyfin-specific.

// ---- Jellyfin API ------------------------------------------------------------
typedef void (^JFDone)(id json, NSError *error);

// The current session. JFAccounts fills it in when a profile is chosen; every screen
// talks to the server through it.
@interface JFAPI : NSObject
+ (JFAPI *)shared;
@property (nonatomic, copy) NSString *baseURL, *token, *userId, *userName, *serverName;
@property (nonatomic, copy) NSString *deviceId;          // per profile (a token is bound to its DeviceId)
@property (nonatomic, readonly) NSString *legacyDeviceId; // the single-account DeviceId from before profiles
// settings (global, not per profile)
@property (nonatomic) NSInteger maxBitrate;     // bits per second
@property (nonatomic) BOOL surround;            // allow AC3 5.1 passthrough
@property (nonatomic) BOOL directPlay;          // allow direct play of compatible files
@property (nonatomic) BOOL lockExit;            // Menu can't leave the app; only the Exit item can
- (BOOL)signedIn;
- (void)save;                                   // the global settings
- (void)clearSession;
- (NSString *)authHeaderForToken:(NSString *)token deviceId:(NSString *)deviceId;
// A request on behalf of any profile, not just the current one.
- (void)request:(NSString *)method base:(NSString *)base path:(NSString *)path params:(NSDictionary *)params
          token:(NSString *)token deviceId:(NSString *)deviceId timeout:(NSTimeInterval)timeout done:(JFDone)done;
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

// ---- profiles ----------------------------------------------------------------
// One profile per signed-in account per server. Kept in
// /var/mobile/Library/Preferences/org.jellyfin.atv3.accounts.json.
extern NSString *const JFAccountChanged;      // posted when the active profile changes

@interface JFAccount : NSObject
@property (nonatomic, copy) NSString *key;            // the user's Id (unique across servers)
@property (nonatomic, copy) NSString *baseURL, *serverId, *serverName, *userId, *userName, *token, *deviceId, *imageTag, *pinHash;
@property (nonatomic) NSTimeInterval lastUsed;
@property (nonatomic) NSInteger avatarColor;          // palette entry for the drawn avatar
@property (nonatomic) BOOL needsSignIn;               // the server rejected the token (not saved)
- (BOOL)hasPin;
- (BOOL)checkPin:(NSString *)pin;
- (void)setPin:(NSString *)pin;                       // nil removes it; call -[JFAccounts save] after
- (NSURL *)avatarURL:(CGFloat)px;                     // nil when the account has no picture
@end

@interface JFAccounts : NSObject
+ (JFAccounts *)shared;
@property (nonatomic, readonly) NSArray *all;         // JFAccount, in the order they were added
@property (nonatomic, readonly) JFAccount *active;    // nil on the switcher
// Prepare JFAPI for a sign-in that will become a new profile: no session, a fresh DeviceId.
- (void)beginAddWithBase:(NSString *)baseURL serverName:(NSString *)name;
// Turns an AuthenticationResult into a profile (or refreshes the existing one for that user).
- (JFAccount *)addFromAuth:(NSDictionary *)auth;
- (void)activate:(JFAccount *)account;
- (void)deactivate;                                   // stops music, the remote-control link and the session
- (void)remove:(JFAccount *)account;                  // also signs it out on its server
- (void)save;
- (void)refresh:(void (^)(void))done;                 // names, pictures and revoked tokens, from each server
@end

// ---- remote control ----------------------------------------------------------
// Keeps a WebSocket open to the active profile's server so the dashboard (and other
// clients) can pause, seek, stop and send messages to this Apple TV.
@interface JFRemote : NSObject
+ (JFRemote *)shared;
- (void)start;                    // for JFAPI's current session
- (void)stop;
@property (nonatomic, readonly) BOOL connected;
@end

// ---- item helpers (items are BaseItemDto dictionaries) -----------------------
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

// ---- screens -----------------------------------------------------------------
// A toolkit tile fed from a BaseItemDto.
@interface JFTile : FRKTile
@property (nonatomic, strong) NSDictionary *jfItem;   // nil shows a placeholder
@end

@interface JFHome : JFScreen
@end

// The toolkit's paged grid, fed from a Jellyfin /Items query.
@interface JFGrid : FRKGrid
- (instancetype)initWithTitle:(NSString *)title path:(NSString *)path params:(NSDictionary *)params;
@property (nonatomic) BOOL jfSortable;
@property (nonatomic) BOOL jfMusic;                   // music sort options, no "unwatched" filter
@property (nonatomic) JFTileStyle jfTileStyle;        // poster (default) or square; set before pushing
- (void)jfSortBy:(NSString *)sortBy order:(NSString *)order;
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

// Remote control hooks: the player on screen, if any, takes Playstate commands.
JFPlayer *JFActivePlayer(void);
@interface JFPlayer (Remote)
- (void)jfRemotePause:(NSNumber *)pause;      // nil toggles
- (void)jfRemoteSeek:(double)seconds;
- (void)jfRemoteSeekBy:(double)delta;
- (void)jfRemoteNext;                         // next episode, if there is one
- (void)jfRemoteStop;
@end

// ---- profiles UI -------------------------------------------------------------
// "Who's watching?": the appliance's first screen.
@interface JFProfiles : JFScreen
@end
// Make the profile current and open its Home, from anywhere on the stack.
void JFOpenProfile(JFScreen *from, JFAccount *account);
// Back to the switcher (pops everything above it).
void JFShowProfiles(JFScreen *from);
// Leave the app for the Apple TV main menu (also stops music and the remote link).
void JFExitApp(JFScreen *from);
// Handles a Menu press on a screen that would otherwise leave the app: exits, or, when
// "Prevent accidental exit" is on, shows a hint and stays.
void JFMenuExit(JFScreen *from);
// Drawn stand-in for an account without a picture: coloured square, initial.
#define JFAvatarColorCount 12
UIImage *JFAvatarImage(NSString *name, NSInteger color, CGSize px, CGFloat radius);

// The toolkit's PIN pad takes a validate block; this category adapts it to a profile.
@interface FRKPinPad (JFAccount)
// Verify: done is called with the PIN once the account accepts it.
// New: asks twice; done gets the PIN once both entries match.
- (instancetype)initWithTitle:(NSString *)title account:(JFAccount *)account mode:(FRKPinMode)mode
                         done:(void (^)(NSString *pin))done;
@end
// Set, change or remove a profile's PIN (asks for the current one first).
JFScreen *JFPinSettingsScreen(JFAccount *account);

// ---- flows -------------------------------------------------------------------
JFScreen *JFScreenForItem(NSDictionary *item);    // nil if unsupported
JFScreen *JFLoginScreen(void);                    // choose a server, then sign in: adds a profile
JFScreen *JFSignInScreen(void);                   // sign in to JFAPI's current baseURL
JFScreen *JFSettingsScreen(void);
NSString *JFBitrateName(NSInteger bps);
