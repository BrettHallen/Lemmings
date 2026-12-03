#!/usr/bin/env python3
"""
Lemmings (1991) - Spectrum Next asset viewer
Dec 2026 using Claude Opus 5.5
"Guided" by Brett Hallen

convert.py: reads your own copy of PC Lemmings (Original_IBM/Game_Files) and
writes everything the viewer needs, in the Next's shapes:

  OUT/sd/LEMVIEW/LEM_GFX/DRIVER.BIN
                              tandysnd.dat decompressed: the Tandy 1000 music
                              driver, its 21 tunes and 18 effects, as one 8086
                              code-and-data block, padded to 5960h (the driver
                              uses memory past the file's end). The Z80 port of
                              the driver (src/tandy.asm) runs on this very block.
  OUT/tables.asm              the tables the program works from: the CTC steps
                              for 70.086 and 59.923 Hz, the AY's period scale and
                              noise period for each video timing, the AY volume
                              for each SN76496 attenuation, VGA 6-bit colour to
                              the Next's 3 bits
  OUT/sd/LEMVIEW/LEM_GFX/     the files the viewer reads from the SD card:
      LEMMINGS.BIN            main.dat: the 30 lemming animations, the skill
                              panel, the in-level colours 0-6
      STYLE0.BIN-STYLE4.BIN   groundNo.dat + vgagrN.dat: a style's terrain
                              pieces, its objects' frames, its 8 colours and its
                              object records
      SPEC0.BIN-SPEC3.BIN     vgaspecN.dat: a special level's picture, already
                              in the level buffer's shape, and its colours
      L000.LVL-L119.LVL       the 120 levels in the game's order (Fun 1-30,
                              Tricky, Taxing, Mayhem), each the 2048-byte level
                              record as the game sees it: the layout from
                              levelNNN.dat, its header and title from
                              oddtable.dat where the level order table says so
  OUT/preview/                PNGs of what the converted files hold (a check)

The decoding comes from ../../../Original_IBM/tools (lemdat.py, pklite.py and
extract_graphics.py, whose formats are written up in
Original_IBM/docs/graphics_formats.md); this only puts the result into the
Next's shapes. The game's files are only read.

Item banks (LEMMINGS.BIN, STYLEn.BIN): a header, a table of items (6 bytes
each: width, height, a 24-bit offset in the file, 0), then each item's pixels
a column at a time (Layer 2's own order), a byte a pixel: the game's colour
number, or FFh where it is see-through.

Usage: python3 convert.py [GAME_FILES] [OUT]
       (defaults: ../../../Original_IBM/Game_Files and ../build)
"""
import math
import os
import struct
import sys
import zlib
from pathlib import Path

HERE = Path(__file__).resolve().parent
ORIG_TOOLS = HERE.parent.parent.parent / "Original_IBM" / "tools"
sys.path.insert(0, str(ORIG_TOOLS))
import lemdat                       # noqa: E402  (the .DAT decompressor)
import pklite                       # noqa: E402  (unpacks vgalemmi.exe)
import extract_graphics as EG       # noqa: E402  (the graphics decoders)

T = 0xFF                            # see-through
LEVEL_W, LEVEL_H = 1600, 160
COLS_PER_PAGE = 51                  # level buffer: 51 columns of 160 bytes in each 8K page
LEVEL_PAGES = 32
PAGE = 8192

# vgalemmi.exe's level order table (unpacked image, DS:54EEh): game_files.md section 4
LEVEL_ORDER = 0xEF7E

# --------------------------------------------------------------- the sound tables

CHIP_HZ = 3579545.0                 # the Tandy 1000's SN76496
VGA_HZ = 25175000 / 800 / 449       # 70.086: the driver's tick with the VGA game (extract_music.py)
TANDY_HZ = 14318180 / 912 / 262     # 59.923: on a Tandy 1000's own display
# the CTC's (and the CPU's) clock for each video timing (NextReg 11h bits 2-0):
# VGA 0-6 and HDMI, as the Defender of the Crown ports use
CLOCKS = [28.0e6, 28.571429e6, 29.464286e6, 30.0e6, 31.0e6, 32.0e6, 33.0e6, 27.0e6]
CTC_PERIOD = 256 * 64               # CTC 0: prescaler 256, time constant 64
# the AY's 16 levels (measured AY-3-8910, as the Defender of the Crown ports)
AY_LEVELS = [0.0, 0.0106, 0.0150, 0.0222, 0.0320, 0.0466, 0.0665, 0.1039,
             0.1237, 0.1986, 0.2803, 0.3548, 0.4702, 0.6030, 0.7530, 1.0]


