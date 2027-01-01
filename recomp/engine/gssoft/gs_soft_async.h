// The renderer on its own thread: the game thread copies GIF packets into a queue and goes on. Registers that talk to the EE
// (SIGNAL, FINISH, LABEL) are found by the caller's thread while it queues, so the game sees them at once and always in the same place.
// With scale 2 (or 4) there are 4 (16) renderers, each with its own thread and the same queue; see GsSoft::setShift. The first one works
// in the game's graphics memory and is the only one the game ever reads from.
#pragma once
#include "gs_gpu.h"
#include "gs_soft.h"
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstdio>
#include <cstring>
#include <deque>
#include <functional>
#include <mutex>
#include <thread>
#include <vector>

// Who runs where: packet, writeReg, present and scan on the game's thread; run and everything in GsSoft on a thread per renderer.
class GsSoftAsync
{
public:
    using Done = std::function<void(const GsSoft::Stats &, std::vector<uint32_t> &, int, int)>;
    explicit GsSoftAsync(uint32_t *memory, int scale = 1, bool progressive = false, int threads = 0, std::unique_ptr<GsGpu> gpu = nullptr) : m_scale(scale < 1 ? 1 : scale > 4 ? 4 : scale)
    {
        m_finer = progressive; if (!progressive) m_scale = 1;                          // only for comparing with the console's memory (gsreplay)
        if (gpu) { m_scale = 1; threads = 1; m_shownScale = gpu->scale(); }                    // one renderer; the card makes all the pictures
        const int n = m_scale * m_scale; if (threads <= 0 && n > 1) threads = std::max(1, std::min(6, (int)std::thread::hardware_concurrency() / (n + 2)));
        for (int i = 0; i < n; ++i)
        {
            m_lanes.emplace_back(new Lane(threads, i ? nullptr : memory)); GsSoft &g = m_lanes.back()->soft;
            g.progressive = progressive; g.setShift(i % m_scale * 16 / m_scale, i / m_scale * 16 / m_scale, i != 0);
        }
        if (gpu) m_lanes[0]->soft.setGpu(std::move(gpu));
        if (n > 1) copyToHelpers();
        for (int i = 0; i < n; ++i) m_lanes[i]->thread = std::thread([this, i] { run(i); });
    }
    ~GsSoftAsync() { submit(); { std::lock_guard<std::mutex> l(m_mutex); m_quit = true; } for (auto &k : m_lanes) k->work.notify_one(); for (auto &k : m_lanes) k->thread.join(); }

    std::function<void(uint32_t, uint64_t)> onHostRegister;     // on the caller's thread

