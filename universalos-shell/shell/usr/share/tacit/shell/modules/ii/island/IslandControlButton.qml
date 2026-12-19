import QtQuick
import qs.modules.common.widgets
import qs.modules.stratum as S

/**
 * Round Stratum icon button for the island's expanded states (replaces legacy RippleButton).
 */
Item {
    id: button

    property string glyph: ""
    property real iconSize: 20
    property bool toggled: false
    property bool primary: false
    property bool filledGlyph: false
    signal activated()

    implicitWidth: 32
    implicitHeight: 32

    activeFocusOnTab: button.enabled && button.visible
    Accessible.role: Accessible.Button
    Accessible.name: button.glyph

    Keys.onReturnPressed: event => { if (button.enabled) { button.activated(); event.accepted = true; } }
    Keys.onEnterPressed: event => { if (button.enabled) { button.activated(); event.accepted = true; } }
    Keys.onSpacePressed: event => { if (button.enabled) { button.activated(); event.accepted = true; } }

    // Previous and next lean the way they go; play and pause settle in when one replaces the other.
    readonly property real lean: button.glyph === "skip_next" ? 3 : (button.glyph === "skip_previous" ? -3 : 0)
    property bool ready: false
    Component.onCompleted: button.ready = true
    onGlyphChanged: if (button.ready) motion.settle()

    scale: (ma.pressed && button.enabled) ? 0.94 : 1.0
    Behavior on scale {
        NumberAnimation {
            duration: ma.pressed ? 0 : S.DS.dur(S.DS.msPress)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: S.DS.easeArrive
        }
    }

    S.MaterialSurface {
        anchors.fill: parent
        role: (button.toggled || button.primary) ? 2 : 1
        radius: S.DS.rPill
        hovered: button.enabled && (ma.containsMouse || button.activeFocus)
        pressed: button.enabled && ma.pressed
        fillColor: (button.toggled || button.primary) ? S.DS.accent
            : (ma.pressed && button.enabled) ? S.DS.washActive
            : (ma.containsMouse && button.enabled) ? S.DS.washHover
            : "transparent"
        edgeColor: "transparent"
    }

    S.TFocusRing {
        shown: button.activeFocus
        corner: S.DS.rPill
    }

    SymbolMotion {
        id: motion
        target: symbol
    }

    S.TGlyph {
        id: symbol
        anchors.centerIn: parent
        text: button.glyph
        size: Math.round(button.iconSize)
        filled: button.filledGlyph || button.toggled || button.primary
        ink: !button.enabled ? "faint"
            : (button.toggled || button.primary) ? "onAccent"
            : ma.containsMouse ? "main"
            : "sec"
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        enabled: button.enabled
        hoverEnabled: true
        cursorShape: button.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onPressed: S.DS.markPointer()
        onClicked: {
            if (button.lean !== 0)
                motion.nudge(button.lean);
            button.activated();
        }
    }
}
