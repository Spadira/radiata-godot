// CDVDFSV - the IOP CD/DVD file server.
//
// Games bind this to read the disc. It is not game-specific: CDVDFSV is a stock Sony IOP
// module present on essentially every retail title, which is why it lives beside the other
// core services rather than behind a game profile.
//
// Why this exists: without an answer Radiata Stories (SLUS-21262) waits for ever at boot. The
// services it uses, and the library function that connects to each:
//     0x80000592  sceCdInit (00101158)          the first one; without it the start goes no further
//     0x80000593  Cd_BeginSCommand (00100F50)   short commands: state, error, clock, kind of disc
//     0x80000595  Cd_BeginNCommand (00100C50)   slow commands: is the drive ready, read
//     0x80000597  Cd_SearchFile (00100930)      never called: the game's files have numbers, not names
//     0x8000059A  Cd_DiskReadyOld (00101440)    only when 0x8000059C cannot be reached
//     0x8000059C  sceCdDiskReady (00101658)
//
// Scope: this answers binds and services LBA reads out of the mounted CD image, which is
// what a boot needs. Unrecognised functions are acknowledged (rather than ignored) so the
// guest's wait loops terminate instead of spinning, and each distinct one is logged once so
// the protocol can be filled in from evidence rather than guesswork.
#include "module_factories.h"

#include <array>
#include <atomic>   // the [cdvd-ctl] trace counter below
#include <cstdint>
#include <cstdlib>
#include <ctime>
#include <map>   // 12.1868: RPC call census
#include <mutex>
#include <set>
#include <sstream>
#include <cstring>
#include <string>
#include <vector>

namespace ps2x::iop::detail
{
    namespace
    {
        // CDVDFSV service ids. The role of each was read out of the game's own bind-error
        // strings at 0x0014BE80.., which name them outright:
        //     0x80000592 func_00101158  "Libcdvd bind err %d CD_Init %d"
        //     0x80000593 func_00100F50  "Libcdvd bind err S cmd"
        //     0x8000059C func_00101658  "Libcdvd bind err CdDiskReady"
        // 0x80000595/7/A are the read, search-file and legacy disc-ready channels.
        constexpr uint32_t kSidCdInit = 0x80000592u;
        constexpr uint32_t kSidSCmd = 0x80000593u;
        constexpr uint32_t kSidNCmd = 0x80000595u;
        constexpr uint32_t kSidSearchFile = 0x80000597u;
        constexpr uint32_t kSidDiskReadyOld = 0x8000059Au;
        constexpr uint32_t kSidDiskReady = 0x8000059Cu;

        // libcdvd return codes the game actually tests for.
        constexpr uint32_t kCdComplete = 2u;   // SCECdComplete - sceCdDiskReady returns 6
                                               // (SCECdNotReady) when the RPC fails, so the
                                               // ready path must report 2.
        constexpr uint32_t kSCmdOk = 1u;       // S-commands reply 1 on success; the wrapper
                                               // at 0x00101DC4 returns [recv+0] verbatim.

        // S-command 0x0C is sceCdStatus(). Its reply is a STATUS BITMASK, not a success
        // code, so the blanket "1" was actively wrong: bit 0 is SCECdStatOpen (tray/cover
        // open). The disc thread Disc_Thread (00135560) does
        //     if ((status & 1) == 0) goto proceed;   // lid shut -> carry on
        //     obj+0x60 = 2; DelayThread(); obj+0x70++;   // lid open -> retry forever
        // so replying 1 told the game the lid was open and it span in that retry loop with
        // its request permanently unserviced (observed: sub(+0x60) oscillating 1<->2,
        // watchdog counter +0x74 never leaving 0).
        // Report a spinning disc with the cover shut.
        constexpr uint32_t kSCmdReadClock = 0x01u;
        constexpr uint32_t kSCmdStatus = 0x0Cu;
        constexpr uint32_t kCdStatSpin = 0x02u; // SCECdStatSpin; bit 0 (Open) clear

