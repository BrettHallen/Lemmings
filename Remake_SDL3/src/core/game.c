/* Lemmings (1991) - SDL3 desktop remake
 * game.c: the game's own rules, ported routine by routine from VGALEMMI.EXE
 * by way of the Next engine (Remake_Spectrum_Next/Engine/src/game.asm and
 * skills.asm, which match the original tick for tick). Each routine gives
 * the original's address (Original_IBM/docs/gameplay_mechanics.md says what
 * they do).
 *
 * Positions are the game's: x 0-1663, y = the row of the feet + 16. A
 * terrain pixel with bit 3 set is solid, as the game's colours 8-15 are in
 * its video memory. The arithmetic keeps to the original's widths (bytes
 * and 16-bit words) where it matters. */
#include "game_int.h"
#include <string.h>

#define KEEP 0x7F
static const AnimSet an_walk    = { A_WALK,    -8, -10, 9, 0 };
static const AnimSet an_fall    = { A_FALL,    -8, -10, 4, 0 };
static const AnimSet an_float   = { A_FLOAT,   KEEP, -16, 8, 0xFF };
static const AnimSet an_splat   = { A_SPLAT,   KEEP, KEEP, 0, 0 };
static const AnimSet an_exit    = { A_EXIT,    -8, -13, 0, 0xFF };
static const AnimSet an_drown   = { A_DROWN,   -8, -10, 0, 0 };
static const AnimSet an_fry     = { A_FRY,     -8, -14, 0, 0xFF };
const AnimSet an_dig     = { A_DIG,     -8, -12, 0, 0xFF };
const AnimSet an_build   = { A_BUILD,   -8, -13, 16, 0xFF };
const AnimSet an_block   = { A_BLOCK,   -8, -10, 0, 0 };
const AnimSet an_bash    = { A_BASH,    -8, -10, 32, 0xFF };
const AnimSet an_mine    = { A_MINE,    -8, -13, 24, 0xFF };
static const AnimSet an_ohno    = { A_OHNO,    -8, -10, 0, 0 };
static const AnimSet an_explode = { A_EXPLODE, -16, -25, 0, 0 };
static const AnimSet an_shrug   = { A_SHRUG,   -8, -10, 8, 0 };
static const AnimSet an_hoist   = { A_HOIST,   KEEP, KEEP, 8, KEEP };

void sfx(Game *g, int n)
{
    if (g->snd_opt) g->snd_eff = n;
}

/* frame 0, and only the climber flag kept */
void lem_set(Lemming *l, const AnimSet *a)
{
    l->anim = a->first;
    if (a->ox != KEEP) l->ox = a->ox;
    if (a->oy != KEEP) l->oy = a->oy;
    l->nfr = a->nfr;
    if (a->r2a != KEEP) l->r2a = a->r2a;
    l->frame = 0;
    l->flags &= 1;
}

/* ------------------------------------------------------------ the terrain (terrain.asm) */

/* the terrain's pixel at (x, row): x past the right edge is the next row's
 * left, before the left edge the row before's right, as in the original's
 * video memory; rows outside the level: none (NULL) */
static uint8_t *terr_addr(const Game *g, int x, int row)
{
    x = (int16_t)x;
    row = (int16_t)row;
    while (x < 0) { x += LEVEL_W; row--; }
    while (x >= LEVEL_W) { x -= LEVEL_W; row++; }
    if (row < 0 || row >= LEVEL_H) return NULL;
    return &g->lv->terrain[row][x];
}

int terr_px(const Game *g, int x, int row)
{
    const uint8_t *p = terr_addr(g, x, row);
    return p ? *p & 8 : 0;
}

/* n pixels from (x, row) made air (the digger, 5EBAh): whether any was solid */
static int erase_run(Game *g, int x, int row, int n)
{
    int any = 0;
    for (int i = 0; i < n; i++) {
        uint8_t *p = terr_addr(g, x + i, row);
        if (!p) continue;
        any |= *p;
        *p = 0;
    }
    return any & 8;
}

/* a brick: 6 pixels from (x, row) made solid, colour + 8 (5F0Fh) */
static void brick_run(Game *g, int x, int row)
{
    for (int i = 0; i < 6; i++) {
        uint8_t *p = terr_addr(g, x + i, row);
        if (p) *p |= 8;
    }
}

