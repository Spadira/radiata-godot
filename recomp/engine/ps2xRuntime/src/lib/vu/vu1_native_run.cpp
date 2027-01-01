// Runs a VU1 program through its translation (vunative/), when there is one for the code that is loaded.
// PS2X_VUNATIVE=0 turns it off. Unknown code is written to vu1code_<sum>.bin: give it to vunative/vutrans.py and rebuild.
#include "runtime/ps2_vu1.h"
#include "runtime/ps2_memory.h"
#include "../../../../vunative/vu1_native.h"
#include <cstdio>
#include <cstdlib>
#include <map>
#include <set>
#include <vector>

extern std::vector<uint8_t> *g_vu1LogPackets;
bool g_vu1Resumed = false;                                      // this run was started by MSCNT (goes on where the last one ended)
bool gsSoftResting();                                           // gs/gs_frontend.cpp: the picture being built will not be drawn

// Turbo: the drawing loop at 0x880 of these programs may be left out then. It only makes vertices; every run starts at a fixed address (MSCNT is not used).
// Never leave out the rest: 0x678 starts texture transfers the game makes once, others prepare data. PS2X_VU1TRACE=1 shows it for further programs.
// Returns where the loop ends, 0: has to run.
static uint32_t onlyDraws(uint64_t key, uint32_t pc)
{
    if (pc != 0x880u) return 0u;
    switch (static_cast<uint32_t>(key)) { case 0x38a88ee9u: case 0xd0747055u: return 0xf90u; case 0x90be4ee8u: case 0xd1d39428u: return 0x1040u; default: return 0u; }
}

// PS2X_VU1TRACE=1 (diagnosis): per entry point, what a program leaves behind besides the vertices it draws. Printed every 20000 runs.
struct Vu1Trace { uint64_t runs = 0, kicks = 0, empty = 0, resumed = 0; std::set<uint32_t> regs, ends; std::map<int, uint64_t> mem, vf; };
static std::map<std::pair<uint64_t, uint32_t>, Vu1Trace> s_trace; static Vu1Trace *s_now = nullptr; static uint64_t s_kicksNow = 0;
static void traceKick(const uint8_t *d, uint32_t bytes)
{
    ++s_kicksNow; uint32_t at = 0;
    while (at + 16u <= bytes)
    {
        uint64_t lo, hi; std::memcpy(&lo, d + at, 8); std::memcpy(&hi, d + at + 8, 8); at += 16u; const uint32_t loops = lo & 0x7fffu, f = lo >> 58 & 3u, n = lo >> 60 ? lo >> 60 : 16u;
        if (f == 0u) for (uint32_t i = 0; i < loops * n && at + 16u <= bytes; ++i, at += 16u) { const uint32_t r = hi >> (i % n * 4u) & 15u; if (r == 14u) s_now->regs.insert(d[at + 8] & 0x7fu); else if (r > 5u && r != 13u && r != 12u) s_now->regs.insert(0x100u + r); }
        else at += (f == 1u ? (loops * n + 1u) / 2u : loops) * 16u;
    }
}

// One packet: GIF tags up to the one with the end bit. It starts anywhere in data memory and may wrap around.
static void vu1Kick(void *owner, uint32_t qword)
{
    PS2Memory &memory = *static_cast<PS2Memory *>(owner); const uint8_t *data = memory.getVU1Data(); const uint32_t start = qword & 0x3ffu; uint32_t size = 0u;
    for (;;)
    {
        uint64_t tag; std::memcpy(&tag, data + ((start + size) & 0x3ffu) * 16u, 8);
        const uint32_t loops = (uint32_t)tag & 0x7fffu, format = (uint32_t)(tag >> 58) & 3u, regs = (tag >> 60) != 0u ? (uint32_t)(tag >> 60) : 16u;
        size += 1u + (format == 0u ? loops * regs : format == 1u ? (loops * regs + 1u) / 2u : loops);
        if ((tag >> 15 & 1u) != 0u || size >= 1024u) break;
    }
    if (size > 1024u) size = 1024u;
    static std::vector<uint8_t> wrapped; const uint8_t *packet = data + start * 16u;
    if (start + size > 1024u) { wrapped.resize(size * 16u); const uint32_t first = (1024u - start) * 16u; std::memcpy(wrapped.data(), packet, first); std::memcpy(wrapped.data() + first, data, size * 16u - first); packet = wrapped.data(); }
    const uint32_t bytes = size * 16u;
    if (g_vu1LogPackets != nullptr) { const uint8_t *n = reinterpret_cast<const uint8_t *>(&bytes); g_vu1LogPackets->insert(g_vu1LogPackets->end(), n, n + 4); g_vu1LogPackets->insert(g_vu1LogPackets->end(), packet, packet + bytes); }
    if (s_now != nullptr) traceKick(packet, bytes);
    memory.submitGifPacket(GifPathId::Path1, packet, bytes);
}

