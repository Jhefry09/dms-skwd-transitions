// ===== wp_iris.frag =====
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
    float aspect = ubuf.screenWidth / max(ubuf.screenHeight, 1.0);
    vec2 c = uv - vec2(0.5);
    c.x *= aspect;
    float d = length(c);
    float maxR = length(vec2(0.5 * aspect, 0.5)) + 0.06;
    float r = p * maxR;
    float feather = 0.05;
    float t = smoothstep(r + feather, r - feather, d);
    float edge = exp(-abs(d - r) * 100.0);
    vec3 chrom = vec3(
        texture(source2, clamp(uv + vec2(0.012, 0.0) * edge, vec2(0.0), vec2(1.0))).r,
        texture(source2, uv).g,
        texture(source2, clamp(uv - vec2(0.012, 0.0) * edge, vec2(0.0), vec2(1.0))).b
    );
    vec4 a = texture(source1, uv);
    fragColor = mix(a, vec4(chrom, 1.0), t) * ubuf.qt_Opacity;
}
