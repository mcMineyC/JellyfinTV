# 03 Screens and callbacks

`FRKScreen` is the base of every screen. `frkRoot` is a full-screen container for your views.

## Two ways to configure

Blocks (no subclass):

```objc
FRKScreen *s = [FRKScreen screenWithBuild:^(FRKScreen *screen) {
    UILabel *l = FRKLabel(FRKFont(32), FRKColorText, 1);
    l.text = @"Hello";
    l.frame = CGRectMake(FRKP(100), FRKP(100), FRKP(600), FRKP(44));
    [screen.frkRoot addSubview:l];
}];
s.frkOnKey = ^BOOL(FRKScreen *screen, FRKKey key, BOOL isRepeat) {
    if (key == FRKKeySelect) { [screen frkToast:@"Selected"]; return YES; }
    return NO;                       // Menu not handled = pop
};
```

Subclass hooks, which call the blocks by default:

| Hook | Block | When |
|---|---|---|
| `frkBuild` | `frkOnBuild` | once, before first display |
| `frkAppear:(BOOL)first` | `frkOnAppear` | pushed (`first`) or exhumed |
| `frkDisappear:(BOOL)final` | `frkOnDisappear` | buried, or popped (`final`) |
| `frkKey:repeat:` | `frkOnKey` | key down; return YES if handled |
| `frkKeyUp:` | `frkOnKeyUp` | key up |
| `frkText:` | `frkOnText` | Bluetooth keyboard / iOS Remote app text |
| `frkWantsRepeat:` | `frkWantsRepeat` | return YES to receive repeats for a key (default: arrows) |

## Keys

`FRKKey`: `Up Down Left Right Select Menu PlayPause SelectHold Fwd Rew` (and `None`).
If a screen does not handle `FRKKeyMenu`, the screen is popped.

## Navigation and overlays

- `frkPush:` / `frkPop`
- `frkBusy:` spinner on/off
- `frkNotice:` centered message (nil clears), `frkToast:` transient message
- `frkAlive` whether the screen is still on the stack (check it in async callbacks)
- `FRKToastNext(text)` shows a toast on whichever screen comes back into view next, for example after a
  player closes

Always check `frkAlive` (or hold the screen weakly) in network completions; the user may have
popped the screen before the reply arrived.
