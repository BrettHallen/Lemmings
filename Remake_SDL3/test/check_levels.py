#!/usr/bin/env python3
"""Lemmings (1991) - SDL3 desktop remake
check_levels.py: every level as the C code builds it (tools/lemlevel) against
lemconv's (Remake_Spectrum_Next/Converter), which was checked byte for byte
against the original game: the terrain, the trigger map, the drop points,
the scroll range, the colours and the objects' start state.

Usage: python3 test/check_levels.py LEMLEVEL_BINARY [GAME_FILES]"""
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
sys.path.insert(0, str(REPO / "Remake_Spectrum_Next" / "Converter"))
sys.path.insert(0, str(REPO / "Original_IBM" / "tools"))
from lemconv import pcformats as PC, render as R, nextfiles as NX   # noqa: E402
from lemconv.source import GameSource                                # noqa: E402


def main():
    exe = sys.argv[1]
    game = sys.argv[2] if len(sys.argv) > 2 else str(REPO / "Original_IBM" / "Game_Files")
    out = Path(tempfile.mkdtemp())
    subprocess.run([exe, game, str(out)], check=True)
    src = GameSource(game)
    img = PC.unpack_exe(src.read("vgalemmi.exe"))
    order, fixed21, _ = PC.find_tables(img)
    styles = [PC.style_graphics(src, gs) for gs in range(5)]
    specials = [PC.special_picture(src, n) for n in range(4)]
    bad = 0
    for n, raw in enumerate(PC.levels_in_order(src, order)):
        lv = PC.parse_level(raw)
        st = styles[lv["style"]]
        spec_rows, spec_custom = specials[lv["special"] - 1] if lv["special"] else (None, None)
        terrain = R.terrain_map(lv, st, spec_rows)
        trig = R.trigger_map(lv, st)
        drops, nd = R.drop_points(lv)
        lo, hi = NX.scroll_range(lv, terrain, st)
        pal6 = NX.level_palette(fixed21, spec_custom or st["custom"], lv["special"])
        b = (out / f"L{n:03d}.bin").read_bytes()
        p = 0
        errs = []
        T = PC.LEVEL_W * PC.LEVEL_H
        if b[p:p + T] != bytes(terrain):
            errs.append("terrain")
        p += T
        if b[p:p + len(trig)] != bytes(trig):
            errs.append("trigger map")
        p += len(trig)
        mine = struct.unpack_from("<8h", b, p)
        p += 16
        if [tuple(mine[i:i + 2]) for i in range(0, 8, 2)] != [tuple(d) for d in drops]:
            errs.append(f"drops {mine} vs {drops}")
        v = struct.unpack_from("<4h", b, p)
        p += 8
        if (v[0], v[1], v[2]) != (nd, lo, hi):
            errs.append(f"doors/scroll {v[:3]} vs {(nd, lo, hi)}")
        for i, o in enumerate(lv["objects"]):
            t, draw, anim, frame, nfr, show = b[p + 6 * i:p + 6 * i + 6]
            d = o and st["objects"].get(o["id"])
            if not d:
                if t != 0xFF:
                    errs.append(f"object {i}: {t}, none expected")
                continue
            exp = (o["id"], o["upside_down"] | o["behind"] << 1 | o["only_on_terrain"] << 2,
                   d["anim"] & 0xFF, d["start_frame"], d["frames"])
            if (t, draw, anim, frame, nfr) != exp:
                errs.append(f"object {i}: {(t, draw, anim, frame, nfr)} vs {exp}")
        p += 6 * 32
        if b[p:p + 48] != b"".join(bytes(c) for c in pal6):
            errs.append("colours")
        if errs:
            bad += 1
            print(f"level {n}: " + "; ".join(errs[:4]))
    print(f"{120 - bad} of 120 levels built as lemconv builds them")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
