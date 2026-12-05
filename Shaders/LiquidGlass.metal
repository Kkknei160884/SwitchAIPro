#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Rounded-rectangle / superellipse signed distance field
static inline float roundedRectSDF(float2 p, float2 halfSize, float radius) {
    float2 q = abs(p) - halfSize + radius;
    return length(max(q, 0.0f)) + min(max(q.x, q.y), 0.0f) - radius;
}

static inline float2 roundedRectNormal(float2 p, float2 halfSize, float radius) {
    float eps = 0.75f;
    float dx = roundedRectSDF(p + float2(eps, 0.0f), halfSize, radius) -
               roundedRectSDF(p - float2(eps, 0.0f), halfSize, radius);
    float dy = roundedRectSDF(p + float2(0.0f, eps), halfSize, radius) -
               roundedRectSDF(p - float2(0.0f, eps), halfSize, radius);
    float len = max(length(float2(dx, dy)), 0.0001f);
    return float2(dx, dy) / len;
}

// Glisse-inspired Liquid Glass Layer Effect:
// Convex bevel refraction + subtle RGB chromatic dispersion + 45-degree key/fill rim specular
[[ stitchable ]] half4 liquidGlassRefract(
    float2 position,
    SwiftUI::Layer layer,
    float2 size,
    float cornerRadius,
    float bevelDepth,
    float bendStrength,
    float dispersion,
    float rimShine,
    float2 pointerPos,
    float isDark
) {
    float2 halfSize = size * 0.5f;
    float2 centered = position - halfSize;
    float r = min(cornerRadius, min(halfSize.x, halfSize.y));
    float edge = roundedRectSDF(centered, halfSize, r);

    if (edge > 0.5f) {
        return half4(0.0h);
    }

    float2 normalOut = roundedRectNormal(centered, halfSize, r);

    // Convex quarter-circle bevel pull profile from Glisse
    float x = clamp(-edge / max(bevelDepth, 1.0f), 0.0f, 1.0f);
    float pull = bendStrength * (1.0f - sqrt(max(0.0f, (2.0f - x) * x)));

    float2 refractedBase = position - normalOut * pull;
    float2 spread = normalOut * (pull * dispersion * 0.14f);

    half4 sampleR = layer.sample(clamp(refractedBase + spread, float2(0.0f), size));
    half4 sampleG = layer.sample(clamp(refractedBase, float2(0.0f), size));
    half4 sampleB = layer.sample(clamp(refractedBase - spread, float2(0.0f), size));

    half4 color = half4(sampleR.r, sampleG.g, sampleB.b, sampleG.a);

    // Directional 45° upper-left key light + lower-right bounce fill
    float line = clamp(1.0f + edge / 1.6f, 0.0f, 1.0f);
    float glow = clamp(1.0f + edge / 8.5f, 0.0f, 1.0f);
    float keyLight = clamp(dot(normalOut, float2(-0.7071f, -0.7071f)), 0.0f, 1.0f);
    float fillLight = clamp(dot(normalOut, float2(0.7071f, 0.7071f)), 0.0f, 1.0f);
    float rimLit = rimShine * (0.28f + 0.72f * max(keyLight, 0.58f * fillLight)) *
                   max(line * line, 0.42f * glow * glow);

    // Pointer-centered soft radial specular highlight
    float pointerDist = length(position - pointerPos);
    float pointerGlow = (pointerPos.x >= 0.0f)
        ? exp(-pointerDist / 95.0f) * (isDark > 0.5f ? 0.09f : 0.16f)
        : 0.0f;

    float totalLight = clamp(rimLit + pointerGlow, 0.0f, 0.65f);
    half3 litRGB = mix(color.rgb, half3(1.0h), half(totalLight));

    float aa = clamp(0.5f - edge, 0.0f, 1.0f);
    return half4(litRGB * half(aa), max(color.a, half(totalLight * 0.85f)) * half(aa));
}

// Interactive pointer sheen & rim overlay color effect (zero-copy lightweight shader for cards)
[[ stitchable ]] half4 glassRimOverlay(
    float2 position,
    half4 currentColor,
    float2 size,
    float cornerRadius,
    float2 pointerPos,
    float rimIntensity,
    float time
) {
    float2 halfSize = size * 0.5f;
    float2 centered = position - halfSize;
    float r = min(cornerRadius, min(halfSize.x, halfSize.y));
    float edge = roundedRectSDF(centered, halfSize, r);
    if (edge > 0.5f) {
        return half4(0.0h);
    }

    float2 normalOut = roundedRectNormal(centered, halfSize, r);
    float outerRim = clamp(1.0f + edge / 1.35f, 0.0f, 1.0f);
    float innerGlow = clamp(1.0f + edge / 7.0f, 0.0f, 1.0f);

    // Subtle breathing specular angle shift
    float angle = -0.785398f + 0.12f * sin(time * 0.9f);
    float2 keyDir = float2(cos(angle), sin(angle));
    float key = clamp(dot(normalOut, keyDir), 0.0f, 1.0f);
    float fill = clamp(dot(normalOut, -keyDir), 0.0f, 1.0f);

    float spec = rimIntensity * (0.25f + 0.75f * max(key, 0.55f * fill)) *
                 max(outerRim * outerRim, 0.35f * innerGlow * innerGlow);

    float sheen = 0.0f;
    if (pointerPos.x >= 0.0f) {
        float d = length(position - pointerPos);
        sheen = exp(-d / 110.0f) * 0.14f;
    }

    float alpha = clamp(spec + sheen, 0.0f, 0.75f) * clamp(0.5f - edge, 0.0f, 1.0f);
    return currentColor + half4(half(alpha), half(alpha), half(alpha * 1.02f), half(alpha * 0.6f));
}
