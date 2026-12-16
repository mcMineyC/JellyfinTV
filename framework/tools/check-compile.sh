#!/bin/bash
# Syntax/type check of every source file: the toolkit, the app and the example appliance.
# Same flags as the Makefile, but -fsyntax-only, so it needs no linker and no ldid.
#
#   bash tools/check-compile.sh            check everything
#   bash tools/check-compile.sh FILE...    check only these files
#
# Exit status 0 = no errors (warnings are printed but do not fail the run).
# Needs the SDK from tools/setup-sdk.sh and clang (Xcode Command Line Tools).

# Find the repo root (the directory holding framework/framework.mk) whether this copy lives in
# tools/ or framework/tools/.
ROOT="$(cd "$(dirname "$0")" && pwd)"
while [ "$ROOT" != "/" ] && [ ! -f "$ROOT/framework/framework.mk" ]; do ROOT="$(dirname "$ROOT")"; done
[ -f "$ROOT/framework/framework.mk" ] || { echo "run this from inside the JellyfinTV repository"; exit 1; }
cd "$ROOT" || exit 1

SDK=vendor/sdk/iPhoneOS9.3.sdk
[ -d "$SDK" ] || { echo "SDK missing: run tools/setup-sdk.sh first"; exit 1; }

FLAGS="-target armv7-apple-ios8.0 -isysroot $SDK -fobjc-arc -Os -Wall -Wno-unused-function \
-Wno-deprecated-declarations -Wno-objc-property-no-attribute -Iframework -Isrc"

if [ $# -gt 0 ]; then FILES="$*"; else FILES=$(ls framework/*/*.m src/*.m framework/example/src/*.m); fi

errors=0; warned=0; checked=0
for f in $FILES; do
  checked=$((checked + 1))
  out=$(clang $FLAGS -fsyntax-only "$f" 2>&1)
  status=$?
  if [ $status -ne 0 ]; then errors=$((errors + 1)); fi
  if [ -n "$out" ]; then
    [ $status -eq 0 ] && warned=$((warned + 1))
    echo "== $f"
    echo "$out"
  fi
done

echo
echo "checked $checked files: $errors with errors, $warned with warnings only"
[ $errors -eq 0 ]
