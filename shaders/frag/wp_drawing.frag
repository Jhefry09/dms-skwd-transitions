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
    float originX;       // Normalized X center of drawing & watercolor origin (0.0 - 1.0)
    float originY;       // Normalized Y center of drawing & watercolor origin (0.0 - 1.0)
    float unused1;
    float unused2;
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
    vec2 step = vec2(1.0 / max(ubuf.screenWidth, 1.0), 1.0 / max(ubuf.screenHeight, 1.0)) * 1.35;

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

    return clamp(sqrt(gx * gx + gy * gy) * 3.4 * (ubuf.inkDensity > 0.0 ? ubuf.inkDensity : 1.0), 0.0, 1.0);
}

// Pseudo-random 2D hash
float hash(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

// 2D Value Noise with Hermite smooth interpolation
float noise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);

    float a = hash(i);
    float b = hash(i + vec2(1.0, 0.0));
    float c = hash(i + vec2(0.0, 1.0));
    float d = hash(i + vec2(1.0, 1.0));

    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// Fractal Brownian Motion (FBM) for organic fluid / paper fiber roughness
float fbm(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 rot = mat2(0.8, 0.6, -0.6, 0.8);
    for (int i = 0; i < 4; ++i) {
        v += a * noise(p);
        p = rot * p * 2.02 + vec2(17.13, 23.71);
        a *= 0.5;
    }
    return v;
}

void main() {
    vec2 uv = qt_TexCoord0;
    float p = clamp(ubuf.progress, 0.0, 1.0);

    vec4 color1 = sampleWithFillMode(source1, uv, ubuf.imageWidth1, ubuf.imageHeight1);
    vec4 color2 = sampleWithFillMode(source2, uv, ubuf.imageWidth2, ubuf.imageHeight2);

    // Focal origin point for drawing and watercolor bloom
    vec2 origin = vec2(
        (ubuf.originX > 0.001 && ubuf.originX < 0.999) ? ubuf.originX : 0.5,
        (ubuf.originY > 0.001 && ubuf.originY < 0.999) ? ubuf.originY : 0.4
    );

    // Screen aspect-ratio corrected distance from origin
    float aspect = ubuf.screenWidth / max(ubuf.screenHeight, 1.0);
    vec2 delta = (uv - origin) * vec2(aspect, 1.0);
    float dist = length(delta);
    float theta = atan(delta.y, delta.x);

    // Dynamic sketchbook paper backdrop tone with subtle tactile fiber grain
    vec3 paperTone = mix(vec3(0.95, 0.93, 0.89), vec3(0.14, 0.14, 0.15), ubuf.paperShade);
    float paperGrain = (noise(uv * 180.0) - 0.5) * 0.035;
    vec3 paper = clamp(paperTone + vec3(paperGrain), 0.0, 1.0);

    // Phase 0: Smooth fade from old wallpaper into sketchbook canvas (p: 0.0 -> 0.08)
    float canvasFade = smoothstep(0.0, 0.08, p);
    vec3 baseCanvas = mix(color1.rgb, paper, canvasFade);

    // Compute edge stroke intensity
    float edge = computeEdge(uv);

    // Phase 1: Progressive sketching from origin outward (p: 0.06 -> 0.55)
    float sketchProgress = clamp((p - 0.06) / 0.49, 0.0, 1.0);

    // Balanced procedural stroke ordering:
    // 1. Radial expansion from focal point
    float d_spread = clamp(dist / 1.05, 0.0, 1.0);
    // 2. Continuous angular sweep around origin
    float angle_norm = (theta / 3.14159265) * 0.5 + 0.5;
    // 3. Multi-frequency stroke clustering (creates organic hand-drawn groupings)
    float n1 = sin(uv.x * 24.0 + cos(uv.y * 18.0)) * 0.5 + 0.5;
    float n2 = sin(uv.y * 32.0 + sin(uv.x * 20.0)) * 0.5 + 0.5;
    float strokeCluster = n1 * 0.5 + n2 * 0.5;

    // Combined reveal order, normalized to span 0.0 to 1.0 smoothly
    float rawOrder = d_spread * 0.50 + angle_norm * 0.25 + strokeCluster * 0.25;
    float strokeOrder = clamp((rawOrder - 0.22) / 0.55, 0.0, 1.0);

    // Stroke reveal: progressively introduces strokes as sketchProgress advances
    float strokeLead = smoothstep(strokeOrder + 0.05, strokeOrder - 0.02, sketchProgress);
    float inkStroke = smoothstep(0.16, 0.55, edge) * strokeLead;

    // Ink pigment color: graphite / warm charcoal
    vec3 inkColor = mix(vec3(0.10, 0.09, 0.12), vec3(0.88, 0.88, 0.93), ubuf.paperShade);
    vec3 sketchComposite = mix(baseCanvas, inkColor, inkStroke * 0.92);

    // Phase 2: Watercolor wash spreading from origin point outward (p: 0.55 -> 0.92)
    float paintProgress = clamp((p - 0.55) / 0.37, 0.0, 1.0);

    // Maximum distance across canvas from origin point
    float maxPaintRadius = 1.65;
    float currentPaintRadius = paintProgress * maxPaintRadius;

    // Organic watercolor capillary bleeding along paper fibers
    float bleedRoughness = fbm(uv * 12.0) * 0.14 + fbm(uv * 28.0) * 0.05;
    float bleedDist = dist + bleedRoughness;

    // Paint coverage mask: 0 outside puddle, 1 inside wet watercolor wash
    float paintMask = smoothstep(currentPaintRadius + 0.04, currentPaintRadius - 0.015, bleedDist);

    // Wet-edge pigment accumulation ring (darker capillary edge along advancing front)
    float frontDist = abs(bleedDist - currentPaintRadius);
    float wetEdge = smoothstep(0.04, 0.0, frontDist) * paintMask * smoothstep(0.0, 0.15, paintProgress);

    // Realistic watercolor layering:
    vec3 paintRgb = color2.rgb;
    // Darken wet capillary edge
    paintRgb = mix(paintRgb, paintRgb * 0.62, wetEdge * 0.75);
    // Under the watercolor wash, ink lines remain artistically visible
    paintRgb = mix(paintRgb, inkColor * 0.6 + paintRgb * 0.4, inkStroke * 0.55);

    // Composite watercolor wash over the sketch canvas
    vec3 withWatercolor = mix(sketchComposite, paintRgb, paintMask);

    // Phase 3: Final pristine finish into full wallpaper image (p: 0.92 -> 1.0)
    float finalResolve = smoothstep(0.92, 0.99, p);
    vec3 finalRgb = mix(withWatercolor, color2.rgb, finalResolve);

    fragColor = vec4(clamp(finalRgb, 0.0, 1.0), 1.0) * ubuf.qt_Opacity;
}
