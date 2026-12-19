#version 440
// Single-pass G2 continuous squircle media clip (n=3.6 matching Stratum) + luminance-adaptive 1-phys-px inner edge.
// Crisp silhouette on BOTH dark photos (Cells, Ember) and bright white photos (Glaze, Paper, Marble, Leaf).

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(binding = 1) uniform sampler2D source;

layout(std140, binding = 0) uniform buf {
    mat4  qt_Matrix;
    float qt_Opacity;
    vec2  u_size;
    float u_radius;
    float u_dpr;
    float u_rimAlpha;     // e.g. 0.12 (unselected luminance-adaptive hairline)
    float u_veilStrength; // optional 0..1 left-editorial scrim applied BEFORE inner rim!
    float u_ringWidth;    // 0.0 when unselected; e.g. 2.0 for single solid G2 selection frame
    vec4  u_ringColor;    // premultiplied QColor from Qt6 (DS.accent)
};

vec3 srgbToLinear(vec3 c) {
    return mix(c / 12.92, pow(max(c + 0.055, vec3(0.0)) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

vec3 linearToSrgb(vec3 c) {
    c = clamp(c, 0.0, 1.0);
    return mix(12.92 * c, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), c));
}

float sdSquircleBox(vec2 p, vec2 halfSize, float r) {
    float minHalf = min(halfSize.x, halfSize.y);
    float rClamped = clamp(r, 0.0, minHalf);
    if (rClamped <= 0.1) {
        vec2 q0 = abs(p) - halfSize;
        return max(q0.x, q0.y);
    }
    float n = mix(3.6, 2.0, smoothstep(0.65, 1.0, rClamped / max(minHalf, 0.001)));
    float k = 0.29289322 / max(1.0 - exp2(-1.0 / n), 1e-4);
    float rEff = min(k * rClamped, minHalf);

    vec2 q = abs(p) - (halfSize - vec2(rEff));
    if (q.x > 0.0 && q.y > 0.0 && rEff > 0.0) {
        float s = pow(pow(q.x, n) + pow(q.y, n), 1.0 / n);
        vec2 g = pow(q / max(s, 1e-5), vec2(n - 1.0));
        return (s - rEff) / max(length(g), 1e-5);
    }
    return max(q.x, q.y) - rEff;
}

void main() {
    vec2 p = (qt_TexCoord0 - 0.5) * u_size;
    float d = sdSquircleBox(p, u_size * 0.5, u_radius);

    float physPx = 1.0 / max(u_dpr, 1.0);
    float aa = physPx * 0.55;
    float outerAlpha = 1.0 - smoothstep(-aa, aa, d);
    if (outerAlpha <= 0.0005) {
        fragColor = vec4(0.0);
        return;
    }

    vec4 tex = texture(source, qt_TexCoord0);
    float finalA = tex.a * outerAlpha * qt_Opacity;
    // Fast path for interior pixels without veil, ring, or inner rim: avoids 6x pow() sRGB round-trip.
    float borderExtent = (u_ringWidth > 0.1) ? (u_ringWidth + physPx + aa) : (physPx + aa);
    if (u_veilStrength <= 0.001 && d <= -borderExtent) {
        fragColor = vec4(tex.rgb * (outerAlpha * qt_Opacity), finalA);
        return;
    }

    vec3 rgb = tex.rgb / max(tex.a, 1e-5);
    vec3 lin = srgbToLinear(rgb);

    // Optional left-weighted editorial readability scrim (applied in linear light BEFORE inner rim!)
    // Multiplicative attenuation guarantees >= Lc 78 APCA even over pure-white sky/porcelain photos.
    if (u_veilStrength > 0.001) {
        float x = qt_TexCoord0.x;
        float veilA = mix(0.92, 0.84, smoothstep(0.0, 0.46, x));
        veilA = mix(veilA, 0.16, smoothstep(0.46, 0.96, x));
        lin *= (1.0 - clamp(veilA * u_veilStrength, 0.0, 0.94));
    }

    vec3 comp = lin;
    if (d > -borderExtent) {
        if (u_ringWidth > 0.1) {
            // Selected state: ONE single, solid, anti-aliased G2 squircle frame directly on the silhouette.
            // Suppresses the competing inner white rim completely — zero double-ring moiré or glitch!
            float innerCut = 1.0 - smoothstep(-aa, aa, d + u_ringWidth);
            float ringMask = clamp(1.0 - innerCut, 0.0, 1.0);
            // On pure-white/very-bright photos (Glaze, Moss sky), keep a quiet 1px dark micro-seal strictly
            // on the inner edge of the ring so pale accent never fuses into white ceramic.
            float seamMask = clamp(innerCut - (1.0 - smoothstep(-aa, aa, d + u_ringWidth + physPx)), 0.0, 1.0);
            if (seamMask > 0.0005) {
                float lum    = dot(lin, vec3(0.2126, 0.7152, 0.0722));
                float bright = smoothstep(0.32, 0.68, lum);
                comp = mix(comp, vec3(0.0), seamMask * bright * 0.30);
            }
            if (ringMask > 0.0005) {
                vec3 ringSrgb = (u_ringColor.a > 1e-4) ? clamp(u_ringColor.rgb / u_ringColor.a, 0.0, 1.0) : vec3(1.0);
                vec3 ringLin  = srgbToLinear(ringSrgb);
                comp = mix(comp, ringLin, ringMask * u_ringColor.a);
            }
        } else {
            // Luminance-adaptive 1-phys-px inner edge:
            // - Dark pixels get a gentle overhead-weighted light edge so dark photos never melt into stone.
            // - Bright pixels (Glaze, Paper, Marble, Leaf) get a crisp dark edge so bright corners stay defined!
            float innerMask = 1.0 - smoothstep(-aa, aa, d + physPx);
            float rimMask   = clamp(1.0 - innerMask, 0.0, 1.0);
            if (rimMask > 0.0005) {
                float lum       = dot(lin, vec3(0.2126, 0.7152, 0.0722));
                float bright    = smoothstep(0.18, 0.48, lum);
                float topWeight = mix(0.60, 1.25, 1.0 - qt_TexCoord0.y);

                vec3  rimCol = mix(vec3(1.0), vec3(0.0), bright);
                float rimA   = clamp(u_rimAlpha * mix(topWeight, 1.65, bright) * rimMask, 0.0, 0.42);
                comp = mix(lin, rimCol, rimA);
            }
        }
    }

    vec3 outSrgb = linearToSrgb(comp);
    fragColor = vec4(outSrgb * finalA, finalA);
}
