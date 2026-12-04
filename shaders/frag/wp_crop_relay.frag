// ===== wp_crop_relay.frag =====
// Ported from skwd-paper Studio transition (crop_relay.glsl) by liixini (MIT License)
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
    float relayZoom;
    vec4 relaySeamColor;
} ubuf;

const float STUDIO_FIRST = 0.015;
const float STUDIO_LAST = 0.985;
const float STUDIO_SETTLE_SPLIT = 0.72;
const float STUDIO_SETTLE_PEAK = 1.025;

const vec2 RELAY_ENTER = vec2(0.04, 0.27);
const vec2 RELAY_REFRAME = vec2(0.36, 0.5);
const vec2 RELAY_BREATH = vec2(0.55, 0.68);
const vec2 RELAY_RELEASE = vec2(0.73, 0.97);
const vec2 RELAY_PRESENCE = vec2(0.04, 0.23);
const vec2 RELAY_ALIGN = vec2(0.19, 0.29);
const vec2 RELAY_CARRY = vec2(0.29, 0.49);
const vec2 RELAY_HANDOFF = vec2(0.49, 0.57);
const vec2 RELAY_EXIT = vec2(0.59, 0.73);
const vec2 RELAY_BAND = vec2(0.64, 0.48);
const float RELAY_BAND_TOP = 0.26;
const vec3 RELAY_SCALE = vec3(0.075, 0.09, -0.025);
const vec3 RELAY_OFFSET = vec3(0.045, -0.025, 0.008);
const float RELAY_VERTICAL = -0.018;
const float RELAY_SEAM_ALPHA = 0.55;
const float RELAY_LANDING = 0.18;
const float RELAY_EXIT_DISTANCE = 1.15;
const float RELAY_CAMERA_Y = 0.035;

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

float studio_settle(float t) {
    float p = clamp(t, 0.0, 1.0);
    return p < STUDIO_SETTLE_SPLIT
        ? studio_out(p / STUDIO_SETTLE_SPLIT) * STUDIO_SETTLE_PEAK
        : mix(STUDIO_SETTLE_PEAK, 1.0, studio_ease((p - STUDIO_SETTLE_SPLIT) / (1.0 - STUDIO_SETTLE_SPLIT)));
}

vec2 studio_camera(vec2 uv, float scale, vec2 offset) {
    return clamp((uv - vec2(0.5) - offset) / scale + vec2(0.5), vec2(0.0), vec2(1.0));
}

vec4 studio_old(vec2 uv, float scale, vec2 offset) {
    return texture(source1, studio_camera(uv, scale, offset));
}

vec4 studio_new(vec2 uv, float scale, vec2 offset) {
    return texture(source2, studio_camera(uv, scale, offset));
}

vec4 studio_over(vec4 base, vec4 top, float alpha) {
    return mix(base, top, clamp(alpha, 0.0, 1.0));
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

    float enter = studio_settle(studio_span(t, RELAY_ENTER));
    float reframe = studio_settle(studio_span(t, RELAY_REFRAME));
    float breath = studio_ease(studio_span(t, RELAY_BREATH));
    float release = studio_ease(studio_span(t, RELAY_RELEASE));
    float presence = studio_ease(studio_span(t, RELAY_PRESENCE)) * (1.0 - release);
    float seam = u_res.x * mix(1.0, 0.5, enter) * (1.0 - release);
    float scale = 1.0 + presence * (RELAY_SCALE.x + RELAY_SCALE.y * reframe + RELAY_SCALE.z * breath);
    float align = 1.0 - studio_ease(studio_span(t, RELAY_ALIGN));
    float offset = presence * (RELAY_OFFSET.x * align + RELAY_OFFSET.y * reframe + RELAY_OFFSET.z * breath);
    vec2 camera = vec2(offset, RELAY_VERTICAL * presence * reframe);
    vec2 p = v_uv * u_res;
    float bandScale = clamp(ubuf.relayZoom, 1.0, 1.5);

    vec4 result = studio_old(v_uv, scale, camera);
    if (p.x >= seam) {
        result = studio_new(v_uv, scale, vec2(-camera.x, camera.y));
    }
    if (abs(p.x - seam) <= 0.5) {
        result = studio_over(result, vec4(ubuf.relaySeamColor.rgb, 1.0), presence * RELAY_SEAM_ALPHA);
    }

    if (t > RELAY_CARRY.x && t < RELAY_EXIT.y) {
        float carry = studio_settle(studio_span(t, RELAY_CARRY));
        float handoff = studio_ease(studio_span(t, RELAY_HANDOFF));
        float depart = studio_ease(studio_span(t, RELAY_EXIT));
        vec2 size = u_res * RELAY_BAND;
        vec2 origin = vec2(mix(-size.x, u_res.x * RELAY_LANDING, carry) + depart * u_res.x * RELAY_EXIT_DISTANCE,
                           u_res.y * RELAY_BAND_TOP);
        if (all(greaterThanEqual(p, origin)) && all(lessThan(p, origin + size))) {
            vec2 crop = vec2((origin.x + size.x * 0.5 - u_res.x * 0.5) / u_res.x, RELAY_CAMERA_Y);
            result = studio_old(v_uv, bandScale, crop);
            if (p.x < origin.x + size.x * handoff) {
                result = studio_new(v_uv, bandScale, crop);
            }
        }
    }
    fragColor = result * ubuf.qt_Opacity;
}
