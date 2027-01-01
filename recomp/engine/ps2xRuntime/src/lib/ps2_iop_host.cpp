#include <atomic>
#include "ps2_iop_host.h"
#include "runtime/ee_scheduler.h"
#include <cmath>
#include <cstdio>

#include "ps2_runtime.h"
#include "ps2_stubs.h"
#include "Kernel/Stubs/SIF.h"
#include "runtime/ps2_memory.h"
#include "Kernel/Stubs/MemoryCard.h"
#include "Kernel/Stubs/Pad.h" // PadDebugSnapshot / getPadDebugSnapshot, for readPadState
#include "Kernel/Syscalls/Common.h"
#include "runtime/player_rumble.h"
#include "runtime/player_buttons.h"

#include <algorithm>
#include <chrono>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <string>
#include <filesystem>
#include <iostream>
#include <limits>
#include <utility>

#if !defined(_WIN32)
#include <sys/types.h>
#endif

PS2IopHostAdapter::CallScope::CallScope(PS2IopHostAdapter &owner, R5900Context *context, uint8_t *rdram)
    : m_lock(owner.m_callMutex),
      m_owner(&owner),
      m_previousContext(owner.m_activeContext),
      m_previousRdram(owner.m_activeRdram),
      m_previousToken(owner.m_activeToken)
{
    m_token = owner.m_nextToken++;
    if (m_token == 0)
    {
        m_token = owner.m_nextToken++;
    }
    owner.m_activeContext = context;
    owner.m_activeRdram = rdram;
    owner.m_activeToken = m_token;
}

PS2IopHostAdapter::CallScope::~CallScope()
{
    release();
}

PS2IopHostAdapter::CallScope::CallScope(CallScope &&other) noexcept
    : m_lock(std::move(other.m_lock)),
      m_owner(std::exchange(other.m_owner, nullptr)),
      m_previousContext(other.m_previousContext),
      m_previousRdram(other.m_previousRdram),
      m_previousToken(other.m_previousToken),
      m_token(other.m_token)
{
}

PS2IopHostAdapter::CallScope &PS2IopHostAdapter::CallScope::operator=(CallScope &&other) noexcept
{
    if (this != &other)
    {
        release();
        m_lock = std::move(other.m_lock);
        m_owner = std::exchange(other.m_owner, nullptr);
        m_previousContext = other.m_previousContext;
        m_previousRdram = other.m_previousRdram;
        m_previousToken = other.m_previousToken;
        m_token = other.m_token;
    }
    return *this;
}

void PS2IopHostAdapter::CallScope::release()
{
    if (m_owner)
    {
        m_owner->m_activeContext = m_previousContext;
        m_owner->m_activeRdram = m_previousRdram;
        m_owner->m_activeToken = m_previousToken;
        m_owner = nullptr;
    }
}

PS2IopHostAdapter::PS2IopHostAdapter(PS2Runtime &runtime)
    : m_runtime(runtime)
{
}

PS2IopHostAdapter::~PS2IopHostAdapter()
{
    std::lock_guard<std::mutex> lock(m_hostFileMutex);
    for (auto &[handle, file] : m_hostFiles)
    {
        (void)handle;
        if (file.stream)
        {
            std::fclose(file.stream);
        }
    }
    m_hostFiles.clear();
}

PS2IopHostAdapter::CallScope PS2IopHostAdapter::enterCall(R5900Context *context, uint8_t *rdram)
{
    return CallScope(*this, context, rdram);
}

bool PS2IopHostAdapter::guestRange(uint32_t address, size_t size, uint8_t *&begin) const
{
    begin = nullptr;
    uint8_t *const rdram = m_activeRdram
                               ? m_activeRdram
                               : m_runtime.memory().getRDRAM();
    if (!rdram)
    {
        return false;
    }
    if (size == 0)
    {
        begin = getMemPtr(rdram, address);
        return begin != nullptr;
    }
    if (size - 1 > std::numeric_limits<uint32_t>::max() - address)
    {
        return false;
    }
    uint8_t *const first = getMemPtr(rdram, address);
    uint8_t *const last = getMemPtr(rdram, address + static_cast<uint32_t>(size - 1));
    if (!first || !last || last < first || static_cast<size_t>(last - first) != size - 1)
    {
        return false;
    }
    begin = first;
    return true;
}

