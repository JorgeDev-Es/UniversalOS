import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.modules.stratum as S
import "../a2ui"
import "../state"

// Lazy-loaded docked panel hosting an interactive native declarative app (A2UIListView or standalone SliderCalc)
// with isolated spec hydration, Install / Open app + hold-to-Remove, and Export sheet controls.
Item {
    id: root

    property var store: null
    property var a2uiModel: null
    property var a2uiSpec: null
    property var savedState: null
    property var manifest: null
    property string appId: ""
    property bool installed: false
    property string installedUuid: ""
    property bool openedAsInstalledApp: false
    property string appUrl: ""
    property bool installPending: false
    property bool _exportPending: false
    property bool _hydratingLocalSpec: false
    property bool _savingInstalledState: false
    property double _lastUserInteractionMs: 0
    property string _lastSavedStateJson: ""
    property string statusMessage: ""
    property bool statusIsError: false
    property bool showFooterActions: true

    // Optional direct calculator props when opened without pre-populated a2uiModel nodes
    property var sliders: []
    property var formula: null
    property string totalLabel: "Estimated total"
    property string unit: "SEK"

    signal installAppRequested(string appId)
    signal removeAppRequested(string appId)
    signal exportSheetRequested(string appId)
    signal actionTriggered(string nodeId, string actionId, var payload)
    signal entityActivated(string nodeId, string entityId, var objectHandle)

    A2UIModel { id: localA2uiModel }

    readonly property var _explicitSpec: {
        if (root.a2uiSpec && typeof root.a2uiSpec === "object")
            return root.a2uiSpec;
        if (root.manifest && typeof root.manifest === "object") {
            if (root.manifest.spec && typeof root.manifest.spec === "object")
                return root.manifest.spec;
            if (root.manifest.a2ui_spec && typeof root.manifest.a2ui_spec === "object")
                return root.manifest.a2ui_spec;
            if (Array.isArray(root.manifest.nodes) || Array.isArray(root.manifest.ops))
                return root.manifest;
        }
        return null;
    }

    readonly property var resolvedModel: {
        if (root.a2uiModel)
            return root.a2uiModel;
        if (root._explicitSpec !== null)
            return localA2uiModel;
        if (root.store) {
            if (root.appId.length > 0 && root.store._a2uiModelsById && root.store._a2uiModelsById[root.appId]) {
                const byId = root.store._a2uiModelsById[root.appId];
                if (byId && byId.nodes && byId.nodes.count > 0)
                    return byId;
            }
            if (root.store.a2uiModel) {
                const storeAid = String(root.store.a2uiModel.artifactId ?? "");
                if (root.appId.length === 0 || storeAid.length === 0 || storeAid === root.appId)
                    return root.store.a2uiModel;
            }
        }
        return null;
    }

    readonly property string resolvedAppId: root.appId.length > 0
        ? root.appId
        : (root.resolvedModel && root.resolvedModel.artifactId ? String(root.resolvedModel.artifactId) : "")
    readonly property string resolvedAppTitle: {
        if (root.manifest && root.manifest.name && String(root.manifest.name).length > 0)
            return String(root.manifest.name);
        if (root._explicitSpec && root._explicitSpec.title && String(root._explicitSpec.title).length > 0)
            return String(root._explicitSpec.title);
        if (root.totalLabel.length > 0 && root.totalLabel !== "Estimated total")
            return root.totalLabel;
        return "Custom App";
    }
    readonly property bool hasNodes: Boolean(root.resolvedModel && root.resolvedModel.nodes && root.resolvedModel.nodes.count > 0)
    readonly property bool hasDirectCalc: (Array.isArray(root.sliders) && root.sliders.length > 0)
        || (root.formula !== null && root.formula !== undefined)
    readonly property real workspaceMaxW: Math.min(root.width, 1280)

    implicitWidth: parent ? parent.width : 680
    implicitHeight: parent ? parent.height : 560

    function _hydrateLocalSpec() {
        root._hydratingLocalSpec = true;
        try {
            const spec = root._explicitSpec;
            if (!spec || typeof spec !== "object") {
                localA2uiModel.clear();
                return;
            }
            let ops = [];
            if (Array.isArray(spec.ops) && spec.ops.length > 0) {
                ops = spec.ops;
            } else if (Array.isArray(spec.nodes) && spec.nodes.length > 0) {
                for (let i = 0; i < spec.nodes.length; i++) {
                    const n = spec.nodes[i];
                    if (!n || typeof n !== "object")
                        continue;
                    const nid = String(n.node_id ?? n.nodeId ?? n.id ?? ("node_" + i));
                    ops.push({ op: "Insert", node_id: nid, node: n });
                }
            }
            const artId = String(root.appId || spec.artifact_id || spec.artifactId || (root.manifest && root.manifest.uuid) || "");
            const stateObj = (root.savedState && typeof root.savedState === "object")
                ? root.savedState
                : ((spec.state && typeof spec.state === "object") ? spec.state : null);

            localA2uiModel.applyPatch({
                artifact_id: artId,
                full_reset: true,
                reset_local_state: true,
                ops: ops,
                state: stateObj
            });

            // Also restore per-node localState map entries (e.g. savedState[nodeId][key] = val)
            if (stateObj) {
                for (const nid in stateObj) {
                    if (!Object.prototype.hasOwnProperty.call(stateObj, nid))
                        continue;
                    const entry = stateObj[nid];
                    if (!entry || typeof entry !== "object")
                        continue;
                    for (const k in entry) {
                        if (!Object.prototype.hasOwnProperty.call(entry, k))
                            continue;
                        if (k === "sliders" || k === "outputs")
                            continue;
                        localA2uiModel.setLocal(nid, k, entry[k]);
                    }
                }
            }
        } finally {
            root._hydratingLocalSpec = false;
        }
    }

    function _markLocalInteraction() {
        root._lastUserInteractionMs = Date.now();
    }

    function _collectPersistableState() {
        const out = {};
        if (root.savedState && typeof root.savedState === "object") {
            for (const k in root.savedState) {
                if (Object.prototype.hasOwnProperty.call(root.savedState, k))
                    out[k] = root.savedState[k];
            }
        }
        const m = root.resolvedModel;
        if (m && m.localState && typeof m.localState === "object") {
            for (const nid in m.localState) {
                if (!Object.prototype.hasOwnProperty.call(m.localState, nid))
                    continue;
                const entry = m.localState[nid];
                if (entry && typeof entry === "object")
                    out[nid] = Object.assign({}, out[nid] || {}, entry);
            }
        }
        if (!root.hasNodes && root.hasDirectCalc && typeof fallbackCalc.currentValues === "function") {
            const fbVals = fallbackCalc.currentValues();
            const fbKey = String(fallbackCalc.nodeId || root.appId || "stage_calc");
            const merged = Object.assign({}, out[fbKey] || {}, { sliders: fbVals });
            for (const sk in fbVals) {
                if (Object.prototype.hasOwnProperty.call(fbVals, sk))
                    merged["sliders." + sk] = fbVals[sk];
            }
            out[fbKey] = merged;
        }
        return out;
    }

    function _collectLiveValues() {
        const vals = {};
        if (!root.hasNodes && root.hasDirectCalc && typeof fallbackCalc.currentValues === "function") {
            const fb = fallbackCalc.currentValues();
            for (const k in fb) {
                if (Object.prototype.hasOwnProperty.call(fb, k))
                    vals[k] = fb[k];
            }
            return vals;
        }
        const m = root.resolvedModel;
        if (m && m.localState && typeof m.localState === "object") {
            for (const nid in m.localState) {
                if (!Object.prototype.hasOwnProperty.call(m.localState, nid))
                    continue;
                const entry = m.localState[nid];
                if (!entry || typeof entry !== "object")
                    continue;
                if (entry.state && typeof entry.state === "object" && entry.state.sliders && typeof entry.state.sliders === "object") {
                    for (const sk in entry.state.sliders) {
                        if (Object.prototype.hasOwnProperty.call(entry.state.sliders, sk))
                            vals[sk] = entry.state.sliders[sk];
                    }
                }
                for (const k in entry) {
                    if (!Object.prototype.hasOwnProperty.call(entry, k))
                        continue;
                    if (k.indexOf("sliders.") === 0)
                        vals[k.slice(8)] = entry[k];
                    else if (k.indexOf("slider_") === 0)
                        vals[k.slice(7)] = entry[k];
                    else if (k === "selected" || k === "selected_ids" || k === "checked" || k === "chosen_row_id")
                        vals[nid + "." + k] = entry[k];
                }
            }
        }
        return vals;
    }

    function _serializeCurrentNodes() {
        const m = root.resolvedModel;
        const out = [];
        if (m && m.nodes && m.nodes.count > 0) {
            for (let i = 0; i < m.nodes.count; i++) {
                const row = m.nodes.get(i);
                if (!row) continue;
                const nid = String(row.nodeId ?? row.node_id ?? row.id ?? ("node_" + i));
                let nodeObj = (typeof m.nodeData === "function") ? m.nodeData(nid) : null;
                if (!nodeObj && row.payloadJson) {
                    try { nodeObj = JSON.parse(row.payloadJson); } catch (e) { nodeObj = ({}); }
                }
                if (!nodeObj && row.propsJson) {
                    try { nodeObj = JSON.parse(row.propsJson); } catch (e) { nodeObj = ({}); }
                }
                const copy = Object.assign({}, (nodeObj && typeof nodeObj === "object") ? nodeObj : ({}));
                copy.nodeId = nid;
                copy.node_id = nid;
                copy.nodeType = String(row.nodeType ?? row.type ?? copy.nodeType ?? copy.type ?? "");
                if (!copy.type && copy.nodeType) copy.type = copy.nodeType;
                if (!copy.title && row.title) copy.title = String(row.title);
                out.push(copy);
            }
        }
        return out;
    }

    function _scheduleInstalledAppStateSave() {
        if (root._hydratingLocalSpec)
            return;
        const uuidVal = root._resolvedUuid(root.resolvedAppId);
        if (uuidVal.length === 0 || (!root.installed && !root.openedAsInstalledApp))
            return;
        appStateSaveTimer.restart();
    }

    function _flushInstalledAppState() {
        const uuidVal = root._resolvedUuid(root.resolvedAppId);
        if (uuidVal.length === 0 || (!root.installed && !root.openedAsInstalledApp))
            return;
        if (!root.store || typeof root.store.saveInstalledAppState !== "function")
            return;
        const stateObj = root._collectPersistableState();
        try { root._lastSavedStateJson = JSON.stringify(stateObj); } catch (e) { root._lastSavedStateJson = ""; }
        root._savingInstalledState = true;
        try {
            root.store.saveInstalledAppState(uuidVal, stateObj);
        } finally {
            root._savingInstalledState = false;
        }
    }

    Timer {
        id: appStateSaveTimer
        interval: 350
        repeat: false
        onTriggered: root._flushInstalledAppState()
    }

    Connections {
        target: root.resolvedModel
        ignoreUnknownSignals: true

        function onLocalStateUpdated(nid, key) {
            if (!root._hydratingLocalSpec)
                root._markLocalInteraction();
            root._scheduleInstalledAppStateSave();
        }
    }

    function _fallbackSpecObj() {
        if (root._explicitSpec)
            return root._explicitSpec;
        return {
            title: root.resolvedAppTitle,
            sliders: root.sliders,
            formula: root.formula,
            totalLabel: root.totalLabel,
            unit: root.unit
        };
    }

    function _syncInstalledFromStore() {
        const aid = root.resolvedAppId;
        if (root.manifest && root.manifest.uuid && String(root.manifest.uuid).length > 0) {
            root.installed = true;
            root.installedUuid = String(root.manifest.uuid);
            return;
        }
        if (!root.store || !root.store.installedAppsByArtifact || aid.length === 0)
            return;
        const rec = root.store.installedAppsByArtifact[aid];
        if (rec && rec.uuid) {
            root.installed = true;
            root.installedUuid = String(rec.uuid);
        }
    }

    function _resolvedUuid(targetId) {
        let uuidVal = String(root.installedUuid ?? "").trim();
        if (uuidVal.length === 0 && root.manifest && root.manifest.uuid)
            uuidVal = String(root.manifest.uuid).trim();
        if (uuidVal.length === 0 && root.store && root.store.installedAppsByArtifact && root.store.installedAppsByArtifact[targetId])
            uuidVal = String(root.store.installedAppsByArtifact[targetId].uuid ?? "").trim();
        return uuidVal;
    }

    function requestOpenInstalledApp(idOverride) {
        const targetId = String(idOverride ?? root.resolvedAppId ?? "").trim();
        const uuidVal = root._resolvedUuid(targetId);
        if (uuidVal.length === 0) {
            root.statusIsError = true;
            root.statusMessage = "App is not installed yet.";
            return;
        }
        root.statusIsError = false;
        root.statusMessage = "";
        if (root.store && typeof root.store.commandDispatched === "function") {
            root.store.commandDispatched("app_open", {
                uuid: uuidVal,
                app_id: targetId
            });
        }
    }

    function requestInstall(idOverride) {
        const targetId = String(idOverride ?? root.resolvedAppId ?? "").trim();
        root.statusMessage = "";
        root.statusIsError = false;
        root.installPending = true;
        root.installAppRequested(targetId);
        if (root.store && typeof root.store.installA2uiApp === "function") {
            root.store.installA2uiApp(targetId, root.resolvedAppTitle, root._fallbackSpecObj());
        } else if (root.store && typeof root.store.commandDispatched === "function") {
            const spec = typeof root.store.buildA2uiSpec === "function"
                ? root.store.buildA2uiSpec(targetId, root._fallbackSpecObj())
                : ({ title: root.resolvedAppTitle, nodes: [] });
            root.store.commandDispatched("app_install", {
                tier: 2,
                name: root.resolvedAppTitle,
                app_id: targetId,
                artifact_id: targetId,
                task_id: root.store.activeTaskId || "",
                spec: spec
            });
        } else {
            root.installPending = false;
        }
    }

    function requestUninstall(idOverride) {
        const targetId = String(idOverride ?? root.resolvedAppId ?? "").trim();
        root.statusMessage = "";
        root.statusIsError = false;
        const uuidVal = root._resolvedUuid(targetId);
        root.removeAppRequested(targetId);
        if (uuidVal.length === 0) {
            root.installed = false;
            root.statusIsError = true;
            root.statusMessage = "App is not installed yet.";
            return;
        }
        root.installPending = true;
        if (root.store && typeof root.store.uninstallA2uiApp === "function") {
            root.store.uninstallA2uiApp(targetId, uuidVal);
        } else if (root.store && typeof root.store.commandDispatched === "function") {
            root.store.commandDispatched("app_uninstall", { uuid: uuidVal, app_id: targetId });
        } else {
            root.installPending = false;
        }
    }

    function requestExport(idOverride, explicitValues, serializedNodes) {
        const targetId = String(idOverride ?? root.resolvedAppId ?? "").trim();
        root.statusMessage = "";
        root.statusIsError = false;
        root._exportPending = true;
        root.exportSheetRequested(targetId);
        const liveVals = (explicitValues && typeof explicitValues === "object" && Object.keys(explicitValues).length > 0)
            ? explicitValues
            : root._collectLiveValues();
        const nodesList = (Array.isArray(serializedNodes) && serializedNodes.length > 0)
            ? serializedNodes
            : root._serializeCurrentNodes();
        const fallbackSpec = nodesList.length > 0
            ? Object.assign({}, root._fallbackSpecObj(), { title: root.resolvedAppTitle, nodes: nodesList })
            : root._fallbackSpecObj();
        if (root.store && typeof root.store.commandDispatched === "function") {
            const payload = typeof root.store.buildA2uiSheetPayload === "function"
                ? root.store.buildA2uiSheetPayload(targetId, root.resolvedAppTitle, liveVals, fallbackSpec)
                : ({ format: "xlsx", app_id: targetId, title: root.resolvedAppTitle, values: liveVals });
            root.store.commandDispatched("studio_generate", payload);
        } else {
            root._exportPending = false;
        }
    }

    function _matchesReplyTarget(reply) {
        if (!reply || typeof reply !== "object")
            return false;
        const rArt = String(reply.artifact_id ?? reply.app_id ?? "").trim();
        const rUuid = String(reply.uuid ?? "").trim();
        if (rArt.length > 0 && root.resolvedAppId.length > 0)
            return rArt === root.resolvedAppId;
        if (rUuid.length > 0 && root.installedUuid.length > 0)
            return rUuid === root.installedUuid;
        return root.installPending || root._exportPending;
    }

    Component.onCompleted: {
        root._hydrateLocalSpec();
        root._syncInstalledFromStore();
    }
    Component.onDestruction: {
        if (appStateSaveTimer.running) {
            appStateSaveTimer.stop();
            root._flushInstalledAppState();
        }
    }
    onA2uiSpecChanged: root._hydrateLocalSpec()
    onManifestChanged: {
        root._hydrateLocalSpec();
        root._syncInstalledFromStore();
    }
    onSavedStateChanged: {
        if (root._hydratingLocalSpec || root._savingInstalledState || appStateSaveTimer.running)
            return;
        if ((Date.now() - root._lastUserInteractionMs) < 1200)
            return;
        if (root.savedState && typeof root.savedState === "object") {
            try {
                if (root._lastSavedStateJson.length > 0 && JSON.stringify(root.savedState) === root._lastSavedStateJson)
                    return;
            } catch (e) {}
        }
        root._hydrateLocalSpec();
    }
    onResolvedAppIdChanged: root._syncInstalledFromStore()

    Connections {
        target: root.store
        ignoreUnknownSignals: true

        function onRpcCompleted(op, reply) {
            const opName = String(op ?? "");
            if (opName === "app_install") {
                if (!root._matchesReplyTarget(reply))
                    return;
                root.installPending = false;
                if (reply && reply.ev === "app_installed" && reply.ok !== false && reply.uuid) {
                    root.installed = true;
                    root.installedUuid = String(reply.uuid);
                    root.statusIsError = false;
                    root.statusMessage = "Installed as offline app";
                } else if (reply && (reply.ev === "error" || reply.ok === false)) {
                    root.installed = false;
                    root.statusIsError = true;
                    root.statusMessage = String(reply.message ?? reply.code ?? "Could not install app.");
                }
            } else if (opName === "app_uninstall") {
                if (!root._matchesReplyTarget(reply))
                    return;
                root.installPending = false;
                if (reply && reply.ev === "app_uninstalled" && reply.ok !== false) {
                    root.installed = false;
                    root.installedUuid = "";
                    root.statusIsError = false;
                    root.statusMessage = "Removed app";
                } else if (reply && (reply.ev === "error" || reply.ok === false)) {
                    root.statusIsError = true;
                    root.statusMessage = String(reply.message ?? reply.code ?? "Could not remove app.");
                }
            } else if (opName === "studio_generate") {
                if (!root._exportPending && !root._matchesReplyTarget(reply))
                    return;
                root._exportPending = false;
                if (reply && reply.ev === "studio_generated" && reply.ok !== false) {
                    const outPath = String(reply.path ?? "");
                    const base = outPath.split("/").filter(s => s.length > 0).pop() || "spreadsheet";
                    root.statusIsError = false;
                    root.statusMessage = "Exported " + base;
                } else if (reply && (reply.ev === "error" || reply.ok === false)) {
                    root.statusIsError = true;
                    root.statusMessage = String(reply.message ?? reply.code ?? "Could not export sheet.");
                }
            }
        }
    }

    ColumnLayout {
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        width: root.workspaceMaxW
        spacing: 16

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            A2UIListView {
                visible: root.hasNodes
                anchors.fill: parent
                a2uiModel: root.hasNodes ? root.resolvedModel : null
                store: root.store
                offlineMode: root.openedAsInstalledApp
                compactColumns: root.width < 560
                embedded: false
                showActions: false
                onActionTriggered: (nid, actId, payload) => {
                    root._markLocalInteraction();
                    if (actId === "install_app") {
                        root.requestInstall(root.resolvedAppId || nid);
                    } else if (actId === "remove_app") {
                        root.requestUninstall(root.resolvedAppId || nid);
                    } else if (actId === "export_sheet") {
                        const vals = (payload && typeof payload === "object") ? payload : root._collectLiveValues();
                        root.requestExport(root.resolvedAppId || nid, vals, root._serializeCurrentNodes());
                    } else if (actId === "next_choice" || actId === "prev_choice" || actId === "reset_choice") {
                        const m = root.resolvedModel;
                        const nd = (m && typeof m.nodeData === "function" && nid.length > 0) ? m.nodeData(nid) : null;
                        const qs = (nd && Array.isArray(nd.questions)) ? nd.questions : [];
                        if (m && typeof m.setLocal === "function" && nid.length > 0 && (qs.length > 0 || root.openedAsInstalledApp)) {
                            const curIdx = Number(m.getLocal(nid, "choice_index", 0) || 0);
                            const maxIdx = Math.max(0, qs.length - 1);
                            const nextIdx = actId === "reset_choice"
                                ? 0
                                : (actId === "next_choice" ? Math.min(maxIdx, curIdx + 1) : Math.max(0, curIdx - 1));
                            m.setLocal(nid, "choice_index", nextIdx);
                            m.setLocal(nid, "can_previous", nextIdx > 0);
                            m.setLocal(nid, "is_last", qs.length > 0 ? (nextIdx >= maxIdx) : false);
                            m.setLocal(nid, "selected_ids", []);
                            m.setLocal(nid, "selected", "");
                        }
                        if (!root.openedAsInstalledApp && root.store && typeof root.store.commandDispatched === "function") {
                            root.store.commandDispatched("a2ui_action", {
                                task_id: root.store.activeTaskId || "",
                                artifact_id: root.resolvedAppId || nid,
                                node_id: nid,
                                action: actId,
                                payload: payload || ({})
                            });
                        }
                    } else if (actId === "submit_choice") {
                        const selIds = (payload && Array.isArray(payload.selected_ids)) ? payload.selected_ids : [];
                        const m = root.resolvedModel;
                        if (m && typeof m.setLocal === "function" && nid.length > 0 && selIds.length > 0) {
                            m.setLocal(nid, "selected_ids", selIds);
                            m.setLocal(nid, "selected", String(selIds[0] ?? ""));
                        }
                        const pickLabel = (payload && typeof payload === "object") ? String(payload.label ?? "").trim() : "";
                        if (!root.openedAsInstalledApp && pickLabel.length > 0 && root.store && typeof root.store.submitComposer === "function")
                            root.store.submitComposer(pickLabel);
                    } else if (actId === "confirm_choice") {
                        const rowId = (payload && typeof payload === "object") ? String(payload.row_id ?? "").trim() : "";
                        const m = root.resolvedModel;
                        if (m && typeof m.setLocal === "function" && nid.length > 0 && rowId.length > 0) {
                            m.setLocal(nid, "chosen_row_id", rowId);
                            m.setLocal(nid, "selected_ids", [rowId]);
                        }
                    } else if (!root.openedAsInstalledApp && root.store && typeof root.store.commandDispatched === "function") {
                        root.store.commandDispatched("a2ui_action", {
                            task_id: root.store.activeTaskId || "",
                            artifact_id: root.resolvedAppId || nid,
                            node_id: nid,
                            action: actId,
                            payload: payload || ({})
                        });
                    }
                    if (actId !== "install_app" && actId !== "remove_app" && actId !== "export_sheet")
                        root._scheduleInstalledAppStateSave();
                    root.actionTriggered(nid, actId, payload);
                }
                onEntityActivated: (nid, eid, obj) => {
                    root._markLocalInteraction();
                    root.entityActivated(nid, eid, obj);
                    if (obj && typeof obj === "object") {
                        if (root.store && typeof root.store.peekObject === "function") {
                            root.store.peekObject(obj);
                            return;
                        }
                        const rawUri = String(obj.uri ?? "").trim();
                        if (/^https?:\/\//i.test(rawUri)) {
                            Qt.openUrlExternally(rawUri);
                            return;
                        }
                    }
                    const m = root.resolvedModel;
                    const nd = (m && typeof m.nodeData === "function" && nid.length > 0) ? m.nodeData(nid) : null;
                    if (nd && Boolean(nd.checkable)) {
                        const prevChk = (m && typeof m.getLocal === "function")
                            ? Boolean(m.getLocal(nid, "checked", nd.checked ?? nd.done ?? false))
                            : Boolean(nd.checked ?? nd.done ?? false);
                        const nextChk = !prevChk;
                        if (m && typeof m.setLocal === "function")
                            m.setLocal(nid, "checked", nextChk);
                        if (!root.openedAsInstalledApp && root.store && typeof root.store.commandDispatched === "function") {
                            root.store.commandDispatched("a2ui_action", {
                                task_id: root.store.activeTaskId || "",
                                artifact_id: root.resolvedAppId || nid,
                                node_id: nid,
                                action: "toggle_entity",
                                payload: { checked: nextChk }
                            });
                        }
                        root._scheduleInstalledAppStateSave();
                        return;
                    }
                    const targetOpt = String(eid || nid || "").trim();
                    if (targetOpt.length > 0) {
                        if (m && typeof m.setLocal === "function" && nid.length > 0) {
                            m.setLocal(nid, "selected_ids", [targetOpt]);
                            m.setLocal(nid, "selected", targetOpt);
                        }
                        if (!root.openedAsInstalledApp && root.store && typeof root.store.commandDispatched === "function") {
                            root.store.commandDispatched("a2ui_action", {
                                task_id: root.store.activeTaskId || "",
                                artifact_id: root.resolvedAppId || nid,
                                node_id: nid,
                                action: "select",
                                payload: { option_id: targetOpt, selected_ids: [targetOpt] }
                            });
                        }
                        root._scheduleInstalledAppStateSave();
                    }
                }
            }

            Flickable {
                visible: !root.hasNodes && root.hasDirectCalc
                anchors.fill: parent
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                contentWidth: width
                contentHeight: fallbackCalc.implicitHeight
                ScrollBar.vertical: StyledScrollBar {}

                A2UISliderCalc {
                    id: fallbackCalc
                    width: parent.width
                    nodeId: root.appId || "stage_calc"
                    sliders: root.sliders
                    formula: root.formula
                    totalLabel: root.totalLabel
                    unit: root.unit
                    installed: root.installed
                    showActions: false
                    a2uiModel: root.resolvedModel
                    onValueChanged: (sliderKey, newValue) => {
                        root._markLocalInteraction();
                        root._scheduleInstalledAppStateSave();
                        root.actionTriggered(fallbackCalc.nodeId, "slider", { control_id: sliderKey, value: newValue });
                    }
                }
            }

            S.TEmptyState {
                visible: !root.hasNodes && !root.hasDirectCalc
                anchors.centerIn: parent
                width: Math.min(360, parent.width - 32)
                icon: "apps"
                title: root.resolvedAppTitle
                message: "This interactive app does not have any controls to show yet."
            }
        }

        ColumnLayout {
            visible: root.showFooterActions && (root.hasNodes || root.hasDirectCalc || root.installed)
            Layout.fillWidth: true
            spacing: 6

            S.TText {
                visible: root.statusMessage.length > 0
                Layout.fillWidth: true
                text: root.statusMessage
                textFormat: Text.PlainText
                role: "meta"
                size: 13
                wght: 450
                ink: root.statusIsError ? "risk" : "meta"
                wrapMode: Text.WordWrap
            }

            Flow {
                Layout.fillWidth: true
                spacing: 8

                S.TButton {
                    visible: !root.installed
                    variant: "primary"
                    enabled: !root.installPending
                    text: root.installPending ? "Installing…" : "Install as app"
                    onClicked: root.requestInstall(root.resolvedAppId)
                }

                S.TButton {
                    visible: root.installed && !root.openedAsInstalledApp
                    variant: "primary"
                    icon: "open_in_new"
                    enabled: !root.installPending
                    text: "Open app"
                    onClicked: root.requestOpenInstalledApp(root.resolvedAppId)
                }

                S.THoldAction {
                    visible: root.installed
                    enabled: !root.installPending
                    text: root.installPending ? "Removing…" : "Remove"
                    riskHint: "Removes offline app"
                    onConfirmed: root.requestUninstall(root.resolvedAppId)
                }

                S.TButton {
                    visible: root.hasNodes || root.hasDirectCalc
                    variant: "elevated"
                    text: "Export sheet"
                    onClicked: root.requestExport(root.resolvedAppId, root._collectLiveValues(), root._serializeCurrentNodes())
                }
            }
        }
    }
}
