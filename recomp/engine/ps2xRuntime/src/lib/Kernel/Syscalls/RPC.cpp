#include "Common.h"
#include "RPC.h"
#include "../../ps2_iop_transport.h"
#include "../Stubs/SIF.h" // ps2_stubs::lookupSifCmdHandler -- IOP->EE command delivery

#include <cstdlib> // getenv/strtoul for PS2X_RPCWATCH / PS2X_LOG_CAP
#include <mutex>
#include <set>

namespace ps2_syscalls
{
    namespace
    {
        // ---------------------------------------------------------------------------
        // RPC diagnostics gate.
        //
        // The completion-path traces below were indispensable while tracking the boot
        // hang, but they fire on every disc read. Keep them in the tree (a silent RPC
        // layer is exactly what made a missing completion indistinguishable from a
        // working one) and gate the chatty ones so a normal run stays quiet.
        //   PS2X_RPCWATCH=1   enable [rpc-abi] / [rpc-end] / [dvd-cli] / [rpc-endfunc]
        //   PS2X_LOG_CAP=N    per-trace line cap (0 = unlimited); defaults per trace
        // [rpc-unhandled] is NOT gated: it reports each distinct (sid, fno) exactly
        // once and a missing service is always worth knowing about.
        // ---------------------------------------------------------------------------
        bool rpcWatchEnabled()
        {
            static const bool enabled = []() -> bool
            {
                const char *value = std::getenv("PS2X_RPCWATCH");
                return value != nullptr && value[0] != '\0' && value[0] != '0';
            }();
            return enabled;
        }

        uint32_t rpcLogCap(uint32_t defaultCap)
        {
            const char *value = std::getenv("PS2X_LOG_CAP");
            return value != nullptr ? static_cast<uint32_t>(std::strtoul(value, nullptr, 0)) : defaultCap;
        }

        void rpcWriteGuestU32(uint8_t *rdram, uint32_t address, uint32_t value)
        {
            uint8_t *host = getMemPtr(rdram, address);
            if (host)
            {
                std::memcpy(host, &value, sizeof(value));
            }
        }

        uint32_t rpcReadGuestU32(const uint8_t *rdram, uint32_t address)
        {
            const uint8_t *host = getConstMemPtr(rdram, address);
            uint32_t value = 0u;
            if (host)
            {
                std::memcpy(&value, host, sizeof(value));
            }
            return value;
        }

        SifRpcDebugEvent makeRpcDebugEvent(const char *op, R5900Context *ctx, PS2Runtime *runtime)
        {
            SifRpcDebugEvent event{};
            event.op = op;
            event.pc = ctx ? ctx->pc : 0u;
            event.ra = ctx ? getRegU32(ctx, 31) : 0u;
            event.threadId = runtime ? static_cast<uint32_t>(runtime->eeScheduler().currentThreadId()) : 0u;
            return event;
        }

        void pushSifRpcDebugEventLocked(SifRpcDebugEvent event)
        {
            event.seq = ++g_sif_rpc_debug_next_seq;
            g_sif_rpc_debug_history[event.seq % kSifRpcDebugHistoryCount] = event;
        }

        void pushSifRpcDebugEvent(SifRpcDebugEvent event)
        {
            std::lock_guard<std::mutex> lock(g_rpc_mutex);
            pushSifRpcDebugEventLocked(event);
        }

        void fillRpcDebugPreview(const uint8_t *rdram, uint32_t addr, uint32_t size, uint8_t *preview, uint32_t &previewSize)
        {
            previewSize = 0u;
            if (!rdram || !addr || !preview || size == 0u)
            {
                return;
            }

            const uint32_t count = std::min<uint32_t>(size, static_cast<uint32_t>(kSifRpcDebugPreviewBytes));
            for (uint32_t i = 0; i < count; ++i)
            {
                const uint8_t *ptr = getConstMemPtr(rdram, addr + i);
                if (!ptr)
                {
                    break;
                }
                preview[i] = *ptr;
                ++previewSize;
            }
        }

        std::string formatRpcTraceBytes(const uint8_t *bytes, uint32_t count)
        {
            std::string out;
            if (!bytes || count == 0u)
            {
                return out;
            }

            char item[4] = {};
            for (uint32_t i = 0; i < count; ++i)
            {
                std::snprintf(item, sizeof(item), "%02X", bytes[i]);
                if (!out.empty())
                {
                    out.push_back(' ');
                }
                out += item;
            }
            return out;
        }

#ifndef PS2X_ENABLE_IOP_RPC_TRACE
#define PS2X_ENABLE_IOP_RPC_TRACE 1
#endif

#if PS2X_ENABLE_IOP_RPC_TRACE
        std::string loadedIopModuleTraceSummary()
        {
            std::lock_guard<std::mutex> lock(g_sif_module_mutex);
            std::string out;
            uint32_t count = 0u;
            for (const auto &entry : g_sif_modules_by_id)
            {
                const SifModuleRecord &module = entry.second;
                if (!module.loaded)
                {
                    continue;
                }

                if (!out.empty())
                {
                    out += "; ";
                }
                out += module.pathKey.empty() ? module.path : module.pathKey;
                ++count;
                if (count >= 6u)
                {
                    break;
                }
            }
            return out;
        }

        void logUnhandledRpcTrace(const SifRpcDebugEvent &event)
        {
            static std::unordered_set<uint64_t> loggedSignatures;
            if (std::strcmp(event.op ? event.op : "", "CallRpc") != 0)
            {
                return;
            }

            uint64_t signature = 1469598103934665603ull;
            auto mixSignature = [&](uint32_t value)
            {
                signature ^= static_cast<uint64_t>(value);
                signature *= 1099511628211ull;
            };
            mixSignature(event.sid);
            mixSignature(event.rpcNum);
            mixSignature(event.sendSize);
            mixSignature(event.recvSize);
            if (!loggedSignatures.insert(signature).second || loggedSignatures.size() > 128u)
            {
                return;
            }

            const std::string modules = loadedIopModuleTraceSummary();
            std::cerr << "[IOP/RPC trace:unhandled]"
                      << " sid=0x" << std::hex << event.sid
                      << " rpc=0x" << event.rpcNum
                      << " pc=0x" << event.pc
                      << " ra=0x" << event.ra
                      << " send=0x" << event.sendBuf << "/" << std::dec << event.sendSize
                      << " recv=0x" << std::hex << event.recvBuf << "/" << std::dec << event.recvSize
                      << " sendBytes=[" << formatRpcTraceBytes(event.sendPreview, event.sendPreviewSize) << "]"
                      << " loadedModules=[" << modules << "]"
                      << std::dec << std::endl;
        }
#endif

