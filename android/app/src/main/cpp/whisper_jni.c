// Puente JNI mínimo hacia whisper.cpp para la segunda pasada local de voz.
//
// Derivado de `benchmark/voice_benchmark/.../whisper_jni.c` (rama del banco
// híbrido), que a su vez deriva de `examples/whisper.android/lib/src/main/jni/`
// de whisper.cpp (MIT, © 2023-2026 The ggml authors). Ver
// `docs/evidence/F09_VOZ_LOCAL_2026-11-05.md` y `tool/voice_local/THIRD_PARTY.md`.
//
// Sólo recibe audio en memoria y devuelve texto. No escribe archivos, no guarda
// el audio y no registra lo transcrito: el log sólo lleva códigos.

#include <jni.h>
#include <android/log.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include <pthread.h>
#include <time.h>
#include "ggml-cpu.h"
#include "whisper.h"
#include "whisper_purchase_context.h"
#include "whisper_purchase_pauses.h"

#define TAG "AgroVozWhisper"
#define LOGW(...) __android_log_print(ANDROID_LOG_WARN, TAG, __VA_ARGS__)

// Una sola inferencia a la vez en todo el proceso: la revisa un único hilo.
static atomic_bool g_abort = false;
static pthread_mutex_t inference = PTHREAD_MUTEX_INITIALIZER;

static bool should_abort(void *user_data) {
    return atomic_load((atomic_bool *) user_data);
}

JNIEXPORT jfloatArray JNICALL
Java_com_comunidad_agro_agroquimicos_WhisperNative_compactPurchasePauses(
        JNIEnv *env, jobject self, jfloatArray audio) {
    (void) self;
    const jsize length = (*env)->GetArrayLength(env, audio);
    jfloat *input = (*env)->GetFloatArrayElements(env, audio, NULL);
    if (!input) return NULL;
    const int count = agro_compact_purchase_pauses(input, NULL, length, WHISPER_SAMPLE_RATE);
    jfloatArray result = audio;
    if (count < length) {
        float *output = malloc((size_t) count * sizeof(*output));
        if (output) {
            agro_compact_purchase_pauses(input, output, length, WHISPER_SAMPLE_RATE);
            result = (*env)->NewFloatArray(env, count);
            if (result) (*env)->SetFloatArrayRegion(env, result, 0, count, output);
            free(output);
        }
    }
    (*env)->ReleaseFloatArrayElements(env, audio, input, JNI_ABORT);
    return result;
}

extern bool agro_whisper_is_vulkan(const struct whisper_context * ctx);
extern int agro_whisper_vulkan_device(void);
extern int agro_whisper_vad_window(const struct whisper_vad_context * ctx);
extern int agro_whisper_full(struct whisper_context *, struct whisper_full_params, const float *, int, int64_t *);
extern struct whisper_context * agro_whisper_init(const char *, struct whisper_context_params);

static jlong init_model(JNIEnv *env, jstring model_path, int device) {
    const char *path = (*env)->GetStringUTFChars(env, model_path, NULL);
    if (!path) return 0;
    struct whisper_context_params params = whisper_context_default_params();
    params.use_gpu = device >= 0;
    if (params.use_gpu) params.gpu_device = device;
    struct whisper_context *ctx = agro_whisper_init(path, params);
    (*env)->ReleaseStringUTFChars(env, model_path, path);
    if (ctx == NULL) LOGW("init: el modelo no cargo");
    return (jlong) ctx;
}

JNIEXPORT jlong JNICALL
Java_com_comunidad_agro_agroquimicos_WhisperNative_init(
        JNIEnv *env, jobject thiz, jstring model_path) {
    (void) thiz;
    return init_model(env, model_path, -1);
}

JNIEXPORT jlong JNICALL
Java_com_comunidad_agro_agroquimicos_WhisperNative_initVulkan(
        JNIEnv *env, jobject self, jstring path) {
    (void) self;
    const int device = agro_whisper_vulkan_device();
    return device < 0 ? 0 : init_model(env, path, device);
}

JNIEXPORT jboolean JNICALL
Java_com_comunidad_agro_agroquimicos_WhisperNative_isVulkan(
        JNIEnv *env, jobject self, jlong ptr) {
    (void) env; (void) self;
    return agro_whisper_is_vulkan((const struct whisper_context *) ptr);
}

JNIEXPORT jboolean JNICALL
Java_com_comunidad_agro_agroquimicos_WhisperNative_vulkanCompiled(JNIEnv *env, jobject self) {
    (void) env; (void) self;
#ifdef AGRO_VULKAN
    return JNI_TRUE;
#else
    return JNI_FALSE;
#endif
}

