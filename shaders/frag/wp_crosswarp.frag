// ===== wp_crosswarp.frag =====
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
void main() {
    vec2 uv = qt_TexCoord0;
    float x = smoothstep(0.0, 1.0, (clamp(ubuf.progress, 0.0, 1.0) * 2.0 + uv.x - 1.0));
    vec2 uv1 = clamp((uv - 0.5) * (1.0 - x) + 0.5, vec2(0.0), vec2(1.0));
    vec2 uv2 = clamp((uv - 0.5) * x + 0.5, vec2(0.0), vec2(1.0));
    fragColor = mix(texture(source1, uv1), texture(source2, uv2), x) * ubuf.qt_Opacity;
}
