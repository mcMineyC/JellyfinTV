# 09 Migration: JF* to FRK*

During the refactor the generic UI toolkit moved from `src/` to `framework/` (since split out into the FRKit submodule, `FRKit/`) and its names changed:
`JF*` types, functions and colours became `FRK*`, and `jf*` members became `frk*`. The screens that
were not touched (Home, Detail, Player, Music, ...) compile unchanged because `src/JFCompat.h` maps
the old names onto the new ones with `#define` and `typedef`.

## Removing the shim

1. Commit a checkpoint.
2. `bash tools/migrate-names.sh` for a dry run. It reads the mappings straight from `JFCompat.h` and
   lists every line that would change, plus matches inside string literals to review.
3. `bash tools/migrate-names.sh --apply` rewrites `src/*.m` and `src/JF.h`.
4. Delete `src/JFCompat.h`, remove its `#import` from `src/JF.h`, and remove it from the dependency
   line in the Makefile (`build/obj/%.o: src/%.m src/JF.h src/JFCompat.h ...`).
5. Build, and review the diff.

`migrate-names.sh` has not been run yet (written without a shell). The shim stays correct either way;
removing it is cosmetic.

## Mapping summary

| Old | New |
|---|---|
| `JFScreen`, `JFMenu`, `JFMenuItem`, `JFRows`, `JFKeyboard`, `JFPinPad`, `JFImages` | `FRK` + same name |
| `JFKey*`, `JFTile*`, `JFPin*` | `FRKKey*`, `FRKTile*`, `FRKPin*` |
| `JFLog`, `JFP`, `JFFont`, `JFBoldFont`, `JFLightFont`, `JFRGB`, `JFLabel` | `FRK` + same name |
| `JFColorBG/Card/Accent/Text/Dim` | `FRKColorBG/...` (read from `FRKTheme`) |
| `jfBuild`, `jfAppear`, `jfKey`, `jfPush`, `jfPop`, ... | `frkBuild`, `frkAppear`, `frkKey`, `frkPush`, `frkPop`, ... |

The authoritative list is `src/JFCompat.h`.

## What stayed in the app

JellyfinTV keeps what is Jellyfin-specific, everything left in `src/`: `JFTile` (the toolkit's
`FRKTile` fed from a BaseItemDto), the API/account/profile code, the Home, Detail, Player, Music and
Login screens, and the thin `JFAppliance` / `JFRuntime` entry points. `JFGrid`, `JFList` and
`JFRemote` are ported onto the toolkit (stage 7).
