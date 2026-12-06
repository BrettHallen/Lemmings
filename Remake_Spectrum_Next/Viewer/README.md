# Lemmings - Spectrum Next asset viewer and music player

The first step towards a Lemmings remake for the ZX Spectrum Next, in Z80 assembly, as with the Defender of the Crown ports: a viewer for the PC version's graphics and a player for its music, both converted at build time from your own copy of the game (`../../Original_IBM/Game_Files`). It shows the 120 levels as the game builds them, the lemmings' 30 animations and the skill panel, the 5 styles' terrain pieces and objects, and the 4 special pictures, and it plays the 21 tunes and 18 sound effects. There is no gameplay yet.

## TL;DR Summary
Run `./build.sh`, then copy the `LEMVIEW` folder in `build/sd/` (it holds `LEMVIEW.NEX` and the `LEM_GFX` folder) to your SD card and run the NEX file.

## Which versions it's built from
- **Graphics: VGA.** The VGA version has the most colours (16 on screen from 262,144: 7 fixed, 8 from the style or special picture, and colour 7 a copy of the first of those). The Next's 9-bit colours (3 bits a gun) are close to VGA's 6 bits a gun. VGA's 320×200 picture, and its 320×160 view of a level, fit Layer 2's 320×256 pixel for pixel.
- **Music: the Tandy 1000 driver, not the AdLib one.** The two drivers hold the same 21 tunes and 18 effects, by Sound Images, but:
  - The AdLib tunes are written for an FM chip (OPL2). Their sound is the FM instruments, and a square-wave AY can't make that. Converting them would mean making up new envelopes and timbres: a new arrangement, not the original's.
  - The Tandy driver is Sound Images' own arrangement of the same tunes for the SN76496: three square-wave tones and a noise voice, with the envelopes, arpeggios, vibrato and drums all done in software. That is the same kind of chip as the AY, so it carries over almost one for one. The Next plays the driver's own code (ported to the Z80) and only the last step changes: the SN's registers are written to the AY's.
  - What doesn't carry over exactly:
    - The SN's noise is reset every tick, which gives its drums a slightly pitched buzz that the AY's noise can't copy.
    - The SN has 15 volume steps of 2 dB each. Each is played at the AY level nearest in loudness, so a few of the quiet ones come out the same.
    - The Tandy arrangement of 13 of the 21 tunes sits about 3 semitones higher than the AdLib one (in the original as well: see `../../Original_IBM/docs/music_format.md`).

## The screens and the keys
Keys **1** to **6** choose the screen (listed at the bottom of each). The cursor keys are Caps Shift + 5 to 8, or a joystick in either port, whose fire button is Enter.

1. **Levels:** the 120 levels in the game's order (Fun 1-30, Tricky, Taxing, Mayhem, from the level order table in `vgalemmi.exe`), each built as the game builds it (below), with its title, its numbers (lemmings, to save, release rate, time, the eight skills) and its style. **Up/Down** goes to the previous or next level, **Left/Right** scrolls as far as the game lets you (its view runs from x 16 to 1599 of its 1664-pixel level), and **Enter** goes back to the level's own start.
2. **Lemmings:** each of the 30 animations, four times as big, with all its frames beside it and the one shown outlined. Then the skill panel. **Up/Down** chooses, **Space** pauses, **O/P** make it slower or faster.
3. **Terrain:** a style's pieces, as big as fits (up to four times). **Left/Right** changes the style, and **Up/Down** the piece.
4. **Objects:** a style's objects, moving, each with its trigger area outlined, and its numbers (frames, start frame, size, animation flags, the sound of a trap). **Left/Right** changes the style, **Up/Down** the object, and **O/P** the speed.
5. **Special:** the four special levels' pictures (960×160), each with its own colours. **Up/Down** chooses one, and **Left/Right** scrolls.
6. **Music:** the 21 tunes (named from the developers' jukebox menu left in `adlib.dat`) and the 18 effects, with a bar for each of the AY's voices. **Up/Down** chooses, **Left/Right** goes between the tunes and the effects, **Enter** plays, **Space** stops, and **T** switches the driver's ticks between 70.086 a second (the game with VGA graphics) and 59.923 (on a Tandy 1000's own display).

The animations start at the game's own speed: a frame every 5 VGA frames, 14 a second, the game's tick (`../../Original_IBM/docs/gameplay_mechanics.md`, section 1).

