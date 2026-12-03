# PC Lemmings: music and sound effects

This page explains how PC Lemmings plays its music, the format the tunes are stored in, and how
`tools/extract_music.py` turns them into files you can listen to. It follows on from
[game_files.md](game_files.md) section 8, which found that the music lives inside the two sound
drivers.

How it was worked out:

* `adlib.dat` and `tandysnd.dat` were decompressed with `tools/lemdat.py` and disassembled. The
  annotated listings are in [disasm/](disasm/) (see section 9).
* The code in `vgalemmi.exe` that loads the drivers, runs the timer and picks the tunes was
  disassembled too ([disasm/vgalemmi_sound.lst](disasm/vgalemmi_sound.lst)).
* The exports are made by **running the original driver code** on an 8086 emulator, the way the
  game calls it, and recording every write it makes to the sound chip. So the notes, timing and
  instrument settings in the output come from the driver itself, not from a re-implementation.
* As a check on the format description in section 4, a separate model written only from that
  description was run against the emulated driver for all 21 tunes (section 4.8).

Offsets in this page are in the decompressed driver (for `adlib.dat`/`tandysnd.dat`) or in the
unpacked `vgalemmi.exe` load image, as in the other docs.

## 1. The short version

* There are **21 tunes** and **18 sound effects**, in both drivers. Both drivers hold the same
  tunes, written for different chips: `adlib.dat` for the AdLib (Yamaha YM3812 "OPL2", 9 FM voices)
  and `tandysnd.dat` for the Tandy 1000 / PCjr (TI SN76496, 3 square-wave voices and 1 noise voice).
* The game calls the driver **once per video frame** (70.1 Hz on VGA, about 60 Hz on
  EGA/CGA/Tandy displays). A tune is a set of voices; each voice has an order list of patterns; a
  pattern is a byte stream of notes and commands. Notes last a whole number of rows, and a row is
  a fixed number of ticks set per tune (its "speed").
* The tune names come from a developer jukebox menu that is still inside `adlib.dat` (the game
  never shows it). The game's own table confirms four of them: the four special levels play
  Awesome, Menace, Beast II and Beast I, the Psygnosis games their pictures come from.
* `tools/extract_music.py` writes each tune and effect as `.vgm` (exact chip data, loops
  properly), `.wav` (rendered) and, for tunes, `.mid` (notes only).

## 2. How the game uses the driver

### 2.1 Loading (`vgalemmi.exe` 0x054E)

At start-up the game allocates 22,128 bytes, points **INT 61h** at offset 0 of that memory and
loads `adlib.dat` into it (decompressing it). It calls INT 61h with AH=1; if the driver finds an
AdLib, that driver stays. If not, the game checks for a Tandy/PCjr itself (INT 10h AX=0580h,
`0x060C`) and loads `tandysnd.dat` into the same memory. If neither, it frees the memory and uses
the PC-speaker effects built into the game (through INT 60h). The `-a` switch (no AdLib detection,
from `lem4.doc`) presumably skips the first test; that hasn't been traced.

### 2.2 The INT 61h functions

Both drivers start with the same dispatch on AH:

| AH | What it does |
|---|---|
| 0 | **Tick.** Starts a requested tune or effect, then updates every voice |
| 1 | Detect the card. AdLib: the usual OPL timer test, AL=1 if found. Tandy: always AL=0 |
| 2 | Stop everything: key off all voices, clear the chip |
| 3 | Request tune AL (1-21). It starts on the next tick. 22 or more stops the music |
| 4 | Start sound effect AL (1-18) |
| 5 | Set the "tune playing" byte to AL. While it is non-zero, new tune requests are ignored; the game never seems to call this |

### 2.3 Timing: one tick per video frame

The game reprograms the PC timer so that its timer interrupt (`0x17C7`) arrives once per video
frame, just before the vertical retrace:

* At start-up, `0x15AD` measures how many PIT ticks the display takes to draw 320 scan lines (or
  160, depending on the detected display), counting the display-enable bit of port 3DAh, and
  stores the count at DS:1FC9.
