import QtQuick
import QtQuick.Effects
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S

// The menu's picture row, drawn in Stratum Arena language: rThumb radius, subtle hairline edge,
// pointed card expands smoothly, active wallpaper carries a calm accent check badge.
Item {
    id: root
    property var model: []
    property bool hasCurrent: true   // false when the first entry is not the wallpaper in use
    property real cardW: 60
    property real wideW: 108
    property real cardH: 62
    property int hovered: -1
    readonly property int pointed: root.hovered >= 0 ? root.hovered : 0
    signal picked(string path, int index)

    implicitHeight: root.cardH + 8

    ListView {
        id: list
        anchors.fill: parent
        clip: true
        orientation: ListView.Horizontal
        spacing: 8
        leftMargin: 2
        rightMargin: 2
        topMargin: 4
        model: root.model
        boundsBehavior: Flickable.StopAtBounds

        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: event => {
                const lo = list.originX - list.leftMargin;
                const hi = Math.max(lo, list.originX + list.contentWidth + list.rightMargin - list.width);
                list.contentX = Math.max(lo, Math.min(hi, list.contentX - (event.angleDelta.y + event.angleDelta.x)));
            }
        }

        delegate: Item {
            id: cell
            required property var modelData
            required property int index
            readonly property bool isPointed: cell.index === root.pointed
            width: cell.isPointed ? root.wideW : root.cardW
            height: root.cardH
            Behavior on width {
                NumberAnimation { duration: S.DS.dur(220); easing.type: Easing.BezierSpline; easing.bezierCurve: S.DS.easeArrive }
            }

            Rectangle {
                anchors.fill: parent
                radius: S.DS.rThumb
                color: S.DS.washWell
            }
            Image {
                id: picture
                anchors.fill: parent
                visible: false
                source: cell.modelData ? FileUtils.fileUrl(FileUtils.trimFileProtocol(cell.modelData)) : ""
                asynchronous: true
                sourceSize: Qt.size(368, 208)
                fillMode: Image.PreserveAspectCrop
            }
            Rectangle {
                id: pictureMask
                anchors.fill: parent
                radius: S.DS.rThumb
                visible: false
                layer.enabled: true
            }
            MultiEffect {
                anchors.fill: parent
                source: picture
                maskEnabled: true
                maskSource: pictureMask
            }
            Rectangle {
                anchors.fill: parent
                radius: S.DS.rThumb
                color: "transparent"
                border.width: 1
                border.color: cell.isPointed && root.hovered >= 0 ? Qt.alpha(S.DS.accent, 0.72) : S.DS.hairlineSoft
            }
            Rectangle {
                visible: root.hasCurrent && cell.index === 0
                anchors.left: parent.left
                anchors.bottom: parent.bottom
                anchors.margins: 6
                width: 20
                height: 20
                radius: 10
                color: S.DS.accent
                S.TGlyph {
                    anchors.centerIn: parent
                    text: "check"
                    size: 14
                    ink: "onAccent"
                }
            }
            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: root.hovered = cell.index
                onExited: if (root.hovered === cell.index) root.hovered = -1
                onClicked: root.picked(cell.modelData, cell.index)
            }
        }
    }
}
