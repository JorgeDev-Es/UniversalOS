import QtQuick

// Quiet Tacit knobless pill slider (borderless track, smooth fill, gentle hover thicken, keyboard stepping).
Item {
    id: sl

    property real value: 0.5
    property real from: 0.0
    property real to: 1.0
    property real stepSize: 0.0
    property real trackHeight: 6
    property color fillColor: DS.accent
    property string accessibleLabel: "Slider"
    signal moved(real newValue)

    readonly property real norm: Math.max(0, Math.min(1, (value - from) / Math.max(0.0001, to - from)))
    readonly property bool engaged: ma.containsMouse || ma.pressed || sl.activeFocus

    implicitWidth: 152
    implicitHeight: Math.max(26, Math.round(sl.trackHeight + 10))

    activeFocusOnTab: visible
    Accessible.role: Accessible.Slider
    Accessible.name: accessibleLabel

    function emitStep(delta) {
        const s = stepSize > 0 ? stepSize : (to - from) * 0.1;
        const next = Math.max(from, Math.min(to, value + delta * s));
        moved(next);
    }

    Keys.onLeftPressed:  event => { emitStep(-1); event.accepted = true; }
    Keys.onRightPressed: event => { emitStep(1);  event.accepted = true; }
    Keys.onDownPressed:  event => { emitStep(-1); event.accepted = true; }
    Keys.onUpPressed:    event => { emitStep(1);  event.accepted = true; }

    Rectangle {
        id: track
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        height: sl.engaged ? sl.trackHeight + 2 : sl.trackHeight
        radius: height * 0.5
        color: Qt.alpha(DS.inkMain, DS.darkMode ? 0.32 : 0.22)
        Behavior on height { NumberAnimation { duration: DS.dur(120); easing.type: Easing.OutCubic } }

        Repeater {
            model: sl.stepSize > 0 ? Math.min(12, Math.round((sl.to - sl.from) / sl.stepSize) + 1) : 0
            Rectangle {
                required property int index
                readonly property int total: Math.max(1, Math.round((sl.to - sl.from) / sl.stepSize))
                x: Math.round((index / total) * Math.max(1, track.width - 2))
                anchors.verticalCenter: parent.verticalCenter
                width: 2; height: 2; radius: 1
                color: Qt.alpha(DS.inkMain, 0.22)
            }
        }

        Rectangle {
            id: fillBar
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            width: sl.norm <= 0.002 ? 0 : Math.max(track.height, Math.round(track.width * sl.norm))
            height: parent.height
            radius: height * 0.5
            color: sl.fillColor
        }
    }

    TFocusRing {
        shown: sl.activeFocus
        corner: DS.rPill
        outset: 1
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        anchors.margins: -6
        hoverEnabled: true
        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.PointingHandCursor
        function updateFromMouse(mx) {
            const lx = ma.mapToItem(track, mx, 0).x;
            const raw = Math.max(0, Math.min(1, lx / Math.max(1, track.width)));
            let next = sl.from + raw * (sl.to - sl.from);
            if (sl.stepSize > 0) next = Math.round((next - sl.from) / sl.stepSize) * sl.stepSize + sl.from;
            sl.moved(Math.max(sl.from, Math.min(sl.to, next)));
        }
        onPressed: mouse => { DS.markPointer(); updateFromMouse(mouse.x); }
        onPositionChanged: mouse => { if (pressed) updateFromMouse(mouse.x); }
    }
}
