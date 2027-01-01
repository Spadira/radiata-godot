// The Graphics Synthesizer as compute programs, one source for Vulkan (SPIR-V) and Direct3D 12 (DXIL). Same steps and rounding as gs_soft_span8.cpp.
// Graphics memory is one buffer of 4 MiB per picture instance; N x N instances look at the scene from 1/N pixel further right and down (GsSoft::setShift).
#ifdef VULKAN
#define AT(n) [[vk::binding(n)]]
#else
#define AT(n)
#endif
struct Push { uint4 v[8]; };
#ifdef VULKAN
[[vk::push_constant]] Push P;
#else
ConstantBuffer<Push> P : register(b0);
#endif
AT(0) RWStructuredBuffer<uint> vram : register(u0);             // instances * 1M words
AT(1) RWStructuredBuffer<uint> snap : register(u1);             // the picture before a primitive that reads its own surroundings
AT(2) RWStructuredBuffer<uint> kept : register(u2);             // 4 slots * instances * 1024 x 512: pictures before the copy for the television
AT(3) RWStructuredBuffer<uint> temp : register(u3);             // pixels on their way in a copy
AT(4) RWStructuredBuffer<uint> shown : register(u4);            // the finished picture
AT(5) StructuredBuffer<uint> up : register(t0);                 // what the processor sends: primitives, states, tile lists, palettes, pixels
AT(6) StructuredBuffer<uint> lut : register(t1);                // place of a pixel inside its page, per format
AT(8) StructuredBuffer<uint> pictures : register(t2);          // replacements for textures, see gs_textures.h
AT(7) RWStructuredBuffer<uint> inWindow : register(u5);         // the window's picture, ready for its format

static uint gInst;                                              // first word of this instance's memory
uint sizeClass(uint psm) { return psm == 2 || psm == 10 || psm == 0x32 || psm == 0x3A ? 1 : psm == 0x13 ? 2 : psm == 0x14 ? 3 : 0; }
uint at32(uint l, uint base, uint bw, uint x, uint y) { return (base * 64 + ((y >> 5) * bw + (x >> 6)) * 2048 + lut[l + ((y & 31) << 7 | (x & 63))]) & 0xFFFFF; }
uint at16(uint l, uint base, uint bw, uint x, uint y) { return (base * 128 + ((y >> 6) * bw + (x >> 6)) * 4096 + lut[l + ((y & 63) << 7 | (x & 63))]) & 0x1FFFFF; }
uint at8(uint l, uint base, uint bw, uint x, uint y) { return (base * 256 + ((y >> 6) * (bw >> 1) + (x >> 7)) * 8192 + lut[l + ((y & 63) << 7 | (x & 127))]) & 0x3FFFFF; }
uint at4(uint l, uint base, uint bw, uint x, uint y) { return (base * 512 + ((y >> 7) * (bw >> 1) + (x >> 7)) * 16384 + lut[l + ((y & 127) << 7 | (x & 127))]) & 0x7FFFFF; }
uint from16(uint c) { return (c & 0x1F) << 3 | (c & 0x3E0) << 6 | (c & 0x7C00) << 9 | (c & 0x8000) << 16; }
uint to16(uint c) { return (c >> 3 & 0x1F) | (c >> 6 & 0x3E0) | (c >> 9 & 0x7C00) | (c >> 16 & 0x8000); }
void putBits(uint word, uint mask, uint v) { uint old; InterlockedAnd(vram[gInst + word], ~mask, old); InterlockedOr(vram[gInst + word], v & mask, old); }

// (A - B) * k / 128 + D; m: the bits of the register ALPHA
int mixed(int c, int d, int k, uint m)
{ const uint a = m & 3, b = m >> 2 & 3, e = m >> 6 & 3; return (((a == 0 ? c : a == 1 ? d : 0) - (b == 0 ? c : b == 1 ? d : 0)) * k >> 7) + (e == 0 ? c : e == 1 ? d : 0); }

