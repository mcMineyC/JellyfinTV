# Handoff: multiple profiles, PIN lock, remote control

Status is tracked in the checklist below. Update it after every step, so the next agent can pick up from here.

## The request

- Support signing in to several accounts on several Jellyfin servers. Show each signed-in account on each server as a separate profile.
- Add a Netflix-style profile switcher: a profile picture with the name under it, and the server name under that.
- Use the Jellyfin account picture for the profile picture when there is one. Otherwise draw one (a coloured square with the user's initial).
- Let each profile have an optional simple PIN (not the account password). It can be set, changed and removed per account in Settings.
- Put an "Add Profile" tile on the switcher. A fresh install opens straight to the switcher.
- Support Jellyfin progress reporting and remote control, meaning the dashboard can pause, play, seek and stop this Apple TV like it does a web client.

## Test environment

| What | Where | Notes |
|---|---|---|
| Apple TV 3 (Blackb0x) | `<apple-tv-ip>` | `make install IP=<apple-tv-ip>`, `tools/redeploy.sh <apple-tv-ip>`, `tools/drive.sh` |
| Server A, "<server-a-name>", Jellyfin 10.11.10 | `http://<server-a-hostname>` | **The Apple TV can't resolve `<server-a-hostname>`**, but the Mac can. On the Apple TV use `<server-a-ip>` (port 80). |
| Server B, "<server-b-name>", Jellyfin 12.4.0 | `http://<server-b-ip>:8096` | |
| Account (both servers) | `<test-user>` (password: ask the owner; deliberately not stored in the repo) | Admin on both. No profile picture on either, so the drawn avatar is what shows. |

## What was found before starting

- The app had one global session in `JFAPI` (`baseURL`, `token`, `userId`, `userName`, `serverName`), saved in `/var/mobile/Library/Preferences/org.jellyfin.atv3.plist`.
- Progress reporting was already in place for video (`JFPlayer -jfReport:`) and music (`JFMusic -jfReport:`). Both send Start, Progress every 10 s and on pause or seek, and Stopped. This work keeps it and checks it against both servers.
- Remote control was missing. It needs two things:
  1. `POST /Sessions/Capabilities/Full` with `SupportsMediaControl: true`.
  2. An open WebSocket on `/socket`. Commands only arrive over that socket.
  The protocol was checked against both servers with a throwaway probe script (now replaced by `tools/remote.py`):
  - The server sends `{"MessageType":"ForceKeepAlive","Data":60}`. The client must then send `{"MessageType":"KeepAlive"}` more often than every 60 s.
  - Dashboard commands arrive as `{"MessageType":"Playstate","Data":{"Command":"PlayPause"|"Pause"|"Unpause"|"Stop"|"Seek"|"NextTrack"|"PreviousTrack","SeekPositionTicks":…}}`.
  - Messages arrive as `{"MessageType":"GeneralCommand","Data":{"Name":"DisplayMessage","Arguments":{"Header","Text","TimeoutMs"}}}`.
  - "Play on device" arrives as `{"MessageType":"Play","Data":{"ItemIds":[…],"StartPositionTicks":…,"PlayCommand":"PlayNow"}}`.
- **Jellyfin 12.4 rejects `?api_key=` on API endpoints**, including `/socket` (403) and `/System/Info` (401). The socket handshake has to send the `Authorization: MediaBrowser … Token="…"` header, which 10.11 also accepts. Stream URLs (`/Videos/…/stream`, HLS) still accept `api_key`/`ApiKey` on 12.4 (206), so playback is fine.
- iOS 8 has no WebSocket API (`NSURLSessionWebSocketTask` is iOS 13+). The client is written by hand over `NSStream`.
- Logging in again with the same DeviceId can replace an existing session on the server. Each profile therefore gets its own DeviceId. A profile migrated from the old single-account setup keeps the old global DeviceId, so its token stays valid.

## Design

### Accounts (`src/JFAccounts.m`)
- `JFAccount` holds `key` (= userId), `baseURL`, `serverId`, `serverName`, `userId`, `userName`, `token`, `deviceId`, `imageTag`, `pinHash` and `lastUsed`.
- `JFAccounts` is a singleton that keeps the list in `/var/mobile/Library/Preferences/org.jellyfin.atv3.accounts.json`. It uses JSON because server values can be null. It also tracks the active account key.
- `-activate:` copies the account into `JFAPI.shared`, which stays the "current session" every screen already uses. Switching stops music, resets the remote-control connection and posts `JFAccountChanged`.
- Migration: if the old plist has a token and the accounts file doesn't exist, the old session becomes the first profile.
- PIN: 4 digits, stored as SHA-256(`key:pin`). It's a household lock, not real security, since tokens sit on disk in plain text.
- Settings that are not about the profile (bitrate, surround, direct play) stay global in the old plist.

### Switcher (`src/JFProfiles.m`)
- `JFProfiles` is the appliance's root screen. It shows a row of profile tiles and a final "Add Profile" tile, under the heading "Who's watching?".
- Avatar: `/Users/{id}/Images/Primary?tag=…` from the account's own server when `imageTag` is set. Otherwise a coloured rounded square, with the colour taken from a hash of the userId, and the initial. A small lock badge shows when a PIN is set.
- When it appears, it refreshes each account's name and image tag (`GET /Users/{id}`) and marks accounts whose token was revoked (401).
- Select a profile: enter the PIN if there is one, activate it, then push `JFHome`. Select "Add Profile": the existing server-and-login flow. On success the new account is added, activated and opened.
- Play/Pause on a profile opens "Manage profile": remove it, or set/change/remove the PIN. Changing a PIN needs the current one.
- Menu leaves the app to the Apple TV main menu. Menu on Home still leaves the app too. The switcher is reached from Home through Settings → "Switch Profile" and the "More" shelf.

### PIN pad (`src/JFPinPad.m`)
- Four dots over a phone-style 3×4 keypad: 1–9, then an empty cell, 0, ⌫. Focus starts on 5. The arrows move and stop at the edges. The empty cell is never focused: Down from 7 goes to 0, and Left from 0 stays put. Select enters the digit, Play/Pause deletes one, and the PIN is checked after the 4th digit. Keyboard and Remote-app typing also work (`jfText:`).
- Modes: verify (unlock), and new + confirm (set or change).

### Remote control (`src/JFRemote.m`)
- `JFSocket` is a minimal RFC 6455 client: `ws://` and `wss://`, masked text frames out, text/ping/close in, and fragmented messages joined.
- `JFRemote` is a singleton. On account activation it posts capabilities, then connects `/socket?deviceId=…` with the Authorization header. It answers ForceKeepAlive and reconnects with backoff (2 s → 60 s). It stops on profile switch or when the app is left.
- It sends commands to the live `JFPlayer` when one is on screen, otherwise to `JFMusic`. "DisplayMessage" shows a toast on the top screen. "Play" opens the player, or music for audio items.

### Last video
- Kept per account: the file holds `{accountKey: {...}}`, so switching profiles doesn't lose the other profile's Continue bar.

## Progress checklist

- [x] 0. Survey code, probe servers and WebSocket protocol, write this doc
- [x] 1. Accounts model, migration, per-account DeviceId, `JFAPI` activation
- [x] 2. Profile switcher screen, avatars, launch into the switcher
- [x] 3. Add-account flow wired into the switcher; Switch Profile from Home/Settings
- [x] 4. PIN pad; per-profile PIN in Settings and in Manage profile
- [x] 5. Remote control: capabilities, WebSocket client, command dispatch
- [x] 6. Build clean; install on the Apple TV
- [x] 7. On-device test: add both servers, switch, PIN, progress, dashboard remote control on both servers (see the results table; video on server B is blocked by a server-side issue)
- [x] 8. README update (and `tools/remote.py`)

## On-device results (Apple TV <apple-tv-ip>)

| Check | Result |
|---|---|
| Upgrade: the old single sign-in (<server-a-name> at `<server-a-alt-ip>:8096`) becomes a profile and keeps its DeviceId and token | Pass |
| Fresh install (no profiles file): opens on "Welcome to Jellyfin" with only Add Profile | Pass |
| Add Profile → enter `<server-b-ip>:8096` → username/password → profile created, activated, Home opens | Pass |
| Switcher: picture, name, server name under it, lock badge, distinct colours, focus returns to the last profile | Pass (after the fixes below) |
| PIN: set (new + confirm) from Settings; wrong PIN shakes and shows an error; right PIN opens the profile | Pass |
| Manage profile (Play/Pause on the switcher) opens PIN and Remove | Pass. Remove itself was **not** pressed, to avoid signing the real account out. |
| Switch profile from Settings → switcher → other profile; music stops; remote link moves to the new server | Pass |
| Server B (12.4): dashboard message shows as a toast | Pass |
| Server B (12.4): "play on device" of songs, then Pause, Seek, Unpause, NextTrack, with progress live in `/Sessions` | Pass |
| Server A (10.11): "play on device" of a video, then Pause, Seek 400 s, Unpause, Stop. Progress was live, and the resume point was saved at 418.6 s | Pass |
| Menu on Home leaves the app. The session disappears from the server, so it can no longer be controlled. | Pass |
| Per-profile Continue bar (last video) | Pass for the profile that played. Not checked across a switch. |

## Known issues and gaps (for the next agent)

1. **Video doesn't play on server B (Jellyfin 12.4.0).** This was already broken before this work. 12.4 ignores the DeviceProfile's HLS `TranscodingProfiles` and always returns a progressive `/videos/{id}/stream?...` TranscodingUrl (`TranscodingSubProtocol: http`). iOS 8's AVPlayer then fails with -11850/-12939. The same request body returns HLS on 10.11. The 12.4 OpenAPI schema (`/api-docs/openapi.json`) still lists `Protocol: hls`, so it's probably a server-side change in 12.x, or a server-side device profile overriding the client's. Things tried: `Protocol` "HLS", `Container` mpegts/mp4, no `Context`; all gave progressive. Possible fixes: find what 12.x wants (a newer field, or a server-side profile setting), or build the HLS URL ourselves (`/videos/{id}/main.m3u8?...` with the transcode parameters). Music direct play on 12.4 works.
2. `http://<server-a-hostname>` doesn't resolve on the Apple TV (`ping: unknown host`). Use `<server-a-ip>`. Server A is also reachable at `<server-a-alt-ip>:8096`, which the migrated profile uses.
3. Not exercised on the device: the "signed out by server" path (`needsSignIn` → sign in again, PIN kept); a real Jellyfin profile picture (neither test user has one, so only the drawn avatar has been seen); `wss://`; adding a profile via Quick Connect; NextTrack on an episode from the dashboard; Remove profile.
4. Cosmetic: toasts are translucent, so a JFMenu footer shows through one (seen with "PIN saved."). This is existing toast styling.
5. Design choice: Menu on Home leaves the app, as before, rather than going back to the switcher. The switcher is reached with More → Switch Profile, or Settings → Switch profile.
6. The Apple TV's `plutil` turned `org.jellyfin.atv3.plist` into XML in place during the investigation. That's harmless. The original binary copy of the pre-work prefs was saved at `<session-scratch>/atv-backup/prefs.tar`, which is session scratch and may be gone. The app has since rewritten the plist without the session fields, as designed.

## Log

- Step 0: done. Uncommitted work (tile and image performance in `JFUI.m`/`JFGrid.m`/`JF.h`) was already in the tree when this started. It belongs to the user and is left untouched.
- Steps 1–5: code written. New files: `src/JFAccounts.m`, `src/JFProfiles.m`, `src/JFPinPad.m`, `src/JFRemote.m`. Changed: `JF.h`, `JFAPI.m` (no persisted session; `request:base:…` and `authHeaderForToken:deviceId:` for any profile), `JFLogin.m` (sign-in → profile; Settings has Profile, Profile PIN, Switch profile, Sign out and remove profile, Remote control status), `JFHome.m` ("Switch Profile" tile in More; leaving the app deactivates the profile), `JFPlayer.m` (last video per profile; `JFActivePlayer()` and the remote hooks), `JFAppliance.m`/`JFDebug.m` (open the switcher).
- Step 6: `make clean && make` builds with no warnings. `nm -u` shows only `CC_SHA1`/`CC_SHA256` unresolved (libSystem, fine).
- Step 7: two bugs found on the device and fixed. (a) The switcher's focus was lost when it came back from adding a profile: `jfRebuild` re-derived the key from the old tiles. Now `jfFocus:` records it. (b) Two profiles could get the same avatar colour from a hash collision. Each profile now stores `avatarColor`, chosen to differ from the others. Also: a remote "Play" of a subtitled MKV on server A took longer than the test waited (server-side subtitle extraction, already in the README), so the test used an MP4.
- Step 8: README covers profiles, PIN, remote control, the files involved, and `tools/remote.py`. Probe sessions created on both servers during testing were signed out.
- Follow-up: the PIN pad changed from a single row to the standard 3×4 keypad (`JFPinKeyAt(row, col)` maps cells to keys). Checked on the device: layout, 2-D movement, Down from 7 → 0, Left from 0 stays put, unlocking with 1234.
- Follow-up: `tools/atv.sh` now returns from `ssh` normally so its EXIT trap removes temporary askpass data after each command.
- Follow-up: Settings → "Prevent accidental exit" (global `lockExit` in `JFAPI`, saved in the old plist). When on, Menu on Home and on the switcher does nothing but show a toast. Leaving the app then takes an "Exit" tile (Home → More) or Settings → "Exit Jellyfin". Both call `JFExitApp(from)` (moved to `JFProfiles.m`, replaces the two `jfExit` methods); Menu now goes through `JFMenuExit(from)`. **Not built or tested on the device yet.** Known gap: on the switcher with the lock on there is no Exit item, so leaving takes opening a profile (and its PIN) first.
