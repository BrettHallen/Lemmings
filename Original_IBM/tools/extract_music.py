#!/usr/bin/env python3
"""Extract the music and sound effects from PC Lemmings (DMA Design / Psygnosis, 1991).

The music lives inside the two loadable sound drivers by Sound Images:

  adlib.dat     AdLib (Yamaha YM3812 / OPL2) driver + tunes + sound effects
  tandysnd.dat  Tandy 1000 / PCjr (TI SN76496) driver + tunes + sound effects

Both are compressed with the normal DAT compression (lemdat.py) and decompress
to one block of 8086 code and data. The game loads a driver at offset 0 of its
own segment, points INT 61h at it and then talks to it with AH = function:

  AH=0  tick: called once per timer interrupt (once per video frame)
  AH=1  detect the card (AdLib only; returns AL=1 when found)
  AH=2  stop everything
  AH=3  request tune AL (1-21); 0 = none. Starts on the next tick
  AH=4  start sound effect AL (1-18)
  AH=5  set the "tune playing" byte (AL=0 lets a new AH=3 request start)

Rather than re-implement the players, this tool runs the original driver code
on an 8086 emulator (Unicorn) exactly as the game does: AH=3 with the tune
number, then AH=0 once per tick. Every write the driver makes to the sound chip
is captured with the tick it happened in. That log is the ground truth, and
every output is made from it:

  .vgm   the exact chip writes (YM3812 or SN76489/SN76496) with the loop point,
         for VGM players (VGMPlay, foobar2000 + vgmstream, Audio Overload, ...)
  .wav   the log rendered through an OPL2 emulator (PyOPL, the DOSBox core)
         or through the SN76496 model in this file
  .mid   the notes, read back from the chip writes (one track per voice)

The loop point is found by snapshotting the driver's whole 64 KB segment at
the start of every tick: the driver is deterministic, so when a snapshot
repeats, the music repeats from that point on.

Needs:  pip install unicorn numpy PyOPL      (PyOPL only for AdLib .wav files)

Usage (from Original_IBM/tools):
  python3 extract_music.py                    # everything -> ../extracted/music
  python3 extract_music.py --only adlib --tunes 6 7
  python3 extract_music.py --dump > ../docs/adlib_song_listing.txt
  python3 extract_music.py --only adlib --hz 59.923   # AdLib at EGA/CGA speed

See docs/music_format.md for the driver and data format.
"""
import argparse, hashlib, math, os, struct, sys, wave

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lemdat

# Tune names, from the developer jukebox menu left inside adlib.dat (keys A-U
# in order). The game's own tables confirm the four special-level tunes:
# Awesome, Menace, Beast II and Beast I play on the levels drawn from
# vgaspec0-3.dat, which show those Psygnosis games.
TUNES = ["Awesome", "BeastI", "BeastII", "CanCan", "Doggie", "Lemming1",
         "Lemming2", "Lemming3", "Menace", "Mountain", "Ten Lemmings",
         "Tim1", "Tim2", "Tim3", "Tim4", "Tim5", "Tim6", "Tim7", "Tim8",
         "Tim9", "Tim10"]
NUM_SFX = 18            # AdLib table at 0x55E3 has 18 entries (AH=4 accepts 1-18)

# The game re-arms the timer from the vertical retrace, so the driver is ticked
# once per video frame (vgalemmi.exe 0x17C7, same scheme in tgalemmi/cgalemmi).
VGA_HZ = 25175000 / 800 / 449              # 70.086 Hz: VGA 320x200
TANDY_HZ = 14318180 / 912 / 262            # 59.923 Hz: Tandy 1000 / CGA / EGA 200-line
RATE = 44100
CHIP_CLOCK = 3579545

DRIVERS = {
    # name: file, chip, default ticks per second
    "adlib": ("adlib.dat", "opl2", VGA_HZ),        # as heard with the VGA version
    "tandy": ("tandysnd.dat", "sn76496", TANDY_HZ), # a Tandy 1000 runs the Tandy display
}

# ---------------------------------------------------------------- emulation

SEG = 0x1000                 # where the driver is loaded (any segment works)
RET_SEG = 0x0050             # IRET lands at 0050:0000 = linear 0x500 (a HLT)
STACK_SEG, STACK_TOP = 0x9000, 0xFFF0


