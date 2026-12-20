#include "pacing.h"
#include <assert.h>
int main(void) {
    PTPacer p = {0};
    assert(PTNext(&p, 0, 0, true)==PTSkip);
    assert(PTNext(&p, 1, 0, false)==PTReal);
    assert(PTNext(&p, 2, 2, false)==PTSkip);
    assert(PTNext(&p, 2, 2, true)==PTReal);
    assert(PTNext(&p, 3, 2, true)==PTSkip);
    assert(PTNext(&p, 0, 0, true)==PTSkip);
    assert(PTNext(&p, 3, 3, true)==PTSkip);
    assert(PTNext(&p, 3, 3, true)==PTReal);
    assert(PTNext(&p, 4, 4, true)==PTGenerated);
    // A backlog of late interpolation cannot postpone real frames.
    for (uint64_t i=4; i<500; ++i) {
        assert(PTNext(&p, i, i-1, false)==PTReal);
        assert(PTNext(&p, i+1, i-1, true)==PTSkip);
    }
}