bool PS2IopHostAdapter::readGuest(uint32_t address, void *destination, size_t size) const
{
    if (!destination && size != 0)
    {
        return false;
    }
    if (ps2_stubs::isSifIopHeapAddress(address))
    {
        return ps2_stubs::readSifIopHeap(address, destination, size);
    }

    uint8_t *source = nullptr;
    if (!guestRange(address, size, source))
    {
        return false;
    }
    if (size != 0)
    {
        std::memcpy(destination, source, size);
    }
    return true;
}

bool PS2IopHostAdapter::writeGuest(uint32_t address, const void *source, size_t size)
{
    if (!source && size != 0)
    {
        return false;
    }
    if (ps2_stubs::isSifIopHeapAddress(address))
    {
        return ps2_stubs::writeSifIopHeap(address, source, size);
    }

    uint8_t *destination = nullptr;
    if (!guestRange(address, size, destination))
    {
        return false;
    }
    if (size != 0)
    {
        uint8_t *const rdram = m_activeRdram ? m_activeRdram : m_runtime.memory().getRDRAM();
        ps2TraceGuestRangeWrite(rdram, address, static_cast<uint32_t>(size), "IopHost::writeGuest", nullptr);
        std::memcpy(destination, source, size);
    }
    return true;
}

bool PS2IopHostAdapter::zeroGuest(uint32_t address, size_t size)
{
    if (ps2_stubs::isSifIopHeapAddress(address))
    {
        return ps2_stubs::zeroSifIopHeap(address, size);
    }

    uint8_t *destination = nullptr;
    if (!guestRange(address, size, destination))
    {
        return false;
    }
    if (size != 0)
    {
        uint8_t *const rdram = m_activeRdram ? m_activeRdram : m_runtime.memory().getRDRAM();
        ps2TraceGuestRangeWrite(rdram, address, static_cast<uint32_t>(size), "IopHost::zeroGuest", nullptr);
        std::memset(destination, 0, size);
    }
    return true;
}

bool PS2IopHostAdapter::normalizeGuestAddress(uint32_t address, uint32_t &normalized) const
{
    if (ps2_stubs::isSifIopHeapAddress(address))
    {
        normalized = address;
        return ps2_stubs::isSifIopHeapRange(address, 0u);
    }

    bool scratchpad = false;
    if (!ps2ResolveGuestPointer(address, normalized, scratchpad) || scratchpad)
    {
        normalized = 0;
        return false;
    }
    return true;
}

uint32_t PS2IopHostAdapter::allocateIopHandle(ps2x::iop::IopHandleKind kind)
{
    uint8_t *const rdram = m_activeRdram
                               ? m_activeRdram
                               : m_runtime.memory().getRDRAM();
    if (!rdram)
    {
        return 0;
    }
    return kind == ps2x::iop::IopHandleKind::RpcPacket
               ? rpcAllocPacketAddr(rdram)
               : rpcAllocServerAddr(rdram);
}

uint32_t PS2IopHostAdapter::allocateGuest(uint32_t size, uint32_t alignment)
{
    return m_runtime.guestMalloc(size, alignment);
}

void PS2IopHostAdapter::freeGuest(uint32_t address)
{
    m_runtime.guestFree(address);
}

void PS2IopHostAdapter::audioCommand(uint32_t sid,
                                     uint32_t function,
                                     ps2x::iop::GuestBuffer send,
                                     ps2x::iop::GuestBuffer receive)
{
    uint8_t *sendPointer = nullptr;
    uint8_t *receivePointer = nullptr;
    if (send.address && !guestRange(send.address, send.size, sendPointer))
    {
        sendPointer = nullptr;
    }
    if (receive.address && !guestRange(receive.address, receive.size, receivePointer))
    {
        receivePointer = nullptr;
    }
    m_runtime.audioBackend().onSoundCommand(sid,
                                            function,
                                            sendPointer,
                                            send.size,
                                            receivePointer,
                                            receive.size);
}

