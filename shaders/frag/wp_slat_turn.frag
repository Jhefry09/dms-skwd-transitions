// ===== wp_slat_turn.frag =====
// Realistic 3D Rotating Slat Transition with Antialiasing, Physical Lighting & Shadows
#version 450

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(binding = 1) uniform sampler2D source1;  // Current wallpaper
layout(binding = 2) uniform sampler2D source2;  // Next wallpaper

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float progress;      // Transition progress (0.0 to 1.0)
    float slatCount;     // Number of vertical slats (default: 16.0)
    float stagger;       // Delay wave factor across slats (0.0 to 0.5, default: 0.35)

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

void main() {
    vec2 uv = qt_TexCoord0;
    float count = ubuf.slatCount > 1.0 ? ubuf.slatCount : 16.0;
    float waveStagger = clamp(ubuf.stagger > 0.0 ? ubuf.stagger : 0.35, 0.0, 0.7);

    // Identificar tablilla y coordenada local
    float slatFloatIdx = floor(uv.x * count);
    float localX = fract(uv.x * count); // 0.0 a 1.0

    // Onda progresiva a través de la pantalla
    float normIdx = slatFloatIdx / count;
    float slatStart = normIdx * waveStagger;
    float slatDuration = 1.0 - waveStagger;
    float localProgress = clamp((ubuf.progress - slatStart) / slatDuration, 0.0, 1.0);

    // Easing suave con aceleración y desaceleración orgánica
    float t = localProgress * localProgress * (3.0 - 2.0 * localProgress);
    float angle = t * 3.14159265; // 0 a PI (180 grados)
    float cosA = cos(angle);
    float sinA = sin(angle);

    // Grosor físico simulado de la tablilla
    float thickness = 0.035;

    // Proyección con perspectiva 3D
    float centeredX = localX - 0.5;
    float denom = abs(cosA) > 0.002 ? cosA : (cosA >= 0.0 ? 0.002 : -0.002);
    float projectedDist = centeredX / denom;

    // Borde suavizado con antialiasing de derivada (fwidth)
    float aaSpan = fwidth(projectedDist) * 1.5;
    float slatMask = 1.0 - smoothstep(0.5 - aaSpan, 0.5 + aaSpan, abs(projectedDist));

    // Vector de luz direccional en 3D (desde arriba a la izquierda hacia adentro)
    vec3 lightDir = normalize(vec3(-0.45, 0.6, 0.75));
    vec3 viewDir = vec3(0.0, 0.0, 1.0);

    // Normal de la cara frontal/trasera rotada
    vec3 normal = vec3(sinA * (cosA >= 0.0 ? 1.0 : -1.0), 0.0, abs(cosA));
    float diff = max(dot(normal, lightDir), 0.0);
    vec3 halfDir = normalize(lightDir + viewDir);
    float spec = pow(max(dot(normal, halfDir), 0.0), 24.0) * 0.35;
    float lighting = mix(0.42, 1.08, diff) + spec;

    // Fondo: nueva imagen revelándose detrás
    vec4 bg = sampleWithFillMode(source2, uv, ubuf.imageWidth2, ubuf.imageHeight2);

    // Sombra arrojada de la tablilla sobre el fondo y tablillas vecinas
    float shadowOffset = sinA * 0.22;
    float shadowDist = abs(localX - 0.5 - shadowOffset);
    float castShadow = smoothstep(0.0, 0.42, shadowDist);
    bg.rgb *= mix(0.40, 1.0, castShadow);

    vec4 slatColor;
    if (cosA >= 0.0) {
        // Cara frontal (fondo saliente)
        float faceU = (slatFloatIdx + (projectedDist + 0.5)) / count;
        slatColor = sampleWithFillMode(source1, vec2(faceU, uv.y), ubuf.imageWidth1, ubuf.imageHeight1);
    } else {
        // Cara trasera (fondo entrante)
        float backU = (slatFloatIdx + (0.5 - projectedDist)) / count;
        slatColor = sampleWithFillMode(source2, vec2(backU, uv.y), ubuf.imageWidth2, ubuf.imageHeight2);
    }

    // Aplicar iluminación física y oclusión en los bordes de la tablilla
    float edgeShadow = smoothstep(0.5, 0.35, abs(projectedDist));
    slatColor.rgb *= lighting * mix(0.72, 1.0, edgeShadow);

    // Resaltado de bisel en los bordes de la madera/tablilla
    float bevelRim = smoothstep(0.40, 0.49, abs(projectedDist)) * sinA * 0.28;
    slatColor.rgb += vec3(bevelRim);

    // Composición final antialiasada entre tablilla y fondo
    vec4 finalColor = mix(bg, slatColor, slatMask);
    fragColor = finalColor * ubuf.qt_Opacity;
}