#ifdef DRAW
// P.v[0]: primitives, states, tiles (offsets in up), N;  v[1]: frame base, width, psm, lut;  v[2]: depth base, psm, lut, flags (1 write through, 2 read the snapshot, 4 depth, 8 colour)
#define STATE 42
#define PRIM 52
static uint S;                                                  // the state of the primitive at hand
static uint gFlags;
bool on(uint bit) { return (gFlags >> bit & 1) != 0; }
uint tex(uint i) { return (P.v[2].w & 2) != 0 ? snap[gInst + i] : vram[gInst + i]; }
uint tint(uint c, bool none, uint a) { return c | (on(18) && none ? 0 : a) << 24; }
uint texel(uint psm, uint l, uint base, uint bw, uint x, uint y)
{
    const uint pal = up[S + 22];
    if (psm == 0x13) { const uint a = at8(l, base, bw, x, y); return up[pal + (tex(a >> 2) >> ((a & 3) * 8) & 255)]; }
    if (psm == 0x14) { const uint a = at4(l, base, bw, x, y); return up[pal + (tex(a >> 3) >> ((a & 7) * 4) & 15)]; }
    if (sizeClass(psm) == 0)
    {
        const uint c = tex(at32(l, base, bw, x, y));
        if (psm == 0x1B) return up[pal + (c >> 24)];
        if (psm == 0x24) return up[pal + (c >> 24 & 15)];
        if (psm == 0x2C) return up[pal + (c >> 28)];
        if (psm == 0x01 || psm == 0x31) return tint(c & 0xFFFFFF, (c & 0xFFFFFF) == 0, up[S + 20]);
        return c;
    }
    const uint a = at16(l, base, bw, x, y), c = tex(a >> 1) >> ((a & 1) * 16) & 0xFFFF;
    return (c & 0x8000) != 0 ? (from16(c) & 0xFFFFFF) | up[S + 21] << 24 : tint(from16(c) & 0xFFFFFF, c == 0, up[S + 20]);
}
uint wrap(uint mode, int c, int m, int lo, int hi)
{ return mode == 0 ? (uint)(c & m) : mode == 1 ? (uint)clamp(c, 0, m) : mode == 2 ? (uint)(c < lo ? lo : c > hi ? hi : c) : (uint)((c & lo) | hi); }
uint fetch(int level, bool lin, float u, float v)
{
    const uint psm = up[S + 9], l = up[S + 10], m = up[S + 13], base = up[S + 24 + level], bw = up[S + 31 + level], wms = m >> 4 & 3, wmt = m >> 8 & 3;
    const int mw = max((int)up[S + 11] >> level, 1) - 1, mh = max((int)up[S + 12] >> level, 1) - 1, lu = (int)up[S + 14] >> level, hu = (int)up[S + 15] >> level, lv = (int)up[S + 16] >> level, hv = (int)up[S + 17] >> level;
    precise const float k = 1.0 / (float)(1u << level), fu = u * k + 0.01, fv = v * k + 0.01;
    const int iu = (int)floor(clamp(fu, -1e8, 1e8)), iv = (int)floor(clamp(fv, -1e8, 1e8));
    if (!lin) return texel(psm, l, base, bw, wrap(wms, iu >> 4, mw, lu, hu), wrap(wmt, iv >> 4, mh, lv, hv));
    const int a = iu - 8, b = iv - 8; const uint x = a & 15, y = b & 15, x0 = wrap(wms, a >> 4, mw, lu, hu), y0 = wrap(wmt, b >> 4, mh, lv, hv), M = 0x00FF00FF;
    uint t = texel(psm, l, base, bw, x0, y0), w = (16 - x) * (16 - y), lo = (t & M) * w, hi = (t >> 8 & M) * w; const uint x1 = wrap(wms, (a >> 4) + 1, mw, lu, hu), y1 = wrap(wmt, (b >> 4) + 1, mh, lv, hv);
    if (x != 0) { t = texel(psm, l, base, bw, x1, y0); w = x * (16 - y); lo += (t & M) * w; hi += (t >> 8 & M) * w; }
    if (y != 0) { t = texel(psm, l, base, bw, x0, y1); w = (16 - x) * y; lo += (t & M) * w; hi += (t >> 8 & M) * w; }
    if (x != 0 && y != 0) { t = texel(psm, l, base, bw, x1, y1); w = x * y; lo += (t & M) * w; hi += (t >> 8 & M) * w; }
    return (lo >> 8 & M) | (hi & ~M);
}
// Graphics processors may round a division either way; the console's pictures need it right. One step of correction with the exact remainder.
float recip(float q)
{
    const float r = 1.0 / q; precise float c = 4097.0 * r, d = 4097.0 * q; precise float rh = c - (c - r), qh = d - (d - q); precise float rl = r - rh, ql = q - qh;
    precise float p = r * q; precise float e = ((rh * qh - p) + rh * ql + rl * qh) + rl * ql; precise float left = (1.0 - p) - e; precise float o = r + r * left; return abs(left) < 1e-4 ? o : r;
}
uint sample(float u, float v, float q)
{
    const uint m = up[S + 13], minFilter = m >> 12 & 7; const int maxLevel = (int)(m >> 16 & 7); const bool fst = on(7), mag = on(16), fixedLod = on(17) || fst, minLinear = minFilter == 1 || minFilter >= 4;
    if (!fst) { precise float i = recip(q), a = u * i, b = v * i; u = a * (float)(up[S + 11] * 16); v = b * (float)(up[S + 12] * 16); }
    if (minFilter == (mag ? 1u : 0u) && maxLevel == 0) return fetch(0, mag, u, v);
    if (minFilter < 2)
    {
        if (minLinear == mag) return fetch(0, mag, u, v);
        const bool smaller = fixedLod ? asfloat(up[S + 18]) > 0.0 : abs(q) < asfloat(up[S + 19]); return fetch(0, smaller == minLinear, u, v);
    }
    precise float l = asfloat(up[S + 18]); if (!fixedLod) l -= log2(abs(q)) * (float)(1u << (m >> 20 & 3));
    bool lin = mag; int level = 0, part = 0;
    if (l > 0.0)
    {
        lin = minLinear; l = min(l, (float)maxLevel);
        if ((minFilter & 1) != 0) { level = (int)l; const float f = l - (float)level; if (level < maxLevel && f > 0.0) part = (int)(f * 16.0); } else level = (int)(l + 0.5);
    }
    const uint c0 = fetch(level, lin, u, v); if (part == 0) return c0;
    const uint c1 = fetch(level + 1, lin, u, v), M = 0x00FF00FF, w1 = part, w0 = 16 - part;
    return (((c0 & M) * w0 + (c1 & M) * w1) >> 4 & M) | (((c0 >> 8 & M) * w0 + (c1 >> 8 & M) * w1) >> 4 & M) << 8;
}
// A picture in the place of the texture. x, y: where, in its own pixels; how many of them one pixel of the screen covers decides which of its smaller versions is taken.
int inside(uint mode, float p, int n, float k, int lo, int hi)        // n: its size, k: how many times the texture's
{
    const int i = (int)floor(p); if (mode == 0) return i - (int)floor((float)i / n) * n; if (mode == 1) return clamp(i, 0, n - 1);
    if (mode == 2) return clamp(i, (int)(lo * k), max((int)((hi + 1) * k) - 1, 0));
    const int o = (int)floor(p / k); return clamp((int)(((o & lo) | hi) * k + (p - o * k)), 0, n - 1);
}
float4 pictureAt(float x, float y, int level)
{
    uint at = up[S + 38] - 1, w = up[S + 39] & 0xFFFF, h = up[S + 39] >> 16; for (int l = 0; l < level; ++l) { at += w * h; w = max(w >> 1, 1); h = max(h >> 1, 1); }
    const uint m = up[S + 13], wms = m >> 4 & 3, wmt = m >> 8 & 3; const uint tw = up[S + 40] & 0xFFFF, th = up[S + 40] >> 16; const float kx = (float)w / tw, ky = (float)h / th; const float u = x * kx - 0.5, v = y * ky - 0.5, fu = u - floor(u), fv = v - floor(v); float4 sum = 0;
    for (uint i = 0; i < 4; ++i)
    {
        const int a = inside(wms, u + (i & 1), w, kx, up[S + 14], up[S + 15]), b = inside(wmt, v + (i >> 1), h, ky, up[S + 16], up[S + 17]); const uint c = pictures[at + b * w + a];
        sum += float4(c & 255, c >> 8 & 255, c >> 16 & 255, c >> 24) * ((i & 1) != 0 ? fu : 1 - fu) * ((i & 2) != 0 ? fv : 1 - fv);
    }
    return sum;
}
uint picture(float u, float v, float q, float3 dx, float3 dy, float N)       // dx, dy: their change over a sixteenth of a pixel
{
    const float step = 16.0 / N; float2 a, b, p; const float2 was = float2(up[S + 11], up[S + 12]), real = float2(up[S + 40] & 0xFFFF, up[S + 40] >> 16), now = float2(up[S + 39] & 0xFFFF, up[S + 39] >> 16);
    if (on(7)) { p = float2(u, v) / 16; a = dx.xy / 16; b = dy.xy / 16; }
    else { const float i = 1 / q; p = float2(u, v) * i; a = (dx.xy - p * dx.z) * i * was; b = (dy.xy - p * dy.z) * i * was; p *= was; }
    a *= step; b *= step; if (!on(16)) p += (a + b) * 0.5;       // a texture with hard pixels: its pixel begins at the corner, not around the middle
    const float2 k = now / real; const float l = clamp(0.5 * log2(max(max(dot(a * k, a * k), dot(b * k, b * k)), 1e-8)), 0, floor(log2(max(now.x, now.y)))); const int f = (int)l;
    float4 c = pictureAt(p.x, p.y, f); if (l > f) c = lerp(c, pictureAt(p.x, p.y, f + 1), l - f);
    const uint4 o = (uint4)clamp(c + 0.5, 0, 255); return o.x | o.y << 8 | o.z << 16 | o.w << 24;
}
double wide(uint at) { return asdouble(up[at], up[at + 1]); }

