// ===== wp_drawing.frag =====
// Progressive Lineart & Watercolor Drawing Reveal Transition for DankMaterialShell
#version 450

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(binding = 1) uniform sampler2D source1;  // Current wallpaper
layout(binding = 2) uniform sampler2D source2;  // Next wallpaper

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float progress;      // Transition progress (0.0 to 1.0)
    float inkDensity;    // Stroke thickness & density (default: 1.0)
    float paperShade;    // Paper tone: 0.0=pure white, 1.0=dark sketchbook (default: 0.05)

    float fillMode;      // 0=stretch, 1=fit, 2=crop, 3=tile, 4=tileV, 5=tileH, 6=pad
    float imageWidth1;
    float imageHeight1;
    float imageWidth2;
    float imageHeight2;
    float screenWidth;
    float screenHeight;
    vec4 fillColor;
} ubuf;

vec2 calculateUV(vec2 uv, float imgWidth, float imgHeight) {
    vec2 transformedUV = uv;

    if (ubuf.fillMode < 0.5) {
        transformedUV = uv;
    }
    else if (ubuf.fillMode < 1.5) {
        float scale = min(ubuf.screenWidth / imgWidth, ubuf.screenHeight / imgHeight);
        vec2 scaledImageSize = vec2(imgWidth, imgHeight) * scale;
        vec2 offset = (vec2(ubuf.screenWidth, ubuf.screenHeight) - scaledImageSize) * 0.5;
        vec2 screenPixel = uv * vec2(ubuf.screenWidth, ubuf.screenHeight);
        vec2 imagePixel = (screenPixel - offset) / scale;
        transformedUV = imagePixel / vec2(imgWidth, imgHeight);
    }
    else if (ubuf.fillMode < 2.5) {
        float scale = max(ubuf.screenWidth / imgWidth, ubuf.screenHeight / imgHeight);
        vec2 scaledImageSize = vec2(imgWidth, imgHeight) * scale;
        vec2 offset = (scaledImageSize - vec2(ubuf.screenWidth, ubuf.screenHeight)) / scaledImageSize;
        transformedUV = uv * (vec2(1.0) - offset) + offset * 0.5;
    }
    else if (ubuf.fillMode < 3.5) {
        transformedUV = fract(uv * vec2(ubuf.screenWidth, ubuf.screenHeight) / vec2(imgWidth, imgHeight));
    }
    else if (ubuf.fillMode < 4.5) {
        vec2 tileUV = uv * vec2(ubuf.screenWidth, ubuf.screenHeight) / vec2(imgWidth, imgHeight);
        transformedUV = vec2(uv.x, fract(tileUV.y));
    }
    else if (ubuf.fillMode < 5.5) {
        vec2 tileUV = uv * vec2(ubuf.screenWidth, ubuf.screenHeight) / vec2(imgWidth, imgHeight);
        transformedUV = vec2(fract(tileUV.x), uv.y);
    }
    else {
        vec2 screenPixel = uv * vec2(ubuf.screenWidth, ubuf.screenHeight);
        vec2 imageOffset = (vec2(ubuf.screenWidth, ubuf.screenHeight) - vec2(imgWidth, imgHeight)) * 0.5;
        vec2 imagePixel = screenPixel - imageOffset;
        transformedUV = imagePixel / vec2(imgWidth, imgHeight);
    }

    return transformedUV;
}

vec4 sampleWithFillMode(sampler2D tex, vec2 uv, float imgWidth, float imgHeight) {
    vec2 transformedUV = calculateUV(uv, imgWidth, imgHeight);

    if (ubuf.fillMode >= 2.5 && ubuf.fillMode <= 5.5) {
        return texture(tex, transformedUV);
    }

    if (transformedUV.x < 0.0 || transformedUV.x > 1.0 ||
        transformedUV.y < 0.0 || transformedUV.y > 1.0) {
        return ubuf.fillColor;
    }

    return texture(tex, transformedUV);
}

