# PC Lemmings: how the graphics are stored (VGA, EGA, Tandy and CGA)

These notes describe the graphics files of the IBM PC version in `Original_IBM/Game_Files/`, as
decoded by `tools/extract_graphics.py`. Every format below was checked by decoding the files,
confirming that every byte of every section is accounted for (the extractor asserts this), and
looking at the results. Where something is inferred rather than proven, it says so.

The community `lemmings_*_file_format.txt` notes (by ccexplore, rt, Mindless and others, at
https://www.camanis.net/lemmings/files/docs/, not included here) cover the VGA formats in more depth; this document agrees with them except where noted.

## Quick tour of the files

| File | Used by | What's inside |
|---|---|---|
| `main.dat` (7 sections) | VGA, EGA, Tandy | Lemming animations, terrain-removal masks, skill panels, fonts, 640×350 title screen |
| `tgamain.dat` (2 sections) | Tandy | 320×200 title screen pieces and font |
| `cgamain.dat` (4 sections) | CGA | Everything above, redrawn in CGA's 4 colours |
| `vgagr0-4.dat` (2 sections) | VGA, EGA, Tandy | Level styles: section 0 = terrain pieces, section 1 = objects |
| `cgagr0-4.dat` (2 sections) | CGA | The same pieces in CGA form |
| `ground0o-4o.dat` (1056 bytes, not compressed) | all | Directory for both `vgagrN` and `cgagrN`: sizes, offsets, object behaviour, EGA/VGA palettes |
| `vgaspec0-3.dat` / `cgaspec0-3.dat` | VGA, EGA, Tandy / CGA | One 960×160 picture each for the 4 special levels |
| `level000-009.dat` (8 sections) | all | 8 levels per file |
| `vgalemmi.exe`, `tgalemmi.exe`, `cgalemmi.exe` | | The three game programs (PKLITE packed). VGA and EGA share `vgalemmi.exe` (`vgalemmi -v` or `-e`) |

Which files each program opens was checked from the file names in each unpacked exe.
`tgalemmi.exe` names `tgamain.dat`, `vgagr0.dat` and `vgaspec0.dat` but not `main.dat`. Tandy
still needs the lemmings and the panel, so it almost certainly opens `main.dat` by pointing 3 bytes
into the string `tgamain.dat`. This is an inference to confirm in the disassembly.

Style numbers: 0 = dirt, 1 = hell/brick, 2 = pink marble, 3 = gold pillar, 4 = crystal.

## 1. The `.DAT` compression

A compressed file is a list of sections. Each section has a 10-byte header:

| Offset | Size | Meaning |
|---|---|---|
| 0 | u8 | Number of valid bits in the **last** byte of the compressed data |
| 1 | u8 | Checksum: XOR of all compressed data bytes |
| 2 | u32 big-endian | Decompressed size |
| 6 | u32 big-endian | Compressed size **including** this header |

The data is an LZ77 variant that runs **backwards**: bits are read from the last byte of the
compressed data (least significant bit first) and the output is filled from its end to its start.
Multi-bit fields are assembled most-significant-bit first.

| Code | Meaning |
|---|---|
| `0 0 nnn` | copy n+1 literal bytes (1-8), each 8 bits |
| `0 1 oooooooo` | repeat 2 bytes from offset o+1 |
| `1 0 0` + 9 bits | repeat 3 bytes, offset 1-512 |
| `1 0 1` + 10 bits | repeat 4 bytes, offset 1-1024 |
| `1 1 0` + 8-bit n + 12-bit o | repeat n+1 bytes, offset 1-4096 |
| `1 1 1` + 8-bit n | copy n+9 literal bytes (9-264) |

"Offset" points forwards from the write position into bytes already produced. Implemented in
`tools/lemdat.py` (`python3 lemdat.py file.dat` lists section sizes). Every compressed file in this
copy decodes with matching checksums and exact sizes.

## 2. Two ways of storing pixels

**Planar (VGA, EGA, Tandy files).** A W×H image with B bitplanes is B blocks of (W/8)×H bytes, one
after another. In each byte the most significant bit is the leftmost pixel. Colour number =
`bit(plane0) + 2·bit(plane1) + 4·bit(plane2) + 8·bit(plane3)`. Images use as few planes as they need:
2 planes for most lemmings, 3 for terrain and diggers/builders/bashers/miners/floaters, 4 for objects,
panel and title screen, 1 for masks.

**Packed 2-bit (CGA files).** 4 pixels per byte, leftmost pixel in the top two bits, W/4 bytes per
row: exactly CGA video memory's layout. Transparency is a second 2-bit image of the same size
(`11` = solid, `00` = see-through), so the game can AND/OR it straight into video memory.

Even the Tandy files are planar, although Tandy video memory is packed (2 pixels per byte), so the
Tandy version must convert while loading.

## 3. Colours in each mode

| Mode | Screen | Where the colours come from |
|---|---|---|
| VGA | 320×200 in levels, 640×350 title | 6-bit RGB (0-63) tables in `vgalemmi.exe` and `groundNo.dat` |
| EGA | same | EGA palette register values in the same files |
| Tandy | 320×200 everywhere | Fixed 16-colour RGBI; the game never sets the palette registers |
| CGA | 320×200 everywhere | Fixed 4 colours |

**In a level (VGA, EGA, Tandy):** colours 0-6 are fixed, colour 7 is a copy of the style's
first custom colour (it draws builder bricks and the mini-map), and 8-15 are the style's 8
custom colours. So lemmings and the panel look the same in every level and the terrain is recoloured
per style. The frying (fire-death) animation uses colours 8 and 9, so it changes with the style.

* VGA fixed colours: `vgalemmi.exe` unpacked image offset `0xC048` (black, blue 10 10 38,
  green 00 2C 00, skin 3C 34 34, yellow 2C 2C 00, red 3C 08 08, grey 20 20 20). Custom: `vga_custom`
  in `groundNo.dat`, or bytes 0-23 of `vgaspecN.dat`.
* EGA fixed colours: offset `0xC038` (`00 11 02 17 16 14 07`). Custom: `ega_custom` in `groundNo.dat`,
  or bytes 32-39 of `vgaspecN.dat`. **These are 200-line EGA values**: bits 0-2 are B, G, R and bit 4
  is intensity, which gives the 16 CGA/RGBI colours (0x11 light blue, 0x17 white, 0x16 yellow, 0x14
  light red). This is what EGA shows in 320×200 mode. The 64-colour reading in the community notes
  turns the lemmings' blue body into a dull teal, so it can't be the one the game uses in levels.
* The 64-colour ("350-line", rgbRGB) EGA values are used on the 640×350 screens: `ega_preview` in
  `groundNo.dat` and bytes 24-31 of `vgaspecN.dat` (level preview), and the EGA title screen
  palette at exe offset `0xE3B0`. The VGA title screen palette is at `0xE3C0`.
* Tandy: the in-level colours are taken to be the same RGBI colours as EGA. The same `00 11 02 17…`
  table is in `tgalemmi.exe` and Tandy loads `groundNo.dat`. The exe only writes the Tandy page
  register, never the palette registers, so the colours have to be mapped while loading the planar
  graphics; the EGA values are already RGBI numbers. This is inferred. The Tandy title screen
  (`tgamain.dat`) is drawn straight in the default 16 RGBI colours, and it looks right that way.
* CGA: `cgalemmi.exe` sets BIOS mode 5 (`mov ax,5 / int 10h`) and never touches the palette, so the
  colours are black, light cyan, light red and white. On a composite monitor mode 5 shows as shades
  of grey. If the game looks cyan/magenta on real hardware, swap colour 2; it's one line in
  `CGA_MODE5`.

The `vga_standard`/`ega_standard` arrays in `groundNo.dat` are not used by the game.

### Unpacking the exes

All three exes are PKLITE 1.x ("extra" mode). `tools/pklite.py` unpacks the load image from file
offset 752 (literals XORed with `16 - bits used in the current word`). Relocations are not rebuilt.

## 4. `main.dat` (VGA, EGA, Tandy)

| Section | Size | Content |
|---|---|---|
| 0 | 21104 | Lemming animations (table below) |
| 1 | 388 | 1-plane masks: bash r/l (4 frames 16×10), mine r/l (2 frames 16×13), explosion hole (16×22), bomber countdown digits **9 down to 0** (8×8) |
| 2 | 8384 | "High performance" (IBM PS/2) skill panel 320×40; 20 skill-count digits 8×8 1 plane (each digit as a right-half and left-half version: `0r 0l 1r 1l …`, used by all machine types); status font 38 chars 8×16 3 planes (`%0123456789-A…Z`) |
| 3 | 61968 | Title screen: background tile 320×104 2 planes; logo 632×94; six 120×61 signs (F1, F2, F3, level rating, Exit, F4); two 64×31 icons (music note, FX) |
| 4 | 36080 | Title screen: 7 blinking-eye sets × 8 frames 32×12; scroller ends (left, right) 16 frames 48×16; reel 16×16; ratings Mayhem/Taxing/Tricky/Fun 72×27; menu font `!`..`~` 16×16 3 planes |
| 5 | 758 | Unknown, identical in `cgamain.dat`; not graphics |
| 6 | 8224 | Standard skill panel 320×40 and status font (8×16, 3 planes) used by the normal PC/Tandy/Amstrad machine types |

Lemming animations, in file order (all 16 pixels wide except the explosion):

| # | Animation | Frames | Size | Planes |
|---|---|---|---|---|
| 0/2 | walking right / left | 8 | 16×10 | 2 |
| 1/3 | jumping (one-step up) r/l | 1 | 16×10 | 2 |
| 4 | digging | 16 | 16×14 | 3 |
| 5/6 | climbing r/l | 8 | 16×12 | 2 |
| 7 | drowning | 16 | 16×10 | 2 |
| 8/9 | hoisting (top of climb) r/l | 8 | 16×12 | 2 |
| 10/11 | building r/l | 16 | 16×13 | 3 |
| 12/13 | bashing r/l | 32 | 16×10 | 3 |
| 14/15 | mining r/l | 24 | 16×13 | 3 |
| 16/17 | falling r/l | 4 | 16×10 | 2 |
| 18-21 | opening umbrella r, floating r, opening l, floating l | 4 each | 16×16 | 3 |
| 22 | splatting | 16 | 16×10 | 2 |
| 23 | exiting | 8 | 16×13 | 2 |
| 24 | frying | 14 | 16×14 | 4 |
| 25 | blocking | 16 | 16×10 | 2 |
| 26/27 | shrugging (out of bricks) r/l | 8 | 16×10 | 2 |
| 28 | "Oh no!" | 16 | 16×10 | 2 |
| 29 | explosion | 1 | 32×32 | 3 |

Colour 0 is transparent in lemming sprites.

## 5. `tgamain.dat` (Tandy title screen, 320×200)

All planar, 4 planes, drawn in the default RGBI colours. The pieces are smaller versions of the VGA
640×350 ones.

| Section | Content |
|---|---|
| 0 (6016) | Menu font `!`..`~`, 94 chars 8×16 |
| 1 (28064) | Logo 320×69; six signs 64×45; music/FX icons 32×23; scroller ends left/right 16 frames 24×16; reel 8×16; one 144×20 strip holding the four rating words (36 pixels each) |

There are no blinking eyes and no background tile on Tandy.

## 6. `cgamain.dat` (CGA, packed 2-bit)

| Section | Size | Content |
|---|---|---|
| 0 | 31744 | The same 30 lemming animations and frame sizes as `main.dat`; each frame is a 2-bit image followed by a 2-bit mask |
| 1 | 760 | Masks as in `main.dat` but 2-bit (bash, mine, explosion), then countdown digits 9 down to **1** (8×8, no 0) |
| 2 | 20400 | Skill panel 320×40; menu font `!`..`~` 8×16; 20 skill digits 8×8 (r/l); logo 320×67; six signs 64×45; icons 32×23; scroller ends 16+16 frames 24×16; reel 8×16; 144×20 ratings strip |
| 3 | 758 | Same unknown data as `main.dat` section 5 |

## 7. Level styles: `groundNo.dat` + `vgagrN.dat` / `cgagrN.dat`

`groundNo.dat` (1056 bytes, little-endian) serves both graphics files:

| Offset | Content |
|---|---|
| 0 | 16 object records × 28 bytes (unused = all zero) |
| 448 | 64 terrain records × 8 bytes (unused = all zero) |
| 960 | EGA: custom (in-level, 200-line), standard (unused), preview (350-line), 8 bytes each |
| 984 | VGA: custom, standard (unused), preview, 8 × RGB each |

**Terrain record** (8 bytes): width u8, height u8, image offset u16, mask offset u16, CGA mask offset
u16. VGA terrain is **3 planes + a 1-plane mask** (drawn as colour 8 + value). CGA terrain is a
**2-bit image at the same image offset, with a 2-bit mask at the last field**. That last field was
unidentified in the community notes, and it explains why `cgagrN` section 0 is exactly the same
size as `vgagrN` section 0.

**Object record** (28 bytes):

| Offset | Size | Meaning |
|---|---|---|
| 0 | u16 | Animation: bit 0 set = plays once when triggered (traps), clear = loops. The entrance trapdoor has value 3 |
| 2 | u8 | Start frame |
| 3 | u8 | Number of frames |
| 4, 5 | u8, u8 | Width, height |
| 6 | u16 | VGA bytes per frame (4 planes + mask) |
| 8 | u16 | VGA offset of the mask within a frame |
| 10 | u16 | **CGA** bytes per frame (2-bit image + 2-bit mask) |
| 12 | u16 | **CGA** offset of the mask within a frame |
| 14, 16 | u16 | Trigger area left, top: pixels = left×4, top×4 − 4 |
| 18, 19 | u8 | Trigger area width, height: pixels = ×4 (0 means 256) |
| 20 | u8 | Trigger effect: 0 none, 1 exit, 4 triggered trap, 5 drown, 6 disintegrate (fire etc.), 7 one-way left, 8 one-way right, 9 steel (unused) |
| 21 | u16 | VGA offset of frame 0 in section 1 |
| 23 | u16 | VGA offset of the frame shown in the level preview |
| 25 | u16 | **CGA** offset of frame 0 in section 1 |
| 27 | u8 | Sound played by a triggered trap |

Fields 10, 12 and 25 were "unknown" in the community notes. They are the CGA layout, which is why
they are always 4/5 of the VGA values: 4 bits per pixel against 5. The entrance has no trigger effect:
the game treats it specially (it is slot 1 in every style, with animation value 3; slot 0 is always the exit). The trigger-area formulas are from the community notes
and are applied in `groundN_info.json`.

## 8. Special levels: `vgaspecN.dat` / `cgaspecN.dat`

One compressed section, which holds a second compression layer:

* `vgaspecN`: bytes 0-23 VGA custom colours, 24-31 EGA preview (350-line), 32-39 EGA in-level
  (200-line). Then 4 RLE chunks of 14,400 bytes, each a 960×40 strip in 3 planes.
* `cgaspecN`: no palette; 4 RLE chunks of 9,600 bytes, each a 960×40 strip in packed 2-bit.

RLE: byte `n` < 0x80 → copy the next n+1 bytes; n > 0x80 → repeat the next byte 257-n times;
0x80 → end of chunk. Colour 0 is empty space. In a level the picture is placed at x = 304.

In a level, the game sets the first custom colour (colour 8, and colour 7, its copy) to dark yellow
for the bricks: VGA `1F 1F 00`, EGA `06` (`vgalemmi.exe` 0x1A7B). The picture itself never uses colour 8.

## 9. Levels

Each 2048-byte level is a list of up to 400 terrain pieces, 32 objects and 32 steel areas, stamped
onto a 1600×160 map. They are the same for every display mode; only the pieces differ. Header
(big-endian u16): release rate, lemmings, to rescue, minutes, 8 skill counts (climber, floater,
bomber, blocker, builder, basher, miner, digger), start x, style, special picture (0 = none, else
number + 1).

* Object (8 bytes at 0x20): x+16 (u16), y (s16), object id (u16), flags (0x80 behind terrain,
  0x40 only visible on terrain), 0x8F if upside down. The game skips an object whose x word is 0.
* Terrain (4 bytes at 0x120): bits 31-29 flags (8 = don't overwrite, 4 = upside down, 2 = erase),
  bits 28-16 x+16 (13 bits), bits 15-7 y+4 (9-bit signed), bits 5-0 piece. The game reads pieces
  until the first whose top 16 bits are 0xFFFF (unused entries are 0xFFFFFFFF), so anything after
  that is never drawn (Taxing 27 has one piece of 0xFFFF22A6 with more after it).

How `vgalemmi.exe` draws a level (0x374F, 0x7C67, 0x7BB8 and the drawing routine at 0x8822, in
`disasm/vgalemmi_game.notes`; checked pixel for pixel on all 120 levels by running the game in
`tools/lemsim.py`). "Terrain" in each test is a colour of 8-15 (bit plane 3), whatever drew it:

* Terrain pieces go into the level in their order. A piece flagged "don't overwrite" goes only where
  there's no terrain, and that wins over "erase".
* Objects are never in the level: the game draws them on the screen every frame, over it, in their
  order. An ordinary object goes over what's there.
* "Only on terrain" (which wins if "behind" is set too) draws only where there's terrain, and only in
  colour 4, or 5 where the object's own colour is odd: the routine fixes the other three bit planes.
  So the one-way arrows are yellow or red in every style.
* "Behind" fills the object's whole rectangle where there's no terrain, and its see-through pixels
  there become 0.
* The game's level is 1664 pixels wide. Its view scrolls over x 16-1599 (the game's own x, which is
  the file's): the 1600×160 pictures here cover x 16-1615.
* Steel (4 bytes at 0x760): x and y in 4-pixel units, width and height (4..64) in 4-pixel units.
* Title: 32 bytes at 0x7E0.

## Output layout (`extracted/graphics/<mode>/`, mode = vga, ega, tandy, cga)

```
palettes/                in-level colours (style 0) and title screen colours
lemmings/                one folder per animation + *_sheet.png + _all_animations.png
masks/                   bash / mine / explosion masks and countdown digits
panel/                   skill panel, skill digits, status font
panel_high_performance/  PS/2 panel and status font (vga, ega, tandy)
menu/                    logo, signs, ratings, blink/, scroller/, font/
font/                    (cga) the single 8×16 font used everywhere
groundN/                 terrain/, objects/, sheets, palette, groundN_info.json
special/                 the 4 special-level pictures
levels/                  every level rendered at 1600×160 (as above), plus _overview_all_levels.png
                         (vga/levels/levels.json has all the decoded level data)
```

Individual PNGs are 8-bit indexed images with the game's own colour numbers (index 16 =
transparent). Lemmings and panels are coloured with style 0's custom colours. The EGA and Tandy
level graphics come from the same files as VGA, so those folders differ from `vga/` only in colours
(plus Tandy's own title screen).

## Running the extractor

```
cd Original_IBM/tools
python3 extract_graphics.py               # all modes: reads ../Game_Files, writes ../extracted/graphics
python3 extract_graphics.py cga ega       # just some modes
```

Needs Python 3 and Pillow (`pip3 install pillow`). It only reads the game files.
