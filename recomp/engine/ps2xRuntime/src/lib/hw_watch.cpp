// PS2X_HWWATCH=<hex guest address>[,<present>]: who writes these 4 bytes of guest memory? Uses a debug register of the
// processor, so the game runs at full speed. Every change is reported with the value and the exe
// offsets of the write and its callers; hwwatch.py turns the offsets into function names.
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <tlhelp32.h>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>

namespace
{
const uint8_t *s_target = nullptr;

LONG CALLBACK onException(EXCEPTION_POINTERS *e)
{
    if (e->ExceptionRecord->ExceptionCode != EXCEPTION_SINGLE_STEP || !(e->ContextRecord->Dr6 & 1u)) return EXCEPTION_CONTINUE_SEARCH;
    const uint64_t base = (uint64_t)GetModuleHandleA(nullptr);
    uint32_t bits; std::memcpy(&bits, s_target, 4); float value; std::memcpy(&value, s_target, 4);
    static uint32_t s_last = 0u; static unsigned s_lines = 0u;
    if ((bits != s_last || s_lines < 4u) && s_lines < 2000u)
    {
        s_last = bits; ++s_lines; char line[256]; int n = std::snprintf(line, sizeof line, "[hwwatch] value %08x %g by", bits, value);
        CONTEXT c = *e->ContextRecord;                          // the write itself and the callers above it
        for (int depth = 0; depth < 6 && c.Rip != 0u; ++depth)
        {
            n += std::snprintf(line + n, sizeof line - n, " %llx", (unsigned long long)(c.Rip - base));
            DWORD64 image = 0u; PRUNTIME_FUNCTION f = RtlLookupFunctionEntry(c.Rip, &image, nullptr);
            if (f == nullptr) { c.Rip = *(DWORD64 *)c.Rsp; c.Rsp += 8; continue; }
            void *handler = nullptr; DWORD64 frame = 0u; RtlVirtualUnwind(UNW_FLAG_NHANDLER, image, c.Rip, f, &c, &handler, &frame, nullptr);
        }
        std::fprintf(stderr, "%s\n", line);
    }
    e->ContextRecord->Dr6 = 0u;
    return EXCEPTION_CONTINUE_EXECUTION;
}
}

void hwWatchTick(const uint8_t *rdram, unsigned present)
{
    static const char *s_what = std::getenv("PS2X_HWWATCH");
    if (s_what == nullptr) return;
    char *rest = nullptr; const uint32_t address = (uint32_t)std::strtoul(s_what, &rest, 16) & 0x1FFFFFFu;
    if (present != (rest != nullptr && *rest == ',' ? (unsigned)std::atoi(rest + 1) : 1u)) return;
    s_target = rdram + address; AddVectoredExceptionHandler(1, onException);
    HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPTHREAD, 0); THREADENTRY32 t{}; t.dwSize = sizeof t; unsigned n = 0u;
    for (BOOL ok = Thread32First(snap, &t); ok; ok = Thread32Next(snap, &t))
    {
        if (t.th32OwnerProcessID != GetCurrentProcessId() || t.th32ThreadID == GetCurrentThreadId()) continue;
        HANDLE h = OpenThread(THREAD_ALL_ACCESS, FALSE, t.th32ThreadID); if (h == nullptr) continue;
        SuspendThread(h);
        CONTEXT c{}; c.ContextFlags = CONTEXT_DEBUG_REGISTERS;
        if (GetThreadContext(h, &c)) { c.Dr0 = (DWORD64)s_target; c.Dr7 = (c.Dr7 & ~0xF0003ull) | 1u | 0xD0000u; if (SetThreadContext(h, &c)) ++n; }   // write, 4 bytes
        ResumeThread(h); CloseHandle(h);
    }
    CloseHandle(snap); std::fprintf(stderr, "[hwwatch] 0x%08x armed on %u threads at present %u\n", address, n, present); std::fflush(stderr);
}
