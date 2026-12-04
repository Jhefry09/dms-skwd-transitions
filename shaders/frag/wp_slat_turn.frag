// ===== wp_slat_turn.frag =====
// Optimized port of skwd-paper Studio transition (slat_turn.glsl + environment.glsl + world.glsl) by liixini (MIT License)
// Environment PMREM/DFG lookup follows Three.js PMREMGenerator conventions (MIT License)
#version 450

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(binding = 1) uniform sampler2D source1;
layout(binding = 2) uniform sampler2D source2;
layout(binding = 3) uniform sampler2D studioEnv;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float progress;
    float slatCount;
    float screenWidth;
    float screenHeight;
    float useFastIBL;
    vec4 slatBgColor;
    vec4 slatEdgeColor;
} ubuf;

const float STUDIO_PI = 3.141592653589793;

const vec2 STUDIO_SIZE = vec2(768.0, 1024.0);
const vec2 STUDIO_ENV_TEX = vec2(1536.0, 1024.0);
const float STUDIO_BYTE_MAX = 255.0;
const float STUDIO_BYTE_RADIX = 256.0;
const float STUDIO_HALF_MANTISSA = 1024.0;
const float STUDIO_HALF_BIAS = 15.0;
const float STUDIO_HALF_SUBNORMAL = -24.0;
const float STUDIO_MIN_MIP = 4.0;
const float STUDIO_MAX_MIP = 8.0;
const float STUDIO_MIN_TILE = 16.0;
const float STUDIO_FACE_ROW = 3.0;
const float STUDIO_TILE_STRIDE = 4.0;
const int STUDIO_ROUGHNESS_STOPS = 5;
const float STUDIO_ROUGHNESS_SCALE = 1.16;
const vec4 STUDIO_DFG_LOW = vec4(-1.0, -0.0275, -0.572, 0.022);
const vec4 STUDIO_DFG_HIGH = vec4(1.0, 0.0425, 1.04, -0.04);
const float STUDIO_DFG_EXP = -9.28;
const vec2 STUDIO_DFG_SCALE = vec2(-1.04, 1.04);
const float STUDIO_FRESNEL_AVERAGE = 0.047619;

const float WORLD_HEIGHT = 6.0;
const float WORLD_HALF_FOV = STUDIO_PI / 9.0;
const float WORLD_NEAR = 0.05;
const float WORLD_FAR = 100.0;
const float WORLD_EPSILON = 0.000001;
const float WORLD_EASE_POWER = 4.0;
const float WORLD_EASE_SCALE = 8.0;
const float WORLD_HEMISPHERE_POWER = 2.0;
const vec3 WORLD_SKY = vec3(0.863157, 0.887923, 1.0);
const vec3 WORLD_GROUND = vec3(0.015996, 0.014444, 0.023153);
const float WORLD_DIELECTRIC = 0.04;
const float WORLD_MIN_ROUGHNESS = 0.0525;
const float WORLD_EXPOSURE = 1.12 / 0.6;
const float WORLD_SRGB_CUTOFF = 0.04045;
const float WORLD_LINEAR_CUTOFF = 0.0031308;
const float WORLD_SRGB_SLOPE = 12.92;
const float WORLD_SRGB_SCALE = 1.055;
const float WORLD_SRGB_OFFSET = 0.055;
const float WORLD_SRGB_POWER = 2.4;
const vec2 WORLD_FRESNEL_EXP = vec2(-5.55473, -6.98316);
const mat3 WORLD_ACES_INPUT = mat3(0.59719, 0.07600, 0.02840, 0.35458, 0.90834, 0.13383, 0.04823, 0.01566, 0.83777);
const mat3 WORLD_ACES_OUTPUT = mat3(1.60475, -0.10208, -0.00327, -0.53108, 1.10813, -0.07276, -0.07367, -0.00605, 1.07602);
const vec2 WORLD_ACES_NUMERATOR = vec2(0.0245786, 0.000090537);
const vec3 WORLD_ACES_DENOMINATOR = vec3(0.983729, 0.4329510, 0.238081);

