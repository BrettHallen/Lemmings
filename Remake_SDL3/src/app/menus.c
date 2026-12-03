/* Lemmings (1991) - SDL3 desktop remake
 * menus.c: the screens between the levels, at the PC's 640 x 350: the menu
 * (4401h) with its blinking eyes, its scroller and its signs, the level's
 * preview (4566h), the access code's screen (4967h) and the input type's
 * (4A01h). As lemconv makes them for the Next (Converter/lemconv/screens.py)
 * and the Next's engine runs them (Engine/src/menus.asm). No SDL here. */
#include "menus.h"
#include <stdio.h>
#include <string.h>

enum { SCROLL_Y = 334, STRIP_X = 48, STRIP_W = 544, ICON_X = 351, ICON_Y = 146, RATING_X = 486, RATING_Y = 145 };
static const int SIGNS[6][2] = { {68, 120}, {196, 120}, {324, 120}, {452, 120}, {196, 197}, {324, 197} };

/* img at (x0, y0): colour 0 see-through; shadow: colour 0 where img has a pixel */
static void blit(uint8_t *scr, const Image *img, int x0, int y0, int shadow)
{
    for (int y = 0; y < img->h; y++)
        for (int x = 0; x < img->w; x++) {
            int X = x0 + x, Y = y0 + y, c = img->px[y * img->w + x];
            if (c && X >= 0 && X < MENU_W && Y >= 0 && Y < MENU_H)
                scr[Y * MENU_W + X] = shadow ? 0 : (uint8_t)c;
        }
}

/* the rectangle back as the menu's screen has it under what moves */
static void restore(uint8_t *scr, const uint8_t *base, int x0, int y0, int w, int h)
{
    for (int y = y0; y < y0 + h && y < MENU_H; y++)
        memcpy(scr + y * MENU_W + x0, base + y * MENU_W + x0, (size_t)w);
}

/* ------------------------------------------------------------ the menu */

/* the menu as the game draws it before anything moves (4425h-4441h) */
static void title(uint8_t *scr, const GameData *gd)
{
    render_menu_bg(scr, gd, 0);
    blit(scr, &gd->logo, 0, 20, 1);
    blit(scr, &gd->logo, 8, 10, 0);
    for (int i = 0; i < 6; i++) {
        blit(scr, &gd->sign[i], SIGNS[i][0] - 8, SIGNS[i][1] + 8, 1);
        blit(scr, &gd->sign[i], SIGNS[i][0], SIGNS[i][1], 0);
    }
    render_text(scr, gd, gd->text, 0x4AD9);
}

void menu_rating(Menu *m, uint8_t *scr, const GameData *gd, int rating)
{
    restore(scr, m->base, RATING_X, RATING_Y, 72, 27);
    blit(scr, &gd->rating_sign[rating & 3], RATING_X, RATING_Y, 0);
}

/* the sound sign's icon (4E37h): 0 none (the sign again over the note), 1 FX, 2 the note */
void menu_icon(Menu *m, uint8_t *scr, const GameData *gd, int snd)
{
    restore(scr, m->base, ICON_X, ICON_Y, 64, 31);
    if (snd == 1)
        blit(scr, &gd->icon[1], ICON_X, ICON_Y, 0);
    else {
        blit(scr, &gd->icon[0], ICON_X, ICON_Y, 0);
        if (!snd) {                 /* (4E84h) */
            const Image *s = &gd->sign[2];
            for (int y = 0; y < 31; y++)
                for (int x = 0; x < 64; x++) {
                    int c = s->px[(ICON_Y + y - SIGNS[2][1]) * s->w + ICON_X + x - SIGNS[2][0]];
                    if (c) scr[(ICON_Y + y) * MENU_W + ICON_X + x] = (uint8_t)c;
                }
        }
    }
}

static void ends(Menu *m, uint8_t *scr, const GameData *gd)
{
    int f = (m->sc_pos >> 2) & 15;
    restore(scr, m->base, 0, SCROLL_Y, 48, 16);
    restore(scr, m->base, 592, SCROLL_Y, 48, 16);
    blit(scr, &gd->scroll_end[0][f], 0, SCROLL_Y, 0);
    blit(scr, &gd->scroll_end[1][f], 592, SCROLL_Y, 0);
}

static void strip_show(Menu *m, uint8_t *scr)
{
    for (int y = 0; y < 16; y++)
        memcpy(scr + (SCROLL_Y + y) * MENU_W + STRIP_X, m->strip[y], STRIP_W);
}

