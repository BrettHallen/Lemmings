# The Next's Lemmings files (format 1)

What `lemconv` writes, for the Next's programs to read. All numbers are little-endian unless it says otherwise. A "page" is 8K (8,192 bytes), the Next's MMU page, so a file's pages can be read straight into the pages the program maps.

Everything in these files comes from the user's own copy of the game, converted on their computer. None of it ships with the engine.

The files go in three folders under the output folder, which is `/LEMMINGS` on the SD card, where `LEMMINGS.NEX` is too:

```
LEMMINGS/
    LEMMINGS.NEX  (the engine, not written by lemconv)
    LEMCONV.TXT
    GFX/          LEMMINGS.BIN, EXTRA.BIN, MENU.BIN, MENUBG.BIN, PREVBG.BIN, TITLE.BIN, TITLEX.BIN,
                  STYLE0.BIN-STYLE4.BIN, SPEC0.BIN-SPEC3.BIN
    LEVELS/       L000.MAP-L119.MAP, L000.LVL-L119.LVL, INDEX.BIN
    MUSIC/        DRIVER.BIN
```

| File | Size | What's in it | Read by |
| --- | --- | --- | --- |
| `LEMMINGS.BIN` | 77K | The lemmings' 30 animations, the skill panel and colours 0-6 | viewer, engine |
| `EXTRA.BIN` | 18K | The terrain masks (bash, mine, explosion), the bomb countdown digits, the skill-count digits, the status line's font and the explosion's particles | engine |
| `MENU.BIN` | 12K | The menu screens' 16 colours, their letters (16 × 12) and the game's own text for them | engine |
| `MENUBG.BIN` | 80K | The background of the results, the access code's and the input type's screens, at 640 × 256, ready for Layer 2 at 4 bits a pixel | engine |
| `PREVBG.BIN` | 80K | The level preview's background, the same way | engine |
| `TITLE.BIN` | 80K | The menu's screen, the same way | engine |
| `TITLEX.BIN` | 21K | What moves on the menu: the eyes, the sound option's icon, the rating's sign and the scroller's ends and tile, each made over the menu's screen | engine |
| `STYLE0.BIN`-`STYLE4.BIN` | 128-168K | Each style's terrain pieces, its objects' frames, its 8 colours and its 16 object records | viewer, engine |
| `SPEC0.BIN`-`SPEC3.BIN` | 251K | The special pictures, in the viewer's 1600-wide level buffer | viewer |
| `L000.LVL`-`L119.LVL` | 2K | Each level's own 2,048-byte record, in the game's order | viewer |
| `L000.MAP`-`L119.MAP` | 296K | Each level ready to play: its numbers, objects and steel, its trigger map, and its terrain at the full 1664 × 160 | engine |
| `INDEX.BIN` | 6K | The 120 levels' titles and numbers, for a level menu | engine |
| `DRIVER.BIN` | 22K | The Tandy music driver with its 21 tunes and 18 effects (`TANDYSND.DAT` decompressed) | viewer, engine |
| `LEMCONV.TXT` | | Which converter made the files, and the size and CRC-32 of each game file it read | people |

The levels are numbered 0-119 in the game's order: FUN 1-30, TRICKY 1-30, TAXING 1-30, MAYHEM 1-30. Level *n* is rating *n* / 30, number *n* mod 30 + 1.

`LEMMINGS.BIN`, `STYLEn.BIN`, `SPECn.BIN`, `Lnnn.LVL` and `DRIVER.BIN` are byte for byte what the viewer's `tools/convert.py` writes. The viewer's README describes them as well.

## Coordinates and colours

A level is **1664 × 160** pixels. x runs 0-1663, as the game counts it; the game's view scrolls over x 16-1599 and a lemming turns round at x < 16 or x ≥ 1664. Rows run 0-159. The game's own y is the row + 16: a lemming's y is the row of its feet + 16.

