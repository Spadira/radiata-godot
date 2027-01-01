// Own music. <PS2X_MODS>/<mod>/music/<number>.ogg (or wav, mp3) plays in place of the game's piece of that number; setting "mods" 1.
//
// The game unpacks its music in blocks of 1024 samples and sends each to the sound processor. When a block is finished (Music_FetchSamples, 13a870, calls
// 13ad90) our samples are written over it. So everything else stays the game's: loudness, fading, day and night, echo, when a piece starts and ends.
//
// Which piece: the sound manager [37fe30] (radiata-decomp docs/sound.md). Where in it: our own count; the number of the game's block
// only says where to begin, because a piece can go on from where it was left.
// <number>.txt beside it: "LOOP" or "LOOP END" in seconds: at END (or the file's end) go on at LOOP. Without it the whole file repeats. A piece that the game
// plays only once is silent when ours is over.
#include "runtime/player_guest.h"
#include "raylib.h"
#include <atomic>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <map>
#include <memory>
#include <string>
#include <thread>

int playerSetting(const char *name, int otherwise);     // player_menu.cpp

namespace
{
namespace fs = std::filesystem;
constexpr uint32_t kManager = 0x37FE30u; constexpr size_t kBlock = 1024;
struct Piece { std::atomic<int> state{0}; Wave wave{}; size_t loop = 0, end = 0; ~Piece() { if (wave.data) UnloadWave(wave); } };      // 0 being read, 1 ready, 2 no use
std::map<int, std::shared_ptr<Piece>> s_pieces; std::map<int, fs::path> s_files; bool s_listed = false;

int number(const std::string &s)                        // "012" or "12 my song" = 12
{
    size_t n = 0; while (n < s.size() && s[n] >= '0' && s[n] <= '9') ++n;
    return n == 0 || n > 4 || (n < s.size() && s[n] != ' ' && s[n] != '-' && s[n] != '_') ? -1 : std::atoi(s.substr(0, n).c_str());
}
void list()
{
    s_listed = true; s_files.clear(); static const char *const folder = std::getenv("PS2X_MODS"); if (!folder || !*folder) return; std::error_code no; std::map<std::u8string, fs::path> mods;
    for (auto &m : fs::directory_iterator(folder, no)) if (m.is_directory(no) && m.path().filename().u8string().rfind(u8"off-", 0) != 0) mods[m.path().filename().u8string()] = m.path();
    for (auto &[name, path] : mods)                     // later folders win
        for (auto &f : fs::directory_iterator(path / "music", no))
        {
            const std::string e = f.path().extension().string(); if (e != ".ogg" && e != ".wav" && e != ".mp3") continue;
            const auto stem = f.path().stem().u8string(); const int n = number(std::string(stem.begin(), stem.end())); if (n > 0) s_files[n] = f.path();
        }
    if (!s_files.empty()) std::fprintf(stderr, "[music] %zu own pieces\n", s_files.size());
}
std::shared_ptr<Piece> piece(int n)
{
    if (n <= 0) return nullptr; if (!s_listed) list(); const auto f = s_files.find(n); if (f == s_files.end()) return nullptr;
    auto &p = s_pieces[n]; if (p) return p;
    for (auto i = s_pieces.begin(); s_pieces.size() > 4 && i != s_pieces.end();) i = i->first != n && i->second && i->second->state != 0 ? s_pieces.erase(i) : std::next(i);      // some 40 MB each
    p = std::make_shared<Piece>();
    std::thread([p, path = f->second, n]
    {
        std::string bytes; { std::ifstream in(path, std::ios::binary); bytes.assign(std::istreambuf_iterator<char>(in), {}); }
        if (!bytes.empty()) p->wave = LoadWaveFromMemory(path.extension().string().c_str(), (const unsigned char *)bytes.data(), (int)bytes.size());      // by its content: names may hold any letters
        if (!p->wave.data || p->wave.frameCount < kBlock) { std::fprintf(stderr, "[music] piece %d: this file cannot be read\n", n); p->state = 2; return; }
        WaveFormat(&p->wave, 48000, 16, 2); p->end = p->wave.frameCount; double a = 0, b = 0; std::ifstream t(fs::path(path).replace_extension(".txt"));
        if (t >> a) { if (t >> b && b * 48000 >= kBlock && b * 48000 < p->end) p->end = (size_t)(b * 48000); if (a >= 0 && a * 48000 < p->end - kBlock) p->loop = (size_t)(a * 48000); }
        std::fprintf(stderr, "[music] piece %d ready: %.1f s, from the end back to %.1f s\n", n, p->end / 48000.0, p->loop / 48000.0); p->state = 1;
    }).detach();
    return p;
}
struct Now { int piece; bool once; };
Now playing(const Guest &g)
{
    const uint32_t m = g.word(kManager); if (m < 0x100000u) return {0, false};
    const int next = (int)g.word(m + 0x3Cu), is = (int)g.word(m + 0x50u); const bool starting = g.word(m + 0x68u) == 6u && next >= 0 && next < 3; const int place = starting ? next : is; if (place < 0 || place > 2) return {0, false};
    const uint32_t s = m + 0x14u * place, file = g.word(s + 0x10u), data = file >= 0x100000u ? g.word(file + 0x14u) : 0u;
    return {starting ? (int)g.get<uint16_t>(m + 0x40u) : (int)g.get<uint16_t>(s + 4u), data >= 0x100000u && g.word(data + 0x10u) == g.word(data + 0x14u)};
}
}

