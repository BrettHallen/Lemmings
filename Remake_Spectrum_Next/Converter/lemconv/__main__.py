"""lemconv: python3 -m lemconv GAME [OUT] [--preview DIR], or with nothing
after it, the window (if this Python has Tk)."""
import argparse
import os
import sys

if __package__ in (None, ""):                   # run as a script (PyInstaller)
    sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    __package__ = "lemconv"

from lemconv import VERSION                      # noqa: E402
from lemconv.convert import convert              # noqa: E402
from lemconv.source import SourceError           # noqa: E402
from lemconv.pcformats import FormatError        # noqa: E402

DEFAULT_OUT = "LEMMINGS"


def main(argv=None):
    argv = sys.argv[1:] if argv is None else argv
    if not argv or argv == ["--gui"]:
        try:
            from lemconv import gui
        except ImportError:
            gui = None
        if gui and gui.available():
            return gui.run()
        if argv:
            print("No window here (this Python has no Tk): use the command line, see --help",
                  file=sys.stderr)
            return 2
        argv = ["--help"]
    ap = argparse.ArgumentParser(
        prog="lemconv",
        description="Turn your own copy of PC Lemmings (1991, VGA) into the files the ZX Spectrum "
                    "Next Lemmings engine reads. Your game files are only read, never changed.")
    ap.add_argument("game", help="the folder with your PC Lemmings in it (VGALEMMI.EXE, MAIN.DAT, ...), "
                                 "or a .zip of it")
    ap.add_argument("out", nargs="?", default=DEFAULT_OUT,
                    help=f"the folder to write the Next's files into (default: {DEFAULT_OUT}); "
                         "copy it to the top of your SD card and put LEMMINGS.NEX in it")
    ap.add_argument("--preview", metavar="DIR",
                    help="also write a PNG of every level, at its full width, into DIR")
    ap.add_argument("--gui", action="store_true", help="open the window instead")
    ap.add_argument("--version", action="version", version=f"lemconv {VERSION}")
    a = ap.parse_args(argv)
    if a.gui:
        from lemconv import gui
        return gui.run(a.game, a.out)
    try:
        convert(a.game, a.out, a.preview)
    except (SourceError, FormatError, OSError) as e:
        print(f"lemconv: {e}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
