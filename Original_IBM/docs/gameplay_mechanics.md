# PC Lemmings gameplay mechanics (VGALEMMI.EXE)

How the game actually plays, read from its own code. Every rule below gives the code address
where it happens, so it can be checked in the annotated listing
[disasm/vgalemmi_game.lst](disasm/vgalemmi_game.lst) (made by `tools/disasm.py` from
[disasm/vgalemmi_game.notes](disasm/vgalemmi_game.notes)).

**[emu]** marks a rule that was also confirmed by running the original game code in the
emulator `tools/lemsim.py` (section 12 says how to re-run the measurements). Everything else was
read from the code only.

Addresses:

* `CS:xxxx` / plain `0xXXXX` = offset in the unpacked load image (the code segment starts at 0).
  Unpack with `tools/pklite.py`, as in [game_files.md](game_files.md).
* `DS:xxxx` = the data segment, DS = 0x09A9, so DS:xxxx is image offset 0x9A90 + xxxx.
* `SS:0012` = the trigger map, in the stack segment.

Positions are level pixels: x 0..1663, y 16..175 (the level is drawn 16 rows down the screen
and the game keeps that offset in its y values). A lemming's (x, y) is the pixel at its feet.

## 1. The main loop and timing

`0x00FB` sets the level up (`level_init` 0x03E7, header 0x36B6, terrain, objects, trigger map),
then `game_loop` at 0x0105 runs once per game tick:

1. Flip the two display pages (0x0105).
2. Wait until the timer interrupt has counted **5 video frames** in DS:1FCD (0x0186). The game
   reprograms IRQ0 to fire once per vertical retrace, so a tick is 5 frames: at the 70 Hz VGA
   frame rate that is **14 ticks a second**. [emu: 5 interrupts per tick]
3. Then, in this order: start sequence (0x031E), edge scrolling (0x4085), level tick counter
   DS:0052 += 1, sound/music service, **skill assignment** (0x3150), **release** (0x30A6),
   **move every lemming** (0x1F19), object animation (0x3944/0x7C0A), draw objects (0x7BB8),
   draw lemmings and count them (0x3634), find the lemming under the cursor (0x3CDE), panel
   (0x3AC8), the clock, and the end-of-level test.

Keys and panel clicks are handled in the timer interrupt itself (`handle_input` 0x3E6F).

**Clock** (0x0213): DS:0085 counts down from DS:0086 = 17, so one clock second is **17 ticks**
(about 1.2 real seconds at 70 Hz). [emu] The time limit is one digit of minutes (0x36D9). When the
clock reaches 0:00 the level ends (0x02B3).

**Start sequence** (0x031E): DS:0052 counts ticks from the start of the level. At tick 35 the
trapdoors open (DS:0055 = FF, 0x0394) [emu]; the first lemming comes 20 ticks later, at tick 55
(0x39D1). [emu]

**Level end** (0x01E7): when every lemming has been released (DS:0043 = DS:0047) and none is left
out (DS:0045 = 0), or the time is up, DS:004F = FF and the loop ends after the fade. [emu]

## 2. Terrain is video memory

The game keeps no separate collision map for terrain. The whole level (1664 x 160 pixels) is
drawn into an off-screen part of VGA memory at **A000:4A40**, 208 bytes a row
(`A000:4A40 + (y-16)*208 + x/8`), and the screen shows a window of it.

To test for ground, `update_lemmings` puts the VGA into **read mode 1, colour compare 8, colour
don't care 8** (0x1F23). Reading a byte then gives one bit per pixel, set when the pixel's colour
is 8-15. So **colours 8-15 are solid and 0-7 are air**: the terrain graphics use the top half of
the palette, and lemmings, objects and the background never touch the level buffer.
`terrain_at_lemming` (0x5DC6) and `terrain_at` (0x6141) work out the byte and bit for a pixel.

Changing the terrain is also done straight in video memory:

* Removing (digger 0x5EBA, basher 0x5FAC, miner 0x606B, explosion 0x5DF8): write colour 0
  through a mask with set/reset, so the masked pixels become air. The masks come from main.dat
  section 1 and are pre-shifted into the segment at DS:1FE8.
* Adding (builder brick 0x5F0F): write to **plane 3 only**, so the pixel's colour gets +8 and
  becomes solid while keeping its hue in the low bits.

Steel, one-way walls, exits, water and traps are not in the bitmap; they are in the trigger map.

