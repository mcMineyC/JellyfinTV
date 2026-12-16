// Gallery scenes: one per component feature. See Gallery.h.

#import "Gallery.h"

// ---- helpers -------------------------------------------------------------------

static NSString *const kVideoURLFile = @"/var/mobile/Library/Caches/ExampleTV-video-url";
static NSString *const kDefaultVideo = @"http://devimages.apple.com/iphone/samples/bipbop/bipbopall.m3u8";

// A generated gradient poster with a big letter, written once to Caches so scenes have real artwork
// to load without shipping image files or needing a network.
static NSURL *LocalDemoImage(int index) {
    index = ((index % 6) + 6) % 6;
    NSString *path = [NSString stringWithFormat:@"/var/mobile/Library/Caches/ExampleTV-demo%d.png", index];
    if (![[NSFileManager defaultManager] fileExistsAtPath:path]) {
        static const uint32_t pairs[6][2] = {
            {0x0aa5b8, 0x3a3fcc}, {0xe0662c, 0x9c1f5a}, {0x3fae5a, 0x0e6b7d},
            {0x8a4fd0, 0x2a2f8f}, {0xd9a21b, 0xc0452b}, {0x2b86d9, 0x16384f},
        };
        CGSize size = CGSizeMake(640, 960);
        UIGraphicsBeginImageContextWithOptions(size, YES, 1);
        CGContextRef c = UIGraphicsGetCurrentContext();
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        NSArray *colors = @[(id)FRKRGB(pairs[index][0]).CGColor, (id)FRKRGB(pairs[index][1]).CGColor];
        CGGradientRef g = CGGradientCreateWithColors(cs, (__bridge CFArrayRef)colors, NULL);
        CGContextDrawLinearGradient(c, g, CGPointMake(0, 0), CGPointMake(size.width, size.height), 0);
        CGGradientRelease(g);
        CGColorSpaceRelease(cs);
        NSString *letter = [NSString stringWithFormat:@"%c", 'A' + index];
        NSMutableParagraphStyle *centered = [[NSMutableParagraphStyle alloc] init];
        centered.alignment = NSTextAlignmentCenter;
        UIFont *font = [UIFont fontWithName:@"HelveticaNeue-Bold" size:360] ?: FRKBoldFont(360);
        [letter drawInRect:CGRectMake(0, 260, size.width, 440)
            withAttributes:@{NSFontAttributeName: font,
                             NSForegroundColorAttributeName: [UIColor colorWithWhite:1 alpha:0.4],
                             NSParagraphStyleAttributeName: centered}];
        UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
        [UIImagePNGRepresentation(img) writeToFile:path atomically:YES];
    }
    return [NSURL fileURLWithPath:path];
}

// Demo artwork: Unsplash photos (cropped server-side to poster proportions). If the Apple TV can't
// fetch them (its old TLS stack and certificate store may refuse), create the file named below, or
// run capture-docs.sh with --local-images, to use the generated gradient posters instead.
static NSString *const kLocalImagesFlag = @"/var/mobile/Library/Caches/ExampleTV-local-images";

static NSURL *DemoImage(int index) {
    if ([[NSFileManager defaultManager] fileExistsAtPath:kLocalImagesFlag]) return LocalDemoImage(index);
    static NSString *const photos[6] = {
        @"photo-1506905925346-21bda4d32df4",    // mountains
        @"photo-1469474968028-56623f02e42e",    // valley
        @"photo-1441974231531-c6227db76b6e",    // forest
        @"photo-1470071459604-3b5ec3a7fe05",    // misty hills
        @"photo-1500530855697-b586d89ba3ee",    // landscape
        @"photo-1501785888041-af3ef285b470",    // lake
    };
    index = ((index % 6) + 6) % 6;
    return [NSURL URLWithString:[NSString stringWithFormat:
            @"https://images.unsplash.com/%@?w=640&h=960&fit=crop&q=70", photos[index]]];
}

