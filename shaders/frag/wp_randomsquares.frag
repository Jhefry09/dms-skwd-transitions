// ===== wp_randomsquares.frag =====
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
const vec2 gridSize = vec2(10.0, 10.0);
const float smoothness = 0.5;
float rand(vec2 co) {
    return fract(sin(dot(co.xy, vec2(12.9898, 78.233))) * 43758.5453);
}
void main() {
    vec2 p = qt_TexCoord0;
    float prog = clamp(ubuf.progress, 0.0, 1.0);
    float r = rand(floor(gridSize * p));
    float m = smoothstep(0.0, -smoothness, r - (prog * (1.0 + smoothness)));
    fragColor = mix(texture(source1, p), texture(source2, p), m) * ubuf.qt_Opacity;
}
