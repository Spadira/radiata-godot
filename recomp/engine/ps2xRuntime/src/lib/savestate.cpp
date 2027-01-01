// Save states. The game's own state lives in guest memory and in the kernel objects below; at the top of the scheduler
// loop no guest function is on the host's stack, so writing these out is enough. Not saved: sounds that are playing and a
// running video (load a state made outside videos). A state is only taken when no host callback is waiting for a guest
// function to finish; that is the case many times per second.
#include "runtime/gfx_thread.h"
#include "runtime/savestate_io.h"
#include "runtime/safe_file.h"
#include "runtime/player_menu.h"
#include "runtime/player_saves.h"
#include "ps2_runtime.h"
#include "runtime/ee_scheduler.h"
#include "runtime/ps2_memory.h"
#include "Kernel/Syscalls/Common.h"
#include "ps2x/iop/iop_subsystem.h"
#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstring>
#include <mutex>
#include <thread>

void (*g_saveStateBanks)(SaveIo &io) = nullptr;
void saveStateSif(SaveIo &io); void saveStatePad(SaveIo &io); void saveStateDma(SaveIo &io); void saveStateMemoryCard(SaveIo &io); void saveStateGsStub(SaveIo &io);
void playerItemsSave(uint8_t *ram, bool saving);                  // player_items.cpp
void playerStateKept(uint8_t *copy); void playerStateLoaded();    // player_hooks.cpp
void saveStateGs(SaveIo &io);                                   // the renderer (gs_frontend.cpp)
bool saveStateSifIdle(); void saveStateSifReset();
extern std::atomic<bool> g_ps2FieldEntered;

bool pack(const std::vector<uint8_t> &in, std::vector<uint8_t> &out);                   // savepack.cpp
bool unpack(const uint8_t *in, size_t size, std::vector<uint8_t> &out);

namespace
{
constexpr uint32_t kMagic = 0x31535352u;                        // "RSS1"
struct Wish { bool save; std::string file; SaveHead head{}; std::vector<uint8_t> shot; };
std::mutex s_lock; std::deque<Wish> s_wishes; std::atomic<bool> s_asked{false}; unsigned s_tries = 0u;
std::string s_told; int s_toldCount = 0; bool s_toldGood = false; std::atomic<int> s_writing{0};
void tell(const std::string &t, bool good) { std::lock_guard<std::mutex> l(s_lock); s_told = t; s_toldGood = good; ++s_toldCount; }

void replaceFile(const std::string &file, std::initializer_list<std::pair<const void *, size_t>> parts)
{
    const std::string part = file + ".part"; std::FILE *f = std::fopen(part.c_str(), "wb"); if (f == nullptr) throw std::runtime_error("cannot write the file");
    bool ok = true; for (auto &[p, n] : parts) ok = ok && std::fwrite(p, 1, n, f) == n;
    ok = closeOnDisc(f) && ok; if (!ok) throw std::runtime_error("disc full?");
    if (!takeName(part, file)) throw std::runtime_error("cannot replace the old file");
}
}
extern std::atomic<bool> g_drawnChanged;                        // player_menu.cpp
void gsSoftFollowScale();                                       // gs/gs_frontend.cpp

bool saveStateTold(int &seen, std::string &text, bool &good)
{ std::lock_guard<std::mutex> l(s_lock); if (seen == s_toldCount) return false; seen = s_toldCount; text = s_told; good = s_toldGood; return true; }
void saveStateFinish() { for (int i = 0; i < 1000 && (s_writing != 0 || s_asked); ++i) std::this_thread::sleep_for(std::chrono::milliseconds(10)); }
static std::atomic<int64_t> s_loadedAt{-1000000};                 // milliseconds
static int64_t clockNow() { return std::chrono::duration_cast<std::chrono::milliseconds>(std::chrono::steady_clock::now().time_since_epoch()).count(); }
bool saveFileJustLoaded() { return clockNow() - s_loadedAt.exchange(-1000000) < 1500; }

