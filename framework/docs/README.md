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
| [04-widgets.md](04-widgets.md) | Component index and the gallery; one page per component in [components/](components/) |
| [05-networking.md](05-networking.md) | HTTP/JSON, WebSocket, reconnecting client, UDP discovery |
| [06-storage.md](06-storage.md) | `FRKSettings`, `FRKJSONStore` |
| [07-theming-and-images.md](07-theming-and-images.md) | `FRKTheme`, metrics, `FRKImages` |
| [08-debugging.md](08-debugging.md) | Logging and the SSH debug channel |
| [09-migration.md](09-migration.md) | Moving an app from `JF*` names to `FRK*`, removing the shim |

A working appliance is in `framework/example/`: the gallery, with one scene per component feature.
Screenshots for the component pages are in [images/](images/README.md).

## Layout

```
framework/
  FRKit.h            umbrella header: #import "FRKit.h"
  framework.mk       include from your Makefile
  Core/              BackRow header, runtime, theme, logging
  UI/                one header + source per component (see 04-widgets.md); FRKUI.h imports all
  Net/               HTTP, WebSocket, reconnecting client, discovery
  Storage/           settings plist, JSON store
  Debug/             SSH debug channel
  example/           the gallery appliance (one scene per component feature)
  tools/             dev scripts; capture-docs.sh takes the doc screenshots
  docs/              these pages; components/ = one page per component; images/
```

## Status

The toolkit passed a syntax/type compile check (clang against the iOS 9.3 SDK, same flags as the Makefile, `bash tools/check-compile.sh`: 0 errors, 0 warnings) before the per-component split and the newest components (`FRKShelves`, `FRKTextField`, `FRKSlider`, `FRKDialog`, `FRKPlayer`) were added; run the check again. Linking, signing and running on an Apple TV are not verified: see the on-device checklist in `REFACTOR_PROGRESS.md`.
