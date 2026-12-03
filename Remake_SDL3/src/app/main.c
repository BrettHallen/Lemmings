/* Lemmings (1991) - SDL3 desktop remake
 * Dec 2026 using Claude Opus 5.5
 * "Guided" by Brett Hallen
 * Original game by DMA Design (Psygnosis)
 *
 * main.c: the window, the keys and mouse, the clock, and the way from screen
 * to screen as the PC's: the menu, the level's preview, the level, the
 * results (and the access code's and the input type's screens from the menu),
 * each faded in and out. It plays PC Lemmings (1991, VGA) from the player's
 * own files, the way ScummVM does: point it at the game's folder once and it
 * remembers it, and the settings with it.
 *
 *   lemmings [GAME_FOLDER] [--level N] [--tandy] [--version]
 *
 * Keys first, the mouse as an extra: README.md has them all. */
#include <SDL3/SDL.h>
#include <SDL3/SDL_main.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "../core/core.h"
#include "../core/files.h"
#include "../audio/audio.h"
#include "render.h"
#include "menus.h"

#ifndef LEM_VERSION
#define LEM_VERSION "dev"
#endif
#define FRAME_HZ 70.086             /* the VGA's frame rate: a tick is 5 frames */
#define FRAME_NS ((Uint64)(1e9 / FRAME_HZ))

enum { S_MENU, S_PREVIEW, S_LEVEL, S_RESULTS, S_CODE, S_INPUT, S_QUIT };   /* the screens */
enum { P_IN, P_ON, P_OVER, P_OUT };       /* fading in, on, (the level) over, fading out */

typedef struct {
    SDL_Window *win;
    SDL_Renderer *ren;
    SDL_Texture *screen;            /* 320 x 200: the level */
    SDL_Texture *menu;              /* 640 x 350: the others */
    SDL_Texture *big;               /* the screen at a whole multiple, smoothed down to the window */
    int big_k, big_w, big_h;
    int square;                     /* square pixels (else the PC monitor's 4:3) */
    SDL_FRect dst;
    GameData gd;
    Level lv;
    Game game;
    int level;                      /* the level playing, or to be */
    int menu_level;                 /* the menu's: its rating, and the level Play plays */
    int code_byte;                  /* the access codes' byte (the game's, until a code changes it) */
    int cx, cy;                     /* the cursor's hot spot on the screen */
    Input hits;                     /* keys hit since the last frame */
    int frame;                      /* VGA frames, 5 a tick */
    int over_wait;
    int scr_id, phase, fade, next_id;   /* (the fades: 0-64 in 2s, a frame each) */
    int wait;                       /* (frames, on the code's screen) */
    Results res;
    int congrats;
    int in_type, in_set;            /* 0 mouse, 1 joystick, 2 keys: the words the screens show; chosen */
    int mouse_seen;
    SDL_Keycode key;                /* the key hit this frame, on the screens between the levels */
    SDL_Keycode keyq[16];           /* (the keys hit there, one a frame: none lost while it fades in) */
    int kq;
    int click;                      /* a mouse button this frame there: 1 left, 2 right */
    char code[10];                  /* the code's places */
    char shot[512];                 /* (LEM_SCRIPT's screenshot, to take) */
    int code_at, code_ok, blink;
    Menu menus;
    uint8_t scr[SCREEN_W * SCREEN_H];
    uint8_t mscr[MENU_W * MENU_H];
    uint8_t mpal[48];               /* the screen's colours, VGA 6-bit */
    SDL_AudioStream *astream;
    Audio audio;
    int sound_kind;                 /* SND_ADLIB, SND_TANDY */
    int cur_tune;                   /* (the tune playing, to start again on a change) */
} App;

/* ------------------------------------------------------------ the game's folder */

static int find_game(GameDir *d, const char *path, int depth)
{
    if (gamedir_open(d, path))
        return -1;
    if (gamedir_has(d, "vgalemmi.exe"))
        return 0;
    if (depth >= 3)
        return -1;
    GameDir *sub = malloc(sizeof *sub);
    GameDir here = *d;
    int found = -1;
    for (int i = 0; i < here.n && found; i++) {
        if (here.real[i][0] == '.') continue;
        char p[1100];
        snprintf(p, sizeof p, "%s/%s", here.path, here.real[i]);
        if (!find_game(sub, p, depth + 1)) {
            *d = *sub;
            found = 0;
        }
    }
    free(sub);
    return found;
}

static char *pref_file(void)
{
    char *dir = SDL_GetPrefPath("BrettHallen", "Lemmings");
    if (!dir) return NULL;
    char *p = NULL;
    SDL_asprintf(&p, "%sgame_folder.txt", dir);
    SDL_free(dir);
    return p;
}

