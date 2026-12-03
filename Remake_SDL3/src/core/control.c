/* Lemmings (1991) - SDL3 desktop remake
 * control.c: the player's part, as the original's (by way of the Next
 * engine's control.asm): the keys and the panel (handle_input 3E6Fh, run
 * every VGA frame), the lemming under the cursor (3CDEh), giving it the
 * skill (assign_skill 3150h, twice a tick), the panel's state (update_panel
 * 3AC8h: what it shows holds some changes back, so it's part of the game),
 * and the view's scrolling (4085h). */
#include "game_int.h"
#include <string.h>

void control_start(Game *g)
{
    g->sel_skill = 2;
    g->sel_shown = 3;
    g->c84 = 0;
    for (int i = 0; i < 10; i++) {
        g->pan_shown[i] = 0xFF;
        g->pan_c[i] = 0;
    }
    g->latch61 = g->latch62 = 0;
    g->under_n = 0;
    g->sel_idx = g->busy_idx = g->free_idx = -1;
    g->cand = g->busy_ptr = g->free_ptr = 0;
    g->paused = g->pause_tick = 0;
    g->nuke = g->nuke_idx = 0;
    g->scroll_to = 0;
    g->nuke_last = (g->nuke_clock - 100) & 0xFF;     /* (no nuke on a first press) */
    memset(g->name, ' ', 11);
    g->name[11] = 0;
}

/* ------------------------------------------------------------ the keys and the panel (3E6Fh) */

/* the skill (2-9), when the last change has been shown (3F5Ch) */
static void skill_select(Game *g, int s)
{
    if (g->c84) return;
    g->sel_skill = s;
    sfx(g, 1);
}

/* the release rate up to 99, down to the level's own: one change each time
 * the panel has shown the last (403Dh, 4068h) */
static void rr_up(Game *g)
{
    if (g->pan_c[1] || g->rel_rate == 99) return;
    g->rel_rate++;
    rr_interval(g);
}

static void rr_down(Game *g)
{
    if (g->pan_c[1] || g->rel_rate == g->rel_rate_min) return;
    g->rel_rate--;
    rr_interval(g);
}

/* pause, at most every 2 ticks (4018h) */
static void pause_key(Game *g)
{
    if (((g->tick - g->pause_tick) & 0xFF) < 2) return;
    g->pause_tick = g->tick;
    g->paused = !g->paused;
}

/* the nuke: two presses no more than 5 ticks apart, not while paused (3FEFh) */
static void nuke_key(Game *g)
{
    if (g->paused) return;
    int d = (int8_t)(g->nuke_clock - g->nuke_last);
    g->nuke_last = g->nuke_clock;
    if (d >= 0 && d >= 6) return;
    g->nuke = 1;
    g->total = g->released;         /* (no more come out) */
}

void game_input(Game *g, const Input *in)
{
    g->mx = in->mx;
    g->my = in->my;
    g->btns = in->btns;
    if (in->rr_down) rr_down(g);
    if (in->rr_up) rr_up(g);
    if (in->pause) pause_key(g);
    if (in->nuke) nuke_key(g);
    if (in->prev && !g->c84 && --g->sel_skill == 1) g->sel_skill = 9;   /* (4085h) */
    if (in->next && !g->c84 && ++g->sel_skill == 10) g->sel_skill = 2;
    if (in->skill) skill_select(g, in->skill);
    if (!(g->btns & 1)) {           /* the left button on the panel */
        g->latch62 = 0;
        return;
    }
    if (g->my < 184) { g->latch62 = 1; return; }
    int x = g->mx - 8;
    if (x >= 208) {                 /* the minimap: the view there (the next tick) */
        g->latch62 = 1;
        int m = x - 218;
        if (m < 0) m = 0;
        if (m > 79) m = 79;
        g->scroll_to = m * 16 + 16;
        return;
    }
    if (g->c84) { g->latch62 = 1; return; }
    int b = x >> 4;
    if (b < 2) {                    /* release rate (held; not while paused) */
        if (g->paused) return;
        if (b == 0) rr_down(g); else rr_up(g);
        g->latch62 = 1;
        return;
    }
    if (g->latch62) return;
    g->latch62 = 1;
    if (b == 10) pause_key(g);
    else if (b == 11) nuke_key(g);
    else if (b < 10 && !g->paused) skill_select(g, b);
}

/* ------------------------------------------------------------ the lemming under the cursor (3CDEh) */

