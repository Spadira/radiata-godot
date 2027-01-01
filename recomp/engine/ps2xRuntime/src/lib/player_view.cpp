// The right stick turns the camera in battle, and battles at 60 pictures a second.
//
// Camera: in battle it circles the player: angle, distance and height stand in the camera's own block (camera + 0x20c), and L2 / R2 give it a turning
// speed (f_20388b10 of the battle program). The stick gives that speed as far as it is pushed; up and down it moves on a circle too, so that the fighter
// stays the same size.
//
// Walking: there the camera runs on rails laid for every place (radiata-decomp docs/camera.md) and the game has no button for it. The stick turns the look a
// little to the sides and up and down; the camera itself stays where it is, so it cannot get behind a wall. Let go, it swings back.
//
// Pictures: the game measures how long a picture took and moves everything by that ([0x37f330]: 1 = 1/60 second). In battle it waits at the end of its loop
// (f_002b5320) until more than one vertical blank has gone by, which makes 30. The bit that asks for this is hidden from that one test.
#include "ps2_runtime.h"
#include "ps2_runtime_macros.h"
#include "runtime/player_attacks.h"
#include "runtime/player_guest.h"
#include "runtime/player_spells.h"
#include "runtime/player_menu.h"
#include <algorithm>
#include <atomic>
#include <cmath>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <iterator>

int playerSetting(const char *name, int otherwise);     // player_menu.cpp
extern std::atomic<uint32_t> g_padHeld;                 // player_menu.cpp: what is really pressed
std::atomic<float> g_rightStick[2];                     // ps2_pad.cpp: right and down are positive

namespace
{
// Of the game: kFlags bit 20 (hex) = wait for a second blank, 30 pictures (Game_Standstill); kImage = which program is loaded: 2 title, 3 field, 4 fight; kStep = time of this round in 1/60 s;
// kPad = buttons held; kPadOn = the pad has sticks; kScene = the room, +1514 its camera; kStory = the saved part, story flags from +10 on; kWait = pads and vertical blank, +c = blanks since
// the last round; kSeconds = time of this round in seconds, 0 while the game stands still; kScale = speed of the whole game.
constexpr uint32_t kFlags = 0x37F850u + 0x177u, kSlow = 0x20u, kImage = 0x381184u, kBattle = 4u, kStep = 0x37F330u, kPad = 0x37FD78u, kPadOn = 0x37FDD2u, kScene = 0x37FE78u;
constexpr uint32_t kStory = 0x37F850u + 0x164u, kWait = 0x18E9C0u, kSeconds = 0x37F340u, kScale = 0x37F9BCu;
uint8_t *s_ram = nullptr; int s_beats = 1; float s_passed = 0.0f; bool s_hidden = false; uint16_t s_kept = 0u;

template <class T> T get(uint32_t a) { T v{}; a &= 0x1FFFFFFu; if (a + sizeof(T) <= 0x2000000u) std::memcpy(&v, s_ram + a, sizeof(T)); return v; }
template <class T> void put(uint32_t a, T v) { a &= 0x1FFFFFFu; if (a + sizeof(T) <= 0x2000000u) std::memcpy(s_ram + a, &v, sizeof(T)); }

float pushed(int axis)
{
    const float v = g_rightStick[axis], rest = 0.2f, far = std::fabs(v); if (far <= rest) return 0.0f;
    const float k = std::min(1.0f, (far - rest) / (0.95f - rest)); return v < 0.0f ? -k * k : k * k;      // gentle near the middle
}

// The camera's speeds for a step of another length: speed, its limits, and what it gains or loses in a step (that by the square).
uint32_t s_block = 0u; float s_part = 1.0f;
void stretch(float k)
{
    for (uint32_t at : {0x10u, 0x14u, 0x18u}) put<float>(s_block + at, get<float>(s_block + at) * k);
    for (uint32_t at : {0x0Cu, 0x1Cu}) put<float>(s_block + at, get<float>(s_block + at) * k * k);
}

void camera(uint32_t control, uint32_t fighter)         // f_20388b10 begins
{
    const int who = playerSetting("camera", 0); if (who == 2 || fighter == 0u) return;
    if (who == 0) { const uint16_t b = get<uint16_t>(kPad); s_kept = b & 0x300u; put<uint16_t>(kPad, b & ~0x300u); }      // L2 / R2 do not reach it
    if (get<uint8_t>(control + 8u) != 0u || get<uint8_t>(kPadOn) == 0u) return;            // R1 keeps the camera behind him, or the pad has no sticks
    const uint32_t block = get<uint32_t>(get<uint32_t>(kScene) + 0x1514u) + 0x20Cu; if (block < 0x100000u) return;
    static const float kSpeed[3] = {0.6f, 1.0f, 1.7f}; const float speed = kSpeed[std::clamp(playerSetting("camspeed", 1), 0, 2)]; const int turned = playerSetting("camturn", 0);
    const float x = pushed(0) * (turned & 2 ? -1.0f : 1.0f), y = pushed(1) * (turned & 1 ? -1.0f : 1.0f), most = 0.0349065848f * speed;
    if (x != 0.0f)
    {
        put<uint8_t>(block + 0x61u, 0u); put<float>(block + 8u, -100.0f);                 // no angle it is on its way to
        put<float>(block + 0x14u, most); put<float>(block + 0x18u, -most); put<float>(block + 0x1Cu, 0.0052f); put<float>(block + 0x10u, x * most); put<uint8_t>(block + 0x60u, 1u);
    }
    if (y != 0.0f)
    {
        const float far = get<float>(block + 0x20u), high = -get<float>(block + 0x3Cu), r = std::sqrt(far * far + high * high);
        const float a = std::clamp(std::atan2(high, far) + y * 0.02f * speed * get<float>(kStep), 0.12f, 1.15f); put<float>(block + 0x20u, r * std::cos(a)); put<float>(block + 0x3Cu, -r * std::sin(a));
    }
    if (x != 0.0f || y != 0.0f) put<float>(control, -120.0f);                             // the camera that turns by itself waits, as after L2 / R2
}
}

