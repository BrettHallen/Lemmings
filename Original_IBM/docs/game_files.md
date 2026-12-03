# PC Lemmings: what every file is for

This page explains every file in `Original_IBM/Game_Files/`: what each one does, which program uses
it, and how they fit together. The graphics formats themselves are in
[graphics_formats.md](graphics_formats.md); this page covers the files around them.

How it was worked out:

* `tools/dos_trace.py` runs a DOS program in a tiny emulated DOS and logs every file it opens,
  every program it starts, its exit code and the interrupts it hooks. It also saves the program's
  memory once it has unpacked itself, so its strings and code can be read.
* The file-loading code in the unpacked `vgalemmi.exe` was disassembled to see which file is
  loaded when. Offsets like `0x1990` below are in the unpacked load image (the same offsets
  `tools/pklite.py` and `--dump` give, minus the 0x100 PSP).
* Text files were simply read.

Where something is a guess rather than something checked, it says so.

## 1. What this copy is

It is the 1991 Psygnosis / DMA Design release (in-game credits: "Programming By Russell Kay",
"PC Music By Tony Williams", music driver by Sound Images): the three game programs, the
display-mode detector, the installer, the help pages and all the data files. A copy that has been
passed around may hold other files as well; they are not covered here, and the game doesn't use
them.

## 2. How the game starts

```
lemmings.bat ──► vgalemmi.exe -v   VGA
                 vgalemmi.exe -e   EGA
                 tgalemmi.exe      Tandy 16-colour
                 cgalemmi.exe      CGA

autodet.exe   (asks which display; exit code = choice)
```

* `autodet.exe` detects the graphics card, shows it in a menu, and lets the player press 1-4 to
  change it. Its **exit code** tells `lemmings.bat` what was chosen. Traced: 1 CGA → 2,
  2 Tandy → 0, 3 EGA → 3, 4 VGA → 5, Esc → 255. The batch file tests `errorlevel 6` first, so
  Esc (255) ends it.
