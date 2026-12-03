#!/usr/bin/env python3
"""
Lemmings (1991) - Spectrum Next engine
Dec 2026 using Claude Opus 5.5
"Guided" by Brett Hallen

results_shots.py: the results screen in the Next's model (nextmodel.py): a
level ended with so many saved, the screen saved as a PNG in build/shots and
its access code printed, then fire pressed twice (the results, the next level's
preview) and the level played next printed.

Usage: python3 test/results_shots.py [level saved [time_left]] ...
       (after test/lockstep.py has made build/sd/LEMMINGS)
"""
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from nextmodel import started  # noqa: E402

BUILD = HERE.parent / "build"
OUT = BUILD / "shots"


def result(level, saved, time_left=0, name=None):
    nx, L = started(BUILD, BUILD / "sd" / "LEMMINGS", level)
    nx.run(1.0)
    mem = nx.m.memory
    mem[L["saved"]] = saved
    mem[L["clock"]] = time_left
    mem[L["clock"] + 1] = 0
    mem[L["over"]] = 0xFF
    nx.stop(L["rs_wait"])
    nx.run(30)
    assert nx.m.pc == L["rs_wait"], "no results screen"
    nx.stop_at = None
    nx.m.clear_breakpoint(L["rs_wait"])
    page = bytes(nx.page(38)) + bytes(nx.page(39))
    code_at = page[4 + 2 * 29] | page[5 + 2 * 29] << 8
    code = page[code_at:code_at + 10].decode("latin-1")
    name = name or f"results_L{level:03d}_{saved}"
    nx.shot(OUT / f"{name}.png", scale=2)
    for after in (2.0, 0.5):                    # (the results, then the next level's preview)
        nx.keys = {"SPACE"}
        nx.run(0.1)
        nx.keys = set()
        nx.run(after)
    nx.stop(L["main_loop"])
    nx.run(30)
    nx.stop_at = None
    nx.m.clear_breakpoint(L["main_loop"])
    nx.run(4.0)
    nx.shot(OUT / f"{name}_after.png")
    print(f"{name}: level {level}, saved {saved} of {mem[L['total']]} "
          f"(needed {mem[L['to_save']]}): code {code}, next level {mem[L['level']]}")
    return code, mem[L["level"]]


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    a = [int(v) for v in sys.argv[1:]]
    if not a:
        a = [0, 8]
    for i in range(0, len(a), 2):
        result(a[i], a[i + 1])


if __name__ == "__main__":
    main()
