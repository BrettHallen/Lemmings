#!/usr/bin/env python3
"""lemsim_experiments.py - the measurements behind docs/gameplay_mechanics.md, re-run on the
real game code with lemsim.py. Each experiment prints what the game did; the [emu] facts in
the write-up come from these runs.

Usage (from Original_IBM/tools):
  python3 lemsim_experiments.py                 # list the experiments
  python3 lemsim_experiments.py splat walk      # run some
  python3 lemsim_experiments.py all             # run them all (several minutes)
  python3 lemsim_experiments.py --png DIR ...   # also save a picture of the level after each

Experiments:
  release   level 1 (FUN 1) from the start: trapdoor tick, release interval, fall and walk speed
  splat     drop a walker from 56..65 px (and 20/40/80): which drops kill
  walk      walk into steps 1..7 px high: walk up, jump, or turn
  digger    dig into the level 1 ground: rows per tick
  builder   one full staircase: bricks, timing, shrug
  bomber    countdown, oh-no, explosion, terrain removed
  blocker   a walker turned by a blocker
  basher    bash through a wall: pixels per stroke
  miner     mine down: step size and timing
  climber   climb a wall and get over the top
  floater   step off a ledge with an umbrella
  nuke      save one lemming, nuke the rest, see the result screen percentages

Test setups (painting a flat floor, moving a lemming, holding back releases, giving skills)
write only to the emulated machine's memory, never to the game files. They are needed so each
skill can be watched on its own; the code that then moves the lemming is the game's own.
"""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from lemsim import *

PNG = None
FLOOR = 150


def png(s, name):
    if PNG:
        render_level(s, os.path.join(PNG, name + '.png'))


def show(t, L):
    return ('t%3d x%4d y%4d state %04X frame %2d bricks %2d bomb %3d fall %2d dir %2d flags %02X'
            % (t, L['x'], L['y'], L['state'], L['frame'], L['bricks'], L['bomb'], L['fall'], L['dir'], L['flags']))


def boot():
    s = Sim('-v -a', keys=[0x0d])
    start_level(s, 0)
    return s


_arena = {}


def arena():
    """Level 1 with two lemmings out, view scrolled to x=40, all skills 20, the next release held
    back, then the view cleared and a 20 px floor painted at y=150."""
    if 'snap' not in _arena:
        s = boot()
        while s.rb(0x43) < 2:
            tick(s)
        s.wb(0x48, 250)            # release countdown: hold back the next lemming
        scroll_to(s, 40)
        give_skills(s)
        _arena['s'], _arena['snap'] = s, snapshot(s)
    s = _arena['s']
    restore(s, _arena['snap'])
    paint(s, 32, 360, 20, 176, colour=0)
    paint(s, 32, 360, FLOOR, FLOOR + 20)
    return s


def run(s, n, idx=0, stop=None):
    out = []
    for _ in range(n):
        tick(s)
        L = lem_fields(lemmings(s)[idx])
        out.append(L)
        if stop and stop(L):
            break
    return out


def changes(tr, key, label=''):
    prev = None
    for t, L in enumerate(tr):
        k = key(L)
        if k != prev:
            print(label + show(t, L))
            prev = k


def exp_release():
    s = boot()
    print('level header: release rate', s.rb(0x67), 'lemmings', s.rb(0x47), 'to save', s.rb(0x44))
    t, seen, last = 0, 0, None
    while seen < 3 and t < 400:
        tick(s); t += 1
        if s.rb(0x55) and last is None:
            last = 0; print('trapdoors open at level tick', s.rb(0x52))
        if s.rb(0x43) > seen:
            seen = s.rb(0x43); print('lemming %d released at level tick %d' % (seen, s.rb(0x52)))
    s.wb(0x48, 250)
    tr = run(s, 80)
    changes(tr, lambda L: (L['state'], L['y'] if L['state'] else 0))
    w = [L for L in tr if L['state'] == 0]
    if len(w) > 10:
        print('walking: x %d -> %d in 10 ticks' % (w[0]['x'], w[10]['x']))
    png(s, 'release')


def exp_splat():
    s = boot()
    while s.rb(0x43) == 0 or lem_fields(lemmings(s)[0])['state'] != 0:
        tick(s)
    s.wb(0x48, 250)
    snap = snapshot(s)
    for h in list(range(56, 66)) + [20, 40, 70]:
        restore(s, snap)
        paint(s, 100, 150, 100, 104); paint(s, 100, 400, 100 + h, 100 + h + 4)
        put_lemming(s, 0, x=130, y=100, dir=1, state=0)
        tr = []
        for _ in range(80):
            tick(s); L = lem_fields(lemmings(s)[0]); tr.append(L)
            if L['state'] == 1 or (L['state'] == 0 and L['x'] > 155 and L['y'] == 100 + h):
                break
        L = tr[-1]
        print('drop %3d px: %s (state %04X, fall counter %d)' % (h, 'SPLAT' if L['state'] == 1 else 'lands', L['state'], L['fall']))


def exp_walk():
    s = arena()
    hs = [1, 2, 3, 4, 5, 6, 7]
    for i in range(len(hs)):
        paint(s, 100 + i * 30, 360, FLOOR - sum(hs[:i + 1]), FLOOR)
    put_lemming(s, 0, x=60, y=FLOOR, dir=1, state=0)
    changes(run(s, 400), lambda L: (L['y'], L['state'], L['dir']))
    png(s, 'walk')


