// ===== wp_parametric_glitch.frag =====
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
const float ampx = 1.0;
const float ampy = 1.0;
void main() {
    vec2 uv = qt_TexCoord0;
    float prog = clamp(ubuf.progress, 0.0, 1.0);
    vec4 from = texture(source1, uv);
    vec4 to = texture(source2, uv);
    float sphere = from.r * from.r + from.g * from.g + from.b * from.b - 1.0;
    float spiralX = cos(sphere - uv.x / (prog + 0.01));
    float spiralY = sin(sphere - uv.y / (prog + 0.01));
    vec2 st = vec2(fract(ampx * uv.x * spiralX), fract(ampy * uv.y * spiralY));
    vec2 diff = uv - st;
    from = texture(source1, clamp(uv + prog * diff, vec2(0.0), vec2(1.0)));
    fragColor = mix(from, to, prog) * ubuf.qt_Opacity;
}
