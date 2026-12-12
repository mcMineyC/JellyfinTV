// Theme, metrics, fonts, colours.

#import "FRKit.h"

@implementation FRKTheme

+ (FRKTheme *)shared {
    static FRKTheme *t; static dispatch_once_t once;
    dispatch_once(&once, ^{ t = [[FRKTheme alloc] init]; });
    return t;
}

- (instancetype)init {
    if ((self = [super init])) {
        _background = FRKRGB(0x101014);
        _card = FRKRGB(0x23232b);
        _accent = FRKRGB(0x00a4dc);
        _text = [UIColor whiteColor];
        _dim = FRKRGB(0x9a9aa6);
        _regularFontName = @"HelveticaNeue";
        _mediumFontName = @"HelveticaNeue-Medium";
        _lightFontName = @"HelveticaNeue-Light";
        _designHeight = 720;
    }
    return self;
}

@end

CGSize FRKScreenSize(void) {
    static CGSize size; static dispatch_once_t once;
    dispatch_once(&once, ^{
        Class w = BRC(BRWindow);
        if (w) size = [w interfaceFrame].size;
        if (size.width < 100 || size.height < 100) size = [UIScreen mainScreen].bounds.size;
        FRKLog(@"interface %.0fx%.0f screen scale %.1f", size.width, size.height, [UIScreen mainScreen].scale);
    });
    return size;
}

CGFloat FRKP(CGFloat v) { return floor(v * FRKScreenSize().height / [FRKTheme shared].designHeight + 0.5); }

UIFont *FRKFont(CGFloat s) {
    return [UIFont fontWithName:[FRKTheme shared].regularFontName size:FRKP(s)] ?: [UIFont systemFontOfSize:FRKP(s)];
}
UIFont *FRKBoldFont(CGFloat s) {
    return [UIFont fontWithName:[FRKTheme shared].mediumFontName size:FRKP(s)] ?: [UIFont boldSystemFontOfSize:FRKP(s)];
}
UIFont *FRKLightFont(CGFloat s) {
    return [UIFont fontWithName:[FRKTheme shared].lightFontName size:FRKP(s)] ?: FRKFont(s);
}

UIColor *FRKRGB(uint32_t hex) {
    return [UIColor colorWithRed:((hex >> 16) & 0xff) / 255.0 green:((hex >> 8) & 0xff) / 255.0
                            blue:(hex & 0xff) / 255.0 alpha:1];
}

UILabel *FRKLabel(UIFont *font, UIColor *color, NSInteger lines) {
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectZero];
    l.font = font; l.textColor = color; l.numberOfLines = lines;
    l.backgroundColor = [UIColor clearColor];
    l.lineBreakMode = NSLineBreakByTruncatingTail;
    return l;
}