        bool signalRpcCompletionSema(PS2Runtime *runtime, uint32_t semaId)
        {
            if (!runtime || semaId == 0u || semaId > 0xFFFFu)
            {
                return false;
            }
            return runtime->eeScheduler().signalSemaphore(static_cast<int>(semaId), true) >= 0;
        }

        // ---------------------------------------------------------------------------
        // SIF_CMD_RPC_END reply synthesis (restored boot fix).
        //
        // sceSifAddCmdHandler records handlers in g_sifCmdHandlers, but nothing ever
        // invoked them: the runtime implements the registration half of SIF CMD and
        // none of the delivery half. On hardware the IOP DMAs a reply packet, the EE
        // takes a SIF0 interrupt, and the registered handler runs -- and THAT is what
        // completes an RPC: it invokes client->end_function(client->end_param) and
        // signals client->hdr.sema_id.
        //
        // Without it Radiata Stories hangs at boot. All its reads from the disc are sceCdRead (001018A8,
        // sid 0x80000595, fno 1), called by one thread, Disc_Thread (00135560), which then sleeps on the
        // semaphore at +0x38. Only this reply runs the end function of the read, Cd_ReadDone (001005A0);
        // that wakes the callback thread of the disc library, and Disc_ReadDone (00136660), called there,
        // raises the semaphore. With no reply the thread sleeps for ever and the main thread spins at
        // 0x1379a0 (Disc_LoadDirectory) on the "disc busy" byte at obj+0xD983. FILEIO (sid 0x80000001,
        // sceRead 00117BB0) is only used for a hard disk, which this game never has.
        //
        // With an HLE IOP the reply payload is already in guest memory by the time we
        // return from PS2IopTransport::handleRpc, so all that is missing is the packet.
        // Layout verified against the guest handler itself (Rpc_EndHandler, 0x00115AA0):
        //     lw v1,32(s2)  -> packet[+0x20] compared against 0x8000000A / 0x80000009
        //     lw s1,28(s2)  -> packet[+0x1C] is the client
        //     lw v0,28(s1) ; jalr v0  -> client->end_function
        // i.e. the handler takes a SifRpcRendPkt, NOT the client.
        //
        // The packets come from a small ring rather than one static buffer: the EE
        // scheduler transfers away from us on invokeCurrent(), so a nested SifCallRpc
        // can start before the previous handler has consumed its packet.
        uint32_t acquireRpcEndPacket(PS2Runtime *runtime)
        {
            constexpr uint32_t kRendPacketSize = 0x30u;
            constexpr uint32_t kRendPacketCount = 8u;

            if (!runtime)
            {
                return 0u;
            }

            static uint32_t packets[kRendPacketCount] = {};
            static uint32_t nextPacket = 0u;
            static bool allocated = false;
            if (!allocated)
            {
                allocated = true;
                for (uint32_t i = 0; i < kRendPacketCount; ++i)
                {
                    packets[i] = runtime->guestMalloc(kRendPacketSize, 16u);
                }
            }

            const uint32_t packet = packets[nextPacket % kRendPacketCount];
            nextPacket = (nextPacket + 1u) % kRendPacketCount;
            return packet;
        }

    } // namespace

    void SifStopModule(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        const int32_t moduleId = static_cast<int32_t>(getRegU32(ctx, 4)); // $a0
        const uint32_t resultAddr = getRegU32(ctx, 7);                    // $a3 (int* result, optional)

        uint32_t refsLeft = 0;
        const bool knownModule = trackSifModuleStop(moduleId, &refsLeft);
        const int32_t ret = knownModule ? 0 : -1;

        if (resultAddr != 0)
        {
            int32_t *hostResult = reinterpret_cast<int32_t *>(getMemPtr(rdram, resultAddr));
            if (hostResult)
            {
                *hostResult = knownModule ? 0 : -1;
            }
        }

        if (knownModule)
        {
            std::string modulePath;
            {
                std::lock_guard<std::mutex> lock(g_sif_module_mutex);
                auto it = g_sif_modules_by_id.find(moduleId);
                if (it != g_sif_modules_by_id.end())
                {
                    modulePath = it->second.path;
                }
            }
            logSifModuleAction("stop", moduleId, modulePath, refsLeft);
        }

        setReturnS32(ctx, ret);
    }

    void SifLoadModule(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        const uint32_t pathAddr = getRegU32(ctx, 4); // $a0
        const std::string modulePath = readGuestCStringBounded(rdram, pathAddr, kMaxSifModulePathBytes);
        if (modulePath.empty())
        {
            setReturnS32(ctx, -1);
            return;
        }

        const int32_t moduleId = trackSifModuleLoad(modulePath);
        if (moduleId <= 0)
        {
            setReturnS32(ctx, -1);
            return;
        }

        uint32_t refs = 0;
        {
            std::lock_guard<std::mutex> lock(g_sif_module_mutex);
            auto it = g_sif_modules_by_id.find(moduleId);
            if (it != g_sif_modules_by_id.end())
            {
                refs = it->second.refCount;
            }
        }
        logSifModuleAction("load", moduleId, modulePath, refs);

        setReturnS32(ctx, moduleId);
    }

    void SifInitRpc(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        std::lock_guard<std::mutex> lock(g_rpc_mutex);
        if (runtime)
        {
            PS2IopTransport::reset(runtime);
        }
        if (!g_rpc_initialized)
        {
            g_rpc_servers.clear();
            g_rpc_clients.clear();
            g_rpc_next_id = 1;
            g_rpc_packet_index = 0;
            g_rpc_server_index = 0;
            g_rpc_active_queue = 0;
            g_sif_rpc_debug_next_seq = 0;
            for (size_t i = 0; i < kSifRpcDebugHistoryCount; ++i)
            {
                g_sif_rpc_debug_history[i] = SifRpcDebugEvent{};
            }
            g_rpc_initialized = true;
            RUNTIME_LOG("[SifInitRpc] Initialized");
        }

        SifRpcDebugEvent event = makeRpcDebugEvent("InitRpc", ctx, runtime);
        event.result = 0;
        pushSifRpcDebugEventLocked(event);
        setReturnS32(ctx, 0);
    }