static void remember(const char *path)
{
    char *pf = pref_file();
    if (!pf) return;
    SDL_IOStream *io = SDL_IOFromFile(pf, "wb");
    if (io) {
        SDL_WriteIO(io, path, strlen(path));
        SDL_CloseIO(io);
    }
    SDL_free(pf);
}

static char *remembered(void)
{
    char *pf = pref_file();
    if (!pf) return NULL;
    size_t n;
    char *s = SDL_LoadFile(pf, &n);
    SDL_free(pf);
    if (s) s[strcspn(s, "\r\n")] = 0;
    return s;
}

typedef struct { int done; char *path; } Pick;

static void SDLCALL picked(void *ud, const char *const *list, int filter)
{
    Pick *p = ud;
    (void)filter;
    if (list && list[0]) p->path = SDL_strdup(list[0]);
    p->done = 1;
}

static char *ask_folder(SDL_Window *win)
{
    Pick p = { 0, NULL };
    SDL_ShowSimpleMessageBox(SDL_MESSAGEBOX_INFORMATION, "Lemmings",
                             "Choose the folder that holds your copy of PC Lemmings (VGALEMMI.EXE "
                             "and its .DAT files). It's only read, and remembered for next time.", win);
    SDL_ShowOpenFolderDialog(picked, &p, win, NULL, false);
    while (!p.done) {
        SDL_Event e;
        while (SDL_PollEvent(&e))
            if (e.type == SDL_EVENT_QUIT) return p.path;
        SDL_Delay(10);
    }
    return p.path;
}

/* the game's files: the folder given, else the one remembered, else asked for */
static int load_game(App *a, const char *given)
{
    char err[256] = "";
    char *path = given ? SDL_strdup(given) : remembered();
    for (int tries = 0; tries < 3; tries++) {
        if (!path) path = ask_folder(a->win);
        if (!path) return -1;
        GameDir *d = malloc(sizeof *d);
        int ok = !find_game(d, path, 0) && !gamedata_load(&a->gd, gamedir_read, d, err, sizeof err);
        if (!ok && !err[0])
            snprintf(err, sizeof err, "There's no VGALEMMI.EXE in %s or the folders in it.", path);
        if (ok) remember(d->path);
        free(d);
        SDL_free(path);
        path = NULL;
        if (ok) return 0;
        SDL_ShowSimpleMessageBox(SDL_MESSAGEBOX_WARNING, "Lemmings", err, a->win);
        err[0] = 0;
    }
    return -1;
}

/* ------------------------------------------------------------ the settings */

static char *settings_file(void)
{
    char *dir = SDL_GetPrefPath("BrettHallen", "Lemmings");
    if (!dir) return NULL;
    char *p = NULL;
    SDL_asprintf(&p, "%ssettings.txt", dir);
    SDL_free(dir);
    return p;
}

static void settings_save(App *a)
{
    char *pf = settings_file();
    if (!pf) return;
    char buf[512];
    int n = snprintf(buf, sizeof buf,
                     "sound %d\ntandy %d\nsquare %d\nfullscreen %d\ninput %d\ninput_chosen %d\n"
                     "level %d\ncode_byte %d\n",
                     a->game.snd_opt, a->sound_kind == SND_TANDY, a->square,
                     (SDL_GetWindowFlags(a->win) & SDL_WINDOW_FULLSCREEN) != 0, a->in_type, a->in_set,
                     a->menu_level, a->code_byte);
    SDL_IOStream *io = SDL_IOFromFile(pf, "wb");
    if (io) {
        SDL_WriteIO(io, buf, (size_t)n);
        SDL_CloseIO(io);
    }
    SDL_free(pf);
}

/* the settings remembered: those read are set; returns whether tandy */
static int settings_load(App *a)
{
    int tandy = 0;
    char *pf = settings_file();
    if (!pf) return 0;
    size_t n;
    char *s = SDL_LoadFile(pf, &n);
    SDL_free(pf);
    if (!s) return 0;
    char *save = NULL;
    for (char *line = SDL_strtok_r(s, "\r\n", &save); line; line = SDL_strtok_r(NULL, "\r\n", &save)) {
        char key[32];
        int v;
        if (sscanf(line, "%31s %d", key, &v) != 2) continue;
        if (!strcmp(key, "sound") && (v == 0 || v == 1 || v == 3)) a->game.snd_opt = v;
        else if (!strcmp(key, "tandy")) tandy = v != 0;
        else if (!strcmp(key, "square")) a->square = v != 0;
        else if (!strcmp(key, "fullscreen") && v) SDL_SetWindowFullscreen(a->win, true);
        else if (!strcmp(key, "input") && v >= 0 && v <= 2) a->in_type = v;
        else if (!strcmp(key, "input_chosen")) a->in_set = v != 0;
        else if (!strcmp(key, "level") && v >= 0 && v < NUM_LEVELS) a->menu_level = v;
        else if (!strcmp(key, "code_byte") && v >= 0 && v < 256) a->code_byte = v;
    }
    SDL_free(s);
    return tandy;
}

