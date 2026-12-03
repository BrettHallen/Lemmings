"""The conversion itself: game files in, the Next's files out."""
import datetime
import os
import struct
import zlib

from . import VERSION, FORMAT_VERSION
from . import pcformats as PC
from . import nextfiles as NX
from . import render as R
from . import screens as SC
from .source import GameSource


def write_png(path, rgb, w, h):
    raw = b"".join(b"\0" + bytes(rgb[y * w * 3:(y + 1) * w * 3]) for y in range(h))

    def chunk(t, data):
        return struct.pack(">I", len(data)) + t + data + struct.pack(">I", zlib.crc32(t + data) & 0xFFFFFFFF)

    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(png)


def folder(name):
    """the subfolder of the output folder that a file goes in (FORMAT.md):
    LEVELS for the levels, MUSIC for the driver, GFX for the graphics"""
    if name.endswith((".MAP", ".LVL")) or name == "INDEX.BIN":
        return "LEVELS"
    if name == "DRIVER.BIN":
        return "MUSIC"
    return "GFX"


def _write(out_dir, name, data):
    d = os.path.join(out_dir, folder(name))
    os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, name), "wb") as f:
        f.write(data)


def convert(game_path, out_dir, preview_dir=None, log=print, progress=None):
    """Read the game at game_path (a folder, a file in it, or a .zip) and write
    the Next's files into out_dir. Returns a list of warnings."""
    warnings = []
    src = GameSource(game_path)
    log(f"PC Lemmings found in {src.where}")
    os.makedirs(out_dir, exist_ok=True)
    if preview_dir:
        os.makedirs(preview_dir, exist_ok=True)
    steps = 120 + 12
    done = [0]

    def tick(k=1):
        done[0] += k
        if progress:
            progress(done[0], steps)

    img = PC.unpack_exe(src.read("vgalemmi.exe"))
    order, fixed21, at = PC.find_tables(img)
    if at != PC.LEVEL_ORDER_AT:
        warnings.append(f"VGALEMMI.EXE is a different build from the one this was made with "
                        f"(its tables are {at - PC.LEVEL_ORDER_AT:+d} bytes away): check the result")

    main = PC.sections(src, "main.dat")
    if len(main) < 7:
        raise PC.FormatError("MAIN.DAT has fewer than 7 sections")
    _write(out_dir, "LEMMINGS.BIN", NX.lemmings_bin(main, fixed21))
    _write(out_dir, "EXTRA.BIN", NX.extra_bin(main, PC.particles(img, at)))
    log("  LEMMINGS.BIN, EXTRA.BIN: the lemmings, the masks, the panel and its fonts")
    tables = PC.menu_tables(img, at)
    _write(out_dir, "MENU.BIN", SC.menu_bin(main, tables))
    _write(out_dir, "MENUBG.BIN", SC.menubg_bin(main))
    _write(out_dir, "PREVBG.BIN", SC.prevbg_bin(main))
    _write(out_dir, "TITLE.BIN", SC.title_bin(main, tables))
    _write(out_dir, "TITLEX.BIN", SC.titlex_bin(main, tables))
    log("  MENU.BIN, MENUBG.BIN, PREVBG.BIN, TITLE.BIN, TITLEX.BIN: the menu, the level "
        "preview and the results screen")
    tick()

    styles = []
    for gs in range(5):
        st = PC.style_graphics(src, gs)
        styles.append(st)
        _write(out_dir, f"STYLE{gs}.BIN", NX.style_bin(gs, st))
        tick()
    log("  STYLE0.BIN-STYLE4.BIN: the five styles' terrain and objects")

    specials = []
    for n in range(4):
        rows, custom = PC.special_picture(src, n)
        specials.append((rows, custom))
        _write(out_dir, f"SPEC{n}.BIN", NX.spec_bin(rows, custom))
        tick()
    log("  SPEC0.BIN-SPEC3.BIN: the special levels' pictures")

    if src.has("tandysnd.dat"):
        drv = NX.driver_bin(PC.sections(src, "tandysnd.dat")[0])
        if drv:
            _write(out_dir, "DRIVER.BIN", drv)
            log("  DRIVER.BIN: the music and sound effects (the Tandy driver)")
        else:
            warnings.append("TANDYSND.DAT isn't the driver the engine's music player was made "
                            "from, so there's no DRIVER.BIN (no music)")
    else:
        warnings.append("no TANDYSND.DAT, so there's no DRIVER.BIN (no music)")
    tick()

    raws = PC.levels_in_order(src, order)
    levels = []
    thumbs = []
    for n, raw in enumerate(raws):
        lv = PC.parse_level(raw)
        if not 0 <= lv["style"] < 5 or not 0 <= lv["special"] <= 4:
            raise PC.FormatError(f"level {n}: style {lv['style']}, special {lv['special']}?")
        st = styles[lv["style"]]
        spec_rows, spec_custom = specials[lv["special"] - 1] if lv["special"] else (None, None)
        pal6 = NX.level_palette(fixed21, spec_custom or st["custom"], lv["special"])
        terrain = R.terrain_map(lv, st, spec_rows)
        trig = R.trigger_map(lv, st)
        drops, ndoors = R.drop_points(lv)
        pic = R.draw_objects(terrain, lv, st)
        _write(out_dir, f"L{n:03d}.LVL", raw)
        _write(out_dir, f"L{n:03d}.MAP",
               NX.map_file(n, lv, raw, pal6, terrain, trig, drops, ndoors, st,
                           spec_custom or st["custom"], SC.thumbnail(pic, PC.LEVEL_W)))
        levels.append((lv, raw))
        if preview_dir:
            rgbs = [NX.next_rgb(c) for c in pal6]
            rgb = bytearray(b"".join(bytes(rgbs[v & 15]) for v in pic))
            name = f"L{n:03d}_{PC.RATINGS[n // 30]}_{n % 30 + 1:02d}.png"
            write_png(os.path.join(preview_dir, name), rgb, PC.LEVEL_W, PC.LEVEL_H)
            thumbs.append(rgb)
        tick()
    _write(out_dir, "INDEX.BIN", NX.index_bin(levels))
    log(f"  L000-L119 (.MAP and .LVL), INDEX.BIN: the 120 levels "
        f"(FUN 1: {levels[0][1][0x7E0:0x800].decode('latin-1').strip()!r})")

    if preview_dir and thumbs:
        _overview(preview_dir, thumbs)
        log(f"  previews in {preview_dir}")

    _write_report(out_dir, src, warnings)
    tick()
    for w in warnings:
        log(f"warning: {w}")
    log(f"Done: {out_dir}")
    return warnings


