// FRKMenu: option list for settings and pickers. See docs/components/Menu.md.
// The items block runs on every appear and after each selection, so rows can show live values.

#import "UI/FRKScreen.h"
#import "UI/FRKRows.h"

@interface FRKMenuItem : NSObject
@property (nonatomic, copy) NSString *title, *value;
@property (nonatomic, copy) void (^action)(void);
+ (FRKMenuItem *)title:(NSString *)title value:(NSString *)value action:(void (^)(void))action;
@end

@interface FRKMenu : FRKScreen
- (instancetype)initWithTitle:(NSString *)title;
+ (instancetype)menuWithTitle:(NSString *)title items:(NSArray *(^)(void))items;
@property (nonatomic, copy) NSString *frkFooter;
@property (nonatomic) NSInteger frkFocus;                       // initial row; set before pushing
@property (nonatomic, copy) NSArray *(^frkItemsBlock)(void);    // array of FRKMenuItem
- (void)frkReload;
@end
