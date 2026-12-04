// ===== wp_directional_scaled.frag =====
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
const float PI = 3.141592653589793;
const vec2 direction = vec2(0.0, 1.0);
const float scale = 0.7;
float parabola(float x) {
    return sin(x * PI);
}
void main() {
    vec2 uv = qt_TexCoord0;
    float prog = clamp(ubuf.progress, 0.0, 1.0);
    float easedProgress = pow(sin(prog * PI * 0.5), 3.0);
    vec2 p = uv + easedProgress * sign(direction);
    vec2 f = fract(p);
    float s = 1.0 - (1.0 - (1.0 / scale)) * parabola(prog);
    f = (f - 0.5) * s + 0.5;
    float mixer = step(0.0, p.y) * step(p.y, 1.0) * step(0.0, p.x) * step(p.x, 1.0);
    vec2 fc = clamp(f, vec2(0.0), vec2(1.0));
    vec4 col = mix(texture(source2, fc), texture(source1, fc), mixer);
    float border = step(0.0, f.x) * step(0.0, 1.0 - f.x) * step(0.0, f.y) * step(0.0, 1.0 - f.y);
    fragColor = vec4(col.rgb * border, 1.0) * ubuf.qt_Opacity;
}
