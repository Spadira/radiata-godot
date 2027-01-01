// Radiata Stories' own IOP module - SID 0x1234.
//
// GAME-SPECIFIC, hence a profile service rather than a core one: 0x1234 is not a Sony SID, it is
// the game's own sound driver (Csm_, Csd_, Csi_ in disc file 1, sector 495006, started by StartUp,
// 00124630). radiata_iop.cpp runs that driver as it is. THIS FILE IS THE OLD STAND-IN: it is used
// with PS2X_IOPEMU=0, or when the driver cannot be loaded, and makes no sound.
//
// Protocol, read off the guest rather than guessed. SoundThread_Connect (0013D420) binds 0x1234;
// the only caller is SoundThread_SendCommand (0013D1C0), which drains a 32-slot COMMAND RING:
//
//     i = obj[0x18] + 1; if (i == 0x20) i = 0;
//     if (i != obj[0x1C])                                   // ring not empty
//         sceSifCallRpc(client = obj+0x2B4,
//                       fno    = *(obj + 0x20 + i*0x14),    // per-slot descriptor
//                       mode   = 0,
//                       send   = *(obj+0x2A0) + i*0x40, 0x40,
//                       recv   = *(obj+0x2A8),          0x40, 0);
//     return (result >= 0) ? 1 : 0;
//
// One 64-byte command at a time. The thread waits for the reply, and SoundThread_Answer (0013D270)
// copies it to where the asker wants it and calls his function: some answers matter.
//   1 start            2 exchange addresses   3 main volume       6 stereo or mono    7 make a slot for a set
//   9 state of music   A state of film sound  B, C begin, end a set                   E words for the disc key
//   10 play            12 end                 13, 14 does it still play               15 volume over a time
//   16 places in the room                     17 volume of the music                  18, 19 keep, ask its place
//   1B set the echo    1C is that still going on
//
// Scope: acknowledge with a zeroed reply, which is strictly better than the stale bytes the guest
// would read otherwise. E, 10 and 1C need a real answer, see below. Each distinct fno is logged once.
#include "module_factories.h"

#include <array>
#include <atomic>
#include <cstdint>
#include <mutex>
#include <set>
#include <sstream>
#include <string>
#include <vector>

namespace ps2x::iop::detail
{
    namespace
    {
        constexpr uint32_t kSidRadiataSnd = 0x1234u;
        constexpr uint32_t kMaxUnknownLogs = 32u;

        class RadiataSndService final : public IopService
        {
        public:
            explicit RadiataSndService(IopHost &host)
                : m_host(host)
            {
            }

            [[nodiscard]] std::string_view name() const override
            {
                return "radiata-snd";
            }

            [[nodiscard]] std::span<const uint32_t> sids() const override
            {
                return kSids;
            }

            void state(const std::function<void(void *, size_t)> &io) override
            {
                std::lock_guard<std::mutex> lock(m_mutex);
                io(&m_commands, sizeof m_commands); io(&m_postedAcks, sizeof m_postedAcks);
            }

            void reset() override
            {
                std::lock_guard<std::mutex> lock(m_mutex);
                m_seen.clear();
                m_commands = 0u;
            }

