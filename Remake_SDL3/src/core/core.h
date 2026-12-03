/* Lemmings (1991) - SDL3 desktop remake
 * core.h: the game itself, with no SDL in it: reading the player's own PC
 * Lemmings files, building a level as VGALEMMI.EXE builds it, and the game's
 * tick, ported routine by routine (by way of the Spectrum Next engine's Z80,
 * Remake_Spectrum_Next/Engine/src, which matches the original tick for tick). */
#ifndef LEM_CORE_H
#define LEM_CORE_H
#include <stddef.h>
#include <stdint.h>

typedef struct { uint8_t *data; size_t size; } Blob;
void blob_free(Blob *b);

/* dat.c, pklite.c */
int dat_sections(const Blob *file, Blob *secs, int max);   /* how many, or -1 */
int exe_load_image(const Blob *exe, Blob *img);

/* ------------------------------------------------------------ the files */

/* reads one of the game's files by its lower-case DOS name: 0 if it's there */
typedef int (*GameReader)(void *ctx, const char *name, Blob *out);

#define LEVEL_W 1664
#define LEVEL_H 160
#define TRIG_W 416
#define TRIG_H 41
#define NUM_LEVELS 120
#define TRANSP 0xFF                 /* a see-through pixel */

typedef struct {                    /* a picture: w x h colour numbers, a row at a time */
    int w, h;
    uint8_t *px;
} Image;

typedef struct {                    /* an object type, from GROUNDnO.DAT */
    int used;
    int anim, start_frame, frames, w, h;
    int frame_bytes, preview_off, data_off;
    int trig_x, trig_y, trig_w, trig_h, effect, sound;
    Image *frame;                   /* [frames] */
} ObjType;

typedef struct {
    ObjType obj[16];
    Image piece[64];                /* terrain pieces (w 0: none), colours 8-15 */
    uint8_t custom[24];             /* colours 8-15, VGA 6-bit */
} Style;

typedef struct { int first, frames, w, h; } Anim;

enum { NUM_ANIMS = 30 };
enum { MASK_BASH_R = 0, MASK_BASH_L = 4, MASK_MINE_R = 8, MASK_MINE_L = 10, MASK_EXPLODE = 12 };
#define STATUS_FONT "%0123456789-ABCDEFGHIJKLMNOPQRSTUVWXYZ"

#define MENU_TEXT_LEN (0x52BC - 0x49CE)

typedef struct {
    uint8_t fixed21[21];            /* in-level colours 0-6 (VGALEMMI.EXE) */
    uint8_t order[120];             /* the level order table */
    Anim anim[NUM_ANIMS];           /* main.dat section 0, as LEMMINGS.BIN's */
    Image *frame;                   /* all the lemmings' frames */
    int nframes;
    Image panel;                    /* the skill panel, 320 x 40 */
    Image mask[13];                 /* 1 where cut: bash r 0-3, bash l 4-7, mine r 8-9, mine l 10-11, explosion 12 */
    Image bomb_digit[10];           /* the countdown's 0-9 (8 x 8, 1 where set) */
    Image pan_digit[20];            /* the panel's: 0 right half, 0 left half, 1 right ... (8 x 8) */
    Image font[38];                 /* the status line's: % 0-9 - A-Z (8 x 16) */
    int8_t particles[51][160];      /* the explosion: 51 frames of 80 (dx, dy), dx -128: none */
    uint8_t particle_cols[16];
    Style style[5];
    Image special[4];               /* 960 x 160, 0 = empty, else 1-7 */
    uint8_t spec_custom[4][24];
    uint8_t level[NUM_LEVELS][2048];/* the 120 levels' records in the game's order */
    Image menu_tile;                /* the menus' background, 320 x 104 (main.dat section 3) */
    Image menu_font[94];            /* the menus' letters ! to ~, 16 x 16 (section 4) */
    uint8_t menu_pal[48];           /* the menus' 16 colours, VGA 6-bit (VGALEMMI.EXE) */
    uint8_t text[MENU_TEXT_LEN];    /* the menus' text, as the game keeps it from DS:49CEh */
    uint8_t code_base[10], code_byte;   /* the access codes' letters and byte */
    Blob adlib, tandy;              /* the sound drivers' files as they are (size 0: none) */
    /* the menu (4401h), from main.dat sections 3 and 4 and the exe's eye table */
    Image logo;                     /* 632 x 94 */
    Image sign[6];                  /* 120 x 61: the signs */
    Image icon[2];                  /* 64 x 31: the sound sign's note and FX */
    Image rating_sign[4];           /* 72 x 27: FUN, TRICKY, TAXING, MAYHEM */
    Image eye[10][8];               /* 32 x 12: each blink's 8 pictures */
    struct { int used, count, reset, x, y; } eyes[10];
    Image scroll_end[2][16];        /* 48 x 16: the scroller's left and right ends */
    Image reel;                     /* 16 x 16: the scroller's tile */
} GameData;