    void SifBindRpc(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        uint32_t clientPtr = getRegU32(ctx, 4);
        uint32_t rpcId = getRegU32(ctx, 5);
        uint32_t mode = getRegU32(ctx, 6);

        t_SifRpcClientData *client = reinterpret_cast<t_SifRpcClientData *>(getMemPtr(rdram, clientPtr));

        if (!client)
        {
            SifRpcDebugEvent event = makeRpcDebugEvent("BindRpc", ctx, runtime);
            event.clientPtr = clientPtr;
            event.sid = rpcId;
            event.mode = mode;
            event.flags = kSifRpcDebugFlagMissingClient;
            event.result = -1;
            pushSifRpcDebugEvent(event);
            setReturnS32(ctx, -1);
            return;
        }

        client->command = 0;
        client->buf = 0;
        client->cbuf = 0;
        client->end_function = 0;
        client->end_param = 0;
        client->server = 0;
        client->hdr.pkt_addr = 0;
        client->hdr.sema_id = -1;
        client->hdr.mode = mode;

        uint32_t serverPtr = 0;
        {
            std::lock_guard<std::mutex> lock(g_rpc_mutex);
            client->hdr.rpc_id = g_rpc_next_id++;
            auto it = g_rpc_servers.find(rpcId);
            if (it != g_rpc_servers.end())
            {
                serverPtr = it->second.sd_ptr;
            }
            g_rpc_clients[clientPtr] = {};
            g_rpc_clients[clientPtr].sid = rpcId;
        }

        if (!serverPtr)
        {
            // Allocate a dummy server so bind loops can proceed.
            serverPtr = rpcAllocServerAddr(rdram);
            if (serverPtr)
            {
                t_SifRpcServerData *dummy = reinterpret_cast<t_SifRpcServerData *>(getMemPtr(rdram, serverPtr));
                if (dummy)
                {
                    std::memset(dummy, 0, sizeof(*dummy));
                    dummy->sid = static_cast<int>(rpcId);
                }
                std::lock_guard<std::mutex> lock(g_rpc_mutex);
                g_rpc_servers[rpcId] = {rpcId, serverPtr};
            }
        }

        if (serverPtr)
        {
            t_SifRpcServerData *sd = reinterpret_cast<t_SifRpcServerData *>(getMemPtr(rdram, serverPtr));
            client->server = serverPtr;
            client->buf = sd ? sd->buf : 0;
            client->cbuf = sd ? sd->cbuf : 0;
        }
        else
        {
            client->server = 0;
            client->buf = 0;
            client->cbuf = 0;
        }

        SifRpcDebugEvent event = makeRpcDebugEvent("BindRpc", ctx, runtime);
        event.clientPtr = clientPtr;
        event.serverPtr = serverPtr;
        event.sid = rpcId;
        event.mode = mode;
        event.result = 0;
        pushSifRpcDebugEvent(event);
        setReturnS32(ctx, 0);
    }

