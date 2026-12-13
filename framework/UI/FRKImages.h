// FRKImages: async image loader with memory and disk cache. See docs/components/Images.md.

#import "Core/FRKCore.h"

@interface FRKImages : NSObject
// Disk cache folder name (inside Caches). FRKRuntimeStart sets it from FRKConfig.imageCacheName.
@property (class, nonatomic, copy) NSString *diskCacheName;
+ (void)load:(NSURL *)url into:(UIImageView *)view;   // cancels/ignores stale loads
// Decodes straight to a px-sized aspect-fill bitmap with rounded corners baked in, so the
// view needs no clipping or scaling (no offscreen passes while scrolling).
+ (void)load:(NSURL *)url into:(UIImageView *)view size:(CGSize)px radius:(CGFloat)radius;
@end
