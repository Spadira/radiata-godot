// A software Graphics Synthesizer: takes GIF packets, draws into 4 MiB of GS memory, returns the picture.
// Self-contained so that it can be tested on recorded dumps (gsreplay.cpp) as well as inside the engine.
//
// Primitives are queued and drawn by several threads, each owning every Nth group of scanlines. The
// queue is flushed whenever later work could depend on it (texture or transfer over drawn pages,
// another frame or depth layout), so the order of writes to any pixel is the order of the packets.
#pragma once
#include <algorithm>
#include <array>
#include <atomic>
#include <condition_variable>
#include <cstdint>
#include <memory>
#include <mutex>
#include <thread>
#include <vector>

struct GsSoftDisplay { uint64_t pmode, smode2, dispfb1, display1, dispfb2, display2, bgcolor; };

class GsGpu;
class GsSoft
{
public:
    using Pages = std::array<uint64_t, 16>;                     // one bit per 8 KB page of GS memory: colour bits (0-23), then the top byte (24-31)
    explicit GsSoft(int threads = 0, uint32_t *memory = nullptr);   // memory: 4 MiB owned by the caller
    ~GsSoft();
    void setGpu(std::unique_ptr<GsGpu> gpu);                    // before anything else: a graphics card draws (gs_gpu.h)
    GsGpu *gpu() const { return m_gpu.get(); }
    void loseGpu();                                             // the processor goes on with what it knows; the next pictures put the rest right

    void packet(const uint8_t *data, uint32_t size);           // one or more whole GIF tags
    void writeReg(uint32_t reg, uint64_t value);                // A+D numbering
    void clear(int context, uint32_t rgba);                     // fill the scissor area of a frame buffer
    void (*onHostRegister)(void *, uint32_t, uint64_t) = nullptr; void *hostContext = nullptr;   // SIGNAL, FINISH, LABEL...
    void flush();                                               // finish all queued drawing
    void present(const GsSoftDisplay &d, std::vector<uint32_t> &rgba, int &w, int &h);
    uint32_t readTransfer(uint8_t *dst, uint32_t maxBytes);     // local -> host
    uint32_t *vram() { flush(); fetchAll(); return m_vram; }       // after changing it: markMemoryChanged()
    // Registers, colour table and memory for a save state; raw(p, n) reads or writes.
    template <class F> void state(F raw)
    {
        flush(); fetchAll(); const std::vector<uint32_t> was = m_gpu ? std::vector<uint32_t>(m_vram, m_vram + (1u << 20)) : std::vector<uint32_t>(); raw(m_vram, (size_t)4 << 20); if (m_gpu && !std::equal(was.begin(), was.end(), m_vram)) sendAll(); raw(m_reg, sizeof m_reg); raw(&m_q, sizeof m_q); raw(m_v, sizeof m_v); raw(&m_count, sizeof m_count); raw(&m_prim, sizeof m_prim);
        for (uint32_t *p : {&m_loops, &m_flg, &m_nreg, &m_regIndex, &m_tx, &m_ty, &m_cbp0, &m_cbp1}) raw(p, sizeof *p);
        raw(&m_regs, sizeof m_regs); raw(&m_trxDir, sizeof m_trxDir); raw(m_clut, sizeof m_clut);
        m_partial.clear(); m_clutKey = 0; m_dirty = true; m_state = nullptr;
    }
    void tagState(uint32_t &loops, uint32_t &flg, uint32_t &nreg, uint32_t &index, uint64_t &regs) const { loops = m_loops; flg = m_flg; nreg = m_nreg; index = m_regIndex; regs = m_regs; }
    void markMemoryChanged() { m_clutKey = ~0ull; sendAll(); }

    // Higher resolution: several renderers get the same packets, each looking at the scene from a fraction of a pixel further right and down
    // (x, y in 1/16 pixel). Their pictures interleaved are the scene with more pixels. The one without a shift draws exactly what the console draws.
    void setShift(int x, int y, bool helper) { m_shiftX = x; m_shiftY = y; m_helper = helper; }
    // The game draws 576x416 and in its progressive mode copies that into a buffer of 640x448. progressive makes this copy with all the pixels of a
    // higher resolution; full() gives it, if the buffer on display has one.
    bool progressive = false;
    // In turbo, and while a room loads behind a black picture only one picture of a few is drawn, always whole ones: from one copy into the buffer on display to the next.
    // Everything the game draws beside the picture, and all uploads, are done as ever.
    void skipNext(bool on) { m_skipNext = on; }                     // decided by GsSoftAsync for the picture that starts next
    const std::vector<uint32_t> *full(const GsSoftDisplay &d, int &w, int &h);

    struct Stats { uint64_t prims, flushes, pixels, why[5]; } stats{};      // why: palette, transfer, other target, drawn texture, drawing on a texture

