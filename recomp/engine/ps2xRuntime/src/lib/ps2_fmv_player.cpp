// 12.3181: IN-WINDOW FMV PLAYBACK.
//
// The attract movie used to be handed to a detached ffplay.exe (radiata_overrides.cpp ~8950,
// "the movie plays in its own window"). It belongs in the game's own window, so this
// decodes it in-process with the ffmpeg already linked for the IPU path and hands RGBA frames
// to the raylib present loop.
//
// Deliberately thread-free: one frame is decoded per present, paced by the stream's own PTS.
// A 640x448 MPEG-2 frame at 30 fps against a >=30 fps present loop needs no buffering, and a
// decode thread here would be one more thing to shut down cleanly.
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <chrono>
#include <string>
#include <vector>

extern "C"
{
#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libswscale/swscale.h>
#include <libavutil/imgutils.h>
}

namespace
{
    AVFormatContext *g_fmt = nullptr;
    AVCodecContext  *g_dec = nullptr;
    SwsContext      *g_sws = nullptr;
    AVFrame         *g_frame = nullptr;
    AVPacket        *g_pkt = nullptr;
    int              g_stream = -1;
    int              g_w = 0, g_h = 0;
    std::vector<uint8_t> g_rgba;
    bool             g_active = false;
    bool             g_haveFrame = false;
    unsigned long long g_nPkt = 0ull, g_nFrame = 0ull, g_nSendFail = 0ull;   // 12.3182
    bool             g_pendingValid = false;   // 12.3182: one frame decoded ahead
    double           g_pendingDue = 0.0;
    unsigned long long g_frameIdx = 0ull;   // 12.3182b: for streams with no PTS
    double           g_frameDur = 1.0 / 30.0;
    double           g_timeBase = 0.0;
    double           g_firstPts = -1.0;
    std::chrono::steady_clock::time_point g_start;

    void reportStats()
    {
        std::fprintf(stderr, "[fmv] stats: packets=%llu frames=%llu sendFail=%llu%c",
                     g_nPkt, g_nFrame, g_nSendFail, 10);
    }

    void closeAll()
    {
        if (g_sws)   { sws_freeContext(g_sws); g_sws = nullptr; }
        if (g_frame) { av_frame_free(&g_frame); }
        if (g_pkt)   { av_packet_free(&g_pkt); }
        if (g_dec)   { avcodec_free_context(&g_dec); }
        if (g_fmt)   { avformat_close_input(&g_fmt); }
        g_stream = -1; g_active = false; g_haveFrame = false;
        g_pendingValid = false; g_pendingDue = 0.0;
        g_frameIdx = 0ull; g_frameDur = 1.0 / 30.0;
        g_firstPts = -1.0; g_rgba.clear(); g_w = g_h = 0;
    }
}

bool ps2xFmvStart(const char *path)
{
    closeAll();
    if (path == nullptr || path[0] == '\0') return false;
    if (avformat_open_input(&g_fmt, path, nullptr, nullptr) < 0)
    {
        std::fprintf(stderr, "[fmv] cannot open %s\n", path);
        g_fmt = nullptr; return false;
    }
    if (avformat_find_stream_info(g_fmt, nullptr) < 0) { closeAll(); return false; }
    const AVCodec *codec = nullptr;
    g_stream = av_find_best_stream(g_fmt, AVMEDIA_TYPE_VIDEO, -1, -1, &codec, 0);
    if (g_stream < 0 || codec == nullptr) { closeAll(); return false; }
    g_dec = avcodec_alloc_context3(codec);
    if (g_dec == nullptr) { closeAll(); return false; }
    if (avcodec_parameters_to_context(g_dec, g_fmt->streams[g_stream]->codecpar) < 0) { closeAll(); return false; }
    if (avcodec_open2(g_dec, codec, nullptr) < 0) { closeAll(); return false; }
    g_frame = av_frame_alloc();
    g_pkt   = av_packet_alloc();
    if (!g_frame || !g_pkt) { closeAll(); return false; }
    const AVRational tb = g_fmt->streams[g_stream]->time_base;
    g_timeBase = (tb.den != 0) ? (double)tb.num / (double)tb.den : 0.0;
    {   // 12.3182b: prefer avg_frame_rate, fall back to r_frame_rate, then 30 fps.
        AVRational fr = g_fmt->streams[g_stream]->avg_frame_rate;
        if (fr.num <= 0 || fr.den <= 0) fr = g_fmt->streams[g_stream]->r_frame_rate;
        if (fr.num > 0 && fr.den > 0) g_frameDur = (double)fr.den / (double)fr.num;
        std::fprintf(stderr, "[fmv] frame duration %.4f s (%d/%d)%c",
                     g_frameDur, fr.num, fr.den, 10);
    }
    g_start = std::chrono::steady_clock::now();
    g_active = true;
    std::fprintf(stderr, "[fmv] in-window playback started: %s (%dx%d)\n",
                 path, g_dec->width, g_dec->height);
    return true;
}

