// ===== wp_drawing.frag =====
// Drawing & Reveal Transition for DankMaterialShell
// Adapted from skwd-paper (drawing.frag & strokes.frag) by liixini (MIT License)
#version 450

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(binding = 1) uniform sampler2D source1;     // Previous wallpaper
layout(binding = 2) uniform sampler2D source2;     // Next wallpaper
layout(binding = 3) uniform sampler2D drawingTex;  // Precomputed lineart ink (.r)
layout(binding = 4) uniform sampler2D timingTex;   // Pre-baked timing (R=arrival, G=hue, B=arc-s, A=cov)

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float progress;
    float durationSec;
    float screenWidth;
    float screenHeight;
    float focusX;
    float focusY;
    float inkStyle;
    float hasCache;
    float sketchRatio;
    float inkIntensity;
    float drySeconds;
    float paperGrain;
    float revealStyle;
    float refractionStrength;
    float lobeCount;
    float rainbowSpeed;
    vec4 paperColor;
    vec4 inkColor;
} ubuf;

const float PI = 3.14159265;
const float PAPER_START = 0.08;
const float ARRIVAL_SCALE = 255.0 / 250.0;
const float FINISH_DRY = 0.93;

const vec3 SPECTRUM_PHASE = vec3(0.0, 0.33, 0.67);
const float SPECTRUM_RUN = 0.55;
const float SPECTRUM_DRIFT = 0.04;
const float SPECTRUM_LEVEL = 0.82;
const float RAINBOW_DENSITY = 1.15;
const float WET_DARKEN = 0.55;
const float WET_WEIGHT = 0.6;

const float RIPPLE_COUNT = 5.0;
const float RIPPLE_PHASE = 1.1;
const float RIPPLE_WEIGHT = 0.38;
const float RIM_WIDTH = 0.035;
const float LIQUID_SPEED = 1.25;
const float LIQUID_DELAY = 0.07;
const float LIQUID_INSIDE = 0.2;
const float LIQUID_EDGE = 0.25;
const float NORMAL_FLOOR = 0.0001;
const float WIDTH_FLOOR = 0.001;
const float PHOTO_BEND = 0.018;
const float RED_SHIFT = 1.15;
const float BLUE_SHIFT = 0.85;
const float INK_BEND = 0.006;
const float NORMAL_Z = 0.8;
const float LIGHT_AXIS = 0.6;
const float SPEC_POWER = 7.0;
const float RIM_SHADOW = 0.09;
const float RIM_SPECULAR = 0.24;
const float LIQUID_COMPLETE = 0.91;

