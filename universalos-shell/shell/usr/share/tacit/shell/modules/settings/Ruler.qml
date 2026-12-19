import QtQuick
import QtQuick.Controls
import qs.modules.stratum as S

// Stratum precision slider with comfortable 6px track, 18px thumb, 36px hit area, and muted disabled state.
Slider {
    id: ruler
    property string label: ""
    property bool fill: false
    readonly property real wordArea: ruler.label.length > 0 ? 64 : 0
    implicitWidth: 240
    width: ruler.fill && parent ? parent.width : implicitWidth
    implicitHeight: 36
    padding: 0
    rightPadding: ruler.wordArea
    live: true

    signal settled()
    onPressedChanged: if (!ruler.pressed) ruler.settled()
    onMoved: if (!ruler.pressed) keysRest.restart()
    Timer {
        id: keysRest
        interval: 350
        onTriggered: ruler.settled()
    }

    background: Item {
        x: ruler.leftPadding
        width: ruler.availableWidth
        height: ruler.height
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            height: 6
            radius: 3
            color: Qt.rgba(0.02, 0.02, 0.025, 0.72)
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.14)
            Rectangle {
                width: Math.max(6, parent.width * ruler.visualPosition)
                height: parent.height
                radius: 3
                color: ruler.enabled ? S.DS.accent : S.DS.inkFaint
                opacity: ruler.enabled ? 1.0 : 0.45
            }
        }
    }
    handle: Rectangle {
        x: ruler.leftPadding + ruler.visualPosition * (ruler.availableWidth - width)
        anchors.verticalCenter: parent.verticalCenter
        width: ruler.pressed ? 20 : 18
        height: width
        radius: width * 0.5
        color: ruler.enabled ? S.DS.inkMain : S.DS.inkFaint
        opacity: ruler.enabled ? 1.0 : 0.45
        border.width: 1
        border.color: Qt.rgba(0, 0, 0, 0.45)
        Behavior on width { NumberAnimation { duration: ruler.pressed ? 0 : S.DS.dur(S.DS.msPress) } }
    }

    S.TText {
        visible: ruler.label.length > 0
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: ruler.wordArea - 10
        horizontalAlignment: Text.AlignRight
        text: ruler.label
        role: "meta"
        size: 13
        tabular: true
        wght: 480
        ink: ruler.enabled ? "sec" : "faint"
        elide: Text.ElideRight
    }
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        cursorShape: ruler.enabled ? (ruler.pressed ? Qt.ClosedHandCursor : Qt.PointingHandCursor) : Qt.ArrowCursor
    }
}