/* ------------------------------------------------------------ the screen */

static void layout(App *a, int sw, int sh)
{
    int ww, wh;
    SDL_GetRenderOutputSize(a->ren, &ww, &wh);
    float aspect = a->square ? (float)sw / sh : 4.0f / 3.0f;
    float w = (float)ww, h = w / aspect;
    if (h > wh) { h = (float)wh; w = h * aspect; }
    if (a->square) {                /* square pixels: whole multiples only */
        int k = (int)(w / sw);
        if (k >= 1) { w = (float)(k * sw); h = (float)(k * sh); }
    }
    a->dst = (SDL_FRect){ (ww - w) / 2, (wh - h) / 2, w, h };
    int k = (int)SDL_ceilf(h / sh);
    if (k < 1) k = 1;
    if (k > 8) k = 8;
    if (k != a->big_k || sw != a->big_w) {
        if (a->big) SDL_DestroyTexture(a->big);
        a->big = SDL_CreateTexture(a->ren, SDL_PIXELFORMAT_XRGB8888, SDL_TEXTUREACCESS_TARGET, sw * k, sh * k);
        SDL_SetTextureScaleMode(a->big, SDL_SCALEMODE_LINEAR);
        a->big_k = k;
        a->big_w = sw;
        a->big_h = sh;
    }
}

static void present(App *a)
{
    uint32_t *px, pal[16];
    int pitch, menu = a->scr_id != S_LEVEL;
    int sw = menu ? MENU_W : SCREEN_W, sh = menu ? MENU_H : SCREEN_H;
    const uint8_t *scr = menu ? a->mscr : a->scr;
    SDL_Texture *tex = menu ? a->menu : a->screen;
    if (!menu) {
        render_level(a->scr, &a->gd, &a->game);
        if (a->phase == P_ON) render_cursor(a->scr, a->cx, a->cy, a->game.under_n > 0);
    }
    const uint8_t *pal6 = menu ? a->mpal : &a->lv.pal6[0][0];
    palette_argb(pal6, a->phase == P_OUT ? a->fade : 0, a->phase == P_IN ? a->fade : 63, pal);
    if (SDL_LockTexture(tex, NULL, (void **)&px, &pitch)) {
        for (int y = 0; y < sh; y++) {
            uint32_t *row = (uint32_t *)((uint8_t *)px + y * pitch);
            for (int x = 0; x < sw; x++)
                row[x] = pal[scr[y * sw + x] & 15];
        }
        SDL_UnlockTexture(tex);
    }
    layout(a, sw, sh);
    if (SDL_CursorVisible() != (menu && a->mouse_seen))     /* (the system's arrow on the screens between) */
        menu && a->mouse_seen ? SDL_ShowCursor() : SDL_HideCursor();
    SDL_SetRenderTarget(a->ren, a->big);    /* sharp: whole pixels first, then smoothed to fit */
    SDL_RenderTexture(a->ren, tex, NULL, NULL);
    SDL_SetRenderTarget(a->ren, NULL);
    SDL_SetRenderDrawColor(a->ren, 0, 0, 0, 255);
    SDL_RenderClear(a->ren);
    SDL_RenderTexture(a->ren, a->big, NULL, &a->dst);
    if (a->shot[0]) {                   /* (LEM_SCRIPT's "shot") */
        SDL_Surface *su = SDL_RenderReadPixels(a->ren, NULL);
        if (su) SDL_SaveBMP(su, a->shot);
        SDL_DestroySurface(su);
        a->shot[0] = 0;
    }
    SDL_RenderPresent(a->ren);
}

/* LEM_SCRIPT, for the checks: "FRAME:KEY ...", each key (an SDL key name)
 * hit at that VGA frame, or "shot" to save the window as LEM_SHOTS/FRAME.bmp */
