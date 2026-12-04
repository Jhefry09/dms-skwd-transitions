// ===== wp_directional.frag =====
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
const vec2 direction = vec2(0.0, 1.0);
void main() {
    vec2 uv = qt_TexCoord0;
    vec2 p = uv + clamp(ubuf.progress, 0.0, 1.0) * sign(direction);
    vec2 f = fract(p);
    float mask = step(0.0, p.y) * step(p.y, 1.0) * step(0.0, p.x) * step(p.x, 1.0);
    fragColor = mix(texture(source2, f), texture(source1, f), mask) * ubuf.qt_Opacity;
}