## 3. The lemming record

80 slots of 0x2D bytes at DS:0088 (the level header can ask for at most 80 lemmings, 0x36C7).
DS:0043 = how many have been released; slots after that are unused.

| Offset | Meaning |
|---|---|
| +00 | x (foot) |
| +02 | y (foot row) |
| +04, +06 | sprite offset from (x, y) |
| +08 | state bits (below) |
| +0C | animation data pointer |
| +0E | floater table index |
| +16..+1E | the 3x3 trigger cells a blocker replaced (given back when it stops) |
| +20 | bomb countdown (79 ticks) |
| +21 | bricks left |
| +22 | explosion particle data |
| +23 | fall distance |
| +24 | flags: bit 0 climber, bit 7 builder shrugging |
| +25 | floater flag |
| +26 | FF = gone (saved, dead or fell out) |
| +27 | direction, +1 right / -1 left |
| +28 | animation frame |
| +29 | number of frames |
| +2B | trigger cell ahead (2 cells forward, 2 up) |
| +2C | trigger cell under the feet |

State bits in +08, in the order `update_lemmings` tests them (0x1F5E):

| Value | State | Handler |
|---|---|---|
| 0 | walker | 0x2047 |
| 0002 | exploding | 0x2350 |
| 8000 | oh-no | 0x2D0F |
| 0004 | falling | 0x21B0 |
| 0400 | floating | 0x2A6D |
| 0001 | splatting | 0x22DF |
| 0008 | jumping up a step | 0x23BF |
| 0010 | digger | 0x23F3 |
| 0020 | climber | 0x254F |
| 0040 | hoisting (top of a climb) | 0x2637 |
| 0080 | builder | 0x2693 |
| 0100 | blocker | 0x27E8 |
| 0200 | basher | 0x287D |
| 0800 | miner | 0x2B35 |
| 1000 | drowning | 0x22F5 |
| 2000 | exiting | 0x2326 |
| 4000 | fried | 0x2340 |

Before the state handler, a running bomb countdown is counted (0x1F45 → 0x2E04) and a shrugging
builder is handled (0x1F54 → 0x2DB5). After it, every lemming looks at the trigger map where it
now stands (0x1FE8 → 0x2EC0).

## 4. Walking, steps and falling

**Walker** (0x2047), every tick: [emu]

* x += direction (1 px a tick). At x < 16 or x ≥ 1664 it turns round (0x2057).
* No terrain at the feet: look 1, 2, 3 rows down and step down onto the first ground found
  (0x2075). Nothing within 3 rows: start **falling**, already 4 rows lower, fall distance 3 (0x2099).
* Terrain at the feet: count free rows upward (0x20E9):
  * free 1-2 rows up: walk up the step at once (0x20F2);
  * free 3-6 rows up: **jump** (state 0008), going up 2 rows a tick (0x2116, 0x23BF);
  * 7 or more: a **wall**. Climbers start climbing (0x2179); everyone else turns round (0x2142).
* A lemming may not go above the top of the level (0x2148). y ≥ 180 = fell out of the bottom: gone.

Measured with steps 1-7 px high: 1 and 2 walked up, 3-6 jumped, 7 turned round; walking back
down, steps of 1-3 px were walked down and 4 px or more started a fall. [emu]

**Faller** (0x21B0): 3 px a tick; the fall distance +23 grows by 3 for each full 3-px step (0x223A).
On landing (0x224D), **fall distance > 60 = splat** (state 0001, 16 frames, then gone, 0x22DF).
Because a walker that walks off an edge starts falling with 4 px already dropped and the count
at 3, **63 px is the highest safe drop and 64 px kills**. [emu: drops of 20-63 px landed, 64, 65 and 70 splatted]

**Floater** (0x2A6D): a faller with the floater skill opens the umbrella once its fall distance
is over 16 (0x21BA). The drop per tick then comes from the table at DS:2698 (113 (frame, dy)
pairs): 3, 3, 3, 3, -1, 0, 1, 1, then 2 a tick for the rest of the fall. A floater never splats
(0x2AEC). [emu]

**Climber** (0x254F): climbs 1 px on frames 4-7 of an 8-frame cycle, 4 px per 8 ticks. It checks
on frames 0-3 whether the wall still goes on (7 + frame rows up); when it doesn't, it **hoists**
over the top (state 0040, up 2 px on frames 1-4, walker after 8 frames, 0x2637). Terrain overhead
makes it fall off backwards (0x256E). [emu: climbing and hoisting; falling off was not run]

