#!/usr/bin/env python3
"""Lemmings (1991) - SDL3 desktop remake
lockstep.py: the C game against the original's, tick for tick.

The original (vgalemmi.exe) plays each level on Unicorn through
Original_IBM/tools/lemsim.py, with nobody touching anything, exactly as the
Next engine's check does (its reference() is used as it is, and its ticks are
kept in build/ref/, because lemsim is slow). The C game plays the same level
from the same files with no window (tools/lemrun). After every tick these must
be the same: every lemming's record (position, the frame's offsets, the state,
the animation, frame and frames each way, the fall distance, the flags, the
floater flag, gone, the direction, and the trigger cells under and ahead),
the numbers released, out and saved, and every object's state and frame.

With --play, the Next's scripted player takes the same actions in both every
few ticks: it clicks a skill on the panel and then a lemming, through all 8
skills in turn, pauses and goes on again at tick 300 and nukes at tick 900.
The C game is given the original's mouse at the same tick (and its scroll),
and the skill counts, the release rate, the selected skill, pause, the nuke
and the sounds asked for are compared too, and every 10 ticks the whole
terrain and the trigger map.

Usage: python3 test/lockstep.py LEMRUN [LEVELS] [--ticks N] [--game DIR] [-j N] [--play]
  LEVELS: e.g. 0-119 (the default), 0,5,7, or 30-59"""
import argparse
import os
import struct
import subprocess
import sys
import tempfile
import time
from multiprocessing import Pool
from pathlib import Path

HERE = Path(__file__).resolve().parent
REMAKE = HERE.parent
REPO = REMAKE.parent
sys.path.insert(0, str(REPO / "Remake_Spectrum_Next" / "Engine" / "test"))
import lockstep as NL               # noqa: E402  (the Next engine's check)

NL.BUILD = REMAKE / "build"
REC = 3 + 80 * 45 + 32 * 3 + 14
TERR = 160 * 208


def check_level(args):
    try:
        return _check(*args)
    except Exception:
        import traceback
        return args[1], "FAILED", 0, [traceback.format_exc(limit=3)], 0


def _check(lemrun, level, ticks, game, play):
    t0 = time.time()
    ref = NL.reference(level, ticks, game, play)
    with tempfile.NamedTemporaryFile(suffix=".bin", delete=False) as f:
        path = f.name
    cmd = [lemrun, game, str(level), str(len(ref) - 1), path]
    if play:
        script = b"".join(struct.pack("<hhhB", ref[t - 1][5]["scroll"] if t else 0, *ref[t][5]["m"])
                          for t in range(len(ref)))
        Path(path + ".in").write_bytes(script)
        cmd.append(path + ".in")
    subprocess.run(cmd, check=True)
    data = Path(path).read_bytes()
    os.unlink(path)
    if play:
        os.unlink(path + ".in")
    ticks_mine, p = [], 0
    while p < len(data):
        t = len(ticks_mine)
        rec = data[p:p + REC]
        p += REC
        extra = None
        if t % 10 == 0:
            extra = (data[p:p + TERR], data[p + TERR:p + TERR + NL.TRIG_LEN])
            p += TERR + NL.TRIG_LEN
        ticks_mine.append((rec, extra))
    errors = []
    n = len(ticks_mine)
    for t in range(len(ref)):
        if t >= n:
            errors.append(f"tick {t}: the C game's level ended at tick {n - 1}")
            break
        m, extra = ticks_mine[t]
        if play:
            errors += compare_play(level, t, ref[t][5], m, extra)
        released, out, saved, recs, objs = ref[t][:5]
        if tuple(m[:3]) != (released, out, saved):
            errors.append(f"tick {t}: released/out/saved {tuple(m[:3])}, the original {(released, out, saved)}")
        for i, raw in enumerate(recs):
            a = NL.fields(raw)
            b = NL.fields(m[3 + 45 * i:3 + 45 * (i + 1)])
            if NL.ANIMS.get(a["anim"], -1) != b["anim"]:
                errors.append(f"tick {t} lemming {i}: animation {b['anim']}, the original's {a['anim']:04X}h")
            for k in NL.FIELDS:
                if k == "ahead" and a["y"] < 24:
                    continue                    # (the original reads before its map there)
                if a[k] != b[k]:
                    errors.append(f"tick {t} lemming {i}: {k} {b[k]}, the original {a[k]} "
                                  f"(at {a['x']},{a['y']} state {a['state']:04X})")
        for i in range(32):
            o = 3 + 80 * 45 + 3 * i
            if m[o] == 0xFF:
                continue
            if (m[o + 1], m[o + 2]) != (objs[i][0], objs[i][2]):
                errors.append(f"tick {t} object {i}: state {m[o + 1]:02X} frame {m[o + 2]}, "
                              f"the original {objs[i][0]:02X} {objs[i][2]}")
        if errors:
            break
    if errors and play:
        errors.append(f"(the mouse at tick {t}: {ref[t][5]['m']})")
    return level, "ok" if not errors else "DIFFERS", len(ref) - 1, errors[:6], time.time() - t0