#define MENU_TEXT_DS 0x49CE         /* (the text's DS offsets, less this, index text[]) */

/* reads everything: 0, or -1 with the reason in err */
int gamedata_load(GameData *g, GameReader rd, void *ctx, char *err, size_t errlen);
void gamedata_free(GameData *g);
extern const char *const REQUIRED_FILES[];

/* ------------------------------------------------------------ a level */

typedef struct {
    int16_t x, y;                   /* x, row (the level's) */
    uint8_t type;                   /* 0-15, FFh: none */
    uint8_t draw;                   /* bit 0 upside down, 1 behind, 2 only on terrain */
    uint8_t anim;                   /* bit 0 plays once, bit 1 animating */
    uint8_t frame, nfr, show;
    uint8_t w, h;
    uint8_t sound;
} Object;

typedef struct {
    int n;                          /* 0-119 */
    char title[33];
    int release_rate, lemmings, to_rescue, minutes;
    int skills[8];
    int start_x, style, special;
    uint8_t pal6[16][3];            /* the 16 colours, VGA 6-bit */
    uint8_t terrain[LEVEL_H][LEVEL_W]; /* 0 air, else 8-15 (bit 3: solid) */
    uint8_t trig[TRIG_H * TRIG_W];
    int16_t drop[4][2];
    int ndoors;
    int scroll_lo, scroll_hi;       /* the view's left x: kept to the playfield */
    Object obj[32];
} Level;

int level_build(const GameData *g, int n, Level *lv);

/* ------------------------------------------------------------ the game */

#define NUM_LEMS 80

/* the original's 45-byte lemming record (DS:0088), field by field */
typedef struct {
    int16_t x, y;                   /* y = the row of the feet + 16 */
    int16_t ox, oy;                 /* the frame's offset from (x, y) */
    uint16_t st;                    /* the state bits */
    uint16_t anim;                  /* the animation's first frame (the original keeps a pointer) */
    uint16_t flt;                   /* the floater table index */
    uint8_t cells[9];               /* a blocker's saved trigger cells */
    uint8_t r1f, bomb, bricks, part, fall, flags, floater, gone;
    int8_t dir;
    uint8_t frame, nfr, r2a, ahead, under;
} Lemming;

enum {
    ST_SPLAT = 0x0001, ST_EXPLODE = 0x0002, ST_FALL = 0x0004, ST_JUMP = 0x0008,
    ST_DIG = 0x0010, ST_CLIMB = 0x0020, ST_HOIST = 0x0040, ST_BUILD = 0x0080,
    ST_BLOCK = 0x0100, ST_BASH = 0x0200, ST_FLOAT = 0x0400, ST_MINE = 0x0800,
    ST_DROWN = 0x1000, ST_EXIT = 0x2000, ST_FRY = 0x4000, ST_OHNO = 0x8000
};

