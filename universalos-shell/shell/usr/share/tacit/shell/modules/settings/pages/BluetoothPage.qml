import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import Quickshell.Bluetooth
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.primitives
import qs.modules.tacit
import qs.modules.stratum as S
// factory-allow: legacy-widget-regression — modules/settings/* primitives are migrated to Stratum
import ".."

Item {
    id: bluetoothPage
    property var root
    property var pageScroll
    property var pageColumn
    property var faceCopy
    implicitHeight: btPage.implicitHeight

    ColumnLayout {
        id: btPage
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 0

        // Looks for devices while this page is open, the way the control panel does while its
        // Bluetooth section is (BluetoothSection.qml): pairable goes on with discovery, because
        // the adapter comes up unpairable after boot and BlueZ then refuses to bond.
        readonly property var adapter: Bluetooth.defaultAdapter
        // one split for both groups: a device is in the paired list when it is paired, bonded or
        // connected, and Nearby holds the rest (a connected one would otherwise be in neither)
        readonly property var knownDevices: Bluetooth.devices.values.filter(d => d.paired || d.bonded || d.connected)
        readonly property var nearbyDevices: BluetoothStatus.unpairedDevices.filter(d => !d.bonded)
        function look() {
            if (!btPage.adapter || !btPage.adapter.enabled)
                return;
            btPage.adapter.discovering = true;
            Qt.callLater(() => { if (btPage.adapter) btPage.adapter.pairable = true; });
            keepLooking.left = 8;
            keepLooking.restart();
        }
        function rescan() {
            if (!btPage.adapter || !btPage.adapter.enabled)
                return;
            if (btPage.adapter.discovering) {
                btPage.adapter.discovering = false;
                lookLater.restart();
            } else {
                btPage.look();
            }
        }
        // Passively check whether the pairing agent service/socket is up without opening a duplicate
        // BluetoothAgent socket client inside Settings (Settings has no pairing modal of its own).
        property bool agentReady: true
        Process {
            id: agentCheckProc
            running: true
            command: ["bash", "-c", '[ -S "${XDG_RUNTIME_DIR}/bt-agent.sock" ] || systemctl --user -q is-active quiet-btagent.service']
            onExited: code => btPage.agentReady = (code === 0)
        }
        Connections {
            target: root
            function onActiveChanged() {
                if (root.active && !agentCheckProc.running)
                    agentCheckProc.running = true;
            }
        }
        Component.onCompleted: lookLater.restart()
        Component.onDestruction: {
            if (btPage.adapter) {
                btPage.adapter.discovering = false;
                btPage.adapter.pairable = false;
            }
        }
        onAdapterChanged: btPage.look()
        Connections {
            target: btPage.adapter
            function onEnabledChanged() { lookLater.restart(); }
        }
        Timer {
            id: lookLater
            interval: 500
            onTriggered: btPage.look()
        }
        Timer {
            id: keepLooking
            // a freshly powered adapter answers "Resource Not Ready" for a second or two
            property int left: 0
            interval: 900
            repeat: true
            onTriggered: {
                if (!btPage.adapter || !btPage.adapter.enabled || btPage.adapter.discovering || keepLooking.left <= 0) {
                    keepLooking.stop();
                    return;
                }
                keepLooking.left -= 1;
                btPage.adapter.discovering = true;
            }
        }

        S.TText {
            visible: !btPage.agentReady
            Layout.fillWidth: true
            Layout.maximumWidth: 620
            Layout.topMargin: 14
            text: "Passcode pairing isn't ready yet. Devices that don't require a code can still pair."
            role: "meta"
            size: 13
            ink: "meta"
            wrapMode: Text.Wrap
        }

        Group {
            title: BluetoothStatus.available ? "" : "No adapter"
            SwitchRow {
                readonly property var connected: Bluetooth.devices.values.filter(d => d.connected)
                label: "Bluetooth"
                // what is connected now, with its battery when it reports one
                description: !BluetoothStatus.enabled ? "Off"
                    : connected.length === 0 ? "Nothing connected"
                    : `Connected to ${connected.map(d => BluetoothStatus.hasBattery(d) ? `${d.name} (${Math.round(d.battery * 100)}%)` : d.name).join(", ")}`
                enabled: BluetoothStatus.available
                checked: BluetoothStatus.enabled
                onToggled: value => BluetoothStatus.setPower(value)
            }
            SwitchRow {
                label: "Visible to other devices"
                description: "Only needed while another device is looking for this one"
                enabled: BluetoothStatus.enabled
                checked: Bluetooth.defaultAdapter?.discoverable ?? false
                onToggled: value => { if (Bluetooth.defaultAdapter) Bluetooth.defaultAdapter.discoverable = value }
            }
        }

        Group {
            title: "Devices you have paired"
            visible: btPage.knownDevices.length > 0
            Repeater {
                model: ScriptModel { values: btPage.knownDevices }
                SettingRow {
                    id: dev
                    required property var modelData
                    // The control panel's rule (BluetoothSection.qml DeviceRow): connect() and disconnect() return
                    // nothing and no signal reports a failure, so what was asked is remembered from the press, the
                    // row reads it at once, and a device that has not answered after a while says so.
                    property string asked: ""
                    property string failed: ""
                    readonly property bool busy: dev.asked !== ""
                        || dev.modelData.state === BluetoothDeviceState.Connecting
                        || dev.modelData.state === BluetoothDeviceState.Disconnecting
                    function ask(what) {
                        dev.failed = "";
                        dev.asked = what;
                        waitTimer.restart();
                    }
                    function toggleConnection() {
                        if (dev.busy)
                            return;
                        const d = dev.modelData;
                        if (!d)
                            return;
                        if (d.connected) {
                            dev.ask("disconnect");
                            d.disconnect();
                            return;
                        }
                        // BlueZ refuses a connect with the radio off and the refusal arrives nowhere
                        if (!BluetoothStatus.enabled) {
                            dev.failed = "Bluetooth is off";
                            return;
                        }
                        // trusted first, so it may come back on its own after a drop
                        if (!d.trusted)
                            d.trusted = true;
                        dev.ask("connect");
                        d.connect();
                        keepTrying.left = 3;
                        keepTrying.restart();
                    }
                    label: dev.modelData?.name || "Unknown device"
                    description: dev.modelData.state === BluetoothDeviceState.Connecting || dev.asked === "connect" ? "Connecting…"
                        : dev.modelData.state === BluetoothDeviceState.Disconnecting || dev.asked === "disconnect" ? "Disconnecting…"
                        : dev.modelData.connected
                        ? (BluetoothStatus.hasBattery(dev.modelData) ? `Connected · ${Math.round(dev.modelData.battery * 100)}%` : "Connected")
                        : dev.failed.length > 0 ? dev.failed
                        : "Paired"
                    glyph: Icons.getBluetoothDeviceMaterialSymbol(dev.modelData?.icon || "")
                    onActivated: dev.toggleConnection()
                    Timer {
                        id: waitTimer
                        interval: 12000
                        onTriggered: {
                            const d = dev.modelData;
                            if (!d || dev.asked === "")
                                return;
                            if (dev.asked === "connect" && !d.connected)
                                dev.failed = "Did not connect. Turn it on and try again";
                            else if (dev.asked === "disconnect" && d.connected)
                                dev.failed = "Did not disconnect";
                            dev.asked = "";
                        }
                    }
                    // An adapter that has just powered on rejects Connect for a second or two: ask again a few times
                    Timer {
                        id: keepTrying
                        property int left: 0
                        interval: 900
                        repeat: true
                        onTriggered: {
                            const d = dev.modelData;
                            if (!d || dev.asked !== "connect" || d.connected || d.state === BluetoothDeviceState.Connecting || keepTrying.left <= 0) {
                                keepTrying.stop();
                                return;
                            }
                            keepTrying.left -= 1;
                            d.connect();
                        }
                    }
                    Connections {
                        target: dev.modelData
                        function onConnectedChanged() {
                            if (dev.modelData.connected || dev.asked === "disconnect") {
                                dev.asked = "";
                                dev.failed = "";
                                waitTimer.stop();
                                keepTrying.stop();
                            }
                        }
                    }
                    control: RowLayout {
                        spacing: 6
                        S.TButton {
                            activeFocusOnTab: false
                            text: dev.modelData.connected ? "Disconnect" : "Connect"
                            variant: "subtle"
                            compact: true
                            enabled: !dev.busy
                            onClicked: dev.toggleConnection()
                        }
                        RowMenu {
                            items: [{ label: "Forget this device", run: () => dev.modelData.forget() }]
                        }
                    }
                }
            }
        }

        Group {
            title: "Nearby"
            visible: BluetoothStatus.enabled
            actions: S.TButton {
                icon: "refresh"
                text: "Scan again"
                variant: "word"
                compact: true
                enabled: BluetoothStatus.enabled
                onClicked: btPage.rescan()
            }
            note: btPage.nearbyDevices.length > 0
                ? (BluetoothStatus.hiddenUnnamedCount > 0 ? `${BluetoothStatus.hiddenUnnamedCount} more without a name are hidden.` : "")
                : "Looking for devices. Put yours in pairing mode to see it here."
            Repeater {
                // kept row by row while discovery updates the list (a plain array rebuilt every row)
                model: ScriptModel { values: btPage.nearbyDevices }
                PairRow {}
            }
        }
        Advanced {
            SwitchRow {
                label: "Hide devices with only a random address"
                description: "Phones and watches nearby rotate an address every few minutes and carry no name"
                checked: Config.options.bluetooth.hideUnnamedDevices
                onToggled: value => Config.options.bluetooth.hideUnnamedDevices = value
            }
        }
    }

    component PairRow: SettingRow {
        id: pr
        required property var modelData
        readonly property bool pending: (pr.modelData?.pairing ?? false) || root.pendingPairs.includes(pr.modelData?.address)
        property string failed: ""
        function triggerPair() {
            const d = pr.modelData;
            if (!d)
                return;
            if (pr.pending) {
                root.pendingPairs = root.pendingPairs.filter(a => a !== d.address);
                pairWait.stop();
                d.cancelPair();
                return;
            }
            pr.failed = "";
            root.pairAsked[d.address] = Date.now();
            root.pendingPairs = [...root.pendingPairs, d.address];
            pairWait.restart();
            d.pair();
        }
        label: pr.modelData?.name || "Unknown device"
        glyph: Icons.getBluetoothDeviceMaterialSymbol(pr.modelData?.icon || "")
        description: pr.pending ? "Pairing…" : pr.failed
        onActivated: pr.triggerPair()
        control: S.TButton {
            activeFocusOnTab: false
            text: pr.pending ? "Cancel" : "Pair"
            variant: "subtle"
            compact: true
            onClicked: pr.triggerPair()
        }
        Timer {
            id: pairWait
            interval: 15000
            onTriggered: {
                const d = pr.modelData;
                if (!d || d.paired || !root.pendingPairs.includes(d.address))
                    return;
                root.pendingPairs = root.pendingPairs.filter(a => a !== d.address);
                pr.failed = btPage.agentReady ? "Did not pair. Put it in pairing mode and try again"
                    : "Did not pair. It may need a code confirmed on screen";
            }
        }
    }
}
