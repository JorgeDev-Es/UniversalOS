import QtQuick
import Quickshell

// Modular Everyday Assistant state facade connecting wire events, keyed ListModels,
// LIFO StageStack, mid-turn input queue, and single-composer worker steering.
QtObject {
    id: store

    property TaskStreamModel streamModel: TaskStreamModel {}
    property WorkerListModel workerModel: WorkerListModel {}
    property A2UIModel a2uiModel: A2UIModel {}
    property ConnectionsModel connectionsModel: ConnectionsModel {}
    property StageStack stageStack: StageStack {}

    property ListModel needsYou: ListModel {}
    property ListModel interruptedItems: ListModel {}
    property ListModel upcomingEvents: ListModel {}
    property ListModel recentItems: ListModel {}
    property ListModel tasks: ListModel {}
    property ListModel routines: ListModel {}
    property ListModel queuedInputs: ListModel {}

    property var activePlan: null              // { steps: [...], tasks: [...], touched: ms }
    property double activeTurnStartMs: 0
    property bool planModeExitOffered: false
    property string activeRecordingSessionId: ""
    property string _pendingAudioBriefingTurnId: ""

    property string activePlace: "today"       // "today" | "tasks" | "connections" | "memory" | "task"
    property string activeTaskId: ""
    property string activeTaskTitle: ""
    property string activeTaskState: ""
    property string activeTaskReason: ""
    property int activeTaskRev: 0
    property string activeTaskTab: "workers"
    property var taskTabs: []
    property bool taskRunning: false
    property string scopedWorkerId: ""
    property string scopedWorkerLabel: ""
    property string ramWatermark: "normal"     // "normal" | "elevated" | "tight" | "critical"
    property int commitSeq: 0
    property var pendingMutations: ({})
    property string reversibleAppLabel: ""
    property string reversibleSessionId: ""
    property var activePeek: null
    property var activeLensSession: null
    property bool lensFlipping: false
    property var activeBrowserLease: null
    property var pendingVaultGrant: null
    property var vaultMetaEntries: []
    property var hostBridge: null
    property var accountsModel: null
    property var praxisBridge: null
    property var dictationBridge: null
    property var activeMeeting: null
    property var lastResolvedObject: null
    property var lastDoctorTx: null
    property string lastRpcError: ""
    property string lastScopeError: ""
    property string actionHint: ""
    property string appInstallError: ""
    property var installedAppsByArtifact: ({})
    property var installedAppsByArtifactId: ({})
    property bool inlineTellOpen: false
    property point inlineTellAnchorPt: Qt.point(0, 0)
    property real inlineTellAnchorH: 24
    property bool inlineTellByKeyboard: false
    property string inlineTellLocusLabel: ""
    property var inlineTellQuickChips: []
    property var inlineTellLocusObj: null
    property var unifiedUndoStack: []
    property var lastUserEditDelta: null
    readonly property var host: hostBridge
    readonly property bool connected: Boolean(hostBridge && hostBridge.connected)
    readonly property bool hostProtoMismatch: Boolean(hostBridge && hostBridge.protoMismatch)
    property string netConnectivity: "full"
    readonly property bool isOffline: netConnectivity === "none"
    readonly property bool hasAnySignedInAgent: {
        if (!hostBridge || !hostBridge.greeted)
            return true;
        const raw = hostBridge.agents;
        if (!raw)
            return true;
        if (Array.isArray(raw))
            return raw.length > 0;
        if (typeof raw === "object") {
            const keys = Object.keys(raw);
            if (keys.length === 0)
                return true;
            for (let i = 0; i < keys.length; i++) {
                const entry = raw[keys[i]];
                if (entry && entry.installed !== false && entry.signedIn !== false)
                    return true;
            }
            return false;
        }
        return true;
    }
    readonly property bool anyAgentReady: Boolean(hostBridge && hostBridge.connected && hasAnySignedInAgent)
    readonly property bool anyActive: taskRunning
    readonly property string home: String(Quickshell.env("HOME") ?? "").trim() || workingDir
    property string activeAgent: ""
    property string activeAccount: ""
    property string activeModel: ""
    property string activeEffort: ""
    property var recentModelsByAgent: ({})
    property bool _resolvedDefaultsOnce: false
    property bool _userPickedAgent: false
    property bool _userPickedRunOpts: false
    property string workingDir: String(Quickshell.env("HOME") ?? "").trim() || "."
    property string activeSessionId: ""
    property string permissionMode: "auto"
    property bool assistantPlanMode: false
    property var memoryItems: []
    property bool memoryLoaded: false
    property string memoryError: ""
    property var deletedMemoryUndo: null
    property string memoryStatusNote: ""
    property var _pendingDeleteMemoryById: ({})
    property var pendingDeleteEntry: null      // { kind: "task"|"routine", id, title }
    property string _currentTurnUserUuid: ""
    property var _turnUserUuidByBlockId: ({})
    property int _needsRev: 0

    function _isQuestionTool(tool) {
        const low = String(tool ?? "").trim().toLowerCase();
        return low === "askuserquestion"
            || low === "question"
            || low === "ask_question"
            || low === "request_user_input";
    }

    function _isActiveNeedsState(st) {
        const s = String(st ?? "").trim().toLowerCase();
        return s === "needs_you" || s === "waiting" || s === "waiting_user" || s === "waiting_input" || s === "paused_drift";
    }

    function _isInterruptedState(st) {
        const s = String(st ?? "").trim().toLowerCase();
        return s === "interrupted" || s === "failed";
    }

    function _isExcludedFromNeeds(st) {
        const s = String(st ?? "").trim().toLowerCase();
        return s === "canceled" || s === "cancelled" || s === "dismissed" || s === "left" || s === "undone" || s === "stopped" || s === "done" || s === "completed";
    }

    function _isPendingDeletedTask(tid) {
        const clean = String(tid ?? "").trim();
        if (clean.length === 0 || !pendingDeleteEntry)
            return false;
        const k = String(pendingDeleteEntry.kind ?? "");
        if (k !== "task" && k !== "dismiss_interrupted" && k !== "clear_interrupted")
            return false;
        if (String(pendingDeleteEntry.id ?? "") === clean)
            return true;
        if (Array.isArray(pendingDeleteEntry.ids) && pendingDeleteEntry.ids.indexOf(clean) >= 0)
            return true;
        return false;
    }

    readonly property int effectiveNeedsYouCount: {
        const _tick = store._needsRev;
        if (store.needsYou && store.needsYou.count > 0) {
            let activeN = 0;
            for (let i = 0; i < store.needsYou.count; i++) {
                const r = store.needsYou.get(i);
                if (!r) continue;
                const tid = String(r.taskId ?? r.entityId ?? "");
                const st = String(r.state ?? "").trim().toLowerCase();
                if (store._isPendingDeletedTask(tid) || store._isInterruptedState(st) || store._isExcludedFromNeeds(st))
                    continue;
                activeN++;
            }
            return activeN;
        }
        if (!store.tasks || store.tasks.count === 0)
            return 0;
        let n = 0;
        for (let i = 0; i < store.tasks.count; i++) {
            const r = store.tasks.get(i);
            if (!r)
                continue;
            const tid = String(r.taskId ?? r.entityId ?? "");
            if (store._isPendingDeletedTask(tid))
                continue;
            if (store._isActiveNeedsState(r.state))
                n++;
        }
        return n;
    }
    property var pendingAttachments: []
    property var liveToolCalls: []
    property string streamingText: ""
    property string streamingThinking: ""
    property string _streamBlockId: ""
    property string _activeTrailBlockId: ""
    property var _pendingPreStartQueue: []
    property var _pendingPreStartQueueByTask: ({})
    property bool _cancelOnStart: false
    property var _cancelOnStartByTask: ({})
    property string _stoppingSid: ""
    property var _lastDraftBeforeSend: null
    property var _lastSentPromptByTask: ({})
    property var _draftByTask: ({})
    property var _questionKeptByTask: ({})
    property var _questionHalfByTask: ({})
    property var _studioStateByKey: ({})
    property string _lastPromoteUrl: ""
    property var lastClosedStage: null
    property var searchMatchedTaskIds: []
    property bool windowVisible: true
    property string pendingOAuthConnectorId: ""
    property string pendingOAuthFlowId: ""
    property int _oauthPollCount: 0
    property var pendingAsks: []
    property var _suppressedAskQuestions: []
    property var connectorMetaById: ({})
    property var pendingReauthTierById: ({})

    property int _queueSeq: 0
    property int _turnSeq: 0
    property var _a2uiModelsById: ({})
    property var _a2uiSpecById: ({})
    property bool _defaultA2uiClaimed: false
    property var _pendingSteerTextByWorker: ({})
    property var _taskSnapshots: ({})
    property var _taskSnapshotLru: []
    property var _taskMetaById: ({})
    property var _taskBySessionId: ({})
    property var _taskByArtifactId: ({})
    property var _taskByWorkerId: ({})
    property var _taskByLeaseId: ({})
    property var _hydratedTaskIds: ({})
    property var _transcriptRequestedBySid: ({})
    property Component _a2uiModelComp: Component {
        A2UIModel {}
    }

    signal commandDispatched(string op, var payload)
    signal composerSubmitted(string text, string workerId)
    signal draftRestoreRequested(string text, var attachments)
    signal turnUndone(string turnId)
    signal undoBusy(string runId, string message)
    signal workerSteered(string workerId, string label)
    signal workerStopped(string workerId)
    signal reversibleFlipRequested(string appLabel, string sessionId)
    signal mutationNacked(string mutationId, string reason)
    signal browserYourTurnEntered(string leaseId, string tabId, string allowedOrigin, string reason)
    signal browserRendererCrashed(string tabId, string crashCode)
    signal rpcCompleted(string op, var reply)
    signal placeOpened(string place)
    signal taskOpened(string taskId)
    signal screenRegionCaptureRequested(string source)
    signal filePickerRequested()
    signal folderPickerRequested()
    signal externalAttachmentAdded(string name, string uri, bool isImage)
    signal inlineTellRequested(point pt, real h, bool byKeyboard, string label, var chips)
    signal inlineTellClosed()
    signal docContentPatched(string path, string content, double mtime)
    signal vaultFillGrantReceived(string grantId, string origin, string leaseId, string tabId)
    signal memorySaved(string id)
    signal teachTaskPromptRequested(string prompt)

    property Timer _memoryUndoTimer: Timer {
        interval: 6000
        repeat: false
        onTriggered: {
            store.deletedMemoryUndo = null;
        }
    }

    onDeletedMemoryUndoChanged: {
        if (deletedMemoryUndo && deletedMemoryUndo.item)
            _memoryUndoTimer.restart();
        else
            _memoryUndoTimer.stop();
    }

    onAccountsModelChanged: {
        if (accountsModel && accountsModel.available)
            resolveDefaultsFromAccounts(false);
    }

    property Connections _tasksNeedsConn: Connections {
        target: tasks
        function onRowsInserted() { store._needsRev = store._needsRev + 1; }
        function onRowsRemoved() { store._needsRev = store._needsRev + 1; }
        function onDataChanged() { store._needsRev = store._needsRev + 1; }
        function onModelReset() { store._needsRev = store._needsRev + 1; }
    }

    property Connections _needsYouConn: Connections {
        target: needsYou
        function onRowsInserted() { store._needsRev = store._needsRev + 1; }
        function onRowsRemoved() { store._needsRev = store._needsRev + 1; }
        function onDataChanged() { store._needsRev = store._needsRev + 1; }
        function onModelReset() { store._needsRev = store._needsRev + 1; }
    }

    property Connections _interruptedConn: Connections {
        target: interruptedItems
        function onRowsInserted() { store._needsRev = store._needsRev + 1; }
        function onRowsRemoved() { store._needsRev = store._needsRev + 1; }
        function onDataChanged() { store._needsRev = store._needsRev + 1; }
        function onModelReset() { store._needsRev = store._needsRev + 1; }
    }

    onPendingDeleteEntryChanged: {
        _syncFilteredNeedsAndInterrupted();
        store._needsRev = store._needsRev + 1;
    }

    signal routineToggleFailed(string routineId)

    property Timer _pendingDeleteTimer: Timer {
        interval: 6000
        repeat: false
        onTriggered: store.commitPendingDelete()
    }

    function _syncFilteredNeedsAndInterrupted() {
        const visNeeds = _hydratedNeeds.filter(it => {
            if (!it) return false;
            const tid = String(it.taskId ?? it.entityId ?? "");
            const st = String(it.state ?? "").trim().toLowerCase();
            if (_isPendingDeletedTask(tid) || _isInterruptedState(st) || _isExcludedFromNeeds(st))
                return false;
            return true;
        });
        _syncSimpleList(needsYou, visNeeds, "entityId", it => it);
        const visInt = _hydratedInterrupted.filter(it => {
            if (!it) return false;
            const tid = String(it.taskId ?? it.entityId ?? "");
            if (tid.length === 0 || _dismissedInterruptedIds[tid] || _isPendingDeletedTask(tid))
                return false;
            return true;
        });
        _syncSimpleList(interruptedItems, visInt, "entityId", it => it);
        if (pendingDeleteEntry) {
            for (let i = recentItems.count - 1; i >= 0; i--) {
                const r = recentItems.get(i);
                if (r && _isPendingDeletedTask(r.taskId ?? r.entityId))
                    recentItems.remove(i, 1);
            }
        }
    }

    function stageTaskDelete(taskId, taskTitle) {
        const tid = String(taskId ?? "").trim();
        if (tid.length === 0)
            return false;
        if (pendingDeleteEntry && (pendingDeleteEntry.kind !== "task" || pendingDeleteEntry.id !== tid))
            commitPendingDelete();
        pendingDeleteEntry = {
            kind: "task",
            id: tid,
            ids: [tid],
            title: String(taskTitle ?? "Task").trim() || "Task"
        };
        _pendingDeleteTimer.restart();
        return true;
    }

    function stageRoutineDelete(routineId, routineTitle) {
        const rid = String(routineId ?? "").trim();
        if (rid.length === 0)
            return false;
        if (pendingDeleteEntry && (pendingDeleteEntry.kind !== "routine" || pendingDeleteEntry.id !== rid))
            commitPendingDelete();
        pendingDeleteEntry = {
            kind: "routine",
            id: rid,
            ids: [rid],
            title: String(routineTitle ?? "Routine").trim() || "Routine"
        };
        _pendingDeleteTimer.restart();
        return true;
    }

    function dismissInterruptedTask(tid, taskTitle) {
        const clean = String(tid ?? "").trim();
        if (clean.length === 0)
            return false;
        if (pendingDeleteEntry)
            commitPendingDelete();
        let resolvedTitle = String(taskTitle ?? "").trim();
        if (resolvedTitle.length === 0) {
            for (let i = 0; i < interruptedItems.count; i++) {
                const r = interruptedItems.get(i);
                if (r && (r.taskId === clean || r.entityId === clean)) {
                    resolvedTitle = String(r.title ?? "").trim();
                    break;
                }
            }
        }
        pendingDeleteEntry = {
            kind: "dismiss_interrupted",
            id: clean,
            ids: [clean],
            title: resolvedTitle || "Interrupted task"
        };
        _pendingDeleteTimer.restart();
        return true;
    }

    function clearAllInterrupted() {
        const ids = [];
        let firstTitle = "";
        for (let i = 0; i < interruptedItems.count; i++) {
            const r = interruptedItems.get(i);
            const tid = r ? String(r.taskId ?? r.entityId ?? "").trim() : "";
            if (tid.length > 0 && ids.indexOf(tid) < 0) {
                if (firstTitle.length === 0)
                    firstTitle = String(r.title ?? "").trim();
                ids.push(tid);
            }
        }
        if (ids.length === 0)
            return false;
        if (pendingDeleteEntry)
            commitPendingDelete();
        pendingDeleteEntry = {
            kind: "clear_interrupted",
            id: ids[0],
            ids: ids,
            title: ids.length === 1 ? (firstTitle || "Interrupted task") : (ids.length + " interrupted tasks")
        };
        _pendingDeleteTimer.restart();
        return true;
    }

    function undoPendingDelete() {
        _pendingDeleteTimer.stop();
        if (!pendingDeleteEntry)
            return false;
        const prev = pendingDeleteEntry;
        pendingDeleteEntry = null;
        if (prev.kind === "task" && prev.id) {
            const meta = _taskMetaById[prev.id];
            if (meta && meta.title)
                _upsertRecentTask(prev.id, String(meta.title), "description", _humanTaskState(meta.sm_state ?? meta.state), String(meta.sm_state ?? meta.state ?? "done"), String(meta.outcome_line ?? meta.summary ?? ""));
        }
        return true;
    }

    function commitPendingDelete() {
        _pendingDeleteTimer.stop();
        const entry = pendingDeleteEntry;
        pendingDeleteEntry = null;
        if (!entry || !entry.id)
            return false;
        if (entry.kind === "routine")
            return deleteRoutine(entry.id);
        if (entry.kind === "dismiss_interrupted" || entry.kind === "clear_interrupted") {
            const ids = Array.isArray(entry.ids) && entry.ids.length > 0 ? entry.ids : [entry.id];
            const nextDis = Object.assign({}, _dismissedInterruptedIds || ({}));
            for (let i = 0; i < ids.length; i++) {
                const tid = String(ids[i] ?? "").trim();
                if (tid.length === 0) continue;
                nextDis[tid] = true;
                _removeNeed(tid);
                _removeInterrupted(tid);
                for (let ti = 0; ti < tasks.count; ti++) {
                    if (tasks.get(ti).taskId === tid) {
                        tasks.setProperty(ti, "state", "stopped");
                        tasks.setProperty(ti, "trailingText", "Dismissed");
                        tasks.setProperty(ti, "riskTone", false);
                        break;
                    }
                }
                const meta = _taskMetaById[tid] || null;
                const payload = { task_id: tid, choice: "leave" };
                if (meta && Number(meta.rev ?? 0) > 0)
                    payload.expected_rev = Number(meta.rev);
                commandDispatched("task_sm_recover", payload);
            }
            _dismissedInterruptedIds = nextDis;
            _syncFilteredNeedsAndInterrupted();
            return true;
        }
        return deleteTask(entry.id);
    }

    function hasTask(taskId) {
        const tid = String(taskId ?? "").trim();
        if (tid.length === 0)
            return false;
        if (activeTaskId === tid)
            return true;
        if (_taskMetaById && _taskMetaById[tid])
            return true;
        if (_taskSnapshots && _taskSnapshots[tid])
            return true;
        for (let i = 0; i < tasks.count; i++) {
            const row = tasks.get(i);
            if (row && (String(row.taskId ?? "") === tid || String(row.entityId ?? "") === tid))
                return true;
        }
        for (let i = 0; i < routines.count; i++) {
            const row = routines.get(i);
            if (row && String(row.entityId ?? "") === tid)
                return true;
        }
        return false;
    }

    property Timer _oauthPollTimer: Timer {
        interval: 1500
        repeat: false
        onTriggered: {
            if (store.pendingOAuthConnectorId.length === 0 || !store.connected || !store.windowVisible)
                return;
            store._oauthPollCount = store._oauthPollCount + 1;
            if (store._oauthPollCount > 80) {
                const timedOutCid = store.pendingOAuthConnectorId;
                store.pendingOAuthConnectorId = "";
                store.pendingOAuthFlowId = "";
                store._oauthPollCount = 0;
                if (timedOutCid.length > 0) {
                    store.connectionsModel.setScope(timedOutCid, "Not connected");
                    store._syncConnectionScopeStage(timedOutCid, "Not connected");
                }
                store.actionHint = "Sign-in timed out. Try connecting again when ready.";
                return;
            }
            const req = { connector_id: store.pendingOAuthConnectorId };
            if (store.pendingOAuthFlowId.length > 0)
                req.flow_id = store.pendingOAuthFlowId;
            store.commandDispatched("connector_auth_status", req);
            if (store.windowVisible)
                store._oauthPollTimer.restart();
        }
    }

    onPendingOAuthConnectorIdChanged: {
        if (pendingOAuthConnectorId.length > 0 && connected && windowVisible)
            _oauthPollTimer.restart();
        else
            _oauthPollTimer.stop();
    }

    onWindowVisibleChanged: {
        if (!windowVisible) {
            _oauthPollTimer.stop();
        } else if (pendingOAuthConnectorId.length > 0 && connected) {
            _oauthPollTimer.restart();
        }
    }

    onInstalledAppsByArtifactChanged: {
        if (installedAppsByArtifactId !== installedAppsByArtifact)
            installedAppsByArtifactId = installedAppsByArtifact;
    }

    onInstalledAppsByArtifactIdChanged: {
        if (installedAppsByArtifact !== installedAppsByArtifactId)
            installedAppsByArtifact = installedAppsByArtifactId;
    }

    function _setInstalledAppsMap(nextMap) {
        const clean = (nextMap && typeof nextMap === "object") ? nextMap : ({});
        installedAppsByArtifact = clean;
        installedAppsByArtifactId = clean;
    }

    readonly property var _praxisOps: ({
        "peek_open": true, "peek_update": true, "peek_close": true, "peek_status": true,
        "lens_open": true, "lens_get": true, "lens_update": true, "lens_flip": true,
        "lens_focused": true, "lens_close": true, "lens_status": true, "lens_query": true,
        "object_resolve": true, "bundle_create": true,
        "vault_store": true, "vault_list_meta": true, "vault_delete": true, "vault_authorize_fill": true,
        "lease_issue": true, "lease_revoke": true, "lease_list": true, "lease_state": true,
        "web_promote_to_browser": true,
        "doctor_list": true, "doctor_run": true, "doctor_confirm": true,
        "doctor_revert": true, "doctor_status": true, "doctor_diagnostics": true,
        "run": true, "undo": true
    })

    readonly property var _hostOps: ({
        "worker_spawn": true, "worker_list": true, "worker_step": true,
        "worker_steer": true, "worker_stop": true, "worker_stop_all": true, "worker_feed": true,
        "a2ui_emit": true, "a2ui_action": true, "a2ui_get": true,
        "app_install": true, "app_uninstall": true, "app_list": true, "app_open": true, "app_get": true, "app_save_state": true,
        "studio_generate": true, "pdf_redact": true, "pdf_verify_redaction": true, "audio_briefing": true,
        "connector_list": true, "connector_auth_start": true, "connector_auth_status": true,
        "connector_register_mcp": true, "connector_mcp_discover": true, "connector_invoke": true,
        "connector_outbox_cancel": true, "connector_set_tier": true, "connector_revoke": true,
        "routine_record_start": true, "routine_record_event": true, "routine_record_focus_changed": true,
        "routine_record_resume": true, "routine_record_finish": true, "routine_record_cancel": true,
        "routine_run": true, "routine_dry_run": true, "routine_list": true,
        "routine_get": true, "routine_delete": true, "routine_pause": true, "routine_resume": true, "routine_repair_step": true,
        "meeting_start": true, "meeting_feed_pcm": true, "meeting_note_append": true,
        "meeting_pause": true, "meeting_resume": true, "meeting_status": true, "meeting_finish": true,
        "lasso_scrub_capture": true,
        "phone_pair_start": true, "phone_pair_confirm": true, "phone_ingest_updates": true,
        "phone_poll_once": true, "phone_send_reply": true, "phone_unpair": true, "phone_status": true,
        "media_triage_start": true, "media_triage_status": true, "media_list_bundles": true,
        "media_vision_handoff": true, "media_set_folder_cloud_rule": true,
        "media_manifest": true, "read_evidence": true,
        "task_sm_get": true, "task_sm_list": true, "task_sm_recover": true,
        "task_sm_transition": true, "task_sm_search": true,
        "task_create": true, "task_list": true, "task_update": true, "task_delete": true,
        "memory_list": true, "memory_set": true, "memory_delete": true,
        "start": true, "send": true, "watch": true, "interrupt": true, "stop": true,
        "answer": true, "mode": true, "effort": true, "model": true,
        "rewind": true, "rewind_files": true,
        "history": true, "transcript": true,
        "panel_view_get": true, "panel_view_clear": true,
        "web_reload": true, "web_hand_back": true, "web_take_over": true,
        "lease_your_turn": true, "web_user_input": true,
        "queue_send_now": true, "queue_cancel": true, "queue_list": true,
        "disk_gc_status": true, "disk_gc_report": true, "disk_gc_prune": true,
        "capabilities_list": true, "capabilities_select": true, "provider_health_update": true
    })

    property var _hydratedNative: []
    property var _hydratedAccounts: []
    property var _hydratedApps: []
    property var _hydratedNeeds: []
    property var _hydratedInterrupted: []
    property var _hydratedUpcoming: []
    property var _dismissedInterruptedIds: ({})
    property var _pendingUninstallAppById: ({})
    property var _pendingRevokeMetaById: ({})
    property var _queuedMetaById: ({})
    property int hydrationCount: 0

    function a2uiModelFor(artId, forBackground) {
        const id = String(artId ?? "").trim();
        if (id.length === 0)
            return store.a2uiModel;
        if (_a2uiModelsById[id])
            return _a2uiModelsById[id];
        if (!forBackground && !_defaultA2uiClaimed && (store.a2uiModel.artifactId.length === 0 || store.a2uiModel.artifactId === id)) {
            _defaultA2uiClaimed = true;
            store.a2uiModel.artifactId = id;
            _a2uiModelsById[id] = store.a2uiModel;
            return store.a2uiModel;
        }
        const created = _a2uiModelComp.createObject(store, { artifactId: id });
        _a2uiModelsById[id] = created;
        return created;
    }

    function permissionTiersFor(connectorId) {
        const cid = String(connectorId ?? "").trim();
        if (cid.length === 0 || !connectorMetaById)
            return [];
        const meta = connectorMetaById[cid];
        if (meta && Array.isArray(meta.permission_tiers))
            return meta.permission_tiers.slice();
        return [];
    }

    function pendingReauthTierFor(connectorId) {
        const cid = String(connectorId ?? "").trim();
        if (cid.length === 0 || !pendingReauthTierById || typeof pendingReauthTierById !== "object")
            return "";
        return String(pendingReauthTierById[cid] ?? "").trim();
    }

    function _setPendingReauthTier(connectorId, tierSlug) {
        const cid = String(connectorId ?? "").trim();
        if (cid.length === 0)
            return;
        const next = Object.assign({}, pendingReauthTierById || ({}));
        const cleanTier = String(tierSlug ?? "").trim();
        if (cleanTier.length > 0)
            next[cid] = cleanTier;
        else
            delete next[cid];
        pendingReauthTierById = next;
    }

    function _scopeLabelForTier(tierRaw, isConn) {
        if (!isConn)
            return "Not connected";
        const t = String(tierRaw ?? "").trim();
        if (t === "draft_only")
            return "Draft only";
        if (t === "ask_before_send")
            return "Ask before send";
        if (t === "read_and_add")
            return "Read & add";
        if (t === "read_only" || t.length === 0)
            return "Read only";
        return t;
    }

    function _ensureWorkerGroupBlock() {
        if (workerModel.workers.count <= 0)
            return;
        const m = streamModel.blocks;
        for (let i = 0; i < m.count; i++) {
            const b = m.get(i);
            if (b && String(b.blockKind) === "worker_group")
                return;
        }
        streamModel.upsertBlock({
            blockId: "worker_group_live",
            blockKind: "worker_group",
            title: "Parallel workers",
            payload: { title: "Parallel workers" }
        }, true);
    }

    function _humanDriftReason(raw) {
        const r = String(raw ?? "").trim().toLowerCase();
        if (r === "anchor_missing")
            return "Expected control was not found";
        if (r === "anchor_ambiguous")
            return "Multiple matching controls found";
        if (r === "url_mismatch" || r === "origin_mismatch")
            return "Page address changed";
        if (r === "target_changed")
            return "Page content changed";
        if (r.length > 0 && r.indexOf("_") < 0)
            return String(raw).trim();
        return "Page changed";
    }

    function _routineTitleForId(rid) {
        const id = String(rid ?? "").trim();
        if (id.length === 0)
            return "";
        for (let i = 0; i < routines.count; i++) {
            const row = routines.get(i);
            if (row && String(row.entityId ?? "") === id) {
                const t = String(row.title ?? "").trim();
                if (t.length > 0 && t.indexOf("rt_") !== 0)
                    return t;
            }
        }
        return "";
    }

    function _recordConnectorMeta(cid, scopeText, tierRaw, tiers, isConn) {
        if (!cid || cid.length === 0)
            return;
        const next = Object.assign({}, connectorMetaById || ({}));
        const prev = next[cid] && typeof next[cid] === "object" ? next[cid] : ({});
        next[cid] = {
            connector_id: cid,
            scope_label: scopeText,
            tier: tierRaw !== undefined ? String(tierRaw) : String(prev.tier ?? ""),
            permission_tiers: Array.isArray(tiers) ? tiers.slice() : (Array.isArray(prev.permission_tiers) ? prev.permission_tiers.slice() : []),
            connected: isConn
        };
        connectorMetaById = next;
    }

    function _syncConnectionScopeStage(cid, scopeLabel) {
        if (!stageStack.current)
            return;
        const k = String(stageStack.current.kind ?? "");
        if (k !== "connection_scope" && k !== "connection" && k !== "scope")
            return;
        const curProps = stageStack.current.props && typeof stageStack.current.props === "object"
            ? stageStack.current.props
            : ({});
        if (String(curProps.connectorId ?? "") !== cid)
            return;
        stageStack.replace({
            kind: k,
            title: stageStack.current.title,
            subtitle: stageStack.current.subtitle,
            props: Object.assign({}, curProps, { currentScope: scopeLabel }),
            yourTurnEdge: Boolean(stageStack.current.yourTurnEdge)
        });
    }

    function _rebuildConnections() {
        connectionsModel.applyConnections(_hydratedNative.concat(_hydratedAccounts, _hydratedApps));
    }

    function _setNativeConnectorState(cid, isConn, scopeLabel) {
        const targetId = String(cid ?? "").trim();
        if (targetId.length === 0 || !Array.isArray(_hydratedNative) || _hydratedNative.length === 0)
            return;
        let changed = false;
        const next = [];
        for (let i = 0; i < _hydratedNative.length; i++) {
            const cur = _hydratedNative[i];
            if (cur && String(cur.connector_id ?? "") === targetId) {
                const nextScope = String(scopeLabel ?? (isConn ? "Active" : "Not running"));
                const nextConn = Boolean(isConn);
                if (cur.connected !== nextConn || cur.scope_label !== nextScope)
                    changed = true;
                next.push(Object.assign({}, cur, { connected: nextConn, scope_label: nextScope }));
            } else {
                next.push(cur);
            }
        }
        if (changed) {
            _hydratedNative = next;
            _rebuildConnections();
        }
    }

    function _upsertNeed(item) {
        const norm = _normalizeRowItem(item, "need");
        const st = String(norm.state ?? "").trim().toLowerCase();
        if (_isInterruptedState(st) || _isExcludedFromNeeds(st)) {
            _removeNeed(norm.entityId);
            if (_isInterruptedState(st) && !_dismissedInterruptedIds[norm.taskId || norm.entityId])
                _upsertInterrupted(norm);
            return;
        }
        const next = [];
        let replaced = false;
        for (let i = 0; i < _hydratedNeeds.length; i++) {
            if (_hydratedNeeds[i].entityId === norm.entityId) {
                next.push(norm);
                replaced = true;
            } else {
                next.push(_hydratedNeeds[i]);
            }
        }
        if (!replaced)
            next.push(norm);
        _hydratedNeeds = next;
        _syncFilteredNeedsAndInterrupted();
    }

    function _removeNeed(entityId) {
        const eid = String(entityId ?? "").trim();
        if (eid.length === 0)
            return;
        const next = _hydratedNeeds.filter(it => it && String(it.entityId ?? "") !== eid && String(it.taskId ?? "") !== eid);
        if (next.length !== _hydratedNeeds.length) {
            _hydratedNeeds = next;
            _syncFilteredNeedsAndInterrupted();
        }
    }

    function _upsertInterrupted(item) {
        const norm = _normalizeRowItem(item, "int");
        const tid = String(norm.taskId || norm.entityId || "").trim();
        if (tid.length === 0 || _dismissedInterruptedIds[tid])
            return;
        const next = [];
        let replaced = false;
        for (let i = 0; i < _hydratedInterrupted.length; i++) {
            if (_hydratedInterrupted[i].entityId === norm.entityId || _hydratedInterrupted[i].taskId === tid) {
                next.push(norm);
                replaced = true;
            } else {
                next.push(_hydratedInterrupted[i]);
            }
        }
        if (!replaced)
            next.push(norm);
        _hydratedInterrupted = next;
        _syncFilteredNeedsAndInterrupted();
    }

    function _removeInterrupted(entityId) {
        const eid = String(entityId ?? "").trim();
        if (eid.length === 0)
            return;
        const next = _hydratedInterrupted.filter(it => it && String(it.entityId ?? "") !== eid && String(it.taskId ?? "") !== eid);
        if (next.length !== _hydratedInterrupted.length) {
            _hydratedInterrupted = next;
            _syncFilteredNeedsAndInterrupted();
        }
    }

    function _upsertUpcomingEvent(item) {
        const norm = _normalizeRowItem(item, "upcoming");
        const next = [];
        let replaced = false;
        for (let i = 0; i < _hydratedUpcoming.length; i++) {
            if (_hydratedUpcoming[i].entityId === norm.entityId) {
                next.push(norm);
                replaced = true;
            } else {
                next.push(_hydratedUpcoming[i]);
            }
        }
        if (!replaced)
            next.push(norm);
        _hydratedUpcoming = next;
        _syncSimpleList(upcomingEvents, _hydratedUpcoming, "entityId", it => it);
    }

    property bool _resolvedExplicitFolder: false
    function _pickWalledAgent(acc) {
        if (!acc) return "";
        const walled = Array.isArray(acc.walledReadyAgents) ? acc.walledReadyAgents : [];
        if (walled.length > 0) {
            for (const pref of ["antigravity", "claude", "codex", "opencode"]) {
                if (walled.includes(pref)) return pref;
            }
            return String(walled[0]);
        }
        const ready = Array.isArray(acc.readyAgents) ? acc.readyAgents : [];
        return ready.length > 0 ? String(ready[0]) : "";
    }
    function _syncWalledSelection() {
        const acc = store.accountsModel;
        if (!acc || !acc.available || store._userPickedAgent)
            return;
        const walled = Array.isArray(acc.walledReadyAgents) ? acc.walledReadyAgents : [];
        const ready = Array.isArray(acc.readyAgents) ? acc.readyAgents : [];
        if (walled.length === 0 && ready.length === 0)
            return;
        if (store.activeAgent.length === 0) {
            store.resolveDefaultsFromAccounts(false);
            return;
        }
        const curOk = (typeof acc.isAccountWalledReady === "function")
            ? acc.isAccountWalledReady(store.activeAgent, store.activeAccount)
            : ready.includes(store.activeAgent);
        if (!curOk) {
            // If this agent has a walledReady secondary/key account, switch to it cleanly.
            const altAcct = (typeof acc.walledAccountFor === "function") ? acc.walledAccountFor(store.activeAgent) : null;
            if (altAcct && altAcct.id) {
                store.activeAccount = String(altAcct.id);
                if (typeof acc.catalog === "function")
                    acc.catalog(store.activeAgent, store.activeAccount, String(store.workingDir || store.home || ""));
                return;
            }
            if (!store._resolvedExplicitFolder && walled.length > 0) {
                const picked = store._pickWalledAgent(acc);
                const pickedAcct = (typeof acc.walledAccountFor === "function") ? acc.walledAccountFor(picked) : null;
                store.activeAgent = picked;
                store.activeAccount = pickedAcct && !pickedAcct.default ? String(pickedAcct.id ?? "") : "";
                store.activeModel = "";
                store.activeEffort = "";
                if (typeof acc.catalog === "function")
                    acc.catalog(picked, store.activeAccount, String(store.workingDir || store.home || ""));
            }
        }
    }
    property Connections _accountsConn: Connections {
        target: store.accountsModel
        ignoreUnknownSignals: true
        function onAvailableChanged() {
            if (store.accountsModel && store.accountsModel.available)
                store.resolveDefaultsFromAccounts(false);
        }
        function onReadyAgentsChanged() { store._syncWalledSelection(); }
        function onWalledReadyAgentsChanged() { store._syncWalledSelection(); }
    }

    function resolveDefaultsFromAccounts(force) {
        const acc = store.accountsModel;
        if (!acc || !acc.available)
            return;
        if (!force && store._resolvedDefaultsOnce && store.activeAgent.length > 0)
            return;
        store._resolvedDefaultsOnce = true;
        const dir = String(store.workingDir || store.home || "").trim();
        acc.resolve(dir, "", r => {
            if (!r || store._userPickedAgent)
                return;
            let resolvedAgent = String(r.agent ?? "").trim();
            let resolvedAcct = (r.account !== undefined) ? String(r.account ?? "").trim() : "";
            const keptExplicit = String(r.from?.agent ?? "").startsWith("folder:");
            store._resolvedExplicitFolder = keptExplicit;
            const walledList = Array.isArray(acc.walledReadyAgents) ? acc.walledReadyAgents : [];
            const readyList = Array.isArray(acc.readyAgents) ? acc.readyAgents : [];
            const resolvedWalled = resolvedAgent.length > 0
                && (typeof acc.isAccountWalledReady === "function"
                    ? acc.isAccountWalledReady(resolvedAgent, resolvedAcct)
                    : readyList.includes(resolvedAgent));
            if (!resolvedWalled) {
                const altAcct = (resolvedAgent.length > 0 && typeof acc.walledAccountFor === "function")
                    ? acc.walledAccountFor(resolvedAgent)
                    : null;
                if (altAcct && altAcct.id) {
                    store.activeAgent = resolvedAgent;
                    store.activeAccount = altAcct.default ? "" : String(altAcct.id);
                } else if (walledList.length > 0) {
                    resolvedAgent = store._pickWalledAgent(acc);
                    const pickedAcct = (typeof acc.walledAccountFor === "function") ? acc.walledAccountFor(resolvedAgent) : null;
                    store.activeAgent = resolvedAgent;
                    store.activeAccount = pickedAcct && !pickedAcct.default ? String(pickedAcct.id ?? "") : "";
                    if (!store._userPickedRunOpts) {
                        store.activeModel = "";
                        store.activeEffort = "";
                        if (typeof r.mode === "string" && r.mode.length > 0) {
                            store.permissionMode = r.mode;
                            store.assistantPlanMode = (r.mode === "plan");
                        }
                    }
                } else if (resolvedAgent.length > 0) {
                    store.activeAgent = resolvedAgent;
                    store.activeAccount = resolvedAcct;
                } else if (readyList.length > 0) {
                    store.activeAgent = String(readyList[0]);
                }
            } else {
                store.activeAgent = resolvedAgent;
                store.activeAccount = resolvedAcct;
                if (!store._userPickedRunOpts) {
                    if (r.model !== undefined)
                        store.activeModel = String(r.model ?? "").trim();
                    if (r.effort !== undefined)
                        store.activeEffort = String(r.effort ?? "").trim();
                    if (typeof r.mode === "string" && r.mode.length > 0) {
                        store.permissionMode = r.mode;
                        store.assistantPlanMode = (r.mode === "plan");
                    }
                }
            }
            if (store.activeAgent.length > 0 && typeof acc.catalog === "function")
                acc.catalog(store.activeAgent, store.activeAccount, dir);
        });
    }

    function hydrateFromHost() {
        if (!hostBridge || typeof hostBridge.request !== "function")
            return;
        commandDispatched("task_sm_list", {});
        commandDispatched("routine_list", {});
        commandDispatched("connector_list", {});
        commandDispatched("app_list", {});
        commandDispatched("memory_list", {});
        resolveDefaultsFromAccounts(false);
    }

    function hydrateFromPraxis() {
        if (!praxisBridge || typeof praxisBridge.request !== "function")
            return;
        // Never fabricate Mail or Calendar as Active before their live provider responds.
        _hydratedNative = [
            { connector_id: "tacit.files", layer: "native", icon: "folder", name: "Files", subtitle: "Local folders & documents", scope_label: "Active", connected: true },
            { connector_id: "tacit.mail", layer: "native", icon: "mail", name: "Mail", subtitle: "Inbox, drafts & sender checks", scope_label: "Not running", connected: false },
            { connector_id: "tacit.calendar", layer: "native", icon: "calendar_today", name: "Calendar", subtitle: "Local schedule & reminders", scope_label: "Not running", connected: false },
            { connector_id: "tacit.thyris", layer: "native", icon: "language", name: "Browser", subtitle: "Web pages & saved sign-ins", scope_label: "Active", connected: true }
        ];
        _rebuildConnections();
        commandDispatched("lens_query", { app: "tacit.mail", limit: 15 });
        commandDispatched("lens_query", { app: "tacit.calendar", limit: 15 });
        commandDispatched("vault_list_meta", {});
    }

    function hydrateFromDaemons() {
        hydrateFromHost();
        hydrateFromPraxis();
    }

    function undoRun(runId, stopFirst) {
        const rid = String(runId ?? "");
        if (rid.length === 0)
            return false;
        commandDispatched("undo", { run: rid, stop_first: Boolean(stopFirst) });
        return true;
    }

    function _humanizeError(rawMessage, ended) {
        const endStr = String(ended ?? "").trim();
        if (endStr === "oom" || endStr === "memoryLimit")
            return "Stopped because memory ran low.";
        const raw = String(rawMessage ?? "").trim();
        if (raw.length === 0)
            return "Something went wrong. Please try again.";
        if (/^(crashed|exited|terminated|killed|eof)$/i.test(raw)
                || /antigravity\s+acp\s+has\s+stopped|acp\s+has\s+stopped/i.test(raw))
            return "The assistant session stopped unexpectedly. Send your message again to continue.";
        if (/lost\s+connection\s+to\s+praxisd|disconnected/i.test(raw))
            return "Reconnecting to assistant service...";
        if (/no\s+such\s+session/i.test(raw))
            return "The previous session ended. Send your message again to continue.";
        if (/this\s+op\s+needs\s+an\s+id/i.test(raw))
            return "Could not send right now. Please try again.";
        if (/unknown\s+op/i.test(raw))
            return "That action isn't available right now.";
        if (/image_path.*required/i.test(raw))
            return "Select or drop an image first.";
        if (/failed\s+to\s+connect\s+to\s+\S*\s*socket|\bgrammad\b|\bcalendard\b|\(os error 2\)|connection refused/i.test(raw))
            return "That app isn't running right now.";
        return raw
            .replace(/\bpraxisd\b/gi, "assistant service")
            .replace(/\bagent-host\b/gi, "assistant service")
            .replace(/\bantigravity\s+acp\b/gi, "assistant session");
    }

    function _cleanAssistantProse(raw) {
        let s = String(raw ?? "");
        if (s.indexOf("<tacit-view") >= 0) {
            s = s.replace(/<tacit-view\b[^>]*>[\s\S]*?<\/tacit-view>/gi, "");
            s = s.replace(/<tacit-view\b[^>]*>[\s\S]*$/gi, "");
        }
        return s.trim();
    }

    function _isSessionFatalError(rawMessage, evObj) {
        if (evObj && (evObj.disconnected === true || String(evObj.code ?? "") === "disconnected"))
            return true;
        const raw = String(rawMessage ?? "");
        return /no\s+such\s+session|acp\s+has\s+stopped|has\s+stopped|process\s+exited|session\s+closed|broken\s+pipe|\beof\b/i.test(raw);
    }

    function attachExternalFile(name, uri, isImage) {
        const cleanName = String(name ?? "").trim();
        const cleanUri = String(uri ?? "").trim();
        if (cleanName.length === 0 || cleanUri.length === 0)
            return;
        const next = Array.isArray(pendingAttachments) ? pendingAttachments.slice() : [];
        for (let i = 0; i < next.length; i++) {
            if (next[i] && next[i].uri === cleanUri && next[i].name === cleanName) {
                externalAttachmentAdded(cleanName, cleanUri, Boolean(isImage));
                return;
            }
        }
        next.push({ name: cleanName, uri: cleanUri, isImage: Boolean(isImage) });
        pendingAttachments = next;
        externalAttachmentAdded(cleanName, cleanUri, Boolean(isImage));
    }

    function requestScreenRegionCapture(source) {
        const src = String(source ?? "composer");
        actionHint = "";
        screenRegionCaptureRequested(src);
        if (praxisBridge && praxisBridge.connected && typeof praxisBridge.request === "function") {
            commandDispatched("run", {
                action: "tacit.system.lasso",
                values: {}
            });
            return true;
        }
        actionHint = "Screen region picker is unavailable right now. Drop an image onto the box to attach it.";
        return false;
    }

    function setLocus(locusObj) {
        if (!locusObj || typeof locusObj !== "object") {
            inlineTellLocusObj = null;
            inlineTellLocusLabel = "";
            return;
        }
        inlineTellLocusObj = _plain(locusObj);
        inlineTellLocusLabel = String(locusObj.label ?? locusObj.title ?? locusObj.kind ?? "").trim();
    }

    function openInlineTell(locusOrLabel, anchorPt, anchorH, byKeyboard, quickChips) {
        let lbl = "";
        let chips = Array.isArray(quickChips) ? _plain(quickChips) : [];
        if (locusOrLabel && typeof locusOrLabel === "object") {
            inlineTellLocusObj = _plain(locusOrLabel);
            lbl = String(locusOrLabel.label ?? locusOrLabel.title ?? locusOrLabel.kind ?? "").trim();
            if (chips.length === 0 && Array.isArray(locusOrLabel.quickChips))
                chips = _plain(locusOrLabel.quickChips);
        } else {
            lbl = String(locusOrLabel ?? "").trim();
        }
        const pt = (anchorPt !== undefined && anchorPt !== null) ? anchorPt : Qt.point(24, 64);
        const h = (typeof anchorH === "number" && anchorH > 0) ? anchorH : 24;
        const kb = Boolean(byKeyboard);
        inlineTellAnchorPt = pt;
        inlineTellAnchorH = h;
        inlineTellByKeyboard = kb;
        inlineTellLocusLabel = lbl;
        inlineTellQuickChips = chips;
        inlineTellOpen = true;
        inlineTellRequested(pt, h, kb, lbl, chips);
    }

    function closeInlineTell() {
        if (!inlineTellOpen)
            return;
        inlineTellOpen = false;
        inlineTellClosed();
    }

    function submitScopedSteer(instruction) {
        const clean = String(instruction ?? "").trim();
        if (clean.length === 0)
            return false;
        const lbl = String(inlineTellLocusLabel ?? "").trim();
        const obj = (inlineTellLocusObj && typeof inlineTellLocusObj === "object") ? inlineTellLocusObj : null;
        const ctxParts = [];
        if (lbl.length > 0)
            ctxParts.push(lbl);
        if (obj) {
            const p = String(obj.path ?? obj.docPath ?? obj.filePath ?? obj.uri ?? "").trim();
            if (p.length > 0 && p !== lbl)
                ctxParts.push("path: " + p);
            if (obj.page !== undefined && obj.page !== null && String(obj.page).length > 0)
                ctxParts.push("page " + String(obj.page));
            if (obj.row !== undefined && obj.row !== null && obj.col !== undefined && obj.col !== null)
                ctxParts.push("row " + String(obj.row) + ", col " + String(obj.col));
            else if (obj.row !== undefined && obj.row !== null)
                ctxParts.push("row " + String(obj.row));
            else if (obj.cell && String(obj.cell).trim().length > 0)
                ctxParts.push("cell " + String(obj.cell).trim());
            else if (obj.range && String(obj.range).trim().length > 0)
                ctxParts.push("range " + String(obj.range).trim());
            if (obj.coords && typeof obj.coords === "object") {
                const cx = obj.coords.x !== undefined ? Math.round(Number(obj.coords.x)) : null;
                const cy = obj.coords.y !== undefined ? Math.round(Number(obj.coords.y)) : null;
                if (cx !== null && cy !== null && Number.isFinite(cx) && Number.isFinite(cy))
                    ctxParts.push("at (" + cx + ", " + cy + ")");
            } else if (obj.rect && typeof obj.rect === "object") {
                const rx = Math.round(Number(obj.rect.x ?? 0));
                const ry = Math.round(Number(obj.rect.y ?? 0));
                const rw = Math.round(Number(obj.rect.w ?? obj.rect.width ?? 0));
                const rh = Math.round(Number(obj.rect.h ?? obj.rect.height ?? 0));
                if (rw > 0 && rh > 0)
                    ctxParts.push("region (" + rx + "," + ry + " " + rw + "x" + rh + ")");
            }
            const sel = String(obj.selection ?? obj.selectedText ?? obj.excerpt ?? "").trim();
            if (sel.length > 0) {
                const shortSel = sel.length > 180 ? (sel.slice(0, 177) + "…") : sel;
                ctxParts.push("selection: \"" + shortSel.replace(/\s+/g, " ") + "\"");
            }
        }
        const prompt = ctxParts.length > 0 ? ("[" + ctxParts.join(" · ") + "] " + clean) : clean;
        return submitComposer(prompt);
    }

    function submitInlineTell(instruction) {
        inlineTellOpen = false;
        return submitScopedSteer(instruction);
    }

    function pushUnifiedUndo(entry) {
        if (!entry || typeof entry !== "object")
            return;
        const next = Array.isArray(unifiedUndoStack) ? unifiedUndoStack.slice() : [];
        // Preserve callable undoFn (JSON round-trip would strip functions).
        const kept = Object.assign({}, entry);
        next.push(kept);
        while (next.length > 32)
            next.shift();
        unifiedUndoStack = next;
    }

    function popUnifiedUndo() {
        const cur = Array.isArray(unifiedUndoStack) ? unifiedUndoStack.slice() : [];
        if (cur.length === 0)
            return false;
        const entry = cur.pop();
        unifiedUndoStack = cur;
        if (!entry || typeof entry !== "object")
            return false;
        if (typeof entry.undoFn === "function") {
            try { entry.undoFn(); } catch (e) {}
            return true;
        }
        const op = String(entry.op ?? "");
        if (op === "doc_restore") {
            const path = String(entry.path ?? entry.docPath ?? "").trim();
            const rawContent = entry.prevContent !== undefined ? entry.prevContent
                : (entry.content !== undefined ? entry.content : entry.markdown);
            if (path.length === 0 || rawContent === undefined || rawContent === null) {
                actionHint = "Could not restore previous document state; the file was left unchanged.";
                return false;
            }
            const content = String(rawContent);
            if (hostBridge && hostBridge.connected && typeof hostBridge.request === "function") {
                const req = {
                    op: "file_write",
                    path: path,
                    content: content,
                    create_dirs: true,
                    actor: "you",
                    label: String(entry.label ?? "Undo document edit")
                };
                if (Number(entry.expectedMtime ?? 0) > 0)
                    req.expected_mtime = Number(entry.expectedMtime);
                else
                    req.force = true;
                hostBridge.request(req, r => {
                    if (r && (r.ev === "file_written" || r.ok === true)) {
                        docContentPatched(path, content, Number(r.mtime ?? 0));
                        actionHint = "Undid document change.";
                    } else {
                        actionHint = _humanizeError((r && (r.message || r.code)) || "Could not restore previous document state.");
                    }
                });
                return true;
            }
            docContentPatched(path, content, 0);
            return true;
        }
        if (op === "undo_fs") {
            const sid = String(entry.sessionId ?? entry.session ?? activeSessionId ?? "").trim();
            const turn = Number(entry.turn ?? entry.turnId ?? 0);
            if (hostBridge && hostBridge.connected && typeof hostBridge.request === "function") {
                const req = { op: "undo_fs", turn: turn };
                if (sid.length > 0)
                    req.id = sid;
                if (entry.moves && Array.isArray(entry.moves))
                    req.moves = entry.moves;
                hostBridge.request(req, r => {
                    if (r && r.ev !== "error" && r.ok !== false)
                        actionHint = "Undid file move.";
                    else
                        actionHint = _humanizeError((r && (r.message || r.code)) || "Could not undo file move.");
                });
                return true;
            }
            return false;
        }
        return false;
    }

    function saveStudioState(key, snap) {
        const k = String(key ?? "").trim();
        if (k.length === 0)
            return;
        // Mutate in-place without reassigning property so QML bindings (e.g. payloadProps) do not churn on every studio edit.
        if (!_studioStateByKey || typeof _studioStateByKey !== "object")
            _studioStateByKey = ({});
        _studioStateByKey[k] = _plain(snap ?? ({}));
    }

    function studioStateFor(key) {
        const k = String(key ?? "").trim();
        if (k.length === 0 || !_studioStateByKey)
            return null;
        return _studioStateByKey[k] || null;
    }

    function saveInstalledAppState(uuidVal, stateObj) {
        const u = String(uuidVal ?? "").trim();
        if (u.length === 0)
            return false;
        commandDispatched("app_save_state", {
            uuid: u,
            state: _plain(stateObj ?? ({}))
        });
        return true;
    }

    function saveDraftForTask(tid, textVal, attsVal) {
        const key = String(tid ?? "").trim() || "__new__";
        const next = Object.assign({}, _draftByTask || ({}));
        const cleanText = String(textVal ?? "");
        const cleanAtts = Array.isArray(attsVal) ? _plain(attsVal) : [];
        if (cleanText.length === 0 && cleanAtts.length === 0)
            delete next[key];
        else
            next[key] = { text: cleanText, attachments: cleanAtts };
        _draftByTask = next;
    }

    function draftForTask(tid) {
        const key = String(tid ?? "").trim() || "__new__";
        return (_draftByTask && _draftByTask[key]) ? _draftByTask[key] : { text: "", attachments: [] };
    }

    function agentCapsFor(agentId) {
        const aid = String(agentId ?? activeAgent ?? "").trim();
        if (activeSessionId.length > 0 && hostBridge && hostBridge.live && hostBridge.live[activeSessionId] && hostBridge.live[activeSessionId].caps)
            return hostBridge.live[activeSessionId].caps;
        if (hostBridge && hostBridge.agents && typeof hostBridge.agents === "object" && !Array.isArray(hostBridge.agents) && hostBridge.agents[aid] && hostBridge.agents[aid].caps)
            return hostBridge.agents[aid].caps;
        return null;
    }

    function openInstalledApp(appId, titleHint) {
        const aid = String(appId ?? "").trim();
        if (aid.length === 0)
            return false;
        commandDispatched("app_open", { id: aid, app_id: aid, uuid: aid, title: String(titleHint ?? "") });
        return true;
    }

    function pauseRoutine(routineId) {
        const rid = String(routineId ?? "").trim();
        if (rid.length === 0) return false;
        commandDispatched("routine_pause", { routine_id: rid });
        return true;
    }

    function resumeRoutine(routineId) {
        const rid = String(routineId ?? "").trim();
        if (rid.length === 0) return false;
        commandDispatched("routine_resume", { routine_id: rid });
        return true;
    }

    function deleteRoutine(routineId) {
        const rid = String(routineId ?? "").trim();
        if (rid.length === 0) return false;
        commandDispatched("routine_delete", { routine_id: rid });
        return true;
    }

    function recordUserEditDelta(delta) {
        lastUserEditDelta = delta ? _plain(delta) : null;
    }

    function addAttachedPaths(paths) {
        const list = Array.isArray(paths) ? paths : [];
        for (let i = 0; i < list.length; i++) {
            const clean = String(list[i] ?? "").trim().replace(/^file:\/\//i, "");
            if (clean.length === 0)
                continue;
            const base = clean.split("/").filter(s => s.length > 0).pop() || clean;
            const uri = clean.startsWith("/") ? ("file://" + clean) : clean;
            const isImg = /\.(png|jpe?g|webp|gif)$/i.test(base);
            attachExternalFile(base, uri, isImg);
        }
    }

    function openPanelFiles(path, title, mode, push) {
        const clean = String(path ?? "").trim() || home;
        const base = clean.split("/").filter(s => s.length > 0).pop() || "Files";
        const modeStr = String(mode ?? "list");
        openStage("files_batch", String(title ?? "").trim() || base, clean, {
            _push: push === true,
            view: { kind: "files", path: clean, title: String(title ?? "").trim() || base, mode: modeStr, view: modeStr }
        });
    }

    function _isPeekableBinaryPath(pathStr) {
        const p = String(pathStr ?? "").trim();
        return /\.(docx?|xlsx?|pptx?|odt|ods|odp|pdf|csv|tsv|png|jpe?g|webp|gif|bmp|avif|mp3|wav|ogg|m4a|mp4|webm|zip|tar|gz)$/i.test(p);
    }

    function _cleanUserPrompt(raw) {
        const s = String(raw ?? "").trim();
        if (s.length === 0)
            return "";
        const hasPreamble = s.indexOf("<tacit-view>") >= 0
            || s.indexOf("tacit.thyris") >= 0
            || s.indexOf("You are Tacit Assistant") >= 0
            || s.indexOf("Tacit OS Assistant") >= 0;
        if (hasPreamble) {
            const idx = s.lastIndexOf("\nRequest:\n");
            if (idx >= 0) {
                const tail = s.slice(idx + "\nRequest:\n".length).trim();
                if (tail.length > 0)
                    return tail;
            }
        }
        return s;
    }

    function requestFilePicker() {
        filePickerRequested();
    }

    function openPanelDocument(path, title, line, forceStudio, push) {
        const clean = String(path ?? "").trim().replace(/^file:\/\//i, "");
        const base = clean.split("/").filter(s => s.length > 0).pop() || "Document";
        const heading = String(title ?? "").trim() || base;
        const doStudio = forceStudio === true;
        const doPush = push === true || (doStudio && stageStack.open && stageStack.current && String(stageStack.current.kind ?? "") === "files_batch");
        if (clean.length > 0) {
            if (doStudio) {
                if (/\.(csv|tsv|xlsx?|ods)$/i.test(clean)) {
                    openStage("sheet_chart", heading, clean, {
                        _push: doPush,
                        view: { kind: "table", path: clean, title: heading }
                    });
                    return;
                }
                if (/\.pdf$/i.test(clean)) {
                    openStage("media_pdf", heading, clean, {
                        _push: doPush,
                        view: { kind: "pdf", path: clean, title: heading }
                    });
                    return;
                }
                if (/\.(png|jpe?g|webp|gif|bmp|avif|svg)$/i.test(clean)) {
                    openStage("media_pdf", heading, clean, {
                        _push: doPush,
                        view: { kind: "image", path: clean, title: heading }
                    });
                    return;
                }
                if (/\.(md|markdown|txt|log|json|ya?ml|toml|ini|cfg|conf|sh|py|js|mjs|ts|tsx|jsx|qml|rs|go|c|cpp|h|hpp|html?|css|xml|sql)$/i.test(clean)) {
                    openStage("rich_doc", heading, clean, {
                        _push: doPush,
                        docPath: clean,
                        docTitle: heading,
                        view: { kind: "document", path: clean, title: heading, line: Number(line ?? 0) }
                    });
                    return;
                }
            }
            if (_isPeekableBinaryPath(clean)) {
                peekObject({
                    uri: clean.indexOf("file://") === 0 ? clean : ("file://" + clean),
                    display_name: heading
                });
                return;
            }
        }
        openStage("rich_doc", heading, clean, {
            _push: doPush,
            docPath: clean,
            docTitle: heading,
            view: { kind: "document", path: clean, title: heading, line: Number(line ?? 0) }
        });
    }

    function requestAudioBriefing(turnId, text) {
        const raw = String(text ?? "").trim();
        if (raw.length === 0)
            return false;
        const plain = raw
            .replace(/```[\s\S]*?```/g, " ")
            .replace(/`([^`]+)`/g, "$1")
            .replace(/\[([^\]]+)\]\([^)]+\)/g, "$1")
            .replace(/[*_~#>|]+/g, " ")
            .replace(/\s+/g, " ")
            .trim()
            .slice(0, 4000);
        if (plain.length === 0)
            return false;
        _pendingAudioBriefingTurnId = String(turnId ?? "").trim();
        actionHint = "Preparing audio summary…";
        commandDispatched("audio_briefing", {
            text: plain,
            task_id: activeTaskId || "",
            turn_id: _pendingAudioBriefingTurnId
        });
        return true;
    }

    function startTeachTask(mode) {
        const m = String(mode ?? "schedule").trim().toLowerCase();
        if (m === "browser" || m === "record") {
            const tabId = (activeBrowserLease && activeBrowserLease.tabId) ? String(activeBrowserLease.tabId) : "default";
            if (!stageStack.open || !stageStack.current || String(stageStack.current.kind ?? "") !== "browser") {
                openStage("browser", "Teach a browser task", "", {
                    allowedOrigin: activeBrowserLease ? String(activeBrowserLease.allowedOrigin ?? "") : "",
                    pagePath: activeBrowserLease ? String(activeBrowserLease.pagePath ?? "") : "",
                    state: "your_turn",
                    yourTurnEdge: true
                });
            }
            actionHint = "Starting step recording…";
            commandDispatched("routine_record_start", {
                target_kind: "tacit_web",
                tab_id: tabId,
                title: "New routine"
            });
            return true;
        }
        startNewAsk();
        const starter = "Every weekday at 9am, check ";
        draftRestoreRequested(starter, []);
        teachTaskPromptRequested(starter);
        actionHint = "Describe what should run and when — Assistant will save it as a routine.";
        return true;
    }

    function approveCurrentPlan() {
        planModeExitOffered = false;
        if (permissionMode === "plan" || assistantPlanMode)
            setPermissionMode("auto", false);
        return submitComposer("Proceed with the plan.");
    }

    function keepPlanningCurrentPlan() {
        planModeExitOffered = false;
        actionHint = "Staying in plan mode — say what you want to change.";
        return true;
    }

    function _updateActivePlanFromTool(toolName, inputObj, resultText) {
        const raw = String(toolName ?? "").trim();
        if (raw.length === 0)
            return;
        const cleanName = raw.replace(/^mcp__[^_]+__(?:[0-9a-f]{6,16}_)?/i, "").replace(/^mcp_[^_]+_(?:[0-9a-f]{6,16}_)?/i, "");
        const low = cleanName.toLowerCase();
        if (low !== "todowrite" && low !== "taskcreate" && low !== "taskupdate" && low !== "update_plan")
            return;
        const inp = (inputObj && typeof inputObj === "object") ? inputObj : ({});
        const prevList = (activePlan && Array.isArray(activePlan.steps)) ? activePlan.steps.map(s => Object.assign({}, s)) : [];
        let list = prevList;
        const nowMs = Date.now();
        if (low === "todowrite") {
            const todos = Array.isArray(inp.todos) ? inp.todos : [];
            const prevActive = prevList.find(s => s && s.status === "in_progress") || null;
            list = todos.map((td, idx) => {
                const subj = String(td?.content ?? td?.subject ?? td?.title ?? "").trim();
                const st = String(td?.status ?? "pending").trim().toLowerCase();
                return {
                    id: String(td?.id ?? ("t" + idx)),
                    subject: subj,
                    active: String(td?.activeForm ?? td?.active ?? "").trim(),
                    status: st,
                    since: st === "in_progress" ? (prevActive && prevActive.subject === subj ? prevActive.since : nowMs) : 0
                };
            }).filter(s => s.subject.length > 0 && s.status !== "deleted");
        } else if (low === "update_plan") {
            const stepsArr = Array.isArray(inp.plan) ? inp.plan : (Array.isArray(inp.steps) ? inp.steps : []);
            const prevActive = prevList.find(s => s && s.status === "in_progress") || null;
            list = stepsArr.map((stObj, idx) => {
                const subj = String(stObj?.step ?? stObj?.subject ?? stObj?.content ?? stObj?.title ?? "").trim();
                const rawSt = String(stObj?.status ?? "pending").trim().toLowerCase();
                const normSt = (rawSt === "done" || rawSt === "completed") ? "completed"
                    : ((rawSt === "in_progress" || rawSt === "running" || rawSt === "active") ? "in_progress" : "pending");
                return {
                    id: String(stObj?.id ?? ("p" + idx)),
                    subject: subj,
                    active: String(stObj?.activeForm ?? stObj?.active ?? "").trim(),
                    status: normSt,
                    since: normSt === "in_progress" ? (prevActive && prevActive.subject === subj ? prevActive.since : nowMs) : 0
                };
            }).filter(s => s.subject.length > 0);
        } else if (low === "taskcreate") {
            const m = /Task #(\d+)/.exec(String(resultText ?? ""));
            const subj = String(inp.subject ?? inp.content ?? inp.title ?? "").trim();
            if (subj.length > 0) {
                const tid = m ? m[1] : String(inp.id ?? ("new" + list.length));
                const existing = list.find(s => s && s.id === tid);
                if (!existing) {
                    list.push({
                        id: tid,
                        subject: subj,
                        active: String(inp.activeForm ?? inp.active ?? "").trim(),
                        status: "pending",
                        since: 0
                    });
                }
            }
        } else if (low === "taskupdate") {
            const tid = String(inp.taskId ?? inp.id ?? "").trim();
            for (let i = 0; i < list.length; i++) {
                if (list[i] && String(list[i].id) === tid) {
                    const nextSt = inp.status ? String(inp.status).trim().toLowerCase() : list[i].status;
                    if (nextSt === "in_progress" && list[i].status !== "in_progress")
                        list[i].since = nowMs;
                    list[i].status = nextSt;
                    if (inp.subject)
                        list[i].subject = String(inp.subject).trim();
                    if (inp.activeForm || inp.active)
                        list[i].active = String(inp.activeForm ?? inp.active).trim();
                    break;
                }
            }
            list = list.filter(s => s && s.status !== "deleted");
        }
        if (list.length > 0) {
            activePlan = {
                steps: list,
                tasks: list,
                touched: nowMs
            };
        } else {
            activePlan = null;
        }
    }

    function openPanelFromSpec(spec, session, push) {
        const s = (spec && typeof spec === "object") ? _plain(spec) : ({});
        const k = String(s.kind ?? "").trim().toLowerCase();
        const p = String(s.path ?? "").trim();
        const base = p.split("/").filter(seg => seg.length > 0).pop() || "";
        const heading = String(s.title ?? "").trim() || base || "Workspace";
        if (k === "files" || k === "files_batch" || k === "batch_files") {
            const viewSpec = Object.assign({ kind: "files" }, s);
            if (!viewSpec.view && viewSpec.mode)
                viewSpec.view = viewSpec.mode;
            openStage("files_batch", heading, p, { _push: push === true, view: viewSpec });
        } else if (k === "table" || k === "sheet" || k === "sheet_chart") {
            openStage("sheet_chart", heading, p, { _push: push === true, view: Object.assign({ kind: "table" }, s) });
        } else if (k === "image" || k === "pdf" || k === "media" || k === "media_pdf" || k === "pdf_studio") {
            const isPdf = k === "pdf" || k === "pdf_studio" || /\.pdf$/i.test(p);
            openStage("media_pdf", heading, p, {
                _push: push === true,
                view: Object.assign({ kind: isPdf ? "pdf" : "image" }, s)
            });
        } else if (k === "document" || k === "doc" || k === "rich_doc" || k === "doc_editor") {
            const inlineMd = String(s.markdown ?? s.content ?? "").trim();
            if (p.length > 0 && inlineMd.length === 0 && _isPeekableBinaryPath(p)) {
                peekObject({
                    uri: p.indexOf("file://") === 0 ? p : ("file://" + p),
                    display_name: heading
                });
            } else {
                openStage("rich_doc", heading, p, {
                    _push: push === true,
                    docPath: p,
                    docTitle: heading,
                    markdown: String(s.markdown ?? s.content ?? ""),
                    view: Object.assign({ kind: "document" }, s)
                });
            }
        } else if (k === "web" || k === "browser") {
            openStage("browser", heading, String(s.allowed_origin ?? s.url ?? ""), Object.assign({ _push: push === true }, s));
        } else if (p.length > 0) {
            peekObject({
                uri: p.indexOf("file://") === 0 ? p : ("file://" + p),
                display_name: heading
            });
        }
    }

    function sendWebUserInput(kind, payload) {
        const k = String(kind ?? "").trim();
        if (k !== "click" && k !== "type" && k !== "key" && k !== "scroll" && k !== "navigate" && k !== "back" && k !== "forward")
            return false;
        const p = (payload && typeof payload === "object") ? payload : ({});
        const lease = activeBrowserLease;
        const isNavAction = k === "navigate" || k === "back" || k === "forward";
        if (!isNavAction) {
            if (lease) {
                if (String(lease.state ?? "") !== "your_turn")
                    return false;
            } else if (String(p.state ?? "") !== "your_turn") {
                return false;
            }
        }
        const req = {
            kind: k,
            lease_id: String(p.lease_id ?? (lease ? lease.leaseId : "") ?? ""),
            tab_id: String(p.tab_id ?? (lease ? lease.tabId : "") ?? "")
        };
        if (k === "click") {
            req.x = Math.round(Number(p.x ?? 0));
            req.y = Math.round(Number(p.y ?? 0));
        } else if (k === "scroll") {
            req.x = Math.round(Number(p.x ?? 400));
            req.y = Math.round(Number(p.y ?? 300));
            req.dx = Math.round(Number(p.dx ?? 0));
            req.dy = Math.round(Number(p.dy ?? 0));
        } else if (k === "type") {
            const txt = String(p.text ?? "");
            if (txt.length === 0)
                return false;
            req.text = txt;
        } else if (k === "key") {
            const keyName = String(p.key ?? "");
            if (keyName.length === 0)
                return false;
            req.key = keyName;
        } else if (k === "navigate") {
            const navUrl = String(p.url ?? "").trim();
            if (navUrl.length === 0)
                return false;
            req.url = navUrl;
        }
        // STRICT PRIVACY: never log req.text, never write to streamModel or console.
        commandDispatched("web_user_input", req);
        return true;
    }

    function openAudioPath(pathStr) {
        const raw = String(pathStr ?? "").trim();
        if (raw.length === 0) {
            actionHint = "Audio file is not available yet.";
            return false;
        }
        let cleaned = raw.replace(/^file:\/\//i, "");
        if (cleaned.indexOf("\0") >= 0 || cleaned.indexOf("\\") >= 0)
            return false;
        const segs = cleaned.split("/");
        for (let i = 0; i < segs.length; i++) {
            if (segs[i] === "..")
                return false;
        }
        if (!cleaned.startsWith("/"))
            return false;
        const safeUri = "file://" + cleaned;
        return Qt.openUrlExternally(safeUri);
    }

    function buildA2uiSpec(appId, fallbackObj) {
        const aid = String(appId ?? "").trim();
        if (aid.length > 0 && _a2uiSpecById && _a2uiSpecById[aid])
            return _plain(_a2uiSpecById[aid]);
        const targetModel = aid.length > 0 ? a2uiModelFor(aid) : a2uiModel;
        const fb = (fallbackObj && typeof fallbackObj === "object") ? fallbackObj : ({});
        const titleStr = String(fb.title ?? fb.totalLabel ?? activeTaskTitle ?? "Custom App").trim() || "Custom App";
        const nodesOut = [];
        if (targetModel && targetModel.nodes && targetModel.nodes.count > 0) {
            for (let i = 0; i < targetModel.nodes.count; i++) {
                const row = targetModel.nodes.get(i);
                if (!row)
                    continue;
                const nid = String(row.nodeId ?? ("n_" + i));
                let nodeObj = targetModel.nodeData(nid);
                if (!nodeObj && row.payloadJson) {
                    try { nodeObj = JSON.parse(row.payloadJson); } catch (e) { nodeObj = null; }
                }
                const cloned = nodeObj && typeof nodeObj === "object"
                    ? _plain(nodeObj)
                    : { id: nid, type: String(row.nodeType ?? "EntityRow"), title: String(row.title ?? "") };
                if (!cloned.id)
                    cloned.id = nid;
                if (!cloned.type)
                    cloned.type = String(row.nodeType ?? "EntityRow");
                nodesOut.push(cloned);
            }
        } else if (Array.isArray(fb.sliders) && fb.sliders.length > 0) {
            nodesOut.push({
                id: aid || "calc_1",
                type: "SliderCalc",
                title: titleStr,
                sliders: _plain(fb.sliders),
                formula: fb.formula ? _plain(fb.formula) : null,
                totalLabel: String(fb.totalLabel ?? "Estimated total"),
                unit: String(fb.unit ?? "")
            });
        }
        return {
            title: titleStr,
            mode: "docked",
            nodes: nodesOut
        };
    }

    function _extractSheetRowsFromNodes(nodeList, vals, targetModel) {
        let headers = [];
        const rows = [];
        if (!Array.isArray(nodeList) || nodeList.length === 0)
            return { headers: headers, rows: rows };
        for (let i = 0; i < nodeList.length; i++) {
            const entry = nodeList[i];
            if (!entry || typeof entry !== "object")
                continue;
            const nid = String(entry.nodeId ?? entry.node_id ?? entry.id ?? ("n_" + i));
            const ntype = String(entry.nodeType ?? entry.type ?? "");
            const nodeObj = (entry.node && typeof entry.node === "object") ? entry.node : entry;
            if (ntype === "CompareTable" && Array.isArray(nodeObj.rows) && nodeObj.rows.length > 0) {
                const cols = Array.isArray(nodeObj.columns) ? nodeObj.columns : (Array.isArray(nodeObj.headers) ? nodeObj.headers : []);
                headers = cols.map(c => typeof c === "object" && c ? String(c.label ?? c.title ?? c.key ?? "") : String(c ?? ""));
                for (let r = 0; r < nodeObj.rows.length; r++) {
                    const rObj = nodeObj.rows[r];
                    if (Array.isArray(rObj)) {
                        rows.push(rObj.map(v => v === null || v === undefined ? "" : v));
                    } else if (rObj && typeof rObj === "object") {
                        if (Array.isArray(rObj.cells)) {
                            rows.push(rObj.cells.map(v => v === null || v === undefined ? "" : v));
                        } else if (cols.length > 0) {
                            const cells = [];
                            for (let c = 0; c < cols.length; c++) {
                                const ck = typeof cols[c] === "object" && cols[c] ? String(cols[c].key ?? cols[c].id ?? cols[c].label ?? "") : String(cols[c] ?? "");
                                cells.push(rObj[ck] !== undefined ? rObj[ck] : "");
                            }
                            rows.push(cells);
                        }
                    }
                }
                break;
            } else if (ntype === "SliderCalc") {
                headers = ["Item", "Value", "Unit"];
                const ctrls = Array.isArray(nodeObj.controls) ? nodeObj.controls : (Array.isArray(nodeObj.sliders) ? nodeObj.sliders : []);
                for (let c = 0; c < ctrls.length; c++) {
                    const sl = ctrls[c] || {};
                    const key = String(sl.id ?? sl.key ?? sl.name ?? ("slider_" + c));
                    const lbl = String(sl.label ?? sl.title ?? key);
                    const unitStr = String(sl.unit ?? "");
                    const defVal = sl.value !== undefined ? sl.value : (sl.default !== undefined ? sl.default : (sl.min ?? 0));
                    const localVal = targetModel ? targetModel.getLocal(nid, "sliders." + key, defVal) : defVal;
                    const curVal = vals[key] !== undefined ? vals[key] : localVal;
                    rows.push([lbl, curVal, unitStr]);
                }
                const compOut = (vals.computed_outputs && typeof vals.computed_outputs === "object")
                    ? vals.computed_outputs
                    : (targetModel ? targetModel.getLocal(nid, "computed_outputs", null) : null);
                const outputs = Array.isArray(nodeObj.outputs) ? nodeObj.outputs : [];
                if (outputs.length > 0) {
                    for (let o = 0; o < outputs.length; o++) {
                        const outSpec = outputs[o] || {};
                        const oid = String(outSpec.id ?? outSpec.key ?? "");
                        const olbl = String(outSpec.label ?? outSpec.title ?? oid);
                        const ounit = String(outSpec.unit ?? nodeObj.unit ?? "");
                        const oval = (vals[oid] !== undefined)
                            ? vals[oid]
                            : ((compOut && compOut[oid] !== undefined) ? compOut[oid] : (outSpec.value ?? ""));
                        rows.push([olbl, oval, ounit]);
                    }
                } else if (compOut && typeof compOut === "object") {
                    for (const ok in compOut) {
                        if (Object.prototype.hasOwnProperty.call(compOut, ok))
                            rows.push([ok, compOut[ok], String(nodeObj.unit ?? "")]);
                    }
                }
            } else if (ntype === "Facts") {
                if (headers.length === 0)
                    headers = ["Fact", "Value"];
                const flist = Array.isArray(nodeObj.facts) ? nodeObj.facts : (Array.isArray(nodeObj.items) ? nodeObj.items : []);
                for (let f = 0; f < flist.length; f++) {
                    const it = flist[f] || {};
                    rows.push([String(it.label ?? it.title ?? it.key ?? ""), String(it.value ?? it.text ?? "")]);
                }
            } else if (ntype === "Checklist") {
                if (headers.length === 0)
                    headers = ["Item", "Status"];
                const clist = Array.isArray(nodeObj.items) ? nodeObj.items : [];
                for (let f = 0; f < clist.length; f++) {
                    const it = clist[f] || {};
                    rows.push([String(it.title ?? it.label ?? it.text ?? ""), Boolean(it.done ?? it.checked) ? "Done" : "Open"]);
                }
            }
        }
        return { headers: headers, rows: rows };
    }

    // Supports both buildA2uiSheetPayload(appId, explicitValues, fallbackNodes)
    // and buildA2uiSheetPayload(appId, title, explicitValues, fallbackObjOrNodes).
    function buildA2uiSheetPayload(appId, titleOrValues, explicitOrFallback, maybeFallback) {
        const aid = String(appId ?? "").trim();
        let titleArg = "";
        let explicitValues = ({});
        let fallbackRaw = null;
        if (typeof titleOrValues === "string") {
            titleArg = titleOrValues;
            explicitValues = (explicitOrFallback && typeof explicitOrFallback === "object") ? explicitOrFallback : ({});
            fallbackRaw = maybeFallback !== undefined ? maybeFallback : null;
        } else {
            explicitValues = (titleOrValues && typeof titleOrValues === "object") ? titleOrValues : ({});
            fallbackRaw = explicitOrFallback !== undefined ? explicitOrFallback : null;
        }
        const fb = (fallbackRaw && typeof fallbackRaw === "object" && !Array.isArray(fallbackRaw)) ? fallbackRaw : ({});
        const fbNodes = Array.isArray(fallbackRaw)
            ? fallbackRaw
            : (Array.isArray(fb.nodes)
                ? fb.nodes
                : ((aid.length > 0 && _a2uiSpecById && _a2uiSpecById[aid] && Array.isArray(_a2uiSpecById[aid].nodes))
                    ? _a2uiSpecById[aid].nodes
                    : []));
        const sheetTitle = String(titleArg || fb.title || fb.totalLabel || (aid.length > 0 && _a2uiSpecById[aid] ? _a2uiSpecById[aid].title : "") || "Export").trim() || "Export";
        const targetModel = aid.length > 0 ? a2uiModelFor(aid) : a2uiModel;
        const vals = (explicitValues && typeof explicitValues === "object") ? explicitValues : ({});
        let headers = [];
        let rows = [];

        if (targetModel && targetModel.nodes && targetModel.nodes.count > 0) {
            const liveNodes = [];
            for (let i = 0; i < targetModel.nodes.count; i++) {
                const row = targetModel.nodes.get(i);
                if (!row) continue;
                const nid = String(row.nodeId ?? "");
                let nodeObj = targetModel.nodeData(nid);
                if (!nodeObj && row.payloadJson) {
                    try { nodeObj = JSON.parse(row.payloadJson); } catch (e) { nodeObj = ({}); }
                }
                if (nodeObj && typeof nodeObj === "object") {
                    liveNodes.push(Object.assign({}, nodeObj, {
                        nodeId: nid,
                        nodeType: String(row.nodeType ?? nodeObj.type ?? "")
                    }));
                }
            }
            const extracted = _extractSheetRowsFromNodes(liveNodes, vals, targetModel);
            headers = extracted.headers;
            rows = extracted.rows;
        }

        if (rows.length === 0 && fbNodes.length > 0) {
            const extractedFb = _extractSheetRowsFromNodes(fbNodes, vals, null);
            headers = extractedFb.headers;
            rows = extractedFb.rows;
        }

        if (rows.length === 0 && Array.isArray(fb.sliders) && fb.sliders.length > 0) {
            headers = ["Item", "Value", "Unit"];
            for (let i = 0; i < fb.sliders.length; i++) {
                const sl = fb.sliders[i] || {};
                const key = String(sl.id ?? sl.key ?? ("slider_" + i));
                const lbl = String(sl.label ?? sl.title ?? key);
                const defVal = sl.value !== undefined ? sl.value : (sl.default ?? sl.min ?? 0);
                rows.push([lbl, vals[key] !== undefined ? vals[key] : defVal, String(sl.unit ?? fb.unit ?? "")]);
            }
        }

        if (rows.length === 0) {
            const vKeys = Object.keys(vals);
            if (vKeys.length > 0) {
                headers = ["Item", "Value"];
                for (let i = 0; i < vKeys.length; i++)
                    rows.push([vKeys[i], vals[vKeys[i]]]);
            }
        }

        const payload = {
            format: "xlsx",
            app_id: aid,
            title: sheetTitle
        };
        if (headers.length > 0)
            payload.headers = headers;
        if (rows.length > 0)
            payload.rows = rows;
        if (Object.keys(vals).length > 0)
            payload.values = vals;
        return payload;
    }

    function exportInteractiveAppToSheet(appId, explicitValues, fallbackNodes, maybeTitle) {
        const payload = typeof maybeTitle === "string" && maybeTitle.length > 0
            ? buildA2uiSheetPayload(appId, maybeTitle, explicitValues || ({}), fallbackNodes)
            : buildA2uiSheetPayload(appId, explicitValues || ({}), fallbackNodes);
        commandDispatched("studio_generate", payload);
        return payload;
    }

    function installA2uiApp(appId, title, fallbackObj) {
        const aid = String(appId ?? "").trim();
        appInstallError = "";
        const spec = buildA2uiSpec(aid, fallbackObj);
        const appName = String(title ?? (spec && spec.title) ?? activeTaskTitle ?? "Custom App").trim() || "Custom App";
        const targetModel = aid.length > 0 ? a2uiModelFor(aid) : a2uiModel;
        const payload = {
            tier: 2,
            name: appName,
            app_id: aid,
            artifact_id: aid,
            task_id: activeTaskId || "",
            spec: spec
        };
        if (targetModel && targetModel.localState && Object.keys(targetModel.localState).length > 0)
            payload.state = _plain(targetModel.localState);
        commandDispatched("app_install", payload);
    }

    function uninstallA2uiApp(appId, explicitUuid) {
        const aid = String(appId ?? "").trim();
        appInstallError = "";
        let targetUuid = String(explicitUuid ?? "").trim();
        if (targetUuid.length === 0 && aid.length > 0 && installedAppsByArtifact && installedAppsByArtifact[aid])
            targetUuid = String(installedAppsByArtifact[aid].uuid ?? "").trim();
        if (targetUuid.length === 0) {
            appInstallError = "This app is not installed yet.";
            return false;
        }
        commandDispatched("app_uninstall", {
            uuid: targetUuid,
            app_id: aid
        });
        return true;
    }

    function _dispatchContinueAfterRecover(tid) {
        if (!hostBridge || !hostBridge.connected)
            return;
        const meta = _taskMetaById[tid] || null;
        const resumeSid = String((meta && meta.session_id) || activeSessionId || "").trim();
        const rawHarness = String((meta && (meta.harness || meta.agent || meta.tool)) || "").trim();
        const resumeAgent = (rawHarness.length > 0 && rawHarness !== "builtin_multi")
            ? rawHarness
            : (resolvedActiveAgent || "claude");
        const effCwd = String((meta && meta.cwd) || workingDir || home || ".").trim();
        activeTaskState = "running";
        activeTaskReason = "";
        taskRunning = true;
        if (resumeSid.length > 0 && hostBridge.live && hostBridge.live[resumeSid]) {
            commandDispatched("send", {
                id: resumeSid,
                task_id: tid,
                text: "Continue from where you stopped.",
                immediate: true
            });
        } else {
            const effectiveMode = assistantPlanMode ? "plan" : (permissionMode || "auto");
            const startReq = {
                agent: resumeAgent,
                cwd: effCwd,
                text: "Continue from where you stopped.",
                mode: effectiveMode,
                task_id: tid,
                kind: "assistant",
                wall: resumeAgent !== "pi"
            };
            if (activeEffort.length > 0)
                startReq.effort = activeEffort;
            if (activeAccount.length > 0 && resumeAgent === activeAgent)
                startReq.account = activeAccount;
            if (resumeSid.length > 0)
                startReq.resume = resumeSid;
            if (activeModel.length > 0 && resumeAgent === activeAgent)
                startReq.model = activeModel;
            commandDispatched("start", startReq);
        }
    }

    function recoverTask(choice) {
        return recoverActiveTask(choice);
    }

    function retryInterruptedTask(taskId, taskTitle) {
        const tid = String(taskId ?? "").trim();
        if (tid.length === 0)
            return false;
        const nextDis = Object.assign({}, _dismissedInterruptedIds || ({}));
        if (nextDis[tid]) {
            delete nextDis[tid];
            _dismissedInterruptedIds = nextDis;
        }
        openTask(tid, taskTitle || "");
        return recoverActiveTask("continue");
    }

    function undoTaskById(taskId, turnId) {
        const tid = String(taskId ?? "").trim();
        const turnStr = String(turnId ?? "").trim();
        if (tid.length === 0)
            return false;
        if (tid === activeTaskId && turnStr.length > 0 && streamModel.indexOf(turnStr) >= 0) {
            undoTurn(turnStr);
            return true;
        }
        const meta = _taskMetaById[tid] || null;
        const payload = { task_id: tid, choice: "undo" };
        if (meta && Number(meta.rev ?? 0) > 0)
            payload.expected_rev = Number(meta.rev);
        if (hostBridge && hostBridge.connected && typeof hostBridge.request === "function") {
            hostBridge.request(Object.assign({ op: "task_sm_recover" }, payload), reply => {
                if (reply && typeof reply === "object") {
                    dispatchEvent(reply, "task_sm_recover");
                    rpcCompleted("task_sm_recover", reply);
                }
                if (reply && reply.ev !== "error" && reply.ok !== false) {
                    actionHint = "Undid task changes.";
                    commandDispatched("task_sm_list", {});
                }
            });
            return true;
        }
        commandDispatched("task_sm_recover", payload);
        return true;
    }

    function recoverActiveTask(choice) {
        const tid = String(activeTaskId ?? "").trim();
        let ch = String(choice ?? "").trim();
        if (ch === "resume")
            ch = "continue";
        if (tid.length === 0 || (ch !== "continue" && ch !== "undo" && ch !== "leave"))
            return false;
        const payload = {
            task_id: tid,
            choice: ch
        };
        if (activeTaskRev > 0)
            payload.expected_rev = activeTaskRev;
        if (ch === "continue" && hostBridge && hostBridge.connected && typeof hostBridge.request === "function") {
            const reqBody = Object.assign({ op: "task_sm_recover" }, payload);
            hostBridge.request(reqBody, reply => {
                if (reply && typeof reply === "object") {
                    dispatchEvent(reply, "task_sm_recover");
                    rpcCompleted("task_sm_recover", reply);
                }
                if (!reply || (reply.ev !== "error" && reply.ok !== false)) {
                    if (reply && reply.resumed === true) {
                        const rSid = String(reply.session_id ?? (reply.task && reply.task.session_id) ?? "").trim();
                        if (rSid.length > 0) {
                            _taskBySessionId[rSid] = tid;
                            if (_taskMetaById[tid])
                                _taskMetaById[tid].session_id = rSid;
                            if (activeTaskId === tid) {
                                activeSessionId = rSid;
                                commandDispatched("watch", { id: rSid, items: true });
                            }
                        }
                        if (activeTaskId === tid) {
                            activeTaskState = "running";
                            activeTaskReason = "";
                            taskRunning = true;
                        }
                    } else if (activeTaskId === tid) {
                        _dispatchContinueAfterRecover(tid);
                    }
                }
            });
            return true;
        }
        commandDispatched("task_sm_recover", payload);
        return true;
    }

    function _evictOldSnapshots(capOverride) {
        const cap = (capOverride !== undefined && Number.isFinite(Number(capOverride)))
            ? Math.max(0, Math.trunc(Number(capOverride)))
            : 8;
        if (!Array.isArray(_taskSnapshotLru) || _taskSnapshotLru.length <= cap)
            return;
        const nextLru = [];
        for (let i = 0; i < _taskSnapshotLru.length; i++) {
            const tid = _taskSnapshotLru[i];
            if (tid === activeTaskId || nextLru.length < cap) {
                nextLru.push(tid);
            } else {
                const ev = _taskSnapshots[tid];
                if (ev && ev.taskRunning) {
                    nextLru.push(tid);
                    continue;
                }
                delete _taskSnapshots[tid];
                delete _hydratedTaskIds[tid];
                for (const aid in _taskByArtifactId) {
                    if (_taskByArtifactId[aid] === tid && _a2uiModelsById[aid]) {
                        const deadModel = _a2uiModelsById[aid];
                        delete _a2uiModelsById[aid];
                        if (deadModel === a2uiModel) {
                            _defaultA2uiClaimed = false;
                            if (typeof a2uiModel.clear === "function")
                                a2uiModel.clear();
                            a2uiModel.artifactId = "";
                        } else if (deadModel && typeof deadModel.destroy === "function") {
                            deadModel.destroy();
                        }
                        delete _a2uiSpecById[aid];
                    }
                }
            }
        }
        _taskSnapshotLru = nextLru;
    }

    function _evictCachesForMemoryPressure(level) {
        const lvl = String(level ?? "normal").trim().toLowerCase();
        if (lvl === "elevated") {
            _evictOldSnapshots(4);
            return;
        }
        if (lvl !== "tight" && lvl !== "critical")
            return;
        const snapCap = lvl === "critical" ? 0 : 2;
        _evictOldSnapshots(snapCap);
        // Trim studio caches for non-active stages
        const activeStageKey = (stageStack && stageStack.open && stageStack.current)
            ? (String(stageStack.current.kind || "") + "::" + String((stageStack.current.props && (stageStack.current.props.path ?? stageStack.current.props.docPath)) ?? (stageStack.current.title || "")))
            : "";
        if (lvl === "critical" || activeStageKey.length === 0) {
            _studioStateByKey = ({});
        } else if (_studioStateByKey && typeof _studioStateByKey === "object") {
            const keptStudio = {};
            if (Object.prototype.hasOwnProperty.call(_studioStateByKey, activeStageKey))
                keptStudio[activeStageKey] = _studioStateByKey[activeStageKey];
            _studioStateByKey = keptStudio;
        }
        // Trim cached drafts/question halves/sent prompts for closed tasks
        const keepTask = String(activeTaskId ?? "");
        const trimMap = function(src) {
            if (!src || typeof src !== "object") return ({});
            const out = {};
            if (keepTask.length > 0 && Object.prototype.hasOwnProperty.call(src, keepTask))
                out[keepTask] = src[keepTask];
            return out;
        };
        _questionKeptByTask = trimMap(_questionKeptByTask);
        _questionHalfByTask = trimMap(_questionHalfByTask);
        _lastSentPromptByTask = trimMap(_lastSentPromptByTask);
        if (Array.isArray(unifiedUndoStack) && unifiedUndoStack.length > 32)
            unifiedUndoStack = unifiedUndoStack.slice(unifiedUndoStack.length - 32);
        // Prune stale non-active entries from _taskMetaById and _taskBySessionId
        const keepTaskIds = {};
        if (keepTask.length > 0)
            keepTaskIds[keepTask] = true;
        for (const snapTid in _taskSnapshots) {
            if (snapTid.length > 0)
                keepTaskIds[snapTid] = true;
        }
        for (let i = 0; i < needsYou.count; i++) {
            const nr = needsYou.get(i);
            const ntid = nr ? String(nr.taskId ?? nr.entityId ?? "").trim() : "";
            if (ntid.length > 0)
                keepTaskIds[ntid] = true;
        }
        const liveMap = (hostBridge && hostBridge.live && typeof hostBridge.live === "object") ? hostBridge.live : null;
        const nextBySid = {};
        if (_taskBySessionId && typeof _taskBySessionId === "object") {
            for (const sid in _taskBySessionId) {
                const owner = String(_taskBySessionId[sid] ?? "");
                const isLiveSid = Boolean((activeSessionId.length > 0 && sid === activeSessionId) || (liveMap && liveMap[sid]));
                if (owner.length > 0 && (keepTaskIds[owner] || isLiveSid)) {
                    nextBySid[sid] = owner;
                    keepTaskIds[owner] = true;
                }
            }
        }
        _taskBySessionId = nextBySid;
        const nextMeta = {};
        if (_taskMetaById && typeof _taskMetaById === "object") {
            for (const tid in _taskMetaById) {
                if (keepTaskIds[tid])
                    nextMeta[tid] = _taskMetaById[tid];
            }
        }
        _taskMetaById = nextMeta;
        if (!stageStack || !stageStack.open) {
            lastClosedStage = null;
            if (lvl === "critical")
                activePeek = null;
        }
        if (lvl === "critical") {
            const keepTurnUuids = {};
            const blocks = streamModel ? streamModel.blocks : null;
            if (blocks) {
                for (let i = 0; i < blocks.count; i++) {
                    const bid = String(blocks.get(i)?.blockId ?? "");
                    if (bid.length > 0 && _turnUserUuidByBlockId[bid])
                        keepTurnUuids[bid] = _turnUserUuidByBlockId[bid];
                }
            }
            _turnUserUuidByBlockId = keepTurnUuids;
        }
    }

    function _ensureTaskSnapshot(tid) {
        const id = String(tid ?? "").trim();
        if (id.length === 0)
            return null;
        const lru = Array.isArray(_taskSnapshotLru) ? _taskSnapshotLru.filter(x => x !== id) : [];
        lru.unshift(id);
        _taskSnapshotLru = lru;
        if (!_taskSnapshots[id]) {
            _taskSnapshots[id] = {
                taskId: id,
                title: "",
                blocks: [],
                workers: [],
                feedsByWorker: ({}),
                selectedWorkerId: "",
                queuedInputs: [],
                activeSessionId: "",
                stageEntries: [],
                activeBrowserLease: null,
                taskRunning: false,
                scopedWorkerId: "",
                scopedWorkerLabel: "",
                pendingAsks: [],
                liveToolCalls: [],
                streamingText: "",
                streamingThinking: "",
                streamBlockId: "",
                activeTrailBlockId: "",
                activeA2uiArtifactId: "",
                a2uiArtifactIds: [],
                hydrated: false
            };
        }
        _evictOldSnapshots();
        return _taskSnapshots[id];
    }

    function _captureStreamBlocks() {
        streamModel.flushPending();
        const out = [];
        const m = streamModel.blocks;
        for (let i = 0; i < m.count; i++) {
            const row = m.get(i);
            if (!row)
                continue;
            const bid = String(row.blockId ?? "");
            let payload = streamModel.payloadFor(bid);
            if (!payload && row.payloadJson) {
                try { payload = JSON.parse(row.payloadJson); } catch (e) { payload = ({}); }
            }
            out.push({
                blockId: bid,
                blockKind: String(row.blockKind ?? "turn"),
                title: String(row.title ?? ""),
                subtitle: String(row.subtitle ?? ""),
                body: String(row.body ?? ""),
                role: String(row.role ?? "assistant"),
                turnId: String(row.turnId ?? ""),
                undoable: Boolean(row.undoable ?? false),
                status: String(row.status ?? ""),
                meta: String(row.meta ?? ""),
                rev: Number(row.rev ?? 1),
                payload: _plain(payload ?? ({}))
            });
        }
        return out;
    }

    function _captureWorkers() {
        const list = [];
        const m = workerModel.workers;
        for (let i = 0; i < m.count; i++) {
            const r = m.get(i);
            if (!r)
                continue;
            list.push({
                worker_id: String(r.workerId ?? ""),
                kind: String(r.kind ?? "async_http"),
                title: String(r.title ?? ""),
                state: String(r.state ?? "running"),
                step_text: String(r.stepText ?? ""),
                progress: { done: Number(r.progressDone ?? 0), total: Number(r.progressTotal ?? 0) },
                taint: String(r.taint ?? "clean"),
                connector_id: String(r.connectorId ?? ""),
                model: String(r.modelName ?? ""),
                slot: String(r.slot ?? "none"),
                feed_seq: Number(r.feedSeq ?? 0),
                updated_ms: Number(r.updatedMs ?? 0)
            });
        }
        return {
            workers: list,
            feedsByWorker: _plain(workerModel.feedsByWorker || ({})),
            selectedWorkerId: String(workerModel.selectedWorkerId ?? "")
        };
    }

    function _captureQueuedInputs() {
        const out = [];
        for (let i = 0; i < queuedInputs.count; i++) {
            const r = queuedInputs.get(i);
            if (!r)
                continue;
            out.push({
                queueId: String(r.queueId ?? ""),
                taskId: String(r.taskId ?? activeTaskId),
                position: Number(r.position ?? (i + 1)),
                textPreview: String(r.textPreview ?? ""),
                fullText: String(r.fullText ?? r.textPreview ?? ""),
                filesJson: String(r.filesJson ?? "[]"),
                fileCount: Number(r.fileCount ?? 0),
                scopedWorkerId: String(r.scopedWorkerId ?? "")
            });
        }
        return out;
    }

    function _saveActiveTaskSnapshot() {
        const tid = String(activeTaskId ?? "").trim();
        if (tid.length === 0)
            return;
        const snap = _ensureTaskSnapshot(tid);
        const wSnap = _captureWorkers();
        snap.title = activeTaskTitle;
        snap.blocks = _captureStreamBlocks();
        snap.workers = wSnap.workers;
        snap.feedsByWorker = wSnap.feedsByWorker;
        snap.selectedWorkerId = wSnap.selectedWorkerId;
        snap.queuedInputs = _captureQueuedInputs();
        snap.activeSessionId = activeSessionId;
        const metaCwd = (_taskMetaById[tid] && _taskMetaById[tid].cwd) ? String(_taskMetaById[tid].cwd).trim() : "";
        if (!snap.workingDir || snap.workingDir.length === 0)
            snap.workingDir = metaCwd || workingDir;
        snap.stageEntries = _plain(stageStack.entries || []);
        snap.lastClosedStage = lastClosedStage ? _plain(lastClosedStage) : null;
        snap.activeBrowserLease = activeBrowserLease ? _plain(activeBrowserLease) : null;
        snap.activePlan = activePlan ? _plain(activePlan) : null;
        snap.planModeExitOffered = planModeExitOffered;
        snap.activeTurnStartMs = activeTurnStartMs;
        snap.taskRunning = taskRunning;
        snap.scopedWorkerId = scopedWorkerId;
        snap.scopedWorkerLabel = scopedWorkerLabel;
        snap.pendingAsks = _plain(pendingAsks || []);
        snap.liveToolCalls = _plain(liveToolCalls || []);
        snap.streamingText = streamingText;
        snap.streamingThinking = streamingThinking;
        snap.streamBlockId = _streamBlockId;
        snap.activeTrailBlockId = _activeTrailBlockId;
        snap.activeA2uiArtifactId = a2uiModel ? String(a2uiModel.artifactId ?? "") : "";
        if (activeSessionId.length > 0)
            _taskBySessionId[activeSessionId] = tid;
    }

    function _restoreTaskSnapshot(tid) {
        const id = String(tid ?? "").trim();
        const snap = _taskSnapshots[id] || null;
        streamModel.resetBlocks(snap ? snap.blocks : []);
        workerModel.clear();
        if (snap && Array.isArray(snap.workers) && snap.workers.length > 0) {
            workerModel.feedsByWorker = _plain(snap.feedsByWorker || ({}));
            workerModel.applyWorkerDiff({ upsert: snap.workers, remove: [] });
            workerModel.selectedWorkerId = String(snap.selectedWorkerId ?? "");
        }
        queuedInputs.clear();
        if (snap && Array.isArray(snap.queuedInputs)) {
            for (let i = 0; i < snap.queuedInputs.length; i++) {
                const qi = snap.queuedInputs[i];
                if (!qi) continue;
                queuedInputs.append({
                    queueId: String(qi.queueId ?? ""),
                    taskId: String(qi.taskId ?? id),
                    position: Number(qi.position ?? (i + 1)),
                    textPreview: String(qi.textPreview ?? ""),
                    fullText: String(qi.fullText ?? qi.textPreview ?? ""),
                    filesJson: String(qi.filesJson ?? "[]"),
                    fileCount: Number(qi.fileCount ?? 0),
                    scopedWorkerId: String(qi.scopedWorkerId ?? "")
                });
            }
        }
        stageStack.clear();
        activePeek = null;
        if (snap && Array.isArray(snap.stageEntries)) {
            for (let i = 0; i < snap.stageEntries.length; i++)
                stageStack.push(snap.stageEntries[i]);
        }
        activeBrowserLease = (snap && snap.activeBrowserLease) ? _plain(snap.activeBrowserLease) : null;
        lastClosedStage = (snap && snap.lastClosedStage) ? _plain(snap.lastClosedStage) : null;
        activePlan = (snap && snap.activePlan) ? _plain(snap.activePlan) : null;
        planModeExitOffered = Boolean(snap && snap.planModeExitOffered);
        activeTurnStartMs = Number((snap && snap.activeTurnStartMs) ?? 0);
        const metaCwd = (_taskMetaById[id] && _taskMetaById[id].cwd) ? String(_taskMetaById[id].cwd).trim() : "";
        const snapCwd = (snap && snap.workingDir) ? String(snap.workingDir).trim() : "";
        if (snapCwd.length > 0)
            workingDir = snapCwd;
        else if (metaCwd.length > 0)
            workingDir = metaCwd;
        scopedWorkerId = snap ? String(snap.scopedWorkerId ?? "") : "";
        scopedWorkerLabel = snap ? String(snap.scopedWorkerLabel ?? "") : "";
        pendingAsks = snap && Array.isArray(snap.pendingAsks) ? _plain(snap.pendingAsks) : [];
        _suppressedAskQuestions = [];
        liveToolCalls = snap && Array.isArray(snap.liveToolCalls) ? _plain(snap.liveToolCalls) : [];
        streamingText = snap ? String(snap.streamingText ?? "") : "";
        streamingThinking = snap ? String(snap.streamingThinking ?? "") : "";
        _streamBlockId = snap ? String(snap.streamBlockId ?? "") : "";
        _activeTrailBlockId = snap ? String(snap.activeTrailBlockId ?? "") : "";
        _stoppingSid = "";
        const meta = _taskMetaById[id] || null;
        let nextSid = snap ? String(snap.activeSessionId ?? "") : "";
        if (nextSid.length === 0 && meta && meta.session_id)
            nextSid = String(meta.session_id);
        const liveMap = (hostBridge && hostBridge.live && typeof hostBridge.live === "object") ? hostBridge.live : null;
        const hostGreeted = Boolean(hostBridge && hostBridge.greeted);
        const isLiveSid = nextSid.length > 0 && liveMap && Boolean(liveMap[nextSid]);
        if (nextSid.length > 0 && hostGreeted && !isLiveSid) {
            if (snap)
                snap.activeSessionId = "";
            nextSid = "";
        }
        activeSessionId = nextSid;
        if (nextSid.length > 0)
            _taskBySessionId[nextSid] = id;
        let nextRunning = snap ? Boolean(snap.taskRunning) : false;
        if (isLiveSid) {
            const st = String(liveMap[nextSid].state ?? "idle");
            nextRunning = (st === "working" || st === "running");
        } else if (hostGreeted) {
            nextRunning = false;
        }
        taskRunning = nextRunning;
        if (snap && snap.activeA2uiArtifactId && _a2uiModelsById[snap.activeA2uiArtifactId])
            a2uiModel = _a2uiModelsById[snap.activeA2uiArtifactId];
        activeTaskState = meta ? String(meta.sm_state ?? meta.state ?? "") : "";
        activeTaskReason = meta ? String(meta.reason_text ?? "") : "";
        activeTaskRev = meta ? Number(meta.rev ?? 0) : 0;
    }

    function _upsertSnapshotBlock(tid, blkObj) {
        const snap = _ensureTaskSnapshot(tid);
        if (!snap || !blkObj)
            return;
        const bid = String(blkObj.blockId ?? blkObj.block_id ?? blkObj.id ?? "");
        const norm = Object.assign({
            blockId: bid || ("blk_" + (++_turnSeq)),
            blockKind: String(blkObj.blockKind ?? blkObj.block_kind ?? blkObj.kind ?? "turn"),
            title: String(blkObj.title ?? ""),
            subtitle: String(blkObj.subtitle ?? ""),
            body: String(blkObj.body ?? blkObj.text ?? ""),
            role: String(blkObj.role ?? "assistant"),
            turnId: String(blkObj.turnId ?? blkObj.turn_id ?? bid),
            undoable: Boolean(blkObj.undoable ?? false),
            status: String(blkObj.status ?? ""),
            meta: String(blkObj.meta ?? ""),
            payload: _plain(blkObj.payload ?? blkObj)
        }, blkObj);
        if (norm.blockKind === "turn" && norm.role === "assistant") {
            const clean = _cleanAssistantProse(norm.body);
            if (clean.length === 0)
                return;
            norm.body = clean;
            if (norm.payload && typeof norm.payload === "object")
                norm.payload = Object.assign({}, norm.payload, { body: clean });
            for (let i = 0; i < snap.blocks.length; i++) {
                const b = snap.blocks[i];
                if (b && String(b.blockKind) === "turn" && String(b.role) === "assistant") {
                    if (String(b.body ?? "").trim() === clean)
                        return;
                }
            }
            for (let i = snap.blocks.length - 1; i >= 0; i--) {
                const b = snap.blocks[i];
                if (!b) continue;
                if (String(b.blockKind) === "turn" && String(b.role) === "user")
                    break;
                if (String(b.blockKind) === "turn" && String(b.role) === "assistant") {
                    const prev = String(b.body ?? "").trim();
                    if (prev.length > 0 && (clean.indexOf(prev) === 0 || prev.indexOf(clean) === 0)) {
                        const keepBody = clean.length >= prev.length ? clean : prev;
                        snap.blocks[i] = Object.assign({}, b, {
                            body: keepBody,
                            payload: Object.assign({}, b.payload || ({}), { body: keepBody })
                        });
                        return;
                    }
                }
            }
        }
        for (let i = 0; i < snap.blocks.length; i++) {
            if (snap.blocks[i] && snap.blocks[i].blockId === norm.blockId) {
                snap.blocks[i] = norm;
                return;
            }
        }
        snap.blocks.push(norm);
    }

    function _applySnapshotWorkerUpserts(tid, workerObjs, removals) {
        const snap = _ensureTaskSnapshot(tid);
        if (!snap)
            return;
        const remSet = {};
        if (Array.isArray(removals)) {
            for (let i = 0; i < removals.length; i++)
                remSet[String(removals[i] ?? "")] = true;
        }
        if (Object.keys(remSet).length > 0) {
            snap.workers = snap.workers.filter(w => w && !remSet[String(w.worker_id ?? w.workerId ?? "")]);
        }
        const list = Array.isArray(workerObjs) ? workerObjs : [];
        for (let i = 0; i < list.length; i++) {
            const w = list[i];
            if (!w || typeof w !== "object")
                continue;
            const wid = String(w.worker_id ?? w.workerId ?? w.id ?? "");
            if (wid.length === 0)
                continue;
            _taskByWorkerId[wid] = tid;
            const cloned = _plain(w);
            let replaced = false;
            for (let j = 0; j < snap.workers.length; j++) {
                const curId = String(snap.workers[j].worker_id ?? snap.workers[j].workerId ?? "");
                if (curId === wid) {
                    snap.workers[j] = Object.assign({}, snap.workers[j], cloned);
                    replaced = true;
                    break;
                }
            }
            if (!replaced)
                snap.workers.push(cloned);
            const delta = Array.isArray(w.feed_delta) ? w.feed_delta : (Array.isArray(w.feedDelta) ? w.feedDelta : null);
            if (delta && delta.length > 0) {
                const existing = Array.isArray(snap.feedsByWorker[wid]) ? snap.feedsByWorker[wid].slice() : [];
                for (let d = 0; d < delta.length; d++)
                    existing.push(_plain(delta[d]));
                snap.feedsByWorker[wid] = existing;
            }
        }
        if (snap.workers.length > 0) {
            _upsertSnapshotBlock(tid, {
                blockId: "worker_group_live",
                blockKind: "worker_group",
                title: "Parallel workers",
                payload: { title: "Parallel workers" }
            });
        }
    }

    function _updateSnapshotQueue(tid, mode, itemOrId) {
        const snap = _ensureTaskSnapshot(tid);
        if (!snap)
            return;
        if (mode === "replace" && Array.isArray(itemOrId)) {
            snap.queuedInputs = itemOrId.map((it, idx) => ({
                queueId: String(it.queue_id ?? it.queueId ?? it.id ?? ""),
                taskId: String(it.task_id ?? tid),
                position: Number(it.position ?? (idx + 1)),
                textPreview: String(it.text_preview ?? it.textPreview ?? it.text ?? ""),
                scopedWorkerId: String(it.worker_id ?? it.scopedWorkerId ?? "")
            })).filter(x => x.queueId.length > 0);
            return;
        }
        if (mode === "upsert" && itemOrId && typeof itemOrId === "object") {
            const qid = String(itemOrId.queueId ?? itemOrId.queue_id ?? "");
            if (qid.length === 0)
                return;
            for (let i = 0; i < snap.queuedInputs.length; i++) {
                if (snap.queuedInputs[i].queueId === qid) {
                    snap.queuedInputs[i] = Object.assign({}, snap.queuedInputs[i], itemOrId);
                    return;
                }
            }
            snap.queuedInputs.push(itemOrId);
            return;
        }
        if (mode === "remove") {
            const qid = String(itemOrId ?? "");
            snap.queuedInputs = snap.queuedInputs.filter(q => q && q.queueId !== qid);
            for (let i = 0; i < snap.queuedInputs.length; i++)
                snap.queuedInputs[i].position = i + 1;
        }
    }

    function _hydrateTaskFromHost(tid) {
        const id = String(tid ?? "").trim();
        if (id.length === 0 || !hostBridge || typeof hostBridge.request !== "function")
            return;
        const ready = Boolean(hostBridge.connected && hostBridge.greeted);
        const snap = _ensureTaskSnapshot(id);
        if (ready) {
            snap.hydrated = true;
            _hydratedTaskIds[id] = true;
        }
        commandDispatched("task_sm_get", { task_id: id });
        commandDispatched("worker_list", { task_id: id });
        commandDispatched("queue_list", { task_id: id });
        const meta = _taskMetaById[id] || null;
        const sid = String((meta && meta.session_id) || snap.activeSessionId || "");
        if (sid.length > 0) {
            if (ready && !_transcriptRequestedBySid[sid]) {
                _transcriptRequestedBySid[sid] = true;
                _taskBySessionId[sid] = id;
                if (hostBridge.live && hostBridge.live[sid])
                    commandDispatched("watch", { id: sid, items: true });
                else
                    commandDispatched("transcript", { id: sid, limit: 80 });
            }
            commandDispatched("panel_view_get", { task_id: id, session: sid });
        } else {
            commandDispatched("panel_view_get", { task_id: id });
        }
        // Reload known A2UI artifacts for this task if any
        for (const artId in _taskByArtifactId) {
            if (_taskByArtifactId[artId] === id)
                commandDispatched("a2ui_get", { artifact_id: artId });
        }
    }

    function handleHostDisconnected() {
        taskRunning = false;
        activeSessionId = "";
        pendingAsks = [];
        streamingText = "";
        streamingThinking = "";
        _streamBlockId = "";
        _activeTrailBlockId = "";
        _currentTurnUserUuid = "";
        _pendingPreStartQueue = [];
        _cancelOnStart = false;
        _stoppingSid = "";
        _hydratedTaskIds = ({});
        _transcriptRequestedBySid = ({});
        for (const tid in _taskSnapshots) {
            if (Object.prototype.hasOwnProperty.call(_taskSnapshots, tid) && _taskSnapshots[tid]) {
                _taskSnapshots[tid].taskRunning = false;
                _taskSnapshots[tid].activeSessionId = "";
                _taskSnapshots[tid].pendingAsks = [];
                _taskSnapshots[tid].streamingText = "";
                _taskSnapshots[tid].streamingThinking = "";
                _taskSnapshots[tid].hydrated = false;
            }
        }
    }

    function handleHostExited(sid, reason, stderr, ended) {
        const idStr = String(sid ?? "").trim();
        const ownerTask = idStr.length > 0 ? String(_taskBySessionId[idStr] ?? "") : "";
        const isActive = (idStr.length > 0 && idStr === activeSessionId)
            || (ownerTask.length > 0 && ownerTask === activeTaskId)
            || (idStr.length === 0 && taskRunning);
        const reasonLow = String(reason ?? "").trim().toLowerCase();
        const normalExit = reasonLow === ""
            || reasonLow === "idle"
            || reasonLow === "closed"
            || reasonLow === "normal"
            || reasonLow === "cancelled"
            || reasonLow === "interrupted"
            || reasonLow === "stopped";
        const errNote = (!normalExit || String(ended ?? "").length > 0)
            ? _humanizeError(reason, ended)
            : "";

        if (isActive) {
            const wasRunning = taskRunning;
            taskRunning = false;
            streamingText = "";
            streamingThinking = "";
            _streamBlockId = "";
            _activeTrailBlockId = "";
            if (_stoppingSid === idStr)
                _stoppingSid = "";
            if (idStr.length === 0 || activeSessionId === idStr)
                activeSessionId = "";
            pendingAsks = [];
            if (errNote.length > 0 && wasRunning) {
                activeTaskState = "failed";
                activeTaskReason = errNote;
                _upsertAssistantProse("exit_err_" + (++_turnSeq), errNote, "error");
            }
            _saveActiveTaskSnapshot();
        } else if (ownerTask.length > 0 && _taskSnapshots[ownerTask]) {
            const snap = _taskSnapshots[ownerTask];
            const wasRunning = Boolean(snap.taskRunning);
            snap.taskRunning = false;
            if (snap.activeSessionId === idStr)
                snap.activeSessionId = "";
            snap.pendingAsks = [];
            if (errNote.length > 0 && wasRunning) {
                _upsertSnapshotBlock(ownerTask, {
                    blockId: "exit_err_" + (++_turnSeq),
                    blockKind: "turn",
                    role: "assistant",
                    body: errNote,
                    status: "error",
                    undoable: false
                });
            }
        }
    }

    function _routeCommand(op, payload) {
        let opName = String(op ?? "");
        if (opName.length === 0)
            return;
        if (opName === "stop")
            opName = "interrupt";
        const body = Object.assign({ op: opName }, (payload && typeof payload === "object") ? payload : ({}));
        const target = _praxisOps[opName] ? praxisBridge : (_hostOps[opName] ? hostBridge : null);
        if (!target || typeof target.request !== "function")
            return;
        const reqTaskId = String(body.task_id ?? activeTaskId ?? "");
        const reqAppId = String(body.artifact_id ?? body.app_id ?? "");
        target.request(body, reply => {
            if (!reply || typeof reply !== "object")
                return;
            if (opName === "start" && reply.ev === "started" && reply.id) {
                const newSid = String(reply.id);
                _lastDraftBeforeSend = null;
                if (reqTaskId.length > 0) {
                    _taskBySessionId[newSid] = reqTaskId;
                    if (_taskMetaById[reqTaskId])
                        _taskMetaById[reqTaskId].session_id = newSid;
                    else
                        _taskMetaById[reqTaskId] = { id: reqTaskId, session_id: newSid };
                    commandDispatched("task_update", {
                        id: reqTaskId,
                        add_session: newSid,
                        state: "working"
                    });
                }
                const isTargetActive = (reqTaskId.length === 0 || reqTaskId === activeTaskId);
                const taskCancelled = (reqTaskId.length > 0 && Boolean(_cancelOnStartByTask[reqTaskId]))
                    || (isTargetActive && _cancelOnStart);
                if (reqTaskId.length > 0)
                    delete _cancelOnStartByTask[reqTaskId];
                const taskPending = (reqTaskId.length > 0 && Array.isArray(_pendingPreStartQueueByTask[reqTaskId]))
                    ? _pendingPreStartQueueByTask[reqTaskId].slice()
                    : (isTargetActive && Array.isArray(_pendingPreStartQueue) ? _pendingPreStartQueue.slice() : []);
                if (reqTaskId.length > 0)
                    delete _pendingPreStartQueueByTask[reqTaskId];

                if (isTargetActive) {
                    activeSessionId = newSid;
                    _cancelOnStart = false;
                    _pendingPreStartQueue = [];
                    if (taskCancelled) {
                        _stoppingSid = newSid;
                        taskRunning = false;
                        for (let qi = queuedInputs.count - 1; qi >= 0; qi--) {
                            if (String(queuedInputs.get(qi).queueId).indexOf("pre_") === 0)
                                queuedInputs.remove(qi, 1);
                        }
                        _renumberQueue();
                        commandDispatched("interrupt", { id: newSid });
                        return;
                    }
                    if (taskPending.length > 0) {
                        for (let qi = 0; qi < taskPending.length; qi++) {
                            const item = taskPending[qi];
                            const sendReq = {
                                id: newSid,
                                task_id: reqTaskId,
                                text: item.text
                            };
                            if (item.immediate === true)
                                sendReq.immediate = true;
                            else
                                sendReq.queued = true;
                            if (Array.isArray(item.files) && item.files.length > 0)
                                sendReq.files = item.files;
                            if (Array.isArray(item.images) && item.images.length > 0)
                                sendReq.images = item.images;
                            commandDispatched("send", sendReq);
                        }
                    }
                } else {
                    const snap = _ensureTaskSnapshot(reqTaskId);
                    if (snap) {
                        snap.activeSessionId = newSid;
                        snap.taskRunning = !taskCancelled;
                        if (taskCancelled)
                            snap.queuedInputs = (snap.queuedInputs || []).filter(q => q && String(q.queueId).indexOf("pre_") !== 0);
                    }
                    if (taskCancelled) {
                        commandDispatched("interrupt", { id: newSid });
                        return;
                    }
                    for (let qi = 0; qi < taskPending.length; qi++) {
                        const item = taskPending[qi];
                        const sendReq = { id: newSid, task_id: reqTaskId, text: item.text };
                        if (item.immediate === true)
                            sendReq.immediate = true;
                        else
                            sendReq.queued = true;
                        if (Array.isArray(item.files) && item.files.length > 0)
                            sendReq.files = item.files;
                        if (Array.isArray(item.images) && item.images.length > 0)
                            sendReq.images = item.images;
                        commandDispatched("send", sendReq);
                    }
                }
                commandDispatched("watch", { id: newSid, items: true });
            }
            if (opName === "send" && reply.ev !== "error") {
                _lastDraftBeforeSend = null;
            }
            if (opName === "interrupt" && reply.ev !== "error") {
                const targetSid = String(body.id ?? "");
                if (targetSid.length === 0 || targetSid === activeSessionId) {
                    _stoppingSid = targetSid || activeSessionId;
                    taskRunning = false;
                    streamingThinking = "";
                }
            }
            if (opName === "task_delete" && reply.ev !== "error") {
                const delId = String(body.id ?? body.task_id ?? "");
                if (delId.length > 0) {
                    _removeNeed(delId);
                    _removeInterrupted(delId);
                    for (let i = tasks.count - 1; i >= 0; i--) {
                        if (tasks.get(i).taskId === delId || tasks.get(i).entityId === delId)
                            tasks.remove(i, 1);
                    }
                    for (let i = recentItems.count - 1; i >= 0; i--) {
                        if (recentItems.get(i).taskId === delId || recentItems.get(i).entityId === delId)
                            recentItems.remove(i, 1);
                    }
                    delete _taskSnapshots[delId];
                    delete _taskMetaById[delId];
                    if (activeTaskId === delId)
                        startNewAsk();
                }
            }
            if (opName === "undo" && reply.ev === "error" && reply.code === "busy") {
                undoBusy(String(body.run ?? ""), String(reply.message ?? "That task is still working; stop it first."));
            }
            if (opName === "run" && (String(body.action ?? "") === "tacit.system.lasso" || String(body.action ?? "") === "tacit.system.screenshot") && (reply.ev === "error" || reply.ok === false)) {
                actionHint = "Screen region picker is unavailable right now. Drop an image onto the box to attach it.";
            }
            if (opName === "app_install") {
                if (reply.ev === "app_installed" && reply.ok !== false && reply.uuid) {
                    appInstallError = "";
                    const nextMap = Object.assign({}, installedAppsByArtifact || ({}));
                    const key = reqAppId.length > 0 ? reqAppId : String(reply.uuid);
                    nextMap[key] = {
                        uuid: String(reply.uuid),
                        name: String(reply.name ?? body.name ?? "Custom App"),
                        origin: String(reply.origin ?? "")
                    };
                    _setInstalledAppsMap(nextMap);
                    commandDispatched("app_list", {});
                } else if (reply.ev === "error" || reply.ok === false) {
                    appInstallError = _humanizeError(reply.message ?? reply.code ?? "Could not install app.");
                }
            }
            if (opName === "app_uninstall") {
                if (reply.ev === "app_uninstalled" && reply.ok !== false) {
                    appInstallError = "";
                    const removedUuid = String(reply.uuid ?? body.uuid ?? "");
                    const nextMap = Object.assign({}, installedAppsByArtifact || ({}));
                    if (reqAppId.length > 0 && nextMap[reqAppId])
                        delete nextMap[reqAppId];
                    for (const k in nextMap) {
                        if (nextMap[k] && nextMap[k].uuid === removedUuid)
                            delete nextMap[k];
                    }
                    _setInstalledAppsMap(nextMap);
                    if (removedUuid.length > 0 && Array.isArray(_hydratedApps)) {
                        _hydratedApps = _hydratedApps.filter(a => a && String(a.connector_id ?? "") !== removedUuid);
                        _rebuildConnections();
                    }
                    commandDispatched("app_list", {});
                } else if (reply.ev === "error" || reply.ok === false) {
                    const errText = _humanizeError(reply.message ?? reply.code ?? "Could not remove app.");
                    appInstallError = errText;
                    actionHint = errText;
                    // Roll back optimistic removal in ConnectionsModel from authoritative _hydratedApps.
                    _rebuildConnections();
                }
            }
            if (opName === "vault_authorize_fill" && (reply.ev === "error" || reply.ok === false)) {
                const errMsg = _humanizeError(reply.message ?? reply.code ?? "Could not fill saved login.");
                lastRpcError = errMsg;
                if (activeBrowserLease) {
                    activeBrowserLease = Object.assign({}, activeBrowserLease, {
                        vaultFilled: false,
                        vaultError: errMsg
                    });
                    _syncBrowserStageFromLease(activeBrowserLease);
                }
            }
            if (opName === "connector_set_tier") {
                const cid = String(body.connection_id ?? body.connector_id ?? "");
                if (reply.ev === "error" || reply.ok === false) {
                    const prevMeta = (connectorMetaById && connectorMetaById[cid]) ? connectorMetaById[cid] : null;
                    const prevScope = (prevMeta && prevMeta.scope_label) ? String(prevMeta.scope_label) : "Read only";
                    const errCode = String(reply.code ?? "").trim().toLowerCase();
                    if (cid.length > 0) {
                        if (errCode === "reauth_required") {
                            const reqTier = String(reply.required_tier ?? reply.tier ?? body.tier ?? "").trim();
                            _setPendingReauthTier(cid, reqTier.length > 0 ? reqTier : "read_only");
                        }
                        connectionsModel.setScope(cid, prevScope);
                        _syncConnectionScopeStage(cid, prevScope);
                    }
                    lastScopeError = _humanizeError(
                        reply.message
                        ?? (errCode === "reauth_required"
                            ? "Additional permission requires signing in again."
                            : (reply.code ?? "Could not update permission."))
                    );
                } else {
                    lastScopeError = "";
                    const confirmedTier = String(reply.tier ?? body.tier ?? "");
                    const confirmedScope = _scopeLabelForTier(confirmedTier, true);
                    if (cid.length > 0) {
                        _setPendingReauthTier(cid, "");
                        _recordConnectorMeta(cid, confirmedScope, confirmedTier, undefined, true);
                        connectionsModel.setScope(cid, confirmedScope);
                        _syncConnectionScopeStage(cid, confirmedScope);
                    }
                }
            }
            if (opName === "connector_revoke") {
                const cid = String(body.connection_id ?? body.connector_id ?? "").trim();
                if (reply.ev === "error" || reply.ok === false) {
                    const prevMeta = (cid.length > 0 && connectorMetaById && connectorMetaById[cid]) ? connectorMetaById[cid] : null;
                    const prevScope = (prevMeta && prevMeta.scope_label) ? String(prevMeta.scope_label) : "Connected";
                    const errText = _humanizeError(reply.message ?? reply.code ?? "Could not disconnect account.");
                    lastScopeError = errText;
                    actionHint = errText;
                    if (cid.length > 0) {
                        connectionsModel.setScope(cid, prevScope);
                        _rebuildConnections();
                        _syncConnectionScopeStage(cid, prevScope);
                    }
                } else if (cid.length > 0) {
                    _setPendingReauthTier(cid, "");
                    lastScopeError = "";
                    _recordConnectorMeta(cid, "Not connected", "", undefined, false);
                    if (Array.isArray(_hydratedAccounts)) {
                        _hydratedAccounts = _hydratedAccounts.map(acc => {
                            if (acc && String(acc.connector_id ?? "") === cid)
                                return Object.assign({}, acc, { connected: false, status: "disconnected", scope_label: "Not connected" });
                            return acc;
                        });
                        _rebuildConnections();
                    }
                    _syncConnectionScopeStage(cid, "Not connected");
                }
            }
            if (opName === "lens_query" && body.app) {
                const appId = String(body.app);
                if (appId === "tacit.mail" || appId === "tacit.calendar") {
                    const lensOk = reply.ev !== "error" && reply.ok !== false;
                    _setNativeConnectorState(appId, lensOk, lensOk ? "Active" : "Not running");
                }
            }
            if (opName === "routine_pause" || opName === "routine_resume") {
                const rid = String(body.routine_id ?? "").trim();
                if ((reply.ev === "error" || reply.ok === false) && rid.length > 0)
                    routineToggleFailed(rid);
            }
            if (opName === "routine_delete" && reply.ev !== "error" && reply.ok !== false) {
                const rid = String(body.routine_id ?? "").trim();
                if (rid.length > 0) {
                    for (let i = routines.count - 1; i >= 0; i--) {
                        if (String(routines.get(i).entityId ?? "") === rid)
                            routines.remove(i, 1);
                    }
                }
            }
            if (opName === "memory_delete" && (reply.ev === "error" || reply.ok === false)) {
                const failedMemId = String(body.id ?? "").trim();
                memoryStatusNote = _humanizeError(reply.message ?? reply.code ?? "Could not remove memory note.");
                if (failedMemId.length > 0 && _pendingDeleteMemoryById && _pendingDeleteMemoryById[failedMemId]) {
                    const snap = _pendingDeleteMemoryById[failedMemId];
                    const pend = Object.assign({}, _pendingDeleteMemoryById);
                    delete pend[failedMemId];
                    _pendingDeleteMemoryById = pend;
                    if (!memoryItems.some(m => String(m.id ?? "") === failedMemId)) {
                        const restored = memoryItems.slice();
                        restored.unshift(snap);
                        memoryItems = restored;
                    }
                    if (deletedMemoryUndo && deletedMemoryUndo.item && String(deletedMemoryUndo.item.id ?? "") === failedMemId)
                        deletedMemoryUndo = null;
                }
                rpcCompleted(opName, reply);
                return;
            }
            if (opName === "send" && body.queued === true && reply.ev === "ok") {
                const sentTxt = String(body.text ?? "").trim();
                if (sentTxt.length > 0) {
                    const tid = "turn_" + (++_turnSeq);
                    const blk = {
                        blockId: tid,
                        blockKind: "turn",
                        role: "user",
                        body: sentTxt,
                        turnId: tid,
                        undoable: false
                    };
                    if (reqTaskId.length === 0 || reqTaskId === activeTaskId)
                        streamModel.upsertBlock(blk, true);
                    else
                        _upsertSnapshotBlock(reqTaskId, blk);
                }
            }
            dispatchEvent(reply, opName);
            rpcCompleted(opName, reply);
        });
    }

    function _plain(v) {
        if (v === null || v === undefined || typeof v !== "object")
            return v;
        try {
            return JSON.parse(JSON.stringify(v));
        } catch (e) {
            return v;
        }
    }

    function syncHostLive(rawLiveMap) {
        const liveMap = (rawLiveMap && typeof rawLiveMap === "object") ? rawLiveMap : null;
        if (hostBridge && hostBridge.connected === false) {
            handleHostDisconnected();
            return;
        }
        if (!liveMap)
            return;
        // Sync running status for cached background tasks whose sessions are known
        for (const tid in _taskSnapshots) {
            const snap = _taskSnapshots[tid];
            if (!snap || !snap.activeSessionId || tid === activeTaskId)
                continue;
            const bgSess = liveMap[snap.activeSessionId];
            if (bgSess && typeof bgSess === "object") {
                const bgSt = String(bgSess.state ?? "idle");
                snap.taskRunning = (bgSt === "working" || bgSt === "running");
            }
        }
        if (activeSessionId.length === 0)
            return;
        const s = liveMap[activeSessionId];
        if (!s || typeof s !== "object") {
            if (hostBridge && hostBridge.greeted === true && taskRunning) {
                taskRunning = false;
                activeSessionId = "";
                pendingAsks = [];
                _stoppingSid = "";
            }
            return;
        }
        const st = String(s.state ?? "idle");
        const isWorkingNow = (st === "working" || st === "running");
        if (_stoppingSid === activeSessionId) {
            if (!isWorkingNow)
                _stoppingSid = "";
            taskRunning = false;
        } else {
            taskRunning = isWorkingNow;
        }
        const pend = Array.isArray(s.pending) ? s.pending : [];
        pendingAsks = pend;
        const qList = Array.isArray(_suppressedAskQuestions) ? _suppressedAskQuestions.slice() : [];
        for (let i = 0; i < pend.length; i++) {
            const p = pend[i] || {};
            const toolName = String(p.tool ?? "");
            if (_isQuestionTool(toolName) && p.input) {
                if (Array.isArray(p.input.questions)) {
                    for (let q = 0; q < p.input.questions.length; q++) {
                        const qt = String((p.input.questions[q] && p.input.questions[q].question) ?? "").trim();
                        if (qt.length > 0 && qList.indexOf(qt) < 0)
                            qList.push(qt);
                    }
                } else if (p.input.question) {
                    const qt = String(p.input.question ?? "").trim();
                    if (qt.length > 0 && qList.indexOf(qt) < 0)
                        qList.push(qt);
                }
            } else if (toolName.toLowerCase() === "choose" && p.input && p.input.question) {
                const qt = String(p.input.question ?? "").trim();
                if (qt.length > 0 && qList.indexOf(qt) < 0)
                    qList.push(qt);
            }
        }
        _suppressedAskQuestions = qList;
        // If ACP already streamed a plain-text CLI `[1]` bullet fallback of this AskUserQuestion
        // right before `pending` arrived, remove that redundant unclickable prose block.
        if (qList.length > 0) {
            const m = streamModel.blocks;
            for (let bi = m.count - 1; bi >= 0; bi--) {
                const row = m.get(bi);
                if (!row) continue;
                if (String(row.blockKind) === "turn" && String(row.role) === "user")
                    break;
                if (String(row.blockKind) === "turn" && String(row.role) === "assistant") {
                    if (_isDuplicatePendingQuestionProse(String(row.body ?? ""))) {
                        streamModel.removeBlock(String(row.blockId ?? ""));
                    }
                }
            }
        }
    }

    function _isDuplicatePendingQuestionProse(text) {
        const s = String(text ?? "").trim();
        if (s.length === 0)
            return false;
        if (!/(?:^|\n)\s*(?:[-•*]|\d+\.)?\s*\[1\]/.test(s) || !/(?:^|\n)\s*(?:[-•*]|\d+\.)?\s*\[2\]/.test(s))
            return false;
        const qs = [];
        if (Array.isArray(pendingAsks)) {
            for (let i = 0; i < pendingAsks.length; i++) {
                const p = pendingAsks[i] || {};
                if (p.input && Array.isArray(p.input.questions)) {
                    for (let j = 0; j < p.input.questions.length; j++) {
                        const qt = String((p.input.questions[j] && p.input.questions[j].question) ?? "").trim();
                        if (qt.length > 0) qs.push(qt);
                    }
                }
            }
        }
        if (Array.isArray(_suppressedAskQuestions)) {
            for (let k = 0; k < _suppressedAskQuestions.length; k++) {
                const qt = String(_suppressedAskQuestions[k] ?? "").trim();
                if (qt.length > 0 && qs.indexOf(qt) < 0) qs.push(qt);
            }
        }
        for (let i = 0; i < qs.length; i++) {
            if (s.indexOf(qs[i]) >= 0)
                return true;
        }
        return false;
    }

    function answerPendingAsk(requestId, allow, inputObj, alwaysFlag, permissionsArr, msgText, skipUserBlock) {
        const rid = String(requestId ?? "").trim();
        const curList = Array.isArray(pendingAsks) ? pendingAsks.slice() : [];
        let targetAsk = null;
        const remaining = [];
        for (let i = 0; i < curList.length; i++) {
            const p = curList[i] || {};
            if (!targetAsk && (rid.length === 0 || String(p.request ?? "") === rid))
                targetAsk = p;
            else
                remaining.push(p);
        }
        if (!targetAsk && curList.length > 0)
            targetAsk = curList[0];
        const finalReqId = rid.length > 0 ? rid : String((targetAsk && targetAsk.request) ?? "");
        pendingAsks = remaining;
        if (activeTaskId.length > 0 && _questionKeptByTask && _questionKeptByTask[activeTaskId])
            delete _questionKeptByTask[activeTaskId];

        const targetTool = targetAsk ? String(targetAsk.tool ?? "") : "";
        const isQuestionOrChoose = _isQuestionTool(targetTool) || targetTool.trim().toLowerCase() === "choose";
        let headerOrShortQ = "";
        if (targetAsk && targetAsk.input && typeof targetAsk.input === "object") {
            const qArr = Array.isArray(targetAsk.input.questions) ? targetAsk.input.questions : null;
            if (qArr && qArr.length > 0 && qArr[0] && typeof qArr[0] === "object") {
                headerOrShortQ = String(qArr[0].header ?? "").trim();
                if (headerOrShortQ.length === 0)
                    headerOrShortQ = String(qArr[0].question ?? "").trim();
            } else {
                headerOrShortQ = String(targetAsk.input.header ?? targetAsk.input.question ?? "").trim();
            }
        }
        if (headerOrShortQ.length > 48)
            headerOrShortQ = headerOrShortQ.slice(0, 45) + "…";
        if (headerOrShortQ.length === 0)
            headerOrShortQ = "Question";

        let summary = "";
        if (allow && inputObj && typeof inputObj === "object") {
            if (inputObj.answers && typeof inputObj.answers === "object") {
                const seen = {};
                const vals = [];
                const prettifyPart = function(rawPart) {
                    const s = String(rawPart ?? "").trim();
                    if (s.length === 0) return "";
                    if (/^(file:\/\/)?\/[^\s]+$/.test(s)) {
                        const base = s.replace(/^file:\/\//, "").split("/").filter(Boolean).pop();
                        return base || s;
                    }
                    return s.replace(/(?:file:\/\/)?\/(?:[^\s,]+\/)+([^\s,]+)/g, "$1");
                };
                for (const k in inputObj.answers) {
                    const rawVal = String(inputObj.answers[k] ?? "").trim();
                    if (rawVal.length === 0) continue;
                    const lines = rawVal.split(/\n+/);
                    for (let li = 0; li < lines.length; li++) {
                        let ln = lines[li].trim();
                        if (/^Attached:\s*/i.test(ln)) {
                            const filesPart = ln.replace(/^Attached:\s*/i, "").split(",").map(prettifyPart).filter(Boolean);
                            for (let fi = 0; fi < filesPart.length; fi++) {
                                if (!seen[filesPart[fi]]) {
                                    seen[filesPart[fi]] = true;
                                    vals.push(filesPart[fi]);
                                }
                            }
                        } else {
                            const nice = prettifyPart(ln);
                            if (nice.length > 0 && !seen[nice]) {
                                seen[nice] = true;
                                vals.push(nice);
                            }
                        }
                    }
                }
                summary = vals.join(" · ");
            } else if (Array.isArray(inputObj.chosen)) {
                const names = inputObj.chosen.map(p => String(p).split("/").pop() || String(p));
                const note = String(inputObj.note ?? "").trim();
                summary = names.concat(note.length > 0 ? [note] : []).join(", ");
            }
        }
        if (skipUserBlock !== true) {
            if (allow && summary.length > 0) {
                const turnId = "turn_" + (++_turnSeq);
                streamModel.upsertBlock({
                    blockId: turnId,
                    blockKind: "turn",
                    role: "compact",
                    title: headerOrShortQ,
                    body: summary,
                    turnId: turnId,
                    meta: "",
                    undoable: false,
                    payload: {
                        role: "compact",
                        prompt: headerOrShortQ,
                        reply: summary
                    }
                }, true);
            } else if (!allow && isQuestionOrChoose) {
                const turnId = "turn_" + (++_turnSeq);
                streamModel.upsertBlock({
                    blockId: turnId,
                    blockKind: "turn",
                    role: "compact",
                    title: headerOrShortQ,
                    body: "Left to Assistant",
                    turnId: turnId,
                    meta: "",
                    undoable: false,
                    payload: {
                        role: "compact",
                        prompt: headerOrShortQ,
                        reply: "Left to Assistant"
                    }
                }, true);
            }
        }
        if (!hostBridge || typeof hostBridge.request !== "function" || activeSessionId.length === 0 || finalReqId.length === 0)
            return false;
        if (allow)
            taskRunning = true;
        const req = {
            op: "answer",
            id: activeSessionId,
            request: finalReqId,
            allow: Boolean(allow)
        };
        const resolvedPerms = (Array.isArray(permissionsArr) && permissionsArr.length > 0)
            ? permissionsArr
            : ((alwaysFlag === true && targetAsk && Array.isArray(targetAsk.suggestions) && targetAsk.suggestions.length > 0)
                ? targetAsk.suggestions
                : null);
        if (resolvedPerms)
            req.permissions = resolvedPerms;
        if (alwaysFlag === true)
            req.always = true;
        if (inputObj && typeof inputObj === "object")
            req.input = inputObj;
        const finalMsg = String(msgText ?? "").trim() || summary;
        if (finalMsg.length > 0)
            req.message = finalMsg;
        const restoreAsk = targetAsk;
        hostBridge.request(req, reply => {
            if (reply && typeof reply === "object") {
                if (reply.ev === "error" || reply.ok === false) {
                    const errRaw = String(reply.message ?? reply.code ?? "");
                    const staleReq = /no such request|already answered/i.test(errRaw);
                    if (staleReq)
                        return;
                    if (restoreAsk) {
                        const back = Array.isArray(pendingAsks) ? pendingAsks.slice() : [];
                        if (!back.some(a => a && String(a.request ?? "") === String(restoreAsk.request ?? ""))) {
                            back.unshift(restoreAsk);
                            pendingAsks = back;
                        }
                    }
                    actionHint = _humanizeError(errRaw || "Could not send response.");
                }
                dispatchEvent(reply, "answer");
            }
        });
        return true;
    }

    function _isValidClaudeUuid(raw) {
        const s = String(raw ?? "").trim();
        return /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(s);
    }

    function _effectiveSessionAgent() {
        const liveAg = (activeSessionId.length > 0 && hostBridge && hostBridge.live && hostBridge.live[activeSessionId])
            ? String(hostBridge.live[activeSessionId].agent ?? "").trim().toLowerCase()
            : "";
        if (liveAg.length > 0)
            return liveAg;
        const metaAg = (activeTaskId.length > 0 && _taskMetaById && _taskMetaById[activeTaskId])
            ? String(_taskMetaById[activeTaskId].agent ?? "").trim().toLowerCase()
            : "";
        if (metaAg.length > 0)
            return metaAg;
        return String(activeAgent ?? "").trim().toLowerCase();
    }

    function _isClaudeUndoCapable() {
        if (_effectiveSessionAgent() !== "claude" || activeSessionId.length === 0)
            return false;
        const caps = agentCapsFor("claude");
        return !(caps && caps.rewindFiles === false);
    }

    function _upsertAssistantProse(preferredId, body, statusVal, userUuidOpt) {
        const clean = _cleanAssistantProse(body);
        if (clean.length === 0 || _isDuplicatePendingQuestionProse(clean))
            return;
        const stStr = String(statusVal ?? "");
        const resolvedUuid = String(userUuidOpt !== undefined ? userUuidOpt : _currentTurnUserUuid).trim();
        const canRewind = stStr !== "error" && stStr !== "streaming" && _isClaudeUndoCapable() && _isValidClaudeUuid(resolvedUuid);
        // Deduplicate & merge streaming prefixes strictly within the current turn (after the latest user turn)
        // so identical short replies like "Done." in later turns are never dropped.
        const m = streamModel.blocks;
        if (preferredId && streamModel.indexOf(preferredId) >= 0) {
            if (canRewind)
                _turnUserUuidByBlockId[preferredId] = resolvedUuid;
            streamModel.upsertBlock({
                blockId: preferredId,
                blockKind: "turn",
                role: "assistant",
                body: clean,
                turnId: preferredId,
                status: stStr,
                user_uuid: canRewind ? resolvedUuid : "",
                undoable: canRewind
            }, true);
            return;
        }
        for (let i = m.count - 1; i >= 0; i--) {
            const b = m.get(i);
            if (!b) continue;
            if (String(b.blockKind) === "turn" && String(b.role) === "user")
                break;
            if (String(b.blockKind) === "turn" && String(b.role) === "assistant") {
                const prev = String(b.body ?? "").trim();
                const existingBid = String(b.blockId);
                if (prev === clean) {
                    const patch = {};
                    if (stStr.length > 0 && String(b.status ?? "") !== stStr)
                        patch.status = stStr;
                    if (canRewind && !b.undoable) {
                        _turnUserUuidByBlockId[existingBid] = resolvedUuid;
                        patch.undoable = true;
                        patch.user_uuid = resolvedUuid;
                    }
                    if (Object.keys(patch).length > 0)
                        streamModel.updateBlockFields(existingBid, patch, true);
                    return;
                }
                if (prev.length > 0 && (clean.indexOf(prev) === 0 || prev.indexOf(clean) === 0)) {
                    const keepBody = clean.length >= prev.length ? clean : prev;
                    if (canRewind)
                        _turnUserUuidByBlockId[existingBid] = resolvedUuid;
                    streamModel.upsertBlock({
                        blockId: existingBid,
                        blockKind: "turn",
                        role: "assistant",
                        body: keepBody,
                        turnId: existingBid,
                        status: stStr,
                        user_uuid: canRewind ? resolvedUuid : "",
                        undoable: canRewind
                    }, true);
                    return;
                }
            }
        }
        if (canRewind)
            _turnUserUuidByBlockId[preferredId] = resolvedUuid;
        streamModel.upsertBlock({
            blockId: preferredId,
            blockKind: "turn",
            role: "assistant",
            body: clean,
            turnId: preferredId,
            status: stStr,
            user_uuid: canRewind ? resolvedUuid : "",
            undoable: canRewind
        }, true);
    }

    function _recordActivityStep(toolId, toolName, inputObj, doneFlag, isErrFlag, targetTrailId) {
        const human = _toolHumanSummary(toolName, inputObj);
        if (!human)
            return;
        const tid = String(toolId ?? "").trim() || ("step_" + (++_turnSeq));
        const nextCalls = Array.isArray(liveToolCalls) ? liveToolCalls.slice() : [];
        let foundIdx = -1;
        for (let i = 0; i < nextCalls.length; i++) {
            if (nextCalls[i] && nextCalls[i].id === tid) {
                foundIdx = i;
                break;
            }
        }
        const entry = {
            id: tid,
            tool: String(toolName ?? ""),
            kind: human.kind || "other",
            verb: human.prompt || "Step",
            label: human.reply || "",
            done: Boolean(doneFlag),
            error: Boolean(isErrFlag)
        };
        if (foundIdx >= 0) {
            nextCalls[foundIdx] = Object.assign({}, nextCalls[foundIdx], entry, {
                label: entry.label.length > 0 ? entry.label : nextCalls[foundIdx].label
            });
        } else {
            nextCalls.push(entry);
        }
        liveToolCalls = nextCalls;

        // Maintain ONE calm collapsible activity_trail block per turn segment instead of duplicate trail blocks.
        let trailId = String(targetTrailId ?? "").trim();
        const m = streamModel.blocks;
        // First: if any activity_trail in the current turn already tracks this tool step ID, reuse it!
        if (tid.length > 0) {
            for (let bi = m.count - 1; bi >= 0; bi--) {
                const row = m.get(bi);
                if (!row) continue;
                if (String(row.blockKind) === "turn" && String(row.role) === "user")
                    break;
                if (String(row.blockKind) !== "activity_trail")
                    continue;
                const candBid = String(row.blockId ?? "");
                const candP = streamModel.payloadFor(candBid);
                if (candP && Array.isArray(candP.steps) && candP.steps.some(s => s && s.id === tid)) {
                    trailId = candBid;
                    break;
                }
            }
        }
        if (trailId.length > 0 && streamModel.indexOf(trailId) >= 0) {
            // Update the existing trail block in place (never duplicate at stream tail)
        } else {
            const lastRow = m.count > 0 ? m.get(m.count - 1) : null;
            if (lastRow && String(lastRow.blockKind) === "activity_trail") {
                trailId = String(lastRow.blockId);
            } else if (trailId.length === 0) {
                const actId = String(_activeTrailBlockId ?? "");
                if (actId.length > 0 && streamModel.indexOf(actId) >= 0) {
                    trailId = actId;
                } else {
                    trailId = "trail_" + (++_turnSeq);
                }
            }
            if (String(targetTrailId ?? "").trim().length === 0)
                _activeTrailBlockId = trailId;
        }
        const prevPayload = streamModel.payloadFor(trailId);
        const steps = (prevPayload && Array.isArray(prevPayload.steps)) ? prevPayload.steps.slice() : [];
        let stepIdx = -1;
        for (let i = 0; i < steps.length; i++) {
            if (steps[i] && steps[i].id === tid) {
                stepIdx = i;
                break;
            }
        }
        if (stepIdx >= 0) {
            steps[stepIdx] = Object.assign({}, steps[stepIdx], entry, {
                label: entry.label.length > 0 ? entry.label : steps[stepIdx].label
            });
        } else {
            steps.push(entry);
        }
        streamModel.upsertBlock({
            blockId: trailId,
            blockKind: "activity_trail",
            role: "assistant",
            title: human.prompt + (human.reply ? (" · " + human.reply) : ""),
            status: steps.some(s => s && !s.done) ? "running" : "done",
            payload: { steps: steps }
        }, true);
    }

    function _markActivityStepDone(toolUseId, isErrFlag) {
        const tid = String(toolUseId ?? "").trim();
        if (tid.length === 0)
            return;
        if (Array.isArray(liveToolCalls) && liveToolCalls.length > 0) {
            const nextCalls = liveToolCalls.map(c => (c && c.id === tid)
                ? Object.assign({}, c, { done: true, error: Boolean(isErrFlag) })
                : c);
            liveToolCalls = nextCalls;
        }
        const m = streamModel.blocks;
        for (let i = m.count - 1; i >= 0; i--) {
            const row = m.get(i);
            if (!row || String(row.blockKind) !== "activity_trail")
                continue;
            const bid = String(row.blockId ?? "");
            const p = streamModel.payloadFor(bid);
            if (!p || !Array.isArray(p.steps))
                continue;
            let hit = false;
            const nextSteps = p.steps.map(s => {
                if (s && s.id === tid) {
                    hit = true;
                    return Object.assign({}, s, { done: true, error: Boolean(isErrFlag) });
                }
                return s;
            });
            if (hit) {
                streamModel.upsertBlock({
                    blockId: bid,
                    blockKind: "activity_trail",
                    role: "assistant",
                    status: nextSteps.some(s => s && !s.done) ? "running" : "done",
                    payload: { steps: nextSteps }
                }, true);
                break;
            }
        }
    }

    function _finishAllRunningTrails() {
        if (Array.isArray(liveToolCalls) && liveToolCalls.some(c => c && !c.done)) {
            liveToolCalls = liveToolCalls.map(c => c ? Object.assign({}, c, { done: true }) : c);
        }
        const m = streamModel.blocks;
        for (let i = m.count - 1; i >= 0; i--) {
            const row = m.get(i);
            if (!row || String(row.blockKind) !== "activity_trail" || String(row.status) !== "running")
                continue;
            const bid = String(row.blockId ?? "");
            const p = streamModel.payloadFor(bid);
            if (p && Array.isArray(p.steps)) {
                const doneSteps = p.steps.map(s => s ? Object.assign({}, s, { done: true }) : s);
                streamModel.upsertBlock({
                    blockId: bid,
                    blockKind: "activity_trail",
                    role: "assistant",
                    status: "done",
                    payload: { steps: doneSteps }
                }, true);
            }
        }
    }

    function applyHostEvent(sid, seq, rawData) {
        const idStr = String(sid ?? "");
        // Qt 6 QML signals with `var` parameters marshal nested JS arrays as QVariantList (Array.isArray === false).
        const data = (rawData && typeof rawData === "object") ? _plain(rawData) : null;
        if (idStr.length === 0 || !data)
            return;
        const ownerTask = String(_taskBySessionId[idStr] ?? "");
        const isOtherTask = (ownerTask.length > 0 && activeTaskId.length > 0 && ownerTask !== activeTaskId)
            || (activeSessionId.length > 0 && idStr !== activeSessionId);
        if (isOtherTask) {
            if (ownerTask.length > 0) {
                const snap = _ensureTaskSnapshot(ownerTask);
                const bgT = String(data.type ?? "");
                if (bgT === "assistant" && data.message && Array.isArray(data.message.content)) {
                    const bgParts = [];
                    for (let i = 0; i < data.message.content.length; i++) {
                        const blk = data.message.content[i];
                        if (blk && blk.type === "text" && blk.text) {
                            const txt = String(blk.text).trim();
                            if (txt.length > 0) bgParts.push(txt);
                        }
                    }
                    if (bgParts.length > 0) {
                        const bid = "live_ev_" + String(data.message.id ?? seq);
                        _upsertSnapshotBlock(ownerTask, {
                            blockId: bid,
                            blockKind: "turn",
                            role: "assistant",
                            body: bgParts.join("\n\n"),
                            turnId: bid,
                            undoable: false
                        });
                    }
                } else if (bgT === "result") {
                    const bgResRaw = String(data.result ?? "").trim();
                    const bgErr = data.is_error === true || /acp\s+has\s+stopped/i.test(bgResRaw);
                    const bgRes = bgErr ? _humanizeError(bgResRaw) : bgResRaw;
                    if (bgRes.length > 0) {
                        const bid = "live_res_" + String(seq);
                        _upsertSnapshotBlock(ownerTask, {
                            blockId: bid,
                            blockKind: "turn",
                            role: "assistant",
                            body: bgRes,
                            status: bgErr ? "error" : "",
                            turnId: bid,
                            undoable: false
                        });
                    }
                    snap.taskRunning = false;
                }
            }
            return;
        }
        if (activeSessionId.length === 0) {
            activeSessionId = idStr;
            if (activeTaskId.length > 0)
                _taskBySessionId[idStr] = activeTaskId;
        }
        const t = String(data.type ?? "");
        if (t === "stream_event") {
            const evObj = (data.event && typeof data.event === "object") ? data.event : data;
            const evType = String(evObj.type ?? "");
            if (evType === "content_block_start") {
                const cb = evObj.content_block || {};
                const cbType = String(cb.type ?? "");
                if (cbType === "thinking") {
                    if (streamingThinking.length === 0)
                        streamingThinking = "Thinking…";
                } else if (cbType === "text") {
                    _activeTrailBlockId = "";
                    streamingThinking = "";
                    if (_streamBlockId.length === 0) {
                        _streamBlockId = "live_stream_" + (++_turnSeq);
                        streamingText = "";
                    }
                } else if (cbType === "tool_use") {
                    const tName = String(cb.name ?? "");
                    const tId = String(cb.id ?? ("st_" + seq));
                    const tInp = (cb.input && typeof cb.input === "object") ? cb.input : ({});
                    if (tName.length > 0) {
                        _updateActivePlanFromTool(tName, tInp, "");
                        _recordActivityStep(tId, tName, tInp, false, false);
                    }
                }
            } else if (evType === "content_block_delta") {
                const delta = evObj.delta || {};
                const dType = String(delta.type ?? "");
                if (dType === "thinking_delta" && delta.thinking) {
                    const chunk = String(delta.thinking);
                    const nextThink = (streamingThinking === "Thinking…" ? "" : streamingThinking) + chunk;
                    streamingThinking = nextThink.length > 480 ? nextThink.slice(nextThink.length - 480) : nextThink;
                } else if (dType === "text_delta" && delta.text) {
                    streamingThinking = "";
                    _activeTrailBlockId = "";
                    if (_streamBlockId.length === 0)
                        _streamBlockId = "live_stream_" + (++_turnSeq);
                    streamingText = streamingText + String(delta.text);
                    const cleanStream = _cleanAssistantProse(streamingText);
                    if (cleanStream.length > 0 && !_isDuplicatePendingQuestionProse(cleanStream)) {
                        streamModel.upsertBlock({
                            blockId: _streamBlockId,
                            blockKind: "turn",
                            role: "assistant",
                            body: cleanStream,
                            turnId: _streamBlockId,
                            status: "streaming",
                            undoable: false
                        }, false);
                    }
                }
            } else if (evType === "content_block_stop") {
                if (_streamBlockId.length > 0)
                    streamModel.flushPending();
            }
            return;
        }
        if (t === "assistant" && data.message && Array.isArray(data.message.content)) {
            const parts = [];
            for (let i = 0; i < data.message.content.length; i++) {
                const blk = data.message.content[i];
                if (blk && blk.type === "text" && blk.text) {
                    const txt = String(blk.text).trim();
                    if (txt.length > 0) parts.push(txt);
                } else if (blk && blk.type === "tool_use") {
                    const tName = String(blk.name ?? "");
                    const tId = String(blk.id ?? ("ev_" + seq + "_" + i));
                    const tInp = (blk.input && typeof blk.input === "object") ? blk.input : ({});
                    _updateActivePlanFromTool(tName, tInp, "");
                    _recordActivityStep(tId, tName, tInp, false, false);
                }
            }
            if (parts.length > 0) {
                const joined = parts.join("\n\n");
                if (_streamBlockId.length > 0 && streamModel.indexOf(_streamBlockId) >= 0) {
                    const cleanJoined = _cleanAssistantProse(joined);
                    if (cleanJoined.length > 0 && !_isDuplicatePendingQuestionProse(cleanJoined)) {
                        const canRewind = _isClaudeUndoCapable() && _isValidClaudeUuid(_currentTurnUserUuid);
                        if (canRewind)
                            _turnUserUuidByBlockId[_streamBlockId] = _currentTurnUserUuid;
                        streamModel.upsertBlock({
                            blockId: _streamBlockId,
                            blockKind: "turn",
                            role: "assistant",
                            body: cleanJoined,
                            turnId: _streamBlockId,
                            status: "",
                            user_uuid: canRewind ? _currentTurnUserUuid : "",
                            undoable: canRewind
                        }, true);
                    }
                } else {
                    const bid = "live_ev_" + String(data.message.id ?? seq);
                    _upsertAssistantProse(bid, joined, "", _currentTurnUserUuid);
                }
                streamingText = "";
                _streamBlockId = "";
                streamingThinking = "";
                _activeTrailBlockId = "";
            }
        } else if (t === "user") {
            const msgContent = (data.message && Array.isArray(data.message.content)) ? data.message.content : [];
            const isToolResultOnly = msgContent.length > 0 && msgContent.every(blk => blk && blk.type === "tool_result");
            const evUuid = String(data.uuid ?? data.rec ?? "").trim();
            if (!isToolResultOnly && _isValidClaudeUuid(evUuid))
                _currentTurnUserUuid = evUuid;
            for (let i = 0; i < msgContent.length; i++) {
                const blk = msgContent[i];
                if (blk && blk.type === "tool_result" && blk.tool_use_id) {
                    _markActivityStepDone(String(blk.tool_use_id), blk.is_error === true);
                }
            }
        } else if (t === "result") {
            streamModel.flushPending();
            _finishAllRunningTrails();
            const rawResTxt = String(data.result ?? "").trim();
            const isErrRes = data.is_error === true || /antigravity\s+acp\s+has\s+stopped|acp\s+has\s+stopped/i.test(rawResTxt);
            const resTxt = isErrRes ? _humanizeError(rawResTxt) : rawResTxt;
            if (resTxt.length > 0) {
                const bid = _streamBlockId.length > 0 ? _streamBlockId : ("live_res_" + String(seq));
                _upsertAssistantProse(bid, resTxt, isErrRes ? "error" : "");
            } else if (_streamBlockId.length > 0 && streamModel.indexOf(_streamBlockId) >= 0) {
                streamModel.updateBlockFields(_streamBlockId, { status: "" }, true);
            }
            streamingText = "";
            streamingThinking = "";
            _streamBlockId = "";
            _activeTrailBlockId = "";
            _stoppingSid = "";
            taskRunning = false;
            if (isErrRes) {
                activeTaskState = "failed";
                activeTaskReason = resTxt;
                if (_isSessionFatalError(rawResTxt, data))
                    activeSessionId = "";
            } else {
                if (activeTaskState === "running" || activeTaskState === "working")
                    activeTaskState = "done";
                if ((permissionMode === "plan" || assistantPlanMode)
                        && _effectiveSessionAgent() !== "claude"
                        && (!Array.isArray(pendingAsks) || pendingAsks.length === 0)) {
                    planModeExitOffered = true;
                }
            }
        }
    }

    function _toolHumanSummary(toolName, inputObj) {
        const raw = String(toolName ?? "").trim();
        if (raw.length === 0)
            return null;
        // Strip ACP 6-16 hex MCP prefixes if any survive into transcript items
        const t = raw.replace(/^mcp__[^_]+__(?:[0-9a-f]{6,16}_)?/i, "").replace(/^mcp_[^_]+_(?:[0-9a-f]{6,16}_)?/i, "");
        const low = t.toLowerCase();
        const inp = (inputObj && typeof inputObj === "object") ? inputObj : ({});
        if (low.indexOf("browser_browse") >= 0) {
            const u = String(inp.url ?? "");
            const host = u.replace(/^https?:\/\//, "").split("/")[0] || "web page";
            return { kind: "web", prompt: "Opened", reply: host };
        }
        if (low.indexOf("browser_act") >= 0) {
            const act = String(inp.action ?? "click");
            const lbl = String(inp.text ?? inp.value ?? (inp.element_id ? ("#" + inp.element_id) : "")).trim();
            if (act === "type") return { kind: "web", prompt: "Typed", reply: lbl ? ("\"" + lbl.slice(0, 48) + "\"") : "into page" };
            if (act === "scroll") return { kind: "web", prompt: "Scrolled", reply: String(inp.direction ?? "down") };
            if (act === "back") return { kind: "web", prompt: "Browser", reply: "Went back" };
            return { kind: "web", prompt: "Clicked", reply: lbl.length > 0 ? ("\"" + lbl.slice(0, 48) + "\"") : "on page" };
        }
        if (low.indexOf("query_mail") >= 0) {
            const q = String(inp.query ?? "").trim();
            return { kind: "mail", prompt: "Checked mail", reply: q.length > 0 ? ("\"" + q + "\"") : "inbox" };
        }
        if (low.indexOf("emit_a2ui") >= 0) {
            return { kind: "view", prompt: "Updated view", reply: String(inp.title ?? "") };
        }
        if (low.indexOf("show_view") >= 0) {
            const label = String(inp.title ?? inp.path ?? "").trim();
            return { kind: "edit", prompt: "Opened in panel", reply: label.length > 56 ? (label.slice(0, 53) + "…") : label };
        }
        if (low.indexOf("watch_routine") >= 0) {
            return { kind: "routine", prompt: "Saved routine", reply: String(inp.title ?? "") };
        }
        if (low === "askuserquestion" || low === "question" || low === "ask_question" || low === "request_user_input"
                || low === "choose"
                || low === "exitplanmode" || low === "plan_exit" || low === "enterplanmode"
                || low === "todowrite" || low === "taskcreate" || low === "taskupdate" || low === "tasklist" || low === "taskget" || low === "update_plan") {
            return null;
        }
        const shortHome = function(rawPath) {
            const p = String(rawPath ?? "").trim();
            if (p.length === 0) return "";
            const h = String(store.home ?? "").trim();
            if (h.length > 0 && p.indexOf(h) === 0)
                return "~" + p.slice(h.length);
            return p;
        };
        if (low === "read" || low === "read_file" || low === "view_file" || low === "view_image") {
            const p = String(inp.file_path ?? inp.path ?? inp.Path ?? "");
            const base = p.split("/").filter(x => x.length > 0).pop() || "file";
            return { kind: "read", prompt: "Checked", reply: base };
        }
        if (low === "edit" || low === "multiedit" || low === "edit_file" || low === "write" || low === "write_file" || low === "notebookedit" || low === "apply_patch" || low === "patch") {
            const p = String(inp.file_path ?? inp.path ?? inp.Path ?? inp.notebook_path ?? "");
            const base = p.split("/").filter(x => x.length > 0).pop() || "file";
            return { kind: "edit", prompt: low.indexOf("write") >= 0 ? "Wrote" : "Edited", reply: base };
        }
        if (low === "bash" || low === "run_command" || low === "shell" || low === "shell_command" || low === "exec_command"
                || low === "bashoutput" || low === "killshell" || low === "killbash" || low === "monitor" || low === "taskoutput" || low === "taskstop" || low === "manage_task") {
            const cmd = String(inp.description ?? inp.command ?? inp.cmd ?? inp.CommandLine ?? "").trim().split("\n")[0];
            return { kind: "run", prompt: "Ran", reply: cmd.length > 64 ? (cmd.slice(0, 61) + "…") : (cmd || "command") };
        }
        if (low === "grep" || low === "glob" || low === "find_by_name" || low === "search" || low === "find" || low === "ls" || low === "list" || low === "toolsearch" || low === "codesearch") {
            const pat = String(inp.pattern ?? inp.query ?? inp.Query ?? inp.glob ?? "").trim();
            const dir = shortHome(inp.path ?? inp.directory ?? inp.dir ?? "");
            const lbl = pat.length > 0 ? pat : (dir.length > 0 ? dir : "workspace");
            return { kind: "search", prompt: (low === "ls" || low === "list") ? "Checked" : "Searched", reply: lbl.length > 56 ? (lbl.slice(0, 53) + "…") : lbl };
        }
        if (low === "skill") {
            const sk = String(inp.skill ?? inp.name ?? inp.title ?? "").trim();
            return { kind: "other", prompt: "Used skill", reply: sk.length > 56 ? (sk.slice(0, 53) + "…") : sk };
        }
        if (low === "webfetch" || low === "websearch" || low === "search_web") {
            const q = String(inp.query ?? inp.url ?? "").trim();
            return { kind: "web", prompt: low.indexOf("fetch") >= 0 ? "Fetched" : "Searched web", reply: q.length > 56 ? (q.slice(0, 53) + "…") : q };
        }
        // Clean human fallback for any other tool / MCP action
        const cleanLabel = t.replace(/_/g, " ").replace(/\s+/g, " ").trim();
        const hint = String(inp.title ?? inp.query ?? inp.url ?? inp.path ?? inp.file_path ?? inp.action ?? "").trim();
        return {
            kind: "other",
            prompt: cleanLabel.charAt(0).toUpperCase() + cleanLabel.slice(1),
            reply: hint.length > 56 ? (hint.slice(0, 53) + "…") : hint
        };
    }

    function _humanTaskState(rawState) {
        const s = String(rawState ?? "").trim().toLowerCase();
        if (s === "running" || s === "working" || s === "active" || s === "committing_7s")
            return "Running";
        if (s === "needs_you" || s === "waiting" || s === "waiting_user" || s === "paused_drift")
            return "Needs you";
        if (s === "done" || s === "completed" || s === "finished" || s === "idle")
            return "Done";
        if (s === "failed" || s === "error" || s === "interrupted")
            return "Needs retry";
        if (s === "paused" || s === "paused_ram" || s === "paused_429")
            return "Paused";
        if (s === "stopped" || s === "cancelled" || s === "undone")
            return "Stopped";
        return s.length > 0 ? (s.charAt(0).toUpperCase() + s.slice(1)) : "";
    }

    function applyHostItems(sid, rawList, includeUser) {
        const idStr = String(sid ?? "");
        const plainList = (rawList && typeof rawList === "object" && typeof rawList.length === "number") ? _plain(rawList) : null;
        const list = Array.isArray(plainList) ? plainList : null;
        if (idStr.length === 0 || !list)
            return;
        const ownerTask = String(_taskBySessionId[idStr] ?? "");
        const isOtherTask = (ownerTask.length > 0 && activeTaskId.length > 0 && ownerTask !== activeTaskId)
            || (activeSessionId.length > 0 && idStr !== activeSessionId);
        if (isOtherTask) {
            if (ownerTask.length > 0) {
                for (let i = 0; i < list.length; i++) {
                    const it = list[i];
                    if (!it || typeof it !== "object") continue;
                    const kind = String(it.kind ?? "");
                    const role = String(it.role ?? "");
                    if ((role === "assistant" || (includeUser === true && role === "user")) && kind === "text") {
                        const rawTxt = String(it.text ?? "").trim();
                        const body = role === "user"
                            ? _cleanUserPrompt(rawTxt)
                            : (role === "assistant" && /acp\s+has\s+stopped/i.test(rawTxt)
                                ? _humanizeError(rawTxt)
                                : rawTxt);
                        if (body.length > 0) {
                            const bid = "tr_" + role + "_" + String(it.id ?? ("idx_" + i));
                            _upsertSnapshotBlock(ownerTask, {
                                blockId: bid,
                                blockKind: "turn",
                                role: role,
                                body: body,
                                turnId: bid,
                                undoable: false
                            });
                        }
                    }
                }
            }
            return;
        }
        if (activeSessionId.length === 0) {
            const liveMap = (hostBridge && hostBridge.live && typeof hostBridge.live === "object") ? hostBridge.live : null;
            const hostGreeted = Boolean(hostBridge && hostBridge.greeted);
            const isLive = !hostGreeted || (liveMap && Boolean(liveMap[idStr]));
            if (!includeUser || isLive)
                activeSessionId = idStr;
            if (activeTaskId.length > 0)
                _taskBySessionId[idStr] = activeTaskId;
        }

        // When receiving live full-session items pushes (includeUser !== true), skip earlier turns
        // before the latest user prompt so historical tools never bleed under the newest prompt.
        let startIdx = 0;
        if (includeUser !== true) {
            for (let k = list.length - 1; k >= 0; k--) {
                const itK = list[k];
                if (itK && String(itK.role ?? "") === "user" && String(itK.kind ?? "") === "text") {
                    startIdx = k + 1;
                    break;
                }
            }
        }
        let turnTrailId = "";
        let turnUserUuid = "";
        if (includeUser !== true) {
            for (let k = list.length - 1; k >= 0; k--) {
                const itK = list[k];
                if (itK && String(itK.role ?? "") === "user") {
                    const recK = String(itK.rec ?? itK.uuid ?? itK.message_uuid ?? "").trim();
                    if (_isValidClaudeUuid(recK)) {
                        turnUserUuid = recK;
                        _currentTurnUserUuid = recK;
                    }
                    if (String(itK.kind ?? "") === "text")
                        break;
                }
            }
        }
        for (let i = startIdx; i < list.length; i++) {
            const it = list[i];
            if (!it || typeof it !== "object")
                continue;
            const kind = String(it.kind ?? "");
            const role = String(it.role ?? "");
            if (kind === "tool" || kind === "tool_use") {
                const tName = String(it.tool ?? it.name ?? "");
                const tId = String(it.id ?? ("it_" + i));
                const hasObjInput = it.input !== null && typeof it.input === "object";
                const hasTaskInput = it.task !== null && typeof it.task === "object";
                const sumStr = String(it.summary ?? "").trim();
                const effectiveInput = hasObjInput
                    ? it.input
                    : (hasTaskInput
                        ? it.task
                        : (sumStr.length > 0 ? { title: sumStr, path: sumStr, query: sumStr, url: sumStr } : null));
                _updateActivePlanFromTool(tName, effectiveInput, it.result);
                if (turnTrailId.length === 0) {
                    if (includeUser !== true) {
                        const bm = streamModel.blocks;
                        for (let bi = bm.count - 1; bi >= 0; bi--) {
                            const br = bm.get(bi);
                            if (!br) continue;
                            if (String(br.blockKind) === "turn" && String(br.role) === "user")
                                break;
                            if (String(br.blockKind) === "activity_trail") {
                                turnTrailId = String(br.blockId ?? "");
                                break;
                            }
                        }
                        if (turnTrailId.length === 0 && _activeTrailBlockId.length > 0 && streamModel.indexOf(_activeTrailBlockId) >= 0)
                            turnTrailId = _activeTrailBlockId;
                    }
                    if (turnTrailId.length === 0)
                        turnTrailId = "trail_tr_" + i;
                }
                _recordActivityStep(tId, tName, effectiveInput, it.result !== undefined, it.error === true, turnTrailId);
            } else if (role === "user" && kind === "text") {
                turnTrailId = "";
                const recUuid = String(it.rec ?? it.uuid ?? it.message_uuid ?? "").trim();
                if (_isValidClaudeUuid(recUuid)) {
                    turnUserUuid = recUuid;
                    _currentTurnUserUuid = recUuid;
                } else {
                    turnUserUuid = "";
                }
                if (includeUser !== true)
                    continue;
                const body = _cleanUserPrompt(String(it.text ?? ""));
                if (body.length > 0) {
                    const bid = "tr_user_" + String(it.id ?? ("idx_" + i));
                    if (streamModel.indexOf(bid) >= 0)
                        continue;
                    // Only dedup against the immediately trailing user block (e.g. local optimistic turn)
                    // so legitimate repeated prompts ("Yes", "Continue") in later turns are preserved.
                    const m = streamModel.blocks;
                    let dup = false;
                    for (let j = m.count - 1; j >= 0; j--) {
                        const row = m.get(j);
                        if (!row) continue;
                        if (String(row.blockKind) === "turn" && String(row.role) === "assistant")
                            break;
                        if (String(row.blockKind) === "turn" && String(row.role) === "user" && String(row.body ?? "").trim() === body) {
                            dup = true;
                            break;
                        }
                    }
                    if (!dup) {
                        streamModel.upsertBlock({
                            blockId: bid,
                            blockKind: "turn",
                            role: "user",
                            body: body,
                            turnId: bid,
                            user_uuid: turnUserUuid,
                            undoable: false
                        }, true);
                    }
                }
            } else if (role === "assistant" && kind === "text") {
                turnTrailId = "";
                const rawBody = String(it.text ?? "").trim();
                const isErrTxt = /antigravity\s+acp\s+has\s+stopped|acp\s+has\s+stopped/i.test(rawBody);
                const body = isErrTxt ? _humanizeError(rawBody) : rawBody;
                if (body.length > 0) {
                    const bid = "live_asst_" + String(it.id ?? ("idx_" + i));
                    _upsertAssistantProse(bid, body, isErrTxt ? "error" : "", turnUserUuid);
                }
            }
        }
    }

    onCommandDispatched: (op, payload) => _routeCommand(op, payload)

    function _syncSimpleList(targetModel, items, keyField, normalizer) {
        const src = Array.isArray(items) ? items : [];
        const idxByKey = {};
        for (let i = 0; i < targetModel.count; i++)
            idxByKey[targetModel.get(i)[keyField]] = i;

        const keep = {};
        for (let i = 0; i < src.length; i++) {
            const norm = normalizer(src[i]);
            const key = norm[keyField];
            if (!key)
                continue;
            keep[key] = true;
            const idx = idxByKey[key];
            if (idx !== undefined && idx >= 0 && idx < targetModel.count) {
                const cur = targetModel.get(idx);
                for (const k in norm) {
                    if (k === keyField)
                        continue;
                    if (cur[k] !== norm[k])
                        targetModel.setProperty(idx, k, norm[k]);
                }
            } else {
                idxByKey[key] = targetModel.count;
                targetModel.append(norm);
            }
        }

        for (let i = targetModel.count - 1; i >= 0; i--) {
            if (!keep[targetModel.get(i)[keyField]])
                targetModel.remove(i, 1);
        }
        if (targetModel === needsYou || targetModel === tasks)
            store._needsRev = store._needsRev + 1;
    }

    function _normalizeRowItem(item, fallbackPrefix) {
        const src = item || {};
        const idVal = String(src.entityId ?? src.taskId ?? src.task_id ?? src.routineId ?? src.routine_id ?? src.id ?? (fallbackPrefix + "_" + Math.random().toString(36).slice(2, 8)));
        const handle = src.objectHandle ?? src.object_handle ?? null;
        let handleJson = "";
        if (handle) {
            try { handleJson = JSON.stringify(handle); } catch (e) { handleJson = ""; }
        }
        return {
            entityId: idVal,
            taskId: String(src.taskId ?? src.task_id ?? idVal),
            icon: String(src.icon ?? "description"),
            title: String(src.title ?? src.display_name ?? ""),
            beside: String(src.beside ?? src.subtitle ?? src.summary ?? ""),
            trailingText: String(src.trailingText ?? src.trailing_text ?? src.stateLabel ?? src.meta ?? ""),
            riskTone: Boolean(src.riskTone ?? src.risk_tone ?? false),
            peekable: Boolean(src.peekable ?? (handle !== null)),
            isRoutine: Boolean(src.isRoutine ?? src.is_routine ?? (src.kind === "routine")),
            state: String(src.state ?? src.sm_state ?? ""),
            objectHandleJson: handleJson
        };
    }

    function _upsertRecentTask(taskId, title, icon, trailingText, stateVal, besideText) {
        const tid = String(taskId ?? "").trim();
        if (tid.length === 0)
            return;
        if (tid.indexOf("mail://") === 0 || tid.indexOf("drift_") === 0)
            return;
        const stNorm = String(stateVal ?? "").trim().toLowerCase();
        if (stNorm === "paused_drift")
            return;

        const nextTitle = String(title || tid);
        const nextBeside = besideText !== undefined ? String(besideText) : "";
        const nextState = stNorm.length > 0 ? stNorm : "running";
        const nextTrailing = (trailingText !== undefined && String(trailingText).length > 0)
            ? String(trailingText)
            : (_humanTaskState(nextState) || "Running");
        const nextRisk = nextState === "failed" || nextState === "interrupted" || nextState === "needs_you" || nextState === "waiting_user";

        // Enforce 1 item per task, 0 standing routines, max 4 recent items
        for (let i = 0; i < recentItems.count; i++) {
            const row = recentItems.get(i);
            if (row.taskId === tid || row.entityId === tid) {
                if (title && row.title !== nextTitle)
                    recentItems.setProperty(i, "title", nextTitle);
                if (besideText !== undefined && row.beside !== nextBeside)
                    recentItems.setProperty(i, "beside", nextBeside);
                if (trailingText !== undefined && row.trailingText !== nextTrailing)
                    recentItems.setProperty(i, "trailingText", nextTrailing);
                if (stateVal !== undefined && row.state !== nextState)
                    recentItems.setProperty(i, "state", nextState);
                if (row.riskTone !== nextRisk)
                    recentItems.setProperty(i, "riskTone", nextRisk);
                if (i > 0)
                    recentItems.move(i, 0, 1);
                return;
            }
        }

        recentItems.insert(0, {
            entityId: tid,
            taskId: tid,
            icon: String(icon ?? "description"),
            title: nextTitle,
            beside: nextBeside,
            trailingText: nextTrailing,
            riskTone: nextRisk,
            peekable: false,
            isRoutine: false,
            state: nextState,
            objectHandleJson: ""
        });

        while (recentItems.count > 4)
            recentItems.remove(recentItems.count - 1, 1);
    }

    function startNewAsk() {
        if (activePlace === "task" && activeTaskId.length > 0)
            _saveActiveTaskSnapshot();
        activeTaskId = "";
        activeTaskTitle = "";
        activeTaskState = "";
        activeTaskReason = "";
        activeTaskRev = 0;
        activeSessionId = "";
        taskRunning = false;
        pendingAsks = [];
        _suppressedAskQuestions = [];
        liveToolCalls = [];
        streamingText = "";
        streamingThinking = "";
        _streamBlockId = "";
        _activeTrailBlockId = "";
        _currentTurnUserUuid = "";
        _pendingPreStartQueue = [];
        _cancelOnStart = false;
        _stoppingSid = "";
        actionHint = "";
        activePlan = null;
        planModeExitOffered = false;
        activeTurnStartMs = 0;
        activeBrowserLease = null;
        lastClosedStage = null;
        clearScope();
        streamModel.resetBlocks([]);
        queuedInputs.clear();
        stageStack.clear();
        activePlace = "today";
        placeOpened("today");
    }

    readonly property string resolvedActiveAgent: {
        if (activeAgent.length > 0)
            return activeAgent;
        if (accountsModel && Array.isArray(accountsModel.walledReadyAgents) && accountsModel.walledReadyAgents.length > 0)
            return String(accountsModel.walledReadyAgents[0]);
        if (accountsModel && Array.isArray(accountsModel.readyAgents) && accountsModel.readyAgents.length > 0)
            return String(accountsModel.readyAgents[0]);
        if (hostBridge && hostBridge.agents && typeof hostBridge.agents === "object") {
            const ks = Object.keys(hostBridge.agents);
            for (let i = 0; i < ks.length; i++) {
                const e = hostBridge.agents[ks[i]];
                if (e && e.installed !== false && e.signedIn !== false)
                    return ks[i];
            }
            if (ks.length > 0)
                return ks[0];
        }
        return "";
    }

    function openPlace(place) {
        const next = String(place || "today");
        if (activePlace === "task" && next !== "task" && activeTaskId.length > 0)
            _saveActiveTaskSnapshot();
        activePlace = next;
        if (next !== "task") {
            clearScope();
            stageStack.clear();
        }
        if (next === "tasks" && hostBridge && typeof hostBridge.request === "function") {
            commandDispatched("task_sm_list", {});
            commandDispatched("routine_list", {});
        } else if (next === "memory" && hostBridge && typeof hostBridge.request === "function") {
            loadMemory();
        }
        placeOpened(next);
    }

    function _prettyAgentLabel(agentId) {
        const a = String(agentId ?? "").trim().toLowerCase();
        if (a === "claude") return "Claude";
        if (a === "codex") return "Codex";
        if (a === "opencode") return "OpenCode";
        if (a === "antigravity") return "Antigravity";
        if (a === "pi") return "Pi";
        return a.length > 0 ? (a.charAt(0).toUpperCase() + a.slice(1)) : "Agent";
    }

    function setAssistantAgentAccount(agentId, accountId, keepForFolder) {
        const next = String(agentId ?? "").trim();
        const acct = String(accountId ?? "").trim();
        if (next.length === 0)
            return;
        store._userPickedAgent = true;
        const agentChanged = next !== activeAgent;
        const acctChanged = acct !== activeAccount;
        if (agentChanged) {
            activeModel = "";
            activeEffort = "";
            activeAgent = next;
        }
        activeAccount = acct;
        if ((agentChanged || acctChanged) && activePlace === "task" && activeSessionId.length > 0)
            actionHint = "Switched to " + _prettyAgentLabel(next) + " — applies to your next new ask.";
        if (keepForFolder && accountsModel && accountsModel.available && workingDir.startsWith("/")) {
            const runPatch = {};
            runPatch[next] = { account: acct };
            accountsModel.setDefaults(workingDir, { agent: next, run: runPatch });
        }
        if (accountsModel && accountsModel.available && typeof accountsModel.catalog === "function")
            accountsModel.catalog(next, acct, workingDir);
    }

    function setAssistantAgent(agentId) {
        setAssistantAgentAccount(agentId, "", false);
    }

    function _rememberRecentModel(agentId, modelId) {
        const ag = String(agentId ?? "").trim();
        const mid = String(modelId ?? "").trim();
        if (ag.length === 0 || mid.length === 0 || mid === "default")
            return;
        const prev = Array.isArray(recentModelsByAgent[ag]) ? recentModelsByAgent[ag] : [];
        const nextList = [mid].concat(prev.filter(x => x !== mid)).slice(0, 6);
        const nextMap = Object.assign({}, recentModelsByAgent);
        nextMap[ag] = nextList;
        recentModelsByAgent = nextMap;
    }

    function _liveSessionMatchesActiveAgent() {
        if (activeSessionId.length === 0)
            return false;
        const ag = resolvedActiveAgent;
        const live = (hostBridge && hostBridge.live && typeof hostBridge.live === "object")
            ? hostBridge.live[activeSessionId]
            : null;
        if (live && live.tool && String(live.tool).length > 0 && ag.length > 0)
            return String(live.tool) === ag;
        const meta = activeTaskId.length > 0 ? (_taskMetaById[activeTaskId] || null) : null;
        const mh = meta ? String(meta.harness ?? meta.agent ?? meta.tool ?? "") : "";
        if (mh.length > 0 && mh !== "builtin_multi" && ag.length > 0)
            return mh === ag;
        return true;
    }

    function setAssistantModelEffort(modelId, effortLevel, keepForFolder) {
        const rawModel = String(modelId ?? "").trim();
        const nextEffort = String(effortLevel ?? "").trim();
        const prevEffort = String(activeEffort ?? "").trim();
        const ag = resolvedActiveAgent;
        store._userPickedRunOpts = true;
        activeModel = rawModel === "default" ? "" : rawModel;
        activeEffort = nextEffort;
        if (activeModel.length > 0 && ag.length > 0)
            _rememberRecentModel(ag, activeModel);
        const caps = agentCapsFor(ag);
        if (_liveSessionMatchesActiveAgent()) {
            const wireModel = activeModel.length > 0 ? activeModel : (rawModel === "default" ? "default" : "");
            if (wireModel.length > 0 && (!caps || caps.liveModel !== false))
                commandDispatched("model", { id: activeSessionId, model: wireModel });
            if ((activeEffort.length > 0 || (effortLevel === "" && prevEffort.length > 0)) && (!caps || caps.liveEffort !== false))
                commandDispatched("effort", { id: activeSessionId, effort: activeEffort.length > 0 ? activeEffort : "default" });
        }
        if (keepForFolder && accountsModel && accountsModel.available && workingDir.startsWith("/") && ag.length > 0) {
            const runPatch = {};
            runPatch[ag] = { model: activeModel || "default", effort: activeEffort };
            accountsModel.setDefaults(workingDir, { run: runPatch });
        }
    }

    function setAssistantModel(modelId) {
        setAssistantModelEffort(modelId, activeEffort, false);
    }

    function setAssistantEffort(effortLevel) {
        const next = String(effortLevel ?? "").trim();
        const ag = resolvedActiveAgent;
        store._userPickedRunOpts = true;
        activeEffort = next;
        const caps = agentCapsFor(ag);
        if (_liveSessionMatchesActiveAgent() && (!caps || caps.liveEffort !== false))
            commandDispatched("effort", { id: activeSessionId, effort: next.length > 0 ? next : "default" });
    }

    function setPermissionMode(modeVal, keepForFolder) {
        const next = String(modeVal ?? "auto").trim();
        const allowed = { "auto": true, "manual": true, "acceptEdits": true, "plan": true, "bypassPermissions": true };
        if (!allowed[next])
            return;
        const ag = resolvedActiveAgent;
        store._userPickedRunOpts = true;
        permissionMode = next;
        assistantPlanMode = (next === "plan");
        const caps = agentCapsFor(ag);
        if (_liveSessionMatchesActiveAgent() && (!caps || caps.liveMode !== false))
            commandDispatched("mode", { id: activeSessionId, mode: next });
        if (keepForFolder && accountsModel && accountsModel.available && workingDir.startsWith("/"))
            accountsModel.setDefaults(workingDir, { mode: next });
    }

    function loadMemory() {
        if (!hostBridge || !hostBridge.connected) {
            memoryLoaded = true;
            memoryError = "Offline — reconnect to load saved memory.";
            return;
        }
        memoryError = "";
        commandDispatched("memory_list", {});
    }

    function saveMemory(id, key, value, scope, enabled) {
        const cleanVal = String(value ?? "").trim();
        if (cleanVal.length === 0)
            return false;
        if (!hostBridge || !hostBridge.connected) {
            memoryStatusNote = "Offline — reconnect to save memory notes.";
            return false;
        }
        const req = {
            value: cleanVal,
            scope: String(scope ?? "global").trim() || "global",
            source: "user"
        };
        const cleanId = String(id ?? "").trim();
        const cleanKey = String(key ?? "").trim();
        if (cleanId.length > 0)
            req.id = cleanId;
        if (cleanKey.length > 0)
            req.key = cleanKey;
        if (enabled !== undefined)
            req.enabled = Boolean(enabled);
        memoryStatusNote = "";
        commandDispatched("memory_set", req);
        return true;
    }

    function toggleMemoryEnabled(item) {
        if (!item || !item.id)
            return false;
        if (!hostBridge || !hostBridge.connected) {
            memoryStatusNote = "Offline — reconnect to update memory notes.";
            return false;
        }
        const nextOn = item.enabled === false;
        memoryStatusNote = "";
        commandDispatched("memory_set", {
            id: String(item.id),
            value: String(item.value ?? item.text ?? ""),
            scope: String(item.scope ?? "global"),
            enabled: nextOn
        });
        return true;
    }

    function deleteMemory(id) {
        const cleanId = String(id ?? "").trim();
        if (cleanId.length === 0)
            return false;
        if (!hostBridge || !hostBridge.connected) {
            memoryStatusNote = "Offline — reconnect to remove memory notes.";
            return false;
        }
        const found = memoryItems.find(m => String(m.id ?? "") === cleanId) || null;
        if (found) {
            const snap = Object.assign({}, found);
            deletedMemoryUndo = { item: snap, at: Date.now() };
            const pend = Object.assign({}, _pendingDeleteMemoryById);
            pend[cleanId] = snap;
            _pendingDeleteMemoryById = pend;
        }
        memoryItems = memoryItems.filter(m => String(m.id ?? "") !== cleanId);
        memoryStatusNote = "";
        commandDispatched("memory_delete", { id: cleanId });
        return true;
    }

    function undoDeleteMemory() {
        const u = deletedMemoryUndo;
        if (!u || !u.item)
            return false;
        const it = u.item;
        const ok = saveMemory("", it.key ?? "", it.value ?? it.text ?? "", it.scope ?? "global", it.enabled !== false);
        if (ok)
            deletedMemoryUndo = null;
        return ok;
    }

    function setWorkingDirectory(dirPath) {
        const clean = String(dirPath ?? "").trim().replace(/^file:\/\//i, "");
        if (clean.length > 0 && clean !== workingDir) {
            workingDir = clean;
            if (activePlace === "task" && activeSessionId.length > 0)
                actionHint = "Folder changed — applies to your next new ask.";
            if (!store._userPickedAgent && !store._userPickedRunOpts)
                resolveDefaultsFromAccounts(true);
        }
    }

    function stopActiveTask() {
        streamingThinking = "";
        if (activeSessionId.length === 0) {
            _cancelOnStart = true;
            if (activeTaskId.length > 0) {
                _cancelOnStartByTask[activeTaskId] = true;
                delete _pendingPreStartQueueByTask[activeTaskId];
            }
            _pendingPreStartQueue = [];
            for (let i = queuedInputs.count - 1; i >= 0; i--) {
                if (String(queuedInputs.get(i).queueId).indexOf("pre_") === 0)
                    queuedInputs.remove(i, 1);
            }
            _renumberQueue();
            taskRunning = false;
            return;
        }
        _stoppingSid = activeSessionId;
        taskRunning = false;
        commandDispatched("interrupt", { id: activeSessionId, task_id: activeTaskId });
    }

    function renameTask(taskId, nextTitle) {
        const tid = String(taskId ?? "").trim();
        const titleClean = String(nextTitle ?? "").trim();
        if (tid.length === 0 || titleClean.length === 0)
            return false;
        if (tid === activeTaskId)
            activeTaskTitle = titleClean;
        if (_taskMetaById[tid])
            _taskMetaById[tid].title = titleClean;
        if (_taskSnapshots[tid])
            _taskSnapshots[tid].title = titleClean;
        for (let i = 0; i < tasks.count; i++) {
            if (tasks.get(i).taskId === tid) {
                tasks.setProperty(i, "title", titleClean);
                break;
            }
        }
        for (let i = 0; i < recentItems.count; i++) {
            if (recentItems.get(i).taskId === tid) {
                recentItems.setProperty(i, "title", titleClean);
                break;
            }
        }
        for (let i = 0; i < _hydratedNeeds.length; i++) {
            if (_hydratedNeeds[i] && (_hydratedNeeds[i].taskId === tid || _hydratedNeeds[i].entityId === tid))
                _hydratedNeeds[i] = Object.assign({}, _hydratedNeeds[i], { title: titleClean });
        }
        for (let i = 0; i < _hydratedInterrupted.length; i++) {
            if (_hydratedInterrupted[i] && (_hydratedInterrupted[i].taskId === tid || _hydratedInterrupted[i].entityId === tid))
                _hydratedInterrupted[i] = Object.assign({}, _hydratedInterrupted[i], { title: titleClean });
        }
        _syncFilteredNeedsAndInterrupted();
        commandDispatched("task_update", { id: tid, title: titleClean });
        return true;
    }

    function deleteTask(taskId) {
        const tid = String(taskId ?? "").trim();
        if (tid.length === 0)
            return false;
        commandDispatched("task_delete", { id: tid });
        return true;
    }

    function retryLastTurn(targetTurnId) {
        let promptToSend = "";
        const m = streamModel.blocks;
        let stopAt = m.count - 1;
        if (targetTurnId && String(targetTurnId).length > 0) {
            const idx = streamModel.indexOf(String(targetTurnId));
            if (idx >= 0) stopAt = idx;
        }
        for (let i = stopAt; i >= 0; i--) {
            const row = m.get(i);
            if (row && String(row.blockKind) === "turn" && String(row.role) === "user") {
                promptToSend = String(row.body ?? "").trim();
                break;
            }
        }
        if (promptToSend.length === 0 && activeTaskId.length > 0)
            promptToSend = String(_lastSentPromptByTask[activeTaskId] ?? "").trim();
        if (promptToSend.length === 0)
            return false;
        return submitComposer(promptToSend);
    }

    function openTask(taskId, title) {
        const tid = String(taskId ?? "").trim();
        if (tid.length === 0 || tid.indexOf("mail://") === 0)
            return;
        const prevTaskId = String(activeTaskId ?? "");
        if (prevTaskId.length > 0 && prevTaskId !== tid)
            _saveActiveTaskSnapshot();
        _currentTurnUserUuid = "";

        activeTaskId = tid;
        if (title !== undefined && String(title).length > 0) {
            activeTaskTitle = String(title);
        } else if (_taskSnapshots[tid] && _taskSnapshots[tid].title) {
            activeTaskTitle = String(_taskSnapshots[tid].title);
        } else if (_taskMetaById[tid] && _taskMetaById[tid].title) {
            activeTaskTitle = String(_taskMetaById[tid].title);
        }
        activePlace = "task";

        if (prevTaskId !== tid) {
            _restoreTaskSnapshot(tid);
        }

        let knownState = activeTaskState || (taskRunning ? "running" : "done");
        let knownBeside = "";
        let knownTrailing = "";
        let skipRecent = false;
        for (let i = 0; i < tasks.count; i++) {
            const tr = tasks.get(i);
            if (tr && (tr.taskId === tid || tr.entityId === tid)) {
                knownState = String(tr.state ?? knownState);
                knownBeside = String(tr.beside ?? "");
                knownTrailing = String(tr.trailingText ?? "");
                if (activeTaskTitle.length === 0 && tr.title)
                    activeTaskTitle = String(tr.title);
                if (activeTaskState.length === 0)
                    activeTaskState = knownState;
                if (knownState === "paused_drift" || tr.isRoutine)
                    skipRecent = true;
                break;
            }
        }
        if (!skipRecent)
            _upsertRecentTask(tid, activeTaskTitle, "description", knownTrailing || _humanTaskState(knownState), knownState, knownBeside);
        commandDispatched("open_task", { task_id: tid });
        if (!_hydratedTaskIds[tid])
            _hydrateTaskFromHost(tid);
        taskOpened(tid);
    }

    function openRoutine(routineId, title) {
        const rid = String(routineId ?? "").trim();
        if (rid.length === 0)
            return;
        if (activePlace === "task" && activeTaskId.length > 0 && activeTaskId !== rid)
            _saveActiveTaskSnapshot();
        activeTaskId = rid;
        activeTaskTitle = String(title ?? "").trim() || _routineTitleForId(rid) || "Standing routine";
        activeTaskState = "ready";
        activeSessionId = "";
        taskRunning = false;
        activePlace = "task";
        streamModel.resetBlocks([]);
        stageStack.clear();
        commandDispatched("routine_get", { routine_id: rid });
        taskOpened(rid);
    }

    function setActiveTaskTab(tabId) {
        const next = String(tabId ?? "");
        if (next.length === 0 || activeTaskTab === next)
            return;
        activeTaskTab = next;
    }

    function steerWorker(workerId, label) {
        const wid = String(workerId ?? "");
        scopedWorkerId = wid;
        if (label !== undefined && String(label).length > 0) {
            scopedWorkerLabel = String(label);
        } else {
            const w = workerModel.workerById(wid);
            scopedWorkerLabel = w ? w.title : wid;
        }
        workerModel.selectedWorkerId = wid;
        workerSteered(scopedWorkerId, scopedWorkerLabel);
    }

    function stopWorker(workerId) {
        const wid = String(workerId ?? "");
        if (wid.length === 0)
            return;
        workerModel.setWorkerState(wid, "stopped", "Stopped");
        if (scopedWorkerId === wid)
            clearScope();
        workerStopped(wid);
        commandDispatched("worker_stop", { task_id: activeTaskId, worker_id: wid });
    }

    function clearScope() {
        scopedWorkerId = "";
        scopedWorkerLabel = "";
    }

    function submitComposer(text) {
        const trimmed = String(text ?? "").trim();
        if (trimmed.length === 0)
            return false;
        if (hostBridge && hostBridge.connected === false) {
            actionHint = "Reconnecting — wait a moment and try again.";
            return false;
        }
        actionHint = "";

        const att = Array.isArray(pendingAttachments) ? pendingAttachments.slice() : [];
        pendingAttachments = [];
        const filePaths = [];
        const imagePaths = [];
        for (let i = 0; i < att.length; i++) {
            const rawUri = String((att[i] && (att[i].uri || att[i].path)) || "");
            const cleanPath = rawUri.replace(/^file:\/\//, "");
            if (cleanPath.length === 0)
                continue;
            const isImg = Boolean(att[i] && att[i].isImage) || /\.(png|jpe?g|webp|gif|bmp|avif)$/i.test(cleanPath);
            if (isImg)
                imagePaths.push(cleanPath);
            else
                filePaths.push(cleanPath);
        }
        const enrichedText = filePaths.length > 0
            ? (trimmed + "\n\nAttached files:\n" + filePaths.join("\n"))
            : trimmed;
        _lastDraftBeforeSend = { text: trimmed, attachments: att };

        if (scopedWorkerId.length > 0) {
            const steerTurnId = "turn_" + (++_turnSeq);
            _pendingSteerTextByWorker[scopedWorkerId] = trimmed;
            commandDispatched("worker_steer", {
                task_id: activeTaskId,
                worker_id: scopedWorkerId,
                text: enrichedText
            });
            streamModel.upsertBlock({
                blockId: steerTurnId,
                blockKind: "turn",
                role: "user",
                body: trimmed,
                turnId: steerTurnId,
                meta: scopedWorkerLabel.length > 0 ? scopedWorkerLabel : scopedWorkerId,
                undoable: false
            }, true);
            composerSubmitted(trimmed, scopedWorkerId);
            return true;
        }

        // Submitting from Today / Tasks / Connections ALWAYS starts a fresh ask rather than
        // hijacking a background running task.
        if (activePlace !== "task" && hostBridge) {
            if (activeTaskId.length > 0)
                _saveActiveTaskSnapshot();
            activeTaskId = "";
            activeSessionId = "";
            taskRunning = false;
            pendingAsks = [];
            liveToolCalls = [];
            streamingText = "";
            streamingThinking = "";
            _streamBlockId = "";
            _activeTrailBlockId = "";
            _pendingPreStartQueue = [];
            _cancelOnStart = false;
            _stoppingSid = "";
            activePlan = null;
            planModeExitOffered = false;
        }

        if (activePlace === "task" && taskRunning) {
            const hasLiveHost = hostBridge && typeof hostBridge.request === "function";
            let filesJsonStr = "[]";
            try { filesJsonStr = JSON.stringify(att); } catch (e) { filesJsonStr = "[]"; }
            if (hasLiveHost && activeSessionId.length === 0) {
                const preQid = "pre_" + (++_queueSeq);
                const preItem = { queueId: preQid, text: enrichedText, rawText: trimmed, attachments: att, files: filePaths, images: imagePaths };
                const nextPending = Array.isArray(_pendingPreStartQueue) ? _pendingPreStartQueue.slice() : [];
                nextPending.push(preItem);
                _pendingPreStartQueue = nextPending;
                if (activeTaskId.length > 0) {
                    const perTask = Array.isArray(_pendingPreStartQueueByTask[activeTaskId]) ? _pendingPreStartQueueByTask[activeTaskId].slice() : [];
                    perTask.push(preItem);
                    _pendingPreStartQueueByTask[activeTaskId] = perTask;
                }
                _queuedMetaById[preQid] = { fullText: trimmed, attachments: att, filesJson: filesJsonStr, fileCount: att.length };
                queuedInputs.append({
                    queueId: preQid,
                    taskId: activeTaskId,
                    position: queuedInputs.count + 1,
                    textPreview: trimmed,
                    fullText: trimmed,
                    filesJson: filesJsonStr,
                    fileCount: att.length,
                    scopedWorkerId: ""
                });
                return true;
            }
            const queuePayload = {
                task_id: activeTaskId,
                text: enrichedText,
                queued: true
            };
            if (activeSessionId.length > 0)
                queuePayload.id = activeSessionId;
            if (filePaths.length > 0)
                queuePayload.files = filePaths;
            if (imagePaths.length > 0)
                queuePayload.images = imagePaths;
            _queuedMetaById["__latest__" + trimmed.slice(0, 64)] = { fullText: trimmed, attachments: att, filesJson: filesJsonStr, fileCount: att.length };
            if (!hasLiveHost) {
                const qid = "q_" + (++_queueSeq);
                _queuedMetaById[qid] = { fullText: trimmed, attachments: att, filesJson: filesJsonStr, fileCount: att.length };
                queuedInputs.append({
                    queueId: qid,
                    taskId: activeTaskId,
                    position: queuedInputs.count + 1,
                    textPreview: trimmed,
                    fullText: trimmed,
                    filesJson: filesJsonStr,
                    fileCount: att.length,
                    scopedWorkerId: ""
                });
                queuePayload.queue_id = qid;
            }
            commandDispatched("send", queuePayload);
            return true;
        }

        const effectiveCwd = String(workingDir ?? "").trim() || String(Quickshell.env("HOME") ?? "").trim() || ".";
        if (workingDir.length === 0)
            workingDir = effectiveCwd;

        if (activeTaskId.length === 0 && hostBridge) {
            const newTid = "t_live_" + Date.now().toString(36) + "_" + (++_turnSeq);
            const shortTitle = trimmed.length > 56 ? (trimmed.slice(0, 53) + "…") : trimmed;
            const chosenAgent = resolvedActiveAgent || "claude";
            _hydratedTaskIds[newTid] = true;
            _taskMetaById[newTid] = {
                id: newTid,
                title: shortTitle,
                cwd: effectiveCwd,
                harness: chosenAgent
            };
            openTask(newTid, shortTitle);
            commandDispatched("task_create", {
                id: newTid,
                title: shortTitle,
                prompt: trimmed,
                cwd: effectiveCwd,
                agent: chosenAgent,
                kind: "assistant",
                auto_start: false
            });
        } else if (activePlace !== "task" && activeTaskId.length > 0) {
            activePlace = "task";
            taskOpened(activeTaskId);
        }

        if (activeTaskId.length > 0)
            _lastSentPromptByTask[activeTaskId] = trimmed;

        // If a non-question permission prompt is waiting, NEVER auto-approve it by typing in the composer!
        const hasPending = activeSessionId.length > 0 && Array.isArray(pendingAsks) && pendingAsks.length > 0;
        const firstAsk = hasPending ? (pendingAsks[0] || {}) : null;
        const askTool = firstAsk ? String(firstAsk.tool ?? "") : "";
        const isQuestionAsk = hasPending && (_isQuestionTool(askTool) || askTool.trim().toLowerCase() === "choose");
        if (hasPending && !isQuestionAsk) {
            actionHint = "Choose Allow or Deny above first.";
            draftRestoreRequested(trimmed, att);
            return false;
        }

        planModeExitOffered = false;
        activeTurnStartMs = Date.now();

        const turnId = "turn_" + (++_turnSeq);
        streamModel.upsertBlock({
            blockId: turnId,
            blockKind: "turn",
            role: "user",
            body: trimmed,
            turnId: turnId,
            meta: "",
            undoable: false
        }, true);

        composerSubmitted(trimmed, "");

        const effectiveAgentId = activeAgent.length > 0
            ? activeAgent
            : ((accountsModel && Array.isArray(accountsModel.readyAgents) && accountsModel.readyAgents.length > 0)
                ? String(accountsModel.readyAgents[0])
                : "claude");
        if (hostBridge && effectiveCwd.length > 0 && effectiveAgentId.length > 0) {
            const effectiveMode = assistantPlanMode ? "plan" : (permissionMode || "auto");
            taskRunning = true;
            streamingText = "";
            streamingThinking = "";
            _streamBlockId = "";
            _activeTrailBlockId = "";
            _currentTurnUserUuid = "";
            _cancelOnStart = false;
            if (activeTaskId.length > 0)
                delete _cancelOnStartByTask[activeTaskId];
            _stoppingSid = "";
            if (isQuestionAsk) {
                const answerWithFiles = filePaths.length > 0
                    ? (trimmed.length > 0 ? (trimmed + "\nAttached: " + filePaths.join(", ")) : ("Attached: " + filePaths.join(", ")))
                    : trimmed;
                let answerInput = { message: enrichedText, files: filePaths };
                if (askTool.trim().toLowerCase() === "choose") {
                    answerInput = { chosen: [], note: answerWithFiles };
                } else if (_isQuestionTool(askTool) && firstAsk.input) {
                    const ans = {};
                    if (Array.isArray(firstAsk.input.questions) && firstAsk.input.questions.length > 0) {
                        const q0 = String(firstAsk.input.questions[0].question ?? "");
                        if (q0.length > 0) ans[q0] = answerWithFiles;
                    } else if (firstAsk.input.question) {
                        ans[String(firstAsk.input.question)] = answerWithFiles;
                    }
                    answerInput = Object.assign({}, firstAsk.input, { answers: ans });
                }
                answerPendingAsk(String(firstAsk.request ?? ""), true, answerInput, false, null, answerWithFiles, true);
            } else if (activeSessionId.length === 0) {
                const meta = activeTaskId.length > 0 ? (_taskMetaById[activeTaskId] || null) : null;
                // Always pass meta.session_id when resuming an existing task (never gate on blocks.count > 1!)
                const resumeSid = (meta && meta.session_id)
                    ? String(meta.session_id).trim()
                    : "";
                const metaHarness = (meta && (meta.harness || meta.agent || meta.tool))
                    ? String(meta.harness || meta.agent || meta.tool).trim()
                    : "";
                const effectiveAgent = (resumeSid.length > 0 && metaHarness.length > 0 && metaHarness !== "builtin_multi")
                    ? metaHarness
                    : effectiveAgentId;
                let effectiveAcct = (activeAccount.length > 0 && effectiveAgent === activeAgent) ? activeAccount : "";
                if (accountsModel && accountsModel.available && typeof accountsModel.isAccountWalledReady === "function"
                        && !accountsModel.isAccountWalledReady(effectiveAgent, effectiveAcct)) {
                    const altAcct = typeof accountsModel.walledAccountFor === "function"
                        ? accountsModel.walledAccountFor(effectiveAgent)
                        : null;
                    if (altAcct && altAcct.id) {
                        effectiveAcct = String(altAcct.id);
                    } else if (resumeSid.length === 0) {
                        const fallback = _pickWalledAgent(accountsModel);
                        const fAcct = (fallback.length > 0 && typeof accountsModel.walledAccountFor === "function")
                            ? accountsModel.walledAccountFor(fallback)
                            : null;
                        if (fallback.length > 0 && fallback !== effectiveAgent && fAcct !== null) {
                            activeAgent = fallback;
                            activeAccount = !fAcct.default ? String(fAcct.id ?? "") : "";
                            activeModel = "";
                            activeEffort = "";
                            effectiveAcct = activeAccount;
                            actionHint = "Using " + _prettyAgentLabel(fallback) + " here — " + (accountsModel.walledReasonOf(effectiveAgent, "") || (_prettyAgentLabel(effectiveAgent) + " is not available in Assistant mode."));
                        }
                    }
                }
                const finalAgent = (resumeSid.length > 0 && metaHarness.length > 0 && metaHarness !== "builtin_multi")
                    ? metaHarness
                    : (activeAgent.length > 0 ? activeAgent : effectiveAgent);
                const startReq = {
                    agent: finalAgent,
                    cwd: effectiveCwd,
                    text: enrichedText,
                    files: filePaths,
                    images: imagePaths,
                    mode: effectiveMode,
                    task_id: activeTaskId,
                    kind: "assistant",
                    wall: finalAgent !== "pi"
                };
                if (activeEffort.length > 0)
                    startReq.effort = activeEffort;
                if (effectiveAcct.length > 0 && finalAgent === activeAgent)
                    startReq.account = effectiveAcct;
                if (activeModel.length > 0 && finalAgent === activeAgent)
                    startReq.model = activeModel;
                if (resumeSid.length > 0)
                    startReq.resume = resumeSid;
                commandDispatched("start", startReq);
            } else {
                const sendReq = {
                    id: activeSessionId,
                    task_id: activeTaskId,
                    text: enrichedText,
                    files: filePaths,
                    images: imagePaths,
                    immediate: true
                };
                commandDispatched("send", sendReq);
            }
        } else {
            const fallbackPayload = {
                task_id: activeTaskId,
                text: enrichedText
            };
            if (activeSessionId.length > 0)
                fallbackPayload.id = activeSessionId;
            commandDispatched("send", fallbackPayload);
        }
        return true;
    }

    function _renumberQueue() {
        for (let i = 0; i < queuedInputs.count; i++)
            queuedInputs.setProperty(i, "position", i + 1);
    }

    function popQueuedForEdit(queueId) {
        const qid = String(queueId ?? "").trim();
        let text = "";
        let atts = [];
        for (let i = 0; i < queuedInputs.count; i++) {
            const row = queuedInputs.get(i);
            if (row && String(row.queueId) === qid) {
                const meta = _queuedMetaById[qid] || null;
                text = String((meta && meta.fullText) || row.fullText || row.textPreview || "");
                if (meta && Array.isArray(meta.attachments)) {
                    atts = _plain(meta.attachments);
                } else if (row.filesJson && String(row.filesJson).length > 2) {
                    try {
                        const parsed = JSON.parse(String(row.filesJson));
                        if (Array.isArray(parsed)) atts = parsed;
                    } catch (e) {}
                }
                break;
            }
        }
        delete _queuedMetaById[qid];
        cancelQueued(qid);
        return { text: text, attachments: atts };
    }

    function sendQueuedNow(queueId) {
        const qid = String(queueId ?? "");
        const hasLiveHost = hostBridge && typeof hostBridge.request === "function";
        for (let i = 0; i < queuedInputs.count; i++) {
            const row = queuedInputs.get(i);
            if (row.queueId === qid) {
                const meta = _queuedMetaById[qid] || null;
                const txt = String((meta && meta.fullText) || row.fullText || row.textPreview || "");
                const wid = row.scopedWorkerId;
                if (qid.indexOf("pre_") === 0) {
                    let targetPre = null;
                    const rest = [];
                    const curPre = Array.isArray(_pendingPreStartQueue) ? _pendingPreStartQueue : [];
                    for (let j = 0; j < curPre.length; j++) {
                        if (curPre[j] && curPre[j].queueId === qid)
                            targetPre = Object.assign({}, curPre[j], { immediate: true });
                        else if (curPre[j])
                            rest.push(curPre[j]);
                    }
                    if (activeSessionId.length > 0 && targetPre) {
                        queuedInputs.remove(i, 1);
                        _renumberQueue();
                        _pendingPreStartQueue = rest;
                        if (activeTaskId.length > 0 && Array.isArray(_pendingPreStartQueueByTask[activeTaskId]))
                            _pendingPreStartQueueByTask[activeTaskId] = _pendingPreStartQueueByTask[activeTaskId].filter(it => !it || it.queueId !== qid);
                        const sendReq = {
                            id: activeSessionId,
                            task_id: activeTaskId,
                            text: targetPre.text,
                            immediate: true
                        };
                        if (Array.isArray(targetPre.files) && targetPre.files.length > 0)
                            sendReq.files = targetPre.files;
                        if (Array.isArray(targetPre.images) && targetPre.images.length > 0)
                            sendReq.images = targetPre.images;
                        commandDispatched("send", sendReq);
                        return true;
                    }
                    if (targetPre) {
                        _pendingPreStartQueue = [targetPre].concat(rest);
                        if (activeTaskId.length > 0 && Array.isArray(_pendingPreStartQueueByTask[activeTaskId])) {
                            const tRest = _pendingPreStartQueueByTask[activeTaskId].filter(it => !it || it.queueId !== qid);
                            _pendingPreStartQueueByTask[activeTaskId] = [targetPre].concat(tRest);
                        }
                        if (i > 0)
                            queuedInputs.move(i, 0, 1);
                        _renumberQueue();
                    }
                    return true;
                }
                if (!hasLiveHost) {
                    queuedInputs.remove(i, 1);
                    _renumberQueue();
                    const turnId = "turn_" + (++_turnSeq);
                    streamModel.upsertBlock({
                        blockId: turnId,
                        blockKind: "turn",
                        role: "user",
                        body: txt,
                        turnId: turnId,
                        undoable: false
                    }, true);
                }
                commandDispatched("queue_send_now", {
                    queue_id: qid,
                    task_id: activeTaskId,
                    text: txt,
                    worker_id: wid
                });
                return true;
            }
        }
        return false;
    }

    function cancelQueued(queueId) {
        const qid = String(queueId ?? "");
        const hasLiveHost = hostBridge && typeof hostBridge.request === "function";
        for (let i = 0; i < queuedInputs.count; i++) {
            if (queuedInputs.get(i).queueId === qid) {
                if (qid.indexOf("pre_") === 0) {
                    queuedInputs.remove(i, 1);
                    _renumberQueue();
                    _pendingPreStartQueue = (Array.isArray(_pendingPreStartQueue) ? _pendingPreStartQueue : []).filter(it => !it || it.queueId !== qid);
                    if (activeTaskId.length > 0 && Array.isArray(_pendingPreStartQueueByTask[activeTaskId])) {
                        _pendingPreStartQueueByTask[activeTaskId] = _pendingPreStartQueueByTask[activeTaskId].filter(it => !it || it.queueId !== qid);
                    }
                    return true;
                }
                if (!hasLiveHost) {
                    queuedInputs.remove(i, 1);
                    _renumberQueue();
                }
                commandDispatched("queue_cancel", { queue_id: qid, task_id: activeTaskId });
                return true;
            }
        }
        return false;
    }

    function undoTurn(turnId) {
        const tid = String(turnId ?? "");
        if (tid.length === 0)
            return;
        const payload = streamModel.payloadFor(tid) || ({});
        const runId = String(payload.run_id ?? payload.runId ?? "").trim();
        if (runId.length > 0 && praxisBridge && typeof praxisBridge.request === "function") {
            praxisBridge.request({ op: "undo", run: runId }, reply => {
                if (reply && reply.ev !== "error" && reply.ok !== false) {
                    if (streamModel.indexOf(tid) >= 0)
                        streamModel.updateBlockFields(tid, { undoable: false, meta: "Undone" }, true);
                    commitSeq = commitSeq + 1;
                    turnUndone(tid);
                } else {
                    actionHint = _humanizeError((reply && (reply.message || reply.code)) || "Could not undo this action.");
                }
            });
            return;
        }
        if (activeSessionId.length > 0 && hostBridge && typeof hostBridge.request === "function") {
            const userUuid = String(payload.user_uuid ?? payload.userUuid ?? payload.rec ?? _turnUserUuidByBlockId[tid] ?? "").trim();
            if (!_isClaudeUndoCapable() || !_isValidClaudeUuid(userUuid)) {
                actionHint = "File undo isn't available for this turn; files were left unchanged.";
                return;
            }
            hostBridge.request({ op: "rewind_files", id: activeSessionId, message: userUuid }, reply => {
                const okRewind = reply && reply.ev !== "error" && reply.ok !== false
                    && !(reply.ev === "control" && reply.response && reply.response.canRewind === false);
                if (okRewind) {
                    if (streamModel.indexOf(tid) >= 0)
                        streamModel.updateBlockFields(tid, { undoable: false, meta: "Undone" }, true);
                    commitSeq = commitSeq + 1;
                    turnUndone(tid);
                } else {
                    const errText = (reply && reply.response && reply.response.error)
                        || (reply && (reply.message || reply.code))
                        || "Undo isn't available for this turn.";
                    actionHint = _humanizeError(errText);
                }
            });
            return;
        }
        // Offline / harness-only fallback (no live bridge)
        if (!hostBridge && !praxisBridge) {
            if (streamModel.indexOf(tid) >= 0)
                streamModel.updateBlockFields(tid, { undoable: false, meta: "Undone" }, true);
            commitSeq = commitSeq + 1;
            turnUndone(tid);
            commandDispatched("undo", { task_id: activeTaskId, turn_id: tid });
        } else {
            actionHint = "Undo isn't available once the session has closed.";
        }
    }

    function _appLabelForId(appId) {
        const raw = String(appId ?? "").trim();
        if (raw === "tacit.files")
            return "Files";
        if (raw === "tacit.thyris")
            return "Browser";
        if (raw === "tacit.mail")
            return "Mail";
        if (raw === "tacit.calendar")
            return "Calendar";
        return raw;
    }

    function _normalizePeek(src, fallback) {
        const ev = src && typeof src === "object" ? src : ({});
        const prev = fallback && typeof fallback === "object" ? fallback : ({});
        const kind = String(ev.kind ?? prev.kind ?? "");
        const rawPages = ev.pages !== undefined ? Number(ev.pages) : (prev.pages !== undefined ? Number(prev.pages) : (kind === "pdf" ? 1 : 0));
        const pages = Number.isFinite(rawPages) ? Math.max(0, Math.trunc(rawPages)) : 0;
        const rawPage = ev.page !== undefined ? Number(ev.page) : (prev.page !== undefined ? Number(prev.page) : 0);
        const page = Number.isFinite(rawPage) ? Math.max(0, Math.trunc(rawPage)) : 0;
        const rawPreview = ev.preview_path ?? ev.previewPath ?? ev.preview_png ?? ev.previewPng ?? "";
        const rawText = ev.text_head !== undefined ? ev.text_head : (ev.textHead !== undefined ? ev.textHead : "");
        const factsObj = (ev.facts && typeof ev.facts === "object")
            ? ev.facts
            : ((prev.facts && typeof prev.facts === "object") ? prev.facts : ({}));
        return {
            uri: String(ev.uri ?? prev.uri ?? ""),
            rev: ev.rev !== undefined && ev.rev !== null ? String(ev.rev) : String(prev.rev ?? ""),
            kind: kind,
            pages: pages,
            page: page,
            previewPath: rawPreview ? String(rawPreview) : "",
            textHead: (rawText !== null && rawText !== undefined) ? String(rawText) : "",
            table: (ev.table && typeof ev.table === "object") ? ev.table : null,
            entries: Array.isArray(ev.entries) ? ev.entries : null,
            facts: factsObj,
            errorCode: String(ev.errorCode ?? ""),
            errorMessage: String(ev.errorMessage ?? "")
        };
    }

    function peekObject(objectHandle) {
        const handle = objectHandle || {};
        const title = String(handle.display_name ?? handle.title ?? "Preview");
        const subtitle = String(handle.subtitle ?? handle.meta ?? handle.mime ?? "");
        const uriStr = String(handle.uri ?? "");
        const revStr = (handle.rev !== undefined && handle.rev !== null) ? String(handle.rev) : "";
        activePeek = _normalizePeek(handle, null);
        openStage("peek", title, subtitle, { objectHandle: handle });
        commandDispatched("peek_open", {
            uri: uriStr,
            rev: revStr,
            page: activePeek.page
        });
    }

    function peekPage(pageIndex) {
        if (!activePeek || !activePeek.uri)
            return false;
        const total = Math.max(1, Number(activePeek.pages || 1));
        const parsed = Number(pageIndex);
        const clamped = Math.max(0, Math.min(Number.isFinite(parsed) ? Math.trunc(parsed) : 0, total - 1));
        activePeek = Object.assign({}, activePeek, { page: clamped });
        commandDispatched("peek_update", {
            uri: String(activePeek.uri),
            rev: String(activePeek.rev ?? ""),
            page: clamped
        });
        return true;
    }

    function peekChangePage(delta) {
        if (!activePeek)
            return false;
        const cur = Number(activePeek.page || 0);
        const step = Number(delta || 0);
        return peekPage((Number.isFinite(cur) ? cur : 0) + (Number.isFinite(step) ? Math.trunc(step) : 0));
    }

    function flipLens(toMode) {
        const sess = activeLensSession && typeof activeLensSession === "object" ? activeLensSession : null;
        const sid = String((sess && (sess.session_id ?? sess.sessionId)) ?? reversibleSessionId ?? "");
        if (sid.length === 0)
            return false;
        const fallbackMode = (sess && sess.active_mode === "app_dominant") ? "praxis_dominant" : "app_dominant";
        const mode = (toMode !== undefined && String(toMode).length > 0) ? String(toMode) : fallbackMode;
        lensFlipping = true;
        const payload = { session_id: sid, to_mode: mode };
        if (sess && sess.rev !== undefined)
            payload.expected_rev = Number(sess.rev);
        commandDispatched("lens_flip", payload);
        reversibleFlipRequested(reversibleAppLabel, sid);
        return true;
    }

    function _findVaultMetaForOrigin(originEtld) {
        const target = String(originEtld ?? "").trim().toLowerCase();
        if (target.length === 0 || !Array.isArray(vaultMetaEntries))
            return null;
        for (let i = 0; i < vaultMetaEntries.length; i++) {
            const item = vaultMetaEntries[i];
            if (!item || typeof item !== "object")
                continue;
            const kind = String(item.vaultKind ?? "");
            if (kind.length > 0 && kind !== "site_credential")
                continue;
            if (String(item.originEtld ?? "").trim().toLowerCase() === target)
                return item;
        }
        return null;
    }

    function _normalizeBrowserLease(src, fallback) {
        const ev = src && typeof src === "object" ? src : ({});
        const prev = fallback && typeof fallback === "object" ? fallback : ({});
        const rawAllowedList = Array.isArray(ev.allowed_etld1)
            ? ev.allowed_etld1
            : (Array.isArray(ev.allowedEtld1) ? ev.allowedEtld1 : null);
        const firstOrigin = (rawAllowedList && rawAllowedList.length > 0) ? String(rawAllowedList[0] ?? "") : "";
        const allowedOrigin = String(ev.allowed_origin ?? ev.allowedOrigin ?? (firstOrigin.length > 0 ? firstOrigin : (prev.allowedOrigin ?? "")));
        const rawState = String(ev.state ?? (ev.your_turn === true ? "your_turn" : (prev.state ?? "active"))).toLowerCase();
        const stateVal = (rawState === "your_turn" || rawState === "crashed" || rawState === "revoked" || rawState === "active")
            ? rawState
            : "active";
        const isRevoked = stateVal === "revoked";
        const metaMatch = isRevoked ? null : _findVaultMetaForOrigin(allowedOrigin);
        const hasVaultFlag = (ev.vault_match_available !== undefined || ev.vaultMatchAvailable !== undefined);
        const vaultMatchAvailable = isRevoked
            ? false
            : (hasVaultFlag
                ? Boolean(ev.vault_match_available ?? ev.vaultMatchAvailable)
                : Boolean(prev.vaultMatchAvailable || metaMatch !== null));
        const rawEntryId = isRevoked
            ? ""
            : String(ev.vault_entry_id ?? ev.vaultEntryId ?? prev.vaultEntryId ?? (metaMatch ? metaMatch.entryId : ""));
        const seqRaw = ev.commit_seq !== undefined ? Number(ev.commit_seq)
            : (ev.commitSeq !== undefined ? Number(ev.commitSeq) : Number(prev.commitSeq ?? commitSeq));
        const seqNum = Number.isFinite(seqRaw) ? Math.max(0, Math.trunc(seqRaw)) : commitSeq;
        return {
            leaseId: String(ev.lease_id ?? ev.leaseId ?? prev.leaseId ?? ""),
            tabId: String(ev.tab_id ?? ev.tabId ?? prev.tabId ?? ""),
            allowedOrigin: allowedOrigin,
            pagePath: String(ev.display_url ?? ev.page_path ?? ev.pagePath ?? prev.pagePath ?? ""),
            state: stateVal,
            vaultMatchAvailable: vaultMatchAvailable,
            vaultEntryId: rawEntryId,
            vaultFilled: isRevoked
                ? false
                : ((ev.vault_filled !== undefined || ev.vaultFilled !== undefined)
                    ? Boolean(ev.vault_filled ?? ev.vaultFilled)
                    : Boolean(prev.vaultFilled ?? false)),
            vaultError: isRevoked
                ? ""
                : String(ev.vault_error ?? ev.vaultError ?? (stateVal === "your_turn" ? (prev.vaultError ?? "") : "")),
            crossChannelLocked: (ev.cross_channel_locked !== undefined || ev.crossChannelLocked !== undefined)
                ? Boolean(ev.cross_channel_locked ?? ev.crossChannelLocked)
                : (prev.crossChannelLocked !== undefined ? Boolean(prev.crossChannelLocked) : true),
            reason: String(ev.reason ?? prev.reason ?? ""),
            commitSeq: seqNum,
            crashCode: String(ev.crash_code ?? ev.crashCode ?? (stateVal === "crashed" ? (ev.code ?? ev.status ?? prev.crashCode ?? "") : "")),
            screenshotPath: String(ev.screenshot_path ?? ev.screenshotPath ?? prev.screenshotPath ?? ""),
            frameRev: ev.frame_rev !== undefined ? Number(ev.frame_rev) : (ev.frameRev !== undefined ? Number(ev.frameRev) : Number(prev.frameRev ?? 0)),
            viewportWidth: Number(ev.viewport_w ?? ev.viewportWidth ?? prev.viewportWidth ?? 1080),
            viewportHeight: Number(ev.viewport_h ?? ev.viewportHeight ?? prev.viewportHeight ?? 820),
            actionLabel: String(ev.action_label ?? ev.actionLabel ?? prev.actionLabel ?? ""),
            actionKind: String(ev.action_kind ?? ev.actionKind ?? prev.actionKind ?? ""),
            cursorPoint: ev.cursor !== undefined ? ev.cursor : (ev.cursorPoint !== undefined ? ev.cursorPoint : (prev.cursorPoint ?? null)),
            targetRect: ev.target_rect !== undefined ? ev.target_rect : (ev.targetRect !== undefined ? ev.targetRect : (prev.targetRect ?? null)),
            actionLog: Array.isArray(ev.action_log) ? ev.action_log : (Array.isArray(ev.actionLog) ? ev.actionLog : (Array.isArray(prev.actionLog) ? prev.actionLog : []))
        };
    }

    function _syncBrowserStageFromLease(lease) {
        if (!lease || typeof lease !== "object")
            return;
        if (!stageStack.current)
            return;
        const k = String(stageStack.current.kind ?? "");
        if (k !== "browser" && k !== "web")
            return;
        const isYourTurn = lease.state === "your_turn";
        const mergedProps = Object.assign({}, stageStack.current.props, {
            leaseId: lease.leaseId,
            tabId: lease.tabId,
            allowedOrigin: lease.allowedOrigin,
            pagePath: lease.pagePath,
            state: lease.state,
            vaultMatchAvailable: lease.vaultMatchAvailable,
            vaultEntryId: lease.vaultEntryId,
            vaultFilled: lease.vaultFilled,
            vaultError: lease.vaultError ?? "",
            crossChannelLocked: lease.crossChannelLocked,
            crashCode: lease.crashCode,
            yourTurnEdge: isYourTurn,
            screenshotPath: lease.screenshotPath,
            frameRev: lease.frameRev,
            viewportWidth: lease.viewportWidth,
            viewportHeight: lease.viewportHeight,
            actionLabel: lease.actionLabel,
            actionKind: lease.actionKind,
            cursorPoint: lease.cursorPoint,
            targetRect: lease.targetRect,
            actionLog: lease.actionLog
        });
        const stageSub = (lease.allowedOrigin.length > 0 && lease.allowedOrigin !== stageStack.current.title)
            ? lease.allowedOrigin
            : "";
        stageStack.replace({
            kind: k,
            title: stageStack.current.title,
            subtitle: stageSub,
            props: mergedProps,
            yourTurnEdge: isYourTurn
        });
    }

    function _ensureBrowserStageOpen() {
        const curTop = stageStack && stageStack.open ? stageStack.current : null;
        const curKind = curTop ? String(curTop.kind ?? "") : "";
        if (curKind === "browser" || curKind === "web")
            return true;
        if (lastClosedStage && typeof lastClosedStage === "object"
                && (lastClosedStage.kind === "browser" || lastClosedStage.kind === "web")) {
            return reopenLastStage();
        }
        if (activeBrowserLease && activeBrowserLease.state !== "revoked") {
            const lease = activeBrowserLease;
            openStage("browser", lease.allowedOrigin || "Browser", lease.pagePath || "", {
                leaseId: lease.leaseId || "",
                tabId: lease.tabId || "",
                allowedOrigin: lease.allowedOrigin || "",
                pagePath: lease.pagePath || "",
                state: lease.state || "active",
                yourTurnEdge: lease.state === "your_turn"
            });
            _syncBrowserStageFromLease(lease);
            return true;
        }
        return false;
    }

    function clearPendingVaultGrant(grantId) {
        if (!pendingVaultGrant)
            return;
        const gid = String(grantId ?? "").trim();
        if (gid.length === 0 || String(pendingVaultGrant.grantId ?? "") === gid)
            pendingVaultGrant = null;
    }

    function authorizeVaultFill(entryId, tabId, leaseId, originEtld) {
        const cur = activeBrowserLease && typeof activeBrowserLease === "object" ? activeBrowserLease : null;
        if (cur && cur.state !== "your_turn")
            return false;
        const eid = String((entryId !== undefined && String(entryId).length > 0) ? entryId : (cur ? cur.vaultEntryId : ""));
        const tid = String((tabId !== undefined && String(tabId).length > 0) ? tabId : (cur ? cur.tabId : ""));
        const lid = String((leaseId !== undefined && String(leaseId).length > 0) ? leaseId : (cur ? cur.leaseId : ""));
        const origin = String((originEtld !== undefined && String(originEtld).length > 0) ? originEtld : (cur ? cur.allowedOrigin : ""));
        _ensureBrowserStageOpen();
        if (cur) {
            activeBrowserLease = Object.assign({}, cur, {
                vaultEntryId: eid.length > 0 ? eid : cur.vaultEntryId,
                vaultError: ""
            });
            _syncBrowserStageFromLease(activeBrowserLease);
        }
        commandDispatched("vault_authorize_fill", {
            entry_id: eid,
            tab_id: tid,
            lease_id: lid,
            origin_etld: origin
        });
        return true;
    }

    function handBackWeb(leaseId, tabId) {
        const cur = activeBrowserLease && typeof activeBrowserLease === "object" ? activeBrowserLease : null;
        const lid = String((leaseId !== undefined && String(leaseId).length > 0) ? leaseId : (cur ? cur.leaseId : ""));
        const tid = String((tabId !== undefined && String(tabId).length > 0) ? tabId : (cur ? cur.tabId : ""));
        if (cur && (lid.length === 0 || cur.leaseId === lid)) {
            activeBrowserLease = Object.assign({}, cur, {
                state: "active",
                reason: "",
                vaultError: "",
                crashCode: ""
            });
            _syncBrowserStageFromLease(activeBrowserLease);
        }
        if (lid.length > 0)
            _removeNeed("lease_" + lid);
        commandDispatched("web_hand_back", {
            lease_id: lid,
            tab_id: tid
        });
        return true;
    }

    function takeOverWeb(leaseId, tabId) {
        const cur = activeBrowserLease && typeof activeBrowserLease === "object" ? activeBrowserLease : null;
        const lid = String((leaseId !== undefined && String(leaseId).length > 0) ? leaseId : (cur ? cur.leaseId : ""));
        const tid = String((tabId !== undefined && String(tabId).length > 0) ? tabId : (cur ? cur.tabId : ""));
        if (cur && (lid.length === 0 || cur.leaseId === lid)) {
            activeBrowserLease = Object.assign({}, cur, {
                state: "your_turn",
                vaultError: "",
                reason: "user_takeover"
            });
            _syncBrowserStageFromLease(activeBrowserLease);
        }
        commandDispatched("web_take_over", {
            lease_id: lid,
            tab_id: tid,
            your_turn: true,
            reason: "user_takeover"
        });
        return true;
    }

    function revokeOriginLease(leaseId) {
        const cur = activeBrowserLease && typeof activeBrowserLease === "object" ? activeBrowserLease : null;
        const lid = String((leaseId !== undefined && String(leaseId).length > 0) ? leaseId : (cur ? cur.leaseId : ""));
        const tid = String(cur ? cur.tabId : "");
        pendingVaultGrant = null;
        commitSeq = commitSeq + 1;
        if (cur && (lid.length === 0 || cur.leaseId === lid)) {
            activeBrowserLease = Object.assign({}, cur, {
                state: "revoked",
                vaultMatchAvailable: false,
                vaultFilled: false,
                vaultEntryId: "",
                vaultError: "",
                commitSeq: commitSeq
            });
            _syncBrowserStageFromLease(activeBrowserLease);
        }
        if (lid.length > 0)
            _removeNeed("lease_" + lid);
        commandDispatched("lease_revoke", {
            lease_id: lid,
            tab_id: tid
        });
        return true;
    }

    function reloadWebTab(tabId) {
        const cur = activeBrowserLease && typeof activeBrowserLease === "object" ? activeBrowserLease : null;
        const tid = String((tabId !== undefined && String(tabId).length > 0) ? tabId : (cur ? cur.tabId : ""));
        const lid = String(cur ? cur.leaseId : "");
        if (cur && (tid.length === 0 || cur.tabId === tid)) {
            activeBrowserLease = Object.assign({}, cur, {
                state: cur.state === "crashed" ? "active" : cur.state,
                crashCode: "",
                reason: ""
            });
            _syncBrowserStageFromLease(activeBrowserLease);
        }
        commandDispatched("web_reload", {
            tab_id: tid,
            lease_id: lid
        });
        return true;
    }

    function promoteWebToBrowser(tabId, currentUrl) {
        const cur = activeBrowserLease && typeof activeBrowserLease === "object" ? activeBrowserLease : null;
        const tid = String((tabId !== undefined && String(tabId).length > 0) ? tabId : (cur ? cur.tabId : ""));
        const lid = String(cur ? cur.leaseId : "");
        const targetUrl = String(currentUrl ?? (cur ? cur.pagePath : "") ?? "").trim();
        _lastPromoteUrl = targetUrl;
        const req = {
            tab_id: tid,
            lease_id: lid,
            app: "tacit.thyris",
            active_mode: "app_dominant"
        };
        if (targetUrl.length > 0)
            req.url = targetUrl;
        if (!praxisBridge || !praxisBridge.connected) {
            if (/^https?:\/\//i.test(targetUrl)) {
                Qt.openUrlExternally(targetUrl);
                return true;
            }
        }
        commandDispatched("web_promote_to_browser", req);
        return true;
    }

    function _isReopenableStageKind(kindStr) {
        const k = String(kindStr ?? "");
        return k === "browser" || k === "web" || k === "rich_doc" || k === "doc_editor"
            || k === "interactive_app" || k === "app" || k === "interactive"
            || k === "files_batch" || k === "batch_files"
            || k === "sheet_chart" || k === "sheet"
            || k === "media_pdf" || k === "media" || k === "pdf_studio";
    }

    function openStage(kind, title, subtitle, props) {
        const k = String(kind ?? "");
        if (k === "connection_scope" || k === "connection" || k === "scope")
            lastScopeError = "";
        lastClosedStage = null;
        const rawProps = props && typeof props === "object" ? Object.assign({}, props) : ({});
        const forcePush = rawProps._push === true;
        delete rawProps._push;
        const entry = {
            kind: k,
            title: String(title ?? ""),
            subtitle: String(subtitle ?? ""),
            props: rawProps,
            yourTurnEdge: Boolean(rawProps && rawProps.yourTurnEdge)
        };
        if (!forcePush && stageStack.depth > 0 && stageStack.current && stageStack.current.kind === k && k !== "peek")
            stageStack.replace(entry);
        else
            stageStack.push(entry);
    }

    function popStage() {
        const cur = stageStack.current;
        const popped = stageStack.pop();
        if (popped && (popped.kind === "peek" || popped.kind === "preview")) {
            activePeek = null;
            commandDispatched("peek_close", { reason: "esc" });
        } else if (stageStack.depth === 0 && cur && _isReopenableStageKind(cur.kind)) {
            lastClosedStage = _plain(cur);
        }
        return popped;
    }

    function closeStage() {
        const cur = stageStack.current;
        if (cur && _isReopenableStageKind(cur.kind))
            lastClosedStage = _plain(cur);
        let hadPeek = activePeek !== null;
        if (!hadPeek && Array.isArray(stageStack.entries)) {
            for (let i = 0; i < stageStack.entries.length; i++) {
                const k = stageStack.entries[i] ? stageStack.entries[i].kind : "";
                if (k === "peek" || k === "preview") {
                    hadPeek = true;
                    break;
                }
            }
        }
        stageStack.clear();
        if (hadPeek) {
            activePeek = null;
            commandDispatched("peek_close", { reason: "close" });
        }
        if (hostBridge && hostBridge.connected && (activeTaskId.length > 0 || activeSessionId.length > 0)) {
            commandDispatched("panel_view_clear", { task_id: activeTaskId, session: activeSessionId });
        }
    }

    function reopenLastStage() {
        if (lastClosedStage && typeof lastClosedStage === "object") {
            const entry = lastClosedStage;
            lastClosedStage = null;
            openStage(entry.kind, entry.title, entry.subtitle, entry.props || ({}));
            return true;
        }
        if (activeBrowserLease && activeBrowserLease.state !== "revoked") {
            const lease = activeBrowserLease;
            openStage("browser", lease.allowedOrigin || "Browser", lease.pagePath || "", {
                leaseId: lease.leaseId || "",
                tabId: lease.tabId || "",
                allowedOrigin: lease.allowedOrigin || "",
                pagePath: lease.pagePath || "",
                state: lease.state || "active",
                yourTurnEdge: lease.state === "your_turn"
            });
            _syncBrowserStageFromLease(lease);
            return true;
        }
        return false;
    }

    function reportVaultFillResult(ok, filled, errMsg) {
        if (!activeBrowserLease || activeBrowserLease.state === "revoked")
            return;
        if (ok && filled) {
            activeBrowserLease = Object.assign({}, activeBrowserLease, { vaultFilled: true, vaultError: "" });
        } else {
            activeBrowserLease = Object.assign({}, activeBrowserLease, {
                vaultFilled: false,
                vaultError: String(errMsg ?? "").trim() || "Focus the password field first, then try Fill login again."
            });
        }
        _syncBrowserStageFromLease(activeBrowserLease);
    }

    function _eventOwnerTask(evTaskId, evSid, fallbackMap, fallbackId) {
        const t = String(evTaskId ?? "").trim();
        if (t.length > 0)
            return t;
        const s = String(evSid ?? "").trim();
        if (s.length > 0 && _taskBySessionId[s])
            return String(_taskBySessionId[s]);
        const fid = String(fallbackId ?? "").trim();
        if (fid.length > 0 && fallbackMap && fallbackMap[fid])
            return String(fallbackMap[fid]);
        return "";
    }

    function _isOtherTaskEvent(ownerTask, evSid) {
        if (ownerTask.length > 0 && activeTaskId.length > 0 && ownerTask !== activeTaskId)
            return true;
        const s = String(evSid ?? "").trim();
        if (s.length > 0 && activeSessionId.length > 0 && s !== activeSessionId)
            return true;
        return false;
    }

    function _formatDeliverableSize(bytes) {
        const n = Number(bytes);
        if (!Number.isFinite(n) || n <= 0) return "";
        if (n < 1024) return Math.round(n) + " B";
        const kb = n / 1024;
        if (kb < 1024) return Math.round(kb) + " KB";
        return (kb / 1024).toFixed(1) + " MB";
    }

    function dispatchEvent(rawEv, sourceOp) {
        if (!rawEv || typeof rawEv !== "object")
            return;
        const ev = sourceOp ? rawEv : _plain(rawEv);
        if (!ev || typeof ev !== "object")
            return;
        const kind = String(ev.ev ?? ev.event ?? "");

        if (kind === "worker_diff") {
            const topTask = String(ev.task_id ?? ev.taskId ?? "").trim();
            if (topTask.length > 0 && activeTaskId.length > 0 && topTask !== activeTaskId) {
                _applySnapshotWorkerUpserts(topTask, ev.upsert ?? [], ev.remove ?? []);
            } else {
                const rawUpserts = Array.isArray(ev.upsert) ? ev.upsert : [];
                const activeUpserts = [];
                const otherUpsertsByTask = ({});
                for (let i = 0; i < rawUpserts.length; i++) {
                    const w = rawUpserts[i];
                    if (!w || typeof w !== "object")
                        continue;
                    const wid = String(w.worker_id ?? w.workerId ?? w.id ?? "");
                    const wTask = String(w.task_id ?? w.taskId ?? topTask ?? (wid.length > 0 ? (_taskByWorkerId[wid] ?? "") : "")).trim();
                    if (wid.length > 0 && (wTask.length > 0 || activeTaskId.length > 0))
                        _taskByWorkerId[wid] = wTask.length > 0 ? wTask : activeTaskId;
                    if (wTask.length > 0 && activeTaskId.length > 0 && wTask !== activeTaskId) {
                        if (!otherUpsertsByTask[wTask]) otherUpsertsByTask[wTask] = [];
                        otherUpsertsByTask[wTask].push(w);
                    } else {
                        activeUpserts.push(w);
                    }
                }
                for (const ot in otherUpsertsByTask)
                    _applySnapshotWorkerUpserts(ot, otherUpsertsByTask[ot], []);
                const rawRemoves = Array.isArray(ev.remove) ? ev.remove : [];
                const activeRemoves = [];
                for (let i = 0; i < rawRemoves.length; i++) {
                    const rid = String(rawRemoves[i] ?? "");
                    const rTask = rid.length > 0 ? String(_taskByWorkerId[rid] ?? "") : "";
                    if (rTask.length > 0 && activeTaskId.length > 0 && rTask !== activeTaskId) {
                        _applySnapshotWorkerUpserts(rTask, [], [rid]);
                    } else {
                        activeRemoves.push(rid);
                    }
                }
                if (activeUpserts.length > 0 || activeRemoves.length > 0) {
                    workerModel.applyWorkerDiff({ upsert: activeUpserts, remove: activeRemoves, rev: ev.rev });
                    _ensureWorkerGroupBlock();
                }
            }
        } else if (kind === "worker_list") {
            if (ev.commit_seq !== undefined)
                commitSeq = Math.max(commitSeq, Number(ev.commit_seq));
            const listTask = String(ev.task_id ?? ev.taskId ?? "").trim();
            const rawWorkers = Array.isArray(ev.workers) ? ev.workers : [];
            if (listTask.length > 0 && activeTaskId.length > 0 && listTask !== activeTaskId) {
                _applySnapshotWorkerUpserts(listTask, rawWorkers, []);
            } else {
                const activeList = [];
                const byOther = ({});
                for (let i = 0; i < rawWorkers.length; i++) {
                    const w = rawWorkers[i];
                    if (!w || typeof w !== "object")
                        continue;
                    const wid = String(w.worker_id ?? w.workerId ?? w.id ?? "");
                    const wTask = String(w.task_id ?? w.taskId ?? listTask ?? "").trim();
                    if (wid.length > 0 && (wTask.length > 0 || activeTaskId.length > 0))
                        _taskByWorkerId[wid] = wTask.length > 0 ? wTask : activeTaskId;
                    if (wTask.length > 0 && activeTaskId.length > 0 && wTask !== activeTaskId) {
                        if (!byOther[wTask]) byOther[wTask] = [];
                        byOther[wTask].push(w);
                    } else {
                        activeList.push(w);
                    }
                }
                for (const ot in byOther)
                    _applySnapshotWorkerUpserts(ot, byOther[ot], []);
                if (activeList.length > 0) {
                    workerModel.applyWorkerDiff({ upsert: activeList, remove: [], rev: ev.commit_seq });
                    _ensureWorkerGroupBlock();
                }
            }
        } else if (kind === "worker_spawned" || kind === "worker_updated") {
            if (ev.commit_seq !== undefined)
                commitSeq = Math.max(commitSeq, Number(ev.commit_seq));
            if (ev.worker && typeof ev.worker === "object") {
                const wid = String(ev.worker.worker_id ?? ev.worker.workerId ?? ev.worker.id ?? "");
                const ownerTask = _eventOwnerTask(ev.task_id ?? ev.taskId ?? ev.worker.task_id ?? ev.worker.taskId, ev.session_id, _taskByWorkerId, wid);
                if (wid.length > 0 && (ownerTask.length > 0 || activeTaskId.length > 0))
                    _taskByWorkerId[wid] = ownerTask.length > 0 ? ownerTask : activeTaskId;
                if (_isOtherTaskEvent(ownerTask, ev.session_id)) {
                    if (ownerTask.length > 0)
                        _applySnapshotWorkerUpserts(ownerTask, [ev.worker], []);
                } else {
                    workerModel.applyWorkerDiff({ upsert: [ev.worker], remove: [], rev: ev.rev });
                    _ensureWorkerGroupBlock();
                }
            }
        } else if (kind === "worker_steered") {
            if (ev.commit_seq !== undefined)
                commitSeq = Math.max(commitSeq, Number(ev.commit_seq));
            const wid = String(ev.worker_id ?? ev.workerId ?? (ev.worker ? (ev.worker.worker_id ?? ev.worker.workerId) : "") ?? "");
            const ownerTask = _eventOwnerTask(ev.task_id ?? ev.taskId ?? (ev.worker ? ev.worker.task_id : ""), ev.session_id, _taskByWorkerId, wid);
            if (_isOtherTaskEvent(ownerTask, ev.session_id)) {
                if (ownerTask.length > 0 && ev.worker && typeof ev.worker === "object")
                    _applySnapshotWorkerUpserts(ownerTask, [ev.worker], []);
            } else if (ev.worker && typeof ev.worker === "object") {
                if (wid.length > 0 && activeTaskId.length > 0)
                    _taskByWorkerId[wid] = activeTaskId;
                workerModel.applyWorkerDiff({ upsert: [ev.worker], remove: [], rev: ev.rev });
                _ensureWorkerGroupBlock();
            } else if (wid.length > 0) {
                const existing = workerModel.workerById(wid);
                const pendingTxt = _pendingSteerTextByWorker[wid] ? String(_pendingSteerTextByWorker[wid]) : "";
                if (pendingTxt.length > 0)
                    delete _pendingSteerTextByWorker[wid];
                const steerText = String(ev.text ?? ev.directive ?? pendingTxt ?? "").trim();
                const seqNum = Number(ev.feed_seq ?? ((existing ? existing.feedSeq : 0) + 1));
                const upsertObj = existing
                    ? {
                        worker_id: wid,
                        kind: existing.kind,
                        title: existing.title,
                        state: existing.state,
                        step_text: existing.stepText,
                        progress: { done: existing.progressDone, total: existing.progressTotal },
                        taint: existing.taint,
                        connector_id: existing.connectorId,
                        model: existing.modelName,
                        slot: existing.slot,
                        feed_seq: seqNum,
                        updated_ms: Date.now()
                    }
                    : { worker_id: wid, state: "running", feed_seq: seqNum, updated_ms: Date.now() };
                if (steerText.length > 0) {
                    const feedLine = steerText.indexOf("Directed:") === 0 ? steerText : ("Directed: " + steerText);
                    upsertObj.feed_delta = [{ seq: seqNum, ts_ms: Date.now(), text: feedLine }];
                }
                workerModel.applyWorkerDiff({ upsert: [upsertObj], remove: [], rev: ev.rev });
                _ensureWorkerGroupBlock();
            }
        } else if (kind === "worker_stopped") {
            if (ev.commit_seq !== undefined)
                commitSeq = Math.max(commitSeq, Number(ev.commit_seq));
            const wid = String(ev.worker_id ?? ev.workerId ?? (ev.worker ? (ev.worker.worker_id ?? ev.worker.workerId) : "") ?? "");
            const ownerTask = _eventOwnerTask(ev.task_id ?? ev.taskId ?? (ev.worker ? ev.worker.task_id : ""), ev.session_id, _taskByWorkerId, wid);
            if (_isOtherTaskEvent(ownerTask, ev.session_id)) {
                if (ownerTask.length > 0) {
                    const upd = ev.worker && typeof ev.worker === "object"
                        ? ev.worker
                        : (wid.length > 0 ? { worker_id: wid, state: String(ev.state ?? "stopped"), step_text: "Stopped" } : null);
                    if (upd)
                        _applySnapshotWorkerUpserts(ownerTask, [upd], []);
                }
            } else {
                if (ev.worker && typeof ev.worker === "object") {
                    workerModel.applyWorkerDiff({ upsert: [ev.worker], remove: [], rev: ev.rev });
                } else if (wid.length > 0) {
                    workerModel.setWorkerState(wid, String(ev.state ?? "stopped"), "Stopped");
                }
                if (wid.length > 0 && scopedWorkerId === wid)
                    clearScope();
                _ensureWorkerGroupBlock();
            }
        } else if (kind === "workers_stopped") {
            if (ev.commit_seq !== undefined)
                commitSeq = Math.max(commitSeq, Number(ev.commit_seq));
            const evTask = String(ev.task_id ?? ev.taskId ?? "").trim();
            if (evTask.length > 0 && activeTaskId.length > 0 && evTask !== activeTaskId) {
                const snap = _taskSnapshots[evTask];
                if (snap && Array.isArray(snap.workers)) {
                    for (let i = 0; i < snap.workers.length; i++)
                        snap.workers[i].state = "stopped";
                }
            } else {
                const ids = Array.isArray(ev.stopped_ids) ? ev.stopped_ids : null;
                if (ids) {
                    for (let i = 0; i < ids.length; i++) {
                        const sid = String(ids[i] ?? "");
                        if (sid.length === 0)
                            continue;
                        const wTask = String(_taskByWorkerId[sid] ?? "");
                        if (wTask.length > 0 && activeTaskId.length > 0 && wTask !== activeTaskId) {
                            _applySnapshotWorkerUpserts(wTask, [{ worker_id: sid, state: "stopped", step_text: "Stopped" }], []);
                        } else {
                            workerModel.setWorkerState(sid, "stopped", "Stopped");
                            if (scopedWorkerId === sid)
                                clearScope();
                        }
                    }
                } else {
                    for (let i = 0; i < workerModel.workers.count; i++) {
                        const row = workerModel.workers.get(i);
                        if (!row)
                            continue;
                        const st = String(row.state ?? "");
                        if (st === "running" || st === "waiting") {
                            workerModel.setWorkerState(String(row.workerId), "stopped", "Stopped");
                            if (scopedWorkerId === String(row.workerId))
                                clearScope();
                        }
                    }
                }
                _ensureWorkerGroupBlock();
            }
        } else if (kind === "loop_guard_tripped") {
            if (ev.commit_seq !== undefined)
                commitSeq = Math.max(commitSeq, Number(ev.commit_seq));
            const wid = String(ev.worker_id ?? ev.workerId ?? "");
            const ownerTask = _eventOwnerTask(ev.task_id ?? ev.taskId, ev.session_id, _taskByWorkerId, wid);
            if (_isOtherTaskEvent(ownerTask, ev.session_id)) {
                if (ownerTask.length > 0 && wid.length > 0)
                    _applySnapshotWorkerUpserts(ownerTask, [{ worker_id: wid, state: String(ev.state ?? "failed"), step_text: String(ev.summary ?? ev.message ?? "Needs attention") }], []);
            } else {
                if (wid.length > 0)
                    workerModel.setWorkerState(wid, String(ev.state ?? "failed"), String(ev.summary ?? ev.message ?? "Needs attention"));
                _ensureWorkerGroupBlock();
            }
        } else if (kind === "watching") {
            if (Array.isArray(ev.items))
                applyHostItems(ev.id, ev.items, true);
        } else if (kind === "transcript") {
            if (Array.isArray(ev.items))
                applyHostItems(ev.id, ev.items, true);
        } else if (kind === "a2ui_patch") {
            const artId = String(ev.artifact_id ?? a2uiModel.artifactId ?? "live");
            const evSid = String(ev.session ?? ev.session_id ?? ev.sessionId ?? "");
            const ownerTask = _eventOwnerTask(ev.task_id ?? ev.taskId, evSid, _taskByArtifactId, artId);
            const isOther = _isOtherTaskEvent(ownerTask, evSid);
            if (artId.length > 0 && (ownerTask.length > 0 || (!isOther && activeTaskId.length > 0)))
                _taskByArtifactId[artId] = ownerTask.length > 0 ? ownerTask : activeTaskId;
            if (ev.spec && typeof ev.spec === "object")
                _a2uiSpecById[artId] = _plain(ev.spec);
            const targetModel = a2uiModelFor(artId, isOther);
            targetModel.applyPatch(ev);
            const artTitle = String((ev.spec && ev.spec.title) ? ev.spec.title : "");
            if (isOther) {
                if (ownerTask.length > 0) {
                    const snap = _ensureTaskSnapshot(ownerTask);
                    snap.activeA2uiArtifactId = artId;
                    _upsertSnapshotBlock(ownerTask, {
                        blockId: "a2ui_" + artId,
                        blockKind: "a2ui",
                        artifact_id: artId,
                        title: artTitle
                    });
                }
            } else {
                if (a2uiModel !== targetModel)
                    a2uiModel = targetModel;
                const existingIdx = streamModel.indexOf("a2ui_" + artId);
                if (existingIdx < 0 || artTitle.length > 0) {
                    streamModel.upsertBlock({
                        blockId: "a2ui_" + artId,
                        blockKind: "a2ui",
                        artifact_id: artId,
                        title: artTitle
                    }, true);
                }
            }
        } else if (kind === "panel_view") {
            const view = ev.view && typeof ev.view === "object" ? ev.view : null;
            if (view && String(view.kind ?? "") === "web") {
                const origin = String(view.allowed_origin ?? "");
                const url = String(view.url ?? "");
                const title = String(view.title ?? (origin.length > 0 ? origin : "Browser"));
                const summary = String(view.readerMarkdown ?? view.summary ?? "");
                const nextState = view.your_turn === true ? "your_turn" : "active";
                const shotPath = String(view.screenshot_path ?? "");
                const fRev = Number(view.frame_rev ?? 0);
                const vw = Number(view.viewport_w ?? 1280);
                const vh = Number(view.viewport_h ?? 800);
                const actLbl = String(view.action_label ?? "");
                const actKind = String(view.action_kind ?? "");
                const curPt = view.cursor !== undefined ? view.cursor : null;
                const tgtRect = view.target_rect !== undefined ? view.target_rect : null;
                const actLog = Array.isArray(view.action_log) ? view.action_log : [];
                const lid = String(view.lease_id ?? "");
                const evSid = String(ev.session ?? ev.session_id ?? ev.sessionId ?? view.session ?? view.session_id ?? view.sessionId ?? "");
                const ownerTask = _eventOwnerTask(ev.task_id ?? ev.taskId ?? view.task_id ?? view.taskId, evSid, _taskByLeaseId, lid);
                const isOther = _isOtherTaskEvent(ownerTask, evSid);
                if (lid.length > 0 && (ownerTask.length > 0 || (!isOther && activeTaskId.length > 0)))
                    _taskByLeaseId[lid] = ownerTask.length > 0 ? ownerTask : activeTaskId;
                const stageSub = (origin.length > 0 && origin !== title) ? origin : "";
                const stageProps = {
                    leaseId: lid,
                    tabId: String(view.tab_id ?? ""),
                    allowedOrigin: origin,
                    pagePath: url,
                    pageHeading: title,
                    pageSummary: summary,
                    state: nextState,
                    yourTurnEdge: nextState === "your_turn",
                    enableLiveSurface: true,
                    screenshotPath: shotPath,
                    frameRev: fRev,
                    viewportWidth: vw,
                    viewportHeight: vh,
                    actionLabel: actLbl,
                    actionKind: actKind,
                    cursorPoint: curPt,
                    targetRect: tgtRect,
                    actionLog: actLog
                };
                if (isOther || activePlace !== "task") {
                    const bgTid = ownerTask || (evSid.length > 0 ? String(_taskBySessionId[evSid] ?? "") : "") || (!isOther ? activeTaskId : "");
                    if (bgTid.length > 0) {
                        const snap = _ensureTaskSnapshot(bgTid);
                        if (origin.length > 0 || lid.length > 0) {
                            snap.activeBrowserLease = _normalizeBrowserLease({
                                lease_id: lid,
                                tab_id: view.tab_id ?? "",
                                allowed_origin: origin,
                                display_url: url,
                                state: nextState,
                                reason: String(view.your_turn_reason ?? ""),
                                cross_channel_locked: true,
                                screenshot_path: shotPath,
                                frame_rev: fRev,
                                viewport_w: vw,
                                viewport_h: vh,
                                action_label: actLbl,
                                action_kind: actKind,
                                cursor: curPt,
                                target_rect: tgtRect,
                                action_log: actLog
                            }, snap.activeBrowserLease);
                        }
                        const bgEntry = {
                            kind: "browser",
                            title: title,
                            subtitle: stageSub,
                            props: stageProps,
                            yourTurnEdge: nextState === "your_turn"
                        };
                        const entries = Array.isArray(snap.stageEntries) ? snap.stageEntries.slice() : [];
                        if (entries.length > 0 && entries[entries.length - 1] && entries[entries.length - 1].kind === "browser")
                            entries[entries.length - 1] = bgEntry;
                        else
                            entries.push(bgEntry);
                        snap.stageEntries = entries;
                    }
                } else {
                    if (origin.length > 0 || view.lease_id) {
                        activeBrowserLease = _normalizeBrowserLease({
                            lease_id: view.lease_id ?? "",
                            tab_id: view.tab_id ?? "",
                            allowed_origin: origin,
                            display_url: url,
                            state: nextState,
                            reason: String(view.your_turn_reason ?? ""),
                            cross_channel_locked: true,
                            screenshot_path: shotPath,
                            frame_rev: fRev,
                            viewport_w: vw,
                            viewport_h: vh,
                            action_label: actLbl,
                            action_kind: actKind,
                            cursor: curPt,
                            target_rect: tgtRect,
                            action_log: actLog
                        }, activeBrowserLease);
                    }
                    openStage("browser", title, stageSub, stageProps);
                }
            } else if (view) {
                const vk = String(view.kind ?? "").trim().toLowerCase();
                if (vk === "files" || vk === "table" || vk === "image" || vk === "pdf" || vk === "document") {
                    const evSid = String(ev.session ?? ev.session_id ?? ev.sessionId ?? view.session ?? view.session_id ?? view.sessionId ?? "");
                    const ownerTask = _eventOwnerTask(ev.task_id ?? ev.taskId ?? view.task_id ?? view.taskId, evSid, null, "");
                    const isOther = _isOtherTaskEvent(ownerTask, evSid);
                    const stageKind = vk === "files" ? "files_batch"
                        : (vk === "table" ? "sheet_chart"
                            : ((vk === "image" || vk === "pdf") ? "media_pdf" : "rich_doc"));
                    const vPath = String(view.path ?? "").trim();
                    const vTitle = String(view.title ?? "").trim()
                        || (vPath.split("/").filter(s => s.length > 0).pop() || "Workspace");
                    const inlineMd = String(view.markdown ?? view.content ?? "").trim();
                    const usePeek = vPath.length > 0
                        && _isPeekableBinaryPath(vPath)
                        && (stageKind === "media_pdf" || (stageKind === "rich_doc" && inlineMd.length === 0));
                    if (usePeek && !isOther && activePlace === "task") {
                        peekObject({
                            uri: vPath.indexOf("file://") === 0 ? vPath : ("file://" + vPath),
                            display_name: vTitle
                        });
                    } else {
                        const vProps = stageKind === "rich_doc"
                            ? { docPath: vPath, docTitle: vTitle, markdown: String(view.markdown ?? view.content ?? ""), view: _plain(view) }
                            : { view: _plain(view) };
                        if (isOther || activePlace !== "task") {
                            const bgTid = ownerTask || (evSid.length > 0 ? String(_taskBySessionId[evSid] ?? "") : "") || (!isOther ? activeTaskId : "");
                            if (bgTid.length > 0) {
                                const snap = _ensureTaskSnapshot(bgTid);
                                const entries = Array.isArray(snap.stageEntries) ? snap.stageEntries.slice() : [];
                                entries.push({ kind: usePeek ? "peek" : stageKind, title: vTitle, subtitle: vPath, props: usePeek ? { objectHandle: { uri: vPath.indexOf("file://") === 0 ? vPath : ("file://" + vPath), display_name: vTitle } } : vProps, yourTurnEdge: false });
                                snap.stageEntries = entries;
                            }
                        } else {
                            openStage(stageKind, vTitle, vPath, vProps);
                        }
                    }
                    // Auto-emit a clickable deliverable block in the stream for doc/sheet/pdf/image outputs.
                    if (vk !== "files" && (vPath.length > 0 || vTitle.length > 0)) {
                        const safeKey = (vPath || vTitle).replace(/[^a-zA-Z0-9_-]/g, "_").slice(-48);
                        const delivBid = "deliv_view_" + safeKey;
                        const kindLabel = vk === "table" ? "Spreadsheet"
                            : (vk === "pdf" ? "PDF" : (vk === "image" ? "Image" : "Document"));
                        const fileUri = vPath.length > 0 ? (vPath.indexOf("file://") === 0 ? vPath : ("file://" + vPath)) : "";
                        const delivBlk = {
                            blockId: delivBid,
                            blockKind: "deliverable",
                            title: kindLabel,
                            payload: {
                                title: kindLabel,
                                files: [{
                                    id: delivBid + "_f",
                                    title: vTitle,
                                    beside: vPath.length > 0 ? (vPath.indexOf(home) === 0 ? ("~" + vPath.slice(home.length)) : vPath) : kindLabel,
                                    trailingText: "Open",
                                    path: vPath,
                                    stageKind: stageKind,
                                    objectHandle: {
                                        uri: fileUri,
                                        path: vPath,
                                        display_name: vTitle,
                                        title: vTitle,
                                        kind: vk
                                    }
                                }]
                            }
                        };
                        if (isOther && ownerTask.length > 0)
                            _upsertSnapshotBlock(ownerTask, delivBlk);
                        else if (!isOther)
                            streamModel.upsertBlock(delivBlk, true);
                    }
                }
            }
        } else if (kind === "panel_close") {
            const evSid = String(ev.session ?? ev.session_id ?? "");
            const ownerTask = _eventOwnerTask(ev.task_id ?? ev.taskId, evSid, null, "");
            if (!_isOtherTaskEvent(ownerTask, evSid) && stageStack.open)
                closeStage();
        } else if (kind === "connections_list") {
            const rawList = ev.connections ?? ev.connectors ?? ev.items ?? [];
            const hasFullBuckets = Array.isArray(rawList) && rawList.some(it => it && (it.layer === "native" || it.layer === "installed_app"));
            if (hasFullBuckets) {
                for (let i = 0; i < rawList.length; i++) {
                    const c = rawList[i] || {};
                    const cid = String(c.connection_id ?? c.connector_id ?? c.connectorId ?? c.id ?? "");
                    if (cid.length === 0)
                        continue;
                    const isConn = Boolean(c.connected ?? false);
                    const tierRaw = String(c.tier ?? c.scope_label ?? c.scopeLabel ?? "");
                    const scopeText = String(c.scope_label ?? c.scopeLabel ?? _scopeLabelForTier(tierRaw, isConn));
                    const tiers = Array.isArray(c.permission_tiers)
                        ? c.permission_tiers.map(x => String(x))
                        : (Array.isArray(c.permissionTiers) ? c.permissionTiers.map(x => String(x)) : []);
                    _recordConnectorMeta(cid, scopeText, tierRaw, tiers, isConn);
                }
                connectionsModel.applyConnections(rawList);
            } else if (Array.isArray(rawList)) {
                const acc = [];
                for (let i = 0; i < rawList.length; i++) {
                    const c = rawList[i] || {};
                    const cid = String(c.connection_id ?? c.connector_id ?? c.connectorId ?? c.id ?? "");
                    const statusStr = String(c.status ?? (c.connected ? "connected" : "disconnected")).trim().toLowerCase();
                    const isReauth = statusStr === "reauth_required" || c.reauth_required === true;
                    const isPending = statusStr === "auth_pending" || statusStr === "pending" || c.auth_pending === true;
                    const isConn = !isReauth && !isPending && (statusStr === "connected" || Boolean(c.connected));
                    const tierRaw = String(c.tier ?? c.scope_label ?? c.scopeLabel ?? "");
                    const scopeText = isReauth
                        ? "Sign in to grant access"
                        : (isPending ? "Waiting for sign-in…" : _scopeLabelForTier(tierRaw, isConn));
                    const tiers = Array.isArray(c.permission_tiers)
                        ? c.permission_tiers.map(x => String(x))
                        : (Array.isArray(c.permissionTiers) ? c.permissionTiers.map(x => String(x)) : []);
                    _recordConnectorMeta(cid, scopeText, tierRaw, tiers, isConn);
                    acc.push({
                        connector_id: cid,
                        layer: String(c.layer ?? (String(c.transport ?? "").indexOf("mcp") >= 0 ? "mcp" : "oauth")),
                        icon: String(c.icon ?? (String(c.transport ?? "").indexOf("mcp") >= 0 ? "extension" : "link")),
                        name: String(c.name ?? c.display_name ?? c.connection_id ?? ""),
                        subtitle: String(c.subtitle ?? c.description ?? c.transport ?? ""),
                        scope_label: scopeText,
                        permission_tiers: tiers,
                        status: statusStr,
                        connected: isConn,
                        auth_pending: isPending,
                        reauth_required: isReauth,
                        vault_backed: c.vault_backed !== undefined ? Boolean(c.vault_backed) : true
                    });
                }
                _hydratedAccounts = acc;
                _rebuildConnections();
            }
            hydrationCount = hydrationCount + 1;
        } else if (kind === "connector_tier_changed") {
            const cid = String(ev.connection_id ?? ev.connector_id ?? "");
            const tierRaw = String(ev.tier ?? "");
            lastScopeError = "";
            if (cid.length > 0) {
                _setPendingReauthTier(cid, "");
                const scopeText = _scopeLabelForTier(tierRaw, true);
                _recordConnectorMeta(cid, scopeText, tierRaw, undefined, true);
                connectionsModel.setScope(cid, scopeText);
                _syncConnectionScopeStage(cid, scopeText);
            }
        } else if (kind === "ram_watermark") {
            ramWatermark = String(ev.level ?? "normal");
            _evictCachesForMemoryPressure(ramWatermark);
        } else if (kind === "input_queued") {
            const qid = String(ev.queue_id ?? ev.queueId ?? ("q_" + (++_queueSeq)));
            const preview = String(ev.text_preview ?? ev.textPreview ?? "");
            const latestKey = "__latest__" + preview.slice(0, 64);
            let qMeta = _queuedMetaById[qid] || _queuedMetaById[latestKey] || null;
            if (qMeta && !_queuedMetaById[qid]) {
                _queuedMetaById[qid] = qMeta;
                delete _queuedMetaById[latestKey];
            }
            const fullTxt = String(ev.text ?? (qMeta && qMeta.fullText) ?? preview);
            const fJson = (qMeta && qMeta.filesJson) ? String(qMeta.filesJson) : "[]";
            const fCount = (qMeta && Number.isFinite(Number(qMeta.fileCount))) ? Number(qMeta.fileCount) : (Array.isArray(ev.files) ? ev.files.length : 0);
            const evSid = String(ev.session_id ?? ev.sessionId ?? "");
            const ownerTask = _eventOwnerTask(ev.task_id ?? ev.taskId, evSid, null, "");
            if (_isOtherTaskEvent(ownerTask, evSid)) {
                const bgTid = ownerTask || (evSid.length > 0 ? String(_taskBySessionId[evSid] ?? "") : "");
                if (bgTid.length > 0) {
                    _updateSnapshotQueue(bgTid, "upsert", {
                        queueId: qid,
                        taskId: bgTid,
                        position: Number(ev.position ?? 1),
                        textPreview: preview,
                        fullText: fullTxt,
                        filesJson: fJson,
                        fileCount: fCount,
                        scopedWorkerId: String(ev.worker_id ?? "")
                    });
                }
            } else {
                const posVal = Number(ev.position ?? (queuedInputs.count + 1));
                let updated = false;
                for (let i = 0; i < queuedInputs.count; i++) {
                    if (queuedInputs.get(i).queueId === qid) {
                        queuedInputs.setProperty(i, "position", posVal);
                        if (preview.length > 0)
                            queuedInputs.setProperty(i, "textPreview", preview);
                        if (fullTxt.length > 0)
                            queuedInputs.setProperty(i, "fullText", fullTxt);
                        if (fCount > 0) {
                            queuedInputs.setProperty(i, "filesJson", fJson);
                            queuedInputs.setProperty(i, "fileCount", fCount);
                        }
                        updated = true;
                        break;
                    }
                }
                if (!updated && qid.indexOf("q_") !== 0 && qid.indexOf("pre_") !== 0 && preview.length > 0) {
                    for (let i = 0; i < queuedInputs.count; i++) {
                        const row = queuedInputs.get(i);
                        const rowId = row ? String(row.queueId) : "";
                        if ((rowId.indexOf("q_") === 0 || rowId.indexOf("pre_") === 0) && String(row.textPreview) === preview) {
                            if (_queuedMetaById[rowId] && !_queuedMetaById[qid]) {
                                _queuedMetaById[qid] = _queuedMetaById[rowId];
                                delete _queuedMetaById[rowId];
                            }
                            queuedInputs.setProperty(i, "queueId", qid);
                            queuedInputs.setProperty(i, "position", posVal);
                            updated = true;
                            break;
                        }
                    }
                }
                if (!updated) {
                    queuedInputs.append({
                        queueId: qid,
                        taskId: String(ev.task_id ?? activeTaskId),
                        position: posVal,
                        textPreview: preview,
                        fullText: fullTxt,
                        filesJson: fJson,
                        fileCount: fCount,
                        scopedWorkerId: String(ev.worker_id ?? "")
                    });
                }
            }
        } else if (kind === "queued_inputs") {
            const items = Array.isArray(ev.items) ? ev.items : [];
            const activeItems = [];
            const bgByTask = ({});
            for (let i = 0; i < items.length; i++) {
                const it = items[i] || {};
                const qid = String(it.queue_id ?? it.id ?? "");
                if (qid.length === 0)
                    continue;
                const itTask = _eventOwnerTask(it.task_id ?? it.taskId, it.session_id ?? it.sessionId, null, "");
                if (itTask.length > 0 && activeTaskId.length > 0 && itTask !== activeTaskId) {
                    if (!bgByTask[itTask]) bgByTask[itTask] = [];
                    bgByTask[itTask].push(it);
                } else {
                    activeItems.push(it);
                }
            }
            for (const bt in bgByTask)
                _updateSnapshotQueue(bt, "replace", bgByTask[bt]);
            queuedInputs.clear();
            for (let i = 0; i < activeItems.length; i++) {
                const it = activeItems[i];
                const itQid = String(it.queue_id ?? it.id ?? "");
                const meta = _queuedMetaById[itQid] || null;
                const preview = String(it.text_preview ?? it.text ?? "");
                queuedInputs.append({
                    queueId: itQid,
                    taskId: String(it.task_id ?? activeTaskId),
                    position: Number(it.position ?? (queuedInputs.count + 1)),
                    textPreview: preview,
                    fullText: String(it.text ?? (meta && meta.fullText) ?? preview),
                    filesJson: (meta && meta.filesJson) ? String(meta.filesJson) : "[]",
                    fileCount: (meta && Number.isFinite(Number(meta.fileCount))) ? Number(meta.fileCount) : (Array.isArray(it.files) ? it.files.length : 0),
                    scopedWorkerId: String(it.worker_id ?? "")
                });
            }
        } else if (kind === "input_cancelled") {
            if (ev.commit_seq !== undefined)
                commitSeq = Math.max(commitSeq, Number(ev.commit_seq));
            const qid = String(ev.queue_id ?? ev.queueId ?? "");
            const evSid = String(ev.session_id ?? ev.sessionId ?? "");
            const ownerTask = _eventOwnerTask(ev.task_id ?? ev.taskId, evSid, null, "");
            if (_isOtherTaskEvent(ownerTask, evSid)) {
                const bgTid = ownerTask || (evSid.length > 0 ? String(_taskBySessionId[evSid] ?? "") : "");
                if (bgTid.length > 0 && qid.length > 0)
                    _updateSnapshotQueue(bgTid, "remove", qid);
            } else if (qid.length > 0) {
                for (let i = queuedInputs.count - 1; i >= 0; i--) {
                    if (queuedInputs.get(i).queueId === qid)
                        queuedInputs.remove(i, 1);
                }
                _renumberQueue();
            }
        } else if (kind === "input_dispatched") {
            if (ev.commit_seq !== undefined)
                commitSeq = Math.max(commitSeq, Number(ev.commit_seq));
            const qid = String(ev.queue_id ?? ev.queueId ?? "");
            const evSid = String(ev.session_id ?? ev.sessionId ?? "");
            const ownerTask = _eventOwnerTask(ev.task_id ?? ev.taskId, evSid, null, "");
            if (_isOtherTaskEvent(ownerTask, evSid)) {
                const bgTid = ownerTask || (evSid.length > 0 ? String(_taskBySessionId[evSid] ?? "") : "");
                if (bgTid.length > 0 && qid.length > 0) {
                    const snap = _ensureTaskSnapshot(bgTid);
                    let matchedBg = "";
                    for (let i = 0; i < snap.queuedInputs.length; i++) {
                        if (snap.queuedInputs[i] && snap.queuedInputs[i].queueId === qid) {
                            matchedBg = String(snap.queuedInputs[i].textPreview ?? "");
                            break;
                        }
                    }
                    _updateSnapshotQueue(bgTid, "remove", qid);
                    const bgBody = String(ev.text ?? ev.text_preview ?? matchedBg ?? "").trim();
                    if (bgBody.length > 0) {
                        const bid = "queued_turn_" + qid;
                        _upsertSnapshotBlock(bgTid, {
                            blockId: bid,
                            blockKind: "turn",
                            role: "user",
                            body: bgBody,
                            turnId: bid,
                            undoable: false
                        });
                    }
                }
            } else {
                let matchedText = "";
                if (qid.length > 0) {
                    for (let i = queuedInputs.count - 1; i >= 0; i--) {
                        const row = queuedInputs.get(i);
                        if (row && row.queueId === qid) {
                            if (matchedText.length === 0)
                                matchedText = String(row.textPreview ?? "");
                            queuedInputs.remove(i, 1);
                        }
                    }
                    _renumberQueue();
                }
                const bodyTxt = String(ev.text ?? ev.text_preview ?? matchedText ?? "").trim();
                if (qid.length > 0 && bodyTxt.length > 0) {
                    const bid = "queued_turn_" + qid;
                    streamModel.upsertBlock({
                        blockId: bid,
                        blockKind: "turn",
                        role: "user",
                        body: bodyTxt,
                        turnId: bid,
                        undoable: false
                    }, true);
                }
            }
        } else if (kind === "task_sm" || kind === "task") {
            const t = ev.task || ev;
            const tid = String(t.id ?? t.task_id ?? "");
            const st = String(t.sm_state ?? t.state ?? "idle").trim().toLowerCase();
            const fallbackSid = (Array.isArray(t.sessions) && t.sessions.length > 0)
                ? String(t.sessions[t.sessions.length - 1] ?? "").trim()
                : "";
            const resolvedSid = String(t.session_id ?? "").trim() || fallbackSid;
            if (tid.length > 0) {
                const mergedMeta = Object.assign({}, _taskMetaById[tid] || ({}), _plain(t));
                if (resolvedSid.length > 0)
                    mergedMeta.session_id = resolvedSid;
                _taskMetaById[tid] = mergedMeta;
                if (resolvedSid.length > 0)
                    _taskBySessionId[resolvedSid] = tid;
            }
            const artIds = Array.isArray(t.artifact_ids) ? t.artifact_ids : (Array.isArray(ev.artifact_ids) ? ev.artifact_ids : []);
            if (tid.length > 0 && artIds.length > 0) {
                for (let ai = 0; ai < artIds.length; ai++) {
                    const aid = String(artIds[ai] ?? "").trim();
                    if (aid.length === 0) continue;
                    _taskByArtifactId[aid] = tid;
                    if (tid === activeTaskId) {
                        if (!_a2uiModelsById[aid]) {
                            commandDispatched("a2ui_get", { artifact_id: aid });
                        } else if (streamModel.indexOf("a2ui_" + aid) < 0) {
                            const specObj = _a2uiSpecById[aid] || null;
                            streamModel.upsertBlock({
                                blockId: "a2ui_" + aid,
                                blockKind: "a2ui",
                                artifact_id: aid,
                                title: String((specObj && specObj.title) || "")
                            }, true);
                        }
                    }
                }
            }
            if (tid.length === 0 || tid === activeTaskId) {
                activeTaskState = st;
                activeTaskReason = String(t.reason_text ?? t.reason ?? "").trim();
                if (t.rev !== undefined && Number.isFinite(Number(t.rev)))
                    activeTaskRev = Number(t.rev);
                if (t.cwd && String(t.cwd).trim().length > 0)
                    workingDir = String(t.cwd).trim();
                const tSid = resolvedSid;
                if (tSid.length > 0) {
                    const hostHasLive = hostBridge && hostBridge.live && hostBridge.live[tSid];
                    if (activeSessionId.length === 0 && hostHasLive)
                        activeSessionId = tSid;
                    if (hostBridge && typeof hostBridge.request === "function" && hostBridge.connected && !_transcriptRequestedBySid[tSid]) {
                        _transcriptRequestedBySid[tSid] = true;
                        commandDispatched("transcript", { id: tSid, limit: 80 });
                    }
                    if (!stageStack.open && hostBridge && hostBridge.connected)
                        commandDispatched("panel_view_get", { task_id: tid, session: tSid });
                }
                if (String(sourceOp ?? "") === "task_sm_recover") {
                    if (st === "running" || st === "working") {
                        taskRunning = true;
                    } else {
                        const hasLiveWorking = activeSessionId.length > 0 && hostBridge && hostBridge.live
                            && hostBridge.live[activeSessionId]
                            && (hostBridge.live[activeSessionId].state === "working" || hostBridge.live[activeSessionId].state === "running");
                        taskRunning = hasLiveWorking;
                    }
                } else if (String(sourceOp ?? "") === "task_sm_get" && hostBridge && hostBridge.greeted) {
                    const liveEntry = (activeSessionId.length > 0 && hostBridge.live) ? hostBridge.live[activeSessionId] : null;
                    taskRunning = liveEntry ? (liveEntry.state === "working" || liveEntry.state === "running") : false;
                } else if (kind === "task_sm") {
                    taskRunning = (st === "running" || st === "working");
                }
                if (streamModel.blocks.count === 0 && tSid.length === 0) {
                    const promptSeed = String(t.prompt ?? "").trim();
                    if (promptSeed.length > 0) {
                        streamModel.upsertBlock({
                            blockId: "task_prompt_" + (tid || "active"),
                            blockKind: "turn",
                            role: "user",
                            body: promptSeed,
                            turnId: "task_prompt_" + (tid || "active"),
                            undoable: false
                        }, true);
                    }
                }
            }
            if (t.commit_seq !== undefined)
                commitSeq = Math.max(commitSeq, Number(t.commit_seq));
            const outcomeStr = String(t.outcome_line ?? t.outcome ?? "").trim();
            const reasonStr = String(t.reason_text ?? t.reason ?? "").trim();
            const detail = outcomeStr || reasonStr || String(t.summary ?? "").trim() || String(t.detail ?? "").trim();
            const cleanBeside = (detail.length > 0 && detail.toLowerCase() !== st) ? detail : "";
            const humanState = _humanTaskState(st);
            const isActiveNeed = _isActiveNeedsState(st);
            const isInterrupted = _isInterruptedState(st);
            const isRisk = isActiveNeed || isInterrupted;
            const isRoutineTask = Boolean(t.isRoutine ?? t.is_routine ?? (String(t.kind ?? "") === "routine"));
            if (tid.length > 0) {
                if (isActiveNeed && !_isPendingDeletedTask(tid)) {
                    _removeInterrupted(tid);
                    _upsertNeed({
                        entityId: tid,
                        taskId: tid,
                        icon: st === "paused_drift" ? "receipt_long" : "notifications_active",
                        title: String(t.title ?? activeTaskTitle ?? tid),
                        beside: cleanBeside || (st === "paused_drift" ? "Paused cleanly · Page changed" : humanState),
                        trailingText: humanState,
                        riskTone: true,
                        state: st
                    });
                } else if (isInterrupted && !_isPendingDeletedTask(tid)) {
                    _removeNeed(tid);
                    _upsertInterrupted({
                        entityId: tid,
                        taskId: tid,
                        icon: "error_outline",
                        title: String(t.title ?? activeTaskTitle ?? tid),
                        beside: cleanBeside || humanState,
                        trailingText: humanState,
                        riskTone: true,
                        state: st
                    });
                } else {
                    _removeNeed(tid);
                    _removeInterrupted(tid);
                }
                let found = false;
                for (let i = 0; i < tasks.count; i++) {
                    if (tasks.get(i).taskId === tid) {
                        tasks.setProperty(i, "state", st);
                        tasks.setProperty(i, "trailingText", humanState);
                        tasks.setProperty(i, "riskTone", isRisk);
                        if (cleanBeside.length > 0)
                            tasks.setProperty(i, "beside", cleanBeside);
                        if (t.title)
                            tasks.setProperty(i, "title", String(t.title));
                        found = true;
                        break;
                    }
                }
                if (!found && t.title) {
                    tasks.append(_normalizeRowItem({
                        id: tid,
                        taskId: tid,
                        title: t.title,
                        beside: cleanBeside,
                        trailingText: humanState,
                        riskTone: isRisk,
                        isRoutine: isRoutineTask,
                        state: st
                    }, "task"));
                }
                if (!isRoutineTask && st !== "paused_drift" && t.title) {
                    for (let ri = 0; ri < recentItems.count; ri++) {
                        const r = recentItems.get(ri);
                        if (r && (r.taskId === tid || r.entityId === tid)) {
                            recentItems.setProperty(ri, "state", st);
                            recentItems.setProperty(ri, "trailingText", humanState);
                            recentItems.setProperty(ri, "riskTone", isRisk);
                            if (cleanBeside.length > 0)
                                recentItems.setProperty(ri, "beside", cleanBeside);
                            if (t.title)
                                recentItems.setProperty(ri, "title", String(t.title));
                            break;
                        }
                    }
                }
                if (st === "paused_drift") {
                    const rawT = String(t.title ?? "").trim();
                    const cleanTitle = (rawT.length > 0 && rawT.indexOf("rt_") !== 0) ? rawT : "Standing routine";
                    _upsertNeed({
                        entityId: tid,
                        taskId: tid,
                        icon: "receipt_long",
                        title: cleanTitle,
                        beside: cleanBeside || "Paused cleanly · Page changed",
                        trailingText: "Needs you",
                        riskTone: true,
                        state: "paused_drift"
                    });
                }
            }
        } else if (kind === "origin_lease_state") {
            const incomingLeaseId = String(ev.lease_id ?? ev.leaseId ?? "");
            const evSid = String(ev.session ?? ev.session_id ?? ev.sessionId ?? "");
            const ownerTask = _eventOwnerTask(ev.task_id ?? ev.taskId, evSid, _taskByLeaseId, incomingLeaseId);
            const isOther = _isOtherTaskEvent(ownerTask, evSid);
            if (incomingLeaseId.length > 0 && (ownerTask.length > 0 || (!isOther && activeTaskId.length > 0)))
                _taskByLeaseId[incomingLeaseId] = ownerTask.length > 0 ? ownerTask : activeTaskId;
            let resolvedLease = null;
            if (isOther) {
                const bgTid = ownerTask || (evSid.length > 0 ? String(_taskBySessionId[evSid] ?? "") : "");
                if (bgTid.length > 0) {
                    const snap = _ensureTaskSnapshot(bgTid);
                    const keepBg = snap.activeBrowserLease && (incomingLeaseId.length === 0 || snap.activeBrowserLease.leaseId === incomingLeaseId);
                    resolvedLease = _normalizeBrowserLease(ev, keepBg ? snap.activeBrowserLease : null);
                    snap.activeBrowserLease = resolvedLease;
                }
            } else {
                const keepPrev = activeBrowserLease && (incomingLeaseId.length === 0 || activeBrowserLease.leaseId === incomingLeaseId);
                resolvedLease = _normalizeBrowserLease(ev, keepPrev ? activeBrowserLease : null);
                activeBrowserLease = resolvedLease;
                if (resolvedLease.commitSeq > commitSeq)
                    commitSeq = resolvedLease.commitSeq;
                _syncBrowserStageFromLease(resolvedLease);
            }
            if (resolvedLease && resolvedLease.leaseId) {
                const needKey = "lease_" + resolvedLease.leaseId;
                if (resolvedLease.state === "your_turn") {
                    _upsertNeed({
                        entityId: needKey,
                        taskId: ownerTask || activeTaskId || "",
                        icon: "language",
                        title: resolvedLease.allowedOrigin || "Browser needs you",
                        beside: resolvedLease.reason || "Your turn in the browser",
                        trailingText: "Your turn",
                        riskTone: true,
                        state: "waiting_user"
                    });
                } else {
                    _removeNeed(needKey);
                }
            }
        } else if (kind === "your_turn_entered") {
            const incomingLeaseId = String(ev.lease_id ?? ev.leaseId ?? "");
            const evSid = String(ev.session ?? ev.session_id ?? ev.sessionId ?? "");
            const ownerTask = _eventOwnerTask(ev.task_id ?? ev.taskId, evSid, _taskByLeaseId, incomingLeaseId);
            const isOther = _isOtherTaskEvent(ownerTask, evSid);
            if (incomingLeaseId.length > 0 && (ownerTask.length > 0 || (!isOther && activeTaskId.length > 0)))
                _taskByLeaseId[incomingLeaseId] = ownerTask.length > 0 ? ownerTask : activeTaskId;
            const merged = Object.assign({}, ev, {
                state: "your_turn",
                cross_channel_locked: ev.cross_channel_locked !== undefined ? ev.cross_channel_locked : true
            });
            let ytLease = null;
            if (isOther) {
                const bgTid = ownerTask || (evSid.length > 0 ? String(_taskBySessionId[evSid] ?? "") : "");
                if (bgTid.length > 0) {
                    const snap = _ensureTaskSnapshot(bgTid);
                    const keepBg = snap.activeBrowserLease && (incomingLeaseId.length === 0 || snap.activeBrowserLease.leaseId === incomingLeaseId);
                    ytLease = _normalizeBrowserLease(merged, keepBg ? snap.activeBrowserLease : null);
                    snap.activeBrowserLease = ytLease;
                }
            } else {
                const keepPrev = activeBrowserLease && (incomingLeaseId.length === 0 || activeBrowserLease.leaseId === incomingLeaseId);
                ytLease = _normalizeBrowserLease(merged, keepPrev ? activeBrowserLease : null);
                activeBrowserLease = ytLease;
                if (ytLease.commitSeq > commitSeq)
                    commitSeq = ytLease.commitSeq;
                _syncBrowserStageFromLease(ytLease);
                browserYourTurnEntered(ytLease.leaseId, ytLease.tabId, ytLease.allowedOrigin, ytLease.reason);
            }
            if (ytLease && ytLease.leaseId) {
                _upsertNeed({
                    entityId: "lease_" + ytLease.leaseId,
                    taskId: ownerTask || activeTaskId || "",
                    icon: "language",
                    title: ytLease.allowedOrigin || "Browser needs you",
                    beside: ytLease.reason || "Your turn in the browser",
                    trailingText: "Your turn",
                    riskTone: true,
                    state: "waiting_user"
                });
            }
        } else if (kind === "renderer_crashed") {
            const incomingTabId = String(ev.tab_id ?? ev.tabId ?? "");
            const incomingLeaseId = String(ev.lease_id ?? ev.leaseId ?? "");
            const evSid = String(ev.session ?? ev.session_id ?? ev.sessionId ?? "");
            const ownerTask = _eventOwnerTask(ev.task_id ?? ev.taskId, evSid, _taskByLeaseId, incomingLeaseId);
            const merged = Object.assign({}, ev, {
                state: "crashed",
                crash_code: String(ev.crash_code ?? ev.crashCode ?? ev.code ?? ev.status ?? "crashed")
            });
            if (_isOtherTaskEvent(ownerTask, evSid)) {
                const bgTid = ownerTask || (evSid.length > 0 ? String(_taskBySessionId[evSid] ?? "") : "");
                if (bgTid.length > 0) {
                    const snap = _ensureTaskSnapshot(bgTid);
                    const keepBg = snap.activeBrowserLease && (incomingTabId.length === 0 || snap.activeBrowserLease.tabId === incomingTabId);
                    snap.activeBrowserLease = _normalizeBrowserLease(merged, keepBg ? snap.activeBrowserLease : null);
                }
            } else {
                const keepPrev = activeBrowserLease && (incomingTabId.length === 0 || activeBrowserLease.tabId === incomingTabId);
                const nextLease = _normalizeBrowserLease(merged, keepPrev ? activeBrowserLease : null);
                activeBrowserLease = nextLease;
                if (nextLease.commitSeq > commitSeq)
                    commitSeq = nextLease.commitSeq;
                _syncBrowserStageFromLease(nextLease);
                browserRendererCrashed(nextLease.tabId, nextLease.crashCode);
            }
        } else if (kind === "vault_meta") {
            const rawList = Array.isArray(ev.entries)
                ? ev.entries
                : (Array.isArray(ev.items) ? ev.items : (ev.entry && typeof ev.entry === "object" ? [ev.entry] : []));
            const safeMeta = [];
            for (let i = 0; i < rawList.length; i++) {
                const it = rawList[i];
                if (!it || typeof it !== "object")
                    continue;
                safeMeta.push({
                    entryId: String(it.entry_id ?? it.entryId ?? ""),
                    label: String(it.label ?? ""),
                    vaultKind: String(it.vault_kind ?? it.vaultKind ?? ""),
                    originEtld: String(it.origin_etld ?? it.originEtld ?? ""),
                    usernameHint: String(it.username_hint ?? it.usernameHint ?? ""),
                    updatedMs: Number(it.updated_ms ?? it.updatedMs ?? 0)
                });
            }
            vaultMetaEntries = safeMeta;
            if (activeBrowserLease && activeBrowserLease.state !== "revoked" && activeBrowserLease.allowedOrigin) {
                const match = _findVaultMetaForOrigin(activeBrowserLease.allowedOrigin);
                if (match && (!activeBrowserLease.vaultMatchAvailable || activeBrowserLease.vaultEntryId.length === 0)) {
                    activeBrowserLease = Object.assign({}, activeBrowserLease, {
                        vaultMatchAvailable: true,
                        vaultEntryId: match.entryId
                    });
                    _syncBrowserStageFromLease(activeBrowserLease);
                }
            }
        } else if (kind === "vault_fill_grant") {
            if (ev.commit_seq !== undefined)
                commitSeq = Math.max(commitSeq, Number(ev.commit_seq));
            if (activeBrowserLease && activeBrowserLease.state !== "revoked") {
                const gl = String(ev.lease_id ?? ev.leaseId ?? activeBrowserLease.leaseId ?? "");
                const gt = String(ev.tab_id ?? ev.tabId ?? activeBrowserLease.tabId ?? "");
                const gid = String(ev.grant_id ?? ev.grantId ?? "");
                const orig = String(ev.origin_etld ?? ev.origin ?? activeBrowserLease.allowedOrigin ?? "");
                if ((gl.length === 0 || gl === activeBrowserLease.leaseId) && (gt.length === 0 || gt === activeBrowserLease.tabId)) {
                    if (gid.length > 0) {
                        // Persist grant so BrowserWebStage consumes it even if it mounts or attaches milliseconds later.
                        pendingVaultGrant = {
                            grantId: gid,
                            origin: orig,
                            leaseId: gl,
                            tabId: gt,
                            ts: Date.now()
                        };
                        _ensureBrowserStageOpen();
                        // Emit to BrowserWebStage to execute real blind consume_vault_fill on tacit-cef-host!
                        vaultFillGrantReceived(gid, orig, gl, gt);
                    } else {
                        // Headless/unit-test mock without grant_id
                        activeBrowserLease = Object.assign({}, activeBrowserLease, { vaultFilled: true, vaultError: "" });
                        _syncBrowserStageFromLease(activeBrowserLease);
                    }
                }
            }
        } else if (kind === "mutation_ack") {
            if (ev.commit_seq !== undefined)
                commitSeq = Math.max(commitSeq, Number(ev.commit_seq));
            else
                commitSeq = commitSeq + 1;
            const mid = String(ev.client_mutation_id ?? "");
            if (mid.length > 0 && pendingMutations && pendingMutations[mid]) {
                const next = Object.assign({}, pendingMutations);
                delete next[mid];
                pendingMutations = next;
            }
        } else if (kind === "mutation_nack") {
            const mid = String(ev.client_mutation_id ?? "");
            if (mid.length > 0 && pendingMutations && pendingMutations[mid]) {
                const next = Object.assign({}, pendingMutations);
                delete next[mid];
                pendingMutations = next;
            }
            if (ev.authoritative_patch) {
                const nackArtId = String(ev.authoritative_patch.artifact_id ?? ev.artifact_id ?? "");
                const nackModel = nackArtId.length > 0 ? a2uiModelFor(nackArtId) : a2uiModel;
                nackModel.applyPatch(ev.authoritative_patch);
            }
            mutationNacked(mid, String(ev.reason ?? "Conflict"));
        } else if (kind === "stream_block") {
            const blk = ev.block ?? ev;
            const evTask = String(ev.task_id ?? ev.taskId ?? (blk && blk.task_id) ?? "").trim();
            if (evTask.length > 0 && activeTaskId.length > 0 && evTask !== activeTaskId)
                _upsertSnapshotBlock(evTask, blk);
            else
                streamModel.upsertBlock(blk, ev.immediate === true);
        } else if (kind === "stream_reset") {
            streamModel.resetBlocks(ev.blocks ?? []);
        } else if (kind === "today_snapshot") {
            if (Array.isArray(ev.needs_you ?? ev.needsYou))
                _syncSimpleList(needsYou, ev.needs_you ?? ev.needsYou, "entityId", it => _normalizeRowItem(it, "need"));
            if (Array.isArray(ev.recent ?? ev.recentItems)) {
                const filtered = [];
                const seenTask = {};
                const rawRecents = ev.recent ?? ev.recentItems;
                for (let i = 0; i < rawRecents.length && filtered.length < 4; i++) {
                    const norm = _normalizeRowItem(rawRecents[i], "recent");
                    if (norm.isRoutine || norm.state === "paused_drift" || norm.taskId.indexOf("mail://") === 0)
                        continue;
                    if (seenTask[norm.taskId])
                        continue;
                    seenTask[norm.taskId] = true;
                    filtered.push(norm);
                }
                _syncSimpleList(recentItems, filtered, "entityId", it => it);
            }
        } else if (kind === "tasks_snapshot") {
            if (Array.isArray(ev.tasks))
                _syncSimpleList(tasks, ev.tasks, "entityId", it => _normalizeRowItem(it, "task"));
            if (Array.isArray(ev.routines))
                _syncSimpleList(routines, ev.routines, "entityId", it => _normalizeRowItem(it, "routine"));
        } else if (kind === "peek_ready") {
            activePeek = _normalizePeek(ev, activePeek);
        } else if (kind === "peek_closed") {
            activePeek = null;
            if (stageStack.current && (stageStack.current.kind === "peek" || stageStack.current.kind === "preview"))
                stageStack.pop();
        } else if (kind === "peek_error") {
            const prevUri = activePeek ? String(activePeek.uri ?? "") : "";
            const prevRev = activePeek ? String(activePeek.rev ?? "") : "";
            activePeek = {
                uri: String(ev.uri ?? prevUri),
                rev: ev.rev !== undefined && ev.rev !== null ? String(ev.rev) : prevRev,
                kind: "error",
                pages: 0,
                page: 0,
                previewPath: "",
                textHead: "",
                table: null,
                entries: null,
                facts: ({}),
                errorCode: String(ev.code ?? "error"),
                errorMessage: String(ev.message ?? "").trim().length > 0 ? _humanizeError(ev.message) : ""
            };
        } else if (kind === "object_updated") {
            if (ev.commit_seq !== undefined)
                commitSeq = Math.max(commitSeq, Number(ev.commit_seq));
            if (activePeek && activePeek.uri && String(ev.uri ?? "") === String(activePeek.uri)) {
                const evRev = ev.rev !== undefined && ev.rev !== null ? String(ev.rev) : "";
                if (ev.changed_on_disk === true) {
                    activePeek = Object.assign({}, activePeek, {
                        errorCode: "changed_on_disk",
                        errorMessage: String(ev.message ?? "This file changed on disk. Open preview again to refresh.")
                    });
                } else if (evRev.length === 0 || String(activePeek.rev ?? "").length === 0 || evRev === String(activePeek.rev)) {
                    const nextFacts = Object.assign({}, activePeek.facts || ({}));
                    let nextPages = activePeek.pages;
                    if (ev.facts && typeof ev.facts === "object")
                        Object.assign(nextFacts, ev.facts);
                    const delta = Array.isArray(ev.facets_delta) ? ev.facets_delta : [];
                    for (let i = 0; i < delta.length; i++) {
                        const f = delta[i];
                        if (!f || typeof f !== "object")
                            continue;
                        if (f.page_count !== undefined && f.page_count !== null)
                            nextPages = Math.max(nextPages, Number(f.page_count));
                        if (f.duration_ms !== undefined && f.duration_ms !== null)
                            nextFacts.duration_ms = Number(f.duration_ms);
                        if (f.width && f.height)
                            nextFacts.dims = [Number(f.width), Number(f.height)];
                    }
                    activePeek = Object.assign({}, activePeek, {
                        rev: evRev.length > 0 ? evRev : activePeek.rev,
                        pages: nextPages,
                        facts: nextFacts
                    });
                }
            }
        } else if (kind === "lens") {
            const sess = (ev.session && typeof ev.session === "object") ? ev.session : ev;
            activeLensSession = sess;
            lensFlipping = false;
            reversibleSessionId = String(sess.session_id ?? sess.sessionId ?? "");
            reversibleAppLabel = _appLabelForId(sess.app_label ?? sess.appLabel ?? sess.app ?? "");
            if (sess.commit_seq !== undefined)
                commitSeq = Math.max(commitSeq, Number(sess.commit_seq));
            const ackId = String(ev.acked_mutation_id ?? "");
            if (ackId.length > 0 && pendingMutations && pendingMutations[ackId]) {
                const nextMut = Object.assign({}, pendingMutations);
                delete nextMut[ackId];
                pendingMutations = nextMut;
            }
        } else if (kind === "lens_flipping") {
            lensFlipping = true;
            if (ev.session_id !== undefined)
                reversibleSessionId = String(ev.session_id);
            if (ev.commit_seq !== undefined)
                commitSeq = Math.max(commitSeq, Number(ev.commit_seq));
        } else if (kind === "lens_error") {
            lensFlipping = false;
            if (ev.session && typeof ev.session === "object")
                activeLensSession = ev.session;
            mutationNacked(String(ev.req_id ?? ev.session_id ?? ""), String(ev.message ?? ev.code ?? "Could not switch view."));
        } else if (kind === "lens_session") {
            reversibleAppLabel = _appLabelForId(ev.app_label ?? ev.appLabel ?? ev.app ?? "");
            reversibleSessionId = String(ev.session_id ?? ev.sessionId ?? "");
        } else if (kind === "object" || kind === "object_resolved") {
            const obj = (ev.object && typeof ev.object === "object")
                ? ev.object
                : ((ev.handle && typeof ev.handle === "object") ? ev.handle : null);
            if (obj)
                lastResolvedObject = obj;
        } else if (kind === "meeting_started" || kind === "meeting_status" || kind === "meeting_finished") {
            activeMeeting = ev;
        } else if (kind === "studio_generated") {
            if (ev.ok !== false && ev.path) {
                const outPath = String(ev.path ?? "").trim();
                const base = outPath.split("/").filter(s => s.length > 0).pop() || "Deliverable";
                const fmt = String(ev.format ?? "").trim().toLowerCase();
                const fmtLabel = fmt.length > 0 ? fmt.toUpperCase() : "File";
                const szStr = _formatDeliverableSize(ev.size_bytes);
                const facts = szStr.length > 0 ? (fmtLabel + " · " + szStr) : fmtLabel;
                const fileUri = outPath.startsWith("/") ? ("file://" + outPath) : outPath;
                const delivId = "deliv_" + (++_turnSeq);
                const delivBlock = {
                    blockId: delivId,
                    blockKind: "deliverable",
                    title: "Exported file",
                    payload: {
                        title: "Exported file",
                        files: [{
                            id: delivId + "_f",
                            title: base,
                            beside: facts,
                            trailingText: "Space to preview",
                            objectHandle: {
                                uri: fileUri,
                                display_name: base,
                                title: base,
                                kind: fmt || "file",
                                subtitle: facts,
                                size_bytes: Number(ev.size_bytes ?? 0)
                            }
                        }]
                    }
                };
                const evTask = String(ev.task_id ?? ev.taskId ?? "").trim();
                if (evTask.length > 0 && activeTaskId.length > 0 && evTask !== activeTaskId)
                    _upsertSnapshotBlock(evTask, delivBlock);
                else
                    streamModel.upsertBlock(delivBlock, true);
            }
        } else if (kind === "app_installed") {
            if (ev.ok !== false && ev.uuid) {
                const artKey = String(ev.artifact_id ?? ev.app_id ?? ev.uuid);
                const nextMap = Object.assign({}, installedAppsByArtifact || ({}));
                nextMap[artKey] = {
                    uuid: String(ev.uuid),
                    name: String(ev.name ?? "Custom App"),
                    origin: String(ev.origin ?? "")
                };
                _setInstalledAppsMap(nextMap);
                appInstallError = "";
            }
        } else if (kind === "app_uninstalled") {
            if (ev.ok !== false) {
                const removedUuid = String(ev.uuid ?? "");
                const nextMap = Object.assign({}, installedAppsByArtifact || ({}));
                for (const k in nextMap) {
                    if (nextMap[k] && nextMap[k].uuid === removedUuid)
                        delete nextMap[k];
                }
                _setInstalledAppsMap(nextMap);
                appInstallError = "";
            }
        } else if (kind === "connector_list" || kind === "connectors") {
            const rawConns = ev.connectors ?? ev.connections ?? ev.items ?? [];
            const acc = [];
            for (let i = 0; i < rawConns.length; i++) {
                const c = rawConns[i] || {};
                const cid = String(c.connection_id ?? c.connector_id ?? c.id ?? "");
                const statusStr = String(c.status ?? (c.connected ? "connected" : "disconnected")).trim().toLowerCase();
                const isReauth = statusStr === "reauth_required" || c.reauth_required === true;
                const isPending = statusStr === "auth_pending" || statusStr === "pending" || c.auth_pending === true;
                const isConn = !isReauth && !isPending && (statusStr === "connected" || Boolean(c.connected));
                const tierRaw = String(c.tier ?? c.scope_label ?? "");
                const scopeText = isReauth
                    ? "Sign in to grant access"
                    : (isPending ? "Waiting for sign-in…" : _scopeLabelForTier(tierRaw, isConn));
                const tiers = Array.isArray(c.permission_tiers)
                    ? c.permission_tiers.map(x => String(x))
                    : (Array.isArray(c.permissionTiers) ? c.permissionTiers.map(x => String(x)) : []);
                if (cid.length > 0) {
                    const pendingTier = pendingReauthTierFor(cid);
                    if (!isReauth && (!isConn || (pendingTier.length > 0 && tierRaw === pendingTier)))
                        _setPendingReauthTier(cid, "");
                }
                _recordConnectorMeta(cid, scopeText, tierRaw, tiers, isConn);
                acc.push({
                    connector_id: cid,
                    layer: String(c.transport ?? "").indexOf("mcp") >= 0 ? "mcp" : "oauth",
                    icon: String(c.transport ?? "").indexOf("mcp") >= 0 ? "extension" : "link",
                    name: String(c.name ?? c.display_name ?? c.connection_id ?? ""),
                    subtitle: String(c.subtitle ?? c.description ?? c.transport ?? ""),
                    scope_label: scopeText,
                    permission_tiers: tiers,
                    status: statusStr,
                    connected: isConn,
                    auth_pending: isPending,
                    reauth_required: isReauth,
                    vault_backed: c.vault_backed !== undefined ? Boolean(c.vault_backed) : true
                });
            }
            _hydratedAccounts = acc;
            _rebuildConnections();
            hydrationCount = hydrationCount + 1;
        } else if (kind === "app_list" || kind === "apps") {
            const rawApps = ev.apps ?? ev.items ?? [];
            const appsOut = [];
            const nextInstalled = Object.assign({}, installedAppsByArtifact || ({}));
            let installedChanged = false;
            for (let i = 0; i < rawApps.length; i++) {
                const a = rawApps[i] || {};
                const appUuid = String(a.uuid ?? a.id ?? "");
                const artKey = String(a.artifact_id ?? a.app_id ?? "").trim();
                if (artKey.length > 0 && appUuid.length > 0) {
                    nextInstalled[artKey] = {
                        uuid: appUuid,
                        name: String(a.name ?? a.title ?? artKey),
                        origin: String(a.origin ?? "")
                    };
                    installedChanged = true;
                }
                appsOut.push({
                    connector_id: appUuid,
                    layer: "installed_app",
                    icon: "widgets",
                    name: String(a.name ?? a.title ?? a.uuid ?? ""),
                    subtitle: "Local offline app",
                    scope_label: "Installed",
                    connected: true,
                    vault_backed: false
                });
            }
            if (installedChanged)
                _setInstalledAppsMap(nextInstalled);
            _hydratedApps = appsOut;
            _rebuildConnections();
            hydrationCount = hydrationCount + 1;
        } else if (kind === "task_sm_list" || kind === "tasks_list") {
            const rawTasks = ev.tasks ?? ev.items ?? [];
            if (Array.isArray(rawTasks)) {
                const liveIds = {};
                for (let li = 0; li < rawTasks.length; li++) {
                    const lid = String((rawTasks[li] && (rawTasks[li].task_id ?? rawTasks[li].id)) ?? "").trim();
                    if (lid.length > 0)
                        liveIds[lid] = true;
                }
                const keepNonTaskOrLive = function(it) {
                    if (!it) return false;
                    const eid = String(it.entityId ?? "");
                    const tid = String(it.taskId ?? "");
                    if (eid.indexOf("mail://") === 0 || eid.indexOf("mail_phish_") === 0
                            || eid.indexOf("cal://") === 0 || eid.indexOf("drift_") === 0 || eid.indexOf("lease_") === 0) {
                        return true;
                    }
                    return Boolean(liveIds[tid] || liveIds[eid]);
                };
                _hydratedNeeds = _hydratedNeeds.filter(keepNonTaskOrLive);
                _hydratedInterrupted = _hydratedInterrupted.filter(keepNonTaskOrLive);

                const recentCandidates = [];
                _syncSimpleList(tasks, rawTasks, "entityId", it => {
                    const tid = String(it.task_id ?? it.id ?? "").trim();
                    if (tid.length > 0) {
                        _taskMetaById[tid] = Object.assign({}, _taskMetaById[tid] || ({}), _plain(it));
                        const tSid = String(it.session_id ?? "").trim();
                        if (tSid.length > 0)
                            _taskBySessionId[tSid] = tid;
                    }
                    const rawState = String(it.sm_state ?? it.state ?? "").trim().toLowerCase();
                    if (tid.length > 0 && tid === activeTaskId) {
                        activeTaskState = rawState;
                        activeTaskReason = String(it.reason_text ?? "").trim();
                        if (it.rev !== undefined && Number.isFinite(Number(it.rev)))
                            activeTaskRev = Number(it.rev);
                    }
                    const outcomeStr = String(it.outcome_line ?? "").trim();
                    const reasonStr = String(it.reason_text ?? "").trim();
                    const summaryStr = String(it.summary ?? "").trim();
                    const detailStr = String(it.detail ?? "").trim();
                    const detail = outcomeStr || reasonStr || summaryStr || detailStr;
                    const cleanBeside = (detail.length > 0 && detail.toLowerCase() !== rawState) ? detail : "";
                    const isRoutineTask = Boolean(it.isRoutine ?? it.is_routine ?? (String(it.kind ?? "") === "routine"));
                    const rawTitle = String(it.title ?? "").trim();
                    const cleanTitle = (rawTitle.length > 0 && rawTitle.indexOf("rt_") !== 0)
                        ? rawTitle
                        : (isRoutineTask ? (_routineTitleForId(String(it.routine_id ?? tid)) || "Standing routine") : (rawTitle || tid || "Task"));
                    const isActiveNeed = _isActiveNeedsState(rawState);
                    const isInterrupted = _isInterruptedState(rawState);
                    const iconName = (rawState === "running" || rawState === "working") ? "sync"
                        : (isInterrupted ? "error_outline"
                            : (isActiveNeed ? "notifications_active" : "task_alt"));
                    const humanState = _humanTaskState(rawState);
                    if (isActiveNeed && tid.length > 0 && !_isPendingDeletedTask(tid)) {
                        _removeInterrupted(tid);
                        _upsertNeed({
                            entityId: tid,
                            taskId: tid,
                            icon: rawState === "paused_drift" ? "receipt_long" : iconName,
                            title: cleanTitle,
                            beside: cleanBeside || (rawState === "paused_drift" ? "Paused cleanly · Page changed" : humanState),
                            trailingText: humanState,
                            riskTone: true,
                            state: rawState
                        });
                    } else if (isInterrupted && tid.length > 0 && !_isPendingDeletedTask(tid)) {
                        _removeNeed(tid);
                        _upsertInterrupted({
                            entityId: tid,
                            taskId: tid,
                            icon: "error_outline",
                            title: cleanTitle,
                            beside: cleanBeside || humanState,
                            trailingText: humanState,
                            riskTone: true,
                            state: rawState
                        });
                    } else {
                        if (tid.length > 0) {
                            _removeNeed(tid);
                            _removeInterrupted(tid);
                        }
                        if (!isRoutineTask && tid.length > 0 && !_isPendingDeletedTask(tid)
                                && tid.indexOf("mail://") !== 0 && tid.indexOf("drift_") !== 0 && recentCandidates.length < 4) {
                            recentCandidates.push({
                                tid: tid,
                                title: cleanTitle,
                                icon: "description",
                                trailingText: humanState,
                                state: rawState,
                                beside: cleanBeside
                            });
                        }
                    }
                    return _normalizeRowItem({
                        id: tid,
                        taskId: tid,
                        icon: iconName,
                        title: cleanTitle,
                        beside: cleanBeside,
                        trailingText: humanState,
                        riskTone: isInterrupted || isActiveNeed,
                        isRoutine: isRoutineTask,
                        state: rawState
                    }, "task");
                });
                _syncFilteredNeedsAndInterrupted();
                for (let ri = recentItems.count - 1; ri >= 0; ri--) {
                    const rrow = recentItems.get(ri);
                    const rtid = rrow ? String(rrow.taskId || rrow.entityId || "") : "";
                    if (rtid.length > 0 && (_isPendingDeletedTask(rtid) || !liveIds[rtid]))
                        recentItems.remove(ri, 1);
                }
                for (let i = recentCandidates.length - 1; i >= 0; i--) {
                    const rc = recentCandidates[i];
                    _upsertRecentTask(rc.tid, rc.title, rc.icon, rc.trailingText, rc.state, rc.beside);
                }
            }
            hydrationCount = hydrationCount + 1;
        } else if (kind === "lens_result") {
            const items = ev.objects ?? ev.items ?? [];
            if (Array.isArray(items)) {
                for (let i = 0; i < items.length; i++) {
                    const obj = items[i] || {};
                    const trust = (obj.trust && typeof obj.trust === "object") ? obj.trust : ({});
                    const uri = String(obj.uri ?? "");
                    const isPhish = trust.reply_to_mismatch === true || trust.origin === "email_unverified" || trust.suppress_trust_shortcuts === true;
                    if (isPhish) {
                        _upsertNeed({
                            entityId: uri || ("mail_phish_" + i),
                            icon: "warning",
                            title: String(obj.display_name ?? obj.subject ?? "Unverified email"),
                            beside: String(trust.provenance_banner ?? "Reply-To differs from sender · Trust shortcuts suppressed"),
                            trailingText: "Review",
                            riskTone: true,
                            peekable: false,
                            objectHandle: obj
                        });
                    } else if (uri.indexOf("cal://") === 0) {
                        // Separate calendar events into upcomingEvents so they never hide urgent Needs You tasks.
                        _setNativeConnectorState("tacit.calendar", true, "Active");
                        _upsertUpcomingEvent({
                            entityId: uri,
                            taskId: "",
                            icon: "calendar_today",
                            title: String(obj.display_name ?? "Calendar event"),
                            beside: String(obj.subtitle ?? "Calendar"),
                            trailingText: "Peek",
                            riskTone: false,
                            peekable: true,
                            objectHandle: obj,
                            stageKind: "peek"
                        });
                    } else if (uri.indexOf("mail://") === 0) {
                        _setNativeConnectorState("tacit.mail", true, "Active");
                    }
                }
            }
            hydrationCount = hydrationCount + 1;
        } else if (kind === "routine_list" || kind === "routines_list" || kind === "routines") {
            if (Array.isArray(ev.routines)) {
                _syncSimpleList(routines, ev.routines, "entityId", it => {
                    const trigLbl = (it.trigger && typeof it.trigger === "object" && it.trigger.label)
                        ? String(it.trigger.label).trim()
                        : String(it.schedule_label ?? "").trim();
                    const stepN = Array.isArray(it.steps) ? it.steps.length : 0;
                    const stepText = stepN === 1 ? "1 step" : (stepN > 1 ? (stepN + " steps") : "");
                    const besideText = trigLbl.length > 0 && stepText.length > 0
                        ? (trigLbl + " · " + stepText)
                        : (trigLbl.length > 0 ? trigLbl : stepText);
                    return _normalizeRowItem({
                        id: it.routine_id ?? it.id,
                        icon: "schedule",
                        title: it.title ?? it.routine_id ?? "Routine",
                        beside: besideText,
                        trailingText: it.enabled === false ? "Paused" : "Active",
                        isRoutine: true,
                        state: it.enabled === false ? "paused" : "ready"
                    }, "routine");
                });
            }
            hydrationCount = hydrationCount + 1;
        } else if (kind === "routine_drift") {
            const rid = String(ev.routine_id ?? "").trim();
            const rawTitle = String(ev.title ?? "").trim();
            const titleText = (rawTitle.length > 0 && rawTitle.indexOf("rt_") !== 0)
                ? rawTitle
                : (_routineTitleForId(rid) || "Standing routine");
            const clicksRaw = Number(ev.clicks_executed ?? 0);
            const clicks = Number.isFinite(clicksRaw) ? Math.max(0, Math.trunc(clicksRaw)) : 0;
            const clickNote = clicks === 1 ? "1 click" : (clicks + " clicks");
            const msgText = String(ev.message ?? "").trim();
            const besideText = msgText.length > 0
                ? (msgText + " · " + clickNote)
                : ("Paused cleanly · " + _humanDriftReason(ev.drift_reason) + " (" + clickNote + ")");
            const taskRef = String(ev.task_id ?? "").trim();
            _upsertNeed({
                entityId: taskRef.length > 0 ? taskRef : ("drift_" + (rid || "routine")),
                taskId: taskRef,
                icon: "receipt_long",
                title: titleText,
                beside: besideText,
                trailingText: "Needs you",
                riskTone: true,
                state: "paused_drift"
            });
        } else if (kind === "a2ui_patched" || kind === "a2ui_state" || kind === "a2ui_artifact") {
            const artId = String(ev.artifact_id ?? (ev.patch && ev.patch.artifact_id) ?? a2uiModel.artifactId ?? "");
            const evSid = String(ev.session ?? ev.session_id ?? ev.sessionId ?? "");
            const ownerTask = _eventOwnerTask(ev.task_id ?? ev.taskId ?? (ev.patch && ev.patch.task_id), evSid, _taskByArtifactId, artId);
            const isOther = _isOtherTaskEvent(ownerTask, evSid);
            if (artId.length > 0 && (ownerTask.length > 0 || (!isOther && activeTaskId.length > 0)))
                _taskByArtifactId[artId] = ownerTask.length > 0 ? ownerTask : activeTaskId;
            if (ev.spec && typeof ev.spec === "object" && artId.length > 0)
                _a2uiSpecById[artId] = _plain(ev.spec);
            if (ev.installed_app_uuid && artId.length > 0) {
                const nextInst = Object.assign({}, installedAppsByArtifact || ({}));
                nextInst[artId] = {
                    uuid: String(ev.installed_app_uuid),
                    name: String((ev.spec && ev.spec.title) || artId),
                    origin: ""
                };
                _setInstalledAppsMap(nextInst);
            }
            if (isOther && artId.length === 0)
                return;
            const targetModel = artId.length > 0 ? a2uiModelFor(artId, isOther) : a2uiModel;
            if (ev.patch && typeof ev.patch === "object") {
                targetModel.applyPatch(ev.patch);
            } else if (ev.spec && Array.isArray(ev.spec.nodes) && ev.spec.nodes.length > 0) {
                const insertOps = [];
                for (let i = 0; i < ev.spec.nodes.length; i++) {
                    const nd = ev.spec.nodes[i];
                    if (!nd || typeof nd !== "object") continue;
                    const nid = String(nd.id ?? nd.node_id ?? nd.nodeId ?? ("n_" + i));
                    insertOps.push({ op: "Insert", node_id: nid, node: nd });
                }
                targetModel.applyPatch({
                    full_reset: true,
                    artifact_id: artId,
                    ops: insertOps,
                    state: ev.state,
                    patch_seq: ev.patch_seq
                });
            }
            if (ev.state && typeof ev.state === "object" && (!ev.patch || !ev.patch.state))
                targetModel.applyPatch({ artifact_id: artId, ops: [], state: ev.state, patch_seq: ev.patch_seq });
            if (ev.computed_outputs && typeof ev.computed_outputs === "object")
                targetModel.applyComputedOutputs(ev.computed_outputs, String(ev.node_id ?? ""), (ev.patch && Array.isArray(ev.patch.ops)) ? ev.patch.ops : null);
            const artTitle = String((ev.spec && ev.spec.title) ? ev.spec.title : "");
            if (isOther) {
                if (ownerTask.length > 0 && artId.length > 0) {
                    const snap = _ensureTaskSnapshot(ownerTask);
                    snap.activeA2uiArtifactId = artId;
                    _upsertSnapshotBlock(ownerTask, {
                        blockId: "a2ui_" + artId,
                        blockKind: "a2ui",
                        artifact_id: artId,
                        title: artTitle
                    });
                }
            } else {
                if (artId.length > 0 && a2uiModel !== targetModel)
                    a2uiModel = targetModel;
                if (kind === "a2ui_artifact" && artId.length > 0 && streamModel.indexOf("a2ui_" + artId) < 0) {
                    streamModel.upsertBlock({
                        blockId: "a2ui_" + artId,
                        blockKind: "a2ui",
                        artifact_id: artId,
                        title: artTitle
                    }, true);
                }
            }
        } else if (kind === "task_sm_search") {
            const ids = Array.isArray(ev.task_ids) ? ev.task_ids.map(x => String(x ?? "").trim()).filter(x => x.length > 0) : [];
            searchMatchedTaskIds = ids;
        } else if (kind === "app_opened" || kind === "app_detail") {
            const manifest = (ev.manifest && typeof ev.manifest === "object") ? _plain(ev.manifest) : ({});
            const spec = (ev.a2ui_spec && typeof ev.a2ui_spec === "object") ? _plain(ev.a2ui_spec)
                : ((ev.spec && typeof ev.spec === "object") ? _plain(ev.spec) : null);
            const saved = (ev.saved_state && typeof ev.saved_state === "object") ? _plain(ev.saved_state)
                : ((ev.state && typeof ev.state === "object") ? _plain(ev.state) : ({}));
            const appName = String(ev.name ?? manifest.name ?? (spec && spec.title) ?? "App");
            const appUuid = String(ev.uuid ?? manifest.uuid ?? ev.id ?? "");
            openStage("interactive_app", appName, "Installed app", {
                appId: String(ev.id ?? ev.artifact_id ?? appUuid),
                installed: true,
                installedUuid: appUuid,
                openedAsInstalledApp: true,
                manifest: manifest,
                a2uiSpec: spec,
                savedState: saved,
                appUrl: String(ev.url ?? "")
            });
        } else if (kind === "connector_auth_url") {
            const authUrl = String(ev.auth_url ?? ev.url ?? "").trim();
            const cid = String(ev.connector_id ?? ev.connection_id ?? "").trim();
            const fid = String(ev.flow_id ?? "").trim();
            if (/^https?:\/\//i.test(authUrl)) {
                Qt.openUrlExternally(authUrl);
                lastScopeError = "";
                if (cid.length > 0) {
                    pendingOAuthConnectorId = cid;
                    pendingOAuthFlowId = fid;
                    _oauthPollCount = 0;
                    connectionsModel.setScope(cid, "Waiting for sign-in…");
                    _syncConnectionScopeStage(cid, "Waiting for sign-in…");
                }
                actionHint = "Opened sign-in in your browser — waiting for confirmation…";
            } else {
                actionHint = "Could not open sign-in link.";
            }
        } else if (kind === "connector_auth_status" || kind === "connector_auth_changed") {
            const stLow = String(ev.status ?? ev.state ?? "").trim().toLowerCase();
            const cid = String(ev.connector_id ?? ev.connection_id ?? pendingOAuthConnectorId ?? "").trim();
            if (stLow === "reauth_required") {
                pendingOAuthConnectorId = "";
                pendingOAuthFlowId = "";
                _oauthPollCount = 0;
                if (cid.length > 0) {
                    connectionsModel.setScope(cid, "Sign in to grant access");
                    _syncConnectionScopeStage(cid, "Sign in to grant access");
                }
                lastScopeError = "Access expired. Sign in to grant access again.";
                actionHint = lastScopeError;
            } else if (stLow === "ok" || stLow === "connected" || stLow === "succeeded" || stLow === "completed" || ev.connected === true) {
                pendingOAuthConnectorId = "";
                pendingOAuthFlowId = "";
                _oauthPollCount = 0;
                if (cid.length > 0)
                    _setPendingReauthTier(cid, "");
                lastScopeError = "";
                actionHint = "Connected.";
                commandDispatched("connector_list", {});
            } else if (stLow === "failed" || stLow === "error" || stLow === "expired" || stLow === "denied" || stLow === "cancelled") {
                pendingOAuthConnectorId = "";
                pendingOAuthFlowId = "";
                _oauthPollCount = 0;
                if (cid.length > 0) {
                    connectionsModel.setScope(cid, "Not connected");
                    _syncConnectionScopeStage(cid, "Not connected");
                }
                lastScopeError = _humanizeError(ev.error_message ?? ev.message ?? ev.error ?? "Sign-in did not complete.");
                actionHint = lastScopeError;
            }
        } else if (kind === "web_promoted") {
            if (ev.ok === false) {
                const fallbackUrl = String(ev.url ?? _lastPromoteUrl ?? "").trim();
                if (/^https?:\/\//i.test(fallbackUrl)) {
                    Qt.openUrlExternally(fallbackUrl);
                } else {
                    actionHint = _humanizeError(ev.message ?? "Could not open in Browser.");
                }
            }
        } else if (kind === "audio_briefing_ready") {
            actionHint = "";
            const outPath = String(ev.path ?? "").trim();
            if (outPath.length > 0) {
                const durMs = Math.max(0, Number(ev.duration_ms ?? 0));
                const totalSec = Math.round(durMs / 1000);
                const mins = Math.floor(totalSec / 60);
                const secs = totalSec % 60;
                const durLabel = mins + ":" + (secs < 10 ? "0" : "") + secs;
                const bid = "deliv_audio_" + (_pendingAudioBriefingTurnId || (++_turnSeq));
                _pendingAudioBriefingTurnId = "";
                streamModel.upsertBlock({
                    blockId: bid,
                    blockKind: "deliverable",
                    title: "Audio summary",
                    payload: {
                        title: "Audio summary",
                        audioTitle: "Audio summary",
                        audioPath: outPath,
                        audioDuration: durLabel,
                        peaks: Array.isArray(ev.peaks_120) ? ev.peaks_120 : []
                    }
                }, true);
            }
        } else if (kind === "audio_briefing_error") {
            _pendingAudioBriefingTurnId = "";
            actionHint = _humanizeError(ev.message ?? ev.code ?? "Could not create audio summary.");
        } else if (kind === "routine" || kind === "routine_detail") {
            const rt = ev.routine || ev;
            const rid = String(rt.routine_id ?? rt.id ?? activeTaskId ?? "");
            if (rid.length > 0 && (activeTaskId === rid || activePlace === "task")) {
                activeTaskTitle = String(rt.title ?? activeTaskTitle ?? "Standing routine");
                streamModel.upsertBlock({
                    blockId: "routine_steps_" + rid,
                    blockKind: "routine_steps",
                    title: String(rt.title ?? "Standing routine"),
                    subtitle: String((rt.trigger && rt.trigger.label) || rt.schedule_label || ""),
                    payload: rt
                }, true);
            }
        } else if (kind === "routine_done") {
            const rid = String(ev.routine_id ?? "").trim();
            const n = Number(ev.executed_steps ?? 0);
            actionHint = n > 0 ? ("Routine finished (" + n + (n === 1 ? " step" : " steps") + ").") : "Routine finished.";
            if (rid.length > 0)
                commandDispatched("routine_get", { routine_id: rid });
        } else if (kind === "routine_waiting_user") {
            const rid = String(ev.routine_id ?? "").trim();
            const stepIdx = Number(ev.blocked_step_index ?? 0);
            const reasonStr = String(ev.reason ?? "Needs your help in the browser.").trim();
            actionHint = stepIdx > 0 ? ("Paused at step " + stepIdx + ": " + reasonStr) : reasonStr;
            if (rid.length > 0) {
                _upsertNeed({
                    entityId: "drift_" + rid,
                    taskId: String(ev.task_id ?? rid),
                    icon: "receipt_long",
                    title: _routineTitleForId(rid) || "Standing routine",
                    beside: actionHint,
                    trailingText: "Needs you",
                    riskTone: true,
                    state: "waiting_user"
                });
            }
        } else if (kind === "routine_repaired") {
            actionHint = "Routine step updated.";
            if (ev.routine && typeof ev.routine === "object") {
                const rt = ev.routine;
                const rid = String(rt.routine_id ?? ev.routine_id ?? "");
                if (rid.length > 0) {
                    _removeNeed("drift_" + rid);
                    streamModel.upsertBlock({
                        blockId: "routine_steps_" + rid,
                        blockKind: "routine_steps",
                        title: String(rt.title ?? "Standing routine"),
                        subtitle: String((rt.trigger && rt.trigger.label) || rt.schedule_label || ""),
                        payload: rt
                    }, true);
                }
            }
        } else if (kind === "routine_recording_started") {
            activeRecordingSessionId = String(ev.session_id ?? "");
            actionHint = "Recording steps — show Assistant what to do in the browser.";
        } else if (kind === "routine_recording_state") {
            const recSt = String(ev.state ?? "").trim().toLowerCase();
            if (recSt === "paused")
                actionHint = "Recording paused.";
            else if (recSt === "recording")
                actionHint = "Recording steps…";
        } else if (kind === "routine_event_recorded") {
            const count = Number(ev.recorded_steps ?? 0);
            if (count > 0)
                actionHint = "Recorded " + count + (count === 1 ? " step." : " steps.");
        } else if (kind === "routine_saved" || kind === "routine_recording_saved") {
            activeRecordingSessionId = "";
            actionHint = "Routine saved.";
            commandDispatched("routine_list", {});
        } else if (kind === "routine_recording_cancelled") {
            activeRecordingSessionId = "";
            actionHint = "Step recording cancelled.";
        } else if (kind === "memory" || kind === "memory_list") {
            const list = Array.isArray(ev.items) ? ev.items : (Array.isArray(ev.memory) ? ev.memory : []);
            memoryItems = list.slice();
            memoryError = "";
            memoryLoaded = true;
        } else if (kind === "memory_item") {
            const it = (ev.item && typeof ev.item === "object") ? ev.item : null;
            if (it && it.id) {
                const next = [];
                let replaced = false;
                for (let i = 0; i < memoryItems.length; i++) {
                    if (String(memoryItems[i].id ?? "") === String(it.id)) {
                        next.push(it);
                        replaced = true;
                    } else {
                        next.push(memoryItems[i]);
                    }
                }
                if (!replaced)
                    next.unshift(it);
                memoryItems = next;
                memoryLoaded = true;
                memorySaved(String(it.id));
            }
            if (ev.redacted === true)
                memoryStatusNote = String(ev.message ?? "Saved with sensitive tokens redacted.");
        } else if (kind === "memory_deleted") {
            const did = String(ev.id ?? "").trim();
            if (did.length > 0) {
                memoryItems = memoryItems.filter(m => String(m.id ?? "") !== did);
                if (_pendingDeleteMemoryById[did]) {
                    const pend = Object.assign({}, _pendingDeleteMemoryById);
                    delete pend[did];
                    _pendingDeleteMemoryById = pend;
                }
            }
        } else if (kind === "doctor_pending_confirm" || kind === "doctor_status") {
            lastDoctorTx = ev.tx ?? ev;
        } else if (kind === "error") {
            lastRpcError = String(ev.message ?? ev.code ?? "");
            const opName = String(sourceOp ?? "");
            if (opName === "memory_list") {
                memoryLoaded = true;
                memoryError = _humanizeError(ev.message ?? ev.code ?? "Could not load saved memory.");
            } else if (opName === "memory_set" || ev.secret_blocked === true || String(ev.code ?? "") === "secret_blocked") {
                memoryStatusNote = String(ev.message ?? "Could not save memory note.");
            } else if (opName === "memory_delete") {
                memoryStatusNote = String(ev.message ?? "Could not remove memory note.");
                const failedId = String(ev.id ?? "").trim();
                const pendKeys = failedId.length > 0
                    ? (Object.prototype.hasOwnProperty.call(_pendingDeleteMemoryById || ({}), failedId) ? [failedId] : [])
                    : Object.keys(_pendingDeleteMemoryById || ({}));
                if (pendKeys.length > 0) {
                    const restored = memoryItems.slice();
                    const nextPend = Object.assign({}, _pendingDeleteMemoryById || ({}));
                    for (let i = 0; i < pendKeys.length; i++) {
                        const k = pendKeys[i];
                        const snap = nextPend[k];
                        delete nextPend[k];
                        if (snap && !restored.some(m => String(m.id ?? "") === k))
                            restored.unshift(snap);
                    }
                    memoryItems = restored;
                    _pendingDeleteMemoryById = nextPend;
                    if (deletedMemoryUndo && deletedMemoryUndo.item && pendKeys.indexOf(String(deletedMemoryUndo.item.id ?? "")) >= 0)
                        deletedMemoryUndo = null;
                }
            }
            const nonTurnOp = opName.length > 0 && opName !== "start" && opName !== "send" && opName !== "answer" && opName !== "interrupt";
            const evSid = String(ev.id ?? ev.session_id ?? "");
            const sidMatches = evSid.length === 0 || evSid === activeSessionId;
            const fatal = _isSessionFatalError(lastRpcError, ev);
            const cleanErr = _humanizeError(lastRpcError);
            const leftNote = String(ev.left ?? "").trim();
            const fullHint = leftNote.length > 0 && cleanErr.indexOf(leftNote) < 0 ? (cleanErr + " " + leftNote) : cleanErr;
            if (nonTurnOp) {
                if (opName === "transcript" && evSid.length > 0)
                    delete _transcriptRequestedBySid[evSid];
                if (opName === "web_promote_to_browser" && /^https?:\/\//i.test(_lastPromoteUrl)) {
                    Qt.openUrlExternally(_lastPromoteUrl);
                    return;
                }
                const silentBgPoll = opName === "task_sm_list" || opName === "task_list" || opName === "routine_list" || opName === "connector_list"
                    || opName === "app_list" || opName === "worker_list" || opName === "queue_list" || opName === "transcript" || opName === "memory_list"
                    || opName === "lens_query" || opName === "lens_status" || opName === "vault_list_meta" || opName === "calendar_list"
                    || opName === "panel_view_get" || opName === "peek_status" || opName === "doctor_status" || opName === "doctor_list"
                    || opName === "meeting_status" || opName === "connector_auth_status" || opName === "disk_gc_status"
                    || opName === "capabilities_list" || opName === "phone_status"
                    || opName === "limits" || opName === "now"
                    || opName === "provider_list" || opName === "manifest_list" || opName === "dir_list"
                    || (opName === "a2ui_action" && /no such a2ui artifact/i.test(lastRpcError));
                if (!silentBgPoll && fullHint.length > 0)
                    actionHint = fullHint;
            } else if (sidMatches) {
                const wasRunning = taskRunning;
                if (wasRunning || fatal) {
                    taskRunning = false;
                    streamingText = "";
                    streamingThinking = "";
                    _streamBlockId = "";
                    _stoppingSid = "";
                    if (fatal) {
                        activeSessionId = "";
                        pendingAsks = [];
                    }
                    if (wasRunning) {
                        activeTaskState = "failed";
                        activeTaskReason = cleanErr;
                        _upsertAssistantProse("err_" + (++_turnSeq), cleanErr, "error");
                    }
                }
                if ((opName === "start" || opName === "send") && _lastDraftBeforeSend) {
                    const restore = _lastDraftBeforeSend;
                    _lastDraftBeforeSend = null;
                    draftRestoreRequested(String(restore.text ?? ""), Array.isArray(restore.attachments) ? restore.attachments : []);
                }
                if (fullHint.length > 0)
                    actionHint = fullHint;
            }
        }
    }
}