// Looking around while walking. The game puts camera and target on the rail in every picture; between that and the working out of the matrices the target
// is moved. Before the next picture the game finds its own value again, so that nothing it reads or keeps comes from us.
static uint32_t s_target = 0u; static float s_own[3], s_ours[3], s_look[2];
static void lookBack()                                  // Camera_Update begins
{
    if (s_target == 0u) return; bool same = true; for (int i = 0; i < 3; ++i) same = same && get<float>(s_target + 0x20u + 4u * i) == s_ours[i];
    if (same) for (int i = 0; i < 3; ++i) put<float>(s_target + 0x20u + 4u * i, s_own[i]);
    s_target = 0u;
}
static void lookAround(uint32_t lead)                   // Camera_Update has placed both; lead = what [0x37fe78] + 0x1514 points to
{
    const bool rails = get<uint8_t>(lead) == 3u && get<uint32_t>(kImage) != kBattle; if (!rails) { s_look[0] = s_look[1] = 0.0f; return; }
    const uint32_t story = get<uint32_t>(kStory), words = get<uint32_t>(0x37FE80u); const int turned = playerSetting("camturn", 0); const bool on = playerSetting("look", 1) != 0 && get<uint8_t>(kPadOn) != 0u && (words < 0x100000u || get<int8_t>(words + 0xB5u) == -1) && !(story >= 0x100000u && (get<uint32_t>(story + 0x10u) & 1u));      // not in scenes and conversations
    const float want[2] = {on ? pushed(0) * (turned & 2 ? -1.0f : 1.0f) * 0.26f : 0.0f, on ? pushed(1) * (turned & 1 ? -1.0f : 1.0f) * 0.12f : 0.0f}, part = 1.0f - std::exp(-std::clamp(get<float>(kStep), 0.0f, 4.0f) / 9.0f);
    for (int i = 0; i < 2; ++i) { s_look[i] += (want[i] - s_look[i]) * part; if (want[i] == 0.0f && std::fabs(s_look[i]) < 0.0004f) s_look[i] = 0.0f; }
    const uint32_t eye = get<uint32_t>(lead + 0x10u), target = get<uint32_t>(lead + 0x14u); if ((s_look[0] == 0.0f && s_look[1] == 0.0f) || eye < 0x100000u || target < 0x100000u) return;
    float d[3]; for (int i = 0; i < 3; ++i) { s_own[i] = get<float>(target + 0x20u + 4u * i); d[i] = s_own[i] - get<float>(eye + 0x20u + 4u * i); }
    const float flat = std::sqrt(d[0] * d[0] + d[2] * d[2]), far = std::sqrt(flat * flat + d[1] * d[1]); if (flat < 1.0f) return;
    const float side = std::atan2(d[0], d[2]) + s_look[0], down = std::clamp(std::atan2(d[1], flat) + s_look[1], -1.3f, 1.3f);      // heights grow downwards
    const float to[3] = {far * std::cos(down) * std::sin(side), far * std::sin(down), far * std::cos(down) * std::cos(side)};
    for (int i = 0; i < 3; ++i) { s_ours[i] = get<float>(eye + 0x20u + 4u * i) + to[i]; put<float>(target + 0x20u + 4u * i, s_ours[i]); }
    s_target = target;
}

