/* Lemmings (1991) - SDL3 desktop remake
 * sound.c: the game's two sound drivers, ported from the 8086 instruction by
 * instruction (the addresses are the drivers' own, from
 * Original_IBM/docs/disasm/adlib_driver.lst and tandy_driver.lst). Both work
 * on the driver's segment in d->m, as the originals do, so a value read past
 * a table reads what the original reads there. */
#include "sound.h"
#include <string.h>

#define M (d->m)

static uint16_t rw(const SndDriver *d, uint16_t a) { return (uint16_t)(M[a] | M[(uint16_t)(a + 1)] << 8); }
static void ww(SndDriver *d, uint16_t a, uint16_t v) { M[a] = (uint8_t)v; M[(uint16_t)(a + 1)] = (uint8_t)(v >> 8); }

/* ================================================================ AdLib (adlib.dat) */

/* write_reg (0559h): AH to register AL */
static void ad_wr(SndDriver *d, uint16_t ax) { d->out(d->ud, ax & 0xFF, ax >> 8); }

/* stop_tune (03AAh): key off each voice the tune used */
static void ad_stop_tune(SndDriver *d)
{
    uint16_t di = 0x5AC;
    uint32_t cx = rw(d, 0xB6C);
    if (!cx) cx = 0x10000;                  /* (LOOP with CX 0) */
    for (; cx; cx--) {
        ad_wr(d, rw(d, (uint16_t)(di + 8)));
        M[(uint16_t)(di + 0x10)] = 0;
        di = (uint16_t)(di + 0x14);
    }
    ww(d, 0xED, 0);
}

/* set_frequency (0349h): the note at +0 to an F-number and block, key on */
static void ad_set_freq(SndDriver *d, uint16_t di)
{
    uint8_t al = (uint8_t)(M[di] + M[di + 0x12] + 4);
    uint8_t bl = M[(uint16_t)(0xAA7 + al)];
    uint8_t semi = M[(uint16_t)(0xB07 + al)];
    uint16_t ax = (uint16_t)((uint8_t)(semi << 4) * 2);
    ax = rw(d, (uint16_t)(0x927 + ax));
    bl--;
    if (ax & 0x8000) bl++;
    if (bl & 0x80) {
        bl++;
        ax = (uint16_t)((int16_t)ax >> 1);
    }
    d->out(d->ud, (uint8_t)(M[di + 7] + 0xA0), ax & 0xFF);
    uint8_t ah = (uint8_t)((ax >> 8) & 3);
    ah |= (uint8_t)(bl << 2);
    uint16_t v = (uint16_t)(ah << 8 | (uint8_t)(M[di + 7] + 0xB0));
    ww(d, (uint16_t)(di + 8), v);
    ad_wr(d, v | 0x2000);
}

/* the level registers (40h) of the modulator (DL) and the carrier (DH) */
static void ad_levels(SndDriver *d, uint16_t di, uint16_t si, int mod, int car)
{
    uint8_t dl = (uint8_t)d->dx, dh = (uint8_t)(d->dx >> 8);
    if (mod) {
        uint8_t ah = M[(uint16_t)(0x8A7 + (M[di + 0xE] & 0x7F))];
        ah |= (uint8_t)(M[(uint16_t)(si + 0xC)] << 2) & 0xC0;
        d->out(d->ud, (uint8_t)(dl + 0x40), ah);
    }
    if (car) {
        uint8_t bl = (uint8_t)(M[di + 0xF] + M[(uint16_t)(si + 0xA)]) & 0x7F;
        uint8_t ah = M[(uint16_t)(0x8A7 + bl)];
        uint8_t c = M[(uint16_t)(si + 0xC)];
        ah |= (uint8_t)(c >> 2 | c << 6) & 0xC0;
        d->out(d->ud, (uint8_t)(dh + 0x40), ah);
    }
}

