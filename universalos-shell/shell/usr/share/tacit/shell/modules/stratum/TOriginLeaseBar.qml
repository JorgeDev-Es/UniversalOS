import QtQuick
import QtQuick.Layouts

// Sleek single-row Antigravity-style browser toolbar with origin lease status,
// editable URL pill, nav controls, hold-to-revoke, and compact Your turn privacy strip.
Item {
    id: leaseBar

    property string allowedOrigin: ""
    property string pagePath: ""
    state: "active"                       // "active" | "your_turn" | "crashed" | "revoked"
    property bool vaultMatchAvailable: false
    property bool vaultFilled: false
    property bool crossChannelLocked: true
    property string yourTurnReason: ""
    property bool showInlineReload: true
    property bool showNavControls: false
    property bool showStageControls: false
    property bool stageCanGoBack: false
    property bool stageExpandable: false
    property bool stageExpanded: false
    property bool canGoBack: false
    property bool canGoForward: false
    property bool loading: false
    property string openInBrowserTooltip: "Open in Browser"

    signal fillVaultRequested()
    signal handBackRequested()
    signal takeOverRequested()
    signal reloadRequested()
    signal revokeLeaseConfirmed()
    signal backRequested()
    signal forwardRequested()
    signal navigateRequested(string url)
    signal openInBrowserRequested()
    signal stageBackRequested()
    signal toggleExpandedRequested()
    signal closeStageRequested()
    signal addressBarReleased()

    readonly property bool tightWidth: width > 0 && width < 620
    readonly property bool ultraNarrow: width > 0 && width < Math.round(440 * Math.max(1.0, DS.fontScale))
    readonly property string displayAddress: pagePath.length > 0 ? pagePath : allowedOrigin
    readonly property var addressParts: _splitDisplayAddress(displayAddress)
    readonly property bool isHttpsAddress: displayAddress.trim().toLowerCase().indexOf("https://") === 0
    readonly property string stateLabel: state === "your_turn" ? "Your turn"
                                       : state === "crashed" ? "Stopped"
                                       : state === "revoked" ? "Access ended"
                                       : "Active"

    readonly property var yourTurnGuidance: _classifyYourTurnReason(yourTurnReason, vaultFilled)

    function _classifyYourTurnReason(rawReason, isVaultFilled) {
        if (isVaultFilled) {
            return {
                icon: "shield",
                text: "Saved login filled. Assistant cannot see this page, passwords, or sign-in codes while you finish."
            };
        }
        const raw = String(rawReason ?? "").trim();
        const low = raw.toLowerCase();
        if (/\b(upload|file|cv|resume|attach)\b/.test(low)) {
            return {
                icon: "upload_file",
                text: "Your turn — pick the file to upload, then hand back when done."
            };
        }
        if (/\b(captcha|verification|verify|human|robot|turnstile|challenge|bot|arkose)\b/.test(low)) {
            return {
                icon: "verified_user",
                text: "Your turn — complete the verification check on this page, then hand back."
            };
        }
        if (/\b(payment|pay|checkout|card|billing|3ds|submit|apply|application|purchase|confirm)\b/.test(low)) {
            return {
                icon: "credit_card",
                text: "Your turn — review and confirm this step yourself. Assistant is paused."
            };
        }
        if (/\b(redirect|origin|sso|oauth|bankid|external|navigated)\b/.test(low)) {
            return {
                icon: "open_in_new",
                text: "Your turn — this page moved to another site. Review it and hand back when ready."
            };
        }
        if (/\b(login|sign[\s_-]?in|auth|password|passwd|otp|2fa|mfa|credential)\b/.test(low)) {
            return {
                icon: "shield",
                text: "Your turn — finish signing in. Assistant cannot see passwords or sign-in codes."
            };
        }
        if (raw.length > 0 && raw.indexOf("_") < 0 && raw.length <= 120) {
            return {
                icon: "shield",
                text: "Your turn — " + raw
            };
        }
        return {
            icon: "shield",
            text: "Your turn — assistant cannot see this page, your saved password, or sign-in codes."
        };
    }

    function _splitDisplayAddress(raw) {
        const s = String(raw ?? "").trim();
        if (s.length === 0)
            return { host: "", rest: "" };
        const m = s.match(/^(?:[a-zA-Z][a-zA-Z0-9+.-]*:\/\/)?([^\/?#]+)(.*)$/);
        if (!m)
            return { host: s, rest: "" };
        let host = m[1] || "";
        if (host.indexOf("www.") === 0 && host.length > 4)
            host = host.slice(4);
        let rest = m[2] || "";
        if (rest === "/")
            rest = "";
        return { host: host, rest: rest };
    }

    function focusAddressBar() {
        if (urlInput.readOnly)
            return;
        urlInput.forceActiveFocus();
        Qt.callLater(() => {
            if (urlInput.activeFocus)
                urlInput.selectAll();
        });
    }

    function _normalizeNavUrl(raw) {
        const s = String(raw ?? "").trim();
        if (s.length === 0)
            return "";
        if (/^[a-zA-Z][a-zA-Z0-9+.-]*:\/\//.test(s))
            return s;
        if (s.indexOf(" ") < 0 && s.indexOf(".") > 0)
            return "https://" + s;
        return "https://duckduckgo.com/?q=" + encodeURIComponent(s);
    }

    implicitHeight: layout.implicitHeight
    implicitWidth: 360
    width: parent ? parent.width : implicitWidth

    ColumnLayout {
        id: layout
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: 0

        // Single sleek browser chrome bar
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: Math.max(42, Math.round(42 * Math.max(1.0, DS.fontScale)))

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                spacing: 4

                TButton {
                    visible: leaseBar.stageCanGoBack
                    variant: "word"
                    compact: true
                    icon: "arrow_back"
                    tooltip: "Back to previous panel"
                    onClicked: leaseBar.stageBackRequested()
                }

                Rectangle {
                    visible: leaseBar.stageCanGoBack && leaseBar.showNavControls
                    Layout.preferredWidth: 1
                    Layout.preferredHeight: 16
                    Layout.leftMargin: 2
                    Layout.rightMargin: 2
                    Layout.alignment: Qt.AlignVCenter
                    color: DS.hairlineSoft
                }

                TButton {
                    visible: leaseBar.showNavControls
                    enabled: leaseBar.canGoBack && leaseBar.state !== "revoked"
                    variant: "word"
                    compact: true
                    icon: "arrow_back"
                    tooltip: "Back"
                    onClicked: leaseBar.backRequested()
                }

                TButton {
                    visible: leaseBar.showNavControls && !leaseBar.ultraNarrow
                    enabled: leaseBar.canGoForward && leaseBar.state !== "revoked"
                    variant: "word"
                    compact: true
                    icon: "arrow_forward"
                    tooltip: "Forward"
                    onClicked: leaseBar.forwardRequested()
                }

                TButton {
                    visible: leaseBar.showNavControls
                    enabled: leaseBar.state !== "revoked"
                    variant: "word"
                    compact: true
                    icon: leaseBar.loading ? "hourglass_top" : "refresh"
                    tooltip: "Reload"
                    onClicked: leaseBar.reloadRequested()
                }

                // Rounded editable address pill
                Item {
                    id: addressPill
                    Layout.fillWidth: true
                    Layout.minimumWidth: leaseBar.tightWidth ? 96 : 140
                    Layout.preferredHeight: Math.max(28, Math.round(28 * Math.max(1.0, DS.fontScale)))
                    Layout.alignment: Qt.AlignVCenter

                    MaterialSurface {
                        anchors.fill: parent
                        radius: DS.rPill
                        role: 0
                        fillColor: DS.washWell
                        edgeColor: (urlInput.activeFocus && !DS.keyboardNavActive)
                            ? DS.accent
                            : (urlInput.activeFocus && DS.keyboardNavActive ? "transparent" : DS.hairlineSoft)
                        hovered: urlInput.activeFocus || addrHoverMa.containsMouse
                    }

                    TFocusRing {
                        shown: urlInput.activeFocus
                        corner: DS.rPill
                        outset: 0
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 6

                        TGlyph {
                            text: leaseBar.state === "crashed" ? "warning"
                                : leaseBar.state === "revoked" ? "block"
                                : (leaseBar.isHttpsAddress ? "lock" : "language")
                            size: 14
                            ink: (leaseBar.state === "crashed" || leaseBar.state === "revoked") ? "risk" : "meta"
                        }

                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true

                            // Crisp left-aligned host + muted path readout when unfocused (never left-clips!)
                            RowLayout {
                                visible: !urlInput.activeFocus
                                anchors.fill: parent
                                spacing: 0

                                TText {
                                    Layout.maximumWidth: parent.width
                                    Layout.fillWidth: leaseBar.addressParts.rest.length === 0
                                    Layout.alignment: Qt.AlignVCenter
                                    text: leaseBar.addressParts.host.length > 0
                                        ? leaseBar.addressParts.host
                                        : leaseBar.displayAddress
                                    role: "row"
                                    size: 13
                                    wght: 500
                                    ink: "main"
                                    elide: Text.ElideRight
                                }

                                TText {
                                    visible: leaseBar.addressParts.rest.length > 0
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    Layout.alignment: Qt.AlignVCenter
                                    text: leaseBar.addressParts.rest
                                    role: "row"
                                    size: 13
                                    wght: 430
                                    ink: "meta"
                                    elide: Text.ElideRight
                                }
                            }

                            TextInput {
                                id: urlInput
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                opacity: activeFocus ? 1.0 : 0.0
                                renderType: Text.NativeRendering
                                color: DS.inkMain
                                selectionColor: Qt.alpha(DS.accent, 0.28)
                                selectedTextColor: DS.inkMain
                                font.family: DS.fontMain
                                font.pixelSize: Math.max(13, Math.round(13 * DS.fontScale))
                                font.weight: Font.Medium
                                font.hintingPreference: Font.PreferNoHinting
                                clip: true
                                selectByMouse: true
                                readOnly: !leaseBar.showNavControls || leaseBar.state === "revoked"
                                activeFocusOnTab: (!readOnly && visible) || activeFocus
                                onTextChanged: {
                                    if (!activeFocus)
                                        cursorPosition = 0;
                                }
                                onActiveFocusChanged: {
                                    if (activeFocus) {
                                        if (text !== leaseBar.displayAddress)
                                            text = leaseBar.displayAddress;
                                        Qt.callLater(() => {
                                            if (urlInput.activeFocus)
                                                urlInput.selectAll();
                                        });
                                    } else {
                                        cursorPosition = 0;
                                    }
                                }
                                Keys.onReturnPressed: event => {
                                    event.accepted = true;
                                    const target = leaseBar._normalizeNavUrl(text);
                                    focus = false;
                                    if (target.length > 0)
                                        leaseBar.navigateRequested(target);
                                    leaseBar.addressBarReleased();
                                }
                                Keys.onEnterPressed: event => {
                                    event.accepted = true;
                                    const target = leaseBar._normalizeNavUrl(text);
                                    focus = false;
                                    if (target.length > 0)
                                        leaseBar.navigateRequested(target);
                                    leaseBar.addressBarReleased();
                                }
                                Keys.onEscapePressed: event => {
                                    event.accepted = true;
                                    text = leaseBar.displayAddress;
                                    cursorPosition = 0;
                                    focus = false;
                                    leaseBar.addressBarReleased();
                                }

                                Binding {
                                    target: urlInput
                                    property: "text"
                                    value: leaseBar.displayAddress
                                    when: !urlInput.activeFocus
                                    restoreMode: Binding.RestoreNone
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    acceptedButtons: Qt.NoButton
                                    hoverEnabled: true
                                    cursorShape: urlInput.readOnly ? Qt.ArrowCursor : Qt.IBeamCursor
                                }
                            }

                            MouseArea {
                                id: addrHoverMa
                                anchors.fill: parent
                                visible: !urlInput.activeFocus
                                hoverEnabled: true
                                cursorShape: urlInput.readOnly ? Qt.ArrowCursor : Qt.IBeamCursor
                                onPressed: DS.markPointer()
                                onClicked: {
                                    if (urlInput.readOnly)
                                        return;
                                    urlInput.forceActiveFocus();
                                    Qt.callLater(() => {
                                        if (urlInput.activeFocus)
                                            urlInput.selectAll();
                                    });
                                }
                            }
                        }

                        // Compact active status dot (crashed/revoked already carry risk glyph on the left; your_turn carries privacy strip)
                        Rectangle {
                            visible: leaseBar.state === "active"
                            Layout.preferredWidth: 7
                            Layout.preferredHeight: 7
                            radius: 4
                            Layout.alignment: Qt.AlignVCenter
                            color: DS.accent
                        }
                    }
                }

                TButton {
                    visible: leaseBar.showNavControls && leaseBar.state === "active"
                    variant: "subtle"
                    compact: true
                    icon: "pan_tool"
                    text: leaseBar.tightWidth ? "" : "Take over"
                    tooltip: "Take manual control of this page"
                    onClicked: leaseBar.takeOverRequested()
                }

                TButton {
                    visible: leaseBar.showNavControls && !leaseBar.ultraNarrow && (leaseBar.state === "active" || leaseBar.state === "your_turn")
                    variant: "word"
                    compact: true
                    icon: "open_in_new"
                    tooltip: leaseBar.openInBrowserTooltip
                    onClicked: leaseBar.openInBrowserRequested()
                }

                THoldAction {
                    id: revokeHold
                    visible: leaseBar.state !== "revoked"
                    compact: true
                    text: leaseBar.tightWidth ? "End" : "End access"
                    tooltip: "Hold to end site access"
                    onConfirmed: leaseBar.revokeLeaseConfirmed()
                }

                TButton {
                    visible: leaseBar.showStageControls && leaseBar.stageExpandable
                    variant: "word"
                    compact: true
                    icon: leaseBar.stageExpanded ? "close_fullscreen" : "open_in_full"
                    tooltip: leaseBar.stageExpanded ? "Split view" : "Expand browser"
                    onClicked: leaseBar.toggleExpandedRequested()
                }

                TButton {
                    visible: leaseBar.showStageControls
                    variant: "word"
                    compact: true
                    icon: "close"
                    tooltip: "Close"
                    onClicked: leaseBar.closeStageRequested()
                }
            }
        }

        // Single clear conditional privacy strip during Your turn (stacks buttons below copy when narrow)
        Item {
            visible: leaseBar.state === "your_turn"
            Layout.fillWidth: true
            Layout.leftMargin: 8
            Layout.rightMargin: 8
            Layout.bottomMargin: visible ? 6 : 0
            Layout.preferredHeight: visible ? Math.max(40, yourTurnGrid.implicitHeight + 16) : 0

            MaterialSurface {
                anchors.fill: parent
                radius: DS.rControl
                role: 1
                fillColor: Qt.alpha(DS.attention, 0.14)
                edgeColor: Qt.alpha(DS.attention, 0.22)
            }

            GridLayout {
                id: yourTurnGrid
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 10
                anchors.topMargin: 8
                anchors.bottomMargin: 8
                columns: leaseBar.tightWidth ? 1 : 2
                columnSpacing: 10
                rowSpacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    TGlyph {
                        Layout.alignment: Qt.AlignTop
                        Layout.topMargin: 2
                        text: leaseBar.yourTurnGuidance.icon
                        size: 15
                        ink: "attention"
                    }

                    TText {
                        Layout.fillWidth: true
                        text: leaseBar.yourTurnGuidance.text
                        role: "meta"
                        size: 13
                        wght: 480
                        ink: "main"
                        wrapMode: Text.WordWrap
                        lineHeight: 1.35
                    }
                }

                RowLayout {
                    Layout.alignment: leaseBar.tightWidth ? Qt.AlignRight : Qt.AlignVCenter
                    spacing: 8

                    TButton {
                        visible: leaseBar.vaultMatchAvailable && !leaseBar.vaultFilled
                        variant: "elevated"
                        compact: true
                        icon: "key"
                        text: "Fill login"
                        tooltip: "Fill saved password into the password box"
                        onClicked: leaseBar.fillVaultRequested()
                    }

                    TButton {
                        variant: "primary"
                        compact: true
                        text: "Hand back"
                        onClicked: leaseBar.handBackRequested()
                    }
                }
            }
        }

        // Compact crashed strip (when inline reload is enabled)
        RowLayout {
            visible: leaseBar.state === "crashed" && leaseBar.showInlineReload
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            Layout.topMargin: 6
            Layout.bottomMargin: 6
            spacing: 10

            TText {
                Layout.fillWidth: true
                text: "This page stopped responding"
                role: "row"
                size: 13
                wght: 480
                ink: "risk"
                wrapMode: Text.WordWrap
            }

            TButton {
                variant: "primary"
                compact: true
                text: "Reload"
                onClicked: leaseBar.reloadRequested()
            }
        }

        // Compact revoked strip
        TText {
            visible: leaseBar.state === "revoked"
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            Layout.topMargin: 6
            Layout.bottomMargin: 6
            text: leaseBar.allowedOrigin.length > 0
                ? ("Access to " + leaseBar.allowedOrigin + " was ended.")
                : "Site access was ended."
            role: "meta"
            size: 13
            ink: "meta"
            wrapMode: Text.WordWrap
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 1
            color: DS.hairlineSoft
        }
    }
}
