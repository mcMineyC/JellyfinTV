// Minimal FRKit appliance: a menu with a toggle, a text entry, a PIN prompt and a poster grid.
// Build from framework/example with `make`. See ../docs/01-getting-started.md.

#import "FRKit.h"

static FRKSettings *Settings(void) {
    static FRKSettings *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        s = [[FRKSettings alloc] initWithPath:@"/var/mobile/Library/Preferences/ExampleTV.plist"];
        [s registerDefaults:@{@"name": @"Apple TV", @"autoplay": @YES, @"pin": @""}];
        s.knownKeysOnly = YES;
    });
    return s;
}

// A poster grid fed from a fake data source, to show the paged-loader contract.
static FRKScreen *MakeGrid(void) {
    FRKGrid *grid = [[FRKGrid alloc] initWithTitle:@"Grid" loader:^(NSInteger start, NSInteger limit,
                                                                    FRKGridPageDone done) {
        NSInteger total = 500;
        NSMutableArray *items = [NSMutableArray array];
        for (NSInteger i = start; i < MIN(start + limit, total); i++)
            [items addObject:[NSString stringWithFormat:@"Item %ld", (long)i + 1]];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ done(items, total, nil); });
    }];
    grid.frkTileStyle = FRKTileSquare;
    grid.frkConfigureTile = ^(FRKTile *tile, id item) {
        [tile frkSetTitle:item subtitle:nil placeholder:item imageURL:nil progress:0 badge:nil];
    };
    grid.frkOnSelect = ^(FRKGrid *g, id item, NSInteger index) { [g frkToast:item]; };
    return grid;
}

static FRKScreen *MakeHome(void) {
    FRKMenu *menu = [FRKMenu menuWithTitle:@"Example" items:nil];
    __weak FRKMenu *weak = menu;
    menu.frkItemsBlock = ^NSArray *{
        FRKSettings *s = Settings();
        return @[
            [FRKMenuItem title:@"Autoplay" value:[s boolForKey:@"autoplay"] ? @"On" : @"Off" action:^{
                [s setBool:![s boolForKey:@"autoplay"] forKey:@"autoplay"];
                [weak frkReload];
            }],
            [FRKMenuItem title:@"Name" value:[s stringForKey:@"name"] action:^{
                // The keyboard pops itself before calling done.
                FRKKeyboard *kb = [[FRKKeyboard alloc] initWithTitle:@"Name" text:[s stringForKey:@"name"]
                                                              secure:NO done:^(NSString *text) {
                    [s setObject:text forKey:@"name"];
                    [weak frkReload];
                }];
                [weak frkPush:kb];
            }],
            [FRKMenuItem title:@"Set PIN" value:[[s stringForKey:@"pin"] length] ? @"Set" : @"None" action:^{
                FRKPinPad *pad = [[FRKPinPad alloc] initWithTitle:@"New PIN" mode:FRKPinNew validate:nil
                                                             done:^(NSString *pin) {
                    [s setObject:pin forKey:@"pin"];
                    [weak frkReload];
                }];
                [weak frkPush:pad];     // done pops by default
            }],
            [FRKMenuItem title:@"Grid" value:nil action:^{ [weak frkPush:MakeGrid()]; }],
        ];
    };
    menu.frkFooter = @"FRKit example appliance";
    return menu;
}

@interface ExampleAppliance : FRKAppliance
@end

@implementation ExampleAppliance
+ (FRKApplianceConfig *)frkConfig {
    FRKApplianceConfig *c = [[FRKApplianceConfig alloc] init];
    c.name = @"Example";
    c.identifier = @"example";
    c.fallbackKey = @"com.apple.frontrow.appliance.exampletv";
    c.makeRootScreen = ^FRKScreen *{ return MakeHome(); };
    return c;
}
@end

__attribute__((constructor))
static void ExampleInit(void) {
    @autoreleasepool {
        FRKRuntimeStart([FRKConfig configWithAppName:@"ExampleTV"], nil);
    }
}
