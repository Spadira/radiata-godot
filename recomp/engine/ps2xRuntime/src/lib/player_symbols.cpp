// Buttons in the game's texts and windows as the player really has them: chosen on the page Buttons, and drawn as on the controller, or keyboard, used last.
//
// The game draws them in two ways. In texts they are letters of a set of their own (file 26, piece 0: 32 cells of 32 x 32 with 4 bits, 12 of them used), copied
// from the game's memory whenever a text needs one: symbolsGuest writes other pictures there. Round about shops, the status and the lists they are part of the
// sheets with all the little things of a window (file 189, 190, 192), sent to the graphics chip for every picture: symbolsPacket changes them on their way,
// so nothing of ours is ever left in a saved state. Where the player has just what the console had, the game's own pictures stay.
// The place of a button on a sheet and the numbers of the colours used there: kSheets. A sheet is known by a sum over every 97th byte.
#include "runtime/player_symbols.h"
#include "runtime/player_buttons.h"
#include "runtime/player_menu.h"
#include "raylib.h"
#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <mutex>

int rumbleSonyPad();                                            // player_rumble.cpp: 0 none, 1 DualShock 4, 2 DualSense, on the cable or by radio
int boundCode(int action, int column);                          // player_buttons.cpp

namespace
{
enum : char { kTriangle = 1, kCircle, kCross, kSquare, kUp, kRight, kDown, kLeft };
constexpr int kShown = kActRight + 1;                           // actions that can stand in a text or on a sheet

std::atomic<int> s_set{kSymbolsSony}, s_pad{kSymbolsSony}; std::atomic<uint32_t> s_count{0u};      // s_count goes up with every change
std::mutex s_lock; std::array<std::string, kShown> s_labels;

std::string padName(int code, int set, int sony)
{
    static const char *const kSony[] = {"-", "\5", "\6", "\7", "\x08", "\1", "\2", "\3", "\4", "L1", "L2", "R1", "R2", "SELECT", "PS", "START", "L3", "R3"};
    static const char *const kXbox[] = {"-", "\5", "\6", "\7", "\x08", "Y", "B", "A", "X", "LB", "LT", "RB", "RT", "VIEW", "HOME", "MENU", "LS", "RS"};
    static const char *const kSticks[] = {"L\x08", "L\6", "L\5", "L\7", "R\x08", "R\6", "R\5", "R\7"};
    if (code >= 32 && code < 40) return kSticks[code - 32]; if (code < 0 || code > 17) return "-";
    if (set != kSymbolsXbox && sony && code == 13) return sony == 2 ? "CREATE" : "SHARE"; if (set != kSymbolsXbox && sony && code == 15) return "OPTIONS";
    return set == kSymbolsXbox ? kXbox[code] : kSony[code];
}
std::string keyName(int a)
{
    const int code = boundCode(a, kKey) ? boundCode(a, kKey) : boundCode(a, kKey2); if (code == 0) return "-";
    static const std::pair<int, const char *> kShort[] = {{KEY_UP, "\5"}, {KEY_RIGHT, "\6"}, {KEY_DOWN, "\7"}, {KEY_LEFT, "\x08"}, {KEY_SPACE, "SPC"}, {KEY_ENTER, "ENT"}, {KEY_KP_ENTER, "ENT"}, {KEY_TAB, "TAB"}, {KEY_BACKSPACE, "BSP"}, {KEY_LEFT_SHIFT, "LSH"}, {KEY_RIGHT_SHIFT, "RSH"},
        {KEY_LEFT_CONTROL, "LCT"}, {KEY_RIGHT_CONTROL, "RCT"}, {KEY_LEFT_ALT, "LAL"}, {KEY_RIGHT_ALT, "RAL"}, {KEY_INSERT, "INS"}, {KEY_DELETE, "DEL"}, {KEY_PAGE_UP, "PG\5"}, {KEY_PAGE_DOWN, "PG\7"}, {KEY_HOME, "HOM"}, {KEY_END, "END"}, {KEY_CAPS_LOCK, "CAP"}};
    for (const auto &[k, n] : kShort) if (k == code) return n;
    std::string t = boundName(a, boundCode(a, kKey) ? kKey : kKey2); if (t.rfind("Num ", 0) == 0) t = "N" + t.substr(4); if (t.size() > 3) t.resize(3);
    for (char &c : t) if (c >= 'a' && c <= 'z') c -= 32; return t;
}

// A label as a picture of 64 dots height, 0-255.
struct Ink { int w = 0, h = 0; std::vector<uint8_t> px; };
struct Letters { GlyphInfo *g = nullptr; int n = 0, top = 0, bottom = 0; };
const Letters &letters(bool brush)                              // brush: like written by hand, as the sheets of the game are
{
    static const auto load = [](std::initializer_list<const char *> files)
    {
        Letters L; for (const char *f : files)
        {
            std::FILE *in = std::fopen(f, "rb"); if (!in) continue; std::vector<uint8_t> d; uint8_t b[65536]; for (size_t k; (k = std::fread(b, 1, sizeof b, in)) > 0;) d.insert(d.end(), b, b + k); std::fclose(in);
            int codes[224]; for (int i = 0; i < 224; ++i) codes[i] = 32 + i; L.g = LoadFontData(d.data(), (int)d.size(), 88, codes, 224, FONT_DEFAULT); if (!L.g) continue; L.n = 224;
            L.top = L.g['H' - 32].offsetY; L.bottom = L.top + L.g['H' - 32].image.height; break;
        }
        return L;
    };
    static const Letters plain = load({"C:/Windows/Fonts/arialbd.ttf", "C:/Windows/Fonts/segoeuib.ttf"}), hand = load({"C:/Windows/Fonts/segoeprb.ttf", "C:/Windows/Fonts/segoeuib.ttf", "C:/Windows/Fonts/arialbd.ttf"}); return brush ? hand : plain;
}
bool shape(char c, float x, float y)                            // -1 .. 1 both ways, y downwards
{
    const auto line = [&](float ax, float ay, float bx, float by, float w) { const float dx = bx - ax, dy = by - ay, t = std::clamp(((x - ax) * dx + (y - ay) * dy) / (dx * dx + dy * dy), 0.0f, 1.0f); return std::hypot(x - ax - t * dx, y - ay - t * dy) < w; };
    constexpr float w = 0.15f;
    switch (c)
    {
    case kCircle: { const float r = std::hypot(x, y); return r < 0.95f && r > 0.95f - 2.0f * w; }
    case kCross: return line(-0.75f, -0.75f, 0.75f, 0.75f, w * 1.1f) || line(-0.75f, 0.75f, 0.75f, -0.75f, w * 1.1f);
    case kSquare: { const float m = std::max(std::fabs(x), std::fabs(y)); return m < 0.85f && m > 0.85f - 2.0f * w; }
    case kTriangle: return line(0, -0.8f, 0.85f, 0.7f, w) || line(0, -0.8f, -0.85f, 0.7f, w) || line(-0.85f, 0.7f, 0.85f, 0.7f, w);
    case kDown: y = -y; break; case kLeft: std::swap(x, y); break; case kRight: std::swap(x, y); y = -y; break;
    }
    return y > -0.85f && y < 0.75f && std::fabs(x) < (y + 0.85f) * 0.6f;       // an arrow that points up
}
Ink inkOf(const std::string &label, bool brush)
{
    const Letters &L = letters(brush); Ink r; const int high = L.n ? std::max(8, L.bottom - L.top) : 64; int up = 0, low = high, x = 0; struct Part { int x, y, w; const Image *im; char c; }; std::vector<Part> parts;
    for (size_t i = 0; i < label.size(); ++i)
    {
        const uint8_t c = (uint8_t)label[i]; if (i) x += high / 14;
        if (c < 9u) { parts.push_back({x, 0, high, nullptr, (char)c}); x += high; continue; } if (c < 32u || !L.n) continue; const GlyphInfo &g = L.g[c - 32u]; const int y = g.offsetY - L.top;
        parts.push_back({x, y, g.image.width, &g.image, 0}); if (c != '-') { up = std::min(up, y); low = std::max(low, y + g.image.height); } x += g.image.width;
    }
    r.w = x; r.h = low - up; r.px.assign((size_t)r.w * r.h, 0);
    for (const Part &p : parts) for (int j = 0; j < (p.im ? p.im->height : high); ++j) for (int i = 0; i < p.w; ++i)
    {
        const int at = (p.y - up + j) * r.w + p.x + i; if (at < 0 || at >= (int)r.px.size()) continue;
        r.px[at] = p.im ? static_cast<const uint8_t *>(p.im->data)[j * p.im->width + i] : shape(p.c, (i + 0.5f) * 2.0f / high - 1.0f, (j + 0.5f) * 2.0f / high - 1.0f) ? 255 : 0;
    }
    return r;
}

struct Area { int w, h; std::vector<float> v; Area(int W, int H) : w(W), h(H), v((size_t)W * H, 0.0f) {} float &at(int x, int y) { return v[(size_t)y * w + x]; } };
// Lays a label into a box of the area, as big as fits; tall: how many times a dot is higher than wide on the screen. Narrower than it is by a third at most.
void lay(Area &to, const Ink &s, float x0, float y0, float x1, float y1, float tall)
{
    if (s.w == 0) return; float h = y1 - y0, w = h * tall * s.w / s.h; const float room = x1 - x0; if (w > room) { const float k = room / w; w = room; if (k < 0.66f) h *= k / 0.66f; }
    const float X = (x0 + x1 - w) / 2.0f, Y = (y0 + y1 - h) / 2.0f; constexpr int kFine = 8;
    for (int y = std::max(0, (int)Y); y < to.h && y < Y + h; ++y) for (int x = std::max(0, (int)X); x < to.w && x < X + w; ++x)
    {
        int sum = 0; for (int j = 0; j < kFine; ++j) for (int i = 0; i < kFine; ++i)
        { const int sx = (int)std::floor((x + (i + 0.5f) / kFine - X) * s.w / w), sy = (int)std::floor((y + (j + 0.5f) / kFine - Y) * s.h / h); if (sx >= 0 && sy >= 0 && sx < s.w && sy < s.h) sum += s.px[(size_t)sy * s.w + sx]; }
        to.at(x, y) = std::max(to.at(x, y), sum / (255.0f * kFine * kFine));
    }
}

// ---- Sheets
enum Kind { kPointsLeft, kPointsRight, kFrame, kUpright, kWord };      // L1 and R1 stand in triangles; SELECT in a frame; the ring of "O button" on a page that lies on its side; kWord: the name of an entry of the pause menu, 96 x 32, that leads to more now than it did
struct Place { int action; const char *was; Kind kind; int x, y; };
struct Sheet { uint64_t sum; uint32_t w, h; int bits; uint8_t none, rim[4], ramp[8]; std::vector<Place> places; };      // bits: 0 the low half of each byte, 4 the high half, 8 all of it
const std::vector<Sheet> &sheets()                              // rim: a triangle's edge from outside to inside; ramp: from paper to ink (kUpright: from nothing to ink)
{
    static const std::vector<Place> window = {{kActL1, "L1", kPointsLeft, 64, 64}, {kActR1, "R1", kPointsRight, 96, 64}}, ring = {{kActCircle, "\2", kUpright, 136, 44}};
    constexpr uint8_t kNone = 0;
    static const std::vector<Sheet> all = {
        {0xcd74fea07edb5a39u, 256, 256, 0, 8, {6, 10, 10, 12}, {15, 14, 13, 12, 4, 3, 2, 1}, window}, {0xbc451b5cc2661fe9u, 256, 256, 0, 8, {6, 10, 10, 12}, {15, 14, 13, 12, 4, 3, 2, 1}, window},
        {0xbca6684d7f07ac09u, 256, 256, 0, 8, {6, 10, 10, 12}, {15, 14, 13, 12, 4, 3, 2, 1}, window}, {0xa977f85ae3922d39u, 256, 256, 0, 8, {6, 10, 10, 12}, {15, 14, 13, 12, 4, 3, 2, 1}, window},
        {0x4eee2a887d574386u, 512, 256, 4, 5, {10, 12, 12, 13}, {15, 14, 13, 11, 11, 3, 2, 1}, {{kActL1, "L1", kPointsLeft, 192, 160}, {kActR1, "R1", kPointsRight, 224, 160}, {kActSelect, "SELECT", kFrame, 180, 200}, {0, "People", kWord, 256, 96}, {0, "Saves", kWord, 352, 128}}},
        {0x8935da197c8f5f71u, 512, 256, 0, 6, {9, 3, 3, 12}, {15, 14, 13, 12, 12, 2, 2, 1}, {{kActL1, "L1", kPointsLeft, 384, 0}, {kActR1, "R1", kPointsRight, 416, 0}}},
        {0x610b6c896dc3207u, 512, 256, 0, 5, {4, 2, 2, 12}, {15, 14, 13, 12, 11, 2, 2, 1}, {{kActL1, "L1", kPointsLeft, 64, 128}, {kActR1, "R1", kPointsRight, 96, 128}}},
        {0x1e0395a6eff6a4u, 512, 256, 8, 0xBF, {kNone}, {0xBF, 0xC5, 0xA6, 0xC0, 0x9B, 0xB9, 0x9C, 0x75}, ring}, {0x36a0bc9e9698b824u, 512, 256, 8, 0xFD, {kNone}, {0xFD, 0xB3, 0x63, 0x37, 0x2E, 0x1E, 0x12, 0x0B}, ring}};
    return all;
}
struct Dot { uint32_t at; uint8_t keep, now; };
// What changes on a sheet with the labels as they are. Nothing where they are the console's.
std::vector<Dot> change(const Sheet &s, const std::array<std::string, kShown> &labels)
{
    std::vector<Dot> r; const auto dot = [&](int x, int y, int v) { const uint32_t at = (uint32_t)y * s.w + (uint32_t)x; if (s.bits == 8) r.push_back({at, 0u, (uint8_t)v}); else r.push_back({at, (uint8_t)(s.bits ? 0x0F : 0xF0), (uint8_t)(v << s.bits)}); };
    const auto tone = [&](float a) { return s.ramp[std::clamp((int)std::lround(a * 7.0f), 0, 7)]; };
    static const bool s_own = std::getenv("PS2X_OWNMENUS") != nullptr;
    for (const Place &p : s.places)
    {
        if (p.kind == kWord)                                    // brown ink on nothing, a little uneven, as the names beside it (their colours: from the edge of a stroke to its middle)
        {
            if (!s_own) continue; static constexpr uint8_t kInk[8] = {5, 7, 15, 9, 10, 11, 4, 2}, kMiddle[4] = {2, 12, 8, 4}; const Ink word = inkOf(p.was, true); const float wide = std::min(92.0f, 29.0f * 1.2f * word.w / std::max(word.h, 1));
            Area ink(96, 32); lay(ink, word, 2.0f, 2.0f, 2.0f + wide, 31.0f, 1.2f);
            for (int y = 0; y < 32; ++y) for (int x = 0; x < 96; ++x) { const int v = std::clamp((int)std::lround(ink.at(x, y) * 10.0f), 0, 7); dot(p.x + x, p.y + y, v == 7 ? kMiddle[(x * 7 + y * 13 + x * y) >> 1 & 3] : kInk[v]); }
            continue;
        }
        const std::string &t = labels[p.action]; if (t == p.was) continue;
        if (p.kind == kPointsLeft || p.kind == kPointsRight)
        {
            Area ink(32, 32); lay(ink, inkOf(t, false), t.size() > 1 ? 12.0f : 13.0f, t.size() > 1 ? 10.5f : 9.5f, 28.5f, t.size() > 1 ? 21.0f : 22.0f, 1.0f); if (p.kind == kPointsRight) { std::fill(ink.v.begin(), ink.v.end(), 0.0f); lay(ink, inkOf(t, false), 3.5f, t.size() > 1 ? 10.5f : 9.5f, t.size() > 1 ? 20.0f : 19.0f, t.size() > 1 ? 21.0f : 22.0f, 1.0f); }
            for (int y = 0; y < 32; ++y) for (int x = 0; x < 32; ++x)
            {
                const float fx = p.kind == kPointsLeft ? x + 0.5f : 31.5f - x, fy = y + 0.5f; const float slope = 14.5f / 30.0f, in = std::min(31.0f - fx, ((fx - 1.0f) * slope - std::fabs(fy - 15.75f)) / std::sqrt(1.0f + slope * slope));      // how far from the edge
                dot(p.x + x, p.y + y, in < -0.3f ? s.none : in < 0.4f ? s.rim[0] : in < 1.4f ? s.rim[1] : in < 2.2f ? s.rim[2] : in < 3.0f && ink.at(x, y) < 0.1f ? s.rim[3] : tone(ink.at(x, y)));
            }
        }
        else if (p.kind == kFrame)                              // paper all over, the word is a hole in it
        {
            static constexpr uint8_t kPaper[8] = {3, 14, 13, 2, 4, 11, 9, 5}; Area ink(42, 14); lay(ink, inkOf(t, false), 2.0f, 2.0f, 40.0f, 12.5f, 1.0f);
            for (int y = 0; y < 14; ++y) for (int x = 0; x < 42; ++x) dot(p.x + x, p.y + y, kPaper[std::clamp((int)std::lround(ink.at(x, y) * 7.0f), 0, 7)]);
        }
        else
        {
            Area ink(36, 28); lay(ink, inkOf(t, true), t.size() > 2 ? 1.0f : 4.0f, 3.0f, t.size() > 2 ? 35.0f : 32.0f, 24.0f, 1.0f);       // written upwards in the sheet: right is down, up is right
            for (int y = 0; y < 28; ++y) for (int x = 0; x < 36; ++x) dot(p.x + 27 - y, p.y + x, tone(ink.at(x, y)));
        }
    }
    return r;
}

// ---- Signs in texts
constexpr uint32_t kSigns = 12u, kCell = 512u, kTexts = 0x37FE60u; constexpr uint64_t kSignSum = 0x2f6069cde21d52e2u;
constexpr int kSignOf[kSigns] = {kActCircle, kActCross, kActSquare, kActTriangle, kActR1, kActR2, kActL1, kActL2, kActUp, kActDown, kActRight, kActLeft};
constexpr const char *kSignWas[kSigns] = {"\2", "\3", "\4", "\1", "R1", "R2", "L1", "L2", "\5", "\7", "\6", "\x08"};
uint64_t sum(const uint8_t *d, size_t n, size_t step) { uint64_t h = 0xCBF29CE484222325u; for (size_t i = 0; i < n; i += step) h = (h ^ d[i]) * 0x100000001B3u; return h; }

// One cell: a dark plate with a rim, round for the four buttons of an Xbox controller, else like a key.
void sign(uint8_t *to, const std::string &label, int set)
{
    const bool round = set == kSymbolsXbox && label.size() == 1 && std::strchr("ABXY", label[0]); Area ink(32, 32); lay(ink, inkOf(label, false), round ? 7.0f : 3.0f, round ? 10.0f : 10.5f, round ? 25.0f : 29.0f, round ? 19.5f : 19.5f, 2.0f);
    static constexpr uint8_t kWhite[5] = {2, 6, 7, 14, 15}; const uint8_t colour = !round ? 0 : label[0] == 'A' ? 13 : label[0] == 'B' ? 10 : label[0] == 'X' ? 8 : 15; std::memset(to, 0x11, kCell);
    for (int y = 7; y < 23; ++y) for (int x = 0; x < 32; ++x)
    {
        const float fx = std::fabs(x + 0.5f - 16.0f), fy = std::fabs(y + 0.5f - 15.0f) * 2.0f; float in;          // distance to the rim in dots
        if (round) in = 14.0f - std::hypot(fx * 14.0f / 16.0f, fy); else { const float qx = fx - 12.0f, qy = fy - 8.0f; in = 4.0f - std::hypot(std::max(qx, 0.0f), std::max(qy, 0.0f)) - std::min(std::max(qx, qy), 0.0f); }
        const float a = ink.at(x, y); int v = in < 0.0f ? 1 : in < 1.3f ? 5 : 2; if (in >= 1.3f && a > 0.1f) v = colour && colour != 15 ? (a > 0.55f ? colour : a > 0.3f ? 7 : 6) : kWhite[std::clamp((int)std::lround(a * 4.0f), 0, 4)];
        uint8_t &b = to[y * 16 + x / 2]; b = (uint8_t)(x & 1 ? (b & 0x0F) | v << 4 : (b & 0xF0) | v);
    }
}
}

