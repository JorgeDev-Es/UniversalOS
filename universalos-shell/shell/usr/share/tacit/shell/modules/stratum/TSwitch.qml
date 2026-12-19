import QtQuick

// Controlled tactile Stratum switch (emits toggled(!checked) without breaking caller bindings).
Item {
    id: sw

    property bool checked: false
    property string accessibleLabel: "Toggle"
    signal toggled(bool value)

    implicitWidth: 36
    implicitHeight: 20

    activeFocusOnTab: visible
    Accessible.role: Accessible.CheckBox
    Accessible.name: accessibleLabel
    Accessible.checked: checked

    Keys.onReturnPressed: event => { sw.toggled(!sw.checked); event.accepted = true; }
    Keys.onEnterPressed:  event => { sw.toggled(!sw.checked); event.accepted = true; }
    Keys.onSpacePressed:  event => { sw.toggled(!sw.checked); event.accepted = true; }

    scale: ma.pressed ? 0.96 : 1.0
    Behavior on scale { NumberAnimation { duration: ma.pressed ? 0 : DS.dur(DS.msPress) } }

    MaterialSurface {
        anchors.fill: parent
        radius: DS.rPill
        role: sw.checked ? 2 : 0
        fillColor: sw.checked ? DS.accent : DS.washSubtle
        edgeColor: "transparent"
        hovered: ma.containsMouse || sw.activeFocus
        pressed: ma.pressed
    }

    TFocusRing {
        shown: sw.activeFocus
        corner: DS.rPill
    }

    Rectangle {
        readonly property real kw: ma.pressed ? 17 : 14
        width: kw
        height: 14
        radius: 7
        y: 3
        x: sw.checked ? parent.width - width - 3 : 3
        color: sw.checked ? DS.accentInk : (ma.containsMouse ? DS.inkMain : DS.inkSec)

        Behavior on x { NumberAnimation { duration: DS.dur(180); easing.type: Easing.BezierSpline; easing.bezierCurve: DS.easeArrive } }
        Behavior on width { NumberAnimation { duration: ma.pressed ? 0 : DS.dur(DS.msPress) } }
        Behavior on color { ColorAnimation { duration: DS.dur(DS.msHover) } }
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        anchors.margins: -6
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPressed: DS.markPointer()
        onClicked: sw.toggled(!sw.checked)
    }
}