const float SLAT_DEPTH = 0.045;
const float SLAT_FACE_GAP = 0.001;
const float SLAT_FACE_OFFSET = SLAT_DEPTH * 0.5 + SLAT_FACE_GAP;
const vec3 SLAT_SPLIT = vec3(0.075, 0.31, 0.87);
const vec2 SLAT_ASSEMBLY_TURN = vec2(0.18, 0.84);
const vec2 SLAT_DRIFT = vec2(0.15, 0.86);
const vec2 SLAT_SWAY = vec2(0.12, 0.84);
const vec2 SLAT_SPIN = vec2(0.12, 0.76);
const float SLAT_STAGGER = 0.008;
const float SLAT_SPREAD = 0.24;
const vec2 SLAT_SCATTER_PHASE = vec2(2.35, 1.89);
const vec2 SLAT_SCATTER = vec2(0.11, 0.2);
const vec2 SLAT_TILT = vec2(0.14, 0.085);
const vec2 SLAT_ASSEMBLY_TILT = vec2(-0.17, 0.12);
const vec3 SLAT_ASSEMBLY_LIFT = vec3(0.075, 0.13, 0.18);
const float SLAT_CAMERA_PULL = 0.37;
const vec3 SLAT_FINISH = vec3(0.28, 0.05, 0.32);

vec2 studio_roughness_stop(int idx) {
    if (idx == 0) return vec2(1.0, -2.0);
    if (idx == 1) return vec2(0.8, -1.0);
    if (idx == 2) return vec2(0.4, 2.0);
    if (idx == 3) return vec2(0.305, 3.0);
    return vec2(0.21, 4.0);
}

vec3 world_light_pos(int idx) {
    if (idx == 0) return vec3(-3.0, 5.0, 6.0);
    if (idx == 1) return vec3(5.0, 0.0, 3.0);
    return vec3(0.0, -4.0, 2.0);
}

vec3 world_light_color(int idx) {
    if (idx == 0) return vec3(1.0);
    if (idx == 1) return vec3(0.462077, 0.597202, 1.0);
    return vec3(1.0, 0.871367, 0.610496);
}

float world_light_power(int idx) {
    if (idx == 0) return 4.0;
    if (idx == 1) return 3.0;
    return 2.0;
}

float studio_span(float t, vec2 interval) {
    return clamp((t - interval.x) / (interval.y - interval.x), 0.0, 1.0);
}

float studio_ease(float t) {
    float p = clamp(t, 0.0, 1.0);
    return p < 0.5 ? 4.0 * p * p * p : 1.0 - pow(-2.0 * p + 2.0, 3.0) * 0.5;
}

float studio_half(vec2 bytes) {
    float bits = bytes.x + bytes.y * STUDIO_BYTE_RADIX;
    float exponent = floor(bits / STUDIO_HALF_MANTISSA);
    float mantissa = bits - exponent * STUDIO_HALF_MANTISSA;
    return exponent == 0.0 ? mantissa * exp2(STUDIO_HALF_SUBNORMAL)
        : (1.0 + mantissa / STUDIO_HALF_MANTISSA) * exp2(exponent - STUDIO_HALF_BIAS);
}

vec3 studio_texel(vec2 position) {
    vec2 cell = clamp(position, vec2(0.0), STUDIO_SIZE - 1.0);
    vec2 uv0 = (vec2(cell.x * 2.0, cell.y) + 0.5) / STUDIO_ENV_TEX;
    vec2 uv1 = (vec2(cell.x * 2.0 + 1.0, cell.y) + 0.5) / STUDIO_ENV_TEX;
    vec3 first = floor(texture(studioEnv, uv0).rgb * STUDIO_BYTE_MAX + 0.5);
    vec3 second = floor(texture(studioEnv, uv1).rgb * STUDIO_BYTE_MAX + 0.5);
    return vec3(studio_half(first.xy), studio_half(vec2(first.z, second.x)), studio_half(second.yz));
}

vec3 studio_bilinear(vec2 position) {
    vec2 point = position - 0.5;
    vec2 cell = floor(point);
    vec2 amount = fract(point);
    return mix(
        mix(studio_texel(cell), studio_texel(cell + vec2(1.0, 0.0)), amount.x),
        mix(studio_texel(cell + vec2(0.0, 1.0)), studio_texel(cell + vec2(1.0, 1.0)), amount.x),
        amount.y
    );
}

