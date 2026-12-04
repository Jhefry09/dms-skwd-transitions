// ===== wp_glitch.frag =====
// Digital Glitch, Slice Displace & Chromatic Aberration Transition for DankMaterialShell
#version 450

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(binding = 1) uniform sampler2D source1;  // Current wallpaper
layout(binding = 2) uniform sampler2D source2;  // Next wallpaper

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float progress;      // Transition progress (0.0 to 1.0)
    float glitchScale;   // Jitter magnitude (default: 1.0)
    float chromatic;     // Color channel separation (default: 1.0)

    float fillMode;      // 0=stretch, 1=fit, 2=crop, 3=tile, 4=tileV, 5=tileH, 6=pad
    float imageWidth1;
    float imageHeight1;
    float imageWidth2;
    float imageHeight2;
    float screenWidth;
    float screenHeight;
    float glitchRows;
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

float hash2(vec2 p) {
    return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

void main() {
    vec2 uv = qt_TexCoord0;
    float p = clamp(ubuf.progress, 0.0, 1.0);
    float peak = sin(p * 3.14159265); // Glitch peaks in the middle

    // Scanline row slice jitter
    float rows = clamp(ubuf.glitchRows, 8.0, 96.0);
    float rowIdx = floor(uv.y * rows);
    float jitter = (hash2(vec2(rowIdx, floor(p * 18.0))) - 0.5) * 2.0;
    float shiftAmount = jitter * 0.075 * peak * max(ubuf.glitchScale, 0.0);

    vec2 shiftedUv = vec2(clamp(uv.x + shiftAmount, 0.0, 1.0), uv.y);

    // Chromatic aberration split vector
    float split = 0.018 * peak * max(ubuf.chromatic, 0.0);
    vec2 uvR = vec2(clamp(shiftedUv.x + split, 0.0, 1.0), shiftedUv.y);
    vec2 uvG = shiftedUv;
    vec2 uvB = vec2(clamp(shiftedUv.x - split, 0.0, 1.0), shiftedUv.y);

    // Sample chromatic channels from both sources
    vec4 col1R = sampleWithFillMode(source1, uvR, ubuf.imageWidth1, ubuf.imageHeight1);
    vec4 col1G = sampleWithFillMode(source1, uvG, ubuf.imageWidth1, ubuf.imageHeight1);
    vec4 col1B = sampleWithFillMode(source1, uvB, ubuf.imageWidth1, ubuf.imageHeight1);

    vec4 col2R = sampleWithFillMode(source2, uvR, ubuf.imageWidth2, ubuf.imageHeight2);
    vec4 col2G = sampleWithFillMode(source2, uvG, ubuf.imageWidth2, ubuf.imageHeight2);
    vec4 col2B = sampleWithFillMode(source2, uvB, ubuf.imageWidth2, ubuf.imageHeight2);

    // Dynamic digital block wipe threshold
    float noiseBlock = hash2(vec2(floor(uv.x * 16.0), rowIdx));
    float mixT = step(noiseBlock, p);

    vec3 finalRgb;
    if (mixT > 0.5) {
        finalRgb = vec3(col2R.r, col2G.g, col2B.b);
    } else {
        finalRgb = vec3(col1R.r, col1G.g, col1B.b);
    }

    // Subtle horizontal scanline effect during peak
    float scanline = sin(uv.y * ubuf.screenHeight * 1.5) * 0.08 * peak;
    finalRgb -= scanline;

    fragColor = vec4(clamp(finalRgb, 0.0, 1.0), 1.0) * ubuf.qt_Opacity;
}
