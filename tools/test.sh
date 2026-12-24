#!/bin/sh
# tools/test.sh [test ...]: builds figtool and runs the tests, three at a time, each in an empty folder of its own.
# They need no design file and open no window. Fonts: set TERN_FONTS to a folder with the fonts named in CLAUDE.md.
cd "$(dirname "$0")/.." || exit 1
swift build -c release --product figtool || exit 1
F="$PWD/.build/release/figtool"; W=$(mktemp -d); export F W TERN_SETTINGS=local.tern.test
[ -n "$TERN_FONTS" ] || echo "TERN_FONTS is not set: tests that measure text can fail."
ALL="canvastest makingtest gapstest effectstest variablestest variablesmore insidetest helperstest sizestest shapetest extrastest newtest agenttest offertest modeusetest slottest nesttest overridetest ownwords landtest sumtest"
echo "${*:-$ALL}" | tr ' ' '\n' | xargs -P 3 -I{} sh -c 'mkdir "$W/{}"; perl -e "alarm 180; exec @ARGV" "$F" "$W/{}" {} > "$W/{}.out" 2>&1; echo "$?" > "$W/{}.code"; echo "{} exit $(cat "$W/{}.code") | $(grep -vE "^ *$" "$W/{}.out" | tail -1 | cut -c1-120)"'
echo "Output: $W"; cat "$W"/*.code | grep -qv '^0$' && { echo "SOME FAILED"; exit 1; }; echo "ALL PASSED"
