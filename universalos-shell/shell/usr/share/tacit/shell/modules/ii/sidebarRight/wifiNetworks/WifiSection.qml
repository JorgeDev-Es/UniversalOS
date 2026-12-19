import qs
import qs.services
import qs.services.network
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.ii.lock
import qs.modules.stratum as S
import QtQuick
import QtQuick.Layouts
import Quickshell

/**
 * Wi-Fi sub-page inside the control panel (Stratum Arena): borderless tactile rows with
 * signal iconography, recessed inline action/password wells, captive portal sign-in, and
 * hidden network join.
 */
Item {
    id: root
    property bool shown: false
    property bool displayed: shown
    property bool embedded: false
    readonly property int rowHeight: 52
    readonly property int maxRows: 8
    property bool settling: false
    property real unfolded: 0
    readonly property bool activeVisual: root.embedded ? root.displayed : root.shown
    readonly property var connectedNet: Network.friendlyWifiNetworks.find(n => n?.active) ?? null
    readonly property var otherNets: Network.friendlyWifiNetworks.filter(n => !n?.active)
    signal focusRestoreRequested()

    function restoreFocus() {
        root.forceActiveFocus();
        root.focusRestoreRequested();
    }

    function recount() {
        let u = 0;
        for (const c of rows.children)
            if (c.extraHeight !== undefined)
                u += c.extraHeight;
        root.unfolded = u;
    }
    Timer {
        id: settleTimer
        interval: 600
        onTriggered: root.settling = false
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
            scanLater.restart();
        } else {
            scanLater.stop();
            Network.wifiActionError = "";
        }
    }
    readonly property bool canScan: Network.wifiEnabled && Network.wifiStatus !== "disabled"
    onCanScanChanged: if (root.shown && root.canScan) scanLater.restart()
    Timer {
        id: scanLater
        interval: 500
        onTriggered: if (root.canScan) Network.rescanWifi()
    }
    Timer {
        interval: 15000
        repeat: true
        running: root.visible && root.shown && root.canScan
        onTriggered: if (!Network.wifiScanning && !Network.wifiConnecting) Network.rescanWifi()
    }

    function signalWord(strength) {
        if (strength > 75) return Translation.tr("Strong");
        if (strength > 45) return Translation.tr("Good");
        return Translation.tr("Weak");
    }

    function signalGlyph(strength) {
        if (strength > 75) return "wifi";
        if (strength > 45) return "wifi_2_bar";
        return "wifi_1_bar";
    }

    // Recessed Stratum text input well (with optional inline password visibility toggle)
    component StratumField: Item {
        id: fld
        property alias text: input.text
        property string placeholderText: ""
        property bool passwordField: false
        property bool revealed: false
        readonly property bool useShapes: fld.passwordField && !fld.revealed && (Config.options.lock?.materialShapeChars ?? true)
        property alias inputMethodHints: input.inputMethodHints
        signal accepted()
        signal escapePressed()
        signal edited()
        function focusInput() { input.forceActiveFocus(); }

        Layout.fillWidth: true
        implicitHeight: 34

        S.MaterialSurface {
            anchors.fill: parent
            role: 0
            radius: S.DS.rControl
            fillColor: S.DS.washWell
            edgeColor: input.activeFocus ? Qt.rgba(1, 1, 1, 0.16) : "transparent"
        }

        S.TFocusRing {
            shown: input.activeFocus
            corner: S.DS.rControl
        }

        S.TText {
            visible: input.text.length === 0
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 10
            anchors.rightMargin: fld.passwordField ? 36 : 10
            anchors.verticalCenter: parent.verticalCenter
            text: fld.placeholderText
            size: 13
            ink: "faint"
            elide: Text.ElideRight
        }

        TextInput {
            id: input
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: fld.passwordField ? 36 : 10
            verticalAlignment: TextInput.AlignVCenter
            echoMode: fld.passwordField && !fld.revealed ? TextInput.Password : TextInput.Normal
            renderType: Text.NativeRendering
            font.family: S.DS.fontMain
            font.pixelSize: 13
            color: fld.useShapes ? "transparent" : S.DS.inkMain
            selectionColor: fld.useShapes ? "transparent" : ColorUtils.transparentize(S.DS.accent, 0.65)
            selectedTextColor: fld.useShapes ? "transparent" : S.DS.inkMain
            cursorVisible: !fld.useShapes
            selectByMouse: true
            clip: true
            onAccepted: fld.accepted()
            onTextEdited: fld.edited()
            Keys.onEscapePressed: fld.escapePressed()

            Loader {
                active: fld.useShapes
                enabled: false
                anchors.fill: parent
                sourceComponent: PasswordChars {
                    enabled: false
                    length: input.text.length
                    selectionStart: input.selectionStart
                    selectionEnd: input.selectionEnd
                    cursorPosition: input.cursorPosition
                    charSize: 13
                    showCursor: input.activeFocus
                    useThemeColor: false
                    color: S.DS.inkMain
                    selectedTextColor: S.DS.inkMain
                    selectionColor: ColorUtils.transparentize(S.DS.accent, 0.55)
                }
            }
        }

        Item {
            visible: fld.passwordField
            anchors.right: parent.right
            anchors.rightMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            width: 26
            height: 26
            Accessible.role: Accessible.Button
            Accessible.name: fld.revealed ? Translation.tr("Hide password") : Translation.tr("Show password")

            S.MaterialSurface {
                anchors.fill: parent
                role: 1
                radius: S.DS.rControl - 2
                hovered: eyeArea.containsMouse
                pressed: eyeArea.pressed
                fillColor: eyeArea.pressed ? S.DS.washActive : eyeArea.containsMouse ? S.DS.washHover : "transparent"
            }

            S.TGlyph {
                anchors.centerIn: parent
                text: fld.revealed ? "visibility_off" : "visibility"
                size: 16
                ink: eyeArea.containsMouse ? "main" : "meta"
            }

            MouseArea {
                id: eyeArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onPressed: S.DS.markPointer()
                onClicked: fld.revealed = !fld.revealed
            }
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
                text: Translation.tr("Wi-Fi")
                role: "meta"
                size: 13
                wght: 520
                ink: "meta"
            }
            Item { Layout.fillWidth: true }
            S.TSwitch {
                checked: Network.wifiRadioPending ? Network.wifiRadioWanted : Network.wifiEnabled
                onToggled: val => {
                    Network.enableWifi(val);
                    if (root.shown)
                        scanLater.restart();
                }
            }
        }

        S.TText {
            Layout.fillWidth: true
            Layout.topMargin: 2
            Layout.bottomMargin: 4
            visible: Network.wifiActionError.length > 0
            text: Network.wifiActionError
            wrapMode: Text.WordWrap
            role: "meta"
            size: 13
            ink: "risk"
        }

        StyledFlickable {
            id: list
            Layout.fillWidth: true
            readonly property real cap: root.maxRows * root.rowHeight + 16 + root.unfolded
            implicitHeight: root.embedded ? rows.implicitHeight : (root.settling ? cap : Math.min(rows.implicitHeight, cap))
            contentHeight: rows.implicitHeight
            interactive: !root.embedded && contentHeight > height
            clip: !root.embedded

            Column {
                id: rows
                width: list.width
                spacing: 4

                // Active network hero card
                Repeater {
                    model: ScriptModel {
                        values: root.connectedNet ? [root.connectedNet] : []
                    }
                    delegate: WifiRow {
                        required property WifiAccessPoint modelData
                        network: modelData
                        featured: true
                        width: rows.width
                        rowHeight: 56
                    }
                }

                // Calm nearby networks header with inline scan status & manual refresh
                Item {
                    visible: Network.wifiEnabled && Network.wifiDevice.length > 0
                    width: rows.width
                    height: root.connectedNet ? 34 : 28

                    RowLayout {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.leftMargin: 0
                        anchors.rightMargin: -6
                        anchors.bottomMargin: 2
                        spacing: 6

                        S.TText {
                            Layout.fillWidth: true
                            text: root.connectedNet ? Translation.tr("Nearby networks") : Translation.tr("Available networks")
                            role: "meta"
                            size: 12
                            wght: 520
                            ink: "meta"
                        }

                        S.TText {
                            visible: Network.wifiScanning
                            text: Translation.tr("Scanning…")
                            role: "meta"
                            size: 12
                            ink: "faint"
                        }

                        S.TButton {
                            variant: "word"
                            compact: true
                            icon: "refresh"
                            enabled: root.canScan && !Network.wifiScanning
                            tooltip: Translation.tr("Scan for networks")
                            onClicked: Network.rescanWifi()
                        }
                    }
                }

                Repeater {
                    model: ScriptModel {
                        values: root.otherNets
                    }
                    delegate: WifiRow {
                        required property WifiAccessPoint modelData
                        network: modelData
                        width: rows.width
                        rowHeight: root.rowHeight
                    }
                }

                Item {
                    width: rows.width
                    height: 44
                    visible: Network.friendlyWifiNetworks.length === 0 || (root.connectedNet !== null && root.otherNets.length === 0 && !Network.wifiScanning)

                    S.TText {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: 6
                        anchors.verticalCenter: parent.verticalCenter
                        text: Network.wifiDevice.length === 0 ? Translation.tr("No Wi-Fi adapter")
                            : !Network.wifiEnabled ? Translation.tr("Wi-Fi is off")
                            : root.connectedNet !== null ? Translation.tr("No other networks nearby")
                            : (Network.wifiScanning ? Translation.tr("Looking for networks") : Translation.tr("No networks"))
                        role: "meta"
                        size: 13
                        ink: "meta"
                    }
                }

                HiddenRow {
                    width: rows.width
                    rowHeight: 42
                    visible: Network.wifiEnabled
                }
            }
        }
    }

    component HiddenRow: Item {
        id: hrow
        property int rowHeight: 42
        property bool open: false
        clip: true
        readonly property real extraHeight: hrow.open ? hiddenWell.implicitHeight + 6 : 0
        implicitHeight: hrow.rowHeight + hrow.extraHeight
        Behavior on implicitHeight {
            NumberAnimation {
                duration: S.DS.dur(240)
                easing.type: Easing.OutCubic
            }
        }
        Connections {
            target: root
            function onShownChanged() {
                if (!root.shown) {
                    hrow.open = false;
                    hiddenName.text = "";
                    hiddenPassword.text = "";
                    hiddenPassword.revealed = false;
                }
            }
        }
        Item {
            id: hline
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: hrow.rowHeight
            activeFocusOnTab: true
            Accessible.role: Accessible.Button
            Accessible.name: Translation.tr("Join another network")

            function toggleOpen() {
                hrow.open = !hrow.open;
                if (hrow.open) {
                    Network.hiddenJoinFailed = false;
                    Qt.callLater(() => hiddenName.focusInput());
                } else {
                    root.restoreFocus();
                }
            }

            Keys.onPressed: event => {
                S.DS.keyboardNavActive = true;
                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                    hline.toggleOpen();
                    event.accepted = true;
                }
            }

            S.MaterialSurface {
                anchors.fill: parent
                role: 1
                radius: S.DS.rControl
                hovered: hlineArea.containsMouse
                pressed: hlineArea.pressed
                fillColor: hlineArea.pressed ? S.DS.washActive
                    : hlineArea.containsMouse ? S.DS.washHover
                    : hrow.open ? S.DS.washSubtle
                    : "transparent"
            }

            S.TFocusRing {
                shown: hline.activeFocus
                corner: S.DS.rControl
            }

            MouseArea {
                id: hlineArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onPressed: S.DS.markPointer()
                onClicked: hline.toggleOpen()
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                spacing: 10

                S.TGlyph {
                    text: "add"
                    size: 18
                    ink: hlineArea.containsMouse || hrow.open ? "main" : "meta"
                }
                S.TText {
                    Layout.fillWidth: true
                    text: Network.hiddenJoining ? Translation.tr("Joining…") : Translation.tr("Join another network…")
                    role: "row"
                    size: 14
                    wght: 460
                    ink: hlineArea.containsMouse || hrow.open ? "main" : "sec"
                }
                S.TText {
                    Layout.maximumWidth: hrow.width / 2
                    visible: Network.hiddenJoinFailed && !hrow.open
                    text: Network.hiddenError.length > 0 ? Network.hiddenError : Translation.tr("Could not join")
                    elide: Text.ElideRight
                    role: "meta"
                    size: 13
                    ink: "risk"
                }
            }
        }

        Item {
            id: hiddenWell
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: hline.bottom
            anchors.topMargin: 4
            visible: hrow.open || hrow.implicitHeight > hrow.rowHeight + 1
            opacity: hrow.open ? 1.0 : 0.0
            Behavior on opacity {
                NumberAnimation {
                    duration: S.DS.dur(170)
                    easing.type: Easing.OutCubic
                }
            }
            implicitHeight: hiddenFields.implicitHeight + 20

            S.MaterialSurface {
                anchors.fill: parent
                role: 0
                radius: S.DS.rControl
                fillColor: S.DS.washWell
                edgeColor: S.DS.hairlineSoft
            }

            ColumnLayout {
                id: hiddenFields
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 10
                spacing: 8

                StratumField {
                    id: hiddenName
                    placeholderText: Translation.tr("Network name")
                    inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                    onAccepted: hiddenPassword.focusInput()
                    onEscapePressed: {
                        hrow.open = false;
                        root.restoreFocus();
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    StratumField {
                        id: hiddenPassword
                        placeholderText: Translation.tr("Password, if any")
                        passwordField: true
                        inputMethodHints: Qt.ImhSensitiveData
                        onAccepted: if (!Network.hiddenJoining && hiddenName.text.trim().length > 0) { Network.joinHidden(hiddenName.text.trim(), text); text = ""; revealed = false; hrow.open = false; root.restoreFocus(); }
                        onEscapePressed: {
                            hrow.open = false;
                            root.restoreFocus();
                        }
                    }
                    S.TButton {
                        variant: "primary"
                        compact: true
                        pill: true
                        text: Translation.tr("Join")
                        enabled: !Network.hiddenJoining && hiddenName.text.trim().length > 0
                        onClicked: {
                            Network.joinHidden(hiddenName.text.trim(), hiddenPassword.text);
                            hiddenPassword.text = "";
                            hiddenPassword.revealed = false;
                            hrow.open = false;
                            root.restoreFocus();
                        }
                    }
                }
            }
        }
    }

    component WifiRow: Item {
        id: row
        required property WifiAccessPoint network
        property int rowHeight: 52
        property bool featured: false
        property bool more: false
        readonly property bool current: row.network?.active ?? false
        readonly property bool connecting: Network.wifiConnectTarget === row.network && !row.current
        readonly property bool asking: row.network?.askingPassword ?? false
        readonly property string failure: row.network?.lastError ?? ""
        readonly property bool known: Network.isKnown(row.network?.ssid ?? "")
        readonly property bool enterprise: Network.isEnterprise(row.network)
        property string eapMethod: "peap"
        readonly property bool trusted: Network.isTrusted(row.network?.ssid ?? "")
        readonly property bool portal: row.current && Network.connectivity === "portal"
        readonly property string band: {
            const f = row.network?.frequency ?? 0;
            return f >= 5925 ? "6 GHz" : f >= 4900 ? "5 GHz" : f > 0 ? "2.4 GHz" : "";
        }
        readonly property string securityText: Network.securityLabel(row.network?.security)
        readonly property string detailLine: {
            const sig = root.signalWord(row.network?.strength ?? 0);
            if (row.current) {
                if (row.portal)
                    return Translation.tr("Sign-in required");
                const parts = [Translation.tr("Connected"), sig, row.trusted ? Translation.tr("Trusted") : ""].filter(x => x.length > 0);
                return parts.join(" · ");
            }
            if (row.known)
                return `${sig} · ${Translation.tr("Saved")}`;
            return (row.network?.isSecure ?? false)
                ? `${sig} · ${Translation.tr("Password")}`
                : `${sig} · ${Translation.tr("Open")}`;
        }
        readonly property int lineHeight: row.rowHeight
        onCurrentChanged: {
            if (!row.current) {
                row.more = false;
                row.acting = "";
            } else if (row.network) {
                row.network.lastError = "";
            }
        }
        onKnownChanged: {
            if (!row.known && !row.current) {
                row.more = false;
                row.acting = "";
            }
        }
        property string acting: ""
        function act(word) {
            Network.wifiActionError = "";
            row.acting = word;
            actTimer.restart();
        }
        readonly property string actionError: Network.wifiActionError
        onActionErrorChanged: if (row.actionError.length > 0) row.acting = "";
        Timer {
            id: actTimer
            interval: 12000
            onTriggered: {
                if (row.acting.length === 0)
                    return;
                row.acting = "";
                Network.wifiActionError = Translation.tr("Wi-Fi did not answer");
            }
        }
        onAskingChanged: {
            if (!row.asking) {
                passwordField.text = "";
                passwordField.revealed = false;
                identityField.text = "";
                if (row.network) row.network.lastError = "";
                root.restoreFocus();
            } else {
                Qt.callLater(() => row.enterprise ? identityField.focusInput() : passwordField.focusInput());
            }
        }
        function submit() {
            if (row.enterprise)
                Network.joinEnterprise(row.network, identityField.text, passwordField.text, row.eapMethod);
            else
                Network.changePassword(row.network, passwordField.text);
        }
        function activateRow() {
            if (row.connecting) {
                Network.cancelJoin(Translation.tr("Stopped joining"));
                return;
            }
            if (row.asking) {
                row.network.askingPassword = false;
                return;
            }
            if (row.current) {
                row.more = !row.more;
                return;
            }
            Network.connectToWifiNetwork(row.network);
        }

        readonly property bool extraOpen: row.asking || row.portal || row.more || row.failure.length > 0
        readonly property real extraHeight: row.extraOpen ? extraWell.implicitHeight : 0
        onExtraHeightChanged: root.recount()
        Component.onDestruction: Qt.callLater(root.recount)
        clip: true
        implicitHeight: row.lineHeight + row.extraHeight
        Behavior on implicitHeight {
            NumberAnimation {
                duration: S.DS.dur(240)
                easing.type: Easing.OutCubic
            }
        }

        // Single unified Stratum container wrapping header + expanded drawer (zero stacked double-bordered boxes)
        S.MaterialSurface {
            anchors.fill: parent
            role: 1
            radius: S.DS.rCard
            hovered: lineArea.containsMouse
            pressed: lineArea.pressed
            fillColor: lineArea.pressed ? S.DS.washActive
                : row.current ? (lineArea.containsMouse ? S.DS.washHover : S.DS.washActive)
                : row.extraOpen ? S.DS.washTray
                : lineArea.containsMouse ? S.DS.washHover
                : "transparent"
            edgeColor: row.current
                ? Qt.rgba(S.DS.accent.r, S.DS.accent.g, S.DS.accent.b, row.more ? 0.26 : 0.16)
                : row.extraOpen ? S.DS.hairlineSoft
                : "transparent"
        }

        Item {
            id: line
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: row.lineHeight
            activeFocusOnTab: true
            Accessible.role: Accessible.Button
            Accessible.name: `${row.network?.ssid ?? Translation.tr("Unknown")}, ${row.detailLine}`

            Keys.onPressed: event => {
                S.DS.keyboardNavActive = true;
                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                    row.activateRow();
                    event.accepted = true;
                } else if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier))) {
                    if (row.current || row.known)
                        row.more = !row.more;
                    event.accepted = true;
                }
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
                        if (row.current || row.known)
                            row.more = !row.more;
                        return;
                    }
                    row.activateRow();
                }
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: row.featured ? 12 : 10
                anchors.rightMargin: row.featured ? 10 : 10
                spacing: 10

                S.TGlyph {
                    text: root.signalGlyph(row.network?.strength ?? 0)
                    size: row.featured ? 20 : 19
                    ink: row.current ? "accent" : lineArea.containsMouse ? "main" : "meta"
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    S.TText {
                        Layout.fillWidth: true
                        text: row.network?.ssid ?? Translation.tr("Unknown")
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        role: "row"
                        size: 14
                        wght: row.current ? 560 : 460
                        ink: row.current ? "main" : "sec"
                    }
                    S.TText {
                        Layout.fillWidth: true
                        text: row.detailLine
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        role: "meta"
                        size: 12
                        ink: row.portal ? "accent" : "meta"
                    }
                }
                S.TText {
                    visible: row.connecting
                    text: lineArea.containsMouse ? Translation.tr("Stop") : Translation.tr("Connecting…")
                    role: "meta"
                    size: 13
                    wght: 500
                    ink: lineArea.containsMouse ? "risk" : "accent"
                }
                S.TText {
                    visible: !row.connecting && row.acting.length > 0
                    text: row.acting
                    role: "meta"
                    size: 13
                    ink: "meta"
                }
                S.TText {
                    visible: !row.connecting && row.acting.length === 0 && !row.current && lineArea.containsMouse && !row.asking
                    text: Translation.tr("Join")
                    role: "row"
                    size: 13
                    wght: 520
                    ink: "accent"
                }
                S.TGlyph {
                    visible: !row.connecting && row.acting.length === 0 && !lineArea.containsMouse && ((row.network?.isSecure && !row.network?.active) ?? false)
                    text: "lock"
                    size: 15
                    ink: "meta"
                }
                S.TGlyph {
                    visible: !row.connecting && row.acting.length === 0 && row.current
                    text: "check"
                    size: 17
                    ink: "accent"
                }
                S.TGlyph {
                    visible: !row.connecting && row.acting.length === 0 && row.current
                    text: "expand_more"
                    size: 18
                    ink: lineArea.containsMouse || row.more ? "main" : "meta"
                    rotation: row.more ? 180 : 0
                    Behavior on rotation {
                        NumberAnimation {
                            duration: S.DS.dur(200)
                            easing.type: Easing.OutCubic
                        }
                    }
                }
            }
        }

        Item {
            id: extraWell
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: line.bottom
            visible: row.extraOpen || row.implicitHeight > row.lineHeight + 1
            opacity: row.extraOpen ? 1.0 : 0.0
            Behavior on opacity {
                NumberAnimation {
                    duration: S.DS.dur(170)
                    easing.type: Easing.OutCubic
                }
            }
            implicitHeight: extra.implicitHeight + 22

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                anchors.top: parent.top
                height: 1
                color: S.DS.hairlineSoft
            }

            ColumnLayout {
                id: extra
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                anchors.topMargin: 10
                anchors.bottomMargin: 12
                spacing: 8

                // Non-redundant connection facts for the expanded active network (each fact stated once)
                ColumnLayout {
                    visible: row.more && row.current && (Network.ipAddress.length > 0 || row.band.length > 0 || row.securityText.length > 0 || Network.gateway.length > 0)
                    Layout.fillWidth: true
                    spacing: 4

                    RowLayout {
                        visible: Network.ipAddress.length > 0
                        Layout.fillWidth: true
                        S.TText {
                            text: Translation.tr("IP address")
                            role: "meta"
                            size: 12
                            ink: "meta"
                        }
                        Item { Layout.fillWidth: true }
                        S.TText {
                            text: Network.ipAddress
                            role: "meta"
                            size: 12
                            wght: 500
                            tabular: true
                            ink: "sec"
                        }
                    }

                    RowLayout {
                        visible: row.band.length > 0
                        Layout.fillWidth: true
                        S.TText {
                            text: Translation.tr("Band")
                            role: "meta"
                            size: 12
                            ink: "meta"
                        }
                        Item { Layout.fillWidth: true }
                        S.TText {
                            text: row.band
                            role: "meta"
                            size: 12
                            wght: 500
                            ink: "sec"
                        }
                    }

                    RowLayout {
                        visible: row.securityText.length > 0
                        Layout.fillWidth: true
                        S.TText {
                            text: Translation.tr("Security")
                            role: "meta"
                            size: 12
                            ink: "meta"
                        }
                        Item { Layout.fillWidth: true }
                        S.TText {
                            text: row.securityText
                            role: "meta"
                            size: 12
                            wght: 500
                            ink: "sec"
                        }
                    }

                    RowLayout {
                        visible: Network.gateway.length > 0
                        Layout.fillWidth: true
                        S.TText {
                            text: Translation.tr("Router")
                            role: "meta"
                            size: 12
                            ink: "meta"
                        }
                        Item { Layout.fillWidth: true }
                        S.TText {
                            text: Network.gateway
                            role: "meta"
                            size: 12
                            wght: 500
                            tabular: true
                            ink: "sec"
                        }
                    }
                }

                RowLayout {
                    visible: row.more && (row.current || row.known)
                    Layout.fillWidth: true
                    Layout.topMargin: row.current ? 4 : 0
                    spacing: 6
                    S.TButton {
                        visible: row.current
                        variant: "subtle"
                        compact: true
                        enabled: row.acting.length === 0
                        text: Translation.tr("Disconnect")
                        onClicked: {
                            row.act(Translation.tr("Disconnecting"));
                            Network.disconnectWifiNetwork();
                        }
                    }
                    S.TButton {
                        variant: row.trusted ? "subtle" : "word"
                        compact: true
                        enabled: row.acting.length === 0
                        text: row.trusted ? Translation.tr("Trusted ✓") : Translation.tr("Trust")
                        tooltip: Translation.tr("Home or work: no VPN needed here")
                        onClicked: Network.setTrusted(row.network.ssid, !row.trusted)
                    }
                    S.TButton {
                        variant: "word"
                        compact: true
                        enabled: row.acting.length === 0
                        text: Translation.tr("Forget")
                        onClicked: {
                            row.act(Translation.tr("Forgetting"));
                            Network.forgetWifiNetwork(row.network.ssid);
                        }
                    }
                    Item { Layout.fillWidth: true }
                }

                StratumField {
                    id: identityField
                    visible: row.asking && row.enterprise
                    placeholderText: Translation.tr("Username")
                    inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                    onAccepted: passwordField.focusInput()
                    onEscapePressed: {
                        row.network.askingPassword = false;
                        root.restoreFocus();
                    }
                }

                S.TText {
                    Layout.fillWidth: true
                    visible: row.failure.length > 0
                    text: row.failure
                    wrapMode: Text.WordWrap
                    role: "meta"
                    size: 13
                    ink: "risk"
                }

                ColumnLayout {
                    visible: row.asking
                    Layout.fillWidth: true
                    spacing: 8

                    StratumField {
                        id: passwordField
                        placeholderText: Translation.tr("Password")
                        passwordField: true
                        inputMethodHints: Qt.ImhSensitiveData
                        onAccepted: if (text.length > 0 && (!row.enterprise || identityField.text.length > 0)) row.submit()
                        onEdited: if (row.network) row.network.lastError = ""
                        onEscapePressed: {
                            row.network.askingPassword = false;
                            root.restoreFocus();
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Item { Layout.fillWidth: true }
                        S.TButton {
                            variant: "word"
                            compact: true
                            text: Translation.tr("Cancel")
                            onClicked: row.network.askingPassword = false
                        }
                        S.TButton {
                            variant: "primary"
                            compact: true
                            pill: true
                            text: Translation.tr("Join")
                            enabled: passwordField.text.length > 0 && (!row.enterprise || identityField.text.length > 0)
                            onClicked: row.submit()
                        }
                    }
                }

                RowLayout {
                    visible: row.asking && row.enterprise
                    Layout.fillWidth: true
                    spacing: 8
                    S.TText {
                        text: row.eapMethod === "ttls" ? "TTLS · PAP" : "PEAP · MSCHAPv2"
                        role: "meta"
                        size: 13
                        ink: "meta"
                    }
                    S.TButton {
                        variant: "word"
                        compact: true
                        text: Translation.tr("Change")
                        onClicked: row.eapMethod = row.eapMethod === "ttls" ? "peap" : "ttls"
                    }
                    Item { Layout.fillWidth: true }
                }

                S.TButton {
                    visible: row.portal
                    variant: "subtle"
                    compact: true
                    pill: true
                    icon: "captive_portal"
                    text: Translation.tr("Open network portal")
                    onClicked: {
                        Network.openPublicWifiPortal();
                        GlobalStates.sidebarRightOpen = false;
                    }
                }
            }
        }
    }
}
