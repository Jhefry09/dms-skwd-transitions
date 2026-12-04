// ===== wp_pixelate.frag =====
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
    float p = clamp(ubuf.progress, 0.0, 1.0);
    float bump = 1.0 - abs(p - 0.5) * 2.0;
    float blocks = mix(800.0, 12.0, bump);
    vec2 q = clamp(floor(uv * blocks) / blocks + 0.5 / blocks, vec2(0.0), vec2(1.0));
    vec4 a = texture(source1, q);
    vec4 b = texture(source2, q);
    fragColor = mix(a, b, smoothstep(0.0, 1.0, p)) * ubuf.qt_Opacity;
}