## How it works
- **`tools/convert.py`** reads your copy of the game and writes everything the viewer needs. It decodes the files with the tools in `../../Original_IBM/tools` (`lemdat.py`, `pklite.py` and `extract_graphics.py`, whose formats are written up in `../../Original_IBM/docs/graphics_formats.md`), so the formats live in one place.
  - **`build/sd/LEMVIEW/LEM_GFX/LEMMINGS.BIN`** (from `main.dat`): the lemmings' 30 animations and the skill panel, and colours 0-6 (from `vgalemmi.exe`).
  - **`STYLE0.BIN`-`STYLE4.BIN`** (from `groundNo.dat` and `vgagrN.dat`): a style's terrain pieces and its objects' frames, its 8 colours, and its 16 object records as they are in `groundNo.dat`.
    - Each of these files is a bank of items: a header, a table of the items (width, height and where they are), then each item's pixels a column at a time (Layer 2's own order), a byte a pixel, FFh where it's see-through.
    - Terrain pixels are 8 + their colour, as the game keeps them.
  - **`SPEC0.BIN`-`SPEC3.BIN`** (from `vgaspecN.dat`): each special picture already in the level buffer's shape, at x 304, then its 8 colours.
  - **`L000.LVL`-`L119.LVL`**: the 120 level records in the game's order. Each is the layout from `levelNNN.dat` with, where the level order table says so, its header and title from `oddtable.dat`, as `vgalemmi.exe`'s routine at 197Dh puts them together.
  - **`DRIVER.BIN`**: `tandysnd.dat` decompressed: the Tandy driver's code, its tables and the tunes. The viewer reads it into pages 16-18 when it starts, so `LEMVIEW.NEX` itself holds none of the game. Without it the viewer still runs, with no music.
  - **`build/tables.asm`**: tables worked out for each of the Next's video timings (whose clock runs from 27 to 33 MHz). They hold the timer's steps for 70.086 and 59.923 ticks a second, the scale from SN tone periods to AY periods, and the AY noise period. There's also the AY volume for each SN volume, and VGA's 6-bit levels to the Next's 3 bits.
  - **`build/preview/`**: a PNG of every style's terrain pieces and objects as the Next will show them.
- **`src/tandy.asm`** is the Tandy driver ported to the Z80, routine by routine from its 8086 code (each routine gives its address in `../../Original_IBM/docs/disasm/tandy_driver.lst`).
  - The driver's own memory is kept exactly as the original keeps it, so the port can be checked against it byte for byte. Its pointers are stored as 8086 offsets, as in the original, and turned into Z80 addresses where they're used.
  - Each tick it writes the SN's registers in the original's order. The AY then gets them:
    - the three tones on the first AY's channels A-C, each period scaled for the AY's clock;
    - the noise on the second AY's channel A, at the AY's noise period nearest the SN's (its clock / 1024, the only rate the driver uses);
    - both AYs in mono, as the Tandy's one speaker.
