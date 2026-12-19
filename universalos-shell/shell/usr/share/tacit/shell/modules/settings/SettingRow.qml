import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.primitives
import qs.modules.stratum as S

// Stratum Settings Row — clean APCA hierarchy, soft inset dividers, G2 hover wash, keyboard focus ring.
Item {
    id: row

    property string label: ""
    property string description: ""
    property string glyph: ""
    property alias leading: leadSlot.data
    readonly property bool hasLead: glyphItem.visible || leadSlot.children.length > 0
    property alias control: slot.data
    property bool clickable: true
    property bool selected: false
    property bool highlighted: false
    property bool muted: false
    property bool topRule: false
    property bool suppressTopRule: false
    property bool stacked: false
    readonly property real edge: row.hasLead || (row.parent?.hasLeadRows ?? false) ? 30 : 0
    readonly property real titleMid: labels.y + 10
    signal activated()

    Layout.fillWidth: true
    implicitHeight: row.stacked ? labels.implicitHeight + 12 + 8 + slot.implicitHeight + 14
        : Math.max(row.description.length > 0 ? 60 : 48, slot.implicitHeight + 16, labels.implicitHeight + 22)

    activeFocusOnTab: row.enabled
    readonly property bool hovered: area.containsMouse
    readonly property bool keyboardFocus: row.activeFocus && S.DS.keyboardNavActive
    Keys.onReturnPressed: if (row.clickable) row.activated()
    Keys.onEnterPressed: if (row.clickable) row.activated()
    Keys.onSpacePressed: if (row.clickable) row.activated()

    S.MaterialSurface {
        id: hovSurf
        anchors.fill: parent
        anchors.leftMargin: -10
        anchors.rightMargin: -10
        anchors.topMargin: 2
        anchors.bottomMargin: 2
        radius: S.DS.rControl
        role: 1
        fillColor: row.highlighted ? S.DS.washActive : S.DS.washSubtle
        hovered: row.clickable && area.containsMouse && row.enabled
        pressed: row.clickable && area.pressed && row.enabled
        opacity: (row.clickable && row.enabled && (area.containsMouse || area.pressed || row.highlighted)) ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
    }

    S.TFocusRing {
        anchors.fill: hovSurf
        shown: row.keyboardFocus
        corner: S.DS.rControl
    }

    readonly property bool ruled: !row.suppressTopRule && (row.topRule || (!!row.parent && row.parent.firstRow !== undefined && row.parent.firstRow !== null && row.parent.firstRow !== row))
    Rectangle {
        visible: row.ruled
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: 1
        color: S.DS.hairlineSoft
    }

    MouseArea {
        id: area
        anchors.fill: parent
        anchors.leftMargin: -10
        anchors.rightMargin: -10
        enabled: row.clickable && row.enabled
        hoverEnabled: row.clickable
        cursorShape: row.clickable ? Qt.PointingHandCursor : Qt.ArrowCursor
        onPressed: S.DS.markPointer()
        onClicked: row.activated()
    }

    S.TGlyph {
        id: glyphItem
        visible: row.glyph.length > 0
        x: 0
        y: row.titleMid - height / 2
        text: row.glyph
        size: 17
        ink: row.enabled && !row.muted ? "sec" : "faint"
    }

    Item {
        id: leadSlot
        x: 0
        y: row.titleMid - height / 2
        width: 18
        height: 18
    }

    Column {
        id: labels
        x: row.edge
        width: row.stacked ? Math.max(0, row.width - row.edge) : Math.max(0, slot.x - 16 - row.edge)
        y: row.stacked ? 12 : (row.height - height) / 2
        spacing: 3

        S.TText {
            width: labels.width
            text: row.label
            role: "row"
            size: 14
            wght: row.selected ? 540 : 490
            ink: row.enabled && !row.muted ? "main" : "faint"
            wrapMode: Text.Wrap
        }
        S.TText {
            width: labels.width
            visible: row.description.length > 0
            text: row.description
            role: "meta"
            size: 13
            wght: 420
            ink: row.enabled ? "meta" : "faint"
            wrapMode: Text.Wrap
        }
    }

    Item {
        id: slot
        x: row.stacked ? row.edge : row.width - width
        y: row.stacked ? labels.y + labels.height + 8 : Math.round((row.height - height) / 2)
        implicitWidth: childrenRect.width
        implicitHeight: childrenRect.height
        width: row.stacked ? Math.max(0, row.width - row.edge) : implicitWidth
        height: implicitHeight
        enabled: row.enabled
        opacity: row.enabled ? 1 : 0.78
    }
}
