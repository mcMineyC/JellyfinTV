// Image loading: network (and local file) + memory cache + off-main-thread decoding.

#import "FRKit.h"

static char kImageURLKey, kImageTaskKey;
static NSString *gDiskCacheName = @"FRKitImages";

@implementation FRKImages

+ (NSString *)diskCacheName { return gDiskCacheName; }
+ (void)setDiskCacheName:(NSString *)name { if (name.length) gDiskCacheName = [name copy]; }

+ (NSCache *)cache {
    static NSCache *c; static dispatch_once_t once;
    dispatch_once(&once, ^{
        c = [[NSCache alloc] init];
        c.totalCostLimit = 48 * 1024 * 1024;   // decoded bytes; the box has 512MB total
    });
    return c;
}

+ (NSURLSession *)session {
    static NSURLSession *s; static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration defaultSessionConfiguration];
        cfg.HTTPMaximumConnectionsPerHost = 4;
        cfg.timeoutIntervalForRequest = 30;
        cfg.URLCache = [[NSURLCache alloc] initWithMemoryCapacity:0 diskCapacity:64 * 1024 * 1024
                                                         diskPath:gDiskCacheName];
        s = [NSURLSession sessionWithConfiguration:cfg];
    });
    return s;
}

// Decode off the main thread so scrolling stays smooth on the single-core A5.
// With a target size, the image is drawn aspect-fill into exactly that many pixels and
// clipped to rounded corners, so the view displays it 1:1 without a mask.
+ (UIImage *)decode:(NSData *)data size:(CGSize)px radius:(CGFloat)radius {
    UIImage *img = [UIImage imageWithData:data];
    if (!img) return nil;
    CGSize size = img.size;
    if (size.width < 1 || size.height < 1) return nil;
    BOOL fit = px.width >= 1 && px.height >= 1;
    CGSize canvas = fit ? px : size;
    UIGraphicsBeginImageContextWithOptions(canvas, !(fit && radius > 0), 1);
    CGRect r = CGRectMake(0, 0, size.width, size.height);
    if (fit) {
        CGFloat k = MAX(px.width / size.width, px.height / size.height);
        CGSize d = CGSizeMake(size.width * k, size.height * k);
        r = CGRectMake((px.width - d.width) / 2, (px.height - d.height) / 2, d.width, d.height);
        if (radius > 0)
            [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, px.width, px.height) cornerRadius:radius] addClip];
        CGContextSetInterpolationQuality(UIGraphicsGetCurrentContext(), kCGInterpolationHigh);
    }
    [img drawInRect:r];
    UIImage *out = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return out ?: img;
}

+ (void)load:(NSURL *)url into:(UIImageView *)view {
    [self load:url into:view size:CGSizeZero radius:0];
}

+ (void)load:(NSURL *)url into:(UIImageView *)view size:(CGSize)px radius:(CGFloat)radius {
    // A recycled view no longer wants what it was loading: stop that download.
    NSURLSessionDataTask *old = objc_getAssociatedObject(view, &kImageTaskKey);
    NSURL *oldURL = objc_getAssociatedObject(view, &kImageURLKey);
    if (old && ![oldURL isEqual:url]) [old cancel];
    objc_setAssociatedObject(view, &kImageTaskKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(view, &kImageURLKey, url, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!url) { view.image = nil; return; }
    BOOL fit = px.width >= 1 && px.height >= 1;
    id key = fit ? [NSString stringWithFormat:@"%@#%.0fx%.0f/%.0f", url.absoluteString, px.width, px.height, radius] : url;
    UIImage *cached = [[self cache] objectForKey:key];
    if (cached) { view.image = cached; return; }
    view.image = nil;
    __weak UIImageView *weakView = view;
    // Shared by the network and file paths: decode, cache, and show it if the view still wants this URL.
    void (^finish)(NSData *) = ^(NSData *data) {
        UIImage *img = [self decode:data size:px radius:radius];
        if (!img) return;
        [[self cache] setObject:img forKey:key cost:(NSUInteger)(img.size.width * img.size.height * 4)];
        dispatch_async(dispatch_get_main_queue(), ^{
            UIImageView *v = weakView;
            if (!v || ![objc_getAssociatedObject(v, &kImageURLKey) isEqual:url]) return;
            objc_setAssociatedObject(v, &kImageTaskKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            v.image = img;
            v.alpha = 0;
            [UIView animateWithDuration:0.2 animations:^{ v.alpha = 1; }];
        });
    };
    if (url.isFileURL) {                      // local files skip the network and its cache
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            NSData *data = [NSData dataWithContentsOfURL:url];
            if (data.length) finish(data);
        });
        return;
    }
    NSURLSessionDataTask *task = [[self session] dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        if (err || !data.length || ![resp isKindOfClass:[NSHTTPURLResponse class]] || [(NSHTTPURLResponse *)resp statusCode] != 200) return;
        finish(data);
    }];
    objc_setAssociatedObject(view, &kImageTaskKey, task, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [task resume];
}

@end
