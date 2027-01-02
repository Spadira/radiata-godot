// Radiata Stories Setup.exe: only the window. The work is done by setup\work.py with the Python that lies beside it; what the two say to each other stands at the top of work.py.
// Options, for tests: /iso FILE /japan FILE /place FOLDER fill the three fields.
#define UNICODE
#define _UNICODE
#define NOMINMAX
#include <windows.h>
#include <commctrl.h>
#include <shellapi.h>
#include <shlobj.h>
#include <filesystem>
#include <string>
#include <thread>
#pragma comment(lib, "user32")
#pragma comment(lib, "gdi32")
#pragma comment(lib, "shell32")
#pragma comment(lib, "ole32")
#pragma comment(lib, "comctl32")
namespace fs = std::filesystem;
using Text = std::wstring;

static const wchar_t *TITLE = L"Radiata Stories Setup";
enum { ISO = 101, ISO_PICK, ISO_SAY, JAPAN, JAPAN_PICK, JAPAN_SAY, PLACE, PLACE_PICK, PLACE_SAY, BAR, SAY, LEFT_SAY, GO, END };
enum { WM_LINE = WM_APP + 1, WM_ENDED };
enum { LOOK_TIMER = 1 };

static HWND s_win;
static HFONT s_font, s_bold, s_big;
static int s_dpi = 96;
static fs::path s_home;                 // the folder of this program
static Text s_iso, s_japan;             // the chosen images
static Text s_go = L"none";             // what "look" says can be done
static Text s_early, s_done, s_wrong, s_notes;   // how the work ended
static bool s_bad[200];                 // which sentences are red
static bool s_working, s_stopping, s_playing;
static Text s_later;                    // said when the game is closed: no box comes up in front of it
static int s_turn;                      // number of the newest "look": answers to older ones do not count
static HANDLE s_input, s_job;           // closing s_input tells the worker to stop; s_job ends it with this program

static int px(int v) { return MulDiv(v, s_dpi, 96); }
static HWND item(int id) { return GetDlgItem(s_win, id); }
static void say(int id, const Text &t) { SetWindowTextW(item(id), t.c_str()); InvalidateRect(item(id), nullptr, TRUE); }

static Text text(int id)
{
    wchar_t b[2048];
    GetWindowTextW(item(id), b, 2048);
    return b;
}

static Text wide(const std::string &s)
{
    Text w(MultiByteToWideChar(CP_UTF8, 0, s.data(), (int)s.size(), nullptr, 0), 0);
    MultiByteToWideChar(CP_UTF8, 0, s.data(), (int)s.size(), w.data(), (int)w.size());
    return w;
}

// a path as one argument; a backslash at its end would take the quotation mark with it
static Text quoted(Text p)
{
    size_t n = 0;
    while (n < p.size() && p[p.size() - 1 - n] == L'\\') ++n;
    return L"\"" + p + Text(n, L'\\') + L"\"";
}

// ---- the worker
struct Line { int turn; Text text; };

