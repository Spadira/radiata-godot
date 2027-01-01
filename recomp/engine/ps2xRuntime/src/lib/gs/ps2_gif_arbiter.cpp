#include "runtime/gs/ps2_gif_arbiter.h"
#include <algorithm>
#include <cstdlib>
#include <cstdio>
#include <cstring>

GifArbiter::GifArbiter(ProcessPacketFn processFn)
    : m_processFn(std::move(processFn))
{
}

bool GifArbiter::isImagePacket(const uint8_t *data, uint32_t sizeBytes)
{
    if (!data || sizeBytes < 16u)
        return false;

    uint64_t tagLo = 0;
    std::memcpy(&tagLo, data, sizeof(tagLo));
    const uint8_t flg = static_cast<uint8_t>((tagLo >> 58) & 0x3u);
    return flg == 2u;
}

#include <atomic>

extern thread_local const char *g_ps2PktSrc;
thread_local uint32_t g_ps2PktSrcPhys = 0xFFFFFFFFu;   // set at submit sites
uint32_t g_ps2PktSrcPhysCur = 0xFFFFFFFFu;             // republished at drain

// §12.1487: which GIF path is currently being processed. 0xFF = none/idle.
// Defined here, declared `extern` in gs_cpu_backend.cpp (see the note in drain()).
std::atomic<uint32_t> g_gifCurrentPath{0xFFu};

// Packet buffers for reuse: fresh memory for each packet costs more than the copy.
static std::vector<std::vector<uint8_t>> s_spare;

void GifArbiter::submit(GifPathId pathId, const uint8_t *data, uint32_t sizeBytes, bool path2DirectHl)
{
    if (!data || sizeBytes < 16 || !m_processFn)
        return;

    GifArbiterPacket pkt;
    pkt.pathId = pathId;
    // 12.1849: snapshot the submitter's tag NOW, while we are still on the submit site.
    pkt.src = (g_ps2PktSrc != nullptr) ? g_ps2PktSrc : "(unset)";
    pkt.srcPhys = g_ps2PktSrcPhys;

    // §12.1489: HOW MANY PACKETS DOES EACH PATH ACTUALLY SUBMIT?
    // §12.1488 established PATH1 delivers 2,420 of 2,982 triangles and then stops, while XGKICK
    // reaches ~54,400. This counts arbiter submissions per path, so the loss is localised:
    //   PATH1 submits ~= 54,400  -> packets reach the arbiter; they stop CONTAINING triangles
    //   PATH1 submits ~= 2,420   -> most kicks never submit at all; the loss is BEFORE the arbiter
    // Gated by PS2X_VUTRACE (shared with [mscal]/[xgkick]) so all four counters land in one log
    // and interleave by line (rule cmxvii). Printed often enough to be READ (rule cmxiii).
    {
        static const bool s_vt = []() {
            const char *e = std::getenv("PS2X_VUTRACE");
            return e != nullptr && e[0] != '\0' && e[0] != '0';
        }();
        if (s_vt)
        {
            static std::atomic<uint64_t> s_perPath[4];
            const uint32_t pi = static_cast<uint32_t>(pathId) & 3u;
            const uint64_t pk = s_perPath[pi].fetch_add(1ull, std::memory_order_relaxed) + 1ull;
            if (pk <= 3ull || (pk % 500ull) == 0ull)
                std::fprintf(stderr, "[gifsub] path%u #%llu size=%u\n",
                             (unsigned)pathId, (unsigned long long)pk, sizeBytes);
        }
    }
    pkt.path2DirectHl = (pathId == GifPathId::Path2) && path2DirectHl;
    pkt.path3Image = (pathId == GifPathId::Path3) && isImagePacket(data, sizeBytes);
    if (!s_spare.empty()) { pkt.data = std::move(s_spare.back()); s_spare.pop_back(); }
    pkt.data.assign(data, data + sizeBytes);
    m_queue.push_back(std::move(pkt));
}