static void script_frame(App *a, long frame)
{
    static const char *p;
    if (!p && !(p = SDL_getenv("LEM_SCRIPT"))) p = "";
    long f;
    char name[32];
    int n;
    while (sscanf(p, " %ld:%31s%n", &f, name, &n) == 2 && f <= frame) {
        p += n;
        if (!strcmp(name, "shot")) {
            const char *dir = SDL_getenv("LEM_SHOTS");
            snprintf(a->shot, sizeof a->shot, "%s/%ld.bmp", dir ? dir : ".", f);
            continue;
        }
        SDL_Event e = { 0 };
        e.type = SDL_EVENT_KEY_DOWN;
        e.key.key = SDL_GetKeyFromName(name);
        e.key.scancode = SDL_GetScancodeFromKey(e.key.key, NULL);
        e.key.down = true;
        SDL_PushEvent(&e);
        e.type = SDL_EVENT_KEY_UP;
        e.key.down = false;
        SDL_PushEvent(&e);
    }
}

/* the mouse's place on the 320 x 200 screen */
static void mouse_to_screen(App *a, float wx, float wy)
{
    float rx, ry;
    SDL_RenderCoordinatesFromWindow(a->ren, wx, wy, &rx, &ry);
    int x = (int)((rx - a->dst.x) * SCREEN_W / a->dst.w), y = (int)((ry - a->dst.y) * SCREEN_H / a->dst.h);
    a->cx = x < 0 ? 0 : x > SCREEN_W - 1 ? SCREEN_W - 1 : x;
    a->cy = y < 0 ? 0 : y > SCREEN_H - 1 ? SCREEN_H - 1 : y;
}

/* one VGA frame of the player's part: the cursor moves 2 pixels a frame with
 * the keys (4 with Shift), then the game's input (3E6Fh) */
static void frame_input(App *a)
{
    const bool *k = SDL_GetKeyboardState(NULL);
    SDL_MouseButtonFlags mb = SDL_GetMouseState(NULL, NULL);
    int fast = k[SDL_SCANCODE_LSHIFT] || k[SDL_SCANCODE_RSHIFT];
    int step = fast ? 4 : 2;
    if (k[SDL_SCANCODE_LEFT] || k[SDL_SCANCODE_O]) a->cx -= step;
    if (k[SDL_SCANCODE_RIGHT] || k[SDL_SCANCODE_P]) a->cx += step;
    if (k[SDL_SCANCODE_UP] || k[SDL_SCANCODE_Q]) a->cy -= step;
    if (k[SDL_SCANCODE_DOWN] || k[SDL_SCANCODE_A]) a->cy += step;
    a->cx = a->cx < 0 ? 0 : a->cx > SCREEN_W - 1 ? SCREEN_W - 1 : a->cx;
    a->cy = a->cy < 0 ? 0 : a->cy > SCREEN_H - 1 ? SCREEN_H - 1 : a->cy;
    Input in = a->hits;
    in.mx = a->cx + 8;
    in.my = a->cy + 8;
    in.btns = 0;
    if ((mb & SDL_BUTTON_LMASK) || k[SDL_SCANCODE_SPACE] || k[SDL_SCANCODE_M] ||
        (k[SDL_SCANCODE_RETURN] && !(SDL_GetModState() & SDL_KMOD_ALT)))
        in.btns |= 1;
    if ((mb & SDL_BUTTON_RMASK) || fast)
        in.btns |= 2;
    in.rr_down = k[SDL_SCANCODE_F1] || k[SDL_SCANCODE_MINUS] || k[SDL_SCANCODE_KP_MINUS];
    in.rr_up = k[SDL_SCANCODE_F2] || k[SDL_SCANCODE_EQUALS];
    game_input(&a->game, &in);
    memset(&a->hits, 0, sizeof a->hits);
}

/* ------------------------------------------------------------ the sound */

static void SDLCALL audio_more(void *ud, SDL_AudioStream *st, int more, int total)
{
    (void)total;
    App *a = ud;
    int16_t buf[2 * 512];
    while (more > 0) {
        int n = more / 4 < 512 ? more / 4 : 512;
        if (n < 1) n = 1;
        audio_render(&a->audio, buf, n);
        SDL_PutAudioStreamData(st, buf, n * 4);
        more -= n * 4;
    }
}

/* the game's driver for the AdLib (or the Tandy): the tune playing goes on, from its start */
static void sound_open(App *a, int kind)
{
    const Blob *dat = kind == SND_TANDY ? &a->gd.tandy : &a->gd.adlib;
    if (!dat->size) {
        kind = !kind;
        dat = kind == SND_TANDY ? &a->gd.tandy : &a->gd.adlib;
    }
    if (!dat->size) return;
    if (!a->astream) {
        SDL_AudioSpec spec = { SDL_AUDIO_S16, 2, 44100 };
        if (!SDL_InitSubSystem(SDL_INIT_AUDIO)) return;
        a->astream = SDL_OpenAudioDeviceStream(SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK, &spec, audio_more, a);
        if (!a->astream) {
            SDL_Log("no sound: %s", SDL_GetError());
            return;
        }
        if (audio_open(&a->audio, kind, dat, 44100)) {
            SDL_DestroyAudioStream(a->astream);
            a->astream = NULL;
            return;
        }
        a->sound_kind = kind;
        SDL_ResumeAudioStreamDevice(a->astream);
        return;
    }
    SDL_LockAudioStream(a->astream);
    if (!audio_open(&a->audio, kind, dat, 44100)) {
        a->sound_kind = kind;
        if (a->cur_tune && (a->game.snd_opt & 2)) {
            audio_call(&a->audio, 3, a->cur_tune);
            audio_call(&a->audio, 0, 0);
        }
    }
    SDL_UnlockAudioStream(a->astream);
}

