#include "iop_machine.h"

#include <algorithm>
#include <cstdio>
#include <cstring>
#include <set>

namespace ps2x::iop::emu
{
    namespace
    {
        enum Lib { Loadcore, Intrman, Sifman, Sifcmd, Thbase, Thevent, Thsemap, Timrman, Vblank, Sysmem, Sysclib, Stdio, Ioman, Cdvdman, LibCount };
        const char *const kLib[LibCount] = {"loadcore", "intrman", "sifman", "sifcmd", "thbase", "thevent", "thsemap", "timrman", "vblank", "sysmem", "sysclib", "stdio", "ioman", "cdvdman"};
        enum Wait : uint8_t { None, Sleep, Delay, Sema, Event, Vbl, Rpc };
        enum Run : uint8_t { Free, Dormant, Ready, Waiting };
        constexpr uint32_t kNative = 0xFC000000u;                     // opcode 63: a native function
        constexpr uint32_t kIrqReturn = 0x40u, kThreadExit = 0x48u, kRpcReturn = 0x50u, kCmdPacket = 0x100u, kIrqStack = 0x8000u;
        constexpr uint32_t kLater = 60u; // first place of the command queue that is used for a postponed call
        constexpr uint32_t kSpuStep = 16u, kSpuCycles = 768u * kSpuStep;
        constexpr uint64_t kFrame = IopMachine::kClock * 1001ull / 60000ull;
    }

    struct IopMachine::State
    {
        struct Regs { uint32_t r[32], hi, lo, pc, npc; };
        struct Thread { Regs regs; uint8_t run, wait; int32_t waitId, prio, initPrio; uint32_t entry, stack, stackSize, wakeups, bits, mode, resultAt; uint64_t until, order; };
        struct SemaS { uint8_t used; int32_t count, max; };
        struct EventS { uint8_t used; uint32_t bits, init; };
        struct Timer { uint8_t used, on; uint32_t source, prescale, compare, handler, arg; uint64_t next; };
        struct Block { uint32_t at, size; };
        struct Handler { uint32_t fn, arg; };
        struct Command { uint32_t cid, packet[4]; };

        Regs cpu;
        uint64_t now, frameEnd, vblNext, order, spuNext, dmaDone[2];
        int32_t current;
        uint8_t irqOff, inIrq, resched, vblPending, rpcDone;
        uint32_t irqPending, irqEnabled;
        Thread thread[24]; SemaS sema[64]; EventS event[32]; Timer timer[6]; Block block[256];
        Handler irq[64], vbl[8], cmd[32]; Command queue[64];
        uint32_t queued, heap, blocks;
        uint32_t rpcSid, rpcFn, rpcBuf, rpcThread, rpcResult;
        uint32_t dmaMadr[2], dmaBcr[2], dmaChcr[2], io[0x1000], discError;
        uint64_t instructions;
        uint8_t scratch[0x400];
        uint8_t ram[kRam];
        Spu2 spu;
    };

    IopMachine::IopMachine(IopBus bus) : m_bus(std::move(bus)), s(new State) { reset(); }
    IopMachine::~IopMachine() { delete s; }

    void IopMachine::reset()
    {
        std::memset(static_cast<void *>(s), 0, sizeof *s); s->spu.reset(); m_exports.clear();
        s->current = -1; s->heap = kBase; s->dmaDone[0] = s->dmaDone[1] = ~0ull; s->spuNext = kSpuCycles; s->vblNext = kFrame;
        for (uint32_t i = 0; i < 3; ++i) w32(kIrqReturn + i * 8u, kNative | (0xFFFFu - i));
    }

    void IopMachine::state(const std::function<void(void *, size_t)> &io) { io(s, sizeof *s); }

    void IopMachine::note(const std::string &text) { if (m_notes < 200u && m_bus.log) { ++m_notes; m_bus.log(text); } }

    // ---- memory ----
    uint8_t *IopMachine::mem(uint32_t a)
    {
        a &= 0x1FFFFFFFu;
        if (a < 0x800000u) return s->ram + (a & (kRam - 1u));
        if (a >= 0x1F800000u && a < 0x1F800400u) return s->scratch + (a & 0x3FFu);
        return nullptr;
    }
    uint32_t IopMachine::r32(uint32_t a) { uint32_t v; if (uint8_t *p = mem(a)) { std::memcpy(&v, p, 4); return v; } return ioRead(a); }
    uint16_t IopMachine::r16(uint32_t a) { uint16_t v; if (uint8_t *p = mem(a)) { std::memcpy(&v, p, 2); return v; } return uint16_t(ioRead(a)); }
    uint8_t IopMachine::r8(uint32_t a) { if (uint8_t *p = mem(a)) return *p; return uint8_t(ioRead(a)); }
    void IopMachine::w32(uint32_t a, uint32_t v) { if (uint8_t *p = mem(a)) std::memcpy(p, &v, 4); else ioWrite(a, v, 4); }
    void IopMachine::w16(uint32_t a, uint16_t v) { if (uint8_t *p = mem(a)) std::memcpy(p, &v, 2); else ioWrite(a, v, 2); }
    void IopMachine::w8(uint32_t a, uint8_t v) { if (uint8_t *p = mem(a)) *p = v; else ioWrite(a, v, 1); }

