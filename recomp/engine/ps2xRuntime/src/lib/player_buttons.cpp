// Keys and buttons of the controller, each free to choose. Settings "key1", "key2", "pad" + the action's word; not there = as at first.
// Codes: keys as raylib has them; of the controller 1..17 = raylib's buttons, 32 + 2 * axis (+ 1) = a stick pushed left or up (right or down), so that sticks can be exchanged too.
// PS2X_PAD_RAW=<file>, for tests: codes held on a controller, read again whenever it is.
#include "runtime/player_buttons.h"
#include "runtime/player_menu.h"
#include "runtime/player_symbols.h"
#include "raylib.h"
#include <atomic>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <mutex>

#include <algorithm>
#include <chrono>
extern "C"
{
const char *glfwGetKeyName(int key, int scancode);              // what is printed on it, whatever the country
struct GLFWgamepadstate { unsigned char buttons[15]; float axes[6]; }; int glfwGetGamepadState(int joystick, GLFWgamepadstate *state); void glfwPollEvents(void);
}

namespace
{
constexpr int kAxes = 32;
// One line of the page Buttons. first: key, second key, button as they are without a setting; bit: the button in the console's pad word.
struct Row { const char *name, *word; int first[kColumns]; uint32_t bit; };
constexpr Row kRows[kActions] = {
    {"Cross: confirm", "cross", {KEY_X, KEY_SPACE, 7}, 0x4000u}, {"Circle: back, attack", "circle", {KEY_C, 0, 6}, 0x2000u}, {"Square", "square", {KEY_Z, KEY_KP_0, 8}, 0x8000u}, {"Triangle: the game's menu", "triangle", {KEY_V, KEY_KP_1, 5}, 0x1000u},
    {"L1", "l1", {KEY_Q, 0, 9}, 0x0400u}, {"R1", "r1", {KEY_E, 0, 11}, 0x0800u}, {"L2", "l2", {KEY_LEFT_SHIFT, 0, 10}, 0x0100u}, {"R2", "r2", {KEY_RIGHT_SHIFT, 0, 12}, 0x0200u},
    {"Select, hold: auto battle", "select", {KEY_TAB, 0, 13}, 0x0001u}, {"Start: pause", "start", {KEY_ENTER, 0, 15}, 0x0008u}, {"L3: healing, support", "l3", {KEY_R, 0, 16}, 0x0002u}, {"R3: turbo", "r3", {0, 0, 17}, 0x0004u},
    {"D-pad up", "up", {KEY_UP, 0, 1}, 0x0010u}, {"D-pad down", "down", {KEY_DOWN, 0, 3}, 0x0040u}, {"D-pad left", "left", {KEY_LEFT, 0, 4}, 0x0080u}, {"D-pad right", "right", {KEY_RIGHT, 0, 2}, 0x0020u},
    {"Walk up", "walkup", {KEY_W, 0, kAxes + 2}, 0x0010u}, {"Walk down", "walkdown", {KEY_S, 0, kAxes + 3}, 0x0040u}, {"Walk left", "walkleft", {KEY_A, 0, kAxes}, 0x0080u}, {"Walk right", "walkright", {KEY_D, 0, kAxes + 1}, 0x0020u},
    {"Camera up", "lookup", {KEY_I, 0, kAxes + 6}, 0u}, {"Camera down", "lookdown", {KEY_K, 0, kAxes + 7}, 0u}, {"Camera left", "lookleft", {KEY_J, 0, kAxes + 4}, 0u}, {"Camera right", "lookright", {KEY_L, 0, kAxes + 5}, 0u},
    {"Quick save", "quicksave", {KEY_F5, 0, 0}, 0u}, {"Quick load", "quickload", {KEY_F8, 0, 0}, 0u}, {"Turbo", "turbo", {KEY_F6, 0, 0}, 0u}, {"Toggle fullscreen", "window", {KEY_F11, 0, 0}, 0u}, {"Debugger", "debug", {KEY_F1, 0, 0}, 0u}};
constexpr const char *kWords[kColumns] = {"key1", "key2", "pad"};

std::atomic<int> s_bound[kActions][kColumns]; std::once_flag s_once;
// What is bound to action a in column c. Read from the settings once, then kept here: this is asked many times a picture.
int bound(int a, int c)
{
    std::call_once(s_once, [] { for (int i = 0; i < kActions; ++i) for (int k = 0; k < kColumns; ++k) s_bound[i][k] = playerSetting((std::string(kWords[k]) + kRows[i].word).c_str(), kRows[i].first[k]); });
    return s_bound[a][c];
}
void put(int a, int c, int code) { if (bound(a, c) == code) return; s_bound[a][c] = code; playerChangeSetting((std::string(kWords[c]) + kRows[a].word).c_str(), code); }

// What the controllers say, asked again about every millisecond while the window's thread waits for the next picture (padSample). raylib asks only once a
// picture, just after it was drawn, and the game reads the pad at the beginning of the next one: what it got was a whole picture old.
struct Fresh { std::atomic<uint32_t> held{0u}; std::atomic<float> axis[6]{}; std::atomic<bool> here{false}; }; Fresh s_pad[4]; std::atomic<int64_t> s_asked{0};
int64_t micros() { return std::chrono::duration_cast<std::chrono::microseconds>(std::chrono::steady_clock::now().time_since_epoch()).count(); }
const bool s_oldWay = std::getenv("PS2X_OLDPAD") != nullptr;      // tests: once a picture, as before

float raw(int code)                                             // 0..1, the controller on which it is pushed furthest
{
    float most = 0.0f;
    static const bool hidden = std::getenv("PS2X_HIDDEN") != nullptr;       // tests nobody sees do not listen to the controller of who plays or works here meanwhile
    if (!hidden) for (int g = 0; g < 4; ++g)
    {
        if (!s_oldWay && s_pad[g].here)
        {
            const float n = code < kAxes ? (s_pad[g].held >> code & 1u ? 1.0f : 0.0f) : (code - kAxes) / 2 < 6 ? s_pad[g].axis[(code - kAxes) / 2] * ((code & 1) ? 1.0f : -1.0f) : 0.0f; most = std::max(most, n); continue;
        }
        if (!IsGamepadAvailable(g)) continue;
        const float v = code >= kAxes ? GetGamepadAxisMovement(g, (code - kAxes) / 2) * ((code & 1) ? 1.0f : -1.0f) : IsGamepadButtonDown(g, code) ? 1.0f : 0.0f; if (v > most) most = v;
    }
    static const char *const s_test = std::getenv("PS2X_PAD_RAW"); if (s_test) if (std::FILE *f = std::fopen(s_test, "r")) { int k; while (std::fscanf(f, "%d", &k) == 1) if (k == code) most = 1.0f; std::fclose(f); }
    return most;
}
bool key(int a) { const int k = bound(a, kKey), l = bound(a, kKey2); return (k && IsKeyDown(k)) || (l && IsKeyDown(l)); }
float button(int a) { const int b = bound(a, kButton); return b ? raw(b) : 0.0f; }
bool listens() { static const bool always = std::getenv("PS2X_PAD_BACKGROUND") != nullptr; return always || IsWindowFocused(); }      // a controller used in another program does not play here too

bool s_now[kActions], s_was[kActions];                          // the window's thread
}

