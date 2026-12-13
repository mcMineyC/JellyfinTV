// FRKRows: a reusable vertical list of text rows with a moving highlight.
// See docs/components/Rows.md.

#import "Core/FRKCore.h"

@interface FRKRows : UIView
@property (nonatomic) NSInteger frkIndex;
- (void)frkSetTitles:(NSArray *)titles values:(NSArray *)values;
- (void)frkMove:(NSInteger)index animated:(BOOL)animated;
- (NSInteger)frkCount;
@end
