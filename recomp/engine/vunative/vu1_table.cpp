#include "vu1_native.h"
#define VU1_IMAGE(n, k) bool vu1_##n(Vu1Native &);
#include "gen/table.inc"
#include "gen/tails.inc"
#undef VU1_IMAGE
#define VU1_IMAGE(n, k) {#n, vu1_##n, k},
extern const Vu1Image g_vu1Images[] = {
#include "gen/table.inc"
    {nullptr, nullptr, 0}};
static const Vu1Image s_tails[] = {
#include "gen/tails.inc"
    {nullptr, nullptr, 0}};

uint64_t vu1CodeKey(const uint8_t *code)
{
    uint64_t h = 0xcbf29ce484222325ull;
    for (uint32_t at = 0; at < 16384u; at += 8u) { uint64_t x; std::memcpy(&x, code + at, 8); h = (h ^ x) * 0x100000001b3ull; h ^= h >> 29; }
    return h;
}

static Vu1Function find(const Vu1Image *i, uint64_t key)
{
    for (; i->name != nullptr; ++i) if (i->key == key) return i->run;
    return nullptr;
}

Vu1Program vu1Find(const uint8_t *code)
{
    static uint8_t part[16384]; const uint32_t rest = 16384u - VU1_TAIL;
    std::memset(part, 0, VU1_TAIL); std::memcpy(part + VU1_TAIL, code + VU1_TAIL, rest);
    bool empty = true; for (uint32_t n = 0; n < rest; ++n) empty = empty && code[VU1_TAIL + n] == 0u;
    if (empty) return {find(g_vu1Images, vu1CodeKey(code)), nullptr};
    const Vu1Function tail = find(s_tails, vu1CodeKey(part));
    if (tail == nullptr) return {nullptr, nullptr};
    std::memcpy(part, code, VU1_TAIL); std::memset(part + VU1_TAIL, 0, rest);
    return {find(g_vu1Images, vu1CodeKey(part)), tail};
}

bool vu1Run(const Vu1Program &p, Vu1Native &c)
{
    for (int turns = 0;; ++turns)
    {
        const bool inTail = p.tail != nullptr && c.pc >= VU1_TAIL;
        if ((inTail ? p.tail : p.run)(c)) return true;
        if (p.tail == nullptr || inTail == (c.pc >= VU1_TAIL) || turns >= 4096) return false;
    }
}
