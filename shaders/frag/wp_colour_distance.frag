// ===== wp_colour_distance.frag =====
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
const float power = 5.0;
void main() {
    vec2 p = qt_TexCoord0;
    float prog = clamp(ubuf.progress, 0.0, 1.0);
    vec4 fTex = texture(source1, p);
    vec4 tTex = texture(source2, p);
    float m = step(distance(fTex, tTex), prog);
    fragColor = mix(mix(fTex, tTex, m), tTex, pow(prog, power)) * ubuf.qt_Opacity;
}