/* read_event (019Eh): pattern bytes until one that takes time */
static void ad_read_event(SndDriver *d, uint16_t di, uint16_t bx)
{
    for (;;) {
        uint8_t al = M[bx];
        bx++;
        if (al < 0x80) {                            /* a note */
            M[di] = al;
            ad_wr(d, rw(d, (uint16_t)(di + 8)));
            ad_set_freq(d, di);
            goto set_length;
        }
        if (al >= 0xE0) {                           /* note length */
            M[di + 0x11] = (uint8_t)(al - 0xDF);
            continue;
        }
        if (al >= 0xC0) {                           /* instrument (0248h) */
            al = (uint8_t)(al - 0xC0);
            M[di + 4] = al;
            al--;
            uint16_t ax = (uint16_t)((uint8_t)(al << 3) * 2);
            uint16_t si = rw(d, 0xB68);
            if (di >= 0x5FC) si = 0x54E3;
            si = (uint16_t)(si + ax);
            ww(d, (uint16_t)(di + 2), si);
            d->dx = rw(d, (uint16_t)(di + 5));
            uint8_t dl = (uint8_t)d->dx, dh = (uint8_t)(d->dx >> 8);
#define S(o) M[(uint16_t)(si + (o))]
            d->out(d->ud, (uint8_t)(dl + 0x60), S(0));
            d->out(d->ud, (uint8_t)(dh + 0x60), S(1));
            d->out(d->ud, (uint8_t)(dl + 0x80), S(2));
            d->out(d->ud, (uint8_t)(dh + 0x80), S(3));
            d->out(d->ud, (uint8_t)(dl + 0xE0), S(6));
            d->out(d->ud, (uint8_t)(dh + 0xE0), S(7));
            d->out(d->ud, (uint8_t)(M[di + 7] + 0xC0), S(9));
            d->out(d->ud, (uint8_t)(dl + 0x20), S(4));
            d->out(d->ud, (uint8_t)(dh + 0x20), S(5));
            M[di + 0x12] = S(8);
            M[di + 0xE] = S(0xA);
            ad_levels(d, di, si, 1, 0);
            M[di + 0xF] = S(0xB);
            ad_levels(d, di, si, 0, 1);
            M[di + 0x12] = S(8);
#undef S
            continue;
        }
        if (al >= 0xB0) {                           /* level (01F4h) */
            M[di + 0xE] = M[bx];
            bx++;
            ad_levels(d, di, rw(d, (uint16_t)(di + 2)), 1, 1);
            continue;
        }
        switch (rw(d, (uint16_t)(0x3EA + (uint8_t)(al * 2)))) {
        case 0x0415: {                              /* end of pattern */
            uint16_t b = rw(d, (uint16_t)(di + 0xA));
            uint16_t cx = rw(d, b);
            b = (uint16_t)(b + 2);
            if (!cx) {                              /* order_loop (03FAh) */
                b = (uint16_t)(rw(d, b) + 0xB6E);
                cx = (uint16_t)(rw(d, b) + 0xB6E);
                b = (uint16_t)(b + 2);
            } else
                cx = (uint16_t)(cx + 0xB6E);
            ww(d, (uint16_t)(di + 0xA), b);
            ww(d, (uint16_t)(di + 0xC), cx);
            bx = cx;
            continue;
        }
        case 0x01C0:                                /* rest */
            ad_wr(d, rw(d, (uint16_t)(di + 8)));
            M[di + 0x13] = 0;
            goto set_length;
        case 0x01B3:                                /* tie */
            goto set_length;
        case 0x03AA:                                /* stop the tune */
            ad_stop_tune(d);
            return;
        case 0x0430:                                /* transpose */
            M[di + 0x12] = M[bx];
            bx++;
            continue;
        case 0x043A:                                /* voice off */
            ad_wr(d, rw(d, (uint16_t)(di + 8)));
            M[di + 0x10] = 0;
            return;
        case 0x0447:                                /* slide up, down */
            M[di + 0x13] = 1;
            continue;
        case 0x044F:
            M[di + 0x13] = 0xFF;
            continue;
        default:                                    /* (88h-AFh: no command; the driver would run off) */
            return;
        }
set_length:
        ww(d, (uint16_t)(di + 0xC), bx);
        M[di + 1] = M[di + 0x11];
        return;
    }
}

