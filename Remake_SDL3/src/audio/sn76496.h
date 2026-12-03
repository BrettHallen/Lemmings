/* Lemmings (1991) - SDL3 desktop remake
 * sn76496.h: the Tandy 1000's sound chip, the TI SN76496: three square-wave
 * tones and a noise, each with 16 volumes 2 dB apart. Its counters are
 * stepped at its clock / 16 and the output averaged down to the sample rate. */
#ifndef LEM_SN76496_H
#define LEM_SN76496_H
#include <stdint.h>

typedef struct {
    uint16_t period[4];
    uint8_t vol[4], latch, noise_ctl;
    uint16_t count[4], lfsr;
    int8_t out[4];
    double step, acc;               /* counter steps a sample, and the part left over */
} Sn76496;

void sn_reset(Sn76496 *s, double clock, int rate);
void sn_write(Sn76496 *s, uint8_t b);
float sn_sample(Sn76496 *s);        /* the next sample, -1 to 1 */
#endif
