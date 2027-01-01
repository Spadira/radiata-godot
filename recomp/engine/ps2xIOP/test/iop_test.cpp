// Loads the four sound modules and talks to them without the game: iop_test FOLDER_WITH_IRX_FILES
#include "../src/emu/iop_machine.h"
#include <chrono>
#include <cstdio>
#include <fstream>
#include <iterator>
using namespace ps2x::iop::emu;
int main(int argc, char **argv)
{
    IopBus b; int commands = 0; uint64_t heard = 0, frames = 0;
    b.writeEe = [](uint32_t ee, const void *p, uint32_t n) { static int k; if (k++ < 12) { std::printf("  to game %x size %x:", ee, n); for (uint32_t i = 0; i < n / 4 && i < 12; ++i) std::printf(" %x", static_cast<const uint32_t *>(p)[i]); std::printf("\n"); } };
    b.sendCommand = [&](uint32_t cid, uint32_t) { ++commands; (void)cid; };
    b.audio = [&](const int16_t *p, uint32_t n) { frames += n; for (uint32_t i = 0; i < n * 2; ++i) heard += p[i] != 0; };
    b.log = [](const std::string &t) { std::printf("%s\n", t.c_str()); };
    IopMachine m(b);
    for (const char *n : {"04", "05", "06", "07"})
    {
        std::ifstream f(std::string(argv[1]) + "/" + n + ".irx", std::ios::binary);
        std::vector<uint8_t> d((std::istreambuf_iterator<char>(f)), {});
        std::printf("load %s: %d  %s\n", n, m.load(d, n), m.status().c_str());
    }
    auto rpc = [&](uint32_t fn, std::vector<uint32_t> a) { a.resize(16); uint32_t o[16] = {}; const bool ok = m.rpc(0x1234, fn, a.data(), 64, o, 64);
        std::printf("rpc %x: %d ->", fn, ok); for (int i = 0; i < 6; ++i) std::printf(" %x", o[i]); std::printf("   %s\n", m.status().c_str()); };
    rpc(0xe, {});
    for (int i = 2; i < argc; ++i) { std::vector<uint32_t> a; char *q = argv[i]; const uint32_t fn = std::strtoul(q, &q, 16); while (*q) a.push_back(std::strtoul(q + 1, &q, 16)); rpc(fn, a); }
    rpc(9, {});
    const auto t = std::chrono::steady_clock::now();
    for (int i = 0; i < 300; ++i) m.frame();
    std::printf("300 frames: %.2f ms each, commands %d, samples %llu, non-zero %llu  %s\n", std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t).count() / 300,
                commands, (unsigned long long)frames, (unsigned long long)heard, m.status().c_str());
}