/* voice_update (0177h) */
static void ad_voice(SndDriver *d, uint16_t di)
{
    if (!M[di + 0x10]) return;
    uint16_t bx = rw(d, (uint16_t)(di + 0xC));
    if (M[di + 0x10] != 2 && M[0xB6B]) return;
    if (--M[di + 1] == 0) {
        ad_read_event(d, di, bx);
        return;
    }
    if (M[di + 0x13]) {                             /* apply_slide (0339h) */
        M[di] = (uint8_t)(M[di] + M[di + 0x13]);
        ad_set_freq(d, di);
    }
    if (M[bx] != 0x82) {                            /* gate_check (03CAh) */
        uint16_t si = rw(d, (uint16_t)(di + 2));
        if (M[(uint16_t)(si + 0xE)] == M[di + 1]) {
            ad_wr(d, rw(d, (uint16_t)(di + 8)));
            M[di + 0x13] = 0;
        }
    }
}

/* start_tune (0457h) */
static void ad_start_tune(SndDriver *d)
{
    uint8_t al = 0;
    if (!M[0xEE]) {
        al = M[0xED];
        M[0xEF] = al;
    }
    if (!M[0xEF]) return;
    M[0xED] = 0;
    M[0xEF] = 0;
    if (al >= 0x16) {
        ad_stop_tune(d);
        return;
    }
    M[0xEE] = al;
    uint16_t si = rw(d, (uint16_t)(0xB6C + (uint8_t)(al * 2)));
    for (int v = 0; v < 9; v++) M[0x5BC + 0x14 * v] = 0;
    ww(d, 0x5A8, rw(d, si));
    ww(d, 0xB68, (uint16_t)(rw(d, (uint16_t)(si + 2)) + 0xB6E));
    M[0xB6A] = M[(uint16_t)(si + 4)];
    uint32_t cx = M[(uint16_t)(si + 5)];
    ww(d, 0xB6C, (uint16_t)cx);
    si = (uint16_t)(si + 6);
    if (!cx) cx = 0x10000;
    uint16_t di = 0x5AC;
    for (; cx; cx--) {
        uint16_t bx = (uint16_t)(rw(d, si) + 0xB6E);
        si = (uint16_t)(si + 2);
        uint16_t ax = (uint16_t)(rw(d, bx) + 0xB6E);
        bx = (uint16_t)(bx + 2);
        ww(d, (uint16_t)(di + 0xA), bx);
        ww(d, (uint16_t)(di + 0xC), ax);
        M[(uint16_t)(di + 1)] = 1;
        M[(uint16_t)(di + 0x10)] = 1;
        di = (uint16_t)(di + 0x14);
    }
    for (int v = 0; v < 9; v++) ad_wr(d, rw(d, (uint16_t)(0x5AC + 0x14 * v + 8)));
    ad_wr(d, 0x2001);
    ad_wr(d, 0xC0BD);
    ad_wr(d, 0x0008);
    ad_wr(d, 0x2104);
    M[0xB6B] = 1;
}

/* start_effect (051Ch): on the first free voice of 8, 7, 6, 5 */
static void ad_start_effect(SndDriver *d)
{
    uint8_t bl = M[0xF0];
    if (!bl || bl >= 0x13) return;
    uint16_t di = 0x64C;
    int n = 4;
    while (M[di + 0x10]) {
        if (!--n) return;
        di -= 0x14;
    }
    M[0xF0] = 0;
    M[di + 0x10] = 2;
    uint16_t bx = rw(d, (uint16_t)(0x55E3 + (uint8_t)(bl * 2)));
    M[di + 0x13] = 0;
    ad_read_event(d, di, bx);
}

