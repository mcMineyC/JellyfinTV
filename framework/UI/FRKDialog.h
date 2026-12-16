// FRKDialog: a generic dialog form. See docs/components/Dialog.md.
//
// A centered card with a title, an optional message, any mix of fields (text, secure text,
// slider, toggle, choice) and a row of buttons. Covers alerts, confirmations and settings forms.
// Up/Down move between fields and the button row; Left/Right adjust a slider, choice or toggle, or
// move between buttons. Select edits a text field (through FRKKeyboard), flips a toggle, cycles a
// choice, or presses a button. Menu cancels.

#import "UI/FRKScreen.h"

typedef NS_ENUM(NSInteger, FRKFieldType) { FRKFieldText, FRKFieldSecure, FRKFieldSlider, FRKFieldToggle, FRKFieldChoice };

@interface FRKFormField : NSObject
@property (nonatomic, copy) NSString *key;                 // the key of this field's entry in the values dictionary
@property (nonatomic, copy) NSString *caption;
@property (nonatomic, readonly) FRKFieldType type;
@property (nonatomic, copy) NSString *placeholder;         // text and secure fields
@property (nonatomic) NSInteger maxLength;                 // text and secure fields; 0 = unlimited
@property (nonatomic) double min, max, step;               // slider
@property (nonatomic, copy) NSString *(^format)(double value);   // slider value text
@property (nonatomic, copy) NSArray *options;              // choice: array of strings
@property (nonatomic, strong) id value;                    // NSString (text, secure, choice) or NSNumber (slider, toggle)

+ (instancetype)textField:(NSString *)key caption:(NSString *)caption placeholder:(NSString *)placeholder text:(NSString *)text;
+ (instancetype)secureField:(NSString *)key caption:(NSString *)caption placeholder:(NSString *)placeholder text:(NSString *)text;
+ (instancetype)sliderField:(NSString *)key caption:(NSString *)caption min:(double)min max:(double)max step:(double)step value:(double)value;
+ (instancetype)toggleField:(NSString *)key caption:(NSString *)caption on:(BOOL)on;
+ (instancetype)choiceField:(NSString *)key caption:(NSString *)caption options:(NSArray *)options selected:(NSString *)selected;
@end

typedef NS_ENUM(NSInteger, FRKButtonStyle) { FRKButtonDefault, FRKButtonCancel, FRKButtonDestructive };

@interface FRKDialogButton : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic) FRKButtonStyle style;
// Gets the current field values. Return YES (or leave the block nil) to dismiss the dialog; return NO
// to keep it open, e.g. after -frkSetError: on a validation failure.
@property (nonatomic, copy) BOOL (^action)(NSDictionary *values);
+ (instancetype)buttonWithTitle:(NSString *)title style:(FRKButtonStyle)style action:(BOOL (^)(NSDictionary *values))action;
@end

@interface FRKDialog : FRKScreen
+ (instancetype)dialogWithTitle:(NSString *)title message:(NSString *)message
                         fields:(NSArray *)fields buttons:(NSArray *)buttons;
+ (instancetype)alertWithTitle:(NSString *)title message:(NSString *)message;           // one OK button
+ (instancetype)confirmWithTitle:(NSString *)title message:(NSString *)message
                    confirmTitle:(NSString *)confirmTitle destructive:(BOOL)destructive
                         handler:(void (^)(BOOL confirmed))handler;                     // Cancel + confirm

@property (nonatomic, copy) void (^frkOnCancel)(FRKDialog *dialog);                    // Menu, before the pop
@property (nonatomic, copy) void (^frkOnChange)(FRKDialog *dialog, FRKFormField *field, id value);   // after each edit
@property (nonatomic, readonly) NSDictionary *frkValues;                               // key -> current value
- (void)frkSetError:(NSString *)text;                      // red line above the buttons (nil clears)
- (void)frkDismiss;                                        // pops the dialog
@end
