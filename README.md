# Jellyfin for Apple TV 3

A native Jellyfin client for the Apple TV 3 (A1427/A1469, Apple TV Software 7.x = iOS 8.4.x) jailbroken with Blackb0x.
It is an Objective-C `.frappliance` that runs inside the Apple TV's own UI process, the same way Kodi does. It is not an XML/TVML app.

- Home: Continue Watching, Next Up, your libraries, Latest per library, Search, Settings.
- Library grid with sort and filter. Series → seasons → episodes. Detail pages with resume, audio and subtitle choice, and mark watched.
- Profiles: every account you sign in to, on any number of servers, is a profile on a "Who's watching?" screen. Each one shows the account's Jellyfin picture, or a coloured initial if it has none, with the user name and the server's name under it. The app opens on that screen, and on a fresh install it shows only "Add Profile". A profile can be locked with a 4-digit PIN (not the account password), which is set, changed or removed per profile.
- Sign-in with Quick Connect (no typing), username/password on an on-screen keyboard, or a public-user list. A Bluetooth keyboard or the iOS Remote app can type too.
- Remote control: the Jellyfin dashboard and other clients can pause, resume, seek, stop, skip, send messages and "play on" this Apple TV, as they can a web client. Playback progress shows live in the dashboard.
- Playback uses AVPlayer, which decodes H.264 in hardware on the A5. The server is told exactly what the box can play: H.264 High@4.1 up to 1080p30 8-bit, AAC stereo or AC-3 5.1. Anything else (HEVC, AV1, 10-bit, HDR, DTS, TrueHD, MKV, image subtitles…) is remuxed or transcoded by the server into HLS.
- The last video you watched stays in the now-playing bar on Home, at the position where you stopped, even after leaving the app. Its audio, subtitle and quality choices are kept. Select it to resume. It's replaced when you start another video or music, and removed when the video finishes or you sign out.
- Playback features: resume, seeking (hold to accelerate), audio/subtitle/quality switching mid-stream, auto-play of the next episode, progress and watched state reported to the server, and the screensaver held off during playback.
- Music: browse a music library by Albums, Artists, Genres or Playlists, or Shuffle All. Album and playlist pages have Play, Shuffle and Instant Mix. Now Playing has a queue with shuffle and repeat. Music keeps playing while you browse, and a now-playing bar is pinned under the header on Home while it does (press Up from the top row to reach it). Starting a video or leaving the app stops the music. Other apps built on FRKit (SendspinTV) can show and control what Jellyfin plays, and Now Playing here can show theirs: hold Play/Pause, then Sources. Sources play together unless you turn off **Play Several Sources at Once** there. MP3, AAC, ALAC and WAV stream as-is. FLAC, Opus, Vorbis and other formats are converted to AAC by the server.

## Install

