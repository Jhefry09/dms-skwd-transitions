// ===== wp_paper_heart.frag =====
// Optimized port of skwd-paper Studio transition (paper_heart.glsl) by liixini (MIT License)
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
    vec4 heartFillColor;
    vec4 heartBorderColor;
    vec4 heartFrameColor;
    vec4 heartWashColor;
} ubuf;

const float STUDIO_PI = 3.141592653589793;
const float STUDIO_FIRST = 0.015;
const float STUDIO_LAST = 0.985;
const vec3 STUDIO_INK = vec3(0.12549020, 0.12549020, 0.11764706);
const vec3 STUDIO_GRAY_WEIGHTS = vec3(0.2126, 0.7152, 0.0722);

const vec2 HEART_RISE = vec2(0.02, 0.22);
const vec2 HEART_EXPAND = vec2(0.47, 0.94);
const vec2 HEART_GROW = vec2(0.1, 0.48);
const vec2 HEART_DRIFT = vec2(0.12, 0.48);
const vec2 HEART_PRINT = vec2(0.265, 0.345);
const vec2 HEART_COLOUR = vec2(0.435, 0.515);
const vec2 HEART_VISIBLE = vec2(0.03, 0.16);
const vec2 HEART_DRAW = vec2(0.28, 0.43);
const vec2 HEART_END = vec2(0.94, 0.985);
const vec2 HEART_STAGE = vec2(0.08, 0.78);
const vec2 HEART_CENTER = vec2(0.4, 0.54);
const vec2 HEART_CENTER_MOVE = vec2(0.1, -0.045);
const vec2 HEART_ENTRY = vec2(0.35, 0.9);
const vec2 HEART_RADIUS = vec2(0.25, 0.43);
const float HEART_FINAL_RADIUS = 1.5;
const vec2 HEART_ROTATION = vec2(-0.14, 0.11);
const float HEART_ROTATION_WAVE = 7.0;
const float HEART_CAMERA_ZOOM = 0.09;
const float HEART_WASH_ALPHA = 0.44;
const vec3 HEART_WASH_PHASE = vec3(0.15, 0.43, 0.94);
const vec2 HEART_SHADOW_OFFSET = vec2(0.015, 0.025);
const float HEART_SHADOW_ALPHA = 0.33333333;
const float HEART_PRINT_CONTRAST = 1.15;
const float HEART_PAPER_LINE = 0.006;
const float HEART_INK_LINE = 0.012;
const float HEART_INNER_OFFSET = 0.04;
const float HEART_INNER_SCALE = 0.87;
const float HEART_INNER_ALPHA = 0.22;
const float HEART_OUTER_SCALE = 1.045;

float studio_span(float t, vec2 interval) {
    return clamp((t - interval.x) / (interval.y - interval.x), 0.0, 1.0);
}

float studio_ease(float t) {
    float p = clamp(t, 0.0, 1.0);
    return p < 0.5 ? 4.0 * p * p * p : 1.0 - pow(-2.0 * p + 2.0, 3.0) * 0.5;
}

float studio_out(float t) {
    return 1.0 - pow(1.0 - clamp(t, 0.0, 1.0), 3.0);
}

float studio_pulse(float t, vec3 interval) {
    return t < interval.y ? studio_out(studio_span(t, interval.xy)) : 1.0 - studio_ease(studio_span(t, interval.yz));
}

vec2 studio_turn(vec2 p, float angle) {
    float co = cos(angle);
    float si = sin(angle);
    return vec2(co * p.x - si * p.y, si * p.x + co * p.y);
}

vec2 studio_camera(vec2 uv, float scale, vec2 offset) {
    return clamp((uv - vec2(0.5) - offset) / scale + vec2(0.5), vec2(0.0), vec2(1.0));
}

vec4 studio_old(vec2 uv, float scale, vec2 offset) {
    return texture(source1, studio_camera(uv, scale, offset));
}

vec3 studio_mono(vec3 color, float contrast) {
    float gray = dot(color, STUDIO_GRAY_WEIGHTS);
    return clamp(vec3((gray - 0.5) * contrast + 0.5), 0.0, 1.0);
}

vec4 studio_over(vec4 base, vec4 top, float alpha) {
    return mix(base, top, clamp(alpha, 0.0, 1.0));
}

float sdHeartIQ(vec2 p) {
    p.x = abs(p.x);
    if (p.y + p.x > 1.0) {
        vec2 d = p - vec2(0.25, 0.75);
        return sqrt(dot(d, d)) - 0.35355339;
    }
    vec2 d1 = p - vec2(0.0, 1.0);
    vec2 d2 = p - 0.5 * max(p.x + p.y, 0.0);
    return sqrt(min(dot(d1, d1), dot(d2, d2))) * sign(p.x - p.y);
}

vec2 heart_edge(vec2 p, float radius) {
    float rSafe = max(radius, 1.0);
    vec2 q = p / rSafe;
    vec2 h = vec2(q.x * 0.52, (0.83 - q.y) * 0.55);
    float dist = sdHeartIQ(h) * (rSafe / 0.53);
    float phase = fract(atan(-q.x, q.y) / (2.0 * STUDIO_PI));
    return vec2(dist, phase);
}

