# Lemmings - Spectrum Next engine

The game itself for the ZX Spectrum Next, in Z80 assembly. It plays PC Lemmings (1991, VGA) from the player's own files, the way ScummVM does. `lemconv` (`../Converter`) converts them, and `LEMMINGS.NEX` holds none of the game.

The game's rules are ported routine by routine from the original's own code (`../../Original_IBM/docs/disasm/vgalemmi_game.lst`, written up in `../../Original_IBM/docs/gameplay_mechanics.md`). A check runs the original beside the engine and compares every lemming after every tick.

## TL;DR Summary
Run `./build.sh`. On the SD card, copy the `LEMMINGS` folder that lemconv wrote to the top folder, and put `build/LEMMINGS.NEX` in it:

```
/LEMMINGS/
    LEMMINGS.NEX
    LEMCONV.TXT
    GFX/          LEMMINGS.BIN, EXTRA.BIN, MENU.BIN, MENUBG.BIN, PREVBG.BIN, TITLE.BIN, TITLEX.BIN,
                  STYLE0-4.BIN, SPEC0-3.BIN
    LEVELS/       L000-L119.MAP, L000-L119.LVL, INDEX.BIN
    MUSIC/        DRIVER.BIN
```

The engine reads `GFX/...`, `LEVELS/...` and `MUSIC/...` from the folder it's run from. When the check below has made `build/sd/LEMMINGS`, `build.sh` puts `LEMMINGS.NEX` in it too, so that folder is the card's `LEMMINGS` folder as it is.

## Where it's up to: milestone 4
**The whole game.** It starts at the menu, and goes from there as the original does.
- **The menu**, as the original's: the logo, the six signs, the eyes that blink, and the scroller along the bottom with its turning ends. 1 plays (or Space, Enter, fire, a mouse button), 2 enters an access code, 3 sets the music and effects (both, effects only, none, shown on its sign as the original shows it), 4 chooses the input type, and up and down choose the rating (FUN to MAYHEM, from its first level). Break (Caps Shift + Space) leaves, restarting the Next, as the PC's Esc goes back to DOS.
- **Access codes**: the original's own, checked as it checks them (a wrong one says so). A right one shows the level and rating, and the menu then plays that level. The original's cheat code is taken too.
- **The level's preview** before each level: its picture, title, lemmings, % to be saved, release rate, time and rating, with the level's own colours in the picture. Space or fire plays it, Enter goes back to the menu.
- **The results** after each level (milestone 3's), now going on to the next level's preview, or back to the menu with Enter; after MAYHEM 30, the congratulations and the menu.
- **The fades** between every screen, as the PC's: about half a second, each colour moving to or from black.
- **The input type** only changes the words on the screens, as all three always work. It starts as the keys', or the mouse's once a mouse has moved.

From milestone 3:
- **The music**: each level's tune, in the original's order (it moves on to the next tune only after a level is passed; the four special levels have their own). It is the PC's own Tandy driver, ported to the Z80 for the viewer (`../Viewer/src/tandy.asm`), playing on the Next's AY chips.
- **The sound effects**, where the original plays them: the level's start, every skill given, a skill chosen, splat, "oh no", the explosion, a builder's last bricks, steel in the way, the exits, drowning, burning, and each trap's own.
- **The results screen**, as the original's: time up or all accounted for, the % rescued and needed, the game's word on it (all nine), the next level's access code. Shown at 640 × 256 in 16 colours (Layer 2 at 4 bits a pixel), the PC's 640 × 350 squeezed as a monitor shows it.

From milestone 2:
- Everything from milestone 1: the trapdoors, the release, walking, falling, splatting, exits, water, fire, traps and the objects' animation, and the view scrolling at the screen's edges. Unlike the original (always x 16-1280), the view stops at the edges of the level's playfield, its terrain and objects, rather than scrolling on into nothing (the range is in each `Lnnn.MAP`, header CAh-CDh).
- **All 8 skills**, ported from the original's handlers, with the terrain cut and built as the original does.
- **The cursor**, **the panel** (counts, release rate, pause, nuke), **the minimap** and **the status line**, as the original's.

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

## Building
Needs Python 3 and Boriel's zxbasm assembler:
```
pip3 install zxbasic
./build.sh
```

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

## Still to check on a real Next
The model can't settle these:
- **The copper's line numbers.** The list counts the ULA's first row as line 0, so Layer 2's row *r* is line *r* − 32. If the panel shakes while scrolling, or the split is a few rows off, that's where to look (`COP_LINE` in `src/defs.asm`).
- **Lemmings at the screen's left edge** are put at sprite x 497-511, so they slide off the left as the 9-bit x wraps round. If they show at the right edge instead, the hardware doesn't wrap (`su_xin` in `src/view.asm`).
- **The mouse's vertical direction** (Kempston y is taken to grow upward).
- **The AY's levels and pitch** against the Tandy's (the viewer's port, as the viewer plays it).

## Milestones
1. ~~The level runs on its own.~~
2. ~~Player control: the skills, the cursor, the panel, the release rate, pause, nuke, the bomb countdown and explosions, the minimap.~~
3. ~~A whole level: the results screen, and the music and sound effects (the viewer's Tandy driver port).~~
4. ~~The game around it: the menu, access codes, the level preview, the fades, the music and effects option.~~ (this)