float hash21(vec2 p) {
    return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

float valueNoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm3(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 3; ++i) {
        v += a * valueNoise(p);
        p = p * 2.03 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}

vec3 paperBase(vec2 uv) {
    float g = clamp(ubuf.paperGrain, 0.0, 1.0);
    if (g <= 0.001) {
        return ubuf.paperColor.rgb;
    }
    vec2 px = uv * vec2(max(ubuf.screenWidth, 1.0), max(ubuf.screenHeight, 1.0));
    float fine = hash21(floor(px)) - 0.5;
    float fibers = valueNoise(px * 0.14) - 0.5;
    float grain = (fine * 0.55 + fibers * 0.45) * g * 0.075;
    return clamp(ubuf.paperColor.rgb + vec3(grain), 0.0, 1.0);
}

vec3 photo(vec2 p) {
    return texture(source2, clamp(p, vec2(0.0), vec2(1.0))).rgb;
}

vec3 spectrum(float hue) {
    return 0.5 + 0.5 * cos(2.0 * PI * (hue + SPECTRUM_PHASE));
}

vec3 sampleInked(vec2 p, float u_t, float u_dry, float u_clock, bool fullSketch) {
    vec2 uv = clamp(p, vec2(0.0), vec2(1.0));
    float inkVal = texture(drawingTex, uv).r;
    vec4 tr = texture(timingTex, uv);
    vec3 paper = paperBase(uv);

    float amount = 0.0;
    float wet = 0.0;
    if (fullSketch) {
        amount = inkVal;
    } else if (tr.r <= 0.988 && tr.a > 0.001) {
        float arrival = clamp(tr.r * ARRIVAL_SCALE, 0.0, 1.0);
        float arrived = smoothstep(arrival - 0.008, arrival + 0.008, u_t);
        float dry = u_dry <= 0.0001
            ? 1.0
            : max(clamp((u_t - arrival) / u_dry, 0.0, 1.0), smoothstep(FINISH_DRY, 1.0, u_t));
        wet = (1.0 - dry) * arrived * tr.a;
        amount = inkVal * arrived * tr.a;
    }

    float intensity = clamp(ubuf.inkIntensity, 0.0, 3.0);
    float scaledAmount = clamp(amount * intensity, 0.0, 1.0);

    if (ubuf.inkStyle < 0.5) {
        vec3 col = mix(ubuf.inkColor.rgb, ubuf.inkColor.rgb * 0.72, wet * 0.45);
        return mix(paper, col, scaledAmount);
    }

    float drift = SPECTRUM_DRIFT * max(ubuf.rainbowSpeed, 0.0);
    vec3 col = spectrum(tr.g + tr.b * SPECTRUM_RUN + u_clock * drift) * SPECTRUM_LEVEL;
    col = mix(col, col * WET_DARKEN, wet * WET_WEIGHT);
    return mix(paper, col, clamp(scaledAmount * RAINBOW_DENSITY, 0.0, 1.0));
}

vec2 metric(vec2 p, float aspect) {
    return p * vec2(aspect, 1.0);
}

float reach(vec2 focus, float aspect) {
    return max(
        max(length(metric(focus, aspect)), length(metric(vec2(1.0, 0.0) - focus, aspect))),
        max(length(metric(vec2(0.0, 1.0) - focus, aspect)), length(metric(vec2(1.0) - focus, aspect)))
    );
}

float organicOffset(float angle, float t, float lobes) {
    if (lobes < 0.5) {
        return 0.0;
    }
    return (sin(angle * lobes + 0.5) + sin(angle * RIPPLE_COUNT - RIPPLE_PHASE) * RIPPLE_WEIGHT)
         * RIM_WIDTH * sin(t * PI);
}

vec3 revealLiquid(float t, vec2 uv, vec2 focus, float aspect, float u_clock) {
    vec2 p = metric(uv - focus, aspect);
    float d = length(p);
    float angle = d > 0.00001 ? atan(p.y, p.x) : 0.0;
    float maxRadius = reach(focus, aspect);
    float organic = organicOffset(angle, t, max(ubuf.lobeCount, 0.0));
    float radius = (t * LIQUID_SPEED - LIQUID_DELAY) * maxRadius;
    float sdf = d - radius - organic;
    float width = RIM_WIDTH * maxRadius;
    float inside = 1.0 - smoothstep(-width * LIQUID_INSIDE, width * LIQUID_EDGE, sdf);

    float ref = clamp(ubuf.refractionStrength, 0.0, 2.0);
    vec2 dir = p / max(d, NORMAL_FLOOR);
    vec2 n = dir / vec2(aspect, 1.0);
    float rim = exp(-pow(sdf / max(width, WIDTH_FLOOR), 2.0)) * sin(t * PI);
    vec2 bend = n * rim * PHOTO_BEND * ref;

    vec3 glass = photo(uv - bend);
    glass.r = mix(glass.r, photo(uv - bend * RED_SHIFT).r, rim * LIQUID_EDGE * min(ref, 1.0));
    glass.b = mix(glass.b, photo(uv - bend * BLUE_SHIFT).b, rim * LIQUID_EDGE * min(ref, 1.0));

    vec3 sketchCol = sampleInked(uv + n * rim * INK_BEND * ref, 1.0, 0.0, u_clock, true);
    vec3 result = mix(sketchCol, glass, inside);

    float spec = pow(
        max(0.0, dot(normalize(vec3(dir, NORMAL_Z)), normalize(vec3(-LIGHT_AXIS, -NORMAL_Z, LIGHT_AXIS)))),
        SPEC_POWER
    );
    result = result * (1.0 - rim * RIM_SHADOW * ref) + vec3(spec * rim * RIM_SPECULAR * ref);
    return mix(result, photo(uv), smoothstep(LIQUID_COMPLETE, 1.0, t));
}

vec3 revealBloom(float t, vec2 uv, vec2 focus, float aspect, float u_clock) {
    vec2 p = metric(uv - focus, aspect);
    float d = length(p);
    float angle = d > 0.00001 ? atan(p.y, p.x) : 0.0;
    float maxRadius = reach(focus, aspect);
    float organic = organicOffset(angle, t, max(ubuf.lobeCount, 0.0)) * 1.4;
    float radius = (t * LIQUID_SPEED - LIQUID_DELAY) * maxRadius;
    float width = RIM_WIDTH * maxRadius * 2.2;
    float inside = 1.0 - smoothstep(-width, width, d - radius - organic);
    vec3 sketchCol = sampleInked(uv, 1.0, 0.0, u_clock, true);
    return mix(mix(sketchCol, photo(uv), inside), photo(uv), smoothstep(LIQUID_COMPLETE, 1.0, t));
}

vec3 revealWatercolor(float t, vec2 uv, vec2 focus, float aspect, float u_clock) {
    vec2 p = metric(uv - focus, aspect);
    float d = length(p);
    float maxRadius = reach(focus, aspect);
    float bleed = (fbm3(metric(uv, aspect) * 6.5) - 0.5) * 0.24 * maxRadius * sin(t * PI);
    float radius = (t * 1.28 - 0.06) * maxRadius;
    float sdf = d - radius - bleed;
    float width = 0.065 * maxRadius;
    float inside = 1.0 - smoothstep(-width, width * 0.85, sdf);
    float rim = exp(-pow(sdf / max(width * 0.7, WIDTH_FLOOR), 2.0)) * sin(t * PI);

    vec3 sketchCol = sampleInked(uv, 1.0, 0.0, u_clock, true);
    vec3 wash = photo(uv) * (1.0 - rim * 0.22);
    vec3 result = mix(sketchCol, wash, inside);
    return mix(result, photo(uv), smoothstep(LIQUID_COMPLETE, 1.0, t));
}

void main() {
    vec2 uv = qt_TexCoord0;
    float t = clamp(ubuf.progress, 0.0, 1.0);

    if (t <= 0.0) {
        fragColor = texture(source1, uv) * ubuf.qt_Opacity;
        return;
    }
    if (t >= 1.0) {
        fragColor = texture(source2, uv) * ubuf.qt_Opacity;
        return;
    }
    if (ubuf.hasCache < 0.5) {
        vec4 a = texture(source1, uv);
        vec4 b = texture(source2, uv);
        fragColor = mix(a, b, smoothstep(0.0, 1.0, t)) * ubuf.qt_Opacity;
        return;
    }

    float dur = max(ubuf.durationSec, 0.5);
    float drawEnd = clamp(ubuf.sketchRatio, 0.25, 0.90);
    float paperStart = min(PAPER_START, drawEnd * 0.25);
    float u_clock = t * dur;

    if (t < drawEnd) {
        float buildSpan = max(drawEnd - paperStart, 0.01);
        float u_t = clamp((t - paperStart) / buildSpan, 0.0, 1.0);
        float u_dry = max(ubuf.drySeconds, 0.0) / max(dur * buildSpan, 0.001);
        vec3 ink = sampleInked(uv, u_t, u_dry, u_clock, false);
        vec3 prev = texture(source1, uv).rgb;
        vec3 col = mix(prev, ink, smoothstep(0.0, paperStart, t));
        fragColor = vec4(col, 1.0) * ubuf.qt_Opacity;
        return;
    }

    float lt = clamp((t - drawEnd) / max(1.0 - drawEnd, 0.01), 0.0, 1.0);
    float aspect = ubuf.screenWidth / max(ubuf.screenHeight, 1.0);
    vec2 focus = clamp(vec2(ubuf.focusX, ubuf.focusY), vec2(0.0), vec2(1.0));
    vec3 col;
    if (ubuf.revealStyle < 0.5) {
        col = revealLiquid(lt, uv, focus, aspect, u_clock);
    } else if (ubuf.revealStyle < 1.5) {
        col = revealBloom(lt, uv, focus, aspect, u_clock);
    } else {
        col = revealWatercolor(lt, uv, focus, aspect, u_clock);
    }
    fragColor = vec4(col, 1.0) * ubuf.qt_Opacity;
}
