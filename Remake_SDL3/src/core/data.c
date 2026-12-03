/* Lemmings (1991) - SDL3 desktop remake
 * data.c: reading the player's own PC Lemmings (VGA) files, as lemconv does
 * (Remake_Spectrum_Next/Converter/lemconv/pcformats.py; the formats are in
 * Original_IBM/docs). Nothing from the game is in this program. */
#include "core.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

const char *const REQUIRED_FILES[] = {
    "vgalemmi.exe", "main.dat", "oddtable.dat",
    "ground0o.dat", "ground1o.dat", "ground2o.dat", "ground3o.dat", "ground4o.dat",
    "vgagr0.dat", "vgagr1.dat", "vgagr2.dat", "vgagr3.dat", "vgagr4.dat",
    "vgaspec0.dat", "vgaspec1.dat", "vgaspec2.dat", "vgaspec3.dat",
    "level000.dat", "level001.dat", "level002.dat", "level003.dat", "level004.dat",
    "level005.dat", "level006.dat", "level007.dat", "level008.dat", "level009.dat",
    NULL
};

#define LEVEL_ORDER_AT 0xEF7E       /* in the unpacked load image (DS:54EEh) */
#define VGA_GAME_PAL_AT 0xC048
#define PARTICLE_COLS_AT 0xC208      /* the explosion's particle colours (DS:2778h) */
#define PARTICLES_AT 0xC218          /* its particles: 51 frames of 80 (dx, dy) (DS:2788h) */
#define DS_AT 0x9A90                 /* the data segment (DS = 09A9h) */
#define MENU_PAL_AT (DS_AT + 0x4930) /* the menus' 16 colours */
#define CODE_BASE_AT (DS_AT + 0x4913)/* the access codes' 10 letters, then their byte */
#define EYES_AT (DS_AT + 0x4960)     /* the menu's 10 eyes, 11 bytes each */

static int eye_src[10];             /* (where each eye's pictures are in main.dat section 4) */

static const struct { int frames, w, h, bpp; } LEMMING_ANIMS[NUM_ANIMS] = {
    {8,16,10,2},{1,16,10,2},{8,16,10,2},{1,16,10,2},{16,16,14,3},
    {8,16,12,2},{8,16,12,2},{16,16,10,2},{8,16,12,2},{8,16,12,2},
    {16,16,13,3},{16,16,13,3},{32,16,10,3},{32,16,10,3},{24,16,13,3},
    {24,16,13,3},{4,16,10,2},{4,16,10,2},{4,16,16,3},{4,16,16,3},
    {4,16,16,3},{4,16,16,3},{16,16,10,2},{8,16,13,2},{14,16,14,4},
    {16,16,10,2},{8,16,10,2},{8,16,10,2},{16,16,10,2},{1,32,32,3},
};

typedef struct { char *err; size_t len; } Err;

static int fail(Err *e, const char *msg, const char *name)
{
    char up[32] = "";
    if (name) {
        size_t i;
        for (i = 0; name[i] && i < sizeof up - 1; i++)
            up[i] = (char)(name[i] >= 'a' && name[i] <= 'z' ? name[i] - 32 : name[i]);
        up[i] = 0;
    }
    snprintf(e->err, e->len, msg, up);
    return -1;
}

static size_t plane_size(int w, int h, int bpp) { return (size_t)((w + 7) / 8) * h * bpp; }

/* bpp bitplanes one after another, MSB the leftmost pixel, plane 0 bit 0 */
static int planar(const Blob *b, size_t off, int w, int h, int bpp, uint8_t *out)
{
    int bw = (w + 7) / 8;
    size_t ps = (size_t)bw * h;
    if (off + ps * bpp > b->size)
        return -1;
    memset(out, 0, (size_t)w * h);
    for (int p = 0; p < bpp; p++)
        for (int y = 0; y < h; y++)
            for (int x = 0; x < w; x++)
                if (b->data[off + p * ps + (size_t)y * bw + x / 8] & (0x80 >> (x & 7)))
                    out[y * w + x] |= (uint8_t)(1 << p);
    return 0;
}