static NSURL *DemoVideoURL(void) {
    NSString *s = [NSString stringWithContentsOfFile:kVideoURLFile encoding:NSUTF8StringEncoding error:nil];
    s = [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return [NSURL URLWithString:s.length ? s : kDefaultVideo];
}

static void Header(FRKScreen *screen, NSString *title, NSString *subtitle) {
    CGFloat w = screen.frkRoot.bounds.size.width;
    UILabel *t = FRKLabel(FRKLightFont(36), FRKColorText, 1);
    t.textAlignment = NSTextAlignmentCenter;
    t.text = title;
    t.frame = CGRectMake(0, FRKP(46), w, FRKP(48));
    [screen.frkRoot addSubview:t];
    UILabel *s = FRKLabel(FRKFont(20), FRKColorDim, 1);
    s.textAlignment = NSTextAlignmentCenter;
    s.text = subtitle;
    s.frame = CGRectMake(0, FRKP(100), w, FRKP(28));
    [screen.frkRoot addSubview:s];
}

static UILabel *Cap(UIView *parent, NSString *text, CGRect frame) {
    UILabel *l = FRKLabel(FRKFont(16), FRKColorDim, 3);
    l.textAlignment = NSTextAlignmentCenter;
    l.text = text;
    l.frame = frame;
    [parent addSubview:l];
    return l;
}

static NSString *KeyName(FRKKey key) {
    static NSArray *names;
    if (!names) names = @[@"None", @"Up", @"Down", @"Left", @"Right", @"Select", @"Menu", @"Play/Pause", @"Select hold", @"Fast forward", @"Rewind"];
    return key >= 0 && key < (FRKKey)names.count ? names[key] : @"?";
}

// ---- FRKScreen -----------------------------------------------------------------

static FRKScreen *SceneBusy(void) {
    FRKScreen *s = [FRKScreen screenWithBuild:^(FRKScreen *screen) {
        Header(screen, @"FRKScreen", @"frkBusy:YES shows the spinner while something loads");
    }];
    s.frkOnAppear = ^(FRKScreen *screen, BOOL first) { [screen frkBusy:YES]; };
    return s;
}

static FRKScreen *SceneNotice(void) {
    FRKScreen *s = [FRKScreen screenWithBuild:^(FRKScreen *screen) {
        Header(screen, @"FRKScreen", @"frkNotice: centers a message; frkToast: shows a transient one");
    }];
    s.frkOnAppear = ^(FRKScreen *screen, BOOL first) {
        [screen frkNotice:@"Could not reach the server.\nPress Select to retry."];
        [screen frkToast:@"Toast: saved to your profile"];
    };
    return s;
}

static FRKScreen *SceneKeys(void) {
    __block UILabel *big = nil, *small = nil;
    FRKScreen *s = [FRKScreen screenWithBuild:^(FRKScreen *screen) {
        Header(screen, @"FRKScreen", @"frkOnKey / frkOnKeyUp / frkOnText receive the remote and keyboard");
        CGSize sz = screen.frkRoot.bounds.size;
        big = FRKLabel(FRKLightFont(96), FRKColorText, 1);
        big.textAlignment = NSTextAlignmentCenter;
        big.text = @"Press a key";
        big.frame = CGRectMake(0, sz.height / 2 - FRKP(80), sz.width, FRKP(120));
        [screen.frkRoot addSubview:big];
        small = FRKLabel(FRKFont(22), FRKColorDim, 1);
        small.textAlignment = NSTextAlignmentCenter;
        small.text = @"Menu goes back (return NO from frkOnKey)";
        small.frame = CGRectMake(0, sz.height / 2 + FRKP(50), sz.width, FRKP(30));
        [screen.frkRoot addSubview:small];
    }];
    s.frkOnKey = ^BOOL(FRKScreen *screen, FRKKey key, BOOL isRepeat) {
        if (key == FRKKeyMenu) return NO;
        big.text = KeyName(key);
        small.text = isRepeat ? @"repeating: the arrows repeat while held (frkWantsRepeat)" : @"pressed";
        return YES;
    };
    s.frkOnKeyUp = ^(FRKScreen *screen, FRKKey key) { small.text = @"released"; };
    s.frkOnText = ^(FRKScreen *screen, NSString *text) { big.text = text; small.text = @"typed on a Bluetooth keyboard or the Remote app"; };
    return s;
}

// ---- FRKImages -----------------------------------------------------------------

static FRKScreen *SceneImages(void) {
    return [FRKScreen screenWithBuild:^(FRKScreen *screen) {
        Header(screen, @"FRKImages", @"Async loading with a memory and disk cache; http(s) and file URLs");
        CGFloat w = FRKP(240), gap = FRKP(80), total = 3 * w + 2 * gap;
        CGFloat x0 = (screen.frkRoot.bounds.size.width - total) / 2, y = FRKP(190);
        NSArray *caps = @[@"+load:into:\nloads and fades in; aspect-fill is up to the view",
                          @"+load:into:size:radius:\ndecoded at view size with rounded corners baked in",
                          @"+load:nil into:\na nil URL clears the view"];
        for (int i = 0; i < 3; i++) {
            UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake(x0 + i * (w + gap), y, w, w)];
            iv.backgroundColor = FRKColorCard;
            [screen.frkRoot addSubview:iv];
            if (i == 0) {
                iv.contentMode = UIViewContentModeScaleAspectFill;
                iv.clipsToBounds = YES;
                [FRKImages load:DemoImage(0) into:iv];
            } else if (i == 1) {
                iv.contentMode = UIViewContentModeScaleToFill;
                [FRKImages load:DemoImage(1) into:iv size:iv.bounds.size radius:FRKP(24)];
            } else {
                [FRKImages load:nil into:iv];
            }
            Cap(screen.frkRoot, caps[i], CGRectMake(iv.frame.origin.x - FRKP(30), y + w + FRKP(24), w + FRKP(60), FRKP(80)));
        }
    }];
}

