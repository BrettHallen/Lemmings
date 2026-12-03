#!/usr/bin/env python3
"""Extract every graphic from PC Lemmings, for each display mode, as PNG files.

Usage:  python3 extract_graphics.py [GAME_DIR] [OUT_DIR] [MODES...]
        GAME_DIR defaults to ../Game_Files (next to this tools folder),
        OUT_DIR  defaults to ../extracted/graphics,
        MODES    any of vga ega tandy cga (default: all four).
Needs Python 3.8+ and Pillow.  The game files are only read, never written.

Output: OUT_DIR/<mode>/...  Individual images are 8-bit indexed PNGs that keep
the game's own colour numbers (0-15, or 0-3 for CGA); index 16 is transparent.
*_sheet.png files are enlarged RGB previews.  See ../docs/graphics_formats.md.
"""
import json, os, struct, sys
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import lemdat, pklite

TRANSPARENT = 16
MODES = ("vga", "ega", "tandy", "cga")

# ============================================================================
# pixel decoders
def planar(data, off, w, h, bpp):
    """EGA/VGA style: `bpp` bitplanes one after another, each (w/8)*h bytes,
    MSB = leftmost pixel.  Plane 0 is bit 0 of the colour number."""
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

def packed2(data, off, w, h):
    """CGA style: 2 bits per pixel, 4 pixels per byte, leftmost pixel in the top bits."""
    bw = w // 4
    rows = []
    for y in range(h):
        rb = off + y * bw
        rows.append([(data[rb + x // 4] >> (6 - 2 * (x % 4))) & 3 for x in range(w)])
    return rows

def packed2_size(w, h):
    return w // 4 * h

# ============================================================================
# colours
def vga6_to_rgb(b):
    """6-bit VGA DAC values (0..63) -> 8-bit RGB triples."""
    return [tuple((b[i + k] * 255 + 31) // 63 for k in range(3)) for i in range(0, len(b), 3)]

def rgbi(n):
    """The 16 colours of a CGA/Tandy RGBI monitor (or EGA in 200-line mode).
    n = I R G B (bit 3..0).  Colour 6 is shown as brown."""
    i = 0x55 if n & 8 else 0
    r, g, b = (n >> 2 & 1) * 0xAA + i, (n >> 1 & 1) * 0xAA + i, (n & 1) * 0xAA + i
    if n == 6:
        g = 0x55
    return (r, g, b)

def ega200(v):
    """EGA palette register value as used in 200-line (320x200) modes:
    bits 0-2 = B G R, bit 4 = intensity (bits 3 and 5 are ignored)."""
    return rgbi((v & 7) | ((v >> 1) & 8))

def ega64(v):
    """EGA palette register value in 350-line (640x350) mode: rgbRGB, where
    bits 0-2 are the strong (2/3) components and bits 3-5 the weak (1/3) ones."""
    return tuple(((v >> k) & 1) * 0xAA + ((v >> (k + 3)) & 1) * 0x55 for k in (2, 1, 0))

CGA_MODE5 = [(0, 0, 0), (0x55, 0xFF, 0xFF), (0xFF, 0x55, 0x55), (0xFF, 0xFF, 0xFF)]
RGBI_DEFAULT = [rgbi(n) for n in range(16)]

# ============================================================================
# PNG helpers
def make_png(rows, palette, transparent_zero=False, mask=None, add=0):
    h = len(rows); w = len(rows[0]) if h else 0
    pix = []
    for y in range(h):
        for x in range(w):
            v = rows[y][x]
            if mask is not None:
                pix.append(v + add if mask[y][x] else TRANSPARENT)
            elif transparent_zero and v == 0:
                pix.append(TRANSPARENT)
            else:
                pix.append(v + add)
    im = Image.new("P", (w, h))
    im.putdata(pix)
    flat = []
    for c in palette[:16]:
        flat += list(c)
    flat += [0] * (16 * 3 - len(flat))
    flat += [255, 0, 255]  # index 16: transparent (magenta if shown without alpha)
    im.putpalette(flat + [0] * (768 - len(flat)))
    im.info["transparency"] = TRANSPARENT
    return im

def save(im, path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    if im.mode == "P":
        im.save(path, transparency=TRANSPARENT)
    else:
        im.save(path)

def sheet(images, cols, path, bg=(48, 48, 48), gap=2, scale=2):
    if not images:
        return
    cw = max(i.width for i in images); ch = max(i.height for i in images)
    rows = (len(images) + cols - 1) // cols
    out = Image.new("RGB", (cols * (cw + gap) + gap, rows * (ch + gap) + gap), bg)
    for n, im in enumerate(images):
        rgba = im.convert("RGBA")
        out.paste(rgba, (gap + (n % cols) * (cw + gap), gap + (n // cols) * (ch + gap)), rgba)
    out = out.resize((out.width * scale, out.height * scale), Image.NEAREST)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    out.save(path)

def palette_swatch(pal, path):
    out = Image.new("RGB", (len(pal) * 24, 24))
    for i, c in enumerate(pal):
        out.paste(tuple(c), (i * 24, 0, i * 24 + 24, 24))
    os.makedirs(os.path.dirname(path), exist_ok=True)
    out.resize((out.width * 2, 48), Image.NEAREST).save(path)

def blank():
    return Image.new("RGBA", (1, 1), (0, 0, 0, 0))

# ============================================================================
# palette tables inside the unpacked VGALEMMI.EXE
EXE_EGA_GAME_PAL = 0xC038   # 8 EGA register values: in-game colours 0-7 (200-line meaning)
EXE_VGA_GAME_PAL = 0xC048   # 8 x RGB: in-game colours 0-7
EXE_EGA_MENU_PAL = 0xE3B0   # 16 EGA register values: title screen (350-line meaning)
EXE_VGA_MENU_PAL = 0xE3C0   # 16 x RGB: title screen

class Palettes:
    def __init__(self, game_dir):
        img = pklite.find_and_unpack(open(os.path.join(game_dir, "vgalemmi.exe"), "rb").read())
        self.vga_game = img[EXE_VGA_GAME_PAL:EXE_VGA_GAME_PAL + 24]
        self.vga_menu = img[EXE_VGA_MENU_PAL:EXE_VGA_MENU_PAL + 48]
        self.ega_game = img[EXE_EGA_GAME_PAL:EXE_EGA_GAME_PAL + 8]
        self.ega_menu = img[EXE_EGA_MENU_PAL:EXE_EGA_MENU_PAL + 16]
        if self.vga_game[:6] != bytes([0, 0, 0, 0x10, 0x10, 0x38]) or max(self.vga_menu) > 63 \
                or self.ega_game[:3] != bytes([0, 0x11, 0x02]):
            raise SystemExit("VGALEMMI.EXE palette tables not where expected (different version?)")

    def ingame(self, mode, vga_custom24, ega_custom8):
        """16 colours used inside a level.  Colour 7 is a copy of custom colour 0
        (it draws builder bricks and the mini-map)."""
        if mode == "vga":
            fixed = vga6_to_rgb(self.vga_game)[:7]
            custom = vga6_to_rgb(vga_custom24)
        elif mode in ("ega", "tandy"):
            fixed = [ega200(v) for v in self.ega_game[:7]]
            custom = [ega200(v) for v in ega_custom8]
        else:
            return CGA_MODE5
        return fixed + [custom[0]] + custom

    def menu(self, mode):
        if mode == "vga":
            return vga6_to_rgb(self.vga_menu)
        if mode == "ega":
            return [ega64(v) for v in self.ega_menu]
        if mode == "tandy":
            return RGBI_DEFAULT
        return CGA_MODE5

# ============================================================================
# shared tables
LEMMING_ANIMS = [  # name, frames, width, height, bitplanes  (main.dat / cgamain.dat section 0)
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
PANEL_FONT = "%0123456789-ABCDEFGHIJKLMNOPQRSTUVWXYZ"
FONT_NAMES = {"%": "percent", "-": "dash"}
SIGNS = ("f1_one_player", "f2_new_level", "f3_audio", "level_rating", "exit_to_dos", "f4_settings")
ICONS = ("music_note", "fx")
RATINGS = ("mayhem", "taxing", "tricky", "fun")
MONO = [(0, 0, 0), (255, 255, 255)]

def lemming_sheets(out, anims):
    allf = []
    for a in anims:
        row = a["images"]
        sheet(row, min(len(row), 16), f"{out}/lemmings/{a['index']:02d}_{a['name']}_sheet.png")
        allf += row + [blank()] * (32 - len(row))
    sheet(allf, 32, f"{out}/lemmings/_all_animations.png", scale=3)

# ============================================================================
# in-level sprites: lemmings, masks, skill panel (main.dat for VGA/EGA/Tandy)
def extract_main_ingame(sec, out, pal):
    off = 0; anims = []
    for idx, (name, nf, w, h, bpp) in enumerate(LEMMING_ANIMS):
        ims = []
        for f in range(nf):
            im = make_png(planar(sec[0], off, w, h, bpp), pal, transparent_zero=True)
            save(im, f"{out}/lemmings/{idx:02d}_{name}/frame_{f:02d}.png"); ims.append(im)
            off += plane_size(w, h, bpp)
        anims.append(dict(index=idx, name=name, images=ims))
    assert off == len(sec[0])
    lemming_sheets(out, anims)

    off = 0
    for name, nf, w, h in MASKS:
        ims = []
        for f in range(nf):
            im = make_png(planar(sec[1], off, w, h, 1), MONO, transparent_zero=True)
            save(im, f"{out}/masks/{name}_{f:02d}.png"); ims.append(im); off += plane_size(w, h, 1)
        sheet(ims, nf, f"{out}/masks/{name}_sheet.png", scale=4)
    ims = []
    for d in range(9, -1, -1):                       # stored 9, 8, ... 0
        im = make_png(planar(sec[1], off, 8, 8, 1), MONO, transparent_zero=True)
        save(im, f"{out}/masks/countdown_{d}.png"); ims.append(im); off += 8
    sheet(ims, 10, f"{out}/masks/countdown_sheet.png", scale=4)
    assert off == len(sec[1])

    # section 6: standard skill panel + status font; section 2: "high performance" (PS/2) versions
    for secno, sub in ((6, "panel"), (2, "panel_high_performance")):
        s = sec[secno]; off = 0
        save(make_png(planar(s, 0, 320, 40, 4), pal), f"{out}/{sub}/skill_panel.png"); off = 6400
        if secno == 2:
            ims = []
            for d in range(10):
                for side in ("r", "l"):
                    im = make_png(planar(s, off, 8, 8, 1), [(0, 0, 0), pal[1]], transparent_zero=True)
                    save(im, f"{out}/panel/skill_digit_{d}_{side}.png"); ims.append(im); off += 8
            sheet(ims, 20, f"{out}/panel/skill_digits_sheet.png", scale=4)
        ims = []
        for ch in PANEL_FONT:
            im = make_png(planar(s, off, 8, 16, 3), pal, transparent_zero=True)
            save(im, f"{out}/{sub}/font/{FONT_NAMES.get(ch, ch)}.png"); ims.append(im)
            off += plane_size(8, 16, 3)
        sheet(ims, 38, f"{out}/{sub}/font_sheet.png", scale=3)
        assert off == len(s)

# ============================================================================
# title-screen graphics
def extract_menu_vga(sec, out, pal):
    """main.dat sections 3 and 4 (640x350 title screen, used by VGA and EGA)."""
    s = sec[3]; off = 0
    save(make_png(planar(s, off, 320, 104, 2), pal), f"{out}/menu/background_tile.png"); off += 8320
    save(make_png(planar(s, off, 632, 94, 4), pal), f"{out}/menu/logo.png"); off += 29704
    ims = []
    for name in SIGNS:
        im = make_png(planar(s, off, 120, 61, 4), pal); save(im, f"{out}/menu/sign_{name}.png")
        ims.append(im); off += 3660
    for name in ICONS:
        im = make_png(planar(s, off, 64, 31, 4), pal); save(im, f"{out}/menu/icon_{name}.png")
        ims.append(im); off += 992
    sheet(ims, 4, f"{out}/menu/signs_sheet.png")
    assert off == len(s)
    bg = Image.open(f"{out}/menu/background_tile.png").convert("RGB")
    title = Image.new("RGB", (640, 350))
    for y in range(0, 350, 104):
        for x in range(0, 640, 320):
            title.paste(bg, (x, y))
    logo = Image.open(f"{out}/menu/logo.png").convert("RGBA")
    title.paste(logo, (4, 10), logo)
    title.save(f"{out}/menu/_title_background_preview.png")

    s = sec[4]; off = 0
    for b in range(7):
        ims = []
        for f in range(8):
            im = make_png(planar(s, off, 32, 12, 4), pal)
            save(im, f"{out}/menu/blink/blink{b}_frame_{f}.png"); ims.append(im); off += 192
        sheet(ims, 8, f"{out}/menu/blink/blink{b}_sheet.png", scale=3)
    for side in ("left", "right"):
        ims = []
        for f in range(16):
            im = make_png(planar(s, off, 48, 16, 4), pal)
            save(im, f"{out}/menu/scroller/{side}_{f:02d}.png"); ims.append(im); off += 384
        sheet(ims, 16, f"{out}/menu/scroller/{side}_sheet.png", scale=3)
    save(make_png(planar(s, off, 16, 16, 4), pal), f"{out}/menu/scroller/reel.png"); off += 128
    ims = []
    for name in RATINGS:
        im = make_png(planar(s, off, 72, 27, 4), pal); save(im, f"{out}/menu/rating_{name}.png")
        ims.append(im); off += 972
    sheet(ims, 4, f"{out}/menu/ratings_sheet.png")
    ims = []
    for c in range(33, 127):
        im = make_png(planar(s, off, 16, 16, 3), pal, transparent_zero=True)
        save(im, f"{out}/menu/font/{c:03d}.png"); ims.append(im); off += 96
    sheet(ims, 24, f"{out}/menu/font_sheet.png")
    assert off == len(s)

def extract_menu_tandy(tga, out, pal):
    """tgamain.dat: the 320x200 title screen for Tandy (planar, 4 planes)."""
    s = tga[0]; ims = []
    for i, c in enumerate(range(33, 127)):
        im = make_png(planar(s, i * 64, 8, 16, 4), pal, transparent_zero=True)
        save(im, f"{out}/menu/font/{c:03d}.png"); ims.append(im)
    sheet(ims, 32, f"{out}/menu/font_sheet.png", scale=3)
    assert len(s) == 94 * 64
    s = tga[1]; off = 0
    save(make_png(planar(s, 0, 320, 69, 4), pal), f"{out}/menu/logo.png"); off = 11040
    ims = []
    for name in SIGNS:
        im = make_png(planar(s, off, 64, 45, 4), pal); save(im, f"{out}/menu/sign_{name}.png")
        ims.append(im); off += 1440
    for name in ICONS:
        im = make_png(planar(s, off, 32, 23, 4), pal); save(im, f"{out}/menu/icon_{name}.png")
        ims.append(im); off += 368
    sheet(ims, 4, f"{out}/menu/signs_sheet.png", scale=3)
    for side in ("left", "right"):
        ims = []
        for f in range(16):
            im = make_png(planar(s, off, 24, 16, 4), pal)
            save(im, f"{out}/menu/scroller/{side}_{f:02d}.png"); ims.append(im); off += 192
        sheet(ims, 16, f"{out}/menu/scroller/{side}_sheet.png", scale=3)
    save(make_png(planar(s, off, 8, 16, 4), pal), f"{out}/menu/scroller/reel.png"); off += 64
    im = make_png(planar(s, off, 144, 20, 4), pal); off += 1440
    save(im, f"{out}/menu/ratings_all.png")
    for i, name in enumerate(RATINGS):
        save(im.crop((i * 36, 0, i * 36 + 36, 20)), f"{out}/menu/rating_{name}.png")
    assert off == len(s)

def extract_cga_main(sec, out, pal):
    """cgamain.dat: everything (in-level and title screen) in CGA 2-bit packed form."""
    # section 0: lemmings, each frame = 2-bit image then 2-bit mask (same size)
    off = 0; anims = []
    for idx, (name, nf, w, h, _bpp) in enumerate(LEMMING_ANIMS):
        ims = []
        for f in range(nf):
            n = packed2_size(w, h)
            im = make_png(packed2(sec[0], off, w, h), pal, mask=packed2(sec[0], off + n, w, h))
            save(im, f"{out}/lemmings/{idx:02d}_{name}/frame_{f:02d}.png"); ims.append(im)
            off += 2 * n
        anims.append(dict(index=idx, name=name, images=ims))
    assert off == len(sec[0])
    lemming_sheets(out, anims)
    # section 1: masks (2-bit, 11 = remove) and countdown digits 9..1
    s = sec[1]; off = 0
    for name, nf, w, h in MASKS:
        ims = []
        for f in range(nf):
            im = make_png(packed2(s, off, w, h), pal, transparent_zero=True)
            save(im, f"{out}/masks/{name}_{f:02d}.png"); ims.append(im); off += packed2_size(w, h)
        sheet(ims, nf, f"{out}/masks/{name}_sheet.png", scale=4)
    ims = []
    for d in range(9, 0, -1):
        im = make_png(packed2(s, off, 8, 8), pal, transparent_zero=True)
        save(im, f"{out}/masks/countdown_{d}.png"); ims.append(im); off += 16
    sheet(ims, 9, f"{out}/masks/countdown_sheet.png", scale=4)
    assert off == len(s)
    # section 2: panel, font, digits, then the 320x200 title screen pieces
    s = sec[2]; off = 0
    save(make_png(packed2(s, 0, 320, 40), pal), f"{out}/panel/skill_panel.png"); off = 3200
    ims = []
    for c in range(33, 127):
        im = make_png(packed2(s, off, 8, 16), pal, transparent_zero=True)
        save(im, f"{out}/font/{c:03d}.png"); ims.append(im); off += 32
    sheet(ims, 32, f"{out}/font_sheet.png", scale=3)
    ims = []
    for d in range(10):
        for side in ("r", "l"):
            im = make_png(packed2(s, off, 8, 8), pal, transparent_zero=True)
            save(im, f"{out}/panel/skill_digit_{d}_{side}.png"); ims.append(im); off += 16
    sheet(ims, 20, f"{out}/panel/skill_digits_sheet.png", scale=4)
    save(make_png(packed2(s, off, 320, 67), pal), f"{out}/menu/logo.png"); off += packed2_size(320, 67)
    ims = []
    for name in SIGNS:
        im = make_png(packed2(s, off, 64, 45), pal); save(im, f"{out}/menu/sign_{name}.png")
        ims.append(im); off += packed2_size(64, 45)
    for name in ICONS:
        im = make_png(packed2(s, off, 32, 23), pal); save(im, f"{out}/menu/icon_{name}.png")
        ims.append(im); off += packed2_size(32, 23)
    sheet(ims, 4, f"{out}/menu/signs_sheet.png", scale=3)
    for side in ("left", "right"):
        ims = []
        for f in range(16):
            im = make_png(packed2(s, off, 24, 16), pal)
            save(im, f"{out}/menu/scroller/{side}_{f:02d}.png"); ims.append(im); off += 96
        sheet(ims, 16, f"{out}/menu/scroller/{side}_sheet.png", scale=3)
    save(make_png(packed2(s, off, 8, 16), pal), f"{out}/menu/scroller/reel.png"); off += 32
    im = make_png(packed2(s, off, 144, 20), pal); off += packed2_size(144, 20)
    save(im, f"{out}/menu/ratings_all.png")
    for i, name in enumerate(RATINGS):
        save(im.crop((i * 36, 0, i * 36 + 36, 20)), f"{out}/menu/rating_{name}.png")
    assert off == len(s)

# ============================================================================
# level styles: GROUNDxO.DAT + VGAGRx.DAT / CGAGRx.DAT
TRIGGER_EFFECTS = {0: "none", 1: "exit", 4: "triggered trap", 5: "drown",
                   6: "disintegrate (fire etc.)", 7: "one-way left", 8: "one-way right", 9: "steel"}

def parse_ground(blob):
    objs = []
    for i in range(16):
        o = blob[i * 28:(i + 1) * 28]
        (flags, start, nframes, w, h, fsize, maskoff, cga_fsize, cga_maskoff,
         tx, ty, tw, th, teff, base, preview, cga_base, snd) = struct.unpack("<HBBBBHHHHHHBBBHHHB", o)
        if w == 0:
            continue
        objs.append(dict(index=i, anim_flags=flags, start_frame=start, frames=nframes,
                         width=w, height=h, frame_bytes=fsize, mask_offset=maskoff,
                         cga_frame_bytes=cga_fsize, cga_mask_offset=cga_maskoff,
                         trigger_left=tx * 4, trigger_top=ty * 4 - 4,
                         trigger_width=(tw or 256) * 4, trigger_height=(th or 256) * 4,
                         trigger_effect=teff, trigger_effect_name=TRIGGER_EFFECTS.get(teff, "?"),
                         data_offset=base, preview_offset=preview, cga_data_offset=cga_base,
                         sound=snd))
    terr = []
    for i in range(64):
        w, h, img, msk, cga_msk = struct.unpack_from("<BBHHH", blob, 448 + i * 8)
        if w == 0:
            continue
        terr.append(dict(index=i, width=w, height=h, image_offset=img, mask_offset=msk,
                         cga_mask_offset=cga_msk))
    p = blob[960:]
    pals = dict(ega_custom=p[0:8], ega_standard=p[8:16], ega_preview=p[16:24],
                vga_custom=p[24:48], vga_standard=p[48:72], vga_preview=p[72:96])
    return objs, terr, pals

def extract_ground(game_dir, out, mode, P, gs):
    blob = open(os.path.join(game_dir, f"ground{gs}o.dat"), "rb").read()
    objs, terr, pals = parse_ground(blob)
    pal = P.ingame(mode, pals["vga_custom"], pals["ega_custom"])
    cga = mode == "cga"
    terr_data, obj_data = lemdat.load(os.path.join(game_dir, f"{'cga' if cga else 'vga'}gr{gs}.dat"))
    d = f"{out}/ground{gs}"
    palette_swatch(pal, f"{d}/palette.png")
    pieces = {}; tims = []
    for t in terr:
        w, h = t["width"], t["height"]
        if cga:   # 2-bit image at image_offset, 2-bit mask at the "unknown" field
            im = make_png(packed2(terr_data, t["image_offset"], w, h), pal,
                          mask=packed2(terr_data, t["cga_mask_offset"], w, h))
        else:     # 3 planes (+8) and a 1-plane mask
            im = make_png(planar(terr_data, t["image_offset"], w, h, 3), pal,
                          mask=planar(terr_data, t["mask_offset"], w, h, 1), add=8)
        save(im, f"{d}/terrain/terrain_{t['index']:02d}.png"); tims.append(im)
        pieces[t["index"]] = im
    sheet(tims, 8, f"{d}/terrain_sheet.png", scale=1)
    oframes = {}
    for o in objs:
        w, h = o["width"], o["height"]; ims = []
        for f in range(o["frames"]):
            if cga:
                a = o["cga_data_offset"] + f * o["cga_frame_bytes"]
                im = make_png(packed2(obj_data, a, w, h), pal,
                              mask=packed2(obj_data, a + o["cga_mask_offset"], w, h))
            else:
                a = o["data_offset"] + f * o["frame_bytes"]
                im = make_png(planar(obj_data, a, w, h, 4), pal,
                              mask=planar(obj_data, a + o["mask_offset"], w, h, 1))
            save(im, f"{d}/objects/object_{o['index']:02d}/frame_{f:02d}.png"); ims.append(im)
        sheet(ims, min(len(ims), 16), f"{d}/objects/object_{o['index']:02d}_sheet.png")
        oframes[o["index"]] = ims
    info = dict(objects=objs, terrain=terr,
                palettes={k: list(v) for k, v in pals.items()}, palette_used=pal)
    with open(f"{d}/ground{gs}_info.json", "w") as f:
        json.dump(info, f, indent=1)
    return pieces, oframes, objs, pal

# ============================================================================
# special levels: VGASPECx.DAT / CGASPECx.DAT
def unrle(s, p):
    out = bytearray()
    while True:
        b = s[p]; p += 1
        if b == 0x80:
            return bytes(out), p
        if b < 0x80:
            out += s[p:p + b + 1]; p += b + 1
        else:
            out += bytes([s[p]]) * (257 - b); p += 1

def extract_special(game_dir, out, mode, P, n):
    if mode == "cga":
        s = lemdat.load(os.path.join(game_dir, f"cgaspec{n}.dat"))[0]
        p = 0; data = b""
        for _ in range(4):
            chunk, p = unrle(s, p); assert len(chunk) == 9600; data += chunk
        assert p == len(s)
        rows = packed2(data, 0, 960, 160); pal = CGA_MODE5; add = 0
    else:
        s = lemdat.load(os.path.join(game_dir, f"vgaspec{n}.dat"))[0]
        p = 40; rows = []
        for _ in range(4):
            chunk, p = unrle(s, p); assert len(chunk) == 14400
            rows += planar(chunk, 0, 960, 40, 3)
        assert p == len(s)
        pal = P.ingame(mode, s[0:24], s[32:40]); add = 8
    mask = [[1 if v else 0 for v in r] for r in rows]
    im = make_png(rows, pal, mask=mask, add=add)
    save(im, f"{out}/special/spec{n}.png")
    palette_swatch(pal, f"{out}/special/spec{n}_palette.png")
    return im

# ============================================================================
# levels
def parse_level(b):
    hdr = struct.unpack_from(">16H", b, 0)
    lv = dict(release_rate=hdr[0], lemmings=hdr[1], to_rescue=hdr[2], minutes=hdr[3],
              skills=dict(zip(("climber", "floater", "bomber", "blocker", "builder",
                               "basher", "miner", "digger"), hdr[4:12])),
              start_x=hdr[12], ground=hdr[13], special=hdr[14],
              title=b[0x7E0:0x800].decode("latin-1").strip())
    # read as vgalemmi.exe reads them (docs/disasm/vgalemmi_game.notes): an
    # object whose x word is 0 is not there (7BB8h); the terrain list ends at
    # the first piece whose first word is FFFFh (374Fh), and a piece's x is
    # the low 13 bits of that word (7C67h)
    objs = []
    for i in range(32):
        x, y, oid, mod, ud = struct.unpack_from(">hhHBB", b, 0x20 + i * 8)
        if x == 0:
            continue
        objs.append(dict(x=x - 16, y=y, id=oid, behind=bool(mod & 0x80),
                         only_on_terrain=bool(mod & 0x40), upside_down=bool(ud & 0x80)))
    terr = []
    for i in range(400):
        v = struct.unpack_from(">I", b, 0x120 + i * 4)[0]
        if v >> 16 == 0xFFFF:
            break
        flags = v >> 28
        y9 = (v >> 7) & 0x1FF
        terr.append(dict(x=((v >> 16) & 0x1FFF) - 16, y=(y9 - 512 if y9 & 0x100 else y9) - 4,
                         id=v & 0x3F, no_overwrite=bool(flags & 8),
                         upside_down=bool(flags & 4), erase=bool(flags & 2)))
    steel = []
    for i in range(32):
        b0, b1, b2, b3 = b[0x760 + i * 4:0x764 + i * 4]
        if b0 == b1 == b2 == b3 == 0:
            continue
        steel.append(dict(x=((b0 << 1) | (b1 >> 7)) * 4 - 16, y=(b1 & 0x7F) * 4,
                          width=(b2 >> 4) * 4 + 4, height=(b2 & 0xF) * 4 + 4))
    lv.update(objects=objs, terrain=terr, steel=steel)
    return lv

def render_level(lv, grounds, specials, mode="vga"):
    """The level as the game shows it at the start: 1600 x 160, the game's x
    16-1615 (its view scrolls over x 16-1599 of its 1664). The objects are in
    their start frames; the game draws them on the screen each frame, over the
    level, and keeps them out of the level itself.

    For VGA and EGA these are vgalemmi.exe's own rules, from its code
    (docs/disasm/vgalemmi_game.notes: 374Fh, 7C67h, 7BB8h, the drawing routine
    at 8822h, 1A7Bh), and checked pixel for pixel against the game running in
    lemsim.py for all 120 levels (VGA). "Terrain" is a colour of 8-15,
    whatever drew it:
      * a piece flagged "no overwrite" goes only where there's no terrain,
        and that wins over "erase";
      * an object flagged "only on terrain" (which wins over "behind") goes
        only on terrain, and only in colour 4, or 5 where its own colour is
        odd (the routine fixes the other three bit planes);
      * an object flagged "behind" fills its whole rectangle where there's no
        terrain, its see-through pixels with 0;
      * on a special level, custom colour 0 (colours 7 and 8) is set to dark
        yellow (VGA 1F 1F 00, EGA 06), for the bricks.
    Tandy and CGA have their own programs, not checked: there, terrain is what
    the terrain pieces drew, and objects keep their colours and see-through
    pixels."""
    W, H = 1600, 160
    pieces, oframes, objinfo, pal = grounds[lv["ground"]]
    planar = mode in ("vga", "ega")
    buf = bytearray(W * H)          # colour numbers
    terr = bytearray(W * H)         # Tandy/CGA: 1 where terrain is
    if lv["special"]:
        spec = specials[lv["special"] - 1]
        sw, sh = spec.size
        sp = spec.tobytes()
        for y in range(min(sh, H)):
            for x in range(sw):
                v = sp[y * sw + x]
                if v != TRANSPARENT and 0 <= x + 304 < W:
                    buf[y * W + x + 304] = v
                    terr[y * W + x + 304] = 1
        pal = [tuple(spec.getpalette()[k:k + 3]) for k in range(0, 48, 3)]
        if mode == "vga":
            pal[7] = pal[8] = vga6_to_rgb(bytes([0x1F, 0x1F, 0]))[0]
        elif mode == "ega":
            pal[7] = pal[8] = ega200(6)

    def is_terrain(a):
        return buf[a] & 8 if planar else terr[a]

    def draw(im, X, Y, flip, how):
        w, h = im.size
        px = im.tobytes()
        for r in range(h):
            y = Y + r
            if not 0 <= y < H:
                continue
            row = px[(h - 1 - r if flip else r) * w:][:w]
            for c in range(w):
                x = X + c
                if not 0 <= x < W:
                    continue
                v = row[c]
                a = y * W + x
                if how == "behind" and planar:
                    if not is_terrain(a):
                        buf[a] = 0 if v == TRANSPARENT else v
                    continue
                if v == TRANSPARENT:
                    continue
                if how == "over":
                    buf[a] = v
                elif how == "piece":
                    buf[a] = v; terr[a] = 1
                elif how in ("under", "behind"):
                    if not is_terrain(a):
                        buf[a] = v
                        if how == "under":
                            terr[a] = 1
                elif how == "erase":
                    buf[a] = 0; terr[a] = 0
                elif how == "on terrain":
                    if is_terrain(a):
                        buf[a] = 4 | (v & 1) if planar else v

    for t in lv["terrain"]:
        if t["id"] not in pieces:
            continue
        how = "under" if t["no_overwrite"] else "erase" if t["erase"] else "piece"
        draw(pieces[t["id"]], t["x"], t["y"], t["upside_down"], how)
    for o in lv["objects"]:
        if o["id"] not in oframes:
            continue
        info = next(x for x in objinfo if x["index"] == o["id"])
        fr = info["start_frame"] if info["start_frame"] < info["frames"] else 0
        fr = o.get("frame", fr)         # (another frame, if the caller gives one)
        how = "on terrain" if o["only_on_terrain"] else "behind" if o["behind"] else "over"
        draw(oframes[o["id"]][fr], o["x"], o["y"], o["upside_down"], how)
    out = Image.new("P", (W, H))
    out.frombytes(bytes(buf))
    flat = [c for rgb in pal[:16] for c in rgb]
    out.putpalette(flat + [0] * (768 - len(flat)))
    return out.convert("RGB")

def extract_levels(game_dir, out, grounds, specials, write_json, mode):
    summary = []; thumbs = []
    for n in range(10):
        path = os.path.join(game_dir, f"level{n:03d}.dat")
        if not os.path.exists(path):
            continue
        for k, b in enumerate(lemdat.load(path)):
            lv = parse_level(b)
            safe = "".join(c if c.isalnum() else "_" for c in lv["title"]).strip("_")[:40]
            im = render_level(lv, grounds, specials, mode)
            save(im, f"{out}/levels/level{n:03d}_{k}_{safe}.png")
            thumbs.append(im.resize((800, 80), Image.BILINEAR))
            lv["file"] = f"level{n:03d}.dat"; lv["section"] = k
            summary.append(lv)
    ov = Image.new("RGB", (1600, 82 * ((len(thumbs) + 1) // 2)))
    for i, t in enumerate(thumbs):
        ov.paste(t, ((i % 2) * 800, (i // 2) * 82))
    ov.save(f"{out}/levels/_overview_all_levels.png")
    if write_json:
        with open(f"{out}/levels/levels.json", "w") as f:
            json.dump(summary, f, indent=1)
    return summary

# ============================================================================
def extract_mode(game_dir, root, mode, P):
    out = os.path.join(root, mode)
    os.makedirs(out, exist_ok=True)
    print(f"[{mode}]")
    grounds = {gs: extract_ground(game_dir, out, mode, P, gs) for gs in range(5)}
    menu_pal = P.menu(mode)
    palette_swatch(menu_pal, f"{out}/palettes/menu.png")
    palette_swatch(grounds[0][3], f"{out}/palettes/ingame_style0.png")
    if mode == "cga":
        extract_cga_main(lemdat.load(os.path.join(game_dir, "cgamain.dat")), out, CGA_MODE5)
    else:
        main = lemdat.load(os.path.join(game_dir, "main.dat"))
        extract_main_ingame(main, out, grounds[0][3])
        if mode == "tandy":
            extract_menu_tandy(lemdat.load(os.path.join(game_dir, "tgamain.dat")), out, menu_pal)
        else:
            extract_menu_vga(main, out, menu_pal)
    specials = [extract_special(game_dir, out, mode, P, n) for n in range(4)]
    lv = extract_levels(game_dir, out, grounds, specials, write_json=(mode == "vga"), mode=mode)
    print(f"  5 styles, 4 special pictures, {len(lv)} levels")

def main():
    args = sys.argv[1:]
    modes = [a for a in args if a in MODES] or list(MODES)
    paths = [a for a in args if a not in MODES]
    game_dir = os.path.abspath(paths[0] if paths else os.path.join(HERE, "..", "Game_Files"))
    root = os.path.abspath(paths[1] if len(paths) > 1 else os.path.join(HERE, "..", "extracted", "graphics"))
    P = Palettes(game_dir)
    for mode in modes:
        extract_mode(game_dir, root, mode, P)
    print("done ->", root)

if __name__ == "__main__":
    main()
