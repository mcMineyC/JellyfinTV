#!/bin/sh
# Copy the built appliance to the Apple TV and restart its UI.
set -e
IP="$1"; [ -n "$IP" ] || { echo "usage: $0 <ip>" >&2; exit 1; }
cd "$(dirname "$0")/.."
NAME=JellyfinTV
KEY=com.apple.frontrow.appliance.jellyfintv
DEST=/Applications/AppleTV.app/Appliances
COPYFILE_DISABLE=1 tar -C build -cf - $NAME.frappliance | tools/atv.sh "$IP" "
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
