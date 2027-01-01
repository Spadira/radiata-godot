// check LOG...  runs every recorded VU1 run (PS2X_VU1LOG) through the translated programs and compares registers, memory and packets.
#include "vu1_native.h"
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <map>
#include <string>
#include <vector>
struct State { float vf[32][4]; int32_t vi[16]; float acc[4]; float q, p, i; uint32_t r, pc, mac, clip, status; uint64_t cycles; bool b[6]; uint32_t top, itop; bool bp; uint32_t bt, bd; };
struct Run { uint32_t pc, top, itop, code; std::vector<uint8_t> b, m0, a, m1, p; };
struct Kicks { uint8_t *mem; std::vector<uint8_t> out; };
static void kick(void *o, uint32_t qw)                          // one packet: tags up to the one with EOP
{
    Kicks &k = *(Kicks *)o; uint32_t at = qw & 0x3ff; const size_t head = k.out.size(); k.out.resize(head + 4);
    for (int guard = 0; guard < 1024; ++guard)
    {
        uint64_t lo; std::memcpy(&lo, k.mem + at * 16, 8); const uint32_t n = lo & 0x7fff, f = lo >> 58 & 3; uint32_t reg = (uint32_t)(lo >> 60); if (!reg) reg = 16;
        uint32_t len = 1 + (f == 0 ? n * reg : f == 1 ? (n * reg + 1) / 2 : n); if (len > 1024) len = 1024;
        for (uint32_t q = 0; q < len; ++q, at = (at + 1) & 0x3ff) k.out.insert(k.out.end(), k.mem + at * 16, k.mem + at * 16 + 16);
        if (lo >> 15 & 1) break;
    }
    const uint32_t size = (uint32_t)(k.out.size() - head - 4); std::memcpy(&k.out[head], &size, 4);
}
int main(int argc, char **argv)
{
    std::map<uint32_t, std::string> names; std::map<uint32_t, Vu1Program> programs; std::vector<Run> runs; int rounds = std::getenv("ROUNDS") ? std::atoi(std::getenv("ROUNDS")) : 1;
    for (int n = 1; n < argc; ++n)
    {
        std::string arg = argv[n]; const size_t eq = arg.find('='); if (eq != std::string::npos) { const uint32_t code = (uint32_t)std::strtoul(arg.c_str(), nullptr, 16); names[code] = arg.substr(eq + 1); static uint8_t image[16384];
            if (std::FILE *g = std::fopen(names[code].c_str(), "rb")) { if (std::fread(image, 1, 16384, g) == 16384) programs[code] = vu1Find(image); std::fclose(g); } continue; }
        std::FILE *f = std::fopen(argv[n], "rb"); uint32_t h[8];
        while (f && std::fread(h, 4, 8, f) == 8)
        {
            Run r{h[1], h[2], h[3], h[4]}; r.b.resize(h[5]); r.m0.resize(16384); r.a.resize(h[5]); r.m1.resize(16384); r.p.resize(h[6]);
            if (std::fread(r.b.data(), 1, h[5], f) != h[5] || std::fread(r.m0.data(), 1, 16384, f) != 16384 || std::fread(r.a.data(), 1, h[5], f) != h[5] || std::fread(r.m1.data(), 1, 16384, f) != 16384 || std::fread(r.p.data(), 1, h[6], f) != h[6]) break;
            runs.push_back(std::move(r));
        }
        if (f) std::fclose(f);
    }
    _mm_setcsr(0x1f80u | 0x6000u | 0x8040u);
    std::map<std::string, int> why; std::map<uint32_t, std::pair<int, int>> perPc; int good = 0, shown = 0; alignas(16) static uint8_t mem[16384]; double secs = 0;
    for (int round = 0; round < rounds; ++round) for (size_t n = 0; n < runs.size(); ++n)
    {
        Run &r = runs[n]; Vu1Program fn = programs[r.code]; if (std::getenv("NOTAIL")) fn.tail = nullptr;
        if (!fn.run) { ++why["unknown program"]; continue; }
        State s; std::memcpy(&s, r.b.data(), sizeof s); std::memcpy(mem, r.m0.data(), 16384); Kicks k{mem, {}}; k.out.reserve(65536);
        Vu1Native c{s.vf, s.vi, s.acc, s.q, s.p, s.i, s.r, r.pc, s.mac, s.clip, r.top, r.itop, mem, kick, &k};
        const auto t0 = std::chrono::steady_clock::now(); const bool full = vu1Run(fn, c); secs += std::chrono::duration<double>(std::chrono::steady_clock::now() - t0).count();
        const State &w = *(const State *)r.a.data(); char d[160] = "";
        if (!full) std::snprintf(d, sizeof d, "no code for %04x", c.pc);
        for (int i = 0; i < 16 && !*d; ++i) if (s.vi[i] != w.vi[i]) std::snprintf(d, sizeof d, "vi%d is %d, not %d", i, s.vi[i], w.vi[i]);
        if (!*d && std::memcmp(mem, r.m1.data(), 16384)) { int at = 0; while (mem[at] == r.m1[at]) ++at; float x, y; std::memcpy(&x, mem + (at & ~3), 4); std::memcpy(&y, &r.m1[at & ~3], 4); std::snprintf(d, sizeof d, "memory %03x.%c is %.9g, not %.9g", at / 16, "xyzw"[at / 4 % 4], x, y); }
        if (*d && std::getenv("DIFFS") && shown < 1)
        {
            std::printf("   pc %04x / %04x, clip %x/%x, q %g/%g, p %g/%g\n", c.pc, w.pc, c.clip, w.clip, c.q, w.q, c.p, w.p);
            for (int i = 0; i < 16; ++i) std::printf("   vi%d %d/%d\n", i, s.vi[i], w.vi[i]);
            for (int i = 0; i < 32; ++i) if (std::memcmp(s.vf[i], w.vf[i], 16)) std::printf("   vf%d %g %g %g %g / %g %g %g %g\n", i, s.vf[i][0], s.vf[i][1], s.vf[i][2], s.vf[i][3], w.vf[i][0], w.vf[i][1], w.vf[i][2], w.vf[i][3]);
        }
        if (*d && std::getenv("DIFFS") && shown < 3) for (int q = 0; q < 4096; ++q) { uint32_t x, y, o; std::memcpy(&x, mem + q * 4, 4); std::memcpy(&y, &r.m1[q * 4], 4); std::memcpy(&o, &r.m0[q * 4], 4); if (x != y) std::printf("   %03x.%c %08x, recorded %08x, before %08x\n", q / 4, "xyzw"[q & 3], x, y, o); }
        if (!*d && k.out != r.p) { size_t at = 0; while (at < k.out.size() && at < r.p.size() && k.out[at] == r.p[at]) ++at; std::snprintf(d, sizeof d, "packets: %zu bytes, not %zu, first at %zu", k.out.size(), r.p.size(), at); }
        for (int i = 0; i < 128 && !*d; ++i) if (std::memcmp(&s.vf[i / 4][i % 4], &w.vf[i / 4][i % 4], 4)) std::snprintf(d, sizeof d, "vf%d.%c is %.9g, not %.9g", i / 4, "xyzw"[i % 4], s.vf[i / 4][i % 4], w.vf[i / 4][i % 4]);
        if (!*d && (c.clip != w.clip)) std::snprintf(d, sizeof d, "clip %06x, not %06x", c.clip, w.clip);
        if (!*d && (std::memcmp(&c.q, &w.q, 4) || std::memcmp(&c.p, &w.p, 4))) std::snprintf(d, sizeof d, "q %.9g p %.9g, not %.9g %.9g", c.q, c.p, w.q, w.p);
        if (!*d && c.pc != w.pc) std::snprintf(d, sizeof d, "pc %04x, not %04x", c.pc, w.pc);
        if (round) continue;
        ++perPc[r.pc].second; if (!*d) { ++good; ++perPc[r.pc].first; continue; }
        std::string key = d; key = key.substr(0, key.find(" is ")); ++why[key]; if (shown++ < 12) std::printf("  run %zu at %04x of %s: %s\n", n, r.pc, names[r.code].c_str(), d);
    }
    std::printf("%d of %zu runs identical; %.2f us per run\n", good, runs.size(), secs * 1e6 / (runs.size() * rounds + 1e-9));
    for (auto &[pc, g] : perPc) std::printf("  %04x: %d of %d\n", pc, g.first, g.second);
    int m = 0; for (auto &[k, v] : why) if (m++ < 30) std::printf("  %d x %s\n", v, k.c_str());
}
