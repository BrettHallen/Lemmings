"""The files the Next reads, in its own shapes (FORMAT.md has them in full).

LEMMINGS.BIN, STYLEn.BIN, SPECn.BIN and Lnnn.LVL are byte for byte what the
viewer's tools/convert.py writes, so LEMVIEW.NEX reads them as they are.
The rest is new: EXTRA.BIN, Lnnn.MAP (each level built at its full 1664
pixels, with its trigger map), INDEX.BIN and DRIVER.BIN."""
import struct

from . import FORMAT_VERSION
from .pcformats import (LEMMING_ANIMS, MASKS, STATUS_FONT, LEVEL_W, LEVEL_H, RATINGS,
                        planar, plane_size, FormatError)

T = 0xFF                            # see-through
PAGE = 8192
COLS_PER_PAGE = 51                  # 51 columns of 160 bytes in an 8K page, as the viewer
VIEW_W = 1600                       # the viewer's buffer: the game's x 16-1615
MAP_PAGES = -(-LEVEL_W // COLS_PER_PAGE)       # 33
TRIG_PAGE, MAP_PAGE = 1, 4          # where they start in a .MAP file
RAW_AT = 0x1800                     # the level's own record, in page 0
DRIVER_SIZE = 0x5960                # the Tandy driver's memory, as the game gives it


# --------------------------------------------------------------- colours

def next9(c6):
    """a VGA 6-bit colour as the Next's 9-bit one: the two bytes NEXTREG 44h
    takes, RRRGGGBB then 0000000B"""
    r, g, b = ((v * 7 + 31) // 63 for v in c6)
    return bytes([r << 5 | g << 2 | b >> 1, b & 1])


def level_palette(fixed21, custom24, special):
    """the 16 in-level colours as VGA 6-bit RGB triples: 0-6 fixed, 8-15 the
    style's (or the special picture's), 7 a copy of 8; on a special level 7
    and 8 are dark yellow (1Fh, 1Fh, 0) for the bricks (1A7Bh)"""
    fixed = [tuple(fixed21[i * 3:i * 3 + 3]) for i in range(7)]
    cust = [tuple(custom24[i * 3:i * 3 + 3]) for i in range(8)]
    if special:
        cust[0] = (0x1F, 0x1F, 0)
    return fixed + [cust[0]] + cust


def next_rgb(c6):
    """a VGA 6-bit colour as the Next shows it, in 8 bits a channel (previews)"""
    return tuple(((v * 7 + 31) // 63 * 255 + 3) // 7 for v in c6)


# --------------------------------------------------------------- item banks

class Bank:
    """items, each stored a column at a time, a byte a pixel (FFh see-through);
    the item table gives each one's width, height and 24-bit offset"""

    def __init__(self, header_size):
        self.header_size = header_size
        self.items = []

    def add(self, rows, w, h):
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
        data_at = self.header_size + 6 * len(self.items)
        table = bytearray()
        data = bytearray()
        for w, h, d in self.items:
            table += struct.pack("<BBI", w, h, data_at + len(data))[:5] + b"\0"
            data += d
        out = bytes(header).ljust(self.header_size, b"\0") + table + data
        assert len(out) < 1 << 24
        return out


def zero_clear(rows):
    return [[v if v else None for v in r] for r in rows]


def lemmings_bin(main, fixed21):
    """LEMMINGS.BIN (as the viewer's): the 30 animations and the skill panel"""
    b = Bank(256)
    anims = []
    off = 0
    for name, nf, w, h, bpp in LEMMING_ANIMS:
        first = len(b.items)
        for _ in range(nf):
            b.add(zero_clear(planar(main[0], off, w, h, bpp)), w, h)
            off += plane_size(w, h, bpp)
        anims.append((first, nf, w, h, bpp))
    if off != len(main[0]):
        raise FormatError("MAIN.DAT: the lemmings' animations aren't the size they should be")
    rows = planar(main[6], 0, 320, 40, 4)
    panel = b.add([r[:160] for r in rows], 160, 40)
    b.add([r[160:] for r in rows], 160, 40)
    hdr = bytearray(256)
    hdr[0:2] = b"LM"
    hdr[4:25] = fixed21
    struct.pack_into("<H", hdr, 28, len(b.items))
    for i, (first, nf, w, h, bpp) in enumerate(anims):
        struct.pack_into("<HBBBB", hdr, 32 + 6 * i, first, nf, w, h, bpp)
    struct.pack_into("<H", hdr, 212, panel)
    return b.build(hdr)


def extra_bin(main, parts):
    """EXTRA.BIN: what play needs from MAIN.DAT beyond LEMMINGS.BIN: the
    terrain masks, the bomb countdown digits, the skill-count digits and the
    status line's font; and from VGALEMMI.EXE the explosion's particles (parts:
    pcformats.particles)"""
    b = Bank(256)
    hdr = bytearray(256)
    hdr[0:2] = b"EX"
    hdr[2] = FORMAT_VERSION
    s1 = main[1]
    off = 0
    for i, (name, nf, w, h) in enumerate(MASKS):
        struct.pack_into("<H", hdr, 32 + 2 * i, len(b.items))
        for _ in range(nf):
            b.add([[1 if v else None for v in r] for r in planar(s1, off, w, h, 1)], w, h)
            off += plane_size(w, h, 1)
    digits = []
    for _ in range(10):                         # stored 9 down to 0
        digits.append([[1 if v else None for v in r] for r in planar(s1, off, 8, 8, 1)])
        off += 8
    struct.pack_into("<H", hdr, 48, len(b.items))
    for rows in reversed(digits):               # written 0 to 9
        b.add(rows, 8, 8)
    if off != len(s1):
        raise FormatError("MAIN.DAT: the masks aren't the size they should be")
    s2 = main[2]
    off = 6400
    struct.pack_into("<H", hdr, 50, len(b.items))
    for _ in range(20):                         # 0 right half, 0 left half, 1 right ...
        b.add([[1 if v else None for v in r] for r in planar(s2, off, 8, 8, 1)], 8, 8)
        off += 8
    s6 = main[6]
    off = 6400
    struct.pack_into("<H", hdr, 52, len(b.items))
    for _ in STATUS_FONT:
        b.add(zero_clear(planar(s6, off, 8, 16, 3)), 8, 16)
        off += plane_size(8, 16, 3)
    if off != len(s6):
        raise FormatError("MAIN.DAT: the status font isn't the size it should be")
    hdr[64:64 + len(STATUS_FONT)] = STATUS_FONT.encode()
    cols, frames = parts
    struct.pack_into("<H", hdr, 54, len(b.items))
    for f in frames:                            # a frame's 160 bytes as one 1 x 160 item
        b.add([[v] for v in f], 1, 160)
    struct.pack_into("<H", hdr, 56, len(b.items))
    b.add([[v] for v in cols], 1, 16)
    struct.pack_into("<H", hdr, 28, len(b.items))
    return b.build(hdr)


def style_bin(gs, st):
    """STYLEn.BIN (as the viewer's): the pieces, the objects' frames, the 8
    colours and the 16 object records as they are in GROUNDnO.DAT"""
    b = Bank(1024)
    hdr = bytearray(1024)
    hdr[0:2] = b"ST"
    hdr[2] = gs
    hdr[4:28] = st["custom"]
    struct.pack_into("<64H", hdr, 32, *([0xFFFF] * 64))
    struct.pack_into("<16H", hdr, 160, *([0xFFFF] * 16))
    for i in sorted(st["pieces"]):
        rows = st["pieces"][i]
        struct.pack_into("<H", hdr, 32 + 2 * i, b.add(rows, len(rows[0]), len(rows)))
    for i in sorted(st["frames"]):
        first = len(b.items)
        for rows in st["frames"][i]:
            b.add(rows, len(rows[0]), len(rows))
        struct.pack_into("<H", hdr, 160 + 2 * i, first)
    hdr[192:192 + 448] = st["blob"][0:448]
    struct.pack_into("<H", hdr, 28, len(b.items))
    return b.build(hdr)


def spec_bin(rows, custom24):
    """SPECn.BIN (as the viewer's): the viewer's 1600-wide level buffer as the
    special picture leaves it (x 304 there is the game's 320), then its colours"""
    buf = bytearray(32 * PAGE)
    for x in range(960):
        X = 304 + x
        o = (X // COLS_PER_PAGE) * PAGE + (X % COLS_PER_PAGE) * LEVEL_H
        for y in range(LEVEL_H):
            v = rows[y][x]
            if v:
                buf[o + y] = 8 + v
    last = (VIEW_W - 1) // COLS_PER_PAGE * PAGE + (VIEW_W - 1) % COLS_PER_PAGE * LEVEL_H + LEVEL_H
    return bytes(buf[:last]) + custom24


# --------------------------------------------------------------- levels

SCROLL_MIN, SCROLL_MAX, VIEW_W = 16, 1280, 320      # the game's scroll (the view's left x)


def scroll_range(lv, terrain, style):
    """the view's scroll kept to the level itself (Brett's choice, not the
    game's: it scrolls 16-1280 whatever the level's width): from the first
    column with terrain or an object to the last, within the game's range"""
    used = [x for x in range(LEVEL_W) if any(terrain[y * LEVEL_W + x] for y in range(LEVEL_H))]
    left, right = (used[0], used[-1]) if used else (0, LEVEL_W - 1)
    for o in lv["objects"]:
        d = o and style["objects"].get(o["id"])
        if d:
            left = min(left, max(0, o["x"]))
            right = max(right, min(LEVEL_W - 1, o["x"] + d["width"] - 1))
    lo = max(SCROLL_MIN, min(left, SCROLL_MAX))
    hi = min(SCROLL_MAX, max(right - VIEW_W + 1, SCROLL_MIN))
    if hi < lo:                     # (narrower than the view: centred on it)
        lo = hi = max(SCROLL_MIN, min(SCROLL_MAX, (left + right + 1 - VIEW_W) // 2))
    return lo, hi


THUMB_AT = 0x4400                   # the preview's picture, in the trigger map's pages after the map


def map_file(n, lv, raw, pal6, terrain, trig, drops, ndoors, style, custom24, thumb):
    """Lnnn.MAP: page 0 the level's numbers, objects and steel, pages 1-3 the
    trigger map (and the level's picture for its preview), pages 4-36 the
    terrain at 1664 x 160, 51 columns a page"""
    p0 = bytearray(PAGE)
    p0[0:4] = b"LEMM"
    p0[4] = FORMAT_VERSION
    p0[5] = n
    p0[6], p0[7] = n // 30, n % 30 + 1
    p0[8] = min(lv["release_rate"], 255)
    p0[9] = min(lv["lemmings"], 80)            # the game takes at most 80 (36B6h)
    p0[10] = min(lv["to_rescue"], 255)
    p0[11] = min(lv["minutes"], 255)
    p0[12:20] = bytes(min(v, 255) for v in lv["skills"])
    struct.pack_into("<HBB", p0, 0x14, lv["start_x"], lv["style"], lv["special"])
    struct.pack_into("<HBBBBBB", p0, 0x18, LEVEL_W, LEVEL_H, COLS_PER_PAGE, MAP_PAGES,
                     MAP_PAGE, TRIG_PAGE, ndoors)
    p0[0x20:0x40] = raw[0x7E0:0x800]
    for i, c in enumerate(pal6):
        p0[0x40 + 2 * i:0x42 + 2 * i] = next9(c)
        p0[0x60 + 3 * i:0x63 + 3 * i] = bytes(c)
    p0[0xB0:0xC8] = custom24            # the preview's colours 8-15: the style's own (4600h), VGA 6-bit
    p0[0xC8], p0[0xC9] = thumb[0], thumb[1]
    struct.pack_into("<HH", p0, 0xCA, *scroll_range(lv, terrain, style))
    for i, (x, y) in enumerate(drops):
        struct.pack_into("<hh", p0, 0x90 + 4 * i, x, y)
    p0[0xA0] = len(lv["steel"])
    for i, o in enumerate(lv["objects"]):
        a = 0x100 + 16 * i
        if o is None:
            p0[a + 4] = 0xFF
            continue
        d = style["objects"].get(o["id"])
        flags = o["upside_down"] | o["behind"] << 1 | o["only_on_terrain"] << 2
        eff = d["effect"] if d and i < 16 else 0
        if d and i < 16:            # only the first 16 slots are in the trigger map
            trig_rect = (o["x"] // 4 + d["trig_x"], o["y"] // 4 + d["trig_y"] - 1,
                         d["trig_w"] or 256, d["trig_h"] or 256)
        else:
            trig_rect = (0, 0, 0, 0)
        struct.pack_into("<hhBBBBhhHH", p0, a, o["x"], o["y"], o["id"] & 0xFF, flags, eff,
                         d["sound"] if d else 0, *trig_rect)
    for i, s in enumerate(lv["steel"]):
        struct.pack_into("<HHHH", p0, 0x300 + 8 * i, s["cx"] * 4, s["cy"] * 4,
                         s["cw"] * 4, s["ch"] * 4)
    p0[RAW_AT:RAW_AT + 2048] = raw
    tp = bytearray(bytes(trig).ljust((MAP_PAGE - TRIG_PAGE) * PAGE, b"\0"))
    if len(trig) > THUMB_AT or THUMB_AT + len(thumb[2]) > len(tp):
        raise FormatError("the level's preview picture doesn't fit")
    tp[THUMB_AT:THUMB_AT + len(thumb[2])] = thumb[2]
    tp = bytes(tp)
    mp = bytearray(MAP_PAGES * PAGE)
    for x in range(LEVEL_W):
        o = (x // COLS_PER_PAGE) * PAGE + (x % COLS_PER_PAGE) * LEVEL_H
        mp[o:o + LEVEL_H] = terrain[x::LEVEL_W]
    return bytes(p0) + tp + bytes(mp)


def index_bin(levels):
    """INDEX.BIN: the 120 levels' titles and numbers, for a level menu"""
    out = bytearray(64)
    out[0:4] = b"LEMI"
    out[4] = FORMAT_VERSION
    out[5], out[6], out[7] = len(levels), len(RATINGS), len(levels) // len(RATINGS)
    for i, r in enumerate(RATINGS):
        out[16 + 8 * i:24 + 8 * i] = r.encode().ljust(8)
    for n, (lv, raw) in enumerate(levels):
        e = bytearray(48)
        e[0:32] = raw[0x7E0:0x800]
        e[32:40] = bytes([n // 30, n % 30 + 1, lv["style"], lv["special"], min(lv["lemmings"], 80),
                          min(lv["to_rescue"], 255), min(lv["release_rate"], 255),
                          min(lv["minutes"], 255)])
        out += e
    return bytes(out)


def driver_bin(drv):
    """DRIVER.BIN: TANDYSND.DAT decompressed, the block the engine's Z80 port
    of the driver runs on, padded to the memory it uses"""
    if len(drv) != 21702 or drv[0x4E:0x52] != b"Tand":
        return None
    return bytes(drv).ljust(DRIVER_SIZE, b"\0")

