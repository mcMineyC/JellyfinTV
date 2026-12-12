# 08 Debugging

## Log

`FRKLog(fmt, ...)` writes to NSLog and, once `FRKRuntimeStart` has run, to `FRKConfig.logPath`
(`/var/mobile/Library/Logs/<appName>.log`). JellyfinTV: `make log IP=<apple tv>`.

## Debug channel

Drive and screenshot the app over SSH. It is **inactive unless the flag file exists**:

```
<Caches>/<prefix>debug        flag file (prefix = FRKConfig.debugPrefix)
<Caches>/<prefix>cmd          commands, one per line, run in order; deleted when picked up
<Caches>/<prefix>cmd.done     written when a batch has finished
<Caches>/<prefix>snap.jpg     output of `snap` (JellyfinTV: jfsnap.jpg)
```

`<Caches>` is `/var/mobile/Library/Caches`. `tools/drive.sh` wraps this from the Mac.

Built-in commands:

| Command | Effect |
|---|---|
| `snap` | write a screenshot |
| `key <n>` | press and release remote action `n` (the `BRRemoteAction` number, e.g. 3 Up, 4 Down, 5 Select, 1 Menu, 10 Play/Pause) |
| `hold <n> <seconds>` | hold remote action `n` |
| `wait <seconds>` | pause the command queue |
| `stack` | log the controller stack |

Register your own, run on the main thread, `args` are the words after the command:

```objc
[FRKDebug registerCommand:@"open" handler:^(NSArray *args) {
    [FRKApplicationStack() pushController:[[MyHome alloc] init]];
}];
```

JellyfinTV registers `open` (profile switcher) and `vframe`. Its `tools/drive.sh` and
`tools/redeploy.sh` rely on the `jf` prefix, which is why `debugPrefix` is set to `@"jf"`.