    uint32_t IopMachine::ioRead(uint32_t a)
    {
        a &= 0x1FFFFFFFu;
        if (a >= 0x1F900000u && a < 0x1F900800u) return s->spu.read(a);
        const int c = a >= 0x1F801500u ? 1 : 0; const uint32_t d = a - (c ? 0x1F801500u : 0x1F8010C0u);
        if (d < 0x10u) return d < 4u ? s->dmaMadr[c] : d < 8u ? s->dmaBcr[c] >> (d & 2u ? 16 : 0) : s->dmaChcr[c];
        if (a >= 0x1F801000u && a < 0x1F802000u) return s->io[a & 0xFFFu];
        note("[iop] read from unknown address"); return 0;
    }

    void IopMachine::ioWrite(uint32_t a, uint32_t v, int size)
    {
        a &= 0x1FFFFFFFu;
#ifdef IOP_IOTRACE
        std::printf("io %x = %x pc %x irq %d%d\n", a, v, s->cpu.pc, s->inIrq, s->irqOff);
#endif
        if (a >= 0x1F900000u && a < 0x1F900800u)
        {
            const uint32_t o = a & 0x7FFu;
            s->spu.write(o, uint16_t(v)); if (size == 4) s->spu.write(o + 2u, uint16_t(v >> 16));
            return;
        }
        const int c = a >= 0x1F801500u ? 1 : 0; const uint32_t d = a - (c ? 0x1F801500u : 0x1F8010C0u);
        if (d < 0x10u)
        {
            if (d < 4u) s->dmaMadr[c] = v;
            else if (d < 8u)
            {
                if (size == 4) s->dmaBcr[c] = v;
                else if (d & 2u) s->dmaBcr[c] = (s->dmaBcr[c] & 0xFFFFu) | v << 16;
                else s->dmaBcr[c] = (s->dmaBcr[c] & 0xFFFF0000u) | (v & 0xFFFFu);
            }
            else
            {
                s->dmaChcr[c] = v;
                if (v & 0x01000000u)
                {
                    const uint32_t bytes = (s->dmaBcr[c] & 0xFFFFu) * (s->dmaBcr[c] >> 16) * 4u;
                    if (s->spu.dma(c, s->ram, s->dmaMadr[c], bytes, v & 1u)) s->dmaDone[c] = s->now + 200u + bytes * 3u;
                }
            }
            return;
        }
        if (a >= 0x1F801000u && a < 0x1F802000u) { s->io[a & 0xFFFu] = v; return; }
        note("[iop] write to unknown address");
    }

    // ---- loading ----
    uint32_t IopMachine::alloc(uint32_t size)
    {
        size = std::max(256u, (size + 255u) & ~255u);
        // First fit between the blocks in use, which are kept sorted.
        uint32_t at = s->heap, i = 0;
        for (; i < s->blocks; ++i) { if (s->block[i].at - at >= size) break; at = s->block[i].at + s->block[i].size; }
        if (at + size > kRam || s->blocks == 256u) { note("[iop] out of memory"); return 0; }
        std::memmove(&s->block[i + 1u], &s->block[i], (s->blocks - i) * sizeof s->block[0]);
        s->block[i] = {at, size}; ++s->blocks;
        return at;
    }

    bool IopMachine::load(const std::vector<uint8_t> &f, const std::string &name)
    {
        auto u32 = [&](size_t o) { uint32_t v = 0; if (o + 4 <= f.size()) std::memcpy(&v, &f[o], 4); return v; };
        auto u16 = [&](size_t o) { return uint16_t(u32(o)); };
        if (f.size() < 0x60 || u32(0) != 0x464C457Fu) return false;
        uint32_t base = 0, size = 0;
        for (uint32_t i = 0; i < u16(0x2C); ++i)
        {
            const uint32_t p = u32(0x1C) + i * 32u;
            if (u32(p) != 1u) continue;
            size = u32(p + 0x14); const uint32_t have = u32(p + 0x10), from = u32(p + 4);
            if (from + have > f.size() || !(base = alloc(size))) return false;
            std::memset(s->ram + base, 0, size); std::memcpy(s->ram + base, &f[from], have);
        }
        if (!base) return false;
        for (uint32_t i = 0; i < u16(0x30); ++i)
        {
            const uint32_t h = u32(0x20) + i * 40u;
            if (u32(h + 4) != 9u) continue;
            for (uint32_t j = u32(h + 16), e = j + u32(h + 20); j < e; j += 8u)
            {
                const uint32_t at = base + u32(j), type = u32(j + 4) & 255u, w = r32(at);
                if (type == 2u) w32(at, w + base);
                else if (type == 4u) w32(at, (w & 0xFC000000u) | (((w & 0x3FFFFFFu) + (base >> 2)) & 0x3FFFFFFu));
                else if (type == 5u && j + 8u < e) // HI16 is always followed by its LO16
                {
                    const uint32_t lo = base + u32(j + 8u), wl = r32(lo), v = (w << 16) + uint32_t(int32_t(int16_t(wl))) + base;
                    w32(at, (w & 0xFFFF0000u) | ((v + 0x8000u) >> 16)); w32(lo, (wl & 0xFFFF0000u) | (v & 0xFFFFu)); j += 8u;
                }
                else if (type == 6u) w32(at, (w & 0xFFFF0000u) | ((w + base) & 0xFFFFu));
                else note("[iop] unknown relocation in " + name);
            }
        }
        // Tables of imported and exported functions.
        for (uint32_t a = base; a + 20u < base + size; a += 4u)
        {
            const uint32_t magic = r32(a);
            if ((magic != 0x41E00000u && magic != 0x41C00000u) || r32(a + 4u)) continue;
            char lib[9] = {}; std::memcpy(lib, s->ram + a + 12u, 8);
            if (magic == 0x41C00000u)
            {
                Export x; x.lib = lib;
                for (uint32_t p = a + 20u; r32(p); p += 4u) x.at.push_back(r32(p));
                m_exports.push_back(std::move(x)); continue;
            }
            for (uint32_t p = a + 20u; r32(p); p += 8u)
            {
                const uint32_t id = r32(p + 4u) & 0xFFFFu; bool found = false;
                for (const Export &x : m_exports)
                    if (x.lib == lib && id < x.at.size()) { w32(p, 0x08000000u | (x.at[id] >> 2 & 0x3FFFFFFu)); w32(p + 4u, 0); found = true; }
                for (uint32_t l = 0; l < LibCount && !found; ++l) if (!std::strcmp(kLib[l], lib)) { w32(p, kNative | l << 8 | id); found = true; }
                if (!found) note("[iop] " + name + " needs unknown library " + lib);
            }
        }
        interrupt(base + u32(0x18), 0, 0); // the start function runs to its end
        s->resched = 1;
        run(s->now + kClock / 100u, false);
        return true;
    }

