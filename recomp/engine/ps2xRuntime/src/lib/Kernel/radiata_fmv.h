#pragma once

// Radiata FMV bridge: DMA -> host MPEG-2 decoder -> guest frame buffer.
//
// DELIBERATELY TINY, AND DELIBERATELY NOT IN include/runtime/. Headers under
// include/runtime (ps2_memory.h, ps2_syscalls.h) are pulled into ~9,300 generated
// translation units, so adding to them costs a ~25-minute rebuild. This header is
// included by exactly three TUs: ps2_memory.cpp (the ch4 DMA feed), MPEG.cpp (the
// implementation, which is where the FFmpeg decoder and the guest frame writer already
// live), and radiata_overrides.cpp (the decode override that consumes frames).
//
// Only declarations live here. The definitions sit in MPEG.cpp because MpegFfmpegDecoder
// and writeDecodedFrameToGuest are in that file's anonymous namespace and cannot be
// referenced from anywhere else.

#include <cstddef>
#include <cstdint>

namespace ps2_stubs
{
    // Feed compressed MPEG-2 video elementary stream bytes, exactly as the guest hands
    // them to the IPU over DMA channel 4. Verified byte-for-byte identical to the movie
    // on the disc, so no fixup is applied or wanted.
    void radiataFmvFeed(const uint8_t *data, size_t size);

    // Pop one decoded frame and write it to the guest frame buffer in the layout the
    // IPU's colour-space conversion would have produced. Returns false when no frame is
    // ready yet, which is normal early in a stream: the caller should leave the buffer
    // alone rather than fabricating content.
    bool radiataFmvWriteFrame(uint8_t *rdram, uint32_t destAddr);

    // Diagnostics. fedBytes/framesWritten are cumulative; queued is the current backlog.
    void radiataFmvStats(uint64_t &fedBytes, uint64_t &framesWritten, size_t &queued);

    // Drop decoder state at a stream boundary (a new movie starts).
    void radiataFmvReset();
}
