"""The game's 640 x 350 screens (the menu, the level preview, the results)
made ready for the Next, which shows them at 640 x 256 with Layer 2 at 4 bits
a pixel: the same picture squeezed as a monitor shows 350 lines. Each of the
Next's lines shows the PC's line (2L + 1) x 350 / 512.

Layer 2's 640 x 256 x 4 memory: 320 columns of 2 pixels side by side (the left
one in the top 4 bits), each column 256 bytes top to bottom; 80K, 10 pages.

FORMAT.md describes the files: MENU.BIN, MENUBG.BIN, PREVBG.BIN, TITLE.BIN and
TITLEX.BIN, and the level preview's picture in each Lnnn.MAP."""
import struct

from . import FORMAT_VERSION
from .pcformats import planar, FormatError, TEXT_DS

PAGE = 8192
SCREEN_W, SCREEN_H, PC_H = 640, 256, 350
GLYPH_H = 12                        # the 16 x 16 letters, 12 rows high
GLYPH_ROWS = [(t * 2 + 1) * 16 // (2 * GLYPH_H) for t in range(GLYPH_H)]

# the text's pieces (the game's DS offsets): what each of MENU.BIN's 50 words points to
MENU_TEXT = [0x4C19, 0x4C2E, 0x4C4E,             # 0 time up, all accounted for, rescued / needed
             0x4C77, 0x4C9D, 0x4CB9,             # 3 ... for menu: mouse, joystick, keys
             0x4CD3, 0x4CFE, 0x4D20,             # 6 ... to retry level
             0x4D3F,                             # 9 your access code for level / is
             0x4D75, 0x4DA0, 0x4DC2,             # 10 ... for next level
             0x4F33, 0x4F77, 0x4FBC, 0x5003, 0x504E, 0x5091, 0x50DE, 0x512C, 0x517A,
             0x51CB,                             # 22 congratulations
             0x4BA0, 0x4BC3, 0x4BE5,             # 23 ... to continue
             0x4C5D, 0x4C71, 0x4D5D, 0x4D68,     # 26 places: rescued, needed, level, code
             0x49CE,                             # 30 the scroller's words
             0x4AD9,                             # 31 (C)MCMXCI Psygnosis Ltd ...
             0x4B0A,                             # 32 the level preview
             0x4B13, 0x4B19, 0x4B50, 0x4B57,     # 33 its places: number, title, lemmings, to save
             0x4B78, 0x4B83, 0x4B8B, 0x4B98,     # 37 release rate, minutes, "s", rating
             0x4C01,                             # 41 the ratings' names, 6 letters each
             0x4DE1, 0x4DF2,                     # 42 Enter Code, and its 10 places
             0x4DFE, 0x4E10, 0x4E1F,             # 44 Code for Level / Rating, its places
             0x4E27,                             # 47 Incorrect Code
             0x4E3A, 0x4E6E]                     # 48 Choose Input Type, and the mouse's line
MENU_PAL, MENU_PAL9, MENU_ROWS, MENU_FONT = 144, 192, 224, 256
MENU_TEXT_AT = MENU_FONT + 94 * 8 * GLYPH_H


def pc_line(line):
    """the PC's line that the Next's line shows"""
    return (2 * line + 1) * PC_H // (2 * SCREEN_H)


def lines_in(y0, h):
    """the Next's lines that show PC lines y0 to y0 + h - 1"""
    return [line for line in range(SCREEN_H) if y0 <= pc_line(line) < y0 + h]


def screen_row(row):
    """the Next's line for the PC's text row (16 lines each)"""
    return (row * 16 * SCREEN_H * 2 + PC_H) // (PC_H * 2)


def next9(c6):
    r, g, b = ((v * 7 + 31) // 63 for v in c6)
    return bytes([r << 5 | g << 2 | b >> 1, b & 1])


def pack(pc, bc0, ncols, lines):
    """the PC screen's pixels (rows of 640) at byte columns bc0 on, on the
    Next's lines given: column by column, as Layer 2 holds them"""
    out = bytearray()
    for bc in range(bc0, bc0 + ncols):
        for line in lines:
            r = pc[pc_line(line)]
            out.append(r[2 * bc] << 4 | r[2 * bc + 1])
    return bytes(out)


def full_screen(pc):
    return pack(pc, 0, SCREEN_W // 2, range(SCREEN_H))


# --------------------------------------------------------------- drawing as the game does

def background(main, top=0):
    """the menus' brown background, 640 x 350: the 320 x 104 tile over and
    over from line `top` down (black above it), the last 8 columns black"""
    tile = planar(main[3], 0, 320, 104, 2)
    return [[tile[(y - top) % 104][x % 320] if x < 632 and y >= top else 0
             for x in range(SCREEN_W)] for y in range(PC_H)]


def blit(pc, img, x0, y0, shadow=False, opaque=False):
    """img's pixels at (x0, y0): colour 0 see-through unless opaque; a shadow
    puts colour 0 where img has a pixel"""
    for y, row in enumerate(img):
        Y = y0 + y
        if not 0 <= Y < PC_H:
            continue
        dst = pc[Y]
        for x, c in enumerate(row):
            X = x0 + x
            if 0 <= X < SCREEN_W and (c or opaque):
                dst[X] = 0 if shadow else c


def menu_font(main):
    return [planar(main[4], 0x69B0 + g * 0x60, 16, 16, 3) for g in range(94)]


def draw_text(pc, font, text, at):
    """a piece of the game's text (column, row, a byte, letters to a CR; again
    until column 0) as 4D4Dh draws it"""
    i = at
    while text[i]:
        col, row = text[i] - 1, text[i + 1]
        i += 3
        while text[i] != 13:
            c = text[i]
            if 33 <= c <= 126:
                blit(pc, font[c - 33], col * 16, row * 16)
            col += 1
            i += 1
        i += 1


# --------------------------------------------------------------- the files

def menu_bin(main, t):
    """MENU.BIN (2 pages): the menus' colours, letters and text"""
    text = t["text"]
    out = bytearray(MENU_TEXT_AT)
    out[0:4] = b"MN" + bytes([FORMAT_VERSION, 0])
    for i, ds in enumerate(MENU_TEXT):
        o = ds - TEXT_DS
        if not 0 <= o < len(text):
            raise FormatError("VGALEMMI.EXE: the menus' text is not as expected")
        struct.pack_into("<H", out, 4 + 2 * i, MENU_TEXT_AT + o)
    out[128:138] = t["code_base"]
    out[138] = t["code_byte"]
    pal = t["pal"]
    out[MENU_PAL:MENU_PAL + 48] = pal
    for i in range(16):
        out[MENU_PAL9 + 2 * i:MENU_PAL9 + 2 * i + 2] = next9(pal[i * 3:i * 3 + 3])
    used = {out[MENU_PAL9 + 2 * i] for i in range(16)}
    out[139] = next(c for c in [0xE3] + list(range(256)) if c not in used)    # Layer 2's see-through
    for r in range(22):
        out[MENU_ROWS + r] = screen_row(r)
    for g, rows in enumerate(menu_font(main)):
        rows = [rows[r] for r in GLYPH_ROWS]
        o = MENU_FONT + g * 8 * GLYPH_H
        for bc in range(8):
            for r in range(GLYPH_H):
                out[o + bc * GLYPH_H + r] = rows[r][2 * bc] << 4 | rows[r][2 * bc + 1]
    out += text
    if len(out) > 2 * PAGE:
        raise FormatError("MENU.BIN came out too big")
    return bytes(out)


def menubg_bin(main):
    """MENUBG.BIN: the results screen's (and the code's) background, 10 pages"""
    return full_screen(background(main))


def prevbg_bin(main):
    """PREVBG.BIN: the level preview's background: black down to line 78 (where
    the level's picture goes), the tile from there"""
    return full_screen(background(main, 78))


# the menu (4401h): the logo, the six signs and their places, the icons, the ratings
LOGO = (8320, 632, 94)              # main.dat section 3
SIGN_AT, SIGN_W, SIGN_H = 8320 + 29704, 120, 61
ICON_AT, ICON_W, ICON_H = SIGN_AT + 6 * 3660, 64, 31        # the music note, FX
SIGNS = [(68, 120), (196, 120), (324, 120), (452, 120), (196, 197), (324, 197)]
ICON_XY = (351, 146)                # on the F3 sign (4E37h)
RATING_AT, RATING_W, RATING_H = 0x5A80, 72, 27              # section 4: Mayhem, Taxing, Tricky, Fun
RATING_XY = (486, 145)              # on the rating sign (4EA2h)
EYE_W, EYE_H = 32, 12               # section 4 from 0: 8 frames of 192 bytes a set
ENDS_AT, END_W, END_H = 0x2A00, 48, 16                      # the scroller's ends: left 16 frames, then right
REEL_AT = 0x5A00                    # the scroller's own 16 x 16 tile
SCROLL_Y = 334                      # the scroller's line (7CBCh): ends at x 0 and 592, the words at 48-607


def title_screen(main, t):
    """the menu as the game draws it before anything moves (4425h-4441h)"""
    pc = background(main)
    s3 = main[3]
    logo = planar(s3, LOGO[0], LOGO[1], LOGO[2], 4)
    blit(pc, logo, 0, 20, shadow=True)
    blit(pc, logo, 8, 10)
    for i, (x, y) in enumerate(SIGNS):
        sign = planar(s3, SIGN_AT + i * 3660, SIGN_W, SIGN_H, 4)
        blit(pc, sign, x - 8, y + 8, shadow=True)
        blit(pc, sign, x, y)
    text = t["text"]
    draw_text(pc, menu_font(main), text, 0x4AD9 - TEXT_DS)
    return pc


def title_bin(main, t):
    """TITLE.BIN: the menu's screen, 10 pages"""
    return full_screen(title_screen(main, t))


def titlex_bin(main, t):
    """TITLEX.BIN: what moves on the menu, each frame a rectangle of Layer 2's
    columns made over the menu's screen: the eyes, the F3 sign's icon, the
    rating, the scroller's ends and its tile; and the eyes' timing"""
    base = title_screen(main, t)
    s3, s4 = main[3], main[4]
    groups = []                     # (x, y, w, h, frames: each a list of rows of colours, opaque)

    for count, reset, x, y, src in t["eyes"]:
        if count == -32768:
            groups.append(None)
            continue
        groups.append((x, y, EYE_W, EYE_H,
                       [planar(s4, src + f * 192, EYE_W, EYE_H, 4) for f in range(8)]))
    icons = [planar(s3, ICON_AT + i * 992, ICON_W, ICON_H, 4) for i in range(2)]
    sign3 = planar(s3, SIGN_AT + 2 * 3660, SIGN_W, SIGN_H, 4)
    off = [r[:] for r in icons[0]]  # sound off: the sign again over the note before it (4E84h)
    for yy in range(ICON_H):
        for xx in range(ICON_W):
            c = sign3[ICON_XY[1] + yy - SIGNS[2][1]][ICON_XY[0] + xx - SIGNS[2][0]]
            if c:
                off[yy][xx] = c
    groups.append((ICON_XY[0], ICON_XY[1], ICON_W, ICON_H, [off, icons[1], icons[0]]))
    ratings = [planar(s4, RATING_AT + i * 972, RATING_W, RATING_H, 4) for i in range(4)]
    groups.append((RATING_XY[0], RATING_XY[1], RATING_W, RATING_H, ratings[::-1]))
    for side, x in ((0, 0), (1, 592)):
        groups.append((x, SCROLL_Y, END_W, END_H,
                       [planar(s4, ENDS_AT + side * 16 * 384 + f * 384, END_W, END_H, 4)
                        for f in range(16)]))
    groups.append((0, SCROLL_Y, 16, 16, [planar(s4, REEL_AT, 16, 16, 4)]))

    head = bytearray(256)
    head[0:4] = b"TX" + bytes([FORMAT_VERSION, len(groups)])
    data = bytearray()
    for gi, g in enumerate(groups):
        if g is None:
            continue
        x, y, w, h, frames = g
        bc0, ncols = x // 2, (x + w + 1) // 2 - x // 2
        lines = lines_in(y, h)
        size = ncols * len(lines)
        first = None
        for f in frames:
            pc = {pc_line(line): base[pc_line(line)][:] for line in lines}
            for line in lines:
                yy = pc_line(line) - y
                pc[pc_line(line)][x:x + w] = f[yy]
            at = 256 + len(data)
            if at // PAGE != (at + size - 1) // PAGE:          # (a frame never crosses a page)
                data += bytes(PAGE - at % PAGE)
                at = 256 + len(data)
            first = at if first is None else first
            data += pack(pc, bc0, ncols, lines)
        struct.pack_into("<HBBBBH", head, 8 + 8 * gi, bc0, lines[0], ncols, len(lines),
                         len(frames), first)
    for i, (count, reset, x, y, src) in enumerate(t["eyes"]):
        struct.pack_into("<hH", head, 128 + 4 * i, count, reset)
    return bytes(head + data)


# --------------------------------------------------------------- the level preview's picture

THUMB_X, THUMB_Y, THUMB_W, THUMB_H = 120, 20, 416, 39


def thumbnail(pic, lw):
    """the level's picture on its preview (7EB2h): every 4th pixel of every 4th
    row, from x 18 and row 6, at (120, 20); as the Next's lines and columns.
    Returns (first line, lines, the bytes column by column)"""
    lines = lines_in(THUMB_Y, THUMB_H)
    out = bytearray()
    for bc in range(THUMB_W // 2):
        for line in lines:
            j = pc_line(line) - THUMB_Y
            y = 6 + 4 * j
            px = []
            for i in (2 * bc, 2 * bc + 1):
                x = 18 + 4 * i
                px.append(pic[y * lw + x] & 15 if x < lw else 0)
            out.append(px[0] << 4 | px[1])
    return lines[0], len(lines), bytes(out)