// ---- FRKRows -------------------------------------------------------------------

static FRKScreen *SceneRows(void) {
    FRKRows *rows = [[FRKRows alloc] initWithFrame:CGRectMake((FRKScreenSize().width - FRKP(760)) / 2, FRKP(160), FRKP(760), FRKP(330))];
    [rows frkSetTitles:@[@"Playback", @"Audio", @"Subtitles", @"Network", @"Storage", @"About"]
                values:@[@"", @"Stereo", @"English", @"Wi-Fi", @"12 GB", @"1.0"]];
    [rows frkMove:2 animated:NO];
    FRKScreen *s = [FRKScreen screenWithBuild:^(FRKScreen *screen) {
        Header(screen, @"FRKRows", @"A highlighted list; frkSetTitles:values: fills it, frkMove:animated: moves the highlight");
        [screen.frkRoot addSubview:rows];
    }];
    s.frkOnKey = ^BOOL(FRKScreen *screen, FRKKey key, BOOL isRepeat) {
        if (key == FRKKeyUp) { [rows frkMove:rows.frkIndex - 1 animated:YES]; return YES; }
        if (key == FRKKeyDown) { [rows frkMove:rows.frkIndex + 1 animated:YES]; return YES; }
        return NO;
    };
    return s;
}

// ---- FRKMenu -------------------------------------------------------------------

static BOOL gAutoplay = YES;
static int gQuality = 1;

static FRKScreen *SceneMenu(void) {
    FRKMenu *m = [FRKMenu menuWithTitle:@"Settings" items:^NSArray *{
        NSArray *q = @[@"480p", @"720p", @"1080p"];
        return @[
            [FRKMenuItem title:@"Autoplay next episode" value:gAutoplay ? @"On" : @"Off" action:^{ gAutoplay = !gAutoplay; }],
            [FRKMenuItem title:@"Streaming quality" value:q[gQuality] action:^{ gQuality = (gQuality + 1) % 3; }],
            [FRKMenuItem title:@"Subtitles" value:@"Off" action:nil],
            [FRKMenuItem title:@"About" value:@"›" action:^{ FRKToastNext(@"FRKit gallery"); }],
        ];
    }];
    m.frkFooter = @"Rows show live values; the items block re-runs after every selection.\nfrkFocus picks the starting row.";
    m.frkFocus = 1;
    return m;
}

// ---- FRKKeyboard ---------------------------------------------------------------

static FRKScreen *SceneKeyboard(void) {
    FRKKeyboard *k = [[FRKKeyboard alloc] initWithTitle:@"Server address" text:@"http://" secure:NO done:^(NSString *text) {
        FRKToastNext([NSString stringWithFormat:@"Saved %@", text]);
    }];
    k.frkOnChange = ^(NSString *text) { FRKLog(@"keyboard text: %@", text); };
    return k;
}

static FRKScreen *SceneKeyboardSecure(void) {
    return [[FRKKeyboard alloc] initWithTitle:@"Password" text:@"hunter2" secure:YES done:^(NSString *text) {
        FRKToastNext(@"Password saved");
    }];
}

// ---- FRKPinPad -----------------------------------------------------------------

