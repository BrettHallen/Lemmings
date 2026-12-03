#!/usr/bin/env python3
"""
Lemmings (1991) - Spectrum Next engine
Dec 2026 using Claude Opus 5.5
"Guided" by Brett Hallen

lockstep.py: the engine's game against the original's, tick for tick.

The original game (vgalemmi.exe) plays each level on Unicorn, through
Original_IBM/tools/lemsim.py, with nobody touching anything; the engine
(build/LEMMINGS.NEX, on the Next's model in nextmodel.py) plays the same
level from lemconv's files. After every tick these must be the same:
  - every lemming's record: x, y, the frame's offsets, the state bits, the
    animation (the original's pointer, the engine's first item: one to one),
    the frame and frames each way, the fall distance, the flags, the
    floater flag, gone, the direction, the bomb and bricks, and the trigger
    cells under it and ahead of it;
  - how many are out, released and saved;
  - each object's animation state and frame (the traps).
The original's ticks are kept in build/ref/ (made once: lemsim is slow).

Usage: python3 test/lockstep.py [LEVELS] [--ticks N] [--game GAME_FILES] [-j N]
  LEVELS: e.g. 0-119 (the default), 0,5,7, or 30-59
"""
import argparse
import os
import pickle
import struct
import sys
import time
from multiprocessing import Pool
from pathlib import Path

HERE = Path(__file__).resolve().parent
ENGINE = HERE.parent
BUILD = ENGINE / "build"
ORIG_TOOLS = ENGINE.parent.parent / "Original_IBM" / "tools"
CONVERTER = ENGINE.parent / "Converter"

LREC = 0x2D
FIELDS = {"x": (0, "<h"), "y": (2, "<h"), "ox": (4, "<h"), "oy": (6, "<h"), "state": (8, "<H"),
          "bomb": (0x20, "B"), "bricks": (0x21, "B"), "fall": (0x23, "B"), "flags": (0x24, "B"),
          "floater": (0x25, "B"), "gone": (0x26, "B"), "dir": (0x27, "b"), "frame": (0x28, "B"),
          "nfr": (0x29, "B"), "2A": (0x2A, "B"), "under": (0x2C, "B"), "ahead": (0x2B, "B")}
# the original's animation pointer (+0Ch) -> the engine's first item
ANIMS = {0x0000: 0, 0x0A42: 226, 0x039A: 34, 0x0BAA: 234, 0x0C2A: 250, 0x0EFA: 266, 0x03E2: 50, 0x0F21: 274,
         0x032A: 18, 0x06B2: 66, 0x06FA: 82, 0x07CA: 114, 0x090A: 178, 0x0F9B: 288, 0x126B: 304,
         0x153B: 320, 0x180B: 336}
SKILL_VARS = (0x6A, 0x6D, 0x70, 0x73, 0x76, 0x79, 0x7C, 0x7F)
PARK = (300, 190, 0)                            # the cursor on the panel, past its buttons
EVERY = 10                                      # the terrain and trigger map compared every 10 ticks
TRIG_LEN = 0x1A0 * 41


def player(s, lemsim):
    """the scripted player: a generator, sent nothing, giving the mouse
    (x, y, buttons) for each tick from the original's state then. Every 24
    ticks it picks the next skill on the panel and clicks a lemming on the
    screen with it; it pauses for a while at 300 and nukes at 900."""
    order = (2, 3, 5, 6, 7, 8, 9, 4, 3, 2)       # climber floater builder basher miner digger blocker bomber ...
    t, n, pick = 0, 0, 0
    while True:
        if t == 300 or t == 340:                # pause, then go on
            yield (176, 190, 1); yield (176, 190, 0); t += 2
            continue
        if t == 900:                            # the nuke: a double click
            for b in (1, 0, 1, 0):
                yield (192, 190, b)
            t += 4
            continue
        if t >= 40 and t % 24 == 0 and t < 1200 and not 300 <= t < 344:
            sk = order[n % len(order)]
            n += 1
            yield (16 * sk + 16, 190, 1); yield (16 * sk + 16, 190, 0)
            t += 2
            recs = lemsim.lemmings(s)
            scroll = s.rw(0)
            target = None
            for k in range(len(recs)):
                i = (pick + k) % len(recs)
                f = lemsim.lem_fields(recs[i])
                mx, my = f["x"] - 6 - scroll + 16, f["y"] - 13
                if f["gone"] == 0 and 8 <= mx <= 0x148 and 8 <= my < 180:
                    target = (mx, my)
                    pick = i + 1
                    break
            if target:
                yield (*target, 1); yield (*target, 1); yield (*target, 0)
                t += 3
            continue
        yield PARK
        t += 1


