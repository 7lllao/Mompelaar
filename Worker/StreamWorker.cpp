// --- Module Summary ---
// What: Transcribe a WAV file while it is still being recorded, piece by piece, and write the full text at the end.
// Connects to: WhisperRunner.swift (starts it, closes stdin when the recording is complete), PauseCutter.hpp, whisper.h.
// Use: StreamWorker <model> <pause model> <language|auto> <growing audio.wav> <output base>; writes <output base>.txt.
// Phase: 12 — joining pieces 2026-12-22 (phase 11 base 2026-12-22).
// Decisions: B25/B26; same decoding settings as whisper-cli, earlier text as context, no network and no transcript logging.
#include <whisper.h>
#include <poll.h>
#include <unistd.h>
#include <cstdint>
#include <cstdio>
#include <memory>
#include <string>
#include <vector>
#include "PauseCutter.hpp"

namespace {
constexpr size_t shortest_input = 17600;   // Whisper ignores input below one second; shorter pieces get silence added
constexpr size_t context_bytes = 200;
enum ExitCode { done = 0, no_model = 1, bad_arguments = 2, decode_failed = 3, bad_audio = 4, write_failed = 5 };

/// Reads the PCM samples that the recorder has written so far.
class GrowingWav {
public:
    explicit GrowingWav(const char * path) : file(std::fopen(path, "rb"), std::fclose) {}
    /// Returns false when the header is not (yet) a mono 16 kHz 16-bit recording.
    bool append(std::vector<float> & samples) {
        if (!file || (data == 0 && !find_data())) return false;
        std::clearerr(file.get());
        if (std::fseek(file.get(), static_cast<long>(data + consumed), SEEK_SET) != 0) return false;
        std::vector<unsigned char> bytes(65536);
        size_t count;
        while ((count = std::fread(bytes.data(), 1, bytes.size(), file.get()) & ~size_t(1)) > 0) {
            for (size_t at = 0; at < count; at += 2)
                samples.push_back(static_cast<int16_t>(bytes[at] | bytes[at + 1] << 8) / 32768.0f);
            consumed += count;
            if (std::fseek(file.get(), static_cast<long>(data + consumed), SEEK_SET) != 0) return false;
        }
        return true;
    }
private:
    static uint32_t word(const unsigned char * at) {
        return at[0] | at[1] << 8 | at[2] << 16 | static_cast<uint32_t>(at[3]) << 24;
    }
    bool find_data() {
        std::vector<unsigned char> head(65536);
        std::clearerr(file.get());
        if (std::fseek(file.get(), 0, SEEK_SET) != 0) return false;
        const size_t size = std::fread(head.data(), 1, head.size(), file.get());
        if (size < 12 || std::string(head.begin(), head.begin() + 4) != "RIFF") return false;
        bool format = false;
        for (size_t at = 12; at + 8 <= size;) {
            const std::string name(head.begin() + static_cast<long>(at), head.begin() + static_cast<long>(at) + 4);
            const size_t payload = at + 8, count = word(&head[at + 4]);
            if (name == "data") { if (format) data = payload; return format; }
            if (name == "fmt " && payload + 16 <= size)
                format = head[payload + 2] == 1 && word(&head[payload + 4]) == 16000 && head[payload + 14] == 16;
            at = payload + count + count % 2;
        }
        return false;
    }
    std::unique_ptr<std::FILE, int (*)(std::FILE *)> file;
    size_t data = 0, consumed = 0;
};

class Transcriber {
public:
    Transcriber(whisper_context * context, std::string language) : context(context), language(std::move(language)) {}
    bool add(std::vector<float> piece) {
        if (piece.size() < shortest_input) piece.resize(shortest_input, 0.0f);
        auto parameters = whisper_full_default_params(WHISPER_SAMPLING_BEAM_SEARCH);
        parameters.n_threads = 4;
        parameters.no_context = true;
        parameters.no_timestamps = true;
        parameters.language = language.c_str();
        parameters.print_progress = false;
        parameters.print_realtime = false;
        parameters.print_timestamps = false;
        parameters.greedy.best_of = 5;
        parameters.beam_search.beam_size = 5;
        const std::string context_text = recent();
        parameters.initial_prompt = context_text.empty() ? nullptr : context_text.c_str();
        if (whisper_full(context, parameters, piece.data(), static_cast<int>(piece.size())) != 0) return false;
        for (int index = 0; index < whisper_full_n_segments(context); ++index)
            append(whisper_full_get_segment_text(context, index));
        // Auto decides once, on the first piece, like a complete recording does.
        if (language == "auto" && !text.empty()) language = whisper_lang_str(whisper_full_lang_id(context));
        return true;
    }
    const std::string & result() const { return text; }
private:
    void append(const std::string & segment) {
        const size_t from = segment.find_first_not_of(" \n\t");
        if (from == std::string::npos) return;
        const size_t to = segment.find_last_not_of(" \n\t");
        const std::string piece = segment.substr(from, to - from + 1);
        if (starts_in_lower_case(piece)) drop_full_stop();
        if (!text.empty()) text += ' ';
        text += piece;
    }
    static bool starts_in_lower_case(const std::string & piece) {
        const auto first = static_cast<unsigned char>(piece[0]);
        const bool accented = first == 0xC3 && piece.size() > 1 && static_cast<unsigned char>(piece[1]) >= 0xA0;
        return (first >= 'a' && first <= 'z') || accented;
    }
    /// Whisper ends a piece that stops at a thinking pause with a full stop or dots, although the sentence goes on.
    void drop_full_stop() { text.erase(text.find_last_not_of('.') + 1); }
    /// The last words so far, cut at a space so that no character is split.
    std::string recent() const {
        if (text.size() <= context_bytes) return text;
        const size_t space = text.find(' ', text.size() - context_bytes);
        return space == std::string::npos ? "" : text.substr(space + 1);
    }
    whisper_context * context;
    std::string language, text;
};

/// The app closes stdin once the recording file is complete; waiting here also paces the loop.
bool recording_finished(int wait_milliseconds) {
    pollfd input{STDIN_FILENO, POLLIN, 0};
    if (poll(&input, 1, wait_milliseconds) <= 0) return false;
    char ignored[64];
    return read(STDIN_FILENO, ignored, sizeof ignored) <= 0;
}
bool write_text(const std::string & base, const std::string & text) {
    std::unique_ptr<std::FILE, int (*)(std::FILE *)> file(std::fopen((base + ".txt").c_str(), "wb"), std::fclose);
    return file && std::fwrite(text.data(), 1, text.size(), file.get()) == text.size() && std::fflush(file.get()) == 0;
}
int transcribe(GrowingWav & recording, whisper_vad_context * pauses, Transcriber & transcriber) {
    PauseCutter cutter;
    std::vector<float> samples;                // recording from `offset` on; handed-out audio is released
    size_t offset = 0, scanned = 0;
    auto decode = [&](const PauseCutter::Piece & piece) {
        return transcriber.add({samples.begin() + static_cast<long>(piece.start - offset),
                                samples.begin() + static_cast<long>(piece.end - offset)});
    };
    while (true) {
        const bool finished = recording_finished(100);
        if (!recording.append(samples) && finished) return bad_audio;
        const size_t ready = (offset + samples.size() - scanned) / PauseCutter::window;
        if (ready > 0) {
            if (!whisper_vad_detect_speech_no_reset(pauses, samples.data() + (scanned - offset),
                                                    static_cast<int>(ready * PauseCutter::window))) return decode_failed;
            const std::vector<float> speech(whisper_vad_probs(pauses), whisper_vad_probs(pauses) + ready);
            for (float probability : speech)
                if (const auto piece = cutter.push(probability); piece && !decode(*piece)) return decode_failed;
            scanned += ready * PauseCutter::window;
        }
        if (finished) {
            const auto rest = cutter.finish(offset + samples.size());
            return !rest || decode(*rest) ? done : decode_failed;
        }
        samples.erase(samples.begin(), samples.begin() + static_cast<long>(cutter.begin() - offset));
        offset = cutter.begin();
    }
}
}

int main(int argc, char ** argv) {
    if (argc != 6) return bad_arguments;
    GrowingWav recording(argv[4]);   // opened first: a phone recording may be moved while the model loads
    std::unique_ptr<whisper_vad_context, decltype(&whisper_vad_free)> pauses(
        whisper_vad_init_from_file_with_params(argv[2], whisper_vad_default_context_params()), whisper_vad_free);
    std::unique_ptr<whisper_context, decltype(&whisper_free)> context(
        whisper_init_from_file_with_params(argv[1], whisper_context_default_params()), whisper_free);
    if (!pauses || !context) return no_model;
    whisper_vad_reset_state(pauses.get());
    // A model that only knows English cannot detect or follow another language; whisper-cli does the same.
    Transcriber transcriber(context.get(), whisper_is_multilingual(context.get()) ? argv[3] : "en");
    const int outcome = transcribe(recording, pauses.get(), transcriber);
    if (outcome != done) return outcome;
    return write_text(argv[5], transcriber.result()) ? done : write_failed;
}
