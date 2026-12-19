import QtQuick

// Quiet borderless Stratum locus indicator chip shared across Canvas studios and Composer.
Item {
    id: chip

    property string glyph: "target"
    property string label: ""
    property real maxWidth: 260
    property bool clearable: true

    signal cleared()
    signal clicked()

    readonly property real padL: 9
    readonly property real padR: clearable ? 6 : 9
    readonly property real glyphGap: glyph.length > 0 ? (Math.ceil(glyphItem.implicitWidth) + 5) : 0
    readonly property real clearGap: clearable ? (clearWrap.width + 4) : 0
    readonly property real chromeW: padL + padR + glyphGap + clearGap
    readonly property real maxTextW: maxWidth > 0 ? Math.max(24, maxWidth - chromeW) : -1
    readonly property real renderedTextW: labelText.paintedWidth > 0
        ? Math.min(labelText.width, Math.ceil(labelText.paintedWidth))
        : labelText.width
    readonly property real contentW: glyphGap + renderedTextW + clearGap

    implicitHeight: Math.max(26, Math.round(26 * Math.max(1.0, DS.fontScale)))
    implicitWidth: Math.ceil(padL + contentW + padR)

    activeFocusOnTab: visible
    Accessible.role: Accessible.Button
    Accessible.name: label.length > 0 ? label : "Selected context"

    Keys.onReturnPressed: event => { chip.clicked(); event.accepted = true; }
    Keys.onEnterPressed:  event => { chip.clicked(); event.accepted = true; }
    Keys.onSpacePressed:  event => { chip.clicked(); event.accepted = true; }
    Keys.onDeletePressed: event => { if (chip.clearable) { chip.cleared(); event.accepted = true; } }
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Backspace && chip.clearable) {
            chip.cleared();
            event.accepted = true;
        }
    }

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
        radius: DS.rChip + 2
        role: 1
        fillColor: ma.containsMouse ? DS.washHover : DS.washActive
        edgeColor: "transparent"
        hovered: ma.containsMouse || chip.activeFocus
        pressed: ma.pressed
    }

    TFocusRing {
        shown: chip.activeFocus
        corner: DS.rChip + 2
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPressed: DS.markPointer()
        onClicked: chip.clicked()
    }

    Item {
        id: contentRow
        anchors.verticalCenter: parent.verticalCenter
        x: Math.max(chip.padL, Math.round((chip.width - width) * 0.5))
        width: chip.contentW
        height: parent.height

        TGlyph {
            id: glyphItem
            visible: chip.glyph.length > 0
            x: 0
            anchors.verticalCenter: parent.verticalCenter
            text: chip.glyph
            size: 14
            ink: "accent"
        }

        TText {
            id: labelText
            x: chip.glyphGap
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: opticalDy
            opticalCenter: true
            width: chip.maxTextW > 0
                ? Math.min(Math.ceil(implicitWidth), chip.maxTextW)
                : Math.ceil(implicitWidth)
            elide: Text.ElideRight
            text: chip.label
            role: "meta"
            size: 13
            wght: 520
            ink: "main"
        }

        Item {
            id: clearWrap
            visible: chip.clearable
            x: chip.glyphGap + chip.renderedTextW + 4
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
                anchors.margins: -4
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onPressed: DS.markPointer()
                onClicked: chip.cleared()
            }
        }
    }
}
