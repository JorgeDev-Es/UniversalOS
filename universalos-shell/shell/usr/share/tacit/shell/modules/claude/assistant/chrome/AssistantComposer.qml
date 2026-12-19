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
import "../.." as ClaudeRoot
import "../../Harness.js" as H
import "../../Limits.js" as Limits

// Unified backgroundless Stratum Composer shared in visual grammar and live catalog wiring
// with Projects' Composer: transparent hairline frame, native placeholder, BoxShape + AgentChooser
// + ModelChooser (100% live AccountsModel catalogs & real per-model efforts), permission mode menu,
// @ mention / Attach popover, rate limits, dictation, and morphing Send / Stop action.
Item {
    id: composer

    property var store: null
    property var dictationService: null
    property string placeholder: ""
    property bool draggingFiles: false
    property var attachedFiles: []
    property string openPopover: ""
    property string _shownPopover: ""
    property bool popoverOpenedByKeyboard: false
    property string localHint: ""
    property bool hasActiveCard: false
    property bool hasActiveQuestionCard: false
    property Item activeQuestionCard: null
    property string effortWish: ""

    property var _sentHistory: []
    property int _historyIdx: -1
    property string _historySavedDraft: ""
    property bool _applyingHistory: false
    property bool _canDictateFlow: false
    property bool _flowVoiceActive: false
    property bool _pasteHandledImage: false
    property var _dirFiles: []
    property string _dirFilesLoadedFor: ""
    property string _mentionQuery: ""
    property int _mentionTokenStart: -1
    property int _mentionTokenEnd: -1
    property int _mentionSelectedIdx: 0

    readonly property bool hasDraft: inputArea.text.trim().length > 0 || attachedFiles.length > 0
    readonly property var _accountsModel: (store && store.accountsModel) ? store.accountsModel : null
    readonly property var _hostBridge: (store && store.hostBridge) ? store.hostBridge : null
    readonly property bool hasAccounts: Boolean(_accountsModel && _accountsModel.available)
    readonly property bool hasCatalog: Boolean(_hostBridge && Array.isArray(_hostBridge.features) && _hostBridge.features.includes("catalog")) || hasAccounts

    readonly property string activeAgentId: {
        if (store && store.resolvedActiveAgent && store.resolvedActiveAgent.length > 0)
            return String(store.resolvedActiveAgent);
        if (store && store.activeAgent && store.activeAgent.length > 0)
            return String(store.activeAgent);
        if (hasAccounts && Array.isArray(_accountsModel.walledReadyAgents) && _accountsModel.walledReadyAgents.length > 0)
            return String(_accountsModel.walledReadyAgents[0]);
        if (hasAccounts && Array.isArray(_accountsModel.readyAgents) && _accountsModel.readyAgents.length > 0)
            return String(_accountsModel.readyAgents[0]);
        return "";
    }
    readonly property string activeAccountId: {
        const chosen = (store && store.activeAccount) ? String(store.activeAccount).trim() : "";
        if (chosen.length > 0)
            return chosen;
        if (hasAccounts && activeAgentId.length > 0) {
            const defAcc = _accountsModel.defaultAccount(activeAgentId);
            return defAcc ? String(defAcc.id ?? "") : "";
        }
        return "";
    }
    readonly property var agentAccounts: (hasAccounts && activeAgentId.length > 0)
        ? _accountsModel.accountsOf(activeAgentId)
        : []
    readonly property string activeAgentLabel: {
        if (activeAgentId.length === 0)
            return hasAccounts ? "Set up agent" : "Connecting…";
        const base = H.name(activeAgentId);
        if (hasAccounts && agentAccounts.length > 1) {
            const acct = _accountsModel.account(activeAccountId);
            if (acct && acct.label)
                return base + " · " + String(acct.label);
        }
        return base;
    }
    readonly property string agentShortLabel: activeAgentId.length > 0 ? H.shortName(activeAgentId) : activeAgentLabel

    readonly property string agentStep: {
        if (!hasAccounts || activeAgentId.length === 0)
            return "";
        const s = _accountsModel.stepOf(activeAgentId, activeAccountId);
        return s === "signedOut" && (activeAgentId === "pi" || activeAgentId === "opencode") ? "noProvider" : s;
    }
    readonly property bool needsStep: hasAccounts && (activeAgentId.length === 0 || _accountsModel.stepWord(agentStep) !== "")

    // Live catalog & real model / effort resolution from AccountsModel (zero hardcoded defaults)
    readonly property string catalogKey: (hasCatalog && hasAccounts && activeAgentId.length > 0)
        ? _accountsModel.catalogKey(activeAgentId, activeAccountId, (store && store.workingDir) ? String(store.workingDir) : "")
        : ""
    readonly property var _activeCatalog: (catalogKey.length > 0 && _accountsModel && _accountsModel.catalogs)
        ? (_accountsModel.catalogs[catalogKey] ?? null)
        : null
    readonly property var shapedModels: (hasCatalog && hasAccounts && _activeCatalog && Array.isArray(_activeCatalog.models))
        ? _accountsModel.shapeModels(_activeCatalog.models)
        : []
    readonly property string activeModelId: (store && store.activeModel) ? String(store.activeModel).trim() : ""
    readonly property var activeModelRow: (hasAccounts && shapedModels.length > 0)
        ? (_accountsModel.modelRowOf(shapedModels, activeModelId) ?? shapedModels.find(m => !m.plainDefault) ?? null)
        : null
    readonly property string activeModelLabel: {
        if (activeModelRow && !activeModelRow.plainDefault)
            return String(activeModelRow.label ?? "");
        if (activeModelId.length > 0 && activeModelId !== "default")
            return _accountsModel ? _accountsModel.plainId(activeModelId) : activeModelId;
        if (hasAccounts && activeAgentId.length > 0 && _activeCatalog === null)
            return "Loading models…";
        if (needsStep)
            return "Set up";
        if (activeAgentId.length === 0)
            return "";
        return "Models";
    }
    readonly property var _effortWords: ({
        low: "low", medium: "medium", high: "high", xhigh: "extra high",
        max: "max", ultra: "ultra", off: "off", minimal: "minimal"
    })
    readonly property string activeEffortId: (store && store.activeEffort) ? String(store.activeEffort).trim() : ""
    readonly property string resolvedEffortLevel: {
        const list = activeModelRow && Array.isArray(activeModelRow.efforts) ? activeModelRow.efforts : [];
        if (list.length === 0)
            return "";
        if (activeEffortId.length > 0 && list.includes(activeEffortId))
            return activeEffortId;
        if (activeModelRow.defaultEffort && list.includes(activeModelRow.defaultEffort))
            return String(activeModelRow.defaultEffort);
        return "";
    }
    readonly property string resolvedEffortWord: resolvedEffortLevel.length > 0
        ? String(_effortWords[resolvedEffortLevel] ?? resolvedEffortLevel)
        : ""
    readonly property string runChipLabel: resolvedEffortWord.length > 0 && activeModelLabel.length > 0
        ? (activeModelLabel + " · " + resolvedEffortWord)
        : activeModelLabel

    readonly property var limitsMap: (_hostBridge && _hostBridge.limits && typeof _hostBridge.limits === "object")
        ? _hostBridge.limits
        : ({})
    readonly property var limitsNow: activeAccountId.length > 0 ? (limitsMap[activeAccountId] ?? null) : null
    readonly property string limitShortText: Limits.short(limitsNow)

    readonly property var resolvedDictation: dictationService !== null
        ? dictationService
        : (store && store.dictationBridge ? store.dictationBridge : null)
    readonly property bool voiceAvailable: (resolvedDictation !== null && Boolean(resolvedDictation.connected)) || _canDictateFlow
    readonly property bool voiceActive: (resolvedDictation !== null && Boolean(resolvedDictation.connected) && Boolean(resolvedDictation.active))
        || (composer._canDictateFlow && composer._flowVoiceActive)
    readonly property string resolvedHint: {
        const storeHint = (store && store.actionHint) ? String(store.actionHint).trim() : "";
        return localHint.length > 0 ? localHint : storeHint;
    }

    readonly property alias text: inputArea.text
    readonly property alias textInput: inputArea
    readonly property bool inputFocused: inputArea.activeFocus
    readonly property bool hasScope: store !== null && store.scopedWorkerId.length > 0
    readonly property bool hasQueued: store !== null && store.queuedInputs.count > 0
    readonly property bool isWorking: store !== null && store.activePlace === "task" && Boolean(store.taskRunning)
    readonly property bool isFreshSession: !store || !store.activeSessionId || store.activeSessionId.length === 0
    readonly property string activePermMode: (store && store.permissionMode) ? String(store.permissionMode) : "auto"
    readonly property var _allPermModes: [
        { id: "auto", glyph: "shield", label: "Asks when needed", shortLabel: "Ask first", about: "decides for itself what needs your OK" },
        { id: "manual", glyph: "back_hand", label: "Asks first", shortLabel: "Manual", about: "asks before every action and edit" },
        { id: "acceptEdits", glyph: "edit_note", label: "Edits freely", shortLabel: "Edits", about: "edits files freely, asks before actions" },
        { id: "plan", glyph: "map", label: "Plans only", shortLabel: "Plan", about: "reads and plans, changes nothing" },
        { id: "bypassPermissions", glyph: "lock_open", label: "Full access", shortLabel: "Full access", about: "runs every action and edit without asking; nothing is checked" }
    ]
    readonly property var modesAllowed: {
        if (composer.store && typeof composer.store.agentCapsFor === "function") {
            const caps = composer.store.agentCapsFor(composer.activeAgentId);
            if (caps && Array.isArray(caps.modes) && caps.modes.length > 0)
                return caps.modes;
        }
        return null;
    }
    readonly property var _permModes: {
        const list = composer.modesAllowed
            ? composer._allPermModes.filter(m => composer.modesAllowed.includes(m.id))
            : composer._allPermModes.filter(m => m.id !== "bypassPermissions");
        return list.length > 0 ? list : composer._allPermModes.filter(m => m.id !== "bypassPermissions");
    }
    readonly property var _activePermObj: {
        for (let i = 0; i < _permModes.length; i++) {
            if (_permModes[i].id === activePermMode)
                return _permModes[i];
        }
        for (let i = 0; i < _allPermModes.length; i++) {
            if (_allPermModes[i].id === activePermMode)
                return _allPermModes[i];
        }
        return _permModes[0] ?? _allPermModes[0];
    }
    function modeLabelOf(id) {
        const mId = String(id ?? "auto");
        if (mId === "bypassPermissions") return "Full access";
        if (composer.activeAgentId === "codex") return H.codexModeLabel(mId);
        if (composer.activeAgentId === "opencode") return H.opencodeModeLabel(mId);
        if (composer.activeAgentId === "pi") return H.piModeLabel(mId);
        for (let i = 0; i < composer._allPermModes.length; i++) {
            if (composer._allPermModes[i].id === mId)
                return composer._allPermModes[i].label;
        }
        return composer._allPermModes[0].label;
    }

    function modeAboutOf(id) {
        const mId = String(id ?? "auto");
        if (composer.activeAgentId === "codex") {
            switch (mId) {
            case "plan": return "reads and plans, changes nothing";
            case "auto": return "edits in this folder with auto review";
            case "acceptEdits": return "edits in this folder, asks on request";
            case "manual": case "default": return "edits in this folder, asks before untrusted actions";
            case "bypassPermissions": return "runs every action and edit without asking";
            }
        } else if (composer.activeAgentId === "opencode") {
            switch (mId) {
            case "plan": return "reads and plans, changes nothing";
            case "auto": return "edits apply and asks before system actions";
            case "acceptEdits": return "edits freely and asks before system actions";
            case "manual": case "default": return "asks before edits and system actions";
            case "bypassPermissions": return "runs actions and edits without asking";
            }
        } else if (composer.activeAgentId === "pi") {
            switch (mId) {
            case "plan": return "reads and plans, changes nothing";
            case "auto": return (composer.activeTool === "pi" || composer.activeTool === "opencode")
                ? "edits files freely, asks before actions"
                : "runs edits and actions automatically";
            case "acceptEdits": return "edits files freely, asks before actions";
            case "manual": case "default": return "asks before every action and edit";
            case "bypassPermissions": return "runs every action and edit without asking";
            }
        }
        for (let i = 0; i < composer._allPermModes.length; i++) {
            if (composer._allPermModes[i].id === mId)
                return composer._allPermModes[i].about;
        }
        return composer._allPermModes[0].about;
    }

    readonly property string modeChipGlyph: composer.activeAgentId === "codex" ? "security"
        : composer.activeAgentId === "opencode" ? (composer.activePermMode === "plan" ? "architecture" : "construction")
        : composer.activeAgentId === "pi" ? "tune"
        : composer._activePermObj.glyph
    readonly property string modeChipFullLabel: composer.modeLabelOf(composer.activePermMode)
    readonly property string modeChipShortLabel: (composer.activeAgentId === "codex" || composer.activeAgentId === "opencode" || composer.activeAgentId === "pi")
        ? composer.modeChipFullLabel
        : composer._activePermObj.shortLabel
    readonly property string folderLabel: {
        const dir = (store && store.workingDir) ? String(store.workingDir).trim() : "";
        const hm = (store && store.home) ? String(store.home).trim() : "";
        if (dir.length === 0 || dir === hm)
            return "Home";
        const base = dir.split("/").filter(s => s.length > 0).pop() || dir;
        return base.length > 18 ? (base.slice(0, 15) + "…") : base;
    }
    readonly property string resolvedPlaceholder: placeholder.length > 0
        ? placeholder
        : (draggingFiles
            ? "Drop files here to attach…"
            : (hasActiveQuestionCard
                ? "Type your own answer, or pick an option above…"
                : (hasScope
                    ? ("Steer " + store.scopedWorkerLabel + ", or ask across all workers")
                    : (isWorking
                        ? "Send a note — queues next while working"
                        : ((store && store.activePlace !== "task")
                            ? "Ask anything, or drop a file…"
                            : "Reply, or drop a file…")))))

    readonly property real menuMaxHeight: Math.min(480, ((composer.Window.window ? composer.Window.window.height : 800) * 0.56) - 8)

    signal submitted(string text)
    signal pointAtScreenRequested()
    signal voiceRequested()
    signal cardKeyPressed(var key)
    signal questionAnswerTyped(string text)
    signal prefsRequested()
    signal settingsRequested(string anchor)

    implicitWidth: 760
    implicitHeight: rootCol.implicitHeight

    Component.onCompleted: composer._requestActiveCatalog()
    onCatalogKeyChanged: composer._requestActiveCatalog()
    onActiveAgentIdChanged: {
        composer.effortWish = "";
        composer._requestActiveCatalog();
    }

    Process {
        id: flowProbe
        running: true
        command: ["bash", "-c", "[ -S \"$XDG_RUNTIME_DIR/flow.sock\" ] && echo yes"]
        stdout: StdioCollector {
            onStreamFinished: {
                const ok = String(this.text ?? "").trim() === "yes";
                composer._canDictateFlow = ok;
                if (!ok)
                    composer._flowVoiceActive = false;
            }
        }
    }

    Connections {
        target: composer.Window.window
        ignoreUnknownSignals: true
        function onActiveChanged() {
            if (composer.Window.window && composer.Window.window.active && !flowProbe.running)
                flowProbe.running = true;
        }
    }

    Connections {
        target: composer.store
        ignoreUnknownSignals: true
        function onExternalAttachmentAdded(name, uri, isImage) {
            if (composer.hasActiveQuestionCard)
                return;
            composer.addAttachedItem(name, uri, isImage, false);
        }
        function onDraftRestoreRequested(savedText, savedAtts) {
            if (inputArea.text.trim().length === 0 && String(savedText ?? "").length > 0) {
                inputArea.text = String(savedText);
                inputArea.cursorPosition = inputArea.text.length;
            }
            if (composer.attachedFiles.length === 0 && Array.isArray(savedAtts) && savedAtts.length > 0)
                composer.attachedFiles = savedAtts.slice();
        }
    }

    onOpenPopoverChanged: {
        if (openPopover.length > 0) {
            composer._shownPopover = openPopover;
            if (openPopover === "run" || openPopover === "agent")
                composer._requestActiveCatalog();
            if (openPopover === "attach") {
                composer._refreshDirFiles(false);
                if (composer._mentionTokenStart < 0) {
                    composer._mentionSelectedIdx = 0;
                    Qt.callLater(() => {
                        const it = popoverLoader.item;
                        if (it && composer.openPopover === "attach" && composer._mentionTokenStart < 0)
                            it.forceActiveFocus();
                    });
                }
            } else {
                Qt.callLater(() => {
                    const it = popoverLoader.item;
                    if (!it || composer.openPopover !== composer._shownPopover)
                        return;
                    if (typeof it.reset === "function")
                        it.reset();
                    if (composer.openPopover === "agent" && composer.needsStep && typeof it.openStep === "function")
                        it.openStep(composer.activeAgentId, composer.activeAccountId);
                    it.forceActiveFocus();
                });
            }
        } else {
            composer._mentionSelectedIdx = 0;
        }
    }

    function _togglePopover(name) {
        if (composer.openPopover === name) {
            composer.openPopover = "";
            inputArea.forceActiveFocus();
            return;
        }
        composer.popoverOpenedByKeyboard = S.DS.keyboardNavActive;
        composer.openPopover = name;
    }

    function openMenu(kind) {
        const k = String(kind ?? "").trim();
        if (k !== "agent" && k !== "run" && k !== "mode" && k !== "attach")
            return;
        if (composer.openPopover === k) {
            composer.closePopover();
            return;
        }
        composer.popoverOpenedByKeyboard = true;
        composer.openPopover = k;
    }

    function toggleMenu(kind) {
        composer.openMenu(kind);
    }

    function closePopover() {
        if (composer.openPopover.length === 0)
            return;
        composer.openPopover = "";
        composer._mentionTokenStart = -1;
        composer._mentionTokenEnd = -1;
        composer._mentionQuery = "";
        inputArea.forceActiveFocus();
    }

    function _requestActiveCatalog() {
        if (!hasAccounts || activeAgentId.length === 0 || typeof _accountsModel.catalog !== "function")
            return;
        const dir = (composer.store && composer.store.workingDir) ? String(composer.store.workingDir) : "";
        const ag = composer.activeAgentId;
        const ac = composer.activeAccountId;
        Qt.callLater(() => {
            if (composer._accountsModel && composer._accountsModel.available && ag.length > 0)
                composer._accountsModel.catalog(ag, ac, dir);
        });
    }

    function exportDraft() {
        return {
            text: inputArea.text,
            attachments: composer.attachedFiles.slice()
        };
    }

    function restoreDraft(savedText, savedAtts) {
        composer._applyingHistory = true;
        composer._historyIdx = -1;
        composer._historySavedDraft = "";
        inputArea.text = String(savedText ?? "");
        inputArea.cursorPosition = inputArea.text.length;
        composer._applyingHistory = false;
        composer.attachedFiles = Array.isArray(savedAtts) ? savedAtts.slice() : [];
    }

    function _cursorOnFirstLine() {
        return inputArea.text.slice(0, inputArea.cursorPosition).indexOf("\n") < 0;
    }

    function _cursorOnLastLine() {
        return inputArea.text.slice(inputArea.cursorPosition).indexOf("\n") < 0;
    }

    function closePopoverIfOutside(refItem, rx, ry) {
        if (composer.openPopover.length === 0 || !refItem)
            return;
        const pt = refItem.mapToItem(composer, rx, ry);
        const inSlab = slab.visible && slab.opacity > 0.01
            && pt.x >= slab.x && pt.x <= (slab.x + slab.width)
            && pt.y >= slab.y && pt.y <= (slab.y + slab.height);
        if (inSlab)
            return;
        const bf = boxFrame.mapToItem(composer, 0, 0);
        const inBox = pt.x >= bf.x && pt.x <= (bf.x + boxFrame.width)
            && pt.y >= bf.y && pt.y <= (bf.y + boxFrame.height);
        if (inBox)
            return;
        composer.openPopover = "";
        composer._mentionTokenStart = -1;
        composer._mentionTokenEnd = -1;
        composer._mentionQuery = "";
    }

    function _activeQuestionOptionCount() {
        if (composer.activeQuestionCard && Array.isArray(composer.activeQuestionCard.normalizedOptions))
            return composer.activeQuestionCard.normalizedOptions.length;
        if (composer.activeQuestionCard && composer.activeQuestionCard.current && Array.isArray(composer.activeQuestionCard.current.options))
            return composer.activeQuestionCard.current.options.length;
        if (!composer.store || !Array.isArray(composer.store.pendingAsks) || composer.store.pendingAsks.length === 0)
            return -1;
        const ask = composer.store.pendingAsks[0];
        if (!ask || typeof ask !== "object")
            return -1;
        const tool = String(ask.tool ?? "").trim().toLowerCase();
        if (tool === "choose") {
            const items = ask.input?.items;
            return Array.isArray(items) ? items.length : 0;
        }
        if (tool === "askuserquestion" || tool === "question" || tool === "ask_question" || tool === "request_user_input") {
            const qs = ask.input?.questions ?? ask.questions;
            if (Array.isArray(qs) && qs.length > 0) {
                const opts = qs[0]?.options;
                return Array.isArray(opts) ? opts.length : 0;
            }
            const opts = ask.input?.options;
            return Array.isArray(opts) ? opts.length : 0;
        }
        return 0;
    }

    function _refreshDirFiles(force) {
        const dir = (composer.store && composer.store.workingDir) ? String(composer.store.workingDir).trim() : "";
        if (dir.length === 0)
            return;
        if (!force && composer._dirFilesLoadedFor === dir && composer._dirFiles.length > 0)
            return;
        const hb = composer._hostBridge;
        if (!hb || !hb.connected || typeof hb.request !== "function")
            return;
        composer._dirFilesLoadedFor = dir;
        hb.request({ op: "dir_list", path: dir }, r => {
            if (!composer || composer._dirFilesLoadedFor !== dir)
                return;
            if (r && r.ev === "dir_list" && Array.isArray(r.entries)) {
                const list = [];
                for (let i = 0; i < r.entries.length && list.length < 80; i++) {
                    const e = r.entries[i];
                    if (!e || !e.name || !e.path)
                        continue;
                    const name = String(e.name);
                    if (name.startsWith("."))
                        continue;
                    const p = String(e.path);
                    list.push({
                        name: name,
                        uri: p.startsWith("file://") ? p : ("file://" + p),
                        isDir: e.is_dir === true,
                        sub: e.is_dir === true ? "Folder" : ""
                    });
                }
                composer._dirFiles = list;
            }
        });
    }

    function _detectMentionToken() {
        const before = inputArea.text.slice(0, inputArea.cursorPosition);
        const m = before.match(/(^|\s)@([^\s@]*)$/);
        if (m) {
            const q = String(m[2] ?? "");
            const endPos = inputArea.cursorPosition;
            const startPos = endPos - q.length - 1;
            composer._mentionTokenStart = startPos;
            composer._mentionTokenEnd = endPos;
            composer._mentionQuery = q;
            composer._mentionSelectedIdx = 0;
            if (composer.openPopover !== "attach") {
                composer.popoverOpenedByKeyboard = true;
                composer.openPopover = "attach";
            } else {
                composer._refreshDirFiles(false);
            }
        } else if (composer._mentionTokenStart >= 0) {
            composer._mentionTokenStart = -1;
            composer._mentionTokenEnd = -1;
            composer._mentionQuery = "";
            if (composer.openPopover === "attach")
                composer.openPopover = "";
        }
    }

    function clearHints() {
        composer.localHint = "";
        if (composer.store && "actionHint" in composer.store)
            composer.store.actionHint = "";
    }

    function triggerPointAtScreen() {
        composer.stripTrailingAtToken();
        composer.openPopover = "";
        composer.clearHints();
        composer.pointAtScreenRequested();
        if (composer.store && typeof composer.store.requestScreenRegionCapture === "function")
            composer.store.requestScreenRegionCapture("composer");
        else
            composer.localHint = "Screen region picker is unavailable right now. Drop an image onto the box to attach it.";
    }

    function focusInput() {
        inputArea.forceActiveFocus();
    }

    function setText(value) {
        inputArea.text = String(value ?? "");
    }

    function addAttachedItem(name, uri, isImage, isDir) {
        const cleanName = String(name ?? "").trim();
        const cleanUri = String(uri ?? "").trim();
        if (cleanName.length === 0 || cleanUri.length === 0)
            return;
        const next = composer.attachedFiles.slice();
        for (let i = 0; i < next.length; i++) {
            if (next[i].uri === cleanUri && next[i].name === cleanName)
                return;
        }
        next.push({ name: cleanName, uri: cleanUri, isImage: Boolean(isImage), isDir: Boolean(isDir) });
        composer.attachedFiles = next;
    }

    function removeAttachedAt(idx) {
        if (idx < 0 || idx >= composer.attachedFiles.length)
            return;
        const next = composer.attachedFiles.slice();
        next.splice(idx, 1);
        composer.attachedFiles = next;
    }

    function removeAttachedAndFocus(idx) {
        removeAttachedAt(idx);
        Qt.callLater(composer.focusInput);
    }

    function stripTrailingAtToken() {
        if (composer._mentionTokenStart >= 0 && composer._mentionTokenEnd >= composer._mentionTokenStart) {
            const t = inputArea.text;
            const before = t.slice(0, composer._mentionTokenStart);
            const after = t.slice(composer._mentionTokenEnd);
            const joined = (before.endsWith(" ") && after.startsWith(" "))
                ? (before + after.slice(1))
                : (before + after);
            composer._mentionTokenStart = -1;
            composer._mentionTokenEnd = -1;
            composer._mentionQuery = "";
            inputArea.text = joined;
            inputArea.cursorPosition = Math.min(joined.length, before.length);
            return;
        }
        const t = inputArea.text;
        if (t === "@") {
            inputArea.text = "";
            inputArea.cursorPosition = 0;
        } else if (/(^|\s)@[^\s@]*$/.test(t)) {
            inputArea.text = t.replace(/(^|\s)@[^\s@]*$/, "$1");
            inputArea.cursorPosition = inputArea.text.length;
        }
    }

    function selectAttachChoice(item) {
        if (item && typeof item === "object") {
            const name = String(item.name ?? "").trim();
            const uri = String(item.uri ?? "").trim();
            const isDirFlag = Boolean(item.isDir);
            if (uri.length > 0)
                addAttachedItem(name, uri, !isDirFlag && /\.(png|jpe?g|webp|gif)$/i.test(name), isDirFlag);
        }
        stripTrailingAtToken();
        composer.openPopover = "";
        composer.focusInput();
    }

    function _recentAttachChoices() {
        const all = [];
        const seen = {};
        const pushChoice = (name, uri, sub, isDir) => {
            const n = String(name ?? "").trim();
            const u = String(uri ?? "").trim();
            if (n.length === 0 || u.length === 0 || seen[u])
                return;
            seen[u] = true;
            all.push({ name: n, uri: u, sub: String(sub ?? ""), isDir: Boolean(isDir) });
        };
        if (composer.store) {
            const sm = composer.store.streamModel;
            if (sm && sm.blocks && typeof sm.blocks.count === "number") {
                for (let i = sm.blocks.count - 1; i >= 0 && all.length < 12; i--) {
                    const b = sm.blocks.get(i);
                    if (!b || String(b.blockKind ?? "") !== "deliverable")
                        continue;
                    let uri = "";
                    let name = String(b.title ?? "").trim();
                    if (b.payloadJson) {
                        try {
                            const p = JSON.parse(b.payloadJson);
                            const rawPath = String(p.path ?? p.uri ?? p.filePath ?? "").trim();
                            if (rawPath.length > 0) {
                                uri = rawPath.startsWith("file://") ? rawPath : ("file://" + rawPath);
                                if (name.length === 0)
                                    name = rawPath.split("/").filter(s => s.length > 0).pop() || rawPath;
                            }
                        } catch (e) {}
                    }
                    pushChoice(name, uri, "From this task", false);
                }
            }
            const lists = [composer.store.recentItems, composer.store.needsYou];
            for (let l = 0; l < lists.length; l++) {
                const m = lists[l];
                if (!m || typeof m.count !== "number")
                    continue;
                for (let i = 0; i < m.count; i++) {
                    const row = m.get(i);
                    const title = String(row.title ?? "").trim();
                    if (title.length === 0)
                        continue;
                    let uri = "";
                    if (row.objectHandleJson) {
                        try {
                            const obj = JSON.parse(row.objectHandleJson);
                            uri = String(obj.uri ?? "").trim();
                        } catch (e) {}
                    }
                    pushChoice(title, uri, String(row.beside ?? ""), false);
                }
            }
        }
        if (Array.isArray(composer._dirFiles)) {
            for (let i = 0; i < composer._dirFiles.length; i++) {
                const f = composer._dirFiles[i];
                if (f)
                    pushChoice(f.name, f.uri, f.sub, f.isDir);
            }
        }
        const q = String(composer._mentionQuery ?? "").trim().toLowerCase();
        if (q.length === 0)
            return all.slice(0, 6);
        const prefix = [];
        const contains = [];
        for (let i = 0; i < all.length; i++) {
            const it = all[i];
            const nl = it.name.toLowerCase();
            if (nl.indexOf(q) === 0)
                prefix.push(it);
            else if (nl.indexOf(q) > 0 || it.sub.toLowerCase().indexOf(q) >= 0)
                contains.push(it);
        }
        return prefix.concat(contains).slice(0, 6);
    }

    readonly property var filteredAttachChoices: composer._shownPopover === "attach"
        ? composer._recentAttachChoices()
        : []

    function submit() {
        const trimmed = inputArea.text.trim();
        if (trimmed.length === 0 && composer.attachedFiles.length === 0)
            return;
        if (trimmed === "/model" || trimmed === "/effort") {
            inputArea.text = "";
            composer.openMenu("run");
            return;
        }
        if (composer.needsStep && composer.isFreshSession) {
            composer._togglePopover("agent");
            return;
        }
        if (composer.hasActiveQuestionCard) {
            const filesSnap = composer.attachedFiles.slice();
            const filePaths = filesSnap.map(f => {
                const raw = String(f.uri ?? "").trim();
                if (raw.startsWith("file://")) {
                    let p = raw.slice("file://".length);
                    try { p = decodeURIComponent(p); } catch (e) {}
                    return p;
                }
                return raw.length > 0 ? raw : String(f.name ?? "").trim();
            }).filter(p => p.length > 0);
            const answerWithFiles = filePaths.length > 0
                ? (trimmed.length > 0
                    ? (trimmed + "\nAttached: " + filePaths.join(", "))
                    : ("Attached: " + filePaths.join(", ")))
                : trimmed;
            if (answerWithFiles.length > 0) {
                inputArea.text = "";
                composer.attachedFiles = [];
                composer.openPopover = "";
                composer.clearHints();
                composer.questionAnswerTyped(answerWithFiles);
                return;
            }
        }
        const payloadText = trimmed.length > 0
            ? trimmed
            : ("Inspect " + composer.attachedFiles.map(f => f.name).join(", "));
        const filesSnap = composer.attachedFiles.slice();
        composer.openPopover = "";
        composer.clearHints();
        let accepted = true;
        if (composer.store) {
            composer.store.pendingAttachments = filesSnap;
            const res = composer.store.submitComposer(payloadText);
            if (res === false) {
                composer.store.pendingAttachments = [];
                accepted = false;
            }
        }
        if (accepted) {
            const hist = composer._sentHistory.slice();
            if (trimmed.length > 0 && (hist.length === 0 || hist[hist.length - 1] !== trimmed)) {
                hist.push(trimmed);
                if (hist.length > 30)
                    hist.shift();
                composer._sentHistory = hist;
            }
            composer._historyIdx = -1;
            composer._historySavedDraft = "";
            composer._mentionTokenStart = -1;
            composer._mentionTokenEnd = -1;
            composer._mentionQuery = "";
            inputArea.text = "";
            composer.attachedFiles = [];
            composer.submitted(payloadText);
        }
    }

    function stopWork() {
        if (!composer.store)
            return;
        if (composer.hasScope && typeof composer.store.stopWorker === "function") {
            composer.store.stopWorker(composer.store.scopedWorkerId);
            return;
        }
        if (typeof composer.store.stopActiveTask === "function") {
            composer.store.stopActiveTask();
        } else if (typeof composer.store.commandDispatched === "function") {
            const sid = String(composer.store.activeSessionId ?? "").trim();
            if (sid.length > 0)
                composer.store.commandDispatched("interrupt", { id: sid, task_id: composer.store.activeTaskId || "" });
        }
        const hasWorkers = composer.store.workerModel && composer.store.workerModel.workers && composer.store.workerModel.workers.count > 0;
        if (hasWorkers && typeof composer.store.commandDispatched === "function")
            composer.store.commandDispatched("worker_stop_all", { task_id: composer.store.activeTaskId || "" });
    }

    Process {
        id: pasteImageProc
        command: ["bash", "-c", "t=$(wl-paste --list-types 2>/dev/null) || exit 1; for ty in image/png image/jpeg image/webp image/gif; do if printf '%s\\n' \"$t\" | grep -qx \"$ty\"; then d=\"$HOME/.cache/agent-host/paste\"; umask 077; mkdir -p \"$d\"; chmod 700 \"$d\"; f=\"$d/$(date +%s%N).${ty#image/}\"; if wl-paste --type \"$ty\" > \"$f\" && [ -s \"$f\" ]; then echo \"$f\"; exit 0; else rm -f \"$f\"; exit 1; fi; fi; done; exit 1"]
        stdout: SplitParser {
            onRead: line => {
                const path = String(line ?? "").trim();
                if (path.length > 0 && path.startsWith("/")) {
                    composer._pasteHandledImage = true;
                    const base = path.split("/").pop() || "clipboard.png";
                    composer.addAttachedItem(base, "file://" + path, true);
                }
            }
        }
        onExited: (code, status) => {
            if (code !== 0 || !composer._pasteHandledImage)
                inputArea.paste();
            composer._pasteHandledImage = false;
        }
    }

    function _handlePaste() {
        if ((Quickshell.clipboardText ?? "").length > 0) {
            inputArea.paste();
            return;
        }
        if (pasteImageProc.running) {
            inputArea.paste();
            return;
        }
        composer._pasteHandledImage = false;
        pasteImageProc.running = true;
    }

    // Unified floating Stratum BoxShape popover shared with Projects' Composer
    // (outside clicks are dismissed via AssistantShell's passive PointHandler -> closePopoverIfOutside)
    ClaudeRoot.BoxShape {
        id: slab
        z: 40
        open: composer.openPopover.length > 0
        instant: composer.popoverOpenedByKeyboard
        ground: S.DS.bgElevated
        onShownChanged: {
            if (slab.shown === 0 && composer.openPopover.length === 0)
                composer._shownPopover = "";
        }
        readonly property Item fromChip: ({
            agent: agentChip,
            run: runChip,
            mode: modeChip,
            attach: attachChip
        })[composer._shownPopover] ?? null
        readonly property real contentW: popoverLoader.item ? Number(popoverLoader.item.implicitWidth || 260) : 260
        readonly property real contentH: popoverLoader.item ? Number(popoverLoader.item.implicitHeight || 120) : 120
        width: Math.max(240, Math.min(slab.contentW + 2 * slab.pad, 460, composer.width))
        height: Math.min(composer.menuMaxHeight, slab.contentH) + 2 * slab.pad
        readonly property real anchorX: (composer._shownPopover === "attach" && composer._mentionTokenStart >= 0)
            ? 0
            : (slab.fromChip ? (14 + slab.fromChip.x) : 0)
        x: Math.max(0, Math.min(composer.width - slab.width, slab.anchorX < 24 ? 0 : slab.anchorX - 8))
        y: rootCol.y + boxFrame.y - 8 - slab.height
        readonly property real triggerCenterX: (composer._shownPopover === "attach" && composer._mentionTokenStart >= 0)
            ? 14
            : (slab.fromChip ? (14 + slab.fromChip.x + slab.fromChip.width * 0.5) : 14)
        readonly property real triggerRel: slab.width > 0 ? (slab.triggerCenterX - slab.x) / slab.width : 0
        originEdge: slab.triggerRel < 0.33 ? Item.BottomLeft : (slab.triggerRel > 0.67 ? Item.BottomRight : Item.Bottom)

        Loader {
            id: popoverLoader
            x: slab.pad
            y: slab.pad
            width: slab.width - 2 * slab.pad
            height: slab.height - 2 * slab.pad
            clip: true
            active: composer._shownPopover.length > 0
            sourceComponent: ({
                agent: agentMenuComp,
                run: runMenuComp,
                mode: modeMenuComp,
                attach: attachMenuComp
            })[composer._shownPopover] ?? null
        }
    }

    // Real live Agent & Account chooser reused directly from Projects
    Component {
        id: agentMenuComp
        FocusScope {
            id: agentWrap
            readonly property bool midTask: Boolean(composer.store && String(composer.store.activeSessionId ?? "").trim().length > 0)
            implicitWidth: agentChooser.implicitWidth
            implicitHeight: agentCol.implicitHeight
            function reset() {
                if (typeof agentChooser.reset === "function")
                    agentChooser.reset();
            }
            function openStep(ag, ac) {
                if (typeof agentChooser.openStep === "function")
                    agentChooser.openStep(ag, ac);
            }
            onActiveFocusChanged: {
                if (activeFocus)
                    agentChooser.forceActiveFocus();
            }
            Column {
                id: agentCol
                width: parent.width
                spacing: 4
                S.TText {
                    visible: agentWrap.midTask
                    width: parent.width
                    leftPadding: 10
                    rightPadding: 10
                    topPadding: 4
                    text: "Applies to your next new ask"
                    textFormat: Text.PlainText
                    role: "meta"
                    size: 13
                    wght: 460
                    ink: "meta"
                    elide: Text.ElideRight
                }
                ClaudeRoot.AgentChooser {
                    id: agentChooser
                    width: parent.width
                    focus: true
                    model: composer._accountsModel
                    limits: composer.limitsMap
                    current: ({ agent: composer.activeAgentId, account: composer.activeAccountId })
                    keepFolder: (composer.store && composer.store.workingDir) ? String(composer.store.workingDir) : ""
                    fixed: false
                    walledOnly: true
                    maxHeight: Math.max(120, composer.menuMaxHeight - (agentWrap.midTask ? 24 : 0))
                    onChosen: (agent, account, keep) => {
                        if (composer.store && typeof composer.store.setAssistantAgentAccount === "function")
                            composer.store.setAssistantAgentAccount(agent, account, keep);
                        else if (composer.store && typeof composer.store.setAssistantAgent === "function")
                            composer.store.setAssistantAgent(agent);
                        if (!composer.hasAccounts || composer._accountsModel.stepOf(agent, account) === "ready")
                            composer.closePopover();
                    }
                    onClosed: composer.closePopover()
                    onSettingsRequested: anchor => {
                        composer.closePopover();
                        composer.settingsRequested(anchor);
                    }
                }
            }
        }
    }

    // Real live Model & Effort chooser reused directly from Projects (zero hardcoded defaults)
    Component {
        id: runMenuComp
        ClaudeRoot.ModelChooser {
            model: composer._accountsModel
            catalogs: composer.hasCatalog
            agent: composer.activeAgentId || "claude"
            account: composer.activeAccountId
            cwd: (composer.store && composer.store.workingDir) ? String(composer.store.workingDir) : ""
            current: composer.activeModelId
            effort: composer.activeEffortId
            wish: composer.effortWish
            autoOk: true
            canStep: composer.needsStep
            recent: (composer.store && composer.store.recentModelsByAgent && composer.store.recentModelsByAgent[composer.activeAgentId])
                ? composer.store.recentModelsByAgent[composer.activeAgentId]
                : []
            keepFolder: (composer.store && composer.store.workingDir) ? String(composer.store.workingDir) : ""
            maxHeight: composer.menuMaxHeight
            onChosen: (modelId, effortLevel, keep) => {
                if (effortLevel)
                    composer.effortWish = effortLevel;
                composer.closePopover();
                if (composer.store && typeof composer.store.setAssistantModelEffort === "function")
                    composer.store.setAssistantModelEffort(modelId, effortLevel, keep);
                else if (composer.store && typeof composer.store.setAssistantModel === "function")
                    composer.store.setAssistantModel(modelId);
            }
            onEffortPicked: level => {
                composer.effortWish = level;
                if (composer.store && typeof composer.store.setAssistantEffort === "function")
                    composer.store.setAssistantEffort(level);
            }
            onStepRequested: composer.openPopover = "agent"
            onClosed: composer.closePopover()
            onAllDefaults: {
                composer.closePopover();
                composer.prefsRequested();
            }
        }
    }

    // Unified permission mode menu using BoxShape.Line rows (identical to Projects' modeMenu)
    Component {
        id: modeMenuComp
        FocusScope {
            id: mm
            property int pick: 0
            readonly property string keepFolder: (composer.store && composer.store.workingDir) ? String(composer.store.workingDir) : ""
            readonly property string keepLabel: composer.hasAccounts && mm.keepFolder.startsWith("/")
                ? (mm.keepFolder === Quickshell.env("HOME") ? "Home" : (mm.keepFolder.split("/").filter(s => s.length > 0).pop() ?? ""))
                : ""
            readonly property bool kept: composer.hasAccounts
                && (composer._accountsModel?.defaults?.folders?.[mm.keepFolder]?.mode === composer.activePermMode)
            readonly property int count: composer._permModes.length + (mm.keepLabel !== "" && !mm.kept ? 1 : 0)
            readonly property int _pxRow: Math.max(13, Math.round(14 * S.DS.fontScale))
            readonly property int _pxMeta: Math.max(13, Math.round(13 * S.DS.fontScale))
            FontMetrics { id: mmBig; font.family: S.DS.fontMain; font.pixelSize: mm._pxRow; font.letterSpacing: S.DS.darkOpticalTracking(mm._pxRow); font.variableAxes: ({ "wght": 540 }) }
            FontMetrics { id: mmSmall; font.family: S.DS.fontMain; font.pixelSize: mm._pxMeta; font.letterSpacing: S.DS.darkOpticalTracking(mm._pxMeta) }
            function reset() {
                let idx = 0;
                for (let i = 0; i < composer._permModes.length; i++) {
                    if (composer._permModes[i].id === composer.activePermMode) {
                        idx = i;
                        break;
                    }
                }
                mm.pick = idx;
            }
            implicitWidth: {
                let w = mm.keepLabel !== ""
                    ? 20 + Math.ceil(mmBig.advanceWidth(`Use by default in ${mm.keepLabel}`)) + 12 + Math.ceil(mmSmall.advanceWidth("Ctrl+↵")) + 20
                    : 0;
                for (const m of composer._permModes) {
                    const lbl = composer.modeLabelOf(m.id);
                    const abt = composer.modeAboutOf(m.id);
                    w = Math.max(w, 44 + Math.ceil(mmBig.advanceWidth(lbl)) + (abt ? 10 + Math.ceil(mmSmall.advanceWidth(abt)) : 0) + 24 + 10);
                }
                return Math.max(300, Math.ceil(w));
            }
            implicitHeight: mmCol.implicitHeight
            Keys.onPressed: e => {
                e.accepted = true;
                if (e.key === Qt.Key_Escape) composer.closePopover();
                else if (e.key === Qt.Key_Down || e.key === Qt.Key_Tab) mm.pick = Math.min(mm.count - 1, mm.pick + 1);
                else if (e.key === Qt.Key_Up || e.key === Qt.Key_Backtab) mm.pick = Math.max(0, mm.pick - 1);
                else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
                    if (mm.pick === composer._permModes.length && mm.keepLabel !== "" && !mm.kept) {
                        if (composer.store && typeof composer.store.setPermissionMode === "function")
                            composer.store.setPermissionMode(composer.activePermMode, true);
                    } else {
                        const row = composer._permModes[mm.pick];
                        if (row && composer.store && typeof composer.store.setPermissionMode === "function")
                            composer.store.setPermissionMode(row.id, (e.modifiers & Qt.ControlModifier) !== 0);
                    }
                    composer.closePopover();
                } else {
                    e.accepted = false;
                }
            }
            Column {
                id: mmCol
                width: parent.width
                Repeater {
                    model: composer._permModes
                    delegate: ClaudeRoot.BoxShape.Line {
                        required property var modelData
                        required property int index
                        width: mmCol.width
                        glyph: modelData.glyph
                        label: composer.modeLabelOf(modelData.id)
                        after: composer.modeAboutOf(modelData.id)
                        on: composer.activePermMode === modelData.id
                        picked: mm.pick === index
                        onEntered: mm.pick = index
                        onClicked: {
                            if (composer.store && typeof composer.store.setPermissionMode === "function")
                                composer.store.setPermissionMode(modelData.id, false);
                            composer.closePopover();
                        }
                    }
                }
                Item {
                    visible: mmKeep.visible
                    width: parent.width
                    height: 6
                }
                ClaudeRoot.BoxShape.Line {
                    id: mmKeep
                    visible: mm.keepLabel !== ""
                    width: mmCol.width
                    label: mm.kept ? `Default in ${mm.keepLabel}` : `Use by default in ${mm.keepLabel}`
                    detail: mm.kept ? "" : "Ctrl+↵"
                    still: mm.kept
                    ink: mm.kept ? S.DS.inkMeta : S.DS.inkSec
                    picked: mm.pick === composer._permModes.length && !mm.kept
                    onEntered: if (!mm.kept) mm.pick = composer._permModes.length
                    onClicked: {
                        if (!mm.kept && composer.store && typeof composer.store.setPermissionMode === "function")
                            composer.store.setPermissionMode(composer.activePermMode, true);
                        composer.closePopover();
                    }
                }
            }
        }
    }

    // Unified Attach & @ mention list using BoxShape.Line rows
    Component {
        id: attachMenuComp
        FocusScope {
            id: am
            implicitWidth: 332
            implicitHeight: amCol.implicitHeight
            readonly property bool keyNavVisible: composer._mentionTokenStart >= 0 || am.activeFocus

            function _activateIdx(idx) {
                const choices = composer.filteredAttachChoices;
                if (idx >= 0 && idx < choices.length) {
                    composer.selectAttachChoice(choices[idx]);
                } else if (idx === choices.length) {
                    composer.stripTrailingAtToken();
                    composer.openPopover = "";
                    if (composer.store && typeof composer.store.requestFilePicker === "function")
                        composer.store.requestFilePicker();
                } else {
                    composer.triggerPointAtScreen();
                }
            }

            Keys.onPressed: e => {
                const total = composer.filteredAttachChoices.length + 2;
                if (e.key === Qt.Key_Escape) {
                    composer.closePopover();
                    e.accepted = true;
                } else if (e.key === Qt.Key_Down || e.key === Qt.Key_Tab) {
                    if (total > 0)
                        composer._mentionSelectedIdx = (composer._mentionSelectedIdx + 1) % total;
                    e.accepted = true;
                } else if (e.key === Qt.Key_Up || e.key === Qt.Key_Backtab) {
                    if (total > 0)
                        composer._mentionSelectedIdx = (composer._mentionSelectedIdx - 1 + total) % total;
                    e.accepted = true;
                } else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) {
                    am._activateIdx(composer._mentionSelectedIdx);
                    e.accepted = true;
                } else {
                    e.accepted = false;
                }
            }

            Column {
                id: amCol
                width: parent.width
                spacing: 2

                S.TText {
                    visible: composer._mentionQuery.length > 0
                    width: parent.width
                    leftPadding: 10
                    topPadding: 4
                    bottomPadding: 2
                    text: "Matching \"" + composer._mentionQuery + "\""
                    role: "meta"
                    size: 13
                    wght: 500
                    ink: "meta"
                    elide: Text.ElideRight
                }

                Repeater {
                    id: attachRep
                    model: composer.filteredAttachChoices
                    delegate: ClaudeRoot.BoxShape.Line {
                        required property var modelData
                        required property int index
                        width: amCol.width
                        glyph: modelData.isDir ? "folder" : "description"
                        label: modelData.name
                        after: modelData.sub
                        picked: am.keyNavVisible && composer._mentionSelectedIdx === index
                        onEntered: composer._mentionSelectedIdx = index
                        onClicked: composer.selectAttachChoice(modelData)
                    }
                }

                Item {
                    visible: attachRep.count > 0
                    width: parent.width
                    height: 6
                }

                ClaudeRoot.BoxShape.Line {
                    width: amCol.width
                    glyph: "folder_open"
                    label: "Choose files…"
                    after: composer.folderLabel
                    picked: am.keyNavVisible && composer._mentionSelectedIdx === attachRep.count
                    onEntered: composer._mentionSelectedIdx = attachRep.count
                    onClicked: {
                        composer.stripTrailingAtToken();
                        composer.openPopover = "";
                        if (composer.store && typeof composer.store.requestFilePicker === "function")
                            composer.store.requestFilePicker();
                    }
                }

                ClaudeRoot.BoxShape.Line {
                    width: amCol.width
                    glyph: "crop_free"
                    label: "Select a region on screen"
                    picked: am.keyNavVisible && composer._mentionSelectedIdx === attachRep.count + 1
                    onEntered: composer._mentionSelectedIdx = attachRep.count + 1
                    onClicked: composer.triggerPointAtScreen()
                }
            }
        }
    }

    // Shared borderless Stratum composer chip matching Projects' Composer.qml Chip pixel-for-pixel
    component ComposerChip: Rectangle {
        id: chip
        property string glyph: ""
        property string label: ""
        property string compactLabel: ""
        property bool useCompact: false
        property bool on: false
        property bool accent: false
        property bool drop: false
        property bool dot: false
        property string tip: ""
        property bool bare: false
        property real maxW: 220
        readonly property string shown: (chip.bare && chip.glyph.length > 0)
            ? ""
            : (chip.useCompact && chip.compactLabel.length > 0 ? chip.compactLabel : chip.label)
        signal clicked()

        readonly property real _glyphW: chip.glyph.length > 0 ? chipGlyph.implicitWidth : 0
        readonly property real _dotW: chip.dot ? 6 : 0
        readonly property real _fullChrome: 16 + _glyphW + _dotW + (chip.drop && chip.label.length > 0 ? 18 : 0)
            + 4 * Math.max(0, (chip.glyph.length > 0 ? 1 : 0) + (chip.dot ? 1 : 0) + (chip.label.length > 0 ? 1 : 0) - 1)
        readonly property real _compactChrome: 16 + _glyphW + _dotW + (chip.drop && chip.compactLabel.length > 0 ? 18 : 0)
            + 4 * Math.max(0, (chip.glyph.length > 0 ? 1 : 0) + (chip.dot ? 1 : 0) + (chip.compactLabel.length > 0 ? 1 : 0) - 1)
        readonly property real chromeW: 16 + _glyphW + _dotW + (chip.drop && chip.shown.length > 0 ? 18 : 0)
            + 4 * Math.max(0, (chip.glyph.length > 0 ? 1 : 0) + (chip.dot ? 1 : 0) + (chip.shown.length > 0 ? 1 : 0) - 1)
        TextMetrics { id: fullMetrics; font: chipLabel.font; text: chip.label }
        TextMetrics { id: compactMetrics; font: chipLabel.font; text: chip.compactLabel }
        TextMetrics { id: chipMetrics; font: chipLabel.font; text: chip.shown }
        readonly property real fullW: Math.ceil(_fullChrome + (chip.label.length > 0 ? Math.min(fullMetrics.advanceWidth, chip.maxW) : 0))
        readonly property real compactW: chip.compactLabel.length > 0
            ? Math.ceil(_compactChrome + Math.min(compactMetrics.advanceWidth, chip.maxW))
            : fullW
        readonly property real bareW: Math.ceil(16 + _glyphW + _dotW + (chip.dot ? 4 : 0))
        readonly property real naturalW: Math.ceil(chip.chromeW + (chip.shown.length > 0 ? Math.min(chipMetrics.advanceWidth, chip.maxW) : 0))

        Layout.preferredHeight: Math.max(30, Math.round(30 * S.DS.fontScale))
        Layout.preferredWidth: chip.naturalW
        Layout.maximumWidth: Math.min(chip.naturalW, chip.maxW + chip.chromeW)
        radius: S.DS.rControl
        activeFocusOnTab: visible || activeFocus
        Accessible.role: Accessible.Button
        Accessible.name: chip.label.length > 0 ? chip.label : chip.tip
        scale: chipMa.pressed ? 0.97 : 1.0
        Behavior on scale {
            NumberAnimation {
                duration: chipMa.pressed ? 0 : S.DS.dur(S.DS.msPress)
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
            ? (chipMa.pressed ? S.DS.washActive : chipMa.containsMouse ? S.DS.washHover : S.DS.washSubtle)
            : (chipMa.pressed ? S.DS.washActive : chip.on ? S.DS.washActive : chipMa.containsMouse ? S.DS.washHover : "transparent")
        Behavior on color { enabled: !chipMa.pressed; ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }

        S.TFocusRing {
            shown: chip.activeFocus && S.DS.keyboardNavActive
            corner: S.DS.rControl
        }

        Row {
            anchors.centerIn: parent
            spacing: 4

            S.TGlyph {
                id: chipGlyph
                visible: chip.glyph.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: chip.glyph
                size: 15
                ink: chip.accent ? "accent" : (chip.on || chipMa.containsMouse ? "main" : "sec")
            }

            Rectangle {
                visible: chip.dot
                anchors.verticalCenter: parent.verticalCenter
                width: 6
                height: 6
                radius: 3
                color: S.DS.attention
            }

            S.TText {
                id: chipLabel
                visible: chip.shown.length > 0
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: opticalDy
                opticalCenter: true
                width: Math.max(0, Math.min(implicitWidth, chip.maxW, chip.width - chip.chromeW))
                text: chip.shown
                textFormat: Text.PlainText
                elide: Text.ElideRight
                role: "meta"
                size: 13
                wght: chip.accent ? 540 : 450
                ink: chip.accent ? "accent" : (chip.on || chipMa.containsMouse ? "main" : "sec")
            }

            S.TGlyph {
                visible: chip.drop && chip.shown.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: "expand_more"
                size: 14
                ink: chip.accent ? "accent" : (chipMa.containsMouse ? "sec" : "faint")
            }
        }

        MouseArea {
            id: chipMa
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onPressed: S.DS.markPointer()
            onClicked: chip.clicked()
        }

        S.TTooltip {
            text: chip.tip
            hovered: chip.tip.length > 0 && chipMa.containsMouse && !chip.on
        }
    }

    ColumnLayout {
        id: rootCol
        z: 5
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 8

        // Mid-turn queued inputs banner
        Rectangle {
            id: queueBanner
            visible: composer.hasQueued
            Layout.fillWidth: true
            Layout.preferredHeight: queueList.contentHeight + 12
            radius: S.DS.rThumb
            color: S.DS.washSubtle

            ListView {
                id: queueList
                anchors.fill: parent
                anchors.margins: 6
                visible: composer.hasQueued
                model: (composer.hasQueued && composer.store) ? composer.store.queuedInputs : null
                interactive: false
                clip: true
                spacing: 4
                cacheBuffer: 160
                boundsBehavior: Flickable.StopAtBounds

                delegate: Item {
                    id: qRow
                    required property string queueId
                    required property string textPreview
                    required property int index
                    property int position: index + 1
                    property int fileCount: 0

                    readonly property string posTag: position <= 1 ? "Next" : ("#" + position)
                    readonly property string fileTag: fileCount > 0 ? (" · " + fileCount + (fileCount === 1 ? " file" : " files")) : ""

                    width: ListView.view ? ListView.view.width : queueBanner.width - 12
                    height: Math.round(32 * Math.max(1.0, S.DS.fontScale))

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 6
                        anchors.rightMargin: 4
                        spacing: 8

                        S.TText {
                            text: qRow.posTag + qRow.fileTag
                            role: "meta"
                            size: 13
                            wght: 520
                            tabular: true
                            ink: "meta"
                        }

                        S.TText {
                            Layout.fillWidth: true
                            text: qRow.textPreview
                            textFormat: Text.PlainText
                            role: "row"
                            size: 13
                            wght: 440
                            ink: "main"
                            elide: Text.ElideRight
                        }

                        S.TButton {
                            variant: "word"
                            compact: true
                            text: "Edit"
                            onClicked: {
                                let restoredText = String(qRow.textPreview ?? "");
                                let restoredAtts = [];
                                if (composer.store && typeof composer.store.popQueuedForEdit === "function") {
                                    const popped = composer.store.popQueuedForEdit(qRow.queueId);
                                    if (popped && typeof popped === "object") {
                                        if (String(popped.text ?? "").length > 0)
                                            restoredText = String(popped.text);
                                        if (Array.isArray(popped.attachments))
                                            restoredAtts = popped.attachments;
                                    }
                                } else if (composer.store) {
                                    composer.store.cancelQueued(qRow.queueId);
                                }
                                if (restoredText.length > 0) {
                                    const curDraft = inputArea.text.trim();
                                    composer._applyingHistory = true;
                                    inputArea.text = curDraft.length > 0
                                        ? (curDraft + "\n" + restoredText)
                                        : restoredText;
                                    inputArea.cursorPosition = inputArea.text.length;
                                    composer._applyingHistory = false;
                                }
                                if (restoredAtts.length > 0) {
                                    for (let ai = 0; ai < restoredAtts.length; ai++) {
                                        const it = restoredAtts[ai];
                                        if (it && it.name && it.uri)
                                            composer.addAttachedItem(it.name, it.uri, Boolean(it.isImage), Boolean(it.isDir));
                                    }
                                }
                                composer.focusInput();
                            }
                        }

                        S.TButton {
                            variant: "elevated"
                            compact: true
                            text: "Stop & send"
                            onClicked: {
                                if (composer.store)
                                    composer.store.sendQueuedNow(qRow.queueId);
                            }
                        }

                        S.TButton {
                            variant: "word"
                            compact: true
                            text: "Remove"
                            onClicked: {
                                if (composer.store)
                                    composer.store.cancelQueued(qRow.queueId);
                            }
                        }
                    }
                }
            }
        }

        // Borderless luminous Stratum composer well (Tacit 1.3.1 — zero 1px outline).
        Rectangle {
            id: boxFrame
            Layout.fillWidth: true
            Layout.preferredHeight: Math.max(88, wellCol.implicitHeight + 16)
            implicitHeight: Layout.preferredHeight
            radius: 14
            color: composer.draggingFiles
                ? Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.16)
                : inputArea.activeFocus
                    ? S.DS.washSubtle
                    : wellHover.hovered
                        ? S.DS.washHover
                        : S.DS.washTray
            border.width: 0
            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }

            S.TFocusRing {
                shown: inputArea.activeFocus && S.DS.keyboardNavActive
                corner: 14
            }

            HoverHandler { id: wellHover }

            DropArea {
                anchors.fill: parent
                onEntered: drag => {
                    if (drag.hasUrls) {
                        composer.draggingFiles = true;
                        drag.accept(Qt.CopyAction);
                    }
                }
                onExited: composer.draggingFiles = false
                onDropped: drop => {
                    composer.draggingFiles = false;
                    if (!drop.hasUrls)
                        return;
                    for (let i = 0; i < drop.urls.length; i++) {
                        const raw = String(drop.urls[i] ?? "").trim();
                        if (raw.length === 0)
                            continue;
                        if (/^https?:\/\//i.test(raw)) {
                            const cur = inputArea.text;
                            const sep = (cur.length > 0 && !/\s$/.test(cur)) ? " " : "";
                            inputArea.insert(inputArea.cursorPosition, sep + raw);
                            continue;
                        }
                        let cleaned = raw.replace(/^file:\/\//i, "");
                        try { cleaned = decodeURIComponent(cleaned); } catch (e) {}
                        const base = cleaned.split("/").filter(s => s.length > 0).pop() || cleaned;
                        const uri = cleaned.startsWith("/") ? ("file://" + cleaned) : raw;
                        composer.addAttachedItem(base, uri, /\.(png|jpe?g|webp|gif|bmp|avif)$/i.test(base));
                    }
                    inputArea.forceActiveFocus();
                }
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.IBeamCursor
                onPressed: mouse => {
                    S.DS.markPointer();
                    composer.openPopover = "";
                    inputArea.forceActiveFocus();
                    mouse.accepted = false;
                }
            }

            ColumnLayout {
                id: wellCol
                anchors {
                    left: parent.left
                    right: parent.right
                    top: parent.top
                    leftMargin: 14
                    rightMargin: 10
                    topMargin: 10
                }
                spacing: 6

                // Worker scope + attached file LocusChips
                Flow {
                    visible: composer.hasScope || composer.attachedFiles.length > 0
                    Layout.fillWidth: true
                    spacing: 6

                    S.LocusChip {
                        id: scopeChip
                        visible: composer.hasScope
                        glyph: "target"
                        label: composer.store ? composer.store.scopedWorkerLabel : ""
                        clearable: true
                        onCleared: {
                            if (composer.store)
                                composer.store.clearScope();
                            Qt.callLater(composer.focusInput);
                        }
                    }

                    Repeater {
                        model: composer.attachedFiles
                        delegate: S.LocusChip {
                            required property var modelData
                            required property int index
                            glyph: modelData.isDir ? "folder" : (modelData.isImage ? "image" : "description")
                            label: String(modelData.name ?? "")
                            clearable: true
                            maxWidth: Math.min(240, Math.max(160, wellCol.width))
                            onClicked: {
                                const uri = String(modelData.uri ?? "").trim();
                                const cleanPath = uri.replace(/^file:\/\//i, "");
                                if (modelData.isDir && cleanPath.length > 0 && composer.store && typeof composer.store.openPanelFiles === "function") {
                                    composer.store.openPanelFiles(cleanPath, String(modelData.name ?? "Files"));
                                } else if (uri.length > 0 && composer.store && typeof composer.store.peekObject === "function") {
                                    composer.store.peekObject({
                                        uri: uri,
                                        display_name: String(modelData.name ?? "Preview")
                                    });
                                }
                            }
                            onCleared: composer.removeAttachedAndFocus(index)
                        }
                    }
                }

                // Auto-growing multi-line TextArea with native placeholder (zero caret/placeholder collision)
                Flickable {
                    id: inputFlick
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.max(34, Math.min(144, Math.ceil(inputArea.contentHeight) + 6))
                    contentWidth: width
                    contentHeight: inputArea.contentHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: StyledScrollBar {}

                    TextArea {
                        id: inputArea
                        width: inputFlick.width
                        height: Math.max(inputFlick.height, contentHeight)
                        leftPadding: 2
                        rightPadding: 6
                        topPadding: 2
                        bottomPadding: 2
                        background: null
                        color: S.DS.inkMain
                        placeholderText: composer.resolvedPlaceholder
                        placeholderTextColor: S.DS.inkMeta
                        selectionColor: Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.28)
                        selectedTextColor: S.DS.inkMain
                        renderType: Text.NativeRendering
                        font.family: S.DS.fontMain
                        font.pixelSize: Math.max(13, Math.round(14 * S.DS.fontScale))
                        font.hintingPreference: Font.PreferNoHinting
                        wrapMode: TextEdit.Wrap
                        selectByMouse: true
                        activeFocusOnTab: visible || activeFocus
                        Accessible.role: Accessible.EditableText
                        Accessible.name: composer.resolvedPlaceholder

                        onTextChanged: {
                            if (!composer._applyingHistory && composer._historyIdx >= 0) {
                                composer._historyIdx = -1;
                                composer._historySavedDraft = "";
                            }
                            if (text.length > 0 && composer.resolvedHint.length > 0)
                                composer.clearHints();
                            composer._detectMentionToken();
                        }

                        onCursorPositionChanged: {
                            if (composer._mentionTokenStart >= 0)
                                composer._detectMentionToken();
                        }

                        onActiveFocusChanged: {
                            if (activeFocus && composer.openPopover.length > 0 && composer.openPopover !== "attach")
                                composer.openPopover = "";
                        }

                        Keys.onPressed: event => {
                            if (event.matches(StandardKey.Paste)) {
                                composer._handlePaste();
                                event.accepted = true;
                                return;
                            }
                            if (composer.hasActiveQuestionCard && inputArea.text.length === 0 && composer.attachedFiles.length === 0
                                    && (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) === 0) {
                                if (/^[1-9]$/.test(event.text)) {
                                    const digit = Number(event.text);
                                    const optCount = composer._activeQuestionOptionCount();
                                    if (optCount < 0 || (optCount > 0 && digit <= optCount)) {
                                        if (!event.isAutoRepeat)
                                            composer.cardKeyPressed(digit);
                                        event.accepted = true;
                                        return;
                                    }
                                }
                            }
                            event.accepted = false;
                        }

                        Keys.onUpPressed: event => {
                            if (composer.openPopover === "attach" && composer._mentionTokenStart >= 0) {
                                const total = composer.filteredAttachChoices.length + 2;
                                if (total > 0) {
                                    composer._mentionSelectedIdx = (composer._mentionSelectedIdx - 1 + total) % total;
                                    event.accepted = true;
                                    return;
                                }
                            }
                            if (composer._sentHistory.length > 0 && (composer._historyIdx >= 0 || composer._cursorOnFirstLine())) {
                                let nextIdx = composer._historyIdx;
                                if (nextIdx < 0) {
                                    composer._historySavedDraft = inputArea.text;
                                    nextIdx = composer._sentHistory.length - 1;
                                } else {
                                    nextIdx = Math.max(0, nextIdx - 1);
                                }
                                composer._applyingHistory = true;
                                composer._historyIdx = nextIdx;
                                inputArea.text = composer._sentHistory[nextIdx];
                                inputArea.cursorPosition = inputArea.text.length;
                                composer._applyingHistory = false;
                                event.accepted = true;
                                return;
                            }
                            event.accepted = false;
                        }

                        Keys.onDownPressed: event => {
                            if (composer.openPopover === "attach" && composer._mentionTokenStart >= 0) {
                                const total = composer.filteredAttachChoices.length + 2;
                                if (total > 0) {
                                    composer._mentionSelectedIdx = (composer._mentionSelectedIdx + 1) % total;
                                    event.accepted = true;
                                    return;
                                }
                            }
                            if (composer._historyIdx >= 0 && composer._cursorOnLastLine()) {
                                composer._applyingHistory = true;
                                if (composer._historyIdx < composer._sentHistory.length - 1) {
                                    composer._historyIdx = composer._historyIdx + 1;
                                    inputArea.text = composer._sentHistory[composer._historyIdx];
                                } else {
                                    composer._historyIdx = -1;
                                    inputArea.text = composer._historySavedDraft;
                                    composer._historySavedDraft = "";
                                }
                                inputArea.cursorPosition = inputArea.text.length;
                                composer._applyingHistory = false;
                                event.accepted = true;
                                return;
                            }
                            event.accepted = false;
                        }

                        function _handleEnterKey(event) {
                            if (event.modifiers & Qt.ShiftModifier) {
                                event.accepted = false;
                                return;
                            }
                            if (composer.openPopover === "attach" && composer._mentionTokenStart >= 0) {
                                const choices = composer.filteredAttachChoices;
                                const idx = composer._mentionSelectedIdx;
                                if (idx >= 0 && idx < choices.length) {
                                    composer.selectAttachChoice(choices[idx]);
                                } else if (idx === choices.length) {
                                    composer.stripTrailingAtToken();
                                    composer.openPopover = "";
                                    if (composer.store && typeof composer.store.requestFilePicker === "function")
                                        composer.store.requestFilePicker();
                                } else {
                                    composer.triggerPointAtScreen();
                                }
                                event.accepted = true;
                                return;
                            }
                            if (composer.hasActiveCard && inputArea.text.trim().length === 0 && composer.attachedFiles.length === 0) {
                                if (!event.isAutoRepeat)
                                    composer.cardKeyPressed("enter");
                                event.accepted = true;
                                return;
                            }
                            event.accepted = true;
                            composer.submit();
                        }

                        Keys.onTabPressed: event => {
                            S.DS.keyboardNavActive = true;
                            const next = inputArea.nextItemInFocusChain(true);
                            if (next)
                                next.forceActiveFocus(Qt.TabFocusReason);
                            event.accepted = true;
                        }

                        Keys.onBacktabPressed: event => {
                            S.DS.keyboardNavActive = true;
                            const prev = inputArea.nextItemInFocusChain(false);
                            if (prev)
                                prev.forceActiveFocus(Qt.BacktabFocusReason);
                            event.accepted = true;
                        }

                        Keys.onReturnPressed: event => inputArea._handleEnterKey(event)
                        Keys.onEnterPressed: event => inputArea._handleEnterKey(event)

                        Keys.onEscapePressed: event => {
                            if (composer.openPopover.length > 0) {
                                composer.closePopover();
                                event.accepted = true;
                            } else if (composer.hasActiveCard && !composer.hasDraft) {
                                if (!event.isAutoRepeat)
                                    composer.cardKeyPressed("esc");
                                event.accepted = true;
                            } else {
                                event.accepted = false;
                            }
                        }
                    }
                }

                S.TText {
                    visible: composer.resolvedHint.length > 0
                    Layout.fillWidth: true
                    text: composer.resolvedHint
                    textFormat: Text.PlainText
                    role: "meta"
                    size: 13
                    wght: 440
                    ink: "meta"
                    wrapMode: Text.WordWrap
                }

                // Calm Stratum composer toolbar with exact loop-free width measurement:
                // Folder -> Agent/Account -> Model · Effort -> Permissions -> Attach (files + screen) -> [spacer] -> Urgent limits -> Mic -> Send/Stop
                RowLayout {
                    id: toolsRow
                    // Pin strictly to the composer box's actual inner width (leftMargin 14 + rightMargin 10 = 24),
                    // preventing Qt ColumnLayout from expanding toolsRow past composer.width on narrow screens.
                    readonly property real availableW: Math.max(0, composer.width - 24)
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.maximumWidth: toolsRow.availableW
                    Layout.preferredHeight: 30
                    spacing: toolsRow.tinyBar ? 2 : 4

                    TextMetrics { id: limitMetrics; font: limitText.font; text: composer.limitShortText }
                    TextMetrics {
                        id: stopMetrics
                        font.family: S.DS.fontMain
                        font.pixelSize: Math.max(13, Math.round(13 * S.DS.fontScale))
                        text: "Stop"
                    }
                    readonly property real stopBtnFullW: Math.ceil(stopMetrics.advanceWidth + 42)

                    readonly property bool showInlineStop: composer.isWorking && (composer.hasDraft || composer.hasActiveCard)
                    readonly property bool showLimitWarning: composer.limitShortText.length > 0
                        && (Limits.limited(composer.limitsNow) || (Limits.worst(composer.limitsNow)?.used ?? 0) >= 0.8)

                    // Exact loop-free natural width of all visible items (including Mic, urgent Limits, scaled Stop pill, spacer gaps, and Send button)
                    readonly property real naturalW: {
                        let w = 0, n = 0;
                        const add = (vis, px) => { if (vis) { w += px; n++; } };
                        add(true, folderChip.fullW);
                        add(true, agentChip.fullW);
                        add(runChip.visible, runChip.fullW);
                        add(true, modeChip.fullW);
                        add(true, attachChip.fullW);
                        add(toolsRow.showLimitWarning, Math.ceil(limitMetrics.advanceWidth) + 8);
                        add(composer.voiceAvailable, micChip.bareW);
                        add(toolsRow.showInlineStop, toolsRow.stopBtnFullW);
                        add(true, sendBtnWrap.btnSize);
                        // RowLayout adds spacing on both sides of the flexible spacer item (n gaps total)
                        return w + 4 * n + 4;
                    }
                    readonly property real over: toolsRow.availableW > 0 ? (toolsRow.naturalW - toolsRow.availableW) : 0
                    readonly property real s1Attach: Math.max(0, attachChip.fullW - attachChip.bareW)
                    readonly property real s2Folder: Math.max(0, folderChip.fullW - folderChip.bareW)
                    readonly property real s3Mode: Math.max(0, modeChip.fullW - modeChip.compactW)
                    readonly property real s4RunAgent: (runChip.visible ? Math.max(0, runChip.fullW - runChip.compactW) : 0)
                        + Math.max(0, agentChip.fullW - agentChip.compactW)
                    readonly property real s5Narrow: Math.max(0, agentChip.compactW - agentChip.bareW)
                        + Math.max(0, modeChip.compactW - modeChip.bareW)
                        + (toolsRow.showLimitWarning ? Math.ceil(limitMetrics.advanceWidth) + 12 : 0)
                    readonly property int tight: toolsRow.over <= 0 ? 0
                        : toolsRow.over <= s1Attach ? 1
                        : toolsRow.over <= s1Attach + s2Folder ? 2
                        : toolsRow.over <= s1Attach + s2Folder + s3Mode ? 3
                        : toolsRow.over <= s1Attach + s2Folder + s3Mode + s4RunAgent ? 4
                        : toolsRow.over <= s1Attach + s2Folder + s3Mode + s4RunAgent + s5Narrow ? 5 : 6
                    readonly property bool tinyBar: toolsRow.tight >= 6

                    ComposerChip {
                        id: folderChip
                        glyph: "folder"
                        label: composer.folderLabel
                        bare: toolsRow.tight >= 2
                        maxW: 112
                        tip: "Working folder: " + ((composer.store && composer.store.workingDir) ? composer.store.workingDir : "Home")
                        onClicked: {
                            composer.openPopover = "";
                            if (composer.store)
                                composer.store.folderPickerRequested();
                        }
                    }

                    ComposerChip {
                        id: agentChip
                        glyph: composer.activeAgentId.length > 0 ? H.glyph(composer.activeAgentId) : "smart_toy"
                        label: composer.activeAgentLabel
                        compactLabel: composer.agentShortLabel
                        useCompact: toolsRow.tight >= 4
                        drop: true
                        dot: composer.needsStep
                        bare: toolsRow.tight >= 5
                        maxW: 168
                        tip: composer.needsStep
                            ? (composer.activeAgentLabel + " needs setup")
                            : "Assistant and account"
                        on: composer.openPopover === "agent"
                        onClicked: composer._togglePopover("agent")
                    }

                    ComposerChip {
                        id: runChip
                        visible: composer.runChipLabel.length > 0
                        glyph: "tune"
                        label: composer.runChipLabel
                        compactLabel: composer.activeModelLabel
                        useCompact: toolsRow.tight >= 4
                        drop: true
                        bare: toolsRow.tight >= 6
                        maxW: 204
                        tip: "Model and depth (Alt+P)"
                        on: composer.openPopover === "run"
                        onClicked: composer._togglePopover("run")
                    }

                    ComposerChip {
                        id: modeChip
                        glyph: composer.modeChipGlyph
                        label: composer.modeChipFullLabel
                        compactLabel: composer.modeChipShortLabel
                        useCompact: toolsRow.tight >= 3
                        drop: true
                        accent: composer.activePermMode === "plan"
                        bare: toolsRow.tight >= 5
                        maxW: 160
                        tip: composer.modeChipFullLabel + ": " + composer.modeAboutOf(composer.activePermMode)
                        on: composer.openPopover === "mode"
                        onClicked: composer._togglePopover("mode")
                    }

                    ComposerChip {
                        id: attachChip
                        glyph: "attach_file"
                        label: "Attach"
                        bare: toolsRow.tight >= 1
                        tip: "Attach files or select a screen region"
                        on: composer.openPopover === "attach"
                        onClicked: composer._togglePopover("attach")
                    }

                    Item { Layout.fillWidth: true }

                    S.TText {
                        id: limitText
                        visible: toolsRow.showLimitWarning && toolsRow.tight < 5
                        Layout.alignment: Qt.AlignVCenter
                        Layout.rightMargin: 4
                        text: composer.limitShortText
                        role: "meta"
                        size: 13
                        tabular: true
                        ink: "attention"
                        MouseArea { id: limitMa; anchors { fill: parent; margins: -4 } hoverEnabled: true }
                        S.TTooltip { text: Limits.line(composer.limitsNow); hovered: limitMa.containsMouse }
                    }

                    ComposerChip {
                        id: micChip
                        visible: composer.voiceAvailable
                        glyph: composer.voiceActive ? "graphic_eq" : "mic"
                        label: ""
                        bare: true
                        on: composer.voiceActive
                        tip: composer.voiceActive ? "Stop voice input" : "Voice input"
                        onClicked: {
                            composer.openPopover = "";
                            composer.voiceRequested();
                            if (!flowProbe.running)
                                flowProbe.running = true;
                            if (composer.resolvedDictation && Boolean(composer.resolvedDictation.connected) && typeof composer.resolvedDictation.press === "function") {
                                composer._flowVoiceActive = false;
                                composer.clearHints();
                                composer.resolvedDictation.press();
                            } else if (composer._canDictateFlow) {
                                composer._flowVoiceActive = !composer._flowVoiceActive;
                                composer.clearHints();
                                inputArea.forceActiveFocus();
                                Quickshell.execDetached(["qs", "-p", Directories.shellFile, "ipc", "call", "dictation", "toggle"]);
                            }
                        }
                    }

                    // Compact Stop chip while working with an active draft or pending card (otherwise circular button morphs to Stop)
                    S.TButton {
                        visible: toolsRow.showInlineStop
                        variant: "subtle"
                        compact: true
                        icon: "stop"
                        text: toolsRow.tinyBar ? "" : "Stop"
                        tooltip: "Stop working (Esc)"
                        onClicked: composer.stopWork()
                    }

                    // Single circular Send / Stop morphing button (identical to Projects' Composer.qml)
                    Item {
                        id: sendBtnWrap
                        objectName: "composerSendWrap"
                        readonly property bool morphToStop: composer.isWorking && !composer.hasDraft && !composer.hasActiveCard
                        readonly property bool ready: morphToStop || composer.hasDraft
                        readonly property int btnSize: Math.max(30, Math.round(30 * S.DS.fontScale))
                        Layout.preferredWidth: sendBtnWrap.btnSize
                        Layout.preferredHeight: sendBtnWrap.btnSize
                        activeFocusOnTab: sendBtnWrap.ready || sendBtnWrap.activeFocus
                        Accessible.role: Accessible.Button
                        Accessible.name: morphToStop ? "Stop" : (composer.isWorking ? "Queue note" : "Send")
                        scale: (sendMa.pressed && sendBtnWrap.ready) ? 0.97 : 1.0
                        Behavior on scale {
                            NumberAnimation {
                                duration: sendMa.pressed ? 0 : S.DS.dur(S.DS.msPress)
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: S.DS.easeArrive
                            }
                        }

                        Keys.onReturnPressed: event => {
                            if (sendBtnWrap.ready) {
                                sendBtnWrap.morphToStop ? composer.stopWork() : composer.submit();
                                event.accepted = true;
                            }
                        }
                        Keys.onEnterPressed: event => {
                            if (sendBtnWrap.ready) {
                                sendBtnWrap.morphToStop ? composer.stopWork() : composer.submit();
                                event.accepted = true;
                            }
                        }
                        Keys.onPressed: event => {
                            if (event.key === Qt.Key_Space && sendBtnWrap.ready) {
                                sendBtnWrap.morphToStop ? composer.stopWork() : composer.submit();
                                event.accepted = true;
                            }
                        }

                        S.TFocusRing {
                            shown: sendBtnWrap.activeFocus && S.DS.keyboardNavActive
                            corner: Math.round(sendBtnWrap.btnSize * 0.5)
                        }

                        Rectangle {
                            anchors.fill: parent
                            radius: Math.round(sendBtnWrap.btnSize * 0.5)
                            color: sendBtnWrap.ready
                                ? (sendMa.pressed ? Qt.darker(S.DS.accent, 1.08) : (sendMa.containsMouse ? Qt.lighter(S.DS.accent, 1.05) : S.DS.accent))
                                : S.DS.washSubtle
                            Behavior on color { enabled: !sendMa.pressed; ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                        }

                        S.TGlyph {
                            anchors.centerIn: parent
                            text: sendBtnWrap.morphToStop ? "stop" : "arrow_upward"
                            filled: sendBtnWrap.morphToStop
                            size: 16
                            ink: sendBtnWrap.ready ? "onAccent" : "sec"
                        }

                        S.TTooltip {
                            text: sendBtnWrap.morphToStop ? "Stop (Esc)" : (composer.isWorking ? "Queue next note (Enter)" : "Send (Enter)")
                            hovered: sendMa.containsMouse && !sendMa.pressed && sendBtnWrap.ready
                        }

                        MouseArea {
                            id: sendMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: sendBtnWrap.ready ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onPressed: S.DS.markPointer()
                            onClicked: {
                                if (sendBtnWrap.morphToStop)
                                    composer.stopWork();
                                else if (sendBtnWrap.ready)
                                    composer.submit();
                            }
                        }
                    }
                }
            }
        }
    }
}
