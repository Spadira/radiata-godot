#include "ps2_runtime.h"
#include "runtime/gs/gs_gpu_backend.h"
#include <atomic>
#include <chrono>
#include <cstdio>
#include <mutex>
#include <streambuf>
#include <thread>
#if defined(_WIN32) && !defined(_WINDOWS_)   // windows.h and raylib use the same names
extern "C" __declspec(dllimport) void *__stdcall SetUnhandledExceptionFilter(long(__stdcall *)(void *));
#endif
#include "games_database.h"
#if defined(PS2X_ENABLE_DEBUG_UI) && !defined(PLATFORM_VITA)
#include "ps2_debug_panel.h"
#endif

#ifdef _DEBUG
#include "ps2_log.h"
#endif

#include <iostream>
#include <string>
#include <filesystem>
#include <exception>
#include <algorithm>
#include <cstdlib>

#if defined(__ANDROID__)
#include <android/log.h>
#include <unistd.h>
#include <thread>
#include <cstdio>
#include <cstring>
#endif

namespace
{
#if defined(__ANDROID__)
    int g_logcatPipeFds[2]{-1, -1};
    std::thread g_logcatThread;

    void stopLogcatRedirect()
    {
        std::fflush(stdout);
        std::fflush(stderr);
        close(STDOUT_FILENO);
        close(STDERR_FILENO);
        if (g_logcatPipeFds[1] >= 0)
        {
            close(g_logcatPipeFds[1]);
            g_logcatPipeFds[1] = -1;
        }
        if (g_logcatThread.joinable())
        {
            g_logcatThread.join();
        }
    }

    void redirectStdioToLogcat()
    {
        if (pipe(g_logcatPipeFds) != 0)
        {
            return;
        }

        setvbuf(stdout, nullptr, _IOLBF, 0);
        setvbuf(stderr, nullptr, _IONBF, 0);
        dup2(g_logcatPipeFds[1], STDOUT_FILENO);
        dup2(g_logcatPipeFds[1], STDERR_FILENO);

        g_logcatThread = std::thread([]()
                                     {
                                         FILE *reader = fdopen(g_logcatPipeFds[0], "r");
                                         if (!reader)
                                         {
                                             return;
                                         }
                                         char line[1024];
                                         while (fgets(line, sizeof(line), reader))
                                         {
                                             size_t len = std::strlen(line);
                                             if (len > 0 && line[len - 1] == '\n')
                                             {
                                                 line[len - 1] = '\0';
                                             }
                                             __android_log_write(ANDROID_LOG_INFO, "ps2x", line);
                                         }
                                         fclose(reader);
                                         g_logcatPipeFds[0] = -1;
                                     });
        if (std::atexit(stopLogcatRedirect) != 0)
        {
            close(STDOUT_FILENO);
            close(STDERR_FILENO);
            close(g_logcatPipeFds[1]);
            g_logcatPipeFds[1] = -1;
            if (g_logcatThread.joinable())
            {
                g_logcatThread.join();
            }
        }
    }
#endif

    // The log is written about every 10 ms instead of line by line: there are thousands of lines a second and each write
    // held the game up. PS2X_LOGDIRECT=1 writes every line at once. A crash still writes what is waiting.
    std::atomic<bool> g_logBuffered{false};
    void bufferLog()
    {
        if (const char *e = std::getenv("PS2X_LOGDIRECT"); e != nullptr && e[0] != '0') return;
        std::setvbuf(stderr, nullptr, _IOFBF, 1u << 18);
        g_logBuffered = true;
        std::thread([] { for (;;) { std::this_thread::sleep_for(std::chrono::milliseconds(10)); std::fflush(stderr); } }).detach();
#if defined(_WIN32)
        SetUnhandledExceptionFilter([](auto *) -> long { std::fflush(stderr); return 0; });   // 0: go on to the next handler
#endif
    }

    void setupTerminateLogger() // to help on release build crashs
    {
        std::set_terminate([]()
                           {
                               g_logBuffered = false;
                               std::cerr << "[terminate] unhandled exception" << std::endl;
                               const std::exception_ptr ep = std::current_exception();
                               if (ep)
                               {
                                   try
                                   {
                                       std::rethrow_exception(ep);
                                   }
                                   catch (const std::system_error &e)
                                   {
                                       std::cerr << "[terminate] std::system_error code=" << e.code().value()
                                                 << " category=" << e.code().category().name()
                                                 << " message=" << e.what() << std::endl;
                                   }
                                   catch (const std::exception &e)
                                   {
                                       std::cerr << "[terminate] std::exception: " << e.what() << std::endl;
                                   }
                                   catch (...)
                                   {
                                       std::cerr << "[terminate] non-std exception" << std::endl;
                                   }
                               }
                               std::abort(); });
    }

