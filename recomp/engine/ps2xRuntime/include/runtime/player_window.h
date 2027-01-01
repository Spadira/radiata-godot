// The window: windowed, borderless or full screen, and its size (player_window.cpp). All of it on the window's own thread.
#pragma once
#include <utility>
#include <vector>

enum WindowKind { kWindowed, kBorderless, kFullScreen };
using Size = std::pair<int, int>;

void windowBegin();                                             // once, after the window was made: as the settings say
void windowFollow();                                            // every frame, outside of drawing: does what was wished for
void windowFlip();                                              // F11
WindowKind windowKind();
void windowWish(WindowKind kind);
void windowWish(Size size);                                     // kept for windowed and full screen; borderless always has the screen's own
Size windowSize();                                              // what it is now
std::vector<Size> windowSizes();                                // what the screen offers for the present kind, small to large