    // ---- threads ----
    void IopMachine::ready(int t, uint32_t result)
    {
        State::Thread &x = s->thread[t];
        x.run = Ready; x.wait = None; x.until = ~0ull; x.regs.r[2] = result; x.order = ++s->order; s->resched = 1;
    }

    void IopMachine::wait(uint8_t type, int32_t id, uint64_t until)
    {
        if (s->inIrq || s->current < 0) { note("[iop] a wait inside an interrupt was ignored"); return; }
        State::Thread &t = s->thread[s->current];
        t.run = Waiting; t.wait = type; t.waitId = id; t.until = until; s->resched = 1;
    }

    void IopMachine::schedule()
    {
        s->resched = 0;
        int best = -1;
        for (int i = 0; i < 24; ++i)
        {
            const State::Thread &t = s->thread[i];
            if (t.run != Ready) continue;
            if (best < 0 || t.prio < s->thread[best].prio || (t.prio == s->thread[best].prio && t.order < s->thread[best].order)) best = i;
        }
        if (best == s->current) return;
        if (s->current >= 0) s->thread[s->current].regs = s->cpu;
        s->current = best;
        if (best >= 0) s->cpu = s->thread[best].regs;
    }

    bool IopMachine::eventReady(int ef, uint32_t bits, uint32_t mode, uint32_t resultAt)
    {
        State::EventS &e = s->event[ef];
        if (!(mode & 1u ? (e.bits & bits) != 0u : (e.bits & bits) == bits)) return false;
        if (resultAt) w32(resultAt, e.bits);
        if (mode & 0x10u) e.bits = 0;
        return true;
    }

    // ---- time ----
    void IopMachine::events()
    {
        while (s->now >= s->spuNext)
        {
            s->spuNext += kSpuCycles; uint32_t irq = 0;
            for (uint32_t i = 0; i < kSpuStep; ++i) { int16_t o[2]; s->spu.step(s->ram, o, irq); m_audio.push_back(o[0]); m_audio.push_back(o[1]); }
            for (int c = 0; c < 2; ++c) if (irq >> c & 1u) s->dmaDone[c] = s->now;
            if (irq & 4u) s->irqPending |= 1u << 2;
        }
        if (s->now >= s->vblNext) { s->vblNext += kFrame; s->vblPending = 1; }
        for (int c = 0; c < 2; ++c) if (s->now >= s->dmaDone[c]) { s->dmaDone[c] = ~0ull; s->dmaChcr[c] &= ~0x01000000u; s->irqPending |= 1u << c; }
        for (int i = 0; i < 24; ++i)
        {
            State::Thread &t = s->thread[i];
            if (t.run == Waiting && s->now >= t.until) ready(i);
        }
    }

    void IopMachine::interrupt(uint32_t fn, uint32_t a0, uint32_t a1)
    {
        const State::Regs saved = s->cpu; const uint8_t was = s->inIrq;
        s->inIrq = uint8_t(was + 1u);
        s->cpu.r[4] = a0; s->cpu.r[5] = a1; s->cpu.r[29] = kIrqStack - was * 0x1000u - 0x40u; s->cpu.r[31] = kIrqReturn;
        s->cpu.pc = fn; s->cpu.npc = fn + 4u;
        const uint64_t limit = s->now + kClock / 4u;
        while (s->inIrq > was && s->now < limit) execute(limit);
        if (s->inIrq > was) { char b[80]; std::snprintf(b, sizeof b, "[iop] interrupt function %x did not return (pc %x)", fn, s->cpu.pc); note(b); s->inIrq = was; }
        const uint32_t result = s->cpu.r[2];
        s->cpu = saved; s->io[0] = result;
    }

