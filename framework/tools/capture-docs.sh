#!/bin/bash
# Take the documentation screenshots on a real Apple TV.
#
#   framework/tools/capture-docs.sh <apple-tv-ip> [--video URL] [--local-images] [name ...]
#
# Needs the example appliance installed (cd framework/example && make install IP=<ip>), the box
# reachable over SSH, and macOS `sips` (to turn the debug channel's JPEG into a PNG; without it the
# JPEGs are kept). With names, only those images are taken; without, all of them.
#
# How it works: the example registers a `scene <id>` debug command that pushes one gallery scene.
# This script enables the debug channel (restarting the Apple TV UI once), then for each image runs
#   scene <id>, wait, [key presses...], snap, key 1 (Menu: back)
# over the SSH command channel and downloads the screenshot to framework/docs/images/<name>.png.
# The hardware video layer is not part of a screenshot, so the "no controls" player image uses the
# `vframe` command (a decoded video frame) instead.
#
# --video URL sets the stream the player scenes play (an HLS playlist or MP4 the Apple TV can reach).
# The default is Apple's old bip-bop sample, which may no longer be served.
# --local-images uses generated gradient posters instead of Unsplash photos. Use it if the photos
# don't load (the Apple TV's old TLS stack or certificate store may refuse images.unsplash.com).

set -u
DIR="$(cd "$(dirname "$0")" && pwd)"
OUT="$DIR/../docs/images"
PREFIX=exampletv                    # FRKConfig.debugPrefix of the example (lowercased app name)
C=/var/mobile/Library/Caches
LOG=/var/mobile/Library/Logs/ExampleTV.log

usage() { sed -n '2,22p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }
[ $# -ge 1 ] || usage
case "$1" in -h|--help) usage;; esac
IP="$1"; shift
VIDEO=""
LOCAL=0
WANT=()
while [ $# -gt 0 ]; do
  case "$1" in
    --video) VIDEO="${2:-}"; shift 2;;
    --local-images) LOCAL=1; shift;;
    -h|--help) usage;;
    *) WANT+=("$1"); shift;;
  esac
done

# The Apple TV's sshd is slow and sometimes drops a connection ("timed out during banner exchange",
# exit status 255), especially right after the UI restarts. Retry those instead of giving up.
atv() {
  local tries=0 rc
  while :; do
    sh "$DIR/atv.sh" "$IP" "$@"          # via sh: the copy needn't be executable
    rc=$?
    [ $rc -ne 255 ] && return $rc
    tries=$((tries + 1))
    [ $tries -ge 8 ] && return 255
    echo "  (ssh to $IP failed, retrying $tries/8...)" >&2
    sleep 5
  done
}

# scene[:image-name] | seconds to wait after the scene appears | key presses (;-separated) | snap or vframe
# Keys: 1 Menu, 3 Up, 4 Down, 5 Select, 6 Left, 7 Right, 10 Play/Pause.
SCENES=(
  "screen-busy|1||snap"
  "screen-notice|1||snap"
  "screen-keys|1|key 7|snap"
  "images|5||snap"
  "rows|1||snap"
  "menu|1||snap"
  "keyboard|1||snap"
  "keyboard-secure|1||snap"
  "pin-verify|1||snap"
  "pin-six|1||snap"
  "pin-new|1||snap"
  "tiles|5||snap"
  "grid|6||snap"
  "shelves|6||snap"
  "shelves:shelves-moved|6|key 4;key 7;key 7|snap"
  "textfield|1||snap"
  "textfield:textfield-focus|1|key 4|snap"
  "slider|1||snap"
  "slider:slider-adjusted|1|key 4;key 7;key 7;key 7|snap"
  "dialog-alert|1||snap"
  "dialog-confirm|1||snap"
  "dialog-destructive|1||snap"
  "dialog-form|1||snap"
  "dialog-form:dialog-form-focus|1|key 4;key 4;key 4|snap"
  "dialog-form-error|1||snap"
  "player-controls|8||snap"
  "player-paused|8||snap"
  "player-nocontrols|8||vframe"
)

