import QtQuick
import QtQuick.Layouts
import qs.modules.stratum as S
import "../a2ui"

// Inline browser task progress block: StepTrack + plain status prose + TOriginLeaseBar + Show page action.
// Zero QtWebEngine, zero technical jargon.
Item {
    id: root

    property var store: null
    property var blockData: ({})
    property bool compactColumns: false

    property string title: ""
    property string meta: ""
    property var steps: null
    property string statusProse: ""
    property string allowedOrigin: ""
    property string pagePath: ""
    property string leaseState: "active"     // "active" | "your_turn" | "crashed" | "revoked"
    property bool vaultMatchAvailable: false
    property bool vaultFilled: false
    property bool crossChannelLocked: true
    property bool stageOpen: false
    property var liveLease: null

    signal showPageRequested()
    signal fillVaultRequested()
    signal handBackRequested()
    signal takeOverRequested()
    signal reloadRequested()
    signal revokeLeaseConfirmed()

    function parseVal(raw, fallback) {
        if (typeof raw === "string" && raw.length > 0) {
            try { return JSON.parse(raw); } catch (e) { return fallback; }
        }
        return (raw !== null && raw !== undefined) ? raw : fallback;
    }

    readonly property var d: (root.blockData && typeof root.blockData === "object") ? root.blockData : ({})
    readonly property var _lease: {
        const ll = (root.liveLease && typeof root.liveLease === "object") ? root.liveLease : null;
        if (!ll) return null;
        const dLid = String(d.leaseId ?? d.lease_id ?? "");
        const llLid = String(ll.leaseId ?? ll.lease_id ?? "");
        if (dLid.length > 0 && llLid.length > 0 && dLid !== llLid)
            return null;
        return ll;
    }
    readonly property string resolvedTitle: root.title.length > 0 ? root.title : String(d.title ?? "")
    readonly property string resolvedMeta: root.meta.length > 0 ? root.meta : String(d.meta ?? "")
    readonly property var resolvedSteps: root.parseVal(root.steps !== null ? root.steps : (d.steps ?? []), [])
    readonly property string resolvedOrigin: (_lease && String(_lease.allowedOrigin ?? "").length > 0)
        ? String(_lease.allowedOrigin)
        : (root.allowedOrigin.length > 0 ? root.allowedOrigin : String(d.allowedOrigin ?? d.allowed_origin ?? ""))
    readonly property string resolvedPath: (_lease && String(_lease.pagePath ?? "").length > 0)
        ? String(_lease.pagePath)
        : (root.pagePath.length > 0 ? root.pagePath : String(d.pagePath ?? d.display_url ?? ""))
    readonly property string resolvedState: (_lease && String(_lease.state ?? "").length > 0)
        ? String(_lease.state)
        : (root.leaseState !== "active" ? root.leaseState : String(d.leaseState ?? d.state ?? "active"))
    readonly property bool resolvedVaultAvail: _lease
        ? Boolean(_lease.vaultMatchAvailable)
        : (root.vaultMatchAvailable || Boolean(d.vaultMatchAvailable ?? d.vault_match_available ?? false))
    readonly property bool resolvedVaultFilled: _lease
        ? Boolean(_lease.vaultFilled)
        : (root.vaultFilled || Boolean(d.vaultFilled ?? d.vault_filled ?? false))
    readonly property bool resolvedCrossLocked: (_lease && _lease.crossChannelLocked !== undefined)
        ? Boolean(_lease.crossChannelLocked)
        : (d.crossChannelLocked !== undefined ? Boolean(d.crossChannelLocked) : root.crossChannelLocked)

    readonly property string resolvedProse: {
        if (root.statusProse.length > 0) return root.statusProse;
        if (d.statusProse || d.prose) return String(d.statusProse ?? d.prose);
        if (root.resolvedState === "your_turn") {
            return "Paused for your turn. Assistant cannot see this page, saved passwords, or sign-in codes while you finish.";
        }
        if (root.resolvedState === "crashed") {
            return "This page stopped responding. Nothing else was affected.";
        }
        if (root.resolvedState === "revoked") {
            return "Site access ended. The page is closed.";
        }
        return "";
    }

    implicitWidth: parent ? parent.width : 640
    implicitHeight: col.implicitHeight

    ColumnLayout {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 14

        A2UIStepTrack {
            visible: Array.isArray(root.resolvedSteps) && root.resolvedSteps.length > 0
            Layout.fillWidth: true
            title: root.resolvedTitle
            meta: root.resolvedMeta
            steps: root.resolvedSteps
        }

        S.TText {
            visible: root.resolvedProse.length > 0
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            text: root.resolvedProse
            role: "row"
            size: 15
            wght: 430
            ink: root.resolvedState === "crashed" ? "risk" : "sec"
            wrapMode: Text.WordWrap
            lineHeight: 1.55
        }

        S.TOriginLeaseBar {
            visible: root.resolvedOrigin.length > 0
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            allowedOrigin: root.resolvedOrigin
            pagePath: root.resolvedPath
            state: root.resolvedState
            vaultMatchAvailable: root.resolvedVaultAvail
            vaultFilled: root.resolvedVaultFilled
            crossChannelLocked: root.resolvedCrossLocked
            onFillVaultRequested: root.fillVaultRequested()
            onHandBackRequested: root.handBackRequested()
            onReloadRequested: root.reloadRequested()
            onRevokeLeaseConfirmed: root.revokeLeaseConfirmed()
        }

        A2UIFacts {
            visible: root.resolvedOrigin.length > 0
            Layout.fillWidth: true
            title: "Site scope"
            facts: [
                { label: "Allowed site", value: root.resolvedOrigin + " only" },
                { label: "Other tabs and mail", value: root.resolvedCrossLocked ? "Blocked while active" : "Allowed" }
            ]
        }

        RowLayout {
            visible: root.resolvedOrigin.length > 0 && root.resolvedState !== "revoked"
                && (!root.stageOpen || root.resolvedState === "active" || root.resolvedState === "your_turn")
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            spacing: 8

            S.TButton {
                visible: !root.stageOpen
                variant: "primary"
                text: "Show page"
                onClicked: {
                    root.showPageRequested();
                    if (root.store && typeof root.store.openStage === "function") {
                        root.store.openStage("browser",
                            root.resolvedState === "your_turn" ? "Your turn" : "Live page",
                            root.resolvedOrigin,
                            {
                                leaseId: root._lease ? String(root._lease.leaseId ?? "") : String(d.leaseId ?? d.lease_id ?? ""),
                                tabId: root._lease ? String(root._lease.tabId ?? "") : String(d.tabId ?? d.tab_id ?? ""),
                                allowedOrigin: root.resolvedOrigin,
                                pagePath: root.resolvedPath,
                                state: root.resolvedState,
                                vaultMatchAvailable: root.resolvedVaultAvail,
                                vaultFilled: root.resolvedVaultFilled,
                                crossChannelLocked: root.resolvedCrossLocked,
                                yourTurnEdge: root.resolvedState === "your_turn"
                            });
                    }
                }
            }

            S.TButton {
                visible: root.resolvedState === "active"
                variant: "elevated"
                text: "Take over"
                onClicked: {
                    root.takeOverRequested();
                    if (root.store && typeof root.store.takeOverWeb === "function") {
                        const lid = root._lease ? String(root._lease.leaseId ?? "") : String(d.leaseId ?? d.lease_id ?? "");
                        const tid = root._lease ? String(root._lease.tabId ?? "") : String(d.tabId ?? d.tab_id ?? "");
                        root.store.takeOverWeb(lid, tid);
                    }
                }
            }

            S.TButton {
                visible: root.resolvedState === "your_turn"
                variant: "elevated"
                text: "Hand back"
                onClicked: root.handBackRequested()
            }

            Item { Layout.fillWidth: true }
        }
    }
}
