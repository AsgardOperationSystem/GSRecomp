// audio_lowpass.h: off is bit-exact; on, the passband stays, the hiss band
// above the cutoff drops, stereo channels keep separate state, and loud input
// clamps instead of wrapping.
#include "audio_lowpass.h"

#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <vector>

namespace {

constexpr double kRate = 65536.0;
constexpr double kPi = 3.14159265358979323846;

void expect(bool ok, const char* message) {
    if (!ok) {
        std::fprintf(stderr, "FAIL: %s\n", message);
        std::exit(1);
    }
}

// Level in dB of a filtered sine against its input, past the settling time.
double gain_db(double cutoff, double freq) {
    gbarecomp::AudioLowpass lp;
    lp.configure(kRate, cutoff);
    const std::size_t n = 65536;
    std::vector<int16_t> s(n);
    for (std::size_t i = 0; i < n; ++i)
        s[i] = static_cast<int16_t>(std::lround(16000.0 * std::sin(2.0 * kPi * freq * i / kRate)));
    std::vector<int16_t> in = s;
    lp.process(s.data(), n, 1);
    double ein = 0, eout = 0;
    for (std::size_t i = n / 2; i < n; ++i) {
        ein += double(in[i]) * in[i];
        eout += double(s[i]) * s[i];
    }
    return 10.0 * std::log10(eout / ein);
}

}  // namespace

int main() {
    // Off (unset, 0, at or above Nyquist): the samples are untouched.
    for (double cutoff : {0.0, -1.0, 40000.0}) {
        gbarecomp::AudioLowpass lp;
        lp.configure(kRate, cutoff);
        expect(!lp.enabled(), "a cutoff of 0, below 0 or above Nyquist turns the filter on");
        int16_t s[4] = {32767, -32768, 1234, -5};
        lp.process(s, 2, 2);
        expect(s[0] == 32767 && s[1] == -32768 && s[2] == 1234 && s[3] == -5, "off changed the samples");
    }
    setenv("GBARECOMP_AUDIO_LOWPASS", "8000", 1);
    gbarecomp::AudioLowpass env;
    env.configure_from_env(kRate);
    expect(env.enabled(), "GBARECOMP_AUDIO_LOWPASS=8000 doesn't turn it on");
    unsetenv("GBARECOMP_AUDIO_LOWPASS");
    env.configure_from_env(kRate);
    expect(!env.enabled(), "unset GBARECOMP_AUDIO_LOWPASS leaves it on");

    // Butterworth at 8 kHz: flat below, -3 dB at the cutoff, the hiss band down.
    expect(std::fabs(gain_db(8000, 500)) < 0.1, "500 Hz isn't flat");
    expect(std::fabs(gain_db(8000, 2000)) < 0.3, "2 kHz isn't flat");
    expect(std::fabs(gain_db(8000, 8000) + 3.0) < 0.5, "the cutoff isn't -3 dB");
    expect(gain_db(8000, 16000) < -10.0, "16 kHz isn't cut by 10 dB");
    expect(gain_db(8000, 24000) < -16.0, "24 kHz isn't cut by 16 dB");

    // A DC step settles to the same level (unity gain at DC).
    {
        gbarecomp::AudioLowpass lp;
        lp.configure(kRate, 8000);
        std::vector<int16_t> s(2048, 10000);
        lp.process(s.data(), s.size(), 1);
        expect(s.back() == 10000, "DC doesn't settle at its level");
    }

    // Stereo: each channel has its own state (silence on the right stays silent).
    {
        gbarecomp::AudioLowpass lp;
        lp.configure(kRate, 8000);
        std::vector<int16_t> s(2 * 1024, 0);
        for (std::size_t i = 0; i < 1024; ++i) s[i * 2] = (i & 1) ? 20000 : -20000;
        lp.process(s.data(), 1024, 2);
        bool right_silent = true;
        for (std::size_t i = 0; i < 1024; ++i) right_silent &= s[i * 2 + 1] == 0;
        expect(right_silent, "the left channel leaked into the right");
    }

    // Full-scale square: the overshoot clamps to int16 instead of wrapping.
    {
        gbarecomp::AudioLowpass lp;
        lp.configure(kRate, 8000);
        std::vector<int16_t> s(4096);
        for (std::size_t i = 0; i < s.size(); ++i) s[i] = ((i / 64) & 1) ? 32767 : -32768;
        lp.process(s.data(), s.size(), 1);
        for (std::size_t i = 1; i < s.size(); ++i)
            expect(std::abs(int(s[i]) - int(s[i - 1])) < 30000, "a sample wrapped around");
    }

    std::puts("audio_lowpass_tests: ok");
    return 0;
}