std::string symbolOf(int a, int set) { return set == kSymbolsKeys ? keyName(a) : padName(boundCode(a, kButton), set, set == kSymbolsSony ? rumbleSonyPad() : 0); }
int symbolsNow() { return s_set; }
int symbolsPad() { return s_pad; }
static std::atomic<int> s_used{0}; int symbolsUsed() { return s_used; }

void symbolsFrame()
{
    static const char *const s_test = std::getenv("PS2X_SYMBOLS"); static int s_last = 0; static double s_looked = -10.0;       // 0 = nothing used yet
    if (GetTime() - s_looked > 1.0)                             // what kind of controller it is
    {
        s_looked = GetTime(); int is = 0; for (int g = 0; g < 4; ++g) if (IsGamepadAvailable(g)) { std::string n = GetGamepadName(g); for (char &c : n) if (c >= 'A' && c <= 'Z') c += 32; const bool sony = n.find("dual") != std::string::npos || n.find("ps4") != std::string::npos || n.find("ps5") != std::string::npos || n.find("playstation") != std::string::npos || n.find("sony") != std::string::npos; is = std::max(is, sony ? 2 : 1); }
        // DS4Windows and the like pass a controller of Sony's off as one for the Xbox; the real one is still there
        if (is) s_pad = is == 2 || rumbleSonyPad() ? kSymbolsSony : kSymbolsXbox; if (s_last == 0 && is) s_last = 1; else if (s_last == 1 && !is) s_last = 0;
    }
    static const bool s_log = std::getenv("PS2X_SYMBOLLOG") != nullptr; if (s_log || IsWindowFocused())      // for tests: keys sent to a window behind others
    {
        for (int k = 32; k <= 348; ++k) if (IsKeyDown(k)) { s_last = 2; break; }
        for (int g = 0; g < 4; ++g) if (IsGamepadAvailable(g)) { for (int b = 1; b < 18; ++b) if (IsGamepadButtonDown(g, b)) s_last = 1; for (int x = 0; x < 4; ++x) if (std::fabs(GetGamepadAxisMovement(g, x)) > 0.5f) s_last = 1; }
    }
    s_used = s_last; int set = s_test ? std::atoi(s_test) : playerSetting("symbols", kSymbolsAuto); if (set <= kSymbolsAuto || set >= kSymbolSets) set = s_last == 1 ? (int)s_pad : kSymbolsKeys;
    std::array<std::string, kShown> l; for (int a = 0; a < kShown; ++a) l[a] = symbolOf(a, set);
    std::lock_guard<std::mutex> g(s_lock); if (set != s_set || l != s_labels) { s_set = set; s_labels = l; ++s_count; if (s_log) std::fprintf(stderr, "[symbols] set %d\n", set); }
}