            // Radiata's sound bank upload: the EE streams 4KB blocks to this (HLE'd)
            // IOP module via sceSifSendCmd -- a two-entry SetDma whose second entry is
            // the 16-byte SifCmdHdr {psize|dsize<<8, dest, cid, opt} with a USER cid
            // (observed: cid 1, "SEQW" sequence/wave data from disc READ #4). The real
            // module acknowledges each received block with an IOP->EE SIF CMD carrying
            // the same cid; the EE's registered handler (Radiata: cid 4, 2, 1, 0 ->
            // 0x13CA20/60/A0/E0 -> [0x1A1EC0]->vt[+0xC](obj, cid) -> Sound_Message, 0013EFA0)
            // decrements the remaining-bytes counter and queues the next block.
            // Without the ack the boot loader parks in state 6 / sub-state 5 forever.
            void onSifTransfer(const SifTransfer &transfer) override
            {
                if (transfer.kind != SifTransferKind::SetDma ||
                    transfer.phase != SifTransferPhase::AfterCopy ||
                    transfer.size != 16u ||
                    transfer.destinationAddress >= 0x1000u)
                {
                    return;
                }

                uint32_t header[4] = {0u, 0u, 0u, 0u};
                if (!m_host.readGuest(transfer.sourceAddress, header, sizeof(header)))
                {
                    return;
                }
                const uint32_t psize = header[0] & 0xFFu;
                const uint32_t dsize = header[0] >> 8;
                const uint32_t cid = header[2];
                if (psize != 16u || cid < 1u || cid >= 0x20u)
                {
                    return;
                }

                // This counter was born as "ACK DROPPED" while postEeSifCommand was a no-op, and
                // it earned its keep: it showed exactly ONE drop (cid=1 dsize=0x1000) followed by
                // 19,080 frames of zero progress, which is what justified porting the delivery
                // path instead of guessing. The path is live now, so the label would be a lie --
                // renamed rather than deleted, because the count is still the block-loop rate.
                {
                    const uint32_t posted = ++m_postedAcks;
                    if (posted <= 8u || (posted & 63u) == 0u)
                    {
                        std::ostringstream os;
                        os << "[radiata-snd] ack post"
                           << " cid=" << cid
                           << " dsize=0x" << std::hex << dsize
                           << " src=0x" << transfer.sourceAddress << std::dec
                           << " n=" << posted;
                        m_host.log(LogLevel::Info, os.str());
                    }
                }
                m_host.postEeSifCommand(cid, dsize);
            }