def ay_volume(att):
    """SN76496 attenuation (2 dB a step, 15 off) to the AY level nearest in loudness"""
    if att >= 15:
        return 0
    amp = 10 ** (-2.0 * att / 20.0)
    return min(range(1, 16), key=lambda k: abs(math.log(AY_LEVELS[k]) - math.log(amp)))


def tables_asm():
    lines = ["; made by tools/convert.py: the timer, the AY and the colours"]
    def words(name, vals, note):
        lines.append(f"; {note}")
        lines.append(f"{name}: dw " + ", ".join(str(v) for v in vals))
    def bytes_(name, vals, note):
        lines.append(f"; {note}")
        lines.append(f"{name}: db " + ", ".join(str(v) for v in vals))
    # each CTC period, in 65536ths of a tick at 70.086 Hz and at 59.923 Hz
    words("steps_vga", [round(65536 * VGA_HZ * CTC_PERIOD / c) for c in CLOCKS],
          "each CTC period in 65536ths of a VGA frame (70.086 Hz), by video timing")
    words("steps_tandy", [round(65536 * TANDY_HZ * CTC_PERIOD / c) for c in CLOCKS],
          "the same for a Tandy 1000's frame (59.923 Hz)")
    # SN: f = CHIP/(32 n); AY: f = (clk/16)/(16 p)  ->  p = n * 2 (clk/16) / CHIP
    words("ay_scales", [round(2 * (c / 16) / CHIP_HZ * 32768) for c in CLOCKS],
          "SN76496 tone register to AY period: p = n * scale / 32768, by video timing")
    # SN noise 0xE5: shift rate CHIP/1024 (n = 1); AY noise shift rate (clk/16)/(16 np)
    bytes_("ay_noise", [min(31, round((c / 16) / 16 / (CHIP_HZ / 1024))) for c in CLOCKS],
           "the AY noise period for the SN's noise at CHIP/1024 (the only rate the driver sets)")
    bytes_("ay_vol_tab", [ay_volume(15 - v) for v in range(16)],
           "the AY volume for each SN volume (15 - attenuation)")
    bytes_("pal_6to3", [(v * 7 + 31) // 63 for v in range(64)],
           "a VGA DAC level (0-63) to the Next's 3 bits")
    return "\n".join(lines) + "\n"


# --------------------------------------------------------------- item banks

class Bank:
    """items, each stored a column at a time, a byte a pixel (FFh see-through)"""

    def __init__(self, header_size):
        self.header_size = header_size
        self.items = []             # (w, h, column-major bytes)

    def add(self, rows, w, h):
        """rows: h lists of w values (None = see-through)"""
        data = bytearray()
        for x in range(w):
            for y in range(h):
                v = rows[y][x]
                data.append(T if v is None else v)
        assert w <= 255 and h <= 255
        self.items.append((w, h, bytes(data)))
        return len(self.items) - 1

    def build(self, header):
        assert len(header) <= self.header_size
        table_at = self.header_size
        data_at = table_at + 6 * len(self.items)
        table = bytearray()
        data = bytearray()
        for w, h, d in self.items:
            table += struct.pack("<BBI", w, h, data_at + len(data))[:5] + b"\0"
            data += d
        out = bytes(header).ljust(self.header_size, b"\0") + table + data
        assert len(out) < 1 << 24
        return out


def masked(img_rows, mask_rows, add=0):
    return [[(v + add) if m else None for v, m in zip(r, mr)] for r, mr in zip(img_rows, mask_rows)]


def zero_clear(img_rows):
    return [[v if v else None for v in r] for r in img_rows]


# --------------------------------------------------------------- the files

def lemmings_bin(game, fixed6):
    """LEMMINGS.BIN: header (256 bytes):
         +0  "LM"   +4  colours 0-6 (VGA 6-bit RGB, 21 bytes)
         +28 number of items (word)
         +32 30 animations: first item (word), frames, width, height, planes (6 bytes)
         +212 the skill panel's item (word)
       then the item table and the pixels"""
    sec = lemdat.load(os.path.join(game, "main.dat"))
    b = Bank(256)
    anims = []
    off = 0
    for name, nf, w, h, bpp in EG.LEMMING_ANIMS:
        first = len(b.items)
        for _ in range(nf):
            b.add(zero_clear(EG.planar(sec[0], off, w, h, bpp)), w, h)
            off += EG.plane_size(w, h, bpp)
        anims.append((first, nf, w, h, bpp))
    assert off == len(sec[0])
    # the panel is 320 wide: two items of 160 columns (an item's width is a byte)
    rows = EG.planar(sec[6], 0, 320, 40, 4)
    panel = b.add([r[:160] for r in rows], 160, 40)
    b.add([r[160:] for r in rows], 160, 40)
    hdr = bytearray(256)
    hdr[0:2] = b"LM"
    hdr[4:25] = fixed6[:21]
    struct.pack_into("<H", hdr, 28, len(b.items))
    for i, (first, nf, w, h, bpp) in enumerate(anims):
        struct.pack_into("<HBBBB", hdr, 32 + 6 * i, first, nf, w, h, bpp)
    struct.pack_into("<H", hdr, 212, panel)
    return b.build(hdr), anims, rows


def style_bin(game, gs):
    """STYLEn.BIN: header (1024 bytes):
         +0  "ST", style     +4  the 8 custom colours (VGA 6-bit RGB, 24 bytes)
         +28 number of items (word)
         +32 64 terrain pieces: item (word, FFFFh none)
         +160 16 objects: first frame's item (word, FFFFh none)
         +192 16 object records, 28 bytes each, as in groundNo.dat
       then the item table and the pixels"""
    blob = open(os.path.join(game, f"ground{gs}o.dat"), "rb").read()
    objs, terr, pals = EG.parse_ground(blob)
    terr_data, obj_data = lemdat.load(os.path.join(game, f"vgagr{gs}.dat"))
    b = Bank(1024)
    hdr = bytearray(1024)
    hdr[0:2] = b"ST"
    hdr[2] = gs
    hdr[4:28] = pals["vga_custom"]
    struct.pack_into("<64H", hdr, 32, *([0xFFFF] * 64))
    struct.pack_into("<16H", hdr, 160, *([0xFFFF] * 16))
    pieces = {}
    for t in terr:
        w, h = t["width"], t["height"]
        rows = masked(EG.planar(terr_data, t["image_offset"], w, h, 3),
                      EG.planar(terr_data, t["mask_offset"], w, h, 1), add=8)
        struct.pack_into("<H", hdr, 32 + 2 * t["index"], b.add(rows, w, h))
        pieces[t["index"]] = rows
    frames = {}
    for o in objs:
        w, h = o["width"], o["height"]
        first = len(b.items)
        frames[o["index"]] = []
        for f in range(o["frames"]):
            a = o["data_offset"] + f * o["frame_bytes"]
            rows = masked(EG.planar(obj_data, a, w, h, 4), EG.planar(obj_data, a + o["mask_offset"], w, h, 1))
            b.add(rows, w, h)
            frames[o["index"]].append(rows)
        struct.pack_into("<H", hdr, 160 + 2 * o["index"], first)
    hdr[192:192 + 448] = blob[0:448]
    struct.pack_into("<H", hdr, 28, len(b.items))
    return b.build(hdr), pieces, frames, objs, pals["vga_custom"]


def spec_bin(game, n):
    """SPECn.BIN: the level buffer as the special picture leaves it (32 pages,
    51 columns of 160 bytes in each; 0 empty, else 8 + the picture's colour),
    the picture at x = 304, then its 8 colours (VGA 6-bit RGB, 24 bytes)"""
    s = lemdat.load(os.path.join(game, f"vgaspec{n}.dat"))[0]
    p = 40
    rows = []
    for _ in range(4):
        chunk, p = EG.unrle(s, p)
        assert len(chunk) == 14400
        rows += EG.planar(chunk, 0, 960, 40, 3)
    assert p == len(s)
    buf = bytearray(LEVEL_PAGES * PAGE)
    for x in range(960):
        X = 304 + x
        o = (X // COLS_PER_PAGE) * PAGE + (X % COLS_PER_PAGE) * LEVEL_H
        for y in range(LEVEL_H):
            v = rows[y][x]
            if v:
                buf[o + y] = 8 + v
    last = (LEVEL_W - 1) // COLS_PER_PAGE * PAGE + (LEVEL_W - 1) % COLS_PER_PAGE * LEVEL_H + LEVEL_H
    return bytes(buf[:last]) + s[0:24], rows, s[0:24]


def levels_in_order(game, exe):
    """the 120 levels' records in the game's order, as vgalemmi.exe's own
    routine at 197Dh puts them together (game_files.md section 4)"""
    order = exe[LEVEL_ORDER:LEVEL_ORDER + 120]
    files = [lemdat.load(os.path.join(game, f"level{n:03d}.dat")) for n in range(10)]
    odd = open(os.path.join(game, "oddtable.dat"), "rb").read()
    assert len(odd) == 80 * 56
    out = []
    for v in order:
        layout, use_odd = (v - 1) >> 1, (v - 1) & 1
        rec = bytearray(files[layout >> 3][layout & 7])
        assert len(rec) == 2048
        if use_odd:
            e = odd[layout * 56:(layout + 1) * 56]
            rec[0:24] = e[0:24]
            rec[0x7E0:0x800] = e[24:56]
        out.append(bytes(rec))
    return out, order


# --------------------------------------------------------------- previews

def write_png(path, rgb, w, h):
    raw = b"".join(b"\0" + bytes(rgb[y * w * 3:(y + 1) * w * 3]) for y in range(h))

    def chunk(t, data):
        return struct.pack(">I", len(data)) + t + data + struct.pack(">I", zlib.crc32(t + data) & 0xFFFFFFFF)

    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    Path(path).write_bytes(png)


def next_rgb(c6):
    """a VGA 6-bit colour as the Next shows it (3 bits a channel), in 8 bits"""
    return tuple(((v * 7 + 31) // 63 * 255 + 3) // 7 for v in c6)


def preview_items(path, bank_rows, pal):
    """the items side by side on grey, in the Next's colours"""
    W = 640
    x = y = 0
    rowh = 0
    placed = []
    for rows in bank_rows:
        h, w = len(rows), len(rows[0])
        if x + w > W:
            x, y, rowh = 0, y + rowh + 2, 0
        placed.append((x, y, rows))
        x += w + 2
        rowh = max(rowh, h)
    H = y + rowh
    rgb = bytearray([64, 64, 64] * W * H)
    for px, py, rows in placed:
        for yy, r in enumerate(rows):
            for xx, v in enumerate(r):
                if v is not None:
                    o = ((py + yy) * W + px + xx) * 3
                    rgb[o:o + 3] = bytes(pal[v & 15])
    write_png(path, rgb, W, H)


# --------------------------------------------------------------- main

def main():
    game = Path(sys.argv[1]) if len(sys.argv) > 1 else HERE.parent.parent.parent / "Original_IBM" / "Game_Files"
    out = Path(sys.argv[2]) if len(sys.argv) > 2 else HERE.parent / "build"
    if not (game / "vgalemmi.exe").is_file():
        raise SystemExit(f"no PC Lemmings files in {game}: give the folder, e.g. convert.py /path/to/Game_Files")
    gfx = out / "sd" / "LEMVIEW" / "LEM_GFX"
    gfx.mkdir(parents=True, exist_ok=True)
    (out / "preview").mkdir(parents=True, exist_ok=True)

    exe = pklite.find_and_unpack((game / "vgalemmi.exe").read_bytes())
    fixed6 = exe[EG.EXE_VGA_GAME_PAL:EG.EXE_VGA_GAME_PAL + 24]

    # the Tandy driver, as the game loads it (its memory runs on to 5960h)
    drv = lemdat.load(str(game / "tandysnd.dat"))[0]
    assert len(drv) == 21702 and drv[0x4E:0x52] == b"Tand"
    (gfx / "DRIVER.BIN").write_bytes(drv.ljust(0x5960, b"\0"))
    (out / "tables.asm").write_text(tables_asm())

    lem, anims, panel_rows = lemmings_bin(str(game), fixed6)
    (gfx / "LEMMINGS.BIN").write_bytes(lem)
    sizes = {"LEMMINGS.BIN": len(lem)}
    for gs in range(5):
        data, pieces, frames, objs, custom = style_bin(str(game), gs)
        (gfx / f"STYLE{gs}.BIN").write_bytes(data)
        sizes[f"STYLE{gs}.BIN"] = len(data)
        pal = [next_rgb(fixed6[i * 3:i * 3 + 3]) for i in range(7)]
        cust = [next_rgb(custom[i * 3:i * 3 + 3]) for i in range(8)]
        pal = pal + [cust[0]] + cust
        preview_items(out / "preview" / f"style{gs}_terrain.png", list(pieces.values()), pal)
        preview_items(out / "preview" / f"style{gs}_objects.png", [f[0] for f in frames.values()], pal)
    for n in range(4):
        data, rows, _ = spec_bin(str(game), n)
        (gfx / f"SPEC{n}.BIN").write_bytes(data)
        sizes[f"SPEC{n}.BIN"] = len(data)
    levels, order = levels_in_order(str(game), exe)
    for i, rec in enumerate(levels):
        (gfx / f"L{i:03d}.LVL").write_bytes(rec)
    print(f"{out}: LEM_GFX/DRIVER.BIN (the Tandy driver, {len(drv)} bytes), tables.asm")
    for k, v in sizes.items():
        print(f"  LEM_GFX/{k}: {v} bytes ({(v + PAGE - 1) // PAGE} pages)")
    print(f"  LEM_GFX/L000.LVL-L119.LVL: the 120 levels (Fun 1: {levels[0][0x7E0:0x800].decode('latin-1').strip()!r})")


if __name__ == "__main__":
    main()