/* what the game asked the driver for, since the last time */
static void sound_requests(App *a)
{
    Game *g = &a->game;
    if (g->snd_stop) a->cur_tune = 0;
    if (g->snd_tune) a->cur_tune = g->snd_tune;
    if (a->astream && (g->snd_stop || g->snd_tune || g->snd_eff)) {
        SDL_LockAudioStream(a->astream);
        if (g->snd_stop) audio_call(&a->audio, 2, 0);
        if (g->snd_tune) {                  /* (and a tick at once, as the game: 03B4h) */
            audio_call(&a->audio, 3, g->snd_tune);
            audio_call(&a->audio, 0, 0);
        }
        if (g->snd_eff) audio_call(&a->audio, 4, g->snd_eff);
        SDL_UnlockAudioStream(a->astream);
    }
    g->snd_stop = g->snd_tune = g->snd_eff = 0;
}

/* the sound option, as the menu's (M4): music and effects, effects, none */
static void sound_option(App *a)
{
    int o = a->game.snd_opt == 3 ? 1 : a->game.snd_opt == 1 ? 0 : 3;
    a->game.snd_opt = o;
    if (!a->astream) return;
    SDL_LockAudioStream(a->astream);
    if (!(o & 2)) audio_call(&a->audio, 2, 0);
    else if (a->cur_tune) {
        audio_call(&a->audio, 3, a->cur_tune);
        audio_call(&a->audio, 0, 0);
    }
    SDL_UnlockAudioStream(a->astream);
}

static void key_hit(App *a, SDL_Keycode k)
{
    if (k >= SDLK_1 && k <= SDLK_8) a->hits.skill = (int)(k - SDLK_1) + 2;
    else if (k >= SDLK_F3 && k <= SDLK_F10) a->hits.skill = (int)(k - SDLK_F3) + 2;
    else if (k == SDLK_Z) a->hits.prev = 1;
    else if (k == SDLK_X) a->hits.next = 1;
    else if (k == SDLK_F11 || k == SDLK_H || k == SDLK_KP_PLUS || k == SDLK_PAUSE) a->hits.pause = 1;
    else if (k == SDLK_F12 || k == SDLK_K || k == SDLK_DELETE) a->hits.nuke = 1;
}

/* ------------------------------------------------------------ the screens */

static void window_title(App *a, int with_level)
{
    char title[96] = "Lemmings";
    static const char *const RATINGS[] = { "FUN", "TRICKY", "TAXING", "MAYHEM" };
    if (with_level) {
        snprintf(title, sizeof title, "Lemmings - %s %d: %.32s", RATINGS[a->level / 30],
                 a->level % 30 + 1, a->lv.title);
        for (char *p = title + strlen(title) - 1; p > title && *p == ' '; p--) *p = 0;
    }
    SDL_SetWindowTitle(a->win, title);
}

static int build_level(App *a, int n)
{
    a->level = (n % NUM_LEVELS + NUM_LEVELS) % NUM_LEVELS;
    if (level_build(&a->gd, a->level, &a->lv)) {
        SDL_Log("level %d is damaged", a->level);
        return -1;
    }
    return 0;
}

/* the level (built), from its start */
static void play_level(App *a)
{
    game_start(&a->game, &a->gd, &a->lv);
    a->over_wait = 0;
    a->scr_id = S_LEVEL;
    a->phase = P_IN;
    a->fade = 0;
    window_title(a, 1);
}

/* fade out, then on to screen id */
static void go_to(App *a, int id)
{
    a->phase = P_OUT;
    a->fade = 0;
    a->next_id = id;
    a->kq = 0;
}

static int snd_idx(App *a) { return a->game.snd_opt == 3 ? 2 : a->game.snd_opt; }

