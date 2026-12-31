// engine_mods.cpp -- player_mods.cpp without the game: reads lines "FILE ROOM MODFOLDER OUT" and writes the changed file to OUT (- = names only)
#include "runtime/player_mods.h"
#include <fstream>
#include <iostream>
#include <iterator>
#include <sstream>
int main()
{
    std::string line;
    while (std::getline(std::cin, line))
    {
        std::stringstream s(line); std::string f, room, mods, out; std::getline(s, f, '\t'); std::getline(s, room, '\t'); std::getline(s, mods, '\t'); std::getline(s, out, '\t');
        std::ifstream i(f, std::ios::binary); std::vector<uint8_t> b((std::istreambuf_iterator<char>(i)), {});
        std::cout << "ROOM " << room << "\n"; for (auto &n : modsNames(b.data(), (uint32_t)b.size(), 0u)) std::cout << "N " << n << "\n";
        std::vector<std::string> told; const int n = modsApply(b.data(), (uint32_t)b.size(), 0u, (uint32_t)std::stoul(room, nullptr, 16), mods, told);
        const int again = modsApply(b.data(), (uint32_t)b.size(), 0u, (uint32_t)std::stoul(room, nullptr, 16), mods, told);
        std::cout << "C " << n << " " << again << "\n"; for (auto &t : told) std::cout << "T " << t << "\n";
        if (out != "-") std::ofstream(out, std::ios::binary).write((const char *)b.data(), (std::streamsize)b.size());
    }
}