    void IopMachine::interrupts()
    {
        if (s->inIrq || s->irqOff) return;
        static constexpr uint32_t kLine[3] = {36, 40, 9};
        for (int i = 0; i < 3; ++i)
            if ((s->irqPending >> i & 1u) && s->irq[kLine[i]].fn && (s->irqEnabled >> i & 1u))
            {
                s->irqPending &= ~(1u << i); interrupt(s->irq[kLine[i]].fn, s->irq[kLine[i]].arg, 0);
            }
        for (State::Timer &t : s->timer)
            if (t.on && s->now >= t.next)
            {
                interrupt(t.handler, t.arg, 0);
                const uint32_t cmp = s->io[0], unit = t.source == 4u ? kClock / 15734u : t.source == 2u ? 3u : 1u;
                if (!cmp) t.on = 0; else t.next += uint64_t(cmp) * unit * std::max(1u, t.prescale);
            }
        if (s->vblPending)
        {
            s->vblPending = 0;
            for (int i = 0; i < 24; ++i) if (s->thread[i].run == Waiting && s->thread[i].wait == Vbl) ready(i);
            for (const State::Handler &h : s->vbl) if (h.fn) interrupt(h.fn, h.arg, 0);
        }
        while (s->queued)
        {
            const State::Command c = s->queue[0];
            std::memmove(s->queue, s->queue + 1, --s->queued * sizeof s->queue[0]);
            if (c.cid >= 32u || !s->cmd[c.cid].fn) { note("[iop] command without a handler: " + std::to_string(c.cid)); continue; }
            for (int i = 0; i < 4; ++i) w32(kCmdPacket + i * 4u, c.packet[i]);
            interrupt(s->cmd[c.cid].fn, kCmdPacket, s->cmd[c.cid].arg);
        }
    }

    void IopMachine::run(uint64_t until, bool untilRpc)
    {
        while (s->now < until && !(untilRpc && s->rpcDone))
        {
            events(); interrupts();
            if (s->resched) schedule();
            uint64_t next = std::min({until, s->spuNext, s->vblNext});
            for (const uint64_t d : s->dmaDone) next = std::min(next, d);
            for (const State::Timer &t : s->timer) if (t.on) next = std::min(next, t.next);
            for (const State::Thread &t : s->thread) if (t.run == Waiting) next = std::min(next, t.until);
            if (s->current < 0) s->now = std::max(s->now + 1u, next);
            else execute(std::max(next, s->now + 1u));
        }
    }

    void IopMachine::frame()
    {
        // A command may have used some of this frame's time already.
        s->frameEnd = std::max(s->frameEnd + kFrame, s->now > kFrame ? s->now - kFrame : 0u);
        run(s->frameEnd, false);
        if (m_bus.audio && !m_audio.empty()) m_bus.audio(m_audio.data(), uint32_t(m_audio.size() / 2u));
        m_audio.clear();
    }

    // ---- from the main processor ----
    bool IopMachine::write(uint32_t a, const void *data, uint32_t size)
    {
        a &= 0x1FFFFFFFu;
        if (a < kBase || a + size > kRam) return false; // module images for loaders that are done natively
        std::memcpy(s->ram + a, data, size); return true;
    }

    uint32_t IopMachine::waiting() const { return s->queued; }
    void IopMachine::advance(double part)
    {
        const uint64_t until = s->frameEnd + uint64_t(std::clamp(part, 0.0, 1.0) * kFrame);
        // Idle at both ends of a step: the driver has taken what was sent, and the game has had time to answer its replies.
        const bool idle = s->current < 0 && !s->queued && s->now < until;
        if (s->now < until) run(until, false);
        if (idle && s->current < 0) runLater();
    }

    // The last four places of the command queue hold the call, so that it is part of a saved state.
    void IopMachine::rpcLater(uint32_t sid, uint32_t fn, const uint32_t send[16])
    {
        runLater();
        uint32_t w[20] = {1u, sid, fn}; std::memcpy(w + 3, send, 64u); std::memcpy(static_cast<void *>(s->queue + kLater), w, sizeof w);
    }

    void IopMachine::runLater()
    {
        uint32_t w[20]; std::memcpy(w, s->queue + kLater, sizeof w);
        if (w[0] != 1u) return;
        std::memset(static_cast<void *>(s->queue + kLater), 0, sizeof w);
        uint32_t reply[16]; (void)rpc(w[1], w[2], w + 3, 64u, reply, 0u);
    }

    double IopMachine::milliseconds() const { return double(s->now) * 1000.0 / kClock; }

    void IopMachine::command(uint32_t cid, const uint32_t packet[4])
    {
        if (s->queued == kLater) { note("[iop] command queue full"); return; }
        State::Command &c = s->queue[s->queued++]; c.cid = cid; std::memcpy(c.packet, packet, 16);
        run(s->now + 500u, false); // the interrupt; the rest of the work goes on with the main processor's clock
    }

