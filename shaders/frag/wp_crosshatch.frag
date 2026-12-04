// ===== wp_crosshatch.frag =====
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
const vec2 center = vec2(0.5);
const float threshold = 3.0;
const float fadeEdge = 0.1;
float rand(vec2 co) {
    return fract(sin(dot(co.xy, vec2(12.9898, 78.233))) * 43758.5453);
}
void main() {
    vec2 p = qt_TexCoord0;
    float prog = clamp(ubuf.progress, 0.0, 1.0);
    float dist = distance(center, p) / threshold;
    float r = prog - min(rand(vec2(p.y, 0.0)), rand(vec2(0.0, p.x)));
    float hatch = mix(0.0, mix(step(dist, r), 1.0, smoothstep(1.0 - fadeEdge, 1.0, prog)), smoothstep(0.0, fadeEdge, prog));
    fragColor = mix(texture(source1, p), texture(source2, p), hatch) * ubuf.qt_Opacity;
}
