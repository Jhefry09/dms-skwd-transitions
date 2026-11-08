// ===== wp_cosmic_vortex.frag =====
// Cosmic Singularity & Gravitational Wormhole Transition for DankMaterialShell
#version 450

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(binding = 1) uniform sampler2D source1;  // Fondo saliente
layout(binding = 2) uniform sampler2D source2;  // Fondo entrante

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float progress;       // 0.0 a 1.0
    float twistStrength;  // Intensidad del remolino (default: 8.0)
    float chromatic;      // Separación espectral prismática (default: 1.0)

    float fillMode;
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
    else {
        transformedUV = uv;
    }

    return transformedUV;
}

vec4 samplePrismatic(sampler2D tex, vec2 uv, vec2 dir, float offset, float imgW, float imgH) {
    vec2 uvR = calculateUV(clamp(uv + dir * offset * 1.35, vec2(0.0), vec2(1.0)), imgW, imgH);
    vec2 uvG = calculateUV(clamp(uv + dir * offset * 1.00, vec2(0.0), vec2(1.0)), imgW, imgH);
    vec2 uvB = calculateUV(clamp(uv + dir * offset * 0.65, vec2(0.0), vec2(1.0)), imgW, imgH);

    float r = texture(tex, uvR).r;
    float g = texture(tex, uvG).g;
    float b = texture(tex, uvB).b;
    float a = texture(tex, uvG).a;

    return vec4(r, g, b, a);
}

void main() {
    vec2 uv = qt_TexCoord0;
    float p = clamp(ubuf.progress, 0.0, 1.0);

    // Curva física de aceleración y desaceleración
    float t = p * p * (3.0 - 2.0 * p);

    float aspect = ubuf.screenWidth / max(ubuf.screenHeight, 1.0);
    vec2 center = vec2(0.5, 0.5);

    // Coordenadas relativas al centro con corrección de aspecto
    vec2 delta = uv - center;
    vec2 deltaAspect = vec2(delta.x * aspect, delta.y);
    float dist = length(deltaAspect);
    float angle = atan(deltaAspect.y, deltaAspect.x);

    // Vector de dirección normalizado desde el vórtice
    vec2 dir = dist > 0.0001 ? normalize(delta) : vec2(0.0);

    // 1. Remolino Gravitacional (Torsión angular espacio-temporal)
    float bell = sin(p * 3.14159265);
    float twistMax = (ubuf.twistStrength > 0.0 ? ubuf.twistStrength : 8.0) * bell;
    float twist = twistMax * exp(-dist * 2.2);

    float twistedAngle = angle + twist;
    vec2 twistedDir = vec2(cos(twistedAngle) / aspect, sin(twistedAngle));

    // 2. Lente Gravitacional (Distorsión radial por agujero de gusano)
    float pull = bell * 0.35 * exp(-dist * 3.5);
    vec2 warpedUV = center + twistedDir * (dist - pull);

    // 3. Onda de Choque de Apertura Cósmica
    float waveSpeed = p * 1.6;
    float waveDist = abs(dist - waveSpeed);
    float shockwave = sin(clamp((dist - waveSpeed) * 30.0, -3.14159, 3.14159)) * 0.045 * (1.0 - p);
    if (dist > waveSpeed) {
        shockwave = 0.0;
    }
    warpedUV += dir * shockwave;

    // 4. Dispersión Espectral Prismática (Cromática)
    float chromaAmount = (0.025 * bell + abs(shockwave) * 0.5) * (ubuf.chromatic > 0.0 ? ubuf.chromatic : 1.0);

    // 5. Muestreo de ambos fondos con distorsión prismática
    vec4 colA = samplePrismatic(source1, warpedUV, dir, chromaAmount, ubuf.imageWidth1, ubuf.imageHeight1);
    vec4 colB = samplePrismatic(source2, warpedUV, -dir, chromaAmount, ubuf.imageWidth2, ubuf.imageHeight2);

    // 6. Transición del horizonte de sucesos (el nuevo universo se expande desde el centro)
    float horizonRadius = p * 1.45;
    float horizonEdge = 0.12;
    float mask = smoothstep(horizonRadius - horizonEdge, horizonRadius + horizonEdge, dist);

    vec4 mixedColor = mix(colB, colA, mask);

    // 7. Corona de Energía y Resplandor de Acresción (Anillo de Einstein)
    float ring1 = exp(-abs(dist - horizonRadius) * 22.0) * bell * 1.8;
    float ring2 = exp(-abs(dist - waveSpeed) * 35.0) * (1.0 - p) * 1.4;

    // Gradiente térmico estelar: violeta cósmico -> cian eléctrico -> dorado estelar
    vec3 glowColor = mix(vec3(0.55, 0.2, 1.0), vec3(0.1, 0.85, 1.0), p);
    glowColor = mix(glowColor, vec3(1.0, 0.7, 0.2), ring1 * 0.5);

    mixedColor.rgb += glowColor * (ring1 + ring2);

    fragColor = mixedColor * ubuf.qt_Opacity;
}
