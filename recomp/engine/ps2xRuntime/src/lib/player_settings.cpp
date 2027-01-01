// Our settings inside the game's own Settings Menu (417a00). The lists and the pages with answers are objects of the game's own classes: its letters, its sounds, its pointer and the mark
// under the answer that is set. We only say what is written on them and what an answer does. The objects: docs/menu.md of the decompilation.
//   Settings Menu       six groups and End (class 164bc0, MenuSettingsList)
//   a group             the same class again: a name and what is set now in each row, Back below
//   a setting           the class of the page Vibration (164ef0): answers, the mark, an explanation. More than five answers scroll
//   sound, voices, battle camera    the game's own pages, opened from the groups Sound and Camera
//   people, saves in a fight        lists of the same kind, opened from the pause menu (playerSettingsOpenAt); their rows are made when they open
// Which page an object is stands in the object (kOurs | group << 16 | row), so a saved state made here can be loaded.
// What touches the window is done by the window's thread: s_wishes, playerSettingsFrame.
#include "runtime/player_buttons.h"
#include "runtime/player_guest.h"
#include "runtime/player_menu.h"
#include "runtime/player_people.h"
#include "runtime/player_saves.h"
#include "runtime/player_settings.h"
#include "runtime/player_symbols.h"
#include "runtime/player_window.h"
#include "raylib.h"
#include <algorithm>
#include <atomic>
#include <mutex>
#include <string>

extern uint32_t g_ownLine;                                      // player_attacks.cpp: the line that is written next
extern bool g_closePause;                                       // player_menu.cpp
extern std::atomic<int> g_scaleWish, g_rendererWish, g_gameWide; extern std::atomic<uint64_t> g_eeVBlanks;
bool playerLetters(uint8_t *ram, const std::string &text, std::string *raw);      // player_texts.cpp
uint32_t playerTextPut(uint8_t *ram, const std::string &bytes);
int playerTurbo(); int playerShape();      // player_menu.cpp
 bool playerLoadsFast();

