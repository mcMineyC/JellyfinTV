// FRKPinPad: PIN entry. See docs/components/PinPad.md.
//
// Four dots over a phone-style 3x4 keypad. Verify: `validate` decides whether an entry is right
// (nil accepts anything); `done` gets the PIN once it is accepted. New: asks twice; `done` gets
// the PIN once both entries match. `done` decides where the stack goes next (default: pop).

#import "UI/FRKScreen.h"

typedef NS_ENUM(NSInteger, FRKPinMode) { FRKPinVerify, FRKPinNew };

@interface FRKPinPad : FRKScreen
- (instancetype)initWithTitle:(NSString *)title mode:(FRKPinMode)mode
                     validate:(BOOL (^)(NSString *pin))validate
                         done:(void (^)(NSString *pin))done;
@property (nonatomic) NSInteger frkLength;      // digits, default 4; set before pushing
@end