/* a mask's pixels taken away at (x, row) */
static void cut_item(Game *g, const Image *m, int x, int row)
{
    for (int c = 0; c < m->w; c++)
        for (int r = 0; r < m->h; r++) {
            if (m->px[r * m->w + c] != 1) continue;
            uint8_t *p = terr_addr(g, x + c, row + r);
            if (p) *p = 0;
        }
}

/* the row of the feet, y - 16, 0 above the level (terrain_at_lemming 5DC6h) */
static int base_row(const Lemming *l)
{
    int r = (int16_t)(l->y - 16);
    return r < 0 ? 0 : r;
}

static int lt180(int v) { return (int16_t)v < 180; }

static void gone(Lemming *l) { l->gone = 0xFF; }

static void x_step(Lemming *l) { l->x = (int16_t)(l->x + l->dir); }

/* outside 16-1663 (x_out), or 17-1663 (x_out17) */
static int x_out(int x, int lo)
{
    x = (int16_t)x;
    return x < lo || x >= LEVEL_W;
}

/* ------------------------------------------------------------ the trigger map (2EC0h) */

/* the cell at (x, y): -1 if there's none (cell_xy) */
int cell_xy(int x, int y)
{
    int r = (int16_t)(y - 16);
    if (r < 0) return -1;
    r >>= 2;
    if (r >= TRIG_H) return -1;
    return (r * TRIG_W + ((uint16_t)x >> 2)) & 0xFFFF;
}

/* cell's effect (0-15), 0 where there's none */
int cell_type(const Game *g, int cell)
{
    if (cell < 0 || cell >= TRIG_W * TRIG_H) return 0;
    return g->lv->trig[cell] & 15;
}

static int cell_type_here(const Game *g, const Lemming *l)
{
    return cell_type(g, cell_xy(l->x, l->y));
}

static uint8_t trig_cell(const Game *g, unsigned cell)
{
    return cell < TRIG_W * TRIG_H ? g->lv->trig[cell] : 0;
}

void after_move(Game *g, Lemming *l)
{
    int y = l->y;
    if (y >= 176 || y - 16 < 0)     /* (above the level: the game reads before its map) */
        return;
    unsigned cell = (unsigned)((y - 16) >> 2) * TRIG_W + ((uint16_t)l->x >> 2);
    uint8_t c = trig_cell(g, cell);
    l->under = c;
    int ah = (int)cell - 0x340 + 2 * l->dir;     /* 2 rows up, 2 cells ahead */
    l->ahead = (int16_t)ah < 0 ? 0 : trig_cell(g, (unsigned)ah);
    switch (c & 15) {
    case 1:                         /* an exit, not while falling */
        if (l->st & ST_FALL) return;
        l->st = ST_EXIT;
        sfx(g, 16);
        lem_set(l, &an_exit);
        return;
    case 2:                         /* a blocker's left side turns those going right */
        if (l->dir == -1) return;
        l->dir = (int8_t)-l->dir;
        return;
    case 3:                         /* its right side turns those going left */
        if (l->dir == 1) return;
        l->dir = (int8_t)-l->dir;
        return;
    case 4: {                       /* a trap that isn't moving takes the lemming */
        Object *o = &g->lv->obj[c >> 4];
        if (o->anim & 2) return;
        o->anim |= 2;
        gone(l);
        if (o->sound) sfx(g, o->sound);
        return;
    }
    case 5:                         /* water */
        if (l->st & ST_DROWN) return;
        l->st = ST_DROWN;
        sfx(g, 17);
        lem_set(l, &an_drown);
        return;
    case 6:                         /* fire */
        if (l->st & ST_FRY) return;
        l->st = ST_FRY;
        sfx(g, 13);
        lem_set(l, &an_fry);
        return;
    }
}

/* y = v, but not above the top: there y = 9 - the frame's offset, and turn (2148h) */
void set_y_top(Game *g, Lemming *l, int v)
{
    l->y = (int16_t)v;
    if ((int16_t)(l->oy + v) < 11) {
        l->y = (int16_t)(9 - l->oy);
        l->dir = (int8_t)-l->dir;
        l->st &= (uint16_t)~ST_JUMP;
    }
    after_move(g, l);
}

/* y = v: gone at 180 or more, else the trigger map (20D6h) */
static void set_y(Game *g, Lemming *l, int v)
{
    l->y = (int16_t)v;
    if (!lt180(l->y)) { gone(l); return; }
    after_move(g, l);
}

