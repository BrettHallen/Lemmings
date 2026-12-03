# Lemmings - SDL3 desktop remake

PC Lemmings (1991, VGA) for macOS, Windows and Linux, in C with SDL3. It plays the player's own copy of the game, the way ScummVM does: nothing from the game is in this program or in this repository.

The game's rules are ported routine by routine from the original's code, by way of the Spectrum Next engine (`../Remake_Spectrum_Next/Engine/src`), which already matches the original tick for tick. A check runs the original beside this one and compares every lemming after every tick.

## TL;DR Summary
Download it from the [latest release](https://github.com/BrettHallen/Lemmings/releases/latest) (`lemmings-sdl3-macos.zip`, `-windows.zip` or `-linux.tar.gz`), or build it:
```
cmake -S . -B build
cmake --build build
./build/lemmings            # (macOS: open build/lemmings.app)
```
The first time, it asks for the folder that holds your PC Lemmings (`VGALEMMI.EXE` and its `.DAT` files, in any case, or a folder or two further in) and remembers it. Or give the folder: `./build/lemmings ~/Games/Lemmings`.

It needs these files from the game: `VGALEMMI.EXE`, `MAIN.DAT`, `ODDTABLE.DAT`, `GROUND0O.DAT`-`GROUND4O.DAT`, `VGAGR0.DAT`-`VGAGR4.DAT`, `VGASPEC0.DAT`-`VGASPEC3.DAT`, `LEVEL000.DAT`-`LEVEL009.DAT`. `ADLIB.DAT` and `TANDYSND.DAT` are read for the sound (either will do; without them it's silent).

## Where it's up to: milestone 5
**Releases.** GitHub Actions builds the game for macOS (one app for Apple silicon and Intel, macOS 11 or later), Windows (64-bit) and Linux (64-bit x86), with SDL 3 built in, and the release carries them beside the Next's downloads (`.github/workflows/desktop.yml`, called by `release.yml` for a version tag; it also runs on every push that touches `Remake_SDL3/`). Each download holds the program, a short README, NOTICE.txt and the licences; nothing from the game is in any of them, and the release's guard checks inside each one. All 120 levels were checked again tick for tick against the original, with and without the scripted player, before it.

Milestone 4, **the whole game, as the PC's:**
- The menu, from the game's own pictures and words: the logo, the six signs, the eyes that blink, and the scroller along the bottom with its turning ends. F1 plays, F2 enters an access code, F3 sets the sound (music and effects, effects only, none, shown on its sign as the PC shows it), F4 chooses the input type, up and down choose the rating (FUN to MAYHEM, from its first level), Esc leaves. A click on a sign does the same.
- Access codes, made and checked as the original's: a right one shows the level and rating, and Play then plays it (the 1991 walkthrough's codes work).
- The level's preview before each level: its picture, title, lemmings, % to be saved, release rate, time and rating, with the level's own colours in the picture.
- The results go on to the next level's preview, or back to the menu; after MAYHEM 30, the congratulations.
- The fades between every screen, as the PC's: each colour moving to or from black, 32 VGA frames.
- The input type (F4) chooses the words the screens show (press Space, the fire button, or the mouse button). Until one is chosen, moving the mouse gives the mouse's words.
- Settings remembered: the game's folder, the sound and AdLib / Tandy, full screen, square pixels, the input type, and the menu's level and access-code byte, so it starts where you left off.

Milestone 3: the music and sound effects are the game's own drivers (`ADLIB.DAT`, `TANDYSND.DAT`) ported instruction by instruction from the 8086 and checked write for write against the originals, on an emulated AdLib (Nuked OPL3) or Tandy SN76496; the level's start as the PC's; the results screen with the access code.

Milestone 2: you play the levels: all eight skills as the original assigns them, the panel (skill counts, release rate, pause, nuke), the status line, the minimap, a cursor that scrolls at the edges; all 120 levels checked tick for tick against the original with a scripted player using every skill, pause and nuke.

Milestone 1: your files are read as they are (the `.DAT` files decompressed, `VGALEMMI.EXE` unpacked for its level order, colours, masks, font and text); each level is built as the original builds it, at its full 1664 × 160; everything moves at the original's 14 ticks a second from the VGA's 70.086 frames; the view stops at the edges of the level's playfield; the screen is the PC's 320 × 200 (and its menus' 640 × 350), sharp at the PC monitor's 4:3 (F9 for square pixels).

## The keys
Keys always work; the mouse is an extra. The F keys are the PC's.

| | |
|---|---|
| arrows, or Q A O P | move the cursor (Shift: faster); at the screen's edge it scrolls |
| Space, M or Enter | use the selected skill on the lemming under the cursor (or press a panel button) |
| 1-8 or F3-F10 | choose a skill; Z / X the one before / after |
| F1 or - / F2 or = | release rate down / up |
| F11, H, Pause or keypad + | pause |
| F12, K or Delete | nuke (twice quickly) |
| the mouse | the cursor; left button as Space, right button as Shift |
| N / B | the next level / the one before (for testing) |
| T | AdLib / Tandy sound (anywhere but the code's screen) |
| S | music and effects / effects only / no sound |
| Esc | in a level: back to the menu |
| on the menu | F1 (or 1, Space, Enter) play; F2 (2) access code; F3 (3) sound; F4 (4) input type; up / down the rating; Esc leave. Or click a sign |
| entering a code | the letters; Backspace or Delete back; Enter checks it; Esc back to the menu |
| on the preview and the results | Space, M or the left button go on; Enter, Esc or the right button go to the menu |
| choosing the input type | 1 mouse, 2 joystick, 3 keyboard |
| Alt+Enter, Ctrl+F (Cmd+F on a Mac) | full screen |
| F9 | square pixels / the PC monitor's 4:3 |

## How it's made
- **`src/core/`, the game, has no SDL in it**: `dat.c` (the `.DAT` decompressor), `pklite.c` (unpacks `VGALEMMI.EXE`), `data.c` (reads the files, as lemconv's `pcformats.py`), `level.c` (builds a level, as lemconv's `render.py`), `game.c` (the tick: the original's 45-byte lemming record, field by field, and its routines, each with the original's address), `control.c` (the panel, the cursor's pick, assigning skills), `sound.c` (the two sound drivers, from the 8086), `results.c` (the results and access codes), `files.c` (the game's folder, file names in any case).
- **`src/audio/`**: `audio.c` ticks the driver at 70.086 Hz into the samples, on `sn76496.c` (the Tandy's chip) or Nuked OPL3 (`third_party/nuked-opl3`, LGPL 2.1, by Nuke.YKT) for the AdLib.
- **`src/app/`**: `render.c` draws the PC's screen in its 16 colours (the terrain, then the objects by the game's rules, then the lemmings, then the panel); `menus.c` the menu, the preview, the code's and the input type's screens; `main.c` is the window, the input, the clock and the way from screen to screen, and the settings.
- **`dist/`**: what goes in a download beside the program (`README.txt`, `NOTICE.txt`) and `package.sh`, which packs a build for players.
- **`tools/`**: `lemrun` (the game with no window, for the lockstep check), `lemlevel` (every level as built), `lemshot` (a level's screen as a `.bmp`, optionally with lemrun's scripted player, or `results`, `menu`, `preview`, `code`, `input` for those screens), `lemsnd` (a driver run on a script of calls, for the check), `lemwav` (a tune or effect to a `.wav`: `lemwav GAME adlib 6 60 out.wav`).

## Building
CMake 3.16 or later and a C compiler. SDL3 is used if it's installed (macOS: `brew install sdl3`; Linux: your package manager's `libsdl3-dev`, or SDL's own build), otherwise CMake downloads SDL 3.2.26 and builds it in (`-DLEM_FETCH_SDL=OFF` to stop that).
On macOS the build makes `build/lemmings.app`, with `AppIcon.icns` (in this folder) as its icon, in `Contents/Resources` and named by `CFBundleIconFile` in its `Info.plist`.

## Checks
```
pip3 install unicorn numpy
python3 test/check_levels.py build/lemlevel          # every level built as lemconv builds it
python3 test/lockstep.py build/lemrun                # all 120 levels against the original, 1500 ticks each
python3 test/lockstep.py build/lemrun 0-29 --ticks 600
python3 test/lockstep.py build/lemrun --play         # with the scripted player: skills, pause, nuke
python3 test/sound_check.py build/lemsnd             # both sound drivers against the originals
./build/lemcode GAME_FOLDER                          # every access code made, then taken back
```
For a run of the game itself with no one at it, `LEM_SCRIPT="50:F2 100:N 170:Return 200:shot"` presses keys at those VGA frames (SDL's key names), and `shot` saves the window to `LEM_SHOTS/FRAME.bmp`.
`lockstep.py` runs the original (`vgalemmi.exe` on Unicorn, through `../Original_IBM/tools/lemsim.py`) with nobody touching anything (or, with `--play`, the Next's scripted player doing the same in both), using the Next engine's check for it, and keeps its ticks in `build/ref/` (lemsim is slow: about a minute a level). After every tick, every lemming's record must be the same as the original's, and so must the numbers released, out and saved, and every object's animation state and frame.

## Milestones
1. ~~The level runs on its own.~~
2. ~~Player control: the skills, the cursor, the panel, the release rate, pause, nuke, the bomb countdown and explosions, the minimap.~~
3. ~~A whole level: the results screen, the music (AdLib by default, Tandy as an option) and the sound effects.~~
4. ~~The game around it: the menu, access codes, the level preview, the fades, the options, saved settings.~~
5. ~~Releases for macOS, Windows and Linux from GitHub Actions, with nothing from the game in them.~~ (this)

## Licences
The AdLib's emulator, Nuked OPL3 by Nuke.YKT (`third_party/nuked-opl3`), is under the GNU LGPL 2.1 or later, and SDL 3 under the zlib licence. Both are built into the program, so every download carries their licences and `NOTICE.txt`, and every release carries this folder's complete source (`lemmings-sdl3-src.tar.gz`), which is what the LGPL asks: anyone can rebuild the program, with a changed Nuked OPL3 if they like.
