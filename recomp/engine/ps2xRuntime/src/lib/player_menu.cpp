// What the player has beyond the console: saving anywhere (one file per save), turbo, and settings for picture shape, resolution and more.
//   F5 / F8                                   quick save / quick load
//   F6, or the right stick pressed in         turbo on and off (F6 held: only as long as it is held)
// All pages are the game's own: settings, people (player_settings.cpp), saves (player_saves.cpp), attacks and spells (player_moves.cpp). Here is the way into them from the pause menu.
// PS2X_SAVES=<folder> (default "saves"), PS2X_SETTINGS=<file>: what is chosen in the menu; without it nothing is kept.
// PS2X_TURBO=N (3), PS2X_WIDE=auto|0|1|2 (follow the window, 4:3, 16:9, 21:9; unset: the game's setting stays): when the settings file says nothing.
#include "../../../gssoft/gs_gpu.h"
#include "runtime/player_charge.h"
#include "runtime/player_buttons.h"
#include "runtime/player_symbols.h"
#include "runtime/player_guest.h"
#include "runtime/player_menu.h"
#include "runtime/player_saves.h"
#include "runtime/player_settings.h"
#include "runtime/player_window.h"
#include "runtime/savestate_io.h"
#include "runtime/safe_file.h"
#include "raylib.h"
#include "rlgl.h"
#include <algorithm>
#include <atomic>
#include <chrono>
#include <cstring>
#include <ctime>
#include <filesystem>
#include <map>
#include <memory>
#include <mutex>

extern std::atomic<float> g_rightStick[2];                      // player_view.cpp
extern std::atomic<int> g_gameSpeed;                            // Kernel/EeScheduler.cpp
extern std::atomic<bool> g_quickStart;                          // the same
std::atomic<int> g_wideWish{-1};                                // what the game's setting should be; -1: leave it
std::atomic<int> g_gameWide{0};                                 // what it is: 0 = 4:3, 1 = 16:9, 2 = 21:9
extern std::atomic<int> g_rendererWish;                         // the same: 0 the processor draws, 1 the graphics card
std::atomic<bool> g_drawnChanged{false};                        // "Drawn at" follows the window (savestate.cpp)
extern std::atomic<int> g_scaleWish;                            // gs/gs_frontend.cpp
std::atomic<bool> g_saveQuiet{false};                            // the page for saves tells it itself (player_saves.cpp)
bool g_closePause = false;                                       // the game's thread: the pause menu closes as soon as it is back
std::atomic<uint32_t> g_padHeld{0u};                            // what the player presses, before the game sees it (ps2_pad.cpp)

bool playerLoadsFast();                         // settings that the start script gives a value too
bool gsSoftNewest(std::vector<uint8_t> &px, int &w, int &h);      // gs_frontend.cpp
bool gsWindowGrab(std::vector<uint32_t> &px, int &w, int &h, bool ask);     // gs_window.cpp
namespace
{
std::mutex s_setLock; std::map<std::string, int> s_set; bool s_setRead = false;
void readSettings()                                             // s_setLock held
{
    if (s_setRead) return;
    s_setRead = true; const char *e = std::getenv("PS2X_SETTINGS"); std::FILE *f = e ? std::fopen(e, "r") : nullptr; if (f == nullptr) return;
    char line[256], name[32]; int v; while (std::fgets(line, sizeof line, f)) { const char *at = std::strncmp(line, "\xEF\xBB\xBF", 3) == 0 ? line + 3 : line; if (std::sscanf(at, " %31[a-z0-9] = %d", name, &v) == 2) s_set[name] = v; }      // a note or an empty line does no harm
    std::fclose(f);
}
void changeSetting(const char *name, int v)
{
    std::lock_guard<std::mutex> l(s_setLock); readSettings(); s_set[name] = v; const char *e = std::getenv("PS2X_SETTINGS"); if (e == nullptr) return;
    const std::string part = std::string(e) + ".part"; std::FILE *f = std::fopen(part.c_str(), "w"); if (f == nullptr) return;
    for (auto &[n, x] : s_set) std::fprintf(f, "%s = %d\n", n.c_str(), x);
    if (closeOnDisc(f)) takeName(part, e);
}
}
int playerSetting(const char *name, int otherwise) { std::lock_guard<std::mutex> l(s_setLock); readSettings(); const auto i = s_set.find(name); return i == s_set.end() ? otherwise : i->second; }

