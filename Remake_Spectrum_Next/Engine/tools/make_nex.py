#!/usr/bin/env python3
"""
Lemmings (1991) - Spectrum Next engine
Dec 2026 using Claude Opus 5.5
"Guided" by Brett Hallen
Original game by DMA Design (Psygnosis)

make_nex.py: packs the assembled engine into a .nex file (the Next's own
program format, V1.2), which NextZXOS's browser runs and emulators load
directly. It holds the program only: the game comes from the player's own
files, converted by lemconv, read from the SD card.

  CODE.BIN    the program, assembled with its map (CODE.MAP) beside it: 4000h-7FFFh
              is the overlay (the menus, the preview, the results), which goes
              in pages 6 and 7 (bank 3) and runs with them in slots 2-3; then
              the program at 8000h-DFFFh, pages 4, 5 and 0 (bank 2 and the lower
              half of bank 0, where the .nex loader puts them)
  (also writes the tables the program is assembled with: make_nex.py --tables OUT.ASM)

Usage: python3 make_nex.py CODE.BIN OUT.NEX
       python3 make_nex.py --tables OUT.ASM
"""
import struct
import sys
from pathlib import Path

ORG = 0x8000
OV_ORG, OV_BANK = 0x4000, 3                         # the overlay: 4000h-7FFFh, bank 3
PAGE = 8192
BANK = 16384
ORDER = [5, 2, 0, 1, 3, 4] + list(range(6, 112))   # the order banks are stored in
CODE_PAGES = [4, 5, 0]                              # 8000h, A000h, C000h


def tables(out):
    here = Path(__file__).resolve().parent
    sys.path.insert(0, str(here.parent.parent / "Viewer" / "tools"))
    import convert                                  # the viewer's: the timer's steps (no game data)
    Path(out).write_text(convert.tables_asm())     # (pal_6to3: the fades' too)
    print(f"{out}: the timer's and the colours' tables")


def main():
    if len(sys.argv) == 3 and sys.argv[1] == "--tables":
        return tables(sys.argv[2])
    if len(sys.argv) != 3:
        raise SystemExit("usage: make_nex.py CODE.BIN OUT.NEX")
    code = Path(sys.argv[1]).read_bytes()
    labels = {}                                 # (where zxbasm's image starts: from its map, by where it ends)
    for line in Path(sys.argv[1]).with_suffix(".map").read_text().splitlines():
        if ":" in line:
            a, n = line.split(":", 1)
            labels[n.strip().lstrip(".")] = int(a, 16)
    base = labels["vectors_end"] - len(code)
    code = bytes(base) + code if base > 0 else code[-base:]
    overlay, code = code[OV_ORG:ORG], code[ORG:]
    if ORG + len(code) > 0xE000:
        raise SystemExit(f"the program reaches {ORG + len(code):04X}h: past its pages")
    mem = code.ljust(len(CODE_PAGES) * PAGE, b"\0")
    pages = {p: mem[k * PAGE:(k + 1) * PAGE] for k, p in enumerate(CODE_PAGES)}
    banks = {OV_BANK: bytearray(overlay.ljust(BANK, b"\0"))}
    for p, d in pages.items():
        b = banks.setdefault(p // 2, bytearray(BANK))
        b[(p & 1) * PAGE:(p & 1) * PAGE + PAGE] = d

    h = bytearray(512)
    h[0:4] = b"Next"
    h[4:8] = b"V1.2"
    h[8] = 0                                    # 768K is enough
    h[9] = len(banks)
    h[10] = 0                                   # no loading screen
    h[11] = 0                                   # black border
    struct.pack_into("<HH", h, 12, 0xDE00, ORG)  # SP (the program sets its own), PC
    for b in banks:
        h[18 + b] = 1
    h[134] = 0                                  # reset the Next registers
    h[135:138] = bytes([3, 1, 5])               # core 3.1.5 or later (Layer 2 320x256, the CTC)
    h[139] = 0                                  # bank 0 at C000h
    out = bytearray(h)
    for b in ORDER:
        if b in banks:
            out += banks[b]
    Path(sys.argv[2]).write_bytes(out)
    used = len(overlay.rstrip(b"\0"))
    print(f"{sys.argv[2]}: {len(out)} bytes, program {len(code)} bytes at {ORG:04X}h, "
          f"overlay {used} bytes at {OV_ORG:04X}h")


if __name__ == "__main__":
    main()
