// Soft shading where things meet and light from what glows (settings "shading", "lamps" and "shadows", page Picture of the menu): once per vertical blank the numbers of the game's camera go to the graphics card's part,
// which works out from the depth picture how far away everything is. The shading itself: LIGHT in gssoft/gs_kernels.hlsl; when it is done: GsSoft::queue.
//
// Eye of the room: [[37F268] + 94]. Its picture matrix: +300 pixels across at distance 1, +314 down; +328 a, +32C b: depth value = a + b / distance.
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>

#include "../../../gssoft/gs_gpu.h"
int playerSetting(const char *name, int otherwise);

namespace
{
constexpr uint32_t kRam = 32u << 20;
uint32_t word(const uint8_t *ram, uint32_t at) { uint32_t v = 0; at &= 0x1FFFFFFFu; if (at + 4u <= kRam) std::memcpy(&v, ram + at, 4); return v; }
float real(const uint8_t *ram, uint32_t at) { const uint32_t v = word(ram, at); float f; std::memcpy(&f, &v, 4); return f; }
// The sun or moon of this place, seen from the camera. The game has one nearly everywhere, because figures throw their shadow by it: strength .030-.040 by day, .015 at night, darkness 20
// (radiata-decomp docs/light.md). In halls, caves and tunnels its darkness is 25-50: those are left alone. Returns how strong, 0 = none.
float sunOf(const uint8_t *ram, uint32_t eye)
{
    const uint32_t list = word(ram, 0x37F260u); uint32_t l = list ? word(ram, list + 8u) : 0u; float best = 0.0f, to[3]{};
    for (int k = 0; k < 64 && l && l != list && l + 0x2A0u < kRam; ++k, l = word(ram, l + 8u))
    {
        if (word(ram, l) != 0x150600u || (word(ram, l + 0x294u) & 3u) != 0u || (ram[l + 0x28Fu] == 0) || (word(ram, l + 0x28Cu) & 0xFFu) == 0u) continue;        // a sun, on, throws shadows
        const float x = real(ram, l + 0x94u), y = real(ram, l + 0xA4u), z = real(ram, l + 0xB4u), dark = real(ram, l + 0x284u), much = dark * real(ram, l + 0x22Cu), n = std::sqrt(x * x + y * y + z * z);
        if (!(n > 0.5f && n < 2.0f) || !(dark > 0.0f && dark <= 22.0f) || !(y > 0.2f * n) || !(much > best)) continue;
        best = much; to[0] = -x / n; to[1] = -y / n; to[2] = -z / n;                // it shines down (heights grow downwards); we want the way up to it
    }
    if (best <= 0.0f) return 0.0f;
    for (uint32_t i = 0; i < 3u; ++i) gsLight.to[i] = real(ram, eye + 0x2C0u + 16u * i) * to[0] + real(ram, eye + 0x2C4u + 16u * i) * to[1] + real(ram, eye + 0x2C8u + 16u * i) * to[2];
    return std::min(best, 1.0f);
}

// Where the effects of a fight are. A hit or a spell is a handful of see-through meshes (157B70) at one place, and particles. All stand in the renderer's list of candidates, [37F250] + 7C,
// as many as + C says. Layers 2, 3 and 7 are see-through; pieces of the room have the same place of their own (+20) as in the world (+9C), what hangs on something has not. Returns how many places.
int effects(const uint8_t *ram, uint32_t eye, float (&out)[24][4])
{
    const auto good = [](uint32_t a, uint32_t size) { return a >= 0x100000u && a + size < kRam; };
    const uint32_t r = word(ram, 0x37F250u), list = word(ram, r + 0x7Cu), n = std::min(word(ram, r + 0xCu), 800u); if (!good(r, 0x5000u) || !good(list, 3200u)) return 0;
    float eyes[12]; for (uint32_t i = 0; i < 12u; ++i) eyes[i] = real(ram, eye + 0x2C0u + i * 4u); int count = 0;
    const auto add = [&](const float *w) {
        float e[3]; for (int j = 0; j < 3; ++j) e[j] = eyes[j * 4] * w[0] + eyes[j * 4 + 1] * w[1] + eyes[j * 4 + 2] * w[2] + eyes[j * 4 + 3];
        if (!std::isfinite(e[0] + e[1] + e[2]) || e[2] < 60.0f || e[2] > 6000.0f || count == 24) return;
        for (int k = 0; k < count; ++k) { float d = 0.0f; for (int j = 0; j < 3; ++j) d += (out[k][j] - e[j]) * (out[k][j] - e[j]); if (d < 40.0f * 40.0f) return; }
        std::memcpy(out[count], e, 12); out[count++][3] = 0.0f; };
    for (uint32_t i = 0; i < n; ++i)
    {
        const uint32_t c = word(ram, list + i * 4u); if (!good(c, 0xB00u)) continue; const uint32_t type = word(ram, c); if ((type != 0x157B70u && type != 0x157A80u && type != 0x156A60u) || (ram[c + 0x6Cu] & 0x59u)) continue; const uint8_t layer = ram[c + 0x60u];
        if (type == 0x156A60u)              // the trail of a weapon or a spell: a ring of places, both edges; where it is now, and its middle
        {
            const uint32_t rec = word(ram, c + 0x824u); if (layer >= 10 || !good(rec, 0x70u) || word(ram, rec) != 0x1582C0u) continue;
            const uint32_t places = word(ram, rec + 0x30u), used = word(ram, rec + 0x34u), ring = word(ram, rec + 0x5Cu), start = word(ram, rec + 0x38u) & 0xFFFFu; if (ring == 0u || ring > 256u || start >= ring || !good(places, ring * 32u) || !good(used, ring)) continue;
            uint32_t many = 0; while (many < ring && ram[used + (start + many) % ring]) ++many; if (many < 2u) continue;
            for (const uint32_t k : {0u, many / 2u})
            {
                const uint32_t v = places + (start + k) % ring * 32u; float w[3]; for (uint32_t j = 0; j < 3u; ++j) { const uint32_t m = c + 0x90u + j * 16u; w[j] = real(ram, m + 12u); for (uint32_t i = 0; i < 3u; ++i) w[j] += real(ram, m + i * 4u) * (real(ram, v + i * 4u) + real(ram, v + 16u + i * 4u)) * 0.5f; } add(w);
            }
            continue;
        }
        if (type == 0x157B70u)
        {
            const float w[3] = {real(ram, c + 0x9Cu), real(ram, c + 0xACu), real(ram, c + 0xBCu)}; float apart = 0.0f; for (uint32_t j = 0; j < 3u; ++j) apart += std::fabs(w[j] - real(ram, c + 0x20u + j * 4u));
            if ((layer == 2 || layer == 3 || layer == 7) && apart > 1.0f) add(w); continue;
        }
        // particles: the middle of what is alive, each as much as it is opaque
        const uint32_t of = ram[c + 0xAF2u] ? word(ram, c + 0xAD8u) : c; if (layer >= 10 || !good(of, 0xB00u)) continue; const uint32_t turn = (ram[of + 0xAE9u] & 1u) ^ 1u, blocks = std::min(word(ram, of + 0xAB0u + 4u * turn), 64u);
        uint32_t q = word(ram, of + 0xA90u + 4u * turn) + 0x20u; float m[12], mid[3]{}, all = 0.0f; std::memcpy(m, ram + c + 0x90u, sizeof m);
        for (uint32_t b = 0; b < blocks && good(q, 32u + 48u * 48u); ++b)
        {
            const uint32_t many = word(ram, q + 16u), size = word(ram, q + 20u); if (many == 0u || many > 48u || size != 2u + 3u * many) break;
            for (uint32_t p = q + 32u; p < q + 32u + 48u * many; p += 48u) { float v[8]; std::memcpy(v, ram + p, sizeof v); if (!(v[7] > 1.0f && v[7] < 1000.0f)) continue; for (int j = 0; j < 3; ++j) mid[j] += v[j] * v[7]; all += v[7]; }
            q += size * 16u;
        }
        if (all > 0.0f) { float w[3]; for (int j = 0; j < 3; ++j) w[j] = m[j * 4] * mid[0] / all + m[j * 4 + 1] * mid[1] / all + m[j * 4 + 2] * mid[2] / all + m[j * 4 + 3]; add(w); }
    }
    return count;
}
// Flames of candles: always the same mesh (420 bytes of data), solid, in layer 7 ("what glows"), hung on its candlestick and pulsing; ten rooms have them. Those close together become one light.
// The game's list has only what is in view: a flame that leaves it goes out over a third of a second, or the light would jump. At a cut and in another room it changes at once.
int candles(const uint8_t *ram, uint32_t eye, float (&out)[24][4])
{
    struct Flame { uint32_t at; float place[3], tall, on; bool seen; }; static std::vector<Flame> flames; static uint32_t last = 0; static float before[12]{}; constexpr float kStep = 1.0f / 20.0f, kNear = 100.0f; constexpr int kMost = 8;
    const auto good = [](uint32_t a, uint32_t size) { return a >= 0x100000u && a + size < kRam; }; const auto finish = [] { flames.clear(); return 0; };
    const uint32_t r = word(ram, 0x37F250u), scene = word(ram, 0x37FE78u); if (!good(r, 0x5000u) || !good(scene, 0x1500u)) return finish(); const uint32_t list = word(ram, r + 0x7Cu), n = std::min(word(ram, r + 0xCu), 800u), room = word(ram, scene + 4u) & 1023u; if (!good(list, 3200u)) return finish();
    float now[12]; for (uint32_t i = 0; i < 12u; ++i) { now[i] = real(ram, eye + 0x2C0u + i * 4u); if (!std::isfinite(now[i])) return finish(); }
    float turn = 0.0f, moved = 0.0f; for (int k = 0; k < 3; ++k) { turn += now[8 + k] * before[8 + k]; float a = 0.0f; for (int j = 0; j < 3; ++j) a += now[j * 4 + k] * now[j * 4 + 3] - before[j * 4 + k] * before[j * 4 + 3]; moved += a * a; }
    const bool cut = room != last || turn < 0.95f || moved > 150.0f * 150.0f; last = room; std::memcpy(before, now, sizeof before); if (cut) flames.clear(); for (Flame &f : flames) f.seen = false;
    for (uint32_t i = 0; i < n; ++i)
    {
        const uint32_t c = word(ram, list + i * 4u); if (!good(c, 0xB00u) || word(ram, c) != 0x157B70u || ram[c + 0x60u] != 7 || (ram[c + 0x6Cu] & 0x59u) || (word(ram, c + 0x210u) & 0xFFFFu)) continue;
        const uint32_t d = word(ram, c + 0x634u); if (!good(d, 0x40u) || word(ram, d + 12u) - word(ram, d + 8u) != 0x420u) continue;
        const float w[3] = {real(ram, c + 0x9Cu), real(ram, c + 0xACu), real(ram, c + 0xBCu)}, tall = real(ram, c + 0xA4u); if (!(tall > 0.5f && tall < 3.0f) || !std::isfinite(w[0] + w[1] + w[2])) continue;
        auto f = std::lower_bound(flames.begin(), flames.end(), c, [](const Flame &x, uint32_t y) { return x.at < y; }); if (f == flames.end() || f->at != c) { if (flames.size() == 64u) continue; f = flames.insert(f, {c, {}, 0.0f, cut ? 1.0f : 0.0f, false}); }
        std::memcpy(f->place, w, sizeof w); f->tall = tall; f->seen = true;
    }
    for (Flame &f : flames) f.on = std::clamp(f.on + (f.seen ? kStep : -kStep), 0.0f, 1.0f); std::erase_if(flames, [](const Flame &f) { return !f.seen && f.on <= 0.0f; });
    float first[kMost][3], sum[kMost][4]{}; int count = 0;
    for (const Flame &f : flames)                               // in the order of their addresses and by the first of each group: the groups stay the same from picture to picture
    {
        int to = -1; float least = 1e30f; for (int k = 0; k < count; ++k) { float d = 0.0f; for (int j = 0; j < 3; ++j) d += (first[k][j] - f.place[j]) * (first[k][j] - f.place[j]); if (d < least) { least = d; to = k; } }
        if (count < kMost && least > kNear * kNear) { to = count++; std::memcpy(first[to], f.place, sizeof f.place); } const float much = f.tall / 1.3f * f.on; for (int j = 0; j < 3; ++j) sum[to][j] += f.place[j] * much; sum[to][3] += much;
    }
    int k = 0; for (int i = 0; i < count; ++i) if (const float much = sum[i][3]; much > 0.0f) { for (int j = 0; j < 3; ++j) { out[k][j] = now[j * 4 + 3]; for (int m = 0; m < 3; ++m) out[k][j] += now[j * 4 + m] * sum[i][m] / much; } out[k++][3] = much; }
    return k;
}
void fromGame(const uint8_t *ram, uint32_t eye)
{
    static const char *const wish = std::getenv("PS2X_DYNLIGHT"), *const log = std::getenv("PS2X_DYNLOG"); static const bool on = !wish || std::atoi(wish) != 0; gsSources.on = on; if (!on && !log) return;
    float at[24][4]{}; const auto t0 = std::chrono::steady_clock::now(); float flame[24][4]{}; const int n = gsLight.fight ? effects(ram, eye, at) : 0, many = gsLight.fight ? 0 : candles(ram, eye, flame); const float took = std::chrono::duration<float, std::micro>(std::chrono::steady_clock::now() - t0).count();
    { std::lock_guard<std::mutex> l(gsSources.lock); gsSources.n = n; ++gsSources.ticks; std::memcpy(gsSources.at, at, sizeof at); for (uint32_t i = 0; i < 12u; ++i) gsSources.eye[i] = real(ram, eye + 0x2C0u + i * 4u); }
    { std::lock_guard<std::mutex> l(gsSources.lock); gsSources.candles = many; std::memcpy(gsSources.flame, flame, sizeof flame); }
    if (log) if (static std::FILE *const f = std::fopen(log, "w"); f)       // for replaying a recording: the camera and the places at each picture
    {
        std::fprintf(f, "%u %d %.1f %d", gsPresents.load(), gsLight.fight.load() ? 4 : 3, took, n); for (const float x : {gsLight.across.load(), gsLight.down.load(), gsLight.a.load(), gsLight.b.load(), gsLight.room[0].load(), gsLight.room[1].load(), gsLight.room[2].load(), gsLight.to[0].load(), gsLight.to[1].load(), gsLight.to[2].load(), gsLight.bright.load()}) std::fprintf(f, " %.9g", x);
        for (int i = 0; i < n; ++i) for (int j = 0; j < 3; ++j) std::fprintf(f, " %.6g", at[i][j]); for (const float x : gsSources.eye) std::fprintf(f, " %.9g", x); std::fprintf(f, " %d", gsSources.candles); for (int i = 0; i < gsSources.candles; ++i) for (const float x : gsSources.flame[i]) std::fprintf(f, " %.6g", x); std::fputc('\n', f); std::fflush(f);
    }
}
}

