import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.modules.stratum as S

// Top-level Tasks place: calm Matte Stratum Plane 0 layout separating
// Needs you (top), Active now (running), standing/taught Routines, and Recent history,
// with SearchInput, inline in-row F2 rename, and 6-second undo delete toast.
Item {
    id: root

    property var store: null
    property bool compactColumns: false
    property bool showAllHistory: false
    property string searchQuery: ""
    property string renamingTaskId: ""
    property string renameDraft: ""
    property int runningCount: 0
    property int needsYouCount: 0
    property var _pausedRoutineOverrides: ({})
    readonly property var pendingDeleteEntry: (root.store && "pendingDeleteEntry" in root.store)
        ? root.store.pendingDeleteEntry
        : null

    readonly property int tasksCount: (root.store && root.store.tasks) ? root.store.tasks.count : 0
    readonly property int routinesCount: (root.store && root.store.routines) ? root.store.routines.count : 0
    readonly property int needsSectionCount: needsYouTasksModel.count
    readonly property int runningSectionCount: runningTasksModel.count
    readonly property int activeCount: needsYouTasksModel.count + runningTasksModel.count
    readonly property int filteredRoutinesCount: filteredRoutinesModel.count
    readonly property int pastTotalCount: pastTasksModel.count
    readonly property int visiblePastCount: visiblePastModel.count
    readonly property bool hasSearchQuery: root.searchQuery.trim().length > 0
    readonly property int hPad: compactColumns ? 18 : 28

    implicitWidth: parent ? parent.width : 720
    implicitHeight: parent ? parent.height : 600

    function focusSearch() {
        if (taskSearchInput && taskSearchInput.visible && typeof taskSearchInput.focusField === "function")
            taskSearchInput.focusField();
        else if (teachTaskBtn && teachTaskBtn.visible)
            teachTaskBtn.forceActiveFocus();
    }

    ListModel { id: needsYouTasksModel }
    ListModel { id: runningTasksModel }
    ListModel { id: filteredRoutinesModel }
    ListModel { id: pastTasksModel }
    ListModel { id: visiblePastModel }

    Timer {
        id: remoteSearchTimer
        interval: 260
        repeat: false
        onTriggered: {
            const q = root.searchQuery.trim();
            if (q.length >= 2 && root.store && typeof root.store.commandDispatched === "function")
                root.store.commandDispatched("task_sm_search", { query: q, limit: 30 });
        }
    }

    function _isRunningState(st) {
        const s = String(st ?? "").trim().toLowerCase();
        return s === "running" || s === "working" || s === "active";
    }

    function _isInterruptedState(st) {
        const s = String(st ?? "").trim().toLowerCase();
        return s === "failed" || s === "interrupted";
    }

    function _isNeedsYouState(st) {
        const s = String(st ?? "").trim().toLowerCase();
        return s === "needs_you" || s === "waiting" || s === "waiting_user" || s === "waiting_input"
            || s === "paused_drift" || s === "failed" || s === "interrupted";
    }

    function _isActiveState(st) {
        return _isRunningState(st) || _isNeedsYouState(st);
    }

    function _isRemoteSearchMatch(taskId) {
        const tid = String(taskId ?? "").trim();
        if (tid.length === 0 || !root.store || !("searchMatchedTaskIds" in root.store))
            return false;
        const matched = root.store.searchMatchedTaskIds;
        if (Array.isArray(matched))
            return matched.indexOf(tid) >= 0;
        if (matched && typeof matched === "object")
            return Boolean(matched[tid]);
        return false;
    }

    function _syncVisiblePast() {
        const limit = root.showAllHistory ? pastTasksModel.count : Math.min(6, pastTasksModel.count);
        for (let i = 0; i < limit; i++) {
            const src = pastTasksModel.get(i);
            const entry = {
                entityId: src.entityId,
                taskId: src.taskId,
                icon: src.icon,
                title: src.title,
                beside: src.beside,
                trailingText: src.trailingText,
                riskTone: src.riskTone,
                undoable: src.undoable,
                undoTurnId: src.undoTurnId,
                state: src.state
            };
            if (i < visiblePastModel.count) {
                const cur = visiblePastModel.get(i);
                for (const k in entry) {
                    if (cur[k] !== entry[k])
                        visiblePastModel.setProperty(i, k, entry[k]);
                }
            } else {
                visiblePastModel.append(entry);
            }
        }
        while (visiblePastModel.count > limit)
            visiblePastModel.remove(visiblePastModel.count - 1, 1);
    }

    function _matchesSearch(title, beside, taskId) {
        const q = root.searchQuery.trim().toLowerCase();
        if (q.length === 0)
            return true;
        if (String(title ?? "").toLowerCase().indexOf(q) >= 0
                || String(beside ?? "").toLowerCase().indexOf(q) >= 0)
            return true;
        return root._isRemoteSearchMatch(taskId);
    }

    function _rebuildRoutineBucket() {
        filteredRoutinesModel.clear();
        if (!root.store || !root.store.routines)
            return;
        const hiddenRoutineId = (root.pendingDeleteEntry && root.pendingDeleteEntry.kind === "routine" && root.pendingDeleteEntry.id)
            ? String(root.pendingDeleteEntry.id)
            : "";
        const src = root.store.routines;
        for (let i = 0; i < src.count; i++) {
            const r = src.get(i);
            if (!r) continue;
            const rid = String(r.routineId ?? r.id ?? r.entityId ?? "");
            if (hiddenRoutineId.length > 0 && rid === hiddenRoutineId)
                continue;
            const title = String(r.title ?? "");
            const beside = String(r.beside ?? r.scheduleLabel ?? r.subtitle ?? "");
            if (!root._matchesSearch(title, beside, rid))
                continue;
            const serverPaused = Boolean(r.paused ?? (String(r.state ?? "") === "paused"));
            const isPaused = Object.prototype.hasOwnProperty.call(root._pausedRoutineOverrides, rid)
                ? Boolean(root._pausedRoutineOverrides[rid])
                : serverPaused;
            filteredRoutinesModel.append({
                routineId: rid,
                icon: String(r.icon ?? "schedule"),
                title: title,
                beside: beside,
                trailingText: isPaused ? "Paused" : String(r.trailingText ?? r.trailing ?? "Active"),
                isPaused: isPaused,
                riskTone: Boolean(r.riskTone ?? (String(r.state ?? "") === "paused_drift")),
                undoable: Boolean(r.undoable ?? false),
                undoLabel: String(r.undoLabel ?? "Put back"),
                undoTurnId: String(r.undoTurnId ?? r.routineId ?? r.id ?? "")
            });
        }
    }

    function _rebuildTaskBuckets() {
        needsYouTasksModel.clear();
        runningTasksModel.clear();
        pastTasksModel.clear();
        let nextRunning = 0;
        let nextNeeds = 0;
        const hiddenDeleteId = (root.pendingDeleteEntry
                && (root.pendingDeleteEntry.kind === "task" || root.pendingDeleteEntry.kind === "dismiss_interrupted")
                && root.pendingDeleteEntry.id)
            ? String(root.pendingDeleteEntry.id)
            : "";
        const hiddenClearedIds = (root.pendingDeleteEntry && root.pendingDeleteEntry.kind === "clear_interrupted" && Array.isArray(root.pendingDeleteEntry.ids))
            ? root.pendingDeleteEntry.ids
            : [];
        if (root.store && root.store.tasks) {
            const src = root.store.tasks;
            for (let i = 0; i < src.count; i++) {
                const r = src.get(i);
                if (!r)
                    continue;
                const tid = String(r.taskId ?? r.entityId ?? "");
                if (hiddenDeleteId.length > 0 && tid === hiddenDeleteId)
                    continue;
                if (hiddenClearedIds.length > 0 && hiddenClearedIds.indexOf(tid) >= 0)
                    continue;
                const title = String(r.title ?? "Task");
                const beside = String(r.beside ?? "");
                if (!root._matchesSearch(title, beside, tid))
                    continue;
                const st = String(r.state ?? "").trim().toLowerCase();
                const entry = {
                    entityId: String(r.entityId ?? r.taskId ?? ("t_" + i)),
                    taskId: tid,
                    icon: String(r.icon ?? (root._isNeedsYouState(st) ? "notifications" : "task_alt")),
                    title: title,
                    beside: beside,
                    trailingText: String(r.trailingText || (root._isNeedsYouState(st) ? "Needs you" : (root._isRunningState(st) ? "Running" : ""))),
                    riskTone: Boolean(r.riskTone ?? false),
                    undoable: Boolean(r.undoable ?? false),
                    undoTurnId: String(r.undoTurnId ?? r.taskId ?? ""),
                    state: st
                };
                if (_isNeedsYouState(st)) {
                    needsYouTasksModel.append(entry);
                    nextNeeds++;
                } else if (_isRunningState(st)) {
                    runningTasksModel.append(entry);
                    nextRunning++;
                } else {
                    pastTasksModel.append(entry);
                }
            }
        }
        root.runningCount = nextRunning;
        root.needsYouCount = nextNeeds;
        _syncVisiblePast();
        _rebuildRoutineBucket();
    }

    Component.onCompleted: _rebuildTaskBuckets()
    onStoreChanged: _rebuildTaskBuckets()
    onPendingDeleteEntryChanged: _rebuildTaskBuckets()
    onShowAllHistoryChanged: _syncVisiblePast()
    onSearchQueryChanged: {
        _rebuildTaskBuckets();
        if (root.searchQuery.trim().length >= 2)
            remoteSearchTimer.restart();
        else
            remoteSearchTimer.stop();
    }

    Connections {
        target: root.store
        ignoreUnknownSignals: true
        function onSearchMatchedTaskIdsChanged() { root._rebuildTaskBuckets(); }
        function onPendingDeleteEntryChanged() { root._rebuildTaskBuckets(); }
        function onRoutineToggleFailed(routineId) {
            const rid = String(routineId ?? "").trim();
            if (rid.length > 0 && Object.prototype.hasOwnProperty.call(root._pausedRoutineOverrides, rid)) {
                const nextMap = Object.assign({}, root._pausedRoutineOverrides);
                delete nextMap[rid];
                root._pausedRoutineOverrides = nextMap;
                root._rebuildRoutineBucket();
            }
        }
    }

    Connections {
        target: (root.store && root.store.tasks) ? root.store.tasks : null
        function onCountChanged() { root._rebuildTaskBuckets(); }
        function onDataChanged() { root._rebuildTaskBuckets(); }
        function onModelReset() { root._rebuildTaskBuckets(); }
        function onRowsInserted() { root._rebuildTaskBuckets(); }
        function onRowsRemoved() { root._rebuildTaskBuckets(); }
    }

    Connections {
        target: (root.store && root.store.routines) ? root.store.routines : null
        function onCountChanged() { root._rebuildRoutineBucket(); }
        function onDataChanged() { root._rebuildRoutineBucket(); }
        function onModelReset() { root._rebuildRoutineBucket(); }
        function onRowsInserted() { root._rebuildRoutineBucket(); }
        function onRowsRemoved() { root._rebuildRoutineBucket(); }
    }

    function openItem(taskId, title) {
        if (root.store && typeof root.store.openTask === "function" && taskId.length > 0) {
            root.store.openTask(taskId, title);
        }
    }

    function openRoutineItem(routineId, title) {
        if (root.store && typeof root.store.openRoutine === "function" && routineId.length > 0) {
            root.store.openRoutine(routineId, title);
        } else {
            openItem(routineId, title);
        }
    }

    function beginRename(taskId, currentTitle) {
        root.renamingTaskId = String(taskId ?? "");
        root.renameDraft = String(currentTitle ?? "");
    }

    function commitRename() {
        const tid = root.renamingTaskId;
        const clean = root.renameDraft.trim();
        root.renamingTaskId = "";
        root.renameDraft = "";
        if (tid.length > 0 && clean.length > 0 && root.store && typeof root.store.renameTask === "function")
            root.store.renameTask(tid, clean);
    }

    function cancelRename() {
        root.renamingTaskId = "";
        root.renameDraft = "";
    }

    function deleteItem(taskId, taskTitle) {
        const tid = String(taskId ?? "").trim();
        if (tid.length === 0 || !root.store)
            return;
        if (root.renamingTaskId === tid)
            root.cancelRename();
        if (typeof root.store.stageTaskDelete === "function")
            root.store.stageTaskDelete(tid, String(taskTitle ?? "Task").trim() || "Task");
        else if (typeof root.store.deleteTask === "function")
            root.store.deleteTask(tid);
        root._rebuildTaskBuckets();
    }

    function undoPendingDelete() {
        if (root.store && typeof root.store.undoPendingDelete === "function")
            root.store.undoPendingDelete();
        root._rebuildTaskBuckets();
    }

    function commitPendingDelete() {
        if (root.store && typeof root.store.commitPendingDelete === "function")
            root.store.commitPendingDelete();
        root._rebuildTaskBuckets();
    }

    function toggleRoutinePaused(routineId, currentlyPaused) {
        const rid = String(routineId ?? "").trim();
        if (rid.length === 0)
            return;
        const nextPaused = !Boolean(currentlyPaused);
        const nextMap = Object.assign({}, root._pausedRoutineOverrides);
        nextMap[rid] = nextPaused;
        root._pausedRoutineOverrides = nextMap;
        root._rebuildRoutineBucket();
        if (!root.store)
            return;
        if (nextPaused) {
            if (typeof root.store.pauseRoutine === "function")
                root.store.pauseRoutine(rid);
            else if (typeof root.store.commandDispatched === "function")
                root.store.commandDispatched("routine_pause", { routine_id: rid });
        } else {
            if (typeof root.store.resumeRoutine === "function")
                root.store.resumeRoutine(rid);
            else if (typeof root.store.commandDispatched === "function")
                root.store.commandDispatched("routine_resume", { routine_id: rid });
        }
    }

    function deleteRoutineItem(routineId, routineTitle) {
        const rid = String(routineId ?? "").trim();
        if (rid.length === 0 || !root.store)
            return;
        if (typeof root.store.stageRoutineDelete === "function")
            root.store.stageRoutineDelete(rid, String(routineTitle ?? "Routine").trim() || "Routine");
        else if (typeof root.store.deleteRoutine === "function")
            root.store.deleteRoutine(rid);
        else if (typeof root.store.commandDispatched === "function")
            root.store.commandDispatched("routine_delete", { routine_id: rid });
        root._rebuildRoutineBucket();
    }

    function undoItem(taskId, turnId) {
        if (!root.store)
            return;
        if (typeof root.store.undoTaskById === "function" && String(taskId ?? "").length > 0) {
            root.store.undoTaskById(String(taskId), String(turnId ?? ""));
            return;
        }
        if (typeof root.store.undoTurn === "function" && String(turnId ?? "").length > 0)
            root.store.undoTurn(String(turnId));
    }

    function stopTask(taskId) {
        const tid = String(taskId ?? "").trim();
        if (!root.store || tid.length === 0)
            return;
        if (tid === String(root.store.activeTaskId ?? "") && typeof root.store.stopActiveTask === "function") {
            root.store.stopActiveTask();
            return;
        }
        if (typeof root.store.commandDispatched === "function") {
            const meta = (root.store._taskMetaById && root.store._taskMetaById[tid]) ? root.store._taskMetaById[tid] : null;
            const sid = meta && meta.session_id ? String(meta.session_id) : "";
            const req = { task_id: tid };
            if (sid.length > 0)
                req.id = sid;
            root.store.commandDispatched("interrupt", req);
        }
    }

    function summaryLine() {
        const parts = [];
        if (root.needsYouCount > 0)
            parts.push(root.needsYouCount === 1 ? "1 needs you" : (root.needsYouCount + " need you"));
        if (root.runningCount > 0)
            parts.push(root.runningCount === 1 ? "1 running" : (root.runningCount + " running"));
        if (root.routinesCount > 0)
            parts.push(root.routinesCount === 1 ? "1 standing routine" : (root.routinesCount + " standing routines"));
        if (root.pastTotalCount > 0)
            parts.push(root.pastTotalCount === 1 ? "1 recent task" : (root.pastTotalCount + " recent tasks"));
        return parts.join(" · ");
    }

    Component {
        id: taskRowDelegateComp

        Item {
            id: tDel

            readonly property string tid: String(model.taskId ?? model.entityId ?? "")
            readonly property string rowIcon: String(model.icon ?? "task_alt")
            readonly property string rowTitle: String(model.title ?? "")
            readonly property string rowBeside: String(model.beside ?? "")
            readonly property string rowTrailing: String(model.trailingText ?? "")
            readonly property bool rowRisk: Boolean(model.riskTone ?? false)
            readonly property bool canUndo: Boolean(model.undoable ?? false)
            readonly property string undoId: String(model.undoTurnId ?? tid)
            readonly property string rowState: String(model.state ?? "").trim().toLowerCase()
            readonly property bool isRunning: root._isRunningState(rowState)
            readonly property bool isInterrupted: root._isInterruptedState(rowState)
            readonly property bool isRenaming: root.renamingTaskId.length > 0 && root.renamingTaskId === tid

            width: ListView.view ? ListView.view.width : contentCol.width
            implicitHeight: tRow.implicitHeight
            height: implicitHeight

            S.TEntityRow {
                id: tRow
                visible: !tDel.isRenaming
                anchors.left: parent.left
                anchors.right: parent.right
                entityId: tDel.tid
                icon: tDel.rowIcon
                title: tDel.rowTitle
                beside: tDel.rowBeside
                trailingText: (tDel.canUndo || tDel.isRunning || tDel.isInterrupted) ? "" : tDel.rowTrailing
                riskTone: tDel.rowRisk
                compactColumns: root.compactColumns
                revealActionsOnHover: !tDel.canUndo && !tDel.isRunning && !tDel.isInterrupted
                onActivated: root.openItem(tDel.tid, tDel.rowTitle)

                Keys.onPressed: event => {
                    if (event.key === Qt.Key_F2) {
                        root.beginRename(tDel.tid, tDel.rowTitle);
                        event.accepted = true;
                    }
                }

                S.TButton {
                    visible: tDel.isRunning
                    variant: "subtle"
                    compact: true
                    icon: "stop"
                    text: "Stop"
                    tooltip: "Stop this task"
                    onClicked: root.stopTask(tDel.tid)
                }

                S.TButton {
                    visible: tDel.isInterrupted
                    variant: "elevated"
                    compact: true
                    text: "Retry"
                    onClicked: {
                        if (root.store && typeof root.store.retryInterruptedTask === "function")
                            root.store.retryInterruptedTask(tDel.tid, tDel.rowTitle);
                        else
                            root.openItem(tDel.tid, tDel.rowTitle);
                    }
                }

                S.TButton {
                    visible: tDel.isInterrupted
                    variant: "word"
                    compact: true
                    text: "Dismiss"
                    onClicked: {
                        if (root.store && typeof root.store.dismissInterruptedTask === "function")
                            root.store.dismissInterruptedTask(tDel.tid, tDel.rowTitle);
                    }
                }

                S.TButton {
                    visible: tDel.canUndo
                    variant: "elevated"
                    compact: true
                    text: "Undo"
                    onClicked: root.undoItem(tDel.tid, tDel.undoId)
                }

                S.TButton {
                    variant: "word"
                    compact: true
                    icon: "edit"
                    tooltip: "Rename task (F2)"
                    onClicked: root.beginRename(tDel.tid, tDel.rowTitle)
                }

                S.TButton {
                    variant: "word"
                    compact: true
                    icon: "delete_outline"
                    tooltip: "Delete task"
                    onClicked: root.deleteItem(tDel.tid, tDel.rowTitle)
                }
            }

            // In-row inline rename surface (zero layout jump)
            Item {
                id: inlineEditWrap
                visible: tDel.isRenaming
                anchors.fill: parent

                Rectangle {
                    anchors.fill: parent
                    radius: S.DS.rThumb
                    color: inlineRenameInput.activeFocus ? S.DS.washSubtle : S.DS.washTray
                }

                S.TFocusRing {
                    shown: inlineRenameInput.activeFocus
                    corner: S.DS.rThumb
                    outset: 0
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 8
                    spacing: 8

                    S.TGlyph {
                        text: tDel.rowIcon
                        size: 18
                        ink: "accent"
                    }

                    TextInput {
                        id: inlineRenameInput
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        renderType: Text.NativeRendering
                        text: tDel.isRenaming ? root.renameDraft : ""
                        onTextEdited: root.renameDraft = text
                        color: S.DS.inkMain
                        selectionColor: Qt.alpha(S.DS.accent, 0.28)
                        selectedTextColor: S.DS.inkMain
                        font.family: S.DS.fontMain
                        font.pixelSize: Math.max(13, Math.round(14 * S.DS.fontScale))
                        font.hintingPreference: Font.PreferNoHinting
                        selectByMouse: true
                        clip: true
                        activeFocusOnTab: (tDel.isRenaming && visible) || activeFocus
                        Keys.onReturnPressed: event => { root.commitRename(); event.accepted = true; }
                        Keys.onEnterPressed: event => { root.commitRename(); event.accepted = true; }
                        Keys.onEscapePressed: event => { root.cancelRename(); event.accepted = true; }

                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.NoButton
                            hoverEnabled: true
                            cursorShape: Qt.IBeamCursor
                        }
                    }

                    S.TButton {
                        variant: "primary"
                        compact: true
                        text: "Save"
                        onClicked: root.commitRename()
                    }

                    S.TButton {
                        variant: "word"
                        compact: true
                        text: "Cancel"
                        onClicked: root.cancelRename()
                    }
                }

                onVisibleChanged: {
                    if (visible) {
                        inlineRenameInput.text = root.renameDraft;
                        Qt.callLater(() => {
                            if (tDel.isRenaming) {
                                inlineRenameInput.forceActiveFocus();
                                inlineRenameInput.selectAll();
                            }
                        });
                    }
                }
            }
        }
    }

    Flickable {
        id: tasksFlick
        anchors.fill: parent
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        contentWidth: width
        contentHeight: contentCol.implicitHeight + (root.pendingDeleteEntry !== null ? 92 : 52)
        ScrollBar.vertical: StyledScrollBar {}

        ColumnLayout {
            id: contentCol
            width: Math.min(780, Math.max(240, tasksFlick.width - 8))
            x: Math.max(4, Math.round((tasksFlick.width - width) * 0.5))
            y: root.compactColumns ? 16 : 24
            spacing: 24

            // Real-time task & routine search + calm single-line summary + Teach a task CTA
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 12
                Layout.rightMargin: 12
                spacing: 10

                S.TText {
                    Layout.fillWidth: true
                    text: root.hasSearchQuery
                        ? ((root.activeCount + root.filteredRoutinesCount + root.pastTotalCount) + " matching")
                        : (root.summaryLine() || "Tasks and routines")
                    role: "meta"
                    size: 13
                    wght: 430
                    ink: "meta"
                    tabular: true
                    elide: Text.ElideRight
                }

                S.TButton {
                    id: teachTaskBtn
                    variant: "subtle"
                    compact: true
                    icon: "add"
                    text: "Teach a task"
                    tooltip: "Describe a recurring routine or schedule"
                    onClicked: {
                        if (root.store && typeof root.store.startTeachTask === "function")
                            root.store.startTeachTask("schedule");
                    }
                }

                S.SearchInput {
                    id: taskSearchInput
                    Layout.preferredWidth: root.compactColumns ? 156 : 210
                    placeholder: "Search tasks…"
                    text: root.searchQuery
                    onEdited: value => root.searchQuery = value
                    onCleared: root.searchQuery = ""
                }
            }

            S.TEmptyState {
                visible: root.hasSearchQuery && root.activeCount === 0 && root.filteredRoutinesCount === 0 && root.pastTotalCount === 0
                Layout.fillWidth: true
                Layout.topMargin: 24
                icon: "search_off"
                title: "No matching tasks"
                message: "Try a different keyword or clear the search."
            }

            // Section 1: Needs you (dedicated top section so waiting_input is never buried)
            ColumnLayout {
                visible: root.needsSectionCount > 0
                Layout.fillWidth: true
                spacing: 4

                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    spacing: 12

                    S.TText {
                        Layout.fillWidth: true
                        text: "Needs you"
                        role: "meta"
                        size: 13
                        wght: 560
                        ink: "meta"
                    }

                    S.TText {
                        text: root.needsSectionCount === 1 ? "1 waiting" : (root.needsSectionCount + " waiting")
                        role: "meta"
                        size: 13
                        wght: 460
                        ink: "attention"
                        tabular: true
                    }
                }

                ListView {
                    id: needsTaskList
                    Layout.fillWidth: true
                    Layout.preferredHeight: contentHeight
                    implicitHeight: contentHeight
                    interactive: false
                    reuseItems: false
                    cacheBuffer: 240
                    boundsBehavior: Flickable.StopAtBounds
                    spacing: 2
                    model: needsYouTasksModel
                    delegate: taskRowDelegateComp
                }
            }

            // Section 2: Active now (running tasks)
            ColumnLayout {
                visible: root.runningSectionCount > 0
                Layout.fillWidth: true
                spacing: 4

                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    spacing: 12

                    S.TText {
                        Layout.fillWidth: true
                        text: "Active now"
                        role: "meta"
                        size: 13
                        wght: 560
                        ink: "meta"
                    }

                    S.TText {
                        text: root.runningSectionCount === 1 ? "1 running" : (root.runningSectionCount + " running")
                        role: "meta"
                        size: 13
                        wght: 460
                        ink: "meta"
                        tabular: true
                    }
                }

                ListView {
                    id: activeTaskList
                    Layout.fillWidth: true
                    Layout.preferredHeight: contentHeight
                    implicitHeight: contentHeight
                    interactive: false
                    reuseItems: false
                    cacheBuffer: 240
                    boundsBehavior: Flickable.StopAtBounds
                    spacing: 2
                    model: runningTasksModel
                    delegate: taskRowDelegateComp
                }
            }

            // Section 3: Standing & taught Routines (with Pause/Resume + Delete controls)
            ColumnLayout {
                visible: root.filteredRoutinesCount > 0
                Layout.fillWidth: true
                spacing: 4

                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    spacing: 12

                    S.TText {
                        Layout.fillWidth: true
                        text: "Routines"
                        role: "meta"
                        size: 13
                        wght: 560
                        ink: "meta"
                    }

                    S.TButton {
                        variant: "word"
                        compact: true
                        icon: "radio_button_checked"
                        text: "Record in browser"
                        tooltip: "Show Assistant steps in the browser"
                        onClicked: {
                            if (root.store && typeof root.store.startTeachTask === "function")
                                root.store.startTeachTask("browser");
                        }
                    }
                }

                ListView {
                    id: routineList
                    Layout.fillWidth: true
                    Layout.preferredHeight: contentHeight
                    implicitHeight: contentHeight
                    interactive: false
                    reuseItems: true
                    cacheBuffer: 240
                    boundsBehavior: Flickable.StopAtBounds
                    spacing: 2
                    model: filteredRoutinesModel

                    delegate: Item {
                        id: rtDel

                        readonly property string rid: String(model.routineId ?? "")
                        readonly property string rowIcon: String(model.icon ?? "schedule")
                        readonly property string rowTitle: String(model.title ?? "")
                        readonly property string rowBeside: String(model.beside ?? "")
                        readonly property string rowTrailing: String(model.trailingText ?? "Active")
                        readonly property bool isPaused: Boolean(model.isPaused ?? false)
                        readonly property bool rowRisk: Boolean(model.riskTone ?? false)
                        readonly property bool canUndo: Boolean(model.undoable ?? false)
                        readonly property string undoLabel: String(model.undoLabel ?? "Put back")
                        readonly property string undoId: String(model.undoTurnId ?? rid)

                        width: ListView.view ? ListView.view.width : contentCol.width
                        implicitHeight: rtRow.implicitHeight
                        height: implicitHeight

                        S.TEntityRow {
                            id: rtRow
                            anchors.left: parent.left
                            anchors.right: parent.right
                            entityId: rtDel.rid
                            icon: rtDel.rowIcon
                            title: rtDel.rowTitle
                            beside: rtDel.rowBeside
                            trailingText: rtDel.canUndo ? "" : rtDel.rowTrailing
                            riskTone: rtDel.rowRisk
                            compactColumns: root.compactColumns
                            revealActionsOnHover: !rtDel.canUndo
                            onActivated: root.openRoutineItem(rtDel.rid, rtDel.rowTitle)

                            S.TButton {
                                visible: rtDel.canUndo
                                variant: "elevated"
                                compact: true
                                text: rtDel.undoLabel
                                onClicked: root.undoItem(rtDel.rid, rtDel.undoId)
                            }

                            S.TButton {
                                visible: !rtDel.canUndo
                                variant: "word"
                                compact: true
                                icon: rtDel.isPaused ? "play_arrow" : "pause"
                                tooltip: rtDel.isPaused ? "Resume routine" : "Pause routine"
                                onClicked: root.toggleRoutinePaused(rtDel.rid, rtDel.isPaused)
                            }

                            S.THoldAction {
                                visible: !rtDel.canUndo
                                compact: true
                                text: "Delete"
                                tooltip: "Hold to delete routine"
                                onConfirmed: root.deleteRoutineItem(rtDel.rid, rtDel.rowTitle)
                            }
                        }
                    }
                }
            }

            // Section 4: Recent completed / past tasks (capped at 6 with quiet Show all toggle)
            ColumnLayout {
                visible: root.pastTotalCount > 0
                Layout.fillWidth: true
                spacing: 4

                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    spacing: 12

                    S.TText {
                        Layout.fillWidth: true
                        text: "Recent"
                        role: "meta"
                        size: 13
                        wght: 560
                        ink: "meta"
                    }
                }

                ListView {
                    id: pastTaskList
                    Layout.fillWidth: true
                    Layout.preferredHeight: contentHeight
                    implicitHeight: contentHeight
                    interactive: false
                    reuseItems: true
                    cacheBuffer: 280
                    boundsBehavior: Flickable.StopAtBounds
                    spacing: 2
                    model: visiblePastModel
                    delegate: taskRowDelegateComp
                }

                S.TButton {
                    visible: root.pastTotalCount > 6
                    Layout.leftMargin: 12
                    Layout.topMargin: 4
                    variant: "word"
                    compact: true
                    text: root.showAllHistory ? "Show fewer" : ("Show all " + root.pastTotalCount + " recent tasks")
                    onClicked: root.showAllHistory = !root.showAllHistory
                }
            }
        }
    }

    // Zero-VRAM top & bottom 20px scroll-edge gradient strips (solid mode only — never paint opaque bands over translucent glass)
    Rectangle {
        visible: S.DS.glassMode === "solid" && tasksFlick.visible && tasksFlick.contentY > 2
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 20
        z: 4
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.alpha(S.DS.baseWarm, 0.96) }
            GradientStop { position: 1.0; color: "transparent" }
        }
    }

    Rectangle {
        visible: S.DS.glassMode === "solid" && tasksFlick.visible && (tasksFlick.contentHeight - tasksFlick.contentY - tasksFlick.height) > 2
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: 20
        z: 4
        gradient: Gradient {
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 1.0; color: Qt.alpha(S.DS.baseWarm, 0.96) }
        }
    }

    // Store-owned floating 6-second Undo banner after task or routine delete (survives view switches)
    Item {
        id: deleteUndoToast
        visible: root.pendingDeleteEntry !== null
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 12
        width: Math.min(520, Math.max(260, root.width - 32))
        height: Math.max(42, deleteToastRow.implicitHeight + 14)
        z: 20

        S.MaterialSurface {
            anchors.fill: parent
            radius: S.DS.rThumb
            role: 3
            fillColor: S.DS.bgElevated
            edgeColor: "transparent"
            shadowStrength: 0.60
        }

        RowLayout {
            id: deleteToastRow
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 8
            spacing: 8

            S.TGlyph {
                text: "delete_outline"
                size: 16
                ink: "meta"
            }

            S.TText {
                Layout.fillWidth: true
                text: {
                    const pd = root.pendingDeleteEntry;
                    if (!pd) return "";
                    const k = String(pd.kind ?? "");
                    if (k === "dismiss_interrupted" || k === "clear_interrupted")
                        return "Dismissed “" + pd.title + "”";
                    return "Deleted “" + pd.title + "”";
                }
                role: "row"
                size: 13
                wght: 460
                ink: "main"
                elide: Text.ElideRight
            }

            S.TButton {
                variant: "elevated"
                compact: true
                text: "Undo"
                onClicked: root.undoPendingDelete()
            }

            S.TButton {
                variant: "word"
                compact: true
                icon: "close"
                tooltip: "Dismiss"
                onClicked: root.commitPendingDelete()
            }
        }
    }

    S.TEmptyState {
        visible: root.tasksCount === 0 && root.routinesCount === 0 && root.pendingDeleteEntry === null
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -16
        width: Math.min(440, Math.max(220, root.width - 32))
        icon: "checklist"
        title: "No active tasks"
        message: "Ask for help below to start a task or teach a recurring routine."
    }
}