def dtick(s):
    """one tick of the original's, its timer interrupts all given while it
    waits for the tick (0171h-017Eh), five of them, so that its input's read
    the same number of times on every tick, after the game's part"""
    from unicorn import UC_HOOK_CODE
    from unicorn.x86_const import UC_X86_REG_CS, UC_X86_REG_IP
    base = s.load_seg * 16
    hit = []
    first = [None]

    def hook(uc, a, sz, ud):
        if a == first[0]:               # (a hook sees the instruction it starts from: not a stop)
            first[0] = None
            return
        hit.append(a - base)
        uc.emu_stop()
    s.step(1)
    hs = [s.u.hook_add(UC_HOOK_CODE, hook, None, base + o, base + o) for o in (0x179, 0x1A3)]
    try:
        for _ in range(100):
            hit.clear()
            first[0] = s.r(UC_X86_REG_CS) * 16 + s.r(UC_X86_REG_IP)
            s.step(10 ** 7)
            if 0x1A3 in hit:
                return
            if 0x179 in hit:
                if s.rb(0x1FCF) == 0xFF:        # (back from the interrupt)
                    continue
                if not s.irq():
                    raise RuntimeError("no interrupt at the tick's wait")
                continue
            break
    finally:
        for h in hs:
            s.u.hook_del(h)
    raise RuntimeError("the tick did not come round")


def fields(raw):
    out = {k: struct.unpack_from(f, raw, o)[0] for k, (o, f) in FIELDS.items()}
    out["anim"] = struct.unpack_from("<H", raw, 0x0C)[0]
    return out


def reference(level, ticks, game, play=False):
    """the original's ticks for the level: [(released, out, saved, records, objects)], index = tick;
    played, each also has a dict: the mouse given, the scroll, the panel, and
    (every EVERY ticks) the terrain's solid bits and the trigger map"""
    path = BUILD / "ref" / f"L{level:03d}_{ticks}{'p' if play else ''}.pkl"
    if path.exists():
        return pickle.loads(path.read_bytes())
    sys.path.insert(0, str(ORIG_TOOLS))
    import dos_trace
    import lemsim
    dos_trace.GAME = str(game)
    s = lemsim.Sim("-v -a", keys=[0x0D])
    lemsim.start_level(s, level)
    if play:
        lemsim.give_skills(s, 20)
        s.wb(0x2010, 0xFF)                      # (a sound driver there, music and effects on: its calls)
        s.wb(0x25A7, 3)
        sp = s.rb(0x0FE8)                       # (and the tune it would have chosen then, 482Fh)
        s.wb(0x54, (1, 9, 3, 2)[sp - 1] if sp else 6)
        script = player(s, lemsim)
        from unicorn import UC_HOOK_INTR
        from unicorn.x86_const import UC_X86_REG_AX
        calls = []                              # the sound driver's calls (INT 61h AH=2-4) this tick

        def int61(uc, intno, ud):
            if intno == 0x61:
                ax = uc.reg_read(UC_X86_REG_AX)
                if 2 <= ax >> 8 <= 4:
                    calls.append(ax)
        s.u.hook_add(UC_HOOK_INTR, int61)
    out = []
    for _ in range(ticks + 1):
        if play:
            mouse = next(script) if out else PARK
            s.mouse[:] = list(mouse)
        try:
            dtick(s) if play and out else lemsim.tick(s)
        except RuntimeError:
            break                               # (the level is over)
        t = s.rb(0x52)
        assert t == len(out) & 0xFF, f"tick {t} after {len(out)}"
        objs = []
        for i in range(32):
            st = s.ds_base + 0x17CB + 0x1C * i
            objs.append(bytes(s.u.mem_read(st, 3)))
        rec = (s.rb(0x43), s.rb(0x45), s.rb(0x46), lemsim.lemmings(s), objs)
        if play:
            eff = [ax & 0xFF for ax in calls if ax >> 8 == 4]
            tune = [ax & 0xFF for ax in calls if ax >> 8 == 3]
            calls.clear()
            more = {"m": (s.rw(0x10), s.rw(0x12), s.mouse[2]), "scroll": s.rw(0),
                    "eff": eff[-1] if eff else 0, "tune": tune[-1] if tune else 0,
                    "skills": [s.rb(a) for a in SKILL_VARS], "rr": s.rb(0x67), "sel": s.rb(0x82),
                    "paused": s.rb(0x2B), "nuke": s.rb(0x4B)}
            if len(out) % EVERY == 0:
                more["terr"] = bytes(s.vga.planes[3][0x4A40:0x4A40 + 160 * 0xD0])
                more["trig"] = lemsim.trigger_map(s)
            rec += (more,)
        out.append(rec)
        if s.rb(0x43) == s.rb(0x47) and s.rb(0x45) == 0 and len(out) > 60:
            break
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(pickle.dumps(out))
    return out


