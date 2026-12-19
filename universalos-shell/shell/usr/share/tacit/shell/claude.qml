//@ pragma UseQApplication
//@ pragma AppId praxis
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000
//@ pragma Env MALLOC_ARENA_MAX=2

// The Claude app: every agent session on this machine, running or past, in one tiled window
// on the shell's design language. Its own instance (`qs -p ~/.config/quickshell/tacit/claude.qml`)
// like the code editor. Sessions run in agent-host, so closing this window
// never stops an agent.

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S
import "modules/claude"
import "modules/claude/assistant/state" as AState
import "modules/claude/assistant/chrome" as AChrome
import "modules/claude/Titles.js" as Titles

ApplicationWindow {
    id: root

    property var history: []       // host history, noise left out
    property var found: []         // full-text hits for the current query
    // reading every transcript can take seconds (one long session is hundreds of MB): the list says
    // so meanwhile, and says so when nothing was found
    property bool searching: false
    property string searchError: ""   // why the transcript search failed: the list says so rather than "Nothing found"
    property var selected: null
    property bool panelOpen: false   // the side panel (Files, Review)
    // the panel slides out of the window's right edge and back, on the rail's curve; docked, the
    // conversation eases aside with it
    property real panelShown: root.panelOpen && root.selected !== null ? 1 : 0
    Behavior on panelShown {
        NumberAnimation {
            duration: root.panelShown > 0.5 ? S.DS.dur(260) : S.DS.dur(180)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.panelShown > 0.5 ? S.DS.easeArrive : S.DS.easeLeave
        }
    }
    readonly property var folders: {
        const seen = {}, out = [{ path: root.home, name: "Home" }];
        seen[root.home] = true;
        for (const s of root.history) {
            const c = s.cwd || "";
            if (!c.startsWith("/") || seen[c] || c.includes("/.claude/worktrees/")) continue;
            seen[c] = true;
            out.push({ path: c, name: c.split("/").pop() });
            if (out.length >= 12) break;
        }
        return out;
    }
    // A fresh session in a folder: the one given, else the open session's, else Home; with the agent
    // last started there.
    function newSession(fkey) {
        root.railHalfTilePeek = false;
        let k = fkey || "";
        const cur = root.selected;
        if (!k.startsWith("/") && cur) k = cur.fresh ? fm.folderForPath(cur.cwd || "") : fm.folderOf(cur.id);
        if (!k.startsWith("/")) k = cur && (cur.cwd || "").startsWith("/") ? cur.cwd : root.home;
        const sel = { fresh: true, id: "", cwd: k, tool: fm.agentFor(k), title: "New session" };
        root.selected = sel;
        root.resolveAgent(sel);
        conv.focusComposer();
    }
    // Which agent a fresh session starts with: a kept folder default, else the one last started in
    // that folder (set above), else what the host resolves (Everywhere, else Claude). The host's
    // answer replaces the fresh session only while it is still the open one; a pick replaces it first.
    function resolveAgent(sel) {
        if (!accounts.available) return;
        accounts.resolve(sel.cwd, "", r => {
            if (!r || root.selected !== sel || !r.agent) return;
            const kept = String(r.from?.agent ?? "").startsWith("folder:");
            if (!kept && fm.agent[fm.folderForPath(sel.cwd)] !== undefined) return;
            if (r.agent !== sel.tool) root.selected = Object.assign({}, sel, { tool: r.agent });
        });
    }
    // A drop on a folder: a fresh session there with the files or the page, waiting for your words.
    function startIn(fkey, drop) {
        const paths = drop?.paths ?? [];
        root.newSession(fkey);
        if (paths.length) conv.take(paths);
        if (drop?.page && typeof conv.prefill === "function") conv.prefill(`Page: ${drop.page.title} ${drop.page.url}`);
        if ("desktopContext" in conv) conv.desktopContext = provenance.contextBlock(paths);
        conv.focusComposer();
    }
    readonly property string home: Quickshell.env("HOME")

    visible: true
    // An app does not reload itself when a file in the shared config changes: a reload rebuilt the
    // window as visible, so every deploy (even one only for the shell) popped a closed app back up.
    // New code arrives the next time the app starts.
    Binding { target: Quickshell; property: "watchFiles"; value: false }
    // The window is this app by name, so the taskbar, the window switcher and window rules can
    // tell it from the editor and from Files (its appId is `praxis`).
    title: root.mode === "assistant" ? "Assistant — Praxis" : (root.selected ? `${root.titleOf(root.selected)} — Praxis` : "Praxis")
    color: "transparent"

    // Top two-place switch: Assistant | Projects (async persisted state — zero startup disk stall)
    // First launch (no saved claude-mode.txt) lands in Assistant so new people see onboarding;
    // anyone who last used Projects returns straight to Projects.
    property bool _modeExplicitlySet: false
    property bool _modeResolved: false
    PersistedState {
        id: modeState
        path: `${Directories.state}/user/claude-mode.txt`
        fallback: "assistant"
        onReady: val => {
            if (!root._modeExplicitlySet) {
                const m = String(val || "").trim();
                if (m === "assistant" || m === "projects") root.mode = m;
            }
            root._modeResolved = true;
        }
    }
    property string mode: "assistant"
    function setMode(v) {
        const next = v === "assistant" ? "assistant" : "projects";
        root._modeExplicitlySet = true;
        root._modeResolved = true;
        if (root.mode === next) return;
        root.mode = next;
        root.railHalfTilePeek = false;
        modeState.save(next + "\n");
        if (typeof root.closePrefs === "function") root.closePrefs();
        if (next === "assistant") {
            cove.close();
            root.panelOpen = false;
            assistantModel.refresh();
            if (typeof assistantViewLoader !== "undefined" && assistantViewLoader.item) {
                if (typeof assistantViewLoader.item.resetToAssistant === "function")
                    assistantViewLoader.item.resetToAssistant();
                Qt.callLater(() => { if (assistantViewLoader.item) assistantViewLoader.item.focusInput(); });
            }
        } else {
            if (typeof host !== "undefined" && host.connected && typeof root.refresh === "function")
                root.refresh();
            if (typeof conv !== "undefined" && typeof conv.focusComposer === "function")
                Qt.callLater(() => conv.focusComposer());
        }
    }
    function openAgentSetup(agent) {
        if (!accounts.available) { accounts.openSettings(); return; }
        const step = accounts.stepOf(agent, "");
        const defAcc = accounts.defaultAccount(agent);
        if (step === "notInstalled" || step === "needsNode") {
            accounts.installAgent(agent, step === "needsNode");
            accounts.openSettings();
        } else if ((step === "signedOut" || step === "expired") && defAcc) {
            accounts.login(defAcc.id, "browser", "", r => {
                if (r?.ev === "error") accounts.openSettings();
            });
        } else {
            accounts.openSettings();
        }
    }

    // ── the window's own shape, as Files remembers its own (services/Files.qml windowState) ──
    FileView {
        id: shapeFile
        path: `${Directories.state}/user/claude-window.txt`
        printErrors: false
        onLoaded: {
            const s = (shapeFile.text() || "").trim().split(/\s+/).map(Number);
            if (s.length === 2 && s[0] >= 480 && s[1] >= 420) { root.width = s[0]; root.height = s[1]; }
        }
    }
    minimumWidth: 480
    minimumHeight: 420
    width: 1280
    height: 820
    function rememberShape() {
        if (root.width >= 480 && root.height >= 420)
            shapeFile.setText(`${Math.round(root.width)} ${Math.round(root.height)}\n`);
    }
    property bool closePromptOpen: false
    property string closePromptReason: ""
    property bool forceQuitConfirmed: false
    property bool _prefsRequested: false
    property string _pendingPrefsFolder: ""
    readonly property bool prefsOpen: Boolean(prefsSheetLoader.item && prefsSheetLoader.item.open)
    readonly property bool modalOverlayOpen: root.prefsOpen || root.closePromptOpen
    readonly property bool hasAssistantDirty: !!(typeof assistantViewLoader !== "undefined" && assistantViewLoader.active && assistantViewLoader.item && assistantViewLoader.item.hasUnsavedChanges)
    function flushAssistantPendingSaves() {
        if (typeof assistantViewLoader !== "undefined" && assistantViewLoader.active && assistantViewLoader.item && typeof assistantViewLoader.item.flushPendingSaves === "function")
            assistantViewLoader.item.flushPendingSaves();
    }
    // Closing ends the app, unless Assistant has unsaved edits/drafts (closeConfirmDialog always takes priority
    // over hiding for a Projects draft) or Projects has an unsent draft.
    onClosing: close => {
        if (typeof root.flushAssistantPendingSaves === "function") root.flushAssistantPendingSaves();
        if (root.forceQuitConfirmed) { root.visible = false; Qt.quit(); return; }
        if (root.closePromptOpen || root.hasAssistantDirty) {
            close.accepted = false;
            if (!root.closePromptOpen) {
                root.closePromptReason = (typeof assistantViewLoader !== "undefined" && assistantViewLoader.item && assistantViewLoader.item.unsavedSummary)
                    ? assistantViewLoader.item.unsavedSummary
                    : "You have unsaved changes in Assistant.";
                root.closePromptOpen = true;
            }
            root.visible = true;
            return;
        }
        if (conv.hasDraft) return;
        root.visible = false;
        Qt.quit();
    }
    // Closed with a message queued behind the turn or on its way, the instance stays to send it and ends once it has gone
    Connections {
        target: conv
        ignoreUnknownSignals: true
        function onHasDraftChanged() { if (!conv.hasDraft && !root.visible && !root.hasAssistantDirty) Qt.callLater(() => { if (!conv.hasDraft && !root.visible && !root.hasAssistantDirty) Qt.quit(); }); }
    }
    onVisibleChanged: if (!root.visible) { if (typeof root.flushAssistantPendingSaves === "function") root.flushAssistantPendingSaves(); root.rememberShape(); fm.flushDeletes(); }
    onActiveChanged: if (root.active && root.mode === "projects") presence.refresh()

    // Lightweight fallback stubs so Projects-mode widgets (SessionList, Conversation, SidePanel,
    // RailMenu, MediaViewer) stay uninstantiated while running in Assistant mode (lean 4 GB footprint).
    QtObject {
        id: _convStub
        readonly property bool hasDraft: false
        readonly property var queued: []
        readonly property bool busy: false
        readonly property bool locked: false
        readonly property bool working: false
        readonly property bool running: false
        readonly property var pending: []
        readonly property string pendingUser: ""
        readonly property string partialText: ""
        readonly property string partialThinking: ""
        readonly property int offset: 0
        readonly property int itemCount: 0
        readonly property int total: 0
        readonly property var changes: ({ files: [], add: 0, del: 0 })
        function focusComposer() {}
        function take(paths) {}
        function prefill(text) {}
        function opened() {}
        function find(q) {}
        function findWhenRead(q) {}
        function openFind() {}
        function openRunCove() {}
        function openAgentCove(setup) {}
        function typeInto(e) {}
        function send(text) { return false; }
    }
    QtObject {
        id: _railStub
        readonly property string query: ""
        readonly property string filter: ""
        readonly property bool filtering: false
        readonly property bool frozen: false
        readonly property bool expanded: false
        readonly property bool focused: false
        readonly property bool wantsExpanded: false
        readonly property string targetPurpose: ""
        function notice(msg, act) {}
        function setQuery(q) {}
        function focusSearch() {}
        function showIndex(i) {}
        function startRename(k, t) {}
        function rowOf(k) { return null; }
        function openCove(k, v, fromWin, rowObj, origin) {}
        function startTargets(p, meta, data, kb) {}
        function cursorFolder() { return ""; }
        function move(delta) {}
        function coveDismissed() {}
    }
    QtObject {
        id: _sideStub
        readonly property bool visible: false
        readonly property int chosenWidth: 360
        readonly property int implicitWidth: 360
        readonly property real targetWidth: 360
        readonly property bool widening: false
        readonly property string shownTab: ""
        property string tab: ""
        readonly property var review: ({ openCommit: function() {}, shownFiles: [], comments: [], rel: function() { return ""; } })
        function openFile(p, l, q) {}
    }
    QtObject {
        id: _coveStub
        readonly property string mode: ""
        readonly property var row: null
        readonly property var vrow: null
        function close() {}
    }
    QtObject {
        id: _mediaStub
        function show(p) {}
    }
    readonly property var conv: projectsWorkspaceLoader.item ? projectsWorkspaceLoader.item.conv : _convStub
    readonly property var rail: projectsWorkspaceLoader.item ? projectsWorkspaceLoader.item.rail : _railStub
    readonly property var side: projectsWorkspaceLoader.item ? projectsWorkspaceLoader.item.side : _sideStub
    readonly property var cove: projectsWorkspaceLoader.item ? projectsWorkspaceLoader.item.cove : _coveStub
    readonly property var mediaViewer: projectsWorkspaceLoader.item ? projectsWorkspaceLoader.item.mediaViewer : _mediaStub

    Component.onCompleted: MaterialThemeLoader.reapplyTheme()

    Host {
        id: host
        // `active` is keyboard focus, not visibility: an agent normally runs in a terminal while
        // this window is watched from beside it, so the roster stays on a 20 s floor whenever the
        // window is on screen and only quickens while it also has the keyboard.
        pollInterval: root.active ? 10000 : 20000
        // closed, the window only hides: the roster (a `claude` start every 10-20 s, 1.3 % of a core) is read
        // while it is on screen, and at once when it is shown again; hidden, while a queued message waits to be sent
        // (it waits for a turn the previous host's process is finishing, known from the roster alone)
        roster: (root.visible && root.mode !== "assistant") || conv.queued.length > 0
        active: root.visible || conv.queued.length > 0
        wantItems: false
        onConnectedChanged: if (connected && root.mode === "projects") root.refresh()
        onHistoryChanged: if (root.mode === "projects") root.refresh()
    }
    // Explicit root aliases prevent QML self-shadowing (`host: host`) inside nested Loader Components.
    readonly property alias hostClient: host
    readonly property alias accountsClient: accounts
    readonly property alias provenanceClient: provenance
    readonly property alias presenceClient: presence

    // Accounts, installs and defaults, kept by agent-host; the box, the first-run notice and the
    // preferences sheet read it.
    AccountsModel { id: accounts; host: root.hostClient }
    // Lightweight connectivity state for Assistant offline mode (avoids loading all 92 qs.services singletons)
    QtObject {
        id: netState
        property string connectivity: "full"
    }
    Process {
        id: netCheck
        command: ["nmcli", "-t", "-f", "CONNECTIVITY", "g"]
        stdout: StdioCollector {
            onStreamFinished: {
                const s = (this.text || "").trim().toLowerCase();
                if (s.length) netState.connectivity = s;
            }
        }
    }
    Timer {
        running: root.visible && root.mode === "assistant"
        interval: 60000
        repeat: true
        triggeredOnStart: false
        onTriggered: { netCheck.running = false; netCheck.running = true; }
    }
    Timer {
        running: root.visible && root.mode === "assistant"
        interval: 2500
        repeat: false
        onTriggered: { netCheck.running = false; netCheck.running = true; }
    }
    // Lightweight Assistant status shim (real Assistant state lives inside AssistantShellHost's AssistantStore;
    // avoids compiling/instantiating the legacy 4,000-line AssistantModel.qml on startup).
    QtObject {
        id: assistantModel
        readonly property bool online: netState.connectivity !== "none"
        readonly property bool anyActive: Boolean(assistantViewLoader.item && assistantViewLoader.item.store && assistantViewLoader.item.store.taskRunning)
        readonly property int needsYouCount: (assistantViewLoader.item && assistantViewLoader.item.store) ? Number(assistantViewLoader.item.store.effectiveNeedsYouCount || 0) : 0
        readonly property string openTaskId: (assistantViewLoader.item && assistantViewLoader.item.openTaskId) ? String(assistantViewLoader.item.openTaskId) : ""
        readonly property var needsYouItems: []
        readonly property var refresh: function() {
            if (typeof assistantViewLoader !== "undefined" && assistantViewLoader.item && assistantViewLoader.item.store
                    && typeof assistantViewLoader.item.store.refresh === "function")
                assistantViewLoader.item.store.refresh();
        }
        function closeTaskView() {}
        function setCustomScope(path) {}
        function addAttachedPaths(paths) {}
    }
    // triggeredOnStart: coming back to the window is when the list is most likely to be stale, and
    // that is exactly when this timer starts
    Timer { running: root.visible && host.connected && root.mode === "projects"; interval: 20000; repeat: true; triggeredOnStart: true; onTriggered: root.refresh() }

    // Finishing and asking are announced by the shell's notch (services/Claude.qml), which
    // knows whether this window is showing that session: no notifications from here.

    // Shared Tacit window ground (eliminates synchronous startup disk read)
    readonly property color termBase: Tacit.windowGround
    // the frosted window as every Tacit app has it (Tacit.windowSeeThrough); what turned text grey on grey was
    // Hyprland dimming it again when unfocused, which custom/rules.lua now overrides for Praxis
    readonly property color material: ColorUtils.transparentize(root.termBase, Tacit.windowSeeThrough)
    // a sheet over the conversation (the folded list opened, the panel with no room beside it): the
    // frosted window's look, solid, so the text under it cannot show through
    readonly property color overlay: ColorUtils.mix(root.termBase, Appearance.m3colors.m3primaryContainer, 0.8)

    // ── the sidebar's fold, as Files' rail: "auto" (folded when the window is narrow), or what
    // the toggle / Ctrl+B last chose ─────────────────────────────────────────
    PersistedState {
        id: railState
        path: `${Directories.state}/user/claude-rail.txt`
        fallback: "auto"
        onReady: val => {
            const v = String(val || "").trim();
            if (v.length) root.railPref = v;
        }
    }
    property string railPref: "auto"
    property bool railHalfTilePeek: false
    onWidthChanged: if (root.width >= 900 && root.railHalfTilePeek) root.railHalfTilePeek = false
    // the side panel open in a narrow window: the sessions fold so the conversation keeps room
    readonly property bool railCompact: root.railPref === "compact" || root.width < 900 || (root.panelOpen && root.railPref !== "full" && root.width < 1200)
    // Unified Plane -1 rail width across BOTH Assistant & Projects (82px folded keeps 13..69 Concept C discs centered inside Plane -1)
    readonly property int activeRailW: root.railCompact ? S.DS.railFoldedW : 260
    property string assistantPlace: "today"
    // Room for the panel beside a readable conversation (420 px): it docks onto Plane 0-R; otherwise it overlays
    readonly property bool panelDocked: root.width - root.activeRailW - (root.mode === "assistant" ? 380 : Math.max(320, side.chosenWidth)) >= 420
    readonly property int assistantPrefsInspectorW: root.mode === "assistant" && root.panelDocked && prefsSheetLoader.item && prefsSheetLoader.item.visible
        ? Math.round(prefsSheetLoader.item.panelWidth * prefsSheetLoader.item.shown)
        : 0
    readonly property int activeInspectorW: root.panelDocked
        ? Math.round(Math.max(root.mode === "projects" && side.visible ? side.implicitWidth * root.panelShown : 0,
                              prefsSheetLoader.item && prefsSheetLoader.item.visible ? prefsSheetLoader.item.panelWidth * prefsSheetLoader.item.shown : 0))
        : 0
    // the panel's buttons: the same one again closes it, another switches to it
    function togglePanel(tab) {
        if (root.panelOpen && side.shownTab === tab) root.panelOpen = false;
        else { side.tab = tab; root.panelOpen = true; }
    }
    function setRailPref(v) { railState.save(v + "\n"); root.railPref = v; }
    function toggleRail() {
        if (root.prefsOpen) root.closePrefs();
        if (root.mode === "assistant") {
            if (assistantViewLoader.item && typeof assistantViewLoader.item.toggleRail === "function")
                assistantViewLoader.item.toggleRail();
            return;
        }
        if (root.width < 900) {
            if (root.railHalfTilePeek || rail.wantsExpanded) {
                root.railHalfTilePeek = false;
                cove.close();
                if (rail.wantsExpanded) conv.focusComposer();
            } else {
                root.railHalfTilePeek = true;
            }
            return;
        }
        if (root.railCompact) {
            root.railHalfTilePeek = false;
            root.setRailPref("full");
        } else {
            root.railHalfTilePeek = false;
            cove.close();
            if (rail.wantsExpanded) conv.focusComposer();
            root.setRailPref("compact");
        }
    }

    // a short title made from the first message again (agent-host's "retitle"; a rename is kept)
    function retitle(id) {
        host.request({ op: "retitle", id: id }, m => {
            if (m.ev !== "renamed") { rail.notice(m.message ?? "No title came back"); return; }
            root.refresh();
            if (root.selected && root.selected.id === id) root.selected = Object.assign({}, root.selected, { title: m.title });
        });
    }
    // a title agent-host made by itself arrives unasked: the list takes it now, not at its next read
    Connections {
        target: host
        // and a finished turn's outcome line (agent-host's "outcome"): the list's second line takes it now
        function onPushed(m) { if (root.mode === "projects" && ((m.ev === "renamed" && m.generated === true) || m.ev === "outcome")) root.refresh(); }
    }
    function rename(id, title) {
        if (!title.trim().length) return;
        host.request({ op: "rename", id: id, title: title.trim() }, m => {
            if (m.ev !== "renamed") { rail.notice(`Not renamed: ${m.message ?? "Praxis didn't answer"}`); return; }
            root.refresh();
            if (root.selected && root.selected.id === id) root.selected = Object.assign({}, root.selected, { title: m.title });
        });
    }

    // ── sessions ────────────────────────────────────────────────────────────
    // Benchmark runs and throwaway checks live under /tmp and ~/model-bench: not conversations.
    // Sub-agent threads (Codex marks them with their parent) and headless runs started by other
    // agents or scripts (entrypoint sdk-cli) are not conversations you had; sessions this app
    // started are headless too, and the host marks them `own`.
    function worthShowing(s) {
        if (!root.onStage(s.cwd)) return false;
        if ((s.parent ?? "").length) return false;
        if (s.entry === "sdk-cli" && !s.own) return false;
        if (root.scratch(s.cwd || "")) return false;
        return (s.title || s.lastPrompt || s.prompt || "").length > 0;
    }
    // test and bench folders: their sessions stay out of the list (allow sandboxed $HOME under /tmp)
    function scratch(c) {
        return (c.startsWith("/tmp/") && !c.startsWith(root.home + "/"))
            || c.startsWith(root.home + "/model-bench")
            || c.startsWith(root.home + "/bench-sb");
    }
    // A demo take: $XDG_RUNTIME_DIR/notch-stage holds the demo repo's path and only its sessions
    // show, so real conversations stay off camera (the notch reads the same file).
    property string stage: ""
    FileView {
        id: stageFile
        path: `${Quickshell.env("XDG_RUNTIME_DIR")}/notch-stage`
        watchChanges: true
        printErrors: false
        onFileChanged: stageFile.reload()
        onLoaded: root.setStage(stageFile.text().trim())
        onLoadFailed: root.setStage("")
    }
    function onStage(cwd) { const c = cwd || ""; return !root.stage.length || c === root.stage || c.startsWith(root.stage + "/"); }
    function setStage(path) {
        if (path === root.stage) return;
        root.stage = path;
        if (root.selected && !root.onStage(root.selected.cwd)) root.selected = null;
        root.refresh();
    }
    // The host leaves out what worthShowing would (praxis_shows), and rows it already sent on this connection come
    // back as "unchanged": nothing to read or compare. An older host sends them all, filtered here.
    function refresh() {
        host.request({ op: "history", ifChanged: true, praxis: { stage: root.stage, home: root.home } }, m => {
            if (m.ev !== "history" || m.unchanged) return;
            const list = m.filtered ? m.sessions : m.sessions.filter(root.worthShowing);
            root.allHistory = m.sessions;
            root.loaded = true;
            // a fork written at last (its first message): its own title keeps the "copy" it showed until now
            for (const s of list) {
                const f = fm.forks[s.id];
                if (f && !f.named) { f.named = true; root.rename(s.id, f.title); }
            }
            // the host sends rows only when they changed: a new array rebuilds every sidebar row, taking a rename box
            // being typed in with it, and rewrites claude-last.txt
            root.history = list;
            if (root.selected) {
                const s = root.history.find(x => x.id === root.selected.id);
                if (s && s !== root.selected) root.selected = s;
            } else if (!root.restored) {
                root.restored = true;
                const id = (lastFile.text() || "").trim();
                // one the rail leaves out but openId() opened (a /tmp run, a helper's) comes back too; a demo's stage still holds
                const s = root.history.find(x => x.id === id) ?? root.allHistory.find(x => x.id === id && root.onStage(x.cwd));
                if (s) root.selected = s;
                else if (host.connected && !root.wantedId.length && root.history.length === 0) root.newSession(root.home);
            }
            // an open(id) that came before the history did
            if (root.wantedId.length) {
                const w = root.wantedId;
                root.openId(w);
                root.reveal(w);
            }
        });
    }
    function titleOf(s) { return Titles.of(s); }
    function projectOf(cwd) {
        if (!cwd) return "";
        if (cwd === root.home) return "~";
        return cwd.split(/[\/\\]/).filter(x => x.length).pop() ?? "";
    }
    // A session in a terminal that is blocked on a permission prompt: `claude agents --json` only
    // ever says idle or busy, so "waiting" comes from the hooks' own state files — the ones the
    // shell's notch restores its rows from. This app is its own qs instance and cannot read
    // AgentSessions, so it asks the same helper.
    property var hookStates: ({})   // id -> the hooks' state, for sessions in a terminal
    Process {
        id: hookState
        command: [`${Directories.tacitBin}/notch-sessions-restore`]
        stdout: StdioCollector {
            onStreamFinished: {
                const states = {};
                for (const line of this.text.split("\n")) {
                    const f = line.split("\t");
                    if (f.length >= 2) states[f[0]] = f[1];
                }
                if (JSON.stringify(states) !== JSON.stringify(root.hookStates)) root.hookStates = states;
            }
        }
    }
    Timer {
        running: root.visible
        interval: root.mode === "projects" ? 2500 : 15000
        repeat: true
        triggeredOnStart: false
        onTriggered: { hookState.running = false; hookState.running = true; }
    }
    Timer {
        running: root.visible
        interval: 1200
        repeat: false
        onTriggered: { hookState.running = false; hookState.running = true; }
    }
    function _hasLiveWaitingProject(liveMap) {
        const map = liveMap !== undefined ? liveMap : host.live;
        if (!map || typeof map !== "object")
            return false;
        const liveStore = (assistantViewLoader.item && assistantViewLoader.item.store) ? assistantViewLoader.item.store : null;
        const assistantBySid = (liveStore && liveStore._taskBySessionId) ? liveStore._taskBySessionId : null;
        const activeAssistantSid = liveStore ? String(liveStore.activeSessionId ?? "") : "";
        const vals = Object.values(map);
        for (let i = 0; i < vals.length; i++) {
            const s = vals[i];
            if (!s || s.state !== "waiting")
                continue;
            const sid = String(s.id ?? "");
            if (String(s.kind ?? "") === "assistant")
                continue;
            if (sid.length > 0 && ((assistantBySid && assistantBySid[sid]) || sid === activeAssistantSid))
                continue;
            return true;
        }
        return false;
    }
    readonly property bool projectsHasWaiting: fm.counts.waiting > 0
        || root._hasLiveWaitingProject(host.live)
        || Object.values(root.hookStates || {}).some(v => v === "waiting")
    // ── the rail: FolderModel's rows, the cove, target mode, what is open on the desktop ──
    property var allHistory: []         // the host's whole history, before worthShowing: for a session opened by id
    property bool loaded: false        // the first history reply: until then the rail says "Looking…"
    FolderModel {
        id: fm
        active: root.visible && root.mode === "projects"
        history: root.history
        live: host.live
        unseen: root.unseen
        // back from a snooze: in Now as unread until opened
        onWoke: id => root.unseen = Object.assign({}, root.unseen, { [id]: "unread" })
        // a running session in a test folder showed in Recent and in the counts until it ended, though its
        // history is left out (worthShowing); one started here stays
        showLive: (id, cwd) => !!root.mine[id] || !root.scratch(cwd)
        terminals: host.terminals
        leftovers: host.leftovers
        hookStates: root.hookStates
        presence: ({ windows: presence.windows, agents: presence.agents })
        query: rail.query
        found: root.found
        searching: root.searching
        searchError: root.searchError
        filter: rail.filter
        frozen: rail.frozen
        selectedId: root.selectedId
        host: root.hostClient
        stage: root.stage
        onDeleted: (id, error) => {
            // agent-host's words for a turn its previous process is finishing: that one it can stop first (a terminal's
            // process it never does, and says "Open in a terminal")
            if (error === "Still finishing a turn from before the background service restarted") {
                rail.notice(`Not deleted: ${error}`, { word: "Stop it and delete", run: () => fm.sendDelete(id, fm.byId[id]?.tool || "claude", true) });
                return;
            }
            if (error.length) { rail.notice(`Not deleted: ${error}`); return; }
            if (id !== root.selectedId) return;
            // the open session went: a new one in its folder, and the keyboard stays where it was
            const f = root.activeFocusItem;
            root.newSession(fm.folderOf(root.selected));
            if (f && f !== root.activeFocusItem) f.forceActiveFocus();
        }
    }
    // A change made in the rail shows at once: while the pointer is in the rail FolderModel keeps
    // the shown order, so the rebuilds of the next 200 ms take the built order instead.
    property bool applying: false
    function applyNow() { root.applying = true; applyEnd.restart(); }
    Timer { id: applyEnd; interval: 200; onTriggered: root.applying = false }
    Connections {
        target: fm
        function onBuiltChanged() { if (root.applying && !fm.sameRows(fm.rows, fm.built)) fm.rows = fm.built; }
    }
    // A delete in its undo minute is called off when the session is used again: a message sent to
    // it from here, or the host starting to run it.
    property var deleteRan: ({})       // id -> whether the host ran it at the last look
    function hostRuns(id) { const l = host.live[id]; return !!l && l.state !== "idle"; }
    function keepIfDeleting(id) { if (id.length && fm.deleting[id]) { fm.undoDelete(id); root.applyNow(); } }
    Connections {
        target: conv
        ignoreUnknownSignals: true
        function onPendingUserChanged() {
            if (!conv.pendingUser.length) return;
            root.keepIfDeleting(root.selectedId);
            // you wrote here now: a live session keeps this place in Recent while it works
            if (root.selectedId.length) fm.wrote = Object.assign({}, fm.wrote, { [root.selectedId]: Date.now() });
        }
    }
    // finished while you were elsewhere — "Done" on its row until you open it
    property var unseen: ({})
    property var liveWas: ({})
    Connections {
        target: host
        function onLiveChanged() {
            const is = {}, un = Object.assign({}, root.unseen);
            let changed = false;
            for (const id in host.live) is[id] = host.live[id]?.state ?? "idle";
            for (const id in root.liveWas) {
                const now = is[id] ?? "idle";
                // how it ended (done, stopped, failed, limited): the row says it until opened
                if (root.liveWas[id] !== "idle" && now === "idle" && id !== root.selectedId && !un[id]) { un[id] = host.live[id]?.outcome ?? "done"; changed = true; }
            }
            root.liveWas = is;
            if (changed) root.unseen = un;
        }
    }
    Connections {
        target: host
        function onLiveChanged() {
            const ran = {};
            for (const id in fm.deleting) {
                ran[id] = root.hostRuns(id);
                if (ran[id] && root.deleteRan[id] === false) root.keepIfDeleting(id);
            }
            root.deleteRan = ran;
        }
    }
    Presence {
        id: presence
        active: root.visible && root.mode === "projects"
        running: root.visible && root.mode === "projects" && rail.expanded
    }
    Provenance { id: provenance }
    // the rows as drawn: nothing until the history has answered; a fresh session's "New session"
    // row at the top of its folder until it is sent or another session is chosen
    readonly property var railRows: {
        const rows = fm.rows;
        if (!root.loaded) return [];
        const s = root.selected;
        if (!s || !s.fresh || rail.query.length || rail.filtering) return rows;
        const k = fm.folderForPath(s.cwd || "");
        const i = rows.findIndex(r => r.type === "folder" && r.fkey === k);
        if (i < 0 || rows[i].collapsed) return rows;
        const out = rows.slice();
        if (out[i + 1]?.key === "m:start:" + k) out.splice(i + 1, 1);
        out.splice(i + 1, 0, { type: "session", key: "s:new", id: "", title: "New session", tool: s.tool || "claude", context: "",
                               state: "past", placeholder: true, fkey: k, session: s });
        return out;
    }
    readonly property var agentsSeen: ["claude", "codex", "antigravity", "pi", "opencode"].filter(t => root.history.some(s => (s.tool || "claude") === t))
    // A verb the host lacks is left out: caps from the live session, else the host's hello
    // (protocol 5), else protocol 4's (rename for Claude only).
    function capsOf(row) {
        if (!row || !row.id) return ({});
        const tool = row.tool || "claude";
        return host.live[row.id]?.caps ?? host.agents?.[tool]?.caps ?? ({ rename: tool === "claude" || tool === "antigravity" });
    }
    function heldByTerminal(id) {
        return (!!host.terminals[id] && !host.live[id]) || presence.agents.some(a => a.session === id && !!a.window);
    }
    function canDelete(row) { return !!root.capsOf(row).delete && !root.heldByTerminal(row.id) && host.connected; }
    // the folder's windows and the sessions Praxis runs there, for the folder cove's "Open here"
    function presenceIn(fkey) {
        const windows = presence.windows.filter(w => !w.special && (w.cwd || "").length && fm.onStage(w.cwd) && fm.folderForPath(w.cwd) === fkey);
        const agents = [];
        for (const id in host.live) {
            const l = host.live[id];
            if (!l || !(l.alive || l.state !== "idle")) continue;
            const s = fm.byId[id];
            if ((s ? fm.folderOf(s) : fm.folderForPath(l.cwd || "")) !== fkey) continue;
            agents.push({ tool: l.tool || "claude", session: id, window: "", title: s ? fm.titleOf(s) : (l.prompt || "Session") });
        }
        return { windows: windows, agents: agents };
    }
    // a session row for one the rail does not show (folded away): Ctrl+K's verbs
    function rowFor(id) {
        const s = fm.byId[id];
        if (!s) return null;
        return { type: "session", key: "s:" + id, id: id, title: fm.titleOf(s), tool: s.tool || "claude", context: "", state: fm.stateOf(id),
                 pinned: fm.pins.includes(id), archived: fm.archived.includes(id), age: Voice.age(s.updated || s.started || Date.now()),
                 fkey: fm.folderOf(s), session: s };
    }
    function openId(id) {
        const s = root.history.find(x => x.id === id);
        const l = host.live[id];
        if (s) root.choose(s);
        else if (l) root.choose({ id: id, tool: l.tool || "claude", cwd: l.cwd, title: l.prompt || "Session", prompt: l.prompt ?? "", lastPrompt: "", started: l.started, updated: l.last });
        else if (!root.loaded) root.wantedId = id;   // the app has just started: opened when the history answers
        else {
            // one the rail leaves out (a /tmp run, an sdk-cli one) or the host has not listed: its transcript is
            // read by id, and the conversation says so itself if that fails
            root.choose(root.allHistory.find(x => x.id === id)
                        ?? { id: id, tool: "claude", cwd: "", title: "Session", prompt: "", lastPrompt: "", started: 0, updated: 0 });
        }
    }
    property string wantedId: ""
    // claudeapp open(id): its folder unfolds (Older folders and Show more open if they hold it),
    // and the row is scrolled into view
    function reveal(id) {
        const k = fm.folderOf(id);
        if (!root.railRows.some(r => r.id === id && (r.type === "session" || r.type === "hit"))
                && !fm.rows.some(r => r.key === "f:" + k) && !fm.hidden.includes(k) && !fm.older)
            fm.toggle("older");
        revealTry.id = id;
        revealTry.n = 0;
        revealTry.unfolded = false;
        revealTry.restart();
    }
    // each tick after a rebuild: the heading unfolds once (older folders open folded), then Show more
    Timer {
        id: revealTry
        property string id: ""
        property int n: 0
        property bool unfolded: false
        interval: 60
        repeat: true
        onTriggered: {
            const i = root.railRows.findIndex(r => (r.type === "session" || r.type === "hit") && r.id === revealTry.id);
            if (i >= 0) { rail.showIndex(i); revealTry.stop(); return; }
            const k = fm.folderOf(revealTry.id);
            const head = fm.rows.find(r => r.key === "f:" + k);
            if (head && head.collapsed && !revealTry.unfolded) { revealTry.unfolded = true; fm.toggleFold(k); }
            else if (head && !head.collapsed && !fm.more[k] && fm.rows.some(r => r.key === "m:more:" + k)) fm.showMore(k);
            if (++revealTry.n > 10) revealTry.stop();
        }
    }
    // Ctrl+Z in the rail: the last move, within a minute, or the last delete, within its undo row
    property var lastUndo: null
    function undoLast() {
        const u = root.lastUndo;
        root.lastUndo = null;
        if (!u) return;
        if (u.kind === "delete") fm.undoDelete(u.id);
        else if (u.kind === "archive") { if (fm.archived.includes(u.id)) fm.toggleArchive(u.id); root.applyNow(); }
        else if (Date.now() - u.at < 60000) {
            if (u.was === undefined) fm.unrefile(u.id);
            else fm.refile(u.id, u.was);
        }
    }
    function refile(id, fkey) {
        root.lastUndo = { kind: "move", id: id, was: fm.filed[id], at: Date.now() };
        fm.refile(id, fkey);
    }
    function fork(id) {
        host.request({ op: "fork", id: id }, m => {
            if (m.ev !== "forked") { rail.notice(`Not forked: ${m.message ?? "Praxis didn't answer"}`); return; }
            root.markMine(m.id);
            const src = fm.byId[id] ?? ({});
            // the copy says it is one: two rows with one title could not be told apart
            const named = `Copy of ${src.id ? fm.titleOf(src) : "the session"}`;
            fm.forks = Object.assign({}, fm.forks, { [m.id]: { from: id, title: named } });
            if (fm.filed[id]) fm.refile(m.id, fm.filed[id]);
            root.selected = { id: m.id, tool: m.tool || src.tool || "claude", cwd: src.cwd ?? "", title: named,
                              prompt: src.prompt ?? "", lastPrompt: "", started: Date.now(), updated: Date.now() };
            root.refresh();
            conv.focusComposer();
        });
    }
    // a Pinax window already on that folder, else a new one
    function showInPinax(row) {
        const cwd = row?.session?.cwd || "";
        if (!cwd.startsWith("/")) return;
        const w = presence.windows.find(x => x.kind === "files" && !x.special && x.cwd === cwd);
        if (!(w && presence.focus(w.address))) Quickshell.execDetached(fm.shellIpc.concat(["at", cwd]));
    }
    function askRename(row) {
        if (!row) return;
        if (row.type === "folder") {
            if (row.local && fm.shellUp) rail.startRename(row.key, fm.nameOf(row.fkey));
            return;
        }
        if (!root.capsOf(row).rename || !host.connected) return;
        const r = rail.rowOf(row.key) ?? root.railRows.find(x => x.id === row.id && (x.type === "session" || x.type === "hit"));
        if (r) rail.startRename(r.key, r.title);
    }
    function renameRow(key, text) {
        if (key.startsWith("f:")) fm.rename(fm.pathOf(key.slice(2)), text);
        else root.rename(key.slice(2), text);
    }
    // Pinax's folder and file pickers; the choice comes back through `picked`
    property string pickingFor: ""
    function pickFolder() {
        root.pickingFor = "folder";
        Quickshell.execDetached(fm.shellIpc.concat(["pickdir", root.home, FileUtils.trimFileProtocol(Quickshell.shellPath("claude.qml")), "claudeapp", "Add to Praxis"]));
    }
    function pickComposerFolder(startDir) {
        root.pickingFor = "composerFolder";
        const dir = (startDir && startDir.startsWith("/")) ? startDir : root.home;
        Quickshell.execDetached(fm.shellIpc.concat(["pickdir", dir, FileUtils.trimFileProtocol(Quickshell.shellPath("claude.qml")), "claudeapp", "Choose folder"]));
    }
    function pickComposerFiles(startDir) {
        root.pickingFor = "";
        const dir = (startDir && startDir.startsWith("/")) ? startDir : root.home;
        Quickshell.execDetached(fm.shellIpc.concat(["pick", dir, FileUtils.trimFileProtocol(Quickshell.shellPath("claude.qml")), "claudeapp", "Attach to Praxis"]));
    }
    function pickAssistantFolder(startDir) {
        root.pickingFor = "assistantFolder";
        const dir = (startDir && startDir.startsWith("/")) ? startDir : root.home;
        Quickshell.execDetached(fm.shellIpc.concat(["pickdir", dir, FileUtils.trimFileProtocol(Quickshell.shellPath("claude.qml")), "claudeapp", "Choose folder"]));
    }
    function pickAssistantFiles(startDir) {
        root.pickingFor = "assistantFiles";
        const dir = (startDir && startDir.startsWith("/")) ? startDir : root.home;
        Quickshell.execDetached(fm.shellIpc.concat(["pick", dir, FileUtils.trimFileProtocol(Quickshell.shellPath("claude.qml")), "claudeapp", "Attach to Assistant"]));
    }
    // a live mark: exactly one window and no agent focuses it; anything else opens the folder's cove
    function markClicked(row) {
        const l = row.live ?? ({});
        const windows = (l.terminals ?? 0) + (l.graphis ?? 0) + (l.files ?? 0);
        const agents = (l.waiting ?? 0) + (l.working ?? 0) + (l.open ?? 0);
        const w = windows === 1 && agents === 0 ? root.presenceIn(row.fkey).windows[0] : null;
        if (!(w && presence.focus(w.address))) rail.openCove(row.key, "verbs", false, null, "rail");
    }
    // Ctrl+K: the open session's verbs, from anywhere in the window; again, it closes them
    function verbsOfOpen() {
        const id = root.selectedId;
        if (!id.length) return;
        if (cove.mode === "session" && cove.row?.id === id) { cove.close(); return; }
        const r = root.railRows.find(x => (x.type === "session" || x.type === "hit") && x.id === id);
        rail.openCove(r ? r.key : "", "verbs", true, r ? null : root.rowFor(id), rail.focused ? "rail" : "window");
    }

    // Everything the rail and the cove do: session verbs take the id, folder verbs the fkey.
    function act(verb, arg, row) {
        const folder = row?.type === "folder";
        switch (verb) {
        case "pin": if (folder) fm.pin(row.path); else fm.togglePin(arg); break;
        case "unpin": fm.unpin(folder ? row.path : arg); break;
        case "archive": fm.toggleArchive(arg); break;
        case "snooze": { const d = new Date(); d.setDate(d.getDate() + 1); d.setHours(9, 0, 0, 0); fm.snooze(arg, d.getTime()); break; }
        case "unsnooze": fm.snooze(arg, 0); break;
        case "unread": root.unseen = Object.assign({}, root.unseen, { [arg]: "unread" }); break;
        case "retitle": root.retitle(arg); break;
        case "rename": root.askRename(row); break;
        case "move": if (row) rail.startTargets("move", { label: row.title, from: row.fkey }, { id: arg }, true); break;
        case "fork": root.fork(arg); break;
        case "files": root.showInPinax(row); break;
        case "delete":
            if (row && root.canDelete(row)) {
                const how = fm.scheduleDelete(arg);
                if (how === "archived") { root.lastUndo = { kind: "archive", id: arg }; root.applyNow(); }
                else if (how === "undo") {
                    root.lastUndo = { kind: "delete", id: arg };
                    root.deleteRan = Object.assign({}, root.deleteRan, { [arg]: root.hostRuns(arg) });
                }
            }
            break;
        case "new": root.newSession(arg); break;
        case "hide": fm.hide(arg); break;
        case "unhide": fm.unhide(arg); break;
        case "focus": presence.focus(arg); break;
        case "graphis": presence.openGraphis(arg); break;
        case "select": root.openId(arg); break;
        case "fold": fm.toggleFold(arg); break;
        case "more":
            if (arg.startsWith("more:")) fm.showMore(arg.slice(5));
            else if (arg.startsWith("start:")) root.newSession(arg.slice(6));
            else fm.toggle(arg);
            break;
        case "undo": if (arg) fm.undoDelete(arg); else root.undoLast(); break;
        case "shift": if (folder) fm.move(row.path, fm.folderPins.indexOf(row.path) + arg); break;
        case "pickFolder": root.pickFolder(); break;
        case "startIn": root.startIn(arg.fkey, arg.drop); break;
        case "refile": root.refile(arg.id, arg.fkey); break;
        case "addFolder": fm.pin(arg); break;
        case "reorder":
            if (arg.index < 0) fm.unpin(arg.path);
            else { fm.pin(arg.path); fm.move(arg.path, arg.index); }
            break;
        }
        if (["pin", "unpin", "archive", "hide", "unhide", "shift", "refile", "addFolder", "reorder", "undo"].includes(verb)) root.applyNow();
    }

    // ── arrivals: a session from the notch, a fork or another client gets the sand wash ──
    // The host announces a session before it answers `started`, so an id is checked a beat later
    // against the ones this window started.
    property var liveSeen: null        // ids seen since connecting; null until the first list
    property var mine: ({})
    property var arriving: []
    function markMine(id) { const m = Object.assign({}, root.mine); m[id] = true; root.mine = m; }
    Connections {
        target: host
        function onLiveChanged() {
            const ids = Object.keys(host.live);
            if (root.liveSeen === null) {
                if (!host.connected) return;
                const seen = {};
                for (const id of ids) seen[id] = true;
                root.liveSeen = seen;
                return;
            }
            const fresh = ids.filter(id => !root.liveSeen[id]);
            if (!fresh.length) return;
            const seen = Object.assign({}, root.liveSeen);
            for (const id of fresh) seen[id] = true;
            root.liveSeen = seen;
            root.arriving = root.arriving.concat(fresh);
            arrivalCheck.restart();
        }
    }
    Timer {
        id: arrivalCheck
        interval: 400
        onTriggered: {
            for (const id of root.arriving)
                if (!root.mine[id] && root.selectedId !== id) fm.arrived(id);
            root.arriving = [];
        }
    }

    // full-text search, once typing pauses
    Timer {
        id: searchLater
        interval: 300
        onTriggered: {
            const q = rail.query.trim();
            if (q.length < 3) { root.found = []; root.searching = false; return; }
            root.searching = true;
            root.searchError = "";
            host.request({ op: "search", q: q }, m => {
                if (m.q !== undefined && m.q !== rail.query.trim()) return;   // an older query's answer
                root.searching = false;
                if (m.ev === "search") root.found = m.results.filter(root.worthShowing);
                else root.searchError = m.message ?? "Praxis didn't answer";
            });
        }
    }
    Connections {
        target: rail
        ignoreUnknownSignals: true
        function onQueryChanged() { root.found = []; root.searchError = ""; root.searching = rail.query.trim().length >= 3; searchLater.restart(); }
    }

    readonly property var noChanges: ({ files: [], add: 0, del: 0 })
    function choose(s) {
        if (!s) return;
        root.railHalfTilePeek = false;
        root.wantedId = "";
        const t = Date.now();
        if (root.unseen?.[s.id]) { const u = Object.assign({}, root.unseen); delete u[s.id]; root.unseen = u; }
        if (!mruStep.running) root.mru = [s.id].concat(root.mru.filter(x => x !== s.id)).slice(0, 12);
        root.selected = s;
        if (Quickshell.env("PRAXIS_TEST") === "1") console.warn(`TESTSWITCH choose took ${Date.now() - t} ms`);
    }
    // the last session you had open comes back on reopen (and after a reload of the app itself)
    FileView {
        id: lastFile
        path: `${Directories.state}/user/claude-last.txt`
        printErrors: false
        onLoaded: {
            if (!root.selected && root.loaded && !root.wantedId.length) {
                const id = (lastFile.text() || "").trim();
                const s = root.history.find(x => x.id === id) ?? root.allHistory.find(x => x.id === id && root.onStage(x.cwd));
                if (s) root.selected = s;
            }
        }
    }
    onSelectedChanged: {
        if (root.selected && !root.selected.fresh && root.selected.id.length) lastFile.setText(root.selected.id);
        // the history refresh swaps in a new object for the same session: only another session clears the list
        if ((root.agentsInfo?.id ?? "") !== root.idOf(root.selected)) root.agentsInfo = null;
        root.loadAgents();
    }

    // ── Claude Code ready: installed, and signed in ─────────────────────────
    // Asked of the CLI itself; only a clear "not installed" or "not signed in" blocks the window.
    // An answer in another shape says nothing, so a changed CLI never locks anyone out.
    // Used only until a host has reported its agents; after that readiness is accounts.anyReady.
    property string claudeNeed: ""     // "" | missing | signedOut
    // a host that keeps accounts has said which agents there are, on this connection or before a drop
    readonly property bool accountsHeard: Object.keys(accounts.agents).length > 0
    // `claude auth status` exits 1 when signed out, its JSON still written: `{}` stands only for no answer at all (an
    // `|| echo` after it made two documents, which JSON.parse refused, so a signed-out Claude Code went unnoticed)
    Process {
        id: claudeCheck
        command: ["bash", "-c", "command -v claude >/dev/null 2>&1 || { echo '{\"missing\":true}'; exit 0; }; out=$(claude auth status --json 2>/dev/null); [ -n \"$out\" ] && echo \"$out\" || echo '{}'"]
        stdout: StdioCollector {
            onStreamFinished: {
                let d = null;
                try { d = JSON.parse(this.text); } catch (e) { return; }
                root.claudeNeed = d.missing === true ? "missing" : d.loggedIn === false ? "signedOut" : "";
            }
        }
    }
    function checkClaude() { claudeCheck.running = false; claudeCheck.running = true; }
    Timer { running: root.visible && root.mode === "projects" && !root.accountsHeard && assistantModel.online; interval: root.claudeNeed.length ? 60000 : 300000; repeat: true; triggeredOnStart: true; onTriggered: root.checkClaude() }

    // ── the host's line: reconnecting (quietly, the first ten seconds), unreachable, outdated ──
    property real hostLostAt: Date.now()
    property real hostClock: Date.now()
    Connections {
        target: host
        function onConnectedChanged() {
            root.hostLostAt = Date.now();
            root.liveSeen = null;
            // the host's workflows and commands die with it: no "running" and no ticking clock while it is down
            if (!host.connected) root.agentsInfo = null;
            if (host.connected && root.mode === "projects" && !root.accountsHeard) root.checkClaude();
            // a search that failed for want of the service is asked again when it is back
            if (host.connected && root.searchError.length) searchLater.restart();
        }
    }
    Timer { running: root.visible && !host.connected; interval: 1000; repeat: true; triggeredOnStart: true; onTriggered: root.hostClock = Date.now() }
    readonly property string hostNote: host.connected ? (host.protoMismatch ? "outdated" : "")
        : root.hostClock - root.hostLostAt < 2000 ? "" : root.hostClock - root.hostLostAt < 10000 ? "reconnecting" : "unreachable"
    function restartHost() { Quickshell.execDetached(["systemctl", "--user", "restart", "agent-host.service"]); root.hostLostAt = Date.now(); }

    // ── what runs beside the conversation: sub-agents, workflow runs, background commands ──
    // Read by agent-host from what Claude Code writes beside the session; asked again every two
    // seconds while anything runs (or the turn does), else every fifteen.
    property var agentsInfo: null
    // the rail's Now rows: what each live session is on and its helpers' marks (agent-host "now", worked out there from
    // the session's own transcript), asked every 2 s while something is live; a reply equal to the last is not taken
    property var nowInfo: ({})
    property string nowJson: "{}"
    Timer {
        running: root.visible && root.mode === "projects" && host.connected && (fm.counts.waiting + fm.counts.working > 0 || Object.keys(root.unseen).length > 0)
        interval: 2000
        repeat: true
        triggeredOnStart: true
        onTriggered: host.request({ op: "now", ids: fm.marks.map(m => m.id).concat(Object.keys(root.unseen).slice(0, 4)) }, m => {
            if (m.ev !== "now") return;
            const j = JSON.stringify(m.rows ?? {});
            if (j !== root.nowJson) { root.nowJson = j; root.nowInfo = m.rows ?? {}; }
        })
    }
    property real clock: Date.now()
    function idOf(s) { return s && !s.fresh ? (s.id || "") : ""; }
    readonly property string selectedId: root.idOf(root.selected)
    readonly property bool agentsRunning: !!root.agentsInfo && ((root.agentsInfo.agents ?? []).some(a => a.state === "running")
        || (root.agentsInfo.workflows ?? []).some(w => w.state === "running")
        || (root.agentsInfo.swarms ?? []).some(s => s.state === "running")
        || (root.agentsInfo.shells ?? []).some(x => x.state === "running"))
    // Stop is a control request to the process: only a session this app's host runs can take one
    readonly property bool canStop: root.selectedId.length > 0 && !!(host.live[root.selectedId]?.alive)
    // one `agents` request at a time: a slow read is not asked again by the timers; any reply,
    // the disconnect one included, ends it
    property bool agentsAsking: false
    function loadAgents() {
        const id = root.idOf(root.selected);
        if (!id.length || !host.connected || root.agentsAsking) return;
        root.agentsAsking = true;
        // `since`: the revision held; the host answers "unchanged" when it is still that (no list to read or compare)
        host.request({ op: "agents", id: id, since: root.agentsInfo?.id === id ? (root.agentsInfo.rev ?? "") : "" }, m => {
            root.agentsAsking = false;
            // another session was opened meanwhile: its own read was skipped
            if (root.idOf(root.selected) !== id) { root.loadAgents(); return; }
            // what ran under a host that is gone, or cannot say, is not shown as still running
            if (m.ev !== "agents") { if (root.agentsInfo) root.agentsInfo = null; return; }
            // an unchanged reply keeps its object: a new one rebuilds every row bound to it
            if (m.unchanged) return;
            delete m.tag;
            root.markStopFailures(m);
            root.agentsInfo = m;
        });
    }
    function stopTask(task) {
        const id = root.idOf(root.selected);
        if (!id.length || !task.length) return;
        if (root.stopFailed[task]) { const f = Object.assign({}, root.stopFailed); delete f[task]; root.stopFailed = f; }
        host.request({ op: "stop_task", id: id, task: task }, m => {
            if (m.ev === "error") {
                const msg = String(m.message ?? "");
                // A task that already finished before the stop arrived is not a stop failure.
                if (!/already (stopped|ended|finished|done)|no such (task|process|session)|not running/i.test(msg)) {
                    const f = Object.assign({}, root.stopFailed);
                    f[task] = msg.length ? msg : "Praxis didn't answer";
                    root.stopFailed = f;
                    if (root.agentsInfo) { const i = JSON.parse(JSON.stringify(root.agentsInfo)); root.markStopFailures(i); root.agentsInfo = i; }
                }
            }
            agentsSoon.restart();
        });
    }
    // task -> why its stop failed; the host's `agents` reply says nothing of a failure it did not record
    property var stopFailed: ({})
    function markStopFailures(info) {
        for (const e of (info.agents ?? []).concat(info.workflows ?? [], info.shells ?? []))
            if (root.stopFailed[e.task ?? ""] && e.state === "running" && !e.stop) e.stop = { state: "refused", message: root.stopFailed[e.task] };
    }
    Timer { id: agentsSoon; interval: 600; onTriggered: root.loadAgents() }
    Timer {
        running: root.visible && host.connected && root.mode === "projects" && root.selectedId.length > 0
        interval: root.agentsRunning || conv.busy ? 2000 : 15000
        repeat: true
        triggeredOnStart: true   // a host that has just connected, a window just shown: asked at once
        onTriggered: root.loadAgents()
    }
    Timer { running: root.visible && root.agentsRunning; interval: 1000; repeat: true; onTriggered: root.clock = Date.now() }
    property bool restored: false

    // The preferences sheet and the rail's menu/stages are never open together.
    function closePrefs() {
        root._pendingPrefsFolder = "";
        if (prefsSheetLoader.item && typeof prefsSheetLoader.item.close === "function")
            prefsSheetLoader.item.close();
    }
    function openPrefs(path) {
        cove.close();
        root.railHalfTilePeek = false;
        root.panelOpen = false;
        if (root.mode === "assistant" && assistantViewLoader.item && assistantViewLoader.item.store && assistantViewLoader.item.store.stageStack.open)
            assistantViewLoader.item.store.closeStage();
        const target = path ?? (root.mode === "assistant" && assistantViewLoader.item && assistantViewLoader.item.store ? String(assistantViewLoader.item.store.workingDir ?? "") : (root.selected?.cwd ?? ""));
        if (prefsSheetLoader.item && typeof prefsSheetLoader.item.openFor === "function") {
            root._pendingPrefsFolder = "";
            prefsSheetLoader.item.openFor(target);
        } else {
            root._pendingPrefsFolder = String(target ?? "");
            root._prefsRequested = true;
        }
    }
    function togglePrefs() { if (root.prefsOpen) root.closePrefs(); else root.openPrefs(); }

    // ── Smart Assistant <-> Projects routing & cross-OS Assistant IPC helpers ──
    property string pendingAssistantPrompt: ""
    property string pendingAssistantTaskId: ""
    property var pendingAssistantPaths: []
    property string pendingAssistantScope: ""
    property var pendingAssistantClip: null
    property var routeQueue: []
    property var missingCheckQueue: []

    function normalizeLocalPath(raw) {
        let p = String(raw ?? "").trim();
        if (p.startsWith("file://")) p = decodeURIComponent(p.slice(7));
        if (p === "~" && root.home.length) return root.home;
        if (p.startsWith("~/") && root.home.length) return root.home + p.slice(1);
        return p;
    }

    function parsePathsArg(raw) {
        let parsed = null;
        try { parsed = JSON.parse(raw); } catch (e) { parsed = null; }
        let list = [];
        if (Array.isArray(parsed)) list = parsed;
        else if (typeof parsed === "string") list = parsed.split("\n");
        else if (typeof raw === "string") list = raw.split("\n");
        return list.map(p => root.normalizeLocalPath(p)).filter(p => p.length > 0);
    }

    function parentDirOf(p) {
        const clean = root.normalizeLocalPath(p).replace(/\/+$/, "");
        if (!clean.length) return root.home;
        const idx = clean.lastIndexOf("/");
        return idx > 0 ? clean.slice(0, idx) : (idx === 0 ? "/" : root.home);
    }

    function isContentExtension(path) {
        const clean = root.normalizeLocalPath(path);
        return /\.(pdf|png|jpe?g|webp|gif|bmp|svg|avif|heic|heif|tiff?|ico|csv|tsv|xlsx?|ods|docx?|odt|rtf|pptx?|odp|epub|mp4|mkv|webm|mov|avi|m4v|mp3|flac|ogg|opus|wav|m4a|aac|zip|tar|gz|tgz|bz2|xz|zst|7z|rar)$/i.test(clean);
    }

    function isEverydayFolder(dir) {
        const clean = root.normalizeLocalPath(dir).replace(/\/+$/, "");
        if (!clean.length || !root.home.length) return false;
        if (clean === root.home) return true;
        for (const sub of ["Downloads", "Documents", "Pictures", "Videos", "Music", "Desktop"]) {
            const base = root.home + "/" + sub;
            if (clean === base || clean.startsWith(base + "/")) return true;
        }
        return false;
    }

    function isKnownProjectDir(dir) {
        const clean = root.normalizeLocalPath(dir).replace(/\/+$/, "");
        if (!clean.length || clean === root.home || root.isEverydayFolder(clean)) return false;
        const targets = fm?.targets ?? [];
        for (const t of targets) {
            const tp = root.normalizeLocalPath(typeof t === "string" ? t : (t?.path ?? "")).replace(/\/+$/, "");
            if (tp.length > 1 && tp !== root.home && (clean === tp || clean.startsWith(tp + "/"))) return true;
        }
        return false;
    }

    function applyAssistantPrompt(text) {
        const prompt = String(text ?? "");
        root.pendingAssistantPrompt = prompt;
        const item = (typeof assistantViewLoader !== "undefined") ? assistantViewLoader.item : null;
        if (item) {
            if (prompt.length > 0) {
                if (typeof item.prefill === "function") item.prefill(prompt);
                else if ("draftText" in item) item.draftText = prompt;
                else if (typeof assistantModel.setDraft === "function") assistantModel.setDraft(prompt);
                else if ("draftText" in assistantModel) assistantModel.draftText = prompt;
                root.pendingAssistantPrompt = "";
            }
            if (typeof item.focusInput === "function") Qt.callLater(() => { if (assistantViewLoader.item) assistantViewLoader.item.focusInput(); });
        }
    }

    function openAssistantPreviewForPaths(paths) {
        if (!Array.isArray(paths) || paths.length === 0) return;
        if (paths.length === 1) {
            const p = paths[0];
            const name = p.replace(/\/+$/, "").split("/").pop() || p;
            if (p.endsWith("/")) {
                if (typeof assistantModel.openPanelFiles === "function") assistantModel.openPanelFiles(p.replace(/\/+$/, ""), name, "list", false);
            } else if (/\.pdf$/i.test(p)) {
                const openedPdf = (typeof assistantModel.openPanelFromSpec === "function")
                    && assistantModel.openPanelFromSpec({ kind: "pdf", path: p, title: name }, "", false);
                if (!openedPdf && typeof assistantModel.openPanelDocument === "function")
                    assistantModel.openPanelDocument(p, name, 0, false);
            } else if (typeof assistantModel.openPanelDocument === "function") {
                assistantModel.openPanelDocument(p, name, 0, false);
            }
            if (typeof assistantModel.setLocus === "function") {
                const isVisual = /\.(pdf|png|jpe?g|webp|gif|bmp|svg|avif|heic|heif|tiff?)$/i.test(p);
                assistantModel.setLocus({
                    kind: p.endsWith("/") ? "files" : (isVisual ? "image" : "doc"),
                    id: p,
                    label: name,
                    path: p,
                    meta: {}
                });
            }
            return;
        }
        if (typeof assistantModel.openPanelFileResults === "function")
            assistantModel.openPanelFileResults(paths, `${paths.length} attached files`, "", "");
        if (typeof assistantModel.setLocus === "function") {
            assistantModel.setLocus({
                kind: "files",
                id: paths[0],
                label: `${paths.length} files`,
                path: root.parentDirOf(paths[0]),
                meta: { paths: paths }
            });
        }
    }

    function checkMissingPath(path) {
        const clean = root.normalizeLocalPath(path);
        if (!clean.length) return;
        root.missingCheckQueue = root.missingCheckQueue.concat([clean]);
        if (!missingProbe.running) root.runNextMissingCheck();
    }

    function runNextMissingCheck() {
        if (missingProbe.running || root.missingCheckQueue.length === 0) return;
        const next = root.missingCheckQueue[0];
        root.missingCheckQueue = root.missingCheckQueue.slice(1);
        missingProbe.targetPath = next;
        missingProbe.command = ["test", "-e", next];
        missingProbe.running = true;
    }

    Process {
        id: missingProbe
        property string targetPath: ""
        onExited: code => {
            const p = missingProbe.targetPath;
            missingProbe.targetPath = "";
            if (code !== 0 && p.length > 0) {
                const name = p.replace(/\/+$/, "").split("/").pop() || p;
                if (typeof assistantModel.removeAttachedPath === "function") assistantModel.removeAttachedPath(p);
                if (typeof assistantModel.notice === "function") assistantModel.notice(`File not found: ${name}`);
            }
            root.runNextMissingCheck();
        }
    }

    function openAssistantAsk(prompt, files, scopeDir) {
        root.visible = true;
        root.setMode("assistant");
        const cleanScope = root.normalizeLocalPath(scopeDir);
        const list = Array.isArray(files) ? files.map(p => root.normalizeLocalPath(p)).filter(Boolean) : [];
        const item = (typeof assistantViewLoader !== "undefined") ? assistantViewLoader.item : null;
        if (item && typeof item.attachPaths === "function") {
            item.attachPaths(list, cleanScope);
        } else if (list.length > 0 || cleanScope.length > 0) {
            root.pendingAssistantPaths = list;
            root.pendingAssistantScope = cleanScope;
        }
        root.applyAssistantPrompt(prompt);
    }

    function openAssistantAttach(paths, scopeDir) {
        root.visible = true;
        root.setMode("assistant");
        const list = Array.isArray(paths) ? paths.map(p => root.normalizeLocalPath(p)).filter(Boolean) : [];
        const cleanScope = root.normalizeLocalPath(scopeDir) || (list.length > 0 ? root.parentDirOf(list[0]) : "");
        const item = (typeof assistantViewLoader !== "undefined") ? assistantViewLoader.item : null;
        if (item && typeof item.attachPaths === "function") {
            item.attachPaths(list, cleanScope);
        } else if (list.length > 0 || cleanScope.length > 0) {
            root.pendingAssistantPaths = list;
            root.pendingAssistantScope = cleanScope;
        }
        root.applyAssistantPrompt("");
    }

    function openAssistantClip(clipJson) {
        let clip = null;
        try { clip = JSON.parse(clipJson); } catch (e) { clip = null; }
        root.visible = true;
        root.setMode("assistant");
        if (!clip || typeof clip !== "object") {
            root.applyAssistantPrompt("");
            return;
        }
        if (clip.offTheRecord === true || clip.private === true || clip.privateTab === true)
            return;
        const item = (typeof assistantViewLoader !== "undefined") ? assistantViewLoader.item : null;
        if (item && typeof item.openWebClip === "function")
            item.openWebClip(clip);
        else
            root.pendingAssistantClip = clip;
    }

    function tryOpenAssistantTask(taskId) {
        const clean = String(taskId ?? "").trim();
        if (!clean.length) return false;
        const item = (typeof assistantViewLoader !== "undefined") ? assistantViewLoader.item : null;
        if (!item || !item.store || typeof item.store.hasTask !== "function" || !item.store.hasTask(clean))
            return false;
        if (typeof item.openTask === "function") {
            root.pendingAssistantTaskId = "";
            item.openTask(clean);
            return true;
        }
        return false;
    }

    function openAssistantTask(taskId) {
        const clean = String(taskId ?? "").trim();
        root.visible = true;
        root.setMode("assistant");
        if (!clean.length) return;
        const item = (typeof assistantViewLoader !== "undefined") ? assistantViewLoader.item : null;
        if (item && typeof item.openTask === "function") {
            root.pendingAssistantTaskId = "";
            item.openTask(clean);
        } else {
            root.pendingAssistantTaskId = clean;
        }
    }

    function routeHandoff(cwd, prompt) {
        const cleanCwd = root.normalizeLocalPath(cwd);
        if (!cleanCwd.length || root.isContentExtension(cleanCwd) || root.isEverydayFolder(cleanCwd)) {
            const files = root.isContentExtension(cleanCwd) ? [cleanCwd] : [];
            const scope = files.length ? root.parentDirOf(cleanCwd) : cleanCwd;
            root.openAssistantAsk(prompt, files, scope);
            return;
        }
        if (root.isKnownProjectDir(cleanCwd)) {
            root.openProjectsHandoff(cleanCwd, prompt);
            return;
        }
        root.queueGitRoute({ kind: "handoff", cwd: cleanCwd, prompt: prompt, probePath: cleanCwd });
    }

    function openProjectsHandoff(cwd, prompt) {
        root.visible = true;
        root.setMode("projects");
        root.selected = { fresh: true, id: "", cwd: cwd.length ? cwd : root.home, tool: "claude", title: "New session" };
        conv.prefill(prompt);
        conv.focusComposer();
    }

    function openProjectsAttach(path) {
        root.visible = true;
        root.setMode("projects");
        if (!root.selected || conv.locked) root.newSession("");
        conv.take([path]);
    }

    function queueGitRoute(job) {
        root.routeQueue = root.routeQueue.concat([job]);
        if (!routeProbe.running) root.runNextGitRoute();
    }

    function runNextGitRoute() {
        if (routeProbe.running || root.routeQueue.length === 0) return;
        const next = root.routeQueue[0];
        root.routeQueue = root.routeQueue.slice(1);
        routeProbe.job = next;
        const probePath = root.normalizeLocalPath(next.probePath || next.cwd || next.path || root.home);
        routeProbe.command = ["sh", "-c",
            'd="$1"; [ -f "$d" ] && d=$(dirname "$d"); while [ -n "$d" ] && [ "$d" != "/" ]; do [ -e "$d/.git" ] && exit 0; d=$(dirname "$d"); done; exit 1',
            "sh", probePath];
        routeProbe.running = true;
    }

    Process {
        id: routeProbe
        property var job: null
        onExited: code => {
            const j = routeProbe.job;
            routeProbe.job = null;
            if (j) {
                const isGit = code === 0;
                if (j.kind === "handoff") {
                    if (isGit) root.openProjectsHandoff(j.cwd, j.prompt);
                    else root.openAssistantAsk(j.prompt, [], j.cwd);
                } else if (j.kind === "attach") {
                    if (isGit) root.openProjectsAttach(j.path);
                    else root.openAssistantAttach([j.path], root.parentDirOf(j.path));
                }
            }
            root.runNextGitRoute();
        }
    }

    Connections {
        target: assistantModel
        ignoreUnknownSignals: true
        function onTasksChanged() {
            if (root.pendingAssistantTaskId.length > 0)
                root.tryOpenAssistantTask(root.pendingAssistantTaskId);
        }
    }

    // Closing the window hides it and the instance stays, so the next open is instant; every
    // way in shows it again (claude-hand then focuses it).
    IpcHandler {
        target: "claudeapp"
        function setMode(m: string): string { root.setMode(m); return root.mode; }
        function rail(pref: string): void { root.setRailPref(pref); }   // auto | compact | full
        function find(q: string): void { root.setMode("projects"); conv.find(q); }
        // the preferences sheet, opened on a folder's sentence when one is given
        function prefs(folder: string): string { if (folder === "close") root.closePrefs(); else root.openPrefs(folder); return String(root.prefsOpen || root._prefsRequested); }
        // the box's run or agent menu ("setup" is the agent menu as first run shows it)
        function cove(kind: string): string {
            if (!["run", "agent", "setup"].includes(kind)) return "unknown kind: " + kind;
            root.setMode("projects");
            if (kind === "run") conv.openRunCove();
            else if (kind === "agent") conv.openAgentCove(false);
            else if (kind === "setup") conv.openAgentCove(true);
            return kind;
        }
        function review(open: bool): void { root.setMode("projects"); side.tab = "review"; root.panelOpen = open; }
        function panel(tab: string): void { root.setMode("projects"); if (tab.length) { side.tab = tab; root.panelOpen = true; } else root.panelOpen = false; }
        function openFile(path: string, line: int): void { root.setMode("projects"); side.openFile(path, line, ""); }
        // for scripts and checks: the commit sheet, and a comment on the first changed line
        function reviewCommit(): void { root.setMode("projects"); side.review.openCommit(); }
        function reviewComment(text: string): void {
            root.setMode("projects");
            const f = side.review.shownFiles.find(x => (x.hunks ?? []).length);
            if (!f) return;
            const h = f.hunks[0];
            side.review.comments = side.review.comments.concat([{ path: side.review.rel(f), line: h.line, text: text, quote: "", hunk: h.id }]);
        }
        // the dock's and Activity's Quit: the process ends, unless something typed is not sent or Assistant has unsaved changes:
        // the window is shown with it then, as closing keeps it. Hiding first saves the window's shape; deferring Qt.quit()
        // lets the IPC reply flush cleanly before the process exits so callers never see a broken-pipe failure.
        function quit(): string {
            if (typeof root.flushAssistantPendingSaves === "function") root.flushAssistantPendingSaves();
            if (conv.hasDraft) { root.visible = true; return "draft"; }
            if (!root.forceQuitConfirmed && root.hasAssistantDirty) {
                root.closePromptReason = (typeof assistantViewLoader !== "undefined" && assistantViewLoader.item && assistantViewLoader.item.unsavedSummary)
                    ? assistantViewLoader.item.unsavedSummary
                    : "You have unsaved changes in Assistant.";
                root.closePromptOpen = true;
                root.visible = true;
                return "unsaved";
            }
            root.visible = false;
            Qt.callLater(() => Qt.quit());
            return "quit";
        }
        function present(): void { root.visible = true; }   // not "show": qs parses `ipc call x show` as `ipc show`
        function state(): string {
            const openTid = (typeof assistantViewLoader !== "undefined" && assistantViewLoader.item && assistantViewLoader.item.openTaskId)
                ? assistantViewLoader.item.openTaskId : assistantModel.openTaskId;
            return JSON.stringify({ connected: host.connected, mode: root.mode, openTaskId: openTid,
                history: root.history.length, rows: root.railRows.length,
                labels: root.railRows.filter(r => r.type === "label").map(r => r.text), projects: root.railRows.filter(r => r.type === "folder").length, live: Object.keys(host.live).length,
                terminals: Object.keys(host.terminals).length, selected: root.selected ? root.selected.id : "", cwd: root.selected ? root.selected.cwd || "" : "",
                title: root.title, items: conv.itemCount, total: conv.total, found: root.found.length });
        }
        function rowsJson(n: int): string {
            return JSON.stringify(root.railRows.slice(0, n).map(r => ({ type: r.type, key: r.key, text: r.text ?? r.name ?? r.title, age: r.age,
                state: r.state, context: r.context, snippet: r.snippet })));
        }
        function select(id: string): string { root.setMode("projects"); root.openId(id); return state(); }
        // scripts/praxis/check.py (PRAXIS_TEST=1): its own sessions, running ones too, which select's history lacks
        function testOpen(id: string): string {
            const mine = (Quickshell.env("PRAXIS_TEST_SESSIONS") ?? "").split(",");
            if (Quickshell.env("PRAXIS_TEST") !== "1" || !mine.includes(id)) return "refused";
            const l = host.live[id];
            root.choose(root.history.find(s => s.id === id) ?? fm.byId[id]
                        ?? { id: id, tool: l?.tool || "claude", cwd: l?.cwd || "", title: l?.prompt || "Test", prompt: l?.prompt ?? "", lastPrompt: "",
                             started: l?.started ?? 0, updated: l?.last ?? 0 });
            return state();
        }
        function selectRow(i: int): string { root.setMode("projects"); const r = root.railRows[i]; if (r && r.session && !r.placeholder) root.choose(r.session); return state(); }
        function search(q: string): void { root.setMode("projects"); rail.setQuery(q); }
        // the window as a PNG, for checks that must not put it on screen
        function shot(path: string): void { surface.grabToImage(r => r.saveToFile(path)); }
        function newSession(): string { root.setMode("projects"); root.newSession(""); return state(); }
        // Explicit Assistant mode IPC entry points (never force Projects coding mode)
        function assistantAsk(prompt: string, filesJson: string, scopeDir: string): void {
            root.openAssistantAsk(prompt, root.parsePathsArg(filesJson), scopeDir);
        }
        function assistantAttach(pathsJson: string, scopeDir: string): void {
            root.openAssistantAttach(root.parsePathsArg(pathsJson), scopeDir);
        }
        function assistantClip(clipJson: string): void {
            root.openAssistantClip(clipJson);
        }
        function assistantOpenTask(taskId: string): void {
            root.openAssistantTask(taskId);
        }
        // the desktop's way in (claude-hand): smart git-vs-content routing so everyday folders/files land in
        // Assistant mode and .git repositories open in Projects mode. Never auto-sends: Enter stays the person's.
        function handoff(cwd: string, prompt: string): void {
            if (typeof root.routeHandoff === "function") {
                root.routeHandoff(cwd, prompt);
                return;
            }
            root.visible = true;
            if (typeof root.setMode === "function") root.setMode("projects");
            root.selected = { fresh: true, id: "", cwd: cwd.length ? cwd : root.home, tool: "claude", title: "New session" };
            conv.prefill(prompt);
            conv.focusComposer();
        }
        // a file handed from the desktop or region selector: content files & everyday folders attach cleanly
        // in Assistant; files inside a .git project attach to Projects.
        function attach(path: string): void {
            const cleanPath = root.normalizeLocalPath(path);
            if (!cleanPath.length) {
                root.visible = true;
                root.setMode("assistant");
                return;
            }
            const dir = root.parentDirOf(cleanPath);
            if (root.isContentExtension(cleanPath) || root.isEverydayFolder(cleanPath)) {
                root.openAssistantAttach([cleanPath], dir);
                return;
            }
            if (root.isKnownProjectDir(dir)) {
                root.openProjectsAttach(cleanPath);
                return;
            }
            root.queueGitRoute({ kind: "attach", path: cleanPath, probePath: cleanPath });
        }
        function open(id: string): void {
            root.visible = true;
            if (typeof root.tryOpenAssistantTask === "function" && root.tryOpenAssistantTask(id)) {
                root.setMode("assistant");
                return;
            }
            if (typeof root.setMode === "function") root.setMode("projects");
            root.openId(id);
            conv.opened();
            if (root.wantedId !== id) root.reveal(id);
        }
        // Files' pick mode hands its choice back here
        // (the list can arrive as JSON text, as one path, or already unwrapped to a string)
        function picked(json: string): void {
            let paths;
            try { paths = JSON.parse(json); } catch (e) { paths = json; }
            if (typeof paths === "string") paths = paths.split("\n");
            paths = (paths ?? []).filter(p => typeof p === "string" && p.trim().length).map(p => p.trim());
            if (root.pickingFor === "folder") {
                root.pickingFor = "";
                if (paths.length) { fm.pin(paths[0]); root.applyNow(); }
                return;
            }
            if (root.pickingFor === "composerFolder") {
                root.pickingFor = "";
                if (paths.length && root.selected) {
                    root.selected = Object.assign({}, root.selected, { cwd: paths[0] });
                    conv.focusComposer();
                }
                return;
            }
            if (root.pickingFor === "assistantFolder") {
                root.pickingFor = "";
                if (paths.length) {
                    if (typeof assistantViewLoader !== "undefined" && assistantViewLoader.item && assistantViewLoader.item.store)
                        assistantViewLoader.item.store.setWorkingDirectory(paths[0]);
                    assistantModel.setCustomScope(paths[0]);
                }
                return;
            }
            if (root.pickingFor === "assistantFiles") {
                root.pickingFor = "";
                if (paths.length) {
                    if (typeof assistantViewLoader !== "undefined" && assistantViewLoader.item && typeof assistantViewLoader.item.attachPaths === "function")
                        assistantViewLoader.item.attachPaths(paths, "");
                    assistantModel.addAttachedPaths(paths);
                }
                return;
            }
            conv.take(paths);
        }
        function folder(path: string): void { if (root.selected) root.selected = Object.assign({}, root.selected, { cwd: path }); }
        // No mode, answer or send here: the permission mode, an ask's answer and a message are the person's, in Praxis
        // or the notch (any program running as the user could otherwise approve an agent's asks over this socket).
        function live(): string { return JSON.stringify({ working: conv.working, running: conv.running, locked: conv.locked, pending: conv.pending.length,
            partial: conv.partialText.length, thinking: conv.partialThinking.length, offset: conv.offset, rows: conv.itemCount, changes: conv.changes.files.length }); }
        function pin(): string { if (root.selected) fm.togglePin(root.selected.id); return state(); }
        // for tests: a drop's path ({paths, page}), and a cove verb on a row by key. railAct also takes
        // peek / verbs (the cove on that row) and drop / move / new / reorder (target mode).
        function dropOn(fkey: string, json: string): string {
            root.setMode("projects");
            let d = {};
            try { d = JSON.parse(json); } catch (e) {}
            root.startIn(fkey, { paths: d.paths ?? [], page: d.page ?? null });
            return state();
        }
        function railAct(verb: string, key: string): string {
            root.setMode("projects");
            const r = root.railRows.find(x => x.key === key) ?? null;
            if (verb === "peek" || verb === "verbs") rail.openCove(key, verb, false, null, "rail");
            else if (verb === "drop" || verb === "move" || verb === "new" || verb === "reorder") {
                if (verb === "move" && r) rail.startTargets("move", { label: r.title, from: r.fkey }, { id: r.id }, true);
                else if (verb === "reorder" && r) rail.startTargets("reorder", { label: r.name, path: r.path, isFolder: true }, {}, true);
                else if (verb === "new") rail.startTargets("new", {}, {}, true);
            } else if (r && verb === "delete" && Quickshell.env("PRAXIS_TEST") !== "1") return "refused";   // deletes a session
            else if (r) root.act(verb, r.type === "folder" ? r.fkey : r.id, r);
            return JSON.stringify({ cove: cove.mode, coveKey: cove.row?.key ?? "", targets: rail.targetPurpose, row: r ? r.key : "" });
        }
    }

    Shortcut { sequence: "Ctrl+1"; enabled: !root.modalOverlayOpen; onActivated: root.setMode("assistant") }
    Shortcut { sequence: "Ctrl+2"; enabled: !root.modalOverlayOpen; onActivated: root.setMode("projects") }
    Shortcut { sequence: "Ctrl+P"; enabled: root.mode === "projects" && !root.modalOverlayOpen; onActivated: { root.closePrefs(); cove.close(); rail.focusSearch(); } }
    // Ctrl+Q does what the X does: a message typed but not sent cannot be thrown away by a keystroke (the window hides
    // and the instance stays). Ctrl+K is the palette's row menu everywhere.
    Shortcut { sequence: "Ctrl+Q"; onActivated: root.close() }
    Shortcut { sequence: "Ctrl+N"; enabled: !root.modalOverlayOpen; onActivated: { root.closePrefs(); cove.close(); if (root.mode === "assistant") { if (assistantViewLoader.item && typeof assistantViewLoader.item.newAsk === "function") assistantViewLoader.item.newAsk(); } else root.newSession(rail.cursorFolder()); } }
    // Ctrl+Tab: the session open before this one; pressed again quickly, the one before that (Ctrl+Shift+Tab back)
    property var mru: []
    property var mruCycle: []
    property int mruAt: 0
    Timer { id: mruStep; interval: 1200; onTriggered: root.mru = [root.selectedId].concat(root.mru.filter(x => x !== root.selectedId)).slice(0, 12) }
    function mruGo(step) {
        if (!mruStep.running) { root.mruCycle = root.mru.slice(); root.mruAt = 0; }
        const n = root.mruCycle.length;
        if (n < 2) return;
        root.mruAt = (root.mruAt + step + n) % n;
        mruStep.restart();
        cove.close();
        root.openId(root.mruCycle[root.mruAt]);
    }
    Shortcut { sequence: "Ctrl+Tab"; enabled: root.mode === "projects" && !root.modalOverlayOpen; onActivated: root.mruGo(1) }
    Shortcut { sequences: ["Ctrl+Shift+Tab", "Ctrl+Shift+Backtab"]; enabled: root.mode === "projects" && !root.modalOverlayOpen; onActivated: root.mruGo(-1) }
    Shortcut { sequence: "Ctrl+Shift+N"; enabled: root.mode === "projects" && !root.modalOverlayOpen; onActivated: { cove.close(); rail.startTargets("new", {}, {}, true); } }
    Shortcut { sequence: "Ctrl+K"; enabled: root.mode === "projects" && !root.modalOverlayOpen; onActivated: { root.closePrefs(); root.verbsOfOpen(); } }
    // F2, as the menus show it: the open session's name, also with the cursor in the box (the rail's own F2 takes its row)
    Shortcut {
        sequence: "F2"
        enabled: root.mode === "projects" && !root.modalOverlayOpen && !rail.focused && root.selectedId.length > 0
        onActivated: root.askRename(root.railRows.find(x => (x.type === "session" || x.type === "hit") && x.id === root.selectedId))
    }
    Shortcut { sequence: "Alt+P"; enabled: root.mode === "projects" && !root.modalOverlayOpen; onActivated: { root.closePrefs(); conv.openRunCove(); } }
    Shortcut { sequence: "Alt+A"; enabled: root.mode === "projects" && !root.modalOverlayOpen; onActivated: { root.closePrefs(); conv.openAgentCove(false); } }
    Shortcut { sequence: "Escape"; enabled: root.mode === "projects" && !root.modalOverlayOpen && root.railHalfTilePeek; onActivated: root.railHalfTilePeek = false }
    Shortcut { sequence: "Ctrl+,"; enabled: !root.closePromptOpen; onActivated: root.togglePrefs() }
    Shortcut { sequence: "Ctrl+F"; enabled: root.mode === "projects" && !root.modalOverlayOpen; onActivated: { root.closePrefs(); cove.close(); conv.openFind(); } }
    Shortcut { sequence: "Ctrl+B"; enabled: !root.modalOverlayOpen; onActivated: root.toggleRail() }   // Files' key
    Shortcut { sequence: "Ctrl+Alt+B"; enabled: root.mode === "projects" && !root.modalOverlayOpen; onActivated: { root.closePrefs(); root.panelOpen = !root.panelOpen; } }
    // the next session or assistant task that needs you
    Shortcut { sequence: "Ctrl+J"; enabled: !root.modalOverlayOpen; onActivated: { root.closePrefs(); cove.close(); root.nextNeedsYou(); } }
    // what the open session's commands are changing in the turn running now: only while its turn is open (an end the
    // app did not see, while it looked at another session, must not leave old changes on the map)
    readonly property var liveChanges: {
        const id = root.selected?.id ?? "";
        const l = host.live[id];
        return l && l.state !== "idle" ? (host.livefs[id] ?? null) : null;
    }
    // a session by id: from the list when it is there, else from what the host knows of it (a helper)
    function openSession(id) {
        const l = host.live[id];
        root.choose(root.history.find(s => s.id === id) ?? fm.byId[id]
                    ?? { id: id, tool: l?.tool || "claude", cwd: l?.cwd || "", title: l?.prompt || "", prompt: l?.prompt ?? "", lastPrompt: "",
                         started: l?.started ?? 0, updated: l?.last ?? 0 });
    }
    function nextNeedsYou() {
        const liveStore = (assistantViewLoader.item && assistantViewLoader.item.store) ? assistantViewLoader.item.store : null;
        const liveWaiting = Object.values(host.live)
            .filter(s => s.state === "waiting")
            .sort((a, b) => (a.started ?? 0) - (b.started ?? 0))
            .map(s => s.id);
        // Stay in Assistant mode if any waiting session belongs to an Assistant task!
        if (liveStore && liveStore._taskBySessionId) {
            const assistantWaitingTasks = [];
            for (let i = 0; i < liveWaiting.length; i++) {
                const tid = String(liveStore._taskBySessionId[liveWaiting[i]] ?? "");
                if (tid.length > 0 && assistantWaitingTasks.indexOf(tid) < 0)
                    assistantWaitingTasks.push(tid);
            }
            if (assistantWaitingTasks.length > 0 && (root.mode === "assistant" || liveWaiting.length === assistantWaitingTasks.length)) {
                root.setMode("assistant");
                const curIdx = assistantWaitingTasks.indexOf(liveStore.activeTaskId || "");
                const nextTid = assistantWaitingTasks[(curIdx + 1) % assistantWaitingTasks.length];
                liveStore.openTask(nextTid, "");
                return;
            }
        }
        const hookWaiting = Object.keys(root.hookStates ?? {})
            .filter(id => root.hookStates[id] === "waiting" && !liveWaiting.includes(id));
        const ids = liveWaiting.concat(hookWaiting);
        if (ids.length) {
            if (root.mode !== "projects") root.setMode("projects");
            root.openSession(ids[(ids.indexOf(root.selected?.id ?? "") + 1) % ids.length]);
            return;
        }
        if (liveStore && liveStore.needsYou && liveStore.needsYou.count > 0) {
            root.setMode("assistant");
            const actionable = [];
            for (let i = 0; i < liveStore.needsYou.count; i++) {
                const row = liveStore.needsYou.get(i);
                const needTid = row ? String(row.taskId ?? row.entityId ?? "").trim() : "";
                if (needTid.length > 0 && needTid.indexOf("mail://") !== 0 && needTid.indexOf("cal://") !== 0) {
                    if (!actionable.some(a => a.id === needTid))
                        actionable.push({ id: needTid, title: String(row.title ?? "") });
                }
            }
            if (actionable.length > 0) {
                const curTid = String(liveStore.activeTaskId ?? "");
                const idx = actionable.findIndex(a => a.id === curTid);
                const nextItem = actionable[(idx + 1) % actionable.length];
                liveStore.openTask(nextItem.id, nextItem.title);
            } else {
                liveStore.openPlace("today");
            }
            return;
        }
        if ((assistantModel.needsYouItems?.length ?? 0) > 0) {
            root.setMode("assistant");
            assistantModel.closeTaskView();
            root.assistantPlace = "today";
        }
    }
    Shortcut { enabled: root.mode === "projects" && !root.modalOverlayOpen; sequence: "Alt+Down"; onActivated: { cove.close(); rail.move(1); } }
    Shortcut { enabled: root.mode === "projects" && !root.modalOverlayOpen; sequence: "Alt+Up"; onActivated: { cove.close(); rail.move(-1); } }

    // Signals of packages that may land after this one: connected by name, ignored until they exist.
    Connections {
        target: conv
        ignoreUnknownSignals: true
        function onAgentChosen(tool) {
            if (!root.selected) return;
            root.selected = Object.assign({}, root.selected, { tool: tool });
            fm.rememberAgent(fm.folderForPath(root.selected.cwd || ""), tool);
        }
    }
    Connections {
        target: side
        ignoreUnknownSignals: true
        function onAttachRequested(path) { conv.take([path]); }
    }

    // ── the window (3-Plane Stratum Flagship Workspace) ─────────────────────
    S.MaterialWindow {
        id: surface
        anchors.fill: parent
        railWidth: root.mode === "assistant" && assistantViewLoader.item && assistantViewLoader.item.shell
            ? assistantViewLoader.item.shell.targetRailWidth
            : root.activeRailW
        Behavior on railWidth {
            NumberAnimation {
                duration: S.DS.dur(240)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: S.DS.easeArrive
            }
        }
        inspectorWidth: root.mode === "assistant" && assistantViewLoader.item && assistantViewLoader.item.shell
            ? Math.max(Math.round(assistantViewLoader.item.shell.effectiveInspectorWidth), root.assistantPrefsInspectorW)
            : root.activeInspectorW

        // Global pointer & keyboard-navigation tracker shared across BOTH Assistant & Projects (keyboard-only TFocusRing)
        PointHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad | PointerDevice.TouchScreen
            grabPermissions: PointerHandler.ApprovesTakeOverByAnything
            onActiveChanged: if (active) S.DS.markPointer()
        }
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab
                    || event.key === Qt.Key_Up || event.key === Qt.Key_Down
                    || event.key === Qt.Key_Left || event.key === Qt.Key_Right) {
                S.DS.keyboardNavActive = true;
            }
            event.accepted = false;
        }

        // Unified Matte Stratum Complete Assistant (owns full window with its own [Assistant | Projects] rail)
        // Keep active once loaded so switching Assistant <-> Projects preserves open tasks, live browser, and stream state,
        // but unload the hidden workspace under critical RAM pressure when idle with no unsaved draft (4 GB ARM64 lifecycle).
        property bool assistantShellLoaded: false
        readonly property string assistantRamWatermark: (assistantViewLoader.item && assistantViewLoader.item.store)
            ? String(assistantViewLoader.item.store.ramWatermark ?? "normal")
            : "normal"
        function _trimHiddenWorkspaceForRam() {
            if (surface.assistantRamWatermark !== "critical")
                return;
            if (root.mode === "assistant" && surface.projectsWorkspaceLoaded) {
                const projectsBusy = Boolean(conv.working || conv.running || conv.busy || (conv.queued && conv.queued.length > 0));
                if (!projectsBusy && !conv.hasDraft)
                    surface.projectsWorkspaceLoaded = false;
            } else if (root.mode === "projects" && surface.assistantShellLoaded) {
                const st = (assistantViewLoader.item && assistantViewLoader.item.store) ? assistantViewLoader.item.store : null;
                const assistantBusy = Boolean(st && (st.taskRunning
                    || (st.queuedInputs && st.queuedInputs.count > 0)
                    || (st.workerModel && st.workerModel.workers && st.workerModel.workers.count > 0)));
                if (!assistantBusy && !root.hasAssistantDirty)
                    surface.assistantShellLoaded = false;
            }
        }
        onAssistantRamWatermarkChanged: surface._trimHiddenWorkspaceForRam()
        Connections {
            target: root
            function onModeChanged() { surface._trimHiddenWorkspaceForRam(); }
        }
        Loader {
            id: assistantViewLoader
            anchors.fill: parent
            z: 5
            visible: root.mode === "assistant"
            active: surface.assistantShellLoaded || (root._modeResolved && root.mode === "assistant")
            sourceComponent: assistantShellComponent
            onLoaded: {
                Qt.callLater(() => { if (root.mode === "assistant") surface.assistantShellLoaded = true; });
                item.switchToProjects.connect(() => root.setMode("projects"));
                item.chooseFilesRequested.connect(startDir => root.pickAssistantFiles((startDir && String(startDir).length > 0) ? String(startDir) : root.home));
                item.chooseFolderRequested.connect(dir => root.pickAssistantFolder(dir || root.home));
                item.settingsRequested.connect(() => root.openPrefs());
                item.settingsAnchorRequested.connect(anchor => accounts.openSettings(anchor));
                item.toggleRailPreferenceRequested.connect(nextPref => root.setRailPref(nextPref));
                item.openSessionInProjects.connect(sid => {
                    root.setMode("projects");
                    if (sid.length > 0) {
                        root.openId(sid);
                        root.reveal(sid);
                    }
                });
                if (root.pendingAssistantPaths.length > 0 || root.pendingAssistantScope.length > 0) {
                    item.attachPaths(root.pendingAssistantPaths, root.pendingAssistantScope);
                    root.pendingAssistantPaths = [];
                    root.pendingAssistantScope = "";
                }
                if (root.pendingAssistantClip) {
                    item.openWebClip(root.pendingAssistantClip);
                    root.pendingAssistantClip = null;
                }
                if (root.pendingAssistantTaskId.length > 0) {
                    item.openTask(root.pendingAssistantTaskId);
                    root.pendingAssistantTaskId = "";
                }
                if (root.pendingAssistantPrompt.length > 0)
                    root.applyAssistantPrompt(root.pendingAssistantPrompt);
                else
                    Qt.callLater(() => { if (root.mode === "assistant" && item) item.focusInput(); });
            }
        }

        Component {
            id: assistantShellComponent
            AChrome.AssistantShellHost {
                sharedHost: host
                sharedAccounts: accounts
                homeDir: root.home
                netConnectivity: netState.connectivity
                externalRailPref: root.railPref
                externalInspectorWidth: root.assistantPrefsInspectorW
                externalOverlayOpen: root.modalOverlayOpen
                projectsHasWaiting: root.projectsHasWaiting
            }
        }

        // Lazy-loaded Projects Mode workspace (SessionList, Conversation, SidePanel, RailMenu, MediaViewer).
        // Stays completely uninstantiated while running in Assistant mode for lean 4 GB ARM64 memory.
        property bool projectsWorkspaceLoaded: false
        Loader {
            id: projectsWorkspaceLoader
            anchors.fill: parent
            z: 5
            visible: root.mode === "projects"
            active: surface.projectsWorkspaceLoaded || root.mode === "projects"
            sourceComponent: projectsWorkspaceComp
            onLoaded: Qt.callLater(() => { surface.projectsWorkspaceLoaded = true; })
        }

        Component {
            id: projectsWorkspaceComp

            Item {
                id: projectsWorkspaceRoot
                anchors.fill: parent
                readonly property alias rail: rail
                readonly property alias conv: conv
                readonly property alias side: side
                readonly property alias cove: cove
                readonly property alias mediaViewer: mediaViewer

        // Click-outside scrim when half-tile floating rail drawer or folded search peek is open in Projects mode
        Rectangle {
            visible: root.mode === "projects" && root.railCompact && (root.railHalfTilePeek || rail.wantsExpanded)
            anchors.fill: parent
            z: 13
            color: Qt.rgba(0, 0, 0, 0.28)
            MouseArea {
                anchors.fill: parent
                onClicked: {
                    root.railHalfTilePeek = false;
                    rail.dismissPeek();
                    if (root.selected) conv.focusComposer();
                    else surface.forceActiveFocus();
                }
            }
        }

        // ── Plane -1 / Floating Peek Sheet: Projects Mode Rail (hidden in Assistant mode) ──
        Item {
            id: railHost
            visible: root.mode === "projects"
            // Respects no-hover-expand: folded rail never auto-expands on mouse hover — only on explicit focus/drag/menu/toggle
            readonly property bool railPeeking: root.railCompact
                && root.mode === "projects" && (rail.wantsExpanded || root.railHalfTilePeek)
            property real peekT: railHost.railPeeking ? 1.0 : 0.0
            Behavior on peekT {
                NumberAnimation {
                    duration: S.DS.dur(railHost.railPeeking ? 260 : 200)
                    easing.type: railHost.railPeeking ? Easing.OutCubic : Easing.InOutCubic
                }
            }
            readonly property bool visuallyExpanded: !root.railCompact || railHost.railPeeking
            readonly property real expandT: Math.max(0, Math.min(1, (width - S.DS.railFoldedW) / (260 - S.DS.railFoldedW)))

            // Aligned cleanly to Plane 0's exact 8px concentric vertical inset (y=8..height-8) with opaque role-4
            // floating stone so zero stepped corners or double top rims ever appear.
            x: Math.round(surface.sheetInset * railHost.peekT)
            y: Math.round(surface.sheetInset * railHost.peekT)
            width: Math.round(surface.railWidth + (260 - surface.railWidth) * railHost.peekT)
            height: Math.max(0, surface.height - Math.round(surface.sheetInset * 2 * railHost.peekT))
            z: railHost.peekT > 0.01 ? 14 : 8

            // Full-height machined Stratum Floating Sheet (G2 squircle, overhead catchlight, soft contact AO)
            S.MaterialSurface {
                id: floatingRailSlab
                anchors.fill: parent
                visible: railHost.peekT > 0.005
                opacity: Math.min(1.0, railHost.peekT * 1.15)
                role: 4
                radius: S.DS.rGroup
                fillColor: S.DS.floatingRailGround
                edgeColor: "transparent"
                shadowStrength: 1.0 * railHost.peekT
            }

            // Clipped inner rail column keeps layout smooth with zero mid-flight reflow or text clipping
            Item {
                id: railClip
                anchors.fill: parent
                clip: true

            // Persistent Mode Switcher Header (adapts cleanly to Headband vs corner Buttons)
            Item {
                id: railHeader
                anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: S.DS.cornerTopInset }
                height: 44

                // Expanded / Peeking: crisp Stratum mode segmented toggle + live dots + fold/pin button
                RowLayout {
                    readonly property real showT: Math.max(0, Math.min(1, (railHost.expandT - 0.30) / 0.55))
                    visible: showT > 0.01
                    opacity: showT
                    anchors { top: parent.top; bottom: parent.bottom; left: parent.left; leftMargin: 10 }
                    width: 240
                    spacing: 6

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 30
                        radius: S.DS.rControl
                        color: S.DS.washTray

                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 2
                            spacing: 2

                            Repeater {
                                model: [
                                    { id: "assistant", label: "Assistant", dot: assistantModel.anyActive || assistantModel.needsYouCount > 0 },
                                    { id: "projects", label: "Projects", dot: root.projectsHasWaiting }
                                ]
                                delegate: Item {
                                    id: modeTab
                                    required property var modelData
                                    readonly property bool activeTab: root.mode === modeTab.modelData.id
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    activeFocusOnTab: true
                                    Accessible.role: Accessible.PageTab
                                    Accessible.name: modeTab.modelData.label
                                    scale: modeMa.pressed ? 0.97 : 1.0
                                    Behavior on scale {
                                        NumberAnimation {
                                            duration: modeMa.pressed ? 0 : S.DS.dur(80)
                                            easing.type: Easing.BezierSpline
                                            easing.bezierCurve: S.DS.easeArrive
                                        }
                                    }
                                    Keys.onReturnPressed: root.setMode(modeTab.modelData.id)
                                    Keys.onEnterPressed: root.setMode(modeTab.modelData.id)
                                    Keys.onSpacePressed: root.setMode(modeTab.modelData.id)

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: Math.max(4, S.DS.rControl - 2)
                                        color: modeTab.activeTab ? S.DS.washActive : S.DS.washHover
                                        opacity: modeTab.activeTab ? 1.0 : (modeMa.containsMouse ? 0.65 : 0.0)
                                        visible: opacity > 0.005
                                        Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                                    }

                                    S.TFocusRing {
                                        shown: modeTab.activeFocus
                                        corner: S.DS.rControl
                                        outset: 0
                                    }

                                    Row {
                                        anchors.centerIn: parent
                                        spacing: 5
                                        S.TText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: modeTab.modelData.label
                                            role: "row"; size: 13
                                            wght: modeTab.activeTab ? 560 : 450
                                            ink: modeTab.activeTab ? "main" : (modeMa.containsMouse ? "sec" : "meta")
                                        }
                                        Rectangle {
                                            visible: modeTab.modelData.dot
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: 5; height: 5; radius: 2.5
                                            color: S.DS.accent
                                        }
                                    }

                                    MouseArea {
                                        id: modeMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onPressed: S.DS.markPointer()
                                        onClicked: root.setMode(modeTab.modelData.id)
                                    }
                                }
                            }
                        }
                    }

                    S.TButton {
                        readonly property bool willExpand: root.width >= 900 ? root.railCompact : !railHost.railPeeking
                        icon: willExpand ? "left_panel_open" : "left_panel_close"
                        variant: "word"
                        compact: true
                        tooltip: willExpand ? "Expand sidebar (Ctrl+B)" : "Collapse sidebar (Ctrl+B)"
                        onClicked: root.toggleRail()
                    }
                }

                // Compact resting: centered expand toggle + quick Assistant switch (never traps mouse users in folded/half-tile)
                S.TButton {
                    readonly property real hideT: Math.max(0, Math.min(1, 1.0 - railHost.expandT * 2.5))
                    visible: hideT > 0.01
                    opacity: hideT
                    x: Math.round((S.DS.railFoldedW - width) * 0.5)
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "left_panel_open"
                    variant: "word"
                    compact: true
                    tooltip: "Expand sidebar (Ctrl+B)"
                    onClicked: root.toggleRail()
                }
            }

            // Folded Projects quick mode switch back to Assistant (matches AssistantRail folded Projects switch)
            Item {
                id: foldedModeSwitch
                readonly property real hideT: Math.max(0, Math.min(1, 1.0 - railHost.expandT * 2.5))
                visible: hideT > 0.01
                opacity: hideT
                anchors { left: parent.left; right: parent.right; top: railHeader.bottom }
                height: visible ? 34 : 0

                S.TButton {
                    x: Math.round((S.DS.railFoldedW - width) * 0.5)
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "diamond"
                    variant: "word"
                    compact: true
                    tooltip: "Switch to Assistant (Ctrl+1)"
                    onClicked: root.setMode("assistant")
                }
            }

            // Legacy Assistant Rail stub (AssistantShellHost owns full Assistant mode; id kept for header test anchor)
            Item { id: assistantRail; visible: false }

            // Projects Mode Rail (SessionList — full FolderModel, live triage chips, search, sticky Ctrl+J waiting bar)
            SessionList {
                id: rail
                visible: root.mode === "projects"
                anchors { left: parent.left; right: parent.right; top: foldedModeSwitch.bottom; bottom: parent.bottom }
                embeddedHeader: true
                forceExpanded: railHost.railPeeking
                loaded: root.loaded
                connected: host.connected
                limits: host.limits
                hostLive: host.live
                nowInfo: root.nowInfo
                compact: root.railCompact
                ground: S.DS.floatingRailGround
                onToggle: root.toggleRail()
                onJumpWaiting: root.nextNeedsYou()
                rows: root.railRows
                currentId: root.selected ? root.selected.id : ""
                counts: fm.counts
                marks: fm.marks
                targetFolders: fm.targets
                agents: root.agentsSeen
                provenance: root.provenanceClient
                cove: projectsWorkspaceRoot.cove
                shellUp: fm.shellUp
                saveFailed: fm.saveFailed
                hostNote: root.hostNote
                onChosen: s => { root.choose(s); if (s?.snippet !== undefined) conv.findWhenRead(rail.query.trim()); }
                onAct: (verb, arg, row) => root.act(verb, arg, row)
                onRenameAsked: row => root.askRename(row)
                onRenameRequested: (key, text) => root.renameRow(key, text)
                onMarkClicked: row => root.markClicked(row)
                onTyped: e => conv.typeInto(e)
                onGiveBack: conv.focusComposer()
                onPrefsRequested: root.openPrefs()
            }
            }
        }

        // ── Plane 0: Raised Matte Reading Sheet (Projects Conversation / Empty) ──
        Item {
            id: mainSheet
            visible: root.mode === "projects"
            x: surface.railWidth
            y: surface.sheetTop
            width: Math.max(0, surface.width - surface.railWidth - surface.sheetInset - (surface.inspectorWidth > 0 ? surface.inspectorWidth + surface.sheetGap : 0))
            height: Math.max(0, surface.height - y - surface.sheetInset)
            clip: true

            // Keep Conversation laid out once at the destination width while SidePanel opens,
            // closes, or widens, or while the left rail expands/folds (zero per-frame chat re-wrap).
            readonly property bool railAnimating: Math.abs(surface.railWidth - root.activeRailW) > 0.5
            readonly property bool inspectorAnimating: railAnimating
                || (root.panelDocked && ((root.panelShown > 0.001 && root.panelShown < 0.999) || side.widening))
            readonly property real settledInspectorW: root.panelDocked
                ? Math.round(Math.max(root.mode === "projects" && root.panelOpen && root.selected !== null ? side.targetWidth : 0,
                                      prefsSheetLoader.item && prefsSheetLoader.item.visible ? prefsSheetLoader.item.panelWidth * prefsSheetLoader.item.shown : 0))
                : 0
            readonly property real settledConvW: Math.max(0, surface.width - root.activeRailW - surface.sheetInset - (settledInspectorW > 0 ? settledInspectorW + surface.sheetGap : 0))

            Conversation {
                id: conv
                x: 0
                y: 0
                width: mainSheet.inspectorAnimating ? mainSheet.settledConvW : mainSheet.width
                height: mainSheet.height
                visible: root.mode === "projects" && !!root.selected
                host: root.hostClient
                accounts: root.accountsClient
                session: root.selected
                active: root.visible
                elsewhere: !!root.selected?.id && presence.agents.some(a => a.session === root.selected.id && !!a.window)
                forkOf: root.selected ? (fm.forks[root.selected.id]?.from ?? "") : ""
                pinned: root.selected ? fm.pins.includes(root.selected.id) : false
                folders: root.folders
                viewer: mediaViewer
                files: side
                panelOpen: root.panelOpen && side.visible
                reviewOpen: root.panelOpen && side.visible && side.shownTab === "review"
                livefs: root.liveChanges?.fs ?? null
                about: side.files.mapPickedName
                aboutRel: side.files.mapPicked
                onAboutCleared: side.files.pickPlace("")
                onPlaceOpened: rel => { side.files.revealPlace(rel); side.tab = "files"; root.panelOpen = true; }
                onCompareAsked: rel => { side.files.openCompare(`${side.files.cwd}/${rel}`); side.tab = "files"; root.panelOpen = true; }
                onHelperOpened: id => root.openSession(id)
                titleOf: id => { const s = root.history.find(x => x.id === id) ?? fm.byId[id]; return s ? fm.titleOf(s) : (root.hostClient.live[id]?.prompt ?? ""); }
                onPinToggled: if (root.selected) fm.togglePin(root.selected.id)
                onChangesViewed: edits => {
                    if (root.panelOpen && side.shownTab === "review" && side.review.keyOf(edits) === side.review.turnKey) root.panelOpen = false;
                    else { side.review.showTurn(edits); side.tab = "review"; root.panelOpen = true; }
                }
                onReviewToggled: { side.review.showTurn(null); root.togglePanel("review"); }
                onFilesToggled: root.panelOpen = !root.panelOpen
                agentsInfo: root.agentsInfo
                clock: root.clock
                canStop: root.canStop
                openAgent: root.panelOpen && side.shownTab === "agents" && side.agents.view === "agent" ? side.agents.shownAgent : ""
                openRun: root.panelOpen && side.shownTab === "agents" && side.agents.view === "run" ? side.agents.shownRun : ""
                openSwarm: root.panelOpen && side.shownTab === "agents" && side.agents.view === "swarm" ? side.agents.shownSwarm : ""
                onAgentOpened: a => side.openAgent(a)
                onRunOpened: r => side.openRun(r)
                onSwarmOpened: s => side.openSwarm(s)
                onStopTask: t => root.stopTask(t)
                onAgentsToggled: { if (!(root.panelOpen && side.shownTab === "agents")) side.agents.showList(); root.togglePanel("agents"); }
                need: root.accountsHeard ? "" : root.claudeNeed
                needChecking: claudeCheck.running
                ground: S.DS.bgElevated
                onPrefsRequested: root.openPrefs()
                onSettingsRequested: anchor => root.accountsClient.openSettings(anchor)
                hostNote: root.hostNote
                onRecheck: root.checkClaude()
                onRestartHost: root.restartHost()
                onStarted: s => { root.markMine(s.id); root.selected = s; }
                onFolderChosen: path => root.selected = Object.assign({}, root.selected, { cwd: path })
                onBrowseFolderRequested: root.pickComposerFolder(root.selected?.cwd || root.home)
                onBrowseFilesRequested: root.pickComposerFiles(root.selected?.cwd || root.home)
            }

            // Honest Stratum empty state (strictly when service is disconnected or no session chosen yet)
            Item {
                anchors.fill: parent
                visible: root.mode === "projects" && !root.selected

                Column {
                    anchors.centerIn: parent
                    width: Math.min(380, parent.width - 64)
                    spacing: 10

                    Item {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 44; height: 44
                        Rectangle {
                            anchors.fill: parent
                            radius: S.DS.rGroup
                            color: S.DS.washTray
                        }
                        S.TGlyph {
                            anchors.centerIn: parent
                            text: !host.connected ? (root.hostNote === "unreachable" ? "cloud_off" : "sync") : "chat_bubble_outline"
                            size: 20
                            ink: !host.connected ? (root.hostNote === "unreachable" ? "risk" : "accent") : "sec"
                        }
                    }

                    S.TText {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: !host.connected
                            ? (root.hostNote === "unreachable" ? "Praxis isn't connected" : "Connecting…")
                            : "Ready for a new session"
                        role: "section"; size: 17; wght: 580; ink: "main"
                    }
                    S.TText {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        text: !host.connected
                            ? (root.hostNote === "unreachable"
                                ? "Restart the connection to load your sessions."
                                : "Your sessions will appear as soon as the connection is ready.")
                            : "Pick a past session on the left, or start a fresh one in any folder."
                        role: "row"; size: 13; ink: "meta"
                    }
                    Item { width: 1; height: 6 }
                    S.TButton {
                        visible: host.connected || root.hostNote === "unreachable"
                        anchors.horizontalCenter: parent.horizontalCenter
                        icon: !host.connected ? "refresh" : "add"
                        text: !host.connected ? "Retry connection" : "New session"
                        variant: !host.connected ? "subtle" : "primary"
                        onClicked: {
                            if (!host.connected) root.restartHost();
                            else root.newSession(rail.cursorFolder());
                        }
                    }
                }
            }
        }

        // ── Plane 0-R: Raised Inspector Sheet (Review | Files | Results | Agents) ──
        SidePanel {
            id: side
            z: 6
            x: root.panelDocked
                ? (surface.width - surface.sheetInset - width)
                : (surface.width - surface.sheetInset - width)
            y: surface.sheetTop
            height: Math.max(0, surface.height - y - surface.sheetInset)
            width: root.panelDocked ? implicitWidth : Math.max(320, surface.width - surface.railWidth - surface.sheetInset * 2)
            visible: root.mode === "projects" && root.panelShown > 0
            transform: Translate { x: Math.max(0, 1 - root.panelShown) * (side.width + surface.sheetInset) }
            maxWidth: root.panelDocked ? Math.max(320, surface.width - surface.railWidth - 420) : Math.max(320, surface.width - surface.railWidth - 16)
            over: !root.panelDocked
            base: S.DS.bgElevated
            changes: root.panelShown > 0 ? conv.changes : root.noChanges
            items: root.panelShown > 0 ? conv.items : []
            derived: root.panelShown > 0 ? conv.derived : null
            editsFn: conv.lean ? conv.editsOf : null
            itemsRev: root.panelShown > 0 ? conv.rowsRev : 0
            livefs: root.panelShown > 0 ? (root.liveChanges?.fs ?? null) : null
            livefsTurn: root.liveChanges?.turn ?? 0
            copyFiles: conv.copyState?.kind === "layer" ? (conv.copyState.files ?? []) : []
            copyOf: conv.copyState?.kind === "layer" ? (conv.copyState?.of ?? "") : ""
            copyAfter: conv.copyState?.kind === "layer" ? (conv.copyState?.upper ?? "") : ""
            copyKept: conv.copyKept
            chooseItems: conv.pending[0]?.tool === "Choose" ? (conv.pending[0].input?.items ?? []) : []
            chosen: conv.questionBox && conv.questionBox.choosing ? (conv.questionBox.picked[conv.questionBox.current.question] ?? []) : []
            onChooseToggled: p => { const c = conv.questionBox; if (c && c.choosing) c.toggle(c.current.question, p, c.multi); }
            running: {
                if (!conv.busy || conv.pending.length) return "";
                const s = conv.openSteps.find(x => !String(x.tool ?? "").startsWith("mcp__tacit__"));
                return s ? (s.desc || "Working") : "";
            }
            locked: conv.locked
            caps: conv.caps
            fresh: root.selected ? !!root.selected.fresh : true
            sessionId: root.selected ? (root.selected.id || "") : ""
            cwd: root.selected ? (root.selected.cwd || "") : ""
            sendFn: text => conv.send(text)
            agentName: conv.agentName
            host: root.hostClient
            agentsInfo: root.agentsInfo
            canStop: root.canStop
            clock: root.clock
            onStopRequested: t => root.stopTask(t)
            onPictureRequested: p => mediaViewer.show(p)
            onRestartHostRequested: root.restartHost()
            onShowRequested: root.panelOpen = true
            onCloseRequested: root.panelOpen = false
        }

        RailMenu {
            id: cove
            z: 16
            anchors.fill: parent
            ground: S.DS.bgElevated
            live: host.live
            caps: root.capsOf(cove.row)
            titles: host.features.includes("titles")
            heldByTerminal: !!cove.row && !!cove.row.id && root.heldByTerminal(cove.row.id)
            presence: cove.row && cove.row.type === "folder" ? root.presenceIn(cove.row.fkey) : ({ windows: [], agents: [] })
            shellUp: fm.shellUp
            hostUp: host.connected
            workspace: Hyprland.focusedWorkspace?.id ?? -1
            onAct: (verb, arg) => root.act(verb, arg, cove.vrow)
            onDismissed: rail.coveDismissed()
            onModeChanged: { if (cove.mode !== "") root.closePrefs(); if (cove.mode === "folder") root.presenceClient.refresh(); }
        }

        MediaViewer { id: mediaViewer; z: 20; anchors.fill: parent; onClosed: conv.focusComposer() }
            }
        }

        // Lazy-loaded Preferences sheet (zero cold-start nodes until opened)
        Loader {
            id: prefsSheetLoader
            z: 10
            anchors.fill: parent
            active: root._prefsRequested
            asynchronous: false
            sourceComponent: Component {
                PrefsSheet {
                    id: prefsSheet
                    anchors.fill: parent
                    accounts: root.accountsClient
                    docked: root.panelDocked
                    folder: (root.mode === "assistant" && assistantViewLoader.item && assistantViewLoader.item.store)
                        ? String(assistantViewLoader.item.store.workingDir ?? "")
                        : (root.selected?.cwd ?? "")
                    folders: fm.targets.length > 0 ? fm.targets : root.folders
                    ground: S.DS.bgElevated
                    railEdgeX: surface.railWidth
                    panelWidth: 380
                    onSettingsRequested: anchor => root.accountsClient.openSettings(anchor)
                    onClosed: {
                        if (root.mode === "assistant" && assistantViewLoader.item && typeof assistantViewLoader.item.focusInput === "function")
                            Qt.callLater(() => { if (assistantViewLoader.item) assistantViewLoader.item.focusInput(); });
                        if (root.mode === "projects" && cove.mode === "") conv.focusComposer();
                    }
                    onShownChanged: {
                        if (!open && shown <= 0.001) {
                            Qt.callLater(() => {
                                if (prefsSheetLoader.item && !prefsSheetLoader.item.open && prefsSheetLoader.item.shown <= 0.001)
                                    root._prefsRequested = false;
                            });
                        }
                    }
                }
            }
            onLoaded: {
                if (item && typeof item.openFor === "function") {
                    const folderArg = root._pendingPrefsFolder;
                    root._pendingPrefsFolder = "";
                    item.openFor(folderArg);
                }
            }
        }

        // Lazy-loaded Stratum close-confirmation sheet when Assistant has unsaved edits or drafts
        Loader {
            id: closeConfirmLoader
            z: 30
            anchors.fill: parent
            active: root.closePromptOpen
            asynchronous: false
            sourceComponent: Component {
                Item {
                    id: closeConfirmDialog
                    objectName: "closeConfirmDialog"
                    property bool _shown: false
                    visible: root.closePromptOpen
                    focus: root.closePromptOpen
                    anchors.fill: parent
                    Component.onCompleted: {
                        if (visible) {
                            closeConfirmDialog.forceActiveFocus();
                            Qt.callLater(() => { closeConfirmDialog._shown = true; });
                        }
                    }
                    onVisibleChanged: {
                        if (visible) {
                            closeConfirmDialog.forceActiveFocus();
                            Qt.callLater(() => { closeConfirmDialog._shown = true; });
                        } else {
                            closeConfirmDialog._shown = false;
                        }
                    }
                    Keys.onEscapePressed: event => {
                        root.closePromptOpen = false;
                        event.accepted = true;
                    }

                    Rectangle {
                        anchors.fill: parent
                        color: Qt.rgba(0, 0, 0, 0.36)
                        opacity: closeConfirmDialog._shown ? 1.0 : 0.0
                        Behavior on opacity {
                            NumberAnimation {
                                duration: S.DS.dur(180)
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: S.DS.easeArrive
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            onPressed: S.DS.markPointer()
                            onClicked: root.closePromptOpen = false
                        }
                    }

                    Item {
                        anchors.centerIn: parent
                        width: Math.min(420, parent.width - 48)
                        implicitHeight: closeConfirmCol.implicitHeight + 36
                        height: implicitHeight
                        opacity: closeConfirmDialog._shown ? 1.0 : 0.0
                        scale: closeConfirmDialog._shown ? 1.0 : 0.97
                        Behavior on opacity {
                            NumberAnimation {
                                duration: S.DS.dur(180)
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: S.DS.easeArrive
                            }
                        }
                        Behavior on scale {
                            NumberAnimation {
                                duration: S.DS.dur(180)
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: S.DS.easeArrive
                            }
                        }

                        S.MaterialSurface {
                            anchors.fill: parent
                            radius: S.DS.rPanel
                            role: 3
                            fillColor: S.DS.bgElevated
                            edgeColor: "transparent"
                            shadowStrength: 0.92
                        }

                        ColumnLayout {
                            id: closeConfirmCol
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 20; rightMargin: 20 }
                            spacing: 12

                            S.TText {
                                Layout.fillWidth: true
                                text: "Leave with unsaved changes?"
                                role: "section"; size: 16; wght: 580; ink: "main"
                            }

                            S.TText {
                                objectName: "closeConfirmReasonText"
                                Layout.fillWidth: true
                                text: root.closePromptReason || "You have unsaved changes in Assistant."
                                textFormat: Text.PlainText
                                role: "row"; size: 13; ink: "sec"
                                wrapMode: Text.Wrap
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.topMargin: 4
                                spacing: 8

                                S.TButton {
                                    objectName: "closeConfirmDiscardBtn"
                                    text: "Discard and close"
                                    variant: "subtle"
                                    compact: true
                                    onClicked: {
                                        root.closePromptOpen = false;
                                        root.forceQuitConfirmed = true;
                                        root.visible = false;
                                        Qt.callLater(() => Qt.quit());
                                    }
                                }

                                Item { Layout.fillWidth: true }

                                S.TButton {
                                    objectName: "closeConfirmStayBtn"
                                    text: "Stay"
                                    variant: "primary"
                                    compact: true
                                    onClicked: root.closePromptOpen = false
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
