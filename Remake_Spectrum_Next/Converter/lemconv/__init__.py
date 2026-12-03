"""lemconv: turns your own copy of PC Lemmings (1991, VGA) into the files the
Spectrum Next Lemmings engine reads.

Dec 2026 using Claude Opus 5.5
"Guided" by Brett Hallen

The decompressor (lemdat.py) and the exe unpacker (pklite.py) are the ones in
Original_IBM/tools: a release build (make_dist.py) puts copies of them beside
this package; when run from the repository they're found there instead.
"""
import os
import sys

VERSION = "1.0.0"
FORMAT_VERSION = 1          # of the files written (FORMAT.md); the engine checks it

_tools = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                      "..", "..", "..", "Original_IBM", "tools")
try:
    import lemdat           # noqa: F401  (beside the package in a release build)
    import pklite           # noqa: F401
except ImportError:
    sys.path.insert(0, os.path.abspath(_tools))
