#!/bin/sh
# tools/check.sh: looks for compile errors in a minute or two, before the long release build.
cd "$(dirname "$0")/.." || exit 1
T=$(mktemp -d); X="-swift-version 5 -Xcc -fmodule-map-file=Sources/CZstd/module.modulemap -target arm64-apple-macosx14"
for m in AgentKit FigCodec; do swiftc -emit-module -module-name $m -parse-as-library $X -emit-module-path "$T/$m.swiftmodule" Sources/$m/*.swift 2>&1 | grep "^[^ ].*error:" | grep -v "return from initializer" | sort -u & done; wait
# FigCodec once more: emitting its module doesn't look inside functions.
for m in FigCodec Tern figtool; do swiftc -typecheck $X -I "$T" Sources/$m/*.swift 2>&1 | grep "^[^ ].*error:" | sort -u & done; wait
rm -rf "$T"; echo "checked"
