// ===== wp_morph.frag =====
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
const float strength_v = 0.15;
void main() {
    vec2 uv = qt_TexCoord0;
    float p = clamp(ubuf.progress, 0.0, 1.0);
    vec4 ca = texture(source1, uv);
    vec4 cb = texture(source2, uv);
    vec2 oa = (((ca.rg + ca.b) * 0.5) * 2.0 - 1.0);
    vec2 ob = (((cb.rg + cb.b) * 0.5) * 2.0 - 1.0);
    vec2 oc = mix(oa, ob, 0.5) * strength_v;
    float w0 = p;
    float w1 = 1.0 - w0;
    fragColor = mix(
        texture(source1, clamp(uv + oc * w0, vec2(0.0), vec2(1.0))),
        texture(source2, clamp(uv - oc * w1, vec2(0.0), vec2(1.0))),
        p
    ) * ubuf.qt_Opacity;
}