[numthreads(16, 16, 1)] void main(uint3 group : SV_GroupID, uint3 local : SV_GroupThreadID)
{
    const uint N = P.v[0].w, inst = group.y, tile = P.v[0].z + group.x * 3, xy = up[tile], list = up[tile + 1], count = up[tile + 2]; gInst = inst << 20;
    const int sx = (int)(inst % N * 16 / N), sy = (int)(inst / N * 16 / N), x = (int)((xy & 0xFFFF) * 16 + local.x), y = (int)((xy >> 16) * 16 + local.y), X = x * 16, Y = y * 16;
    const uint width = P.v[1].y, fpsm = P.v[1].z, zpsm = P.v[2].y, flags = P.v[2].w, fc = sizeClass(fpsm), zc = sizeClass(zpsm); const bool f24 = fpsm == 0x01 || fpsm == 0x31, z24 = zpsm == 0x31;
    const double zmax = zc != 0 ? 65535.0L : z24 ? 16777215.0L : 4294967295.0L;
    // the pixel stays in registers while the primitives go over it
    uint cat = 0, zat = 0, colour = 0, depth = 0; bool newC = false, newZ = false;
    if (fc != 0) { cat = at16(P.v[1].w, P.v[1].x, width, x, y); colour = vram[gInst + (cat >> 1)] >> ((cat & 1) * 16) & 0xFFFF; } else { cat = at32(P.v[1].w, P.v[1].x, width, x, y); colour = vram[gInst + cat]; }
    if ((flags & 4) != 0) { if (zc != 0) { zat = at16(P.v[2].z, P.v[2].x, width, x, y); depth = vram[gInst + (zat >> 1)] >> ((zat & 1) * 16) & 0xFFFF; } else { zat = at32(P.v[2].z, P.v[2].x, width, x, y); depth = vram[gInst + zat]; } }
    for (uint n = 0; n < count; ++n)
    {
        const uint p = P.v[0].x + up[list + n] * PRIM, kind = up[p + 1] & 15, shifted = up[p + 1] >> 4;
        if (x < (int)up[p + 4] || x >= (int)up[p + 5] || y < (int)up[p + 6] || y >= (int)up[p + 7]) continue;
        const int mx = shifted != 0 ? sx : 0, my = shifted != 0 ? sy : 0, px = X + mx, py = Y + my; const uint e = p + 14;
        if (kind == 3)
        {
            bool inside = true;
            [unroll] for (uint i = 0; i < 3; ++i) { const uint k = e + i * 4; const int64_t K = (int64_t)((uint64_t)up[k + 2] | (uint64_t)up[k + 3] << 32); inside = inside && (int64_t)(int)up[k] * py - (int64_t)(int)up[k + 1] * px + K >= 0; }
            if (!inside) continue;
        }
        else if (kind == 6) { if (px < (int)up[e] || px >= (int)up[e + 1] || py < (int)up[e + 2] || py >= (int)up[e + 3]) continue; }
        else if ((int)up[p + 2] - mx >> 4 != x || (int)up[p + 3] - my >> 4 != y) continue;
        S = P.v[0].y + up[p] * STATE; gFlags = up[S];
        const uint scan = up[S + 23]; if (scan >= 2 && (uint)(y & 1) == (scan & 1)) continue;
        const int hx = px - (int)up[p + 2], hy = py - (int)up[p + 3]; uint z = 0;
        if (on(0) || on(1))
        {
            precise double d = wide(p + 8) + wide(p + 12) * (double)hy; d = d + wide(p + 10) * (double)hx; z = (uint)(d < 0.0L ? 0.0L : d > zmax ? zmax : d);
            const uint old = z24 ? depth & 0xFFFFFF : depth; if (on(1) && (on(2) ? z <= old : z < old)) continue;
        }
        const uint A = p + 28; float c[8];
        [unroll] for (uint i = 0; i < 8; ++i)
        {
            precise float o = asfloat(up[A + i]); const float dx = asfloat(up[A + 8 + i]), dy = asfloat(up[A + 16 + i]);
            if (shifted == 2 && i >= 5) o -= dx * (float)sx + dy * (float)sy;
            if (kind == 6 && shifted != 0 && (i == 5 && x >= (int)up[e + 4] || i == 6 && y >= (int)up[e + 5])) o -= dx * (float)sx + dy * (float)sy;    // the last column and line stay where they are
            precise float r = o + dy * (float)hy; precise float w = r + dx * (float)hx; c[i] = w;
        }
        int4 k = (int4)clamp(float4(c[0], c[1], c[2], c[3]) + 0.01, 0.0, 255.0);
        const uint m13 = up[S + 13];
        if (on(4))
        {
            const uint t = up[S + 38] != 0 ? picture(c[5], c[6], c[7], float3(asfloat(up[A + 13]), asfloat(up[A + 14]), asfloat(up[A + 15])), float3(asfloat(up[A + 21]), asfloat(up[A + 22]), asfloat(up[A + 23])), N) : sample(c[5], c[6], c[7]), tfx = m13 & 3; const int3 q = int3(t & 255, t >> 8 & 255, t >> 16 & 255); const int tA = (int)(t >> 24);
            if (tfx == 0) { k.rgb = min(q * k.rgb >> 7, 255); if (on(15)) k.a = min(tA * k.a >> 7, 255); }
            else if (tfx == 1) { k.rgb = q; if (on(15)) k.a = tA; }
            else { k.rgb = min(min(q * k.rgb >> 7, 255) + k.a, 255); if (on(15)) k.a = tfx == 2 ? min(tA + k.a, 255) : tA; }
        }
        if (on(5)) { const int f = (int)clamp(c[4] + 0.01, 0.0, 255.0); const uint fog = up[S + 8]; k.rgb = f * k.rgb + (255 - f) * int3(fog & 255, fog >> 8 & 255, fog >> 16 & 255) >> 8; }
        bool writeZ = on(0), writeC = on(3); uint mask = up[S + 1];
        if (on(8))
        {
            const uint t = up[S + 2], how = t & 7, fail = t >> 4 & 3; const int ref = (int)(t >> 8 & 255), a = k.a;
            const bool ok = how == 0 ? false : how == 2 ? a < ref : how == 3 ? a <= ref : how == 4 ? a == ref : how == 5 ? a >= ref : how == 6 ? a > ref : how == 7 ? a != ref : true;
            if (!ok) { if (fail == 0) continue; if (fail != 2) writeZ = false; if (fail == 2) writeC = false; if (fail == 3 && fc == 0) mask |= 0xFF000000; }
        }
        const uint dst = fc != 0 ? from16(colour) : colour; if (on(9) && (dst >> 31 != 0) != on(10)) continue;
        if (writeZ) { depth = z24 ? (depth & 0xFF000000) | z : z; newZ = true; }
        if (!writeC) continue;
        if (on(6) && !(on(12) && k.a < 128))
        {
            const uint m = up[S + 3], how = m >> 4 & 3; const int q = how == 0 ? k.a : how == 1 ? (f24 ? 128 : (int)(dst >> 24)) : (int)(m >> 8 & 255);
            k.r = mixed(k.r, (int)(dst & 255), q, m); k.g = mixed(k.g, (int)(dst >> 8 & 255), q, m); k.b = mixed(k.b, (int)(dst >> 16 & 255), q, m);
        }
        if (on(14)) k.rgb += (int)(up[S + 4 + (y & 3)] << (24 - (x & 3) * 8)) >> 24;
        k.rgb = on(11) ? clamp(k.rgb, 0, 255) : k.rgb & 255;
        if (on(13)) k.a |= 128;
        const uint o = (uint)k.r | (uint)k.g << 8 | (uint)k.b << 16 | (uint)k.a << 24;
        if (fc != 0) { const uint h = to16(mask); colour = (to16(o) & ~h) | (colour & h); } else { if (f24) mask |= 0xFF000000; colour = (o & ~mask) | (colour & mask); }
        newC = true; if ((flags & 1) != 0) vram[gInst + cat] = colour;                    // a later primitive reads this pixel as a texture
    }
    if (newC) { if (fc != 0) putBits(cat >> 1, 0xFFFFu << ((cat & 1) * 16), colour << ((cat & 1) * 16)); else vram[gInst + cat] = colour; }
    if (newZ) { if (zc != 0) putBits(zat >> 1, 0xFFFFu << ((zat & 1) * 16), depth << ((zat & 1) * 16)); else vram[gInst + zat] = depth; }
}
#endif

#if defined(TAKE) || defined(PUT)
// P.v[0]: base, width, psm, lut;  v[1]: x, y, w, h of the rectangle;  v[2]: first pixel, pixels, where the pixels are, 1 = in up (the same for all), 0 = in temp (one set per instance)
[numthreads(256, 1, 1)] void main(uint3 id : SV_DispatchThreadID)
{
    const uint i = id.x; if (i >= P.v[2].y) return;
    const uint n = P.v[2].x + i, x = (P.v[1].x + n % P.v[1].z) & 2047, y = (P.v[1].y + n / P.v[1].z) & 2047, base = P.v[0].x, bw = P.v[0].y, psm = P.v[0].z, l = P.v[0].w, c = sizeClass(psm); gInst = id.y << 20;
    uint a, word, sh = 0, mask = 0xFFFFFFFF;
    if (c == 0) { word = at32(l, base, bw, x, y); if (psm == 0x01 || psm == 0x31) mask = 0xFFFFFF; else if (psm == 0x1B) { sh = 24; mask = 0xFF; } else if (psm == 0x24) { sh = 24; mask = 15; } else if (psm == 0x2C) { sh = 28; mask = 15; } }
    else if (c == 1) { a = at16(l, base, bw, x, y); word = a >> 1; sh = (a & 1) * 16; mask = 0xFFFF; }
    else if (c == 2) { a = at8(l, base, bw, x, y); word = a >> 2; sh = (a & 3) * 8; mask = 255; }
    else { a = at4(l, base, bw, x, y); word = a >> 3; sh = (a & 7) * 4; mask = 15; }
#ifdef TAKE
    temp[(id.y << 20) + i] = vram[gInst + word] >> sh & mask;
#else
    const uint v = P.v[2].w != 0 ? up[P.v[2].z + i] : temp[(id.y << 20) + i];
    if (mask == 0xFFFFFFFF) vram[gInst + word] = v; else putBits(word, mask << sh, v << sh);
#endif
}
#endif