static void ad_call(SndDriver *d, int ah, int al)
{
    switch (ah) {
    case 0:                                         /* fn0_tick (0115h) */
        d->dx = 0;                  /* (the caller's DX, kept by the tick: the game's is
                                       whatever it was doing; 0 as the checks run it) */
        ad_start_tune(d);
        ad_start_effect(d);
        M[0xB6B]--;
        for (int v = 0; v < 9; v++) ad_voice(d, (uint16_t)(0x5AC + 0x14 * v));
        if (!M[0xB6B]) M[0xB6B] = M[0xB6A];
        break;
    case 2:                                         /* fn2_stop (003Ah) */
        ad_stop_tune(d);
        for (int i = 0; i < 27; i++) ad_wr(d, rw(d, (uint16_t)(0x6D + 2 * i)));
        for (int v = 0; v < 9; v++) M[0x5BC + 0x14 * v] = 0;
        break;
    case 3: M[0xED] = (uint8_t)al; break;
    case 4: M[0xF0] = (uint8_t)al; break;
    case 5: M[0xEE] = (uint8_t)al; break;
    }
}

/* ================================================================ Tandy (tandysnd.dat) */

static void tn_out(SndDriver *d, uint8_t v) { d->out(d->ud, -1, v); }

/* stop_all (0641h), also command 90h */
static void tn_stop_all(SndDriver *d)
{
    ww(d, 0x4A, 0);
    static const uint16_t z[] = { 0x7A1, 0x76A, 0x8C6, 0x8F6, 0x8C7, 0x8F7, 0x927, 0x8A2, 0x8D2,
                                  0x902, 0x8C8, 0x8F8, 0x928, 0x769 };
    for (size_t i = 0; i < sizeof z / sizeof *z; i++) M[z[i]] = 0;
    tn_out(d, 0x9F);
    tn_out(d, 0xBF);
    tn_out(d, 0xDF);
    tn_out(d, 0xFF);
    M[0x764] = 0x10;
}

/* 03F5h: the period for note AL (the note + its offset + the global transpose) */
static void tn_period(SndDriver *d, uint16_t di, uint8_t al)
{
    al = (uint8_t)(al + M[di + 0x2C] + M[0x5958] + 7);
    al = (uint8_t)(al * 2);
    ww(d, (uint16_t)(di + 6), rw(d, (uint16_t)(0x809 + al)));
    if (M[di + 4] & 4) {
        ww(d, (uint16_t)(di + 6), (uint16_t)(rw(d, (uint16_t)(di + 6)) + rw(d, (uint16_t)(di + 0x22))));
        M[di + 0x1F] = M[di + 0x24];
    }
}

static uint8_t tn_byte(SndDriver *d, uint16_t *bx)
{
    uint8_t v = M[*bx];
    (*bx)++;
    return v;
}