namespace
{
// What a row opens
enum Kind { kAnswers, kSizes, kSymbols, kReset, kAction, kNative, kGo, kBook, kShow, kPerson, kSave };      // kGo: another list; kShow: only to be read; kPerson: the day of one; kSave: a save, number = which
enum Group { kTop, kScreen, kLight, kSound, kCamera, kPlay, kKeys, kSaves, kSaveTo, kLoadFrom, kPeople, kWho, kDay = kWho + kPeopleShown, kGroups };      // kWho: one list for each PeopleShown
struct Answer { int value; std::string text, brief, help; };     // brief: in the list, where there is less room; help: instead of the row's own
struct Row { std::string name; Kind kind = kAnswers; const char *key = ""; int number = 0; std::vector<Answer> answers; std::string help, is; };      // is: what stands at the right, where nothing is set
struct Page { std::string name; std::vector<Row> rows; };

const std::string kCard = " Needs Vulkan or DirectX 12.";
std::vector<Page> &pages()
{
    static std::vector<Page> all = [] {
    std::vector<Page> p(kGroups);
    p[kTop] = {"Settings Menu", {{"Display"}, {"Graphics"}, {"Audio"}, {"Camera"}, {"Gameplay"}, {"Controls"}}};
    p[kScreen] = {"Display", {
        {"Display mode", kAnswers, "window", 0, {{kWindowed, "Windowed"}, {kBorderless, "Borderless", "", "Fills the screen. Switching to other programs is quick."}, {kFullScreen, "Fullscreen"}}, "{window} toggles fullscreen at any time."},
        {"Resolution", kSizes, "screen", 0, {}, "Size of the window, or the fullscreen resolution."},
        {"Aspect ratio", kAnswers, "shape", 0, {{-1, "Automatic", "", "Matches the window."}, {0, "4:3"}, {1, "16:9"}, {2, "21:9", "", "Ultrawide."}}, "Shape of the picture."},
        {"Render scale", kAnswers, "resolution", 0, {{0, "Automatic", "", "Matches the window size."}, {1, "1x (576 x 416)", "1x"}, {2, "2x (1152 x 832)", "2x"}, {3, "3x (1728 x 1248)", "3x"}, {4, "4x (2304 x 1664)", "4x"}}, "Higher is sharper but slower. The software renderer goes up to 2x."},
        {"Frame rate", kAnswers, "fps", 0, {{0, "Original", "", "60 FPS, 30 FPS in battle."}, {60, "60 FPS", "", "60 FPS everywhere."}, {120, "120 FPS", "", "Needs a 120 Hz display. Cutscenes keep their original rate."}}, ""},
        {"V-Sync", kAnswers, "vsync", 0, {{1, "On"}, {0, "Off", "", "Lowest input delay, but the picture may tear."}}, "Prevents tearing."},
        {"Renderer", kAnswers, "renderer", 0, {{0, "Software", "", "Runs on the processor. Most compatible."}, {1, "Vulkan"}, {2, "DirectX 12"}}, "Runs on the graphics card. Needed for the new graphics effects. Experimental."}}};
    p[kLight] = {"Graphics", {
        {"Ambient occlusion", kAnswers, "shading", 0, {{0, "Off"}, {1, "Normal"}, {2, "High"}}, "Soft shading in corners and under characters." + kCard},
        {"Dynamic lights", kAnswers, "lamps", 0, {{0, "Off"}, {1, "Normal"}, {2, "High"}, {3, "Normal, shadows", "+ Shadows"}, {4, "High, shadows", "High + Shadows"}}, "Lamps, windows and fire light their surroundings." + kCard},
        {"Character shadows", kAnswers, "shadows", 0, {{0, "Hard", "", "As in the original."}, {1, "Soft"}, {2, "Very soft"}}, "Softness of character shadows." + kCard},
        {"Sun shadows", kAnswers, "sun", 0, {{0, "Off"}, {1, "Normal"}, {2, "High"}}, "Objects outdoors cast shadows." + kCard},
        {"Textures", kAnswers, "textures", 0, {{0, "Original"}, {1, "Custom", "", "Loads replacements from the textures folder." + kCard}, {2, "Custom and export", "Export", "Also exports the original textures to that folder." + kCard}}, "Texture replacement."},
        {"CRT filter", kAnswers, "tvlook", 0, {{0, "Off"}, {1, "Aperture grille", "Grille"}, {2, "Slot mask"}, {3, "Shadow mask"}}, "Imitates an old TV screen." + kCard}}};
    p[kSound] = {"Audio", {
        {"Output", kNative, "", 0, {{1, "Mono"}, {2, "Stereo"}, {3, "Headphones"}}},
        {"Master volume", kAnswers, "volume", 0, {{10, "100%"}, {9, "90%"}, {8, "80%"}, {7, "70%"}, {6, "60%"}, {5, "50%"}, {4, "40%"}, {3, "30%"}, {2, "20%"}, {1, "10%"}, {0, "Mute"}}, "Volume of music, voices and effects."},
        {"Voices", kNative, "", 1, {{1, "Voice only"}, {2, "Voice and text"}, {3, "Text only"}}}}};
    p[kCamera] = {"Camera", {
        {"Battle camera", kNative, "", 2, {{1, "Manual"}, {2, "Homing"}}},
        {"Camera control", kAnswers, "camera", 0, {{0, "Right stick"}, {1, "Stick and {l2} {r2}", "Both"}, {2, "{l2} and {r2}", "", "Original controls."}}, "Rotates the camera in battle. Keyboard: {looks}."},
        {"Free look", kAnswers, "look", 0, {{1, "On"}, {0, "Off"}}, "Look around with the right stick while exploring."},
        {"Camera speed", kAnswers, "camspeed", 0, {{0, "Slow"}, {1, "Normal"}, {2, "Fast"}}, "Camera sensitivity."},
        {"Invert camera", kAnswers, "camturn", 0, {{0, "Off"}, {1, "Vertical"}, {2, "Horizontal"}, {3, "Both"}}, "Inverts the camera axes."}}};
    p[kPlay] = {"Gameplay", {
        {"Turbo speed", kAnswers, "turbo", 0, {{2, "2x"}, {3, "3x"}, {4, "4x"}, {6, "6x"}, {8, "8x"}, {16, "Unlimited"}}, "{turbo} or R3 toggles turbo."},
        {"Battle control", kAnswers, "battle", 0, {{0, "Manual", "", "{l2} and {r2} switch characters in battle."}, {1, "Auto", "", "The whole party fights automatically."}}, ""},
        {"Auto pause", kAnswers, "away", 0, {{1, "On"}, {0, "Off"}}, "Pauses when the window loses focus or the controller disconnects."},
        {"Intro logos", kAnswers, "logos", 0, {{0, "Skip"}, {1, "Show"}}, "Takes effect after a restart."},
        {"Loading times", kAnswers, "loading", 0, {{1, "Fast"}, {0, "Original"}}, "Length of the fade between areas."},
        {"Mods", kAnswers, "mods", 0, {{0, "Off"}, {1, "On"}}, "Enables installed mods. Some take effect in the next area."}}};
    p[kKeys] = {"Controls", {
        {"Button icons", kSymbols, "symbols", 0, {{kSymbolsAuto, "Automatic", "", "Follows the device used last."}, {kSymbolsSony, "PlayStation"}, {kSymbolsXbox, "Xbox"}, {kSymbolsKeys, "Keyboard"}}, "Icons shown in the game."},
        {"Vibration", kAnswers, "rumble", 0, {{0, "Off"}, {1, "Low"}, {2, "Normal"}, {3, "High"}}, "Controller vibration."},
        {"Restore defaults", kReset, "", 0, {{0, "No"}, {1, "Yes"}}, "Resets all keys and buttons to default."}}};
    for (int a = 0; a < kActions; ++a) { std::string n = actionName(a), what; if (const size_t cut = n.find_first_of(":,"); cut != std::string::npos) { what = "In the game: " + n.substr(cut + 2) + ". "; n.resize(cut); } if (a == kActWindow) n = "Fullscreen"; p[kKeys].rows.push_back({n, kAction, "", a, {}, what}); }
    return p; }();
    return all;
}

// ---- what is set, and what a choice does
std::mutex s_lock; std::vector<std::pair<std::string, int>> s_wishes; std::vector<Size> s_sizes; Size s_size{}; int s_kind = kWindowed; double s_wished = -10.0;      // under s_lock
std::atomic<int> s_catch{0}; std::atomic<int> s_catchAction{0}, s_catchCell{0}; std::atomic<uint32_t> s_changed{0u};      // s_catch: 1 = until all is let go, 2 = waiting for the new one, 3 = until that is let go
int packed(Size s) { return s.first * 10000 + s.second; }

std::vector<Answer> answersOf(const Row &r)
{
    if (r.kind == kSizes)
    {
        std::lock_guard<std::mutex> l(s_lock); std::vector<Answer> a; auto all = s_sizes; const bool fixed = s_kind == kBorderless; if (std::find(all.begin(), all.end(), s_size) == all.end()) all.push_back(s_size); std::sort(all.rbegin(), all.rend());
        for (const Size &s : all) if (!fixed || s == s_size) a.push_back({packed(s), std::to_string(s.first) + " x " + std::to_string(s.second), "", fixed ? "Borderless uses the desktop resolution. To change it, choose Windowed or Fullscreen." : ""}); return a;
    }
    if (r.kind != kAction) return r.answers;
    static const char *const kCells[kColumns] = {"Key: ", "Alternate key: ", "Controller: "}; std::vector<Answer> a; for (int c = 0; c < kColumns; ++c) { const std::string is = boundName(r.number, c); a.push_back({c, kCells[c] + (is == "-" ? "Not set" : is)}); } return a;
}
int now(const Guest &g, const Row &r)
{
    const std::string k = r.key; if (r.kind == kNative) { static const uint32_t kRead[] = {0x4192E0u, 0x419060u, 0x418ED0u}; return (int)g.call(kRead[r.number], 0u); }
    if (r.kind == kReset) return 0; if (r.kind == kAction || r.kind >= kGo) return -99;
    if (k == "window") { std::lock_guard<std::mutex> l(s_lock); return s_kind; } if (k == "screen") { std::lock_guard<std::mutex> l(s_lock); return packed(s_size); }
    if (k == "shape") return std::max(playerShape(), -1); if (k == "turbo") return playerTurbo(); if (k == "loading") return playerLoadsFast(); if (k == "renderer") return g_rendererWish;
    if (k == "resolution") { static const char *const e = std::getenv("PS2X_SCALE"); return playerSetting("resolution", e ? std::atoi(e) : 1) == 0 ? 0 : g_scaleWish.load(); }
    return playerSetting(r.key, k == "textures" || k == "camspeed" || k == "look" || k == "away" || k == "vsync" ? 1 : k == "volume" ? 10 : k == "fps" ? 60 : 0);
}
struct Asked { bool load = false; int number = -1; } s_asked;      // a save being written or read
int s_heard = 0;
void choose(const Row &r, int to)
{
    if (r.kind == kSave)
    {
        if (to == 0) return; const auto all = saveFiles(); if (r.number < 0 || r.number >= (int)all.size()) return; std::string t; bool good; while (saveStateTold(s_heard, t, good)) {}
        s_asked = {to == 2, r.number}; if (to == 2) saveFileLoad(all[r.number]); else saveFileWrite(all[r.number]); return;
    }
    const std::string k = r.kind == kReset ? "@reset" : r.key; if (r.kind == kReset && to == 0) return;
    if (k != "window" && k != "screen" && k != "@reset") playerChangeSetting(r.key, to);
    if (k == "resolution" && to > 0) g_scaleWish = to; if (k == "renderer") g_rendererWish = to;
    if (k != "window" && k != "screen" && k != "@reset" && k != "shape") return;
    std::lock_guard<std::mutex> l(s_lock); s_wishes.push_back({k, to}); s_wished = -1.0; if (k == "window") s_kind = to; if (k == "screen") s_size = {to / 10000, to % 10000};
}

// ---- lists that are made when they open
std::string hour(uint32_t minute) { char t[16]; std::snprintf(t, sizeof t, "%u:%02u", minute / 60u, minute % 60u); return minute >= 1440u ? "midnight" : t; }
std::string doorsTo(int n) { return n < 0 ? "" : n == 0 ? ", here" : ", " + std::to_string(n) + (n == 1 ? " door" : " doors"); }
uint32_t s_one = 0u; int s_from = kWho; bool s_book = false; std::atomic<bool> s_bookChosen{false}; MenuAt s_openAt = MenuAt::kSettings;      // s_one, s_from: whose day, and the list it was chosen from
void makeGroup(int group)
{
    Page &p = pages()[group]; p.rows.clear(); static const char *const kWhom[kPeopleShown] = {"Friends", "In this area", "Nearby areas", "All characters"};
    if (group == kSaves) p = {"Save, Load", {{"Save", kGo, "", kSaveTo}, {"Load", kGo, "", kLoadFrom}}};
    else if (group == kSaveTo || group == kLoadFrom)
    {
        const bool load = group == kLoadFrom; p.name = load ? "Load" : "Save"; const auto all = saveFiles();
        for (int k = 0; k < (int)all.size(); ++k)
        {
            const SaveFile &f = all[k]; if (load && !f.used) continue; Row r{f.name, kSave, "", k}; r.is = s_asked.number == k && !s_asked.load ? "Saving..." : !f.used ? "Empty" : (f.where.empty() ? "" : f.where + (f.told ? ", level " + std::to_string(f.info.level) : ""));
            r.answers = {{0, "No"}, {load ? 2 : 1, "Yes"}}; r.help = (load ? "Load this save? Unsaved progress will be lost. " : f.used ? "Overwrite this save? " : "Save to this slot? ") + (f.used ? "Saved: " + f.when + "." : ""); p.rows.push_back(r);
        }
        if (p.rows.empty()) p.rows.push_back({"No saves.", kShow});
    }
    else if (group == kPeople) { p = {"People", {}}; if (s_book) p.rows.push_back({"Friends book", kBook}); for (int k = 0; k < kPeopleShown; ++k) p.rows.push_back({kWhom[k], kGo, "", kWho + k}); }
    else if (group >= kWho && group < kWho + kPeopleShown)
    {
        const int shown = group - kWho; const PeopleNow now = peopleNow((PeopleShown)shown); p.name = std::string(kWhom[shown]) + ", " + hour(now.minute); if (shown == kNear) p.name = "Nearby, " + hour(now.minute);
        for (const Person &o : now.people) { Row r{o.name + (o.isFriend && shown != kFriends ? " (friend)" : ""), kPerson, "", (int)o.who}; r.is = o.with ? "In party" : o.doors == 0 ? "here" : placeName(o.room) + doorsTo(o.doors); p.rows.push_back(r); }
        if (p.rows.empty()) p.rows.push_back({shown == kFriends ? "No friends yet." : "No one.", kShow});
    }
    else if (group == kDay)
    {
        const PeopleNow now = peopleNow(kEverybody); const auto o = std::find_if(now.people.begin(), now.people.end(), [](const Person &x) { return x.who == s_one; }); if (o == now.people.end()) { p = {"No one", {{"No one.", kShow}}}; return; } p.name = o->name;
        const auto line = [&](std::string name, std::string is) { Row r{std::move(name), kShow}; r.is = std::move(is); p.rows.push_back(r); };
        if (o->plan == Plan::kWithJack) line("Now", "In party");
        else if (o->day.empty()) { line("Now", placeName(o->room) + doorsTo(o->doors)); line("Later", "Unknown"); }
        for (const Stay &s : o->day) line((&s == &o->day[0] ? "Now" : hour(s.from)) + " to " + hour(s.to), !s.known ? "Depends on the story" : s.room ? placeName(s.room) + doorsTo(s.doors) : "Unavailable");
        for (size_t k = 0; k < o->way.size(); ++k) line(k ? "" : "Route", placeName(o->way[k]));
    }
}
int parentOf(int group) { return group == kDay ? s_from : group >= kWho ? (int)kPeople : group == kSaveTo || group == kLoadFrom ? (int)kSaves : (int)kTop; }
bool root(int group) { return group == kTop || group == kSaves || group == kPeople; }      // their rows are only names, and Back leads out of the menu

// ---- writing
std::string spelled(std::string t)                              // the names of keys as they are now
{
    const auto sign = [](int a) { std::string s = symbolOf(a, symbolsNow()); static const char *const kShapes[] = {"", "Triangle", "Circle", "Cross", "Square", "up", "right", "down", "left"}; return s.size() == 1 && s[0] > 0 && s[0] < 9 ? std::string(kShapes[(int)s[0]]) : s; };
    const auto put = [&](const char *what, const std::string &by) { for (size_t at; (at = t.find(what)) != std::string::npos;) t.replace(at, std::strlen(what), by); };
    put("{l2}", sign(kActL2)); put("{r2}", sign(kActR2)); put("{cross}", sign(kActCross)); put("{triangle}", sign(kActTriangle)); put("{turbo}", keysOf(kActTurbo)); put("{window}", keysOf(kActWindow));
    put("{looks}", keysOf(kActLookUp) + " " + keysOf(kActLookLeft) + " " + keysOf(kActLookDown) + " " + keysOf(kActLookRight)); return t;
}
std::string letters(const Guest &g, const std::string &t)        // a letter the game does not have is left out
{
    std::string r; if (playerLetters(g.ram, t, &r)) return r; r.clear(); for (const char c : t) { std::string one; if (playerLetters(g.ram, std::string(1, c), &one)) r += one; } return r;
}
std::string wrapped(const Guest &g, const std::string &t, size_t most)
{
    std::string r; size_t from = 0; while (from < t.size()) { size_t to = t.size(); if (to - from > most) { to = t.rfind(' ', from + most); if (to == std::string::npos || to <= from) to = from + most; } if (from) r.append("\n\0", 2); r += letters(g, t.substr(from, to - from)); from = to; while (from < t.size() && t[from] == ' ') ++from; } return r;
}
void write(const Guest &g, uint32_t page, uint32_t part, const std::string &raw, uint32_t letters_ = 0u, uint32_t colour = 0xFFFFFFFFu)
{
    const uint32_t p = g.call(0x320830u, page, part), owner = g.call(0x320F20u, page, letters_); if (p == 0u || raw.empty()) return; const uint32_t n = (uint32_t)raw.size() / 2u;
    std::string line(8, '\0'); std::memcpy(line.data(), &n, 4); const uint32_t at = playerTextPut(g.ram, line + raw + std::string(4, '\0')); if (at == 0u) return;
    g_ownLine = at; g.call(g.word(g.word(p + 4u) + 8u + 4u * 15u), p, owner, 1u, colour); g_ownLine = 0u;
}
// Words that need more room than there is become smaller. A letter is about 14 wide.
std::string fitted(const Guest &g, const std::string &t, int room)
{
    const int wide = (int)t.size() * 14; if (wide <= room) return letters(g, t); const uint16_t w = (uint16_t)std::max(0x1000 * room / wide, 0x800), small[3] = {3u | 0x21u << 8, w, (uint16_t)std::min(0x1000, w + 0x300)}, usual[3] = {3u | 0x21u << 8, 0x1000u, 0x1000u};
    return std::string((const char *)small, 6) + letters(g, t) + std::string((const char *)usual, 6);
}
void place(const Guest &g, uint32_t page, uint32_t part, int x, int y)
{
    const uint32_t p = g.call(0x320830u, page, part), s = p ? g.word(p + 0xCu) : 0u; if (s == 0u) return; g.put<int16_t>(s + 0x14u, (int16_t)x); g.put<int16_t>(s + 0x16u, (int16_t)y); g.put<uint16_t>(s + 2u, g.get<uint16_t>(s + 2u) | 1u);
}

// The parts of a widget are told once how wide the picture is, when they are made. Has it changed since, they are told again (as MenuSetting_Reshape 419b40 does, for the texts: with the mark it makes it too long).
void reshape(const Guest &g, uint32_t widget, uint32_t parts)
{
    const uint32_t narrow = g.get<uint8_t>(g.saved()) & 2u ? 0u : 0x8000000u;
    for (uint32_t k = 1u; k <= parts; ++k) if (const uint32_t p = g.call(0x320830u, widget, k), s = p ? g.word(p + 0xCu) : 0u; s != 0u) { g.put<uint32_t>(s + 0xCu, (g.word(s + 0xCu) & ~0x8000000u) | narrow); g.put<uint16_t>(s + 2u, g.get<uint16_t>(s + 2u) | 9u); g.call(0x325E70u, p, g.word(p + 0xCu)); }
}
// The marks under the answers (parts 11 to 15) keep what they were told; they only have to be written again, for they stand there as they were in the old shape.
void remark(const Guest &g, uint32_t page) { for (uint32_t k = 11u; k <= 15u; ++k) if (const uint32_t p = g.call(0x320830u, page, k), s = p ? g.word(p + 0xCu) : 0u; s != 0u) { g.put<uint16_t>(s + 2u, g.get<uint16_t>(s + 2u) | 9u); g.call(0x325E70u, p, s); } }

// ---- the lists
constexpr uint32_t kOurs = 0x5A000000u, kLast = 0xFFFFu; constexpr int kLines = 6, kFive = 5;
int s_first[kGroups] = {}, s_firstAnswer = 0;                  // what stands in the first line
uint32_t name(int group, uint32_t row) { return kOurs | (uint32_t)group << 16 | row; }
bool ours(uint32_t n) { return (n & 0xFF000000u) == kOurs && ((n >> 16) & 0xFFu) < kGroups; }
int groupOf(uint32_t n) { return (int)(n >> 16 & 0xFFu); }
const Row *rowOf(uint32_t n) { if (!ours(n)) return nullptr; const auto &rows = pages()[groupOf(n)].rows; return (n & 0xFFFFu) < rows.size() ? &rows[n & 0xFFFFu] : nullptr; }
uint32_t listName(const Guest &g, uint32_t list) { uint32_t n = g.word(list + 0xE8u); if (!ours(n)) { const int to = s_openAt == MenuAt::kSaves ? kSaves : s_openAt == MenuAt::kPeople ? kPeople : kTop; s_openAt = MenuAt::kSettings; if (to != kTop) makeGroup(to); n = name(to, 0u); g.put<uint32_t>(list + 0xE8u, n); g.put<uint32_t>(list + 0xD4u, n); } return n; }      // the game made it: the menu has just been opened
void show(int group, uint32_t n) { if (group >= kSaves && pages()[group].rows.empty()) makeGroup(group); const int rows = (int)pages()[group].rows.size(), row = (int)(n & 0xFFFFu); int &f = s_first[group]; if (row < rows) f = std::clamp(f, std::max(0, row - kLines + 1), row); f = std::clamp(f, 0, std::max(0, rows - kLines)); }
uint32_t menuOf(const Guest &g, uint32_t widget) { const uint32_t page = g.word(widget + 0xC8u); return page ? g.call(g.word(g.word(page) + 8u + 4u * 28u), page) : 0u; }

void listWrite(const Guest &g, uint32_t list)                   // MenuSettingsList_Write 418c50
{
    const uint32_t n = listName(g, list); const int group = groupOf(n); show(group, n); const auto &p = pages()[group]; const int rows = (int)p.rows.size(), first = s_first[group]; g.call(0x320D80u, list);
    const bool narrow = g_gameWide == 0; std::string title = letters(g, p.name); if (rows > kLines) { static const uint16_t kSmall[3] = {3u | 0x21u << 8, 0xB00u, 0xB00u}, kSmaller[3] = {3u | 0x21u << 8, 0x780u, 0xA00u}; title.append((const char *)(narrow && group >= kSaves ? kSmaller : kSmall), 6); title += letters(g, std::string(narrow ? " " : "   ") + std::to_string(first + 1) + " - " + std::to_string(std::min(rows, first + kLines)) + " of " + std::to_string(rows)); }
    const int x = root(group) ? -13 : -165; write(g, list, 1u, title);
    for (int k = 0; k < kLines; ++k)
    {
        place(g, list, 2u + k, x, -130 + 44 * k); if (first + k >= rows) continue; const Row &r = p.rows[first + k]; std::string t = root(group) || r.is.empty() ? letters(g, r.name) : fitted(g, r.name, narrow && r.kind >= kGo ? 195 : 235);      // 4:3 shows less at the right
        if (!root(group))
        {
            std::string is = r.is; if (r.kind == kAction) { const std::string key = keysOf(r.number), button = boundName(r.number, kButton); is = key == "-" ? button : button == "-" ? key : key + ", " + button; }
            else if (r.kind != kReset && r.kind < kGo) { const int v = now(g, r); for (const Answer &a : answersOf(r)) if (a.value == v) is = a.brief.empty() ? a.text : a.brief; }
            const uint16_t at[3] = {4u | 0x20u << 8, (uint16_t)(group == kKeys && r.kind == kAction ? 190 : narrow && r.kind >= kGo ? 205 : 250), 0u}; t.append((const char *)at, 6); t += r.kind >= kGo ? fitted(g, is, narrow ? 265 : 330) : letters(g, spelled(is));
        }
        write(g, list, 2u + k, t);
    }
    if (group != kTop) place(g, list, 8u, root(group) ? -165 : x, 145); write(g, list, 8u, letters(g, group == kTop ? "End" : "Back"));
}
// One entry of the menu for each line, and Back or End. Where more lines follow, there is no neighbour: listPressed scrolls.
void listFill(const Guest &g, uint32_t list, bool find)         // MenuSettingsList_FillMenu 418a30
{
    const uint32_t n = listName(g, list), menu = menuOf(g, list); const int group = groupOf(n), rows = (int)pages()[group].rows.size(), first = s_first[group], lines = std::min(rows, kLines); if (menu == 0u) return; g.call(0x31FE50u, menu); uint32_t e[kLines + 1];
    for (int k = 0; k < lines; ++k) e[k] = g.call(0x31FD10u, menu, list, 2u + k, name(group, (uint32_t)(first + k))); e[lines] = g.call(0x31FD10u, menu, list, 8u, name(group, kLast));
    for (int k = 0; k <= lines; ++k) { const int next = (k + 1) % (lines + 1); if (k == lines - 1 && first + lines < rows) { g.put<uint32_t>(e[k] + 0xCu, 0u); continue; } g.put<uint32_t>(e[k] + 0xCu, e[next]); g.put<uint32_t>(e[next] + 8u, e[k]); }
    if (first + lines < rows) g.put<uint32_t>(e[lines] + 8u, e[lines - 1]); if (first > 0) g.put<uint32_t>(e[0] + 8u, 0u); if (find) g.call(0x31DD00u, list);
}
// The entries keep their places in the menu's own table, so the hand may stay on its line while they are renamed.
void listScroll(const Guest &g, uint32_t list, int group, int first)
{
    const int rows = (int)pages()[group].rows.size(), to = std::clamp(first, 0, std::max(0, rows - kLines)); if (to == s_first[group]) return; s_first[group] = to; g.put<uint32_t>(list + 0xE8u, name(group, (uint32_t)to));
    const uint32_t menu = menuOf(g, list); for (int k = 0; k < kLines; ++k) g.put<uint32_t>(menu + 0xD4u + 0x1Cu * k + 0x18u, name(group, (uint32_t)(to + k)));
    const uint32_t e0 = menu + 0xD4u, e6 = e0 + 0x1Cu * (kLines - 1), back = e6 + 0x1Cu; g.put<uint32_t>(e0 + 8u, to > 0 ? 0u : back); g.put<uint32_t>(e6 + 0xCu, to + kLines < rows ? 0u : back); listWrite(g, list);
}
uint32_t s_refused = 0u;                                        // the sound for "no": it may have to wait, so the game runs it in place of the function we have done
bool listPressed(const Guest &g, uint32_t list, uint32_t entry, uint32_t held, uint32_t fresh)      // before MenuSettingsList_Pressed 418b70
{
    if (entry == 0u || (g.word(list + 0xD8u) & 0xFFu) == 0u) return false; const uint32_t n = g.word(entry + 0x18u); if (!ours(n)) return false; if (const Row *r = (fresh & 0x4000u) ? rowOf(n) : nullptr; r && r->kind == kShow) { s_refused = list + 0xD0u; return true; } if (fresh & 0x6000u) return false;
    const int group = groupOf(n), rows = (int)pages()[group].rows.size(), first = s_first[group], row = (int)(n & 0xFFFFu); if (rows <= kLines) return false;
    if (fresh & (kPadL1 | kPadL2)) listScroll(g, list, group, first - kLines); else if (fresh & (kPadR1 | kPadR2)) listScroll(g, list, group, first + kLines);
    else if (held & kPadUp) { if ((uint32_t)row == kLast) listScroll(g, list, group, rows); else if (row == first && first > 0) listScroll(g, list, group, first - 1); }
    else if (held & kPadDown) { if ((uint32_t)row == kLast) listScroll(g, list, group, 0); else if (row == first + kLines - 1 && first + kLines < rows) listScroll(g, list, group, first + 1); }
    return false;
}

// ---- a page with answers
uint32_t pageName(const Guest &g, uint32_t page) { return g.word(page + 4u) == 0x164EF0u ? g.word(page + 0xE8u) : 0u; }
int isSet(const Guest &g, const Row &r) { const auto a = answersOf(r); const int v = now(g, r); for (int k = 0; k < (int)a.size(); ++k) if (a[k].value == v) return k; return -1; }
void answersWrite(const Guest &g, uint32_t page, const Row &r)  // SettingVibration_Write 4197a0
{
    const auto a = answersOf(r); const int n = (int)a.size(); s_firstAnswer = std::clamp(s_firstAnswer, 0, std::max(0, n - kFive)); g.call(0x320D80u, page); const int on = s_firstAnswer + std::max((int)g.word(page + 0xE4u), 1) - 1;
    std::string title = letters(g, r.name); if (n > kFive) { static const uint16_t kSmall[3] = {3u | 0x21u << 8, 0xB00u, 0xB00u}; title.append((const char *)kSmall, 6); title += letters(g, "   " + std::to_string(s_firstAnswer + 1) + " - " + std::to_string(std::min(n, s_firstAnswer + kFive)) + " of " + std::to_string(n)); }
    write(g, page, 1u, title); for (int k = 0; k < kFive && s_firstAnswer + k < n; ++k) write(g, page, 2u + k, letters(g, spelled(a[s_firstAnswer + k].text)));
    const int set = isSet(g, r); if (set < s_firstAnswer || set >= s_firstAnswer + kFive) for (uint32_t k = 0xBu; k <= 0xFu; ++k) if (const uint32_t f = g.call(0x320210u, page, 2u, k)) { g.put<uint8_t>(f + 0x1Du, 0u); }      // the mark is out of sight
    g.call(0x419C50u, page); std::string help = on < n && !a[on].help.empty() ? a[on].help : r.help;
    if (r.kind == kAction) help = s_catch != 0 ? on == kButton ? "Press a controller button. Esc: cancel." : "Press a key. Esc: cancel." : r.help + "{cross}: change. {triangle}: clear. Bindings already in use are swapped.";
    write(g, page, 8u, wrapped(g, spelled(help), 34u)); const uint32_t p = g.call(0x320830u, page, 8u); if (p) g.call(g.word(g.word(p + 4u) + 0x80u), p, 0x1Cu);
}
void answersPressed(const Guest &g, uint32_t page, const Row &r, uint32_t entry, uint32_t held, uint32_t fresh)      // before MenuSetting_Pressed 419d80
{
    if (entry == 0u || (g.word(page + 0xD8u) & 0xFFu) == 0u) return; const int line = (int)g.word(entry + 0x18u), n = (int)answersOf(r).size(); if (line < 1 || line > kFive) return;
    if (r.kind == kAction && (fresh & 0x1000u)) { std::lock_guard<std::mutex> l(s_lock); s_wishes.push_back({"@none", r.number * kColumns + line - 1}); return; }
    if (n <= kFive || (fresh & 0x6000u)) return; int first = s_firstAnswer; if ((held & kPadUp) && line == 1) --first; if ((held & kPadDown) && line == kFive) ++first; if (fresh & (kPadL1 | kPadL2)) first -= kFive; if (fresh & (kPadR1 | kPadR2)) first += kFive;
    first = std::clamp(first, 0, n - kFive); if (first == s_firstAnswer) return; s_firstAnswer = first; answersWrite(g, page, r);
}

// ---- the menu itself
void add(const Guest &g, uint32_t menu, uint32_t widget) { const uint32_t page = g.word(menu + 0x14u); g.call(g.word(g.word(page + 0xCu) + 8u + 4u * 4u), page, widget); }
void leave(const Guest &g, uint32_t widget) { g.call(g.word(g.word(widget + 4u) + 8u + 4u * 2u), widget); }
uint32_t make(const Guest &g, uint32_t size, uint32_t table, uint32_t side) { const uint32_t o = g.call(0x124F10u, size, 0u); if (o == 0u) return 0u; g.call(0x31DF10u, o); g.put<uint32_t>(o + 4u, table); g.put<uint32_t>(o + 0xD0u, side); g.put<uint32_t>(o + 0xE4u, 0u); return o; }
void openList(const Guest &g, uint32_t menu, uint32_t n) { const uint32_t o = make(g, 0xECu, 0x164BC0u, 0x164BECu); if (o == 0u) return; g.put<uint32_t>(o + 0xE8u, n); g.put<uint32_t>(menu + 0x1Cu, o); add(g, menu, o); }

bool update(const Guest &g, uint32_t menu)                      // before Settings_Update 417a00
{
    if (g.call(0x2B1770u, g.word(0x37FE58u), 0u) == 1u) return true;       // the screen fades
    { std::string told; bool good = false; while (saveStateTold(s_heard, told, good)) if (s_asked.number >= 0) { s_asked = {}; for (const int k : {(int)kSaveTo, (int)kLoadFrom}) makeGroup(k); if (const uint32_t l = g.word(menu + 0x1Cu); l && groupOf(listName(g, l)) >= kSaves) listWrite(g, l); } }
    if (static bool ends = false; saveFileJustLoaded() || ends)     // a save that was made in this list has just been loaded: out of the menus
    {
        const uint32_t page = g.word(menu + 0x20u), l = g.word(menu + 0x1Cu); const uint32_t n = page ? pageName(g, page) : l ? listName(g, l) : 0u; const int group = ours(n) ? groupOf(n) : -1; ends = ends || group == kSaves || group == kSaveTo || group == kLoadFrom;
        if (ends && l) { g.put<uint32_t>(l + 0xE8u, name(kTop, kLast)); g.put<uint32_t>(l + 0xE4u, 1u); g.put<uint8_t>(l + 0xD8u, 0u); ends = false; g_closePause = true; return false; }
        if (ends && page && (g.word(page + 0xD8u) & 0xFFu)) { g.put<uint32_t>(page + 0xE4u, 0u); g.call(g.word(g.word(page + 4u) + 8u + 4u * 34u), page, 0u); }
    }
    static uint32_t seen = 0u; const uint32_t changed = s_changed, open = g.word(menu + 0x20u), list = g.word(menu + 0x1Cu);
    if (changed != seen) { seen = changed; if (open && ours(pageName(g, open)) && (g.word(open + 0xD8u) & 0xFFu)) if (const Row *r = rowOf(pageName(g, open))) answersWrite(g, open, *r); }
    static int wide = -1, soon = 0; if (g_gameWide != wide) { if (wide >= 0) soon = 12; wide = g_gameWide; }
    if (soon > 0 && (soon-- == 12 || soon == 0))                // at once, and again when 21:9 has got its own numbers
    {
        if (g.word(menu + 0x18u)) g.call(0x418920u, g.word(menu + 0x18u)); if (g.word(menu + 0x10u)) g.call(0x418830u, g.word(menu + 0x10u));      // background and pointer
        if (open) { reshape(g, open, 8u); if (const Row *r = rowOf(pageName(g, open))) { answersWrite(g, open, *r); remark(g, open); } else g.call(g.word(g.word(open + 4u) + 8u + 4u * 5u), open); }
        if (list) { reshape(g, list, 8u); listWrite(g, list); }
    }
    if (list == 0u || (g.word(list + 0xD8u) & 0xFFu) != 0u) return false;       // a page that is done: the game brings the list back, with the row we have put at +28
    const uint32_t n = listName(g, list), how = g.word(list + 0xE4u); const int group = groupOf(n); const uint32_t row = n & 0xFFFFu;
    if (root(group) && (how == 1u || row == kLast)) { if (group != kTop) g.put<uint32_t>(list + 0xE8u, name(kTop, kLast)); return false; }        // the end, as the game does it
    if (how != 1u && how != 2u) return false;
    if (how == 1u || row == kLast)
    {
        const int up = parentOf(group); uint32_t on = (uint32_t)(group - 1); if (up != kTop) { const auto &rows = pages()[up].rows; on = 0u; for (uint32_t k = 0; k < rows.size(); ++k) if (up == s_from && group == kDay ? rows[k].number == (int)s_one : rows[k].number == group) on = k; } openList(g, menu, name(up, on));
    }
    else if (group == kTop) { s_first[row + 1u] = 0; openList(g, menu, name((int)row + 1, 0u)); }
    else if (const Row *r = rowOf(n))
    {
        static const uint32_t kPages[][2] = {{0x164E20u, 0x164E4Cu}, {0x164D50u, 0x164D7Cu}, {0x164C80u, 0x164CACu}}; g.put<uint32_t>(menu + 0x28u, n); uint32_t o;
        if (r->kind == kBook) { s_bookChosen = true; g.put<uint32_t>(list + 0xE8u, name(kTop, kLast)); return false; }
        if (r->kind == kGo || r->kind == kPerson) { const int to = r->kind == kGo ? r->number : (int)kDay; if (to == kDay) { s_one = (uint32_t)r->number; s_from = group; } makeGroup(to); s_first[to] = 0; openList(g, menu, name(to, 0u)); leave(g, list); return true; }
        if (r->kind == kShow) { openList(g, menu, n); leave(g, list); return true; }
        if (r->kind == kNative) o = make(g, 0xE8u, kPages[r->number][0], kPages[r->number][1]);
        else { o = make(g, 0xECu, 0x164EF0u, 0x164F1Cu); if (o) g.put<uint32_t>(o + 0xE8u, n); const int set = isSet(g, *r); s_firstAnswer = std::max(0, set - kFive / 2); s_firstAnswer = std::clamp(s_firstAnswer, 0, std::max(0, (int)answersOf(*r).size() - kFive)); }
        if (o == 0u) return true; g.put<uint32_t>(menu + 0x20u, o); add(g, menu, o); g.put<uint32_t>(menu + 0x1Cu, 0u);
    }
    leave(g, list); return true;
}
}