// starts work.py and sends each line it says to the window. turn: 0 = the work itself, else the number of a "look"
static void run(const Text &args, int turn)
{
    SECURITY_ATTRIBUTES open{sizeof open, nullptr, TRUE};
    HANDLE from = nullptr, out = nullptr, in = nullptr, to = nullptr;
    CreatePipe(&from, &out, &open, 0);
    CreatePipe(&in, &to, &open, 0);
    SetHandleInformation(from, HANDLE_FLAG_INHERIT, 0);
    SetHandleInformation(to, HANDLE_FLAG_INHERIT, 0);
    Text line = quoted((s_home / L"setup\\python\\python.exe").wstring()) + L" -X utf8 " + quoted((s_home / L"setup\\work.py").wstring()) + L" " + args;
    STARTUPINFOEXW si{};
    si.StartupInfo.cb = sizeof si;
    si.StartupInfo.dwFlags = STARTF_USESTDHANDLES;
    si.StartupInfo.hStdInput = in;
    si.StartupInfo.hStdOutput = si.StartupInfo.hStdError = out;
    // only these two go on to it: with others a second worker would keep the first one's input open
    HANDLE both[2] = {in, out};
    SIZE_T size = 0;
    InitializeProcThreadAttributeList(nullptr, 1, 0, &size);
    std::string room(size, 0);
    si.lpAttributeList = (LPPROC_THREAD_ATTRIBUTE_LIST)room.data();
    InitializeProcThreadAttributeList(si.lpAttributeList, 1, 0, &size);
    UpdateProcThreadAttribute(si.lpAttributeList, 0, PROC_THREAD_ATTRIBUTE_HANDLE_LIST, both, sizeof both, nullptr, nullptr);
    PROCESS_INFORMATION pi{};
    const BOOL ok = CreateProcessW(nullptr, line.data(), nullptr, nullptr, TRUE, CREATE_NO_WINDOW | CREATE_SUSPENDED | EXTENDED_STARTUPINFO_PRESENT, nullptr, (s_home / L"setup").c_str(), &si.StartupInfo, &pi);
    const DWORD why = GetLastError();
    CloseHandle(in);
    CloseHandle(out);
    if (!ok)
    {
        CloseHandle(from);
        CloseHandle(to);
        PostMessageW(s_win, WM_LINE, 0, (LPARAM)new Line{turn, L"WRONG Windows did not start setup\\python\\python.exe (error " + std::to_wstring(why) + L"). Did a virus scanner take it away? Unpack the download again."});
        PostMessageW(s_win, WM_ENDED, turn, 0);
        return;
    }
    AssignProcessToJobObject(s_job, pi.hProcess);
    ResumeThread(pi.hThread);
    if (turn == 0) s_input = to; else CloseHandle(to);
    std::thread([from, pi, turn] {
        std::string rest;
        char b[4096];
        for (DWORD n = 0; ReadFile(from, b, sizeof b, &n, nullptr) && n;)
        {
            rest.append(b, n);
            for (size_t at; (at = rest.find('\n')) != std::string::npos; rest.erase(0, at + 1))
            {
                std::string one = rest.substr(0, at);
                if (!one.empty() && one.back() == '\r') one.pop_back();
                PostMessageW(s_win, WM_LINE, 0, (LPARAM)new Line{turn, wide(one)});
            }
        }
        WaitForSingleObject(pi.hProcess, INFINITE);
        CloseHandle(from);
        CloseHandle(pi.hThread);
        CloseHandle(pi.hProcess);
        PostMessageW(s_win, WM_ENDED, turn, 0);
    }).detach();
}

static Text chosen()
{
    Text a = L"--window --place " + quoted(text(PLACE));
    if (!s_iso.empty()) a += L" --iso " + quoted(s_iso);
    if (!s_japan.empty()) a += L" --japan " + quoted(s_japan);
    return a;
}

// ---- what the window shows
static void buttons()
{
    for (int id : {ISO_PICK, JAPAN_PICK, PLACE, PLACE_PICK}) EnableWindow(item(id), !s_working);
    const bool ready = !s_working && (s_go == L"play" || s_go == L"voices" || (!s_iso.empty() && (s_go == L"make" || s_go == L"on")));
    const bool early = s_working && !s_early.empty();
    EnableWindow(item(GO), !s_stopping && !s_playing && (ready || early));
    say(GO, s_playing ? L"Playing" : early ? L"Play now" : s_go == L"play" ? L"Play" : s_go == L"on" ? L"Go on" : s_go == L"voices" ? L"Add voices" : L"Start");
    say(END, s_working ? L"Stop" : L"Close");
    EnableWindow(item(END), !s_stopping);
    say(JAPAN_PICK, s_japan.empty() ? L"Browse ..." : L"Without");
}

static void look()
{
    if (s_working) return;
    s_go = L"none";
    buttons();
    run(L"look " + chosen(), ++s_turn);
}