/* read_event (023Dh) */
static void tn_read_event(SndDriver *d, uint16_t di, uint16_t bx)
{
    uint8_t al;
    for (;;) {
        al = tn_byte(d, &bx);
        if (al < 0x80) goto note;
        if (al >= 0xE0) { M[di + 0xA] = (uint8_t)(al - 0xDF); continue; }
        if (al >= 0xC0) {                           /* instrument (02CDh) */
            M[di + 4] = 0x40;
            al = (uint8_t)((al - 0xC0) & 0x1F);
            al--;
            uint16_t si = rw(d, 0x95A);
            if (di == 0x92A) si = 0x52DA;
            si = (uint16_t)(si + (uint8_t)(al << 3) * 2);
            uint8_t first = tn_byte(d, &si);
            M[di + 0x2E] = first == 0x2F ? M[di + 0x2F] : 0;
            M[di + 0x2C] = tn_byte(d, &si);
            M[di + 0x11] = tn_byte(d, &si);
            M[di + 0xB] = tn_byte(d, &si);
            M[di + 0xE] = tn_byte(d, &si);
            M[di + 0x16] = M[di + 0x17] = M[si] >> 4;
            M[di + 0x18] = M[di + 0x19] = tn_byte(d, &si) & 0xF;
            M[di + 0x13] = tn_byte(d, &si);
            M[di + 0x1A] = M[di + 0x1B] = M[si] >> 4;
            M[di + 0x14] = tn_byte(d, &si) & 0xF;
            M[di + 0x25] = tn_byte(d, &si);
            M[di + 0x26] = M[di + 0x27] = tn_byte(d, &si);
            al = tn_byte(d, &si);
            M[di + 0x28] = al;
            M[di + 0x29] = (uint8_t)(al * 2);
            M[di + 0x2A] = M[di + 0x2B] = tn_byte(d, &si);
            if (first == 0x2F) {
                M[0x768] = tn_byte(d, &si);
                M[0x767] = tn_byte(d, &si);
                M[0x765] = tn_byte(d, &si);
                M[0x766] = tn_byte(d, &si);
            }
            continue;
        }
        if (al >= 0xB0) { M[di + 0x11] = (uint8_t)(al - 0xB0); continue; }
        if (al >= 0xA0) {                           /* arpeggio */
            ww(d, (uint16_t)(di + 0x1C), rw(d, (uint16_t)(0x7A2 + (uint8_t)((al - 0xA0) * 2))));
            M[di + 0x1E] = 0;
            M[di + 4] |= 1;
            continue;
        }
        switch (rw(d, (uint16_t)(0x76B + (uint8_t)(al * 2)))) {
        case 0x0439: {                              /* end of pattern */
            uint16_t b = rw(d, di);
            uint16_t cx = rw(d, b);
            b = (uint16_t)(b + 2);
            if (!cx) {
                bx = b;
                goto order_loop;
            }
            cx = (uint16_t)(cx + 0x95C);
            ww(d, di, b);
            ww(d, (uint16_t)(di + 2), cx);
            bx = cx;
            continue;
        }
        case 0x0420:                                /* jump in the order list */
order_loop: {
            uint16_t b = (uint16_t)(rw(d, bx) + 0x95C);
            uint16_t cx = (uint16_t)(rw(d, b) + 0x95C);
            b = (uint16_t)(b + 2);
            ww(d, di, b);
            ww(d, (uint16_t)(di + 2), cx);
            bx = cx;
            continue;
        }
        case 0x04C8: M[di + 0x12] = 1; continue;
        case 0x04CF: M[di + 0x12] = 0xFF; continue;
        case 0x04D6:                                /* release */
            M[di + 0x13] = tn_byte(d, &bx);
            M[di + 0x1A] = M[di + 0x1B] = M[bx] >> 4;
            M[di + 0x14] = tn_byte(d, &bx) & 0xF;
            continue;
        case 0x04F7:                                /* noise off, arpeggio off */
            M[di + 0x2E] &= (uint8_t)~M[di + 0x2F];
            /* fall through */
        case 0x04FF:
            M[di + 4] &= 0xFE;
            continue;
        case 0x0506:                                /* pitch sweep */
            ww(d, (uint16_t)(di + 0x20), rw(d, bx));
            bx = (uint16_t)(bx + 2);
            M[di + 0x1F] = tn_byte(d, &bx);
            M[di + 4] |= 2;
            continue;
        case 0x051A:
            ww(d, (uint16_t)(di + 0x22), rw(d, bx));
            bx = (uint16_t)(bx + 2);
            ww(d, (uint16_t)(di + 0x20), rw(d, bx));
            bx = (uint16_t)(bx + 2);
            M[di + 0x24] = tn_byte(d, &bx);
            M[di + 4] |= 4;
            continue;
        case 0x0535: M[di + 4] &= 0xFB; continue;
        case 0x053C:                                /* vibrato */
            M[di + 0x25] = tn_byte(d, &bx);
            M[di + 0x26] = M[di + 0x27] = tn_byte(d, &bx);
            al = tn_byte(d, &bx);
            M[di + 0x28] = al;
            M[di + 0x29] = (uint8_t)(al * 2);
            M[di + 4] |= 0x48;
            continue;
        case 0x055D: M[di + 4] &= 0xF7; continue;
        case 0x0564:                                /* noise on */
        case 0x0565:
            M[0x768] = tn_byte(d, &bx);
            M[0x767] = tn_byte(d, &bx);
            M[0x765] = tn_byte(d, &bx);
            M[0x766] = tn_byte(d, &bx);
            M[di + 0x2E] |= M[di + 0x2F];
            continue;
        case 0x028E: goto keep;                     /* tie */
        case 0x0298:                                /* rest */
            M[di + 8] = 0;
            goto keep;
        case 0x05D1: M[di + 0x2C] = tn_byte(d, &bx); continue;
        case 0x0641: tn_stop_all(d); return;
        case 0x062F: M[0x4D] = 0; return;           /* the effect's end */
        case 0x05DA:                                /* drum A */
            M[di + 0x2E] |= M[di + 0x2F];
            ww(d, 0x765, 0x800);
            ww(d, 0x767, 0xE1);
            ww(d, (uint16_t)(di + 0x1C), 0x7BA);
            M[di + 0x1E] = 0;
            M[di + 4] = (uint8_t)((M[di + 4] | 1) & 0xFD);
            al = (uint8_t)(0xC - M[di + 0x2C]);
            goto note;
        case 0x0605:                                /* drum B */
            M[di + 0x2E] &= (uint8_t)~M[di + 0x2F];
            ww(d, (uint16_t)(di + 0x20), 6);
            M[di + 0x1F] = 0xC;
            M[di + 4] = (uint8_t)((M[di + 4] | 2) & 0xFE);
            al = (uint8_t)(0 - M[di + 0x2C]);
            goto note;
        case 0x0626: M[0x5958] = tn_byte(d, &bx); continue;
        case 0x0635: M[0x79F] = tn_byte(d, &bx); continue;
        case 0x063E: continue;
        default: return;                            /* (no command) */
        }
    }
note:                                               /* 0244h */
    M[di + 9] = al;
    tn_period(d, di, al);
    M[di + 8] = M[di + 0x11];
    M[di + 0x15] = 0;
    M[di + 0x28] = M[di + 0x29] >> 1;
    M[di + 0x26] = M[di + 0x27];
    M[di + 0xC] = M[di + 0xB] & 0xF;
    M[di + 0xD] = M[di + 0xB] >> 4;
    M[di + 0xF] = M[di + 0xE] & 0xF;
    M[di + 0x10] = M[di + 0xE] >> 4;
keep:                                               /* 028Eh */
    ww(d, (uint16_t)(di + 2), bx);
    M[di + 5] = M[di + 0xA];
}