class Driver:
    """Runs a Lemmings sound driver on Unicorn and logs its chip writes."""

    def __init__(self, blob, chip):
        from unicorn import Uc, UC_ARCH_X86, UC_MODE_16, UC_HOOK_INSN
        from unicorn.x86_const import UC_X86_INS_IN, UC_X86_INS_OUT
        self.chip = chip
        self.u = Uc(UC_ARCH_X86, UC_MODE_16)
        self.u.mem_map(0, 0x100000)
        self.u.mem_write(SEG * 16, blob)
        self.u.mem_write(RET_SEG * 16, b"\xf4")
        self.u.hook_add(UC_HOOK_INSN, self._in, None, 1, 0, UC_X86_INS_IN)
        self.u.hook_add(UC_HOOK_INSN, self._out, None, 1, 0, UC_X86_INS_OUT)
        self.latch = 0
        self.writes = []          # (reg, value) for OPL2; (value,) for SN76496

    def _in(self, uc, port, size, ud):
        return 0                  # OPL status reads are only delays here

    def _out(self, uc, port, size, val, ud):
        if self.chip == "opl2":
            if port == 0x388:
                self.latch = val & 0xFF
            elif port == 0x389:
                self.writes.append((self.latch, val & 0xFF))
        elif port == 0xC0:        # Tandy/PCjr SN76496
            self.writes.append((val & 0xFF,))
        # port 0x61 (Tandy sound multiplexer) needs nothing here

    def call(self, ah, al=0):
        """INT 61h with AH/AL, as the game does it. Returns AL."""
        from unicorn.x86_const import (UC_X86_REG_AX, UC_X86_REG_CS, UC_X86_REG_DS,
                                       UC_X86_REG_ES, UC_X86_REG_SS, UC_X86_REG_SP)
        u = self.u
        sp = STACK_TOP - 6
        u.mem_write(STACK_SEG * 16 + sp, struct.pack("<HHH", 0, RET_SEG, 0x0202))
        u.reg_write(UC_X86_REG_SS, STACK_SEG)
        u.reg_write(UC_X86_REG_SP, sp)
        u.reg_write(UC_X86_REG_CS, SEG)
        u.reg_write(UC_X86_REG_DS, 0x9A9)   # the game's DS; the driver sets its own
        u.reg_write(UC_X86_REG_ES, 0x9A9)
        u.reg_write(UC_X86_REG_AX, (ah << 8) | al)
        u.emu_start(SEG * 16, RET_SEG * 16, count=5_000_000)
        return u.reg_read(UC_X86_REG_AX) & 0xFF

    def state(self):
        return hashlib.sha1(bytes(self.u.mem_read(SEG * 16, 0x10000))).digest()


def silent_state(drv):
    """True when the driver has no voice left playing.

    AdLib: every channel's active flag (+0x10) is clear.
    Tandy: the three music channels' active flags (+0x2D) are clear and no
    effect owns voice 3 (byte 0x4D, cleared by the effect's end command)."""
    m = drv.u.mem_read(SEG * 16, 0x1000)
    if drv.chip == "opl2":
        return all(m[0x5AC + 0x14 * i + 0x10] == 0 for i in range(9))
    return m[0x4D] == 0 and all(m[c + 0x2D] == 0 for c in (0x89A, 0x8CA, 0x8FA))


def effect_started(drv):
    """True once an effect owns a voice. The Tandy driver only starts a queued
    effect at the end of a row (byte 0x7A0 counts down the ticks), so with no
    tune playing it can wait up to 255 ticks before it starts."""
    m = drv.u.mem_read(SEG * 16, 0x1000)
    if drv.chip == "opl2":
        return any(m[0x5AC + 0x14 * i + 0x10] for i in range(9))
    return m[0x4D] != 0


