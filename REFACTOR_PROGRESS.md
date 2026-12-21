# Refactor progress: FRKit (reusable Apple TV 3 appliance toolkit)

Goal: pull everything in `src/` that is not Jellyfin-specific into a reusable, callback-driven toolkit in `framework/`, with supporting libraries (WebSocket, HTTP, settings persistence, discovery) and docs in `framework/docs/`. JellyfinTV then consumes the toolkit.

Name: **FRKit**, class/function prefix `FRK`. Members of `FRKScreen` subclasses use a `frk` prefix (BackRow classes are UIViews with many private members; the prefix avoids clashes).

## Ground rules

- No behaviour changes. This is a move + generalise, not a rewrite of app logic.
- Big app files (`JFPlayer.m`, `JFMusic.m`, `JFDetail.m`) are not edited. A compatibility header (`src/JFCompat.h`) maps old `JF*` names onto `FRK*`, so they compile unchanged. Removing the shim is a later, mechanical stage. `JFHome.m` was edited in stage 12 (its shelves moved into the toolkit).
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
- [x] 11. One header + source per UI component: `FRKScreen`, `FRKImages`, `FRKRows`, `FRKMenu`, `FRKKeyboard`, `FRKPinPad`, `FRKTile`, `FRKGrid`, `FRKAppliance`; `FRKUI.h` is now just the umbrella (written; **not yet compile-checked**)
- [x] 12. Extract the shelf component from `JFHome` into `FRKShelves` (+ `FRKShelfSection`); `JFHome` now uses it (written; not compile-checked, not run)
- [x] 13. New components: `FRKTextField`, `FRKSlider`, `FRKDialog` (alert / confirm / form), `FRKPlayer` (video player, `frkShowsControls` hides the controls) (written; not compile-checked, not run)
- [x] 14. Gallery example: one scene per component feature (`framework/example/src/Scenes.m`), `scene <id>` debug command (written; not compile-checked, not run)
- [x] 15. Docs: one page per component in `framework/docs/components/`, `04-widgets.md` as an index, `08-debugging.md` updated (written)
- [x] 16. Screenshots from a real Apple TV: `framework/tools/capture-docs.sh <ip>` writes `framework/docs/images/*.png` (29 images committed in "Finalise framework")
- [x] 17. Compile-check again after stages 11-14: `bash tools/check-compile.sh`: 39 files, 0 errors, 0 warnings (2026-12-21); `make` links and signs
- [x] 18. Split `framework/` into its own repository, FRKit (history kept with `git subtree split`), consumed here as the git submodule `FRKit/`. See "Stage 18" below.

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
| Debug channel | `FRKDebug registerCommand:handler:`; JellyfinTV registers `open` and `vframe`, the gallery registers `scene`, `FRKPlayer` registers `vframe` when used. File names keep the `jf` prefix via `debugPrefix`, so `tools/drive.sh` and `tools/redeploy.sh` are unchanged. |
| Components | One header + source each under `framework/UI/`; blocks for configuration, `frk`-prefixed members. Views (`FRKRows`, `FRKTile`, `FRKShelves`, `FRKTextField`, `FRKSlider`) take focus from their owner; screens (`FRKMenu`, `FRKGrid`, `FRKKeyboard`, `FRKPinPad`, `FRKDialog`, `FRKPlayer`) handle their own keys. |
| Player | `FRKPlayer` is generic (a URL in, callbacks out). `JFPlayer` still has its own implementation: it carries the Jellyfin PlaybackInfo / transcode / reporting logic and was not rebased, to keep that risk out of this change. |

## Stage 18: FRKit as a separate repository

- `framework/` is gone. The toolkit lives in its own repository (`../FRKit` locally, planned remote
  `https://github.com/mcMineyC/FRKit.git`) and is the submodule `FRKit/` here. Paths in this file that start
  with `framework/` now mean `FRKit/`.
- In FRKit: `appliance.mk` (a whole appliance build from a two-line Makefile; the example uses it), `framework.mk`
  finds its own folder, tools find FRKit relative to themselves, CI builds the example. The JellyfinTV-only tool copies
  (`migrate-names.sh`, `redeploy.sh`, `remote.py`, `probe_playback.py`, `make-icons.swift`) and the committed
  `framework/vendor` symlink were removed there; the originals stay in `tools/`. `docs/09-migration.md` moved here as
  `docs/frkit-migration.md`.
- Here: `Makefile` uses `FRK_DIR := FRKit`, `tools/check-compile.sh` checks `FRKit/`, the CI workflow fetches the
  submodule, README explains `--recursive`.
