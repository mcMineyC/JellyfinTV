// FRKTile: artwork tile with title, subtitle, progress bar and badge. Data-agnostic.
// See docs/components/Tile.md.

#import "Core/FRKCore.h"
#import "UI/FRKImages.h"

typedef NS_ENUM(NSInteger, FRKTileStyle) { FRKTilePoster, FRKTileThumb, FRKTileSquare, FRKTileAction };

@interface FRKTile : UIView
+ (CGSize)sizeForStyle:(FRKTileStyle)style;
+ (CGSize)artSizeForStyle:(FRKTileStyle)style;
- (instancetype)initWithStyle:(FRKTileStyle)style;
@property (nonatomic, readonly) FRKTileStyle frkStyle;
@property (nonatomic) BOOL frkLit;
- (void)setFrkLit:(BOOL)lit animated:(BOOL)animated;
// Everything optional. `progress` 0..1 draws a bar when strictly between 0.01 and 0.99.
// An action tile only shows `placeholder`. All nil clears the tile.
- (void)frkSetTitle:(NSString *)title subtitle:(NSString *)subtitle placeholder:(NSString *)placeholder
           imageURL:(NSURL *)imageURL progress:(double)progress badge:(NSString *)badge;
@end
