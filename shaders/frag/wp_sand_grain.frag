// Ported from skwd-paper sand_grain_vk.frag by liixini (MIT License)
#version 450

layout(location = 0) in vec2 v_uv;
layout(location = 1) in float v_alpha;
layout(location = 2) in float v_bright;
layout(location = 3) in float v_mix;

layout(location = 0) out vec4 fragColor;

layout(binding = 1) uniform sampler2D source1;
layout(binding = 2) uniform sampler2D source2;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float progress;
    float screenWidth;
    float screenHeight;
    float sandStyle;
    float subDiv;
    float layerIndex;
    float roleB;
} ubuf;

void main() {
    if (v_alpha < 0.004) {
        discard;
    }
    vec2 uv = clamp(v_uv, vec2(0.0), vec2(1.0));
    float k = clamp(v_mix, 0.0, 1.0);
    vec3 rgb;
    if (k < 0.001) {
        rgb = texture(source1, uv).rgb;
    } else if (k > 0.999) {
        rgb = texture(source2, uv).rgb;
    } else {
        rgb = mix(texture(source1, uv).rgb, texture(source2, uv).rgb, k);
    }
    float a = clamp(v_alpha, 0.0, 1.0) * ubuf.qt_Opacity;
    fragColor = vec4(rgb * v_bright * a, a);
}
