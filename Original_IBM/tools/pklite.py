#!/usr/bin/env python3
"""Unpacker for PKLITE-compressed DOS executables (as used for VGALEMMI.EXE).

VGALEMMI.EXE is packed with PKLITE 1.x (header word at 0x1C = 0x3103: "extra"
compression, large model).  The packed image starts right after the unpacker
stub (file offset 752 in VGALEMMI.EXE).  We only need the unpacked *load image*
to read data tables such as the palettes; relocations are not rebuilt.

Bitstream: 16-bit little-endian words, consumed LSB first; a new word is
fetched as soon as the previous one is used up.
  bit 0 -> literal byte; with "extra" compression it is XORed with
           (16 - bits_used_in_current_word)
  bit 1 -> copy: length from tree T1 (value 25 = escape: next byte b gives
           length b+25, b=0xFE means "segment break, skip", b=0xFF ends);
           for length != 2 the offset high byte comes from tree T2; the low
           byte is the next raw byte; copy from (output_end - offset).
The prefix trees are the ones documented by OpenTESArena's ExeUnpacker /
refkeen's depklite.
"""
import sys

def _ST(l, r): return (l, r, -1)
def _LF(v): return (0, 0, v)
T1 = [_ST(4,1),_ST(1,2),_LF(2),_LF(3),_ST(1,6),_ST(1,2),_LF(4),_ST(1,2),_LF(5),_LF(6),_ST(1,6),_ST(1,2),_LF(7),_ST(1,2),_LF(8),_LF(9),_ST(1,6),_ST(1,2),_LF(10),_ST(1,2),_LF(11),_LF(12),_ST(1,6),_ST(1,2),_LF(25),_ST(1,2),_LF(13),_LF(14),_ST(1,6),_ST(1,2),_LF(15),_ST(1,2),_LF(16),_LF(17),_ST(1,6),_ST(1,2),_LF(18),_ST(1,2),_LF(19),_LF(20),_ST(1,4),_ST(1,2),_LF(21),_LF(22),_ST(1,2),_LF(23),_LF(24)]
T2 = [_ST(2,1),_LF(0),_ST(1,12),_ST(1,4),_ST(1,2),_LF(1),_LF(2),_ST(1,4),_ST(1,2),_LF(3),_LF(4),_ST(1,2),_LF(5),_LF(6),_ST(1,18),_ST(1,8),_ST(1,4),_ST(1,2),_LF(7),_LF(8),_ST(1,2),_LF(9),_LF(10),_ST(1,4),_ST(1,2),_LF(11),_LF(12),_ST(1,2),_LF(13),_ST(1,2),_LF(14),_LF(15),_ST(1,16),_ST(1,8),_ST(1,4),_ST(1,2),_LF(16),_LF(17),_ST(1,2),_LF(18),_LF(19),_ST(1,4),_ST(1,2),_LF(20),_LF(21),_ST(1,2),_LF(22),_LF(23),_ST(1,8),_ST(1,4),_ST(1,2),_LF(24),_LF(25),_ST(1,2),_LF(26),_LF(27),_ST(1,4),_ST(1,2),_LF(28),_LF(29),_ST(1,2),_LF(30),_LF(31)]

def unpack(d: bytes, start: int = 752, extra: bool = True) -> bytes:
    p = start
    word = d[p] | d[p + 1] << 8; p += 2
    used = 0
    out = bytearray()

    def byte():
        nonlocal p
        b = d[p]; p += 1
        return b

    def bit():
        nonlocal word, used, p
        b = (word >> used) & 1
        used += 1
        if used == 16:
            used = 0
            word = d[p] | d[p + 1] << 8; p += 2
        return b

    def tree(t):
        i = 0
        while True:
            i += t[i][1] if bit() else t[i][0]
            if t[i][0] == 0 and t[i][1] == 0:
                return t[i][2]

    while True:
        if bit():
            n = tree(T1)
            if n == 25:
                e = byte()
                if e == 0xFE:
                    continue
                if e == 0xFF:
                    break
                n = e + 25
            hi = tree(T2) if n != 2 else 0
            off = byte() | hi << 8
            if off == 0 or off > len(out):
                raise ValueError("bad back-reference")
            for _ in range(n):
                out.append(out[-off])
        else:
            b = byte()
            if extra:
                b ^= (16 - used) & 0xFF
            out.append(b)
    return bytes(out)

def find_and_unpack(d: bytes) -> bytes:
    """Try plausible start offsets; return the first image that decodes cleanly."""
    for start in [752] + list(range(80, 2048)):
        for extra in (True, False):
            try:
                img = unpack(d, start, extra)
            except (ValueError, IndexError):
                continue
            if len(img) > 16384:
                return img
    raise ValueError("could not unpack")

if __name__ == "__main__":
    data = open(sys.argv[1], "rb").read()
    img = find_and_unpack(data)
    if len(sys.argv) > 2:
        open(sys.argv[2], "wb").write(img)
    print(f"unpacked {len(img)} bytes")