bool ps2xFmvActive() { return g_active; }
void ps2xFmvStop()   { if (g_active) { reportStats(); std::fprintf(stderr, "[fmv] stopped%c", 10); } closeAll(); }

// Decodes at most one frame per call and only when the stream's PTS is due. Returns true when
// a frame is available to draw (the previous frame stays valid between decodes).
bool ps2xFmvFrame(const uint8_t **rgba, int *w, int *h)
{
    if (!g_active) return false;
    const double elapsed =
        std::chrono::duration<double>(std::chrono::steady_clock::now() - g_start).count();

    // 12.3182: PACE ON THE PENDING FRAME, NOT THE SHOWN ONE. The first version compared the
    // CURRENT frame's PTS against elapsed -- but that PTS is already in the past the moment the
    // frame is displayed, so every call decoded another frame. It consumed all 1,949 frames of a
    // 65-second movie in a few seconds of wall time. Decode at most one frame ahead, hold it
    // until its own PTS comes due, and only then convert it for display.
    while (!g_pendingValid)
    {
        int rc = avcodec_receive_frame(g_dec, g_frame);
        if (rc == AVERROR(EAGAIN))
        {
            const int rd = av_read_frame(g_fmt, g_pkt);
            if (rd < 0)
            {
                char e[128] = {0}; av_strerror(rd, e, sizeof(e));
                std::fprintf(stderr, "[fmv] end of stream: %s%c", e, 10);
                ps2xFmvStop(); return false;
            }
            ++g_nPkt;
            if (g_pkt->stream_index == g_stream)
            {   const int sr = avcodec_send_packet(g_dec, g_pkt);
                if (sr < 0) ++g_nSendFail; }
            av_packet_unref(g_pkt);
            continue;
        }
        if (rc == AVERROR_EOF)
        {   std::fprintf(stderr, "[fmv] decoder EOF%c", 10); ps2xFmvStop(); return false; }
        if (rc < 0)
        {
            static unsigned long long s_errs = 0ull;
            if (++s_errs <= 4ull)
            {   char e[128] = {0}; av_strerror(rc, e, sizeof(e));
                std::fprintf(stderr, "[fmv] decode error (continuing): %s%c", e, 10); }
            break;   // keep showing the last good frame; try again next present
        }
        // 12.3182b: this stream carries NO usable PTS -- best_effort_timestamp is
        // AV_NOPTS_VALUE on every frame, so the previous fallback made every frame due at
        // t=0 and the whole 1,949-frame movie raced past in a few seconds. Fall back to the
        // stream's frame RATE and schedule frame N at N/fps.
        if (g_frame->best_effort_timestamp != AV_NOPTS_VALUE)
        {
            const double pts = g_frame->best_effort_timestamp * g_timeBase;
            if (g_firstPts < 0.0) g_firstPts = pts;
            g_pendingDue = pts - g_firstPts;
        }
        else
        {
            g_pendingDue = (double)g_frameIdx * g_frameDur;
        }
        ++g_frameIdx;
        g_pendingValid = true;
    }

    if (g_pendingValid && g_pendingDue <= elapsed)
    {
        if (g_w != g_frame->width || g_h != g_frame->height || g_sws == nullptr)
        {
            g_w = g_frame->width; g_h = g_frame->height;
            if (g_sws) sws_freeContext(g_sws);
            g_sws = sws_getContext(g_w, g_h, (AVPixelFormat)g_frame->format,
                                   g_w, g_h, AV_PIX_FMT_RGBA, SWS_BILINEAR,
                                   nullptr, nullptr, nullptr);
            g_rgba.assign((size_t)g_w * (size_t)g_h * 4u, 0u);
        }
        if (g_sws != nullptr)
        {
            uint8_t *dst[4] = { g_rgba.data(), nullptr, nullptr, nullptr };
            int stride[4]   = { g_w * 4, 0, 0, 0 };
            sws_scale(g_sws, g_frame->data, g_frame->linesize, 0, g_h, dst, stride);
            g_haveFrame = true; ++g_nFrame;
        }
        g_pendingValid = false;   // consumed: decode the next one on a later call
    }

    if (!g_haveFrame) return false;
    *rgba = g_rgba.data(); *w = g_w; *h = g_h;
    return true;
}