static void line(const Line &l)
{
    if (l.turn != 0 && (l.turn != s_turn || s_working)) return;
    const size_t cut = l.text.find(L' ');
    const Text word = l.text.substr(0, cut), rest = cut == Text::npos ? L"" : l.text.substr(cut + 1);
    const auto answer = [&](int id) { s_bad[id] = rest.rfind(L"no ", 0) == 0; say(id, rest.substr(std::min<size_t>(3, rest.size()))); };
    if (word == L"ISO") answer(ISO_SAY);
    else if (word == L"JAPAN") answer(JAPAN_SAY);
    else if (word == L"PLACE") answer(PLACE_SAY);
    else if (word == L"WAS_ISO") { s_iso = rest; say(ISO, rest); }
    else if (word == L"WAS_JAPAN") { s_japan = rest; say(JAPAN, rest); }
    else if (word == L"GO") { s_go = rest; buttons(); }
    else if (word == L"BAR") SendMessageW(item(BAR), PBM_SETPOS, _wtoi(rest.c_str()), 0);
    else if (word == L"SAY") say(SAY, rest);
    else if (word == L"LEFT") say(LEFT_SAY, rest);
    else if (word == L"NOTE") s_notes += (s_notes.empty() ? L"" : L"\n\n") + rest;
    else if (word == L"READY" && s_working && !s_stopping) {
        s_early = rest;
        buttons();
        FlashWindow(s_win, TRUE);
    }
    else if (word == L"DONE") s_done = rest;
    else if (word == L"WRONG") s_wrong = rest;
}

static void start()
{
    const Text what = s_go == L"voices" ? L"voices " : L"make ";
    s_early = s_done = s_wrong = s_notes = L"";
    s_working = true;
    buttons();
    say(SAY, L"Getting ready");
    SendMessageW(item(BAR), PBM_SETPOS, 0, 0);
    run(what + chosen(), 0);
}

static void tell(const Text &t, UINT kind)
{
    if (s_playing) { s_later += (s_later.empty() ? L"" : L"\n\n") + t; return; }
    FlashWindow(s_win, TRUE);
    MessageBoxW(s_win, t.c_str(), TITLE, kind);
}

static void ended(int turn)
{
    if (turn != 0)
    {
        if (turn == s_turn && !s_wrong.empty() && !s_working) { s_bad[PLACE_SAY] = true; say(PLACE_SAY, s_wrong); s_wrong = L""; }
        return;
    }
    if (s_input) CloseHandle(s_input);
    s_input = nullptr;
    const bool asked = s_stopping;
    s_working = s_stopping = false;
    say(LEFT_SAY, L"");
    if (!s_done.empty())
    {
        s_go = L"play";
        buttons();
        SendMessageW(item(BAR), PBM_SETPOS, 1000, 0);
        say(SAY, L"Finished. The disc images are not needed any more to play.");
        for (int id : {ISO_PICK, JAPAN_PICK, PLACE, PLACE_PICK}) EnableWindow(item(id), FALSE);
        if (!s_notes.empty()) tell(s_notes, MB_ICONINFORMATION);
        else if (!s_playing) FlashWindow(s_win, TRUE);
        return;
    }
    say(SAY, asked ? L"Stopped. Nothing is lost: it goes on from here." : L"Not finished yet.");
    if (!asked) tell((s_wrong.empty() ? L"Setup ended without a word. Please start it again: it goes on from here." : s_wrong) + (s_early.empty() ? L"" : L"\n\nThe game itself is complete and can be played."), MB_ICONWARNING);
    s_wrong = s_early = L"";
    look();
}

static void playing(bool on)
{
    s_playing = on;
    DWORD n;
    if (s_input) WriteFile(s_input, on ? "p" : "e", 1, &n, nullptr);      // the work behind the window makes room for the game
}