#ifdef KEEP
// The last step of a picture: P.v[0]: base, width, lut, slot;  v[1]: first column, one past the last, lines, flags (1 plain copy, 2 blend, 4 tcc, 8 decal, 16 24-bit);  v[2]: colour, ta0, blend equation, instances
[numthreads(16, 16, 1)] void main(uint3 id : SV_DispatchThreadID)
{
    const uint x = P.v[1].x + id.x, y = id.y; if (x >= P.v[1].y || y >= P.v[1].z) return;
    gInst = id.z << 20; const uint to = (P.v[0].w * P.v[2].w + id.z << 19) + (y << 10) + x, t = vram[gInst + at32(P.v[0].z, P.v[0].x, P.v[0].y, x, y)], f = P.v[1].w;
    if ((f & 1) != 0) { kept[to] = t | 0xFF000000; return; }
    const uint d = kept[to], colour = P.v[2].x, m = P.v[2].z; const int ka = (int)(colour >> 24), tA = (int)((f & 16) != 0 ? P.v[2].y : t >> 24), a = (f & 4) == 0 ? ka : (f & 8) != 0 ? tA : min(255, tA * ka >> 7); uint o = 0xFF000000;
    for (uint i = 0; i < 24; i += 8)
    {
        int q = (int)(t >> i & 255); if ((f & 8) == 0) q = min(255, q * (int)(colour >> i & 255) >> 7);
        const int e = (int)(d >> i & 255); if ((f & 2) != 0) { const uint how = m >> 4 & 3; q = mixed(q, e, how == 0 ? a : how == 1 ? 128 : (int)(m >> 8 & 255), m); }
        o |= (uint)clamp(q, 0, 255) << i;
    }
    kept[to] = o;
}
#endif

#if defined LIGHT || defined LAMPS || defined SOFTEN || defined CALM
// Soft shading where things meet: for every pixel it is measured how much of the space above its surface is filled by what stands close to it.
// P.v[0]: frame base, width, lut, lut of the depth;  v[1]: depth base, w, h, instances;  v[2]: depth value = a + b / distance; pixels at distance 1, across and down;  v[3]: strength, reach in the game's units (cm), samples, whether lamps throw shadows;  v[4]: strength of the lamps, from which brightness on something glows, the room's own light (red green blue)
// v[5].yzw: the way to the sun;  v[6]: its strength, whether a fight is on, and then: how much of the lamps' strength is left for what is solid, from which brightness on an effect glows
// v[7].x: 1 = LAMPS looks for sparks and halos drawn after the last LIGHT, 2 = LIGHT has such a list from the picture before, 3 = LAMPS fades the lamps of a fight in and out;  v[7].z: how many places of effects the game has named (from word 600 on, 4 words each)
// v[7].y: how much in a dark place counts what is brighter than white paper would be there
// Changes only the pixel's own colour. Every instance turns its samples another way, so a finer picture is a smoother one too.
float3 place(int2 q, out float z)
{
    z = (float)(vram[gInst + at32(P.v[0].w, P.v[1].x, P.v[0].y, (uint)q.x, (uint)q.y)] & 0xFFFFFF); const float d = asfloat(P.v[2].y) / max(z - asfloat(P.v[2].x), 1.0);
    return float3((q.x + 0.5 - P.v[1].y * 0.5) / asfloat(P.v[2].z), (q.y + 0.5 - P.v[1].z * 0.5) / asfloat(P.v[2].w), 1) * d;
}
float3 side(int2 q, int2 d, float3 p)                           // to the neighbour that belongs to the same surface
{
    const int2 last = int2(P.v[1].yz) - 1; float z; const float3 a = place(clamp(q + d, 0, last), z) - p, b = p - place(clamp(q - d, 0, last), z);
    return abs(a.z) < abs(b.z) && any(q + d <= last) || any(q - d < 0) ? a : b;
}
float glowsFrom(float3 c, float least) { return saturate((max(c.x, max(c.y, c.z)) - least + 20) / 85); }
float glows(float3 c) { return glowsFrom(c, asfloat(P.v[4].y)); }
// Lit windows, small lamps, glowing flowers are dimmer than the brightness from which on everything glows, but in the dark they still outshine what the room's light could make of a white
// thing. Signs, clothes, snow and paper cannot.
float outshines(float3 c) { const float3 q = c / (255 * asfloat(uint3(P.v[4].zw, P.v[5].x))); return saturate((max(q.x, max(q.y, q.z)) - 1.1) / 0.4) * asfloat(P.v[7].y); }
static const uint kLamps = 64;                                  // temp: how many, then from word 8 on 8 words each: place, strength, colour
static const uint kThen = 1024 + 2 * 576 * 448, kSparks = (1 << 20) - 1024;      // the scene before the sparks; their list. As in gs_gpu.cpp
#endif

