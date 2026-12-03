/* lemcode.c: access codes. "lemcode GAME" checks that every code the results
 * give (each level, %, code byte) is taken back as its level and byte;
 * "lemcode GAME LEVEL PCT" prints one. */
#include "../src/core/core.h"
#include "../src/core/files.h"
#include <stdio.h>
#include <stdlib.h>

int main(int argc, char **argv)
{
    static GameData gd;
    GameDir dir;
    char err[256], code[11];
    if (argc < 2 || gamedir_open(&dir, argv[1]) || gamedata_load(&gd, gamedir_read, &dir, err, sizeof err)) return 1;
    if (argc > 3) {
        access_code(&gd, atoi(argv[2]), atoi(argv[3]), gd.code_byte, code);
        printf("%s\n", code);
        return 0;
    }
    int bad = 0, n = 0;
    for (int lv = 0; lv < NUM_LEVELS; lv++)
        for (int pct = 0; pct <= 100; pct++)
            for (int cb = 0; cb < 16; cb++) {
                int l, b;
                access_code(&gd, lv, pct, cb, code);
                n++;
                if (code_check(&gd, code, &l, &b) || l != lv || b != cb) {
                    if (bad++ < 5) printf("level %d %d%% byte %d: %s back as %d %d\n", lv, pct, cb, code, l, b);
                }
            }
    printf("%d of %d codes taken back right\n", n - bad, n);
    return bad != 0;
}
