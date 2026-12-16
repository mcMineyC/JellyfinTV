// FRKShelves: stacked horizontal shelves of tiles (Continue Watching, Latest, ...), extracted from
// JellyfinTV's Home screen. See docs/components/Shelves.md.
//
// A view, not a screen: put it in any screen, give it a frame, set its sections, and forward keys
// with -frkKey:repeat:. It knows nothing about your data; blocks build and fill the tiles.
// Focus survives -frkSetSections: (matched by section key), so a refresh doesn't move the user.

#import "UI/FRKScreen.h"
#import "UI/FRKTile.h"

@interface FRKShelfSection : NSObject
@property (nonatomic, copy) NSString *key;                 // stable id; used to keep focus across reloads
@property (nonatomic, copy) NSString *title;               // heading above the shelf
@property (nonatomic, copy) NSArray *items;                // any objects; handed to frkConfigureTile
@property (nonatomic) FRKTileStyle style;
+ (instancetype)sectionWithKey:(NSString *)key title:(NSString *)title items:(NSArray *)items style:(FRKTileStyle)style;
@end

@interface FRKShelves : UIView
@property (nonatomic, copy) FRKTile *(^frkMakeTile)(FRKTileStyle style);                          // custom tile class
@property (nonatomic, copy) void (^frkConfigureTile)(FRKTile *tile, id item, FRKShelfSection *section);
@property (nonatomic, copy) void (^frkOnSelect)(FRKShelves *shelves, FRKShelfSection *section, id item, NSInteger index);
@property (nonatomic, copy) void (^frkOnOptions)(FRKShelves *shelves);                            // Play/Pause
@property (nonatomic, copy) void (^frkOnEdge)(FRKShelves *shelves, FRKKey key, BOOL isRepeat);    // a move that had nowhere to go
@property (nonatomic) BOOL frkFocused;                     // YES: the focused tile is lit. NO when focus is elsewhere
@property (nonatomic) CGFloat frkInset;                    // left/right margin, 60 design points

@property (nonatomic, readonly) NSArray *frkSections;      // FRKShelfSection objects
@property (nonatomic, readonly) FRKShelfSection *frkFocusedSection;
@property (nonatomic, readonly) NSInteger frkFocusedIndex; // item index inside the focused section
@property (nonatomic, readonly) id frkFocusedItem;

- (void)frkSetSections:(NSArray *)sections;               // rebuilds the shelves
- (void)frkRefocus:(BOOL)animated;                        // reapply focus, e.g. after changing frkFocused
- (BOOL)frkKey:(FRKKey)key repeat:(BOOL)isRepeat;         // arrows move, Select selects, Play/Pause = options
@end
