# FRKGrid

A poster grid screen with paged loading and recycled tiles; it copes with thousands of items. The grid knows
nothing about your data: it asks a loader block for pages and hands the items to blocks.

`#import "UI/FRKGrid.h"` (or `FRKit.h`). Gallery scene: `grid`.

## Screenshot

![grid](../images/grid.png)

## Example

```objc
FRKGrid *g = [[FRKGrid alloc] initWithTitle:@"Library" loader:^(NSInteger start, NSInteger limit, FRKGridPageDone done) {
    [api fetchFrom:start count:limit completion:^(NSArray *items, NSInteger total, NSError *e) {
        done(items, total, e);                         // items for this page; total sizes the whole grid
    }];
}];
g.frkTileStyle = FRKTileSquare;                        // set before pushing
g.frkColumns = 6;                                      // default 6
g.frkPageSize = 60;                                    // default 60
g.frkConfigureTile = ^(FRKTile *tile, id item) {       // item nil = clear the tile
    if (!item) { [tile frkSetTitle:nil subtitle:nil placeholder:nil imageURL:nil progress:0 badge:nil]; return; }
    [tile frkSetTitle:item[@"name"] subtitle:item[@"kind"] placeholder:item[@"name"]
             imageURL:item[@"art"] progress:[item[@"progress"] doubleValue] badge:item[@"badge"]];
};
g.frkCountText = ^NSString *(NSInteger total) { return [NSString stringWithFormat:@"%ld items", (long)total]; };
g.frkOnSelect = ^(FRKGrid *grid, id item, NSInteger index) { /* open it */ };
g.frkOnOptions = ^(FRKGrid *grid) { /* Play/Pause: sort or filter menu */ };
```

## Features

| Feature | Details |
|---|---|
| Paged loading | `frkLoader(start, limit, done)`; pages load as focus nears them, and the page being looked at reloads when you come back to the screen |
| Large sets | only the visible rows (plus one either side) have tiles; tiles are pooled and reused |
| Tile style and columns | `frkTileStyle`, `frkColumns`, `frkPageSize`; set before pushing |
| Tile contents | `frkConfigureTile(tile, item)`; `item` is nil when a tile is being cleared |
| Custom tile class | `frkMakeTile(style)` returns a subclass of `FRKTile` |
| Select | `frkOnSelect(grid, item, index)`, only for loaded items |
| Options | `frkOnOptions` runs on Play/Pause (when set) |
| Count text | header at the right; default "N items" (`frkCountText` to change) |
| Errors | if the first page fails, a notice shows "Could not load." plus `frkErrorText(error)` (or the error's description) |
| Empty | a "Nothing here." notice when the total is 0 |
| Reload | `frkReload` starts over from page 0 and resets focus |
| Inspection | `frkItemAtIndex:` (nil if not loaded), `frkFocusIndex` |

## Notes

- The loader's `done` must be called on the main thread, once per request. Pass an error and a nil array on
  failure.
- `total` may be larger than the items you send: the grid shows tiles for the whole range and fills them as
  pages arrive.
- A loader that returns a stale reply after `frkReload` is ignored.
