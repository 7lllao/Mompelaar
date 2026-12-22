// --- Module Summary ---
// What: Decide where a growing recording may be cut: in a pause, or at the quietest spot of a long stretch.
// Connects to: StreamWorker.cpp (feeds one speech probability per 32 ms) and tests/test_stream.py.
// Phase: 12 — clearer pauses 2026-12-22 (phase 11 base 2026-12-22).
// Decisions: B25/B26; Whisper sees at most 30 s at once, so pieces stay below 27 s; silence is never decoded.
#pragma once
#include <algorithm>
#include <cstddef>
#include <optional>
#include <vector>

class PauseCutter {
public:
    struct Piece { size_t start, end; };
    static constexpr size_t window = 512;             // samples per probability (32 ms at 16 kHz)
    static constexpr float speech = 0.5f;
    static constexpr size_t shortest = 250;           // from 8 s on a piece may end...
    static constexpr size_t clear_pause = 28;         // ...in a clear pause of 0.9 s, seldom halfway a sentence
    static constexpr size_t long_enough = 625;        // from 20 s on...
    static constexpr size_t pause = 16;               // ...0.5 s is enough
    static constexpr size_t longest = 843;            // 27 s without a pause forces a cut...
    static constexpr size_t search = 375;             // ...at the quietest spot of the last 12 s
    static constexpr size_t quiet = 5;                // width of that spot (160 ms)
    static constexpr size_t skip = 31, lead = 10;     // silence over 1 s is skipped, except for 0.3 s

    std::optional<Piece> push(float probability) {
        probabilities.push_back(probability);
        note(probability);
        const size_t length = probabilities.size();
        if (!spoke) {
            if (silence >= skip) drop(length - lead);
            return std::nullopt;
        }
        if (length >= shortest && silence >= (length < long_enough ? clear_pause : pause)) return cut(length - silence / 2);
        if (length >= longest) return cut(quietest(length));
        return std::nullopt;
    }
    /// The remaining speech after the recording stopped.
    std::optional<Piece> finish(size_t total) const {
        if (!spoke || total <= begin()) return std::nullopt;
        return Piece{begin(), total};
    }
    size_t begin() const { return first * window; }

private:
    void note(float probability) {
        if (probability >= speech) { spoke = true; silence = 0; } else ++silence;
    }
    void drop(size_t count) {
        first += count;
        probabilities.erase(probabilities.begin(), probabilities.begin() + static_cast<long>(count));
    }
    Piece cut(size_t at) {
        const Piece piece{begin(), (first + at) * window};
        drop(at);
        spoke = false; silence = 0;
        for (float probability : probabilities) note(probability);
        return piece;
    }
    size_t quietest(size_t length) const {
        size_t best = length - search;
        float lowest = static_cast<float>(quiet) + 1;
        for (size_t at = length - search; at + quiet <= length; ++at) {
            float sum = 0;
            for (size_t index = 0; index < quiet; ++index) sum += probabilities[at + index];
            if (sum < lowest) { lowest = sum; best = at; }
        }
        return best + quiet / 2;
    }
    size_t first = 0;                                 // index of the first window not yet handed out
    size_t silence = 0;                               // consecutive silent windows at the end
    bool spoke = false;                               // speech heard since `first`
    std::vector<float> probabilities;
};
