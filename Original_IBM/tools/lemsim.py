#!/usr/bin/env python3
"""lemsim.py - run the real VGALEMMI.EXE game code in an emulated PC, so its gameplay can be
measured instead of guessed.

Used by lemsim_experiments.py (and usable from your own scripts) to confirm what the annotated
disassembly (docs/disasm/vgalemmi_game.lst) says about the lemmings: fall speed, splat height,
how fast each skill works, the nuke quirk, and so on. See docs/gameplay_mechanics.md.

It builds on dos_trace.Dos (the DOS + BIOS stubs) and adds what the game itself needs:
  * a planar VGA model (sequencer map mask, graphics controller read/write modes 0-3, latches,
    read mode 1 "colour compare"). The game tests terrain by reading video memory, so this has
    to be right for anything to move;
  * IRQ0 injection: the game counts timer interrupts (one per video frame) to pace its ticks;
  * an INT 33h mouse that a script moves and clicks (Sim.mouse = [x, y, buttons]);
  * INT 21h memory allocation (48h/49h/4Ah) and INT 10h palette calls.

The program is run as "vgalemmi -v -a" (VGA, AdLib switch with the sound interrupt ignored,
so no sound driver is needed). The key-disk check needs a real floppy drive,
which this emulator doesn't have, so its call at CS:00E0 is skipped in memory. Nothing is ever written to the game files.

Typical use (from Original_IBM/tools):
    from lemsim import *
    s = Sim('-v -a', keys=[0x0d])     # boot; Enter dismisses the title
    start_level(s, 0)                 # level 0 = FUN 1, 30 levels per rating
    tick(s, 60)                       # 60 game ticks
    print(lem_fields(lemmings(s)[0])) # x, y, state, ...
    assign(s, 0, 9)                   # give lemming 0 a digger (2 climber .. 9 digger)
    render_level(s, 'level.png')

Offsets used below (DS:xxxx, CS:xxxx) are explained in docs/gameplay_mechanics.md.
The game files are read from ../Game_Files (dos_trace.GAME; change it to use another copy).

Needs: pip install unicorn pillow   (pillow only for render_level)
"""
import sys, os, struct
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import dos_trace
from unicorn import *
from unicorn.x86_const import *


class VGA:
    def __init__(s):
        s.planes = [bytearray(0x10000) for _ in range(4)]
        s.latch = [0, 0, 0, 0]
        s.seq = [0] * 8; s.seq[2] = 0xF
        s.gc = [0] * 9; s.gc[8] = 0xFF
        s.seq_i = 0; s.gc_i = 0
        s.dac = [(0, 0, 0)] * 256; s.dac_i = 0; s.dac_c = []
        s.attr = list(range(8)) + list(range(0x10, 0x18)); s.attr_i = None   # mode 0Dh defaults
        s.crtc = [0] * 32; s.crtc_i = 0

    def read(s, off):
        for p in range(4):
            s.latch[p] = s.planes[p][off]
        if s.gc[5] & 8:   # read mode 1: colour compare
            cc, dc = s.gc[2], s.gc[7]
            r = 0xFF
            for p in range(4):
                if dc >> p & 1:
                    want = 0xFF if cc >> p & 1 else 0
                    r &= ~(s.planes[p][off] ^ want) & 0xFF
            return r
        return s.planes[s.gc[4] & 3][off]

    def write(s, off, v):
        mode = s.gc[5] & 3
        rot = s.gc[3] & 7
        fn = s.gc[3] >> 3 & 3
        if rot:
            v = ((v >> rot) | (v << (8 - rot))) & 0xFF
        mask = s.gc[8]
        if mode == 3:
            mask &= v
        for p in range(4):
            if not (s.seq[2] >> p & 1):
                continue
            if mode == 1:
                s.planes[p][off] = s.latch[p]
                continue
            if mode == 0:
                x = (0xFF if s.gc[0] >> p & 1 else 0) if s.gc[1] >> p & 1 else v
            elif mode == 2:
                x = 0xFF if v >> p & 1 else 0
            else:
                x = 0xFF if s.gc[0] >> p & 1 else 0
            l = s.latch[p]
            if fn == 1: x &= l
            elif fn == 2: x |= l
            elif fn == 3: x ^= l
            s.planes[p][off] = (x & mask) | (l & ~mask & 0xFF)

    def out(s, port, v, size):
        if size == 2:
            s.out(port, v & 0xFF, 1); s.out(port + 1, v >> 8, 1); return
        if port == 0x3C4: s.seq_i = v & 7
        elif port == 0x3C5: s.seq[s.seq_i] = v
        elif port == 0x3CE: s.gc_i = v & 0xF
        elif port == 0x3CF:
            if s.gc_i < 9: s.gc[s.gc_i] = v
        elif port == 0x3C8: s.dac_i = v; s.dac_c = []
        elif port == 0x3C9:
            s.dac_c.append(v & 0x3F)
            if len(s.dac_c) == 3:
                s.dac[s.dac_i & 0xFF] = tuple(s.dac_c); s.dac_i += 1; s.dac_c = []
        elif port == 0x3C0:
            if s.attr_i is None: s.attr_i = v & 0x1F
            else:
                if s.attr_i < 16: s.attr[s.attr_i] = v & 0x3F
                s.attr_i = None
        elif port in (0x3D4, 0x3B4): s.crtc_i = v & 0x1F
        elif port in (0x3D5, 0x3B5): s.crtc[s.crtc_i] = v

    def pixel_row(s, off, width_bytes):
        out = []
        for b in range(width_bytes):
            ps = [s.planes[p][off + b] for p in range(4)]
            for bit in range(7, -1, -1):
                out.append(sum(((ps[p] >> bit) & 1) << p for p in range(4)))
        return out


