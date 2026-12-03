"""Reading PC Lemmings' own formats. Each is written up in Original_IBM/docs
(graphics_formats.md, game_files.md, gameplay_mechanics.md), and the code
follows Original_IBM/tools/extract_graphics.py and the viewer's convert.py.

Coordinates from here on are the game's own: a level is 1664 x 160 pixels,
x 0-1663 as the game counts it (its view scrolls over x 16-1599), and "row"
0-159 is the level's own row (the game adds 16 for its y: a lemming at row r
has y = r + 16)."""
import struct

import lemdat
import pklite

LEVEL_W, LEVEL_H = 1664, 160

# vgalemmi.exe, in the unpacked load image of the copy the docs were made from
LEVEL_ORDER_AT = 0xEF7E           # 120-byte level order table (DS:54EEh)
VGA_GAME_PAL_AT = 0xC048          # in-level colours 0-6, VGA 6-bit RGB
PARTICLE_COLS_AT = 0xC208         # the explosion's particle colours (DS:2778h, 16 bytes)
PARTICLES_AT = 0xC218             # its particles: 51 frames of 80 (dx, dy) (DS:2788h)
PARTICLE_FRAMES = 51
DS_AT = 0x9A90                    # the data segment (DS = 09A9h)
MENU_PAL_AT = DS_AT + 0x4930      # the menu screens' 16 colours, VGA 6-bit
CODE_BASE_AT = DS_AT + 0x4913     # the access codes' base letters (10), then a byte they use
TEXT_DS, TEXT_END_DS = 0x49CE, 0x52BC                # the menus' text (DS offsets)
TEXT_AT, TEXT_END = DS_AT + TEXT_DS, DS_AT + TEXT_END_DS
EYES_AT = DS_AT + 0x4960          # the menu's 10 blinking eyes, 11 bytes each

RATINGS = ("FUN", "TRICKY", "TAXING", "MAYHEM")

LEMMING_ANIMS = [  # name, frames, width, height, bitplanes  (main.dat section 0)
    ("walking_r", 8, 16, 10, 2), ("jumping_r", 1, 16, 10, 2),
    ("walking_l", 8, 16, 10, 2), ("jumping_l", 1, 16, 10, 2),
    ("digging", 16, 16, 14, 3),
    ("climbing_r", 8, 16, 12, 2), ("climbing_l", 8, 16, 12, 2),
    ("drowning", 16, 16, 10, 2),
    ("hoisting_r", 8, 16, 12, 2), ("hoisting_l", 8, 16, 12, 2),
    ("building_r", 16, 16, 13, 3), ("building_l", 16, 16, 13, 3),
    ("bashing_r", 32, 16, 10, 3), ("bashing_l", 32, 16, 10, 3),
    ("mining_r", 24, 16, 13, 3), ("mining_l", 24, 16, 13, 3),
    ("falling_r", 4, 16, 10, 2), ("falling_l", 4, 16, 10, 2),
    ("pre_umbrella_r", 4, 16, 16, 3), ("umbrella_r", 4, 16, 16, 3),
    ("pre_umbrella_l", 4, 16, 16, 3), ("umbrella_l", 4, 16, 16, 3),
    ("splatting", 16, 16, 10, 2), ("exiting", 8, 16, 13, 2),
    ("frying", 14, 16, 14, 4), ("blocking", 16, 16, 10, 2),
    ("shrugging_r", 8, 16, 10, 2), ("shrugging_l", 8, 16, 10, 2),
    ("oh_no", 16, 16, 10, 2), ("explosion", 1, 32, 32, 3),
]
MASKS = [("bash_r", 4, 16, 10), ("bash_l", 4, 16, 10), ("mine_r", 2, 16, 13),
         ("mine_l", 2, 16, 13), ("explosion", 1, 16, 22)]
STATUS_FONT = "%0123456789-ABCDEFGHIJKLMNOPQRSTUVWXYZ"


class FormatError(Exception):
    pass


# --------------------------------------------------------------- pixels

