import QtQuick
import qs.modules.stratum as S

// Floating action pill over the region selector: Cancel and Record under a drawn area,
// "Record <App>" on a hovered window, and top Cancel while picking a recording area/window.
Item {
    id: pill

    property string label: ""
    property string glyph: ""
    property bool strong: false
    signal picked()

    implicitWidth: pillRow.implicitWidth + (pill.glyph !== "" ? 26 : 30)
    implicitHeight: 34

    Accessible.role: Accessible.Button
    Accessible.name: pill.label

    scale: pillArea.pressed ? 0.97 : 1.0
    Behavior on scale {
        NumberAnimation {
            duration: pillArea.pressed ? 0 : S.DS.dur(S.DS.msPress)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: S.DS.easeArrive
        }
    }

    S.MaterialSurface {
        anchors.fill: parent
        radius: S.DS.rPill
        role: pill.strong ? 2 : 1
        fillColor: pill.strong ? S.DS.accent : Qt.alpha(S.DS.bgElevated, 0.90)
        edgeColor: pill.strong ? "transparent" : S.DS.hairlineSoft
        hovered: pillArea.containsMouse
        pressed: pillArea.pressed
    }

    Row {
        id: pillRow
        anchors.centerIn: parent
        spacing: 7

        S.TGlyph {
            visible: pill.glyph !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: pill.glyph
            size: 15
            filled: pill.glyph === "fiber_manual_record"
            ink: pill.strong ? "onAccent" : (pillArea.containsMouse ? "main" : "sec")
        }

        S.TText {
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: opticalDy
            opticalCenter: true
            text: pill.label
            size: 14
            scalable: false
            wght: pill.strong ? 580 : 480
            ink: pill.strong ? "onAccent" : "main"
        }
    }

    MouseArea {
        id: pillArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPressed: S.DS.markPointer()
        onClicked: pill.picked()
    }
}
