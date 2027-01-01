// gsreplay DUMP.gs OUTPREFIX [threads] [scale] [rounds] [vulkan] [MEMORY.bin] -- draw a PCSX2 dump (uncompressed) and write one PPM per vsync.
// With a scale (1, 2, 4; 0: as the console shows it) the picture comes as in the engine: progressive, that many times finer, drawn by the threads of gs_soft_async.h.
#include "gs_soft_async.h"
#include <algorithm>
#include <chrono>
#include <string>
#include <cstdio>
#include <cstdlib>
#include <cstring>
// Two ways: with a scale (argc > 4) through gs_soft_async.h or the card, exactly as in the engine; without, one renderer alone, which prints
// a checksum of the whole graphics memory after every picture. Two versions of the renderer are equal when these are.
// A dump: 4 bytes, length of the head, head, state of the chip (its memory begins at byte 425), 8 KB of privileged registers, then records:
// 0 packet, 1 vertical blank, 2 read back, 3 the privileged registers again. The two lists of numbers are the order of the registers in the state.
int main(int argc, char **argv)
{
    // LIGHT=<shading><lamps>[<soft shadows>[<shadows from lamps>[<shadows from the sun>]]], for example 121: soft shading, light from lamps and soft shadows with the numbers of a camera indoors, to see what they cost
    if (const char *l = std::getenv("LIGHT"); l && l[0] && l[1]) { gsLight.a = -56.0f; gsLight.b = 9.437e8f; gsLight.across = 960.0f; gsLight.down = 990.0f; for (auto &c : gsLight.room) c = 0.4f; gsLight.shade = l[0] - 48; gsLight.lamps = l[1] - 48; if (l[2]) { gsLight.soft = l[2] - 48; if (l[3]) { gsLight.thrown = l[3] - 48; if (l[4]) { gsLight.sun = l[4] - 48; gsLight.bright = 0.8f; gsLight.to[0] = 0.4f; gsLight.to[1] = -0.8f; gsLight.to[2] = -0.45f; } } } }
    if (argc < 3) return 1;
    std::FILE *f = std::fopen(argv[1], "rb"); if (!f) return 2; std::fseek(f, 0, SEEK_END); std::vector<uint8_t> d(std::ftell(f)); std::fseek(f, 0, SEEK_SET); std::fread(d.data(), 1, d.size(), f); std::fclose(f);
    auto u32 = [&](size_t a) { uint32_t v; std::memcpy(&v, &d[a], 4); return v; }; auto u64 = [&](size_t a) { uint64_t v; std::memcpy(&v, &d[a], 8); return v; };
    if (argc > 4)
    {
        std::vector<uint32_t> memory(1u << 20); size_t p = 8 + u32(4); const size_t st = p, stSize = u32(12); std::memcpy(memory.data(), &d[st + 425], 4u << 20);
        std::unique_ptr<GsGpu> gpu; const GsGpu *card = nullptr;
        if (argc > 6) { std::string why; gpu = GsGpu::make(argv[6], std::max(1, std::atoi(argv[4])), why); if (!gpu) { std::printf("%s: %s\n", argv[6], why.c_str()); return 3; } card = gpu.get(); std::printf("%s\n", card->name().c_str()); }
        GsSoftAsync gs(memory.data(), std::atoi(argv[4]), std::atoi(argv[4]) > 0, std::atoi(argv[3]), std::move(gpu)); const int rounds = argc > 5 ? std::atoi(argv[5]) : 1; int n = 0; std::vector<double> ms;
        static const uint8_t global[] = {0x00, 0x1A, 0x1C, 0x22, 0x3B, 0x3D, 0x44, 0x45, 0x46, 0x49, 0x50, 0xFF, 0x51, 0x52}, ctx[] = {0x18, 0x06, 0x14, 0x08, 0x34, 0x36, 0x40, 0x42, 0x47, 0x4A, 0x4C, 0x4E};
        for (int i = 0; i < 14; ++i) if (global[i] != 0xFF) gs.writeReg(global[i], u64(st + 4 + i * 8));
        for (int c = 0; c < 2; ++c) for (int i = 0; i < 12; ++i) gs.writeReg(ctx[i] + c, u64(st + 124 + (c * 12 + i) * 8));
        for (int round = 0; round < rounds; ++round)
        {
            p = st + stSize; std::vector<uint8_t> priv(&d[p], &d[p] + 8192); p += 8192; auto t0 = std::chrono::steady_clock::now();
            while (p < d.size())
            {
                const uint8_t t = d[p++];
                if (t == 0) { const uint32_t s = u32(p + 1); gs.packet(&d[p + 5], s); p += 5 + s; } else if (t == 2) p += 4; else if (t == 3) { std::memcpy(priv.data(), &d[p], 8192); p += 8192; }
                else if (t == 1)
                {
                    ++p; auto r = [&](int a) { uint64_t v; std::memcpy(&v, &priv[a], 8); return v; }; const int k = n++; const bool write = round == rounds - 1; char name[512]; std::snprintf(name, sizeof name, "%s_%d.ppm", argv[2], k);
                    gs.present({r(0), r(0x20), r(0x70), r(0x80), r(0x90), r(0xA0), r(0xE0)}, [write, file = std::string(name)](const GsSoft::Stats &, std::vector<uint32_t> &px, int w, int h) {
                        if (!write) return; if (std::FILE *o = std::fopen(file.c_str(), "wb")) { std::fprintf(o, "P6\n%d %d\n255\n", w, h); std::vector<uint8_t> rgb; for (uint32_t v : px) { rgb.push_back((uint8_t)v); rgb.push_back((uint8_t)(v >> 8)); rgb.push_back((uint8_t)(v >> 16)); } std::fwrite(rgb.data(), 1, rgb.size(), o); std::fclose(o); } });
                    gs.sync(); const auto t1 = std::chrono::steady_clock::now(); if (!write) ms.push_back(std::chrono::duration<double, std::milli>(t1 - t0).count()); t0 = std::chrono::steady_clock::now();
                }
                else break;
            }
        }
        gs.sync().vram(); if (argc > 7) if (std::FILE *o = std::fopen(argv[7], "wb")) { std::fwrite(memory.data(), 4, memory.size(), o); std::fclose(o); }
        if (card) { const auto &c = card->counts; std::printf("draws %llu (alone %llu), prims %llu, tiles %llu, puts %llu, copies %llu, reads %llu (%llu pages), pages sent %llu\n", (unsigned long long)c.draws, (unsigned long long)c.alone, (unsigned long long)c.prims, (unsigned long long)c.pairs, (unsigned long long)c.puts, (unsigned long long)c.copies, (unsigned long long)c.reads, (unsigned long long)c.readPages, (unsigned long long)c.sentPages); }
        uint64_t sum = 1469598103934665603ull; for (uint32_t v : memory) sum = (sum ^ v) * 1099511628211ull; std::printf("mem %016llx\n", (unsigned long long)sum);
        if (!ms.empty()) { double all = 0; for (double v : ms) all += v; std::sort(ms.begin(), ms.end()); std::printf("%d presents, %.1f ms each, slowest %.1f\n", (int)ms.size(), all / ms.size(), ms.back()); } return 0;
    }
    GsSoft gs(argc > 3 ? std::atoi(argv[3]) : 0); size_t p = 8 + u32(4); const size_t st = p, stSize = u32(12);
    std::memcpy(gs.vram(), &d[st + 425], 4u << 20);
    static const uint8_t global[] = {0x00, 0x1A, 0x1C, 0x22, 0x3B, 0x3D, 0x44, 0x45, 0x46, 0x49, 0x50, 0xFF, 0x51, 0x52};
    static const uint8_t ctx[] = {0x18, 0x06, 0x14, 0x08, 0x34, 0x36, 0x40, 0x42, 0x47, 0x4A, 0x4C, 0x4E};
    for (int i = 0; i < 14; ++i) if (global[i] != 0xFF) gs.writeReg(global[i], u64(st + 4 + i * 8));
    for (int c = 0; c < 2; ++c) for (int i = 0; i < 12; ++i) gs.writeReg(ctx[i] + c, u64(st + 124 + (c * 12 + i) * 8));
    p = st + stSize; std::vector<uint8_t> priv(&d[p], &d[p] + 8192); p += 8192; int n = 0; double total = 0.0; auto t0 = std::chrono::steady_clock::now();
    while (p < d.size())
    {
        const uint8_t t = d[p++];
        if (t == 0) { const uint32_t s = u32(p + 1); gs.packet(&d[p + 5], s); p += 5 + s; }
        else if (t == 2) p += 4;
        else if (t == 3) { std::memcpy(priv.data(), &d[p], 8192); p += 8192; }
        else if (t == 1)
        {
            ++p; auto r = [&](int a) { uint64_t v; std::memcpy(&v, &priv[a], 8); return v; };
            gs.flush(); const double ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t0).count(); total += ms;
            std::vector<uint32_t> px; int w, h; gs.present({r(0), r(0x20), r(0x70), r(0x80), r(0x90), r(0xA0), r(0xE0)}, px, w, h);
            // a checksum of the whole graphics memory, to compare two versions of the renderer or two numbers of threads
            { uint64_t sum = 1469598103934665603ull; const uint32_t *m = gs.vram(); for (int i = 0; i < 1 << 20; ++i) sum = (sum ^ m[i]) * 1099511628211ull; std::printf("mem %016llx\n", (unsigned long long)sum); }
            char name[512]; std::snprintf(name, sizeof name, "%s_%d.ppm", argv[2], n);
            if (std::FILE *o = std::fopen(name, "wb")) { std::fprintf(o, "P6\n%d %d\n255\n", w, h); std::vector<uint8_t> rgb; for (uint32_t v : px) { rgb.push_back((uint8_t)v); rgb.push_back((uint8_t)(v >> 8)); rgb.push_back((uint8_t)(v >> 16)); } std::fwrite(rgb.data(), 1, rgb.size(), o); std::fclose(o); }
            std::printf("vsync %d: %dx%d %.1f ms, prims %llu flushes %llu (palette %llu, transfer %llu, target %llu, drawn texture %llu, drawing on texture %llu) pixels %llu\n", n, w, h, ms, (unsigned long long)gs.stats.prims, (unsigned long long)gs.stats.flushes, (unsigned long long)gs.stats.why[0], (unsigned long long)gs.stats.why[1], (unsigned long long)gs.stats.why[2], (unsigned long long)gs.stats.why[3], (unsigned long long)gs.stats.why[4], (unsigned long long)gs.stats.pixels); gs.stats = {}; ++n; t0 = std::chrono::steady_clock::now();
        }
        else { std::printf("bad record %d\n", t); break; }
    }
    std::printf("%d frames, %.1f ms each\n", n, n ? total / n : 0.0);
}
