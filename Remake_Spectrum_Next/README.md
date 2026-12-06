# Lemmings for the ZX Spectrum Next

PC Lemmings (1991, VGA) on the ZX Spectrum Next, played from your own copy of the game, the way ScummVM does. Nothing from the game is in this folder or in anything built from it: each player converts their own files.

There are three parts. To play, you need only the first two.

| Folder | What it is | What you get |
| --- | --- | --- |
| [`Converter/`](Converter/) | `lemconv`, a Python converter (with a window or a command line) for Windows, macOS and Linux. It reads your PC Lemmings folder (or a .zip of it) and writes the graphics, levels, menus and music in the formats the Next reads. | A `LEMMINGS` folder holding `GFX/`, `LEVELS/` and `MUSIC/`, ready for the SD card |
| [`Engine/`](Engine/) | The game itself, written in Z80 assembly. Its rules are ported routine by routine from the original's code and checked against the original running beside it. It includes the menu, access codes, the level previews, the results screens, the music and effects, and controls for keys, joystick and mouse. | `LEMMINGS.NEX` |
| [`Viewer/`](Viewer/) | The first step of the port: a viewer for the game's graphics (levels, lemmings, terrain, objects, special pictures) and a player for its tunes and effects. It's where the Tandy music driver was first ported to the Z80 for the Next's AY chips. The engine uses that port too. It's not needed to play. | `LEMVIEW.NEX` |

## To play
1. Convert your copy of the game with `lemconv`.
2. Put the `LEMMINGS` folder at the top of the SD card, with `LEMMINGS.NEX` inside it (`/LEMMINGS/LEMMINGS.NEX`, with `GFX/`, `LEVELS/` and `MUSIC/` beside it).
3. Run `LEMMINGS.NEX` on the Next.

The converter and `LEMMINGS.NEX` are in the [latest release](https://github.com/BrettHallen/Lemmings/releases/latest), or you can build them yourself.

## Where your game files go
To play, your PC Lemmings files can be anywhere: you point the converter at them. To build and run the checks from this repository, put them in `../Original_IBM/Game_Files/`. Git ignores that folder, so the files can't be committed.

## More detail
Each folder's README has the full story:
- [Converter](Converter/README.md): getting and running `lemconv` (including on Windows 7), what it writes, and its checks against the game. [`FORMAT.md`](Converter/FORMAT.md) describes every file it writes.
- [Engine](Engine/README.md): making the SD card, building `LEMMINGS.NEX`, what was ported and how it was checked, the keys, how it works, and how its memory is laid out.
- [Viewer](Viewer/README.md): its screens and keys, why it uses the Tandy music rather than the AdLib music, and how it's built.

The tools these build on, and write-ups of the original's formats and code, are in [`../Original_IBM/`](../Original_IBM/).
