/* Lemmings (1991) - SDL3 desktop remake
 * render.c: the PC's 320 x 200 screen in 16 colours, as the original draws
 * it: the level's view in rows 0-159 (the terrain, then the objects in order
 * by the game's rules, then the lemmings), the panel in rows 160-199. No SDL
 * here either: the window takes the finished picture. */
#include "render.h"
#include <stdio.h>
#include <string.h>

/* an object over the view (as the Next's obj_rect, view.asm): over
 * everything; "behind", only where there's no terrain (its see-through
 * pixels there as 0); "only on terrain", where there is, in colour 4 (5
 * where its own is odd). An earlier object's colours 8-15 count as terrain. */
static void draw_object(uint8_t *scr, const Object *o, const Image *im, int scroll)
{
    int flip = o->draw & 1, behind = o->draw & 2, onterr = o->draw & 4;
    for (int j = 0; j < im->h; j++) {
        int y = o->y + j;
        if (y < 0 || y >= VIEW_H) continue;
        const uint8_t *src = im->px + (flip ? im->h - 1 - j : j) * im->w;
        for (int i = 0; i < im->w; i++) {
            int x = o->x + i - scroll;
            if (x < 0 || x >= SCREEN_W) continue;
            uint8_t *d = &scr[y * SCREEN_W + x];
            uint8_t v = src[i];
            if (onterr) {
                if ((*d & 8) && v != TRANSP) *d = (uint8_t)(4 | (v & 1));
            } else if (behind) {
                if (!(*d & 8)) *d = v == TRANSP ? 0 : v;
            } else if (v != TRANSP)
                *d = v;
        }
    }
}

static void draw_image(uint8_t *scr, const Image *im, int x0, int y0, int ytop, int ybot)
{
    for (int j = 0; j < im->h; j++) {
        int y = y0 + j;
        if (y < ytop || y >= ybot) continue;
        for (int i = 0; i < im->w; i++) {
            int x = x0 + i;
            uint8_t v = im->px[j * im->w + i];
            if (v != TRANSP && x >= 0 && x < SCREEN_W)
                scr[y * SCREEN_W + x] = v;
        }
    }
}

static void put(uint8_t *scr, int x, int y, uint8_t c)
{
    if (x >= 0 && x < SCREEN_W && y >= 0 && y < SCREEN_H) scr[y * SCREEN_W + x] = c;
}

static void fill(uint8_t *scr, int x, int y, int w, int h, uint8_t c)
{
    for (int j = 0; j < h; j++)
        for (int i = 0; i < w; i++) put(scr, x + i, y + j, c);
}

/* the countdown over a bomber: (bomb / 16) + 1, colour 3, 8 rows above its
 * frame and 8 pixels on (706Fh); the explosion's particles: its frame's 80
 * (dx, dy) from (x, y - 16), particle k in colour cols[(80 - k) & 15] (6E83h) */
static void draw_overlay(uint8_t *scr, const GameData *gd, const Game *g, const Lemming *l)
{
    if (l->bomb) {
        const Image *d = &gd->bomb_digit[(l->bomb >> 4) + 1 > 9 ? 9 : (l->bomb >> 4) + 1];
        int top = l->y + l->oy;
        if (top < 0) top = 0;
        int x0 = l->x + l->ox + 8 - g->scroll, y0 = top - 24;
        for (int j = 0; j < 8; j++)
            for (int i = 0; i < 8; i++)
                if (d->px[j * 8 + i] && y0 + j >= 0 && y0 + j < VIEW_H) put(scr, x0 + i, y0 + j, 3);
    }
    if ((l->st & ST_EXPLODE) && l->frame && l->frame <= 51) {
        const int8_t *p = gd->particles[l->frame - 1];
        int x0 = l->x - g->scroll, y0 = l->y - 16;
        for (int k = 0; k < 80; k++) {
            if ((uint8_t)p[2 * k] == 0x80) continue;
            int x = x0 + p[2 * k], y = y0 + p[2 * k + 1];
            if (y >= 0 && y < VIEW_H) put(scr, x, y, gd->particle_cols[(80 - k) & 15] & 15);
        }
    }
}