A level has 16 colours: 0-6 fixed (lemmings, panel), 8-15 the style's 8 (or the special picture's), and 7 a copy of 8 (builders' bricks). Terrain is colours 8-15 and air is 0: **bit 3 set means solid**. A builder's brick is the pixel's colour + 8.

Colours are kept two ways:
- **Next 9-bit:** two bytes, `RRRGGGBB` then `0000000B`: the two writes `NEXTREG 44h` takes. Each 3-bit level is the VGA level × 7 / 63, rounded.
- **VGA 6-bit:** three bytes R, G, B, each 0-63, as the game has them.

## Item banks: `LEMMINGS.BIN`, `EXTRA.BIN`, `STYLEn.BIN`

Each is a header, then a table of items, then the items' pixels.

- The table has an entry of 6 bytes for each item: width (byte), height (byte), the offset of its pixels in the file (24 bits), 0.
- An item's pixels go a column at a time, top to bottom (Layer 2's own order), a byte a pixel: the colour, or **FFh where it's see-through**.
- The number of items is the word at +28 of the header. The table starts right after the header.

### `LEMMINGS.BIN` (header 256 bytes)

| Offset | What |
| --- | --- |
| +0 | `LM` |
| +4 | Colours 0-6, VGA 6-bit (21 bytes) |
| +28 | Number of items (word) |
| +32 | The 30 animations, 6 bytes each: first item (word), frames, width, height, bit planes in the original |
| +212 | The skill panel's first item (word): the panel is 320 × 40, as two items of 160 × 40 |

The animations, in order: walking r, jumping r, walking l, jumping l, digging, climbing r/l, drowning, hoisting r/l, building r/l, bashing r/l, mining r/l, falling r/l, opening umbrella r, floating r, opening umbrella l, floating l, splatting, exiting, frying, blocking, shrugging r/l, "oh no", explosion (`Original_IBM/docs/graphics_formats.md` section 4). Colour 0 is see-through in them.

### `EXTRA.BIN` (header 256 bytes)

| Offset | What |
| --- | --- |
| +0 | `EX`, then the format version (byte) |
| +28 | Number of items (word) |
| +32 | The masks' first items (5 words): bash r (4 frames 16 × 10), bash l (4), mine r (2 frames 16 × 13), mine l (2), explosion (1, 16 × 22) |
| +48 | The bomb countdown digits' first item (word): 10 items, 8 × 8, digits 0 to 9 |
| +50 | The skill-count digits' first item (word): 20 items, 8 × 8: 0's right half, 0's left half, 1's right half and so on, as the game keeps them |
| +52 | The status font's first item (word): 38 items, 8 × 16 |
| +54 | The explosion's particles' first item (word): 51 items, 1 × 160, one for each of the explosion's frames 1-51 |
| +56 | The particles' colours (word): one item, 1 × 16 |
| +64 | The status font's characters in ASCII: `%0123456789-ABCDEFGHIJKLMNOPQRSTUVWXYZ` |

In the masks and the digits a pixel is 1 where it's set and FFh where it isn't. A mask's set pixels are the terrain a skill takes away. The font's pixels are colours, with FFh for 0.

The particles come from `VGALEMMI.EXE` (DS:2788h and DS:2778h), and their items are plain bytes, not pixels. A frame's item is the 80 particles' (dx, dy) as signed byte pairs from the exploding lemming's (x, row), where dx 80h means no particle. Particle *k* (0-79) is drawn in level colour *colours*[(80 − *k*) & 15].

### `STYLEn.BIN` (header 1024 bytes)

