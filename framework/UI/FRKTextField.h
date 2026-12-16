// FRKTextField: a single-line text field view. See docs/components/TextField.md.
//
// The Apple TV has no touch or cursor, so a text field is a display that is focused by its owner
// and edited through an FRKKeyboard: call -frkEditFrom: when the user presses Select on it.
// Use it on its own or in a form (FRKDialog builds on it).

#import "UI/FRKScreen.h"

@interface FRKTextField : UIView
@property (nonatomic, copy) NSString *frkText;
@property (nonatomic, copy) NSString *frkCaption;          // optional label at the left of the box
@property (nonatomic, copy) NSString *frkPlaceholder;      // shown dimmed while the text is empty
@property (nonatomic) BOOL frkSecure;                      // show bullets, and use the keyboard's secure mode
@property (nonatomic) NSInteger frkMaxLength;              // 0 = unlimited
@property (nonatomic) BOOL frkFocused;                     // draws the focus ring and brighter background
@property (nonatomic, copy) void (^frkOnChange)(FRKTextField *field, NSString *text);

// Pushes an FRKKeyboard from `screen` titled `title`; on Done the text is stored (trimmed to
// frkMaxLength), the field redraws, and frkOnChange runs.
- (void)frkEditFrom:(FRKScreen *)screen title:(NSString *)title;

+ (CGFloat)frkDefaultHeight;                               // 60 design points, scaled
@end
