// --- Module Summary ---
// What: Provide a synthetic whisper.h so StreamWorker can be tested without a model or GPU.
// Connects to: Worker/StreamWorker.cpp and tests/test_stream.py.
// Use: loud samples count as speech; every decoded piece is logged next to the model file as "samples|language|context".
//      Piece N gives line N of <model>.texts, or "Deel N." without that file. A model that starts with "english" knows only English.
// Phase: 16 — English-only model 2026-12-22 (phase 11 base 2026-12-22).
// Decisions: B25; tests the cutting and file contract, not recognition quality.
#pragma once
#include <cmath>
#include <fstream>
#include <string>
#include <vector>
enum whisper_sampling_strategy { WHISPER_SAMPLING_GREEDY, WHISPER_SAMPLING_BEAM_SEARCH };
struct whisper_context { std::string log, text; int pieces = 0; bool multilingual = true; };
struct whisper_context_params {};
struct whisper_full_params {
    int n_threads = 0;
    bool no_context = false, no_timestamps = false, print_progress = false, print_realtime = false, print_timestamps = false;
    const char * language = nullptr, * initial_prompt = nullptr;
    struct { int best_of = 0; } greedy;
    struct { int beam_size = 0; } beam_search;
};
inline whisper_context_params whisper_context_default_params() { return {}; }
inline whisper_context * whisper_init_from_file_with_params(const char * path, whisper_context_params) {
    std::ifstream model(path);
    if (!model) return nullptr;
    std::string kind;
    model >> kind;
    auto * context = new whisper_context; context->log = std::string(path) + ".pieces"; context->multilingual = kind != "english";
    return context;
}
inline int whisper_is_multilingual(whisper_context * context) { return context->multilingual; }
inline void whisper_free(whisper_context * context) { delete context; }
inline whisper_full_params whisper_full_default_params(whisper_sampling_strategy) { return {}; }
inline int whisper_full(whisper_context * context, whisper_full_params parameters, const float *, int count) {
    std::ofstream(context->log, std::ios::app) << count << '|' << parameters.language << '|'
        << (parameters.initial_prompt ? parameters.initial_prompt : "") << '\n';
    context->text = " Deel " + std::to_string(++context->pieces) + ". ";
    std::ifstream texts(context->log.substr(0, context->log.size() - 7) + ".texts");
    for (int line = 0; line < context->pieces && std::getline(texts, context->text);) ++line;
    return 0;
}
inline int whisper_full_n_segments(whisper_context *) { return 1; }
inline const char * whisper_full_get_segment_text(whisper_context * context, int) { return context->text.c_str(); }
inline int whisper_full_lang_id(whisper_context *) { return 0; }
inline const char * whisper_lang_str(int) { return "nl"; }

struct whisper_vad_context { std::vector<float> probabilities; };
struct whisper_vad_context_params {};
inline whisper_vad_context_params whisper_vad_default_context_params() { return {}; }
inline whisper_vad_context * whisper_vad_init_from_file_with_params(const char * path, whisper_vad_context_params) {
    return std::ifstream(path) ? new whisper_vad_context : nullptr;
}
inline void whisper_vad_free(whisper_vad_context * context) { delete context; }
inline void whisper_vad_reset_state(whisper_vad_context *) {}
inline bool whisper_vad_detect_speech_no_reset(whisper_vad_context * context, const float * samples, int count) {
    context->probabilities.clear();
    for (int at = 0; at < count; at += 512) {
        float loudest = 0;
        for (int index = at; index < at + 512; ++index) loudest = std::fmax(loudest, std::fabs(samples[index]));
        context->probabilities.push_back(loudest > 0.1f ? 1.0f : 0.0f);
    }
    return true;
}
inline float * whisper_vad_probs(whisper_vad_context * context) { return context->probabilities.data(); }