namespace
{
namespace fs = std::filesystem;
Font s_font{}; bool s_fontTried = false;
std::mutex s_shotLock; std::vector<uint8_t> s_shot; std::atomic<bool> s_shotWish{false}; std::string s_note; double s_noteUntil = 0.0; int s_noteSeen = 0;      // s_shotWish: the pause menu opens, the picture is still the game's

fs::path folder() { const char *e = std::getenv("PS2X_SAVES"); fs::path p = e ? e : "saves"; std::error_code ec; fs::create_directories(p, ec); return p; }
void note(const std::string &t) { s_note = t; s_noteUntil = GetTime() + 2.5; }
std::mutex s_newsLock; std::string s_news;                    // a note from the game's thread

void text(const char *t, float x, float y, float size, Color c)
{
    if (!s_fontTried) { s_fontTried = true; if (FileExists("C:/Windows/Fonts/segoeui.ttf")) { s_font = LoadFontEx("C:/Windows/Fonts/segoeui.ttf", 48, nullptr, 0); SetTextureFilter(s_font.texture, TEXTURE_FILTER_BILINEAR); } }
    if (s_font.texture.id != 0) DrawTextEx(s_font, t, Vector2{x, y}, size, 0.0f, c); else DrawText(t, (int)x, (int)y, (int)(size * 0.8f), c);
}
bool s_cardShows = false;                                       // the picture in the window is not ours
void takeShot(const Rectangle &r)                               // the picture as it stands in the window, before anything is drawn over it
{
    std::vector<uint8_t> px; int w = 0, h = 0;
    if (s_cardShows && gsSoftNewest(px, w, h) && px.size() >= (size_t)w * h * 4u)
    {
        Image im = GenImageColor(w, h, BLACK); ImageFormat(&im, PIXELFORMAT_UNCOMPRESSED_R8G8B8A8); std::memcpy(im.data, px.data(), (size_t)w * h * 4u); ImageFormat(&im, PIXELFORMAT_UNCOMPRESSED_R8G8B8); ImageResize(&im, kShotW, kShotH);
        { std::lock_guard<std::mutex> l(s_shotLock); s_shot.assign((uint8_t *)im.data, (uint8_t *)im.data + kShotW * kShotH * 3); } UnloadImage(im); return;
    }
    rlDrawRenderBatchActive(); Image im = LoadImageFromScreen(); ImageCrop(&im, r); ImageResize(&im, kShotW, kShotH); ImageFormat(&im, PIXELFORMAT_UNCOMPRESSED_R8G8B8);
    { std::lock_guard<std::mutex> l(s_shotLock); s_shot.assign((uint8_t *)im.data, (uint8_t *)im.data + kShotW * kShotH * 3); } UnloadImage(im);
}

int turboSpeed() { static const int n = [] { const char *e = std::getenv("PS2X_TURBO"); return e ? std::atoi(e) : 3; }(); return std::clamp(playerSetting("turbo", n), 2, 16); }
int shapeWish()                                                 // -1: fits the window; -2: leave the game's setting alone
{
    static const int n = [] { const char *e = std::getenv("PS2X_WIDE"); return !e || !*e ? -2 : std::string(e) == "auto" ? -1 : std::atoi(e); }();
    return playerSetting("shape", n);
}
// "Drawn at" automatic: the fewest pixels that fill the window. The game's thread changes it, so only once the size has come to rest.
void drawnFollows()
{
    static const int s_env = [] { const char *e = std::getenv("PS2X_SCALE"); return e ? std::atoi(e) : 1; }(); static int s_last = 0, s_next = 0; static double s_since = 0.0;
    if (playerSetting("resolution", s_env) != 0) { s_last = 0; return; } if (IsWindowMinimized() || g_quickStart) return;
    int want = 1; const int most = g_rendererWish == 0 ? 2 : 4; while (want < most && want * 416 < GetScreenHeight()) ++want;
    if (want != s_next) { s_next = want; s_since = GetTime(); } if (want != s_last && GetTime() - s_since > 0.7) { s_last = want; g_scaleWish = want; g_drawnChanged = true; }
}
}
std::vector<uint8_t> playerShot() { std::lock_guard<std::mutex> l(s_shotLock); return s_shot; }