static void to_walker(Lemming *l)
{
    l->st = 0;
    lem_set(l, &an_walk);
}

static void to_faller(Lemming *l)
{
    lem_set(l, &an_fall);
    l->fall = 3;
}

/* ------------------------------------------------------------ walking (2047h) */

static void walker(Game *g, Lemming *l)
{
    l->frame = (l->frame + 1) & 7;
    x_step(l);
    int x = l->x;
    if (x < 16 || x >= LEVEL_W) {
        l->dir = (int8_t)-l->dir;
        after_move(g, l);
        return;
    }
    int row = base_row(l);
    if (!terr_px(g, x, row)) {      /* no terrain at the feet: down onto ground 1-3 rows below */
        int y = l->y;
        for (int k = 1; k <= 3; k++)
            if (terr_px(g, x, row + k)) {
                l->y = (int16_t)(y + k);
                goto sety;
            }
        l->st |= ST_FALL;           /* none: falling, already 4 rows lower */
        lem_set(l, &an_fall);
        l->fall = 3;
        l->y = (int16_t)(y + 4);
    sety:
        if (!lt180(l->y)) { gone(l); return; }
        after_move(g, l);
        return;
    }
    int y = l->y;                   /* terrain at the feet: the free rows above it */
    for (int k = 1; k <= 7; k++) {
        if (!terr_px(g, x, row - k)) {
            if (k <= 3)             /* 1-2 up: walk up */
                set_y_top(g, l, y - (k - 1));
            else {                  /* 3-6 up: jump (2169h) */
                l->st |= ST_JUMP;
                l->frame = 8;
                set_y_top(g, l, y - 2);
            }
            return;
        }
    }
    if (l->flags & 1) {             /* a wall: climbers climb (2179h) */
        l->frame = 0;
        l->anim = A_CLIMB;
        l->st |= ST_CLIMB;
        l->ox = -8;
        l->oy = -12;
        l->r2a = 0xFF;
        l->nfr = 8;
    } else
        l->dir = (int8_t)-l->dir;
    after_move(g, l);
}

/* jumping a 3-6 pixel step: up 2 rows a tick until there's room (23BFh) */
static void jumper(Game *g, Lemming *l)
{
    int row = base_row(l), y = l->y;
    for (int k = 1; k <= 2; k++)
        if (!terr_px(g, l->x, row - k)) {
            l->st &= (uint16_t)~ST_JUMP;
            l->frame = 0;
            set_y_top(g, l, y - k + 1);
            return;
        }
    set_y_top(g, l, y - 2);
}

/* ------------------------------------------------------------ falling (21B0h) */

static void faller(Game *g, Lemming *l)
{
    l->frame = (l->frame + 1) & 3;
    if (l->fall >= 17 && l->floater) {      /* a floater opens the umbrella after 16 rows */
        l->st = ST_FLOAT;
        l->flt = 0;
        lem_set(l, &an_float);
        after_move(g, l);
        return;
    }
    int row = base_row(l), y = l->y;
    for (int k = 0; k < 3; k++) {
        if (terr_px(g, l->x, row + k)) {    /* landed: more than 60 rows is a splat */
            l->y = (int16_t)(y + k);
            if (l->fall >= 61) {
                sfx(g, 8);
                l->st = ST_SPLAT;
                l->dir = 0;
                l->bomb = 0;
                lem_set(l, &an_splat);
            } else {
                l->st = 0;
                lem_set(l, &an_walk);
            }
            after_move(g, l);
            return;
        }
        if (k < 2 && !lt180(y + k + 1)) { gone(l); return; }
    }
    l->fall = (uint8_t)(l->fall + 3);       /* none: 3 rows down */
    l->y = (int16_t)(y + 3);
    if (!lt180(l->y)) { gone(l); return; }
    after_move(g, l);
}

/* floating (2A6Dh): the frame and the drop from the table, a pair a tick; the
 * drops of 1-3 stop on the ground, and a floater never splats */