std::string pageLetters(const Guest &g, const std::string &text) { return letters(g, text); }
std::string pageFitted(const Guest &g, const std::string &text, int width) { return fitted(g, text, width); }
void pageWrite(const Guest &g, uint32_t page, uint32_t part, const std::string &raw, uint32_t owner, uint32_t colour) { write(g, page, part, raw, owner, colour); }
void playerSettingsOpenAt(MenuAt what, bool book) { s_openAt = what; s_book = book; }
bool playerSettingsBook() { return s_bookChosen.exchange(false); }

static std::atomic<uint64_t> s_alive{0u};                       // when the menu last ran
bool playerSettingsHook(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t &function)
{
    static const bool on = std::getenv("PS2X_OWNMENUS") != nullptr; if (!on) return false; const Guest g{ram, ctx, rt};
    if (g.word(0x417A00u) != 0x27BDFFC0u || g.word(0x417A04u) != 0x3C010038u || g.word(0x417A08u) != 0xFFBF0030u) return false;      // another program lies there
    const uint32_t a0 = GPR_U32(ctx, 4), a1 = GPR_U32(ctx, 5), a2 = GPR_U32(ctx, 6), a3 = GPR_U32(ctx, 7);
    switch (function)
    {
    case 0x417A00u: s_alive = g_eeVBlanks.load(); return update(g, a0);
    case 0x418C50u: listWrite(g, a0); return true;
    case 0x418A30u: listFill(g, a0, true); return true;
    case 0x418B70u:
    {
        s_refused = 0u; const bool done = listPressed(g, a0, a1, a2, a3); if (s_refused == 0u) return done; SET_GPR_S32(ctx, 4, (int32_t)s_refused); function = g.word(g.word(s_refused) + 8u + 4u * 2u); return false;
    }
    default: break;
    }
    const Row *const r = rowOf(pageName(g, a0)); if (r == nullptr) return false;
    switch (function)
    {
    case 0x4197A0u: answersWrite(g, a0, *r); return true;
    case 0x419730u: { const int k = isSet(g, *r) - s_firstAnswer; SET_GPR_S32(ctx, 2, k >= 0 && k < kFive ? k + 1 : 0); return true; }
    case 0x41A590u: SET_GPR_S32(ctx, 2, (int32_t)std::min<size_t>(answersOf(*r).size(), kFive)); return true;
    case 0x419760u:                                             // SettingVibration_Store: Cross on an answer
    {
        const auto a = answersOf(*r); const int k = s_firstAnswer + (int)g.word(a0 + 0xE4u) - 1; if (k < 0 || k >= (int)a.size()) return true;
        if (r->kind == kAction) { s_catchAction = r->number; s_catchCell = k; s_catch = 1; } else choose(*r, a[k].value); return true;
    }
    case 0x419F20u:
    {
        g.call(0x419F20u, a0); const uint32_t menu = menuOf(g, a0); if (menu && answersOf(*r).size() > (size_t)kFive) { g.put<uint32_t>(menu + 0xD4u + 8u, 0u); g.put<uint32_t>(menu + 0xD4u + 0x1Cu * (kFive - 1) + 0xCu, 0u); } return true;
    }
    case 0x419D80u:
        if (r->kind == kSave && (a3 & 0x4000u))                 // a question about a save: with the answer it is done, back to the list
        {
            const int k = a1 ? g.get<int>(a1 + 0x18u) - 1 : -1; const auto a = answersOf(*r); if (k < 0 || k >= (int)a.size() || (g.word(a0 + 0xD8u) & 0xFFu) == 0u) return true;
            choose(*r, a[k].value); g.call(g.word(g.word(a0 + 4u) + 8u + 4u * 34u), a0, 0u); SET_GPR_S32(ctx, 4, (int32_t)(a0 + 0xD0u)); function = g.word(g.word(a0 + 0xD0u) + 8u); return false;
        }
        answersPressed(g, a0, *r, a1, a2, a3); return false;
    default: return false;
    }
}

