// Records the GS input (GIF packets, display registers, vsyncs) of a range of presents.
//
//   PS2X_GSDUMP=<first present>:<number of presents>[,<first>:<number>...]
//   PS2X_GSDUMP=ask   four presents each time a file gsdump.req appears in the run folder (it is deleted)
//
// Each range writes gsrec_p<first>.bin into the run directory; tools/gsrec2gs.py turns it into a
// PCSX2 .gs dump. File: "GSRC", 4 MiB of GS memory, 8 KiB of privileged registers, then the
// records of the .gs format (0 = packet, 1 = vsync, 3 = privileged registers).
#pragma once
#include "runtime/ps2_memory.h"
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <utility>
#include <vector>

class GsRecorder
{
public:
    static GsRecorder &get() { static GsRecorder r; return r; }

    bool active() const { return m_file != nullptr; }
    void shadow(uint8_t reg, uint64_t value) { if (m_wanted) { m_reg[reg] = value; m_seen[reg] = true; } }

    void packet(const uint8_t *data, uint32_t size)
    {
        if (!m_file) return;
        const uint8_t head[2] = {0u, 3u};                 // transfer, all paths merged into path 3
        size &= ~15u;
        std::fwrite(head, 1, 2, m_file);
        std::fwrite(&size, 4, 1, m_file);
        std::fwrite(data, 1, size, m_file);
    }

    // An upload that did not come as a GIF packet, written as one.
    void upload(const uint64_t (&setup)[4], const uint8_t *data, uint32_t size)
    {
        if (!m_file) return;
        static const uint64_t regs[4] = {0x50u, 0x51u, 0x52u, 0x53u};
        std::vector<uint64_t> p = {4ull | (1ull << 60), 0xEull};
        for (int i = 0; i < 4; ++i) { p.push_back(setup[i]); p.push_back(regs[i]); }
        packet(reinterpret_cast<const uint8_t *>(p.data()), (uint32_t)(p.size() * 8u));
        for (uint32_t at = 0u; at < size;)
        {
            const uint32_t qw = (size - at + 15u) / 16u, n = qw > 0x7FFFu ? 0x7FFFu : qw;
            std::vector<uint8_t> image(16u + n * 16u, 0u);
            const uint64_t tag = n | 0x8000ull | (2ull << 58);
            std::memcpy(image.data(), &tag, 8u);
            std::memcpy(image.data() + 16u, data + at, (size - at) < n * 16u ? (size - at) : n * 16u);
            packet(image.data(), (uint32_t)image.size());
            at += n * 16u;
        }
    }

    // True when the caller must hand over a snapshot through start().
    bool present(const GSRegisters &priv)
    {
        ++m_presents;
        if (m_file)
        {
            writePriv(priv, true);
            const uint8_t v[2] = {1u, (uint8_t)((priv.csr.load() >> 13) & 1u)};
            std::fwrite(v, 1, 2, m_file);
            if (m_presents >= m_end)
            {
                std::fprintf(stderr, "[gsrec] finished at present %llu, %ld bytes\n", m_presents, std::ftell(m_file));
                std::fclose(m_file); m_file = nullptr;
            }
        }
        if (!m_file)
            if (m_ask && std::remove("gsdump.req") == 0) { m_end = m_presents + 4u; return true; }
            for (auto &r : m_ranges) if (r.first == m_presents) { m_end = r.first + r.second; return true; }
        return false;
    }

    void start(const std::vector<uint8_t> &vram, const GSRegisters &priv)
    {
        char name[64]; std::snprintf(name, sizeof name, "gsrec_p%llu.bin", m_presents);
        m_file = std::fopen(name, "wb");
        if (!m_file) return;
        std::vector<uint8_t> mem(vram); mem.resize(4u << 20);
        std::fwrite("GSRC", 1, 4, m_file);
        std::fwrite(mem.data(), 1, mem.size(), m_file);
        writePriv(priv, false);
        // Everything the game set before the range: one A+D packet with the last value of each register.
        std::vector<uint64_t> p = {0ull, 0xEull};
        for (uint32_t i = 0; i < 0x50u; ++i)              // state registers only: no vertices, no transfer start
            if (m_seen[i] && !(i >= 0x02u && i <= 0x05u) && !(i >= 0x0Cu && i <= 0x0Du) && i != 0x0Fu && i != 0x3Fu)
            { p.push_back(m_reg[i]); p.push_back(i); }
        p[0] = (p.size() / 2u - 1u) | 0x8000ull | (1ull << 60);
        packet(reinterpret_cast<const uint8_t *>(p.data()), (uint32_t)(p.size() * 8u));
        std::fprintf(stderr, "[gsrec] %s from present %llu, %zu registers\n", name, m_presents, p.size() / 2u - 1u);
    }

private:
    GsRecorder()
    {
        const char *e = std::getenv("PS2X_GSDUMP");
        if (e && std::strcmp(e, "ask") == 0) { m_ask = m_wanted = true; return; }
        while (e && *e)
        {
            char *n = nullptr; const unsigned long long a = std::strtoull(e, &n, 10);
            const unsigned long long b = (*n == ':') ? std::strtoull(n + 1, &n, 10) : 2ull;
            m_ranges.push_back({a, b});
            e = (*n == ',') ? n + 1 : nullptr;
        }
        m_wanted = !m_ranges.empty();
    }

    void writePriv(const GSRegisters &r, bool tagged)
    {
        std::vector<uint8_t> b(8192u, 0u);
        const std::pair<uint32_t, uint64_t> v[] = {
            {0x00u, r.pmode}, {0x10u, r.smode1}, {0x20u, r.smode2}, {0x30u, r.srfsh}, {0x40u, r.synch1}, {0x50u, r.synch2},
            {0x60u, r.syncv}, {0x70u, r.dispfb1}, {0x80u, r.display1}, {0x90u, r.dispfb2}, {0xA0u, r.display2}, {0xB0u, r.extbuf},
            {0xC0u, r.extdata}, {0xD0u, r.extwrite}, {0xE0u, r.bgcolor}, {0x1000u, r.csr.load()}, {0x1010u, r.imr},
            {0x1040u, r.busdir}, {0x1080u, r.siglblid}};
        for (const auto &x : v) std::memcpy(b.data() + x.first, &x.second, 8u);
        const uint8_t t = 3u;
        if (tagged) std::fwrite(&t, 1, 1, m_file);
        std::fwrite(b.data(), 1, b.size(), m_file);
    }

    bool m_wanted = false, m_ask = false;
    std::vector<std::pair<unsigned long long, unsigned long long>> m_ranges;
    std::FILE *m_file = nullptr;
    unsigned long long m_presents = 0ull, m_end = 0ull;
    uint64_t m_reg[256] = {};
    bool m_seen[256] = {};
};
