#!/usr/bin/env python3
"""Annotated disassembly listings for the PC Lemmings programs and drivers.

Each listing is driven by a plain-text notes file in docs/disasm/ that says
which ranges are code or data, and holds labels and comments by address.
Add to the notes file as you learn more and re-run this tool; the listing
(.lst) is regenerated from the original files every time.

Notes file syntax (one item per line, # starts a remark that is ignored):

  target adlib.dat              which file: a .dat (decompressed with lemdat)
                                or a PKLITE .exe (unpacked with pklite; offsets
                                are in the unpacked load image)
  code 0x0000 0x05A8            disassemble this range (16-bit 8086)
  data 0x05A8 0x0680 20         hex dump this range, N bytes per line
  0x0115 = tick                 label at this address
  0x0127 ; comment              comment on the instruction/line at this address
  0x0115 ;; text                block comment printed above this address

Usage (from Original_IBM/tools):
  python3 disasm.py ../docs/disasm/adlib_driver.notes        # -> adlib_driver.lst
  python3 disasm.py ../docs/disasm/*.notes

Needs: pip install capstone
"""
import os, re, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lemdat, pklite


def load_target(name, game):
    path = os.path.join(game, name)
    data = open(path, "rb").read()
    if name.lower().endswith(".exe"):
        return pklite.find_and_unpack(data)
    return lemdat.read_sections(data)[0]


def parse_notes(path):
    t = dict(target=None, ranges=[], labels={}, comments={}, blocks={})
    for raw in open(path, encoding="utf-8"):
        line = raw.rstrip("\n")
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        m = re.match(r"\s*target\s+(\S+)", line)
        if m:
            t["target"] = m.group(1)
            continue
        m = re.match(r"\s*(code|data)\s+(0x[0-9A-Fa-f]+)\s+(0x[0-9A-Fa-f]+)(?:\s+(\d+))?", line)
        if m:
            t["ranges"].append((m.group(1), int(m.group(2), 16), int(m.group(3), 16),
                                int(m.group(4) or 16)))
            continue
        m = re.match(r"\s*(0x[0-9A-Fa-f]+)\s*(=|;;|;)\s?(.*)$", line)
        if m:
            a, kind, text = int(m.group(1), 16), m.group(2), m.group(3)
            key = {"=": "labels", ";": "comments", ";;": "blocks"}[kind]
            if key == "labels":
                t[key][a] = text.strip()
            else:
                t[key].setdefault(a, []).append(text)
            continue
        raise SystemExit(f"{path}: can't read line: {line}")
    return t


def listing(notes, blob):
    import capstone
    md = capstone.Cs(capstone.CS_ARCH_X86, capstone.CS_MODE_16)
    labels = notes["labels"]
    out = []

    def head(a):
        for b in notes["blocks"].get(a, []):
            out.append(f"; {b}" if b else ";")
        if a in labels:
            out.append(f"{labels[a]}:")

    def name(op):
        # show labels for near jump/call targets
        m = re.fullmatch(r"0x([0-9a-f]+)", op)
        if m and int(m.group(1), 16) in labels:
            return f"{labels[int(m.group(1), 16)]} (0x{int(m.group(1), 16):04X})"
        return op

    for kind, start, end, width in sorted(notes["ranges"], key=lambda r: r[1]):
        out.append("")
        if kind == "code":
            pos = start
            while pos < end:
                ins = next(md.disasm(blob[pos:end], pos, 1), None)
                if ins is None:
                    head(pos)
                    out.append(f"{pos:05X}  {blob[pos]:02X}{'':14s}  db 0x{blob[pos]:02X}")
                    pos += 1
                    continue
                head(ins.address)
                ops = ins.op_str
                if ins.mnemonic.startswith("j") or ins.mnemonic in ("call", "loop", "jcxz"):
                    ops = name(ops)
                text = f"{ins.mnemonic} {ops}".strip()
                c = notes["comments"].get(ins.address)
                line = f"{ins.address:05X}  {ins.bytes.hex().upper():16s}  {text}"
                if c:
                    line = f"{line:56s} ; {c[0]}"
                    out.extend(f"{'':56s} ; {x}" for x in c[1:])
                out.append(line)
                pos += ins.size
        else:
            for a in range(start, end, width):
                head(a)
                chunk = blob[a:min(a + width, end)]
                line = f"{a:05X}  " + " ".join(f"{x:02X}" for x in chunk)
                c = notes["comments"].get(a)
                if c:
                    line = f"{line:56s} ; {c[0]}"
                out.append(line)
    return "\n".join(out) + "\n"


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    args = sys.argv[1:]
    game = os.path.join(here, "..", "Game_Files")
    if args[:1] == ["--game"]:
        game, args = args[1], args[2:]
    if not args:
        raise SystemExit(__doc__)
    for path in args:
        notes = parse_notes(path)
        blob = load_target(notes["target"], game)
        out = os.path.splitext(path)[0] + ".lst"
        hdr = (f"; {os.path.basename(out)}: annotated disassembly of {notes['target']}\n"
               f"; Generated by tools/disasm.py from {os.path.basename(path)}; edit the notes file, not this one.\n")
        with open(out, "w", encoding="utf-8") as f:
            f.write(hdr + listing(notes, blob))
        print(out)


if __name__ == "__main__":
    main()