            [[nodiscard]] RpcResult handleRpc(const RpcRequest &request) override
            {
                RpcResult result;
                result.handled = true;
                result.resultAddress = request.receive.address;

                // UNDEDUPED command stream. The [radiata-snd] cmd log below is deduped by fno, so it can show
                // WHICH fnos occur but never HOW MANY or in what ORDER. Every command shares one reply buffer
                // (measured: all recv=0x452E40), but no answer can be lost by that: SoundThread (0013D3C0)
                // sends the next command only after it has copied the answer to the last one. The first 400 are
                // printed and then every 64th; fno 0x10 ALWAYS.
                {
                    static uint32_t s_seq = 0u;
                    const uint32_t seq = ++s_seq;
                    if (seq <= 400u || (seq & 63u) == 0u || request.function == 0x10u)
                    {
                        std::ostringstream os;
                        // The game sends all its commands with mode 0 and no end function: its sound thread
                        // waits until the call is over. Both are printed to show it.
                        os << "[snd-seq] #" << std::dec << seq
                           << " fn=0x" << std::hex << request.function
                           << " mode=0x" << request.mode
                           << " end=0x" << request.endFunction
                           << " recv=0x" << request.receive.address
                           << "/" << std::dec << request.receive.size
                           << (request.function == 0x10u ? "   <== FNO 0x10 (kind=2 written here)" : "");
                        m_host.log(LogLevel::Info, os.str());
                    }
                }

                if (request.receive.address != 0u && request.receive.size != 0u)
                {
                    (void)m_host.zeroGuest(request.receive.address, request.receive.size);
                }

                // fno 0x0E: the words for the disc key. Sound_GetDiscKey (0013DA00) waits for the answer and,
                // IF reply word 0 is non-zero, copies reply words +0x04/+0x08/+0x0C/+0x10 to the four words
                // that StartUp (00124630, at 0x00124D70) feeds through the VU0 microprogram
                // `vf03 = vf01 * c1 + c2` (per-lane constants) to make the 16-byte key at 0x0019E9F0, which
                // scrambled (SLE) files need. With a zeroed reply nothing is copied, the key is wrong and the
                // overlay decrypts to garbage (first seen as a 4 GB BSS memset from a corrupt header size).
                //
                // The real driver does not compute them: they are four fixed words out of the program Csi_
                // (07:d28), inverted. The first two are next to nothing as numbers and drop out when the VU0
                // adds c2, so 0 stands for them here. The other two were first worked out backwards from the
                // known-good key.
                if (request.function == 0x0Eu &&
                    request.receive.address != 0u && request.receive.size >= 0x14u)
                {
                    // The VU0 rounds toward zero, so values worked out for round-to-nearest give key words one
                    // too low. Under truncation exactly one input fits each word: these two, and they are the
                    // words the real driver answers.
                    const uint32_t reply[5] = {1u, 0u, 0u, 0x46FCC888u, 0x793CC535u};
                    (void)m_host.writeGuest(request.receive.address, reply, sizeof(reply));
                }

                // fno 0x1C: is the change of the echo (fno 0x1B) still going on? 1 = yes, 0 = no. The sound
                // driver's order 9 (Echo_Update, 0012F560) waits until none of the 60 sounds plays, sends fno
                // 0x1B, asks with 0x1C and looks at the answer (sub-state 2 at 0x12F6F0, word at +0x378,
                // compared at 0x12F704-0x12F70C): 1 -> the order is over (+0x110 = 0) and the boot continues;
                // anything else -> it begins again and sends fno 0x1B once more -- FOREVER with a zeroed
                // reply (observed: main pinned in the allocator at 0x12C0B0, render halted). So the answer
                // here is 1, "I am at it".
                if (request.function == 0x1Cu &&
                    request.receive.address != 0u && request.receive.size >= 4u)
                {
                    const uint32_t done = 1u;
                    (void)m_host.writeGuest(request.receive.address, &done, sizeof(done));
                }

                // fno 0x10: PLAY. Reply word 0 is the handle of what plays: 1 = music, 2 = film sound, from
                // 0x10 up a sound; 0 = refused, below 0 = there is no such thing. A zeroed reply parked the boot.
                //
                // For music the answer goes to MusicStream_Began (0012EFB0): into the list of running pieces
                // (sound driver +0x18, how many +0x34) and to +0x338. Whether a piece still plays is asked by
                // its handle (Sound_IsHandlePlaying, 0013F920): for 1 and 2 the game looks at its own stream
                // object (+0xAC music, +0xB0 film sound), for any other it asks with fno 0x13 and gets the
                // number of the command back, which is not 0 = "still busy". So with handle 0 the piece never
                // ended. Measured at the freeze: ids=0x17,0,0  kind=0x0,0,0  mgr+0x30=1  mgr+0x34=1, and
                // "cmd fn=0x13" in the log; scene state 0x32/substate 3 never advanced.
                //
                // Reply 2, not 1, although 1 is what the driver answers for music. With 2 the game looks at
                // +0xB0, which is 0 as long as no film sound runs, so the piece counts as over at once.
                if (request.function == 0x10u &&
                    request.receive.address != 0u && request.receive.size >= 4u)
                {
                    // Why not 1. Any handle above 0 sets +0xAC to 1, the music runs (Voice_MusicBegan,
                    // 0013B0A0). Its end is asked for by the same handle (Sound_SendEnd 0013F970, Stream_End
                    // 0013AFF0): 1 sets +0xAC to 2, 2 looks at +0xB0 only. From 2 on it is Voice_Update
                    // (0013BA50) that takes +0xAC over 3 and 4 back to 0, and only when the driver has sent a
                    // state block (message 0), which this stand-in never does. So with 1 the piece runs for ever:
                    // tried, 2 of 2 runs stood still in the intro film (scene 0x32/3), while with 2 the boot
                    // reached 0x71 in 5 of 5. The price of 2: +0xAC stays at 1, and Music_PlayDisc (0013B3D0)
                    // refuses every later piece.
                    // The same answer goes to every play command here, also to those for sounds.
                    // PS2X_SND_KIND1=1 answers 1 instead.
                    static const uint32_t s_kindSel = []() -> uint32_t {
                        const char *e = std::getenv("PS2X_SND_KIND1");
                        return (e != nullptr && e[0] != '0') ? 1u : 2u;
                    }();
                    const uint32_t kind = s_kindSel;
                    (void)m_host.writeGuest(request.receive.address, &kind, sizeof(kind));

                    // PS2X_SND_CID0=1 also sends message 0 after a play command.
                    //
                    // onSifTransfer above only ECHOES BACK the cid the EE sent, and refuses cid 0. As long as no
                    // music gets decoded the EE only sends cid 1, the pieces of a sound set. Measured: the handler
                    // 13CAA0 fires, 13CA20 / 13CA60 / 13CAE0 have ZERO calls, whole run.
                    //
                    // The driver has four messages, each with a handler that passes its number to Sound_Message
                    // (0013EFA0) of the port at 0x001A1EC0:
                    //     cid 0 -> 0013CAE0   a state block of the music has come
                    //     cid 1 -> 0013CAA0   next piece of the set, please
                    //     cid 2 -> 0013CA60   the place for the next plain film sound has come
                    //     cid 4 -> 0013CA20   the mailbox is free: send the next block of music
                    // 0, 2 and 4 go on to Sound_StatusArrived (0013C2F0). Only 0 sets stream+0x28 = 1, and
                    // without that Voice_Update (0013BA50) neither goes on with the music nor ends it.
                    //
                    // The real driver first writes the state block to the address that came with fno 9. Here
                    // nothing is written, so the game reads whatever lies there: a switch for tests, no more.
                    // Delivery is held while [0x001A1EC0] is 0 (measured non-zero, 0x0019E79C).
                    static const bool s_cid0 = []() -> bool {
                        const char *e = std::getenv("PS2X_SND_CID0");
                        return e != nullptr && e[0] != '0';
                    }();
                    // Log BOTH the arrival of fno 0x10 and the post itself, so that "never reached" and "reached
                    // but ineffective" can be told apart in one run. All the game's sound commands come through
                    // here (SoundThread_SendCommand), so no line at all means that nothing was to be played.
                    {
                        static std::atomic<uint32_t> s_c0{0u};
                        const uint32_t k = s_c0.fetch_add(1u, std::memory_order_relaxed) + 1u;
                        if (k <= 8u || (k % 100u) == 0u)
                        {
                            std::ostringstream cs;
                            cs << "[radiata-snd] fno 0x10 REACHED #" << k
                               << " cid0lever=" << (s_cid0 ? "ON" : "off");
                            m_host.log(LogLevel::Info, cs.str());
                        }
                    }
                    if (s_cid0)
                    {
                        static std::atomic<uint32_t> s_p0{0u};
                        const uint32_t k = s_p0.fetch_add(1u, std::memory_order_relaxed) + 1u;
                        m_host.postEeSifCommand(0u, 0u);
                        if (k <= 8u || (k % 100u) == 0u)
                        {
                            std::ostringstream ps;
                            ps << "[radiata-snd] POSTED cid=0 #" << k;
                            m_host.log(LogLevel::Info, ps.str());
                        }
                    }
                }
                std::lock_guard<std::mutex> lock(m_mutex);
                ++m_commands;
                if (m_seen.insert(request.function).second &&
                    m_seen.size() <= kMaxUnknownLogs)
                {
                    std::ostringstream os;
                    os << "[radiata-snd] cmd fn=0x" << std::hex << request.function
                       << " send=0x" << request.send.address
                       << "/" << std::dec << request.send.size
                       << " recv=0x" << std::hex << request.receive.address
                       << "/" << std::dec << request.receive.size;
                    m_host.log(LogLevel::Info, os.str());
                }
                return result;
            }

            void appendDebugMetrics(std::vector<DebugMetric> &metrics) const override
            {
                std::lock_guard<std::mutex> lock(m_mutex);
                metrics.push_back({"commands", m_commands, false});
                metrics.push_back({"distinct_fns",
                                   static_cast<uint32_t>(m_seen.size()), false});
            }

        private:
            inline static constexpr std::array<uint32_t, 1> kSids{kSidRadiataSnd};

            IopHost &m_host;
            mutable std::mutex m_mutex;
            std::set<uint32_t> m_seen;
            uint32_t m_commands = 0u;
            // Not under m_mutex: onSifTransfer runs on the transfer path, and taking the RPC lock
            // there would couple two paths purely for a diagnostic.
            std::atomic<uint32_t> m_postedAcks{0u};
        };
    }

    std::unique_ptr<IopService> createRadiataSndService(IopHost &host)
    {
        return std::make_unique<RadiataSndService>(host);
    }
}
