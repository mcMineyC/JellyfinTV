# FRKKeyboard

An on-screen keyboard driven by the remote, with a secure mode, three pages (lower case, upper case,
symbols) and typing from a Bluetooth keyboard or the iOS Remote app.

`#import "UI/FRKKeyboard.h"` (or `FRKit.h`). Gallery scenes: `keyboard`, `keyboard-secure`.

## Screenshots

| Plain | Secure |
|---|---|
| ![keyboard](../images/keyboard.png) | ![secure keyboard](../images/keyboard-secure.png) |

## Example

```objc
FRKKeyboard *k = [[FRKKeyboard alloc] initWithTitle:@"Server address" text:@"http://" secure:NO
                                               done:^(NSString *text) {
    FRKToastNext([NSString stringWithFormat:@"Saved %@", text]);     // the keyboard has already popped itself
}];
k.frkOnChange = ^(NSString *text) { FRKLog(@"keyboard text: %@", text); };    // after every edit
[screen frkPush:k];

// Secure: bullets, except the last character typed
[screen frkPush:[[FRKKeyboard alloc] initWithTitle:@"Password" text:@"" secure:YES done:^(NSString *text) { }]];
```

## Features

| Feature | Details |
|---|---|
| Title and starting text | `initWithTitle:text:secure:done:` |
| Secure mode | shows bullets and the last character typed, so remote typing can be checked |
| Pages | the bottom row has ⇧ (one upper-case letter, then back to lower case), `#+=` (symbols page), space, ⌫, clear and Done |
| Remote | arrows move (they wrap left/right), Select types the key, Play/Pause is Done, Menu cancels |
| Typing | Bluetooth keyboard or iOS Remote app text is appended; Return finishes, Backspace deletes |
| Change callback | `frkOnChange` runs after every edit and once when the keyboard first appears |
| Result | `done` runs once with the text; the keyboard has already popped itself, so don't pop again |

## Notes

- Menu cancels: it pops without calling `done`.
- Only characters from 0x20 up are accepted from typing; control characters are ignored.
- `FRKTextField` and `FRKDialog` use this keyboard for editing.
