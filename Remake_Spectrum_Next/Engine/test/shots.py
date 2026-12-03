#!/usr/bin/env python3
"""
Lemmings (1991) - Spectrum Next engine
Dec 2026 using Claude Opus 5.5
"Guided" by Brett Hallen

shots.py: the engine running in the Next's model (nextmodel.py), its screen
saved as PNGs in build/shots: a few levels played for a while in real time,
the cursor moved by the keys to scroll.

Usage: python3 test/shots.py   (after test/lockstep.py has made build/sd/LEMMINGS)
"""
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from nextmodel import started  # noqa: E402

BUILD = HERE.parent / "build"
OUT = BUILD / "shots"


def play(level, seconds, name, keys=(), key_secs=0.0):
    nx, L = started(BUILD, BUILD / "sd" / "LEMMINGS", level)
    nx.run(seconds)
    if keys:
        nx.keys = set(keys)
        nx.run(key_secs)
        nx.keys = set()
        nx.run(0.5)
    nx.shot(OUT / f"{name}.png")
    print(f"{name}: tick {nx.m.memory[L['tick']]}, out {nx.m.memory[L['lems_out']]}, "
          f"saved {nx.m.memory[L['saved']]}, scroll {nx.word('scroll')}")


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    play(0, 6, "1_fun1_start")
    play(0, 30, "2_fun1_walking")
    play(0, 20, "3_fun1_scrolled_left", ["O"], 3.0)
    play(1, 30, "4_fun2_exiting")
    play(64, 25, "5_taxing5_fire")
    play(95, 12, "6_mayhem6_scrolled", ["P", "SYM"], 4.0)


if __name__ == "__main__":
    main()
