#pragma once
// 12.3121: EXCLUSIVE ("self") TIME.
//
// Every phase timer in this runtime is INCLUSIVE: a store to a DMA register times the transfer it
// triggers, which times VIF, which times the microprogram. 12.3120 added those terms up and got
// 132% of the budget, and 12.2849/12.3105 hit the same wall from two other directions. Inclusive
// timers cannot be added, and subtracting them pairwise only works when you already know the
// containment -- which is the thing being measured.
//
// A self-time scope fixes this by construction. Each scope zeroes a thread-local child accumulator
// on entry; on exit it charges (elapsed - children) to ITS OWN counter and reports its whole
// elapsed span to its parent as child time. Self times are disjoint, so THEY SUM.
#include <chrono>
#include <cstdint>

namespace ps2x
{
extern thread_local unsigned long long g_selfChildNs;
extern bool g_selfTimeOn;

struct SelfScope
{
    unsigned long long *slot;
    unsigned long long savedChild;
    std::chrono::steady_clock::time_point t0;

    explicit SelfScope(unsigned long long *s)
        : slot(g_selfTimeOn ? s : nullptr), savedChild(g_selfChildNs)
    {
        if (slot == nullptr) return;
        g_selfChildNs = 0ull;
        t0 = std::chrono::steady_clock::now();
    }
    ~SelfScope()
    {
        if (slot == nullptr) return;
        const unsigned long long d = (unsigned long long)std::chrono::duration_cast<
            std::chrono::nanoseconds>(std::chrono::steady_clock::now() - t0).count();
        const unsigned long long kids = g_selfChildNs;
        *slot += (d > kids) ? (d - kids) : 0ull;
        g_selfChildNs = savedChild + d;   // our whole span is our parent's child time
    }
    SelfScope(const SelfScope &) = delete;
    SelfScope &operator=(const SelfScope &) = delete;
};
}   // namespace ps2x

// the disjoint buckets -- these SUM, unlike every other timer in this runtime
extern unsigned long long g_selfMscal, g_selfVif, g_selfStore32,
                          g_selfArbDrain, g_selfDirect, g_selfRaster;