// The window's thread, while it has nothing else to do; keys: the messages of the keyboard are fetched as well.
void padSample(bool keys)
{
    if (s_oldWay) { if (!keys) s_asked = micros(); return; }
    static constexpr int kCode[15] = {7, 6, 8, 5, 9, 11, 13, 15, 14, 16, 17, 1, 2, 3, 4};      // raylib's numbers for GLFW's buttons
    for (int g = 0; g < 4; ++g)
    {
        GLFWgamepadstate t{}; const bool here = IsGamepadAvailable(g) && glfwGetGamepadState(g, &t) != 0; if (!here) { s_pad[g].here = false; continue; }
        uint32_t held = 0u; for (int i = 0; i < 15; ++i) if (t.buttons[i]) held |= 1u << kCode[i]; if (t.axes[4] > 0.1f) held |= 1u << 10; if (t.axes[5] > 0.1f) held |= 1u << 12;
        s_pad[g].held = held; for (int i = 0; i < 6; ++i) s_pad[g].axis[i] = t.axes[i]; s_pad[g].here = true;
    }
    if (keys) glfwPollEvents();
    s_asked = micros();
}
// The game reads the pad. PS2X_LAGLOG=1: how old is what it gets?
void padRead()
{
    static const bool s_log = std::getenv("PS2X_LAGLOG") != nullptr; if (!s_log) return;
    static double sum = 0, most = 0; static int n = 0; static int64_t from = micros(); const double age = (micros() - s_asked) / 1000.0; sum += age; most = std::max(most, age);
    if (++n == 300) { std::fprintf(stderr, "[lag] the pad was read %.0f times a second, its state %.2f ms old on average, at most %.2f\n", 300e6 / (double)(micros() - from), sum / n, most); sum = most = 0; n = 0; from = micros(); }
}