static void floater(Game *g, Lemming *l)
{
    static const int8_t flt_start[16] = { 1, 3, 2, 3, 3, 3, 5, 3, 5, -1, 5, 0, 5, 1, 5, 1 };
    static const int8_t flt_cycle[16] = { 5, 2, 6, 2, 7, 2, 7, 2, 6, 2, 5, 2, 4, 2, 4, 2 };
    const int8_t *t;
    int a;
    if (l->flt < 16) { t = flt_start; a = l->flt; }
    else { t = flt_cycle; a = ((l->flt & 0xFF) - 16) & 15; }
    l->flt = (uint16_t)(l->flt + 2);
    l->frame = (uint8_t)t[a];
    int drop = t[a + 1];
    if (drop < 1 || drop > 3) {             /* -1, 0: moved without a look */
        set_y(g, l, l->y + drop);
        return;
    }
    int row = base_row(l), y = l->y;
    for (int k = 0; k < drop; k++) {
        if (terr_px(g, l->x, row + k)) {
            l->y = (int16_t)(y + k);
            to_walker(l);
            after_move(g, l);
            return;
        }
    }
    set_y(g, l, y + drop);
}

/* ------------------------------------------------------------ the ends */

static void splatter(Lemming *l)            /* 16 frames, then gone (22DFh) */
{
    l->frame = (l->frame + 1) & 15;
    if (!l->frame) gone(l);
}

static void drowner(Game *g, Lemming *l)    /* drifting on while there's no wall 8 px ahead (22F5h) */
{
    l->frame = (l->frame + 1) & 15;
    if (!l->frame) { gone(l); return; }
    if (terr_px(g, l->x + 8 * l->dir, l->y - 16))
        return;
    l->x = (int16_t)(l->x + l->dir);
}

static void exiter(Game *g, Lemming *l)     /* 8 frames, then saved (2326h) */
{
    l->frame = (l->frame + 1) & 7;
    if (l->frame) return;
    g->saved++;
    gone(l);
}

static void fried(Lemming *l)               /* 14 frames, then gone (2340h) */
{
    l->frame++;
    if (l->frame == 14) gone(l);
}

/* ------------------------------------------------------------ the bomb (2E04h) */

/* state |= 2: the explosion's frame, 15 at +22h (0 if falling) (2E63h) */
static void explode_set(Game *g, Lemming *l)
{
    sfx(g, 12);
    l->st |= ST_EXPLODE;
    lem_set(l, &an_explode);
    l->part = 15;
    if (l->st & ST_FALL) l->part = 0;
}

/* the countdown: 1 when it has run out this tick (and nothing else moves the lemming) */
static int bomb_countdown(Game *g, Lemming *l)
{
    if (--l->bomb) return 0;
    if ((l->st & ST_FALL) || (l->st & (ST_FLOAT | ST_DROWN | ST_FRY))) {
        explode_set(g, l);          /* falling, floating, drowning or burning: it goes off now */
        return 1;
    }
    l->st |= ST_OHNO;               /* otherwise "oh no" first */
    sfx(g, 5);
    lem_set(l, &an_ohno);
    return 1;
}

/* "oh no": 16 ticks, falling up to 3 rows a tick meanwhile, then the explosion (2D0Fh) */
static void oh_no(Game *g, Lemming *l)
{
    l->frame = (l->frame + 1) & 15;
    if (!l->frame) { explode_set(g, l); return; }
    int row = base_row(l), y = l->y;
    for (int k = 0; k < 3; k++)
        if (terr_px(g, l->x, row + k)) { set_y(g, l, y + k); return; }
    set_y(g, l, y + 3);
}

/* the 3 x 3 trigger cells from (x - 4, y - 6) back as they were (283Bh) */
void blocker_release(Game *g, Lemming *l)
{
    int base = cell_xy(l->x - 4, l->y - 6);
    if (base < 0) return;
    for (int r = 0; r < 3; r++)
        for (int c = 0; c < 3; c++) {
            int cell = base + r * TRIG_W + c;
            if (cell < TRIG_W * TRIG_H) g->lv->trig[cell] = l->cells[r * 3 + c];
        }
}

/* the explosion: frame 1 takes the terrain away (not over steel or water),
 * frame 52 the lemming (2350h) */
static void exploder(Game *g, Lemming *l)
{
    l->frame++;
    if (l->frame == 52) { gone(l); return; }
    if (l->frame != 1) return;
    if (l->st & ST_BLOCK) blocker_release(g, l);
    int t = cell_type_here(g, l);
    if (t == 9 || t == 5) return;
    cut_item(g, &g->gd->mask[MASK_EXPLODE], l->x - 8, l->y - 30);
}

/* a builder out of bricks: 8 frames, then a walker (2DB5h) */
static void shrugger(Game *g, Lemming *l)
{
    l->frame = (l->frame + 1) & 7;
    if (l->frame) return;
    to_walker(l);
    after_move(g, l);
}

