#!/usr/bin/env python3
"""
Lemmings (1991) - Spectrum Next engine
Dec 2026 using Claude Opus 5.5
"Guided" by Brett Hallen

play_shots.py: the engine played with the keys in the Next's model, in real
time: a skill chosen with its number key, the cursor put on a lemming, fire
pressed; the screen saved in build/shots after each.

Usage: python3 test/play_shots.py   (after test/lockstep.py has made build/sd/LEMMINGS)
"""
from pathlib import Path
import struct
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from nextmodel import started  # noqa: E402

BUILD = HERE.parent / "build"
OUT = BUILD / "shots"
LREC = 0x2D


def lemming(nx, L, i):
    x, y = struct.unpack_from("<hh", bytes(nx.m.memory[L["lem_tab"] + LREC * i:L["lem_tab"] + LREC * i + 4]))
    return x, y


def give(nx, L, i, key):
    """skill `key` (1-8) to lemming i: the cursor put on it, fire pressed"""
    nx.press(key)
    x, y = lemming(nx, L, i)
    cx = x - 6 - nx.word("scroll") + 16 - 8
    m = nx.m.memory
    m[L["cur_x"]], m[L["cur_x"] + 1] = cx & 0xFF, (cx >> 8) & 0xFF
    m[L["cur_y"]] = y - 13 - 8 + 28
    nx.press("M")


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    nx, L = started(BUILD, BUILD / "sd" / "LEMMINGS", 0)
    m = nx.m.memory
    for i in range(8):                  # (every skill, for the pictures: the level has only diggers)
        m[L["skills"] + i] = 20
    nx.run(9)
    give(nx, L, 0, "5")                 # a builder
    nx.run(4)
    nx.shot(OUT / "m2_1_builder.png")
    give(nx, L, 1, "8")                 # a digger
    nx.run(3)
    nx.shot(OUT / "m2_2_digger.png")
    give(nx, L, 2, "7")                 # a miner
    nx.run(3)
    give(nx, L, 3, "4")                 # a blocker
    nx.run(2)
    nx.shot(OUT / "m2_3_miner_blocker.png")
    give(nx, L, 1, "3")                 # a bomber
    nx.run(5.2)
    nx.shot(OUT / "m2_4_bomber.png")
    nx.run(0.5)
    nx.shot(OUT / "m2_5_explosion.png")
    nx.press("H")
    nx.shot(OUT / "m2_6_paused.png")
    print("paused", m[L["paused"]], "skills", list(m[L["skills"]:L["skills"] + 8]))


if __name__ == "__main__":
    main()
