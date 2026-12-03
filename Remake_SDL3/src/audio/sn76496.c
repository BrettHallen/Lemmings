/* Lemmings (1991) - SDL3 desktop remake
 * sn76496.c: the TI SN76496 (see sn76496.h). The noise is a 16-bit shift
 * register, white noise fed back from bits 1 and 2 (taps 0006h, as VGM players
 * model the SN76496), and a write to the noise control resets it: the Tandy
 * driver writes it every tick, which gives its drums their colour. */
#include "sn76496.h"
#include <string.h>

static const float VOL[16] = {
    1.0f, 0.794f, 0.631f, 0.501f, 0.398f, 0.316f, 0.251f, 0.200f,
    0.158f, 0.126f, 0.100f, 0.079f, 0.063f, 0.050f, 0.040f, 0.0f
};

void sn_reset(Sn76496 *s, double clock, int rate)
{
    memset(s, 0, sizeof *s);
    for (int i = 0; i < 4; i++) {
        s->vol[i] = 15;
        s->out[i] = 1;
    }
    s->lfsr = 0x8000;
    s->step = clock / 16 / rate;
}

void sn_write(Sn76496 *s, uint8_t b)
{
    if (b & 0x80) {
        s->latch = (b >> 4) & 7;
        int ch = s->latch >> 1;
        if (s->latch & 1)
            s->vol[ch] = b & 15;
        else if (ch == 3) {
            s->noise_ctl = b & 7;
            s->lfsr = 0x8000;
        } else
            s->period[ch] = (uint16_t)((s->period[ch] & 0x3F0) | (b & 15));
    } else {
        int ch = s->latch >> 1;
        if (s->latch & 1)
            s->vol[ch] = b & 15;
        else if (ch < 3)
            s->period[ch] = (uint16_t)((s->period[ch] & 15) | (b & 0x3F) << 4);
    }
}

/* one step of the counters at clock / 16 */
static void step(Sn76496 *s)
{
    for (int ch = 0; ch < 3; ch++) {
        if (s->count[ch]) s->count[ch]--;
        if (!s->count[ch]) {
            int p = s->period[ch] ? s->period[ch] : 0x400;
            s->count[ch] = (uint16_t)p;
            s->out[ch] = p <= 1 ? 1 : (int8_t)-s->out[ch];
        }
    }
    if (s->count[3]) s->count[3]--;
    if (!s->count[3]) {
        int r = s->noise_ctl & 3;
        s->count[3] = (uint16_t)(r < 3 ? 0x10 << r : (s->period[2] ? s->period[2] : 0x400));
        s->out[3] = (int8_t)-s->out[3];
        if (s->out[3] > 0) {            /* the register shifts on every second flip */
            int fb = s->noise_ctl & 4 ? ((s->lfsr >> 1 ^ s->lfsr >> 2) & 1) : (s->lfsr & 1);
            s->lfsr = (uint16_t)(s->lfsr >> 1 | fb << 15);
        }
    }
}

float sn_sample(Sn76496 *s)
{
    float sum = 0;
    int n = 0;
    s->acc += s->step;
    while (s->acc >= 1) {
        s->acc -= 1;
        step(s);
        float v = 0;
        for (int ch = 0; ch < 3; ch++) v += VOL[s->vol[ch]] * s->out[ch];
        v += VOL[s->vol[3]] * ((s->lfsr & 1) ? 1.0f : -1.0f);
        sum += v;
        n++;
    }
    return n ? sum / n * 0.25f : 0;
}
