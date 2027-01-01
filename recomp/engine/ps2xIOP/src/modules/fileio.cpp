// IOP FILEIO family - SIDs 0x80000001 / 0x80000003 / 0x80000006.
//
// These are stock Sony IOP services (the fileio / iomanX RPC family), present on
// essentially every retail title, so they belong with the core services rather than behind
// a game profile.
//
// Why this exists: with no service bound, an RPC gets NO reply written at all -- the guest
// reads stale memory and spins. Radiata Stories hangs in its start routine (StartUp, 00124630,
// loop at 0x001249E8: `bltz v0` around sceSifLoadModuleBuffer, 0011B178, which starts the modules
// of the I/O processor) because the loader's version has to be right first.
//
// The version handshake, read out of the guest rather than guessed:
//   Loadfile_Bind (0011A9E0)              binds 0x80000006, calls fno 0xFF, stores reply -> 0x001851A8
//   Loadfile_CheckVersion (0011AAE0)      memcmp(reply, "3000", 4) and friends; returns 0 ("ok") on a MATCH
//   Loadfile_ModuleFromMemory (0011ABA8)  goes on only when that is 0, else returns 0xFFFEFFFC
// The expected literal lives at 0x00144F4C and is 0x30303033 == "3000".
//
// Scope: this answers the version handshake and acknowledges the rest so wait loops
// terminate, logging each distinct function once so the protocol can be filled in from
// evidence. It deliberately does NOT pretend files exist -- this machine has no PS2 HDD and
// the title streams its assets from the DVD via cdvdfsv, which already works.
#include "module_factories.h"

#include <array>
#include <cstdint>
#include <cstring>
#include <mutex>
#include <set>
#include <sstream>
#include <string>
#include <vector>

namespace ps2x::iop::detail
{
    namespace
    {
        constexpr uint32_t kSidFileIo = 0x80000001u;
        constexpr uint32_t kSidFileIo3 = 0x80000003u;
        constexpr uint32_t kSidIopHeap = kSidFileIo3;   // 0x80000003 is IOPHEAP
        constexpr uint32_t kSidLoadFile = 0x80000006u; // 0x80000006 is LOADFILE
        constexpr uint32_t kSidFileIo6 = 0x80000006u;

        // fno 0xFF on 0x80000006 is the module version query.
        constexpr uint32_t kFnVersion = 0xFFu;
        // "3000" little-endian; must equal the literal at guest 0x00144F4C.
        constexpr uint32_t kModuleVersion = 0x30303033u;

        constexpr uint32_t kFnHeapAlloc = 0x1u;
        constexpr uint32_t kFnModBufLoad = 0x6u;
        // IOP RAM is 2 MB; hand out addresses well clear of the low modules.
        constexpr uint32_t kIopHeapBase = 0x00100000u;
        constexpr uint32_t kIopHeapEnd = 0x001F0000u;
        constexpr uint32_t kIopHeapChunk = 0x4000u;

        constexpr uint32_t kMaxUnknownLogs = 32u;

        class FileIoService final : public IopService
        {
        public:
            explicit FileIoService(IopHost &host)
                : m_host(host)
            {
            }

            [[nodiscard]] std::string_view name() const override
            {
                return "fileio";
            }

            [[nodiscard]] std::span<const uint32_t> sids() const override
            {
                return kSids;
            }

            void state(const std::function<void(void *, size_t)> &io) override
            {
                std::lock_guard<std::mutex> lock(m_mutex);
                io(&m_iopHeapNext, sizeof m_iopHeapNext); io(&m_nextModuleId, sizeof m_nextModuleId);
            }

            void reset() override
            {
                std::lock_guard<std::mutex> lock(m_mutex);
                m_unknown.clear();
                m_calls = 0u;
            }

