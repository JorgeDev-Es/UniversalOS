import QtQuick

// Irreversible or destructive Stratum hold-to-confirm action.
// Renders calm main-ink text with a 2px bottom progress line (zero thick red pills).
Item {
    id: hold

    property string text: ""
    property string riskHint: ""
    property string tooltip: ""
    property bool tooltipBelow: true
    property int holdMs: 900
    enabled: true
    property bool compact: false

    readonly property real progress: _progress
    readonly property bool holding: _holding

    property real _progress: 0.0
    Behavior on _progress {
        enabled: !hold._holding && !hold._committing
        NumberAnimation {
            duration: DS.dur(180)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: DS.easeArrive
        }
    }
    property bool _holding: false
    property bool _committing: false
    property bool _impactFlash: false
    property bool _pointerHeld: false
    property bool _keyHeld: false
    property point _pressOrigin: Qt.point(0, 0)

    signal confirmed()
    signal canceled()

    readonly property int padX: compact ? 10 : 14

    implicitHeight: Math.round((compact ? 28 : 40) * Math.max(1.0, DS.fontScale))
    implicitWidth: Math.max(compact ? 48 : 120, contentRow.implicitWidth + padX * 2)

    activeFocusOnTab: (enabled && visible) || activeFocus
    Accessible.role: Accessible.Button
    Accessible.name: text

    function _beginHold() {
        if (!hold.enabled || hold._committing || hold._holding)
            return;
        hold._holding = true;
        hold._progress = 0.0;
    }

    function _cancelHold() {
        if (!hold._holding || hold._committing)
            return;
        hold._holding = false;
        hold._pointerHeld = false;
        hold._keyHeld = false;
        hold._progress = 0.0;
        hold.canceled();
    }

    function _completeHold() {
        hold._holding = false;
        hold._pointerHeld = false;
        hold._keyHeld = false;
        if (DS.reduceMotion) {
            hold._impactFlash = false;
            hold._committing = true;
            hold._progress = 0.0;
            hold._committing = false;
            hold.confirmed();
            return;
        }
        hold._committing = true;
        hitstopTimer.restart();
    }

    onVisibleChanged: if (!visible && hold._holding) hold._cancelHold()
    onEnabledChanged: if (!enabled && hold._holding) hold._cancelHold()
    onActiveFocusChanged: if (!activeFocus && hold._holding) hold._cancelHold()

    Keys.onPressed: event => {
        if (!hold.enabled)
            return;
        if (event.key === Qt.Key_Escape && hold._holding) {
            hold._cancelHold();
            event.accepted = true;
            return;
        }
        if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            event.accepted = true;
            if (event.isAutoRepeat)
                return;
            hold._keyHeld = true;
            hold._beginHold();
        }
    }

    Keys.onReleased: event => {
        if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            event.accepted = true;
            if (event.isAutoRepeat)
                return;
            if (hold._keyHeld)
                hold._cancelHold();
        }
    }

    NumberAnimation {
        id: holdAnim
        target: hold
        property: "_progress"
        from: 0.0
        to: 1.0
        duration: Math.max(50, hold.holdMs)
        running: hold._holding && hold.visible && hold.enabled && !hold._committing && (!hold._keyHeld || hold.activeFocus)
        onFinished: {
            if (hold._holding && hold._progress >= 0.999)
                hold._completeHold();
        }
    }

    // 36ms tactile Hitstop before subtle 90ms Impact Frame flash and confirmed()
    Timer {
        id: hitstopTimer
        interval: 36
        repeat: false
        onTriggered: {
            hold._impactFlash = true;
            impactTimer.restart();
        }
    }

    Timer {
        id: impactTimer
        interval: 90
        repeat: false
        onTriggered: {
            hold._impactFlash = false;
            hold._progress = 0.0;
            hold._committing = false;
            hold.confirmed();
        }
    }

    scale: (hold._holding || hold._committing) ? 0.97 : 1.0
    Behavior on scale {
        NumberAnimation {
            duration: (hold._holding || hold._committing) ? 0 : DS.dur(DS.msPress)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: DS.easeArrive
        }
    }

    MaterialSurface {
        id: surf
        anchors.fill: parent
        radius: DS.rThumb
        role: 1
        fillColor: hold._impactFlash ? DS.washActive : DS.washHover
        edgeColor: "transparent"
        hovered: hold.enabled && (ma.containsMouse || hold._holding || hold.activeFocus)
        pressed: hold.enabled && hold._holding
        opacity: hold._impactFlash ? 1.0
               : ((ma.containsMouse || hold._holding || hold.activeFocus) && hold.enabled ? 1.0 : 0.0)
        Behavior on opacity { NumberAnimation { duration: DS.dur(DS.msHover) } }
    }

    TFocusRing {
        shown: hold.activeFocus
        corner: DS.rThumb
    }

    Row {
        id: contentRow
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -1
        spacing: 8

        TText {
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: opticalDy
            opticalCenter: true
            text: hold.text
            role: "row"
            size: hold.compact ? 13 : 14
            wght: 480
            ink: hold.enabled ? "main" : "meta"
        }

        TText {
            visible: hold.riskHint.length > 0
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: opticalDy
            opticalCenter: true
            text: hold.riskHint
            role: "meta"
            size: 13
            wght: 440
            ink: "risk"
        }
    }

    Item {
        id: track
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: hold.padX
        anchors.rightMargin: hold.padX
        anchors.bottom: parent.bottom
        anchors.bottomMargin: hold.compact ? 3 : 5
        height: 2

        Rectangle {
            anchors.fill: parent
            radius: 1
            color: Qt.rgba(DS.inkMain.r, DS.inkMain.g, DS.inkMain.b, 0.16)
        }

        Rectangle {
            anchors.left: parent.left
            anchors.top: parent.top
            height: 2
            width: Math.round(parent.width * Math.max(0.0, Math.min(1.0, hold._progress)))
            radius: 1
            color: DS.risk
        }
    }

    TTooltip {
        text: hold.tooltip
        hovered: ma.containsMouse && !ma.pressed && hold.enabled && !hold._holding
        below: hold.tooltipBelow
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        enabled: hold.enabled
        hoverEnabled: true
        cursorShape: hold.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor

        onPressed: mouse => {
            if (!hold.enabled)
                return;
            DS.markPointer();
            hold._pointerHeld = true;
            hold._pressOrigin = Qt.point(mouse.x, mouse.y);
            hold._beginHold();
        }

        onPositionChanged: mouse => {
            if (!hold._pointerHeld || !hold._holding)
                return;
            const outBounds = mouse.x < -24 || mouse.x > width + 24 || mouse.y < -24 || mouse.y > height + 24;
            const dx = mouse.x - hold._pressOrigin.x;
            const dy = mouse.y - hold._pressOrigin.y;
            const drift = Math.sqrt(dx * dx + dy * dy);
            if (outBounds || drift > 24)
                hold._cancelHold();
        }

        onReleased: {
            if (hold._pointerHeld)
                hold._cancelHold();
        }

        onCanceled: {
            if (hold._pointerHeld)
                hold._cancelHold();
        }
    }
}
