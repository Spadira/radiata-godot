// Sounds of our own, mixed into what the game plays (PS2IopHostAdapter::audioOut), so volume, turbo and PS2X_AUDIODUMP hold for them as well.
// The hammer of the smiths: the game has no such sample in its sets, so it is worked out here. An anvil rings in a few tones that do not fit each other; high ones fade first. Each blow adds a click of
// noise and the thud of the block under it. Two lighter blows, then the one that counts.
#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdint>
#include <cstdlib>
#include <mutex>
#include <vector>

namespace
{
constexpr float kRate = 48000.0f, kTurn = 6.2831853f; std::mutex s_lock; std::vector<float> s_wave; size_t s_at = 0; std::atomic<bool> s_plays{false};

void blow(std::vector<float> &w, float when, float force, float high, uint32_t seed)
{
    struct Tone { float hertz, loud, fades; }; constexpr Tone tones[] = {{1180, .30f, .42f}, {1893, .45f, .50f}, {2740, .80f, .55f}, {3418, 1.0f, .48f}, {4226, .70f, .36f}, {5190, .50f, .27f}, {6380, .35f, .18f}, {7740, .22f, .12f}, {9250, .12f, .08f}};
    const size_t from = (size_t)(when * kRate); const auto noise = [&] { seed = seed * 1664525u + 1013904223u; return (float)(int32_t)seed / 2147483648.0f; };
    for (const Tone &t : tones)
    {
        const float loud = t.loud * force * (t.hertz > 4000.0f ? .4f + .6f * force : 1.0f) * (.85f + .15f * noise()), a = kTurn * t.hertz * high / kRate, b = a * 1.0017f, p = noise() * 3.0f;       // a hard blow rings brighter; two tones close together beat
        for (size_t i = from; i < w.size(); ++i) { const float s = (float)(i - from), e = std::exp(-s / (t.fades * kRate)) * std::min(1.0f, s / 24.0f); if (s > 24.0f && e < .0005f) break; w[i] += .16f * loud * e * (std::sin(a * s) + .6f * std::sin(b * s + p)); }
    }
    float last = 0.0f; for (size_t i = from; i < std::min(w.size(), from + 2400u); ++i) { const float s = (float)(i - from) / kRate, n = noise(), d = n - .5f * last; last = n; w[i] += force * (.55f * d * std::exp(-s / .0022f) + .55f * std::sin(kTurn * (120.0f * s + 3.0f * (1.0f - std::exp(-s / .012f)))) * std::exp(-s / .028f)); }
}
}

// The weapon of a companion has been made stronger. level: 1 to 10, a little higher each time; last: nothing more can be done, two more light blows at the end.
void playerHammer(int level, bool last)
{
    std::vector<float> w((size_t)((last ? 3.0f : 2.4f) * kRate), 0.0f); const float high = 1.0f + .012f * (float)std::clamp(level - 1, 0, 9);
    blow(w, .02f, .50f, high, 11u); blow(w, .30f, .58f, high * 1.004f, 29u); blow(w, .66f, 1.0f, high, 47u); if (last) { blow(w, 1.02f, .34f, high * 1.006f, 61u); blow(w, 1.18f, .26f, high * 1.006f, 83u); }
    for (const auto &[back, part] : {std::pair<float, float>{.029f, .20f}, {.047f, .14f}, {.083f, .09f}}) { const size_t n = (size_t)(back * kRate); for (size_t i = w.size(); i-- > n;) w[i] += part * w[i - n]; }       // the room
    float most = .001f; for (const float x : w) most = std::max(most, std::fabs(x)); for (size_t i = 0; i < w.size(); ++i) w[i] *= .78f / most * std::min(1.0f, (float)(w.size() - i) / 4800.0f);
    const std::lock_guard<std::mutex> l(s_lock); s_wave = std::move(w); s_at = 0; s_plays = true;
}

// What the game plays with ours in it, or the same when nothing of ours sounds.
const int16_t *playerSoundMix(const int16_t *stereo, uint32_t frames)
{
    if (!s_plays) return stereo; static std::vector<int16_t> out; const std::lock_guard<std::mutex> l(s_lock); out.assign(stereo, stereo + 2u * frames);
    for (uint32_t i = 0; i < frames && s_at < s_wave.size(); ++i, ++s_at) for (int k = 0; k < 2; ++k) out[2u * i + k] = (int16_t)std::clamp((int)out[2u * i + k] + (int)(s_wave[s_at] * 32767.0f), -32768, 32767);
    if (s_at >= s_wave.size()) s_plays = false; return out.data();
}
