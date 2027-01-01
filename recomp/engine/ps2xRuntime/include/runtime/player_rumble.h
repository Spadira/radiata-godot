#pragma once
#include <cstdint>

void rumbleGame(uint8_t small, uint8_t big);                    // what the game wants: small motor on or off, big one 0 to 255
void rumbleAlive();                                             // the game has read its controller; 0.3 s without that and the motors stop
bool rumbleWished();                                            // the row "Vibration" of our menu is not off
void rumbleEnd();