/* envelope (044Fh) */
static void tn_envelope(SndDriver *d, uint16_t di)
{
    if (M[di + 0xC]) {
        if (--M[di + 0x16]) return;
        M[di + 0x16] = M[di + 0x17];
        M[di + 0xC]--;
        M[di + 8] = (uint8_t)(M[di + 8] + M[di + 0xD]);
        return;
    }
    uint8_t cnt, rel, sub;
    if (M[di + 0xF]) {
        cnt = 0x18, rel = 0x19, sub = 0x10;
        if (--M[di + cnt]) return;
        M[di + cnt] = M[di + rel];
        M[di + 0xF]--;
    } else if (M[di + 0x15]) {
        cnt = 0x1A, rel = 0x1B, sub = 0x14;
        if (--M[di + cnt]) return;
        M[di + cnt] = M[di + rel];
    } else
        return;
    M[di + 8] = M[di + 8] < M[di + sub] ? 0 : (uint8_t)(M[di + 8] - M[di + sub]);
}

/* the sweeps (068Fh flag 4, 0696h flag 2) */
static void tn_sweep(SndDriver *d, uint16_t di, uint8_t flag)
{
    if (!(M[di + 4] & flag)) return;
    if ((int8_t)--M[di + 0x1F] < 0) {
        M[di + 0x1F]++;
        return;
    }
    uint16_t ax = rw(d, (uint16_t)(di + 0x20));
    uint16_t p = rw(d, (uint16_t)(di + 6));
    if (ax & 0x8000)
        p = (uint16_t)(p - (ax & 0x7FFF));
    else
        p = (uint16_t)(p + ax);
    ww(d, (uint16_t)(di + 6), p);
}

