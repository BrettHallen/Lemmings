# Lemmings for the Spectrum Next: the file converter

`lemconv` turns your own copy of PC Lemmings (1991, VGA) into the files the Spectrum Next's Lemmings programs read, the way ScummVM plays a game from your own files. It runs on Windows, macOS and Linux, and it only ever reads your game files.

None of the game comes with the converter or with the Next's programs. Each player converts their own copy.

## TL;DR Summary
Run `lemconv`, choose your PC Lemmings folder and where to write, press **Convert**, then copy the `LEMMINGS` folder it makes to the top of your SD card and put `LEMMINGS.NEX` in it.

## Getting it
Any one of these:
- **The program for your computer** (needs nothing else): `lemconv-windows.exe`, `lemconv-macos` or `lemconv-linux` from the [latest release](https://github.com/BrettHallen/Lemmings/releases/latest), with `lemconv.pyz` and `LEMMINGS.NEX`. GitHub builds them all when a version is tagged (`.github/workflows/release.yml`), or `python3 make_dist.py --exe` makes one for the computer it runs on.
- **Windows 7:** `lemconv-windows.exe` needs Windows 8.1 or later (on Windows 7 it stops with an error about a missing `api-ms-win-core-path` DLL, because the Python it's built with no longer supports Windows 7). Use `lemconv-windows7.exe` instead, or `lemconv-windows7-32bit.exe` on 32-bit Windows 7. They're the same converter, built with Python 3.8, the last Python for Windows 7, and need Windows 7 SP1 with its updates. Or use `lemconv.pyz` with Python 3.8 installed (below), or build it yourself (*Building the Windows 7 version yourself*, below).
- **`lemconv.pyz`**, one file for every computer with Python 3.8 or later (on Windows 7, Python 3.8.10, the last installer for it): `python3 make_dist.py` makes it in `dist/`. Run it with `py lemconv.pyz` on Windows or `python3 lemconv.pyz` on macOS and Linux.
- **From this folder** with Python 3.8 or later: `python3 -m lemconv`. It needs nothing but Python itself.

## Building the Windows 7 version yourself
Use this if you'd rather not wait for a release, or want to check the build. It makes `lemconv.exe`, a program that runs on Windows 7 SP1 and every later Windows, with nothing else installed. You can build it on Windows 7 itself or on Windows 10 or 11: the result is the same.

1. **Install Python 3.8.10**, the last Python that runs on Windows 7. Get it from [python.org/downloads/release/python-3810](https://www.python.org/downloads/release/python-3810/):
   - *Windows installer (64-bit)* for 64-bit Windows, or *Windows installer (32-bit)* for 32-bit Windows 7 (or to make an exe that runs on both).
   - In the installer, tick **Add Python 3.8 to PATH** and keep **py launcher** ticked.
   - On Windows 7 it needs Service Pack 1 and Windows Update up to date. If the installer stops with an error about `api-ms-win-crt` or a missing update, install Windows 7 SP1 and update KB2999226 (the Universal C Runtime) from Microsoft, then run it again.
2. **Get the converter's source:** download this repository (on GitHub, *Code* > *Download ZIP*) and unzip it, or `git clone` it. The build needs `Remake_Spectrum_Next/Converter` and `Original_IBM/tools` (for `lemdat.py` and `pklite.py`), in the same places as in the repository.
3. **Open a Command Prompt** in `Remake_Spectrum_Next\Converter` (in Explorer, Shift + right-click the folder > *Open command window here*).
4. **Install PyInstaller 5.13.2**, the last version made for Python 3.8 and Windows 7 (later ones may not run there):
   ```
   py -3.8 -m pip install pyinstaller==5.13.2
   ```
   For the 32-bit Python, use `py -3.8-32` here and in the next steps.
5. **Build it:**
   ```
   py -3.8 make_dist.py --exe
   ```
   This makes `dist\lemconv.exe` (and `dist\lemconv.pyz`). It takes a minute or so.
6. **Check it:**
   ```
   dist\lemconv.exe --version
   ```
   It should print `lemconv` and its version. Then run `dist\lemconv.exe` with nothing after it for the window, or as in *Using it* below.

If `py -3.8` isn't found, the py launcher wasn't installed: use the full path to Python instead, such as `C:\Users\you\AppData\Local\Programs\Python\Python38\python.exe`, in place of `py -3.8`.

To run the converter without building anything, steps 1 and 2 are enough: `py -3.8 -m lemconv` in the same folder, or `py -3.8 lemconv.pyz` with a `lemconv.pyz` from a release.

## Using it
**The window:** run it with nothing after it (or double-click the program). Choose your PC Lemmings (its folder, or a .zip of it) and where to write the files, and press **Convert**. It takes about 10 seconds.

**The command line:**
```
lemconv GAME [OUT] [--preview DIR]
```
- `GAME` is your PC Lemmings: the folder with `VGALEMMI.EXE` in it, a folder above that, or a .zip of it. File names can be upper or lower case.
- `OUT` is the folder to write to (default `LEMMINGS`). Copy it to the top of the SD card as it is, and put `LEMMINGS.NEX` in it.
- `--preview DIR` also writes a PNG of every level at its full width, with its objects, and `_ALL_LEVELS.png` with all 120 at a quarter size. It's a quick way to see that the conversion worked.

For example:
```
python3 -m lemconv ~/Games/Lemmings /Volumes/NEXT/LEMMINGS --preview ~/Desktop/lemmings_preview
```

It needs these files from the game: `VGALEMMI.EXE`, `MAIN.DAT`, `ODDTABLE.DAT`, `GROUND0O.DAT`-`GROUND4O.DAT`, `VGAGR0.DAT`-`VGAGR4.DAT`, `VGASPEC0.DAT`-`VGASPEC3.DAT` and `LEVEL000.DAT`-`LEVEL009.DAT`. It also uses `TANDYSND.DAT` (the music) if it's there. If a file is missing it says which.

## What it writes
It writes this, ready to go on the SD card as `/LEMMINGS` with `LEMMINGS.NEX` added:
```
LEMMINGS/
    LEMCONV.TXT
    GFX/          LEMMINGS.BIN, EXTRA.BIN, MENU.BIN, MENUBG.BIN, PREVBG.BIN, TITLE.BIN, TITLEX.BIN,
                  STYLE0-4.BIN, SPEC0-3.BIN
    LEVELS/       L000-L119.MAP, L000-L119.LVL, INDEX.BIN
    MUSIC/        DRIVER.BIN
```
`FORMAT.md` describes every file in full, for whoever writes the Next's side. In short:
- **The graphics:** `LEMMINGS.BIN` (the lemmings and the panel), `EXTRA.BIN` (the masks the skills cut terrain with, the panel's digits and font, and the explosion's particles), `STYLE0.BIN`-`STYLE4.BIN` (each style's terrain and objects), `MENU.BIN`, `MENUBG.BIN`, `PREVBG.BIN`, `TITLE.BIN` and `TITLEX.BIN` (the menu, the level preview, the results and the access code's screens: their colours, letters, text, backgrounds and what moves on the menu).
- **The levels, ready to play:** `L000.MAP`-`L119.MAP`, in the game's order (FUN 1 to MAYHEM 30). Each holds the level's numbers, its objects, steel and colours (already in the Next's 9-bit form), the game's trigger map, and the terrain already built at its **full 1664 × 160 pixels**, laid out in 8K pages for the Next's MMU. `INDEX.BIN` lists the 120 titles for a level menu.
- **The music:** `DRIVER.BIN`, the Tandy driver with its 21 tunes and 18 effects.
- **What the viewer reads:** `SPEC0.BIN`-`SPEC3.BIN` and `L000.LVL`-`L119.LVL`, with `LEMMINGS.BIN` and `STYLEn.BIN`. These are byte for byte what the viewer's own `tools/convert.py` writes. The viewer reads them from one `LEM_GFX` folder beside `LEMVIEW.NEX`, which its own `build.sh` makes.
- `LEMCONV.TXT`: which version made the files, and the size and CRC-32 of each game file it read.

The whole folder is about 37MB, most of it the 120 levels at 296K each.

### Why the levels are built here
The game builds each level when it starts it, from up to 400 terrain pieces, and plays it at 1664 pixels wide. The viewer builds levels on the Next itself, 1600 wide (the part the game's view can reach), and 13 levels have terrain outside that. Building them here at full width means:
- the engine gets every level exactly as the game has it, edges included;
- it doesn't need the styles' terrain pieces in memory during play, only the objects;
- loading a level is just reading 37 pages.

## How it works
The decoding is the same as the viewer's `tools/convert.py`, which builds on the tools in `../../Original_IBM/tools` (their formats are written up in `../../Original_IBM/docs`):
- `lemconv/source.py` finds the game in a folder or a .zip, in any case of file names.
- `lemconv/pcformats.py` reads the game's formats. It uses `lemdat.py` (the .DAT decompressor) and `pklite.py` (it unpacks `VGALEMMI.EXE`) from `Original_IBM/tools`, so those live in one place; `make_dist.py` puts copies of them in what it builds.
- From the unpacked `VGALEMMI.EXE` it takes the level order table (how 120 levels are made from 80 layouts and `ODDTABLE.DAT`), the fixed colours, the explosion's particles, and the results screen's colours, text and access-code letters. If they aren't where they are in the copy this was made from, it looks for the table by its shape: every one of the 80 layouts once, and 40 of them a second time. So another release of the game should still convert, and it says so if it does.
- `lemconv/render.py` builds a level as `VGALEMMI.EXE` does, at 1664 × 160, with its trigger map and its trapdoors' drop points.
- `lemconv/nextfiles.py` writes the Next's files, and `lemconv/convert.py` puts it all together.
- `lemconv/gui.py` is the window (Tk, which comes with Python).

## Checks
```
python3 test/check_converter.py                  # seconds
pip3 install unicorn
python3 test/check_converter.py --game           # and against the game itself: 2-3 minutes
```
1. The files the viewer reads, and `DRIVER.BIN`, are byte for byte what the viewer's `tools/convert.py` writes: all 131 are.
2. Every `.MAP` is put together as `FORMAT.md` says.
3. With `--game`, the original game runs each of the 120 levels on Unicorn (through `../../Original_IBM/tools/lemsim.py`), and what it builds is compared with the `.MAP`: all 1664 × 160 pixels of terrain, the whole trigger map, the four drop points and the number of lemmings. All 120 levels are the same, apart from 3 pixels left of the view in MAYHEM 29 (`FORMAT.md` has the details).

These checks found two of the game's rules that weren't written up before:
- A piece that would go past the right-hand edge is cut 8 pixels at a time until it doesn't (9967h), so it ends a few pixels short of x 1663.
- The trigger map gets the steel first, then the objects over it. An object with no effect (a trapdoor, for one) still writes its slot number, over steel too.

## Not done yet
- The Windows and macOS programs are built by the GitHub workflow but haven't been tried on those systems yet. `lemconv.pyz` and the Linux program have been.
- It reads the VGA game only. The EGA, Tandy and CGA graphics aren't converted (the Next shows VGA's colours best). *Oh No! More Lemmings* and the Christmas editions use the same formats, but they have their own programs and level orders, which this doesn't know yet.