int boundCode(int a, int c) { return bound(a, c); }
const char *actionName(int a) { return kRows[a].name; }
std::string boundName(int a, int c)
{
    const int code = bound(a, c); if (code == 0) return "-";
    if (c == kButton)
    {
        static const char *const kButtons[] = {"-", "D-pad up", "D-pad right", "D-pad down", "D-pad left", "Triangle / Y", "Circle / B", "Cross / A", "Square / X", "L1 / LB", "L2 / LT", "R1 / RB", "R2 / RT", "Select / Back", "Home", "Start", "L3", "R3"};
        static const char *const kSticks[] = {"left stick left", "left stick right", "left stick up", "left stick down", "right stick left", "right stick right", "right stick up", "right stick down"};
        if (code > 4 && code < 18 && IsGamepadAvailable(0)) { std::string n = kButtons[code]; const size_t cut = n.find(" / "); if (code == 13 || code == 15) { n = symbolOf(a, symbolsPad()); for (size_t i = 1; i < n.size(); ++i) n[i] += 32; return n; } return cut == std::string::npos ? n : symbolsPad() == kSymbolsXbox ? n.substr(cut + 3) : n.substr(0, cut); }      // both names only while no controller is there
        return code < 18 ? kButtons[code] : code >= kAxes && code < kAxes + 8 ? kSticks[code - kAxes] : "?";
    }
    struct Named { int key; const char *name; }; static const Named kNamed[] = {{KEY_SPACE, "Space"}, {KEY_ENTER, "Enter"}, {KEY_TAB, "Tab"}, {KEY_BACKSPACE, "Backspace"}, {KEY_INSERT, "Insert"}, {KEY_DELETE, "Delete"}, {KEY_RIGHT, "Right"}, {KEY_LEFT, "Left"}, {KEY_DOWN, "Down"}, {KEY_UP, "Up"},
        {KEY_PAGE_UP, "Page up"}, {KEY_PAGE_DOWN, "Page down"}, {KEY_HOME, "Home"}, {KEY_END, "End"}, {KEY_CAPS_LOCK, "Caps lock"}, {KEY_SCROLL_LOCK, "Scroll lock"}, {KEY_NUM_LOCK, "Num lock"}, {KEY_PRINT_SCREEN, "Print"}, {KEY_PAUSE, "Pause"}, {KEY_LEFT_SHIFT, "Left shift"}, {KEY_LEFT_CONTROL, "Left ctrl"},
        {KEY_LEFT_ALT, "Left alt"}, {KEY_LEFT_SUPER, "Left win"}, {KEY_RIGHT_SHIFT, "Right shift"}, {KEY_RIGHT_CONTROL, "Right ctrl"}, {KEY_RIGHT_ALT, "Right alt"}, {KEY_RIGHT_SUPER, "Right win"}, {KEY_KB_MENU, "Menu key"}, {KEY_KP_ENTER, "Num enter"}};
    for (const Named &n : kNamed) if (n.key == code) return n.name;
    if (code >= KEY_F1 && code < KEY_F1 + 25) return "F" + std::to_string(code - KEY_F1 + 1);
    std::string t; if (const char *n = glfwGetKeyName(code, 0)) t = n; if (t.size() == 1 && t[0] >= 'a' && t[0] <= 'z') t[0] -= 32; if (t.empty() || (unsigned char)t[0] >= 128u) t = code > 32 && code < 127 ? std::string(1, (char)code) : "key " + std::to_string(code);      // our letters end at 126
    return code >= KEY_KP_0 && code <= KEY_KP_EQUAL ? "Num " + t : t;
}
std::string keysOf(int a) { const std::string k = boundName(a, kKey), l = boundName(a, kKey2); return k == "-" ? l : k; }

