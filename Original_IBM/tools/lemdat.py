#!/usr/bin/env python3
"""Decompressor for the compressed .DAT container used by PC Lemmings (DMA Design, 1991).

A compressed .DAT file is a list of sections, each with a 10-byte header:

  +0  u8      number of valid bits in the LAST byte of the compressed data
              (the bitstream is read backwards, so that byte is read first)
  +1  u8      checksum: XOR of every compressed data byte
  +2  u32 BE  decompressed size
  +6  u32 BE  compressed size, INCLUDING these 10 header bytes

The data is an LZ77 variant that is decoded back-to-front: bits are taken from
the end of the compressed data (least significant bit first within each byte)
and the output buffer is filled from its last byte towards its first.  Codes
(bits written in the order they are read, multi-bit fields MSB first):

  0 0  nnn          raw run:  n+1 literal bytes (1..8), each 8 bits
  0 1  oooooooo     copy 2 bytes from offset o+1 (1..256)
  1 0 0  o*9        copy 3 bytes, offset o+1 (1..512)
  1 0 1  o*10       copy 4 bytes, offset o+1 (1..1024)
  1 1 0  n*8 o*12   copy n+1 bytes (1..256), offset o+1 (1..4096)
  1 1 1  n*8        raw run: n+9 literal bytes (9..264)

"offset" counts forwards from the current (backwards-moving) write position,
i.e. it refers to bytes that have already been written later in the buffer.
"""
import struct, sys

class DatError(Exception):
    pass

def decompress_section(data: bytes, nbits_first: int, out_size: int) -> bytes:
    out = bytearray(out_size)
    pos = len(data) - 1           # current byte being consumed (backwards)
    cur = data[pos]
    left = nbits_first            # bits left in cur
    outp = out_size               # next byte goes to out[outp-1]

    def bit():
        nonlocal pos, cur, left
        if left == 0:
            pos -= 1
            if pos < 0:
                raise DatError("ran out of compressed data")
            cur = data[pos]
            left = 8
        b = cur & 1
        cur >>= 1
        left -= 1
        return b

    def bits(n):
        v = 0
        for _ in range(n):
            v = (v << 1) | bit()
        return v

    def raw(n):
        nonlocal outp
        for _ in range(n):
            outp -= 1
            out[outp] = bits(8)

    def ref(n, off):
        nonlocal outp
        for _ in range(n):
            outp -= 1
            out[outp] = out[outp + off]

    while outp > 0:
        if bit() == 0:
            if bit() == 0:
                raw(bits(3) + 1)
            else:
                ref(2, bits(8) + 1)
        else:
            c = bits(2)
            if c == 0:
                ref(3, bits(9) + 1)
            elif c == 1:
                ref(4, bits(10) + 1)
            elif c == 2:
                n = bits(8) + 1
                ref(n, bits(12) + 1)
            else:
                raw(bits(8) + 9)
    if outp < 0:
        raise DatError("output overrun")
    return bytes(out)

def read_sections(blob: bytes):
    """Return a list of decompressed sections from a compressed .DAT file."""
    sections = []
    p = 0
    while p + 10 <= len(blob):
        nbits, chk, usize, csize = struct.unpack_from(">BBII", blob, p)
        if csize < 10 or p + csize > len(blob):
            raise DatError(f"bad section header at {p:#x}")
        comp = blob[p + 10:p + csize]
        x = 0
        for b in comp:
            x ^= b
        if x != chk:
            raise DatError(f"checksum mismatch at {p:#x}: {x:#04x} != {chk:#04x}")
        sections.append(decompress_section(comp, nbits, usize))
        p += csize
    if p != len(blob):
        raise DatError(f"{len(blob) - p} trailing bytes")
    return sections

def load(path):
    with open(path, "rb") as f:
        return read_sections(f.read())

if __name__ == "__main__":
    for path in sys.argv[1:]:
        secs = load(path)
        print(path, [len(s) for s in secs])