    std::string normalizeGameId(const std::string &folderName)
    {
        std::string result = folderName;

        size_t underscore = result.find('_');
        if (underscore != std::string::npos)
            result[underscore] = '-';

        size_t dot = result.find('.');
        if (dot != std::string::npos)
            result.erase(dot, 1);

        std::ranges::transform(result, result.begin(), [](unsigned char character)
                               { return static_cast<char>(std::toupper(character)); });

        return result;
    }

    std::filesystem::path getExecutablePath(int argc, char *argv[])
    {
        if (argc >= 2 && argv[1] && argv[1][0] != '\0')
        {
            std::cout << "Using argv boot path" << std::endl;
            return std::filesystem::path(argv[1]);
        }
#if defined(PS2X_DEFAULT_BOOT_ELF)
        std::cout << "Using default boot file" << std::endl;
        const std::filesystem::path configuredPath = std::filesystem::path(PS2X_DEFAULT_BOOT_ELF);
#if defined(PLATFORM_VITA)
        return configuredPath;
#endif
        if (configuredPath.is_absolute())
        {
            return configuredPath;
        }
        return (std::filesystem::current_path() / configuredPath).lexically_normal();
#else
        throw std::runtime_error("Unable to determine executable path. Pass the guest ELF as argv[1] or define PS2X_DEFAULT_BOOT_ELF.");
#endif
    }
}

// S12.2020/2021: ATOMIC LINE OUTPUT FOR std::cerr.
// The log is written by several threads. Probes use a single fprintf(stderr, ...), which the
// CRT makes atomic against other fprintf calls, but the tree also contains 228 `std::cerr << a
// << b << c` chains -- each `<<` is a SEPARATE write, so another thread can land mid-line.
// Observed at runs/logs/ab_sel09/shimOFF.err:448: "[ps2xIOP]" alone on a line with its content
// displaced past an injected [prescall] line. Torn lines make LINE POSITION non-deterministic,
// which invalidated a cross-run milestone comparison and voided a set of phase percentages
// (S12.2018/2019). Fixing 228 call sites is impractical; this fixes all of them at once by
// giving cerr a streambuf that accumulates a line and emits it with ONE locked fwrite.
namespace {
class AtomicLineBuf final : public std::streambuf
{
public:
    explicit AtomicLineBuf(FILE *out) : m_out(out) {}
    ~AtomicLineBuf() override { flushLine(); }
protected:
    int overflow(int ch) override
    {
        if (ch == traits_type::eof()) { flushLine(); return 0; }
        std::lock_guard<std::mutex> lk(m_mu);
        m_line.push_back(static_cast<char>(ch));
        if (ch == 10 || m_line.size() >= 8192u) flushLocked();
        return ch;
    }
    std::streamsize xsputn(const char *sv, std::streamsize n) override
    {
        std::lock_guard<std::mutex> lk(m_mu);
        m_line.append(sv, static_cast<size_t>(n));
        if (m_line.find(static_cast<char>(10)) != std::string::npos || m_line.size() >= 8192u)
            flushLocked();
        return n;
    }
    int sync() override { flushLine(); return 0; }
private:
    void flushLine() { std::lock_guard<std::mutex> lk(m_mu); flushLocked(); }
    void flushLocked()
    {
        if (m_line.empty()) return;
        std::fwrite(m_line.data(), 1u, m_line.size(), m_out);
        if (!g_logBuffered.load(std::memory_order_relaxed)) std::fflush(m_out);
        m_line.clear();
    }
    FILE *m_out;
    std::mutex m_mu;
    std::string m_line;
};
}  // namespace

