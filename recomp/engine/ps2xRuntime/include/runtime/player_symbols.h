// Which buttons are shown, and how: those of the controller or keyboard in the player's hands (player_symbols.cpp).
#pragma once
#include <cstdint>
#include <string>
#include <vector>

enum SymbolSet { kSymbolsAuto, kSymbolsSony, kSymbolsXbox, kSymbolsKeys, kSymbolSets };      // the setting "symbols"

void symbolsFrame();                                            // the window's thread, once a picture
int symbolsNow();                                               // kSymbolsSony, kSymbolsXbox or kSymbolsKeys
int symbolsUsed();                                              // the device used last: 1 a controller, 2 the keyboard, 0 none yet
int symbolsPad();                                               // the same without the keyboard: what the controller has
std::string symbolOf(int action, int set);                      // short: "L1", "LB", "Q"; the bytes 1-8 are shapes: triangle circle cross square, arrows up right down left
void symbolsGuest(uint8_t *ram);                                // the game's thread, once a picture: the signs that stand in texts
const uint8_t *symbolsPacket(const uint8_t *data, uint32_t size);      // a packet for the GS on its way: the same one, or a copy with other buttons in its picture