// More than 60 pictures a second. The game waits for its interrupt to set a mark ([kWait + 0xc]) and counts the vertical blanks between two pictures. Between
// two vertical blanks we set only that mark: its clocks, the sound and everything else that goes by the interrupt stay at 60. How much time has gone by we count ourselves.
// Scenes, conversations and the big menus count pictures instead of time (the story book at the beginning is over at once at 120): they keep the game's own pace.
static bool playing()
{
    if (!s_ram) return false; const uint32_t image = get<uint32_t>(kImage), story = get<uint32_t>(kStory);
    return (image == 3u || image == kBattle) && story >= 0x100000u && !(get<uint32_t>(story + 0x10u) & 1u);
}
// When the computer cannot draw that many pictures the whole game would run slowly; then there are 60 for a while, and another try later, each time after a longer while.
// Measured by how long 30 vertical blanks take (half a second), not by how far behind the clock they are: a loading stall leaves it behind for good.
int playerBeats(bool plain)
{
    using clock = std::chrono::steady_clock; static clock::time_point since; static int count = -1, slow = 0, pause = 0, next = 300, well = 0;
    const int wish = plain && playing() ? std::clamp(playerSetting("fps", 60) / 60, 1, 4) : 1;
    if (pause > 0) --pause;
    if (s_beats <= 1) { count = -1; slow = 0; }
    else if (count < 0 || ++count == 30)
    {
        if (count == 30)
        {
            const double took = std::chrono::duration<double>(clock::now() - since).count();
            if (took > 0.55) { ++slow; well = 0; } else { slow = 0; if (++well > 60) next = 300; }
            if (slow >= 3) { pause = next; next = std::min(next * 2, 3600); slow = 0; std::fprintf(stderr, "[view] too slow for %d pictures a second (30 blanks took %.2f s): 60 for %d seconds\n", s_beats * 60, took, pause / 60); }
        }
        since = clock::now(); count = 0;
    }
    s_beats = pause > 0 ? 1 : wish; return s_beats;
}
void playerVBlank() { s_passed += 1.0f / (float)s_beats; }
void playerBeat(uint8_t *ram) { s_ram = ram; s_passed += 1.0f / (float)s_beats; put<uint32_t>(kWait + 12u, 1u); }

// The after-image (ScreenFeedback, renderer +4478): glowing things leave a small picture behind that is laid over the next one. A story scene near the beginning gives it its warm tint, and it keeps
// that from then on. Making the screen again for a save from the other picture mode sets it back to its grey start values (Screen_SetUsualFeedback 2b5a40): player_progressive.cpp lets us note them
// before, and they are put back before the next packet is built (207420). It works once a picture, not by time; no need to correct that: a picture later only 14 % are left.
constexpr uint32_t kTrailValues[] = {0x98u, 0x9Cu, 0xA0u, 0xA4u, 0xA8u, 0xACu, 0xB0u, 0xB4u, 0xB8u, 0xD8u, 0xDCu, 0xFCu, 0x11Cu}; static uint32_t s_trail[std::size(kTrailValues)]; static bool s_trailKept = false;
void playerTrailKeep(uint8_t *ram)
{
    const Guest g{ram, nullptr, nullptr}; const uint32_t renderer = g.word(0x37F250u), o = renderer >= 0x100000u ? g.word(renderer + 0x4478u) : 0u; if (o < 0x100000u || g.word(o) != 0x151B30u) return;
    for (size_t i = 0; i < std::size(kTrailValues); ++i) s_trail[i] = g.word(o + kTrailValues[i]); s_trailKept = true;
}
void playerTrailBack(uint8_t *ram, uint32_t o)
{
    const Guest g{ram, nullptr, nullptr}; if (!s_trailKept || g.word(o) != 0x151B30u) return;
    s_trailKept = false; for (size_t i = 0; i < std::size(kTrailValues); ++i) g.put<uint32_t>(o + kTrailValues[i], s_trail[i]);
}

