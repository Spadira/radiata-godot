#include <atomic>   // [mcserv] RPC trace counter (PLAN 12.1690)
#include <cstdio>
#include <cstdlib>
#include <vector>
#include "../iop_service.h"

#include <algorithm>
#include <array>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <memory>
#include <mutex>
#include <sstream>
#include <string_view>

namespace ps2x::iop::detail
{
    namespace
    {
        constexpr uint32_t kMcservSid = 0x80000400u;
        constexpr uint32_t kMcservDev9Sid = 0x80000480u;
        constexpr int32_t kSucceeded = 0;
        constexpr int32_t kDenied = -5;
        // sceMcInit (001216D8) checks both versions: mcserv at least 0x020A, mcman at least 0x020E.
        // Below that it prints  libmc: too old release of mcserv.irx  and there is no memory card.
        // The BIOS modules are all too old for it: MCSERV/MCMAN 0x0101, XMCSERV 0x0208, XMCMAN 0x0209.
        // The game brings its own on the disc (file 1, modules 10 and 11): mcman 0x0226, mcserv 0x0210.
        // The values below are those of another release of Sony's (Tool-Libs 2.4.2). That makes no
        // difference: the game only compares them once and does not keep them.
        // The port answers the NEW (xmcserv) function numbers.
        constexpr uint32_t kMcservVersion = 0x020Eu;  // the game's own disc has 2.10; this is mcserv.irx, SCE Tool-Libs 2.4.2
        constexpr uint32_t kMcmanVersion = 0x021Bu;   // the game's own disc has 2.26; this is mcman.irx,  SCE Tool-Libs 2.4.2
        constexpr uint32_t kCreateDirectory = 0x0040u;

        enum class Operation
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
            SetInfo,
            Delete,
            Format,
            Unformat,
            GetEnt,
            ChangePriority,
            GetSlotMax,
            Unknown,
        };

        enum class Flavor
        {
            OldMcserv,
            NewXmcserv,
        };

#pragma pack(push, 1)
        struct DescriptorParameter
        {
            int32_t fd;
            int32_t port;
            int32_t slot;
            int32_t size;
            int32_t offset;
            int32_t origin;
            uint32_t buffer;
            uint32_t parameter;
            uint8_t data[16];
        };

        struct NameParameter
        {
            int32_t port;
            int32_t slot;
            int32_t flags;
            int32_t maxEntries;
            uint32_t pointer;
            char name[1024];
        };
#pragma pack(pop)

        static_assert(sizeof(DescriptorParameter) == 48u);
        static_assert(sizeof(NameParameter) == 1044u);

        Operation decodeOperation(uint32_t function, Flavor &flavor)
        {
            flavor = Flavor::NewXmcserv;
            switch (function)
            {
            case 0xFEu: return Operation::Init;
            case 0x01u: return Operation::GetInfo;
            case 0x02u: return Operation::Open;
            case 0x03u: return Operation::Close;
            case 0x04u: return Operation::Seek;
            case 0x05u: return Operation::Read;
            case 0x06u: return Operation::Write;
            case 0x0Au: return Operation::Flush;
            case 0x0Cu: return Operation::Chdir;
            case 0x0Du: return Operation::GetDir;
            case 0x0Eu: return Operation::SetInfo;
            case 0x0Fu: return Operation::Delete;
            case 0x10u: return Operation::Format;
            case 0x11u: return Operation::Unformat;
            case 0x12u: return Operation::GetEnt;
            case 0x14u: return Operation::ChangePriority;
            // PLAN 12.1723: the official server implements 0x15 (handler at .text 0x684:
            // "lw $a0,4($a0)" then mcman import #26), and libmc.h declares both
            // sceMcGetSlotMax and sceMcFuncSlotMax = 21 = 0x15. Without this case the
            // request fell through to Unknown and answered -5 (DeniedPermit) to a query
            // that has a perfectly good answer.
            case 0x15u: return Operation::GetSlotMax;
            default: break;
            }

            flavor = Flavor::OldMcserv;
            switch (function)
            {
            case 0x70u: return Operation::Init;
            case 0x71u: return Operation::Open;
            case 0x72u: return Operation::Close;
            case 0x73u: return Operation::Read;
            case 0x74u: return Operation::Write;
            case 0x75u: return Operation::Seek;
            case 0x76u: return Operation::GetDir;
            case 0x77u: return Operation::Format;
            case 0x78u: return Operation::GetInfo;
            case 0x79u: return Operation::Delete;
            case 0x7Au: return Operation::Flush;
            case 0x7Bu: return Operation::Chdir;
            case 0x7Cu: return Operation::SetInfo;
            case 0x80u: return Operation::Unformat;
            default: return Operation::Unknown;
            }
        }