void symbolsGuest(uint8_t *ram)
{
    const auto word = [&](uint32_t a) { uint32_t v; std::memcpy(&v, ram + (a & 0x1FFFFFCu), 4); return v; };
    const uint32_t t = word(kTexts) & 0x1FFFFFFu; if (t < 0x100000u || t > 0x1FF0000u) return; const uint32_t at = word(t + 0xA2Cu) & 0x1FFFFFFu; if (at < 0x100000u || at > 0x1FF0000u) return;
    uint8_t *const cells = ram + at, *const kept = cells + kSigns * kCell; const uint32_t count = s_count; if (count == 0u) return;
    static uint8_t want[kSigns * kCell]; static uint32_t made = 0u; static bool own = false;
    // The game's own pictures are kept in the cells behind them, which it does not use: in a saved state, too, they are there.
    if (count != made && std::memcmp(cells, want, sizeof want) != 0 && sum(cells, sizeof want, 1u) == kSignSum) std::memcpy(kept, cells, sizeof want);
    else if (std::memcmp(cells, want, sizeof want) == 0 && count == made) return;
    if (sum(kept, sizeof want, 1u) != kSignSum) { if (sum(cells, sizeof want, 1u) != kSignSum) return; std::memcpy(kept, cells, sizeof want); }
    if (count != made)
    {
        std::array<std::string, kShown> l; { std::lock_guard<std::mutex> g(s_lock); l = s_labels; } own = false;
        for (uint32_t i = 0; i < kSigns; ++i)
        {
            const std::string &x = l[kSignOf[i]]; uint32_t k = 0; while (k < kSigns && x != kSignWas[k]) ++k;
            if (k < kSigns && s_set != kSymbolsXbox && (s_set != kSymbolsKeys || k >= 8u)) std::memcpy(want + i * kCell, kept + k * kCell, kCell); else if (k >= 8u && k < kSigns) std::memcpy(want + i * kCell, kept + k * kCell, kCell); else sign(want + i * kCell, x, s_set);
        }
        made = count;
    }
    std::memcpy(cells, want, sizeof want);
    // Signs that stand on the screen now have been copied already (Text_Draw 2b8d30: 192 places, their letters at +428, the picture at +404, two places in each byte).
    const uint32_t shown = word(t + 0x404u) & 0x1FFFFFFu; if (shown < 0x100000u || shown + 0x18000u > 0x2000000u) return;
    for (uint32_t i = 0; i < 192u; ++i)
    {
        const uint32_t k = word(t + 0x428u + 8u * i); if (k == ~0u || (k & 0xFFFFu) < 0xC000u || (k & 0x3FFFu) >= kSigns) continue;
        const uint8_t *from = want + (k & 0x3FFFu) * kCell; uint8_t *to = ram + shown + (i % 96u / 16u * 32u) * 512u + i % 16u * 32u; const bool high = i >= 96u;
        for (uint32_t y = 0; y < 32u; ++y, to += 512) for (uint32_t x = 0; x < 32u; ++x) { const uint8_t v = from[y * 16u + x / 2u] >> (x & 1u) * 4u & 15u; to[x] = (uint8_t)(high ? (to[x] & 0x0F) | v << 4 : (to[x] & 0xF0) | v); }
    }
}

