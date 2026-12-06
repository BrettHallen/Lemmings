#!/usr/bin/env python3
"""
Lemmings (1991) - Spectrum Next asset viewer
Dec 2026 using Claude Opus 5.5
"Guided" by Brett Hallen

run_nex.py: the checks without a Next. Loads LEMVIEW.NEX as NextZXOS does and
runs it on a Z80 emulator (pip install z80), with the Defender of the Crown
ports' model of the Next around it (the MMU, the NEXTREG and MUL
instructions, Layer 2 and its palette, the AY chips, the keyboard, the CTC
and IM2, and esxDOS's file calls on build/sd/LEMVIEW). The checks:

  1. the music driver: the 21 tunes and the 18 effects, one after the other,
     each started as the game starts it (AH=2, then AH=3 or AH=4), the Z80
     port (src/tandy.asm) and the original 8086 driver (tandysnd.dat, run on
     Unicorn by Original_IBM/tools/extract_music.py) side by side, a tick at a
     time: after every tick the driver's whole block (5960h bytes: its
     variables, voices and tunes) must be the same byte for byte, the
     SN76496's registers as the original's port writes left them must be the
     Z80's, and the AY must hold them (the periods scaled for its clock, the
     volumes through ay_vol_tab)
  2. the timer: in 20 seconds of the program running, the driver's ticks must
     be 70.086 a second (and 59.923 after T), the VGA frames 70.086
  3. the levels: all 120, each built by the program (lv_load) into its level
     buffer, which must be, byte for byte, what this file's own Python model
     of the game's rules makes of the same level (render_index), with the
     same colours (level_pal). Then the original game, vgalemmi.exe, runs
     each level (on Unicorn, by Original_IBM/tools/lemsim.py) and its screen,
     at five scroll positions over the whole level, must be, pixel for pixel,
     the model's level with the objects in the game's frames of the moment,
     and its colours the model's
  4. the screens: each screen, driven by its keys, saved as a PNG in
     build/shots (the ROM's letters stand in for by a font drawn here: the
     model has no ROM)

Usage: python3 run_nex.py [BUILD-FOLDER] [GAME_FILES]   (needs pip install z80 unicorn pillow)
"""
import struct
import sys
from pathlib import Path

import z80

HERE = Path(__file__).resolve().parent
ORIG_TOOLS = HERE.parent.parent.parent / "Original_IBM" / "tools"
sys.path.insert(0, str(ORIG_TOOLS))

ORDER = [5, 2, 0, 1, 3, 4] + list(range(6, 112))
PAGE = 8192
ROM = 0xFF
T_INT = 256 * 64                       # T-states between CTC interrupts (28 MHz / 256 / 64)
CPU_HZ = 28_000_000
SENTINEL = 0x7FF0                      # a return address for routines called from the test
DRV, DRV_LEN = 0x4000, 0x5960
LVL_PAGE, LVL_COLS = 61, 51
VGA_HZ = 25175000 / 800 / 449
TANDY_HZ = 14318180 / 912 / 262

# the keyboard: name -> (half-row, bit)
KEYMAP = {"CAPS": (0xFE, 0), "T": (0xFB, 4), "P": (0xDF, 0), "O": (0xDF, 1),
          "ENTER": (0xBF, 0), "SPACE": (0x7F, 0)}
for i, k in enumerate("12345"):
    KEYMAP[k] = (0xF7, i)
for i, k in enumerate("09876"):
    KEYMAP[k] = (0xEF, i)
CURSOR = {"UP": ("CAPS", "7"), "DOWN": ("CAPS", "6"), "LEFT": ("CAPS", "5"), "RIGHT": ("CAPS", "8")}


def load_map(path):
    labels = {}
    for line in Path(path).read_text().splitlines():
        if ":" in line:
            a, n = line.split(":", 1)
            labels[n.strip().lstrip(".")] = int(a, 16)
    return labels


def rom_font_page():
    """ROM page 1 (2000h-3FFFh) with letters 32-127 at 3D00h, 8 bytes each,
    in columns 1-6 as the ROM's: drawn from DejaVu Sans Mono (the model has
    no ROM; only the screenshots read them)"""
    from PIL import Image, ImageDraw, ImageFont
    page = bytearray(PAGE)
    try:
        font = ImageFont.truetype("DejaVuSansMono.ttf", 8)
    except OSError:
        font = ImageFont.load_default()
    for c in range(32, 128):
        im = Image.new("L", (6, 8), 0)
        ImageDraw.Draw(im).text((0, -1), chr(c), fill=255, font=font)
        for y in range(8):
            v = 0
            for x in range(6):
                if im.getpixel((x, y)) > 100:
                    v |= 0x40 >> x
            page[0x1D00 + (c - 32) * 8 + y] = v
    return bytes(page)


