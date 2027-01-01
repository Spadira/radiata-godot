// Radiata Stories' sound driver, run as it is on the disc.
//
// The game loads twelve modules into the I/O processor from one bundle (disc file 1, sector 495006, SLZ-packed).
// Four of them make the sound: libsd (Sony's), Csm_ (the mixer: voices, volume, echo), Csd_ (plays sounds, sets,
// music and film sound, reads the disc) and Csi_, which takes the game's commands (RPC 0x1234). They run on
// emu::IopMachine; pad, memory card and disc modules stay native.
// PS2X_IOPEMU=0 brings back the old stand-in (radiata_snd.cpp), which only acknowledges commands.
#include "../emu/iop_machine.h"
#include "module_factories.h"

#include <array>
#include <cstdlib>
#include <cstring>
#include "ps2x/iop/frame_clock.h"

namespace ps2x::iop::detail
{
    namespace
    {
        constexpr uint32_t kBundleSector = 495006u, kBundleSectors = 100u, kSid = 0x1234u;

        // tri-Ace SLZ: byte LZSS; version 2 adds runs of one byte.
        std::vector<uint8_t> unpack(const uint8_t *p, const uint8_t *end, uint32_t size, int version)
        {
            std::vector<uint8_t> out; out.reserve(size);
            uint32_t flags = 0, bits = 0;
            while (out.size() < size && p + 3 <= end)
            {
                if (!bits) { flags = *p++; bits = 8; }
                const bool literal = flags & 1u; flags >>= 1; --bits;
                if (literal) { out.push_back(*p++); continue; }
                const uint32_t a = p[0], b = p[1], n = b >> 4; p += 2;
                if (version == 2 && n == 15u)
                {
                    if (b & 15u) out.insert(out.end(), (b & 15u) + 3u, uint8_t(a));
                    else out.insert(out.end(), a + 19u, *p++);
                    continue;
                }
                const uint32_t back = a | (b & 15u) << 8;
                if (!back || back > out.size()) return {};
                for (uint32_t i = 0; i < n + 3u; ++i) out.push_back(out[out.size() - back]);
            }
            out.resize(size);
            return out;
        }

        class RadiataIopService final : public IopService
        {
        public:
            explicit RadiataIopService(IopHost &host) : m_host(host), m_stub(createRadiataSndService(host)), m_machine(bus()), m_trace(std::getenv("PS2X_IOPTRACE") != nullptr)
            {
            }

            std::string_view name() const override { return "radiata-iop"; }
            std::span<const uint32_t> sids() const override { return kSids; }
            void reset() override { m_machine.reset(); m_on = m_tried = false; m_stub->reset(); }
            bool ownsIopMemory() override { return on(); }
            void state(const std::function<void(void *, size_t)> &io) override { m_stub->state(io); if (on()) m_machine.state(io); }
            void appendDebugMetrics(std::vector<DebugMetric> &m) const override { m_stub->appendDebugMetrics(m); }

            void frame() override
            {
                if (!on()) return;
                if (g_framePart < 1.0) return m_machine.advance(g_framePart);
                m_machine.frame();
                if (m_trace && ++m_frames % 120u == 0u) m_host.log(LogLevel::Info, "[radiata-iop] " + m_machine.status());
            }

            void onSifTransfer(const SifTransfer &t) override
            {
                if (!on()) return m_stub->onSifTransfer(t);
                if (t.kind != SifTransferKind::SetDma || t.phase != SifTransferPhase::AfterCopy) return;
                if (t.destinationAddress < 0x1000u && t.size == 16u) // a command: size, data address, number, argument
                {
                    uint32_t h[4];
                    if (m_host.readGuest(t.sourceAddress, h, sizeof h) && (h[0] & 0xFFu) >= 16u && h[2] < 32u) m_machine.command(h[2], h);
                    return;
                }
                m_machine.advance(g_framePart < 1.0 ? g_framePart : 0.0);
                std::vector<uint8_t> data(t.size);
                const bool ok = m_host.readGuest(t.sourceAddress, data.data(), data.size()) && m_machine.write(t.destinationAddress, data.data(), t.size);
                if (m_trace)
                {
                    uint32_t sum = 2166136261u; for (size_t i = 0x40; i < data.size(); ++i) sum = (sum ^ data[i]) * 16777619u; // the samples without their header
                    log("dma %x -> %x size %x sum %08x waiting %u %s", t.sourceAddress, t.destinationAddress, t.size, sum, m_machine.waiting(), ok ? "" : "(dropped)");
                    if (t.size == 0x1040u) { uint32_t h[16]; std::memcpy(h, data.data(), sizeof h); log("  head %x %x %x %x %x %x %x %x %x %x %x %x %x %x %x %x", h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7], h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15]); }
                }
            }

