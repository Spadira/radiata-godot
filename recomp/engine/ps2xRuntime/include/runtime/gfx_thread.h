#pragma once
// The graphics transfers of the game (GIF path 3, VIF1 with its VU1 programs) can run on a thread of their own, in the
// order in which the game started them. On by default; PS2X_GFXTHREAD=0 turns it off. Whoever reads or changes something these
// transfers write (GS registers, VU1 memory, VIF1 registers, the renderer) calls gfxWait() first: then everything handed over is done.
#include <cstdint>
#include <functional>

namespace ps2x
{
bool gfxThreadOn();
bool gfxOnThread();                          // is the caller the graphics thread itself?
void gfxPost(std::function<void()> job);     // takes the caller's floating point mode along
void gfxWait();                              // at once when off, idle, or called from the graphics thread
uint32_t gfxFbrst();                         // VU0's FBRST as it was when the running job was handed over
extern std::function<uint32_t()> gfxReadFbrst;
}