        // S-command 0x04 is sceCdGetError(); 0 == SCECdErNONE (no error). Same trap as
        // 0x0C: it returns a VALUE, not a success code, so the blanket 1 reported a
        // permanent error. After a read completes, Disc_Thread (00135560) does
        //     e = sceCdGetError();
        //     if (e == -1) retry the call;
        //     if (e ==  0) -> completed;            <- the path we need
        //     if (e ==  1) -> broken off: only completes if somebody asked for a stop (+0x68);
        //     otherwise obj+0x60 = 7, sleep, and re-issue the whole read.
        // Replying 1 without such a wish sent it around that retry loop forever
        // (observed: sub(+0x60) cycling through 7, the same read re-issued 12 times).
        constexpr uint32_t kSCmdGetError = 0x04u;
        constexpr uint32_t kCdErrNone = 0x00u;

        // CD_Init reply (16 bytes), as sceCdInit (00101158) reads it:
        //     [+0x4]>>8 and [+0x8]>>8, the versions of the two drive modules, must both be >= 2;
        //           below that it returns 2 (too old) instead of 1. StartUp does not look at it.
        //     [+0xC] = 0xFF or 0xFE skips that test; 0xFE also turns on the library's own messages.
        // A real PS2 reports cdvd_driver / cdvd_ee_driver as v549 (0x225), which is what
        // PCSX2's module list shows for this title, so mirror that.
        constexpr uint32_t kCdvdManVersion = 549u;
        constexpr uint32_t kCdvdFsvVersion = 549u;

        constexpr uint32_t kSectorSize = 2048u;
        constexpr uint32_t kMaxUnknownLogs = 24u;
        constexpr uint32_t kMaxReadLogs = 12u;

        class CdvdFsvService final : public IopService
        {
        public:
            explicit CdvdFsvService(IopHost &host)
                : m_host(host)
            {
            }

            [[nodiscard]] std::string_view name() const override
            {
                return "cdvdfsv";
            }

            [[nodiscard]] std::span<const uint32_t> sids() const override
            {
                return kSids;
            }

            void reset() override
            {
                std::lock_guard<std::mutex> lock(m_mutex);
                if (m_image != 0u)
                {
                    m_host.closeHostFile(m_image);
                    m_image = 0u;
                }
                m_imageTried = false;
                m_unknown.clear();
                m_reads = 0u;
                m_readBytes = 0u;
                m_failedReads = 0u;
            }

