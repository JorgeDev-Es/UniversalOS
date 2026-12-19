#version 440
// Alpha-only 1-pass scroll-edge fade (0 -> 24px ramped smoothly by scroll position).
// Works cleanly over Wayland translucent glass with zero opaque bands.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(binding = 1) uniform sampler2D source;

layout(std140, binding = 0) uniform buf {
    mat4  qt_Matrix;
    float qt_Opacity;
    float u_topFade;
    float u_bottomFade;
};

void main() {
    vec4 c = texture(source, qt_TexCoord0);
    float topM = (u_topFade > 1e-5) ? smoothstep(0.0, u_topFade, qt_TexCoord0.y) : 1.0;
    float botM = (u_bottomFade > 1e-5) ? smoothstep(0.0, u_bottomFade, 1.0 - qt_TexCoord0.y) : 1.0;
    float m = topM * botM;
    fragColor = c * (m * qt_Opacity);
}
