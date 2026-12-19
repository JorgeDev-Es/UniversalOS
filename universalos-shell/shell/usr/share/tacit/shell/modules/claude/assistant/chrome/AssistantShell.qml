import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions
import qs.modules.stratum as S
import "../state"
import "../views" as AssistantViews
import "../blocks" as AssistantBlocks
import "../a2ui" as AssistantA2UI
import "../stage" as AssistantStage
import "../.." as ClaudeRoot

// Matte Stratum Assistant shell with responsive breakpoints (1440 / 1366 / 680 half-tile),
// lazy view loading, single transparent composer, and docked/overlay Stage.
Item {
    id: shell

    property AssistantStore store: AssistantStore {}
    property string mode: "assistant"
    property bool embeddedInHost: false
    property bool ownsGlobalNewShortcut: true
    property int railTopClearance: S.DS.cornerTopInset
    property bool railCollapsedManual: false
    property bool railHalfTilePeek: false
    property bool useExternalRailState: false
    property string externalRailPref: "auto"
    property real externalInspectorWidth: 0
    property bool externalOverlayOpen: false
    property bool projectsHasWaiting: false
    readonly property int railExpandedW: 260
    readonly property real effectiveRailWidth: matWin.railWidth
    readonly property real effectiveInspectorWidth: matWin.inspectorWidth
    property bool stageExpanded: false

    function openComposerMenu(kind) {
        if (composer && typeof composer.openMenu === "function")
            composer.openMenu(kind);
    }
    property int userWorkspaceWidth: 0
    property int userInspectorWidth: 0
    property string busyUndoRunId: ""
    property string busyUndoMessage: ""
    property double _lastPointerMs: 0
    property bool _focusObserverReady: false
    property string _lastDraftKey: "__new__"

    readonly property bool _stageHasUnsaved: Boolean(
        dockedStage.open
        && dockedStage.payloadItem
        && (dockedStage.payloadItem.hasUnsavedChanges === true || dockedStage.payloadItem.docDirty === true)
    )
    readonly property bool _composerHasDraft: Boolean(
        composer && (composer.hasDraft === true || String(composer.text ?? "").trim().length > 0)
    )
    readonly property bool hasUnsavedChanges: shell._stageHasUnsaved || shell._composerHasDraft
    readonly property string unsavedSummary: {
        if (shell._stageHasUnsaved && shell._composerHasDraft)
            return "You have unsaved document changes and an unsent draft.";
        if (shell._stageHasUnsaved)
            return "You have unsaved document changes.";
        if (shell._composerHasDraft)
            return "You have an unsent message draft.";
        return "";
    }

    function flushPendingSaves() {
        let flushed = false;
        if (dockedStage.open && dockedStage.payloadItem) {
            if (typeof dockedStage.payloadItem.saveNow === "function")
                flushed = Boolean(dockedStage.payloadItem.saveNow()) || flushed;
            else if (typeof dockedStage.payloadItem.flushPendingSave === "function") {
                dockedStage.payloadItem.flushPendingSave();
                flushed = true;
            }
        }
        return flushed;
    }

    function _focusInBrowser() {
        const w = shell.Window.window;
        const cur = w ? w.activeFocusItem : null;
        if (!cur || !dockedStage.open || !dockedStage.payloadItem)
            return false;
        const k = shell.currentStage ? String(shell.currentStage.kind || "") : "";
        if (k !== "browser" && k !== "web")
            return false;
        let p = cur;
        while (p) {
            if (p === dockedStage.payloadItem)
                return true;
            p = p.parent;
        }
        return false;
    }

    function _focusInDocEditor() {
        const w = shell.Window.window;
        const cur = w ? w.activeFocusItem : null;
        if (!cur || !dockedStage.open || !dockedStage.payloadItem)
            return false;
        const k = shell.currentStage ? String(shell.currentStage.kind || "") : "";
        if (k !== "rich_doc" && k !== "doc_editor")
            return false;
        let p = cur;
        while (p) {
            if (p === dockedStage.payloadItem)
                return true;
            p = p.parent;
        }
        return false;
    }

    function _focusInEditableOrBrowser() {
        const w = shell.Window.window;
        const cur = w ? w.activeFocusItem : null;
        if (!cur)
            return false;
        if (cur instanceof TextInput || cur instanceof TextEdit)
            return true;
        return shell._focusInBrowser();
    }

    function _toggleRightStage() {
        if (!shell.store)
            return;
        if (shell.stageOpen) {
            shell.store.closeStage();
            return;
        }
        const hasLast = Boolean(shell.store.lastClosedStage && typeof shell.store.lastClosedStage === "object");
        const lease = shell.store.activeBrowserLease;
        const hasLease = Boolean(lease && typeof lease === "object" && String(lease.state ?? "") !== "revoked");
        if ((hasLast || hasLease) && typeof shell.store.reopenLastStage === "function") {
            shell.store.reopenLastStage();
            return;
        }
        const wd = String(shell.store.workingDir ?? "").trim();
        const hm = String(shell.store.home ?? "").trim();
        const folderLabel = (hm.length > 0 && wd === hm)
            ? "Home"
            : (wd.split("/").filter(s => s.length > 0).pop() || "Files");
        shell.store.openStage("files_batch", folderLabel, "Files", {
            path: wd
        });
    }

    readonly property bool stageCanGoBack: shell.store !== null && shell.store.stageStack.canGoBack

    function _stageStateKey(cur) {
        if (!cur)
            return "";
        const k = String(cur.kind || "");
        const extra = (cur.props && typeof cur.props === "object") ? cur.props : ({});
        return k + "::" + String(extra.path ?? extra.docPath ?? (cur.title || ""));
    }

    function _syncBrowserChromeProps() {
        const it = dockedStage.payloadItem;
        if (!it || !shell.currentStage)
            return;
        const k = String(shell.currentStage.kind || "");
        if (k === "browser" || k === "web") {
            if ("showStageControls" in it)
                it["showStageControls"] = true;
            if ("stageExpandable" in it)
                it["stageExpandable"] = !shell.stageOverlayMode;
            if ("stageExpanded" in it)
                it["stageExpanded"] = shell.effectiveStageExpanded;
            if ("stageCanGoBack" in it)
                it["stageCanGoBack"] = shell.stageCanGoBack;
        }
    }

    function _swapTaskDraft(nextKey) {
        if (!shell.store || !composer)
            return;
        const prevKey = shell._lastDraftKey || "__new__";
        const targetKey = String(nextKey ?? "").trim() || "__new__";
        if (prevKey === targetKey)
            return;
        if (typeof composer.exportDraft === "function") {
            const d = composer.exportDraft();
            shell.store.saveDraftForTask(prevKey, d.text, d.attachments);
        } else {
            shell.store.saveDraftForTask(prevKey, composer.text, composer.attachedFiles);
        }
        shell._lastDraftKey = targetKey;
        const saved = shell.store.draftForTask(targetKey);
        if (typeof composer.restoreDraft === "function") {
            composer.restoreDraft(saved.text, saved.attachments);
        } else {
            composer.setText(saved.text);
            composer.attachedFiles = Array.isArray(saved.attachments) ? saved.attachments.slice() : [];
        }
    }

    function _isQuestionTool(tool) {
        const low = String(tool ?? "").trim().toLowerCase();
        return low === "askuserquestion"
            || low === "question"
            || low === "ask_question"
            || low === "request_user_input"
            || low === "choose";
    }

    readonly property bool stageOpen: shell.store !== null && shell.store.stageStack.open
    readonly property var activePendingAsk: (shell.store !== null
            && shell.mode === "assistant"
            && shell.store.activePlace === "task"
            && Array.isArray(shell.store.pendingAsks)
            && shell.store.pendingAsks.length > 0)
        ? shell.store.pendingAsks[0]
        : null
    readonly property string activePendingTool: shell.activePendingAsk !== null
        ? String(shell.activePendingAsk.tool ?? "")
        : ""
    readonly property bool hasPendingQuestionAsk: shell.activePendingAsk !== null
        && (String(shell.activePendingTool ?? "").toLowerCase() === "askuserquestion"
            || String(shell.activePendingTool ?? "").toLowerCase() === "question"
            || String(shell.activePendingTool ?? "").toLowerCase() === "ask_question"
            || String(shell.activePendingTool ?? "").toLowerCase() === "request_user_input"
            || String(shell.activePendingTool ?? "").toLowerCase() === "choose")
    readonly property bool hasPendingDoorAsk: shell.activePendingAsk !== null
        && (shell.activePendingTool === "Door" || shell.activePendingTool === "Wall")
    readonly property bool hasPendingPermissionAsk: shell.activePendingAsk !== null
        && !shell.hasPendingQuestionAsk
        && !shell.hasPendingDoorAsk
    readonly property bool hasAnyPendingAsk: shell.hasPendingQuestionAsk
        || shell.hasPendingDoorAsk
        || shell.hasPendingPermissionAsk
    readonly property var currentStage: shell.store !== null ? shell.store.stageStack.current : null
    readonly property string resolvedStageSubtitle: {
        if (!shell.currentStage)
            return "";
        const k = String(shell.currentStage.kind || "");
        if ((k === "worker" || k === "worker_findings") && shell.store && shell.store.workerModel) {
            const _rev = shell.store.workerModel.rev;
            const wid = String((shell.currentStage.props && shell.currentStage.props.workerId) || "");
            if (wid.length > 0 && typeof shell.store.workerModel.workerById === "function") {
                const w = shell.store.workerModel.workerById(wid);
                if (w) {
                    const st = String(w.state || "");
                    let label = "";
                    if (st === "done") label = "Done";
                    else if (st === "stopped") label = "Stopped";
                    else if (st === "failed") label = "Needs attention";
                    else if (Number(w.progressTotal || 0) > 0) label = "Step " + Number(w.progressDone || 0) + " / " + Number(w.progressTotal || 0);
                    else label = String(w.progressLabel || "Working");
                    return (label.length > 0 ? (label + " · ") : "") + "Live findings";
                }
            }
        }
        const rawSub = String(shell.currentStage.subtitle || "");
        if (rawSub === "Document Studio")
            return "Document";
        return rawSub;
    }
    readonly property string currentStageSizeClass: (stageOpen && currentStage)
        ? stageSizeClassForKind(currentStage.kind)
        : "inspector"
    readonly property bool workspaceStageActive: stageOpen && currentStageSizeClass === "workspace"
    readonly property bool halfTile: width < 900
    onHalfTileChanged: if (!halfTile) railHalfTilePeek = false
    readonly property bool compactBand: width >= 900 && width < 1180
    readonly property bool laptopBand: width >= 1180 && width <= 1399
    readonly property bool stageOverlayMode: halfTile || (compactBand && width < 1020)
    readonly property bool effectiveStageExpanded: workspaceStageActive && !stageOverlayMode && stageExpanded
    // Unified rail-fold breakpoint with Projects: auto-fold on <900px, or when a wide workspace stage opens on <=1520px (unless explicitly pinned full).
    readonly property bool railFolded: {
        if (shell.useExternalRailState) {
            if (shell.externalRailPref === "compact")
                return true;
            if (shell.externalRailPref === "full")
                return shell.halfTile;
            return shell.halfTile || (shell.stageOpen && shell.width < 1200) || (shell.workspaceStageActive && shell.width <= 1520);
        }
        return shell.railCollapsedManual || shell.halfTile || shell.compactBand || (shell.laptopBand && shell.stageOpen) || (shell.workspaceStageActive && shell.width <= 1520);
    }
    readonly property int targetRailWidth: railFolded ? S.DS.railFoldedW : shell.railExpandedW
    readonly property int availableSheetWidth: Math.max(320, width - targetRailWidth - S.DS.sheetInset)
    readonly property int targetStageWidth: {
        if (effectiveStageExpanded)
            return availableSheetWidth;
        if (workspaceStageActive) {
            if (stageOverlayMode)
                return Math.max(320, availableSheetWidth - S.DS.sheetInset);
            const maxSplitW = Math.max(460, availableSheetWidth - 380 - S.DS.sheetGap);
            const defaultW = Math.max(560, Math.round(availableSheetWidth * 0.60));
            const desired = userWorkspaceWidth > 0 ? userWorkspaceWidth : defaultW;
            return Math.max(460, Math.min(desired, maxSplitW));
        }
        const defaultInsp = compactBand ? 360 : 392;
        if (userInspectorWidth > 0 && !stageOverlayMode) {
            const maxInsp = Math.max(360, Math.min(720, availableSheetWidth - 360 - S.DS.sheetGap));
            return Math.max(340, Math.min(userInspectorWidth, maxInsp));
        }
        return defaultInsp;
    }
    readonly property int dockedStageW: (!stageOpen || stageOverlayMode || effectiveStageExpanded) ? 0 : targetStageWidth
    readonly property bool compactColumns: stageOpen && !stageOverlayMode && !effectiveStageExpanded

    readonly property Item composerItem: composer
    readonly property Item stageItem: dockedStage as Item
    readonly property Item currentViewItem: shell.mode === "projects"
        ? (projectsLoader.item as Item)
        : (viewLoader.item as Item)
    readonly property Item railItem: rail
    readonly property Item headerItem: header
    readonly property Item inlineTellItem: inlineTellPop

    signal modeRequested(string nextMode)
    signal openReversibleRequested(string appLabel, string sessionId)
    signal openInProjectsRequested(string sessionId)
    signal settingsRequested()
    signal settingsAnchorRequested(string anchor)
    signal toggleRailPreferenceRequested(string nextPref)

    implicitWidth: 1440
    implicitHeight: 860

    readonly property string _stageWidthsPath: {
        const xdg = String(Quickshell.env("XDG_CACHE_HOME") ?? "").trim();
        const hm = String(Quickshell.env("HOME") ?? "").trim();
        const base = xdg.length > 0 ? xdg : (hm.length > 0 ? (hm + "/.cache") : "");
        return base.length > 0 ? (base + "/tacit/assistant-stage-widths.json") : "";
    }

    FileView {
        id: stageWidthsFile
        path: shell._stageWidthsPath
        watchChanges: false
        printErrors: false
        onLoaded: {
            try {
                const parsed = JSON.parse(String(text() || "{}"));
                if (parsed && Number(parsed.workspace) >= 460)
                    shell.userWorkspaceWidth = Math.round(Number(parsed.workspace));
                if (parsed && Number(parsed.inspector) >= 340)
                    shell.userInspectorWidth = Math.round(Number(parsed.inspector));
            } catch (e) {}
        }
    }

    Timer {
        id: stageWidthsSaveTimer
        interval: 450
        repeat: false
        onTriggered: {
            if (shell._stageWidthsPath.length === 0)
                return;
            stageWidthsFile.setText(JSON.stringify({
                workspace: shell.userWorkspaceWidth,
                inspector: shell.userInspectorWidth
            }) + "\n");
        }
    }

    onUserWorkspaceWidthChanged: if (userWorkspaceWidth > 0) stageWidthsSaveTimer.restart()
    onUserInspectorWidthChanged: if (userInspectorWidth > 0) stageWidthsSaveTimer.restart()

    Component.onCompleted: {
        Qt.callLater(() => { shell._focusObserverReady = true; });
    }

    function isWorkspaceKind(kind) {
        const k = String(kind || "");
        return k === "app"
            || k === "interactive"
            || k === "interactive_app"
            || k === "browser"
            || k === "web"
            || k === "files_batch"
            || k === "batch_files"
            || k === "sheet_chart"
            || k === "sheet"
            || k === "media_pdf"
            || k === "media"
            || k === "pdf_studio"
            || k === "rich_doc"
            || k === "doc_editor";
    }

    function stageSizeClassForKind(kind) {
        return isWorkspaceKind(kind) ? "workspace" : "inspector";
    }

    onStageOpenChanged: {
        if (!stageOpen)
            stageExpanded = false;
    }

    onCurrentStageChanged: {
        if (!currentStage || stageSizeClassForKind(currentStage.kind) !== "workspace") {
            stageExpanded = false;
        } else if (currentStage.props && currentStage.props.startExpanded === true) {
            stageExpanded = true;
        }
    }

    function viewSourceForPlace(place) {
        const p = String(place || "today");
        if (p === "tasks")
            return Qt.resolvedUrl("../views/TasksView.qml");
        if (p === "connections")
            return Qt.resolvedUrl("../views/ConnectionsView.qml");
        if (p === "memory")
            return Qt.resolvedUrl("../views/MemoryView.qml");
        if (p === "task")
            return Qt.resolvedUrl("../views/TaskStreamView.qml");
        return Qt.resolvedUrl("../views/TodayView.qml");
    }

    function stageSourceForKind(kind) {
        const k = String(kind || "");
        if (k === "worker" || k === "worker_findings")
            return Qt.resolvedUrl("../stage/WorkerFindingsStage.qml");
        if (k === "browser" || k === "web")
            return Qt.resolvedUrl("../stage/BrowserWebStage.qml");
        if (k === "peek" || k === "preview")
            return Qt.resolvedUrl("../stage/PeekPreviewStage.qml");
        if (k === "app" || k === "interactive" || k === "interactive_app")
            return Qt.resolvedUrl("../stage/InteractiveAppStage.qml");
        if (k === "connection" || k === "connection_scope" || k === "scope")
            return Qt.resolvedUrl("../stage/ConnectionScopeStage.qml");
        if (k === "files_batch" || k === "batch_files")
            return Qt.resolvedUrl("../FilesBatchStudio.qml");
        if (k === "sheet_chart" || k === "sheet")
            return Qt.resolvedUrl("../SheetChartStudio.qml");
        if (k === "media_pdf" || k === "media" || k === "pdf_studio")
            return Qt.resolvedUrl("../MediaPdfStudio.qml");
        if (k === "rich_doc" || k === "doc_editor")
            return Qt.resolvedUrl("../stage/DocStudioStage.qml");
        return "";
    }

    function _mergedStageProps() {
        const cur = shell.currentStage;
        const k = cur ? String(cur.kind || "") : "";
        const base = {
            store: shell.store,
            model: shell.store,
            hostBridge: shell.store ? shell.store.hostBridge : null,
            praxisClient: shell.store ? shell.store.praxisBridge : null
        };
        const extra = (cur && cur.props && typeof cur.props === "object") ? cur.props : ({});
        const merged = Object.assign(base, extra);
        const stateKey = shell._stageStateKey(cur);
        const saved = (shell.store && typeof shell.store.studioStateFor === "function")
            ? shell.store.studioStateFor(stateKey)
            : null;
        if (saved && merged.savedState === undefined)
            merged.savedState = saved;
        if ((k === "files_batch" || k === "batch_files") && !merged.view) {
            merged.view = {
                kind: "files",
                path: String(extra.path ?? (shell.store ? shell.store.workingDir : "")),
                title: String(cur ? (cur.title || "Files") : "Files")
            };
        } else if ((k === "sheet_chart" || k === "sheet") && !merged.view) {
            merged.view = {
                kind: "table",
                title: String(cur ? (cur.title || "Sheet") : "Sheet"),
                columns: Array.isArray(extra.columns) ? extra.columns : [],
                rows: Array.isArray(extra.rows) ? extra.rows : []
            };
        } else if ((k === "media_pdf" || k === "media" || k === "pdf_studio") && !merged.view) {
            merged.view = {
                kind: k === "pdf_studio" ? "pdf" : "image",
                path: String(extra.path ?? ""),
                title: String(cur ? (cur.title || "Media") : "Media")
            };
        } else if (k === "rich_doc" || k === "doc_editor") {
            if (merged.docTitle === undefined)
                merged.docTitle = String(cur ? (cur.title || "Document") : "Document");
            if (merged.docPath === undefined)
                merged.docPath = String(extra.path ?? "");
        } else if (k === "browser" || k === "web") {
            merged.showStageControls = true;
            merged.stageCanGoBack = shell.stageCanGoBack;
        }
        return merged;
    }

    onStageOverlayModeChanged: shell._syncBrowserChromeProps()
    onEffectiveStageExpandedChanged: shell._syncBrowserChromeProps()
    onStageCanGoBackChanged: shell._syncBrowserChromeProps()

    function _syncViewProps() {
        const it = viewLoader.item;
        if (!it)
            return;
        if ("store" in it)
            it["store"] = shell.store;
        if ("compactColumns" in it)
            it["compactColumns"] = shell.compactColumns;
    }

    onStoreChanged: shell._syncViewProps()
    onCompactColumnsChanged: shell._syncViewProps()

    Connections {
        target: shell.store
        ignoreUnknownSignals: true

        function onUndoBusy(runId, message) {
            shell.busyUndoRunId = String(runId ?? "");
            const msg = String(message ?? "").trim();
            shell.busyUndoMessage = msg.length > 0 ? msg : "That task is still working. Stop it first to undo.";
        }

        function onRpcCompleted(op, reply) {
            if (String(op ?? "") === "undo" && reply && reply.ev !== "error") {
                shell.busyUndoRunId = "";
                shell.busyUndoMessage = "";
            }
        }

        function onPlaceOpened(place) {
            shell.railHalfTilePeek = false;
            if (shell.mode === "projects") {
                shell.mode = "assistant";
                shell.modeRequested("assistant");
            }
            if (place !== "task")
                shell._swapTaskDraft("__new__");
        }

        function onTaskOpened(taskId) {
            shell.railHalfTilePeek = false;
            if (shell.mode === "projects") {
                shell.mode = "assistant";
                shell.modeRequested("assistant");
            }
            shell._swapTaskDraft(taskId);
        }

        function onWorkerSteered(workerId, label) {
            if (shell.stageOverlayMode && shell.store && shell.store.stageStack.open)
                shell.store.popStage();
            if (shell.effectiveStageExpanded)
                shell.stageExpanded = false;
            if (composer && typeof composer.focusInput === "function")
                Qt.callLater(() => composer.focusInput());
        }

        function onInlineTellRequested(pt, h, byKeyboard, label, chips) {
            inlineTellPop.summon(pt, h, byKeyboard, label, chips);
        }

        function onInlineTellClosed() {
            if (inlineTellPop.open)
                inlineTellPop.dismiss();
        }

        function onInlineTellOpenChanged() {
            if (!shell.store)
                return;
            if (shell.store.inlineTellOpen && !inlineTellPop.open) {
                inlineTellPop.summon(
                    shell.store.inlineTellAnchorPt,
                    shell.store.inlineTellAnchorH,
                    shell.store.inlineTellByKeyboard,
                    shell.store.inlineTellLocusLabel,
                    shell.store.inlineTellQuickChips
                );
            } else if (!shell.store.inlineTellOpen && inlineTellPop.open) {
                inlineTellPop.dismiss();
            }
        }

        function onExternalAttachmentAdded(name, uri, isImage) {
            if (shell.hasPendingQuestionAsk && pendingQuestionLoader.item
                    && typeof pendingQuestionLoader.item.addAttachedFile === "function") {
                pendingQuestionLoader.item.addAttachedFile(name, uri, isImage);
            }
        }

        function onTeachTaskPromptRequested(prompt) {
            if (composer && typeof composer.focusInput === "function")
                Qt.callLater(() => composer.focusInput());
        }
    }

    // Passive pointer observer so clicking anywhere clears keyboard focus rings and outside-dismisses
    // open composer popovers without stealing grabs from chips or text input.
    PointHandler {
        id: shellPointer
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad | PointerDevice.TouchScreen
        grabPermissions: PointerHandler.ApprovesTakeOverByAnything
        onActiveChanged: {
            if (active) {
                shell._lastPointerMs = Date.now();
                S.DS.markPointer();
                if (composer && composer.openPopover.length > 0 && typeof composer.closePopoverIfOutside === "function")
                    composer.closePopoverIfOutside(shell, shellPointer.point.position.x, shellPointer.point.position.y);
            }
        }
    }

    // Global keyboard navigation detection (enables TFocusRing only on explicit keyboard navigation).
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Tab
                || event.key === Qt.Key_Backtab
                || event.key === Qt.Key_Up
                || event.key === Qt.Key_Down
                || event.key === Qt.Key_Left
                || event.key === Qt.Key_Right) {
            S.DS.keyboardNavActive = true;
        }
        event.accepted = false;
    }

    Shortcut {
        sequence: "Ctrl+P"
        enabled: shell.visible && shell.mode === "assistant" && !shell.externalOverlayOpen
        onActivated: {
            if (shell.store)
                shell.store.openPlace("tasks");
            Qt.callLater(() => {
                if (viewLoader.item && typeof viewLoader.item.focusSearch === "function")
                    viewLoader.item.focusSearch();
            });
        }
    }

    Shortcut {
        sequence: "Ctrl+N"
        enabled: shell.ownsGlobalNewShortcut && shell.visible && shell.mode === "assistant" && !shell.externalOverlayOpen
        onActivated: {
            if (shell.store && typeof shell.store.startNewAsk === "function")
                shell.store.startNewAsk();
            if (composer)
                composer.focusInput();
        }
    }

    Shortcut {
        sequence: "Ctrl+F"
        enabled: shell.visible && shell.mode === "assistant" && !shell.externalOverlayOpen && shell.store !== null
            && (shell.store.activePlace === "task" || shell._focusInDocEditor())
            && !shell._focusInBrowser()
        onActivated: {
            if (shell._focusInDocEditor() && dockedStage.payloadItem && typeof dockedStage.payloadItem.openFind === "function") {
                dockedStage.payloadItem.openFind();
                return;
            }
            if (shell.store && shell.store.activePlace === "task")
                header.openFind();
        }
    }

    Shortcut {
        sequence: "Ctrl+K"
        enabled: shell.visible && shell.mode === "assistant" && !shell.externalOverlayOpen
        onActivated: {
            if (dockedStage.open && dockedStage.payloadItem && typeof dockedStage.payloadItem.openAsk === "function") {
                dockedStage.payloadItem.openAsk();
                return;
            }
            if (shell.store && (shell.store.inlineTellLocusObj || String(shell.store.inlineTellLocusLabel ?? "").length > 0)
                    && typeof shell.store.openInlineTell === "function") {
                shell.store.openInlineTell(
                    shell.store.inlineTellLocusObj || shell.store.inlineTellLocusLabel,
                    shell.store.inlineTellAnchorPt,
                    shell.store.inlineTellAnchorH,
                    true,
                    shell.store.inlineTellQuickChips
                );
            }
        }
    }

    Shortcut {
        sequence: "Ctrl+Alt+B"
        enabled: shell.visible && shell.mode === "assistant" && !shell.externalOverlayOpen
        onActivated: shell._toggleRightStage()
    }

    Shortcut {
        sequence: "Alt+1"
        enabled: shell.visible && shell.mode === "assistant" && !shell.externalOverlayOpen
        onActivated: if (shell.store) shell.store.openPlace("today")
    }

    Shortcut {
        sequence: "Alt+2"
        enabled: shell.visible && shell.mode === "assistant" && !shell.externalOverlayOpen
        onActivated: if (shell.store) shell.store.openPlace("tasks")
    }

    Shortcut {
        sequence: "Alt+3"
        enabled: shell.visible && shell.mode === "assistant" && !shell.externalOverlayOpen
        onActivated: if (shell.store) shell.store.openPlace("connections")
    }

    Shortcut {
        sequence: "Alt+4"
        enabled: shell.visible && shell.mode === "assistant" && !shell.externalOverlayOpen
        onActivated: if (shell.store) shell.store.openPlace("memory")
    }

    Shortcut {
        sequence: "Alt+P"
        enabled: shell.visible && shell.mode === "assistant" && !shell.externalOverlayOpen && shell.store !== null && shell.store.activePlace !== "memory"
        onActivated: shell.openComposerMenu("run")
    }

    Shortcut {
        sequence: "Alt+A"
        enabled: shell.visible && shell.mode === "assistant" && !shell.externalOverlayOpen && shell.store !== null && shell.store.activePlace !== "memory"
        onActivated: shell.openComposerMenu("agent")
    }

    Shortcut {
        sequence: "Ctrl+Z"
        enabled: shell.visible && !composer.inputFocused && !shell._focusInEditableOrBrowser() && shell.store !== null && Array.isArray(shell.store.unifiedUndoStack) && shell.store.unifiedUndoStack.length > 0
        onActivated: {
            if (shell.store && typeof shell.store.popUnifiedUndo === "function")
                shell.store.popUnifiedUndo();
        }
    }

    // Strict LIFO Escape routing (always dismisses overlays/popovers/stages before stopping a running task)
    Keys.onEscapePressed: event => {
        if (shell.railHalfTilePeek) {
            shell.railHalfTilePeek = false;
            event.accepted = true;
            return;
        }
        if (header.finding) {
            header.closeFind();
            event.accepted = true;
            return;
        }
        if (inlineTellPop.open || (shell.store && shell.store.inlineTellOpen)) {
            if (inlineTellPop.open)
                inlineTellPop.dismiss();
            if (shell.store && typeof shell.store.closeInlineTell === "function")
                shell.store.closeInlineTell();
            event.accepted = true;
            return;
        }
        if (composer && composer.openPopover.length > 0) {
            composer.openPopover = "";
            event.accepted = true;
            return;
        }
        // Never silently deny a pending safety/question card when the user has an active composer draft.
        if (!shell._composerHasDraft && pendingAskWrap.activeAskCard && typeof pendingAskWrap.activeAskCard.key === "function") {
            if (pendingAskWrap.activeAskCard.key("esc")) {
                event.accepted = true;
                return;
            }
        }
        if (dockedStage.open && dockedStage.payloadItem && typeof dockedStage.payloadItem.handleEscape === "function") {
            if (dockedStage.payloadItem.handleEscape()) {
                event.accepted = true;
                return;
            }
        }
        if (shell.effectiveStageExpanded) {
            shell.stageExpanded = false;
            event.accepted = true;
            return;
        }
        if (shell.store && shell.store.stageStack.open) {
            shell.store.popStage();
            if (composer && typeof composer.focusInput === "function")
                Qt.callLater(() => composer.focusInput());
            event.accepted = true;
            return;
        }
        if (shell.store && shell.store.scopedWorkerId.length > 0) {
            shell.store.clearScope();
            event.accepted = true;
            return;
        }
        if (shell.store && shell.store.activePlace === "task" && shell.store.taskRunning) {
            if (typeof shell.store.stopActiveTask === "function")
                shell.store.stopActiveTask();
            else if (composer)
                composer.stopWork();
            event.accepted = true;
            return;
        }
    }

    S.MaterialWindow {
        id: matWin
        anchors.fill: parent
        paintBackdrop: !shell.embeddedInHost
        radius: 0
        railWidth: shell.targetRailWidth
        inspectorWidth: shell.dockedStageW

        Behavior on railWidth {
            NumberAnimation {
                duration: S.DS.dur(240)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: S.DS.easeArrive
            }
        }

        Behavior on inspectorWidth {
            enabled: !dockedStage.draggingResize
            NumberAnimation {
                duration: shell.stageOpen ? S.DS.dur(300) : S.DS.dur(200)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: shell.stageOpen ? S.DS.easeArrive : S.DS.easeLeave
            }
        }

        // Half-tile floating peek scrim so clicking outside dismisses expanded rail drawer (above dockedStage z:30)
        Rectangle {
            visible: shell.railHalfTilePeek && shell.halfTile
            anchors.fill: parent
            z: 34
            color: Qt.rgba(0, 0, 0, 0.28)
            MouseArea {
                anchors.fill: parent
                onPressed: S.DS.markPointer()
                onClicked: shell.railHalfTilePeek = false
            }
        }

        Item {
            id: railWrap
            readonly property bool peeking: shell.railHalfTilePeek && shell.halfTile
            x: peeking ? matWin.sheetInset : 0
            y: peeking ? matWin.sheetInset : 0
            width: peeking ? shell.railExpandedW : matWin.railWidth
            height: peeking ? Math.max(0, matWin.height - matWin.sheetInset * 2) : matWin.height
            z: peeking ? 35 : 4

            S.MaterialSurface {
                visible: railWrap.peeking
                anchors.fill: parent
                role: 4
                radius: S.DS.rGroup
                fillColor: S.DS.floatingRailGround
                edgeColor: "transparent"
                shadowStrength: 0.72
            }

            AssistantRail {
                id: rail
                anchors.fill: parent
                store: shell.store
                mode: shell.mode
                folded: railWrap.peeking ? false : shell.railFolded
                topClearance: railWrap.peeking ? Math.max(8, shell.railTopClearance - matWin.sheetInset) : shell.railTopClearance
                expandedWidth: shell.railExpandedW
                projectsHasWaiting: shell.projectsHasWaiting
                expandProgress: railWrap.peeking
                    ? 1.0
                    : Math.max(0.0, Math.min(1.0, (matWin.railWidth - S.DS.railFoldedW) / Math.max(1, shell.railExpandedW - S.DS.railFoldedW)))
                onModeSelected: nextMode => {
                    shell.railHalfTilePeek = false;
                    shell.mode = nextMode;
                    shell.modeRequested(nextMode);
                }
                onToggleFoldRequested: {
                    if (shell.halfTile) {
                        shell.railHalfTilePeek = !shell.railHalfTilePeek;
                    } else if (shell.useExternalRailState) {
                        shell.toggleRailPreferenceRequested(shell.railFolded ? "full" : "compact");
                    } else {
                        shell.railCollapsedManual = !shell.railCollapsedManual;
                    }
                }
                onSearchRequested: {
                    shell.railHalfTilePeek = false;
                    if (shell.store)
                        shell.store.openPlace("tasks");
                    Qt.callLater(() => {
                        if (viewLoader.item && typeof viewLoader.item.focusSearch === "function")
                            viewLoader.item.focusSearch();
                    });
                }
                onSettingsRequested: {
                    shell.railHalfTilePeek = false;
                    shell.settingsRequested();
                }
                onNewAskRequested: {
                    shell.railHalfTilePeek = false;
                    if (shell.store && typeof shell.store.startNewAsk === "function")
                        shell.store.startNewAsk();
                    if (composer)
                        composer.focusInput();
                }
            }
        }

        Item {
            id: mainSheet
            visible: !shell.effectiveStageExpanded
            readonly property real activeRightW: Math.max(matWin.inspectorWidth, shell.externalInspectorWidth)
            x: matWin.railWidth
            y: matWin.sheetTop
            width: Math.max(0, matWin.width - matWin.railWidth - matWin.sheetInset - (activeRightW > 0 ? activeRightW + matWin.sheetGap : 0))
            height: Math.max(0, matWin.height - y - matWin.sheetInset)
            clip: true

            readonly property int sheetPadX: shell.halfTile ? 20 : (shell.compactBand ? 24 : 28)
            readonly property int contentW: Math.max(200, Math.min(mainSheet.width - mainSheet.sheetPadX * 2, 760))

            ColumnLayout {
                anchors.fill: parent
                spacing: 0

                AssistantHeader {
                    id: header
                    visible: shell.mode === "assistant"
                    Layout.fillWidth: true
                    activePlace: shell.store ? shell.store.activePlace : "today"
                    taskId: shell.store ? shell.store.activeTaskId : ""
                    taskTitle: shell.store ? shell.store.activeTaskTitle : ""
                    metaLabel: {
                        if (!shell.store)
                            return "";
                        if (shell.store.activePlace !== "task" && shell.store.activePlace !== "today")
                            return "";
                        const wd = String(shell.store.workingDir ?? "").replace(/\/+$/, "");
                        const hm = String(shell.store.home ?? "").replace(/\/+$/, "");
                        if (wd.length === 0)
                            return "";
                        if (hm.length > 0 && wd === hm)
                            return "Home";
                        const segs = wd.split("/").filter(s => s.length > 0);
                        return segs.length > 0 ? segs[segs.length - 1] : wd;
                    }
                    tabs: (shell.store && shell.store.activePlace === "task") ? shell.store.taskTabs : []
                    activeTab: shell.store ? shell.store.activeTaskTab : ""
                    running: shell.store ? shell.store.taskRunning : false
                    stageOpen: shell.stageOpen
                    reversibleAppLabel: shell.store ? shell.store.reversibleAppLabel : ""
                    activeSessionId: shell.store ? String(shell.store.activeSessionId ?? "").trim() : ""
                    findMatchCount: (viewLoader.item && "findMatchCount" in viewLoader.item) ? Number(viewLoader.item.findMatchCount || 0) : 0
                    findMatchIndex: (viewLoader.item && "findMatchIndex" in viewLoader.item) ? Number(viewLoader.item.findMatchIndex ?? -1) : -1
                    reopenStageLabel: {
                        if (shell.stageOpen || !shell.store || shell.store.activePlace !== "task")
                            return "";
                        const last = shell.store.lastClosedStage;
                        if (last && typeof last === "object") {
                            const lk = String(last.kind ?? "");
                            if (lk === "browser" || lk === "web") return "Browser";
                            if (lk === "doc_editor" || lk === "rich_doc") return "Document";
                            if (lk === "files_batch" || lk === "batch_files") return "Files";
                            if (lk === "sheet_chart" || lk === "sheet") return "Sheet";
                            if (lk === "media_pdf" || lk === "media" || lk === "pdf_studio") return "Media";
                            const lt = String(last.title ?? "").trim();
                            return lt.length > 0 ? lt : "Panel";
                        }
                        const lease = shell.store.activeBrowserLease;
                        if (lease && typeof lease === "object" && String(lease.state ?? "") !== "revoked")
                            return "Browser";
                        return "";
                    }
                    reopenStageIcon: {
                        if (!shell.store) return "open_in_new";
                        const last = shell.store.lastClosedStage;
                        if (last && typeof last === "object") {
                            const lk = String(last.kind ?? "");
                            if (lk === "browser" || lk === "web") return "language";
                            if (lk === "doc_editor" || lk === "rich_doc") return "description";
                            if (lk === "files_batch" || lk === "batch_files") return "folder";
                            if (lk === "sheet_chart" || lk === "sheet") return "table_chart";
                            if (lk === "media_pdf" || lk === "media" || lk === "pdf_studio") return "image";
                            return "web_asset";
                        }
                        return "language";
                    }
                    compact: shell.halfTile
                    horizontalPad: mainSheet.sheetPadX
                    onTabSelected: tabId => {
                        if (shell.store)
                            shell.store.setActiveTaskTab(tabId);
                    }
                    onBackToPlaceRequested: place => {
                        if (shell.store)
                            shell.store.openPlace(place);
                    }
                    onOpenReversibleRequested: {
                        if (shell.store)
                            shell.openReversibleRequested(shell.store.reversibleAppLabel, shell.store.reversibleSessionId);
                    }
                    onOpenInProjectsRequested: {
                        const sid = shell.store ? String(shell.store.activeSessionId ?? "").trim() : "";
                        if (sid.length > 0)
                            shell.openInProjectsRequested(sid);
                    }
                    onReopenStageRequested: {
                        if (shell.store && typeof shell.store.reopenLastStage === "function")
                            shell.store.reopenLastStage();
                    }
                    onToggleStageRequested: shell._toggleRightStage()
                    onFindQueryChanged: {
                        if (viewLoader.item && typeof viewLoader.item.setFindQuery === "function")
                            viewLoader.item.setFindQuery(header.findQuery);
                    }
                    onFindStepRequested: delta => {
                        if (viewLoader.item && typeof viewLoader.item.stepFind === "function")
                            viewLoader.item.stepFind(delta);
                    }
                    onFindClosed: {
                        if (viewLoader.item && typeof viewLoader.item.setFindQuery === "function")
                            viewLoader.item.setFindQuery("");
                        if (composer && typeof composer.focusInput === "function")
                            Qt.callLater(() => composer.focusInput());
                    }
                }

                // Honest status notice for disconnected, offline, protocol mismatch, or tight memory
                Rectangle {
                    id: statusStrip
                    readonly property string bannerKind: {
                        if (!shell.store)
                            return "";
                        if (shell.store.hostBridge !== null && !shell.store.connected)
                            return "disconnected";
                        if (shell.store.hostProtoMismatch)
                            return "proto";
                        if (shell.store.isOffline)
                            return "offline";
                        if (shell.store.ramWatermark === "tight" || shell.store.ramWatermark === "critical")
                            return "ram";
                        return "";
                    }
                    visible: bannerKind.length > 0
                    Layout.fillWidth: true
                    Layout.preferredHeight: visible ? 34 : 0
                    color: Qt.alpha(S.DS.attention, 0.12)

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: mainSheet.sheetPadX
                        anchors.rightMargin: mainSheet.sheetPadX
                        spacing: 8

                        S.TGlyph {
                            text: statusStrip.bannerKind === "ram" ? "memory"
                                : (statusStrip.bannerKind === "proto" ? "sync_problem" : "cloud_off")
                            size: 15
                            ink: "attention"
                        }

                        S.TText {
                            Layout.fillWidth: true
                            text: statusStrip.bannerKind === "disconnected"
                                ? "Reconnecting — sending is paused until Praxis reconnects. Your draft is kept."
                                : statusStrip.bannerKind === "proto"
                                    ? "Assistant needs a restart to finish updating."
                                    : statusStrip.bannerKind === "offline"
                                        ? "Offline — local documents, files, and past tasks still work."
                                        : "Memory is tight — closing unused panels keeps tasks responsive."
                            textFormat: Text.PlainText
                            role: "meta"
                            size: 13
                            wght: 480
                            ink: "main"
                            elide: Text.ElideRight
                        }
                    }
                }

                Item {
                    id: viewHost
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true

                    Loader {
                        id: viewLoader
                        anchors.fill: parent
                        anchors.leftMargin: mainSheet.sheetPadX
                        anchors.rightMargin: mainSheet.sheetPadX
                        active: shell.visible && shell.mode === "assistant" && shell.store !== null
                        asynchronous: false
                        source: shell.viewSourceForPlace(shell.store ? shell.store.activePlace : "today")
                        onLoaded: shell._syncViewProps()
                    }

                    Loader {
                        id: projectsLoader
                        anchors.fill: parent
                        anchors.leftMargin: mainSheet.sheetPadX
                        anchors.rightMargin: mainSheet.sheetPadX
                        active: shell.visible && shell.mode === "projects" && shell.store !== null
                        asynchronous: false
                        sourceComponent: projectsWorkspaceComp
                    }
                }

                // Cross-view store-owned 6-second Undo banner when a task/routine delete is pending after leaving Tasks
                Item {
                    id: globalDeleteUndoWrap
                    readonly property var pendingDel: (shell.store && "pendingDeleteEntry" in shell.store) ? shell.store.pendingDeleteEntry : null
                    visible: shell.mode === "assistant" && pendingDel !== null && shell.store && shell.store.activePlace !== "tasks"
                    Layout.fillWidth: true
                    Layout.preferredHeight: visible ? (globalDelSurface.implicitHeight + 8) : 0
                    z: 18

                    S.MaterialSurface {
                        id: globalDelSurface
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 4
                        width: mainSheet.contentW
                        implicitHeight: Math.max(40, globalDelRow.implicitHeight + 14)
                        height: implicitHeight
                        radius: S.DS.rThumb
                        role: 3
                        fillColor: S.DS.bgElevated
                        edgeColor: "transparent"
                        shadowStrength: 0.55

                        RowLayout {
                            id: globalDelRow
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 8
                            spacing: 8

                            S.TGlyph { text: "delete_outline"; size: 15; ink: "meta" }

                            S.TText {
                                Layout.fillWidth: true
                                text: {
                                    const pd = globalDeleteUndoWrap.pendingDel;
                                    if (!pd) return "";
                                    const k = String(pd.kind ?? "");
                                    if (k === "dismiss_interrupted" || k === "clear_interrupted")
                                        return "Dismissed “" + pd.title + "”";
                                    return "Deleted “" + pd.title + "”";
                                }
                                textFormat: Text.PlainText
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
                                onClicked: if (shell.store && typeof shell.store.undoPendingDelete === "function") shell.store.undoPendingDelete()
                            }

                            S.TButton {
                                variant: "word"
                                compact: true
                                icon: "close"
                                tooltip: "Dismiss"
                                onClicked: if (shell.store && typeof shell.store.commitPendingDelete === "function") shell.store.commitPendingDelete()
                            }
                        }
                    }
                }

                Item {
                    id: undoBusyWrap
                    visible: shell.busyUndoMessage.length > 0
                    Layout.fillWidth: true
                    Layout.preferredHeight: visible ? (undoBusySurface.implicitHeight + 8) : 0
                    z: 18

                    Rectangle {
                        id: undoBusySurface
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 4
                        width: mainSheet.contentW
                        implicitHeight: Math.max(40, undoBusyRow.implicitHeight + 14)
                        height: implicitHeight
                        radius: S.DS.rThumb
                        color: S.DS.washSubtle

                        RowLayout {
                            id: undoBusyRow
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 8
                            spacing: 8

                            S.TGlyph {
                                text: "info"
                                size: 15
                                ink: "attention"
                            }

                            S.TText {
                                Layout.fillWidth: true
                                text: shell.busyUndoMessage
                                textFormat: Text.PlainText
                                role: "row"
                                size: 13
                                wght: 450
                                ink: "main"
                                wrapMode: Text.WordWrap
                            }

                            S.TButton {
                                visible: shell.busyUndoRunId.length > 0
                                variant: "elevated"
                                compact: true
                                text: "Stop & undo"
                                onClicked: {
                                    const rid = shell.busyUndoRunId;
                                    shell.busyUndoRunId = "";
                                    shell.busyUndoMessage = "";
                                    if (shell.store && typeof shell.store.undoRun === "function" && rid.length > 0)
                                        shell.store.undoRun(rid, true);
                                }
                            }

                            S.TButton {
                                variant: "word"
                                compact: true
                                text: "Dismiss"
                                onClicked: {
                                    shell.busyUndoRunId = "";
                                    shell.busyUndoMessage = "";
                                }
                            }
                        }
                    }
                }

                // Interactive QuestionCard (handles questions + Choose), DoorCard (Door/Wall) & PermissionCard above the composer
                Item {
                    id: pendingAskWrap
                    readonly property Item activeAskCard: shell.hasPendingQuestionAsk
                        ? (pendingQuestionLoader.item as Item)
                        : shell.hasPendingDoorAsk
                            ? (pendingDoorLoader.item as Item)
                            : shell.hasPendingPermissionAsk
                                ? (pendingPermLoader.item as Item)
                                : null
                    visible: shell.hasAnyPendingAsk
                    clip: true
                    Layout.fillWidth: true
                    Layout.preferredHeight: visible
                        ? Math.min(
                            Math.max(140, Math.round(mainSheet.height * (shell.hasPendingQuestionAsk ? 0.42 : 0.46))),
                            (activeAskCard ? activeAskCard.implicitHeight : 0) + 12
                        )
                        : 0
                    z: 19

                    Loader {
                        id: pendingQuestionLoader
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 6
                        width: mainSheet.contentW
                        active: shell.hasPendingQuestionAsk
                        asynchronous: false
                        sourceComponent: Component {
                            ClaudeRoot.QuestionCard {
                                width: pendingQuestionLoader.width
                                maxHeight: Math.max(160, Math.round(mainSheet.height * 0.40))
                                pending: shell.activePendingAsk || ({})
                                agentName: "Assistant"
                                kept: (shell.store && shell.store.activeTaskId && shell.store._questionKeptByTask && shell.store._questionKeptByTask[shell.store.activeTaskId])
                                    ? shell.store._questionKeptByTask[shell.store.activeTaskId] : null
                                onHalfChanged: {
                                    if (shell.store && shell.store.activeTaskId && half) {
                                        const next = Object.assign({}, shell.store._questionKeptByTask || ({}));
                                        next[shell.store.activeTaskId] = half;
                                        shell.store._questionKeptByTask = next;
                                    }
                                }
                                onAttachFileRequested: {
                                    if (shell.store && typeof shell.store.requestFilePicker === "function")
                                        shell.store.requestFilePicker();
                                }
                                onAnswered: input => {
                                    if (shell.store && shell.store.activeTaskId && shell.store._questionKeptByTask)
                                        delete shell.store._questionKeptByTask[shell.store.activeTaskId];
                                    if (shell.store && shell.activePendingAsk && typeof shell.store.answerPendingAsk === "function")
                                        shell.store.answerPendingAsk(String(shell.activePendingAsk.request ?? ""), true, input, false);
                                }
                                onSkipped: {
                                    if (shell.store && shell.store.activeTaskId && shell.store._questionKeptByTask)
                                        delete shell.store._questionKeptByTask[shell.store.activeTaskId];
                                    if (shell.store && shell.activePendingAsk && typeof shell.store.answerPendingAsk === "function")
                                        shell.store.answerPendingAsk(String(shell.activePendingAsk.request ?? ""), false, null, false);
                                }
                            }
                        }
                    }

                    Loader {
                        id: pendingDoorLoader
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 6
                        width: mainSheet.contentW
                        active: shell.hasPendingDoorAsk
                        asynchronous: false
                        sourceComponent: Component {
                            ClaudeRoot.DoorCard {
                                width: pendingDoorLoader.width
                                maxHeight: Math.max(160, Math.round(mainSheet.height * 0.44))
                                pending: shell.activePendingAsk || ({})
                                folder: shell.store ? String(shell.store.workingDir ?? "") : ""
                                keys: true
                                onAnswered: (allow, scope) => {
                                    if (shell.store && shell.activePendingAsk && typeof shell.store.answerPendingAsk === "function") {
                                        shell.store.answerPendingAsk(
                                            String(shell.activePendingAsk.request ?? ""),
                                            allow,
                                            { scope: String(scope ?? "") },
                                            false,
                                            null,
                                            allow ? "" : "The user denied this step. Nothing was changed."
                                        );
                                    }
                                }
                            }
                        }
                    }

                    Loader {
                        id: pendingPermLoader
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 6
                        width: mainSheet.contentW
                        active: shell.hasPendingPermissionAsk
                        asynchronous: false
                        sourceComponent: Component {
                            ClaudeRoot.PermissionCard {
                                width: pendingPermLoader.width
                                maxHeight: Math.max(120, Math.round(mainSheet.height * 0.44))
                                pending: shell.activePendingAsk || ({})
                                folder: shell.store ? String(shell.store.workingDir ?? "") : ""
                                onAnswered: (allow, permissions, input, message) => {
                                    if (shell.store && shell.activePendingAsk && typeof shell.store.answerPendingAsk === "function") {
                                        const isAlways = Array.isArray(permissions) && permissions.length > 0;
                                        const finalMsg = String(message ?? "").trim()
                                            || (!allow ? "The user denied this step. Nothing was changed." : "");
                                        shell.store.answerPendingAsk(
                                            String(shell.activePendingAsk.request ?? ""),
                                            allow,
                                            input,
                                            isAlways,
                                            permissions,
                                            finalMsg
                                        );
                                    }
                                }
                            }
                        }
                    }
                }

                // Calm collapsible active plan strip above the composer when the agent publishes plan steps
                Item {
                    id: planStripWrap
                    readonly property bool hasPlan: shell.mode === "assistant"
                        && shell.store !== null
                        && shell.store.activePlace === "task"
                        && shell.store.activePlan !== null
                        && Array.isArray(shell.store.activePlan.steps)
                        && shell.store.activePlan.steps.length > 0
                    visible: hasPlan
                    Layout.fillWidth: true
                    Layout.preferredHeight: (hasPlan && planStrip.implicitHeight > 0) ? (planStrip.implicitHeight + 6) : 0
                    z: 19

                    ClaudeRoot.PlanStrip {
                        id: planStrip
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 4
                        width: mainSheet.contentW
                        plan: planStripWrap.hasPlan ? shell.store.activePlan : null
                        working: shell.store ? Boolean(shell.store.taskRunning) : false
                        turnStart: shell.store ? Number(shell.store.activeTurnStartMs || 0) : 0
                        sessionId: shell.store ? String(shell.store.activeSessionId || shell.store.activeTaskId || "") : ""
                    }
                }

                Item {
                    id: composerWrap
                    readonly property bool showComposer: shell.mode === "assistant" && (!shell.store || shell.store.activePlace !== "memory")
                    visible: showComposer
                    Layout.fillWidth: true
                    Layout.preferredHeight: showComposer ? (composer.implicitHeight + (shell.halfTile ? 22 : 28)) : 0
                    z: 20

                    AssistantComposer {
                        id: composer
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: shell.halfTile ? 12 : 16
                        width: mainSheet.contentW
                        store: shell.store
                        hasActiveCard: shell.hasAnyPendingAsk
                        hasActiveQuestionCard: shell.hasPendingQuestionAsk
                        activeQuestionCard: shell.hasPendingQuestionAsk ? (pendingQuestionLoader.item as Item) : null
                        onCardKeyPressed: k => {
                            if (pendingAskWrap.activeAskCard && typeof pendingAskWrap.activeAskCard.key === "function")
                                pendingAskWrap.activeAskCard.key(k);
                        }
                        onQuestionAnswerTyped: answerText => {
                            if (shell.hasPendingQuestionAsk && pendingQuestionLoader.item && typeof pendingQuestionLoader.item.answerTyped === "function") {
                                pendingQuestionLoader.item.answerTyped(answerText);
                            } else if (shell.store && typeof shell.store.submitComposer === "function") {
                                shell.store.submitComposer(answerText);
                            }
                        }
                        onPrefsRequested: shell.settingsRequested()
                        onSettingsRequested: anchor => shell.settingsAnchorRequested(anchor)
                    }
                }
            }
        }

        S.TDockedStage {
            id: dockedStage
            x: (shell.stageOverlayMode || shell.effectiveStageExpanded)
                ? matWin.railWidth
                : Math.max(0, matWin.width - matWin.sheetInset - shell.targetStageWidth)
            y: shell.stageOverlayMode ? 0 : matWin.sheetTop
            width: shell.stageOverlayMode
                ? Math.max(0, matWin.width - matWin.railWidth)
                : shell.effectiveStageExpanded
                    ? Math.max(320, matWin.width - matWin.railWidth - matWin.sheetInset)
                    : shell.targetStageWidth
            height: shell.stageOverlayMode ? matWin.height : Math.max(0, matWin.height - y - matWin.sheetInset)
            z: (shell.stageOverlayMode || shell.effectiveStageExpanded) ? 30 : 5
            open: shell.stageOpen
            overlayMode: shell.stageOverlayMode
            sizeClass: shell.currentStageSizeClass
            expanded: shell.effectiveStageExpanded
            chromeLessHeader: Boolean(shell.currentStage && (shell.currentStage.kind === "browser" || shell.currentStage.kind === "web"))
            stageWidth: shell.targetStageWidth
            yourTurnEdge: Boolean(shell.currentStage && shell.currentStage.yourTurnEdge && !(shell.currentStage.kind === "browser" || shell.currentStage.kind === "web"))
            title: shell.currentStage ? (shell.currentStage.title || "") : ""
            subtitle: shell.resolvedStageSubtitle
            canGoBack: shell.store !== null && shell.store.stageStack.canGoBack
            payloadSource: shell.currentStage ? shell.stageSourceForKind(shell.currentStage.kind) : ""
            payloadProps: shell._mergedStageProps()
            onPayloadItemChanged: shell._syncBrowserChromeProps()
            onToggleExpandedRequested: shell.stageExpanded = !shell.stageExpanded
            onWidthDragged: newW => {
                if (shell.stageOverlayMode || shell.effectiveStageExpanded)
                    return;
                if (shell.workspaceStageActive) {
                    const maxSplitW = Math.max(460, shell.availableSheetWidth - 380 - S.DS.sheetGap);
                    shell.userWorkspaceWidth = Math.round(Math.max(460, Math.min(newW, maxSplitW)));
                } else {
                    const maxInsp = Math.max(360, Math.min(720, shell.availableSheetWidth - 360 - S.DS.sheetGap));
                    shell.userInspectorWidth = Math.round(Math.max(340, Math.min(newW, maxInsp)));
                }
            }
            onBackRequested: {
                if (shell.store)
                    shell.store.popStage();
            }
            onCloseRequested: {
                if (shell.store)
                    shell.store.closeStage();
            }
        }

        Connections {
            target: dockedStage.payloadItem
            ignoreUnknownSignals: true

            function onLocusRequested(locusObj, anchorPt, anchorH, byKeyboard) {
                const src = dockedStage.payloadItem;
                const mapped = (src && typeof src.mapToItem === "function")
                    ? src.mapToItem(matWin, anchorPt.x, anchorPt.y)
                    : anchorPt;
                if (shell.store && typeof shell.store.openInlineTell === "function")
                    shell.store.openInlineTell(locusObj, mapped, anchorH, byKeyboard, null);
            }

            function onStatusNotice(message) {
                const msg = String(message ?? "").trim();
                if (shell.store && msg.length > 0)
                    shell.store.actionHint = msg;
            }

            function onToggleExpandedRequested() {
                shell.stageExpanded = !shell.stageExpanded;
            }

            function onCloseStageRequested() {
                if (shell.store)
                    shell.store.closeStage();
            }

            function onFocusComposerRequested() {
                if (composer && typeof composer.focusInput === "function")
                    composer.focusInput();
            }

            function onStateSnapshotChanged(snapshot) {
                if (shell.store && typeof shell.store.saveStudioState === "function") {
                    const key = shell._stageStateKey(shell.currentStage);
                    if (key.length > 0 && snapshot !== undefined && snapshot !== null)
                        shell.store.saveStudioState(key, snapshot);
                }
            }

            function onStageBackRequested() {
                if (shell.store)
                    shell.store.popStage();
            }
        }

        S.InlineTellPopover {
            id: inlineTellPop
            z: 60
            onSubmitted: instruction => {
                if (shell.store && typeof shell.store.submitInlineTell === "function")
                    shell.store.submitInlineTell(instruction);
            }
            onCancelled: {
                if (shell.store && shell.store.inlineTellOpen)
                    shell.store.inlineTellOpen = false;
            }
        }
    }

    Component {
        id: projectsWorkspaceComp

        Item {
            id: projRoot
            readonly property string dirPath: shell.store ? String(shell.store.workingDir ?? "") : ""
            readonly property string dirName: {
                const p = dirPath.replace(/\/+$/, "");
                if (p.length === 0 || p === ".")
                    return "Current folder";
                const segs = p.split("/").filter(s => s.length > 0);
                return segs.length > 0 ? segs[segs.length - 1] : p;
            }

            ColumnLayout {
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(parent.width, 780)
                spacing: 20

                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: shell.halfTile ? 60 : 72
                    spacing: 12

                    S.TText {
                        Layout.fillWidth: true
                        text: "Projects"
                        role: "display"
                        size: shell.halfTile ? 23 : 26
                        wght: 560
                        ink: "main"
                        elide: Text.ElideRight
                    }

                    S.TButton {
                        variant: "elevated"
                        compact: true
                        icon: "arrow_back"
                        text: "Back to Assistant"
                        onClicked: {
                            shell.mode = "assistant";
                            shell.modeRequested("assistant");
                        }
                    }

                    S.TButton {
                        variant: "primary"
                        compact: true
                        icon: "add"
                        text: "New project task"
                        onClicked: {
                            if (shell.store) {
                                if (shell.store.activeTaskId.length > 0 && typeof shell.store._saveActiveTaskSnapshot === "function")
                                    shell.store._saveActiveTaskSnapshot();
                                shell.store.activeTaskId = "";
                                shell.store.activeTaskTitle = "";
                                shell.store.activeSessionId = "";
                                shell.store.taskRunning = false;
                                shell.store.streamModel.resetBlocks([]);
                                shell.store.openPlace("today");
                            }
                            shell.mode = "assistant";
                            shell.modeRequested("assistant");
                            if (shell.composerItem && typeof shell.composerItem.focusInput === "function")
                                shell.composerItem.focusInput();
                        }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    S.TText {
                        Layout.fillWidth: true
                        Layout.leftMargin: 12
                        Layout.rightMargin: 12
                        text: "Working folder"
                        role: "meta"
                        size: 13
                        wght: 560
                        ink: "meta"
                    }

                    S.TEntityRow {
                        Layout.fillWidth: true
                        entityId: "project_working_dir"
                        icon: "folder"
                        title: projRoot.dirName
                        beside: {
                            const hm = shell.store ? String(shell.store.home ?? "") : "";
                            if (hm.length > 0 && projRoot.dirPath === hm)
                                return "Home folder";
                            if (hm.length > 0 && projRoot.dirPath.indexOf(hm + "/") === 0)
                                return "Home / " + projRoot.dirPath.slice(hm.length + 1).replace(/\//g, " / ");
                            return projRoot.dirName;
                        }
                        trailingText: "Active folder"
                        compactColumns: shell.compactColumns
                        onActivated: {
                            if (shell.composerItem && typeof shell.composerItem.focusInput === "function")
                                shell.composerItem.focusInput();
                        }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 6

                    S.TText {
                        Layout.fillWidth: true
                        Layout.leftMargin: 12
                        Layout.rightMargin: 12
                        text: "Recent project tasks"
                        role: "meta"
                        size: 13
                        wght: 560
                        ink: "meta"
                    }

                    ListView {
                        id: projTaskList
                        visible: shell.store !== null && shell.store.tasks.count > 0
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        reuseItems: true
                        cacheBuffer: 240
                        boundsBehavior: Flickable.StopAtBounds
                        spacing: 2
                        model: visible ? shell.store.tasks : null

                        delegate: Item {
                            id: pTaskDel
                            required property string entityId
                            required property string taskId
                            required property string icon
                            required property string title
                            required property string beside
                            required property string trailingText
                            required property bool riskTone

                            width: ListView.view ? ListView.view.width : projRoot.width
                            implicitHeight: pTaskRow.implicitHeight
                            height: implicitHeight

                            S.TEntityRow {
                                id: pTaskRow
                                anchors.left: parent.left
                                anchors.right: parent.right
                                entityId: pTaskDel.entityId
                                icon: pTaskDel.icon.length > 0 ? pTaskDel.icon : "folder_open"
                                title: pTaskDel.title
                                beside: pTaskDel.beside
                                trailingText: pTaskDel.trailingText
                                riskTone: pTaskDel.riskTone
                                compactColumns: shell.compactColumns
                                onActivated: {
                                    if (shell.store)
                                        shell.store.openTask(pTaskDel.taskId, pTaskDel.title);
                                }
                            }
                        }
                    }

                    S.TEmptyState {
                        visible: shell.store === null || shell.store.tasks.count === 0
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        icon: "folder_open"
                        title: "No project tasks yet"
                        message: "Ask about this folder in the box below, or return to Assistant."
                    }
                }
            }
        }
    }
}
