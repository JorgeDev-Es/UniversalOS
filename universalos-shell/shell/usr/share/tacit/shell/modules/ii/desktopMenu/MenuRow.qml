import QtQuick
import QtQuick.Layouts
import qs.modules.stratum as S

// One Stratum menu row: glyph, label, then a count or chevron. `open` marks the row whose panel is out.
Item {
    id: root
    property string glyph: ""
    property string label: ""
    property string hint: ""
    property string trail: ""
    property bool open: false
    signal clicked()

    Layout.fillWidth: true
    implicitWidth: rowContent.implicitWidth + 24
    implicitHeight: 38

    scale: ma.pressed ? 0.97 : 1.0
    Behavior on scale { NumberAnimation { duration: ma.pressed ? 0 : S.DS.dur(S.DS.msPress) } }

    S.MaterialSurface {
        anchors.fill: parent
        radius: S.DS.rControl
        role: 1
        fillColor: root.open ? S.DS.washActive : ma.containsMouse ? S.DS.washHover : "transparent"
        hovered: ma.containsMouse
        pressed: ma.pressed
    }

    RowLayout {
        id: rowContent
        anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
        spacing: 10
        S.TGlyph {
            text: root.glyph
            size: 18
            ink: root.open ? "accent" : ma.containsMouse ? "main" : "sec"
        }
        S.TText {
            Layout.fillWidth: true
            text: root.label
            role: "row"
            size: 14
            wght: root.open ? 540 : 450
            ink: "main"
        }
        S.TText {
            visible: root.hint.length > 0
            text: root.hint
            role: "meta"
            size: 13
            tabular: true
            ink: "meta"
        }
        S.TGlyph {
            visible: root.trail.length > 0
            text: root.trail
            size: 17
            ink: root.open ? "accent" : "meta"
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
