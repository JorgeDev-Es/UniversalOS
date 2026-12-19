import qs.modules.common
import QtQuick
import QtQuick.Shapes

// The screen dimmed with one guaranteed crystal-clear hole where the picture stays 100% lit:
// the selection, or the window the pointer is over. Uses four exact outer slabs (+ optional
// rounded corner fillets) so Adreno GLES / CurveRenderer OddEvenFill bugs can never veil the interior.
Item {
    id: root
    property color color: Qt.rgba(0, 0, 0, 0.40)
    property rect hole: Qt.rect(0, 0, 0, 0)
    property real radius: 0
    // Off while dragging: the hole must follow the pointer, not trail it.
    property bool animate: false

    property real hx: hole.x
    property real hy: hole.y
    property real hw: hole.width
    property real hh: hole.height
    Behavior on hx { enabled: root.animate; animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this) }
    Behavior on hy { enabled: root.animate; animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this) }
    Behavior on hw { enabled: root.animate; animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this) }
    Behavior on hh { enabled: root.animate; animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this) }

    readonly property bool hasHole: root.hw > 0.5 && root.hh > 0.5
    readonly property real cx: Math.max(0, Math.min(root.width, Math.round(root.hx)))
    readonly property real cy: Math.max(0, Math.min(root.height, Math.round(root.hy)))
    readonly property real cw: Math.max(0, Math.min(root.width - cx, Math.round(root.hx + root.hw) - cx))
    readonly property real ch: Math.max(0, Math.min(root.height - cy, Math.round(root.hy + root.hh) - cy))
    readonly property real cr: hasHole ? Math.min(root.radius, cw / 2, ch / 2) : 0

    // Full-screen dim when no cutout is active
    Rectangle {
        visible: !root.hasHole
        anchors.fill: parent
        color: root.color
    }

    // Four exact outer dim slabs leaving (cx, cy, cw, ch) 100% untouched & un-dimmed
    Rectangle {
        visible: root.hasHole && root.cy > 0
        x: 0; y: 0
        width: root.width
        height: root.cy
        color: root.color
    }
    Rectangle {
        visible: root.hasHole && (root.cy + root.ch) < root.height
        x: 0; y: root.cy + root.ch
        width: root.width
        height: Math.max(0, root.height - (root.cy + root.ch))
        color: root.color
    }
    Rectangle {
        visible: root.hasHole && root.cx > 0 && root.ch > 0
        x: 0; y: root.cy
        width: root.cx
        height: root.ch
        color: root.color
    }
    Rectangle {
        visible: root.hasHole && (root.cx + root.cw) < root.width && root.ch > 0
        x: root.cx + root.cw; y: root.cy
        width: Math.max(0, root.width - (root.cx + root.cw))
        height: root.ch
        color: root.color
    }

    // Optional rounded corner fillets for hovered rounded window targets (simple convex wedge per corner)
    Repeater {
        model: root.hasHole && root.cr > 0.5 ? 4 : 0
        Shape {
            required property int index
            readonly property real r: root.cr
            readonly property bool isRight: index === 1 || index === 3
            readonly property bool isBottom: index >= 2
            x: isRight ? root.cx + root.cw - r : root.cx
            y: isBottom ? root.cy + root.ch - r : root.cy
            width: r
            height: r
            preferredRendererType: Shape.CurveRenderer

            ShapePath {
                fillColor: root.color
                strokeWidth: -1
                PathSvg {
                    path: index === 0 ? `M 0 0 L ${r} 0 A ${r} ${r} 0 0 0 0 ${r} Z`
                        : index === 1 ? `M 0 0 L ${r} 0 L ${r} ${r} A ${r} ${r} 0 0 0 0 0 Z`
                        : index === 2 ? `M 0 0 A ${r} ${r} 0 0 0 ${r} ${r} L 0 ${r} Z`
                        : `M ${r} 0 L ${r} ${r} L 0 ${r} A ${r} ${r} 0 0 0 ${r} 0 Z`
                }
            }
        }
    }
}
