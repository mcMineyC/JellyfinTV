# FRKMenu

An option list screen for settings and pickers: a title, rows with live values, and a footer. Built on
`FRKRows`. Up/Down move, Select runs the row's action, Menu goes back.

`#import "UI/FRKMenu.h"` (or `FRKit.h`). Gallery scene: `menu`.

## Screenshot

![menu](../images/menu.png)

## Example

```objc
static BOOL gAutoplay = YES;

FRKMenu *m = [FRKMenu menuWithTitle:@"Settings" items:^NSArray *{      // runs on every appear and after each selection
    return @[
        [FRKMenuItem title:@"Autoplay next episode" value:gAutoplay ? @"On" : @"Off"
                    action:^{ gAutoplay = !gAutoplay; }],
        [FRKMenuItem title:@"Subtitles" value:@"Off" action:nil],               // no action: Select does nothing
        [FRKMenuItem title:@"About" value:@"›" action:^{ FRKToastNext(@"FRKit gallery"); }],
    ];
}];
m.frkFooter = @"Rows show live values; the items block re-runs after every selection.";
m.frkFocus = 1;                                                                  // start on the second row
```

## Features

| Feature | API |
|---|---|
| Title | `menuWithTitle:items:` / `initWithTitle:` |
| Rows with live values | `FRKMenuItem title:value:action:`; the items block is re-run on appear and after each Select, so a changed setting shows immediately |
| Row actions | `action` runs on Select; it may push a screen (`[menu frkPush:...]`) |
| Footer | `frkFooter`, centered under the list, up to three lines |
| Initial row | `frkFocus`, set before pushing |
| Refresh by hand | `frkReload` (use it after an async change, e.g. a keyboard's `done`) |
| Items block later | `frkItemsBlock` can be set after creation (use `__weak` to refer to the menu inside it) |

## Notes

- An empty items array shows an empty list; Menu still goes back.
- The menu is a screen, so `frkOnAppear` and the other blocks work. `frkOnKey` only sees keys the menu does
  not use itself (everything except Up, Down and Select), e.g. Play/Pause; an unhandled Menu pops.