static void draw_text(uint8_t *scr, const GameData *gd, int col, const char *s)
{
    for (; *s; s++, col++) {
        const char *f = *s ? strchr(STATUS_FONT, *s) : NULL;
        if (!f || *s == ' ') { fill(scr, col * 8, VIEW_H, 8, 16, 0); continue; }
        const Image *im = &gd->font[f - STATUS_FONT];
        for (int j = 0; j < 16; j++)
            for (int i = 0; i < 8; i++) put(scr, col * 8 + i, VIEW_H + j, im->px[j * 8 + i]);
    }
}

/* the status line (the original's DS:2083): the name under the cursor and
 * how many, OUT, IN %, TIME */
static void draw_status(uint8_t *scr, const GameData *gd, const Game *g)
{
    char t[41], n[8];
    memset(t, ' ', 40);
    t[40] = 0;
    memcpy(t, g->name, 11);
    memcpy(t + 14, "OUT", 3);
    snprintf(n, sizeof n, "%d", g->lems_out);
    memcpy(t + 18, n, strlen(n));
    memcpy(t + 23, "IN", 2);
    snprintf(n, sizeof n, "%3d", game_percent(g));
    memcpy(t + 25, n, 3);
    t[28] = '%';
    memcpy(t + 31, "TIME", 4);
    t[36] = (char)('0' + g->clock_min % 10);
    t[37] = '-';
    t[38] = (char)('0' + g->clock_sec / 10);
    t[39] = (char)('0' + g->clock_sec % 10);
    draw_text(scr, gd, 0, t);
}

/* a slot's number: two digits at (16 * slot + 4, 177), colour 3 on 0; 0 is a
 * block of colour 3 (762Ah) */
static void draw_number(uint8_t *scr, const GameData *gd, int slot, int v)
{
    int x = 16 * slot + 4, y = VIEW_H + 17;
    if (!v) { fill(scr, x, y, 8, 8, 3); return; }
    int t = v / 10, u = v % 10;
    if (t > 9) t = 9;
    const Image *a = &gd->pan_digit[2 * t], *b = &gd->pan_digit[2 * u + 1];
    for (int j = 0; j < 8; j++)
        for (int i = 0; i < 4; i++) {
            put(scr, x + i, y + j, a->px[j * 8 + 4 + i] ? 3 : 0);
            put(scr, x + 4 + i, y + j, b->px[j * 8 + i] ? 3 : 0);
        }
}

/* the minimap at (208, 178): the level as 104 x 20, a pixel for each 16
 * columns and 8 rows, set when more than 8 of the 16 are terrain (796Fh),
 * a row down; the lemmings as dots, the view as a box (7A5Ah, 6FE2h) */
static void draw_minimap(uint8_t *scr, const Game *g)
{
    const int X = 208, Y = VIEW_H + 18;
    for (int c = 0; c < 104; c++) {
        put(scr, X + c, Y, 0);
        for (int r = 0; r < 19; r++) {
            int n = 0, row = 16 + 8 * r;
            if (r < 18 && row < LEVEL_H)
                for (int k = 0; k < 16; k++) n += (g->lv->terrain[row][c * 16 + k] & 8) != 0;
            put(scr, X + c, Y + 1 + r, n >= 9 ? 7 : 0);
        }
    }
    for (int i = 0; i < g->released; i++) {
        const Lemming *l = &g->lem[i];
        if (l->gone == 0xFF || l->y < 32 || l->y >= 176 || l->x < 0 || l->x / 16 >= 104) continue;
        put(scr, X + l->x / 16, Y + (l->y - 32) / 8 + 1, 2);
    }
    int bx = g->scroll / 16;
    for (int c = 0; c < 24 && bx + c < 104; c++) {
        put(scr, X + bx + c, Y, 3);
        put(scr, X + bx + c, Y + 19, 3);
        if (c == 0 || c == 23)
            for (int r = 1; r < 19; r++) put(scr, X + bx + c, Y + r, 3);
    }
}