def planar(data, off, w, h, bpp):
    """bpp bitplanes one after another, each (w/8)*h bytes, MSB = leftmost
    pixel, plane 0 = bit 0 of the colour: h rows of w colour numbers"""
    bw = (w + 7) // 8
    ps = bw * h
    rows = [[0] * w for _ in range(h)]
    for p in range(bpp):
        base = off + p * ps
        bitv = 1 << p
        for y in range(h):
            row = rows[y]
            rb = base + y * bw
            for xb in range(bw):
                byte = data[rb + xb]
                if byte:
                    for k in range(8):
                        if byte & (0x80 >> k):
                            row[xb * 8 + k] |= bitv
    return rows


def plane_size(w, h, bpp):
    return (w + 7) // 8 * h * bpp


def unrle(s, p):
    """vgaspecN.dat's inner RLE: one chunk from p, to its 80h end mark"""
    out = bytearray()
    while True:
        b = s[p]
        p += 1
        if b == 0x80:
            return bytes(out), p
        if b < 0x80:
            out += s[p:p + b + 1]
            p += b + 1
        else:
            out += bytes([s[p]]) * (257 - b)
            p += 1


def sections(src, name):
    """a compressed .DAT file's sections"""
    try:
        return lemdat.read_sections(src.read(name))
    except Exception as e:                  # a bad checksum, a short file ...
        raise FormatError(f"{name.upper()}: can't be decompressed ({e})")


# --------------------------------------------------------------- vgalemmi.exe

def unpack_exe(blob):
    """the program's load image: PKLITE-unpacked, or as it is if it isn't packed"""
    if blob[:2] not in (b"MZ", b"ZM"):
        raise FormatError("VGALEMMI.EXE isn't a DOS program")
    if b"PKLITE" in blob[:0x200] or b"PKlite" in blob[:0x200]:
        try:
            return pklite.find_and_unpack(blob)
        except Exception:
            raise FormatError("VGALEMMI.EXE: can't unpack it (an unknown PKLITE version?)")
    hdr = struct.unpack_from("<H", blob, 8)[0] * 16
    return blob[hdr:]


def is_level_order(t):
    """the level order table's shape: 120 bytes v, layout (v-1)/2 and odd (v-1)&1;
    every one of the 80 layouts once with its own header (odd 0), and 40 once
    more with the oddtable's (game_files.md section 4)"""
    if len(t) != 120 or min(t) < 1 or max(t) > 160:
        return False
    plain = sorted((v - 1) >> 1 for v in t if not (v - 1) & 1)
    odd = [(v - 1) >> 1 for v in t if (v - 1) & 1]
    return plain == list(range(80)) and len(odd) == 40 and len(set(odd)) == 40


def find_tables(img):
    """(level order table, in-level colours 0-6 as VGA 6-bit RGB, where they were).
    The known places first; for another release of the game, the level order
    table is looked for by its shape and the colours moved with it."""
    at = LEVEL_ORDER_AT
    if not is_level_order(img[at:at + 120]):
        at = next((i for i in range(len(img) - 120) if is_level_order(img[i:i + 120])), None)
        if at is None:
            raise FormatError("VGALEMMI.EXE: no level order table in it (not a version this knows)")
    pal_at = VGA_GAME_PAL_AT + (at - LEVEL_ORDER_AT)
    pal = img[pal_at:pal_at + 21]
    if len(pal) != 21 or pal[:3] != b"\0\0\0" or max(pal) > 63 or not any(pal):
        raise FormatError("VGALEMMI.EXE: its colour table isn't where it should be "
                          "(not a version this knows)")
    return bytes(img[at:at + 120]), bytes(pal), at


def particles(img, at):
    """the explosion's particles, from the exe as find_tables found it (at): the
    16 colours, and the 51 frames' 80 (dx, dy) byte pairs (80h: none)"""
    d = at - LEVEL_ORDER_AT
    cols = bytes(img[PARTICLE_COLS_AT + d:PARTICLE_COLS_AT + d + 16])
    frames = [bytes(img[PARTICLES_AT + d + 160 * f:PARTICLES_AT + d + 160 * (f + 1)])
              for f in range(PARTICLE_FRAMES)]
    if len(cols) != 16 or max(cols) > 15 or any(len(f) != 160 for f in frames):
        raise FormatError("VGALEMMI.EXE: its explosion table isn't where it should be "
                          "(not a version this knows)")
    return cols, frames