static FRKScreen *ScenePinVerify(void) {
    return [[FRKPinPad alloc] initWithTitle:@"Enter PIN" mode:FRKPinVerify
                                   validate:^BOOL(NSString *pin) { return [pin isEqualToString:@"1234"]; }
                                       done:nil];            // nil done: pop when the PIN is accepted
}

static FRKScreen *ScenePinSix(void) {
    FRKPinPad *p = [[FRKPinPad alloc] initWithTitle:@"Enter your 6-digit PIN" mode:FRKPinVerify
                                           validate:^BOOL(NSString *pin) { return [pin isEqualToString:@"123456"]; }
                                               done:nil];
    p.frkLength = 6;
    return p;
}

static FRKScreen *ScenePinNew(void) {
    __block __weak FRKPinPad *weakPad = nil;
    FRKPinPad *p = [[FRKPinPad alloc] initWithTitle:@"Choose a PIN" mode:FRKPinNew validate:nil
                                               done:^(NSString *pin) {
        [weakPad frkPop];                       // with a done block, the pad leaves the stack only if you pop it
        FRKToastNext(@"PIN set");
    }];
    weakPad = p;
    return p;
}

// ---- FRKTile -------------------------------------------------------------------

static void AddTile(FRKScreen *screen, FRKTileStyle style, CGFloat x, CGFloat y, NSString *title, NSString *sub,
                    NSString *placeholder, NSURL *url, double progress, NSString *badge, BOOL lit, NSString *caption) {
    FRKTile *t = [[FRKTile alloc] initWithStyle:style];
    CGRect f = t.frame;
    f.origin = CGPointMake(x, y);
    t.frame = f;
    [screen.frkRoot addSubview:t];
    [t frkSetTitle:title subtitle:sub placeholder:placeholder imageURL:url progress:progress badge:badge];
    [t setFrkLit:lit animated:NO];
    Cap(screen.frkRoot, caption, CGRectMake(x - FRKP(24), y + f.size.height + FRKP(34), f.size.width + FRKP(48), FRKP(90)));
}

static FRKScreen *SceneTiles(void) {
    return [FRKScreen screenWithBuild:^(FRKScreen *screen) {
        Header(screen, @"FRKTile", @"Four styles; title, subtitle, image, progress, badge and a lit (focused) state");
        FRKTileStyle styles[5] = {FRKTilePoster, FRKTileThumb, FRKTileSquare, FRKTileAction, FRKTilePoster};
        CGFloat gap = FRKP(44), total = 4 * gap, y = FRKP(170);
        for (int i = 0; i < 5; i++) total += [FRKTile sizeForStyle:styles[i]].width;
        CGFloat x = (screen.frkRoot.bounds.size.width - total) / 2;
        AddTile(screen, FRKTilePoster, x, y, @"Poster", @"2024", @"Poster", DemoImage(0), 0.4, @"3", YES,
                @"frkLit: scales up with a ring\nprogress bar, badge");
        x += [FRKTile sizeForStyle:FRKTilePoster].width + gap;
        AddTile(screen, FRKTileThumb, x, y, @"Thumb", @"S1:E4", @"Thumb", DemoImage(3), 0.75, nil, NO,
                @"16:9 thumbnail\nprogress only");
        x += [FRKTile sizeForStyle:FRKTileThumb].width + gap;
        AddTile(screen, FRKTileSquare, x, y, @"Square", @"Album", @"Square", DemoImage(2), 0, @"NEW", NO,
                @"album art\nbadge only");
        x += [FRKTile sizeForStyle:FRKTileSquare].width + gap;
        AddTile(screen, FRKTileAction, x, y, nil, nil, @"Settings", nil, 0, nil, NO,
                @"action tile: only the placeholder text");
        x += [FRKTile sizeForStyle:FRKTileAction].width + gap;
        AddTile(screen, FRKTilePoster, x, y, nil, nil, nil, nil, 0, nil, NO,
                @"all nil: cleared,\nready for reuse");
    }];
}

// ---- FRKGrid -------------------------------------------------------------------