* There is one game program per display family. EGA and VGA share `vgalemmi.exe`; the `/e` or
  `/v` switch picks the mode. If neither is given, the game asks ("1 - For VGA game,
  2 - For EGA game").
* Every game program then asks for the **machine type** (PC compatible, high-performance PC,
  IBM PS/2, Amstrad PC1640/PC1512). This is probably for timing.
* Switches the game accepts (from `lem4.doc`): `-a` no AdLib detection, `-m` mono monitor,
  `-n` no mouse detection.

The installer (`install.exe`, section 6) writes `LEMMINGS.BAT`, which runs the right game
program directly (`VGALEMMI -v`, `VGALEMMI -e`, `CGALEMMI`, `TGALEMMI`).

## 3. Every file

### Programs

| File | Size | Packed with | What it is |
|---|---|---|---|
| `vgalemmi.exe` | 32,749 | PKLITE | The game for **VGA and EGA** (`/v`, `/e`) |
| `tgalemmi.exe` | 30,872 | PKLITE | The game for **Tandy 16-colour** |
| `cgalemmi.exe` | 29,971 | PKLITE | The game for **CGA** |
| `autodet.exe` | 2,188 | none | Graphics adapter detection and selection menu. Returns the choice as its exit code |
| `install.exe` | 9,145 | PKLITE (Turbo C 1988) | Original hard-disk installer (section 6) |

### Batch files and text

| File | What it is |
|---|---|
| `lemmings.bat` | Starts the right game program for the chosen display (section 2) |
| `help.bat` | Shows `lem1.doc` to `lem4.doc` one page at a time |
| `lem1.doc`-`lem4.doc` | Short key and switch reference: front-end keys, keyboard/mouse/joystick controls, F1-F12 in-game keys, command-line switches, memory needs. `lem4.doc` says "Lemmings Demo", so these pages were probably written for the demo |
| `lemming.doc` | Longer manual text: the skills, the four ratings, passwords, the two-player game, and notes on metal, builders and so on |

### Data files

All `.dat` files except `groundNo.dat`, `oddtable.dat` and `russell.*` use the DAT compression
described in [graphics_formats.md](graphics_formats.md) section 1. The section counts below are
from `tools/lemdat.py`.

| File(s) | Used by | Sections | What's inside |
|---|---|---|---|
| `main.dat` | VGA/EGA | 7 | Lemming animations, masks, skill panel, fonts, title screen ([graphics_formats.md](graphics_formats.md) section 4) |
| `cgamain.dat` | CGA | 4 | The CGA counterpart of `main.dat`. Its section 3 is byte-for-byte the same as `main.dat` section 5 (758 bytes, still unidentified) |
| `tgamain.dat` | Tandy | 2 | The Tandy counterpart of `main.dat` (6,016 + 28,064 bytes) |
| `vgagr0.dat`-`vgagr4.dat` | VGA/EGA **and Tandy** | 2 each | Terrain pieces and objects for the 5 level styles |
| `cgagr0.dat`-`cgagr4.dat` | CGA | 2 each | The same for CGA |
| `ground0o.dat`-`ground4o.dat` | all modes | not compressed | Directory for the matching style file: piece sizes and offsets, object behaviour, palettes. One set is shared by all modes |
| `vgaspec0.dat`-`vgaspec3.dat` | VGA/EGA **and Tandy** | 1 each (+ RLE) | Pre-drawn pictures for the 4 special levels |
| `cgaspec0.dat`-`cgaspec3.dat` | CGA | 1 each | The same for CGA |
| `level000.dat`-`level009.dat` | all modes | 8 each | 80 level layouts, 2,048 bytes each (section 4) |
| `oddtable.dat` | all modes | not compressed | 80 replacement level headers and titles (section 4) |
| `adlib.dat` | all modes | 1 | AdLib music and sound-effects driver with its music (section 7) |
| `tandysnd.dat` | all modes | 1 | Tandy 3-voice sound driver with its music (section 7) |
| `russell.dat` | all modes | not compressed | 256-byte run counter for the disk check (section 5) |

The Tandy version has no graphics files of its own apart from `tgamain.dat`: its file table
names `vgagr0.dat` and `vgaspec0.dat` (section 4), so it reads the VGA style and special-level
graphics.

## 4. Which file is loaded when

Each game program has a table of nine file names in its data segment. They are the same in all
three, apart from the display prefix:

| # | VGA/EGA | Tandy | CGA |
|---|---|---|---|
| 1 | `main.dat` | `tgamain.dat` | `cgamain.dat` |
| 2 | `vgagr0.dat` | `vgagr0.dat` | `cgagr0.dat` |
| 3 | `ground0o.dat` | `ground0o.dat` | `ground0o.dat` |
| 4 | `level000.dat` | `level000.dat` | `level000.dat` |
| 5 | `vgaspec0.dat` | `vgaspec0.dat` | `cgaspec0.dat` |
| 6 | `oddtable.dat` | `oddtable.dat` | `oddtable.dat` |
| 7 | `adlib.dat` | `adlib.dat` | `adlib.dat` |
| 8 | `tandysnd.dat` | `tandysnd.dat` | `tandysnd.dat` |
| 9 | `russell.dat` | `russell.dat` | `russell.dat` |

The `0`s are placeholders. Before opening a file, the game writes the right digits into the name
in place. This was checked in `vgalemmi.exe`:

* **At start-up** (`0x58D2`) it loads `main.dat`.
* **For each level** (`0x197D`):
  1. It looks the level (0-119: Fun 1-30, Tricky 1-30, Taxing 1-30, Mayhem 1-30) up in a
     120-byte **level order table** at DS:`0x54EE` (unpacked image offset `0xEF7E`). From the
     byte *v* it works out *layout* = (*v* − 1) ÷ 2 (rounded down) and *odd* = (*v* − 1) and 1.
  2. It writes *layout* ÷ 8 as three digits into `levelNNN.dat` and reads section
     *layout* mod 8. So each file holds 8 consecutive layouts, and the 10 files hold 80.
  3. If *odd* is 1, it reads all of `oddtable.dat` (4,480 bytes = 80 × 56). It copies entry
     *layout*'s first 24 bytes over the level header (release rate, lemmings, to rescue, minutes,
     8 skill counts) and its 32-byte title over the level title.
  4. It writes the style number (0-4) into `ground0o.dat` and `vgagr0.dat` and loads both.
  5. If the level has a special picture, it writes (value − 1) into `vgaspec0.dat` and loads it.