    bool IopMachine::rpc(uint32_t sid, uint32_t fn, const void *send, uint32_t sendSize, void *reply, uint32_t replySize)
    {
        if (!s->rpcFn || s->rpcSid != sid) return false;
        runLater(); // calls stay in order
        State::Thread &t = s->thread[s->rpcThread];
        if (t.run != Waiting || t.wait != Rpc) { note("[iop] the RPC thread is busy"); return false; }
        if (sendSize) std::memcpy(mem(s->rpcBuf), send, sendSize);
        if (s->current == int(s->rpcThread)) schedule();
        const State::Regs saved = t.regs;
        ready(int(s->rpcThread));
        t.regs.r[4] = fn; t.regs.r[5] = s->rpcBuf; t.regs.r[6] = sendSize; t.regs.r[29] -= 0x40u; t.regs.r[31] = kRpcReturn;
        t.regs.pc = s->rpcFn; t.regs.npc = s->rpcFn + 4u; s->rpcDone = 0;
        run(s->now + kClock * 2ull, true);
        if (!s->rpcDone)
        {
            note("[iop] RPC " + std::to_string(fn) + " did not finish");
            if (s->current >= 0) s->thread[s->current].regs = s->cpu;
            for (int i = 0; i < 24; ++i)
            {
                const State::Thread &x = s->thread[i]; char b[120];
                if (x.run != Free) { std::snprintf(b, sizeof b, "[iop]   thread %d run %d wait %d on %d priority %d pc %x ra %x", i + 1, x.run, x.wait, x.waitId, x.prio, x.regs.pc, x.regs.r[31]); note(b); }
            }
            return false;
        }
        if (s->resched) schedule(); // stores the thread's registers, so do it before putting the old ones back
        t.regs = saved;
        if (s->rpcResult && replySize) std::memcpy(reply, mem(s->rpcResult), replySize);
        return true;
    }

    std::string IopMachine::status() const
    {
        char b[160]; std::snprintf(b, sizeof b, "t=%.2fs instructions=%llu voices=%u queued=%u current=%d blocks=%u", double(s->now) / kClock,
                                   static_cast<unsigned long long>(s->instructions), s->spu.voicesOn(), s->queued, s->current, s->blocks);
        return b;
    }

    // ---- system functions ----
    void IopMachine::format(uint32_t text, uint32_t args)
    {
        std::string o; const char *p = reinterpret_cast<const char *>(mem(text));
        for (int n = 0; p && *p && n < 300; ++p, ++n)
        {
            if (*p != '%') { o += *p; continue; }
            std::string f = "%"; ++p;
            while (*p && std::strchr("0123456789-+ .#l", *p)) { if (*p != 'l') f += *p; ++p; }
            char b[128] = {}; const uint32_t v = r32(args); args += 4u;
            if (*p == 's') std::snprintf(b, sizeof b, "%.120s", mem(v) ? reinterpret_cast<const char *>(mem(v)) : "?");
            else if (*p && std::strchr("duxXc", *p)) std::snprintf(b, sizeof b, (f + *p).c_str(), v);
            else if (!*p) break;
            o += b;
        }
        while (!o.empty() && o.back() == '\n') o.pop_back();
        note("[iop print] " + o);
    }

    void IopMachine::native(uint32_t index)
    {
        if (index == 0xFFFFu) { --s->inIrq; return; }
        if (index == 0xFFFEu) { s->thread[s->current].run = Dormant; s->resched = 1; return; }
        if (index == 0xFFFDu)
        {
            s->rpcResult = s->cpu.r[2]; s->rpcDone = 1; wait(Rpc, 0); return;
        }
        bool blocked = false;
        const uint32_t v = call(index >> 8, index & 255u, blocked);
        s->cpu.r[2] = v; s->cpu.pc = s->cpu.r[31]; s->cpu.npc = s->cpu.pc + 4u;
        (void)blocked;
    }

