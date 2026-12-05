#ifndef AGRO_WHISPER_PURCHASE_CONTEXT_H
#define AGRO_WHISPER_PURCHASE_CONTEXT_H

#include <stdbool.h>

// Cada cuadro representa 20 ms. Los tramos dejan margen para el audio
// completo ya procesado. Cero conserva el contexto del modelo.
static inline int agro_purchase_context(
        int samples, int sample_rate, bool final_purchase, bool brief_context) {
#ifdef AGRO_EVAL_SHORT_CONTEXT
    if (final_purchase && samples > 0) {
        if (brief_context && samples <= 5 * sample_rate) return 384;
        if (samples <= 8 * sample_rate) return 512;
        if (samples <= 11 * sample_rate) return 768;
        if (samples <= 15 * sample_rate) return 1024;
    }
#else
    (void) samples;
    (void) sample_rate;
    (void) final_purchase;
    (void) brief_context;
#endif
    return 0;
}

#endif