This is how the game gets **120 levels out of 80 layouts**. Every layout is used once with its
own header and title. 40 of them are used a second time with the header and title from their
`oddtable.dat` entry. Those are exactly the 40 entries that are filled in; the other 40 hold 99s
and the title "This is a non-used duplicate".

Here is the decoded table (layout number; `*` means it uses the oddtable entry):

| Rating | Levels 1-30 |
|---|---|
| Fun | 73 77 78 74 75 76 79 6\* 10\* 26\* 34\* 7\* 14 15\* 18\* 20\* 23\* 35\* 41\* 51\* 68\* 11 33\* 47\* 48\* 57\* 38\* 49\* 53\* 66\* |
| Tricky | 0 14\* 17\* 24\* 25\* 27\* 28\* 39\* 50\* 59\* 63\* 64\* 67\* 2 73\* 75\* 76\* 77\* 79\* 3 5 6 7 8 9 10 12 13 16 15 |
| Taxing | 18 19 20 21 22 23 24 25 26 27 28 29 30 31 1 32 33 34 35 36 37 38 39 40 41 42 43 44 17 55 |
| Mayhem | 45 46 47 48 49 50 51 52 53 54 55\* 56 57 58 59 60 61 62 63 74\* 64 4 65 66 67 68 69 70 71 72 |