def menu_tables(img, at):
    """the menus' colours, text, eyes and access-code letters, from the exe as
    find_tables found it (at): a dict of pal (16 colours as VGA 6-bit RGB),
    text (as the game keeps it, from DS:TEXT_DS on), code_base (the code's 10
    letters), code_byte (the code's other byte) and eyes (10 of (count, reset,
    x, y, frames' offset in main.dat section 4); count 8000h: not used)"""
    d = at - LEVEL_ORDER_AT
    pal = bytes(img[MENU_PAL_AT + d:MENU_PAL_AT + d + 48])
    text = bytes(img[TEXT_AT + d:TEXT_END + d])
    base = bytes(img[CODE_BASE_AT + d:CODE_BASE_AT + d + 11])
    eyes = [struct.unpack_from("<hHhhH", img, EYES_AT + d + 11 * i) for i in range(10)]
    if (len(pal) != 48 or max(pal) > 63 or pal[:3] != b"\0\0\0" or b"Your time is up!" not in text
            or b"Lemmings By DMA Design" not in text or not base[:10].isalpha()):
        raise FormatError("VGALEMMI.EXE: its menus' text isn't where it should be "
                          "(not a version this knows)")
    eyes = [(c, r, x, y, src - 29200) for c, r, x, y, src in eyes]   # (29200: the section's start in the game's segment)
    return dict(pal=pal, text=text, code_base=base[:10], code_byte=base[10], eyes=eyes)


# --------------------------------------------------------------- styles

def parse_ground(blob):
    """groundNo.dat: 16 object records, 64 terrain records, the colours"""
    if len(blob) != 1056:
        raise FormatError("a GROUNDnO.DAT isn't 1056 bytes")
    objs = {}
    for i in range(16):
        (anim, start, nframes, w, h, fsize, maskoff, _cf, _cm,
         tx, ty, tw, th, teff, base, _prev, _cb, snd) = struct.unpack_from("<HBBBBHHHHHHBBBHHHB", blob, i * 28)
        if w == 0:
            continue
        objs[i] = dict(index=i, anim=anim, start_frame=start, frames=nframes, width=w, height=h,
                       frame_bytes=fsize, mask_offset=maskoff, data_offset=base,
                       trig_x=tx, trig_y=ty, trig_w=tw, trig_h=th, effect=teff, sound=snd)
    terr = {}
    for i in range(64):
        w, h, img, msk, _ = struct.unpack_from("<BBHHH", blob, 448 + i * 8)
        if w:
            terr[i] = dict(index=i, width=w, height=h, image_offset=img, mask_offset=msk)
    return objs, terr, bytes(blob[984:1008])


def style_graphics(src, gs):
    """a style's pieces and object frames, each h rows of w values: the game's
    colour (8-15 for terrain), or None where it is see-through"""
    blob = src.read(f"ground{gs}o.dat")
    objs, terr, custom = parse_ground(blob)
    terr_data, obj_data = sections(src, f"vgagr{gs}.dat")[:2]
    pieces = {}
    for i, t in terr.items():
        w, h = t["width"], t["height"]
        img = planar(terr_data, t["image_offset"], w, h, 3)
        msk = planar(terr_data, t["mask_offset"], w, h, 1)
        pieces[i] = [[v + 8 if m else None for v, m in zip(r, mr)] for r, mr in zip(img, msk)]
    frames = {}
    for i, o in objs.items():
        w, h = o["width"], o["height"]
        frames[i] = []
        for f in range(o["frames"]):
            a = o["data_offset"] + f * o["frame_bytes"]
            img = planar(obj_data, a, w, h, 4)
            msk = planar(obj_data, a + o["mask_offset"], w, h, 1)
            frames[i].append([[v if m else None for v, m in zip(r, mr)] for r, mr in zip(img, msk)])
    return dict(blob=blob, objects=objs, pieces=pieces, frames=frames, custom=custom)