void find_lemming(Game *g)
{
    if (!g->released) return;
    memset(g->name, ' ', 11);
    g->under_n = 0;
    g->sel_idx = g->busy_idx = g->free_idx = -1;
    int px = g->scroll - 16 + g->mx, py = g->my + 8;    /* the point */
    for (int i = 0; i < g->released; i++) {
        const Lemming *l = &g->lem[i];
        if (l->gone == 0xFF) continue;
        int bx = (int16_t)(l->x + l->ox - 4), by = (int16_t)(l->y + l->oy - 1);
        if (bx < 0) bx = 0;
        if (by < 0) by = 0;
        if (px < bx || py < by) continue;
        int x1 = bx + 12, y1 = by + 12;  /* (680h or more is D0h, B0h at most) */
        if (x1 >= 0x680) x1 = 0xD0;
        if (y1 >= 0xB0) y1 = 0xB0;
        if (px > x1 || py > y1) continue;
        if ((l->flags & 0x80) || (l->st & 0x8B90)) {   /* busy: shrugging, or one of 8B90h */
            g->busy_idx = i;
            g->busy_ptr = i;
        } else {
            g->free_idx = i;
            g->free_ptr = i;
        }
        g->under_n++;
    }
    if (!(g->btns & 2) && g->busy_idx >= 0) {   /* the right button: only one doing nothing special */
        g->sel_idx = g->busy_idx;
        g->cand = g->busy_ptr;
    } else {
        g->sel_idx = g->free_idx;
        g->cand = g->free_ptr;      /* (the last one found, even if none is now) */
    }
    if (g->sel_idx < 0) return;
    const Lemming *l = &g->lem[g->cand];
    const char *n = "WALKER ";
    if (l->flags & 0x80) n = "BUILDER";
    else if (l->flags & 1) n = l->floater ? "ATHLETE" : "CLIMBER";
    else if (l->floater) n = "FLOATER";
    else if (l->st & ST_BLOCK) n = "BLOCKER";
    else if (l->st & ST_BUILD) n = "BUILDER";
    else if (l->st & ST_BASH) n = "BASHER ";
    else if (l->st & ST_MINE) n = "MINER  ";
    else if (l->st & ST_DIG) n = "DIGGER ";
    else if (l->st & ST_FALL) n = "FALLER ";
    memcpy(g->name, n, 7);
    char num[4];
    int k = 0, v = g->under_n;
    if (v >= 100) num[k++] = (char)('0' + v / 100);
    if (v >= 10) num[k++] = (char)('0' + v / 10 % 10);
    num[k++] = (char)('0' + v % 10);
    memcpy(g->name + 8, num, (size_t)k);
}

/* ------------------------------------------------------------ giving the skill (3150h) */

static void as_used(Game *g, int s)    /* one fewer of skill s (2-9), its number shown again */
{
    sfx(g, 4);
    g->skills[s - 2]--;
    g->pan_c[s] = 0;
}

/* the lemming if its state has none of the bits in mask; if it has, the
 * other lemming under the cursor (doing nothing special); NULL if neither */
static Lemming *as_state(Game *g, Lemming *l, unsigned mask)
{
    if (!(l->st & mask)) return l;
    if (g->free_idx < 0) return NULL;
    l = &g->lem[g->free_ptr];
    return (l->st & mask) ? NULL : l;
}

/* the cell ahead one-way against the lemming, or steel */
static int as_ahead(Game *g, const Lemming *l)
{
    int c = l->ahead & 15;
    if (c == (l->dir == 1 ? 7 : 8)) return 1;
    if (c == 9) { sfx(g, 18); return 1; }
    return 0;
}

/* any of the 9 cells from base another blocker's (2, 0Ah, 3) (3348h) */
static int blocker_check(const Game *g, int base)
{
    for (int r = 0; r < 3; r++)
        for (int c = 0; c < 3; c++) {
            int cell = base + r * TRIG_W + c;
            int v = cell < TRIG_W * TRIG_H ? g->lv->trig[cell] : 0;
            if (v == 2 || v == 0x0A || v == 3) return 1;
        }
    return 0;
}

/* the 9 cells from base kept in the record and made 2, 0Ah, 3 a row (3422h) */
static void blocker_take(Game *g, Lemming *l, int base)
{
    static const uint8_t v[3] = { 2, 0x0A, 3 };
    for (int r = 0; r < 3; r++)
        for (int c = 0; c < 3; c++) {
            int cell = base + r * TRIG_W + c;
            if (cell < TRIG_W * TRIG_H) {
                l->cells[r * 3 + c] = g->lv->trig[cell];
                g->lv->trig[cell] = v[c];
            } else
                l->cells[r * 3 + c] = 0;
        }
}

