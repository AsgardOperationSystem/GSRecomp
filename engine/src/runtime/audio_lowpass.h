// audio_lowpass.h: an optional output low-pass for the GBA mix (header-only).
//
// GBA games have high-frequency content that the console's small speaker and
// its output stage played much softer: Golden Sun's outdoor ambience (a steady
// sound above ~8 kHz that stops indoors, likely the noise channel), and the
// images of 8-bit samples held at the game's mixing rate. Played back raw on a
// bright speaker (or an EQ that lifts the treble) it is a constant hiss.
// GBARECOMP_AUDIO_LOWPASS=<Hz> turns on a 2nd-order Butterworth low-pass at that
// cutoff, run on the 65536 Hz frames before the bridge; unset or 0 keeps the
// output bit-exact. One filter state per channel (mono or interleaved stereo).
#pragma once

#include <cmath>
#include <cstddef>
#include <cstdint>
#include <cstdlib>

namespace gbarecomp {

class AudioLowpass {
public:
    // cutoff_hz <= 0, or at/above Nyquist, leaves the filter off.
    void configure(double sample_rate, double cutoff_hz) {
        enabled_ = sample_rate > 0.0 && cutoff_hz > 0.0 && cutoff_hz < sample_rate * 0.49;
        reset();
        if (!enabled_) return;
        // RBJ cookbook low-pass, Q = 1/sqrt(2) (Butterworth).
        const double w0 = 2.0 * 3.14159265358979323846 * cutoff_hz / sample_rate;
        const double alpha = std::sin(w0) / (2.0 * 0.70710678118654752440);
        const double c = std::cos(w0);
        const double a0 = 1.0 + alpha;
        b0_ = (1.0 - c) / 2.0 / a0;
        b1_ = (1.0 - c) / a0;
        b2_ = b0_;
        a1_ = -2.0 * c / a0;
        a2_ = (1.0 - alpha) / a0;
    }

    // From GBARECOMP_AUDIO_LOWPASS (Hz); anything unparsable is off.
    void configure_from_env(double sample_rate) {
        const char* v = std::getenv("GBARECOMP_AUDIO_LOWPASS");
        configure(sample_rate, v && *v ? std::strtod(v, nullptr) : 0.0);
    }

    bool enabled() const { return enabled_; }

    void reset() {
        for (auto& s : state_) s = State{};
    }

    // Filters `frames` frames of `channels` (1 or 2) interleaved samples in place.
    void process(int16_t* samples, std::size_t frames, int channels) {
        if (!enabled_ || !samples || channels < 1 || channels > 2) return;
        for (std::size_t i = 0; i < frames; ++i) {
            for (int ch = 0; ch < channels; ++ch) {
                State& s = state_[ch];
                int16_t& io = samples[i * static_cast<std::size_t>(channels) + ch];
                const double x = io;
                // Transposed direct form II.
                const double y = b0_ * x + s.z1;
                s.z1 = b1_ * x - a1_ * y + s.z2;
                s.z2 = b2_ * x - a2_ * y;
                const double r = std::lround(y);
                io = static_cast<int16_t>(r > 32767.0 ? 32767.0 : r < -32768.0 ? -32768.0 : r);
            }
        }
    }

private:
    struct State { double z1 = 0.0, z2 = 0.0; };
    bool enabled_ = false;
    double b0_ = 1.0, b1_ = 0.0, b2_ = 0.0, a1_ = 0.0, a2_ = 0.0;
    State state_[2];
};

}  // namespace gbarecomp
