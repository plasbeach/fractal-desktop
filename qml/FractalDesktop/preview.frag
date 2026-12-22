#version 440
#extension GL_GOOGLE_include_directive : enable
// A whole fractal at once, for Preview.qml. Plain numbers are enough up there.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float pixel; // one pixel, in the units of the fractal
    vec2 centre;
    vec2 span;
    vec2 seed;   // the constant of a Julia set
    int julia;
    int power;
    vec4 c0;
    vec4 c1;
    vec4 c2;
    vec4 c3;
    vec4 c4;
};

#include "colours.glsl"

vec2 mul(vec2 a, vec2 b) { return vec2(a.x * b.x - a.y * b.y, a.x * b.y + a.y * b.x); }

vec3 shade(vec2 at) {
    vec2 z = at, D = vec2(1.0, 0.0), c = julia != 0 ? seed : at;
    for (int i = 1; i < 600; i++) {
        vec2 up = z;
        for (int k = 2; k < power; k++)
            up = mul(up, z);
        D = float(power) * mul(up, D) + vec2(1.0 - float(julia), 0.0);
        z = mul(up, z) + c;
        float r = length(z);
        if (r > 100.0) {
            float s = max(max(abs(D.x), abs(D.y)), 1e-30);
            vec2 rise = mul(z / r, vec2(D.x, -D.y) / s);
            float n = float(i) + 2.0 - log(log(r) / log(100.0) * 2.0) / log(float(power));
            return paint(n, rise, log2(2.0 * r * log(r) / length(rise) / pixel) - log2(s));
        }
    }
    return c0.rgb * 0.6;
}

void main() {
    vec2 at = centre + (qt_TexCoord0 - 0.5) * span;
    vec3 c = vec3(0.0);
    for (int i = 0; i < 9; i++)
        c += shade(at + (vec2(i % 3, i / 3) - 1.0) / 3.0 * pixel);
    fragColor = vec4(c / 9.0, 1.0) * qt_Opacity;
}