// PS2X_TEXTURES=<folder>: where textures are saved to and replacements are looked for (gssoft/gs_textures.h)
static void texturesFollow()
{
    static const char *const folder = std::getenv("PS2X_TEXTURES"); if (!folder) return;
    if (!gsTextureFiles.save)
    {
        gsTextureFiles.folder = folder; if (const char *mods = std::getenv("PS2X_MODS")) gsTextureFiles.mods = mods;
        gsTextureFiles.save = [](const std::string &path, const GsPicture &p) { Image im{(void *)p.px.data(), p.w, p.h, 1, PIXELFORMAT_UNCOMPRESSED_R8G8B8A8}; return ExportImage(im, path.c_str()); };
        gsTextureFiles.load = [](const std::string &path, GsPicture &p) { Image im = LoadImage(path.c_str()); if (!im.data) return false; ImageFormat(&im, PIXELFORMAT_UNCOMPRESSED_R8G8B8A8); p.w = im.width; p.h = im.height; p.px.assign((uint32_t *)im.data, (uint32_t *)im.data + (size_t)p.w * p.h); UnloadImage(im); return true; };
    }
    gsTextureFiles.modsOn = playerSetting("mods", 0) != 0; gsTextureFiles.mode = std::clamp(playerSetting("textures", 1), 0, 2);
}
// True: the window has to be drawn in the old way now.
bool playerDraws(bool cardShows) { s_cardShows = cardShows; gsWindow.look = std::clamp(playerSetting("tvlook", 0), 0, 3); gsWindow.whole = playerSetting("vsync", 1) != 0; texturesFollow(); std::lock_guard<std::mutex> l(s_newsLock); return g_quickStart; }
// The card shows the picture: what we have to draw goes into a transparent picture of its own, and the card lays that over the game's (GsWindow::over).
void playerMenuFrame(const Rectangle &r);
void playerMenuOver(const Rectangle &r)
{
    static RenderTexture2D to{}; static std::string was; static bool lies = false; const int w = GetScreenWidth(), h = GetScreenHeight(); const bool note_ = GetTime() < s_noteUntil;
    if (chargeShows())                           // arrow and ring change with every picture: made here, not fetched back from the card
    {
        const auto p = chargePicture(r.x, r.y, r.width, r.height); std::shared_ptr<GsWindow::Over> o; if (p && p->px.size() * 4u <= GsDevice::kRoom) o = std::make_shared<GsWindow::Over>(GsWindow::Over{p->x, p->y, p->w, p->h, std::move(p->px)});
        { std::lock_guard<std::mutex> l(gsWindow.lock); gsWindow.over = o; lies = true; } was.clear(); playerMenuFrame(r); return;
    }
    if ((!note_ && g_gameSpeed <= 1) || (uint64_t)w * h * 4u > GsDevice::kRoom)
    { if (lies) { std::lock_guard<std::mutex> l(gsWindow.lock); gsWindow.over.reset(); } lies = false; was.clear(); playerMenuFrame(r); return; }
    if (to.texture.width != w || to.texture.height != h) { if (to.id) UnloadRenderTexture(to); to = LoadRenderTexture(w, h); was.clear(); }
    const std::string is = std::to_string(w) + "x" + std::to_string(h) + (g_gameSpeed > 1 ? " turbo " : " ") + (note_ ? s_note : "");
    BeginTextureMode(to); ClearBackground(BLANK); rlSetBlendFactorsSeparate(0x0302, 0x0303, 1, 0x0303, 0x8006, 0x8006); BeginBlendMode(BLEND_CUSTOM_SEPARATE); playerMenuFrame(r); EndBlendMode(); EndTextureMode();
    if (is == was) return;                            // fetched already
    was = is; Image im = LoadImageFromTexture(to.texture); const uint32_t *px = (const uint32_t *)im.data; int x0 = w, y0 = h, x1 = 0, y1 = 0;
    for (int y = 0; y < h; ++y) for (int x = 0; x < w; ++x) if (px[(size_t)y * w + x] >> 24) { x0 = std::min(x0, x); x1 = std::max(x1, x + 1); y0 = std::min(y0, y); y1 = std::max(y1, y + 1); }
    std::shared_ptr<GsWindow::Over> o; if (x1 > x0)
    { o = std::make_shared<GsWindow::Over>(GsWindow::Over{x0, h - y1, x1 - x0, y1 - y0, {}}); o->px.reserve((size_t)o->w * o->h); for (int y = y1; y-- > y0;) o->px.insert(o->px.end(), px + (size_t)y * w + x0, px + (size_t)y * w + x1); }     // OpenGL has its lines from below
    UnloadImage(im); std::lock_guard<std::mutex> l(gsWindow.lock); gsWindow.over = o; lies = true;
}
void playerNote(const std::string &t) { std::lock_guard<std::mutex> l(s_newsLock); s_news = t; }
void playerChangeSetting(const char *name, int v) { changeSetting(name, v); }
void playerMenuFrame(const Rectangle &r)
{
    { std::lock_guard<std::mutex> l(s_newsLock); if (!s_news.empty()) { note(s_news); s_news.clear(); } }
    const bool caught = playerSettingsCatch(); buttonsFrame(caught); symbolsFrame(); playerSettingsFrame(); const int turbo = turboSpeed(), shape = shapeWish(); drawnFollows();
    if (shape >= 0) g_wideWish = shape;
    else if (shape == -1 && !IsWindowMinimized() && GetScreenHeight() > 0) { const float is = (float)GetScreenWidth() / (float)GetScreenHeight(); g_wideWish = is > 2.05f ? 2 : is > 1.54f ? 1 : 0; }
    if (s_shotWish.exchange(false)) takeShot(r);
    std::string told; bool good = false; if (saveStateTold(s_noteSeen, told, good) && !(g_saveQuiet.exchange(false) && good)) note(told);
    static uint32_t sticks = 0u; static bool both = false; const uint32_t held = g_padHeld.load() & (kPadL3 | kPadR3);     // decided when they are let go
    bool wantTurbo = false; both = both || held == (kPadL3 | kPadR3);
    static bool turned = false; turned = turned || (held && std::max(std::abs(g_rightStick[0].load()), std::abs(g_rightStick[1].load())) > 0.35f);      // pressed in by chance while turning the camera: no turbo
    if (held == 0u && sticks != 0u) { wantTurbo = !both && !turned && (sticks & kPadR3) != 0u; both = turned = false; sticks = 0u; } else sticks |= held; if (caught) { sticks = 0u; wantTurbo = false; }      // chosen just now for something else

    static double begun = GetTime();
    if (g_quickStart) DrawRectangle(0, 0, GetScreenWidth(), GetScreenHeight(), BLACK);
    else if (begun > 0.0) { std::fprintf(stderr, "[run] first picture shown %.1f s after the window opened\n", GetTime()); begun = 0.0; if (std::getenv("PS2X_OWNMENUS")) { note("Settings and saves are in the pause menu"); s_noteUntil = GetTime() + 6.0; } }
    {
        static double f6 = 0.0;
        if (actionPressed(kActTurbo)) { wantTurbo = true; f6 = GetTime(); }
        if (actionReleased(kActTurbo) && GetTime() - f6 > 0.4) g_gameSpeed = 1;
        if (wantTurbo) g_gameSpeed = g_gameSpeed > 1 ? 1 : turbo;
        if (actionPressed(kActQuickSave)) { takeShot(r); SaveFile s; s.file = (folder() / "Quick save.sav").string(); saveFileWrite(s); }
        if (actionPressed(kActQuickLoad)) saveStateRequest(false, (folder() / "Quick save.sav").string());
        if (g_gameSpeed > 1 && !g_quickStart)
        {
            const float s = r.height / 30.0f, x = r.x + r.width - 3.2f * s, y = r.y + r.height - 1.8f * s;
            for (int k = 0; k < 2; ++k) DrawTriangle(Vector2{x + k * s, y}, Vector2{x + k * s, y + s}, Vector2{x + k * s + s * 0.9f, y + s / 2}, Color{255, 255, 255, 170});
        }
    }
    if (!s_cardShows && chargeShows())           // the old way: raylib draws it
        if (const auto p = chargePicture(r.x, r.y, r.width, r.height))
        {
            static Texture2D t{}; if (t.width != p->w || t.height != p->h) { if (t.id) UnloadTexture(t); Image im = GenImageColor(p->w, p->h, BLANK); t = LoadTextureFromImage(im); UnloadImage(im); }
            UpdateTexture(t, p->px.data()); BeginBlendMode(BLEND_ALPHA_PREMULTIPLY); DrawTexture(t, p->x, p->y, WHITE); EndBlendMode();
        }
    if (GetTime() < s_noteUntil) { const float s = r.height / 24.0f; DrawRectangleRounded(Rectangle{r.x + s, r.y + s * 0.8f, s * 0.5f * (float)s_note.size() + s, s * 1.4f}, 0.4f, 6, Color{0, 0, 0, 160}); text(s_note.c_str(), r.x + s * 1.5f, r.y + s, s, WHITE); }
    // PS2X_WINPIC=<file>, for tests: when <file>.req appears, the window's content is written to <file>; a line "W H" in it changes the window's size first.
    static const char *pic = std::getenv("PS2X_WINPIC"); static int soon = 0;
    if (pic != nullptr)
    {
        const std::string req = std::string(pic) + ".req";
        if (soon == 0) { if (std::FILE *f = std::fopen(req.c_str(), "rb")) { int w = 0, h = 0; const int n = std::fscanf(f, "%d %d", &w, &h); std::fclose(f); std::remove(req.c_str()); if (n == 2) SetWindowSize(w, h); soon = n == 2 ? 60 : 1; } }
        else if (s_cardShows && soon == 1)
        {
            static bool asked = false; std::vector<uint32_t> px; int w = 0, h = 0; if (!asked) { gsWindowGrab(px, w, h, true); asked = true; }
            else if (gsWindowGrab(px, w, h, false)) { asked = false; soon = 0; Image im{px.data(), w, h, 1, PIXELFORMAT_UNCOMPRESSED_R8G8B8A8}; ExportImage(im, pic); }
        }
        else if (--soon == 0) { rlDrawRenderBatchActive(); Image im = LoadImageFromScreen(); ExportImage(im, pic); UnloadImage(im); }
    }
}

