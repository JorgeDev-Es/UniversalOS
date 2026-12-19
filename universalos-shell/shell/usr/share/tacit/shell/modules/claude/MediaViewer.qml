import QtQuick
import Quickshell
import qs.modules.common.functions
import qs.modules.stratum as S
import "../viewer/Info.js" as Info

// One image at full size over the window: dimmed backdrop, the picture fitted, its plain title and
// Open (the default app for pictures) below in a calm borderless pill. Click outside or Esc closes.
Rectangle {
    id: viewer
    property string path: ""
    // A picture the agent renders again keeps its path, and Image caches by URL: each opening asks
    // for the file under a new URL so what is shown is what is on disk now.
    property int rev: 0
    signal closed()
    function show(p) { viewer.rev++; viewer.path = p; viewer.visible = true; viewer.forceActiveFocus(); }
    function hide() { viewer.visible = false; viewer.closed(); }

    visible: false
    color: Qt.rgba(0, 0, 0, 0.72)
    opacity: visible ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: S.DS.dur(150) } }
    focus: visible
    Keys.onEscapePressed: viewer.hide()

    MouseArea { anchors.fill: parent; onClicked: viewer.hide() }
    // The picture itself is not "outside": the dismiss area above covers the whole window, so the
    // painted rect takes its own clicks and keeps them. Not the Image's box - that is letterboxed,
    // and the bands beside the picture are outside it.
    MouseArea {
        anchors.centerIn: pic
        width: pic.paintedWidth
        height: pic.paintedHeight
    }

    Image {
        id: pic
        anchors { centerIn: parent; verticalCenterOffset: -18 }
        width: parent.width - 96
        height: parent.height - 140
        source: viewer.path.length ? `${FileUtils.fileUrl(viewer.path)}?${viewer.rev}` : ""
        fillMode: Image.PreserveAspectFit
        // a screenshot is decoded at whatever size it was taken: nothing here ever draws more than
        // this box, and the full decode of a 4K one is tens of megabytes held for one look
        sourceSize.width: Math.round(pic.width)
        sourceSize.height: Math.round(pic.height)
        asynchronous: true
        smooth: true
        mipmap: true
        scale: viewer.visible ? 1 : 0.96
        Behavior on scale { NumberAnimation { duration: S.DS.dur(180); easing.type: Easing.OutCubic } }
    }
    Rectangle {
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 26 }
        width: barRow.implicitWidth + 24
        height: 40
        radius: S.DS.rPill
        color: S.DS.panelGround
        MouseArea { anchors.fill: parent }
        Row {
            id: barRow
            anchors.centerIn: parent
            spacing: 10
            S.TText {
                anchors.verticalCenter: parent.verticalCenter
                text: viewer.path.length ? Info.title(viewer.path.split("/").pop(), "image", 0) : ""
                role: "row"
                size: 14
                wght: 500
                ink: "main"
            }
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: openRow.implicitWidth + 16
                height: 28
                radius: S.DS.rPill
                color: openArea.pressed ? S.DS.washActive
                     : openArea.containsMouse ? S.DS.washHover : S.DS.washSubtle
                Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                Row {
                    id: openRow
                    anchors.centerIn: parent
                    spacing: 6
                    S.TGlyph { anchors.verticalCenter: parent.verticalCenter; text: "open_in_new"; size: 15; ink: openArea.containsMouse ? "main" : "sec" }
                    S.TText { anchors.verticalCenter: parent.verticalCenter; text: "Open"; role: "row"; size: 13; wght: 500; ink: openArea.containsMouse ? "main" : "sec" }
                }
                MouseArea { id: openArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Qt.openUrlExternally(FileUtils.fileUrl(viewer.path)) }
            }
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 28
                height: 28
                radius: S.DS.rPill
                color: closeArea.pressed ? S.DS.washActive
                     : closeArea.containsMouse ? S.DS.washHover : "transparent"
                Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                S.TGlyph { anchors.centerIn: parent; text: "close"; size: 16; ink: closeArea.containsMouse ? "main" : "sec" }
                MouseArea { id: closeArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: viewer.hide() }
            }
        }
    }
}
