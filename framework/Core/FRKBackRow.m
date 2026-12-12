// Placeholder superclasses. They exist only so the bundle links and so the ObjC runtime accepts
// our subclasses when the image is mapped. They are never instantiated: FRKRuntimeStart
// re-parents our classes onto the real BackRow classes before first use.

#import "FRKit.h"

@implementation BRControl
- (BOOL)brEventAction:(BREvent *)e { return NO; }
- (void)layoutSubcontrols {}
- (void)controlWasActivated {}
- (void)controlWasDeactivated {}
- (void)setAcceptsFocus:(BOOL)a {}
@end

@implementation BRController
- (id)init { return [super init]; }
- (void)wasPushed {}
- (void)wasPopped {}
- (void)wasBuried {}
- (void)wasExhumed {}
- (BRControllerStack *)stack { return nil; }
- (BOOL)recreateOnReselect { return NO; }
@end

@implementation BRApplianceInfo
- (NSString *)key { return nil; }
- (NSString *)name { return nil; }
- (NSDictionary *)info { return nil; }
@end

@implementation BRBaseAppliance
- (id)init { return [super init]; }
- (id)initWithApplianceInfo:(id)info { return [super init]; }
- (id)applianceInfo { return nil; }
@end
