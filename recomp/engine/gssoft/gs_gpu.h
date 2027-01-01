// Drawing on the graphics card: everything that is the same for Vulkan and Direct3D 12. GsSoft reads the packets and decides what may be drawn together;
// GsGpu turns that into work for the compute programs in gs_kernels.hlsl and knows, page by page, whether the processor or the card has the newest contents.
#pragma once
#include "gs_soft.h"
#include "gs_textures.h"
#include <atomic>
#include <bitset>
#include <cstdio>
#include <cstring>
#include <algorithm>
#include <exception>
#include <memory>
#include <mutex>
#include <string>

// The card may put its pictures into a window by itself. The program that owns the window fills in the first line; see gs_window.cpp.
struct GsWindow
{
    std::atomic<void *> handle{nullptr}; std::atomic<bool> on{false}; std::atomic<int> shape{0};        // on: wanted now; shape: 0 = 4:3, 1 = 16:9, 2 = 21:9
    std::atomic<int> look{0};                                   // like a television: 0 no, 1 aperture grille, 2 slot mask, 3 shadow mask
    std::atomic<bool> hdr{false}; std::atomic<float> white{200.0f}, peak{200.0f};      // of the screen the window is on, in nits; hdr: Windows has it on
    std::atomic<bool> whole{true};                              // V-sync: a picture is changed only between two of the monitor's; the game never waits for that
    std::atomic<bool> direct{false};                            // the newest picture went there
    struct Over { int x, y, w, h; std::vector<uint32_t> px; }; std::shared_ptr<const Over> over;      // under lock: what lies over the picture (menu, notes); premultiplied, red first; at most GsDevice::kRoom
    std::shared_ptr<const Over> lying() { std::lock_guard<std::mutex> l(lock); return over; }
    std::atomic<bool> grab{false}; std::mutex lock; std::vector<uint32_t> px; int w = 0, h = 0;           // tests: what stands in the window
};
inline GsWindow gsWindow;

// Soft shading where things meet, and light from what glows (lamps, fire), added before the game makes its glow out of the finished scene. The program fills it in from the game's camera and room.
struct GsLight { std::atomic<int> shade{0}, lamps{0}, soft{0}, thrown{0}, sun{0}, fight{0}; std::atomic<float> to[3]{0.0f, -1.0f, 0.0f}, bright{0.0f}; std::atomic<float> room[3]{1.0f, 1.0f, 1.0f}; std::atomic<float> a{0.0f}, b{0.0f}, across{0.0f}, down{0.0f}; };      // shade, lamps, soft (edges of shadows): 0 no, 1, 2 stronger; thrown: lamps throw shadows; sun: short shadows of everything from the sun or moon, 1, 2 stronger; fight: a battle is on, so spells and hits give light by day too; to: where it is, seen from the camera (right, down, ahead); bright: 0-1; room: the room's own light, red green blue; depth value = a + b / distance; across, down: pixels at distance 1
inline GsLight gsLight;
// Where the game's own effects are in a fight. An effect leaves no depth in the picture, so its light would hang on what is behind it; with these places it hangs where the effect is, and fades in and out.
// on: off only for comparisons (PS2X_DYNLIGHT=0); at: seen from the camera, the fourth is free; ticks: the game's clock, 60 a second; eye: world to camera, three rows
struct GsSources { std::mutex lock; std::atomic<bool> on{true}; int n = 0; uint32_t ticks = 0; float at[24][4]{}, eye[12]{}; int candles = 0; float flame[24][4]{}; };      // candles: their flames outside fights, seen from the camera; the fourth: how many together, each as large as it is now
inline GsSources gsSources; inline std::atomic<uint32_t> gsPresents{0};