class Next:
    def __init__(self, nex, labels, sd):
        self.L = labels
        self.sd = Path(sd)
        d = Path(nex).read_bytes()
        assert d[:4] == b"Next" and d[4:8] == b"V1.2", "not a V1.2 .nex"
        sp, pc = struct.unpack_from("<HH", d, 12)
        self.pages = {p: bytearray(PAGE) for p in range(224)}
        o = 512
        for b in ORDER:
            if d[18 + b]:
                self.pages[2 * b][:] = d[o:o + PAGE]
                self.pages[2 * b + 1][:] = d[o + PAGE:o + 2 * PAGE]
                o += 2 * PAGE
        assert o == len(d), "the file's length doesn't match its banks"
        self.rom = [bytes(PAGE), rom_font_page()]
        self.m = z80.Z80Machine()
        self.mmu = [ROM, ROM, 10, 11, 4, 5, 0, 1]     # as the .nex loader leaves it
        for s in range(8):
            self._load(s)
        self.m.pc, self.m.sp = pc, sp
        self.reg = {0x05: 0, 0x08: 0, 0x09: 0, 0x11: 0, 0x12: 9, 0x14: 0xE3, 0x43: 0, 0x70: 0}
        self.sel = 0
        self.t = 0
        self.next_int = None
        self.ctc0_start, self.ctc1, self.ctc1_base = None, [], 0
        self.ctc = []
        self.ints = 0
        self.l2_on = False
        self.clip, self.clip_i = [0, 255, 0, 191], 0
        self.pal = [0] * 256
        self.pal_i, self.pal_half = 0, None
        self.ay = [[0] * 16 for _ in range(3)]
        self.ay_sel, self.ay_chip = 0, 0
        self.dma = []
        self.files, self.next_handle, self.calls = {}, 1, 0
        self.port_7ffd = self.port_1ffd = 0
        self.l2_port = 0
        self.border = 0
        self.keys = set()
        self.frames = 0
        self.stop_at = None
        self.m.set_input_callback(self.port_in)
        self.m.set_output_callback(self.port_out)
        # breakpoints: every NEXTREG and MUL in the program, RST 08h's target, idle, frame_done
        self.nextregs, self.muls = self._find_ed(0xA000, labels["code_end"])
        for a in self.nextregs | self.muls:
            self.m.set_breakpoint(a)
        for a in (0x0008, labels["idle"], labels["frame_done"], SENTINEL):
            self.m.set_breakpoint(a)

    def stop(self, addr):
        self.stop_at = addr
        self.m.set_breakpoint(addr)

    # ---- memory
    def _load(self, s):
        p = self.mmu[s]
        if p == ROM:
            self.m.memory[s * PAGE:(s + 1) * PAGE] = self.rom[s] if s < 2 else bytes(PAGE)
        else:
            self.m.memory[s * PAGE:(s + 1) * PAGE] = bytes(self.pages[p])

    def _save(self, s):
        p = self.mmu[s]
        if p != ROM:
            self.pages[p][:] = bytes(self.m.memory[s * PAGE:(s + 1) * PAGE])

    def remap(self, s, p):
        self._save(s)
        for s2 in range(8):
            if s2 != s and self.mmu[s2] == p:
                self._save(s2)
        self.mmu[s] = p
        self._load(s)

    def page(self, p):
        for s in range(8):
            if self.mmu[s] == p:
                self._save(s)
        return self.pages[p]

    def set_page(self, p, data):
        """page p's contents (and the slot it is in, if any)"""
        self.page(p)
        self.pages[p][:] = data
        for s in range(8):
            if self.mmu[s] == p:
                self._load(s)

    def _find_ed(self, start, end):
        """every ED 91 / ED 92 (NEXTREG) and ED 30 (MUL D,E) in the program"""
        mem = bytes(self.m.memory[start:end + 1])
        nr = {start + i for i in range(len(mem) - 1) if mem[i] == 0xED and mem[i + 1] in (0x91, 0x92)}
        mu = {start + i for i in range(len(mem) - 1) if mem[i] == 0xED and mem[i + 1] == 0x30}
        return nr, mu

    def word(self, label):
        a = self.L[label]
        return self.m.memory[a] | self.m.memory[a + 1] << 8

    # ---- the Next registers
    def nextreg(self, r, v):
        self.reg[r] = v
        if 0x50 <= r <= 0x57:
            self.remap(r - 0x50, v)
        elif r == 0x1C and v & 1:
            self.clip_i = 0
        elif r == 0x18:
            self.clip[self.clip_i & 3] = v
            self.clip_i += 1
        elif r == 0x40:
            self.pal_i, self.pal_half = v, None
        elif r == 0x44:
            if self.pal_half is None:
                self.pal_half = v
            else:
                if (self.reg[0x43] >> 4) & 7 == 1:
                    self.pal[self.pal_i & 255] = (self.pal_half << 1) | (v & 1)
                self.pal_i += 1
                self.pal_half = None

    def port_in(self, port):
        if port == 0x253B:
            return self.reg.get(self.sel, 0)
        if port & 0xFF in (0x1F, 0x37):  # the joysticks: none held
            return 0
        if port & 0xFF == 0xFE:
            v = 0xFF
            hi = port >> 8
            for k in self.keys:
                row, bit = KEYMAP[k]
                if not hi & (~row & 0xFF):
                    v &= ~(1 << bit)
            return v & 0xFF
        if port == 0x193B:               # CTC 1: 256 less channel 0's periods since it was loaded
            return -((self.t - self.ctc0_start) // T_INT - self.ctc1_base) & 0xFF
        return 0xFF

    def port_out(self, port, v):
        if port == 0x243B:
            self.sel = v
        elif port == 0x253B:
            self.nextreg(self.sel, v)
        elif port == 0x123B:
            if not v & 0x10:
                self.l2_port = v
                self.l2_on = bool(v & 2)
        elif port == 0xFFFD:
            if v & 0x80:
                assert (v & 0x1C) == 0x1C and self.reg[0x08] & 2, "a Turbosound select"
                self.ay_chip = {3: 0, 2: 1, 1: 2}[v & 3]
            else:
                self.ay_sel = v & 0x0F
        elif port == 0xBFFD:
            self.ay[self.ay_chip][self.ay_sel] = v
        elif port == 0x7FFD:
            self.port_7ffd = v
        elif port == 0x1FFD:
            self.port_1ffd = v
        elif port & 0xFF == 0xFE:
            self.border = v & 7
        elif port == 0x193B:
            self.ctc1.append(v)
            if len(self.ctc1) >= 2 and self.ctc1[-2] & 0x04:
                assert self.ctc1[-2:] == [0x45, 0] and self.ctc0_start is not None
                self.ctc1_base = (self.t - self.ctc0_start) // T_INT
        elif port == 0x183B:
            self.ctc.append(v)
            if len(self.ctc) >= 2 and self.ctc[-2] & 0x04 and self.ctc[-2] & 0x80:
                assert self.ctc[-2:] == [0xA7, 64] and self.reg.get(0xC5) == 1 and self.reg.get(0xC0) == 1
                self.next_int = self.t + T_INT
                self.ctc0_start = self.t

    # ---- esxDOS
    def esxdos(self):
        m = self.m
        ret = m.memory[m.sp] | m.memory[(m.sp + 1) & 0xFFFF] << 8
        m.sp = (m.sp + 2) & 0xFFFF
        code = m.memory[ret]
        m.pc = (ret + 1) & 0xFFFF
        assert self.port_7ffd & 0x10 and self.port_1ffd & 0x04, "esxDOS needs the 48K BASIC ROM paged in"
        assert self.mmu[:5] == [ROM, ROM, 10, 11, 4], f"esxDOS calls with the memory {self.mmu}"
        assert not m.iff1, "interrupts off during file calls"
        self.calls += 1
        fail = True
        if code == 0x9A:                # F_OPEN: A drive, IX name, B mode
            name = bytearray()
            a = m.ix
            while m.memory[a]:
                name.append(m.memory[a])
                a += 1
            path = self.sd / name.decode()
            assert m.a == ord("*") and m.b == 0x01, "open for reading on the current drive"
            if path.is_file():
                self.files[self.next_handle] = [path.read_bytes(), 0]
                m.a = self.next_handle
                self.next_handle += 1
                fail = False
            else:
                m.a = 5
        elif code == 0x9D:              # F_READ: A handle, IX address, BC count
            f = self.files[m.a]
            n = min(m.bc, len(f[0]) - f[1])
            assert m.ix >= 0x4000 and m.ix + n <= 0x10000
            m.memory[m.ix:m.ix + n] = f[0][f[1]:f[1] + n]
            f[1] += n
            m.bc = n
            self.t += n * 20
            fail = False
        elif code == 0x9B:              # F_CLOSE
            del self.files[m.a]
            fail = False
        else:
            raise AssertionError(f"esxDOS call {code:02X}h not modelled")
        m.f = (m.f | 1) if fail else (m.f & ~1)

    # ---- running
    def interrupt(self, vec=0x06):
        m = self.m
        m.sp = (m.sp - 2) & 0xFFFF
        m.memory[m.sp] = m.pc & 0xFF
        m.memory[(m.sp + 1) & 0xFFFF] = m.pc >> 8
        v = (m.i << 8) | vec
        m.pc = m.memory[v] | m.memory[v + 1] << 8
        m.iff1 = m.iff2 = 0
        self.ints += 1

    def ret(self):
        m = self.m
        m.pc = m.memory[m.sp] | m.memory[(m.sp + 1) & 0xFFFF] << 8
        m.sp = (m.sp + 2) & 0xFFFF

    def run(self, seconds=None, until=None):
        """run for `seconds` more of the model's clock, or until() is true (checked at each stop)"""
        m = self.m
        L = self.L
        end = None if seconds is None else self.t + int(seconds * CPU_HZ)
        while True:
            if end is not None and self.t >= end:
                return
            if until and until():
                return
            if self.next_int is not None and self.t >= self.next_int and m.iff1 and not m.int_disabled:
                self.next_int += T_INT * ((self.t - self.next_int) // T_INT + 1)
                self.interrupt()
                continue
            assert not (m.iff1 and self.next_int is None), "interrupts on before the CTC is set going"
            budget = max(1, self.next_int - self.t) if m.iff1 and self.next_int is not None else 4096
            if end is not None:
                budget = max(1, min(budget, end - self.t))
            m.ticks_to_stop = budget
            ev = m.run()
            self.t += budget - m.ticks_to_stop
            if not ev & 1:
                continue
            pc = m.pc
            if pc in self.nextregs:
                op = m.memory[pc + 1]
                if op == 0x91:
                    self.nextreg(m.memory[pc + 2], m.memory[pc + 3])
                    m.pc = pc + 4
                    self.t += 20
                else:
                    self.nextreg(m.memory[pc + 2], m.a)
                    m.pc = pc + 3
                    self.t += 17
            elif pc in self.muls:
                m.de = (m.d * m.e) & 0xFFFF
                m.pc = pc + 2
                self.t += 8
            elif pc == 0x0008:
                self.esxdos()
            elif pc == L["idle"]:
                self.ret()
                if m.iff1 and self.next_int is not None and self.t < self.next_int:
                    self.t = self.next_int if end is None else min(self.next_int, end)
            elif pc == L["frame_done"]:
                self.frames += 1
                self.ret()
            elif pc == SENTINEL or pc == self.stop_at:
                return
            else:
                raise AssertionError(f"stopped at {pc:04X}")

    def call(self, addr, a=None, ints=False):
        """a routine, as if called (interrupts off unless ints)"""
        m = self.m
        pc, iff = m.pc, m.iff1           # (then on from where the program was)
        if a is not None:
            m.a = a
        m.iff1 = m.iff2 = 1 if ints else 0
        m.sp = (m.sp - 2) & 0xFFFF
        m.memory[m.sp] = SENTINEL & 0xFF
        m.memory[(m.sp + 1) & 0xFFFF] = SENTINEL >> 8
        m.pc = addr
        self.run()
        m.pc = pc
        m.iff1 = m.iff2 = iff

    def press(self, *names, hold=None, after=0.0):
        """keys held until the program has seen them (two of its main loop's
        rounds), or for `hold` seconds; then let go until it has seen that,
        then `after` seconds more"""
        keys = set()
        for n in names:
            keys |= set(CURSOR.get(n, (n,)))
        self.keys = keys
        if hold is None:
            f = self.frames
            self.run(until=lambda: self.frames >= f + 2)
        else:
            self.run(hold)
        self.keys = set()
        f = self.frames
        self.run(until=lambda: self.frames >= f + 2)
        if after:
            self.run(after)

    # ---- the screen
    def screen(self):
        """Layer 2's 320x256 as RGB (the Next's 9-bit colours)"""
        assert self.l2_on and (self.reg[0x70] >> 4) & 3 == 1 and self.clip == [0, 159, 0, 255], "Layer 2's set-up"
        bank = self.reg[0x12]
        data = b"".join(bytes(self.page(2 * bank + k)) for k in range(10))
        cols = []
        for c in self.pal:
            r, g, b = c >> 6, (c >> 3) & 7, c & 7
            cols.append(bytes(((r * 255 + 3) // 7, (g * 255 + 3) // 7, (b * 255 + 3) // 7)))
        rgb = bytearray(320 * 256 * 3)
        for x in range(320):
            col = data[x * 256:(x + 1) * 256]
            for y in range(256):
                o = (y * 320 + x) * 3
                rgb[o:o + 3] = cols[col[y]]
        return bytes(rgb)

    def shot(self, path):
        """the screen as the program left it at its main loop's last round"""
        from PIL import Image
        f = self.frames
        self.run(until=lambda: self.frames > f)
        Image.frombytes("RGB", (320, 256), self.screen()).resize((640, 512), Image.NEAREST).save(path)

    def level_buffer(self):
        """the 1600 x 160 level buffer, a column at a time"""
        out = bytearray()
        for x in range(1600):
            p = self.page(LVL_PAGE + x // LVL_COLS)
            o = (x % LVL_COLS) * 160
            out += p[o:o + 160]
        return bytes(out)


def started(build, L):
    """the program, run to its main loop (the first screen up)"""
    nx = Next(build / "sd" / "LEMVIEW" / "LEMVIEW.NEX", L, build / "sd" / "LEMVIEW")
    nx.stop(L["main_loop"])
    nx.run()
    nx.stop_at = None
    nx.m.clear_breakpoint(L["main_loop"])
    return nx


# ------------------------------------------------------------------ 1: the driver

def sn_apply(regs, latch, v):
    """an SN76496 byte, as the chip takes it: (regs, latch) after"""
    if v & 0x80:
        latch = (v >> 4) & 7
        if latch in (0, 2, 4):
            regs[latch] = (regs[latch] & 0x3F0) | (v & 15)
        else:
            regs[latch] = v & 15
    elif latch in (0, 2, 4):
        regs[latch] = (regs[latch] & 15) | ((v & 0x3F) << 4)
    else:
        regs[latch] = v & 15
    return latch


def driver(build, L):
    from extract_music import Driver
    nx = started(build, L)
    blob = (build / "sd" / "LEMVIEW" / "LEM_GFX" / "DRIVER.BIN").read_bytes()
    ref = Driver(blob[:21702], "sn76496")
    for k in range(3):                         # the Z80's driver block afresh, as the original's
        nx.set_page(16 + k, blob[k * PAGE:(k + 1) * PAGE].ljust(PAGE, b"\0"))
    sn = L["sn_regs"]
    nx.m.memory[sn:sn + 16] = struct.pack("<8H", 0, 15, 0, 15, 0, 15, 0, 15)
    nx.m.memory[L["sn_latch"]] = 0
    regs, latch = [0, 15, 0, 15, 0, 15, 0, 15], 0
    scale = nx.word("ay_scale")
    np_ = nx.m.memory[L["ay_noise_np"]]
    vt = bytes(nx.m.memory[L["ay_vol_tab"]:L["ay_vol_tab"] + 16])
    seg = 0x1000 * 16                          # extract_music.SEG

    def step(what, n=0):
        nonlocal latch
        ref.writes = []
        if what == "tick":
            ref.call(0)
            nx.call(L["drv_tick"])
        elif what == "stop":
            ref.call(2)
            nx.call(L["drv_stop"])
        else:
            ref.call(3 if what == "tune" else 4, n)
            nx.call(L["drv_tune" if what == "tune" else "drv_effect"], a=n)
        for (v,) in ref.writes:
            latch = sn_apply(regs, latch, v)

    def compare(label, t):
        mine = bytes(nx.page(16)) + bytes(nx.page(17)) + bytes(nx.page(18))
        theirs = bytes(ref.u.mem_read(seg, DRV_LEN))
        if mine[:DRV_LEN] != theirs:
            i = next(k for k in range(DRV_LEN) if mine[k] != theirs[k])
            raise AssertionError(f"{label}: the driver's block differs after tick {t}, first at {i:04X}h: "
                                 f"{mine[i:i + 8].hex()} / {theirs[i:i + 8].hex()}")
        got = list(struct.unpack("<8H", bytes(nx.m.memory[sn:sn + 16])))
        assert got == regs, f"{label}: the SN's registers differ after tick {t}: {got} / {regs}"
        if t == 0:
            return
        ay0, ay1 = nx.ay[0], nx.ay[1]
        for c in range(3):
            p = (regs[2 * c] or 1024) * scale + 0x4000 >> 15
            assert ay0[2 * c] == p & 255 and ay0[2 * c + 1] == p >> 8, f"{label}: AY period {c} after tick {t}"
            assert ay0[8 + c] == vt[15 - regs[2 * c + 1]], f"{label}: AY volume {c} after tick {t}"
        assert ay0[7] == 0x38 and ay1[7] == 0x37 and ay1[6] == np_, f"{label}: the AY mixers after tick {t}"
        assert ay1[8] == vt[15 - regs[7]], f"{label}: the noise's volume after tick {t}"

    total = 0
    runs = [("tune", n, 2600) for n in range(1, 22)] + [("effect", n, 400) for n in range(1, 19)]
    for what, n, ticks in runs:
        step("stop")
        if what == "effect":                   # (as the viewer: the row's count to run out at once)
            nx.m.memory[DRV + 0x07A0] = 1
            ref.u.mem_write(seg + 0x07A0, b"\x01")
        step(what, n)
        compare(f"{what} {n}", 0)
        for t in range(1, ticks + 1):
            step("tick")
            compare(f"{what} {n}", t)
        total += ticks
    print(f"1. the driver: 21 tunes ({2600 / VGA_HZ:.0f} s each) and 18 effects, {total} ticks: "
          f"its block, the SN's registers and the AY the same after every one (AY scale {scale}/32768)")


# ------------------------------------------------------------------ 2: the timer

def timer(build, L):
    nx = started(build, L)
    for tandy, hz in ((0, VGA_HZ), (1, TANDY_HZ)):
        nx.call(L["set_drv_rate"], a=tandy, ints=True)
        d0, v0, t0 = nx.word("dticks"), nx.word("vframes"), nx.t
        nx.run(20)
        secs = (nx.t - t0) / CPU_HZ
        d, v = (nx.word("dticks") - d0) / secs, (nx.word("vframes") - v0) / secs
        assert abs(d - hz) < 0.1 and abs(v - VGA_HZ) < 0.1, f"the ticks: {d:.3f}, the frames {v:.3f} a second"
        print(f"2. the timer: {d:.3f} driver ticks a second ({'Tandy' if tandy else 'VGA'} {hz:.3f}), {v:.3f} VGA frames")


# ------------------------------------------------------------------ 3: the levels

def bank_items(data, hs):
    """an item bank's items: (w, h, column-major bytes)"""
    n = struct.unpack_from("<H", data, 28)[0]
    out = []
    for i in range(n):
        w, h, o0, o1, o2 = data[hs + 6 * i:hs + 6 * i + 5]
        o = o0 | o1 << 8 | o2 << 16
        out.append((w, h, data[o:o + w * h]))
    return out


def render_index(rec, styles, specs, frames=None):
    """the level buffer as the rules in src/gfx.asm make it, in Python: 1600 x
    160 (the game's x 16-1615), a column at a time, each byte a colour 0-15.
    The rules are vgalemmi.exe's: the terrain as its 374Fh and 7C67h read the
    level, the objects as its 7BB8h draws them on the screen, and how its
    drawing routine (8822h) puts each kind; "terrain" is a colour of 8-15.
    frames: each object's frame (as the game has them at the moment); none:
    the frame it starts on."""
    W, H = 1600, 160
    buf = bytearray(W * H)
    hdr = struct.unpack_from(">16H", rec, 0)
    gs, special = hdr[13] & 255, hdr[14] & 255
    sty, items = styles[gs]
    if special:
        sp = specs[special - 1]
        for x in range(W):
            o = (x // LVL_COLS) * PAGE + (x % LVL_COLS) * 160
            buf[x * H:(x + 1) * H] = sp[o:o + 160]

    def draw(item, X, Y, flip, mode):
        w, h, px = items[item]
        for c in range(w):
            x = X + c
            if not 0 <= x < W:
                continue
            for r in range(h):
                v = px[c * h + (h - 1 - r if flip else r)]
                y = Y + r
                if not 0 <= y < H:
                    continue
                a = x * H + y
                terr = buf[a] & 8
                if mode == "behind":            # its rectangle where there's no terrain
                    if not terr:
                        buf[a] = 0 if v == 0xFF else v
                elif v == 0xFF:
                    continue
                elif mode == "over":
                    buf[a] = v
                elif mode == "under":
                    if not terr:
                        buf[a] = v
                elif mode == "erase":
                    buf[a] = 0
                elif mode == "on terrain":      # colour 4, or 5 where the object's is odd
                    if terr:
                        buf[a] = 4 | (v & 1)

    for i in range(400):
        v = struct.unpack_from(">I", rec, 0x120 + 4 * i)[0]
        if v >> 16 == 0xFFFF:                   # the list ends here
            break
        y9 = (v >> 7) & 0x1FF
        item = struct.unpack_from("<H", sty, 32 + 2 * (v & 0x3F))[0]
        if item == 0xFFFF:
            continue
        mode = "under" if v >> 31 else "erase" if v >> 29 & 1 else "over"
        draw(item, ((v >> 16) & 0x1FFF) - 16, (y9 - 512 if y9 & 0x100 else y9) - 4, v >> 30 & 1, mode)
    for i in range(32):
        x, y, oid, mod, ud = struct.unpack_from(">hhHBB", rec, 0x20 + 8 * i)
        if x == 0 or oid >= 16:
            continue
        first = struct.unpack_from("<H", sty, 160 + 2 * oid)[0]
        if first == 0xFFFF:
            continue
        start, nframes = sty[192 + 28 * oid + 2], sty[192 + 28 * oid + 3]
        fr = frames[i] if frames else start if start < nframes else 0
        mode = "on terrain" if mod & 0x40 else "behind" if mod & 0x80 else "over"
        draw(first + fr, x - 16, y, ud & 0x80, mode)
    return bytes(buf), gs, special


def level_pal(rec, fixed, styles, specs):
    """the level's 16 colours (VGA 6-bit): 0-6 fixed, 7 and 8-15 the style's or
    the special picture's 8, whose first is dark yellow (the game's 1A7Bh)"""
    hdr = struct.unpack_from(">16H", rec, 0)
    gs, special = hdr[13] & 255, hdr[14] & 255
    cust = bytearray(specs[special - 1][-24:] if special else styles[gs][0][4:28])
    if special:
        cust[0:3] = bytes((31, 31, 0))
    cust = [tuple(cust[k:k + 3]) for k in range(0, 24, 3)]
    return [tuple(fixed[k:k + 3]) for k in range(0, 21, 3)] + [cust[0]] + cust


GAME_TICKS = 30         # the moment the game's levels are looked at: faded in, the trapdoors still shut


def game_level(args):
    """the original vgalemmi.exe, run by Original_IBM/tools/lemsim.py, at
    level n: GAME_TICKS ticks after it starts, its view at each of five
    scroll positions (16, 336, 656, 976 and 1280, the game's whole range),
    redrawn by its own routine (410Fh, as a click on the minimap) and its game
    loop run to just after it has drawn the objects (01BCh). Returns the
    screen's level area for the game's x 16-1599 (160 rows of 1584), its 16
    colours and each object's frame then."""
    game, n = args
    import dos_trace
    dos_trace.GAME = str(game)
    import lemsim as LS
    if not hasattr(game_level, "menu"):
        s = LS.Sim("-v -a", keys=[0x0D])
        LS.run_until(s, [0x445B])
        game_level.menu = (s, LS.snapshot(s))
    s, menu = game_level.menu
    LS.restore(s, menu)
    LS.start_level(s, n)
    LS.tick(s, GAME_TICKS)
    at = LS.snapshot(s)
    v = s.vga
    pal = [v.dac[v.attr[i]] for i in range(16)]
    rows = [bytearray(1584) for _ in range(160)]
    frames = None
    for scroll in (16, 336, 656, 976, 1280):
        LS.restore(s, at)
        s.ww(0, scroll)
        s.ww(2, scroll >> 3)
        ss, sp = s.r(LS.UC_X86_REG_SS), (s.r(LS.UC_X86_REG_SP) - 2) & 0xFFFF
        s.u.mem_write(ss * 16 + sp, struct.pack("<H", 0x01A3))     # call 410Fh from the game loop's 01A3h
        s.w(LS.UC_X86_REG_SP, sp)
        s.w(LS.UC_X86_REG_IP, 0x410F)
        assert LS.run_until(s, [0x01A3]) == 0x01A3 and LS.run_until(s, [0x01BC]) == 0x01BC
        assert s.rw(0) == scroll
        page = s.rw(0x1F76) + s.rw(0x1F7A)      # the page being drawn, 352 pixels a row; the view from its 16th
        for r in range(160):
            row = v.pixel_row(page + r * 0x2C, 0x2C)
            rows[r][scroll - 16:scroll + 304] = bytes(row[16:336])
        fr = [s.rb(0x17CB + 0x1C * i + 2) for i in range(32)]
        assert frames in (None, fr)
        frames = fr
    return n, b"".join(rows), pal, frames


def levels(build, L, game):
    from multiprocessing import Pool
    gfx = build / "sd" / "LEMVIEW" / "LEM_GFX"
    styles = {}
    for gs in range(5):
        d = (gfx / f"STYLE{gs}.BIN").read_bytes()
        styles[gs] = (d[:1024], bank_items(d, 1024))
    specs = [(gfx / f"SPEC{n}.BIN").read_bytes() for n in range(4)]
    fixed = (gfx / "LEMMINGS.BIN").read_bytes()[4:25]
    pal6to3 = [(v * 7 + 31) // 63 for v in range(64)]
    nx = started(build, L)
    recs = []
    for n in range(120):                        # the program's levels: as the model's
        nx.m.memory[L["lv_num"]] = n
        nx.call(L["lv_load"])
        nx.call(L["lv_redraw"])
        rec = (gfx / f"L{n:03d}.LVL").read_bytes()
        recs.append(rec)
        mine = nx.level_buffer()
        want, gs, special = render_index(rec, styles, specs)
        if mine != want:
            i = next(k for k in range(len(mine)) if mine[k] != want[k])
            raise AssertionError(f"level {n}: the level buffer differs from the model at x {i // 160}, y {i % 160}: "
                                 f"{mine[i]} / {want[i]}")
        cols = [pal6to3[r] << 6 | pal6to3[g] << 3 | pal6to3[b] for r, g, b in level_pal(rec, fixed, styles, specs)]
        assert nx.pal[:16] == cols, f"level {n}: the colours"
    # the model against the original game, running
    with Pool() as pool:
        for n, screen, pal, frames in pool.imap_unordered(game_level, [(game, n) for n in range(120)]):
            want = level_pal(recs[n], fixed, styles, specs)
            assert pal == want, f"level {n}: the game's colours are {pal}, the model's {want}"
            model, gs, special = render_index(recs[n], styles, specs, frames)
            for y in range(160):
                for x in range(1584):
                    if model[x * 160 + y] != screen[y * 1584 + x]:
                        raise AssertionError(f"level {n}: the game shows colour {screen[y * 1584 + x]} at x {x}, "
                                             f"y {y}; the model {model[x * 160 + y]}")
    print(f"3. the levels: all 120 level buffers and colours as the model's, and the model "
          f"pixel for pixel the original game's ({GAME_TICKS} ticks in, the game's x 16-1599)")


# ------------------------------------------------------------------ 4: the screens

def screens(build, L):
    out = build / "shots"
    out.mkdir(exist_ok=True)
    nx = started(build, L)
    nx.run(0.3)
    nx.shot(out / "1_level_fun1.png")
    nx.press("RIGHT", hold=1.0)
    nx.shot(out / "1_level_fun1_scrolled.png")
    for _ in range(21):                          # Fun 22, a special level
        nx.press("DOWN", after=0)
    nx.run(0.3)
    nx.shot(out / "1_level_fun22.png")
    nx.press("2")
    nx.run(0.5)
    nx.shot(out / "2_lemmings_walking.png")
    for _ in range(4):
        nx.press("DOWN", after=0)
    nx.run(0.4)
    nx.shot(out / "2_lemmings_digging.png")
    for _ in range(5):
        nx.press("UP", after=0)
    nx.run(0.3)
    nx.shot(out / "2_lemmings_skill_panel.png")
    nx.press("UP", after=0.3)
    nx.shot(out / "2_lemmings_exploding.png")
    nx.press("3")
    nx.shot(out / "3_terrain_style0.png")
    nx.press("RIGHT")
    nx.press("DOWN")
    nx.shot(out / "3_terrain_style1.png")
    nx.press("4")
    nx.run(0.3)
    nx.shot(out / "4_objects_style1.png")
    nx.press("DOWN")
    nx.run(0.3)
    nx.shot(out / "4_objects_style1_next.png")
    nx.press("5")
    nx.shot(out / "5_special_1.png")
    nx.press("DOWN")
    nx.press("RIGHT", hold=1.5)
    nx.shot(out / "5_special_2.png")
    nx.press("6")
    for _ in range(5):
        nx.press("DOWN", after=0)
    nx.press("ENTER", after=2.0)
    nx.shot(out / "6_music_lemming1.png")
    d0 = nx.word("dticks")
    nx.run(1.0)
    assert nx.word("dticks") - d0 in (70, 71), "the driver ticks while the music screen runs"
    assert any(nx.ay[0][8:11]), "the tune is heard"
    nx.press("3")                               # a style loads with the tune playing:
    for _ in range(4):                          # it goes on meanwhile (sys.asm, lf_breathe)
        d0, t0 = nx.word("dticks"), nx.t
        nx.press("RIGHT", after=0)
        want = (nx.t - t0) / CPU_HZ * VGA_HZ
        assert abs(nx.word("dticks") - d0 - want) < 2, "the driver ticks while a file loads"
    nx.press("6")
    nx.press("SPACE")
    assert not any(nx.ay[0][8:11]) and not nx.ay[1][8], "Space: silence"
    nx.press("RIGHT")
    nx.press("ENTER", after=0.3)
    nx.shot(out / "6_music_effect.png")
    print(f"4. the screens: {len(list(out.glob('*.png')))} pictures in {out}")


def main():
    build = Path(sys.argv[1]) if len(sys.argv) > 1 else HERE.parent / "build"
    game = Path(sys.argv[2]) if len(sys.argv) > 2 else HERE.parent.parent.parent / "Original_IBM" / "Game_Files"
    L = load_map(build / "main.map")
    which = sys.argv[3].split(",") if len(sys.argv) > 3 else ["driver", "timer", "levels", "screens"]
    if "driver" in which:
        driver(build, L)
    if "timer" in which:
        timer(build, L)
    if "levels" in which:
        levels(build, L, game)
    if "screens" in which:
        screens(build, L)
    print("all checks passed")


if __name__ == "__main__":
    main()
