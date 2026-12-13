# Refactor progress: FRKit (reusable Apple TV 3 appliance toolkit)

Goal: pull everything in `src/` that is not Jellyfin-specific into a reusable, callback-driven toolkit in `framework/`, with supporting libraries (WebSocket, HTTP, settings persistence, discovery) and docs in `framework/docs/`. JellyfinTV then consumes the toolkit.

Name: **FRKit**, class/function prefix `FRK`. Members of `FRKScreen` subclasses use a `frk` prefix (BackRow classes are UIViews with many private members; the prefix avoids clashes).

## Ground rules

- No behaviour changes. This is a move + generalise, not a rewrite of app logic.
- Big app files (`JFPlayer.m`, `JFMusic.m`, `JFHome.m`, `JFDetail.m`) are not edited. A compatibility header (`src/JFCompat.h`) maps old `JF*` names onto `FRK*`, so they compile unchanged. Removing the shim is a later, mechanical stage.
- Verification available in this session: syntax/type check of every file with clang 18 against the iOS 9.3 SDK (`-target armv7-apple-ios8.0`, same flags as the Makefile). The baseline (original sources) compiled with zero warnings under this harness. **Not possible here:** linking, ldid, running on the Apple TV. Stage 10 is therefore a manual checklist for the owner.
- The working tree already had uncommitted work (tile/image performance in `JFUI.m`, `JFGrid.m`, `JF.h`). The refactor was written from the current working-tree contents. Commit a checkpoint before pulling this in.

## Stages

- [x] 0. Survey code + HANDOFF.md; design; build a compile-check harness (clang + SDK)
- [x] 1. Scaffold `framework/` layout, `framework.mk`, umbrella header
- [x] 2. Core: BackRow header, runtime (logging, boot guard, reparenting, config), theme/metrics
- [x] 3. Screen base class with callback hooks; image loader
- [x] 4. Widgets: rows/menu, keyboard, PIN pad, tile, paged grid
- [x] 5. Libraries: WebSocket (+ reconnecting client), HTTP/JSON client, UDP discovery
- [x] 6. Libraries: settings + JSON persistence; debug channel; appliance base class
- [x] 7. Port JellyfinTV onto the toolkit (JF.h, JFCompat.h, JFUI, JFRuntime, JFAppliance, JFRemote, JFGrid, JFList, JFPinPad split, JFAPI, JFAccounts, Makefile)
- [x] 8. Compile-check everything (framework + app + example); fix findings: `bash tools/check-compile.sh` passed, 0 errors, 0 warnings (run by the owner)
- [x] 9. Documentation in `framework/docs/` and a minimal example appliance (written, not yet built)
- [x] 10. Hand-off: on-device test checklist, known gaps (below)

Legend: [x] files exist and were reviewed by hand on 2026-12-12. Stage 8 (syntax/type compile check) has since passed clean.
Linking, signing and running on a device are still unverified: see the hand-off checklist below.
Stage 7 review covered Makefile, JF.h, JFCompat.h, JFAppliance, JFRuntime, JFUI, JFAPI, JFAccounts, JFRemote, JFGrid, JFList,
JFPinSettings. Not touched by the refactor and not re-read: JFHome, JFDetail, JFPlayer, JFMusic, JFLogin, JFProfiles (they
build through JFCompat.h).

## Design decisions

| Topic | Decision |
|---|---|
| Distribution | Source-level library. Appliances are single `-bundle` binaries, so `framework/framework.mk` adds the toolkit sources to the app's build. |
| Callbacks | Every screen/widget can be configured with blocks (`frkOnKey`, `frkOnAppear`, `done`, `loader`, ...). Subclassing still works through the same hooks. |
| Appliance entry | `FRKAppliance` base class + `+frkConfig`; app declares a ~10 line subclass. Info.plist `NSPrincipalClass` points at it. |
| Runtime | `FRKRuntimeStart(config, extra)` from an app constructor: boot-loop guard, reparent toolkit classes onto BackRow, logging, debug channel. |
| Theme | `FRKTheme` singleton (colours, font names, design height) instead of hard-coded macros. |
| Persistence | `FRKSettings` (plist, defaults, `knownKeysOnly` so legacy keys are dropped on save as before) and `FRKJSONStore` (atomic JSON file). |
| HTTP error domain | Configurable (`FRKHTTPClient.errorDomain`); JFAPI keeps `JFHTTP`, so existing 401 checks still work. |
| Debug channel | `FRKDebug registerCommand:handler:`; app registers `open` and `vframe`. File names keep the `jf` prefix via `debugPrefix`, so `tools/drive.sh` and `tools/redeploy.sh` are unchanged. |

## Log

- Stage 0: read all of `src/` that matters for the split, HANDOFF.md, README, Makefile, Info.plist, install scripts. Baseline compile of the original sources with clang 18 + theos iOS 9.3 SDK: clean.
- Follow-up (no shell available, so nothing was compiled):
  - Checklist had not been updated although stages 1-6 and most of 7 existed on disk. Ticked after reading headers and FRKHTTP.m (which contains FRKDiscovery), FRKKeyboard.m, FRKMenu.m, FRKScreen.m, framework.mk, Makefile, JFCompat.h.
  - Fix: FRKMenu and FRKKeyboard `frkBuild` did not call super and FRKMenu `frkAppear:` did not either, so `frkOnBuild` / `frkOnAppear` blocks set on them were silently ignored. Added super calls (no effect on the app: it sets no blocks on them).
  - Checked FRKGrid and FRKPinPad for the same missing super calls: `frkBuild` lacked it (fixed in the next entry); their other overrides are fine.
  - Wrote docs 01-09 + README, `framework/example/` (Makefile, Info.plist, src/Example.m), `tools/migrate-names.sh`. JFCompat.h referenced the docs and the script, which did not exist.
  - `error.log` in the repo root is a playback failure, not a refactor problem: HLS remux of a transcode failed with AVFoundation -11800 / OSStatus -12643 ("Air Mater"). Unrelated to the toolkit; investigate separately (tools/probe_playback.py).