def record(blob, chip, start, max_ticks, tail=0, effect=False):
    """Run one tune or effect. start(drv) makes the INT 61h request.

    Returns (ticks, loop_start, loop_end). ticks[0] holds the writes made by
    the request itself, ticks[1:] one list of writes per AH=0 tick.
    If the music loops, ticks[loop_start:loop_end] is the loop and
    loop_end == len(ticks). If it stops (an effect, or tune command 0x83),
    loop_start is None and `tail` more ticks are kept for the release.
    With effect=True, the ticks before the effect starts are folded into
    ticks[0] so the recording starts with the sound.
    """
    drv = Driver(blob, chip)
    drv.call(2)                       # reset, as the game does after loading
    drv.writes = []
    start(drv)
    ticks = [drv.writes]
    if effect:
        for _ in range(300):
            if effect_started(drv):
                break
            drv.writes = []
            drv.call(0)
            ticks[0] += drv.writes
    seen = {}
    stop_at = None
    for t in range(max_ticks):
        if stop_at is None:
            if t > 0 and silent_state(drv):
                stop_at = t + tail
            else:
                h = drv.state()
                if h in seen:
                    return ticks, seen[h] + 1, len(ticks)
                seen[h] = t
        if stop_at is not None and t >= stop_at:
            break
        drv.writes = []
        drv.call(0)
        ticks.append(drv.writes)
    return ticks, None, None


# ---------------------------------------------------------------- VGM

def gd3(title, system, notes=""):
    fields = [title, "", "Lemmings", "", system, "",
              "Tony Williams (Sound Images)", "", "1991",
              "extract_music.py (driver run on an 8086 emulator)", notes]
    body = b"".join(f.encode("utf-16-le") + b"\0\0" for f in fields)
    return b"Gd3 " + struct.pack("<II", 0x100, len(body)) + body


def write_vgm(path, chip, ticks, loop_start, loop_end, hz, title, system):
    out = bytearray()
    samples = 0
    frac = 0.0
    loop_off = loop_samples = 0
    per_tick = RATE / hz

    def wait(n):
        while n > 0:
            k = min(n, 65535)
            out.extend(b"\x61" + struct.pack("<H", k))
            n -= k

    for i, w in enumerate(ticks):
        if loop_start is not None and i == loop_start:
            loop_off = len(out)
            loop_samples = samples
        for x in w:
            if chip == "opl2":
                out.extend(bytes((0x5A, x[0], x[1])))
            else:
                out.extend(bytes((0x50, x[0])))
        if i == 0:
            continue                  # the request call happens before tick 1
        frac += per_tick
        n = int(frac)
        frac -= n
        wait(n)
        samples += n
    out.append(0x66)
    hdr = bytearray(0x100)
    hdr[0:4] = b"Vgm "
    struct.pack_into("<I", hdr, 0x08, 0x151)
    struct.pack_into("<I", hdr, 0x18, samples)
    if loop_start is not None:
        struct.pack_into("<I", hdr, 0x1C, 0x100 + loop_off - 0x1C)
        struct.pack_into("<I", hdr, 0x20, samples - loop_samples)
    struct.pack_into("<I", hdr, 0x34, 0x100 - 0x34)
    if chip == "opl2":
        struct.pack_into("<I", hdr, 0x50, CHIP_CLOCK)
    else:
        struct.pack_into("<I", hdr, 0x0C, CHIP_CLOCK)
        struct.pack_into("<H", hdr, 0x28, 0x0006)   # SN76496 noise feedback
        hdr[0x2A] = 16                              # shift register width
    tag = gd3(title, system)
    struct.pack_into("<I", hdr, 0x14, 0x100 + len(out) - 0x14)
    struct.pack_into("<I", hdr, 0x04, 0x100 + len(out) + len(tag) - 4)
    with open(path, "wb") as f:
        f.write(hdr + out + tag)


# ---------------------------------------------------------------- playback order

def playlist(ticks, loop_start, loop_end, hz, loops=2, fade=8.0):
    """Tick indices to render: intro, then the loop `loops` times, with a fade.

    Returns (indices, fade_ticks)."""
    if loop_start is None:
        return list(range(len(ticks))), 0
    idx = list(range(loop_end)) + list(range(loop_start, loop_end)) * (loops - 1)
    fade_ticks = min(int(fade * hz), loop_end - loop_start)
    idx += list(range(loop_start, loop_start + fade_ticks))
    return idx, fade_ticks


def apply_fade(pcm, fade_samples):
    if fade_samples <= 0:
        return pcm
    import numpy as np
    n = min(fade_samples, len(pcm))
    pcm = pcm.astype(np.float64)
    pcm[-n:] *= np.linspace(1.0, 0.0, n)
    return pcm


def save_wav(path, pcm):
    """16-bit mono, normalised so the loudest sample is at -1 dBFS."""
    import numpy as np
    peak = float(np.abs(pcm).max()) if len(pcm) else 0.0
    if peak > 0:
        pcm = pcm * (29205.0 / peak)
    pcm = np.clip(np.round(pcm), -32768, 32767).astype("<i2")
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(pcm.tobytes())


