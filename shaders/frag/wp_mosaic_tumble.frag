// ===== wp_mosaic_tumble.frag =====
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
const float PI = 3.14159265358979323;
const int endx = 2;
const int endy = -1;
float Rand(vec2 v) { return fract(sin(dot(v.xy, vec2(12.9898, 78.233))) * 43758.5453); }
vec2 Rotate(vec2 v, float a) {
    mat2 rm = mat2(cos(a), -sin(a), sin(a), cos(a));
    return rm * v;
}
float CosInterpolation(float x) { return -cos(x * PI) * 0.5 + 0.5; }
void main() {
    float prog = clamp(ubuf.progress, 0.0, 1.0);
    vec2 p = qt_TexCoord0 - 0.5;
    vec2 rp = p;
    float rpr = (prog * 2.0 - 1.0);
    float z = -(rpr * rpr * 2.0) + 3.0;
    float az = abs(z);
    rp *= az;
    float ci = CosInterpolation(prog);
    rp += mix(vec2(0.5, 0.5), vec2(float(endx) + 0.5, float(endy) + 0.5), ci * ci);
    vec2 mrp = fract(rp);
    vec2 tile = floor(rp);
    int cx = int(tile.x);
    int cy = int(tile.y);
    if (cx == endx && cy == endy) {
        fragColor = texture(source2, mrp) * ubuf.qt_Opacity;
    } else if (cx == 0 && cy == 0) {
        fragColor = texture(source1, mrp) * ubuf.qt_Opacity;
    } else {
        float r = Rand(tile);
        float ang = floor(r * 4.0) * 0.5 * PI;
        vec2 rotated = clamp(vec2(0.5) + Rotate(mrp - vec2(0.5), ang), vec2(0.0), vec2(1.0));
        fragColor = (r > 0.5 ? texture(source2, rotated) : texture(source1, rotated)) * ubuf.qt_Opacity;
    }
}
