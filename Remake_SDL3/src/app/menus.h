/* Lemmings (1991) - SDL3 desktop remake
 * menus.h: the screens between the levels (menus.c), 640 x 350. */
#ifndef LEM_MENUS_H
#define LEM_MENUS_H
#include "render.h"

typedef struct {
    uint8_t base[MENU_W * MENU_H];  /* the menu before anything moves */
    int eye_ct[10];
    int sc_pos, sc_wait, sc_ptr;    /* the scroller: its place, its pause, the next letter */
    uint8_t strip[16][544];         /* its words, x 48-591 */
    uint8_t hide[16][16];           /* the letter coming in under the right end */
} Menu;

void menu_start(Menu *m, uint8_t *scr, const GameData *gd, int rating, int snd);
void menu_frame(Menu *m, uint8_t *scr, const GameData *gd);   /* a VGA frame: the scroller, the eyes */
void menu_rating(Menu *m, uint8_t *scr, const GameData *gd, int rating);
void menu_icon(Menu *m, uint8_t *scr, const GameData *gd, int snd);     /* 0 none, 1 FX, 2 music */
void render_preview(uint8_t *scr, const GameData *gd, const Level *lv, int in_type, uint8_t pal6[48]);
void render_code(uint8_t *scr, const GameData *gd, const char field[10], int ok, int level);
void render_input(uint8_t *scr, const GameData *gd, int mouse);
#endif
