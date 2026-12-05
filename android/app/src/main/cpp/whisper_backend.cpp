#include "whisper.cpp"
#include <mutex>
#ifdef AGRO_VULKAN
#include "ggml-vulkan.h"
#endif

static std::mutex backend_mutex;

// Consulta el estado inicializado de la revisión fijada. La API pública no
// expone qué backend abrió el contexto y puede inicializar CPU como respaldo.
extern "C" bool agro_whisper_is_vulkan(const whisper_context * ctx) {
    if (!ctx || !ctx->state) return false;
    for (const auto backend : ctx->state->backends) {
        const auto device = ggml_backend_get_device(backend);
        if (!device) continue;
        const auto reg = ggml_backend_dev_backend_reg(device);
        if (reg && strcmp(ggml_backend_reg_name(reg), "Vulkan") == 0) return true;
    }
    return false;
}

extern "C" int agro_whisper_vulkan_device() {
#ifdef AGRO_VULKAN
    std::lock_guard<std::mutex> lock(backend_mutex);
    try {
    if (!ggml_backend_reg_by_name("Vulkan")) {
        const auto reg = ggml_backend_vk_reg();
        if (!reg || ggml_backend_reg_dev_count(reg) == 0) return -1;
        ggml_backend_register(reg);
    }
    int gpu = 0;
    for (size_t i = 0; i < ggml_backend_dev_count(); ++i) {
        const auto device = ggml_backend_dev_get(i);
        const auto type = ggml_backend_dev_type(device);
        if (type != GGML_BACKEND_DEVICE_TYPE_GPU && type != GGML_BACKEND_DEVICE_TYPE_IGPU) continue;
        const auto reg = ggml_backend_dev_backend_reg(device);
        if (reg && strcmp(ggml_backend_reg_name(reg), "Vulkan") == 0) return gpu;
        ++gpu;
    }
    } catch (const std::exception &) {
        return -1;
    }
#endif
    return -1;
}

extern "C" int agro_whisper_vad_window(const whisper_vad_context * ctx) {
    return ctx->n_window;
}

extern "C" int agro_whisper_full(
        whisper_context * ctx, whisper_full_params params, const float * samples, int count,
        int64_t * timings) {
    std::lock_guard<std::mutex> lock(backend_mutex);
    const auto read_timings = [ctx](int64_t * out) {
        if (!ctx->state) return;
        const auto & state = *ctx->state;
        out[0] = state.t_mel_us;
        out[1] = state.t_encode_us;
        out[2] = state.t_prompt_us;
        out[3] = state.t_decode_us;
        out[4] = state.t_batchd_us;
        out[5] = state.t_sample_us;
    };
    int64_t before[6] = {};
    if (timings) read_timings(before);
    int result;
    try {
        result = whisper_full(ctx, params, samples, count);
    } catch (const std::exception &) {
        result = -1;
    }
    if (timings && ctx->state) {
        read_timings(timings);
        for (size_t i = 0; i < 6; ++i) timings[i] -= before[i];
    }
    return result;
}

extern "C" whisper_context * agro_whisper_init(const char * path, whisper_context_params params) {
    std::lock_guard<std::mutex> lock(backend_mutex);
    try {
        return whisper_init_from_file_with_params(path, params);
    } catch (const std::exception &) {
        return nullptr;
    }
}