// Gives an action a new key. If another action had it, the two exchange theirs, so nothing is ever left without one by accident.
void bind(int a, int c, int code)
{
    const int had = bound(a, c); if (code == had) return;
    if (code != 0) for (int i = 0; i < kActions; ++i) for (int k = 0; k < kColumns; ++k) if ((k == kButton) == (c == kButton) && bound(i, k) == code) put(i, k, had);
    put(a, c, code);
}
void bindReset() { for (int i = 0; i < kActions; ++i) for (int k = 0; k < kColumns; ++k) put(i, k, kRows[i].first[k]); }
// The next key (or button) pressed, 0 = none yet, -1 = Esc, leave it as it was.
int bindListen(bool keys)
{
    if (IsKeyPressed(KEY_ESCAPE)) return -1;
    if (keys) { for (int k = 32; k <= 348; ++k) if (IsKeyPressed(k)) return k; return 0; }
    for (int b = 1; b < 18; ++b) if (raw(b) > 0.5f) return b;
    for (int s = kAxes; s < kAxes + 8; ++s) if (raw(s) > 0.7f) return s;
    return 0;
}
// Nothing is held any more. Waited for after a choice, or the key just chosen would act in the menu at once.
bool bindQuiet()
{
    for (int k = 32; k <= 348; ++k) if (IsKeyDown(k)) return false;
    for (int b = 1; b < 18; ++b) if (raw(b) > 0.5f) return false;
    for (int s = kAxes; s < kAxes + 8; ++s) if (raw(s) > 0.4f) return false;
    return true;
}

// The pad word for the game, 1 = pressed (the wire has it the other way round; ps2_pad.cpp turns it).
uint32_t buttonsHeld()
{
    uint32_t r = 0u; const bool pads = listens();
    for (int a = 0; a < kActWalkUp; ++a) if (key(a) || (pads && button(a) > 0.5f)) r |= kRows[a].bit;
    for (int a = kActWalkUp; a <= kActWalkRight; ++a) if (key(a)) r |= kRows[a].bit;      // the keys for walking are the D-pad as well, for menus; the stick is not
    return r;
}
// Right stick x, y, left stick x, y, each -1 .. 1, in the order of the console's reply.
void sticksHeld(float axis[4])
{
    const bool pads = listens(); const auto way = [&](int less, int more) { const auto v = [&](int a) { return key(a) ? 1.0f : pads ? button(a) : 0.0f; }; return v(more) - v(less); };
    axis[0] = way(kActLookLeft, kActLookRight); axis[1] = way(kActLookUp, kActLookDown); axis[2] = way(kActWalkLeft, kActWalkRight); axis[3] = way(kActWalkUp, kActWalkDown);
}
// Our own actions (menu, quick save, turbo ...), once a picture. off: nothing counts as newly pressed, while the page Buttons listens.
void buttonsFrame(bool off) { const bool pads = listens(); for (int a = kActQuickSave; a < kActions; ++a) { s_was[a] = s_now[a]; s_now[a] = key(a) || (pads && button(a) > 0.5f); if (off) s_was[a] = s_now[a]; } }
bool actionPressed(int a) { return s_now[a] && !s_was[a]; }
bool actionReleased(int a) { return !s_now[a] && s_was[a]; }
