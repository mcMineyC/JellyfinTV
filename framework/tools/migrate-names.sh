#!/bin/bash
# Rewrites JF*/jf* toolkit names to FRK*/frk* in src/ using the #define list in src/JFCompat.h as the
# single source of truth, so the shim and this script cannot drift apart.
#
#   tools/migrate-names.sh            dry run: show the lines that would change
#   tools/migrate-names.sh --apply    rewrite src/*.m and src/JF.h in place (commit first!)
#
# After --apply: delete src/JFCompat.h, remove its #import from src/JF.h, drop it from the Makefile
# dependency line, then build. See framework/docs/09-migration.md.
#
# Limits: it is a word-boundary text replace, so it also rewrites matches inside string literals and
# comments. The dry run lists those so you can review them.

set -euo pipefail
# Find the repo root (the directory holding framework/framework.mk) whether this copy lives in
# tools/ or framework/tools/.
ROOT="$(cd "$(dirname "$0")" && pwd)"
while [ "$ROOT" != "/" ] && [ ! -f "$ROOT/framework/framework.mk" ]; do ROOT="$(dirname "$ROOT")"; done
[ -f "$ROOT/framework/framework.mk" ] || { echo "run this from inside the JellyfinTV repository"; exit 1; }
cd "$ROOT"

COMPAT=src/JFCompat.h
APPLY=0
[ "${1:-}" = "--apply" ] && APPLY=1

[ -f "$COMPAT" ] || { echo "missing $COMPAT"; exit 1; }

# "old new" pairs from '#define JFx FRKx' and 'typedef FRKx JFx;', longest old name first so
# jfKeyUp is handled before jfKey.
PAIRS=$(
  {
    sed -nE 's/^#define[[:space:]]+(JF[A-Za-z0-9_]*|jf[A-Za-z0-9_]*|setJf[A-Za-z0-9_]*)[[:space:]]+((FRK|frk|setFrk)[A-Za-z0-9_]*)[[:space:]]*$/\1 \2/p' "$COMPAT"
    sed -nE 's/^typedef[[:space:]]+(FRK[A-Za-z0-9_]*)[[:space:]]+(JF[A-Za-z0-9_]*);.*$/\2 \1/p' "$COMPAT"
  } | awk '{ print length($1), $1, $2 }' | sort -rn | awk '{ print $2, $3 }'
)

[ -n "$PAIRS" ] || { echo "no mappings found in $COMPAT"; exit 1; }

SED_SCRIPT=$(mktemp)
trap 'rm -f "$SED_SCRIPT"' EXIT
while read -r old new; do
  echo "s/(^|[^A-Za-z0-9_])$old([^A-Za-z0-9_]|\$)/\\1$new\\2/g" >> "$SED_SCRIPT"
  # a second pass catches adjacent matches that shared a delimiter
  echo "s/(^|[^A-Za-z0-9_])$old([^A-Za-z0-9_]|\$)/\\1$new\\2/g" >> "$SED_SCRIPT"
done <<< "$PAIRS"

FILES=$(ls src/*.m src/JF.h 2>/dev/null)

if [ "$APPLY" -eq 0 ]; then
  echo "dry run ($(echo "$PAIRS" | wc -l | tr -d ' ') mappings). Lines that would change:"
  for f in $FILES; do
    sed -E -f "$SED_SCRIPT" "$f" | diff "$f" - | grep '^[<>]' | sed "s|^|$f: |" || true
  done
  echo
  echo "Matches inside string literals (review these):"
  grep -nE '"[^"]*\b(JF|jf)[A-Za-z]+[^"]*"' $FILES | grep -E "$(echo "$PAIRS" | awk '{print $1}' | paste -sd'|' -)" || echo "  none"
  echo
  echo "Re-run with --apply to rewrite."
  exit 0
fi

for f in $FILES; do
  sed -E -i '' -f "$SED_SCRIPT" "$f"     # macOS sed; on GNU sed drop the ''
done
echo "rewritten: $FILES"
echo "next: delete src/JFCompat.h, remove its import from src/JF.h, update the Makefile, build."