def render_opl(ticks, order, hz, fade_ticks):
    import numpy as np
    import pyopl
    opl = pyopl.opl(RATE, 2, 1)
    opl.writeReg(0x01, 0x20)          # let the driver choose waveforms (it sets this too)
    chunks = []
    frac = 0.0
    for k, i in enumerate(order):
        if i is not None:
            for reg, val in ticks[i]:
                opl.writeReg(reg, val)
        if k == 0:
            continue
        frac += RATE / hz
        n = int(frac)
        frac -= n
        while n:
            k = min(n, 512)               # PyOPL renders at most 512 samples a call
            buf = bytearray(k * 2)
            opl.getSamples(buf)
            chunks.append(np.frombuffer(bytes(buf), "<i2"))
            n -= k
    pcm = np.concatenate(chunks).astype(np.float64) * 2.0   # OPL output is quiet
    return apply_fade(pcm, int(fade_ticks * RATE / hz))


class SN76496:
    """Small model of the TI SN76496 in the Tandy 1000: 3 square tones + noise.

    Clock 3.579545 MHz, divided by 16 per counter step. Volumes are 2 dB per
    step, 15 = off. Noise: 16-bit LFSR, taps 0x0006 (white) as in SN76496."""
    VOL = [10 ** (-2 * i / 20) for i in range(15)] + [0.0]

    def __init__(self):
        self.period = [0, 0, 0, 0]
        self.vol = [15, 15, 15, 15]
        self.noise_ctl = 0
        self.latch = 0
        self.phase = [0.0, 0.0, 0.0]
        self.out = [1, 1, 1]
        self.lfsr = 0x8000
        self.ncount = 0.0
        self.nout = 0

    def write(self, b):
        if b & 0x80:
            self.latch = (b >> 4) & 7
            ch, typ = self.latch >> 1, self.latch & 1
            if typ:
                self.vol[ch] = b & 0x0F
            elif ch == 3:
                self.noise_ctl = b & 7
                self.lfsr = 0x8000
            else:
                self.period[ch] = (self.period[ch] & 0x3F0) | (b & 0x0F)
        else:
            ch, typ = self.latch >> 1, self.latch & 1
            if typ:
                self.vol[ch] = b & 0x0F
            elif ch < 3:
                self.period[ch] = (self.period[ch] & 0x0F) | ((b & 0x3F) << 4)

    def render(self, n):
        import numpy as np
        os_ = 4                                 # tones are made at 4x the rate, then averaged
        step = CHIP_CLOCK / 16 / RATE / os_     # counter steps per oversampled point
        tones = np.zeros(n * os_)
        for ch in range(3):
            v = self.VOL[self.vol[ch]]
            p = self.period[ch] or 0x400
            # the output flips every p steps; p <= 1 gives a constant level
            if p <= 1:
                tones += v * 0.5
                continue
            t = self.phase[ch] + step * np.arange(1, n * os_ + 1)
            flips = np.floor(t / p).astype(np.int64)
            if v:
                tones += v * np.where(flips % 2 == 0, self.out[ch], -self.out[ch])
            total = self.phase[ch] + step * n * os_
            nf = int(total // p)
            if nf % 2:
                self.out[ch] = -self.out[ch]
            self.phase[ch] = total - nf * p
        mix = tones.reshape(n, os_).mean(axis=1)
        step *= os_
        # noise
        v = self.VOL[self.vol[3]]
        rate = self.noise_ctl & 3
        np_ = (0x10, 0x20, 0x40)[rate] if rate < 3 else (self.period[2] or 0x400)
        shift_every = np_ * 2               # LFSR shifts on every second flip
        white = self.noise_ctl & 4
        c = self.ncount
        if not v:                            # silent: keep the counter, skip the work
            self.ncount = (c + step * n) % shift_every
            return mix
        nz = np.empty(n)
        for i in range(n):
            c += step
            while c >= shift_every:
                c -= shift_every
                if white:                    # VGM-style SN76496: taps 0x0006
                    fb = bin(self.lfsr & 0x0006).count("1") & 1
                else:
                    fb = self.lfsr & 1
                self.nout = self.lfsr & 1
                self.lfsr = (self.lfsr >> 1) | (fb << 15)
            nz[i] = 1.0 if self.nout else -1.0
        self.ncount = c
        mix += v * nz
        return mix


def render_sn(ticks, order, hz, fade_ticks):
    import numpy as np
    chip = SN76496()
    chunks = []
    frac = 0.0
    for k, i in enumerate(order):
        if i is not None:
            for (b,) in ticks[i]:
                chip.write(b)
        if k == 0:
            continue
        frac += RATE / hz
        n = int(frac)
        frac -= n
        if n:
            chunks.append(chip.render(n))
    pcm = np.concatenate(chunks) * 6000.0
    return apply_fade(pcm, int(fade_ticks * RATE / hz))


# ---------------------------------------------------------------- MIDI

def vlq(n):
    b = [n & 0x7F]
    n >>= 7
    while n:
        b.append(0x80 | (n & 0x7F))
        n >>= 7
    return bytes(reversed(b))


def midi_note(freq):
    return int(round(69 + 12 * math.log2(freq / 440.0)))


OPL_CAR = [3, 4, 5, 11, 12, 13, 19, 20, 21]    # carrier operator offset per channel
OPL_MULT = [0.5, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 10, 12, 12, 15, 15]


def opl_notes(ticks, order):
    """[(tick, channel, 'on'/'off', note, velocity)] from an OPL2 write log."""
    regs = [0] * 256
    playing = [None] * 9
    events = []
    for k, i in enumerate(order):
        if i is None:
            continue
        for reg, val in ticks[i]:
            regs[reg] = val
        for ch in range(9):
            b0 = regs[0xB0 + ch]
            on = bool(b0 & 0x20)
            fnum = regs[0xA0 + ch] | ((b0 & 3) << 8)
            block = (b0 >> 2) & 7
            if on and fnum:
                mult = OPL_MULT[regs[0x20 + OPL_CAR[ch]] & 15]   # carrier's frequency multiple
                note = midi_note(fnum * 49716 / 2 ** (20 - block) * mult)
                if not 0 <= note < 128:
                    note = None
                tl = regs[0x40 + OPL_CAR[ch]] & 0x3F
                vel = max(1, min(127, int(127 * 10 ** (-0.75 * tl / 40))))
            else:
                note = None
            # a key-off then key-on inside one tick shows up as a write pair;
            # catch it by looking for a key-off write to this channel
            retrig = any(r == 0xB0 + ch and not (v & 0x20) for r, v in ticks[i])
            if playing[ch] is not None and (note != playing[ch] or retrig):
                events.append((k, ch, "off", playing[ch], 0))
                playing[ch] = None
            if note is not None and playing[ch] is None:
                events.append((k, ch, "on", note, vel))
                playing[ch] = note
    end = len(order)
    for ch in range(9):
        if playing[ch] is not None:
            events.append((end, ch, "off", playing[ch], 0))
    return events


def sn_notes(ticks, order):
    """Notes from an SN76496 log: tone channels 0-2 and noise (as drum ch 10)."""
    chip = SN76496()
    playing = [None] * 4
    events = []
    for k, i in enumerate(order):
        if i is None:
            continue
        for (b,) in ticks[i]:
            chip.write(b)
        for ch in range(4):
            v = chip.vol[ch]
            if ch < 3:
                p = chip.period[ch]
                note = midi_note(CHIP_CLOCK / (32 * p)) if v < 15 and p > 1 else None
                if note is not None and not 0 <= note < 128:
                    note = None
            else:
                note = 38 if v < 15 else None
            vel = max(1, min(127, int(127 * 10 ** (-2 * v / 40))))
            if playing[ch] is not None and note != playing[ch]:
                events.append((k, ch, "off", playing[ch], 0))
                playing[ch] = None
            if note is not None and playing[ch] is None:
                events.append((k, ch, "on", note, vel))
                playing[ch] = note
    for ch in range(4):
        if playing[ch] is not None:
            events.append((len(order), ch, "off", playing[ch], 0))
    return events


def write_midi(path, events, speed, hz, title, nvoices, drum_voice=None):
    """Type-1 MIDI. One MIDI tick = one driver tick; a beat = 4 rows."""
    ppq = speed * 4
    tempo = int(round(ppq * 1_000_000 / hz))
    tracks = []
    meta = bytearray()
    meta += b"\x00\xff\x03" + vlq(len(title)) + title.encode("latin-1")
    meta += b"\x00\xff\x51\x03" + tempo.to_bytes(3, "big")
    meta += b"\x00\xff\x2f\x00"
    tracks.append(bytes(meta))
    for v in range(nvoices):
        mch = 9 if v == drum_voice else (v if v < 9 else v + 1)
        evs = sorted((e for e in events if e[1] == v), key=lambda e: (e[0], e[2] == "on"))
        if not evs:
            continue
        tr = bytearray()
        name = f"Voice {v + 1}"
        tr += b"\x00\xff\x03" + vlq(len(name)) + name.encode()
        last = 0
        for t, _, kind, note, vel in evs:
            tr += vlq(t - last)
            last = t
            tr += bytes(((0x90 if kind == "on" else 0x80) | mch, note, vel if kind == "on" else 0))
        tr += b"\x00\xff\x2f\x00"
        tracks.append(bytes(tr))
    with open(path, "wb") as f:
        f.write(b"MThd" + struct.pack(">IHHH", 6, 1, len(tracks), ppq))
        for tr in tracks:
            f.write(b"MTrk" + struct.pack(">I", len(tr)) + tr)


# ---------------------------------------------------------------- song speed

def song_speed(blob, driver, tune):
    """Ticks per row from the tune header (used only for the MIDI tempo)."""
    if driver == "adlib":
        hdr = struct.unpack_from("<H", blob, 0xB6C + 2 * tune)[0]
        return blob[hdr + 4]
    hdr = struct.unpack_from("<H", blob, 0x95C + 2 * (tune - 1))[0]
    return blob[hdr + 4]


# ---------------------------------------------------------------- AdLib listing

ADLIB_BASE = 0xB6E
ADLIB_CMDS = {0x80: "end of pattern", 0x81: "rest", 0x82: "tie (hold note)",
              0x83: "stop tune", 0x84: "transpose", 0x85: "voice off",
              0x86: "slide up", 0x87: "slide down"}
NOTE_NAMES = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]