#ifdef LAMPS
// In a fight light comes and goes over a few pictures: kFaded keeps what shone in the picture before, as the lists do (how many, then from word 8 on 8 words each). Every lamp found now is counted to the
// nearest one kept, or becomes a new one that begins dark; then each goes towards what was found for it, up faster than down. How far is a matter of time and not of pictures (gs_gpu.cpp).
// From word kMoved on: the way from the camera then to the camera now, how far up, down, along; whether there is nothing kept, whether there is a list of sparks, the limit.
static const uint kFaded = kSparks + 528, kMostFaded = 60, kMoved = 696;
float3 vec(uint at) { return float3(asfloat(temp[at]), asfloat(temp[at + 1]), asfloat(temp[at + 2])); }
void put(uint at, float3 v) { temp[at] = asuint(v.x); temp[at + 1] = asuint(v.y); temp[at + 2] = asuint(v.z); }
void fade()
{
    const float up = asfloat(temp[kMoved + 12]), down = asfloat(temp[kMoved + 13]), along = asfloat(temp[kMoved + 14]), most = asfloat(temp[kMoved + 17]); const uint found = 1024;       // found: 8 words each, LIGHT writes over it afterwards
    uint n = temp[kMoved + 15] != 0 ? 0 : min(temp[kFaded], kMostFaded);
    for (uint i = 0; i < n; ++i)
    {
        const uint at = kFaded + 8 + i * 8; const float3 p = vec(at); for (uint j = 0; j < 8; ++j) temp[found + i * 8 + j] = 0;
        put(at, float3(dot(vec(kMoved), p) + asfloat(temp[kMoved + 3]), dot(vec(kMoved + 4), p) + asfloat(temp[kMoved + 7]), dot(vec(kMoved + 8), p) + asfloat(temp[kMoved + 11])));
    }
    const uint own = min(temp[0], kLamps), count = own + (temp[kMoved + 16] != 0 ? min(temp[kSparks], kLamps) : 0);
    for (uint k = 0; k < count; ++k)
    {
        const uint at = k < own ? 8 + k * 8 : kSparks + 8 + (k - own) * 8; const float3 p = vec(at); const float power = asfloat(temp[at + 3]); if (!(power > 0)) continue; float least = 150 * 150; uint to = n;
        for (uint l = 0; l < n; ++l) { const float3 d = vec(kFaded + 8 + l * 8) - p; if (dot(d, d) < least) { least = dot(d, d); to = l; } }
        if (to == n) { if (n == kMostFaded) continue; ++n; put(kFaded + 8 + to * 8, p); for (uint j = 3; j < 8; ++j) temp[kFaded + 8 + to * 8 + j] = 0; for (uint m = 0; m < 8; ++m) temp[found + to * 8 + m] = 0; }
        const uint f = found + to * 8; put(f, vec(f) + p * power); temp[f + 3] = asuint(asfloat(temp[f + 3]) + power); put(f + 4, vec(f + 4) + vec(at + 4) * power);
    }
    uint left = 0; float all = 0;
    for (uint q = 0; q < n; ++q)
    {
        const uint at = kFaded + 8 + q * 8, f = found + q * 8, to = kFaded + 8 + left * 8; const float was = asfloat(temp[at + 3]), now = asfloat(temp[f + 3]), much = now > was ? up : down, power = lerp(was, now, much); if (now <= 0 && power < 0.01) continue;
        const float3 p = now > 0 ? lerp(vec(at), vec(f) / now, was > 0 ? along : 1) : vec(at), light = lerp(vec(at + 4) * was, vec(f + 4), much);
        put(to, p); temp[to + 3] = asuint(power); put(to + 4, light / max(power, 1e-6)); all += power; ++left;
    }
    temp[kFaded] = left; temp[kFaded + 1] = asuint(all); temp[0] = left; const float keep = all > most ? (most + (all - most) * 0.25) / all : 1;          // a sea of flames must not light the more the larger it gets
    for (uint o = 0; o < left; ++o) { const uint at = kFaded + 8 + o * 8, to = 8 + o * 8; const float power = asfloat(temp[at + 3]) * keep; put(to, vec(at)); temp[to + 3] = temp[to + 7] = asuint(power); put(to + 4, vec(at + 4)); }
}
// Effects (spells, fire, hits, trails of swords) are drawn see-through and leave their own opacity in the top byte; what is solid leaves 128 there. So bright ground is no effect.
bool halo() { return P.v[7].x == 1 && P.v[6].y == 0; }       // outside a fight: the halo of a street lamp, a floating light, drawn after LIGHT
bool effect(uint c) { return P.v[6].y != 0 && c >> 24 != 128; }
float glowing(uint c, uint x, uint y)
{
    const float3 k = float3(c & 255, c >> 8 & 255, c >> 16 & 255); if (P.v[7].x != 1) return effect(c) ? glowsFrom(k, asfloat(P.v[6].w)) : glows(k);
    const uint t = temp[kThen + at32(P.v[0].z, 0, P.v[0].y, x, y)]; const float now = max(k.x, max(k.y, k.z)), then = max(t & 255, max(t >> 8 & 255, t >> 16 & 255));       // the top byte says nothing any more: the after-image has gone over it
    if (halo())             // only what it adds. The ground under it has our light of the picture before in it, and where the two together reach 255 the halo would look the smaller for it, get less light, look larger again: there the ground counts as it was without
    {
        const float3 ground = float3(t & 255, t >> 8 & 255, t >> 16 & 255); const uint v = temp[1024 + y * P.v[1].y + x + P.v[1].y * P.v[1].z]; const float3 m = float3(v & 2047, v >> 11 & 2047, v >> 22) / float3(2047, 2047, 1023), lit = m * m * 8 * saturate((then - 36) / 28);
        return glowsFrom(lerp(k - ground, k - ground / (1 + lit), saturate((k - 215) / 40)), asfloat(P.v[6].w) - 50);
    }
    return glowsFrom(k, asfloat(P.v[6].w)) * saturate((now - then - 8) / 32);
}
// Sparks count .6: most of them fly around in something that gives light already, and a blaze must not light twice.
// What glows in the picture, a tile of 32 x 32 at a time: its middle, its size in the room and its colour. One picture instance is enough.
[numthreads(1, 1, 1)] void main(uint3 id : SV_DispatchThreadID)
{
    if (P.v[7].x == 3) { fade(); return; }
    gInst = 0; const int2 size = int2(P.v[1].yz); float sum = 0, left = 0; float3 middle = 0, colour = 0; float2 spot = 0; float dimSum = 0, off = 12; float3 dimMiddle = 0, dimColour = 0; float2 dimSpot = 0; const bool dark = P.v[7].x != 1 && asfloat(P.v[7].y) > 0; bool seen = false; const int next = P.v[6].y != 0 ? 1 : halo() ? 3 : 2;        // in a fight every pixel: sparks are small and move fast; halos are large and soft
    const int wide = halo() ? 64 : 32; if (halo() && any(id.xy & 1)) return;        // halos are large: fewer and larger tiles, every lamp costs
    for (int y = (int)id.y * 32; y < min((int)id.y * 32 + wide, size.y); y += next) for (int x = (int)id.x * 32; x < min((int)id.x * 32 + wide, size.x); x += next)
    {
        const uint c = vram[at32(P.v[0].z, P.v[0].x, P.v[0].y, x, y)]; const float3 k = float3(c & 255, c >> 8 & 255, c >> 16 & 255); float w = glowing(c, x, y); seen = seen || dark && outshines(k) > 0; if (w <= 0) continue;
        float z; const float3 p = place(int2(x, y), z); if (z < 1500 || p.z > 6000) continue;       // not the sky
        w *= saturate(min(min(x, size.x - 1 - x), min(y, size.y - 1 - y)) / 40.0) * (next * next / 4.0); sum += w; left += P.v[7].x == 1 ? w * 0.6 : effect(c) ? w : w * asfloat(P.v[6].z); spot += float2(x, y) * w; middle += p * w; colour += k * w;           // fades towards the edge, or it would go out at once when it leaves the picture
    }
    // Dim ones are small: every pixel, or the bars of a window would come and go. But only where the search above has met one.
    if (seen) for (int m = (int)id.y * 32; m < min((int)id.y * 32 + 32, size.y); ++m) for (int l = (int)id.x * 32; l < min((int)id.x * 32 + 32, size.x); ++l)
    {
        const uint c = vram[at32(P.v[0].z, P.v[0].x, P.v[0].y, l, m)]; const float3 k = float3(c & 255, c >> 8 & 255, c >> 16 & 255); const float w = glowing(c, l, m); float o = max(w, outshines(k)); if (o <= 0) continue;
        float z; const float3 p = place(int2(l, m), z); if (z < 1500 || p.z > 6000) continue;
        if (o > w) { const float3 up = cross(side(int2(l, m), int2(1, 0), p), side(int2(l, m), int2(0, 1), p)); o = max(w, o * saturate((0.75 - abs(up.y) / max(length(up), 1e-6)) / 0.2)); }        // light on the ground is no lamp
        o *= saturate(min(min(l, size.x - 1 - l), min(m, size.y - 1 - m)) / 40.0) / 4; dimSum += o; dimSpot += float2(l, m) * o; dimMiddle += p * o; dimColour += k * o;
    }
    if (sum < 1 && !(dark && dimSum > 0.05)) return;
    // A large lamp counts less for its size than a small one. How large it is, is asked around its middle and not in the tile alone: else it would pulse when the camera moves it from tile to tile.
    const bool own = sum >= 1; spot /= max(sum, 1); dimSpot /= max(dimSum, 0.05); float around = 0, dimAround = 0; const int apart = halo() ? 8 : 4; for (int v = -48; v <= 48; v += apart) for (int u = -48; u <= 48; u += apart)
    {
        const float soft = saturate((56 - max(abs(u), abs(v))) / 24.0); int2 at = (int2)round(spot) + int2(u, v);
        if (own && all(at >= 0) && all(at < size)) around += glowing(vram[at32(P.v[0].z, P.v[0].x, P.v[0].y, at.x, at.y)], at.x, at.y) * soft;
    }
    // The dim ones closer, every third pixel. Too small a one is a glint and no lamp; that too is asked here, or a small window would lose its light whenever the edge of a tile cuts it.
    if (dimSum > 0.05) for (int b = -48; b <= 48; b += 3) for (int a = -48; a <= 48; a += 3)
    {
        const int2 at = (int2)round(dimSpot) + int2(a, b); if (any(at < 0) || any(at >= size)) continue;
        const uint c = vram[at32(P.v[0].z, P.v[0].x, P.v[0].y, at.x, at.y)]; dimAround += max(glowing(c, at.x, at.y), outshines(float3(c & 255, c >> 8 & 255, c >> 16 & 255))) * saturate((56 - max(abs(a), abs(b))) / 24.0);
    }
    const float large = dark ? smoothstep(1.0, 8.0, dimAround * 2.25) : 0; if (!own && large <= 0) return;
    const uint list = P.v[7].x == 1 ? kSparks : 0; uint n; InterlockedAdd(temp[list], 1, n); if (n >= kLamps) return;
    float power = 0; if (own) { middle /= sum; colour /= sum * 255; const float unit = middle.z * middle.z / (asfloat(P.v[2].z) * asfloat(P.v[2].w)); power = 3 * sum * 4 * unit / (max(around * (apart * apart), sum * 4) * unit + 700) * (left / sum); }
    // The same for the dim ones, together with the bright ones in the tile. Which gives more light counts, colour by colour: so what glowed before keeps its light and nothing jumps.
    float dimPower = 0; if (dark && dimSum > 0.05)
    {
        dimMiddle /= dimSum; dimColour /= dimSum * 255; const float unit = dimMiddle.z * dimMiddle.z / (asfloat(P.v[2].z) * asfloat(P.v[2].w)); dimPower = 3 * dimSum * 4 * unit / (max(dimAround * 9, dimSum * 4) * unit + 700);
        dimPower *= 0.7 * large; if (!own) { middle = dimMiddle; colour = 0; off = 60; }       // well off the wall: a wide soft light, no hot spot that jumps when the camera moves
    }
    // An effect has no depth of its own, what was read is what lies behind it. If the game has an effect at that place of the picture and nearer to us, the light hangs there.
    if (P.v[7].z != 0 && P.v[6].y != 0 && own)
    {
        float best = 0, all = 0, z = 0; for (uint i = 0; i < P.v[7].z; ++i)
        {
            const float3 o = float3(asfloat(temp[600 + i * 4]), asfloat(temp[601 + i * 4]), asfloat(temp[602 + i * 4])); const float2 there = o.xy / o.z * float2(asfloat(P.v[2].z), asfloat(P.v[2].w)) + float2(size) * 0.5;
            const float near = saturate((110 - length(there - spot)) / 60) * saturate((middle.z + 20 - o.z) / 20); best = max(best, near); all += near * near; z += o.z * near * near;        // the mean of those nearby, or the light would jump from one to the other
        }
        const float to = lerp(middle.z, all > 0 ? z / all : middle.z, best) / middle.z; middle *= to; const float unit = middle.z * middle.z / (asfloat(P.v[2].z) * asfloat(P.v[2].w)); power = 3 * sum * 4 * unit / (max(around * (apart * apart), sum * 4) * unit + 700) * (left / sum);
    }
    if (halo())
    {
        // A lantern whose flame was found before LIGHT has its light already: only what the halo would give beyond that counts. That list was made before any light was added, so nothing swings.
        power /= 0.6; for (uint i = 0; i < min(temp[0], kLamps); ++i)
        {
            const float3 other = float3(asfloat(temp[8 + i * 8]), asfloat(temp[9 + i * 8]), asfloat(temp[10 + i * 8])); const float2 there = other.xy / max(other.z, 60) * float2(asfloat(P.v[2].z), asfloat(P.v[2].w)) + float2(size) * 0.5;
            power -= asfloat(temp[15 + i * 8]) * saturate((96 - length(there - spot)) / 48);
        }
        if (power <= 0.01) power = 0; middle *= max(1 - 60 / middle.z, 0.5);        // it has no depth of its own: it hangs a little in front of what is behind it
    }
    const uint at = list + 8 + n * 8; temp[at] = asuint(middle.x); temp[at + 1] = asuint(middle.y); temp[at + 2] = asuint(middle.z - off); colour *= colour; float3 light = colour * power; const float3 dim = dimColour * dimColour * dimPower; temp[at + 7] = asuint(power);       // what a halo found later must not give again: the dim ones do not count there, or they would take light from it
    if (dark && any(dim > light)) { light = max(light, dim); power = max(max(light.x, max(light.y, light.z)), 0.001); colour = light / power; } temp[at + 3] = asuint(power); temp[at + 4] = asuint(colour.x); temp[at + 5] = asuint(colour.y); temp[at + 6] = asuint(colour.z);
}
#endif