def special_picture(src, n):
    """vgaspecN.dat: 160 rows of 960 colours (0 = empty, else 1-7), and its 8 colours"""
    s = sections(src, f"vgaspec{n}.dat")[0]
    p = 40
    rows = []
    for _ in range(4):
        chunk, p = unrle(s, p)
        if len(chunk) != 14400:
            raise FormatError(f"VGASPEC{n}.DAT: a picture strip isn't 14400 bytes")
        rows += planar(chunk, 0, 960, 40, 3)
    return rows, bytes(s[0:24])


# --------------------------------------------------------------- levels

def levels_in_order(src, order):
    """the 120 levels' 2048-byte records in the game's order, as vgalemmi.exe's
    routine at 197Dh puts them together (game_files.md section 4)"""
    files = [sections(src, f"level{n:03d}.dat") for n in range(10)]
    odd = src.read("oddtable.dat")
    if len(odd) != 80 * 56:
        raise FormatError("ODDTABLE.DAT isn't 4480 bytes")
    out = []
    for v in order:
        layout, use_odd = (v - 1) >> 1, (v - 1) & 1
        if len(files[layout >> 3]) <= (layout & 7):
            raise FormatError(f"LEVEL{layout >> 3:03d}.DAT has too few levels in it")
        rec = bytearray(files[layout >> 3][layout & 7])
        if len(rec) != 2048:
            raise FormatError(f"LEVEL{layout >> 3:03d}.DAT: a level isn't 2048 bytes")
        if use_odd:
            e = odd[layout * 56:(layout + 1) * 56]
            rec[0:24] = e[0:24]
            rec[0x7E0:0x800] = e[24:56]
        out.append(bytes(rec))
    return out


def parse_level(b):
    """a 2048-byte record, read as vgalemmi.exe reads it (graphics_formats.md
    section 9; disasm notes 374Fh, 7C67h, 7BB8h), in the game's coordinates"""
    hdr = struct.unpack_from(">16H", b, 0)
    lv = dict(release_rate=hdr[0], lemmings=hdr[1], to_rescue=hdr[2], minutes=hdr[3],
              skills=list(hdr[4:12]), start_x=hdr[12], style=hdr[13], special=hdr[14],
              title=b[0x7E0:0x800].decode("latin-1"))
    objs = []                       # all 32 slots; None where the slot is empty
    for i in range(32):
        x, y, oid, mod, ud = struct.unpack_from(">hhHBB", b, 0x20 + i * 8)
        if x == 0:                  # the game skips an object whose x word is 0
            objs.append(None)
            continue
        objs.append(dict(slot=i, x=x, y=y, id=oid, behind=bool(mod & 0x80),
                         only_on_terrain=bool(mod & 0x40), upside_down=bool(ud & 0x80)))
    terr = []
    for i in range(400):
        v = struct.unpack_from(">I", b, 0x120 + i * 4)[0]
        if v >> 16 == 0xFFFF:       # the list ends at the first FFFFh
            break
        flags = v >> 28
        y9 = (v >> 7) & 0x1FF
        terr.append(dict(x=(v >> 16) & 0x1FFF, y=(y9 - 512 if y9 & 0x100 else y9) - 4,
                         id=v & 0x3F, no_overwrite=bool(flags & 8),
                         upside_down=bool(flags & 4), erase=bool(flags & 2)))
    steel = []
    for i in range(32):
        b0, b1, b2, b3 = b[0x760 + i * 4:0x764 + i * 4]
        if b0 == b1 == b2 == b3 == 0:
            continue
        steel.append(dict(cx=(b0 << 1) | (b1 >> 7), cy=b1 & 0x7F,
                          cw=(b2 >> 4) + 1, ch=(b2 & 0xF) + 1))
    lv.update(objects=objs, terrain=terr, steel=steel)
    return lv