def adlib_dump(blob, out=sys.stdout):
    w = lambda o: struct.unpack_from("<H", blob, o)[0]
    p = lambda *a: print(*a, file=out)
    p("AdLib driver (adlib.dat, decompressed) song data listing")
    p("Offsets are absolute offsets in the decompressed driver; the offsets stored inside the tune data are relative to 0x%04X." % ADLIB_BASE)
    for n in range(1, 22):
        h = w(0xB6C + 2 * n)
        ins = w(h + 2) + ADLIB_BASE
        speed, nch = blob[h + 4], blob[h + 5]
        p()
        p("=" * 78)
        p(f"Tune {n}: {TUNES[n-1]}   header 0x{h:04X}  word0=0x{w(h):04X}  "
          f"instruments 0x{ins:04X}  speed {speed} ticks/row  {nch} voices")
        used_ins = set()
        for c in range(nch):
            ol = w(h + 6 + 2 * c) + ADLIB_BASE
            p(f"  voice {c}: order list 0x{ol:04X}")
            q = ol
            pats = []
            while True:
                e = w(q)
                if e == 0:
                    p(f"    0x{q:04X}: 0000 -> loop to 0x{w(q+2)+ADLIB_BASE:04X}")
                    break
                pats.append(e + ADLIB_BASE)
                p(f"    0x{q:04X}: pattern 0x{e+ADLIB_BASE:04X}")
                q += 2
            for pat in dict.fromkeys(pats):
                p(f"    pattern 0x{pat:04X}:")
                q = pat
                line = []
                while True:
                    b = blob[q]
                    q += 1
                    if b < 0x80:
                        line.append(f"{NOTE_NAMES[b % 12]}{b // 12}")
                    elif b in ADLIB_CMDS:
                        if b == 0x84:
                            line.append(f"TRN {blob[q]:+d}" if blob[q] < 128 else f"TRN {blob[q]-256:+d}")
                            q += 1
                        else:
                            line.append({0x81: "---", 0x82: "===", 0x80: "END", 0x83: "STOP",
                                         0x85: "OFF", 0x86: "SLU", 0x87: "SLD"}[b])
                    elif 0xB0 <= b < 0xC0:
                        line.append(f"VOL {blob[q]}")
                        q += 1
                    elif 0xC0 <= b < 0xE0:
                        line.append(f"INS {b - 0xC0}")
                        used_ins.add(b - 0xC0)
                    elif b >= 0xE0:
                        line.append(f"LEN {b - 0xDF}")
                    else:
                        line.append(f"?{b:02X}")
                    if b in (0x80, 0x83):
                        break
                for i in range(0, len(line), 12):
                    p("      " + " ".join(f"{x:7s}" for x in line[i:i + 12]))
        p("  instruments (16 bytes: modAD carAD modSR carSR mod20 car20 modWave carWave "
          "transpose C0 modLevel carLevelOfs KSL - gate -)")
        for i in sorted(used_ins):
            o = ins + (i - 1) * 16
            p(f"    {i:2d} @0x{o:04X}: " + " ".join(f"{x:02X}" for x in blob[o:o + 16]))


