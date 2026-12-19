import QtQuick
import QtQuick.Layouts
import qs.modules.stratum as S

// Stratum choice tile: borderless washActive when active, washHover on pointer hover.
Item {
    id: root
    property string glyph: ""
    property string label: ""
    property bool on: false
    signal clicked()

    Layout.fillWidth: true
    Layout.preferredWidth: 1
    implicitWidth: tileCol.implicitWidth + 16
    implicitHeight: 54

    scale: ma.pressed ? 0.97 : 1.0
    Behavior on scale { NumberAnimation { duration: ma.pressed ? 0 : S.DS.dur(S.DS.msPress) } }

    S.MaterialSurface {
        anchors.fill: parent
        radius: S.DS.rCard
        role: 1
        fillColor: root.on ? S.DS.washActive : ma.containsMouse ? S.DS.washHover : "transparent"
        hovered: ma.containsMouse
        pressed: ma.pressed
    }

    Column {
        id: tileCol
        anchors.centerIn: parent
        spacing: 3
        S.TGlyph {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.glyph
            filled: root.on
            size: 20
            ink: root.on ? "accent" : ma.containsMouse ? "main" : "sec"
        }
        S.TText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.label
            role: "meta"
            size: 13
            wght: root.on ? 540 : 450
            ink: root.on ? "main" : ma.containsMouse ? "main" : "sec"
        }
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPressed: S.DS.markPointer()
        onClicked: root.clicked()
    }
}