namespace
{
    // Poll PS2X_PAD_FILE for a hex libpad button mask and publish it as the pad override.
    //
    // The file holds the HELD bits (runs/pd.ps1 writes e.g. "0008" for START, "4000" for CROSS).
    // PS2 pad data on the wire is ACTIVE-LOW, and setPadOverrideState stores the wire value --
    // its default is 0xFFFF, "nothing pressed" -- so the held mask is INVERTED here. Getting
    // this backwards reads as "every button held forever", which the boot interprets as a
    // button combination and diverts on.
    //
    // Throttled: dbcman polls per port per frame, and re-opening a file 120x/s to read four
    // hex digits is pure waste. A torn read leaves the previous mask in place, and pd.ps1
    // writes atomically (temp + Move) anyway.
    void pollScriptedPadFile()
    {
        static const char *const s_padFile = std::getenv("PS2X_PAD_FILE");
        if (s_padFile == nullptr || s_padFile[0] == '\0')
        {
            return;
        }

        static std::chrono::steady_clock::time_point s_nextPoll{};
        const auto now = std::chrono::steady_clock::now();
        if (now < s_nextPoll)
        {
            return;
        }
        s_nextPoll = now + std::chrono::milliseconds(8);

        std::ifstream file(s_padFile);
        if (!file.is_open())
        {
            return;
        }
        std::string text;
        std::getline(file, text);
        if (text.empty())
        {
            return;
        }

        unsigned long parsed = 0ul;
        try
        {
            parsed = std::stoul(text, nullptr, 16);
        }
        catch (const std::exception &)
        {
            return; // a half-written file keeps the previous mask
        }

        const uint16_t held = static_cast<uint16_t>(parsed & 0xFFFFu);
        // Optional after the buttons: left stick X and Y in hex, 00..FF, 80 is the middle ("0000 80 00" = forward).
        unsigned lx = 0x80u, ly = 0x80u;
        (void)std::sscanf(text.c_str(), "%*x %x %x", &lx, &ly);
        ps2_stubs::setPadOverrideState(static_cast<uint16_t>(~held & 0xFFFFu),
                                       static_cast<uint8_t>(lx), static_cast<uint8_t>(ly), 0x80u, 0x80u);

        // EDGE-TRIGGERED, not sampled. dbcman's own padState line prints #1,2,3 then every
        // 2000 calls, which at ~120 polls/s is one sample per ~16 s -- a 3 s button hold can
        // fall entirely between two samples, so "buttons=0xffff in every sample" is not
        // evidence that a press failed to arrive. Logging the TRANSITION cannot miss it.
        static uint16_t s_lastHeld = 0xFFFFu; // impossible first value forces one line
        if (held != s_lastHeld)
        {
            s_lastHeld = held;
            std::cerr << "[padinj] mask=0x" << std::hex << held
                      << " -> wire=0x" << static_cast<uint16_t>(~held & 0xFFFFu)
                      << std::dec << std::endl;
        }
    }