# ---------------------------------------------------------------- main

def safe(name):
    return name.replace(" ", "_")


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--game", default=os.path.join(here, "..", "Game_Files"))
    ap.add_argument("--out", default=os.path.join(here, "..", "extracted", "music"))
    ap.add_argument("--only", choices=list(DRIVERS))
    ap.add_argument("--tunes", type=int, nargs="*", help="tune numbers 1-21 (default all)")
    ap.add_argument("--no-sfx", action="store_true")
    ap.add_argument("--no-wav", action="store_true")
    ap.add_argument("--hz", type=float,
                    help="ticks per second (default: AdLib %.3f = VGA refresh, "
                         "Tandy %.3f = Tandy/CGA refresh)" % (VGA_HZ, TANDY_HZ))
    ap.add_argument("--loops", type=int, default=1, help="times the loop plays in .wav/.mid "
                    "before an 8-second fade (default 1)")
    ap.add_argument("--dump", action="store_true", help="print the AdLib song data listing and exit")
    a = ap.parse_args()

    if a.dump:
        blob = lemdat.load(os.path.join(a.game, "adlib.dat"))[0]
        adlib_dump(blob)
        return

    tunes = a.tunes or list(range(1, 22))
    for drv_name, (fname, chip, default_hz) in DRIVERS.items():
        if a.only and a.only != drv_name:
            continue
        hz = a.hz or default_hz
        blob = lemdat.load(os.path.join(a.game, fname))[0]
        odir = os.path.join(a.out, drv_name)
        os.makedirs(odir, exist_ok=True)
        system = "IBM PC, AdLib" if chip == "opl2" else "Tandy 1000 / PCjr"
        jobs = [("tune", n) for n in tunes]
        if not a.no_sfx:
            jobs += [("sfx", n) for n in range(1, NUM_SFX + 1)]
        for kind, n in jobs:
            if kind == "tune":
                title = TUNES[n - 1]
                base = f"{n:02d}_{safe(title)}"
                start = lambda d, n=n: d.call(3, n)
                maxt = int(hz * 600)
            else:
                title = f"Sound effect {n}"
                base = os.path.join("sfx", f"sfx_{n:02d}")
                os.makedirs(os.path.join(odir, "sfx"), exist_ok=True)
                start = lambda d, n=n: d.call(4, n)
                maxt = int(hz * 20)
            ticks, ls, le = record(blob, chip, start, maxt, tail=int(hz), effect=kind == "sfx")
            path = os.path.join(odir, base)
            write_vgm(path + ".vgm", chip, ticks, ls, le, hz, f"{title}", system)
            order, fade = playlist(ticks, ls, le, hz, loops=a.loops)
            if kind == "tune":
                if chip == "opl2":
                    ev, nv, drum = opl_notes(ticks, order), 9, None
                else:
                    ev, nv, drum = sn_notes(ticks, order), 4, 3
                write_midi(path + ".mid", ev, song_speed(blob, drv_name, n), hz, title, nv, drum)
            if not a.no_wav:
                pcm = (render_opl if chip == "opl2" else render_sn)(ticks, order, hz, fade)
                save_wav(path + ".wav", pcm)
            if ls is not None:
                info = f"intro {(ls - 1) / hz:6.1f}s  loop {(le - ls) / hz:6.1f}s"
            else:
                info = f"ends after {(len(ticks) - 1) / hz:6.1f}s"
            print(f"{drv_name:5s} {base:22s} {info}")


if __name__ == "__main__":
    main()
