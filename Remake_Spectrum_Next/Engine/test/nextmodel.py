"""
Lemmings (1991) - Spectrum Next engine
Dec 2026 using Claude Opus 5.5
"Guided" by Brett Hallen

nextmodel.py: the viewer's model of the Next (../../Viewer/test/run_nex.py:
the Z80, the MMU, NEXTREG and MUL, Layer 2, the CTC and IM2, esxDOS's file
calls) with what the engine uses besides: the hardware sprites (4-bit
patterns, the attribute and pattern ports), Layer 2's X scroll, the copper's
list (its WAITs and MOVEs to the scroll), the sprites' palette and a
Kempston mouse.
"""
import struct
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent.parent / "Viewer" / "test"))
import run_nex                                  # noqa: E402
from run_nex import Next, load_map, ROM, PAGE   # noqa: E402

KEYMAP = dict(run_nex.KEYMAP)
for k, v in {"Q": (0xFB, 0), "A": (0xFD, 0), "O": (0xDF, 1), "P": (0xDF, 0), "M": (0x7F, 2),
             "N": (0x7F, 3), "B": (0x7F, 4), "SYM": (0x7F, 1), "H": (0xBF, 4), "K": (0xBF, 2),
             "Z": (0xFE, 1), "X": (0xFE, 2)}.items():
    KEYMAP[k] = v
for row, keys in ((0xFE, "?ZXCV"), (0xFD, "ASDFG"), (0xFB, "QWERT"), (0xDF, "POIUY"),
                  (0xBF, "?LKJH"), (0x7F, "??MNB")):      # (every letter, for the access codes)
    for bit, k in enumerate(keys):
        if k != "?":
            KEYMAP[k] = (row, bit)
run_nex.KEYMAP.update(KEYMAP)