## 5. The skills

**Assignment** (`assign_skill` 0x3150), once per click: the left button sets a latch (DS:0061)
so holding it does not hand out more (0x3168). The skill is DS:0082 (2 climber, 3 floater,
4 bomber, 5 blocker, 6 builder, 7 basher, 8 miner, 9 digger). The target is the lemming that
`find_lemming_under_cursor` (0x3CDE) chose. If that one can't take the skill, the other lemming
under the cursor (DS:005A) is tried (0x3271). Each success plays the "select" sound and takes one
from the skill's count.

**Which lemming is under the cursor** (0x3CDE): the cursor point in the level is
(scroll − 16 + cursor x, cursor y + 8); the hit box is x−12..x, y−11..y+1. Busy lemmings
(shrugging or doing a skill) are kept separately from the rest: normally a busy one is preferred,
with the **right button held only non-busy lemmings** are picked (0x3DB4).

Who may take what (state masks are tested against +08):

| Skill | Count | Allowed when | Code |
|---|---|---|---|
| Climber | DS:006A | not already a climber, not splatting, exploding or blocking | 0x329B |
| Floater | DS:006D | not already a floater, not splatting, exploding or blocking | 0x3557 |
| Bomber | DS:0070 | no countdown yet; not splatting, exploding, fried or oh-no | 0x31C4 |
| Blocker | DS:0073 | walker, digger, builder, basher or miner; no other blocker's cells in the 4x4 cells around | 0x3336 |
| Builder | DS:0076 | walker, digger, basher or miner; not at the top of the level | 0x32BD |
| Basher | DS:0079 | walker, digger, builder or miner; not against a one-way wall; steel gives the "can't" sound | 0x34CE |
| Miner | DS:007C | walker, digger, builder or basher; not on steel, not against a one-way wall | 0x3598 |
| Digger | DS:007F | walker, builder, basher or miner; not on steel | 0x320D |

**Digger** (0x23F3): on the first tick it digs two rows (0x250C); then it removes one **9-px row**
(x−8..x) under its feet on frames 0 and 8 of a 16-frame cycle and moves down 1 px: **one row per
8 ticks**. [emu] When the removed row had nothing in it, it falls (0x2446). Steel under it: "can't"
sound, back to walker (0x2491).

**Builder** (0x2693): **12 bricks** (+21, 0x32F2). [emu] 16 frames per brick: on frame 9 a
**6-px brick** is laid in row y−1 (starting at x facing right, x−4 facing left, 0x5F0F); on
frame 0 it steps up: x += dir, y −= 1, then x += dir again: **2 px forward, 1 px up per brick**.
[emu] With 3 or fewer bricks left it clicks on frame 10 (0x26A2). It stops (turning round) at
the level edge, when its head would hit terrain, or with terrain 9 rows up 2 px ahead (0x2700,
0x2726). Out of bricks: walker that **shrugs for 8 ticks** (+24 bit 7, 0x27A5). [emu]

**Basher** (0x287D): 32 frames = 2 strokes. On frames 2-5 of each stroke a frame of the 16x10
bash mask is cut (0x5FAC); on frames 11-15 it moves forward 1 px: **5 px per stroke**. [emu] On
frame 5 of the first stroke it looks 8-11 px ahead at y−6; with no terrain there it stops and
walks (0x28FE). The trigger cell 8 px ahead is checked for steel ("can't", turn round) and
one-way walls the wrong way (turn round) (0x2A00-0x2A43). With no ground within 3 px it falls.

**Miner** (0x2B35): 24 frames per stroke. Frames 1-2 cut the 16x13 mine mask (0x606B); frame 0
y += 1; frame 3 x += 2·dir and y += 1; frame 15 x += 2·dir: **4 px forward and 2 px down per
stroke**. [emu] It falls when the ground goes, and checks steel and one-way cells as the basher.

**Blocker** (0x27E8): stands still. When assigned it **writes itself into the trigger map**: the
3x3 cells around it become 2 (turn left), A (centre) and 3 (turn right), and the old cells are
saved in +16..+1E (0x3422). Walkers turn when they reach those cells, so a walker coming from the
left turns about 6 px before the blocker. [emu: blocker at x 202, walker turned at x 196] If the
ground under a blocker is removed it becomes a walker and gives the cells back (0x27FC, 0x283B).

