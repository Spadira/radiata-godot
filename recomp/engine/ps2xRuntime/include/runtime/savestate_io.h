// Save states: one stream object that reads or writes, so that every module lists its state only once.
#pragma once
#include <cstdint>
#include <cstdio>
#include <deque>
#include <map>
#include <stdexcept>
#include <string>
#include <type_traits>
#include <unordered_map>
#include <vector>

struct SaveIo
{
    std::vector<uint8_t> data; size_t at = 0; bool saving = true;

    void raw(void *p, size_t n)
    {
        uint8_t *b = static_cast<uint8_t *>(p);
        if (saving) { data.insert(data.end(), b, b + n); return; }
        if (at + n > data.size()) throw std::runtime_error("save state ends early");
        std::copy_n(data.data() + at, n, b); at += n;
    }
    // A block whose size must be the same when loading: catches states of an older layout.
    void block(void *p, size_t n)
    {
        uint64_t size = n; raw(&size, sizeof size);
        if (size != n) throw std::runtime_error("save state has another layout (made by an older build)");
        raw(p, n);
    }
    void mark(const char *name)
    {
        char tag[16] = {}; for (int i = 0; i < 15 && name[i]; ++i) tag[i] = name[i];
        char got[16]; std::copy_n(tag, 16, got); raw(got, 16);
        for (int i = 0; i < 16; ++i) if (got[i] != tag[i]) throw std::runtime_error(std::string("save state: section expected: ") + name);
    }
    template <class T> void pod(T &v) { static_assert(std::is_trivially_copyable_v<T>); block(&v, sizeof v); }
    template <class... T> void pods(T &...v) { (pod(v), ...); }
    template <class T> uint64_t count(const T &c) { uint64_t n = c.size(); raw(&n, sizeof n); return n; }
    template <class T> void list(T &c)                          // vector or deque of plain values
    {
        const uint64_t n = count(c); if (!saving) c.resize(n);
        for (auto &v : c) pod(v);
    }
    template <class T, class F> void map(T &c, F each)          // each(value)
    {
        const uint64_t n = count(c);
        if (saving) { for (auto &[k, v] : c) { auto key = k; pod(key); each(v); } return; }
        c.clear(); for (uint64_t i = 0; i < n; ++i) { typename T::key_type key{}; pod(key); each(c[key]); }
    }
    template <class T> void map(T &c) { map(c, [this](auto &v) { pod(v); }); }
};

// Asked for by the window or the environment, done by the guest thread between two pieces of game code.
void saveStateRequest(bool save, const std::string &file);
void saveStateHostTick(unsigned present);                       // PS2X_SAVESTATE, PS2X_LOADSTATE, F5, F8
class EeScheduler;
bool saveStatePoll(EeScheduler &scheduler);                     // true: a state was loaded
extern void (*g_saveStateBanks)(SaveIo &io);                    // which overlay images' code is active (runner)