    // PS2X_PILOT=<hex id>: a test player. In battle it walks object 1 (Jack) up to the object with that id and
    // strikes when near; elsewhere it taps CROSS.
    void pilotPad(const uint8_t *ram)
    {
        static const char *const s_pilot = std::getenv("PS2X_PILOT");
        if (s_pilot == nullptr || s_pilot[0] == '\0' || ram == nullptr)
            return;
        static const uint32_t s_id = static_cast<uint32_t>(std::strtoul(s_pilot, nullptr, 16));
        static uint32_t s_tick = 0;
        ++s_tick;
        const auto word = [ram](uint32_t a) { uint32_t v = 0; std::memcpy(&v, ram + (a & 0x1FFFFFCu), 4); return v; };
        const auto real = [ram](uint32_t a) { float v = 0; std::memcpy(&v, ram + (a & 0x1FFFFFCu), 4); return v; };
        const uint16_t tap = (s_tick % 24u) < 6u ? 0x4000u : 0u;
        uint32_t me = 0, other = 0;
        // 381184: number of the program in the swap area, 4 = fight. 37fe88: list of the actors: +10 how many places are in use, +14 the actors, 80 bytes (hex) each: +0 who, +5c place in the room.
        if (word(0x381184u) == 4u)
        {
            const uint32_t m = word(0x37fe88u), n = word(m + 0x10u), t = word(m + 0x14u);
            for (uint32_t i = 0; m != 0 && t != 0 && i < n && i < 256u; ++i)
            {
                const uint32_t id = word(t + i * 0x80u), place = word(t + i * 0x80u + 0x5cu);
                if (id == 1u && me == 0) me = place;      // later ones are his speaking portrait
                if (id == s_id) other = place;
            }
        }
        if (me == 0 || other == 0)
        {
            ps2_stubs::setPadOverrideState(static_cast<uint16_t>(~tap), 0x80u, 0x80u, 0x80u, 0x80u);
            return;
        }
        const float x = real(me + 0x20u), z = real(me + 0x28u);
        const float dx = real(other + 0x20u) - x, dz = real(other + 0x28u) - z, far = std::sqrt(dx * dx + dz * dz);
        if (s_tick % 120u == 0u)
            std::cerr << "[pilot] at " << x << ' ' << z << ", opponent " << far << " away" << std::endl;
        // The stick is relative to the camera, whose matrix is at +0x90 (PadBrain_Update, 003A3300 of the fight program, turns it the same way).
        // 37fe78: the room, +1514 what leads the camera, +10 of that the camera itself.
        const uint32_t view = word(word(word(0x37fe78u) + 0x1514u) + 0x10u);
        const float fx = real(view + 0x98u), fz = real(view + 0xb8u), size = std::sqrt(fx * fx + fz * fz) * far;
        if (!(size > 0.001f))
            return;
        const float sx = (dx * fz - dz * fx) / size, sy = -(dx * fx + dz * fz) / size;
        ps2_stubs::setPadOverrideState(static_cast<uint16_t>(~(far < 130.0f ? tap : 0u)), static_cast<uint8_t>(128.0f + 127.0f * sx),
                                       static_cast<uint8_t>(128.0f + 127.0f * sy), 0x80u, 0x80u);
    }
}

void PS2IopHostAdapter::setPadMotors(uint32_t port, uint8_t small, uint8_t big)
{
    if (port == 0u) rumbleGame(small, big);
}

bool PS2IopHostAdapter::readPadState(uint32_t port, uint32_t slot, uint8_t *data, size_t size)
{
    if (port == 0u)
    {
        rumbleAlive(); padRead();
        // The game's own switch for vibration (pads +298) goes by the Vibration row of its own settings and was off in every state looked at; the row in our menu decides instead. +29c: the game has asked which
        // motors there are, the answer is at +2aa. States saved before this driver knew of motors hold "none": let it ask again.
        uint8_t *const ram = m_runtime.memory().getRDRAM(); uint32_t pads = 0u; std::memcpy(&pads, ram + 0x37f1f8u, 4u); pads &= 0x1ffffffu;
        if (pads != 0u && pads < 0x1fffc00u)
        {
            ram[pads + 0x298u] = rumbleWished() ? 1u : 0u;
            if (ram[pads + 0x29cu] == 1u && (ram[pads + 0x2aau] & 3u) == 0u) ram[pads + 0x29cu] = 0u;
        }
    }
    if (!data || size < 32u)
    {
        return false;
    }

    // PS2X_PAD_FILE injection ("pad mode 6"): poll a file holding a hex libpad mask.
    //
    // â›” THIS HAD NO CONSUMER. runs/pd.ps1 has been writing masks to that file all along, and
    // the merge deleted the only code that read it (setPadOverrideStateForward and its
    // ps2_runtime.cpp call site), so `setPadOverrideState` was defined and NEVER CALLED --
    // every scripted press went into the void with no error anywhere. Driven from here because
    // this is the exact function dbcman polls for a libdbc title, so if input reaches the game
    // at all it reaches it through this line.
    //
    // Why a file and not keystrokes: raylib's IsKeyDown only reports keys while the window has
    // focus, so a run launched in the background can never press anything through the normal
    // path (and SendKeys+SetForegroundWindow is forbidden here).
    pollScriptedPadFile();
    pilotPad(m_runtime.memory().getRDRAM());

    // Scripted injection takes precedence over the live backend.
    const ps2_stubs::PadDebugSnapshot snapshot = ps2_stubs::getPadDebugSnapshot();
    if (snapshot.overrideEnabled)
    {
        std::memset(data, 0, 32u);
        data[0] = 0x01u;
        data[1] = 0x73u; // DualShock: the game only enables sticks when the caps say so
        data[2] = static_cast<uint8_t>(snapshot.overrideButtons & 0xFFu);
        data[3] = static_cast<uint8_t>((snapshot.overrideButtons >> 8) & 0xFFu);
        data[4] = snapshot.overrideRx;
        data[5] = snapshot.overrideRy;
        data[6] = snapshot.overrideLx;
        data[7] = snapshot.overrideLy;
        return true;
    }

    // â›” NOT ps2_stubs::readPadPortData: that hard-requires PadPortState::open, which only
    // scePadPortOpen sets, and a libdbc game never calls scePadPortOpen -- it would return
    // false forever and the controller would read as permanently absent.
    return m_runtime.padBackend().readState(static_cast<int>(port),
                                            static_cast<int>(slot),
                                            data,
                                            size);
}