static int image_new(Image *im, int w, int h)
{
    im->w = w;
    im->h = h;
    im->px = malloc((size_t)w * h);
    return im->px ? 0 : -1;
}

static int sections(GameReader rd, void *ctx, const char *name, Blob *secs, int max, int need, Err *e)
{
    Blob f;
    if (rd(ctx, name, &f))
        return fail(e, "%s is missing", name);
    int n = dat_sections(&f, secs, max);
    blob_free(&f);
    if (n < 0)
        return fail(e, "%s can't be decompressed (damaged?)", name);
    if (n < need) {
        while (n--) blob_free(&secs[n]);
        return fail(e, "%s has too few sections", name);
    }
    return n;
}

static void free_secs(Blob *s, int n)
{
    while (n-- > 0)
        blob_free(&s[n]);
}

/* ------------------------------------------------------------ vgalemmi.exe */

static int is_level_order(const uint8_t *t)
{
    int seen[80] = { 0 }, odd[80] = { 0 }, nodd = 0;
    for (int i = 0; i < 120; i++) {
        if (t[i] < 1 || t[i] > 160) return 0;
        int layout = (t[i] - 1) >> 1;
        if ((t[i] - 1) & 1) { if (odd[layout]++) return 0; nodd++; }
        else if (seen[layout]++) return 0;
    }
    for (int i = 0; i < 80; i++)
        if (!seen[i]) return 0;
    return nodd == 40;
}

static int read_exe(GameData *g, GameReader rd, void *ctx, Err *e)
{
    Blob exe, img;
    if (rd(ctx, "vgalemmi.exe", &exe))
        return fail(e, "%s is missing", "vgalemmi.exe");
    int r = exe_load_image(&exe, &img);
    blob_free(&exe);
    if (r)
        return fail(e, "%s can't be unpacked (not a version this knows)", "vgalemmi.exe");
    long at = LEVEL_ORDER_AT;
    if (img.size < LEVEL_ORDER_AT + 120 || !is_level_order(img.data + at)) {
        at = -1;
        for (size_t i = 0; i + 120 <= img.size; i++)
            if (is_level_order(img.data + i)) { at = (long)i; break; }
    }
    long pal = VGA_GAME_PAL_AT + (at - LEVEL_ORDER_AT);
    if (at < 0 || pal < 0 || (size_t)pal + 21 > img.size) {
        blob_free(&img);
        return fail(e, "%s has no level order table (not a version this knows)", "vgalemmi.exe");
    }
    memcpy(g->order, img.data + at, 120);
    memcpy(g->fixed21, img.data + pal, 21);
    long pc = PARTICLE_COLS_AT + (at - LEVEL_ORDER_AT), pp = PARTICLES_AT + (at - LEVEL_ORDER_AT);
    if (pc < 0 || (size_t)pp + 51 * 160 > img.size) {
        blob_free(&img);
        return fail(e, "%s: its explosion table isn't where it should be", "vgalemmi.exe");
    }
    memcpy(g->particle_cols, img.data + pc, 16);
    memcpy(g->particles, img.data + pp, 51 * 160);
    long d = at - LEVEL_ORDER_AT, mp = MENU_PAL_AT + d, mt = DS_AT + MENU_TEXT_DS + d, mc = CODE_BASE_AT + d;
    int ok = mp >= 0 && mc >= 0 && (size_t)mt + MENU_TEXT_LEN <= img.size;
    if (ok) {
        memcpy(g->menu_pal, img.data + mp, 48);
        memcpy(g->text, img.data + mt, MENU_TEXT_LEN);
        memcpy(g->code_base, img.data + mc, 10);
        g->code_byte = img.data[mc + 10];
        for (int i = 0; i < 48; i++) ok &= g->menu_pal[i] <= 63;
        long ea = EYES_AT + d;
        ok &= ea >= 0 && (size_t)ea + 110 <= img.size;
        for (int i = 0; ok && i < 10; i++) {
            const uint8_t *q = img.data + ea + 11 * i;
            int count = (int16_t)(q[0] | q[1] << 8);
            g->eyes[i].used = count != -32768;
            g->eyes[i].count = count;
            g->eyes[i].reset = (int16_t)(q[2] | q[3] << 8);
            g->eyes[i].x = (int16_t)(q[4] | q[5] << 8);
            g->eyes[i].y = (int16_t)(q[6] | q[7] << 8);
            eye_src[i] = (q[8] | q[9] << 8) - 29200;   /* (29200: the section's start in the game's segment) */
        }
        ok &= !g->menu_pal[0] && !g->menu_pal[1] && !g->menu_pal[2];
        ok &= !memcmp(g->text + 0x4C19 + 3 - MENU_TEXT_DS, "Your time is up!", 16);
    }
    blob_free(&img);
    if (!ok)
        return fail(e, "%s: its menus' text isn't where it should be (not a version this knows)", "vgalemmi.exe");
    return 0;
}

