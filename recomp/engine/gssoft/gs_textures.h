// Textures by their content: saves them as pictures, and finds the pictures that are to take their place. For the graphics cards only (GsGpu).
// The game loads every texture in one piece. Each load gets a number made of its content when it is complete, so what is loaded over a part of it later does not matter; with the palette
// that is the texture's name, the same in every run. The menus keep theirs in the top byte of the depth buffer, which has only 24 bits, (formats 1B, 24, 2C), which is counted as a memory of its own.
// Only textures with a palette: everything else the game uses as a texture is something it drew.
#pragma once
#include <array>
#include <atomic>
#include <cstdint>
#include <functional>
#include <memory>
#include <string>
#include <vector>

struct GsPicture { int w = 0, h = 0; std::vector<uint32_t> px; };       // red first; alpha 255 = opaque (the console's 128)

// The program fills this in. Both functions are called from a thread of their own.
struct GsTextureFiles
{
    std::atomic<int> mode{0};                                   // 0 off, 1 replace, 2 save (and replace)
    std::atomic<bool> modsOn{false}; std::string mods;           // <mods>/<mod>/textures/<key>.png: the key is a number of the finished picture, the one radiata-godot gives it
    std::atomic<int> models{0};                                 // counts up when models of mods have come or gone: they can bring pictures, <mods>/<mod>/engine/<any>-<8 hex digits>.png
    std::string folder;                                         // <folder>/saved, <folder>/replace (with folders inside, as one likes)
    std::function<bool(const std::string &, GsPicture &)> load; std::function<bool(const std::string &, const GsPicture &)> save;
};
inline GsTextureFiles gsTextureFiles;

class GsTextures
{
public:
    static constexpr uint32_t kPool = 192u << 20;               // pixels of all replacements on the card at once
    struct Asked { uint32_t base, bw, psm; int w, h; const uint32_t *palette; };
    struct Found { uint32_t at = 0, size = 0; };                // at: its first pixel in the pool + 1, 0: none (yet); size: w | h << 16. Smaller versions follow, each half as large
    struct Ready { uint32_t at; std::vector<uint32_t> px; };    // goes into the pool
    GsTextures(const uint32_t *memory, bool replace, bool onlyModels = false); ~GsTextures();
    bool withMods() const, onlyModels() const;
    static bool any(bool onlyModels = false);                                          // is there a file that could be a replacement?
    void forget();                                              // all of the memory is new
    void loaded(uint32_t psm, uint32_t base, uint32_t bw, int x, int y, int w, int h);      // the game has loaded something there
    void drew(const std::array<uint64_t, 16> &pages);                   // the card drew there
    uint32_t see(const Asked &a, uint32_t &size);                               // a texture is chosen: its number for find(), 0: nothing to replace; size: w | h << 16 of what was loaded, which can be less than the game says
    uint32_t own(uint32_t key);                                 // the picture a mod's model asks for by itself: its number for find(), 0: there is none
    Found find(uint32_t number);                                // where its replacement is now
    bool next(Ready &r);                                        // one more that has come from the disk
    void picture();                                             // one picture is finished
private:
    struct Impl; std::unique_ptr<Impl> m;
};
