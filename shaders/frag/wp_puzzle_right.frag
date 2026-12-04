// ===== wp_puzzle_right.frag =====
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
const vec2 gridSize = vec2(4.0, 4.0);
const float pause = 0.1;
const float dividerWidth = 0.005;
float rand(vec2 co) {
    return fract(sin(dot(co, vec2(12.9898, 78.233))) * 43758.5453);
}
float getDelta(vec2 p) {
    vec2 rectangleSize = 1.0 / gridSize;
    vec2 rectanglePos = floor(gridSize * p);
    float top = rectangleSize.y * (rectanglePos.y + 1.0);
    float bottom = rectangleSize.y * rectanglePos.y;
    float left = rectangleSize.x * rectanglePos.x;
    float right = rectangleSize.x * (rectanglePos.x + 1.0);
    float minX = min(abs(p.x - left), abs(p.x - right));
    float minY = min(abs(p.y - top), abs(p.y - bottom));
    return min(minX, minY);
}
void main() {
    vec2 uv = qt_TexCoord0;
    float prog = clamp(ubuf.progress, 0.0, 1.0);
    vec4 bg = vec4(ubuf.tintColor.rgb, 1.0);
    if (prog < pause) {
        float currentProg = prog / pause;
        float a = getDelta(uv) < dividerWidth ? (1.0 - currentProg) : 1.0;
        fragColor = mix(bg, texture(source1, uv), a) * ubuf.qt_Opacity;
    } else if (prog < 1.0 - pause) {
        if (getDelta(uv) < dividerWidth) {
            fragColor = bg * ubuf.qt_Opacity;
            return;
        }
        float currentProg = (prog - pause) / (1.0 - pause * 2.0);
        vec2 rectanglePos = floor(gridSize * uv);
        float r = rand(rectanglePos) - 0.1;
        float cp = smoothstep(0.0, 1.0 - r, currentProg);
        float rectangleSize = 1.0 / gridSize.x;
        float delta = rectanglePos.x * rectangleSize;
        float offset = rectangleSize * 0.5 + delta;
        float halfSpan = max(abs(cp - 0.5), 0.001);
        vec2 p = uv;
        p.x = clamp((p.x - offset) / halfSpan * 0.5 + offset, 0.0, 1.0);
        vec4 a = texture(source1, p);
        vec4 b = texture(source2, p);
        float s = step(abs(gridSize.x * (uv.x - delta) - 0.5), abs(cp - 0.5));
        vec3 tileCol = mix(b.rgb, a.rgb, step(cp, 0.5));
        fragColor = vec4(mix(bg.rgb, tileCol, s), 1.0) * ubuf.qt_Opacity;
    } else {
        float currentProg = (prog - 1.0 + pause) / pause;
        float a = getDelta(uv) < dividerWidth ? currentProg : 1.0;
        fragColor = mix(bg, texture(source2, uv), a) * ubuf.qt_Opacity;
    }
}
