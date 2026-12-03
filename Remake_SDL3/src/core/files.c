/* Lemmings (1991) - SDL3 desktop remake
 * files.c: finding the game's files in a folder with plain C (POSIX or
 * Windows), whatever the case of their names. */
#include "files.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef _WIN32
#include <windows.h>
#else
#include <dirent.h>
#endif

static void lower(char *s)
{
    for (; *s; s++)
        if (*s >= 'A' && *s <= 'Z') *s = (char)(*s + 32);
}

int gamedir_open(GameDir *d, const char *path)
{
    memset(d, 0, sizeof *d);
    snprintf(d->path, sizeof d->path, "%s", path);
#ifdef _WIN32
    char pat[1100];
    WIN32_FIND_DATAA fd;
    snprintf(pat, sizeof pat, "%s\\*", path);
    HANDLE h = FindFirstFileA(pat, &fd);
    if (h == INVALID_HANDLE_VALUE) return -1;
    do {
        if (d->n >= GAMEDIR_MAX) break;
        snprintf(d->real[d->n], sizeof d->real[0], "%s", fd.cFileName);
        snprintf(d->low[d->n], sizeof d->low[0], "%s", fd.cFileName);
        lower(d->low[d->n]);
        d->n++;
    } while (FindNextFileA(h, &fd));
    FindClose(h);
#else
    DIR *dir = opendir(path);
    struct dirent *e;
    if (!dir) return -1;
    while ((e = readdir(dir)) && d->n < GAMEDIR_MAX) {
        if (strlen(e->d_name) >= sizeof d->real[0]) continue;
        snprintf(d->real[d->n], sizeof d->real[0], "%s", e->d_name);
        snprintf(d->low[d->n], sizeof d->low[0], "%s", e->d_name);
        lower(d->low[d->n]);
        d->n++;
    }
    closedir(dir);
#endif
    return 0;
}

int gamedir_has(const GameDir *d, const char *name)
{
    for (int i = 0; i < d->n; i++)
        if (!strcmp(d->low[i], name)) return 1;
    return 0;
}

int gamedir_read(void *ctx, const char *name, Blob *out)
{
    const GameDir *d = ctx;
    for (int i = 0; i < d->n; i++) {
        if (strcmp(d->low[i], name)) continue;
        char full[1200];
        snprintf(full, sizeof full, "%s/%s", d->path, d->real[i]);
        FILE *f = fopen(full, "rb");
        if (!f) return -1;
        fseek(f, 0, SEEK_END);
        long n = ftell(f);
        fseek(f, 0, SEEK_SET);
        if (n < 0 || n > (1 << 24)) { fclose(f); return -1; }
        out->data = malloc((size_t)n + 1);
        out->size = (size_t)n;
        if (!out->data || fread(out->data, 1, (size_t)n, f) != (size_t)n) {
            fclose(f);
            blob_free(out);
            return -1;
        }
        fclose(f);
        return 0;
    }
    return -1;
}
