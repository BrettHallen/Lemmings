/* Lemmings (1991) - SDL3 desktop remake
 * results.c: the results after a level (46EBh), as the Spectrum Next engine
 * ports them (Engine/src/menus.asm): IN % against the % needed, the game's
 * word on it (48F6h), the level to play next, and its access code (5042h). */
#include "core.h"
#include <string.h>

/* the bits the code takes: the letter, the source (0 the level, 1 the code's
 * byte, 2 the %), the mask, the shift (+ left, - right) */
static const int8_t CODE_BITS[][4] = {
    {0,0,0x01,3}, {0,1,0x01,1}, {0,2,0x01,2},
    {1,0,0x02,1}, {1,2,0x02,-1},
    {2,0,0x04,0}, {2,1,0x02,-1}, {2,2,0x04,-1},
    {3,0,0x08,-3}, {3,2,0x08,-2},
    {4,0,0x10,-3}, {4,1,0x04,-2}, {4,2,0x10,-1},
    {5,0,0x20,-5}, {5,1,0x08,-2}, {5,2,0x20,-3},
    {6,0,(int8_t)0xC0,-4}, {6,2,0x40,-6},
};

void access_code(const GameData *gd, int level, int pct, int code_byte, char out[11])
{
    uint8_t c[10], src[3] = { (uint8_t)level, (uint8_t)code_byte, (uint8_t)pct };
    memcpy(c, gd->code_base, 10);
    for (size_t i = 0; i < sizeof CODE_BITS / sizeof *CODE_BITS; i++) {
        const int8_t *e = CODE_BITS[i];
        uint8_t v = src[e[1]] & (uint8_t)e[2];
        v = (uint8_t)(e[3] >= 0 ? v << e[3] : v >> -e[3]);
        c[e[0]] |= v;
    }
    c[7] = (uint8_t)(c[7] + (level & 15));
    c[8] = (uint8_t)(c[8] + (level >> 4 & 15));
    uint8_t sum = 0;
    for (int i = 0; i < 9; i++) sum = (uint8_t)(sum + c[i]);
    c[9] = (uint8_t)(c[9] + (sum & 15));
    for (int t = 8 - (level & 7); t > 0; t--) {     /* the first 7 turned right */
        uint8_t b = c[6];
        memmove(c + 1, c, 6);
        c[0] = b;
    }
    memcpy(out, c, 10);
    out[10] = 0;
}

static int percent(const Game *g, int n) { return g->total ? n * 100 / g->total : 0; }

void results_make(const Game *g, const GameData *gd, int level, int code_byte, Results *r)
{
    memset(r, 0, sizeof *r);
    r->time_up = g->clock_min == 0 && g->clock_sec == 0;
    r->pct = percent(g, g->saved);
    r->need = percent(g, g->to_save);
    r->passed = r->pct >= r->need;
    r->next = level + r->passed;
    int p = r->pct, n = r->need;
    r->verdict = p == 100 ? 8 : !p ? 0 : p < n / 2 ? 1 : p + 5 < n ? 2 : p + 1 < n ? 3
               : p + 1 == n ? 4 : p == n ? 5 : p < n + 20 ? 6 : 7;
    if (r->passed && r->next < NUM_LEVELS)
        access_code(gd, r->next, r->pct, code_byte, r->code);
}

/* an access code typed in (51A2h): 0 and the level and the code's byte it
 * gives, or -1 if it isn't a level's */
int code_check(const GameData *gd, const char code[10], int *level, int *code_byte)
{
    uint8_t c[10];
    const uint8_t *base = gd->code_base;
    memcpy(c, code, 10);
    uint8_t sum = 0;
    for (int i = 0; i < 9; i++) sum = (uint8_t)(sum + c[i]);
    if ((uint8_t)(c[9] - (sum & 15)) != base[9]) return -1;
    int lv = ((c[8] - base[8]) & 15) << 4 | ((c[7] - base[7]) & 15);
    for (int t = 8 - (lv & 7); t > 0; t--) {        /* the first 7 turned left */
        uint8_t b = c[0];
        memmove(c, c + 1, 6);
        c[6] = b;
    }
    int bits = (c[0] >> 3 & 1) | (c[1] >> 1 & 2) | (c[2] & 4) | (c[3] << 3 & 8) |
               (c[4] << 3 & 0x10) | ((c[5] >> 3 | c[5] << 5) & 0x20) | (c[6] << 4 & 0xC0);
    if (bits != lv || lv >= NUM_LEVELS) return -1;
    *level = lv;
    *code_byte = (c[0] >> 1 & 1) | (c[2] << 1 & 2) | (c[4] << 2 & 4) | (c[5] << 2 & 8);
    return 0;
}