| Offset | What |
| --- | --- |
| +0 | `ST`, then the style (byte) |
| +4 | The style's 8 colours, VGA 6-bit (24 bytes) |
| +28 | Number of items (word) |
| +32 | The 64 terrain pieces' items (words, FFFFh where there's no piece). A piece's pixels are 8 + its colour |
| +160 | The 16 objects' first frames' items (words, FFFFh where there's no object). An object's frames follow each other |
| +192 | The 16 object records as they are in `GROUNDnO.DAT`, 28 bytes each (`graphics_formats.md` section 7): animation, start frame, frames, size, trigger area, trigger effect, trap sound |

## `Lnnn.MAP`: a level ready to play

37 pages, 303,104 bytes:

| Pages | What |
| --- | --- |
| 0 | The header (below), and the level's own record at +1800h |
| 1-3 | The trigger map: 41 rows of 416 cells, 17,056 bytes; at 4400h (page 3 + 400h) the level preview's picture; 0s elsewhere |
| 4-36 | The terrain: 1664 columns of 160 bytes, **51 columns a page** (as the viewer's level buffer), the last page holding 32 |

Column x is in page 4 + x / 51, at (x mod 51) × 160, a byte a row, top to bottom. A byte is 0 for air or the terrain's colour, 8-15. The special picture is already in it, and the terrain pieces are drawn by the game's own rules, all of them (`terrain_map` in `lemconv/render.py`). The objects are not, as in the game: it draws them on the screen each frame, over the level.

### Page 0

| Offset | Size | What |
| --- | --- | --- |
| 00h | 4 | `LEMM` |
| 04h | 1 | Format version (1) |
| 05h | 1 | Level, 0-119 |
| 06h | 1 | Rating, 0-3 (FUN, TRICKY, TAXING, MAYHEM) |
| 07h | 1 | Number in the rating, 1-30 |
| 08h | 1 | Release rate, 1-99 |
| 09h | 1 | Lemmings (the game takes at most 80) |
| 0Ah | 1 | Lemmings to rescue |
| 0Bh | 1 | Time, in minutes |
| 0Ch | 8 | Skills: climbers, floaters, bombers, blockers, builders, bashers, miners, diggers |
| 14h | 2 | Start x (the view's scroll) |
| 16h | 1 | Style, 0-4 |
| 17h | 1 | Special picture: 0 none, else 1-4 (`SPEC0`-`SPEC3`) |
| 18h | 2 | Level width: 1664 |
| 1Ah | 1 | Height: 160 |
| 1Bh | 1 | Columns a page: 51 |
| 1Ch | 1 | Terrain pages: 33 |
| 1Dh | 1 | First terrain page: 4 |
| 1Eh | 1 | First trigger map page: 1 |
| 1Fh | 1 | Trapdoors, 0-4 |
| 20h | 32 | Title (ASCII, padded with spaces) |
| 40h | 32 | The 16 colours, Next 9-bit (2 bytes each) |
| 60h | 48 | The 16 colours, VGA 6-bit (3 bytes each) |
| 90h | 16 | The four drop points A-D, x and the game's y (2 words each) |
| A0h | 1 | Steel areas, 0-32 |
| B0h | 24 | The level preview's colours 8-15, VGA 6-bit: the style's own (the game shows the preview with the menu's colours 0-7 and these) |
| C8h | 1 | The preview's picture: its first screen line (at 640 × 256) |
| C9h | 1 | Its lines |
| CAh | 2 | The view's scroll range, its left x: the least ... |
| CCh | 2 | ... and the most. The playfield's edges (the terrain's leftmost and rightmost columns, and the objects'), within the original's 16-1280; a playfield narrower than the view is centred. 0, 0: 16-1280 |
| 100h | 512 | The 32 object slots, 16 bytes each (below) |
| 300h | 256 | The steel areas, 8 bytes each: x, row, width, height in pixels (words) |
| 1800h | 2048 | The level's own record, as in `Lnnn.LVL` (its numbers are big-endian) |

On a special level, colours 7 and 8 are dark yellow (VGA 1Fh, 1Fh, 0), for the bricks, as the game sets them.

**Drop points:** lemming *n* drops in at point *n* mod 4. The game fills the four from its trapdoors (objects of type 1), at the trapdoor's (x + 24, row + 30), that last in the game's y: with one trapdoor A A A A, two A B B A, three A B C B, four A B C D. With none, all four are (256, 16).

**Object slot** (16 bytes), in the level's order. Slots the game skips (the record's x is 0) have FFh at +4 and nothing else.

| Offset | Size | What |
| --- | --- | --- |
| +0 | 2 | x (signed) |
| +2 | 2 | Row (signed) |
| +4 | 1 | Object type, 0-15 (in the style); 0 is the exit and 1 the trapdoor |
| +5 | 1 | Bit 0 upside down, bit 1 behind the terrain, bit 2 only on the terrain (which wins if both are set) |
| +6 | 1 | Trigger effect (as in the trigger map), 0 if none |
| +7 | 1 | Sound a trap makes |
| +8 | 8 | Its trigger area in cells: x, y, width, height (words, x and y signed). All 0 from slot 16 on: only the first 16 slots get one |

How the game draws them: an ordinary object goes over everything; "behind" fills its whole rectangle where there's no terrain, its see-through pixels with 0; "only on terrain" goes only where there's terrain, and only in colour 4, or 5 where its own colour is odd. An earlier object's colours 8-15 count as terrain to a later one (`graphics_formats.md` section 9).

### The trigger map

The game's own, as it is when play starts: 416 × 41 cells of 4 × 4 pixels, a row at a time. A lemming at x, row is in cell (row / 4) × 416 + x / 4. A cell's low 4 bits are the effect, its high 4 bits the object slot that put it there:

| Effect | |
| --- | --- |
| 0 | nothing (a trapdoor or a decoration can still leave its slot number) |
| 1 | exit |
| 2, 3 | a blocker's left and right sides (the game writes these in play) |
| 4 | trap |
| 5 | water |
| 6 | fire |
| 7, 8 | one-way wall, left only, right only |
| 9 | steel |

Steel goes in first, then the first 16 objects' areas over it, as the game does (37C2h, 3839h). `Original_IBM/docs/gameplay_mechanics.md` section 6 says what each effect does.

## `INDEX.BIN`

| Offset | What |
| --- | --- |
| +0 | `LEMI`, then the format version, the number of levels (120), ratings (4), levels a rating (30) |
| +16 | The ratings' names, 8 bytes each, padded with spaces |
| +64 | 120 entries of 48 bytes: title (32), rating, number, style, special, lemmings, to rescue, release rate, minutes, then 8 bytes of 0 |

## `DRIVER.BIN`

`TANDYSND.DAT` decompressed, padded with 0s to 5960h bytes (the driver's code, tables and tunes, and the memory it uses past them). The Z80 port in `../Viewer/src/tandy.asm` runs on this block, so it's only written when the game's driver is the one the port was made from (21,702 bytes, `Tand` at 4Eh).

## The menus' screens: `MENU.BIN`, `MENUBG.BIN`, `PREVBG.BIN`, `TITLE.BIN`, `TITLEX.BIN`

The PC draws its menu screens at 640 × 350 in 16 colours: the menu itself, the level preview, the results, the access code's and the input type's screens. `MAIN.DAT` has a 320 × 104 background tile (drawn over and over, its last 8 columns black), the menu's logo and signs, and the 16 × 16 letters; the text is the game's own, on a grid of 40 columns and 16-line rows. The Next shows them with Layer 2 at 640 × 256, 4 bits a pixel, the same picture squeezed as a monitor shows 350 lines: line *y* is the PC's line (2*y* + 1) × 350 / 512, rounded down, and a text row *r* starts on line *r* × 16 × 256 / 350, rounded.

`MENUBG.BIN`, `PREVBG.BIN` and `TITLE.BIN` are whole screens, 81,920 bytes each: Layer 2's 10 pages at 640 × 256 × 4, as they go in memory. Each byte is two pixels side by side, the left one in the top 4 bits; 256 bytes make a column of them, top to bottom, and 320 columns go left to right. `MENUBG.BIN` is the background tile all over; `PREVBG.BIN` is black down to the PC's line 78 and the tile from there (as the preview draws it); `TITLE.BIN` is the menu as the game draws it before anything moves: the background, the logo with its shadow, the six signs with theirs, and the copyright lines.

**The level preview's picture** is in each `Lnnn.MAP` (pages 1-3 at 4400h): the level with its objects, every 4th pixel of every 4th row from (18, 6), as the game draws it at (120, 20), 416 × 39. It's 208 byte columns (Layer 2's columns 60-267), each as many bytes as the header's C9h says, from the line at C8h.

`MENU.BIN` (2 pages at most):

| Offset | What |
| --- | --- |
| +0 | `MN`, the format version, 0 |
| +4 | 50 words: where in the file each piece of text is (below) |
| +128 | The access codes' 10 base letters, then the other byte the code takes |
| +139 | A colour (`RRRGGGBB`) none of the 16 is, for Layer 2's see-through register |
| +144 | The 16 colours, VGA 6-bit (3 bytes each) |
| +192 | The 16 colours, Next 9-bit |
| +224 | 22 bytes: the screen line each text row 0-21 starts on |
| +256 | The letters `!` to `~` (94), 96 bytes each: 8 columns of 2 pixels side by side, each column 12 bytes top to bottom (the left pixel in the top 4 bits); colour 0 is see-through. The 16 rows are cut to 12 by keeping rows 0, 2, 3, 4, 6, 7, 8, 10, 11, 12, 14 and 15 |
| +9280 | The game's text, as `VGALEMMI.EXE` keeps it (its DS:49CEh-52BBh) |

A piece of text is the game's own: a column (1-40; 0 ends the piece), a row, a byte (0: the letters' colour 0 is see-through; else they're drawn whole), then letters up to a CR (0Dh); then the next line the same way. A letter goes at x = (column - 1) × 16 and the row's line.

The 50 words point to (the game's DS offsets in brackets):

| Words | What |
| --- | --- |
| 0-2 | The results: time up, all accounted for, rescued / needed |
| 3-5, 6-8, 10-12 | "Press ... for menu", "... to retry level", "... for next level", each for a mouse, a joystick and the keys |
| 9 | The access code's line |
| 13-21 | The nine verdicts, in the game's order |
| 22 | The congratulations after the last level |
| 23-25 | "Press ... to continue" (mouse, joystick, keys) |
| 26-29 | Places the program writes into: the rescued % and the needed % (4 places each), the level's number (3) and the access code (10) |
| 30 | The scroller's words (49CEh): FFh stops it 100 frames, a CR starts it again |
| 31 | The copyright lines (4AD9h) |
| 32 | The level preview (4B0Ah), and 33-40 its places: the number in the rating (2), the title (32), the lemmings (3), the % to be saved (4), the release rate (2), the minutes (1), the "s" after them, the rating's name (6) |
| 41 | The ratings' names, 6 letters each (4C01h) |
| 42, 43 | The access code's screen (4DE1h), and its 10 places |
| 44-46 | A code that's right (4DFEh), and its places: the level's number (3) and the rating's name (6) |
| 47 | A code that's wrong (4E27h) |
| 48, 49 | The input type's screen (4E3Ah), and its mouse line (4E6Eh), shown only with a mouse |

`TITLEX.BIN`: a 256-byte header, then the pictures. Each picture is a rectangle of Layer 2's byte columns made over the menu's screen (the frame drawn where it goes, then cut out with the screen around it), column by column; no picture crosses a page.

| Offset | What |
| --- | --- |
| +0 | `TX`, the format version, the number of groups (15) |
| +8 | 15 groups, 8 bytes each: the first column (word), the first line, the columns, the lines, the frames, where the first frame is in the file (word). The next frame follows it, or starts the next page if it wouldn't fit in this one |
| +128 | The 10 eyes' counters: where each starts and what it starts again from (signed words) |

The groups: 0-9 the eyes (8 frames each; none for an eye the game doesn't use), 10 the sound option's icon (off, effects, music), 11 the rating's sign (FUN to MAYHEM), 12 and 13 the scroller's left and right ends (16 frames each), 14 the scroller's tile.

## How it was checked

`test/check_converter.py --game` runs the original game on each of the 120 levels (on Unicorn, through `Original_IBM/tools/lemsim.py`) and compares what it builds with the `.MAP` files: all 1664 × 160 pixels of terrain, the whole trigger map, the drop points and the number of lemmings. All 120 are the same, apart from three pixels at x 13-15 of MAYHEM 29's top row, which the game leaves out and the converter doesn't (a piece above the top of the level at x 5; that's left of the view and where lemmings turn round).

That check is what found the game's rules at the right-hand edge: a piece that would go past x 1663 loses 8 pixels at a time off its right until it doesn't (9967h). So TRICKY 27 and 28 and TAXING 14 end at x 1658 or so, not at the edge.