bool VU1Interpreter::runNative(uint8_t *vuData, PS2Memory *memory)
{
    static const bool s_on = [] { const char *e = std::getenv("PS2X_VUNATIVE"); return e == nullptr || e[0] != '0'; }();
    if (!s_on) return false;
    static uint64_t s_key = 0u; static uint64_t s_generation = ~0ull; static Vu1Program s_program{nullptr, nullptr};
    if (memory->getVU1CodeGeneration() != s_generation)
    {
        s_generation = memory->getVU1CodeGeneration(); s_program = vu1Find(memory->getVU1Code());
        static std::set<uint64_t> s_unknown;
        const uint64_t key = s_key = vu1CodeKey(memory->getVU1Code());
        if (s_program.run == nullptr && s_unknown.insert(key).second && s_unknown.size() <= 64u)
        {
            char name[64]; std::snprintf(name, sizeof name, "vu1code_%016llx.bin", (unsigned long long)key); std::fprintf(stderr, "[vunative] no translation for %s\n", name); std::fflush(stderr);
            if (std::FILE *f = std::fopen(name, "wb")) { std::fwrite(memory->getVU1Code(), 1, 16384, f); std::fclose(f); }
        }
    }
    if (s_program.run == nullptr) return false;
    if (const uint32_t end = onlyDraws(s_key, m_state.pc); end != 0u && gsSoftResting()) { m_state.pc = end; m_state.ebit = false; m_state.haltAfterDelaySlot = false; return true; }
    Vu1Native c{m_state.vf, m_state.vi, m_state.acc, m_state.q, m_state.p, m_state.i, m_state.r, m_state.pc, m_state.mac, m_state.clip, m_state.top, m_state.itop, vuData, vu1Kick, memory};
    const unsigned mode = _mm_getcsr(); _mm_setcsr(0x1f80u | 0x6000u | 0x8040u);
    static const bool s_tracing = std::getenv("PS2X_VU1TRACE") != nullptr; static std::vector<uint8_t> before(16384); float vfBefore[32][4]; uint32_t entry = m_state.pc;
    if (s_tracing) { s_now = &s_trace[{s_key, entry}]; s_kicksNow = 0; std::memcpy(before.data(), vuData, 16384); std::memcpy(vfBefore, m_state.vf, sizeof vfBefore); }
    const bool full = vu1Run(s_program, c);
    if (s_tracing)
    {
        Vu1Trace &t = *s_now; ++t.runs; t.ends.insert(c.pc); t.resumed += g_vu1Resumed; t.kicks += s_kicksNow; t.empty += s_kicksNow == 0u;
        for (int q = 0; q < 1024; ++q) if (std::memcmp(before.data() + q * 16, vuData + q * 16, 16) != 0) ++t.mem[q];
        for (int r = 1; r < 32; ++r) if (std::memcmp(vfBefore[r], &m_state.vf[r], 16) != 0) ++t.vf[r];
        s_now = nullptr; static uint64_t n = 0;
        if (++n % 20000u == 0u)
        {
            std::fprintf(stderr, "\n[vu1trace] after %llu\n", (unsigned long long)n);
            for (auto &[id, x] : s_trace)
            {
                std::fprintf(stderr, "[vu1trace] %08x@%04x runs %llu kicks %llu nokick %llu resumed %llu regs", (unsigned)(id.first), id.second, (unsigned long long)x.runs, (unsigned long long)x.kicks, (unsigned long long)x.empty, (unsigned long long)x.resumed);
                for (uint32_t r : x.regs) std::fprintf(stderr, " %x", r);
                std::fprintf(stderr, " ends"); for (uint32_t e : x.ends) std::fprintf(stderr, " %x", e);
                std::fprintf(stderr, " mem"); int a = -2, b = -2; for (auto &[q, k] : x.mem) { if (q != b + 1) { if (a >= 0) std::fprintf(stderr, " %x-%x", a, b); a = q; } b = q; } if (a >= 0) std::fprintf(stderr, " %x-%x", a, b);
                std::fprintf(stderr, " vf %zu\n", x.vf.size());
            }
            std::fflush(stderr);
        }
    }
    _mm_setcsr(mode);
    m_state.q = c.q; m_state.p = c.p; m_state.i = c.i; m_state.r = c.r; m_state.pc = c.pc; m_state.mac = c.mac; m_state.clip = c.clip; m_workingClip = c.clip;
    if (full) { m_state.ebit = false; m_state.haltAfterDelaySlot = false; return true; }
    static std::set<uint32_t> s_missing;
    if (s_missing.insert(c.pc).second) { std::fprintf(stderr, "[vunative] no entry at 0x%04x, the interpreter goes on\n", c.pc); std::fflush(stderr); }
    return false;
}
