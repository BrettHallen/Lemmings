#!/bin/sh
# Lemmings (1991) - Spectrum Next asset viewer: builds build/sd/ from your own
# copy of PC Lemmings (default: ../../Original_IBM/Game_Files): the folder
# LEMVIEW, with LEMVIEW.NEX and the graphics and levels in LEM_GFX beside it,
# to copy to the SD card as it is.
#
#   ./build.sh [path/to/Game_Files]
#
# Needs Python 3 and Boriel's zxbasm assembler:  pip3 install zxbasic
set -e
cd "$(dirname "$0")"
GAME="${1:-../../Original_IBM/Game_Files}"
if [ ! -f "$GAME/vgalemmi.exe" ]; then
    echo "No PC Lemmings files in $GAME: give the folder, e.g. ./build.sh /path/to/Game_Files" >&2
    exit 1
fi
if ! command -v zxbasm >/dev/null 2>&1; then
    echo "zxbasm not found: install it with  pip3 install zxbasic" >&2
    exit 1
fi
mkdir -p build
rm -f build/sd/LEMVIEW/LEMVIEW.NEX               # (a failed build leaves none behind)
python3 tools/convert.py "$GAME" build
zxbasm --zxnext src/main.asm -o build/main.bin -M build/main.map
python3 tools/make_nex.py build/main.bin build/sd/LEMVIEW/LEMVIEW.NEX