/* ------------------------------------------------------------ digging (23F3h) */

/* a row of 9 pixels every 8 ticks, the lemming a row lower each time */
static void digger(Game *g, Lemming *l)
{
    if (l->frame == 0x11) {         /* just given the skill: the two rows above first */
        int r = (int16_t)(l->y - 18);
        if (r < 0) r = 0;
        int x = l->x + l->ox + 4;
        erase_run(g, x, r, 9);
        erase_run(g, x, r + 1, 9);
        l->frame = 0;
    } else {
        l->frame = (l->frame + 1) & 15;
        if (l->frame && l->frame != 8) return;
    }
    int row = base_row(l);          /* (the row of the feet, as it was) */
    l->y = (int16_t)(l->y + 1);
    if (!lt180(l->y)) { gone(l); return; }
    if (!erase_run(g, l->x + l->ox + 4, row, 9)) {
        l->st = (uint16_t)((l->st & ~(uint16_t)ST_DIG) | ST_FALL);   /* nothing was there: falling */
        to_faller(l);
        after_move(g, l);
        return;
    }
    if (cell_type_here(g, l) == 9) {   /* steel under it now: a walker again */
        sfx(g, 10);
        to_walker(l);
    }
    after_move(g, l);
}

/* ------------------------------------------------------------ climbing (254Fh) */

static void climb_back(Game *g, Lemming *l)     /* falling, turned round, 2 pixels back */
{
    l->st = (uint16_t)((l->st & ~(uint16_t)ST_CLIMB) | ST_FALL);
    to_faller(l);
    l->dir = (int8_t)-l->dir;
    l->x = (int16_t)(l->x + 2 * l->dir);
    after_move(g, l);
}

/* frames 4-7: a row up, falling off backwards at the top or under an
 * overhang; frames 0-3: over the top when the wall ends */
static void climber(Game *g, Lemming *l)
{
    l->frame = (l->frame + 1) & 7;
    if (l->frame >= 4) {
        l->y = (int16_t)(l->y - 1);
        if ((uint16_t)(l->oy + l->y) < 11) { climb_back(g, l); return; }
        if (terr_px(g, l->x - l->dir, base_row(l) - 8)) { climb_back(g, l); return; }
        after_move(g, l);
        return;
    }
    int r = (int16_t)(l->y - l->frame - 23);    /* is the wall still there, 7 + frame rows up? */
    if (r < 0) r = 0;
    if (terr_px(g, l->x, r)) { after_move(g, l); return; }
    int v = l->y + 2 - l->frame;                /* no: hoisting */
    l->st = (uint16_t)((l->st & ~(uint16_t)ST_CLIMB) | ST_HOIST);
    lem_set(l, &an_hoist);
    set_y_top(g, l, v);
}

/* 2 rows up on frames 1-4, a walker after 8 (2637h) */
static void hoister(Game *g, Lemming *l)
{
    l->frame = (l->frame + 1) & 7;
    if (!l->frame) { to_walker(l); set_y_top(g, l, l->y); return; }
    if (l->frame >= 5) return;
    set_y_top(g, l, l->y - 2);
}

/* ------------------------------------------------------------ building (2693h) */

static void build_stop(Game *g, Lemming *l, int turn)
{
    if (turn) l->dir = (int8_t)-l->dir;
    to_walker(l);
    set_y_top(g, l, l->y);
}

/* 16 frames a brick: the brick on frame 9, a step up and on on frame 0 */
static void builder(Game *g, Lemming *l)
{
    l->frame = (l->frame + 1) & 15;
    if (l->frame == 10) {           /* with 3 bricks or fewer left: a click (26A2h) */
        if (l->bricks < 4) sfx(g, 18);
        after_move(g, l);
        return;
    }
    if (l->frame == 9) {            /* the brick: 6 pixels from x (x - 4 facing left), row y - 17 (5F0Fh) */
        int x = l->x + l->ox + 8 + (l->dir < 0 ? -4 : 0);
        int r = (int16_t)(l->y - 17);
        brick_run(g, x, r < 0 ? 0 : r);
        return;
    }
    if (l->frame) { after_move(g, l); return; }
    x_step(l);                      /* x += direction, y - 1 */
    l->y = (int16_t)(l->y - 1);
    if (x_out(l->x, 17)) { build_stop(g, l, 1); return; }
    if (terr_px(g, l->x, base_row(l) - 1)) { build_stop(g, l, 1); return; }   /* the head would hit terrain */
    x_step(l);                      /* and again */
    if (terr_px(g, l->x, base_row(l) - 1)) { build_stop(g, l, 1); return; }
    if (--l->bricks == 0) {         /* out of bricks: a shrug for 8 ticks */
        l->st = 0;
        lem_set(l, &an_shrug);
        l->flags |= 0x80;
        set_y_top(g, l, l->y);
        return;
    }
    if (terr_px(g, l->x + 2 * l->dir, base_row(l) - 9)) { build_stop(g, l, 1); return; }
    if (x_out(l->x, 17)) { build_stop(g, l, 1); return; }
    int top = (int16_t)(l->y + l->oy);  /* at the top of the level: stop, facing on */
    if (top < 0 || top < 11) { build_stop(g, l, 0); return; }
    after_move(g, l);
}

