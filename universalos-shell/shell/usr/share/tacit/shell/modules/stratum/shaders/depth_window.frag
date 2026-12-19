#version 440
// Tacit OS Stratum Window Shader (Calm Architectural Depth — ZERO gimmicky mouse glow!)
// Mode 0: Velvet Relief  (sculpted matte ceramic, natural overhead-left diffuse, carved rail ramp)
// Mode 1: Horizon Veil   (atmospheric twilight light rising gently from below)
// Mode 2: Stratum        (recessed atmospheric desktop-tinted bed + lifted warm mineral-stone work sheet,
//                         exact concentric G2 squircles rSheet = rWindow - sheetInset, analytical top
//                         micro-bevel, OFF-channel dark contact creases, zero cursor spotlight gimmick!)

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(binding = 1) uniform sampler2D u_blurWall;

layout(std140, binding = 0) uniform buf {
    mat4  qt_Matrix;
    float qt_Opacity;
    vec2  u_size;
    float u_radius;
    float u_sheetRadius;   // exact concentric inner sheet radius (rWindow - sheetInset)
    float u_dpr;
    float u_mode;          // 0 = Velvet Relief, 1 = Horizon Veil, 2 = Stratum
    float u_railW;         // sidebar rail width (0 = full-bleed lifted single sheet!)
    float u_inspW;         // optional right sheet width (0 = none)
    vec4  u_uvRect;        // screen-space wallpaper UV rect
    vec4  u_baseCool;      // sRGB cool recessed foundation tint
    vec4  u_baseWarm;      // sRGB warm advancing work tint
    vec4  u_horizonCol;    // sRGB wallpaper sky/horizon color
    vec4  u_accent;        // sRGB governed calm accent
    float u_bedAlpha;      // Plane -1 differential glass alpha (Solid=1.0, Frosted~0.85, Clear~0.68)
    float u_sheetAlpha;    // Plane 0 reading sheet alpha (Solid=1.0, Frosted~0.93, Clear~0.86)
    float u_topH;          // optional Plane -1 top chrome band height (0 = sheet rises flush to sheetInset)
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

// Gradient-normalized G2 continuous squircle SDF (n=3.6)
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

float ign(vec2 p) {
    return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}

float tpdfDither(vec2 fragPx) {
    return (ign(fragPx) - ign(fragPx + vec2(17.0, 31.0))) * (0.75 / 255.0);
}

void main() {
    vec2 pxPos = qt_TexCoord0 * u_size;
    vec2 p = pxPos - u_size * 0.5;
    float dOuter = sdSquircleBox(p, u_size * 0.5, u_radius);

    float physPx = 1.0 / max(u_dpr, 1.0);
    float aa = physPx * 0.55;
    float outerAlpha = 1.0 - smoothstep(-aa, aa, dOuter);
    if (outerAlpha <= 0.0005) {
        fragColor = vec4(0.0);
        return;
    }

    float inDist = max(0.0, -dOuter);
    vec2 wallUV = clamp(u_uvRect.xy + qt_TexCoord0 * u_uvRect.zw, vec2(0.004), vec2(0.996));
    vec3 bgLin  = srgbToLinear(texture(u_blurWall, wallUV).rgb);

    // Luminance-clamped Beer-Lambert desktop atmosphere (bright Glaze NEVER inverts!)
    float bgY    = dot(bgLin, vec3(0.2126, 0.7152, 0.0722));
    vec3  bgCalm = mix(vec3(bgY), bgLin, 0.30);
    float compY  = bgY / (1.0 + bgY * 7.5);
    vec3  bgAtmo = (bgY > 1e-4) ? (bgCalm * (compY / bgY)) : vec3(0.0);

    vec3 coolLin = srgbToLinear(unpremul(u_baseCool));
    vec3 warmLin = srgbToLinear(unpremul(u_baseWarm));
    vec3 horLin  = srgbToLinear(unpremul(u_horizonCol));

    float sheetInset = 8.0;
    float hasRail = step(1.0, u_railW);
    float hasInsp = step(12.0, u_inspW);
    float iR = u_size.x - sheetInset;
    float iL = iR - u_inspW;
    float inspStart = iL;

    vec3 colLin = warmLin;
    float planeAlpha = clamp(u_sheetAlpha, 0.0, 1.0);
    float bedA = clamp(u_bedAlpha, 0.0, 1.0);
    float sheetA = clamp(u_sheetAlpha, 0.0, 1.0);

    if (u_mode < 0.5) {
        // MODE 0: VELVET RELIEF
        float railSlope = hasRail * (1.0 - smoothstep(u_railW - 18.0, u_railW + 4.0, pxPos.x));
        float inspSlope = hasInsp * smoothstep(inspStart - 6.0, inspStart + 14.0, pxPos.x);
        planeAlpha = mix(sheetA, bedA, railSlope);

        vec3 base = mix(warmLin * 1.18, coolLin * 0.66, railSlope);
        base = mix(base, warmLin * 1.28, inspSlope);

        if (hasRail > 0.5 && pxPos.x < u_railW + 2.0) {
            float dWall = max(0.0, u_railW - pxPos.x);
            base *= (1.0 - 0.14 * exp(-dWall / 9.0));
        }
        if (hasInsp > 0.5 && pxPos.x < inspStart) {
            float dLeft = inspStart - pxPos.x;
            base *= (1.0 - 0.13 * exp(-dLeft / 12.0));
        }

        vec2 lightPos = vec2(0.24, -0.18);
        vec2 ld = (qt_TexCoord0 - lightPos) * vec2(0.95, 1.35);
        float diff = 1.0 / (1.0 + 2.6 * dot(ld, ld));
        float exposure = mix(1.0, 0.45, railSlope) * mix(1.0, 1.08, inspSlope);
        base += horLin * (0.015 * diff * exposure);

        float bevel = 1.0 - smoothstep(0.0, 16.0, inDist);
        float topLight = smoothstep(0.60, 0.0, qt_TexCoord0.y);
        float botShade = smoothstep(0.50, 1.0, qt_TexCoord0.y);
        base += (vec3(0.007) + horLin * 0.008) * bevel * topLight;
        base *= (1.0 - 0.09 * bevel * botShade);

        float outerCrease = clamp(outerAlpha - (1.0 - smoothstep(-aa, aa, dOuter + physPx)), 0.0, 1.0);
        base *= (1.0 - 0.30 * outerCrease);
        colLin = base;

    } else if (u_mode < 1.5) {
        // MODE 1: HORIZON VEIL
        float horizY = clamp(qt_TexCoord0.y, 0.0, 1.0);
        float xArch = 1.0 - 0.42 * pow((qt_TexCoord0.x - 0.55) * 2.0, 2.0);
        float horizonGlow = pow(horizY, 2.35) * max(0.2, xArch);
        float zenithBreath = pow(1.0 - horizY, 3.0) * 0.22;

        float railMask = hasRail * (1.0 - smoothstep(u_railW - 22.0, u_railW + 8.0, pxPos.x));
        float inspMask = hasInsp * smoothstep(inspStart - 10.0, inspStart + 18.0, pxPos.x);
        planeAlpha = mix(sheetA, bedA, railMask);
        float gain = mix(1.0, 0.56, railMask);
        gain = mix(gain, 1.10, inspMask);

        vec3 ground = mix(warmLin * 0.96, coolLin * 0.64, railMask);
        ground = mix(ground, warmLin * 1.12, inspMask);

        vec3 atmo = horLin * (0.036 * horizonGlow + 0.008 * zenithBreath) * gain;
        colLin = ground + atmo;

        if (hasInsp > 0.5 && pxPos.x < inspStart) {
            float dLeft = inspStart - pxPos.x;
            colLin *= (1.0 - 0.11 * exp(-dLeft / 10.0));
        }

        float edgeDim = 1.0 - smoothstep(0.0, 9.0, inDist);
        colLin *= (1.0 - 0.07 * edgeDim);
        float botKiss = (1.0 - smoothstep(0.0, 3.0 * physPx, inDist)) * pow(horizY, 3.0);
        if (botKiss > 0.0005) {
            vec3 accLin = srgbToLinear(unpremul(u_accent));
            colLin += accLin * (0.015 * botKiss);
        }

    } else {
        // MODE 2: Authentic Tacit 1.2 Seamless Full-Bleed Glass — zero bulky picture-frame bezel,
        // edge-to-edge workspace glass with calm full-height rail & optional inspector plane separation.
        float horY = dot(horLin, vec3(0.2126, 0.7152, 0.0722));
        vec3 safeHor = horY < 0.06 ? mix(vec3(0.18), horLin, horY / 0.06) : horLin;
        float isLight = smoothstep(0.25, 0.55, dot(warmLin, vec3(0.2126, 0.7152, 0.0722)));

        float bedScale   = mix(0.90, 0.96, isLight);
        float sheetScale = mix(1.02, 1.01, isLight);
        float inspScale  = mix(0.95, 0.98, isLight);

        vec3 bedLin = coolLin * bedScale + bgAtmo * mix(0.048, 0.012, isLight);

        float sheetTopGrad = smoothstep(u_size.y, 0.0, pxPos.y);
        vec3 sheetLin = warmLin * sheetScale
            + safeHor * (mix(0.0024, 0.0008, isLight) * sheetTopGrad)
            + bgAtmo * mix(0.022, 0.004, isLight);

        // Seamless edge-to-edge fill: single-canvas windows fill 100% with sheetLin (zero outer frame).
        // Two-pane windows split cleanly edge-to-edge along x = u_railW with whisper-subtle recess AO.
        float railMix = hasRail * (1.0 - smoothstep(u_railW - aa, u_railW + aa, pxPos.x));
        if (hasRail > 0.5 && pxPos.x < u_railW + 1.0) {
            float dWall = max(0.0, u_railW - pxPos.x);
            bedLin *= (1.0 - mix(0.09, 0.04, isLight) * exp(-dWall / 6.0));
        }

        colLin = mix(sheetLin, bedLin, railMix);
        planeAlpha = mix(sheetA, bedA, railMix);

        if (hasInsp > 0.5) {
            float inspEdge = u_size.x - u_inspW;
            float iMask = smoothstep(inspEdge - aa, inspEdge + aa, pxPos.x);
            if (pxPos.x < inspEdge + 1.0) {
                float dLeft = max(0.0, inspEdge - pxPos.x);
                colLin *= (1.0 - mix(0.07, 0.03, isLight) * exp(-dLeft / 6.0));
            }
            vec3 inspLin = coolLin * inspScale
                + safeHor * (mix(0.0016, 0.0006, isLight) * sheetTopGrad)
                + bgAtmo * mix(0.016, 0.004, isLight);
            colLin = mix(colLin, inspLin, iMask);
            planeAlpha = mix(planeAlpha, sheetA, iMask);
        }

        float tooth = (ign(floor(gl_FragCoord.xy)) - 0.5) * 0.0014;
        colLin = max(colLin + vec3(tooth), vec3(0.0));

        if (dOuter > -(physPx + aa)) {
            float outerCrease = clamp(outerAlpha - (1.0 - smoothstep(-aa, aa, dOuter + physPx)), 0.0, 1.0);
            colLin *= (1.0 - mix(0.08, 0.04, isLight) * outerCrease);
        }
    }

    vec3 outSrgb = clamp(linearToSrgb(colLin) + vec3(tpdfDither(gl_FragCoord.xy)), 0.0, 1.0);
    float finalA = outerAlpha * planeAlpha * qt_Opacity;
    fragColor = vec4(outSrgb * finalA, finalA);
}
