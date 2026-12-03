/* lemshot.c: a level's screen after so many ticks, as a .bmp (the checks'
 * screenshots; no window needed).
 *   lemshot GAME_FOLDER LEVEL TICKS OUT.bmp [SCROLL|-] [PLAYER_FILE]
 * PLAYER_FILE is lemrun's scripted-player format; its cursor is drawn too.
 * TICKS "results": the level played to its end, then the results screen;
 * "menu" (after 600 frames), "preview", "code", "input": those screens. */
#include "../src/core/core.h"
#include "../src/core/files.h"
#include "../src/app/render.h"
#include "../src/app/menus.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void le32(FILE *f, uint32_t v) { fputc(v & 255, f); fputc(v >> 8 & 255, f); fputc(v >> 16 & 255, f); fputc(v >> 24, f); }
static void le16(FILE *f, int v) { fputc(v & 255, f); fputc(v >> 8 & 255, f); }

int main(int argc, char **argv)
{
    static GameData gd;
    static Level lv;
    static Game g;
    static uint8_t scr[MENU_W * MENU_H];
    uint32_t pal[16];
    GameDir dir;
    char err[256];
    if (argc < 5) return 2;
    if (gamedir_open(&dir, argv[1]) || gamedata_load(&gd, gamedir_read, &dir, err, sizeof err)) {
        fprintf(stderr, "lemshot: %s\n", err);
        return 1;
    }
    if (level_build(&gd, atoi(argv[2]), &lv)) return 1;
    game_start(&g, &gd, &lv);
    uint8_t *script = NULL;
    long slen = 0;
    if (argc > 6) {
        FILE *s = fopen(argv[6], "rb");
        if (!s) return 1;
        fseek(s, 0, SEEK_END);
        slen = ftell(s) / 7;
        fseek(s, 0, SEEK_SET);
        script = malloc((size_t)slen * 7 + 1);
        if (fread(script, 7, (size_t)slen, s) != (size_t)slen) return 1;
        fclose(s);
        for (int i = 0; i < 8; i++) g.skills[i] = 20;
    }
    int SW = MENU_W, SH = MENU_H, k = 1;
    const char *mode = argv[3];
    if (!strcmp(mode, "menu") || !strcmp(mode, "preview") || !strcmp(mode, "code") || !strcmp(mode, "input")) {
        static Menu m;
        uint8_t p6[48];
        memcpy(p6, gd.menu_pal, 48);
        if (mode[0] == 'm') {
            menu_start(&m, scr, &gd, lv.n / 30, 2);
            for (int i = 0; i < 600; i++) menu_frame(&m, scr, &gd);
        } else if (mode[0] == 'p') render_preview(scr, &gd, &lv, 2, p6);
        else if (mode[0] == 'c') render_code(scr, &gd, "NMBMJNNGFW", 1, lv.n);
        else render_input(scr, &gd, 1);
        palette_argb(p6, 0, 63, pal);
        goto write;
    }
    int res = !strcmp(argv[3], "results");
    int ticks = res ? 100000 : atoi(argv[3]), mx = -1, my = -1;
    for (int t = 0; t <= ticks && !g.over; t++) {
        const uint8_t *e = script && t < slen ? script + t * 7 : NULL;
        if (t) {
            if (e) g.scroll = (int16_t)(e[0] | e[1] << 8);
            game_tick(&g);
        }
        if (e) {
            Input in = { (int16_t)(e[2] | e[3] << 8), (int16_t)(e[4] | e[5] << 8), e[6], 0, 0, 0, 0, 0, 0, 0 };
            mx = in.mx;
            my = in.my;
            for (int k = 0; k < 5; k++) game_input(&g, &in);
        }
    }
    if (argc > 5 && strcmp(argv[5], "-")) {
        int s = atoi(argv[5]);
        g.scroll = s < lv.scroll_lo ? lv.scroll_lo : s > lv.scroll_hi ? lv.scroll_hi : s;
    }
    SW = SCREEN_W, SH = SCREEN_H, k = 2;
    if (res) {
        Results r;
        results_make(&g, &gd, lv.n, gd.code_byte, &r);
        render_results(scr, &gd, &r, 2);
        palette_argb(gd.menu_pal, 0, 63, pal);
        SW = MENU_W, SH = MENU_H, k = 1;
    } else {
        render_level(scr, &gd, &g);
        if (mx >= 0) render_cursor(scr, mx - 8, my - 8, g.under_n > 0);
        render_palette(&lv, pal);
    }
write:;
    FILE *f = fopen(argv[4], "wb");
    if (!f) return 1;
    int W = SW * k, H = SH * k;                 /* (the level's doubled) */
    fputc('B', f); fputc('M', f); le32(f, 54 + W * H * 3); le32(f, 0); le32(f, 54);
    le32(f, 40); le32(f, (uint32_t)W); le32(f, (uint32_t)H); le16(f, 1); le16(f, 24);
    le32(f, 0); le32(f, (uint32_t)(W * H * 3)); le32(f, 2835); le32(f, 2835); le32(f, 0); le32(f, 0);
    for (int y = H - 1; y >= 0; y--)
        for (int x = 0; x < W; x++) {
            uint32_t c = pal[scr[(y / k) * SW + x / k] & 15];
            fputc(c & 255, f); fputc(c >> 8 & 255, f); fputc(c >> 16 & 255, f);
        }
    fclose(f);
    return 0;
}
