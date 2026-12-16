# FRKTile

An artwork tile with a title, a subtitle, a progress bar and a badge. It knows nothing about your data: one
call fills it. It is the building block of `FRKGrid` and `FRKShelves`.

`#import "UI/FRKTile.h"` (or `FRKit.h`). Gallery scene: `tiles`.

## Screenshot

![tiles](../images/tiles.png)

## Example

```objc
FRKTile *t = [[FRKTile alloc] initWithStyle:FRKTilePoster];
t.frame = CGRectMake(x, y, t.frame.size.width, t.frame.size.height);
[screen.frkRoot addSubview:t];

[t frkSetTitle:@"Poster" subtitle:@"2024" placeholder:@"Poster"
      imageURL:url progress:0.4 badge:@"3"];
[t setFrkLit:YES animated:YES];                   // focused: scales up, white ring

[action frkSetTitle:nil subtitle:nil placeholder:@"Settings" imageURL:nil progress:0 badge:nil];  // action tile
[t frkSetTitle:nil subtitle:nil placeholder:nil imageURL:nil progress:0 badge:nil];               // clear for reuse
```

## Features

| Feature | Details |
|---|---|
| Styles | `FRKTilePoster` 160×240, `FRKTileThumb` 272×153, `FRKTileSquare` 180×180 (artwork sizes in design points), `FRKTileAction` 220×90 text-only |
| Size | `+sizeForStyle:` is the whole tile including the title and subtitle lines (56 points below the artwork); `+artSizeForStyle:` is the artwork alone |
| Title and subtitle | one line each under the artwork |
| Image | `imageURL` loads through `FRKImages` at exactly the artwork size with rounded corners; the placeholder text shows until it arrives |
| Placeholder | centered text on the card colour; the only text on an action tile |
| Progress | a bar over the bottom of the artwork when `progress` is strictly between 0.01 and 0.99 |
| Badge | a rounded label in the top-right corner (`@"NEW"`, `@"3"`); nil hides it |
| Lit state | `frkLit` / `setFrkLit:animated:` scales the artwork (1.09, thumb 1.07), draws a 3-point white ring, moves the labels down and brightens the title; an action tile turns accent-coloured |
| Reuse | all nil clears every field, which is how `FRKGrid` recycles tiles |

## Notes

- Tiles use no `clipsToBounds` and no masks on purpose: a mask is an offscreen render pass per tile per
  frame, which made grids stutter on the A5.
- Subclass it for a data-specific tile (JellyfinTV's `JFTile` adds a `jfItem` setter that calls
  `frkSetTitle:...` from a Jellyfin item).
- A lit tile brings itself to the front of its superview.