static FRKScreen *SceneGrid(void) {
    FRKGrid *g = [[FRKGrid alloc] initWithTitle:@"Library" loader:^(NSInteger start, NSInteger limit, FRKGridPageDone done) {
        NSInteger total = 500;
        NSMutableArray *items = [NSMutableArray array];
        for (NSInteger i = start; i < MIN(start + limit, total); i++) [items addObject:@(i)];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            done(items, total, nil);                 // one page at a time; total sizes the scrollbar
        });
    }];
    g.frkTileStyle = FRKTileSquare;
    g.frkColumns = 6;
    g.frkPageSize = 60;
    g.frkConfigureTile = ^(FRKTile *tile, id item) {
        if (!item) { [tile frkSetTitle:nil subtitle:nil placeholder:nil imageURL:nil progress:0 badge:nil]; return; }   // nil = clear
        NSInteger i = [item integerValue];
        NSString *name = [NSString stringWithFormat:@"Item %ld", (long)i + 1];
        [tile frkSetTitle:name subtitle:i % 2 ? @"Album" : @"Single" placeholder:name imageURL:DemoImage((int)i % 6)
                 progress:i % 3 == 0 ? 0.5 : 0 badge:i % 7 == 0 ? @"NEW" : nil];
    };
    g.frkCountText = ^NSString *(NSInteger total) { return [NSString stringWithFormat:@"%ld items", (long)total]; };
    g.frkOnSelect = ^(FRKGrid *grid, id item, NSInteger index) { [grid frkToast:[NSString stringWithFormat:@"Selected item %ld", (long)index + 1]]; };
    g.frkOnOptions = ^(FRKGrid *grid) { [grid frkToast:@"Play/Pause: options"]; };
    return g;
}

// ---- FRKShelves ----------------------------------------------------------------

static NSArray *ShelfItems(int count, NSString *prefix, BOOL withProgress, BOOL withBadge) {
    NSMutableArray *a = [NSMutableArray array];
    for (int i = 0; i < count; i++) {
        NSMutableDictionary *d = [@{@"title": [NSString stringWithFormat:@"%@ %d", prefix, i + 1],
                                    @"sub": i % 2 ? @"2023" : @"2024", @"img": DemoImage(i + 1)} mutableCopy];
        if (withProgress && i % 2 == 0) d[@"progress"] = @(0.25 + 0.15 * i);
        if (withBadge && i % 3 == 0) d[@"badge"] = @"NEW";
        [a addObject:d];
    }
    return a;
}

