# FRKPinPad

PIN entry. The remote has no number keys, so digits are picked from a phone-style keypad. It knows nothing
about accounts: a block decides what a correct PIN is.

`#import "UI/FRKPinPad.h"` (or `FRKit.h`). Gallery scenes: `pin-verify`, `pin-six`, `pin-new`.

## Screenshots

| Verify (4 digits) | Verify (6 digits) | New PIN |
|---|---|---|
| ![verify](../images/pin-verify.png) | ![six digits](../images/pin-six.png) | ![new](../images/pin-new.png) |

## Example

```objc
// Verify: validate decides; nil done pops when the PIN is accepted.
FRKPinPad *verify = [[FRKPinPad alloc] initWithTitle:@"Enter PIN" mode:FRKPinVerify
                                            validate:^BOOL(NSString *pin) { return [pin isEqualToString:@"1234"]; }
                                                done:nil];

// Six digits instead of four: set before pushing.
verify.frkLength = 6;

// New: asks twice; done gets the PIN once both entries match, and decides where the stack goes next.
__block __weak FRKPinPad *weakPad = nil;
FRKPinPad *fresh = [[FRKPinPad alloc] initWithTitle:@"Choose a PIN" mode:FRKPinNew validate:nil
                                               done:^(NSString *pin) { [weakPad frkPop]; FRKToastNext(@"PIN set"); }];
weakPad = fresh;
```

## Features

| Feature | Details |
|---|---|
| Verify mode | `validate` returns YES for a correct PIN (nil accepts anything). A wrong PIN shakes the dots, shows "Wrong PIN. Try again." and clears the entry |
| New mode | first entry, then "Enter the PIN again"; a mismatch shakes, shows "The PINs didn't match" and starts over |
| Length | `frkLength`, default 4; set before the screen is pushed |
| Remote | arrows move over the keypad, Select enters the digit, Play/Pause deletes the last digit, Menu cancels |
| Typing | digits from a Bluetooth keyboard or the Remote app are entered, Backspace deletes |
| `done` | called with the accepted PIN and then responsible for navigation; with `done` nil the pad pops itself |

## Notes

- The keypad is 1-9, then an empty cell, 0, and delete. Focus never rests on the empty cell.
- `done` runs once; the pad ignores further input after it.
- With a `done` block the pad does not pop itself: `done` decides where the stack goes (pop it, replace it,
  push the next screen), as the `pin-new` scene does. With `done` nil the pad pops itself.