    void SifCallRpc(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        std::lock_guard<std::recursive_mutex> rpcCallLock(g_sif_call_rpc_mutex);

        const uint32_t clientPtr = getRegU32(ctx, 4);
        const uint32_t rpcNum = getRegU32(ctx, 5);
        const uint32_t mode = getRegU32(ctx, 6);
        const uint32_t sendBuf = getRegU32(ctx, 7);
        const uint32_t stackPointer = getRegU32(ctx, 29);

        const uint32_t sendSizeRegisters = getRegU32(ctx, 8);
        const uint32_t receiveBufferRegisters = getRegU32(ctx, 9);
        const uint32_t receiveSizeRegisters = getRegU32(ctx, 10);
        const uint32_t endFunctionRegisters = getRegU32(ctx, 11);
        uint32_t endParameterRegisters = 0u;
        (void)readStackU32(rdram, stackPointer, 0x0u, endParameterRegisters);

        uint32_t sendSizeStack = 0u;
        uint32_t receiveBufferStack = 0u;
        uint32_t receiveSizeStack = 0u;
        uint32_t endFunctionStack = 0u;
        uint32_t endParameterStack = 0u;
        (void)readStackU32(rdram, stackPointer, 0x10u, sendSizeStack);
        (void)readStackU32(rdram, stackPointer, 0x14u, receiveBufferStack);
        (void)readStackU32(rdram, stackPointer, 0x18u, receiveSizeStack);
        (void)readStackU32(rdram, stackPointer, 0x1Cu, endFunctionStack);
        (void)readStackU32(rdram, stackPointer, 0x20u, endParameterStack);

        const auto looksLikeGuestPointer = [](uint32_t value)
        {
            if (value == 0u)
            {
                return true;
            }
            const uint32_t normalized = value & 0x1FFFFFFFu;
            return normalized >= 0x10000u && normalized < PS2_RAM_SIZE;
        };
        const auto looksLikeSize = [](uint32_t value)
        {
            return value <= 0x02000000u;
        };
        const auto plausiblePack = [&](uint32_t sendSize,
                                       uint32_t receiveBuffer,
                                       uint32_t receiveSize,
                                       uint32_t endFunction)
        {
            return looksLikeSize(sendSize) &&
                   looksLikeGuestPointer(receiveBuffer) &&
                   looksLikeSize(receiveSize) &&
                   (endFunction == 0u || looksLikeGuestPointer(endFunction));
        };

        const bool registerPackPlausible =
            plausiblePack(sendSizeRegisters,
                          receiveBufferRegisters,
                          receiveSizeRegisters,
                          endFunctionRegisters);
        const bool stackPackPlausible =
            plausiblePack(sendSizeStack,
                          receiveBufferStack,
                          receiveSizeStack,
                          endFunctionStack);

        uint32_t sidHint = 0u;
        {
            std::lock_guard<std::mutex> lock(g_rpc_mutex);
            const auto clientIt = g_rpc_clients.find(clientPtr);
            if (clientIt != g_rpc_clients.end())
            {
                sidHint = clientIt->second.sid;
            }
        }

        ps2x::iop::RpcAbi selectedAbi = ps2x::iop::RpcAbi::RuntimeDefault;
        {
            ps2x::iop::RpcAbiRequest request{};
            request.boundSid = sidHint;
            request.function = rpcNum;
            request.registers = {
                sendSizeRegisters,
                receiveBufferRegisters,
                receiveSizeRegisters,
                endFunctionRegisters,
                endParameterRegisters,
                registerPackPlausible,
            };
            request.stack = {
                sendSizeStack,
                receiveBufferStack,
                receiveSizeStack,
                endFunctionStack,
                endParameterStack,
                stackPackPlausible,
            };
            selectedAbi = PS2IopTransport::selectRpcAbi(runtime, request);
        }

        bool useRegisterConvention = selectedAbi != ps2x::iop::RpcAbi::Stack;
        if (selectedAbi == ps2x::iop::RpcAbi::RuntimeDefault && !registerPackPlausible && stackPackPlausible)
        {
            const bool registersHaveCallback = endFunctionRegisters != 0u && looksLikeGuestPointer(endFunctionRegisters);
            const bool stackHasCallback = endFunctionStack != 0u && looksLikeGuestPointer(endFunctionStack);
            if (!(registersHaveCallback && !stackHasCallback))
            {
                useRegisterConvention = false;
            }
        }
        else if (selectedAbi == ps2x::iop::RpcAbi::Registers)
        {
            useRegisterConvention = true;
        }

        // ABI-DECISION TRACE ([rpc-abi], gated on PS2X_RPCWATCH).
        // The selection above is a HEURISTIC over argument plausibility, and
        // stackPackPlausible is computed from whatever happens to be on the guest
        // stack. For a disc read the guest passes receiveBuffer = 0 (a read has no
        // reply buffer; data lands at dest via DMA), so looksLikeGuestPointer(0) fails,
        // registerPackPlausible is always false, and the fallback switches to Stack
        // whenever the leftover stack looks plausible -- a run-to-run coin flip on
        // uninitialised memory. Failing runs should show abi=Stack for the read where
        // healthy runs show abi=Registers; if they do not differ the hypothesis is
        // wrong and the bad return comes from somewhere else.
        if (rpcWatchEnabled())
        {
            static const uint32_t s_abiCap = rpcLogCap(40u);
            static std::atomic<uint32_t> s_abiLogs{0u};
            const uint32_t n = s_abiLogs.fetch_add(1u, std::memory_order_relaxed);
            if (s_abiCap == 0u || n < s_abiCap)
            {
                std::cerr << "[rpc-abi] #" << std::dec << n
                          << " client=0x" << std::hex << clientPtr
                          << " fno=0x" << rpcNum
                          << " sidHint=0x" << sidHint
                          << std::dec
                          << " sel=" << static_cast<int>(selectedAbi)
                          << " regPlaus=" << (registerPackPlausible ? 1 : 0)
                          << " stkPlaus=" << (stackPackPlausible ? 1 : 0)
                          << " -> abi=" << (useRegisterConvention ? "Registers" : "Stack")
                          << std::hex
                          << " regRecv=0x" << receiveBufferRegisters
                          << " stkRecv=0x" << receiveBufferStack
                          << std::dec << std::endl;
            }
        }

        const uint32_t sendSize = useRegisterConvention ? sendSizeRegisters : sendSizeStack;
        const uint32_t receiveBuffer = useRegisterConvention ? receiveBufferRegisters : receiveBufferStack;
        const uint32_t receiveSize = useRegisterConvention ? receiveSizeRegisters : receiveSizeStack;
        const uint32_t endFunction = useRegisterConvention ? endFunctionRegisters : endFunctionStack;
        const uint32_t endParameter = useRegisterConvention ? endParameterRegisters : endParameterStack;

        auto *client = reinterpret_cast<t_SifRpcClientData *>(getMemPtr(rdram, clientPtr));
        if (!client)
        {
            SifRpcDebugEvent event = makeRpcDebugEvent("CallRpc", ctx, runtime);
            event.clientPtr = clientPtr;
            event.sid = sidHint;
            event.rpcNum = rpcNum;
            event.mode = mode;
            event.sendBuf = sendBuf;
            event.sendSize = sendSize;
            event.recvBuf = receiveBuffer;
            event.recvSize = receiveSize;
            event.endFunc = endFunction;
            event.endParam = endParameter;
            event.flags = kSifRpcDebugFlagMissingClient | ((mode & kSifRpcModeNowait) ? kSifRpcDebugFlagNowait : 0u);
            event.result = -1;
            pushSifRpcDebugEvent(event);
            setReturnS32(ctx, -1);
            return;
        }

        client->command = rpcNum;
        client->end_function = endFunction;
        client->end_param = endParameter;
        client->hdr.mode = mode;

        // Store the CALLER'S GP in client->cbuf (client+0x18) so the guest's RPC_END
        // handler can restore it before invoking end_function. sceSifCallRpc is stubbed
        // here, so anything the real libsif records in the client struct must be
        // reproduced or the guest reads zero.
        //
        // Evidence (PCSX2 savestate eeMemory.bin, retail boot, disc client 0x00143D50):
        //     +0x18 = 0x001862F0   <- the GP value
        //     +0x1C = 0x001005A0   (end_function, matches ours)
        //     +0x20 = 0x00143C80   (end_param,    matches ours)
        // Ours had +0x18 = 0 while +0x1C/+0x20 matched, and the guest's gp at every
        // sceSifCallRpc is 0x001862F0. The handler func_00115AA0 does:
        //     0x115AFC lw    v0, 0x18(s1)   ; client+0x18
        //     0x115B00 daddu s0, gp, zero   ; save caller gp
        //     0x115B04 daddu gp, v0, zero   ; gp for the callback
        // so with 0 there every completion callback ran with gp = 0. This game would not notice: it is
        // built without a small data area and reads nothing through gp. The console does it, so we do.
        //
        // Only fill it when the bind left it empty: a real server-backed bind sets cbuf
        // from the server's own buffer (SifBindRpc: client->cbuf = sd->cbuf) and wins.
        if (client->cbuf == 0u)
        {
            client->cbuf = getRegU32(ctx, 28); // $gp
        }

        uint32_t sid = 0u;
        {
            std::lock_guard<std::mutex> lock(g_rpc_mutex);
            auto &state = g_rpc_clients[clientPtr];
            state.busy = true;
            state.last_rpc = rpcNum;
            sid = state.sid;
            if (sid != 0u)
            {
                const auto serverIt = g_rpc_servers.find(sid);
                if (serverIt != g_rpc_servers.end() &&
                    serverIt->second.sd_ptr != 0u)
                {
                    client->server = serverIt->second.sd_ptr;
                }
            }
        }

        const uint32_t serverPtr = client->server;
        // A record that SifBindRpc made up for a service on the I/O processor only says "bound". It is not a
        // server: never read a buffer or function from it, and never write to it.
        const bool inventedServer = serverPtr - kRpcServerPoolBase < kRpcServerPoolBytes ||
                                    serverPtr - kOldRpcServerPoolBase < kRpcServerPoolBytes;
        auto *server = serverPtr && !inventedServer
                           ? reinterpret_cast<t_SifRpcServerData *>(getMemPtr(rdram, serverPtr))
                           : nullptr;
        if (server)
        {
            server->client = clientPtr;
            server->pkt_addr = client->hdr.pkt_addr;
            server->rpc_number = rpcNum;
            server->size = static_cast<int>(sendSize);
            server->recvbuf = receiveBuffer;
            server->rsize = static_cast<int>(receiveSize);
            server->rmode = ((mode & kSifRpcModeNowait) && endFunction == 0u) ? 0 : 1;
            server->rid = 0;

            if (server->buf != 0u && sendBuf != 0u && sendSize != 0u)
            {
                rpcCopyToRdram(rdram, server->buf, sendBuf, sendSize);
            }
        }

        ps2x::iop::RpcResult iopResult{};
        uint32_t completionSemaphore = static_cast<uint32_t>(client->hdr.sema_id);
        if (completionSemaphore == 0xFFFFFFFFu || completionSemaphore == 0u)
        {
            completionSemaphore = endParameter;
        }

        {
            ps2x::iop::RpcRequest request{};
            request.clientAddress = clientPtr;
            request.serverAddress = serverPtr;
            request.serverFunction = server ? server->func : 0u;
            request.serverBuffer = server ? server->buf : 0u;
            request.sid = sid;
            request.function = rpcNum;
            request.mode = mode;
            request.send = {sendBuf, sendSize};
            request.receive = {receiveBuffer, receiveSize};
            request.endFunction = endFunction;
            request.endParameter = endParameter;

            iopResult = PS2IopTransport::handleRpc(runtime, rdram, ctx, request);

            // An RPC that no IOP service claims writes NO reply, so the guest reads
            // stale memory and usually spins. Nothing logged this, which made a missing
            // service indistinguishable from a working one. Report each distinct
            // (sid, fno) once; not gated behind PS2X_RPCWATCH because it is bounded and
            // always diagnostic.
            if (!iopResult.handled)
            {
                static std::mutex s_unhandledMutex;
                static std::set<uint64_t> s_unhandled;
                const uint64_t key = (static_cast<uint64_t>(sid) << 32) | rpcNum;
                bool first = false;
                {
                    std::lock_guard<std::mutex> lock(s_unhandledMutex);
                    first = s_unhandled.insert(key).second && s_unhandled.size() <= 64u;
                }
                if (first)
                {
                    std::cerr << "[rpc-unhandled] sid=0x" << std::hex << sid
                              << " fn=0x" << rpcNum
                              << " send=0x" << sendBuf << "/" << std::dec << sendSize
                              << " recv=0x" << std::hex << receiveBuffer
                              << "/" << std::dec << receiveSize << std::endl;
                }
            }

            if (iopResult.signalNowaitCompletion &&
                (mode & kSifRpcModeNowait) != 0u)
            {
                (void)signalRpcCompletionSema(runtime, completionSemaphore);
            }
            if (iopResult.signalCompletion)
            {
                (void)signalRpcCompletionSema(runtime, completionSemaphore);
            }
        }

        uint32_t guestFunction = iopResult.guestFunction;
        uint32_t guestA0 = iopResult.guestArguments[0];
        uint32_t guestA1 = iopResult.guestArguments[1];
        uint32_t guestA2 = iopResult.guestArguments[2];
        uint32_t guestA3 = iopResult.guestArguments[3];
        uint32_t guestDefaultResult = iopResult.guestDefaultResultAddress;
        if (guestFunction == 0u && server && server->func != 0u &&
            iopResult.serverDispatchPolicy != ps2x::iop::ServerDispatchPolicy::Suppress)
        {
            guestFunction = server->func;
            guestA0 = rpcNum;
            guestA1 = server->buf;
            guestA2 = sendSize;
            guestDefaultResult = server->buf != 0u ? server->buf : receiveBuffer;
        }
        const bool serverDispatched = guestFunction != 0u && runtime->hasFunction(guestFunction);

        auto finishCall = [=](const R5900Context *guestResult, R5900Context &parent)
        {
            bool handled = iopResult.handled;
            uint32_t resultPointer = iopResult.resultAddress;
            bool copiedFallback = false;
            bool zeroedFallback = false;
            if (guestResult)
            {
                handled = true;
                resultPointer = getRegU32(guestResult, 2);
                if (resultPointer == 0u)
                {
                    resultPointer = guestDefaultResult;
                }
            }

            if (receiveBuffer != 0u && receiveSize != 0u)
            {
                if (handled && resultPointer != 0u && resultPointer != receiveBuffer)
                {
                    rpcCopyToRdram(rdram, receiveBuffer, resultPointer, receiveSize);
                }
                else if (!handled && sendBuf != 0u && sendSize != 0u && sendBuf != receiveBuffer)
                {
                    rpcCopyToRdram(rdram, receiveBuffer, sendBuf, std::min(sendSize, receiveSize));
                    copiedFallback = true;
                }
                else if (!handled)
                {
                    rpcZeroRdram(rdram, receiveBuffer, receiveSize);
                    zeroedFallback = true;
                }
            }

            auto completeClient = [=](R5900Context &base, bool callbackCompleted)
            {
                {
                    std::lock_guard<std::mutex> lock(g_rpc_mutex);
                    g_rpc_clients[clientPtr].busy = false;
                }
                SifRpcDebugEvent event = makeRpcDebugEvent("CallRpc", &base, runtime);
                event.clientPtr = clientPtr;
                event.serverPtr = serverPtr;
                event.sid = sid;
                event.rpcNum = rpcNum;
                event.mode = mode;
                event.sendBuf = sendBuf;
                event.sendSize = sendSize;
                event.recvBuf = receiveBuffer;
                event.recvSize = receiveSize;
                event.resultPtr = resultPointer;
                event.endFunc = endFunction;
                event.endParam = endParameter;
                event.semaId = completionSemaphore;
                event.flags =
                    ((mode & kSifRpcModeNowait) ? kSifRpcDebugFlagNowait : 0u) |
                    (iopResult.handled ? kSifRpcDebugFlagHandledByHle : 0u) |
                    (callbackCompleted ? kSifRpcDebugFlagCallback : 0u) |
                    (serverDispatched ? kSifRpcDebugFlagServerDispatch : 0u) |
                    (!handled ? kSifRpcDebugFlagUnhandled : 0u) |
                    (copiedFallback ? kSifRpcDebugFlagFallbackCopy : 0u) |
                    (zeroedFallback ? kSifRpcDebugFlagFallbackZero : 0u);
                fillRpcDebugPreview(rdram, sendBuf, sendSize, event.sendPreview, event.sendPreviewSize);
                fillRpcDebugPreview(rdram, receiveBuffer, receiveSize, event.recvPreview, event.recvPreviewSize);
                event.result = 0;
#if PS2X_ENABLE_IOP_RPC_TRACE
                if ((event.flags & kSifRpcDebugFlagUnhandled) != 0u)
                {
                    logUnhandledRpcTrace(event);
                }
#endif
                pushSifRpcDebugEvent(event);
            };

            setReturnS32(&parent, 0);

            // ---------------------------------------------------------------------
            // RESTORED: synthesise the SIF_CMD_RPC_END (0x80000008) reply the IOP
            // would have DMAd back, and hand it to the game's own registered SIF cmd
            // handler. See acquireRpcEndPacket() above for the packet layout and for
            // why the boot hangs at 0x1379a0 without this.
            //
            // The guest handler performs the COMPLETE completion protocol itself --
            // Radiata's (0x115AA0) invokes client->end_function(client->end_param) and
            // then iSignalSema(client->hdr.sema_id) -- so once it is dispatched the
            // runtime must NOT invoke endFunction again. Double delivery is not merely
            // redundant, it is destructive: libcdvd's end callback funnels into
            // _sceCd_cd_callback (00100390), which does [0x142BE4] = [0x142BE0] and clears [0x142BE0]
            // on the way out, so a second run writes [0x142BE4] = 0 and the callback
            // thread reads a zero command id and skips the user callback -- the read
            // completion is destroyed and the disc worker waits forever.
            //
            // That exclusion is STRUCTURAL here, not a flag: invokeCurrent() is
            // [[noreturn]] (it transfers to the EE dispatcher), so the endFunction path
            // below is unreachable once the handler is dispatched. Do not "simplify"
            // this into a fallthrough with a bool.
            //
            // Gated on iopResult.handled -- the pre-merge condition. An unhandled RPC
            // has no reply to announce, and a guest-server dispatch answers in-band.
            if (iopResult.handled && runtime)
            {
                const uint32_t endHandler = ps2_stubs::lookupSifCmdHandler(0x80000008u);
                const bool endHandlerKnown = endHandler != 0u && runtime->hasFunction(endHandler);

                if (rpcWatchEnabled())
                {
                    static const uint32_t s_endCap = rpcLogCap(6u);
                    static std::atomic<uint32_t> s_endLogs{0u};
                    const uint32_t n = s_endLogs.fetch_add(1u, std::memory_order_relaxed);
                    if (s_endCap == 0u || n < s_endCap)
                    {
                        std::cerr << "[rpc-end] handler=0x" << std::hex << endHandler
                                  << " registered=" << std::dec << (endHandler != 0u)
                                  << " known=" << (endHandlerKnown ? 1 : 0)
                                  << " client=0x" << std::hex << clientPtr << std::dec
                                  << std::endl;
                    }
                }

                const uint32_t rendPacket = endHandlerKnown ? acquireRpcEndPacket(runtime) : 0u;
                if (rendPacket != 0u)
                {
                    // Snapshot of the two client fields the guest's RPC_END handler
                    // reads. func_00115AA0 does:
                    //     lw s1, 0x1C(s2)    ; client, from packet+0x1C
                    //     lw v0, 0x1C(s1)    ; client->end_function
                    //     beql v0, zero, +   ; ZERO -> skip the callback ENTIRELY
                    //     lw v0, 0x18(s1)    ; gp for the callback
                    // so an end_function that is zero at delivery means the completion
                    // is silently dropped.
                    if (rpcWatchEnabled())
                    {
                        static const uint32_t s_cliCap = rpcLogCap(24u);
                        static std::atomic<uint32_t> s_cliLogs{0u};
                        const uint32_t n = s_cliLogs.fetch_add(1u, std::memory_order_relaxed);
                        if (s_cliCap == 0u || n < s_cliCap)
                        {
                            std::cerr << "[dvd-cli] DISPATCH #" << std::dec << n
                                      << " client=0x" << std::hex << clientPtr
                                      << " +0x18=0x" << rpcReadGuestU32(rdram, clientPtr + 0x18u)
                                      << " +0x1C(end_function)=0x" << rpcReadGuestU32(rdram, clientPtr + 0x1Cu)
                                      << " +0x20(end_param)=0x" << rpcReadGuestU32(rdram, clientPtr + 0x20u)
                                      << " argEndFunc=0x" << endFunction
                                      << std::dec << std::endl;
                        }
                    }

                    rpcWriteGuestU32(rdram, rendPacket + 0x00u, 0x0000000Cu);   // psize
                    rpcWriteGuestU32(rdram, rendPacket + 0x04u, 0u);            // dest
                    rpcWriteGuestU32(rdram, rendPacket + 0x08u, 0x80000008u);   // cid = RPC_END
                    rpcWriteGuestU32(rdram, rendPacket + 0x0Cu, 0u);            // opt
                    rpcWriteGuestU32(rdram, rendPacket + 0x10u, 0u);            // rec_id
                    rpcWriteGuestU32(rdram, rendPacket + 0x14u, rendPacket);    // pkt_addr
                    rpcWriteGuestU32(rdram, rendPacket + 0x18u, 0u);            // rpc_id
                    rpcWriteGuestU32(rdram, rendPacket + 0x1Cu, clientPtr);     // client
                    rpcWriteGuestU32(rdram, rendPacket + 0x20u, 0x8000000Au);   // original cid: CALL
                    rpcWriteGuestU32(rdram, rendPacket + 0x24u, 0u);            // server
                    rpcWriteGuestU32(rdram, rendPacket + 0x28u, receiveBuffer); // buff
                    rpcWriteGuestU32(rdram, rendPacket + 0x2Cu, 0u);            // cbuff

                    // LATENCY MODEL DROPPED. The pre-merge code could defer this whole
                    // completion by ps2x::iop::RpcResult::completionDelayTicks through
                    // ps2_syscalls::queueDeferredRpcCompletion(). Neither survives
                    // upstream (RpcResult has no such field -- see
                    // ps2xIOP/include/ps2x/iop/iop_types.h, and the queue helper is
                    // gone), so the reply is delivered IMMEDIATELY. Completion
                    // correctness is what unblocks the boot; the modelled disc latency
                    // is not, and an immediate reply is strictly safer than none.
                    GuestInvocation rendInvocation{};
                    rendInvocation.kind = GuestInvocationKind::RpcCallback;
                    rendInvocation.context = parent;
                    rendInvocation.context.pc = endHandler;
                    SET_GPR_U32(&rendInvocation.context, 4, rendPacket);
                    SET_GPR_U32(&rendInvocation.context, 29, runtime->eeScheduler().invocationStackTop());
                    SET_GPR_U32(&rendInvocation.context, 31, 0u);
                    rendInvocation.onComplete = [completeClient, endFunction](const R5900Context &, R5900Context &base)
                    {
                        completeClient(base, endFunction != 0u);
                    };
                    runtime->eeScheduler().invokeCurrent(std::move(rendInvocation)); // [[noreturn]]
                }
            }

            if (endFunction == 0u || iopResult.callbackPolicy == ps2x::iop::CallbackPolicy::Suppress)
            {
                completeClient(parent, endFunction != 0u);
                return;
            }

            // Radiata gate probe ([rpc-endfunc], gated on PS2X_RPCWATCH). The libcdvd
            // end callback (0x1005A0) ends in _sceCd_cd_callback (00100390), which only wakes the
            // callback thread when BOTH [0x142B94] (libcdvd callback-thread-init flag)
            // and [0x17E480] (user callback registered via sceCdCallback) are non-zero;
            // otherwise the completion is silently dropped and the disc worker waits on
            // sema obj+0x38 forever. Logged at the exact moment we deliver, so a dropped
            // completion is attributable.
            if (rpcWatchEnabled())
            {
                static const uint32_t s_gateCap = rpcLogCap(32u);
                static std::atomic<uint32_t> s_gateLogs{0u};
                const uint32_t gi = s_gateLogs.fetch_add(1u, std::memory_order_relaxed);
                if (s_gateCap == 0u || gi < s_gateCap)
                {
                    std::cerr << "[rpc-endfunc] #" << std::dec << gi
                              << " tid=" << (runtime ? runtime->eeScheduler().currentThreadId() : 0)
                              << " endFunc=0x" << std::hex << endFunction
                              << " cbReg[0x17E480]=0x" << rpcReadGuestU32(rdram, 0x17E480u)
                              << " thrInit[0x142B94]=0x" << rpcReadGuestU32(rdram, 0x142B94u)
                              << " cbBusy[0x142BB4]=0x" << rpcReadGuestU32(rdram, 0x142BB4u)
                              << std::dec << std::endl;
                }
            }

            uint32_t callbackFunction = endFunction;
            if (!runtime->hasFunction(callbackFunction) && callbackFunction >= 0x10000u &&
                runtime->hasFunction(callbackFunction - 0x10000u))
            {
                callbackFunction -= 0x10000u;
            }
            if (!runtime->hasFunction(callbackFunction))
            {
                const bool signaled = signalRpcCompletionSema(runtime, completionSemaphore);
                // Not gated: an end callback we cannot resolve is a completion the
                // guest will never see, and the fallback sema signal may not be enough.
                static uint32_t unresolvedCallbackWarnings = 0u;
                if (unresolvedCallbackWarnings < 32u)
                {
                    ++unresolvedCallbackWarnings;
                    std::cerr << "[SifCallRpc] unresolved end callback endFunc=0x"
                              << std::hex << endFunction
                              << " semaId=0x" << completionSemaphore
                              << " fallbackSignal=" << std::dec << (signaled ? 1 : 0)
                              << std::endl;
                }
                completeClient(parent, false);
                return;
            }

            GuestInvocation callback{};
            callback.kind = GuestInvocationKind::RpcCallback;
            callback.context = parent;
            callback.context.pc = callbackFunction;
            SET_GPR_U32(&callback.context, 4, endParameter);
            SET_GPR_U32(&callback.context, 29, runtime->eeScheduler().invocationStackTop());
            SET_GPR_U32(&callback.context, 31, 0u);
            callback.onComplete = [completeClient](const R5900Context &, R5900Context &base)
            {
                completeClient(base, true);
            };
            runtime->eeScheduler().invokeCurrent(std::move(callback));
        };

        if (serverDispatched)
        {
            GuestInvocation invocation{};
            invocation.kind = GuestInvocationKind::RpcCallback;
            invocation.context = *ctx;
            invocation.context.pc = guestFunction;
            SET_GPR_U32(&invocation.context, 4, guestA0);
            SET_GPR_U32(&invocation.context, 5, guestA1);
            SET_GPR_U32(&invocation.context, 6, guestA2);
            SET_GPR_U32(&invocation.context, 7, guestA3);
            SET_GPR_U32(&invocation.context, 29, runtime->eeScheduler().invocationStackTop());
            SET_GPR_U32(&invocation.context, 31, 0u);
            invocation.onComplete = [finishCall](const R5900Context &completed, R5900Context &parent)
            {
                finishCall(&completed, parent);
            };
            runtime->eeScheduler().invokeCurrent(std::move(invocation));
        }
        finishCall(nullptr, *ctx);
    }