def exp_digger():
    s = arena()
    put_lemming(s, 0, x=100, y=FLOOR, dir=1, state=0)
    run(s, 2); assign(s, 0, 9)
    changes(run(s, 200, stop=lambda L: L['state'] != 0x10), lambda L: (L['y'], L['state']))
    png(s, 'digger')


def exp_builder():
    s = arena()
    put_lemming(s, 0, x=100, y=FLOOR, dir=1, state=0)
    run(s, 3); assign(s, 0, 6)
    tr = run(s, 260, stop=lambda L: L['state'] == 0 and not L['flags'] & 0x80)
    changes(tr, lambda L: (L['x'], L['y'], L['state'], L['bricks'], L['flags']))
    png(s, 'builder')


def exp_bomber():
    s = arena()
    put_lemming(s, 0, x=150, y=FLOOR, dir=1, state=0)
    before = solid_px(s, 190, 270, 100, FLOOR + 20)
    run(s, 2); assign(s, 0, 4)
    tr = run(s, 200, stop=lambda L: L['gone'] == 0xFF)
    changes(tr, lambda L: (L['state'], L['bomb'] // 16, L['gone']))
    print('ticks until removed', len(tr), '; terrain pixels removed', before - solid_px(s, 190, 270, 100, FLOOR + 20))
    png(s, 'bomber')


def exp_blocker():
    s = arena()
    put_lemming(s, 0, x=200, y=FLOOR, dir=1, state=0)
    put_lemming(s, 1, x=120, y=FLOOR, dir=1, state=0)
    run(s, 1); assign(s, 0, 5)
    changes(run(s, 120, idx=1), lambda L: L['dir'], 'walker: ')
    print('blocker:', show(0, lem_fields(lemmings(s)[0])))


def exp_basher():
    s = arena()
    paint(s, 200, 260, FLOOR - 30, FLOOR)
    put_lemming(s, 0, x=150, y=FLOOR, dir=1, state=0)
    run(s, 60, stop=lambda L: L['x'] >= 190)
    assign(s, 0, 7)
    changes(run(s, 400, stop=lambda L: L['state'] == 0), lambda L: L['x'])
    png(s, 'basher')


def exp_miner():
    s = arena()
    paint(s, 32, 360, FLOOR, 176)
    put_lemming(s, 0, x=120, y=FLOOR, dir=1, state=0)
    run(s, 2); assign(s, 0, 8)
    changes(run(s, 140), lambda L: (L['x'], L['y']))
    png(s, 'miner')


def exp_climber():
    s = arena()
    paint(s, 200, 220, 40, FLOOR)
    put_lemming(s, 0, x=150, y=FLOOR, dir=1, state=0)
    run(s, 1); assign(s, 0, 2)
    tr = run(s, 500, stop=lambda L: L['state'] == 0 and L['y'] < 60)
    changes(tr, lambda L: (L['state'], L['y'] // 8 if L['state'] == 0x20 else L['y']))


def exp_floater():
    s = arena()
    paint(s, 60, 100, 30, 34)
    put_lemming(s, 0, x=70, y=30, dir=1, state=0)
    run(s, 1); assign(s, 0, 3)
    for t, L in enumerate(run(s, 200, stop=lambda L: L['state'] == 0 and L['y'] == FLOOR)):
        print(show(t, L))


def exp_nuke():
    s = boot()
    m = trigger_map(s)
    cells = [(i % 0x1A0, i // 0x1A0) for i, v in enumerate(m) if v & 15 == 1]
    print('exit trigger cells (x/4, (y-16)/4):', cells)
    cx = sum(c[0] for c in cells) // len(cells); cy = max(c[1] for c in cells)
    while s.rb(0x43) < 3:
        tick(s)
    put_lemming(s, 0, x=cx * 4, y=cy * 4 + 16, state=0)   # test setup: walk lemming 0 into the exit
    for _ in range(12):
        tick(s)
        if s.rb(0x46):
            break
    print('saved', s.rb(0x46), 'released', s.rb(0x43), 'total', s.rb(0x47))
    for _ in range(2):                                     # double click the nuke button
        s.mouse[:] = [8 + 11 * 16 + 8, 190, 1]; tick(s); s.mouse[2] = 0; tick(s)
    print('after nuke: nuking', s.rb(0x4B), 'released', s.rb(0x43), 'total', s.rb(0x47))
    run_until(s, [0x46EB], max_slices=6000)
    print('result screen: saved', s.rb(0x46), 'of', s.rb(0x47), '=', s.rb(0x40), '%; needed', s.rb(0x41), '%')


EXPS = [n[4:] for n in list(globals()) if n.startswith('exp_')]

if __name__ == '__main__':
    args = sys.argv[1:]
    if args[:1] == ['--png']:
        PNG, args = args[1], args[2:]
        os.makedirs(PNG, exist_ok=True)
    if not args:
        raise SystemExit(__doc__)
    if args == ['all']:
        args = EXPS
    for a in args:
        if a not in EXPS:
            raise SystemExit('unknown experiment: ' + a)
        print('=====', a)
        globals()['exp_' + a]()
