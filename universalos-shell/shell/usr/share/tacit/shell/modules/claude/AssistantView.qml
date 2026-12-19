import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S

/**
 * Praxis Assistant 10x — Pure Stratum Arena Shell, Desk, Studios & Multi-Line Composer v3:
 * - Zero 1px hairlines, zero raw Text/MaterialSymbol/StyledText, zero thick risk pills.
 * - Thread-First Desk sub-rail (auto-hides on narrow width or split Canvas), single-tier 52px header.
 * - Full L1 -> L2 -> L3 drill-downs for Desk (Outbox proof & scope ledger + live Computer Moments),
 *   Automations Studio (Trigger, Rust Guardrails, live Dry-Run, Run History), Memory & Provenance
 *   Inspector (scope, origin, matched_count, AI failover), Apps & Handoffs, and Activity Log drawer.
 * - Locked transparent multi-line Composer v3 with mirrored S.LocusChip, AI & Depth popover,
 *   @ Object Bus popover (@tab, @kept DropShelf.items, @shot, @folder), Plan first, and Flow Voice.
 */
Item {
    id: view

    property var model: null
    property var accounts: null
    property bool compact: false
    property bool assistantDot: false
    property bool projectsDot: false
    property var projectsCounts: ({ waiting: 0, working: 0 })
    property int projectsCount: 0

    signal setupRequested(string agent)
    signal switchToProjects()
    signal modeSelected(string mode)
    signal toggleRail()
    signal openSessionInProjects(string sessionId)
    signal browseFilesRequested(string startDir)
    signal browseFolderRequested(string startDir)

    property string place: "today"        // today (Desk) | routines (Automations) | apps (Apps & Handoffs) | earlier | memory
    property bool foldedDone: true
    property string earlierTab: "all"     // all | files | undo | record
    property string earlierSearch: ""
    property string syslogSearch: ""
    property string memorySearch: ""
    property string memoryScopeFilter: "all" // all | downloads | tables | writing
    property bool activityDrawerOpen: false
    property bool logExportedFlash: false
    property bool memExportedFlash: false
    property bool outboxProofOpen: false
    property string outboxDraftEdit: ""
    property bool aiPopoverOpen: false
    property bool objBusOpen: false
    property bool scopeMenuOpen: false
    property bool voiceActive: false
    property bool draggingFiles: false
    property int needIndex: 0

    // Automations Studio L2 drill-down state
    property bool autoDrillOpen: false
    property string editingRoutineId: ""
    property string autoDraftTitle: ""
    property string autoDraftPrompt: ""
    property string autoDraftTrigger: "When a file lands"
    property string autoDraftWeekday: "Friday"
    property string autoDraftTime: "18:00"
    property string autoDraftScope: "downloads"
    property string autoDraftAgent: ""
    property bool autoLocalRulesFirst: true
    property bool scheduleMenuOpen: false
    property bool confirmRemoveRoutine: false
    property string autoInitialSnapshot: ""
    property var dryRunResult: null
    property bool dryRunBusy: false

    readonly property string autoCurrentSnapshot: JSON.stringify([
        view.autoDraftTitle, view.autoDraftPrompt, view.autoDraftTrigger, view.autoDraftScope, view.autoLocalRulesFirst
    ])
    readonly property bool autoDirty: view.editingRoutineId.length === 0
        || (view.autoInitialSnapshot.length > 0 && view.autoCurrentSnapshot !== view.autoInitialSnapshot)

    // Warm Stratum lift in dark mode (+5–7 luminance steps over recessed bed on Moss & Dusk, matching AssistantSidePanel)
    readonly property color liftedSheetTone: S.DS.darkMode
        ? ColorUtils.mix(S.DS.inkMain, S.DS.baseWarm, 0.035)
        : S.DS.baseWarm

    // APCA-lifted semantic inks (>= Lc 62-65 on both dark Dusk and Moss sheets)
    readonly property color inkSuccessHi: ColorUtils.mix(S.DS.success, S.DS.inkMain, 0.34)
    readonly property color inkRiskHi: ColorUtils.mix(S.DS.risk, S.DS.inkMain, 0.36)

    // Memory & Provenance L2 drill-down state
    property bool addingMemory: false
    property bool importingMemory: false
    property string importMemoryDraft: ""
    property string newMemoryText: ""
    property string newMemoryScope: "global"
    property string addMemoryError: ""
    property bool addMemoryBusy: false
    property string editMemoryError: ""
    property bool editMemoryBusy: false
    property string importMemoryError: ""
    property bool importMemoryBusy: false
    property string inspectingMemoryId: ""
    property string inspectMemText: ""
    property string inspectMemInitialText: ""
    property string inspectMemScope: "global"
    property bool inspectMemEnabled: true
    property string inspectMemKey: ""
    property string inspectMemOrigin: ""
    property string inspectMemOriginTask: ""
    property int inspectMemHits: 0

    // Dirty-state inspection & flush API for window close guard (P1-1)
    readonly property bool hasUnsavedMemoryEdits: (view.addingMemory && view.newMemoryText.trim().length > 0)
        || (view.importingMemory && view.importMemoryDraft.trim().length > 0)
        || (view.inspectingMemoryId.length > 0 && view.inspectMemText !== view.inspectMemInitialText)
    readonly property bool hasUnsavedRoutineEdits: view.autoDrillOpen && view.autoDirty
        && (view.autoDraftTitle.trim().length > 0 || view.autoDraftPrompt.trim().length > 0)
    readonly property bool hasComposerDraft: askInput.text.trim().length > 0 || floatingAskInput.text.trim().length > 0
    readonly property bool hasPanelUnsaved: !!(sidePanelLoader.active && sidePanelLoader.item
        && (sidePanelLoader.item.docDirty === true || sidePanelLoader.item.hasUnsavedChanges === true))
    readonly property bool hasUnsavedChanges: view.hasComposerDraft || view.hasPanelUnsaved
        || view.hasUnsavedRoutineEdits || view.hasUnsavedMemoryEdits
    readonly property string unsavedSummary: view.hasPanelUnsaved
        ? "You have unsaved edits in your open document."
        : view.hasUnsavedRoutineEdits
            ? "You have unsaved changes to a routine."
            : view.hasUnsavedMemoryEdits
                ? "You have an unsaved rule in Memory."
                : view.hasComposerDraft
                    ? "You have an unsent message in Assistant."
                    : ""

    function flushPendingSaves() {
        if (!sidePanelLoader.active || !sidePanelLoader.item) return false;
        const p = sidePanelLoader.item;
        if (typeof p.flushPendingDocumentSave === "function") { p.flushPendingDocumentSave(); return true; }
        if (typeof p.flushPendingSaves === "function") { p.flushPendingSaves(); return true; }
        if (p.docDirty === true && typeof p.saveDocument === "function") { p.saveDocument(false); return true; }
        return false;
    }

    function submitAddMemory() {
        if (!view.model || view.addMemoryBusy) return false;
        if (view.newMemoryText.trim().length === 0) return false;
        view.addMemoryBusy = true;
        view.addMemoryError = "";
        const dispatched = view.model.saveMemory("", "", view.newMemoryText, { scope: view.newMemoryScope }, res => {
            view.addMemoryBusy = false;
            if (res && res.ok) {
                view.newMemoryText = "";
                view.addMemoryError = "";
                view.addingMemory = false;
            } else {
                view.addMemoryError = String(res?.error || "Could not save rule.");
            }
        });
        if (!dispatched) {
            view.addMemoryBusy = false;
            if (!view.addMemoryError.length)
                view.addMemoryError = view.model.statusNote || "Could not save rule.";
        }
        return dispatched;
    }

    function submitEditMemory() {
        if (!view.model || view.editMemoryBusy || !view.inspectingMemoryId.length) return false;
        if (view.inspectMemText.trim().length === 0) return false;
        view.editMemoryBusy = true;
        view.editMemoryError = "";
        const dispatched = view.model.saveMemory(view.inspectingMemoryId, view.inspectMemKey, view.inspectMemText, {
            scope: view.inspectMemScope,
            enabled: view.inspectMemEnabled,
            origin_task: view.inspectMemOriginTask,
            origin_label: view.inspectMemOrigin
        }, res => {
            view.editMemoryBusy = false;
            if (res && res.ok) {
                view.editMemoryError = "";
                view.closeMemoryDrill();
            } else {
                view.editMemoryError = String(res?.error || "Could not save rule.");
            }
        });
        if (!dispatched) {
            view.editMemoryBusy = false;
            if (!view.editMemoryError.length)
                view.editMemoryError = view.model.statusNote || "Could not save rule.";
        }
        return dispatched;
    }

    function submitImportMemory() {
        if (!view.model || view.importMemoryBusy) return false;
        if (view.importMemoryDraft.trim().length === 0) return false;
        view.importMemoryBusy = true;
        view.importMemoryError = "";
        view.model.importMemoryText(view.importMemoryDraft, res => {
            view.importMemoryBusy = false;
            if (res && res.imported > 0 && !res.blocked && !res.failed && !res.tooLarge) {
                view.importMemoryDraft = "";
                view.importMemoryError = "";
                view.importingMemory = false;
            } else {
                view.importMemoryError = String(res?.message || "Could not import rules.");
            }
        });
        return true;
    }

    readonly property bool canvasOpen: !!(view.model?.panelView)
    readonly property bool overlaySidePanel: view.width < 960
    property bool canvasExpanded: false
    property bool floatingDrawerOpen: false
    readonly property bool focusExpanded: view.canvasExpanded && view.canvasOpen && !view.overlaySidePanel
    readonly property bool inTaskView: !!view.model?.openTask
    readonly property bool narrowHeader: (view.canvasOpen && !view.overlaySidePanel) || view.width < 680

    onCanvasOpenChanged: {
        if (!view.canvasOpen) {
            view.canvasExpanded = false;
            view.floatingDrawerOpen = false;
        }
    }
    onOverlaySidePanelChanged: {
        if (view.overlaySidePanel) {
            view.canvasExpanded = false;
            view.floatingDrawerOpen = false;
        }
    }

    function toggleCanvasExpanded() {
        if (!view.canvasOpen || view.overlaySidePanel) {
            view.canvasExpanded = false;
            view.floatingDrawerOpen = false;
            return;
        }
        view.canvasExpanded = !view.canvasExpanded;
        if (!view.canvasExpanded) {
            view.floatingDrawerOpen = false;
            askInput.forceActiveFocus();
        }
    }

    function sendFloatingPrompt() {
        if (!view.model) return;
        const text = floatingAskInput.text.trim();
        if (!text.length) return;
        view.closePopovers();
        const ok = view.model.activeLocus
            ? view.model.submitScopedSteer(text)
            : view.model.submitAsk(text, null, null);
        if (ok) {
            floatingAskInput.text = "";
            view.floatingDrawerOpen = true;
        }
    }

    readonly property int clampedNeedIndex: {
        const n = view.model?.needsYouItems?.length ?? 0;
        return n > 0 ? Math.max(0, Math.min(view.needIndex, n - 1)) : 0;
    }
    readonly property var curOutboxItem: (view.model?.needsYouItems ?? [])[view.clampedNeedIndex] ?? null
    readonly property string curOutboxKey: String(view.curOutboxItem?.id ?? "")

    function syncOutboxDraft() {
        const it = view.curOutboxItem;
        if (!it) {
            view.outboxDraftEdit = "";
            return;
        }
        view.outboxDraftEdit = String(it.draft || it.summary || it.detail || it.body || it.title || "");
    }
    onCurOutboxKeyChanged: view.syncOutboxDraft()
    onOutboxProofOpenChanged: if (view.outboxProofOpen && view.outboxDraftEdit.trim().length === 0) view.syncOutboxDraft()
    readonly property string backLabel: ({
        today: "Desk",
        routines: "Routines",
        apps: "Connected apps",
        earlier: "Earlier",
        memory: "Memory & Rules"
    })[view.place] ?? "Desk"

    readonly property string greetingText: {
        const h = new Date().getHours();
        if (h < 12) return "Good morning";
        if (h < 18) return "Good afternoon";
        return "Good evening";
    }
    readonly property string todayDateText: Qt.formatDate(new Date(), "dddd d MMMM")

    readonly property string todayHeaderFact: {
        const base = view.todayDateText;
        if (!(view.model?.online ?? true)) return `${base}  ·  Offline`;
        if (!(view.model?.connected ?? false)) return `${base}  ·  Reconnecting`;
        if (!(view.model?.anyAgentReady ?? false)) return `${base}  ·  Works offline too`;
        const nNeed = view.model?.needsYouItems?.length ?? 0;
        const nRun = (view.model?.inProgressTasks ?? []).filter(t => t && (t.state === "working" || t.state === "needs_you")).length;
        if (nRun > 0 && nNeed > 0) return `${nRun} running  ·  ${nNeed} waiting  ·  ${base}`;
        if (nNeed > 0) return `${nNeed} waiting  ·  ${base}`;
        if (nRun > 0) return `${nRun} running  ·  ${base}`;
        return base;
    }

    readonly property string headerTitleText: {
        if (view.inTaskView) {
            const t = String(view.model?.openTask?.title ?? "").trim();
            return t.length > 0 ? (t.charAt(0).toUpperCase() + t.slice(1)) : "Conversation";
        }
        if (view.place === "routines") return view.autoDrillOpen ? "" : "Routines";
        if (view.place === "apps") return "Connected apps";
        if (view.place === "earlier") return "Earlier";
        if (view.place === "memory") return "Memory & Rules";
        if (view.canvasOpen && !view.overlaySidePanel) return "Conversation";
        return "Desk";
    }

    readonly property string headerSubText: {
        if (view.inTaskView) return view.model ? view.model.folderOrServiceOf(view.model.openTask) : "";
        if (view.place === "routines") {
            if (view.autoDrillOpen) {
                const exists = view.editingRoutineId.length > 0 && (view.model?.routineTasks ?? []).some(t => t && t.id === view.editingRoutineId);
                if (!exists) return "·  Unsaved draft";
                return view.autoDirty ? "·  Unsaved changes" : "·  Saved";
            }
            const n = (view.model?.routineTasks ?? []).length;
            return n === 0 ? "No routines yet" : `${n} saved`;
        }
        if (view.place === "apps") return "Works with your apps and kept files";
        if (view.place === "earlier") {
            const nEar = (view.model?.earlierTasks ?? []).length;
            return `${nEar} earlier conversation${nEar === 1 ? "" : "s"}`;
        }
        if (view.place === "memory") return `${(view.model?.memory ?? []).length} saved on this computer`;
        if (view.canvasOpen && !view.overlaySidePanel) return "";
        return view.todayHeaderFact;
    }

    // Legacy rail labels preserved cleanly for tests & accessibility
    readonly property var railPlaces: [
        { id: "today", label: "Today", display: "Desk", icon: "wb_sunny", count: (view.model?.needsYouItems?.length ?? 0) },
        { id: "routines", label: "Routines", display: "Routines", icon: "bolt", count: (view.model?.routineTasks?.length ?? 0) },
        { id: "apps", label: "Apps", display: "Connected apps", icon: "grid_view", count: 0 },
        { id: "earlier", label: "Earlier", display: "Earlier", icon: "history", count: 0 },
        { id: "memory", label: "Memory", display: "Memory & Rules", icon: "psychology", count: (view.model?.memory ?? []).length }
    ]

    readonly property var depthOptions: [
        { id: "fast", label: "Fast" },
        { id: "balanced", label: "Balanced" },
        { id: "deep", label: "Deep" }
    ]
    readonly property string depthLabel: ({ fast: "Fast", balanced: "Balanced", deep: "Deep" })[view.model?.depthMode ?? "balanced"] ?? "Balanced"

    // Local origins reader for live Computer Moments (real files only, never fabricated)
    Provenance { id: deskProv }

    property var recentOrigins: []

    function refreshRecentOrigins() {
        const idx = deskProv.origins();
        const items = [];
        for (const p in idx) {
            const o = idx[p];
            if (!o || !p) continue;
            const at = Number(o.at ?? 0);
            const parts = String(p).split("/").filter(Boolean);
            const name = parts.length > 0 ? parts[parts.length - 1] : p;
            items.push({
                path: p,
                name: name,
                kind: String(o.kind ?? "download"),
                app: deskProv.appName(o.app || ""),
                title: String(o.title ?? ""),
                at: at,
                line: deskProv.describe(p)
            });
        }
        items.sort((a, b) => b.at - a.at);
        view.recentOrigins = items.slice(0, 6);
    }

    Component.onCompleted: Qt.callLater(view.refreshRecentOrigins)
    onVisibleChanged: if (view.visible) Qt.callLater(view.refreshRecentOrigins)

    Connections {
        target: deskProv
        function onOriginsIndexChanged() {
            if (deskProv.originsIndex === null && view.visible) Qt.callLater(view.refreshRecentOrigins);
        }
        function onDownloadsIndexChanged() {
            if (deskProv.downloadsIndex === null && view.visible) Qt.callLater(view.refreshRecentOrigins);
        }
    }

    readonly property var latestScreenshot: {
        return view.recentOrigins.find(x => x && x.kind === "screenshot") ?? null;
    }

    readonly property var keptShelfItems: {
        const raw = DropShelf.items ?? [];
        const out = [];
        for (let i = 0; i < Math.min(raw.length, 6); i++) {
            const p = String(raw[i] ?? "").trim();
            if (!p.length) continue;
            const parts = p.split("/").filter(Boolean);
            out.push({ path: p, name: parts.length > 0 ? parts[parts.length - 1] : p });
        }
        return out;
    }

    readonly property var cleanRecordEntries: {
        const raw = view.model?.recordEntries ?? [];
        const out = [];
        for (const e of raw) {
            if (!e) continue;
            const k = String(e.kind ?? "");
            const d = e.detail ?? ({});
            if (k === "task_update" && d.from_state && d.to_state && d.from_state === d.to_state && d.from_kind === d.to_kind)
                continue;
            const prev = out.length > 0 ? out[out.length - 1] : null;
            if (prev && k === "task_session_sync" && prev.kind === "task_session_sync"
                    && prev.id === e.id && (prev.detail?.to_state ?? "") === (d.to_state ?? "")) {
                continue;
            }
            out.push(e);
        }
        return out;
    }

    readonly property var filteredMemory: {
        const list = view.model?.memory ?? [];
        const q = view.memorySearch.trim().toLowerCase();
        const scFilter = view.memoryScopeFilter;
        return list.filter(m => {
            if (!m) return false;
            if (scFilter !== "all") {
                const sc = String(m.scope ?? "global").toLowerCase();
                if (sc !== scFilter) return false;
            }
            if (!q.length) return true;
            const hay = `${m.value ?? m.text ?? ""} ${m.scope ?? ""} ${m.origin_label ?? ""} ${m.source ?? ""}`.toLowerCase();
            return hay.includes(q);
        });
    }

    function cleanDisplayTitle(raw) {
        let s = String(raw ?? "").trim();
        if (!s.length) return "Current item";
        if (s.includes("/")) s = s.split("/").filter(Boolean).pop() || s;
        s = s.replace(/\.(md|markdown|txt|pdf|csv|tsv|json|png|jpe?g|webp|appimage)$/i, "");
        if (/^[A-Za-z0-9]+(?:[-_][A-Za-z0-9]+)+$/.test(s)) s = s.replace(/[-_]+/g, " ");
        return s.trim() || "Current item";
    }

    function friendlyDestPath(rawPath) {
        const parts = String(rawPath ?? "").split("/").filter(Boolean);
        if (parts.length === 0) return "";
        const file = parts[parts.length - 1];
        const folder = parts.length >= 2 ? parts[parts.length - 2] : "";
        return folder.length > 0 ? `${folder} folder  ·  ${file}` : file;
    }

    function friendlyDestFolder(rawPath) {
        const parts = String(rawPath ?? "").split("/").filter(Boolean);
        if (parts.length >= 2) return parts[parts.length - 2];
        return parts.length === 1 ? parts[0] : "Folder";
    }

    function friendlyFileLabel(rawPath) {
        const name = String(rawPath ?? "").split("/").filter(Boolean).pop() || "";
        if (/\.appimage$/i.test(name)) return name.replace(/\.appimage$/i, "") + " (app installer)";
        return name;
    }

    function companionInfo(pv) {
        const kind = String(pv?.kind ?? "document").toLowerCase();
        const rawTitle = String(pv?.title || pv?.name || "").trim()
            || String(pv?.path || pv?.url || "").split("/").filter(Boolean).pop()
            || "Current item";
        const title = kind === "web" ? rawTitle : view.cleanDisplayTitle(rawTitle);
        if (kind === "web") {
            const rawUrl = String(pv?.url ?? "").trim();
            let dom = String(pv?.domain ?? "").trim();
            let seg = "";
            const um = /^https?:\/\/([^\/:?#]+)(\/[^?#]*)?/i.exec(rawUrl);
            if (um) {
                if (!dom.length) dom = um[1].replace(/^www\./i, "");
                const pParts = String(um[2] ?? "").split("/").filter(Boolean);
                if (pParts.length > 0) {
                    const last = decodeURIComponent(pParts[pParts.length - 1]).replace(/[-_]+/g, " ").trim();
                    if (last.length > 0 && last.toLowerCase() !== title.toLowerCase())
                        seg = last.charAt(0).toUpperCase() + last.slice(1);
                }
            }
            const webSub = (dom.length > 0 && seg.length > 0) ? `${dom}  ·  ${seg}`
                : (dom.length > 0 ? dom : "Saved web page");
            return {
                icon: "public",
                kindLabel: "Web page",
                title: title,
                subtitle: webSub,
                prompts: [
                    { icon: "summarize", label: "Summarize the key points on this page", prompt: `Summarize the key points from ${title}` },
                    { icon: "table_chart", label: "Pull prices or facts into a clean table", prompt: `Extract the key facts and numbers from ${title} into a clean table` },
                    { icon: "edit_note", label: "Draft a short reply using this page", prompt: `Draft a short plain-English reply referencing ${title}` }
                ]
            };
        }
        if (kind === "table") {
            return {
                icon: "table_chart",
                kindLabel: "Table",
                title: title,
                subtitle: "Open beside this conversation",
                prompts: [
                    { icon: "calculate", label: "Total each column and flag unusual numbers", prompt: `Check totals and highlight any unusual numbers in ${title}` },
                    { icon: "bar_chart", label: "Explain the main trend in plain words", prompt: `Summarize the main takeaway from ${title} in three short bullets` },
                    { icon: "cleaning_services", label: "Clean up units, dates, and blank rows", prompt: `Standardize units and dates across ${title}` }
                ]
            };
        }
        if (kind === "pdf") {
            return {
                icon: "picture_as_pdf",
                kindLabel: "PDF",
                title: title,
                subtitle: "Click anywhere on the page to pin a note",
                prompts: [
                    { icon: "summarize", label: "Summarize the main sections and takeaways", prompt: `Summarize the key sections and deadlines in ${title}` },
                    { icon: "checklist", label: "List every action item or deadline", prompt: `Pull out every action item and due date from ${title}` },
                    { icon: "description", label: "Turn this into editable notes", prompt: `Turn the main points of ${title} into a clean editable note` }
                ]
            };
        }
        if (kind === "image") {
            return {
                icon: "image",
                kindLabel: "Image",
                title: title,
                subtitle: "Open beside this conversation",
                prompts: [
                    { icon: "text_fields", label: "Read and copy the text in this image", prompt: `Read and transcribe the visible text in ${title}` },
                    { icon: "help_outline", label: "Explain what is shown here", prompt: `Describe what is shown in ${title} and note anything that needs attention` },
                    { icon: "drive_file_move", label: "Suggest a tidy name and folder for it", prompt: `Suggest a clear filename and destination folder for ${title}` }
                ]
            };
        }
        if (kind === "files") {
            return {
                icon: "folder_open",
                kindLabel: "Folder",
                title: title,
                subtitle: "Preview changes before anything moves",
                prompts: [
                    { icon: "sort", label: "Group these files cleanly by topic", prompt: `Propose a tidy folder grouping for ${title} without deleting anything` },
                    { icon: "find_in_page", label: "Find duplicates and large files", prompt: `Check ${title} for duplicates and unusually large files` },
                    { icon: "bolt", label: "Turn this folder layout into a routine", prompt: `Suggest an ongoing rule to keep ${title} organized automatically` }
                ]
            };
        }
        return {
            icon: "description",
            kindLabel: "Document",
            title: title,
            subtitle: "Changes you make are saved automatically",
            prompts: [
                { icon: "auto_fix_high", label: "Tighten wording and keep it plain", prompt: `Tighten the wording in ${title} so it reads clearly and plainly` },
                { icon: "checklist", label: "Pull out next steps and open questions", prompt: `List the concrete next steps and open questions in ${title}` },
                { icon: "mail", label: "Turn this into a short email update", prompt: `Draft a short email summary based on ${title}` }
            ]
        };
    }

    readonly property var exampleMemoryNotes: [
        { text: "Never delete app installers — keep them in an Installers folder", scope: "downloads" },
        { text: "Show vendor quotes and tables in Swedish krona (kr)", scope: "tables" },
        { text: "Keep replies short, plain, and easy to read", scope: "writing" }
    ]

    Timer { id: logExportTimer; interval: 1800; onTriggered: view.logExportedFlash = false }
    Timer { id: memExportTimer; interval: 1800; onTriggered: view.memExportedFlash = false }
    Timer { id: voicePulseTimer; interval: 2600; onTriggered: view.voiceActive = false }

    Process {
        id: voiceToggleProc
        command: ["sh", "-c", "command -v flow-toggle >/dev/null 2>&1 && flow-toggle || exit 127"]
        onExited: (code, _status) => {
            if (code === 0) {
                view.voiceActive = true;
                voicePulseTimer.restart();
                if (view.model) view.model.notice("Voice input listening…");
            } else {
                view.voiceActive = false;
                voicePulseTimer.stop();
                if (view.model) view.model.notice("Voice input isn't set up on this computer yet.");
            }
        }
    }

    function openOrCreateNote(fileName, defaultTitle) {
        if (!view.model) return;
        const baseHome = view.model.home || (typeof Quickshell !== "undefined" ? String(Quickshell.env("HOME") || "") : "");
        if (!baseHome.length) {
            view.model.notice("Could not find your Documents folder.");
            return;
        }
        const targetPath = `${baseHome}/Documents/${fileName}`;
        const label = defaultTitle || view.cleanDisplayTitle(fileName);
        if (!view.model.host || !view.model.connected) {
            view.model.notice("Connect the local service before opening or creating notes.");
            return;
        }
        view.model.host.request({ op: "file_read", path: targetPath }, rd => {
            if (rd && rd.ok !== false && typeof rd.content === "string") {
                view.model.openPanelDocument(targetPath, label, 0, false);
                return;
            }
            const msg = String(rd?.message ?? "");
            if (/no such file|not found|os error 2/i.test(msg) || rd?.ev === "error" || rd?.ok === false) {
                view.model.host.request({
                    op: "file_write",
                    path: targetPath,
                    content: `# ${label}\n\n`,
                    create_dirs: true,
                    actor: "you",
                    label: `Created ${label}`
                }, wr => {
                    if (wr?.ev === "error" || wr?.ok === false) {
                        view.model.notice(wr?.message || `Could not create ${label}.`);
                        return;
                    }
                    view.model.openPanelDocument(targetPath, label, 0, false);
                });
                return;
            }
            view.model.openPanelDocument(targetPath, label, 0, false);
        });
    }

    function focusInput() {
        askInput.forceActiveFocus();
    }
    property alias draftText: askInput.text
    function prefill(text) {
        view.prefillPrompt(text);
    }
    function prefillPrompt(text) {
        askInput.text = String(text ?? "");
        askInput.cursorPosition = askInput.text.length;
        askInput.forceActiveFocus();
    }
    function openSetup() {
        if (view.model) view.model.closeTaskView();
        view.place = "today";
        firstRunPanel.setupExpanded = true;
    }
    function newAsk() {
        if (view.model) view.model.closeTaskView();
        view.autoDrillOpen = false;
        view.place = "today";
        askInput.forceActiveFocus();
    }
    function pickAttachFiles() {
        const fallbackHome = typeof Quickshell !== "undefined" ? String(Quickshell.env("HOME") || "") : "";
        const startDir = view.model ? view.model.scopeDir(view.model.selectedScope, null) : (view.model?.home || fallbackHome);
        view.browseFilesRequested(startDir || fallbackHome);
    }
    function pickCustomFolder() {
        const fallbackHome = typeof Quickshell !== "undefined" ? String(Quickshell.env("HOME") || "") : "";
        const startDir = view.model ? view.model.scopeDir(view.model.selectedScope, null) : (view.model?.home || fallbackHome);
        view.browseFolderRequested(startDir || fallbackHome);
    }

    function closePopovers() {
        view.aiPopoverOpen = false;
        view.objBusOpen = false;
        view.scopeMenuOpen = false;
        view.scheduleMenuOpen = false;
    }

    function sendPrompt() {
        if (!view.model) return;
        const text = askInput.text.trim();
        if (!text.length) return;
        view.closePopovers();
        const ok = view.model.activeLocus
            ? view.model.submitScopedSteer(text)
            : view.model.submitAsk(text, null, null);
        if (ok) {
            askInput.text = "";
            if (!view.inTaskView) view.place = "today";
        }
    }

    function openTask(task) {
        if (!view.model || !task) return;
        view.closePopovers();
        view.autoDrillOpen = false;
        view.model.openTaskView(task);
        scroller.contentY = 0;
        askInput.forceActiveFocus();
    }

    function startContinuing(task) {
        view.openTask(task);
    }

    function jumpNextNeedingYou() {
        const needs = view.model?.needsYouItems ?? [];
        if (needs.length > 0) {
            if (view.inTaskView && view.model) view.model.closeTaskView();
            view.place = "today";
            view.needIndex = (view.clampedNeedIndex + 1) % needs.length;
            scroller.contentY = 0;
            return;
        }
        const prog = view.model?.inProgressTasks ?? [];
        if (prog.length > 0) {
            view.openTask(prog[0]);
            return;
        }
        if (view.model) view.model.notice("Nothing waiting for your answer right now.");
    }

    function openAutomationDrill(task) {
        view.closePopovers();
        if (view.model && view.inTaskView) view.model.closeTaskView();
        view.place = "routines";
        view.editingRoutineId = task ? String(task.id ?? "") : "";
        view.autoDraftTitle = task ? String(task.title ?? "") : "";
        view.autoDraftPrompt = task ? String(task.prompt ?? task.title ?? "") : "";
        const rawSched = (task && task.schedule) ? String(task.schedule).trim() : "";
        const dayMatch = /\b(Monday|Tuesday|Wednesday|Thursday|Friday|Saturday|Sunday)\b/i.exec(rawSched || view.autoDraftTitle);
        if (dayMatch) {
            const d = dayMatch[1];
            view.autoDraftWeekday = d.charAt(0).toUpperCase() + d.slice(1).toLowerCase();
            view.autoDraftTrigger = rawSched.length > 0 ? rawSched : `Weekly · ${view.autoDraftWeekday} 18:00`;
        } else {
            view.autoDraftTrigger = rawSched.length > 0 ? rawSched : "When a file lands";
        }
        const cwd = String(task?.cwd ?? task?.scope_dir ?? "");
        const home = String(view.model?.home ?? "");
        view.autoDraftScope = (home && cwd === home + "/Downloads") ? "downloads"
            : (home && cwd === home + "/Documents") ? "documents"
            : (home && cwd === home + "/Desktop") ? "desktop"
            : (home && cwd === home) ? "home"
            : (view.model?.selectedScope ?? "downloads");
        view.autoDraftAgent = (view.model && typeof view.model.resolveWalledAgent === "function")
            ? view.model.resolveWalledAgent(task?.agent)
            : ((task && task.agent) ? String(task.agent) : String(view.model?.activeAgentId ?? ""));
        view.autoLocalRulesFirst = task?.local_rules_first !== false;
        const tmMatch = /\b(\d{2}:\d{2})\b/.exec(view.autoDraftTrigger);
        view.autoDraftTime = tmMatch ? tmMatch[1] : "18:00";
        view.autoInitialSnapshot = JSON.stringify([
            view.autoDraftTitle, view.autoDraftPrompt, view.autoDraftTrigger, view.autoDraftScope, view.autoLocalRulesFirst
        ]);
        view.scheduleMenuOpen = false;
        view.confirmRemoveRoutine = false;
        view.dryRunResult = null;
        view.dryRunBusy = false;
        view.autoDrillOpen = true;
        scroller.contentY = 0;
    }

    function triggerDryRun() {
        if (!view.model) return;
        view.dryRunBusy = true;
        const dir = view.model.scopeDir(view.autoDraftScope, null);
        view.model.runAutomationDryRun(dir, "sort_by_type_and_origin", res => {
            view.dryRunBusy = false;
            view.dryRunResult = res ?? { ok: false, message: "No preview returned.", would_move: [], collisions: [], protected: [] };
        }, view.editingRoutineId);
    }

    function compileTaskToAutomation(task) {
        if (!view.model || !task?.id) return;
        view.model.createAutomationFromTask(task.id, r => {
            if (r?.task) view.openAutomationDrill(r.task);
            else view.openAutomationDrill(task);
        });
    }

    function openMemoryDrill(item) {
        if (!item) return;
        view.addingMemory = false;
        view.editMemoryError = "";
        view.inspectingMemoryId = String(item.id ?? "");
        view.inspectMemKey = String(item.key ?? "");
        view.inspectMemText = String(item.value ?? item.text ?? "");
        view.inspectMemInitialText = view.inspectMemText;
        view.inspectMemScope = String(item.scope ?? "global").toLowerCase() || "global";
        view.inspectMemEnabled = item.enabled !== false;
        view.inspectMemOrigin = String(item.origin_label || item.source || "Added by you");
        view.inspectMemOriginTask = String(item.origin_task ?? "");
        view.inspectMemHits = Number(item.matched_count ?? 0);
    }

    function closeMemoryDrill() {
        view.inspectingMemoryId = "";
        view.inspectMemText = "";
        view.inspectMemInitialText = "";
        view.inspectMemKey = "";
        view.editMemoryError = "";
    }

    function toggleCanvasWorkspace() {
        if (!view.model) return;
        if (view.model.panelView) {
            view.model.closePanel(false);
            return;
        }
        if ((view.model.webSources ?? []).length > 0) {
            view.model.openPanelWeb(view.model.webSources[0], false);
            return;
        }
        const dir = view.model.openTask?.cwd || view.model.scopeDir(view.model.selectedScope, null);
        view.model.openPanelFiles(dir, "", "list", false);
    }

    function ageShort(ts) {
        const ms = (ts > 0 && ts < 1e12) ? ts * 1000 : (ts || 0);
        if (!ms) return "";
        const diff = Math.max(0, Date.now() - ms);
        const h = Math.floor(diff / 3600000);
        if (h < 24) return "today";
        return `day ${Math.floor(h / 24) + 1}`;
    }

    function agentLabel(id) {
        return ({ claude: "Claude Code", codex: "Codex", antigravity: "Antigravity", opencode: "OpenCode", pi: "Pi" })[id] ?? (id || "Assistant");
    }

    function timeLabel(ts) {
        const ms = (ts > 0 && ts < 1e12) ? ts * 1000 : (ts || 0);
        if (!ms) return "";
        const d = new Date(ms);
        const now = new Date();
        const sameDay = d.getFullYear() === now.getFullYear() && d.getMonth() === now.getMonth() && d.getDate() === now.getDate();
        return sameDay ? Qt.formatDateTime(d, "HH:mm") : Qt.formatDateTime(d, "MMM d");
    }

    function dayBucketOf(ts) {
        const ms = (ts > 0 && ts < 1e12) ? ts * 1000 : (ts || 0);
        if (!ms) return "Earlier";
        const d = new Date(ms);
        const now = new Date();
        const startOfToday = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
        const startOfDay = new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
        const diffDays = Math.round((startOfToday - startOfDay) / 86400000);
        if (diffDays <= 0) return "Today";
        if (diffDays === 1) return "Yesterday";
        if (diffDays < 7) return "Earlier this week";
        return Qt.formatDate(d, "MMMM yyyy");
    }

    function recordActorOf(entry) {
        const k = String(entry?.kind ?? "");
        if (k === "stop_all_tasks" || k === "outbox_approve" || k === "outbox_discard" || k === "memory_set" || k === "memory_delete" || k === "task_delete")
            return "You";
        if (k === "outbox_hold" || k === "tier3_always_refused")
            return "Safety";
        if (k === "routine_trigger")
            return entry?.detail?.agent ? view.agentLabel(entry.detail.agent) : "Schedule";
        const matchedTask = (view.model?.tasks ?? []).find(t => t && t.id === entry?.id);
        if (matchedTask?.agent) return view.agentLabel(matchedTask.agent);
        return "Assistant";
    }

    function recordWords(entry) {
        const k = String(entry?.kind ?? "");
        const d = entry?.detail ?? ({});
        const matchedTask = (view.model?.tasks ?? []).find(t => t && t.id === entry?.id);
        const taskName = String(d.title ?? matchedTask?.title ?? "").trim();
        const rawReason = String(d.reason ?? "").replace(/^Paused\s*·\s*/i, "").replace(/Stopped by user/i, "Stopped by you").trim();
        if (k === "task_create") return `Started “${taskName || "task"}”`;
        if (k === "task_delete") return d.routine ? `Removed routine “${taskName || "routine"}”` : `Removed “${taskName || "task"}”`;
        if (k === "routine_trigger") return `Ran routine “${taskName || "routine"}”`;
        if (k === "files_apply_batch") return `Moved files (${d.count ?? "files"})`;
        if (k === "task_session_sync") {
            const st = String(d.to_state ?? "updated");
            const verb = st === "done" ? "Finished" : st === "failed" ? "Could not finish" : st === "paused" ? "Paused" : "Updated";
            const named = taskName.length > 0 ? `${verb} “${taskName}”` : verb;
            const fc = Number(d.files_changed ?? 0);
            if (st === "paused" && rawReason.length > 0) return `${named}  ·  ${rawReason}`;
            return fc > 0 ? `${named}  ·  ${fc} file${fc === 1 ? "" : "s"} changed` : named;
        }
        if (k === "task_update") {
            const st = String(d.to_state ?? "");
            if (st === "paused") {
                const base = taskName.length > 0 ? `Paused “${taskName}”` : "Paused task";
                return rawReason.length > 0 ? `${base}  ·  ${rawReason}` : base;
            }
            if (st === "stopped") return taskName.length > 0 ? `Stopped “${taskName}”` : "Stopped task";
            if (st === "done") return taskName.length > 0 ? `Completed “${taskName}”` : "Completed task";
            if (st === "working") return taskName.length > 0 ? `Resumed “${taskName}”` : "Resumed task";
            return taskName.length > 0 ? `Updated “${taskName}”` : "Updated task";
        }
        if (k === "task_classify") return taskName.length > 0 ? `Moved “${taskName}” to ${d.to_kind === "project" ? "Projects" : "Assistant"}` : "Moved task";
        if (k === "stop_all_tasks") return `Stopped everything (${d.stopped_tasks ?? 0} task${(d.stopped_tasks ?? 0) === 1 ? "" : "s"})`;
        if (k === "outbox_hold") return `Held “${taskName || "action"}” for your yes`;
        if (k === "outbox_approve") return "Approved once";
        if (k === "outbox_discard") return "Cancelled before sending";
        if (k === "memory_set") return d.enabled === false ? "Paused a rule in Memory" : "Saved a rule to Memory";
        if (k === "memory_delete") return "Removed a rule from Memory";
        if (k === "tier3_always_refused") return "Blocked automatic approval on permanent action";
        return k.replace(/_/g, " ");
    }

    function exportSystemLogText() {
        return view.cleanRecordEntries.slice(0, 80).map(e => {
            const ts = Number(e.ts || e.at || 0);
            const when = ts > 0 ? Qt.formatDateTime(new Date(ts), "yyyy-MM-dd HH:mm") : "";
            return `[${when}] (${view.recordActorOf(e)}) ${view.recordWords(e)}`;
        }).join("\n");
    }

    onPlaceChanged: {
        view.closePopovers();
        view.confirmRemoveRoutine = false;
        if (view.place !== "routines" && view.autoDrillOpen) {
            if (view.hasUnsavedRoutineEdits) {
                if (view.model) view.model.notice("Your unsaved routine draft is kept in Routines.");
            } else {
                view.autoDrillOpen = false;
            }
        }
        if (view.place !== "memory") {
            if (view.hasUnsavedMemoryEdits) {
                if (view.model) view.model.notice("Your unsaved Memory edit is kept.");
            } else {
                view.closeMemoryDrill();
                view.importingMemory = false;
                view.addingMemory = false;
            }
        }
        if (view.model && view.model.openTaskId.length > 0) view.model.closeTaskView();
        if ((view.place === "earlier" && view.earlierTab === "record") && view.model)
            view.model.refreshRecord();
    }
    onEarlierTabChanged: {
        if (view.earlierTab === "record" && view.model) view.model.refreshRecord();
    }
    onActivityDrawerOpenChanged: {
        if (view.activityDrawerOpen && view.model) view.model.refreshRecord();
    }

    Shortcut {
        sequence: "Ctrl+Shift+F"
        enabled: view.visible && view.canvasOpen && !view.overlaySidePanel
        onActivated: view.toggleCanvasExpanded()
    }

    Keys.onPressed: event => {
        if ((event.modifiers & Qt.ControlModifier) && (event.modifiers & Qt.ShiftModifier) && event.key === Qt.Key_F) {
            if (view.canvasOpen && !view.overlaySidePanel) {
                view.toggleCanvasExpanded();
                event.accepted = true;
                return;
            }
        }
        if ((event.modifiers & Qt.ControlModifier) && !(event.modifiers & Qt.ShiftModifier) && event.key === Qt.Key_K) {
            if (view.focusExpanded) {
                view.floatingDrawerOpen = !view.floatingDrawerOpen;
                event.accepted = true;
                return;
            }
        }
        if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_Period) {
            view.jumpNextNeedingYou();
            event.accepted = true;
            return;
        }
        if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_Z && !(event.modifiers & Qt.ShiftModifier)) {
            if ((!askInput.activeFocus || askInput.text.length === 0) && (!floatingAskInput.activeFocus || floatingAskInput.text.length === 0)) {
                if (view.model && (view.model.unifiedUndoStack?.length ?? 0) > 0) {
                    view.model.triggerUnifiedUndo();
                    event.accepted = true;
                    return;
                }
            }
        }
    }

    function dismissActiveOutboxByKey() {
        return activeOutboxCard.visible && activeOutboxCard.key("esc");
    }

    Keys.onEscapePressed: event => {
        if (view.aiPopoverOpen || view.objBusOpen || view.scopeMenuOpen || view.scheduleMenuOpen) {
            view.closePopovers();
            event.accepted = true;
            return;
        }
        if (view.focusExpanded && view.floatingDrawerOpen) {
            view.floatingDrawerOpen = false;
            floatingAskInput.forceActiveFocus();
            event.accepted = true;
            return;
        }
        if (view.focusExpanded) {
            if (sidePanelLoader.active && sidePanelLoader.item
                    && typeof sidePanelLoader.item.handleEscape === "function"
                    && sidePanelLoader.item.handleEscape()) {
                event.accepted = true;
                return;
            }
            view.canvasExpanded = false;
            view.floatingDrawerOpen = false;
            askInput.forceActiveFocus();
            event.accepted = true;
            return;
        }
        if (view.activityDrawerOpen) {
            view.activityDrawerOpen = false;
            event.accepted = true;
            return;
        }
        if (view.outboxProofOpen) {
            view.outboxProofOpen = false;
            event.accepted = true;
            return;
        }
        if (view.addingMemory) {
            view.addingMemory = false;
            event.accepted = true;
            return;
        }
        if (view.importingMemory) {
            view.importingMemory = false;
            event.accepted = true;
            return;
        }
        if (firstRunPanel.setupExpanded) {
            firstRunPanel.setupExpanded = false;
            event.accepted = true;
            return;
        }
        if (view.confirmRemoveRoutine) {
            view.confirmRemoveRoutine = false;
            event.accepted = true;
            return;
        }
        if (view.scheduleMenuOpen) {
            view.scheduleMenuOpen = false;
            event.accepted = true;
            return;
        }
        if (view.autoDrillOpen) {
            view.autoDrillOpen = false;
            event.accepted = true;
            return;
        }
        if (view.inspectingMemoryId.length > 0) {
            view.closeMemoryDrill();
            event.accepted = true;
            return;
        }
        if (sidePanelLoader.active && sidePanelLoader.item) {
            if (typeof sidePanelLoader.item.handleEscape === "function" && sidePanelLoader.item.handleEscape()) {
                event.accepted = true;
                return;
            }
            if (view.model && (view.model.panelBackStack?.length ?? 0) > 0 && view.model.panelGoBack()) {
                event.accepted = true;
                return;
            }
            if (view.model?.panelView) {
                view.model.closePanel(false);
                event.accepted = true;
                return;
            }
        }
        if (view.inTaskView && view.model) {
            view.model.closeTaskView();
            event.accepted = true;
            return;
        }
        if (view.model?.quickReply) {
            view.model.dismissQuickReply();
            event.accepted = true;
            return;
        }
        if (view.model?.continuingTask) {
            view.model.continuingTask = null;
            event.accepted = true;
            return;
        }
        event.accepted = false;
    }

    Connections {
        target: view.model
        function onOutboxActionFailed(id) {
            if ((activeOutboxCard.item?.id ?? "") === id)
                activeOutboxCard.sent = false;
        }
        function onAutomationDraftReady(draft) {
            if (draft) view.openAutomationDrill(draft);
        }
    }

    // Anchor-based split/overlay workspace host (side-by-side when wide, clean overlay when width < 960)
    Item {
        anchors.fill: parent

        // ── Main Plane 0 Raised Work Sheet (visibly lifted over Plane -1 bed on Moss & Dusk, 8px sheetGap in split view) ──
        Item {
            id: centerSheet
            visible: !(view.overlaySidePanel && sidePanelLoader.active) && !view.focusExpanded
            readonly property bool splitCompanionDock: !view.inTaskView && view.place === "today"
                && view.canvasOpen && !view.overlaySidePanel
                && !todayBody.hasProg && !todayBody.hasBack
                && (view.model?.needsYouItems?.length ?? 0) === 0
                && !todayBody.hasMoments
                && !(view.model?.quickReply)
            readonly property bool focalCenter: !view.inTaskView && view.place === "today"
                && !view.canvasOpen
                && !todayBody.hasProg && !todayBody.hasBack
                && (view.model?.needsYouItems?.length ?? 0) === 0
                && (view.model?.pinnedDocs?.length ?? 0) === 0
                && !todayBody.hasMoments
                && !(view.model?.quickReply)
            anchors {
                left: parent.left
                top: parent.top
                bottom: parent.bottom
                right: (!view.overlaySidePanel && sidePanelLoader.active) ? sidePanelLoader.left : parent.right
                rightMargin: (!view.overlaySidePanel && sidePanelLoader.active) ? S.DS.sheetGap : 0
            }
            clip: true

            // Raised warm mineral-stone work sheet (lifted cleanly above recessed bed on Moss & Dusk)
            S.MaterialSurface {
                anchors.fill: parent
                radius: S.DS.rPanel
                role: 1
                fillColor: Qt.rgba(view.liftedSheetTone.r, view.liftedSheetTone.g, view.liftedSheetTone.b, 0.97)
                edgeColor: "transparent"
            }

            ColumnLayout {
                anchors.fill: parent
                spacing: 0

                // Single-Tier 52px Contextual Header (baseline-aligned with Plane -1 sidebar header)
                Item {
                    Layout.fillWidth: true
                    implicitHeight: 52

                    RowLayout {
                        anchors { fill: parent; leftMargin: 20; rightMargin: 20 }
                        spacing: 8

                        S.TButton {
                            visible: view.inTaskView || view.autoDrillOpen
                            icon: "arrow_back"
                            text: view.autoDrillOpen ? "Routines" : view.backLabel
                            variant: "word"
                            compact: true
                            onClicked: {
                                if (view.autoDrillOpen) view.autoDrillOpen = false;
                                else if (view.model) view.model.closeTaskView();
                            }
                        }

                        S.TText {
                            visible: view.headerTitleText.length > 0
                            Layout.fillWidth: true
                            Layout.minimumWidth: 60
                            text: view.headerTitleText
                            role: "section"
                            size: 15
                            wght: 600
                            ink: "main"
                            elide: Text.ElideRight
                        }

                        S.TText {
                            visible: !view.narrowHeader && view.headerSubText.length > 0
                            Layout.fillWidth: false
                            Layout.maximumWidth: 220
                            text: view.headerSubText
                            role: "meta"
                            size: 13
                            ink: "meta"
                            elide: Text.ElideRight
                        }

                        // Turn any completed/active conversation into a reusable routine
                        S.TButton {
                            visible: view.inTaskView && !!view.model?.openTask?.id && !view.model?.openTask?.routine
                            icon: "bolt"
                            text: "Save routine"
                            variant: "word"
                            compact: true
                            tooltip: "Turn this into a routine that runs by itself"
                            onClicked: view.compileTaskToAutomation(view.model.openTask)
                        }

                        // Side view toggle (shown only on Desk / active threads / when already open; distinct icon from sidebar toggle)
                        S.TButton {
                            visible: view.inTaskView || view.place === "today" || view.canvasOpen
                            icon: "vertical_split"
                            text: view.canvasOpen ? "Hide view" : "Side view"
                            variant: view.canvasOpen ? "subtle" : "word"
                            compact: true
                            tooltip: "Toggle side view"
                            onClicked: view.toggleCanvasWorkspace()
                        }

                        // Slide-over Recent activity & Put back drawer
                        S.TButton {
                            text: (view.model?.unifiedUndoStack?.length ?? 0) > 0
                                ? `Recent activity (${view.model.unifiedUndoStack.length})`
                                : "Recent activity"
                            variant: view.activityDrawerOpen ? "subtle" : "word"
                            compact: true
                            tooltip: "Recent activity & Put back"
                            onClicked: view.activityDrawerOpen = !view.activityDrawerOpen
                        }
                    }
                }

                // Hoisted offline / reconnecting banner — visible across Desk, Task view, Routines, Memory, Apps, and Earlier
                Item {
                    id: assistantOfflineBanner
                    objectName: "assistantOfflineBanner"
                    visible: !(view.model?.online ?? true) || !(view.model?.connected ?? false)
                    Layout.fillWidth: true
                    Layout.maximumWidth: 740
                    Layout.alignment: Qt.AlignHCenter
                    Layout.leftMargin: 24
                    Layout.rightMargin: 24
                    Layout.bottomMargin: 6
                    implicitHeight: hoistedOffLbl.implicitHeight + 14

                    S.MaterialSurface {
                        anchors.fill: parent
                        radius: S.DS.rControl
                        role: 1
                        fillColor: S.DS.washTray
                        edgeColor: "transparent"
                    }

                    S.TText {
                        id: hoistedOffLbl
                        objectName: "assistantOfflineBannerText"
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 12 }
                        text: !(view.model?.online ?? true)
                            ? "Offline — Desk, Routines, Earlier, Memory, and document tools still work here."
                            : "Reconnecting to local service — past results and Memory stay readable."
                        role: "meta"; size: 13; ink: "sec"
                        wrapMode: Text.Wrap
                    }
                }

                // Hoisted quiet status notice banner — visible across Desk, Task view, Routines, Memory, and Apps
                // Suppressed only when an inline notice on the current surface already displays the exact same sentence (P1-2).
                Item {
                    id: assistantStatusBanner
                    objectName: "assistantStatusBanner"
                    readonly property bool statusCoveredInline: {
                        const note = String(view.model?.statusNote ?? "").trim();
                        if (!note.length) return false;
                        if (!view.inTaskView && view.place === "today" && activeOutboxCard.visible
                                && activeOutboxCard.driftWarning.length > 0 && activeOutboxCard.driftWarning === note)
                            return true;
                        if (view.inTaskView && taskViewLoader.active && taskViewLoader.item) {
                            const needs = view.model?.needsYouItems ?? [];
                            const tid = String(view.model?.openTaskId ?? "");
                            const matchedNeed = needs.find(n => n && (!tid.length || n.task_id === tid || n.taskId === tid));
                            const dw = matchedNeed ? String(view.model?.driftedOutbox?.[String(matchedNeed.id ?? "")]?.message ?? "") : "";
                            if (dw.length > 0 && dw === note) return true;
                        }
                        if (!view.inTaskView && view.place === "memory") {
                            if (view.addingMemory && view.addMemoryError.length > 0 && view.addMemoryError === note) return true;
                            if (view.inspectingMemoryId.length > 0 && view.editMemoryError.length > 0 && view.editMemoryError === note) return true;
                            if (view.importingMemory && view.importMemoryError.length > 0 && view.importMemoryError === note) return true;
                        }
                        return false;
                    }
                    visible: (view.model?.statusNote ?? "").length > 0 && !assistantStatusBanner.statusCoveredInline
                    Layout.fillWidth: true
                    Layout.maximumWidth: 740
                    Layout.alignment: Qt.AlignHCenter
                    Layout.leftMargin: 24
                    Layout.rightMargin: 24
                    Layout.bottomMargin: 6
                    implicitHeight: hoistedStatusRow.implicitHeight + 14

                    S.MaterialSurface {
                        anchors.fill: parent
                        radius: S.DS.rControl
                        role: 1
                        fillColor: S.DS.washActive
                        edgeColor: "transparent"
                    }

                    RowLayout {
                        id: hoistedStatusRow
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 10 }
                        spacing: 10

                        S.TText {
                            objectName: "assistantStatusBannerText"
                            Layout.fillWidth: true
                            text: view.model?.statusNote ?? ""
                            textFormat: Text.PlainText
                            role: "row"; size: 13; wght: 500; ink: "main"
                            wrapMode: Text.Wrap
                        }

                        S.TButton {
                            visible: (view.model?.unifiedUndoStack?.length ?? 0) > 0
                            text: "Put back"
                            variant: "subtle"
                            compact: true
                            onClicked: if (view.model) view.model.triggerUnifiedUndo()
                        }
                    }
                }

                // Top flexible focal spacer (centers empty Desk; pushes split-view context + prompts down to dock cleanly right above Composer with zero void!)
                Item {
                    visible: centerSheet.focalCenter || centerSheet.splitCompanionDock
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumHeight: 8
                }

                // Scrollable Main Content Body
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: !centerSheet.focalCenter && !centerSheet.splitCompanionDock
                    Layout.preferredHeight: (centerSheet.focalCenter || centerSheet.splitCompanionDock)
                        ? Math.min(Math.max(120, centerSheet.height - 52 - composerShell.implicitHeight - 36), mainCol.implicitHeight + 12)
                        : -1

                    Flickable {
                        id: scroller
                        anchors.fill: parent
                        contentWidth: width
                        contentHeight: mainCol.implicitHeight + (centerSheet.focalCenter ? 8 : 28)
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        ScrollBar.vertical: StyledScrollBar {}

                        ColumnLayout {
                            id: mainCol
                            width: scroller.width
                            spacing: 0

                            // ── 1. IN-PLACE TASK DETAIL VIEW (lazy-loaded on openTask; unmounts when floating drawer hosts it so never duplicated) ──
                            Loader {
                                id: taskViewLoader
                                visible: view.inTaskView && !(view.focusExpanded && view.floatingDrawerOpen)
                                active: view.inTaskView && !(view.focusExpanded && view.floatingDrawerOpen)
                                Layout.fillWidth: true
                                source: "assistant/AssistantTaskView.qml"
                                onLoaded: {
                                    item.model = Qt.binding(() => view.model);
                                    item.task = Qt.binding(() => view.model?.openTask ?? null);
                                    item.backLabel = Qt.binding(() => view.backLabel);
                                    item.showHeader = false;
                                    item.backRequested.connect(() => { if (view.model) view.model.closeTaskView(); });
                                    item.openInProjects.connect(sid => view.openSessionInProjects(sid));
                                    item.routineRequested.connect(task => view.openAutomationDrill(task));
                                    item.automationRequested.connect(task => view.compileTaskToAutomation(task));
                                }
                            }

                            // ── 2. DESK (place === "today") ──
                            ColumnLayout {
                                id: todayBody
                                readonly property var dismissed: view.model?.dismissedTodayIds ?? ({})
                                readonly property var filteredProg: (view.model?.inProgressTasks ?? []).filter(t => t && (!dismissed[t.id] || t.state === "working" || t.state === "needs_you"))
                                readonly property var filteredBack: {
                                    const qrId = (!view.inTaskView && view.model?.quickReply?.taskId) ? view.model.quickReply.taskId : "";
                                    return (view.model?.cameBackTasks ?? []).filter(t => t && t.id !== qrId && !dismissed[t.id]);
                                }
                                readonly property var todayOngoing: {
                                    const progIds = {};
                                    for (const p of (view.model?.inProgressTasks ?? [])) progIds[p.id] = true;
                                    return (view.model?.ongoingTasks ?? []).filter(t => !progIds[t.id]).slice(0, 4);
                                }
                                readonly property bool hasProg: filteredProg.length > 0
                                readonly property int runningCount: filteredProg.filter(t => t && t.state === "working").length
                                readonly property bool hasBack: filteredBack.length > 0
                                readonly property bool hasOng: todayOngoing.length > 0
                                readonly property var failedRoutines: (view.model?.routineTasks ?? []).filter(r => r && r.state === "failed")
                                readonly property bool showWebMoment: (view.model?.webSources?.length ?? 0) > 0
                                    && !(view.canvasOpen && String(view.model?.panelView?.kind ?? "") === "web")
                                readonly property var visibleOrigins: {
                                    const openPath = view.canvasOpen ? String(view.model?.panelView?.path ?? "") : "";
                                    return view.recentOrigins.filter(o => o && (!openPath.length || o.path !== openPath));
                                }
                                readonly property bool hasMoments: visibleOrigins.length > 0 || showWebMoment || failedRoutines.length > 0

                                visible: !view.inTaskView && view.place === "today"
                                Layout.fillWidth: true
                                Layout.maximumWidth: 740
                                Layout.alignment: Qt.AlignHCenter
                                Layout.leftMargin: 24
                                Layout.rightMargin: 24
                                Layout.topMargin: centerSheet.focalCenter ? 4 : 10
                                spacing: 18

                                // Greeting + Next needing you (hidden whenever Side View is open)
                                RowLayout {
                                    visible: !view.canvasOpen
                                    Layout.fillWidth: true
                                    spacing: 12

                                    S.TText {
                                        Layout.fillWidth: true
                                        text: view.greetingText
                                        role: "display"
                                        size: 24
                                        wght: 560
                                        ink: "main"
                                    }

                                    S.TButton {
                                        visible: (view.model?.needsYouItems?.length ?? 0) > 1
                                        text: `${view.model?.needsYouItems?.length ?? 0} waiting  ↓`
                                        variant: "subtle"
                                        compact: true
                                        onClicked: view.jumpNextNeedingYou()
                                    }
                                }

                                // Needs-You Band: Wave 0 QuestionCard + OutboxCard + L2 Inspect Proof & Scope Safety Ledger
                                QuestionCard {
                                    id: activeQuestionCard
                                    readonly property var curItem: (view.model?.needsYouItems ?? [])[view.clampedNeedIndex] ?? ({})
                                    visible: (view.model?.needsYouItems?.length ?? 0) > 0 && curItem.isQuestion === true
                                    Layout.fillWidth: true
                                    pending: curItem.pending ?? ({})
                                    agentName: view.model?.activeAgentName ?? "Assistant"
                                    onAnswered: input => {
                                        if (view.model && activeQuestionCard.curItem) view.model.answerNeed(activeQuestionCard.curItem, true, input);
                                    }
                                    onSkipped: {
                                        if (view.model && activeQuestionCard.curItem) view.model.answerNeed(activeQuestionCard.curItem, false);
                                    }
                                }

                                // Unified single-block approval card (header + To -> editable message -> bright warning -> buttons at bottom)
                                OutboxCard {
                                    id: activeOutboxCard
                                    readonly property var curOutbox: (view.model?.needsYouItems ?? [])[view.clampedNeedIndex] ?? ({})
                                    visible: (view.model?.needsYouItems?.length ?? 0) > 0 && !activeQuestionCard.visible
                                    Layout.fillWidth: true
                                    item: curOutbox
                                    slipOpen: view.outboxProofOpen
                                    draftText: view.outboxDraftEdit
                                    stackIndex: view.clampedNeedIndex
                                    stackTotal: view.model?.needsYouItems?.length ?? 0
                                    nextTitle: {
                                        const list = view.model?.needsYouItems ?? [];
                                        if (list.length <= 1) return "";
                                        const ni = (view.clampedNeedIndex + 1) % list.length;
                                        return String(list[ni]?.title ?? "");
                                    }
                                    onStepRequested: delta => {
                                        const n = view.model?.needsYouItems?.length ?? 0;
                                        if (n > 1) view.needIndex = Math.max(0, Math.min(n - 1, view.clampedNeedIndex + delta));
                                    }
                                    onToggleSlipRequested: {
                                        view.outboxProofOpen = !view.outboxProofOpen;
                                        if (view.outboxProofOpen) view.syncOutboxDraft();
                                    }
                                    onDraftEdited: txt => view.outboxDraftEdit = txt
                                    driftWarning: String(view.model?.driftedOutbox?.[view.curOutboxKey]?.message ?? "")
                                    driftTargetPath: String(view.model?.driftedOutbox?.[view.curOutboxKey]?.target_path ?? "")
                                    driftMissing: Boolean(view.model?.driftedOutbox?.[view.curOutboxKey]?.missing)
                                    onReviewDriftTarget: path => {
                                        if (view.model && path.length > 0)
                                            view.model.openPanelDocument(path, path.split("/").pop() || "Updated file", 0, false);
                                    }
                                    onApproved: id => {
                                        const cur = (view.model?.needsYouItems ?? [])[view.clampedNeedIndex];
                                        if (view.model && cur) view.model.answerNeed(cur, true, view.outboxDraftEdit, false);
                                    }
                                    onApprovedForTask: id => {
                                        const cur = (view.model?.needsYouItems ?? [])[view.clampedNeedIndex];
                                        if (view.model && cur) view.model.answerNeed(cur, true, { scope: "task" }, false);
                                    }
                                    onForceApproved: id => {
                                        const cur = (view.model?.needsYouItems ?? [])[view.clampedNeedIndex];
                                        if (view.model && cur) view.model.answerNeed(cur, true, view.outboxDraftEdit, true);
                                    }
                                    onDiscarded: id => {
                                        const cur = (view.model?.needsYouItems ?? [])[view.clampedNeedIndex];
                                        if (view.model && cur) view.model.answerNeed(cur, false);
                                    }
                                }

                                // Live Computer Moments (Real downloads, screenshots, web pages & alerts)
                                ColumnLayout {
                                    visible: todayBody.hasMoments
                                    Layout.fillWidth: true
                                    spacing: 6

                                    RowLayout {
                                        Layout.fillWidth: true
                                        S.TText { text: "On your computer right now"; role: "meta"; size: 13; wght: 560; ink: "meta" }
                                        Item { Layout.fillWidth: true }
                                        S.TText { text: "Click to open"; role: "meta"; size: 13; ink: "faint" }
                                    }

                                    Item {
                                        Layout.fillWidth: true
                                        implicitHeight: momentsListCol.implicitHeight + 10

                                        S.MaterialSurface {
                                            anchors.fill: parent
                                            radius: S.DS.rGroup
                                            role: 1
                                            fillColor: S.DS.washTray
                                            edgeColor: "transparent"
                                        }

                                        ColumnLayout {
                                            id: momentsListCol
                                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 5; rightMargin: 5 }
                                            spacing: 2

                                            // Active saved web pages moment (hidden whenever Web side view is already open)
                                            Item {
                                                visible: todayBody.showWebMoment
                                                Layout.fillWidth: true
                                                implicitHeight: 50
                                                activeFocusOnTab: true
                                                Keys.onReturnPressed: if (view.model && (view.model.webSources ?? []).length > 0) view.model.openPanelWeb(view.model.webSources[0], false)
                                                Keys.onSpacePressed: if (view.model && (view.model.webSources ?? []).length > 0) view.model.openPanelWeb(view.model.webSources[0], false)

                                                S.MaterialSurface {
                                                    anchors.fill: parent
                                                    radius: S.DS.rControl
                                                    role: 1
                                                    fillColor: S.DS.washHover
                                                    edgeColor: "transparent"
                                                    opacity: webMomMa.containsMouse ? 0.9 : 0.0
                                                    Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                                                }

                                                RowLayout {
                                                    anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                                                    spacing: 10
                                                    S.TGlyph { text: "public"; size: 18; ink: "agent" }
                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 1
                                                        S.TText {
                                                            Layout.fillWidth: true
                                                            text: `${view.model?.webSources?.length ?? 0} web page${(view.model?.webSources?.length ?? 0) === 1 ? "" : "s"} collected`
                                                            role: "row"; size: 13; wght: 530; ink: "main"; elide: Text.ElideRight
                                                        }
                                                        S.TText {
                                                            Layout.fillWidth: true
                                                            text: String((view.model?.webSources ?? [])[0]?.title || (view.model?.webSources ?? [])[0]?.domain || "Saved pages & tables ready")
                                                            role: "meta"; size: 13; ink: "meta"; elide: Text.ElideRight
                                                        }
                                                    }
                                                    S.TText { text: "Open ›"; role: "meta"; size: 13; ink: "accent" }
                                                }

                                                MouseArea {
                                                    id: webMomMa
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: {
                                                        if (view.model && (view.model.webSources ?? []).length > 0)
                                                            view.model.openPanelWeb(view.model.webSources[0], false);
                                                    }
                                                }
                                            }

                                            // Failed automation alerts
                                            Repeater {
                                                model: todayBody.failedRoutines.slice(0, 2)
                                                delegate: Item {
                                                    id: failAutoRow
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    implicitHeight: 50
                                                    activeFocusOnTab: true
                                                    Keys.onReturnPressed: view.openAutomationDrill(failAutoRow.modelData)
                                                    Keys.onSpacePressed: view.openAutomationDrill(failAutoRow.modelData)

                                                    S.MaterialSurface {
                                                        anchors.fill: parent
                                                        radius: S.DS.rControl
                                                        role: 1
                                                        fillColor: S.DS.washHover
                                                        edgeColor: "transparent"
                                                        opacity: faMa.containsMouse ? 0.9 : 0.0
                                                        Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                                                    }

                                                    RowLayout {
                                                        anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                                                        spacing: 10
                                                        S.TGlyph { text: "warning"; size: 18; ink: "risk" }
                                                        ColumnLayout {
                                                            Layout.fillWidth: true
                                                            spacing: 1
                                                            S.TText { Layout.fillWidth: true; text: failAutoRow.modelData.title ?? "Routine alert"; role: "row"; size: 13; wght: 530; ink: "main"; elide: Text.ElideRight }
                                                            S.TText { Layout.fillWidth: true; text: failAutoRow.modelData.reason || "Needs attention · local files untouched"; role: "meta"; size: 13; ink: "risk"; elide: Text.ElideRight }
                                                        }
                                                        S.TText { text: "Edit"; role: "meta"; size: 13; ink: "sec" }
                                                    }

                                                    MouseArea {
                                                        id: faMa
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: view.openAutomationDrill(failAutoRow.modelData)
                                                    }
                                                }
                                            }

                                            // Recent real Origins items (downloads / screenshots — excluding file already open in Side View)
                                            Repeater {
                                                model: todayBody.visibleOrigins.slice(0, 3)
                                                delegate: Item {
                                                    id: origRow
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    implicitHeight: 50

                                                    S.MaterialSurface {
                                                        anchors.fill: parent
                                                        radius: S.DS.rControl
                                                        role: 1
                                                        fillColor: S.DS.washHover
                                                        edgeColor: "transparent"
                                                        opacity: origMa.containsMouse ? 0.9 : 0.0
                                                        Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                                                    }

                                                    RowLayout {
                                                        anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                                                        spacing: 10
                                                        S.TGlyph {
                                                            text: origRow.modelData.kind === "screenshot" ? "screenshot_monitor"
                                                                : /\.pdf$/i.test(origRow.modelData.name) ? "picture_as_pdf"
                                                                : "folder_open"
                                                            size: 18
                                                            ink: "accent"
                                                        }
                                                        ColumnLayout {
                                                            Layout.fillWidth: true
                                                            spacing: 1
                                                            S.TText { Layout.fillWidth: true; text: origRow.modelData.name; role: "row"; size: 13; wght: 530; ink: "main"; elide: Text.ElideMiddle }
                                                            S.TText { Layout.fillWidth: true; text: origRow.modelData.line || origRow.modelData.path; role: "meta"; size: 13; ink: "meta"; elide: Text.ElideRight }
                                                        }
                                                        S.TText { text: "Open ›"; role: "meta"; size: 13; ink: "sec" }
                                                    }

                                                    MouseArea {
                                                        id: origMa
                                                        anchors.fill: parent
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: {
                                                            if (!view.model) return;
                                                            const p = origRow.modelData.path;
                                                            if (/\.pdf$/i.test(p)) view.model.openPanelPdf(p, origRow.modelData.name, 1, false);
                                                            else if (view.model.isImagePath(p)) view.model.openPanelFromSpec({ kind: "image", path: p, title: origRow.modelData.name }, "", false);
                                                            else view.model.openPanelDocument(p, origRow.modelData.name, 0, false);
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // Pinned documents directly on the raised work sheet (click opens in Document Studio, hover × unpins, honest missing state)
                                ColumnLayout {
                                    id: deskPinnedSection
                                    objectName: "deskPinnedSection"
                                    visible: !view.canvasOpen && (view.model?.pinnedDocs?.length ?? 0) > 0
                                    Layout.fillWidth: true
                                    spacing: 6

                                    S.TText { text: "Pinned"; role: "meta"; size: 13; wght: 560; ink: "meta" }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 2

                                        Repeater {
                                            model: view.model?.pinnedDocs ?? []
                                            delegate: Item {
                                                id: pinRow
                                                required property var modelData
                                                readonly property bool isMissing: pinRow.modelData?.missing === true
                                                readonly property string folderHint: {
                                                    const parts = String(pinRow.modelData?.path ?? "").split("/").filter(Boolean);
                                                    return parts.length >= 2 ? parts[parts.length - 2] : "";
                                                }
                                                Layout.fillWidth: true
                                                implicitHeight: 44
                                                activeFocusOnTab: true
                                                Keys.onReturnPressed: if (view.model) view.model.openPinnedDocument(pinRow.modelData)
                                                Keys.onSpacePressed: if (view.model) view.model.openPinnedDocument(pinRow.modelData)

                                                S.MaterialSurface {
                                                    anchors.fill: parent
                                                    radius: S.DS.rControl
                                                    role: 1
                                                    fillColor: S.DS.washHover
                                                    edgeColor: "transparent"
                                                    opacity: (pinHover.hovered || pinRow.activeFocus) ? 0.9 : 0.0
                                                    Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                                                }
                                                HoverHandler { id: pinHover }

                                                RowLayout {
                                                    anchors { fill: parent; leftMargin: 8; rightMargin: 6 }
                                                    spacing: 10

                                                    S.TGlyph {
                                                        text: pinRow.isMissing ? "warning" : "description"
                                                        size: 16
                                                        color: pinRow.isMissing ? view.inkRiskHi : S.DS.accent
                                                    }

                                                    S.TText {
                                                        Layout.fillWidth: true
                                                        text: String(pinRow.modelData?.title || "Document")
                                                        textFormat: Text.PlainText
                                                        role: "row"; size: 13; wght: 520
                                                        ink: pinRow.isMissing ? "meta" : "main"
                                                        elide: Text.ElideRight
                                                    }

                                                    S.TText {
                                                        visible: pinRow.isMissing || pinRow.folderHint.length > 0
                                                        text: pinRow.isMissing ? "File moved or missing" : pinRow.folderHint
                                                        role: "meta"; size: 12
                                                        color: pinRow.isMissing ? view.inkRiskHi : S.DS.inkMeta
                                                    }

                                                    S.TButton {
                                                        objectName: "unpinDocBtn"
                                                        visible: pinHover.hovered || pinRow.activeFocus || pinRow.isMissing
                                                        icon: "close"
                                                        variant: "word"
                                                        compact: true
                                                        tooltip: "Unpin from Desk"
                                                        onClicked: if (view.model) view.model.unpinDocument(pinRow.modelData.path)
                                                    }
                                                }

                                                MouseArea {
                                                    anchors { left: parent.left; right: parent.right; top: parent.top; bottom: parent.bottom; rightMargin: 36 }
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: if (view.model) view.model.openPinnedDocument(pinRow.modelData)
                                                }
                                            }
                                        }
                                    }
                                }

                                // In Progress tasks (directly on work sheet — per-row quiet Stop; quiet "Stop all" ONLY when 2+ running)
                                ColumnLayout {
                                    visible: todayBody.hasProg
                                    Layout.fillWidth: true
                                    spacing: 6

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        S.TText { text: "In progress"; role: "meta"; size: 13; wght: 560; ink: "meta" }
                                        Item { Layout.fillWidth: true }
                                        S.TButton {
                                            objectName: "deskStopAllBtn"
                                            visible: todayBody.runningCount >= 2
                                            text: "Stop all"
                                            variant: "word"
                                            compact: true
                                            onClicked: if (view.model) view.model.stopAllRunningTasks()
                                        }
                                    }

                                    ColumnLayout {
                                        id: progListCol
                                        Layout.fillWidth: true
                                        spacing: 2

                                        Repeater {
                                            model: todayBody.filteredProg
                                            delegate: Item {
                                                id: progRow
                                                required property var modelData
                                                readonly property bool limitPaused: progRow.modelData.state === "paused" && /limit/i.test(String(progRow.modelData?.reason ?? ""))
                                                readonly property bool isRunning: progRow.modelData.state !== "paused"
                                                readonly property string stepText: progRow.limitPaused
                                                    ? String(progRow.modelData.reason ?? "Paused · usage limit").replace(/the agent reached its limit/i, "usage limit")
                                                    : (view.model ? view.model.liveStepOf(progRow.modelData, view.model.liveNow, view.model.clock) : "Working…")
                                                Layout.fillWidth: true
                                                implicitHeight: progInner.implicitHeight + 14
                                                activeFocusOnTab: true
                                                Keys.onReturnPressed: view.openTask(progRow.modelData)
                                                Keys.onSpacePressed: view.openTask(progRow.modelData)

                                                S.MaterialSurface {
                                                    anchors.fill: parent
                                                    radius: S.DS.rControl
                                                    role: 1
                                                    fillColor: S.DS.washHover
                                                    edgeColor: "transparent"
                                                    opacity: (progHover.hovered || progRow.activeFocus) ? 0.9 : 0.0
                                                    Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                                                }
                                                HoverHandler { id: progHover }

                                                RowLayout {
                                                    id: progInner
                                                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 8; rightMargin: 0 }
                                                    spacing: 10

                                                    Item {
                                                        Layout.preferredWidth: 16; Layout.preferredHeight: 16
                                                        S.TGlyph {
                                                            anchors.centerIn: parent
                                                            visible: progRow.isRunning
                                                            text: progRow.modelData.state === "needs_you" ? "notifications_active" : "progress_activity"
                                                            size: 16
                                                            ink: progRow.modelData.state === "needs_you" ? "accent" : "main"
                                                        }
                                                        S.TGlyph { anchors.centerIn: parent; visible: !progRow.isRunning; text: "pause"; size: 15; ink: "meta" }
                                                    }

                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 1
                                                        S.TText { Layout.fillWidth: true; text: progRow.modelData.title ?? "Working on a task"; role: "row"; size: 13; wght: 530; ink: "main"; elide: Text.ElideRight }
                                                        S.TText { Layout.fillWidth: true; text: progRow.stepText; role: "meta"; size: 13; ink: progRow.modelData.state === "needs_you" ? "accent" : "meta"; elide: Text.ElideRight }
                                                    }

                                                    S.TButton {
                                                        objectName: "taskRowStopBtn"
                                                        visible: progRow.modelData.state === "working"
                                                        text: "Stop"
                                                        variant: "word"
                                                        compact: true
                                                        onClicked: if (view.model) view.model.stopTask(progRow.modelData)
                                                    }

                                                    S.TButton {
                                                        readonly property string nextAg: view.model ? view.model.nextReadyAgentName(progRow.modelData?.agent) : ""
                                                        visible: progRow.limitPaused && nextAg.length > 0
                                                        text: `Switch to ${nextAg}`
                                                        variant: "subtle"
                                                        compact: true
                                                        onClicked: if (view.model) view.model.switchAgentForTask(progRow.modelData)
                                                    }

                                                    S.TButton {
                                                        visible: !progRow.isRunning && progHover.hovered
                                                        icon: "close"
                                                        variant: "word"
                                                        compact: true
                                                        tooltip: "Dismiss from Desk"
                                                        onClicked: if (view.model) view.model.dismissFromToday(progRow.modelData.id)
                                                    }
                                                }

                                                MouseArea {
                                                    anchors.fill: parent
                                                    z: -1
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: view.openTask(progRow.modelData)
                                                }
                                            }
                                        }
                                    }
                                }

                                // Finished tasks (renamed from "Came back", directly on work sheet, keyboard focusable)
                                ColumnLayout {
                                    visible: todayBody.hasBack
                                    Layout.fillWidth: true
                                    spacing: 6

                                    RowLayout {
                                        Layout.fillWidth: true
                                        S.TText { text: "Finished"; role: "meta"; size: 13; wght: 560; ink: "meta" }
                                        Item { Layout.fillWidth: true }
                                        S.TButton {
                                            visible: todayBody.filteredBack.length > 4
                                            text: view.foldedDone ? `Show ${todayBody.filteredBack.length - 4} more` : "Show fewer"
                                            variant: "word"
                                            compact: true
                                            onClicked: view.foldedDone = !view.foldedDone
                                        }
                                    }

                                    ColumnLayout {
                                        id: backListCol
                                        Layout.fillWidth: true
                                        spacing: 2

                                        Repeater {
                                            model: view.foldedDone ? todayBody.filteredBack.slice(0, 4) : todayBody.filteredBack
                                            delegate: Item {
                                                id: backRow
                                                required property var modelData
                                                readonly property bool isFail: backRow.modelData.state === "failed"
                                                readonly property bool isPending: backRow.modelData.confirmed === "requested"
                                                Layout.fillWidth: true
                                                implicitHeight: backInner.implicitHeight + 14
                                                activeFocusOnTab: true
                                                Keys.onReturnPressed: view.openTask(backRow.modelData)
                                                Keys.onSpacePressed: view.openTask(backRow.modelData)

                                                S.MaterialSurface {
                                                    anchors.fill: parent
                                                    radius: S.DS.rControl
                                                    role: 1
                                                    fillColor: S.DS.washHover
                                                    edgeColor: "transparent"
                                                    opacity: (backHover.hovered || backRow.activeFocus) ? 0.9 : 0.0
                                                    Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                                                }
                                                HoverHandler { id: backHover }

                                                RowLayout {
                                                    id: backInner
                                                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 8; rightMargin: 8 }
                                                    spacing: 10

                                                        S.TGlyph {
                                                            text: backRow.isFail ? "warning"
                                                                : backRow.isPending ? "schedule"
                                                                : backRow.modelData.state === "stopped" ? "stop"
                                                                : "check"
                                                            size: 16
                                                            color: backRow.isFail ? view.inkRiskHi
                                                                : backRow.isPending ? S.DS.accent
                                                                : view.inkSuccessHi
                                                        }

                                                        ColumnLayout {
                                                            Layout.fillWidth: true
                                                            spacing: 1
                                                            S.TText { Layout.fillWidth: true; text: backRow.modelData.title ?? ""; role: "row"; size: 13; wght: 520; ink: "main"; elide: Text.ElideRight }
                                                            S.TText {
                                                                Layout.fillWidth: true
                                                                text: {
                                                                    const raw = String(backRow.modelData.outcome || backRow.modelData.reason || "");
                                                                    if (raw.length > 0) return view.model ? view.model.cleanMarkdownPreview(raw) : raw;
                                                                    return backRow.modelData.undo_available === true ? "Completed · changes can be put back" : "Completed";
                                                                }
                                                                role: "meta"; size: 13
                                                                ink: backRow.isFail ? "risk" : "meta"
                                                                elide: Text.ElideRight
                                                            }
                                                        }

                                                        S.TButton {
                                                            visible: backRow.modelData.undo_available === true
                                                            text: "Put back"
                                                            variant: "subtle"
                                                            compact: true
                                                            onClicked: if (view.model) view.model.putBackTask(backRow.modelData)
                                                        }

                                                        S.TButton {
                                                            visible: backRow.modelData.undo_available !== true && backHover.hovered
                                                            icon: "close"
                                                            variant: "word"
                                                            compact: true
                                                            tooltip: "Dismiss from Desk"
                                                            onClicked: if (view.model) view.model.dismissFromToday(backRow.modelData.id)
                                                        }
                                                    }

                                                    MouseArea {
                                                        anchors.fill: parent
                                                        z: -1
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: view.openTask(backRow.modelData)
                                                    }
                                                }
                                            }
                                        }
                                    }

                                // Ongoing tasks (directly on work sheet, keyboard focusable, one trailing meta)
                                ColumnLayout {
                                    visible: todayBody.hasOng
                                    Layout.fillWidth: true
                                    spacing: 6

                                    S.TText { text: "Ongoing"; role: "meta"; size: 13; wght: 560; ink: "meta" }

                                    ColumnLayout {
                                        id: ongListCol
                                        Layout.fillWidth: true
                                        spacing: 2

                                        Repeater {
                                            model: todayBody.todayOngoing
                                            delegate: Item {
                                                id: ongLine
                                                required property var modelData
                                                Layout.fillWidth: true
                                                implicitHeight: 42
                                                activeFocusOnTab: true
                                                Keys.onReturnPressed: view.startContinuing(ongLine.modelData)
                                                Keys.onSpacePressed: view.startContinuing(ongLine.modelData)

                                                S.MaterialSurface {
                                                    anchors.fill: parent
                                                    radius: S.DS.rControl
                                                    role: 1
                                                    fillColor: S.DS.washHover
                                                    edgeColor: "transparent"
                                                    opacity: (ongHover.hovered || ongLine.activeFocus) ? 0.9 : 0.0
                                                    Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                                                }
                                                HoverHandler { id: ongHover }

                                                RowLayout {
                                                    anchors { fill: parent; leftMargin: 8; rightMargin: 10 }
                                                    spacing: 12
                                                    S.TText { Layout.preferredWidth: 180; text: ongLine.modelData.title ?? ""; role: "row"; size: 13; wght: 520; ink: "main"; elide: Text.ElideRight }
                                                    S.TText { Layout.fillWidth: true; text: ongLine.modelData.outcome || ongLine.modelData.reason || ""; role: "meta"; size: 13; ink: "meta"; elide: Text.ElideRight }
                                                    S.TText { text: `${ongLine.modelData.service || "Web"} · ${view.ageShort(ongLine.modelData.created_at)}`; role: "meta"; size: 13; tabular: true; ink: "meta" }
                                                }

                                                MouseArea {
                                                    anchors.fill: parent
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: view.startContinuing(ongLine.modelData)
                                                }
                                            }
                                        }
                                    }
                                }

                                // Genuine Assistant quick starts — lives ONLY on Desk home (zero OS shell toggle duplication!)
                                Flow {
                                    id: quickActionsBar
                                    visible: !view.canvasOpen
                                        && !todayBody.hasProg && !todayBody.hasBack
                                        && (view.model?.needsYouItems?.length ?? 0) === 0
                                    Layout.fillWidth: true
                                    spacing: 8

                                    S.TButton {
                                        icon: "edit_document"
                                        text: "New document"
                                        variant: "subtle"
                                        compact: true
                                        onClicked: view.openOrCreateNote("Notes.md", "Notes")
                                    }
                                    S.TButton {
                                        icon: "mail"
                                        text: "Draft a reply"
                                        variant: "subtle"
                                        compact: true
                                        onClicked: view.prefillPrompt("Draft a short, plain reply to ")
                                    }
                                    S.TButton {
                                        icon: "compare_arrows"
                                        text: "Compare files"
                                        variant: "subtle"
                                        compact: true
                                        onClicked: view.prefillPrompt("Compare two files and highlight the key differences")
                                    }
                                    S.TButton {
                                        icon: "picture_as_pdf"
                                        text: "Summarize a PDF"
                                        variant: "subtle"
                                        compact: true
                                        onClicked: view.pickAttachFiles()
                                    }
                                }

                                // Split-view Conversation Companion (compact one-line "Working on <title>" + 3 prompts docked right above Composer; zero icon-box stub!)
                                ColumnLayout {
                                    id: workspaceCompanion
                                    readonly property var info: view.companionInfo(view.model?.panelView)
                                    visible: view.canvasOpen
                                        && (!todayBody.hasProg && !todayBody.hasBack && (view.model?.needsYouItems?.length ?? 0) === 0)
                                    Layout.fillWidth: true
                                    spacing: 8

                                    S.TText {
                                        Layout.fillWidth: true
                                        Layout.leftMargin: 8
                                        text: `Working on ${workspaceCompanion.info.title}`
                                        role: "meta"; size: 13; wght: 520; ink: "sec"
                                        elide: Text.ElideRight
                                    }

                                    ColumnLayout {
                                        id: companionPromptsCol
                                        Layout.fillWidth: true
                                        spacing: 2

                                        Repeater {
                                            model: workspaceCompanion.info.prompts
                                            delegate: Item {
                                                id: compPromptRow
                                                required property var modelData
                                                Layout.fillWidth: true
                                                implicitHeight: 38
                                                activeFocusOnTab: true
                                                Keys.onReturnPressed: compPromptRow.runPrompt()
                                                Keys.onSpacePressed: compPromptRow.runPrompt()
                                                function runPrompt() {
                                                    if (view.model && view.model.anyAgentReady) {
                                                        view.model.submitAsk(compPromptRow.modelData.prompt, null, null);
                                                    } else {
                                                        view.prefillPrompt(compPromptRow.modelData.prompt);
                                                    }
                                                }

                                                S.MaterialSurface {
                                                    anchors.fill: parent
                                                    radius: S.DS.rControl
                                                    role: 1
                                                    fillColor: S.DS.washHover
                                                    edgeColor: "transparent"
                                                    opacity: (compPromptMa.containsMouse || compPromptRow.activeFocus) ? 0.95 : 0.0
                                                    Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                                                }

                                                RowLayout {
                                                    anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                                                    spacing: 10
                                                    S.TGlyph { text: compPromptRow.modelData.icon; size: 16; ink: "accent" }
                                                    S.TText {
                                                        Layout.fillWidth: true
                                                        text: compPromptRow.modelData.label
                                                        role: "row"; size: 13; wght: 480; ink: "main"
                                                        elide: Text.ElideRight
                                                    }
                                                    S.TGlyph {
                                                        visible: compPromptMa.containsMouse || compPromptRow.activeFocus
                                                        text: "arrow_forward"; size: 14; ink: "meta"
                                                    }
                                                }

                                                MouseArea {
                                                    id: compPromptMa
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: compPromptRow.runPrompt()
                                                }
                                            }
                                        }
                                    }
                                }

                                // Beginner First-Run directly on the raised work sheet (only when right Side View is closed; zero box-in-box!)
                                BeginnerFirstRun {
                                    id: firstRunPanel
                                    visible: !view.canvasOpen
                                        && (!(view.model?.anyAgentReady ?? false)
                                            || (!todayBody.hasProg && !todayBody.hasBack && (view.model?.needsYouItems?.length ?? 0) === 0))
                                    Layout.fillWidth: true
                                    model: view.model
                                    accounts: view.accounts
                                    onSetupRequested: agent => view.setupRequested(agent)
                                    onStarterChosen: starter => { if (view.model) view.model.submitAsk(starter.prompt, starter, null); }
                                    onPutBackRequested: task => { if (view.model) view.model.putBackTask(task); }
                                }
                            }

                            // ── 3. AUTOMATIONS STUDIO (L1 List + L2 Studio & Live Dry-Run + L3 Run History) ──
                            ColumnLayout {
                                visible: !view.inTaskView && view.place === "routines"
                                Layout.fillWidth: true
                                Layout.maximumWidth: 740
                                Layout.alignment: Qt.AlignHCenter
                                Layout.leftMargin: 24
                                Layout.rightMargin: 24
                                Layout.topMargin: 10
                                spacing: 16

                                // L1: All Automations List
                                ColumnLayout {
                                    visible: !view.autoDrillOpen
                                    Layout.fillWidth: true
                                    spacing: 14

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 12
                                        S.TText {
                                            Layout.fillWidth: true
                                            text: "Click any routine to change when it runs, limit its folders, preview changes, or put back a past run."
                                            role: "meta"; size: 13; ink: "meta"; wrapMode: Text.Wrap
                                        }
                                        S.TButton {
                                            icon: "add"
                                            text: "New routine"
                                            variant: "primary"
                                            compact: true
                                            onClicked: view.openAutomationDrill(null)
                                        }
                                    }

                                    // Saved automations (Tacit Settings grammar: text on left, ONE trailing switch on right rail, click/Enter opens editor, Space toggles)
                                    ColumnLayout {
                                        id: autoListCol
                                        visible: (view.model?.routineTasks?.length ?? 0) > 0
                                        Layout.fillWidth: true
                                        spacing: 4

                                        Repeater {
                                            model: view.model?.routineTasks ?? []
                                            delegate: Item {
                                                id: autoRow
                                                required property var modelData
                                                readonly property bool isOn: autoRow.modelData.enabled !== false && autoRow.modelData.state !== "paused"
                                                readonly property string placeName: view.model ? view.model.folderOrServiceOf(autoRow.modelData) : "Home"
                                                Layout.fillWidth: true
                                                implicitHeight: autoRowInner.implicitHeight + 20
                                                activeFocusOnTab: true
                                                Keys.onReturnPressed: view.openAutomationDrill(autoRow.modelData)
                                                Keys.onEnterPressed: view.openAutomationDrill(autoRow.modelData)
                                                Keys.onSpacePressed: if (view.model) view.model.toggleRoutineEnabled(autoRow.modelData)

                                                S.MaterialSurface {
                                                    anchors.fill: parent
                                                    radius: S.DS.rControl
                                                    role: 1
                                                    fillColor: S.DS.washHover
                                                    edgeColor: "transparent"
                                                    opacity: (autoHover.hovered || autoRow.activeFocus) ? 0.9 : 0.0
                                                    Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                                                }
                                                HoverHandler { id: autoHover }

                                                RowLayout {
                                                    id: autoRowInner
                                                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 8; rightMargin: 10 }
                                                    spacing: 12

                                                    ColumnLayout {
                                                        Layout.fillWidth: true
                                                        spacing: 2
                                                        S.TText {
                                                            Layout.fillWidth: true
                                                            text: autoRow.modelData.title ?? "Routine"
                                                            role: "row"; size: 14; wght: 520
                                                            ink: autoRow.isOn ? "main" : "meta"
                                                            elide: Text.ElideRight
                                                        }
                                                        S.TText {
                                                            Layout.fillWidth: true
                                                            text: `${autoRow.modelData.schedule || "Daily"}  ·  ${autoRow.placeName}  ·  Never deletes files`
                                                            role: "meta"; size: 13
                                                            ink: autoRow.modelData.state === "failed" ? "risk" : "meta"
                                                            elide: Text.ElideRight
                                                        }
                                                    }

                                                    S.TGlyph {
                                                        text: "chevron_right"
                                                        size: 16
                                                        ink: (autoHover.hovered || autoRow.activeFocus) ? "sec" : "faint"
                                                    }

                                                    S.TSwitch {
                                                        checked: autoRow.isOn
                                                        accessibleLabel: autoRow.modelData.title ?? "Toggle routine"
                                                        onToggled: if (view.model) view.model.toggleRoutineEnabled(autoRow.modelData)
                                                    }
                                                }

                                                MouseArea {
                                                    anchors.fill: parent
                                                    z: -1
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: view.openAutomationDrill(autoRow.modelData)
                                                }
                                            }
                                        }
                                    }

                                    // Suggested templates when user has fewer than 3 automations (directly on sheet, one trailing Add)
                                    ColumnLayout {
                                        id: autoTplCol
                                        readonly property var availableTemplates: {
                                            const all = view.model ? view.model.routineTemplates() : [];
                                            const existing = (view.model?.routineTasks ?? []).map(r => String(r?.title ?? "").toLowerCase());
                                            return all.filter(tpl => !existing.includes(String(tpl.title ?? "").toLowerCase()));
                                        }
                                        visible: availableTemplates.length > 0 && (view.model?.routineTasks?.length ?? 0) < 3
                                        Layout.fillWidth: true
                                        spacing: 6

                                        S.TText {
                                            text: (view.model?.routineTasks?.length ?? 0) === 0 ? "Suggested routines" : "More routine ideas"
                                            role: "meta"; size: 13; wght: 560; ink: "meta"
                                        }

                                        ColumnLayout {
                                            id: tplListCol
                                            Layout.fillWidth: true
                                            spacing: 4

                                            Repeater {
                                                model: autoTplCol.availableTemplates
                                                delegate: Item {
                                                    id: tplRow
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    implicitHeight: 54
                                                    activeFocusOnTab: true
                                                    Keys.onReturnPressed: tplRow.openDraft()
                                                    Keys.onSpacePressed: tplRow.openDraft()
                                                    function openDraft() {
                                                        view.openAutomationDrill({
                                                            id: "",
                                                            title: tplRow.modelData.title,
                                                            prompt: tplRow.modelData.prompt,
                                                            schedule: tplRow.modelData.schedule,
                                                            cwd: view.model ? view.model.scopeDir(tplRow.modelData.scope, null) : ""
                                                        });
                                                    }

                                                    S.MaterialSurface {
                                                        anchors.fill: parent
                                                        radius: S.DS.rControl
                                                        role: 1
                                                        fillColor: S.DS.washHover
                                                        edgeColor: "transparent"
                                                        opacity: (tplMa.containsMouse || tplRow.activeFocus) ? 0.9 : 0.0
                                                        Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                                                    }

                                                    RowLayout {
                                                        anchors { fill: parent; leftMargin: 8; rightMargin: 10 }
                                                        spacing: 12
                                                        ColumnLayout {
                                                            Layout.fillWidth: true
                                                            spacing: 2
                                                            S.TText { Layout.fillWidth: true; text: tplRow.modelData.title; role: "row"; size: 14; wght: 500; ink: "main"; elide: Text.ElideRight }
                                                            S.TText { Layout.fillWidth: true; text: `${tplRow.modelData.schedule}  ·  ${tplRow.modelData.summary}`; role: "meta"; size: 13; ink: "meta"; elide: Text.ElideRight }
                                                        }
                                                        S.TButton {
                                                            text: "Add"
                                                            variant: "subtle"
                                                            compact: true
                                                            onClicked: {
                                                                if (view.model)
                                                                    view.model.createRoutine(tplRow.modelData.title, tplRow.modelData.prompt, tplRow.modelData.schedule, tplRow.modelData.scope, "");
                                                            }
                                                        }
                                                    }

                                                    MouseArea {
                                                        id: tplMa
                                                        anchors.fill: parent
                                                        z: -1
                                                        hoverEnabled: true
                                                        cursorShape: Qt.PointingHandCursor
                                                        onClicked: tplRow.openDraft()
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // L2 DRILL-DOWN: Stratum Settings-Grammar Automation Editor (TSettingsGroup + TSpecRow + open Before -> After preview)
                                ColumnLayout {
                                    visible: view.autoDrillOpen
                                    Layout.fillWidth: true
                                    spacing: 16

                                    // Top bar: Title on left; Preview changes, Save changes (muted Saved until dirty), quiet Remove on right
                                    Flow {
                                        id: autoHeadFlow
                                        Layout.fillWidth: true
                                        spacing: 8
                                        readonly property real actionsNeed: autoActionsRow.implicitWidth + spacing + 2
                                        readonly property bool singleRow: width - actionsNeed >= 200

                                        Item {
                                            width: autoHeadFlow.singleRow ? Math.floor(autoHeadFlow.width - autoHeadFlow.actionsNeed) : autoHeadFlow.width
                                            height: 38
                                            S.MaterialSurface {
                                                anchors.fill: parent
                                                radius: S.DS.rControl
                                                role: 1
                                                fillColor: autoTitleIn.activeFocus ? S.DS.washTray : "transparent"
                                                edgeColor: autoTitleIn.activeFocus ? S.DS.hairlineAccent : "transparent"
                                            }
                                            TextInput {
                                                id: autoTitleIn
                                                renderType: Text.NativeRendering
                                                anchors { fill: parent; leftMargin: autoTitleIn.activeFocus ? 10 : 4; rightMargin: 8 }
                                                verticalAlignment: Text.AlignVCenter
                                                text: view.autoDraftTitle
                                                onTextEdited: view.autoDraftTitle = text
                                                color: S.DS.inkMain
                                                font.family: S.DS.fontMain; font.pixelSize: 17; font.weight: Font.DemiBold
                                                clip: true
                                                S.TText {
                                                    visible: autoTitleIn.text.length === 0
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    text: "Name this routine…"
                                                    role: "section"; size: 17; ink: "meta"
                                                }
                                            }
                                        }

                                        Row {
                                            id: autoActionsRow
                                            height: 38
                                            spacing: 8

                                            S.TButton {
                                                anchors.verticalCenter: parent.verticalCenter
                                                icon: "visibility"
                                                text: view.dryRunBusy ? "Checking…" : "Preview changes"
                                                variant: "subtle"
                                                compact: true
                                                enabled: !view.dryRunBusy
                                                onClicked: view.triggerDryRun()
                                            }
                                            S.TButton {
                                                visible: view.autoDirty
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: view.editingRoutineId.length > 0 ? "Save changes" : "Save routine"
                                                variant: "primary"
                                                compact: true
                                                onClicked: {
                                                    if (!view.model) return;
                                                    const ok = view.editingRoutineId.length > 0
                                                        ? view.model.updateRoutine(view.editingRoutineId, view.autoDraftTitle, view.autoDraftPrompt, view.autoDraftTrigger, view.autoDraftScope, view.autoDraftAgent, view.autoLocalRulesFirst)
                                                        : view.model.createRoutine(view.autoDraftTitle, view.autoDraftPrompt, view.autoDraftTrigger, view.autoDraftScope, view.autoDraftAgent, view.autoLocalRulesFirst);
                                                    if (ok) {
                                                        view.autoInitialSnapshot = view.autoCurrentSnapshot;
                                                        view.autoDrillOpen = false;
                                                    }
                                                }
                                            }
                                            Item {
                                                id: autoRemoveWrap
                                                objectName: "autoRemoveBtn"
                                                visible: view.editingRoutineId.length > 0 && !view.confirmRemoveRoutine
                                                anchors.verticalCenter: parent.verticalCenter
                                                implicitWidth: autoRemoveLbl.implicitWidth + 14
                                                implicitHeight: 30
                                                activeFocusOnTab: true
                                                Keys.onReturnPressed: view.confirmRemoveRoutine = true
                                                Keys.onSpacePressed: view.confirmRemoveRoutine = true
                                                S.MaterialSurface {
                                                    anchors.fill: parent
                                                    radius: S.DS.rControl
                                                    role: 1
                                                    fillColor: S.DS.washHover
                                                    edgeColor: "transparent"
                                                    opacity: (autoRemoveMa.containsMouse || autoRemoveWrap.activeFocus) ? 0.9 : 0.0
                                                    Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                                                }
                                                S.TText {
                                                    id: autoRemoveLbl
                                                    anchors.centerIn: parent
                                                    text: "Remove"
                                                    role: "meta"; size: 13; wght: 520
                                                    color: view.inkRiskHi
                                                }
                                                MouseArea {
                                                    id: autoRemoveMa
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: view.confirmRemoveRoutine = true
                                                }
                                            }
                                            Row {
                                                objectName: "autoRemoveConfirmRow"
                                                visible: view.editingRoutineId.length > 0 && view.confirmRemoveRoutine
                                                anchors.verticalCenter: parent.verticalCenter
                                                spacing: 6
                                                S.TButton {
                                                    objectName: "autoRemoveConfirmBtn"
                                                    text: "Confirm remove"
                                                    variant: "risk"
                                                    compact: true
                                                    onClicked: {
                                                        view.confirmRemoveRoutine = false;
                                                        if (view.model) {
                                                            const t = (view.model.routineTasks ?? []).find(x => x.id === view.editingRoutineId);
                                                            if (t) view.model.removeRoutine(t);
                                                        }
                                                        view.autoDrillOpen = false;
                                                    }
                                                }
                                                S.TButton {
                                                    objectName: "autoRemoveCancelBtn"
                                                    text: "Cancel"
                                                    variant: "word"
                                                    compact: true
                                                    onClicked: view.confirmRemoveRoutine = false
                                                }
                                            }
                                        }
                                    }

                                    // Group 1: Schedule & folder (pure Stratum TSettingsGroup + TSpecRow)
                                    S.TSettingsGroup {
                                        id: autoSchedGroup
                                        Layout.fillWidth: true
                                        z: view.scheduleMenuOpen ? 30 : 2
                                        title: "Schedule & folder"
                                        edgeColor: "transparent"

                                        // Row 1: Runs dropdown
                                        Item {
                                            id: runsRowWrap
                                            width: parent ? parent.width : 500
                                            implicitHeight: runsSpecRow.implicitHeight
                                            z: view.scheduleMenuOpen ? 35 : 1

                                            readonly property string scheduleDisplayLabel: {
                                                const tr = String(view.autoDraftTrigger || "When a file lands");
                                                if (tr.startsWith("Weekly")) return "Weekly";
                                                if (tr === "Hourly") return "Every hour";
                                                if (tr === "Daily · 20:00") return "Daily at 20:00";
                                                if (tr === "Weekdays · 08:30") return "Weekdays at 08:30";
                                                return tr;
                                            }

                                            S.TSpecRow {
                                                id: runsSpecRow
                                                width: parent.width
                                                label: "Runs"
                                                divider: false
                                                interactive: false

                                                S.TButton {
                                                    text: `${runsRowWrap.scheduleDisplayLabel} ▾`
                                                    variant: "subtle"
                                                    compact: true
                                                    onClicked: view.scheduleMenuOpen = !view.scheduleMenuOpen
                                                }
                                            }

                                            // Compact floating Runs menu
                                            Item {
                                                visible: view.scheduleMenuOpen
                                                anchors.top: runsSpecRow.bottom
                                                anchors.right: parent.right
                                                anchors.topMargin: 4
                                                width: 224
                                                height: schedMenuCol.implicitHeight + 12
                                                z: 40

                                                S.MaterialSurface {
                                                    anchors.fill: parent
                                                    radius: S.DS.rGroup
                                                    role: 3
                                                    fillColor: S.DS.floatingRailGround
                                                    edgeColor: S.DS.hairlineSoft
                                                    shadowStrength: 0.72
                                                }

                                                Column {
                                                    id: schedMenuCol
                                                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 6; rightMargin: 6 }
                                                    spacing: 2

                                                    Repeater {
                                                        model: [
                                                            { id: "When a file lands", label: "When a file lands" },
                                                            { id: "Hourly", label: "Every hour" },
                                                            { id: "Every 6 hours", label: "Every 6 hours" },
                                                            { id: "Daily · 20:00", label: "Daily at 20:00" },
                                                            { id: "Weekdays · 08:30", label: "Weekdays at 08:30" },
                                                            { id: "Weekly", label: "Weekly" },
                                                            { id: "Only when I run it", label: "Only when I run it" }
                                                        ]
                                                        delegate: Item {
                                                            id: schedOpt
                                                            required property var modelData
                                                            readonly property bool picked: modelData.id === "Weekly"
                                                                ? view.autoDraftTrigger.startsWith("Weekly")
                                                                : view.autoDraftTrigger === modelData.id
                                                            width: parent.width
                                                            height: 32
                                                            S.MaterialSurface {
                                                                anchors.fill: parent
                                                                radius: S.DS.rControl
                                                                role: 1
                                                                fillColor: schedOpt.picked ? S.DS.washActive : S.DS.washHover
                                                                edgeColor: "transparent"
                                                                opacity: (schedOpt.picked || schedOptMa.containsMouse) ? 1.0 : 0.0
                                                                Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                                                            }
                                                            RowLayout {
                                                                anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                                                                spacing: 8
                                                                S.TText {
                                                                    Layout.fillWidth: true
                                                                    text: schedOpt.modelData.label
                                                                    role: "row"; size: 13
                                                                    wght: schedOpt.picked ? 560 : 450
                                                                    ink: schedOpt.picked ? "main" : "sec"
                                                                }
                                                                S.TGlyph {
                                                                    visible: schedOpt.picked
                                                                    text: "check"
                                                                    size: 14
                                                                    ink: "accent"
                                                                }
                                                            }
                                                            MouseArea {
                                                                id: schedOptMa
                                                                anchors.fill: parent
                                                                hoverEnabled: true
                                                                cursorShape: Qt.PointingHandCursor
                                                                onClicked: {
                                                                    view.autoDraftTrigger = schedOpt.modelData.id === "Weekly"
                                                                        ? `Weekly · ${view.autoDraftWeekday} ${view.autoDraftTime}`
                                                                        : schedOpt.modelData.id;
                                                                    view.scheduleMenuOpen = false;
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }

                                        // Row 2a: Conditional Day row when Weekly is selected (strictly ONE control on right rail)
                                        S.TSpecRow {
                                            visible: view.autoDraftTrigger.startsWith("Weekly")
                                            label: "Day"
                                            divider: false
                                            interactive: false

                                            S.TSegmented {
                                                model: ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
                                                currentIndex: Math.max(0, ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"].indexOf(view.autoDraftWeekday))
                                                onActivated: idx => {
                                                    const days = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"];
                                                    view.autoDraftWeekday = days[idx] ?? "Friday";
                                                    view.autoDraftTrigger = `Weekly · ${view.autoDraftWeekday} ${view.autoDraftTime}`;
                                                }
                                            }
                                        }

                                        // Row 2b: Conditional Time row when Weekly is selected (strictly ONE control on right rail)
                                        S.TSpecRow {
                                            visible: view.autoDraftTrigger.startsWith("Weekly")
                                            label: "Time"
                                            divider: false
                                            interactive: false

                                            S.TButton {
                                                text: `${view.autoDraftTime} ▾`
                                                variant: "subtle"
                                                compact: true
                                                tooltip: "Change run time"
                                                onClicked: {
                                                    const times = ["08:00", "09:00", "12:00", "17:00", "18:00", "20:00"];
                                                    const idx = times.indexOf(view.autoDraftTime);
                                                    view.autoDraftTime = times[(idx + 1) % times.length];
                                                    view.autoDraftTrigger = `Weekly · ${view.autoDraftWeekday} ${view.autoDraftTime}`;
                                                }
                                            }
                                        }

                                        // Row 3: Folder selector
                                        S.TSpecRow {
                                            label: "Folder"
                                            divider: false
                                            interactive: false

                                            S.TSegmented {
                                                model: ["Downloads", "Documents", "Desktop", "Home"]
                                                currentIndex: Math.max(0, ["downloads", "documents", "desktop", "home"].indexOf(view.autoDraftScope))
                                                onActivated: idx => view.autoDraftScope = ["downloads", "documents", "desktop", "home"][idx] ?? "downloads"
                                            }
                                        }

                                        // Row 4: Borderless Instructions field directly inside the tray
                                        Column {
                                            width: parent ? parent.width : 500
                                            topPadding: 12
                                            bottomPadding: 10
                                            spacing: 4

                                            S.TText {
                                                text: "Instructions"
                                                role: "row"; size: 13; wght: 490; ink: "meta"
                                            }

                                            Item {
                                                width: parent.width
                                                implicitHeight: Math.max(44, Math.min(120, autoPromptIn.contentHeight + 12))
                                                S.MaterialSurface {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: -6
                                                    anchors.rightMargin: -6
                                                    radius: S.DS.rControl
                                                    role: 1
                                                    fillColor: autoPromptIn.activeFocus ? S.DS.washWell : "transparent"
                                                    edgeColor: autoPromptIn.activeFocus ? S.DS.hairlineAccent : "transparent"
                                                }
                                                TextArea {
                                                    id: autoPromptIn
                                                    anchors { fill: parent; topMargin: 4; bottomMargin: 4 }
                                                    text: view.autoDraftPrompt
                                                    onTextChanged: if (text !== view.autoDraftPrompt) view.autoDraftPrompt = text
                                                    wrapMode: TextEdit.Wrap
                                                    color: S.DS.inkMain
                                                    font.family: S.DS.fontMain; font.pixelSize: 14
                                                    padding: 0
                                                    background: Item {}
                                                    placeholderText: "Describe what should happen to matching files…"
                                                    placeholderTextColor: S.DS.inkMeta
                                                }
                                            }
                                        }
                                    }

                                    // Group 2: Safety (pure Stratum TSettingsGroup + TSpecRow, borderless)
                                    S.TSettingsGroup {
                                        Layout.fillWidth: true
                                        z: 1
                                        title: "Safety"
                                        edgeColor: "transparent"

                                        S.TSpecRow {
                                            label: "Never delete files"
                                            description: "Moves or archives only"
                                            divider: false
                                            interactive: false

                                            S.TText {
                                                text: "Always on"
                                                role: "meta"; size: 13; wght: 580
                                                color: view.inkSuccessHi
                                            }
                                        }

                                        S.TSpecRow {
                                            label: "Run offline first"
                                            description: "Sorts simple files on this computer before asking AI"
                                            divider: false
                                            interactive: false

                                            S.TSwitch {
                                                checked: view.autoLocalRulesFirst
                                                accessibleLabel: "Run offline first"
                                                onToggled: val => view.autoLocalRulesFirst = val
                                            }
                                        }
                                    }

                                    // Open Before -> After Preview directly on raised sheet (ONE unified row grammar: left description, right single status label)
                                    ColumnLayout {
                                        id: dryCol
                                        visible: !!view.dryRunResult
                                        Layout.fillWidth: true
                                        Layout.leftMargin: 4
                                        Layout.rightMargin: 4
                                        spacing: 8

                                        readonly property int mvCount: (view.dryRunResult?.would_move ?? []).length
                                        readonly property int colCount: (view.dryRunResult?.collisions ?? []).length
                                        readonly property int prCount: (view.dryRunResult?.protected ?? []).length
                                        readonly property int scannedCount: Math.max(
                                            Number(view.dryRunResult?.scanned ?? 0),
                                            mvCount + colCount + prCount
                                        )
                                        readonly property int unchangedCount: Math.max(0, scannedCount - mvCount - colCount - prCount)

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            S.TText {
                                                text: view.dryRunResult?.ok === false
                                                    ? (view.dryRunResult?.message || "Could not check folder.")
                                                    : "Before → After preview"
                                                role: "section"; size: 15; wght: 540
                                                color: view.dryRunResult?.ok === false ? view.inkRiskHi : S.DS.inkMain
                                            }
                                            Item { Layout.fillWidth: true }
                                            S.TText {
                                                visible: view.dryRunResult?.ok !== false
                                                text: "No files changed"
                                                role: "meta"; size: 12; ink: "meta"
                                            }
                                        }

                                        S.TText {
                                            visible: view.dryRunResult?.ok !== false
                                            Layout.fillWidth: true
                                            text: {
                                                const parts = [`${dryCol.mvCount} to move`];
                                                if (dryCol.colCount > 0) parts.push(`${dryCol.colCount} duplicate name${dryCol.colCount === 1 ? "" : "s"}`);
                                                parts.push(`${dryCol.prCount} kept safe`);
                                                parts.push(`${dryCol.unchangedCount} unchanged`);
                                                return parts.join("  ·  ");
                                            }
                                            role: "meta"; size: 13; ink: "sec"
                                            wrapMode: Text.Wrap
                                        }

                                        // Unified preview rows: Moves (left "file → Folder", right "Move to Folder")
                                        Repeater {
                                            model: (view.dryRunResult?.would_move ?? []).slice(0, 6)
                                            delegate: RowLayout {
                                                required property var modelData
                                                readonly property string destFolder: view.friendlyDestFolder(modelData.to)
                                                Layout.fillWidth: true
                                                spacing: 12
                                                S.TText {
                                                    Layout.fillWidth: true
                                                    text: `${view.friendlyFileLabel(modelData.from)}  →  ${destFolder}`
                                                    role: "row"; size: 13; wght: 480; ink: "main"; elide: Text.ElideMiddle
                                                }
                                                S.TText {
                                                    text: `Move to ${destFolder}`
                                                    role: "meta"; size: 13; wght: 520; ink: "accent"
                                                }
                                            }
                                        }

                                        // Unified preview rows: Duplicate names (left "file · Duplicate name", right "Held for review")
                                        Repeater {
                                            model: (view.dryRunResult?.collisions ?? []).slice(0, 3)
                                            delegate: RowLayout {
                                                required property var modelData
                                                Layout.fillWidth: true
                                                spacing: 12
                                                S.TText {
                                                    Layout.fillWidth: true
                                                    text: `${view.friendlyFileLabel(modelData.from ?? modelData.path)}  ·  Duplicate name`
                                                    role: "row"; size: 13; ink: "main"; elide: Text.ElideMiddle
                                                }
                                                S.TText {
                                                    text: "Held for review"
                                                    role: "meta"; size: 13; wght: 520; ink: "agent"
                                                }
                                            }
                                        }

                                        // Unified preview rows: Protected items (left "file · Rule", right "Kept safe", zero inline shield!)
                                        Repeater {
                                            model: (view.dryRunResult?.protected ?? []).slice(0, 4)
                                            delegate: RowLayout {
                                                required property var modelData
                                                Layout.fillWidth: true
                                                spacing: 12
                                                S.TText {
                                                    Layout.fillWidth: true
                                                    text: `${view.friendlyFileLabel(modelData.path)}  ·  ${String(modelData.rule || "Saved rule")}`
                                                    role: "row"; size: 13; ink: "sec"; elide: Text.ElideMiddle
                                                }
                                                S.TText {
                                                    text: "Kept safe"
                                                    role: "meta"; size: 13; wght: 560; color: view.inkSuccessHi
                                                }
                                            }
                                        }

                                        // Unchanged files summary so every scanned file is accounted for
                                        S.TText {
                                            visible: view.dryRunResult?.ok !== false && dryCol.unchangedCount > 0
                                            Layout.fillWidth: true
                                            text: `${dryCol.unchangedCount} other file${dryCol.unchangedCount === 1 ? "" : "s"} unchanged`
                                            role: "meta"; size: 12; ink: "meta"
                                        }
                                    }

                                    // L3: Per-Run History (aligned flush with TSettingsGroup; hidden when empty & preview open)
                                    ColumnLayout {
                                        id: runHistSection
                                        readonly property var runEntries: view.cleanRecordEntries.filter(e =>
                                            e && (e.id === view.editingRoutineId || e.kind === "routine_trigger" || e.kind === "files_apply_batch")
                                        ).slice(0, 6)
                                        visible: runEntries.length > 0 || !view.dryRunResult
                                        Layout.fillWidth: true
                                        Layout.leftMargin: 4
                                        Layout.rightMargin: 4
                                        spacing: 6

                                        S.TText { text: "Recent runs"; role: "section"; size: 15; wght: 540; ink: "main" }

                                        S.TText {
                                            visible: runHistSection.runEntries.length === 0
                                            text: "No past runs yet — click Preview changes to check safely."
                                            role: "meta"; size: 13; ink: "meta"
                                        }

                                        ColumnLayout {
                                            id: runHistCol
                                            visible: runHistSection.runEntries.length > 0
                                            Layout.fillWidth: true
                                            spacing: 6

                                            Repeater {
                                                model: runHistSection.runEntries
                                                delegate: RowLayout {
                                                    required property var modelData
                                                    Layout.fillWidth: true
                                                    spacing: 10
                                                    S.TGlyph { text: "check"; size: 14; color: view.inkSuccessHi }
                                                    S.TText { Layout.fillWidth: true; text: view.recordWords(modelData); role: "row"; size: 13; ink: "sec"; elide: Text.ElideRight }
                                                    S.TText { text: view.timeLabel(Number(modelData.ts || modelData.at || 0)); role: "meta"; size: 13; tabular: true; ink: "meta" }
                                                    S.TButton {
                                                        readonly property string matchedUndoId: (view.model && typeof view.model.findUndoIdForRecord === "function")
                                                            ? view.model.findUndoIdForRecord(modelData)
                                                            : ""
                                                        visible: matchedUndoId.length > 0
                                                        text: "Put back"
                                                        variant: "subtle"
                                                        compact: true
                                                        onClicked: if (view.model && matchedUndoId.length > 0) view.model.triggerUnifiedUndoById(matchedUndoId)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // ── 4. MEMORY & RULES (place === "memory") — Pure Stratum TSettingsGroup + TSpecRow ──
                            ColumnLayout {
                                id: memPageCol
                                visible: !view.inTaskView && view.place === "memory"
                                Layout.fillWidth: true
                                Layout.maximumWidth: 740
                                Layout.alignment: Qt.AlignHCenter
                                Layout.leftMargin: 24
                                Layout.rightMargin: 24
                                Layout.topMargin: 10
                                spacing: 14

                                // Full-column responsive toolbar: SearchInput flex-grows >= 620px; wraps to clean 2 rows < 620px
                                ColumnLayout {
                                    id: memToolbarCol
                                    Layout.fillWidth: true
                                    spacing: 8

                                    readonly property bool compactBar: view.width < 620

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 10

                                        S.SearchInput {
                                            Layout.fillWidth: true
                                            placeholder: "Search rules…"
                                            text: view.memorySearch
                                            onEdited: val => view.memorySearch = val
                                            onCleared: view.memorySearch = ""
                                        }

                                        S.TButton {
                                            objectName: "memoryImportBtn"
                                            visible: !memToolbarCol.compactBar
                                            text: view.importingMemory ? "Close import" : "Import"
                                            variant: view.importingMemory ? "subtle" : "word"
                                            compact: true
                                            onClicked: {
                                                view.addingMemory = false;
                                                view.closeMemoryDrill();
                                                view.importingMemory = !view.importingMemory;
                                            }
                                        }

                                        S.TButton {
                                            visible: !memToolbarCol.compactBar && (view.model?.memory?.length ?? 0) > 0
                                            text: view.memExportedFlash ? "Copied" : "Export"
                                            variant: "word"
                                            compact: true
                                            onClicked: {
                                                if (!view.model) return;
                                                const txt = view.model.exportMemoryText();
                                                if (txt.length > 0) {
                                                    Quickshell.clipboardText = txt;
                                                    view.memExportedFlash = true;
                                                    memExportTimer.restart();
                                                    view.model.notice("Copied saved rules to clipboard.");
                                                }
                                            }
                                        }

                                        S.TButton {
                                            visible: !memToolbarCol.compactBar
                                            icon: view.addingMemory ? "close" : "add"
                                            text: view.addingMemory ? "Cancel" : "Add rule"
                                            variant: view.addingMemory ? "subtle" : "primary"
                                            compact: true
                                            onClicked: {
                                                view.importingMemory = false;
                                                view.closeMemoryDrill();
                                                view.addingMemory = !view.addingMemory;
                                            }
                                        }
                                    }

                                    RowLayout {
                                        visible: memToolbarCol.compactBar
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Item { Layout.fillWidth: true }
                                        S.TButton {
                                            text: view.importingMemory ? "Close import" : "Import"
                                            variant: view.importingMemory ? "subtle" : "word"
                                            compact: true
                                            onClicked: {
                                                view.addingMemory = false;
                                                view.closeMemoryDrill();
                                                view.importingMemory = !view.importingMemory;
                                            }
                                        }
                                        S.TButton {
                                            visible: (view.model?.memory?.length ?? 0) > 0
                                            text: view.memExportedFlash ? "Copied" : "Export"
                                            variant: "word"
                                            compact: true
                                            onClicked: {
                                                if (!view.model) return;
                                                const txt = view.model.exportMemoryText();
                                                if (txt.length > 0) {
                                                    Quickshell.clipboardText = txt;
                                                    view.memExportedFlash = true;
                                                    memExportTimer.restart();
                                                    view.model.notice("Copied saved rules to clipboard.");
                                                }
                                            }
                                        }
                                        S.TButton {
                                            icon: view.addingMemory ? "close" : "add"
                                            text: view.addingMemory ? "Cancel" : "Add rule"
                                            variant: view.addingMemory ? "subtle" : "primary"
                                            compact: true
                                            onClicked: {
                                                view.importingMemory = false;
                                                view.closeMemoryDrill();
                                                view.addingMemory = !view.addingMemory;
                                            }
                                        }
                                    }
                                }

                                // Inline rules import panel (borderless tonal tray, dedupes against existing rules)
                                Item {
                                    objectName: "memoryImportPanel"
                                    visible: view.importingMemory
                                    Layout.fillWidth: true
                                    implicitHeight: impMemCol.implicitHeight + 22

                                    S.MaterialSurface { anchors.fill: parent; radius: S.DS.rGroup; role: 1; fillColor: S.DS.washTray; edgeColor: "transparent" }

                                    ColumnLayout {
                                        id: impMemCol
                                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 14; rightMargin: 14 }
                                        spacing: 10

                                        RowLayout {
                                            Layout.fillWidth: true
                                            S.TText { Layout.fillWidth: true; text: "Import saved rules"; role: "row"; size: 13; wght: 560; ink: "main" }
                                            S.TButton {
                                                text: "Paste from clipboard"
                                                variant: "word"
                                                compact: true
                                                onClicked: {
                                                    const clip = String(Quickshell.clipboardText ?? "").trim();
                                                    if (clip.length > 0) view.importMemoryDraft = clip;
                                                }
                                            }
                                        }

                                        Item {
                                            Layout.fillWidth: true
                                            implicitHeight: Math.max(66, Math.min(140, impMemIn.contentHeight + 16))
                                            S.MaterialSurface { anchors.fill: parent; radius: S.DS.rControl; role: 0; fillColor: S.DS.washWell; edgeColor: impMemIn.activeFocus ? S.DS.hairlineAccent : "transparent" }
                                            TextArea {
                                                id: impMemIn
                                                anchors { fill: parent; margins: 8 }
                                                text: view.importMemoryDraft
                                                onTextChanged: if (text !== view.importMemoryDraft) { view.importMemoryDraft = text; view.importMemoryError = ""; }
                                                wrapMode: TextEdit.Wrap
                                                color: S.DS.inkMain
                                                font.family: S.DS.fontMain; font.pixelSize: 13
                                                padding: 0
                                                background: Item {}
                                                placeholderText: "Paste exported rules here (one per line)…"
                                                placeholderTextColor: S.DS.inkMeta
                                            }
                                        }

                                        S.TText {
                                            objectName: "importMemoryInlineError"
                                            visible: view.importMemoryError.length > 0
                                            Layout.fillWidth: true
                                            text: view.importMemoryError
                                            textFormat: Text.PlainText
                                            role: "meta"; size: 13; wght: 560
                                            color: view.inkRiskHi
                                            wrapMode: Text.Wrap
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            S.TText { Layout.fillWidth: true; text: "Duplicates are skipped automatically."; role: "meta"; size: 12; ink: "meta" }
                                            S.TButton {
                                                text: "Cancel"
                                                variant: "word"
                                                compact: true
                                                onClicked: { view.importingMemory = false; view.importMemoryError = ""; }
                                            }
                                            S.TButton {
                                                objectName: "importMemorySubmitBtn"
                                                text: view.importMemoryBusy ? "Importing…" : "Import rules"
                                                variant: "primary"
                                                compact: true
                                                enabled: !view.importMemoryBusy && view.importMemoryDraft.trim().length > 0
                                                onClicked: view.submitImportMemory()
                                            }
                                        }
                                    }
                                }

                                // Scope filter strip beneath top bar
                                RowLayout {
                                    visible: (view.model?.memory?.length ?? 0) > 0
                                    Layout.fillWidth: true
                                    spacing: 10

                                    S.TSegmented {
                                        model: ["All", "Downloads", "Tables", "Documents"]
                                        currentIndex: Math.max(0, ["all", "downloads", "tables", "writing"].indexOf(view.memoryScopeFilter))
                                        onActivated: idx => view.memoryScopeFilter = ["all", "downloads", "tables", "writing"][idx] ?? "all"
                                    }

                                    Item { Layout.fillWidth: true }

                                    S.TText {
                                        visible: view.memoryScopeFilter !== "all" || view.memorySearch.trim().length > 0
                                        text: `${view.filteredMemory.length} matching`
                                        role: "meta"; size: 12; tabular: true; ink: "meta"
                                    }
                                }

                                // Undo deleted memory bar
                                Item {
                                    visible: !!view.model?.deletedMemoryUndo
                                    Layout.fillWidth: true
                                    implicitHeight: 38

                                    S.MaterialSurface { anchors.fill: parent; radius: S.DS.rControl; role: 1; fillColor: S.DS.washActive; edgeColor: "transparent" }
                                    RowLayout {
                                        anchors { fill: parent; leftMargin: 12; rightMargin: 10 }
                                        spacing: 10
                                        S.TText {
                                            Layout.fillWidth: true
                                            text: `Removed “${view.model?.deletedMemoryUndo?.item?.value ?? view.model?.deletedMemoryUndo?.item?.text ?? ""}”`
                                            role: "row"; size: 13; ink: "main"; elide: Text.ElideRight
                                        }
                                        S.TButton { text: "Undo"; variant: "subtle"; compact: true; onClicked: if (view.model) view.model.undoDeleteMemory() }
                                    }
                                }

                                // Add new memory rule card
                                Item {
                                    visible: view.addingMemory
                                    Layout.fillWidth: true
                                    implicitHeight: addMemCol.implicitHeight + 22

                                    S.MaterialSurface { anchors.fill: parent; radius: S.DS.rGroup; role: 1; fillColor: S.DS.washSubtle; edgeColor: "transparent" }

                                    ColumnLayout {
                                        id: addMemCol
                                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 14; rightMargin: 14 }
                                        spacing: 10

                                        Item {
                                            Layout.fillWidth: true; implicitHeight: 38
                                            S.MaterialSurface { anchors.fill: parent; radius: S.DS.rControl; role: 0; fillColor: S.DS.washWell; edgeColor: newMemIn.activeFocus ? S.DS.hairlineAccent : "transparent" }
                                            TextInput {
                                                id: newMemIn
                                                objectName: "newMemoryInput"
                                                renderType: Text.NativeRendering
                                                anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                                                verticalAlignment: Text.AlignVCenter
                                                text: view.newMemoryText
                                                onTextEdited: { view.newMemoryText = text; view.addMemoryError = ""; }
                                                color: S.DS.inkMain
                                                font.family: S.DS.fontMain; font.pixelSize: 13
                                                clip: true
                                                Keys.onReturnPressed: view.submitAddMemory()
                                                S.TText { visible: newMemIn.text.length === 0; anchors.verticalCenter: parent.verticalCenter; text: "e.g. Never delete app installers — keep them in an Installers folder"; role: "row"; size: 13; ink: "meta" }
                                            }
                                        }

                                        S.TText {
                                            objectName: "addMemoryInlineError"
                                            visible: view.addMemoryError.length > 0
                                            Layout.fillWidth: true
                                            text: view.addMemoryError
                                            textFormat: Text.PlainText
                                            role: "meta"; size: 13; wght: 560
                                            color: view.inkRiskHi
                                            wrapMode: Text.Wrap
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 10
                                            S.TText { text: "Applies to"; role: "meta"; size: 13; ink: "faint" }
                                            S.TSegmented {
                                                model: ["Global", "Downloads", "Tables", "Documents"]
                                                currentIndex: Math.max(0, ["global", "downloads", "tables", "writing"].indexOf(view.newMemoryScope))
                                                onActivated: idx => view.newMemoryScope = ["global", "downloads", "tables", "writing"][idx] ?? "global"
                                            }
                                            Item { Layout.fillWidth: true }
                                            S.TButton {
                                                objectName: "addMemorySaveBtn"
                                                text: view.addMemoryBusy ? "Saving…" : "Save rule"
                                                variant: "primary"
                                                compact: true
                                                enabled: !view.addMemoryBusy && view.newMemoryText.trim().length > 0
                                                onClicked: view.submitAddMemory()
                                            }
                                        }
                                    }
                                }

                                // Master switch gets its OWN standalone row ABOVE the titled "Saved rules" group
                                S.TSettingsGroup {
                                    Layout.fillWidth: true
                                    edgeColor: "transparent"

                                    S.TSpecRow {
                                        label: "Use saved rules in tasks"
                                        description: (view.model?.memoryEnabled ?? true)
                                            ? "Enabled rules guide your Assistant automatically"
                                            : "Paused — saved rules are kept, but not applied right now"
                                        divider: false
                                        interactive: false

                                        S.TSwitch {
                                            checked: view.model?.memoryEnabled ?? true
                                            accessibleLabel: "Use saved rules in tasks"
                                            onToggled: val => { if (view.model) view.model.setMemoryEnabled(val); }
                                        }
                                    }
                                }

                                // Titled "Saved rules" group holding ONLY the real saved rules (count matches header!)
                                S.TSettingsGroup {
                                    visible: view.filteredMemory.length > 0
                                    Layout.fillWidth: true
                                    title: "Saved rules"
                                    edgeColor: "transparent"

                                    Repeater {
                                        model: view.filteredMemory
                                        delegate: Item {
                                            id: mRow
                                            required property var modelData
                                            required property int index
                                            readonly property bool isOn: mRow.modelData?.enabled !== false
                                            readonly property bool selected: view.inspectingMemoryId === String(mRow.modelData?.id ?? "")
                                            readonly property string scopeName: {
                                                const sc = String(mRow.modelData?.scope ?? "global").toLowerCase();
                                                return ({ global: "Global", downloads: "Downloads", tables: "Tables", writing: "Documents" })[sc] ?? "Global";
                                            }
                                            readonly property int hits: Number(mRow.modelData?.matched_count ?? 0)
                                            width: parent ? parent.width : 500
                                            implicitHeight: mRowSpec.implicitHeight
                                            activeFocusOnTab: true
                                            Keys.onReturnPressed: view.openMemoryDrill(mRow.modelData)
                                            Keys.onEnterPressed: view.openMemoryDrill(mRow.modelData)
                                            Keys.onSpacePressed: if (view.model) view.model.toggleMemoryItem(mRow.modelData)

                                            S.MaterialSurface {
                                                anchors { fill: parent; leftMargin: -10; rightMargin: -10 }
                                                radius: S.DS.rControl
                                                role: 1
                                                fillColor: mRow.selected ? S.DS.washActive : S.DS.washHover
                                                edgeColor: "transparent"
                                                opacity: mRow.selected ? 1.0 : ((mRowHover.hovered || mRow.activeFocus) ? 0.9 : 0.0)
                                                Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                                            }
                                            HoverHandler { id: mRowHover }

                                            S.TSpecRow {
                                                id: mRowSpec
                                                width: parent.width
                                                label: String(mRow.modelData?.value ?? mRow.modelData?.text ?? "")
                                                description: `${mRow.scopeName}  ·  Used ${mRow.hits} time${mRow.hits === 1 ? "" : "s"}  ·  From ${String(mRow.modelData?.origin_label || mRow.modelData?.source || "you")}`
                                                divider: false
                                                interactive: false
                                                quietKey: !mRow.isOn

                                                S.TGlyph {
                                                    text: "chevron_right"
                                                    size: 16
                                                    ink: (mRowHover.hovered || mRow.activeFocus || mRow.selected) ? "sec" : "faint"
                                                }

                                                S.TSwitch {
                                                    checked: mRow.isOn
                                                    accessibleLabel: "Toggle memory rule"
                                                    onToggled: if (view.model) view.model.toggleMemoryItem(mRow.modelData)
                                                }
                                            }

                                            // Click area leaves trailing 56px untouched so clicking the switch never opens the row editor
                                            MouseArea {
                                                anchors { left: parent.left; right: parent.right; top: parent.top; bottom: parent.bottom; rightMargin: 56 }
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: view.openMemoryDrill(mRow.modelData)
                                            }
                                        }
                                    }
                                }

                                // Empty filter match notice
                                RowLayout {
                                    visible: view.filteredMemory.length === 0 && (view.model?.memory?.length ?? 0) > 0
                                    Layout.fillWidth: true
                                    spacing: 10
                                    S.TText {
                                        text: "No saved rules match this view."
                                        role: "meta"; size: 13; ink: "faint"
                                    }
                                    S.TButton {
                                        text: "Show all"
                                        variant: "word"
                                        compact: true
                                        onClicked: {
                                            view.memoryScopeFilter = "all";
                                            view.memorySearch = "";
                                        }
                                    }
                                    Item { Layout.fillWidth: true }
                                }

                                // L2 Memory Provenance & Scope Inline Editor
                                Item {
                                    visible: view.inspectingMemoryId.length > 0
                                    Layout.fillWidth: true
                                    implicitHeight: memDrillCol.implicitHeight + 24

                                    S.MaterialSurface { anchors.fill: parent; radius: S.DS.rGroup; role: 1; fillColor: S.DS.washSubtle; edgeColor: "transparent" }

                                    ColumnLayout {
                                        id: memDrillCol
                                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 14; rightMargin: 14 }
                                        spacing: 10

                                        RowLayout {
                                            Layout.fillWidth: true
                                            S.TText { text: "Where this came from"; role: "meta"; size: 13; wght: 560; ink: "accent" }
                                            Item { Layout.fillWidth: true }
                                            S.TButton { text: "Close"; variant: "word"; compact: true; onClicked: view.closeMemoryDrill() }
                                        }

                                        Item {
                                            Layout.fillWidth: true; implicitHeight: 38
                                            S.MaterialSurface { anchors.fill: parent; radius: S.DS.rControl; role: 0; fillColor: S.DS.washWell; edgeColor: drillMemIn.activeFocus ? S.DS.hairlineAccent : "transparent" }
                                            TextInput {
                                                id: drillMemIn
                                                objectName: "editMemoryInput"
                                                renderType: Text.NativeRendering
                                                anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                                                verticalAlignment: Text.AlignVCenter
                                                text: view.inspectMemText
                                                onTextEdited: { view.inspectMemText = text; view.editMemoryError = ""; }
                                                color: S.DS.inkMain
                                                font.family: S.DS.fontMain; font.pixelSize: 13
                                                clip: true
                                                Keys.onReturnPressed: view.submitEditMemory()
                                            }
                                        }

                                        S.TText {
                                            objectName: "editMemoryInlineError"
                                            visible: view.editMemoryError.length > 0
                                            Layout.fillWidth: true
                                            text: view.editMemoryError
                                            textFormat: Text.PlainText
                                            role: "meta"; size: 13; wght: 560
                                            color: view.inkRiskHi
                                            wrapMode: Text.Wrap
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 10
                                            S.TText {
                                                Layout.fillWidth: true
                                                text: `Learned from: ${view.inspectMemOrigin}  ·  Used ${view.inspectMemHits} time${view.inspectMemHits === 1 ? "" : "s"}`
                                                role: "meta"; size: 13; ink: "sec"; elide: Text.ElideRight
                                            }
                                            S.TButton {
                                                visible: view.inspectMemOriginTask.length > 0
                                                text: "Open conversation"
                                                variant: "word"
                                                compact: true
                                                onClicked: {
                                                    const t = (view.model?.tasks ?? []).find(x => x && x.id === view.inspectMemOriginTask);
                                                    if (t) view.openTask(t);
                                                }
                                            }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 10
                                            S.TText { text: "Applies to"; role: "meta"; size: 13; ink: "faint" }
                                            S.TSegmented {
                                                model: ["Global", "Downloads", "Tables", "Documents"]
                                                currentIndex: Math.max(0, ["global", "downloads", "tables", "writing"].indexOf(view.inspectMemScope))
                                                onActivated: idx => view.inspectMemScope = ["global", "downloads", "tables", "writing"][idx] ?? "global"
                                            }
                                            Item { Layout.fillWidth: true }
                                        }

                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 10
                                            S.TButton {
                                                text: "Remove rule"
                                                variant: "risk"
                                                compact: true
                                                onClicked: {
                                                    const id = view.inspectingMemoryId;
                                                    view.closeMemoryDrill();
                                                    if (view.model && id.length > 0) view.model.deleteMemory(id);
                                                }
                                            }
                                            Item { Layout.fillWidth: true }
                                            S.TButton {
                                                objectName: "editMemorySaveBtn"
                                                text: view.editMemoryBusy ? "Saving…" : "Save rule"
                                                variant: "primary"
                                                compact: true
                                                enabled: !view.editMemoryBusy && view.inspectMemText.trim().length > 0
                                                onClicked: view.submitEditMemory()
                                            }
                                        }
                                    }
                                }

                                // Honest Empty Memory State with Clickable Examples
                                ColumnLayout {
                                    visible: (view.model?.memory?.length ?? 0) === 0 && !view.addingMemory
                                    Layout.fillWidth: true
                                    spacing: 8

                                    S.TText {
                                        Layout.fillWidth: true
                                        text: "Nothing remembered yet. Rules stay local on this computer and guide your Assistant across tasks."
                                        role: "row"; size: 13; ink: "sec"; wrapMode: Text.Wrap
                                    }

                                    Item {
                                        Layout.fillWidth: true
                                        implicitHeight: exMemCol.implicitHeight + 10
                                        S.MaterialSurface { anchors.fill: parent; radius: S.DS.rGroup; role: 1; fillColor: S.DS.washTray; edgeColor: "transparent" }
                                        ColumnLayout {
                                            id: exMemCol
                                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 5; rightMargin: 5 }
                                            spacing: 2
                                            Repeater {
                                                model: view.exampleMemoryNotes
                                                delegate: Item {
                                                    id: exMemRow
                                                    required property var modelData
                                                    Layout.fillWidth: true; implicitHeight: 40
                                                    S.MaterialSurface { anchors.fill: parent; radius: S.DS.rControl; role: 1; fillColor: S.DS.washHover; edgeColor: "transparent"; opacity: exMemMa.containsMouse ? 0.9 : 0.0; Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } } }
                                                    RowLayout {
                                                        anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                                                        spacing: 10
                                                        S.TText { Layout.fillWidth: true; text: exMemRow.modelData.text; role: "row"; size: 13; ink: "sec"; elide: Text.ElideRight }
                                                        S.TText { text: "Add"; role: "meta"; size: 13; ink: "accent" }
                                                    }
                                                    MouseArea {
                                                        id: exMemMa
                                                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                        onClicked: if (view.model) view.model.saveMemory("", "", exMemRow.modelData.text, { scope: exMemRow.modelData.scope })
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // ── 5. APPS & HANDOFFS (place === "apps") — Workspace apps + Connected AI assistants ──
                            ColumnLayout {
                                visible: !view.inTaskView && view.place === "apps"
                                Layout.fillWidth: true
                                Layout.maximumWidth: 740
                                Layout.alignment: Qt.AlignHCenter
                                Layout.leftMargin: 24
                                Layout.rightMargin: 24
                                Layout.topMargin: 10
                                spacing: 18

                                S.TText {
                                    Layout.fillWidth: true
                                    text: "Your apps work together right on this computer — keeping track of where files came from, items kept for later, and easy undo."
                                    role: "meta"; size: 13; ink: "meta"; wrapMode: Text.Wrap
                                }

                                // Connected AI assistants (moved here from Memory & Rules so each place has one clear job)
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    RowLayout {
                                        Layout.fillWidth: true
                                        Layout.leftMargin: 4
                                        S.TText { text: "Connected AI assistants"; role: "section"; size: 15; wght: 540; ink: "main" }
                                        Item { Layout.fillWidth: true }
                                        S.TButton {
                                            text: "Manage accounts"
                                            variant: "subtle"
                                            compact: true
                                            onClicked: if (view.accounts) view.accounts.openSettings()
                                        }
                                    }

                                    S.TText {
                                        visible: (view.model?.readyAgents?.length ?? 0) === 0
                                        Layout.fillWidth: true
                                        Layout.leftMargin: 4
                                        text: "No AI assistant signed in — notes, PDFs, tables, and file tools still work offline."
                                        role: "meta"; size: 13; ink: "meta"; wrapMode: Text.Wrap
                                    }

                                    S.TSettingsGroup {
                                        visible: (view.model?.pickerAgents?.length ?? view.model?.readyAgents?.length ?? 0) > 0
                                        Layout.fillWidth: true
                                        edgeColor: "transparent"

                                        Repeater {
                                            model: view.model?.pickerAgents ?? view.model?.readyAgents ?? []
                                            delegate: S.TSpecRow {
                                                id: engRow
                                                required property string modelData
                                                required property int index
                                                readonly property bool walledReady: view.model ? view.model.isAgentWalledReady(engRow.modelData) : true
                                                readonly property string walledNote: !engRow.walledReady && view.model ? view.model.agentWalledReason(engRow.modelData) : ""
                                                readonly property bool isActive: engRow.walledReady && (view.model?.activeAgentId ?? "") === engRow.modelData
                                                readonly property string limTxt: engRow.walledReady && view.model ? view.model.agentLimitText(engRow.modelData) : ""
                                                label: view.agentLabel(engRow.modelData)
                                                description: !engRow.walledReady
                                                    ? (engRow.walledNote || "Needs a Google API key or second account in Settings")
                                                    : (engRow.limTxt.length > 0
                                                        ? `${engRow.limTxt} · switched automatically`
                                                        : (engRow.isActive ? "Active for new tasks" : "Available as backup"))
                                                divider: false
                                                interactive: true
                                                onClicked: {
                                                    if (!engRow.walledReady) {
                                                        if (view.accounts) view.accounts.openSettings();
                                                    } else if (view.model) {
                                                        view.model.selectAgent(engRow.modelData);
                                                    }
                                                }

                                                S.TText {
                                                    text: !engRow.walledReady ? "Set up" : (engRow.limTxt.length > 0 ? "Limit reached" : (engRow.isActive ? "Default" : "Ready"))
                                                    role: "meta"; size: 13; wght: 560
                                                    color: !engRow.walledReady
                                                        ? S.DS.inkMeta
                                                        : (engRow.limTxt.length > 0
                                                            ? view.inkRiskHi
                                                            : (engRow.isActive ? view.inkSuccessHi : S.DS.inkMeta))
                                                }
                                            }
                                        }
                                    }
                                }

                                GridLayout {
                                    Layout.fillWidth: true
                                    columns: view.width < 640 ? 1 : 2
                                    columnSpacing: 10
                                    rowSpacing: 10

                                    Repeater {
                                        model: [
                                            { id: "web", icon: "public", title: "Web browser", desc: "Read pages cleanly, spot differences, pull out tables, and watch for updates.", cta: "Open web view" },
                                            { id: "files", icon: "folder_open", title: "Files", desc: "Rename and organize files while remembering where they came from, with easy undo.", cta: "Open Files" },
                                            { id: "doc", icon: "edit_document", title: "Documents", desc: "Write and edit notes with outlines, version history, comments, and Word or PDF export.", cta: "Open Documents" },
                                            { id: "table", icon: "table_chart", title: "Tables & Charts", desc: "Sort, total, edit cells, check where numbers came from, and view charts.", cta: "Open Table" },
                                            { id: "media", icon: "picture_as_pdf", title: "PDFs & Photos", desc: "Read multi-page PDFs, add notes, adjust photos, and hide private info.", cta: "Attach PDF or photo" },
                                            { id: "projects", icon: "code", title: "Praxis Projects", desc: "Move any brief or plan into a full coding project.", cta: "Switch to Projects" }
                                        ]
                                        delegate: Item {
                                            id: appCard
                                            required property var modelData
                                            Layout.fillWidth: true
                                            implicitHeight: appCardCol.implicitHeight + 26

                                            S.MaterialSurface { anchors.fill: parent; radius: S.DS.rGroup; role: 1; fillColor: S.DS.washTray; edgeColor: "transparent" }

                                            ColumnLayout {
                                                id: appCardCol
                                                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 14; rightMargin: 14 }
                                                spacing: 8
                                                RowLayout {
                                                    spacing: 8
                                                    S.TGlyph { text: appCard.modelData.icon; size: 18; ink: "accent" }
                                                    S.TText { text: appCard.modelData.title; role: "section"; size: 14; wght: 580; ink: "main" }
                                                }
                                                S.TText { Layout.fillWidth: true; text: appCard.modelData.desc; role: "meta"; size: 13; ink: "meta"; wrapMode: Text.Wrap }
                                                S.TButton {
                                                    text: appCard.modelData.cta
                                                    variant: "subtle"
                                                    compact: true
                                                    onClicked: {
                                                        const k = appCard.modelData.id;
                                                        if (k === "projects") { view.switchToProjects(); return; }
                                                        if (k === "media") { view.pickAttachFiles(); return; }
                                                        if (!view.model) return;
                                                        if (k === "web") {
                                                            const src = (view.model.webSources ?? [])[0] ?? { url: "", title: "Web workspace", readerMarkdown: "" };
                                                            view.model.openPanelWeb(src, false);
                                                        } else if (k === "files") {
                                                            view.model.openPanelFiles(view.model.scopeDir("downloads", null), "Downloads", "list", false);
                                                        } else if (k === "doc") {
                                                            view.openOrCreateNote("Research-Notes.md", "Research Notes");
                                                        } else if (k === "table") {
                                                            view.model.openPanelTable("New Sheet", ["Item", "Notes", "Amount"], [["", "", ""]], "");
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // ── 6. EARLIER & VERIFIED LOG (place === "earlier") ──
                            ColumnLayout {
                                visible: !view.inTaskView && view.place === "earlier"
                                Layout.fillWidth: true
                                Layout.maximumWidth: 740
                                Layout.alignment: Qt.AlignHCenter
                                Layout.leftMargin: 24
                                Layout.rightMargin: 24
                                Layout.topMargin: 10
                                spacing: 14

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 10

                                    S.TSegmented {
                                        model: ["All", "Changed files", "Can put back", "Recent activity"]
                                        currentIndex: ["all", "files", "undo", "record"].indexOf(view.earlierTab)
                                        onActivated: idx => view.earlierTab = ["all", "files", "undo", "record"][idx] ?? "all"
                                    }

                                    S.SearchInput {
                                        width: Math.min(220, Math.max(150, parent.width))
                                        placeholder: view.earlierTab === "record" ? "Search activity…" : "Search earlier…"
                                        text: view.earlierTab === "record" ? view.syslogSearch : view.earlierSearch
                                        onEdited: val => {
                                            if (view.earlierTab === "record") view.syslogSearch = val;
                                            else view.earlierSearch = val;
                                        }
                                        onCleared: {
                                            if (view.earlierTab === "record") view.syslogSearch = "";
                                            else view.earlierSearch = "";
                                        }
                                    }
                                }

                                // Day-grouped earlier list
                                ColumnLayout {
                                    id: earHistoryCol
                                    readonly property var filteredTasks: {
                                        const older = view.model?.earlierTasks ?? [];
                                        const todayDone = view.model?.cameBackTasks ?? [];
                                        const seen = {};
                                        const merged = [];
                                        for (const t of todayDone.concat(older)) {
                                            if (!t || !t.id || seen[t.id]) continue;
                                            seen[t.id] = true;
                                            merged.push(t);
                                        }
                                        merged.sort((a, b) => Number(b.updated_at || b.created_at || 0) - Number(a.updated_at || a.created_at || 0));
                                        const q = view.earlierSearch.trim().toLowerCase();
                                        return merged.filter(t => {
                                            if (view.earlierTab === "files") {
                                                const fc = Math.max((t.files_changed ?? []).length, Number(t.files_total ?? 0));
                                                if (fc <= 0 && t.undo_available !== true) return false;
                                            } else if (view.earlierTab === "undo") {
                                                if (t.undo_available !== true) return false;
                                            }
                                            if (q.length > 0) {
                                                const hay = `${t.title ?? ""} ${t.outcome ?? ""} ${t.reason ?? ""} ${t.service ?? ""} ${t.agent ?? ""}`.toLowerCase();
                                                if (!hay.includes(q)) return false;
                                            }
                                            return true;
                                        });
                                    }
                                    readonly property var dayGroups: {
                                        const order = [];
                                        const byDay = {};
                                        for (const t of filteredTasks) {
                                            const label = view.dayBucketOf(t.updated_at || t.created_at || 0);
                                            if (!byDay[label]) { byDay[label] = []; order.push(label); }
                                            byDay[label].push(t);
                                        }
                                        return order.map(lbl => ({ day: lbl, items: byDay[lbl] }));
                                    }
                                    visible: view.earlierTab !== "record"
                                    Layout.fillWidth: true
                                    spacing: 14

                                    S.TText {
                                        visible: earHistoryCol.filteredTasks.length === 0
                                        Layout.fillWidth: true
                                        text: view.earlierSearch.trim().length > 0
                                            ? `No past conversations matching “${view.earlierSearch.trim()}”.`
                                            : "Completed conversations appear here, grouped by day."
                                        role: "row"; size: 13; ink: "meta"; wrapMode: Text.Wrap
                                    }

                                    Repeater {
                                        model: earHistoryCol.dayGroups
                                        delegate: ColumnLayout {
                                            id: daySec
                                            required property var modelData
                                            Layout.fillWidth: true
                                            spacing: 6

                                            S.TText { text: daySec.modelData.day; role: "meta"; size: 13; wght: 560; ink: "meta" }

                                            ColumnLayout {
                                                id: dayListCol
                                                Layout.fillWidth: true
                                                spacing: 2
                                                Repeater {
                                                    model: daySec.modelData.items
                                                    delegate: Item {
                                                        id: earRow
                                                        required property var modelData
                                                        Layout.fillWidth: true
                                                        implicitHeight: earRowInner.implicitHeight + 16
                                                        activeFocusOnTab: true
                                                        Keys.onReturnPressed: view.openTask(earRow.modelData)
                                                        Keys.onSpacePressed: view.openTask(earRow.modelData)
                                                        S.MaterialSurface { anchors.fill: parent; radius: S.DS.rControl; role: 1; fillColor: S.DS.washHover; edgeColor: "transparent"; opacity: (earRowMa.containsMouse || earRow.activeFocus) ? 0.9 : 0.0; Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } } }
                                                        RowLayout {
                                                            id: earRowInner
                                                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 8; rightMargin: 10 }
                                                            spacing: 12
                                                            ColumnLayout {
                                                                Layout.fillWidth: true; spacing: 2
                                                                S.TText { Layout.fillWidth: true; text: earRow.modelData.title ?? ""; role: "row"; size: 14; wght: 500; ink: "main"; elide: Text.ElideRight }
                                                                S.TText { Layout.fillWidth: true; text: view.model ? view.model.cleanMarkdownPreview(earRow.modelData.outcome || earRow.modelData.reason || "Completed") : "Completed"; role: "meta"; size: 13; ink: earRow.modelData.state === "failed" ? "risk" : "meta"; elide: Text.ElideRight }
                                                            }
                                                            S.TButton {
                                                                visible: earRow.modelData.undo_available === true
                                                                text: "Put back"; variant: "subtle"; compact: true
                                                                onClicked: if (view.model) view.model.putBackTask(earRow.modelData)
                                                            }
                                                            S.TText {
                                                                visible: earRow.modelData.undo_available !== true
                                                                text: view.timeLabel(earRow.modelData.updated_at || earRow.modelData.created_at || 0)
                                                                role: "meta"; size: 13; tabular: true; ink: "meta"
                                                            }
                                                        }
                                                        MouseArea {
                                                            id: earRowMa
                                                            anchors.fill: parent; z: -1; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                            onClicked: view.openTask(earRow.modelData)
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // Verified record.jsonl log tab
                                Item {
                                    visible: view.earlierTab === "record"
                                    Layout.fillWidth: true
                                    implicitHeight: earLogCol.implicitHeight + 16
                                    S.MaterialSurface { anchors.fill: parent; radius: S.DS.rGroup; role: 1; fillColor: S.DS.washTray; edgeColor: "transparent" }
                                    ColumnLayout {
                                        id: earLogCol
                                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 12 }
                                        spacing: 6
                                        Repeater {
                                            model: {
                                                const q = view.syslogSearch.trim().toLowerCase();
                                                const all = view.cleanRecordEntries;
                                                return (q.length ? all.filter(e => `${view.recordWords(e)} ${view.recordActorOf(e)}`.toLowerCase().includes(q)) : all).slice(0, 50);
                                            }
                                            delegate: RowLayout {
                                                required property var modelData
                                                Layout.fillWidth: true; spacing: 12
                                                S.TText { Layout.fillWidth: true; text: view.recordWords(modelData); role: "row"; size: 13; ink: "sec"; elide: Text.ElideRight }
                                                S.TText { text: view.recordActorOf(modelData); role: "meta"; size: 13; ink: "faint" }
                                                S.TText { text: view.timeLabel(Number(modelData.ts || modelData.at || 0)); role: "meta"; size: 13; tabular: true; ink: "faint" }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ── Open Quick Reply band above composer (pure Stratum tonal surface) ──
                Item {
                    id: quickCard
                    readonly property var qr: view.model?.quickReply ?? null
                    visible: !!qr && !view.inTaskView && view.place !== "memory" && view.place !== "routines"
                    Layout.fillWidth: true
                    Layout.maximumWidth: 740
                    Layout.alignment: Qt.AlignHCenter
                    Layout.leftMargin: 24
                    Layout.rightMargin: 24
                    Layout.topMargin: 6
                    implicitHeight: qrCol.implicitHeight + 18

                    S.MaterialSurface { anchors.fill: parent; radius: S.DS.rGroup; role: 1; fillColor: S.DS.washTray; edgeColor: "transparent" }

                    ColumnLayout {
                        id: qrCol
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 14; rightMargin: 12 }
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true; spacing: 8
                            LiveDot { visible: quickCard.qr?.state === "working" }
                            S.TText { Layout.fillWidth: true; text: quickCard.qr?.prompt ?? ""; role: "meta"; size: 13; wght: 520; ink: "meta"; elide: Text.ElideRight }
                            S.TButton {
                                visible: (quickCard.qr?.taskId ?? "").length > 0
                                text: "Open conversation"; variant: "word"; compact: true
                                onClicked: {
                                    const t = (view.model?.tasks ?? []).find(x => x.id === quickCard.qr?.taskId);
                                    if (t) view.openTask(t);
                                }
                            }
                            S.TButton { icon: "close"; variant: "word"; compact: true; onClicked: if (view.model) view.model.dismissQuickReply() }
                        }

                        Item {
                            visible: (quickCard.qr?.text ?? "").length > 0
                            Layout.fillWidth: true
                            implicitHeight: Math.min(180, qrMd.implicitHeight)
                            clip: true
                            ClaudeText { id: qrMd; width: parent.width; markdown: quickCard.qr?.text ?? ""; compact: false; codeColor: S.DS.inkSec; font.pixelSize: 14 }
                        }
                    }
                }

                // ── LOCKED TRANSPARENT MULTI-LINE COMPOSER v3 ──
                Item {
                    id: composerShell
                    visible: view.inTaskView || view.place === "today" || view.place === "apps"
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.maximumWidth: 760
                    Layout.alignment: Qt.AlignHCenter
                    Layout.leftMargin: view.canvasOpen ? 16 : 24
                    Layout.rightMargin: view.canvasOpen ? 16 : 24
                    Layout.bottomMargin: 14
                    Layout.topMargin: 8
                    implicitHeight: composerOuterCol.implicitHeight

                    // Origin-aware AI & Depth Popover (zero blind cycling!)
                    Item {
                        id: aiPopover
                        visible: view.aiPopoverOpen
                        z: 40
                        x: 6
                        y: -height - 8
                        width: 268
                        implicitHeight: aiPopCol.implicitHeight + 18
                        height: implicitHeight
                        transformOrigin: Item.BottomLeft

                        // Opaque elevated floating-sheet backing so Desk text never bleeds through behind popover rows (P1-1)
                        Rectangle {
                            objectName: "aiPopoverBacking"
                            anchors.fill: parent
                            radius: S.DS.rGroup
                            color: Qt.rgba(
                                Qt.color(S.DS.bgElevated).r,
                                Qt.color(S.DS.bgElevated).g,
                                Qt.color(S.DS.bgElevated).b,
                                0.99
                            )
                        }

                        S.MaterialSurface { anchors.fill: parent; radius: S.DS.rGroup; role: 3; fillColor: S.DS.bgElevated; edgeColor: S.DS.hairlineSoft; shadowStrength: 0.72 }

                        ColumnLayout {
                            id: aiPopCol
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 9 }
                            spacing: 4

                            S.TText { Layout.leftMargin: 6; text: "Assistant"; role: "meta"; size: 13; ink: "faint" }

                            Repeater {
                                model: view.model?.pickerAgents ?? view.model?.readyAgents ?? []
                                delegate: Item {
                                    id: popAgRow
                                    required property string modelData
                                    readonly property bool walledReady: view.model ? view.model.isAgentWalledReady(popAgRow.modelData) : true
                                    readonly property string walledNote: !popAgRow.walledReady && view.model ? view.model.agentWalledReason(popAgRow.modelData) : ""
                                    readonly property bool active: popAgRow.walledReady && (view.model?.activeAgentId ?? "") === popAgRow.modelData
                                    readonly property string lim: popAgRow.walledReady && view.model ? view.model.agentLimitText(popAgRow.modelData) : ""
                                    Layout.fillWidth: true
                                    implicitHeight: popAgRow.walledReady ? 32 : (popAgCol.implicitHeight + 12)
                                    S.MaterialSurface { anchors.fill: parent; radius: S.DS.rControl; role: 1; fillColor: popAgRow.active ? S.DS.washActive : S.DS.washHover; edgeColor: "transparent"; opacity: popAgRow.active ? 1.0 : (popAgMa.containsMouse ? 0.9 : 0.0); Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } } }
                                    ColumnLayout {
                                        id: popAgCol
                                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 8; rightMargin: 8 }
                                        spacing: 2
                                        RowLayout {
                                            Layout.fillWidth: true
                                            S.TText { Layout.fillWidth: true; text: view.agentLabel(popAgRow.modelData); role: "row"; size: 13; wght: popAgRow.active ? 550 : 460; ink: popAgRow.walledReady ? "main" : "sec" }
                                            S.TText {
                                                text: !popAgRow.walledReady ? "Set up" : (popAgRow.lim.length > 0 ? popAgRow.lim : "Ready")
                                                role: "meta"; size: 13
                                                ink: !popAgRow.walledReady ? "meta" : (popAgRow.lim.length > 0 ? "risk" : "success")
                                            }
                                        }
                                        S.TText {
                                            visible: !popAgRow.walledReady
                                            Layout.fillWidth: true
                                            text: popAgRow.walledNote || "Needs a Google API key or second account in Settings"
                                            role: "meta"; size: 12; ink: "meta"
                                            wrapMode: Text.Wrap
                                        }
                                    }
                                    MouseArea {
                                        id: popAgMa
                                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            view.aiPopoverOpen = false;
                                            if (!popAgRow.walledReady) {
                                                if (view.accounts) view.accounts.openSettings();
                                            } else if (view.model) {
                                                view.model.selectAgent(popAgRow.modelData);
                                            }
                                        }
                                    }
                                }
                            }

                            S.TText { Layout.leftMargin: 6; Layout.topMargin: 4; text: "Depth"; role: "meta"; size: 13; ink: "faint" }

                            S.TSegmented {
                                Layout.fillWidth: true
                                model: ["Fast", "Balanced", "Deep"]
                                currentIndex: Math.max(0, ["fast", "balanced", "deep"].indexOf(view.model?.depthMode ?? "balanced"))
                                onActivated: idx => {
                                    if (view.model) view.model.depthMode = ["fast", "balanced", "deep"][idx] ?? "balanced";
                                    view.aiPopoverOpen = false;
                                }
                            }

                            S.TButton {
                                Layout.fillWidth: true
                                text: "Manage accounts"
                                variant: "word"
                                compact: true
                                onClicked: {
                                    view.aiPopoverOpen = false;
                                    if (view.accounts) view.accounts.openSettings();
                                }
                            }
                        }
                    }

                    // Origin-aware @ Object Bus Popover (@tab, @kept DropShelf.items, @shot, @folder)
                    Item {
                        id: objBusPopover
                        visible: view.objBusOpen
                        z: 40
                        x: Math.min(110, Math.max(6, composerShell.width - width - 6))
                        y: -height - 8
                        width: 296
                        implicitHeight: busPopCol.implicitHeight + 18
                        height: implicitHeight
                        transformOrigin: Item.BottomLeft

                        // Opaque elevated floating-sheet backing so Desk text never bleeds through behind popover rows (P1-1)
                        Rectangle {
                            objectName: "objBusPopoverBacking"
                            anchors.fill: parent
                            radius: S.DS.rGroup
                            color: Qt.rgba(
                                Qt.color(S.DS.bgElevated).r,
                                Qt.color(S.DS.bgElevated).g,
                                Qt.color(S.DS.bgElevated).b,
                                0.99
                            )
                        }

                        S.MaterialSurface { anchors.fill: parent; radius: S.DS.rGroup; role: 3; fillColor: S.DS.bgElevated; edgeColor: S.DS.hairlineSoft; shadowStrength: 0.72 }

                        ColumnLayout {
                            id: busPopCol
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 9 }
                            spacing: 3

                            S.TText { Layout.leftMargin: 6; text: "Attach from this computer"; role: "meta"; size: 13; ink: "faint" }

                            // Current web page from saved webSources
                            Item {
                                Layout.fillWidth: true; implicitHeight: 34
                                readonly property var firstWeb: (view.model?.webSources ?? [])[0] ?? null
                                S.MaterialSurface { anchors.fill: parent; radius: S.DS.rControl; role: 1; fillColor: S.DS.washHover; edgeColor: "transparent"; opacity: busTabMa.containsMouse ? 0.9 : 0.0; Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } } }
                                RowLayout {
                                    anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                                    S.TText { Layout.fillWidth: true; text: parent.parent.firstWeb ? (parent.parent.firstWeb.title || parent.parent.firstWeb.domain) : "Open web view"; role: "row"; size: 13; ink: "main"; elide: Text.ElideRight }
                                    S.TText { text: "Web page"; role: "meta"; size: 13; ink: "agent" }
                                }
                                MouseArea {
                                    id: busTabMa
                                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        view.objBusOpen = false;
                                        if (!view.model) return;
                                        if (parent.firstWeb) {
                                            view.model.setLocus({ kind: "web", id: parent.firstWeb.id, label: parent.firstWeb.domain || parent.firstWeb.title, path: parent.firstWeb.url });
                                            view.model.openPanelWeb(parent.firstWeb, false);
                                        } else {
                                            view.model.openPanelWeb({ url: "", title: "Web workspace", readerMarkdown: "" }, false);
                                        }
                                    }
                                }
                            }

                            // Kept files from real DropShelf.items
                            Item {
                                Layout.fillWidth: true; implicitHeight: 34
                                S.MaterialSurface { anchors.fill: parent; radius: S.DS.rControl; role: 1; fillColor: S.DS.washHover; edgeColor: "transparent"; opacity: busKeptMa.containsMouse ? 0.9 : 0.0; Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } } }
                                RowLayout {
                                    anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                                    S.TText { Layout.fillWidth: true; text: view.keptShelfItems.length > 0 ? `Kept files · ${view.keptShelfItems[0].name}` : "Kept files on Notch shelf"; role: "row"; size: 13; ink: "main"; elide: Text.ElideRight }
                                    S.TText { text: view.keptShelfItems.length > 0 ? `${view.keptShelfItems.length} item${view.keptShelfItems.length === 1 ? "" : "s"}` : "Empty"; role: "meta"; size: 13; ink: view.keptShelfItems.length > 0 ? "accent" : "meta" }
                                }
                                MouseArea {
                                    id: busKeptMa
                                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        view.objBusOpen = false;
                                        if (view.model && view.keptShelfItems.length > 0)
                                            view.model.addAttachedPaths(view.keptShelfItems.map(x => x.path));
                                        else if (view.model)
                                            view.model.notice("Notch shelf is empty — drag files onto the Notch to park them.");
                                    }
                                }
                            }

                            // Latest screenshot from origins.json
                            Item {
                                Layout.fillWidth: true; implicitHeight: 34
                                S.MaterialSurface { anchors.fill: parent; radius: S.DS.rControl; role: 1; fillColor: S.DS.washHover; edgeColor: "transparent"; opacity: busShotMa.containsMouse ? 0.9 : 0.0; Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } } }
                                RowLayout {
                                    anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                                    S.TText { Layout.fillWidth: true; text: view.latestScreenshot ? `Screenshot · ${view.latestScreenshot.name}` : "Latest screenshot"; role: "row"; size: 13; ink: "main"; elide: Text.ElideRight }
                                    S.TText { text: view.latestScreenshot ? "Attach" : "None"; role: "meta"; size: 13; ink: view.latestScreenshot ? "sec" : "meta" }
                                }
                                MouseArea {
                                    id: busShotMa
                                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        view.objBusOpen = false;
                                        if (view.model && view.latestScreenshot) {
                                            view.model.addAttachedPaths([view.latestScreenshot.path]);
                                            view.model.openPanelFromSpec({ kind: "image", path: view.latestScreenshot.path, title: view.latestScreenshot.name }, "", false);
                                        } else if (view.model) {
                                            view.model.notice("No recent screenshot found yet.");
                                        }
                                    }
                                }
                            }

                            // Folder / file picker
                            Item {
                                Layout.fillWidth: true; implicitHeight: 34
                                S.MaterialSurface { anchors.fill: parent; radius: S.DS.rControl; role: 1; fillColor: S.DS.washHover; edgeColor: "transparent"; opacity: busDirMa.containsMouse ? 0.9 : 0.0; Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } } }
                                RowLayout {
                                    anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                                    S.TText { Layout.fillWidth: true; text: "Choose folder or files…"; role: "row"; size: 13; ink: "main" }
                                    S.TText { text: "Files"; role: "meta"; size: 13; ink: "meta" }
                                }
                                MouseArea {
                                    id: busDirMa
                                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        view.objBusOpen = false;
                                        view.pickAttachFiles();
                                    }
                                }
                            }
                        }
                    }

                    // Folder scope menu popover
                    Item {
                        id: scopePopover
                        visible: view.scopeMenuOpen
                        z: 40
                        x: Math.min(200, Math.max(6, composerShell.width - width - 6))
                        y: -height - 8
                        width: 210
                        implicitHeight: scPopCol.implicitHeight + 16
                        height: implicitHeight

                        S.MaterialSurface { anchors.fill: parent; radius: S.DS.rGroup; role: 3; fillColor: S.DS.bgElevated; edgeColor: S.DS.hairlineSoft; shadowStrength: 0.72 }

                        ColumnLayout {
                            id: scPopCol
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 8 }
                            spacing: 2
                            Repeater {
                                model: [
                                    { id: "downloads", label: "Downloads" },
                                    { id: "documents", label: "Documents" },
                                    { id: "desktop", label: "Desktop" },
                                    { id: "home", label: "Home" }
                                ]
                                delegate: S.TButton {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    text: modelData.label
                                    variant: (view.model?.selectedScope ?? "") === modelData.id ? "subtle" : "word"
                                    compact: true
                                    onClicked: {
                                        if (view.model) view.model.selectedScope = modelData.id;
                                        view.scopeMenuOpen = false;
                                    }
                                }
                            }
                            S.TButton {
                                Layout.fillWidth: true
                                icon: "folder_open"
                                text: "Browse folder…"
                                variant: "word"
                                compact: true
                                onClicked: {
                                    view.scopeMenuOpen = false;
                                    view.pickCustomFolder();
                                }
                            }
                        }
                    }

                    ColumnLayout {
                        id: composerOuterCol
                        width: parent.width
                        spacing: 6

                        // Quiet line when no agent is set up yet
                        RowLayout {
                            visible: !(view.model?.anyAgentReady ?? false)
                            Layout.fillWidth: true
                            spacing: 8
                            S.TText { text: "No agent is set up yet"; role: "meta"; size: 13; ink: "meta" }
                            S.TText { text: "·"; role: "meta"; size: 13; ink: "faint" }
                            S.TButton {
                                text: "Set up"
                                variant: "word"
                                compact: true
                                onClicked: { view.place = "today"; firstRunPanel.setupExpanded = true; }
                            }
                            Item { Layout.fillWidth: true }
                        }

                        // Tonal-lift Composer (borderless washTray at rest; accent focus ring ONLY on focus or drag)
                        Item {
                            id: composerFrame
                            readonly property bool tightFooter: view.canvasOpen || composerShell.width < 560
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            implicitHeight: composerCol.implicitHeight + 18
                            clip: true

                            S.MaterialSurface {
                                anchors.fill: parent
                                radius: S.DS.rGroup
                                role: 1
                                fillColor: S.DS.washTray
                                edgeColor: (view.draggingFiles || askInput.activeFocus)
                                    ? S.DS.hairlineAccent
                                    : "transparent"
                            }

                            DropArea {
                                anchors.fill: parent
                                onEntered: drag => {
                                    if (drag.hasUrls) {
                                        view.draggingFiles = true;
                                        drag.accept(Qt.CopyAction);
                                    }
                                }
                                onExited: view.draggingFiles = false
                                onDropped: drop => {
                                    view.draggingFiles = false;
                                    if (!drop.hasUrls || !view.model) return;
                                    const paths = [];
                                    for (const u of drop.urls) {
                                        const s = String(u ?? "");
                                        if (s.startsWith("file://")) paths.push(s);
                                    }
                                    if (paths.length > 0) view.model.addAttachedPaths(paths);
                                    askInput.forceActiveFocus();
                                }
                            }

                            ColumnLayout {
                                id: composerCol
                                anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: 10; leftMargin: 14; rightMargin: 10 }
                                spacing: 6

                                // Mirrored LocusChip + Attached files + Continuing chip
                                Flow {
                                    visible: !!(view.model?.activeLocus) || (view.model?.attachedFiles?.length ?? 0) > 0 || (!!view.model?.continuingTask && !view.inTaskView)
                                    Layout.fillWidth: true
                                    spacing: 6

                                    S.LocusChip {
                                        visible: !!(view.model?.activeLocus)
                                        glyph: view.model?.activeLocus?.kind === "web" ? "public"
                                            : view.model?.activeLocus?.kind === "table" ? "table_chart"
                                            : view.model?.activeLocus?.kind === "files" ? "folder"
                                            : "target"
                                        label: String(view.model?.activeLocus?.label ?? "")
                                        clearable: true
                                        onCleared: if (view.model) view.model.clearLocus()
                                    }

                                    Repeater {
                                        model: view.model?.attachedFiles ?? []
                                        delegate: S.LocusChip {
                                            required property var modelData
                                            glyph: modelData.isImage ? "image" : "description"
                                            label: modelData.name
                                            clearable: true
                                            maxWidth: 200
                                            onCleared: if (view.model) view.model.removeAttachedPath(modelData.path)
                                        }
                                    }

                                    S.LocusChip {
                                        visible: !!view.model?.continuingTask && !view.inTaskView
                                        glyph: "reply"
                                        label: `Continuing: ${view.model?.continuingTask?.title ?? ""}`
                                        clearable: true
                                        maxWidth: 260
                                        onCleared: if (view.model) view.model.continuingTask = null
                                    }
                                }

                                // Auto-growing multi-line TextArea (Enter sends, Shift+Enter newline, zero white scrollbars!)
                                Flickable {
                                    id: inputFlick
                                    Layout.fillWidth: true
                                    implicitHeight: Math.max(24, Math.min(112, askInput.contentHeight + 4))
                                    contentWidth: width
                                    contentHeight: askInput.contentHeight
                                    clip: true
                                    boundsBehavior: Flickable.StopAtBounds

                                    TextArea {
                                        id: askInput
                                        width: inputFlick.width
                                        focus: true
                                        wrapMode: TextEdit.Wrap
                                        topPadding: 2
                                        bottomPadding: 2
                                        leftPadding: 0
                                        rightPadding: 6
                                        placeholderText: view.draggingFiles
                                            ? "Drop files or pictures here to attach…"
                                            : (view.model?.activeLocus)
                                                ? `Ask what to change in ${view.model.activeLocus.label}…`
                                                : (view.model?.blockReason ?? "").length > 0
                                                    ? "Ask when ready…"
                                                    : (view.inTaskView || view.model?.continuingTask)
                                                        ? "Reply to continue…"
                                                        : "Ask anything, or drop files here…"
                                        color: S.DS.inkMain
                                        placeholderTextColor: S.DS.inkMeta
                                        selectionColor: Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.28)
                                        selectedTextColor: S.DS.inkMain
                                        font.family: S.DS.fontMain
                                        font.pixelSize: 14
                                        font.hintingPreference: Font.PreferNoHinting
                                        background: Item {}

                                        onTextChanged: {
                                            if (text.endsWith("@") && (text.length === 1 || /\s@$/.test(text))) {
                                                view.aiPopoverOpen = false;
                                                view.scopeMenuOpen = false;
                                                view.objBusOpen = true;
                                            }
                                        }

                                        Keys.onPressed: event => {
                                            if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !(event.modifiers & Qt.ShiftModifier)) {
                                                view.sendPrompt();
                                                event.accepted = true;
                                            }
                                        }
                                    }
                                }

                                // Bottom controls row (ALWAYS keeps plain labels: Attach, Downloads ▾, Plan first — wraps cleanly in Flow without clipping!)
                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    spacing: 6

                                    Flow {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        spacing: 4

                                        // Agent & depth picker (plain everyday "Your agent ▾" label in both wide and split views)
                                        S.TButton {
                                            readonly property string agId: {
                                                const pref = view.inTaskView ? String(view.model?.openTask?.agent ?? "") : "";
                                                return (view.model && typeof view.model.resolveWalledAgent === "function")
                                                    ? view.model.resolveWalledAgent(pref)
                                                    : (pref || String(view.model?.activeAgentId ?? ""));
                                            }
                                            visible: view.model?.anyAgentReady ?? false
                                            text: "Your agent ▾"
                                            variant: view.aiPopoverOpen ? "subtle" : "word"
                                            compact: true
                                            tooltip: `${view.agentLabel(agId)} · ${view.depthLabel} — choose assistant & depth`
                                            onClicked: {
                                                view.objBusOpen = false;
                                                view.scopeMenuOpen = false;
                                                view.aiPopoverOpen = !view.aiPopoverOpen;
                                            }
                                        }

                                        // Attach button (ALWAYS labelled "Attach" even in split view!)
                                        S.TButton {
                                            icon: "attach_file"
                                            text: "Attach"
                                            variant: view.objBusOpen ? "subtle" : "word"
                                            compact: true
                                            tooltip: "Attach web page, kept files, screenshot, or files"
                                            onClicked: {
                                                view.aiPopoverOpen = false;
                                                view.scopeMenuOpen = false;
                                                view.objBusOpen = !view.objBusOpen;
                                            }
                                        }

                                        // Folder scope button (shown on Desk home or Files side view; hidden when editing a doc/table/web/pdf)
                                        S.TButton {
                                            readonly property string scName: view.model ? view.model.scopeLabel(view.model.selectedScope) : "Downloads"
                                            visible: !view.inTaskView && (!view.canvasOpen || String(view.model?.panelView?.kind ?? "") === "files")
                                            icon: "folder"
                                            text: `${scName} ▾`
                                            variant: view.scopeMenuOpen ? "subtle" : "word"
                                            compact: true
                                            tooltip: `Allowed folder: ${scName}`
                                            onClicked: {
                                                view.aiPopoverOpen = false;
                                                view.objBusOpen = false;
                                                view.scopeMenuOpen = !view.scopeMenuOpen;
                                            }
                                        }

                                        // Plan first toggle matching neighboring flat icon+text chrome (active state via tint only)
                                        S.TButton {
                                            visible: !view.inTaskView
                                            icon: "fact_check"
                                            text: "Plan first"
                                            variant: !!(view.model?.planMode) ? "subtle" : "word"
                                            compact: true
                                            tooltip: "Preview a read-only plan before touching files"
                                            onClicked: if (view.model) view.model.planMode = !view.model.planMode
                                        }
                                    }

                                    // Voice mic button (honest check via voiceToggleProc — never claims listening without flow-toggle!)
                                    S.TButton {
                                        Layout.alignment: Qt.AlignBottom
                                        icon: view.voiceActive ? "graphic_eq" : "mic"
                                        variant: view.voiceActive ? "subtle" : "word"
                                        compact: true
                                        pill: true
                                        tooltip: "Voice input"
                                        onClicked: {
                                            if (view.voiceActive) {
                                                view.voiceActive = false;
                                                voicePulseTimer.stop();
                                            } else {
                                                voiceToggleProc.running = false;
                                                voiceToggleProc.running = true;
                                            }
                                        }
                                    }

                                    // Circular 30x30 send button — becomes a Stop button while this open thread is working
                                    Item {
                                        id: sendBtnWrap
                                        objectName: sendBtnWrap.isWorkingThread ? "composerStopBtn" : "composerSendBtn"
                                        Layout.alignment: Qt.AlignBottom
                                        readonly property bool isWorkingThread: view.inTaskView && view.model?.openTask?.state === "working"
                                        readonly property bool ready: sendBtnWrap.isWorkingThread
                                            || (askInput.text.trim().length > 0 && (view.model?.blockReason ?? "").length === 0)
                                        implicitWidth: 30
                                        implicitHeight: 30
                                        activeFocusOnTab: sendBtnWrap.ready || activeFocus
                                        Accessible.role: Accessible.Button
                                        Accessible.name: sendBtnWrap.isWorkingThread ? "Stop this task" : "Send"
                                        Keys.onReturnPressed: if (sendBtnWrap.ready) sendBtnWrap.activate()
                                        Keys.onSpacePressed: if (sendBtnWrap.ready) sendBtnWrap.activate()
                                        function activate() {
                                            if (sendBtnWrap.isWorkingThread) {
                                                if (view.model && view.model.openTask) view.model.stopTask(view.model.openTask);
                                            } else {
                                                view.sendPrompt();
                                            }
                                        }

                                        S.MaterialSurface {
                                            anchors.fill: parent
                                            radius: S.DS.rPill
                                            role: (!sendBtnWrap.isWorkingThread && sendBtnWrap.ready) ? 2 : 1
                                            fillColor: sendBtnWrap.isWorkingThread
                                                ? S.DS.washActive
                                                : (sendBtnWrap.ready ? S.DS.accent : S.DS.washSubtle)
                                            edgeColor: (!sendBtnWrap.isWorkingThread && sendBtnWrap.ready) ? "transparent" : S.DS.hairlineSoft
                                        }

                                        S.TGlyph {
                                            anchors.centerIn: parent
                                            text: sendBtnWrap.isWorkingThread ? "stop" : "arrow_upward"
                                            size: 16
                                            ink: sendBtnWrap.isWorkingThread ? "main" : (sendBtnWrap.ready ? "onAccent" : "sec")
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            enabled: sendBtnWrap.ready
                                            cursorShape: sendBtnWrap.ready ? Qt.PointingHandCursor : Qt.ArrowCursor
                                            onClicked: sendBtnWrap.activate()
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Bottom flexible focal spacer (pairs with top focal spacer on empty Desk & empty Split View so ZERO 350px void appears)
                Item {
                    visible: centerSheet.focalCenter
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumHeight: 16
                }
            }

            // ── Slide-Over Recent Activity & Unified Undo Drawer (rounded Stratum role-4 sheet) ──
            Item {
                visible: view.activityDrawerOpen
                anchors.fill: parent
                z: 50

                // Backdrop click closes drawer
                MouseArea {
                    anchors.fill: parent
                    onClicked: view.activityDrawerOpen = false
                }

                Item {
                    anchors { right: parent.right; top: parent.top; bottom: parent.bottom; margins: 10 }
                    width: Math.min(340, Math.max(260, parent.width - 28))

                    MouseArea { anchors.fill: parent }

                    S.MaterialSurface {
                        anchors.fill: parent
                        radius: S.DS.rGroup
                        role: 4
                        fillColor: S.DS.floatingRailGround
                        edgeColor: S.DS.hairlineSoft
                        shadowStrength: 0.75
                    }

                    ColumnLayout {
                        anchors { fill: parent; margins: 14 }
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true
                            S.TText { Layout.fillWidth: true; text: "Recent activity & undo"; role: "section"; size: 14; wght: 580; ink: "main" }
                            S.TButton {
                                visible: view.cleanRecordEntries.length > 0
                                text: view.logExportedFlash ? "Copied" : "Export"
                                variant: "subtle"
                                compact: true
                                onClicked: {
                                    const txt = view.exportSystemLogText();
                                    if (txt.length > 0) {
                                        Quickshell.clipboardText = txt;
                                        view.logExportedFlash = true;
                                        logExportTimer.restart();
                                    }
                                }
                            }
                            S.TButton { icon: "close"; variant: "word"; compact: true; onClicked: view.activityDrawerOpen = false }
                        }

                        // Unified Undo stack
                        Item {
                            visible: (view.model?.unifiedUndoStack?.length ?? 0) > 0
                            Layout.fillWidth: true
                            implicitHeight: undoStackCol.implicitHeight + 16
                            S.MaterialSurface { anchors.fill: parent; radius: S.DS.rControl; role: 1; fillColor: S.DS.washActive; edgeColor: "transparent" }
                            ColumnLayout {
                                id: undoStackCol
                                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 10; rightMargin: 10 }
                                spacing: 6
                                RowLayout {
                                    Layout.fillWidth: true
                                    S.TText { Layout.fillWidth: true; text: "Ready to put back"; role: "meta"; size: 13; wght: 550; ink: "accent" }
                                    S.TButton { text: "Put back latest"; variant: "subtle"; compact: true; onClicked: if (view.model) view.model.triggerUnifiedUndo() }
                                }
                                Repeater {
                                    model: (view.model?.unifiedUndoStack ?? []).slice(0, 4)
                                    delegate: S.TText {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        text: `↶ ${modelData.label}`
                                        role: "meta"; size: 13; ink: "main"; elide: Text.ElideRight
                                    }
                                }
                            }
                        }

                        // Verified recent activity entries
                        Flickable {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            contentWidth: width
                            contentHeight: drawerLogCol.implicitHeight + 12
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds

                            ColumnLayout {
                                id: drawerLogCol
                                width: parent.width
                                spacing: 6

                                S.TText {
                                    visible: view.cleanRecordEntries.length === 0
                                    text: "No recent activity yet."
                                    role: "meta"; size: 13; ink: "meta"
                                }

                                Repeater {
                                    model: view.cleanRecordEntries.slice(0, 40)
                                    delegate: Item {
                                        id: dLogItem
                                        required property var modelData
                                        Layout.fillWidth: true
                                        implicitHeight: dLogInner.implicitHeight + 14
                                        S.MaterialSurface { anchors.fill: parent; radius: S.DS.rControl; role: 1; fillColor: S.DS.washTray; edgeColor: "transparent" }
                                        ColumnLayout {
                                            id: dLogInner
                                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 10; rightMargin: 10 }
                                            spacing: 2
                                            S.TText { Layout.fillWidth: true; text: view.recordWords(dLogItem.modelData); role: "row"; size: 13; ink: "main"; wrapMode: Text.Wrap }
                                            S.TText {
                                                Layout.fillWidth: true
                                                text: `${view.recordActorOf(dLogItem.modelData)} · ${view.timeLabel(Number(dLogItem.modelData.ts || dLogItem.modelData.at || 0))}`
                                                role: "meta"; size: 13; ink: "meta"
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ── Peer Split (>= 960px) / Immersive Focus Mode (canvasExpanded) / Full-Sheet Takeover (< 960px) ──
        Loader {
            id: sidePanelLoader
            active: !!(view.model?.panelView)
            visible: active
            z: view.overlaySidePanel ? 45 : 2
            anchors {
                top: parent.top
                bottom: parent.bottom
                right: parent.right
            }
            width: active
                ? ((view.overlaySidePanel || view.focusExpanded)
                    ? parent.width
                    : (item ? item.implicitWidth : 0))
                : 0
            source: "assistant/AssistantSidePanel.qml"
            onLoaded: {
                item.model = Qt.binding(() => view.model);
                item.maxWidth = Qt.binding(() => (view.overlaySidePanel || view.focusExpanded)
                    ? view.width
                    : Math.max(360, Math.min(760, Math.floor(view.width * 0.56))));
                item.over = Qt.binding(() => view.overlaySidePanel);
                if ("expanded" in item) {
                    item.expanded = Qt.binding(() => view.focusExpanded);
                }
                if (item.toggleExpandRequested) {
                    item.toggleExpandRequested.connect(() => view.toggleCanvasExpanded());
                }
            }
        }

        // ── IMMERSIVE FOCUS MODE: Floating AI Thread Drawer (Plane+1 opaque, rises directly above floatingAiPill) ──
        Item {
            id: floatingAiDrawer
            objectName: "floatingAiDrawer"
            visible: view.focusExpanded && view.floatingDrawerOpen
            z: 47
            anchors {
                horizontalCenter: parent.horizontalCenter
                bottom: floatingAiPill.top
                bottomMargin: 10
            }
            width: Math.min(580, Math.max(320, parent.width - 64))
            height: Math.min(380, Math.max(200, Math.floor(parent.height * 0.46)))

            MouseArea { anchors.fill: parent }

            // 100% opaque backing ensures zero document bleed-through behind Plane+1 glass shader
            Rectangle {
                anchors.fill: parent
                radius: S.DS.rGroup
                color: Qt.rgba(
                    Qt.color(S.DS.floatingRailGround).r,
                    Qt.color(S.DS.floatingRailGround).g,
                    Qt.color(S.DS.floatingRailGround).b,
                    1.0
                )
            }

            S.MaterialSurface {
                anchors.fill: parent
                radius: S.DS.rGroup
                role: 3
                fillColor: Qt.rgba(
                    Qt.color(S.DS.floatingRailGround).r,
                    Qt.color(S.DS.floatingRailGround).g,
                    Qt.color(S.DS.floatingRailGround).b,
                    1.0
                )
                edgeColor: S.DS.hairlineSoft
                shadowStrength: 0.85
            }

            ColumnLayout {
                anchors { fill: parent; margins: 12 }
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Rectangle {
                        visible: (view.model?.openTask?.state === "working") || (view.model?.inProgressTasks?.length ?? 0) > 0
                        Layout.preferredWidth: 7
                        Layout.preferredHeight: 7
                        radius: 3.5
                        color: S.DS.accent
                    }

                    S.TText {
                        Layout.fillWidth: true
                        text: view.inTaskView
                            ? String(view.model?.openTask?.title || "Conversation")
                            : `Working on ${view.companionInfo(view.model?.panelView).title}`
                        role: "section"; size: 14; wght: 580; ink: "main"
                        elide: Text.ElideRight
                    }

                    S.TButton {
                        icon: "close_fullscreen"
                        text: "Back to split view"
                        variant: "word"
                        compact: true
                        onClicked: view.toggleCanvasExpanded()
                    }

                    S.TButton {
                        icon: "close"
                        variant: "word"
                        compact: true
                        tooltip: "Hide conversation (Esc)"
                        onClicked: view.floatingDrawerOpen = false
                    }
                }

                // Status / offline notice inside the drawer when expanded
                S.TText {
                    visible: focusModeNoticeBanner.focusBannerMsg.length > 0
                    Layout.fillWidth: true
                    text: focusModeNoticeBanner.focusBannerMsg
                    textFormat: Text.PlainText
                    role: "meta"; size: 12; ink: "sec"
                    wrapMode: Text.Wrap
                }

                Item {
                    visible: (view.model?.needsYouItems?.length ?? 0) > 0
                    Layout.fillWidth: true
                    implicitHeight: 36

                    S.MaterialSurface {
                        anchors.fill: parent
                        radius: S.DS.rControl
                        role: 1
                        fillColor: S.DS.washActive
                        edgeColor: "transparent"
                    }

                    RowLayout {
                        anchors { fill: parent; leftMargin: 10; rightMargin: 8 }
                        spacing: 8
                        Rectangle { Layout.preferredWidth: 6; Layout.preferredHeight: 6; radius: 3; color: S.DS.accent }
                        S.TText {
                            Layout.fillWidth: true
                            text: `${view.model?.needsYouItems?.length ?? 0} action waiting for your yes`
                            role: "meta"; size: 13; wght: 520; ink: "main"; elide: Text.ElideRight
                        }
                        S.TButton {
                            text: "Review"
                            variant: "subtle"
                            compact: true
                            onClicked: view.toggleCanvasExpanded()
                        }
                    }
                }

                // Live conversation thread (exact same openTask + threadItems + diff/put-back actions as split view!)
                Flickable {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    contentWidth: width
                    contentHeight: drawerThreadCol.implicitHeight + 8
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: StyledScrollBar {}

                    ColumnLayout {
                        id: drawerThreadCol
                        width: parent.width
                        spacing: 8

                        Loader {
                            id: floatingTaskViewLoader
                            visible: view.inTaskView
                            active: view.focusExpanded && view.floatingDrawerOpen && view.inTaskView
                            Layout.fillWidth: true
                            source: "assistant/AssistantTaskView.qml"
                            onLoaded: {
                                item.model = Qt.binding(() => view.model);
                                item.task = Qt.binding(() => view.model?.openTask ?? null);
                                item.openInProjects.connect(sid => view.openSessionInProjects(sid));
                                item.automationRequested.connect(task => {
                                    view.canvasExpanded = false;
                                    view.floatingDrawerOpen = false;
                                    view.compileTaskToAutomation(task);
                                });
                            }
                        }

                        // Contextual suggestions when no conversation turn has started yet
                        ColumnLayout {
                            visible: !view.inTaskView
                            Layout.fillWidth: true
                            spacing: 4

                            Repeater {
                                model: view.companionInfo(view.model?.panelView).prompts
                                delegate: Item {
                                    id: flPromptRow
                                    required property var modelData
                                    Layout.fillWidth: true
                                    implicitHeight: 36
                                    activeFocusOnTab: true
                                    Keys.onReturnPressed: flPromptRow.run()
                                    Keys.onSpacePressed: flPromptRow.run()
                                    function run() {
                                        if (!view.model) return;
                                        if (view.model.anyAgentReady) {
                                            view.model.submitAsk(flPromptRow.modelData.prompt, null, null);
                                        } else {
                                            floatingAskInput.text = flPromptRow.modelData.prompt;
                                            floatingAskInput.forceActiveFocus();
                                        }
                                    }

                                    S.MaterialSurface {
                                        anchors.fill: parent
                                        radius: S.DS.rControl
                                        role: 1
                                        fillColor: S.DS.washHover
                                        edgeColor: "transparent"
                                        opacity: (flPromptMa.containsMouse || flPromptRow.activeFocus) ? 0.95 : 0.0
                                        Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                                    }

                                    RowLayout {
                                        anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                                        spacing: 10
                                        S.TGlyph { text: flPromptRow.modelData.icon; size: 15; ink: "accent" }
                                        S.TText {
                                            Layout.fillWidth: true
                                            text: flPromptRow.modelData.label
                                            role: "row"; size: 13; ink: "main"; elide: Text.ElideRight
                                        }
                                        S.TGlyph {
                                            visible: flPromptMa.containsMouse || flPromptRow.activeFocus
                                            text: "arrow_forward"; size: 14; ink: "meta"
                                        }
                                    }

                                    MouseArea {
                                        id: flPromptMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: flPromptRow.run()
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ── IMMERSIVE FOCUS MODE: Floating Status / Offline Notice Banner (visible even when drawer is closed!) ──
        Item {
            id: focusModeNoticeBanner
            objectName: "focusModeNoticeBanner"
            readonly property string focusBannerMsg: {
                const sn = String(view.model?.statusNote ?? "").trim();
                if (sn.length > 0) return sn;
                if (!(view.model?.online ?? true)) return "Offline — document editing still works here.";
                if (!(view.model?.connected ?? false)) return "Reconnecting to local service…";
                return "";
            }
            visible: view.focusExpanded && focusBannerMsg.length > 0 && !view.floatingDrawerOpen
            z: 49
            anchors {
                horizontalCenter: parent.horizontalCenter
                bottom: floatingAiPill.top
                bottomMargin: 8
            }
            width: Math.min(540, Math.max(260, Math.min(parent.width - 72, focusNoticeLbl.implicitWidth + 28)))
            implicitHeight: focusNoticeLbl.implicitHeight + 16
            height: implicitHeight

            Rectangle {
                anchors.fill: parent
                radius: S.DS.rControl
                color: Qt.rgba(
                    Qt.color(S.DS.floatingRailGround).r,
                    Qt.color(S.DS.floatingRailGround).g,
                    Qt.color(S.DS.floatingRailGround).b,
                    0.98
                )
            }

            S.MaterialSurface {
                anchors.fill: parent
                radius: S.DS.rControl
                role: 3
                fillColor: Qt.rgba(
                    Qt.color(S.DS.floatingRailGround).r,
                    Qt.color(S.DS.floatingRailGround).g,
                    Qt.color(S.DS.floatingRailGround).b,
                    0.98
                )
                edgeColor: S.DS.hairlineSoft
                shadowStrength: 0.72
            }

            S.TText {
                id: focusNoticeLbl
                objectName: "focusModeNoticeText"
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 14; rightMargin: 14 }
                text: focusModeNoticeBanner.focusBannerMsg
                textFormat: Text.PlainText
                role: "meta"; size: 13; wght: 500; ink: "main"
                wrapMode: Text.Wrap
            }
        }

        // ── IMMERSIVE FOCUS MODE: Floating Bottom AI Pill (Plane+1 MaterialSurface role 3, pill radius) ──
        Item {
            id: floatingAiPill
            objectName: "floatingAiPill"
            visible: view.focusExpanded
            z: 48
            anchors {
                horizontalCenter: parent.horizontalCenter
                bottom: parent.bottom
                bottomMargin: 16
            }
            width: Math.min(580, Math.max(320, parent.width - 64))
            implicitHeight: 46
            height: implicitHeight

            // Opaque backing under Plane+1 pill shader so underlying document text stays crisp & never bleeds through
            Rectangle {
                anchors.fill: parent
                radius: S.DS.rPill
                color: Qt.rgba(
                    Qt.color(S.DS.floatingRailGround).r,
                    Qt.color(S.DS.floatingRailGround).g,
                    Qt.color(S.DS.floatingRailGround).b,
                    0.98
                )
            }

            S.MaterialSurface {
                anchors.fill: parent
                radius: S.DS.rPill
                role: 3
                fillColor: Qt.rgba(
                    Qt.color(S.DS.floatingRailGround).r,
                    Qt.color(S.DS.floatingRailGround).g,
                    Qt.color(S.DS.floatingRailGround).b,
                    0.98
                )
                edgeColor: floatingAskInput.activeFocus ? S.DS.hairlineAccent : S.DS.hairlineSoft
                shadowStrength: 0.90
            }

            RowLayout {
                anchors { fill: parent; leftMargin: 12; rightMargin: 8 }
                spacing: 6

                // Active LocusChip when text / cell / pin is selected
                S.LocusChip {
                    visible: !!(view.model?.activeLocus)
                    glyph: view.model?.activeLocus?.kind === "web" ? "public"
                        : view.model?.activeLocus?.kind === "table" ? "table_chart"
                        : view.model?.activeLocus?.kind === "files" ? "folder"
                        : "target"
                    label: String(view.model?.activeLocus?.label ?? "")
                    clearable: true
                    maxWidth: 150
                    onCleared: if (view.model) view.model.clearLocus()
                }

                // One-line input ("Ask about <title>…") — Enter sends into the SAME conversation
                Item {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 80
                    Layout.fillHeight: true

                    TextInput {
                        id: floatingAskInput
                        renderType: Text.NativeRendering
                        anchors { fill: parent; leftMargin: 4; rightMargin: 4 }
                        verticalAlignment: Text.AlignVCenter
                        color: S.DS.inkMain
                        selectionColor: Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.28)
                        selectedTextColor: S.DS.inkMain
                        font.family: S.DS.fontMain
                        font.pixelSize: 14
                        font.hintingPreference: Font.PreferNoHinting
                        clip: true

                        Keys.onReturnPressed: event => {
                            view.sendFloatingPrompt();
                            event.accepted = true;
                        }
                        Keys.onEnterPressed: event => {
                            view.sendFloatingPrompt();
                            event.accepted = true;
                        }
                        Keys.onPressed: event => {
                            if ((event.modifiers & Qt.ControlModifier) && !(event.modifiers & Qt.ShiftModifier) && event.key === Qt.Key_K) {
                                view.floatingDrawerOpen = !view.floatingDrawerOpen;
                                event.accepted = true;
                                return;
                            }
                            if ((event.modifiers & Qt.ControlModifier) && (event.modifiers & Qt.ShiftModifier) && event.key === Qt.Key_F) {
                                view.toggleCanvasExpanded();
                                event.accepted = true;
                                return;
                            }
                        }

                        S.TText {
                            visible: floatingAskInput.text.length === 0
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                            text: (view.model?.activeLocus)
                                ? `Ask about ${view.model.activeLocus.label}…`
                                : `Ask about ${view.companionInfo(view.model?.panelView).title}…`
                            role: "row"; size: 14; ink: "meta"
                            elide: Text.ElideRight
                        }
                    }
                }

                // Thread toggle with live working dot (Ctrl+K)
                Item {
                    id: pillThreadBtn
                    implicitWidth: 30
                    implicitHeight: 30
                    activeFocusOnTab: true
                    Keys.onReturnPressed: view.floatingDrawerOpen = !view.floatingDrawerOpen
                    Keys.onSpacePressed: view.floatingDrawerOpen = !view.floatingDrawerOpen

                    readonly property bool isWorking: (view.model?.openTask?.state === "working")
                        || (view.model?.inProgressTasks?.length ?? 0) > 0

                    S.MaterialSurface {
                        anchors.fill: parent
                        radius: S.DS.rPill
                        role: 1
                        fillColor: view.floatingDrawerOpen ? S.DS.washActive : S.DS.washHover
                        edgeColor: "transparent"
                        opacity: (view.floatingDrawerOpen || pillThreadMa.containsMouse || pillThreadBtn.activeFocus) ? 1.0 : 0.0
                        Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                    }

                    S.TGlyph {
                        anchors.centerIn: parent
                        text: "forum"
                        size: 16
                        ink: view.floatingDrawerOpen ? "accent" : "sec"
                    }

                    Rectangle {
                        visible: pillThreadBtn.isWorking || (view.model?.needsYouItems?.length ?? 0) > 0
                        anchors { right: parent.right; top: parent.top; margins: 4 }
                        width: 6; height: 6; radius: 3
                        color: S.DS.accent
                    }

                    MouseArea {
                        id: pillThreadMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: view.floatingDrawerOpen = !view.floatingDrawerOpen
                    }
                }

                // Voice mic button
                S.TButton {
                    icon: view.voiceActive ? "graphic_eq" : "mic"
                    variant: view.voiceActive ? "subtle" : "word"
                    compact: true
                    pill: true
                    tooltip: "Voice input"
                    onClicked: {
                        if (view.voiceActive) {
                            view.voiceActive = false;
                            voicePulseTimer.stop();
                        } else {
                            voiceToggleProc.running = false;
                            voiceToggleProc.running = true;
                        }
                    }
                }

                // Send / Stop button in floating pill (becomes Stop while open thread works)
                Item {
                    id: pillSendWrap
                    readonly property bool isWorkingThread: view.inTaskView && view.model?.openTask?.state === "working"
                    readonly property bool ready: pillSendWrap.isWorkingThread
                        || (floatingAskInput.text.trim().length > 0 && (view.model?.blockReason ?? "").length === 0)
                    implicitWidth: 30
                    implicitHeight: 30
                    activeFocusOnTab: pillSendWrap.ready || activeFocus
                    Keys.onReturnPressed: if (pillSendWrap.ready) pillSendWrap.activate()
                    Keys.onSpacePressed: if (pillSendWrap.ready) pillSendWrap.activate()
                    function activate() {
                        if (pillSendWrap.isWorkingThread) {
                            if (view.model && view.model.openTask) view.model.stopTask(view.model.openTask);
                        } else {
                            view.sendFloatingPrompt();
                        }
                    }

                    S.MaterialSurface {
                        anchors.fill: parent
                        radius: S.DS.rPill
                        role: (!pillSendWrap.isWorkingThread && pillSendWrap.ready) ? 2 : 1
                        fillColor: pillSendWrap.isWorkingThread
                            ? S.DS.washActive
                            : (pillSendWrap.ready ? S.DS.accent : S.DS.washSubtle)
                        edgeColor: (!pillSendWrap.isWorkingThread && pillSendWrap.ready) ? "transparent" : S.DS.hairlineSoft
                    }

                    S.TGlyph {
                        anchors.centerIn: parent
                        text: pillSendWrap.isWorkingThread ? "stop" : "arrow_upward"
                        size: 16
                        ink: pillSendWrap.isWorkingThread ? "main" : (pillSendWrap.ready ? "onAccent" : "sec")
                    }

                    MouseArea {
                        anchors.fill: parent
                        enabled: pillSendWrap.ready
                        cursorShape: pillSendWrap.ready ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: pillSendWrap.activate()
                    }
                }

                // Quiet "Back to split view" exit button
                S.TButton {
                    icon: "close_fullscreen"
                    variant: "word"
                    compact: true
                    pill: true
                    tooltip: "Back to split view"
                    onClicked: view.toggleCanvasExpanded()
                }
            }
        }
    }
}