            RpcResult handleRpc(const RpcRequest &q) override
            {
                if (!on()) return m_stub->handleRpc(q);
                m_machine.advance(g_framePart < 1.0 ? g_framePart : 0.0);
                RpcResult result; result.handled = true; result.resultAddress = q.receive.address;
                std::array<uint32_t, 16> in{}, out{};
                const uint32_t n = std::min<uint32_t>(q.send.size, sizeof in), m = std::min<uint32_t>(q.receive.size, sizeof out);
                if (n) (void)m_host.readGuest(q.send.address, in.data(), n);
                // The status request for the music (Voice_Update, 0013BA50). Its answer comes as command 0, and says whether a block is still waiting in the mailbox: answered at once,
                // it would miss the block the game sends in reply to the last one, and the game would overwrite that block.
                if (q.function == 9u && g_framePart < 1.0)
                {
                    if (m) (void)m_host.writeGuest(q.receive.address, out.data(), m);
                    m_machine.rpcLater(kSid, 9u, in.data());
                    return result;
                }
                const bool ok = m_machine.rpc(kSid, q.function, in.data(), n, out.data(), m);
                if (m) (void)m_host.writeGuest(q.receive.address, out.data(), m);
                if (m_trace) log("rpc %x (%x %x %x %x) = %x %x %x %x %x", q.function, in[0], in[1], in[2], in[3], out[0], out[1], out[2], out[3], out[4]);
                return result;
            }

        private:
            // Started on first use: the disc's path is not known yet when the service is made.
            bool on()
            {
                if (m_tried) return m_on;
                m_tried = true;
                const char *e = std::getenv("PS2X_IOPEMU");
                m_on = !(e && e[0] == '0') && start();
                m_host.log(LogLevel::Info, m_on ? "[radiata-iop] sound driver running: " + m_machine.status() : "[radiata-iop] sound driver off");
                return m_on;
            }

            template <class... A> void log(const char *format, A... a)
            {
                char b[200], t[32]; std::snprintf(b, sizeof b, format, a...); std::snprintf(t, sizeof t, "%.3f ", m_machine.milliseconds()); m_host.log(LogLevel::Info, std::string("[radiata-iop] ") + t + b);
            }

            bool readDisc(uint32_t sector, uint32_t count, void *out)
            {
                const uint64_t f = m_host.openHostFile(m_host.hostPath(HostPathKind::CdImage));
                if (!f) return false;
                size_t got = 0; const size_t size = size_t(count) * 2048u;
                const bool ok = m_host.readHostFile(f, uint64_t(sector) * 2048u, out, size, got) && got == size;
                m_host.closeHostFile(f);
                return ok;
            }

            emu::IopBus bus()
            {
                emu::IopBus b;
                b.writeEe = [this](uint32_t ee, const void *p, uint32_t n) { (void)m_host.writeGuest(ee, p, n); };
                b.sendCommand = [this](uint32_t cid, uint32_t n) { if (m_trace) log("command %u to the game", cid); m_host.postEeSifCommand(cid, n); };
                b.readDisc = [this](uint32_t s, uint32_t n, void *p) { return readDisc(s, n, p); };
                b.audio = [this](const int16_t *p, uint32_t n) { m_host.audioOut(p, n); };
                b.log = [this](const std::string &t) { m_host.log(LogLevel::Info, t); };
                return b;
            }

            bool start()
            {
                std::vector<uint8_t> d(size_t(kBundleSectors) * 2048u);
                if (!readDisc(kBundleSector, kBundleSectors, d.data())) return false;
                size_t at = 0;
                for (int i = 0; at + 16u < d.size() && !std::memcmp(&d[at], "SLZ", 3); ++i)
                {
                    uint32_t h[3]; std::memcpy(h, &d[at + 4], 12);
                    // Counted from 0: 4 libsd, 5 Csm_, 6 Csd_, 7 Csi_.
                    if (i >= 4 && i <= 7)
                    {
                        const auto module = unpack(&d[at + 16], d.data() + d.size(), h[1], d[at + 3]);
                        if (!m_machine.load(module, "module " + std::to_string(i))) return false;
                    }
                    if (i == 7) return true;
                    at += h[2];
                }
                return false;
            }

            static constexpr std::array<uint32_t, 1> kSids{kSid};
            IopHost &m_host;
            std::unique_ptr<IopService> m_stub;
            emu::IopMachine m_machine;
            bool m_trace, m_on = false, m_tried = false;
            uint32_t m_frames = 0;
        };
    }

    std::unique_ptr<IopService> createRadiataIopService(IopHost &host) { return std::make_unique<RadiataIopService>(host); }
}
