#!/usr/bin/env python3
"""Builds the converter for handing out. Neither holds any of the game.

  python3 make_dist.py          dist/lemconv.pyz: one file that runs on any
                                computer with Python 3.8 or later
                                (Windows: py lemconv.pyz; macOS/Linux:
                                python3 lemconv.pyz)
  python3 make_dist.py --exe    also dist/lemconv (lemconv.exe on Windows): a
                                program that needs no Python, for the computer
                                it's built on (needs: pip install pyinstaller).
                                .github/workflows/release.yml builds it for
                                Windows, macOS and Linux on GitHub, and for
                                Windows 7 with Python 3.8 and PyInstaller 5.x
                                (keep the code to Python 3.8: test it with
                                python3.8 dist/lemconv.pyz).
"""
import os
import shutil
import subprocess
import sys
import zipapp
from pathlib import Path

HERE = Path(__file__).resolve().parent
TOOLS = HERE.parent.parent / "Original_IBM" / "tools"
DIST = HERE / "dist"
SHARED = ("lemdat.py", "pklite.py")          # the decoders, kept in one place


def stage():
    tmp = DIST / "stage"
    shutil.rmtree(tmp, ignore_errors=True)
    shutil.copytree(HERE / "lemconv", tmp / "lemconv",
                    ignore=shutil.ignore_patterns("__pycache__", "*.pyc"))
    for n in SHARED:
        shutil.copy2(TOOLS / n, tmp / n)
    (tmp / "__main__.py").write_text("import sys\nfrom lemconv.__main__ import main\nsys.exit(main())\n")
    return tmp


def main():
    DIST.mkdir(exist_ok=True)
    tmp = stage()
    pyz = DIST / "lemconv.pyz"
    zipapp.create_archive(tmp, pyz, interpreter="/usr/bin/env python3", compressed=True)
    print(f"{pyz} ({pyz.stat().st_size} bytes)")
    if "--exe" in sys.argv:
        name = "lemconv"
        subprocess.check_call([sys.executable, "-m", "PyInstaller", "--onefile", "--noconfirm",
                               "--name", name, "--distpath", str(DIST),
                               "--workpath", str(DIST / "build"), "--specpath", str(DIST / "build"),
                               "--paths", str(tmp), "--hidden-import", "lemdat",
                               "--hidden-import", "pklite", "--hidden-import", "lemconv.gui",
                               str(tmp / "lemconv" / "__main__.py")])
        exe = DIST / (name + (".exe" if os.name == "nt" else ""))
        print(f"{exe} ({exe.stat().st_size} bytes)")
    shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    main()