static void play()
{
    STARTUPINFOW si{sizeof si};
    PROCESS_INFORMATION pi{};
    const Text &game = s_working ? s_early : s_done;
    Text line = quoted(game);
    if (!CreateProcessW(game.c_str(), line.data(), nullptr, nullptr, FALSE, 0, nullptr, fs::path(game).parent_path().c_str(), &si, &pi)) { MessageBoxW(s_win, (L"Windows did not start " + game).c_str(), TITLE, MB_ICONWARNING); return; }
    CloseHandle(pi.hThread);
    if (s_working) {
        playing(true);
        buttons();
        std::thread([h = pi.hProcess, w = s_win]() {
            WaitForSingleObject(h, INFINITE);
            CloseHandle(h);
            PostMessageW(w, WM_APP + 3, 0, 0);
        }).detach();
        ShowWindow(s_win, SW_MINIMIZE);
        return;
    }
    CloseHandle(pi.hProcess);
    DestroyWindow(s_win);
}

static void stop(bool leave)
{
    if (!s_working) { if (leave) DestroyWindow(s_win); return; }
    if (s_stopping || MessageBoxW(s_win, L"Stop now? What is finished stays, and Setup goes on from there the next time.", TITLE, MB_YESNO | MB_ICONQUESTION) != IDYES || !s_working) return;
    s_stopping = true;
    buttons();
    say(SAY, L"Stopping ...");
    CloseHandle(s_input);
    s_input = nullptr;
}

static Text pick(bool folder, const wchar_t *title)
{
    Text r;
    IFileOpenDialog *d = nullptr;
    if (FAILED(CoCreateInstance(CLSID_FileOpenDialog, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&d)))) return r;
    d->SetTitle(title);
    if (folder) { DWORD o = 0; d->GetOptions(&o); d->SetOptions(o | FOS_PICKFOLDERS | FOS_FORCEFILESYSTEM); }
    else { const COMDLG_FILTERSPEC f[] = {{L"Disc image (*.iso)", L"*.iso"}, {L"All files", L"*.*"}}; d->SetFileTypes(2, f); }
    IShellItem *i = nullptr;
    PWSTR p = nullptr;
    if (SUCCEEDED(d->Show(s_win)) && SUCCEEDED(d->GetResult(&i)))
    {
        if (SUCCEEDED(i->GetDisplayName(SIGDN_FILESYSPATH, &p))) { r = p; CoTaskMemFree(p); }
        i->Release();
    }
    d->Release();
    return r;
}

static void choose(int id, const Text &path)
{
    if (path.empty() || s_working) return;
    (id == ISO ? s_iso : s_japan) = path;
    say(id, path);
    say(id == ISO ? ISO_SAY : JAPAN_SAY, L"Looking ...");
    look();
}

static LRESULT CALLBACK proc(HWND w, UINT m, WPARAM a, LPARAM l)
{
    switch (m)
    {
    case WM_COMMAND:
        if (LOWORD(a) == PLACE && HIWORD(a) == EN_CHANGE && s_win) { s_go = L"none"; buttons(); SetTimer(w, LOOK_TIMER, 400, nullptr); }
        if (HIWORD(a) != BN_CLICKED) break;
        switch (LOWORD(a))
        {
        case ISO_PICK: choose(ISO, pick(false, L"Your disc image of the American edition (SLUS-21262)")); break;
        case JAPAN_PICK:
            if (s_japan.empty()) choose(JAPAN, pick(false, L"Your disc image of the Japanese edition (SLPM-65800)"));
            else { s_japan = L""; say(JAPAN, L""); s_bad[JAPAN_SAY] = false; say(JAPAN_SAY, L"Only if you want the Japanese voices. You can add them later, too."); look(); }
            break;
        case PLACE_PICK: if (const Text p = pick(true, L"Where the game's data goes"); !p.empty()) say(PLACE, p); break;
        case GO: if (s_playing || s_stopping) break; if (s_working) { if (!s_early.empty()) play(); } else if (s_go == L"play") play(); else start(); break;
        case END: stop(!s_working); break;
        case IDCANCEL: stop(true); break;
        }
        return 0;
    case WM_TIMER: KillTimer(w, LOOK_TIMER); look(); return 0;
    case WM_LINE: { Line *x = (Line *)l; line(*x); delete x; return 0; }
    case WM_ENDED: ended((int)a); return 0;
    case WM_DROPFILES:
    {
        wchar_t p[2048];
        POINT at;
        DragQueryPoint((HDROP)a, &at);
        if (DragQueryFileW((HDROP)a, 0, p, 2048)) choose(at.y > px(188) && at.y < px(274) ? JAPAN : ISO, p);
        DragFinish((HDROP)a);
        return 0;
    }
    case WM_CTLCOLORSTATIC:
    {
        const int id = GetDlgCtrlID((HWND)l);
        SetBkColor((HDC)a, GetSysColor(COLOR_WINDOW));
        SetTextColor((HDC)a, id < 200 && s_bad[id] ? RGB(180, 30, 20) : id == ISO_SAY || id == JAPAN_SAY || id == PLACE_SAY || id == 900 ? RGB(85, 85, 85) : GetSysColor(COLOR_WINDOWTEXT));
        return (LRESULT)GetSysColorBrush(COLOR_WINDOW);
    }
    case WM_APP + 3:                    // the game was closed
        playing(false);
        buttons();
        if (!s_later.empty()) { const Text t = s_later; s_later = L""; ShowWindow(w, SW_RESTORE); tell(t, MB_ICONINFORMATION); }
        return 0;
    case WM_CLOSE: stop(true); return 0;
    case WM_DESTROY: PostQuitMessage(0); return 0;
    }
    return DefWindowProcW(w, m, a, l);
}

