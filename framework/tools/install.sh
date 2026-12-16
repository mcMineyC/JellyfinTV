#!/bin/sh
# Copy the appliance to the Apple TV and restart its UI.
#   tools/install.sh <ip> [dir]   dir holds JellyfinTV.frappliance (default: build/,
#                                 or e.g. where a downloaded release was unpacked)
set -e
IP="$1"; [ -n "$IP" ] || { echo "usage: $0 <ip> [dir containing JellyfinTV.frappliance]" >&2; exit 1; }
SRC=""
if [ -n "$2" ]; then SRC="$(cd "$2" && pwd)"; fi
# Find the repo root (the directory holding framework/framework.mk) whether this copy lives in
# tools/ or framework/tools/.
ROOT="$(cd "$(dirname "$0")" && pwd)"
while [ "$ROOT" != "/" ] && [ ! -f "$ROOT/framework/framework.mk" ]; do ROOT="$(dirname "$ROOT")"; done
[ -f "$ROOT/framework/framework.mk" ] || { echo "run this from inside the JellyfinTV repository" >&2; exit 1; }
cd "$ROOT"
SRC="${SRC:-build}"
NAME=JellyfinTV
[ -d "$SRC/$NAME.frappliance" ] || { echo "no $NAME.frappliance in $SRC" >&2; exit 1; }
KEY=com.apple.frontrow.appliance.jellyfintv
DEST=/Applications/AppleTV.app/Appliances
COPYFILE_DISABLE=1 tar -C "$SRC" -cf - $NAME.frappliance | tools/atv.sh "$IP" "
  set -e
  mkdir -p $DEST && rm -rf $DEST/$NAME.frappliance && tar -C $DEST -xf - 
  chown -R root:wheel $DEST/$NAME.frappliance
  B=$DEST/$NAME.frappliance
  if [ -f \$B/AppIcon.png ]; then
    cp \$B/AppIcon.png /Applications/AppleTV.app/$KEY@720p.png
    cp \$B/AppIcon.png /Applications/AppleTV.app/$KEY@1080p.png
    mkdir -p /var/mobile/Library/Caches/AppleTV/MainMenu
    cp \$B/AppIcon.png /var/mobile/Library/Caches/AppleTV/MainMenu/$KEY@720.png
    cp \$B/AppIcon.png /var/mobile/Library/Caches/AppleTV/MainMenu/$KEY@1080.png
    chown -R mobile:mobile /var/mobile/Library/Caches/AppleTV/MainMenu
  fi
  rm -f /var/mobile/Library/Caches/JellyfinTV.boot
  killall AppleTV 2>/dev/null || true
  echo installed
"
