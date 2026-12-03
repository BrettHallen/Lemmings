/* Lemmings (1991) - SDL3 desktop remake
 * lemrun.c: the game with no window, for the checks. Plays a level and
 * writes every tick's state, for test/lockstep.py to hold against the
 * original's (lemsim).
 *
 *   lemrun GAME_FOLDER LEVEL TICKS OUT_FILE [PLAYER_FILE]
 *
 * PLAYER_FILE (from lockstep.py --play): for each tick from 0, the view's
 * scroll before it (unused for tick 0), then the original's mouse after it
 * (x, y as int16, the buttons as a byte), given to the game's input 5 times
 * (5 VGA frames); all skills are 20 then, as the original's are made for
 * the check.
 *
 * OUT_FILE: per tick (0 = the level's start), released, out, saved (a byte
 * each), the 80 lemming records (45 bytes each, laid out as the original's,
 * the animation as the frame number), 32 objects (type, state, frame), then
 * the skills (8), the release rate, the selected skill, paused (FFh), the
 * nuke (FFh), the effect and the tune asked for; and on every 10th tick the
 * terrain's solid bits (160 rows of 208 bytes) and the trigger map. */
#include "../src/core/core.h"
#include "../src/core/files.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void put16(uint8_t *p, int v) { p[0] = (uint8_t)v; p[1] = (uint8_t)(v >> 8); }

static void record(const Lemming *l, uint8_t *r)
{
    memset(r, 0, 45);
    put16(r + 0x00, l->x);
    put16(r + 0x02, l->y);
    put16(r + 0x04, l->ox);
    put16(r + 0x06, l->oy);
    put16(r + 0x08, l->st);
    put16(r + 0x0C, l->anim);
    put16(r + 0x0E, l->flt);
    memcpy(r + 0x16, l->cells, 9);
    r[0x1F] = l->r1f; r[0x20] = l->bomb; r[0x21] = l->bricks; r[0x22] = l->part;
    r[0x23] = l->fall; r[0x24] = l->flags; r[0x25] = l->floater; r[0x26] = l->gone;
    r[0x27] = (uint8_t)l->dir; r[0x28] = l->frame; r[0x29] = l->nfr; r[0x2A] = l->r2a;
    r[0x2B] = l->ahead; r[0x2C] = l->under;
}

static void dump(Game *g, int t, FILE *f)
{
    static uint8_t buf[3 + 80 * 45 + 32 * 3 + 14];
    uint8_t *p = buf;
    *p++ = (uint8_t)g->released;
    *p++ = (uint8_t)g->lems_out;
    *p++ = (uint8_t)g->saved;
    for (int i = 0; i < 80; i++, p += 45)
        record(&g->lem[i], p);
    for (int i = 0; i < 32; i++) {
        const Object *o = &g->lv->obj[i];
        *p++ = o->type; *p++ = o->anim; *p++ = o->frame;
    }
    for (int i = 0; i < 8; i++) *p++ = (uint8_t)g->skills[i];
    *p++ = (uint8_t)g->rel_rate;
    *p++ = (uint8_t)g->sel_skill;
    *p++ = g->paused ? 0xFF : 0;
    *p++ = g->nuke ? 0xFF : 0;
    *p++ = (uint8_t)g->snd_eff;
    *p++ = (uint8_t)g->snd_tune;
    g->snd_eff = g->snd_tune = 0;   /* (taken: as the timer's interrupt takes them) */
    fwrite(buf, 1, (size_t)(p - buf), f);
    if (t % 10 == 0) {
        static uint8_t bits[LEVEL_H * LEVEL_W / 8];
        memset(bits, 0, sizeof bits);
        for (int y = 0; y < LEVEL_H; y++)
            for (int x = 0; x < LEVEL_W; x++)
                if (g->lv->terrain[y][x] & 8)
                    bits[y * (LEVEL_W / 8) + x / 8] |= (uint8_t)(0x80 >> (x & 7));
        fwrite(bits, 1, sizeof bits, f);
        fwrite(g->lv->trig, 1, sizeof g->lv->trig, f);
    }
}

int main(int argc, char **argv)
{
    static GameData gd;
    static Level lv;
    static Game g;
    GameDir dir;
    char err[256] = "no such folder";
    if (argc != 5 && argc != 6) {
        fprintf(stderr, "usage: lemrun GAME_FOLDER LEVEL TICKS OUT_FILE [PLAYER_FILE]\n");
        return 2;
    }
    if (gamedir_open(&dir, argv[1]) || gamedata_load(&gd, gamedir_read, &dir, err, sizeof err)) {
        fprintf(stderr, "lemrun: %s\n", err);
        return 1;
    }
    int n = atoi(argv[2]), ticks = atoi(argv[3]);
    uint8_t *script = NULL;
    long slen = 0;
    if (argc == 6) {
        FILE *s = fopen(argv[5], "rb");
        if (!s) return 1;
        fseek(s, 0, SEEK_END);
        slen = ftell(s) / 7;
        fseek(s, 0, SEEK_SET);
        script = malloc((size_t)slen * 7 + 1);
        if (fread(script, 7, (size_t)slen, s) != (size_t)slen) return 1;
        fclose(s);
    }
    if (level_build(&gd, n, &lv)) {
        fprintf(stderr, "lemrun: level %d is damaged\n", n);
        return 1;
    }
    g.snd_opt = 3;
    game_start(&g, &gd, &lv);
    if (script)
        for (int i = 0; i < 8; i++) g.skills[i] = 20;
    FILE *f = fopen(argv[4], "wb");
    if (!f) return 1;
    for (int t = 0; t <= ticks && !g.over; t++) {
        const uint8_t *e = script && t < slen ? script + t * 7 : NULL;
        if (t) {
            if (e) g.scroll = (int16_t)(e[0] | e[1] << 8);
            game_tick(&g);
        }
        if (e) {
            Input in = { (int16_t)(e[2] | e[3] << 8), (int16_t)(e[4] | e[5] << 8), e[6], 0, 0, 0, 0, 0, 0, 0 };
            for (int k = 0; k < 5; k++) game_input(&g, &in);
        }
        dump(&g, t, f);
    }
    fclose(f);
    gamedata_free(&gd);
    return 0;
}
