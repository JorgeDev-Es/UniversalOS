import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S

// Top-level Connections place: Native Tacit apps, Connected accounts, Installed custom apps.
// Virtualized ListViews (reuseItems: true), THoldAction for Remove, zero boxed grey list cards.
Item {
    id: root

    property var store: null
    property bool compactColumns: false
    property int connectedAccountsCount: 0
    property int activeNativeCount: 0

    readonly property var connModel: root.store ? root.store.connectionsModel : null
    readonly property int nativeCount: (connModel && connModel.nativeApps) ? connModel.nativeApps.count : 0
    readonly property int accountsCount: (connModel && connModel.accounts) ? connModel.accounts.count : 0
    readonly property int appsCount: (connModel && connModel.installedApps) ? connModel.installedApps.count : 0
    readonly property bool allEmpty: root.nativeCount === 0 && root.accountsCount === 0 && root.appsCount === 0
    readonly property int hPad: compactColumns ? 18 : 28

    implicitWidth: parent ? parent.width : 720
    implicitHeight: parent ? parent.height : 600

    function _isPendingLabel(scope) {
        const low = String(scope ?? "").trim().toLowerCase();
        return low === "waiting for sign-in…" || low === "waiting for sign-in..." || low === "connecting…" || low === "connecting...";
    }

    function _isReauthLabel(scope) {
        const low = String(scope ?? "").trim().toLowerCase();
        return low === "reauth_required" || low === "sign in to grant access" || low === "sign in again" || low === "expired";
    }

    function _recomputeConnectedCount() {
        let count = 0;
        let activeNat = 0;
        const cm = root.store ? root.store.connectionsModel : null;
        const m = (cm && cm.accounts) ? cm.accounts : null;
        if (m && typeof m.count === "number") {
            for (let i = 0; i < m.count; i++) {
                const row = m.get(i);
                if (!row) continue;
                const scope = String(row.scopeLabel ?? row.scope_label ?? "");
                const pending = Boolean(row.authPending) || root._isPendingLabel(scope);
                const reauth = Boolean(row.reauthRequired) || root._isReauthLabel(scope);
                const isConn = !pending && !reauth && (row.connected !== undefined
                    ? Boolean(row.connected)
                    : (scope.length > 0 && scope !== "Disconnected" && scope !== "Not connected" && scope !== "Connect" && scope !== "Not running"));
                if (isConn)
                    count++;
            }
        }
        const nat = (cm && cm.nativeApps) ? cm.nativeApps : null;
        if (nat && typeof nat.count === "number") {
            for (let i = 0; i < nat.count; i++) {
                const row = nat.get(i);
                if (row && row.connected === true)
                    activeNat++;
            }
        }
        root.connectedAccountsCount = count;
        root.activeNativeCount = activeNat;
    }

    Component.onCompleted: _recomputeConnectedCount()
    onStoreChanged: _recomputeConnectedCount()
    onConnModelChanged: _recomputeConnectedCount()

    Connections {
        target: root.connModel
        ignoreUnknownSignals: true
        function onConnectionsUpdated() { root._recomputeConnectedCount(); }
        function onScopeChanged() { root._recomputeConnectedCount(); }
    }

    Connections {
        target: (root.connModel && root.connModel.accounts) ? root.connModel.accounts : null
        ignoreUnknownSignals: true
        function onCountChanged() { root._recomputeConnectedCount(); }
        function onDataChanged() { root._recomputeConnectedCount(); }
        function onModelReset() { root._recomputeConnectedCount(); }
        function onRowsInserted() { root._recomputeConnectedCount(); }
        function onRowsRemoved() { root._recomputeConnectedCount(); }
    }

    Connections {
        target: (root.connModel && root.connModel.nativeApps) ? root.connModel.nativeApps : null
        ignoreUnknownSignals: true
        function onCountChanged() { root._recomputeConnectedCount(); }
        function onDataChanged() { root._recomputeConnectedCount(); }
        function onModelReset() { root._recomputeConnectedCount(); }
        function onRowsInserted() { root._recomputeConnectedCount(); }
        function onRowsRemoved() { root._recomputeConnectedCount(); }
    }

    function openAccountScope(cid, layer, name, sub, scopeLabel, note) {
        if (root.store && typeof root.store.openStage === "function") {
            let tiers = [];
            if (typeof root.store.permissionTiersFor === "function") {
                const t = root.store.permissionTiersFor(cid);
                if (Array.isArray(t) && t.length > 0)
                    tiers = t;
            }
            root.store.openStage("connection_scope", name, sub, {
                connectorId: cid,
                connectorLayer: layer || "",
                accountName: name,
                accountSubtitle: sub,
                currentScope: scopeLabel || "Read only",
                permissionTiers: tiers,
                summaryNote: note || ""
            });
        }
    }

    function connectAccount(cid, layer, name, sub, note) {
        if (cid.length === 0)
            return;
        const pendingTier = (root.store && typeof root.store.pendingReauthTierFor === "function")
            ? String(root.store.pendingReauthTierFor(cid) ?? "").trim()
            : "";
        const curConn = (root.connModel && typeof root.connModel.connectorById === "function")
            ? root.connModel.connectorById(cid)
            : null;
        // Honest state: never fabricate a connected scope before OAuth completes.
        if (name && String(name).length > 0) {
            root.openAccountScope(
                cid,
                layer || "",
                String(name),
                sub || "Not connected",
                (curConn && curConn.connected && curConn.scopeLabel) ? String(curConn.scopeLabel) : "Not connected",
                note || "Finish signing in to grant access."
            );
        }
        if (root.store && typeof root.store.commandDispatched === "function") {
            root.store.commandDispatched("connector_auth_start", {
                connection_id: cid,
                tier: pendingTier.length > 0 ? pendingTier : "read_only"
            });
        }
    }

    function openInstalledApp(cid, name, sub) {
        if (!root.store || typeof root.store.openStage !== "function" || cid.length === 0)
            return;
        root.store.openStage("interactive_app", name || "App", sub || "Installed app", {
            appId: cid,
            installed: true,
            installedUuid: cid
        });
        if (typeof root.store.commandDispatched === "function")
            root.store.commandDispatched("app_open", { uuid: cid });
    }

    function removeApp(cid) {
        if (root.connModel && typeof root.connModel.removeInstalledApp === "function" && cid.length > 0) {
            root.connModel.removeInstalledApp(cid);
        }
        if (root.store && typeof root.store.commandDispatched === "function" && cid.length > 0) {
            root.store.commandDispatched("app_uninstall", { uuid: cid });
        }
    }

    readonly property string errorBannerText: {
        if (!root.store) return "";
        const appErr = String(root.store.appInstallError ?? "").trim();
        if (appErr.length > 0) return appErr;
        const scopeErr = String(root.store.lastScopeError ?? "").trim();
        if (scopeErr.length > 0) return scopeErr;
        return "";
    }

    Flickable {
        id: connFlick
        anchors.fill: parent
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        contentWidth: width
        contentHeight: contentCol.implicitHeight + 40
        ScrollBar.vertical: StyledScrollBar {}

        ColumnLayout {
            id: contentCol
            width: Math.min(780, Math.max(240, connFlick.width - 8))
            x: Math.max(4, Math.round((connFlick.width - width) * 0.5))
            y: root.compactColumns ? 16 : 24
            spacing: 24

            // Always-reachable top action row (Refresh, Open Settings, Browse Apps)
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 12
                Layout.rightMargin: 12
                spacing: 8

                S.TText {
                    Layout.fillWidth: true
                    text: root.allEmpty
                        ? "Apps and accounts"
                        : (root.activeNativeCount + " built-in · " + root.connectedAccountsCount + " connected" + (root.appsCount > 0 ? (" · " + root.appsCount + " custom") : ""))
                    textFormat: Text.PlainText
                    role: "meta"
                    size: 13
                    wght: 460
                    ink: "meta"
                    tabular: true
                    elide: Text.ElideRight
                }

                S.TButton {
                    variant: "word"
                    compact: true
                    icon: "refresh"
                    text: "Refresh"
                    onClicked: {
                        if (root.store && typeof root.store.hydrateFromDaemons === "function")
                            root.store.hydrateFromDaemons();
                        else if (root.store && typeof root.store.commandDispatched === "function")
                            root.store.commandDispatched("connector_list", {});
                    }
                }

                S.TButton {
                    variant: "subtle"
                    compact: true
                    icon: "storefront"
                    text: "Browse Apps"
                    onClicked: Quickshell.execDetached([Directories.tacitBin + "/store-open"])
                }

                S.TButton {
                    variant: "elevated"
                    compact: true
                    icon: "settings"
                    text: "Open Settings"
                    onClicked: {
                        if (root.store && root.store.accountsModel && typeof root.store.accountsModel.openSettings === "function")
                            root.store.accountsModel.openSettings();
                        else
                            Quickshell.execDetached([FileUtils.trimFileProtocol(Quickshell.shellPath("scripts/settings/open.sh")), "accounts"]);
                    }
                }
            }

            // Calm inline error banner for app uninstall / install / connection scope failures
            Rectangle {
                visible: root.errorBannerText.length > 0
                Layout.fillWidth: true
                Layout.leftMargin: 12
                Layout.rightMargin: 12
                Layout.preferredHeight: visible ? (connErrRow.implicitHeight + 14) : 0
                radius: S.DS.rThumb
                color: Qt.alpha(S.DS.attention, 0.12)

                RowLayout {
                    id: connErrRow
                    anchors {
                        left: parent.left
                        right: parent.right
                        verticalCenter: parent.verticalCenter
                        leftMargin: 12
                        rightMargin: 8
                    }
                    spacing: 8

                    S.TGlyph { text: "info"; size: 15; ink: "attention" }

                    S.TText {
                        Layout.fillWidth: true
                        text: root.errorBannerText
                        textFormat: Text.PlainText
                        role: "meta"
                        size: 13
                        wght: 450
                        ink: "main"
                        wrapMode: Text.WordWrap
                    }

                    S.TButton {
                        variant: "word"
                        compact: true
                        text: "Dismiss"
                        onClicked: {
                            if (root.store) {
                                root.store.appInstallError = "";
                                root.store.lastScopeError = "";
                            }
                        }
                    }
                }
            }

            ColumnLayout {
                visible: root.nativeCount > 0
                Layout.fillWidth: true
                spacing: 4

                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    spacing: 12

                    S.TText {
                        Layout.fillWidth: true
                        text: "Built-in apps"
                        role: "meta"
                        size: 13
                        wght: 560
                        ink: "meta"
                    }

                    S.TText {
                        text: root.activeNativeCount + " active"
                        role: "meta"
                        size: 13
                        wght: 460
                        ink: "meta"
                        tabular: true
                    }
                }

                ListView {
                    id: nativeList
                    Layout.fillWidth: true
                    Layout.preferredHeight: contentHeight
                    implicitHeight: contentHeight
                    interactive: false
                    reuseItems: true
                    cacheBuffer: 320
                    boundsBehavior: Flickable.StopAtBounds
                    spacing: 2
                    model: (root.nativeCount > 0 && root.connModel) ? root.connModel.nativeApps : null

                    delegate: Item {
                        id: natDel

                        readonly property string cid: String(model.connectorId ?? model.connector_id ?? model.id ?? "")
                        readonly property string rowIcon: String(model.icon ?? "apps")
                        readonly property string rowName: String(model.name ?? model.title ?? "")
                        readonly property string rowSub: String(model.subtitle ?? model.beside ?? "")
                        readonly property string rowScope: String(model.scopeLabel ?? model.scope_label ?? "Active")

                        width: ListView.view ? ListView.view.width : contentCol.width
                        implicitHeight: natRow.implicitHeight
                        height: implicitHeight

                        S.TEntityRow {
                            id: natRow
                            anchors.left: parent.left
                            anchors.right: parent.right
                            entityId: natDel.cid
                            icon: natDel.rowIcon
                            title: natDel.rowName
                            beside: natDel.rowSub
                            trailingText: natDel.rowScope
                            compactColumns: root.compactColumns
                            interactive: false
                        }
                    }
                }
            }

            ColumnLayout {
                visible: root.accountsCount > 0
                Layout.fillWidth: true
                spacing: 4

                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    spacing: 12

                    S.TText {
                        Layout.fillWidth: true
                        text: "Connected accounts"
                        role: "meta"
                        size: 13
                        wght: 560
                        ink: "meta"
                    }

                    S.TText {
                        text: root.connectedAccountsCount + " connected"
                        role: "meta"
                        size: 13
                        wght: 460
                        ink: "meta"
                        tabular: true
                    }
                }

                ListView {
                    id: accountList
                    Layout.fillWidth: true
                    Layout.preferredHeight: contentHeight
                    implicitHeight: contentHeight
                    interactive: false
                    reuseItems: true
                    cacheBuffer: 320
                    boundsBehavior: Flickable.StopAtBounds
                    spacing: 2
                    model: (root.accountsCount > 0 && root.connModel) ? root.connModel.accounts : null

                    delegate: Item {
                        id: accDel

                        readonly property string cid: String(model.connectorId ?? model.connector_id ?? model.id ?? "")
                        readonly property string rowLayer: String(model.layer ?? "")
                        readonly property string rowIcon: String(model.icon ?? "cable")
                        readonly property string rowName: String(model.name ?? model.title ?? "")
                        readonly property string rowSub: String(model.subtitle ?? model.beside ?? "")
                        readonly property string rowScope: String(model.scopeLabel ?? model.scope_label ?? "")
                        readonly property bool isAuthPending: Boolean(model.authPending ?? root._isPendingLabel(rowScope))
                        readonly property string pendingReauthTier: (root.store && "pendingReauthTierById" in root.store && root.store.pendingReauthTierById)
                            ? String(root.store.pendingReauthTierById[cid] ?? "").trim()
                            : ""
                        readonly property bool isReauth: Boolean(model.reauthRequired ?? root._isReauthLabel(rowScope)) || pendingReauthTier.length > 0
                        readonly property bool isConnected: !isAuthPending && !Boolean(model.reauthRequired ?? root._isReauthLabel(rowScope)) && (model.connected !== undefined
                            ? Boolean(model.connected)
                            : (rowScope.length > 0 && rowScope !== "Disconnected" && rowScope !== "Not connected" && rowScope !== "Connect" && rowScope !== "Not running"))
                        readonly property string rowNote: String(model.note ?? "")

                        width: ListView.view ? ListView.view.width : contentCol.width
                        implicitHeight: accRow.implicitHeight
                        height: implicitHeight

                        S.TEntityRow {
                            id: accRow
                            anchors.left: parent.left
                            anchors.right: parent.right
                            entityId: accDel.cid
                            icon: accDel.rowIcon
                            title: accDel.rowName
                            beside: accDel.pendingReauthTier.length > 0
                                ? "Additional access needs sign-in"
                                : accDel.isReauth
                                    ? "Access expired — sign in again"
                                    : accDel.isAuthPending
                                        ? "Waiting for sign-in…"
                                        : (accDel.isConnected ? accDel.rowSub : "Not connected")
                            trailingText: accDel.isConnected ? accDel.rowScope : (accDel.isAuthPending ? "Waiting…" : "")
                            riskTone: accDel.isReauth
                            compactColumns: root.compactColumns
                            onActivated: {
                                if (accDel.isConnected) {
                                    root.openAccountScope(accDel.cid, accDel.rowLayer, accDel.rowName, accDel.rowSub, accDel.rowScope, accDel.rowNote);
                                } else {
                                    root.connectAccount(accDel.cid, accDel.rowLayer, accDel.rowName, accDel.rowSub, accDel.rowNote);
                                }
                            }

                            S.TButton {
                                visible: (!accDel.isConnected || accDel.isReauth) && !accDel.isAuthPending
                                variant: accDel.isReauth ? "primary" : "elevated"
                                compact: true
                                text: accDel.isReauth ? "Sign in to grant access" : "Connect"
                                onClicked: root.connectAccount(accDel.cid, accDel.rowLayer, accDel.rowName, accDel.rowSub, accDel.rowNote)
                            }
                        }
                    }
                }
            }

            ColumnLayout {
                visible: root.allEmpty
                Layout.fillWidth: true
                Layout.topMargin: 48
                spacing: 16

                S.TEmptyState {
                    Layout.fillWidth: true
                    icon: "cable"
                    title: "No connections yet"
                    message: "Connect apps, accounts, or tools using Open Settings or Browse Apps above."
                }
            }

            ColumnLayout {
                visible: !root.allEmpty
                Layout.fillWidth: true
                spacing: 4

                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    spacing: 12

                    S.TText {
                        Layout.fillWidth: true
                        text: "Custom apps"
                        role: "meta"
                        size: 13
                        wght: 560
                        ink: "meta"
                    }

                    S.TText {
                        text: String(root.appsCount)
                        role: "meta"
                        size: 13
                        wght: 460
                        ink: "meta"
                        tabular: true
                    }
                }

                ListView {
                    id: appList
                    Layout.fillWidth: true
                    Layout.preferredHeight: contentHeight
                    implicitHeight: contentHeight
                    interactive: false
                    reuseItems: true
                    cacheBuffer: 320
                    boundsBehavior: Flickable.StopAtBounds
                    spacing: 2
                    model: (root.appsCount > 0 && root.connModel) ? root.connModel.installedApps : null

                    delegate: Item {
                        id: appDel

                        readonly property string cid: String(model.connectorId ?? model.connector_id ?? model.id ?? "")
                        readonly property string rowIcon: String(model.icon ?? "calculate")
                        readonly property string rowName: String(model.name ?? model.title ?? "")
                        readonly property string rowSub: String(model.subtitle ?? model.beside ?? "Offline · No network")

                        width: ListView.view ? ListView.view.width : contentCol.width
                        implicitHeight: appRow.implicitHeight
                        height: implicitHeight

                        S.TEntityRow {
                            id: appRow
                            anchors.left: parent.left
                            anchors.right: parent.right
                            entityId: appDel.cid
                            icon: appDel.rowIcon
                            title: appDel.rowName
                            beside: appDel.rowSub
                            compactColumns: root.compactColumns
                            onActivated: root.openInstalledApp(appDel.cid, appDel.rowName, appDel.rowSub)

                            S.THoldAction {
                                compact: true
                                text: "Remove"
                                tooltip: "Hold to uninstall app"
                                onConfirmed: root.removeApp(appDel.cid)
                            }
                        }
                    }
                }

                S.TText {
                    visible: root.appsCount === 0
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    text: "No custom apps installed yet."
                    role: "meta"
                    size: 13
                    wght: 440
                    ink: "meta"
                }
            }
        }
    }

    // Zero-VRAM top & bottom 20px scroll-edge gradient strips (solid mode only)
    Rectangle {
        visible: S.DS.glassMode === "solid" && connFlick.contentY > 2
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 20
        z: 4
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.alpha(S.DS.baseWarm, 0.96) }
            GradientStop { position: 1.0; color: "transparent" }
        }
    }

    Rectangle {
        visible: S.DS.glassMode === "solid" && (connFlick.contentHeight - connFlick.contentY - connFlick.height) > 2
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: 20
        z: 4
        gradient: Gradient {
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 1.0; color: Qt.alpha(S.DS.baseWarm, 0.96) }
        }
    }
}