class Sim(dos_trace.Dos):
    def __init__(s, args='/v', keys=b'', log=None):
        s.vga = VGA()
        s.mouse = [160, 100, 0]          # x, y, buttons
        s.in_irq = False
        s.logf = log or (lambda *a: None)
        s.retrace = 0
        super().__init__('vgalemmi.exe', args, log=s.logf, keys=keys)
        s.load_seg = s.psp + 0x10
        s.w(UC_X86_REG_IP, s.ip)
        s.u.hook_add(UC_HOOK_MEM_READ, s.vread, None, 0xA0000, 0xAFFFF)
        s.u.hook_add(UC_HOOK_MEM_WRITE, s.vwrite, None, 0xA0000, 0xAFFFF)
        s.blocks = {}
        s.heap_lo = None
        s.u.hook_add(UC_HOOK_BLOCK, s.on_block)

        # Skip the key-disk check call at CS:00E0 (no floppy drive here; in memory only).
        s.u.hook_add(UC_HOOK_CODE, s.skip_disk_check, None, s.load_seg*16+0xE0, s.load_seg*16+0xE0)

    def skip_disk_check(s, uc, a, sz, ud):
        if s.r(UC_X86_REG_CS) == s.load_seg:
            s.w(UC_X86_REG_IP, 0xE3)

    def on_block(s, uc, a, sz, ud):
        if s.in_irq and a == s.in_irq[0] and s.r(UC_X86_REG_SP) == s.in_irq[1]:
            s.in_irq = False

    # ---- addresses -------------------------------------------------
    @property
    def ds_base(s):
        return (s.load_seg + 0x9A9) * 16

    def rb(s, off): return s.u.mem_read(s.ds_base + off, 1)[0]
    def rw(s, off): return struct.unpack('<H', s.u.mem_read(s.ds_base + off, 2))[0]
    def rsw(s, off): return struct.unpack('<h', s.u.mem_read(s.ds_base + off, 2))[0]
    def wb(s, off, v): s.u.mem_write(s.ds_base + off, bytes([v & 0xFF]))
    def ww(s, off, v): s.u.mem_write(s.ds_base + off, struct.pack('<H', v & 0xFFFF))

    # ---- VGA memory ------------------------------------------------
    def vread(s, uc, access, addr, size, value, ud):
        b = bytes(s.vga.read((addr + i) & 0xFFFF) for i in range(size))
        uc.mem_write(addr, b)

    def vwrite(s, uc, access, addr, size, value, ud):
        for i in range(size):
            s.vga.write((addr + i) & 0xFFFF, (value >> (8 * i)) & 0xFF)

    # ---- ports -----------------------------------------------------
    def inp(s, uc, port, size, ud):
        if port in (0x3DA, 0x3BA):
            s.retrace ^= 9
            return s.retrace
        if port == 0x3C1 and s.vga.attr_i is not None:
            return s.vga.attr[s.vga.attr_i]
        if port == 0x3CF: return s.vga.gc[s.vga.gc_i] if s.vga.gc_i < 9 else 0
        if port == 0x3C5: return s.vga.seq[s.vga.seq_i]
        if port == 0x60: return 0
        if port == 0x201: return 0xFF
        if port == 0x40: return 0
        return 0

    def outp(s, uc, port, size, val, ud):
        if 0x3B0 <= port <= 0x3DF:
            s.vga.out(port, val, size)

    # ---- interrupts --------------------------------------------------
    def intr(s, uc, intno, ud):
        if intno == 0x33:
            ax = s.r(UC_X86_REG_AX)
            if ax == 0: s.w(UC_X86_REG_AX, 0xFFFF); s.w(UC_X86_REG_BX, 2)
            elif ax == 3:
                s.w(UC_X86_REG_BX, s.mouse[2]); s.w(UC_X86_REG_CX, s.mouse[0]); s.w(UC_X86_REG_DX, s.mouse[1])
            return
        if intno in (0x60, 0x61):
            return
        if intno == 0x10:
            ax = s.r(UC_X86_REG_AX)
            if ax >> 8 == 0x10 and (ax & 0xFF) == 0x00:
                s.vga.attr[s.r(UC_X86_REG_BX) & 0xF] = s.r(UC_X86_REG_BX) >> 8 & 0x3F
            elif ax >> 8 == 0x10 and (ax & 0xFF) == 0x02:
                es = s.r(UC_X86_REG_ES); dx = s.r(UC_X86_REG_DX)
                regs = s.u.mem_read(es * 16 + dx, 17)
                s.vga.attr = list(regs[:16])
            elif ax >> 8 == 0x10 and (ax & 0xFF) == 0x10:
                bx = s.r(UC_X86_REG_BX); dh = s.r(UC_X86_REG_DX) >> 8; cx = s.r(UC_X86_REG_CX)
                s.vga.dac[bx & 0xFF] = (dh, cx >> 8, cx & 0xFF)
            elif ax >> 8 == 0x10 and (ax & 0xFF) == 0x12:
                es = s.r(UC_X86_REG_ES); dx = s.r(UC_X86_REG_DX); bx = s.r(UC_X86_REG_BX); cx = s.r(UC_X86_REG_CX)
                d = s.u.mem_read(es * 16 + dx, cx * 3)
                for i in range(cx):
                    s.vga.dac[(bx + i) & 0xFF] = tuple(d[i * 3:i * 3 + 3])
            elif ax >> 8 == 0x00:
                s.vga.seq[2] = 0xF; s.vga.gc = [0] * 9; s.vga.gc[8] = 0xFF
            return super().intr(uc, intno, ud)
        if intno == 0x21:
            ah = s.r(UC_X86_REG_AH)
            if ah == 0x48: return s.dos_alloc()
            if ah == 0x49: s.blocks.pop(s.r(UC_X86_REG_ES), None); s.cf(0); return
            if ah == 0x4A:
                es = s.r(UC_X86_REG_ES); bx = s.r(UC_X86_REG_BX)
                if es == s.psp:
                    s.heap_lo = es + bx
                else:
                    s.blocks[es] = bx
                s.cf(0); return
        return super().intr(uc, intno, ud)

    def dos_alloc(s):
        bx = s.r(UC_X86_REG_BX)
        top = 0x9FFF
        lo = s.heap_lo or 0x3000
        used = sorted(s.blocks.items())
        cur = lo; best = 0; spot = None
        for seg, size in used + [(top, 0)]:
            gap = seg - cur
            if gap >= bx and spot is None: spot = cur
            best = max(best, gap)
            cur = max(cur, seg + size)
        if spot is None:
            s.logf('ALLOCFAIL', hex(bx), hex(best), s.blocks, hex(lo))
            s.w(UC_X86_REG_AX, 8); s.w(UC_X86_REG_BX, best); s.cf(1); return
        s.blocks[spot] = bx
        s.logf('ALLOC', hex(bx), '->', hex(spot))
        s.w(UC_X86_REG_AX, spot); s.cf(0)

    def cf(s, c):
        f = s.u.reg_read(UC_X86_REG_EFLAGS)
        s.u.reg_write(UC_X86_REG_EFLAGS, (f | 1) if c else (f & ~1))

    def zf(s, z):
        f = s.u.reg_read(UC_X86_REG_EFLAGS)
        s.u.reg_write(UC_X86_REG_EFLAGS, (f | 0x40) if z else (f & ~0x40))

    def irq(s, vec=8):
        """Deliver a hardware interrupt if interrupts are enabled."""
        fl = s.u.reg_read(UC_X86_REG_EFLAGS)
        if not fl & 0x200 or s.in_irq:
            return False
        off, seg = struct.unpack('<HH', s.u.mem_read(vec * 4, 4))
        if seg == 0xF000:
            return False
        ss = s.r(UC_X86_REG_SS); sp = s.r(UC_X86_REG_SP)
        cs = s.r(UC_X86_REG_CS); ip = s.r(UC_X86_REG_IP)
        sp = (sp - 6) & 0xFFFF
        s.u.mem_write(ss * 16 + sp, struct.pack('<HHH', ip, cs, fl & 0xFFFF))
        s.w(UC_X86_REG_SP, sp)
        s.u.reg_write(UC_X86_REG_EFLAGS, fl & ~0x200)
        s.u.reg_write(UC_X86_REG_CS, seg); s.w(UC_X86_REG_IP, off)
        s.in_irq = (cs * 16 + ip, (sp + 6) & 0xFFFF)
        s.irq_count = getattr(s, 'irq_count', 0) + 1
        return True

    def step(s, n):
        cs = s.r(UC_X86_REG_CS); ip = s.r(UC_X86_REG_IP)
        try:
            s.u.emu_start((cs << 4) + ip, 0, count=n)
        except UcError as e:
            s.logf('UCERR', e, hex(s.r(UC_X86_REG_CS)), hex(s.r(UC_X86_REG_IP)))
            raise


