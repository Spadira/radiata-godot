#include "runtime/gfx_thread.h"
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstdio>
#include <cstdlib>
#include <deque>
#include <mutex>
#include <thread>
#include <xmmintrin.h>

namespace ps2x
{
std::function<uint32_t()> gfxReadFbrst;

namespace
{
struct Job { std::function<void()> run; unsigned mode; uint32_t fbrst; };
thread_local bool t_worker = false;
thread_local uint32_t t_fbrst = 0u;

class Worker
{
public:
    Worker() : m_thread([this] { loop(); }) {}
    ~Worker() { { std::lock_guard<std::mutex> l(m_mutex); m_quit = true; } m_work.notify_one(); m_thread.join(); }

    void post(Job j)
    {
        std::unique_lock<std::mutex> l(m_mutex); m_idle.wait(l, [this] { return m_queue.size() < 256u; });
        m_queue.push_back(std::move(j)); m_open.fetch_add(1u, std::memory_order_release); l.unlock(); m_work.notify_one();
    }
    void wait()
    {
        if (m_open.load(std::memory_order_acquire) == 0u) return;
        const auto t = std::chrono::steady_clock::now();
        { std::unique_lock<std::mutex> l(m_mutex); m_idle.wait(l, [this] { return m_open.load(std::memory_order_acquire) == 0u; }); }
        m_waitNs += (uint64_t)std::chrono::duration_cast<std::chrono::nanoseconds>(std::chrono::steady_clock::now() - t).count(); ++m_waits;
    }

private:
    void loop()
    {
        t_worker = true; static const bool s_log = std::getenv("PS2X_GFXLOG") != nullptr; uint64_t jobs = 0u, busy = 0u;
        for (;;)
        {
            Job j;
            {
                std::unique_lock<std::mutex> l(m_mutex); m_work.wait(l, [this] { return m_quit || !m_queue.empty(); });
                if (m_queue.empty()) return;
                j = std::move(m_queue.front()); m_queue.pop_front();
            }
            const auto t = std::chrono::steady_clock::now();
            _mm_setcsr(j.mode); t_fbrst = j.fbrst; j.run(); j.run = nullptr;
            busy += (uint64_t)std::chrono::duration_cast<std::chrono::nanoseconds>(std::chrono::steady_clock::now() - t).count();
            { std::lock_guard<std::mutex> l(m_mutex); m_open.fetch_sub(1u, std::memory_order_release); }
            m_idle.notify_all();
            if (s_log && ++jobs % 5000u == 0u)
            {
                std::fprintf(stderr, "[gfx] %llu jobs, %.0f ms of work; the others waited %llu times, %.0f ms\n", (unsigned long long)jobs, busy / 1e6,
                             (unsigned long long)m_waits.load(), m_waitNs.load() / 1e6);
                std::fflush(stderr);
            }
        }
    }

    std::mutex m_mutex; std::condition_variable m_work, m_idle; std::deque<Job> m_queue;
    std::atomic<uint32_t> m_open{0u}; std::atomic<uint64_t> m_waitNs{0u}, m_waits{0u}; bool m_quit = false; std::thread m_thread;
};
Worker &worker() { static Worker w; return w; }
}

bool gfxThreadOn()
{
    static const bool s_on = [] { const char *e = std::getenv("PS2X_GFXTHREAD"); return e == nullptr || e[0] != '0'; }();
    return s_on;
}
bool gfxOnThread() { return t_worker; }
void gfxPost(std::function<void()> job) { worker().post({std::move(job), _mm_getcsr(), gfxReadFbrst ? gfxReadFbrst() : 0u}); }
void gfxWait() { if (gfxThreadOn() && !t_worker) worker().wait(); }
uint32_t gfxFbrst() { return t_fbrst; }
}
