import QtQuick

// Quiet toggleable Stratum filter chip for multi-facet filtering across Pinax, Activity, Store, and Praxis.
Item {
    id: chip

    property string label: ""
    property string icon: ""
    property bool active: false
    property bool dropdown: false
    property bool clearable: false
    property real maxWidth: 0
    readonly property bool hovered: ma.containsMouse
    signal clicked()
    signal cleared()

    readonly property real chromeWidth: 20
        + (icon.length > 0 ? 19 : 0)
        + (dropdown && !clearable ? 19 : 0)
        + (clearable && active ? 21 : 0)

    implicitHeight: Math.max(28, Math.round(28 * Math.max(1.0, DS.fontScale)))
    implicitWidth: maxWidth > 0
        ? Math.min(maxWidth, contentRow.implicitWidth + 20)
        : contentRow.implicitWidth + 20

    activeFocusOnTab: visible || activeFocus
    Accessible.role: Accessible.CheckBox
    Accessible.name: label
    Accessible.checked: active

    Keys.onReturnPressed: event => { chip.clicked(); event.accepted = true; }
    Keys.onSpacePressed:  event => { chip.clicked(); event.accepted = true; }

    scale: ma.pressed ? 0.97 : 1.0
    Behavior on scale {
        NumberAnimation {
            duration: ma.pressed ? 0 : DS.dur(DS.msPress)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: DS.easeArrive
        }
    }

    MaterialSurface {
        anchors.fill: parent
        radius: DS.rChip
        role: 1
        fillColor: chip.active ? DS.washActive : (ma.containsMouse ? DS.washHover : DS.washSubtle)
        edgeColor: "transparent"
        hovered: ma.containsMouse || chip.activeFocus
        pressed: ma.pressed
    }

    TFocusRing {
        shown: chip.activeFocus
        corner: DS.rChip
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPressed: DS.markPointer()
        onClicked: chip.clicked()
    }

    Row {
        id: contentRow
        anchors.centerIn: parent
        spacing: 5

        TGlyph {
            visible: chip.icon.length > 0
            anchors.verticalCenter: parent.verticalCenter
            text: chip.icon
            size: 14
            ink: chip.active ? "main" : "sec"
        }

        TText {
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: opticalDy
            opticalCenter: true
            width: chip.maxWidth > 0 ? Math.min(implicitWidth, Math.max(24, chip.maxWidth - chip.chromeWidth)) : implicitWidth
            elide: Text.ElideRight
            text: chip.label
            role: "meta"
            size: 13
            wght: chip.active ? 540 : 450
            ink: chip.active ? "main" : (ma.containsMouse ? "main" : "sec")
        }

        TGlyph {
            visible: chip.dropdown && !chip.clearable
            anchors.verticalCenter: parent.verticalCenter
            text: "expand_more"
            size: 14
            ink: chip.active ? "sec" : "faint"
        }

        Item {
            visible: chip.clearable && chip.active
            anchors.verticalCenter: parent.verticalCenter
            width: 16
            height: 16
            TGlyph {
                anchors.centerIn: parent
                text: "close"
                size: 13
                ink: clearMa.containsMouse ? "main" : "sec"
            }
            MouseArea {
                id: clearMa
                anchors.fill: parent
                anchors.margins: -3
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onPressed: DS.markPointer()
                onClicked: chip.cleared()
            }
        }
    }
}
