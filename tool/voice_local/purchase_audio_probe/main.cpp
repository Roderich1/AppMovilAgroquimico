// Banco sintético local. Usa un contexto por proceso y los parámetros de JNI.
#include "whisper.h"
#include <algorithm>
#include <chrono>
#include <cstdint>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <iterator>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>

using Clock = std::chrono::steady_clock;

static double elapsed(Clock::time_point start) {
    return std::chrono::duration<double, std::milli>(Clock::now() - start).count();
}

static std::vector<int16_t> read_pcm(const std::string &path) {
    std::ifstream input(path, std::ios::binary | std::ios::ate);
    const auto bytes = input.tellg();
    if (!input || bytes % 2 != 0) throw std::runtime_error("PCM16 inválido: " + path);
    std::vector<int16_t> pcm(static_cast<size_t>(bytes) / 2);
    input.seekg(0);
    if (!input.read(reinterpret_cast<char *>(pcm.data()), bytes)) throw std::runtime_error("Lectura PCM incompleta");
    return pcm;
}

// Equivalente a WholeTurnAudio. La comparación mantiene fijo el resto del motor.
static std::vector<float> prepare(const std::vector<int16_t> &pcm, bool trim) {
    size_t first = 0;
    size_t last = pcm.size();
    if (trim) {
        while (first < last && pcm[first] == 0) ++first;
        if (first == last) return {};
        while (last > first && pcm[last - 1] == 0) --last;
        first = first >= 5600 ? first - 4000 : 0;
        last = pcm.size() - last >= 5600 ? last + 4000 : pcm.size();
    }
    std::vector<float> samples(last - first);
    for (size_t i = first; i < last; ++i) samples[i - first] = pcm[i] / 32768.0f;
    return samples;
}

int main(int argc, char **argv) {
    if (argc != 4) {
        std::cerr << "purchase_audio_probe <modelo> <archivo-pista-utf8> <manifiesto-tsv>\n";
        return 2;
    }
    std::ifstream prompt_file(argv[2], std::ios::binary);
    std::ifstream list(argv[3]);
    if (!prompt_file || !list) return 4;
    const std::string prompt{std::istreambuf_iterator<char>(prompt_file), {}};
    auto context_params = whisper_context_default_params();
    context_params.use_gpu = false;
    const auto load_start = Clock::now();
    whisper_context *ctx = whisper_init_from_file_with_params(argv[1], context_params);
    double load_ms = elapsed(load_start);
    if (!ctx) return 3;

    for (std::string row; std::getline(list, row);) {
        std::istringstream fields(row);
        std::string id, path, threads, mode, beam_arg;
        std::getline(fields, id, '\t');
        std::getline(fields, path, '\t');
        std::getline(fields, threads, '\t');
        std::getline(fields, mode, '\t');
        std::getline(fields, beam_arg);
        const int beam = beam_arg.empty() ? 5 : std::stoi(beam_arg);
        const auto pcm = read_pcm(path);
        const auto prep_start = Clock::now();
        const auto samples = prepare(pcm, mode == "trim");
        const double prep_us = elapsed(prep_start) * 1000;
        std::string text;
        double inference_ms = 0;
        if (!samples.empty()) {
            auto p = whisper_full_default_params(beam > 1 ? WHISPER_SAMPLING_BEAM_SEARCH : WHISPER_SAMPLING_GREEDY);
            p.beam_search.beam_size = beam;
            if (beam == 1) p.greedy.best_of = 1;
            p.n_threads = std::stoi(threads);
            p.language = "es";
            p.no_context = true;
            p.no_timestamps = true;
            p.single_segment = true;
            p.suppress_blank = true;
            p.suppress_nst = true;
            p.temperature = 0;
            p.temperature_inc = 0;
            p.print_special = p.print_progress = p.print_realtime = p.print_timestamps = false;
            p.initial_prompt = prompt.c_str();
            const auto start = Clock::now();
            if (whisper_full(ctx, p, samples.data(), static_cast<int>(samples.size())) != 0) return 5;
            inference_ms = elapsed(start);
            for (int i = 0; i < whisper_full_n_segments(ctx); ++i) {
                text += whisper_full_get_segment_text(ctx, i);
            }
            for (char &ch : text) if (ch == '\n' || ch == '\r' || ch == '\t') ch = ' ';
        }
        std::cout << "{\"audio\":" << std::quoted(id) << ",\"mode\":" << std::quoted(mode)
                  << ",\"threads\":" << threads << ",\"beam\":" << beam << ",\"audioMs\":" << pcm.size() / 16.0
                  << ",\"processedAudioMs\":" << samples.size() / 16.0 << ",\"loadMs\":" << load_ms
                  << ",\"preprocessUs\":" << prep_us << ",\"inferenceMs\":" << inference_ms
                  << ",\"text\":" << std::quoted(text) << "}\n" << std::flush;
        load_ms = 0;
    }
    whisper_free(ctx);
}
