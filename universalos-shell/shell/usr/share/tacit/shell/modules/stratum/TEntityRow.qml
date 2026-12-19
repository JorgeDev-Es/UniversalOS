import QtQuick
import QtQuick.Layouts
import QtQuick.Window

// Unified borderless 46px Stratum entity row with fixed tabular scan columns,
// focus-scoped Space peek, and 140ms pointer Coyote Time for hover-revealed actions.
Item {
    id: row

    property string entityId: ""
    property string icon: ""
    property string title: ""
    property string beside: ""
    property string trailingText: ""
    property bool riskTone: false
    property bool selected: false
    property bool checked: false
    property bool checkable: false
    property bool peekable: false
    property var objectHandle: null
    property bool revealActionsOnHover: false
    property bool compactColumns: false
    property bool interactive: true

    readonly property int titleColWidth: compactColumns ? 186 : 236
    readonly property bool hovered: rowHover.hovered || ma.containsMouse
    readonly property Item _focusedItem: Window.window ? Window.window.activeFocusItem : null
    readonly property bool hasFocusedAction: {
        let cur = row._focusedItem;
        if (cur) {
            while (cur && cur !== row) {
                if (cur === actionsRow) return true;
                cur = cur.parent;
            }
            return false;
        }
        for (let i = 0; i < actionsRow.children.length; i++) {
            const c = actionsRow.children[i];
            if (c && c.activeFocus) return true;
        }
        return false;
    }
    readonly property bool _hasActions: actionsRow.children.length > 0
    readonly property bool _actionsActive: (!row.revealActionsOnHover || row.selected || row.hovered || row.activeFocus || row.hasFocusedAction || coyoteTimer.running) && _hasActions
    readonly property bool actionsVisible: _actionsActive
    default property alias inlineActions: actionsRow.data

    signal activated()
    signal peekRequested(var objectHandle)
    signal toggled(bool checked)

    implicitHeight: Math.round(46 * Math.max(1.0, DS.fontScale))
    implicitWidth: 560
    width: parent ? parent.width : implicitWidth

    activeFocusOnTab: (visible && interactive) || activeFocus
    Accessible.role: Accessible.ListItem
    Accessible.name: title

    Keys.onReturnPressed: event => {
        if (!row.interactive) return;
        row.activated();
        event.accepted = true;
    }
    Keys.onEnterPressed: event => {
        if (!row.interactive) return;
        row.activated();
        event.accepted = true;
    }
    Keys.onSpacePressed: event => {
        if (row.peekable && row.activeFocus) {
            row.peekRequested(row.objectHandle);
            event.accepted = true;
        } else if (row.checkable && row.activeFocus) {
            row.toggled(!row.checked);
            event.accepted = true;
        }
    }

    scale: (row.interactive && ma.pressed) ? 0.97 : 1.0
    Behavior on scale {
        NumberAnimation {
            duration: ma.pressed ? 0 : DS.dur(80)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: DS.easeArrive
        }
    }

    Timer {
        id: coyoteTimer
        interval: 140
        repeat: false
    }

    HoverHandler {
        id: rowHover
        onHoveredChanged: {
            if (hovered) {
                coyoteTimer.stop();
            } else if (row.revealActionsOnHover && !row.selected) {
                coyoteTimer.restart();
            }
        }
    }

    Rectangle {
        id: bgSurf
        anchors.fill: parent
        radius: DS.rThumb
        color: row.selected ? DS.washActive : (ma.pressed ? DS.washActive : DS.washHover)
        opacity: row.selected ? 1.0 : (row.interactive && (row.hovered || row.activeFocus || row.hasFocusedAction) ? 1.0 : 0.0)
        visible: opacity > 0.005
        Behavior on opacity { NumberAnimation { duration: DS.dur(DS.msHover) } }
    }

    TFocusRing {
        anchors.fill: bgSurf
        shown: row.interactive && row.activeFocus
        corner: DS.rThumb
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        enabled: row.interactive
        hoverEnabled: row.interactive
        cursorShape: row.interactive ? Qt.PointingHandCursor : Qt.ArrowCursor
        onPressed: DS.markPointer()
        onEntered: coyoteTimer.stop()
        onExited: {
            if (row.revealActionsOnHover && !row.selected && !rowHover.hovered)
                coyoteTimer.restart();
        }
        onClicked: {
            row.forceActiveFocus();
            row.activated();
        }
    }

    RowLayout {
        id: grid
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        spacing: 10

        Item {
            id: leadSlot
            visible: row.checkable || row.icon.length > 0
            Layout.preferredWidth: 20
            Layout.minimumWidth: 20
            Layout.maximumWidth: 20
            Layout.preferredHeight: 20
            Layout.alignment: Qt.AlignVCenter

            Item {
                visible: row.checkable
                anchors.centerIn: parent
                width: 18
                height: 18

                MaterialSurface {
                    anchors.fill: parent
                    radius: DS.rChip
                    role: row.checked ? 2 : 1
                    fillColor: row.checked ? DS.accent : DS.washSubtle
                    edgeColor: "transparent"
                }

                TGlyph {
                    visible: row.checked
                    anchors.centerIn: parent
                    text: "check"
                    size: 13
                    ink: "onAccent"
                }

                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -5
                    cursorShape: Qt.PointingHandCursor
                    onPressed: DS.markPointer()
                    onClicked: {
                        row.forceActiveFocus();
                        row.toggled(!row.checked);
                    }
                }
            }

            TGlyph {
                visible: !row.checkable && row.icon.length > 0
                anchors.centerIn: parent
                text: row.icon
                size: 18
                ink: row.selected ? "main" : (row.riskTone ? "risk" : "sec")
            }
        }

        TextMetrics {
            id: titleMetrics
            font: titleText.font
            text: row.title
        }

        TText {
            id: titleText
            readonly property int baseColWidth: Math.min(row.titleColWidth, Math.max(110, Math.floor(row.width * 0.42)))
            readonly property int maxFlexibleColWidth: row.width >= 540
                ? Math.max(baseColWidth, Math.floor(row.width * (row.compactColumns ? 0.44 : 0.48)))
                : baseColWidth
            readonly property int lockedWidth: Math.min(
                maxFlexibleColWidth,
                Math.max(baseColWidth, Math.ceil(titleMetrics.advanceWidth) + 6)
            )
            Layout.preferredWidth: row.beside.length > 0 ? lockedWidth : implicitWidth
            Layout.minimumWidth: row.beside.length > 0 ? lockedWidth : 80
            Layout.maximumWidth: row.beside.length > 0 ? lockedWidth : Math.max(120, row.width)
            Layout.fillWidth: row.beside.length === 0
            Layout.alignment: Qt.AlignVCenter
            text: row.title
            role: "row"
            size: 15
            wght: row.selected ? 500 : 450
            ink: "main"
            elide: Text.ElideRight
        }

        TText {
            id: besideText
            visible: row.beside.length > 0
            Layout.fillWidth: true
            Layout.minimumWidth: 40
            Layout.alignment: Qt.AlignVCenter
            text: row.beside
            role: "row"
            size: 14
            wght: 440
            ink: "sec"
            elide: Text.ElideRight
        }

        Item {
            id: trailCluster
            readonly property real trailW: row.trailingText.length > 0 ? trailingLbl.implicitWidth : 0
            readonly property real actsW: row._hasActions ? actionsRow.implicitWidth : 0
            visible: trailW > 0 || actsW > 0
            Layout.alignment: Qt.AlignVCenter
            Layout.preferredWidth: row.revealActionsOnHover
                ? Math.max(trailW, actsW)
                : (trailW + (actsW > 0 ? ((trailW > 0 ? 8 : 0) + actsW) : 0))
            Layout.minimumWidth: Layout.preferredWidth
            Layout.preferredHeight: Math.max(trailingLbl.implicitHeight, actionsRow.implicitHeight, 28)

            TText {
                id: trailingLbl
                visible: row.trailingText.length > 0 && opacity > 0.005
                x: row.revealActionsOnHover ? Math.max(0, parent.width - width) : 0
                anchors.verticalCenter: parent.verticalCenter
                opacity: (row.revealActionsOnHover && row._actionsActive) ? 0.0 : 1.0
                Behavior on opacity { NumberAnimation { duration: DS.dur(DS.msHover) } }
                text: row.trailingText
                role: "meta"
                size: 14
                tabular: true
                wght: 450
                ink: row.riskTone ? "risk" : "meta"
            }

            Row {
                id: actionsRow
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                opacity: row._actionsActive ? 1.0 : 0.0
                Behavior on opacity { NumberAnimation { duration: DS.dur(DS.msHover) } }
                enabled: row._actionsActive
                visible: row._hasActions && (row._actionsActive || opacity > 0.005)
            }
        }
    }
}
