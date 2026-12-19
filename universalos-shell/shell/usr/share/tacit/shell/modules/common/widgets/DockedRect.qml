import QtQuick
import QtQuick.Window
import QtQuick.Shapes

/**
 * A panel docked into a screen edge, drawn as ONE silhouette: the body with rounded corners
 * on its free side plus concave coves that flare it into the edge on both flanks, so the
 * outline runs continuously through the coves and nothing meets the edge with a seam.
 *
 * `edge` is the docked side: "top" (the notch), "bottom" (the palette), "left" / "right"
 * (the sidebars), or a CORNER: "top-right" (notification popups), "top-left", "bottom-right",
 * "bottom-left" - two docked edges, one cove on each, one free rounded corner. `anchors.fill`
 * the BODY box; the shape extends `fillet` px past the free flanks for the coves. There is
 * never a border along a docked edge - the panel is part of it.
 *
 * Rendered on GPU by an exact analytical Euclidean SDF fragment shader (docked_rect.frag.qsb)
 * with adaptive fwidth() antialiasing and a 1 px free-edge AA pad — eliminating piecewise
 * Bézier tessellation artifacts, CPU path rebuilds during morph animations, and edge clipping.
 * Falls back cleanly to QtQuick.Shapes under software rendering (offscreen tests).
 */
