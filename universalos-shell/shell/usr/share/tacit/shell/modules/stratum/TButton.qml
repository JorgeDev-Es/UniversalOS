import QtQuick

// Poised tactile Stratum button with instant press feedback, keyboard focus ring, and optional delayed tooltip.
Item {
    id: btn

    property string text: ""
    property string icon: ""
    property string variant: "word"   // "primary" | "elevated" | "subtle" | "word" | "risk"
    property bool compact: false
    property bool pill: false
    property bool muted: false
    property bool scalable: true
    property bool tabular: false
    property bool enabled: true
    property string tooltip: ""
    property bool tooltipBelow: true
    signal clicked()

    readonly property bool hasIcon: icon.length > 0
    readonly property bool hasText: text.length > 0
    readonly property int padL: hasIcon && hasText ? (compact ? 8 : 10) : (compact ? 10 : 14)
    readonly property int padR: hasIcon && hasText ? (compact ? 11 : 14) : (compact ? 10 : 14)
    readonly property real cornerR: btn.pill ? DS.rPill : DS.rControl

    readonly property real naturalContentW: (hasIcon ? btnIcon.implicitWidth : 0)
        + (hasIcon && hasText ? contentRow.spacing : 0)
        + (hasText ? btnLabel.implicitWidth : 0)
    readonly property real maxTextW: Math.max(0, btn.width - padL - padR - (hasIcon ? (btnIcon.implicitWidth + contentRow.spacing) : 0))

    implicitHeight: Math.round((compact ? 28 : 32) * (scalable ? Math.max(1.0, DS.fontScale) : 1.0))
    implicitWidth: hasIcon && !hasText
        ? implicitHeight
        : naturalContentW + padL + padR

    readonly property bool disabledPrimary: !enabled && variant === "primary"

    activeFocusOnTab: (enabled && visible) || activeFocus
    Accessible.role: Accessible.Button
    Accessible.name: text.length > 0 ? text : (tooltip.length > 0 ? tooltip : icon)

    Keys.onReturnPressed: event => { if (btn.enabled) { btn.clicked(); event.accepted = true; } }
    Keys.onEnterPressed:  event => { if (btn.enabled) { btn.clicked(); event.accepted = true; } }
    Keys.onSpacePressed:  event => { if (btn.enabled) { btn.clicked(); event.accepted = true; } }

    scale: (ma.pressed && enabled) ? 0.97 : 1.0
    Behavior on scale {
        NumberAnimation {
            duration: ma.pressed ? 0 : DS.dur(DS.msPress)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: DS.easeArrive
        }
    }

    MaterialSurface {
        anchors.fill: parent
        radius: btn.cornerR
        role: (btn.variant === "primary" && btn.enabled) ? 2 : 1
        fillColor: !btn.enabled
                     ? (btn.variant === "word" ? "transparent" : DS.washTray)
                 : btn.variant === "primary" ? DS.accent
                 : btn.variant === "elevated" ? DS.bgElevated
                 : btn.variant === "risk" ? Qt.rgba(Qt.color(DS.risk).r, Qt.color(DS.risk).g, Qt.color(DS.risk).b, 0.14)
                 : btn.variant === "subtle" ? DS.washSubtle
                 : DS.washHover
        edgeColor: "transparent"
        hovered: btn.enabled && (ma.containsMouse || btn.activeFocus)
        pressed: btn.enabled && ma.pressed
        opacity: (btn.variant === "word" || btn.variant === "risk")
            ? ((ma.pressed && btn.enabled) ? 1.0 : (ma.containsMouse && btn.enabled) ? 0.95 : 0.0)
            : 1.0
        Behavior on opacity { NumberAnimation { duration: DS.dur(DS.msHover) } }
    }

    TFocusRing {
        shown: btn.activeFocus
        corner: btn.cornerR
    }

    Row {
        id: contentRow
        x: (btn.hasIcon && !btn.hasText)
            ? Math.round((btn.width - width) * 0.5)
            : (btn.variant === "primary" || btn.variant === "elevated" || btn.variant === "subtle")
                ? Math.max(btn.padL, Math.round((btn.width - width) * 0.5))
                : btn.padL
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: btn.hasText && !btn.hasIcon ? btnLabel.opticalDy : 0
        spacing: 6

        TGlyph {
            id: btnIcon
            visible: btn.hasIcon
            anchors.verticalCenter: parent.verticalCenter
            text: btn.icon
            size: btn.compact ? 15 : 16
            ink: !btn.enabled ? "faint"
               : btn.variant === "primary" ? "onAccent"
               : btn.variant === "elevated" ? "main"
               : btn.variant === "risk" ? "risk"
               : (ma.containsMouse && btn.enabled) ? "main"
               : btn.muted ? "meta" : "sec"
        }

        TText {
            id: btnLabel
            visible: btn.hasText
            anchors.verticalCenter: parent.verticalCenter
            opticalCenter: true
            width: (btn.width > 0 && btn.maxTextW < implicitWidth) ? btn.maxTextW : implicitWidth
            elide: Text.ElideRight
            text: btn.text
            role: "row"
            size: 13
            tabular: btn.tabular
            wght: btn.variant === "primary" ? 560 : btn.variant === "elevated" ? 500 : (btn.muted ? 450 : 480)
            ink: !btn.enabled ? "faint"
               : btn.variant === "primary" ? "onAccent"
               : btn.variant === "elevated" ? "main"
               : btn.variant === "risk" ? "risk"
               : (btn.variant === "word" && !ma.containsMouse) ? (btn.muted ? "meta" : "sec") : "main"
        }
    }

    TTooltip {
        text: btn.tooltip
        hovered: ma.containsMouse && !ma.pressed && btn.enabled
        below: btn.tooltipBelow
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        anchors.margins: -3
        enabled: btn.enabled
        hoverEnabled: true
        cursorShape: btn.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onPressed: DS.markPointer()
        onClicked: btn.clicked()
    }
}