- FRKit's `tools/drive.sh` and `tools/install.sh` now take the app name / bundle path, so they differ from the
  copies in `tools/`, which stay JellyfinTV-specific.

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
- Third follow-up (no shell; the clean compile check above predates all of this):
  - Split `FRKUI.h` into per-component headers (`FRKScreen.h`, `FRKImages.h`, `FRKRows.h`, `FRKMenu.h`, `FRKKeyboard.h`, `FRKPinPad.h`, `FRKTile.h`, `FRKGrid.h`, `FRKAppliance.h`); `FRKRows` moved out of `FRKMenu.m` into `FRKRows.m`; `FRKUI.h` imports them all, so `#import "FRKit.h"` is unchanged for callers.
  - New: `FRKShelves` (from JFHome's shelf code, behaviour kept: focus survives reloads by section key, held Up stops at the top shelf, Up from the top shelf reaches the now-playing bar through `frkOnEdge`), `FRKTextField`, `FRKSlider`, `FRKDialog`, `FRKPlayer`.
  - `JFHome.m`: removed `JFShelf`, `_scroller`, `_clip`, `_shelves`, `_row`; shelves are now an `FRKShelves` built in `jfBuild`; Select handling moved from `jfKey:` into `jfSelect:` (same actions); `jfFocus:` lights the bar or the shelves.
  - `FRKImages` now accepts `file://` URLs. The old code cast every response to `NSHTTPURLResponse`, which would have crashed on a file URL; it now also checks the response class.
  - `framework.mk` and the Makefiles link `AVFoundation`, `CoreMedia`, `CoreVideo` (needed by `FRKPlayer`; the main Makefile didn't link CoreVideo before).
  - Example appliance is now the gallery (menu of components, a scene per feature, generated demo artwork in Caches, `scene <id>` debug command). `make install` now goes through `atv.sh` (plain scp can't negotiate with the box's ssh-rsa-only server). `make log` added. Icon generated by `make-icon.swift`.
  - Copied the dev scripts into `framework/tools/` (they assume the repo root is their parent's parent: see known gaps) and added `capture-docs.sh`.
  - Docs: `framework/README.md`, `docs/components/*.md` (14 pages), `docs/images/README.md`.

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
- [ ] Home (now on `FRKShelves`): shelves look and scroll as before; focus keeps its place after a background refresh; Up from the top shelf moves to the now-playing bar and Down returns; held Up stops at the top shelf; Select opens items, Search, Switch Profile, Settings and Exit as before; Play/Pause opens Settings; the shelves shrink when the bar appears.
- [ ] Example gallery: builds, installs, shows its icon; every scene opens and Menu leaves it (menu, keyboards, PIN pads, tiles, grid, shelves, text fields, sliders, the five dialogs, the three player scenes).
- [ ] `FRKPlayer` (gallery): plays the sample stream; Select pauses; Left/Right seek; Up shows the controls; `frkShowsControls = NO` shows video only and the remote still works; Menu stops.
- [ ] Screenshots: `framework/tools/capture-docs.sh <ip>` produces `framework/docs/images/*.png`; spot-check that the doc pages show them.
- [ ] Example appliance: builds, installs next to JellyfinTV, shows an "Example" icon in the main menu.

### 3. Known gaps and risks

- Compile check (syntax/type) passes with 0 errors and 0 warnings after stages 11-14 and 18, and `make` links and signs. JellyfinTV itself has not been run on a device since the refactor (the example gallery has: see the screenshots).
- Riskiest new code: `FRKPlayer.m` (AVFoundation API use, KVO, debug frame via `CVPixelBuffer`), `FRKDialog.m` (largest new file), and the `JFHome.m` port (block captures of `h->_bar` / `h->_barFocus`).
- Resolved in stage 18: FRKit's `tools/` no longer copy this repo's scripts; they are generic and find FRKit relative to themselves.
- `capture-docs.sh` has never run. It depends on the debug channel's `scene` command, `sips`, and the default sample stream still being served (`--video` overrides it). Scenes that need key navigation (`shelves-moved`, `slider-adjusted`, `dialog-form-focus`) assume the first key press lands where expected; check those images.
- `JFPlayer` and `FRKPlayer` are separate implementations; fixes to one don't reach the other.
- `src/JFCompat.h` is still in place. `tools/migrate-names.sh` removes it but has never been run (dry run first, commit before `--apply`).
- `FRKWebSocket -close` queues a close frame and tears the streams down immediately, so the frame may not be flushed (the server sees a dropped connection). Probably carried over from the original; not compared.
- Screens in `src/` that override `frkBuild`/`frkAppear:` without `super` (e.g. `JFList`) ignore the `frkOnBuild`/`frkOnAppear` blocks. Harmless for the app (it sets none); matters only if blocks are added later.
- `FRKImages` has no memory-warning handling beyond `NSCache`'s own eviction.
- No localisation; strings are English literals.
- `error.log` in the repo root is a log file; it should probably be in `.gitignore`.
