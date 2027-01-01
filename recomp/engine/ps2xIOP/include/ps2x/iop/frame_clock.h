#pragma once
// How far the main processor is into the current video frame, 0 to 1. The sound processor follows it in small steps, so that both see
// each other's messages in the order the console has them. 1 stands for the end of the frame.
namespace ps2x::iop
{
    inline double g_framePart = 1.0;
}