struct SaveState
{
    static void invocation(SaveIo &io, GuestInvocation &v) { io.pods(v.kind, v.sequence, v.tag); io.block(&v.context, sizeof v.context); if (!io.saving) v.onComplete = {}; }

    template <class C> static void invocations(SaveIo &io, C &c) { const uint64_t n = io.count(c); if (!io.saving) { c.clear(); c.resize(n); } for (auto &v : c) invocation(io, v); }

    static const char *busy(EeScheduler &s)
    {
        for (const auto &v : s.m_pendingInvocations) if (v.onComplete) return "callback queued";
        for (const auto &[id, t] : s.m_threads)
        {
            if (t.resumeCompletion || t.wait.completion) return "thread with a host completion";
            for (const auto &v : t.invocations) if (v.onComplete) return "callback running";
        }
        PS2Memory &m = s.m_runtime.m_memory;
        if (!m.m_pendingGifTransfers.empty() || !m.m_pendingVif0Transfers.empty() || !m.m_pendingVif1Transfers.empty()) return "transfer pending";
        if (!s.m_runtime.m_gifArbiter.empty()) return "GIF packet pending";
        return saveStateSifIdle() ? nullptr : "SIF acknowledgement pending";
    }

    static void dropPending(EeScheduler &s)
    {
        PS2Memory &m = s.m_runtime.m_memory; m.m_pendingGifTransfers.clear(); m.m_pendingVif0Transfers.clear(); m.m_pendingVif1Transfers.clear();
        s.m_runtime.m_gifArbiter.drain(); saveStateSifReset();
    }

    static void scheduler(SaveIo &io, EeScheduler &s)
    {
        io.mark("scheduler");
        for (auto &q : s.m_readyQueues) io.list(q);
        io.map(s.m_threads, [&](GuestThread &t) {
            io.pod(t.id); io.block(&t.context, sizeof t.context);
            io.pods(t.entry, t.stack, t.stackSize, t.gp, t.attr, t.option, t.arg, t.initialPriority, t.currentPriority, t.status, t.suspendCount, t.wakeupCount,
                    t.ownsStack, t.tlsBase, t.wait.reason, t.wait.payload);
            if (!io.saving) { t.wait.completion = {}; t.resumeCompletion = {}; }
            invocations(io, t.invocations); });
        io.map(s.m_semaphores, [&](EeSemaphore &v) { io.pods(v.id, v.count, v.maxCount, v.initCount, v.attr, v.option); io.list(v.waiters); });
        io.map(s.m_eventFlags, [&](EeEventFlag &v) { io.pods(v.id, v.attr, v.option, v.initBits, v.bits); io.list(v.waiters); });
        io.map(s.m_alarms); io.map(s.m_intcHandlers); io.map(s.m_dmacHandlers);
        io.pods(s.m_nextThreadId, s.m_nextInvocationThreadId, s.m_nextSemaphoreId, s.m_nextEventFlagId, s.m_nextAlarmId, s.m_nextIntcHandlerId, s.m_nextDmacHandlerId,
                s.m_intcHeadOrder, s.m_intcTailOrder, s.m_dmacHeadOrder, s.m_dmacTailOrder, s.m_enabledIntcMask, s.m_enabledDmacMask, s.m_currentThreadId,
                s.m_rescheduleRequested, s.m_timeSliceExpired, s.m_insideInterrupt, s.m_pendingEeTimerInterrupts, s.m_eeCycle, s.m_sliceEndCycle);
        {
            std::lock_guard<std::mutex> l(s.m_eventMutex); const auto now = std::chrono::steady_clock::now();
            io.list(s.m_events);
            const uint64_t n = io.count(s.m_deadlines); if (!io.saving) s.m_deadlines.assign(n, {});
            for (auto &d : s.m_deadlines)
            {
                int64_t left = std::chrono::duration_cast<std::chrono::nanoseconds>(d.hostDeadline - now).count();
                io.pods(d.deadlineCycle, left, d.event, d.sequence); if (!io.saving) d.hostDeadline = now + std::chrono::nanoseconds(left);
            }
            invocations(io, s.m_pendingInvocations);
        }
        io.pods(s.m_eventSequence, s.m_invocationSequence, s.m_vsyncTick, s.m_vsyncFlagAddress, s.m_vsyncTickAddress, s.m_gsVSyncCallback, s.m_gsVSyncCallbackGp, s.m_gsVSyncCallbackSp);
        io.map(s.m_invocationStackTops);
        bool checkpoint = s.m_checkpointPending.load(); io.pod(checkpoint);
        if (!io.saving) { s.m_checkpointPending.store(checkpoint); s.m_debugPublishCountdown = 0u; std::lock_guard<std::mutex> l(s.m_eventMutex); s.updateNextDeadline(); }
    }