bool playerSettingsCatch() { return s_catch != 0; }
// Whoever has bound the keys badly still finds the way to put them right.
uint32_t playerSettingsKeys()
{
    if (g_eeVBlanks - s_alive > 10u) return 0u; static constexpr std::pair<int, uint32_t> kAlways[] = {{KEY_UP, kPadUp}, {KEY_DOWN, kPadDown}, {KEY_ENTER, kPadCross}, {KEY_KP_ENTER, kPadCross}, {KEY_BACKSPACE, kPadCircle}, {KEY_ESCAPE, kPadCircle}};
    uint32_t r = 0u; for (const auto &[k, b] : kAlways) if (IsKeyDown(k)) r |= b; return r;
}
// The window's thread, every frame.
void playerSettingsFrame()
{
    std::vector<std::pair<std::string, int>> wishes; { std::lock_guard<std::mutex> l(s_lock); wishes.swap(s_wishes); }
    for (const auto &[k, to] : wishes)
    {
        if (k == "window") windowWish((WindowKind)to); if (k == "screen") windowWish(Size{to / 10000, to % 10000}); if (k == "@reset") bindReset(); if (k == "@none") { bind(to / kColumns, to % kColumns, 0); ++s_changed; }
        if (k == "shape" && to >= 0 && windowKind() == kWindowed && !IsWindowMaximized())      // the window takes that shape too
        { const float shape = to == 0 ? 4.0f / 3.0f : to == 1 ? 16.0f / 9.0f : 64.0f / 27.0f; SetWindowSize(GetScreenWidth(), (int)(GetScreenWidth() / shape + 0.5f)); }
    }
    static double looked = -10.0, listed = -10.0; const double t = GetTime(); std::vector<Size> all; const bool list = t - listed > 2.0; if (list) { listed = t; all = windowSizes(); }
    { std::lock_guard<std::mutex> l(s_lock); if (s_wished == -1.0) s_wished = t; if (list) s_sizes = all; if (t - looked > 0.2 && t - s_wished > 1.0) { looked = t; s_kind = windowKind(); s_size = windowSize(); } }
    static double from = 0.0; if (s_catch == 0) return;
    if (s_catch == 2) { const int code = bindListen(s_catchCell != kButton); if (code > 0) ::bind(s_catchAction.load(), s_catchCell.load(), code); if (code != 0 || t - from > 10.0) s_catch = 3; }
    else if (bindQuiet()) { s_catch = s_catch == 1 ? 2 : 0; from = t; ++s_changed; }
}
