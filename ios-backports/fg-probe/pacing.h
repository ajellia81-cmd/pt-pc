#pragma once
#include <stdbool.h>
#include <stdint.h>

// Display tick 0 shows real frame 1; odd ticks are optional midpoints.
// A completed midpoint is only useful before its corresponding real frame.
typedef struct { uint64_t tick, real, pending; } PTPacer;
typedef enum { PTSkip, PTReal, PTGenerated } PTFrameKind;
static inline PTFrameKind PTNext(PTPacer *p, uint64_t nextRealReady, uint64_t midpointReady, bool hasTime) {
    if (!p->real || (p->tick & 1) == 0) {
        p->tick = (p->tick | 1);
        p->pending = 0;
        if (nextRealReady != p->real + 1) return PTSkip;
        p->real = nextRealReady;
        p->pending = p->real + 1;
        return PTReal;
    }
    ++p->tick;
    return hasTime && p->pending && midpointReady == p->pending ? PTGenerated : PTSkip;
}