            [[nodiscard]] RpcResult handleRpc(const RpcRequest &request) override
            {
                RpcResult result;
                result.handled = true;
                result.resultAddress = request.receive.address;

                {
                    std::lock_guard<std::mutex> lock(m_mutex);
                    ++m_calls;
                }

                const uint32_t recv = request.receive.address;
                const uint32_t size = request.receive.size;

                if (request.sid == kSidFileIo6 && request.function == kFnVersion)
                {
                    if (recv != 0u && size >= 4u)
                    {
                        const uint32_t version = kModuleVersion;
                        (void)m_host.writeGuest(recv, &version, sizeof(version));
                    }
                    noteOnce(request, "version handshake -> \"3000\"");
                    return result;
                }

                // 0x80000003 is the memory server, not fileio: fn1 = sceSifAllocIopHeap (0011A518), size in,
                // address out, 0 = none left; fn2 = free. Only StartUp (00124630) calls it, once for each of the
                // twelve modules it copies over, and hands the answer to sceSifSetDma unchecked
                // (0x1248AC..0x1248E0).
                // DISABLED — an address other than 0 REGRESSED the boot: from "4 reads, main thread at
                // 0x0012C760" back to "1 read, stuck at 0x001379A0". Nothing is lost by answering 0. The
                // modules are served natively or loaded from the disc by radiata_iop.cpp, and the emulated
                // machine drops a copy to address 0, while a made-up address could lie over its programs.
                if (false && request.sid == kSidIopHeap && request.function == kFnHeapAlloc)
                {
                    uint32_t addr = 0u;
                    {
                        std::lock_guard<std::mutex> lock(m_mutex);
                        addr = m_iopHeapNext;
                        m_iopHeapNext += kIopHeapChunk;
                        if (m_iopHeapNext >= kIopHeapEnd)
                        {
                            m_iopHeapNext = kIopHeapBase; // wrap; nothing frees for real
                        }
                    }
                    if (recv != 0u && size >= 4u)
                    {
                        (void)m_host.writeGuest(recv, &addr, sizeof(addr));
                    }
                    noteOnce(request, "IOP heap alloc -> non-zero address");
                    return result;
                }

                // 0x80000006 is LOADFILE; fn6 = module-buffer load, reply[0] = MODULE ID.
                // Sony ids are positive and a NEGATIVE reply makes StartUp repeat the call for ever
                // (0x001249FC), so never return negative. reply[+4] is the result of the module's start.
                // StartUp looks at it only for the two hard disk modules (0x124954/0x1249C4: 1 = there is no
                // hard disk), and it does not start those at all while +d984 of the disc object is 0, as here.
                if (request.sid == kSidLoadFile && request.function == kFnModBufLoad)
                {
                    uint32_t reply[2] = {0u, 0u};
                    {
                        std::lock_guard<std::mutex> lock(m_mutex);
                        reply[0] = ++m_nextModuleId;
                    }
                    if (recv != 0u && size >= 8u)
                    {
                        (void)m_host.writeGuest(recv, reply, sizeof(reply));
                    }
                    else if (recv != 0u && size >= 4u)
                    {
                        (void)m_host.writeGuest(recv, &reply[0], sizeof(reply[0]));
                    }
                    noteOnce(request, "module load -> positive module id");
                    return result;
                }

                // Everything else: acknowledge with a zeroed reply so the guest sees a
                // defined value rather than stale memory, and record it once.
                if (recv != 0u && size != 0u)
                {
                    (void)m_host.zeroGuest(recv, size);
                }
                noteOnce(request, nullptr);
                return result;
            }

            void appendDebugMetrics(std::vector<DebugMetric> &metrics) const override
            {
                std::lock_guard<std::mutex> lock(m_mutex);
                metrics.push_back({"calls", m_calls, false});
                metrics.push_back({"unknown_functions",
                                   static_cast<uint32_t>(m_unknown.size()), false});
            }

        private:
            void noteOnce(const RpcRequest &request, const char *note)
            {
                std::lock_guard<std::mutex> lock(m_mutex);
                const uint64_t key =
                    (static_cast<uint64_t>(request.sid) << 32) | request.function;
                if (!m_unknown.insert(key).second || m_unknown.size() > kMaxUnknownLogs)
                {
                    return;
                }
                std::ostringstream os;
                os << "[fileio] sid=0x" << std::hex << request.sid
                   << " fn=0x" << request.function
                   << " send=0x" << request.send.address << "/" << std::dec << request.send.size
                   << " recv=0x" << std::hex << request.receive.address
                   << "/" << std::dec << request.receive.size;
                if (note != nullptr)
                {
                    os << "  <- " << note;
                }
                m_host.log(LogLevel::Info, os.str());
            }

            inline static constexpr std::array<uint32_t, 3> kSids{
                kSidFileIo, kSidFileIo3, kSidFileIo6};

            IopHost &m_host;
            mutable std::mutex m_mutex;
            std::set<uint64_t> m_unknown;
            uint32_t m_calls = 0u;
            uint32_t m_iopHeapNext = kIopHeapBase;
            uint32_t m_nextModuleId = 0u;
        };
    }

    std::unique_ptr<IopService> createFileIoService(IopHost &host)
    {
        return std::make_unique<FileIoService>(host);
    }
}