JNIEXPORT jlong JNICALL
Java_com_comunidad_agro_agroquimicos_WhisperNative_initVad(JNIEnv *env, jobject self, jstring model) {
    (void) self;
    const char *path = (*env)->GetStringUTFChars(env, model, NULL);
    if (!path) return 0;
    struct whisper_vad_context_params params = whisper_vad_default_context_params();
    params.use_gpu = false;
    params.n_threads = 1;
    struct whisper_vad_context *ctx = whisper_vad_init_from_file_with_params(path, params);
    (*env)->ReleaseStringUTFChars(env, model, path);
    return (jlong) ctx;
}

JNIEXPORT void JNICALL
Java_com_comunidad_agro_agroquimicos_WhisperNative_freeVad(JNIEnv *env, jobject self, jlong ptr) {
    (void) env; (void) self;
    if (ptr) whisper_vad_free((struct whisper_vad_context *) ptr);
}

JNIEXPORT jintArray JNICALL
Java_com_comunidad_agro_agroquimicos_WhisperNative_vadEdges(
        JNIEnv *env, jobject self, jlong ptr, jfloatArray audio) {
    (void) self;
    struct whisper_vad_context *ctx = (struct whisper_vad_context *) ptr;
    if (!ctx) return NULL;
    const jsize size = (*env)->GetArrayLength(env, audio);
    jfloat *samples = (*env)->GetFloatArrayElements(env, audio, NULL);
    if (!samples) return NULL;
    const bool ok = whisper_vad_detect_speech(ctx, samples, size);
    (*env)->ReleaseFloatArrayElements(env, audio, samples, JNI_ABORT);
    if (!ok) return NULL;
    const int n = whisper_vad_n_probs(ctx), stride = agro_whisper_vad_window(ctx);
    const float *p = whisper_vad_probs(ctx);
    int first = -1, last = -1, run = 0, longest = 0;
    for (int i = 0; i < n; i++) {
        if (!isfinite(p[i])) return NULL;
        if (p[i] >= 0.12f) {
            if (first < 0) first = i;
            last = i;
        }
        run = p[i] >= 0.85f ? run + 1 : 0;
        if (run > longest) longest = run;
    }
    // El VAD sólo propone bordes cuando localiza habla con claridad. Un
    // resultado vacío o incierto jamás se convierte en «no hubo voz».
    if (first < 0 || longest * stride < WHISPER_SAMPLE_RATE / 10) return NULL;
    jint edges[2] = { first * stride, (last + 1) * stride };
    if (edges[1] > size) edges[1] = size;
    jintArray result = (*env)->NewIntArray(env, 2);
    if (result) (*env)->SetIntArrayRegion(env, result, 0, 2, edges);
    return result;
}

JNIEXPORT jlong JNICALL
Java_com_comunidad_agro_agroquimicos_WhisperNative_newJob(JNIEnv *env, jobject self) {
    (void) env; (void) self;
    atomic_bool *job = malloc(sizeof(*job));
    if (job) atomic_init(job, false);
    return (jlong) job;
}

JNIEXPORT void JNICALL
Java_com_comunidad_agro_agroquimicos_WhisperNative_cancelJob(JNIEnv *env, jobject self, jlong job) {
    (void) env; (void) self;
    atomic_store((atomic_bool *) job, true);
}

JNIEXPORT void JNICALL
Java_com_comunidad_agro_agroquimicos_WhisperNative_freeJob(JNIEnv *env, jobject self, jlong job) {
    (void) env; (void) self;
    free((void *) job);
}

JNIEXPORT void JNICALL
Java_com_comunidad_agro_agroquimicos_WhisperNative_free(
        JNIEnv *env, jobject thiz, jlong ptr) {
    (void) env;
    (void) thiz;
    if (ptr != 0) whisper_free((struct whisper_context *) ptr);
}

JNIEXPORT void JNICALL
Java_com_comunidad_agro_agroquimicos_WhisperNative_abort(JNIEnv *env, jobject thiz) {
    (void) env;
    (void) thiz;
    atomic_store(&g_abort, true);
}

static jlong monotonic_us(void) {
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return (jlong) now.tv_sec * 1000000 + now.tv_nsec / 1000;
}

