/* Lemmings (1991) - SDL3 desktop remake
 * audio.h: the game's sound, as a PC with an AdLib (or a Tandy 1000) made it:
 * the game's own driver (src/core/sound.c) ticked once a VGA frame, 70.086
 * times a second, playing on an emulated chip: an OPL2 (Nuked OPL3, in its
 * OPL2 mode) or the SN76496. Samples out are 16-bit stereo. No SDL here: the
 * app feeds audio_render's samples to SDL. */
#ifndef LEM_AUDIO_H
#define LEM_AUDIO_H
#include "../core/sound.h"
#include "../../third_party/nuked-opl3/opl3.h"
#include "sn76496.h"

typedef struct {
    int rate;
    SndDriver drv;
    opl3_chip opl;
    Sn76496 sn;
    uint8_t e0[256];                /* the waveform registers written, and whether */
    int wse;                        /* the OPL2's waveform select is on (register 01h bit 5) */
    double per_tick, until_tick;    /* samples a driver tick, and to the next */
    float dc_x, dc_y;               /* (the SN76496's output, centred) */
    uint8_t q[256][2];              /* the game's calls, for the next tick */
    int nq;
} Audio;

/* the driver (SND_ADLIB or SND_TANDY) from its .DAT file: 0, or -1 */
int audio_open(Audio *a, int kind, const Blob *dat, int rate);
/* an INT 61h call (AH 2-5), made just before the next tick */
void audio_call(Audio *a, int ah, int al);
/* frames of 16-bit stereo */
void audio_render(Audio *a, int16_t *out, int frames);
#endif