/* ------------------------------------------------------------ blocking (27E8h) */

/* standing; a walker again when the ground goes, and the cells given back */
static void blocker(Game *g, Lemming *l)
{
    l->frame = (l->frame + 1) & 15;
    if (terr_px(g, l->x, base_row(l))) return;
    to_walker(l);
    blocker_release(g, l);
}

/* ------------------------------------------------------------ bashing (287Dh) */

static void bash_turn(Game *g, Lemming *l)
{
    l->dir = (int8_t)-l->dir;
    to_walker(l);
    after_move(g, l);
}

/* a trigger cell (0-15) ahead: steel turns the lemming round, one-way 7 (to
 * the left) a lemming going right, one-way 8 (to the right) one going left;
 * then the trigger map */
static void one_way(Game *g, Lemming *l, int a)
{
    if (a == 9) { sfx(g, 10); bash_turn(g, l); return; }
    if (a == 7 && l->dir >= 0) { bash_turn(g, l); return; }
    if (a == 8 && l->dir < 0) { bash_turn(g, l); return; }
    after_move(g, l);
}

/* 32 frames, two strokes: the mask on frames 2-5 of each, 5 pixels on in
 * frames 11-15; after the first stroke's cut, nothing 8-11 pixels ahead at
 * y - 22 ends it */
static void basher(Game *g, Lemming *l)
{
    l->frame = (l->frame + 1) & 31;
    int f = l->frame & 15;
    if (f < 11) {
        if (f < 2 || f >= 6) return;
        int m = (l->dir < 0 ? MASK_BASH_L : MASK_BASH_R) + f - 2;      /* (5FACh) */
        cut_item(g, &g->gd->mask[m], l->x + l->ox, l->y + l->oy - 16);
        if (l->frame != 5) return;
        int x = l->x + 8 * l->dir;
        for (int k = 0; k < 4; k++, x += l->dir)
            if (terr_px(g, x, l->y - 22)) return;
        to_walker(l);               /* nothing to bash */
        return;
    }
    x_step(l);
    if (x_out(l->x, 16)) { bash_turn(g, l); return; }
    int row = base_row(l), y = l->y;
    for (int k = 0; k < 3; k++) {   /* ground within 3 rows, or falling */
        if (terr_px(g, l->x, row + k)) {
            int cell = cell_xy(l->x, l->y);  /* the cell 2 up and 2 ahead: steel, or one-way against it */
            int a = 0;
            if (cell >= 0)
                a = cell_type(g, (int)(uint16_t)(cell - 0x340 + 2 * l->dir));
            one_way(g, l, a);
            return;
        }
        l->y = (int16_t)(y + k + 1);
    }
    l->st |= ST_FALL;
    to_faller(l);
    l->st &= (uint16_t)~ST_BASH;
    after_move(g, l);
}

/* ------------------------------------------------------------ mining (2B35h) */

/* 24 frames: the mask on frames 1-2, a row down on 0, 2 pixels on (and a
 * row down) on frame 3, 2 more on frame 15 */
