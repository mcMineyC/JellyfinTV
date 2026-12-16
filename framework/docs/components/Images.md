# FRKImages

Async image loader with a memory cache and a disk cache. It loads from `http(s)` and from local `file`
URLs, ignores stale loads for recycled views, and can decode straight to a view-sized bitmap with rounded
corners baked in, which is what keeps tile grids smooth on the A5.

`#import "UI/FRKImages.h"` (or `FRKit.h`). Gallery scene: `images`.

## Screenshot

![images](../images/images.png)

## Example

```objc
UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake(x, y, w, w)];

[FRKImages load:url into:iv];                                          // plain: decoded at its own size, fades in
[FRKImages load:url into:iv size:iv.bounds.size radius:FRKP(24)];      // decoded at view size, rounded corners baked in
[FRKImages load:nil into:iv];                                          // nil URL clears the view
```

## Features

| Feature | Details |
|---|---|
| `+load:into:` | Downloads (or reads), decodes off the main thread, sets `image`, fades in over 0.2 s |
| `+load:into:size:radius:` | Draws aspect-fill into exactly `size` pixels, clipped to rounded corners. The view shows it 1:1: no mask, no scaling, no offscreen pass (`FRKTile` and `FRKGrid` use this) |
| Recycled views | Loading into a view that is already loading a different URL cancels the old download; a late reply for an old URL is dropped |
| Memory cache | `NSCache`, 48 MB of decoded pixels; keyed by URL (and size and radius for the sized variant) |
| Disk cache | `NSURLCache`, 64 MB, in the Caches folder named by `FRKImages.diskCacheName` (set from `FRKConfig.imageCacheName`) |
| File URLs | `file://` URLs are read directly, off the main thread, and skip the network and its disk cache |
| `nil` URL | Clears the view (`image = nil`) and cancels any download for it |

## Notes

- Only HTTP status 200 responses are used; anything else leaves the view empty.
- Decode failures leave the view empty; there is no placeholder or retry. Put a placeholder behind the
  view (as `FRKTile` does).
- The gallery loads Unsplash photos (`images.unsplash.com`, cropped to poster size). If the Apple TV can't fetch
  them, its old TLS stack or certificate store may be the cause; `capture-docs.sh --local-images` (or creating
  `Caches/ExampleTV-local-images`) switches to gradient posters drawn once into `Caches/ExampleTV-demo<N>.png`.