            [[nodiscard]] RpcResult handleRpc(const RpcRequest &request) override
            {
                // Counts every call. The logger for unknown functions dedups by key and is capped, so it says
                // WHICH functions occur but never how often.
                // fn 0xE of the slow commands, no arguments and one word back, is sceCdNcmdDiskReady (00100DA8):
                // sceCdRead asks it before every read. Hence as many of them as there are reads.
                {
                    static std::mutex s_cenMx;
                    static std::map<std::pair<uint32_t, uint32_t>, uint64_t> s_census;
                    static uint64_t s_total = 0ull;
                    std::lock_guard<std::mutex> cg(s_cenMx);
                    const uint64_t n = ++s_census[{request.sid, request.function}];
                    ++s_total;
                    if (n <= 3ull || (s_total % 400ull) == 0ull)
                    {
                        std::ostringstream cs;
                        cs << "[rpccensus] total=" << s_total << " | ";
                        for (const auto &kv : s_census)
                            cs << "0x" << std::hex << kv.first.first << "/fn" << std::dec
                               << kv.first.second << "=" << kv.second << " ";
                        m_host.log(LogLevel::Info, cs.str());
                    }
                }
                RpcResult result;
                result.handled = true;
                result.resultAddress = request.receive.address;

                // ONLY the N-command read channel. Previously this tried serviceRead on
                // ANY sid whose send buffer was >= 8 bytes, so an S-command carrying a
                // binary payload that happened to look like {lbn, sectors, dest} would
                // write up to 32 MB over guest memory AND skip its real control reply.
                // The read is sid 0x80000595 fn 1 (sceCdRead) -- observed, not assumed.
                if (request.sid == kSidNCmd && request.function == 1u &&
                    request.send.address != 0u && request.send.size >= 8u)
                {
                    uint32_t words[4]{};
                    const uint32_t wordCount =
                        request.send.size >= 16u ? 4u : (request.send.size / 4u);
                    if (m_host.readGuest(request.send.address, words, wordCount * sizeof(uint32_t)))
                    {
                        if (serviceRead(request, words, wordCount))
                        {
                            // DISC LATENCY MODEL. On hardware sceCdRead's RPC returns
                            // immediately and the READ completes tens of frames later
                            // (PS2 DVD ~1.3 MB/s at 1x, 4x drive, plus seek); guest
                            // code legitimately finishes arming its consumers inside
                            // that window. An instantaneous completion collapses the
                            // window to zero. The data is already in guest memory
                            // (progressive arrival is not modelled); only the
                            // COMPLETION is deferred, delivered by the IRQ worker.
                            //   PS2X_DVD_KBPS    transfer rate, default 4000 (~3.9 MB/s)
                            //   PS2X_DVD_SEEK_MS fixed seek cost, default 60
                            //   PS2X_DVD_KBPS=0  disables the model (old behaviour)
                            static const uint32_t kbps = []() {
                                const char *e = std::getenv("PS2X_DVD_KBPS");
                                return e ? static_cast<uint32_t>(std::strtoul(e, nullptr, 0))
                                         : 4000u;
                            }();
                            static const uint32_t seekMs = []() {
                                const char *e = std::getenv("PS2X_DVD_SEEK_MS");
                                return e ? static_cast<uint32_t>(std::strtoul(e, nullptr, 0))
                                         : 60u;
                            }();
                            if (kbps != 0u)
                            {
                                const uint64_t bytes =
                                    static_cast<uint64_t>(words[1]) * kSectorSize;
                                const uint64_t xferMs =
                                    (bytes * 1000u) / (static_cast<uint64_t>(kbps) * 1024u);
                                const uint64_t totalMs = seekMs + xferMs;
                                const uint32_t ticks = static_cast<uint32_t>(
                                    (totalMs + 16u) / 17u); // ceil to ~16.7 ms vblanks
                                // ⚠ upstream's RpcResult has NO completionDelayTicks field
                                // (iop_types.h:89-100) -- that field, and the dispatcher
                                // code that consumed it, were local additions the merge
                                // dropped along with this whole module (PLAN 12.970).
                                // The read-latency model is therefore COMPUTED AND LOGGED
                                // BUT NOT APPLIED here: disc reads complete immediately.
                                // Adding the field back without restoring its consumer
                                // would look wired and silently do nothing, so it is left
                                // explicit instead. First thing to re-wire if a
                                // completes-too-fast timing race shows up.
                                const uint32_t delayTicks = ticks > 0u ? ticks : 1u;
                                std::ostringstream os;
                                // PLAN 12.1950: log the LBA and sector count. cdvdfsv reads carry
                                // NO identity, so 12.1948 had to infer "this chunk is file 212's"
                                // from adjacency and size -- the same unattributed guessing that
                                // produced four wrong sections at the enqueue layer (12.1946).
                                os << "[cdvdfsv] read latency model (NOT APPLIED): " << bytes
                                   << " B lba=" << words[0] << " sectors=" << words[1]
                                   << " -> " << totalMs << " ms -> "
                                   << delayTicks << " ticks";
                                m_host.log(LogLevel::Info, os.str());
                            }
                            return result;
                        }
                    }
                }

                // Not a read. Answer the control RPCs the boot path gates on; a zeroed
                // reply reads as "no disc / not ready" and the game spins forever.
                if (serviceControl(request))
                {
                    return result;
                }

                // Genuinely unrecognised: zero the reply so the guest sees a defined
                // value rather than stale memory, and record the function once.
                if (request.receive.address != 0u && request.receive.size != 0u)
                {
                    (void)m_host.zeroGuest(request.receive.address, request.receive.size);
                }
                noteUnknown(request);
                return result;
            }

            void appendDebugMetrics(std::vector<DebugMetric> &metrics) const override
            {
                std::lock_guard<std::mutex> lock(m_mutex);
                metrics.push_back({"reads", m_reads, false});
                metrics.push_back({"read_bytes", m_readBytes, false});
                metrics.push_back({"failed_reads", m_failedReads, false});
                metrics.push_back({"unknown_functions",
                                   static_cast<uint32_t>(m_unknown.size()), false});
            }