/* ------------------------------------------------------------ main.dat */

static int read_main(GameData *g, GameReader rd, void *ctx, Err *e)
{
    Blob s[16];
    int n = sections(rd, ctx, "main.dat", s, 16, 7, e);
    if (n < 0) return -1;
    int total = 0;
    for (int i = 0; i < NUM_ANIMS; i++)
        total += LEMMING_ANIMS[i].frames;
    g->frame = calloc((size_t)total, sizeof(Image));
    g->nframes = total;
    size_t off = 0;
    int k = 0;
    for (int i = 0; i < NUM_ANIMS; i++) {
        int w = LEMMING_ANIMS[i].w, h = LEMMING_ANIMS[i].h, bpp = LEMMING_ANIMS[i].bpp;
        g->anim[i] = (Anim){ k, LEMMING_ANIMS[i].frames, w, h };
        for (int f = 0; f < LEMMING_ANIMS[i].frames; f++, k++) {
            Image *im = &g->frame[k];
            if (image_new(im, w, h) || planar(&s[0], off, w, h, bpp, im->px))
                goto bad;
            for (int p = 0; p < w * h; p++)
                if (!im->px[p]) im->px[p] = TRANSP;
            off += plane_size(w, h, bpp);
        }
    }
    if (image_new(&g->panel, 320, 40) || planar(&s[6], 0, 320, 40, 4, g->panel.px))
        goto bad;
    static const struct { int n, w, h; } MASKS[5] = { {4,16,10}, {4,16,10}, {2,16,13}, {2,16,13}, {1,16,22} };
    off = 0;
    k = 0;
    for (int i = 0; i < 5; i++)
        for (int f = 0; f < MASKS[i].n; f++, k++) {
            if (image_new(&g->mask[k], MASKS[i].w, MASKS[i].h) ||
                planar(&s[1], off, MASKS[i].w, MASKS[i].h, 1, g->mask[k].px))
                goto bad;
            off += plane_size(MASKS[i].w, MASKS[i].h, 1);
        }
    for (int d = 9; d >= 0; d--) {          /* (stored 9 down to 0) */
        if (image_new(&g->bomb_digit[d], 8, 8) || planar(&s[1], off, 8, 8, 1, g->bomb_digit[d].px))
            goto bad;
        off += 8;
    }
    for (int d = 0; d < 20; d++)
        if (image_new(&g->pan_digit[d], 8, 8) || planar(&s[2], 6400 + 8 * (size_t)d, 8, 8, 1, g->pan_digit[d].px))
            goto bad;
    for (int c = 0; c < 38; c++)
        if (image_new(&g->font[c], 8, 16) || planar(&s[6], 6400 + 0x30 * (size_t)c, 8, 16, 3, g->font[c].px))
            goto bad;
    if (image_new(&g->menu_tile, 320, 104) || planar(&s[3], 0, 320, 104, 2, g->menu_tile.px))
        goto bad;
    for (int c = 0; c < 94; c++)
        if (image_new(&g->menu_font[c], 16, 16) ||
            planar(&s[4], 0x69B0 + 0x60 * (size_t)c, 16, 16, 3, g->menu_font[c].px))
            goto bad;
    /* the menu's pictures (lemconv's screens.py) */
    enum { LOGO_AT = 8320, SIGN_AT = 8320 + 29704, ICON_AT = SIGN_AT + 6 * 3660,
           RATING_AT = 0x5A80, ENDS_AT = 0x2A00, REEL_AT = 0x5A00 };
    if (image_new(&g->logo, 632, 94) || planar(&s[3], LOGO_AT, 632, 94, 4, g->logo.px))
        goto bad;
    for (int i = 0; i < 6; i++)
        if (image_new(&g->sign[i], 120, 61) || planar(&s[3], SIGN_AT + 3660 * (size_t)i, 120, 61, 4, g->sign[i].px))
            goto bad;
    for (int i = 0; i < 2; i++)
        if (image_new(&g->icon[i], 64, 31) || planar(&s[3], ICON_AT + 992 * (size_t)i, 64, 31, 4, g->icon[i].px))
            goto bad;
    for (int i = 0; i < 4; i++)         /* (kept MAYHEM to FUN) */
        if (image_new(&g->rating_sign[3 - i], 72, 27) ||
            planar(&s[4], RATING_AT + 972 * (size_t)i, 72, 27, 4, g->rating_sign[3 - i].px))
            goto bad;
    for (int e = 0; e < 10; e++)
        for (int f = 0; f < 8 && g->eyes[e].used; f++)
            if (eye_src[e] < 0 || image_new(&g->eye[e][f], 32, 12) ||
                planar(&s[4], (size_t)eye_src[e] + 192 * (size_t)f, 32, 12, 4, g->eye[e][f].px))
                goto bad;
    for (int side = 0; side < 2; side++)
        for (int f = 0; f < 16; f++)
            if (image_new(&g->scroll_end[side][f], 48, 16) ||
                planar(&s[4], ENDS_AT + (size_t)side * 16 * 384 + 384 * (size_t)f, 48, 16, 4, g->scroll_end[side][f].px))
                goto bad;
    if (image_new(&g->reel, 16, 16) || planar(&s[4], REEL_AT, 16, 16, 4, g->reel.px))
        goto bad;
    free_secs(s, n);
    return 0;
bad:
    free_secs(s, n);
    return fail(e, "%s isn't the shape it should be", "main.dat");
}

