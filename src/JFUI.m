// JFTile: the toolkit's FRKTile fed from a Jellyfin BaseItemDto.

#import "JF.h"

@implementation JFTile

- (void)setJfItem:(NSDictionary *)item {
    if (_jfItem == item) return;
    _jfItem = item;
    if (!item) {
        [self frkSetTitle:nil subtitle:nil placeholder:nil imageURL:nil progress:0 badge:nil];
        return;
    }
    FRKTileStyle style = self.frkStyle;
    NSString *name = JFStr(item[@"Name"]);
    if (style == FRKTileAction) {
        [self frkSetTitle:nil subtitle:nil placeholder:name imageURL:nil progress:0 badge:nil];
        return;
    }
    BOOL music = JFIsMusic(item);                 // play counts make poor badges for songs and albums
    NSInteger unplayed = [item[@"UserData"][@"UnplayedItemCount"] integerValue];
    NSString *badge = nil;
    if (music) badge = nil;
    else if (unplayed > 0) badge = unplayed > 99 ? @"99+" : [NSString stringWithFormat:@"%ld", (long)unplayed];
    else if (JFPlayed(item)) badge = @"✓";
    [self frkSetTitle:JFItemTitle(item, style)
             subtitle:JFItemSubtitle(item, style)
          placeholder:name
             imageURL:JFImageURL(item, style, [FRKTile artSizeForStyle:style].width)
             progress:music ? 0 : JFProgress(item)
                badge:badge];
}

@end
