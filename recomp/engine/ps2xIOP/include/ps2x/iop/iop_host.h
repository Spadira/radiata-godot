#pragma once

#include "ps2x/iop/iop_types.h"

#include <array>
#include <cstddef>
#include <cstdint>
#include <string>
#include <string_view>

namespace ps2x::iop
{
    enum class HostPathKind : uint32_t
    {
        ElfDirectory = 0,
        CdRoot = 1,
        CdImage = 2,
        HostRoot = 3,
        MemoryCardRoot = 4,
    };

    enum class LogLevel : uint32_t
    {
        Debug = 0,
        Info = 1,
        Warning = 2,
        Error = 3,
    };

    enum class MemoryCardOperation : uint32_t
    {
        Init,
        GetInfo,
        Open,
        Close,
        Seek,
        Read,
        Write,
        Flush,
        Chdir,
        GetDir,
        SetFileInfo,
        Delete,
        Format,
        Unformat,
        Mkdir,
    };

    struct MemoryCardRequest
    {
        MemoryCardOperation operation = MemoryCardOperation::Init;
        // PLAN 12.1723: SIX, not five. The EE n32 ABI carries argument 5 in $t0 and
        // argument 6 in $t1, and sceMcGetDir reads its destination table pointer from
        // $t1 (MemoryCard.cpp: "getRegU32(ctx, 9)"). While this array was five wide that
        // register was never populated, so tableAddr was ALWAYS 0 and GetDir returned an
        // entry COUNT while copying no entries to the guest -- invisible on an empty card
        // (count 0), silently fatal on a card with saves.
        std::array<uint32_t, 6> arguments{};
    };

    class IopHost
    {
    public:
        virtual ~IopHost() = default;

        virtual bool readGuest(uint32_t address, void *destination, size_t size) const = 0;
        virtual bool writeGuest(uint32_t address, const void *source, size_t size) = 0;
        virtual bool zeroGuest(uint32_t address, size_t size) = 0;
        virtual bool normalizeGuestAddress(uint32_t address, uint32_t &normalized) const = 0;
        virtual uint32_t allocateIopHandle(IopHandleKind kind) = 0;
        virtual uint32_t allocateGuest(uint32_t size, uint32_t alignment) = 0;
        virtual void freeGuest(uint32_t address) = 0;

        virtual void audioCommand(uint32_t sid, uint32_t function, GuestBuffer send, GuestBuffer receive) = 0;

        // 48 kHz stereo sound, one video frame at a time.
        virtual void audioOut(const int16_t *stereo, uint32_t frames)
        {
            (void)stereo;
            (void)frames;
        }

        // Post a SIF command from the (HLE) IOP back to the EE: the host schedules the EE-side
        // handler the guest registered for `cid` via sceSifAddCmdHandler. This is how a real IOP
        // module acknowledges data it received over SIF, and HLE services standing in for such a
        // module use it to complete EE-side transfer loops.
        //
        // The default is a no-op so hosts without EE dispatch (tests, plugins) stay valid.
        // PS2IopHostAdapter overrides it into ps2_stubs::noteEeToIopSifCmd, whose queue is
        // drained at the tail of sceSifSetDma via queueInvocation -- deferred, never synchronous
        // with the send. A synchronous delivery nests one invocation frame per transferred
        // block and exhausts the EE invocation stack after 8.
        virtual void postEeSifCommand(uint32_t cid, uint32_t dataSize)
        {
            (void)cid;
            (void)dataSize;
        }

        // Live controller state, for HLE modules standing in for a real pad IRX.
        //
        // Games that link SCE libdbc/libpad2 -- Radiata Stories among them -- NEVER call the
        // EE-side scePad* entry points at all; they talk to dbcman.irx over SIF RPC. So the
        // entire EE pad path can be perfect and the game will still see no controller. This is
        // the only route by which input reaches such a title.
        //
        // DEFAULTED, not pure: FakeIopHost in ps2xTest also derives from IopHost and must not
        // need editing. Returning false means "no pad", which every caller already handles.
        virtual bool readPadState(uint32_t port, uint32_t slot, uint8_t *data, size_t size)
        {
            (void)port;
            (void)slot;
            (void)data;
            (void)size;
            return false;
        }
        // Vibration for the controller at that port: the small motor is on or off, the big one goes from 0 to 255.
        virtual void setPadMotors(uint32_t port, uint8_t small, uint8_t big)
        {
            (void)port;
            (void)small;
            (void)big;
        }

        virtual std::string hostPath(HostPathKind kind) const = 0;
        virtual std::string translateGuestPath(std::string_view path) const = 0;
        virtual uint64_t openHostFile(std::string_view path) = 0;
        virtual bool hostFileSize(uint64_t handle, uint64_t &size) const = 0;
        virtual bool readHostFile(uint64_t handle,
                                  uint64_t offset,
                                  void *destination,
                                  size_t size,
                                  size_t &bytesRead) = 0;
        virtual void closeHostFile(uint64_t handle) = 0;

        virtual int32_t memoryCard(const MemoryCardRequest &request) = 0;

        virtual bool hasGuestFunction(uint32_t address) const = 0;
        virtual bool invokeGuestFunction(uint64_t callToken,
                                         uint32_t address,
                                         uint32_t a0,
                                         uint32_t a1,
                                         uint32_t a2,
                                         uint32_t a3,
                                         uint32_t *resultAddress) = 0;

        virtual void log(LogLevel level, std::string_view message) = 0;
    };
}