/* vibrato (06B7h) */
static void tn_vibrato(SndDriver *d, uint16_t di, uint16_t bx)
{
    if (M[(uint16_t)(bx - 1)] != 0x8D) {
        uint8_t al = (uint8_t)(M[di + 0xA] - M[di + 0x25]);
        if (al < M[di + 5]) return;
    }
    if (!M[di + 0x26]) return;
    uint8_t al = M[di + 0x2B];
    if (al && !--M[di + 0x2A]) {
        M[di + 0x2A] = al;
        M[di + 0x26]++;
    }
    uint16_t p = rw(d, (uint16_t)(di + 6));
    if (M[di + 4] & 0x40) {
        if (--M[di + 0x28]) {
            ww(d, (uint16_t)(di + 6), (uint16_t)(p + M[di + 0x26]));
            return;
        }
        M[di + 0x28] = M[di + 0x29];
        M[di + 4] &= 0xBF;
    } else {
        if (--M[di + 0x28]) {
            ww(d, (uint16_t)(di + 6), (uint16_t)(p - M[di + 0x26]));
            return;
        }
        M[di + 0x28] = M[di + 0x29];
        M[di + 4] |= 0x40;
    }
}

/* voice_update (020Ch) */
static void tn_voice(SndDriver *d, uint16_t di)
{
    if (!M[di + 0x2D]) return;
    uint16_t bx = rw(d, (uint16_t)(di + 2));
    if (M[di + 0x2D] == 2 || !M[0x7A0]) {
        if (--M[di + 5] == 0) {
            tn_read_event(d, di, bx);
            return;
        }
        if (M[di + 0x12]) {                         /* apply_slide (03C0h) */
            M[di + 9] = (uint8_t)(M[di + 9] + M[di + 0x12]);
            tn_period(d, di, M[di + 9]);
        }
        if (M[di + 0x13] == M[di + 5] && M[bx] != 0x8D) {     /* gate_check (04ACh) */
            M[di + 0x15] = 1;
            M[di + 0x12] = 0;
            M[di + 4] &= 0xFD;
        }
    }
    tn_envelope(d, di);
    tn_sweep(d, di, 2);
    tn_sweep(d, di, 4);
    tn_vibrato(d, di, bx);
    if (M[di + 4] & 1) {                            /* apply_arpeggio (03D0h) */
        uint16_t si = rw(d, (uint16_t)(di + 0x1C));
        uint8_t i = M[di + 0x1E]++;
        uint8_t al = M[(uint16_t)(si + i)];
        if (al & 0x80) {
            M[di + 0x1E] = 0;
            al &= 0x7F;
        }
        tn_period(d, di, (uint8_t)(al + M[di + 9]));
    }
}

/* noise_owner (058Ah): the noise's volume from the voice that has it */
static void tn_noise_owner(SndDriver *d)
{
    uint8_t al = M[0x76A];
    uint16_t bx;
    if (M[0x4D]) {
        if (!(al & 1)) goto none;
        bx = 0x932;
    } else if (al & 1)
        bx = 0x902;
    else if (al & 2)
        bx = 0x8D2;
    else if (al & 4)
        bx = 0x8A2;
    else {
none:
        M[0x769] = 0;
        return;
    }
    M[0x769] = M[bx];
    if ((int8_t)--M[0x765] >= 0) return;
    M[0x765] = 0;
    if (!M[0x766]) return;
    M[0x766]--;
    M[0x767] = (uint8_t)(M[0x767] + M[0x768]);
}

static void tn_tone(SndDriver *d, uint16_t per, uint16_t vol, uint8_t latch)
{
    tn_out(d, (uint8_t)((M[per] & 0xF) | latch));
    uint16_t ax = (uint16_t)((rw(d, per) & 0x3F0) >> 2);
    tn_out(d, (uint8_t)((uint8_t)ax >> 2));
    tn_out(d, (uint8_t)((M[vol] ^ 0xF) | (latch + 0x10)));
}

