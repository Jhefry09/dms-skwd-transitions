// ===== wp_circle_crop.frag =====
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
    vec2 p = qt_TexCoord0;
    float prog = clamp(ubuf.progress, 0.0, 1.0);
    float aspect = ubuf.screenWidth / max(ubuf.screenHeight, 1.0);
    vec2 ratio2 = vec2(1.0, 1.0 / aspect);
    float s = pow(2.0 * abs(prog - 0.5), 3.0);
    float dist = length((p - 0.5) * ratio2);
    vec4 img = prog < 0.5 ? texture(source1, p) : texture(source2, p);
    vec4 bgcolor = vec4(ubuf.tintColor.rgb, 1.0);
    fragColor = mix(img, bgcolor, step(s, dist)) * ubuf.qt_Opacity;
}
