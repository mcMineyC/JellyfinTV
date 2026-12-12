// Persistence: FRKSettings (plist-backed key/value with defaults) and FRKJSONStore (one JSON file).

#import "FRKit.h"

@implementation FRKSettings {
    NSMutableDictionary *_values;
    NSMutableDictionary *_defaults;
    BOOL _savePending;
}

- (instancetype)initWithPath:(NSString *)path {
    if ((self = [super init])) {
        _path = [path copy];
        _values = [([NSDictionary dictionaryWithContentsOfFile:path] ?: @{}) mutableCopy];
        _defaults = [NSMutableDictionary dictionary];
        _autosave = YES;
    }
    return self;
}

- (void)registerDefaults:(NSDictionary *)defaults { [_defaults addEntriesFromDictionary:defaults]; }

- (id)objectForKey:(NSString *)key { return _values[key] ?: _defaults[key]; }
- (NSString *)stringForKey:(NSString *)key {
    id v = [self objectForKey:key];
    return [v isKindOfClass:[NSString class]] ? v : ([v respondsToSelector:@selector(stringValue)] ? [v stringValue] : nil);
}
- (NSInteger)integerForKey:(NSString *)key { id v = [self objectForKey:key]; return [v respondsToSelector:@selector(integerValue)] ? [v integerValue] : 0; }
- (BOOL)boolForKey:(NSString *)key { id v = [self objectForKey:key]; return [v respondsToSelector:@selector(boolValue)] ? [v boolValue] : NO; }
- (double)doubleForKey:(NSString *)key { id v = [self objectForKey:key]; return [v respondsToSelector:@selector(doubleValue)] ? [v doubleValue] : 0; }

- (void)setObject:(id)object forKey:(NSString *)key {
    if (object) _values[key] = object; else [_values removeObjectForKey:key];
    if (_onChange) _onChange(key, [self objectForKey:key]);
    if (_autosave) [self frkScheduleSave];
}
- (void)setInteger:(NSInteger)value forKey:(NSString *)key { [self setObject:@(value) forKey:key]; }
- (void)setBool:(BOOL)value forKey:(NSString *)key { [self setObject:@(value) forKey:key]; }
- (void)setDouble:(double)value forKey:(NSString *)key { [self setObject:@(value) forKey:key]; }
- (void)removeObjectForKey:(NSString *)key { [self setObject:nil forKey:key]; }

- (void)frkScheduleSave {
    if (_savePending) return;
    _savePending = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (self->_savePending) [self save];
    });
}

- (BOOL)save {
    _savePending = NO;
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    [_values enumerateKeysAndObjectsUsingBlock:^(id k, id v, BOOL *stop) {
        if (!self->_knownKeysOnly || self->_defaults[k]) out[k] = v;
    }];
    // Keep only what was kept: a dropped legacy key must not come back from memory.
    if (_knownKeysOnly) _values = [out mutableCopy];
    BOOL ok = [out writeToFile:_path atomically:YES];
    if (!ok) FRKLog(@"could not write %@", _path);
    return ok;
}

@end

@implementation FRKJSONStore

- (instancetype)initWithPath:(NSString *)path {
    if ((self = [super init])) _path = [path copy];
    return self;
}

- (BOOL)exists { return [[NSFileManager defaultManager] fileExistsAtPath:_path]; }

- (id)load {
    NSData *d = [NSData dataWithContentsOfFile:_path];
    return d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
}

- (BOOL)save:(id)object {
    NSData *d = object ? [NSJSONSerialization dataWithJSONObject:object options:0 error:nil] : nil;
    BOOL ok = d && [d writeToFile:_path atomically:YES];
    if (!ok) FRKLog(@"could not write %@", _path);
    return ok;
}

@end