        bool usesNameParameter(Operation operation)
        {
            return operation == Operation::Open || operation == Operation::Chdir ||
                   operation == Operation::GetDir || operation == Operation::SetInfo ||
                   operation == Operation::Delete || operation == Operation::GetEnt;
        }

        class McservService final : public IopService
        {
        public:
            explicit McservService(IopHost &host) : m_host(host) {}

            [[nodiscard]] std::string_view name() const override { return "MCSERV"; }
            [[nodiscard]] std::span<const uint32_t> sids() const override { return m_sids; }

            void reset() override
            {
                {
                    std::lock_guard<std::mutex> lock(m_mutex);
                    m_unknownRpcLogCount = 0u;
                }
                (void)call(MemoryCardOperation::Init);
            }

            [[nodiscard]] RpcResult handleRpc(const RpcRequest &request) override
            {
                RpcResult response{};
                response.handled = true;
                response.resultAddress = request.receive.address;

                // PLAN 12.1690. This module logged NOTHING, so "mcserv never appears in the log"
                // was uninterpretable: absence of logging is not absence of calls (rule a). The
                // game prints "libmc: too old release of mcserv.irx" at line ~818 of every run and
                // it is unknown whether that verdict follows an Init RPC to us or is reached
                // without ever calling us. One line settles it. cdvdfsv.cpp carries the same kind
                // of per-module trace; mcserv simply never got one.
                {
                    static std::atomic<uint32_t> s_rpcN{0u};
                    const uint32_t n = s_rpcN.fetch_add(1u, std::memory_order_relaxed);
                    if (n < 32u)
                    {
                        std::fprintf(stderr,
                                     "[mcserv] #%u fn=0x%02X send=0x%08X/%u recv=0x%08X/%u\n",
                                     n, request.function, request.send.address, request.send.size,
                                     request.receive.address, request.receive.size);
                        // The Init handler ignores the SEND buffer entirely. libmc rejects us
                        // immediately after our reply even with every reply word set to a
                        // BIOS-accurate version, so the deciding value may be something the
                        // CLIENT passes in -- e.g. its own required version. Dump it.
                        if (request.send.address != 0u && request.send.size != 0u)
                        {
                            const uint32_t cap = request.send.size < 48u ? request.send.size : 48u;
                            std::vector<uint8_t> buf(cap, 0u);
                            if (m_host.readGuest(request.send.address, buf.data(), cap))
                            {
                                std::fprintf(stderr, "[mcserv]   send bytes:");
                                for (uint32_t i = 0u; i < cap; i += 4u)
                                {
                                    uint32_t w = 0u;
                                    std::memcpy(&w, buf.data() + i, 4u);
                                    std::fprintf(stderr, " %08X", w);
                                }
                                std::fprintf(stderr, "\n");
                            }
                        }
                        std::fflush(stderr);
                    }
                }

                Flavor flavor = Flavor::NewXmcserv;
                const Operation operation = decodeOperation(request.function, flavor);
                if (operation == Operation::Init)
                {
                    (void)call(MemoryCardOperation::Init);
                    writeInitResult(request.receive);
                    return response;
                }

                int32_t result = kDenied;
                if (operation == Operation::Unknown)
                {
                    logUnknown(request);
                    writeResult(request.receive, result);
                    return response;
                }

                // PLAN 12.1723: answer 0x15 before either parameter path. The official
                // handler reads only a port word from send+4 and returns mcman's slot count,
                // so the request carries neither a 48-byte DescriptorParameter nor a 1044-byte
                // NameParameter; routing it through those size guards would reject it and fall
                // back to -5 (DeniedPermit), which is the very failure this case removes. PS2
                // memory cards are single-slot, and the port's own sceMcGetSlotMax stub already
                // returns 1 -- it was simply unreachable from the RPC path until now.
                if (operation == Operation::GetSlotMax)
                {
                    writeResult(request.receive, 1);
                    return response;
                }

                if (usesNameParameter(operation))
                {
                    NameParameter parameter{};
                    if (request.send.address != 0u &&
                        request.send.size >= offsetof(NameParameter, name) &&
                        m_host.readGuest(request.send.address, &parameter, sizeof(parameter)))
                    {
                        result = handleNameOperation(operation, request.send.address, parameter);
                    }
                }
                else
                {
                    DescriptorParameter parameter{};
                    if (request.send.address != 0u &&
                        request.send.size >= sizeof(parameter) &&
                        m_host.readGuest(request.send.address, &parameter, sizeof(parameter)))
                    {
                        if (operation == Operation::Write && parameter.origin > 0 &&
                            parameter.origin <= static_cast<int32_t>(sizeof(parameter.data)))
                        {
                            const uint32_t inlineAddress =
                                request.send.address + static_cast<uint32_t>(offsetof(DescriptorParameter, data));
                            const int32_t prefix = call(MemoryCardOperation::Write,
                                                        static_cast<uint32_t>(parameter.fd),
                                                        inlineAddress,
                                                        static_cast<uint32_t>(parameter.origin));
                            if (prefix < 0)
                            {
                                result = prefix;
                            }
                            else
                            {
                                const int32_t body = call(MemoryCardOperation::Write,
                                                          static_cast<uint32_t>(parameter.fd),
                                                          parameter.buffer,
                                                          static_cast<uint32_t>(std::max(parameter.size, 0)));
                                result = body < 0 ? body : prefix + body;
                            }
                        }
                        else
                        {
                            result = handleDescriptorOperation(operation, flavor, parameter);
                        }
                    }
                }

                // Log the RESULT, not just the call. The game asks GetInfo(0x01) and, at the title,
                // GetDir(0x0D) without end, and that is right: Card_Watch (003055D0) asks for the card in
                // every open slot again and again (0 = still the same card, below 0 = another one), and
                // Title_WatchCards (103847F0) looks for a save of the game on each formatted card in turn.
                // GetDir returns an ENTRY COUNT, so a steady 0 only means that the card has no save.
                {
                    static std::atomic<uint32_t> s_resN{0u};
                    const uint32_t rn = s_resN.fetch_add(1u, std::memory_order_relaxed);
                    if (rn < 40u || (rn % 200u) == 0u)
                    {
                        std::fprintf(stderr, "[mcserv]   -> fn=0x%02X result=%d\n",
                                     request.function, static_cast<int>(result));
                        std::fflush(stderr);
                    }
                }
                writeResult(request.receive, result);
                return response;
            }

