# FRKSlider

A horizontal value slider view driven by the remote's Left and Right. Use it on its own, or in a form
(`FRKDialog` builds on it).

`#import "UI/FRKSlider.h"` (or `FRKit.h`). Gallery scene: `slider`.

## Screenshots

| Initial | After Down, then Right ×3 on Volume |
|---|---|
| ![sliders](../images/slider.png) | ![adjusted](../images/slider-adjusted.png) |

## Example

```objc
FRKSlider *volume = [[FRKSlider alloc] initWithFrame:CGRectMake(x, y, FRKP(760), [FRKSlider frkDefaultHeight])];
volume.frkCaption = @"Volume";
volume.frkMin = 0; volume.frkMax = 100; volume.frkStep = 5; volume.frkValue = 35;
volume.frkFormat = ^NSString *(double v) { return [NSString stringWithFormat:@"%.0f%%", v]; };   // value text
volume.frkShowsValue = YES;                              // NO hides the value text
volume.frkOnChange = ^(FRKSlider *s, double value) { /* apply it */ };
volume.frkFocused = YES;
[screen.frkRoot addSubview:volume];

screen.frkOnKey = ^BOOL(FRKScreen *s, FRKKey key, BOOL isRepeat) {
    return [volume frkKey:key repeat:isRepeat];          // Left/Right adjust; YES when handled
};
```

## Features

| Feature | Details |
|---|---|
| Range and step | `frkMin`, `frkMax`, `frkStep` (defaults 0, 1, 0.1); the value snaps to multiples of the step and is clamped |
| Value | `frkValue`; setting it in code does not call `frkOnChange` |
| Caption | `frkCaption`, a 220-point column at the left |
| Value text | `frkShowsValue` (default YES); `frkFormat(value)` builds it, otherwise the step's decimals are shown |
| Remote | `frkKey:repeat:` handles Left/Right (and Rew/Fwd). Holding accelerates: after about ten repeats each press moves 5 steps |
| Change callback | `frkOnChange(slider, value)` for user changes only, and only when the value actually changed |
| Focus | `frkFocused` draws the white ring, a brighter background and a larger knob |

## Notes

- Left/Right at either end are still handled (return YES) so they don't fall through to the screen.
- The slider handles only Left/Right; moving focus between controls is up to the owner.
