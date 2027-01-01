#pragma once
// PS2X_PACELOG=<ms>: a line for every beat that comes later than that after the one before. Each caller keeps its own Pace.
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>

namespace ps2x
{
struct Pace
{
    const char *name; std::chrono::steady_clock::time_point last{}; uint64_t count = 0u;
    void beat(uint64_t number)
    {
        static const double s_limit = [] { const char *e = std::getenv("PS2X_PACELOG"); return e != nullptr ? std::atof(e) : 0.0; }();
        if (s_limit <= 0.0) return;
        const auto now = std::chrono::steady_clock::now(); const double ms = std::chrono::duration<double, std::milli>(now - last).count();
        if (count++ != 0u && ms > s_limit) { std::fprintf(stderr, "\n[pace] %s %llu came after %.1f ms\n", name, (unsigned long long)number, ms); std::fflush(stderr); }
        last = now;
    }
};
}
