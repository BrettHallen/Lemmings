"""The window: choose your game and where the Next's files go, then Convert.
Plain Tk, which comes with Python on Windows and macOS (on Linux it may be a
package of its own, e.g. python3-tk)."""
import os
import queue
import threading

from . import VERSION
from .convert import convert
from .source import SourceError
from .pcformats import FormatError

try:
    import tkinter as tk
    from tkinter import filedialog, ttk
except ImportError:                     # no Tk in this Python
    tk = None


def available():
    if tk is None:
        return False
    try:
        r = tk.Tk()
        r.destroy()
        return True
    except tk.TclError:                 # no display
        return False


def run(game="", out=""):
    root = tk.Tk()
    root.title(f"Lemmings for the Spectrum Next: file converter {VERSION}")
    root.minsize(560, 360)
    msgs = queue.Queue()
    game_v = tk.StringVar(value=game)
    out_v = tk.StringVar(value=out)
    prev_v = tk.BooleanVar(value=False)

    frm = ttk.Frame(root, padding=12)
    frm.grid(sticky="nsew")
    root.columnconfigure(0, weight=1)
    root.rowconfigure(0, weight=1)
    frm.columnconfigure(1, weight=1)

    intro = ("Point this at your own copy of PC Lemmings (the folder with VGALEMMI.EXE in it, or a "
             ".zip of it). It writes the files the Next reads into the folder you choose: copy that "
             "folder to the top of your SD card and put LEMMINGS.NEX in it. Your game files are "
             "only read.")
    ttk.Label(frm, text=intro, wraplength=520, justify="left").grid(row=0, column=0, columnspan=3,
                                                                   sticky="w", pady=(0, 10))

    def pick_game():
        d = filedialog.askdirectory(title="Your PC Lemmings folder")
        if d:
            game_v.set(d)
            if not out_v.get():
                out_v.set(os.path.join(os.path.dirname(d), "LEMMINGS"))

    def pick_zip():
        f = filedialog.askopenfilename(title="A .zip of PC Lemmings",
                                       filetypes=[("Zip files", "*.zip"), ("All files", "*")])
        if f:
            game_v.set(f)
            if not out_v.get():
                out_v.set(os.path.join(os.path.dirname(f), "LEMMINGS"))

    def pick_out():
        d = filedialog.askdirectory(title="Where the Next's files go (e.g. your SD card)")
        if d:
            out_v.set(d if os.path.basename(d).upper() == "LEMMINGS" else os.path.join(d, "LEMMINGS"))

    ttk.Label(frm, text="PC Lemmings:").grid(row=1, column=0, sticky="w")
    ttk.Entry(frm, textvariable=game_v).grid(row=1, column=1, sticky="ew", padx=6)
    gb = ttk.Frame(frm)
    gb.grid(row=1, column=2)
    ttk.Button(gb, text="Folder…", command=pick_game).pack(side="left")
    ttk.Button(gb, text="Zip…", command=pick_zip).pack(side="left")
    ttk.Label(frm, text="Write to:").grid(row=2, column=0, sticky="w", pady=6)
    ttk.Entry(frm, textvariable=out_v).grid(row=2, column=1, sticky="ew", padx=6)
    ttk.Button(frm, text="Choose…", command=pick_out).grid(row=2, column=2, sticky="w")
    ttk.Checkbutton(frm, text="Also make a picture of every level (in a PREVIEW folder beside it)",
                    variable=prev_v).grid(row=3, column=0, columnspan=3, sticky="w")

    bar = ttk.Progressbar(frm, maximum=1.0)
    bar.grid(row=4, column=0, columnspan=3, sticky="ew", pady=8)
    log = tk.Text(frm, height=10, width=70, state="disabled", wrap="word")
    log.grid(row=5, column=0, columnspan=3, sticky="nsew")
    frm.rowconfigure(5, weight=1)
    go = ttk.Button(frm, text="Convert")
    go.grid(row=6, column=2, sticky="e", pady=(8, 0))

    def say(text):
        log.configure(state="normal")
        log.insert("end", text + "\n")
        log.see("end")
        log.configure(state="disabled")

    def work(g, o, p):
        try:
            convert(g, o, p, log=lambda s: msgs.put(("log", s)),
                    progress=lambda d, n: msgs.put(("bar", d / n)))
            msgs.put(("done", "Finished. Copy the folder to the top of your SD card and put LEMMINGS.NEX in it."))
        except (SourceError, FormatError, OSError) as e:
            msgs.put(("done", f"Stopped: {e}"))
        except Exception as e:          # say so rather than vanish
            msgs.put(("done", f"Stopped by an error in the converter: {e!r}"))

    def start():
        g, o = game_v.get().strip(), out_v.get().strip()
        if not g or not o:
            say("Choose your PC Lemmings and where to write the files first.")
            return
        p = os.path.join(os.path.dirname(os.path.abspath(o)), "PREVIEW") if prev_v.get() else None
        go.configure(state="disabled")
        bar["value"] = 0
        threading.Thread(target=work, args=(g, o, p), daemon=True).start()

    def poll():
        try:
            while True:
                kind, v = msgs.get_nowait()
                if kind == "log":
                    say(v)
                elif kind == "bar":
                    bar["value"] = v
                else:
                    say(v)
                    go.configure(state="normal")
        except queue.Empty:
            pass
        root.after(100, poll)

    go.configure(command=start)
    poll()
    root.mainloop()
    return 0
