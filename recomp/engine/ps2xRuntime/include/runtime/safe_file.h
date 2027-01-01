#pragma once
// A file of the player's is never written over in place: the new one is finished beside it and then takes its name in one step.
// When the computer goes off in between, the old file is still whole.
#include <chrono>
#include <cstdio>
#include <filesystem>
#include <thread>
#ifdef _WIN32
#include <io.h>
#endif

// Closes the file; true when all of it has reached the disc.
inline bool closeOnDisc(std::FILE *f)
{
    bool ok = std::ferror(f) == 0 && std::fflush(f) == 0;
#ifdef _WIN32
    ok = _commit(_fileno(f)) == 0 && ok;
#endif
    return std::fclose(f) == 0 && ok;
}

// A virus scanner or a backup program may hold the old file for a moment, so it is tried for up to a second.
inline bool takeName(const std::filesystem::path &from, const std::filesystem::path &to)
{
    for (int i = 0; i < 20; ++i)
    {
        std::error_code ec; std::filesystem::rename(from, to, ec); if (!ec) return true;
        std::this_thread::sleep_for(std::chrono::milliseconds(50));
    }
    return false;
}