/* the animations' first frames (as LEMMINGS.BIN's items; FORMAT.md) */
enum {
    A_WALK = 0, A_DIG = 18, A_CLIMB = 34, A_DROWN = 50, A_HOIST = 66, A_BUILD = 82,
    A_BASH = 114, A_MINE = 178, A_FALL = 226, A_FLOAT = 234, A_SPLAT = 250,
    A_EXIT = 266, A_FRY = 274, A_BLOCK = 288, A_SHRUG = 304, A_OHNO = 320, A_EXPLODE = 336
};

/* what the player does, once a VGA frame (handle_input 3E6Fh): the
 * original's mouse (its hot spot is 8 pixels up and left of it, on the
 * screen), the buttons, and the keys hit (or held) this frame */
typedef struct {
    int mx, my;                     /* the screen's hot spot + 8 */
    int btns;                       /* bit 0 left (or fire), bit 1 right (or the fast key) */
    int rr_down, rr_up;             /* held */
    int pause, nuke, prev, next;    /* hit */
    int skill;                      /* hit: 2 climber ... 9 digger, 0 none */
} Input;

typedef struct {
    Level *lv;
    const GameData *gd;
    Lemming lem[NUM_LEMS];
    int tick;                       /* [0052] counts from the level's start (a byte) */
    int open;                       /* the trapdoors are open */
    int seq_on;                     /* the start sequence runs */
    int released, lems_out, saved, total, to_save;
    int rel_rate, rel_rate_min, rel_int, rel_count;
    int skills[8];                  /* climber ... digger */
    int clock_min, clock_sec, clock_div;
    int paused, over, nuke, nuke_idx;
    int scroll;                     /* the view's left x */
    int scroll_to;                  /* a click on the minimap, for the next tick (0: none) */
    /* the player's part (control.c), as the original's variables */
    int mx, my, btns;
    int pause_tick;
    int sel_skill, sel_shown, c84;  /* [0082] [0083] [0084] */
    int pan_shown[10], pan_c[10];   /* each panel slot's number shown, its count to showing a new one */
    int latch61, latch62;
    int under_n;                    /* lemmings under the cursor */
    int sel_idx, busy_idx, free_idx;/* (-1: none) */
    int cand, busy_ptr, free_ptr;   /* lemming numbers */
    char name[12];                  /* the status line's name and count (blank: none) */
    /* the sound asked for: the last effect wins, as the driver keeps the last */
    int snd_opt;                    /* bit 0 effects, bit 1 music ([25A7h]) */
    int snd_eff, snd_tune, snd_stop;
    /* kept from level to level */
    int nuke_clock, nuke_last;      /* [1FD3] [1FD4] */
    int tune_n, tune_next;          /* [1F6C] [1F6D] */
} Game;

/* game_start keeps snd_opt, nuke_clock and the tune counter from the last
 * level (start from a zeroed Game the first time) */
void game_start(Game *g, const GameData *gd, Level *lv);
void game_tick(Game *g);
void game_input(Game *g, const Input *in);      /* once a VGA frame (5 a tick) */
void game_edge_scroll(Game *g, int cx, int cy); /* after a tick: the hot spot at the edge */
int lemming_frame(const Lemming *l);   /* the frame to show (index into GameData.frame) */
int game_percent(const Game *g);       /* IN %: saved * 100 / the lemmings */


/* ------------------------------------------------------------ results.c */

typedef struct {
    int time_up;                    /* else all of them accounted for */
    int pct, need;                  /* IN %, and the % needed */
    int passed;
    int next;                       /* the level to play next (120: after the last) */
    int verdict;                    /* the game's word on it, 0-8 (rock bottom ... superb) */
    char code[11];                  /* the next level's access code ("" if none) */
} Results;

void results_make(const Game *g, const GameData *gd, int level, int code_byte, Results *r);
void access_code(const GameData *gd, int level, int pct, int code_byte, char out[11]);
int code_check(const GameData *gd, const char code[10], int *level, int *code_byte);

#endif
