// Packing of .sav files. A file of its own because windows.h clashes with other headers.
#include <cstddef>
#include <cstdint>
#include <vector>
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <compressapi.h>
#pragma comment(lib, "cabinet.lib")
#endif

// Windows' own quick packing: 47 MB become about a third.
bool pack(const std::vector<uint8_t> &in, std::vector<uint8_t> &out)
{
#ifdef _WIN32
    COMPRESSOR_HANDLE h = nullptr; if (!CreateCompressor(COMPRESS_ALGORITHM_XPRESS_HUFF, nullptr, &h)) return false;
    out.resize(in.size() + (1u << 20)); SIZE_T n = 0; const bool ok = Compress(h, in.data(), in.size(), out.data(), out.size(), &n); CloseCompressor(h); out.resize(ok ? n : 0); return ok;
#else
    return false;
#endif
}
bool unpack(const uint8_t *in, size_t size, std::vector<uint8_t> &out)
{
#ifdef _WIN32
    DECOMPRESSOR_HANDLE h = nullptr; if (!CreateDecompressor(COMPRESS_ALGORITHM_XPRESS_HUFF, nullptr, &h)) return false;
    SIZE_T n = 0; const bool ok = Decompress(h, in, size, out.data(), out.size(), &n) && n == out.size(); CloseDecompressor(h); return ok;
#else
    return false;
#endif
}