def check_level(args):
    try:
        return _check_level(args)
    except Exception as e:
        import traceback
        return args[0], "FAILED", 0, [traceback.format_exc(limit=3)], 0


def _check_level(args):
    level, ticks, game, sd, play = args
    t0 = time.time()
    ref = reference(level, ticks, game, play)
    sys.path.insert(0, str(HERE))
    from nextmodel import started
    nx, L = started(BUILD, sd, level)          # LEMMINGS.NEX runs in the LEMMINGS folder
    mem = nx.m.memory
    lt, ot = L["lem_tab"], L["obj_tab"]
    errors = []
    if play:
        for i in range(8):
            mem[L["skills"] + i] = 20
    for t in range(len(ref)):
        if t and play:
            put16(mem, L["scroll"], ref[t - 1][5]["scroll"])
        if t:
            nx.call(L["game_tick"])
        if play:                                # (the original reads its mouse after the tick's work)
            mx, my, b = ref[t][5]["m"]
            put16(mem, L["cur_x"], mx - 8)
            mem[L["cur_y"]] = my - 8 + 28
            mem[L["mouse_btn"]] = b
            for _ in range(5):
                nx.call(L["handle_input"])
        released, out, saved, recs, objs = ref[t][:5]
        if play:
            errors += compare_play(t, ref[t][5], nx, L)
        mine = (mem[L["released"]], mem[L["lems_out"]], mem[L["saved"]])
        if mine != (released, out, saved):
            errors.append(f"tick {t}: released/out/saved {mine}, the original {(released, out, saved)}")
        for i, raw in enumerate(recs):
            a = fields(raw)
            b = fields(bytes(mem[lt + LREC * i:lt + LREC * (i + 1)]))
            if ANIMS.get(a["anim"], -1) != b["anim"]:
                errors.append(f"tick {t} lemming {i}: animation {b['anim']}, the original's {a['anim']:04X}h")
            for k in FIELDS:
                if k == "ahead" and a["y"] < 24:
                    continue                    # (the original reads before its map there)
                if a[k] != b[k]:
                    errors.append(f"tick {t} lemming {i}: {k} {b[k]}, the original {a[k]} "
                                  f"(at {a['x']},{a['y']} state {a['state']:04X})")
        for i in range(32):
            o = ot + 16 * i
            if mem[o + 4] == 0xFF:
                continue
            fl, fr = objs[i][0], objs[i][2]
            if (mem[o + 6], mem[o + 7]) != (fl, fr):
                errors.append(f"tick {t} object {i}: state {mem[o + 6]:02X} frame {mem[o + 7]}, the original {fl:02X} {fr}")
        if errors:
            break
    status = "ok" if not errors else "DIFFERS"
    if errors and play:
        errors.append(f"(the mouse at tick {t}: {ref[t][5]['m']})")
    return level, status, len(ref) - 1, errors[:6], time.time() - t0


