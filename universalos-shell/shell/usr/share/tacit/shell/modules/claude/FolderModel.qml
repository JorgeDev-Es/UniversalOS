import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions
import "Titles.js" as Titles
import "Limit.js" as Limit

/**
 * The rail's rows and the folders behind them: Now (what is live, and what finished while you were elsewhere, until
 * it is opened), Pinned, then one heading per folder by its latest activity, each with its newest three.
 * Pinned folders and their names are Pinax's (files/state.json, written only through the shell's
 * `files` IPC); hidden folders, folds, "Show more", re-files and each folder's last agent are
 * Praxis's own (claude-folders.json); session pins and archive are claude-pins.txt and
 * claude-archived.txt as before.
 *
 * Inputs change rows on the next turn of the event loop, once for any number of changes. While
 * `frozen` the row order is kept: rows update in place, new rows go in after the row they follow,
 * and the full order comes back 260 ms after it thaws.
 *
 * fkey: an absolute path; "codex-chats" or "elsewhere"; "win:<path>" for a path not on this machine.
 */
Item {
    id: fm

    // ── inputs ──────────────────────────────────────────────────────────────
    property bool active: true
    property var history: []          // host history, as claude.qml filters it
    property var live: ({})           // host.live
    property var showLive: (id, cwd) => true   // a running session not in history: shown?
    property var terminals: ({})      // host.terminals
    property var leftovers: ({})      // host.leftovers
    property var hookStates: ({})     // id -> the hooks' state, for sessions in a terminal
    property var presence: ({ windows: [], agents: [] })
    property string query: ""
    property var found: []            // full-text hits, already filtered as history is
    property bool searching: false
    property string searchError: ""   // set when the transcript search failed: not the same as finding nothing
    property var filter: ({ needs: false, running: false, range: "", agents: [] })   // range: "" | today | week
    property bool frozen: false
    property string selectedId: ""
    property var host: null           // connected, request({op: "delete", id}, cb)
    property var shellIpc: ["qs", "-p", Directories.shellFile, "ipc", "call", "files"]
    property string stage: ""         // a demo stage (notch-stage): live sessions and windows outside it are left out

    // ── outputs ─────────────────────────────────────────────────────────────
    property var rows: []
    property var counts: ({ waiting: 0, working: 0 })
    property var marks: []            // [{id, state, title}], at most 4, waiting first
    property var targets: []          // [{fkey, path, name, pinned, local, hidden, live}]
    property bool shellUp: true       // false after a `files` call exits non-zero, true after one succeeds
    property bool saveFailed: false   // a write the shell did not confirm within 2 s was undone
    signal deleted(string id, string error)   // after the host answers a delete; error "" when it went

    readonly property string home: Quickshell.env("HOME")
    readonly property var agentNames: ({ claude: "Claude", codex: "Codex", antigravity: "Antigravity", pi: "Pi", opencode: "OpenCode" })
    // Files' fixed places, by path (Files.places; this app does not load the Files singleton). The first place with a
    // path names it, as in Files' list: a folder xdg-user-dirs turns off by pointing it at home leaves home "Home".
    readonly property var placeNames: {
        const m = {};
        const put = (p, n) => { if (m[p] === undefined) m[p] = n; };
        put(fm.home, "Home");
        put(FileUtils.trimFileProtocol(Directories.downloads), "Downloads");
        put(FileUtils.trimFileProtocol(Directories.documents), "Documents");
        put(FileUtils.trimFileProtocol(Directories.pictures), "Pictures");
        put(FileUtils.trimFileProtocol(Directories.music), "Music");
        put(FileUtils.trimFileProtocol(Directories.videos), "Videos");
        put(fm.home + "/Desktop", "Desktop");
        return m;
    }

    // ── session pins ────────────────────────────────────────────────────────
    FileView {
        id: pinFile
        path: `${Directories.state}/user/claude-pins.txt`
        printErrors: false
        onLoaded: fm.pins = (pinFile.text() || "").split("\n").filter(l => l.length)
    }
    property var pins: (pinFile.text() || "").split("\n").filter(l => l.length)
    function togglePin(id) {
        const list = fm.pins.includes(id) ? fm.pins.filter(p => p !== id) : [id].concat(fm.pins);
        pinFile.setText(list.join("\n") + (list.length ? "\n" : ""));
        fm.pins = list;
    }

    // ── archived: out of the list, a row at the bottom brings them back ─────
    FileView {
        id: archiveFile
        path: `${Directories.state}/user/claude-archived.txt`
        printErrors: false
        onLoaded: fm.archived = (archiveFile.text() || "").split("\n").filter(l => l.length)
    }
    property var archived: (archiveFile.text() || "").split("\n").filter(l => l.length)
    property bool showArchived: false
    property bool showSnoozed: false
    // when a snoozed session comes back, as a person says it: "Tomorrow 9:00", "Fri 9:00"
    function wakeWords(at) {
        const d = new Date(at), t = new Date(), day = 86400000;
        const days = Math.round((new Date(d.getFullYear(), d.getMonth(), d.getDate()) - new Date(t.getFullYear(), t.getMonth(), t.getDate())) / day);
        return `${days === 0 ? "Today" : days === 1 ? "Tomorrow" : Qt.formatDateTime(d, "ddd")} ${Qt.formatDateTime(d, "h:mm")}`;
    }
    // Now's order: needs you, working, stopped (failed, limited), done, marked unread
    function nowRank(state, ended) {
        if (state === "waiting") return 0;
        if (state === "working") return 1;
        const e = typeof ended === "string" ? ended : "done";
        return e === "unread" ? 4 : e === "done" ? 3 : 2;
    }
    property bool showHidden: false
    property bool showRemote: false   // "Not on this machine" open
    function toggleArchive(id) {
        const list = fm.archived.includes(id) ? fm.archived.filter(p => p !== id) : fm.archived.concat([id]);
        archiveFile.setText(list.join("\n") + (list.length ? "\n" : ""));
        fm.archived = list;
    }
    onPinsChanged: fm.dirty()
    onArchivedChanged: fm.dirty()

    // ── snoozed: out of the list until a time, then back in Now as unread ──
    FileView {
        id: snoozeFile
        path: `${Directories.state}/user/claude-snoozed.json`
        printErrors: false
        onLoaded: { try { const v = JSON.parse(snoozeFile.text() || "{}"); if (v && typeof v === "object") fm.snoozed = v; } catch (e) {} }
    }
    property var snoozed: { try { return JSON.parse(snoozeFile.text() || "{}"); } catch (e) { return {}; } }   // id -> until (ms)
    signal woke(string id)
    function snooze(id, until) {
        const m = Object.assign({}, fm.snoozed);
        if (until > 0) m[id] = until; else delete m[id];
        snoozeFile.setText(JSON.stringify(m));
        fm.snoozed = m;
    }
    onSnoozedChanged: { fm.dirty(); wake.plan(); }
    Timer {
        id: wake
        repeat: false
        function plan() {
            const next = Math.min(...Object.values(fm.snoozed), Infinity);
            wake.stop();
            if (next === Infinity) return;
            // a timer longer than a day waits a day and plans again
            wake.interval = Math.max(1000, Math.min(next - Date.now(), 86400000));
            wake.start();
        }
        onTriggered: {
            const now = Date.now(), m = Object.assign({}, fm.snoozed), up = [];
            for (const id in m) if (m[id] <= now) { up.push(id); delete m[id]; }
            if (up.length) { snoozeFile.setText(JSON.stringify(m)); fm.snoozed = m; for (const id of up) fm.woke(id); }
            else wake.plan();
        }
    }

    // ── Praxis's own folder state ───────────────────────────────────────────
    property var hidden: []           // [fkey]
    property var folded: ({})         // fkey -> bool; absent: the folder's default
    property var more: ({})           // fkey -> true: every session, not the newest four
    property bool older: false        // "Older folders" open
    property var filed: ({})          // session id -> fkey (Move)
    property var agent: ({})          // fkey -> the agent last started there
    FileView {
        id: prefsFile
        path: `${Directories.state}/user/claude-folders.json`
        printErrors: false
        onLoaded: { fm.loadPrefs(); fm.dirty(); }
    }
    function loadPrefs() {
        let p;
        try { p = JSON.parse(prefsFile.text() || "{}"); } catch (e) { return; }
        fm.hidden = Array.isArray(p.hidden) ? p.hidden : [];
        fm.folded = p.folded3 && typeof p.folded3 === "object" ? p.folded3 : ({});
        fm.more = p.more3 && typeof p.more3 === "object" ? p.more3 : ({});
        fm.older = p.older === true;
        fm.filed = p.filed && typeof p.filed === "object" ? p.filed : ({});
        fm.agent = p.agent && typeof p.agent === "object" ? p.agent : ({});
    }
    Timer {
        id: saveLater
        interval: 300
        onTriggered: {
            // the newest-three list keeps its own folds; the earlier ones stay in the file as they were
            let p = {};
            try { p = JSON.parse(prefsFile.text() || "{}"); } catch (e) {}
            prefsFile.setText(JSON.stringify(Object.assign(p, { version: 1, hidden: fm.hidden, folded3: fm.folded, more3: fm.more,
                                                                older: fm.older, filed: fm.filed, agent: fm.agent })));
        }
    }
    function changed() {
        saveLater.restart();
        fm.dirty();
    }

    function toggleFold(fkey) {
        const f = Object.assign({}, fm.folded);
        f[fkey] = !(fm.shut[fkey] ?? false);
        fm.folded = f;
        fm.changed();
    }
    function showMore(fkey) {
        const m = Object.assign({}, fm.more);
        if (m[fkey]) delete m[fkey]; else m[fkey] = true;
        fm.more = m;
        fm.changed();
    }
    function toggle(which) {
        if (which === "older") { fm.older = !fm.older; fm.changed(); }
        else if (which === "hidden") { fm.showHidden = !fm.showHidden; fm.dirty(); }
        else if (which === "archived") { fm.showArchived = !fm.showArchived; fm.dirty(); }
        else if (which === "snoozed") { fm.showSnoozed = !fm.showSnoozed; fm.dirty(); }
        else if (which === "remote") { fm.showRemote = !fm.showRemote; fm.dirty(); }
    }
    function hide(fkey) {
        if (fm.hidden.includes(fkey)) return;
        fm.hidden = fm.hidden.concat([fkey]);
        fm.changed();
    }
    function unhide(fkey) {
        if (!fm.hidden.includes(fkey)) return;
        fm.hidden = fm.hidden.filter(k => k !== fkey);
        fm.changed();
    }
    // Move re-files in Praxis only: the session keeps running in its own cwd.
    function refile(id, fkey) {
        const s = fm.byId[id];
        const f = Object.assign({}, fm.filed);
        if (s && fkey === fm.placeOf(s)) delete f[id]; else f[id] = fkey;
        fm.filed = f;
        fm.changed();
    }
    function unrefile(id) {
        if (!(id in fm.filed)) return;
        const f = Object.assign({}, fm.filed);
        delete f[id];
        fm.filed = f;
        fm.changed();
    }
    function agentFor(fkey) { return fm.agent[fkey] ?? "claude"; }
    function rememberAgent(fkey, tool) {
        if (!fkey || fm.agent[fkey] === tool) return;
        const a = Object.assign({}, fm.agent);
        a[fkey] = tool;
        fm.agent = a;
        saveLater.restart();
    }

    // ── the shared folder list (Pinax's pins and names) ─────────────────────
    // Files rewrites state.json on every folder visit, so a load that leaves pins and names as
    // they were assigns nothing. Writes go through the shell and show at once; one the file has
    // not confirmed within 2 s is undone.
    property var filePins: []
    property var fileNames: ({})
    property string filePinsJson: "[]"
    property string fileNamesJson: "{}"
    property var wantPins: null       // the pins a write asked for, until the file has them
    property real wantPinsAt: 0
    property var wantNames: ({})      // path -> {name, at}
    property var folderPins: []       // as shown: the file's, with unconfirmed writes on top
    property var folderNames: ({})
    property bool sharedSeen: false
    FileView {
        id: shared
        path: `${Directories.state}/user/files/state.json`
        watchChanges: true
        printErrors: false
        onFileChanged: shared.reload()
        onLoaded: fm.takeShared(shared.text())
    }
    function takeShared(text) {
        let p;
        try { p = JSON.parse(text); } catch (e) { return; }
        // the shell wrote it, so it is running (the first read is only the file)
        if (fm.sharedSeen) fm.shellUp = true;
        fm.sharedSeen = true;
        const pins = Array.isArray(p.pins) ? p.pins : [];
        const names = p.names && typeof p.names === "object" ? p.names : ({});
        const pj = JSON.stringify(pins), nj = JSON.stringify(names);
        if (pj !== fm.filePinsJson) { fm.filePinsJson = pj; fm.filePins = pins; }
        if (nj !== fm.fileNamesJson) { fm.fileNamesJson = nj; fm.fileNames = names; }
        if (fm.wantPins && JSON.stringify(fm.wantPins) === pj) { fm.wantPins = null; fm.saveFailed = false; }
        let w = null;
        for (const path in fm.wantNames)
            if ((names[path] ?? "") === fm.wantNames[path].name) {
                w = w ?? Object.assign({}, fm.wantNames);
                delete w[path];
            }
        if (w) { fm.wantNames = w; fm.saveFailed = false; }
        fm.settle();
    }
    // folderPins / folderNames from the file and the writes still waiting
    function settle() {
        const pins = fm.wantPins ?? fm.filePins;
        const names = Object.assign({}, fm.fileNames);
        for (const path in fm.wantNames) {
            if (fm.wantNames[path].name.length) names[path] = fm.wantNames[path].name;
            else delete names[path];
        }
        if (JSON.stringify(pins) !== JSON.stringify(fm.folderPins)) { fm.folderPins = pins; fm.places = ({}); fm.dirty(); }
        if (JSON.stringify(names) !== JSON.stringify(fm.folderNames)) { fm.folderNames = names; fm.dirty(); }
    }
    Timer {
        id: confirmWatch
        interval: 250
        repeat: true
        running: fm.active && (fm.wantPins !== null || Object.keys(fm.wantNames).length > 0)
        onTriggered: {
            const now = Date.now();
            let undone = false;
            if (fm.wantPins && now - fm.wantPinsAt >= 2000) { fm.wantPins = null; undone = true; }
            let w = null;
            for (const path in fm.wantNames)
                if (now - fm.wantNames[path].at >= 2000) {
                    w = w ?? Object.assign({}, fm.wantNames);
                    delete w[path];
                }
            if (w) { fm.wantNames = w; undone = true; }
            if (undone) { fm.saveFailed = true; fm.settle(); }
        }
    }
    function trimPath(path) {
        const p = FileUtils.trimFileProtocol(path ?? "");
        return p.length > 1 ? p.replace(/\/+$/, "") : p;
    }
    function wantPinList(list) {
        fm.wantPins = list;
        fm.wantPinsAt = Date.now();
        fm.settle();
    }
    function pin(path) {
        const p = fm.trimPath(path);
        if (!p.startsWith("/") || fm.folderPins.includes(p)) return;
        fm.wantPinList(fm.folderPins.concat([p]));
        fm.call(["pin", p]);
    }
    function unpin(path) {
        const p = fm.trimPath(path);
        if (!fm.folderPins.includes(p)) return;
        fm.wantPinList(fm.folderPins.filter(x => x !== p));
        fm.call(["unpin", p]);
    }
    // to position `index` among the pins (clamped), as Files.move does
    function move(path, index) {
        const p = fm.trimPath(path);
        if (!fm.folderPins.includes(p)) return;
        const rest = fm.folderPins.filter(x => x !== p);
        rest.splice(Math.max(0, Math.min(index, rest.length)), 0, p);
        if (JSON.stringify(rest) === JSON.stringify(fm.folderPins)) return;
        fm.wantPinList(rest);
        fm.call(["move", p, String(index)]);
    }
    // an empty name returns the folder to its own name; the folder never moves on disk
    function rename(path, name) {
        const p = fm.trimPath(path);
        const n = (name ?? "").trim();
        if (!p.startsWith("/") || (fm.folderNames[p] ?? "") === n) return;
        const w = Object.assign({}, fm.wantNames);
        w[p] = { name: n, at: Date.now() };
        fm.wantNames = w;
        fm.settle();
        fm.call(["rename", p, n]);
    }
    // one call at a time, in order
    property var queue: []
    function call(args) {
        fm.queue = fm.queue.concat([fm.shellIpc.concat(args)]);
        fm.pump();
    }
    function pump() {
        if (ipc.running || !fm.queue.length) return;
        ipc.command = fm.queue[0];
        fm.queue = fm.queue.slice(1);
        ipc.running = true;
    }
    Process {
        id: ipc
        onExited: (code, status) => {
            fm.shellUp = code === 0;
            Qt.callLater(fm.pump);
        }
    }

    // ── deletes: an undo row for a minute ───────────────────────────────────
    property var deleting: ({})       // id -> {at, title, tool}; at 0: due, waiting for agent-host
    property var gone: ({})           // id -> true: sent or deleted, out of the rows until history drops it
    property var sent: ({})           // id -> when the delete went to agent-host, until it answers
    // "archived": a Codex or opencode session nobody is running went to Archived at once (the undo minute held it
    // out of Archived, so Archive looked empty until the minute, or a restart, had passed); "undo": the undo row
    function scheduleDelete(id) {
        const s = fm.byId[id];
        if (!s || fm.deleting[id]) return "";
        const tool = s.tool || "claude";
        if ((tool === "codex" || tool === "opencode") && !fm.archived.includes(id) && fm.stateOf(id) === "past") {
            fm.toggleArchive(id);
            return "archived";
        }
        const d = Object.assign({}, fm.deleting);
        d[id] = { at: Date.now(), title: fm.titleOf(s), tool: tool };
        fm.deleting = d;
        fm.dirty();
        return "undo";
    }
    function undoDelete(id) {
        if (!fm.deleting[id]) return;
        const d = Object.assign({}, fm.deleting);
        delete d[id];
        fm.deleting = d;
        fm.dirty();
    }
    function flushDeletes() {
        const d = {};
        for (const id in fm.deleting)
            if (!fm.sendDelete(id, fm.deleting[id].tool)) d[id] = Object.assign({}, fm.deleting[id], { at: 0 });
        fm.deleting = d;
        fm.dirty();
    }
    // Codex and opencode sessions are archived instead: hidden here, kept by the agent (owner, 2026-10-03).
    // One that is in Archived already is deleted from there for good as far as Praxis goes: the host puts it in the
    // agent's own archive, which the agent can undo, and it leaves the list. That deleted nothing before: the
    // session was archived again, so it stayed in Archived and "deleted" was a lie.
    // false while agent-host is not connected: a request then would get no answer, so the undo row
    // stays and a later tick sends it.
    // stop: a turn agent-host's previous process is finishing is ended first (its delete's `stop`), as Stop ends it
    function sendDelete(id, tool, stop) {
        if ((tool === "codex" || tool === "opencode") && !fm.archived.includes(id)) {
            fm.toggleArchive(id);
            return true;
        }
        if (!fm.host) { fm.deleted(id, "Praxis isn't answering right now"); return true; }
        if (!fm.host.connected) return false;
        fm.setGone(id, true);
        const s = Object.assign({}, fm.sent);
        s[id] = Date.now();
        fm.sent = s;
        fm.host.request(Object.assign({ op: "delete", id: id }, stop ? { stop: true } : {}), m => {
            const waited = id in fm.sent;
            if (waited) { const s2 = Object.assign({}, fm.sent); delete s2[id]; fm.sent = s2; }
            if (m.ev === "deleted") {
                fm.setGone(id, true);
                if (fm.archived.includes(id)) fm.toggleArchive(id);
                fm.deleted(id, "");
                return;
            }
            if (!waited) return;   // timed out: the row is back and the error was given
            fm.setGone(id, false);
            fm.deleted(id, m.message ?? "Not deleted");
        });
        return true;
    }
    function setGone(id, on) {
        if (!!fm.gone[id] === on) return;
        const g = Object.assign({}, fm.gone);
        if (on) g[id] = true; else delete g[id];
        fm.gone = g;
        fm.dirty();
    }
    Timer {
        interval: 1000
        repeat: true
        running: fm.active && (Object.keys(fm.deleting).length > 0 || Object.keys(fm.sent).length > 0)
        onTriggered: {
            const now = Date.now();
            // no answer within 25 s: the row comes back. The host waits up to 20 s for the session's process to
            // end before it trashes the files, so a shorter wait gave the row back while the delete went on.
            const late = Object.keys(fm.sent).filter(id => now - fm.sent[id] >= 25000);
            if (late.length) {
                const s = Object.assign({}, fm.sent);
                for (const id of late) delete s[id];
                fm.sent = s;
                for (const id of late) { fm.setGone(id, false); fm.deleted(id, "Praxis didn't answer"); }
            }
            const due = Object.keys(fm.deleting).filter(id => now - fm.deleting[id].at >= 60000);
            if (!due.length) return;
            const d = Object.assign({}, fm.deleting);
            for (const id of due) if (fm.sendDelete(id, d[id].tool)) delete d[id];
            if (Object.keys(d).length === Object.keys(fm.deleting).length) return;
            fm.deleting = d;
            fm.dirty();
        }
    }

    // ── arrivals: the row is flagged for 1.5 s ──────────────────────────────
    property var arrivals: ({})       // id -> until (ms)
    property var wrote: ({})          // id -> when you last sent from here (ms): live sessions keep that order
    // a fork's id -> { from, title }: Claude Code writes a fork at its first message, so until then it has neither
    property var forks: ({})
    property var unseen: ({})         // id -> true: finished while you were elsewhere, not opened since
    function arrived(id) {
        const a = Object.assign({}, fm.arrivals);
        a[id] = Date.now() + 1500;
        fm.arrivals = a;
        arrivalEnd.restart();
        fm.dirty();
    }
    Timer {
        id: arrivalEnd
        interval: 1500
        onTriggered: {
            const now = Date.now(), a = {};
            let left = 0;
            for (const id in fm.arrivals)
                if (fm.arrivals[id] > now) { a[id] = fm.arrivals[id]; left = Math.max(left, fm.arrivals[id] - now); }
            fm.arrivals = a;
            if (left > 0) { arrivalEnd.interval = left; arrivalEnd.restart(); } else arrivalEnd.interval = 1500;
            fm.dirty();
        }
    }

    // ── states ──────────────────────────────────────────────────────────────
    // working / waiting / open (a live process or terminal) / past. Codex, pi and opencode in a
    // terminal (presence agents) are "open" only; an agent the host also runs is counted once.
    property var stateCache: null
    function states() {
        if (fm.stateCache) return fm.stateCache;
        const st = {};
        for (const id in fm.live) {
            const l = fm.live[id];
            // the host says "thinking" while the model writes and "stopping" on its way out: both are the session at
            // work (only "working" was drawn, so a session writing its answer looked idle in the list)
            if (l && (l.alive || l.state !== "idle")) st[id] = l.state === "idle" ? "open" : l.state === "waiting" ? "waiting" : "working";
        }
        for (const id in fm.terminals)
            if (!st[id]) st[id] = fm.hookStates[id] === "waiting" ? "waiting" : (fm.terminals[id].status === "busy" ? "working" : "open");
        for (const id in fm.leftovers)
            if (!st[id]) st[id] = fm.leftovers[id].status === "busy" ? "working" : "open";
        const special = fm.specialWindows();
        for (const a of fm.presence?.agents ?? [])
            if (a.session && !st[a.session] && !special[a.window]) st[a.session] = "open";
        fm.stateCache = st;
        return st;
    }
    function stateOf(id) { return fm.states()[id] ?? "past"; }
    function specialWindows() {
        const m = {};
        for (const w of fm.presence?.windows ?? []) if (w.special) m[w.address] = true;
        return m;
    }

    // ── folders ─────────────────────────────────────────────────────────────
    function titleOf(s) { return Titles.of(s); }
    // Which folder a cwd is in, before re-files. Worktrees join their repo; Codex sessions from
    // Windows map C:\dev\X to the matching local workspace folder, and its one-off desktop chats
    // (Documents\Codex\<date>\<slug>) are one folder rather than forty. Then the deepest of: the
    // pinned folders holding it (Home only itself) and its repo root (not Home), so a pinned parent
    // gathers loose folders but not the repos inside it. Else the folder itself. A row without a
    // root (a live session the history has not listed yet, protocol 4) takes the deepest known one.
    property var places: ({})         // cache: cwd \n root \n local -> fkey; cleared when pins or roots change
    property var rootsAt: ({})        // cache: path -> deepest known root; cleared when roots change
    function place(cwd, root, local) {
        const k = `${cwd ?? ""}\n${root ?? ""}\n${local}`;
        let f = fm.places[k];
        if (f === undefined) { f = fm.placeNow(cwd ?? "", root ?? "", local); fm.places[k] = f; }
        return f;
    }
    function cut(path) {
        let p = path;
        const wt = p.replace(/\\/g, "/").indexOf("/.claude/worktrees/");
        if (wt >= 0) p = p.substring(0, wt);
        return p.length > 1 ? p.replace(/[\/\\]+$/, "") : p;
    }
    function placeNow(cwd, root, local) {
        if (!cwd) return "elsewhere";
        const raw = fm.cut(cwd);
        let base = raw.replace(/\\/g, "/");
        if (/^C:\/Users\/[^/]+\/Documents\/Codex(\/|$)/i.test(base)) return "codex-chats";
        // a worktree's repo is the folder above .claude/worktrees, whether the worktree is still there or not
        const wt = /[\/\\]\.claude[\/\\]worktrees[\/\\]/.test(cwd);
        let here = local !== false || (wt && base.startsWith("/"));
        // a removed Windows-era worktree joins its repo when this machine has it (C:\X is ~/X, as the host maps it)
        if (!here && wt && /^C:\//i.test(base) && fm.knownDirs[fm.home + "/" + base.substring(3)]) {
            base = fm.home + "/" + base.substring(3);
            here = true;
        }
        if (here && /^C:\/dev\//i.test(base)) base = fm.home + "/dev/" + base.substring(7);
        if (!here || !base.startsWith("/")) return "win:" + raw;
        let best = "";
        for (const p of fm.folderPins)
            if ((base === p || (p !== fm.home && base.startsWith(p === "/" ? "/" : p + "/"))) && p.length > best.length) best = p;
        const r = wt ? base : root ? fm.cut(root) : "";
        if (r && r !== fm.home && r.length > best.length && (base === r || base.startsWith(r + "/"))) best = r;
        return best || base;
    }
    // repo roots seen in history: a window's folder uses the deepest one holding it
    property var roots: []
    property var knownDirs: ({})      // the roots and the folders local sessions run in, Home included
    property string knownSig: ""
    function rootFor(path) {
        let root = fm.rootsAt[path];
        if (root !== undefined) return root;
        const p = (path ?? "").replace(/\\/g, "/");
        root = "";
        for (const r of fm.roots) if (r.length > root.length && (p === r || p.startsWith(r + "/"))) root = r;
        fm.rootsAt[path] = root;
        return root;
    }
    function folderForPath(path) {
        const p = fm.trimPath(path);
        return fm.place(p, fm.rootFor(p), undefined);
    }
    // before re-files
    // a session on a copy sits with the folder it is a copy of
    // a test run or review thread (agent-host marks them `scratch`) sits in the one Scratch folder
    function placeOf(s) {
        if (s.scratch === true && !s.copyOf) return "scratch";
        const c = s.copyOf || s.cwd;
        return fm.place(c, s.copyOf ? fm.rootFor(c) : (s.root ?? fm.rootFor(c ?? "")), s.copyOf ? true : s.local);
    }
    // a session moved to /tmp before Scratch was there is in Scratch (a home under /var/tmp is not)
    function filedOf(id) {
        const k = fm.filed[id];
        return k !== undefined && /^\/(var\/)?tmp(\/|$)/.test(k) && k !== fm.home && !k.startsWith(fm.home + "/") ? "scratch" : k;
    }
    function folderOf(s) {
        const x = typeof s === "string" ? fm.byId[s] : s;
        if (!x) return "elsewhere";
        return fm.filedOf(x.id) ?? fm.placeOf(x);
    }
    function pathOf(fkey) { const s = String(fkey ?? ""); return s.startsWith("/") ? s : s.startsWith("win:") ? s.substring(4) : ""; }
    // Files' names, then the fixed place, then the folder's own name
    function nameOf(fkey) {
        if (fkey === "codex-chats") return "Codex chats";
        if (fkey === "elsewhere") return "Elsewhere";
        if (fkey === "scratch") return "Scratch";
        const p = fm.pathOf(fkey);
        if (String(fkey ?? "").startsWith("/")) {
            const n = fm.folderNames[p] ?? fm.placeNames[p];
            if (n) return n;
        }
        return p === "/" ? "/" : p.split(/[\/\\]/).filter(x => x.length).pop() ?? p;
    }
    // One kind of word at a row's edge: in a folder the agent, and only for codex, pi and opencode; in
    // Pinned, Recent and search the folder (two kinds side by side read as noise at the edge)
    function contextWord(row, inGroup) {
        if (inGroup) return row.tool && row.tool !== "claude" ? (fm.agentNames[row.tool] ?? row.tool) : "";
        return fm.shortName(fm.nameOf(row.fkey));
    }
    // a long folder name at a row's edge keeps its first whole words ("martida-guest-welcome": "martida…"), so the
    // word is never cut mid-way beside a cut title
    function shortName(n) {
        if (n.length <= 11) return n;
        let out = "";
        for (const part of n.split(/([-_ .])/)) {
            if ((out + part).length > 10) break;
            out += part;
        }
        return (out.replace(/[-_ .]+$/, "") || n.substring(0, 10)) + "…";
    }

    // ── building ────────────────────────────────────────────────────────────
    property var byId: ({})           // the last build's sessions, live ones without history included
    property var freshSeen: ({})      // live sessions without history: id -> {j, s}
    property var shut: ({})           // the last build's folded state per fkey
    property var built: []            // the last build's rows, as if not frozen
    property string builtMode: ""
    function dirty() { Qt.callLater(fm.rebuild); }

    onHistoryChanged: {
        const seen = {}, r = [], dirs = {};
        for (const s of fm.history) {
            const x = s.root ? fm.cut(s.root) : "";
            if (x) dirs[x] = true;
            if (x && !seen[x] && x !== fm.home) { seen[x] = true; r.push(x); }
            if (s.local !== false && (s.copyOf || s.cwd || "").startsWith("/")) dirs[fm.cut(s.copyOf || s.cwd)] = true;
        }
        const sig = Object.keys(dirs).sort().join("\n");
        if (JSON.stringify(r) !== JSON.stringify(fm.roots) || sig !== fm.knownSig) {
            fm.roots = r;
            fm.knownDirs = dirs;
            fm.knownSig = sig;
            fm.places = ({});
            fm.rootsAt = ({});
        }
        const g = {};
        let pruned = false;
        for (const id in fm.gone) { if (fm.history.some(s => s.id === id)) g[id] = true; else pruned = true; }
        if (pruned) fm.gone = g;
        fm.dirty();
    }
    onLiveChanged: { fm.stateCache = null; fm.dirty(); }
    onTerminalsChanged: { fm.stateCache = null; fm.dirty(); }
    onLeftoversChanged: { fm.stateCache = null; fm.dirty(); }
    onHookStatesChanged: { fm.stateCache = null; fm.dirty(); }
    onPresenceChanged: { fm.stateCache = null; fm.dirty(); }
    onQueryChanged: fm.dirty()
    onFoundChanged: fm.dirty()
    onSearchingChanged: fm.dirty()
    onSearchErrorChanged: fm.dirty()
    onFilterChanged: fm.dirty()
    onSelectedIdChanged: fm.dirty()
    onUnseenChanged: fm.dirty()
    onStageChanged: fm.dirty()
    onFrozenChanged: {
        if (fm.frozen) thaw.stop();
        else thaw.restart();
    }
    Timer {
        id: thaw
        interval: 260
        onTriggered: if (!fm.frozen && !fm.sameRows(fm.rows, fm.built)) fm.rows = fm.built
    }
    Component.onCompleted: {
        wake.plan();
        fm.loadPrefs();
        if (!fm.sharedSeen && shared.text()) fm.takeShared(shared.text());
        fm.rebuild();
    }

    function rebuild() {
        const b = fm.build();
        fm.built = b.rows;
        // the order stays through the 260 ms after a thaw as well
        const merge = (fm.frozen || thaw.running) && b.mode === fm.builtMode;
        fm.builtMode = b.mode;
        const next = merge ? fm.mergeFrozen(fm.rows, b.rows) : b.rows;
        if (!fm.sameRows(fm.rows, next)) fm.rows = next;
        if (JSON.stringify(b.counts) !== JSON.stringify(fm.counts)) fm.counts = b.counts;
        if (JSON.stringify(b.marks) !== JSON.stringify(fm.marks)) fm.marks = b.marks;
        if (JSON.stringify(b.targets) !== JSON.stringify(fm.targets)) fm.targets = b.targets;
    }

    function sameRows(a, b) {
        if (a === b) return true;
        if (!a || !b || a.length !== b.length) return false;
        for (let i = 0; i < a.length; i++) {
            const x = a[i], y = b[i];
            if (x === y) continue;
            if (x.key !== y.key) return false;
            for (const k in y) {
                if (x[k] === y[k]) continue;
                if (k === "live" && JSON.stringify(x[k]) === JSON.stringify(y[k])) continue;
                return false;
            }
        }
        return true;
    }
    // Frozen: the shown order stays, in two levels. Sections (a label, a folder, or Older / Hidden / Archived) keep
    // their shown order, a new one going in after the section it follows in the build; inside a section its rows keep
    // their shown order, a new row going in after the row it follows. A row that changed section goes with its new
    // one: kept by key alone, a session pushed out of Recent stayed there without its folder's name, its folder stood
    // empty, and folders that came back while frozen landed under "Older folders" (council r15, r16).
    function sectionsOf(rows) {
        const out = [];
        let cur = { head: null, rows: [] };
        for (const r of rows) {
            if (r.type === "label" || r.type === "folder" || r.key === "m:older" || r.key === "m:remote" || r.key === "m:hidden" || r.key === "m:archived" || r.key === "m:snoozed") {
                if (cur.head || cur.rows.length) out.push(cur);
                cur = { head: r, rows: [] };
            } else cur.rows.push(r);
        }
        if (cur.head || cur.rows.length) out.push(cur);
        return out;
    }
    function mergeFrozen(prev, next) {
        const was = fm.sectionsOf(prev), now = fm.sectionsOf(next);
        const keyOf = sec => sec.head ? sec.head.key : "";
        const shownAt = {}, rowAt = {};
        was.forEach((sec, i) => { shownAt[keyOf(sec)] = i; sec.rows.forEach((r, j) => rowAt[keyOf(sec) + "|" + r.key] = j); });
        // the sections: kept ones in their shown order, new ones after the one they follow in the build
        const order = now.filter(sec => shownAt[keyOf(sec)] !== undefined).sort((a, b) => shownAt[keyOf(a)] - shownAt[keyOf(b)]);
        now.forEach((sec, i) => {
            if (order.includes(sec)) return;
            const at = i > 0 ? order.indexOf(now[i - 1]) : -1;
            order.splice(at + 1, 0, sec);
        });
        const out = [];
        for (const sec of order) {
            const k = keyOf(sec);
            const seg = sec.rows.filter(r => rowAt[k + "|" + r.key] !== undefined).sort((a, b) => rowAt[k + "|" + a.key] - rowAt[k + "|" + b.key]);
            sec.rows.forEach((r, j) => {
                if (seg.includes(r)) return;
                const at = j > 0 ? seg.indexOf(sec.rows[j - 1]) : -1;
                seg.splice(at + 1, 0, r);
            });
            if (sec.head) out.push(sec.head);
            for (const r of seg) out.push(r);
        }
        return out;
    }

    function onStage(cwd) { return !fm.stage.length || cwd === fm.stage || cwd.startsWith(fm.stage + "/"); }
    function blankLive() { return { waiting: 0, working: 0, open: 0, terminals: 0, graphis: 0, files: 0 }; }
    function lit(l) { return !!l && (l.waiting + l.working + l.open + l.terminals + l.graphis + l.files) > 0; }
    function since(range) {
        const d = new Date();
        d.setHours(0, 0, 0, 0);
        if (range === "week") d.setDate(d.getDate() - (d.getDay() + 6) % 7);
        return d.getTime();
    }
    function emptyText(f) {
        const st = f.needs && f.running ? "waiting or running" : f.needs ? "waiting for you" : f.running ? "running" : "";
        const when = f.range === "today" ? "today" : f.range === "week" ? "this week" : "";
        const who = (f.agents ?? []).map(a => fm.agentNames[a] ?? a).join(" or ");
        if (!who && !when && st) return `Nothing ${st}.`;
        return `No ${who ? who + " " : ""}sessions${st ? " " + st : ""}${when ? " " + when : ""}.`;
    }

    function build() {
        const now = Date.now();
        const st = fm.states();
        const f = fm.filter ?? {};
        const agents = f.agents ?? [];
        const filtering = !!(f.needs || f.running || f.range || agents.length);
        const q = fm.query.trim().toLowerCase();
        const from = f.range ? fm.since(f.range) : 0;
        const keep = (s, state) => (!(f.needs || f.running) || (f.needs && state === "waiting") || (f.running && state === "working"))
                                   && (!from || (s.updated || s.started || 0) >= from)
                                   && (!agents.length || agents.includes(s.tool || "claude"));

        // sessions the host just started have no transcript title yet (a fork keeps the one it was made from)
        const byId = {};
        for (const s of fm.history) byId[s.id] = s;
        // an unchanged one keeps its object, so its row is not replaced
        const fresh = [], freshSeen = {};
        for (const id in fm.live) {
            const l = fm.live[id];
            if (byId[id] || !st[id] || st[id] === "past") continue;
            if ((l.parent ?? "").length) continue;
            const c = l.cwd || "";
            if (!fm.onStage(c) || !fm.showLive(id, c)) continue;
            const o = { id: id, tool: l.tool || "claude", cwd: c, title: l.prompt || fm.forks[id]?.title || "New session", prompt: l.prompt ?? "",
                        lastPrompt: "", started: l.started, updated: l.last };
            const j = JSON.stringify(o), was = fm.freshSeen[id];
            freshSeen[id] = was && was.j === j ? was : { j: j, s: o };
            fresh.push(freshSeen[id].s);
        }
        fm.freshSeen = freshSeen;
        // by when you last wrote (else started): sorting by every event moved rows under the pointer
        const wroteAt = s => Math.max(s.started || 0, fm.wrote[s.id] || 0);
        fresh.sort((a, b) => wroteAt(b) - wroteAt(a));
        for (const s of fresh) byId[s.id] = s;
        fm.byId = byId;
        const all = fresh.length ? fresh.concat(fm.history) : fm.history;
        const fk = {};
        for (const s of all) fk[s.id] = fm.filedOf(s.id) ?? fm.placeOf(s);

        // live per folder: sessions by state, and the windows open there
        const live = {};
        const liveOf = k => live[k] ?? (live[k] = fm.blankLive());
        let waiting = 0, working = 0;
        const needy = [];
        for (const id in st) {
            const state = st[id];
            const s = byId[id];
            const cwd = s ? s.cwd || "" : fm.live[id]?.cwd || fm.terminals[id]?.cwd || (fm.presence?.agents ?? []).find(a => a.session === id)?.cwd || "";
            if (!fm.onStage(cwd) || (!s && !fm.showLive(id, cwd))) continue;
            const k = s ? fk[id] : fm.folderForPath(cwd);
            if (state === "waiting") { liveOf(k).waiting++; waiting++; }
            else if (state === "working") { liveOf(k).working++; working++; }
            else if (state === "open") liveOf(k).open++;
            if (state === "waiting" || state === "working")
                needy.push({ id: id, state: state, title: s ? fm.titleOf(s) : (Titles.clean(fm.live[id]?.prompt) || fm.terminals[id]?.name || "Session"),
                             at: s ? (s.updated || s.started || 0) : (fm.live[id]?.last || 0) });
        }
        for (const w of fm.presence?.windows ?? []) {
            if (w.special || !w.cwd || !fm.onStage(w.cwd)) continue;
            const l = liveOf(fm.folderForPath(w.cwd));
            if (w.kind === "terminal") l.terminals++;
            else if (w.kind === "graphis") l.graphis++;
            else if (w.kind === "files") l.files++;
        }
        needy.sort((a, b) => (a.state === b.state ? b.at - a.at : a.state === "waiting" ? -1 : 1));
        const marks = needy.map(n => ({ id: n.id, state: n.state, title: n.title }));
        // folded, what ended while you were elsewhere shows too, after the live ones: it is in Now as well
        for (const id in fm.unseen) {
            if (marks.some(m => m.id === id) || !byId[id] || fm.archived.includes(id)) continue;
            marks.push({ id: id, state: "ended", ended: typeof fm.unseen[id] === "string" ? fm.unseen[id] : "done", title: fm.titleOf(byId[id]) });
        }
        marks.sort((a, b) => fm.nowRank(a.state, a.ended) - fm.nowRank(b.state, b.ended));

        // folders: every one a session is in, and the pinned ones
        const archivedSet = {}, pinSet = {}, hiddenSet = {}, snoozedSet = {};
        for (const id of fm.archived) archivedSet[id] = true;
        for (const id in fm.snoozed) if (fm.snoozed[id] > now) snoozedSet[id] = true;
        for (const id of fm.pins) pinSet[id] = true;
        for (const k of fm.hidden) hiddenSet[k] = true;
        const pinnedFolder = {};
        for (const p of fm.folderPins) pinnedFolder[p] = true;
        const here = byId[fm.selectedId] ? fk[fm.selectedId] : "";

        const names = {};             // filled once the folders are known, below
        const wheres = {};            // two folders of one name: where each lives
        const nameFor = k => names[k] ?? (names[k] = fm.nameOf(k));
        const folderRow = (k, collapsed, count) => {
            const path = fm.pathOf(k), local = k.startsWith("/");
            return { type: "folder", key: "f:" + k, fkey: k, path: path, name: wheres[k] ? fm.nameOf(k) : nameFor(k),
                     suffix: k.startsWith("win:") ? "not on this machine" : wheres[k] ?? "", pinned: !!pinnedFolder[k], hidden: !!hiddenSet[k],
                     collapsed: collapsed, count: count, local: local, canPin: local, canStart: local, here: k === here,
                     live: live[k] ?? fm.blankLive() };
        };
        const sessionRow = (s, inGroup, snippet) => {
            const id = s.id;
            if (fm.deleting[id]) return { type: "undo", key: "u:" + id, id: id, title: fm.deleting[id].title };
            const r = { type: snippet !== undefined ? "hit" : "session", key: (snippet !== undefined ? "h:" : "s:") + id, id: id,
                        title: inGroup && s.nameShort ? s.nameShort : fm.titleOf(s), tool: s.tool || "claude", context: "", state: st[id] ?? "past",
                        pinned: !!pinSet[id], archived: !!archivedSet[id], age: Voice.age(s.updated || s.started || now, now).replace(/^yesterday$/, "1d"),
                        fkey: fk[id] ?? fm.folderOf(s), session: s, arrived: !!fm.arrivals[id],
                        limit: Limit.of(fm.live[id], now),   // "Limit reached · back at 14:00", under the title
                        done: !!fm.unseen?.[id],
                        ended: typeof fm.unseen?.[id] === "string" ? fm.unseen[id] : "done" };
            r.context = snippet !== undefined ? fm.contextWord(r, false) : "";
            if (snippet !== undefined) r.snippet = snippet ?? "";
            return r;
        };
        const label = text => ({ type: "label", key: "l:" + text, text: text });
        // folder table: newest activity and the sessions each holds
        const groups = {};
        const order = [];
        for (const s of all) {
            if (archivedSet[s.id] || snoozedSet[s.id] || fm.gone[s.id]) continue;
            const k = fk[s.id];
            let g = groups[k];
            if (!g) { g = groups[k] = { k: k, all: [], newest: 0 }; order.push(k); }
            g.all.push(s);
            g.newest = Math.max(g.newest, s.updated || s.started || 0);
        }
        const recentCut = now - 7 * 86400000;
        const others = order.filter(k => !pinnedFolder[k] && k !== "scratch");
        // by name, not by latest activity: a folder moved each time something happened in it
        others.sort((a, b) => fm.nameOf(a).localeCompare(fm.nameOf(b), undefined, { sensitivity: "base" }));
        const every = fm.folderPins.concat(others, groups.scratch ? ["scratch"] : []);
        // two folders with one name (e.g. ~/Projects/Wedding, ~/Wedding): each says where it lives, in the
        // headings and the targets alike, whichever of them are shown
        const byName = {};
        for (const k of every) { const n = fm.nameOf(k); (byName[n] = byName[n] ?? []).push(k); }
        for (const n in byName)
            for (const k of byName[n]) {
                if (byName[n].length < 2 || !k.startsWith("/")) { names[k] = n; continue; }
                const dir = k.substring(0, k.lastIndexOf("/"));
                const up = (dir === fm.home || dir.startsWith(fm.home + "/") ? "~" + dir.substring(fm.home.length) : dir).split("/");
                wheres[k] = up.length > 2 ? "…/" + up.slice(-2).join("/") : up.join("/");
                names[k] = `${n} · ${wheres[k]}`;
            }
        const targetsOut = every.map(k => ({ fkey: k, path: fm.pathOf(k), name: nameFor(k), pinned: !!pinnedFolder[k],
                                             local: k.startsWith("/"), hidden: !!hiddenSet[k], live: live[k] ?? fm.blankLive() }));

        const out = [];
        const result = mode => ({ mode: mode, rows: out, counts: { waiting: waiting, working: working }, marks: marks, targets: targetsOut });

        // ── search: titles, prompts and folders, then the transcripts ──
        if (q.length) {
            const named = [];
            const seen = {};
            for (const s of fm.history) {
                if (named.length >= 50) break;
                if (!`${fm.titleOf(s)} ${s.prompt ?? ""} ${s.cwd ?? ""}`.toLowerCase().includes(q)) continue;
                seen[s.id] = true;
                if (filtering && !keep(s, st[s.id] ?? "past")) continue;
                named.push(s);
            }
            const inside = fm.found.filter(s => !seen[s.id] && (!filtering || keep(s, st[s.id] ?? "past")));
            // a match in the messages is shown under the title, from a word just before it ("why it matched"); a match in the
            // title is marked in the title itself (a snippet repeated it while the title was cut for the folder)
            const around = t => {
                const i = t.toLowerCase().indexOf(q);
                if (i < 0) return undefined;
                const from = i > 12 ? t.lastIndexOf(" ", i - 12) + 1 : 0;
                return (from > 0 ? "…" : "") + t.substring(from);
            };
            const why = s => {
                const t = fm.titleOf(s);
                const at = t.toLowerCase().indexOf(q);
                return at < 0 ? (around(String(s.prompt ?? "").replace(/\s+/g, " ")) ?? "") : "";
            };
            if (named.length) { out.push(label("Sessions")); for (const s of named) out.push(sessionRow(s, false, why(s))); }
            if (inside.length) { out.push(label("In transcripts")); for (const s of inside) out.push(sessionRow(s, false, s.snippet)); }
            if (fm.searching) out.push(label("Searching transcripts…"));
            else if (fm.searchError.length) out.push(label(`Couldn't search transcripts: ${fm.searchError}`));
            else if (!out.length && q.length >= 3) out.push(label("Nothing found"));
            return result("q:" + q);
        }

        // ── filters: matches under their folders, all open, at most 100 ──
        if (filtering) {
            const hits = {};
            let n = 0, more = 0;
            for (const s of all) {
                if (archivedSet[s.id] || fm.gone[s.id] || !keep(s, st[s.id] ?? "past")) continue;
                if (n >= 100) { more++; continue; }
                (hits[fk[s.id]] = hits[fk[s.id]] ?? []).push(s);
                n++;
            }
            for (const k of every) {
                const list = hits[k];
                if (!list) continue;
                out.push(folderRow(k, false, list.length));
                for (const s of list) out.push(sessionRow(s, true));
            }
            if (!out.length) out.push({ type: "note", key: "n:filter", text: fm.emptyText(f) });
            // the cap said nothing: a filter with more matches looked complete
            if (more) out.push({ type: "note", key: "n:more", text: `The newest 100 are shown, ${more} older are not.` });
            return result("f:" + JSON.stringify(f));
        }

        // ── the rail: Now, Pinned, Folders, Older, Hidden, Archived ──
        // Now: what needs you, what works (waiting first, newest first: `needy`), then what finished while you were
        // elsewhere until it is opened. Each shows here only, not again under Pinned or its folder.
        const above = {};
        const now_ = [];
        for (const n of needy) {
            const s = byId[n.id];
            if (s && !archivedSet[n.id] && !fm.gone[n.id]) { now_.push(s); above[n.id] = true; }
        }
        for (const id in fm.unseen) {
            const s = byId[id];
            if (s && !above[id] && !archivedSet[id] && !snoozedSet[id] && !fm.gone[id]) { now_.push(s); above[id] = true; }
        }
        now_.sort((a, b) => fm.nowRank(st[a.id], fm.unseen[a.id]) - fm.nowRank(st[b.id], fm.unseen[b.id]) || (b.updated || 0) - (a.updated || 0));
        // a live row wherever it sits: its state and step under the title, its folder at the right
        const nowRow = s => {
            const r = sessionRow(s, false);
            if (r.type !== "session") return r;
            r.now = true;
            r.folder = fm.nameOf(r.fkey);
            return r;
        };
        const pinned = [];
        for (const id of fm.pins) {
            const s = byId[id];
            if (s && !above[id] && !archivedSet[id] && !snoozedSet[id] && !fm.gone[id]) { pinned.push(s); above[id] = true; }
        }
        // a pinned or recent row away from its folder names it at the right, as a Now row does
        // the folder's own name: the "· ~/Projects" that tells two of one name apart is the headings' business
        const pinRow = s => { const r = sessionRow(s, false); if (r.type !== "session") return r; r.context = fm.nameOf(r.fkey); return r; };
        if (!all.length)
            out.push({ type: "note", key: "n:empty", text: "Sessions you start show up here under their folder." });
        if (now_.length) { out.push(label("Now")); for (const s of now_) out.push(nowRow(s)); }
        if (pinned.length) {
            out.push(label("Pinned"));
            for (const s of pinned) out.push(pinRow(s));
        }
        // Recent: the five newest sessions not shown above, in their steady order (owner 10-03 "Recent stays", 11-05
        // "steady Recent order"); each shows here only. Without it the newest sat inside folders sorted by name
        // Today: everything touched since midnight, in full (whole title, its folder and what came of it); what is
        // older is filed in its folder, one line each
        const day = new Date(now); day.setHours(0, 0, 0, 0);
        const recent = [];
        for (const s of all) {
            if (above[s.id] || archivedSet[s.id] || snoozedSet[s.id] || fm.gone[s.id] || hiddenSet[fk[s.id]]) continue;
            if ((s.updated || s.started || 0) < day.getTime()) continue;
            recent.push(s);
            above[s.id] = true;
        }
        const fullRow = s => { const r = sessionRow(s, false); if (r.type !== "session") return r; r.rich = true; r.place = fm.nameOf(r.fkey); return r; };
        if (recent.length) { const l = label("Today"); l.count = recent.length; out.push(l); for (const s of recent) out.push(fullRow(s)); }

        const shut = {};
        // a folded folder still shows what is waiting or working in it
        // quiet: an older, hidden or throwaway folder (its name in the secondary ink, not the main)
        // remote: under "Not on this machine", which already says what each one's suffix said
        const emit = (k, defFolded, pinnedHere, onlyNeedy, quiet, remote) => {
            const g = groups[k];
            const list = g ? g.all.filter(s => !above[s.id]) : [];
            const collapsed = onlyNeedy || (fm.folded[k] ?? defFolded);
            shut[k] = collapsed;
            const fr = folderRow(k, collapsed, list.length);
            fr.age = list.length ? Voice.age(list[0].updated || list[0].started || now, now).replace(/^yesterday$/, "1d") : "";
            fr.empty = list.length === 0 && !!g;
            fr.quiet = !!quiet || !fr.local;
            if (remote) fr.suffix = "";
            out.push(fr);
            if (!collapsed && pinnedHere && !g) out.push({ type: "more", key: "m:start:" + k, text: "Start a session here", act: "start:" + k });
            const all_ = !collapsed && fm.more[k];
            let shown = 0;
            for (let i = 0; i < list.length; i++) {
                const s = list[i], state = st[s.id];
                if (all_ || (!collapsed && i < 8) || state === "waiting" || state === "working") { const r = sessionRow(s, true); r.compact = true; out.push(r); shown++; }
            }
            if (!collapsed && shown < list.length)
                out.push({ type: "more", key: "m:more:" + k, text: `${list.length - shown} more`, act: "more:" + k });
            // opened all the way: the way back (showMore toggles)
            else if (all_ && list.length > 8)
                out.push({ type: "more", key: "m:less:" + k, text: "Show fewer", act: "more:" + k });
        };

        const pinnedShown = fm.folderPins.filter(k => !hiddenSet[k]);
        // folders from another machine (the Windows years) gather in one fold of their own
        const active = [], old = [], remote = [];
        for (const k of others) {
            if (hiddenSet[k]) continue;
            if (k.startsWith("win:")) { if (groups[k].all.some(s => !above[s.id])) remote.push(k); continue; }
            const g = groups[k];
            const hasRows = g.all.some(s => !above[s.id]);
            const open = !!live[k] && (live[k].terminals ?? 0) + (live[k].graphis ?? 0) + (live[k].files ?? 0) > 0;
            // a folder keeps its heading while its sessions sit above in Now or Pinned: folders vanished and the list
            // shifted; sorted by name, one coming back no longer jumps to the top
            if (g.newest >= recentCut || open) active.push(k);
            else if (hasRows) old.push(k);
        }
        const scratch = !!groups.scratch && !hiddenSet.scratch && groups.scratch.all.some(s => !above[s.id]);
        const hiddenAll = fm.folderPins.filter(k => hiddenSet[k]).concat(others.filter(k => hiddenSet[k]), groups.scratch && hiddenSet.scratch ? ["scratch"] : []);
        // the label heads folders: over "Older folders" alone it stood with nothing under it
        if (pinnedShown.length || active.length || scratch) out.push(label("Folders"));
        for (const k of pinnedShown) emit(k, true, true, false);
        if (pinnedShown.length && (active.length || old.length)) out.push({ type: "pause", key: "p:" });
        for (const k of active) emit(k, true, false, false);
        if (scratch) emit("scratch", true, false, false, true);
        if (old.length) {
            out.push({ type: "more", key: "m:older", text: "Older folders", count: old.length, act: "older", open: fm.older });
            if (fm.older) for (const k of old) emit(k, true, false, false, true);
        }
        if (remote.length) {
            out.push({ type: "more", key: "m:remote", text: "Not on this machine", count: remote.length, act: "remote", open: fm.showRemote });
            if (fm.showRemote) for (const k of remote) emit(k, true, false, false, true, true);
        }
        if (hiddenAll.length) {
            out.push({ type: "more", key: "m:hidden", text: "Hidden", count: hiddenAll.length, act: "hidden", open: fm.showHidden });
            for (const k of hiddenAll) {
                if (fm.showHidden) emit(k, true, !!pinnedFolder[k], false, true);
                else if (live[k] && live[k].waiting + live[k].working > 0) emit(k, true, false, true, true);
            }
        }
        const later = fm.history.filter(s => snoozedSet[s.id] && !above[s.id] && !archivedSet[s.id] && !fm.gone[s.id]);
        if (later.length) {
            out.push({ type: "more", key: "m:snoozed", text: "Snoozed", count: later.length, act: "snoozed", open: fm.showSnoozed });
            if (fm.showSnoozed) for (const s of later) { const r = sessionRow(s, false); r.context = fm.wakeWords(fm.snoozed[s.id]); r.snoozed = true; out.push(r); }
        }
        const gone = fm.history.filter(s => archivedSet[s.id] && !fm.gone[s.id]);
        if (gone.length) {
            out.push({ type: "more", key: "m:archived", text: "Archived", count: gone.length, act: "archived", open: fm.showArchived });
            if (fm.showArchived) for (const s of gone) out.push(sessionRow(s, false));
        }
        fm.shut = shut;
        return result("rows");
    }
}
