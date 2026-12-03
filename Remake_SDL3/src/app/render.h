/* Lemmings (1991) - SDL3 desktop remake
 * render.h: the game's screen, 320 x 200 in 16 colours. */
#ifndef LEM_RENDER_H
#define LEM_RENDER_H
#include "../core/core.h"

#define SCREEN_W 320
#define SCREEN_H 200
#define VIEW_H 160

void render_level(uint8_t *scr, const GameData *gd, const Game *g);
void render_cursor(uint8_t *scr, int cx, int cy, int box);
void render_palette(const Level *lv, uint32_t *argb);
/* 16 VGA 6-bit colours, each part less sub and at most cap (the fades) */
void palette_argb(const uint8_t *pal6, int sub, int cap, uint32_t *argb);

/* the menus' screens: 640 x 350 in 16 colours (the menus' own) */
#define MENU_W 640
#define MENU_H 350
void render_menu_bg(uint8_t *scr, const GameData *gd, int top);
/* the piece of the game's text at DS offset ds, from text (gd->text or a copy
 * with its places filled in) */
void render_text(uint8_t *scr, const GameData *gd, const uint8_t *text, int ds);
/* the results (46EBh); in_type 0 mouse, 1 joystick, 2 keys: the words for it */
void render_results(uint8_t *scr, const GameData *gd, const Results *r, int in_type);
/* after the last level (47E0h) */
void render_congrats(uint8_t *scr, const GameData *gd, int in_type);

#endif
