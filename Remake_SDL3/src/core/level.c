/* Lemmings (1991) - SDL3 desktop remake
 * level.c: a level built as VGALEMMI.EXE builds it, at its full 1664 x 160:
 * the terrain (what the game keeps in video memory and tests for ground), the
 * trigger map, the trapdoors' drop points and the objects (lemconv's
 * render.py and nextfiles.py, checked byte for byte against the original). */
#include "core.h"
#include <string.h>

#define SCROLL_MIN 16               /* the original's scroll range (the view's left x) */
#define SCROLL_MAX 1280
#define VIEW_W 320
#define SPECIAL_X 320

static int be16(const uint8_t *p) { return p[0] << 8 | p[1]; }

/* the game's clipping on the right (9967h): 8 pixels off at a time */
static int clipped_width(int x, int w)
{
    while (w > 0 && x + w >= LEVEL_W)
        w -= 8;
    return w;
}

static void build_terrain(const GameData *g, const uint8_t *raw, Level *lv)
{
    const Style *st = &g->style[lv->style];
    memset(lv->terrain, 0, sizeof lv->terrain);
    if (lv->special) {
        const Image *sp = &g->special[lv->special - 1];
        for (int y = 0; y < LEVEL_H && y < sp->h; y++)
            for (int x = 0; x < sp->w && SPECIAL_X + x < LEVEL_W; x++) {
                uint8_t v = sp->px[y * sp->w + x];
                if (v) lv->terrain[y][SPECIAL_X + x] = (uint8_t)(8 + v);
            }
    }
    for (int i = 0; i < 400; i++) {
        const uint8_t *p = raw + 0x120 + i * 4;
        uint32_t v = (uint32_t)p[0] << 24 | p[1] << 16 | p[2] << 8 | p[3];
        if (v >> 16 == 0xFFFF)
            break;
        int flags = (int)(v >> 28);
        int y9 = (int)((v >> 7) & 0x1FF);
        int X = (int)((v >> 16) & 0x1FFF);
        int Y = (y9 & 0x100 ? y9 - 512 : y9) - 4;
        const Image *im = &st->piece[v & 0x3F];
        if (!im->w)
            continue;
        int how = flags & 8 ? 1 : flags & 2 ? 2 : 0;   /* no overwrite wins over erase */
        int flip = flags & 4;
        int w = clipped_width(X, im->w);
        for (int r = 0; r < im->h; r++) {
            int y = Y + r;
            if (y < 0 || y >= LEVEL_H) continue;
            const uint8_t *src = im->px + (flip ? im->h - 1 - r : r) * im->w;
            for (int c = 0; c < w; c++) {
                uint8_t px = src[c];
                int x = X + c;
                if (px == TRANSP || x < 0 || x >= LEVEL_W) continue;
                uint8_t *d = &lv->terrain[y][x];
                if (how == 0) *d = px;
                else if (how == 1) { if (!(*d & 8)) *d = px; }
                else *d = 0;
            }
        }
    }
}

static void fill(Level *lv, int cx, int cy, int cw, int ch, uint8_t v)
{
    for (int y = cy; y < cy + ch; y++) {
        if (y < 0 || y >= TRIG_H) continue;
        for (int x = cx < 0 ? 0 : cx; x < cx + cw && x < TRIG_W; x++)
            lv->trig[y * TRIG_W + x] = v;
    }
}

/* the original's playfield, left to right: the first and last columns with
 * terrain or an object (Brett's scroll clamp; lemconv's scroll_range) */
static void scroll_range(const GameData *g, Level *lv, const int16_t ox[32])
{
    int left = -1, right = -1;
    for (int x = 0; x < LEVEL_W; x++)
        for (int y = 0; y < LEVEL_H; y++)
            if (lv->terrain[y][x]) {
                if (left < 0) left = x;
                right = x;
                break;
            }
    if (left < 0) { left = 0; right = LEVEL_W - 1; }
    const Style *st = &g->style[lv->style];
    for (int i = 0; i < 32; i++) {
        if (ox[i] == 0) continue;
        const ObjType *o = &st->obj[lv->obj[i].type & 15];
        if (lv->obj[i].type == 0xFF || !o->used) continue;
        int x = ox[i];
        if ((x < 0 ? 0 : x) < left) left = x < 0 ? 0 : x;
        int r = x + o->w - 1;
        if (r > LEVEL_W - 1) r = LEVEL_W - 1;
        if (r > right) right = r;
    }
    int lo = left < SCROLL_MAX ? left : SCROLL_MAX;
    if (lo < SCROLL_MIN) lo = SCROLL_MIN;
    int hi = right - VIEW_W + 1;
    if (hi < SCROLL_MIN) hi = SCROLL_MIN;
    if (hi > SCROLL_MAX) hi = SCROLL_MAX;
    if (hi < lo) {
        int c = (left + right + 1 - VIEW_W);
        c = c >= 0 ? c / 2 : -((-c + 1) / 2);   /* (Python's floor division) */
        if (c > SCROLL_MAX) c = SCROLL_MAX;
        if (c < SCROLL_MIN) c = SCROLL_MIN;
        lo = hi = c;
    }
    lv->scroll_lo = lo;
    lv->scroll_hi = hi;
}