As a check, it gives the right titles: Fun 1 is layout 73 (`level009.dat` section 1, "Just
dig!"), Tricky 1 is layout 0 ("This should be a doddle!"), and Mayhem 30 is layout 72 ("Rendezvous
at the Mountain"). Fun 8 is layout 6, renamed by the oddtable to "Not as complicated as it looks".

## 5. `russell.dat`: the disk-check counter

`russell.dat` is named after the programmer, Russell Kay (the exe also contains "WRITTEN BY
RUSSELL KAY"). It is a copy of a 256-byte block of the game's data segment (DS:`0x252A`). That
block starts with one counter byte, followed by the file-name table above, and then other
variables: the start-up BIOS clock (offsets 0x72-0x75), the detected sound device (0x7D) and the
in-game palette (0x8E, the palette [graphics_formats.md](graphics_formats.md) says is at
`0xC048`).

What the game does with it (routines `0x062B` and `0x0E66`):

* If the game is **running from a hard disk**, it opens `russell.dat`, reads **only the first byte**, adds 1 (wrapping 9 → 0),
  and rewrites the whole 256-byte block as a **hidden** file. Only when the counter wraps to 0
  (or the file is missing) does it run the floppy **key-disk check**. So a hard-disk install asks
  for the original disk once every 10 runs.
* Running **from floppy**, it does the key-disk check every time.
* If the check fails, the counter is set to 9 (so the next run checks again) and the game exits.

"Running from a hard disk" means a flag byte (DS:`0x1FDE`) equals `0xF8`. That is the DOS media
byte for a fixed disk, but where the flag gets set hasn't been traced.

The key-disk check itself is not documented here.

## 6. `install.exe`: the original installer

Unpacked strings show what it does. It asks for the display type ("Vga, Ega, Tandy 16 Colour,
Cga, All"), the floppy drive and the destination folder. It uses `A:\VGAGR0.DAT` and
`A:\CGAGR0.DAT` to know which disk is in the drive ("Insert Disk 2 and press any key"), then
copies files by pattern. The grouping below comes from the order of the strings in the
installer, not from tracing it:

| Choice | Copies |
|---|---|
| VGA / EGA | `VGA*.*`, `MAIN.DAT`, `LE*.DAT`, `GR*.DAT`, `OD*.DAT`, `ADLIB.DAT`, `TAN*.DAT` |
| CGA | `CGA*.*`, `LE*.DAT`, `GR*.DAT`, `OD*.DAT`, `ADLIB.DAT`, `TAN*.DAT` |
| Tandy | `TGA*.*`, `VGA*.DAT`, `MAIN.DAT`, `LE*.DAT`, `GR*.DAT`, `OD*.DAT`, `ADLIB.DAT`, `TAN*.DAT` |

Then it writes `\LEMMINGS.BAT` with one of `VGALEMMI -v`, `VGALEMMI -e`, `CGALEMMI` or `TGALEMMI`.
A few points:

* The Tandy install copies `VGA*.DAT`, which agrees with section 4.
* The Tandy install also copies `MAIN.DAT`, which the Tandy program does not seem to open.
* The installer never copies `russell.dat`; the game creates it.
* Since `VGAGR0.DAT` and `CGAGR0.DAT` are used to identify the disks, the original release was
  on two disks, roughly one for VGA files and one for CGA. Which file was on which disk isn't
  recorded here.

## 7. Sound

There are three sound options. PC-speaker sound is built into the game programs. AdLib and Tandy
sound are **loadable drivers**:

* `adlib.dat` and `tandysnd.dat` each decompress to one block of 8086 code plus music data
  (22,125 and 21,702 bytes). Both say "Music by Sound Images (c) 1991".
* At start-up (`0x0570`) the game:
  1. allocates memory and points **INT 61h** at its start;
  2. loads `adlib.dat` there and calls INT 61h with AH=1 to detect the card;
  3. if there is no AdLib, checks for a Tandy (`0x060C`, using a Tandy-only video BIOS call) and
     loads `tandysnd.dat` into the same place;
  4. if neither is found, frees the memory and uses the PC speaker.

  Block offset 0x7D (section 5) is then 1 for the PC speaker or 3 when a driver was loaded.
* The driver is then always called through INT 61h with a function number in AH, starting
  at offset 0. Each driver begins with a jump table on AH that ends in `iret`.
* `adlib.dat` still contains a developer jukebox menu that the game never shows ("Press - A -
  Awesome … Escape - Quit"). It names the tunes: Awesome, BeastI, BeastII, CanCan, Doggie,
  Lemming1-3, Menace, Mountain, Ten Lemmings, and Tim1-Tim10. "Shifted A-Q" are the sound effects.

The INT 61h functions, the timing, which tune plays when and the music format are in
[music_format.md](music_format.md), and `tools/extract_music.py` exports all 21 tunes and 18
effects from both drivers.

## 8. Open questions

* `main.dat` sections 5 and 6, and the identical `cgamain.dat` section 3.
* What the machine-type choice changes.
* The CGA and Tandy graphics formats (`cga*`, `tgamain.dat`) are being decoded separately.

## 9. Other work this builds on

* [digger-decoder](https://github.com/chrishulbert/digger-decoder) by Chris Hulbert: a Rust tool
  that decodes the images, animations and level maps from DOS Lemmings (`main.dat`,
  `vgagrN.dat`/`groundNo.dat`, `vgaspecN.dat`, `levelNNN.dat`). It also handles Oh No! More
  Lemmings and the Christmas/Holiday Lemmings editions, which use the same formats. It doesn't
  cover the programs, the loaders, `oddtable.dat`, the level order or the sound files, so this
  page doesn't overlap with it.
* The community file-format notes (`lemmings_*_file_format.txt`, by ccexplore, rt, Mindless and
  others) at [camanis.net](https://www.camanis.net/lemmings/files/docs/). digger-decoder credits
  the same notes.

## 10. Tool: `tools/dos_trace.py`

Needs `pip install unicorn`. Run it from `Original_IBM/tools`; by default it reads programs from
`../Game_Files`.

```
python3 dos_trace.py autodet.exe --keys 4          # pick VGA: prints "EXIT 5"
python3 dos_trace.py vgalemmi.exe --dump vga.mem   # unpacked game image for disassembly
```

It emulates only the parts of DOS and the BIOS these programs need: files, memory, EXEC, text
output, keys and the video-retrace port. It doesn't emulate graphics or sound, so the game
programs stop at their start-up screens. Files a program tries to create or write are only
logged, never saved.