/* ------------------------------------------------------------ the styles */

static int rd16(const uint8_t *p) { return p[0] | p[1] << 8; }

static int read_style(GameData *g, int gs, GameReader rd, void *ctx, Err *e)
{
    char name[16];
    Blob gr, s[4];
    Style *st = &g->style[gs];
    snprintf(name, sizeof name, "ground%do.dat", gs);
    if (rd(ctx, name, &gr))
        return fail(e, "%s is missing", name);
    if (gr.size != 1056) {
        blob_free(&gr);
        return fail(e, "%s isn't 1056 bytes", name);
    }
    snprintf(name, sizeof name, "vgagr%d.dat", gs);
    int n = sections(rd, ctx, name, s, 4, 2, e);
    if (n < 0) { blob_free(&gr); return -1; }
    const uint8_t *b = gr.data;
    for (int i = 0; i < 16; i++) {
        const uint8_t *r = b + i * 28;
        ObjType *o = &st->obj[i];
        o->w = r[4];
        if (!o->w) continue;
        o->used = 1;
        o->anim = rd16(r);
        o->start_frame = r[2];
        o->frames = r[3];
        o->h = r[5];
        o->frame_bytes = rd16(r + 6);
        int maskoff = rd16(r + 8);
        o->trig_x = rd16(r + 14);
        o->trig_y = rd16(r + 16);
        o->trig_w = r[18];
        o->trig_h = r[19];
        o->effect = r[20];
        o->data_off = rd16(r + 21);
        o->preview_off = rd16(r + 23);
        o->sound = r[27];
        o->frame = calloc((size_t)(o->frames ? o->frames : 1), sizeof(Image));
        uint8_t *msk = malloc((size_t)o->w * o->h);
        for (int f = 0; f < o->frames; f++) {
            Image *im = &o->frame[f];
            size_t a = (size_t)o->data_off + (size_t)f * o->frame_bytes;
            if (image_new(im, o->w, o->h) || planar(&s[1], a, o->w, o->h, 4, im->px) ||
                planar(&s[1], a + maskoff, o->w, o->h, 1, msk)) {
                free(msk);
                goto bad;
            }
            for (int p = 0; p < o->w * o->h; p++)
                if (!msk[p]) im->px[p] = TRANSP;
        }
        free(msk);
    }
    for (int i = 0; i < 64; i++) {
        const uint8_t *r = b + 448 + i * 8;
        int w = r[0], h = r[1];
        if (!w) continue;
        Image *im = &st->piece[i];
        uint8_t *msk = malloc((size_t)w * h);
        if (image_new(im, w, h) || planar(&s[0], (size_t)rd16(r + 2), w, h, 3, im->px) ||
            planar(&s[0], (size_t)rd16(r + 4), w, h, 1, msk)) {
            free(msk);
            goto bad;
        }
        for (int p = 0; p < w * h; p++)
            im->px[p] = msk[p] ? (uint8_t)(im->px[p] + 8) : TRANSP;
        free(msk);
    }
    memcpy(st->custom, b + 984, 24);
    blob_free(&gr);
    free_secs(s, n);
    return 0;
bad:
    blob_free(&gr);
    free_secs(s, n);
    return fail(e, "%s isn't the shape it should be", name);
}