            void appendDebugMetrics(std::vector<DebugMetric> &metrics) const override
            {
                std::lock_guard<std::mutex> lock(m_mutex);
                metrics.push_back({"unknown_rpc_logs", m_unknownRpcLogCount, false});
            }

        private:
            int32_t call(MemoryCardOperation operation,
                         uint32_t a0 = 0u,
                         uint32_t a1 = 0u,
                         uint32_t a2 = 0u,
                         uint32_t a3 = 0u,
                         uint32_t stackArgument = 0u,
                         uint32_t stackArgument2 = 0u)
            {
                return m_host.memoryCard(
                    {operation, {a0, a1, a2, a3, stackArgument, stackArgument2}});
            }

            void writeResult(GuestBuffer receive, int32_t result)
            {
                if (receive.address == 0u || receive.size < sizeof(result))
                {
                    return;
                }
                (void)m_host.writeGuest(receive.address, &result, sizeof(result));
                if (receive.size > sizeof(result))
                {
                    (void)m_host.zeroGuest(receive.address + sizeof(result),
                                           receive.size - sizeof(result));
                }
            }

            void writeInitResult(GuestBuffer receive)
            {
                if (receive.address == 0u || receive.size < sizeof(int32_t))
                {
                    return;
                }
                // Reply layout CONFIRMED by sceMcInit (001216D8):
                //   lw $v0,0x4($s1) ; slti $v0,$v0,0x20A   -> word +4 = mcserv version
                //   lw $v0,0x8($s1) ; slti $v0,$v0,0x20E   -> word +8 = mcman  version
                // so {result, mcservVersion, mcmanVersion} was correct all along; the
                // earlier PS2X_MC_VER_PROBE layout experiment is removed.
                const std::array<uint32_t, 3> values = {
                    static_cast<uint32_t>(kSucceeded), kMcservVersion, kMcmanVersion};
                const uint32_t bytes = std::min<uint32_t>(receive.size, sizeof(values));
                (void)m_host.writeGuest(receive.address, values.data(), bytes);
                if (receive.size > bytes)
                {
                    (void)m_host.zeroGuest(receive.address + bytes, receive.size - bytes);
                }
            }

