// The bridge to Godot (radiata-godot, docs/bridge.md): once per vertical blank the room, the camera and the pose of every figure go out as UDP packets
// to this PC. Nothing in the game changes. Only with PS2X_BRIDGE=<port>; 5317 is the one Godot listens on.
//
// A loaded figure or room is an object of type 158150: +14 its file, +18 a table with 16 bytes per node (+8 the node's object), +1c its scene tree + 10,
// +20 four bytes before the number of nodes. A node's object has its finished matrix in the room at +d0. If it has a mesh: at +6c 59 set when it is
// not in this picture (f_001f3da0 decides), at +60 when it is drawn (0 solid, from 10 on flat on the screen), and
// at +300 four floats its corners are multiplied with: colour and opacity (a wall in front of the camera is faded with the last one).
//
// Particles (halos, fire, dust, spells) are drawn by carriers, objects of type 157a80. A carrier writes a list of what is to be drawn, in blocks: +10 elements,
// +14 size in 16 bytes, +18 elements per particle (a trail has several), then per element place, colour, and turn / width / height / number of the frame.
// +a90 two lists, used in turns (+ae9 the next one), +ab0 their blocks, +618 the frames (corners, part of the picture, tint; 80 bytes each from +c0 on),
// +620 the picture, +750 how it is blended, +aea lit by the room and in the fog, +aed kind (0 points, 2 lines, 3 pictures, 4 streaks, 5 bends what is behind).
//
// The function that builds them (f_0023a480) names each new one; a look through the whole memory every quarter of a second finds those of a loaded state.
#include "ps2_runtime.h"
#include <winsock2.h>
#include <algorithm>
#include <array>
#include <chrono>
#include <cmath>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <vector>