    static void memory(SaveIo &io, PS2Memory &m)
    {
        io.mark("memory"); m.advanceEeTimers(0u); m.advanceEeTimers(0u);   // the timers get the cycles still waiting; the second call also forgets when the next interrupt is due
        if (io.saving) playerItemsSave(m.m_rdram, true);
        io.block(m.m_rdram, PS2_RAM_SIZE); if (io.saving) playerStateKept(&io.data[io.data.size() - PS2_RAM_SIZE]);
        if (!io.saving) { playerItemsSave(m.m_rdram, false); playerStateLoaded(); }
        io.block(m.m_scratchpad, PS2_SCRATCHPAD_SIZE); io.block(m.iop_ram, 2u << 20);
        io.block(m.m_vu0Code, PS2_VU0_CODE_SIZE); io.block(m.m_vu0Data, PS2_VU0_DATA_SIZE); io.block(m.m_vu1Code, PS2_VU1_CODE_SIZE); io.block(m.m_vu1Data, PS2_VU1_DATA_SIZE);
        io.map(m.m_ioRegisters); io.block(&m.gs_regs, sizeof m.gs_regs); io.pods(m.vif0_regs, m.vif1_regs); io.block(m.dma_regs, sizeof m.dma_regs);
        io.pods(m.m_seenGifCopy, m.m_path3Masked, m.m_vif1PendingPath2ImageQwc, m.m_vif1PendingPath2DirectHl, m.m_eeTimers);
        const uint64_t n = io.count(m.m_path3MaskedFifo); if (!io.saving) m.m_path3MaskedFifo.assign(n, {});
        for (auto &p : m.m_path3MaskedFifo) { const uint64_t size = io.count(p); if (!io.saving) p.resize(size); io.raw(p.data(), size); }
        { std::lock_guard<std::mutex> l(m.m_completedDmacMutex); io.list(m.m_completedDmacCauses); }
        if (!io.saving) { m.markVU0CodeModified(); m.markVU1CodeModified(); }
    }

    static void runtime(SaveIo &io, PS2Runtime &r)
    {
        io.mark("runtime");
        io.block(&r.m_cpuContext, sizeof r.m_cpuContext); io.pods(r.m_vu0.state(), r.m_vu1.state());
        {
            std::lock_guard<std::mutex> l(r.m_guestHeapMutex);
            io.list(r.m_guestHeapBlocks); io.pods(r.m_guestHeapBase, r.m_guestHeapEnd, r.m_guestHeapLimit, r.m_guestHeapSuggestedBase, r.m_guestHeapConfigured);
        }
        { std::lock_guard<std::mutex> l(r.m_asyncCallbackStackMutex); io.pods(r.m_asyncCallbackStackFloor, r.m_asyncCallbackStackTop); }
        bool field = g_ps2FieldEntered.load(); io.pod(field); g_ps2FieldEntered.store(field);

        io.mark("rpc");
        { std::lock_guard<std::mutex> l(g_rpc_mutex); io.map(g_rpc_servers); io.map(g_rpc_clients); io.pods(g_rpc_initialized, g_rpc_next_id, g_rpc_packet_index, g_rpc_server_index, g_rpc_active_queue); }
        io.pods(g_tls_index, g_bootmode_initialized, g_bootmode_pool_offset); io.map(g_bootmode_addresses);

        io.mark("iop"); r.m_iopSubsystem->state([&](void *p, size_t n) { io.block(p, n); });
        io.mark("stubs"); saveStateSif(io); saveStatePad(io); saveStateDma(io); saveStateMemoryCard(io); saveStateGsStub(io);
        io.mark("banks"); if (g_saveStateBanks != nullptr) g_saveStateBanks(io);
        io.mark("renderer"); saveStateGs(io);
    }