const uint8_t *symbolsPacket(const uint8_t *data, uint32_t size)
{
    if (size < 65536u + 16u || s_count == 0u) return data;
    static std::mutex lock; std::lock_guard<std::mutex> g(lock); static std::vector<std::vector<Dot>> dots; static uint32_t made = 0u; static std::vector<uint8_t> copy; bool changed = false;
    if (made != s_count) { made = s_count; std::array<std::string, kShown> l; { std::lock_guard<std::mutex> k(s_lock); l = s_labels; } dots.clear(); for (const Sheet &s : sheets()) dots.push_back(change(s, l)); }
    if (std::all_of(dots.begin(), dots.end(), [](const auto &d) { return d.empty(); })) return data;
    for (uint32_t at = 0; at + 16u <= size;)
    {
        uint64_t tag; std::memcpy(&tag, data + at, 8); at += 16u; const uint32_t n = (uint32_t)tag & 0x7FFFu, kind = (uint32_t)(tag >> 58) & 3u, regs = (uint32_t)(tag >> 60) ? (uint32_t)(tag >> 60) : 16u; if (kind == 0u) { at += n * regs * 16u; continue; } if (kind == 1u) { at += (n * regs * 8u + 15u) & ~15u; continue; }
        const uint32_t bytes = n * 16u; if ((bytes == 65536u || bytes == 131072u) && at + bytes <= size)
        {
            const uint64_t is = sum(data + at, bytes, 97u);
            for (size_t i = 0; i < sheets().size(); ++i)
                if (sheets()[i].sum == is && sheets()[i].w * sheets()[i].h == bytes && !dots[i].empty()) { if (!changed) copy.assign(data, data + size); changed = true; for (const Dot &d : dots[i]) { uint8_t &b = copy[at + d.at]; b = (uint8_t)((b & d.keep) | d.now); } }
        }
        at += bytes;
    }
    return changed ? copy.data() : data;
}
