# FRKScreen

The base of every screen. A screen hosts a UIKit view tree inside a BackRow controller, turns remote
events into `FRKKey` callbacks, and provides overlays (spinner, notice, toast). Configure it with
blocks, or subclass and override the `frk*` hooks.

`#import "UI/FRKScreen.h"` (or `FRKit.h`). Gallery scenes: `screen-busy`, `screen-notice`, `screen-keys`
(`framework/example/src/Scenes.m`).

## Screenshots

| Busy | Notice and toast | Key callbacks |
|---|---|---|
| ![busy](../images/screen-busy.png) | ![notice](../images/screen-notice.png) | ![keys](../images/screen-keys.png) |

## Example

```objc
FRKScreen *s = [FRKScreen screenWithBuild:^(FRKScreen *screen) {      // once, before first display
    UILabel *l = FRKLabel(FRKLightFont(96), FRKColorText, 1);
    l.text = @"Press a key";
    [screen.frkRoot addSubview:l];                                    // frkRoot: full-screen container
}];
s.frkOnAppear = ^(FRKScreen *screen, BOOL first) {                    // pushed (first) or exhumed
    [screen frkBusy:YES];                                             // spinner
    [screen frkNotice:@"Could not reach the server."];                // centered message
    [screen frkToast:@"Saved"];                                       // transient message
};
s.frkOnKey = ^BOOL(FRKScreen *screen, FRKKey key, BOOL isRepeat) {    // YES = handled
    if (key == FRKKeyMenu) return NO;                                 // not handled: Menu pops
    return YES;
};
s.frkOnKeyUp = ^(FRKScreen *screen, FRKKey key) { };
s.frkOnText = ^(FRKScreen *screen, NSString *text) { };               // Bluetooth keyboard / Remote app
```

## Features

| Feature | API |
|---|---|
| Build the view tree once | `screenWithBuild:`, `frkOnBuild`, or override `frkBuild` (call `super`) |
| Appear / disappear | `frkOnAppear(first)`, `frkOnDisappear(final)`; `final` is YES when popped |
| Remote keys | `frkOnKey(key, isRepeat)`; keys are `FRKKeyUp/Down/Left/Right/Select/Menu/PlayPause/SelectHold/Fwd/Rew` |
| Key release | `frkOnKeyUp` |
| Held-key repeat | the four arrows repeat while held (first repeat after 0.45 s, then every 0.11 s); change the set with `frkWantsRepeat` |
| Typed text | `frkOnText` (Bluetooth keyboard or the iOS Remote app) |
| Navigation | `frkPush:`, `frkPop`, `frkAlive` (check it in async callbacks) |
| Spinner | `frkBusy:YES/NO` (`screen-busy`) |
| Notice | `frkNotice:text`; `nil` or empty clears it (`screen-notice`) |
| Toast | `frkToast:` shows for 3 s (6 s when the text is long); `FRKToastNext(text)` shows on whichever screen comes back into view next, if that happens within 10 s |

## Notes

- Menu pops the screen unless the key handler returns YES for it.
- Every key release is swallowed, so a Menu release never pops the screen underneath.
- Keys the handler doesn't use are swallowed too (there is no focus engine to hand them to).
- A repeat only starts when the first press was handled (returned YES) and the key is in the repeat set.
- Subclasses: override `frkBuild`, `frkAppear:`, `frkDisappear:`, `frkKey:repeat:` and call `super` so the
  blocks keep working.
- All members are `frk`-prefixed: a screen is a BackRow control with many private members.
- The view tree is hosted as a layer, not a subview, so BackRow doesn't try to focus plain UIViews.