int main(int argc, char *argv[])
{
#if defined(__ANDROID__)
    redirectStdioToLogcat();
#endif
    // S12.2021: install atomic line buffering on cerr BEFORE anything logs.
    bufferLog();
    static AtomicLineBuf s_cerrBuf(stderr);
    std::cerr.rdbuf(&s_cerrBuf);
    setupTerminateLogger();

    // ---- Vulkan GS backend self-tests -------------------------------------------------------
    // PS2X_VKPHASE=0  device + memory round trip and a trivial compute dispatch (Phase 0)
    // PS2X_VKPHASE=1  additionally compile the REAL sprite kernel and build its pipeline
    // Runs BEFORE the guest is touched and exits, so it needs no ELF, no ISO and no window --
    // and so a failure here can never be confused with a boot problem. Add PS2X_VKVALIDATE=1 to
    // arm the validation layer; it proves its own channel audible before reporting anything.
    if (const char *vkPhase = std::getenv("PS2X_VKPHASE"))
    {
        const bool wantKernel = (std::atoi(vkPhase) >= 1);
        const bool wantPhase2 = (std::atoi(vkPhase) >= 2);
        const bool wantBench  = (std::atoi(vkPhase) >= 3);
        const bool p0 = ps2x::gs::VkGsPhase0SelfTest();
        bool p1 = true;
        if (wantKernel)
        {
            std::fprintf(stderr, "%c[vkgs] --- Phase 1: the real GS sprite kernel ---%c", 10, 10);
            p1 = ps2x::gs::VkGsCompileSpriteKernel();
            if (!ps2x::gs::VkGsCompileTriangleKernel()) p1 = false;
        }
        bool p2 = true;
        if (wantPhase2)
        {
            std::fprintf(stderr, "%c[vkgs] --- Phase 2: live SubmitBatch vs the CPU reference ---%c", 10, 10);
            p2 = ps2x::gs::VkGsSpritePhase2();
        }
        if (wantBench)
        {
            std::fprintf(stderr, "%c[vkgs] --- Phase 3: saturation (throughput, not latency) ---%c", 10, 10);
            ps2x::gs::VkGsSaturationBench();
        }
        std::fprintf(stderr, "[vkgs] SELFTEST %s (phase0 %s%s%s)%c",
                     (p0 && p1 && p2) ? "PASS" : "FAIL", p0 ? "PASS" : "FAIL",
                     wantKernel ? (p1 ? ", phase1 PASS" : ", phase1 FAIL") : "",
                     wantPhase2 ? (p2 ? ", phase2 PASS" : ", phase2 FAIL") : "", 10);
        std::fflush(stderr);
        return (p0 && p1 && p2) ? 0 : 1;
    }

    try
    {
        std::filesystem::path pathObj = getExecutablePath(argc, argv);

        std::string filePathStr = pathObj.string();
        std::string elfName = pathObj.filename().string();
        std::string normalizedId = normalizeGameId(elfName);

        std::string windowTitle = "PS2-Recomp | ";
        const char *gameName = getGameName(normalizedId);

#if !defined(PLATFORM_VITA)
        if (gameName)
        {
            windowTitle += std::string(gameName) + " | " + elfName;
        }
        else
#endif
        {
            windowTitle += elfName;
        }

        PS2Runtime runtime;
#if defined(PS2X_ENABLE_DEBUG_UI) && !defined(PLATFORM_VITA)
        // This hook is to prevent leak rlimgui deps to recompiler etc
        PS2DebugPanel debugPanel;
        runtime.setDebugUiCallbacks(
            [](PS2Runtime &rt, void *userData)
            {
                (void)rt;
                static_cast<PS2DebugPanel *>(userData)->initialize();
            },
            [](PS2Runtime &rt, void *userData)
            {
                static_cast<PS2DebugPanel *>(userData)->draw(rt);
            },
            [](PS2Runtime &rt, void *userData)
            {
                (void)rt;
                static_cast<PS2DebugPanel *>(userData)->shutdown();
            },
            &debugPanel);
#endif
        if (const char *title = std::getenv("PS2X_TITLE")) windowTitle = title;
        if (!runtime.initialize(windowTitle.c_str()))
        {
            std::cerr << "Failed to initialize PS2 runtime" << std::endl;
            return 1;
        }

        if (!runtime.loadELF(filePathStr))
        {
            std::cerr << "Failed to load ELF file: " << filePathStr << std::endl;
            return 1;
        }

        // Optional second argument: a CD/DVD image.
        //
        // readCdSectors() already supports raw-LBA reads straight out of a disc image
        // (Kernel/Stubs/Helpers/Support.h), which is essential for games that address the
        // disc by LBA rather than by filename -- Radiata Stories has no file table at all.
        // But IoPaths::cdImage is assigned NOWHERE else: configureIoPathsFromElf sets only
        // elfPath/elfDirectory/hostRoot/cdRoot/mcRoot, and there is no CLI or env hook, so
        // the image path stays empty, hostPath(HostPathKind::CdImage) returns "", cdvdfsv
        // never opens the ISO, and every LBA read fails.
        //
        // ⚠ MUST be AFTER loadELF: loadELF calls configureIoPathsFromElf, which rewrites
        // IoPaths and would discard this.
        //
        // Restored after the upstream merge dropped it (PLAN 12.973). Symptom when absent:
        // the runtime debugger shows `CD image: <empty>` and the guest spins forever at
        // 0x1379a0 on the disc busy byte, waiting for a read that was never issued.
        if (argc >= 3 && argv[2] && argv[2][0] != '\0')
        {
            PS2Runtime::IoPaths paths = PS2Runtime::getIoPaths();
            paths.cdImage = std::filesystem::path(argv[2]);
            PS2Runtime::setIoPaths(paths);
            std::cout << "CD image: " << PS2Runtime::getIoPaths().cdImage.string()
                      << std::endl;
        }
        else
        {
            std::cout << "CD image: <none> (no argv[2]) -- disc reads will fail"
                      << std::endl;
        }

        runtime.run();
        extern void rumbleEnd(); rumbleEnd();

#ifdef _DEBUG
        ps2_log::print_saved_location();
#endif
        std::cout.flush();
        std::cerr.flush();
        std::_Exit(0);
    }
    catch (const std::exception &e)
    {
        std::cerr << "[main] fatal exception: " << e.what() << std::endl;
    }
    catch (...)
    {
        std::cerr << "[main] fatal exception: unknown" << std::endl;
    }

    std::cout.flush();
    std::cerr.flush();
    std::_Exit(1);
}