// Turbo: pictures nobody will see are not built. The list of what is to be drawn (renderer +4098, +409c: how many) is emptied before Renderer_Frame, as the game itself does on its way back to the title.
bool gsNextUnseen();                                    // gs/gs_frontend.cpp
static bool s_unseen = false; void playerRound() { s_unseen = gsNextUnseen(); }      // before Screen_Present, which sends the first of the next picture
void playerPicture(uint8_t *ram, uint32_t renderer)
{
    static const bool off = std::getenv("PS2X_BUILDALL") != nullptr; static uint32_t all = 0u, left = 0u; const bool unseen = !off && s_unseen; ++all; left += unseen;
    if (static const bool log = std::getenv("PS2X_PICLOG") != nullptr; log && all % 600u == 0u) { std::fprintf(stderr, "[view] %u of 600 pictures not built\n", left); left = 0u; }
    if (unseen) { const Guest g{ram, nullptr, nullptr}; g.put<uint32_t>(renderer + 0x4098u, 0u); g.put<uint32_t>(renderer + 0x409Cu, 0u); }
}

// Before every call the game makes (ps2_runtime.cpp).
// A state is written: in its picture of the memory (copy) the bit we hide and the camera's speeds are as the game left them.
void playerViewKept(uint8_t *copy)
{
    uint8_t *const now = s_ram; s_ram = copy; if (s_hidden) put<uint8_t>(kFlags, get<uint8_t>(kFlags) | kSlow);
    if (s_block) { stretch(1.0f / s_part); put<float>(s_block + 0x5Cu, 0.0f); } s_ram = now;
}
void playerViewForget() { s_hidden = false; s_block = 0u; s_kept = 0u; }

void playerViewHook(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t function, uint32_t from)
{
    s_ram = ram;
    if (function == 0x278E30u) { lookBack(); return; }
    if (function == 0x27A3F0u) { if (from >= 0x278E30u && from < 0x279150u) lookAround(GPR_U32(ctx, 4)); return; }
    if (function == 0x2A8E90u)                          // the step has just been worked out (f_002c4fc0)
    {
        if (from != 0x2C504Cu) return;
        const float step = std::max(s_passed, 1.0f / (float)s_beats) * get<float>(kScale); s_passed = 0.0f;
        if (s_beats > 1) { put<float>(kStep, step); put<float>(kSeconds, 0.016666668f * step); }
        extern void playerPace(uint8_t *, float); playerPace(ram, (get<uint8_t>(kFlags) & kSlow) || s_hidden ? 2.0f : 1.0f);      // player_pace.cpp: what counts pictures
        return;
    }
    if ((function == 0x388B10u || function == 0x12B780u) && s_block) { stretch(1.0f / s_part); put<float>(s_block + 0x5Cu, 0.0f); s_block = 0u; }      // before the game sets them again
    if (function == 0x388B10u) { if (get<uint32_t>(kImage) == kBattle) camera(GPR_U32(ctx, 4), GPR_U32(ctx, 5)); return; }
    if (function == 0x2C0B20u)                          // the battle camera moves on, in whole steps of 1/60 second
    {
        if (s_kept) { put<uint16_t>(kPad, get<uint16_t>(kPad) | (s_kept & g_padHeld.load())); s_kept = 0u; }        // only what is still held: this may be a round later
        if (s_beats > 1 && !s_block) { s_block = GPR_U32(ctx, 4); s_part = get<float>(kStep); if (s_part > 0.0f) { stretch(s_part); put<float>(s_block + 0x5Cu, 1.0f - s_part + 0.0001f); } else s_block = 0u; }       // one step a picture, as long as the picture
        return;
    }
    if (from < 0x2B5320u || from >= 0x2B55B0u) return;
    if (function == 0x141720u) { companionsSeen(Guest{ram, ctx, rt}); spellsSeen(ram); }
    if (function == 0x141720u && playerSetting("fps", 60) != 0 && playing()) { const uint8_t f = get<uint8_t>(kFlags); if (f & kSlow) { put<uint8_t>(kFlags, f & ~kSlow); s_hidden = true; } }
    else if (function == 0x12B780u && s_hidden) { put<uint8_t>(kFlags, get<uint8_t>(kFlags) | kSlow); s_hidden = false; }
}