    void SifRegisterRpc(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        uint32_t sdPtr = getRegU32(ctx, 4);
        uint32_t sid = getRegU32(ctx, 5);
        uint32_t func = getRegU32(ctx, 6);
        uint32_t buf = getRegU32(ctx, 7);
        // stack args: cfunc, cbuf, qd...
        uint32_t sp = getRegU32(ctx, 29);
        uint32_t cfunc = 0;
        uint32_t cbuf = 0;
        uint32_t qd = 0;
        readStackU32(rdram, sp, 0x10, cfunc);
        readStackU32(rdram, sp, 0x14, cbuf);
        readStackU32(rdram, sp, 0x18, qd);

        t_SifRpcServerData *sd = reinterpret_cast<t_SifRpcServerData *>(getMemPtr(rdram, sdPtr));
        if (!sd)
        {
            SifRpcDebugEvent event = makeRpcDebugEvent("RegisterRpc", ctx, runtime);
            event.serverPtr = sdPtr;
            event.sid = sid;
            event.sendBuf = buf;
            event.recvBuf = cbuf;
            event.resultPtr = qd;
            event.endFunc = cfunc;
            event.flags = kSifRpcDebugFlagMissingClient;
            event.result = -1;
            pushSifRpcDebugEvent(event);
            setReturnS32(ctx, -1);
            return;
        }

        sd->sid = static_cast<int>(sid);
        sd->func = func;
        sd->buf = buf;
        sd->size = 0;
        sd->cfunc = cfunc;
        sd->cbuf = cbuf;
        sd->size2 = 0;
        sd->client = 0;
        sd->pkt_addr = 0;
        sd->rpc_number = 0;
        sd->recvbuf = 0;
        sd->rsize = 0;
        sd->rmode = 0;
        sd->rid = 0;
        sd->base = qd;
        sd->link = 0;
        sd->next = 0;

        {
            std::lock_guard<std::mutex> lock(g_rpc_mutex);

            if (qd)
            {
                t_SifRpcDataQueue *queue = reinterpret_cast<t_SifRpcDataQueue *>(getMemPtr(rdram, qd));
                if (queue)
                {
                    if (!queue->link)
                    {
                        queue->link = sdPtr;
                    }
                    else
                    {
                        uint32_t curPtr = queue->link;
                        for (int guard = 0; guard < 1024 && curPtr; ++guard)
                        {
                            t_SifRpcServerData *cur = reinterpret_cast<t_SifRpcServerData *>(getMemPtr(rdram, curPtr));
                            if (!cur)
                                break;
                            if (!cur->link)
                            {
                                cur->link = sdPtr;
                                break;
                            }
                            if (cur->link == sdPtr)
                                break;
                            curPtr = cur->link;
                        }
                    }
                }
            }

            g_rpc_servers[sid] = {sid, sdPtr};
            for (auto &entry : g_rpc_clients)
            {
                if (entry.second.sid == sid)
                {
                    t_SifRpcClientData *cd = reinterpret_cast<t_SifRpcClientData *>(getMemPtr(rdram, entry.first));
                    if (cd)
                    {
                        cd->server = sdPtr;
                        cd->buf = sd->buf;
                        cd->cbuf = sd->cbuf;
                    }
                }
            }
        }

        RUNTIME_LOG("[SifRegisterRpc] sid=0x" << std::hex << sid << " sd=0x" << sdPtr << std::dec);
        SifRpcDebugEvent event = makeRpcDebugEvent("RegisterRpc", ctx, runtime);
        event.serverPtr = sdPtr;
        event.sid = sid;
        event.sendBuf = buf;
        event.recvBuf = cbuf;
        event.resultPtr = qd;
        event.endFunc = cfunc;
        event.result = 0;
        pushSifRpcDebugEvent(event);
        setReturnS32(ctx, 0);
    }