    // The queue holds pieces of bytes: kind, size, data. 0 packet, 1 register, 2 clear, 3 leave out the next picture.
    void packet(const uint8_t *data, uint32_t size) { scan(data, size); put(0u, data, size); }     // in this order: skipNext has to arrive before the picture it is about
    void writeReg(uint32_t reg, uint64_t value) { const uint64_t v[2] = {reg, value}; put(1u, v, 16u); }
    void clear(int context, uint32_t rgba) { const uint32_t v[4] = {(uint32_t)context, rgba, 0u, 0u}; put(2u, v, 16u); }
    // 1: every picture is drawn; N: one of N. Without `progressive` GsSoft draws them all, and would draw a scene without its vertices.
    void setLoading(int every) { m_every = m_finer ? every : 1; }
    // The picture being built will not be drawn: what is calculated for its scene is for nothing (VU1). Side pictures, like shadows, are still made.
    bool resting() const { return m_skip && m_frame == m_scene; }
    // Asked once a round, before the game sends anything of the next picture: will nobody see it? Then it is not even built (player_view.cpp). target() goes by the same answers, in the same order.
    bool nextUnseen()
    {
        if (m_every <= 1) { m_plans.clear(); return false; }
        const bool unseen = ++m_pictures % (uint32_t)m_every != 0u; m_plans.push_back(unseen); if (m_plans.size() > 3u) m_plans.erase(m_plans.begin(), m_plans.end() - 1); return unseen;
    }
    // The picture is made when its turn comes; done runs on a renderer's thread. At most two pictures wait.
    void present(const GsSoftDisplay &d, Done done)
    {
        ++gsPresents;                                           // for recordings of the pilot in player_light.cpp
        { const uint32_t f = (uint32_t)d.dispfb2 & 0x1FFu; bool known = false; for (uint32_t x : m_shown) known |= x == f; if (!known) m_shown[m_shows++ & 3u] = f; }
        // Only a picture that was really drawn is shown, so what is seen moves on evenly. When nothing is drawn that way (a film), one of N.
        if (m_every > 1) { ++m_unshown; if (m_fresh == 0u && m_unshown < 2u * (uint32_t)m_every) return; }
        m_fresh = 0u; m_unshown = 0u;
        submit(); auto b = std::make_shared<Batch>(); b->display = d; b->done = std::move(done); b->parts.resize(m_lanes.size());
        { std::unique_lock<std::mutex> l(m_mutex); m_idle.wait(l, [this] { return m_presents < 2; }); ++m_presents; push(std::move(b)); }
        for (auto &k : m_lanes) k->work.notify_one();
    }
    // Dear: the game waits. Needed when it reads picture memory back, and for a saved state.
    GsSoft &sync()                                              // everything queued is drawn; the renderer may be used directly
    { submit(); std::unique_lock<std::mutex> l(m_mutex); m_idle.wait(l, [this] { for (auto &k : m_lanes) if (!k->queue.empty() || k->busy) return false; return true; }); return m_lanes[0]->soft; }
    void restart() { m_lanes[0]->soft.tagState(m_loops, m_flg, m_nreg, m_regIndex, m_regs); if (m_lanes.size() > 1) copyToHelpers(); }      // after a state was loaded
    bool gpuLost() const { return m_gpuLost; }
    int scale() const { const int s = m_shownScale; return s ? s : m_scale; }

private:
    struct Batch { std::vector<uint8_t> bytes; GsSoftDisplay display{}; Done done; std::vector<std::vector<uint32_t>> parts; int w = 0, h = 0; bool whole = false; GsSoft::Stats stats{}; std::atomic<int> left{0}; };
    struct Lane { GsSoft soft; std::deque<std::shared_ptr<Batch>> queue; std::condition_variable work; bool busy = false; std::thread thread; Lane(int threads, uint32_t *memory) : soft(threads, memory) {} };
    static constexpr size_t kBatch = 32u << 10, kWaiting = 512u;    // send after so many bytes; so many batches may wait

