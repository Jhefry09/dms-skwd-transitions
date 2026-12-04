// ===== wp_perlin.frag =====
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
const float scale = 4.0;
const float smoothness = 0.01;
const float seed = 12.9898;
float random(vec2 co) {
    float dt = dot(co.xy, vec2(seed, 78.233));
    float sn = mod(dt, 3.14);
    return fract(sin(sn) * 43758.5453);
}
float noise(vec2 st) {
    vec2 i = floor(st);
    vec2 f = fract(st);
    float a = random(i);
    float b = random(i + vec2(1.0, 0.0));
    float c = random(i + vec2(0.0, 1.0));
    float d = random(i + vec2(1.0, 1.0));
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(a, b, u.x) + (c - a) * u.y * (1.0 - u.x) + (d - b) * u.x * u.y;
}
void main() {
    vec2 uv = qt_TexCoord0;
    float prog = clamp(ubuf.progress, 0.0, 1.0);
    vec4 from = texture(source1, uv);
    vec4 to = texture(source2, uv);
    float n = noise(uv * scale);
    float p = mix(-smoothness, 1.0 + smoothness, prog);
    float q = smoothstep(p - smoothness, p + smoothness, n);
    fragColor = mix(from, to, 1.0 - q) * ubuf.qt_Opacity;
}
