# 06 Storage

Header: `Storage/FRKStorage.h`.

## FRKSettings

A key/value dictionary backed by a plist.

```objc
FRKSettings *s = [[FRKSettings alloc] initWithPath:@"/var/mobile/Library/Preferences/MyApp.plist"];
[s registerDefaults:@{@"autoplay": @YES, @"name": @"Apple TV"}];
s.knownKeysOnly = YES;
s.onChange = ^(NSString *key, id value) { ... };
BOOL on = [s boolForKey:@"autoplay"];
[s setBool:NO forKey:@"autoplay"];
```

- Defaults apply while a key has no stored value.
- `knownKeysOnly` YES: only keys with a registered default are written back, so keys left by older
  versions are dropped on the next save (JellyfinTV relies on this).
- `autosave` YES (default): changes are written shortly after, coalesced. NO: only on `-save`.
- `-save` is synchronous and atomic.
- Setting an object to nil removes it. Plists cannot hold null: use `FRKJSONStore` for that.

## FRKJSONStore

One JSON document in one file. `-load` returns nil when the file is missing or not valid JSON;
`-save:` writes atomically and returns NO (and logs) on failure.
