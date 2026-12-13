// FRKKeyboard: on-screen keyboard driven by the remote. See docs/components/Keyboard.md.
// Also accepts a Bluetooth keyboard or the iOS Remote app.

#import "UI/FRKScreen.h"

@interface FRKKeyboard : FRKScreen
- (instancetype)initWithTitle:(NSString *)title text:(NSString *)text secure:(BOOL)secure
                         done:(void (^)(NSString *text))done;
@property (nonatomic, copy) void (^frkOnChange)(NSString *text);   // after every edit
@end