vec3 studio_cube(vec3 direction, float mip) {
    vec3 size = abs(direction);
    float face;
    vec2 uv;
    if (size.x > size.z && size.x > size.y) {
        face = direction.x > 0.0 ? 0.0 : STUDIO_FACE_ROW;
        uv = vec2(direction.x > 0.0 ? direction.z : -direction.z, direction.y) / size.x;
    } else if (size.y >= size.x && size.y >= size.z) {
        face = direction.y > 0.0 ? 1.0 : STUDIO_FACE_ROW + 1.0;
        uv = vec2(-direction.x, direction.y > 0.0 ? -direction.z : direction.z) / size.y;
    } else {
        face = direction.z > 0.0 ? 2.0 : STUDIO_FACE_ROW + 2.0;
        uv = vec2(direction.z > 0.0 ? -direction.x : direction.x, direction.y) / size.z;
    }
    float filter_level = max(STUDIO_MIN_MIP - mip, 0.0);
    float face_size = exp2(max(mip, STUDIO_MIN_MIP));
    uv = (uv + 1.0) * 0.5 * (face_size - 2.0) + 1.0;
    if (face > 2.0) {
        uv.y += face_size;
        face -= STUDIO_FACE_ROW;
    }
    uv.x += face * face_size + filter_level * STUDIO_FACE_ROW * STUDIO_MIN_TILE;
    uv.y += STUDIO_TILE_STRIDE * (exp2(STUDIO_MAX_MIP) - face_size);
    return studio_bilinear(uv);
}

float studio_mip(float roughness) {
    for (int idx = 1; idx < STUDIO_ROUGHNESS_STOPS; ++idx) {
        vec2 upper = studio_roughness_stop(idx - 1);
        vec2 lower = studio_roughness_stop(idx);
        if (roughness >= lower.x) return mix(upper.y, lower.y, (upper.x - roughness) / (upper.x - lower.x));
    }
    return -2.0 * log2(STUDIO_ROUGHNESS_SCALE * roughness);
}

vec3 studio_radiance(vec3 direction, float roughness) {
    float mip = clamp(studio_mip(roughness), studio_roughness_stop(0).y, STUDIO_MAX_MIP);
    float base = floor(mip);
    vec3 color = studio_cube(direction, base);
    return fract(mip) == 0.0 ? color : mix(color, studio_cube(direction, base + 1.0), fract(mip));
}

vec2 studio_dfg(float dot_view, float roughness) {
    vec4 response = roughness * STUDIO_DFG_LOW + STUDIO_DFG_HIGH;
    float grazing = min(response.x * response.x, exp2(STUDIO_DFG_EXP * dot_view)) * response.x + response.y;
    return STUDIO_DFG_SCALE * grazing + response.zw;
}

vec3 studio_reflection(vec3 normal, vec3 view, float roughness) {
    return studio_radiance(normalize(mix(reflect(-view, normal), normal, roughness * roughness)), roughness);
}

vec3 studio_indirect(vec3 normal, vec3 view, vec3 diffuse, vec3 specular, float roughness) {
    vec2 response = studio_dfg(clamp(dot(normal, view), 0.0, 1.0), roughness);
    vec3 single_scatter = specular * response.x + response.y;
    float missing = 1.0 - response.x - response.y;
    vec3 average = specular + (1.0 - specular) * STUDIO_FRESNEL_AVERAGE;
    vec3 multiple_scatter = single_scatter * average / (1.0 - missing * average) * missing;
    vec3 total = single_scatter + multiple_scatter;
    vec3 residual = diffuse * (1.0 - max(max(total.r, total.g), total.b));
    return studio_reflection(normal, view, roughness) * single_scatter + (multiple_scatter + residual) * studio_radiance(normal, 1.0);
}

vec3 studio_fast_env(vec3 dir, float roughness) {
    float h = dir.y * 0.5 + 0.5;
    vec3 sky = mix(WORLD_GROUND * 0.8, WORLD_SKY * 0.18, smoothstep(0.15, 0.85, h));
    float key = pow(max(dot(dir, normalize(vec3(-0.35, 0.65, 0.65))), 0.0), mix(16.0, 2.0, roughness));
    float fill = pow(max(dot(dir, normalize(vec3(0.7, 0.1, 0.4))), 0.0), mix(10.0, 2.0, roughness));
    return sky + vec3(1.0, 0.96, 0.90) * key * mix(0.32, 0.08, roughness) + vec3(0.48, 0.62, 1.0) * fill * mix(0.16, 0.04, roughness);
}

vec3 studio_indirect_fast(vec3 normal, vec3 view, vec3 diffuse, vec3 specular, float roughness) {
    vec2 response = studio_dfg(clamp(dot(normal, view), 0.0, 1.0), roughness);
    vec3 single_scatter = specular * response.x + response.y;
    vec3 refl = reflect(-view, normal);
    vec3 envSpec = studio_fast_env(normalize(mix(refl, normal, roughness * roughness)), roughness);
    vec3 envDiff = studio_fast_env(normal, 1.0);
    return envSpec * single_scatter + diffuse * (1.0 - single_scatter) * envDiff;
}

