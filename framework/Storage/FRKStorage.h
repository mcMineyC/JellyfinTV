// FRKit persistence: a settings dictionary backed by a plist, and an atomic JSON file store.
// See docs/06-storage.md.

#import <Foundation/Foundation.h>

@interface FRKSettings : NSObject
- (instancetype)initWithPath:(NSString *)path;       // loads it if it exists
@property (nonatomic, readonly, copy) NSString *path;
// Defaults apply while a key has no stored value.
- (void)registerDefaults:(NSDictionary *)defaults;
// When YES, only keys that have a registered default are written back; anything else found in the
// file (older versions' keys) is dropped on the next save.
@property (nonatomic) BOOL knownKeysOnly;
// YES (default): changes are written shortly after, coalesced. NO: only on -save.
@property (nonatomic) BOOL autosave;
@property (nonatomic, copy) void (^onChange)(NSString *key, id value);   // after a set/remove

- (id)objectForKey:(NSString *)key;
- (NSString *)stringForKey:(NSString *)key;
- (NSInteger)integerForKey:(NSString *)key;
- (BOOL)boolForKey:(NSString *)key;
- (double)doubleForKey:(NSString *)key;
- (void)setObject:(id)object forKey:(NSString *)key;     // nil removes
- (void)setInteger:(NSInteger)value forKey:(NSString *)key;
- (void)setBool:(BOOL)value forKey:(NSString *)key;
- (void)setDouble:(double)value forKey:(NSString *)key;
- (void)removeObjectForKey:(NSString *)key;
- (BOOL)save;                                            // synchronous, atomic
@end

// One JSON document in one file. Use JSON (not a plist) when values can be null.
@interface FRKJSONStore : NSObject
- (instancetype)initWithPath:(NSString *)path;
@property (nonatomic, readonly, copy) NSString *path;
@property (nonatomic, readonly) BOOL exists;
- (id)load;                                              // nil if missing or not valid JSON
- (BOOL)save:(id)object;                                 // atomic; NO on failure (logged)
@end