            int32_t handleNameOperation(Operation operation,
                                        uint32_t sendAddress,
                                        const NameParameter &parameter)
            {
                const uint32_t nameAddress =
                    sendAddress + static_cast<uint32_t>(offsetof(NameParameter, name));
                const uint32_t port = static_cast<uint32_t>(parameter.port);
                const uint32_t slot = static_cast<uint32_t>(parameter.slot);
                switch (operation)
                {
                case Operation::Open:
                    if ((static_cast<uint32_t>(parameter.flags) & kCreateDirectory) != 0u)
                    {
                        return call(MemoryCardOperation::Mkdir, port, slot, nameAddress);
                    }
                    return call(MemoryCardOperation::Open,
                                port, slot, nameAddress,
                                static_cast<uint32_t>(parameter.flags));
                case Operation::Chdir:
                    return call(MemoryCardOperation::Chdir,
                                port, slot, nameAddress, parameter.pointer);
                case Operation::SetInfo:
                    return call(MemoryCardOperation::SetFileInfo, port, slot, nameAddress);
                case Operation::Delete:
                    return call(MemoryCardOperation::Delete, port, slot, nameAddress);
                case Operation::GetDir:
                    // ⭐ CONFIRMED FIX, re-applied on top of upstream (PLAN §12.836, re-applied
                    // §12.940). The previous body returned kSucceeded WITHOUT EVER CALLING THE
                    // IMPLEMENTATION, so sceMcGetDir always reported zero entries and the game
                    // could not see a single save on a card that demonstrably had eleven.
                    //
                    // ⚠ THE ARGUMENT SLOTS MATTER AND WERE THE SUBTLER HALF OF THE BUG.
                    // `sceMcGetDir` reads maxEntries from **$t0** (MemoryCard.cpp, the 5th
                    // argument under the PS2 SDK convention), so `mode` MUST be passed explicitly
                    // in $a3. Omitting it shifts maxEntries down into $a3 and leaves $t0 as
                    // whatever was there, which computed min(5, 0) = 0 -- zero entries returned
                    // even once the call was actually made.
                    //
                    // Verified after the fix: result=1 with saves present (matching PCSX2 exactly)
                    // and result=0 with the card emptied.
                    // PLAN 12.1723, measured against the official mcserv.irx (SCE Tool-Libs
                    // 2.4.2) dispatcher: the real GetDir handler DMAs each 64-byte
                    // sceMcTblGetDir to the EE address in NameParameter.pointer (+0x10),
                    // and takes its search mode from (send+8 & 0xFFFF) -- 0 starts a new
                    // search, nonzero CONTINUES the previous one. This bridge passed a
                    // hardcoded mode of 0 and dropped the pointer entirely, so (i) the guest
                    // received an entry count but never the entries, and (ii) a chunked (this game always asks with mode 0)
                    // enumeration (maxEntries < entry count, then mode != 0) would restart
                    // from the first chunk forever. Both are invisible on the empty card the
                    // title screen polls and both bite the moment a save exists.
                    return call(MemoryCardOperation::GetDir,
                                port, slot, nameAddress,
                                /* mode -> $a3 */ parameter.flags & 0xFFFFu,
                                static_cast<uint32_t>(parameter.maxEntries),
                                /* table -> $t1 */ parameter.pointer);
                case Operation::GetEnt:
                    // A CONSTANT, and enough for this game: it never asks. sceMcGetEntSpace (00122E08) has no
                    // caller; the save page and the title go by the free room of GetInfo, at least 0xDD blocks
                    // of 1024 bytes for a save. The official fn 0x12 calls mcman #23 McGetEntSpace(port, slot,
                    // name) and returns how many more entries fit into the folder.
                    return 1024;
                default:
                    return kDenied;
                }
            }