    void copyToHelpers()                                        // nothing may be queued
    {
        std::vector<uint8_t> all; m_lanes[0]->soft.state([&](void *p, size_t n) { const size_t at = all.size(); all.resize(at + n); std::memcpy(&all[at], p, n); });
        for (size_t i = 1; i < m_lanes.size(); ++i) { size_t at = 0; m_lanes[i]->soft.state([&](void *p, size_t n) { std::memcpy(p, &all[at], n); at += n; }); }
    }
    void push(std::shared_ptr<Batch> b) { b->left = (int)m_lanes.size(); for (auto &k : m_lanes) k->queue.push_back(b); }      // m_mutex held
    void put(uint32_t kind, const void *data, uint32_t size)
    {
        if (m_now.capacity() < kBatch * 2u) m_now.reserve(kBatch * 3u); const uint32_t head[2] = {kind, size}; const auto add = [this](const void *p, size_t n) { m_now.insert(m_now.end(), (const uint8_t *)p, (const uint8_t *)p + n); }; add(head, 8u); add(data, size);
        if (m_now.size() >= kBatch) submit();
    }
    void submit()
    {
        if (m_now.empty()) return;
        {
            std::unique_lock<std::mutex> l(m_mutex); m_idle.wait(l, [this] { for (auto &k : m_lanes) if (k->queue.size() >= kWaiting) return false; return true; });
            auto b = std::make_shared<Batch>(); b->bytes = std::move(m_now); push(std::move(b)); m_now = {}; if (!m_free.empty()) { m_now = std::move(m_free.back()); m_free.pop_back(); }
        }
        m_now.clear(); for (auto &k : m_lanes) k->work.notify_one();
    }
    // The game draws the scene, side pictures, the scene again, then copies it into the buffers on display. After that the next picture begins.
    // Follows FRAME, the place drawn to, to know where one picture ends and the next begins.
    void target(uint32_t frame)
    {
        bool shown = false; for (uint32_t f : m_shown) shown |= f == frame;
        if (shown && !m_showing) { m_scene = m_frame; if (!m_skip) m_fresh = 1u; }
        if (!shown && m_showing)
        {
            bool skip = false; if (!m_plans.empty()) { skip = m_every > 1 && m_plans.front(); m_plans.pop_front(); }       // no answer: it is drawn
            if (skip != m_skip) { m_skip = skip; const uint32_t v[4] = {skip ? 1u : 0u, 0u, 0u, 0u}; put(3u, v, 16u); }
        }
        m_showing = shown; m_frame = frame;
    }
    void scan(const uint8_t *data, uint32_t size)               // follows the GIF tags like GsSoft::packet, for the A+D registers only
    {
        for (uint32_t at = 0; at + 16u <= size;)
        {
            if (m_loops == 0u)
            {
                uint64_t lo; std::memcpy(&lo, data + at, 8); std::memcpy(&m_regs, data + at + 8, 8); at += 16u;
                m_loops = (uint32_t)lo & 0x7FFFu; m_flg = (uint32_t)(lo >> 58) & 3u; m_nreg = (uint32_t)(lo >> 60); if (!m_nreg) m_nreg = 16u; m_regIndex = 0u; continue;
            }
            const uint32_t left = (size - at) / 16u;
            if (m_flg >= 2u) { const uint32_t n = std::min(m_loops, left); at += n * 16u; m_loops -= n; continue; }
            const uint32_t perQuad = m_flg == 1u ? 2u : 1u;
            bool ad = false; if (m_flg == 0u) for (uint32_t i = 0; i < m_nreg; ++i) ad |= (m_regs >> (i * 4u) & 15u) == 0xEu;
            if (!ad)                                            // nothing to look at: skip the whole block
            {
                const uint64_t todo = (uint64_t)m_loops * m_nreg - m_regIndex, quads = (todo + perQuad - 1u) / perQuad;
                if (quads <= left) { m_loops = 0u; m_regIndex = 0u; at += (uint32_t)quads * 16u; continue; }
                const uint64_t done = (uint64_t)m_regIndex + (uint64_t)left * perQuad; m_loops -= (uint32_t)(done / m_nreg); m_regIndex = (uint32_t)(done % m_nreg); return;
            }
            if ((m_regs >> (m_regIndex * 4u) & 15u) == 0xEu)
            {
                uint64_t lo, hi; std::memcpy(&lo, data + at, 8); std::memcpy(&hi, data + at + 8, 8); const uint32_t r = (uint32_t)hi & 0x7Fu;
                if (r >= 0x59u && onHostRegister) onHostRegister(r, lo);
                else if (r == 0x4Cu || r == 0x4Du) target((uint32_t)lo & 0x1FFu);
            }
            at += 16u; if (++m_regIndex == m_nreg) { m_regIndex = 0u; --m_loops; }
        }
    }
    void run(int index)
    {
        Lane &me = *m_lanes[index]; std::vector<uint32_t> picture;
        for (;;)
        {
            std::shared_ptr<Batch> b;
            {
                std::unique_lock<std::mutex> l(m_mutex); me.work.wait(l, [&] { return m_quit || !me.queue.empty(); });
                if (me.queue.empty()) return;
                b = std::move(me.queue.front()); me.queue.pop_front(); me.busy = true;
            }
            if (GsGpu *g = me.soft.gpu(); g && g->lost()) { me.soft.loseGpu(); m_shownScale = 0; m_gpuLost = true; std::fprintf(stderr, "[gssoft] the processor draws from here on\n"); }
            for (size_t at = 0; at < b->bytes.size();)
            {
                uint32_t kind, size; std::memcpy(&kind, &b->bytes[at], 4); std::memcpy(&size, &b->bytes[at + 4u], 4); const uint8_t *d = b->bytes.data() + at + 8u; at += 8u + size;
                if (kind == 0u) me.soft.packet(d, size);
                else if (kind == 1u) { uint64_t v[2]; std::memcpy(v, d, 16); me.soft.writeReg((uint32_t)v[0], v[1]); }
                else { uint32_t v[2]; std::memcpy(v, d, 8); if (kind == 3u) me.soft.skipNext(v[0] != 0u); else me.soft.clear((int)v[0], v[1]); }
            }
            if (b->done)
            {
                me.soft.flush(); int w = 0, h = 0; const std::vector<uint32_t> *full = me.soft.full(b->display, w, h);
                if (full) { std::vector<uint32_t> &to = b->parts[index]; if (to.capacity() < full->size()) { std::lock_guard<std::mutex> l(m_mutex); if (!m_freeParts.empty()) { to = std::move(m_freeParts.back()); m_freeParts.pop_back(); } } to.assign(full->begin(), full->end()); }
                if (index == 0) { b->whole = full != nullptr; if (!full) { gsWindow.direct = false; me.soft.present(b->display, b->parts[0], w, h); } b->w = w; b->h = h; b->stats = me.soft.stats; }
                me.soft.stats = {};
            }
            const bool last = --b->left == 0;
            if (last && b->done)                                // every renderer keeps the order, so pictures are finished in order too
            {
                bool all = b->whole && m_scale > 1; const size_t n = (size_t)b->w * b->h; for (auto &p : b->parts) all &= p.size() == n;
                if (!all) b->done(b->stats, b->parts[0], b->w, b->h);
                else
                {
                    const int s = m_scale, w = b->w; picture.resize(n * s * s);
                    for (int y = 0; y < b->h * s; ++y)
                    {
                        uint32_t *to = &picture[(size_t)y * w * s];
                        for (int k = 0; k < s; ++k) { const uint32_t *from = &b->parts[y % s * s + k][(size_t)(y / s) * w]; for (int x = 0; x < w; ++x) to[x * s + k] = from[x]; }
                    }
                    b->done(b->stats, picture, w * s, b->h * s);
                }
            }
            {
                std::lock_guard<std::mutex> l(m_mutex); me.busy = false; if (last && b->done) --m_presents;
                if (last && b->bytes.capacity() != 0u && b->bytes.capacity() <= kBatch * 8u && m_free.size() < 256u) m_free.push_back(std::move(b->bytes));      // used again: new memory costs the system more than the copying
                if (last) for (auto &p : b->parts) if (p.capacity() != 0u && m_freeParts.size() < 2u * m_lanes.size()) m_freeParts.push_back(std::move(p));
            }
            m_idle.notify_all();
        }
    }

    int m_scale; std::atomic<int> m_shownScale{0}; std::atomic<bool> m_gpuLost{false}; std::vector<std::unique_ptr<Lane>> m_lanes; std::vector<uint8_t> m_now;
    uint32_t m_loops = 0u, m_flg = 0u, m_nreg = 16u, m_regIndex = 0u; uint64_t m_regs = 0u;   // the caller's place in the GIF tags
    std::mutex m_mutex; std::condition_variable m_idle; std::vector<std::vector<uint8_t>> m_free; std::vector<std::vector<uint32_t>> m_freeParts;
    int m_presents = 0; bool m_quit = false;
    std::deque<bool> m_plans; int m_every = 1; bool m_finer = false, m_skip = false, m_showing = false; uint32_t m_frame = 0u, m_scene = ~0u, m_pictures = 0u, m_shows = 0u, m_unshown = 0u, m_fresh = 0u, m_shown[4] = {~0u, ~0u, ~0u, ~0u};
};
