#version 440
#extension GL_GOOGLE_include_directive : enable
// One tile of the fractal, at any depth. Built once for each kind of formula:
// POWER of z, and JULIA for a Julia set, see shaders.sh.
//
// Ordinary graphics numbers stop at about 2^20 of zoom. Here a pixel is only a
// difference from a reference point whose orbit orbit.py worked out exactly
// ("perturbation"), and those differences carry their own power of two.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float pixel;       // one pixel, in view heights
    vec2 origin;       // top left corner, in view heights from the reference
    vec2 span;         // size of the tile
    vec2 slope;        // difference after `skip` iterations = slope * 2^slopeE * start
    float heightM;     // height of the view = heightM * 2^heightE
    int heightE;
    int slopeE;
    int skip;
    int size;          // points in the orbit
    int total;         // and with the second one of a Julia set
    int limit;
    int samples;       // per pixel, squared
    vec4 c0;           // deep background
    vec4 c1;
    vec4 c2;
    vec4 c3;
    vec4 c4;           // highlights
};
layout(binding = 1) uniform sampler2D orbit;

#ifndef POWER
#define POWER 2
#endif

const int WIDTH = 1023; // of the orbit picture, as in orbit.py
const float ESCAPE = 1.0e4;

float pow2(int e) {
    return e < -126 ? 0.0 : uintBitsToFloat(uint(min(e, 127) + 127) << 23);
}
vec2 mul(vec2 a, vec2 b) { return vec2(a.x * b.x - a.y * b.y, a.x * b.y + a.y * b.x); }
vec2 sqr(vec2 a) { return vec2((a.x - a.y) * (a.x + a.y), 2.0 * a.x * a.y); }
float big(vec2 a) { return max(abs(a.x), abs(a.y)); }

float bytes(int i) {
    vec3 b = floor(texelFetch(orbit, ivec2(i % WIDTH, i / WIDTH), 0).rgb * 255.0 + 0.5);
    return dot(b, vec3(65536.0, 256.0, 1.0));
}
// Point n of the reference orbit, Z * 2^e
void point(int n, out vec2 Z, out int e) {
    Z = (vec2(bytes(n * 3), bytes(n * 3 + 1)) - 8388608.0) / 8388607.0;
    e = int(bytes(n * 3 + 2)) - 32768;
}

// (Z + w)^POWER - Z^POWER = w * rest(Z, w)
vec2 rest(vec2 Z, vec2 w) {
#if POWER == 5
    vec2 w2 = sqr(w);
    return mul(Z, mul(Z, mul(Z, 5.0 * Z + 10.0 * w) + 10.0 * w2) + 5.0 * mul(w, w2)) + sqr(w2);
#elif POWER == 3
    return 3.0 * mul(Z, Z + w) + sqr(w);
#else
    return 2.0 * Z + w;
#endif
}
// Slope of z^POWER
vec2 steep(vec2 z) {
#if POWER == 5
    return 5.0 * sqr(sqr(z));
#elif POWER == 3
    return 3.0 * sqr(z);
#else
    return 2.0 * z;
#endif
}
#include "colours.glsl"