* Each timer interrupt waits for the retrace to begin, then restarts the PIT with that count. So
  the interrupt rate is the display's refresh rate.
* Every interrupt calls **INT 61h AX=0**, so the music driver is ticked **once per frame**. (Every
  second frame it also calls INT 60h for the PC-speaker effects, and every fourth frame it chains
  to the BIOS clock handler.)
* A start-up option sets DS:200E, which turns off the retrace sync and uses a fixed count of
  0x4000 (72.8 Hz). Which option that is hasn't been traced.

So the music speed depends on the display: **70.086 Hz on a VGA card** (320×200, in VGA or EGA
mode) and **about 60 Hz** on real EGA, CGA and Tandy displays, which makes the same tune about 14%
slower.
`tgalemmi.exe` and `cgalemmi.exe` contain the same calibration and handler code.
`extract_music.py` uses 70.086 Hz for AdLib (as heard with the VGA game) and 59.923 Hz for Tandy
(as heard on a Tandy 1000); `--hz` changes it.

### 2.4 Which tune plays when

`0x482F` picks the tune for the next level and stores it at DS:0054:

* On the four **special levels** (DS:0FE8 = 1-4, which looks like the level's special-graphics
  number, i.e. `vgaspec0-3.dat`), the tune is from the table at `0x4888`: 1 Awesome, 9 Menace,
  3 Beast II, 2 Beast I. The names match the pictures (`vgaspec0-3`).
* Otherwise a counter (DS:1F6C) steps through 17 tunes in turn (table at `0x4877`), wrapping
  after the last: Lemming1, Lemming2, Lemming3, Mountain, Ten Lemmings, CanCan, Tim1, Tim2, Tim3,
  Tim4, Doggie, Tim5, Tim6, Tim7, Tim8, Tim9, Tim10. The counter only advances when DS:1F6D is
  set (not traced; probably "the last level was won", so a retried level keeps its tune).

Every one of the 21 tunes is used: 17 in the rotation plus the 4 special-level tunes. There is no
separate title or menu tune in the driver.

The level start is driven by a step counter (DS:0052, `0x0361`): at step 15 the game plays effect
3, at step 35 effect 2 (and sets DS:0055, which looks like the entrance-trapdoor flag), and at step
55 it starts the music (`0x03AD`: AH=3 with the chosen tune, then one AH=0). This matches the
original's "Let's go!", trapdoor, then music; which effect is which sound is inferred from that
order.

The sound option in the menu (DS:1F71) sets DS:25A7 to 0 (off), 1 (effects) or 3 (music and
effects) (`0x44D5`).

## 3. The tunes

Lengths are from the AdLib driver at 70.086 Hz. "Intro" is the time before the part that repeats
forever; 0 means the whole tune repeats. At 60 Hz everything is 17% longer. The Tandy versions
have the same loop lengths in ticks; their intros can differ a little.

| # | Name | Used on | Speed (ticks/row) | AdLib voices | Intro | Loop |
|---|---|---|---|---|---|---|
| 1 | Awesome | special level (vgaspec0) | 7 | 4 | 19.2 s | 70.3 s |
| 2 | BeastI | special level (vgaspec3) | 8 | 4 | 1.8 s | 87.7 s |
| 3 | BeastII | special level (vgaspec2) | 7 | 3 | 1.6 s | 89.5 s |
| 4 | CanCan | rotation 6 | 6 | 3 | 1.4 s | 54.8 s |
| 5 | Doggie | rotation 11 | 5 | 3 | 12.9 s | 45.7 s |
| 6 | Lemming1 | rotation 1 | 5 | 4 | 0 | 54.8 s |
| 7 | Lemming2 | rotation 2 | 8 | 3 | 0 | 109.6 s |
| 8 | Lemming3 | rotation 3 | 7 | 3 | 0.4 s | 70.3 s |
| 9 | Menace | special level (vgaspec1) | 7 | 3 | 0 | 95.9 s |
| 10 | Mountain | rotation 4 | 4 | 4 | 0.6 s | 54.8 s |
| 11 | Ten Lemmings | rotation 5 | 9 | 3 | 0 | 65.7 s |
| 12 | Tim1 | rotation 7 | 9 | 3 | 0 | 115.1 s |
| 13 | Tim2 | rotation 8 | 9 | 3 | 0 | 57.5 s |
| 14 | Tim3 | rotation 9 | 9 | 3 | 0 | 82.2 s |
| 15 | Tim4 | rotation 10 | 9 | 3 | 0 | 98.6 s |
| 16 | Tim5 | rotation 12 | 9 | 3 | 4.1 s | 90.4 s |
| 17 | Tim6 | rotation 13 | 9 | 3 | 0 | 74.0 s |
| 18 | Tim7 | rotation 14 | 9 | 4 | 49.8 s | 65.7 s |
| 19 | Tim8 | rotation 15 | 9 | 3 | 0 | 65.7 s |
| 20 | Tim9 | rotation 16 | 9 | 4 | 0 | 57.5 s |
| 21 | Tim10 | rotation 17 | 9 | 3 | 0 | 82.2 s |

