#ifndef LINGOLEX_BRIDGE_H
#define LINGOLEX_BRIDGE_H

#include <stddef.h>
#include <stdint.h>
#include "tinyasr.h"
#include "tinylid.h"

/* Small C helpers that Swift can call directly (zlib + sysctl live here so Swift needs no boilerplate). */

/* Reads a file (plain or gzip-compressed — tinyasr model files ship as .gz) into a newly allocated buffer. */
uint8_t *lingolex_read_gz(const char *path, size_t *out_len);
void lingolex_free(void *p);

/* Number of performance cores on this Mac (hw.perflevel0.physicalcpu), or the total core count, or 1. */
int32_t lingolex_perf_cores(void);

#endif