# Known: the original leaves out three pixels at x 13-15 of MAYHEM 29's top row (a piece
# above the level's top, left of the view), which lemconv and this game draw. See the
# converter's FORMAT.md. Ignored here: (level, byte of the 1-bit terrain, its bits).
KNOWN_TERR = {118: {1: 0x07}}


def compare_play(level, t, more, m, extra):
    o = 3 + 80 * 45 + 32 * 3
    mine = {"skills": list(m[o:o + 8]), "rr": m[o + 8], "sel": m[o + 9], "paused": m[o + 10],
            "nuke": m[o + 11], "eff": m[o + 12], "tune": m[o + 13]}
    errs = []
    for k, v in mine.items():
        if k in more and more[k] != v:
            errs.append(f"tick {t}: {k} {v}, the original {more[k]}")
    if "terr" in more and extra:
        terr, trig = extra
        for i, bits in KNOWN_TERR.get(level, {}).items():
            terr = terr[:i] + bytes([terr[i] & ~bits | more["terr"][i] & bits]) + terr[i + 1:]
        if terr != more["terr"]:
            d = next(i for i in range(TERR) if terr[i] != more["terr"][i])
            errs.append(f"tick {t}: the terrain differs, e.g. at x {8 * (d % 208)}-{8 * (d % 208) + 7} row {d // 208}")
        if trig != more["trig"]:
            d = [i for i in range(NL.TRIG_LEN) if trig[i] != more["trig"][i]]
            i = d[0]
            errs.append(f"tick {t}: the trigger map differs in {len(d)} cells, e.g. x {4 * (i % 0x1A0)} "
                        f"y {4 * (i // 0x1A0)}: {trig[i]}, the original {more['trig'][i]}")
    return errs


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("lemrun")
    ap.add_argument("levels", nargs="?", default="0-119", type=NL.levels_arg)
    ap.add_argument("--ticks", type=int, default=1500)
    ap.add_argument("--game", default=str(REPO / "Original_IBM" / "Game_Files"))
    ap.add_argument("-j", type=int, default=os.cpu_count())
    ap.add_argument("--play", action="store_true", help="with the scripted player (skills, pause, nuke)")
    a = ap.parse_args()
    lemrun = str(Path(a.lemrun).resolve())
    jobs = [(lemrun, lv, a.ticks, a.game, a.play) for lv in a.levels]
    bad = 0
    with Pool(a.j) as pool:
        for level, status, n, errors, secs in pool.imap_unordered(check_level, jobs):
            print(f"level {level:3d}: {status} ({n} ticks, {secs:.0f}s)", flush=True)
            for e in errors:
                print("    " + e)
            bad += status != "ok"
    print(f"{len(jobs) - bad} of {len(jobs)} levels the same as the original")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