void assign_skill(Game *g)
{
    if (g->paused || !g->under_n) return;
    if (!(g->btns & 1)) { g->latch61 = 0; return; }   /* the left button, once a press */
    if (g->latch61) return;
    g->latch61 = 1;
    Lemming *l = &g->lem[g->cand];
    switch (g->sel_skill) {
    case 2:                         /* climber */
        if (!g->skills[0] || (l->flags & 1) || (l->st & 3) || (l->st & ST_BLOCK)) return;
        g->skills[0]--;
        l->flags = 1;
        sfx(g, 4);
        return;
    case 3:                         /* floater */
        if (!g->skills[1] || l->floater || (l->st & 3) || (l->st & ST_BLOCK)) return;
        l->floater = 0xFF;
        as_used(g, 3);
        return;
    case 4:                         /* bomber */
        if (!g->skills[2] || l->bomb || (l->st & 3) || (l->st & 0xC000)) return;
        as_used(g, 4);
        l->bomb = 79;
        return;
    case 5: {                       /* blocker: not over another blocker's cells */
        if (!g->skills[3] || (l->st & 0x6F) || (l->st & 0xF500)) return;
        int base = cell_xy(l->x - 4, l->y - 6);
        if (base >= 0 && blocker_check(g, base)) return;
        as_used(g, 5);
        l->st = ST_BLOCK;
        lem_set(l, &an_block);
        if (base >= 0) blocker_take(g, l, base);
        return;
    }
    case 6:                         /* builder: not at the top of the level */
        if (!g->skills[4] || (uint16_t)(l->y + l->oy) < 11) return;
        if (!(l = as_state(g, l, 0xF5EF))) return;
        as_used(g, 6);
        l->st = ST_BUILD;
        lem_set(l, &an_build);
        l->bricks = 12;
        return;
    case 7:                         /* basher */
        if (!g->skills[5]) return;
        if (!(l = as_state(g, l, 0xF76F)) || as_ahead(g, l)) return;
        as_used(g, 7);
        l->st = (uint16_t)((l->st & 0xF56F) | ST_BASH);
        lem_set(l, &an_bash);
        return;
    case 8:                         /* miner: not on steel */
        if (!g->skills[6]) return;
        if (!(l = as_state(g, l, 0xFD6F)) || (l->under & 15) == 9 || as_ahead(g, l)) return;
        as_used(g, 8);
        l->st = (uint16_t)((l->st & 0xFD6F) | ST_MINE);
        lem_set(l, &an_mine);
        l->y = (int16_t)(l->y + 1);
        return;
    case 9:                         /* digger: not on steel (the first choice only) */
        if (!g->skills[7] || (l->under & 15) == 9) return;
        if (!(l = as_state(g, l, 0xF57F))) return;
        as_used(g, 9);
        l->st = (uint16_t)((l->st & 0xF57F) | ST_DIG);
        lem_set(l, &an_dig);
        l->frame = 0x11;
        l->r1f = 8;
        return;
    }
}

/* ------------------------------------------------------------ the panel (3AC8h) */

static int slot_value(const Game *g, int b)
{
    return b == 0 ? g->rel_rate_min : b == 1 ? g->rel_rate : g->skills[b - 2];
}

/* the panel each tick: the selected skill's box, each number shown 2 ticks
 * after it changes (the release rate and the selection held meanwhile) */
void panel_update(Game *g)
{
    if (g->sel_skill != g->sel_shown) {
        int s = g->sel_shown;       /* (the old box taken away: its number shown again) */
        g->pan_shown[s] = 0;
        g->pan_c[s] = 0;
        if (g->c84 == 2) {
            g->sel_shown = g->sel_skill;
            g->c84 = 0xFF;
        }
        g->c84 = (g->c84 + 1) & 0xFF;
    }
    for (int b = 0; b < 10; b++) {
        int c = slot_value(g, b) & 0xFF;
        if (c && c == g->pan_shown[b]) continue;
        if (g->pan_c[b] == 2) {
            g->pan_shown[b] = c;
            g->pan_c[b] = 0xFF;
        }
        g->pan_c[b] = (g->pan_c[b] + 1) & 0xFF;
    }
}

/* ------------------------------------------------------------ the view */

/* the view scrolls 8 pixels a tick with the cursor's hot spot at the
 * screen's left or right edge, over the view (as 4085h: 16 with the right
 * button), or to where the minimap was clicked */
void game_edge_scroll(Game *g, int cx, int cy)
{
    int s = g->scroll;
    if (g->scroll_to) {
        s = g->scroll_to;
        g->scroll_to = 0;
    } else if (cy < 184) {
        int step = (g->btns & 2) ? 16 : 8;
        if (cx <= 0) s -= step;
        else if (cx >= 319) s += step;
    }
    if (s > g->lv->scroll_hi) s = g->lv->scroll_hi;
    if (s < g->lv->scroll_lo) s = g->lv->scroll_lo;
    g->scroll = s;
}

int game_percent(const Game *g)
{
    return g->total ? g->saved * 100 / g->total : 0;
}