def run_until(s, offs, max_slices=5000, slice_n=20000, irq=True):
    """Run (injecting IRQ0 between slices) until CS:IP reaches one of the code offsets."""
    hit = []
    lin = {s.load_seg * 16 + o: o for o in offs}
    hs = [s.u.hook_add(UC_HOOK_CODE, lambda uc, a, sz, ud: (hit.append(lin[a]), uc.emu_stop()), None, a, a) for a in lin]
    try:
        for _ in range(max_slices):
            s.step(slice_n)
            if hit or s.done:
                break
            if irq:
                s.irq()
    finally:
        for h in hs:
            s.u.hook_del(h)
    return hit[0] if hit else None


def render_level(s, path, scale=1):
    """Save the level area of video memory (1664x160, the buffer the game also tests terrain in)."""
    from PIL import Image
    v = s.vga
    pal = []
    live = any(v.dac[v.attr[i]] != (0, 0, 0) for i in range(16))
    for i in range(16):
        r, g, b = v.dac[v.attr[i]] if live else EGA_DEFAULT[i]
        pal += [r * 4 + r // 16, g * 4 + g // 16, b * 4 + b // 16]
    img = Image.new('P', (1664, 160))
    img.putpalette(pal + [0] * (768 - len(pal)))
    px = []
    for row in range(160):
        px += v.pixel_row(0x4A40 + row * 0xD0, 0xD0)
    img.putdata(px)
    if scale != 1:
        img = img.resize((1664 * scale, 160 * scale), Image.NEAREST)
    img.save(path)


EGA_DEFAULT = [(0,0,0),(0,0,42),(0,42,0),(0,42,42),(42,0,0),(42,0,42),(42,21,0),(42,42,42),
               (21,21,21),(21,21,63),(21,63,21),(21,63,63),(63,21,21),(63,21,63),(63,63,21),(63,63,63)]
LEM_BASE, LEM_SIZE = 0x88, 0x2D


def lemmings(s):
    """Raw 0x2D-byte records of the lemmings released so far (DS:0088, DS:0043 = count)."""
    out = []
    n = s.rb(0x43)
    for i in range(n):
        b = LEM_BASE + i * LEM_SIZE
        raw = bytes(s.u.mem_read(s.ds_base + b, LEM_SIZE))
        out.append(raw)
    return out


def tick(s, n=1):
    """Run n game ticks: each ends at the in-game loop's 'inc byte [0x52]' (CS:01A3)."""
    for _ in range(n):
        s.step(1)
        if run_until(s, [0x1A3], max_slices=2000, slice_n=5000) is None:
            raise RuntimeError('game tick did not come round')


def lem_fields(raw):
    """Decode the record fields the experiments use."""
    x, y, ox, oy, state = struct.unpack_from('<hhhhH', raw, 0)
    return dict(x=x, y=y, state=state, fall=raw[0x23], flags=raw[0x24], floater=raw[0x25],
                gone=raw[0x26], dir=struct.unpack_from('<b', raw, 0x27)[0], frame=raw[0x28],
                bomb=raw[0x20], bricks=raw[0x21])


def start_level(s, level):
    """From a fresh boot: reach the main menu, then play level `level` (0-119, 30 per rating)."""
    if run_until(s, [0x445B]) is None:
        raise RuntimeError('menu not reached')
    s.wb(0x1F6E, level // 30); s.wb(0x1F6B, level)
    s.w(UC_X86_REG_IP, 0x454C)          # the menu's "play" path: load level, preview, start
    run_until(s, [0x45F2])
    for k in range(60):                 # click through the preview screen
        s.mouse[2] = 1 if k % 4 < 2 else 0
        if run_until(s, [0x105], max_slices=50):
            break
    s.mouse[:] = [300, 190, 0]          # park the cursor on the panel, no buttons


def assign(s, idx, skill):
    """Select a skill (2 climber .. 9 digger) and click on lemming `idx` (button held two ticks, as one click)."""
    L = lem_fields(lemmings(s)[idx])
    s.wb(0x82, skill)
    s.mouse[0] = L['x'] - 6 - s.rw(0) + 16
    s.mouse[1] = L['y'] - 13
    s.mouse[2] = 1
    tick(s); tick(s)                    # hold the button for two ticks (one assignment per click)
    s.mouse[2] = 0
    tick(s)
    s.mouse[:] = [300, 190, 0]


def paint(s, x0, x1, y0, y1, colour=8):
    """Test helper: paint a rectangle of terrain colour into the level buffer (x1, y1 exclusive)."""
    v = s.vga
    for y in range(y0, y1):
        for x in range(x0, x1):
            off = 0x4A40 + (y - 16) * 0xD0 + x // 8
            bit = 0x80 >> (x & 7)
            for p in range(4):
                if colour >> p & 1: v.planes[p][off] |= bit
                else: v.planes[p][off] &= ~bit & 0xFF


def put_lemming(s, idx, **kw):
    """Test helper: overwrite fields of lemming idx (x, y, dir, state, fall)."""
    b = s.ds_base + LEM_BASE + idx * LEM_SIZE
    if 'x' in kw: s.u.mem_write(b, struct.pack('<h', kw['x']))
    if 'y' in kw: s.u.mem_write(b + 2, struct.pack('<h', kw['y']))
    if 'state' in kw: s.u.mem_write(b + 8, struct.pack('<H', kw['state']))
    if 'dir' in kw: s.u.mem_write(b + 0x27, struct.pack('<b', kw['dir']))
    if 'fall' in kw: s.u.mem_write(b + 0x23, bytes([kw['fall']]))


def snapshot(s):
    """Save the whole machine (registers, memory, VGA) so a test can be re-run from here."""
    import copy
    return (s.u.context_save(), bytes(s.u.mem_read(0, dos_trace.MEM)), copy.deepcopy(s.vga.__dict__), s.in_irq)


def restore(s, snap):
    """Go back to a snapshot() taken earlier in the same process."""
    ctx, mem, vga, inirq = snap
    s.u.context_restore(ctx); s.u.mem_write(0, mem)
    import copy
    s.vga.__dict__.update(copy.deepcopy(vga)); s.in_irq = inirq


def scroll_to(s, x):
    """Scroll the view by holding the cursor at the left/right screen edge, as a player does."""
    for _ in range(400):
        cur = s.rw(0)
        if abs(cur - x) < 8: break
        s.mouse[:] = [8 if x < cur else 0x148, 100, 0]
        tick(s)
    s.mouse[:] = [300, 190, 0]


def give_skills(s, n=20):
    """Test helper: set every skill count to n."""
    for a in (0x6A, 0x6D, 0x70, 0x73, 0x76, 0x79, 0x7C, 0x7F):
        s.wb(a, n)


def solid_px(s, x0, x1, y0, y1):
    """Count terrain pixels (colour >= 8, as the game tests them) in a rectangle."""
    v = s.vga; n = 0
    for y in range(y0, y1):
        for x in range(x0, x1):
            off = 0x4A40 + (y - 16) * 0xD0 + x // 8
            if v.planes[3][off] & (0x80 >> (x & 7)): n += 1
    return n


def trigger_map(s):
    """The game's 4x4-pixel trigger map (stack segment, offset 0x12, 416 cells x 41 rows)."""
    ss = s.r(UC_X86_REG_SS)
    return bytes(s.u.mem_read(ss * 16 + 0x12, 0x1A0 * 41))
