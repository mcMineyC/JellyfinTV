# 02 Architecture

## Start-up

AppleTV.app loads the appliance bundle. A constructor in the bundle calls
`FRKRuntimeStart(config, extra)`, which:

1. Runs the **boot-loop guard**. If the app crashed `maxBootFailures` (default 3) times within 30 s of
   loading, it stays inert (returns `NO`) instead of taking the Apple TV UI down on every start.
   The marker file is `FRKConfig.bootGuardPath`.
2. **Reparents** `FRKScreen`, `FRKAppliance` and `FRKApplianceInfo` onto the real BackRow classes
   (`BRController`, `BRBaseAppliance`, ...). The bundle is linked with `-undefined dynamic_lookup`
   and has no BackRow headers or stubs, so the superclass is patched at load time, while the
   classes are still unrealized (`FRKReparent`).
3. Installs the uncaught-exception logger and starts the debug channel if its flag file exists.
4. Runs `extra` (optional) before marking the toolkit ready. Use `FRK_REPARENT(MyClass, BRSuperclass)`
   there for your own direct BackRow subclasses.

`FRKRuntimeReady()` tells you whether it all worked.

## FRKConfig

Everything derives from `appName` unless set explicitly:

| Property | Default |
|---|---|
| `logPath` | `/var/mobile/Library/Logs/<appName>.log` |
| `bootGuardPath` | `/var/mobile/Library/Caches/<appName>.boot` |
| `debugPrefix` | lowercased `appName` (files `Caches/<prefix>debug`, `<prefix>cmd`, ...) |
| `imageCacheName` | `<appName>Images` |
| `maxBootFailures` | 3 |

JellyfinTV sets `debugPrefix = @"jf"` so `tools/drive.sh` and `tools/redeploy.sh` keep working.

## Appliance entry

`FRKAppliance` is the `NSPrincipalClass`. Subclass it and override `+frkConfig`. The root screen is
given as `rootScreenClass` or `makeRootScreen`, and is pushed full screen when the menu entry is
selected (unless one is already showing).

## Why block callbacks

A screen is a BackRow controller (a UIView) with a lot of private state. Subclassing works, but
blocks (`frkOnKey`, `frkOnAppear`, `done`, loaders) let a screen be configured without a subclass,
and keep naming clashes with BackRow out of the picture: all members use the `frk` prefix.

## Layout design

All layout is authored for a 1280x720 canvas and scaled with `FRKP()`. See
[07-theming-and-images.md](07-theming-and-images.md).
