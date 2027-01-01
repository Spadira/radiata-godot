// Saving anywhere, in the game's own page for it (window 19): the same list, questions, messages and portraits. Where the game would look at a memory card, it gets our files.
//   the first question     "Save" and "Load" in place of the two folders (on the title screen it is passed over)
//   the list               quick save, 1 to 40; when loading, the game's own two folders are the last rows and lead to the page as it always was
// Only when the page was opened to load, from the pause menu or the title screen. Saving at beds and flags is untouched.
// The page's code exists twice: in the field at 3ac680, in the title program lower down, moved by a different distance for each piece. In a fight it is not there: player_settings.cpp.
#include "runtime/player_guest.h"
#include "runtime/player_menu.h"
#include "runtime/player_people.h"
#include "runtime/player_saves.h"
#include "runtime/player_settings.h"
#include "runtime/savestate_io.h"
#include <algorithm>
#include <atomic>
#include <chrono>
#include <ctime>
#include <filesystem>

extern bool g_closePause; extern std::atomic<bool> g_saveQuiet;      // player_menu.cpp; g_saveQuiet: the page says itself that it is saved

namespace
{
namespace fs = std::filesystem;
constexpr int kSlots = 40, kMost = 36, kShown = 4, kPlaceWide = 310;              // files, lines the page has room for, lines to be seen at once

// Two bytes of the page that the game leaves unused say what it is to us; so a state saved here can be loaded.
constexpr uint32_t kState = 0x7C6u, kMine = 0x7C7u; constexpr uint8_t kMark = 0xA5u;
enum Where { kQuestion, kOwn, kCards }; enum Next { kNone, kToOwn, kToCard1, kToCard2, kLeave };
struct State { int where = 0, next = 0, title = 0, part = 0; };
bool mine(const Guest &g, uint32_t page) { return page != 0u && g.get<uint8_t>(page + kMine) == kMark; }
State state(const Guest &g, uint32_t page) { const uint8_t b = g.get<uint8_t>(page + kState); return {b & 3, b >> 2 & 7, b >> 5 & 1, b >> 6 & 3}; }
void state(const Guest &g, uint32_t page, const State &s) { g.put<uint8_t>(page + kState, (uint8_t)(s.where | s.next << 2 | s.title << 5 | s.part << 6)); g.put<uint8_t>(page + kMine, kMark); }
bool loading(const Guest &g, uint32_t page) { return g.word(page + 0x7ACu) == 1u; }

enum Kind { kFile, kCard, kMore };
struct Line { Kind kind; int number; };
std::vector<SaveFile> s_files; std::vector<Line> s_lines; int s_seen = 0; bool s_asked = false; std::string s_last;      // s_last: the file written last, where the hand begins

void look(const Guest &g, uint32_t page)                        // what stands in the list; 36 lines are the most, then "More saves" leads on
{
    s_files = saveFiles(); s_lines.clear(); const bool load = loading(g, page); State s = state(g, page); std::vector<Line> all;
    for (int k = 0; k < (int)s_files.size(); ++k) if (!load || s_files[k].used) all.push_back({kFile, k});
    const int cards = load ? 2 : 0; if ((int)all.size() + cards > kMost)
    {
        const int room = kMost - cards - 1, parts = ((int)all.size() + room - 1) / room; s.part %= parts; state(g, page, s);
        all = {all.begin() + s.part * room, all.begin() + std::min((int)all.size(), (s.part + 1) * room)}; all.push_back({kMore, 0});
    }
    s_lines = all; for (int k = 0; k < cards; ++k) s_lines.push_back({kCard, k});
}
const Line *lineAt(const Guest &g, uint32_t page, uint32_t n) { if (s_lines.empty()) look(g, page); return n < s_lines.size() ? &s_lines[n] : nullptr; }

void fill(const Guest &g, uint32_t page)                        // as SavePage_FillLines does from a memory card: 36 lines of 20h bytes
{
    look(g, page); int newest = -1, count = 0;
    for (uint32_t k = 0; k < (uint32_t)kMost; ++k)
    {
        const uint32_t at = page + 0x32Cu + 0x20u * k; for (uint32_t b = 0; b < 0x20u; b += 4u) g.put<uint32_t>(at + b, 0u); if (k >= s_lines.size() || s_lines[k].kind != kFile) continue;
        const SaveFile &f = s_files[s_lines[k].number]; if (!f.used) continue; g.put<uint32_t>(at + 0x1Cu, 1u); ++count; if (newest < 0 || (s_last.empty() ? f.when > s_files[s_lines[newest].number].when : f.file == s_last)) newest = (int)k;
        if (f.told) { g.put<uint32_t>(at, f.info.seconds); g.put<uint16_t>(at + 4u, f.info.chapter & 0x1Fu); g.put<uint8_t>(at + 6u, f.info.flags); g.put<uint8_t>(at + 7u, f.info.level); for (uint32_t p = 0; p < 4u; ++p) g.put<uint32_t>(at + 8u + 4u * p, f.info.people[p]); }
    }
    const int first = loading(g, page) ? 0 : std::min<int>(1, (int)s_lines.size() - 1); g.put<int>(page + 0x7CCu, newest >= 0 ? newest : first); g.put<int>(page + 0x7D4u, count); g.put<uint32_t>(page + 0x7D0u, 0x24u);
}

// ---- the game's own parts
uint32_t s_field = 0u;                                          // 1: the field's program, 0: the title's
uint32_t at(uint32_t field, uint32_t title) { return s_field ? field : title; }
void setText(const Guest &g, uint32_t page, uint32_t line) { g.call(at(0x3AD860u, 0x388220u), page, line); }
void message(const Guest &g, uint32_t page, uint32_t line) { g.call(at(0x3ACD60u, 0x387720u), page, line); }
uint32_t method(const Guest &g, uint32_t w, uint32_t n, uint32_t a = 0u, uint32_t b = 0u, uint32_t c = 0u) { return g.call(g.word(g.word(w + 4u) + 8u + 4u * n), w, a, b, c); }
uint32_t s_sound = 0u, s_soundOf = 0u;                          // The sounds may have to wait, so they cannot be called from here: the game runs one in place of the function we have just done.
void soundAt(const Guest &g, uint32_t object, uint32_t n) { s_soundOf = object; s_sound = g.word(g.word(object) + 8u + 4u * n); }
void sound(const Guest &g, uint32_t w, uint32_t n) { soundAt(g, w + 0xD0u, n); }
bool moves(const Guest &g, uint32_t w) { return g.call(0x320360u, w, 0xFFFFFFFFu) != 0u || g.word(w + 0x94u) != g.word(w + 0x98u); }
void clear(const Guest &g, uint32_t w, uint32_t part) { if (const uint32_t p = g.call(0x320830u, w, part)) method(g, p, 32u); }
void say(const Guest &g, uint32_t w, uint32_t part, const std::string &t, uint32_t owner = 0u, uint32_t colour = 0xFFFFFFFFu) { clear(g, w, part); pageWrite(g, w, part, pageLetters(g, t), owner, colour); }
void busySign(const Guest &g, uint32_t page)                    // the small animation while the game reads or writes
{
    if (g.word(page + 0x320u)) return; const uint32_t o = g.call(0x124F10u, 0xD0u, 0u); if (o == 0u) return;
    g.call(0x321A30u, o); g.put<uint32_t>(o + 4u, at(0x15E200u, 0x159880u)); g.put<uint32_t>(page + 0x320u, o); g.call(g.word(g.word(page + 0xCu) + 8u + 4u * 4u), page, o);
}
void busyStop(const Guest &g, uint32_t page) { if (g.word(page + 0x320u)) g.call(at(0x3B1D30u, 0x38C820u), g.word(page + 0x320u)); }

void slotsWrite(const Guest &g, uint32_t w, uint32_t page)       // SaveSlots_Write: the two answers of the first question
{
    g.call(0x320D80u, w); const State s = state(g, page); if (s.next != kNone || s.where != kQuestion) return; say(g, w, 3u, "Save"); say(g, w, 4u, "Load");
}
void slotsBuild(const Guest &g, uint32_t page)                  // the question is about to be made: is it wanted?
{
    State s = state(g, page); if (s.next == kNone)
    {
        if (s.where == kCards) s.next = kToOwn; else if (s.title) s.next = s.where == kOwn ? kLeave : kToOwn;
        if (s.next == kNone) { g.put<int>(page + 0x7C8u, s.where == kOwn && loading(g, page) ? 1 : 0); s.where = kQuestion; s.part = 0; g.put<uint32_t>(page + 0x7ACu, 1u); }
    }
    state(g, page, s);
}
void slotsStep(const Guest &g, uint32_t w, uint32_t page)        // every picture: answers in the player's place
{
    State s = state(g, page); if (s.next == kNone || (g.word(w + 0xD8u) & 0xFFu) == 0u || moves(g, w)) return;
    if (s.next == kLeave) { g.put<uint32_t>(w + 0xE4u, 1u); g.put<int>(w + 0xE8u, -1); }
    else { s.where = s.next == kToOwn ? kOwn : kCards; g.put<uint32_t>(page + 0x7ACu, 1u); g.put<uint32_t>(w + 0xE8u, s.next == kToCard2 ? 2u : 1u); g.put<uint32_t>(w + 0xE4u, 2u); }
    s.next = kNone; state(g, page, s); method(g, w, 34u, 0u);
}

void textWrite(const Guest &g, uint32_t w, uint32_t page)        // SaveText_Write: headline, the folder at its right, what to do
{
    const State s = state(g, page); const uint32_t folder = g.word(w + 0xE4u), line = g.word(w + 0xDCu); if (s.where != kCards) g.put<int>(w + 0xE4u, -1);
    g.call(at(0x3AF0D0u, 0x389B30u), w); g.put<uint32_t>(w + 0xE4u, folder); if (s.where == kCards) return;
    say(g, w, 4u, s.where == kQuestion ? "Save, Load" : loading(g, page) ? "Load" : "Save"); const char *t = nullptr;
    if (s.next != kNone) t = ""; else switch (line)
    {
    case 0u: t = "Save or load?"; break;
    case 2u: t = "Select a slot."; break;
    case 5u: t = "Save to this slot?"; break;
    case 0x15u: t = "This save is damaged."; break;
    case 0x17u: t = "Save failed."; break;
    default: break;
    }
    if (t) { clear(g, w, 7u); if (t[0]) say(g, w, 7u, t); }
}

void lineWrite(const Guest &g, uint32_t list, uint32_t page, uint32_t row, uint32_t n)       // SaveList_WriteLine: one save
{
    const Line *const l = lineAt(g, page, n); g.call(at(0x3AFB40u, 0x38A620u), list, row, std::min<uint32_t>(n, kMost - 1)); const uint32_t name = row + 6u, day = row + 0xBu, time = row + 0x10u, title = row + 0x15u, level = row + 0x33u;
    if (l == nullptr) { for (const uint32_t p : {name, day, time, title, level}) clear(g, list, p); return; }
    if (l->kind != kFile) { for (const uint32_t p : {day, time, level}) clear(g, list, p); clear(g, list, name); say(g, list, title, l->kind == kMore ? "More saves" : l->number ? "Save folder 2" : "Save folder 1", 2u); return; }
    const SaveFile &f = s_files[l->number]; if (l->number == 0) say(g, list, name, "Quick save"); else { char t[16]; std::snprintf(t, sizeof t, "No. %d", l->number); say(g, list, name, t); }
    if (!f.used) return; if (!f.told) { for (const uint32_t p : {time, level}) clear(g, list, p); say(g, list, title, f.where.empty() ? f.when : f.where, 1u); say(g, list, day, f.when); return; }
    say(g, list, day, f.where);
    if (const uint32_t room = saveRoom(f.info)) { const std::string whole = placeName(room), place = whole.substr(0, whole.find(" (")); clear(g, list, title); pageWrite(g, list, title, pageFitted(g, place, kPlaceWide), 1u); }     // where one stood
}
void listFill(const Guest &g, uint32_t list)                    // SaveList_FillEntries: no entry where there is no line
{
    const uint32_t side = g.word(list + 0xC8u), menu = g.call(g.word(g.word(side) + 8u + 4u * 28u), side); if (menu == 0u) return; g.call(0x31FE50u, menu); const int n = std::clamp((int)s_lines.size(), 1, kShown); uint32_t e[kShown];
    for (int k = 0; k < n; ++k) e[k] = g.call(0x31FD10u, menu, list, 0x15u + k, 1u + k); const auto join = [&](uint32_t a, uint32_t b) { g.put<uint32_t>(a + 0xCu, b); g.put<uint32_t>(b + 8u, a); };
    for (int k = 0; k + 1 < n; ++k) join(e[k], e[k + 1]); if ((int)s_lines.size() > kShown) g.call(0x31FDC0u, menu, list + 0xE4u, e[0], e[n - 1]); else if (n > 1) join(e[n - 1], e[0]); g.call(0x31DD00u, list);
}
void listBuild(const Guest &g, uint32_t list, uint32_t page)     // SaveList_Build: as long as there are lines
{
    if (s_lines.empty()) look(g, page); g.call(at(0x3B13B0u, 0x38BEA0u), list); const int n = (int)s_lines.size(), on = g.get<int>(list + 0x104u), first = std::clamp(on - kShown + 1, 0, std::max(0, n - kShown));
    g.put<int>(list + 0xECu, std::max(n, kShown)); g.put<int>(list + 0xE8u, first); g.put<int>(list + 0xD4u, on - first + 1); listFill(g, list); method(g, list, 5u);
    const uint32_t a = g.call(0x320830u, list, 1u), b = g.call(0x320830u, list, 0x18u); g.call(0x31DA70u, list, a, b, kShown, (uint32_t)std::max(n, kShown)); g.call(0x31DA40u, list, (uint32_t)on);
}
constexpr uint8_t kAside = 0x40u; uint32_t lineFlags(uint32_t page, uint32_t n) { return page + 0x32Cu + 0x20u * n + 6u; }
void marksBack(const Guest &g, uint32_t page)                   // SaveList_Step, the next picture. The note lies in the line itself, so it goes with the page and with a saved state
{
    for (uint32_t n = 0; n < (uint32_t)kMost; ++n) if (const uint8_t b = g.get<uint8_t>(lineFlags(page, n)); b & kAside) g.put<uint8_t>(lineFlags(page, n), (uint8_t)((b & ~kAside) | 0x80u));
}
bool listPressed(const Guest &g, uint32_t list, uint32_t page, uint32_t entry, uint32_t fresh)
{
    if (entry == 0u || g.get<int>(entry + 0x18u) < 0 || (g.word(list + 0xD8u) & 0xFFu) == 0u || moves(g, list) || !(fresh & kPadCross)) return false;
    const uint32_t n = g.word(list + 0xE8u) + g.word(entry + 0x18u) - 1u; const Line *const l = lineAt(g, page, n); if (l == nullptr) { sound(g, list, 2u); return true; }
    if (l->kind == kFile)
    {                                                           // a finished game: ours go on where they were, so the question with three answers is left out. The mark steps aside (bit 6, which the game leaves empty)
        const uint32_t flags = lineFlags(page, n); const uint8_t was = g.get<uint8_t>(flags); if (was & 0x80u) g.put<uint8_t>(flags, (uint8_t)((was & 0x7Fu) | kAside)); return false;      // while the game runs the function itself: it plays a sound, see above
    }
    State s = state(g, page); if (l->kind == kMore) { s.next = kToOwn; s.part = (s.part + 1) & 3; } else s.next = l->number ? kToCard2 : kToCard1;
    state(g, page, s); g.put<uint32_t>(list + 0x100u, 1u); method(g, list, 34u, 0u); sound(g, list, 0u); return true;
}

// ---- writing and reading a file: asked for in one picture, done some pictures later
constexpr uint32_t kStep = 0x7D8u, kWaits = 0x5A01u, kSaved = 0x5A02u, kLeaves = 0x5A03u;
bool heard(std::string &told, bool &good) { bool any = false; std::string t; bool y = false; while (saveStateTold(s_seen, t, y)) { any = true; told = t; good = y; } return any; }
int saveStep(const Guest &g, uint32_t page, uint32_t n)
{
    if (g.word(page + kStep) == kLeaves) return 0;              // it is asked a few times more before the page is gone: nothing must be written then
    if (g.word(page + kStep) == kWaits && !s_asked)                                               // nobody here is waiting: this is the state that was saved, just loaded. The page and the pause menu close. The lines are those of the page left behind, so this comes first
    {
        g.put<uint32_t>(page + kStep, kLeaves); g.put<uint32_t>(page + 0x7B8u, 1u); g.call(0x2B1670u, g.word(0x37FE58u), 0u, 0x80000000u, 0x11u, 0u);
        for (uint32_t k = 0; k < 12u; k += 4u) g.put<uint32_t>(page + 0x7E4u + k, g.word(0x3C0318u + k)); g_closePause = true; return 0;
    }
    std::string told; bool good = false; const Line *const l = lineAt(g, page, n); if (l == nullptr || l->kind != kFile) return -1; if (g.word(page + kStep) == kSaved) return 1;
    if (g.word(page + kStep) != kWaits) { heard(told, good); busySign(g, page); setText(g, page, 7u); g.put<uint32_t>(page + kStep, kWaits); s_asked = true; g.put<uint8_t>(page + 0x7BEu, 1u); s_last = s_files[l->number].file; g_saveQuiet = true; saveFileWrite(s_files[l->number]); return 0; }
    if (!heard(told, good)) return 0; s_asked = false; if (told == "Loaded") return 0; if (good) { fill(g, page); busyStop(g, page); g.put<uint32_t>(page + kStep, kSaved); return 0; } message(g, page, 0x17u); busyStop(g, page); return -1;
}
int loadStep(const Guest &g, uint32_t page, uint32_t n)
{
    std::string told; bool good = false; const Line *const l = lineAt(g, page, n); if (l == nullptr || l->kind != kFile) return -1;
    if (g.word(page + kStep) != kWaits) { heard(told, good); busySign(g, page); setText(g, page, 0xDu); g.put<uint32_t>(page + kStep, kWaits); s_last.clear(); saveFileLoad(s_files[l->number]); return 0; }
    if (!heard(told, good) || good) return 0; message(g, page, 0x15u); busyStop(g, page); return -1;      // a good one has replaced this page
}
int cardStep(const Guest &g, uint32_t page) { fill(g, page); setText(g, page, loading(g, page) ? 0xBu : 2u); return 1; }      // SavePage_ReadCard
}