The Tandy driver has the same 21 tunes with the same speeds, using its 3 tone voices.

## 4. The AdLib format (`adlib.dat`)

### 4.1 Layout

| Offset | What |
|---|---|
| 0x0000 | INT 61h dispatch and the driver code (to 0x05A7) |
| 0x05AC | 9 voice structures, 20 bytes each (section 4.7) |
| 0x0661 | Jukebox menu text, "No AdLib Card Connected" (unused leftovers) |
| 0x08A3 | OPL port (0x388) |
| 0x08A7 | Level table, 128 bytes: index → OPL attenuation 63…0, two indexes per step |
| 0x0927 | F-number table: 12 semitones × 16 words (only the first word of each is used) |
| 0x0AA7 | Octave of each note index 0-95 |
| 0x0B07 | Semitone of each note index 0-95 |
| 0x0B68 | Current instrument base, speed (0x0B6A), row countdown (0x0B6B), voice count (0x0B6C) |
| 0x0B6E | **Tune table**: 21 words, the absolute offset of each tune's header (tune *n* at 0x0B6C + 2*n*) |
| 0x0B98 | Tune data (headers, order lists, patterns, instruments), to about 0x54E2 |
| 0x54E3 | Effect instruments, 16 bytes each |
| 0x55E5 | **Effect table**: 18 words, the absolute offset of each effect's pattern |
| 0x5609 | Effect patterns |

Offsets **inside** tune data (instrument table, order lists, patterns, loop targets) are stored
relative to **0x0B6E**. The tune table and effect table hold absolute offsets.

### 4.2 Tune header

| Bytes | What |
|---|---|
| +0 | word, copied to 0x05A8 and never read (values 0x4000-0x4400) |
| +2 | word: instrument table (relative) |
| +4 | byte: speed, ticks per row |
| +5 | byte: number of voices *v* (3 or 4) |
| +6 | *v* words: order list of each voice (relative). Voice *i* plays on OPL channel *i* |

### 4.3 Order lists

A list of words, each the (relative) offset of a pattern to play in turn. A word of **0** ends the
list; the word after it is the (relative) offset of the order-list entry to continue from. So
every voice loops forever, and voices loop independently (they normally have the same total
length).

### 4.4 Patterns

A pattern is read byte by byte until a byte that takes time (a note, a rest or a tie). That
event then lasts the current **note length** in rows.

