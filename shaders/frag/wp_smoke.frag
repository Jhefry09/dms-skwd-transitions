// ===== wp_smoke.frag =====
// Ported from skwd-paper standard transitions by liixini (MIT License)
#version 450

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(binding = 1) uniform sampler2D source1;
layout(binding = 2) uniform sampler2D source2;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float progress;
    float screenWidth;
    float screenHeight;
    float useFastMode;
    vec4 tintColor;
} ubuf;
float hash(vec2 p) {
    return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}
float noise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
               mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p, int octaves) {
    float v = 0.0;
    float amp = 0.5;
    for (int i = 0; i < 6; i++) {
        if (i >= octaves) break;
        v += amp * noise(p);
        p *= 2.0;
        amp *= 0.5;
    }
    return v;
}
float warpedFbm(vec2 p, float t, int octaves, out vec2 warp_r) {
    vec2 q = vec2(fbm(p, octaves), fbm(p + vec2(5.2, 1.3), octaves));
    warp_r = vec2(fbm(p + 6.0 * q + vec2(1.7, 9.2) + 0.25 * t, octaves),
                  fbm(p + 6.0 * q + vec2(8.3, 2.8) + 0.22 * t, octaves));
    return fbm(p + 5.0 * warp_r, octaves);
}
void main() {
    float p = clamp(ubuf.progress, 0.0, 1.0);
    vec2 uv = qt_TexCoord0;
    int octaves = ubuf.useFastMode > 0.5 ? 4 : 6;
    float t = p * 12.0;
    vec2 warp_r = vec2(0.5);
    float fluid = warpedFbm(uv * 2.0, t, octaves, warp_r);
    vec2 center = uv - 0.5;
    float dist = length(center * vec2(1.0, 0.7));
    float visibility = (1.0 - dist) * 1.2 + fluid * 0.7;
    float reveal_progress = p * 2.5 - 0.4;
    float reveal_mask = smoothstep(visibility - 0.4, visibility + 0.4, reveal_progress);
    float distort_strength = sin(p * 3.14159) * 0.35;
    vec2 warped_uv = clamp(uv + (warp_r - 0.5) * distort_strength, vec2(0.0), vec2(1.0));
    vec4 a = texture(source1, warped_uv);
    vec4 b = texture(source2, warped_uv);
    fragColor = mix(a, b, reveal_mask) * ubuf.qt_Opacity;
}
