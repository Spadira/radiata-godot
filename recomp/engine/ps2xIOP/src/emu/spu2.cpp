#include "spu2.h"

#include <algorithm>
#include <cstring>

namespace ps2x::iop::emu
{
    namespace
    {
        int32_t clamp16(int32_t v) { return std::clamp(v, -32768, 32767); }

        // Shared by the voice envelopes and the volume sweeps.
        void slide(int32_t &level, uint32_t &wait, uint32_t shift, uint32_t step, bool down, bool exponential)
        {
            if (wait > 1u) { --wait; return; }
            uint32_t cycles = 1u << (shift > 11u ? shift - 11u : 0u);
            int32_t delta = (down ? -8 + int32_t(step) : 7 - int32_t(step)) * (1 << (shift < 11u ? 11u - shift : 0u));
            if (exponential && !down && level > 0x6000) cycles *= 4u;
            if (exponential && down) delta = (delta * level) >> 15;
            level = std::clamp(level + delta, 0, 0x7FFF);
            wait = cycles;
        }
        constexpr uint32_t kAttr = 0x19A, kIrqa = 0x19C, kKon = 0x1A0, kKoff = 0x1A4, kTsa = 0x1A8, kData = 0x1AC, kAdmas = 0x1B0;
        constexpr uint32_t kVoiceAddr = 0x1C0, kEsa = 0x2E0, kEea = 0x33C, kEndx = 0x340, kStatx = 0x344;
    }

    void Spu2::reset() { std::memset(this, 0, sizeof *this); m_core[0].noise = m_core[1].noise = 1u; }

    uint32_t Spu2::voicesOn() const
    {
        uint32_t n = 0;
        for (const Core &c : m_core) for (const Voice &v : c.v) n += v.env.phase != 0;
        return n;
    }

    uint16_t Spu2::read(uint32_t o)
    {
        o &= 0x7FEu;
        if (o >= 0x760u) return m_misc[(o - 0x760u) / 2];
        const int c = o >> 10; const uint32_t r = o & 0x3FEu;
        if (r < 0x180u)
        {
            const Voice &v = m_core[c].v[r >> 4];
            if ((r & 15u) == 10u) return uint16_t(v.env.level);
            if ((r & 15u) == 12u) return uint16_t(v.sweep[0]);
            if ((r & 15u) == 14u) return uint16_t(v.sweep[1]);
        }
        if (r >= kVoiceAddr && r < kEsa && (r - kVoiceAddr) % 12u >= 8u)
        {
            const uint32_t at = m_core[c].v[(r - kVoiceAddr) / 12u].nax;
            return (r - kVoiceAddr) % 12u == 8u ? uint16_t(at >> 16) : uint16_t(at);
        }
        if (r == kStatx) return m_core[c].streamOn ? 0x480u : (m_reg[c][kAttr / 2] & 0x8000u ? 0x80u : 0u);
        return m_reg[c][r / 2];
    }

    void Spu2::write(uint32_t o, uint16_t value)
    {
        o &= 0x7FEu;
        if (o >= 0x760u) { m_misc[(o - 0x760u) / 2] = value; return; }
        const int c = o >> 10; const uint32_t r = o & 0x3FEu;
        Core &core = m_core[c];
        m_reg[c][r / 2] = value;
        if (r == kKon || r == kKon + 2u)
        {
            const int base = r == kKon ? 0 : 16;
            for (int i = 0; i < 16 && base + i < 24; ++i)
                if (value >> i & 1)
                {
                    Voice &v = core.v[base + i]; const uint32_t a = kVoiceAddr + (base + i) * 12u;
                    std::memset(v.pcm, 0, sizeof v.pcm); v.hist[0] = v.hist[1] = 0;
                    v.nax = addr(c, a) & ~7u; v.pos = 28; v.frac = 0; v.loopSet = 0; v.env = {0, 0, 1};
                    m_reg[c][(base ? kEndx + 2u : kEndx) / 2] &= uint16_t(~(1u << i));
                }
        }
        else if (r == kKoff || r == kKoff + 2u)
        {
            const int base = r == kKoff ? 0 : 16;
            for (int i = 0; i < 16 && base + i < 24; ++i)
                if ((value >> i & 1) && core.v[base + i].env.phase) { core.v[base + i].env.phase = 4; core.v[base + i].env.wait = 0; }
        }
        else if (r == kData)
        {
            const uint32_t at = addr(c, kTsa); m_ram[at] = value;
            m_reg[c][kTsa / 2] = uint16_t((at + 1u) >> 16); m_reg[c][kTsa / 2 + 1] = uint16_t(at + 1u);
        }
        else if (r == kAdmas && value == 0) core.streamOn = 0;
        else if (r == kEndx || r == kEndx + 2u) m_reg[c][r / 2] = 0;
        else if (r == kEsa || r == kEsa + 2u) core.revPos = 0;
        else if (r >= kVoiceAddr && r < kEsa && ((r - kVoiceAddr) % 12u & ~2u) == 4u) core.v[(r - kVoiceAddr) / 12u].loopSet = 1;
        else if (r < 0x180u && (r & 15u) < 4u && !(value & 0x8000u)) core.v[r >> 4].sweep[(r & 15u) / 2] = int16_t(value << 1);
    }