float getLuminance(vec3 rgb) {
    return dot(rgb, vec3(0.299, 0.587, 0.114));
}

// Procedural multi-directional Sobel edge filter on source2
float computeEdge(vec2 uv) {
    vec2 step = vec2(1.0 / max(ubuf.screenWidth, 1.0), 1.0 / max(ubuf.screenHeight, 1.0)) * 1.5;

    float t1 = getLuminance(sampleWithFillMode(source2, uv + vec2(-step.x, -step.y), ubuf.imageWidth2, ubuf.imageHeight2).rgb);
    float t2 = getLuminance(sampleWithFillMode(source2, uv + vec2(0.0, -step.y), ubuf.imageWidth2, ubuf.imageHeight2).rgb);
    float t3 = getLuminance(sampleWithFillMode(source2, uv + vec2(step.x, -step.y), ubuf.imageWidth2, ubuf.imageHeight2).rgb);
    float m1 = getLuminance(sampleWithFillMode(source2, uv + vec2(-step.x, 0.0), ubuf.imageWidth2, ubuf.imageHeight2).rgb);
    float m3 = getLuminance(sampleWithFillMode(source2, uv + vec2(step.x, 0.0), ubuf.imageWidth2, ubuf.imageHeight2).rgb);
    float b1 = getLuminance(sampleWithFillMode(source2, uv + vec2(-step.x, step.y), ubuf.imageWidth2, ubuf.imageHeight2).rgb);
    float b2 = getLuminance(sampleWithFillMode(source2, uv + vec2(0.0, step.y), ubuf.imageWidth2, ubuf.imageHeight2).rgb);
    float b3 = getLuminance(sampleWithFillMode(source2, uv + vec2(step.x, step.y), ubuf.imageWidth2, ubuf.imageHeight2).rgb);

    float gx = (t3 + 2.0 * m3 + b3) - (t1 + 2.0 * m1 + b1);
    float gy = (b1 + 2.0 * b2 + b3) - (t1 + 2.0 * t2 + t3);

    return clamp(sqrt(gx * gx + gy * gy) * 2.8 * (ubuf.inkDensity > 0.0 ? ubuf.inkDensity : 1.0), 0.0, 1.0);
}

void main() {
    vec2 uv = qt_TexCoord0;
    float p = clamp(ubuf.progress, 0.0, 1.0);

    vec4 color1 = sampleWithFillMode(source1, uv, ubuf.imageWidth1, ubuf.imageHeight1);
    vec4 color2 = sampleWithFillMode(source2, uv, ubuf.imageWidth2, ubuf.imageHeight2);

    // Dynamic paper backdrop tone
    vec3 paper = mix(vec3(0.96, 0.95, 0.92), vec3(0.12, 0.12, 0.13), ubuf.paperShade);

    // Compute edge stroke intensity
    float edge = computeEdge(uv);

    // Phase 1 (p from 0.0 to 0.45): Fade source1 into sketch canvas while ink lines are drawn
    float sketchProgress = clamp(p / 0.45, 0.0, 1.0);
    float canvasFade = smoothstep(0.0, 0.35, p);
    vec3 baseCanvas = mix(color1.rgb, paper, canvasFade);

    // Progressive stroke threshold reveal
    float strokeCutoff = 1.0 - sketchProgress * 0.98;
    float inkStroke = smoothstep(strokeCutoff, strokeCutoff + 0.12, edge);

    vec3 inkColor = mix(vec3(0.08, 0.08, 0.1), vec3(0.9, 0.9, 0.95), ubuf.paperShade);
    vec3 sketchComposite = mix(baseCanvas, inkColor, inkStroke);

    // Phase 2 (p from 0.45 to 1.0): Watercolor bloom wash reveals full photo
    float colorBloom = smoothstep(0.40, 0.98, p);
    vec3 finalRgb = mix(sketchComposite, color2.rgb, colorBloom);

    fragColor = vec4(clamp(finalRgb, 0.0, 1.0), 1.0) * ubuf.qt_Opacity;
}
