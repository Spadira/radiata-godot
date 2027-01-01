#pragma once
// The PS2's sound chip: two cores of 24 ADPCM voices, reverb, and the block input/output buffers that
// streamed music uses. Plain data only, so a save state is a copy of the struct.
#include <cstdint>

namespace ps2x::iop::emu
{
    struct Envelope
    {
        int32_t level;
        uint32_t wait;
        uint8_t phase; // 0 off, 1 attack, 2 decay, 3 sustain, 4 release
    };

    struct Voice
    {
        Envelope env;
        int32_t sweep[2];
        uint32_t sweepWait[2];
        uint32_t nax, block, frac; // word addresses; 12-bit fraction
        int16_t pcm[28 + 4];       // the last four samples of the previous block come first
        int32_t hist[2];
        int32_t pos;
        int32_t out;
        uint8_t loopSet;
    };

    struct Core
    {
        Voice v[24];
        uint32_t revPos;
        int32_t revOut[2], revPrev[2], revIn[2];
        uint32_t noise, noiseWait;
        int32_t master[2];
        uint32_t masterWait[2];
        // Block transfer that keeps step with playback ("AutoDMA").
        uint32_t streamAddr, streamLeft;
        uint8_t streamOn, streamWrite;
    };

    class Spu2
    {
    public:
        void reset();
        uint16_t read(uint32_t offset);
        void write(uint32_t offset, uint16_t value);
        // DMA start. Returns true when the transfer is finished at once (ordinary transfer).
        bool dma(int core, uint8_t *iopRam, uint32_t address, uint32_t bytes, bool toSpu);
        // One 48 kHz sample. Sets bits in `irq`: 1/2 = DMA of core 0/1 done, 4 = address interrupt.
        void step(uint8_t *iopRam, int16_t out[2], uint32_t &irq);
        [[nodiscard]] uint32_t voicesOn() const;

    private:
        uint32_t addr(int c, uint32_t reg) const { return ((uint32_t(m_reg[c][reg / 2]) << 16) | m_reg[c][reg / 2 + 1]) & 0xFFFFFu; }
        uint32_t mask(int c, uint32_t reg) const { return m_reg[c][reg / 2] | (uint32_t(m_reg[c][reg / 2 + 1]) << 16); }
        void decode(int c, int n, uint32_t &irq);
        int32_t voice(int c, int n, int32_t previous, uint32_t &irq);
        int32_t volume(uint16_t reg, int32_t &level, uint32_t &wait);
        void reverb(int c);
        void touch(uint32_t at, uint32_t &irq) const;

        uint16_t m_reg[2][0x200];
        uint16_t m_misc[0x80]; // 0x760..0x7FF
        Core m_core[2];
        uint32_t m_pos;
        uint16_t m_ram[0x100000];
    };
}