    bool Spu2::dma(int c, uint8_t *ram, uint32_t address, uint32_t bytes, bool toSpu)
    {
        Core &core = m_core[c];
        if (m_reg[c][kAdmas / 2] & 7u)
        {
            core.streamAddr = address; core.streamLeft = bytes; core.streamWrite = toSpu; core.streamOn = 1;
            return false;
        }
        uint32_t at = addr(c, kTsa);
        for (uint32_t i = 0; i + 1u < bytes; i += 2u, at = (at + 1u) & 0xFFFFFu)
        {
            uint8_t *p = ram + ((address + i) & 0x1FFFFFu);
            if (toSpu) std::memcpy(&m_ram[at], p, 2); else std::memcpy(p, &m_ram[at], 2);
        }
        m_reg[c][kTsa / 2] = uint16_t(at >> 16); m_reg[c][kTsa / 2 + 1] = uint16_t(at);
        return true;
    }

    void Spu2::touch(uint32_t at, uint32_t &irq) const
    {
        for (int c = 0; c < 2; ++c)
            if ((m_reg[c][kAttr / 2] & 0x40u) && (addr(c, kIrqa) & ~7u) == (at & ~7u)) irq |= 4u;
    }

    void Spu2::decode(int c, int n, uint32_t &irq)
    {
        static constexpr int32_t kF[5][2] = {{0, 0}, {60, 0}, {115, -52}, {98, -55}, {122, -60}};
        Voice &v = m_core[c].v[n]; const uint32_t regs = kVoiceAddr + n * 12u;
        touch(v.nax, irq);
        const uint16_t head = m_ram[v.nax];
        const uint32_t shift = std::min(head & 15u, 12u), filter = std::min(head >> 4 & 15u, 4u), flags = head >> 8;
        std::memmove(v.pcm, v.pcm + 28, 4 * sizeof v.pcm[0]);
        for (int i = 0; i < 28; ++i)
        {
            const uint16_t w = m_ram[(v.nax + 1u + i / 4) & 0xFFFFFu];
            const int32_t s = int16_t(uint16_t(w >> (i % 4 * 4)) << 12) >> shift;
            const int32_t x = clamp16(s + ((v.hist[0] * kF[filter][0] + v.hist[1] * kF[filter][1] + 32) >> 6));
            v.hist[1] = v.hist[0]; v.hist[0] = x; v.pcm[4 + i] = int16_t(x);
        }
        if ((flags & 4u) && !v.loopSet) { m_reg[c][(regs + 4u) / 2] = uint16_t(v.nax >> 16); m_reg[c][(regs + 6u) / 2] = uint16_t(v.nax); }
        v.nax = (v.nax + 8u) & 0xFFFFFu;
        if (flags & 1u)
        {
            m_reg[c][(n < 16 ? kEndx : kEndx + 2u) / 2] |= uint16_t(1u << (n & 15));
            v.nax = addr(c, regs + 4u) & ~7u;
            if (!(flags & 2u)) { v.env.phase = 0; v.env.level = 0; }
        }
    }

    int32_t Spu2::volume(uint16_t reg, int32_t &level, uint32_t &wait)
    {
        if (reg & 0x8000u)
        {
            int32_t l = std::abs(level) & 0x7FFF;
            slide(l, wait, reg >> 2 & 31u, reg & 3u, reg & 0x2000u, reg & 0x4000u);
            level = reg & 0x1000u ? -l : l;
        }
        else level = int16_t(reg << 1);
        return level;
    }

