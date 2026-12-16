# FRKTextField

A single-line text field view. The Apple TV has no touch or cursor, so a field is a display that its owner
focuses and edits through `FRKKeyboard`: when the user presses Select on it, call `frkEditFrom:title:`.

Use it on its own, or in a form (`FRKDialog` builds on it).

`#import "UI/FRKTextField.h"` (or `FRKit.h`). Gallery scene: `textfield`.

## Screenshots

| Focus on the first field | After Down |
|---|---|
| ![text fields](../images/textfield.png) | ![focus moved](../images/textfield-focus.png) |

## Example

```objc
FRKTextField *f = [[FRKTextField alloc] initWithFrame:CGRectMake(x, y, FRKP(760), [FRKTextField frkDefaultHeight])];
f.frkCaption = @"Server";                              // label at the left of the box
f.frkPlaceholder = @"http://192.168.1.10:8096";        // shown dimmed while the text is empty
f.frkText = @"";
f.frkSecure = NO;                                      // YES: bullets, and the keyboard's secure mode
f.frkMaxLength = 0;                                    // 0 = unlimited
f.frkOnChange = ^(FRKTextField *field, NSString *text) { /* save it */ };
[screen.frkRoot addSubview:f];

f.frkFocused = YES;                                    // focus ring + brighter background

screen.frkOnKey = ^BOOL(FRKScreen *s, FRKKey key, BOOL isRepeat) {
    if (key == FRKKeySelect) { [f frkEditFrom:s title:nil]; return YES; }   // pushes an FRKKeyboard
    return NO;
};
```

## Features

| Feature | Details |
|---|---|
| Caption | `frkCaption`, a 220-point column at the left; with none, the text uses the whole box |
| Placeholder | `frkPlaceholder` while `frkText` is empty |
| Secure | `frkSecure` draws one bullet per character, and `frkEditFrom:` opens the keyboard in secure mode |
| Max length | `frkMaxLength` trims what the keyboard returns |
| Focus | `frkFocused` draws a 3-point white ring and a brighter background |
| Editing | `frkEditFrom:title:` pushes an `FRKKeyboard` (heading `title`, or the caption) holding the current text; on Done the text is stored, the field redraws and `frkOnChange` runs |
| Change callback | `frkOnChange(field, text)` runs after an edit made through the keyboard, not when you set `frkText` in code |

## Notes

- The field never handles keys itself; your screen decides which field is focused (see the gallery scene for
  Up/Down handling).
- Height is `[FRKTextField frkDefaultHeight]` (60 design points) in the gallery and in `FRKDialog`; any frame
  works.
