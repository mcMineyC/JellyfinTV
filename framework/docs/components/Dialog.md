# FRKDialog

A generic dialog form: a centered card with a title, an optional message, any mix of fields (text, secure text,
slider, toggle, choice) and a row of buttons. It covers alerts, confirmations and settings forms.

`#import "UI/FRKDialog.h"` (or `FRKit.h`). Gallery scenes: `dialog-alert`, `dialog-confirm`,
`dialog-destructive`, `dialog-form`, `dialog-form-error`.

## Screenshots

| Alert | Confirm | Destructive confirm |
|---|---|---|
| ![alert](../images/dialog-alert.png) | ![confirm](../images/dialog-confirm.png) | ![destructive](../images/dialog-destructive.png) |

| Form | Form, toggle focused | Form with a validation error |
|---|---|---|
| ![form](../images/dialog-form.png) | ![form focus](../images/dialog-form-focus.png) | ![form error](../images/dialog-form-error.png) |

## Example

```objc
// Alert: one OK button.
[screen frkPush:[FRKDialog alertWithTitle:@"Sync complete" message:@"42 items were added to your library."]];

// Confirm: Cancel + confirm. Destructive confirms start on Cancel and show the confirm button in red.
[screen frkPush:[FRKDialog confirmWithTitle:@"Delete profile?" message:@"This can't be undone."
                               confirmTitle:@"Delete" destructive:YES handler:^(BOOL confirmed) { /* ... */ }]];

// Form
FRKFormField *bitrate = [FRKFormField sliderField:@"bitrate" caption:@"Bitrate" min:1 max:40 step:1 value:20];
bitrate.format = ^NSString *(double v) { return [NSString stringWithFormat:@"%.0f Mbps", v]; };
NSArray *fields = @[
    [FRKFormField textField:@"server" caption:@"Server" placeholder:@"http://host:8096" text:@""],
    [FRKFormField secureField:@"password" caption:@"Password" placeholder:@"Required" text:@""],
    bitrate,
    [FRKFormField toggleField:@"direct" caption:@"Direct play" on:YES],
    [FRKFormField choiceField:@"quality" caption:@"Quality" options:@[@"Auto", @"1080p", @"720p"] selected:@"1080p"],
];
__block __weak FRKDialog *weakDialog = nil;
FRKDialogButton *cancel = [FRKDialogButton buttonWithTitle:@"Cancel" style:FRKButtonCancel action:nil];
FRKDialogButton *save = [FRKDialogButton buttonWithTitle:@"Save" style:FRKButtonDefault action:^BOOL(NSDictionary *values) {
    if (![values[@"password"] length]) { [weakDialog frkSetError:@"Password is required"]; return NO; }   // NO keeps it open
    return YES;                                                                                       // YES dismisses it
}];
FRKDialog *d = [FRKDialog dialogWithTitle:@"Add server" message:@"Enter the address and sign in."
                                   fields:fields buttons:@[cancel, save]];
weakDialog = d;
d.frkOnChange = ^(FRKDialog *dialog, FRKFormField *field, id value) { /* live preview */ };
d.frkOnCancel = ^(FRKDialog *dialog) { /* Menu pressed */ };
[screen frkPush:d];
```

## Features

| Feature | Details |
|---|---|
| Alert | `alertWithTitle:message:`, one OK button |
| Confirm | `confirmWithTitle:message:confirmTitle:destructive:handler:`; `handler(YES/NO)`. Menu counts as NO. A destructive confirm starts focused on Cancel |
| Text and secure fields | an `FRKTextField` per field; Select opens `FRKKeyboard`; `maxLength`, `placeholder` |
| Slider field | an `FRKSlider`; `min`, `max`, `step`, `format`; Left/Right adjust |
| Toggle field | Select flips it; Left sets Off, Right sets On |
| Choice field | `options` strings; Left/Right step (no wrap), Select cycles (wraps) |
| Buttons | `FRKButtonDefault`, `FRKButtonCancel` (dimmed), `FRKButtonDestructive` (red); the first default button starts focused when there are no fields |
| Button action | `action(values)` returns YES (or is nil) to dismiss the dialog, NO to keep it open |
| Validation errors | `frkSetError:` puts a red line above the buttons; `nil` clears it |
| Values | `frkValues` (and the `values` passed to a button) map each field's `key` to its current value: `NSString` for text, secure and choice, `NSNumber` for slider and toggle |
| Change and cancel | `frkOnChange(dialog, field, value)` after each edit; `frkOnCancel(dialog)` on Menu |
| Navigation | Up/Down move between fields and the button row; Left/Right move between buttons |
| Dismiss | `frkDismiss` pops it |

## Notes

- The card is sized from its content and centered; about five fields plus a one-line message and an error
  line fill the 720p screen.
- Field `key`s must be unique; a missing key becomes `field<index>`.
- Menu always goes back; use `frkOnCancel` to react.
