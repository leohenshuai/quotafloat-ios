#pragma once
#include <stdint.h>
// Return -1 for hard-expired or absent windows. Time is in epoch minutes.
static inline int QHValue(uint64_t w, uint64_t now, int slot, int *eta) {
    *eta = -1;
    if (!w || (slot != 0 && slot != 1)) return -1;
    uint64_t age = (now - (w >> 42)) & 0x3fffffULL;
    int pct = (int)((w >> (7*slot)) & 127);
    int span = (int)((w >> (14+14*slot)) & 16383);
    if (age >= 1440 || pct > 100 || (span && span <= (int)age)) return -1;
    if (span) *eta = span - (int)age;
    return pct;
}