namespace
{
constexpr uint32_t kRam = 0x2000000u, kScene = 0x158150u, kCarrier = 0x157A80u, kCaster = 0x157F60u, kFlat = 0x157E50u, kFace = 0x150DB0u, kGlow = 0x150A80u, kFocus = 0x14F8E0u, kFlare = 0x150540u, kMosaic = 0x15F980u, kTrail = 0x156A60u, kTrace = 0x1582C0u, kRoom = 0x37FE78u;
struct Known { uint32_t at, file, tree, size, crc; };
std::vector<Known> s_known; std::vector<uint32_t> s_carriers, s_flares, s_mosaics, s_trails; struct Mark { uint32_t at, size, crc; }; std::vector<Mark> s_marks; std::vector<uint32_t> s_new; SOCKET s_socket = INVALID_SOCKET; sockaddr_in s_to{};
uint32_t s_glow = 0u, s_focus = 0u;

int port() { static const int n = [] { const char *e = std::getenv("PS2X_BRIDGE"); return e ? std::atoi(e) : 0; }(); return n; }
bool good(uint32_t a, uint32_t bytes) { return a >= 0x100000u && a < kRam && bytes <= kRam - a; }
uint32_t word(const uint8_t *ram, uint32_t a) { uint32_t v = 0u; if (good(a, 4u)) std::memcpy(&v, ram + a, 4u); return v; }

uint32_t crc32(const uint8_t *p, size_t n)
{
    static const auto table = [] { std::array<uint32_t, 256> t{}; for (uint32_t i = 0; i < 256u; ++i) { uint32_t c = i; for (int k = 0; k < 8; ++k) c = c & 1u ? 0xEDB88320u ^ (c >> 1) : c >> 1; t[i] = c; } return t; }();
    uint32_t c = ~0u; while (n--) c = table[(c ^ *p++) & 255u] ^ (c >> 8); return ~c;
}

void add(const uint8_t *ram, uint32_t at)
{
    const uint32_t file = word(ram, at + 0x14u), tree = word(ram, at + 0x1Cu) - 0x10u;
    if (word(ram, at) != kScene || !good(file, 16u) || !good(tree, 16u) || std::memcmp(ram + tree, "FSS", 4) != 0) return;
    const uint32_t size = word(ram, tree + 4u) + 16u; if (size > 0x100000u || !good(tree, size)) return;
    for (Known &k : s_known) if (k.at == at) { if (k.file != file || k.tree != tree || k.size != size) k = {at, file, tree, size, crc32(ram + tree, size)}; return; }
    s_known.push_back({at, file, tree, size, crc32(ram + tree, size)});
}

template <class T> void put(std::vector<char> &b, T v) { const size_t n = b.size(); b.resize(n + sizeof v); std::memcpy(b.data() + n, &v, sizeof v); }
void copy(std::vector<char> &b, const uint8_t *p, size_t n) { b.insert(b.end(), p, p + n); }
// Depth of field (f_001cd740, f_001cbcc0, f_001c91c0): up to five layers, 0 to 2 behind the focus, 3 and 4 before it. Packet RDB1, laid out in tools/bridge.py.
bool blur(std::vector<char> &b, const uint8_t *ram, uint32_t o, uint32_t picture)
{
    if (word(ram, o) != kFocus || ram[o + 0x9Cu] == 0u || ram[o + 0xACu] == 0u) return false;
    uint32_t camera = word(ram, o + 0x5E8u), n = 0u; if (camera == 0u) camera = word(ram, word(ram, 0x37F268u) + 0x94u);
    if (!good(camera, 0x330u)) return false;
    b.clear(); copy(b, reinterpret_cast<const uint8_t *>("RDB1"), 4); put(b, picture); put(b, n); copy(b, ram + camera + 0x328u, 8u);
    for (uint32_t i = 0; i < 5u; ++i)
    {
        const uint32_t at = o + 0x4D0u + 0x38u * i; const bool far_ = i < 3u; uint16_t width; std::memcpy(&width, ram + at + 0x18u, 2u);
        if (word(ram, o + (far_ ? 0x4C8u : 0x4CCu)) == 0u || word(ram, at) == 0u || width == 0u) continue;
        copy(b, ram + o + (far_ ? 0x6D8u : 0x6D4u), 4u); copy(b, ram + at + 8u, 4u); copy(b, ram + o + (far_ ? 0x6DCu : 0x4B0u), 4u); copy(b, ram + at + 0xCu, 12u);
        put(b, far_ ? float(word(ram, at + 0x34u)) : 0.0f); put(b, float(width)); copy(b, ram + at + 0x24u, 8u); put(b, float(ram[at + 0x1Du]) / 64.0f); put(b, float(ram[at + 0x1Fu]) / 128.0f); ++n;
    }
    std::memcpy(b.data() + 8, &n, 4u); return n != 0u;
}
// +d0 and +90 of a bone. The game leaves out what only the skin needs (arms and ears of a large speaking figure) and works that out while it draws. From the parent
// (+208), the bone's place (+20), turn (+30) and size (+40); +90 has the offset of the bone's box (+110) on top.
constexpr uint32_t kNode = 0x14F970u;
constexpr float kStill[12] = {1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0};
bool untouched(const uint8_t *ram, uint32_t o) { return word(ram, o) == kNode && good(o, 0x230u) && std::memcmp(ram + o + 0x90u, kStill, 48u) == 0 && good(word(ram, o + 0x208u), 0x230u); }
void onto(const float *p, const float *q, float *r)
{
    for (int i = 0; i < 3; ++i) for (int j = 0; j < 4; ++j) r[i * 4 + j] = p[i * 4] * q[j] + p[i * 4 + 1] * q[4 + j] + p[i * 4 + 2] * q[8 + j] + (j == 3 ? p[i * 4 + 3] : 0.0f);
}
void chain(const uint8_t *ram, uint32_t o, float *own, float *skin, int deep = 0)
{
    if (!untouched(ram, o) || deep > 63) { std::memcpy(own, ram + o + 0xD0u, 48u); std::memcpy(skin, ram + o + 0x90u, 48u); return; }
    float above[12], rest[12], t[3], q[4], s[3], box[12]; chain(ram, word(ram, o + 0x208u), above, rest, deep + 1);
    std::memcpy(t, ram + o + 0x20u, 12u); std::memcpy(q, ram + o + 0x30u, 16u); std::memcpy(s, ram + o + 0x40u, 12u); std::memcpy(box, ram + o + 0x110u, 48u);
    const float x = q[0], y = q[1], z = q[2], w = q[3];
    const float l[12] = {(1 - 2 * (y * y + z * z)) * s[0], 2 * (x * y + z * w) * s[1], 2 * (x * z - y * w) * s[2], t[0], 2 * (x * y - z * w) * s[0], (1 - 2 * (x * x + z * z)) * s[1], 2 * (y * z + x * w) * s[2], t[1],
                         2 * (x * z + y * w) * s[0], 2 * (y * z - x * w) * s[1], (1 - 2 * (x * x + y * y)) * s[2], t[2]};
    onto(above, l, own); onto(own, box, skin);
}
bool meshed(const uint8_t *ram, uint32_t o) { const uint32_t type = word(ram, o); return type == 0x157B70u || type == 0x157F60u || type == 0x157E50u || type == 0x152D80u; }
// What an object of order 10 is seen with instead of the room's camera: its view (+80, type 14e440; +4 the camera), or 0: the black bars, the large speaking figures.
uint32_t view(const uint8_t *ram, uint32_t o)
{
    if (!meshed(ram, o) || ram[o + 0x60u] != 10u || (ram[o + 0x6Cu] & 0x59) != 0) return 0u;
    const uint32_t v = word(ram, o + 0x80u); return good(v, 0x1000u) && word(ram, v) == 0x14E440u && good(word(ram, v + 4u), 0x1000u) ? v : 0u;
}
// The part of the picture it may fill: large speakers in fights are cut off at the edge of their frame (+848: a pass of type 152880, its edges at +a4).
struct Clip { uint32_t view; float edge[4]; };
void clip(const uint8_t *ram, uint32_t o, uint32_t v, std::vector<Clip> &all)
{
    const uint32_t p = word(ram, o + 0x848u); if (!good(p, 0xC0u) || word(ram, p) != 0x152880u || word(ram, p + 0x90u) != 0x1528F4u) return;
    for (const Clip &c : all) if (c.view == v) return;
    const uint32_t left = word(ram, p + 0xA4u), top = word(ram, p + 0xA8u), right = word(ram, p + 0xACu), bottom = word(ram, p + 0xB0u);
    if (left <= right && right < 576u && top <= bottom && bottom < 416u) all.push_back({v, {float(left), float(top), float(right + 1u), float(bottom + 1u)}});
}
bool partial(const uint8_t *ram, uint32_t p)                          // a colour player that only counts for some batches of its mesh: +1c how many batches, +24 one bit for each
{
    const uint32_t n = word(ram, p + 0x1Cu), at = word(ram, p + 0x24u); if (n == 0u || n >= 4096u || !good(at, 0x200u)) return false;
    for (uint32_t k = 0u; k < n; ++k) if ((ram[at + k / 8u] >> (k % 8u) & 1) == 0) return true;
    return false;
}
bool tint(std::vector<char> &b, const uint8_t *ram, uint32_t o, bool every = false)      // every: also what only counts for some batches; true if there is such a thing. Red, green, blue, opacity; 64 = 1 (lit windows at night have 3.5)
{
    const bool colour = meshed(ram, o), hidden = colour && ((ram[o + 0x6Cu] & 0x59) != 0 || (ram[o + 0x60u] >= 10 && view(ram, o) == 0u));
    float v[4] = {1.0f, 1.0f, 1.0f, 1.0f}; if (colour) std::memcpy(v, ram + o + 0x300u, 16u);
    bool some = false;
    if (colour)                                                      // the sky, stars, clouds and shadows also have curves over the time of day: list at +5a8
        for (uint32_t p = word(ram, o + 0x5A8u), k = 0u; k < 16u && p != o + 0x5A4u && good(p, 0x50u); p = word(ram, p + 4u), ++k)
            if (word(ram, p) == 0x152570u) { if (partial(ram, p)) { some = true; if (!every) continue; } float c[4]; std::memcpy(c, ram + p + 0x40u, 16u); for (int i = 0; i < 4; ++i) v[i] *= c[i]; }
    for (const float f : v) b.push_back(hidden ? char(0) : char(uint8_t((f > 0.0f ? (std::min)(f, 3.98f) : 0.0f) * 64.0f + 0.5f)));      // not a number = 0
    return some && !hidden;
}
float real(const uint8_t *ram, uint32_t a) { float f = 0.0f; if (good(a, 4u)) std::memcpy(&f, ram + a, 4u); return f; }
// The simple body in a figure that throws its shadow (type 157f60): stretched away from each light of the list at +830 (+7e0 how many, +7e8 the lights) down to
// the plane at +820; +56c how strong. A light: +240 its place, +250 its direction, +294 & 3 = the place counts.
bool shade(std::vector<char> &b, const uint8_t *ram, uint32_t o, uint32_t picture, uint32_t figure, uint32_t node)
{
    const bool flat = word(ram, o) == kFlat;
    const uint32_t lights = word(ram, o + (flat ? 0x838u : 0x830u)); if ((ram[o + 0x6Cu] & 0x59) != 0 || !good(o, 0x850u) || !good(lights, 0x800u)) return false;
    b.clear(); copy(b, reinterpret_cast<const uint8_t *>("RDS1"), 4); for (const uint32_t v : {picture, figure, node, 0u}) put(b, v);
    uint32_t all = 0u;
    if (flat)       // the second kind (157e50: monsters, animals, some people) is pressed flat and drawn like a mesh: f_00216b50, f_00216390. Only the strongest light of its owner
    {               // (+838; +7e4 on or off, +808 strengths); the plane is at +850. 2 more in the fourth number: the body's own opacity counts too.
        uint32_t e = 0u; float best = 0.0f;
        if ((ram[lights + 0x6Cu] & 0x59) != 0 || !good(lights, 0x820u) || !good(o, 0x860u)) return false;
        for (uint32_t i = 0; i < (std::min)(word(ram, lights + 0x7E0u), 4u); ++i)
        {
            const float w = real(ram, lights + 0x808u + 4u * i);
            if (ram[lights + 0x7E4u + i] != 0 && w > best) { best = w; e = word(ram, lights + 0x7E8u + 4u * i); }
        }
        if (!good(e, 0x300u)) return false;
        const bool point = (word(ram, e + 0x294u) & 3u) != 0u; all = 1u;
        copy(b, ram + e + (point ? 0x240u : 0x250u), 12u); put(b, point ? 3.0f : 2.0f); copy(b, ram + o + 0x850u, 16u); copy(b, ram + o + 0x56Cu, 4u);
    }
    else for (uint32_t i = 0; i < (std::min)(word(ram, lights + 0x7E0u), 4u); ++i)
    {
        const uint32_t e = word(ram, lights + 0x7E8u + 4u * i); if (!good(e, 0x300u)) continue;
        const bool point = (word(ram, e + 0x294u) & 3u) != 0u;
        copy(b, ram + e + (point ? 0x240u : 0x250u), 12u); put(b, point ? 1.0f : 0.0f); copy(b, ram + o + 0x820u, 16u); copy(b, ram + o + 0x56Cu, 4u); ++all;
    }
    std::memcpy(b.data() + 16, &all, 4u); return all != 0u;
}
uint32_t mark(const uint8_t *ram, uint32_t at, uint32_t size)        // CRC-32 of a picture, worked out once per look through the memory
{
    for (const Mark &k : s_marks) if (k.at == at && k.size == size) return k.crc;
    s_marks.push_back({at, size, crc32(ram + at, size)}); return s_marks.back().crc;
}
bool particles(std::vector<char> &b, const uint8_t *ram, uint32_t c, uint32_t picture)
{
    const uint8_t kind = ram[c + 0xAEDu];
    if (word(ram, c) != kCarrier || (ram[c + 0x6Cu] & 0x59) != 0 || ram[c + 0x60u] >= 10 || kind > 6 || kind == 5) return false;
    const uint32_t of = ram[c + 0xAF2u] ? word(ram, c + 0xAD8u) : c;      // one carrier can show the particles of another
    if (!good(of, 0xB00u) || !good(word(ram, of + 0xA80u), 16u)) return false;
    const uint32_t turn = (ram[of + 0xAE9u] & 1u) ^ 1u, blocks = (std::min)(word(ram, of + 0xAB0u + 4u * turn), 64u), frames = word(ram, c + 0x618u);
    uint32_t q = word(ram, of + 0xA90u + 4u * turn) + 0x20u, crc = 0u, r = c + 0x620u;
    if (frames != 0u)
    {
        if (!good(frames, 0x10000u)) return false;
        if ((word(ram, r + 4u) & 0xFFFFu) == 1u) r = word(ram, r + 0x20u);
        uint32_t h = word(ram, r + 0x28u); if (h == 0u) h = r + 0x40u;
        if (!good(r, 0x50u) || !good(h, 16u) || std::memcmp(ram + h - 16u, "FIS", 4) != 0) return false;
        const uint32_t size = word(ram, h - 12u); if (size > 0x100000u || !good(h, size)) return false;
        crc = mark(ram, h, size);
    }
    float m[12]; std::memcpy(m, ram + c + 0x90u, sizeof m);
    b.clear(); copy(b, reinterpret_cast<const uint8_t *>("RDP1"), 4); for (const uint32_t v : {picture, c, crc}) put(b, v);
    b.push_back(char(kind)); b.push_back(frames != 0u ? char(ram[c + 0x750u]) : char(0x48)); b.push_back(char((ram[c + 0xAEAu] != 0u ? 1 : 0) + (ram[c + 0x60u] == 7u ? 2 : 0))); b.push_back(1); put(b, 0u);
    uint32_t all = 0u; std::vector<float> deep;
    for (uint32_t i = 0; i < blocks && good(q, 32u + 48u * 48u) && all < 1200u; ++i)
    {
        const uint32_t n = word(ram, q + 16u), size = word(ram, q + 20u); if (n == 0u || n > 48u || size != 2u + 3u * n) break;
        b[19] = char(word(ram, q + 24u));
        for (uint32_t p = q + 32u; p < q + 32u + 48u * n; p += 48u, ++all)
        {
            float v[11], corner[4] = {}, part[4] = {}, k[4] = {1.0f, 1.0f, 1.0f, 1.0f}; std::memcpy(v, ram + p, sizeof v);
            if (frames != 0u && ram[frames] != 0)
            {
                const uint32_t a = frames + 0xC0u + word(ram, p + 44u) % ram[frames] * 80u * ram[frames + 1u]; if (!good(a, 80u)) return false;
                std::memcpy(corner, ram + a, 8u); std::memcpy(corner + 2, ram + a + 16u, 8u); std::memcpy(part, ram + a + 32u, 8u); std::memcpy(part + 2, ram + a + 48u, 8u); std::memcpy(k, ram + a + 64u, 16u);
            }
            for (int j = 0; j < 3; ++j) put(b, m[j * 4] * v[0] + m[j * 4 + 1] * v[1] + m[j * 4 + 2] * v[2] + m[j * 4 + 3]);
            if (kind == 6)                           // leaves: turned, tilted out of the picture, one size for both ways (vector program at 351680); the size is not in the depth
            {
                const double tilt = v[9]; const float size6 = v[10];
                deep.push_back(float(corner[1] * std::sin(tilt))); deep.push_back(float(corner[3] * std::sin(tilt))); v[9] = size6; v[10] = float(size6 * std::cos(tilt));
            }
            put(b, v[8]); for (int j = 0; j < 4; ++j) put(b, corner[j] * v[9 + (j & 1)]);
            for (const float f : part) put(b, f);
            for (int j = 0; j < 4; ++j) { const float f = v[4 + j] * k[j]; b.push_back(char(uint8_t(f > 0.0f ? (std::min)(f, 255.0f) : 0.0f))); }
        }
        q += size * 16u;
    }
    for (const float f : deep) put(b, f);
    std::memcpy(b.data() + 20, &all, 4u); return all != 0u;
}
// Where a spell or weapon has just been (f_003144e0, f_00313a40): a ring of places of both edges, the newest at +38; colour, blend and picture from the finished band.
bool trail(std::vector<char> &b, const uint8_t *ram, uint32_t o, uint32_t picture)
{
    if (word(ram, o) != kTrail || (ram[o + 0x6Cu] & 0x59) != 0 || ram[o + 0x60u] >= 10) return false;
    const auto half = [ram](uint32_t a) { return uint32_t(ram[a]) | uint32_t(ram[a + 1u]) << 8; };
    const uint32_t band = word(ram, o + 0x820u), rec = word(ram, o + 0x824u); if (!good(band, 0xD0u) || !good(rec, 0x70u) || word(ram, rec) != kTrace) return false;
    const uint32_t places = word(ram, rec + 0x30u), used = word(ram, rec + 0x34u), n = word(ram, rec + 0x58u), ring = word(ram, rec + 0x5Cu), start = half(rec + 0x38u), head = word(ram, band + 0x28u) + 0x60u;
    if (n == 0u || n >= ring || ring > 256u || start >= ring || !good(places, ring * 32u) || !good(used, ring) || !good(head, 0x800u) || word(ram, head) != 0x6D078000u) return false;
    const uint32_t colour = head + half(head + 0x1Eu); if (!good(colour, 8u) || ram[colour + 3u] != 160u) return false;      // the first corner is always this strong
    uint32_t crc = 0u, count = 0u; const uint32_t h = word(ram, band + 0x7Cu) != 0u ? word(ram, band + 0xA4u) : 0u;
    if (h != 0u) { if (!good(h, 16u) || std::memcmp(ram + h - 16u, "FIS", 4u) != 0 || !good(h, word(ram, h - 12u))) return false; crc = mark(ram, h, word(ram, h - 12u)); }
    b.clear(); copy(b, reinterpret_cast<const uint8_t *>("RDT1"), 4); for (const uint32_t v : {picture, o, crc}) put(b, v);
    copy(b, ram + colour, 3u); copy(b, ram + head + 0x60u, 1u); copy(b, ram + colour + 4u, 3u); b.push_back(0); copy(b, ram + o + 0x300u, 16u); put(b, n); put(b, 0u);
    for (; count <= n; ++count)
    {
        const uint32_t k = (start + count) % ring; if (ram[used + k] == 0u) break;
        for (uint32_t j = 0; j < 2u; ++j) for (uint32_t i = 0; i < 3u; ++i)
        {
            const uint32_t v = places + k * 32u + j * 16u, m = o + 0x90u + i * 16u; put(b, real(ram, m) * real(ram, v) + real(ram, m + 4u) * real(ram, v + 4u) + real(ram, m + 8u) * real(ram, v + 8u) + real(ram, m + 12u));
        }
    }
    std::memcpy(b.data() + 44, &count, 4u); return count >= 2u;
}
// The lens flare (f_001dbbe0): where the light is, how strong, and its parts as they lie in memory (+21c, next +8, end +214); worked out and drawn on the other side.
bool flare(std::vector<char> &b, const uint8_t *ram, uint32_t o, uint32_t eye, uint32_t picture)
{
    uint32_t q = word(ram, o + 0x21Cu), n = 0u; if (word(ram, o) != kFlare || (ram[o + 0x6Cu] & 0x59) != 0 || !good(q, 0x40u)) return false;
    const uint32_t test = word(ram, o + 0x240u);
    b.clear(); copy(b, reinterpret_cast<const uint8_t *>("RDL1"), 4); put(b, picture); put(b, o); for (const uint32_t a : {0x9Cu, 0xACu, 0xBCu, 0x22Cu}) copy(b, ram + o + a, 4u);
    copy(b, ram + o + 0x230u, 4u); put(b, good(test, 0x430u) ? real(ram, test + 0x42Cu) : 1.0f); put(b, real(ram, eye + 0x278u) / 512.0f); put(b, -real(ram, eye + 0x280u));
    put(b, (real(ram, eye + 0x2A0u) - real(ram, eye + 0x290u)) / 640.0f); put(b, (real(ram, eye + 0x2A4u) - real(ram, eye + 0x294u)) / 448.0f); put(b, real(ram, eye + 0x244u));
    put(b, uint32_t(ram[o + 0x23Eu] != 0u)); put(b, 0u);
    for (; good(q, 0x48u) && q != o + 0x214u && n < 64u; q = word(ram, q + 8u), ++n)
    {
        const uint32_t type = word(ram, q), kind = type == 0x1504E0u ? 0u : type == 0x150500u ? 1u : type == 0x1504C0u ? 2u : type == 0x150520u ? 3u : 9u; if (kind == 9u) return false;
        const uint32_t rays = kind == 2u ? (std::min)(word(ram, q + 0x1Cu), 64u) : 0u, at = rays != 0u ? word(ram, q + 0x44u) : 0u; if (rays != 0u && !good(at, rays * 68u)) return false;
        put(b, kind); copy(b, ram + q + 0xCu, 4u); put(b, rays); copy(b, ram + q + 0x10u, 48u); if (rays != 0u) copy(b, ram + at, rays * 68u);
    }
    std::memcpy(b.data() + 60, &n, 4u); return true;
}
void send(const std::vector<char> &b) { sendto(s_socket, b.data(), int(b.size()), 0, reinterpret_cast<const sockaddr *>(&s_to), sizeof s_to); }

// Text, bars and menu pictures: one object of type 157cf0 holds every drawing layer: +e0 the list, +f6 how many, +e8 32 bytes per place of a picture (+18 mark 40 = loaded), +ec packets that upload them.
// A layer: +4 settings, +8 drawing (packets, +28 their DMA chain), +c place, +f bit 7 shown. In the chains stand plain commands for the graphics chip; they are read here as the chip would.
struct Piece { uint32_t sum; uint8_t format, row, blend, soft; std::vector<char> corners; };
struct Sheet { uint32_t place, sum; uint64_t quick; uint32_t sentAt; std::vector<uint8_t> all; };
std::deque<std::vector<char>> s_pieces;      // pictures on their way, two pieces with every picture of the game: all at once is more than Windows keeps for whoever listens
std::vector<Sheet> s_sheets; uint32_t s_layers = 0u;
uint64_t both(const uint8_t *p) { uint64_t v; std::memcpy(&v, p, 8); return v; }
uint16_t half(const uint8_t *ram, uint32_t a) { uint16_t v; std::memcpy(&v, ram + a, 2); return v; }

template <class F> void eachPiece(const uint8_t *ram, uint32_t a, F &&use)      // the data of a DMA chain, piece by piece
{
    uint32_t back[8], depth = 0u;
    for (int i = 0; i < 4000; ++i)
    {
        a &= 0x1FFFFF0u; if (a + 16u > kRam) return;
        const uint64_t tag = both(ram + a); const uint32_t size = uint32_t(tag & 0xFFFFu) * 16u, kind = uint32_t(tag >> 28) & 7u, to = uint32_t(tag >> 32) & 0x1FFFFF0u, here = a + 16u, from = kind == 0u || kind == 3u || kind == 4u ? to : here;
        if (size > kRam - from) return;
        if (size != 0u) use(ram + from, size);
        if (kind == 0u || kind == 7u) return;
        if (kind == 6u) { if (depth == 0u) return; a = back[--depth]; }
        else if (kind == 5u) { if (depth == 8u) return; back[depth++] = here + size; a = to; }
        else a = kind == 1u ? here + size : kind == 2u ? to : here;
    }
}

template <class W, class I> void eachWrite(const uint8_t *ram, uint32_t chain, W &&write, I &&image, uint32_t original = 0u)
{
    static std::vector<uint8_t> d; d.clear();
    if (chain == 0u)      // a packet without a finished copy (title of the map): the original, blocks with a head of 16 bytes from +20 to +30
    {
        const uint32_t end = word(ram, original + 0x30u) & 0x1FFFFFFu;
        for (uint32_t a = word(ram, original + 0x20u) & 0x1FFFFFFu; good(a, 16u) && a + 16u < end;) { const uint32_t n = word(ram, a + 4u); if (n == 0u || n > end - a - 16u) break; d.insert(d.end(), ram + a + 16u, ram + a + 16u + n); a += 16u + n; }
    }
    else eachPiece(ram, chain, [](const uint8_t *p, uint32_t n) { d.insert(d.end(), p, p + n); });
    for (size_t q = 0; q + 16u <= d.size();)
    {
        const uint64_t a = both(&d[q]), g = both(&d[q + 8u]); q += 16u;
        const uint32_t n = uint32_t(a & 0x7FFFu), kind = uint32_t(a >> 58) & 3u, r = (a >> 60) != 0u ? uint32_t(a >> 60) : 16u; const size_t size = kind == 0u ? size_t(n) * r * 16u : kind == 1u ? size_t(n) * r * 8u : size_t(n) * 16u;
        if (kind == 0u && (a >> 46 & 1u) != 0u && n != 0u) write(0u, a >> 47 & 0x7FFu);
        if (q + size > d.size()) return;
        if (kind == 0u) for (uint32_t k = 0; k < n * r; ++k, q += 16u)
        {
            const uint64_t x = both(&d[q]), y = both(&d[q + 8u]); const uint32_t t = uint32_t(g >> 4u * (k % r)) & 15u;
            if (t == 14u) write(uint32_t(y & 255u), x);
            else if (t == 1u) write(1u, (x & 255u) | (x >> 32 & 255u) << 8 | (y & 255u) << 16 | (y >> 32 & 255u) << 24);
            else if (t == 3u) write(3u, (x & 0x3FFFu) | (x >> 32 & 0x3FFFu) << 16);
            else if (t == 4u || t == 5u) write(t + ((y >> 47 & 1u) != 0u ? 8u : 0u), (x & 0xFFFFu) | (x >> 32 & 0xFFFFu) << 16);
            else if (t != 15u) write(t, x);
        }
        else if (kind == 1u) { for (uint32_t k = 0; k < n * r; ++k) if (const uint32_t t = uint32_t(g >> 4u * (k % r)) & 15u; t < 14u) write(t, both(&d[q + k * 8u])); q += (size + 15u) & ~size_t(15u); }
        else { image(&d[q], size); q += size; }
    }
}

// The picture of a place: sent when it has changed, and once a second for a Godot that was started later. Returns its checksum, 0 = there is none.
uint32_t sheet(const uint8_t *ram, uint32_t place, uint32_t picture)
{
    uint64_t r[128] = {}; static std::vector<uint8_t> all; all.clear(); uint32_t colours = 0u, across = 16u, wide = 0u, high = 0u; std::vector<uint8_t> pixels, palette;
    eachWrite(ram, ((word(ram, s_layers + 0xECu) + 127u) & ~127u) + place * 0x180u + 0x100u, [&](uint32_t a, uint64_t v) { if (a < 128u) r[a] = v; }, [&](const uint8_t *p, size_t n)
    {
        const uint32_t w = uint32_t(r[0x52] & 0xFFFu), h = uint32_t(r[0x52] >> 32 & 0xFFFu), kind = uint32_t(r[0x50] >> 56) & 63u;
        if (kind == 0u && size_t(w) * h * 4u <= n && w >= 16u) { palette.assign(p, p + size_t(w) * h * 4u); colours = 16u * (std::min)(h, 16u); across = w; }      // menus have some of 32 x 16; what is drawn takes its colours from the left half
        else if (kind == 0x1Bu && size_t(w) * h <= n) { pixels.assign(p, p + size_t(w) * h); wide = w; high = h; }
        else if ((kind == 0x24u || kind == 0x2Cu) && size_t(w) * h / 2u <= n)      // half a byte per pixel, for the lower or the upper half of what is there
        {
            if (wide != w || high != h || pixels.empty()) { pixels.assign(size_t(w) * h, 0u); wide = w; high = h; }
            const int up = kind == 0x2Cu ? 4 : 0;
            for (size_t i = 0; i < pixels.size(); ++i) pixels[i] = uint8_t((pixels[i] & (0xF0 >> up)) | (((p[i / 2u] >> (i % 2u * 4u)) & 15) << up));
        }
    });
    if (colours == 0u || pixels.empty()) return 0u;
    for (uint32_t n = 0; n < colours; ++n) { const uint32_t at = ((n >> 5 << 1 | (n >> 3 & 1u)) * across + ((n & 7u) | (n >> 1 & 8u))) * 4u; if (at + 4u > palette.size()) return 0u; all.insert(all.end(), &palette[at], &palette[at] + 4); }
    all.insert(all.end(), pixels.begin(), pixels.end());
    uint64_t quick = all.size(); for (size_t i = 0; i + 8u <= all.size(); i += 8u) { quick = (quick ^ both(&all[i])) * 0x9E3779B97F4A7C15ull; quick ^= quick >> 29; }
    Sheet *s = nullptr; for (Sheet &x : s_sheets) if (x.place == place) s = &x;
    if (s == nullptr) { s_sheets.push_back({place, 0u, ~quick, picture - 1000u, {}}); s = &s_sheets.back(); }
    const bool other = s->quick != quick, whole = s->all.size() != all.size() || (picture - s->sentAt >= 60u && s_pieces.empty()); if (!other && !whole) return s->sum;
    const uint32_t before = s->sum; if (other) { s->quick = quick; s->sum = crc32(all.data(), all.size()); }
    // Whole when it is new and every second (a packet can get lost), else only the pieces that have changed: the game draws letters into a picture one by one.
    static std::vector<uint32_t> places; places.clear(); for (uint32_t i = 0; i < all.size(); i += 16000u) if (whole || std::memcmp(&all[i], &s->all[i], (std::min)(size_t(16000u), all.size() - i)) != 0) places.push_back(i);
    static std::vector<char> b;
    for (const uint32_t i : places)
    {
        b.clear(); copy(b, reinterpret_cast<const uint8_t *>("RDI1"), 4); for (const uint32_t v : {picture, s->sum, colours, wide, high, uint32_t(all.size()), i, whole ? 0u : before, uint32_t(places.size())}) put(b, v);
        copy(b, &all[i], (std::min)(size_t(16000u), all.size() - i)); s_pieces.push_back(b);
    }
    if (whole) s->sentAt = picture;
    if (other || s->all.size() != all.size()) s->all = all;
    return s->sum;
}

void text(const uint8_t *ram, uint32_t picture)
{
    if (!good(s_layers, 0x100u) || word(ram, s_layers) != 0x157CF0u)
    {
        const uint32_t head = word(ram, 0x37F250u); s_layers = 0u; s_sheets.clear();
        for (uint32_t q = word(ram, head + 8u), i = 0u; i < 5000u && q != head && good(q, 0x100u); q = word(ram, q + 8u), ++i) if (word(ram, q) == 0x157CF0u) { s_layers = q; break; }
        if (s_layers == 0u) return;
    }
    const uint32_t list = word(ram, s_layers + 0xE0u), places = word(ram, s_layers + 0xE8u), n = half(ram, s_layers + 0xF6u); if (!good(list, n * 4u) || !good(places, 256u * 32u)) return;
    static std::vector<Piece> pieces; pieces.clear(); uint32_t last = 255u, sum = 0u; std::vector<std::pair<uint32_t, uint32_t>> known;
    for (uint32_t i = 0; i < n; ++i)
    {
        const uint32_t e = word(ram, list + i * 4u); if (!good(e, 0x14u) || ram[e + 0xFu] < 0x80u) continue;
        if (const uint32_t k = ram[e + 0xCu]; k != 255u && (ram[places + k * 32u + 0x18u] & 0x40u) != 0u) last = k;      // without a loaded picture of its own a layer draws with what was uploaded last
        bool asked = false; uint64_t r[128] = {}; bool set[128] = {};
        for (const uint32_t p : {word(ram, e + 4u), word(ram, e + 8u)})
        {
            const uint32_t chain = good(p, 0x2Cu) ? word(ram, p + 0x28u) : 0u; if (chain == 0u && (!good(p, 0x50u) || ram[p + 0x48u] == 0u)) continue;
            struct Corner { float x, y, u, v; uint32_t tone; }; Corner v[3]; int have = 0;
            const auto write = [&](uint32_t a, uint64_t x)
            {
                if (a >= 128u) return;
                if (a != 4u && a != 5u && a != 12u && a != 13u) { r[a] = x; set[a] = true; if (a == 0u) have = 0; return; }
                const uint32_t how = uint32_t(r[0]), c = how >> 9 & 1u, kind = how & 7u; if (kind < 3u || kind > 6u) return;
                v[have++] = {float(x & 0xFFFFu) / 16.0f - 1760.0f, float(x >> 16 & 0xFFFFu) / 16.0f - 1840.0f, float(r[3] & 0x3FFFu) / 16.0f, float(r[3] >> 16 & 0x3FFFu) / 16.0f, set[1] ? uint32_t(r[1]) : 0x80808080u};
                Corner t[6]; int made = 0;
                if (kind == 6u) { if (have < 2) return; const Corner &l = v[0], &h = v[1]; const Corner q[4] = {{l.x, l.y, l.u, l.v, h.tone}, {h.x, l.y, h.u, l.v, h.tone}, {l.x, h.y, l.u, h.v, h.tone}, h}; for (const int j : {0, 1, 2, 2, 1, 3}) t[made++] = q[j]; have = 0; }
                else { if (have < 3) return; for (const Corner &q : v) t[made++] = q; if (kind == 3u) have = 0; else { if (kind == 4u) v[0] = v[1]; v[1] = v[2]; have = 2; } }
                if (a > 5u) return;
                if ((how & 8u) == 0u) for (int j = 0; j < made; ++j) t[j].tone = t[made - 1].tone;      // one colour for all: the last corner's
                const uint64_t tex = r[6u + c]; const uint8_t format = (how & 16u) != 0u ? uint8_t(tex >> 20 & 63u) : uint8_t(0), row = uint8_t(tex >> 56 & 31u), blend = (how & 64u) != 0u ? uint8_t(set[0x42u + c] ? r[0x42u + c] : 0x44u) : uint8_t(0), soft = uint8_t(r[0x14u + c] >> 5 & 1u);
                if (format != 0u && !asked)
                {
                    asked = true; const auto f = std::find_if(known.begin(), known.end(), [last](const auto &q) { return q.first == last; });
                    if (f != known.end()) sum = f->second; else { sum = last == 255u ? 0u : sheet(ram, last, picture); known.push_back({last, sum}); }
                }
                const uint32_t mine = format != 0u ? sum : 0u;
                if (pieces.empty() || pieces.back().sum != mine || pieces.back().format != format || pieces.back().row != row || pieces.back().blend != blend || pieces.back().soft != soft || pieces.back().corners.size() >= 2400u * 20u) pieces.push_back({mine, format, row, blend, soft, {}});
                copy(pieces.back().corners, reinterpret_cast<const uint8_t *>(t), size_t(made) * sizeof(Corner));
            };
            eachWrite(ram, chain, write, [](const uint8_t *, size_t) {}, p);
        }
    }
    for (int i = 0; i < 2 && !s_pieces.empty(); ++i) { send(s_pieces.front()); s_pieces.pop_front(); }
    static std::vector<char> b; uint32_t count = 0u;
    const auto flush = [&] { if (count != 0u) { std::memcpy(b.data() + 8, &count, 4u); send(b); } b.clear(); copy(b, reinterpret_cast<const uint8_t *>("RDX1"), 4); put(b, picture); put(b, 0u); count = 0u; };
    flush();
    for (const Piece &p : pieces)
    {
        if (b.size() + 12u + p.corners.size() > 60012u) flush();
        put(b, p.sum); for (const uint8_t v : {p.format, p.row, p.blend, p.soft}) b.push_back(char(v)); put(b, uint32_t(p.corners.size() / 20u)); b.insert(b.end(), p.corners.begin(), p.corners.end()); ++count;
    }
    flush();
}
}