#if defined LIGHT || defined CALM
// LIGHT leaves its result in temp, CALM makes it even and colours the picture. Two words for every pixel: shade and sun; light of the lamps.
uint resultAt(uint2 q) { return 1024 + q.y * P.v[1].y + q.x; }
static const float kMostLight = 8;
#endif
#ifdef LIGHT
// How much of a lamp's light gets from it to p: along the way there it is asked whether something in the picture stands before it. Only what the camera sees throws a shadow; how thick
// it is nobody knows: a figure's width. The last stretch before the lamp is left out, that is the lamp's own frame.
float gets(float3 p, float3 n, float3 v, float start)
{
    const float far = length(v), from = 5, to = far - 50; if (to <= from + 4) return 1; const uint K = 20; const int2 size = int2(P.v[1].yz); float hidden = 0; p += n * 3;
    for (uint i = 0; i < K; ++i)
    {
        const float t = (i + start) / K, s = from + (to - from) * t * (0.4 + 0.6 * t); const float3 r = p + v * (s / far); if (r.z < 60) break;       // closer steps near the ground, where feet are
        const int2 at = (int2)floor(float2(r.x / r.z * asfloat(P.v[2].z) + P.v[1].y * 0.5, r.y / r.z * asfloat(P.v[2].w) + P.v[1].z * 0.5)); if (any(at < 0) || any(at >= size)) break;
        float z; const float before = r.z - place(at, z).z, least = 3 + 0.012 * r.z + 0.03 * s; hidden = max(hidden, saturate((before - least) / 6) * saturate((75 - before) / 25) * saturate((far - 50 - s) / 40));
        if (hidden > 0.99) break;
    }
    return 1 - hidden;
}
// self: how much p is a dim light itself. temp[at + 7]: what the lamp gives without the dim ones; 0 = nothing but dim ones, and those throw no shadows.
float3 fromLamps(float3 p, float3 n, float start, float self)                // faded as the game's own lamps of kind 2: half is left at r
{
    float3 sum = 0; const uint own = min(temp[0], kLamps), count = own + (P.v[7].x == 2 ? min(temp[kSparks], kLamps) : 0); const float r2 = 120 * 120;
    for (uint i = 0; i < count; ++i)
    {
        const uint at = i < own ? 8 + i * 8 : kSparks + 8 + (i - own) * 8; const float3 v = float3(asfloat(temp[at]), asfloat(temp[at + 1]), asfloat(temp[at + 2])) - p; const float d2 = dot(v, v), end = saturate(1 - d2 / (600.0 * 600.0)); if (end <= 0) continue;
        const float all = asfloat(temp[at + 3]), much = lerp(all, min(all, asfloat(temp[at + 7])), self) * max(0.0, 0.2 + 0.8 * dot(v, n) / sqrt(d2 + 100)) * r2 / (r2 + d2) * end; if (much < 0.004) continue;
        sum += float3(asfloat(temp[at + 4]), asfloat(temp[at + 5]), asfloat(temp[at + 6])) * (much * (P.v[3].w && asfloat(temp[at + 7]) > 0 ? gets(p, n, v, start) : 1));
    }
    sum *= asfloat(P.v[4].x) / asfloat(uint3(P.v[4].zw, P.v[5].x)); return sum / (1 + 0.35 * sum);      // the picture has the room's light in it already: what lamps add counts against that
}
// Sun and moon: how much of their light something within a metre keeps away from p. Same idea as gets(), but the way is short and always the same one: L, towards the light.
// Only faces that look towards the light can lose any: the others are painted dark already.
float shaded(float3 p, float3 n, float start)
{
    const float3 L = float3(asfloat(P.v[5].y), asfloat(P.v[5].z), asfloat(P.v[5].w)); const float facing = saturate(dot(n, L) * 1.6); if (facing <= 0) return 0;
    const float reach = 70, away = saturate((5000 - p.z) / 3000) * saturate((p.z - 300) / 500);        // near the camera one would see the flat faces everything is made of
    if (away <= 0) return 0; const uint K = 16; const int2 size = int2(P.v[1].yz); float hidden = 0; p += n * (1 + 0.002 * p.z);
    for (uint i = 0; i < K; ++i)
    {
        const float t = (i + start) / K, s = 2 + reach * t * (0.3 + 0.7 * t); const float3 r = p + L * s; if (r.z < 60) break;
        const int2 at = (int2)floor(float2(r.x / r.z * asfloat(P.v[2].z) + P.v[1].y * 0.5, r.y / r.z * asfloat(P.v[2].w) + P.v[1].z * 0.5)); if (any(at < 0) || any(at >= size)) break;
        float z; const float before = r.z - place(at, z).z, least = 1.5 + 0.004 * r.z + 0.04 * s; hidden = max(hidden, saturate((before - least) / (3 + 0.1 * s)) * saturate((24 - before) / 10) * saturate((reach - s) / (0.6 * reach)));
        if (hidden > 0.99) break;
    }
    return hidden * facing * away;
}
[numthreads(16, 16, 1)] void main(uint3 id : SV_DispatchThreadID)
{
    const int2 q = (int2)id.xy, size = int2(P.v[1].yz); if (any(q >= size)) return; gInst = id.z << 20; const uint result = gInst + resultAt(id.xy), all_ = P.v[1].y * P.v[1].z; temp[result] = 0; temp[result + all_] = 0;
    float z; const float3 p = place(q, z); const float fade = saturate((9000.0 - p.z) / 4000.0); if (z < 1500 || fade <= 0) return;         // sky, and what is too far away
    float3 n = normalize(cross(side(q, int2(0, 1), p), side(q, int2(1, 0), p))); if (dot(n, p) > 0) n = -n;
    const float2 scale = float2(asfloat(P.v[2].z), asfloat(P.v[2].w)) / p.z; const float R = min(asfloat(P.v[3].y), 40.0 / scale.x), close = lerp(0.3, 1.0, saturate((p.z - 120) / 500));       // close to the camera one sees the flat faces the figures are made of
    const uint N = P.v[3].z; const float2 reach = max(scale * R, 3.0);
    const float turn = frac(q.x * 0.75487766 + q.y * 0.56984029 + id.z * 0.61803399) * 6.2831853, inner = frac(q.x * 0.56984029 + q.y * 0.75487766 + id.z * 0.38196601); float sum = 0;
    for (uint i = 0; i < N; ++i)
    {
        float2 way; sincos(turn + i * 2.3999632, way.y, way.x); const int2 at = q + (int2)round(way * reach * ((i + inner) / N)); if (any(at < 0) || any(at >= size)) continue;
        float other; const float3 v = place(at, other) - p; const float d2 = dot(v, v) + 1e-4; sum += max(0.0, dot(v, n) * rsqrt(d2) - 0.12) * saturate(1 - d2 / (R * R));
    }
    const float dark = saturate(sum / max(N, 1u) * 2.6 * asfloat(P.v[3].x)) * 0.75 * fade * close; float3 more = 0; if (asfloat(P.v[4].x) > 0 && (temp[0] || P.v[7].x == 2))
    {
        // A dim window lights the wall around it, not itself: it is as bright as it was painted.
        const uint c = vram[at32(P.v[0].z, P.v[0].x, P.v[0].y, q.x, q.y)]; more = fromLamps(p, n, inner, asfloat(P.v[7].y) > 0 ? saturate(2 * outshines(float3(c & 255, c >> 8 & 255, c >> 16 & 255))) : 0) * fade;
    }
    const float sun = asfloat(P.v[6].x) > 0 ? saturate(shaded(p, n, inner) * asfloat(P.v[6].x) * fade) : 0;
    temp[result] = (uint)(dark * 65535 + 0.5) | (uint)(sun * 65535 + 0.5) << 16; const uint3 m = (uint3)(sqrt(saturate(more / kMostLight)) * float3(2047, 2047, 1023) + 0.5); temp[result + all_] = m.x | m.y << 11 | m.z << 22;
}
#endif
#if defined SOFTEN || defined CALM
static uint gN;
uint wordOf(int2 fine) { const uint2 u = (uint2)fine; return ((u.y % gN * gN + u.x % gN) << 20) + at32(P.v[0].z, P.v[0].x, P.v[0].y, u.x / gN, u.y / gN); }      // a point of the fine picture lies in one of N x N coarse ones
float3 fineAt(int2 fine)
{
    const uint2 u = (uint2)fine; const float z = (float)(vram[((u.y % gN * gN + u.x % gN) << 20) + at32(P.v[0].w, P.v[1].x, P.v[0].y, u.x / gN, u.y / gN)] & 0xFFFFFF), d = asfloat(P.v[2].y) / max(z - asfloat(P.v[2].x), 1.0);
    return float3(((fine.x + 0.5) / gN - P.v[1].y * 0.5) / asfloat(P.v[2].z), ((fine.y + 0.5) / gN - P.v[1].z * 0.5) / asfloat(P.v[2].w), 1) * d;
}
#endif
#ifdef SOFTEN
// Figures' shadows with soft edges. The game counts a figure's shadow in the top bit of the picture and then darkens all or nothing. This stands in for that last step: it darkens by how much
// of the ground around lies in the shadow. P.v[0..2] as above;  v[3]: reach in cm, the shadow's colour, its strength, where the part of the picture begins (x | y << 16)
[numthreads(16, 16, 1)] void main(uint3 id : SV_DispatchThreadID)
{
    gN = P.v[1].w >= 16 ? 4 : P.v[1].w >= 9 ? 3 : P.v[1].w >= 4 ? 2 : 1; gInst = id.z << 20;
    const int2 q = (int2)id.xy + int2(P.v[3].w & 0xFFFF, P.v[3].w >> 16), size = int2(P.v[1].yz); if (any(q >= size)) return;
    const int2 f = q * (int)gN + int2(id.z % gN, id.z / gN), end = size * (int)gN; const uint word = gInst + at32(P.v[0].z, P.v[0].x, P.v[0].y, (uint)q.x, (uint)q.y), c = vram[word];
    float z; const float3 p = place(q, z), sx = side(q, int2(1, 0), p), sy = side(q, int2(0, 1), p); const float R = asfloat(P.v[3].x);
    const float2 reach = clamp(R / max(float2(length(sx), length(sy)), 1e-3), 1.0, 14.0) * gN; bool mixed = false; const uint kAll = 56;      // in fine pixels, across and down: on the ground as wide this way as that
    uint i; for (i = 3; i < kAll && !mixed; i += 4)             // most of the picture is far from any edge
    { float2 way; sincos(i * 2.3999632, way.y, way.x); mixed = ((vram[wordOf(clamp(f + (int2)round(way * reach * sqrt((i + 0.5) / kAll)), 0, end - 1))] ^ c) >> 31) != 0; }
    float part = (float)(c >> 31);
    if (mixed)
    {
        const float3 n = normalize(cross(sy, sx)), own = fineAt(f); float sum = part, all_ = 1;
        for (i = 0; i < kAll; ++i)
        {
            float2 way; sincos(i * 2.3999632, way.y, way.x); const float r2 = (i + 0.5) / kAll; const int2 at = f + (int2)round(way * reach * sqrt(r2)); if (any(at < 0) || any(at >= end)) continue;
            const float3 v = fineAt(at) - own; if (abs(dot(v, n)) > 1.5 + 0.25 * length(v)) continue;                    // something else, not the same ground
            const float w = 1 - r2 * r2; all_ += w; sum += w * (float)(vram[wordOf(at)] >> 31);
        }
        part = sum / all_;
    }
    if (part <= 0.004) return;
    const float3 was = float3(c & 255, c >> 8 & 255, c >> 16 & 255), dark = float3(P.v[3].y & 255, P.v[3].y >> 8 & 255, P.v[3].y >> 16 & 255); const uint3 o = (uint3)clamp(was + (dark - was) * part * asfloat(P.v[3].z) + 0.5, 0.0, 255.0);
    vram[word] = (c & 0xFF000000) | o.x | o.y << 8 | o.z << 16;         // the count stays: the neighbours still read it, and the game clears it before the next figure
}
#endif