/* start_tune (0176h) */
static void tn_start_tune(SndDriver *d)
{
    if (!M[0x4B]) M[0x7A1] = M[0x4A];
    uint8_t al = M[0x7A1];
    if (!al) return;
    tn_stop_all(d);
    if (al >= 0x16) return;
    M[0x4B] = al;
    uint16_t si = rw(d, (uint16_t)(0x95C + (uint8_t)((al - 1) * 2)));
    ww(d, 0x5630, rw(d, si));
    ww(d, 0x95A, (uint16_t)(rw(d, (uint16_t)(si + 2)) + 0x95C));
    M[0x79F] = M[(uint16_t)(si + 4)];
    si = (uint16_t)(si + 6);
    for (int v = 0; v < 3; v++) {                   /* init_voice (01E3h) */
        uint16_t di = (uint16_t)(0x89A + 0x30 * v);
        M[di + 5] = 1;
        M[di + 4] = 0;
        M[di + 0x12] = 0;
        uint16_t bx = rw(d, si);
        if (!bx) continue;
        bx = (uint16_t)(bx + 0x95C);
        si = (uint16_t)(si + 2);
        ww(d, (uint16_t)(di + 2), (uint16_t)(rw(d, bx) + 0x95C));
        ww(d, di, (uint16_t)(bx + 2));
        M[di + 0x2D] = 1;
    }
    M[0x762] = 0;
    M[0x7A0] = 1;
    M[0x764] = 0x10;
    M[0x5958] = 0;
}

/* start_effect (071Bh): a lower number wins over a higher one playing */
static void tn_start_effect(SndDriver *d)
{
    uint8_t bl = M[0x4C];
    if (!bl || bl >= 0x13) return;
    if (M[0x4D] && bl >= M[0x4D]) return;
    M[0x4D] = bl;
    uint16_t di = 0x92A;
    M[di + 0x2D] = 2;
    M[0x4C] = 0;
    M[di + 4] = 0;
    M[di + 0x12] = 0;
    M[di + 0x26] = 0;
    M[di + 0x2C] = 0;
    M[di + 0x13] = 1;
    tn_read_event(d, di, rw(d, (uint16_t)(0x53EA + (uint8_t)(bl * 2))));
}

static void tn_call(SndDriver *d, int ah, int al)
{
    switch (ah) {
    case 0: {                                       /* fn0_tick (0074h) */
        tn_start_tune(d);
        M[0x7A0]--;
        for (int v = 0; v < 4; v++) tn_voice(d, (uint16_t)(0x89A + 0x30 * v));
        uint8_t n = M[0x8C8] | M[0x8F8] | M[0x928];
        if (M[0x4D]) n = (uint8_t)((n & 0xFB) | M[0x958]);
        M[0x76A] = n;
        tn_noise_owner(d);
        if (!M[0x7A0]) {
            M[0x7A0] = M[0x79F];
            tn_start_effect(d);
        }
        tn_tone(d, 0x8A0, 0x8A2, 0x80);             /* write_chip (00D8h) */
        tn_tone(d, 0x8D0, 0x8D2, 0xA0);
        tn_out(d, 0xE5);
        tn_out(d, (uint8_t)((M[0x769] ^ 0xF) | 0xF0));
        if (!M[0x4D])
            tn_tone(d, 0x900, 0x902, 0xC0);
        else
            tn_tone(d, 0x930, 0x932, 0xC0);
        break;
    }
    case 2: tn_stop_all(d); break;
    case 3: M[0x4A] = (uint8_t)al; break;
    case 4: M[0x4C] = (uint8_t)al; break;
    case 5: M[0x4B] = (uint8_t)al; break;
    }
}

/* ================================================================ */

int snd_driver_init(SndDriver *d, int kind, const Blob *dat, SndOut out, void *ud)
{
    Blob s[4];
    memset(d, 0, sizeof *d);
    int ns = dat_sections(dat, s, 4);
    if (ns < 1) return -1;
    size_t n = s[0].size < sizeof d->m ? s[0].size : sizeof d->m;
    memcpy(d->m, s[0].data, n);
    for (int i = 0; i < ns; i++) blob_free(&s[i]);
    /* (the tables the ports read must be where they are in the versions known) */
    if (kind == SND_ADLIB ? (n < 0x5600 || rw(d, 0x8A3) != 0x388 || rw(d, 0x3EA) != 0x415)
                          : (n < 0x5410 || rw(d, 0x76B) != 0x439 || memcmp(d->m + 0x4E, "Tand", 4)))
        return -1;
    d->kind = kind;
    d->out = out;
    d->ud = ud;
    return 0;
}

void snd_call(SndDriver *d, int ah, int al)
{
    if (d->kind == SND_ADLIB)
        ad_call(d, ah, al);
    else
        tn_call(d, ah, al);
}