# Run debug-channel commands (one per argument) and wait until the app reports the batch done.
run() {
  local cmds
  cmds=$(printf '%s\n' "$@")
  atv "
    C=$C
    rm -f \$C/${PREFIX}cmd.done
    printf '%s\n' '$cmds' > \$C/${PREFIX}cmd.tmp && mv \$C/${PREFIX}cmd.tmp \$C/${PREFIX}cmd
    i=0; until [ -f \$C/${PREFIX}cmd.done ] || [ \$i -ge 400 ]; do sleep 0.2; i=\$((i+1)); done
    [ -f \$C/${PREFIX}cmd.done ] || echo 'TIMEOUT waiting for the app (is the debug channel on?)' >&2
  "
}

# Download a file from the box's Caches folder and save it as docs/images/<name>.png.
fetch() {
  local remote="$1" name="$2" tmp
  tmp=$(mktemp /tmp/frk.XXXXXX)
  atv "cat $C/$remote" > "$tmp"
  if [ ! -s "$tmp" ]; then echo "  no image came back for $name" >&2; rm -f "$tmp"; return 1; fi
  if command -v sips >/dev/null 2>&1; then
    sips -s format png "$tmp" --out "$OUT/$name.png" >/dev/null
  else
    cp "$tmp" "$OUT/$name.jpg"; echo "  (no sips: kept $name.jpg)" >&2
  fi
  rm -f "$tmp"
}

wanted() {                         # does the command line ask for this image?
  [ ${#WANT[@]} -eq 0 ] && return 0
  local w
  for w in "${WANT[@]}"; do [ "$w" = "$1" ] && return 0; done
  return 1
}

mkdir -p "$OUT"

echo "enabling the debug channel on $IP (the Apple TV UI restarts once)..."
[ -n "$VIDEO" ] && atv "echo '$VIDEO' > $C/ExampleTV-video-url"
if [ $LOCAL -eq 1 ]; then atv "touch $C/ExampleTV-local-images"; else atv "rm -f $C/ExampleTV-local-images"; fi
atv ": > $LOG; touch $C/${PREFIX}debug; killall AppleTV" || { echo "could not reach $IP over SSH" >&2; exit 1; }
n=0
until atv "grep -q 'debug channel' $LOG" 2>/dev/null || [ $n -ge 30 ]; do n=$((n + 1)); sleep 4; done
[ $n -lt 30 ] || { echo "the example did not start: is it installed? (cd framework/example && make install IP=$IP)" >&2; exit 1; }
sleep 8                            # let the UI settle on the main menu

taken=0
for entry in "${SCENES[@]}"; do
  IFS='|' read -r target wait_s keys kind <<< "$entry"
  scene="${target%%:*}"; name="${target##*:}"
  wanted "$name" || continue
  echo "$name"
  cmds=("scene $scene" "wait $wait_s")
  if [ -n "$keys" ]; then IFS=';' read -ra ks <<< "$keys"; cmds+=("${ks[@]}"); fi
  cmds+=("wait 0.5" "$kind" "wait 0.5")
  if run "${cmds[@]}"; then
    if [ "$kind" = "vframe" ]; then fetch "${PREFIX}vframe.jpg" "$name" && taken=$((taken + 1))
    else fetch "${PREFIX}snap.jpg" "$name" && taken=$((taken + 1)); fi
  fi
  run "key 1" "wait 1" >/dev/null        # Menu: back to where we were
done

if wanted appliance; then
  echo appliance
  if run "wait 1" "snap"; then fetch "${PREFIX}snap.jpg" appliance && taken=$((taken + 1)); fi
fi

echo "done: $taken image(s) in $OUT"
echo "remove the debug flag when finished:  $DIR/atv.sh $IP 'rm $C/${PREFIX}debug'"