static FRKScreen *SceneShelves(void) {
    CGSize sz = FRKScreenSize();
    FRKShelves *sh = [[FRKShelves alloc] initWithFrame:CGRectMake(0, FRKP(130), sz.width, sz.height - FRKP(130))];
    sh.frkConfigureTile = ^(FRKTile *tile, id item, FRKShelfSection *section) {
        NSDictionary *d = item;
        [tile frkSetTitle:d[@"title"] subtitle:d[@"sub"] placeholder:d[@"title"] imageURL:d[@"img"]
                 progress:[d[@"progress"] doubleValue] badge:d[@"badge"]];
    };
    __weak FRKShelves *wsh = sh;
    FRKScreen *s = [FRKScreen screenWithBuild:^(FRKScreen *screen) {
        Header(screen, @"FRKShelves", @"Stacked shelves; arrows move, Select selects, focus survives a reload");
        [screen.frkRoot addSubview:sh];
        [sh frkSetSections:@[
            [FRKShelfSection sectionWithKey:@"resume" title:@"Continue Watching" items:ShelfItems(6, @"Episode", YES, NO) style:FRKTileThumb],
            [FRKShelfSection sectionWithKey:@"latest" title:@"Latest Movies" items:ShelfItems(8, @"Movie", NO, YES) style:FRKTilePoster],
            [FRKShelfSection sectionWithKey:@"more" title:@"More" items:@[@{@"title": @"Search"}, @{@"title": @"Settings"}, @{@"title": @"Exit"}] style:FRKTileAction],
        ]];
    }];
    __weak FRKScreen *ws = s;
    sh.frkOnSelect = ^(FRKShelves *shelves, FRKShelfSection *section, id item, NSInteger index) {
        [ws frkToast:[NSString stringWithFormat:@"%@: item %ld", section.title, (long)index + 1]];
    };
    sh.frkOnOptions = ^(FRKShelves *shelves) { [ws frkToast:@"Play/Pause: options"]; };
    s.frkOnKey = ^BOOL(FRKScreen *screen, FRKKey key, BOOL isRepeat) { return [wsh frkKey:key repeat:isRepeat]; };
    // sh is held by the screen's root view once built; keep it alive from the key block too.
    objc_setAssociatedObject(s, "frkShelves", sh, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return s;
}

// ---- FRKTextField --------------------------------------------------------------

static FRKScreen *SceneTextField(void) {
    NSMutableArray *fields = [NSMutableArray array];
    __block NSInteger focus = 0;
    FRKScreen *s = [FRKScreen screenWithBuild:^(FRKScreen *screen) {
        Header(screen, @"FRKTextField", @"Up/Down move focus; Select edits through FRKKeyboard (frkEditFrom:title:)");
        CGFloat w = FRKP(760), x = (screen.frkRoot.bounds.size.width - w) / 2, y = FRKP(170);
        NSArray *specs = @[
            @{@"cap": @"Name", @"text": @"Apple TV"},
            @{@"cap": @"Server", @"ph": @"http://192.168.1.10:8096", @"text": @""},
            @{@"cap": @"Password", @"text": @"hunter2", @"secure": @YES},
            @{@"cap": @"PIN (max 6)", @"text": @"123456", @"max": @6},
        ];
        for (NSDictionary *sp in specs) {
            FRKTextField *f = [[FRKTextField alloc] initWithFrame:CGRectMake(x, y, w, [FRKTextField frkDefaultHeight])];
            f.frkCaption = sp[@"cap"]; f.frkText = sp[@"text"]; f.frkPlaceholder = sp[@"ph"];
            f.frkSecure = [sp[@"secure"] boolValue]; f.frkMaxLength = [sp[@"max"] integerValue];
            f.frkOnChange = ^(FRKTextField *field, NSString *text) { FRKLog(@"%@ = %@", field.frkCaption, text); };
            [screen.frkRoot addSubview:f];
            [fields addObject:f];
            y += [FRKTextField frkDefaultHeight] + FRKP(16);
        }
        Cap(screen.frkRoot, @"caption · placeholder (empty field) · secure bullets · frkMaxLength · focus ring",
            CGRectMake(x, y + FRKP(8), w, FRKP(30)));
        [fields[0] setFrkFocused:YES];
    }];
    s.frkOnKey = ^BOOL(FRKScreen *screen, FRKKey key, BOOL isRepeat) {
        NSInteger old = focus;
        if (key == FRKKeyUp) focus = MAX(0, focus - 1);
        else if (key == FRKKeyDown) focus = MIN((NSInteger)fields.count - 1, focus + 1);
        else if (key == FRKKeySelect) { [fields[focus] frkEditFrom:screen title:nil]; return YES; }
        else return NO;
        [fields[old] setFrkFocused:NO];
        [fields[focus] setFrkFocused:YES];
        return YES;
    };
    return s;
}

// ---- FRKSlider -----------------------------------------------------------------

static FRKScreen *SceneSlider(void) {
    NSMutableArray *sliders = [NSMutableArray array];
    __block NSInteger focus = 0;
    FRKScreen *s = [FRKScreen screenWithBuild:^(FRKScreen *screen) {
        Header(screen, @"FRKSlider", @"Up/Down move focus; Left/Right adjust (hold to accelerate)");
        CGFloat w = FRKP(760), x = (screen.frkRoot.bounds.size.width - w) / 2, y = FRKP(170);
        FRKSlider *a = [[FRKSlider alloc] initWithFrame:CGRectMake(x, y, w, [FRKSlider frkDefaultHeight])];
        a.frkCaption = @"Brightness"; a.frkMin = 0; a.frkMax = 1; a.frkStep = 0.1; a.frkValue = 0.6;
        FRKSlider *b = [[FRKSlider alloc] initWithFrame:CGRectMake(x, y + FRKP(76), w, [FRKSlider frkDefaultHeight])];
        b.frkCaption = @"Volume"; b.frkMin = 0; b.frkMax = 100; b.frkStep = 5; b.frkValue = 35;
        b.frkFormat = ^NSString *(double v) { return [NSString stringWithFormat:@"%.0f%%", v]; };
        FRKSlider *c = [[FRKSlider alloc] initWithFrame:CGRectMake(x, y + FRKP(152), w, [FRKSlider frkDefaultHeight])];
        c.frkCaption = @"Seek step"; c.frkMin = 5; c.frkMax = 60; c.frkStep = 5; c.frkValue = 10;
        c.frkFormat = ^NSString *(double v) { return [NSString stringWithFormat:@"%.0f s", v]; };
        c.frkOnChange = ^(FRKSlider *sl, double v) { FRKLog(@"seek step %.0f", v); };
        FRKSlider *d = [[FRKSlider alloc] initWithFrame:CGRectMake(x, y + FRKP(228), w, [FRKSlider frkDefaultHeight])];
        d.frkCaption = @"No value text"; d.frkShowsValue = NO; d.frkValue = 0.3;
        for (FRKSlider *sl in @[a, b, c, d]) { [screen.frkRoot addSubview:sl]; [sliders addObject:sl]; }
        a.frkFocused = YES;
        Cap(screen.frkRoot, @"frkMin / frkMax / frkStep · frkFormat · frkOnChange · frkShowsValue · focus",
            CGRectMake(x, y + FRKP(308), w, FRKP(30)));
    }];
    s.frkOnKey = ^BOOL(FRKScreen *screen, FRKKey key, BOOL isRepeat) {
        NSInteger old = focus;
        if (key == FRKKeyUp) focus = MAX(0, focus - 1);
        else if (key == FRKKeyDown) focus = MIN((NSInteger)sliders.count - 1, focus + 1);
        else return [sliders[focus] frkKey:key repeat:isRepeat];
        [sliders[old] setFrkFocused:NO];
        [sliders[focus] setFrkFocused:YES];
        return YES;
    };
    return s;
}

// ---- FRKDialog -----------------------------------------------------------------

static FRKScreen *SceneDialogAlert(void) {
    return [FRKDialog alertWithTitle:@"Sync complete" message:@"42 items were added to your library. It may take a moment for artwork to appear."];
}

static FRKScreen *SceneDialogConfirm(void) {
    return [FRKDialog confirmWithTitle:@"Sign out?" message:@"You will need to enter your password to sign in again."
                          confirmTitle:@"Sign Out" destructive:NO handler:^(BOOL confirmed) {
        FRKToastNext(confirmed ? @"Signed out" : @"Cancelled");
    }];
}

static FRKScreen *SceneDialogDestructive(void) {
    return [FRKDialog confirmWithTitle:@"Delete profile?" message:@"This removes the profile and its saved position on this Apple TV."
                          confirmTitle:@"Delete" destructive:YES handler:^(BOOL confirmed) {
        FRKToastNext(confirmed ? @"Profile deleted" : @"Cancelled");
    }];
}

static FRKScreen *FormDialog(BOOL withError) {
    FRKFormField *bitrate = [FRKFormField sliderField:@"bitrate" caption:@"Bitrate" min:1 max:40 step:1 value:20];
    bitrate.format = ^NSString *(double v) { return [NSString stringWithFormat:@"%.0f Mbps", v]; };
    NSArray *fields = @[
        [FRKFormField textField:@"server" caption:@"Server" placeholder:@"http://host:8096" text:@"http://192.168.1.10:8096"],
        [FRKFormField secureField:@"password" caption:@"Password" placeholder:@"Required" text:withError ? @"" : @"hunter2"],
        bitrate,
        [FRKFormField toggleField:@"direct" caption:@"Direct play" on:YES],
        [FRKFormField choiceField:@"quality" caption:@"Quality" options:@[@"Auto", @"1080p", @"720p"] selected:@"1080p"],
    ];
    __block __weak FRKDialog *weakDialog = nil;
    FRKDialogButton *cancel = [FRKDialogButton buttonWithTitle:@"Cancel" style:FRKButtonCancel action:nil];
    FRKDialogButton *save = [FRKDialogButton buttonWithTitle:@"Save" style:FRKButtonDefault action:^BOOL(NSDictionary *v) {
        if (![v[@"password"] length]) { [weakDialog frkSetError:@"Password is required"]; return NO; }   // NO keeps it open
        FRKToastNext([NSString stringWithFormat:@"Saved %@", v[@"server"]]);
        return YES;
    }];
    FRKDialog *d = [FRKDialog dialogWithTitle:@"Add server" message:@"Enter the address and sign in." fields:fields buttons:@[cancel, save]];
    weakDialog = d;
    d.frkOnChange = ^(FRKDialog *dialog, FRKFormField *field, id value) { FRKLog(@"%@ -> %@", field.key, value); };
    if (withError) d.frkOnAppear = ^(FRKScreen *screen, BOOL first) { [(FRKDialog *)screen frkSetError:@"Password is required"]; };
    return d;
}

static FRKScreen *SceneDialogForm(void) { return FormDialog(NO); }
static FRKScreen *SceneDialogFormError(void) { return FormDialog(YES); }

// ---- FRKPlayer -----------------------------------------------------------------

static FRKPlayer *DemoPlayer(void) {
    FRKPlayer *p = [[FRKPlayer alloc] initWithURL:DemoVideoURL() title:@"Bip Bop" subtitle:@"FRKPlayer demo stream"];
    p.frkOnEnd = ^(FRKPlayer *player) { [player frkPop]; };
    return p;
}

static FRKScreen *ScenePlayerControls(void) {
    FRKPlayer *p = DemoPlayer();
    p.frkControlsTimeout = 60;                   // keep the controls up while we take the screenshot
    p.frkOnOptions = ^(FRKPlayer *player) { [player frkToast:@"Down / Select-hold: your options menu"]; };
    p.frkOnProgress = ^(FRKPlayer *player, double position, double duration, BOOL paused) { /* save the position here */ };
    return p;
}

static FRKScreen *ScenePlayerPaused(void) {
    FRKPlayer *p = DemoPlayer();
    p.frkAutoPlay = NO;                          // ready, but waiting for Select; controls stay up
    p.frkStartSeconds = 20;                      // resume point
    return p;
}

static FRKScreen *ScenePlayerNoControls(void) {
    FRKPlayer *p = DemoPlayer();
    p.frkShowsControls = NO;                     // video only; the remote still works
    return p;
}

// ---- registry ------------------------------------------------------------------

static NSDictionary *S(NSString *sid, NSString *group, NSString *title, FRKScreen *(*fn)(void)) {
    return @{@"id": sid, @"group": group, @"title": title, @"build": [^FRKScreen *{ return fn(); } copy]};
}

NSArray *GalleryScenes(void) {
    static NSArray *all;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        all = @[
            S(@"screen-busy", @"FRKScreen", @"Busy spinner", SceneBusy),
            S(@"screen-notice", @"FRKScreen", @"Notice and toast", SceneNotice),
            S(@"screen-keys", @"FRKScreen", @"Key callbacks", SceneKeys),
            S(@"images", @"FRKImages", @"Loading modes", SceneImages),
            S(@"rows", @"FRKRows", @"Highlighted rows", SceneRows),
            S(@"menu", @"FRKMenu", @"Settings menu", SceneMenu),
            S(@"keyboard", @"FRKKeyboard", @"Plain", SceneKeyboard),
            S(@"keyboard-secure", @"FRKKeyboard", @"Secure", SceneKeyboardSecure),
            S(@"pin-verify", @"FRKPinPad", @"Verify, 4 digits", ScenePinVerify),
            S(@"pin-six", @"FRKPinPad", @"Verify, 6 digits", ScenePinSix),
            S(@"pin-new", @"FRKPinPad", @"New PIN", ScenePinNew),
            S(@"tiles", @"FRKTile", @"Styles and features", SceneTiles),
            S(@"grid", @"FRKGrid", @"Paged grid", SceneGrid),
            S(@"shelves", @"FRKShelves", @"Stacked shelves", SceneShelves),
            S(@"textfield", @"FRKTextField", @"Fields", SceneTextField),
            S(@"slider", @"FRKSlider", @"Sliders", SceneSlider),
            S(@"dialog-alert", @"FRKDialog", @"Alert", SceneDialogAlert),
            S(@"dialog-confirm", @"FRKDialog", @"Confirm", SceneDialogConfirm),
            S(@"dialog-destructive", @"FRKDialog", @"Destructive confirm", SceneDialogDestructive),
            S(@"dialog-form", @"FRKDialog", @"Form", SceneDialogForm),
            S(@"dialog-form-error", @"FRKDialog", @"Form with a validation error", SceneDialogFormError),
            S(@"player-controls", @"FRKPlayer", @"With controls", ScenePlayerControls),
            S(@"player-paused", @"FRKPlayer", @"Resume point, paused", ScenePlayerPaused),
            S(@"player-nocontrols", @"FRKPlayer", @"Controls hidden", ScenePlayerNoControls),
        ];
    });
    return all;
}

NSDictionary *GalleryScene(NSString *sceneId) {
    for (NSDictionary *s in GalleryScenes()) if ([s[@"id"] isEqualToString:sceneId]) return s;
    return nil;
}

NSArray *GalleryGroups(void) {
    NSMutableArray *groups = [NSMutableArray array];
    for (NSDictionary *s in GalleryScenes()) if (![groups containsObject:s[@"group"]]) [groups addObject:s[@"group"]];
    return groups;
}