// For player_settings.cpp: what our settings are now.
int playerTurbo() { return turboSpeed(); }
int playerShape() { return shapeWish(); }

// The pause menu (docs/menu.md of the decompilation). Friends (4) opens the list of people, whose first row is the game's own book of friends; Load (6) opens the game's page for saves, which player_saves.cpp fills.
// In a fight the programs for both are not in memory, and the game leaves the two entries out: here they stay, and both open lists of the Settings Menu's kind (player_settings.cpp).
static uint32_t s_entry = 0u, s_was = 0u, s_menu = 0u;          // the entry whose number is changed for one picture, its own number, and the menu
static void entryBack(const Guest &g, uint32_t menu) { if (s_entry != 0u) { g.put<uint32_t>(s_entry + 0x18u, s_was); g.put<uint32_t>(menu + 0x150u, s_was); } }
void playerMenuKept(uint8_t *copy) { entryBack(Guest{copy, nullptr, nullptr}, s_menu); }        // the picture of the memory that goes into a state
void playerMenuForget() { s_entry = 0u; }
bool playerMenuHook(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t function)
{
    static const bool on = std::getenv("PS2X_OWNMENUS") != nullptr; if (!on) return false;      // PS2X_OWNMENUS=1 (play.py); test runs see the game as it is
    const Guest g{ram, ctx, rt}; if (g.word(0x40FFB0u) != 0x27BDFFC0u || g.word(0x410184u) != 0x0C0AC59Cu) return false;     // another program lies there
    const uint32_t menu = GPR_U32(ctx, 4), flags = g.word(0x37F850u + 0x164u) + 0x10u + 4u * (0xDCu >> 5), bit = 1u << (0xDCu & 31u); const bool fight = (g.word(flags) & bit) != 0u;      // flag dc: a fight is on
    if (s_entry != 0u && (function == 0x40F7F0u || function == 0x40FFB0u || function == 0x411150u || function == 0x4103D0u)) { entryBack(g, menu); s_entry = 0u; }      // the entry gets its number back
    if (function == 0x411150u)                                  // it begins, or comes back from a page
    {
        if (playerSettingsBook()) { for (uint32_t k = 0; k < 12u; k += 4u) g.put<uint32_t>(menu + 0x188u + k, g.word(0x41A730u + k)); return true; }      // straight on to the book of friends
        if (!(g.call(0x2B1770u, g.word(0x37FE58u), 0u) & 2u)) s_shotWish = true; return false;
    }
    if (function == 0x4103D0u)                                  // PauseMenu_FillList
    {
        if (!fight) return false; g.put<uint32_t>(flags, g.word(flags) & ~bit); g.call(0x4103D0u, menu); g.put<uint32_t>(flags, g.word(flags) | bit); return true;
    }
    if (function != 0x40FFB0u) return false;
    if (g_closePause) { g_closePause = false; for (uint32_t k = 0; k < 12u; k += 4u) g.put<uint32_t>(menu + 0x188u + k, g.word(0x41A740u + k)); return true; }
    const uint32_t list = g.word(menu + 0xF0u), entry = list ? g.word(list + 0x458u) : 0u, n = entry ? g.word(entry + 0x18u) : 0u; const bool still = (g.word(list + 0x464u) & 0x7FFFFFFFu) == 0u;
    if (!still || !(n == 4u || (n == 6u && fight)) || !(g.get<uint16_t>(list + 0x486u) & kPadCross) || (g.call(0x40EF70u, menu, n) == 2u && n == 6u)) return false;
    playerSettingsOpenAt(n == 4u ? MenuAt::kPeople : MenuAt::kSaves, !fight && g.call(0x40EF70u, menu, 4u) != 2u);
    s_entry = entry; s_was = n; s_menu = menu; g.put<uint32_t>(entry + 0x18u, 5u); return false;      // the way Settings goes
}
bool playerLoadsFast() { static const bool e = [] { const char *t = std::getenv("PS2X_FASTLOAD"); return !(t && t[0] == '0'); }(); return playerSetting("loading", e) != 0; }
