// The FRKit gallery: one scene per component feature. Used for the screenshots in docs/images/
// (tools/capture-docs.sh drives it over SSH) and as a runnable example of every component.

#import "FRKit.h"

// Each scene is a dictionary: @"id" (also the screenshot's file name), @"group" (the component),
// @"title" (what it shows) and @"build" (a block returning a fresh screen).
typedef FRKScreen *(^GallerySceneBuilder)(void);

NSArray *GalleryScenes(void);
NSDictionary *GalleryScene(NSString *sceneId);
NSArray *GalleryGroups(void);                       // component names, in order