            int32_t handleDescriptorOperation(Operation operation,
                                               Flavor flavor,
                                               const DescriptorParameter &parameter)
            {
                switch (operation)
                {
                case Operation::GetInfo:
                {
                    uint32_t typeAddress = 0u;
                    uint32_t freeAddress = 0u;
                    uint32_t formatAddress = 0u;
                    if (parameter.parameter != 0u)
                    {
                        const uint32_t outputSize = flavor == Flavor::NewXmcserv ? 192u : 64u;
                        (void)m_host.zeroGuest(parameter.parameter, outputSize);
                        typeAddress = parameter.parameter;
                        freeAddress = parameter.parameter + 4u;
                        if (flavor == Flavor::NewXmcserv)
                        {
                            formatAddress = parameter.parameter + 144u;
                        }
                    }
                    return call(MemoryCardOperation::GetInfo,
                                static_cast<uint32_t>(parameter.port),
                                static_cast<uint32_t>(parameter.slot),
                                typeAddress,
                                freeAddress,
                                formatAddress);
                }
                case Operation::Close:
                    return call(MemoryCardOperation::Close, static_cast<uint32_t>(parameter.fd));
                case Operation::Seek:
                    return call(MemoryCardOperation::Seek,
                                static_cast<uint32_t>(parameter.fd),
                                static_cast<uint32_t>(parameter.offset),
                                static_cast<uint32_t>(parameter.origin));
                case Operation::Read:
                    if (parameter.parameter != 0u)
                    {
                        (void)m_host.zeroGuest(parameter.parameter,
                                               flavor == Flavor::NewXmcserv ? 192u : 64u);
                    }
                    return call(MemoryCardOperation::Read,
                                static_cast<uint32_t>(parameter.fd),
                                parameter.buffer,
                                static_cast<uint32_t>(std::max(parameter.size, 0)));
                case Operation::Write:
                    return call(MemoryCardOperation::Write,
                                static_cast<uint32_t>(parameter.fd),
                                parameter.buffer,
                                static_cast<uint32_t>(std::max(parameter.size, 0)));
                case Operation::Flush:
                    return call(MemoryCardOperation::Flush, static_cast<uint32_t>(parameter.fd));
                case Operation::Format:
                    return call(MemoryCardOperation::Format,
                                static_cast<uint32_t>(parameter.port),
                                static_cast<uint32_t>(parameter.slot));
                case Operation::Unformat:
                    return call(MemoryCardOperation::Unformat,
                                static_cast<uint32_t>(parameter.port),
                                static_cast<uint32_t>(parameter.slot));
                case Operation::ChangePriority:
                    return kSucceeded;
                default:
                    return kDenied;
                }
            }

            void logUnknown(const RpcRequest &request)
            {
                {
                    std::lock_guard<std::mutex> lock(m_mutex);
                    if (m_unknownRpcLogCount >= 32u)
                    {
                        return;
                    }
                    ++m_unknownRpcLogCount;
                }
                std::ostringstream message;
                message << "MCSERV unknown RPC sid=0x" << std::hex << request.sid
                        << " function=0x" << request.function
                        << " send=0x" << request.send.address
                        << " size=0x" << request.send.size;
                m_host.log(LogLevel::Warning, message.str());
            }

            IopHost &m_host;
            mutable std::mutex m_mutex;
            uint32_t m_unknownRpcLogCount = 0u;
            const std::array<uint32_t, 2> m_sids = {kMcservSid, kMcservDev9Sid};
        };
    }

    std::unique_ptr<IopService> createMcservService(IopHost &host)
    {
        return std::make_unique<McservService>(host);
    }
}
