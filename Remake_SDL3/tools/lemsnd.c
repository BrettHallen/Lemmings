/* lemsnd.c: a sound driver run on a script of INT 61h calls, writing what it
 * sends its chip after each call (for test/sound_check.py).
 *   lemsnd GAME_FOLDER adlib|tandy SCRIPT OUT
 * SCRIPT: (AH, AL) byte pairs. OUT: for each call, a little-endian word of
 * how many writes, then each as two bytes: register and value (OPL2), or 0
 * and the byte (SN76496). */
#include "../src/core/core.h"
#include "../src/core/files.h"
#include "../src/core/sound.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static uint8_t buf[1 << 20];
static int nbuf;

static void out(void *ud, int reg, int val)
{
    (void)ud;
    if (nbuf + 2 <= (int)sizeof buf) {
        buf[nbuf++] = (uint8_t)(reg < 0 ? 0 : reg);
        buf[nbuf++] = (uint8_t)val;
    }
}

int main(int argc, char **argv)
{
    static SndDriver d;
    GameDir dir;
    Blob dat;
    if (argc != 5) return 2;
    int kind = !strcmp(argv[2], "tandy") ? SND_TANDY : SND_ADLIB;
    if (gamedir_open(&dir, argv[1]) || gamedir_read(&dir, kind == SND_TANDY ? "tandysnd.dat" : "adlib.dat", &dat))
        return 1;
    if (snd_driver_init(&d, kind, &dat, out, NULL)) {
        fprintf(stderr, "lemsnd: not a driver this knows\n");
        return 1;
    }
    FILE *s = fopen(argv[3], "rb"), *f = fopen(argv[4], "wb");
    if (!s || !f) return 1;
    int ah, al;
    while ((ah = fgetc(s)) != EOF && (al = fgetc(s)) != EOF) {
        nbuf = 0;
        snd_call(&d, ah, al);
        fputc(nbuf / 2 & 255, f);
        fputc(nbuf / 2 >> 8, f);
        fwrite(buf, 1, (size_t)nbuf, f);
    }
    fclose(f);
    fclose(s);
    return 0;
}
