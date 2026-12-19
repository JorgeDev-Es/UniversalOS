#version 440
// Exact analytical SDF renderer for edge- and corner-docked Tacit OS silhouettes (DockedRect).
// Replaces piecewise Bézier CurveRenderer tessellation with C1-exact Euclidean circular arcs
// for both convex corners and concave screen-edge coves, with smooth analytical antialiasing.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4  qt_Matrix;
    float qt_Opacity;
    vec2  u_quadSize;   // shader quad size in logical px (includes coves)
    vec2  u_bodySize;   // logical body (width, height)
    vec2  u_quadOrigin; // shader quad (x, y) relative to body origin
    float u_edgeMode;   // 0=top, 1=bottom, 2=left, 3=right, 4=top-right, 5=top-left, 6=bottom-right, 7=bottom-left
    float u_radius;     // clamped convex corner radius
    float u_fillet;     // concave cove radius at docked edge(s)
    float u_borderW;    // optional free-edge border thickness (never on docked edge)
    float u_dpr;        // window devicePixelRatio
    float u_pad;        // free-edge pad in logical px
    vec4  u_fillColor;  // premultiplied QColor from Qt6
    vec4  u_borderColor;// premultiplied QColor from Qt6
    vec4  u_hole;       // (x, y, w, h) in body coordinates; w<=0 or h<=0 means no hole
    float u_holeRadius; // rounded hole corner radius
};

vec3 unpremul(vec4 c) {
    return (c.a > 1e-4) ? clamp(c.rgb / c.a, 0.0, 1.0) : vec3(0.0);
}

// Signed distance to a rounded rectangle centered at origin with half-size h and corner radius r.
float sdRoundRect(vec2 p, vec2 h, float r) {
    float rc = clamp(r, 0.0, min(h.x, h.y));
    vec2 q = abs(p) - (h - vec2(rc));
    return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - rc;
}

// Exact C1-continuous Euclidean SDF for an edge-docked silhouette in canonical (u, v):
//   v = 0 is the docked screen edge, v = H is the free outer edge
//   u in [0, W + 2*s], body spans u in [s, s + W], coves flare along [0, s] and [s + W, W + 2*s].
// Uses min(d_body, d_cove) across the entire v <= sEff band so ax = hw has zero discontinuity!
float sdDockedEdge(float u, float v, float W, float H, float s, float r) {
    float hw = W * 0.5;
    float ax = abs(u - (s + hw));
    float sEff = min(s, max(0.0, H - r));

    vec2 q = vec2(ax - (hw - r), v - (H - r));
    float dBody = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;

    if (sEff > 0.001 && v <= sEff) {
        float dCove = (ax <= hw + sEff)
            ? (sEff - length(vec2(ax - (hw + sEff), v - sEff)))
            : length(vec2(ax - (hw + sEff), max(0.0, v)));
        return min(dBody, dCove);
    }
    return dBody;
}

// Exact C1-continuous Euclidean SDF for a corner-docked silhouette in canonical top-right (x, y):
//   y = 0 is the top docked edge, x = W is the right docked edge
//   body spans x in [0, W], y in [0, H], free rounded corner at (r, H - r)
//   top-left cove flares into [-s, 0] along y = 0; bottom-right cove flares into [H, H + s] along x = W.
float sdDockedCorner(float x, float y, float W, float H, float s, float r) {
    float sX = min(s, max(0.0, H - r));
    float sY = min(s, max(0.0, W - r));

    vec2 q = vec2(r - x, y - (H - r));
    float d = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;

    if (sX > 0.001 && y <= sX) {
        float dTop = (x >= -sX)
            ? (sX - length(vec2(x + sX, y - sX)))
            : length(vec2(x + sX, max(0.0, y)));
        d = min(d, dTop);
    }
    if (sY > 0.001 && x >= W - sY) {
        float dBot = (y <= H + sY)
            ? (sY - length(vec2(x - (W - sY), y - (H + sY))))
            : length(vec2(max(0.0, W - x), y - (H + sY)));
        d = min(d, dBot);
    }
    return d;
}

void main() {
    vec2 px = qt_TexCoord0 * u_quadSize;
    float W = u_bodySize.x;
    float H = u_bodySize.y;
    float s = u_fillet;
    float r = u_radius;
    float pad = u_pad;

    float d;
    if (u_edgeMode < 3.5) {
        float u, v, edgeLen, depth;
        if (u_edgeMode < 0.5) {
            // 0: top
            u = px.x - pad;
            v = px.y;
            edgeLen = W;
            depth = H;
        } else if (u_edgeMode < 1.5) {
            // 1: bottom
            u = px.x - pad;
            v = (H + pad) - px.y;
            edgeLen = W;
            depth = H;
        } else if (u_edgeMode < 2.5) {
            // 2: left
            u = px.y - pad;
            v = px.x;
            edgeLen = H;
            depth = W;
        } else {
            // 3: right
            u = px.y - pad;
            v = (W + pad) - px.x;
            edgeLen = H;
            depth = W;
        }
        d = sdDockedEdge(u, v, edgeLen, depth, s, r);
    } else {
        // 4: top-right, 5: top-left, 6: bottom-right, 7: bottom-left
        bool cTop = (u_edgeMode < 5.5);
        bool cRight = (u_edgeMode < 4.5) || (u_edgeMode > 5.5 && u_edgeMode < 6.5);
        float cx = cRight ? (px.x - s - pad) : (W - px.x);
        float cy = cTop ? px.y : ((H + s + pad) - px.y);
        d = sdDockedCorner(cx, cy, W, H, s, r);
    }

    // Optional rounded hole in body coordinates (e.g. sign-in page window under the notch).
    if (u_hole.z > 0.5 && u_hole.w > 0.5) {
        vec2 bodyPos = px + u_quadOrigin;
        vec2 holeHalf = u_hole.zw * 0.5;
        vec2 holeCenter = u_hole.xy + holeHalf;
        float dHole = sdRoundRect(bodyPos - holeCenter, holeHalf, u_holeRadius);
        d = max(d, -dHole);
    }

    // Smooth constant analytical AA width (immune to 2x2 pixel-quad fwidth() spikes across coves/tangents).
    float physPx = 1.0 / max(u_dpr, 1.0);
    float aa = physPx * 0.72;

    float outerCov = 1.0 - smoothstep(-aa, aa, d);
    if (outerCov <= 0.0005) {
        fragColor = vec4(0.0);
        return;
    }

    vec4 col = u_fillColor;
    if (u_borderW > 0.01 && u_borderColor.a > 1e-4 && d > -(u_borderW + aa)) {
        float innerCov = 1.0 - smoothstep(-aa, aa, d + u_borderW);
        vec3 bRgb = unpremul(u_borderColor);
        vec4 bPremul = vec4(bRgb * u_borderColor.a, u_borderColor.a);
        vec3 fRgb = unpremul(u_fillColor);
        vec4 fPremul = vec4(fRgb * u_fillColor.a, u_fillColor.a);
        col = mix(bPremul, fPremul, innerCov);
    }

    fragColor = col * (outerCov * qt_Opacity);
}
