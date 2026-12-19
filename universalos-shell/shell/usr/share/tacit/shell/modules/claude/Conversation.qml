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
import "Markdown.js" as Md
import "Titles.js" as Titles
import "ActivityWords.js" as Words
import "Limit.js" as Limit
import "Limits.js" as Limits
import "Proof.js" as Proof

/**
 * A session's conversation, laid out after OpenChamber's chat column in the shell's colours.
 *
 * Past items come from the transcript through the host (newest 400; "Earlier" pages back). An
 * open session keeps following its transcript as Claude Code appends to it, so commands,
 * results, thinking and replies land as they happen, whether the session runs in the host or
 * in a terminal. A session the host runs also streams its words as they are written (the
 * footer: thinking and text in progress), and can be typed into, stopped, and asked for
 * permission. The list is a ListModel updated row by row, so following never resets scroll.
 */
Item {
    id: conv

    property var host
    property var session: null     // { id, tool, cwd, title, ... }; { fresh: true, cwd } for a new one
    property bool pinned: false
    property bool reviewOpen: false
    property var folders: []
    property var items: []
    // where the shown page begins: a byte in the transcript when the host reads Claude Code files from
    // the end (byteCursor), else an item number; above 0 there is more before it
    property real start: 0
    property bool byteCursor: false
    property int total: 0
    property int offset: -1        // transcript byte offset to follow from; -1 = not loaded
    property bool loading: false
    property bool following: false
    property int followGen: 0
    property bool followAgain: false    // asked for while a follow was in flight: run once more after it
    property string partialText: ""
    property string partialThinking: ""
    property int shownChars: 0          // how much of partialText is on screen: it catches up smoothly
    // The Working line's timer: from the start of the turn as the transcript has it, or from when a session run here was
    // seen to start one (its message is read a moment later). It counted from when Praxis saw the session busy: opened
    // mid-turn, ten minutes in, it said "Working 4s"; a switch between two busy sessions kept the first one's.
    property double busyFlipAt: 0
    readonly property double turnStart: conv.derived ? (conv.derived.turnStart ?? 0) : conv.turnStartOf(conv.items)
    readonly property double busySince: Math.max(conv.turnStart, conv.busyFlipAt)
    property int busySeconds: 0
    onBusySinceChanged: conv.tickBusy()
    function tickBusy() { conv.busySeconds = conv.busy && conv.busySince > 0 ? Math.max(0, Math.round((Date.now() - conv.busySince) / 1000)) : 0; }
    // The item that began the newest turn: a message of yours, or a note (a background task's report, an agent's
    // hand-back), right after the last reply or a stop. One that comes after a step was read mid-turn.
    function turnStartOf(items) {
        const starts = i => {
            let j = i - 1;
            while (j >= 0 && (items[j].kind === "queue" || (items[j].kind === "note" && items[j].text !== "Stopped"))) j--;
            return j < 0 || items[j].kind === "note" || (items[j].role === "assistant" && items[j].kind === "text");
        };
        for (let i = items.length - 1; i >= 0; i--) {
            const it = items[i];
            const said = it.role === "user" && (it.kind === "text" || it.kind === "command" || it.kind === "image");
            const told = it.kind === "note" && it.text !== "Stopped" && it.text !== "Conversation compacted";
            if ((said || told) && starts(i)) return it.ts ?? 0;
        }
        return 0;
    }
    // A terminal session that compacts mid-turn writes nothing more to its transcript until the turn ends (Claude Code
    // 2.1.295, 2026-10-10: eleven minutes of work written at once), so the conversation here stops at the note meanwhile.
    readonly property bool afterCompact: {
        if (conv.terminal === null) return false;
        if (conv.derived) return conv.derived.compacted;
        for (let i = conv.items.length - 1; i >= 0; i--) {
            const it = conv.items[i];
            if (it.kind !== "queue") return it.kind === "note" && it.text === "Conversation compacted";
        }
        return false;
    }
    property bool settled: false        // first load done: from here on, new rows ease in
    property string pendingUser: ""
    property string error: ""
    property string chosenMode: "auto"
    property string chosenModel: ""     // a model id; "" until one is chosen or resolved
    property string chosenEffort: ""    // a level; "" until one is chosen or resolved
    property string chosenAccount: ""   // an account id; "" is the agent's default one
    property bool accountPicked: false  // chosen in the agent menu: a folder's default does not replace it
    property string watching: ""
    property int seenSeq: -1           // the running process's events already taken in
    property string starting: ""       // the session this pane has just started: its echo survives the swap
    property bool paging: false        // an "Earlier" page is being read
    property bool readFailed: false    // the host could not read this transcript
    property bool loadRetried: false
    // the tool calls whose output is open, by call id (a group by its first call's id): the rows
    // are rebuilt on every update and dropped past the cache buffer, so this outlives them
    property var openIds: ({})
    function toggleOpen(key) {
        if (!key.length) return;
        const m = Object.assign({}, conv.openIds);
        if (m[key]) delete m[key];
        else m[key] = true;
        conv.openIds = m;
    }
    property var changes: ({ files: [], add: 0, del: 0 })
    property var viewer: null
    property var files: null          // the side panel: file links open there at their line
    property bool panelOpen: false
    property var queued: []            // messages typed while it works: sent in order when it stops
    property bool sendingNow: false    // a message handed to the host whose row has not come back yet

    // ── test probe: on only in a scripts/praxis/check.py run (PRAXIS_TEST=1), which drives sessions it made ──
    readonly property bool testRun: Quickshell.env("PRAXIS_TEST") === "1"
    readonly property var testSessions: (Quickshell.env("PRAXIS_TEST_SESSIONS") ?? "").split(",").filter(x => x.length)
    property var testSnaps: []        // moves of the view that neither following nor the reader made: jumps
    property int testRebuiltOld: 0    // rebuilds of a session that is no longer the one selected
    property var testEvents: []       // what happened, in order: sends, queue checks, turn changes, rows read
    property real testFooterH: 0      // the live part under the rows, and the bubble in it
    property real testEchoH: 0
    // the frames shown after the last switch: how far from the end, the rows at the top and middle of the view (-1: none)
    property var testSwitch: []
    property int testSwitchLeft: 0
    property var testBuilt: ({})      // rows built since the reset, by type: how many and how long it took (ms)
    function testLog(what) { if (conv.testRun) conv.testEvents = conv.testEvents.slice(-60).concat([`${Date.now() % 100000} ${what}`]); }
    onSendingNowChanged: conv.testLog(`sendingNow ${conv.sendingNow}`)
    IpcHandler {
        enabled: conv.testRun
        target: "praxistest"
        // only into a session the run made: a test once wrote into the owner's own conversation (2026-10-10)
        function send(text: string): string {
            if (!conv.session || !conv.testSessions.includes(conv.session.id)) return "refused";
            return conv.send(text, [], [], false) ? "sent" : "failed";
        }
        function state(): string {
            return JSON.stringify({ session: conv.session?.id ?? "", busy: conv.busy, turnOpen: conv.turnOpen, echo: conv.pendingUser,
                busySince: conv.busySince, busySeconds: conv.busySeconds, afterCompact: conv.afterCompact,
                queuedRows: conv.queued.filter(q => !q.shown).length, waitingRows: conv.waitingShown.length,
                liveTools: conv.liveTools.map(t => [t.tool, t.desc]), blocks: blockModel.count,
                users: conv.lean ? conv.shownBlocks.filter(b => b?.type === "user").length : conv.items.filter(i => i.role === "user").length,
                snaps: conv.testSnaps, rebuiltOld: conv.testRebuiltOld, loading: conv.loading, events: conv.testEvents,
                watch: { row: list.testRow, y: Math.round(list.testRowY), cy: Math.round(list.contentY), ch: Math.round(list.contentHeight),
                         h: Math.round(list.height), frames: list.testFrames, settled: conv.settled, swapping: conv.swapping, chase: chase.running, atEnd: list.atEnd } });
        }
        function reset(): void { conv.testSnaps = []; conv.testRebuiltOld = 0; conv.testEvents = []; list.testTimes = []; conv.testBuilt = ({}); }
        function built(): string { return JSON.stringify(conv.testBuilt); }
        function switchFrames(): string { return JSON.stringify(conv.testSwitch); }
        // frame times since the reset: how many, the middle, the slowest 5 %, the worst, and frames over 33 ms (a skip)
        function frames(): string {
            const t = list.testTimes.slice(1).sort((a, b) => a - b);
            const at = q => t.length ? Math.round(t[Math.min(t.length - 1, Math.floor(q * t.length))] * 10) / 10 : 0;
            return JSON.stringify({ n: t.length, p50: at(0.5), p95: at(0.95), max: t.length ? Math.round(t[t.length - 1]) : 0, over33: t.filter(x => x > 33).length });
        }
        // a reader scrolling the whole conversation up and back down, 1.5 s each way
        function scroll(): void { testScroll.restart(); }
        // a jump made on purpose: the check first proves the watch sees one
        function nudge(): void { list.contentY = list.contentY - 40; }
        function collect(): void { gc(); }
    }
    property bool echoHandoff: false   // its row is read: the bubble goes as the row is drawn (userC)
    // The live part under the rows may only shrink once the rows that take its place are drawn. Rows read from the
    // transcript are drawn a frame after the model has them, while the live part (the bubble, the text being
    // written, a tool call being written) gave way at once: the end pulled back for a frame and the view jumped.
    property real footerNow: 0
    property real footerHold: 0
    property int footerHoldUntil: -1
    function holdFooter() { conv.footerHold = Math.max(conv.footerHold, conv.footerNow); footerRelease.restart(); }
    function releaseFooter() { conv.footerHold = 0; footerRelease.stop(); }
    Timer { id: footerRelease; interval: 300; onTriggered: conv.footerHold = 0 }   // rows not drawn (scrolled away)
    function takeEcho() { conv.testLog(`takeEcho "${conv.pendingUser.substring(0, 20)}"`); conv.echoHandoff = false; echoHandoffTimer.stop(); conv.pendingUser = ""; conv.pendingImages = []; }
    // a row not drawn (the view scrolled away from the end): the bubble goes anyway
    Timer { id: echoHandoffTimer; interval: 300; onTriggered: if (conv.echoHandoff) conv.takeEcho() }
    // messages waiting in Claude Code's own queue (typed in its terminal while it works), as the transcript tells it
    property var waiting: []
    // only a terminal's session: one Praxis runs passes every message through Claude Code's queue for a moment,
    // and it flashed there beside its own bubble (owner 2026-10-10: "when i send message it sometimes shows queue")
    readonly property var waitingShown: conv.working && conv.locked
        ? conv.waiting.filter(t => t.trim().length > 0 && !t.trim().startsWith("<") && t.trim() !== conv.pendingUser.trim()) : []
    property var pendingImages: []
    // the / commands: the running session's own (host "info", then each commands_changed), else
    // what the catalog has for this agent, account and folder, else the usual ones
    property var liveCommands: null
    readonly property string catalogKey: conv.acc?.available && conv.host.features.includes("catalog") && conv.session
        ? conv.acc.catalogKey(conv.agent, conv.chosenAccount || (conv.acc.defaultAccount(conv.agent)?.id ?? ""), conv.session.cwd ?? "") : ""
    readonly property var catalogCommands: conv.catalogKey ? conv.acc.catalogs[conv.catalogKey]?.commands ?? null : null
    onCatalogKeyChanged: if (conv.catalogKey) Qt.callLater(() => conv.acc.catalog(conv.agent, conv.chosenAccount, conv.session?.cwd ?? ""))
    Component.onCompleted: { conv.syncAsks(); if (conv.catalogKey) conv.acc.catalog(conv.agent, conv.chosenAccount, conv.session?.cwd ?? ""); }
    readonly property var commands: conv.liveCommands ?? conv.catalogCommands ?? conv.defaultCommands
    function commandsOf(list) {
        return (list ?? []).filter(c => c?.name).map(c => ({ name: c.name, description: c.description ?? "", hint: c.hint ?? c.argumentHint ?? "",
                                                            aliases: c.aliases ?? [] }));
    }
    property real cost: 0              // this run's spend, from the host's result events
    readonly property var defaultCommands: {
        if (conv.agent === "codex") {
            return [
                { name: "model", description: "Switch Codex model or reasoning level" },
                { name: "review", description: "Review the current changes" }
            ];
        }
        if (conv.agent === "antigravity") {
            return [
                { name: "plan", description: "Draft a step-by-step plan before editing" },
                { name: "swarm", description: "Coordinate parallel agents on a shared board" },
                { name: "compact", description: "Summarise the conversation to free memory" },
                { name: "review", description: "Review the current changes" },
                { name: "clear", description: "Start over in this session" }
            ];
        }
        if (conv.agent === "opencode" || conv.agent === "pi") {
            return [
                { name: "model", description: "Switch model" }
            ];
        }
        return [
            { name: "compact", description: "Summarise the conversation to free memory" },
            { name: "context", description: "What is using conversation memory" },
            { name: "cost", description: "What this session has cost" },
            { name: "model", description: "Switch model" },
            { name: "review", description: "Review the current changes" },
            { name: "init", description: "Write a CLAUDE.md for this project" },
            { name: "clear", description: "Start over in this session" }
        ];
    }
    // context for the last call: tokens, and a share when the window size is known (the host
    // reports the model with its [1m] suffix; a terminal session's transcript does not)
    // how full the context is, when the window is known (Composer turns sand from 80)
    readonly property int meterPct: {
        let ctx = conv.live?.contextUsed || (conv.lean ? conv.ctx : 0);
        if (!ctx && !conv.lean) for (let i = conv.items.length - 1; i >= 0 && !ctx; i--) ctx = conv.items[i].ctx ?? 0;
        const window = conv.live?.contextWindow || (conv.live && (conv.live.model ?? "").includes("[1m]") ? 1000000 : (ctx > 200000 ? 1000000 : (conv.live ? 200000 : 0)));
        return ctx > 0 && window ? Math.round(ctx * 100 / window) : 0;
    }
    readonly property string meter: {
        let ctx = conv.live?.contextUsed || (conv.lean ? conv.ctx : 0);
        if (!ctx && !conv.lean) for (let i = conv.items.length - 1; i >= 0 && !ctx; i--) ctx = conv.items[i].ctx ?? 0;
        const parts = [];
        // how much of the conversation the agent can still hold: said only when it is nearly full
        if (ctx > 0) {
            const window = conv.live?.contextWindow || (conv.live && (conv.live.model ?? "").includes("[1m]") ? 1000000 : (ctx > 200000 ? 1000000 : (conv.live ? 200000 : 0)));
            if (window && ctx * 100 / window >= 80) parts.push("This chat is nearly full");
        }
        return parts.join(" · ");
    }
    // ── find in the conversation (Ctrl+F): the blocks that mention it, Enter walks them ──
    property bool finding: false
    property string findQuery: ""
    property int findAt: -1
    readonly property var findHits: {
        const q = conv.findQuery.trim().toLowerCase();
        if (q.length < 2) return [];
        // a lean host finds them in the rows it built (the view's opts carry the words; every rows reply its hits)
        if (conv.lean) return conv.hostHits.q === q ? conv.hostHits.hits.filter(i => i >= conv.rowsSkip).map(i => i - conv.rowsSkip) : [];
        const hits = [];
        // the blocks, not the list rows: get(i) is not tracked, so hits went stale where a row changed
        const blocks = conv.build(conv.items);
        for (let i = 0; i < blocks.length; i++) {
            const b = blocks[i];
            const tools = b.type === "activity" ? b.tools : b.type === "tool" ? [b.item] : [];
            const hay = [b.content, b.type === "footer" ? "" : b.text].concat(tools.map(t => `${t.desc ?? ""} ${t.summary ?? ""} ${t.text ?? ""}`)).join(" ");
            if (hay.toLowerCase().includes(q)) hits.push(i);
        }
        return hits;
    }
    property var hostHits: ({ q: "", hits: [] })
    property int findWant: 0            // Enter before a lean host's hits for the words came: taken when they come
    // a new query starts over; a live session growing keeps your place
    onFindQueryChanged: { conv.findAt = -1; conv.findWant = 0; if (conv.lean) Qt.callLater(conv.findRows); }
    function findRows() {
        if (!conv.findQ.length || conv.hostHits.q === conv.findQ) return;
        conv.lookup({ find: conv.findQ }, m => conv.takeHits(m.find, m.hits));
    }
    // a lean host's hits for words; an Enter that came before them is taken now
    function takeHits(q, hits) {
        // (a follow asked before the last keystroke brings the words it carried: only the current words' hits are taken)
        if ((q ?? "") !== conv.findQ) return;
        conv.hostHits = { q: q ?? "", hits: hits ?? [] };
        if (conv.findWant !== 0 && conv.hostHits.q === conv.findQ) { const w = conv.findWant; conv.findWant = 0; conv.findStep(w); }
    }
    readonly property string findQ: { const q = conv.findQuery.trim().toLowerCase(); return q.length < 2 ? "" : q; }
    onFindHitsChanged: if (conv.findAt >= conv.findHits.length) conv.findAt = conv.findHits.length - 1
    function openFind() { conv.finding = true; findField.forceActiveFocus(); findField.selectAll(); }
    function find(q) { conv.openFind(); findField.text = q; conv.findStep(1); }
    function closeFind() { conv.finding = false; conv.findQuery = ""; findField.text = ""; conv.hostHits = { q: "", hits: [] }; composer.focusInput(); }
    // A search hit in the rail: the words are found once its conversation is read, marked and shown with the find bar
    // open on them. The keyboard stays where it is (in the rail, while its keys walk the hits).
    property string findOnLoad: ""
    function findWhenRead(q) {
        if (q.length < 2) return;
        if (conv.loading || conv.shownSession !== conv.session) conv.findOnLoad = q;
        else conv.findQuietly(q);
    }
    function findQuietly(q) { conv.finding = true; findField.text = q; conv.findStep(1); }
    function findStep(step) {
        if (conv.lean && conv.findQ.length && conv.hostHits.q !== conv.findQ) { conv.findWant = step; return; }
        // only the loaded part is searched: walking up past its first match, or a find with none in it, reads
        // the earlier part (a long session said "None" for words a few pages up, with no way to reach them)
        if (conv.more && (!conv.findHits.length || (step < 0 && conv.findAt === 0))) { conv.findEarlier(5); return; }
        if (!conv.findHits.length) return;
        // up from a new find starts at the newest match
        conv.findAt = conv.findAt < 0 && step < 0 ? conv.findHits.length - 1 : (conv.findAt + step + conv.findHits.length) % conv.findHits.length;
        conv.findShow();
    }
    function findShow() {
        // no longer following: a pending jump to the end would take the view off the match
        list.atEnd = false;
        toEnd.stop();
        toEndAgain.stop();
        list.positionViewAtIndex(conv.findHits[conv.findAt], ListView.Center);
    }
    // a page at a time, up to `pages`, until one has a match: then its newest one is shown
    function findEarlier(pages) {
        conv.earlier(added => {
            const older = conv.findHits.filter(i => i < added);
            if (older.length) { conv.findAt = conv.findHits.indexOf(older[older.length - 1]); conv.findShow(); }
            else if (pages > 1 && conv.more && conv.finding) conv.findEarlier(pages - 1);
        });
    }

    // the session's agents, workflow runs and background commands (agent-host "agents"), the clock
    // their running times count on, and which one the side panel shows
    property var agentsInfo: null
    onAgentsInfoChanged: conv.testLog("switch: agents info in")
    // a turn's file changes come in after the turn (agent-host works them out at its end): its line is drawn then
    property string fsSeen: ""
    onChangesChanged: {
        conv.testLog("switch: changes in");
        const f = JSON.stringify(conv.changes?.fs ?? []);
        if (f !== conv.fsSeen) { conv.fsSeen = f; if (conv.itemCount) conv.sync(); }
    }
    // after a turn: what its commands changed is diffed off the host's lock, slower on a big folder; read it again
    // until it is in (1.5 s, then 4 s, then 10 s)
    property int fsTries: 0
    Timer {
        id: fsAgain
        interval: conv.fsTries === 0 ? 1500 : conv.fsTries === 1 ? 4000 : 10000
        onTriggered: { conv.loadChanges(); conv.loadCopy(); if (++conv.fsTries < 3) fsAgain.restart(); }
    }
    // puts back what a turn's commands changed; a file changed since is left, and said
    function putBack(turnAt, done) {
        const id = conv.session.id;
        conv.host.request({ op: "undo_fs", id: id, turn: turnAt }, m => {
            const ok = m.ev === "undone_fs" && m.ok === true;
            const left = (m.refused ?? []).length;
            if (!ok) { conv.error = m.message ?? "Those changes could not be undone."; errorFade.restart(); }
            else if (left) { conv.error = `${left} ${left === 1 ? "file was" : "files were"} left as they are: changed since (${m.refused.slice(0, 2).map(r => r.path).join(", ")}${left > 2 ? ", …" : ""})`; errorFade.restart(); }
            done(ok);
            conv.loadChanges();
        });
    }
    property real clock: Date.now()
    property string openAgent: ""
    property string openRun: ""
    property string openSwarm: ""
    property bool canStop: false
    readonly property int runningCount: !conv.agentsInfo ? 0
        : (conv.agentsInfo.agents ?? []).filter(a => a.state === "running").length
          + (conv.agentsInfo.workflows ?? []).filter(w => w.state === "running").length
          + (conv.agentsInfo.swarms ?? []).reduce((n, sw) => n + (sw.counts?.working ?? 0), 0)
          + (conv.agentsInfo.shells ?? []).filter(x => x.state === "running").length
    property string need: ""          // missing | signedOut: Claude Code is not ready (SetupNotice)
    property bool needChecking: false // ...and it is being checked now
    property string hostNote: ""      // reconnecting | unreachable | outdated: the line above the box
    signal recheck()
    signal restartHost()
    // ── the agent: Claude Code, Codex, Antigravity, pi or opencode ──────────
    readonly property string agent: conv.session?.tool || "claude"
    readonly property var agentNames: ({ claude: "Claude Code", codex: "Codex", antigravity: "Antigravity", pi: "Pi", opencode: "OpenCode" })
    readonly property string agentName: conv.agentNames[conv.agent] ?? conv.agent
    // what the host can do with this agent's sessions; a host older than protocol 5 reports none
    readonly property var caps: conv.live?.caps ?? conv.host.agents[conv.agent]?.caps
        ?? ({ rewind: conv.agent === "claude", rewindFiles: conv.agent === "claude", aside: conv.agent === "claude" || conv.agent === "antigravity" })
    // A host older than protocol 5 runs every session as Claude Code (`claude --resume <codex id>`):
    // other agents' sessions are not sent to it.
    readonly property bool oldHost: conv.host.protoMismatch && conv.agent !== "claude"
    // the host changes a running session's level (Claude: apply_flag_settings; others: next turn)
    readonly property bool canEffort: conv.host.features.includes("effort") && conv.caps?.effort !== false
    readonly property string resumeCommand: {
        const s = conv.session;
        if (!s || s.fresh) return "";
        if (s.resume) return s.resume;
        const run = { codex: `codex resume ${s.id}`, antigravity: `agy --conversation ${s.id}`, pi: `pi --session ${s.id}`, opencode: `opencode --session ${s.id}` }[conv.agent] ?? `claude --resume ${s.id}`;
        return s.cwd ? `cd '${s.cwd.replace(/'/g, "'\\''")}' && ${run}` : run;
    }
    // Appended to the first message of a fresh session in the notch's form (a dropped file's or
    // page's provenance, from claude.qml's startIn), then cleared.
    property string desktopContext: ""
    // after what is in the box: a hand-off, or a page dropped on the folder, replaced a draft its new session held
    function prefill(text) { composer.addText(text); }
    signal agentChosen(string tool)
    // ── accounts, model, effort ─────────────────────────────────────────────
    property var accounts: null       // AccountsModel; with none given this makes its own
    readonly property var acc: conv.accounts ?? ownAccounts.item
    Loader {
        id: ownAccounts
        active: conv.accounts === null
        sourceComponent: AccountsModel { host: conv.host }
    }
    // the box's menus' ground: the window binds its overlay (the rail menu's ground); Stratum elevated surface fallback
    property color ground: S.DS.bgElevated
    signal prefsRequested()
    signal settingsRequested(string anchor)
    function openRunCove() { composer.toggleMenu("run"); }
    // a fresh session's agent menu; a started session's only when its account needs a step
    function openAgentCove(setup) { composer.menu === "agent" ? composer.closeMenu() : composer.openMenu("agent", setup); }
    // A fresh session takes its folder's defaults for the agent (agent-host `resolve`): account,
    // model, effort and mode, shown on the chips and sent with the first message.
    function resolveRun() {
        const s = conv.session;
        if (!s?.fresh || !conv.acc?.available) return;
        const cwd = s.cwd, agent = conv.agent;
        conv.acc.resolve(cwd, agent, r => {
            if (!r || !conv.session?.fresh || conv.session.cwd !== cwd || conv.agent !== agent) return;
            if (!conv.accountPicked) conv.chosenAccount = r.account ?? "";
            conv.chosenModel = r.model ?? "";
            conv.chosenEffort = r.effort ?? "";
            if (r.mode) conv.chosenMode = conv.modeOf(r.mode);
        });
    }
    onAgentChanged: if (conv.session?.fresh) {
        if (!conv.accountPicked) conv.chosenAccount = "";
        conv.resolveRun();
    }
    // An account removed in Settings while a fresh session had it chosen: the box would still name it and Send would
    // be refused with its id. The choice is dropped and the folder's default stands in again.
    Connections {
        target: conv.acc
        function onAvailableChanged() {
            if (conv.acc.available && conv.session?.fresh) conv.resolveRun();
        }
        function onAccountsChanged() {
            if (!conv.session?.fresh || !conv.chosenAccount.length || !conv.acc.available || conv.acc.account(conv.chosenAccount)) return;
            conv.chosenAccount = "";
            conv.accountPicked = false;
            conv.resolveRun();
        }
    }
    // "Use for new sessions in <folder>": this run becomes the folder's default; asked again on the
    // run that already is, it is cleared
    function keep(over) {
        const f = composer.keepFolder;
        if (!f.length || !conv.acc?.available) return;
        const r = Object.assign({ agent: conv.agent, account: conv.chosenAccount, model: conv.chosenModel, effort: conv.chosenEffort, mode: conv.chosenMode }, over);
        const entry = { account: r.account || null, model: r.model || null, effort: r.effort || null };
        const cur = conv.acc.defaults?.folders?.[f];
        const had = cur?.run?.[r.agent] ?? {};
        const same = cur && cur.agent === r.agent && (cur.mode ?? "") === r.mode
            && ["account", "model", "effort"].every(k => (had[k] ?? null) === entry[k]);
        if (same) conv.acc.setDefaults(f, { agent: null, mode: null, run: { [r.agent]: null } });
        else conv.acc.setDefaults(f, { agent: r.agent, mode: r.mode, run: { [r.agent]: entry } });
    }
    // Praxis's own preferences: the models lately picked, per agent (newest first, five)
    FileView {
        id: prefsFile
        path: `${Directories.state}/user/claude-prefs.json`
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
    }
    readonly property var prefs: {
        try { return JSON.parse(prefsFile.text() || "{}"); } catch (e) { return {}; }
    }
    function noteRecent(agent, id) {
        if (!id || id === "default") return;
        const p = Object.assign({ version: 1 }, conv.prefs);
        const recent = Object.assign({}, p.recent ?? {});
        recent[agent] = [id].concat((recent[agent] ?? []).filter(x => x !== id)).slice(0, 5);
        p.recent = recent;
        prefsFile.setText(JSON.stringify(p) + "\n");
    }
    // the turns whose changes were undone (their records, newest last, the last hundred): a card built again, after
    // a scroll or a restart, still says "Changes undone" rather than offering Undo on files that are already back
    readonly property var undoneRecs: conv.prefs.undone ?? []
    function noteUndone(rec) {
        const p = Object.assign({ version: 1 }, conv.prefs);
        p.undone = (p.undone ?? []).filter(x => x !== rec).concat([rec]).slice(-100);
        prefsFile.setText(JSON.stringify(p) + "\n");
    }
    // a process that ended because its sign-in is gone: { reason, text, images, files } of the
    // message it was given, for Send again once the account is back
    property var authLost: null
    // why a session's process crashed (session id -> text): the 8 s error line was gone before anyone came back to
    // it, and a crash in another session never showed. Kept until that session's next message, or Dismiss.
    property var crashes: ({})
    // agent-host's session state says ended "oom" / "memoryLimit" until the session's next process starts: so said also when the
    // exit came while Praxis was away
    readonly property string oomWords: "This session ran out of memory and was stopped."
    readonly property string crashNote: conv.session ? (conv.crashes[conv.session.id] ?? (conv.live?.ended === "memoryLimit" ? "Stopped to keep the computer smooth — this session hit its memory limit." : conv.live?.ended === "oom" ? conv.oomWords : "")) : ""
    // "" (a message sent, or Dismiss) stands over what the state still says until its next process
    function setCrash(id, text) {
        conv.crashes = Object.assign({}, conv.crashes, { [id]: text });
    }
    // a process stopped for memory ("oom" | "memoryLimit"): { kind, text, images, files } for Send again
    property var memEnded: null
    property var lastSent: null
    // the list's head (the session's large title) is out of sight: trigger early before top-line shear
    readonly property bool headAway: (conv.session?.fresh ?? false) || conv.more || !list.headerItem
        || (list.contentY - list.originY) > 20
    property var questionBox: null    // the question card on top, while one is open: the box answers it
    // ── going back, and asking aside ──────────────────────────────────────────
    // Both are requests to the session's own process (Claude Code's rewind_conversation /
    // rewind_files / side_question, through agent-host). A session the host does not hold yet is
    // opened (resumed, nothing sent) first; if that fails the error shows and `failed` (if given) is
    // called with it, so what waited on the session does not wait for ever.
    function ensureHosted(then, failed) {
        const s = conv.session;
        if (!s || s.fresh) return;
        if (conv.live) { then(); return; }
        conv.host.request({ op: "start", cwd: s.cwd, resume: s.id, mode: conv.chosenMode }, m => {
            if (m.ev === "started") then();
            else {
                const why = m.message ?? "Could not open the session.";
                conv.error = why;
                errorFade.restart();
                if (failed) failed(why);
            }
        });
    }
    function lastUserRec() {
        if (conv.lean) return conv.lastRec;
        for (let i = conv.items.length - 1; i >= 0; i--)
            if (conv.items[i].role === "user" && (conv.items[i].rec ?? "").length) return conv.items[i].rec;
        return "";
    }
    // A Claude Code fork before its first message has no transcript of its own (Claude Code writes it then, under the
    // fork's id, with the history it carries): the session it was forked from is shown instead, read-only (no going
    // back, no undo). That session's id while it lasts, else "".
    property string borrowedFrom: ""
    property string rewindAt: ""      // the message whose "go back" question is open
    property var rewindFiles: null    // what putting files back would change (a dry run), null while it is asked
    property bool rewinding: false
    // Claude Code writes the rewind into the transcript only with the next message: until then the
    // file still reads as before, so the cut is kept here (session -> the message it went back to)
    property var cuts: ({})
    function askRewind(rec) {
        conv.rewindAt = rec;
        conv.rewindFiles = null;
        const id = conv.session.id;
        conv.ensureHosted(() => conv.host.request({ op: "rewind_files", id: id, message: rec, dry: true }, m => {
            if (conv.rewindAt === rec) conv.rewindFiles = m.ev === "control" ? (m.response ?? {}) : { canRewind: false };
        }), () => { if (conv.rewindAt === rec) conv.rewindFiles = { canRewind: false }; });
    }
    function doRewind(rec, withFiles) {
        const id = conv.session.id;
        const lastSeen = conv.lastUserRec();
        conv.rewinding = true;
        const fail = why => { conv.rewinding = false; conv.rewindAt = ""; conv.error = why; errorFade.restart(); };
        const back = () => conv.host.request({ op: "rewind", id: id, message: rec, lastSeen: lastSeen }, m => {
            if (m.ev !== "control" || !m.response?.rewound) { fail(`Could not go back: ${m.message ?? m.response?.error ?? "no answer"}`); return; }
            conv.rewinding = false;
            conv.rewindAt = "";
            conv.cuts = Object.assign({}, conv.cuts, { [id]: rec });
            conv.applyCut();
            composer.addText(m.response.prefillText ?? "");
            conv.loadChanges();
        });
        conv.ensureHosted(() => {
            if (!withFiles) { back(); return; }
            conv.host.request({ op: "rewind_files", id: id, message: rec }, m => {
                if (m.ev !== "control" || m.response?.canRewind === false) { fail(`Could not put the files back: ${m.message ?? m.response?.error ?? "no answer"}`); return; }
                back();
            });
        }, fail);
    }
    // the conversation as it stands after a rewind: everything from the message it went back to
    function applyCut() {
        const s = conv.session;
        const rec = s ? conv.cuts[s.id] : undefined;
        if (!rec) return;
        // a lean host cuts its own items, and says when the message is no longer there (dropCut)
        if (conv.lean) { conv.resync(false, rec); return; }
        const at = conv.items.findIndex(i => i.role === "user" && i.rec === rec);
        if (at < 0) { conv.dropCut(s.id); return; }
        conv.items = conv.items.slice(0, at);
        if (conv.rowsFromHost) conv.resync(false, rec);
        else conv.sync();
    }
    // the transcript has the rewind itself now (the message is off its branch)
    function dropCut(id) {
        const c = Object.assign({}, conv.cuts);
        delete c[id];
        conv.cuts = c;
    }
    // an answer to a card: one the session can no longer take says so instead of vanishing
    function answer(req) {
        conv.host.request(req, m => {
            if (m.ev !== "error") return;
            conv.error = m.message === "no such request" ? "That request had already closed, so your answer was not used."
                : `Your answer did not reach ${conv.agentName}: ${m.message ?? "no reply"}`;
            errorFade.restart();
        });
    }
    property int hoverTurn: -1        // the turn under the pointer: its footer shows
    // the same for a finger: a tap on a row shows its actions (a touch screen has no hover), a tap again hides them
    property int touchIndex: -1
    property int touchTurn: -1
    // Undo on a turn's changes card: the files go back to how they were before that turn's message
    function undoTurn(rec, done) {
        const id = conv.session.id;
        conv.ensureHosted(() => conv.host.request({ op: "rewind_files", id: id, message: rec }, m => {
            const ok = m.ev === "control" && m.response?.canRewind !== false && !m.response?.error;
            if (!ok) { conv.error = `Could not undo: ${m.message ?? m.response?.error ?? "no answer"}`; errorFade.restart(); }
            if (ok) conv.noteUndone(rec);
            done(ok);
            conv.loadChanges();
        }), () => done(false));
    }
    property var asideThread: []      // [{ question, response, pending, error, ticket }]
    property int asideTickets: 0      // each question's own number: a reply lands only on the entry it was asked for
    function askAside(q) {
        const s = conv.session;
        if (!s || s.fresh) return;
        const history = conv.asideThread.filter(e => (e.response ?? "").length).map(e => ({ question: e.question, response: e.response }));
        const at = conv.asideThread.length;
        const ticket = ++conv.asideTickets;
        conv.asideThread = conv.asideThread.concat([{ question: q, pending: true, ticket: ticket }]);
        const id = s.id;
        conv.ensureHosted(() => conv.host.request({ op: "side_question", id: id, question: q, history: history }, m => {
            if (!conv.session || conv.session.id !== id || conv.asideThread[at]?.ticket !== ticket) return;
            const t = conv.asideThread.slice();
            t[at] = m.ev === "control" ? { question: q, ticket: ticket, response: m.response?.response ?? "" } : { question: q, ticket: ticket, error: m.message ?? "No answer came." };
            conv.asideThread = t;
        }), why => {
            if (!conv.session || conv.session.id !== id || conv.asideThread[at]?.ticket !== ticket) return;
            const t = conv.asideThread.slice();
            t[at] = { question: q, ticket: ticket, error: why };
            conv.asideThread = t;
        });
    }
    // Files' map: the places this session changed (their names link in the agent's words) and the one picked, which
    // narrows the conversation to what is about it
    property var livefs: null
    property string about: ""          // the picked place's name, said in the bar
    property string aboutRel: ""       // its folder from the session's folder
    signal aboutCleared()
    signal placeOpened(string rel)
    signal compareAsked(string rel)    // a file changed in both places (a copy's Keep): yours beside your agent's
    readonly property string placesKey: {
        const cwd = conv.session?.cwd ?? "";
        const set = {};
        const dirOf = r => r.includes("/") ? r.substring(0, r.lastIndexOf("/")) : "";
        const add = rel => { if (!rel || rel.startsWith("~") || rel.startsWith("/")) return; const n = rel.split("/").pop(); if (n.length >= 3) set[n] = rel; };
        for (const t of conv.changes?.fs ?? []) {
            if (t.undone) continue;
            for (const m of t.moved ?? []) add(dirOf(m[1]));
            for (const p of t.made ?? []) add(dirOf(p));
            for (const d of t.madeDirs ?? []) add(d);
        }
        for (const r of conv.livefs ?? []) {
            if (!r || r.cant || !cwd.length) continue;
            const pre = r.dir === cwd ? "" : r.dir.startsWith(cwd + "/") ? r.dir.substring(cwd.length + 1) + "/" : null;
            if (pre === null) continue;
            for (const m of r.moved ?? []) add(dirOf(pre + m[1]));
            for (const m of r.made ?? []) add(dirOf(pre + (Array.isArray(m) ? m[0] : m)));
            for (const d of r.madeDirs ?? []) add(pre + d);
        }
        for (const r of conv.lean ? conv.markRels : []) add(r);
        if (!conv.lean) for (const it of conv.items) {
            if (it.kind !== "tool" || it.tool !== "mcp__tacit__mark" || !it.mark?.path || !cwd.length) continue;
            const a = String(it.mark.path).replace(/\/+$/, "");
            if (a.startsWith(cwd + "/")) { const r = a.substring(cwd.length + 1); add(/\.[^/.]+$/.test(r) ? dirOf(r) : r); }
        }
        return JSON.stringify(Object.keys(set).sort().map(n => ({ name: n, rel: set[n] })));
    }
    // set only when the places change: every text row re-renders for it
    property var places: []
    onPlacesKeyChanged: conv.places = JSON.parse(conv.placesKey)
    // ── a session on a copy (agent-host `copy`): what it changed waits for Keep ──
    readonly property string copyOf: conv.live?.copy?.of ?? conv.session?.copyOf ?? ""
    property var copyState: null
    readonly property bool copyKept: keepBar.item?.kept ?? false   // the Keep bar says "Kept" (until the next message)
    property var checks: ({})
    readonly property var claims: {
        if (conv.derived) return conv.derived.claims;
        const out = [], seen = {};
        for (const it of conv.items) {
            if (it.kind !== "tool" || it.tool !== "mcp__tacit__claim" || !it.claim?.words || seen[it.claim.words]) continue;
            seen[it.claim.words] = true;
            out.push({ words: String(it.claim.words), check: String(it.claim.check ?? "") });
        }
        return out;
    }
    function loadCopy() {
        const id = conv.session?.id ?? "";
        if (!conv.copyOf.length || !id.length) { conv.copyState = null; return; }
        // a refresh keeps the files Keep said changed in both places, while they are still not kept (closing the
        // agent's process for Keep refreshes the state and dropped them)
        conv.host.request({ op: "copy_state", id: id }, m => {
            if (conv.session?.id !== id || m.ev !== "copy") return;
            const left = (conv.copyState?.conflicts ?? []).filter(p => (m.files ?? []).some(f => f.path === p));
            conv.copyState = left.length ? Object.assign({}, m, { conflicts: left, conflictInfo: (conv.copyState?.conflictInfo ?? []).filter(c => left.includes(c.path)) }) : m;
        });
    }
    onCopyOfChanged: conv.loadCopy()
    function keepCopy(skip, theirs, merge) {
        const id = conv.session.id;
        conv.host.request({ op: "keep", id: id, skip: skip ?? [], theirs: theirs ?? [], merge: merge ?? [] }, m => {
            if (conv.session?.id !== id) return;
            if (keepBar.item) keepBar.item.keeping = false;
            if (m.ev === "copy" && m.kept === false) { conv.copyState = Object.assign({}, conv.copyState, { conflicts: m.conflicts ?? [], conflictInfo: m.conflictInfo ?? [] }); return; }
            if (m.ev === "copy" && m.kept) { if (keepBar.item) { keepBar.item.kept = true; keepBar.item.keptCommits = m.commits ?? 0; keepBar.item.pushError = ""; } conv.loadCopy(); conv.loadChanges(); return; }
            conv.error = m.message ?? "Could not keep it.";
            errorFade.restart();
        });
    }
    // the last Keep put back: your files as they were, your agent's work waiting in the copy again
    function undoKeep() {
        const id = conv.session.id;
        conv.host.request({ op: "undo_keep", id: id }, m => {
            if (conv.session?.id !== id) return;
            if (m.ev === "copy" && m.undone) { if (keepBar.item) { keepBar.item.kept = false; keepBar.item.undoLost = m.lost ?? []; } conv.loadCopy(); conv.loadChanges(); return; }
            conv.error = m.message ?? "Could not put it back.";
            errorFade.restart();
        });
    }
    function throwCopy() {
        const id = conv.session.id;
        conv.host.request({ op: "throw", id: id }, m => { if (conv.session?.id === id) { if (m.ev === "error") { conv.error = m.message ?? "Could not throw it away."; errorFade.restart(); } conv.loadCopy(); } });
    }
    function pushCopy() {
        const id = conv.session.id;
        conv.host.request({ op: "push", id: id }, m => {
            if (conv.session?.id !== id) return;
            const bad = (m.pushed ?? []).filter(p => !p.ok);
            // a failed push stays waiting in the bar with git's reason, to try again; a sent one ends the bar
            if (keepBar.item) {
                keepBar.item.pushError = m.ev === "error" ? (m.message ?? "") : bad.length ? (bad[0].line ?? "") : "";
                if (!keepBar.item.pushError.length) keepBar.item.kept = false;
            }
            conv.loadCopy();
        });
    }
    // the copy as it is now: a check's result stands for this, and goes when the work changes
    readonly property string copyPrint: JSON.stringify([conv.copyState?.commits ?? [], conv.copyState?.files ?? []])
    onCopyPrintChanged: conv.checks = ({})
    function runCheck(words, command) {
        if (Object.values(conv.checks).some(c => c.running)) return;
        const id = conv.session.id;
        conv.checks = Object.assign({}, conv.checks, { [words]: { running: true } });
        conv.host.request({ op: "check", id: id, command: command }, m => {
            if (conv.session?.id !== id) return;
            conv.checks = Object.assign({}, conv.checks, { [words]: { running: false, ok: m.ok === true, tail: String(m.tail ?? m.message ?? "") } });
        });
    }
    // ── the plan's limits (agent-host remembers Claude Code's rate_limit_event per account) ──
    readonly property string accountId: conv.live?.account || conv.chosenAccount || (conv.acc?.defaultAccount(conv.agent)?.id ?? "")
    // billed to an API key: Claude Code said so (agent-host "billing"), or the account signs in with a key or a Console
    // login. The plan's limits are not this session's, even when the same account has some from its plan days
    readonly property bool billedToKey: conv.live?.billing === "key"
        || (conv.acc ? conv.acc.accountsOf(conv.agent).some(x => x.id === conv.accountId && (x.use === "key" || x.use === "console")) : false)
    readonly property var limitsNow: conv.billedToKey ? null : (conv.host.limits[conv.accountId] ?? null)
    readonly property var otherAccounts: (conv.acc ? conv.acc.accountsOf(conv.agent) : [])
        .filter(x => x.id !== conv.accountId && conv.acc.stepOf(conv.agent, x.id) === "ready" && x.use !== "key"
                     && !Limits.limited(conv.host.limits[x.id] ?? null)).map(x => ({ id: x.id, label: x.label }))
    // Continue at the reset: kept by agent-host per session (it survives switching sessions and restarts, waits for
    // the latest used-up window, and sends "Continue." itself once the session is free)
    readonly property real continueAt: conv.live?.continueAt ?? 0
    function armContinue(on) {
        conv.host.request({ op: "continue_at", id: conv.session.id, at: on ? (Limits.worst(conv.limitsNow)?.resetsAt ?? 0) : 0 }, m => {
            if (m.ev === "error") { conv.error = m.message ?? "Could not set that."; errorFade.restart(); }
        });
    }
    function switchAccount(id, label) {
        const sid = conv.session.id;
        conv.host.request({ op: "set_account", id: sid, account: id }, m => {
            if (conv.session?.id !== sid) return;
            if (m.ev === "error") { conv.error = m.message ?? "Could not switch accounts."; errorFade.restart(); return; }
            conv.chosenAccount = id;
            if (conv.continueAt > 0) conv.armContinue(false);
            conv.send("Continue.", [], []);
        });
    }
    signal helperOpened(string id)
    // a helper session's parent: from the host while it runs, from the list after a restart
    readonly property string parentId: conv.live?.parent || conv.session?.parent || ""
    property var titleOf: id => ""      // claude.qml: a session's title by id
    readonly property string parentTitle: conv.parentId.length ? (conv.titleOf(conv.parentId) || "another session") : ""
    signal agentOpened(string agent)
    signal runOpened(string run)
    signal swarmOpened(string swarm)
    signal stopTask(string task)
    signal agentsToggled()
    signal pinToggled()
    signal changesViewed(var edits)   // a turn's card: that turn's edits, for the review
    signal reviewToggled()
    signal filesToggled()
    signal started(var session)
    signal folderChosen(string path)
    signal browseFolderRequested()
    signal browseFilesRequested()

    readonly property var live: conv.session && !conv.session.fresh ? (conv.host.live[conv.session.id] ?? null) : null
    // stopped by its plan's usage limit (agent-host's limited): "Limit reached · back at 14:00", as the rail says it
    readonly property string limit: Limit.of(conv.live)
    readonly property var terminal: conv.session && !conv.session.fresh ? (conv.host.terminals[conv.session.id] ?? null) : null
    // a turn agent-host's previous process is finishing (Host.leftovers): followed, and a message waits for its end
    readonly property var leftover: conv.session && !conv.session.fresh ? (conv.host.leftovers[conv.session.id] ?? null) : null
    // gone, its process has ended: its last rows are read once more, as after an exit of the host's own (the follow
    // timer stops with it, and what it wrote since the last read stayed off screen until the next message), and what
    // waits in the queue goes (sendQueued holds it while the leftover is listed)
    onLeftoverChanged: if (conv.leftover === null) { followSoon.restart(); conv.sendQueued(); }
    readonly property bool running: (conv.live !== null && (conv.live.alive || conv.live.state !== "idle")) || conv.terminal !== null || conv.leftover !== null
    readonly property bool working: (conv.live !== null && conv.live.state === "working") || (conv.terminal !== null && conv.terminal.status === "busy")
        || (conv.leftover !== null && conv.leftover.status === "busy")
    // Open in a terminal: followed here, not typed into (two processes would write one conversation). The host
    // holding it too no longer unlocks it once the roster can tell its own processes from a terminal (`checked`).
    readonly property bool locked: conv.terminal !== null && (conv.live === null || conv.terminal.checked === true)
    readonly property var pending: conv.live ? (conv.live.pending ?? []) : []
    // The cards, a row per request: every announcement of the session brings a new pending array, and a Repeater
    // on it would build each card again, losing the answers picked or typed so far. A card is kept for as long as its
    // request is pending, and looks its entry up by the request's id.
    ListModel { id: askRows }
    function syncAsks() {
        const ids = conv.pending.map(p => p.request);
        for (let i = askRows.count - 1; i >= 0; i--) if (!ids.includes(askRows.get(i).request)) askRows.remove(i);
        ids.forEach((id, i) => { if (i >= askRows.count || askRows.get(i).request !== id) askRows.insert(i, { request: id }); });
        while (askRows.count > ids.length) askRows.remove(askRows.count - 1);
    }
    onPendingChanged: conv.syncAsks()
    // Arena editorial measure: 580–760px calm reading column that breathes on wide sheets and fits cleanly beside docked Review
    readonly property real columnWidth: Math.max(0, Math.min(conv.width - 56, Math.max(580, Math.min(760, conv.width * 0.72))))
    readonly property var lastItem: conv.items.length ? conv.items[conv.items.length - 1] : null
    // The newest turn's steps still without a result: several run at once (a slow command beside a quick read,
    // whose result used to end the slow one's "running"). They run while the turn is open; with it over, only an
    // agent's does (a subagent still working in the background) - a step left by a process that died mid-way
    // kept the session "working" for good.
    readonly property var openSteps: {
        if (conv.derived) return conv.derived.openSteps;
        const out = [];
        for (let i = conv.items.length - 1; i >= 0; i--) {
            const it = conv.items[i];
            if (it.role === "user") break;
            if (it.kind === "tool" && it.result === undefined && !it.error) out.push(it);
        }
        return out;
    }
    readonly property var runningIds: !conv.running ? [] : conv.openSteps
        .filter(s => conv.turnOpen || conv.working || s.tool === "Agent" || s.tool === "Task").map(s => s.id)
    readonly property bool stepRunning: conv.runningIds.length > 0
    readonly property bool busy: conv.working || conv.stepRunning
    // The agent's own process is in a turn (working, or waiting on a permission answer): only then does a
    // message wait, and the run stop for it. `busy` alone also holds while a step shown has no result yet -
    // a subagent still running in the background after its turn ended - and a message sent then sat queued.
    readonly property bool turnOpen: (conv.live !== null && conv.live.state !== "idle") || (conv.leftover !== null && conv.leftover.status === "busy")
    // A turn that ended has taken the message that started it, whether or not its row was seen arriving: a stuck
    // sendingNow held every message sent while it worked unsent for good (2026-11-08)
    onTurnOpenChanged: { conv.testLog(`turnOpen ${conv.turnOpen}`); if (!conv.turnOpen) conv.sendingNow = false; conv.sendQueued(); }
    // open in a terminal that only the window list knows of (Codex, pi or opencode; Claude Code's are in the roster)
    property bool elsewhere: false
    // The sessions whose turn agent-host was last seen running, kept on disk (a sign-out stops the host and this app
    // together). One comes off once the host shows it idle (its turn ended, was stopped or its process died) or Claude
    // Code's roster shows it in a terminal; one still here that the host no longer runs lost its turn with the host.
    FileView { id: turnsFile; path: `${Directories.state}/user/claude-open-turns.json`; printErrors: false; onLoaded: { try { const v = JSON.parse(turnsFile.text() || "[]"); if (Array.isArray(v)) conv.openTurns = v; } catch (e) {} } }
    property var openTurns: { try { const v = JSON.parse(turnsFile.text() || "[]"); return Array.isArray(v) ? v : []; } catch (e) { return []; } }
    function noteTurns() {
        const live = conv.host.live, t = conv.host.terminals;
        const ids = conv.openTurns.filter(id => !live[id] && !t[id]).concat(Object.keys(live).filter(id => live[id].state !== "idle"));
        const now = ids.filter((id, i) => ids.indexOf(id) === i).sort();
        if (JSON.stringify(now) === JSON.stringify(conv.openTurns)) return;
        conv.openTurns = now;
        turnsFile.setText(JSON.stringify(now) + "\n");
    }
    // The newest turn was cut off: the transcript ends on your message, a step with no result or a thought, agent-host
    // was running that turn when last seen (openTurns) and does not know the session now (it stopped since, as a
    // sign-out stops it with the agents it ran), and no terminal or previous host's process has it. A session the host
    // never ran says nothing: a terminal Praxis cannot see (opencode, Codex under tmux) may still hold it, and a Codex
    // turn stopped while it thought ends the same way. Said once the host is back and its roster has answered, not
    // while a message is on its way; the next message resumes the session.
    readonly property bool cutOff: {
        const s = conv.session;
        if (!s || s.fresh || conv.shownSession !== s || conv.offset < 0 || !conv.openTurns.includes(s.id)) return false;
        if (conv.live !== null || conv.running || conv.elsewhere || !conv.host.connected || !conv.host.rosterAnswered) return false;
        if (conv.pendingUser.length || conv.sendingNow || conv.queued.length) return false;
        for (let i = conv.items.length - 1; i >= 0; i--) {
            const it = conv.items[i];
            if (it.kind === "queue") continue;
            return (it.role === "user" && (it.kind === "text" || it.kind === "image")) || it.kind === "thinking"
                || (it.kind === "tool" && it.result === undefined && !it.error);
        }
        return false;
    }

    // ── items → blocks (one list row each) ─────────────────────────────────
    // a step's check, worked out once per result (build runs on every follow)
    property var proofCache: ({})
    property int lastProofHost: -1    // the newest proof row, in the host's numbering (lean) or the model's
    readonly property int lastProofIndex: conv.lastProofHost >= conv.rowsSkip ? conv.lastProofHost - conv.rowsSkip : -1
    function checkOf(it) {
        const key = `${it.id ?? ""}|${it.result === undefined ? "" : String(it.result).length}`;
        const c = conv.proofCache[key];
        if (c !== undefined) return c;
        const k = Proof.kind(it);
        const v = k ? Object.assign({ kind: k }, Proof.outcome(it, k)) : null;
        conv.proofCache[key] = v;
        return v;
    }
    // a step, shown: the line that holds it opens, the step opens, and the view goes to it
    property string revealWant: ""
    onPagingChanged: if (!conv.paging && conv.revealWant.length) { const id = conv.revealWant; conv.revealWant = ""; conv.revealStep(id); }
    function revealStep(id) {
        if (!id.length) return;
        if (conv.lean) {
            conv.lookup({ step: id }, m => {
                if ((m.at ?? -1) < 0) return;
                // a read-back already under way (scrolling up, Earlier): this step is shown once it is in
                if (m.at < conv.rowsSkip && conv.paging) { conv.revealWant = id; return; }
                const show = () => {
                    const i = m.at - conv.rowsSkip;
                    if (i < 0 || i >= blockModel.count) return;
                    if (m.type === "activity" && m.first.length && !conv.openIds[`line:${m.first}`]) conv.toggleOpen(`line:${m.first}`);
                    if (!conv.openIds[id]) conv.toggleOpen(id);
                    list.positionViewAtIndex(i, ListView.Center);
                };
                if (m.at >= conv.rowsSkip) { show(); return; }
                // reading back: the end is not followed (nor trimmed) until the step is shown
                list.atEnd = false;
                toEnd.stop();
                toEndAgain.stop();
                conv.paging = true;
                conv.readBack(m.at, () => { conv.paging = false; show(); });
            });
            return;
        }
        for (let i = 0; i < blockModel.count; i++) {
            const b = JSON.parse(blockModel.get(i).json);
            const tools = b.tools ?? (b.item ? [b.item] : []);
            if (!tools.some(t => t.id === id)) continue;
            const first = (tools.find(t => t.kind !== "thinking") ?? tools[0])?.id ?? "";
            if (b.type === "activity" && first.length && !conv.openIds[`line:${first}`]) conv.toggleOpen(`line:${first}`);
            if (!conv.openIds[id]) conv.toggleOpen(id);
            list.positionViewAtIndex(i, ListView.Center);
            return;
        }
    }
    function build(items) {
        const out = [];
        let run = [];
        let no = 0;   // the turn each block belongs to: hovering any of a turn's rows shows its footer
        const push = b => { b.turn = no; out.push(b); };
        const flush = () => {
            // thoughts alone between two pieces of prose fold into the turn's step line before them (a line of
            // their own repeated the next sentence); the turn's first thought, with nothing before it, stays
            const back = run.length && run.every(t => t.kind === "thinking")
                ? out.slice().reverse().find(b => b.turn === no && b.type === "activity") : null;
            if (back) back.tools = back.tools.concat(run);
            else if (run.length) push({ type: "activity", tools: run });
            run = [];
        };
        // a turn's end: what it changed in files, then its footer (the model, how long it took,
        // when, and all its prose for copying)
        let turn = null;
        // what each turn's commands changed (agent-host "fs", keyed by when the turn was sent), matched by time
        const fsLeft = (conv.changes?.fs ?? []).slice();
        const close = () => {
            if (turn) {
                // what the turn checked, or that it checked nothing, when it changed code
                // commands changed code too: what the turn's changes record says (agent-host's fs, by time)
                const fsCode = fsLeft.some(f => (f.turn ?? 0) >= turn.start - 15000 && (f.turn ?? 0) <= turn.end + 5000
                                                && ["made", "replaced", "inplace"].some(k => (f[k] ?? []).some(p => Proof.isCode(p))));
                if (fsCode && turn.codeAt < 0) turn.codeAt = turn.step + 1;
                if (turn.codeAt >= 0 || turn.checks.length)
                    push({ type: "proof", code: turn.codeAt >= 0,
                           checks: turn.checks.map(c => Object.assign({}, c, { stale: turn.codeAt >= 0 && c.at < turn.codeAt })) });
                const files = Object.values(turn.files);
                if (files.length) push({ type: "changes", files: files, rec: turn.rec, edits: turn.edits,
                                         add: files.reduce((a, f) => a + f.add, 0), del: files.reduce((a, f) => a + f.del, 0) });
                const fi = fsLeft.findIndex(f => (f.turn ?? 0) >= turn.start - 15000 && (f.turn ?? 0) <= turn.end + 5000);
                if (fi >= 0) push({ type: "fschanges", fs: fsLeft.splice(fi, 1)[0] });
                if (turn.text.length) push({ type: "footer", model: turn.model, secs: Math.round((turn.end - turn.start) / 1000), ts: turn.end, text: turn.text.join("\n\n") });
            }
            turn = null;
        };
        // steps (tool calls and thinking) between two pieces of prose fold into one Activity group,
        // so the answers carry the page and the process stays one quiet block
        let emittedSwarm = false;
        for (const it of items) {
            if (turn && it.ts > 0) turn.end = Math.max(turn.end, it.ts);
            if (turn && it.kind === "tool" && it.error !== true && (it.files ?? []).length) turn.edits.push(it);
            // proof of done: the commands that check work (tests, types, lint, builds) and the last change to code
            if (turn && it.kind === "tool") {
                turn.step++;
                if ((it.error !== true && (it.files ?? []).some(f => Proof.isCode(f.path))) || Proof.changesCode(it)) turn.codeAt = turn.step;
                const c = conv.checkOf(it);
                if (c) turn.checks.push(Object.assign({ id: it.id ?? "", cmd: String(it.input ?? it.summary ?? "").split("\n")[0].substring(0, 160), desc: String(it.desc ?? ""), at: turn.step }, c));
            }
            if (turn && it.kind === "tool" && it.error !== true)
                for (const f of it.files ?? []) {
                    const e = turn.files[f.path] ?? (turn.files[f.path] = { path: f.path, add: 0, del: 0 });
                    e.kind = Words.kindOver(e.kind, Words.fileKind(it, f));
                    e.add += f.add ?? 0;
                    e.del += f.del ?? 0;
                }
            if (it.kind === "tool" && (it.tool === "Agent" || it.tool === "Task")) {
                flush();
                const last = out[out.length - 1];
                if (last && last.type === "agents") last.calls.push(it);
                else push({ type: "agents", calls: [it] });
                continue;
            }
            if (it.kind === "tool" && it.tool === "Workflow") { flush(); push({ type: "workflow", item: it }); continue; }
            if (it.kind === "tool" && it.tool === "Swarm" && !emittedSwarm) { emittedSwarm = true; flush(); push({ type: "swarm", item: it }); continue; }
            // a question to you is part of the conversation, not a step
            // a helper your agent started: its own row, with what it is doing now
            if (it.kind === "tool" && it.tool === "mcp__tacit__hand_over") { flush(); push({ type: "helper", item: it }); continue; }
            if (it.kind === "tool" && (it.tool === "AskUserQuestion" || it.tool === "mcp__tacit__choose" || it.tool === "mcp__tacit__mark" || it.tool === "mcp__tacit__claim" || it.tool === "mcp__tacit__wait")) { flush(); push({ type: "tool", item: it }); continue; }
            // Claude Code looking up Tacit's own tools before it uses them: plumbing, not a step
            if (it.kind === "tool" && it.tool === "ToolSearch" && /mcp__tacit__/.test(it.summary ?? "")) continue;
            if (it.kind === "tool" && it.tool === "mcp__tacit__claim") continue;
            if (it.kind === "tool" || it.kind === "thinking") { run.push(it); continue; }
            if (it.kind === "result") continue;
            if (it.kind === "queue") continue;   // Claude Code's queue: shown above the box, not as rows
            flush();
            // the host's "An agent reported back" / 'Agent "…" finished' under a turn that shows its agents: each
            // agent's row already says it finished (three centred lines said it again)
            if (it.kind === "note" && /^(An agent reported back|Agent .* finished)$/.test(it.text ?? "") && out.some(b => b.turn === no && b.type === "agents")) continue;
            if (it.kind === "note") push({ type: "note", text: it.text });
            else if (it.role === "user") {
                const last = out[out.length - 1];
                const ts = it.ts ?? 0;
                // A message's image blocks are written either side of its text, and both halves carry
                // the message's own timestamp: one message stays one bubble whichever comes first.
                const same = last && last.type === "user" && last.ts === ts;
                if (it.kind === "image") {
                    if (same) { last.images = (last.images ?? []).concat(it.images ?? []); continue; }
                    close();
                    no++;
                    push({ type: "user", text: "", mono: false, images: it.images ?? [], ts: ts, rec: it.rec ?? "" });
                    turn = { start: ts, end: ts, model: "", text: [], files: {}, edits: [], rec: it.rec ?? "", checks: [], step: 0, codeAt: -1 };
                    continue;
                }
                // the desktop context the notch sends after a question is not part of what you said, nor are the lines
                // agent-host and Praxis add for the agent (what you did with its copy, its helpers, the folder you look at)
                const said = it.text.replace(/\s*<desktop-context>[\s\S]*<\/desktop-context>\s*$/, "")
                    .replace(/^(\((The person (kept|threw away) your|Your helpers finished:|agent-host restarted: your helpers)[^\n]*\)\n+)+/, "")
                    .replace(/\n+\(I am looking at the folder [^\n]* in Praxis\.\)\s*$/, "");
                // the folder changed under a session on a copy: agent-host told the agent, and it carried on
                const relaid = /^Your folder changed while you worked \((.*)\)\. Your earlier changes are still in place; carry on\.$/.exec(said);
                if (relaid) {
                    close();
                    no++;
                    push({ type: "note", text: `Your folder changed while your agent worked (${relaid[1]}). It carried on over the new state.` });
                    turn = { start: ts, end: ts, model: "", text: [], files: {}, edits: [], rec: it.rec ?? "", checks: [], step: 0, codeAt: -1 };
                    continue;
                }
                if (same && !last.text.length) { last.text = said; last.mono = it.kind === "command"; last.rec = it.rec ?? last.rec; if (turn) turn.rec = last.rec; continue; }
                close();
                no++;
                // a helper's first message is its parent agent's hand over, not something you said
                if ((conv.parentId ?? "").length && !out.some(b => b.type === "user" || b.type === "handed")) push({ type: "handed", text: said, ts: ts });
                else push({ type: "user", text: said, mono: it.kind === "command", images: it.images ?? [], ts: ts, rec: it.rec ?? "" });
                turn = { start: ts, end: ts, model: "", text: [], files: {}, edits: [], rec: it.rec ?? "", checks: [], step: 0, codeAt: -1 };
            } else if (it.kind === "text") {
                if (turn) { turn.text.push(it.text); if (it.model) turn.model = it.model; }
                for (const b of conv.blocksOf(it.text)) push(Object.assign({}, b));
            }
        }
        flush();
        if (!conv.busy) close();
        // only the newest turn's changes can be undone: an older turn's are under later ones
        let lastUser = -1;
        for (let i = out.length - 1; i >= 0 && lastUser < 0; i--) if (out[i].type === "user") lastUser = i;
        for (let i = lastUser + 1; i < out.length; i++) if (out[i].type === "changes") { out[i].latest = true; break; }
        // the agent's words between its steps are working notes, in the step lines' quieter ink; its answer is the
        // prose after the turn's last step, in full ink (in a long run the answer read like one more note)
        const lastStep = {}, changed = {};
        out.forEach((b, i) => {
            if (["activity", "agents", "workflow", "swarm", "tool"].includes(b.type)) lastStep[b.turn] = i;
            if (b.type === "changes") changed[b.turn] = true;
        });
        out.forEach((b, i) => {
            if ((b.type === "text" || b.type === "code") && lastStep[b.turn] !== undefined && i < lastStep[b.turn]) b.note = true;
            // a finished turn's edits are said once, in its changes line with Undo (they were said twice)
            if (b.type === "activity" && changed[b.turn]) b.editsSaid = true;
            if (b.type === "text" && i > 0 && out[i - 1].type === "agents") b.gap = true;
        });
        return out.filter(b => b.type !== "text" || b.content.length > 0);
    }
    // Splitting markdown is the cost in build(), and build() runs on every follow tick: prose is
    // split once and kept in a bounded 250-entry LRU cache. The blocks are read, never changed.
    property var mdCache: ({})
    property var mdCacheOrder: []
    function blocksOf(text) {
        let blocks = conv.mdCache[text];
        if (blocks) return blocks;
        blocks = StringUtils.splitMarkdownBlocks(text).map(b => b.type === "code"
            ? { type: "code", content: conv.dedent(b.content), lang: b.lang ?? "", indent: conv.indentOf(b.content) >= 2 ? 16 : 0 }
            : { type: "text", content: b.content.trim() });
        if (conv.mdCacheOrder.length >= 250) {
            const oldest = conv.mdCacheOrder.shift();
            if (oldest !== undefined) delete conv.mdCache[oldest];
        }
        conv.mdCache[text] = blocks;
        conv.mdCacheOrder.push(text);
        return blocks;
    }
    // a fence inside a list item keeps the list's indent on every line: that indent says it
    // belongs under the bullet, and the block is drawn there
    function indentOf(code) {
        const pads = code.replace(/\n+$/, "").split("\n").filter(l => l.trim().length).map(l => l.match(/^[ \t]*/)[0].length);
        return pads.length ? Math.min(...pads) : 0;
    }
    function dedent(code) {
        const lines = code.replace(/\n+$/, "").split("\n");
        const pads = lines.filter(l => l.trim().length).map(l => l.match(/^[ \t]*/)[0].length);
        const cut = pads.length ? Math.min(...pads) : 0;
        return lines.map(l => l.substring(Math.min(cut, l.match(/^[ \t]*/)[0].length))).join("\n");
    }
    // The blocks on screen, as built: a block made of the same items as last time is the same row,
    // and is not serialised again (that was most of a sync, a frame's worth on a long session).
    property var shownBlocks: []
    function sameBlock(a, b) {
        if (!a || !b) return false;
        const ka = Object.keys(a);
        if (ka.length !== Object.keys(b).length) return false;
        for (const k of ka) {
            const x = a[k], y = b[k];
            if (x === y) continue;
            if (Array.isArray(x) && Array.isArray(y) && x.length === y.length && x.every((v, i) => v === y[i])) continue;
            return false;
        }
        return true;
    }
    // Narrowed to one place: the turns that changed something in it (a path in it in their steps, their changes or
    // their notes), and any words that name it; the turn running now stays
    function narrow(blocks) {
        const rel = conv.aboutRel;
        if (!rel.length) return blocks;
        const cwd = conv.session?.cwd ?? "";
        const name = rel.split("/").pop();
        const paths = [`"${rel}/`, `"${rel}"`, `${cwd}/${rel}/`, `${cwd}/${rel}"`];
        const word = new RegExp(`(^|[^A-Za-z0-9_])${name.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}($|[^A-Za-z0-9_])`);
        const turns = {};
        for (const b of blocks) {
            const j = JSON.stringify(b);
            if (paths.some(p => j.includes(p))) turns[b.turn] = true;
        }
        const last = blocks.length ? blocks[blocks.length - 1].turn : -1;
        return blocks.filter(b => turns[b.turn] || (conv.busy && b.turn === last)
            || ((b.type === "text" || b.type === "user") && word.test(String(b.content ?? b.text ?? ""))));
    }
    onAboutRelChanged: if (conv.itemCount) conv.sync()
    // ── rows from agent-host (feature "rows", rows.rs): it builds the blocks as build() does and sends what changed;
    // a transcript read for this pane's view carries them, and `rows` asks again when what they depend on changes
    readonly property bool rowsFromHost: conv.host.features.includes("rows")
    // feature "lean" (rows.rs): no items come at all, each piece of content once. The rows carry what their lines show;
    // an opened line, a footer's copy, a step shown, a file's edits are read from the view (lookup), and what was read
    // off the items comes with the rows (count, ctx, lastRec, markRels, plan, hits) and the replies (waiting, users, ...)
    readonly property bool lean: conv.rowsFromHost && conv.host.features.includes("lean")
    property int hostCount: 0         // lean: the items the host's view holds (conv.items.length)
    // A live chat keeps a recent window of rows (owner 2026-10-31: "keep only the recent part of a long conversation in
    // memory and load older parts on scroll"): following at the end, the model holds at most rowsMax rows and lets the
    // oldest go down to rowsKeep; rowsSkip is how many of the host's rows come before it, read back as the view nears
    // them (moreRows) or by earlier(). Scrolled up, finding or narrowed to a place, nothing is let go of until the end is
    // followed again.
    property int rowsSkip: 0
    readonly property int rowsMax: 480
    readonly property int rowsKeep: 360
    // there is more before what is shown: older pages in the file, or rows let go of
    readonly property bool more: conv.start > 0 || conv.rowsSkip > 0
    readonly property int itemCount: conv.lean ? conv.hostCount : conv.items.length
    property real ctx: 0
    property string lastRec: ""
    property var markRels: []
    property var plan: null
    property int rowsRev: -1          // the host's revision of the rows in the model
    property int shownCount: 0        // rows in the model after the last apply (sync's prev.length)
    property string viewId: ""        // the transcript the view reads (a fork's preview reads the one it came from)
    property int staleReloads: 0
    // what agent-host read off the items (rows.rs derived): the newest turn's open steps, its start, the claims, and
    // what the side panel's panes read; null with an older host (they walk the items themselves then)
    property var derived: null
    function viewOf() {
        return { name: "conv", gen: conv.loadGen, lean: conv.lean, opts: { running: conv.running, working: conv.working, turnOpen: conv.turnOpen,
                 parent: conv.parentId.length > 0, about: conv.aboutRel, cwd: conv.session?.cwd ?? "", home: Quickshell.env("HOME"), find: conv.findQ } };
    }
    function resync(full, cut) {
        if (!conv.viewId.length) return;
        const gen = conv.loadGen;
        const id = conv.session?.id ?? "";
        const req = { op: "rows", id: conv.viewId, view: conv.viewOf(), full: !!full };
        if (cut) req.cut = cut;
        // all rows again for a lean view: following the end, only the newest window; else the rows from the first one held
        // (finding, narrowed or reading above: every model row keeps its place, earlier ones come back by find or on scroll)
        if (full && conv.lean) { req.keep = conv.rowsKeep; if (!conv.mayTrim()) req.from = conv.rowsSkip; }
        conv.host.request(req, m => {
            if (gen !== conv.loadGen || m.ev !== "rows") return;
            if (cut && m.cut === false) conv.dropCut(id);
            conv.applyRows(m.rows);
        });
    }
    // what a lean view holds and did not send (rows.rs lookup): q is { row } | { rows } | { find } | { step } | { edits, cwd,
    // keys } | { seen }. Every reply for this load reaches `done`, a stale or failed one too (callers take only what is in
    // it), so nothing that waits on one is left waiting
    function lookup(q, done) {
        if (!conv.viewId.length) { done({}); return; }
        const gen = conv.loadGen;
        conv.host.request(Object.assign({ op: "lookup", id: conv.viewId, view: { name: "conv", gen: gen } }, q), m => {
            if (gen === conv.loadGen) done(m.ev === "lookup" && !m.stale ? m : {});
        });
    }
    // MadeList's edits of a file, read from the view
    function editsOf(path, cwd, keys, done) { conv.lookup({ edits: path, cwd: cwd, keys: keys }, m => { if (m.edits) done(m.edits); }); }
    // the host's rows into the model: what sync() did with the blocks it built, for the rows that changed
    function applyRows(r) {
        if (!r) return;
        if (r.stale) {
            // the host's view is not what this pane holds (a follow's reply was dropped twice): read it again
            if (!conv.forkPreview && conv.staleReloads++ < 3) Qt.callLater(conv.load);
            return;
        }
        if (!r.reset && r.base !== conv.rowsRev) { conv.resync(true); return; }
        const prevLen = conv.shownCount;
        const atEnd = list.atYEnd || list.contentHeight <= list.height + 4;
        // no more rows than were let go of (the conversation narrowed to a place, a rewind): the window again
        if (!r.reset && conv.rowsSkip > 0 && r.n <= conv.rowsSkip) { conv.resync(true); return; }
        if (r.reset) { blockModel.clear(); conv.shownBlocks = []; conv.rowsSkip = r.skip ?? 0; }
        const types = conv.shownBlocks;
        const skip = conv.rowsSkip;
        for (const x of r.set) {
            const i = x[0] - skip;
            if (i < 0) continue;   // a row let go of: read back when it is scrolled to
            types[i] = { type: x[3] };
            if (i < blockModel.count) { blockModel.setProperty(i, "json", x[1]); blockModel.setProperty(i, "turn", x[2]); continue; }
            if (!conv.swapping) conv.testLog(`row + ${x[3]}`);
            conv.footerHoldUntil = i;
            const shown = conv.replacing && (x[3] === "text" || x[3] === "code") || conv.echoed && x[3] === "user";
            blockModel.append({ json: x[1], born: conv.settled && !conv.swapping && !shown ? Date.now() : 0, turn: x[2] });
        }
        const n = Math.max(0, r.n - skip);
        while (blockModel.count > n) blockModel.remove(blockModel.count - 1);
        types.length = n;
        conv.rowsRev = r.rev;
        conv.shownCount = n;
        // (a lean host sends the keys that changed; a reset has them all)
        if (r.derived) {
            if (!conv.lean || r.reset) conv.derived = r.derived;
            else if (conv.derived) conv.derived = Object.assign({}, conv.derived, r.derived);
        }
        // a lean host's reading of the items it holds, each when it changed
        if (r.count !== undefined) conv.hostCount = r.count;
        if (r.ctx !== undefined) conv.ctx = r.ctx;
        if (r.lastRec !== undefined) conv.lastRec = r.lastRec;
        if (r.markRels !== undefined) conv.markRels = r.markRels;
        if (r.plan !== undefined) conv.plan = r.plan;
        if (r.hits !== undefined) conv.takeHits(r.find, r.hits);
        conv.lastProofHost = r.lastProof;
        if (conv.footerHold > 0 && conv.footerHoldUntil < prevLen) conv.releaseFooter();   // no new row coming
        if (atEnd && !list.atEnd && !conv.swapping) toEnd.restart();
        conv.dropStale();
        conv.trimRows();
        // a reader at the top when a read-back gave up (a dropped reply): it is tried again with the rows that follow
        if (conv.rowsSkip > 0 && list.contentY - list.originY < list.height) conv.moreRows();
    }
    // Following at the end of a live chat: the oldest rows go, down to rowsKeep (they are above the view; it stays put)
    function mayTrim() { return conv.lean && list.atEnd && !conv.swapping && !conv.paging && !conv.finding && !conv.aboutRel.length; }
    function trimRows() {
        if (blockModel.count <= conv.rowsMax || !conv.mayTrim()) return;
        const k = blockModel.count - conv.rowsKeep;
        blockModel.remove(0, k);
        conv.shownBlocks.splice(0, k);
        conv.rowsSkip += k;
        conv.shownCount -= k;
        conv.footerHoldUntil -= k;
    }
    // the rows let go of from `from` on read back from the host's view, put back above the rest. Rows replies come in
    // before a lookup answered after them: another revision means one was dropped (a resync follows), and nothing is put
    function readBack(from, done) {
        const to = conv.rowsSkip;
        if (from >= to) { if (done) done(0); return; }
        conv.lookup({ rows: [from, to] }, m => {
            const rows = m.rows ?? [];
            if (m.rev !== conv.rowsRev || conv.rowsSkip !== to || rows.length !== to - from) { if (done) done(0); return; }
            // above the view: the ListView keeps what is on screen where it is
            blockModel.insert(0, rows.map(x => ({ json: x[1], born: 0, turn: x[2] })));
            conv.shownBlocks.unshift(...rows.map(x => ({ type: x[3] })));
            conv.rowsSkip -= rows.length;
            conv.shownCount += rows.length;
            conv.footerHoldUntil += rows.length;
            if (done) done(rows.length);
        });
    }
    // the view nears the rows let go of (scrolling up): a page of them comes back, with no file read and no click
    function moreRows() {
        // (not while following the end: a windowed resend refilling the model passes near the top)
        if (!conv.lean || conv.rowsSkip <= 0 || conv.paging || conv.swapping || list.atEnd) return;
        conv.paging = true;
        conv.readBack(Math.max(0, conv.rowsSkip - conv.rowsKeep), () => { conv.paging = false; });
    }

    // the rows a reply carried, else built here (an older host)
    function syncWith(rows) { if (rows) conv.applyRows(rows); else conv.syncHere(); }
    function sync() {
        if (conv.rowsFromHost && conv.viewId.length) { conv.resync(false); return; }
        conv.syncHere();
    }
    function syncHere() {
        if (conv.testRun && conv.shownSession !== conv.session) conv.testRebuiltOld++;
        const tb = Date.now();
        const blocks = conv.narrow(conv.build(conv.items));
        if (conv.testRun && conv.swapping) conv.testLog(`swap build ${blocks.length} blocks ${Date.now() - tb} ms`);
        const ta = Date.now();
        const prev = conv.shownBlocks;
        const atEnd = list.atYEnd || list.contentHeight <= list.height + 4;
        for (let i = 0; i < blocks.length; i++) {
            if (i < blockModel.count) {
                if (conv.sameBlock(prev[i], blocks[i])) continue;
                const row = JSON.stringify(blocks[i]);
                if (blockModel.get(i).json !== row) { blockModel.setProperty(i, "json", row); blockModel.setProperty(i, "turn", blocks[i].turn); }
            } else {
                if (!conv.swapping) conv.testLog(`row + ${blocks[i].type}`);
                conv.footerHoldUntil = i;
                const shown = conv.replacing && (blocks[i].type === "text" || blocks[i].type === "code") || conv.echoed && blocks[i].type === "user";
                blockModel.append({ json: JSON.stringify(blocks[i]), born: conv.settled && !conv.swapping && !shown ? Date.now() : 0, turn: blocks[i].turn });
            }
        }
        if (conv.testRun && conv.swapping) conv.testLog(`swap rows into the model ${Date.now() - ta} ms`);
        conv.shownBlocks = blocks;
        conv.shownCount = blocks.length;
        { let lp = -1; for (let i = blocks.length - 1; i >= 0; i--) if (blocks[i].type === "proof") { lp = i; break; } conv.lastProofHost = lp; }
        if (conv.footerHold > 0 && conv.footerHoldUntil < prev.length) conv.releaseFooter();   // no new row coming
        while (blockModel.count > blocks.length) blockModel.remove(blockModel.count - 1);
        if (atEnd && !list.atEnd && !conv.swapping) toEnd.restart();   // following: onContentHeightChanged
        conv.dropStale();
    }
    // new items from a follow: results attach to their call, the rest append. A lean host holds the items: its reply says
    // how many of the new ones are your messages, the new steps' ids and Claude Code's queue (mergeLean)
    function mergeLean(m) {
        conv.holdFooter();
        let echoed = false;
        if (m.users > 0) {
            if (conv.pendingUser.length || conv.pendingImages.length) { echoed = true; Qt.callLater(conv.sendQueued); }
            conv.testLog(`row read echo="${conv.pendingUser.substring(0, 20)}"`);
            if (conv.pendingUser.length || conv.pendingImages.length) { conv.echoHandoff = true; echoHandoffTimer.restart(); }
            conv.sendingNow = false;
        }
        if (m.waiting) conv.waiting = m.waiting;
        const ids = m.tools ?? [];
        if (conv.liveTools.length && ids.length) conv.liveTools = conv.liveTools.filter(t => !ids.includes(t.id));
        conv.echoed = echoed;
        conv.syncWith(m.rows);
        conv.echoed = false;
    }
    function merge(fresh, rows) {
        conv.holdFooter();
        const next = conv.items.slice();
        let echoed = false;
        for (const it of fresh) {
            if (it.kind === "result") {
                for (let j = next.length - 1; j >= 0; j--)
                    if (next[j].id === it.id) { next[j] = conv.attachResult(next[j], it); break; }
                continue;
            }
            // a slash command echoes as kind "command": without it the grey bubble stays beside it
            if (it.role === "user" && (it.kind === "text" || it.kind === "image" || it.kind === "command")) {
                if (conv.pendingUser.length || conv.pendingImages.length) { echoed = true; Qt.callLater(conv.sendQueued); }
                // the bubble goes when its row is drawn, in the same frame: cleared here, it went a frame before the
                // row came, the list was 144 px shorter for that frame, and the view jumped as a reply began (2026-10-10)
                conv.testLog(`row read "${String(it.text ?? "").substring(0, 20)}" echo="${conv.pendingUser.substring(0, 20)}"`);
                if (conv.pendingUser.length || conv.pendingImages.length) { conv.echoHandoff = true; echoHandoffTimer.restart(); }
                conv.sendingNow = false;
            }
            if (it.kind === "queue") continue;
            // the transcript can carry one thinking twice (a second message id); show it once
            if ((it.kind === "thinking" || it.narration) && next.slice(-8).some(x => x.kind === it.kind && x.text === it.text)) continue;
            next.push(it);
        }
        conv.waiting = conv.applyQueue(conv.waiting, fresh);
        if (conv.liveTools.length) conv.liveTools = conv.liveTools.filter(t => !next.some(i => i.kind === "tool" && i.id === t.id));
        conv.items = next;
        conv.echoed = echoed;
        conv.syncWith(rows);
        conv.echoed = false;
    }
    property bool echoed: false     // this sync's user row replaces the echo already on screen

    // Tool calls being written (an agent's brief can take Claude half a minute): shown as they start, as the
    // terminal does ("Initializing..."), with their short description once it is in. The transcript has a call
    // only when it is complete; its row then takes the place of this one, matched by id.
    property var liveTools: []
    property var liveInput: ({})   // id -> the input JSON so far (changed in place: no rebuild per delta)
    function toolStarted(index, block) {
        if (!block?.id) return;
        conv.liveInput[block.id] = "";
        conv.liveTools = conv.liveTools.concat([{ kind: "tool", tool: block.name ?? "", id: block.id, index: index, desc: "" }]);
    }
    function toolInput(index, part) {
        let at = -1;
        for (let i = conv.liveTools.length - 1; i >= 0 && at < 0; i--) if (conv.liveTools[i].index === index) at = i;
        if (at < 0) return;
        const t = conv.liveTools[at];
        const json = (conv.liveInput[t.id] ?? "") + part;
        conv.liveInput[t.id] = json;
        const field = k => { const m = json.match(new RegExp(`"${k}"\\s*:\\s*"((?:[^"\\\\]|\\\\.)*)`)); return m ? m[1].replace(/\\n/g, " ").replace(/\\(.)/g, "$1") : ""; };
        const path = field("file_path");
        const desc = field("description") || (path ? path.split("/").pop() : "") || field("command").substring(0, 80) || field("pattern") || field("query");
        if (desc !== t.desc) {
            const next = conv.liveTools.slice();
            next[at] = Object.assign({}, t, { desc: desc });
            conv.liveTools = next;
        }
    }

    // Claude Code's queue as the transcript tells it, for what a person typed: in when typed (enqueue), out when it
    // is said (its user row, mid-turn or as the next turn), taken back (remove) or pulled into the box (popAll).
    // Task notifications share the queue and leave it in Claude Code's own order, and a dequeue names nothing:
    // read first-in-first-out, one stray notification left every later message showing as waiting while it was
    // already sent (owner 2026-10-09).
    function applyQueue(list, ops) {
        let q = list.slice();
        for (const it of ops) {
            if (it.kind === "queue") {
                const t = String(it.text ?? "").trim();
                if (it.op === "enqueue" && t.length && !t.startsWith("<")) q.push(t);
                else if (it.op === "remove") { const i = q.indexOf(t); if (i >= 0) q.splice(i, 1); }
                else if (it.op === "popAll") q = [];
            } else if (q.length && it.role === "user" && (it.kind === "text" || it.kind === "command")) {
                const said = String(it.text ?? "").trim();
                const i = q.findIndex(t => t === said || (t.length >= 8 && said.includes(t)) || (said.length >= 8 && t.includes(said)));
                if (i >= 0) q.splice(i, 1);
            }
        }
        return q;
    }
    // A watch first replays the stream's backlog, then answers: what streams in between is old. Text rebuilt
    // from it is stale once its finished copy is a row - it stood under the next command and into the next turn
    // as if it were the reply (2026-10-09). Only replayed text is checked: a new reply that starts or reads like
    // an earlier one stays, and a block replayed from its middle is matched as part of its row.
    property bool replaying: false
    function emptyReplay() { return { text: "", thought: "", hasText: false, hasThought: false }; }
    property var replayBuf: conv.emptyReplay()   // filled in place while replaying: no redraw per word
    property bool textReplayed: false
    property bool thoughtReplayed: false
    function dropStale() {
        if (!conv.textReplayed && !conv.thoughtReplayed) return;
        if (conv.lean) {
            // asked of the view's items; what is on screen then is cleared only if it is still what was asked about
            const text = conv.textReplayed ? conv.partialText : "", thought = conv.thoughtReplayed ? conv.partialThinking : "";
            conv.lookup({ seen: [text, thought] }, m => {
                const said = m.seen ?? [];
                if (said[0] && conv.textReplayed && conv.partialText === text) { conv.partialText = ""; conv.textReplayed = false; }
                if (said[1] && conv.thoughtReplayed && conv.partialThinking === thought) { conv.partialThinking = ""; conv.thoughtReplayed = false; }
            });
            return;
        }
        const norm = t => String(t ?? "").trim().replace(/\s+/g, " ");
        const seen = live => {
            const t = norm(live);
            if (t.length < 24) return false;
            for (let i = conv.items.length - 1; i >= 0; i--) {
                const it = conv.items[i];
                if (it.role === "assistant" && (it.kind === "text" || it.kind === "thinking") && norm(it.text).includes(t)) return true;
            }
            return false;
        };
        if (conv.textReplayed && seen(conv.partialText)) { conv.partialText = ""; conv.textReplayed = false; }
        if (conv.thoughtReplayed && seen(conv.partialThinking)) { conv.partialThinking = ""; conv.thoughtReplayed = false; }
    }

    // A result read in a later chunk than its call comes back on its own for us to join up, and
    // it brings the pictures the call looked at: they are the only way ToolLine can draw them.
    function attachResult(call, result) {
        const out = Object.assign({}, call, { result: result.result, error: result.error });
        if ((result.images ?? []).length) out.images = result.images;
        return out;
    }

    // ── loading and following ───────────────────────────────────────────────
    ListModel { id: blockModel }

    // Switching sessions: the one on screen stays until the next has arrived, then the whole list
    // is replaced in one go and put at its end before the frame is drawn. No blank frame, no
    // fade, no scroll; "Reading…" only when a transcript is slow to read.
    // again: the host is back with this conversation on screen, read whole. What was written while it was away
    // follows on, and the place, the opened steps and an open menu stay (read anew, it went to its end, all folded).
    property real testChosenAt: 0
    function load(again) {
        conv.testChosenAt = Date.now();
        conv.testLog("switch: load starts");
        // the message that started this session keeps its echo through the swap to the real one
        const startedHere = conv.starting.length > 0 && conv.session !== null && conv.session.id === conv.starting;
        conv.starting = "";
        if (!again) { conv.offset = -1; conv.forkPreview = false; }
        conv.busyFlipAt = 0;
        conv.partialText = "";
        conv.partialThinking = "";
        if (!startedHere) { conv.pendingUser = ""; conv.pendingImages = []; }
        conv.error = "";
        if (!again) conv.settled = false;
        conv.shownChars = 0;
        conv.seenSeq = -1;
        conv.queued = [];
        conv.sendingNow = false;
        conv.echoHandoff = false;
        if (!again) conv.waiting = [];
        conv.liveTools = [];
        conv.textReplayed = false;
        conv.thoughtReplayed = false;
        conv.replayBuf = conv.emptyReplay();
        conv.cost = 0;
        conv.liveCommands = null;
        conv.authLost = null;
        conv.memEnded = null;
        // a message sent from another session is not this one's to send again
        if (!startedHere) conv.lastSent = null;
        conv.readFailed = false;
        conv.borrowedFrom = "";
        if (!again) {
            composer.dismiss();
            // a side question belongs to the session it was asked beside (a new one has no conversation, nor the chip)
            composer.aside = false;
            conv.openIds = ({});
            conv.mdCache = ({});
            conv.mdCacheOrder = [];
            conv.rewindAt = "";
            conv.asideThread = [];
            conv.touchIndex = -1;
            conv.touchTurn = -1;
        }
        if (conv.session && !conv.session.fresh) conv.desktopContext = "";
        // a request lost with the socket never answers: its flag would park the follow loop for good
        conv.following = false;
        conv.resultFollowRetries = 0;
        if (typeof resultFollowRetry !== "undefined") resultFollowRetry.stop();
        conv.loading = false;
        conv.paging = false;
        conv.revealWant = "";
        // the chips belong to the session: what the host reports for a running one, else the default.
        // Read from the new session: inside onSessionChanged `conv.live` is still the previous one's,
        // which gave a fresh Codex session the last Claude session's model.
        // A session started from here keeps what was chosen for it. Any other takes what it reports:
        // the full model value, so a resume runs the same model.
        const live = conv.session && !conv.session.fresh ? (conv.host.live[conv.session.id] ?? null) : null;
        conv.reported = live ? { mode: live.mode ?? "", effort: live.effort ?? "" } : ({});
        if (!startedHere) {
            conv.chosenMode = conv.modeOf(live ? (live.mode ?? "") : "");
            conv.chosenModel = live?.model || conv.session?.model || "";
            conv.chosenEffort = "";
            conv.chosenAccount = live?.account || conv.session?.account || "";
            conv.accountPicked = false;
        }
        if (conv.session?.fresh) conv.resolveRun();
        if (conv.watching.length) { conv.host.request({ op: "unwatch", id: conv.watching }); conv.watching = ""; }
        if (!conv.session || conv.session.fresh) { conv.viewId = ""; conv.derived = null; conv.swapIn([], 0, 0); conv.changes = { files: [], add: 0, del: 0 }; return; }
        const id = conv.session.id;
        // the host names the session a fork came from until its first message is sent (fork_from)
        const from = live?.from ?? "";
        conv.borrowedFrom = from;
        if (again) { conv.follow(); conv.loadChanges(); if (conv.live) conv.watch(); return; }
        // Only the newest read may change the screen. A session started a moment ago is not on disk
        // yet, its first read can outlast loadTimeout, and that read's late "not found" used to wipe
        // what the retry had already shown (the first message vanished for seconds).
        const gen = ++conv.loadGen;
        conv.loading = true;
        slowRead.restart();
        loadTimeout.restart();
        conv.testLog("switch: transcript asked");
        const reqId = from || id;
        conv.viewId = conv.rowsFromHost ? reqId : "";
        conv.staleReloads = 0;
        // a lean host's reading stays until the next one replaces it with the rows (as the items stay until then); its
        // find hits were for the last session's rows
        if (!conv.lean) conv.derived = null;
        conv.hostHits = { q: "", hits: [] };
        const view = conv.rowsFromHost ? conv.viewOf() : undefined;
        const req = { op: "transcript", id: reqId, limit: 400, view: view };
        if (conv.lean && conv.pendingUser.trim().length) req.typed = conv.pendingUser.trim();
        const sentTyped = req.typed ?? "";
        conv.host.request(req, m => {
            conv.testLog(`switch: reply here (${conv.lean ? m.rows?.count ?? 0 : (m.items ?? []).length} items)`);
            if (gen !== conv.loadGen || !conv.session || conv.session.id !== id) return;
            conv.loading = false;
            if (m.disconnected) return;   // the socket went: what is on screen stays until it is back
            loadTimeout.stop();
            conv.loadRetried = false;
            conv.readFailed = false;
            const findQ = conv.findOnLoad;
            conv.findOnLoad = "";
            if (m.ev !== "transcript") {
                conv.borrowedFrom = "";
                // a session started a moment ago has no file yet; for any other it is a read that failed
                conv.swapIn([], 0, 0, m.rows);
                // one started from here a moment ago may not be listed as running yet either
                conv.offset = conv.live || startedHere ? 0 : -1;
                conv.readFailed = conv.live === null && !startedHere;
                // its rows come with the follow: from here they ease in, as after any first read (a session opened
                // before its transcript was on disk stayed unsettled for good)
                conv.settled = !conv.readFailed;
                if (conv.readFailed) { conv.error = m.message ?? "That conversation could not be read."; errorFade.restart(); }
                if (conv.live && conv.forkOf.length) {
                    conv.forkPreview = true;
                    const of = conv.forkOf;
                    if (conv.rowsFromHost) conv.viewId = of;
                    conv.host.request({ op: "transcript", id: of, limit: 400, view: conv.rowsFromHost ? conv.viewOf() : undefined }, p => {
                        if (gen !== conv.loadGen || !conv.forkPreview || !conv.session || conv.session.id !== id || p.ev !== "transcript") return;
                        conv.byteCursor = false;
                        const n = conv.lean ? p.rows?.count ?? 0 : p.items.length;
                        conv.swapIn(conv.lean ? [] : p.items, 0, n, p.rows);
                    });
                }
                return;
            }
            conv.byteCursor = m.startByte !== undefined;
            conv.waiting = from ? [] : (conv.lean ? m.waiting ?? [] : conv.applyQueue([], m.items));
            const typed = conv.pendingUser.trim();
            // its row came in this read, not a follow (sent just after a reconnect or a switch): it has arrived
            if (typed.length && (conv.lean ? m.typedIn === true && sentTyped === typed : m.items.some(i => i.role === "user" && (i.text ?? "").trim() === typed))) { conv.pendingUser = ""; conv.pendingImages = []; conv.sendingNow = false; }
            const n = conv.lean ? m.rows?.count ?? 0 : m.items.length;
            conv.swapIn(conv.lean ? [] : m.items, m.startByte ?? m.start, m.total ?? n, m.rows);
            conv.offset = from ? 0 : m.offset;   // a fork's own file is followed from its start
            conv.settled = true;
            conv.applyCut();
            if (findQ.length) conv.findQuietly(findQ);
            if (conv.sendQueued) conv.sendQueued();   // what waited across a reconnect: nothing else asks once the process is gone
        });
        conv.loadChanges();
        if (conv.live) conv.watch();
    }
    // the mode a running session reports, as the composer names it (Claude Code says "default" for
    // asking first); one the composer does not offer, or none, leaves the default
    function modeOf(mode) {
        const m = mode === "default" ? "manual" : mode;
        return ["auto", "manual", "acceptEdits", "plan", "bypassPermissions"].includes(m) ? m : "auto";
    }
    property var shownSession: null   // the session whose conversation is on screen (header follows it)
    // another session's transcript is being read while the previous one is still up: not what Send would go to
    readonly property bool reading: conv.loading && conv.session !== null && !conv.session.fresh && conv.shownSession !== conv.session
    function swapIn(items, start, total, rows) {
        conv.swapping = true;
        conv.shownSession = conv.session;
        conv.items = items;
        const any = conv.lean ? (rows?.count ?? 0) > 0 : items.length > 0;
        conv.start = start;
        conv.total = total;
        const t0 = Date.now();
        // only the rows on screen at once; the ones kept ready off screen (cacheBuffer) follow in steps, one per
        // frame (a switch 17-23 ms instead of 28-43)
        list.cacheBuffer = 0;
        bufferGrow.restart();
        blockModel.clear();
        conv.rowsSkip = 0;
        // the empty list keeps the last conversation's scroll position, and the new rows were laid out from the
        // top down to it: a long one built every row (246, 280 ms) before the jump to the end. Above all of
        // them, none are laid out until the jump.
        if (any) list.contentY = -1e7;
        // a fresh session: nothing read off items any more
        if (conv.lean && !rows) { conv.hostCount = 0; conv.ctx = 0; conv.lastRec = ""; conv.markRels = []; conv.plan = null; }
        if (rows) conv.applyRows(rows); else conv.syncHere();
        const t1 = Date.now();
        conv.jumpToEnd();          // same handler, same frame: drawn already at the end
        // rows change height once laid out (a long one 64 px shorter left the top of the view empty for two frames,
        // the blink on a switch): what is on screen is laid out again and the view goes back to the end
        list.cacheBuffer = 1;
        conv.jumpToEnd();
        if (conv.testRun) { conv.testSwitch = []; conv.testSwitchLeft = 30; }
        if (conv.testRun) conv.testLog(`swap total ${Date.now() - t0} ms (sync ${t1 - t0}, to the end ${Date.now() - t1}); click to rows ${Date.now() - conv.testChosenAt} ms`);
        conv.swapping = false;
        openSettle.restart();      // once more when the rows near the end have their real heights
    }
    property bool swapping: false
    // a fork not yet written (Claude Code writes it at its first message) shows the conversation it was made from;
    // its own file, copy and all, replaces that at its first follow
    property string forkOf: ""
    property bool forkPreview: false
    property bool replacing: false    // a follow is turning the streamed reply into rows
    property int loadGen: 0
    Timer { id: slowRead; interval: 300 }
    // the running session's own command list (its skills and plugins included)
    function loadCommands() {
        if (!conv.live || !conv.live.alive) return;
        const id = conv.session.id;
        conv.host.request({ op: "info", id: id }, m => {
            const list = m.info?.commands ?? [];
            if (conv.session && conv.session.id === id && list.length) conv.liveCommands = conv.commandsOf(list);
        });
    }
    // When it stops, the next queued message goes: not into a dropped connection, nor before the roster has said whether
    // the previous host's process is still finishing the turn (that answer sends it), nor while that process is listed,
    // idle or not (Claude Code says idle as the turn ends, then closes, and agent-host refuses a message until it has; its
    // going sends it), and one refused stays first in line.
    function sendQueued() {
        if (conv.queued.length) conv.testLog(`sendQueued open=${conv.turnOpen} n=${conv.queued.length} locked=${conv.locked} sending=${conv.sendingNow}`);
        // not while the socket is down: the turn reads as over then (Host empties live), and the send was refused
        // with the message already out of the queue - it was gone
        if (conv.turnOpen || conv.leftover !== null || !conv.queued.length || conv.locked || conv.sendingNow || !conv.host.connected || !conv.host.rosterAnswered) return;
        const next = conv.queued[0];
        conv.queued = conv.queued.slice(1);
        // refused before it left: back at the head, as a waiting row
        if (!conv.send(next.text, next.images, next.files, true)) conv.queued = [{ text: next.text, images: next.images, files: next.files }].concat(conv.queued);
    }
    function loadChanges() {
        if (!conv.session || conv.session.fresh) return;
        const id = conv.session.id;
        conv.host.request({ op: "changes", id: id, before: conv.cuts[id] }, m => { if (m.ev === "changes" && conv.session && conv.session.id === id) conv.changes = m; });
    }
    function follow() {
        // A follow in flight can come back just before the line that asked for this one was written:
        // dropping the ask left the reply's finished text unread until the next event (after the command
        // it led into had run), so the text the reply had shown was gone from the screen for that long.
        if (conv.following) { conv.followAgain = true; return; }
        if (!conv.session || conv.session.fresh || conv.offset < 0) return;
        const id = conv.session.id;
        conv.following = true;
        followTimeout.restart();
        const gen = ++conv.followGen;
        conv.host.request({ op: "transcript", id: id, after: conv.offset, view: conv.rowsFromHost ? conv.viewOf() : undefined }, m => {
            if (gen !== conv.followGen) return;   // timed out and asked again: the newer read carries it
            conv.following = false;
            followTimeout.stop();
            if (conv.followAgain) { conv.followAgain = false; followSoon.restart(); }
            if (!conv.session || conv.session.id !== id || m.ev !== "transcript") return;
            conv.offset = m.offset;
            const fresh = conv.lean ? m.fresh ?? 0 : m.items.length;
            if (fresh && (conv.forkPreview || conv.borrowedFrom.length)) {
                // a fork's own transcript, from its start, with the history it carries: it takes the borrowed one's place
                if (conv.forkPreview || conv.rowsFromHost) { conv.borrowedFrom = ""; conv.load(); return; }
                conv.borrowedFrom = ""; conv.items = []; conv.start = 0;
            }
            if (fresh) {
                conv.resultFollowRetries = 0;
                conv.holdFooter();
                // The live text and thought give way only to their own finished copies: a follow that brings
                // the thinking before the text is done used to wipe the text being written (it started over
                // mid-sentence). Matched on their start, which the transcript keeps as streamed.
                // (a lean host sends the start of each new text and thought, squashed: "heads")
                const has = (kind, live) => {
                    const head = live.trim().replace(/\s+/g, " ").substring(0, 160);
                    return head.length > 0 && (conv.lean ? (m.heads ?? []).some(h => h[0] === kind && h[1].startsWith(head))
                        : m.items.some(i => i.role === "assistant" && i.kind === kind && (i.text ?? "").trim().replace(/\s+/g, " ").startsWith(head)));
                };
                const textIn = has("text", conv.partialText);
                // the reply already on screen becomes its rows: they take its place, not rise in
                conv.replacing = textIn;
                if (textIn) conv.partialText = "";
                // narration streams as a thinking block and its finished copy is text
                if (has("thinking", conv.partialThinking) || has("text", conv.partialThinking)) conv.partialThinking = "";
                if (conv.lean) conv.mergeLean(m); else conv.merge(m.items, m.rows);
                conv.replacing = false;
            } else {
                if (m.rows) conv.applyRows(m.rows);   // nothing new: the revision moves on all the same
                if ((conv.resultFollowRetries ?? 0) > 0) {
                    conv.resultFollowRetries = conv.resultFollowRetries - 1;
                    if (typeof resultFollowRetry !== "undefined") resultFollowRetry.restart();
                    else followSoon.restart();
                }
            }
            // the turn is over and its transcript read: nothing is being written any more
            if (!conv.busy && conv.partialText.length && !((conv.resultFollowRetries ?? 0) > 0)) conv.partialText = "";
        });
    }
    // The reply's replayed items are not read: the transcript follow carries the conversation. What
    // it is read for is failure - a watch the host refused must not leave `watching` set, or
    // onLiveChanged's guard blocks every retry and the session never streams again.
    function watch() {
        if (!conv.session || conv.session.fresh) return;
        const id = conv.session.id;
        conv.watching = id;
        conv.replaying = true;
        // compact: agent-host sends what the backlog adds up to (replay_of) instead of the backlog, thousands of events
        // after a switch to a session streaming; an older host replays them and they are gathered in replayBuf
        conv.host.request({ op: "watch", id: id, from: (conv.live?.seq ?? 0) + 1, compact: true }, m => {
            conv.replaying = false;
            const p = m.replay;
            const b = p ? { text: p.text, thought: p.thought, hasText: p.hasText, hasThought: p.hasThought } : conv.replayBuf;
            conv.replayBuf = conv.emptyReplay();
            if (p && conv.watching === id) {
                if (p.commands) conv.liveCommands = conv.commandsOf(p.commands);
                if (p.ended) {
                    conv.partialThinking = "";
                    conv.liveTools = [];
                    conv.loadChanges();
                    conv.fsTries = 0;
                    fsAgain.restart();
                    if (p.cost) conv.cost = p.cost;
                }
                if (m.seq > conv.seenSeq) conv.seenSeq = m.seq;
                followSoon.restart();
            }
            if (b.hasText) { conv.partialText = b.text; conv.textReplayed = true; }
            if (b.hasThought) { conv.partialThinking = b.thought; conv.thoughtReplayed = true; }
            conv.dropStale();
            if (conv.watching === id && m.ev !== "watching") conv.watching = "";
        });
    }
    // done(n): called with the number of blocks the earlier part added at the top
    function earlier(done) {
        if (conv.paging || !conv.session || conv.session.fresh) return;
        const id = conv.session.id, from = conv.borrowedFrom;
        conv.paging = true;
        if (conv.lean && conv.rowsSkip > 0) {
            // the rows let go of, a page of them, read back from the host (no file read): put above, the view keeps its place
            const was = blockModel.count;
            const hitsWere = conv.findHits.length;
            conv.readBack(Math.max(0, conv.rowsSkip - conv.rowsKeep), added => {
                conv.paging = false;
                if (!added || !conv.session || conv.session.id !== id) return;
                conv.swapping = true;
                if (conv.findAt >= 0) conv.findAt += conv.findHits.length - hitsWere;
                toEnd.stop();
                toEndAgain.stop();
                list.atEnd = false;
                list.smoothScroll = false;
                list.positionViewAtIndex(Math.max(0, blockModel.count - was), ListView.Beginning);
                list.smoothScroll = true;
                conv.swapping = false;
                if (done) done(added);
            });
            return;
        }
        const reqId = from || id;
        const req = { op: "transcript", id: reqId, limit: 400, view: conv.rowsFromHost && conv.viewId === reqId ? conv.viewOf() : undefined };
        if (conv.byteCursor) req.beforeByte = conv.start; else req.before = conv.start;
        const gen = conv.loadGen;
        conv.host.request(req, m => {
            if (gen !== conv.loadGen || !conv.session || conv.session.id !== id) return;
            conv.paging = false;
            if (conv.borrowedFrom !== from || m.ev !== "transcript") return;
            // the whole list is rebuilt, so it is a swap: no rows ease in, and the end is not chased
            const was = blockModel.count;
            const hitsWere = conv.findHits.length;
            conv.swapping = true;
            if (!conv.lean) conv.items = m.items.concat(conv.items);
            // the match being shown keeps its place: the matches above it moved its number (a lean host's come with the rows)
            if (!conv.lean && conv.findAt >= 0) conv.findAt += conv.findHits.length - hitsWere;
            conv.start = m.startByte ?? m.start;
            if (m.rows) conv.applyRows(m.rows);
            else { blockModel.clear(); conv.syncHere(); }
            if (conv.lean && conv.findAt >= 0) conv.findAt += conv.findHits.length - hitsWere;
            toEnd.stop();
            toEndAgain.stop();
            list.atEnd = false;
            list.smoothScroll = false;
            list.positionViewAtIndex(Math.max(0, blockModel.count - was), ListView.Beginning);
            list.smoothScroll = true;
            conv.swapping = false;
            if (done) done(blockModel.count - was);
        });
    }
    // the list's 20 s refresh hands over a new copy of the same session: keep what is on screen
    property string loadedKey: ""
    property var drafts: ({})          // session key -> { text, files } typed there and not sent
    property var asksKept: ({})        // request -> a question or choose card's half answer (its half), while the app runs
    // something typed and not sent, here or in another session, or a message queued behind the turn or still on its way
    // (the queue lives only here): what a quit would throw away
    readonly property bool hasDraft: composer.text.trim().length > 0 || composer.attachments.length > 0 || Object.keys(conv.drafts).length > 0
        || conv.queued.length > 0 || conv.sendingNow
    onSessionChanged: {
        const key = conv.session ? (conv.session.fresh ? `fresh:${conv.session.cwd}` : conv.session.id) : "";
        if (key === conv.loadedKey && key.length) {
            if (conv.shownSession && conv.session && conv.shownSession.id === conv.session.id) conv.shownSession = conv.session;
            return;
        }
        conv.closeFind();   // another session starts without the find
        conv.findOnLoad = "";
        composer.touched = false;   // its waiting card's keys wait for the person's hand in the box (Composer.touched)
        composer.aside = false;   // or asking aside: the next message goes to this session as a message
        // The box's draft belongs to its session: it stayed in the box when another was opened, ready to be sent
        // there by mistake. Kept by session while the app runs; a pre-fill (a drop, a page) comes after this.
        // Messages queued behind a working turn were never sent (load() empties the queue): they go into the
        // draft, ahead of what is in the box, so they are still there to send when that session is opened again.
        const d = Object.assign({}, conv.drafts);
        if (conv.loadedKey.length) {
            const texts = conv.queued.map(q => q.text).concat(composer.text.trim().length ? [composer.text] : []);
            const files = conv.queued.reduce((all, q) => all.concat(q.images, q.files), []).concat(composer.attachments)
                .filter((p, i, all) => all.indexOf(p) === i);
            if (texts.length || files.length) d[conv.loadedKey] = { text: texts.join("\n\n"), files: files };
            else delete d[conv.loadedKey];
        }
        const draft = d[key];
        delete d[key];
        conv.drafts = d;
        composer.setDraft(draft?.text ?? "", draft?.files ?? []);
        conv.loadedKey = key;
        conv.load();
    }
    // the turn's footer when the turn on screen ends - not when a switch to an idle session flips busy while the
    // old session's rows are still up (that rebuilt them and scrolled them down just before the swap)
    onBusyChanged: {
        // a turn seen starting in a session run here; not a switch, nor a session opened mid-turn: those count from the transcript
        conv.busyFlipAt = conv.busy && conv.live !== null && conv.shownSession === conv.session && !conv.loading ? Date.now() : 0;
        conv.tickBusy();
        if (!conv.busy && conv.shownSession === conv.session && !conv.loading) conv.sync();
        conv.sendQueued();
    }
    Timer { running: conv.busy && (conv.Window.window?.visible ?? true); interval: 1000; repeat: true; triggeredOnStart: true; onTriggered: conv.tickBusy() }
    onPartialTextChanged: if (conv.partialText.length < conv.shownChars) conv.shownChars = 0
    // deltas arrive in lumps; throttle reveal markdown rebuilds to 60 ms so streaming stays smooth without 41x/s regex churn
    Timer {
        running: conv.shownChars < conv.partialText.length && (conv.Window.window?.visible ?? true)
        interval: 60
        repeat: true
        onTriggered: conv.shownChars = Math.min(conv.partialText.length, conv.shownChars + Math.max(4, Math.ceil((conv.partialText.length - conv.shownChars) / 6)))
    }
    // The reply on screen is drawn as its rows will be once the transcript has it. What is finished
    // is drawn once (livePieces): text up to a closed fence, the fenced code, and whole paragraphs
    // and list items. Only the tail being written is laid out again on each reveal step.
    ListModel { id: livePieces }
    property int liveAt: 0             // partialText before this is in livePieces
    property string liveTail: ""
    property var liveCode: null        // a fence still open: { content, indent }
    onShownCharsChanged: conv.reveal()
    function liveReset() { livePieces.clear(); conv.liveAt = 0; conv.liveTail = ""; conv.liveCode = null; }
    // a run of text that is final; `next` says what follows it in the same text: "para" (a paragraph:
    // the margin under the run's last paragraph is kept), "item" (its bulleted list goes on), "block"
    // (a list or a quote); "" when the text ends there, as a row does
    function livePush(text, next) {
        const t = text.trim();
        if (t.length) livePieces.append({ json: JSON.stringify({ type: "text", content: t, next: next }) });
    }
    function reveal() {
        const shown = conv.partialText.substring(0, conv.shownChars);
        if (shown.length < conv.liveAt) conv.liveReset();
        let at = conv.liveAt;
        let rest = shown.substring(at);
        // closed fences: the text before the first ends its block, the rest are blocks as blocksOf has them
        const fence = /```([^\s`]*)[ \t]*\r?\n([\s\S]*?)```|<think>([\s\S]*?)<\/think>/g;
        let m, first = -1, last = 0;
        while ((m = fence.exec(rest)) !== null) { if (first < 0) first = m.index; last = fence.lastIndex; }
        if (first >= 0) {
            conv.livePush(rest.substring(0, first), "");
            for (const b of conv.blocksOf(rest.substring(first, last)))
                livePieces.append({ json: JSON.stringify(Object.assign({ next: "" }, b)) });
            at += last;
            rest = rest.substring(last);
        }
        // a fence still open: the text before it is final, the code shows as it comes
        const open = rest.search(/```[^\s`]*[ \t]*\r?\n/);
        if (open >= 0) {
            conv.livePush(rest.substring(0, open), "");
            at += open;
            const head = /^```[^\s`]*[ \t]*\r?\n/.exec(rest.substring(open));
            const code = rest.substring(open + head[0].length).replace(/(^|\n)`{1,2}$/, "");
            conv.liveCode = code.trim().length ? { content: conv.dedent(code), indent: conv.indentOf(code) >= 2 ? 16 : 0 } : null;
            conv.liveTail = "";
            conv.liveAt = at;
            return;
        }
        conv.liveCode = null;
        rest = rest.replace(/^\s+/, "");
        const cut = conv.liveCut(rest);
        if (cut) {
            conv.livePush(rest.substring(0, cut.at), cut.next);
            at = shown.length - rest.length + cut.at;
            rest = rest.substring(cut.at);
        }
        conv.liveAt = at;
        // a fence being opened is not shown as text first
        conv.liveTail = rest.replace(/(^|\n)`{1,3}[^\s`]*[ \t]*$/, "");
    }
    // Where text being written can be cut so that the two parts drawn one under the other look like
    // the whole drawn at once (Qt's layout, checked line for line): before a paragraph, a list or a
    // quote at the top level, or between two items of a bulleted list with nothing nested yet. Not
    // before a heading: drawn on its own it loses its top margin. A cut needs the line there to say
    // what it starts. Mirrors the block loop of Markdown.js toHtml(); returns { at, next } or null.
    function liveCut(text) {
        const lines = text.split("\n");
        const n = lines.length;          // the last line is still being written
        const starts = [];
        let o = 0;
        for (const l of lines) { starts.push(o); o += l.length + 1; }
        // a paragraph is known by its first letters (a "`" can still open a fence); anything else by its whole line
        const known = (j, para) => j < n - 1 || (para && /^([^\s\-*+_#>|\d`]|[-*+_][^\s\-*+_]|\*\*[^*\s]|__[^_\s]|\d+[^\d.)]|`[^`])/.test(lines[j]));
        let cut = null, seen = false;
        let i = 0;
        while (i < n) {
            const line = lines[i];
            if (!line.trim().length) { i++; continue; }
            const kind = Md.HEAD.test(line) ? "h" : Md.RULE.test(line) ? "r" : /^\s*>/.test(line) ? "q"
                : /^\s*\|/.test(line) && i + 1 < n && /^\s*\|?\s*:?-{2,}/.test(lines[i + 1]) ? "t" : Md.LIST.test(line) ? "l" : "p";
            // (a line starting "|" is a table or not by the line under it)
            if (seen && (kind === "p" || kind === "l" || kind === "q") && /^[^\s|]/.test(line) && known(i, kind === "p"))
                cut = { at: starts[i], next: kind === "p" ? "para" : "block" };
            seen = true;
            if (kind === "h" || kind === "r") i++;
            else if (kind === "q") { while (i < n && /^\s*>/.test(lines[i])) i++; }
            else if (kind === "t") { i += 2; while (i < n && /^\s*\|/.test(lines[i])) i++; }
            else if (kind === "l") {
                const r = conv.listWalk(lines, i);
                // (a numbered item in a bulleted list is drawn with a bullet: a cut before it would number it)
                if (/^[-*+]\s/.test(line))
                    for (const it of r.items) if (it > i && it < r.nested && /^[-*+]\s/.test(lines[it])) cut = { at: starts[it], next: "item" };
                i = r.next;
            } else {
                i++;
                while (i < n && lines[i].trim().length && !Md.startsBlock(lines[i])) i++;
            }
        }
        return cut;
    }
    // Markdown.js list()'s walk: its top-level items, and the first nested line
    function listWalk(lines, i) {
        const base = Md.LIST.exec(lines[i])[1].length;
        const items = [];
        let nested = lines.length;
        while (i < lines.length) {
            const m = Md.LIST.exec(lines[i]);
            if (!m || m[1].length < base) break;
            if (m[1].length > base) {
                nested = Math.min(nested, i);
                i = conv.listWalk(lines, i).next;
                continue;
            }
            items.push(i);
            i++;
            while (i < lines.length && lines[i].trim().length && !Md.LIST.test(lines[i]) && !Md.startsBlock(lines[i].replace(/^\s+/, "")) && /^\s/.test(lines[i])) i++;
            while (i < lines.length && !lines[i].trim().length && i + 1 < lines.length && Md.LIST.test(lines[i + 1]) && Md.LIST.exec(lines[i + 1])[1].length >= base) i++;
        }
        return { next: i, items: items, nested: nested };
    }
    // the margin under a run's last paragraph or heading, which a separate document leaves out
    function lastGap(html) {
        if (!html.endsWith("</p>")) return 0;
        const m = /margin-bottom:(\d+)px/.exec(html.substring(html.lastIndexOf("<p ")));
        return m ? Number(m[1]) : 0;
    }
    // the mode and level the session's process last reported, as the chips show them: what a reconnect keeps
    property var reported: ({})
    onLiveChanged: {
        if (conv.live) conv.reported = { mode: conv.live.mode ?? "", effort: conv.live.effort ?? "" };
        if (conv.live && conv.session && conv.watching !== conv.session.id) conv.watch();
        if (conv.live && conv.session && !conv.session.fresh && conv.offset < 0 && !conv.loading && !conv.readFailed) conv.offset = 0;
        if (conv.live && conv.live.alive && conv.liveCommands === null) conv.loadCommands();
    }
    // a session in a terminal is read every 0.4 s (a read of the new bytes takes the host about 1 ms):
    // its steps come as the CLI writes them
    // (not while the window is closed: the roster, presence and refresh timers rest then too; it reads once on showing)
    property bool active: true
    onActiveChanged: if (conv.active) conv.follow()
    // Keep a quiet 4 s safety follow running while watching so delayed transcript flushes never vanish
    Timer {
        running: conv.active && conv.running && conv.offset >= 0
        interval: conv.terminal !== null ? 400
            : (conv.watching.length > 0 && conv.watching === (conv.session?.id ?? "")) ? 4000
            : conv.busy ? 600 : 1500
        repeat: true
        onTriggered: conv.follow()
    }
    property int resultFollowRetries: 0
    Timer { id: followSoon; interval: 60; onTriggered: conv.follow() }
    Timer { id: resultFollowRetry; interval: 250; onTriggered: conv.follow() }
    // a glide already under way is heading for the end: a jump would cut it short by the distance left
    Timer { id: toEnd; interval: 30; onTriggered: { list.atEnd = true; if (!chase.running) list.positionViewAtEnd(); toEndAgain.restart(); } }
    // opening a session: jump (no glide) to the end twice, once rows have real heights, then show
    function jumpToEnd() { list.smoothScroll = false; list.atEnd = true; list.jumping = true; list.positionViewAtEnd(); list.jumping = false; list.smoothScroll = true; }
    Timer {
        id: bufferGrow
        interval: 16
        repeat: true
        onTriggered: { list.cacheBuffer = Math.min(1600, list.cacheBuffer + 400); if (list.cacheBuffer >= 1600) stop(); }
    }
    Timer { id: openSettle; interval: 60; onTriggered: { conv.testLog("switch: settle jump"); if (list.atEnd) conv.jumpToEnd(); } }
    Timer { id: toEndAgain; interval: 120; onTriggered: if (list.atEnd && !chase.running) list.positionViewAtEnd() }
    Timer { id: errorFade; interval: 8000; onTriggered: conv.error = "" }
    // A host that is still starting can drop a request: no reply in 5 s, unwind and ask once more.
    Timer {
        id: loadTimeout
        interval: 5000
        onTriggered: {
            if (!conv.loading) return;
            conv.loading = false;
            if (!conv.loadRetried && conv.host.connected) { conv.loadRetried = true; conv.load(); }
            else if (conv.host.connected) {
                // gave up: the screen no longer holds the previous session's rows under this one's selection, and
                // says so as a failed read does (a reply that still comes is shown)
                conv.loadRetried = false;
                conv.swapIn([], 0, 0);
                conv.offset = conv.live ? 0 : -1;
                conv.readFailed = conv.live === null;
                conv.settled = !conv.readFailed;
                if (conv.readFailed) { conv.error = "That conversation could not be read."; errorFade.restart(); }
            }
        }
    }
    Timer { id: followTimeout; interval: 5000; onTriggered: conv.following = false }

    Connections {
        target: conv.host
        function onEvent(id, seq, data) {
            if (!conv.session || id !== conv.session.id) return;
            // A watch replays the backlog from `from`, which is behind whenever the host has not
            // announced state lately: without this the replayed deltas are appended a second time.
            if (seq <= conv.seenSeq) return;
            conv.seenSeq = seq;
            if (data.type === "system" && data.subtype === "commands_changed") {
                conv.liveCommands = conv.commandsOf(data.commands);
            } else if (data.type === "stream_event" && typeof data.parent_tool_use_id === "string") {
                // a subagent's own stream: its text is not this reply's
            } else if (data.type === "stream_event" && conv.replaying) {
                // The backlog a watch replays is gathered quietly and shown once, when the watch answers: a long
                // reply replayed word by word redrew the live text hundreds of times in one go (a switch froze ~120 ms)
                const e = data.event ?? {}, b = conv.replayBuf;
                const block = e.type === "content_block_start" ? (e.content_block?.type ?? "") : "";
                if (block === "text") b.text = "";
                else if (block === "thinking") b.thought = "";
                else if (e.type === "content_block_delta" && e.delta?.type === "text_delta") { b.text += e.delta.text; b.hasText = true; }
                else if (e.type === "content_block_delta" && e.delta?.type === "thinking_delta") { b.thought += e.delta.thinking; b.hasThought = true; }
            } else if (data.type === "stream_event") {
                const e = data.event ?? {};
                // A new text or thought writes its own buffer (two blocks in one turn ran together). A tool call
                // starting leaves the text before it on screen until the transcript brings that text as a row:
                // cleared here, it vanished for as long as the command ran.
                const block = e.type === "content_block_start" ? (e.content_block?.type ?? "") : "";
                if (block === "text") { conv.partialText = ""; conv.shownChars = 0; conv.textReplayed = conv.replaying; }
                else if (block === "thinking") { conv.partialThinking = ""; conv.thoughtReplayed = conv.replaying; }
                else if (block === "tool_use" && !conv.replaying) conv.toolStarted(e.index, e.content_block);
                else if (e.type === "content_block_delta" && e.delta?.type === "input_json_delta") conv.toolInput(e.index, e.delta.partial_json ?? "");
                else if (e.type === "content_block_delta" && e.delta?.type === "text_delta") { if (conv.replaying) conv.textReplayed = true; conv.partialText += e.delta.text; }
                else if (e.type === "content_block_delta" && e.delta?.type === "thinking_delta") { if (conv.replaying) conv.thoughtReplayed = true; conv.partialThinking += e.delta.thinking; }
                else if (e.type === "content_block_stop") conv.dropStale();
                // while it follows, onContentHeightChanged carries the view; this only picks up a reader
                // left at the bottom (a jump here also pulled the view back under the fingers)
                if (list.atYEnd && !list.atEnd) toEnd.restart();
            } else if (data.type === "assistant" || data.type === "user") {
                followSoon.restart();
            } else if (data.type === "result") {
                // the turn is over: a thought still drawn as coming in would say it is still thinking
                conv.partialThinking = "";
                conv.liveTools = [];
                conv.resultFollowRetries = 4;
                followSoon.restart();
                conv.loadChanges();
                conv.fsTries = 0;
                fsAgain.restart();
                if (data.total_cost_usd) conv.cost = data.total_cost_usd;
            }
        }
        function onExited(id, reason, stderr, ended) {
            if (ended === "oom" || ended === "memoryLimit")
                conv.setCrash(id, ended === "memoryLimit" ? "Stopped to keep the computer smooth — this session hit its memory limit." : conv.oomWords);
            else if (reason === "crashed") {
                const why = (stderr ?? []).map(l => String(l).trim()).filter(l => l.length).pop() ?? "";
                const agent = conv.session && id === conv.session.id ? conv.agentName : (conv.agentNames[conv.host.live[id]?.tool] ?? "The session");
                conv.setCrash(id, why.length ? `${agent} stopped unexpectedly: ${why}` : `${agent} stopped unexpectedly. Send again to pick up where it left off.`);
            }
            if (!conv.session || id !== conv.session.id) return;
            conv.partialThinking = "";
            conv.partialText = "";
            conv.liveTools = [];
            conv.resultFollowRetries = 4;
            followSoon.restart();   // the rows it wrote last: the follow timer stops with it
            conv.seenSeq = -1;   // a resumed process counts its events from the start again
            if (ended === "oom" || ended === "memoryLimit") {
                conv.memEnded = Object.assign({ kind: ended }, conv.lastSent ?? {});
                return;
            }
            if (reason === "signedOut" || reason === "expired") {
                conv.authLost = Object.assign({ reason: reason }, conv.lastSent ?? {});
                if (conv.acc?.available) conv.acc.send({ op: "account_check", account: conv.chosenAccount || undefined });
                return;
            }
        }
        // A dropped socket strands every request in flight (Host answers them as failures), and the
        // watch it held is gone with it: the pane is read again from the host that came back, since
        // nothing else re-arms following or the stream.
        function onConnectedChanged() {
            if (!conv.host.connected) {
                // no exit event comes with a dropped socket: the half-written reply, the thought and the running
                // tool lines would stay up as if live (the watch replays what is still going on once it is back)
                conv.pendingUser = "";
                conv.pendingImages = [];
                conv.partialText = "";
                conv.partialThinking = "";
                conv.liveTools = [];
                conv.shownChars = 0;
                // a queued message that stood as the echo has no bubble now: it shows as a queue row, still in line
                conv.queued = conv.queued.map(q => q.shown ? Object.assign({}, q, { shown: false }) : q);
                return;
            }
            conv.watching = "";
            conv.following = false;
            conv.loading = false;
            if (conv.session && !conv.session.fresh) {
                // load() starts the session over, queue included: messages typed while it worked
                // were never sent, so they stay on screen and in line across the reconnect
                // (their bubble went with the socket: they wait as rows until the read sends them).
                // So do the box's mode, model, level and account: a restarted host knows nothing of the session,
                // load() put Auto and the default level back on the chips, and the next message resumed it with them.
                const queued = conv.queued.map(q => ({ text: q.text, images: q.images, files: q.files })), reported = conv.reported;
                const kept = { mode: reported.mode ? conv.modeOf(reported.mode) : conv.chosenMode, model: conv.chosenModel,
                               effort: conv.chosenEffort || reported.effort || "", account: conv.chosenAccount };
                // the conversation on screen is this one, read whole (not a fork's borrowed history): it follows on
                conv.load(conv.shownSession?.id === conv.session.id && conv.offset >= 0 && !conv.borrowedFrom.length && !conv.forkPreview && !conv.readFailed);
                conv.queued = queued;
                conv.reported = reported;
                conv.chosenMode = kept.mode;
                conv.chosenModel = kept.model;
                conv.chosenEffort = kept.effort;
                conv.chosenAccount = kept.account;
            }
        }
        // the roster has said what runs since the connect: what was queued across it goes, or waits for that turn
        function onRosterAnsweredChanged() { if (conv.host.rosterAnswered) conv.sendQueued(); }
        function onLiveChanged() { conv.noteTurns(); }
        function onTerminalsChanged() { conv.noteTurns(); }
    }

    // ── sending ─────────────────────────────────────────────────────────────
    // true when the message is on its way or queued: the box only clears then, so nothing is typed
    // into a dead socket and lost
    function send(text, images, files, fromQueue) {
        // narrowed to a place: the agent is told what you are looking at ("them" in your words means its files), and
        // the whole conversation comes back for what follows
        const lookingAt = conv.aboutRel ?? "";
        if (lookingAt.length) conv.aboutCleared();
        conv.testLog(`send fromQueue=${!!fromQueue} open=${conv.turnOpen} "${String(text).substring(0, 20)}"`);
        const s = conv.session;
        if (!s) return false;
        images = images ?? [];
        files = files ?? [];
        // Sent while it works: the run stops and this goes in as soon as it has (owner 2026-10-08, "stop and
        // send now"). Held until the run ended, a message sat unsent and a second click landed on stop. Slipped
        // into the running turn instead, Claude Code hands it over beside a command's output, where it can be
        // taken for an injection and skipped, and the transcript keeps it as an attachment, not your message.
        // It shows in the conversation at once, as sent, while the run stops (Paseo's pending message): a row in
        // the queue for that second read as not sent. A second one typed meanwhile waits in the queue.
        if (!fromQueue && conv.reading) {
            conv.error = "Nothing was sent: this conversation is still being read. Send again in a moment.";
            errorFade.restart();
            return false;
        }
        // Right after the socket connects, a session that looks idle may be a turn the previous host's process is still
        // finishing (the roster has not answered yet): a resume then ran a second Claude Code on the same conversation.
        // The message waits in the queue for that answer (sendQueued), and nothing is stopped for it.
        const unknown = conv.live === null && conv.host.connected && !conv.host.rosterAnswered;
        if (!fromQueue && (conv.turnOpen || unknown) && !s.fresh) {
            const echo = !conv.pendingUser.length && !conv.pendingImages.length;
            conv.queued = conv.queued.concat([{ text: text, images: images, files: files, shown: echo }]);
            if (echo) { conv.pendingUser = text; conv.pendingImages = images; }
            if (conv.turnOpen) conv.interruptTurn();
            return true;
        }
        if (!conv.host.connected) {
            conv.error = "Nothing was sent: Praxis isn't connected to its background service yet. It reconnects on its own; send again in a moment.";
            errorFade.restart();
            return false;
        }
        if (conv.oldHost) {
            conv.error = s.fresh ? `Nothing was sent: starting a ${conv.agentName} session needs the background service restarted.`
                : `Nothing was sent: continue this ${conv.agentName} session in a terminal, or restart the background service.`;
            errorFade.restart();
            return false;
        }
        // the agent a folder remembers may since have been signed out or removed: the chip says so,
        // and the text stays in the box
        const blocked = s.fresh && !conv.acc?.available ? composer.agentBlock(conv.agent) : "";
        if (blocked.length) {
            conv.error = `Nothing was sent: ${conv.agentName} cannot start a session (${blocked.charAt(0).toLowerCase() + blocked.slice(1)}). Choose another agent in the box.`;
            errorFade.restart();
            return false;
        }
        // a host before protocol 6 takes no files: they go in the text as @paths
        if (files.length && !conv.host.features.includes("catalog")) {
            text = [text].concat(files.map(p => /\s/.test(p) ? `@"${p}"` : `@${p}`)).join(" ");
            files = [];
        }
        const opts = { mode: conv.chosenMode };
        if (conv.chosenModel.length) opts.model = conv.chosenModel;
        if (conv.chosenEffort.length) opts.effort = conv.chosenEffort;
        if (conv.chosenAccount.length) opts.account = conv.chosenAccount;
        if (s.fresh && composer.onCopy && composer.canCopy && (conv.agent === "claude" || conv.agent === "antigravity")) opts.copy = true;
        conv.lastSent = { text: text, images: images, files: files };
        conv.authLost = null;
        conv.setCrash(s.id, "");
        conv.memEnded = null;
        if (s.fresh) {
            // the echo shows at once, and load() keeps it when the real session swaps in
            conv.pendingUser = text;
            conv.pendingImages = images;
            const said = conv.desktopContext.length ? `${text}\n\n${conv.desktopContext}` : text;
            conv.desktopContext = "";
            conv.host.request(Object.assign({ op: "start", cwd: s.cwd, text: said, images: images, files: files, agent: conv.agent }, opts), m => {
                if (m.ev !== "started") {
                    conv.pendingUser = "";
                    conv.pendingImages = [];
                    conv.giveBack(text, images, files);
                    conv.error = m.message ?? "Could not start.";
                    errorFade.restart();
                    return;
                }
                conv.starting = m.id;
                conv.started({ id: m.id, tool: m.tool || s.tool || "claude", cwd: s.cwd, title: text.split("\n")[0].slice(0, 80), prompt: text, lastPrompt: "",
                               started: Date.now(), updated: Date.now() });
            });
            toEnd.restart();
            return true;
        }
        // a new turn: what was being written for the last one is over (it stood as this turn's reply)
        conv.partialText = "";
        conv.partialThinking = "";
        conv.liveTools = [];
        conv.pendingUser = text;
        conv.pendingImages = images;
        conv.sendingNow = true;
        const sent = lookingAt.length ? `${text}\n\n(I am looking at the folder ${lookingAt} in Praxis.)` : text;
        const op = conv.live ? { op: "send", id: s.id, text: sent, images: images, files: files }
            : Object.assign({ op: "start", cwd: s.cwd, resume: s.id, text: sent, images: images, files: files }, opts);
        conv.host.request(op, m => {
            conv.testLog(`send reply ${m.ev} ${m.message ?? ""}`);
            if (m.ev === "error") {
                conv.sendingNow = false;
                conv.pendingUser = "";
                conv.pendingImages = [];
                // a queued message goes back at the head of the queue rather than disappearing; a typed one, into the box
                if (fromQueue) conv.queued = [{ text: text, images: images, files: files }].concat(conv.queued);
                else conv.giveBack(text, images, files);
                conv.error = m.message;
                errorFade.restart();
                return;
            }
            if (conv.offset < 0) conv.offset = 0;
            conv.watch();
        });
        toEnd.restart();
        return true;
    }
    // Ends the turn that is open. The host interrupts a session it runs; a turn the previous host's process is
    // finishing (leftover) is not its own, so that process is ended. An answer that is an error is said here.
    function interruptTurn() {
        const id = conv.session?.id ?? "";
        if (conv.live) {
            conv.host.request({ op: "interrupt", id: id }, m => {
                if (m.ev !== "error") return;
                conv.error = `Could not stop ${conv.agentName}: ${m.message ?? "no reply"}`;
                errorFade.restart();
            });
        } else if (conv.leftover !== null && !conv.host.stopLeftover(id)) {
            conv.error = `${conv.agentName} is still finishing a turn from before the background service restarted. It can't be stopped from here; it ends by itself.`;
            errorFade.restart();
        }
    }
    // Stop: the turn ends and nothing behind it starts a new one. What was queued would have gone out the moment
    // the turn stopped (the notch's Stop clears its queue too), so it goes back into the box, after what is there.
    function stopTurn() {
        const q = conv.queued;
        if (q.length) {
            conv.queued = [];
            if (q.some(x => x.shown)) { conv.pendingUser = ""; conv.pendingImages = []; }
            const text = q.map(x => x.text).join("\n\n");
            composer.setText(composer.text.trim().length ? `${composer.text.replace(/\s+$/, "")}\n\n${text}` : text);
            composer.take(q.reduce((a, x) => a.concat(x.images ?? [], x.files ?? []), []));
        }
        conv.interruptTurn();
    }
    // A message the host refused goes back into the box (the box clears as soon as it is handed over, and the
    // refusal comes after: it was lost and had to be typed again). Not over something typed since.
    function giveBack(text, images, files) {
        if (composer.text.trim().length) return;
        composer.setText(text);
        composer.take(images.concat(files));
    }
    function focusComposer() { composer.focusInput(); }
    // the notch's way back to the session already open: as another session's opening, its card's keys wait for the box
    // to be touched
    function opened() { composer.touched = false; }
    // Clicking a reply or a code block to read it moves the focus into that text, which then eats
    // what you type. Read-only text passes the key on, so it is caught here and typed into the box. The rail's keys
    // come here too. A waiting card's keys are not handed on: only a key pressed in the box answers it (Enter on the
    // rail's session answered the card there before it was read).
    function typeInto(e) {
        if (e.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) return;
        if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { composer.focusInput(); e.accepted = true; return; }
        // a control character is no letter: Delete's text is DEL (127), which went into the box unseen
        if (!e.text.length || e.text.charCodeAt(0) < 32 || e.text.charCodeAt(0) === 127) return;
        composer.focusInput();
        composer.insertAtCursor(e.text);
        e.accepted = true;
    }
    function take(paths) { composer.take(paths); }

    function place(cwd) {
        const home = Quickshell.env("HOME");
        return cwd === home || cwd.startsWith(home + "/") ? "~" + cwd.substring(home.length) : cwd;
    }

    // ── minimal single-tier 52px Stratum conversation header ───────────────
    // One calm line on Plane 0: title + quiet inline context on the left, frameless actions on the right,
    // scroll-activated inset seam only when content scrolls underneath (zero second ribbon, zero composer duplication!).
    Item {
        id: header
        visible: conv.session !== null
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 52

        readonly property string folderLabel: conv.shownSession ? composer.placeWord(conv.copyOf || conv.shownSession.cwd || "") : ""
        readonly property string metaLabel: {
            if (!conv.shownSession) return "";
            const s = conv.shownSession;
            if (s.fresh) return header.folderLabel;
            const parts = [];
            if (header.folderLabel.length) parts.push(header.folderLabel);
            if (conv.copyOf.length) parts.push("on a copy");
            if (conv.parentId.length) parts.push(`helper of ${conv.parentTitle}`);
            if (conv.locked) parts.push("in a terminal");
            else if (conv.limit.length) parts.push(conv.limit);
            else if (conv.forkOf.length) parts.push("copied");
            return parts.filter(p => p.length).join(" · ");
        }

        // Left: calm session title + quiet inline workspace whisper
        RowLayout {
            id: headLeft
            anchors { left: parent.left; leftMargin: 24; right: conv.finding ? findBox.left : tools.left; rightMargin: 16; verticalCenter: parent.verticalCenter }
            spacing: 10

            S.TText {
                id: title
                Layout.fillWidth: true
                Layout.minimumWidth: 80
                Layout.maximumWidth: titleFullMetrics.advanceWidth + 4
                readonly property string fullTitle: conv.shownSession ? (conv.shownSession.fresh ? "New session" : Titles.of(conv.shownSession)) : ""
                TextMetrics { id: titleFullMetrics; font: title.font; text: title.fullTitle }
                TextMetrics { id: titleFitMetrics; font: title.font; elide: Text.ElideRight; elideWidth: Math.max(40, title.width - 2); text: title.fullTitle }
                text: {
                    const e = titleFitMetrics.elidedText;
                    if (e === title.fullTitle || !e.endsWith("…")) return e;
                    const trimmed = e.replace(/\s+\S*…$/, "…");
                    return trimmed.length >= 12 ? trimmed : e;
                }
                elide: Text.ElideRight
                role: "section"
                size: 15
                wght: 520
                ink: "main"
            }

            S.TText {
                visible: subtitle.visible && title.fullTitle.length > 0
                text: "·"
                role: "meta"
                size: 13
                ink: "faint"
            }

            S.TText {
                id: subtitle
                visible: header.metaLabel.length > 0 && header.width >= 600
                text: header.metaLabel
                role: "meta"
                size: 13
                ink: parentArea.containsMouse ? "sec" : "meta"
                elide: Text.ElideMiddle
                Layout.maximumWidth: 200
                MouseArea { id: parentArea; anchors.fill: parent; enabled: conv.parentId.length > 0; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: conv.helperOpened(conv.parentId) }
            }

            Item { Layout.fillWidth: true }
        }

        // Inline Find in session (borderless Stratum recessed well)
        Item {
            id: findBox
            visible: conv.finding
            anchors { right: tools.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
            width: Math.min(300, Math.max(180, header.width - tools.width - 140))
            height: 30
            Rectangle {
                anchors.fill: parent
                radius: S.DS.rControl
                color: findField.activeFocus ? S.DS.washSubtle : S.DS.washWell
                Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
            }
            S.TFocusRing {
                shown: findField.activeFocus && S.DS.keyboardNavActive
                corner: S.DS.rControl
                outset: 0
            }
            S.TGlyph { id: findGlyph; anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter } text: "search"; size: 15; ink: "meta" }
            TextInput {
                renderType: Text.NativeRendering
                font.hintingPreference: Font.PreferNoHinting
                id: findField
                anchors { left: findGlyph.right; leftMargin: 6; right: findCount.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                font.family: S.DS.fontMain
                font.pixelSize: 13
                color: S.DS.inkMain
                selectionColor: Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.28)
                selectedTextColor: S.DS.inkMain
                clip: true
                onTextChanged: conv.findQuery = text
                Keys.onReturnPressed: e => conv.findStep((e.modifiers & Qt.ShiftModifier) ? -1 : 1)
                Keys.onEnterPressed: e => conv.findStep((e.modifiers & Qt.ShiftModifier) ? -1 : 1)
                Keys.onEscapePressed: conv.closeFind()
            }
            S.TText {
                anchors { left: findField.left; verticalCenter: parent.verticalCenter }
                visible: findField.text.length === 0
                text: "Find in session…"
                role: "meta"; size: 12; ink: "faint"
            }
            S.TText {
                id: findCount
                anchors { right: findButtons.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                text: conv.findQuery.trim().length < 2 ? "" : conv.findHits.length === 0 ? (conv.paging ? "Searching" : "0")
                    : conv.findAt < 0 ? `${conv.findHits.length}` : `${conv.findAt + 1}/${conv.findHits.length}`
                role: "meta"; size: 11; tabular: true; ink: "meta"
            }
            Row {
                id: findButtons
                anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                spacing: 2
                Repeater {
                    model: [["keyboard_arrow_up", "Previous (Shift+Enter)", -1], ["keyboard_arrow_down", "Next (Enter)", 1], ["close", "Close (Esc)", 0]]
                    delegate: Item {
                        id: fb
                        required property var modelData
                        readonly property bool usable: fb.modelData[2] === 0 || conv.findHits.length > 0 || (fb.modelData[2] < 0 && conv.more && conv.findQuery.trim().length >= 2)
                        width: 22; height: 22
                        Rectangle {
                            anchors.fill: parent; radius: 5
                            color: fb.usable && fbArea.containsMouse ? S.DS.washHover : "transparent"
                        }
                        S.TGlyph { anchors.centerIn: parent; text: fb.modelData[0]; size: 15; ink: fb.usable ? "sec" : "faint" }
                        MouseArea { id: fbArea; anchors.fill: parent; hoverEnabled: true; cursorShape: fb.usable ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: { if (fb.modelData[2] === 0) conv.closeFind(); else if (fb.usable) conv.findStep(fb.modelData[2]); } }
                        S.TTooltip { text: fb.modelData[1]; hovered: fbArea.containsMouse; below: true }
                    }
                }
            }
        }

        // Right: quiet frameless word & icon triggers (zero heavy pill chrome!)
        Row {
            id: tools
            anchors { right: parent.right; rightMargin: 16; verticalCenter: parent.verticalCenter }
            spacing: 4

            S.TButton {
                visible: conv.changes.files.length > 0 && !(conv.session?.fresh ?? false)
                anchors.verticalCenter: parent.verticalCenter
                icon: "difference"
                text: `Review · ${conv.changes.files.length}`
                variant: conv.reviewOpen ? "subtle" : "word"
                compact: true
                tooltip: `${conv.changes.files.length} changed file(s) (+${conv.changes.add} -${conv.changes.del})`
                onClicked: conv.reviewToggled()
            }

            // Running helpers/workflows/commands quiet dot indicator
            Item {
                visible: conv.runningCount > 0
                anchors.verticalCenter: parent.verticalCenter
                width: runRow.implicitWidth + 14
                height: 26
                Rectangle {
                    anchors.fill: parent
                    radius: S.DS.rControl
                    color: runArea.containsMouse ? S.DS.washSubtle : "transparent"
                }
                Row {
                    id: runRow
                    anchors.centerIn: parent
                    spacing: 6
                    Rectangle { width: 6; height: 6; radius: 3; color: S.DS.agent; anchors.verticalCenter: parent.verticalCenter }
                    S.TText { text: `${conv.runningCount} running`; role: "meta"; size: 12; tabular: true; wght: 500; ink: "sec"; anchors.verticalCenter: parent.verticalCenter }
                }
                MouseArea { id: runArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: conv.agentsToggled() }
                S.TTooltip { text: "Agents, workflows and commands running"; hovered: runArea.containsMouse; below: true }
            }

            S.TButton {
                visible: conv.session !== null && !conv.finding && !(conv.session?.fresh ?? false)
                anchors.verticalCenter: parent.verticalCenter
                icon: "search"
                variant: "word"
                compact: true
                tooltip: "Find in session (Ctrl+F)"
                onClicked: conv.openFind()
            }

            S.TButton {
                visible: conv.session !== null
                anchors.verticalCenter: parent.verticalCenter
                icon: "dock_to_right"
                variant: conv.panelOpen ? "subtle" : "word"
                compact: true
                tooltip: conv.panelOpen ? "Hide inspector (Ctrl+Alt+B)" : "Show inspector (Ctrl+Alt+B)"
                onClicked: conv.filesToggled()
            }

            S.TButton {
                visible: conv.session !== null && !conv.session.fresh
                anchors.verticalCenter: parent.verticalCenter
                icon: "push_pin"
                variant: conv.pinned ? "subtle" : "word"
                compact: true
                tooltip: conv.pinned ? "Unpin session" : "Pin session"
                onClicked: conv.pinToggled()
            }
        }
    }

    // ── the conversation ────────────────────────────────────────────────────
    // narrowed to one place of the work: said once, above the conversation, with the way back
    Item {
        id: aboutBar
        anchors { top: header.bottom; horizontalCenter: parent.horizontalCenter }
        width: conv.columnWidth
        height: conv.about.length ? 36 : 0
        visible: conv.about.length > 0
        clip: true
        Row {
            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
            spacing: 6
            S.TText { text: "Focused on"; role: "meta"; size: 13; ink: "sec" }
            S.TText { text: conv.about; role: "row"; size: 13; wght: 520; ink: "main" }
        }
        S.TButton {
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            variant: "word"
            compact: true
            text: "Show all"
            onClicked: conv.aboutCleared()
        }
    }

    ListView {
        id: list
        visible: conv.need.length === 0   // Claude Code not ready: SetupNotice instead
        anchors { left: parent.left; right: parent.right; top: aboutBar.bottom; bottom: bottomArea.top }
        clip: true
        // the previous session's rows, while a slow read of this one's goes on: dimmed, with "Reading…" over them
        opacity: conv.reading && !slowRead.running ? 0.3 : 1
        Behavior on opacity { NumberAnimation { duration: 140 } }
        model: visible ? blockModel : null
        cacheBuffer: 1600
        Keys.onPressed: e => conv.typeInto(e)
        maximumFlickVelocity: 3500
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: StyledScrollBar { id: bar; onPressedChanged: if (!pressed) list.chaseEnd() }
        // Tacit's touchpad scroll (Files has it too): one to one with the fingers, a glide after a
        // flick, one eased step per mouse notch. FastWheel restarted a 200 ms easing on every
        // touchpad event, which came out as surges and stalls (2026-10-02 "stuttering").
        // faster than Files: a conversation is long and read in passes
        GlideWheel { id: wheel; view: list; gain: 1.6; gainPerSpeed: 3; gainMax: 6; onActiveChanged: if (!active) list.chaseEnd() }
        HoverHandler {
            onPointChanged: {
                const i = list.indexAt(point.position.x + list.contentX, point.position.y + list.contentY);
                conv.hoverTurn = i >= 0 ? blockModel.get(i).turn : -1;
            }
            onHoveredChanged: if (!hovered) conv.hoverTurn = -1
        }
        TapHandler {
            acceptedDevices: PointerDevice.TouchScreen
            onTapped: point => {
                const i = list.indexAt(point.position.x + list.contentX, point.position.y + list.contentY);
                conv.touchIndex = i >= 0 && i !== conv.touchIndex ? i : -1;
                conv.touchTurn = conv.touchIndex >= 0 ? blockModel.get(conv.touchIndex).turn : -1;
            }
        }
        // where the reader scrolls to (wheel, touchpad, scrollbar or a drag) decides whether new messages
        // pull the view along: a move up leaves the end, reaching the end follows again. A move down
        // short of the end changes nothing: the glide trails the end, and a nudge down kept following off.
        onContentYChanged: {
            if (wheel.active || bar.pressed || list.moving) {
                if (list.contentY >= list.originY + list.contentHeight - list.height - 2) list.atEnd = true;
                else if (list.contentY < list.lastY) list.atEnd = false;
            }
            list.lastY = list.contentY;
            if (conv.rowsSkip > 0 && list.contentY - list.originY < list.height) conv.moreRows();
        }
        property real lastY: 0
        property bool smoothScroll: true  // false while a jump moves the view: the end is then held at once
        property bool atEnd: true         // where the reader left it: at the end, it stays there
        onMovementEnded: list.chaseEnd()
        // rows settle taller after they are laid out (rich text, the footer line), and a reply grows
        // line by line: at the end, the view goes along. Under the reader's fingers it waits and
        // glides on when they stop.
        // the jump's own move: holding the end from in here, inside the list's move, kept it from laying out the rows
        // above the last one until the next frame (an empty view, then the rows 400-640 px up sliding down)
        property bool jumping: false
        onContentHeightChanged: if (list.atEnd && !list.jumping && !list.moving && !bar.pressed && list.contentHeight > list.height) {
            if (!list.smoothScroll || !(list.Window.window?.visible ?? true)) list.contentY = list.originY + list.contentHeight - list.height;
            else if (!wheel.active) chase.start();
        }
        function chaseEnd() { if (list.atEnd && !list.moving && !wheel.active && !bar.pressed && (list.Window.window?.visible ?? true) && list.contentHeight > list.height) chase.start(); }
        // a row already drawn changing size (an agent's details coming in, a finished step) while the view is at the
        // end: the end stays put in that frame; following it a frame late pushed the bottom down first
        function pinEnd() {
            if (!list.atEnd || list.moving || wheel.active || bar.pressed || list.contentHeight <= list.height) return;
            chase.stop();
            chase.v = 0;
            list.contentY = list.originY + list.contentHeight - list.height;
        }
        // Following: the view glides after the end, a critically damped spring on the distance
        // left, so its speed follows how fast the reply grows instead of a 200 ms ease per new
        // line. It never passes the end, never turns back unless the end moved up, comes to rest
        // exactly at the end, and stops the moment the reader scrolls.
        FrameAnimation {
            id: chase
            property real v: 0                // px per second
            readonly property real rate: 24   // per second: higher trails closer, lower glides softer
            onTriggered: {
                if (!list.atEnd || list.moving || wheel.active || bar.pressed || !(list.Window.window?.visible ?? true)) { chase.v = 0; chase.stop(); return; }
                const end = Math.max(list.originY, list.originY + list.contentHeight - list.height);
                const x = list.contentY - end;
                const dt = Math.min(frameTime, 0.05);
                // toward the end only, and never so fast that it would land past it
                const v = x < 0 ? Math.max(0, Math.min(chase.v, -chase.rate * x)) : Math.min(0, Math.max(chase.v, -chase.rate * x));
                const b = v + chase.rate * x;
                const e = Math.exp(-chase.rate * dt);
                const nx = (x + b * dt) * e;
                chase.v = (v - chase.rate * b * dt) * e;
                if (Math.abs(nx) < 0.5 && Math.abs(chase.v) < 20) { chase.v = 0; chase.stop(); list.contentY = end; }
                else list.contentY = end + nx;
            }
        }
        // A window on another workspace draws no frames, and the glide runs on frames: back on screen,
        // the first frame showed the reply it had stopped at and glided down through what came
        // meanwhile. The first frame after a second without one goes straight to the end instead.
        property real lastFrame: 0
        Connections {
            target: list.Window.window
            function onFrameSwapped() {
                const now = Date.now();
                if (now - list.lastFrame > 1000 && list.atEnd && !list.moving && list.contentHeight > list.height) {
                    chase.stop();
                    chase.v = 0;
                    list.contentY = list.originY + list.contentHeight - list.height;
                }
                list.lastFrame = now;
            }
        }
        // test runs: a jump is a row on screen moving by itself (not the follow, not the reader) - watched each
        // frame on the row near the bottom of the view; the scroll position alone also moves when rows above
        // change size and the list keeps what is seen in place
        SequentialAnimation {
            id: testScroll
            // a fast skim back: six screens up in 2 s and down again (a reader's flick, not the whole conversation at once)
            NumberAnimation { target: list; property: "contentY"; to: Math.max(list.originY, list.contentY - 6 * list.height); duration: 2000; easing.type: Easing.InOutQuad }
            NumberAnimation { target: list; property: "contentY"; to: list.originY + list.contentHeight - list.height; duration: 2000; easing.type: Easing.InOutQuad }
        }
        property int testRow: -1
        Connections {
            target: list.Window.window
            enabled: conv.testRun
            function onFrameSwapped() {
                if (conv.testSwitchLeft <= 0) return;
                conv.testSwitchLeft--;
                conv.testSwitch = conv.testSwitch.concat([{ off: Math.round(list.contentY - (list.originY + list.contentHeight - list.height)),
                    top: list.indexAt(list.width / 2, list.contentY + 4), mid: list.indexAt(list.width / 2, list.contentY + list.height / 2), tall: list.contentHeight > list.height }]);
            }
        }
        property real testRowY: 0
        property int testFrames: 0
        property var testTimes: []      // frame times (ms) since the last reset: smoothness while streaming, scrolling, switching
        FrameAnimation {
            running: conv.testRun
            onTriggered: {
                list.testFrames++;
                if (list.testTimes.length < 4000) list.testTimes.push(frameTime * 1000);
                if (frameTime > 0.033) conv.testLog(`slow frame ${Math.round(frameTime * 1000)} ms`);
                // the row watched last frame, wherever it is now
                const was = list.testRow >= 0 ? list.itemAtIndex(list.testRow) : null;
                if (was) {
                    const y = was.y - list.contentY;
                    // at the end rows only ever go up, as new lines come (the follow); one going down is the list pulling
                    // back - what was seen as the jump, and the follow starts in that same frame. Away from the end
                    // nothing moves by itself.
                    const d = y - list.testRowY;
                    if ((list.atEnd ? d > 12 : Math.abs(d) > 12) && !list.moving && !conv.swapping && !conv.loading && conv.settled)
                        conv.testSnaps = conv.testSnaps.concat([{ t: Date.now() % 100000, d: Math.round(y - list.testRowY), row: list.testRow, type: conv.shownBlocks[list.testRow]?.type ?? "",
                            cy: Math.round(list.contentY), ch: Math.round(list.contentHeight), oy: Math.round(list.originY), ry: Math.round(was.y), atEnd: list.atEnd, chase: chase.running,
                            blocks: blockModel.count, echo: conv.pendingUser.length > 0, text: conv.partialText.length, thought: conv.partialThinking.length,
                            tools: conv.liveTools.length, busy: conv.busy, h: Math.round(list.height) }]);
                }
                // then the row near the bottom of the view, for the next frame
                let i = -1;
                for (const off of [40, 120, 240, list.height / 2]) {
                    i = list.indexAt(list.width / 2, list.contentY + list.height - off);
                    if (i >= 0) break;
                }
                const it = i >= 0 ? list.itemAtIndex(i) : null;
                list.testRow = it ? i : -1;
                list.testRowY = it ? it.y - list.contentY : 0;
            }
        }
        onHeightChanged: if (list.atEnd && list.contentHeight > list.height) {
            list.smoothScroll = false;
            list.contentY = list.originY + list.contentHeight - list.height;
            list.smoothScroll = true;
        }
        header: Item {
            id: listHead
            width: ListView.view ? ListView.view.width : 0
            height: conv.more ? 42 : 12
            S.TButton {
                anchors.centerIn: parent
                visible: conv.more
                variant: "word"
                compact: true
                muted: true
                text: conv.byteCursor || conv.start === 0 ? "Earlier" : `Earlier · ${conv.start}`
                onClicked: conv.earlier()
            }
        }
        // what is still being written: your message until the transcript has it, the thinking
        // and text coming in word by word, or a quiet "Working" while a tool runs
        footer: Item {
            width: ListView.view ? ListView.view.width : 0
            // while the reply's head is here ("Working", then its thinking or first words) the live part keeps at
            // least "Working"'s 34 px: a first line of text is shorter, and the end pulling back snapped the view
            height: Math.max(conv.footerHold, echo.height + Math.max(liveColumn.implicitHeight,
                (conv.busy && !conv.stepRunning) || conv.partialText.length || conv.partialThinking.length ? 34 : 0) + 16)
            // your message until the transcript has it, in exactly the space its row will take (the row's
            // 40 above, the bubble, 26 under it, 12 below): the swap moves nothing (2026-10-08, "when i am
            // sending the message jumps": the echo had 20 above and nothing under, the row grew it by ~58 px)
            onHeightChanged: {
                conv.footerNow = height;
                if (conv.testRun) { conv.testLog(`footer ${Math.round(conv.testFooterH)} -> ${Math.round(height)}`); conv.testFooterH = height; }
            }
            Item {
                id: echo
                onHeightChanged: if (conv.testRun) conv.testEchoH = height
                visible: conv.pendingUser.length > 0
                x: (parent.width - conv.columnWidth) / 2
                width: conv.columnWidth
                height: visible ? 32 + pendingBubble.height + 24 + 10 : 0
                UserBubble {
                    id: pendingBubble
                    anchors { right: parent.right; top: parent.top; topMargin: 32 }
                    maxWidth: parent.width * 0.85
                    text: conv.pendingUser
                    images: conv.pendingImages
                    viewer: conv.viewer
                }
            }
            Column {
                id: liveColumn
                x: (parent.width - conv.columnWidth) / 2
                y: echo.height
                width: conv.columnWidth
                spacing: 6
                ThinkingLine { visible: conv.partialThinking.length > 0 && conv.partialText.length === 0; width: parent.width; live: true; text: conv.partialThinking }
                // the reply being written: its finished parts laid out as its rows will be, then the tail
                Column {
                    id: liveText
                    visible: conv.partialText.length > 0
                    width: parent.width
                    Repeater {
                        model: livePieces
                        delegate: Item {
                            id: piece
                            required property string json
                            readonly property var p: JSON.parse(piece.json)
                            width: liveText.width
                            height: pieceLoader.item ? pieceLoader.item.implicitHeight + pieceLoader.item.gap : 0
                            Loader {
                                id: pieceLoader
                                x: piece.p.indent ?? 0
                                y: piece.p.type === "code" ? 6 : 0
                                width: parent.width - x
                                sourceComponent: piece.p.type === "code" ? pieceCodeC : pieceTextC
                            }
                            Component {
                                id: pieceTextC
                                ClaudeText {
                                    readonly property string html: Md.toHtml(piece.p.content, tokens)
                                    // a row's 4 under the text's end; within the text, the margin a paragraph keeps
                                    // over the next (a separate document drops it)
                                    readonly property real gap: piece.p.next === "" ? 4 : piece.p.next === "para" ? conv.lastGap(html) : 0
                                    // a list that goes on in the next run: the space under it is that run's
                                    text: piece.p.next !== "item" ? html
                                        : html.substring(0, html.lastIndexOf("<table")) + html.substring(html.lastIndexOf("<table")).replace(/margin-bottom:\d+px/, "margin-bottom:0px")
                                }
                            }
                            Component { id: pieceCodeC; CodeBlock { readonly property real gap: 22; code: piece.p.content; lang: piece.p.lang } }
                        }
                    }
                    // code still being written, uncoloured: its colours come with the block once the fence
                    // closes. Bound to the fence's language as well, this block crashed qs in the highlighter
                    // (QSyntaxHighlighter::rehighlightBlock on a stale line).
                    Item {
                        visible: conv.liveCode !== null
                        width: parent.width
                        height: visible ? liveCodeBlock.implicitHeight + 22 : 0
                        CodeBlock {
                            id: liveCodeBlock
                            x: conv.liveCode?.indent ?? 0
                            y: 6
                            width: parent.width - x
                            code: conv.liveCode?.content ?? ""
                        }
                    }
                    ClaudeText {
                        visible: conv.liveTail.length > 0 || (livePieces.count === 0 && conv.liveCode === null)
                        width: parent.width
                        markdown: conv.liveTail
                    }
                }
                ActivityGroup {
                    visible: conv.liveTools.length > 0
                    width: parent.width
                    tools: conv.liveTools
                    runningIds: conv.liveTools.map(t => t.id)
                    openIds: conv.openIds
                    viewer: conv.viewer
                    files: conv.files
                }
                Row {
                    visible: conv.busy && !conv.stepRunning && conv.partialText.length === 0 && conv.partialThinking.length === 0 && conv.liveTools.length === 0
                    height: visible ? 34 : 0
                    spacing: 7
                    Item { width: 17; height: 17; anchors.verticalCenter: parent.verticalCenter; LiveDot { anchors.centerIn: parent } }
                    ShineText {
                        anchors.verticalCenter: parent.verticalCenter
                        width: implicitWidth
                        text: "Working"
                        pixelSize: 15
                        weight: Font.Medium
                        active: parent.visible
                        rests: true
                    }
                    S.TText {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: conv.busySeconds > 0
                        text: Words.span(conv.busySeconds * 1000)   // as the reply's footer will say it
                        role: "meta"
                        size: 13
                        tabular: true
                        ink: "sec"
                    }
                    S.TText {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: conv.afterCompact
                        text: "· the rest shows here once the turn finishes"
                        role: "meta"
                        size: 13
                        ink: "meta"
                    }
                }
                // quiet, as a note row: the turn ended with no reply and no sign of why
                S.TText {
                    visible: conv.cutOff
                    width: parent.width
                    topPadding: 12
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    text: "This turn was cut off when the service stopped. Send a message to carry on."
                    role: "meta"
                    size: 13
                    ink: "meta"
                }
            }
        }

        delegate: Item {
            id: d
            required property string json
            required property double born
            required property int index
            readonly property var b: JSON.parse(d.json)
            // a lean row as built (lookup): an opened line's steps. Taken only for the row as shown (a reply for a row the
            // host has moved on from waits for the update that follows); while a line is open the last one stays until the
            // next comes, and a closed row lets it go
            property var full: null
            property string fullFor: ""
            property var fullWanted: null    // a copy asked while the row was changing: read again with the next row
            function readFull(then) {
                conv.lookup({ row: d.index + conv.rowsSkip }, m => {
                    if (!d) return;
                    if (!m.full || m.lean !== d.json) { if (then) d.fullWanted = then; return; }
                    d.full = m.full;
                    d.fullFor = d.json;
                    if (then) then(m.full);
                });
            }
            readonly property bool wantsFull: d.b.cut === true && (loader.item?.anyOpen ?? false)
            onBChanged: {
                if (d.fullWanted) { const then = d.fullWanted; d.fullWanted = null; d.readFull(then); }
                else if (d.wantsFull) { if (d.fullFor !== d.json) d.readFull(); }
                else d.full = null;
            }
            onWantsFullChanged: if (d.wantsFull && (d.full === null || d.fullFor !== d.json)) d.readFull()
            readonly property bool isLast: d.index === blockModel.count - 1
            readonly property bool isLastProof: d.b.type === "proof" && d.index === conv.lastProofIndex
            width: ListView.view ? ListView.view.width : 0
            height: loader.item ? loader.item.implicitHeight + d.above + d.below : 0
            readonly property real above: d.b.gap ? 16 : d.b.type === "user" ? 32 : d.b.type === "note" ? 12 : d.b.type === "code" ? 6 : d.b.type === "footer" ? 2 : d.b.type === "changes" || d.b.type === "fschanges" ? 10 : d.b.type === "proof" || d.b.type === "helper" ? 8 : d.b.type === "handed" ? 32
                : d.b.type === "activity" || d.b.type === "thinking" || d.b.type === "tool" ? 6 : 0
            readonly property real below: d.b.type === "text" ? 4 : d.b.type === "code" ? 14 : d.b.type === "note" ? 12 : d.b.type === "user" ? 10 : d.b.type === "footer" ? 8
                : d.b.type === "activity" || d.b.type === "thinking" ? 4 : 4
            // a row that just arrived rises into place
            opacity: 1
            transform: Translate { id: rise; y: 0 }
            property bool drawn: false
            readonly property real testT0: conv.testRun ? Date.now() : 0
            onHeightChanged: if (d.drawn && conv.settled && !conv.swapping) Qt.callLater(list.pinEnd)
            Component.onCompleted: {
                if (conv.testRun) {
                    const k = d.b.type, e = conv.testBuilt[k] ?? { n: 0, ms: 0, max: 0 }, ms = Date.now() - d.testT0;
                    e.n++; e.ms += ms; e.max = Math.max(e.max, ms);
                    conv.testBuilt[k] = e;
                }
                // a row released before the next frame (rows built and dropped during a jump) is gone by then
                Qt.callLater(() => { if (d) d.drawn = true; });
                if (conv.testRun && conv.settled) conv.testLog(`drawn ${d.index} ${d.b.type} h=${Math.round(d.height)} hold=${Math.round(conv.footerHold)} until=${conv.footerHoldUntil}`);
                if (conv.footerHold > 0 && d.index >= conv.footerHoldUntil) conv.releaseFooter();
                if (d.born > 0 && Date.now() - d.born < 800) appear.start();
            }
            ParallelAnimation {
                id: appear
                NumberAnimation { target: d; property: "opacity"; from: 0; to: 1; duration: 260; easing.type: Easing.OutCubic }
                NumberAnimation { target: rise; property: "y"; from: 10; to: 0; duration: 320; easing.type: Easing.OutCubic }
            }
            Loader {
                id: loader
                x: (d.width - conv.columnWidth) / 2 + (d.b.indent ?? 0)
                y: d.above
                width: Math.max(0, conv.columnWidth - (d.b.indent ?? 0))
                sourceComponent: {
                    switch (d.b.type) {
                    case "user": return userC;
                    case "code": return codeC;
                    case "tool": return toolC;
                    case "activity": return activityC;
                    case "agents": return agentsC;
                    case "workflow": return workflowC;
                    case "swarm": return swarmC;
                    case "thinking": return thinkC;
                    case "note": return noteC;
                    case "footer": return footerC;
                    case "proof": return proofC;
                    case "helper": return helperC;
                    case "handed": return handedC;
                    case "changes": return changesC;
                    case "fschanges": return fschangesC;
                    }
                    return textC;
                }
            }
            Component {
                id: userC
                // your message; hovering shows when you sent it and what you can do with it
                Item {
                    implicitHeight: bubble.height + 24 + (goBack.visible ? goBack.height + 10 : 0)
                    Component.onCompleted: if (conv.echoHandoff) { conv.testLog(`handoff row=${Math.round(implicitHeight + 42)} echo=${Math.round(conv.testEchoH)}`); conv.takeEcho(); }
                    HoverHandler { id: userHover }
                    // "go back to here": what it does, what changed in files since, and the choice
                    Rectangle {
                        id: goBack
                        visible: conv.rewindAt.length > 0 && conv.rewindAt === (d.b.rec ?? "")
                        anchors { right: parent.right; top: bubble.bottom; topMargin: 28 }
                        width: Math.min(parent.width, 520)
                        height: visible ? backCol.implicitHeight + 28 : 0
                        radius: S.DS.rCard
                        color: S.DS.washTray
                        readonly property var files: conv.rewindFiles?.filesChanged ?? []
                        readonly property bool canFiles: !!conv.caps?.rewindFiles && (conv.rewindFiles?.canRewind ?? false) && goBack.files.length > 0
                        Column {
                            id: backCol
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14; leftMargin: 16; rightMargin: 16 }
                            spacing: 8
                            S.TText { text: "Go back to before this message?"; role: "row"; size: 15; wght: 560; ink: "main" }
                            S.TText {
                                width: parent.width
                                wrapMode: Text.Wrap
                                text: "Everything after it is set aside, and this message returns to the box so you can edit and resend it."
                                role: "meta"
                                size: 13
                                ink: "sec"
                            }
                            Row {
                                visible: conv.rewindFiles === null
                                spacing: 8
                                Spinner { implicitSize: 14; colShape: S.DS.accent; anchors.verticalCenter: parent.verticalCenter }
                                S.TText { text: "Checking which files changed since…"; role: "meta"; size: 13; ink: "sec"; anchors.verticalCenter: parent.verticalCenter }
                            }
                            S.TText {
                                visible: goBack.canFiles
                                width: parent.width
                                wrapMode: Text.Wrap
                                text: `${goBack.files.length} ${goBack.files.length === 1 ? "file has" : "files have"} changed since: ${goBack.files.map(f => f.split("/").pop()).slice(0, 4).join(", ")}${goBack.files.length > 4 ? ", …" : ""}`
                                role: "meta"
                                size: 13
                                ink: "sec"
                            }
                            Flow {
                                width: parent.width
                                spacing: 8
                                S.TButton { variant: "primary"; compact: true; text: conv.rewinding ? "Going back…" : "Go back"; onClicked: if (!conv.rewinding) conv.doRewind(d.b.rec, false) }
                                S.TButton {
                                    visible: goBack.canFiles
                                    variant: "subtle"
                                    compact: true
                                    text: `Go back and restore ${goBack.files.length === 1 ? "the file" : goBack.files.length + " files"}`
                                    onClicked: if (!conv.rewinding) conv.doRewind(d.b.rec, true)
                                }
                                S.TButton { variant: "word"; compact: true; muted: true; text: "Cancel"; onClicked: conv.rewindAt = "" }
                            }
                        }
                    }
                    UserBubble { id: bubble; anchors.right: parent.right; maxWidth: parent.width * 0.85; text: d.b.text; mono: d.b.mono ?? false; images: d.b.images ?? []; viewer: conv.viewer }
                    // shown on hover, on a tap, or while one of them has the keyboard (Tab): hidden, they take no clicks
                    Row {
                        id: acts
                        property int focused: 0
                        anchors { right: parent.right; top: bubble.bottom; topMargin: 4 }
                        spacing: 12
                        opacity: userHover.hovered || conv.touchIndex === d.index || acts.focused > 0 ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 120 } }
                        S.TText {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: (d.b.ts ?? 0) > 0
                            text: Qt.formatDateTime(new Date(d.b.ts), "d MMM, hh:mm")
                            role: "meta"
                            size: 13
                            tabular: true
                            ink: "meta"
                        }
                        Repeater {
                            model: [{ glyph: "content_copy", tip: "Copy", run: () => Quickshell.clipboardText = d.b.text, check: true },
                                    { glyph: "edit", tip: "Edit in the box", run: () => composer.addText(d.b.text), hide: conv.locked },
                                    { glyph: "replay", tip: "Send again", run: () => conv.send(d.b.text.length ? d.b.text : "Look at this.", d.b.images ?? []), hide: conv.locked || conv.busy, pictures: true },
                                    { glyph: "undo", tip: "Go back to here", run: () => conv.askRewind(d.b.rec), hide: conv.locked || conv.busy || conv.rewinding || !(d.b.rec ?? "").length || !conv.caps?.rewind || conv.borrowedFrom.length > 0 }]
                            delegate: S.TGlyph {
                                id: act
                                required property var modelData
                                property bool done: false   // Copy: a check for a moment, as under a reply
                                function use() { modelData.run(); if (modelData.check) { act.done = true; actReset.restart(); } }
                                visible: !modelData.hide && (d.b.text.length > 0 || (!!modelData.pictures && (d.b.images ?? []).length > 0))
                                anchors.verticalCenter: parent.verticalCenter
                                text: act.done ? "check" : modelData.glyph
                                size: 16
                                ink: actArea.containsMouse || activeFocus ? "main" : "sec"
                                activeFocusOnTab: true
                                onActiveFocusChanged: acts.focused += activeFocus ? 1 : -1
                                Keys.onReturnPressed: act.use()
                                Keys.onEnterPressed: act.use()
                                Keys.onSpacePressed: act.use()
                                MouseArea { id: actArea; anchors { fill: parent; margins: -5 } enabled: acts.opacity > 0.5; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: act.use() }
                                Timer { id: actReset; interval: 1500; onTriggered: act.done = false }
                                StyledToolTip { text: modelData.tip; extraVisibleCondition: actArea.containsMouse }
                            }
                        }
                    }
                }
            }
            Component {
                id: changesC
                ChangesCard {
                    files: d.b.files
                    add: d.b.add
                    del: d.b.del
                    cwd: conv.session?.cwd ?? ""
                    undo: (d.b.rec ?? "").length && conv.undoneRecs.includes(d.b.rec) ? "done" : ""
                    canUndo: (d.b.latest ?? false) && (d.b.rec ?? "").length > 0 && !conv.locked && !conv.busy && !!conv.caps?.rewindFiles && !conv.borrowedFrom.length
                    onViewChanges: conv.changesViewed(d.b.edits ?? [])
                    onUndoAsked: done => conv.undoTurn(d.b.rec, done)
                }
            }
            Component {
                id: fschangesC
                ChangesCard {
                    fs: d.b.fs
                    cwd: conv.session?.cwd ?? ""
                    onCopy: conv.copyOf.length > 0
                    canUndo: !conv.locked && !conv.busy && !(conv.copyOf.length > 0 && (d.b.fs?.turn ?? 0) < (conv.copyState?.kept?.at ?? 0))
                    onUndoAsked: done => conv.putBack(d.b.fs.turn, done)
                }
            }
            Component {
                id: handedC
                // the task as the parent agent handed it over, on the agent's side, in the secondary ink
                Column {
                    spacing: 6
                    S.TText {
                        text: `Handed over by your agent${conv.parentTitle.length ? " from " + conv.parentTitle : ""}`
                        textFormat: Text.PlainText
                        role: "meta"
                        size: 13
                        ink: handArea.containsMouse ? "main" : "meta"
                        MouseArea { id: handArea; anchors.fill: parent; enabled: conv.parentId.length > 0; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: conv.helperOpened(conv.parentId) }
                    }
                    ClaudeText { width: conv.columnWidth; markdown: d.b.text; quiet: true }
                }
            }
            Component {
                id: helperC
                HelperLine {
                    item: d.b.item
                    live: childId.length ? (conv.host.live[childId] ?? null) : null
                    onOpened: id => conv.helperOpened(id)
                    onStopAsked: id => conv.host.request({ op: "interrupt", id: id })
                }
            }
            Component {
                id: proofC
                ProofLine {
                    view: d.b.view ?? null
                    // the agent's proposed checks, on the newest turn's line; a session on a copy has them in its bar
                    claims: d.isLastProof && !conv.copyOf.length ? conv.claims : []
                    results: conv.checks
                    onCheckAsked: (words, command) => conv.runCheck(words, command)
                    onStepOpened: id => conv.revealStep(id)
                }
            }
            Component {
                id: footerC
                // under a finished reply: model · how long · when, and copy; shown while the pointer is
                // on that turn
                Row {
                    id: foot
                    property int focused: 0
                    spacing: 10
                    height: 24
                    opacity: conv.hoverTurn === d.b.turn || conv.touchTurn === d.b.turn || foot.focused > 0 ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 140 } }
                    function pretty(m) {
                        const raw = String(m ?? "");
                        const x = /claude-([a-z]+)-(\d+)(?:-(\d+))?/.exec(raw);
                        if (x) return x[1].charAt(0).toUpperCase() + x[1].substring(1) + " " + x[2] + (x[3] && x[3].length <= 2 ? "." + x[3] : "");
                        if (raw.startsWith("gemini-")) {
                            const em = raw.match(/-(minimal|low|medium|high|xhigh|max)$/);
                            const base = em ? raw.slice(0, -em[0].length) : raw;
                            const out = [];
                            for (const p of base.split("-")) {
                                if (/^\d+$/.test(p) && out.length && /^\d+(\.\d+)*$/.test(out[out.length - 1])) out[out.length - 1] += "." + p;
                                else out.push(/^\d/.test(p) ? p : p.charAt(0).toUpperCase() + p.slice(1));
                            }
                            return out.join(" ") + (em ? `, ${em[1] === "xhigh" ? "extra high" : em[1]}` : "");
                        }
                        return raw;
                    }
                    S.TText {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: text.length > 0
                        text: [parent.pretty(d.b.model), d.b.secs > 0 ? Words.span(d.b.secs * 1000) : "",
                               d.b.ts > 0 ? Qt.formatDateTime(new Date(d.b.ts), "hh:mm") : ""].filter(x => x.length).join(" · ")
                        role: "meta"
                        size: 13
                        tabular: true
                        ink: "meta"
                    }
                    S.TGlyph {
                        id: copyTurn
                        property bool done: false
                        anchors.verticalCenter: parent.verticalCenter
                        text: copyTurn.done ? "check" : "content_copy"
                        size: 15
                        ink: copyArea.containsMouse || activeFocus ? "main" : "sec"
                        activeFocusOnTab: true
                        onActiveFocusChanged: foot.focused += activeFocus ? 1 : -1
                        function copy() {
                            // a lean row's prose is read from the view when it is copied
                            const copied = f => { Quickshell.clipboardText = f.text; copyTurn.done = true; copyReset.restart(); };
                            if (d.b.cut && d.full && d.fullFor === d.json) copied(d.full);
                            else if (d.b.cut) d.readFull(copied);
                            else { Quickshell.clipboardText = d.b.text; copyTurn.done = true; copyReset.restart(); }
                        }
                        Keys.onReturnPressed: copyTurn.copy()
                        Keys.onEnterPressed: copyTurn.copy()
                        Keys.onSpacePressed: copyTurn.copy()
                        MouseArea { id: copyArea; anchors { fill: parent; margins: -5 } enabled: foot.opacity > 0.5; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: copyTurn.copy() }
                        Timer { id: copyReset; interval: 1500; onTriggered: copyTurn.done = false }
                        StyledToolTip { text: "Copy reply"; extraVisibleCondition: copyArea.containsMouse }
                    }
                }
            }
            Component { id: textC; ClaudeText { markdown: d.b.content; quiet: d.b.note ?? false; highlight: conv.finding ? conv.findQuery.trim() : ""; places: conv.places; onPlaceOpened: rel => conv.placeOpened(rel) } }
            Component { id: codeC; CodeBlock { code: d.b.content; lang: d.b.lang } }
            Component { id: toolC; ToolLine { item: d.b.item; openIds: conv.openIds; onToggled: key => conv.toggleOpen(key); viewer: conv.viewer; files: conv.files; running: conv.runningIds.includes(d.b.item.id) } }
            Component {
                id: activityC
                ActivityGroup {
                    tools: d.b.tools
                    cut: d.b.cut ?? false
                    full: d.full?.tools ?? null
                    editsSaid: d.b.editsSaid ?? false; openIds: conv.openIds; onToggled: key => conv.toggleOpen(key); viewer: conv.viewer; files: conv.files; runningIds: conv.runningIds; asking: conv.pending.length > 0 && d.isLast
                }
            }
            // the rows stay while Details shows Agents too (folded to one line, the conversation moved under you
            // and the live steps went from where you were reading: council r15)
            Component { id: agentsC; AgentsGroup { calls: d.b.calls; info: conv.agentsInfo; pending: conv.running || (conv.agentsInfo === null && conv.host.connected); now: conv.clock; openAgent: conv.openAgent; onOpened: a => conv.agentOpened(a) } }
            Component {
                id: workflowC
                WorkflowCard {
                    item: d.b.item
                    run: (conv.agentsInfo?.workflows ?? []).find(w => w.call === d.b.item.id) ?? null
                    open: run !== null && conv.openRun === run.run
                    canStop: conv.canStop
                    pending: conv.running || (conv.agentsInfo === null && conv.host.connected)
                    now: conv.clock
                    onOpened: if (run) conv.runOpened(run.run)
                    onStopRequested: task => conv.stopTask(task)
                }
            }
            Component {
                id: swarmC
                SwarmCard {
                    item: d.b.item
                    swarm: (conv.agentsInfo?.swarms ?? [])[0] ?? null
                    open: swarm !== null && conv.openSwarm === swarm.swarm
                    now: conv.clock
                    onOpened: if (swarm) conv.swarmOpened(swarm.swarm)
                }
            }
            Component { id: thinkC; ThinkingLine { text: d.b.text; openIds: conv.openIds; onToggled: key => conv.toggleOpen(key) } }
            Component {
                id: noteC
                // one line, cut short: a long background-task summary ran off both sides; meta ink, not faded with opacity
                S.TText { horizontalAlignment: Text.AlignHCenter; text: d.b.text; elide: Text.ElideRight; maximumLineCount: 1; role: "meta"; size: 13; ink: "meta" }
            }
        }
    }

    Item {
        id: toLatest
        z: 1
        readonly property bool wanted: !list.atEnd && list.contentHeight > list.height + 40 && conv.session !== null
        anchors { horizontalCenter: list.horizontalCenter; bottom: list.bottom; bottomMargin: 14 }
        width: latestRow.implicitWidth + 28
        height: 34
        opacity: wanted ? 1 : 0
        visible: opacity > 0
        scale: wanted ? 1 : 0.88
        Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
        S.MaterialSurface {
            anchors.fill: parent
            radius: 17
            role: 4
            hovered: latestArea.containsMouse
            pressed: latestArea.pressed
            fillColor: S.DS.floatingRailGround
            edgeColor: "transparent"
            shadowStrength: 0.45
        }
        Row {
            id: latestRow
            anchors.centerIn: parent
            spacing: 6
            S.TGlyph { anchors.verticalCenter: parent.verticalCenter; text: "arrow_downward"; size: 16; ink: "main" }
            S.TText { anchors.verticalCenter: parent.verticalCenter; text: conv.busy ? "Back to the work" : "Latest"; role: "row"; size: 13; wght: 500; ink: "main" }
        }
        MouseArea { id: latestArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: toEnd.restart() }
        StyledToolTip { text: conv.busy ? "Back to what it's doing" : "Latest"; extraVisibleCondition: latestArea.containsMouse }
    }

    // a click beside the box's open menu closes it, and does nothing else
    MouseArea {
        z: 2
        anchors.fill: parent
        enabled: composer.menuOpen
        acceptedButtons: Qt.AllButtons
        onPressed: composer.dismiss()
    }

    // ── bottom: changes line, permission questions, the message box ────────
    Column {
        id: bottomArea
        z: 4   // the box's menu opens over the conversation and what lies on it
        visible: conv.session !== null && conv.need.length === 0   // Claude Code not ready: SetupNotice instead
        x: (parent.width - conv.columnWidth) / 2
        width: conv.columnWidth
        anchors.bottom: parent.bottom
        spacing: 12   // two outlined cards never crowd each other or the box
        // Single prioritized status banner slot above composer (never stack multiple notices at once)
        readonly property string topBannerKind: conv.hostNote.length > 0 ? "host"
            : conv.memEnded !== null ? "memEnded"
            : conv.crashNote.length > 0 ? "crash"
            : conv.authLost !== null ? "auth"
            : (conv.oldHost && conv.host.connected && conv.resumeCommand.length > 0) ? "oldHost"
            : (conv.live?.alive && (conv.live?.memHot ?? null) !== null) ? "memHot"
            : ""
        Item {
            visible: bottomArea.topBannerKind === "host"
            width: parent.width
            height: visible ? 32 : 0
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8
                Spinner { visible: conv.hostNote === "reconnecting"; implicitSize: 14; colShape: S.DS.accent; anchors.verticalCenter: parent.verticalCenter }
                S.TGlyph { visible: conv.hostNote !== "reconnecting"; text: "error"; size: 16; ink: "sec"; anchors.verticalCenter: parent.verticalCenter }
                S.TText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: conv.hostNote === "reconnecting" ? "Reconnecting to Praxis…"
                        : conv.hostNote === "outdated" ? "Praxis was updated and needs a quick restart."
                        : "Praxis is paused and needs a restart."
                    role: "meta"
                    size: 13
                    ink: "sec"
                }
            }
            S.TButton {
                visible: conv.hostNote !== "reconnecting"
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                variant: "subtle"
                compact: true
                text: "Restart"
                onClicked: conv.restartHost()
            }
        }
        // an old host would run this session as Claude Code: it goes on in its own CLI
        Item {
            id: oldHostNote
            property bool copied: false
            visible: bottomArea.topBannerKind === "oldHost"
            width: parent.width
            height: visible ? 32 : 0
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8
                S.TGlyph { text: "open_in_new"; size: 16; ink: "sec"; anchors.verticalCenter: parent.verticalCenter }
                S.TText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: `Continue this ${conv.agentName} session outside Praxis`
                    role: "meta"
                    size: 13
                    ink: "sec"
                }
            }
            S.TButton {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                variant: "subtle"
                compact: true
                text: oldHostNote.copied ? "Copied" : "Copy command"
                onClicked: { Quickshell.clipboardText = conv.resumeCommand; oldHostNote.copied = true; copiedReset.restart(); }
            }
            Timer { id: copiedReset; interval: 1500; onTriggered: oldHostNote.copied = false }
        }
        // the process ended for want of a sign-in: Sign in opens the account's step; once it is
        // back, Send again sends the message it was given
        Item {
            id: authNote
            readonly property bool back: !!conv.acc?.available && conv.acc.stepOf(conv.agent, conv.chosenAccount) === "ready"
            // Send again only for a message sent from here
            readonly property bool act: !authNote.back || !!conv.authLost?.text
            visible: bottomArea.topBannerKind === "auth"
            width: parent.width
            height: visible ? 32 : 0
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                S.TText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: authNote.back ? `Signed in to ${conv.agentName}`
                        : conv.authLost?.reason === "expired" ? `Your ${conv.agentName} sign-in has expired` : `${conv.agentName} isn't signed in`
                    role: "meta"
                    size: 13
                    ink: "sec"
                }
                S.TText {
                    visible: authNote.act
                    anchors.verticalCenter: parent.verticalCenter
                    text: "·"
                    role: "meta"
                    size: 13
                    ink: "faint"
                }
                S.TButton {
                    visible: authNote.act
                    anchors.verticalCenter: parent.verticalCenter
                    variant: "word"
                    compact: true
                    text: authNote.back ? "Send again" : "Sign in"
                    onClicked: {
                        if (!authNote.back) {
                            composer.openMenu("agent");
                            return;
                        }
                        const l = conv.authLost;
                        conv.authLost = null;
                        if (l?.text) conv.send(l.text, l.images, l.files);
                    }
                }
            }
        }
        Row {
            visible: bottomArea.topBannerKind === "crash"
            width: parent.width
            spacing: 10
            S.TText {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(0, parent.width - dismissCrashBtn.implicitWidth - 10)
                text: conv.crashNote
                wrapMode: Text.Wrap
                role: "meta"
                size: 13
                ink: "risk"
            }
            S.TButton {
                id: dismissCrashBtn
                anchors.verticalCenter: parent.verticalCenter
                variant: "word"
                compact: true
                text: "Dismiss"
                onClicked: conv.setCrash(conv.session.id, "")
            }
        }
        // the process was stopped for memory: say why plainly, keep the conversation resumable,
        // and offer Send again or Activity right above the box
        Item {
            id: memEndedNote
            readonly property bool canResend: !!conv.memEnded?.text
            visible: bottomArea.topBannerKind === "memEnded"
            width: parent.width
            height: visible ? 32 : 0
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                S.TText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: conv.memEnded?.kind === "memoryLimit"
                        ? "Paused to save memory"
                        : "This session ran out of memory and paused"
                    role: "meta"
                    size: 13
                    ink: "sec"
                }
                S.TText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "·"
                    role: "meta"
                    size: 13
                    ink: "faint"
                }
                S.TButton {
                    anchors.verticalCenter: parent.verticalCenter
                    variant: "word"
                    compact: true
                    text: memEndedNote.canResend ? "Send again" : "Resume"
                    onClicked: {
                        const m = conv.memEnded;
                        conv.memEnded = null;
                        if (m?.text) conv.send(m.text, m.images, m.files);
                        else conv.focusComposer();
                    }
                }
                S.TText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "·"
                    role: "meta"
                    size: 13
                    ink: "faint"
                }
                S.TButton {
                    anchors.verticalCenter: parent.verticalCenter
                    variant: "word"
                    compact: true
                    muted: true
                    text: "Activity"
                    onClicked: Quickshell.execDetached([`${Directories.tacitBin}/activity-open`])
                }
            }
        }
        // a running session near its memory cap or under scope pressure: quiet heads-up only while hot
        Item {
            id: memHotNote
            readonly property var hot: conv.live?.alive ? (conv.live?.memHot ?? null) : null
            visible: bottomArea.topBannerKind === "memHot"
            width: parent.width
            height: visible ? 28 : 0
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                S.TText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: {
                        const m = memHotNote.hot;
                        if (!m) return "";
                        const used = (m.bytes / 1073741824).toFixed(1);
                        const lim = m.limit > 0 ? ` of ${Math.round(m.limit / 1073741824)} GB` : " GB";
                        return m.psi >= 15 ? `Tight on memory (${used}${lim})` : `Using ${used}${lim} memory`;
                    }
                    role: "meta"
                    size: 13
                    tabular: true
                    ink: (memHotNote.hot?.psi ?? 0) >= 15 ? "accent" : "sec"
                }
                S.TText {
                    visible: !conv.busy && !!conv.session?.id
                    anchors.verticalCenter: parent.verticalCenter
                    text: "·"
                    role: "meta"
                    size: 13
                    ink: "faint"
                }
                S.TButton {
                    visible: !conv.busy && !!conv.session?.id
                    anchors.verticalCenter: parent.verticalCenter
                    variant: "word"
                    compact: true
                    text: "Free memory"
                    onClicked: conv.host.request({ op: "close", id: conv.session.id })
                }
                S.TText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "·"
                    role: "meta"
                    size: 13
                    ink: "faint"
                }
                S.TButton {
                    anchors.verticalCenter: parent.verticalCenter
                    variant: "word"
                    compact: true
                    muted: true
                    text: "Activity"
                    onClicked: Quickshell.execDetached([`${Directories.tacitBin}/activity-open`])
                }
            }
        }
        S.TText {
            visible: conv.error.length > 0
            width: parent.width
            text: conv.error
            wrapMode: Text.Wrap
            role: "meta"
            size: 13
            ink: "risk"
        }
        Repeater {
            model: conv.waitingShown
            delegate: Rectangle {
                id: w
                required property var modelData
                width: bottomArea.width
                height: 36
                radius: S.DS.rCard
                color: S.DS.washWell
                HoverHandler { id: wHover }
                S.TGlyph {
                    id: wGlyph
                    anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                    text: "schedule_send"
                    size: 16
                    ink: "sec"
                }
                S.TText {
                    anchors { left: wGlyph.right; leftMargin: 8; right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                    text: w.modelData
                    elide: Text.ElideRight
                    role: "row"
                    size: 14
                    ink: "sec"
                }
                StyledToolTip { text: `Queued: ${conv.agentName} will read this after the current step`; extraVisibleCondition: wHover.hovered }
            }
        }
        Repeater {
            model: conv.queued.filter(q => !q.shown)
            delegate: Rectangle {
                id: q
                required property var modelData
                required property int index
                width: bottomArea.width
                height: 36
                radius: S.DS.rCard
                color: S.DS.washWell
                HoverHandler { id: qHover }
                S.TGlyph {
                    id: qGlyph
                    anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
                    text: "schedule_send"
                    size: 16
                    ink: "sec"
                }
                S.TText {
                    anchors { left: qGlyph.right; leftMargin: 8; right: qClose.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    text: q.modelData.text
                    elide: Text.ElideRight
                    role: "row"
                    size: 14
                    ink: "sec"
                }
                S.TGlyph {
                    id: qClose
                    anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                    text: "close"
                    size: 16
                    ink: qArea.containsMouse ? "main" : "sec"
                    MouseArea {
                        id: qArea
                        anchors { fill: parent; margins: -6 }
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: conv.queued = conv.queued.filter(x => x !== q.modelData)
                    }
                }
                StyledToolTip { text: "Sends when the current turn finishes"; extraVisibleCondition: qHover.hovered }
            }
        }
        // the plan's limit is used up: when it comes back, Continue then, or another account now
        Loader {
            id: limitedCard
            active: conv.session !== null && !(conv.session?.fresh ?? false) && Limits.limited(conv.limitsNow)
            visible: active && item !== null && item.wanted && !conv.busy
            width: parent.width
            sourceComponent: LimitedCard {
                limits: conv.limitsNow
                others: conv.otherAccounts
                armed: conv.continueAt > 0
                onArmAsked: on => conv.armContinue(on)
                onAccountAsked: (id, label) => conv.switchAccount(id, label)
            }
        }
        // a session on a copy: what it changed, waiting for Keep
        Loader {
            id: keepBar
            active: conv.copyOf.length > 0
            visible: active && item !== null && item.wanted
            width: parent.width
            sourceComponent: KeepBar {
                copy: conv.copyState
                claims: conv.claims
                checks: conv.checks
                working: conv.busy
                onKeepAsked: (skip, theirs, merge) => conv.keepCopy(skip, theirs, merge)
                onThrowAsked: conv.throwCopy()
                onPushAsked: conv.pushCopy()
                onCheckAsked: (words, command) => conv.runCheck(words, command)
                onCompareAsked: rel => conv.compareAsked(rel)
                onUndoAsked: conv.undoKeep()
                onConflictsDismissed: conv.copyState = Object.assign({}, conv.copyState, { conflicts: [], conflictInfo: [] })
            }
        }
        Repeater {
            id: asks
            model: askRows
            delegate: Loader {
                id: ask
                required property string request
                required property int index
                // only the first card answers to the keys, and not while a menu of the box is open
                readonly property bool keys: ask.index === 0 && composer.menu === ""
                // the entry as the host last sent it, kept while the request is still pending but gone a moment from the list
                readonly property var found: conv.pending.find(p => String(p.request) === ask.request)
                property var modelData: ({})
                onFoundChanged: if (ask.found && JSON.stringify(ask.found) !== JSON.stringify(ask.modelData)) ask.modelData = ask.found
                Component.onCompleted: if (ask.found) ask.modelData = ask.found
                active: ask.modelData.request !== undefined
                width: bottomArea.width
                sourceComponent: ask.modelData.tool === "AskUserQuestion" || ask.modelData.tool === "Choose" ? questionCard : ask.modelData.tool === "Door" || ask.modelData.tool === "Wall" ? doorCard : permissionCard
                Component {
                    id: questionCard
                    QuestionCard {
                        id: qc
                        agentName: composer.agentLabel
                        pending: ask.modelData
                        keys: ask.keys
                        kept: conv.asksKept[ask.request] ?? null
                        onHalfChanged: conv.asksKept[ask.request] = half
                        // the question on top takes what is written in the message box as its answer
                        Component.onCompleted: if (ask.index === 0) conv.questionBox = qc
                        Component.onDestruction: if (conv.questionBox === qc) conv.questionBox = null
                        Connections {
                            target: ask
                            function onIndexChanged() {
                                if (ask.index === 0) conv.questionBox = qc;
                                else if (conv.questionBox === qc) conv.questionBox = null;
                            }
                        }
                        // the conversation keeps the rest of the window
                        maxHeight: Math.max(120, (conv.height - header.height) * 0.6)
                        onAnswered: input => conv.answer({ op: "answer", id: conv.session.id, request: ask.modelData.request, allow: true, input: input })
                        onSkipped: conv.answer({ op: "answer", id: conv.session.id, request: ask.modelData.request, allow: false, message: "The user skipped the question." })
                    }
                }
                // the network door: a host the agent has not been allowed
                Component {
                    id: doorCard
                    DoorCard {
                        pending: ask.modelData
                        folder: conv.copyOf || (conv.session?.cwd ?? "")
                        keys: ask.keys
                        enterArmed: composer.touched
                        onAnswered: (allow, scope) => conv.answer({ op: "answer", id: conv.session.id, request: ask.modelData.request, allow: allow, input: { scope: scope } })
                    }
                }
                Component {
                    id: chooseCard
                    ChooseCard {
                        pending: ask.modelData
                        keys: ask.keys
                        kept: conv.asksKept[ask.request] ?? null
                        onHalfChanged: conv.asksKept[ask.request] = half
                        maxHeight: Math.max(120, (conv.height - header.height) * 0.6)
                        onAnswered: input => conv.answer({ op: "answer", id: conv.session.id, request: ask.modelData.request, allow: true, input: input })
                        onDeclined: conv.answer({ op: "answer", id: conv.session.id, request: ask.modelData.request, allow: false })
                    }
                }
                Component {
                    id: permissionCard
                    PermissionCard {
                        pending: ask.modelData
                        folder: conv.session?.cwd ?? ""
                        keys: ask.keys
                        enterArmed: composer.touched
                        maxHeight: Math.max(120, (conv.height - header.height) * 0.6)
                        onAnswered: (allow, permissions, input, message) => {
                            const req = { op: "answer", id: conv.session.id, request: ask.modelData.request, allow: allow };
                            if (permissions) req.permissions = permissions;
                            if (input) req.input = input;
                            // said to the agent, and read back into the step as yours ("· you said no"), not as a failure
                            if (message) req.message = message;
                            else if (!allow) req.message = "The user denied this step. Nothing was changed.";
                            conv.answer(req);
                        }
                    }
                }
            }
        }
        PlanStrip { width: parent.width; items: conv.items; plan: conv.lean ? conv.plan : null; working: conv.busy; turnStart: conv.turnStart; sessionId: conv.session?.id ?? "" }
        AsideCard { width: parent.width; thread: conv.asideThread; onClosed: conv.asideThread = [] }
        Item {
            id: stepNote
            visible: composer.showStep
            width: parent.width
            height: visible ? 34 : 0
            // the words, then their action right after them
            Row {
                anchors { left: parent.left; leftMargin: 4; verticalCenter: parent.verticalCenter }
                spacing: 8
                S.TGlyph { anchors.verticalCenter: parent.verticalCenter; text: "key"; size: 16; ink: "sec" }
                S.TText {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(0, Math.min(implicitWidth, stepNote.width - 180))
                    elide: Text.ElideRight
                    text: composer.notSent ? `Not sent: ${composer.stepLine.charAt(0).toLowerCase()}${composer.stepLine.slice(1)}` : composer.stepLine
                    role: "row"
                    size: 13.5
                    ink: composer.notSent ? "main" : "sec"
                }
                S.TButton {
                    visible: text.length > 0
                    anchors.verticalCenter: parent.verticalCenter
                    variant: "subtle"
                    compact: true
                    readonly property bool keyring: composer.step === "locked" || composer.step === "noKeyring"
                    text: keyring ? "Check again" : composer.hasAccounts ? composer.accounts.stepWord(composer.step) : ""
                    onClicked: keyring ? composer.accounts.check(composer.acctId) : composer.openMenu("agent")
                }
            }
        }
        Rectangle {
            id: terminalNote
            property bool copied: false
            visible: conv.locked
            width: parent.width
            height: visible ? 62 : 0
            radius: S.DS.rCard
            color: S.DS.washTray
            S.TGlyph { x: 16; anchors.verticalCenter: parent.verticalCenter; text: "open_in_new"; size: 18; ink: "sec" }
            Column {
                anchors { left: parent.left; leftMargin: 46; right: termCopy.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
                spacing: 2
                S.TText { width: parent.width; elide: Text.ElideRight; text: "This session is open in another window"; role: "row"; size: 14; wght: 540; ink: "main" }
                S.TText { width: parent.width; elide: Text.ElideRight; text: "Follow along here. Close it there to reply here."; role: "meta"; size: 13; ink: "sec" }
            }
            S.TButton {
                id: termCopy
                visible: conv.resumeCommand.length > 0
                anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                variant: "subtle"
                compact: true
                text: terminalNote.copied ? "Copied" : "Copy command"
                onClicked: { Quickshell.clipboardText = conv.resumeCommand; terminalNote.copied = true; termCopied.restart(); }
            }
            Timer { id: termCopied; interval: 1500; onTriggered: terminalNote.copied = false }
        }
        // the card keeps the composer box's 16 px off the window's bottom edge (column spacing 8 + this 8);
        // flush on the edge, the window's rounded corner cut into its border
        Item { visible: terminalNote.visible; width: 1; height: 8 }
        Composer {
            id: composer
            visible: !conv.locked
            width: parent.width
            canAside: conv.session !== null && !(conv.session?.fresh ?? false) && !conv.locked && !!conv.caps?.aside
            onAsideAsked: q => conv.askAside(q)
            agent: conv.agent
            agents: conv.host.agents
            copyAvailable: (conv.host.features ?? []).includes("copy")
            layerAvailable: (conv.host.features ?? []).includes("layer")
            limits: conv.host.limits
            billedToKey: conv.billedToKey
            accounts: conv.acc
            host: conv.host
            features: conv.host.features
            account: conv.chosenAccount
            effort: conv.chosenEffort
            reportedEffort: conv.live?.effort ?? ""
            recent: conv.prefs.recent?.[conv.agent] ?? []
            keepFolder: (conv.session?.cwd ?? "").startsWith("/") ? conv.session.cwd : ""
            modesAllowed: conv.caps?.modes ?? null
            ground: conv.ground
            // the stop button: only while the agent's process is in a turn. A subagent still running in the
            // background after the turn ended kept it showing, and a stop sent to the idle process did nothing
            // (those stop from the agents panel)
            working: conv.turnOpen
            canSteer: !!conv.caps?.steer
            asking: conv.pending.length > 0
            askKind: !conv.pending.length ? "" : conv.pending[0].tool === "AskUserQuestion" || conv.pending[0].tool === "Choose" ? "question" : "permission"
            answerFn: conv.questionBox ? (t => conv.questionBox.answerTyped(t)) : null
            locked: conv.locked
            card: { asks.count; const a = asks.itemAt(0); return a?.keys ? a.item : null; }
            fresh: conv.session?.fresh ?? false
            folder: conv.session?.cwd ?? ""
            folders: conv.folders
            // the CLI reports ask-first as "default"
            mode: { const m = conv.live && (conv.live.mode ?? "").length ? conv.live.mode : conv.chosenMode; return m === "default" ? "manual" : m; }
            model: conv.chosenModel
            commands: conv.commands
            meter: conv.meter
            meterPct: conv.meterPct
            sendFn: (text, images, files) => conv.send(text, images, files)
            onStop: conv.stopTurn()
            onFolderPicked: path => conv.folderChosen(path)
            onBrowseFolderRequested: conv.browseFolderRequested()
            onBrowseFilesRequested: conv.browseFilesRequested()
            // Only a fresh session takes another agent (folders plan: agentChosen); its model and
            // level come from the folder's defaults for that agent (resolveRun).
            onAgentPicked: (agent, account, keep) => {
                if (!conv.session?.fresh) return;
                // another account of the same agent may not offer the model or level the last one had: the agent's own
                // default stands until one is picked (the other agent's are cleared just below)
                const nowOn = conv.chosenAccount || (conv.acc?.defaultAccount(agent)?.id ?? "");
                if (agent === conv.agent && (account || (conv.acc?.defaultAccount(agent)?.id ?? "")) !== nowOn) {
                    conv.chosenModel = "";
                    conv.chosenEffort = "";
                }
                conv.accountPicked = true;
                conv.chosenAccount = account;
                if (agent !== conv.agent) {
                    conv.chosenModel = "";
                    conv.chosenEffort = "";
                    conv.agentChosen(agent);
                }
                // kept as the folder's default only once it can start a session: Esc on its steps must not leave it
                if (keep && conv.acc.stepOf(agent, account) === "ready") conv.keep({ agent: agent, account: account });
            }
            onModePicked: (m, keep) => {
                conv.chosenMode = m;
                // the host keeps it for a process it has closed while idle, and starts it so next time
                if (conv.live) conv.host.request({ op: "mode", id: conv.session.id, mode: m });
                if (keep) conv.keep({ mode: m });
            }
            // "Default" is the agent's own model ("default"; a host without model lists takes nothing)
            onModelPicked: (m, effort, keep) => {
                const was = conv.chosenEffort || (conv.live?.effort ?? "");
                conv.chosenModel = m;
                conv.chosenEffort = effort;
                conv.noteRecent(conv.agent, m);
                if (conv.live) {
                    if (m.length || conv.host.features.includes("catalog"))
                        conv.host.request({ op: "model", id: conv.session.id, model: m.length ? m : "default" });
                    if (effort.length && effort !== was && conv.canEffort)
                        conv.host.request({ op: "effort", id: conv.session.id, effort: effort });
                }
                if (keep) conv.keep({ model: m, effort: effort });
            }
            onEffortPicked: (level, keep) => {
                conv.chosenEffort = level;
                if (conv.live && conv.canEffort && level.length) conv.host.request({ op: "effort", id: conv.session.id, effort: level });
                if (keep) conv.keep({ effort: level });
            }
            onPrefsRequested: conv.prefsRequested()
            onSettingsRequested: anchor => conv.settingsRequested(anchor)
        }
    }

    SetupNotice {
        id: setupNotice
        anchors.fill: parent
        visible: shown
        accounts: conv.acc
        need: conv.need
        checking: conv.needChecking
        hostNote: conv.hostNote
        onRecheck: conv.recheck()
    }
    // no session open and no host: the reason, where the conversation would be
    Column {
        anchors.centerIn: parent
        visible: conv.need.length === 0 && conv.session === null && conv.hostNote.length > 0
        spacing: 12
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 8
            Spinner { visible: conv.hostNote === "reconnecting"; implicitSize: 15; colShape: S.DS.accent; anchors.verticalCenter: parent.verticalCenter }
            S.TText {
                anchors.verticalCenter: parent.verticalCenter
                text: conv.hostNote === "reconnecting" ? "Reconnecting to Praxis…"
                    : conv.hostNote === "outdated" ? "Praxis was updated and needs a quick restart."
                    : "Praxis is paused, so your sessions can't load yet."
                role: "row"
                size: 14
                ink: "sec"
            }
        }
        S.TButton { visible: conv.hostNote !== "reconnecting"; anchors.horizontalCenter: parent.horizontalCenter; variant: "subtle"; text: "Restart"; onClicked: conv.restartHost() }
    }
    // a new session opens on its folder (FolderOpening); with no agent able to start, the line above the box says so
    // and the middle stays empty: an opening would ask for what cannot happen yet
    FolderOpening {
        visible: (conv.session?.fresh ?? false) && conv.need.length === 0 && !composer.needsStep
        x: (conv.width - conv.columnWidth) / 2
        width: conv.columnWidth
        anchors { verticalCenter: parent.verticalCenter; verticalCenterOffset: -48 }
        folder: conv.session?.cwd ?? ""
        name: composer.placeWord(conv.session?.cwd ?? "")
        onPicked: path => conv.take([path])
        onFolderEntered: path => conv.folderChosen(path)
    }
    Column {
        anchors.centerIn: parent
        visible: conv.need.length === 0 && !composer.needsStep && !(conv.session === null && conv.hostNote.length > 0)
            && (conv.session === null || (conv.loading && !slowRead.running && (conv.itemCount === 0 || conv.reading))
                || (conv.readFailed && conv.itemCount === 0))
        spacing: 10
        S.TText {
            anchors.horizontalCenter: parent.horizontalCenter
            text: conv.session === null ? "Pick a session on the left."
                : conv.readFailed ? "That conversation could not be read." : "Reading…"
            visible: text.length > 0
            role: "row"
            size: 14
            ink: "sec"
        }
        S.TButton { visible: conv.readFailed; anchors.horizontalCenter: parent.horizontalCenter; variant: "subtle"; text: "Try again"; onClicked: conv.load() }
    }
}
