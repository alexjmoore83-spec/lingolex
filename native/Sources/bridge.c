#include "Bridge.h"

#include <stdlib.h>
#include <string.h>
#include <sys/sysctl.h>
#include <zlib.h>

uint8_t *lingolex_read_gz(const char *path, size_t *out_len) {
    if (out_len) *out_len = 0;
    if (!path) return NULL;
    gzFile f = gzopen(path, "rb");
    if (!f) return NULL;
    size_t cap = 1 << 20, len = 0;
    uint8_t *buf = malloc(cap);
    if (!buf) { gzclose(f); return NULL; }
    for (;;) {
        if (len == cap) {
            size_t ncap = cap * 2;
            uint8_t *nb = realloc(buf, ncap);
            if (!nb) { free(buf); gzclose(f); return NULL; }
            buf = nb;
            cap = ncap;
        }
        unsigned chunk = (unsigned)((cap - len) > (1u << 30) ? (1u << 30) : (cap - len));
        int n = gzread(f, buf + len, chunk);
        if (n < 0) { free(buf); gzclose(f); return NULL; }
        if (n == 0) break;
        len += (size_t)n;
    }
    gzclose(f);
    if (out_len) *out_len = len;
    return buf;
}

void lingolex_free(void *p) { free(p); }

int32_t lingolex_perf_cores(void) {
    int n = 0;
    size_t sz = sizeof n;
    if (sysctlbyname("hw.perflevel0.physicalcpu", &n, &sz, NULL, 0) == 0 && n > 0) return (int32_t)n;
    n = 0;
    sz = sizeof n;
    if (sysctlbyname("hw.physicalcpu", &n, &sz, NULL, 0) == 0 && n > 0) return (int32_t)n;
    return 1;
}