std::vector<SaveFile> saveFiles()
{
    const char *const e = std::getenv("PS2X_SAVES"); const fs::path dir = e ? e : "saves"; std::error_code ec; fs::create_directories(dir, ec); std::vector<SaveFile> all;
    for (int k = 0; k <= kSlots; ++k)
    {
        char n[32]; std::snprintf(n, sizeof n, "Save %02d", k); SaveFile s; s.name = k ? n : "Quick save"; s.file = (dir / (s.name + ".sav")).string();
        if (std::FILE *f = std::fopen(s.file.c_str(), "rb"))
        {
            char m[4]; SaveHead h{}; s.used = std::fread(m, 1, 4, f) == 4 && std::memcmp(m, "RSV1", 4) == 0 && std::fread(&h, sizeof h, 1, f) == 1; std::fclose(f);
            if (s.used) { std::memcpy(&s.info, h.where + kInfoAt, sizeof s.info); s.told = std::memcmp(s.info.mark, "RSI1", 4) == 0; h.when[31] = h.where[s.told ? kInfoAt - 1 : 59] = 0; s.when = h.when; s.where = h.where; }
        }
        all.push_back(std::move(s));
    }
    return all;
}
void saveFileWrite(const SaveFile &s)
{
    SaveHead h{}; const std::time_t t = std::time(nullptr); std::strftime(h.when, sizeof h.when, "%Y-%m-%d  %H:%M", std::localtime(&t)); auto shot = playerShot(); h.width = kShotW; h.height = kShotH;      // the day and what the list shows are filled in by saveWhere
    if (shot.size() != (size_t)kShotW * kShotH * 3u) shot.assign((size_t)kShotW * kShotH * 3u, 0u); saveGameRequest(s.file, h, shot);
}
void saveFileLoad(const SaveFile &s) { saveStateRequest(false, s.file); }