/// Transcribe PCM float mono a 16 kHz, en español y sin traducir.
///
/// `prompt` es la pista de vocabulario (nombres del catálogo); puede ser
/// nula. Devuelve el texto, o NULL si falló o se abortó. `out_no_speech[0]`
/// recibe la mayor probabilidad de «sin habla» de los segmentos.
static jstring decode_locked(
        JNIEnv *env, jlong ptr, jfloatArray audio, jstring prompt,
        jint threads, jfloatArray out_no_speech, jint beam_size,
        atomic_bool *abort, bool preview, bool bound_prompt, bool brief_context, int64_t *timings) {
    struct whisper_context *ctx = (struct whisper_context *) ptr;
    if (ctx == NULL || atomic_load(abort)) return NULL;
    const jlong started = timings ? monotonic_us() : 0;

    jfloat *samples = (*env)->GetFloatArrayElements(env, audio, NULL);
    const jsize length = (*env)->GetArrayLength(env, audio);
    const char *hint = prompt == NULL ? NULL : (*env)->GetStringUTFChars(env, prompt, NULL);
    if (!samples) {
        if (hint) (*env)->ReleaseStringUTFChars(env, prompt, hint);
        return NULL;
    }

    // beam_size <= 1: voraz (la revisión por frases y la configuración
    // anterior del turno entero). > 1: búsqueda en haz con ese ancho, a
    // temperatura 0 y sin reintentos (F09, 2026-11-10).
    const bool beam = beam_size > 1;
    struct whisper_full_params p = whisper_full_default_params(
            beam ? WHISPER_SAMPLING_BEAM_SEARCH : WHISPER_SAMPLING_GREEDY);
    if (beam) p.beam_search.beam_size = beam_size;
    if (!beam && abort != &g_abort) p.greedy.best_of = 1;
    p.print_realtime = false;
    p.print_progress = false;
    p.print_timestamps = false;
    p.print_special = false;
    p.translate = false;          // transcribir, nunca traducir
    p.language = "es";
    p.detect_language = false;
    p.n_threads = threads;
    p.no_context = true;          // nada de una frase anterior condiciona ésta
    p.no_timestamps = true;
    p.single_segment = true;
    p.audio_ctx = agro_purchase_context(
            length, WHISPER_SAMPLE_RATE, abort != &g_abort && !preview, brief_context);
    p.suppress_blank = true;
    p.suppress_nst = true;        // sin [MÚSICA], (risas) ni símbolos
    p.temperature = 0.0f;
    // Sin reintentos a mayor temperatura: con una sola temperatura, los
    // umbrales entropy_thold / logprob_thold / no_speech_thold no disparan
    // otra pasada (whisper.cpp 52a939a, whisper_full_with_state).
    p.temperature_inc = 0.0f;
    p.initial_prompt = hint;
    // La revisión fijada conserva el final de una pista extensa. En evaluación
    // entregamos tokens completos desde el inicio, con las unidades primero.
    whisper_token prefix[224];
    if (hint && bound_prompt) {
        const int budget = whisper_n_text_ctx(ctx) / 2 - 1;
        const int count = whisper_token_count(ctx, hint);
        whisper_token *all = count > 0 ? malloc(count * sizeof(*all)) : NULL;
        p.initial_prompt = NULL;
        if (all && whisper_tokenize(ctx, hint, all, count) == count) {
            const int limit = budget < 224 ? budget : 224;
            p.prompt_n_tokens = count < limit ? count : limit;
            memcpy(prefix, all, p.prompt_n_tokens * sizeof(*prefix));
            p.prompt_tokens = prefix;
        }
        free(all);
    }
    p.abort_callback = should_abort;
    p.abort_callback_user_data = abort;

    const jlong full_started = timings ? monotonic_us() : 0;
    const int rc = agro_whisper_full(ctx, p, samples, length, timings);
    const jlong full_finished = timings ? monotonic_us() : 0;
    if (timings) {
        timings[6] = full_started - started;
        timings[7] = full_finished - full_started;
        timings[9] = p.audio_ctx > 0 ? p.audio_ctx : whisper_n_audio_ctx(ctx);
    }

    (*env)->ReleaseFloatArrayElements(env, audio, samples, JNI_ABORT);
    if (hint != NULL) (*env)->ReleaseStringUTFChars(env, prompt, hint);
    if (rc != 0 || atomic_load(abort)) {
        if (timings) timings[8] = monotonic_us() - full_finished;
        return NULL;
    }

    const int n = whisper_full_n_segments(ctx);
    size_t size = 1;
    for (int i = 0; i < n; i++) size += strlen(whisper_full_get_segment_text(ctx, i)) + 1;
    char *text = calloc(size, 1);
    if (text == NULL) return NULL;
    float no_speech = 0.0f;
    for (int i = 0; i < n; i++) {
        strcat(text, whisper_full_get_segment_text(ctx, i));
        const float prob = whisper_full_get_segment_no_speech_prob(ctx, i);
        if (prob > no_speech) no_speech = prob;
    }
    (*env)->SetFloatArrayRegion(env, out_no_speech, 0, 1, &no_speech);
    jstring result = (*env)->NewStringUTF(env, text);
    free(text);
    if (timings) timings[8] = monotonic_us() - full_finished;
    return result;
}