void render_level(uint8_t *scr, const GameData *gd, const Game *g)
{
    const Level *lv = g->lv;
    const Style *st = &gd->style[lv->style];
    for (int y = 0; y < VIEW_H; y++)
        memcpy(scr + y * SCREEN_W, &lv->terrain[y][g->scroll], SCREEN_W);
    for (int i = 0; i < 32; i++) {
        const Object *o = &lv->obj[i];
        if (o->type == 0xFF) continue;
        const ObjType *t = &st->obj[o->type];
        if (o->show < t->frames)
            draw_object(scr, o, &t->frame[o->show], g->scroll);
    }
    for (int i = 0; i < g->released; i++) {
        const Lemming *l = &g->lem[i];
        if (l->gone == 0xFF) continue;
        draw_overlay(scr, gd, g, l);
        if (l->anim == A_EXPLODE && l->frame) continue;     /* (the explosion: its frame 0 only) */
        int f = lemming_frame(l);
        if (l->anim == A_EXPLODE) f = A_EXPLODE;
        if (f < 0 || f >= gd->nframes) continue;
        draw_image(scr, &gd->frame[f], l->x + l->ox - g->scroll, l->y + l->oy - 16, 0, VIEW_H);
    }
    memcpy(scr + VIEW_H * SCREEN_W, gd->panel.px, (size_t)SCREEN_W * 40);
    draw_status(scr, gd, g);
    for (int b = 0; b < 10; b++)
        draw_number(scr, gd, b, b == 0 ? g->rel_rate_min : b == 1 ? g->rel_rate : g->skills[b - 2]);
    int s = g->sel_skill * 16;      /* the selected skill's box, colour 3 (780Dh) */
    fill(scr, s, VIEW_H + 16, 16, 1, 3);
    fill(scr, s, VIEW_H + 39, 16, 1, 3);
    fill(scr, s, VIEW_H + 17, 1, 22, 3);
    fill(scr, s + 15, VIEW_H + 17, 1, 22, 3);
    draw_minimap(scr, g);
}

/* the cursor at its hot spot: a cross, or a box over a lemming */
void render_cursor(uint8_t *scr, int cx, int cy, int box)
{
    if (box) {
        for (int i = -7; i <= 7; i++) {
            if (i > -4 && i < 4) continue;
            put(scr, cx + i, cy - 7, 3); put(scr, cx + i, cy + 7, 3);
            put(scr, cx - 7, cy + i, 3); put(scr, cx + 7, cy + i, 3);
        }
        return;
    }
    for (int i = 2; i <= 6; i++) {
        put(scr, cx + i, cy, 3); put(scr, cx - i, cy, 3);
        put(scr, cx, cy + i, 3); put(scr, cx, cy - i, 3);
    }
}

void palette_argb(const uint8_t *pal6, int sub, int cap, uint32_t *argb)
{
    for (int i = 0; i < 16; i++) {
        uint32_t c[3];
        for (int k = 0; k < 3; k++) {
            int v = pal6[3 * i + k] - sub;
            if (v < 0) v = 0;
            if (v > cap) v = cap;
            c[k] = (uint32_t)v * 255u / 63;
        }
        argb[i] = 0xFF000000u | c[0] << 16 | c[1] << 8 | c[2];
    }
}

void render_palette(const Level *lv, uint32_t *argb)
{
    palette_argb(&lv->pal6[0][0], 0, 63, argb);
}

/* ------------------------------------------------------------ the menus' screens */

/* the brown background: the 320 x 104 tile over and over from line top down
 * (black above), its last 8 columns black */