void menu_start(Menu *m, uint8_t *scr, const GameData *gd, int rating, int snd)
{
    memset(m, 0, sizeof *m);
    title(m->base, gd);
    memcpy(scr, m->base, sizeof m->base);
    for (int i = 0; i < 10; i++) m->eye_ct[i] = gd->eyes[i].count;
    for (int y = 0; y < 16; y++) {          /* the scroller's tile all along it (7CBCh) */
        for (int x = 0; x < STRIP_W; x++) m->strip[y][x] = gd->reel.px[y * 16 + x % 16];
        memcpy(m->hide[y], gd->reel.px + y * 16, 16);
    }
    m->sc_pos = 4;
    m->sc_ptr = 0x49CE - MENU_TEXT_DS;
    strip_show(m, scr);
    ends(m, scr, gd);
    menu_rating(m, scr, gd, rating);
    menu_icon(m, scr, gd, snd);
}

/* the eyes (4F96h): each counts down a frame at a time, and blinks through its
 * 8 pictures (2 frames each) once it's below 0 */
static void eyes(Menu *m, uint8_t *scr, const GameData *gd)
{
    for (int i = 0; i < 10; i++) {
        if (!gd->eyes[i].used) continue;
        int c = --m->eye_ct[i];
        if (c == -17) {
            m->eye_ct[i] = gd->eyes[i].reset;
            continue;
        }
        if (c >= 0) continue;
        int x = gd->eyes[i].x, y = gd->eyes[i].y;
        restore(scr, m->base, x, y, 32, 12);
        blit(scr, &gd->eye[i][(-c - 1) / 2], x, y, 0);
    }
}

/* the scroller (7D0Dh): the words come in at the right 4 pixels a frame, a
 * letter each 16, on its own tile (a letter's colours 4-7 over it, 1-3 or'd
 * into it); FFh stops it 100 frames, and a CR starts the words again */
static void scroller(Menu *m, uint8_t *scr, const GameData *gd)
{
    if (m->sc_wait) {
        m->sc_wait--;
        return;
    }
    m->sc_pos += 4;
    if (!(m->sc_pos & 15)) {
        for (int y = 0; y < 16; y++) memcpy(m->hide[y], gd->reel.px + y * 16, 16);
        int c = gd->text[m->sc_ptr++];
        if (c == 0xFF) {
            m->sc_wait = 100;
            c = gd->text[m->sc_ptr++];
        } else if (c == 13) {
            m->sc_ptr = 0x49CE - MENU_TEXT_DS;
            c = gd->text[m->sc_ptr++];
        }
        if (c >= 33 && c <= 126) {
            const Image *g = &gd->menu_font[c - 33];
            for (int y = 0; y < 16; y++)
                for (int x = 0; x < 16; x++) {
                    int p = g->px[y * 16 + x];
                    m->hide[y][x] = (uint8_t)(p & 4 ? p : m->hide[y][x] | p);
                }
        }
    }
    for (int y = 0; y < 16; y++) {
        memmove(m->strip[y], m->strip[y] + 4, STRIP_W - 4);
        memcpy(m->strip[y] + STRIP_W - 4, m->hide[y], 4);
        memmove(m->hide[y], m->hide[y] + 4, 12);
        memset(m->hide[y] + 12, 0, 4);
    }
    strip_show(m, scr);
    ends(m, scr, gd);
}

void menu_frame(Menu *m, uint8_t *scr, const GameData *gd)
{
    scroller(m, scr, gd);
    eyes(m, scr, gd);
}

/* ------------------------------------------------------------ the other screens */

static void put_text(uint8_t *text, int ds, const char *s, int n)
{
    memcpy(text + ds - MENU_TEXT_DS, s, (size_t)n);
}

static void put_num(uint8_t *text, int ds, int v, int places, int pct)
{
    char b[8];
    memset(b, ' ', sizeof b);
    int k = snprintf(b, sizeof b, "%d", v);
    b[k] = pct ? '%' : ' ';
    put_text(text, ds, b, places + pct);
}

static void rating_name(uint8_t *text, int ds, const GameData *gd, int rating)
{
    put_text(text, ds, (const char *)gd->text + 0x4C01 - MENU_TEXT_DS + 6 * rating, 6);
}