class EngineNext(Next):
    def __init__(self, nex, labels, sd):
        super().__init__(nex, labels, sd)
        for a in self.nextregs | self.muls:     # (the viewer's model looks from A000h)
            self.m.clear_breakpoint(a)
        self.nextregs, self.muls = self._find_ed(0x8000, labels["code_end"])
        ov = bytes(self.pages[6]) + bytes(self.pages[7])    # the overlay (pages 6-7, run at 4000h)
        n = labels["ov_end"] - 0x4000
        self.nextregs |= {0x4000 + i for i in range(n - 1) if ov[i] == 0xED and ov[i + 1] in (0x91, 0x92)}
        self.muls |= {0x4000 + i for i in range(n - 1) if ov[i] == 0xED and ov[i + 1] == 0x30}
        for a in self.nextregs | self.muls:
            self.m.set_breakpoint(a)
        self.spr_attr = [[0] * 5 for _ in range(128)]
        self.spr_pat = bytearray(16384)
        self.spr_sel = 0
        self.spr_attr_i = 0
        self.spr_pat_i = 0
        self.spr_pal = [0] * 256
        self.copper = bytearray(2048)
        self.cop_i = 0
        self.mouse = [0x80, 0x80, 0xFF]         # x, y, buttons (FFh: none pressed)
        self.mouse_present = False

    def remap(self, s, p):
        """(a page in two slots at once is the same memory on the Next: the model
        keeps a copy in each, so one written through goes to the other's when
        either is mapped away)"""
        old = self.mmu[s]
        super().remap(s, p)
        if old != ROM and old != p:
            for s2 in range(8):
                if s2 != s and self.mmu[s2] == old:
                    self._load(s2)

    def nextreg(self, r, v):
        if r == 0x44 and self.pal_half is not None and (self.reg.get(0x43, 0) >> 4) & 7 == 2:
            self.spr_pal[self.pal_i & 255] = (self.pal_half << 1) | (v & 1)
            self.pal_i += 1
            self.pal_half = None
            return
        if r == 0x60:
            self.copper[self.cop_i & 2047] = v
            self.cop_i += 1
        elif r == 0x61:
            self.cop_i = (self.cop_i & 0x700) | v
        elif r == 0x62:
            self.cop_i = (self.cop_i & 0xFF) | ((v & 7) << 8)
        super().nextreg(r, v)

    def port_in(self, port):
        if port == 0x253B and 0x50 <= self.sel <= 0x57:   # the MMU: the page in the slot
            return self.mmu[self.sel - 0x50] & 0xFF
        if port == 0x253B and self.sel in (0x1E, 0x1F):    # the video line: 312 a frame, 64 us each
            line = (self.t // 1792) % 312
            return line >> 8 if self.sel == 0x1E else line & 0xFF
        if port in (0xFBDF, 0xFFDF, 0xFADF):
            if not self.mouse_present:
                return 0xFF
            return self.mouse[{0xFBDF: 0, 0xFFDF: 1, 0xFADF: 2}[port]] & 0xFF
        return super().port_in(port)

    def port_out(self, port, v):
        if port == 0x303B:
            self.spr_sel = v
            self.spr_attr_i = (v & 0x7F) * 5
            self.spr_pat_i = (v & 0x3F) * 256 + (128 if v & 0x80 else 0)
        elif port & 0xFF == 0x57:
            i = self.spr_attr_i
            n, k = divmod(i, 5)
            if n < 128:
                self.spr_attr[n][k] = v
            # (a sprite whose attribute 3 has bit 6 clear takes 4 bytes)
            self.spr_attr_i += 1 if k != 3 or v & 0x40 else 2
        elif port & 0xFF == 0x5B:
            self.spr_pat[self.spr_pat_i & 16383] = v
            self.spr_pat_i += 1
        else:
            super().port_out(port, v)

    # ---- the screen
    def scroll_rows(self):
        """Layer 2's X offset for each of its 256 rows, from the copper's list
        (its WAITs on lines, Layer 2's row = the line + 32)"""
        base = self.reg.get(0x16, 0) | (self.reg.get(0x71, 0) & 1) << 8
        ctrl = self.reg.get(0x62, 0) >> 6
        if ctrl != 3:
            return [base] * 256
        cur = {0x16: self.reg.get(0x16, 0), 0x71: self.reg.get(0x71, 0)}
        events = []
        line = -1
        for i in range(0, 2048, 2):
            hi, lo = self.copper[i], self.copper[i + 1]
            if hi == 0xFF and lo == 0xFF:
                break
            if hi & 0x80:
                # (a MOVE after a WAIT is seen from the next line on: the hardware
                # takes a line's offset before the line starts, as a real Next showed)
                line = ((hi & 1) << 8) | lo
                line += 1
            else:
                events.append((line, hi & 0x7F, lo))
        # the list runs from the frame's start: its values at the end hold over the top border
        for line, r, v in events:
            cur[r] = v
        start = dict(cur)
        offs = []
        for row in range(256):
            ln = row - 32
            vals = dict(start)
            for line, r, v in events:
                if line <= ln and ln >= 0:
                    vals[r] = v
            offs.append(vals[0x16] | (vals[0x71] & 1) << 8)
        return offs

    def screen(self):
        """Layer 2 (scrolled) and the sprites, as RGB"""
        bank = self.reg[0x12]
        data = b"".join(bytes(self.page(2 * bank + k)) for k in range(10))

        def rgb(c):
            r, g, b = c >> 6, (c >> 3) & 7, c & 7
            return bytes(((r * 255 + 3) // 7, (g * 255 + 3) // 7, (b * 255 + 3) // 7))
        cols = [rgb(c) for c in self.pal]
        scols = [rgb(c) for c in self.spr_pal]
        if (self.reg.get(0x70, 0) >> 4) & 3 == 2:      # 640 x 256, 4 bits a pixel
            po = (self.reg.get(0x70, 0) & 15) << 4
            out = bytearray(640 * 256 * 3)
            for y in range(256):
                for bc in range(320):
                    b = data[bc * 256 + y]
                    o = (y * 640 + bc * 2) * 3
                    out[o:o + 3] = cols[po + (b >> 4)]
                    out[o + 3:o + 6] = cols[po + (b & 15)]
            return bytes(out)
        offs = self.scroll_rows()
        out = bytearray(320 * 256 * 3)
        for y in range(256):
            off = offs[y]
            for x in range(320):
                c = (x + off) % 320
                o = (y * 320 + x) * 3
                out[o:o + 3] = cols[data[c * 256 + y]]
        if self.reg.get(0x15, 0) & 1:
            for n in range(128):
                a = self.spr_attr[n]
                if not a[3] & 0x80:
                    continue
                sx = a[0] | (a[2] & 1) << 8
                sy = a[1] | ((a[4] & 1) << 8 if a[3] & 0x40 else 0)
                four = a[3] & 0x40 and a[4] & 0x80
                assert four, "the engine's sprites are 4-bit"
                pat = ((a[3] & 0x3F) << 1) | ((a[4] >> 6) & 1)
                po = (a[2] >> 4) << 4
                for r in range(16):
                    for k in range(16):
                        b = self.spr_pat[pat * 128 + r * 8 + k // 2]
                        v = (b >> 4) if k % 2 == 0 else b & 15
                        if v == (self.reg.get(0x4B, 0xE3) & 15):
                            continue
                        x, y = (sx + k) & 511, sy + r     # (x wraps at 512)
                        if 0 <= x < 320 and 0 <= y < 256:
                            o = (y * 320 + x) * 3
                            out[o:o + 3] = scols[po + v]
        return bytes(out)

    def shot(self, path, scale=2):
        from PIL import Image
        if (self.reg.get(0x70, 0) >> 4) & 3 == 2:
            Image.frombytes("RGB", (640, 256), self.screen()).resize((640 * scale // 2, 256 * scale), Image.NEAREST).save(path)
            return
        Image.frombytes("RGB", (320, 256), self.screen()).resize((320 * scale, 256 * scale), Image.NEAREST).save(path)


def booted(build, sd):
    """the engine as it starts, to its menu"""
    L = load_map(build / "main.map")
    return EngineNext(build / "LEMMINGS.NEX", L, sd), L


def started(build, sd, level=0, stop="main_loop"):
    """the engine run until it's playing level `level` (its main loop); sd is the
    LEMMINGS folder lemconv wrote, where LEMMINGS.NEX runs"""
    L = load_map(build / "main.map")
    nx = EngineNext(build / "LEMMINGS.NEX", L, sd)
    nx.m.memory[L["start_level"]] = level
    nx.stop(L[stop])
    nx.run()
    nx.stop_at = None
    nx.m.clear_breakpoint(L[stop])
    return nx, L
