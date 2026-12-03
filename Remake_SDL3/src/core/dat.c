/* Lemmings (1991) - SDL3 desktop remake
 * dat.c: PC Lemmings' compressed .DAT container (Original_IBM/tools/lemdat.py
 * has the format in full). Each section: a 10-byte header, then an LZ77 stream
 * read backwards, filling its output from the end. */
#include "core.h"
#include <stdlib.h>
#include <string.h>

typedef struct {
    const uint8_t *data;
    long pos;
    unsigned cur, left;
    int bad;
} BitIn;

static unsigned bit(BitIn *b)
{
    if (b->left == 0) {
        if (--b->pos < 0) { b->bad = 1; return 0; }
        b->cur = b->data[b->pos];
        b->left = 8;
    }
    unsigned v = b->cur & 1;
    b->cur >>= 1;
    b->left--;
    return v;
}

static unsigned bits(BitIn *b, int n)
{
    unsigned v = 0;
    while (n--)
        v = (v << 1) | bit(b);
    return v;
}

static int section(const uint8_t *comp, long clen, unsigned nbits, uint8_t *out, long osize)
{
    BitIn b = { comp, clen - 1, comp[clen - 1], nbits, 0 };
    long o = osize;
    while (o > 0 && !b.bad) {
        long n, off = 0;
        int raw = 0;
        if (!bit(&b)) {
            if (!bit(&b)) { n = bits(&b, 3) + 1; raw = 1; }
            else { n = 2; off = bits(&b, 8) + 1; }
        } else {
            switch (bits(&b, 2)) {
            case 0: n = 3; off = bits(&b, 9) + 1; break;
            case 1: n = 4; off = bits(&b, 10) + 1; break;
            case 2: n = bits(&b, 8) + 1; off = bits(&b, 12) + 1; break;
            default: n = bits(&b, 8) + 9; raw = 1; break;
            }
        }
        if (n > o) return -1;
        while (n--) {
            o--;
            if (raw) out[o] = (uint8_t)bits(&b, 8);
            else {
                if (o + off >= osize) return -1;
                out[o] = out[o + off];
            }
        }
    }
    return b.bad ? -1 : 0;
}

int dat_sections(const Blob *file, Blob *secs, int max)
{
    long p = 0, size = (long)file->size;
    int n = 0;
    const uint8_t *d = file->data;
    while (p + 10 <= size) {
        unsigned nbits = d[p], chk = d[p + 1];
        long usize = (long)((uint32_t)d[p + 2] << 24 | d[p + 3] << 16 | d[p + 4] << 8 | d[p + 5]);
        long csize = (long)((uint32_t)d[p + 6] << 24 | d[p + 7] << 16 | d[p + 8] << 8 | d[p + 9]);
        if (csize <= 10 || p + csize > size || n >= max || usize <= 0 || usize > (1 << 24))
            goto fail;
        unsigned x = 0;
        for (long i = p + 10; i < p + csize; i++)
            x ^= d[i];
        if (x != chk)
            goto fail;
        secs[n].data = malloc((size_t)usize);
        secs[n].size = (size_t)usize;
        if (!secs[n].data || section(d + p + 10, csize - 10, nbits, secs[n].data, usize) < 0) {
            n++;
            goto fail;
        }
        n++;
        p += csize;
    }
    if (p != size)
        goto fail;
    return n;
fail:
    while (n--)
        blob_free(&secs[n]);
    return -1;
}

void blob_free(Blob *b)
{
    free(b->data);
    b->data = NULL;
    b->size = 0;
}