- **`src/sys.asm`** is the timer, after the Defender of the Crown ports'. CTC channel 0 interrupts about 1,700 times a second. Each interrupt adds its length to two counts: one for the VGA's frames (70.086 a second, which pace the screens), and one for the driver's ticks (70.086 or 59.923 a second). Files are read 1K at a time, and between reads the driver's pages go back and a waiting interrupt is taken, so the music goes on while a style or a special picture loads (esxDOS needs interrupts off and its own memory in place during each read). The interrupts that wait meanwhile are counted by CTC channel 1 and made up.
- **`src/gfx.asm`** builds a level into a 1600×160 buffer (pages 61-92: the game's x 16-1615, which holds its whole view) by `vgalemmi.exe`'s own rules, read from its code (`../../Original_IBM/docs/disasm/vgalemmi_game.lst`) and checked against the game running (check 3, below). Its order:
  1. the special picture, if any;
  2. the terrain pieces in the level's order (374Fh, 7C67h), up to the first whose first word is FFFFh (the game stops there, so Taxing 27's list is shorter than the file's). Each goes over what's there; or, flagged "under", only where there's no terrain; or, flagged "rub out", rubs out to nothing. A piece flagged both is drawn under, not rubbed out. It's upside down if so flagged. Its x is 13 bits.
  3. the objects in the level's order (7BB8h), each in its start frame, skipping any whose x is 0:
     - an ordinary one over what's there;
     - one flagged "only on terrain" (which wins if it's also flagged "behind") only where there's terrain, and only in colour 4, or 5 where the object's own colour is odd. The game's drawing routine (8822h) fixes the other three bit planes, so the PC's one-way arrows are yellow or red whatever their style's colours.
     - one flagged "behind" fills its whole rectangle where there's no terrain, its see-through pixels with 0.

  "Terrain" means a colour of 8-15, whatever put it there, so an earlier object's colours 8-15 count as terrain to a later one. The game draws its objects on the screen each frame, over the level, and they're never in its level. The viewer shows them still, so it draws them into its copy.

  The colours are the game's 16: 0-6 fixed, 8-15 the style's 8, and 7 a copy of 8. On a special level, 8-15 are the special picture's 8, with the first (colours 7 and 8, for the bricks) set to dark yellow (31, 31, 0 in VGA's 6 bits), as the game does at 1A7Bh.

- **`src/screens.asm`** has the six screens, and `src/main.asm` the start (Layer 2 at 320×256, the AYs, the timer, the files) and the main loop.
- The letters are the 48K ROM's, 6 pixels wide.

Memory (8K pages):

| Pages | What's there |
| --- | --- |
| 0, 5 | the program (A000h-DFFFh) |
| 16-18 | the Tandy driver's block (`DRIVER.BIN`, read at the start), at 4000h |
| 20-29 | Layer 2 |
| 30-39 | `LEMMINGS.BIN` |
| 40-60 | one `STYLEn.BIN` at a time |
| 61-92 | the level buffer (51 columns of 160 bytes a page) |

It runs on an unexpanded Next: core 3.1.5 or later.

## Building
Needs Python 3, Pillow (for `extract_graphics.py`) and Boriel's zxbasm assembler:

```
pip3 install pillow zxbasic
./build.sh                       # reads ../../Original_IBM/Game_Files
./build.sh /path/to/Game_Files   # or your copy elsewhere
```

## Checks
`test/run_nex.py` runs `LEMVIEW.NEX` without a Next. It loads the NEX as NextZXOS does and runs it on a Z80 emulator with a model of the Next around it (from the Defender of the Crown ports): the MMU, NEXTREG and MUL, Layer 2 and its palette, the AYs, the keyboard, the CTC with its interrupts, and esxDOS's file calls on `build/sd/LEMVIEW`.

```
pip3 install z80 unicorn pillow
python3 test/run_nex.py                    # all four checks, about 2-3 minutes
python3 test/run_nex.py build ../../Original_IBM/Game_Files driver,levels   # just some
```

1. **The music driver:** the 21 tunes (2,600 ticks, 37 seconds, each) and the 18 effects, one after the other, each started as the game starts one. The Z80 port runs side by side with the original 8086 driver (on Unicorn, through `../../Original_IBM/tools/extract_music.py`). After every one of the 61,800 ticks:
   - the driver's whole memory (5960h bytes) is the same, byte for byte;
   - the SN's registers, as the original's port writes leave them, are the same;
   - the AYs hold them.
2. **The timer:** over 20 seconds, the driver ticks 70.086 times a second (59.923 after T), and the VGA frames count 70.086.
3. **The levels:** all 120 are built by the program. Each level buffer must be byte for byte what the test's own Python version of the game's rules builds, and the program's colours must be that version's. Then the original game runs each level, on Unicorn through `../../Original_IBM/tools/lemsim.py`, 30 ticks in (faded in, the trapdoors still shut). It's viewed at five scroll positions that cover its whole range, each redrawn by the game's own routine and its game loop run until it has drawn the objects. Its screen must be, pixel for pixel, the Python version's level with the objects in the game's frames of the moment, and its colours must be the same. All 120 pass. This step runs the levels side by side, one per processor core, and adds a minute or two.

   This check is what found where `extract_graphics.py`'s `render_level` used to differ from the game: under against rub-out, the end of the piece list, "only on terrain" against "behind", the arrows' colours, and the special levels' colours. `render_level` now follows the game's rules too.
4. **The screens:** each screen, driven by its keys, saved as a PNG in `build/shots`.

## Not checked yet
- For play, the level will need the game's full 1664 columns: 13 levels have terrain outside x 16-1615, which the view never shows.
- The sound needs listening to on a real Next, especially the drums (the noise) and the quietest notes.
