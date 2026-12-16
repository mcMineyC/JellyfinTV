# FRKRows

A vertical list of text rows with a moving highlight. It is the list inside `FRKMenu`; use it directly when
you want a list inside your own screen layout.

`#import "UI/FRKRows.h"` (or `FRKit.h`). Gallery scene: `rows`.

## Screenshot

![rows](../images/rows.png)

## Example

```objc
FRKRows *rows = [[FRKRows alloc] initWithFrame:CGRectMake(x, y, FRKP(760), FRKP(330))];
[rows frkSetTitles:@[@"Playback", @"Audio", @"Subtitles", @"Network", @"Storage", @"About"]
            values:@[@"", @"Stereo", @"English", @"Wi-Fi", @"12 GB", @"1.0"]];
[rows frkMove:2 animated:NO];                       // highlight the third row
[screen.frkRoot addSubview:rows];

screen.frkOnKey = ^BOOL(FRKScreen *s, FRKKey key, BOOL isRepeat) {
    if (key == FRKKeyUp)   { [rows frkMove:rows.frkIndex - 1 animated:YES]; return YES; }
    if (key == FRKKeyDown) { [rows frkMove:rows.frkIndex + 1 animated:YES]; return YES; }
    return NO;
};
```

## Features

| Feature | API |
|---|---|
| Titles and right-aligned values | `frkSetTitles:values:`; a value may be `@""`; values are light grey and use at most 45% of the row width |
| Highlight | `frkMove:animated:` clamps to the ends; `frkIndex` is the current row |
| Scrolling | the list scrolls to keep the highlight one row away from the top and bottom edge |
| Size | `frkCount` |

## Notes

- Rows are 52 design points tall.
- The view clips its content; give it the height you want to show.
- It does not handle keys; `FRKMenu` shows how to wire them.
