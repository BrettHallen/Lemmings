"""Finding and reading the user's game files: a folder or a .zip, with the
file names in any case (DOS names are upper case, copies on Linux or macOS are
often lower case), and the game possibly a folder or two further in."""
import os
import zipfile
import zlib

# what the converter reads: the VGA/EGA game's own files (docs: game_files.md)
REQUIRED = (["vgalemmi.exe", "main.dat", "oddtable.dat"]
            + [f"ground{n}o.dat" for n in range(5)]
            + [f"vgagr{n}.dat" for n in range(5)]
            + [f"vgaspec{n}.dat" for n in range(4)]
            + [f"level{n:03d}.dat" for n in range(10)])
OPTIONAL = ["tandysnd.dat"]          # the music; without it there's no DRIVER.BIN

MARKER = "vgalemmi.exe"
MAX_DEPTH = 4


class SourceError(Exception):
    pass


class GameSource:
    """read(name) gives a game file's bytes, whatever the case of its name"""

    def __init__(self, path):
        self.path = os.path.abspath(path)
        self._zip = None
        self.files = {}              # lower-case name -> real path (or name in the zip)
        if os.path.isdir(self.path):
            self._find_in_folder()
        elif os.path.isfile(self.path) and zipfile.is_zipfile(self.path):
            self._find_in_zip()
        elif os.path.isfile(self.path):
            # a file inside the game's folder (e.g. VGALEMMI.EXE itself)
            self.path = os.path.dirname(self.path)
            self._find_in_folder()
        else:
            raise SourceError(f"{path}: no such folder or file")
        missing = [n for n in REQUIRED if n not in self.files]
        if missing:
            raise SourceError(
                f"{self.where}: this isn't a complete copy of PC Lemmings (VGA). Missing: "
                + ", ".join(n.upper() for n in missing))
        self.missing_optional = [n for n in OPTIONAL if n not in self.files]

    # ------------------------------------------------------------------ finding

    def _find_in_folder(self):
        for root, dirs, names in os.walk(self.path):
            depth = os.path.relpath(root, self.path).count(os.sep) + (root != self.path)
            if depth >= MAX_DEPTH:
                dirs[:] = []
            dirs.sort()
            low = {n.lower(): n for n in names}
            if MARKER in low:
                self.where = root
                self.files = {k: os.path.join(root, v) for k, v in low.items()}
                return
        raise SourceError(f"{self.path}: no VGALEMMI.EXE here or in the folders inside it, "
                          "so no PC Lemmings (VGA) to convert")

    def _find_in_zip(self):
        self._zip = zipfile.ZipFile(self.path)
        names = [n for n in self._zip.namelist() if not n.endswith("/")]
        hits = sorted((n for n in names if n.lower().rsplit("/", 1)[-1] == MARKER),
                      key=lambda n: n.count("/"))
        if not hits:
            raise SourceError(f"{self.path}: no VGALEMMI.EXE in this zip, so no PC Lemmings (VGA)")
        folder = hits[0][:len(hits[0]) - len(MARKER)]
        self.where = f"{self.path}:{folder or '/'}"
        for n in names:
            if n.startswith(folder) and "/" not in n[len(folder):]:
                self.files[n[len(folder):].lower()] = n

    # ------------------------------------------------------------------ reading

    def has(self, name):
        return name.lower() in self.files

    def read(self, name):
        real = self.files.get(name.lower())
        if real is None:
            raise SourceError(f"{name.upper()} is missing from {self.where}")
        if self._zip:
            return self._zip.read(real)
        with open(real, "rb") as f:
            return f.read()

    def inventory(self):
        """(NAME, size, CRC-32) of each file the converter reads, for LEMCONV.TXT"""
        out = []
        for n in REQUIRED + OPTIONAL:
            if self.has(n):
                b = self.read(n)
                out.append((n.upper(), len(b), zlib.crc32(b) & 0xFFFFFFFF))
        return out