int level_build(const GameData *g, int n, Level *lv)
{
    const uint8_t *raw = g->level[n];
    memset(lv, 0, sizeof *lv);
    lv->n = n;
    lv->release_rate = be16(raw);
    lv->lemmings = be16(raw + 2);
    lv->to_rescue = be16(raw + 4);
    lv->minutes = be16(raw + 6);
    for (int i = 0; i < 8; i++)
        lv->skills[i] = be16(raw + 8 + 2 * i);
    lv->start_x = be16(raw + 24);
    lv->style = be16(raw + 26);
    lv->special = be16(raw + 28);
    memcpy(lv->title, raw + 0x7E0, 32);
    lv->title[32] = 0;
    if (lv->style < 0 || lv->style > 4 || lv->special < 0 || lv->special > 4)
        return -1;
    const Style *st = &g->style[lv->style];

    /* the colours: 0-6 fixed, 8-15 the style's (or the special picture's),
     * 7 a copy of 8; on a special level 7 and 8 are dark yellow (1A7Bh) */
    const uint8_t *cust = lv->special ? g->spec_custom[lv->special - 1] : st->custom;
    for (int i = 0; i < 7; i++)
        memcpy(lv->pal6[i], g->fixed21 + 3 * i, 3);
    for (int i = 0; i < 8; i++)
        memcpy(lv->pal6[8 + i], cust + 3 * i, 3);
    if (lv->special) {
        lv->pal6[8][0] = lv->pal6[8][1] = 0x1F;
        lv->pal6[8][2] = 0;
    }
    memcpy(lv->pal6[7], lv->pal6[8], 3);

    build_terrain(g, raw, lv);

    /* the objects: the game skips one whose x word is 0 */
    int16_t ox[32];
    for (int i = 0; i < 32; i++) {
        const uint8_t *p = raw + 0x20 + i * 8;
        Object *o = &lv->obj[i];
        ox[i] = (int16_t)be16(p);
        o->type = 0xFF;
        if (ox[i] == 0) continue;
        int id = be16(p + 4);
        const ObjType *t = id < 16 ? &st->obj[id] : NULL;
        o->x = ox[i];
        o->y = (int16_t)be16(p + 2);
        if (!t || !t->used) {
            o->type = (uint8_t)(id & 0xFF);
            o->type = 0xFF;         /* (not in the style: nothing to draw or animate) */
            continue;
        }
        o->type = (uint8_t)id;
        o->draw = (uint8_t)((p[7] & 0x80 ? 1 : 0) | (p[6] & 0x80 ? 2 : 0) | (p[6] & 0x40 ? 4 : 0));
        o->sound = (uint8_t)t->sound;
        o->anim = (uint8_t)t->anim;
        o->frame = (uint8_t)t->start_frame;
        o->nfr = (uint8_t)t->frames;
        o->w = (uint8_t)t->w;
        o->h = (uint8_t)t->h;
        int show = 0;
        if (t->frame_bytes > 0)     /* the frame shown until it moves (the preview's) */
            show = (t->preview_off - t->data_off) / t->frame_bytes;
        if (show < 0 || show >= t->frames) show = 0;
        o->show = (uint8_t)show;
    }

    /* the trigger map (3839h steel, then 37C2h the first 16 object slots) */
    memset(lv->trig, 0, sizeof lv->trig);
    for (int i = 0; i < 32; i++) {
        const uint8_t *b = raw + 0x760 + i * 4;
        if (!(b[0] | b[1] | b[2] | b[3])) continue;
        fill(lv, b[0] << 1 | b[1] >> 7, b[1] & 0x7F, (b[2] >> 4) + 1, (b[2] & 15) + 1, 9);
    }
    for (int i = 0; i < 16; i++) {
        const Object *o = &lv->obj[i];
        if (o->type == 0xFF) continue;
        const ObjType *t = &st->obj[o->type];
        int fx = o->x >= 0 ? o->x / 4 : -((-o->x + 3) / 4);     /* (floor) */
        int fy = o->y >= 0 ? o->y / 4 : -((-o->y + 3) / 4);
        fill(lv, fx + t->trig_x, fy + t->trig_y - 1, t->trig_w ? t->trig_w : 256,
             t->trig_h ? t->trig_h : 256, (uint8_t)(i << 4 | t->effect));
    }

    /* the drop points (389Fh): AAAA, ABBA, ABCB, ABCD; none: (256, 16) */
    int doors[4][2], nd = 0;
    for (int i = 0; i < 32 && nd < 4; i++)
        if (ox[i] && be16(raw + 0x20 + i * 8 + 4) == 1) {
            doors[nd][0] = ox[i] + 24;
            doors[nd][1] = (int16_t)be16(raw + 0x20 + i * 8 + 2) + 30;
            nd++;
        }
    static const char *ord[5] = { "AAAA", "AAAA", "ABBA", "ABCB", "ABCD" };
    lv->ndoors = nd;
    for (int i = 0; i < 4; i++) {
        if (nd) {
            int k = ord[nd][i] - 'A';
            lv->drop[i][0] = (int16_t)doors[k][0];
            lv->drop[i][1] = (int16_t)doors[k][1];
        } else {
            lv->drop[i][0] = 256;
            lv->drop[i][1] = 16;
        }
    }
    scroll_range(g, lv, ox);
    return 0;
}