void PS2IopHostAdapter::postEeSifCommand(uint32_t cid, uint32_t dataSize)
{
    // Queue only. Delivery runs at the tail of sceSifSetDma, where we are in guest context and
    // may legally transfer to the EE dispatcher; here we are mid-transfer inside the IOP
    // subsystem's notify path, which is not a safe place to hand control to the guest.
    ps2_stubs::noteEeToIopSifCmd(cid, dataSize);
    m_runtime.eeScheduler().postEvent(EeEvent{EeEventType::Dmac}); // delivered some microseconds later, see handleEvent
}

std::string PS2IopHostAdapter::hostPath(ps2x::iop::HostPathKind kind) const
{
    const PS2Runtime::IoPaths &paths = PS2Runtime::getIoPaths();
    switch (kind)
    {
    case ps2x::iop::HostPathKind::CdRoot:
        return paths.cdRoot.string();
    case ps2x::iop::HostPathKind::CdImage:
        return paths.cdImage.string();
    case ps2x::iop::HostPathKind::HostRoot:
        return paths.hostRoot.string();
    case ps2x::iop::HostPathKind::MemoryCardRoot:
        return paths.mcRoot.string();
    case ps2x::iop::HostPathKind::ElfDirectory:
    default:
        return paths.elfDirectory.string();
    }
}

std::string PS2IopHostAdapter::translateGuestPath(std::string_view path) const
{
    return translatePs2Path(std::string(path).c_str());
}

uint64_t PS2IopHostAdapter::openHostFile(std::string_view path)
{
    if (path.empty())
    {
        return 0u;
    }

    const std::filesystem::path hostPath{std::string(path)};
#if defined(_WIN32)
    std::FILE *stream = ::_wfopen(hostPath.c_str(), L"rb");
#else
    std::FILE *stream = std::fopen(hostPath.string().c_str(), "rb");
#endif
    if (!stream)
    {
        return 0u;
    }

    std::error_code error;
    const uint64_t size = std::filesystem::file_size(hostPath, error);
    if (error)
    {
        std::fclose(stream);
        return 0u;
    }

    std::lock_guard<std::mutex> lock(m_hostFileMutex);
    uint64_t handle = m_nextHostFileHandle++;
    if (handle == 0u)
    {
        handle = m_nextHostFileHandle++;
    }
    m_hostFiles.emplace(handle, HostFile{stream, size});
    return handle;
}

