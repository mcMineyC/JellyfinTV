# FRKit

Reusable toolkit for Apple TV 3 (Apple TV Software 7.x, iOS 8.4.x, armv7) appliances built on
BackRow. It was factored out of JellyfinTV: everything in the app that is not Jellyfin-specific
lives here, driven by blocks, so a new appliance is mostly a menu of screens.

Class and function prefix: `FRK`. Members of `FRKScreen` subclasses use a `frk` prefix because a
BackRow controller is a UIView with many private members.

## Contents

| Doc | Topic |
|---|---|
| [01-getting-started.md](01-getting-started.md) | Makefile, Info.plist, a minimal appliance |
| [02-architecture.md](02-architecture.md) | Runtime start-up, reparenting, boot guard, layout of `framework/` |
| [03-screens-and-callbacks.md](03-screens-and-callbacks.md) | `FRKScreen`, hooks, keys, navigation |
| [04-widgets.md](04-widgets.md) | Menu, keyboard, PIN pad, tile, grid |
| [05-networking.md](05-networking.md) | HTTP/JSON, WebSocket, reconnecting client, UDP discovery |
| [06-storage.md](06-storage.md) | `FRKSettings`, `FRKJSONStore` |
| [07-theming-and-images.md](07-theming-and-images.md) | `FRKTheme`, metrics, `FRKImages` |
| [08-debugging.md](08-debugging.md) | Logging and the SSH debug channel |
| [09-migration.md](09-migration.md) | Moving an app from `JF*` names to `FRK*`, removing the shim |

A working minimal appliance is in `framework/example/`.

## Layout

```
framework/
  FRKit.h            umbrella header: #import "FRKit.h"
  framework.mk       include from your Makefile
  Core/              BackRow header, runtime, theme, logging
  UI/                screens, menu, keyboard, PIN pad, tile, grid, images, appliance base
  Net/               HTTP, WebSocket, reconnecting client, discovery
  Storage/           settings plist, JSON store
  Debug/             SSH debug channel
  example/           minimal appliance
  docs/
```

## Status

The code passes a syntax/type compile check (clang against the iOS 9.3 SDK, same flags as the Makefile; 0 errors, 0 warnings via `bash tools/check-compile.sh`). Linking, signing and running on an Apple TV are not verified: see the on-device checklist in `REFACTOR_PROGRESS.md`.