Item {
    id: root

    property string edge: "top"
    property real cornerRadius: 17     // corners on the free side
    property real fillet: 6            // cove radius at the docked edge
    property color color: "transparent"
    property color borderColor: "transparent"
    property real borderWidth: 0
    // A rounded hole through the body, in this item's frame (the sign-in's page window shows through it, under the
    // notch: IslandContent). Zero size: none.
    property rect hole: Qt.rect(0, 0, 0, 0)
    property real holeRadius: 16
    readonly property bool holed: root.hole.width > 0 && root.hole.height > 0

    readonly property bool corner: root.edge.indexOf("-") > 0
    readonly property bool cornerTop: root.edge.startsWith("top")
    readonly property bool cornerRight: root.edge.endsWith("right")
    readonly property bool horizontal: root.edge === "top" || root.edge === "bottom"
    readonly property real edgeLength: root.horizontal ? root.width : root.height
    readonly property real depth: root.horizontal ? root.height : root.width
    readonly property real br: Math.min(root.cornerRadius, root.depth / 2, root.edgeLength / 2)

    readonly property int edgeModeInt: {
        switch (root.edge) {
        case "bottom": return 1;
        case "left": return 2;
        case "right": return 3;
        case "top-right": return 4;
        case "top-left": return 5;
        case "bottom-right": return 6;
        case "bottom-left": return 7;
        default: return 0;
        }
    }
    readonly property bool softwareFallback: GraphicsInfo.api === GraphicsInfo.Software
    readonly property real dpr: (Window.window && Window.window.devicePixelRatio > 0) ? Window.window.devicePixelRatio : 1.0
    readonly property real aaPad: 0.0

    // Exact analytical SDF pass on GPU (single quad, zero path tessellation, smooth C1 coves & arcs).
    ShaderEffect {
        id: sdfPass
        visible: !root.softwareFallback && root.width > 0.5 && root.height > 0.5
        readonly property real s: root.fillet
        readonly property real p: root.aaPad

        x: root.corner
            ? (root.cornerRight ? -s - p : 0)
            : (root.horizontal ? -s - p : (root.edge === "right" ? -p : 0))
        y: root.corner
            ? (root.cornerTop ? 0 : -s - p)
            : (root.horizontal ? (root.edge === "bottom" ? -p : 0) : -s - p)
        width: root.corner
            ? root.width + s + p
            : (root.horizontal ? root.width + s * 2 + p * 2 : root.width + p)
        height: root.corner
            ? root.height + s + p
            : (root.horizontal ? root.height + p : root.height + s * 2 + p * 2)

        readonly property vector2d u_quadSize: Qt.vector2d(width, height)
        readonly property vector2d u_bodySize: Qt.vector2d(root.width, root.height)
        readonly property vector2d u_quadOrigin: Qt.vector2d(x, y)
        readonly property real u_edgeMode: root.edgeModeInt
        readonly property real u_radius: root.br
        readonly property real u_fillet: root.fillet
        readonly property real u_borderW: root.borderWidth
        readonly property real u_dpr: root.dpr
        readonly property real u_pad: p
        readonly property color u_fillColor: root.color
        readonly property color u_borderColor: root.borderColor
        readonly property vector4d u_hole: Qt.vector4d(root.hole.x, root.hole.y, root.hole.width, root.hole.height)
        readonly property real u_holeRadius: root.holeRadius

        fragmentShader: Qt.resolvedUrl("../../stratum/shaders/docked_rect.frag.qsb")
    }

    // Software-backend fallback only (offscreen tests where ShaderEffect does not run).
    Loader {
        active: root.softwareFallback
        anchors.fill: parent
        sourceComponent: Item {
            id: swRoot
            function pathFor(W, H, s, r, du) {
                const flip = root.edge === "bottom" || root.edge === "left";
                const cw = flip ? 0 : 1;
                const ccw = flip ? 1 : 0;
                const D = root.depth;
                const map = (u, v) => {
                    u += du;
                    switch (root.edge) {
                    case "bottom":
                        return `${u} ${D - v}`;
                    case "left":
                        return `${v} ${u}`;
                    case "right":
                        return `${D - v} ${u}`;
                    }
                    return `${u} ${v}`;
                };
                const arc = (rad, sweep, u, v) => `A ${rad} ${rad} 0 0 ${sweep} ${map(u, v)}`;
                return `M ${map(0, 0)} `
                    + `${arc(s, cw, s, s)} L ${map(s, H - r)} `
                    + `${arc(r, ccw, s + r, H)} L ${map(s + W - r, H)} `
                    + `${arc(r, ccw, s + W, H - r)} L ${map(s + W, s)} `
                    + `${arc(s, cw, 2 * s + W, 0)} Z`;
            }

            function cornerPathFor(W, H, s, r, b) {
                const flipX = !root.cornerRight;
                const flipY = !root.cornerTop;
                const flip = flipX !== flipY;
                const cw = flip ? 0 : 1;
                const ccw = flip ? 1 : 0;
                const fw = root.width, fh = root.height;
                const sx = root.cornerRight ? s : 0;
                const sy = root.cornerTop ? 0 : s;
                const map = (x, y) => {
                    x += b;
                    if (flipX) x = fw - x;
                    if (flipY) y = fh - y;
                    return `${x + sx} ${y + sy}`;
                };
                const arc = (rad, sweep, x, y) => `A ${rad} ${rad} 0 0 ${sweep} ${map(x, y)}`;
                return `M ${map(-s, 0)} ${arc(s, cw, 0, s)} L ${map(0, H - r)} ${arc(r, ccw, r, H)} `
                    + `L ${map(W - s, H)} ${arc(s, cw, W, H + s)} L ${map(W, 0)} Z`;
            }

            function holePath(ox, oy) {
                const h = root.hole, r = Math.min(root.holeRadius, h.width / 2, h.height / 2);
                const x = h.x - ox, y = h.y - oy, w = h.width, ht = h.height;
                return ` M ${x + r} ${y} L ${x + w - r} ${y} A ${r} ${r} 0 0 1 ${x + w} ${y + r} L ${x + w} ${y + ht - r}`
                    + ` A ${r} ${r} 0 0 1 ${x + w - r} ${y + ht} L ${x + r} ${y + ht} A ${r} ${r} 0 0 1 ${x} ${y + ht - r}`
                    + ` L ${x} ${y + r} A ${r} ${r} 0 0 1 ${x + r} ${y} Z`;
            }

            Shape {
                id: swShape
                x: root.corner ? (root.cornerRight ? -root.fillet : 0) : (root.horizontal ? -root.fillet : 0)
                y: root.corner ? (root.cornerTop ? 0 : -root.fillet) : (root.horizontal ? 0 : -root.fillet)
                width: root.corner ? root.width + root.fillet : (root.horizontal ? root.width + root.fillet * 2 : root.width)
                height: root.corner ? root.height + root.fillet : (root.horizontal ? root.height : root.height + root.fillet * 2)
                preferredRendererType: Shape.CurveRenderer

                ShapePath {
                    fillColor: root.color
                    strokeWidth: -1
                    fillRule: root.holed ? ShapePath.OddEvenFill : ShapePath.WindingFill
                    pathHints: root.holed ? ShapePath.PathNonIntersecting : ShapePath.PathSolid | ShapePath.PathNonIntersecting
                    PathSvg {
                        path: (root.corner
                            ? swRoot.cornerPathFor(root.width, root.height, root.fillet, root.br, 0)
                            : swRoot.pathFor(root.edgeLength, root.depth, root.fillet, root.br, 0))
                            + (root.holed ? swRoot.holePath(swShape.x, swShape.y) : "")
                    }
                }
            }
        }
    }
}
