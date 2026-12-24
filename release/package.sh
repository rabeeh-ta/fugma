#!/bin/zsh
# Puts a built Fugma.app into build/Fugma.dmg, the file people download: release/package.sh [path to Fugma.app]
set -eu
cd "${0:A:h}/.."
app="${1:-build/Fugma.app}"
codesign --verify --strict "$app"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
swift release/window.swift "$work"
python3 -m venv "$work/venv"
"$work/venv/bin/pip" install --quiet --disable-pip-version-check dmgbuild==1.6.7
mkdir -p build
rm -f build/Fugma.dmg
"$work/venv/bin/dmgbuild" -s release/settings.py -D app="$app" -D art="$work" Fugma build/Fugma.dmg
hdiutil verify -quiet build/Fugma.dmg
# Check the copy people get.
mkdir "$work/disk"
hdiutil attach -quiet -readonly -noautoopen -nobrowse -mountpoint "$work/disk" build/Fugma.dmg
{ codesign --verify --strict "$work/disk/Fugma.app" } always { hdiutil detach -quiet "$work/disk" }
ls -lh build/Fugma.dmg