struct GsDevice                                                 // gs_vulkan.cpp, gs_d3d12.cpp
{
    enum Buffer { Vram, Snap, Kept, Temp, Shown, Up, Lut, InWindow, Pictures, Buffers }; enum Kernel { Draw, Take, Put, Keep, Show, Look, Light, Lamps, Soften, Calm, Kernels };
    struct Region { uint32_t from, to, size; };                 // bytes
    virtual ~GsDevice() = default;
    virtual uint8_t *reserve(uint32_t bytes, uint32_t &word) = 0;      // room in Up, valid for the commands until the next reserve; word: its place, in words
    virtual void send(Buffer to, const std::vector<Region> &r) = 0;    // from Up
    virtual void copy(Buffer to, Buffer from, const std::vector<Region> &r) = 0;
    virtual void fill(Buffer to, uint64_t at, uint64_t bytes, uint32_t value) = 0;
    virtual void run(Kernel k, const uint32_t (&push)[32], uint32_t x, uint32_t y, uint32_t z) = 0;
    virtual const uint8_t *read(Buffer from, const std::vector<Region> &r) = 0;        // waits; the result holds region k at its "to"
    virtual void submit() = 0;
    virtual void room(Buffer of, uint64_t bytes) = 0;           // another size; what was in it is gone
    virtual bool window(int, int, int) { return false; }        // Shown, so large and drawn N times as fine, goes into gsWindow; false: not possible (now)
    static constexpr uint32_t kWindow = 16u << 20;              // pixels the window may have
    static uint32_t stride(uint32_t w) { return (w + 63u) & ~63u; }
    struct Place { int x, y, w, h; };
    static Place place(uint32_t W, uint32_t H)                  // of the picture in the window: its shape, bars around it
    {
        static constexpr float kShape[3] = {4.0f / 3.0f, 16.0f / 9.0f, 64.0f / 27.0f}; const float is = kShape[std::clamp(gsWindow.shape.load(), 0, 2)], w = std::min((float)W, H * is), h = w / is;
        const int x = (int)((W - w) / 2 + 0.5f), y = (int)((H - h) / 2 + 0.5f); return {x, y, std::max(1, std::min((int)W, (int)((W + w) / 2 + 0.5f)) - x), std::max(1, std::min((int)H, (int)((H + h) / 2 + 0.5f)) - y)};
    }
    void look(int w, int h, int n, uint32_t W, uint32_t H, bool hdr, bool blueFirst)     // Shown -> InWindow
    {
        const Place p = place(W, H); const float white = gsWindow.white, room = hdr ? std::max(1.0f, gsWindow.peak / white) : 1.0f; uint32_t push[32] = {(uint32_t)w, (uint32_t)h, W, H, (uint32_t)p.x, (uint32_t)p.y, (uint32_t)p.w, (uint32_t)p.h, (uint32_t)gsWindow.look, (uint32_t)n, (hdr ? 1u : 0u) | (blueFirst ? 2u : 0u), stride(W)};
        if (const auto o = gsWindow.lying()) { uint32_t word; std::memcpy(reserve((uint32_t)o->px.size() * 4u, word), o->px.data(), o->px.size() * 4u); push[16] = (uint32_t)o->x; push[17] = (uint32_t)o->y; push[18] = (uint32_t)o->w; push[19] = (uint32_t)o->h; push[20] = word; }
        std::memcpy(push + 12, &white, 4); std::memcpy(push + 13, &room, 4); run(Look, push, (W + 15u) / 16u, (H + 15u) / 16u, 1);
    }
    void grabbed(uint32_t W, uint32_t H, bool hdr, bool blueFirst);       // tests: InWindow -> gsWindow.px; HDR: 1 = the brightest the screen can do
    std::string name;
    static constexpr uint32_t kRoom = 32u << 20;                // of one reserve
};
GsDevice *gsVulkanDevice(int instances, const uint32_t *luts, uint32_t lutWords, std::string &why);     // nullptr: not possible here, and why
GsDevice *gsD3d12Device(int instances, const uint32_t *luts, uint32_t lutWords, std::string &why);

