#!/bin/sh
# tools/test.sh [test ...]: builds figtool and runs the tests, three at a time, each in an empty folder of its own.
# They need no design file and open no window. Fonts: set TERN_FONTS to a folder with the fonts named in CLAUDE.md.
cd "$(dirname "$0")/.." || exit 1
if [ "$1" != --one ]; then
  swift build -c release --product figtool || exit 1
  F="$PWD/.build/release/figtool"; W=$(mktemp -d); export F W TERN_SETTINGS=local.tern.test
fi
[ -n "$TERN_FONTS" ] || echo "TERN_FONTS is not set: tests that measure text can fail."
ALL="canvastest makingtest gapstest effectstest variablestest variablesmore insidetest helperstest sizestest shapetest extrastest newtest agenttest offertest modeusetest slottest nesttest overridetest ownwords landtest movetest parttest detailtest rowtest limittest lettertest pagetest boldtest fonttest scripttest pulltest sendtest hangtest manytexttest besidetest pixeltest ownsnaptest slicetest tokentest stylemore stylecopy guidelinks motionvars slotrules parttrial devtest findtest smarttest growtest undertest keytest tabtest effectmore endstest svgtest stretchtest pagecopytest vectortest pointworktest penlooktest outlinetest prototest linktest emojitest sumtest croptest droppertest widetest connecttest pasteplacetest brushtest effectorder filltest gridtest guidetest wraptest insizetest flextest suggesttest twintest designcheck kindtest slotaimtest manyvectorstest regionstest erasetest inserttest settest insidelines multitest scaledtest followtest figmaclip giftest profiletest sketchtest playkeeptest buildtest glyphshapestest widthtest brushdrawtest playvaluetest regionpainttest thintest textpathtest actiontest placestest spacetest partscheck1 partscheck2 partscheck3 partsfollow partsprops partsvars turnedtest copyouttest linkedittest eachtest partsmany devviewtest wordcliptest fillstest typesettingstest applycopiestest linkownertest svgouttest typingtest exportstest lessontest idstest"
one() {
  mkdir "$W/$1"; perl -e "alarm 180; exec @ARGV" "$F" "$W/$1" "$1" > "$W/$1.out" 2>&1; c=$?; echo $c > "$W/$1.code"
  echo "$1 exit $c | $(grep -vE '^ *$' "$W/$1.out" | tail -1 | cut -c1-120)"
}
if [ "$1" = --one ]; then one "$2"; exit; fi
echo "${*:-$ALL}" | tr ' ' '\n' | xargs -P 3 -n 1 "$PWD/tools/test.sh" --one
echo "Output: $W"
want=$(echo "${*:-$ALL}" | wc -w | tr -d ' '); good=$(cat "$W"/*.code 2>/dev/null | grep -c '^0$')
if [ "$good" = "$want" ]; then echo "ALL $want PASSED"; else echo "FAILED: only $good of $want passed"; exit 1; fi
