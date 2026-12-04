// ===== wp_fadecolor.frag =====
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
const float colorPhase = 0.4;
void main() {
    vec2 uv = qt_TexCoord0;
    float prog = clamp(ubuf.progress, 0.0, 1.0);
    vec4 fadeCol = vec4(ubuf.tintColor.rgb, 1.0);
    fragColor = mix(
        mix(fadeCol, texture(source1, uv), smoothstep(1.0 - colorPhase, 0.0, prog)),
        mix(fadeCol, texture(source2, uv), smoothstep(colorPhase, 1.0, prog)),
        prog
    ) * ubuf.qt_Opacity;
}
