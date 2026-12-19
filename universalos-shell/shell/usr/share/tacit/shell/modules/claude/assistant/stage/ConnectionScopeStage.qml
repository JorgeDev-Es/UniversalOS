import QtQuick
import QtQuick.Layouts
import qs.modules.stratum as S
import "../a2ui"

// Lazy-loaded per-account permission editor inside TDockedStage.
// Uses S.TSegmented (or wrapped chips when narrow with >= 3 tiers), honest connection status,
// private on-device sign-in facts, and S.THoldAction for Disconnect when connected.
Item {
    id: root

    property var store: null
    property string connectorId: ""
    property string connectorLayer: ""
    property string accountName: ""
    property string accountSubtitle: ""
    property string currentScope: "Read only"
    property var scopeOptions: []
    property var permissionTiers: []
    property string vaultNote: "Saved sign-ins stay private on this computer."
    property string summaryNote: ""

    property bool _modelKnown: false
    property bool _modelConnected: false
    property bool _modelReauthRequired: false
    property bool _disconnectedByUser: false
    property bool _waitingForSignIn: false

    signal scopeChanged(string connectorId, string scopeLabel)
    signal disconnectConfirmed(string connectorId)

    function tierSlugToLabel(slug) {
        const s = String(slug ?? "").trim().toLowerCase();
        if (s === "read_only" || s === "read only") return "Read only";
        if (s === "draft_only" || s === "draft only") return "Draft only";
        if (s === "read_and_add" || s === "read & add" || s === "read and add") return "Read & add";
        if (s === "ask_before_send" || s === "ask before send") return "Ask before send";
        return String(slug ?? "").trim();
    }

    function tierLabelToSlug(label) {
        const s = String(label ?? "").trim().toLowerCase();
        if (s === "draft_only" || s.indexOf("draft") >= 0) return "draft_only";
        if (s === "read_and_add" || s.indexOf("add") >= 0) return "read_and_add";
        if (s === "ask_before_send" || s.indexOf("ask") >= 0) return "ask_before_send";
        return "read_only";
    }

    function _lookupRawTiers() {
        if (Array.isArray(root.permissionTiers) && root.permissionTiers.length > 0)
            return root.permissionTiers;
        if (typeof root.permissionTiers === "string" && root.permissionTiers.length > 0) {
            try {
                const parsed = JSON.parse(root.permissionTiers);
                if (Array.isArray(parsed) && parsed.length > 0) return parsed;
            } catch (e) {}
        }
        if (root.store && root.connectorId.length > 0) {
            if (typeof root.store.permissionTiersFor === "function") {
                const fromFn = root.store.permissionTiersFor(root.connectorId);
                if (Array.isArray(fromFn) && fromFn.length > 0)
                    return fromFn;
            }
            if ("connectorMetaById" in root.store && root.store.connectorMetaById && root.store.connectorMetaById[root.connectorId]) {
                const meta = root.store.connectorMetaById[root.connectorId];
                const mt = meta.permission_tiers ?? meta.permissionTiers;
                if (Array.isArray(mt) && mt.length > 0)
                    return mt;
            }
            if ("_hydratedAccounts" in root.store && Array.isArray(root.store._hydratedAccounts)) {
                const list = root.store._hydratedAccounts;
                for (let i = 0; i < list.length; i++) {
                    const item = list[i];
                    if (!item) continue;
                    const cid = String(item.connector_id ?? item.connectorId ?? item.connection_id ?? item.id ?? "");
                    if (cid === root.connectorId) {
                        const ht = item.permission_tiers ?? item.permissionTiers;
                        if (Array.isArray(ht) && ht.length > 0)
                            return ht;
                    }
                }
            }
        }
        return [];
    }

    readonly property string resolvedLayer: {
        if (root.connectorLayer.length > 0)
            return root.connectorLayer;
        if (root.store && root.store.connectionsModel
                && typeof root.store.connectionsModel.connectorById === "function"
                && root.connectorId.length > 0) {
            const c = root.store.connectionsModel.connectorById(root.connectorId);
            if (c && c.layer)
                return String(c.layer);
        }
        return "";
    }

    readonly property var resolvedOptions: {
        const _hc = (root.store && "hydrationCount" in root.store) ? root.store.hydrationCount : 0;
        if (Array.isArray(root.scopeOptions) && root.scopeOptions.length > 0)
            return root.scopeOptions.slice(0, 4);
        const rawTiers = root._lookupRawTiers();
        if (rawTiers.length > 0) {
            const out = [];
            for (let i = 0; i < rawTiers.length && out.length < 4; i++) {
                const lbl = root.tierSlugToLabel(rawTiers[i]);
                if (lbl.length > 0 && out.indexOf(lbl) < 0)
                    out.push(lbl);
            }
            if (out.length > 0)
                return out;
        }
        if (root.resolvedLayer === "mcp")
            return ["Read only"];
        return ["Read only", "Draft only", "Ask before send"];
    }

    readonly property bool isDisconnected: {
        if (root._disconnectedByUser)
            return true;
        const s = String(root.currentScope ?? "").trim().toLowerCase();
        if (s === "disconnected" || s === "not connected" || s === "waiting for sign-in…")
            return true;
        if (root._modelKnown)
            return !root._modelConnected;
        return false;
    }

    readonly property bool isConnected: !root.isDisconnected

    readonly property bool showWaitingForSignIn: !root._disconnectedByUser
        && (root._waitingForSignIn
            || String(root.currentScope ?? "").trim().toLowerCase().indexOf("waiting") === 0
            || Boolean(root.store && "pendingOAuthConnectorId" in root.store
                && String(root.store.pendingOAuthConnectorId ?? "") === root.connectorId
                && root.connectorId.length > 0))

    readonly property string pendingReauthTier: {
        if (!root.store || root.connectorId.length === 0)
            return "";
        if ("pendingReauthTierById" in root.store && root.store.pendingReauthTierById)
            return String(root.store.pendingReauthTierById[root.connectorId] ?? "").trim();
        if (typeof root.store.pendingReauthTierFor === "function")
            return String(root.store.pendingReauthTierFor(root.connectorId) ?? "").trim();
        return "";
    }

    readonly property bool isReauthRequired: {
        if (root._disconnectedByUser)
            return false;
        if (root.pendingReauthTier.length > 0)
            return true;
        if (root._modelReauthRequired)
            return true;
        const s = String(root.currentScope ?? "").trim().toLowerCase();
        return s === "sign in to grant access" || s === "reauth_required";
    }

    function requestConnect() {
        if (root.connectorId.length === 0)
            return;
        const requestedTier = root.pendingReauthTier.length > 0 ? root.pendingReauthTier : "read_only";
        root._disconnectedByUser = false;
        root._waitingForSignIn = true;
        if (root.store && typeof root.store.connectAccount === "function") {
            root.store.connectAccount(root.connectorId, root.accountName);
        } else if (root.store && typeof root.store.commandDispatched === "function") {
            root.store.commandDispatched("connector_auth_start", {
                connection_id: root.connectorId,
                tier: requestedTier
            });
        }
    }

    function requestGrantAccess() {
        if (root.connectorId.length === 0)
            return;
        const requestedTier = root.pendingReauthTier.length > 0
            ? root.pendingReauthTier
            : (root.selectedScopeIndex >= 0 && root.selectedScopeIndex < root.resolvedOptions.length
                ? root.tierLabelToSlug(root.resolvedOptions[root.selectedScopeIndex])
                : "read_only");
        root._disconnectedByUser = false;
        root._waitingForSignIn = true;
        if (root.store && typeof root.store.commandDispatched === "function") {
            root.store.commandDispatched("connector_auth_start", {
                connection_id: root.connectorId,
                tier: requestedTier
            });
        }
    }

    readonly property int selectedScopeIndex: {
        if (root.isDisconnected)
            return -1;
        const idx = resolvedOptions.indexOf(root.currentScope);
        return idx >= 0 ? idx : 0;
    }

    readonly property bool wrapScopeTiers: root.resolvedOptions.length >= 3 && (root.width <= 0 || root.width < 430)

    readonly property string resolvedScopeError: {
        if (!root.store || !("lastScopeError" in root.store))
            return "";
        return String(root.store.lastScopeError ?? "").trim();
    }

    function _selectScope(index) {
        if (!root.isConnected)
            return;
        if (index < 0 || index >= root.resolvedOptions.length)
            return;
        const nextScope = String(root.resolvedOptions[index]);
        if (nextScope === root.currentScope)
            return;
        root.currentScope = nextScope;
        root.scopeChanged(root.connectorId, nextScope);
        if (root.store && root.store.connectionsModel
                && typeof root.store.connectionsModel.setScope === "function"
                && root.connectorId.length > 0) {
            root.store.connectionsModel.setScope(root.connectorId, nextScope);
        }
        if (root.store && typeof root.store.commandDispatched === "function" && root.connectorId.length > 0) {
            root.store.commandDispatched("connector_set_tier", {
                connection_id: root.connectorId,
                tier: root.tierLabelToSlug(nextScope)
            });
        }
    }

    function _syncScopeFromModel() {
        if (!root.store || !root.store.connectionsModel
                || typeof root.store.connectionsModel.connectorById !== "function"
                || root.connectorId.length === 0)
            return;
        const c = root.store.connectionsModel.connectorById(root.connectorId);
        if (c) {
            root._modelKnown = true;
            root._modelConnected = Boolean(c.connected);
            root._modelReauthRequired = Boolean(c.reauthRequired);
            const stillPendingOAuth = Boolean(root.store && "pendingOAuthConnectorId" in root.store
                && String(root.store.pendingOAuthConnectorId ?? "") === root.connectorId
                && root.connectorId.length > 0);
            if (root._modelConnected) {
                root._disconnectedByUser = false;
                if (!stillPendingOAuth && !root._modelReauthRequired)
                    root._waitingForSignIn = false;
            }
            if (c.scopeLabel && String(c.scopeLabel).length > 0)
                root.currentScope = String(c.scopeLabel);
        }
    }

    Component.onCompleted: root._syncScopeFromModel()
    onConnectorIdChanged: {
        root._modelKnown = false;
        root._modelConnected = false;
        root._modelReauthRequired = false;
        root._disconnectedByUser = false;
        root._waitingForSignIn = false;
        root._syncScopeFromModel();
    }

    Connections {
        target: (root.store && root.store.connectionsModel) ? root.store.connectionsModel : null
        ignoreUnknownSignals: true

        function onScopeChanged(cid, label) {
            if (String(cid ?? "") === root.connectorId && String(label ?? "").length > 0) {
                root.currentScope = String(label);
                root._syncScopeFromModel();
            }
        }

        function onConnectionsUpdated() {
            root._syncScopeFromModel();
        }
    }

    Connections {
        target: root.store
        ignoreUnknownSignals: true

        function onRpcCompleted(op, reply) {
            if (String(op ?? "") === "connector_auth_start" && reply && (reply.ok === false || reply.ev === "error")) {
                root._waitingForSignIn = false;
            }
        }
    }

    implicitWidth: parent ? parent.width : 360
    implicitHeight: parent ? parent.height : 520

    ColumnLayout {
        anchors.fill: parent
        spacing: 18

        // Honest sign-in pending / disconnected status banner (never claims connected optimistically)
        Item {
            visible: root.isDisconnected || root.showWaitingForSignIn
            Layout.fillWidth: true
            implicitHeight: statusCol.implicitHeight + 18

            Rectangle {
                anchors.fill: parent
                radius: S.DS.rCard
                color: root.showWaitingForSignIn ? Qt.alpha(S.DS.attention, 0.14) : S.DS.washTray
            }

            ColumnLayout {
                id: statusCol
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 12 }
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    S.TGlyph {
                        text: root.showWaitingForSignIn ? "hourglass_top" : "link_off"
                        size: 16
                        ink: root.showWaitingForSignIn ? "attention" : "meta"
                    }

                    S.TText {
                        Layout.fillWidth: true
                        text: root._disconnectedByUser
                            ? "Disconnected"
                            : (root.showWaitingForSignIn ? "Waiting for sign-in…" : "Not connected")
                        textFormat: Text.PlainText
                        role: "row"
                        size: 14
                        wght: 560
                        ink: "main"
                        wrapMode: Text.WordWrap
                    }
                }

                S.TText {
                    Layout.fillWidth: true
                    text: root._disconnectedByUser
                        ? "Access has been ended for this account. Reconnect anytime below."
                        : (root.showWaitingForSignIn
                            ? (root.isConnected
                                ? "Finish signing in with your browser to grant the requested permission level."
                                : "Finish signing in with your browser. Permission controls unlock once access is confirmed.")
                            : "Connect this account first to choose its permission level.")
                    textFormat: Text.PlainText
                    role: "meta"
                    size: 13
                    wght: 430
                    ink: "sec"
                    wrapMode: Text.WordWrap
                    lineHeight: 1.45
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 8

            S.TText {
                Layout.fillWidth: true
                text: "Permission level"
                role: "meta"
                size: 13
                wght: 500
                ink: "meta"
            }

            S.TSegmented {
                visible: !root.wrapScopeTiers
                enabled: root.isConnected
                model: root.resolvedOptions
                currentIndex: root.selectedScopeIndex
                onActivated: index => root._selectScope(index)
            }

            Flow {
                visible: root.wrapScopeTiers
                Layout.fillWidth: true
                spacing: 6

                Repeater {
                    model: root.wrapScopeTiers ? root.resolvedOptions : []
                    delegate: S.TButton {
                        required property string modelData
                        required property int index
                        compact: true
                        enabled: root.isConnected
                        variant: root.selectedScopeIndex === index ? "primary" : "subtle"
                        text: modelData
                        onClicked: root._selectScope(index)
                    }
                }
            }

            RowLayout {
                visible: root.resolvedScopeError.length > 0
                Layout.fillWidth: true
                Layout.topMargin: 2
                spacing: 6

                S.TGlyph {
                    Layout.alignment: Qt.AlignTop
                    Layout.topMargin: 2
                    text: "warning"
                    size: 15
                    ink: "risk"
                }

                S.TText {
                    Layout.fillWidth: true
                    text: root.resolvedScopeError
                    textFormat: Text.PlainText
                    role: "meta"
                    size: 13
                    wght: 480
                    ink: "risk"
                    wrapMode: Text.WordWrap
                    lineHeight: 1.45
                }
            }

            RowLayout {
                visible: root.isReauthRequired && root.connectorId.length > 0 && !root.showWaitingForSignIn
                Layout.fillWidth: true
                Layout.topMargin: 4
                spacing: 8

                S.TButton {
                    variant: "primary"
                    icon: "lock_open"
                    text: "Sign in to grant access"
                    onClicked: root.requestGrantAccess()
                }

                Item { Layout.fillWidth: true }
            }
        }

        A2UIFacts {
            Layout.fillWidth: true
            compact: true
            alignValueRight: true
            facts: [
                {
                    label: "Permission",
                    value: root._disconnectedByUser
                        ? "Disconnected"
                        : (root.showWaitingForSignIn ? "Waiting for sign-in…" : root.currentScope)
                },
                { label: "Saved sign-ins", value: "Private on this computer" }
            ]
        }

        S.TText {
            visible: root.summaryNote.length > 0
            Layout.fillWidth: true
            text: root.summaryNote
            role: "row"
            size: 14
            wght: 430
            ink: "sec"
            wrapMode: Text.WordWrap
            lineHeight: 1.55
        }

        S.TText {
            visible: root.vaultNote.length > 0
            Layout.fillWidth: true
            text: root.vaultNote
            role: "meta"
            size: 13
            wght: 430
            ink: "meta"
            wrapMode: Text.WordWrap
            lineHeight: 1.5
        }

        Item { Layout.fillHeight: true }

        RowLayout {
            visible: root.isDisconnected && !root.isReauthRequired && root.connectorId.length > 0
            Layout.fillWidth: true
            spacing: 8

            S.TButton {
                variant: "primary"
                icon: root.showWaitingForSignIn ? "refresh" : "link"
                text: (root.showWaitingForSignIn || root.resolvedScopeError.length > 0) ? "Retry sign-in" : "Connect"
                onClicked: root.requestConnect()
            }

            Item { Layout.fillWidth: true }
        }

        RowLayout {
            visible: root.isConnected
            Layout.fillWidth: true
            spacing: 8

            S.THoldAction {
                text: "Disconnect"
                riskHint: "Ends account access"
                onConfirmed: {
                    root._disconnectedByUser = true;
                    root._modelConnected = false;
                    root._modelReauthRequired = false;
                    root.currentScope = "Disconnected";
                    if (root.store && typeof root.store._setPendingReauthTier === "function" && root.connectorId.length > 0)
                        root.store._setPendingReauthTier(root.connectorId, "");
                    root.disconnectConfirmed(root.connectorId);
                    if (root.store && root.store.connectionsModel
                            && typeof root.store.connectionsModel.setScope === "function"
                            && root.connectorId.length > 0) {
                        root.store.connectionsModel.setScope(root.connectorId, "Disconnected");
                    }
                    if (root.store && typeof root.store.commandDispatched === "function" && root.connectorId.length > 0) {
                        root.store.commandDispatched("connector_revoke", { connection_id: root.connectorId });
                    }
                }
            }

            Item { Layout.fillWidth: true }
        }
    }
}