    int32_t Spu2::voice(int c, int n, int32_t previous, uint32_t &irq)
    {
        Core &core = m_core[c]; Voice &v = core.v[n]; const uint16_t *r = &m_reg[c][n * 8];
        if (!v.env.phase) return v.out = 0;
        while (v.pos >= 28)
        {
            v.pos -= 28; decode(c, n, irq);
            if (!v.env.phase) return v.out = 0;
        }
        int32_t s;
        if (mask(c, 0x184) >> n & 1) s = int16_t(core.noise);
        else
        {
            // Four-point interpolation between the two middle samples.
            const int16_t *p = v.pcm + v.pos; const float t = float(v.frac) / 4096.f;
            const float a = p[0], b = p[1], d = p[2], e = p[3];
            s = clamp16(int32_t(b + .5f * t * (d - a + t * (2.f * a - 5.f * b + 4.f * d - e + t * (3.f * (b - d) + e - a)))));
        }
        uint32_t pitch = r[2];
        if (n && (mask(c, 0x180) >> n & 1)) pitch = uint32_t(int32_t(int16_t(pitch)) * (previous + 0x8000) >> 15) & 0xFFFFu;
        v.frac += std::min(pitch, 0x3FFFu); v.pos += int32_t(v.frac >> 12); v.frac &= 0xFFFu;

        const uint32_t a1 = r[3], a2 = r[4]; Envelope &e = v.env;
        const int32_t sustain = int32_t(((a1 & 15u) + 1u) << 11);
        const int32_t level = e.level;
        switch (e.phase)
        {
        case 1: slide(e.level, e.wait, a1 >> 10 & 31u, a1 >> 8 & 3u, false, a1 >> 15); if (e.level >= 0x7FFF) { e.phase = 2; e.wait = 0; } break;
        case 2: slide(e.level, e.wait, a1 >> 4 & 15u, 0u, true, true); if (e.level <= sustain) { e.phase = 3; e.wait = 0; } break;
        case 3: slide(e.level, e.wait, a2 >> 8 & 31u, a2 >> 6 & 3u, a2 >> 14 & 1u, a2 >> 15); break;
        case 4: slide(e.level, e.wait, a2 & 31u, 0u, true, a2 >> 5 & 1u); if (e.level <= 0) e.phase = 0; break;
        }
        return v.out = s * level >> 15;
    }

    void Spu2::reverb(int c)
    {
        Core &k = m_core[c];
        const uint32_t start = addr(c, kEsa), end = (uint32_t(m_reg[c][kEea / 2] & 15u) << 16) | 0xFFFFu;
        if (end <= start) { k.revOut[0] = k.revOut[1] = 0; return; }
        const uint32_t size = end - start + 1u;
        auto at = [&](uint32_t reg, int32_t off = 0) -> uint32_t { return start + uint32_t((uint64_t(addr(c, reg)) + k.revPos + size + off) % size); };
        auto rd = [&](uint32_t reg, int32_t off = 0) { return int32_t(int16_t(m_ram[at(reg, off)])); };
        auto wr = [&](uint32_t reg, int32_t x) { if (m_reg[c][kAttr / 2] & 0x80u) m_ram[at(reg)] = uint16_t(clamp16(x)); };
        auto vol = [&](int i) { return int32_t(int16_t(m_misc[(0x14 + c * 0x28) / 2 + i])); };
        const int32_t iir = vol(0), wall = vol(5), apf1 = vol(6), apf2 = vol(7);
        const uint32_t d1 = addr(c, 0x2E4), d2 = addr(c, 0x2E8);
        for (int s = 0; s < 2; ++s)
        {
            const uint32_t o = s * 4u;
            const int32_t in = k.revIn[s] / 2 * vol(8 + s) >> 15;
            const int32_t same = rd(0x2EC + o, -1), diff = rd(0x30C + o, -1);
            const int32_t ns = same + ((clamp16(in + (rd(0x304 + o) * wall >> 15)) - same) * iir >> 15);
            const int32_t nd = diff + ((clamp16(in + (rd(0x324 + (4u - o)) * wall >> 15)) - diff) * iir >> 15);
            wr(0x2EC + o, ns); wr(0x30C + o, nd);
            int32_t x = clamp16((rd(0x2F4 + o) * vol(1) >> 15) + (rd(0x2FC + o) * vol(2) >> 15) + (rd(0x314 + o) * vol(3) >> 15) + (rd(0x31C + o) * vol(4) >> 15));
            int32_t f = rd(0x32C + o, -int32_t(d1 % size));
            int32_t y = clamp16(x - (f * apf1 >> 15)); wr(0x32C + o, y); x = clamp16((y * apf1 >> 15) + f);
            f = rd(0x334 + o, -int32_t(d2 % size));
            y = clamp16(x - (f * apf2 >> 15)); wr(0x334 + o, y); x = clamp16((y * apf2 >> 15) + f);
            k.revPrev[s] = k.revOut[s]; k.revOut[s] = x; k.revIn[s] = 0;
        }
        k.revPos = (k.revPos + 1u) % size;
    }

