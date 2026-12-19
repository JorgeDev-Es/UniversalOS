import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import Quickshell.Hyprland
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.primitives
import qs.modules.tacit
import qs.modules.stratum as S
// factory-allow: legacy-widget-regression — modules/settings/* primitives are migrated to Stratum
import ".."

Item {
    id: networkPage
    property var root
    property var pageScroll
    property var pageColumn
    property var faceCopy
    implicitHeight: netPage.implicitHeight

    ColumnLayout {
        id: netPage
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 0
        // the Wi-Fi network you are on: with a cable up networkName may be the cable's profile, so
        // the scan's active access point names it then
        readonly property string wifiName: Network.ethernet ? (Network.active?.ssid ?? "") : Network.networkName
        // what its trust is kept under and Forget forgets: the network's own name, as the VPN's rule and forgetWifiNetwork()
        // ask; wifiName can be the profile's
        // ("MyWifi 1"), so that is looked up when the scan has not named the network
        readonly property string wifiSsid: Network.active?.ssid ?? Network.savedConnections.find(c => c.name === netPage.wifiName)?.ssid ?? netPage.wifiName
        // a computer with only a cable: the device list has been read and holds no Wi-Fi device. NetworkManager
        // can still report the radio as enabled then, so the switch is judged by the device, not the radio.
        readonly property bool noAdapter: Network.devicesKnown && Network.wifiDevice.length === 0
        // a fresh list each time the page opens, not whatever the last scan left
        Component.onCompleted: if (Network.wifiEnabled) Network.rescanWifi()

        Group {
            SwitchRow {
                glyph: netPage.wifiName.length > 0 ? "wifi" : (Network.wifiEnabled && !netPage.noAdapter ? "wifi_find" : "wifi_off")
                label: "Wi-Fi"
                description: netPage.noAdapter ? "No Wi-Fi adapter"
                    : !Network.wifiEnabled ? (Network.wifiActionError.length > 0 ? Network.wifiActionError : "Off") : netPage.wifiName.length > 0 ? "" : "Not connected"
                enabled: !netPage.noAdapter
                checked: (Network.wifiRadioPending ? Network.wifiRadioWanted : Network.wifiEnabled) && !netPage.noAdapter
                onToggled: value => Network.enableWifi(value)
            }
            // a cable is trusted unless marked otherwise, with the same switch as a Wi-Fi network: off, the auto VPN
            // goes up over it (a hotel's or an office's socket)
            SettingRow {
                visible: Network.ethernet
                clickable: false
                glyph: "lan"
                label: "Wired"
                description: ["Connected", Network.isWiredTrusted(Network.wiredName) ? "Trusted" : ""].filter(x => x).join(" · ")
                control: RowMenu {
                    items: [
                        { label: "Trusted: home or work", checked: Network.isWiredTrusted(Network.wiredName),
                          run: () => { if (Network.wiredName.length > 0) Network.setWiredTrusted(Network.wiredName, !Network.isWiredTrusted(Network.wiredName)); } }
                    ]
                }
            }
            // the network you are on, under the switch, with what you can do to it: before, it was
            // a line of text here and its menu sat in Saved networks
            SettingRow {
                id: current
                visible: Network.wifiEnabled && netPage.wifiName.length > 0
                readonly property bool portal: Network.connectivity === "portal"
                clickable: current.portal
                leading: Signal { strength: Network.networkStrength }
                label: netPage.wifiName
                selected: true
                description: current.portal ? "Sign in to use this network"
                    : ["Connected", Network.wifiStatus === "limited" ? "No internet" : "", Network.isTrusted(netPage.wifiSsid) ? "Trusted" : ""].filter(x => x).join(" · ")
                onActivated: if (current.portal) Network.openPublicWifiPortal()
                control: RowMenu {
                    items: [
                        { label: "Disconnect", run: () => Network.disconnectWifiNetwork() },
                        { label: "Trusted: home or work", checked: Network.isTrusted(netPage.wifiSsid),
                          run: () => Network.setTrusted(netPage.wifiSsid, !Network.isTrusted(netPage.wifiSsid)) },
                        { label: "Forget this network", run: () => Network.forgetWifiNetwork(netPage.wifiSsid) }
                    ]
                }
            }
        }
        Group {
            id: nearbyNetworks
            title: "Nearby"
            visible: Network.wifiEnabled && !netPage.noAdapter
            property bool hiddenOpen: false
            property string hiddenHint: ""
            actions: S.TButton {
                icon: "refresh"
                text: Network.wifiScanning ? "Scanning…" : "Scan again"
                variant: "word"
                compact: true
                enabled: !Network.wifiScanning
                onClicked: Network.rescanWifi()
            }
            // saved ones first, then by strength in three steps, then by name: a steady order, as the
            // exact strength changes between scans and reshuffled the rows
            readonly property var others: Network.friendlyWifiNetworks.filter(n => !n.active && (n.ssid ?? "").length > 0)
                .map(n => ({ n: n, saved: Network.isKnown(n.ssid) ? 1 : 0, step: Math.min(2, Math.floor((n.strength ?? 0) / 34)) }))
                .sort((a, b) => (b.saved - a.saved) || (b.step - a.step) || a.n.ssid.localeCompare(b.n.ssid))
                .map(x => x.n)
            property bool showAll: false
            note: Network.wifiActionError.length > 0 ? Network.wifiActionError
                : others.length > 0 ? "" : (Network.wifiScanning ? "Looking for networks." : "No other networks in range.")
            Repeater {
                // kept row by row: the list is read each second while scanning, and a plain array
                // made every row anew each time (the page flickered)
                model: ScriptModel { values: nearbyNetworks.showAll ? nearbyNetworks.others : nearbyNetworks.others.slice(0, 6) }
                JoinRow {}
            }
            SettingRow {
                visible: !nearbyNetworks.showAll && nearbyNetworks.others.length > 6
                glyph: "expand_more"
                label: `Show ${nearbyNetworks.others.length - 6} more`
                onActivated: nearbyNetworks.showAll = true
            }
            SettingRow {
                glyph: "wifi_protected_setup"
                label: "Join hidden network"
                description: Network.hiddenJoining ? "Joining…" : (nearbyNetworks.hiddenHint || Network.hiddenError)
                onActivated: {
                    nearbyNetworks.hiddenHint = "";
                    nearbyNetworks.hiddenOpen = !nearbyNetworks.hiddenOpen;
                }
            }
            SettingRow {
                visible: nearbyNetworks.hiddenOpen
                topRule: true
                clickable: false
                stacked: true
                label: "Hidden network"
                onVisibleChanged: if (visible) hiddenSsidField.focusInput()
                control: RowLayout {
                    spacing: 6
                    LineField {
                        id: hiddenSsidField
                        Layout.fillWidth: true
                        implicitWidth: 130
                        placeholder: "Network name"
                        onTextChanged: nearbyNetworks.hiddenHint = ""
                        onAccepted: hiddenPassField.focusInput()
                        onCancelled: nearbyNetworks.hiddenOpen = false
                    }
                    LineField {
                        id: hiddenPassField
                        Layout.fillWidth: true
                        implicitWidth: 130
                        secret: true
                        placeholder: "Password (optional)"
                        onAccepted: hiddenJoinBtn.picked()
                        onCancelled: nearbyNetworks.hiddenOpen = false
                    }
                    Slab {
                        text: "Cancel"
                        onPicked: {
                            hiddenSsidField.text = "";
                            hiddenPassField.text = "";
                            nearbyNetworks.hiddenHint = "";
                            nearbyNetworks.hiddenOpen = false;
                        }
                    }
                    Slab {
                        id: hiddenJoinBtn
                        text: "Join"
                        key: "↵"
                        tone: "default"
                        onPicked: {
                            const ssid = hiddenSsidField.text.trim();
                            if (!ssid.length) {
                                nearbyNetworks.hiddenHint = "Enter the network name first";
                                hiddenSsidField.focusInput();
                                return;
                            }
                            nearbyNetworks.hiddenHint = "";
                            Network.joinHidden(ssid, hiddenPassField.text);
                            hiddenPassField.text = "";
                            nearbyNetworks.hiddenOpen = false;
                        }
                    }
                }
            }
        }
        Group {
            id: farSaved
            // saved networks out of range: the one you are on and the ones nearby are above, so none
            // shows twice
            readonly property var list: [...Network.savedConnections]
                .filter(c => c.name !== netPage.wifiName && c.ssid !== netPage.wifiSsid && !Network.friendlyWifiNetworks.some(n => (n.ssid ?? "") === c.ssid))
                .sort((a, b) => (b.lastUsed - a.lastUsed) || a.name.localeCompare(b.name))
            title: "Saved, not in range"
            visible: farSaved.list.length > 0
            Repeater {
                model: ScriptModel { values: farSaved.list; objectProp: "name" }
                SettingRow {
                    id: net
                    required property var modelData
                    clickable: false
                    glyph: "wifi_find"
                    label: net.modelData.name
                    description: [net.modelData.lastUsed > 0 ? `Last used ${new Date(net.modelData.lastUsed).toLocaleDateString(Qt.locale(), "d MMM")}` : "Never joined",
                        Network.isTrusted(net.modelData.ssid) ? "Trusted" : ""].filter(x => x.length > 0).join(" · ")
                    // Trusted is a property of the network, not something done to it often: it
                    // shows in the line under the name and is set from the menu with Forget.
                    control: RowMenu {
                        items: [
                            { label: "Trusted: home or work", checked: Network.isTrusted(net.modelData.ssid),
                              run: () => Network.setTrusted(net.modelData.ssid, !Network.isTrusted(net.modelData.ssid)) },
                            { label: "Forget this network", run: () => Network.forgetWifiNetwork(net.modelData.ssid, net.modelData.name) }
                        ]
                    }
                }
            }
        }
        Group {
            title: "VPN"
            note: Vpn.connections.length === 0 && Vpn.lastError.length === 0
                ? "No VPN profiles yet. Import a WireGuard profile to connect." : ""
            S.TStratumBanner {
                Layout.fillWidth: true
                Layout.bottomMargin: shown ? 6 : 0
                inset: 0
                shown: Vpn.lastError.length > 0
                tone: "risk"
                text: Vpn.failReason(Vpn.lastError) || Vpn.lastError
            }
            Repeater {
                model: Vpn.connections
                // its switch, and behind ⋯ what the control panel's row holds (VpnSection.qml): coming on by itself
                // on a network not trusted, and Forget
                SettingRow {
                    id: vpnRow
                    required property var modelData
                    readonly property bool auto: Vpn.autoVpn === vpnRow.modelData.name
                    glyph: "vpn_key"
                    label: vpnRow.modelData.name
                    description: [vpnRow.modelData.kind ?? "", vpnRow.auto ? "On when not trusted" : ""]
                        .filter(x => x.length > 0).join(" · ")
                    enabled: !Vpn.busy
                    onActivated: Vpn.toggle(vpnRow.modelData.name)
                    control: Row {
                        spacing: 4
                        RowMenu {
                            items: [
                                { label: "On when not trusted", checked: vpnRow.auto, run: () => Vpn.setAuto(vpnRow.modelData.name) },
                                { label: "Forget", run: () => Vpn.forget(vpnRow.modelData.name) }
                            ]
                        }
                        Toggle {
                            anchors.verticalCenter: parent.verticalCenter
                            focusPolicy: Qt.NoFocus
                            enabled: vpnRow.enabled
                            checked: vpnRow.modelData.active
                            onClicked: {
                                Vpn.toggle(vpnRow.modelData.name);
                                checked = Qt.binding(() => vpnRow.modelData.active);
                            }
                        }
                    }
                }
            }
            SettingRow {
                glyph: "add"
                label: "Import VPN profile"
                description: "Choose a WireGuard profile from this computer"
                enabled: !Vpn.busy
                onActivated: root.pickFile("Import VPN profile", Quickshell.env("HOME"), path => Vpn.importFile(path), false)
                control: S.TButton {
                    activeFocusOnTab: false
                    text: "Import…"
                    variant: "subtle"
                    compact: true
                    enabled: !Vpn.busy
                    onClicked: root.pickFile("Import VPN profile", Quickshell.env("HOME"), path => Vpn.importFile(path), false)
                }
            }
        }
        Advanced {
            SettingRow {
                clickable: false
                label: "This computer's address"
                description: "On the network you are connected to"
                control: StyledText {
                    text: Network.ipAddress || "None"
                    font.pixelSize: 15
                    font.features: { "tnum": 1 }
                    color: Tacit.inkSec
                }
            }
        }
    }

    component JoinRow: ColumnLayout {
        id: jr
        required property var modelData
        // a hairline above, as a group's own rows have, unless it is the group's first (Group.firstRow)
        property bool topRule: !!jr.parent && jr.parent.firstRow !== undefined && jr.parent.firstRow !== null && jr.parent.firstRow !== jr
        readonly property bool joining: Network.wifiConnectTarget === jr.modelData
        readonly property bool asking: jr.modelData?.askingPassword ?? false
        readonly property bool enterprise: Network.isEnterprise(jr.modelData)
        property string eapMethod: "peap"
        readonly property string failure: jr.modelData?.lastError ?? ""
        Layout.fillWidth: true
        spacing: 0
        function relayout() {}   // SettingRow calls this on its parent when it hides
        function submit() {
            if (jr.enterprise)
                Network.joinEnterprise(jr.modelData, identityField.text, passwordField.text, jr.eapMethod);
            else
                Network.changePassword(jr.modelData, passwordField.text);
            passwordField.text = "";
        }

        SettingRow {
            id: joinLine
            readonly property string ssid: jr.modelData?.ssid ?? ""
            readonly property bool saved: Network.isKnown(joinLine.ssid)
            topRule: jr.topRule
            leading: Signal { strength: jr.modelData?.strength ?? 0 }
            label: joinLine.ssid
            // the lock says secure; the line under the name is for state, and for "Open"
            description: jr.joining ? "Joining… click to stop"
                : jr.failure.length > 0 ? jr.failure
                : joinLine.saved ? ["Saved", Network.isTrusted(joinLine.ssid) ? "Trusted" : ""].filter(x => x).join(" · ")
                : (jr.modelData?.isSecure ?? false) ? "" : "Open"
            // what a click does, said on hover; a saved network's menu beside it
            control: Row {
                spacing: 12
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: joinLine.hovered && !jr.joining && !jr.asking
                    text: "Connect"
                    font.pixelSize: 15
                    color: Appearance.colors.colInkMain
                }
                MaterialSymbol {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: (jr.modelData?.isSecure ?? false) && !jr.joining
                    text: "lock"
                    iconSize: 16
                    color: Tacit.inkMeta
                }
                RowMenu {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: joinLine.saved
                    items: [
                        { label: "Trusted: home or work", checked: Network.isTrusted(joinLine.ssid),
                          run: () => Network.setTrusted(joinLine.ssid, !Network.isTrusted(joinLine.ssid)) },
                        { label: "Forget this network", run: () => Network.forgetWifiNetwork(joinLine.ssid) }
                    ]
                }
                // Reserve the menu slot on unsaved networks so lock icons share one vertical axis
                Item {
                    visible: !joinLine.saved
                    width: 32
                    height: 1
                }
            }
            onActivated: {
                if (jr.joining) {
                    Network.cancelJoin("Stopped joining");
                    return;
                }
                // the password box stays open: a click on the network again goes to it
                if (jr.asking) {
                    (jr.enterprise ? identityField : passwordField).focusInput();
                    return;
                }
                Network.connectToWifiNetwork(jr.modelData);
            }
        }
        SettingRow {
            visible: jr.asking
            topRule: true
            clickable: false
            stacked: jr.enterprise
            label: jr.enterprise ? "Sign in" : "Password"
            onVisibleChanged: if (visible) (jr.enterprise ? identityField : passwordField).focusInput()
            control: ColumnLayout {
                width: jr.enterprise ? parent.width : implicitWidth
                spacing: 8
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    LineField { id: identityField; Layout.fillWidth: jr.enterprise; visible: jr.enterprise; placeholder: "User name"; onAccepted: passwordField.focusInput(); onCancelled: jr.modelData.askingPassword = false }
                    LineField { id: passwordField; Layout.fillWidth: jr.enterprise; secret: true; placeholder: "Password"; onAccepted: jr.submit(); onCancelled: jr.modelData.askingPassword = false }
                    Slab { visible: !jr.enterprise; text: "Cancel"; onPicked: jr.modelData.askingPassword = false }
                    Slab { visible: !jr.enterprise; text: "Join"; key: "↵"; tone: "default"; onPicked: jr.submit() }
                }
                RowLayout {
                    visible: jr.enterprise
                    Layout.fillWidth: true
                    spacing: 8
                    S.TSegmented {
                        model: [{ label: "PEAP" }, { label: "TTLS" }]
                        currentIndex: jr.eapMethod === "ttls" ? 1 : 0
                        onActivated: idx => jr.eapMethod = idx === 1 ? "ttls" : "peap"
                    }
                    Item { Layout.fillWidth: true }
                    Slab { text: "Cancel"; onPicked: jr.modelData.askingPassword = false }
                    Slab { text: "Join"; key: "↵"; tone: "default"; onPicked: jr.submit() }
                }
            }
        }
    }
}
