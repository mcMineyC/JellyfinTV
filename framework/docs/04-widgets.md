# 04 Widgets

All widgets are configured with blocks. Headers: `UI/FRKUI.h`.

## FRKMenu, FRKMenuItem, FRKRows

An option list for settings and pickers. The items block runs on every appear and after each
selection, so rows can show live values.

```objc
__weak FRKMenu *weak;
FRKMenu *menu = [FRKMenu menuWithTitle:@"Settings" items:nil];
weak = menu;
menu.frkItemsBlock = ^NSArray *{
    return @[[FRKMenuItem title:@"Autoplay" value:[s boolForKey:@"autoplay"] ? @"On" : @"Off" action:^{
        [s setBool:![s boolForKey:@"autoplay"] forKey:@"autoplay"];
        [weak frkReload];
    }]];
};
menu.frkFooter = @"Footer text";
menu.frkFocus = 0;                     // initial row, set before pushing
```

`FRKRows` is the underlying vertical list with a moving highlight (`frkSetTitles:values:`,
`frkMove:animated:`, `frkIndex`, `frkCount`) if you need your own screen around it.

## FRKKeyboard

```objc
FRKKeyboard *kb = [[FRKKeyboard alloc] initWithTitle:@"Server" text:@"http://" secure:NO
                                                done:^(NSString *text) { /* save it */ }];
kb.frkOnChange = ^(NSString *text) { /* after every edit */ };
[screen frkPush:kb];
```

The keyboard pops itself before calling `done`; do not pop again. Play/Pause finishes. It also takes
text from a Bluetooth keyboard or the iOS Remote app (Return finishes).

## FRKPinPad

Four dots over a 3x4 keypad. `FRKPinVerify`: `validate` decides whether an entry is right (nil accepts
anything), `done` receives the PIN once accepted. `FRKPinNew`: asks twice, `done` receives the PIN
once both match. `done` decides where the stack goes next (default: pop). `frkLength` defaults to 4;
set it before pushing.

## FRKTile

Poster/thumb/square/action tiles (`FRKTileStyle`). Feed it through one call:

```objc
[tile frkSetTitle:@"Title" subtitle:@"2024" placeholder:@"Title"
         imageURL:url progress:0.4 badge:@"3"];
```

Everything is optional. `progress` draws a bar when strictly between 0.01 and 0.99. An action tile
only shows `placeholder`. All nil clears the tile. Subclass it for a data-specific tile (JellyfinTV's
`JFTile` does this, feeding it from a BaseItemDto).

## FRKGrid

A poster grid with paged loading and recycled tiles; it works with data sets of thousands of items.
The grid knows nothing about your data; it asks a loader for pages:

```objc
FRKGrid *g = [[FRKGrid alloc] initWithTitle:@"Movies" loader:^(NSInteger start, NSInteger limit,
                                                              FRKGridPageDone done) {
    [api fetchFrom:start count:limit completion:^(NSArray *items, NSInteger total, NSError *e) {
        done(items, total, e);
    }];
}];
g.frkTileStyle = FRKTilePoster;                       // set before pushing
g.frkConfigureTile = ^(FRKTile *tile, id item) {      // item nil = clear
    [tile frkSetTitle:item[@"name"] subtitle:nil placeholder:item[@"name"]
             imageURL:nil progress:0 badge:nil];
};
g.frkOnSelect = ^(FRKGrid *grid, id item, NSInteger index) { /* open it */ };
```

Defaults: 6 columns, page size 60. Other hooks: `frkMakeTile` (custom tile class),
`frkOnOptions` (Play/Pause), `frkCountText`, `frkErrorText`. `frkItemAtIndex:` returns nil for
items not loaded; `frkReload` starts over from page 0.
