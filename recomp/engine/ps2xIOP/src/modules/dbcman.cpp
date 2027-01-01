#include "module_factories.h"

#include <array>
#include <cstdint>
#include <mutex>
#include <sstream>
#include <string>

namespace ps2x::iop::detail
{
    namespace
    {
        constexpr uint32_t kDbcManSid = 0x80001300u;
        // sceDbcSendData2 goes to two services of its own, one per buffer of the guest (func_00102B00): +0 socket, +4 address, +8 length, +0xC data.
        constexpr uint32_t kDbcSendSid0 = 0x8000131Eu;
        constexpr uint32_t kDbcSendSid1 = 0x8000131Fu;
        constexpr uint32_t kRpcCheckVersion = 0x80001363u;
        // MUST satisfy the guest's check, not just look plausible. Radiata's libdbc init
        // (sceDbcInit, 00101F58) does:
        //     0x00102018  sra v0, s0, 4
        //     0x0010201C  beq v0, 0x31        ; requires (reply >> 4) == 0x31
        // i.e. any value in [0x310, 0x31F]. 0x0320 fails it, so the guest printed
        //   "libdbc: Module version mismatch [libdbc.a = 3.10, dbcman.irx = 3.20]"
        // on every iteration and its caller Pads_Start (0012D290) span forever
        // (`jal func_00101F58; sltu; xori; bnez` retry loop at 0x0012D2C0).
        constexpr uint32_t kDbcManVersion = 0x0310u;
        constexpr uint32_t kMaxUnknownRpcLogs = 32u;

        // The rest of the dbcman RPC surface Radiata actually issues. Until these were
        // implemented the module answered ONLY the version check and let everything else fall
        // through to a "handled, but reply nothing" stub -- so the guest's port open silently
        // failed, its pad handler marked the controller DISCONNECTED, and the game sat in its
        // main loop forever waiting for a button press. handled=true is also why the
        // [rpc-unhandled] diagnostic never fired: the miss was invisible.
        //
        // Every call shares one in-place buffer: send == receive == 0x0017E840, size 0x90.
        // RPC.cpp:870-890 performs no copy/echo/zero when resultAddress == receive.address,
        // so whatever we writeGuest into that buffer is what the guest reads.
        constexpr uint32_t kRpcCreateSocket = 0x80001301u; // sceDbcCreateSocket
        constexpr uint32_t kRpcDeleteSocket = 0x80001302u; // sceDbcDeleteSocket
        constexpr uint32_t kRpcGetDepNumber = 0x80001303u; // sceDbcGetDepNumber
        constexpr uint32_t kRpcSetWorkAddr = 0x80001304u;  // sceDbcSetWorkAddr
        constexpr uint32_t kRpcReceiveData = 0x8000131Au;  // sceDbcReceiveData

        // sceDbcReceiveData address words Radiata sends. Anything else is refused.
        constexpr uint32_t kDbcAddrPadState = 0x0101800Cu; // -> 1 status byte, 1 == connected
        constexpr uint32_t kDbcAddrActuator = 0x01038002u; // -> 1 byte: which motors there are, 1 small, 2 big
        constexpr uint32_t kDbcAddrMotors = 0x0103400Bu;   // sent: what the motors shall do

        // The work area the guest asks us to populate is 16 int32s indexed by socket handle;
        // sceDbcGetDepNumber (00102470) returns -12 and never issues kRpcGetDepNumber unless word[handle] == 1.
        constexpr uint32_t kWorkAreaBytes = 0x80u;
        constexpr uint32_t kMaxSockets = 16u;

        // Radiata's copy loop for a ReceiveData reply re-reads the length every iteration and
        // is unbounded, while the destination is a small stack buffer. Anything above 16 walks
        // over the caller's saved registers and return address, so the length is a hard cap,
        // not a formality.
        constexpr uint32_t kMaxReceivePayload = 16u;

        class DbcmanService final : public IopService
        {
        public:
            explicit DbcmanService(IopHost &host)
                : m_host(host)
            {
            }

            [[nodiscard]] std::string_view name() const override
            {
                return "dbcman";
            }

            [[nodiscard]] std::span<const uint32_t> sids() const override
            {
                return kSids;
            }

            void state(const std::function<void(void *, size_t)> &io) override
            {
                std::lock_guard<std::mutex> lock(m_mutex);
                io(&m_workAddr, sizeof m_workAddr); io(&m_sockets, sizeof m_sockets);
                m_host.setPadMotors(0u, 0u, 0u);        // a state saved in the middle of a vibration must not go on for ever
            }

