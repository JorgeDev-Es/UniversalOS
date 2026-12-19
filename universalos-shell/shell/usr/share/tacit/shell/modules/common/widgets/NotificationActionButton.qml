import QtQuick
import Quickshell.Services.Notifications
import qs.modules.stratum as S

// Stratum notification action button: calm pill wash, 0.97 press scale, optional custom icon contentItem.
Item {
    id: button
    property string buttonText: ""
    property var urgency: ""
    // What an icon-only button does, in words, on hover.
    property string tip: ""
    property real leftPadding: 12
    property real rightPadding: 12
    property Item contentItem: null
    readonly property alias hovered: ma.containsMouse
    signal clicked()

    readonly property bool isCritical: urgency === NotificationUrgency.Critical
        || String(urgency ?? "").toLowerCase() === "critical"
        || String(urgency ?? "") === "2"

    onContentItemChanged: {
        if (contentItem) {
            contentItem.parent = slot;
            contentItem.anchors.centerIn = slot;
        }
    }

    implicitHeight: 30
    implicitWidth: Math.max((contentItem ? contentItem.implicitWidth : defaultLabel.implicitWidth) + leftPadding + rightPadding, 28)

    activeFocusOnTab: (button.enabled && button.visible) || button.activeFocus
    Accessible.role: Accessible.Button
    Accessible.name: button.buttonText.length > 0 ? button.buttonText : button.tip
    Keys.onReturnPressed: event => { if (button.enabled) { button.clicked(); event.accepted = true; } }
    Keys.onEnterPressed:  event => { if (button.enabled) { button.clicked(); event.accepted = true; } }
    Keys.onSpacePressed:  event => { if (button.enabled) { button.clicked(); event.accepted = true; } }

    scale: (ma.pressed && button.enabled) ? 0.97 : 1.0
    Behavior on scale { NumberAnimation { duration: ma.pressed ? 0 : S.DS.dur(S.DS.msPress) } }

    S.MaterialSurface {
        anchors.fill: parent
        radius: S.DS.rControl
        role: 1
        fillColor: button.isCritical
            ? ((ma.containsMouse || button.activeFocus) ? Qt.alpha(S.DS.risk, 0.22) : Qt.alpha(S.DS.risk, 0.14))
            : (ma.pressed ? S.DS.washActive : (ma.containsMouse || button.activeFocus) ? S.DS.washHover : S.DS.washSubtle)
        edgeColor: "transparent"
        hovered: ma.containsMouse || button.activeFocus
        pressed: ma.pressed
    }

    S.TFocusRing {
        shown: button.activeFocus
        corner: S.DS.rControl
    }

    Item {
        id: slot
        anchors.fill: parent
        anchors.leftMargin: button.leftPadding
        anchors.rightMargin: button.rightPadding

        S.TText {
            id: defaultLabel
            visible: button.contentItem === null
            anchors.centerIn: parent
            anchors.verticalCenterOffset: opticalDy
            opticalCenter: true
            text: button.buttonText
            role: "row"
            size: 13
            wght: button.isCritical ? 580 : 540
            ink: button.isCritical ? "risk" : "main"
        }
    }

    S.TTooltip {
        text: button.tip
        hovered: button.enabled && button.tip.length > 0 && ma.containsMouse && !ma.pressed
        below: true
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        enabled: button.enabled
        hoverEnabled: true
        cursorShape: button.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onPressed: S.DS.markPointer()
        onClicked: button.clicked()
    }
}