    static void all(SaveIo &io, EeScheduler &s)
    {
        uint32_t magic = kMagic; io.raw(&magic, 4); if (magic != kMagic) throw std::runtime_error("not a save state");
        memory(io, s.m_runtime.m_memory); runtime(io, s.m_runtime); scheduler(io, s); io.mark("end");
    }
};

void saveStateRequest(bool save, const std::string &file)
{
    std::lock_guard<std::mutex> l(s_lock); s_wishes.push_back({save, file, {}, {}}); s_asked.store(true, std::memory_order_release);
}

// The game's day and hour, from its own clock (60 ticks a second of a day that lasts 24 of the game's hours).
static void saveWhere(EeScheduler &, SaveHead &h);
void saveGameRequest(const std::string &file, const SaveHead &head, const std::vector<uint8_t> &shot)
{
    std::lock_guard<std::mutex> l(s_lock); s_wishes.push_back({true, file, head, shot}); s_asked.store(true, std::memory_order_release);
}

bool saveStatePoll(EeScheduler &scheduler)
{
    if (!s_asked.load(std::memory_order_acquire))
    {
        if (!g_drawnChanged.load(std::memory_order_relaxed) || SaveState::busy(scheduler) != nullptr) return false;
        ps2x::gfxWait(); if (SaveState::busy(scheduler) == nullptr) { g_drawnChanged = false; gsSoftFollowScale(); } return false;      // the window has another size, or the like
    }
    Wish wish; { std::lock_guard<std::mutex> l(s_lock); wish = s_wishes.front(); }
    const bool s_save = wish.save; const std::string s_file = wish.file;
    ps2x::gfxWait();
    const char *busy = SaveState::busy(scheduler), *why = s_save ? busy : nullptr;     // what is replaced may be unfinished
    if (why != nullptr)
    {
        if (++s_tries % 200000u == 0u) { std::fprintf(stderr, "[state] still waiting: %s\n", why); std::fflush(stderr); }
        return false;
    }
    const unsigned tries = s_tries; s_tries = 0u; { std::lock_guard<std::mutex> l(s_lock); s_wishes.pop_front(); s_asked.store(!s_wishes.empty(), std::memory_order_release); }
    try
    {
        SaveIo io; io.saving = s_save;
        if (s_save)
        {
            SaveState::all(io, scheduler);
            if (wish.shot.empty()) replaceFile(s_file, {{io.data.data(), io.data.size()}});
            else
            {
                saveWhere(scheduler, wish.head); ++s_writing;
                std::thread([wish = std::move(wish), data = std::move(io.data)]() mutable
                {
                    try
                    {
                        std::vector<uint8_t> small; wish.head.whole = data.size(); wish.head.packed = pack(data, small) ? 1u : 0u; const auto &body = wish.head.packed ? small : data;
                        replaceFile(wish.file, {{"RSV1", 4}, {&wish.head, sizeof wish.head}, {wish.shot.data(), wish.shot.size()}, {body.data(), body.size()}});
                        std::fprintf(stderr, "[state] saved %s (%.1f MB)\n", wish.file.c_str(), body.size() / 1048576.0); tell("Saved", true);
                    }
                    catch (const std::exception &e) { std::fprintf(stderr, "[state] FAILED saving %s: %s\n", wish.file.c_str(), e.what()); tell(std::string("Not saved: ") + e.what(), false); }
                    std::fflush(stderr); --s_writing;
                }).detach();
                return false;
            }
        }
        else
        {
            std::FILE *f = std::fopen(s_file.c_str(), "rb"); if (f == nullptr) throw std::runtime_error("no such file");
            std::fseek(f, 0, SEEK_END); io.data.resize((size_t)std::ftell(f)); std::fseek(f, 0, SEEK_SET);
            const size_t got = std::fread(io.data.data(), 1, io.data.size(), f); std::fclose(f); if (got != io.data.size()) throw std::runtime_error("cannot read the file");
            if (got > 4u + sizeof(SaveHead) && std::memcmp(io.data.data(), "RSV1", 4) == 0)
            {
                SaveHead h; std::memcpy(&h, &io.data[4], sizeof h); const size_t body = 4u + sizeof h + (size_t)h.width * h.height * 3u;
                if (h.width > 1024u || h.height > 1024u || body >= got || h.whole > (512u << 20)) throw std::runtime_error("the file is damaged");
                std::vector<uint8_t> all(h.packed ? (size_t)h.whole : got - body);
                if (h.packed) { if (!unpack(&io.data[body], got - body, all)) throw std::runtime_error("the file is damaged"); } else std::memcpy(all.data(), &io.data[body], all.size());
                io.data.swap(all);
            }
            SaveIo safety; if (busy == nullptr) SaveState::all(safety, scheduler);       // a bad file must not leave half a state behind
            SaveState::dropPending(scheduler);
            try { SaveState::all(io, scheduler); }
            catch (...) { if (busy != nullptr) throw; safety.saving = false; SaveState::all(safety, scheduler); throw; }
        }
        std::fprintf(stderr, "[state] %s %s (%.1f MB, after %u tries)\n", s_save ? "saved" : "loaded", s_file.c_str(), io.data.size() / 1048576.0, tries); std::fflush(stderr);
        tell(s_save ? "Saved" : "Loaded", true); if (!s_save) { scheduler.m_wideNow = -1; s_loadedAt = clockNow(); } return !s_save;
    }
    catch (const std::exception &e) { std::fprintf(stderr, "[state] FAILED %s %s: %s\n", s_save ? "saving" : "loading", s_file.c_str(), e.what()); std::fflush(stderr); tell(std::string(s_save ? "Not saved: " : "Not loaded: ") + e.what(), false); }
    return false;
}

