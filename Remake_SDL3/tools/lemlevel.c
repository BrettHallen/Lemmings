/* lemlevel.c: writes each level as built (terrain, trigger map, drop points,
 * scroll range, objects), for test/check_levels.py to hold against lemconv's.
 *   lemlevel GAME_FOLDER OUT_FOLDER */
#include "../src/core/core.h"
#include "../src/core/files.h"
#include <stdio.h>

int main(int argc, char **argv)
{
    static GameData gd;
    static Level lv;
    GameDir dir;
    char err[256];
    if (argc != 3) return 2;
    if (gamedir_open(&dir, argv[1]) || gamedata_load(&gd, gamedir_read, &dir, err, sizeof err)) {
        fprintf(stderr, "lemlevel: %s\n", err);
        return 1;
    }
    for (int n = 0; n < NUM_LEVELS; n++) {
        char path[1200];
        if (level_build(&gd, n, &lv)) return 1;
        snprintf(path, sizeof path, "%s/L%03d.bin", argv[2], n);
        FILE *f = fopen(path, "wb");
        fwrite(lv.terrain, 1, sizeof lv.terrain, f);
        fwrite(lv.trig, 1, sizeof lv.trig, f);
        fwrite(lv.drop, 1, sizeof lv.drop, f);
        int16_t v[4] = { (int16_t)lv.ndoors, (int16_t)lv.scroll_lo, (int16_t)lv.scroll_hi, 0 };
        fwrite(v, 1, sizeof v, f);
        for (int i = 0; i < 32; i++) {
            Object *o = &lv.obj[i];
            uint8_t b[6] = { o->type, o->draw, o->anim, o->frame, o->nfr, o->show };
            fwrite(b, 1, 6, f);
        }
        fwrite(lv.pal6, 1, 48, f);
        fclose(f);
    }
    return 0;
}