/* vgaspecN.dat's inner RLE: one chunk to its 80h end mark */
static long unrle(const Blob *s, long p, uint8_t *out, long cap, long *n)
{
    *n = 0;
    while (p < (long)s->size) {
        int b = s->data[p++];
        if (b == 0x80) return p;
        if (b < 0x80) {
            if (*n + b + 1 > cap || p + b + 1 > (long)s->size) return -1;
            memcpy(out + *n, s->data + p, (size_t)b + 1);
            *n += b + 1;
            p += b + 1;
        } else {
            int k = 257 - b;
            if (*n + k > cap || p >= (long)s->size) return -1;
            memset(out + *n, s->data[p++], (size_t)k);
            *n += k;
        }
    }
    return -1;
}

static int read_special(GameData *g, int k, GameReader rd, void *ctx, Err *e)
{
    char name[16];
    Blob s[2];
    snprintf(name, sizeof name, "vgaspec%d.dat", k);
    int n = sections(rd, ctx, name, s, 2, 1, e);
    if (n < 0) return -1;
    Image *im = &g->special[k];
    uint8_t *chunk = malloc(14400);
    Blob cb = { chunk, 14400 };
    long p = 40;
    if (s[0].size < 40 || image_new(im, 960, 160)) goto bad;
    memcpy(g->spec_custom[k], s[0].data, 24);
    for (int strip = 0; strip < 4; strip++) {
        long got;
        p = unrle(&s[0], p, chunk, 14400, &got);
        if (p < 0 || got != 14400) goto bad;
        if (planar(&cb, 0, 960, 40, 3, im->px + strip * 40 * 960)) goto bad;
    }
    free(chunk);
    free_secs(s, n);
    return 0;
bad:
    free(chunk);
    free_secs(s, n);
    return fail(e, "%s isn't the shape it should be", name);
}