void GifArbiter::drain()
{
    if (!m_processFn)
        return;

    // ===== PLAN 12.2171: A/B THE PATH SORT. =====
    // This sorts the ENTIRE accumulated queue by path before processing any of it. PATH3 submits with
    // drainImmediately=false (ps2_memory.cpp:2396/2426/2485) while PATH1 (ps2_vu1_core.cpp:1582) and
    // PATH2 (ps2_vif1_interpreter.cpp:824) drain immediately -- so every PATH1/PATH2 packet drains a
    // MIXED queue and is sorted ahead of PATH3 packets already sitting in it. GS state (FRAME, TEST,
    // TEX0, ALPHA, FBA) is latched by packets, so this reorders STATE, not just draws: a draw can
    // execute against a FRAME/TEST the guest set in a different packet on a different path.
    // gs_cpu_backend.cpp:40-43 has carried this note since 12.1846 and it has never been tested.
    // PS2X_GIFNOSORT=1 drains in submission order instead.
    static const bool s_noSort = [] {
        const char *e = std::getenv("PS2X_GIFNOSORT");
        const bool v = (e != nullptr && e[0] != '0');
        std::fprintf(stderr, "[gifsort] REGISTERED noSort=%d (PS2X_GIFNOSORT)%c", v ? 1 : 0, 10);
        std::fflush(stderr);
        return v;
    }();
    // 12.3131: census before optimising -- drain() sorts the WHOLE queue on EVERY call and
    // PATH1/PATH2 submit with drainImmediately=true, so the same packets can be re-sorted
    // many times. Count the calls, the packets they sort, and how many were already ordered.
    {
        static const bool s_cen = [] { const char *e = std::getenv("PS2X_GIFCENSUS");
                                       return e != nullptr && e[0] != '0'; }();
        if (s_cen)
        {
            static unsigned long long calls = 0ull, pkts = 0ull, empty = 0ull,
                                      single = 0ull, sorted = 0ull, maxq = 0ull;
            ++calls; pkts += m_queue.size();
            if (m_queue.empty()) ++empty;
            else if (m_queue.size() == 1u) ++single;
            if (m_queue.size() > maxq) maxq = m_queue.size();
            bool ordered = true;
            for (size_t k = 1; k < m_queue.size() && ordered; ++k)
                if (pathPriority(m_queue[k].pathId) < pathPriority(m_queue[k - 1].pathId))
                    ordered = false;
            if (ordered) ++sorted;
            if ((calls % 20000ull) == 0ull)
            {
                std::fprintf(stderr,
                    "%c[gifcen] drain calls=%llu packets sorted=%llu (mean %.2f/call, max %llu)"
                    " | empty=%llu (%.1f%%) single=%llu (%.1f%%) ALREADY-ORDERED=%llu (%.1f%%)%c",
                    10, calls, pkts, (double)pkts / (double)calls, maxq,
                    empty, 100.0 * (double)empty / (double)calls,
                    single, 100.0 * (double)single / (double)calls,
                    sorted, 100.0 * (double)sorted / (double)calls, 10);
                std::fflush(stderr);
            }
        }
    }
    if (!s_noSort)
    std::stable_sort(m_queue.begin(), m_queue.end(),
                     [](const GifArbiterPacket &a, const GifArbiterPacket &b)
                     {
                         // DIRECTHL cannot preempt PATH3 IMAGE transfers.
                         if (a.path2DirectHl != b.path2DirectHl || a.path3Image != b.path3Image)
                         {
                             if (a.path3Image && b.path2DirectHl)
                                 return true;
                             if (a.path2DirectHl && b.path3Image)
                                 return false;
                         }
                         return pathPriority(a.pathId) < pathPriority(b.pathId);
                     });

    for (size_t i = 0; i < m_queue.size(); ++i)
    {
        auto &pkt = m_queue[i];
        if (!pkt.data.empty())
        {
            // §12.1487: publish the GIF PATH for the duration of this packet's processing so
            // GSCpuBackend::Submit can attribute each primitive to PATH1 (VU1/XGKICK), PATH2
            // (DIRECT/DIRECTHL) or PATH3 (direct DMA). §12.1486 left one question: sprites keep
            // flowing while triangles stop -- if both share PATH1 the defect is prim-type
            // specific; if the sprites are PATH3 then PATH1 output is lost wholesale.
            // Deliberately a .cpp-local global with an `extern` at the consumer rather than a
            // header field: editing a header under include/ forces a ~9,000-TU rebuild.
            // 12.1847: a thread_local tag that is only SET, never cleared, reports the last value any
            // path happened to write -- 12.1846 caught Path2 packets carrying a stale "rdram" from a
            // Path3 submit. Clearing here makes an untagged path visible as "(stale)" instead of
            // silently borrowing another one's identity.
            g_ps2PktSrc = pkt.src;
        g_ps2PktSrcPhysCur = pkt.srcPhys;
            g_gifCurrentPath = static_cast<uint32_t>(pkt.pathId);
            m_processFn(pkt.data.data(), static_cast<uint32_t>(pkt.data.size()));
            g_gifCurrentPath = 0xFFu;
        }
    }
    for (GifArbiterPacket &pkt : m_queue)
        if (s_spare.size() < 64u) s_spare.push_back(std::move(pkt.data));
    m_queue.clear();
}

uint8_t GifArbiter::pathPriority(GifPathId id)
{
    return static_cast<uint8_t>(id);
}
