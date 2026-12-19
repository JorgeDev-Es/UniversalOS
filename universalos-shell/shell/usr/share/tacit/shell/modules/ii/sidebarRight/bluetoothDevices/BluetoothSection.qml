import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.stratum as S
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Bluetooth

/**
 * Bluetooth sub-page inside the control panel (Stratum Arena): borderless tactile device rows,
 * full discovery/pairing/trust/forget lifecycle, hold/Menu/right-click recessed action drawer,
 * and honest no-adapter / off / empty states.
 */
Item {
    id: root
    property bool shown: false
    property bool displayed: shown
    property bool embedded: false
    readonly property int rowHeight: 52
    readonly property int maxRows: 8
    property bool settling: false
    readonly property bool activeVisual: root.embedded ? root.displayed : root.shown

    Timer {
        id: settleTimer
        interval: 600
        onTriggered: root.settling = false
    }
    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool discovering: root.adapter?.discovering ?? false
    property var pendingPower: null
    property bool powerFailed: false

    function toggleAdapterPower() {
        if (!BluetoothStatus.available)
            return;
        root.pendingPower = !BluetoothStatus.enabled;
        root.powerFailed = false;
        BluetoothStatus.togglePower();
        powerWatchdog.restart();
        if (root.shown)
            discoverLater.restart();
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
    onShownChanged: {
        if (root.shown) {
            root.settling = true;
            settleTimer.restart();
            discoverLater.restart();
        } else {
            discoverLater.stop();
            keepAsking.stop();
            if (root.adapter) {
                root.adapter.discovering = false;
                root.adapter.pairable = false;
            }
        }
    }
    function startLooking() {
        if (!root.shown || !root.adapter || !root.adapter.enabled)
            return;
        root.adapter.discovering = true;
        Qt.callLater(() => { if (root.adapter) root.adapter.pairable = true; });
        keepAsking.left = 8;
        keepAsking.restart();
    }
    Timer {
        id: keepAsking
        property int left: 0
        interval: 900
        repeat: true
        onTriggered: {
            if (!root.shown || !root.adapter || !root.adapter.enabled || root.adapter.discovering || keepAsking.left <= 0) {
                keepAsking.stop();
                return;
            }
            keepAsking.left -= 1;
            root.adapter.discovering = true;
        }
    }
    onAdapterChanged: root.startLooking()
    Timer {
        id: discoverLater
        interval: 500
        onTriggered: root.startLooking()
    }
    Connections {
        target: root.adapter
        function onEnabledChanged() {
            root.pendingPower = null;
            root.powerFailed = false;
            powerWatchdog.stop();
            if (root.adapter?.enabled)
                root.startLooking();
        }
    }
    Timer {
        id: powerWatchdog
        interval: 4000
        onTriggered: {
            root.pendingPower = null;
            root.powerFailed = true;
        }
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
                text: Translation.tr("Bluetooth")
                role: "meta"
                size: 13
                wght: 520
                ink: "meta"
            }
            Item { Layout.fillWidth: true }
            S.TSwitch {
                enabled: BluetoothStatus.available
                checked: root.pendingPower ?? BluetoothStatus.enabled
                onToggled: root.toggleAdapterPower()
            }
        }

        // Calm status header (replaces jumping 2px progress bar)
        RowLayout {
            visible: root.embedded && BluetoothStatus.enabled
            Layout.fillWidth: true
            Layout.leftMargin: 4
            Layout.rightMargin: 2
            Layout.bottomMargin: 2
            spacing: 6

            S.TText {
                Layout.fillWidth: true
                text: Translation.tr("Devices")
                role: "meta"
                size: 12
                wght: 520
                ink: "meta"
            }

            S.TText {
                visible: root.discovering
                text: Translation.tr("Scanning…")
                role: "meta"
                size: 12
                ink: "faint"
            }
        }

        StyledFlickable {
            id: list
            Layout.fillWidth: true
            implicitHeight: root.embedded ? rows.implicitHeight : (root.settling ? root.maxRows * root.rowHeight + 8 : Math.min(rows.implicitHeight, root.maxRows * root.rowHeight + 8))
            contentHeight: rows.implicitHeight
            interactive: !root.embedded && contentHeight > height
            clip: !root.embedded

            Column {
                id: rows
                width: list.width
                spacing: 4

                Item {
                    width: rows.width
                    height: 44
                    visible: root.powerFailed || !BluetoothStatus.enabled || BluetoothStatus.friendlyDeviceList.length === 0

                    S.TText {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: 6
                        anchors.verticalCenter: parent.verticalCenter
                        text: !BluetoothStatus.available ? Translation.tr("No Bluetooth adapter")
                            : root.powerFailed ? (BluetoothStatus.enabled ? Translation.tr("Bluetooth did not turn off") : Translation.tr("Bluetooth did not turn on"))
                            : BluetoothStatus.enabled ? (root.discovering ? Translation.tr("Looking for devices") : Translation.tr("No devices")) : Translation.tr("Bluetooth is off")
                        role: "meta"
                        size: 13
                        ink: root.powerFailed ? "risk" : "meta"
                    }
                }
                Repeater {
                    model: ScriptModel {
                        values: BluetoothStatus.friendlyDeviceList
                    }
                    delegate: DeviceRow {
                        required property BluetoothDevice modelData
                        device: modelData
                        width: rows.width
                        rowHeight: root.rowHeight
                    }
                }
                Item {
                    id: unnamedRow
                    width: rows.width
                    height: 38
                    visible: BluetoothStatus.enabled && (BluetoothStatus.hiddenUnnamedCount > 0 || !BluetoothStatus.hideUnnamedDevices)
                    activeFocusOnTab: visible
                    Accessible.role: Accessible.Button
                    Accessible.name: unnamedLabel.text

                    Keys.onPressed: event => {
                        S.DS.keyboardNavActive = true;
                        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                            Config.options.bluetooth.hideUnnamedDevices = !BluetoothStatus.hideUnnamedDevices;
                            event.accepted = true;
                        }
                    }

                    S.MaterialSurface {
                        anchors.fill: parent
                        role: 1
                        radius: S.DS.rControl
                        hovered: unnamedArea.containsMouse
                        pressed: unnamedArea.pressed
                        fillColor: unnamedArea.pressed ? S.DS.washActive : unnamedArea.containsMouse ? S.DS.washHover : "transparent"
                    }

                    S.TFocusRing {
                        shown: unnamedRow.activeFocus
                        corner: S.DS.rControl
                    }

                    MouseArea {
                        id: unnamedArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onPressed: S.DS.markPointer()
                        onClicked: Config.options.bluetooth.hideUnnamedDevices = !BluetoothStatus.hideUnnamedDevices
                    }

                    S.TText {
                        id: unnamedLabel
                        anchors.verticalCenter: parent.verticalCenter
                        x: 10
                        width: parent.width - 20
                        text: BluetoothStatus.hideUnnamedDevices
                            ? Translation.tr("Show %1 unnamed").arg(BluetoothStatus.hiddenUnnamedCount)
                            : Translation.tr("Hide unnamed devices")
                        role: "meta"
                        size: 13
                        ink: unnamedArea.containsMouse ? "main" : "meta"
                    }
                }
            }
        }
    }

    component DeviceRow: Item {
        id: row
        required property BluetoothDevice device
        property int rowHeight: 52
        property bool more: false
        readonly property bool busy: (row.device?.pairing || row.device?.state === BluetoothDeviceState.Connecting || row.device?.state === BluetoothDeviceState.Disconnecting) ?? false
        readonly property bool cancellable: (row.device?.pairing ?? false)
            || row.device?.state === BluetoothDeviceState.Connecting
            || row.asked === "connect"
        property string asked: ""
        property string failed: ""
        property bool pairPending: false
        property bool wasConnected: false
        Component.onCompleted: row.wasConnected = row.device?.connected ?? false
        function ask(what) {
            row.failed = "";
            row.asked = what;
            waitTimer.restart();
        }
        function stopWaiting() {
            row.asked = "";
            row.failed = "";
            row.pairPending = false;
            waitTimer.stop();
            keepTrying.stop();
        }
        function pairNow() {
            const d = row.device;
            if (!d) return;
            row.pairPending = true;
            row.ask("pair");
            d.pair();
        }
        function connectNow() {
            const d = row.device;
            if (!d) return;
            if (d.paired && !d.trusted)
                d.trusted = true;
            row.ask("connect");
            d.connect();
            keepTrying.left = 3;
            keepTrying.restart();
        }
        function activateDevice() {
            const d = row.device;
            if (!d || row.busy) return;
            if (!BluetoothStatus.enabled) {
                row.failed = Translation.tr("Bluetooth is off");
                return;
            }
            if (!d.paired) {
                row.pairNow();
            } else if (d.connected) {
                row.wasConnected = false;
                row.stopWaiting();
                row.ask("disconnect");
                d.disconnect();
            } else {
                row.connectNow();
            }
        }
        Timer {
            id: waitTimer
            interval: 12000
            onTriggered: {
                const d = row.device;
                if (!d || row.asked === "")
                    return;
                if (row.asked === "connect" && !d.connected)
                    row.failed = Translation.tr("Did not answer");
                else if (row.asked === "disconnect" && d.connected)
                    row.failed = Translation.tr("Did not disconnect");
                else if (row.asked === "pair" && !d.paired)
                    row.failed = Translation.tr("Confirm on the device");
                row.asked = "";
            }
        }
        Timer {
            id: keepTrying
            property int left: 0
            interval: 900
            repeat: true
            onTriggered: {
                const d = row.device;
                if (!d || row.asked !== "connect" || d.connected || d.state === BluetoothDeviceState.Connecting || keepTrying.left <= 0) {
                    keepTrying.stop();
                    return;
                }
                keepTrying.left -= 1;
                d.connect();
            }
        }
        Connections {
            target: row.device
            function onPairedChanged() {
                if (!row.pairPending || !row.device?.paired)
                    return;
                row.pairPending = false;
                row.failed = "";
                if (row.device.connected)
                    row.device.trusted = true;
                else
                    row.connectNow();
            }
            function onConnectedChanged() {
                if (row.device?.connected) {
                    row.wasConnected = true;
                    row.asked = "";
                    row.failed = "";
                    waitTimer.stop();
                    keepTrying.stop();
                    return;
                }
                if (row.asked === "disconnect") {
                    row.stopWaiting();
                    row.wasConnected = false;
                    return;
                }
                if (row.wasConnected && row.asked === "" && BluetoothStatus.enabled)
                    row.failed = Translation.tr("Dropped");
                row.wasConnected = false;
            }
        }
        readonly property string stateText: {
            const d = row.device;
            if (!d) return "";
            if (d.pairing) return Translation.tr("Pairing…");
            if (d.state === BluetoothDeviceState.Disconnecting || row.asked === "disconnect") return Translation.tr("Disconnecting…");
            if (d.connected) return BluetoothStatus.hasBattery(d) ? `${Translation.tr("Connected")} · ${Math.round(d.battery * 100)}%` : Translation.tr("Connected");
            if (d.state === BluetoothDeviceState.Connecting || row.asked === "connect") return Translation.tr("Connecting…");
            if (row.failed.length > 0) return row.failed;
            if (d.paired) return Translation.tr("Saved · not connected");
            return Translation.tr("Nearby");
        }
        readonly property bool showingFailure: row.failed.length > 0 && row.stateText === row.failed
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
            Accessible.name: `${row.device?.name || Translation.tr("Unknown device")}, ${row.stateText}`

            Keys.onPressed: event => {
                S.DS.keyboardNavActive = true;
                if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier))) {
                    row.more = !row.more;
                    event.accepted = true;
                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                    row.activateDevice();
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
                    : (row.device?.connected ?? false) ? (lineArea.containsMouse ? S.DS.washHover : S.DS.washActive)
                    : lineArea.containsMouse ? S.DS.washHover
                    : "transparent"
                edgeColor: (row.device?.connected ?? false) ? S.DS.hairlineSoft : "transparent"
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
                cursorShape: Qt.PointingHandCursor
                onPressed: S.DS.markPointer()
                onClicked: mouse => {
                    if (mouse.button === Qt.RightButton) {
                        row.more = !row.more;
                        return;
                    }
                    row.activateDevice();
                }
                onPressAndHold: row.more = !row.more
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                spacing: 10
                S.TGlyph {
                    text: Icons.getBluetoothDeviceMaterialSymbol(row.device?.icon || "")
                    size: 19
                    ink: !BluetoothStatus.enabled ? "faint" : (row.device?.connected ? "accent" : "meta")
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1
                    S.TText {
                        Layout.fillWidth: true
                        text: row.device?.name || Translation.tr("Unknown device")
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        role: "row"
                        size: 14
                        wght: (row.device?.connected ?? false) ? 540 : 460
                        ink: !BluetoothStatus.enabled ? "faint" : (row.device?.connected ? "main" : "sec")
                    }
                    S.TText {
                        Layout.fillWidth: true
                        text: row.stateText
                        elide: Text.ElideRight
                        role: "meta"
                        size: 13
                        ink: row.showingFailure ? "risk" : (!BluetoothStatus.enabled ? "faint" : "meta")
                    }
                }
                S.TGlyph {
                    visible: (row.device?.connected ?? false) && !row.busy && row.asked !== "disconnect"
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
                    visible: row.cancellable
                    variant: "word"
                    compact: true
                    text: Translation.tr("Cancel")
                    onClicked: {
                        const d = row.device;
                        if (!d) return;
                        if (d.pairing)
                            d.cancelPair();
                        else
                            d.disconnect();
                        row.stopWaiting();
                        row.more = false;
                    }
                }
                S.TButton {
                    visible: row.device?.paired ?? false
                    variant: (row.device?.trusted ?? false) ? "subtle" : "word"
                    compact: true
                    text: (row.device?.trusted ?? false) ? Translation.tr("Trusted ✓") : Translation.tr("Trust")
                    tooltip: Translation.tr("Let it come back on its own")
                    onClicked: {
                        const d = row.device;
                        if (!d) return;
                        d.trusted = !d.trusted;
                    }
                }
                S.TButton {
                    readonly property bool p: row.device?.paired ?? false
                    variant: "word"
                    compact: true
                    text: p ? Translation.tr("Forget") : Translation.tr("Keep paired")
                    onClicked: {
                        const d = row.device;
                        if (!d) return;
                        if (d.paired) {
                            row.stopWaiting();
                            d.forget();
                        } else {
                            row.pairNow();
                        }
                        row.more = false;
                    }
                }
                Item { Layout.fillWidth: true }
            }
        }
    }
}
