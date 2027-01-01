// Mods for rooms (player_mods.cpp). Format: docs/modding.md of radiata-godot.
#pragma once
#include <cstdint>
#include <string>
#include <vector>

// Applies all mods in 'folder' for 'room' to the scene tree of a graphics file lying at 'file' in the console's memory.
// Returns the number of objects changed; what there is to say goes into 'told'.
int modsApply(uint8_t *ram, uint32_t ramSize, uint32_t file, uint32_t room, const std::string &folder, std::vector<std::string> &told);
// The names of the room's objects as mods use them, in the order of the file (for the check against the converter).
std::vector<std::string> modsNames(uint8_t *ram, uint32_t ramSize, uint32_t file);
