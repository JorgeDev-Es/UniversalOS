import QtQuick
import QtQuick.Shapes
import qs.modules.common
import qs.modules.common.functions
import qs.modules.stratum as S

// Live desktop preview miniature for Settings > Appearance using Stratum MediaSquircle (works on GPU and software).
Item {
    id: mini
    property string wallpaper: ""
    property color ground: S.DS.baseWarm
    property real seeThrough: 0.15
    readonly property real k: width / 1920
    readonly property url wallUrl: mini.wallpaper.length > 0
        ? "file://" + mini.wallpaper.split("/").map(encodeURIComponent).join("/")
        : ""
    implicitWidth: 480
    implicitHeight: width * 9 / 16

    S.MediaSquircle {
        anchors.fill: parent
        sourceUrl: mini.wallUrl
        radius: 10
        rimAlpha: 0.14
        fallbackColor: S.DS.baseCool
    }

    // Scaled Stratum window preview over the wallpaper
    Item {
        id: win
        x: 340 * mini.k
        y: 170 * mini.k
        width: 1240 * mini.k
        height: 820 * mini.k

        Rectangle {
            anchors.fill: parent
            radius: Math.max(6, 18 * mini.k)
            color: ColorUtils.transparentize(S.DS.baseCool, Math.min(0.45, mini.seeThrough))
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.14)
        }
        // Lifted Plane 0 reading sheet inside the miniature window
        Rectangle {
            x: 240 * mini.k
            y: 16 * mini.k
            width: parent.width - x - 16 * mini.k
            height: parent.height - 32 * mini.k
            radius: Math.max(4, 10 * mini.k)
            color: ColorUtils.transparentize(mini.ground, Math.min(0.25, mini.seeThrough * 0.5))
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.08)
        }
        // Mini rail ticks
        Column {
            x: 24 * mini.k
            y: 52 * mini.k
            spacing: Math.max(4, 14 * mini.k)
            Repeater {
                model: [130, 105, 140, 96]
                Rectangle {
                    required property int modelData
                    required property int index
                    width: Math.max(18, modelData * mini.k)
                    height: Math.max(2, 6 * mini.k)
                    radius: height * 0.5
                    color: index === 0 ? S.DS.accent : Qt.rgba(1, 1, 1, 0.24)
                }
            }
        }
        // Mini reading sheet lines
        Column {
            x: 280 * mini.k
            y: 68 * mini.k
            spacing: Math.max(5, 18 * mini.k)
            Rectangle {
                width: Math.max(44, 240 * mini.k)
                height: Math.max(4, 14 * mini.k)
                radius: height * 0.5
                color: Qt.rgba(1, 1, 1, 0.55)
            }
            Repeater {
                model: [420, 340, 460, 290]
                Rectangle {
                    required property int modelData
                    width: Math.max(40, modelData * mini.k)
                    height: Math.max(2, 7 * mini.k)
                    radius: height * 0.5
                    color: Qt.rgba(1, 1, 1, 0.20)
                }
            }
        }
    }

    // Concave notch docked into the top edge
    Shape {
        id: notch
        readonly property real w: 400 * mini.k
        readonly property real h: 36 * mini.k
        readonly property real c: 9 * mini.k
        readonly property real r: 14 * mini.k
        x: (mini.width - w) / 2 - c
        width: w + 2 * c
        height: h
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: "#0c0a0a"
            strokeColor: "transparent"
            startX: 0
            startY: 0
            PathArc { x: notch.c; y: notch.c; radiusX: notch.c; radiusY: notch.c; direction: PathArc.Clockwise }
            PathLine { x: notch.c; y: notch.h - notch.r }
            PathArc { x: notch.c + notch.r; y: notch.h; radiusX: notch.r; radiusY: notch.r; direction: PathArc.Counterclockwise }
            PathLine { x: notch.c + notch.w - notch.r; y: notch.h }
            PathArc { x: notch.c + notch.w; y: notch.h - notch.r; radiusX: notch.r; radiusY: notch.r; direction: PathArc.Counterclockwise }
            PathLine { x: notch.c + notch.w; y: notch.c }
            PathArc { x: notch.w + 2 * notch.c; y: 0; radiusX: notch.c; radiusY: notch.c; direction: PathArc.Clockwise }
            PathLine { x: 0; y: 0 }
        }
    }
}