    void SifCheckStatRpc(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        uint32_t clientPtr = getRegU32(ctx, 4);
        std::lock_guard<std::mutex> lock(g_rpc_mutex);
        auto it = g_rpc_clients.find(clientPtr);
        if (it == g_rpc_clients.end())
        {
            setReturnS32(ctx, 0);
            return;
        }
        setReturnS32(ctx, it->second.busy ? 1 : 0);
    }

    void SifSetRpcQueue(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        uint32_t qdPtr = getRegU32(ctx, 4);
        int threadId = static_cast<int>(getRegU32(ctx, 5));

        t_SifRpcDataQueue *qd = reinterpret_cast<t_SifRpcDataQueue *>(getMemPtr(rdram, qdPtr));
        if (!qd)
        {
            setReturnS32(ctx, -1);
            return;
        }

        qd->thread_id = threadId;
        qd->active = 0;
        qd->link = 0;
        qd->start = 0;
        qd->end = 0;
        qd->next = 0;

        {
            std::lock_guard<std::mutex> lock(g_rpc_mutex);
            if (!g_rpc_active_queue)
            {
                g_rpc_active_queue = qdPtr;
            }
            else
            {
                uint32_t curPtr = g_rpc_active_queue;
                for (int guard = 0; guard < 1024 && curPtr; ++guard)
                {
                    if (curPtr == qdPtr)
                        break;
                    t_SifRpcDataQueue *cur = reinterpret_cast<t_SifRpcDataQueue *>(getMemPtr(rdram, curPtr));
                    if (!cur)
                        break;
                    if (!cur->next)
                    {
                        cur->next = qdPtr;
                        break;
                    }
                    curPtr = cur->next;
                }
            }
        }

        setReturnS32(ctx, 0);
    }

