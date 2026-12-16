// FRKSlider: a horizontal value slider view. See docs/components/Slider.md.
//
// Adjusted with the remote's Left and Right: the owner forwards keys with -frkKey:repeat: while
// the slider is focused. Holding a direction accelerates the step. Use it on its own or in a form
// (FRKDialog builds on it).

#import "UI/FRKScreen.h"

@interface FRKSlider : UIView
@property (nonatomic) double frkMin, frkMax;               // 0 ... 1
@property (nonatomic) double frkStep;                      // 0.1; the value snaps to multiples of it
@property (nonatomic) double frkValue;                     // clamped and snapped
@property (nonatomic, copy) NSString *frkCaption;          // optional label at the left
@property (nonatomic) BOOL frkShowsValue;                  // YES: value text at the right
@property (nonatomic, copy) NSString *(^frkFormat)(double value);   // value text; default shows the step's decimals
@property (nonatomic) BOOL frkFocused;                     // draws the focus ring and the knob larger
@property (nonatomic, copy) void (^frkOnChange)(FRKSlider *slider, double value);   // user changes only

// Left/Right adjust (repeats accelerate: 1x, then 5x after about ten repeats). Returns YES if handled.
- (BOOL)frkKey:(FRKKey)key repeat:(BOOL)isRepeat;

+ (CGFloat)frkDefaultHeight;                               // 60 design points, scaled
@end