extern std::atomic<uint64_t> g_discBytes;   // Kernel/EeScheduler.cpp
bool PS2IopHostAdapter::hostFileSize(uint64_t handle, uint64_t &size) const
{
    size = 0u;
    std::lock_guard<std::mutex> lock(m_hostFileMutex);
    const auto it = m_hostFiles.find(handle);
    if (it == m_hostFiles.end() || !it->second.stream)
    {
        return false;
    }
    size = it->second.size;
    return true;
}

bool PS2IopHostAdapter::readHostFile(uint64_t handle,
                                     uint64_t offset,
                                     void *destination,
                                     size_t size,
                                     size_t &bytesRead)
{
    bytesRead = 0u;
    if (!destination && size != 0u)
    {
        return false;
    }

    std::lock_guard<std::mutex> lock(m_hostFileMutex);
    const auto it = m_hostFiles.find(handle);
    if (it == m_hostFiles.end() || !it->second.stream)
    {
        return false;
    }

#if defined(_WIN32)
    if (offset > static_cast<uint64_t>(std::numeric_limits<int64_t>::max()) ||
        _fseeki64(it->second.stream, static_cast<int64_t>(offset), SEEK_SET) != 0)
#else
    if (offset > static_cast<uint64_t>(std::numeric_limits<off_t>::max()) ||
        fseeko(it->second.stream, static_cast<off_t>(offset), SEEK_SET) != 0)
#endif
    {
        return false;
    }

    bytesRead = size == 0u
                    ? 0u
                    : std::fread(destination, 1u, size, it->second.stream);
    g_discBytes += bytesRead;
    if (bytesRead < size && std::ferror(it->second.stream))
    {
        std::clearerr(it->second.stream);
        return false;
    }
    return true;
}

void PS2IopHostAdapter::closeHostFile(uint64_t handle)
{
    std::FILE *stream = nullptr;
    {
        std::lock_guard<std::mutex> lock(m_hostFileMutex);
        const auto it = m_hostFiles.find(handle);
        if (it == m_hostFiles.end())
        {
            return;
        }
        stream = it->second.stream;
        m_hostFiles.erase(it);
    }
    if (stream)
    {
        std::fclose(stream);
    }
}

int32_t PS2IopHostAdapter::memoryCard(const ps2x::iop::MemoryCardRequest &request)
{
    using Handler = void (*)(uint8_t *, R5900Context *, PS2Runtime *);
    Handler handler = nullptr;
    switch (request.operation)
    {
    case ps2x::iop::MemoryCardOperation::Init:
        handler = ps2_stubs::sceMcInit;
        break;
    case ps2x::iop::MemoryCardOperation::GetInfo:
        handler = ps2_stubs::sceMcGetInfo;
        break;
    case ps2x::iop::MemoryCardOperation::Open:
        handler = ps2_stubs::sceMcOpen;
        break;
    case ps2x::iop::MemoryCardOperation::Close:
        handler = ps2_stubs::sceMcClose;
        break;
    case ps2x::iop::MemoryCardOperation::Seek:
        handler = ps2_stubs::sceMcSeek;
        break;
    case ps2x::iop::MemoryCardOperation::Read:
        handler = ps2_stubs::sceMcRead;
        break;
    case ps2x::iop::MemoryCardOperation::Write:
        handler = ps2_stubs::sceMcWrite;
        break;
    case ps2x::iop::MemoryCardOperation::Flush:
        handler = ps2_stubs::sceMcFlush;
        break;
    case ps2x::iop::MemoryCardOperation::Chdir:
        handler = ps2_stubs::sceMcChdir;
        break;
    case ps2x::iop::MemoryCardOperation::GetDir:
        handler = ps2_stubs::sceMcGetDir;
        break;
    case ps2x::iop::MemoryCardOperation::SetFileInfo:
        handler = ps2_stubs::sceMcSetFileInfo;
        break;
    case ps2x::iop::MemoryCardOperation::Delete:
        handler = ps2_stubs::sceMcDelete;
        break;
    case ps2x::iop::MemoryCardOperation::Format:
        handler = ps2_stubs::sceMcFormat;
        break;
    case ps2x::iop::MemoryCardOperation::Unformat:
        handler = ps2_stubs::sceMcUnformat;
        break;
    case ps2x::iop::MemoryCardOperation::Mkdir:
        handler = ps2_stubs::sceMcMkdir;
        break;
    }
    if (!handler)
    {
        return -1;
    }

    R5900Context context{};
    for (size_t i = 0; i < 4u; ++i)
    {
        setRegU32(&context, static_cast<int>(4 + i), request.arguments[i]);
    }

    // EE n32 ABI: the fifth argument travels in $t0 and the sixth in $t1, matching the
    // sceMc* stubs. PLAN 12.1723: $t1 was previously left at zero, which silently disabled
    // sceMcGetDir's entry copy-out (it reads its table pointer from register 9).
    setRegU32(&context, 8, request.arguments[4]);
    setRegU32(&context, 9, request.arguments[5]);

    handler(m_activeRdram ? m_activeRdram : m_runtime.memory().getRDRAM(),
            &context,
            &m_runtime);
    return ps2_stubs::getMemoryCardDebugSnapshot().lastResult;
}