class GsGpu
{
public:
    static std::unique_ptr<GsGpu> make(const char *kind, int scale, std::string &why);      // "vulkan", "d3d12"
    int scale() const { return m_n; }
    bool lost() const { return m_lost; }                        // the card failed during play: from now on nothing is drawn here, see GsSoft::loseGpu
    const std::string &name() const { return m_device->name; }
    struct Counts { uint64_t draws, prims, pairs, puts, copies, reads, readPages, sentPages, alone; } counts{};

private:
    friend class GsSoft; using Set = std::bitset<512>;
    static Set flat(const GsSoft::Pages &p) { Set s; for (int i = 0; i < 512; ++i) if ((p[i >> 6] | p[8 + (i >> 6)]) >> (i & 63) & 1u) s.set(i); return s; }
    void draw(const std::vector<GsSoft::Prim> &prims, const std::vector<std::unique_ptr<GsSoft::State>> &states, const std::vector<std::unique_ptr<uint32_t[]>> &palettes, const GsSoft::Pages &written, bool own, bool alone) { safely([&] { doDraw(prims, states, palettes, written, own, alone); }); } void doDraw(const std::vector<GsSoft::Prim> &prims, const std::vector<std::unique_ptr<GsSoft::State>> &states, const std::vector<std::unique_ptr<uint32_t[]>> &palettes, const GsSoft::Pages &written, bool own, bool alone);
    void put(uint32_t psm, uint32_t base, uint32_t bw, uint32_t x, uint32_t y, uint32_t w, uint32_t h, uint32_t first, const std::vector<uint32_t> &values) { safely([&] { doPut(psm, base, bw, x, y, w, h, first, values); }); } void doPut(uint32_t psm, uint32_t base, uint32_t bw, uint32_t x, uint32_t y, uint32_t w, uint32_t h, uint32_t first, const std::vector<uint32_t> &values);
    void move(uint32_t psm, uint32_t base, uint32_t bw, uint32_t x, uint32_t y, uint32_t w, uint32_t h, uint32_t toPsm, uint32_t toBase, uint32_t toBw, uint32_t toX, uint32_t toY, const Set &to) { safely([&] { doMove(psm, base, bw, x, y, w, h, toPsm, toBase, toBw, toX, toY, to); }); } void doMove(uint32_t psm, uint32_t base, uint32_t bw, uint32_t x, uint32_t y, uint32_t w, uint32_t h, uint32_t toPsm, uint32_t toBase, uint32_t toBw, uint32_t toX, uint32_t toY, const Set &to);
    void keep(int slot, uint32_t base, uint32_t bw, uint32_t psm, int u0, int u1, int lines, uint32_t flags, uint32_t colour, uint32_t ta0, uint32_t alpha) { safely([&] { doKeep(slot, base, bw, psm, u0, u1, lines, flags, colour, ta0, alpha); }); } void doKeep(int slot, uint32_t base, uint32_t bw, uint32_t psm, int u0, int u1, int lines, uint32_t flags, uint32_t colour, uint32_t ta0, uint32_t alpha);
    bool light(uint32_t base, uint32_t bw, uint32_t psm, uint32_t zBase, uint32_t zPsm, int w, int h, const Set &pages);
    // Sparks, fire and rays of light that the game draws after light(), but before its glow: beforeSparks() keeps the scene as it is without them, sparks() notes what glows there now and did not before. Their light comes with
    // the next picture's light(): a sixtieth of a second late, and without a second round of the dear part.
    enum Sparks { NoSparks, AwaitSparks, SeeSparks }; Sparks sparksNow() const { return m_sparks; }
    void beforeSparks(); void sparks(); void noSparks() { m_sparks = NoSparks; }
    // The darkening of a figure's shadow with soft edges, in the part x0, y0 .. x1, y1. colour: red first; strength: 1 = the colour itself.
    bool soften(uint32_t base, uint32_t bw, uint32_t psm, uint32_t zBase, uint32_t zPsm, int w, int h, int x0, int y0, int x1, int y1, uint32_t colour, float strength, const Set &pages);
    void clearKept(int slot) { safely([&] { m_device->fill(GsDevice::Kept, (uint64_t)slot * m_n * m_n << 21, (uint64_t)m_n * m_n << 21, 0xFF000000u); }); }
    void show(int slot, int w, int h, std::vector<uint32_t> &out) { safely([&] { doShow(slot, w, h, out); }); } void doShow(int slot, int w, int h, std::vector<uint32_t> &out);
    void valid(uint32_t *memory, const Set &pages) { safely([&] { doValid(memory, pages); }); } void doValid(uint32_t *memory, const Set &pages);              // the processor's copy of these pages becomes the newest
    void sendPages();
    void allNew() { m_own.reset(); m_stale.reset(); m_dirty.set(); if (m_textures) m_textures->forget(); }
    void followTextures(); bool m_noTextures = false; int m_texturesFor = 0;     // the setting that was looked at last

    template <class F> void safely(F work) { if (m_lost) return; try { work(); } catch (const std::exception &e) { m_lost = true; std::fprintf(stderr, "[gssoft] the graphics card failed: %s\n", e.what()); } }
    bool m_lost = false;
    Sparks m_sparks = NoSparks; bool m_late = false, m_fading = false; uint32_t m_lightPush[32] = {}, m_fadeTicks = 0; float m_fadeEye[12] = {};      // m_late: the list of sparks of the picture before is there
    std::unique_ptr<GsTextures> m_textures; std::unique_ptr<GsDevice> m_device; int m_n = 1; const uint32_t *m_memory = nullptr;
    uint32_t m_waiting = 0;                                     // primitives recorded, not yet sent to the card
    Set m_own, m_stale, m_dirty;                                // drawn by the card (instances may differ); newer on the card; newer on the processor
    struct Pair { uint32_t tile, prim; }; std::vector<Pair> m_pairs; std::vector<uint32_t> m_count, m_used, m_words;
};
