/* Lemmings (1991) - SDL3 desktop remake
 * files.h: the game's folder, its file names in any case. */
#ifndef LEM_FILES_H
#define LEM_FILES_H
#include "core.h"

#define GAMEDIR_MAX 256
typedef struct {
    char path[1024];
    int n;
    char real[GAMEDIR_MAX][64], low[GAMEDIR_MAX][64];
} GameDir;

int gamedir_open(GameDir *d, const char *path);
int gamedir_has(const GameDir *d, const char *name);
int gamedir_read(void *ctx, const char *name, Blob *out);   /* a GameReader */

#endif
