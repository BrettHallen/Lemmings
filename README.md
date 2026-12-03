# Lemmings
Analysis and remake of the IBM PC original game.

**This repository contains no part of the game.** No game files, graphics, levels, music or converted data are included. Everything here works from your own copy of PC Lemmings (1991, VGA): put its files in `Original_IBM/Game_Files/` (ignored by git), or point the tools at them. Lemmings is a trademark of its owners; this project is not affiliated with them.

## Play it on your Spectrum Next

You need your own copy of PC Lemmings (1991, VGA), on a computer, and an SD card for the Next.  These are easy to find on the Internet.

1. **Download** from the [latest release](https://github.com/BrettHallen/Lemmings/releases/latest):
   - `LEMMINGS.NEX`, the game for the Next;
   - the converter for your computer: `lemconv-windows.exe`, `lemconv-macos` (Apple silicon Macs) or `lemconv-linux`. If none of those suits, `lemconv.pyz` runs anywhere with Python 3.8 or later (`python3 lemconv.pyz`, or `py lemconv.pyz` on Windows).
2. **Convert your game.** Run the converter, choose your PC Lemmings folder (or a .zip of it) and where to write, and press **Convert**. It takes about 10 seconds and writes a folder called `LEMMINGS`.
   - macOS: the first time, right-click `lemconv-macos` and choose **Open** (it isn't signed). If it won't run, type `chmod +x lemconv-macos` in Terminal first.
   - Linux: `chmod +x lemconv-linux` first.
3. **Copy to the SD card.** Put the `LEMMINGS` folder at the top of the card and `LEMMINGS.NEX` inside it, so you have `/LEMMINGS/LEMMINGS.NEX` with `GFX/`, `LEVELS/` and `MUSIC/` beside it.
4. **Play.** On the Next, open `LEMMINGS` in the browser and run `LEMMINGS.NEX`.

The converted files hold the game's graphics, levels and music, so they're for your own use: please don't share them. The converter's [README](Remake_Spectrum_Next/Converter/README.md) has the details, and the engine's [README](Remake_Spectrum_Next/Engine/README.md) has the controls.

## Play it on your computer (macOS, Windows, Linux)

You need your own copy of PC Lemmings (1991, VGA): the folder with `VGALEMMI.EXE` and its `.DAT` files.

1. **Download** from the [latest release](https://github.com/BrettHallen/Lemmings/releases/latest): `lemmings-sdl3-macos.zip` (Apple silicon and Intel Macs, macOS 11 or later), `lemmings-sdl3-windows.zip` (64-bit Windows) or `lemmings-sdl3-linux.tar.gz` (64-bit x86 Linux).
2. **Unpack it and start Lemmings.** The first time, it asks for your game's folder and remembers it. Nothing is converted or copied: it reads your files as they are.
   - macOS: it isn't signed by Apple, so the first time macOS stops it. Open System Settings > Privacy & Security and choose **Open Anyway**.
   - Windows: if SmartScreen stops it, choose **More info**, then **Run anyway**.

The keys and everything else are in its [README](Remake_SDL3/README.md). Its AdLib music comes from Nuked OPL3 (LGPL 2.1), so each release also carries the game's source, `lemmings-sdl3-src.tar.gz`.

## Useful links
- [Mike Dailly's Spectrum Next version](https://github.com/wibblemonkey/Lemmings)
- [Chris's decoders](https://github.com/chrishulbert/digger-decoder)

## Original IBM PC version (MS-DOS, 1991)

Everything about the PC release lives in [`Original_IBM/`](Original_IBM/):

| Folder | What's in it |
| --- | --- |
| `Game_Files/` | Put your own copy of the game here (not in git). The tools only read it, never write. |
| `tools/` | Python tools that decode the files and run parts of the original code. |
| `docs/` | Write-ups of the file formats, drivers and programs, plus annotated disassembly in `docs/disasm/`. |
| `extracted/` | Output of the tools: graphics and music, made from `Game_Files/` on your machine (not in git). |

All tools are run from `Original_IBM/tools` and default to reading `../Game_Files` and writing under `../extracted`, so with a copy of the game in `Game_Files/` the commands below rebuild everything. They need Python 3.8 or newer. Two small helpers are shared by the others:

- `lemdat.py` decompresses the game's `.DAT` containers (`python3 lemdat.py ../Game_Files/main.dat` lists the section sizes).
- `pklite.py` unpacks the PKLITE-compressed game executables (`python3 pklite.py ../Game_Files/vgalemmi.exe vgalemmi.img` writes the unpacked load image).

### Graphics (VGA, EGA, Tandy and CGA)

Every graphic in the game, for all four display modes, as PNG files: the lemming animations, terrain and objects for each ground style, the special (VGASPEC) levels, the panel, menu, fonts, palettes and a full render of every level.

- Format write-up: [`docs/graphics_formats.md`](Original_IBM/docs/graphics_formats.md). It notes where it differs from the community format notes (`lemmings_*_file_format.txt` by ccexplore, rt, Mindless and others), which are not included here.
- Output: `extracted/graphics/<mode>/` with `vga`, `ega`, `tandy` and `cga`. Single images are indexed PNGs that keep the game's own colour numbers, and `*_sheet.png` files are enlarged previews. `levels/_overview_all_levels.png` shows every level at once.
- Re-run (needs Pillow):

  ```
  pip install pillow
  cd Original_IBM/tools
  python3 extract_graphics.py                    # all four modes
  python3 extract_graphics.py ../Game_Files ../extracted/graphics vga cga   # just some modes
  ```

### Game files and start-up programs

What every file in the game folder is for, how `autodet.exe` and the batch file pick a display mode, the level order table, `russell.dat`, and how the sound drivers are loaded.

- Write-up: [`docs/game_files.md`](Original_IBM/docs/game_files.md)
- Tool: `tools/dos_trace.py` runs a DOS program from the game folder in a tiny emulated DOS (Unicorn) and logs the files it opens, the programs it runs, what it prints, its exit code and the interrupts it hooks. It can also save the program's memory after it has unpacked itself. It is not a full PC emulator, so the games only get as far as their start-up screens.
- Re-run (needs [Unicorn](https://www.unicorn-engine.org/)):

  ```
  pip install unicorn
  cd Original_IBM/tools
  python3 dos_trace.py autodet.exe --keys 4          # pick "4. VGA", exits with code 5
  python3 dos_trace.py vgalemmi.exe --dump vga.mem   # memory image after unpacking
  ```

### Music and sound effects (AdLib and Tandy)

All 21 tunes and 18 sound effects from both sound drivers (`adlib.dat` and `tandysnd.dat`, by Sound Images). Instead of re-implementing the players, the tool runs the original driver code on an emulated 8086, captures every write to the sound chip, and builds all outputs from that log.

- Format write-up: [`docs/music_format.md`](Original_IBM/docs/music_format.md). `extract_music.py --dump` writes a listing of the AdLib song data (made from your copy, not in git).
- Output: `extracted/music/adlib/` and `extracted/music/tandy/`, one `NN_Name.vgm` (exact chip writes with loop point), `.wav` (rendered audio) and `.mid` (notes per voice) per tune, plus the sound effects in `sfx/`.
- Size: the whole music folder is about 340 MB, almost all of it the `.wav` files. `*.wav` is in `.gitignore`, so they stay local and can be rebuilt with the tool.
- Re-run (needs Unicorn and NumPy; PyOPL only for the AdLib `.wav` files):

  ```
  pip install unicorn numpy PyOPL
  cd Original_IBM/tools
  python3 extract_music.py                              # everything
  python3 extract_music.py --only adlib --tunes 6 7     # just some tunes
  python3 extract_music.py --no-wav                     # skip the large .wav files
  python3 extract_music.py --dump > ../docs/adlib_tune_data.txt   # song data listing
  ```

### Disassembly listings

Annotated listings of the sound drivers, the sound code in `vgalemmi.exe` and its gameplay code are in [`docs/disasm/`](Original_IBM/docs/disasm/). Only the hand-written `.notes` files (code/data ranges, labels and comments) are in git. The `.lst` listings are generated from them and your own copy of the game, so build them locally:

```
pip install capstone
cd Original_IBM/tools
python3 disasm.py ../docs/disasm/*.notes
```

### Gameplay mechanics

How the game plays, read from the code of `vgalemmi.exe`: the game loop and its timing, terrain collision (the level lives in VGA memory and the game tests pixels there), every lemming state and skill, the trigger map (exits, traps, water, fire, steel, one-way walls), release rate, the nuke, and the pass/fail rules. Each rule gives the code address it comes from.

- Write-up: [`docs/gameplay_mechanics.md`](Original_IBM/docs/gameplay_mechanics.md)
- Annotated listing: `docs/disasm/vgalemmi_game.lst`, built from [`vgalemmi_game.notes`](Original_IBM/docs/disasm/vgalemmi_game.notes) with `disasm.py` as above.
- Tools: `tools/lemsim.py` runs the original game code in an emulated PC (planar VGA, timer interrupt, a mouse a script can drive), and `tools/lemsim_experiments.py` uses it to measure things such as the splat height and how fast each skill works. Rules confirmed this way are marked **[emu]** in the write-up.
- Re-run (needs Unicorn; Pillow only for `--png`):

  ```
  pip install unicorn pillow
  cd Original_IBM/tools
  python3 lemsim_experiments.py all                # about 1.5 minutes
  python3 lemsim_experiments.py splat builder      # just some
  python3 lemsim_experiments.py --png out all      # also save a picture of the level after each
  ```

## ZX Spectrum Next remake

Started in [`Remake_Spectrum_Next/`](Remake_Spectrum_Next/), as with the Defender of the Crown ports. The first step is [`Remake_Spectrum_Next/Viewer/`](Remake_Spectrum_Next/Viewer/): a viewer for the VGA graphics (all 120 levels as the game builds them, the lemmings, terrain, objects and special pictures) and a player for the 21 tunes and 18 effects, using the Tandy 1000 driver ported to the Z80 and played on the Next's AY chips. Its README explains why the Tandy music suits the AY better than the AdLib music, how to build it from `Original_IBM/Game_Files`, and the checks against the original code.

The game itself is [`Remake_Spectrum_Next/Engine/`](Remake_Spectrum_Next/Engine/): `LEMMINGS.NEX`, a Z80 engine that plays the PC levels by the original's rules. It reads everything from files that [`Remake_Spectrum_Next/Converter/`](Remake_Spectrum_Next/Converter/) (`lemconv`) writes from your own copy of the game:

See [Play it on your Spectrum Next](#play-it-on-your-spectrum-next) above for the downloads. To build `LEMMINGS.NEX` yourself, run `Remake_Spectrum_Next/Engine/build.sh` (needs Python 3 and `pip3 install zxbasic`; no game files).

## Desktop remake (C and SDL3)

[`Remake_SDL3/`](Remake_SDL3/) is the PC game for macOS, Windows and Linux, in C with SDL3, playing your own copy of the game the way ScummVM does. Its rules come from the Next engine's, and a check runs the original (on Unicorn) beside it and compares every lemming after every tick, on all 120 levels. Its sound runs the game's own AdLib and Tandy drivers, ported from the 8086. See [Play it on your computer](#play-it-on-your-computer-macos-windows-linux) for the downloads, and its [README](Remake_SDL3/README.md) to build it.