| Byte | Meaning |
|---|---|
| 0x00-0x7F | **Note**. Key off, set the pitch (section 4.6), key on, wait one note length |
| 0x80 | End of pattern: go to the next order-list entry |
| 0x81 | Rest: key off, stop any slide, wait one note length |
| 0x82 | Tie: keep the current note sounding for another note length |
| 0x83 | Stop the tune (key off every voice; same as AH=2's first step) |
| 0x84 *t* | Transpose: set the voice's transpose to *t* (signed), replacing the instrument's |
| 0x85 | Voice off: key off and stop reading this voice (effects end with this) |
| 0x86 | Slide up: from the next row on, the note goes up a semitone every row |
| 0x87 | Slide down: the same, downwards |
| 0x88-0xAF | Not valid: the jump table only has 8 entries, so these would jump to garbage |
| 0xB0-0xBF *v* | Level: the low 4 bits are ignored; *v* sets the **modulator** output level (section 4.5) |
| 0xC0-0xDF | Instrument *n* = byte − 0xC0 (1-based): load it into the voice |
| 0xE0-0xFF | Note length = byte − 0xDF rows (1-32) |

Slides are cleared by a rest or by the early key-off (below), but not by a new note.

**Early key-off ("gate").** On every row while a note is sounding, if the rows left equal the
instrument's byte +0x0E and the next pattern byte is not a tie (0x82), the note is keyed off
early (so the release starts before the next note) and the slide stops.

### 4.5 Instruments

16 bytes each; instrument *n* is at instrument table + (*n* − 1) × 16. Voices 0-3 use the tune's
table; voices 4-8 always use the effect instruments at 0x54E3.

| Byte | Goes to |
|---|---|
| +0, +1 | OPL 0x60 (attack/decay) of the modulator, carrier |
| +2, +3 | OPL 0x80 (sustain/release) of the modulator, carrier |
| +4, +5 | OPL 0x20 (AM / vibrato / sustain / KSR / multiple) of the modulator, carrier |
| +6, +7 | OPL 0xE0 (waveform) of the modulator, carrier |
| +8 | Transpose in semitones (signed), added to every note |
| +9 | OPL 0xC0 (feedback / connection) |
| +0x0A | Modulator level, as an index into the level table |
| +0x0B | Carrier level offset: carrier level = level table[+0x0A + +0x0B] |
| +0x0C | Key scaling: bits 4-5 → modulator KSL, bits 0-1 → carrier KSL |
| +0x0D | not used |
| +0x0E | Early key-off: rows before the end of a note (0 = never) |
| +0x0F | not used |

The level table maps index 0-127 to attenuation 63 (silent) … 0 (loudest), two indexes per
step. The level command (0xB0) only changes the modulator level; the carrier's level stays at
the instrument's value.

When a tune starts the driver also sets OPL register 0x01 = 0x20 (waveform select on), 0xBD =
0xC0 (deep tremolo and vibrato, melodic mode), 0x08 = 0 and 0x04 = 0x21.

### 4.6 Pitch

For a note byte *n*: index *i* = *n* + transpose + 4 (8-bit, wrapping). The octave and semitone of
*i* come from the tables at 0x0AA7 and 0x0B07 (*i* ÷ 12 and *i* mod 12 for *i* < 96). The F-number
for the semitone is the word at 0x0927 + semitone × 32. For C to F♯ it is 0x2B2…0x3CF and the OPL
block is octave − 1; for G to B the stored words have bit 15 set (0xFE05…), and the block is the
octave itself with F-number = word & 0x3FF (0x205…0x28B). If the block would be negative it is 0
and the F-number is halved.

In MIDI terms, index *i* sounds as MIDI note *i* + 12 (index 48 = C4, middle C) before the
instrument's frequency multiple. Example: Lemming1's bass is pattern note 36 with instrument
transpose −22: index 18 = F♯1.

### 4.7 Voice structure (20 bytes at 0x05AC + 20 × voice)

| Byte | What |
|---|---|
| +0 | Current note |
| +1 | Rows left |
| +2 | Instrument pointer |
| +4 | Instrument number |
| +5, +6 | OPL operator offsets: modulator, carrier |
| +7 | OPL channel |
| +8 | Last B0 register and value (re-written without the key-on bit to key off) |
| +0x0A | Order-list position |
| +0x0C | Pattern position |
| +0x0E, +0x0F | Modulator level, carrier level offset |
| +0x10 | In use: 0 no, 1 music (steps once per row), 2 effect (steps every tick) |
| +0x11 | Note length |
| +0x12 | Transpose |
| +0x13 | Slide: 0, +1 or −1 per row |

### 4.8 One tick, step by step (`0x0115`)

1. If a tune was requested and none is playing, start it (`0x0457`): read the header, point each
   voice at its first pattern with 1 row left, key off all voices, set the global registers, and
   set the row countdown to 1.
2. If an effect was requested, start it on the first free voice of 8, 7, 6, 5 (`0x051C`).
3. Count the row countdown down by 1.
4. For each voice in use: music voices only do anything on the tick where the countdown reached
   0; effect voices act every tick. Count the rows left down by 1. If any are left, apply the slide
   and the early key-off; if none, read the next events (section 4.4).
5. If the countdown is 0, reload it with the speed.

**Check against the driver.** A small model written only from this section (sections 4.2-4.8)
produced the same key-on writes (time, channel, block and F-number) as the emulated driver for 18
of the 21 tunes over their first 3,000 ticks. In the other three (Awesome, Doggie, Tim2) the
first difference is a note whose index wraps below 0, which makes the driver read past its
96-entry pitch tables (section 7.1); the emulated output is what the original plays there.

## 5. Sound effects

Effects are tiny patterns in the same format, played on voices 5-8 (AdLib) or the effect voice
(Tandy), one step per tick. In the AdLib driver most are one instrument and one note followed by
0x85. The game starts them with AH=4:

| Effect | Where `vgalemmi.exe` starts it |
|---|---|
| 1 | `0x3F7A` |
| 2 | `0x03AA`: level start, step 35 (the trapdoor opening, inferred) |
| 3 | `0x0391`: level start, step 15 ("Let's go", inferred) |
| 4 | `0x3209` |
| 5 | `0x2E5C` |
| 8 | `0x229E` |
| 10 | `0x24CE`, `0x2D0B` |
| 12 | `0x2D68`, `0x2EB0` |
| 13 | `0x30A3` |
| 16 | `0x2F9F` |
| 17 | `0x304C` |
| 18 | `0x26D3`, `0x3298` |
| any | `0x2FF5`: AL computed at run time |

Effects 6, 7, 9, 11, 14 and 15 aren't started with a fixed number anywhere, so they presumably
come from the computed call at `0x2FF5` (for example per trap type). Naming the rest needs the
gameplay code around those addresses; they are good starting points for that work.

## 6. The Tandy driver (`tandysnd.dat`)

Same INT 61h functions, same tune numbers, the same tune and pattern data in most places (the
note numbers, lengths and instrument numbers of Lemming1, for example, are byte-for-byte the
same). The player is richer, because the SN76496 has no envelopes of its own:

* **Tune table** at 0x095C: tune *n* header at the word at 0x095C + 2(*n* − 1) (absolute). Header:
  +0 word (unused, stored at 0x5630), +2 instrument table (relative to 0x095C), +4 speed, +5 not
  used, +6 three order lists (relative; 0 = voice unused). Order lists work like the AdLib ones.
* **4 voice structures** of 0x30 bytes at 0x089A: three music voices on tone channels 0-2 and one
  effect voice that takes over tone channel 2 while an effect plays. The noise channel is shared:
  an instrument whose first byte is 0x2F, or command 0x8B, turns noise on for a voice.
* **Every tick** the driver rewrites all chip registers (`0x00D8`): three periods and volumes, the
  noise control (always 0xE5, white noise at clock/1024) and the noise volume.
* **Pitch**: index = note + instrument byte +1 (signed offset) + global transpose (command 0x96) +
  7; period = word at 0x0809 + 2 × index; frequency = 3,579,545 / (32 × period). Index 0 is C2.
* **Commands**: 0xE0-0xFF note length, 0xC0-0xDF instrument (16 bytes: note offset, volume,
  attack, decay, release and arpeggio/vibrato settings), 0xB0-0xBF volume, 0xA0-0xAF arpeggio
  table (tables at 0x07BA), and 0x80-0x97 through the jump table at 0x076B: 0x80 end of pattern,
  0x81/0x82 slide up/down, 0x83 release settings, 0x84 arpeggio off, 0x85/0x86 pitch sweeps, 0x87
  sweep off, 0x88/0x89 vibrato on/off, 0x8A/0x8B (0x8C) noise off/on, 0x8D tie, 0x8E rest, 0x8F
  note offset, 0x90 stop, 0x91 jump in the order list, 0x92 effect end, 0x93/0x95 drum sounds,
  0x94 nothing, 0x96 global transpose, 0x97 set speed.
* **Effects** (table at 0x53EA) only start at the end of a row, and a lower effect number has
  priority over a higher one that is still playing.

This section is read from the code and checked only through the emulated output, not with a
separate model as the AdLib format was. The annotated listing is
[disasm/tandy_driver.lst](disasm/tandy_driver.lst).

## 7. Quirks worth knowing

### 7.1 Notes outside the pitch tables (AdLib)

The pitch index is 8-bit and unchecked. A few notes in Awesome, Doggie and Tim2 (low notes with a
large negative transpose) wrap below 0 and read the bytes after the 96-entry octave and semitone
tables, which are tune headers and driver variables. The result is a well-defined but "wrong"
pitch. It is what the original plays, and the exports reproduce it because they run the original
code. A remake that re-implements the player must read the same memory to match.

### 7.2 AdLib and Tandy are mostly in different keys

The two drivers turn the same note byte into different pitches. The AdLib driver adds 4 to the
note and its index 0 is C0; the Tandy driver adds 7 and its index 0 is C2. Each driver also has
its own instrument transposes, which often differ by whole octaves (Lemming1's instrument 1 is
+24 on AdLib and −12 on Tandy; its bass instrument is −22 on both). So where the transposes
differ only by octaves, the Tandy version sounds a minor third (3 semitones) higher in pitch
class than the AdLib version. Lemming1 is in F♯ on AdLib and in A on Tandy.

Comparing the pitch classes of the two MIDI exports, 13 of the 21 tunes come out exactly 3
semitones apart. The other 8 compare less cleanly, partly because some AdLib instruments use a
carrier frequency multiple that adds a harmonic interval, so they haven't been checked one by
one. Either way this is how the drivers were written, not an extraction error, and which key the
composer intended isn't known.

### 7.3 The Tandy noise is reset every tick

The Tandy driver writes the noise control register on every tick, and on the SN76496 that write
resets the noise shift register. So the "noise" repeats its pattern every frame, giving drums a
slightly pitched, buzzy colour on real hardware. The `.vgm` files contain those writes; the
`.wav` renderer models the reset.

### 7.4 Tandy effects wait for the end of a row

A Tandy effect request only starts when the row countdown runs out. With no tune playing the
countdown wraps through 256, so an effect can start up to about 4 seconds late. In the game a
tune is normally playing, so the delay is at most one row. The exports skip that wait.

### 7.5 The Tandy driver writes past its memory

The game allocates 22,128 bytes (0x567 paragraphs) for the driver, but the Tandy driver keeps its
global transpose at 0x5958, 744 bytes past the end. It writes it when a tune starts and on
command 0x96. What lies there in the game's memory hasn't been checked. A remake doesn't need to
copy this; an emulator-based check of the original would need that memory to be there.

### 7.6 Leftovers

`adlib.dat` holds the text of the developer jukebox ("Press - A - Awesome …", "No AdLib Card
Connected") without its code. `tandysnd.dat` has "MUSIC BY SOUND IMAGES (C) 1991" inside its
arpeggio tables.

## 8. The exports

`Original_IBM/extracted/music/` (made by `tools/extract_music.py`):

```
adlib/NN_Name.vgm    exact YM3812 data, with the loop point
adlib/NN_Name.wav    rendered with PyOPL (the DOSBox OPL emulator): intro, one loop, 8 s fade
adlib/NN_Name.mid    notes only (one track per OPL voice)
adlib/sfx/sfx_NN.vgm/.wav
tandy/...            the same for the Tandy driver (SN76496)
```

* **`.vgm`** is the most faithful: it is the driver's exact register writes with timing, and
  loops forever like the game. It plays in VGMPlay, foobar2000 (with the vgmstream or VGM input
  component), Audio Overload, or the in_vgm Winamp plug-in. The Tandy files use SN76489 settings
  for the SN76496 (noise feedback 0x0006, 16-bit shift register).
* **`.wav`** is ready to listen to anywhere. AdLib files go through PyOPL, which is the DOSBox
  OPL2 emulator, so they sound like DOSBox. Tandy files go through the simple SN76496 model in the
  tool (square waves, 2 dB volume steps, noise), so treat them as a close approximation; the
  `.vgm` played in a VGM player uses a better chip model. WAVs are normalised to −1 dBFS each.
* **`.mid`** gives the notes for study or for a remake. It is read back from the chip writes:
  each OPL voice (or Tandy voice) is a track, a key-on is a note, the pitch is taken from the
  frequency and the carrier's multiple, and the velocity from the carrier level. One MIDI tick is
  one driver tick and a beat is 4 rows, so the bar lines line up with the patterns. It has no
  instrument sounds (General MIDI program 0 on every track), and slides come out as runs of short
  notes. Tandy noise is on the drum channel as a snare.

## 9. Tools

### `tools/extract_music.py`

```
pip install unicorn PyOPL numpy
cd Original_IBM/tools
python3 extract_music.py                         # everything -> ../extracted/music
python3 extract_music.py --only adlib --tunes 6  # one tune
python3 extract_music.py --hz 59.923 --only adlib  # AdLib at EGA/CGA/Tandy speed
python3 extract_music.py --loops 2               # play the loop twice in .wav/.mid
python3 extract_music.py --no-wav                # .vgm and .mid only (no PyOPL needed)
python3 extract_music.py --dump > ../docs/adlib_tune_data.txt  # readable listing of all AdLib tune data
```

How it works:

1. Decompress the driver with `lemdat.py` and load it into an emulated 8086 (Unicorn) at offset
   0 of a segment, as the game does.
2. Call AH=2, then AH=3 with the tune (or AH=4 with the effect), then AH=0 once per tick. IN/OUT
   instructions are hooked: writes to ports 0x388/0x389 (AdLib) or 0xC0 (Tandy) are recorded
   with the tick number.
3. Before each tick, take a hash of the driver's whole 64 KB segment. The driver is
   deterministic, so the first time a hash repeats, everything from the earlier tick on repeats
   forever: that is the loop. Effects end when no voice is in use, plus one second for the
   release.
4. Write the `.vgm`, render the `.wav`, and read the notes back for the `.mid`.

The full run takes about a minute and writes about 340 MB, nearly all of it WAV.

`adlib_tune_data.txt` (made from your own copy, not in git) is the `--dump` listing: every AdLib tune's header,
order lists, patterns (notes as names like `C3` = note byte 36, before transpose) and the
instruments it uses.

### `tools/disasm.py`

Makes the annotated listings in [disasm/](disasm/) from the original files and a notes file per
listing (`*.notes`: code/data ranges, labels and comments by address). To annotate more, add lines
to a notes file and run it again; the `.lst` is always regenerated, so don't edit it by hand.

```
pip install capstone
python3 disasm.py ../docs/disasm/*.notes
```

| Notes file | Covers |
|---|---|
| `adlib_driver.notes` | All of the AdLib driver's code, its tables and variables |
| `tandy_driver.notes` | The Tandy driver: code, labels for every command, tables (comments are sparser) |
| `vgalemmi_sound.notes` | `vgalemmi.exe`: driver loading, timer calibration, the frame interrupt, tune choice, level-start sounds |

The same tool can be pointed at any other part of `vgalemmi.exe` for the gameplay work: start a
new `.notes` file with `target vgalemmi.exe` and the ranges you're studying.

## 10. Open questions

* What sets DS:1F6D (whether a retried level keeps its tune) and DS:200E (the fixed 72.8 Hz timer
  option).
* What most effects are: only effects 2 and 3 are placed, by the level-start sequence.
* The `-a` switch and the machine-type question at start-up: whether either changes the sound.
* Whether the AdLib or the Tandy key is the composer's intended one, and the 8 tunes whose keys
  didn't compare cleanly (section 7.2). A recording of the Amiga or Atari ST version could help.
