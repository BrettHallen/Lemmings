# Lemmings - Spectrum Next engine

The game itself for the ZX Spectrum Next, in Z80 assembly. It plays PC Lemmings (1991, VGA) from the player's own files, the way ScummVM does. `lemconv` (`../Converter`) converts them, and `LEMMINGS.NEX` holds none of the game.

The game's rules are ported routine by routine from the original's own code (`../../Original_IBM/docs/disasm/vgalemmi_game.lst`, written up in `../../Original_IBM/docs/gameplay_mechanics.md`). A check runs the original beside the engine and compares every lemming after every tick.

## Your own game files
Nothing from the game is in this repository, in `LEMMINGS.NEX` or in the converter. You need your own copy of PC Lemmings (1991, VGA): the folder with `VGALEMMI.EXE` in it, or a .zip of it. The files used are `VGALEMMI.EXE`, `MAIN.DAT`, `ODDTABLE.DAT`, `GROUND0O.DAT`-`GROUND4O.DAT`, `VGAGR0.DAT`-`VGAGR4.DAT`, `VGASPEC0.DAT`-`VGASPEC3.DAT`, `LEVEL000.DAT`-`LEVEL009.DAT` and, for the music, `TANDYSND.DAT` (upper or lower case).

- **To play**, the files can be anywhere: you point the converter at them.
- **To build and check it from this repository**, put them in `Original_IBM/Game_Files/`. Everything in that folder except its README is ignored by git, so they can't be committed by accident. The tools, the converter's checks and the engine's checks all read them from there.

