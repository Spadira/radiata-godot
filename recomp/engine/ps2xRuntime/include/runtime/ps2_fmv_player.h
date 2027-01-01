// 12.3181: in-window FMV playback (see ps2_fmv_player.cpp).
#pragma once
#include <cstdint>
bool ps2xFmvStart(const char *path);
bool ps2xFmvActive();
bool ps2xFmvFrame(const uint8_t **rgba, int *w, int *h);
void ps2xFmvStop();
