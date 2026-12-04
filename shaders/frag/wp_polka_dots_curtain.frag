// ===== wp_polka_dots_curtain.frag =====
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
const float dots = 20.0;
const vec2 center = vec2(0.0, 0.0);
void main() {
    vec2 uv = qt_TexCoord0;
    float prog = clamp(ubuf.progress, 0.0, 1.0);
    if (prog >= 1.0) {
        fragColor = texture(source2, uv) * ubuf.qt_Opacity;
        return;
    }
    bool nextImage = distance(fract(uv * dots), vec2(0.5, 0.5)) < (prog / max(distance(uv, center), 0.0001));
    fragColor = (nextImage ? texture(source2, uv) : texture(source1, uv)) * ubuf.qt_Opacity;
}