bool PS2IopHostAdapter::hasGuestFunction(uint32_t address) const
{
    return m_runtime.hasFunction(address);
}

bool PS2IopHostAdapter::invokeGuestFunction(uint64_t callToken,
                                            uint32_t address,
                                            uint32_t a0,
                                            uint32_t a1,
                                            uint32_t a2,
                                            uint32_t a3,
                                            uint32_t *resultAddress)
{
    (void)callToken;
    (void)address;
    (void)a0;
    (void)a1;
    (void)a2;
    (void)a3;
    if (resultAddress)
    {
        *resultAddress = 0u;
    }
    return false;
}

void PS2IopHostAdapter::log(ps2x::iop::LogLevel level, std::string_view message)
{
    const char *prefix = "[ps2xIOP]";
    if (level == ps2x::iop::LogLevel::Warning)
    {
        prefix = "[ps2xIOP:warning]";
    }
    else if (level == ps2x::iop::LogLevel::Error)
    {
        prefix = "[ps2xIOP:error]";
    }
    // S12.2019: EMIT THE WHOLE LINE IN ONE CALL, OR IT TEARS.
    // This was `std::cerr << prefix << ' ' << message << std::endl;` -- FOUR separate writes.
    // Every other probe in the tree uses a single fprintf(stderr, ...), which the CRT makes
    // atomic against other fprintf calls; a << chain is not, so another thread can land between
    // the prefix and the message. Observed in runs/logs/ab_sel09/shimOFF.err at line 448:
    // "[ps2xIOP]" alone on a line, its content displaced past an injected [prescall] line.
    // Torn lines make LINE POSITION non-deterministic, which invalidated a cross-run milestone
    // comparison and voided S12.2018's phase percentages.
    std::string line;
    line.reserve(std::strlen(prefix) + message.size() + 2u);
    line.append(prefix);
    line.push_back(' ');
    line.append(message.data(), message.size());
    line.push_back(static_cast<char>(10));   // S12.2019: numeric, not an escape
    std::fwrite(line.data(), 1u, line.size(), stderr);
    std::fflush(stderr);
}

// ---- sound output ----
// The driver delivers one video frame of sound at a time; the audio device takes it from a ring.
// PS2X_MUTE=1 opens no device, PS2X_AUDIODUMP=FILE also writes raw 48 kHz stereo.
#include "raylib.h"
#include "runtime/player_menu.h"

extern std::atomic<bool> g_quickStart;     // Kernel/EeScheduler.cpp

namespace
{
    constexpr uint32_t kRing = 48000u; // one second
    constexpr uint32_t kMost = 12000u; // never more than 250 ms waiting, or the sound stays late after a fast-forward
    int16_t g_ring[kRing * 2u];
    std::atomic<uint32_t> g_ringIn{0u}, g_ringOut{0u};
    bool g_playing = false; // audio thread only
    std::atomic<uint32_t> g_ringEmpty{0u}; // how often nothing was left to play