#ifdef CALM
// Every pixel of LIGHT looked in other directions than its neighbours: together they know more than each alone, and one by one they are grain. Here each takes the mean of those around it
// that lie on the same surface, across all instances. P as for LIGHT.
float3 lampsIn(uint v) { const float3 m = float3(v & 2047, v >> 11 & 2047, v >> 22) / float3(2047, 2047, 1023); return m * m * kMostLight; }
[numthreads(16, 16, 1)] void main(uint3 id : SV_DispatchThreadID)
{
    gN = P.v[1].w >= 16 ? 4 : P.v[1].w >= 9 ? 3 : P.v[1].w >= 4 ? 2 : 1; gInst = id.z << 20; const int2 q = (int2)id.xy, size = int2(P.v[1].yz); if (any(q >= size)) return;
    const int2 f = q * (int)gN + int2(id.z % gN, id.z / gN), end = size * (int)gN; const uint own = resultAt(id.xy), all_ = P.v[1].y * P.v[1].z; const bool lamps = asfloat(P.v[4].x) > 0; const float reach = 2.4 * gN; const uint kAll = 20;
    uint i, any_ = temp[gInst + own] | (lamps ? temp[gInst + own + all_] : 0);
    for (i = 4; i < kAll && !any_; i += 5) { float2 way; sincos(i * 2.3999632, way.y, way.x); const uint2 u = (uint2)clamp(f + (int2)round(way * reach * sqrt((i + 0.5) / kAll)), 0, end - 1); const uint r = ((u.y % gN * gN + u.x % gN) << 20) + resultAt(u / gN); any_ = temp[r] | (lamps ? temp[r + all_] : 0); }
    if (!any_) return;
    float z; const float3 p = place(q, z); if (z < 1500) return; const float3 n = normalize(cross(side(q, int2(0, 1), p), side(q, int2(1, 0), p))); const float slack = 1 + 0.0012 * p.z; const float3 own3 = fineAt(f);
    float2 shade = float2(temp[gInst + own] & 65535, temp[gInst + own] >> 16); float3 more = lamps ? lampsIn(temp[gInst + own + all_]) : 0; float sum = 1;
    for (i = 0; i < kAll; ++i)
    {
        float2 way; sincos(i * 2.3999632, way.y, way.x); const int2 at = f + (int2)round(way * reach * sqrt((i + 0.5) / kAll)); if (any(at < 0) || any(at >= end)) continue;
        const float3 v = fineAt(at) - own3; if (abs(dot(v, n)) > slack + 0.2 * length(v)) continue;             // another surface
        const uint2 u = (uint2)at; const uint r = ((u.y % gN * gN + u.x % gN) << 20) + resultAt(u / gN), t = temp[r]; shade += float2(t & 65535, t >> 16); if (lamps) more += lampsIn(temp[r + all_]); sum += 1;
    }
    shade /= sum * 65535; more /= sum;
    const uint word = gInst + at32(P.v[0].z, P.v[0].x, P.v[0].y, id.x, id.y), c = vram[word]; const float3 was = float3(c & 255, c >> 8 & 255, c >> 16 & 255);
    const float light = saturate((max(was.x, max(was.y, was.z)) - 36) / 28);          // the empty dark around a room is made of walls too: no creases in it
    const float3 plain = was * (1 - shade.x * light * float3(1.0, 1.05, 0.92)) * (1 - shade.y * light * float3(1.0, 0.95, 0.8)); float3 k = plain * (1 + more * (1 - glows(was)) * light);        // shade is a little cooler than black
    if (P.v[6].y != 0)          // someone wrapped in his own fire is bright already, and the game lays its glow over him later: near white the light gives less and less, so armour and faces keep their colours
    {
        const float top = max(k.x, max(k.y, k.z)), knee = max(150.0, max(plain.x, max(plain.y, plain.z))), room = max(225 - knee, 1.0);
        if (top > knee) k = max(plain, k * ((knee + room * (1 - exp((knee - top) / room))) / top));
    }
    const uint3 o = (uint3)min(k + 0.5, 255.0); vram[word] = (c & 0xFF000000) | o.x | o.y << 8 | o.z << 16;
}
#endif