            void reset() override
            {
                std::lock_guard<std::mutex> lock(m_mutex);
                m_unknownRpcLogCount = 0u;
                m_workAddr = 0u;
                m_sockets = {};
                m_receiveDataCalls = 0u;
                m_depNumberCalls = 0u;
                m_padStateCalls = 0u;
            }

            [[nodiscard]] RpcResult handleRpc(const RpcRequest &request) override
            {
                RpcResult result;
                if (request.sid == kDbcSendSid0 || request.sid == kDbcSendSid1)
                {
                    result.handled = true;
                    result.resultAddress = request.receive.address;
                    driveMotors(request.send.address);
                    return result;
                }
                if (request.sid != kDbcManSid)
                {
                    return result;
                }

                result.handled = true;
                result.resultAddress = request.receive.address;
                if (request.receive.address == 0u || request.receive.size == 0u)
                {
                    return result;
                }

                if (request.function == kRpcCheckVersion)
                {
                    const uint32_t wordCount = request.receive.size / sizeof(uint32_t);
                    const uint32_t count = wordCount < 4u ? wordCount : 4u;
                    for (uint32_t index = 0u; index < count; ++index)
                    {
                        const uint32_t address = request.receive.address + index * sizeof(uint32_t);
                        (void)m_host.writeGuest(address, &kDbcManVersion, sizeof(kDbcManVersion));
                    }
                    return result;
                }

                if (serviceDbcRpc(request))
                {
                    return result;
                }

                bool shouldLog = false;
                {
                    std::lock_guard<std::mutex> lock(m_mutex);
                    if (m_unknownRpcLogCount < kMaxUnknownRpcLogs)
                    {
                        ++m_unknownRpcLogCount;
                        shouldLog = true;
                    }
                }

                if (shouldLog)
                {
                    std::ostringstream message;
                    message << "[DBCMAN:stub]"
                            << " sid=0x" << std::hex << request.sid
                            << " rpc=0x" << request.function
                            << " send=0x" << request.send.address
                            << " sendSize=0x" << request.send.size
                            << " recv=0x" << request.receive.address
                            << " recvSize=0x" << request.receive.size;
                    m_host.log(LogLevel::Info, message.str());
                }
                return result;
            }

            void appendDebugMetrics(std::vector<DebugMetric> &metrics) const override
            {
                std::lock_guard<std::mutex> lock(m_mutex);
                metrics.push_back({"unknown_rpc_logs", m_unknownRpcLogCount, false});
                // The cheapest liveness signal for the pad path. If this stays at zero the
                // guest never got past the port open, so no input can be reaching it.
                metrics.push_back({"dbc_receive_data",
                                   static_cast<uint32_t>(m_receiveDataCalls), false});
                uint32_t open = 0u;
                for (const Socket &socket : m_sockets)
                {
                    open += socket.inUse ? 1u : 0u;
                }
                metrics.push_back({"dbc_sockets", open, false});
            }

        private:
            inline static constexpr std::array<uint32_t, 3> kSids{kDbcManSid, kDbcSendSid0, kDbcSendSid1};

            struct Socket
            {
                bool inUse = false;
                uint32_t frameBase = 0u; // EE address of the 0x100-byte double-buffered frame
                uint32_t port = 0u;
            };

            uint32_t readWord(uint32_t address) const
            {
                uint32_t value = 0u;
                return m_host.readGuest(address, &value, sizeof(value)) ? value : 0u;
            }

            // The guest packs only the motors we said there are, lowest bit first (Pad_SendMotors, 0012C860): one bit for the small one, eight for the big one.
            // Data: length of the list of motors (1), length of the values, the values (two bytes for both motors), the list.
            void driveMotors(uint32_t send)
            {
                std::lock_guard<std::mutex> lock(m_mutex);
                const uint32_t handle = readWord(send);
                if (handle >= kMaxSockets || !m_sockets[handle].inUse || readWord(send + 0x04u) != kDbcAddrMotors)
                    return;
                const uint32_t bits = readWord(send + 0x14u);
                m_host.setPadMotors(m_sockets[handle].port, bits & 1u, static_cast<uint8_t>(bits >> 1));
            }

            void writeWord(uint32_t address, uint32_t value)
            {
                (void)m_host.writeGuest(address, &value, sizeof(value));
            }