/* screen id drawn, to fade in */
static void enter(App *a, int id)
{
    a->scr_id = id;
    a->phase = P_IN;
    a->fade = 0;
    a->key = 0;
    a->click = 0;
    memcpy(a->mpal, a->gd.menu_pal, 48);
    switch (id) {
    case S_MENU:
        a->game.snd_stop = 1;
        menu_start(&a->menus, a->mscr, &a->gd, a->menu_level / 30, snd_idx(a));
        window_title(a, 0);
        settings_save(a);
        break;
    case S_PREVIEW:
        if (build_level(a, a->level)) {
            enter(a, S_MENU);
            return;
        }
        render_preview(a->mscr, &a->gd, &a->lv, a->in_type, a->mpal);
        window_title(a, 1);
        break;
    case S_LEVEL:
        play_level(a);
        break;
    case S_RESULTS:
        results_make(&a->game, &a->gd, a->level, a->code_byte, &a->res);
        if (a->res.passed) a->game.tune_next = 1;   /* (the next tune, with the next level) */
        a->congrats = a->res.passed && a->res.next >= NUM_LEVELS;
        a->menu_level = a->congrats ? 0 : a->res.next;
        if (a->congrats)
            render_congrats(a->mscr, &a->gd, a->in_type);
        else
            render_results(a->mscr, &a->gd, &a->res, a->in_type);
        settings_save(a);
        break;
    case S_CODE:
        memset(a->code, '.', 10);
        a->code_at = 0;
        a->code_ok = 0;
        a->blink = 20;
        render_code(a->mscr, &a->gd, a->code, 0, 0);
        break;
    case S_INPUT:
        render_input(a->mscr, &a->gd, 1);   /* (a pointer's always there) */
        break;
    }
}

/* the code's places, with the cursor's _ shown or not */
static void code_show(App *a, int bar)
{
    char f[10];
    memcpy(f, a->code, 10);
    if (bar && a->code_ok == 0) f[a->code_at] = '_';
    render_code(a->mscr, &a->gd, f, a->code_ok, a->menu_level);
}

/* the access code's screen, a frame (4967h): letters, Delete or Backspace, Return */
static void code_frame(App *a)
{
    if (a->code_ok) {                   /* (what came of it: a while, or a key) */
        if (--a->wait <= 0 || (a->code_ok > 0 && (a->key || a->click))) go_to(a, S_MENU);
        return;
    }
    SDL_Keycode k = a->key;
    if (--a->blink == 0) a->blink = 40;
    if (k == SDLK_ESCAPE) {
        go_to(a, S_MENU);
        return;
    }
    if (k >= SDLK_A && k <= SDLK_Z) {
        a->code[a->code_at] = (char)('A' + (k - SDLK_A));
        if (a->code_at < 9) a->code_at++;
        a->blink = 40;
    } else if (k == SDLK_BACKSPACE || k == SDLK_DELETE) {
        a->code[a->code_at] = '.';
        if (a->code_at) a->code_at--;
        a->blink = 40;
    } else if (k == SDLK_RETURN || k == SDLK_KP_ENTER) {
        int lv, cb;
        if (!code_check(&a->gd, a->code, &lv, &cb)) {
            a->menu_level = lv;
            a->code_byte = cb;
            a->code_ok = 1;
            a->wait = 120;
        } else {
            a->code_ok = -1;
            a->wait = 60;
        }
    }
    code_show(a, a->blink > 20);
}

/* the menu, a frame (4401h): F1 (or 1, Space, Return, a click) plays, F2 (2)
 * the access code, F3 (3) the sound, F4 (4) the input type, up and down the
 * rating, Esc leaves; a click on a sign does what its key does */
static void menu_frame_keys(App *a)
{
    menu_frame(&a->menus, a->mscr, &a->gd);
    SDL_Keycode k = a->key;
    int r = a->menu_level / 30;
    if (a->click == 1) {                /* a click on a sign: the sign's key (the rating's: its top up, bottom down) */
        static const SDL_Keycode SIGN_KEY[6] = { SDLK_F1, SDLK_F2, SDLK_F3, SDLK_UP, SDLK_ESCAPE, SDLK_F4 };
        static const short SIGN_XY[6][2] = { {68, 120}, {196, 120}, {324, 120}, {452, 120}, {196, 197}, {324, 197} };
        int x = a->cx * MENU_W / SCREEN_W, y = a->cy * MENU_H / SCREEN_H;
        for (int i = 0; i < 6; i++)
            if (x >= SIGN_XY[i][0] && x < SIGN_XY[i][0] + 120 && y >= SIGN_XY[i][1] + 10 && y < SIGN_XY[i][1] + 61)
                k = i == 3 && y >= SIGN_XY[i][1] + 36 ? SDLK_DOWN : SIGN_KEY[i];
    }
    if (k == SDLK_F1 || k == SDLK_1 || k == SDLK_SPACE || k == SDLK_RETURN || k == SDLK_KP_ENTER) {
        a->game.tune_next = 0;          /* (the tunes from the first again: [1F6Dh]) */
        a->game.tune_n = 0;
        a->level = a->menu_level;
        go_to(a, S_PREVIEW);
    } else if (k == SDLK_F2 || k == SDLK_2)
        go_to(a, S_CODE);
    else if (k == SDLK_F3 || k == SDLK_3) {
        sound_option(a);
        menu_icon(&a->menus, a->mscr, &a->gd, snd_idx(a));
        settings_save(a);
    } else if (k == SDLK_F4 || k == SDLK_4)
        go_to(a, S_INPUT);
    else if (k == SDLK_ESCAPE)
        go_to(a, S_QUIT);
    else if ((k == SDLK_UP || k == SDLK_DOWN) && (k == SDLK_UP ? r < 3 : r > 0)) {
        r += k == SDLK_UP ? 1 : -1;
        a->menu_level = 30 * r;
        menu_rating(&a->menus, a->mscr, &a->gd, r);
    }
}

