import QtQuick
import qs.modules.stratum as S

// A way out in the strip: drawn 24 tall, its target the strip's full height and a little either side.
// The primary way forward wears Ceramic Alabaster (role 2); secondary actions stay quiet borderless tonal pills.
Item {
    id: pill
    property string text
    property bool ring: false
    property var action: null
    implicitWidth: words.implicitWidth + 22
    implicitHeight: 24

    Accessible.role: Accessible.Button
    Accessible.name: pill.text

    scale: area.pressed ? 0.96 : 1.0
    Behavior on scale {
        NumberAnimation {
            duration: area.pressed ? 0 : S.DS.dur(S.DS.msPress)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: S.DS.easeArrive
        }
    }

    S.MaterialSurface {
        anchors.fill: parent
        role: pill.ring ? 2 : 1
        radius: S.DS.rPill
        hovered: area.containsMouse
        pressed: area.pressed
        fillColor: pill.ring ? S.DS.accent
            : area.pressed ? S.DS.washActive
            : area.containsMouse ? S.DS.washHover
            : S.DS.washSubtle
        edgeColor: "transparent"
    }

    StripWords {
        id: words
        anchors.centerIn: parent
        text: pill.text
        point: pill.ring
        wght: pill.ring ? 580 : 480
        ink: pill.ring ? "onAccent" : (area.containsMouse ? "main" : "sec")
    }

    MouseArea {
        id: area
        anchors.fill: parent
        anchors.leftMargin: -6
        anchors.rightMargin: -6
        anchors.topMargin: -5
        anchors.bottomMargin: -5
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPressed: S.DS.markPointer()
        onClicked: pill.action?.()
    }
}
