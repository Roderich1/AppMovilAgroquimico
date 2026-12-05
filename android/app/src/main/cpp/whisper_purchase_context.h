#ifndef AGRO_WHISPER_PURCHASE_CONTEXT_H
#define AGRO_WHISPER_PURCHASE_CONTEXT_H

#include <stdbool.h>

// 512 cuadros abarcan 10,24 s. Limitar la entrada a 8 s deja margen
// sin retirar muestras del audio. Cero conserva el contexto del modelo.
static inline int agro_purchase_context(int samples, int sample_rate, bool final_purchase) {
#ifdef AGRO_EVAL_SHORT_CONTEXT
    if (final_purchase && samples > 0 && samples <= 8 * sample_rate) return 512;
#else
    (void) samples;
    (void) sample_rate;
    (void) final_purchase;
#endif
    return 0;
}

#endif