static void miner(Game *g, Lemming *l)
{
    l->frame++;
    if (l->frame == 24) l->frame = 0;
    int f = l->frame;
    if (f == 0) { set_y(g, l, l->y + 1); return; }
    if (f != 15 && f != 3) {
        if (f > 3) return;
        int m = (l->dir < 0 ? MASK_MINE_L : MASK_MINE_R) + f - 1;     /* (606Bh) */
        int x = l->x, y = l->y;
        if (f == 2) { y++; x += l->dir; }
        cut_item(g, &g->gd->mask[m], x + l->ox, l->oy + y - 16);
        return;
    }
    x_step(l);
    if (x_out(l->x, 16)) { bash_turn(g, l); return; }
    x_step(l);
    if (x_out(l->x, 16)) { bash_turn(g, l); return; }
    if (f == 3) {
        l->y = (int16_t)(l->y + 1);
        if (!lt180(l->y)) { gone(l); return; }
    }
    if (!terr_px(g, l->x, base_row(l))) {   /* no ground: falling */
        l->st |= ST_FALL;
        to_faller(l);
        l->st &= (uint16_t)~ST_MINE;
        after_move(g, l);
        return;
    }
    int a = cell_type_here(g, l);   /* the cell it's in: steel, one-way (8 turns either way) */
    if (a == 8) { bash_turn(g, l); return; }
    one_way(g, l, a);
}

/* ------------------------------------------------------------ every lemming (1F19h) */

static void lemming_one(Game *g, Lemming *l)
{
    if (l->gone == 0xFF)
        return;
    if (l->bomb && bomb_countdown(g, l))
        return;
    if (l->flags & 0x80) { shrugger(g, l); return; }
    uint16_t s = l->st;             /* the state bits, in the game's order (1F5Eh) */
    if (!s) walker(g, l);
    else if (s & ST_EXPLODE) exploder(g, l);
    else if (s & ST_OHNO) oh_no(g, l);
    else if (s & ST_FALL) faller(g, l);
    else if (s & ST_FLOAT) floater(g, l);
    else if (s & ST_SPLAT) splatter(l);
    else if (s & ST_JUMP) jumper(g, l);
    else if (s & ST_DIG) digger(g, l);
    else if (s & ST_CLIMB) climber(g, l);
    else if (s & ST_HOIST) hoister(g, l);
    else if (s & ST_BUILD) builder(g, l);
    else if (s & ST_BLOCK) blocker(g, l);
    else if (s & ST_BASH) basher(g, l);
    else if (s & ST_MINE) miner(g, l);
    else if (s & ST_DROWN) drowner(g, l);
    else if (s & ST_EXIT) exiter(g, l);
    else if (s & ST_FRY) fried(l);
    else after_move(g, l);
}

/* the nuke (1FF8h): one more lemming gets a bomb each tick, in order */
static void nuke_step(Game *g)
{
    if (!g->nuke) return;
    for (;;) {
        if (g->nuke_idx == g->released) { g->nuke = 0; return; }
        Lemming *l = &g->lem[g->nuke_idx];
        if (l->bomb) break;
        if (l->gone == 0xFF) { g->nuke_idx++; continue; }   /* (the gone don't count as this tick's) */
        if (!(l->st & 3)) l->bomb = 79;
        break;
    }
    g->nuke_idx++;
}

static void update_lemmings(Game *g)
{
    if (g->paused || !g->released)
        return;
    for (int i = 0; i < g->released; i++)
        lemming_one(g, &g->lem[i]);
    nuke_step(g);
}

/* ------------------------------------------------------------ the release (30A6h) */

void rr_interval(Game *g)
{
    g->rel_int = ((uint8_t)(99 - g->rel_rate) >> 1) + 4;
}

static void release(Game *g)
{
    if (g->paused || !g->open)
        return;
    g->rel_count = (g->rel_count - 1) & 0xFF;
    if (g->rel_count)
        return;
    g->rel_count = g->rel_int;
    if (g->released == g->total)
        return;
    Lemming *l = &g->lem[g->released];
    memset(l, 0, sizeof *l);
    l->x = g->lv->drop[g->released & 3][0];
    l->y = g->lv->drop[g->released & 3][1];
    l->dir = 1;
    l->st = ST_FALL;
    l->fall = 3;
    lem_set(l, &an_fall);
    g->released++;
}

/* ------------------------------------------------------------ the objects (7C0Ah) */

static void animate_objects(Game *g)
{
    for (int i = 0; i < 32; i++) {
        Object *o = &g->lv->obj[i];
        if (o->type == 0xFF) continue;
        if (o->type == 1 && !g->open) continue;     /* trapdoors wait for tick 35 */
        if (!(o->anim & 2)) continue;
        int f = o->frame + 1;
        if (f == o->nfr) {
            f = 0;
            if (o->anim & 1) o->anim &= (uint8_t)~2;  /* one-shot (traps, trapdoors): stop */
        }
        o->frame = (uint8_t)f;
        o->show = (uint8_t)f;
    }
}