- Second follow-up (still no shell, nothing compiled):
  - Read every toolkit source and the remaining ported app files. Added the missing `[super frkBuild]` to FRKGrid and FRKPinPad too (same bug as Menu/Keyboard).
  - JFRemote `jfPlay:`: added a guard for an empty result list. `ordered[MIN(MAX(0,startIndex), count-1)]` indexed -1 and would crash when none of the requested Ids came back. Not a refactor change, found while reading.
  - Wrote `tools/check-compile.sh` (syntax/type check of framework + app + example with the Makefile's flags).
  - docs/08-debugging.md corrected to the real command syntax (`key <n>` takes the BRRemoteAction number) and `cmd.done`.

## Hand-off (stage 10)

### 1. Before anything else

1. Commit a checkpoint of the working tree (it also holds the uncommitted tile/image performance work in `JFUI.m`, `JFGrid.m`, `JF.h`).
2. `bash tools/setup-sdk.sh` if `vendor/sdk` is missing, then `bash tools/check-compile.sh`. Fix or report what it prints (stage 8). Expected-risk spots: ARC bridging in `FRKDebug.m` (`_UICreateScreenUIImage`), `FRKStub_` class attributes in `FRKBackRow.h`, selector/property clashes from the `jf*`->`frk*` macros in `JFCompat.h`.
3. `make` in the repo root, then `cd framework/example && make`.

### 2. On-device checklist (jailbroken Apple TV 3, iOS 8.4.x)

Install with `make install IP=...` and watch `make log IP=...` throughout.

- [ ] Boots: Apple TV UI comes back, log shows `loaded: ok=1 FRKAppliance<BRBaseAppliance FRKScreen<BRController`.
- [ ] "Jellyfin" appears in the main menu; selecting it opens the profile switcher full screen; Menu returns to the main menu.
- [ ] Boot guard: kill the UI three times within 30 s of load (or write `3` to `Caches/JellyfinTV.boot`): the app stays inert and the Apple TV UI is unaffected; deleting the file re-enables it.
- [ ] Existing install: the profile that was migrated from the old single-account plist still signs in (same DeviceId), and `org.jellyfin.atv3.plist` lost only its legacy session keys.
- [ ] Add a profile: server discovery (UDP, port 7359) lists the server; typed address probe works; keyboard (remote, and Remote app / Bluetooth typing, Return and Play/Pause finish); sign-in creates the profile.
- [ ] PIN: set (two entries, mismatch shakes and resets), verify on profile select (wrong PIN shakes), change and remove ask for the current PIN first; digits typed on a keyboard work.
- [ ] Home, poster grid: scrolling is smooth, pages load as you go, focus scale animation, badge/progress bar, sort menu (Play/Pause) and "Unwatched only" reload the grid and return to it.
- [ ] Series -> seasons -> episodes list (`JFList`): focus starts on the first unplayed row; artwork and description follow the focus.
- [ ] Detail and playback: direct play, HLS transcode, and the `error.log` case (AVFoundation -11800 / -12643 on an HLS remux) are separate from this refactor; compare against the pre-refactor build.
- [ ] Music: queue, now playing, keeps playing while browsing, stops when a video starts.
- [ ] Remote control: dashboard shows the session with media controls (capabilities POST), pause/seek/stop work, `DisplayMessage` shows a toast, the socket reconnects after the server restarts (backoff 2 s to 60 s), and leaving the app with the Home button disconnects it.
- [ ] Settings persist across restarts (bitrate, surround, direct play, lock exit); "lock exit" makes Menu stay in the app.
- [ ] Debug channel: `touch` the flag file, then `tools/drive.sh` snap/key/hold/open/vframe work (prefix `jf`).
- [ ] Memory and long run: leave it 30+ minutes browsing large libraries; no jetsam kill.
- [ ] Example appliance: builds, installs next to JellyfinTV, shows an "Example" icon in the main menu, and opens a screen titled "Example" saying "Hello world!"; Menu goes back.

### 3. Known gaps and risks

- Compile check (syntax/type) passed with 0 errors and 0 warnings. Nothing has been linked or run on a device since the refactor.
- `src/JFCompat.h` is still in place. `tools/migrate-names.sh` removes it but has never been run (dry run first, commit before `--apply`).
- `framework/example/Makefile`'s `install` target uses plain scp; the repo's own `tools/install.sh` is the proven path.
- `FRKWebSocket -close` queues a close frame and tears the streams down immediately, so the frame may not be flushed (the server sees a dropped connection). Probably carried over from the original; not compared.
- Screens in `src/` that override `frkBuild`/`frkAppear:` without `super` (e.g. `JFList`) ignore the `frkOnBuild`/`frkOnAppear` blocks. Harmless for the app (it sets none); matters only if blocks are added later.
- `FRKImages` has no memory-warning handling beyond `NSCache`'s own eviction.
- No localisation; strings are English literals.
- `error.log` in the repo root is a log file; it should probably be in `.gitignore`.
