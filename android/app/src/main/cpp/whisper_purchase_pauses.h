#ifndef AGRO_WHISPER_PURCHASE_PAUSES_H
#define AGRO_WHISPER_PURCHASE_PAUSES_H

#include <stdbool.h>
#include <string.h>

// -66 dBFS de pico. Un tramo debe permanecer bajo este nivel muestra por
// muestra. Una voz débil con picos cortos interrumpe el tramo.
static inline bool agro_pause_quiet(float sample) {
    const float threshold = 16.0f / 32768.0f;
    return sample >= -threshold && sample <= threshold;
}

// out == NULL calcula el tamaño sin copiar. Entrada y salida no se solapan.
// Sólo se modifica el interior de un tramo de baja energía. La unión conserva
// 100 ms de cada lado y los últimos/primeros 5 ms llegan a cero.
static inline int agro_compact_purchase_pauses(
        const float *input, float *out, int count, int rate) {
    const int minimum = rate * 400 / 1000;
    const int half_kept = rate * 100 / 1000;
    const int fade = rate * 5 / 1000;
    int written = 0;
    int copied = 0;
    for (int end = 0; end < count;) {
        if (!agro_pause_quiet(input[end])) {
            ++end;
            continue;
        }
        const int begin = end;
        while (end < count && agro_pause_quiet(input[end])) ++end;
        if (begin == 0 || end == count || end - begin <= minimum) continue;
        const int left = begin + half_kept;
        const int right = end - half_kept;
        const int chunk = left - copied;
        if (out) {
            memcpy(out + written, input + copied, chunk * sizeof(*out));
            for (int i = 0; i < fade; ++i) {
                out[written + chunk - 1 - i] *= (float) i / fade;
                out[written + chunk + i] = input[right + i] * (float) i / fade;
            }
        }
        written += chunk + fade;
        copied = right + fade;
    }
    if (out) memcpy(out + written, input + copied, (count - copied) * sizeof(*out));
    return written + count - copied;
}

#endif
