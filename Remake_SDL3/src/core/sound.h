/* Lemmings (1991) - SDL3 desktop remake
 * sound.h: the game's own sound drivers, ADLIB.DAT (an AdLib's OPL2) and
 * TANDYSND.DAT (a Tandy 1000's SN76496), ported instruction by instruction
 * from the 8086 (Original_IBM/docs/disasm/adlib_driver.lst, tandy_driver.lst).
 * Each runs on its own 64K copy of the driver's segment, as the original runs
 * in its own, so the tunes, the effects and their quirks are the driver's.
 * What a driver writes to its chip goes to the out callback; the chips
 * themselves are in src/audio/. No SDL here. */
#ifndef LEM_SOUND_H
#define LEM_SOUND_H
#include "core.h"

enum { SND_ADLIB = 0, SND_TANDY = 1 };

/* an OPL2 register write (reg 0-255, val), or for the SN76496 reg -1 and the
 * byte sent to its port */
typedef void (*SndOut)(void *ud, int reg, int val);

typedef struct {
    int kind;
    uint16_t dx;                    /* (the AdLib driver's DX in a tick)*/
    SndOut out;
    void *ud;
    uint8_t m[65536];               /* the driver's segment */
} SndDriver;

/* the driver from its .DAT file (as on the disk): 0, or -1 if it isn't one */
int snd_driver_init(SndDriver *d, int kind, const Blob *dat, SndOut out, void *ud);

/* INT 61h with AH, AL, as the game calls it: 0 tick (once a VGA frame),
 * 2 stop everything, 3 tune AL (1-21) on the next tick, 4 effect AL (1-18),
 * 5 the "tune playing" byte */
void snd_call(SndDriver *d, int ah, int al);

#define SND_TICK_HZ (25175000.0 / 800 / 449)       /* a VGA frame: 70.086 Hz */

#endif
