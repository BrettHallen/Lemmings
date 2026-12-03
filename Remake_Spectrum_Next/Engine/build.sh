#!/bin/sh
# Lemmings (1991) - Spectrum Next engine: builds build/LEMMINGS.NEX.
#
#   ./build.sh
#
# Put LEMMINGS.NEX in the LEMMINGS folder that lemconv (../Converter) wrote
# from your copy of PC Lemmings, at the top of the SD card (/LEMMINGS/LEMMINGS.NEX,
# with GFX/, LEVELS/ and MUSIC/ beside it).
# Needs Python 3 and Boriel's zxbasm assembler:  pip3 install zxbasic
set -e
cd "$(dirname "$0")"
if ! command -v zxbasm >/dev/null 2>&1; then
    echo "zxbasm not found: install it with  pip3 install zxbasic" >&2
    exit 1
fi
mkdir -p build
rm -f build/LEMMINGS.NEX
python3 tools/make_nex.py --tables build/tables.asm
zxbasm --zxnext src/main.asm -o build/main.bin -M build/main.map
python3 tools/make_nex.py build/main.bin build/LEMMINGS.NEX
if [ -d build/sd/LEMMINGS ]; then                 # (the test's converted files: the SD card's folder)
    cp build/LEMMINGS.NEX build/sd/LEMMINGS/
fi
