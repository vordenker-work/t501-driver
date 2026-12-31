#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
out="${1:-$PWD/T501-Tablet.dmg}"
if [[ -e "$out" ]]; then
    echo "Choose a new output path: $out already exists." >&2
    exit 1
fi
stage="$(mktemp -d "${TMPDIR%/}/T501.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
volume="$stage/image"
app="$volume/T501 Tablet.app"
mkdir -p "$app/Contents/MacOS"
plutil -lint Info.plist
cp Info.plist "$app/Contents/"
build=(xcrun clang -O2 -arch arm64 -mmacosx-version-min=27.0 -Wall -Werror -fobjc-arc
       -framework AppKit -framework IOKit -framework CoreGraphics Tablet.m)
"${build[@]}" Check.m -o "$stage/check"
"$stage/check"
if [[ "${PROBE:-0}" == 1 ]]; then "$stage/check" --probe; fi
"${build[@]}" App.m AreaView.m -o "$app/Contents/MacOS/T501Tablet"
codesign --sign - --timestamp=none --options runtime "$app"
codesign --verify --strict "$app"
ln -s /Applications "$volume/Applications"
cp Readme.txt "$volume/"
mkdir "$volume/Source"
cp App.m AreaView.h AreaView.m Tablet.h Tablet.m Check.m Info.plist build.sh Readme.txt "$volume/Source/"
diskutil image create from --format UDZO --volumeName "T501 Tablet 1.1" "$volume" "$out"
