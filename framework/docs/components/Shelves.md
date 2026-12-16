# FRKShelves

Stacked horizontal shelves of tiles (Continue Watching, Latest Movies, More...). Extracted from JellyfinTV's
Home screen, which now uses it. It is a view, not a screen: put it in any screen, give it a frame, set its
sections, and forward keys to it.

`#import "UI/FRKShelf.h"` (or `FRKit.h`). Gallery scene: `shelves`.

## Screenshots

| Initial focus | After Down, Right, Right |
|---|---|
| ![shelves](../images/shelves.png) | ![shelves moved](../images/shelves-moved.png) |

## Example

```objc
FRKShelves *shelves = [[FRKShelves alloc] initWithFrame:CGRectMake(0, FRKP(130), w, h - FRKP(130))];
shelves.frkConfigureTile = ^(FRKTile *tile, id item, FRKShelfSection *section) {    // fills a tile from an item
    [tile frkSetTitle:item[@"title"] subtitle:item[@"sub"] placeholder:item[@"title"]
             imageURL:item[@"img"] progress:[item[@"progress"] doubleValue] badge:item[@"badge"]];
};
shelves.frkOnSelect = ^(FRKShelves *s, FRKShelfSection *section, id item, NSInteger index) { /* open it */ };
shelves.frkOnOptions = ^(FRKShelves *s) { /* Play/Pause */ };
shelves.frkOnEdge = ^(FRKShelves *s, FRKKey key, BOOL isRepeat) {                    // a move with nowhere to go
    if (key == FRKKeyUp && !isRepeat) { /* move focus to a bar above the shelves */ }
};
[screen.frkRoot addSubview:shelves];

[shelves frkSetSections:@[
    [FRKShelfSection sectionWithKey:@"resume" title:@"Continue Watching" items:episodes style:FRKTileThumb],
    [FRKShelfSection sectionWithKey:@"latest" title:@"Latest Movies" items:movies style:FRKTilePoster],
    [FRKShelfSection sectionWithKey:@"more" title:@"More" items:actions style:FRKTileAction],
]];

screen.frkOnKey = ^BOOL(FRKScreen *s, FRKKey key, BOOL isRepeat) { return [shelves frkKey:key repeat:isRepeat]; };
```

## Features

| Feature | Details |
|---|---|
| Sections | `FRKShelfSection` has a `key`, a `title`, any `items` and a tile `style`; empty sections are skipped |
| Tiles | built from `frkMakeTile` (custom class) or `FRKTile`, filled by `frkConfigureTile(tile, item, section)` |
| Navigation | Up/Down change shelf, Left/Right move along it; the focused shelf rises to the top and its strip slides to keep the tile on screen |
| Select / options | `frkOnSelect(shelves, section, item, index)`; Play/Pause calls `frkOnOptions` if set |
| Edges | `frkOnEdge(shelves, key, isRepeat)` for a move that had nowhere to go, so the owner can move focus elsewhere |
| Focus survives refresh | `frkSetSections:` matches the new sections to the old by `key` and keeps the focused shelf and each shelf's column |
| Focus elsewhere | set `frkFocused = NO` while something else has focus; no tile is lit, the position is kept |
| Resizing | changing the view's `frame` keeps the focused shelf in place (JellyfinTV shrinks it to make room for its now-playing bar) |
| Inspection | `frkSections`, `frkFocusedSection`, `frkFocusedIndex`, `frkFocusedItem` |
| Margin | `frkInset`, default 60 design points |

## Notes

- `frkKey:repeat:` returns YES for the arrows and Select, and for Play/Pause when `frkOnOptions` is set. Other
  keys (Menu...) return NO so the screen can handle them.
- Give sections stable `key`s (`@"resume"`, `@"latest:<libraryId>"`) so a refresh doesn't move the user.
- Tiles stay alive for every item; use `FRKGrid` for very long lists.