/* one VGA frame of whatever's on */
static void step_frame(App *a)
{
    if (a->phase == P_IN) {
        if ((a->fade += 2) >= 64) a->phase = P_ON;
        if (a->scr_id == S_MENU) menu_frame(&a->menus, a->mscr, &a->gd);
        return;
    }
    if (a->phase == P_OUT) {
        if (a->scr_id == S_MENU) menu_frame(&a->menus, a->mscr, &a->gd);
        if ((a->fade += 2) < 64) return;
        if (a->next_id == S_QUIT) {
            a->scr_id = S_QUIT;
            return;
        }
        enter(a, a->next_id);
        return;
    }
    if (a->kq) {
        a->key = a->keyq[0];
        memmove(a->keyq, a->keyq + 1, (size_t)--a->kq * sizeof a->keyq[0]);
    }
    switch (a->scr_id) {
    case S_LEVEL:
        if (a->phase == P_OVER) {       /* half a second on, then faded out */
            if (++a->frame % 5) break;
            game_edge_scroll(&a->game, a->cx, a->cy);
            if (++a->over_wait == 7) go_to(a, S_RESULTS);
            break;
        }
        frame_input(a);
        if (++a->frame % 5) break;
        game_tick(&a->game);
        game_edge_scroll(&a->game, a->cx, a->cy);
        if (a->game.over) {
            a->phase = P_OVER;
            a->over_wait = 0;
        }
        break;
    case S_MENU:
        menu_frame_keys(a);
        break;
    case S_PREVIEW:                     /* Space or a click plays, Return, Esc or the right button the menu */
        if (a->key == SDLK_SPACE || a->key == SDLK_M || a->click == 1) go_to(a, S_LEVEL);
        else if (a->key == SDLK_RETURN || a->key == SDLK_KP_ENTER || a->key == SDLK_ESCAPE || a->click == 2)
            go_to(a, S_MENU);
        break;
    case S_RESULTS:                     /* on to the next (or this again), or the menu */
        if (a->congrats) {
            if (a->key || a->click) go_to(a, S_MENU);
        } else if (a->key == SDLK_SPACE || a->key == SDLK_M || a->click == 1) {
            a->level = a->menu_level;
            go_to(a, S_PREVIEW);
        } else if (a->key == SDLK_RETURN || a->key == SDLK_KP_ENTER || a->key == SDLK_ESCAPE || a->click == 2)
            go_to(a, S_MENU);
        break;
    case S_CODE:
        code_frame(a);
        break;
    case S_INPUT:                       /* 1 the mouse, 2 a joystick (the keys' words), 3 the keys */
        if (a->key >= SDLK_1 && a->key <= SDLK_3) {
            a->in_type = (int)(a->key - SDLK_1);
            a->in_set = 1;
            go_to(a, S_MENU);
        } else if (a->key == SDLK_ESCAPE || a->click)
            go_to(a, S_MENU);
        break;
    }
    a->key = 0;
    a->click = 0;
}

