/* Lemmings (1991) - SDL3 desktop remake
 * audio.c: see audio.h. */
#include "audio.h"
#include <string.h>

#define TANDY_CLOCK 3579545.0

static void chip_out(void *ud, int reg, int val)
{
    Audio *a = ud;
    if (a->drv.kind == SND_TANDY) {
        sn_write(&a->sn, (uint8_t)val);
        return;
    }
    /* (buffered: the chip takes each write a moment after the last, as the
     * driver's delays space them, so a key off and on again is heard) */
    /* the OPL2 plays waveforms 1-3 only with register 01h bit 5 set; Nuked OPL3
     * always does, so they're held back until it is */
    if (reg == 0x01) {
        int on = (val & 0x20) != 0;
        if (on != a->wse) {
            a->wse = on;
            for (int r = 0xE0; r < 0x100; r++) OPL3_WriteRegBuffered(&a->opl, (uint16_t)r, on ? a->e0[r] : 0);
        }
        OPL3_WriteRegBuffered(&a->opl, 0x01, (uint8_t)(val & ~0x20));
        return;
    }
    if (reg >= 0xE0) {
        a->e0[reg] = (uint8_t)val;
        if (!a->wse) val = 0;
    }
    OPL3_WriteRegBuffered(&a->opl, (uint16_t)reg, (uint8_t)val);
}

int audio_open(Audio *a, int kind, const Blob *dat, int rate)
{
    memset(a, 0, sizeof *a);
    a->rate = rate;
    if (snd_driver_init(&a->drv, kind, dat, chip_out, a)) return -1;
    OPL3_Reset(&a->opl, (uint32_t)rate);
    sn_reset(&a->sn, TANDY_CLOCK, rate);
    a->per_tick = rate / SND_TICK_HZ;
    a->until_tick = a->per_tick;
    snd_call(&a->drv, 2, 0);                   /* (as the game, after loading it) */
    return 0;
}

void audio_call(Audio *a, int ah, int al)
{
    if (a->nq < 256) {
        a->q[a->nq][0] = (uint8_t)ah;
        a->q[a->nq][1] = (uint8_t)al;
        a->nq++;
    }
}

static void tick(Audio *a)
{
    for (int i = 0; i < a->nq; i++) snd_call(&a->drv, a->q[i][0], a->q[i][1]);
    a->nq = 0;
    snd_call(&a->drv, 0, 0);
}

void audio_render(Audio *a, int16_t *out, int frames)
{
    for (int i = 0; i < frames; i++) {
        if (--a->until_tick <= 0) {
            a->until_tick += a->per_tick;
            tick(a);
        }
        if (a->drv.kind == SND_TANDY) {
            float x = sn_sample(&a->sn);
            a->dc_y = x - a->dc_x + 0.995f * a->dc_y;
            a->dc_x = x;
            float v = a->dc_y * 32767 * 0.65f;
            int s = v > 32767 ? 32767 : v < -32768 ? -32768 : (int)v;
            out[2 * i] = out[2 * i + 1] = (int16_t)s;
        } else {
            int16_t b[2];
            OPL3_GenerateResampled(&a->opl, b);
            int l = b[0] * 5 / 4, r = b[1] * 5 / 4;
            out[2 * i] = (int16_t)(l > 32767 ? 32767 : l < -32768 ? -32768 : l);
            out[2 * i + 1] = (int16_t)(r > 32767 ? 32767 : r < -32768 ? -32768 : r);
        }
    }
}
