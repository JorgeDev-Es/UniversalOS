import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.tacit
import qs.modules.stratum as S
import "Limits.js" as Limits
import "Harness.js" as H

/**
 * The message box under the conversation, after OpenChamber's composer in the shell's tones:
 * a rounded field, attachments above it, then a row of chips (folder and agent for a new
 * session, model and effort, permission mode), the context meter and the send button, which turns
 * into stop while the agent works. Enter sends, Shift+Enter is a new line.
 *
 * A chip opens its choices in a small plain menu above the box (BoxShape), which has the keyboard
 * until it closes; the paperclip's picks, `@` files and folders and `/` commands open in the same
 * menu with the keyboard left in the text. Paste an image (Ctrl+V) or drop files anywhere on the
 * composer: they go with the message, images as images and the rest as files. A session running in
 * a terminal can be followed here but not typed into.
 */
Item {
    id: composer

    property bool working: false
    property bool canSteer: false      // true when the agent steers mid-turn (caps.steer); false queues for next turn
    property bool asking: false        // a permission or question card waits above the box
    property string askKind: ""        // "question" | "permission" while one waits
    property var answerFn: null        // set while a question waits: what is written here answers it
    property bool locked: false        // the session belongs to a terminal
    property var card: null            // the card waiting on top (Conversation): see cardKey
    // the person's own hand in the box since the session was opened (Conversation clears it) or the card on top came
    // up: a click in the text or a key typed there (arms). Only then does a card answer to the box's keys: opening a
    // session moves the keyboard here (a rail click, Down from the rail's search, Alt+Up/Down, the notch), and the
    // first Enter, pressed to go and type, allowed the card waiting there.
    // Settle-arm card keys after 250 ms when opening a waiting session or receiving a card:
    // prevents accidental Enter key-bounce from the rail while allowing Enter to work naturally
    // without clicking inside the empty composer box.
    property bool touched: false
    property var cardUp: null
    Timer {
        id: cardSettle
        interval: 250
        onTriggered: if (composer.card) composer.touched = true
    }
    onCardChanged: {
        if (composer.card && composer.card !== composer.cardUp) {
            composer.cardUp = composer.card;
            composer.touched = false;
            if (typeof cardSettle !== "undefined") cardSettle.restart();
        } else if (!composer.card) {
            if (typeof cardSettle !== "undefined") cardSettle.stop();
        }
    }
    onTouchedChanged: if (!composer.touched && composer.card && typeof cardSettle !== "undefined") cardSettle.restart()
    property bool fresh: false         // a new session: the folder can still change
    property string folder: ""
    property var folders: []           // [{ path, name }] recent project folders
    property string mode: "auto"
    property string model: ""          // a model id; "" or "default" is the agent's default
    property var commands: []          // [{ name, description, hint?, aliases?, kind? }]
    property string meter: ""          // "42% of context used · $0.31"
    property int meterPct: 0           // how full the context is, when the window is known
    // the session's agent, and what the host says of each (Host.agents); a fresh session can change it
    property string agent: "claude"
    property var agents: ({})
    readonly property var agentLabels: ({ claude: "Claude Code", codex: "Codex", antigravity: "Antigravity", pi: "Pi", opencode: "OpenCode" })
    readonly property string agentLabel: composer.agentLabels[composer.agent] ?? composer.agent
    // why an agent cannot start a session here, or "" when it can (signedIn null: not known)
    // a folder as the rail names it: the home folder is Home, any other its own name
    property bool onCopy: false
    // the background service makes copies (hello feature "copy"): an older one would run the agent in the folder itself
    property bool copyAvailable: false
    property bool layerAvailable: false   // any folder: the agent works in a layer over it (hello feature "layer")
    readonly property bool canCopy: composer.isRepo ? composer.copyAvailable : composer.layerAvailable
    // the plan's limits per account (agent-host): the box says the chosen account's once it is worth a glance
    property var limits: ({})
    property bool billedToKey: false          // billed to an API key (Conversation.billedToKey): no plan limits, the box says so
    readonly property var limitsNow: composer.billedToKey ? null : (composer.limits[composer.acctId] ?? null)
    property bool isRepo: false
    // the command is set here, not bound: a binding could still hold the last folder when it starts (FilesPane)
    function checkRepo() {
        composer.isRepo = false;
        repoCheck.running = false;
        if (!composer.folder.length) return;
        repoCheck.command = ["git", "-C", composer.folder, "rev-parse", "--verify", "-q", "HEAD"];
        repoCheck.running = true;
    }
    onFolderChanged: composer.checkRepo()
    Process {
        id: repoCheck
        onExited: code => composer.isRepo = code === 0
    }
    function placeWord(p) {
        if (!p || p === Quickshell.env("HOME")) return "Home";
        return p.split("/").filter(s => s.length).pop() || "/";
    }
    function agentBlock(tool) {
        const a = composer.agents[tool];
        if (!a) return tool === "claude" ? "" : "Needs the background service restarted";   // a host older than protocol 5
        if (!a.installed) return a.reason || "Not installed";
        return a.signedIn === false ? (a.reason || "Not signed in") : "";
    }
    // accounts, model lists and levels (AccountsModel); with a host that keeps none it is unavailable
    property var accounts: null
    property var host: null
    property var features: []          // the hello's features
    property string account: ""        // the chosen account; "" is the agent's default one
    property string effort: ""         // the chosen level; "" until one is picked
    property string reportedEffort: "" // the level the running session reports
    property var recent: []            // the models lately picked for this agent, newest first
    property string keepFolder: ""     // the folder "Use for new sessions in" keeps the run for
    property var modesAllowed: null    // the agent's modes (caps.modes); null offers the four that need nothing from the host
    property color ground: S.DS.bgElevated
    readonly property bool hasCatalog: composer.features.includes("catalog")
    readonly property bool hasAccounts: !!composer.accounts?.available
    readonly property string acctId: composer.account || (composer.hasAccounts ? composer.accounts.defaultAccount(composer.agent)?.id ?? "" : "")
    property var attachments: []       // files to send: images go as images, the rest as files
    // the conversation's send: false when the message could not go out (no host, a start refused),
    // and then nothing is cleared — a message typed into a dead socket used to vanish
    property var sendFn: null
    // asking aside: the box sends a side question instead of a message (Conversation's AsideCard)
    property bool aside: false
    property bool canAside: false
    // a new session (or one in a terminal) has no aside: left on, its chip hidden, Enter threw the message away
    onCanAsideChanged: if (!composer.canAside) composer.aside = false
    signal asideAsked(string question)
    // Flow's dictation, when flowd runs: the mic taps its shortcut (as the Copilot key does), and
    // Flow types what you say into this box
    property bool canDictate: false
    Process {
        id: flowProbe
        running: true
        command: ["bash", "-c", "[ -S \"$XDG_RUNTIME_DIR/flow.sock\" ] && echo yes"]
        stdout: StdioCollector { onStreamFinished: composer.canDictate = this.text.trim() === "yes" }
    }
    // flowd may start (or restart) after Praxis: look again each time the window gets the focus. So may an agent's
    // install or sign-in, done in a terminal: the host looks again only when asked (or every ten minutes), so it is
    // asked while the box shows a step for its agent or the agent menu is open.
    Connections {
        target: composer.Window.window
        function onActiveChanged() {
            if (!composer.Window.window.active) return;
            if (!flowProbe.running) flowProbe.running = true;
            if (composer.hasAccounts && (composer.needsStep || composer.menu === "agent")) composer.accounts.check("");
        }
    }
    function dictate() {
        input.forceActiveFocus();
        Quickshell.execDetached(["qs", "-p", Directories.shellFile, "ipc", "call", "dictation", "toggle"]);
    }
    // The keys a waiting card answers to, from the box (which keeps the keyboard, Tab too) while nothing is typed in it:
    // Enter its first answer, Esc its no, 1-9 its nth (the card's key()). With words in the box they are the box's:
    // Enter sends them, Esc stops the turn, a digit is typed. A held key's repeats are taken and do nothing: they come
    // to the box once its press has moved the keyboard here (the rail's Enter), and would answer this card and the next.
    // Until the box is touched they are not the card's: Enter sends nothing (the box is empty), a digit is typed and
    // Esc does nothing.
    function cardKey(e) {
        if (!composer.card || composer.aside || input.text.length > 0 || composer.attachments.length > 0) return false;
        if (e.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) return false;
        const k = e.key === Qt.Key_Return || e.key === Qt.Key_Enter ? (e.modifiers & Qt.ShiftModifier ? null : "enter")
            : e.key === Qt.Key_Escape ? "esc" : /^[1-9]$/.test(e.text) ? Number(e.text) : null;
        if (k === null) return false;
        if (e.isAutoRepeat) return true;
        return composer.touched ? (typeof composer.card.key === "function" && composer.card.key(k)) : k === "esc";
    }
    // a key that touches the box: any but a card's own (Enter, Esc, a digit), a modifier alone (the Alt of Alt+Down) and
    // a held key's repeats (a key held on the rail repeats here once its press has moved the keyboard)
    function arms(e) {
        if (e.isAutoRepeat || e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Escape || /^[0-9]$/.test(e.text)) return false;
        return ![Qt.Key_Shift, Qt.Key_Control, Qt.Key_Alt, Qt.Key_AltGr, Qt.Key_Meta, Qt.Key_Super_L, Qt.Key_Super_R,
                 Qt.Key_CapsLock, Qt.Key_NumLock].includes(e.key);
    }
    signal stop()
    signal folderPicked(string path)
    signal browseFolderRequested()
    signal browseFilesRequested()
    signal agentPicked(string agent, string account, bool keep)
    signal modelPicked(string model, string effort, bool keep)
    signal effortPicked(string level, bool keep)
    signal modePicked(string mode, bool keep)
    signal prefsRequested()
    signal settingsRequested(string anchor)

    readonly property var modes: [
        // the chip shows the label: what the agent may do on its own, in words
        { id: "auto", label: "Asks when needed", glyph: "shield", about: "decides what needs your OK" },
        { id: "manual", label: "Asks first", glyph: "back_hand", about: "asks before every edit and action" },
        { id: "acceptEdits", label: "Edits freely", glyph: "edit_note", about: "edits files freely, asks before actions" },
        { id: "plan", label: "Plans only", glyph: "map", about: "reads and plans, changes nothing" },
        // Claude Code's bypassPermissions: offered only when the agent lists it (the host starts Claude able to take it)
        { id: "bypassPermissions", label: "Full access", glyph: "lock_open", about: "runs edits and actions without asking" }
    ]
    function modeLabelOf(id) {
        if (id === "bypassPermissions") return "Full access";
        if (composer.agent === "codex") return H.codexModeLabel(id);
        if (composer.agent === "opencode") return H.opencodeModeLabel(id);
        if (composer.agent === "pi") return H.piModeLabel(id);
        return (composer.modes.find(m => m.id === id) ?? composer.modes[0]).label;
    }
    function modeAboutOf(id) {
        if (composer.agent === "codex") {
            switch (id) {
            case "plan": return "reads and plans without changing files";
            case "auto": return "edits files and checks risky actions";
            case "acceptEdits": return "edits files freely, asks when needed";
            case "manual": case "default": return "edits files, asks before unfamiliar actions";
            case "bypassPermissions": return "runs edits and actions without asking";
            }
        } else if (composer.agent === "opencode") {
            switch (id) {
            case "plan": return "reads and plans, changes nothing";
            case "auto": return "edits files freely, asks before actions";
            case "acceptEdits": return "edits files freely, asks before actions";
            case "manual": case "default": return "asks before edits and actions";
            case "bypassPermissions": return "runs edits and actions without asking";
            }
        } else if (composer.agent === "pi") {
            switch (id) {
            case "plan": return "reads and plans, changes nothing";
            case "auto": return "edits files freely, asks before actions";
            case "acceptEdits": return "edits files freely, asks before actions";
            case "manual": case "default": return "asks before every edit and action";
            case "bypassPermissions": return "runs edits and actions without asking";
            }
        }
        return (composer.modes.find(m => m.id === id) ?? composer.modes[0]).about;
    }
    // a host that reads no model lists: Claude Code's own names
    readonly property var oldModels: [
        { id: "", label: "Model" },
        { id: "opus", label: "Opus" },
        { id: "sonnet", label: "Sonnet" },
        { id: "haiku", label: "Haiku" }
    ]

    // ── the run chip: model label · harness-native effort/reasoning/thinking/variant word ──
    readonly property var effortWords: ({ low: "low", medium: "medium", high: "high", xhigh: "extra high", max: "max",
                                          ultra: "ultra", off: "off", none: "none", minimal: "minimal" })
    readonly property string effortNoun: composer.agent === "codex" ? "reasoning"
        : (composer.agent === "pi" || composer.agent === "antigravity") ? "thinking"
        : composer.agent === "opencode" ? "variant"
        : "effort"
    // the copy AccountsModel holds; asked for outside the binding (asking writes the request tag)
    readonly property string catalogKey: composer.hasCatalog && composer.hasAccounts ? composer.accounts.catalogKey(composer.agent, composer.acctId, composer.folder) : ""
    readonly property var catalog: composer.catalogKey ? composer.accounts.catalogs[composer.catalogKey] ?? null : null
    onCatalogKeyChanged: if (composer.catalogKey) Qt.callLater(() => composer.accounts.catalog(composer.agent, composer.account, composer.folder))
    Component.onCompleted: { composer.checkRepo(); if (composer.catalogKey) composer.accounts.catalog(composer.agent, composer.account, composer.folder); }
    // the catalog as the menu shows it: the default folded into its model, variants in words
    readonly property var shapedModels: composer.hasCatalog && composer.hasAccounts ? composer.accounts.shapeModels(composer.catalog?.models ?? []) : []
    readonly property var runModel: composer.hasAccounts ? composer.accounts.modelRowOf(composer.shapedModels, composer.model) : null
    // the catalog's real model label (never a hardcoded "Default model" placeholder)
    readonly property string runLabel: {
        if (!composer.hasCatalog) return composer.oldModels.find(m => m.id === composer.model)?.label ?? composer.model;
        const m = composer.runModel;
        if (m && !m.plainDefault) return m.label;
        const firstReal = composer.shapedModels.find(x => !x.plainDefault);
        if (firstReal && (!composer.model || composer.model === "default")) return firstReal.label;
        if (composer.model && composer.model !== "default") return composer.accounts?.plainId(composer.model) ?? composer.model;
        if (composer.hasAccounts && composer.catalog === null) return "Loading models…";
        return composer.needsStep ? "Set up" : "Models";
    }
    // the level picked, else the one the session reports, else the model's own
    readonly property string runLevel: {
        const l = composer.runModel?.efforts ?? [];
        return [composer.effort, composer.reportedEffort, composer.runModel?.defaultEffort].find(x => x && l.includes(x)) ?? "";
    }
    // "high effort" / "high reasoning" / "high thinking" / "high variant"
    readonly property string runEffort: {
        const e = composer.runLevel;
        if (!e) return (composer.runModel?.efforts ?? []).length ? `default ${composer.effortNoun}` : "";
        return e === "off" || e === "none" ? `${composer.effortNoun} off` : `${composer.effortWords[e] ?? e} ${composer.effortNoun}`;
    }
    // the level last asked for: a model that offers it again gets it back (Haiku has none, Opus returns to it)
    property string effortWish: ""
    onAgentChanged: composer.effortWish = ""

    // ── what the chosen account needs before it can run ─────────────────────
    readonly property string step: {
        if (!composer.hasAccounts) return "";
        const s = composer.accounts.stepOf(composer.agent, composer.acctId);
        return s === "signedOut" && (composer.agent === "pi" || composer.agent === "opencode") ? "noProvider" : s;
    }
    // a started session's process may already hold the key, so a locked or absent keyring only stops a fresh one
    readonly property bool needsStep: composer.hasAccounts && (composer.accounts.stepWord(composer.step) !== ""
        || ((composer.step === "locked" || composer.step === "noKeyring") && composer.fresh))
    // said in the chip row for a fresh session; a started one says it when a send needs it, or
    // when its process ends for want of a sign-in (Conversation)
    readonly property bool showStep: composer.needsStep && composer.fresh
    // Enter was pressed while the step line shows: the line says the message was not sent (it stays in the box)
    property bool notSent: false
    onStepChanged: composer.notSent = false
    readonly property string stepLine: {
        // no agent ready at all: the one sentence Tacit uses for it everywhere (the notch, Settings)
        if (composer.hasAccounts && !composer.accounts.anyReady && ["notInstalled", "needsNode", "signedOut", "noProvider"].includes(composer.step))
            return "No agent is set up yet";
        const n = composer.agentLabel;
        switch (composer.step) {
        case "signedOut": return `${n} isn't signed in`;
        case "expired": return `Your ${n} sign-in has expired`;
        case "noProvider": return `${n} needs a provider`;
        case "notInstalled": return `${n} isn't installed`;
        case "needsNode": return `${n} needs one more install first`;
        case "locked": return "The keyring is locked";
        case "noKeyring": return "The keyring isn't running. Sign out and in again to start it.";
        case "noKey": return `${n} has no key`;
        case "keyRefused": return `${n}'s key was refused`;
        }
        return composer.hasAccounts ? composer.accounts.factsOf(composer.agent, composer.acctId) : "";
    }
    readonly property var agentAccounts: composer.hasAccounts ? composer.accounts.accountsOf(composer.agent) : []

    // ── the menus ───────────────────────────────────────────────────────────
    // A chip's menu (agent | run | mode | folder) has the keyboard while it is open; the
    // paperclip's, `@` and `/` lists (`suggest`) leave it in the text. One opening closes the other.
    property string menu: ""
    property string menuShown: ""      // what the menu draws: kept while it fades out
    property bool menuSetup: false     // the agent menu opened for the first run
    property bool menuOpenedByKeyboard: false
    readonly property bool menuOpen: composer.menu !== "" || composer.suggest.items.length > 0
    readonly property real menuMaxHeight: Math.min(520, (composer.Window.window?.height ?? 800) * 0.6) - 8
    function openMenu(kind, setup) {
        if (composer.locked) return;
        // a started session keeps its agent: its menu only holds the step its account needs
        if (kind === "agent" && !composer.fresh && !composer.needsStep) return;
        if (kind === "run" && !composer.hasCatalog && composer.agent !== "claude") return;   // no lists: only Claude has names
        composer.suggest = { kind: "", items: [], start: 0 };
        composer.menuOpenedByKeyboard = S.DS.keyboardNavActive || (Date.now() - S.DS.lastPointerMs > 120);
        composer.menuSetup = !!setup;
        composer.menu = kind;
        composer.menuShown = kind;
        Qt.callLater(() => {
            const c = menuContent.item;
            if (!c || composer.menu !== kind) return;
            if (c.reset) c.reset();
            if (kind === "agent" && composer.needsStep && c.openStep) c.openStep(composer.agent, composer.acctId);
            c.forceActiveFocus();
        });
    }
    // the text has the keyboard again, its cursor where it was
    function closeMenu() {
        if (composer.menu === "") return;
        composer.menu = "";
        input.forceActiveFocus();
    }
    function toggleMenu(kind) { composer.menu === kind ? composer.closeMenu() : composer.openMenu(kind); }
    function dismiss() {
        if (composer.menu !== "") composer.closeMenu();
        else composer.suggest = { kind: "", items: [], start: 0 };
    }
    onFreshChanged: {
        if (!composer.fresh) composer.onCopy = false;
        if (!composer.fresh && (composer.menu === "agent" || composer.menu === "folder")) composer.closeMenu();
    }
    onLockedChanged: if (composer.locked) composer.dismiss()
    function focusInput() { input.forceActiveFocus(); }
    function setText(t) { input.text = t; input.cursorPosition = t.length; input.forceActiveFocus(); }
    // Like setText, but a draft already in the box is kept: the text goes after it. An empty text changes nothing.
    function addText(t) {
        const cur = input.text.replace(/\s+$/, "");
        if (!t.length || cur === t.trim()) { input.forceActiveFocus(); return; }
        composer.setText(cur.length ? `${cur}\n\n${t}` : t);
    }
    readonly property string text: input.text
    // a session's own draft, put back when it is opened again (no focus taken: opening a session is not typing)
    function setDraft(t, files) { input.text = t; input.cursorPosition = t.length; composer.attachments = files; }
    function isImage(p) { return /\.(png|jpe?g|gif|webp)$/i.test(p); }
    function submit() {
        if (composer.aside) {
            const q = input.text.trim();
            if (!q.length) return;
            composer.asideAsked(q);
            input.text = "";
            // one question: the next Enter is a message again (the chip again asks a follow-up, in the same thread)
            composer.aside = false;
            return;
        }
        const t = input.text.trim();
        // a question above the box: what is written here is the answer (the card's own field read as a second box)
        if (composer.answerFn && t.length) {
            composer.answerFn(t);
            input.text = "";
            return;
        }
        // a started session's box says "Enter sets it up": it does, with nothing typed too
        if (composer.needsStep && !composer.showStep && !composer.locked) {
            composer.openMenu("agent");
            return;
        }
        if ((!t.length && !composer.attachments.length) || composer.locked) return;
        if (t === "/model" || t === "/effort") {
            input.text = "";
            composer.openMenu("run");
            return;
        }
        // an account that needs a step first: the message stays. A new session's step line says it was not
        // sent, beside its action; a started one (no line) opens its step
        if (composer.needsStep) {
            if (composer.showStep) composer.notSent = true;
            else composer.openMenu("agent");
            return;
        }
        const files = composer.attachments.filter(p => !composer.isImage(p));
        const text = t.length ? t : (files.length ? "Look at these." : "Look at this.");
        if (!composer.sendFn || !composer.sendFn(text, composer.attachments.filter(p => composer.isImage(p)), files)) return;
        input.text = "";
        composer.attachments = [];
        composer.suggest = { kind: "", items: [], start: 0 };
    }
    function attach(path) {
        if (!composer.attachments.includes(path)) composer.attachments = composer.attachments.concat([path]);
    }
    // files chosen elsewhere (Files' pick, a drop): they go with the next message
    function take(paths) {
        for (const p of paths) composer.attach(p);
        input.forceActiveFocus();
    }
    function insertAtCursor(s) {
        const c = input.cursorPosition;
        input.text = input.text.substring(0, c) + s + input.text.substring(c);
        input.cursorPosition = c + s.length;
    }

    // ── what you probably want to attach ────────────────────────────────────
    // The desktop's own record of where files came from (Files' origins index, read only): the
    // latest downloads, screenshots and phone files, phrased the way Files phrases them.
    FileView {
        id: originsFile
        path: `${Directories.state}/user/files/origins.json`
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
    }
    readonly property var recentFiles: {
        let idx = {};
        try { const d = JSON.parse(originsFile.text() || "{}"); idx = d.index ?? d; } catch (e) {}
        const app = a => { const x = (a ?? "").toLowerCase(); return x.startsWith("zen") ? "zen" : x.split(".").pop(); };
        return Object.keys(idx).filter(p => ["download", "screenshot", "phone"].includes(idx[p]?.kind))
            .sort((a, b) => (idx[b].at ?? 0) - (idx[a].at ?? 0)).slice(0, 8)
            .map(p => {
                const o = idx[p];
                const line = o.kind === "screenshot" ? Voice.facts([o.app ? `screenshot of ${app(o.app)}` : "screenshot", o.title])
                    : o.kind === "phone" ? `from ${o.device || "your phone"}` : Voice.facts([o.app ? `from ${app(o.app)}` : "", o.title]);
                return { path: p, kind: o.kind, line: line, at: o.at ?? 0 };
            });
    }
    property bool clipImage: false
    Process {
        id: clipCheck
        command: ["bash", "-c", "wl-paste --list-types 2>/dev/null | grep -qE '^image/(png|jpeg|webp|gif)$' && echo yes"]
        stdout: StdioCollector {
            onStreamFinished: {
                const had = composer.clipImage;
                composer.clipImage = this.text.trim() === "yes";
                if (composer.clipImage !== had && composer.suggest.kind === "attach") composer.patchPasteRow();
            }
        }
    }
    readonly property var pasteRow: ({ label: "Image on the clipboard", after: "paste it here", act: "paste" })
    // The probe answers after the list is already open. Only the paste row goes in or out, and what
    // is picked stays on the same entry: rebuilding the list moved every row under the pointer.
    function patchPasteRow() {
        const chosen = composer.suggest.items[composer.pick];
        const rest = composer.suggest.items.filter(i => i.act !== "paste");
        const rows = composer.clipImage ? [composer.pasteRow].concat(rest) : rest;
        composer.suggest = { kind: "attach", start: composer.suggest.start, items: rows };
        composer.pick = Math.max(0, rows.indexOf(chosen));
    }
    function recentRows(n) {
        return composer.recentFiles.slice(0, n).map(r => ({
            label: r.path.split("/").pop(), after: Voice.facts([r.line, Voice.age(r.at)]), act: "attach", path: r.path }));
    }
    // the paperclip: clipboard image, recent files, then Files for anything else
    function openAttach() {
        const rows = [];
        if (composer.clipImage) rows.push(composer.pasteRow);
        if (composer.menu !== "") composer.closeMenu();
        composer.suggest = { kind: "attach", start: -1, items: rows.concat(composer.recentRows(6)).concat([
            { label: "Browse in Files…", after: composer.folder.startsWith("/") ? composer.folder.split("/").pop() || "/" : "home", act: "browse" }]) };
        composer.pick = 0;
        input.forceActiveFocus();
    }
    function browse() {
        composer.browseFilesRequested();
    }

    // ── @ files and / commands ─────────────────────────────────────────────
    property var files: []
    property var dirs: []              // every folder the files are in, "a/" and "a/b/"
    property string filesFor: ""
    property double filesAt: 0
    property int fileSuggestGen: 0
    property var suggest: ({ kind: "", items: [], start: 0 })
    property int pick: 0
    property var shown: []            // what the list draws: kept while it fades out
    property string shownKind: ""
    readonly property bool hasRustFilesSuggest: !!composer.host && composer.host.connected && composer.features.includes("files_suggest")
    Timer {
        id: rustSuggestDebounce
        property string typed: ""
        property int startPos: 0
        interval: 25
        onTriggered: {
            if (!composer.hasRustFilesSuggest || !composer.folder.startsWith("/")) return;
            const gen = ++composer.fileSuggestGen;
            const typed = rustSuggestDebounce.typed;
            const startPos = rustSuggestDebounce.startPos;
            const q = typed.toLowerCase();
            const hasBase = q.includes("/");
            composer.host.request({ op: "files_suggest", cwd: composer.folder, query: typed, limit: 24 }, m => {
                if (gen !== composer.fileSuggestGen || m?.ev !== "files_suggest" || !Array.isArray(m.items)) return;
                const name = p => { const t = String(p ?? "").replace(/\/$/, ""); return t.substring(t.lastIndexOf("/") + 1); };
                const parent = p => { const t = String(p ?? "").replace(/\/$/, ""); return t.includes("/") ? t.substring(0, t.lastIndexOf("/")) : ""; };
                const dirsOut = [], filesOut = [];
                for (const it of m.items) {
                    const p = String(it?.path ?? "");
                    if (!p.length) continue;
                    if (it.dir) {
                        if (dirsOut.length < 3) dirsOut.push({ label: name(p) + "/", after: parent(p), middle: true, insert: composer.mention(p.endsWith("/") ? p : p + "/", true), keep: true });
                    } else if (filesOut.length < 8) {
                        filesOut.push({ label: name(p), after: parent(p), middle: true, insert: composer.mention(p, false) });
                    }
                }
                const recent = hasBase ? [] : q.length ? composer.recentRows(8).filter(r => composer.score(r.label, q) >= 0).slice(0, 3) : composer.recentRows(3);
                composer.suggest = { kind: "file", start: startPos, items: recent.concat(dirsOut, filesOut).slice(0, 9) };
                composer.pick = 0;
            });
        }
    }
    onSuggestChanged: {
        if (composer.suggest.items.length) {
            if (composer.menu !== "") composer.menu = "";
            composer.shown = composer.suggest.items;
            composer.shownKind = composer.suggest.kind;
            composer.menuShown = "";
            clearShown.stop();
        } else if (composer.shown.length) {
            clearShown.restart();
        }
    }
    Timer { id: clearShown; interval: 160; onTriggered: { composer.shown = []; composer.shownKind = ""; } }
    Process {
        id: listFiles
        command: ["bash", "-c", "cd \"$1\" 2>/dev/null && { { git -c core.quotepath=off ls-files -z -co --exclude-standard 2>/dev/null | tr \"\\0\" \"\\n\"; [ ${PIPESTATUS[0]} -eq 0 ]; } || fd -t f --max-depth 6 . ; } | head -20000", "_", composer.filesFor]
        stdout: StdioCollector {
            onStreamFinished: {
                composer.files = this.text.split("\n").filter(l => l.length);
                const seen = {};
                for (const f of composer.files)
                    for (let i = f.indexOf("/"); i > 0; i = f.indexOf("/", i + 1)) seen[f.substring(0, i + 1)] = true;
                composer.dirs = Object.keys(seen).sort();
                composer.filesAt = Date.now();
                composer.refreshSuggest();
            }
        }
    }
    function score(path, q) {   // a subsequence match, scored for runs and a hit in the name
        const p = path.toLowerCase();
        let i = 0, s = 0, run = 0, last = -2;
        for (const ch of q) {
            const at = p.indexOf(ch, i);
            if (at < 0) return -1;
            run = at === last + 1 ? run + 1 : 0;
            s += 1 + run * 2;
            last = at; i = at + 1;
        }
        const name = p.substring(p.lastIndexOf("/") + 1);
        return s + (name.includes(q) ? 10 : 0) - p.length * 0.01;
    }
    // `@path`, or `@"path with spaces"` (Claude Code's quoted form); a folder keeps the list open on it
    function mention(path, open) {
        return /\s/.test(path) ? `@"${path}` + (open ? "" : `" `) : `@${path}` + (open ? "" : " ");
    }
    function refreshSuggest() {
        const before = input.text.substring(0, input.cursorPosition);
        let m = /(^|\s)@(?:"([^"]*)|([^\s@"]*))$/.exec(before);
        if (m) {
            const typed = m[2] ?? m[3] ?? "";
            const startPos = input.cursorPosition - typed.length - (m[2] !== undefined ? 2 : 1);
            // Fast path: offload @ mention walk + fuzzy scoring to agent-host's Rust files_suggest (<1 ms warm)
            if (composer.hasRustFilesSuggest && composer.folder.startsWith("/")) {
                rustSuggestDebounce.typed = typed;
                rustSuggestDebounce.startPos = startPos;
                rustSuggestDebounce.restart();
                return;
            }
            // Fallback for older host: read again when folder changed or listing is over 10 s old
            if (composer.folder.startsWith("/") && !listFiles.running
                    && (composer.filesFor !== composer.folder || (composer.suggest.kind !== "file" && Date.now() - composer.filesAt > 10000))) {
                composer.filesFor = composer.folder;
                listFiles.running = true;
            }
            const q = typed.toLowerCase();
            const cut = q.lastIndexOf("/");
            const base = q.substring(0, cut + 1), rest = q.substring(cut + 1);
            const name = p => { const t = p.replace(/\/$/, ""); return t.substring(t.lastIndexOf("/") + 1); };
            const parent = p => { const t = p.replace(/\/$/, ""); return t.includes("/") ? t.substring(0, t.lastIndexOf("/")) : ""; };
            // inside a folder: its own folders and files, matched on what follows it
            const fileHits = [], dirHits = [];
            for (const f of composer.files) {
                if (base && !f.toLowerCase().startsWith(base)) continue;
                const sc = rest.length ? composer.score(base ? f.substring(base.length) : f, rest) : 0;
                if (sc >= 0) fileHits.push({ p: f, sc: sc });
                if (!rest.length && fileHits.length > 40) break;
            }
            for (const d of composer.dirs) {
                const low = d.toLowerCase();
                if (base ? !low.startsWith(base) || low.length === base.length || low.substring(base.length).indexOf("/") !== low.length - base.length - 1
                         : (!rest.length && d.indexOf("/") !== d.length - 1)) continue;
                const sc = rest.length ? composer.score(name(d), rest) : 0;
                if (sc >= 0) dirHits.push({ p: d, sc: sc });
            }
            fileHits.sort((a, b) => b.sc - a.sc);
            dirHits.sort((a, b) => b.sc - a.sc);
            const folders = dirHits.slice(0, 3).map(h => ({ label: name(h.p) + "/", after: parent(h.p), middle: true, insert: composer.mention(h.p, true), keep: true }));
            const project = fileHits.slice(0, 8).map(h => ({ label: name(h.p), after: parent(h.p), middle: true, insert: composer.mention(h.p, false) }));
            const recent = base ? [] : q.length ? composer.recentRows(8).filter(r => composer.score(r.label, q) >= 0).slice(0, 3) : composer.recentRows(3);
            composer.suggest = { kind: "file", start: input.cursorPosition - typed.length - (m[2] !== undefined ? 2 : 1), items: recent.concat(folders, project).slice(0, 9) };
            composer.pick = 0;
            return;
        }
        rustSuggestDebounce.stop();
        composer.fileSuggestGen++;
        m = /^\/([\w:.-]*)$/.exec(before);
        if (m) {
            // name prefix, then an alias's prefix, then the name holding it, then a word of what it does
            const q = m[1].toLowerCase();
            const rank = c => {
                const n = c.name.toLowerCase();
                if (n.startsWith(q)) return [0, ""];
                const al = (c.aliases ?? []).find(a => a.toLowerCase().startsWith(q));
                if (al) return [1, al];
                if (n.includes(q)) return [2, ""];
                if ((c.description ?? "").toLowerCase().split(/\W+/).some(w => w.length && w.startsWith(q))) return [3, ""];
                return null;
            };
            const hits = [];
            composer.commands.forEach((c, i) => { const r = rank(c); if (r) hits.push({ c: c, r: r, i: i }); });
            hits.sort((a, b) => a.r[0] - b.r[0] || a.i - b.i);
            composer.suggest = { kind: "command", start: 0,
                items: hits.map(h => ({ label: `/${h.c.name}`, after: [h.c.hint ?? "", h.r[1] ? `also /${h.r[1]}` : "", h.c.description ?? ""].filter(x => x).join("  "),
                                        insert: `/${h.c.name} `, cmd: h.c.name })) };
            composer.pick = 0;
            return;
        }
        composer.suggest = { kind: "", items: [], start: 0 };
    }
    function accept(i) {
        const it = composer.suggest.items[i];
        if (!it) return;
        if (it.act) {   // the paperclip's rows, and recent files offered under @
            if (composer.suggest.start >= 0) {
                const c = input.cursorPosition;
                input.text = input.text.substring(0, composer.suggest.start) + input.text.substring(c);
                input.cursorPosition = composer.suggest.start;
            }
            composer.suggest = { kind: "", items: [], start: 0 };
            if (it.act === "attach") composer.attach(it.path);
            else if (it.act === "paste") pasteImage.trigger(true);
            else if (it.act === "browse") composer.browse();
            return;
        }
        // /model and /effort are the run menu, not words for the agent
        if (it.cmd === "model" || it.cmd === "effort") {
            input.text = input.text.substring(input.cursorPosition);
            composer.openMenu("run");
            return;
        }
        const c = input.cursorPosition;
        input.text = input.text.substring(0, composer.suggest.start) + it.insert + input.text.substring(c);
        input.cursorPosition = composer.suggest.start + it.insert.length;
        // a folder: the list stays open on what is in it
        if (it.keep) composer.refreshSuggest();
        else composer.suggest = { kind: "", items: [], start: 0 };
    }

    // Ctrl+V with an image on the clipboard saves it and attaches it; anything else pastes as text. The first of the
    // types an agent takes (png, jpeg, webp, gif) is saved under its own extension; a clipboard with only others pastes as text.
    // A pasted screenshot can show anything: its folder and file are yours alone (the default umask left them readable by others).
    Process {
        id: pasteImage
        property bool imageOnly: false
        function trigger(onlyImage) {
            pasteImage.imageOnly = !!onlyImage;
            pasteImage.running = false;
            pasteImage.running = true;
        }
        environment: ({ PRAXIS_PASTE_IMAGE_ONLY: pasteImage.imageOnly ? "1" : "0" })
        // a picture is attached when explicitly requested (Attach -> Image on the clipboard) or when there
        // is no text beside it: office apps copy cells as both text and a picture of them, and Ctrl+V pastes text
        command: ["bash", "-c", "t=$(wl-paste --list-types 2>/dev/null); if [ \"${PRAXIS_PASTE_IMAGE_ONLY:-0}\" = \"1\" ] || ! printf '%s\\n' \"$t\" | grep -q '^text/plain'; then for ty in image/png image/jpeg image/webp image/gif; do if printf '%s\\n' \"$t\" | grep -qx \"$ty\"; then d=\"$HOME/.cache/agent-host/paste\"; umask 077; mkdir -p \"$d\"; chmod 700 \"$d\"; f=\"$d/$(date +%s%N).${ty#image/}\"; if wl-paste --type \"$ty\" > \"$f\"; then echo \"$f\"; else rm -f \"$f\"; fi; break; fi; done; fi"]
        stdout: StdioCollector {
            onStreamFinished: {
                const p = this.text.trim();
                const only = pasteImage.imageOnly;
                pasteImage.imageOnly = false;
                if (p.length) composer.attach(p);
                else if (!only) input.paste();
            }
        }
    }

    implicitHeight: box.height + 16

    // a drop anywhere on the composer, its menu included, goes with the message
    readonly property bool dragging: drop.containsDrag || slabDrop.containsDrag
    function dropped(d) {
        for (const u of d.urls ?? []) {
            const url = u.toString();
            // a link dragged from a browser is text for the message, not a file to read
            if (/^[a-z][a-z0-9+.-]*:/i.test(url) && !url.startsWith("file:")) { composer.insertAtCursor(`${url} `); continue; }
            // Files does not percent-encode its paths: a literal % in a name throws
            const raw = url.replace(/^file:\/\//, "");
            let path = raw;
            try { path = decodeURIComponent(raw); } catch (e) {}
            composer.attach(path);
        }
        input.forceActiveFocus();
    }
    DropArea {
        id: drop
        anchors.fill: parent
        enabled: !composer.locked
        onDropped: d => composer.dropped(d)
    }

    Item {
        id: box
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: 16 }
        // Arena recessed Stratum composer: grows smoothly with attachments and multi-line text
        height: Math.max(88, trayArea.height + Math.min(flick.contentHeight, 180) + 28 + (composer.locked ? 4 : chips.height + 10))

        // Borderless luminous Stratum composer well (Tacit 1.3.1 — zero 1px outline).
        Rectangle {
            anchors.fill: parent
            radius: 14
            color: composer.dragging
                ? Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.16)
                : input.activeFocus
                    ? S.DS.washSubtle
                    : boxHover.hovered
                        ? S.DS.washHover
                        : S.DS.washTray
            border.width: 0
            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
        }
        S.TFocusRing { shown: input.activeFocus && S.DS.keyboardNavActive; corner: 14 }
        HoverHandler { id: boxHover }

        // attached files, each with a remove button; the tray eases open and shut
        Item {
            id: trayArea
            anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: composer.attachments.length ? 6 : 0 }
            height: composer.attachments.length ? 64 : 0
            clip: true
            Behavior on height {
                NumberAnimation {
                    duration: Appearance.animation.elementResize.duration
                    easing.type: Appearance.animation.elementResize.type
                    easing.bezierCurve: Appearance.animation.elementResize.bezierCurve
                }
            }
        }
        // more than fit scroll sideways, inside the box: the row ran on past its edge, the later chips' remove out of reach
        Flickable {
            visible: trayArea.height > 0.5
            opacity: Math.min(1, trayArea.height / 48)
            anchors { left: parent.left; right: parent.right; top: trayArea.top; leftMargin: 12; rightMargin: 12; topMargin: 4 }
            height: 56
            contentWidth: tray.width
            contentHeight: 56
            flickableDirection: Flickable.HorizontalFlick
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            Row {
                id: tray
                spacing: Appearance.spacing.small
                height: 56
                Repeater {
                    model: composer.attachments
                    delegate: Rectangle {
                        id: att
                        required property string modelData
                        required property int index
                        readonly property bool picture: composer.isImage(att.modelData)
                        width: att.picture ? 56 : Math.min(220, fileRow.implicitWidth + 40)
                        height: 56
                        radius: S.DS.rThumb
                        clip: true
                        color: S.DS.washWell
                        Image { visible: att.picture; anchors.fill: parent; source: att.picture ? FileUtils.fileUrl(att.modelData) : ""; fillMode: Image.PreserveAspectCrop; sourceSize.height: 112; asynchronous: true }
                        // any other file: what kind, and its name
                        Row {
                            id: fileRow
                            visible: !att.picture
                            anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                            spacing: 8
                            S.TGlyph {
                                anchors.verticalCenter: parent.verticalCenter
                                text: /\.pdf$/i.test(att.modelData) ? "picture_as_pdf" : "description"
                                size: 20
                                ink: "sec"
                            }
                            S.TText {
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.min(implicitWidth, 150)
                                text: att.modelData.split("/").pop()
                                elide: Text.ElideMiddle
                                role: "meta"
                                size: 13
                                ink: "main"
                            }
                        }
                        Rectangle {
                            anchors { right: parent.right; top: parent.top; margins: 4 }
                            width: 18; height: 18; radius: 9
                            color: Qt.rgba(0, 0, 0, 0.45)
                            S.TGlyph { anchors.centerIn: parent; text: "close"; size: 12; ink: "main" }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: composer.attachments = composer.attachments.filter((_, j) => j !== index) }
                        }
                    }
                }
            }
        }

        Flickable {
            id: flick
            anchors { left: parent.left; right: parent.right; top: trayArea.bottom; leftMargin: 16; rightMargin: 16; topMargin: composer.attachments.length ? 6 : 12 }
            height: Math.min(contentHeight, 180)
            contentHeight: input.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            TextArea.flickable: TextArea {
                // as StyledText: letters as designed, nothing snapped (fontconfig's full hinting widened Tacit Sans)
                font.hintingPreference: Font.PreferNoHinting
                id: input
                enabled: !composer.locked
                wrapMode: TextEdit.Wrap
                font.family: S.DS.fontMain
                font.pixelSize: Math.max(13, Math.round(14 * S.DS.fontScale))
                font.variableAxes: ({ "wght": 450 })
                color: S.DS.inkMain
                selectionColor: Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.28)
                selectedTextColor: S.DS.inkMain
                placeholderText: composer.aside ? "Ask a side question without interrupting…"
                    : composer.locked ? "Open in another window. Follow along here, or close it there to reply here."
                    : composer.needsStep ? (composer.fresh ? "Write what you'd like to do…" : `${composer.stepLine} · press Enter to set up`)
                    : composer.asking && composer.askKind === "question" ? "Or type your own answer…"
                    : composer.asking && composer.askKind === "permission" ? `Or tell ${composer.agentLabel} what to do instead…`
                    : composer.working ? (composer.canSteer ? `Message ${composer.agentLabel} to redirect…` : `Queue a message for ${composer.agentLabel}…`)
                    : "Ask anything… (@ files, / actions)"
                placeholderTextColor: S.DS.inkMeta
                padding: 0
                background: null
                onTextChanged: composer.refreshSuggest()
                // a click into the text closes a chip's menu
                onActiveFocusChanged: if (input.activeFocus && composer.menu !== "") composer.menu = ""
                onCursorPositionChanged: if (composer.suggest.items.length) composer.refreshSuggest()
                onPressed: composer.touched = true
                Keys.onPressed: e => {
                    if (composer.arms(e)) composer.touched = true;
                    const open = composer.suggest.items.length > 0;
                    if (open && (e.key === Qt.Key_Down || e.key === Qt.Key_Up)) {
                        composer.pick = (composer.pick + (e.key === Qt.Key_Down ? 1 : -1) + composer.suggest.items.length) % composer.suggest.items.length;
                        e.accepted = true;
                    } else if (open && (e.key === Qt.Key_Tab || ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && !(e.modifiers & Qt.ShiftModifier)))) {
                        composer.accept(composer.pick);
                        e.accepted = true;
                    } else if (open && e.key === Qt.Key_Escape) {
                        composer.suggest = { kind: "", items: [], start: 0 };
                        e.accepted = true;
                    } else if (composer.cardKey(e)) {
                        e.accepted = true;
                    } else if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && !(e.modifiers & Qt.ShiftModifier)) {
                        composer.submit();
                        e.accepted = true;
                    } else if (e.key === Qt.Key_V && (e.modifiers === Qt.ControlModifier || e.modifiers === (Qt.ControlModifier | Qt.ShiftModifier))) {
                        // Fast path: if text is on the clipboard, paste directly without forking wl-paste
                        if ((Quickshell.clipboardText ?? "").length > 0) input.paste();
                        else pasteImage.trigger(false);
                        e.accepted = true;
                    } else if (e.key === Qt.Key_Escape && composer.aside) {
                        composer.aside = false;
                        e.accepted = true;
                    } else if (e.key === Qt.Key_Escape && composer.working) {
                        composer.stop();
                        e.accepted = true;
                    }
                }
            }
        }

        RowLayout {
            id: chips
            visible: !composer.locked
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 10; rightMargin: 10; bottomMargin: 8 }
            height: 30
            spacing: 4
            // the row's width with every label and the meter in full (a chip's `natural` does not follow the layout):
            // narrower, the meter says its percentage alone; narrower still, the model chip its model alone
            readonly property real naturalWidth: {
                let w = 0, n = 0;
                for (const c of chips.children) {
                    if (!c.visible) continue;
                    // Skip zero-width flexible spacers so they don't add phantom spacing when measuring fit
                    if (c.Layout && c.Layout.fillWidth && c.natural === undefined && c.implicitWidth <= 0 && c.Layout.preferredWidth <= 0)
                        continue;
                    n++;
                    w += c === meterRow ? (meterShort.advanceWidth + 38) : (c.natural ?? (c.Layout.preferredWidth > 0 ? c.Layout.preferredWidth : c.implicitWidth));
                }
                return w + chips.spacing * Math.max(0, n - 1);
            }
            // past full: copyChip ("On a copy") collapses to icon first, then agent/aside compact,
            // then runChip drops effort, then aside/attach go icon-only (mode stays labeled)
            readonly property real over: chips.naturalWidth - chips.width
            readonly property real copySave: copyChip.visible ? Math.max(0, copyChip.natural - copyChip.bareWidth) : 0
            readonly property real agentSave: agentChip.visible ? Math.max(0, agentChip.natural - agentChip.compactWidth) : 0
            readonly property real asideCompactSave: asideChip.visible ? Math.max(0, asideChip.natural - asideChip.compactWidth) : 0
            readonly property real asideBareSave: asideChip.visible ? Math.max(0, asideChip.compactWidth - asideChip.bareWidth) : 0
            readonly property real runSave: runChip.visible ? Math.max(0, runChip.natural - runChip.compactWidth) : 0
            readonly property int tight: chips.over <= 0 ? 0
                : chips.over <= chips.copySave ? 1
                : chips.over <= chips.copySave + chips.agentSave + chips.asideCompactSave ? 2
                : chips.over <= chips.copySave + chips.agentSave + chips.asideCompactSave + chips.runSave ? 3
                : chips.over <= chips.copySave + chips.agentSave + chips.asideCompactSave + chips.runSave + chips.asideBareSave ? 4 : 5
            TextMetrics { id: meterFull; font: meterLabel.font; text: composer.meter }
            TextMetrics { id: meterShort; font: meterLabel.font; text: composer.meterPct > 0 ? `${composer.meterPct}%` : composer.meter }

            Chip {
                id: folderChip
                visible: composer.fresh
                shrink: true
                bare: chips.width < 410
                glyph: "folder"
                label: composer.placeWord(composer.folder)
                tip: "The folder it works in"
                on: composer.menu === "folder"
                onClicked: composer.toggleMenu("folder")
            }
            // a new session in a git folder can work on a copy: nothing in the folder changes until you keep it
            Chip {
                id: copyChip
                visible: composer.fresh && composer.canCopy && composer.folder.length > 0 && (composer.agent === "claude" || composer.agent === "antigravity")
                bare: chips.tight >= 1 || chips.width < 640
                glyph: "content_copy"
                label: "Copy"
                tip: composer.onCopy ? "Working on a copy — nothing in your folder changes until you keep it" : "Work on a copy so nothing changes until you keep it"
                on: composer.onCopy
                onClicked: composer.onCopy = !composer.onCopy
            }
            Chip {
                id: agentChip
                visible: composer.fresh
                shrink: true
                drop: true
                compact: H.shortName(composer.agent)
                useCompact: chips.tight >= 2
                bare: chips.width < 440
                glyph: H.glyph(composer.agent)
                dot: false
                label: composer.hasAccounts ? composer.agentLabel + (composer.agentAccounts.length > 1 ? ` · ${composer.accounts.account(composer.acctId)?.label ?? ""}` : "")
                    : composer.agentBlock(composer.agent) ? `${composer.agentLabel} · ${composer.agentBlock(composer.agent)}` : composer.agentLabel
                tip: composer.needsStep ? `${composer.agentLabel} needs setup before it can run` : "Agent and account"
                on: composer.menu === "agent"
                onClicked: composer.toggleMenu("agent")
            }
            Chip {
                id: runChip
                visible: composer.hasCatalog || composer.agent === "claude"   // with no lists, Claude's four names
                drop: true
                glyph: composer.fresh ? "tune" : H.glyph(composer.agent)
                label: composer.runEffort ? `${composer.runLabel} · ${composer.runEffort.replace(new RegExp(` ${composer.effortNoun}$`), "")}` : composer.runLabel
                tip: `Model and ${composer.effortNoun} (Alt+P)`
                shrink: true
                compact: composer.runLabel
                useCompact: chips.tight >= 3
                bare: chips.width < 390
                on: composer.menu === "run"
                onClicked: composer.toggleMenu("run")
            }
            Chip {
                id: modeChip
                shrink: true
                bare: chips.width < 470
                drop: true
                accent: composer.mode === "plan"
                glyph: composer.agent === "codex" ? "security"
                     : composer.agent === "opencode" ? (composer.mode === "plan" ? "architecture" : "construction")
                     : composer.agent === "pi" ? "tune"
                     : (composer.modes.find(m => m.id === composer.mode) ?? composer.modes[0]).glyph
                label: composer.modeLabelOf(composer.mode)
                tip: `${modeChip.label}: ${composer.modeAboutOf(composer.mode)}`
                on: composer.menu === "mode"
                onClicked: composer.toggleMenu("mode")
            }
            Chip {
                id: attachChip
                bare: true
                glyph: "attach_file"
                label: ""
                tip: "Attach files or pictures"
                on: composer.suggest.kind === "attach"
                // your Files window, in pick mode; the pick comes back through claude.qml's `picked`
                onClicked: { clipCheck.running = true; composer.suggest.kind === "attach" ? composer.suggest = { kind: "", items: [], start: 0 } : composer.openAttach(); }
            }
            Chip {
                id: asideChip
                visible: composer.canAside
                bare: chips.tight >= 4 || chips.width < 520
                glyph: "chat"
                label: "Aside"
                compact: "Aside"
                useCompact: chips.tight >= 2
                tip: "Ask a side question without interrupting"
                on: composer.aside
                onClicked: { composer.aside = !composer.aside; input.forceActiveFocus(); }
            }
            Chip {
                visible: composer.canDictate && !composer.locked
                glyph: "mic"
                label: ""
                tip: "Dictate"
                onClicked: composer.dictate()
            }
            Item { Layout.fillWidth: true }
            S.TText {
                id: limitLabel
                readonly property string said: composer.billedToKey ? "Direct key" : Limits.short(composer.limitsNow)
                visible: said.length > 0 && !composer.showStep && chips.width >= 480
                Layout.alignment: Qt.AlignVCenter
                text: said
                role: "meta"
                size: 13
                tabular: true
                ink: Limits.limited(composer.limitsNow) || (Limits.worst(composer.limitsNow)?.used ?? 0) >= 0.8 ? "accent" : "sec"
                MouseArea { id: limitArea; anchors { fill: parent; margins: -4 } hoverEnabled: true }
                StyledToolTip { text: composer.billedToKey ? "Using your own key — plan limits don't apply" : Limits.line(composer.limitsNow); extraVisibleCondition: limitArea.containsMouse }
            }
            Row {
                id: meterRow
                visible: composer.meter.length > 0 && !composer.showStep
                Layout.alignment: Qt.AlignVCenter
                spacing: 6
                // Monochrome session memory gauge alongside percentage
                Rectangle {
                    visible: composer.meterPct > 0 && chips.width >= 480
                    anchors.verticalCenter: parent.verticalCenter
                    width: 28; height: 4; radius: 2
                    color: S.DS.washActive
                    Rectangle {
                        width: Math.max(5, parent.width * Math.min(100, composer.meterPct) / 100)
                        height: parent.height; radius: 2
                        color: composer.meterPct >= 80 ? S.DS.accent : S.DS.inkSec
                    }
                }
                S.TText {
                    id: meterLabel
                    anchors.verticalCenter: parent.verticalCenter
                    text: composer.meterPct > 0 ? `${composer.meterPct}%` : composer.meter
                    role: "meta"
                    size: 13
                    tabular: true
                    ink: composer.meterPct >= 80 ? "accent" : "meta"
                    MouseArea { id: meterArea; anchors { fill: parent; margins: -4 } hoverEnabled: true }
                    StyledToolTip {
                        text: composer.meterPct >= 80
                            ? "Conversation memory is nearly full — older turns will be summarized soon, or start a new session."
                            : (composer.meterPct > 0 ? `${composer.meterPct}% of conversation memory used` : composer.meter)
                        extraVisibleCondition: meterArea.containsMouse
                    }
                }
            }
            Item {
                id: sendBtn
                Layout.preferredWidth: 30
                Layout.preferredHeight: 30
                readonly property bool ready: !composer.showStep && ((composer.working && !composer.asking) || input.text.trim().length > 0 || composer.attachments.length > 0)
                readonly property bool isStop: composer.working && !composer.asking && input.text.trim().length === 0 && composer.attachments.length === 0
                activeFocusOnTab: sendBtn.ready || sendBtn.activeFocus
                Accessible.role: Accessible.Button
                Accessible.name: sendBtn.isStop ? "Stop" : "Send"
                scale: (sendArea.pressed && sendBtn.ready) ? 0.97 : 1.0
                Behavior on scale {
                    NumberAnimation {
                        duration: sendArea.pressed ? 0 : S.DS.dur(S.DS.msPress)
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: S.DS.easeArrive
                    }
                }
                Keys.onPressed: event => {
                    if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) && sendBtn.ready) {
                        sendBtn.isStop ? composer.stop() : composer.submit();
                        event.accepted = true;
                    }
                }
                S.TFocusRing {
                    shown: sendBtn.activeFocus && S.DS.keyboardNavActive
                    corner: 15
                }
                Rectangle {
                    anchors.fill: parent
                    radius: 15
                    color: sendBtn.ready
                        ? (sendArea.pressed ? Qt.darker(S.DS.accent, 1.08) : sendArea.containsMouse ? Qt.lighter(S.DS.accent, 1.06) : S.DS.accent)
                        : (sendArea.containsMouse ? S.DS.washHover : S.DS.washSubtle)
                    Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                }
                S.TGlyph {
                    anchors.centerIn: parent
                    text: sendBtn.isStop ? "stop" : "arrow_upward"
                    filled: sendBtn.isStop
                    size: 16
                    ink: sendBtn.ready ? "onAccent" : "sec"
                }
                StyledToolTip {
                    text: composer.showStep ? "Sign in first" : sendBtn.isStop ? "Stop (Esc)" : "Send (Enter) · new line Shift+Enter"
                    extraVisibleCondition: sendArea.containsMouse
                }
                MouseArea {
                    id: sendArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onPressed: S.DS.markPointer()
                    onClicked: sendBtn.isStop ? composer.stop() : composer.submit()
                }
            }
        }
    }

    // ── the menu above the box ──────────────────────────────────────────────
    // At the chip that opened it (the text's start for `@` and `/`), over the conversation's foot.
    BoxShape {
        id: slab
        open: composer.menuOpen
        instant: composer.menuShown !== "" ? composer.menuOpenedByKeyboard : composer.shownKind !== "attach"
        ground: composer.ground
        onShownChanged: if (slab.shown === 0 && composer.menu === "") composer.menuShown = ""
        readonly property Item from: composer.menuShown !== ""
            ? ({ agent: agentChip, run: runChip, mode: modeChip, folder: folderChip })[composer.menuShown] ?? null
            : composer.shownKind === "attach" ? attachChip : null
        readonly property real want: composer.menuShown !== "" ? (menuContent.item?.implicitWidth ?? 0) : suggestList.want
        width: Math.max(220, Math.min(slab.want + 2 * slab.pad, 460, composer.width))
        height: (composer.menuShown !== "" ? menuContent.height : suggestList.height) + 2 * slab.pad
        // on the box's edge when its chip is the first (text from the box no longer peeks beside it),
        // else just before its chip
        readonly property real chipLeft: slab.from ? box.x + chips.x + slab.from.x : box.x
        x: Math.max(0, Math.min(composer.width - slab.width, slab.chipLeft - box.x < 24 ? box.x : slab.chipLeft - 8))
        y: box.y - 8 - slab.height
        readonly property real triggerCenterX: slab.from ? (box.x + chips.x + slab.from.x + slab.from.width * 0.5) : (box.x + 14)
        readonly property real triggerRel: slab.width > 0 ? (slab.triggerCenterX - slab.x) / slab.width : 0
        originEdge: slab.triggerRel < 0.33 ? Item.BottomLeft : (slab.triggerRel > 0.67 ? Item.BottomRight : Item.Bottom)
        Behavior on width { enabled: slab.settled; NumberAnimation { duration: slab.instant ? 0 : S.DS.dur(160); easing.type: Easing.BezierSpline; easing.bezierCurve: S.DS.easeArrive } }
        Behavior on height { enabled: slab.settled; NumberAnimation { duration: slab.instant ? 0 : S.DS.dur(160); easing.type: Easing.BezierSpline; easing.bezierCurve: S.DS.easeArrive } }
        Behavior on x { enabled: slab.settled; NumberAnimation { duration: slab.instant ? 0 : S.DS.dur(160); easing.type: Easing.BezierSpline; easing.bezierCurve: S.DS.easeArrive } }

        DropArea {
            id: slabDrop
            anchors.fill: parent
            enabled: !composer.locked
            onDropped: d => composer.dropped(d)
        }
        Loader {
            id: menuContent
            x: slab.pad
            y: slab.pad
            width: slab.width - 2 * slab.pad
            clip: true
            active: composer.menuShown !== ""
            sourceComponent: ({ agent: composer.hasAccounts ? agentMenu : oldAgentMenu, run: runMenu, mode: modeMenu, folder: folderMenu })[composer.menuShown] ?? null
        }
        // the paperclip's picks, `@` and `/`: the keyboard stays in the text
        ListView {
            id: suggestList
            visible: composer.menuShown === ""
            x: slab.pad
            y: slab.pad
            width: slab.width - 2 * slab.pad
            height: Math.min(composer.shown.length, 9) * 34
            clip: true
            interactive: composer.shown.length > 9
            boundsBehavior: Flickable.StopAtBounds
            model: composer.menuShown === "" ? composer.shown : []
            GlideWheel { view: suggestList; gain: 1.6; gainPerSpeed: 3; gainMax: 6 }
            readonly property int _pxBig: Math.max(13, Math.round(14 * S.DS.fontScale))
            readonly property int _pxSmall: Math.max(13, Math.round(13 * S.DS.fontScale))
            FontMetrics { id: big; font.family: S.DS.fontMain; font.pixelSize: suggestList._pxBig; font.letterSpacing: S.DS.darkOpticalTracking(suggestList._pxBig); font.variableAxes: ({ "wght": 540 }) }
            FontMetrics { id: small; font.family: S.DS.fontMain; font.pixelSize: suggestList._pxSmall; font.letterSpacing: S.DS.darkOpticalTracking(suggestList._pxSmall) }
            readonly property real want: {
                let w = 0;
                for (const r of composer.shown.slice(0, 40))
                    w = Math.max(w, 20 + big.advanceWidth(r.label ?? "") + (r.after ? 10 + small.advanceWidth(r.after) : 0));
                return Math.ceil(w);
            }
            delegate: BoxShape.Line {
                required property var modelData
                required property int index
                width: ListView.view ? ListView.view.width : 0
                label: modelData.label ?? ""
                after: modelData.after ?? ""
                middle: modelData.middle ?? false
                picked: index === composer.pick
                onEntered: composer.pick = index
                onClicked: composer.accept(index)
            }
        }
    }
    onPickChanged: if (composer.pick >= 0) suggestList.positionViewAtIndex(composer.pick, ListView.Contain)

    Component {
        id: agentMenu
        AgentChooser {
            limits: composer.limits
            model: composer.accounts
            current: ({ agent: composer.agent, account: composer.account })
            keepFolder: composer.keepFolder
            setup: composer.menuSetup
            fixed: !composer.fresh
            maxHeight: composer.menuMaxHeight
            // a ready account closes the menu; one with a step keeps it open on the step
            onChosen: (agent, account, keep) => {
                composer.agentPicked(agent, account, keep);
                if (composer.accounts.stepOf(agent, account) === "ready") composer.closeMenu();
            }
            onClosed: composer.closeMenu()
            onSettingsRequested: anchor => composer.settingsRequested(anchor)
        }
    }
    Component {
        id: runMenu
        ModelChooser {
            model: composer.accounts
            catalogs: composer.hasCatalog
            agent: composer.agent
            account: composer.account
            cwd: composer.folder
            current: composer.model
            effort: composer.effort || composer.reportedEffort
            wish: composer.effortWish
            autoOk: composer.reportedEffort === ""
            canStep: composer.needsStep
            recent: composer.recent
            keepFolder: composer.keepFolder
            maxHeight: composer.menuMaxHeight
            onChosen: (model, effort, keep) => {
                if (effort) composer.effortWish = effort;
                composer.closeMenu();
                composer.modelPicked(model, effort, keep);
            }
            onEffortPicked: level => {
                composer.effortWish = level;
                composer.effortPicked(level, false);
            }
            onStepRequested: composer.openMenu("agent")
            onClosed: composer.closeMenu()
            onAllDefaults: {
                composer.closeMenu();
                composer.prefsRequested();
            }
        }
    }
    Component {
        id: modeMenu
        ListMenu {
            rows: {
                const base = composer.modesAllowed ? composer.modes.filter(m => composer.modesAllowed.includes(m.id)) : composer.modes.filter(m => m.id !== "bypassPermissions");
                // Pi and OpenCode treat auto and acceptEdits identically (both edit freely and ask before actions): show one row
                const deduped = (composer.agent === "pi" || composer.agent === "opencode") && base.some(m => m.id === "auto") && base.some(m => m.id === "acceptEdits")
                    ? base.filter(m => m.id !== (composer.mode === "acceptEdits" ? "auto" : "acceptEdits"))
                    : base;
                return deduped.map(m => ({ label: composer.modeLabelOf(m.id), after: composer.modeAboutOf(m.id), on: m.id === composer.mode, value: m.id }));
            }
            keepLabel: composer.hasAccounts && composer.keepFolder.startsWith("/") ? (composer.keepFolder === Quickshell.env("HOME") ? "Home" : composer.keepFolder.split("/").pop()) : ""
            kept: composer.hasAccounts && composer.accounts.defaults?.folders?.[composer.keepFolder]?.mode === composer.mode
            onUsed: (value, keep) => {
                composer.closeMenu();
                composer.modePicked(value, keep);
            }
            onClosed: composer.closeMenu()
        }
    }
    Component {
        id: folderMenu
        ListMenu {
            rows: composer.folders.map(f => ({ label: f.name, after: f.path === Quickshell.env("HOME") || f.path.startsWith(Quickshell.env("HOME") + "/") ? "~" + f.path.substring(Quickshell.env("HOME").length) : f.path, middle: true, on: f.path === composer.folder, value: f.path }))
                .concat([{ label: "Browse folder…", after: "Pinax", value: "__browse__" }])
            onUsed: value => {
                composer.closeMenu();
                if (value === "__browse__") composer.browseFolderRequested();
                else composer.folderPicked(value);
            }
            onClosed: composer.closeMenu()
        }
    }
    // a host that keeps no accounts: the agents its hello names, the ones that cannot start with why
    Component {
        id: oldAgentMenu
        ListMenu {
            rows: ["claude", "codex", "antigravity", "pi", "opencode"].map(t => {
                const why = composer.agentBlock(t);
                return { label: t === "claude" ? "Claude Code" : composer.agentLabels[t], why: why, after: why ? "" : composer.agents[t]?.version ?? "",
                         on: t === composer.agent, value: t };
            })
            onUsed: value => {
                composer.closeMenu();
                composer.agentPicked(value, "", false);
            }
            onClosed: composer.closeMenu()
        }
    }

    // The mode, folder and old-host agent menus: lines to choose from, and the keep line when
    // `keepLabel` names the folder. Keys: ↑↓, Enter, Ctrl+Enter (keep for the folder), Esc.
    component ListMenu: FocusScope {
        id: lm
        property var rows: []          // [{ label, after?, middle?, on?, why?, value }]
        property string keepLabel: ""
        property bool kept: false
        property int pick: 0
        signal used(string value, bool keep)
        signal closed()
        readonly property int count: lm.rows.length + (lm.keepLabel ? 1 : 0)
        function reset() { lm.pick = Math.max(0, lm.rows.findIndex(r => r.on)); }
        function usable(i) { return i < lm.rows.length ? !lm.rows[i].why : !lm.kept; }
        function step(d) {
            for (let i = lm.pick + d; i >= 0 && i < lm.count; i += d)
                if (lm.usable(i)) { lm.pick = i; return; }
        }
        function use(i, keep) {
            if (!lm.usable(i)) return;
            if (i < lm.rows.length) lm.used(lm.rows[i].value, keep);
            else lm.used((lm.rows.find(r => r.on) ?? lm.rows[0]).value, true);
        }
        readonly property int _pxRow: Math.max(13, Math.round(14 * S.DS.fontScale))
        readonly property int _pxMeta: Math.max(13, Math.round(13 * S.DS.fontScale))
        FontMetrics { id: lmBig; font.family: S.DS.fontMain; font.pixelSize: lm._pxRow; font.letterSpacing: S.DS.darkOpticalTracking(lm._pxRow); font.variableAxes: ({ "wght": 540 }) }
        FontMetrics { id: lmSmall; font.family: S.DS.fontMain; font.pixelSize: lm._pxMeta; font.letterSpacing: S.DS.darkOpticalTracking(lm._pxMeta) }
        FontMetrics { id: lmNum; font.family: S.DS.fontMain; font.pixelSize: lm._pxMeta; font.letterSpacing: S.DS.darkOpticalTracking(lm._pxMeta); font.features: ({ "tnum": 1 }) }
        implicitWidth: {
            let w = lm.keepLabel ? 20 + lmBig.advanceWidth(`Use by default in ${lm.keepLabel}`) + 12 + lmNum.advanceWidth("Ctrl+↵") + 20 : 0;
            for (const r of lm.rows)
                w = Math.max(w, 20 + lmBig.advanceWidth(r.label) + (r.after ? 10 + lmSmall.advanceWidth(r.after) : 0) + (r.on ? 24 : 0),
                             r.why ? 20 + Math.min(lmSmall.advanceWidth(r.why), 300) : 0);
            return Math.ceil(w);
        }
        implicitHeight: lmCol.implicitHeight
        Keys.onPressed: e => {
            e.accepted = true;
            if (e.key === Qt.Key_Escape) lm.closed();
            else if (e.key === Qt.Key_Down || e.key === Qt.Key_Tab) lm.step(1);
            else if (e.key === Qt.Key_Up || e.key === Qt.Key_Backtab) lm.step(-1);
            else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) lm.use(lm.pick, (e.modifiers & Qt.ControlModifier) !== 0);
            else e.accepted = false;
        }
        Column {
            id: lmCol
            width: parent.width
            Repeater {
                id: lmRows
                model: lm.rows
                delegate: BoxShape.Line {
                    required property var modelData
                    required property int index
                    width: lmCol.width
                    label: modelData.label
                    after: modelData.after ?? ""
                    middle: modelData.middle ?? false
                    why: modelData.why ?? ""
                    on: modelData.on ?? false
                    picked: lm.pick === index
                    onEntered: lm.pick = index
                    onClicked: lm.use(index, false)
                }
            }
            Item {
                visible: lmKeep.visible
                width: parent.width
                height: 6
            }
            BoxShape.Line {
                id: lmKeep
                visible: lm.keepLabel !== ""
                width: parent.width
                label: lm.kept ? `Default in ${lm.keepLabel}` : `Use by default in ${lm.keepLabel}`
                detail: lm.kept ? "" : "Ctrl+↵"
                still: lm.kept
                ink: lm.kept ? S.DS.inkMeta : S.DS.inkSec
                picked: lm.pick === lm.rows.length
                onEntered: lm.pick = lm.rows.length
                onClicked: lm.use(lm.rows.length, true)
            }
        }
    }

    // A small borderless Stratum pill: glyph, label, and optional dropdown chevron.
    component Chip: Rectangle {
        id: chip
        property string glyph: ""
        property string label: ""
        property bool on: false
        property bool accent: false        // plan mode gets a restrained tonal wash
        property bool drop: false          // shows a quiet expand_more chevron to signal clickable menu
        property bool dot: false           // the chosen account needs a step
        property string tip: ""
        property bool shrink: false        // gives way when the row is full: the label elides
        property string compact: ""
        property bool useCompact: false
        property bool bare: false          // the row is full: the glyph alone, its words in the tooltip
        readonly property string shown: chip.bare && chip.glyph.length ? "" : chip.useCompact && chip.compact.length ? chip.compact : chip.label
        signal clicked()
        readonly property real chrome: 16 + (chip.glyph ? chipGlyph.implicitWidth : 0) + (chip.dot ? 6 : 0) + (chip.drop && chip.label.length > 0 ? 15 : 0)
            + 4 * Math.max(0, (chip.glyph ? 1 : 0) + (chip.dot ? 1 : 0) + (chip.label ? 1 : 0) - 1)
        readonly property real natural: Math.ceil(chip.chrome + (chip.label ? Math.min(fullLabel.advanceWidth, 240) : 0))
        readonly property real bareWidth: Math.ceil(16 + (chip.glyph ? chipGlyph.implicitWidth : 0) + (chip.dot ? 6 : 0))
        readonly property real chromeCompact: 16 + (chip.glyph ? chipGlyph.implicitWidth : 0) + (chip.dot ? 6 : 0) + (chip.drop && chip.compact.length > 0 ? 15 : 0)
            + 4 * Math.max(0, (chip.glyph ? 1 : 0) + (chip.dot ? 1 : 0) + (chip.compact ? 1 : 0) - 1)
        readonly property real compactWidth: chip.compact.length > 0
            ? Math.ceil(chip.chromeCompact + Math.min(compactLabel.advanceWidth, 240))
            : chip.natural
        readonly property real chromeShown: 16 + (chip.glyph ? chipGlyph.implicitWidth : 0) + (chip.dot ? 6 : 0) + (chip.drop && chip.shown.length > 0 ? 15 : 0)
            + 4 * Math.max(0, (chip.glyph ? 1 : 0) + (chip.dot ? 1 : 0) + (chip.shown ? 1 : 0) - 1)
        readonly property real full: Math.ceil(chip.chromeShown + (chip.shown ? Math.min(shownLabel.advanceWidth, 240) : 0))
        TextMetrics { id: fullLabel; font: chipLabel.font; text: chip.label }
        TextMetrics { id: compactLabel; font: chipLabel.font; text: chip.compact }
        TextMetrics { id: shownLabel; font: chipLabel.font; text: chip.shown }
        Layout.preferredHeight: 30
        Layout.preferredWidth: chip.full
        Layout.fillWidth: chip.shrink
        Layout.maximumWidth: chip.full
        Layout.minimumWidth: chip.shrink ? Math.min(chip.full, chip.chromeShown + 48) : chip.full
        radius: S.DS.rControl
        activeFocusOnTab: visible || activeFocus
        Accessible.role: Accessible.Button
        Accessible.name: chip.label.length > 0 ? chip.label : chip.tip
        scale: chipArea.pressed ? 0.97 : 1.0
        Behavior on scale {
            NumberAnimation {
                duration: chipArea.pressed ? 0 : S.DS.dur(S.DS.msPress)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: S.DS.easeArrive
            }
        }
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                chip.clicked();
                event.accepted = true;
            }
        }
        color: chip.accent
             ? (chipArea.pressed ? S.DS.washActive : chipArea.containsMouse ? S.DS.washHover : S.DS.washSubtle)
             : (chipArea.pressed ? S.DS.washActive : chip.on ? S.DS.washActive : chipArea.containsMouse ? S.DS.washHover : "transparent")
        Behavior on color { enabled: !chipArea.pressed; ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
        S.TFocusRing {
            shown: chip.activeFocus && S.DS.keyboardNavActive
            corner: S.DS.rControl
        }
        Row {
            id: chipRow
            anchors.centerIn: parent
            spacing: 4
            S.TGlyph {
                id: chipGlyph
                visible: chip.glyph.length > 0
                text: chip.glyph
                size: 15
                ink: chip.accent ? "accent" : chip.on || chipArea.containsMouse ? "main" : "sec"
                anchors.verticalCenter: parent.verticalCenter
            }
            Rectangle { visible: chip.dot; width: 6; height: 6; radius: 3; color: S.DS.accent; anchors.verticalCenter: parent.verticalCenter }
            S.TText {
                id: chipLabel
                visible: chip.shown.length > 0
                width: Math.max(0, Math.min(implicitWidth, 240, chip.width - chip.chromeShown))
                elide: chip.width < chip.full - 1 ? Text.ElideRight : Text.ElideMiddle
                text: chip.shown
                role: "meta"
                size: 13
                wght: chip.accent ? 540 : 450
                ink: chip.accent ? "accent" : chip.on || chipArea.containsMouse ? "main" : "sec"
                anchors.verticalCenter: parent.verticalCenter
            }
            S.TGlyph {
                visible: chip.drop && chip.shown.length > 0
                text: "expand_more"
                size: 14
                ink: chip.accent ? "accent" : chipArea.containsMouse ? "sec" : "faint"
                anchors.verticalCenter: parent.verticalCenter
            }
        }
        MouseArea {
            id: chipArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onPressed: S.DS.markPointer()
            onClicked: { S.DS.markPointer(); chip.clicked(); }
        }
        Loader {
            anchors.fill: parent
            // not while its menu is open: the tip would sit on the menu
            active: chip.tip !== "" && chipArea.containsMouse && !chip.on
            sourceComponent: StyledToolTip { text: chip.tip; extraVisibleCondition: false; alternativeVisibleCondition: true }
        }
    }
}
