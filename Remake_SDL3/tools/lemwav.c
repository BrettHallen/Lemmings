/* lemwav.c: a tune (or an effect) as the game plays it, to a .wav file.
 *   lemwav GAME_FOLDER adlib|tandy TUNE SECONDS OUT.wav [EFFECT]
 * TUNE 1-21 (0: none); EFFECT 1-18, a second in. */
#include "../src/core/core.h"
#include "../src/core/files.h"
#include "../src/audio/audio.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void le(FILE *f, uint32_t v, int n) { for (int i = 0; i < n; i++) fputc(v >> 8 * i & 255, f); }

int main(int argc, char **argv)
{
    static Audio a;
    GameDir dir;
    Blob dat;
    if (argc < 6) return 2;
    int kind = !strcmp(argv[2], "tandy") ? SND_TANDY : SND_ADLIB;
    if (gamedir_open(&dir, argv[1]) || gamedir_read(&dir, kind == SND_TANDY ? "tandysnd.dat" : "adlib.dat", &dat))
        return 1;
    const int rate = 44100;
    if (audio_open(&a, kind, &dat, rate)) return 1;
    int tune = atoi(argv[3]), eff = argc > 6 ? atoi(argv[6]) : 0;
    long n = (long)(atof(argv[4]) * rate);
    if (tune) { audio_call(&a, 3, tune); audio_call(&a, 0, 0); }
    FILE *f = fopen(argv[5], "wb");
    if (!f) return 1;
    fwrite("RIFF", 1, 4, f); le(f, 36 + (uint32_t)n * 4, 4); fwrite("WAVEfmt ", 1, 8, f);
    le(f, 16, 4); le(f, 1, 2); le(f, 2, 2); le(f, rate, 4); le(f, rate * 4, 4); le(f, 4, 2); le(f, 16, 2);
    fwrite("data", 1, 4, f); le(f, (uint32_t)n * 4, 4);
    int16_t buf[2 * 441];
    int peak = 0;
    for (long i = 0; i < n; i += 441) {
        if (eff && i == rate) audio_call(&a, 4, eff);
        audio_render(&a, buf, 441);
        for (int k = 0; k < 2 * 441; k++) {
            if (abs(buf[k]) > peak) peak = abs(buf[k]);
            le(f, (uint16_t)buf[k], 2);
        }
    }
    fclose(f);
    printf("peak %d\n", peak);
    return 0;
}