        private:
            // The non-read control RPCs the boot path gates on. Returns true when answered.
            bool serviceControl(const RpcRequest &request)
            {
                const uint32_t recv = request.receive.address;
                const uint32_t size = request.receive.size;
                if (recv == 0u || size < 4u)
                {
                    return false;
                }

                // Per-command trace. serviceControl answers the known S-commands SILENTLY, so
                // when the boot wedges polling one of them nothing in the log says which. In
                // the ~25% early-failure mode the guest issues 82 completions on the S-command
                // client 0x00144700 (healthy needs ~8) and never advances to the N-command
                // client 0x00143D50, so the looping command must be named before it can be
                // fixed. Capped via PS2X_LOG_CAP (0 = unlimited) rather than a fixed constant:
                // three separate hard-coded caps have already manufactured false diagnoses in
                // this project by making failing and healthy runs look identical.
                {
                    static const uint32_t s_ctlCap = []() -> uint32_t {
                        const char *e = std::getenv("PS2X_LOG_CAP");
                        return (e != nullptr) ? static_cast<uint32_t>(std::strtoul(e, nullptr, 0)) : 24u;
                    }();
                    static std::atomic<uint32_t> s_ctlLogs{0u};
                    const uint32_t n = s_ctlLogs.fetch_add(1u, std::memory_order_relaxed);
                    if (s_ctlCap == 0u || n < s_ctlCap)
                    {
                        std::ostringstream os;
                        os << "[cdvd-ctl] #" << std::dec << n
                           << " sid=0x" << std::hex << request.sid
                           << " fn=0x" << request.function
                           << " recv=0x" << recv << "/" << std::dec << size;
                        m_host.log(LogLevel::Info, os.str());
                    }
                    else if (n == s_ctlCap)
                    {
                        m_host.log(LogLevel::Info,
                                   "[cdvd-ctl] LOG CAP reached -- raise with PS2X_LOG_CAP=<n> "
                                   "(0 = unlimited); counts at the cap are NOT comparable "
                                   "between runs");
                    }
                }

                switch (request.sid)
                {
                case kSidCdInit:
                    // sceCdInit (00101158): 4-byte init mode in, 16-byte version block out.
                    if (request.function == 0u && size >= 16u)
                    {
                        const uint32_t reply[4] = {0u, kCdvdManVersion, kCdvdFsvVersion, 0u};
                        return m_host.writeGuest(recv, reply, sizeof(reply));
                    }
                    return false;

                case kSidSCmd:
                    if (request.function == kSCmdStatus)
                    {
                        return writeWord(recv, size, kCdStatSpin);
                    }
                    if (request.function == kSCmdGetError)
                    {
                        return writeWord(recv, size, kCdErrNone);
                    }
                    if (request.function == kSCmdReadClock && size >= 12u)
                    {
                        // sceCdReadClock: word 0 = success, then sceCdCLOCK (stat, second, minute, hour, 0, day, month, year; BCD).
                        // The console's clock runs on Japanese time. Without an answer every save carried date zero and the
                        // load screen put its cursor on an old one.
                        const std::time_t japan = std::time(nullptr) + 9 * 3600;
                        std::tm t{};
#ifdef _WIN32
                        gmtime_s(&t, &japan);
#else
                        gmtime_r(&japan, &t);
#endif
                        const auto bcd = [](int v) { return static_cast<uint8_t>((v / 10) << 4 | v % 10); };
                        const uint8_t reply[12] = {1, 0, 0, 0, 0, bcd(t.tm_sec), bcd(t.tm_min), bcd(t.tm_hour), 0,
                                                   bcd(t.tm_mday), bcd(t.tm_mon + 1), bcd(t.tm_year % 100)};
                        return m_host.writeGuest(recv, reply, sizeof(reply));
                    }
                    // All short commands go out over the connection at 0x00144700, and their wrappers
                    // return [recv+0] verbatim. fno 0x22 is sceCdMmode (00101D48) - StartUp
                    // sends 2 (DVD), which is correct for this DVD title.
                    return writeWord(recv, size, kSCmdOk);

                case kSidNCmd:
                    // fn 0xE is sceCdNcmdDiskReady (00100DA8): is the drive ready? sceCdRead (001018A8) sends it
                    // before every read (measured: 4 of each) and gives up without reading when the answer is 6
                    // (not ready). The drive would say 2 (ready); the game only looks for the 6, so 0 does too.
                    // The game has no other slow command than this one and the read above (fn 1).
                    if (request.function == 0x0Eu)
                    {
                        return writeWord(recv, size, 0u);
                    }
                    return false;

                case kSidDiskReady:
                case kSidDiskReadyOld:
                    return writeWord(recv, size, kCdComplete);

                default:
                    return false;
                }
            }