float world_ease(float t) {
    float p = clamp(t, 0.0, 1.0);
    return p < 0.5 ? WORLD_EASE_SCALE * pow(p, WORLD_EASE_POWER)
        : 1.0 - pow(-2.0 * p + 2.0, WORLD_EASE_POWER) * 0.5;
}

float world_bell(float t, vec3 interval) {
    return t < interval.y
        ? 1.0 - pow(1.0 - studio_span(t, interval.xy), WORLD_EASE_POWER)
        : 1.0 - world_ease(studio_span(t, interval.yz));
}

mat3 world_rotation(vec3 angle) {
    vec3 co = cos(angle);
    vec3 si = sin(angle);
    mat3 around_x = mat3(1.0, 0.0, 0.0, 0.0, co.x, si.x, 0.0, -si.x, co.x);
    mat3 around_y = mat3(co.y, 0.0, -si.y, 0.0, 1.0, 0.0, si.y, 0.0, co.y);
    mat3 around_z = mat3(co.z, si.z, 0.0, -si.z, co.z, 0.0, 0.0, 0.0, 1.0);
    return around_x * around_y * around_z;
}

vec3 world_ray(vec2 uv, vec2 res) {
    float distance = WORLD_HEIGHT * 0.5 / tan(WORLD_HALF_FOV);
    return normalize(vec3((uv.x - 0.5) * WORLD_HEIGHT * res.x / res.y, (0.5 - uv.y) * WORLD_HEIGHT, -distance));
}

vec4 world_box(vec3 origin, vec3 ray, vec3 half_size) {
    vec3 direction = mix(vec3(-1.0), vec3(1.0), greaterThanEqual(ray, vec3(0.0)));
    vec3 inverse = direction / max(abs(ray), vec3(WORLD_EPSILON));
    vec3 first = (-half_size - origin) * inverse;
    vec3 last = (half_size - origin) * inverse;
    vec3 near_face = min(first, last);
    vec3 far_face = max(first, last);
    float enter = max(max(near_face.x, near_face.y), near_face.z);
    float leave = min(min(far_face.x, far_face.y), far_face.z);
    if (leave < max(enter, WORLD_NEAR)) return vec4(0.0, 0.0, 0.0, WORLD_FAR);
    bool inside = enter < WORLD_NEAR;
    float distance = inside ? leave : enter;
    vec3 face = inside ? far_face : near_face;
    vec3 normal = vec3(0.0);
    if (face.x == distance) normal.x = direction.x;
    else if (face.y == distance) normal.y = direction.y;
    else normal.z = direction.z;
    return vec4(inside ? normal : -normal, distance);
}

float world_plane(vec3 origin, vec3 ray, vec2 size) {
    if (abs(ray.z) < WORLD_EPSILON) return WORLD_FAR;
    float distance = -origin.z / ray.z;
    vec2 p = origin.xy + ray.xy * distance;
    return distance >= WORLD_NEAR && all(lessThanEqual(abs(p), size * 0.5)) ? distance : WORLD_FAR;
}

vec3 world_linear(vec3 color) {
    return mix(pow((color + WORLD_SRGB_OFFSET) / WORLD_SRGB_SCALE, vec3(WORLD_SRGB_POWER)), color / WORLD_SRGB_SLOPE, lessThanEqual(color, vec3(WORLD_SRGB_CUTOFF)));
}

vec3 world_output(vec3 color) {
    vec3 mapped = WORLD_ACES_INPUT * (color * WORLD_EXPOSURE);
    vec3 numerator = mapped * (mapped + WORLD_ACES_NUMERATOR.x) - WORLD_ACES_NUMERATOR.y;
    vec3 denominator = mapped * (WORLD_ACES_DENOMINATOR.x * mapped + WORLD_ACES_DENOMINATOR.y) + WORLD_ACES_DENOMINATOR.z;
    mapped = clamp(WORLD_ACES_OUTPUT * (numerator / denominator), 0.0, 1.0);
    return mix(WORLD_SRGB_SCALE * pow(mapped, vec3(1.0 / WORLD_SRGB_POWER)) - WORLD_SRGB_OFFSET, mapped * WORLD_SRGB_SLOPE, lessThanEqual(mapped, vec3(WORLD_LINEAR_CUTOFF)));
}