**Bomber**: the countdown +20 = **79 ticks** (0x31E1). [emu] When it runs out (0x2E04) a
lemming that is falling, floating, drowning or being fried explodes at once; otherwise it becomes
**oh-no** (state 8000) for **16 ticks**, still falling up to 3 px a tick without counting the
distance (0x2D0F, 0x2D83). Then it **explodes**: the 16x22 explosion mask is cut out of the
terrain on the first frame, rows y−14..y+7 (0x23B9), unless it stands on steel or water (0x2386);
the particles run for **52 ticks**, then it is gone. [emu] A blocker that explodes gives its
trigger cells back first (0x2379).

## 6. Trigger map: exits, traps, water, fire, steel, one-way

The trigger map is 416 x 41 cells of 4x4 pixels at SS:0012 (cleared at 0x044A). A lemming's cell
is `SS:[0x12 + ((y−16)/4)*416 + x/4]` (0x2ECB). Low nibble = effect, high nibble = object number.

It is filled when a level starts:

* Objects (0x37C2): only the **first 16 objects** of a level get trigger areas. Each object's
  ground-file definition gives the area in cells: from (x/4 + def+0E, y/4 + def+10 − 1),
  def+12 by def+13 cells, effect def+14.
* Steel (0x3839): the level's 32 steel areas become cells of value 9.
* Blockers add 2/A/3 cells while they block (section 5).

| Effect | Meaning | Code |
|---|---|---|
| 1 | exit: state 2000 (not while falling), 8 frames, then **saved** (DS:0046 += 1) [emu] | 0x2F3B, 0x2326 |
| 2 | blocker's left side: a lemming going right turns left | 0x2FA2 |
| 3 | blocker's right side: a lemming going left turns right | 0x2FAC |
| 4 | trap: if the trap is not already moving it starts its animation and the lemming is removed at once; while it is moving lemmings walk through unharmed | 0x2FB6-0x2FCE |
| 5 | water: drowning (state 1000), 16 frames drifting forward, then gone | 0x2FF8, 0x22F5 |
| 6 | fire: fried (state 4000), 14 frames, then gone | 0x304F, 0x2340 |
| 7 | one-way wall, leftward only | 0x2A35 |
| 8 | one-way wall, rightward only | 0x2A43 |
| 9 | steel | 0x2A31, 0x2491 |

Effects 7, 8 and 9 are only looked at by diggers, bashers, miners and explosions. Traps are
one-shot objects (bit 0 of their state word): the animation clears the "moving" bit when it
wraps, which arms the trap again (0x7C0A).

## 7. Release and trapdoors

Trapdoors are the objects of type 1 (0x389F); a lemming drops in at the object's (x + 24, y + 30).
Four drop slots are filled in DS:0E98 and lemming n uses slot n & 3 (0x30D7), so the order is:

| Trapdoors | Order |
|---|---|
| 1 | A A A A |
| 2 | A B B A |
| 3 | A B C B |
| 4 | A B C D |

With no trapdoor at all the drop point is (256, 16) (0x3926).

The countdown DS:0048 is reloaded from DS:0049 = **4 + (99 − release rate) / 2** ticks (0x39D6):
RR 1 → 53 ticks, RR 50 → 28, RR 99 → 4. [emu: RR 50 released every 28 ticks] A new lemming starts
at its trapdoor facing right, already falling with fall distance 3 (0x30EE). Release stops when
DS:0043 reaches DS:0047.

The release rate can be raised to 99 and lowered back to the level's own rate (DS:0064), one step
per panel redraw (every 3 ticks while held) (0x403D, 0x4068). Keys F1/F2 do the same (0x3E72).

## 8. Controls

From `handle_input` (0x3E6F):

* Panel: slot = (x − 8) / 16: 0 RR−, 1 RR+, 2-9 the skills, 10 pause, 11 nuke (0x3F1F). Clicking
  the minimap scrolls there (0x3F92).
* F1/F2 release rate, F3-F10 select climber..digger, keypad + or F11 pause, F12 or Del nuke.
* Holding the cursor at the screen edge scrolls 8 px a tick, 16 with the right button (0x4085).
* Pause (DS:002B) stops `update_lemmings` (0x1F19).

## 9. Nuke