    struct State                                                // everything a primitive needs, immutable
    {
        uint32_t frameBase, frameWidth, framePsm, frameMask;
        uint32_t zBase, zPsm; bool zWrite, zTest, zGreaterOnly, zNever;
        bool colorWrite;
        int scx0, scx1, scy0, scy1;
        bool gouraud, textured, fog, blend, fst;
        bool alphaTest; uint32_t atst, aref, afail; bool date, datm;
        uint32_t a, b, c, d, fix; bool colclamp, pabe, fba, dither; int8_t dimx[4][4];
        uint32_t fogR, fogG, fogB;
        uint32_t texBase[7], texBw[7], texPsm; int texW, texH, tw, th;
        uint32_t tfx; bool tcc;
        uint32_t wms, wmt; int minu, maxu, minv, maxv;
        bool magLinear; uint32_t minFilter; int maxLevel; bool lodFixed; int lodL; float lodK;
        uint32_t ta0, ta1; bool aem;
        const uint32_t *palette;                                // decoded to RGBA8888
        const uint32_t *texLut; const uint32_t *texSteps; const uint32_t *frameLut; const uint32_t *zLut;
        uint32_t scanmsk;
        uint32_t number = 0, loadedSize = 0;                                    // gs_textures.h
        uint32_t index, paletteIndex;                           // place in the lists of the current queue
    };

private:
    friend class GsGpu;
    struct Vertex { int32_t x, y; uint32_t z; float s, t, q; int32_t u, v; uint8_t r, g, b, a; uint8_t f; };
    struct Prim { const State *st; uint8_t kind; Vertex v[3]; int y0, y1; uint8_t shifted; };   // kind: 1 point 2 line 3 triangle 6 sprite

    void vertex(bool draw);
    void queue(int kind, const Vertex &a, const Vertex &b, const Vertex &c);
    const State *buildState();
    void loadClut(uint64_t tex0, bool force);
    void startTransfer();
    void hostData(const uint8_t *data, uint32_t size);
    void localCopy();
    void mipFromTex0(int ctx);

    uint32_t readPixel(uint32_t psm, uint32_t base, uint32_t bw, uint32_t x, uint32_t y) const;
    void writePixel(uint32_t psm, uint32_t base, uint32_t bw, uint32_t x, uint32_t y, uint32_t v);
    void markPages(Pages &set, uint32_t psm, uint32_t base, uint32_t bw, int x0, int y0, int x1, int y1, int planes = -1) const;
    void markTexture(Pages &set, const State &s, int kind, const Vertex *v) const;
    bool readsItself(const State &s, int kind, const Vertex *v, int x1, int y1, const Pages &tex) const;

    bool copyToDisplay(const State &s, const Vertex *v, const Pages &tex);   // the game's last step of a picture
    void spoilDisplay(uint32_t base);

    static bool readsNeighbours(const State &s, int kind, const Vertex *v, int x0, int y0, int x1, int y1);
    void worker();
    void drawBands(); void drawBand(int index);
    void drawTriangle(const Prim &p, int index);
    void drawSprite(const Prim &p, int index);
    void drawLine(const Prim &p, int index);
    template <class Interp> void span(const State &s, int y, int x0, int x1, const Interp &it);
    uint32_t sample(const State &s, float u, float v, float q) const;

    void fetchAll(); void sendAll(); void fetchPages(const Pages &p); void drawAlone(const Prim &p, const Pages &pages);
    std::unique_ptr<GsGpu> m_gpu; Pages m_transfer{}; std::vector<uint32_t> m_values, m_picture; bool m_ownRead = false;
    uint32_t *m_vram; bool m_ownMemory;
    uint64_t m_reg[0x80] = {};
    float m_q = 1.0f;
    Vertex m_v[3]{}; int m_count = 0;
    uint64_t m_prim = 0;

    // GIF tags may span packets
    uint32_t m_loops = 0, m_flg = 0, m_nreg = 0, m_regIndex = 0; uint64_t m_regs = 0;

    // transfer
    uint32_t m_tx = 0, m_ty = 0; int m_trxDir = 3; std::vector<uint8_t> m_partial;

    // CLUT
    uint16_t m_clut[512] = {}; uint32_t m_cbp0 = ~0u, m_cbp1 = ~0u; uint64_t m_clutKey = ~0ull;

    // queue
    std::vector<Prim> m_prims; std::vector<std::unique_ptr<State>> m_states; std::vector<std::unique_ptr<uint32_t[]>> m_palettes;
    uint32_t m_ownPicture = 0, m_ownNext = 0;                   // the picture of a mod's model, GsTextures::own
    const State *m_state = nullptr; bool m_dirty = true;
    Pages m_written{}, m_read{}, m_depthRead{}; uint64_t m_target = ~0ull;
    uint64_t m_area = 0;

    bool m_skipNext = false, m_skip = false, m_copying = false; uint32_t m_scene = ~0u, m_trail = ~0u;       // m_trail: the small picture the game keeps from one picture to the next for its after-image
    struct { uint32_t base = ~0u, width = 0, psm = 0, zBase = 0, zPsm = 0; int w = 0, h = 0; uint32_t solid = 0; bool done = false; } m_lit;       // the scene of this picture, for GsGpu::light
    struct { int x0 = 0, y0 = 0, x1 = 0, y1 = 0; bool done = false; } m_shadow;       // the figure's shadow counted last, for GsGpu::soften
    int m_shiftX = 0, m_shiftY = 0; bool m_helper = false;
    Pages m_drawn{};                                            // pages whose content was drawn, not uploaded
    struct Full { uint32_t base = ~0u; int w = 0, h = 0; bool good = false; uint64_t shown = 0; std::vector<uint32_t> px; } m_full[4]; uint64_t m_shows = 0;

    std::vector<std::thread> m_threads; std::mutex m_mutex; std::condition_variable m_go, m_done;
    std::atomic<int> m_next{1 << 20}, m_left{0}, m_asleep{0}; std::atomic<bool> m_quit{false}, m_waiting{false}; int m_n = 1, m_bands = 1;     // next band to draw, bands not finished
};