            bool writeWord(uint32_t address, uint32_t size, uint32_t value)
            {
                if (size > 4u && !m_host.zeroGuest(address, size))
                {
                    return false;
                }
                return m_host.writeGuest(address, &value, sizeof(value));
            }

            // Returns true when the request was serviced as a sector read.
            bool serviceRead(const RpcRequest &request, const uint32_t *words, uint32_t wordCount)
            {
                if (wordCount < 2u)
                {
                    return false;
                }
                const uint32_t lbn = words[0];
                const uint32_t sectors = words[1];
                if (sectors == 0u || sectors > 0x4000u)
                {
                    return false;
                }

                // Destination: an explicit third word if it looks like a guest address,
                // otherwise the RPC receive buffer.
                uint32_t dest = request.receive.address;
                uint32_t capacity = request.receive.size;
                if (wordCount >= 3u && words[2] != 0u)
                {
                    uint32_t normalized = 0u;
                    if (m_host.normalizeGuestAddress(words[2], normalized))
                    {
                        dest = words[2];
                        capacity = sectors * kSectorSize;
                    }
                }
                if (dest == 0u)
                {
                    return false;
                }

                const uint64_t wanted = static_cast<uint64_t>(sectors) * kSectorSize;
                const uint64_t bytes = (capacity != 0u && capacity < wanted) ? capacity : wanted;
                if (bytes == 0u)
                {
                    return false;
                }

                const uint64_t image = imageHandle();
                if (image == 0u)
                {
                    std::lock_guard<std::mutex> lock(m_mutex);
                    ++m_failedReads;
                    return false;
                }

                std::vector<uint8_t> buffer(static_cast<size_t>(bytes));
                size_t read = 0u;
                const uint64_t offset = static_cast<uint64_t>(lbn) * kSectorSize;
                if (!m_host.readHostFile(image, offset, buffer.data(), buffer.size(), read) ||
                    read == 0u)
                {
                    std::lock_guard<std::mutex> lock(m_mutex);
                    ++m_failedReads;
                    return false;
                }
                if (read < buffer.size())
                {
                    // Short read at end of image: zero the tail so the guest never sees
                    // uninitialised memory.
                    std::fill(buffer.begin() + static_cast<ptrdiff_t>(read), buffer.end(),
                              static_cast<uint8_t>(0));
                }
                if (!m_host.writeGuest(dest, buffer.data(), buffer.size()))
                {
                    std::lock_guard<std::mutex> lock(m_mutex);
                    ++m_failedReads;
                    return false;
                }

                // The game's read-end callback Cd_ReadDone (0x001005A0) copies the odd bytes at the front and the
                // end of the target, which the console's module could not transfer aligned, from a buffer that
                // begins with {b1len, b2len, b1dst, b2dst}. That buffer is not the reply: its address stands in the
                // fifth word of the request (always 0x00143C80), and the reply address of a read is 0. We write
                // every byte straight to `dest` and leave that buffer alone, so its lengths stay 0 and nothing
                // is copied. The clearing here only matters for a caller that does give a reply buffer.
                if (request.receive.address != 0u && request.receive.size >= 16u)
                {
                    (void)m_host.zeroGuest(request.receive.address, 16u);
                }

                std::lock_guard<std::mutex> lock(m_mutex);
                ++m_reads;
                m_readBytes += static_cast<uint32_t>(buffer.size());
                if (m_reads <= kMaxReadLogs)
                {
                    std::ostringstream os;
                    os << "[cdvdfsv] READ #" << std::dec << m_reads
                       << " sid=0x" << std::hex << request.sid
                       << " fn=0x" << request.function
                       << " lbn=" << std::dec << lbn
                       << " sectors=" << sectors
                       << " -> dest=0x" << std::hex << dest
                       << " bytes=" << std::dec << buffer.size();
                    // PAYLOAD CONTENT, not just the byte count. "bytes=940032" only says how much
                    // was transferred; it says nothing about whether the sectors held data. The
                    // menu's textures decode to all-zero texels despite ~1.8MB of successful reads,
                    // so the question is whether the bytes on disc are real. Sampling every 64th
                    // byte is enough to distinguish a real payload from a zero-filled region, and
                    // costs nothing next to the read itself.
                    size_t nonZero = 0u, sampled = 0u;
                    for (size_t i = 0; i < buffer.size(); i += 64u)
                    {
                        ++sampled;
                        if (buffer[i] != 0u) ++nonZero;
                    }
                    os << " nonZero=" << nonZero << "/" << sampled
                       << " first8=";
                    for (size_t i = 0; i < 8u && i < buffer.size(); ++i)
                    {
                        static const char *kHex = "0123456789ABCDEF";
                        os << kHex[(buffer[i] >> 4) & 0xF] << kHex[buffer[i] & 0xF];
                    }
                    m_host.log(LogLevel::Info, os.str());
                }
                return true;
            }