    void Spu2::step(uint8_t *ram, int16_t out[2], uint32_t &irq)
    {
        int32_t from[2] = {0, 0}; // core 0's output is core 1's external input
        const uint32_t p = m_pos & 0x1FFu;
        for (int c = 0; c < 2; ++c)
        {
            Core &k = m_core[c]; const uint16_t *r = m_reg[c]; const uint16_t *g = m_misc + c * 0x14;
            if (k.streamOn && !(p & 0xFFu))
            {
                // The half of the buffer that is not being played.
                const uint32_t half = p ^ 0x100u, base = k.streamWrite ? 0x2000u + c * 0x400u : addr(c, kTsa) & ~0x3FFu;
                for (int s = 0; s < 2; ++s)
                    for (uint32_t i = 0; i < 0x100u; ++i)
                    {
                        uint8_t *q = ram + ((k.streamAddr + s * 0x200u + i * 2u) & 0x1FFFFFu);
                        uint16_t &w = m_ram[base + s * 0x200u + half + i];
                        if (k.streamWrite) std::memcpy(&w, q, 2); else std::memcpy(q, &w, 2);
                    }
                k.streamAddr += 0x400u; k.streamLeft -= std::min(k.streamLeft, 0x400u);
                if (!k.streamLeft) { k.streamOn = 0; irq |= 1u << c; }
            }
            if (!k.noiseWait--) // simple shift register; the rate follows ATTR bits 8-13
            {
                k.noiseWait = std::max(1u, (0x8000u >> (r[kAttr / 2] >> 10 & 15u)) / (4u + (r[kAttr / 2] >> 8 & 3u)));
                const uint32_t n = k.noise; k.noise = (n << 1 | ((n >> 15 ^ n >> 12 ^ n >> 11 ^ n >> 10 ^ 1u) & 1u)) & 0xFFFFu;
            }
            const uint32_t dry[2] = {mask(c, 0x188), mask(c, 0x190)}, wet[2] = {mask(c, 0x18C), mask(c, 0x194)};
            int32_t d[2] = {0, 0}, w[2] = {0, 0}, prev = 0;
            for (int n = 0; n < 24; ++n)
            {
                Voice &v = k.v[n];
                prev = voice(c, n, prev, irq);
                if (n == 1) m_ram[0x400u + c * 0x800u + p] = uint16_t(prev);
                if (n == 3) m_ram[0x600u + c * 0x800u + p] = uint16_t(prev);
                if (!v.env.phase && !prev) continue;
                for (int s = 0; s < 2; ++s)
                {
                    const int32_t x = prev * volume(r[n * 8 + s], v.sweep[s], v.sweepWait[s]) >> 15;
                    if (dry[s] >> n & 1) d[s] += x;
                    if (wet[s] >> n & 1) w[s] += x;
                }
            }
            const uint32_t mix = r[0x198 / 2];
            int32_t o[2];
            for (int s = 0; s < 2; ++s)
            {
                d[s] = clamp16(d[s]); w[s] = clamp16(w[s]);
                m_ram[0x1000u + c * 0x800u + s * 0x200u + p] = uint16_t(d[s]);
                m_ram[0x1400u + c * 0x800u + s * 0x200u + p] = uint16_t(w[s]);
                const int32_t in = int32_t(int16_t(m_ram[0x2000u + c * 0x400u + s * 0x200u + p])) * int16_t(g[6 + s]) >> 15;
                const int32_t ext = from[s] * int16_t(g[4 + s]) >> 15;
                const uint32_t b = 1u - s;
                o[s] = (mix >> (10u + b) & 1 ? d[s] : 0) + (mix >> (6u + b) & 1 ? in : 0) + (mix >> (2u + b) & 1 ? ext : 0);
                k.revIn[s] += clamp16((mix >> (8u + b) & 1 ? w[s] : 0) + (mix >> (4u + b) & 1 ? in : 0) + (mix >> b & 1 ? ext : 0));
            }
            if (m_pos & 1u) reverb(c);
            for (int s = 0; s < 2; ++s)
            {
                const int32_t rv = m_pos & 1u ? (k.revPrev[s] + k.revOut[s]) / 2 : k.revOut[s];
                o[s] = clamp16(o[s] + (rv * int16_t(g[2 + s]) >> 15));
                from[s] = clamp16(o[s] * volume(g[s], k.master[s], k.masterWait[s]) >> 15);
                if (!(r[kAttr / 2] & 0x4000u)) from[s] = 0;
            }
        }
        // The block buffers count as an address, too: the driver may ask for an interrupt there.
        if (!(p & 7u)) { touch(0x2000u + p, irq); touch(0x2400u + p, irq); }
        ++m_pos;
        out[0] = int16_t(from[0]); out[1] = int16_t(from[1]);
    }
}