// The manager's round, once a picture: a piece that has been ordered is read while the old one fades.
void playerMusicSeen(uint8_t *ram)
{
    const Guest g{ram, nullptr, nullptr};
    static bool on = false; const bool wish = playerSetting("mods", 0) != 0; if (wish != on) { on = wish; s_listed = false; s_pieces.clear(); } if (!on) return;
    const uint32_t m = g.word(kManager); if (m >= 0x100000u && (int)g.word(m + 0x3Cu) >= 0) piece(g.get<uint16_t>(m + 0x40u));
}
// A block is finished: stream + 50 = its samples, 1024 left and then 1024 right; stream + 1c0 = its number in the piece.
void playerMusicBlock(uint8_t *ram, uint32_t stream)
{
    const Guest g{ram, nullptr, nullptr};
    using clock = std::chrono::steady_clock; static int before = 0; static size_t at = 0; static clock::time_point last;
    static const bool log = std::getenv("PS2X_MUSICLOG") != nullptr; const uint32_t to = g.word(stream + 0x50u); const Now now = playing(g); const int frame = (int)g.word(stream + 0x1C0u);
    if (log)
    {
        static int n = 0; if (n < 400) std::fprintf(stderr, "[music] block %d of piece %d%s, frame %d\n", n, now.piece, now.once ? ", once" : "", frame);
        static std::FILE *o = std::fopen(std::getenv("PS2X_MUSICLOG"), "wb"); if (o && n < 400) { int16_t b[2 * kBlock]; for (size_t i = 0; i < 2 * kBlock; ++i) b[i] = g.get<int16_t>(to + 2u * (uint32_t)i); std::fwrite(b, 2, 2 * kBlock, o); std::fflush(o); } ++n;
    }
    if (playerSetting("mods", 0) == 0) return; const auto p = piece(now.piece); if (!p || p->state == 2) { before = 0; return; }
    const auto time = clock::now(); const bool fresh = now.piece != before || time - last > std::chrono::milliseconds(700); last = time; before = now.piece;
    if (fresh) at = frame <= 16 ? 0u : (size_t)(frame - 1) * kBlock;      // a few are unpacked ahead
    int16_t b[2 * kBlock] = {};
    if (p->state == 1)
        for (size_t i = 0; i < kBlock; ++i)
        {
            if (at >= p->end) { if (now.once) break; at = p->loop + (at - p->end) % (p->end - p->loop); }
            const int16_t *s = (const int16_t *)p->wave.data + 2 * at++; b[i] = s[0]; b[kBlock + i] = s[1];
        }
    for (size_t i = 0; i < 2 * kBlock; ++i) g.put<int16_t>(to + 2u * (uint32_t)i, b[i]);
}
