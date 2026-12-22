// The look, shared by fractal.frag and preview.frag. c0 to c4 are the colours.

// Mostly dark, so that it stays a background, and mostly the main colour: the
// other two are only accents
vec3 gradient(float t) {
    t = fract(t) * 6.0;
    vec3 c = mix(c0.rgb, c2.rgb * 0.45, smoothstep(0.2, 1.6, t));
    c = mix(c, c2.rgb * 0.95, smoothstep(1.4, 2.8, t));
    c = mix(c, mix(c2.rgb, c3.rgb, 0.5) * 0.8, smoothstep(2.8, 3.6, t));
    c = mix(c, mix(c2.rgb, c1.rgb, 0.5) * 0.4, smoothstep(3.6, 4.7, t));
    return mix(c, c0.rgb, smoothstep(4.4, 5.7, t));
}

// Colour of a point that leaves after n rounds. `rise` is the way it gets closer
// to the set, `far` how far that is: 2^far pixels.
vec3 paint(float n, vec2 rise, float far) {
    vec3 c = gradient(max(0.24 * log2(max(n, 1.0)) - 0.42, 0.0) + n * 0.004);
    // light from the top left
    float light = 0.78 + 0.34 * dot(normalize(rise), vec2(-0.6, -0.8));
    c *= light;
    // threads thinner than a pixel melt into a mist, their edge glows
    c = mix(c, mix(c1.rgb, c2.rgb, 0.6) * 0.6 * light, 0.8 * smoothstep(1.0, -3.0, far));
    float edge = far - 1.0;
    return mix(c, mix(c2.rgb, c4.rgb, 0.5), 0.6 * exp(-edge * edge * 0.4));
}
