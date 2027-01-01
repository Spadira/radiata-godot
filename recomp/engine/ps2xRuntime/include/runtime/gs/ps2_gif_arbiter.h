#ifndef PS2_GIF_ARBITER_H
#define PS2_GIF_ARBITER_H

#include <cstdint>
#include <functional>
#include <vector>

enum class GifPathId : uint8_t
{
    Path1 = 1,
    Path2 = 2,
    Path3 = 3,
};

struct GifArbiterPacket
{
    GifPathId pathId;
    bool path2DirectHl = false;
    bool path3Image = false;
    // 12.1849: provenance is captured HERE, at submit time, because packets are QUEUED in
    // m_queue and drained later. 12.1847 tried to carry it in a thread_local read at drain
    // time; that reported "(stale)" for 260 of 260 packets, because by then the variable holds
    // whatever the LAST submit left -- not this packet's. A queue decouples the write from the
    // read, so per-item data has to travel IN the item. String literals only (never freed).
    const char *src = "(unset)";
    // 12.1852: the EE physical address this packet was read from. Same reason as `src`:
    // captured at submit, because the queue separates submit from drain.
    uint32_t srcPhys = 0xFFFFFFFFu;
    std::vector<uint8_t> data;
};

class GifArbiter
{
public:
    using ProcessPacketFn = std::function<void(const uint8_t *, uint32_t)>;

    GifArbiter() = default;
    explicit GifArbiter(ProcessPacketFn processFn);

    void setProcessPacketFn(ProcessPacketFn fn) { m_processFn = std::move(fn); }

    void submit(GifPathId pathId, const uint8_t *data, uint32_t sizeBytes, bool path2DirectHl = false);

    void drain();
    bool empty() const { return m_queue.empty(); }

private:
    ProcessPacketFn m_processFn;
    std::vector<GifArbiterPacket> m_queue;

    static bool isImagePacket(const uint8_t *data, uint32_t sizeBytes);
    static uint8_t pathPriority(GifPathId id);
};

#endif