def _overview(preview_dir, thumbs):
    """all 120 levels at a quarter size, four ratings across"""
    W, H = PC.LEVEL_W // 4, PC.LEVEL_H // 4
    cols, rows = 4, 30
    OW, OH = cols * (W + 4), rows * (H + 4)
    out = bytearray(OW * OH * 3)
    for n, rgb in enumerate(thumbs):
        ox, oy = (n // 30) * (W + 4), (n % 30) * (H + 4)
        for y in range(H):
            for x in range(W):
                s = ((y * 4 + 2) * PC.LEVEL_W + x * 4 + 2) * 3
                d = ((oy + y) * OW + ox + x) * 3
                out[d:d + 3] = rgb[s:s + 3]
    write_png(os.path.join(preview_dir, "_ALL_LEVELS.png"), out, OW, OH)


def _write_report(out_dir, src, warnings):
    lines = [f"Made by lemconv {VERSION} (file format {FORMAT_VERSION}) on "
             f"{datetime.date.today().isoformat()}",
             "from your own copy of PC Lemmings. These files hold the game's graphics and",
             "levels: they're for your own use, not to be shared.",
             "",
             "Read from:"]
    lines += [f"  {n:<13} {size:7d} bytes  CRC-32 {crc:08X}" for n, size, crc in src.inventory()]
    if warnings:
        lines += ["", "Warnings:"] + [f"  {w}" for w in warnings]
    with open(os.path.join(out_dir, "LEMCONV.TXT"), "w", newline="\r\n") as f:
        f.write("\n".join(lines) + "\n")