The nuke needs **two presses no more than 5 ticks apart** (0x3FEF). [emu] It then sets DS:004B = FF
and, importantly, **sets the total DS:0047 to the number released so far** (0x400B). From then on
one more lemming gets a 79-tick bomb each tick (0x1FF8).

Because the IN % on the result screen is `saved × 100 / DS:0047`, nuking early **raises the
percentage**: lemmings that never came out stop counting. Measured on FUN 1 (10 lemmings, save 1):
3 released, 1 saved, nuke → result **33 %**, not 10 %. [emu]

## 10. Winning and the result screen

* IN % = saved × 100 / DS:0047, rounded down (0x3ACE). [emu]
* Needed % = to-be-saved × 100 / number of lemmings, rounded down (DS:0041).
* **Pass if IN % ≥ needed %** (0x471D). [emu] A pass goes to the next level and shows its code;
  after the 120th the "Congratulations" screen (0x4729).

The message (0x48F6), with a = IN % and n = needed %, first match wins:

| Test | Message |
|---|---|
| a = 100 | Superb |
| a = 0 | ROCK BOTTOM |
| a < n/2 | Better rethink your strategy |
| a < n − 5 | A little more practice |
| a < n − 1 | pretty close |
| a = n − 1 | OH NO, so near |
| a = n | RIGHT ON |
| a < n + 20 | no problem |
| otherwise | stormed it |

## 11. Level header

`read_level_header` (0x36B6) copies the big-endian level words into the play variables:
release rate → DS:0064 and DS:0067; lemmings → DS:0047 (at most 80); to be saved → DS:0044;
minutes → clock digit DS:20A7; the eight skill counts → DS:006A..DS:007F; start x → scroll
DS:0000. The level number DS:1F6B = 30 × rating (DS:1F6E) + index, through the level order table
in [game_files.md](game_files.md) (0x1983).

## 12. What was checked in the emulator

`tools/lemsim.py` runs the unchanged game code in an emulated PC (Unicorn) with a planar VGA, the
timer interrupt and a mouse that a script drives. `tools/lemsim_experiments.py` holds the
measurements; run them again from `Original_IBM/tools`:

```
pip install unicorn pillow capstone
python3 lemsim_experiments.py all            # or: splat walk builder ...
python3 lemsim_experiments.py --png out all  # also save a picture of the level after each
```

The skill tests use level 1 (FUN 1) with the view cleared and a flat floor painted in the
emulated video memory, the next release held back and every skill set to 20, so each skill can
be watched alone. Those set-ups write only to the emulator's memory; the code that then moves the
lemmings is the game's own.

| Measured [emu] | Result |
|---|---|
| Ticks | 5 timer interrupts each; clock second = 17 ticks |
| Start | trapdoors open at tick 35, first lemming tick 55, then every 28 ticks at RR 50 |
| Fall / walk | 3 px a tick / 1 px a tick |
| Splat | 63 px drop lands, 64 kills |
| Steps | 1-2 px walk up, 3-6 jump, 7 turns; down 1-3 walk, 4+ fall |
| Digger | 1 row per 8 ticks |
| Builder | 12 bricks, 16 ticks each, +2 x −1 y, 6 px bricks, 8-tick shrug |
| Basher | 5 px per stroke |
| Miner | +4 x +2 y per 24-tick stroke |
| Climber | 4 px per 8 ticks, hoists over the top |
| Floater | opens after 16 px; dy 3,3,3,3,−1,0,1,1 then 2 |
| Bomber | 79-tick countdown, 16-tick oh-no, 52-tick explosion, crater cut |
| Blocker | walker turned 6 px before it |
| Exit / end | saved on reaching the exit cells; level ends with all out and none left |
| Nuke | total set to the released count: 1 saved of 3 released = 33 % |

Read from the code but **not** run: steel, one-way walls, traps, water, fire, holding the
release-rate buttons, the keyboard keys, and the real-time rate (the emulator counts frames, so
"14 ticks a second" assumes the 70 Hz VGA frame).

Note for `tools/dos_trace.py`: its `cf()`/`zf()` helpers set the flags in the copy pushed on the
stack, but Unicorn's interrupt hook does not go through the stack, so the caller sees the wrong
carry (`vgalemmi` then reports "Insufficient Memory"). `lemsim.py` overrides both to set EFLAGS
directly; dos_trace itself is unchanged.
