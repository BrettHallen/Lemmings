#!/usr/bin/env python3
"""The C port of the game's sound drivers (src/core/sound.c) against the
drivers themselves: ADLIB.DAT and TANDYSND.DAT run on an 8086 emulator
(Unicorn) by Original_IBM/tools/extract_music.py, the way the game calls them.
Both get the same INT 61h calls; after every call, what each wrote to its chip
must be the same, write for write.

The calls: every tune for a while, with effects asked for along the way (as
the game asks, the last one in a frame winning), tunes changed and stopped
part way, and every effect on its own.

Usage: python3 test/sound_check.py build/lemsnd [--game DIR] [--ticks N]
Needs: pip3 install unicorn
"""
import argparse, os, random, struct, subprocess, sys, tempfile
from pathlib import Path

REMAKE = Path(__file__).resolve().parent.parent
REPO = REMAKE.parent
sys.path.insert(0, str(REPO / "Original_IBM" / "tools"))
import extract_music as EM      # noqa: E402
import lemdat                   # noqa: E402


def script(seed, ticks):
    """(AH, AL) calls: each tune with effects on the way, then changes and stops"""
    rnd = random.Random(seed)
    calls = [(2, 0)]
    for tune in range(1, 22):
        calls += [(2, 0), (3, tune), (0, 0)]
        for t in range(ticks):
            if rnd.random() < 0.04:
                calls.append((4, rnd.randint(1, 18)))
            calls.append((0, 0))
    for e in range(1, 19):                          # each effect alone
        calls += [(2, 0), (4, e)] + [(0, 0)] * 300
    for _ in range(40):                             # tunes changed, stopped, effects at once
        k = rnd.random()
        if k < 0.3:
            calls.append((3, rnd.randint(1, 21)))
        elif k < 0.4:
            calls.append((2, 0))
        elif k < 0.45:
            calls.append((3, 22))
        calls += [(4, rnd.randint(1, 18))] * (rnd.random() < 0.5)
        calls += [(0, 0)] * rnd.randint(1, 400)
    return calls


def original(blob, chip, calls):
    drv = EM.Driver(blob, chip)
    out = []
    for ah, al in calls:
        drv.writes = []
        drv.call(ah, al)
        out.append([(0, w[0]) if chip != "opl2" else w for w in drv.writes])
    return out


def mine(lemsnd, game, name, calls):
    with tempfile.TemporaryDirectory() as td:
        s, o = Path(td) / "in", Path(td) / "out"
        s.write_bytes(b"".join(bytes(c) for c in calls))
        subprocess.run([lemsnd, game, name, str(s), str(o)], check=True)
        data = o.read_bytes()
    out, p = [], 0
    for _ in calls:
        n, = struct.unpack_from("<H", data, p)
        p += 2
        out.append([(data[p + 2 * i], data[p + 2 * i + 1]) for i in range(n)])
        p += 2 * n
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("lemsnd")
    ap.add_argument("--game", default=str(REPO / "Original_IBM" / "Game_Files"))
    ap.add_argument("--ticks", type=int, default=3000)
    a = ap.parse_args()
    bad = 0
    for name, fname, chip in (("adlib", "adlib.dat", "opl2"), ("tandy", "tandysnd.dat", "sn76496")):
        path = next((Path(a.game) / f for f in os.listdir(a.game) if f.lower() == fname), None)
        if not path:
            print(f"{name}: no {fname}, skipped")
            continue
        blob = lemdat.load(str(path))[0]
        calls = script(1991, a.ticks)
        ref = original(blob, chip, calls)
        got = mine(a.lemsnd, a.game, name, calls)
        diff = next((i for i in range(len(calls)) if ref[i] != got[i]), None)
        nw = sum(len(r) for r in ref)
        if diff is None:
            print(f"{name}: the same ({len(calls)} calls, {nw} writes)")
            continue
        bad += 1
        ticks = sum(1 for c in calls[:diff] if c[0] == 0)
        print(f"{name}: DIFFERS at call {diff} {calls[diff]} (after {ticks} ticks)")
        print(f"   the original: {[f'{r:02X}={v:02X}' for r, v in ref[diff]][:24]}")
        print(f"   the port:     {[f'{r:02X}={v:02X}' for r, v in got[diff]][:24]}")
        print(f"   the calls before: {calls[max(0, diff - 8):diff]}")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
