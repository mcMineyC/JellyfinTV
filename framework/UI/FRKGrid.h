// FRKGrid: poster grid with paged loading and recycled tiles. See docs/components/Grid.md.
// The grid knows nothing about your data: it asks `frkLoader` for pages and hands items to blocks.

#import "UI/FRKScreen.h"
#import "UI/FRKTile.h"

typedef void (^FRKGridPageDone)(NSArray *items, NSInteger total, NSError *error);
typedef void (^FRKGridLoader)(NSInteger start, NSInteger limit, FRKGridPageDone done);

@interface FRKGrid : FRKScreen
- (instancetype)initWithTitle:(NSString *)title loader:(FRKGridLoader)loader;
@property (nonatomic, copy) FRKGridLoader frkLoader;
@property (nonatomic) FRKTileStyle frkTileStyle;                  // set before pushing
@property (nonatomic) NSInteger frkColumns;                       // 6
@property (nonatomic) NSInteger frkPageSize;                      // 60
@property (nonatomic, copy) FRKTile *(^frkMakeTile)(FRKTileStyle style);          // custom tile class
@property (nonatomic, copy) void (^frkConfigureTile)(FRKTile *tile, id item);     // item nil = clear
@property (nonatomic, copy) void (^frkOnSelect)(FRKGrid *grid, id item, NSInteger index);
@property (nonatomic, copy) void (^frkOnOptions)(FRKGrid *grid);  // Play/Pause (when set)
@property (nonatomic, copy) NSString *(^frkCountText)(NSInteger total);
@property (nonatomic, copy) NSString *(^frkErrorText)(NSError *error);
@property (nonatomic, readonly) NSInteger frkFocusIndex;
- (id)frkItemAtIndex:(NSInteger)index;                            // nil if not loaded
- (void)frkReload;                                                // start over from page 0
@end
