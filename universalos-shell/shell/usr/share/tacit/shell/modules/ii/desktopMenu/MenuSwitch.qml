import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.stratum as S

// Stratum menu toggle row with tactile TSwitch.
Item {
    id: root
    property string glyph: ""
    property string label: ""
    property bool on: false
    signal flipped(bool value)

    Layout.fillWidth: true
    implicitWidth: rowContent.implicitWidth + 24
    implicitHeight: 38

    S.MaterialSurface {
        anchors.fill: parent
        radius: S.DS.rControl
        role: 1
        fillColor: ma.containsMouse ? S.DS.washHover : "transparent"
        hovered: ma.containsMouse
        pressed: ma.pressed
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPressed: S.DS.markPointer()
        onClicked: root.flipped(!root.on)
    }

    RowLayout {
        id: rowContent
        anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
        spacing: 10
        S.TGlyph {
            text: root.glyph
            filled: root.on
            size: 18
            ink: root.on ? "accent" : ma.containsMouse ? "main" : "sec"
        }
        S.TText {
            Layout.fillWidth: true
            text: root.label
            elide: Text.ElideRight
            role: "row"
            size: 14
            wght: root.on ? 520 : 450
            ink: "main"
        }
        S.TSwitch {
            checked: root.on
            accessibleLabel: root.label
            onToggled: value => root.flipped(value)
        }
    }
}