// PS2X_SAVESTATE=<present>,...  -> state_p<present>.rss in the run folder
// PS2X_LOADSTATE=<file>[@<present>]  -> loaded at that present (240 unless given: the game has set itself up by then)
void saveStateHostTick(unsigned present)
{
    static const char *s_saves = std::getenv("PS2X_SAVESTATE");
    for (const char *c = s_saves; c != nullptr && *c != 0; c = std::strchr(c, ','), c = c ? c + 1 : nullptr)
        if ((unsigned)std::atoi(c) == present) { char name[64]; std::snprintf(name, sizeof name, "state_p%06u.rss", present); saveStateRequest(true, name); }
    static const std::string s_load = [] { const char *e = std::getenv("PS2X_LOADSTATE"); return std::string(e ? e : ""); }();
    if (!s_load.empty())
    {
        static const size_t cut = s_load.rfind('@'); static const unsigned when = cut == std::string::npos ? 240u : (unsigned)std::atoi(s_load.c_str() + cut + 1);
        if (present == when) saveStateRequest(false, s_load.substr(0, cut));
    }
}

// For the test driver (walk.py). PS2X_POSFILE=<file>: every third present, "present x y z yaw" of the first field object (the
// player). PS2X_SAVEREQ=<file>: when that file appears, a state is written under the name inside it.
void testDriverTick(const uint8_t *ram, unsigned present)
{
    static const char *s_pos = std::getenv("PS2X_POSFILE"), *s_req = std::getenv("PS2X_SAVEREQ");
    // PS2X_TESTHP=1: Jack's health stays full, for test runs through long stretches. Off unless asked for.
    // 63e05c = Jack's record + c (health now, then most). The game itself gets there by [[[37fe88] + 54] + 20] + 370 * person.
    static const bool s_hp = std::getenv("PS2X_TESTHP") != nullptr;
    if (s_hp)
    {
        uint32_t now, most; std::memcpy(&now, ram + 0x63E05Cu, 4); std::memcpy(&most, ram + 0x63E060u, 4);
        if (now != 0u && now < most && most <= 9999u) std::memcpy(const_cast<uint8_t *>(ram) + 0x63E05Cu, &most, 4);
    }
    // PS2X_TESTHIT=N: in a fight (program image 4), enemies with at most N health fall at the first hit. For long walks between
    // two places only: it says nothing about how hard a fight is. Off unless asked for. A living enemy's health record (now, most, 0,
    // 99999) is known by what stands before it: "yReM", and six words back a pointer to 0x70 behind itself.
    // What stands there is a block of the game's heap: 4D655279 is the mark before each of its blocks. 99999 is the limit of the most health this one can have.
    static const uint32_t s_hit = std::getenv("PS2X_TESTHIT") ? static_cast<uint32_t>(std::atoi(std::getenv("PS2X_TESTHIT"))) : 0u;
    if (s_hit != 0u && present % 30u == 0u)
    {
        auto word = [&](uint32_t a) { uint32_t v; std::memcpy(&v, ram + a, 4); return v; };
        if (word(0x381184u) == 4u)
            for (uint32_t a = 0x800000u; a < 0x1800000u; a += 4u)
                if (word(a - 4u) == 0x4D655279u && word(a + 0xCu) == 99999u && word(a - 0x18u) == a + 0x70u && word(a) > 1u && word(a + 4u) <= s_hit)
                {
                    const uint32_t one = 1u; std::memcpy(const_cast<uint8_t *>(ram) + a, &one, 4);
                }
        // PS2X_TESTFRIENDS=3,c9 (person numbers, hex): with it people count as well, all who stand in the fight except Jack and those
        // named. A person's record lies at a fixed place, 0x370 bytes each from 0x63E05C on: now, most, a small number (0; 10 for the orc fe), 9999 (99999 for the dragon a2, who gets 10 back
        // about every second: weakening him once in a saved state is not enough).
        // Of those four numbers the third is what running effects add to the most health, the fourth the limit for the most (save-data.md).
        static const char *s_friends = std::getenv("PS2X_TESTFRIENDS");
        const uint32_t manager = word(0x37FE88u), count = manager ? std::min(word((manager & 0x1FFFFFFu) + 0x10u), 64u) : 0u, table = manager ? word((manager & 0x1FFFFFFu) + 0x14u) & 0x1FFFFFFu : 0u;
        if (s_friends != nullptr && word(0x381184u) == 4u && table != 0u && table + count * 0x80u <= PS2_RAM_SIZE)
            for (uint32_t i = 0u; i < count; ++i)
            {
                const uint32_t id = word(table + i * 0x80u);
                if (id < 2u || id >= 0x140u || word(table + i * 0x80u + 0x58u) == 0u) continue;
                bool is_friend = false;
                for (const char *c = s_friends; *c != '\0';)
                {
                    char *end = nullptr; const unsigned long n = std::strtoul(c, &end, 16);
                    if (end == c) break;
                    is_friend = is_friend || n == id; c = *end == ',' ? end + 1 : end;
                }
                const uint32_t a = 0x63E05Cu + (id - 1u) * 0x370u;
                if (is_friend || word(a + 8u) > 100u || (word(a + 0xCu) != 9999u && word(a + 0xCu) != 99999u) || word(a) <= 1u || word(a + 4u) > s_hit) continue;
                const uint32_t one = 1u; std::memcpy(const_cast<uint8_t *>(ram) + a, &one, 4);
            }
    }
    // PS2X_TESTPEACE=1: in the field (program image 3) monsters (ids 0x300 to 0x7FF) that come within 900 of Jack are put 6000 further away,
    // so that no fight stops a long walk over ground that has been tested before. Not while a scene runs: its actors
    // may carry such ids (guardsman 428), and a scene that waits for one to arrive would wait for ever. Not for stretches where the story needs a monster.
    static const bool s_peace = std::getenv("PS2X_TESTPEACE") != nullptr;
    if (s_peace)
    {
        auto word = [&](uint32_t a) { uint32_t v = 0u; a &= 0x1FFFFFFu; if (a + 4u <= PS2_RAM_SIZE) std::memcpy(&v, ram + a, 4); return v; };
        auto real = [&](uint32_t a) { const uint32_t v = word(a); float f; std::memcpy(&f, &v, 4); return f; };
        const uint32_t manager = word(0x37FE88u), count = manager ? std::min(word(manager + 0x10u), 64u) : 0u, table = manager ? word(manager + 0x14u) : 0u;
        uint32_t jack = 0u;
        for (uint32_t i = 0u; table != 0u && i < count && jack == 0u; ++i)
            if (word(table + i * 0x80u) == 1u) jack = word(table + i * 0x80u + 0x5Cu) & 0x1FFFFFFu;
        const bool scene = (word(word(word(0x37F850u) + 0x164u) + 0x10u) & 1u) != 0u;      // story flag 0: a scene or conversation runs
        if (jack != 0u && !scene && word(0x381184u) == 3u)
            for (uint32_t i = 0u; i < count; ++i)
            {
                const uint32_t id = word(table + i * 0x80u), at = word(table + i * 0x80u + 0x5Cu) & 0x1FFFFFFu;
                if (id < 0x300u || id >= 0x800u || at == 0u || at + 0x2Cu > PS2_RAM_SIZE) continue;
                if (std::hypot(real(at + 0x20u) - real(jack + 0x20u), real(at + 0x28u) - real(jack + 0x28u)) > 900.0f) continue;
                const float x = real(at + 0x20u) + 6000.0f; std::memcpy(const_cast<uint8_t *>(ram) + at + 0x20u, &x, 4);
            }
    }
    if (s_pos != nullptr && present % 3u == 0u)
    {
        auto word = [&](uint32_t a) { uint32_t v = 0u; a &= 0x1FFFFFFu; if (a + 4u <= PS2_RAM_SIZE) std::memcpy(&v, ram + a, 4); return v; };
        auto real = [&](uint32_t a) { const uint32_t v = word(a); float f; std::memcpy(&f, &v, 4); return f; };
        const uint32_t manager = word(0x37FE88u), count = manager ? std::min(word(manager + 0x10u), 64u) : 0u; uint32_t table = manager ? word(manager + 0x14u) : 0u, place = 0u;
        for (uint32_t i = 0u; table != 0u && i < count && place == 0u; ++i, table += 0x80u)     // Jack is id 1, not always the first
            if (word(table) == 1u) place = word(table + 0x5Cu);
        if (place != 0u)
            if (std::FILE *f = std::fopen(s_pos, "wb"))
            {
                std::fprintf(f, "%u %.1f %.1f %.1f %.1f", present, real(place + 0x20u), real(place + 0x24u), real(place + 0x28u),
                             2.0 * std::atan2(real(place + 0x34u), real(place + 0x3Cu)) * 57.29578);
                std::fprintf(f, " %u", word(0x381184u)); std::fprintf(f, " hp=%u/%u/%u", word(0x63E05Cu), word(0x63E060u), word(word(0x37F850u + 0x164u) + 0x10u) & 1u);     // third: story flag 0, a scene or conversation is running
                    // 3 field, 4 battle; then the other objects
                for (uint32_t i = 0u, o = word(manager + 0x14u); i < count; ++i, o += 0x80u)
                    if (const uint32_t at = word(o + 0x5Cu); at != 0u && word(o) > 1u)
                        std::fprintf(f, " %x,%.0f,%.0f", word(o), real(at + 0x20u), real(at + 0x28u));
                std::fclose(f);
            }
    }
    if (s_req != nullptr && present % 10u == 0u)
        if (std::FILE *f = std::fopen(s_req, "rb"))
        {
            char name[128] = {}; const size_t n = std::fread(name, 1, sizeof name - 1u, f); std::fclose(f);
            if (n != 0u && std::remove(s_req) == 0) saveStateRequest(true, name);
        }
}