static void add(const wchar_t *kind, const wchar_t *t, DWORD style, int x, int y, int w, int h, int id, HFONT f, DWORD ex = 0)
{
    HWND c = CreateWindowExW(ex, kind, t, WS_CHILD | WS_VISIBLE | style, px(x), px(y), px(w), px(h), s_win, (HMENU)(INT_PTR)id, GetModuleHandleW(nullptr), nullptr);
    SendMessageW(c, WM_SETFONT, (WPARAM)f, TRUE);
}

int WINAPI wWinMain(HINSTANCE inst, HINSTANCE, PWSTR, int show)
{
    wchar_t self[2048];
    GetModuleFileNameW(nullptr, self, 2048);
    s_home = fs::path(self).parent_path();
    std::error_code no;
    if (!fs::exists(s_home / L"setup\\work.py", no) || !fs::exists(s_home / L"setup\\python\\python.exe", no))
    {
        MessageBoxW(nullptr, L"The folder \"setup\" is missing beside this program.\n\nIf you started it out of the zip file: unpack the whole zip into a folder first, then start Setup there.", TITLE, MB_ICONWARNING);
        return 1;
    }
    int n = 0;
    wchar_t **v = CommandLineToArgvW(GetCommandLineW(), &n);
    const auto arg = [&](const wchar_t *k) -> Text { for (int i = 1; i + 1 < n; ++i) if (_wcsicmp(v[i], k) == 0) return v[i + 1]; return L""; };
    CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
    s_job = CreateJobObjectW(nullptr, nullptr);
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION limit{};
    limit.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
    SetInformationJobObject(s_job, JobObjectExtendedLimitInformation, &limit, sizeof limit);
    INITCOMMONCONTROLSEX ic{sizeof ic, ICC_PROGRESS_CLASS | ICC_STANDARD_CLASSES};
    InitCommonControlsEx(&ic);
    s_dpi = (int)GetDpiForSystem();
    const auto font = [](int size, int weight) { return CreateFontW(-MulDiv(size, s_dpi, 72), 0, 0, 0, weight, 0, 0, 0, DEFAULT_CHARSET, 0, 0, CLEARTYPE_QUALITY, 0, L"Segoe UI"); };
    s_font = font(9, FW_NORMAL);
    s_bold = font(10, FW_SEMIBOLD);
    s_big = font(18, FW_NORMAL);
    WNDCLASSW c{};
    c.lpfnWndProc = proc;
    c.hInstance = inst;
    c.lpszClassName = L"RadiataPortSetup";
    c.hCursor = LoadCursorW(nullptr, IDC_ARROW);
    c.hbrBackground = GetSysColorBrush(COLOR_WINDOW);
    c.hIcon = LoadIconW(inst, MAKEINTRESOURCEW(1));
    RegisterClassW(&c);
    RECT r{0, 0, px(620), px(502)};
    const DWORD style = WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU | WS_MINIMIZEBOX;
    AdjustWindowRectExForDpi(&r, style, FALSE, 0, (UINT)s_dpi);
    const int w = r.right - r.left, h = r.bottom - r.top;
    s_win = CreateWindowW(c.lpszClassName, TITLE, style, (GetSystemMetrics(SM_CXSCREEN) - w) / 2, (GetSystemMetrics(SM_CYSCREEN) - h) / 2, w, h, nullptr, nullptr, inst, nullptr);
    const DWORD field = WS_TABSTOP | ES_AUTOHSCROLL, plain = SS_NOPREFIX;
    add(L"STATIC", L"Radiata Stories", plain, 24, 14, 570, 36, 901, s_big);
    add(L"STATIC", L"Fan port for Windows. The game's data is made once, from your own disc. Nothing of it is in this download.", plain, 25, 52, 570, 20, 900, s_font);
    add(L"STATIC", L"1.  Your disc image, American edition (SLUS-21262)", plain, 24, 88, 570, 20, 902, s_bold);
    add(L"EDIT", L"", field | ES_READONLY, 24, 112, 470, 24, ISO, s_font, WS_EX_CLIENTEDGE);
    add(L"BUTTON", L"Browse ...", WS_TABSTOP, 504, 111, 92, 26, ISO_PICK, s_font);
    add(L"STATIC", L"Choose the .iso file, or drop it here.", plain, 25, 141, 570, 34, ISO_SAY, s_font);
    add(L"STATIC", L"2.  Japanese edition (SLPM-65800), if you have it", plain, 24, 184, 570, 20, 903, s_bold);
    add(L"EDIT", L"", field | ES_READONLY, 24, 208, 470, 24, JAPAN, s_font, WS_EX_CLIENTEDGE);
    add(L"BUTTON", L"Browse ...", WS_TABSTOP, 504, 207, 92, 26, JAPAN_PICK, s_font);
    add(L"STATIC", L"Only if you want the Japanese voices. You can add them later, too.", plain, 25, 237, 570, 34, JAPAN_SAY, s_font);
    add(L"STATIC", L"3.  Folder for the data", plain, 24, 280, 570, 20, 904, s_bold);
    const Text given = arg(L"/place");
    add(L"EDIT", (given.empty() ? s_home.wstring() : given).c_str(), field, 24, 304, 470, 24, PLACE, s_font, WS_EX_CLIENTEDGE);
    add(L"BUTTON", L"Browse ...", WS_TABSTOP, 504, 303, 92, 26, PLACE_PICK, s_font);
    add(L"STATIC", L"", plain, 25, 333, 570, 34, PLACE_SAY, s_font);
    add(PROGRESS_CLASSW, L"", 0, 24, 384, 572, 14, BAR, s_font);
    SendMessageW(item(BAR), PBM_SETRANGE32, 0, 1000);
    add(L"STATIC", L"", plain | SS_ENDELLIPSIS, 25, 405, 440, 20, SAY, s_font);
    add(L"STATIC", L"", plain | SS_RIGHT, 466, 405, 130, 20, LEFT_SAY, s_font);
    add(L"BUTTON", L"Start", WS_TABSTOP | BS_DEFPUSHBUTTON, 404, 452, 92, 28, GO, s_font);
    add(L"BUTTON", L"Close", WS_TABSTOP, 504, 452, 92, 28, END, s_font);
    DragAcceptFiles(s_win, TRUE);
    s_iso = arg(L"/iso");
    s_japan = arg(L"/japan");
    say(ISO, s_iso);
    say(JAPAN, s_japan);
    ShowWindow(s_win, show);
    look();
    MSG m;
    while (GetMessageW(&m, nullptr, 0, 0) > 0)
        if (!IsDialogMessageW(s_win, &m)) { TranslateMessage(&m); DispatchMessageW(&m); }
    return 0;
}