void main() {
    float t = ubuf.progress;
    vec2 v_uv = qt_TexCoord0;
    vec2 u_res = max(vec2(ubuf.screenWidth, ubuf.screenHeight), vec2(1.0));

    if (t <= STUDIO_FIRST) {
        fragColor = texture(source1, v_uv) * ubuf.qt_Opacity;
        return;
    }
    if (t >= STUDIO_LAST) {
        fragColor = texture(source2, v_uv) * ubuf.qt_Opacity;
        return;
    }

    float unit = min(u_res.x, u_res.y);
    float p = studio_span(t, HEART_STAGE);
    float rise = studio_out(studio_span(t, HEART_RISE));
    float expand = studio_ease(studio_span(t, HEART_EXPAND));
    float radius = mix(unit * mix(HEART_RADIUS.x, HEART_RADIUS.y, studio_out(studio_span(t, HEART_GROW))),
                       length(u_res) * HEART_FINAL_RADIUS, expand);
    vec2 center = vec2(
        u_res.x * (HEART_CENTER.x + HEART_CENTER_MOVE.x * studio_out(studio_span(t, HEART_DRIFT))) + (1.0 - rise) * u_res.x * HEART_ENTRY.x,
        u_res.y * (HEART_CENTER.y + HEART_CENTER_MOVE.y * sin(p * STUDIO_PI)) + (1.0 - rise) * u_res.y * HEART_ENTRY.y
    );
    float rotation = (HEART_ROTATION.x + sin(p * HEART_ROTATION_WAVE) * HEART_ROTATION.y) * (1.0 - expand);
    float print = studio_ease(studio_span(t, HEART_PRINT));
    float colour = studio_ease(studio_span(t, HEART_COLOUR));
    float visibility = studio_ease(studio_span(t, HEART_VISIBLE));
    vec2 local = studio_turn(v_uv * u_res - center, -rotation);

    vec4 result = studio_old(v_uv, 1.0 + HEART_CAMERA_ZOOM * p * (1.0 - expand), vec2(0.0));
    float wash = studio_pulse(t, HEART_WASH_PHASE) * HEART_WASH_ALPHA;
    result = studio_over(result, vec4(ubuf.heartWashColor.rgb, 1.0), wash);

    float paper = 1.0 - print;
    if (visibility == 0.0) {
        fragColor = studio_over(result, texture(source2, v_uv), studio_ease(studio_span(t, HEART_END))) * ubuf.qt_Opacity;
        return;
    }

    if (paper > 0.0) {
        vec2 shadowLocal = local - unit * HEART_SHADOW_OFFSET;
        if (dot(shadowLocal, shadowLocal) <= (radius * 1.8) * (radius * 1.8)) {
            vec2 shadow = heart_edge(shadowLocal, radius);
            float shadow_aa = max(fwidth(shadow.x), 0.75);
            float shadow_fill = 1.0 - smoothstep(-shadow_aa, shadow_aa, shadow.x);
            result = studio_over(result, vec4(0.0, 0.0, 0.0, 1.0), visibility * paper * HEART_SHADOW_ALPHA * shadow_fill);
        }
    }

    vec2 boundary = heart_edge(local, radius);
    float edge_aa = max(fwidth(boundary.x), 0.75);
    float fill = 1.0 - smoothstep(-edge_aa, edge_aa, boundary.x);
    if (fill > 0.0) {
        vec4 body = vec4(ubuf.heartFillColor.rgb, 1.0);
        vec4 next_image = texture(source2, v_uv);
        body = studio_over(body, vec4(studio_mono(next_image.rgb, HEART_PRINT_CONTRAST), next_image.a), print);
        body = studio_over(body, next_image, colour);
        result = studio_over(result, body, visibility * fill);
    }

    float paper_line = unit * HEART_PAPER_LINE;
    float paper_stroke = 1.0 - smoothstep(paper_line * 0.5 - edge_aa, paper_line * 0.5 + edge_aa, abs(boundary.x));
    result = studio_over(result, vec4(ubuf.heartBorderColor.rgb, 1.0), visibility * paper * paper_stroke);

    if (paper > 0.0 && boundary.x < 0.0) {
        vec2 inner = heart_edge(local + radius * vec2(HEART_INNER_OFFSET), radius * HEART_INNER_SCALE);
        float inner_aa = max(fwidth(inner.x), 0.75);
        float inner_stroke = 1.0 - smoothstep(paper_line * 0.5 - inner_aa, paper_line * 0.5 + inner_aa, abs(inner.x));
        result = studio_over(result, vec4(1.0), visibility * paper * HEART_INNER_ALPHA * inner_stroke);
    }

    float ink_line = unit * HEART_INK_LINE;
    float ink_stroke = 1.0 - smoothstep(ink_line * 0.5 - edge_aa, ink_line * 0.5 + edge_aa, abs(boundary.x));
    result = studio_over(result, vec4(ubuf.heartFrameColor.rgb, 1.0), visibility * print * ink_stroke);

    if (print > 0.0 && t > HEART_DRAW.x && abs(boundary.x) < radius * 0.25) {
        vec2 outer = heart_edge(local, radius * HEART_OUTER_SCALE);
        if (outer.y <= studio_out(studio_span(t, HEART_DRAW))) {
            float outer_aa = max(fwidth(outer.x), 0.75);
            float outer_stroke = 1.0 - smoothstep(1.0 - outer_aa, 1.0 + outer_aa, abs(outer.x));
            result = studio_over(result, vec4(STUDIO_INK, 1.0), visibility * print * outer_stroke);
        }
    }
    fragColor = studio_over(result, texture(source2, v_uv), studio_ease(studio_span(t, HEART_END))) * ubuf.qt_Opacity;
}
