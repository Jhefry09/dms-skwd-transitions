// Ported from skwd-paper sand_base_vk.frag by liixini (MIT License)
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
    float sandStyle;
} ubuf;

const float TAU = 6.2831853;

float hp(float id, float salt) {
    vec3 p3 = fract(vec3(id * 0.00137, salt * 0.131, (id + salt) * 0.00073) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float styleDelay(int style, vec2 uvp, vec2 dc, float rim) {
    if (style == 8) {
        float rad = length(dc * vec2(1.0, 1.22));
        return clamp(abs(rad - 0.30) / 0.42, 0.0, 1.0);
    }
    if (style == 10) {
        float lat = (uvp.y - 0.5) * 3.14159265;
        return clamp(uvp.x * 0.82 + (1.0 - cos(lat)) * 0.18, 0.0, 1.0);
    }
    if (style == 11) {
        float hWave = 0.5 + 0.5 * sin(uvp.y * 12.56637 + uvp.x * TAU);
        return clamp(uvp.y * 0.78 + hWave * 0.22, 0.0, 1.0);
    }
    if (style == 12) {
        float rad = clamp(length(dc) * 2.0, 0.0, 1.0);
        float ang = atan(dc.y, dc.x) / TAU + 0.5;
        float arm = fract(ang * 2.0 - rad * 1.35);
        return clamp(rad * 0.55 + arm * 0.45, 0.0, 1.0);
    }
    if (style == 13) {
        float twist = mix(uvp.y, 1.0 - uvp.y, uvp.x);
        return clamp(uvp.x * 0.72 + abs(twist - 0.5) * 0.56, 0.0, 1.0);
    }
    if (style == 14) {
        float up = 1.0 - uvp.y;
        float sw = 0.5 + 0.5 * sin(up * 15.70796 + atan(dc.y, dc.x) * 2.0);
        return clamp(up * 0.78 + sw * 0.22, 0.0, 1.0);
    }
    return rim;
}

void main() {
    vec2 uvp = clamp(qt_TexCoord0, vec2(0.0), vec2(1.0));
    vec2 dc = uvp - 0.5;
    float gx = floor(min(uvp.x * 1920.0, 1919.0));
    float gy = floor(min(uvp.y * 1080.0, 1079.0));
    float id = gy * 1920.0 + gx;
    float h = hp(id, 1.0);

    float nd = mix(
        clamp(max(abs(dc.x), abs(dc.y)) * 2.0, 0.0, 1.0),
        clamp(length(dc) * 1.4142136, 0.0, 1.0),
        0.25
    );
    float rim = pow(nd, 1.5);

    int style = int(ubuf.sandStyle + 0.5);
    float local;
    if (style == 0 || style == 4 || style == 7) {
        float dep_a;
        float dep_b;
        if (style == 0) {
            float ang = fract(atan(dc.y, dc.x) / TAU + 1.0);
            float petal = 0.5 + 0.5 * cos(ang * TAU * 6.0);
            dep_a = clamp((1.0 - rim) * 0.72 + petal * 0.28, 0.0, 1.0);
            dep_b = clamp(rim * 0.72 + petal * 0.28, 0.0, 1.0);
        } else if (style == 4) {
            float ang = atan(dc.y, dc.x) / TAU + 0.5;
            float spiralA = fract(ang + (1.0 - rim) * 1.25);
            float spiralB = fract(ang - rim * 1.25);
            dep_a = clamp((1.0 - rim) * 0.62 + spiralA * 0.38, 0.0, 1.0);
            dep_b = clamp(rim * 0.62 + spiralB * 0.38, 0.0, 1.0);
        } else {
            float wave = 0.5 + 0.5 * sin(uvp.y * TAU);
            dep_a = clamp(uvp.x * 0.85 + 0.15 * wave, 0.0, 1.0);
            dep_b = dep_a;
        }
        float lift = (dep_a * 0.65 + h * 0.2) * 0.2895;
        float settle = 0.495 + 0.175 * dep_b + 0.054 * h;
        local = (ubuf.progress - lift) / max(settle - lift, 0.02);
    } else if (style == 11) {
        float d = styleDelay(style, uvp, dc, rim);
        float lift = mix(d, h, 0.28) * 0.16;
        float land = 0.62 + mix(d, hp(id, 2.0), 0.35) * 0.16;
        local = (ubuf.progress - lift) / max(land + 0.18 - lift, 0.02);
    } else {
        float d = styleDelay(style, uvp, dc, rim);
        float start = (d * 0.80 + h * 0.20) * 0.60;
        local = (ubuf.progress - start) / 0.40;
    }

    if (local <= 0.0) {
        fragColor = texture(source1, uvp) * ubuf.qt_Opacity;
    } else if (local >= 1.0) {
        fragColor = texture(source2, uvp) * ubuf.qt_Opacity;
    } else {
        discard;
    }
}
