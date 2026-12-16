#!/bin/sh
# Install, wait for the app to load again, and leave the box on the main menu.
IP="$1"
# Find the repo root (the directory holding framework/framework.mk) whether this copy lives in
# tools/ or framework/tools/.
ROOT="$(cd "$(dirname "$0")" && pwd)"
while [ "$ROOT" != "/" ] && [ ! -f "$ROOT/framework/framework.mk" ]; do ROOT="$(dirname "$ROOT")"; done
[ -f "$ROOT/framework/framework.mk" ] || { echo "run this from inside the JellyfinTV repository" >&2; exit 1; }
cd "$ROOT"
tools/atv.sh "$IP" ': > /var/mobile/Library/Logs/JellyfinTV.log; touch /var/mobile/Library/Caches/jfdebug' || exit 1
tools/install.sh "$IP" || exit 1
n=0; until tools/atv.sh "$IP" 'grep -q "debug channel" /var/mobile/Library/Logs/JellyfinTV.log' 2>/dev/null || [ $n -ge 30 ]; do n=$((n+1)); sleep 4; done
sleep 6; echo ready
