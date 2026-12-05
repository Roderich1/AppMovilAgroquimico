#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include "../../android/app/src/main/cpp/whisper_purchase_context.h"
#include "../../android/app/src/main/cpp/whisper_purchase_pauses.h"

static const int rate = 16000;

static void pause_with_signal(void) {
    enum { count = 145440, first = 41000, last = 69000 };
    static float input[count];
    static float output[count];
    for (int i = 0; i < count; ++i) {
        input[i] = (i >= first && i < last) ? 12.0f / 32768.0f : 0.01f;
    }
    const int size = agro_compact_purchase_pauses(input, NULL, count, rate);
    assert(size == count - (last - first) + 3200);
    assert(agro_compact_purchase_pauses(input, output, count, rate) == size);
    assert(memcmp(input, output, first * sizeof(float)) == 0);
    assert(memcmp(input + last, output + first + 3200, (count - last) * sizeof(float)) == 0);
    assert(output[first + 1599] == 0 && output[first + 1600] == 0);
#ifdef AGRO_EVAL_SHORT_CONTEXT
    assert(agro_purchase_context(count, rate, true, true) == 768);
    assert(agro_purchase_context(size, rate, true, true) == 512);
#endif
}

static void exact_gap_and_quiet_speech(void) {
    static float input[6500];
    input[0] = input[6401] = 0.005f;
    assert(agro_compact_purchase_pauses(input, NULL, 6402, rate) == 6402);
    input[6401] = 0;
    input[6402] = 17.0f / 32768.0f;
    assert(agro_compact_purchase_pauses(input, NULL, 6403, rate) == 3202);
    for (int i = 0; i < 6403; i += 120) input[i] = 17.0f / 32768.0f;
    assert(agro_compact_purchase_pauses(input, NULL, 6403, rate) == 6403);
}

// Opcional: PCM mono int16 del WAV de ensayo, sin cabecera ni ceros de borde.
static void physical_fixture(const char *path) {
    FILE *file = fopen(path, "rb");
    assert(file);
    enum { count = 145440 };
    static int16_t pcm[count];
    static float input[count];
    assert(fread(pcm, sizeof(*pcm), count, file) == count);
    assert(fgetc(file) == EOF);
    fclose(file);
    for (int i = 0; i < count; ++i) input[i] = (float) pcm[i] / 32768.0f;
    const int size = agro_compact_purchase_pauses(input, NULL, count, rate);
    printf("%d -> %d muestras\n", count, size);
    assert(size < count);
    assert(size <= 80000);
#ifdef AGRO_EVAL_SHORT_CONTEXT
    assert(agro_purchase_context(count, rate, true, true) == 768);
    assert(agro_purchase_context(size, rate, true, true) == 384);
    assert(agro_purchase_context(size, rate, true, false) == 512);
#endif
}

int main(int argc, char **argv) {
    pause_with_signal();
    exact_gap_and_quiet_speech();
    if (argc == 2) physical_fixture(argv[1]);
    return 0;
}