#ifdef SHOW
// N x N pictures, interleaved: P.v[0]: slot, w, h, N
[numthreads(16, 16, 1)] void main(uint3 id : SV_DispatchThreadID)
{
    const uint N = P.v[0].w, w = P.v[0].y * N; if (id.x >= w || id.y >= P.v[0].z * N) return;
    shown[id.y * w + id.x] = kept[(P.v[0].x * N * N + id.y % N * N + id.x % N << 19) + ((id.y / N) << 10) + id.x / N];
}
#endif

#ifdef LOOK
// The finished picture, as large as the window: P.v[0]: its size, the window's size;  v[1]: where in the window it goes (x, y, w, h);  v[2]: look, N, flags (1 HDR10, 2 blue first), words a line
// v[3]: brightness of white in nits, how much brighter the screen can get (times white);  v[4]: what lies over it (x, y, w, h);  v[5].x: its first word in up (premultiplied, red first)
// Looks: 0 only the size; 1 aperture grille, 2 slot mask, 3 shadow mask. The idea of the looks, a tube's mask and beams drawn in single pixels of a screen bright enough to pay for
// the light they take, is from "Sony Megatron Colour Video Monitor" by MajorPainTheCactus. The code and the numbers here are our own.
float3 at(int x, int y)
{ const uint c = shown[clamp(y, 0, (int)P.v[0].y - 1) * P.v[0].x + clamp(x, 0, (int)P.v[0].x - 1)]; return float3(c & 255, c >> 8 & 255, c >> 16 & 255) / 255.0; }
float3 light(float3 c) { return pow(c, 2.2); }
float3 across(float x, float wide, int y, bool linear_)         // a stretch of one row
{
    const int n = clamp((int)ceil(wide), 1, 4); float3 sum = 0;
    for (int i = 0; i < n; ++i)
    { const float u = x + ((i + 0.5) / n - 0.5) * wide - 0.5; const int k = (int)floor(u); const float3 a = at(k, y), b = at(k + 1, y); sum += linear_ ? lerp(light(a), light(b), u - k) : lerp(a, b, u - k); }
    return sum / n;
}
float3 below(float3 x) { return 1.0 / (1.0 + exp(-1.702 * x)); }          // the part of a beam (a bell curve) that lies below x
// How much of the stretch a .. b lies in the stretch from .. from + size that comes back every period
float within(float a, float b, float from, float size, float period)
{ const float2 e = float2(a, b) - from, k = floor(e / period), f = k * size + min(e - k * period, size); return (f.y - f.x) / (b - a); }
[numthreads(16, 16, 1)] void main(uint3 id : SV_DispatchThreadID)
{
    const uint W = P.v[0].z, H = P.v[0].w; if (id.x >= W || id.y >= H) return;
    const int2 q = (int2)id.xy - (int2)P.v[1].xy, size = (int2)P.v[1].zw; const uint look = P.v[2].x, N = P.v[2].y, flags = P.v[2].z; const float white = asfloat(P.v[3].x), room = asfloat(P.v[3].y);
    float3 o = 0;                                               // light, 1 = white
    if (all(q >= 0) && all(q < size))
    {
        const float x = (q.x + 0.5) * P.v[0].x / size.x, wide = (float)P.v[0].x / size.x, y = (q.y + 0.5) * P.v[0].y / size.y; const float lines = (float)P.v[0].y / N, each = lines / size.y;       // each: lines of the television in one pixel
        if (look == 0 || each > 0.6)                            // too small for lines
        { const int k = (int)floor(y - 0.5); o = light(lerp(across(x, wide, k, false), across(x, wide, k + 1, false), y - 0.5 - k)); }
        else
        {
            const float a = q.y * each, b = a + each; const int mid = (int)floor((a + b) * 0.5);
            for (int l = mid - 1; l <= mid + 1; ++l)
            {
                if (l < 0 || l >= (int)lines) continue;
                float3 v = 0; for (uint k = 0; k < N; ++k) v += across(x, wide, l * N + k, true); v /= N;
                const float3 s = lerp(0.23, 0.38, sqrt(v)); o += v * (below((b - l - 0.5) / s) - below((a - l - 0.5) / s)) / each;     // the whole light of the line, however wide the beam
            }
        }
        if (look != 0)
        {
            // Mask pixels are screen pixels, a group of red, green and blue about 480 to the picture's height; never less than three pixels.
            float group = max(3.0, floor(H / 480.0 + 0.5)), cover = 1.0 / 3.0; float3 m; float at0 = id.x, high = 1;
            if (look == 2) { const float cell = group * 2; high = within(id.y, id.y + 1.0, ((uint)(id.x / group) & 1) != 0 ? cell * 0.5 : 0, cell - 1, cell); cover *= (cell - 1) / cell; }
            if (look == 3) { group = max(4.0, 2 * floor(H / 720.0 + 0.5)); const uint row = max(2u, (uint)(group * 0.5)); if ((id.y / row & 1) != 0) at0 += group * 0.5; }
            for (uint i = 0; i < 3; ++i) m[i] = within(at0, at0 + 1, i * group / 3, group / 3, group) * high;
            const float3 lit = min(o / cover, room), rest = max(0, o - lit * cover) / (1 - cover); o = rest + (lit - rest) * m;      // what the lit part cannot give comes from the dark part: as bright as without a mask
        }
    }
    const int2 r = (int2)id.xy - (int2)P.v[4].xy;
    if (all(r >= 0) && all(r < (int2)P.v[4].zw))
    { const uint c = up[P.v[5].x + r.y * P.v[4].z + r.x]; const float a = (c >> 24) / 255.0; if (a > 0) o = o * (1 - a) + light(min(1, float3(c & 255, c >> 8 & 255, c >> 16 & 255) / 255.0 / a)) * a; }
    uint w;
    if ((flags & 1) != 0)                                       // SMPTE ST 2084 in BT.2020
    {
        const float3 n = saturate(mul(float3x3(0.6274, 0.3293, 0.0433, 0.0691, 0.9195, 0.0114, 0.0164, 0.0880, 0.8956), o) * white / 10000.0), k = pow(n, 0.1593017578125);
        const uint3 e = (uint3)(pow((0.8359375 + 18.8515625 * k) / (1 + 18.6875 * k), 78.84375) * 1023 + 0.5); w = e.x | e.y << 10 | e.z << 20 | 3u << 30;
    }
    else { const uint3 e = (uint3)(pow(saturate(o), 1 / 2.2) * 255 + 0.5); w = ((flags & 2) != 0 ? e.z | e.y << 8 | e.x << 16 : e.x | e.y << 8 | e.z << 16) | 0xFF000000; }
    inWindow[id.y * P.v[2].w + id.x] = w;
}
#endif