vec3 world_light(vec3 normal, vec3 view, vec3 light, vec3 specular, float roughness) {
    vec3 half_direction = normalize(light + view);
    float dot_light = max(dot(normal, light), 0.0);
    float dot_view = max(dot(normal, view), 0.0);
    float dot_half = max(dot(normal, half_direction), 0.0);
    float dot_view_half = max(dot(view, half_direction), 0.0);
    float alpha = roughness * roughness;
    float alpha_squared = alpha * alpha;
    float fresnel = exp2((WORLD_FRESNEL_EXP.x * dot_view_half + WORLD_FRESNEL_EXP.y) * dot_view_half);
    float geometry_light = dot_view * sqrt(alpha_squared + (1.0 - alpha_squared) * dot_light * dot_light);
    float geometry_view = dot_light * sqrt(alpha_squared + (1.0 - alpha_squared) * dot_view * dot_view);
    float visibility = 0.5 / max(geometry_light + geometry_view, WORLD_EPSILON);
    float denominator = dot_half * dot_half * (alpha_squared - 1.0) + 1.0;
    float distribution = alpha_squared / (STUDIO_PI * denominator * denominator);
    return mix(specular, vec3(1.0), fresnel) * visibility * distribution;
}

vec3 world_material(vec3 normal, vec3 view, vec3 color, vec3 finish) {
    vec3 linear = world_linear(color);
    vec3 diffuse = linear * (1.0 - finish.y);
    vec3 specular = mix(vec3(WORLD_DIELECTRIC), linear, finish.y);
    float roughness = max(finish.x, WORLD_MIN_ROUGHNESS);
    vec3 irradiance = mix(WORLD_GROUND, WORLD_SKY, dot(normal, vec3(0.0, 1.0, 0.0)) * 0.5 + 0.5) * WORLD_HEMISPHERE_POWER;
    vec3 shaded = irradiance * diffuse / STUDIO_PI;
    bool hasCoat = finish.z > 0.001;
    vec3 coat = vec3(0.0);
    for (int idx = 0; idx < 3; ++idx) {
        vec3 light = normalize(world_light_pos(idx));
        float dot_light = max(dot(normal, light), 0.0);
        vec3 incident = world_light_color(idx) * world_light_power(idx) * dot_light;
        shaded += incident * (diffuse / STUDIO_PI + world_light(normal, view, light, specular, roughness));
        if (hasCoat) {
            coat += incident * world_light(normal, view, light, vec3(WORLD_DIELECTRIC), WORLD_MIN_ROUGHNESS);
        }
    }
    if (ubuf.useFastIBL > 0.5) {
        shaded += studio_indirect_fast(normal, view, diffuse, specular, roughness);
    } else {
        shaded += studio_indirect(normal, view, diffuse, specular, roughness);
    }
    if (hasCoat) {
        float dot_view = max(dot(normal, view), 0.0);
        vec2 coat_response = studio_dfg(dot_view, WORLD_MIN_ROUGHNESS);
        vec3 coatEnv = (ubuf.useFastIBL > 0.5)
            ? studio_fast_env(normalize(mix(reflect(-view, normal), normal, WORLD_MIN_ROUGHNESS * WORLD_MIN_ROUGHNESS)), WORLD_MIN_ROUGHNESS)
            : studio_reflection(normal, view, WORLD_MIN_ROUGHNESS);
        coat += coatEnv * (WORLD_DIELECTRIC * coat_response.x + coat_response.y);
        float coat_fresnel = mix(WORLD_DIELECTRIC, 1.0, exp2((WORLD_FRESNEL_EXP.x * dot_view + WORLD_FRESNEL_EXP.y) * dot_view));
        return world_output(shaded * (1.0 - finish.z * coat_fresnel) + coat * finish.z);
    }
    return world_output(shaded);
}