    void SifRemoveRpcQueue(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        uint32_t qdPtr = getRegU32(ctx, 4);
        if (!qdPtr)
        {
            setReturnU32(ctx, 0);
            return;
        }

        std::lock_guard<std::mutex> lock(g_rpc_mutex);
        if (!g_rpc_active_queue)
        {
            setReturnU32(ctx, 0);
            return;
        }

        if (g_rpc_active_queue == qdPtr)
        {
            t_SifRpcDataQueue *qd = reinterpret_cast<t_SifRpcDataQueue *>(getMemPtr(rdram, qdPtr));
            g_rpc_active_queue = qd ? qd->next : 0;
            setReturnU32(ctx, qdPtr);
            return;
        }

        uint32_t curPtr = g_rpc_active_queue;
        for (int guard = 0; guard < 1024 && curPtr; ++guard)
        {
            t_SifRpcDataQueue *cur = reinterpret_cast<t_SifRpcDataQueue *>(getMemPtr(rdram, curPtr));
            if (!cur)
                break;
            if (cur->next == qdPtr)
            {
                t_SifRpcDataQueue *rem = reinterpret_cast<t_SifRpcDataQueue *>(getMemPtr(rdram, qdPtr));
                cur->next = rem ? rem->next : 0;
                setReturnU32(ctx, qdPtr);
                return;
            }
            curPtr = cur->next;
        }

        setReturnU32(ctx, 0);
    }