## Making the SD card
1. **Convert your files** with `lemconv` (`../Converter`, or the program for your computer from the [latest release](https://github.com/BrettHallen/Lemmings/releases/latest)). From the top of this repository:
   ```
   cd Remake_Spectrum_Next/Converter
   python3 -m lemconv ../../Original_IBM/Game_Files LEMMINGS
   ```
   (or run `lemconv` with nothing after it for its window). It takes about 10 seconds and writes a `LEMMINGS` folder of about 37 MB.
2. **Get `LEMMINGS.NEX`**: download it from the release, or build it (below) as `build/LEMMINGS.NEX`.
3. **Put them on the card**: the `LEMMINGS` folder at the top of the card, with `LEMMINGS.NEX` inside it:
   ```
   /LEMMINGS/
       LEMMINGS.NEX
       LEMCONV.TXT
       GFX/          LEMMINGS.BIN, EXTRA.BIN, MENU.BIN, MENUBG.BIN, PREVBG.BIN, TITLE.BIN, TITLEX.BIN,
                     STYLE0-4.BIN, SPEC0-3.BIN
       LEVELS/       L000-L119.MAP, L000-L119.LVL, INDEX.BIN
       MUSIC/        DRIVER.BIN
   ```
4. **Play**: on the Next, open `LEMMINGS` in the browser and run `LEMMINGS.NEX`. It reads `GFX/`, `LEVELS/` and `MUSIC/` from the folder it's run from. It runs on an unexpanded Next, core 3.1.5 or later.

The converted files hold the game's graphics, levels and music, so they're for your own use: please don't share them or commit them.

## Building LEMMINGS.NEX
Needs Python 3 and Boriel's zxbasm assembler. No game files are needed to build it.
```
pip3 install zxbasic
./build.sh
```
It writes `build/LEMMINGS.NEX`. If the checks below have made `build/sd/LEMMINGS` (lemconv's output from `Original_IBM/Game_Files`), `build.sh` copies `LEMMINGS.NEX` into it too, so that folder can go straight onto the card as `/LEMMINGS`. `build/` is ignored by git.

## What was ported, and how it was checked
The whole game, from the menu to the last level's congratulations, played as the original plays it.

- **The game's rules**: the original's own 45-byte lemming record and tick, in its order (the trapdoors and release, every lemming state, the trigger map with exits, water, fire, traps, steel and one-way walls, the objects' animation, the release rate and the nuke), down to the original's quirks. `test/lockstep.py` runs `vgalemmi.exe` itself (on Unicorn, through `lemsim`) beside the engine and compares every lemming's record after every tick, on all 120 levels, also with a scripted player giving skills, pausing and nuking, and the whole terrain and trigger map every 10 ticks. All 120 match, except for 3 pixels in MAYHEM 29 that nothing touches (see below).
- **All 8 skills**, from the original's handlers, cutting and building the terrain as it does, with the bomber's countdown and the explosion's particles.
- **The player's part**: the cursor (cross, and box over a lemming), the panel and its counts, the release rate, pause, nuke, the minimap and the status line, from the original's input routine.
- **The view**, scrolling at the screen's edges. One deliberate change: the original always scrolls x 16-1280, but here the view stops at the edges of each level's playfield (its terrain and objects), so it never scrolls on into nothing. The range is in each `Lnnn.MAP` (header CAh-CDh); it doesn't affect the game's rules or the lockstep check.
- **The music and sound effects**: each level's tune in the original's order (the special levels have their own), and every effect where the original plays it. It's the PC's own Tandy driver, ported to the Z80, playing on the Next's AY chips. The sounds the game asks for are compared in the lockstep check too.
- **The menu**: the logo, signs, blinking eyes and scroller; play, access code, the music and effects option (both, effects only, none) and the input type; choosing the rating; Break restarts the Next, as the PC's Esc goes back to DOS.
- **Access codes**, made and checked as the original's (its cheat code too), checked against the original's for passes and fails across the ratings.
- **The level preview** and **the results screen** (time up or all accounted for, % rescued and needed, all nine of the game's verdicts, the next level's code), shown at 640 × 256 in 16 colours.
- **The fades** between every screen, as the PC's.
- **The controls**: the keys, a joystick and a Kempston mouse all work at once, with nothing to set up (the input type only changes the words on the screens).

## The keys
Keys always work. A Kempston mouse works too once it moves, so nothing needs setting up.

| | |
|---|---|
| Q A O P, or the cursor keys (Caps Shift + 5-8), or a joystick | move the cursor |
| Symbol Shift (held) | the cursor moves twice as fast; at the edge, the view scrolls twice as fast (the PC's right button) |
| Space, M, Enter, a joystick's fire | give the selected skill to the lemming under the cursor, or press the panel button under it |
| 1-8 | select a skill: 1 climber, 2 floater, 3 bomber, 4 blocker, 5 builder, 6 basher, 7 miner, 8 digger |
| Z / X | the skill before / after (as the PC's keys) |
| 9 / 0 (held) | the release rate down / up |
| H | pause (and again to go on) |
| K | nuke (press twice, as the PC's double click) |
| N / B | the next level / the one before (for testing) |
| on the menu | 1 (or Space, Enter, fire, a mouse button) play; 2 access code; 3 music and effects; 4 input type; up / down the rating; Caps Shift + Space leave |
| entering a code | the letters; Delete (Caps Shift + 0) back; Enter checks it; Break back to the menu |
| on the preview and the results | Space, M, fire or the left mouse button go on; Enter, fire 2, the right button or Break go to the menu |
| the mouse | moves the cursor; left button as fire, right button as Symbol Shift |

## How it works
**The game** (`src/game.asm`) uses the original's own 45-byte lemming record and its tick, in the original's order: the start sequence, the release, every lemming's state handler, the trigger map, then the objects' animation. The terrain test reads the level's map from `Lnnn.MAP` (bit 3 of a pixel is solid, as the game's colours 8-15 are). It covers the original's quirks too: a lemming above the level is tested at row 0, and x past the right edge reads the next row's left, as in its video memory.

**The skills** (`src/skills.asm`) are the original's handlers, one by one. The terrain changes (`src/terrain.asm`) are made in the level's map and then drawn again on the screen where they're in the view. **The player's part** (`src/control.asm`) is the original's: its input routine (run every frame, as its timer interrupt runs it), finding the lemming under the cursor, giving it the skill, the panel and its counts, the status line and the minimap.

**The countdown digits and the explosion's particles** (`src/overlay.asm`) are drawn into Layer 2 with the pixels under them kept, and put back next tick just before they're drawn again. The explosion itself is 4 sprites (32×32).

**The sound** (`src/sound.asm`): the game leaves its requests (a tune, an effect, stop) where the timer's interrupt picks them up. Once a VGA frame, as the PC's timer does, the interrupt passes them to the driver and ticks it, with the driver's block (`MUSIC/DRIVER.BIN`, pages 16-18) in slots 0-2 meanwhile. Without `DRIVER.BIN` the game is silent.

**The menus** (`src/menus.asm`: the menu, the code, the input type, the preview, the results) are an overlay: assembled at 4000h and kept in pages 6-7 (the NEX's bank 3), they run with those in slots 2-3 and `MENU.BIN` in slots 0-1 (`screens` in `src/main.asm` maps them). They switch Layer 2 to 640 × 256 × 4, read their screens (`TITLE.BIN`, `MENUBG.BIN`, `PREVBG.BIN`) straight into its pages, and draw the game's own text with its letters. What moves on the menu comes from `TITLEX.BIN` (pages 40-42 while the menu is up), each frame a rectangle ready for Layer 2. The scroller moves its strip 4 pixels a frame in Layer 2 itself, keeping the 16 pixels under its right end aside. The access code is made and checked as the original's (5042h, 51A2h). Reading a file puts slots 0-3 back as they were, so the overlay's code survives esxDOS.

**The fades** (`src/fade.asm`) work as the PC's: once a VGA frame every colour's red, green and blue (VGA's 0-63) move 2 nearer black or their own, 32 frames. A level fades its Layer 2, sprite (the cursor's too) and status line colours together, from its `Lnnn.MAP`'s VGA colours.

**The music and effects option** is the original's ([25A7h]): with none, no effect is asked for; with effects only, no tune.

A tick is 5 VGA frames (14 a second), from the CTC timer at the original's 70.086 frames a second (`src/sys.asm`, the viewer's).

**The screen** (`src/view.asm`):
- **Layer 2** (320×256) holds the view in rows 28-187 as a ring of columns. Level x is in column x mod 320, and Layer 2's hardware X offset (NextReg 16h/71h) is the scroll mod 320. Scrolling 8 px only draws 8 new columns.
- **The copper** sets the X offset to 0 for the panel's 40 rows and back after them, so the panel stays still.
- **The objects** are drawn into Layer 2 over the terrain, in order, by the game's rules (over everything, behind the terrain, or only on terrain in colour 4/5; upside down). When one changes frame, only its rectangle is drawn again.
- **The lemmings are hardware sprites.** At the start, all 336 of their 16-px-wide frames become 4-bit 16×16 patterns in memory (`make_patterns`). Lemming *n* has sprite and pattern *n*. A pattern is only sent again when its frame changes, and the rows outside the view are sent empty, so lemmings never show over the panel.
- **The cursor** is sprite 127: the original's cross (pattern 127), or its box (pattern 126) while a lemming is under it, in the level's colours 1-3.

**The files** (`src/level.asm`): `Lnnn.MAP` is read whole into 37 pages, already built at 1664 × 160 with its trigger map. Only the pages of `STYLEn.BIN` that hold the objects are kept, because the terrain pieces aren't needed during play. `LEMMINGS.BIN` is read once at the start.

Memory (8K pages; it runs on an unexpanded Next, core 3.1.5 or later):

| Pages | What's there |
| --- | --- |
| 4, 5, 0 | the program, 8000h-DFFFh |
| 6-7 | the menus' code (the overlay), run at 4000h |
| 16-18 | the music driver (`DRIVER.BIN`) |
| 20-29 | Layer 2 (the menus' screens while they show) |
| 30-35 | the lemmings' sprite patterns |
| 36-37 | the panel as it was loaded (the counts are drawn over it) |
| 38-39 | the menus' colours, letters and text (`MENU.BIN`) |
| 40-76 | the level (`Lnnn.MAP`); `LEMMINGS.BIN` passes through here at the start, and `TITLEX.BIN` is in 40-42 while the menu shows |
| 77-88 | the style's objects (`STYLEn.BIN`) |
| 89 | a scratch page |
| 90-92 | `EXTRA.BIN`: the panel's digits, the font, the masks for bashing, mining and the crater, the particles |
| 93-94 | the pixels under the countdown digits and particles |
| 95 | the minimap |

While a level plays, slot 0 is the window on the trigger map, slot 1 on the terrain, slots 2-3 on an item bank, and slot 7 on Layer 2.

## Checks
`test/lockstep.py` plays each level in the original and in the engine side by side, with nobody touching anything:
- The original is `vgalemmi.exe` on Unicorn, through `../../Original_IBM/tools/lemsim.py`.
- The engine is `LEMMINGS.NEX` on the viewer's model of the Next, with sprites, the copper and Layer 2's scroll added (`test/nextmodel.py`).

After every tick, every lemming's record must be the same: position, state, animation, frame, fall distance, direction, flags and the trigger cells under and ahead of it. So must the numbers released, out and saved, and every object's animation state and frame.

```
pip3 install z80 unicorn pillow numpy zxbasic
python3 test/lockstep.py                  # all 120 levels, 1500 ticks each (or until the level ends)
python3 test/lockstep.py 0-29 --ticks 600 # some
python3 test/lockstep.py --play           # with a scripted player: skills, pause, nuke
```
With `--play`, a scripted player takes the same actions in both every few ticks: it clicks a skill on the panel and then a lemming on the screen, through all 8 skills in turn. It pauses and goes on again at tick 300 and nukes at tick 900. The engine is given the same mouse as the original's at the same tick, and the skill counts, the release rate, the selected skill, pause and the nuke are compared too, and so is every sound the game asks for (the tune and the effect each tick, with the original's sound driver switched on). So are the whole terrain and the trigger map, every 10 ticks. All 120 levels match, except for 3 pixels in MAYHEM 29 that lemconv's map has and the original's doesn't (x 13-15, row 0: a known difference in the converter that nothing touches).

`test/play_shots.py` plays FUN 1 with the keys in the Next's model and saves the screen in `build/shots`. `test/results_shots.py LEVEL SAVED ...` ends a level with so many saved and saves the results screen; its access codes were checked against the original's for passes and fails across the ratings. `test/menu_shots.py [LEVEL]` starts at the menu and goes through it as a player would: a rating, the sound option, the access code the results gave for LEVEL, the input type, the preview, and into the level, saving each screen. The lockstep check starts its levels straight away, as the tests can (`start_level`).

It converts `../../Original_IBM/Game_Files` into `build/sd/LEMMINGS` the first time (with lemconv). It keeps the original's ticks in `build/ref/`, because lemsim is slow (about a minute a level, one level per processor core).