    uint32_t IopMachine::call(uint32_t lib, uint32_t id, bool &)
    {
        const uint32_t *r = s->cpu.r; const uint32_t a = r[4], b = r[5], c = r[6], d = r[7];
        auto isThread = [&](uint32_t t) { return t >= 1u && t <= 24u && s->thread[t - 1].run != Free; };
        auto line = [](uint32_t irq) { return irq == 36u ? 1u : irq == 40u ? 2u : irq == 9u ? 4u : 0u; };
        switch (lib << 8 | id)
        {
        case Loadcore << 8 | 4: case Loadcore << 8 | 5: case Loadcore << 8 | 6: return 0;

        case Intrman << 8 | 4: if (a < 64u) s->irq[a] = {c, d}; return 0;
        case Intrman << 8 | 5: if (a < 64u) s->irq[a] = {}; return 0;
        case Intrman << 8 | 6: s->irqEnabled |= line(a); return 0;
        case Intrman << 8 | 7: if (b) w32(b, a); s->irqEnabled &= ~line(a); return 0;
        case Intrman << 8 | 17: if (a) w32(a, s->irqOff); s->irqOff = 1; return 0;
        case Intrman << 8 | 18: s->irqOff = uint8_t(a); return 0;
        case Intrman << 8 | 23: return s->inIrq != 0;

        case Sifman << 8 | 7: // sceSifSetDma
            for (uint32_t i = 0; i < b; ++i)
            {
                const uint32_t p = a + i * 16u, from = r32(p) & 0x1FFFFFu, n = r32(p + 8u);
                if (n && from + n <= kRam) m_bus.writeEe(r32(p + 4u), s->ram + from, n);
            }
            return 1;
        case Sifman << 8 | 8: return uint32_t(-1); // every transfer is already done

        case Sifcmd << 8 | 8: case Sifcmd << 8 | 14: case Sifcmd << 8 | 19: return 0;
        case Sifcmd << 8 | 10: if (a < 32u) s->cmd[a] = {b, c}; return 0;
        case Sifcmd << 8 | 12: case Sifcmd << 8 | 13:
        {
            const uint32_t sp = r[29], dst = r32(sp + 16u), n = r32(sp + 20u);
            if (n && (d & 0x1FFFFFu) + n <= kRam) m_bus.writeEe(dst, s->ram + (d & 0x1FFFFFu), n);
            m_bus.sendCommand(a & 0x7FFFFFFFu, n); return 1;
        }
        case Sifcmd << 8 | 17: s->rpcSid = b; s->rpcFn = c; s->rpcBuf = d; return 0;
        case Sifcmd << 8 | 22: s->rpcThread = uint32_t(s->current); wait(Rpc, 0); return 0;

        case Thbase << 8 | 4:
            for (int i = 0; i < 24; ++i)
                if (s->thread[i].run == Free)
                {
                    State::Thread &t = s->thread[i]; t = {}; t.run = Dormant; t.entry = r32(a + 8u); t.stackSize = r32(a + 12u); t.prio = t.initPrio = int32_t(r32(a + 16u));
                    t.stack = alloc(t.stackSize); return uint32_t(i + 1);
                }
            return uint32_t(-400);
        case Thbase << 8 | 6:
        {
            if (!isThread(a)) return uint32_t(-407);
            State::Thread &t = s->thread[a - 1]; t.regs = {}; t.prio = t.initPrio; t.wakeups = 0;
            ready(int(a - 1)); t.regs.r[2] = 0; t.regs.r[4] = b; t.regs.r[29] = t.stack + t.stackSize - 0x28u; t.regs.r[31] = kThreadExit;
            t.regs.pc = t.entry; t.regs.npc = t.entry + 4u; return 0;
        }
        case Thbase << 8 | 14:
        {
            const uint32_t t = a ? a : uint32_t(s->current + 1); if (!isThread(t)) return uint32_t(-407);
            s->thread[t - 1].prio = int32_t(b); s->resched = 1; return 0;
        }
        case Thbase << 8 | 20: return uint32_t(s->current + 1);
        case Thbase << 8 | 24: { State::Thread &t = s->thread[s->current]; if (t.wakeups) { --t.wakeups; return 0; } wait(Sleep, 0); return 0; }
        case Thbase << 8 | 25: case Thbase << 8 | 26:
            if (!isThread(a)) return uint32_t(-407);
            if (s->thread[a - 1].run == Waiting && s->thread[a - 1].wait == Sleep) ready(int(a - 1)); else ++s->thread[a - 1].wakeups;
            return 0;
        case Thbase << 8 | 27: { if (!isThread(a ? a : uint32_t(s->current + 1))) return uint32_t(-407); State::Thread &t = s->thread[a ? a - 1 : uint32_t(s->current)]; const uint32_t n = t.wakeups; t.wakeups = 0; return n; }
        case Thbase << 8 | 33: wait(Delay, 0, s->now + uint64_t(a) * 37u); return 0;
        case Thbase << 8 | 42: return s->current >= 0 ? uint32_t(s->thread[s->current].prio) : 0u;

        case Thevent << 8 | 4: for (int i = 0; i < 32; ++i) if (!s->event[i].used) { s->event[i] = {1, r32(a + 8u), r32(a + 8u)}; return uint32_t(i + 1); } return uint32_t(-400);
        case Thevent << 8 | 5: if (a - 1u < 32u) s->event[a - 1].used = 0; return 0;
        case Thevent << 8 | 6: case Thevent << 8 | 7:
            if (a - 1u >= 32u) return uint32_t(-409);
            s->event[a - 1].bits |= b;
            for (int i = 0; i < 24; ++i)
            {
                State::Thread &t = s->thread[i];
                if (t.run == Waiting && t.wait == Event && t.waitId == int32_t(a - 1) && eventReady(int(a - 1), t.bits, t.mode, t.resultAt)) ready(i);
            }
            return 0;
        case Thevent << 8 | 8: case Thevent << 8 | 9: if (a - 1u < 32u) s->event[a - 1].bits &= b; return 0;
        case Thevent << 8 | 10: case Thevent << 8 | 11:
            if (a - 1u >= 32u) return uint32_t(-409);
            if (eventReady(int(a - 1), b, c, d)) return 0;
            if (id == 11) return uint32_t(-421);
            if (s->current >= 0) { State::Thread &t = s->thread[s->current]; t.bits = b; t.mode = c; t.resultAt = d; }
            wait(Event, int32_t(a - 1)); return 0;

        case Thsemap << 8 | 4: for (int i = 0; i < 64; ++i) if (!s->sema[i].used) { s->sema[i] = {1, int32_t(r32(a + 8u)), int32_t(r32(a + 12u))}; return uint32_t(i + 1); } return uint32_t(-400);
        case Thsemap << 8 | 5: if (a - 1u < 64u) s->sema[a - 1].used = 0; return 0;
        case Thsemap << 8 | 6: case Thsemap << 8 | 7:
        {
            if (a - 1u >= 64u) return uint32_t(-408);
            int best = -1;
            for (int i = 0; i < 24; ++i)
                if (s->thread[i].run == Waiting && s->thread[i].wait == Sema && s->thread[i].waitId == int32_t(a - 1) && (best < 0 || s->thread[i].order < s->thread[best].order)) best = i;
            if (best >= 0) ready(best);
            else if (s->sema[a - 1].count < s->sema[a - 1].max) ++s->sema[a - 1].count; else return uint32_t(-420);
            return 0;
        }
        case Thsemap << 8 | 8: case Thsemap << 8 | 9:
            if (a - 1u >= 64u) return uint32_t(-408);
            if (s->sema[a - 1].count > 0) { --s->sema[a - 1].count; return 0; }
            if (id == 9) return uint32_t(-419);
            wait(Sema, int32_t(a - 1)); return 0;

        case Timrman << 8 | 4: for (int i = 0; i < 6; ++i) if (!s->timer[i].used) { s->timer[i] = {}; s->timer[i].used = 1; s->timer[i].source = a; s->timer[i].prescale = c; return uint32_t(i + 1); } return uint32_t(-150);
        case Timrman << 8 | 20: if (a - 1u < 6u) { s->timer[a - 1].compare = b; s->timer[a - 1].handler = c; s->timer[a - 1].arg = d; } return 0;
        case Timrman << 8 | 22: if (a - 1u < 6u) { s->timer[a - 1].source = b; s->timer[a - 1].prescale = d; } return 0;
        case Timrman << 8 | 23:
            if (a - 1u < 6u) { State::Timer &t = s->timer[a - 1]; t.on = 1; t.next = s->now + uint64_t(t.compare) * (t.source == 4u ? kClock / 15734u : t.source == 2u ? 3u : 1u) * std::max(1u, t.prescale); }
            return 0;
        case Timrman << 8 | 24: if (a - 1u < 6u) s->timer[a - 1].on = 0; return 0;

        case Vblank << 8 | 4: wait(Vbl, 0); return 0;
        case Vblank << 8 | 8: for (State::Handler &h : s->vbl) if (!h.fn) { h = {c, d}; return 0; } return uint32_t(-1);

        case Sysmem << 8 | 4: return alloc(b);
        case Sysmem << 8 | 5:
            for (uint32_t i = 0; i < s->blocks; ++i)
                if (s->block[i].at == (a & 0x1FFFFFFFu)) { std::memmove(&s->block[i], &s->block[i + 1u], (s->blocks - i - 1u) * sizeof s->block[0]); --s->blocks; return 0; }
            return uint32_t(-1);
        case Sysmem << 8 | 6: return kRam;
        case Sysmem << 8 | 7: return s->blocks ? kRam - (s->block[s->blocks - 1u].at + s->block[s->blocks - 1u].size) : kRam - s->heap;
        case Sysmem << 8 | 8: { uint32_t n = kRam - s->heap; for (uint32_t i = 0; i < s->blocks; ++i) n -= s->block[i].size; return n; }

        case Sysclib << 8 | 12: case Sysclib << 8 | 13: if (mem(a) && mem(b) && c <= kRam) std::memmove(mem(a), mem(b), c); return a;
        case Sysclib << 8 | 14: if (mem(a) && c <= kRam) std::memset(mem(a), int(b & 255u), c); return a;
        case Sysclib << 8 | 17: if (mem(a) && b <= kRam) std::memset(mem(a), 0, b); return 0;

        case Stdio << 8 | 4: { const uint32_t sp = r[29]; w32(sp + 4u, b); w32(sp + 8u, c); w32(sp + 12u, d); format(a, sp + 4u); return 0; }

        case Cdvdman << 8 | 6:
        {
            const bool ok = b && (c & 0x1FFFFFu) + b * 2048u <= kRam && m_bus.readDisc && m_bus.readDisc(a, b, s->ram + (c & 0x1FFFFFu));
            s->discError = ok ? 0u : 0x30u; return 1;
        }
        case Cdvdman << 8 | 8: return s->discError;
        case Cdvdman << 8 | 11: return 0;
        case Cdvdman << 8 | 39: return 1;
        }
        note(std::string("[iop] missing system function ") + (lib < LibCount ? kLib[lib] : "?") + "." + std::to_string(id));
        return 0;
    }

