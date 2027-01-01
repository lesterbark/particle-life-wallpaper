#!/bin/bash
# Builds build/Particle Wallpaper.app and a zip of it. Needs only Apple's command line tools (xcode-select --install).
# ./build.sh test   also builds and runs the checks
set -euo pipefail
cd "$(dirname "$0")"
out=../build/mac; rm -rf "$out"; mkdir -p "$out/o"
target=arm64-apple-macos14.0
clang -target $target -O3 -ffast-math -Wall -Wextra -c sim.c -o "$out/o/sim.o"

bundle() {      # bundle <app> <more swiftc options>
    local app=$1; shift
    mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
    cp Info.plist "$app/Contents/"; cp shaders.metal "$app/Contents/Resources/"
    cp ../src/settings.ini "$app/Contents/Resources/default.ini"
    cp "$out/o/icon.icns" "$app/Contents/Resources/"
    swiftc -target $target -swift-version 5 -O -import-objc-header sim.h "$@" ./*.swift "$out/o/sim.o" -o "$app/Contents/MacOS/Particle Wallpaper"
    codesign --force --sign - "$app"            # not notarized, but Apple chips run nothing without a signature
    codesign --verify --strict "$app"
}
set="$out/o/icon.iconset"; mkdir -p "$set"
for s in 16 32 128 256; do
    sips -z $s $s icon.png --out "$set/icon_${s}x$s.png" >/dev/null
    sips -z $((s * 2)) $((s * 2)) icon.png --out "$set/icon_${s}x$s@2x.png" >/dev/null
done
iconutil -c icns "$set" -o "$out/o/icon.icns"

bundle "$out/Particle Wallpaper.app"
ditto -c -k --keepParent "$out/Particle Wallpaper.app" "$out/Particle-Wallpaper-Mac.zip"
if [ "${1:-}" = test ]; then
    clang -target $target -O3 -ffast-math -dynamiclib sim.c -o "$out/sim.dylib"
    bundle "$out/test.app" -D TESTING
    mkdir -p "$out/shots"; exe="$(cd "$out" && pwd)/test.app/Contents/MacOS/Particle Wallpaper"
    (cd "$out/shots" && "$exe")
fi