static void count_out(Game *g)
{
    int n = 0;
    for (int i = 0; i < g->released; i++)
        n += g->lem[i].gone != 0xFF;
    g->lems_out = n;
}

/* ------------------------------------------------------------ the level and a tick (0105h) */

void game_start(Game *g, const GameData *gd, Level *lv)
{
    int opt = g->snd_opt, nc = g->nuke_clock, tn = g->tune_n, tx = g->tune_next;
    memset(g, 0, sizeof *g);
    g->snd_opt = opt;
    g->nuke_clock = nc;
    g->tune_n = tn;
    g->tune_next = tx;
    g->gd = gd;
    g->lv = lv;
    g->rel_rate = g->rel_rate_min = lv->release_rate & 0xFF;
    g->total = lv->lemmings > NUM_LEMS ? NUM_LEMS : lv->lemmings;
    g->to_save = lv->to_rescue;
    for (int i = 0; i < 8; i++)
        g->skills[i] = lv->skills[i] > 255 ? 255 : lv->skills[i];
    g->clock_min = lv->minutes & 0xFF;
    g->clock_sec = 0;
    g->clock_div = 17;
    int s = lv->start_x + 16;
    if (s > lv->scroll_hi) s = lv->scroll_hi;
    if (s < lv->scroll_lo) s = lv->scroll_lo;
    g->scroll = s;
    g->rel_count = 20;              /* the first lemming 20 ticks after the trapdoors open */
    rr_interval(g);
    animate_objects(g);             /* (level_init runs it once, 0495h) */
    control_start(g);
    g->seq_on = 1;                  /* the start sequence (sounds, trapdoors, music) */
    g->snd_stop = 1;
    panel_update(g);                /* (39CEh) */
}

/* the level's tune at the start sequence's tick 55 (03ADh): the next of 17 in
 * turn after a level passed, or the special level's own (482Fh) */
static void level_tune(Game *g)
{
    static const uint8_t tunes[17] = { 6, 7, 8, 10, 11, 4, 12, 13, 14, 15, 5, 16, 17, 18, 19, 20, 21 };
    static const uint8_t special[4] = { 1, 9, 3, 2 };
    int t;
    if (g->lv->special)
        t = special[g->lv->special - 1];
    else {
        if (g->tune_next) {
            g->tune_next = 0;
            g->tune_n = g->tune_n + 1 < 17 ? g->tune_n + 1 : 0;
        }
        t = tunes[g->tune_n];
    }
    if (g->snd_opt & 2) g->snd_tune = t;
}

static void start_seq(Game *g)
{
    if (g->tick == 15) sfx(g, 3);
    else if (g->tick == 35) { g->open = 1; sfx(g, 2); }
    else if (g->tick == 55) level_tune(g);
    else if (g->tick > 55) g->seq_on = 0;
}

void game_tick(Game *g)
{
    g->nuke_clock = (g->nuke_clock + 1) & 0xFF;
    g->tick = (g->tick + 1) & 0xFF;
    if (g->over)
        return;
    assign_skill(g);                /* (the lemming found last tick) */
    release(g);
    update_lemmings(g);
    if (!g->paused)
        animate_objects(g);
    count_out(g);
    find_lemming(g);
    panel_update(g);
    assign_skill(g);
    if (g->released == g->total && g->lems_out == 0) {     /* the end (01E7h) */
        g->over = 1;
        g->snd_eff = g->snd_tune = 0;
        g->snd_stop = 1;
    } else if (g->clock_min == 0 && g->clock_sec == 0) {
        g->over = 1;
        g->snd_eff = g->snd_tune = 0;
        g->snd_stop = 1;
    } else if (!g->paused && --g->clock_div == 0) {   /* one clock second = 17 ticks (0213h) */
        g->clock_div = 17;
        if (g->clock_sec) g->clock_sec--;
        else if (g->clock_min) { g->clock_min--; g->clock_sec = 59; }
    }
    if (g->seq_on)
        start_seq(g);
}

int lemming_frame(const Lemming *l)
{
    int f = l->frame;
    if (f >= 16 && l->anim == A_DIG) f = 0;     /* (a digger's 11h, just given the skill) */
    if (l->dir != 1) f += l->nfr;
    return l->anim + f;
}
