// ===== wp_chromatic_bloom.frag =====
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
    float intensity = sin(p * 3.14159);
    vec2 c = uv - vec2(0.5);
    vec2 dir = c * intensity * 0.15;
    vec3 oldc = vec3(
        texture(source1, clamp(uv + dir, vec2(0.0), vec2(1.0))).r,
        texture(source1, uv).g,
        texture(source1, clamp(uv - dir, vec2(0.0), vec2(1.0))).b
    );
    vec3 newc = vec3(
        texture(source2, clamp(uv + dir, vec2(0.0), vec2(1.0))).r,
        texture(source2, uv).g,
        texture(source2, clamp(uv - dir, vec2(0.0), vec2(1.0))).b
    );
    vec3 mixed = mix(oldc, newc, smoothstep(0.4, 0.6, p));
    vec3 bloom = vec3(0.0);
    for (int i = 1; i <= 4; i++) {
        float r = float(i) * 0.01 * intensity;
        bloom += texture(source2, clamp(uv + vec2(r, 0.0), vec2(0.0), vec2(1.0))).rgb;
        bloom += texture(source2, clamp(uv - vec2(r, 0.0), vec2(0.0), vec2(1.0))).rgb;
        bloom += texture(source2, clamp(uv + vec2(0.0, r), vec2(0.0), vec2(1.0))).rgb;
        bloom += texture(source2, clamp(uv - vec2(0.0, r), vec2(0.0), vec2(1.0))).rgb;
    }
    bloom /= 16.0;
    mixed = mix(mixed, mixed + bloom * 0.5, intensity);
    fragColor = vec4(mixed, 1.0) * ubuf.qt_Opacity;
}
