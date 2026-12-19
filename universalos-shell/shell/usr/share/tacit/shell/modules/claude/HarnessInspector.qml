import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common.functions
import qs.modules.stratum as S
import "Harness.js" as H

/**
 * Three distinct, harness-intentional right-panel inspectors sharing Tacit OS's borderless Stratum language:
 *  - Codex: Sandbox boundary selector (Read-only | Workspace write), writable roots, honest approval posture,
 *    catalog Skills shelf, and derived/live Checks.
 *  - OpenCode: Build | Plan header switch, real Provider / Model + Variant + honest Edits/Shell rules,
 *    clickable Helpers, and Checks.
 *  - Pi: Real alive/idle state + provider/model from host.live, honest pi-gate approvals, catalog Thinking
 *    levels, derived activity timeline, and Checks.
 *
 * Ground-truth rule: ZERO fabricated model names, providers, or status dots. Every displayed fact comes from
 * `host.live[sessionId]`, `AccountsModel.catalogs`, `runtime`, or `runtime._items`.
 */
Column {
    id: root
    property var host: null
    property string sessionId: ""
    property var runtime: ({})
    property string tool: ""
    property string cwd: ""
    property var subagents: []
    property bool canReview: true
    signal reviewRequested()
    signal openAgent(string id)

    readonly property bool canControl: !!root.host && !!root.host.connected && root.sessionId.length > 0

    function sendMode(modeVal) {
        if (!root.canControl) return false;
        root.host.request({ op: "mode", id: root.sessionId, mode: modeVal });
        return true;
    }
    function sendEffort(effortVal) {
        if (!root.canControl) return false;
        root.host.request({ op: "effort", id: root.sessionId, effort: effortVal });
        return true;
    }

    function shortPath(p) {
        const s = String(p ?? "");
        const home = Quickshell.env("HOME") || "";
        return home.length && (s === home || s.startsWith(home + "/")) ? "~" + s.slice(home.length) : s;
    }

    // Lightweight direct catalog fetch for real Codex skills & per-model effort/reasoning/thinking levels
    // (avoids instantiating a duplicate AccountsModel component on the parse hot path)
    property var catCache: ({})
    property var catAsked: ({})
    function fetchCatalog() {
        if (!root.visible || !root.host || !root.host.connected) return;
        if (!(root.isCodex || root.isOpenCode || root.isPi)) return;
        if (!(root.host.features ?? []).includes("accounts")) return;
        const k = `${root.kind}|${root.cwd}`;
        if (root.catAsked[k]) return;
        const asked = Object.assign({}, root.catAsked);
        asked[k] = true;
        root.catAsked = asked;
        const req = { op: "catalog", agent: root.kind };
        if (root.cwd.length) req.cwd = root.cwd;
        root.host.request(req, r => {
            if (r && r.ev === "catalog") {
                const next = Object.assign({}, root.catCache);
                next[k] = r;
                root.catCache = next;
            } else {
                const retry = Object.assign({}, root.catAsked);
                delete retry[k];
                root.catAsked = retry;
            }
        });
    }
    onKindChanged: Qt.callLater(root.fetchCatalog)
    onCwdChanged: Qt.callLater(root.fetchCatalog)
    onVisibleChanged: if (root.visible) Qt.callLater(root.fetchCatalog)
    Connections {
        target: root.host
        ignoreUnknownSignals: true
        function onConnectedChanged() {
            if (root.host?.connected) { root.catAsked = ({}); Qt.callLater(root.fetchCatalog); }
        }
    }

    readonly property var rt: root.runtime ?? ({})
    readonly property string kind: root.tool || root.rt.tool || ""
    readonly property bool isCodex: root.kind === "codex"
    readonly property bool isOpenCode: root.kind === "opencode"
    readonly property bool isPi: root.kind === "pi"

    // Real live session metadata from agent-host (`host.live[sessionId]`)
    readonly property var liveSess: (root.host?.live && root.sessionId.length) ? (root.host.live[root.sessionId] ?? null) : null
    readonly property var caps: root.rt._caps ?? root.liveSess?.caps ?? root.host?.agents?.[root.kind]?.caps ?? null
    readonly property var sessionItems: root.rt._items ?? []

    // Real catalog lookup for current harness + model
    readonly property string catKey: `${root.kind}|${root.cwd}`
    readonly property var cat: root.catCache[root.catKey] ?? null
    readonly property var catModels: root.cat?.models ?? []

    // Real model and provider (zero fabricated fallbacks)
    readonly property string rawModel: String(root.rt.model || root.liveSess?.model || "")
    readonly property var splitMod: H.splitModel(root.rawModel)
    readonly property string liveProvider: String(root.rt.provider || root.splitMod.provider || "")
    readonly property string liveProviderName: H.providerName(root.liveProvider)
    readonly property string modelDisplay: {
        const shortM = String(root.rt.shortModel ?? "").trim();
        if (shortM.length) return shortM;
        const m = String(root.splitMod.model || root.rawModel).trim();
        return m;
    }
    readonly property var currentModelRow: {
        if (!root.rawModel.length || !root.catModels.length) return null;
        const id = root.rawModel, bare = root.splitMod.model;
        return root.catModels.find(m => m && (m.id === id || m.id === bare || (bare.length && String(m.id ?? "").endsWith("/" + bare)))) ?? null;
    }
    readonly property var modelEfforts: root.currentModelRow?.efforts ?? []

    // Real stats, commands, and activity derived from `runtime` or live `sessionItems`
    readonly property var derivedFromItems: {
        let reads = 0, edits = 0, failed = 0;
        const cmds = [], acts = [];
        for (const it of root.sessionItems) {
            if (!it || it.kind !== "tool") continue;
            const t = String(it.tool ?? "");
            if (["Read", "Grep", "Glob", "LS", "ViewFile", "FindByName"].includes(t)) {
                reads++;
                const label = String(it.files?.[0]?.path ?? it.summary ?? it.desc ?? "").trim();
                if (label.length) acts.push({ kind: "read", label: root.shortPath(label), meta: "" });
            } else if (["Edit", "MultiEdit", "Write", "NotebookEdit", "apply_patch"].includes(t)) {
                edits++;
                const label = String(it.files?.[0]?.path ?? it.summary ?? it.desc ?? "").trim();
                if (label.length) acts.push({ kind: "edit", label: root.shortPath(label), meta: "edited" });
            } else if (t === "Bash" || t === "Shell" || t === "commandExecution") {
                const isErr = it.error === true;
                if (isErr) failed++;
                const st = isErr ? "failed" : (it.result !== undefined && it.result !== null) ? "passed" : "running";
                const rawOut = typeof it.result === "string" ? it.result.trim() : "";
                cmds.push({
                    summary: String(it.desc || it.summary || "Command").trim(),
                    status: st,
                    duration: "",
                    output: rawOut.split("\n").slice(0, 6).join("\n")
                });
            }
        }
        return { stats: { reads, edits, failed }, commands: cmds.slice(-12), activity: acts.slice(-12) };
    }
    readonly property var stats: (root.rt.stats && (root.rt.stats.reads !== undefined || root.rt.stats.edits !== undefined))
        ? root.rt.stats : root.derivedFromItems.stats
    readonly property var commands: (root.rt.commands && root.rt.commands.length > 0)
        ? root.rt.commands : root.derivedFromItems.commands
    readonly property var activity: (root.rt.activity && root.rt.activity.length > 0)
        ? root.rt.activity : root.derivedFromItems.activity
    readonly property var skills: {
        if (root.rt.skills && root.rt.skills.length > 0) return root.rt.skills;
        if (!root.isCodex || !root.cat) return [];
        return (root.cat.commands ?? []).map(c => typeof c === "string" ? c : String(c?.name ?? "")).filter(s => s.length > 0);
    }

    readonly property bool piAlive: Boolean(root.liveSess?.alive)
    readonly property color riskWash: Qt.rgba(Qt.color(S.DS.risk).r, Qt.color(S.DS.risk).g, Qt.color(S.DS.risk).b, 0.10)
    readonly property color riskHover: Qt.rgba(Qt.color(S.DS.risk).r, Qt.color(S.DS.risk).g, Qt.color(S.DS.risk).b, 0.14)

    // Optimistic state synced with real backend `mode` / `effort` ops; cleared when session or live values change
    property string pickedMode: ""
    property string pickedEffort: ""
    readonly property string reportedMode: String(root.liveSess?.mode ?? "")
    readonly property string hostEffort: String(root.liveSess?.effort ?? "").toLowerCase()
    readonly property string rtEffort: String(root.rt.effort ?? "").toLowerCase()
    readonly property string liveEffort: root.hostEffort || root.rtEffort
    onSessionIdChanged: {
        root.pickedMode = "";
        root.pickedEffort = "";
    }
    onReportedModeChanged: root.pickedMode = ""
    onHostEffortChanged: root.pickedEffort = ""
    onRtEffortChanged: root.pickedEffort = ""
    readonly property string liveMode: root.pickedMode || root.reportedMode

    // Codex sandbox & approval
    readonly property string activeSandbox: {
        if (root.liveMode === "plan") return "Read-only";
        if (root.liveMode === "acceptEdits" || root.liveMode === "manual" || root.liveMode === "default" || root.liveMode === "auto")
            return "Workspace write";
        const lbl = H.sandboxLabel(root.rt.sandbox);
        return lbl === "Read-only" ? "Read-only" : "Workspace write";
    }
    readonly property string activeCodexApproval: {
        if (root.liveMode === "auto") return "Auto review";
        if (root.liveMode === "manual" || root.liveMode === "default") return "Ask untrusted";
        if (root.liveMode === "acceptEdits" || root.liveMode === "plan") return "Ask on request";
        return H.approvalLabel(root.rt.approval, root.rt.reviewer);
    }
    readonly property var codexEfforts: root.modelEfforts.length > 0
        ? root.modelEfforts
        : (root.cat ? [] : (root.liveEffort.length ? [root.liveEffort] : []))
    readonly property string activeCodexEffort: root.pickedEffort || root.liveEffort || (root.codexEfforts[0] ?? "")

    // OpenCode Build/Plan + honest static Shell: Ask
    readonly property string activeOcMode: root.liveMode === "plan" ? "plan"
        : (root.liveMode.length > 0 ? "build" : ((root.rt.agentMode ?? "build") === "plan" ? "plan" : "build"))
    readonly property string activeOcEdits: root.activeOcMode === "plan" ? "Denied"
        : (root.liveMode === "manual" || root.liveMode === "default") ? "Ask" : "Auto"
    readonly property var ocEfforts: root.modelEfforts.length > 0
        ? root.modelEfforts
        : (root.cat ? [] : (root.liveEffort.length ? [root.liveEffort] : []))
    readonly property string activeOcEffort: root.pickedEffort || root.liveEffort || (root.ocEfforts[0] ?? "")

    // Pi honest gate (`pi-gate.ts`: plan blocks edits, manual asks all, acceptEdits/auto allow edits & ask shell, bypassPermissions skips all)
    readonly property var piModes: {
        const base = ["plan", "manual", "acceptEdits"];
        if ((root.caps?.modes ?? []).includes("bypassPermissions")) base.push("bypassPermissions");
        return base;
    }
    readonly property string activePiGate: {
        if (root.liveMode === "plan") return "Plan (read-only)";
        if (root.liveMode === "bypassPermissions") return "Full access";
        if (root.liveMode === "acceptEdits" || root.liveMode === "auto") return "Edits auto · Ask shell";
        if (root.liveMode === "manual" || root.liveMode === "default") return "Ask all";
        return "Ask all";
    }
    readonly property var piEfforts: root.modelEfforts.length > 0
        ? root.modelEfforts
        : (root.cat ? [] : ["off", "minimal", "low", "medium", "high", "xhigh", "max"])
    readonly property string activeThinking: root.pickedEffort || root.liveEffort || ""

    function capWord(s) {
        const t = String(s ?? "");
        if (t === "xhigh") return "Extra high";
        return t.length ? t.charAt(0).toUpperCase() + t.slice(1) : "";
    }
    function cycleEffort(cur, opts) {
        if (!opts || !opts.length) return cur;
        const i = opts.indexOf(cur);
        return opts[(i + 1) % opts.length];
    }

    property var expandedCmds: ({})
    function isCmdOpen(idx, st) {
        if (root.expandedCmds[idx] !== undefined) return root.expandedCmds[idx];
        return st === "failed";
    }
    function toggleCmd(idx, st) {
        const next = Object.assign({}, root.expandedCmds);
        next[idx] = !root.isCmdOpen(idx, st);
        root.expandedCmds = next;
    }

    spacing: 12

    // ═══════════════════════════════════════════════════════════════════════════
    // 1. CODEX — Sandbox Boundary, Loaded Skills, & Checks
    // ═══════════════════════════════════════════════════════════════════════════
    Column {
        visible: root.isCodex
        width: parent.width
        spacing: 14

        Column {
            width: parent.width
            topPadding: 4
            spacing: 4
            RowLayout {
                width: parent.width
                spacing: 8
                S.TGlyph { text: H.glyph("codex"); size: 18; ink: "accent" }
                S.TText {
                    text: "Workspace"
                    role: "section"
                    size: 18
                    wght: 580
                    ink: "main"
                    Layout.fillWidth: true
                }
                Item {
                    id: cxEffBtn
                    visible: root.codexEfforts.length > 0 || root.activeCodexEffort.length > 0
                    readonly property bool canCycle: root.canControl && root.codexEfforts.length > 1
                    implicitWidth: cxEffRow.implicitWidth + 16
                    implicitHeight: 26
                    activeFocusOnTab: visible && (canCycle || activeFocus)
                    Accessible.role: Accessible.Button
                    Accessible.name: `Reasoning: ${root.capWord(root.activeCodexEffort)}`

                    function trigger() {
                        if (!cxEffBtn.canCycle) return;
                        const next = root.cycleEffort(root.activeCodexEffort, root.codexEfforts);
                        root.pickedEffort = next;
                        root.sendEffort(next);
                    }

                    Keys.onReturnPressed: event => { cxEffBtn.trigger(); event.accepted = true; }
                    Keys.onEnterPressed: event => { cxEffBtn.trigger(); event.accepted = true; }
                    Keys.onSpacePressed: event => { cxEffBtn.trigger(); event.accepted = true; }

                    Rectangle {
                        anchors.fill: parent
                        radius: S.DS.rPill
                        color: cxEffBtn.canCycle && cxEffArea.pressed ? S.DS.washActive
                             : ((cxEffBtn.canCycle && cxEffArea.containsMouse) || cxEffBtn.activeFocus) ? S.DS.washHover
                             : S.DS.washSubtle
                        Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                    }
                    S.TFocusRing { shown: cxEffBtn.activeFocus; corner: S.DS.rPill }
                    Row {
                        id: cxEffRow
                        anchors.centerIn: parent
                        spacing: 3
                        S.TText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: `Reasoning: ${root.capWord(root.activeCodexEffort)}`
                            role: "meta"
                            size: 13
                            ink: ((cxEffBtn.canCycle && cxEffArea.containsMouse) || cxEffBtn.activeFocus) ? "main" : "sec"
                        }
                        S.TGlyph { visible: cxEffBtn.canCycle; anchors.verticalCenter: parent.verticalCenter; text: "expand_more"; size: 14; ink: "meta" }
                    }
                    MouseArea {
                        id: cxEffArea
                        anchors.fill: parent
                        enabled: cxEffBtn.canCycle
                        hoverEnabled: true
                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onPressed: S.DS.markPointer()
                        onClicked: cxEffBtn.trigger()
                    }
                }
            }
            S.TText {
                width: parent.width
                readonly property int r: root.stats.reads ?? 0
                readonly property int e: root.stats.edits ?? 0
                readonly property string countsStr: (r > 0 || e > 0) ? `${r} ${r === 1 ? "read" : "reads"} · ${e} ${e === 1 ? "edit" : "edits"}` : ""
                text: [root.modelDisplay || "Model not reported", countsStr].filter(s => s.length).join(" · ")
                elide: Text.ElideRight
                role: "meta"
                size: 13
                tabular: true
                ink: "meta"
            }
        }

        // Sandbox boundary selector + writable roots + approval/network posture
        Item {
            width: parent.width
            implicitHeight: cxBox.implicitHeight + 22
            Rectangle {
                anchors.fill: parent
                radius: S.DS.rGroup
                color: S.DS.washTray
            }
            Column {
                id: cxBox
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 11; leftMargin: 12; rightMargin: 12 }
                spacing: 10
                Item {
                    width: parent.width
                    height: 32
                    Rectangle {
                        anchors.fill: parent
                        radius: S.DS.rControl
                        color: S.DS.washWell
                    }
                    RowLayout {
                        anchors { fill: parent; margins: 2 }
                        spacing: 2
                        Repeater {
                            model: ["Read-only", "Workspace write"]
                            Item {
                                id: sbSeg
                                required property string modelData
                                readonly property bool on: root.activeSandbox === sbSeg.modelData
                                Layout.fillWidth: true
                                Layout.preferredWidth: sbLbl.implicitWidth + 16
                                Layout.minimumWidth: 54
                                Layout.fillHeight: true
                                activeFocusOnTab: visible || activeFocus
                                Accessible.role: Accessible.Button
                                Accessible.name: sbSeg.modelData

                                function trigger() {
                                    if (!root.canControl) return;
                                    // Never clobber existing auto/manual approval policy when already in Workspace write
                                    if (sbSeg.modelData === "Workspace write" && root.activeSandbox === "Workspace write") return;
                                    if (sbSeg.modelData === "Read-only" && root.activeSandbox === "Read-only") return;
                                    const nextMode = sbSeg.modelData === "Read-only" ? "plan" : "acceptEdits";
                                    root.pickedMode = nextMode;
                                    root.sendMode(nextMode);
                                }

                                Keys.onReturnPressed: event => { sbSeg.trigger(); event.accepted = true; }
                                Keys.onEnterPressed: event => { sbSeg.trigger(); event.accepted = true; }
                                Keys.onSpacePressed: event => { sbSeg.trigger(); event.accepted = true; }

                                Rectangle {
                                    anchors.fill: parent
                                    radius: S.DS.rControl - 2
                                    color: sbSeg.on ? S.DS.washActive : ((root.canControl && sbArea.containsMouse) || sbSeg.activeFocus ? S.DS.washHover : "transparent")
                                    Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                                }
                                S.TFocusRing { shown: sbSeg.activeFocus; corner: S.DS.rControl - 2; outset: 1 }
                                S.TText {
                                    id: sbLbl
                                    anchors.centerIn: parent
                                    width: Math.min(implicitWidth, Math.max(0, parent.width - 8))
                                    horizontalAlignment: Text.AlignHCenter
                                    elide: Text.ElideRight
                                    text: sbSeg.modelData
                                    role: "meta"
                                    size: 13
                                    wght: sbSeg.on ? 560 : 440
                                    ink: sbSeg.on ? "accent" : ((root.canControl && sbArea.containsMouse) || sbSeg.activeFocus ? "main" : "sec")
                                }
                                MouseArea {
                                    id: sbArea
                                    anchors.fill: parent
                                    enabled: root.canControl
                                    hoverEnabled: true
                                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                    onPressed: S.DS.markPointer()
                                    onClicked: sbSeg.trigger()
                                }
                            }
                        }
                    }
                }
                RowLayout {
                    width: parent.width
                    spacing: 8
                    S.TGlyph { text: "folder"; size: 15; ink: "meta" }
                    S.TText {
                        Layout.fillWidth: true
                        elide: Text.ElideMiddle
                        text: root.rt.sandbox?.writable_roots?.length
                            ? root.rt.sandbox.writable_roots.map(r => root.shortPath(r)).join(", ")
                            : (root.activeSandbox === "Read-only" ? "Read-only folder · edits blocked"
                               : root.cwd.length ? `Editable: ${root.shortPath(root.cwd)}` : "Editable: current folder")
                        role: "meta"
                        size: 13
                        ink: "sec"
                    }
                }
                Flow {
                    width: parent.width
                    spacing: 8
                    Item {
                        id: cxApBtn
                        width: cxApRow.implicitWidth + 14
                        height: 26
                        activeFocusOnTab: visible || activeFocus
                        Accessible.role: Accessible.Button
                        Accessible.name: root.activeCodexApproval

                        function trigger() {
                            if (!root.canControl) return;
                            const order = ["manual", "acceptEdits", "auto"];
                            const cur = order.includes(root.liveMode) ? root.liveMode : "acceptEdits";
                            const next = order[(order.indexOf(cur) + 1) % order.length];
                            root.pickedMode = next;
                            root.sendMode(next);
                        }

                        Keys.onReturnPressed: event => { cxApBtn.trigger(); event.accepted = true; }
                        Keys.onEnterPressed: event => { cxApBtn.trigger(); event.accepted = true; }
                        Keys.onSpacePressed: event => { cxApBtn.trigger(); event.accepted = true; }

                        Rectangle {
                            anchors.fill: parent
                            radius: S.DS.rPill
                            color: root.canControl && cxApArea.pressed ? S.DS.washActive
                                 : ((root.canControl && cxApArea.containsMouse) || cxApBtn.activeFocus ? S.DS.washHover : S.DS.washSubtle)
                            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                        }
                        S.TFocusRing { shown: cxApBtn.activeFocus; corner: S.DS.rPill }
                        Row {
                            id: cxApRow
                            anchors.centerIn: parent
                            spacing: 4
                            S.TGlyph { anchors.verticalCenter: parent.verticalCenter; text: "security"; size: 14; ink: "meta" }
                            S.TText { anchors.verticalCenter: parent.verticalCenter; text: root.activeCodexApproval; role: "meta"; size: 13; ink: (root.canControl && cxApArea.containsMouse) || cxApBtn.activeFocus ? "main" : "sec" }
                            S.TGlyph { visible: root.canControl; anchors.verticalCenter: parent.verticalCenter; text: "expand_more"; size: 13; ink: "faint" }
                        }
                        MouseArea {
                            id: cxApArea
                            anchors.fill: parent
                            enabled: root.canControl
                            hoverEnabled: true
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onPressed: S.DS.markPointer()
                            onClicked: cxApBtn.trigger()
                        }
                    }
                    Item {
                        visible: root.rt.sandbox?.network_access !== undefined
                        width: cxNetRow.implicitWidth
                        height: 26
                        Row {
                            id: cxNetRow
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 5
                            S.TGlyph { anchors.verticalCenter: parent.verticalCenter; text: root.rt.sandbox?.network_access === true ? "public" : "wifi_off"; size: 14; ink: "meta" }
                            S.TText { anchors.verticalCenter: parent.verticalCenter; text: `Network: ${root.rt.sandbox?.network_access === true ? "Open" : "Restricted"}`; role: "meta"; size: 13; ink: "meta" }
                        }
                    }
                }
                S.TText {
                    visible: root.caps?.liveMode === false || root.caps?.liveEffort === false
                    width: parent.width
                    text: "Changes apply on the next turn."
                    role: "meta"
                    size: 13
                    ink: "faint"
                }
            }
        }

        // Borderless Skills shelf populated from real AccountsModel catalog / runtime
        Column {
            visible: root.skills.length > 0
            width: parent.width
            spacing: 6
            PanelSection { topPadding: 8; textSize: 13; textInk: S.DS.inkMeta; text: "Skills"; count: root.skills.length }
            Flow {
                id: skFlow
                width: parent.width
                spacing: 6
                Repeater {
                    model: root.skills.slice(0, 8).map(s => typeof s === "string" ? s : String(s?.name ?? ""))
                    Item {
                        id: skPill
                        required property string modelData
                        required property int index
                        implicitWidth: skRow.implicitWidth + 18
                        implicitHeight: 26
                        Rectangle {
                            anchors.fill: parent
                            radius: S.DS.rPill
                            color: S.DS.washSubtle
                        }
                        Row {
                            id: skRow
                            anchors.centerIn: parent
                            spacing: 5
                            S.TText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: `$${skPill.modelData}`
                                role: "mono"
                                size: 13
                                ink: "sec"
                            }
                        }
                    }
                }
            }
        }
    }

    // ═══════════════════════════════════════════════════════════════════════════
    // 2. OPENCODE — Build | Plan Switch, Real Provider & Model, Honest Rules
    // ═══════════════════════════════════════════════════════════════════════════
    Column {
        visible: root.isOpenCode
        width: parent.width
        spacing: 14

        RowLayout {
            width: parent.width
            spacing: 8
            S.TGlyph { text: H.glyph("opencode"); size: 18; ink: "accent" }
            S.TText {
                text: "OpenCode"
                role: "section"
                size: 18
                wght: 580
                ink: "main"
                Layout.fillWidth: true
            }
            S.TSegmented {
                enabled: root.canControl
                model: ["Build", "Plan"]
                currentIndex: root.activeOcMode === "plan" ? 1 : 0
                onActivated: idx => {
                    const next = idx === 1 ? "plan" : "acceptEdits";
                    root.pickedMode = next;
                    root.sendMode(next);
                }
            }
        }

        // Real Provider & Honest Permissions card
        Item {
            width: parent.width
            implicitHeight: ocBox.implicitHeight + 22
            Rectangle {
                anchors.fill: parent
                radius: S.DS.rGroup
                color: S.DS.washTray
            }
            Column {
                id: ocBox
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 11; leftMargin: 14; rightMargin: 14 }
                spacing: 8
                RowLayout {
                    width: parent.width
                    spacing: 6
                    Item {
                        Layout.maximumWidth: parent.width - (ocEffBtn.visible ? ocEffBtn.implicitWidth + 8 : 0)
                        implicitWidth: Math.min(Layout.maximumWidth, ocModTxt.implicitWidth + 16)
                        implicitHeight: 26
                        Rectangle {
                            anchors.fill: parent
                            radius: S.DS.rPill
                            color: S.DS.washSubtle
                        }
                        S.TText {
                            id: ocModTxt
                            anchors { left: parent.left; right: parent.right; leftMargin: 8; rightMargin: 8; verticalCenter: parent.verticalCenter }
                            elide: Text.ElideRight
                            text: {
                                const p = root.liveProviderName;
                                const m = root.modelDisplay;
                                if (p.length && m.length) return `${p} / ${m}`;
                                return m || p || "Model not reported";
                            }
                            role: "meta"
                            size: 13
                            wght: 520
                            ink: "main"
                        }
                    }
                    Item { Layout.fillWidth: true }
                    Item {
                        id: ocEffBtn
                        visible: root.ocEfforts.length > 0 || root.activeOcEffort.length > 0
                        readonly property bool canCycle: root.canControl && root.ocEfforts.length > 1
                        implicitWidth: ocEffRow.implicitWidth + 14
                        implicitHeight: 26
                        activeFocusOnTab: visible && (canCycle || activeFocus)
                        Accessible.role: Accessible.Button
                        Accessible.name: `Variant: ${root.capWord(root.activeOcEffort)}`

                        function trigger() {
                            if (!ocEffBtn.canCycle) return;
                            const next = root.cycleEffort(root.activeOcEffort, root.ocEfforts);
                            root.pickedEffort = next;
                            root.sendEffort(next);
                        }

                        Keys.onReturnPressed: event => { ocEffBtn.trigger(); event.accepted = true; }
                        Keys.onEnterPressed: event => { ocEffBtn.trigger(); event.accepted = true; }
                        Keys.onSpacePressed: event => { ocEffBtn.trigger(); event.accepted = true; }

                        Rectangle {
                            anchors.fill: parent
                            radius: S.DS.rPill
                            color: ocEffBtn.canCycle && ocEffArea.pressed ? S.DS.washActive
                                 : ((ocEffBtn.canCycle && ocEffArea.containsMouse) || ocEffBtn.activeFocus ? S.DS.washHover : S.DS.washSubtle)
                            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                        }
                        S.TFocusRing { shown: ocEffBtn.activeFocus; corner: S.DS.rPill }
                        Row {
                            id: ocEffRow
                            anchors.centerIn: parent
                            spacing: 2
                            S.TText { anchors.verticalCenter: parent.verticalCenter; text: `Variant: ${root.capWord(root.activeOcEffort)}`; role: "meta"; size: 13; ink: ocEffBtn.activeFocus ? "main" : "sec" }
                            S.TGlyph { visible: ocEffBtn.canCycle; anchors.verticalCenter: parent.verticalCenter; text: "expand_more"; size: 14; ink: "meta" }
                        }
                        MouseArea {
                            id: ocEffArea
                            anchors.fill: parent
                            enabled: ocEffBtn.canCycle
                            hoverEnabled: true
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onPressed: S.DS.markPointer()
                            onClicked: ocEffBtn.trigger()
                        }
                    }
                }
                RowLayout {
                    width: parent.width
                    spacing: 6
                    Item {
                        id: ocEdBtn
                        readonly property bool canEditToggle: root.canControl && root.activeOcMode !== "plan"
                        implicitWidth: ocEdRow.implicitWidth + 14
                        implicitHeight: 26
                        activeFocusOnTab: visible && (canEditToggle || activeFocus)
                        Accessible.role: Accessible.Button
                        Accessible.name: `Edits: ${root.activeOcEdits}`

                        function trigger() {
                            if (!ocEdBtn.canEditToggle) return;
                            const next = root.activeOcEdits === "Ask" ? "acceptEdits" : "manual";
                            root.pickedMode = next;
                            root.sendMode(next);
                        }

                        Keys.onReturnPressed: event => { ocEdBtn.trigger(); event.accepted = true; }
                        Keys.onEnterPressed: event => { ocEdBtn.trigger(); event.accepted = true; }
                        Keys.onSpacePressed: event => { ocEdBtn.trigger(); event.accepted = true; }

                        Rectangle {
                            anchors.fill: parent
                            radius: S.DS.rPill
                            color: (ocEdBtn.canEditToggle && ocEdArea.containsMouse) || ocEdBtn.activeFocus ? S.DS.washHover : S.DS.washSubtle
                            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                        }
                        S.TFocusRing { shown: ocEdBtn.activeFocus; corner: S.DS.rPill }
                        Row {
                            id: ocEdRow
                            anchors.centerIn: parent
                            spacing: 4
                            S.TGlyph { anchors.verticalCenter: parent.verticalCenter; text: "edit_note"; size: 14; ink: "meta" }
                            S.TText { anchors.verticalCenter: parent.verticalCenter; text: `Edits: ${root.activeOcEdits}`; role: "meta"; size: 13; ink: (ocEdBtn.canEditToggle && ocEdArea.containsMouse) || ocEdBtn.activeFocus ? "main" : "sec" }
                            S.TGlyph { visible: ocEdBtn.canEditToggle; anchors.verticalCenter: parent.verticalCenter; text: "expand_more"; size: 13; ink: "faint" }
                        }
                        MouseArea {
                            id: ocEdArea
                            anchors.fill: parent
                            enabled: ocEdBtn.canEditToggle
                            hoverEnabled: true
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onPressed: S.DS.markPointer()
                            onClicked: ocEdBtn.trigger()
                        }
                    }
                    // Honest static shell rule: OpenCode always asks before running shell actions
                    Item {
                        implicitWidth: ocShRow.implicitWidth + 14
                        implicitHeight: 26
                        Rectangle {
                            anchors.fill: parent
                            radius: S.DS.rPill
                            color: S.DS.washWell
                        }
                        Row {
                            id: ocShRow
                            anchors.centerIn: parent
                            spacing: 4
                            S.TGlyph { anchors.verticalCenter: parent.verticalCenter; text: "terminal"; size: 14; ink: "faint" }
                            S.TText { anchors.verticalCenter: parent.verticalCenter; text: "Shell: Ask"; role: "meta"; size: 13; ink: "meta" }
                        }
                    }
                    Item { Layout.fillWidth: true }
                    S.TText {
                        readonly property int r: root.stats.reads ?? 0
                        readonly property int e: root.stats.edits ?? 0
                        visible: r > 0 || e > 0
                        text: `${r} ${r === 1 ? "read" : "reads"} · ${e} ${e === 1 ? "edit" : "edits"}`
                        role: "meta"
                        size: 13
                        tabular: true
                        ink: "meta"
                    }
                }
            }
        }

        Column {
            visible: root.subagents.length > 0
            width: parent.width
            spacing: 4
            PanelSection { topPadding: 8; textSize: 13; textInk: S.DS.inkMeta; text: "Helpers"; count: root.subagents.length }
            Item {
                width: parent.width
                height: subCol.implicitHeight + 8
                Rectangle {
                    anchors { fill: parent; leftMargin: -8; rightMargin: -8 }
                    radius: S.DS.rGroup
                    color: S.DS.washTray
                }
                Column {
                    id: subCol
                    y: 4
                    width: parent.width
                    spacing: 1
                    Repeater {
                        model: root.subagents
                        PanelRow {
                            required property var modelData
                            readonly property string targetId: String(modelData.agent ?? modelData.id ?? "")
                            mark: modelData.state ?? "done"
                            title: modelData.description || modelData.label || "Helper"
                            line: modelData.outcome ?? ""
                            meta: modelData.started && modelData.ended ? `${Math.max(1, Math.round((modelData.ended - modelData.started) / 1000))}s` : ""
                            chevron: targetId.length > 0
                            onClicked: if (targetId.length > 0) root.openAgent(targetId)
                        }
                    }
                }
            }
        }
    }

    // ═══════════════════════════════════════════════════════════════════════════
    // 3. PI — Real Live Status, Honest Gate Modes, & Catalog Thinking Levels
    // ═══════════════════════════════════════════════════════════════════════════
    Column {
        visible: root.isPi
        width: parent.width
        spacing: 14

        Column {
            width: parent.width
            spacing: 4
            RowLayout {
                width: parent.width
                spacing: 8
                S.TGlyph { text: H.glyph("pi"); size: 18; ink: "accent" }
                S.TText {
                    text: "Pi"
                    role: "section"
                    size: 18
                    wght: 580
                    ink: "main"
                    Layout.fillWidth: true
                }
                Row {
                    spacing: 6
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 7; height: 7; radius: 3.5
                        color: root.piAlive ? S.DS.success : S.DS.inkFaint
                    }
                    S.TText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: [root.liveProviderName, root.piAlive ? "Running" : "Idle"].filter(s => s.length).join(" · ")
                        role: "meta"
                        size: 13
                        ink: "sec"
                    }
                }
            }
            S.TText {
                width: parent.width
                readonly property int r: root.stats.reads ?? 0
                readonly property int e: root.stats.edits ?? 0
                visible: r > 0 || e > 0
                text: `${r} ${r === 1 ? "read" : "reads"} · ${e} ${e === 1 ? "edit" : "edits"}`
                role: "meta"
                size: 13
                tabular: true
                ink: "meta"
            }
        }

        // Real Model + Honest Gate + Catalog Thinking levels card
        Item {
            width: parent.width
            implicitHeight: piBox.implicitHeight + 22
            Rectangle {
                anchors.fill: parent
                radius: S.DS.rGroup
                color: S.DS.washTray
            }
            Column {
                id: piBox
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 11; leftMargin: 14; rightMargin: 14 }
                spacing: 10
                RowLayout {
                    width: parent.width
                    spacing: 8
                    S.TText {
                        text: root.modelDisplay || "Model not reported"
                        elide: Text.ElideRight
                        role: "row"
                        size: 15
                        wght: 540
                        ink: "main"
                        Layout.fillWidth: true
                    }
                    Item {
                        id: piApBtn
                        implicitWidth: piApRow.implicitWidth + 14
                        implicitHeight: 26
                        activeFocusOnTab: visible || activeFocus
                        Accessible.role: Accessible.Button
                        Accessible.name: `Approvals: ${root.activePiGate}`

                        function trigger() {
                            if (!root.canControl) return;
                            const cur = root.liveMode === "auto" ? "acceptEdits" : (root.piModes.includes(root.liveMode) ? root.liveMode : "manual");
                            const next = root.piModes[(root.piModes.indexOf(cur) + 1) % root.piModes.length];
                            root.pickedMode = next;
                            root.sendMode(next);
                        }

                        Keys.onReturnPressed: event => { piApBtn.trigger(); event.accepted = true; }
                        Keys.onEnterPressed: event => { piApBtn.trigger(); event.accepted = true; }
                        Keys.onSpacePressed: event => { piApBtn.trigger(); event.accepted = true; }

                        Rectangle {
                            anchors.fill: parent
                            radius: S.DS.rPill
                            color: (root.canControl && piApArea.containsMouse) || piApBtn.activeFocus ? S.DS.washHover : S.DS.washSubtle
                            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                        }
                        S.TFocusRing { shown: piApBtn.activeFocus; corner: S.DS.rPill }
                        Row {
                            id: piApRow
                            anchors.centerIn: parent
                            spacing: 3
                            S.TText { anchors.verticalCenter: parent.verticalCenter; text: root.activePiGate; role: "meta"; size: 13; ink: (root.canControl && piApArea.containsMouse) || piApBtn.activeFocus ? "main" : "sec" }
                            S.TGlyph { visible: root.canControl; anchors.verticalCenter: parent.verticalCenter; text: "expand_more"; size: 13; ink: "faint" }
                        }
                        MouseArea {
                            id: piApArea
                            anchors.fill: parent
                            enabled: root.canControl
                            hoverEnabled: true
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onPressed: S.DS.markPointer()
                            onClicked: piApBtn.trigger()
                        }
                    }
                }
                Column {
                    visible: root.piEfforts.length > 0
                    width: parent.width
                    spacing: 6
                    S.TText {
                        text: "Thinking"
                        role: "meta"
                        size: 13
                        wght: 520
                        ink: "meta"
                    }
                    Flow {
                        width: parent.width
                        spacing: 4
                        Repeater {
                            model: root.piEfforts
                            Item {
                                id: thSeg
                                required property string modelData
                                readonly property bool on: root.activeThinking === thSeg.modelData
                                width: thLbl.implicitWidth + 16
                                height: 28
                                activeFocusOnTab: visible || activeFocus
                                Accessible.role: Accessible.Button
                                Accessible.name: `Thinking: ${root.capWord(thSeg.modelData)}`

                                function trigger() {
                                    if (!root.canControl) return;
                                    root.pickedEffort = thSeg.modelData;
                                    root.sendEffort(thSeg.modelData);
                                }

                                Keys.onReturnPressed: event => { thSeg.trigger(); event.accepted = true; }
                                Keys.onEnterPressed: event => { thSeg.trigger(); event.accepted = true; }
                                Keys.onSpacePressed: event => { thSeg.trigger(); event.accepted = true; }

                                Rectangle {
                                    anchors.fill: parent
                                    radius: S.DS.rControl
                                    color: thSeg.on ? S.DS.washActive : (thArea.containsMouse || thSeg.activeFocus) ? S.DS.washHover : S.DS.washWell
                                    Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                                }
                                S.TFocusRing { shown: thSeg.activeFocus; corner: S.DS.rControl; outset: 1 }
                                S.TText {
                                    id: thLbl
                                    anchors.centerIn: parent
                                    text: root.capWord(thSeg.modelData)
                                    role: "meta"
                                    size: 13
                                    wght: thSeg.on ? 560 : 440
                                    ink: thSeg.on ? "accent" : (thArea.containsMouse || thSeg.activeFocus) ? "main" : "sec"
                                }
                                MouseArea {
                                    id: thArea
                                    anchors.fill: parent
                                    enabled: root.canControl
                                    hoverEnabled: true
                                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                    onPressed: S.DS.markPointer()
                                    onClicked: thSeg.trigger()
                                }
                            }
                        }
                    }
                }
            }
        }

        // Recent file activity derived from real session turns
        Column {
            visible: root.activity.length > 0
            width: parent.width
            spacing: 4
            PanelSection { topPadding: 8; textSize: 13; textInk: S.DS.inkMeta; text: "Recent activity"; count: root.activity.length }
            Item {
                width: parent.width
                implicitHeight: actCol.implicitHeight + 12
                Rectangle {
                    anchors.fill: parent
                    radius: S.DS.rGroup
                    color: S.DS.washTray
                }
                Column {
                    id: actCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6; leftMargin: 12; rightMargin: 12 }
                    spacing: 2
                    Repeater {
                        model: root.activity
                        RowLayout {
                            required property var modelData
                            width: actCol.width
                            height: 30
                            spacing: 8
                            S.TGlyph {
                                text: modelData.kind === "edit" ? "edit_note" : "description"
                                size: 15
                                ink: "meta"
                            }
                            S.TText {
                                Layout.fillWidth: true
                                textFormat: Text.StyledText
                                text: {
                                    const s = String(modelData.label ?? "");
                                    const i = s.lastIndexOf("/");
                                    const esc = x => x.replace(/&/g, "&amp;").replace(/</g, "&lt;");
                                    return i < 0 ? `<b>${esc(s)}</b>` : `<font color="${S.DS.inkFaint}">${esc(s.slice(0, i + 1))}</font><b>${esc(s.slice(i + 1))}</b>`;
                                }
                                elide: Text.ElideMiddle
                                role: "mono"
                                size: 13
                                ink: "main"
                            }
                            S.TText {
                                text: modelData.meta ?? ""
                                role: "meta"
                                size: 13
                                tabular: true
                                ink: modelData.kind === "edit" ? "success" : "faint"
                            }
                        }
                    }
                }
            }
        }
    }

    // ═══════════════════════════════════════════════════════════════════════════
    // SHARED: Checks run during the session (quiet when empty, expandable on click)
    // ═══════════════════════════════════════════════════════════════════════════
    Column {
        visible: root.commands.length > 0
        width: parent.width
        spacing: 4
        PanelSection {
            topPadding: 8
            textSize: 13
            textInk: S.DS.inkMeta
            text: "Checks"
            count: root.commands.length
            trailing: S.TText {
                visible: (root.stats.failed ?? 0) > 0
                text: `${root.stats.failed} failed`
                role: "meta"
                size: 13
                wght: 540
                ink: "risk"
            }
        }

        Item {
            width: parent.width
            implicitHeight: cmdCol.implicitHeight + 14
            Rectangle {
                anchors.fill: parent
                radius: S.DS.rGroup
                color: S.DS.washTray
            }

            Column {
                id: cmdCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 7; leftMargin: 12; rightMargin: 12 }
                spacing: 6

                Repeater {
                    model: root.commands
                    Item {
                        id: cmdRow
                        required property var modelData
                        required property int index
                        readonly property bool isFail: cmdRow.modelData.status === "failed"
                        readonly property bool isPass: cmdRow.modelData.status === "passed"
                        readonly property bool open: root.isCmdOpen(cmdRow.index, cmdRow.modelData.status)
                        width: cmdCol.width
                        implicitHeight: cItem.implicitHeight + 10
                        activeFocusOnTab: visible || activeFocus
                        Accessible.role: Accessible.Button
                        Accessible.name: cmdRow.modelData.summary || "Check"

                        Keys.onReturnPressed: event => { root.toggleCmd(cmdRow.index, cmdRow.modelData.status); event.accepted = true; }
                        Keys.onEnterPressed: event => { root.toggleCmd(cmdRow.index, cmdRow.modelData.status); event.accepted = true; }
                        Keys.onSpacePressed: event => { root.toggleCmd(cmdRow.index, cmdRow.modelData.status); event.accepted = true; }

                        Rectangle {
                            visible: cmdRow.isFail || cmdArea.containsMouse || cmdRow.activeFocus
                            anchors { fill: parent; leftMargin: -6; rightMargin: -6 }
                            radius: S.DS.rCard
                            color: cmdRow.isFail
                                 ? ((cmdArea.containsMouse || cmdRow.activeFocus) ? root.riskHover : root.riskWash)
                                 : S.DS.washHover
                            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                        }

                        S.TFocusRing { shown: cmdRow.activeFocus; corner: S.DS.rCard; outset: 1 }

                        Column {
                            id: cItem
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                            spacing: 4
                            RowLayout {
                                width: parent.width
                                spacing: 10
                                S.TGlyph {
                                    text: cmdRow.isFail ? "error" : cmdRow.isPass ? "check" : "terminal"
                                    size: 15
                                    ink: cmdRow.isFail ? "risk" : cmdRow.isPass ? "sec" : "accent"
                                }
                                S.TText {
                                    Layout.fillWidth: true
                                    Layout.rightMargin: 6
                                    text: cmdRow.modelData.summary || "Check"
                                    textFormat: Text.PlainText
                                    elide: Text.ElideRight
                                    role: "mono"
                                    size: 13
                                    ink: "main"
                                }
                                S.TText {
                                    visible: (cmdRow.modelData.duration ?? "").length > 0
                                    text: cmdRow.modelData.duration ?? ""
                                    role: "meta"
                                    size: 13
                                    tabular: true
                                    ink: cmdRow.isFail ? "risk" : "meta"
                                }
                                S.TGlyph {
                                    text: cmdRow.open ? "expand_less" : "expand_more"
                                    size: 16
                                    ink: cmdArea.containsMouse ? "sec" : "faint"
                                }
                            }
                            S.TText {
                                visible: (cmdRow.modelData.output ?? "").length > 0 && (cmdRow.open || cmdRow.isFail)
                                width: parent.width
                                leftPadding: 25
                                wrapMode: Text.Wrap
                                maximumLineCount: cmdRow.open ? 4 : 1
                                elide: Text.ElideRight
                                textFormat: Text.PlainText
                                text: cmdRow.modelData.output ?? ""
                                role: cmdRow.isFail ? "mono" : "meta"
                                size: 13
                                ink: cmdRow.isFail ? "risk" : "meta"
                            }
                        }

                        MouseArea {
                            id: cmdArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onPressed: S.DS.markPointer()
                            onClicked: root.toggleCmd(cmdRow.index, cmdRow.modelData.status)
                        }
                    }
                }
            }
        }
    }
}
