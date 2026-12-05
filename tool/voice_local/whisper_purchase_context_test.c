#include <assert.h>
#include "../../android/app/src/main/cpp/whisper_purchase_context.h"

int main(void) {
#ifdef AGRO_EVAL_SHORT_CONTEXT
    const int brief_frames = 384;
    const int short_frames = 512;
    const int middle_frames = 768;
    const int long_frames = 1024;
#else
    const int brief_frames = 0;
    const int short_frames = 0;
    const int middle_frames = 0;
    const int long_frames = 0;
#endif
    const int rate = 16000;
    assert(agro_purchase_context(0, rate, true, true) == 0);
    assert(agro_purchase_context(65440, rate, true, true) == brief_frames);
    assert(agro_purchase_context(65440, rate, true, false) == short_frames);
    assert(agro_purchase_context(80000, rate, true, true) == brief_frames);
    assert(agro_purchase_context(80000, rate, true, false) == short_frames);
    assert(agro_purchase_context(80001, rate, true, true) == short_frames);
    assert(agro_purchase_context(127999, rate, true, true) == short_frames);
    assert(agro_purchase_context(128000, rate, true, true) == short_frames);
    assert(agro_purchase_context(128001, rate, true, true) == middle_frames);
    assert(agro_purchase_context(176000, rate, true, true) == middle_frames);
    assert(agro_purchase_context(176001, rate, true, true) == long_frames);
    assert(agro_purchase_context(224000, rate, true, true) == long_frames);
    assert(agro_purchase_context(240000, rate, true, true) == long_frames);
    assert(agro_purchase_context(240001, rate, true, true) == 0);
    assert(agro_purchase_context(124800, rate, false, true) == 0);
    assert(agro_purchase_context(68640, rate, false, true) == 0);
    assert(agro_purchase_context(68640, rate, true, true) == brief_frames);
    assert(agro_purchase_context(128000, rate, true, true) == short_frames);
    return 0;
}