def put16(mem, a, v):
    mem[a] = v & 0xFF
    mem[a + 1] = (v >> 8) & 0xFF


def compare_play(t, more, nx, L):
    import numpy as np
    mem = nx.m.memory
    errs = []
    mine = {"eff": mem[L["snd_eff"]], "tune": mem[L["snd_tune_q"]],
            "skills": [mem[L["skills"] + i] for i in range(8)], "rr": mem[L["rel_rate"]],
            "sel": mem[L["sel_skill"]], "paused": mem[L["paused"]], "nuke": mem[L["nuke"]]}
    mem[L["snd_eff"]] = mem[L["snd_tune_q"]] = 0     # (the timer's interrupt takes them: here, the check)
    for k, v in mine.items():
        if k in ("eff", "tune") and k not in more:
            continue                    # (a reference made before the sound was checked)
        if more[k] != v:
            errs.append(f"tick {t}: {k} {v}, the original {more[k]}")
    if "terr" in more:
        cols = np.concatenate([np.frombuffer(bytes(nx.page(44 + q)), np.uint8)[:51 * 160].reshape(51, 160)
                               for q in range(33)])[:1664]
        solid = np.packbits((cols.T & 8) != 0, axis=1)              # 160 rows of 208 bytes
        orig = np.frombuffer(more["terr"], np.uint8).reshape(160, 208)
        if not np.array_equal(solid, orig):
            rows, xs = np.nonzero(np.unpackbits(solid ^ orig, axis=1))
            errs.append(f"tick {t}: the terrain differs at {len(rows)} pixels, e.g. x {xs[0]} row {rows[0]}"
                        f" (the engine's {'solid' if (cols[xs[0], rows[0]] & 8) else 'air'})")
        trig = b"".join(bytes(nx.page(41 + k)) for k in range(3))[:TRIG_LEN]
        if trig != more["trig"]:
            d = [i for i in range(TRIG_LEN) if trig[i] != more["trig"][i]]
            i = d[0]
            errs.append(f"tick {t}: the trigger map differs in {len(d)} cells, e.g. x {4 * (i % 0x1A0)} "
                        f"y {4 * (i // 0x1A0)}: {trig[i]}, the original {more['trig'][i]}")
    return errs


def levels_arg(s):
    out = []
    for part in s.split(","):
        if "-" in part:
            a, b = part.split("-")
            out += range(int(a), int(b) + 1)
        else:
            out.append(int(part))
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("levels", nargs="?", default="0-119", type=levels_arg)
    ap.add_argument("--ticks", type=int, default=1500)
    ap.add_argument("--game", default=str(ENGINE.parent.parent / "Original_IBM" / "Game_Files"))
    ap.add_argument("--sd", default=str(BUILD / "sd" / "LEMMINGS"))
    ap.add_argument("-j", type=int, default=os.cpu_count())
    ap.add_argument("--play", action="store_true", help="with the scripted player (skills, pause, nuke)")
    a = ap.parse_args()
    sd = Path(a.sd)
    if not (sd / "LEVELS" / "L000.MAP").exists():
        sys.path.insert(0, str(CONVERTER))
        from lemconv import convert
        print(f"converting {a.game} into {sd} (lemconv)")
        convert.convert(a.game, sd)
    jobs = [(lv, a.ticks, a.game, sd, a.play) for lv in a.levels]
    bad = 0
    with Pool(a.j) as pool:
        for level, status, n, errors, secs in pool.imap_unordered(check_level, jobs):
            print(f"level {level:3d}: {status} ({n} ticks, {secs:.0f}s)")
            for e in errors:
                print("    " + e)
            bad += status != "ok"
    print(f"{len(jobs) - bad} of {len(jobs)} levels the same as the original")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
