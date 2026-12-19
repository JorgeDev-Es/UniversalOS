#version 440
// Analytical dual-scale Gaussian contact Ambient Occlusion shadow (tight umbra + wide penumbra).
// Uses exact G2 squircle SDF (n=3.6) matching depth_window.frag & depth_surface.frag.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4  qt_Matrix;
    float qt_Opacity;
    vec2  u_size;      // total shadow item size (box + 2*pad)
    vec2  u_boxSize;   // inner casting box size
    float u_radius;    // inner box nominal radius
    float u_strength;  // 0.0..1.0
};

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

void main() {
    if (u_strength <= 0.001) {
        fragColor = vec4(0.0);
        return;
    }
    vec2 p = (qt_TexCoord0 - 0.5) * u_size;
    vec2 halfBox = u_boxSize * 0.5;

    // Early-out interior pixels covered by the casting box (~80-90% of the shadow quad):
    // outsideMask is strictly 0 when dSelf <= -2.0, skipping both AO SDF + exp() layers.
    float dSelf = sdSquircleBox(p, halfBox, u_radius);
    if (dSelf <= -2.0) {
        fragColor = vec4(0.0);
        return;
    }
    float outsideMask = smoothstep(-2.0, 1.5, dSelf);

    // Layer 1: Crisp tight contact AO sealing the edge (y-offset +1.5px, 4.0px falloff)
    float dContact = sdSquircleBox(p - vec2(0.0, 1.5), halfBox, u_radius);
    float aContact = 0.26 * exp(-max(dContact, 0.0) / 4.0) * smoothstep(-2.0, 1.0, dContact + 2.0);

    // Layer 2: Soft architectural penumbra (y-offset +10px, inset 4px sides, 17px spread)
    float dPen = sdSquircleBox(p - vec2(0.0, 10.0), max(halfBox - vec2(4.0), vec2(1.0)), max(2.0, u_radius - 3.0));
    float aPen = 0.19 * exp(-(max(dPen, 0.0) * max(dPen, 0.0)) / (2.0 * 17.0 * 17.0));

    float alpha = clamp((aContact + aPen * (1.0 - aContact * 0.45)) * u_strength, 0.0, 0.48) * outsideMask * qt_Opacity;
    if (alpha <= 0.0005) {
        fragColor = vec4(0.0);
        return;
    }

    alpha = clamp(alpha + (ign(gl_FragCoord.xy) - 0.5) * (0.5 / 255.0), 0.0, 1.0);
    fragColor = vec4(0.0, 0.0, 0.0, alpha);
}
