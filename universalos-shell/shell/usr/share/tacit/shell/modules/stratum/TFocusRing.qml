import QtQuick

// Keyboard-only 2px accent focus ring (shown on Tab navigation, hidden on pointer click).
Rectangle {
    id: ring

    property bool shown: false
    property real corner: DS.rControl
    property real outset: 2

    anchors.fill: parent
    anchors.margins: -outset
    radius: corner >= 900 ? 999 : corner + outset
    color: "transparent"
    border.width: 2
    border.color: DS.accent
    opacity: (shown && DS.keyboardNavActive) ? 1.0 : 0.0
    visible: opacity > 0.005
    z: 20

    Behavior on opacity { NumberAnimation { duration: DS.dur(DS.msHover) } }
}