// Colour at a point, and how far the set is (2^far pixels)
vec3 shade(vec2 at, out float far) {
    vec2 d = at * heightM;                         // * 2^heightE
    // difference from the reference orbit: w * 2^e
    vec2 w = mul(slope, d);
    int e = slopeE + heightE;
    // how fast this pixel moves apart from its neighbours: D * 2^De
    vec2 D = slope * heightM;
    int De = e;

    float S = pow2(e);
#ifdef JULIA // every pixel has the same constant
    const float dS = 0.0, one = 0.0;
    #define RESCALE S = pow2(e)
    #define RESLOPE
#else
    float dS = pow2(heightE - e), one = heightM * pow2(heightE - De);
    #define RESCALE S = pow2(e); dS = pow2(heightE - e)
    #define RESLOPE one = heightM * pow2(heightE - De)
#endif
    int m = skip;
    vec2 Z;
    int Ze;
    point(m, Z, Ze);
    vec2 z = Z * pow2(Ze) + S * w;                 // the pixel itself: z * 2^ze
    int ze = 0;

    // To see early that a pixel never leaves: its orbit comes back to where it
    // was at `mark`, and pulls its surroundings closer each time round.
    vec2 mark = vec2(0.0);
    float pull = 1.0;
    int rounds = 0;
    int next = skip + 8;

    for (int i = skip; i < limit; i++) {
        D = mul(steep(z), D);
        if (ze != 0) {
            De += (POWER - 1) * ze;
            RESLOPE;
        }
        D.x += one;

        if (Ze > -60) {
            Z *= pow2(Ze);
            w = mul(w, rest(Z, S * w)) + dS * d;
        } else { // passing very close to 0: too small for plain numbers
            int k = max(Ze, e);
            Z *= pow2(Ze - k);
            w *= pow2(e - k);
            w = mul(w, rest(Z, w));
            e = k * POWER;
#ifndef JULIA
            k = max(e, heightE);
            w = w * pow2(e - k) + d * pow2(heightE - k);
            e = k;
#endif
            RESCALE;
        }
        m++;
        point(m, Z, Ze);

        ze = 0;
        bool restart = m == size - 1 || m == total - 1;
        if (Ze > -60) {
            z = Z * pow2(Ze) + S * w;
            restart = restart || big(z) < S * big(w);
        } else {
            ze = max(Ze, e);
            z = Z * pow2(Ze - ze) + w * pow2(e - ze);
            restart = restart || big(z) < big(w) * pow2(e - ze);
            if (ze > -60) { // the reference is at 0, the pixel is not
                z *= pow2(ze);
                ze = 0;
            }
        }
        if (ze == 0 && dot(z, z) > ESCAPE) {
            float r = length(z);
            float n = float(i) + 2.0 - log(log(r) / log(100.0) * 2.0) / log(float(POWER));
            // which way it gets closer to the set, and how fast (the square of
            // its length has to fit in a plain number too)
            float s = max(big(D), 1e-30);
            vec2 rise = mul(z / r, vec2(D.x, -D.y) / s);
            // distance to the set, in pixels (as a power of two)
            far = log2(2.0 * r * log(r) / max(length(rise), 1e-30) / pixel) - log2(s) - float(De);
            return paint(n, rise, far);
        }
        if (ze == 0) {
            vec2 g = steep(z);
            pull *= dot(g, g);
            bool back = pull < 0.1 && big(z - mark) < 1.0e-5 * big(mark);
            if (back && ++rounds == 3)
                break;
            if (back || i >= next) {
                mark = z;
                pull = 1.0;
            }
            if (i >= next) {
                rounds = 0;
                next = i + i / 2;
            }
        } else {
            mark = vec2(0.0);
        }

        if (restart) { // closer to the start of the orbit than to this point
            w = z;
            e = ze;
#ifdef JULIA
            m = size;
#else
            m = 0;
#endif
            Z = vec2(0.0);
            Ze = -9000;
            RESCALE;
        }

        float a = big(w);
        if (a > 1.0e6 || (a < 1.0e-6 && a > 0.0)) {
            int s = int(floor(log2(a)));
            w *= pow2(-s);
            e += s;
            RESCALE;
        }
        a = big(D);
        if (a > 1.0e6 || (a < 1.0e-9 && a > 0.0)) {
            int s = int(floor(log2(a)));
            D *= pow2(-s);
            De += s;
            RESLOPE;
        }
    }
    far = 100.0;
    return c0.rgb * 0.6;
}

void main() {
    vec2 at = origin + qt_TexCoord0 * span;
    float far;
    vec3 c = shade(at, far);
    // smooth the edges; the rest looks the same with one sample
    if (samples > 1 && far < 2.0) {
        float ignored;
        for (int y = 0; y < samples; y++)
            for (int x = 0; x < samples; x++)
                c += shade(at + ((vec2(x, y) + 0.5) / float(samples) - 0.5) * pixel, ignored);
        c /= float(samples * samples + 1);
    }
    fragColor = vec4(c, 1.0) * qt_Opacity;
}
