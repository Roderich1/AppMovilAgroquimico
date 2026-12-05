#include <assert.h>
#include "../../android/app/src/main/cpp/whisper_purchase_context.h"

int main(void) {
#ifdef AGRO_EVAL_SHORT_CONTEXT
    const int short_frames = 512;
#else
    const int short_frames = 0;
#endif
    const int rate = 16000;
    assert(agro_purchase_context(0, rate, true) == 0);
    assert(agro_purchase_context(127999, rate, true) == short_frames);
    assert(agro_purchase_context(128000, rate, true) == short_frames);
    assert(agro_purchase_context(128001, rate, true) == 0);
    assert(agro_purchase_context(224000, rate, true) == 0);
    assert(agro_purchase_context(124800, rate, false) == 0);
    assert(agro_purchase_context(128000, rate, true) == short_frames);
    return 0;
}
