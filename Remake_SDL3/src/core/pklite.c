/* Lemmings (1991) - SDL3 desktop remake
 * pklite.c: unpacking VGALEMMI.EXE (PKLITE 1.x, "extra" compression) to its
 * load image, for its tables (Original_IBM/tools/pklite.py). */
#include "core.h"
#include <stdlib.h>
#include <string.h>

typedef struct { short l, r, v; } Node;
#define ST(l, r) { l, r, -1 }
#define LF(v) { 0, 0, v }
static const Node T1[] = { ST(4,1),ST(1,2),LF(2),LF(3),ST(1,6),ST(1,2),LF(4),ST(1,2),LF(5),LF(6),ST(1,6),ST(1,2),LF(7),ST(1,2),LF(8),LF(9),ST(1,6),ST(1,2),LF(10),ST(1,2),LF(11),LF(12),ST(1,6),ST(1,2),LF(25),ST(1,2),LF(13),LF(14),ST(1,6),ST(1,2),LF(15),ST(1,2),LF(16),LF(17),ST(1,6),ST(1,2),LF(18),ST(1,2),LF(19),LF(20),ST(1,4),ST(1,2),LF(21),LF(22),ST(1,2),LF(23),LF(24) };
static const Node T2[] = { ST(2,1),LF(0),ST(1,12),ST(1,4),ST(1,2),LF(1),LF(2),ST(1,4),ST(1,2),LF(3),LF(4),ST(1,2),LF(5),LF(6),ST(1,18),ST(1,8),ST(1,4),ST(1,2),LF(7),LF(8),ST(1,2),LF(9),LF(10),ST(1,4),ST(1,2),LF(11),LF(12),ST(1,2),LF(13),ST(1,2),LF(14),LF(15),ST(1,16),ST(1,8),ST(1,4),ST(1,2),LF(16),LF(17),ST(1,2),LF(18),LF(19),ST(1,4),ST(1,2),LF(20),LF(21),ST(1,2),LF(22),LF(23),ST(1,8),ST(1,4),ST(1,2),LF(24),LF(25),ST(1,2),LF(26),LF(27),ST(1,4),ST(1,2),LF(28),LF(29),ST(1,2),LF(30),LF(31) };

typedef struct {
    const uint8_t *d;
    size_t n, p;
    unsigned word, used;
    int bad;
} In;

static unsigned rbyte(In *s)
{
    if (s->p >= s->n) { s->bad = 1; return 0; }
    return s->d[s->p++];
}

static unsigned rbit(In *s)
{
    unsigned b = (s->word >> s->used) & 1;
    if (++s->used == 16) {
        s->used = 0;
        s->word = rbyte(s);
        s->word |= rbyte(s) << 8;
    }
    return b;
}

static int tree(In *s, const Node *t)
{
    int i = 0;
    for (int guard = 0; guard < 64; guard++) {
        i += rbit(s) ? t[i].r : t[i].l;
        if (t[i].l == 0 && t[i].r == 0)
            return t[i].v;
    }
    s->bad = 1;
    return 0;
}

static int unpack(const Blob *exe, size_t start, int extra, Blob *out)
{
    size_t cap = 1 << 17, n = 0;
    uint8_t *o = malloc(cap);
    In s = { exe->data, exe->size, start, 0, 0, 0 };
    if (!o) return -1;
    s.word = rbyte(&s);
    s.word |= rbyte(&s) << 8;
    for (;;) {
        if (s.bad) goto fail;
        if (n + 300 > cap) {
            if (cap >= (1 << 20)) goto fail;
            cap *= 2;
            uint8_t *t = realloc(o, cap);
            if (!t) goto fail;
            o = t;
        }
        if (rbit(&s)) {
            unsigned len = (unsigned)tree(&s, T1);
            if (len == 25) {
                unsigned e = rbyte(&s);
                if (e == 0xFE) continue;
                if (e == 0xFF) break;
                len = e + 25;
            }
            unsigned hi = len != 2 ? (unsigned)tree(&s, T2) : 0;
            size_t off = rbyte(&s) | hi << 8;
            if (off == 0 || off > n) goto fail;
            while (len--) {
                o[n] = o[n - off];
                n++;
            }
        } else {
            unsigned b = rbyte(&s);
            if (extra) b ^= (16 - s.used) & 0xFF;
            o[n++] = (uint8_t)b;
        }
    }
    out->data = o;
    out->size = n;
    return 0;
fail:
    free(o);
    return -1;
}

int exe_load_image(const Blob *exe, Blob *img)
{
    if (exe->size < 0x40 || !((exe->data[0] == 'M' && exe->data[1] == 'Z') ||
                              (exe->data[0] == 'Z' && exe->data[1] == 'M')))
        return -1;
    int packed = 0;
    for (size_t i = 0; i + 6 <= 0x200 && i + 6 <= exe->size; i++)
        if (!memcmp(exe->data + i, "PKLITE", 6) || !memcmp(exe->data + i, "PKlite", 6))
            packed = 1;
    if (!packed) {
        size_t hdr = (size_t)(exe->data[8] | exe->data[9] << 8) * 16;
        if (hdr >= exe->size) return -1;
        img->size = exe->size - hdr;
        img->data = malloc(img->size);
        if (!img->data) return -1;
        memcpy(img->data, exe->data + hdr, img->size);
        return 0;
    }
    for (size_t start = 752;; start = start == 752 ? 80 : start + 1) {
        if (start >= 2048 || start + 2 > exe->size) break;
        for (int extra = 1; extra >= 0; extra--) {
            if (unpack(exe, start, extra, img) == 0) {
                if (img->size > 16384) return 0;
                blob_free(img);
            }
        }
        if (start == 752) continue;
    }
    return -1;
}
