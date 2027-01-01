#pragma once
// A small I/O processor: runs a game's own sound modules (R3000 code from the disc) with the system
// libraries they import done natively. Time only advances in run(), so everything is repeatable.
#include "spu2.h"

#include <cstdint>
#include <functional>
#include <string>
#include <vector>

namespace ps2x::iop::emu
{
    struct IopBus // what the modules can reach outside their own memory
    {
        std::function<void(uint32_t ee, const void *data, uint32_t size)> writeEe;
        std::function<void(uint32_t cid, uint32_t dataSize)> sendCommand;
        std::function<bool(uint32_t sector, uint32_t count, void *out)> readDisc;
        std::function<void(const int16_t *stereo, uint32_t frames)> audio;
        std::function<void(const std::string &)> log;
    };

    class IopMachine
    {
    public:
        static constexpr uint32_t kRam = 0x200000u, kBase = 0x40000u, kClock = 36864000u;

        explicit IopMachine(IopBus bus);
        ~IopMachine();
        void reset();
        bool load(const std::vector<uint8_t> &module, const std::string &name); // relocates, links and starts it
        bool rpc(uint32_t sid, uint32_t function, const void *send, uint32_t sendSize, void *reply, uint32_t replySize);
        bool write(uint32_t address, const void *data, uint32_t size); // DMA from the main processor
        void command(uint32_t cid, const uint32_t packet[4]);
        uint32_t waiting() const; // commands not taken yet
        double milliseconds() const;
        void advance(double part); // up to this part of the current frame
        void rpcLater(uint32_t sid, uint32_t function, const uint32_t send[16]); // a call whose answer comes as a command: runs when the driver is idle
        void frame(); // one video frame of time
        void state(const std::function<void(void *, size_t)> &io);
        [[nodiscard]] std::string status() const;

    private:
        struct State;
        struct Export { std::string lib; std::vector<uint32_t> at; };

        uint8_t *mem(uint32_t a);
        uint32_t r32(uint32_t a); uint16_t r16(uint32_t a); uint8_t r8(uint32_t a);
        void w32(uint32_t a, uint32_t v); void w16(uint32_t a, uint16_t v); void w8(uint32_t a, uint8_t v);
        void ioWrite(uint32_t a, uint32_t v, int size); uint32_t ioRead(uint32_t a);
        void run(uint64_t until, bool untilRpc);
        void runLater();
        void execute(uint64_t until);
        void native(uint32_t index);
        uint32_t call(uint32_t lib, uint32_t id, bool &blocked);
        void interrupt(uint32_t function, uint32_t a0, uint32_t a1);
        void events(); void interrupts(); void schedule();
        void wait(uint8_t type, int32_t id, uint64_t until = ~0ull);
        void ready(int t, uint32_t result = 0);
        bool eventReady(int ef, uint32_t bits, uint32_t mode, uint32_t resultAt);
        uint32_t alloc(uint32_t size); void format(uint32_t text, uint32_t stackArgs);
        void note(const std::string &text);

        IopBus m_bus;
        State *s;
        std::vector<Export> m_exports;
        std::vector<int16_t> m_audio;
        uint32_t m_notes = 0;
    };
}