    // ---- processor ----
    void IopMachine::execute(uint64_t until)
    {
        State::Regs &g = s->cpu; uint32_t *r = g.r;
        const uint8_t depth = s->inIrq;
        while (s->now < until)
        {
            const uint32_t pc = g.pc; uint32_t i;
            std::memcpy(&i, s->ram + (pc & (kRam - 1u)), 4);
            g.pc = g.npc; g.npc += 4u; s->now += 2u; ++s->instructions;
            const uint32_t rs = i >> 21 & 31u, rt = i >> 16 & 31u, rd = i >> 11 & 31u, sh = i >> 6 & 31u;
            const uint32_t S = r[rs], T = r[rt], im = i & 0xFFFFu, si = uint32_t(int32_t(int16_t(im)));
            const uint32_t at = S + si, to = pc + 4u + si * 4u;
            switch (i >> 26)
            {
            case 0:
            {
                uint32_t v;
                switch (i & 63u)
                {
                case 0: v = T << sh; break;
                case 2: v = T >> sh; break;
                case 3: v = uint32_t(int32_t(T) >> sh); break;
                case 4: v = T << (S & 31u); break;
                case 6: v = T >> (S & 31u); break;
                case 7: v = uint32_t(int32_t(T) >> (S & 31u)); break;
                case 8: g.npc = S; continue;
                case 9: v = pc + 8u; g.npc = S; break;
                case 16: v = g.hi; break;
                case 17: g.hi = S; continue;
                case 18: v = g.lo; break;
                case 19: g.lo = S; continue;
                case 24: { const int64_t m = int64_t(int32_t(S)) * int32_t(T); g.lo = uint32_t(m); g.hi = uint32_t(uint64_t(m) >> 32); continue; }
                case 25: { const uint64_t m = uint64_t(S) * T; g.lo = uint32_t(m); g.hi = uint32_t(m >> 32); continue; }
                case 26:
                    if (!T) { g.lo = int32_t(S) < 0 ? 1u : ~0u; g.hi = S; }
                    else if (S == 0x80000000u && T == ~0u) { g.lo = S; g.hi = 0; }
                    else { g.lo = uint32_t(int32_t(S) / int32_t(T)); g.hi = uint32_t(int32_t(S) % int32_t(T)); }
                    continue;
                case 27: if (!T) { g.lo = ~0u; g.hi = S; } else { g.lo = S / T; g.hi = S % T; } continue;
                case 32: case 33: v = S + T; break;
                case 34: case 35: v = S - T; break;
                case 36: v = S & T; break;
                case 37: v = S | T; break;
                case 38: v = S ^ T; break;
                case 39: v = ~(S | T); break;
                case 42: v = int32_t(S) < int32_t(T); break;
                case 43: v = S < T; break;
                default: { char b[64]; std::snprintf(b, sizeof b, "[iop] bad instruction %08x at %x", i, pc); note(b); continue; }
                }
                if (rd) r[rd] = v;
                continue;
            }
            case 1:
            {
                const bool take = rt & 1u ? int32_t(S) >= 0 : int32_t(S) < 0;
                if (rt & 16u) r[31] = pc + 8u;
                if (take) g.npc = to;
                continue;
            }
            case 3: r[31] = pc + 8u; [[fallthrough]];
            case 2: g.npc = (pc & 0xF0000000u) | (i & 0x3FFFFFFu) << 2; continue;
            case 4: if (S == T) g.npc = to; continue;
            case 5: if (S != T) g.npc = to; continue;
            case 6: if (int32_t(S) <= 0) g.npc = to; continue;
            case 7: if (int32_t(S) > 0) g.npc = to; continue;
            case 8: case 9: if (rt) r[rt] = at; continue;
            case 10: if (rt) r[rt] = int32_t(S) < int32_t(si); continue;
            case 11: if (rt) r[rt] = S < si; continue;
            case 12: if (rt) r[rt] = S & im; continue;
            case 13: if (rt) r[rt] = S | im; continue;
            case 14: if (rt) r[rt] = S ^ im; continue;
            case 15: if (rt) r[rt] = im << 16; continue;
            case 16: continue; // interrupt and cache control: nothing to do
            case 32: { const uint32_t v = uint32_t(int32_t(int8_t(r8(at)))); if (rt) r[rt] = v; continue; }
            case 33: { const uint32_t v = uint32_t(int32_t(int16_t(r16(at)))); if (rt) r[rt] = v; continue; }
            case 34: { const uint32_t w = r32(at & ~3u), n = (at & 3u) * 8u; if (rt) r[rt] = (T & (0x00FFFFFFu >> n)) | w << (24u - n); continue; }
            case 35: { const uint32_t v = r32(at); if (rt) r[rt] = v; continue; }
            case 36: { const uint32_t v = r8(at); if (rt) r[rt] = v; continue; }
            case 37: { const uint32_t v = r16(at); if (rt) r[rt] = v; continue; }
            case 38: { const uint32_t w = r32(at & ~3u), n = (at & 3u) * 8u; if (rt) r[rt] = n ? (T & ~(0xFFFFFFFFu >> n)) | w >> n : w; continue; }
            case 40: w8(at, uint8_t(T)); continue;
            case 41: w16(at, uint16_t(T)); continue;
            case 42: { const uint32_t w = r32(at & ~3u), n = (at & 3u) * 8u; w32(at & ~3u, (w & ~(0xFFFFFFFFu >> (24u - n))) | T >> (24u - n)); continue; }
            case 43: w32(at, T); continue;
            case 46: { const uint32_t w = r32(at & ~3u), n = (at & 3u) * 8u; w32(at & ~3u, (w & ~(0xFFFFFFFFu << n)) | T << n); continue; }
            case 63:
                native(i & 0xFFFFu);
                if (s->inIrq != depth) return;
                if (!s->inIrq && (s->resched || (!s->irqOff && s->irqPending))) return;
                continue;
            default: { char b[64]; std::snprintf(b, sizeof b, "[iop] bad instruction %08x at %x", i, pc); note(b); continue; }
            }
        }
    }
}