    void SifRemoveRpc(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        uint32_t sdPtr = getRegU32(ctx, 4);
        uint32_t qdPtr = getRegU32(ctx, 5);

        t_SifRpcDataQueue *qd = reinterpret_cast<t_SifRpcDataQueue *>(getMemPtr(rdram, qdPtr));
        if (!qd || !sdPtr)
        {
            setReturnU32(ctx, 0);
            return;
        }

        std::lock_guard<std::mutex> lock(g_rpc_mutex);

        if (qd->link == sdPtr)
        {
            t_SifRpcServerData *sd = reinterpret_cast<t_SifRpcServerData *>(getMemPtr(rdram, sdPtr));
            qd->link = sd ? sd->link : 0;
            if (sd)
                sd->link = 0;
            setReturnU32(ctx, sdPtr);
            return;
        }

        uint32_t curPtr = qd->link;
        for (int guard = 0; guard < 1024 && curPtr; ++guard)
        {
            t_SifRpcServerData *cur = reinterpret_cast<t_SifRpcServerData *>(getMemPtr(rdram, curPtr));
            if (!cur)
                break;
            if (cur->link == sdPtr)
            {
                t_SifRpcServerData *sd = reinterpret_cast<t_SifRpcServerData *>(getMemPtr(rdram, sdPtr));
                cur->link = sd ? sd->link : 0;
                if (sd)
                    sd->link = 0;
                setReturnU32(ctx, sdPtr);
                return;
            }
            curPtr = cur->link;
        }

        setReturnU32(ctx, 0);
    }

    void sceSifCallRpc(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        SifCallRpc(rdram, ctx, runtime);
    }

    void sceSifSendCmd(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        uint32_t cid = getRegU32(ctx, 4);
        uint32_t packetAddr = getRegU32(ctx, 5);
        uint32_t packetSize = getRegU32(ctx, 6);
        uint32_t srcExtra = getRegU32(ctx, 7);

        uint32_t sp = getRegU32(ctx, 29);
        uint32_t destExtra = 0;
        uint32_t sizeExtra = 0;
        readStackU32(rdram, sp, 0x10, destExtra);
        readStackU32(rdram, sp, 0x14, sizeExtra);

        if (sizeExtra > 0 && srcExtra && destExtra)
        {
            rpcCopyToRdram(rdram, destExtra, srcExtra, sizeExtra);
        }

        static int logCount = 0;
        if (logCount < 5)
        {
            RUNTIME_LOG("[sceSifSendCmd] cid=0x" << std::hex << cid
                                                 << " packet=0x" << packetAddr
                                                 << " psize=0x" << packetSize
                                                 << " extra=0x" << destExtra << std::dec << std::endl);
            ++logCount;
        }

        // Return non-zero on success.
        setReturnS32(ctx, 1);
    }

    void sceRpcGetPacket(uint8_t *rdram, R5900Context *ctx, PS2Runtime *runtime)
    {
        uint32_t queuePtr = getRegU32(ctx, 4);
        setReturnS32(ctx, static_cast<int32_t>(queuePtr));
    }
}
