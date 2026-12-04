// ===== wp_glitch_displace.frag =====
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
vec2 displace(vec4 tex, vec2 texCoord, float dotDepth, float textureDepth, float strength) {
    vec2 dis = tex.xy * dotDepth + 1.0 - tex.xy * textureDepth;
    dis = (dis - 1.0 + textureDepth * dotDepth) * strength;
    return clamp(texCoord + dis, vec2(0.0), vec2(1.0));
}
float ease1(float t) {
    return (t <= 0.0 || t >= 1.0)
        ? t
        : (t < 0.5
            ? 0.5 * pow(2.0, (20.0 * t) - 10.0)
            : -0.5 * pow(2.0, 10.0 - (t * 20.0)) + 1.0);
}
float ease2(float t) {
    return t >= 1.0 ? 1.0 : 1.0 - pow(2.0, -10.0 * t);
}
void main() {
    vec2 p = qt_TexCoord0;
    float prog = clamp(ubuf.progress, 0.0, 1.0);
    vec4 color1 = texture(source1, p);
    vec4 color2 = texture(source2, p);
    vec2 disp = displace(color1, p, 0.33, 0.7, 1.0 - ease1(prog));
    vec2 disp2 = displace(color2, p, 0.33, 0.5, ease2(prog));
    vec4 dColor1 = texture(source2, disp);
    vec4 dColor2 = texture(source1, disp2);
    float val = ease1(prog);
    vec3 gray = vec3(dot(min(dColor2, dColor1).rgb, vec3(0.299, 0.587, 0.114)));
    dColor2 = vec4(clamp(gray * 2.0, vec3(0.0), vec3(1.0)), 1.0);
    color1 = mix(color1, dColor2, smoothstep(0.0, 0.5, prog));
    color2 = mix(color2, dColor1, smoothstep(1.0, 0.5, prog));
    fragColor = mix(color1, color2, val) * ubuf.qt_Opacity;
}
