/* Lemmings (1991) - SDL3 desktop remake
 * game_int.h: what game.c and control.c share. */
#ifndef LEM_GAME_INT_H
#define LEM_GAME_INT_H
#include "core.h"

typedef struct {                    /* a new animation: first frame, offsets, frames each way, +2Ah */
    uint16_t first;
    int8_t ox, oy;                  /* 7Fh: left as it is */
    uint8_t nfr;
    uint8_t r2a;                    /* 7Fh: left as it is */
} AnimSet;

extern const AnimSet an_dig, an_build, an_block, an_bash, an_mine;

void sfx(Game *g, int n);
void lem_set(Lemming *l, const AnimSet *a);
int terr_px(const Game *g, int x, int row);
int cell_xy(int x, int y);
int cell_type(const Game *g, int cell);
void after_move(Game *g, Lemming *l);
void set_y_top(Game *g, Lemming *l, int v);
void blocker_release(Game *g, Lemming *l);
void rr_interval(Game *g);

/* control.c */
void control_start(Game *g);
void assign_skill(Game *g);
void find_lemming(Game *g);
void panel_update(Game *g);

#endif
