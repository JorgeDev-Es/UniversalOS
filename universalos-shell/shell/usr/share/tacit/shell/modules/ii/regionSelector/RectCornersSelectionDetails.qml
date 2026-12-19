import qs.modules.common
import qs.modules.stratum as S
import qs.modules.tacit.capture
import QtQuick

Item {
    id: root
    required property real regionX
    required property real regionY
    required property real regionWidth
    required property real regionHeight
    required property real mouseX
    required property real mouseY
    required property color color
    required property color overlayColor
    property bool showAimLines: Config.options.regionSelector.rect.showAimLines
    property real topClipY: 0

    // Active recording frame (Post phase): red hairline + two outer corner brackets outside the captured pixels.
    property bool breathingBorderOnly: false
    readonly property color recordRed: S.DS.risk

    // Dimmed darkroom scrim with a lit cutout where the selection or hovered window sits.
    property rect lit: Qt.rect(root.regionX, root.regionY, root.regionWidth, root.regionHeight)
    property real litRadius: 0
    property bool animateLit: false

    ScrimHole {
        z: 1
        anchors.fill: parent
        visible: !root.breathingBorderOnly
        color: root.overlayColor
        hole: root.lit
        radius: root.litRadius
        animate: root.animateLit
    }

    // Precision selection hairline sitting 1px outside the captured region.
    Rectangle {
        id: selectionBorder
        z: 9
        visible: root.regionWidth > 0 && root.regionHeight > 0
        x: Math.round(root.regionX) - 1
        y: Math.round(root.regionY) - 1
        width: Math.round(root.regionWidth) + 2
        height: Math.round(root.regionHeight) + 2
        color: "transparent"
        border.width: 1
        border.color: root.breathingBorderOnly ? Qt.alpha(root.recordRed, 0.72) : root.color
        opacity: 0.95

        // Subtle precision corner ticks during active selection drag (outside the captured box).
        Repeater {
            model: (!root.breathingBorderOnly && root.regionWidth >= 18 && root.regionHeight >= 18) ? 4 : 0
            Item {
                required property int index
                readonly property bool isRight: index === 1 || index === 3
                readonly property bool isBottom: index >= 2
                x: isRight ? selectionBorder.width - 7 : -1
                y: isBottom ? selectionBorder.height - 7 : -1
                width: 8
                height: 8

                Rectangle {
                    y: parent.isBottom ? 6.5 : 0
                    width: 8
                    height: 1.5
                    radius: 0.75
                    color: root.color
                }
                Rectangle {
                    x: parent.isRight ? 6.5 : 0
                    width: 1.5
                    height: 8
                    radius: 0.75
                    color: root.color
                }
            }
        }

        // Recording corner brackets: top-left and bottom-right, 14 px x 2 px, outside the hairline.
        Repeater {
            model: root.breathingBorderOnly ? [0, 1] : []
            Item {
                required property int modelData
                x: modelData === 0 ? -2 : selectionBorder.width - 12
                y: modelData === 0 ? -2 : selectionBorder.height - 12
                width: 14
                height: 14
                Rectangle {
                    y: modelData === 0 ? 0 : 12
                    width: 14
                    height: 2
                    color: root.recordRed
                }
                Rectangle {
                    x: modelData === 0 ? 0 : 12
                    width: 2
                    height: 14
                    color: root.recordRed
                }
            }
        }
    }

    // Quiet crosshair aim lines (clipped cleanly below the top notch strip so they never bleed through the bar)
    Rectangle {
        visible: root.showAimLines && !root.breathingBorderOnly
        opacity: 0.16
        z: 2
        x: Math.round(root.mouseX)
        anchors {
            top: parent.top
            topMargin: root.topClipY
            bottom: parent.bottom
        }
        width: 1
        color: root.color
    }
    Rectangle {
        visible: root.showAimLines && !root.breathingBorderOnly
        opacity: 0.16
        z: 2
        y: Math.round(root.mouseY)
        anchors {
            left: parent.left
            right: parent.right
        }
        height: 1
        color: root.color
    }
}
