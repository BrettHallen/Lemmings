#!/usr/bin/env python3
"""
Lemmings (1991) - Spectrum Next engine
Dec 2026 using Claude Opus 5.5
"Guided" by Brett Hallen

menu_shots.py: the menus in the Next's model (nextmodel.py), from the start:
the menu, a rating up and the sound option, an access code typed in (the
one the results give for the level asked for), the input type, the level's
preview, and on into the level. Each screen is saved as a PNG in
build/shots/menu_*.png, and what was checked is printed.

Usage: python3 test/menu_shots.py [level]
       (after test/lockstep.py has made build/sd/LEMMINGS)
"""
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from nextmodel import booted, started  # noqa: E402
from run_nex import CURSOR  # noqa: E402

BUILD = HERE.parent / "build"
SD = BUILD / "sd" / "LEMMINGS"
OUT = BUILD / "shots"


def until(nx, L, label, seconds=30):
    nx.stop(L[label])
    nx.run(seconds)
    ok = nx.m.pc == L[label]
    nx.stop_at = None
    nx.m.clear_breakpoint(L[label])
    assert ok, f"didn't get to {label}"
    nx.run(0.1)                                 # (a key held as a screen starts waits to be let go)


def key(nx, *names, after=0.6):
    """keys held a tenth of a second (outside a level nx.press would wait for
    the level's ticks)"""
    keys = set()
    for n in names:
        keys |= set(CURSOR.get(n, (n,)))
    nx.keys = keys
    nx.run(0.1)
    nx.keys = set()
    nx.run(after)


def code_for(level):
    """the access code the results screen gives on the way to `level` (the level
    before passed with everyone saved)"""
    nx, L = started(BUILD, SD, level - 1)
    nx.run(1.0)
    mem = nx.m.memory
    mem[L["saved"]] = mem[L["total"]]
    mem[L["over"]] = 0xFF
    until(nx, L, "rs_wait", 30)
    page = bytes(nx.page(38)) + bytes(nx.page(39))
    at = page[4 + 2 * 29] | page[5 + 2 * 29] << 8
    return page[at:at + 10].decode("latin-1")


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    level = int(sys.argv[1]) if len(sys.argv) > 1 else 37
    code = code_for(level)
    print(f"the code for level {level}: {code}")

    nx, L = booted(BUILD, SD)
    mem = nx.m.memory
    until(nx, L, "smm_loop", 30)
    nx.run(2.0)
    nx.shot(OUT / "menu_1_menu.png")
    key(nx, "UP")
    key(nx, "3")
    nx.shot(OUT / "menu_2_rating_sound.png")
    print(f"up: menu level {mem[L['menu_level']]} (30); 3: sound option {mem[L['snd_opt']]} (0: off)")
    key(nx, "3")
    key(nx, "3")
    key(nx, "2", after=1.0)
    for c in code:
        key(nx, c, after=0.1)
    nx.shot(OUT / "menu_3_code.png")
    key(nx, "ENTER", after=0.3)
    nx.shot(OUT / "menu_4_code_ok.png")
    print(f"code {code}: menu level {mem[L['menu_level']]} ({level})")
    until(nx, L, "smm_loop", 30)
    key(nx, "4", after=1.0)
    nx.shot(OUT / "menu_5_input.png")
    key(nx, "2")
    until(nx, L, "smm_loop", 30)
    print(f"input type {mem[L['in_type']]} (1: joystick)")
    key(nx, "1", after=2.0)
    nx.shot(OUT / "menu_6_preview.png")
    key(nx, "SPACE")
    until(nx, L, "main_loop", 30)
    nx.run(1.0)
    nx.shot(OUT / "menu_7_level.png")
    print(f"playing level {mem[L['level']]} ({level})")


if __name__ == "__main__":
    main()