static bool savesHook(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t function)
{
    static const bool on = std::getenv("PS2X_OWNMENUS") != nullptr; if (!on) return false; const Guest g{ram, ctx, rt}; const uint32_t a0 = GPR_U32(ctx, 4), a1 = GPR_U32(ctx, 5), a2 = GPR_U32(ctx, 6), a3 = GPR_U32(ctx, 7); const bool field = function >= 0x3AC000u;
    if (g.word(0x381184u) != (field ? 3u : 2u)) return false; const auto result = [&](int v) { SET_GPR_S32(ctx, 2, v); return true; }; const auto is = [&](uint32_t page) { if (!mine(g, page)) return false; s_field = field; return true; };
    switch (function)
    {
    case 0x3AEDA0u: case 0x3897B0u: g.put<uint16_t>(a0 + kState, 0u); return false;      // the page is made
    case 0x3AE4C0u: case 0x388ED0u:                             // SavePage_IsLoading, until it is ready
        if (!mine(g, a0) && loading(g, a0))
        {
            State s; s.title = field ? 0 : 1; s_field = field; s_lines.clear(); s_last.clear(); s_asked = false; if (s.title) { bool any = false; for (const SaveFile &f : saveFiles()) any = any || f.used; if (!any) return false; }      // nothing of ours: the title screen as it always was
            state(g, a0, s);
        }
        return false;
    case 0x3AE490u: case 0x388EA0u: return is(a0);              // "to load", told again in every picture: once was enough
    case 0x3AD810u: case 0x3881D0u: return is(a0) && state(g, a0).where != kCards && result(1);      // is there a card?
    case 0x3AD310u: case 0x387CD0u: return is(a0) && state(g, a0).where == kOwn && result(cardStep(g, a0));
    case 0x3AC920u: case 0x3872A0u: return is(a0) && state(g, a0).where == kOwn && result(loadStep(g, a0, a1));
    case 0x3ACAC0u: case 0x387480u: return is(a0) && state(g, a0).where == kOwn && result(saveStep(g, a0, a1));
    case 0x3AF0D0u: case 0x389B30u: if (const uint32_t page = g.word(a0 + 0xC4u); is(page)) { textWrite(g, a0, page); return true; } return false;
    case 0x3AF910u: case 0x38A3F0u: if (const uint32_t page = g.word(a0 + 0xF8u); is(page)) slotsBuild(g, page); return false;
    case 0x3AF860u: case 0x38A340u: if (const uint32_t page = g.word(a0 + 0xF8u); is(page)) { slotsWrite(g, a0, page); return true; } return false;
    case 0x3AF3D0u: case 0x389E30u: if (const uint32_t page = g.word(a0 + 0xF8u); is(page)) slotsStep(g, a0, page); return false;
    case 0x3AF500u: case 0x389F60u:                             // Cross on "Save" or "Load"
        if (const uint32_t page = g.word(a0 + 0xF8u); is(page))
        {
            State s = state(g, page); if (s.next != kNone) return true; if ((a3 & kPadCross) && a1 != 0u && g.get<int>(a1 + 0x18u) > 0 && (g.word(a0 + 0xD8u) & 0xFFu) && !moves(g, a0)) { g.put<uint32_t>(page + 0x7ACu, g.word(a1 + 0x18u) == 1u ? 0u : 1u); s.where = kOwn; state(g, page, s); }
        }
        return false;
    case 0x3AFB40u: case 0x38A620u: if (const uint32_t page = g.word(a0 + 0x120u); is(page) && state(g, page).where == kOwn) { lineWrite(g, a0, page, a1, a2); return true; } return false;
    case 0x3B13B0u: case 0x38BEA0u: if (const uint32_t page = g.word(a0 + 0x120u); is(page) && state(g, page).where == kOwn) { listBuild(g, a0, page); return true; } return false;
    case 0x3B10B0u: case 0x38BBA0u: if (const uint32_t page = g.word(a0 + 0x120u); is(page) && state(g, page).where == kOwn) { listFill(g, a0); return true; } return false;
    case 0x3B0B70u: case 0x38B660u: if (const uint32_t page = g.word(a0 + 0x120u); is(page) && state(g, page).where == kOwn) return listPressed(g, a0, page, a1, a3); return false;
    case 0x3B05D0u: case 0x38B0B0u: if (const uint32_t page = g.word(a0 + 0x120u); is(page) && state(g, page).where == kOwn) marksBack(g, page); return false;
    case 0x3B0380u:                                             // SaveList_StepSave: once it is saved, the sound for that
        if (const uint32_t page = g.word(a0 + 0x120u); is(page) && g.word(page + kStep) == kSaved && g.get<uint8_t>(page + 0x7BEu) != 2u) { g.put<uint8_t>(page + 0x7BEu, 2u); soundAt(g, page + 0x2A8u, 10u); return true; } return false;
    default: return false;
    }
}
bool playerSavesHook(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt, uint32_t &function)
{
    s_sound = 0u; const bool done = savesHook(ram, ctx, rt, function); if (s_sound == 0u) return done;
    SET_GPR_S32(ctx, 4, (int32_t)s_soundOf); function = s_sound; return false;
}
