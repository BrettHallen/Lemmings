"""Building a level as vgalemmi.exe builds it, at its full 1664 x 160: the
terrain (what the game keeps in video memory and tests for ground), the
trigger map, and the trapdoors' drop points. Checked against the original
game running in the emulator (test/check_converter.py): byte for byte, all
120 levels."""
from .pcformats import LEVEL_W, LEVEL_H

TRIG_W, TRIG_H = 416, 41            # the trigger map: cells of 4 x 4 pixels (SS:0012)
SPECIAL_X = 320                     # where a special picture goes in the level


def clipped_width(x, w):
    """the game's clipping on the right (9967h): 8 pixels off the piece at a
    time until x + width < 1664"""
    while w > 0 and x + w >= LEVEL_W:
        w -= 8
    return w


def terrain_map(lv, style, special=None):
    """the level's terrain: LEVEL_H rows of LEVEL_W bytes, 0 for air, else the
    colour 8-15 (the game tests bit 3: colours 8-15 are solid)

    vgalemmi.exe's rules (374Fh, 7C67h, the drawing routine at 8822h):
      * the special picture first, if any, at x 320: colour 8 + its own;
      * then the pieces in the level's order: each over what's there; or,
        flagged "no overwrite", only where there's no terrain (which wins
        over "erase"); or, flagged "erase", rubbing out to nothing;
        upside down if so flagged."""
    W, H = LEVEL_W, LEVEL_H
    buf = bytearray(W * H)
    if special is not None:
        for y in range(min(len(special), H)):
            row = special[y]
            o = y * W + SPECIAL_X
            for x, v in enumerate(row):
                if v and SPECIAL_X + x < W:
                    buf[o + x] = 8 + v
    pieces = style["pieces"]
    for t in lv["terrain"]:
        img = pieces.get(t["id"])
        if img is None:
            continue
        how = 1 if t["no_overwrite"] else 2 if t["erase"] else 0
        h = len(img)
        w = len(img[0])
        X, Y = t["x"], t["y"]
        w = clipped_width(X, w)
        for r in range(h):
            y = Y + r
            if not 0 <= y < H:
                continue
            src = img[h - 1 - r if t["upside_down"] else r]
            base = y * W
            for c in range(w):
                v = src[c]
                if v is None:
                    continue
                x = X + c
                if not 0 <= x < W:
                    continue
                a = base + x
                if how == 0:
                    buf[a] = v
                elif how == 1:
                    if not buf[a] & 8:
                        buf[a] = v
                else:
                    buf[a] = 0
    return buf


def trigger_map(lv, style):
    """the game's trigger map (gameplay_mechanics.md section 6): TRIG_H rows of
    TRIG_W cells. Low nibble the effect, high nibble the object's number.
      * the first 16 object slots (37C2h): from cell (x/4 + left, y/4 + top - 1),
        width x height cells, object number << 4 | effect;
      * then the steel areas (3839h): cells of 9."""
    m = bytearray(TRIG_W * TRIG_H)

    def fill(cx, cy, cw, ch, v):
        for y in range(cy, cy + ch):
            if 0 <= y < TRIG_H:
                for x in range(max(cx, 0), min(cx + cw, TRIG_W)):
                    m[y * TRIG_W + x] = v

    for s in lv["steel"]:
        fill(s["cx"], s["cy"], s["cw"], s["ch"], 9)
    for o in lv["objects"][:16]:
        if o is None:
            continue
        d = style["objects"].get(o["id"])
        if d is None:
            continue
        fill(o["x"] // 4 + d["trig_x"], o["y"] // 4 + d["trig_y"] - 1,
             d["trig_w"] or 256, d["trig_h"] or 256, o["slot"] << 4 | d["effect"])
    return m


def drop_points(lv):
    """the four release slots A-D (389Fh): trapdoors are objects of type 1, a
    lemming drops in at (x + 24, y + 30) in the game's y (row + 16); with 1-4
    trapdoors the order is AAAA, ABBA, ABCB, ABCD; with none, (256, 16)"""
    doors = [(o["x"] + 24, o["y"] + 30) for o in lv["objects"] if o and o["id"] == 1][:4]
    if not doors:
        return [(256, 16)] * 4, 0
    order = {1: "AAAA", 2: "ABBA", 3: "ABCB", 4: "ABCD"}[len(doors)]
    return [doors[ord(c) - 65] for c in order], len(doors)


def draw_objects(buf, lv, style, frame=None):
    """for previews only: the objects in their start frames, drawn over the
    terrain as the game draws them on the screen (they're never in its level):
    "only on terrain" in colour 4 or 5 where there's terrain, "behind" filling
    its rectangle where there's none (its see-through pixels with 0)"""
    W, H = LEVEL_W, LEVEL_H
    out = bytearray(buf)            # an earlier object's colours 8-15 count as terrain
    for o in lv["objects"]:
        if o is None or o["id"] not in style["frames"]:
            continue
        d = style["objects"][o["id"]]
        fr = d["start_frame"] if d["start_frame"] < d["frames"] else 0
        img = style["frames"][o["id"]][fr]
        how = "on" if o["only_on_terrain"] else "behind" if o["behind"] else "over"
        h, w = len(img), len(img[0])
        for r in range(h):
            y = o["y"] + r
            if not 0 <= y < H:
                continue
            src = img[h - 1 - r if o["upside_down"] else r]
            for c in range(w):
                x = o["x"] + c
                if not 0 <= x < W:
                    continue
                a = y * W + x
                v = src[c]
                if how == "behind":
                    if not out[a] & 8:
                        out[a] = 0 if v is None else v
                elif v is None:
                    continue
                elif how == "over":
                    out[a] = v
                elif out[a] & 8:
                    out[a] = 4 | (v & 1)
    return out