void main() {
    float t = ubuf.progress;
    vec2 v_uv = qt_TexCoord0;
    vec2 u_res = max(vec2(ubuf.screenWidth, ubuf.screenHeight), vec2(1.0));

    if (t <= SLAT_SPLIT.x) {
        fragColor = texture(source1, v_uv) * ubuf.qt_Opacity;
        return;
    }
    if (t >= SLAT_SPLIT.z) {
        fragColor = texture(source2, v_uv) * ubuf.qt_Opacity;
        return;
    }

    float fcount = clamp(floor(ubuf.slatCount + 0.5), 4.0, 32.0);
    int count = int(fcount);
    float stagger = SLAT_STAGGER * (11.0 / max(fcount - 1.0, 1.0));
    float width = WORLD_HEIGHT * u_res.x / u_res.y;
    float slat_width = width / fcount;
    float halfW = slat_width * 0.5;
    float halfH = WORLD_HEIGHT * 0.5;
    float halfD = SLAT_FACE_OFFSET + 0.02;
    float boundR2 = halfW * halfW + halfH * halfH + halfD * halfD;

    float split = world_bell(t, SLAT_SPLIT);
    float turn = world_ease(studio_span(t, SLAT_ASSEMBLY_TURN));
    float lift = sin(STUDIO_PI * studio_span(t, SLAT_SPLIT.xz));
    float drift = sin(STUDIO_PI * studio_span(t, SLAT_DRIFT));
    mat3 assembly = world_rotation(vec3(SLAT_ASSEMBLY_TILT.x * lift, STUDIO_PI * turn, SLAT_ASSEMBLY_TILT.y * drift));
    vec3 position = vec3(width * SLAT_ASSEMBLY_LIFT.x * sin(2.0 * STUDIO_PI * studio_span(t, SLAT_SWAY)) * split, SLAT_ASSEMBLY_LIFT.y * lift, SLAT_ASSEMBLY_LIFT.z * lift);
    vec3 camera = vec3(0.0, 0.0, WORLD_HEIGHT * 0.5 / tan(WORLD_HALF_FOV) + SLAT_FACE_OFFSET + SLAT_CAMERA_PULL * split);
    vec3 ray = world_ray(v_uv, u_res);
    vec3 origin = transpose(assembly) * (camera - position);
    vec3 direction = transpose(assembly) * ray;
    float nearest = WORLD_FAR;
    vec3 normal = vec3(0.0);
    vec3 color = ubuf.slatBgColor.rgb;
    bool edge = false;
    for (int idx = 0; idx < 32; ++idx) {
        if (idx >= count) break;
        float slat = float(idx);
        float home = (slat + 0.5) * slat_width - width * 0.5;
        vec3 center = vec3(home * (1.0 + SLAT_SPREAD * split), sin(slat * SLAT_SCATTER_PHASE.x) * SLAT_SCATTER.x * split, sin(slat * SLAT_SCATTER_PHASE.y) * SLAT_SCATTER.y * split);

        // Bounding-sphere early-out before computing per-slat rotation matrices
        vec3 oc = origin - center;
        float b = dot(oc, direction);
        float c = dot(oc, oc) - boundR2;
        if (c > 0.0 && (b > 0.0 || b * b - c < 0.0)) continue;

        float phase = (slat - (fcount - 1.0) * 0.5) / max(fcount - 1.0, 1.0);
        float spin = world_ease(studio_span(t, SLAT_SPIN + slat * stagger));
        mat3 rotation = world_rotation(vec3(phase * SLAT_TILT.x * split, 2.0 * STUDIO_PI * spin, phase * SLAT_TILT.y * split));
        vec3 local_origin = transpose(rotation) * oc;
        vec3 local_ray = transpose(rotation) * direction;
        vec4 body = world_box(local_origin, local_ray, vec3(slat_width, WORLD_HEIGHT, SLAT_DEPTH) * 0.5);
        if (body.w < nearest) {
            nearest = body.w;
            normal = assembly * rotation * body.xyz;
            edge = true;
        }
        float side = local_ray.z < 0.0 ? 1.0 : -1.0;
        float face = world_plane(local_origin - vec3(0.0, 0.0, side * SLAT_FACE_OFFSET), local_ray, vec2(slat_width, WORLD_HEIGHT));
        if (face < nearest) {
            nearest = face;
            vec2 hit = local_origin.xy + local_ray.xy * face;
            vec2 uv = clamp(vec2((slat + hit.x / slat_width + 0.5) / fcount, 0.5 - hit.y / WORLD_HEIGHT), vec2(0.0), vec2(1.0));
            color = side > 0.0 ? texture(source1, uv).rgb : texture(source2, vec2(1.0 - uv.x, uv.y)).rgb;
            edge = false;
        }
    }
    if (edge) color = world_material(normal, -ray, ubuf.slatEdgeColor.rgb, SLAT_FINISH);
    fragColor = vec4(color, 1.0) * ubuf.qt_Opacity;
}