static jstring transcribe_impl(
        JNIEnv *env, jlong ptr, jfloatArray audio, jstring prompt,
        jint threads, jfloatArray out_no_speech, jint beam_size,
        atomic_bool *abort, bool preview, bool bound_prompt, bool brief_context, jlongArray out_timings) {
    const jsize size = out_timings ? (*env)->GetArrayLength(env, out_timings) : 0;
    const bool measured = size == 7 || size == 11;
    const jlong started = measured ? monotonic_us() : 0;
    pthread_mutex_lock(&inference);
    const jlong wait = measured ? monotonic_us() - started : 0;
    int64_t timings[10] = {-1, -1, -1, -1, -1, -1, -1, -1, -1, -1};
    if (abort == &g_abort) atomic_store(&g_abort, false);
    jstring result = decode_locked(env, ptr, audio, prompt, threads, out_no_speech,
                                  beam_size, abort, preview, bound_prompt, brief_context, measured ? timings : NULL);
    pthread_mutex_unlock(&inference);
    if (measured) {
        jlong values[11] = {wait};
        for (jsize i = 1; i < size; ++i) values[i] = timings[i - 1];
        (*env)->SetLongArrayRegion(env, out_timings, 0, size, values);
    }
    return result;
}

/// Voraz (beam_size 1): la firma de siempre, sin cambios para la revisión
/// por frases.
JNIEXPORT jstring JNICALL
Java_com_comunidad_agro_agroquimicos_WhisperNative_transcribe(
        JNIEnv *env, jobject thiz, jlong ptr, jfloatArray audio, jstring prompt,
        jint threads, jfloatArray out_no_speech) {
    (void) thiz;
    return transcribe_impl(env, ptr, audio, prompt, threads, out_no_speech, 1, &g_abort, false, false, false, NULL);
}

/// Igual que `transcribe`, con el ancho del haz explícito (1 = voraz).
JNIEXPORT jstring JNICALL
Java_com_comunidad_agro_agroquimicos_WhisperNative_transcribeWith(
        JNIEnv *env, jobject thiz, jlong ptr, jfloatArray audio, jstring prompt,
        jint threads, jfloatArray out_no_speech, jint beam_size) {
    (void) thiz;
    return transcribe_impl(env, ptr, audio, prompt, threads, out_no_speech, beam_size, &g_abort, false, false, false, NULL);
}

JNIEXPORT jstring JNICALL
Java_com_comunidad_agro_agroquimicos_WhisperNative_transcribeJob(
        JNIEnv *env, jobject self, jlong ptr, jfloatArray audio, jstring prompt,
        jint threads, jfloatArray out_no_speech, jint beam, jlong job,
        jboolean preview, jboolean bound_prompt) {
    (void) self;
    if (!job) return NULL;
    return transcribe_impl(env, ptr, audio, prompt, threads, out_no_speech, beam,
                           (atomic_bool *) job, preview, bound_prompt, false, NULL);
}

JNIEXPORT jstring JNICALL
Java_com_comunidad_agro_agroquimicos_WhisperNative_transcribeJobTimed(
        JNIEnv *env, jobject self, jlong ptr, jfloatArray audio, jstring prompt,
        jint threads, jfloatArray out_no_speech, jint beam, jlong job,
        jboolean preview, jboolean bound_prompt, jlongArray timings) {
    (void) self;
    if (!job) return NULL;
    return transcribe_impl(env, ptr, audio, prompt, threads, out_no_speech, beam,
                           (atomic_bool *) job, preview, bound_prompt, false, timings);
}

JNIEXPORT jstring JNICALL
Java_com_comunidad_agro_agroquimicos_WhisperNative_transcribeJobBrief(
        JNIEnv *env, jobject self, jlong ptr, jfloatArray audio, jstring prompt,
        jint threads, jfloatArray out_no_speech, jint beam, jlong job,
        jboolean bound_prompt, jlongArray timings) {
    (void) self;
    if (!job) return NULL;
    return transcribe_impl(env, ptr, audio, prompt, threads, out_no_speech, beam,
                           (atomic_bool *) job, false, bound_prompt, true, timings);
}

JNIEXPORT jint JNICALL
Java_com_comunidad_agro_agroquimicos_WhisperNative_cpuFeatures(JNIEnv *env, jobject self) {
    (void) env; (void) self;
    return (ggml_cpu_has_neon() ? 1 : 0) | (ggml_cpu_has_dotprod() ? 2 : 0) |
           (ggml_cpu_has_fp16_va() ? 4 : 0) | (ggml_cpu_has_matmul_int8() ? 8 : 0);
}