    void pullAudio(void *buffer, unsigned int frames)
    {
        auto *out = static_cast<int16_t *>(buffer);
        uint32_t at = g_ringOut.load(std::memory_order_relaxed);
        const uint32_t have = g_ringIn.load(std::memory_order_acquire) - at;
        if (!g_playing && have >= 2400u) g_playing = true; // start with 50 ms in hand
        for (unsigned int i = 0; i < frames; ++i)
        {
            const bool ok = g_playing && i < have;
            out[i * 2u] = ok ? g_ring[(at % kRing) * 2u] : 0;
            out[i * 2u + 1u] = ok ? g_ring[(at % kRing) * 2u + 1u] : 0;
            if (ok) ++at; else g_playing = false;
        }
        g_ringOut.store(at, std::memory_order_release);
    }
}

const int16_t *playerSoundMix(const int16_t *stereo, uint32_t frames);        // player_sound.cpp
void PS2IopHostAdapter::audioOut(const int16_t *stereo, uint32_t frames)
{
    stereo = playerSoundMix(stereo, frames);
    static std::FILE *const dump = []() -> std::FILE * { const char *e = std::getenv("PS2X_AUDIODUMP"); return e && *e ? std::fopen(e, "wb") : nullptr; }();
    if (dump) { std::fwrite(stereo, 4u, frames, dump); std::fflush(dump); }
    static int open = [] { const char *e = std::getenv("PS2X_MUTE"); return e && e[0] != '0' ? -1 : 0; }(), loud = 10;
    static AudioStream stream{};
    if (open < 0) return;
    if (!open)
    {
        if (!IsAudioDeviceReady()) return;
        SetAudioStreamBufferSizeDefault(800);
        stream = LoadAudioStream(48000u, 16u, 2u);
        SetAudioStreamCallback(stream, pullAudio);
        PlayAudioStream(stream);
        open = 1;
    }
    if (const int now = std::clamp(playerSetting("volume", 10), 0, 10); now != loud) SetAudioStreamVolume(stream, (loud = now) / 10.0f);
    uint32_t at = g_ringIn.load(std::memory_order_relaxed);
    const uint32_t waiting = at - g_ringOut.load(std::memory_order_acquire), room = waiting < kMost ? kMost - waiting : 0u;
    static const bool s_log = std::getenv("PS2X_SOUNDLOG") != nullptr; static uint64_t s_made = 0u; static auto s_since = std::chrono::steady_clock::now(); s_made += frames;
    if (s_log && s_made >= 48000u) { const auto t = std::chrono::steady_clock::now(); std::fprintf(stderr, "[sound] %.0f samples a second, %u waiting, empty %u times, cut %d\n", s_made / std::chrono::duration<double>(t - s_since).count(), waiting, g_ringEmpty.load(), (int)frames - (int)std::min(frames, room)); s_made = 0u; s_since = t; }
    if (g_quickStart) return;                                   // behind the black window
    // What waits is how late the sound is. After a start or a stall up to a quarter of a second piles up; it is worked off by playing one percent faster, which nobody hears.
    static uint32_t least = kMost, rounds = 0u; static bool hurry = false; least = std::min(least, waiting);
    if (++rounds == 30u) { hurry = least > (hurry ? 3600u : 4800u); least = kMost; rounds = 0u; }
    static double from = 0.0; static int16_t last[2] = {}; const double step = hurry ? 1.01 : 1.0; if (!hurry) from = 0.0;
    for (uint32_t made = 0u; from < (double)frames && made < room; from += step, ++made, ++at)
    {
        const uint32_t i = (uint32_t)from; const float part = (float)(from - i);
        for (uint32_t k = 0u; k < 2u; ++k) { const float b = stereo[i * 2u + k], a = i ? stereo[(i - 1u) * 2u + k] : last[k]; g_ring[(at % kRing) * 2u + k] = hurry ? (int16_t)(a + (b - a) * part) : stereo[i * 2u + k]; }
    }
    from = std::max(0.0, from - frames); last[0] = stereo[frames * 2u - 2u]; last[1] = stereo[frames * 2u - 1u];
    g_ringIn.store(at, std::memory_order_release);
}
