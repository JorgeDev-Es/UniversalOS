#version 440
// Tacit OS Control Surface Shader (Calm Tactile Stone — ZERO gimmicky mouse glow!)
// Un-premultiplies Qt6 QColor uniforms cleanly, wires u_edgeColor, and renders subtle architectural
// top catchlight + OFF-channel bottom seal with calm tonal hover/press response.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4  qt_Matrix;
    float qt_Opacity;
    vec2  u_size;
    float u_radius;
    float u_dpr;
    float u_mode;       // 0 = Velvet Relief, 1 = Horizon Veil, 2 = Stratum
    float u_role;       // 0=well, 1=subtle lift/hover/active, 2=primary accent, 3=bottom dock strip
    float u_hover;
    float u_pressed;
    vec4  u_fillColor;  // premultiplied QColor from Qt6
    vec4  u_edgeColor;  // premultiplied QColor from Qt6
    vec4  u_horizonCol; // premultiplied QColor from Qt6
};

vec3 unpremul(vec4 c) {
    return (c.a > 1e-4) ? clamp(c.rgb / c.a, 0.0, 1.0) : vec3(0.0);
}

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

float topNormalCatch(vec2 pRel, vec2 halfSize, float r, float dCenter, float eps) {
    vec2 g = vec2(
        sdSquircleBox(pRel + vec2(eps, 0.0), halfSize, r) - dCenter,
        sdSquircleBox(pRel + vec2(0.0, eps), halfSize, r) - dCenter
    );
    vec2 n = g / max(length(g), 1e-5);
    return pow(clamp(-n.y, 0.0, 1.0), 1.35);
}

float ign(vec2 p) {
    return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}

vec4 overPremul(vec4 src, vec4 dst) {
    return src + dst * (1.0 - src.a);
}

void main() {
    vec2 pxPos = qt_TexCoord0 * u_size;
    vec2 halfSize = u_size * 0.5;
    vec2 p = pxPos - halfSize;

    float physPx = 1.0 / max(u_dpr, 1.0);
    // Inset curved shapes by 0.5*physPx so the entire analytical AA fringe fits inside the quad
    // without clipping circle/pill poles at x=0/w or y=0/h. Sharp rects stay flush.
    float minHalf = min(halfSize.x, halfSize.y);
    float inset = (u_radius > 0.5 && minHalf > physPx * 2.0) ? (physPx * 0.5) : 0.0;
    vec2 sdfHalf = halfSize - vec2(inset);
    float rAdj = max(0.0, u_radius - inset);
    float d = sdSquircleBox(p, sdfHalf, rAdj);

    float aa = clamp(fwidth(d) * 0.58, physPx * 0.55, physPx * 0.90);
    float outerAlpha = 1.0 - smoothstep(-aa, aa, d);
    if (outerAlpha <= 0.0005) {
        fragColor = vec4(0.0);
        return;
    }

    float fillA   = u_fillColor.a;
    vec3 fillSrgb = unpremul(u_fillColor);
    float creaseStrength = 0.0;
    vec3 outSrgb;
    float dither = (ign(gl_FragCoord.xy) - 0.5) * (0.6 / 255.0);

    if (u_role < 1.5) {
        // Roles 0 & 1 only modulate alpha: skip redundant sRGB->linear->sRGB pow() round-trip.
        if (u_role < 0.5) {
            fillA = clamp(fillA + 0.04 * u_hover, 0.0, 1.0);
        } else {
            fillA = clamp(fillA * (1.0 + 0.26 * u_hover - 0.12 * u_pressed), 0.0, 1.0);
        }
        outSrgb = clamp(fillSrgb + vec3(dither), 0.0, 1.0);
    } else {
        vec3 fillLin = srgbToLinear(fillSrgb);
        if (u_role < 2.5) {
            // Role 2: Primary Action Pill (calm warm accent, zero top white bevel line!)
            float mult = 1.0 + 0.06 * u_hover - 0.09 * u_pressed;
            fillLin = fillLin * mult;
            fillA = 1.0;
        } else if (u_role < 3.5) {
            // Role 3: Bottom Switcher Strip / Floating Pill (clean borderless warm surface)
            fillLin = fillLin * 1.15;
            fillA = 0.94;
        } else {
            // Role 4: Floating Rail / Overlay Sheet (rich warm Matugen glass, zero white top-edge line)
            float tooth = (ign(floor(gl_FragCoord.xy)) - 0.5) * 0.0012;
            fillLin = max(fillLin + vec3(tooth), vec3(0.0));
            creaseStrength = 0.10;
        }
        outSrgb = clamp(linearToSrgb(fillLin) + vec3(dither), 0.0, 1.0);
    }

    vec4 col = vec4(outSrgb * fillA, fillA);

    float edgeA = u_edgeColor.a;
    if ((creaseStrength > 0.001 || edgeA > 1e-4) && d > -(physPx + aa)) {
        float edgeMask = clamp(outerAlpha - (1.0 - smoothstep(-aa, aa, d + physPx)), 0.0, 1.0);
        if (edgeMask > 0.001) {
            if (creaseStrength > 0.001) {
                float topCatch = topNormalCatch(p, sdfHalf, rAdj, d, max(physPx, 0.5));
                float cA = creaseStrength * edgeMask * (1.0 - topCatch);
                col = overPremul(vec4(vec3(0.0), cA), col);
            }
            if (edgeA > 1e-4) {
                vec3 edgeSrgb = unpremul(u_edgeColor);
                float eA = edgeA * edgeMask;
                col = overPremul(vec4(edgeSrgb * eA, eA), col);
            }
        }
    }

    fragColor = col * (outerAlpha * qt_Opacity);
}
