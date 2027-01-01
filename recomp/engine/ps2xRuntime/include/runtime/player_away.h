// The game pauses when the player is suddenly away (player_away.cpp).
#pragma once
#include <cstdint>
struct R5900Context; class PS2Runtime;

void awayFrame();                                               // the window's thread, once a picture
void awayGuest(uint8_t *ram, R5900Context *ctx, PS2Runtime *rt);      // the game's thread, once a round, before Time_Step