            // Publish one 0x80-byte input frame to BOTH halves of the socket's buffer.
            //
            // The guest takes the half with the larger counter at +0x7C (Pad2_NewestHalf, 001235B8), so
            // writing both makes the choice irrelevant and removes a whole class of tearing/alternation
            // bug. The counter is written at the bottom of this function -- see the note there.
            // ReceiveData remains our ONLY window to write here, because scePad2CreateSocket (00122FC0)
            // wipes both halves right after the socket opens and ps2xIOP has no per-frame hook.
            void publishInputFrame(uint32_t frameBase, const uint8_t (&pad)[32])
            {
                uint8_t frame[0x80]{};
                frame[0x00] = 1u; // device state: what the guest returns as "pad usable"
                frame[0x02] = 18u; // block0 length: >=6 enables sticks, >=18 enables pressure
                frame[0x03] = 4u;  // block1 length: >=3 enables sticks, >=4 enables pressure
                frame[0x04] = 1u;  // VALID; zero here makes the guest treat the frame as stale

                uint8_t *const block0 = frame + 0x1C;
                block0[0] = pad[2]; // buttons low, active low
                block0[1] = pad[3]; // buttons high, active low
                block0[2] = pad[4]; // right X
                block0[3] = pad[5]; // right Y
                block0[4] = pad[6]; // left X
                block0[5] = pad[7]; // left Y
                // 12 pressure bytes, in the order the guest unpacks them: Right, Left, Up,
                // Down, Triangle, Circle, Cross, Square, L1, L2, R1, R2. The raylib backend
                // does not produce pressures, so synthesise full force for anything held --
                // all-zero would read as "pressed with no force" now that the capability
                // descriptor advertises pressure support.
                {
                    const uint16_t buttons =
                        static_cast<uint16_t>(pad[2] | (static_cast<uint16_t>(pad[3]) << 8));
                    static constexpr uint16_t kPressureOrder[12] = {
                        0x0020u, 0x0080u, 0x0010u, 0x0040u, // Right, Left, Up, Down
                        0x1000u, 0x2000u, 0x4000u, 0x8000u, // Triangle, Circle, Cross, Square
                        0x0400u, 0x0100u, 0x0800u, 0x0200u, // L1, L2, R1, R2
                    };
                    for (uint32_t index = 0u; index < 12u; ++index)
                    {
                        // Buttons are ACTIVE LOW: a clear bit means held.
                        block0[6u + index] =
                            ((buttons & kPressureOrder[index]) == 0u) ? 0xFFu : 0x00u;
                    }
                }

                // Capability descriptor. The guest tests block1[0] != 0xF9 (else it takes an
                // alternate remap that loses L3/R3), block1[2] & 0x0F == 0x0F for sticks,
                // block1[2] & 0xF0 == 0xF0 for pressure, and block1[3] == 0xFF. All-0xFF
                // satisfies every gate at once.
                uint8_t *const block1 = frame + 0x1C + 18u;
                block1[0] = 0xFFu;
                block1[1] = 0xFFu;
                block1[2] = 0xFFu;
                block1[3] = 0xFFu;

                // COUNTER AT +0x7C. On the console it runs on: at this same frameBase it was 0x55EC and,
                // moments later, 0x5B5A.
                // scePad2GetState (001232C8) compares it with the one it saw last (00123688). New and not 0:
                // it answers with byte 0 of the frame and asks nobody. The same as before, or 0: it sends the
                // ReceiveData that brings us here. Pads_Read (0012CCF0) comes through it twice a picture, once
                // itself and once in scePad2GetButtonProfile: the first time it asks and we publish, the second
                // time it finds the new counter. So each picture gets one fresh frame.
                // With the 0 that used to stand here an injected press reached this frame (buttons=0xfff7)
                // and was still ignored.
                // Both halves get the SAME new value: whichever half the guest picks, it is the newest.
                {
                    static uint32_t s_inputSeq = 0u;
                    const uint32_t seq = ++s_inputSeq;
                    frame[0x7Cu] = static_cast<uint8_t>(seq & 0xFFu);
                    frame[0x7Du] = static_cast<uint8_t>((seq >> 8) & 0xFFu);
                    frame[0x7Eu] = static_cast<uint8_t>((seq >> 16) & 0xFFu);
                    frame[0x7Fu] = static_cast<uint8_t>((seq >> 24) & 0xFFu);
                }

                (void)m_host.writeGuest(frameBase, frame, sizeof(frame));
                (void)m_host.writeGuest(frameBase + 0x80u, frame, sizeof(frame));
            }