            uint64_t imageHandle()
            {
                std::lock_guard<std::mutex> lock(m_mutex);
                if (m_image == 0u && !m_imageTried)
                {
                    m_imageTried = true;
                    const std::string path = m_host.hostPath(HostPathKind::CdImage);
                    if (!path.empty())
                    {
                        m_image = m_host.openHostFile(path);
                        std::ostringstream os;
                        os << "[cdvdfsv] CD image " << (m_image ? "opened: " : "FAILED to open: ")
                           << path;
                        m_host.log(m_image ? LogLevel::Info : LogLevel::Warning, os.str());
                    }
                    else
                    {
                        m_host.log(LogLevel::Warning,
                                   "[cdvdfsv] no CD image configured; disc reads cannot be served");
                    }
                }
                return m_image;
            }

            void noteUnknown(const RpcRequest &request)
            {
                std::lock_guard<std::mutex> lock(m_mutex);
                const uint64_t key = (static_cast<uint64_t>(request.sid) << 32) | request.function;
                if (!m_unknown.insert(key).second || m_unknown.size() > kMaxUnknownLogs)
                {
                    return;
                }
                // Dump the send payload: for a 4-byte request it is the sub-command,
                // which is what actually selects the operation. Guessing return values
                // without it wastes a rebuild cycle.
                std::ostringstream os;
                os << "[cdvdfsv] unhandled sid=0x" << std::hex << request.sid
                   << " fn=0x" << request.function
                   << " send=0x" << request.send.address << "/" << std::dec << request.send.size
                   << " recv=0x" << std::hex << request.receive.address
                   << "/" << std::dec << request.receive.size;
                if (request.send.address != 0u && request.send.size != 0u &&
                    request.send.size <= 32u)
                {
                    std::vector<uint8_t> payload(request.send.size);
                    if (m_host.readGuest(request.send.address, payload.data(), payload.size()))
                    {
                        os << " payload=";
                        for (size_t i = 0; i < payload.size(); ++i)
                        {
                            os << std::hex << (payload[i] < 16 ? "0" : "")
                               << static_cast<unsigned>(payload[i]);
                        }
                        if (payload.size() >= 4u)
                        {
                            uint32_t w0 = 0u;
                            std::memcpy(&w0, payload.data(), sizeof(w0));
                            os << " (u32=0x" << std::hex << w0 << ")";
                        }
                    }
                }
                m_host.log(LogLevel::Info, os.str());
            }

            inline static constexpr std::array<uint32_t, 6> kSids{
                kSidCdInit, kSidSCmd, kSidNCmd, kSidSearchFile,
                kSidDiskReadyOld, kSidDiskReady};

            IopHost &m_host;
            mutable std::mutex m_mutex;
            uint64_t m_image = 0u;
            bool m_imageTried = false;
            std::set<uint64_t> m_unknown;
            uint32_t m_reads = 0u;
            uint32_t m_readBytes = 0u;
            uint32_t m_failedReads = 0u;
        };
    }

    std::unique_ptr<IopService> createCdvdFsvService(IopHost &host)
    {
        return std::make_unique<CdvdFsvService>(host);
    }
}