/* the 120 levels in the game's order (vgalemmi.exe 197Dh; game_files.md 4) */
static int read_levels(GameData *g, GameReader rd, void *ctx, Err *e)
{
    Blob files[10][8], odd;
    int counts[10];
    int ok = -1;
    memset(counts, 0, sizeof counts);
    if (rd(ctx, "oddtable.dat", &odd))
        return fail(e, "%s is missing", "oddtable.dat");
    if (odd.size != 80 * 56) {
        blob_free(&odd);
        return fail(e, "%s isn't 4480 bytes", "oddtable.dat");
    }
    for (int f = 0; f < 10; f++) {
        char name[16];
        snprintf(name, sizeof name, "level%03d.dat", f);
        counts[f] = sections(rd, ctx, name, files[f], 8, 8, e);
        if (counts[f] < 0) { counts[f] = 0; goto done; }
        for (int i = 0; i < 8; i++)
            if (files[f][i].size != 2048) { fail(e, "%s: a level isn't 2048 bytes", name); goto done; }
    }
    for (int i = 0; i < 120; i++) {
        int v = g->order[i], layout = (v - 1) >> 1;
        uint8_t *rec = g->level[i];
        memcpy(rec, files[layout >> 3][layout & 7].data, 2048);
        if ((v - 1) & 1) {
            const uint8_t *o = odd.data + layout * 56;
            memcpy(rec, o, 24);
            memcpy(rec + 0x7E0, o + 24, 32);
        }
    }
    ok = 0;
done:
    for (int f = 0; f < 10; f++)
        free_secs(files[f], counts[f]);
    blob_free(&odd);
    return ok;
}

int gamedata_load(GameData *g, GameReader rd, void *ctx, char *err, size_t errlen)
{
    Err e = { err, errlen };
    Blob b;
    memset(g, 0, sizeof *g);
    for (int i = 0; REQUIRED_FILES[i]; i++) {
        if (rd(ctx, REQUIRED_FILES[i], &b))
            return fail(&e, "This isn't a complete copy of PC Lemmings (VGA): %s is missing",
                        REQUIRED_FILES[i]);
        blob_free(&b);
    }
    if (read_exe(g, rd, ctx, &e) || read_main(g, rd, ctx, &e))
        goto bad;
    for (int i = 0; i < 5; i++)
        if (read_style(g, i, rd, ctx, &e)) goto bad;
    for (int i = 0; i < 4; i++)
        if (read_special(g, i, rd, ctx, &e)) goto bad;
    if (read_levels(g, rd, ctx, &e))
        goto bad;
    if (rd(ctx, "tandysnd.dat", &g->tandy)) g->tandy = (Blob){ 0 };
    if (rd(ctx, "adlib.dat", &g->adlib)) g->adlib = (Blob){ 0 };
    return 0;
bad:
    gamedata_free(g);
    return -1;
}

void gamedata_free(GameData *g)
{
    if (g->frame)
        for (int i = 0; i < g->nframes; i++) free(g->frame[i].px);
    free(g->frame);
    free(g->panel.px);
    for (int i = 0; i < 13; i++) free(g->mask[i].px);
    for (int i = 0; i < 10; i++) free(g->bomb_digit[i].px);
    for (int i = 0; i < 20; i++) free(g->pan_digit[i].px);
    for (int i = 0; i < 38; i++) free(g->font[i].px);
    for (int s = 0; s < 5; s++) {
        for (int i = 0; i < 16; i++) {
            ObjType *o = &g->style[s].obj[i];
            if (o->frame)
                for (int f = 0; f < o->frames; f++) free(o->frame[f].px);
            free(o->frame);
        }
        for (int i = 0; i < 64; i++) free(g->style[s].piece[i].px);
    }
    for (int i = 0; i < 4; i++) free(g->special[i].px);
    free(g->menu_tile.px);
    for (int i = 0; i < 94; i++) free(g->menu_font[i].px);
    free(g->logo.px);
    free(g->reel.px);
    for (int i = 0; i < 6; i++) free(g->sign[i].px);
    for (int i = 0; i < 2; i++) free(g->icon[i].px);
    for (int i = 0; i < 4; i++) free(g->rating_sign[i].px);
    for (int e = 0; e < 10; e++)
        for (int f = 0; f < 8; f++) free(g->eye[e][f].px);
    for (int i = 0; i < 2; i++)
        for (int f = 0; f < 16; f++) free(g->scroll_end[i][f].px);
    blob_free(&g->adlib);
    blob_free(&g->tandy);
    memset(g, 0, sizeof *g);
}