[![Build](https://github.com/mcMineyC/JellyfinTV/actions/workflows/build.yml/badge.svg)](https://github.com/mcMineyC/JellyfinTV/actions/workflows/build.yml)

The Apple TV must be jailbroken with Blackb0x and have:

- SSH (Blackb0x default login: `root` / `alpine`; set `ATV_PASSWORD` if you changed it)
- beigelist, which Kodi's package already installs

You also need a Mac or Linux computer on the same network, with `ssh` and `git`.

### From a prebuilt download

1. Download `JellyfinTV.frappliance.tar.gz`:
   - **Release:** from the [latest release](https://github.com/mcMineyC/JellyfinTV/releases/latest).
   - **Newest build:** from the latest successful run of the [Build workflow](https://github.com/mcMineyC/JellyfinTV/actions/workflows/build.yml). It's under "Artifacts", and you must be signed in to GitHub. GitHub wraps it in a zip, so unzip that first.
2. Get the install scripts, unpack the download, and install:

   ```
   git clone https://github.com/mcMineyC/JellyfinTV.git
   cd JellyfinTV
   mkdir -p dl && tar -xzf ~/Downloads/JellyfinTV.frappliance.tar.gz -C dl
   tools/install.sh <apple-tv-ip> dl
   ```

   `tools/install.sh` copies the appliance into `AppleTV.app/Appliances` and installs its main-menu icon. Then it restarts the Apple TV's UI, and **Jellyfin** appears on the main menu. The box runs an old OpenSSH, and the script turns on the legacy key algorithms it needs.

To update, repeat with a newer download. To remove the app: `make uninstall IP=<apple-tv-ip>`.

### From source

This needs a Mac with the Xcode Command Line Tools and `ldid` (`brew install ldid`). The UI toolkit, [FRKit](https://github.com/mcMineyC/FRKit), is a submodule in `FRKit/`: clone with `--recursive`, or run `git submodule update --init FRKit` in an existing clone. The Apple SDK isn't kept in the repository. `tools/setup-sdk.sh` downloads the iOS 9.3 SDK from [theos/sdks](https://github.com/theos/sdks) into `vendor/sdk`, and patches its stubs so the modern linker accepts them for armv7. That only has to be done once.

```
tools/setup-sdk.sh
make                             # builds build/JellyfinTV.frappliance
make install IP=<apple-tv-ip>    # copies the appliance, sets the icon, restarts the Apple TV UI
make log IP=<apple-tv-ip>        # follow the app log
make uninstall IP=<apple-tv-ip>
```

`vendor/AppleTV-ExportPatch` is a submodule containing runtime header dumps of BackRow and the other Apple TV frameworks. It's reference material for `src/BackRow.h` and isn't needed to build (`git submodule update --init vendor/AppleTV-ExportPatch` fetches it).

### Continuous builds

`.github/workflows/build.yml` builds the app on every push to `main`, on pull requests, and on manual runs. It runs on a macOS runner, the same way as above, with the patched SDK cached between runs. Each run uploads `JellyfinTV.frappliance.tar.gz` as an artifact. Pushing a `v*` tag also creates a GitHub release for that tag and attaches the build to it:

```
git tag v1.1.0 && git push origin v1.1.0
```

## Remote

| Where | Button | Action |
|---|---|---|
| Everywhere | Menu | Back. On the profile screen and the Jellyfin home screen it returns to the Apple TV main menu. |
| Profiles | Select | Open the profile (asks for its PIN if it has one) or Add Profile |
| Profiles | Play/Pause | Manage the profile: PIN, remove |
| PIN pad | Arrows, Select | Move on the 3×4 keypad and enter a digit. Play/Pause deletes one. |
| Home | Play/Pause | Settings (also has Profile PIN, Switch profile, Sign out and remove profile) |
| Grid | Play/Pause | Sort / filter |
| Episode list | Play/Pause | Play the highlighted episode |
| Keyboard | Play/Pause | Done |
| Player | Select or Play/Pause | Pause / resume |
| Player | Left / Right | Seek 10 s (hold to speed up) |
| Player | Up | Show progress |
| Player | Down, or hold Select | Audio, subtitles and quality |
| Player | Menu | Stop (position is saved on the server, and the video stays in the Home bar) |
| Album / playlist | Select or Play/Pause | Play from the highlighted song |
| Now Playing | Select or Play/Pause | Pause / resume |
| Now Playing | Left / Right | Previous / next song. Hold to seek. |
| Now Playing | Down, or hold Play/Pause | Sources (every app that is playing), open the app that plays, shuffle, repeat, stop, queue |
| Now Playing | Menu | Back (the music keeps playing) |
| Home, now-playing bar (music) | Select / Play/Pause / Left, Right | Open Now Playing / pause / previous, next song |
| Home, now-playing bar (video) | Select or Play/Pause | Resume the last video where you left it |

## Notes

- Profiles are kept in `/var/mobile/Library/Preferences/org.jellyfin.atv3.accounts.json`. Each profile has its own DeviceId, because the server ties a sign-in to the device that made it. A single sign-in from before profiles existed becomes the first profile on upgrade. The PIN keeps people out of each other's profiles on the box. It is not real security: the profiles file holds the access tokens.
- To get a picture on a profile, set one for the user in Jellyfin (user menu → Profile). The profile screen fetches names and pictures again each time it's shown, and marks a profile whose sign-in the server revoked. Selecting that profile signs it in again and keeps its PIN.
- Remote control and the dashboard's "now playing" only cover the profile that's open. Going back to the profile screen or leaving the app disconnects it. The link is a WebSocket to the server's `/socket`, sent with the token in the `Authorization` header, because Jellyfin 12 refuses `?api_key=` there. It reconnects by itself if the server restarts.

- Jellyfin only saves a resume point once you've watched 5% of a video (Dashboard → Playback → Resume → "Minimum resume percentage") and never for videos under 5 minutes. When you stop earlier than that, the app says so.
- Use the server's LAN `http://` address. iOS 8's root certificates are too old for most current HTTPS certificates.
- Server discovery is a UDP broadcast and only finds servers on the same subnet. Otherwise choose "Enter server address…".
- Subtitles are burned into the picture by the server, so turning them on always means a video transcode. The first time a subtitle is used on a large MKV, the server spends a while extracting it (about 50 s for a 4K episode in testing); later plays are quick. If a file marks a subtitle track as default and your Jellyfin subtitle mode is "Default", the server burns it in automatically; set Subtitles to Off on the detail page (or change the mode in your Jellyfin user settings) to avoid that.
- Surround (Settings → Audio) sends AC-3 5.1 for passthrough to a receiver. Stereo (the default) suits TV speakers.
- Live TV, book and photo libraries are not supported. They still appear under My Media, but selecting one shows a "not supported" message.

## Troubleshooting

- If the app ever crashes while loading, it disables itself after 3 failed starts so the Apple TV UI keeps working. Delete `/var/mobile/Library/Caches/JellyfinTV.boot` (or reinstall) to re-enable it.
- Logs: `/var/mobile/Library/Logs/JellyfinTV.log`. An uncaught exception is written there with its reason and backtrace.
- Settings: `/var/mobile/Library/Preferences/org.jellyfin.atv3.plist`. Profiles and sign-ins: `org.jellyfin.atv3.accounts.json` in the same folder. Delete it to start over with no profiles.

## Development aids

`touch /var/mobile/Library/Caches/jfdebug` on the box, then restart the UI, to enable these (`tools/redeploy.sh` does both):

- `tools/drive.sh <ip> <out.jpg|-> 'key 4' 'key 5' 'wait 2' snap …` injects remote events and takes screenshots. Action codes: 1 Menu, 2 Menu-hold, 3 Up, 4 Down, 5 Select, 6 Left, 7 Right, 10 Play/Pause.
- `vframe` saves the currently decoded video frame (screenshots don't include the hardware video layer) and logs the stream's track formats.
- `tools/kbd.py TEXT` prints the key presses that type TEXT on the on-screen keyboard.
- `JF_USER=… JF_PASSWORD=… tools/remote.py <server> [command]` acts as the dashboard. Without a command it lists the Apple TV's sessions: whether each can be controlled, and what it's playing, at what position, paused or not. Commands: `msg TEXT`, `play ITEM_IDS`, `seek SECONDS`, `Pause`, `Unpause`, `PlayPause`, `Stop`, `NextTrack`, `PreviousTrack`.
- Every remote event and the PlaybackInfo request body are logged.

Remove the flag file when finished.
