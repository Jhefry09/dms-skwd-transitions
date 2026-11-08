// ===== wp_sunlit_arcade.frag =====
// Cinematic Volumetric Light Rays & Sunlit Bloom Transition for DankMaterialShell
#version 450

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(binding = 1) uniform sampler2D source1;  // Current wallpaper
layout(binding = 2) uniform sampler2D source2;  // Next wallpaper

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float progress;      // Transition progress (0.0 to 1.0)
    float rayIntensity;  // Volumetric beam intensity (default: 1.0)
    float raySpeed;      // Sweep rotation speed (default: 1.0)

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

// Pseudo-random noise for light ray variations
float hash(float n) {
    return fract(sin(n) * 43758.5453123);
}

void main() {
    vec2 uv = qt_TexCoord0;
    float p = clamp(ubuf.progress, 0.0, 1.0);

    vec4 color1 = sampleWithFillMode(source1, uv, ubuf.imageWidth1, ubuf.imageHeight1);
    vec4 color2 = sampleWithFillMode(source2, uv, ubuf.imageWidth2, ubuf.imageHeight2);

    // Sun source position (top center-left moving slightly across)
    vec2 sunPos = vec2(0.3 + p * 0.4, -0.1);
    vec2 rayVec = uv - sunPos;
    float dist = length(rayVec);
    float angle = atan(rayVec.y, rayVec.x);

    // Volumetric ray harmonics
    float beams = sin(angle * 14.0 + p * 4.0) * 0.5 + 0.5;
    beams += sin(angle * 27.0 - p * 6.0) * 0.3;
    beams += sin(angle * 53.0 + p * 8.0) * 0.2;
    beams = clamp(beams, 0.0, 1.0);

    // Distance attenuation and smooth bloom bell-curve
    float rayFalloff = smoothstep(1.8, 0.1, dist);
    float bloomPhase = sin(p * 3.14159265); // Peaks at p=0.5
    float totalRays = beams * rayFalloff * bloomPhase * (ubuf.rayIntensity > 0.0 ? ubuf.rayIntensity : 1.0);

    // Light color: warm golden-amber sunlight
    vec3 sunColor = vec3(1.0, 0.92, 0.78);

    // Standard blend with exponential exposure peak
    float mixFactor = smoothstep(0.15, 0.85, p);
    vec3 mixedImg = mix(color1.rgb, color2.rgb, mixFactor);

    // Additive volumetric light wash
    vec3 finalRgb = mixedImg + sunColor * (totalRays * 1.35 + pow(bloomPhase, 2.2) * 0.45);

    fragColor = vec4(clamp(finalRgb, 0.0, 1.0), 1.0) * ubuf.qt_Opacity;
}
