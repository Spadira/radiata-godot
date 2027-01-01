#pragma once

#include "runtime/gs/gs_backend.h"

#include <array>
#include <functional>
#include <mutex>
#include <vector>

class GSCpuBackend final : public GSRasterBackend
{
public:
    GSCpuBackend();

    void Initialize(uint8_t *vram, uint32_t vramSize) override;
    void Reset() override;

    void Submit(const GSPrimitiveBatch &batch) override;
    void BeginTransfer(const GSTransferCommand &command) override;
    void UploadImage(const uint8_t *data, uint32_t sizeBytes) override;

    void Flush() override;
    void TextureFlush() override;
    void Sync(GSSyncReason reason) override;
    PresentationFrame Present(const GSPresentationRequest &request) override;

    bool ClearFramebuffer(const GSContext &context, uint32_t rgba) override;
    uint32_t ConsumeLocalToHostBytes(uint8_t *dst, uint32_t maxBytes) override;

    uint32_t ReadVram(uint32_t psm, uint32_t base, uint32_t bw, uint32_t x, uint32_t y) const override;
    void WriteVram(uint32_t psm, uint32_t base, uint32_t bw, uint32_t x, uint32_t y, uint32_t value) override;
    void SnapshotVram(std::vector<uint8_t> &out) const override;
    GSTransferSnapshot GetTransferSnapshot() const override;

    // ===== PLAN 12.2358: HARNESS ENTRY POINT FOR THE LIVE FRAGMENT STAGE =====
    // 12.2345 cost a session: an oracle that RESTATES a live rule can share the shader's mistake,
    // and then the test certifies the bug. WritePixel is the fragment stage the GL backend has to
    // reproduce (alpha test, Z test, DATE, blend, FBMSK, FBA, dest format -- 12.2355 enumerated the
    // 16 live configurations). So the GL fragment test does not re-derive it; it calls it.
    // Static so it can reach the private WritePixel; takes the VRAM to operate on explicitly.
    static void TestWritePixelLive(uint8_t *vram, uint32_t vramSize, const GSDrawState &state,
                                   int x, int y, int z,
                                   uint8_t r, uint8_t g, uint8_t b, uint8_t a, uint8_t fog);

    // ===== PLAN 12.2397: THE SAME ENTRY POINT, ONE LEVEL UP =====
    // 12.2358 exposed WritePixel so the GL fragment stage could be diffed against the live rule
    // rather than against a restatement of it. The sprite front half -- rect coverage from two
    // corners, the +0.5 texcoord interpolation, TEXA, TFX/vertex-colour modulate -- has no GLSL at
    // all, and it is exactly the kind of code where a re-derived oracle would share the shader's
    // mistake. So expose DrawSprite the same way: whole primitive in, VRAM out.
    static void TestDrawSpriteLive(uint8_t *vram, uint32_t vramSize, const GSPrimitiveBatch &batch);

    // 12.2409: the same door, for any primitive type. The frame replay has to run the primitives
    // the GPU kernel refuses, on the buffer the GPU is building, in the original order --
    // otherwise the comparison at the end of the frame is between two different draw lists.
    // 12.2488: the BANDED entry. TestDrawPrimitiveLive calls DrawPrimitiveBanded directly and
    // therefore bypasses GSBand::ThePool(), which is why every self-test suite is green at
    // PS2X_RASTER_THREADS=8 while "[band] banded rasteriser ENABLED" never prints under
    // PS2X_GPUPROBE. This one dispatches exactly as DrawPrimitive does, so the pool is exercised.
    // 12.2488: fixed primitives, fixed seed, no guest. Run at N=1 and N=8; hashes must match.
    static void RunBandEquivalenceTest();
    static void TestDrawPrimitiveBanded(uint8_t *vram, uint32_t vramSize,
                                        const GSPrimitiveBatch &batch);
    static void TestDrawPrimitiveLive(uint8_t *vram, uint32_t vramSize,
                                      const GSPrimitiveBatch &batch);

private:
    void ResetUnlocked();
    uint32_t ReadVramUnlocked(uint32_t psm, uint32_t base, uint32_t bw, uint32_t x, uint32_t y) const;
    void WriteVramUnlocked(uint32_t psm, uint32_t base, uint32_t bw, uint32_t x, uint32_t y, uint32_t value);

    void DrawPrimitive(const GSPrimitiveBatch &batch);
    // 12.2265: the primitive dispatch proper, invoked once per row band by GSBand::Pool.
    void DrawPrimitiveBanded(const GSPrimitiveBatch &batch);
    void DrawSprite(const GSPrimitiveBatch &batch);
    void DrawTriangle(const GSPrimitiveBatch &batch);
    void DrawLine(const GSPrimitiveBatch &batch);
    void WritePixel(const GSDrawState &state, int x, int y, int z, uint8_t r, uint8_t g, uint8_t b, uint8_t a, uint8_t fog);
    uint32_t SampleTexture(const GSDrawState &state, float s, float t, float q, uint16_t u, uint16_t v);
    uint32_t LookupCLUT(const GSDrawState &state, uint8_t index, uint32_t cbp, uint8_t cpsm, uint8_t csm, uint8_t csa, uint8_t sourcePsm);

    void PerformLocalToLocalTransfer();
    void PerformLocalToHostTransfer();
    PresentationFrame PresentFromLocalMemory(const GSPresentationRequest &request);
    bool CopyFrameToHostRgba(const GSFrameReg &frame,
                             uint32_t width,
                             uint32_t height,
                             std::vector<uint8_t> &outPixels,
                             bool preserveAlpha,
                             bool useLocalMemoryLayout,
                             bool frameBaseIsPages,
                             uint32_t sourceOriginX,
                             uint32_t sourceOriginY) const;

    using WriteVramFunc = std::function<void(uint8_t *, uint32_t, uint32_t, uint32_t, uint32_t, uint32_t)>;
    using ReadVramFunc = std::function<uint32_t(uint8_t *, uint32_t, uint32_t, uint32_t, uint32_t)>;

    static constexpr size_t kPsmHandlerCount = 1u << 6u;
    mutable std::mutex m_mutex;
    uint8_t *m_vram = nullptr;
    uint32_t m_vramSize = 0;
    std::array<ReadVramFunc, kPsmHandlerCount> m_readVramFuncs{};
    std::array<WriteVramFunc, kPsmHandlerCount> m_writeVramFuncs{};

    GSTransferCommand m_transfer{};
    GSTransferSnapshot m_transferState{};
    std::vector<uint8_t> m_localToHostBuffer;
    size_t m_localToHostReadPos = 0;
};
