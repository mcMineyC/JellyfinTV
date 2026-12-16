// FRKPlayer: full-screen video player on AVPlayer (VideoToolbox H.264 decode on the A5).
// See docs/components/Player.md.
//
// Give it a URL (a file, progressive MP4, or HLS playlist) and it plays it. Set frkShowsControls
// to NO to hide every on-screen control; the remote still works (Select/Play-Pause pauses, Left/Right
// seeks, Menu stops). Generic on purpose: no server API, no accounts. JellyfinTV's JFPlayer keeps its
// own server logic (PlaybackInfo, transcode fallback, progress reports) and can be rebased on this.

#import "UI/FRKScreen.h"
#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>

NSString *FRKClockString(double seconds);          // 83 -> "1:23", 3725 -> "1:02:05"

@interface FRKPlayer : FRKScreen
- (instancetype)initWithURL:(NSURL *)url title:(NSString *)title subtitle:(NSString *)subtitle;

// ---- appearance -----------------------------------------------------------------
@property (nonatomic) BOOL frkShowsControls;               // YES. NO hides overlay, hint and state text
@property (nonatomic, copy) NSString *frkTitle, *frkSubtitle;
@property (nonatomic, copy) NSString *frkHint;             // line under the bar; nil = default, @"" = none
@property (nonatomic) NSTimeInterval frkControlsTimeout;   // 5: seconds the controls stay up while playing

// ---- behaviour (set before pushing) ----------------------------------------------
@property (nonatomic) double frkStartSeconds;              // resume point
@property (nonatomic) BOOL frkAutoPlay;                    // YES: start when ready
@property (nonatomic) double frkSeekStep;                  // 10 seconds per press; holding accelerates
@property (nonatomic) BOOL frkKeepsScreenAwake;            // YES: hold off the screensaver while playing

// ---- state ----------------------------------------------------------------------
@property (nonatomic, readonly) double frkPosition;        // seconds (the seek target while seeking)
@property (nonatomic, readonly) double frkDuration;        // 0 until known
@property (nonatomic, readonly) BOOL frkPaused;
@property (nonatomic, readonly) BOOL frkStarted;           // ready and playing has begun

// ---- callbacks ------------------------------------------------------------------
@property (nonatomic, copy) void (^frkOnReady)(FRKPlayer *player, double duration);
@property (nonatomic, copy) void (^frkOnProgress)(FRKPlayer *player, double position, double duration, BOOL paused); // about twice a second
@property (nonatomic, copy) void (^frkOnEnd)(FRKPlayer *player);          // reached the end; default: pop
@property (nonatomic, copy) void (^frkOnError)(FRKPlayer *player, NSError *error);  // default: show a notice
@property (nonatomic, copy) void (^frkOnStop)(FRKPlayer *player, double position);  // popped
@property (nonatomic, copy) void (^frkOnOptions)(FRKPlayer *player);      // Down / Select-hold; default: show controls

// ---- control --------------------------------------------------------------------
- (void)frkPlay;
- (void)frkPause;
- (void)frkTogglePause;
- (void)frkSeekTo:(double)seconds;
- (void)frkSeekBy:(double)delta;
- (void)frkShowControls:(NSTimeInterval)seconds;           // no-op when frkShowsControls is NO
- (void)frkLoadURL:(NSURL *)url title:(NSString *)title subtitle:(NSString *)subtitle startSeconds:(double)start;
@end