void playerBridgeNew(uint32_t scene) { if (port() != 0) s_new.push_back(scene & 0x1FFFFFFFu); }      // it is only being built: looked at with the next picture

void playerBridge(const uint8_t *ram, uint32_t picture)
{
    if (port() == 0 || ram == nullptr) return;
    if (s_socket == INVALID_SOCKET)
    {
        WSADATA w; WSAStartup(MAKEWORD(2, 2), &w); s_socket = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP); if (s_socket == INVALID_SOCKET) return;
        u_long now = 1u; ioctlsocket(s_socket, FIONBIO, &now); int room = 4 << 20; setsockopt(s_socket, SOL_SOCKET, SO_SNDBUF, reinterpret_cast<const char *>(&room), sizeof room);      // never waits
        s_to.sin_family = AF_INET; s_to.sin_port = htons(uint16_t(port())); s_to.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    }
    if (picture % 15u == 0u)
    {
        s_known.clear(); s_carriers.clear(); s_flares.clear(); s_mosaics.clear(); s_trails.clear(); s_glow = 0u; s_focus = 0u; s_marks.clear();                                                                                // the same place may hold another file by now
        for (uint32_t a = 0x100000u; a + 0x24u < kRam; a += 4u) { uint32_t v; std::memcpy(&v, ram + a, 4u); if (v == kScene) add(ram, a); else if (v == kCarrier && good(a, 0xB00u)) s_carriers.push_back(a); else if (v == kFlare && good(a, 0x244u)) s_flares.push_back(a); else if (v == kMosaic && good(a, 0x290u)) s_mosaics.push_back(a); else if (v == kTrail && good(a, 0x828u)) s_trails.push_back(a); else if (v == kFocus && a >= 0x400000u && good(a, 0x730u) && ram[a + 0x9Cu] != 0u && ram[a + 0xACu] != 0u) s_focus = a; else if (v == kGlow && good(a, 0xB0u) && good(word(ram, a + 0x94u), 4u) && good(word(ram, a + 0x98u), 4u)) s_glow = a; }
    }
    for (const uint32_t a : s_new) add(ram, a);
    s_new.clear();

    const uint32_t room = word(ram, kRoom), camera = word(ram, room + 0x1514u), eye = word(ram, camera + 0x10u), target = word(ram, camera + 0x14u);
    if (!good(room, 0x1600u) || !good(eye, 0x600u) || !good(target, 0x100u)) return;
    static std::vector<char> b; static std::vector<uint32_t> nodes; uint32_t sent = 0u;
    struct Part { uint32_t at, whose, node; }; static std::vector<Part> parts; parts.clear();      // everything see-through, for its order
    static std::vector<std::pair<uint32_t, uint32_t>> views; static std::vector<Clip> clips; clips.clear(); views.clear();      // view, figure
    for (const uint32_t c : s_carriers) parts.push_back({c, c, ~0u});
    for (const uint32_t c : s_trails) parts.push_back({c, c, ~0u});
    for (const Known &k : s_known)
    {
        const uint32_t table = word(ram, k.at + 0x18u), n = word(ram, word(ram, k.at + 0x20u) + 4u);
        if (word(ram, k.at) != kScene || word(ram, k.at + 0x14u) != k.file || word(ram, k.at + 0x1Cu) != k.tree + 0x10u || n == 0u || n > 1200u || !good(table, n * 16u)) continue;
        nodes.resize(n); bool whole = true; for (uint32_t i = 0; i < n; ++i) { nodes[i] = word(ram, table + i * 16u + 8u); whole = whole && (nodes[i] == 0u || good(nodes[i], 0x310u)); }      // large speaking figures have no objects for some changed faces
        if (!whole) continue;
        b.clear(); copy(b, reinterpret_cast<const uint8_t *>("RDF1"), 4); for (const uint32_t v : {picture, k.at, k.tree - k.file, k.crc, n}) put(b, v);
        for (uint32_t i = 0; i < n; ++i)
        {
            uint32_t o = nodes[i];
            if (o == 0u)      // a large speaking figure has no objects for its changed faces: it shows those of the same person in the room, who has the same file
                for (const Known &t : s_known) if (t.file == k.file && t.at != k.at && word(ram, t.at) == kScene && word(ram, t.at + 0x14u) == k.file) { const uint32_t f = word(ram, word(ram, t.at + 0x18u) + i * 16u + 8u); if (word(ram, f) == kFace && good(f, 0x50u)) { o = f; break; } }
            static const uint8_t none[48] = {}; if (o == 0u) { copy(b, none, 48u); continue; }
            if (untouched(ram, o)) { float own[12], skin[12]; chain(ram, o, own, skin); for (const float f : skin) if (!std::isfinite(f)) { std::memcpy(skin, kStill, 48u); break; } copy(b, reinterpret_cast<const uint8_t *>(skin), 48u); continue; }
            if (word(ram, o) != kFace) { copy(b, ram + o + (meshed(ram, o) ? 0xD0u : 0x90u), 48u); continue; }      // +d0 = the node (its mesh has an offset of its own on top); a skin hangs on +90, the same with the offset of the bone's box
            const bool on = ram[o + 0x18u] != 0u;                    // a changed face has no matrix: +18 in use, +40 how much of it, in percent
            copy(b, on ? ram + o + 0x40u : none, 4u); copy(b, none, 44u);
        }
        for (const uint32_t o : nodes) { tint(b, ram, o); if (const uint32_t v = view(ram, o); v != 0u) { views.push_back({v, k.at}); clip(ram, o, v, clips); } }
        // Drawn last (order 7), over a picture whose alpha the game has set to 0: only these get the soft glow.
        const auto glows = [ram](uint32_t o) { return meshed(ram, o) && ram[o + 0x60u] == 7u && (ram[o + 0x6Cu] & 0x59) == 0; };
        if (std::any_of(nodes.begin(), nodes.end(), glows)) for (const uint32_t o : nodes) b.push_back(glows(o) ? 1 : 0);
        send(b); ++sent;
        b.clear(); copy(b, reinterpret_cast<const uint8_t *>("RDU1"), 4); for (const uint32_t v : {picture, k.at, 0u}) put(b, v);      // pictures that slide (water, light): the player 155350 on the list at +5a8, +d and +18 on, +40 how far
        uint32_t slid = 0u;
        for (uint32_t i = 0; i < n; ++i) if (meshed(ram, nodes[i]) && ram[nodes[i] + 0x60u] != 0u) parts.push_back({nodes[i], k.at, i});
        for (uint32_t i = 0; i < n; ++i)
        {
            const uint32_t o = nodes[i]; if (!meshed(ram, o) || (ram[o + 0x6Cu] & 0x59) != 0) continue;
            for (uint32_t p = word(ram, o + 0x5A8u), j = 0u; j < 16u && p != o + 0x5A4u && good(p, 0x50u); p = word(ram, p + 4u), ++j)
                if (word(ram, p) == 0x155350u && ram[p + 0xDu] != 0u && ram[p + 0x18u] != 0u) { put(b, i); copy(b, ram + p + 0x40u, 8u); ++slid; break; }
        }
        for (uint32_t i = 0; i < n; ++i)                                 // +498 of a plain object: its whole picture has slid (light beams of the title, scenes)
        {
            const uint32_t o = nodes[i]; if (word(ram, o) != 0x157B70u || (ram[o + 0x6Cu] & 0x59) != 0) continue;
            const float x = real(ram, o + 0x498u), y = real(ram, o + 0x49Cu);
            if ((x != 0.0f || y != 0.0f) && std::fabs(x) < 1e4f && std::fabs(y) < 1e4f) { put(b, i | 0x80000000u); copy(b, ram + o + 0x498u, 8u); ++slid; }
        }
        if (slid != 0u) { std::memcpy(b.data() + 12, &slid, 4u); send(b); }
        b.clear(); copy(b, reinterpret_cast<const uint8_t *>("RDC1"), 4); for (const uint32_t v : {picture, k.at, 0u}) put(b, v);      // colours that only count for some batches of a mesh
        uint32_t own = 0u;
        for (uint32_t i = 0; i < n; ++i)
        {
            if (!meshed(ram, nodes[i]) || (ram[nodes[i] + 0x6Cu] & 0x59) != 0) continue;
            const size_t before = b.size(); put(b, i); if (tint(b, ram, nodes[i], true)) ++own; else b.resize(before);
        }
        if (own != 0u) { std::memcpy(b.data() + 12, &own, 4u); send(b); }
        for (uint32_t i = 0; i < n; ++i) if (const uint32_t type = word(ram, nodes[i]); (type == kCaster || type == kFlat) && shade(b, ram, nodes[i], picture, k.at, i)) send(b);
    }
    for (const uint32_t c : s_carriers) if (particles(b, ram, c, picture)) send(b);
    if (s_glow != 0u && word(ram, s_glow) == kGlow && ram[s_glow + 0xAFu] != 0u)      // the soft glow over the picture: strength, growth, colour taken away, copies, +ae only marked things
    {
        b.clear(); copy(b, reinterpret_cast<const uint8_t *>("RDG1"), 4); put(b, picture); put(b, uint32_t(ram[s_glow + 0xACu])); copy(b, ram + s_glow + 0xA8u, 4u); copy(b, ram + s_glow + 0xA0u, 8u); put(b, uint32_t(ram[s_glow + 0xAEu])); send(b);
    }
    if (s_focus != 0u && blur(b, ram, s_focus, picture)) send(b);
    for (const uint32_t o : s_trails) if (trail(b, ram, o, picture)) send(b);
    // The picture in coarse blocks while something clouds the player's sight (f_00306080): strength, size of the copied piece, the bits the clamp register keeps.
    for (const uint32_t o : s_mosaics) if (word(ram, o) == kMosaic && good(word(ram, o + 0x230u), 4u) && (ram[o + 0x6Cu] & 0x59) == 0 && ram[o + 0x274u] == 1u)
    {
        const uint32_t low = word(ram, o + 0x260u), high = word(ram, o + 0x264u); b.clear(); copy(b, reinterpret_cast<const uint8_t *>("RDM1"), 4); put(b, picture); put(b, o);
        copy(b, ram + o + 0x268u, 4u); copy(b, ram + o + 0x24Cu, 8u); put(b, low >> 4 & 0x3FFu); put(b, (low >> 24 | high << 8) & 0x3FFu); send(b);
    }
    for (const uint32_t o : s_flares) if (flare(b, ram, o, eye, picture)) send(b);
    std::sort(views.begin(), views.end()); views.erase(std::unique(views.begin(), views.end()), views.end());
    for (size_t i = 0, j = 0; i < views.size(); i = j)      // each view: its camera, then the figures seen with it
    {
        while (j < views.size() && views[j].first == views[i].first) ++j;
        const uint32_t e = word(ram, views[i].first + 4u); const float across = real(ram, e + 0x300u), middle = real(ram, e + 0x308u), down = real(ram, e + 0x314u), level = real(ram, e + 0x318u); if (across == 0.0f || down == 0.0f) continue;
        b.clear(); copy(b, reinterpret_cast<const uint8_t *>("RDV1"), 4); put(b, picture); put(b, views[i].first); copy(b, ram + e + 0x2C0u, 48u);
        put(b, float((double(real(ram, e + 0x290u)) - middle) / across)); put(b, float((double(real(ram, e + 0x294u)) - level) / down)); put(b, float((double(real(ram, e + 0x2A0u)) - middle) / across)); put(b, float((double(real(ram, e + 0x2A4u)) - level) / down));
        copy(b, ram + e + 0x328u, 4u); float part[4] = {0.0f, 0.0f, 576.0f, 416.0f}; for (const Clip &c : clips) if (c.view == views[i].first) std::copy(c.edge, c.edge + 4, part);
        for (const float f : part) put(b, f);
        put(b, uint32_t(j - i)); for (size_t k = i; k < j; ++k) put(b, views[k].second); send(b);
    }
    text(ram, picture);
    // The room comes last: with it a picture is complete.
    b.clear(); copy(b, reinterpret_cast<const uint8_t *>("RDO1"), 4); put(b, picture); put(b, 0u);      // the order of what is see-through (f_001f1830): group (+60) after group; 2, 3, 5, 7 from far to near (+84), the others as they stand in the list
    std::sort(parts.begin(), parts.end(), [](const Part &x, const Part &y) { return x.at < y.at; });
    uint32_t rows = 0u; const uint32_t head = word(ram, 0x37F250u);
    for (uint32_t q = word(ram, head + 8u), i = 0u; i < 5000u && q != head && good(q, 0x90u); q = word(ram, q + 8u), ++i)
    {
        const uint32_t g = ram[q + 0x60u]; if (g == 0u || g >= 10u || (ram[q + 0x6Cu] & 0x59) != 0) continue;
        const auto p = std::lower_bound(parts.begin(), parts.end(), q, [](const Part &x, uint32_t at) { return x.at < at; }); if (p == parts.end() || p->at != q) continue;
        put(b, p->whose); put(b, p->node); put(b, g); put(b, g == 2u || g == 3u || g == 5u || g == 7u ? real(ram, q + 0x84u) : -float(i)); ++rows;
    }
    std::memcpy(b.data() + 8, &rows, 4u); send(b);
    b.clear(); copy(b, reinterpret_cast<const uint8_t *>("RDR1"), 4); for (const uint32_t v : {picture, word(ram, room + 4u) & 0x3FFu, sent}) put(b, v);
    for (const uint32_t o : {eye, target}) for (const uint32_t at : {0xDCu, 0xECu, 0xFCu}) put(b, real(ram, o + at));
    put(b, (real(ram, eye + 0x2A0u) - real(ram, eye + 0x290u)) * 0.5f / real(ram, eye + 0x300u)); put(b, (real(ram, eye + 0x2A4u) - real(ram, eye + 0x294u)) * 0.5f / real(ram, eye + 0x314u));
    for (uint32_t i = 0; i < 3u; ++i) put(b, real(ram, room + 0x1460u + i * 4u));      // the light of the room or the time of day: every colour is multiplied with it
    for (uint32_t i = 0; i < 3u; ++i) put(b, float(ram[eye + 0x540u + i]) / 255.0f);      // fog: a colour keeps (a + b / distance) / 255 of itself
    const bool fog = ram[eye + 0x544u] != 0; put(b, fog ? real(ram, eye + 0x548u) : 255.0f); put(b, fog ? real(ram, eye + 0x54Cu) : 0.0f);
    float way[3], right = 0.0f, below = 0.0f; for (uint32_t i = 0; i < 3u; ++i) way[i] = real(ram, target + 0xDCu + i * 16u) - real(ram, eye + 0xDCu + i * 16u);      // special attacks tilt the camera
    const float level[3] = {way[2], 0.0f, -way[0]}; for (uint32_t i = 0; i < 3u; ++i) { right += real(ram, eye + 0x2C0u + i * 4u) * level[i]; below += real(ram, eye + 0x2D0u + i * 4u) * level[i]; }
    const float tilt = std::atan2(below, right); put(b, std::isfinite(tilt) ? tilt : 0.0f); put(b, 0.0f);
    put(b, std::chrono::duration<double>(std::chrono::system_clock::now().time_since_epoch()).count()); send(b);
}
