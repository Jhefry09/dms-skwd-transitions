// ===== wp_photo_cutout.frag =====
// Ported from skwd-paper Studio transition (photo_cutout.glsl) by liixini (MIT License)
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
    float cutoutLobes;
    float cutoutMonochrome;
    vec4 cutoutBgColor;
    vec4 cutoutAccent1Color;
    vec4 cutoutAccent2Color;
} ubuf;

const float STUDIO_FIRST = 0.015;
const float STUDIO_LAST = 0.985;
const float STUDIO_SETTLE_SPLIT = 0.72;
const float STUDIO_SETTLE_PEAK = 1.025;
const vec3 STUDIO_GRAY_WEIGHTS = vec3(0.2126, 0.7152, 0.0722);

const vec2 CUTOUT_ENTER = vec2(0.025, 0.17);
const vec2 CUTOUT_SHIFT = vec2(0.32, 0.44);
const vec2 CUTOUT_RELEASE = vec2(0.68, 0.965);
const vec2 CUTOUT_MEDIA = vec2(0.31, 0.37);
const vec2 CUTOUT_COLOUR = vec2(0.51, 0.57);
const vec2 CUTOUT_END = vec2(0.91, 0.985);
const float CUTOUT_SCALLOP = 0.075;
const float CUTOUT_RADIUS = 0.455;
const float CUTOUT_CROP = 0.11;
const vec2 CUTOUT_CENTER = vec2(0.44, 0.52);
const vec2 CUTOUT_CENTER_SHIFT = vec2(0.12, -0.04);
const vec2 CUTOUT_ROTATION = vec2(-0.095, 0.155);
const vec2 CUTOUT_SHAPE_SCALE = vec2(0.79, 0.97);
const float CUTOUT_SHIFT_SCALE = 0.035;
const vec2 CUTOUT_CROP_X = vec2(-0.025, 0.045);
const float CUTOUT_CROP_Y = 0.015;
const float CUTOUT_MONO_OLD = 1.3;
const float CUTOUT_MONO_NEW = 1.25;
const float CUTOUT_NEW_SCALE = 1.11;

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

vec4 studio_new(vec2 uv, float scale, vec2 offset) {
    return texture(source2, studio_camera(uv, scale, offset));
}

vec3 studio_mono(vec3 color, float contrast) {
    float gray = dot(color, STUDIO_GRAY_WEIGHTS);
    return clamp(vec3((gray - 0.5) * contrast + 0.5), 0.0, 1.0);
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

    float enter = studio_ease(studio_span(t, CUTOUT_ENTER));
    float shift = studio_settle(studio_span(t, CUTOUT_SHIFT));
    float release = studio_ease(studio_span(t, CUTOUT_RELEASE));
    float media = studio_ease(studio_span(t, CUTOUT_MEDIA));
    float colour = studio_ease(studio_span(t, CUTOUT_COLOUR));
    float unit = min(u_res.x, u_res.y);
    vec2 p = v_uv * u_res;
    float lobes = clamp(ubuf.cutoutLobes, 4.0, 20.0);
    bool useMono = ubuf.cutoutMonochrome > 0.5;

    vec4 result = texture(source1, v_uv);
    result = studio_over(result, vec4(ubuf.cutoutBgColor.rgb, 1.0), enter);
    if (p.x >= u_res.x * (1.0 - media)) {
        result = studio_over(result, vec4(ubuf.cutoutAccent1Color.rgb, 1.0), enter);
    }
    if (p.y >= u_res.y * (1.0 - colour)) {
        result = studio_over(result, vec4(ubuf.cutoutAccent2Color.rgb, 1.0), enter);
    }

    float radius = mix(unit * CUTOUT_RADIUS, length(u_res), release);
    vec2 center = vec2(
        u_res.x * (CUTOUT_CENTER.x + CUTOUT_CENTER_SHIFT.x * shift) * (1.0 - release) + u_res.x * 0.5 * release,
        u_res.y * (CUTOUT_CENTER.y + CUTOUT_CENTER_SHIFT.y * shift) * (1.0 - release) + u_res.y * 0.5 * release
    );
    float rotation = (CUTOUT_ROTATION.x + CUTOUT_ROTATION.y * shift) * (1.0 - release) * enter;
    vec2 mask_scale = vec2(
        (mix(1.0, u_res.x / unit * CUTOUT_SHAPE_SCALE.x, enter) * (1.0 - CUTOUT_SHIFT_SCALE * shift) * (1.0 - release) + release),
        mix(1.0, CUTOUT_SHAPE_SCALE.y, enter)
    );
    vec2 shape = studio_turn(p - center, -rotation) / mask_scale;
    float angle = atan(shape.y, shape.x);
    float edge = radius * (1.0 + CUTOUT_SCALLOP * cos(angle * lobes));
    float signed_edge = length(shape) - edge;
    float fw = max(fwidth(signed_edge), 0.75);
    float coverage = 1.0 - smoothstep(-fw, fw, signed_edge);
    if (coverage > 0.0) {
        vec2 crop = vec2(
            (CUTOUT_CROP_X.x + CUTOUT_CROP_X.y * shift) * enter * (1.0 - release),
            CUTOUT_CROP_Y * enter * (1.0 - release)
        );
        vec4 outside = result;
        vec4 old_image = studio_old(v_uv, 1.0 + CUTOUT_CROP * enter, crop);
        result = old_image;
        if (useMono) {
            result = studio_over(result, vec4(studio_mono(old_image.rgb, CUTOUT_MONO_OLD), old_image.a), enter);
        }
        if (p.x >= u_res.x * (1.0 - media)) {
            vec4 new_image = studio_new(v_uv, mix(CUTOUT_NEW_SCALE, 1.0, release), crop);
            result = useMono ? vec4(studio_mono(new_image.rgb, CUTOUT_MONO_NEW), new_image.a) : new_image;
        }
        if (p.y >= u_res.y * (1.0 - colour)) {
            result = studio_new(v_uv, mix(CUTOUT_NEW_SCALE, 1.0, release), crop);
        }
        result = studio_over(outside, result, coverage);
    }
    fragColor = studio_over(result, texture(source2, v_uv), studio_ease(studio_span(t, CUTOUT_END))) * ubuf.qt_Opacity;
}