static const uint8_t *s_ram = nullptr;
void saveStateRam(const uint8_t *ram) { s_ram = ram; }
static void saveWhere(EeScheduler &, SaveHead &h)
{
    if (s_ram == nullptr) return;
    auto word = [&](uint32_t a) { uint32_t v = 0u; a &= 0x1FFFFFFu; if (a + 4u <= PS2_RAM_SIZE) std::memcpy(&v, s_ram + a, 4); return v; };
    const uint32_t o = word(0x37F9B4u); if (o == 0u || word(0x381184u) < 3u) return;
    // Counters of the clock: 60 a second of the game's day, 5184000 a day. Bit 29 of the saved part's first word says which of two is in use.
    const uint32_t clock = word(o + 8u + 4u * ((word(o) >> 29) & 1u)), day = clock / 5184000u, minute = clock % 5184000u / 3600u;
    std::snprintf(h.where, kInfoAt, "Day %u, %u:%02u", day + 1u, minute / 60u, minute % 60u);
    // What the list of saves shows, as Save_Fill (3b1ee0) takes it for the game's own saves.
    static_assert(kInfoAt + sizeof(SaveInfo) <= sizeof h.where); SaveInfo i{{'R', 'S', 'I', '1'}, word(word(0x37F1F8u) + 8u), 0u, 0u, 1u, {}}; const uint32_t story = word(0x37F850u + 0x164u), actors = word(0x37FE88u), list = actors ? word(actors + 0x54u) : 0u, table = list ? word(list + 0x20u) : 0u;
    const auto byte = [&](uint32_t a) { return (uint8_t)(word(a & ~3u) >> 8u * (a & 3u)); }; const auto person = [&](uint32_t at) { const uint32_t v = word(at & ~3u); return at & 2u ? v >> 16 : v & 0xFFFFu; };
    i.chapter = (uint16_t)((word(o + 0x500u) & 0x1Fu) | (word(word(0x37FE78u) + 4u) & 0x3FFu) << 5 | 0x8000u); uint32_t f = 0u; for (uint32_t k = 0; k < 5u; ++k) f |= (word(story + 0x10u + 4u * ((0x1C6u + k) >> 5)) >> ((0x1C6u + k) & 31u) & 1u) << k; i.flags = (uint8_t)((f << 3 & 0x80u) | (f & 0xFu));
    if (table != 0u)
    {
        const uint32_t leader = person(o + 0x830u); if (leader < 0x131u) i.level = byte(table + 0x370u * leader + 0xCu + 0x25u);
        for (uint32_t k = 0; k < 4u; ++k) if (const uint32_t who = person(o + 0x834u + 4u * k); who > 0u && who < 0x131u) i.people[k] = who | (uint32_t)byte(table + 0x370u * who + 0xCu + 0x77u) << 24;
    }
    std::memcpy(h.where + kInfoAt, &i, sizeof i);
}
bool saveStateInGame() { uint32_t v = 0u; if (s_ram != nullptr) std::memcpy(&v, s_ram + 0x381184u, 4); return v >= 3u; }