void render_menu_bg(uint8_t *scr, const GameData *gd, int top)
{
    const Image *t = &gd->menu_tile;
    for (int y = 0; y < MENU_H; y++)
        for (int x = 0; x < MENU_W; x++)
            scr[y * MENU_W + x] = x < 632 && y >= top ? t->px[(y - top) % t->h * t->w + x % t->w] : 0;
}

/* 4D4Dh: (column 1-40, row, a byte, letters to a CR), again until column 0;
 * the byte 0: the letters' colour 0 see-through, else drawn too */
void render_text(uint8_t *scr, const GameData *gd, const uint8_t *text, int ds)
{
    int i = ds - MENU_TEXT_DS;
    while (i >= 0 && i + 3 < MENU_TEXT_LEN && text[i]) {
        int col = text[i] - 1, row = text[i + 1], opaque = text[i + 2];
        i += 3;
        for (; i < MENU_TEXT_LEN && text[i] != 13; i++, col++) {
            int c = text[i];
            if (c < 33 || c > 126) {
                if (opaque)
                    for (int y = 0; y < 16; y++)
                        for (int x = 0; x < 16; x++) {
                            int X = col * 16 + x, Y = row * 16 + y;
                            if (X < MENU_W && Y < MENU_H) scr[Y * MENU_W + X] = 0;
                        }
                continue;
            }
            const Image *g = &gd->menu_font[c - 33];
            for (int y = 0; y < 16; y++)
                for (int x = 0; x < 16; x++) {
                    int X = col * 16 + x, Y = row * 16 + y, p = g->px[y * 16 + x];
                    if (X < MENU_W && Y < MENU_H && (p || opaque)) scr[Y * MENU_W + X] = (uint8_t)p;
                }
        }
        i++;
    }
}

/* a number in 3 places from the left (4B68h), then '%' after it if pct (4B5Ch) */
static void put_num(uint8_t *text, int ds, int n, int pct)
{
    uint8_t *p = text + ds - MENU_TEXT_DS;
    memset(p, ' ', pct ? 4 : 3);
    char b[8];
    int k = snprintf(b, sizeof b, "%d", n);
    memcpy(p, b, (size_t)k);
    if (pct) p[k] = '%';
}

void render_results(uint8_t *scr, const GameData *gd, const Results *r, int in_type)
{
    static uint8_t text[MENU_TEXT_LEN];
    memcpy(text, gd->text, sizeof text);
    render_menu_bg(scr, gd, 0);
    render_text(scr, gd, text, r->time_up ? 0x4C19 : 0x4C2E);
    put_num(text, 0x4C5D, r->pct, 1);
    put_num(text, 0x4C71, r->need, 1);
    render_text(scr, gd, text, 0x4C4E);
    static const uint16_t VERDICT[9] = { 0x4F33, 0x4F77, 0x4FBC, 0x5003, 0x504E, 0x5091, 0x50DE, 0x512C, 0x517A };
    static const uint16_t RETRY[3] = { 0x4CD3, 0x4CFE, 0x4D20 }, NEXT[3] = { 0x4D75, 0x4DA0, 0x4DC2 },
                          MENU[3] = { 0x4C77, 0x4C9D, 0x4CB9 };
    render_text(scr, gd, text, VERDICT[r->verdict]);
    if (r->passed && r->code[0]) {
        put_num(text, 0x4D5D, r->next % 30 + 1, 0);
        memcpy(text + 0x4D68 - MENU_TEXT_DS, r->code, 10);
        render_text(scr, gd, text, 0x4D3F);
        render_text(scr, gd, text, NEXT[in_type]);
    } else
        render_text(scr, gd, text, RETRY[in_type]);
    render_text(scr, gd, text, MENU[in_type]);
}

void render_congrats(uint8_t *scr, const GameData *gd, int in_type)
{
    static const uint16_t CONT[3] = { 0x4BA0, 0x4BC3, 0x4BE5 };
    render_menu_bg(scr, gd, 0);
    render_text(scr, gd, gd->text, 0x51CB);
    render_text(scr, gd, gd->text, CONT[in_type]);
}
