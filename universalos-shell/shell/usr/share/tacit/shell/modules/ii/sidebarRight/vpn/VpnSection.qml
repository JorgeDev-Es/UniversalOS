import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.stratum as S
import QtQuick
import QtQuick.Layouts
import Quickshell

/**
 * VPN sub-page inside the control panel (Stratum Arena): borderless tactile rows, plain
 * status lines, recessed hold/Menu/right-click action drawer, and WireGuard drop hint.
 */
Item {
    id: root
    property bool shown: false
    property bool displayed: shown
    property bool embedded: false
    readonly property int rowHeight: 52
    property string errorText: ""
    readonly property bool activeVisual: root.embedded ? root.displayed : root.shown
    function clearError() {
        root.errorText = "";
        Vpn.lastError = "";
    }

    Layout.fillWidth: true
    implicitHeight: root.activeVisual ? body.implicitHeight : 0
    clip: !root.embedded
    opacity: root.activeVisual ? 1 : 0
    visible: root.embedded ? root.displayed : (root.shown || root.implicitHeight > 0)
    Behavior on implicitHeight {
        enabled: !root.embedded
        Anim {
            type: Anim.Emphasized
        }
    }
    Behavior on opacity {
        enabled: !root.embedded
        Anim {
            type: Anim.DefaultEffects
        }
    }
    onShownChanged: if (root.shown) {
        refreshLater.restart();
    }
    Connections {
        target: Vpn
        function onBusyChanged() {
            if (!Vpn.busy)
                root.errorText = Vpn.lastError;
        }
        function onConnectedChanged() {
            if (Vpn.connected)
                root.errorText = "";
        }
        function onImported() {
            root.errorText = "";
        }
        function onImportFailed(path, reason) {
            root.errorText = reason.length > 0 ? reason : Translation.tr("Could not import that file");
        }
    }
    Timer {
        id: refreshLater
        interval: 500
        onTriggered: Vpn.refresh()
    }

    ColumnLayout {
        id: body
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: 4

        RowLayout {
            visible: !root.embedded
            Layout.fillWidth: true
            Layout.preferredHeight: 36
            spacing: 6
            S.TText {
                text: Translation.tr("VPN")
                role: "meta"
                size: 13
                wght: 520
                ink: "meta"
            }
            Item { Layout.fillWidth: true }
            S.TText {
                visible: Vpn.busy
                text: Vpn.active ? Translation.tr("Disconnecting") : Translation.tr("Connecting")
                role: "meta"
                size: 13
                ink: "meta"
            }
        }
        Item {
            Layout.fillWidth: true
            implicitHeight: Vpn.busy ? 2 : 0
            visible: Vpn.busy
            StyledIndeterminateProgressBar {
                anchors.fill: parent
                visible: Vpn.busy
            }
        }

        S.TText {
            Layout.fillWidth: true
            Layout.topMargin: 4
            Layout.bottomMargin: 4
            visible: root.errorText.length > 0
            text: root.errorText
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            maximumLineCount: 3
            elide: Text.ElideRight
            role: "meta"
            size: 13
            ink: "risk"
        }

        Column {
            id: rows
            Layout.fillWidth: true
            spacing: 4
            Repeater {
                model: ScriptModel {
                    values: Vpn.connections
                    objectProp: "name"
                }
                delegate: VpnRow {
                    required property var modelData
                    conn: modelData
                    width: rows.width
                    rowHeight: root.rowHeight
                }
            }

            Item {
                width: rows.width
                implicitHeight: hintRow.implicitHeight + 20

                S.MaterialSurface {
                    anchors.fill: parent
                    role: 0
                    radius: S.DS.rControl
                    fillColor: S.DS.washWell
                    edgeColor: S.DS.hairlineSoft
                }

                RowLayout {
                    id: hintRow
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    spacing: 10

                    S.TGlyph {
                        text: "upload_file"
                        size: 17
                        ink: "meta"
                    }

                    S.TText {
                        Layout.fillWidth: true
                        text: Vpn.connections.length === 0
                            ? Translation.tr("Drop a WireGuard .conf file on the notch to add a VPN")
                            : Translation.tr("Drop a WireGuard .conf on the notch to add another")
                        wrapMode: Text.Wrap
                        role: "meta"
                        size: 13
                        ink: "meta"
                    }
                }
            }
        }
    }

    component VpnRow: Item {
        id: row
        required property var conn
        property int rowHeight: 52
        property bool more: false
        readonly property bool current: row.conn.active
        readonly property bool auto: Vpn.autoVpn === row.conn.name
        readonly property string kindLabel: row.conn.kind === "wireguard" ? "WireGuard" : "OpenVPN"
        readonly property string detailLine: {
            const parts = [row.kindLabel];
            if (row.current)
                parts.push(Translation.tr("connected"));
            if (row.auto)
                parts.push(Translation.tr("on when not trusted"));
            return parts.join(" · ");
        }
        onCurrentChanged: if (!row.current) row.more = false
        clip: true
        implicitHeight: row.rowHeight + (row.more ? actionsWell.implicitHeight + 6 : 0)
        Behavior on implicitHeight {
            NumberAnimation {
                duration: S.DS.dur(240)
                easing.type: Easing.OutCubic
            }
        }

        Item {
            id: line
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: row.rowHeight
            activeFocusOnTab: true
            Accessible.role: Accessible.Button
            Accessible.name: `${row.conn.name}, ${row.detailLine}`

            Keys.onPressed: event => {
                S.DS.keyboardNavActive = true;
                if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier))) {
                    row.more = !row.more;
                    event.accepted = true;
                } else if (!Vpn.busy && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space)) {
                    root.clearError();
                    Vpn.toggle(row.conn.name);
                    event.accepted = true;
                }
            }

            S.MaterialSurface {
                anchors.fill: parent
                role: 1
                radius: S.DS.rCard
                hovered: lineArea.containsMouse
                pressed: lineArea.pressed
                fillColor: lineArea.pressed ? S.DS.washActive
                    : row.current ? (lineArea.containsMouse ? S.DS.washHover : S.DS.washActive)
                    : lineArea.containsMouse ? S.DS.washHover
                    : "transparent"
                edgeColor: row.current ? S.DS.hairlineSoft : "transparent"
            }

            S.TFocusRing {
                shown: line.activeFocus
                corner: S.DS.rCard
            }

            MouseArea {
                id: lineArea
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                enabled: !Vpn.busy
                onPressed: S.DS.markPointer()
                onClicked: mouse => {
                    if (mouse.button === Qt.RightButton) {
                        row.more = !row.more;
                        return;
                    }
                    root.clearError();
                    Vpn.toggle(row.conn.name);
                }
                onPressAndHold: row.more = !row.more
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                spacing: 10
                S.TGlyph {
                    text: row.current ? "vpn_key" : "vpn_key_off"
                    size: 19
                    ink: row.current ? "accent" : "meta"
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1
                    S.TText {
                        Layout.fillWidth: true
                        text: row.conn.name
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        role: "row"
                        size: 14
                        wght: row.current ? 540 : 460
                        ink: row.current ? "main" : "sec"
                    }
                    S.TText {
                        Layout.fillWidth: true
                        text: row.detailLine
                        elide: Text.ElideRight
                        role: "meta"
                        size: 13
                        ink: "meta"
                    }
                }
                S.TGlyph {
                    visible: row.current
                    text: "check"
                    size: 18
                    ink: "accent"
                }
            }
        }

        Item {
            id: actionsWell
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: line.bottom
            anchors.topMargin: 4
            visible: row.more || row.implicitHeight > row.rowHeight + 1
            opacity: row.more ? 1.0 : 0.0
            Behavior on opacity {
                NumberAnimation {
                    duration: S.DS.dur(170)
                    easing.type: Easing.OutCubic
                }
            }
            implicitHeight: actions.implicitHeight + 12

            S.MaterialSurface {
                anchors.fill: parent
                role: 0
                radius: S.DS.rControl
                fillColor: S.DS.washWell
                edgeColor: S.DS.hairlineSoft
            }

            RowLayout {
                id: actions
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                spacing: 6
                S.TButton {
                    variant: row.auto ? "subtle" : "word"
                    compact: true
                    text: row.auto ? Translation.tr("On when not trusted ✓") : Translation.tr("On when not trusted")
                    onClicked: Vpn.setAuto(row.conn.name)
                }
                S.TButton {
                    variant: "word"
                    compact: true
                    text: Translation.tr("Forget")
                    enabled: !Vpn.busy
                    onClicked: {
                        row.more = false;
                        root.clearError();
                        Vpn.forget(row.conn.name);
                    }
                }
                Item { Layout.fillWidth: true }
            }
        }
    }
}