void playerLight(const uint8_t *ram)
{
    const int shade = std::clamp(playerSetting("shading", 0), 0, 2), lit = std::clamp(playerSetting("lamps", 0), 0, 4), lamps = lit > 2 ? lit - 2 : lit, soft = std::clamp(playerSetting("shadows", 0), 0, 2); const int sun = std::clamp(playerSetting("sun", 0), 0, 2); if (!ram || !(shade | lamps | soft | sun)) { gsLight.shade = gsLight.lamps = gsLight.soft = gsLight.sun = 0; return; }
    const uint32_t room = word(ram, 0x37F268u), eye = room ? word(ram, room + 0x94u) : 0u; if (!eye) { gsLight.shade = gsLight.lamps = gsLight.soft = gsLight.sun = 0; return; }
    const uint32_t scene = word(ram, 0x37FE78u);
    for (uint32_t i = 0; i < 3u; ++i) { const float v = scene ? real(ram, scene + 0x1460u + i * 4u) : 1.0f; gsLight.room[i] = v >= 0.0f && v <= 1.0f ? v : 1.0f; }       // the room's own light
    gsLight.across = real(ram, eye + 0x300u); gsLight.down = real(ram, eye + 0x314u); gsLight.a = real(ram, eye + 0x328u); gsLight.b = real(ram, eye + 0x32Cu); gsLight.shade = shade; gsLight.lamps = lamps; gsLight.soft = soft; gsLight.thrown = lit > 2; gsLight.bright = sun ? sunOf(ram, eye) : 0.0f; gsLight.sun = sun; gsLight.fight = word(ram, 0x381184u) == 4u; fromGame(ram, eye);
}
