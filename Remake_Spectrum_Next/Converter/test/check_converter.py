#!/usr/bin/env python3
"""Checks the converter's output.

  python3 test/check_converter.py [GAME_FILES]            checks 1 and 2, seconds
  python3 test/check_converter.py [GAME_FILES] --game     and 3, a few minutes

1. The files the viewer reads (LEMMINGS.BIN, STYLEn.BIN, SPECn.BIN, Lnnn.LVL)
   and DRIVER.BIN are byte for byte what the viewer's own tools/convert.py
   writes into LEM_GFX/.
2. Every Lnnn.MAP is put together as FORMAT.md says: its header against the
   level's own record, its palette, and its terrain at x 16-1615 against the
   viewer's buffer for the same level (the special picture, SPECn.BIN).
3. (--game, needs: pip install unicorn) The original game runs each level on
   Unicorn through Original_IBM/tools/lemsim.py, up to its first tick of play,
   one level per processor core. Then, for all 120 levels:
     * the terrain, all 1664 x 160 pixels of the game's level in video memory,
       is the .MAP's terrain;
     * the trigger map (SS:0012, 416 x 41 cells) is the .MAP's;
     * the four drop points (DS:0E98) and the number of lemmings (DS:0047)
       are the .MAP's.
   One known difference: Mayhem 29 has three pixels at x 13-15 of its top row
   that the game leaves out (a piece above the top, at x 5); x 13-15 is outside
   the game's view (x 16 on) and where lemmings turn round.
"""
import os
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
CONV = HERE.parent
REPO = CONV.parent.parent
TOOLS = REPO / "Original_IBM" / "tools"
VIEWER = REPO / "Remake_Spectrum_Next" / "Viewer"
sys.path.insert(0, str(CONV))
sys.path.insert(0, str(TOOLS))

from lemconv.convert import convert                             # noqa: E402
from lemconv import nextfiles as NX                               # noqa: E402
from lemconv.convert import folder                              # noqa: E402

PAGE = 8192
W, H = 1664, 160
KNOWN = {118: {(13, 0), (14, 0), (15, 0)}}


def map_terrain(f):
    mp = f[NX.MAP_PAGE * PAGE:]
    out = bytearray(W * H)
    for x in range(W):
        o = (x // 51) * PAGE + (x % 51) * H
        out[x::W] = mp[o:o + H]
    return out


def check_viewer(game, out, tmp):
    vout = Path(tmp) / "viewer"
    subprocess.run([sys.executable, str(VIEWER / "tools" / "convert.py"), str(game), str(vout)],
                   check=True, stdout=subprocess.DEVNULL)
    gfx = vout / "sd" / "LEMVIEW" / "LEM_GFX"
    bad = [p.name for p in sorted(gfx.iterdir())
           if (out / folder(p.name) / p.name).read_bytes() != p.read_bytes()]
    n = len(list(gfx.iterdir()))
    print(f"1. the viewer's files: {n - len(bad)} of {n} the same" + (f"; differ: {bad}" if bad else ""))
    return not bad


def check_maps(out):
    bad = 0
    for n in range(120):
        f = (out / folder(f"L{n:03d}.MAP") / f"L{n:03d}.MAP").read_bytes()
        raw = (out / folder(f"L{n:03d}.LVL") / f"L{n:03d}.LVL").read_bytes()
        problems = []
        if len(f) != (NX.MAP_PAGE + NX.MAP_PAGES) * PAGE or f[0:4] != b"LEMM" or f[5] != n:
            problems.append("header")
        if f[NX.RAW_AT:NX.RAW_AT + 2048] != raw:
            problems.append("record")
        hdr = struct.unpack_from(">16H", raw)
        if (f[8], f[10], f[11]) != (hdr[0], hdr[2], hdr[3]) or list(f[12:20]) != list(hdr[4:12]) \
                or struct.unpack_from("<HBB", f, 0x14) != (hdr[12], hdr[13], hdr[14]):
            problems.append("numbers")
        if f[0x20:0x40] != raw[0x7E0:0x800]:
            problems.append("title")
        for i in range(16):
            c = f[0x60 + 3 * i:0x63 + 3 * i]
            if f[0x40 + 2 * i:0x42 + 2 * i] != NX.next9(c):
                problems.append("palette")
                break
        if hdr[14]:
            # the special picture alone, against the viewer's buffer (no pieces drawn over it?)
            spec = (out / folder(f"SPEC{hdr[14] - 1}.BIN") / f"SPEC{hdr[14] - 1}.BIN").read_bytes()
            t = map_terrain(f)
            pieces = struct.unpack_from(">I", raw, 0x120)[0] >> 16 != 0xFFFF
            if not pieces:
                for x in range(16, 1616):
                    X = x - 16
                    o = (X // 51) * PAGE + (X % 51) * H
                    if bytes(t[x::W]) != spec[o:o + H]:
                        problems.append(f"special picture at x {x}")
                        break
        if problems:
            bad += 1
            print(f"   L{n:03d}.MAP: {', '.join(problems)}")
    print(f"2. the .MAP files: {120 - bad} of 120 as they should be")
    return not bad


def _init(game):
    import dos_trace
    dos_trace.GAME = game


def _from_game(n):
    from lemsim import Sim, start_level, trigger_map
    s = Sim('-v -a', keys=[0x0d])
    start_level(s, n)
    buf = bytearray()
    for row in range(H):
        buf += bytes(s.vga.pixel_row(0x4A40 + row * 0xD0, 0xD0))
    ds = bytes(s.u.mem_read(s.ds_base, 0x1000))
    return n, bytes(buf), trigger_map(s), struct.unpack_from("<8h", ds, 0x0E98), ds[0x47]


def check_game(game, out):
    from multiprocessing import Pool
    bad = 0
    with Pool(os.cpu_count(), initializer=_init, initargs=(str(Path(game).resolve()),)) as pool:
        for n, terr, trig, drops, lems in pool.imap_unordered(_from_game, range(120)):
            f = (out / folder(f"L{n:03d}.MAP") / f"L{n:03d}.MAP").read_bytes()
            mine = map_terrain(f)
            px = {(i % W, i // W) for i in range(W * H) if mine[i] != terr[i]}
            problems = []
            if px - KNOWN.get(n, set()):
                problems.append(f"terrain: {len(px)} pixels")
            t0 = NX.TRIG_PAGE * PAGE
            if f[t0:t0 + len(trig)] != trig:
                problems.append("trigger map")
            if struct.unpack_from("<8h", f, 0x90) != drops:
                problems.append("drop points")
            if f[9] != lems:
                problems.append("lemmings")
            if problems:
                bad += 1
                print(f"   level {n}: {', '.join(problems)}")
            print(".", end="", flush=True)
    print(f"\n3. against the game: {120 - bad} of 120 levels the same")
    return not bad


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    game = Path(args[0]) if args else REPO / "Original_IBM" / "Game_Files"
    ok = True
    with tempfile.TemporaryDirectory() as tmp:
        out = Path(tmp) / "LEMMINGS"
        convert(str(game), str(out), log=lambda s: None)
        if (VIEWER / "tools" / "convert.py").is_file():
            ok &= check_viewer(game, out, tmp)
        ok &= check_maps(out)
        if "--game" in sys.argv:
            ok &= check_game(game, out)
    print("all good" if ok else "FAILED")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