int main(int argc, char **argv)
{
    static App a;
    const char *given = NULL;
    int level = -1, tandy = 0;
    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--level") && i + 1 < argc) level = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--tandy")) tandy = 1;
        else if (!strcmp(argv[i], "--version")) {
            printf("Lemmings SDL3 remake %s\n", LEM_VERSION);
            return 0;
        }
        else given = argv[i];
    }
    if (!SDL_Init(SDL_INIT_VIDEO)) {
        fprintf(stderr, "SDL: %s\n", SDL_GetError());
        return 1;
    }
    if (!SDL_CreateWindowAndRenderer("Lemmings", 960, 720, SDL_WINDOW_RESIZABLE | SDL_WINDOW_HIGH_PIXEL_DENSITY,
                                     &a.win, &a.ren)) {
        fprintf(stderr, "SDL: %s\n", SDL_GetError());
        return 1;
    }
    int vsync = SDL_SetRenderVSync(a.ren, 1);
    a.screen = SDL_CreateTexture(a.ren, SDL_PIXELFORMAT_XRGB8888, SDL_TEXTUREACCESS_STREAMING, SCREEN_W, SCREEN_H);
    SDL_SetTextureScaleMode(a.screen, SDL_SCALEMODE_NEAREST);
    a.menu = SDL_CreateTexture(a.ren, SDL_PIXELFORMAT_XRGB8888, SDL_TEXTUREACCESS_STREAMING, MENU_W, MENU_H);
    SDL_SetTextureScaleMode(a.menu, SDL_SCALEMODE_NEAREST);
    a.game.snd_opt = 3;
    a.in_type = 2;
    a.code_byte = -1;
    tandy |= settings_load(&a);
    if (load_game(&a, given)) {
        SDL_Quit();
        return 1;
    }
    if (a.code_byte < 0) a.code_byte = a.gd.code_byte;
    sound_open(&a, tandy ? SND_TANDY : SND_ADLIB);
    a.cx = 160;
    a.cy = 80;
    SDL_HideCursor();
    if (level >= 0) {                   /* (straight into a level) */
        a.menu_level = level % NUM_LEVELS;
        if (build_level(&a, level))
            enter(&a, S_MENU);
        else
            play_level(&a);
    } else
        enter(&a, S_MENU);
    Uint64 next = SDL_GetTicksNS();
    long vframes = 0;
    while (a.scr_id != S_QUIT) {
        SDL_Event e;
        while (SDL_PollEvent(&e)) {
            if (e.type == SDL_EVENT_QUIT) a.scr_id = S_QUIT;
            if (e.type == SDL_EVENT_MOUSE_MOTION) {
                mouse_to_screen(&a, e.motion.x, e.motion.y);
                if (!a.mouse_seen && !a.in_set && a.in_type != 0) {
                    a.in_type = 0;          /* (the mouse's words once it has moved, until one's chosen) */
                }
                a.mouse_seen = 1;
            }
            if (e.type == SDL_EVENT_MOUSE_BUTTON_DOWN)
                a.click = e.button.button == SDL_BUTTON_RIGHT ? 2 : 1;
            if (e.type != SDL_EVENT_KEY_DOWN || e.key.repeat) continue;
            SDL_Keycode k = e.key.key;
            if ((k == SDLK_RETURN && (e.key.mod & SDL_KMOD_ALT)) ||
                (k == SDLK_F && (e.key.mod & (SDL_KMOD_CTRL | SDL_KMOD_GUI)))) {
                SDL_SetWindowFullscreen(a.win, !(SDL_GetWindowFlags(a.win) & SDL_WINDOW_FULLSCREEN));
                settings_save(&a);
            } else if (k == SDLK_F9) {
                a.square = !a.square;
                settings_save(&a);
            } else if (a.scr_id != S_LEVEL) {
                if (a.scr_id != S_CODE && k == SDLK_T) {
                    sound_open(&a, !a.sound_kind);
                    settings_save(&a);
                } else
                    if (a.kq < 16) a.keyq[a.kq++] = k;
            } else if (k == SDLK_ESCAPE) {
                if (a.phase == P_ON) go_to(&a, S_MENU);
            } else if (k == SDLK_T) {
                sound_open(&a, !a.sound_kind);
                settings_save(&a);
            } else if (k == SDLK_S) {
                sound_option(&a);
                settings_save(&a);
            } else if (k == SDLK_N || k == SDLK_B) {
                if (!build_level(&a, a.level + (k == SDLK_N ? 1 : -1))) play_level(&a);
                next = SDL_GetTicksNS();
            } else
                key_hit(&a, k);
        }
        Uint64 now = SDL_GetTicksNS();
        if (now > next && now - next > 15 * FRAME_NS) next = now;     /* (far behind: catch up no more) */
        while (now >= next && a.scr_id != S_QUIT) {     /* a VGA frame */
            next += FRAME_NS;
            step_frame(&a);
            sound_requests(&a);
            script_frame(&a, ++vframes);
        }
        if (a.scr_id != S_QUIT) present(&a);
        if (!vsync)
            SDL_Delay(1);
    }
    settings_save(&a);
    if (a.astream) SDL_DestroyAudioStream(a.astream);
    gamedata_free(&a.gd);
    SDL_Quit();
    return 0;
}