            // Returns true when the request was one of the dbcman calls we implement.
            bool serviceDbcRpc(const RpcRequest &request)
            {
                const uint32_t send = request.send.address;
                const uint32_t recv = request.receive.address;
                std::lock_guard<std::mutex> lock(m_mutex);

                switch (request.function)
                {
                case kRpcSetWorkAddr:
                {
                    // The guest hands us an EE work area and never writes it itself; the
                    // per-socket "ready" words have to arrive from this side or its socket
                    // open bails out with -12 before ever asking for a dep number.
                    m_workAddr = readWord(send + 0x04u);
                    if (m_workAddr != 0u)
                    {
                        (void)m_host.zeroGuest(m_workAddr, kWorkAreaBytes);
                        writeWord(m_workAddr + 0x00u, 1u);
                        writeWord(m_workAddr + 0x04u, 1u);
                    }
                    writeWord(recv + 0x00u, 0u);
                    return true;
                }

                case kRpcCreateSocket:
                {
                    const uint32_t port = readWord(send + 0x08u);
                    const uint32_t frameBase = readWord(send + 0x28u);
                    // The handle is used as an unchecked index into a 16-entry table, so it
                    // must stay in range and the two ports must not collide.
                    const uint32_t handle = (port < 2u) ? port : 0u;
                    m_sockets[handle] = Socket{true, frameBase, port};
                    if (m_workAddr != 0u)
                    {
                        writeWord(m_workAddr + handle * 4u, 1u);
                    }
                    writeWord(recv + 0x24u, handle); // the only reply field the guest reads
                    return true;
                }

                case kRpcGetDepNumber:
                {
                    // Any non-negative value works; the guest stores it and never reads it
                    // back. Succeeding here is what flips its socket to live.
                    writeWord(recv + 0x04u, 0u);
                    // Reaching this call AT ALL is the proof that the work-area gate opened --
                    // the guest returns -12 and never issues it otherwise. Log the first few.
                    if (m_depNumberCalls++ < 4u)
                    {
                        std::ostringstream message;
                        message << "[dbcman] GetDepNumber #" << m_depNumberCalls
                                << " handle=" << readWord(send + 0x00u)
                                << " (work-area gate is OPEN)";
                        m_host.log(LogLevel::Info, message.str());
                    }
                    return true;
                }

                case kRpcReceiveData:
                {
                    ++m_receiveDataCalls;
                    const uint32_t handle = readWord(send + 0x00u);
                    const uint32_t addressWord = readWord(send + 0x04u);
                    // NOTE: send+0x08 is the requested length on a real IRX, but both of
                    // Radiata's callers leave it as uninitialised stack garbage. Never read it.
                    if (handle >= kMaxSockets || !m_sockets[handle].inUse)
                    {
                        writeWord(recv + 0x08u, 0u);
                        writeWord(recv + 0x8Cu, 0xFFFFFFFFu);
                        return true;
                    }

                    if (addressWord == kDbcAddrPadState)
                    {
                        uint8_t pad[32]{};
                        const Socket &socket = m_sockets[handle];
                        // The raylib backend ignores the port and always reports the same
                        // device, so only port 0 is claimed as connected.
                        // PLAN 12.744 -- SPLIT THE CONJUNCTION SO THE PROBE CAN NAME WHICH HALF
                        // FAILED. `connected` was one `&&` of two independent conditions, and
                        // `[dbcman] connected=0` therefore could not distinguish "the guest's
                        // socket is not on port 0" from "no pad data is available" -- which is
                        // exactly the ambiguity that made 12.743b blame the wrong half (the
                        // injector wiring, which is in fact correct: PS2X_PAD_INJECT=6 reaches
                        // setPadOverrideStateForward -> setPadOverrideState, which sets
                        // g_padOverrideEnabled = true).
                        // PS2X_PAD_ANYPORT=1 accepts any port. The port gate exists only because
                        // "the raylib backend ignores the port and always reports the same
                        // device", so claiming a non-zero port is safe for a single-pad host and
                        // turns the hypothesis into a one-run experiment.
                        static const bool s_anyPort = []() {
                            const char *e = std::getenv("PS2X_PAD_ANYPORT");
                            return e != nullptr && e[0] != '0';
                        }();
                        const bool portOk = (socket.port == 0u) || s_anyPort;
                        const bool haveData =
                            m_host.readPadState(socket.port, 0u, pad, sizeof(pad));
                        const bool connected = portOk && haveData;
                        if (connected)
                        {
                            publishInputFrame(socket.frameBase, pad);
                        }

                        uint8_t status[12]{};
                        status[0] = connected ? 1u : 0u; // the guest reads byte 0 and nothing else
                        // Report the live button word periodically. This is the measurement
                        // that separates "the pad is connected" from "the pad is connected AND
                        // input flows": a frozen pad still satisfies every other check.
                        // PLAN 12.1726: the periodic sample alone cannot answer "did the press
                        // arrive". A 600 ms press against a 1-in-2000 sampler is very likely to be
                        // invisible, and a log full of "buttons=0xffff" then reads as "input never
                        // flowed" when it may only mean "input was never sampled". Buttons are
                        // active-low, so anything other than 0xFFFF is a press: log EVERY change of
                        // the button word, unconditionally, in addition to the periodic sample.
                        {
                            const uint16_t buttonsNow = static_cast<uint16_t>(
                                pad[2] | (static_cast<uint32_t>(pad[3]) << 8));
                            if (buttonsNow != m_lastButtons)
                            {
                                m_lastButtons = buttonsNow;
                                std::ostringstream change;
                                change << "[dbcman] BUTTONS handle=" << handle
                                       << " port=" << socket.port
                                       << " connected=" << (connected ? 1 : 0)
                                       << " buttons=0x" << std::hex << buttonsNow << std::dec
                                       << (buttonsNow != 0xFFFFu ? "  <<< PRESS" : "  (released)");
                                m_host.log(LogLevel::Info, change.str());
                            }
                        }
                        if (m_padStateCalls++ < 3u || (m_padStateCalls % 2000u) == 0u)
                        {
                            std::ostringstream message;
                            message << "[dbcman] padState #" << m_padStateCalls
                                    << " handle=" << handle
                                    // PLAN 12.744: port and haveData are the two independent
                                    // halves of `connected`. Printing the conjunction alone made
                                    // the failure unattributable.
                                    << " port=" << socket.port
                                    << " portOk=" << (portOk ? 1 : 0)
                                    << " haveData=" << (haveData ? 1 : 0)
                                    << " connected=" << (connected ? 1 : 0)
                                    << " buttons=0x" << std::hex
                                    << static_cast<uint32_t>(pad[2] |
                                                             (static_cast<uint32_t>(pad[3]) << 8))
                                    << " frame=0x" << socket.frameBase;
                            m_host.log(LogLevel::Info, message.str());
                        }
                        static_assert(sizeof(status) <= kMaxReceivePayload,
                                      "reply length must stay within the guest's stack buffer");
                        (void)m_host.writeGuest(recv + 0x0Cu, status, sizeof(status));
                        writeWord(recv + 0x08u, static_cast<uint32_t>(sizeof(status)));
                        writeWord(recv + 0x8Cu, 0u);
                        return true;
                    }

                    if (addressWord == kDbcAddrActuator)
                    {
                        // Both motors. The game asks at its first vibration and keeps the answer.
                        const uint8_t actuators[1] = {0x03u};
                        static_assert(sizeof(actuators) <= kMaxReceivePayload,
                                      "reply length must stay within the guest's stack buffer");
                        (void)m_host.writeGuest(recv + 0x0Cu, actuators, sizeof(actuators));
                        writeWord(recv + 0x08u, static_cast<uint32_t>(sizeof(actuators)));
                        writeWord(recv + 0x8Cu, 0u);
                        return true;
                    }

                    // Unknown address word: refuse rather than hand back a length we cannot
                    // vouch for, since the guest's copy loop is unbounded.
                    writeWord(recv + 0x08u, 0u);
                    writeWord(recv + 0x8Cu, 0xFFFFFFFFu);
                    return true;
                }

                case kRpcDeleteSocket:
                {
                    const uint32_t handle = readWord(send + 0x00u);
                    if (handle < kMaxSockets)
                    {
                        m_sockets[handle] = Socket{};
                        if (m_workAddr != 0u)
                        {
                            writeWord(m_workAddr + handle * 4u, 0u);
                        }
                    }
                    writeWord(recv + 0x04u, 0u);
                    return true;
                }

                default:
                    return false;
                }
            }

            IopHost &m_host;
            mutable std::mutex m_mutex;
            uint32_t m_unknownRpcLogCount = 0u;
            uint32_t m_workAddr = 0u;
            std::array<Socket, kMaxSockets> m_sockets{};
            uint64_t m_receiveDataCalls = 0u;
            uint32_t m_depNumberCalls = 0u;
            uint16_t m_lastButtons = 0xFFFFu;
    uint32_t m_padStateCalls = 0u;
        };
    }

    std::unique_ptr<IopService> createDbcmanService(IopHost &host)
    {
        return std::make_unique<DbcmanService>(host);
    }
}
