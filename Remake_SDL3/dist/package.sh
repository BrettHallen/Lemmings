#!/usr/bin/env bash
# Packs a build of the game for players: the program, README.txt, NOTICE.txt
# and the licences (LICENSES/), into OUT/lemmings-sdl3-<os>.(zip|tar.gz).
#   dist/package.sh BUILD_DIR OUT_DIR macos|windows|linux
# Nothing from the game goes in: there is none in the build.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/.." && pwd)
build=$(cd "$1" && pwd)
mkdir -p "$2"
out=$(cd "$2" && pwd)
os=$3
stage=$(mktemp -d)/Lemmings
mkdir -p "$stage/LICENSES"
cp "$here/README.txt" "$here/NOTICE.txt" "$stage/"
[ -f "$root/../LICENSE" ] && cp "$root/../LICENSE" "$stage/LICENSE.txt"
cp "$root/third_party/nuked-opl3/LICENSE" "$stage/LICENSES/LGPL-2.1.txt"
sdl=$(find "$build" -path '*sdl3-src/LICENSE.txt' | head -1)
[ -n "$sdl" ] || sdl=${SDL_LICENSE:-}
[ -f "$sdl" ] || { echo "no SDL licence found (SDL_LICENSE=...)"; exit 1; }
cp "$sdl" "$stage/LICENSES/SDL3-zlib.txt"
case $os in
macos)
    cp -R "$build/lemmings.app" "$stage/Lemmings.app"
    codesign --force --deep -s - "$stage/Lemmings.app"
    (cd "$stage/.." && ditto -c -k --keepParent Lemmings "$out/lemmings-sdl3-macos.zip") ;;
windows)
    exe=$(find "$build" -name lemmings.exe | head -1)
    cp "$exe" "$stage/"
    (cd "$stage/.." && 7z a -tzip "$out/lemmings-sdl3-windows.zip" Lemmings > /dev/null) ;;
linux)
    cp "$build/lemmings" "$stage/"
    strip "$stage/lemmings"
    (cd "$stage/.." && tar -czf "$out/lemmings-sdl3-linux.tar.gz" Lemmings) ;;
*)  echo "macos, windows or linux"; exit 2 ;;
esac
rm -rf "$(dirname "$stage")"
ls -l "$out"