/* the level's preview (4566h): the level's picture, every 4th pixel of every
 * 4th row from (18, 6), at (120, 20) (7EB2h), and its numbers */
void render_preview(uint8_t *scr, const GameData *gd, const Level *lv, int in_type, uint8_t pal6[48])
{
    static uint8_t pic[LEVEL_H][LEVEL_W];
    static uint8_t text[MENU_TEXT_LEN];
    const Style *st = &gd->style[lv->style];
    memcpy(pic, lv->terrain, sizeof pic);
    for (int i = 0; i < 32; i++) {          /* the objects in their start frames (as lemconv's) */
        const Object *o = &lv->obj[i];
        if (o->type == 0xFF || !st->obj[o->type].frames) continue;
        const ObjType *t = &st->obj[o->type];
        const Image *im = &t->frame[t->start_frame < t->frames ? t->start_frame : 0];
        int flip = o->draw & 1, behind = o->draw & 2, onterr = o->draw & 4;
        for (int j = 0; j < im->h; j++) {
            int y = o->y + j;
            if (y < 0 || y >= LEVEL_H) continue;
            const uint8_t *src = im->px + (flip ? im->h - 1 - j : j) * im->w;
            for (int k = 0; k < im->w; k++) {
                int x = o->x + k;
                if (x < 0 || x >= LEVEL_W) continue;
                uint8_t *d = &pic[y][x], v = src[k];
                if (behind) {
                    if (!(*d & 8)) *d = v == TRANSP ? 0 : v;
                } else if (v == TRANSP)
                    continue;
                else if (!onterr)
                    *d = v;
                else if (*d & 8)
                    *d = (uint8_t)(4 | (v & 1));
            }
        }
    }
    render_menu_bg(scr, gd, 78);
    for (int j = 0; j < 39; j++)
        for (int i = 0; i < 416; i++) {
            int x = 18 + 4 * i;
            scr[(20 + j) * MENU_W + 120 + i] = x < LEVEL_W ? pic[6 + 4 * j][x] & 15 : 0;
        }
    memcpy(pal6, gd->menu_pal, 24);         /* colours 0-7 the menus', 8-15 the level's */
    memcpy(pal6 + 24, &lv->pal6[8][0], 24);
    memcpy(text, gd->text, sizeof text);
    put_num(text, 0x4B13, lv->n % 30 + 1, 2, 0);
    put_text(text, 0x4B19, lv->title, 32);
    int total = lv->lemmings > NUM_LEMS ? NUM_LEMS : lv->lemmings;
    put_num(text, 0x4B50, total, 3, 0);
    put_num(text, 0x4B57, total ? lv->to_rescue * 100 / total : 0, 3, 1);
    put_num(text, 0x4B78, lv->release_rate & 0xFF, 2, 0);
    char mins[2] = { (char)('0' + (lv->minutes & 0xFF) % 10), 0 };
    put_text(text, 0x4B83, mins, 1);
    put_text(text, 0x4B8B, mins[0] == '1' ? " " : "s", 1);
    rating_name(text, 0x4B98, gd, lv->n / 30);
    render_text(scr, gd, text, 0x4B0A);
    static const uint16_t CONT[3] = { 0x4BA0, 0x4BC3, 0x4BE5 };
    render_text(scr, gd, text, CONT[in_type]);
}

/* the access code's screen (4967h): the 10 places, then what came of it
 * (ok: the level found, -1 wrong, 0 not yet) */
void render_code(uint8_t *scr, const GameData *gd, const char field[10], int ok, int level)
{
    static uint8_t text[MENU_TEXT_LEN];
    memcpy(text, gd->text, sizeof text);
    render_menu_bg(scr, gd, 0);
    put_text(text, 0x4DF2, field, 10);
    render_text(scr, gd, text, 0x4DE1);
    if (ok > 0) {
        put_num(text, 0x4E10, level % 30 + 1, 3, 0);
        rating_name(text, 0x4E1F, gd, level / 30);
        render_text(scr, gd, text, 0x4DFE);
    } else if (ok < 0)
        render_text(scr, gd, text, 0x4E27);
}

/* the input type's (4A01h): the mouse's line only with a mouse */
void render_input(uint8_t *scr, const GameData *gd, int mouse)
{
    render_menu_bg(scr, gd, 0);
    render_text(scr, gd, gd->text, 0x4E3A);
    if (mouse) render_text(scr, gd, gd->text, 0x4E6E);
}
