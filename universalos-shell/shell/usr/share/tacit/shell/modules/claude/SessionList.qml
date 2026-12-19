import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.widgets
import "Limits.js" as Limits
import "ActivityWords.js" as Words
import "Harness.js" as H
import qs.modules.common.functions
import qs.modules.stratum as S

/**
 * The sessions down the left: Pinned, Recent, then one heading per folder (FolderModel builds the
 * rows; claude.qml acts on them). Titles only; the mark at the left says working, waiting, open
 * in a process or past. Labels, row tones and radii are the shell's own (Files' "Now"/"Recent",
 * the code editor's selection).
 *
 * Rows are kept by key (ScriptModel), so a refresh updates them in place. A session row opens in
 * place after a dwell (its last reply and one fact line); the rail drives the menu (RailMenu, in
 * claude.qml's top layer, anchored at its row) and target mode (RailTargets, over the list).
 * Everything that changes data goes out through act(verb, arg, row).
 *
 * Folds like Files' rail: the toggle at the top leaves the New and Search glyphs and the live
 * marks; resting the pointer on the strip opens it over the conversation (it does not push it) as
 * a plain slab with a hairline, and it folds back when the pointer leaves. The toggle is
 * remembered by claude.qml.
 */
Item {
    id: rail

    property var rows: []
    property string currentId: ""
    property var counts: ({ waiting: 0, working: 0 })
    property var limits: ({})          // account id -> the plan's limits (agent-host)
    property var hostLive: ({})        // host.live: each running session's account
    property var nowInfo: ({})         // agent-host "now": id -> {step, helpers}, for the Now rows
    readonly property color inkQuiet: S.DS.inkFaint   // times, a Now row's folder
    // the folded strip: one mark per state, how many beside it, needs you first
    readonly property var markGroups: {
        const out = [];
        for (const m of rail.marks) {
            const k = m.state + ":" + (m.ended ?? "");
            const g = out.find(x => x.key === k);
            if (g) { g.count++; g.ids.push(m.id); g.title += "\n" + m.title; }
            else out.push(Object.assign({ key: k, count: 1, ids: [m.id] }, m));
        }
        return out;
    }
    property var marks: []                  // [{id, state, title}]: the folded strip's live marks
    property var targetFolders: []          // FolderModel.targets, for target mode
    property var agents: ["claude"]         // the agents that have sessions: filter words
    property var provenance: null           // Provenance: a dropped file's origin line
    property Item cove: null                // RailMenu: opened and anchored by the rail; its `live` is host.live
    property bool shellUp: true
    property bool saveFailed: false
    property bool compact: false
    property bool embeddedHeader: false
    property bool forceExpanded: false
    property bool loaded: false
    property bool connected: true
    property string hostNote: ""
    property color ground: "transparent"   // the window's tone, for the panel lying over the conversation
    readonly property string query: field.text
    property var filter: ({ needs: false, running: false, range: "", agents: [] })
    readonly property bool filtering: rail.filter.needs || rail.filter.running || rail.filter.range !== "" || rail.filter.agents.length > 0
    property bool searchToggled: false
    readonly property bool searchOpen: rail.searchToggled || field.activeFocus || field.text.length > 0 || rail.filtering || words.activeFocus
    readonly property bool focused: list.activeFocus
    readonly property string targetPurpose: targets.purpose
    // the order holds while the pointer is in the rail, the menu or target mode is open, or a rename or drag runs
    readonly property bool frozen: panelHover.hovered || rail.menuOpen || targets.active
        || rail.renamingKey.length > 0 || rail.dragging

    signal chosen(var session)
    signal act(string verb, var arg, var row)
    signal renameAsked(var row)
    signal renameRequested(string key, string text)
    signal markClicked(var row)     // a heading's live mark
    signal typed(var event)         // a printable key in the rail: the composer takes it
    signal giveBack()               // the keyboard goes back to the composer
    signal toggle()
    signal jumpWaiting()
    signal prefsRequested()

    property string renamingKey: ""
    property string renamingText: ""   // what is typed: the box is rebuilt if its row scrolls away and back
    property bool renameFresh: false
    property bool renameFocused: false
    function startRename(key, text) {
        rail.fold();
        rail.renamingText = text;
        rail.renameFresh = true;
        rail.renamingKey = key;
    }
    function commitRename() {
        const key = rail.renamingKey;
        rail.renamingKey = "";
        if (key.length) rail.renameRequested(key, rail.renamingText);
        list.forceActiveFocus();
    }
    // Only a real click away ends a rename: a rebuilt box takes the focus straight back.
    Timer { id: renameBlur; interval: 1; onTriggered: if (!rail.renameFocused) rail.renamingKey = "" }

    readonly property int fullWidth: 260
    readonly property int compactWidth: S.DS.railFoldedW
    // expanded over the conversation while folded ONLY on explicit interaction (never on passive hover)
    property bool dragHold: false      // something is dragged over the folded strip
    readonly property bool wantsExpanded: field.activeFocus || rail.renamingKey.length > 0
        || rail.dragHold || targets.active || rail.menuOpen
    readonly property bool expanded: !rail.compact || rail.forceExpanded || rail.wantsExpanded
    implicitWidth: rail.compact ? rail.compactWidth : rail.fullWidth
    Behavior on implicitWidth {
        NumberAnimation {
            duration: S.DS.dur(240)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: S.DS.easeArrive
        }
    }
    z: 2

    function focusSearch() { rail.searchToggled = true; field.forceActiveFocus(); field.selectAll(); }
    // "Older folders", "Hidden", "Archived" close the list: the first of them sits apart
    function isFooter(r) { return !!r && r.type === "more" && ["older", "remote", "hidden", "snoozed", "archived"].includes(r.act); }
    // a row of a group (a session, an undo, its "Show all"): the folder after it starts a new block
    function afterRows(r) { return !!r && (r.type === "session" || r.type === "hit" || r.type === "undo" || (r.type === "more" && !rail.isFooter(r))); }
    function firstFooter(r) { return rail.isFooter(r) && !rail.isFooter(rail.rows[rail.indexOf(r.key) - 1]); }
    // a title as the rail shows it: a leading emoji (a ❌ in a prompt) is not part of its name here
    function shownTitle(t) {
        return String(t ?? "").replace(/^(?:[\u2190-\u2BFF\u2600-\u27BF\uFE0F\u200D\u20E3]|[\uD83C-\uD83E][\uDC00-\uDFFF])+\s*/, "") || String(t ?? "");
    }
    // markdown's marks out, the words kept: a heading's or a quote's leading marks, emphasis around words, code's
    // backticks; a # > _ or * inside words and expressions (C#, x >= 5, my_func_name) stays
    function unmarked(t) {
        return String(t ?? "").replace(/^[ \t]*(?:#{1,6}[ \t]+|>[ \t]?)+/gm, "")
            .replace(/\*\*([^*\n]+)\*\*/g, "$1").replace(/(^|[^_\w])__([^_\n]+)__(?![_\w])/g, "$1$2")
            .replace(/(^|[^*\w])\*([^*\s][^*\n]*?)\*(?![*\w])/g, "$1$2").replace(/(^|[^_\w])_([^_\s][^_\n]*?)_(?![_\w])/g, "$1$2")
            .replace(/`/g, "");
    }
    // a search hit's snippet: markdown marks out, the words searched for in sand
    function markedSnippet(t, q) {
        const esc = x => x.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
        let out = esc(rail.unmarked(t));
        const w = rail.unmarked(q).trim();
        if (w.length < 2) return out;
        const re = new RegExp(esc(w).replace(/[.*+?^${}()|[\]\\]/g, "\\$&"), "gi");
        return out.replace(re, m => `<font color="${Appearance.colors.colPrimary}"><b>${m}</b></font>`);
    }
    // the words searched for in sand (a hit's title)
    function marked(t, q) {
        const esc = x => x.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
        let out = esc(rail.unmarked(t));
        const w = rail.unmarked(q).trim();
        if (w.length < 2) return out;
        const re = new RegExp(esc(w).replace(/[.*+?^${}()|[\]\\]/g, "\\$&"), "gi");
        return out.replace(re, m => `<font color="${S.DS.inkMain}">${m}</font>`);
    }
    function setQuery(q) { field.text = q; }
    function rowOf(key) { return rail.rows.find(r => r.key === key) ?? null; }
    function indexOf(key) { return rail.rows.findIndex(r => r.key === key); }
    function showIndex(i) { list.positionViewAtIndex(i, ListView.Contain); }
    function move(step) {
        const sessions = rail.rows.filter(r => (r.type === "session" || r.type === "hit") && !r.placeholder);
        if (sessions.length === 0) return;
        const at = sessions.findIndex(r => r.id === rail.currentId);
        const next = sessions[Math.max(0, Math.min(sessions.length - 1, at + step))];
        rail.chosen(next.session);
        list.positionViewAtIndex(rail.rows.indexOf(next), ListView.Contain);
    }
    // Search Up/Down highlights without thrashing transcript loads until Enter opens the row
    function highlightMove(step) {
        const sessions = rail.rows.filter(r => (r.type === "session" || r.type === "hit") && !r.placeholder);
        if (sessions.length === 0) return;
        let at = sessions.findIndex(r => r.key === rail.cursorKey);
        if (at < 0) at = step > 0 ? -1 : sessions.length;
        const next = sessions[Math.max(0, Math.min(sessions.length - 1, at + step))];
        rail.cursorKey = next.key;
        list.positionViewAtIndex(rail.rows.indexOf(next), ListView.Contain);
    }
    function openHighlighted() {
        const sessions = rail.rows.filter(r => (r.type === "session" || r.type === "hit") && !r.placeholder);
        if (sessions.length === 0) return;
        const hit = sessions.find(r => r.key === rail.cursorKey) ?? sessions[0];
        if (!hit) return;
        rail.cursorKey = hit.key;
        rail.chosen(hit.session);
        list.positionViewAtIndex(rail.rows.indexOf(hit), ListView.Contain);
    }
    // Ctrl+N's folder: the one under the rail's cursor while the rail has the keyboard
    function cursorFolder() {
        if (!list.activeFocus) return "";
        const r = rail.rowOf(rail.cursorKey);
        return r && (r.type === "folder" || r.type === "session" || r.type === "hit") ? r.fkey ?? "" : "";
    }

    // ── notices: a write the shell did not confirm, a delete or fork refused ──
    property string noticeText: ""
    property var noticeAction: null    // { word, run }: a way on from it, shown under it for a little longer
    function notice(text, action) {
        rail.noticeText = text;
        rail.noticeAction = action ?? null;
        noticeTimer.interval = rail.noticeAction ? 12000 : 6000;
        noticeTimer.restart();
    }
    Timer { id: noticeTimer; interval: 6000; onTriggered: { rail.noticeText = ""; rail.noticeAction = null; } }
    // saveFailed stays set until a later write is confirmed: the line shows for the notice's 6 s
    onSaveFailedChanged: if (rail.saveFailed) rail.notice("Couldn't save right now")
    readonly property string shownNotice: rail.noticeText

    // ── a row opened in place; the menu on ⋯, a right-click or the keyboard ──
    // After a dwell on a session row (the pointer's, or the keyboard's cursor) the row grows its
    // last reply and one fact line. It hands over to the next row only once that row's dwell ends;
    // the pointer resting as long where nothing opens folds it, and so does the pointer leaving the
    // list (the keyboard's: the list losing the keyboard). It holds while its menu shows.
    // A row folding above the pointer scrolls the list with it as far as the list can scroll, so
    // the row under the pointer stays still; what still moves under it (at the list's top) arms
    // no dwell until the pointer moves, and takes no click while it moves.
    property string openKey: ""        // the row grown in place
    property string openBy: ""         // pointer | keys
    property string dwellKey: ""
    property string dwellBy: ""
    property string hoverKey: ""
    property string coveKey: ""        // the menu's row
    property string coveFocus: ""      // where the keyboard goes when it closes: rail | window
    readonly property bool menuOpen: rail.cove !== null && rail.cove.mode !== ""
    function sessionRow(r) { return !!r && (r.type === "session" || r.type === "hit") && !r.placeholder; }
    function ask(p) {
        const i = p.input ?? {};
        if (p.tool === "AskUserQuestion") return (i.questions ?? [])[0]?.question ?? "a question";
        if (p.tool === "Choose") return i.question ?? "a choice";
        if (p.tool === "Door") return `reach ${i.host ?? "a website"}`;
        if (p.tool === "Wall") return "change files outside its folder";
        const target = i.file_path ? i.file_path.split("/").pop() : (i.command ?? i.url ?? i.pattern ?? i.query ?? "");
        return `${p.tool ?? ""} ${target}`.trim();
    }
    // the fact line: what it waits on, else what it changed (a repo) or made; null when nothing
    function factOf(r) {
        const s = r.session ?? {};
        const f = s.files ?? {};
        // the plan's limit is used up for this session's account: when it comes back
        const hl = rail.hostLive[r.id];
        if (r.state !== "waiting" && r.state !== "working" && hl && (hl.limited || (hl.continueAt ?? 0) > 0))
            return { text: (hl.continueAt ?? 0) > 0 ? `Carries on at ${Limits.resetWords(hl.continueAt)}` : `Limited · back ${Limits.resetWords(hl.limited?.resetsAt ?? 0)}` };
        if (r.state === "waiting") {
            const p = (rail.cove?.live?.[r.id]?.pending ?? [])[0];
            return { needs: true, text: p ? `Needs you · ${rail.ask(p)}` : "Needs you" };
        }
        // a session on a copy: its work waits for Keep in the session itself
        if ((s.copyOf ?? "").length) return { text: "On a copy" };
        if ((f.n ?? 0) > 0)
            return s.repo === true ? { n: f.n, add: f.add ?? 0, del: f.del ?? 0 } : { text: `Made ${Voice.count(f.n, "file")}` };
        return null;
    }
    // Cached per-row detail computation (avoids 3-4x regex parses per delegate on every layout pass)
    property var _detailMemo: ({})
    onHostLiveChanged: rail._detailMemo = ({})
    onNowInfoChanged: rail._detailMemo = ({})
    function detailOf(r) {
        if (!r || r.type !== "session" || r.now || r.compact) return null;
        const mk = `${r.key ?? ""}|${r.state ?? ""}|${r.age ?? ""}|${r.limit ?? ""}`;
        if (Object.prototype.hasOwnProperty.call(rail._detailMemo, mk)) return rail._detailMemo[mk];
        const res = rail._computeDetailOf(r);
        rail._detailMemo[mk] = res;
        return res;
    }
    function _computeDetailOf(r) {
        const f = rail.factOf(r);
        if (f && (f.needs || /^(Limited|Carries on|On a copy)/.test(f.text ?? ""))) return f;
        const result = rail.resultOf(r);
        // its last turn was stopped: the list says so, opened or not (it read as finished once seen)
        const hl = rail.hostLive[r.id ?? ""];
        if (hl?.outcome === "stopped" && (hl.state ?? "idle") === "idle") {
            const w = rail.plainLine(hl.said);
            return { text: w.length ? `Stopped · ${w}` : "Stopped", stopped: true };
        }
        if (result.length) return { text: result, quiet: true };
        if (f) return f;
        // its first line of words: a heading ran into the line after it ("Three easy days in Porto A slow plan")
        const line = String(r.session?.lastReply ?? "").split("\n").map(l => l.trim())
            .find(l => l.length && !/^#{1,6}\s/.test(l) && !/^[-|:=\s]+$/.test(l)) ?? "";
        // a session that has just ended: its closing words from agent-host, before the list reads its file again
        // nothing said yet: its first message, so every row reads the same way
        const said = rail.plainLine(line) || rail.plainLine(rail.hostLive[r.id ?? ""]?.said) || (rail.repeats(r) ? "" : rail.plainLine(r.session?.prompt));
        return said.length ? { text: said, quiet: true } : r.rich ? { text: "" } : null;
    }
    // what came of its last turn, in one line (agent-host's outcome line, live first)
    function resultOf(r) { return String(rail.hostLive[r?.id ?? ""]?.result ?? r?.session?.resultLine ?? ""); }
    // a first message that says the title again ("Three days in Porto" over "Plan three easy days in Porto…"): not shown
    function repeats(r) {
        const words = String(r?.title ?? "").toLowerCase().split(/\W+/).filter(w => w.length > 3);
        const asked = String(r?.session?.prompt ?? "").toLowerCase();
        return words.length > 0 && words.every(w => asked.includes(w));
    }
    // a row's age, never "now" (it echoed the Now heading): under a minute reads 1m
    function ageText(a) { return String(a ?? "") === "now" ? "1m" : String(a ?? ""); }
    function trimCut(t) { return String(t ?? "").replace(/[\s.,;:·-]+…$/, "…"); }
    // one line of an answer as plain words: no list number or bullet, no marks ("1. **Photos:** 24" -> "Photos: 24")
    function plainLine(t) { return rail.replyOf({ session: { lastReply: String(t ?? "").replace(/^\s*(?:\d+[.)]|[-*•+])\s+/, "") } }); }
    // the last reply as plain words: links keep their text, marks go
    function replyOf(r) { return rail.unmarked((r.session?.lastReply ?? "").replace(/!?\[([^\]]*)\]\([^)]*\)/g, "$1")).replace(/\s+/g, " ").trim(); }
    // the open session's row opens only from the keyboard: the conversation already shows it
    function openable(key, byKeys) {
        const r = rail.rowOf(key);
        if (!rail.sessionRow(r) || r.key === rail.renamingKey || r.now) return false;
        if (!byKeys && rail.currentId.length && r.id === rail.currentId) return false;
        return rail.replyOf(r).length > 0 || rail.factOf(r) !== null;
    }
    function armDwell(key, by) {
        dwell.stop();
        // a row opens from the keyboard only: growing under a passing pointer was annoying (owner 2026-10-09)
        if (by === "pointer") return;
        if (rail.menuOpen || targets.active || rail.dragging || key === rail.openKey) return;
        const can = rail.openable(key, by === "keys");
        if (!can && !(by === "pointer" && rail.openBy === "pointer")) return;
        rail.dwellKey = can ? key : "";   // "": the pointer's open row folds
        rail.dwellBy = by;
        dwell.restart();
    }
    function openNow(key, by) {
        dwell.stop();
        if (!rail.openable(key, by === "keys")) return;
        rail.setOpen(key, by, by === "pointer");
        if (by === "keys") revealOpen.restart();
    }
    function fold(steady) {
        dwell.stop();
        if (rail.menuOpen) return;
        rail.setOpen("", "", steady === true);
    }
    function setOpen(key, by, steady) {
        const was = rail.openKey;
        if (key !== was && listHover.hovered) {
            // rows at or above the pointer's change height: what is under it moves
            const h = rail.hoverKey.length ? rail.indexOf(rail.hoverKey) : rail.rows.length;
            const a = was.length ? rail.indexOf(was) : -1, b = key.length ? rail.indexOf(key) : -1;
            if ((a >= 0 && a <= h) || (b >= 0 && b < h)) {
                const p = listHover.point.scenePosition;
                rail.staleAt = Qt.point(p.x, p.y);
                settle.restart();
            }
            const it = steady && a >= 0 && a < h ? list.itemAtIndex(a) : null;
            const shrink = it ? it.height - it.base : 0;
            if (shrink > 0) {
                steadyScroll.from = list.contentY;
                steadyScroll.to = Math.max(list.originY - list.topMargin, list.contentY - shrink);
                steadyScroll.restart();
            }
        }
        rail.openKey = key;
        rail.openBy = by;
    }
    // ── folds in Tacit's motion: the rows a fold opens grow in on the spatial curve, the rows it
    // closes shrink away before they leave the list (the list's own transitions are off, below) ──
    property var leaving: ({})        // keys shrinking ahead of the fold that takes them out
    property var shownBefore: ({})    // the keys there when a fold opened: any other row grows in
    property real openedAt: 0
    Timer {
        id: leaveWait
        property var args: []
        interval: Appearance.animation.elementMoveExit.duration
        onTriggered: rail.act(args[0], args[1], args[2])
    }
    // what closing `row` takes away: a folder's rows (its waiting and working sessions stay), the
    // sessions past the first eight for Show fewer, the folders under Older or Hidden
    function closingKeys(row) {
        const rows = rail.rows, out = {};
        const at = rows.findIndex(r => r.key === row.key);
        if (at < 0) return out;
        const needy = r => r.type === "session" && (r.state === "waiting" || r.state === "working");
        if (row.type === "folder" && !row.collapsed) {
            const k = row.fkey;
            for (let j = at + 1; j < rows.length; j++) {
                const r = rows[j];
                if (r.type === "folder" || r.type === "label" || r.type === "pause" || (r.type === "more" && !r.key.endsWith(":" + k))) break;
                if (!needy(r)) out[r.key] = true;
            }
        } else if (row.type === "more" && row.key.startsWith("m:less:")) {
            let i = 0;
            const head = rows.findIndex(r => r.key === "f:" + row.key.substring(7));
            for (let j = head + 1; j < at; j++) {
                const r = rows[j];
                if (r.type !== "session" && r.type !== "undo") continue;
                if (i++ >= 8 && !needy(r)) out[r.key] = true;
            }
        } else if ((row.key === "m:older" || row.key === "m:remote" || row.key === "m:hidden") && row.open) {
            for (let j = at + 1; j < rows.length; j++) {
                const r = rows[j];
                if (r.type === "label" || r.key === "m:remote" || r.key === "m:hidden" || r.key === "m:snoozed" || r.key === "m:archived") break;
                out[r.key] = true;
            }
        }
        return out;
    }
    function toggleRows(verb, arg, row) {
        if (leaveWait.running) return;
        const going = rail.closingKeys(row);
        if (Object.keys(going).length) {
            rail.leaving = going;
            leaveWait.args = [verb, arg, row];
            leaveWait.restart();
            return;
        }
        const was = {};
        for (const r of rail.rows) was[r.key] = true;
        rail.shownBefore = was;
        rail.openedAt = Date.now();
        rail.act(verb, arg, row);
    }
    // a row the last fold brought in; Show more and Show fewer swap one line for the other in place
    function grows(key) {
        if (Date.now() - rail.openedAt > 400 || rail.shownBefore[key]) return false;
        const m = /^m:(more|less):(.*)$/.exec(key);
        return !(m && (rail.shownBefore["m:more:" + m[2]] || rail.shownBefore["m:less:" + m[2]]));
    }
    function hoverRow(key, on) {
        if (on) rail.hoverKey = key;
        else if (rail.hoverKey === key) rail.hoverKey = "";
        if (settle.running) rail.hoverStale = true;
        // a pointer passing off the rows leaves the keyboard's dwell alone
        if (rail.hoverStale || (!rail.hoverKey.length && dwell.running && rail.dwellBy === "keys")) return;
        rail.armDwell(rail.hoverKey, "pointer");
    }
    // the dwell: new, for the owner to tune on the device
    Timer {
        id: dwell
        interval: 450
        onTriggered: {
            if (rail.dwellKey === "") {
                if (rail.openBy === "pointer" && rail.hoverKey !== rail.openKey) rail.fold(true);
                return;
            }
            const still = rail.dwellBy === "keys" ? list.activeFocus && rail.cursorKey === rail.dwellKey : rail.hoverKey === rail.dwellKey;
            if (still && !rail.menuOpen && !rail.dragging && !targets.active) rail.openNow(rail.dwellKey, rail.dwellBy);
        }
    }
    // the rows' motion under the pointer (FastSpatial, 350 ms); staleAt: where the pointer was as it began
    property bool hoverStale: false    // the hovered row changed under a still pointer
    property point staleAt
    Timer { id: settle; interval: 360; onTriggered: rail.pointerMoved() }
    NumberAnimation { id: steadyScroll; target: list; property: "contentY"; duration: 260; easing.type: Easing.OutCubic }
    function stillPointer() {
        const p = listHover.point.scenePosition;
        return p.x === rail.staleAt.x && p.y === rail.staleAt.y;
    }
    function shifting() { return settle.running && rail.stillPointer(); }
    function pointerMoved() {
        if (!rail.hoverStale || settle.running || rail.stillPointer()) return;
        rail.hoverStale = false;
        rail.armDwell(rail.hoverKey, "pointer");
    }
    // opened from the keyboard: its new lines are scrolled into view once grown
    Timer { id: revealOpen; interval: 360; onTriggered: { const i = rail.indexOf(rail.openKey); if (i >= 0) list.positionViewAtIndex(i, ListView.Contain); } }

    // the row's rect in the menu's frame, inside the row's fill; the New row when it is not laid out
    function anchorOf(key) {
        const i = rail.indexOf(key);
        const it = (i >= 0 ? list.itemAtIndex(i) : null) ?? newRow;
        const p = it.mapToItem(rail.cove, 8, 0);
        return Qt.rect(p.x, p.y, it.width - 16, it.height);
    }
    // `row` stands in when the session has no row (folded away): the menu then opens at the New row.
    // "peek" (the IPC's) opens the row in place.
    function openCove(key, mode, keyboard, row, from) {
        if (mode === "peek") { rail.openNow(key, "keys"); return; }
        if (!rail.cove || targets.active) return;
        const r = rail.rowOf(key) ?? row ?? null;
        if (!r) return;
        dwell.stop();
        rail.coveKey = r.key;
        rail.coveFocus = from ?? "rail";
        const i = rail.indexOf(r.key);
        if (i >= 0) list.positionViewAtIndex(i, ListView.Contain);
        rail.cove.row = r;
        rail.cove.anchor = rail.anchorOf(r.key);
        rail.cove.openFor(keyboard);
    }
    function coveDismissed() {
        const f = rail.coveFocus;
        rail.coveFocus = "";
        if (f === "rail") list.forceActiveFocus();
        else if (f === "window") rail.giveBack();
        if (rail.openBy === "pointer" ? !listHover.hovered : !list.activeFocus) rail.fold();
        else if (rail.openBy === "pointer" && !rail.hoverStale) rail.armDwell(rail.hoverKey, "pointer");
    }
    // while open it follows its row through rebuilds and scrolls, and closes once the row is
    // scrolled out of the list; a row that went keeps what it shows
    function followCove() {
        if (!rail.menuOpen) return;
        const r = rail.rowOf(rail.coveKey);
        if (!r) return;
        if (rail.cove.row !== r) rail.cove.row = r;
        const a = rail.anchorOf(r.key);
        const top = list.mapToItem(rail.cove, 0, 0).y;
        if (a.y + a.height < top || a.y > top + list.height) { rail.cove.close(); return; }
        rail.cove.anchor = a;
    }
    onRowsChanged: {
        rail._detailMemo = ({});
        if (rail.menuOpen) Qt.callLater(rail.followCove);
        if (!leaveWait.running) rail.leaving = ({});
    }

    // ── target mode: what is carried over the rail turns it into its folders ──
    property string carryPurpose: ""
    property var carryPayload: null    // drop: {paths, page}; move: {id}
    property bool dragging: false      // a row or heading is being dragged
    function startTargets(purpose, carrying, payload, keyboard) {
        if (rail.cove) rail.cove.close();
        rail.fold();
        if (rail.renamingKey.length) rail.renamingKey = "";
        rail.carryPurpose = purpose;
        rail.carryPayload = payload ?? ({});
        targets.carrying = carrying ?? ({});
        targets.purpose = purpose;
        if (keyboard) targets.forceActiveFocus();
    }
    function endTargets() {
        const had = targets.activeFocus;
        targets.purpose = "";
        rail.carryPurpose = "";
        dropLeave.restart();
        if (had) rail.giveBack();
    }
    function beginDrag(purpose, r) {
        rail.dragging = true;
        if (purpose === "move") rail.startTargets("move", { label: r.title, from: r.fkey }, { id: r.id }, false);
        else rail.startTargets("reorder", { label: r.name, path: r.path, isFolder: true }, {}, false);
    }
    // a drag inside the rail: the pointer in `item`'s frame; leaving the rail cancels
    function dragTo(item, x, y) {
        if (!targets.active) return;
        const p = item.mapToItem(targets, x, y);
        if (p.x < 0 || p.x > panel.width) {
            targets.cancel();
            return;
        }
        targets.pointAt(p.y);
        targets.edgeScroll(p.y);
    }
    function endDrag() {
        rail.dragging = false;
        if (targets.active) targets.commit();
    }

    // an external drop: files (text/uri-list) or an Opsis page; "" when it carries neither
    function localPath(u) {
        if (!u.startsWith("file://")) return "";
        const raw = u.slice(7);
        try { return decodeURIComponent(raw); } catch (e) { return raw; }   // a literal % is not an escape
    }
    function dropPayload(d) {
        if ((d.formats ?? []).includes("application/x-tacit-page")) {
            try {
                const p = JSON.parse(d.getDataAsString("application/x-tacit-page"));
                if (p && p.url) return { paths: [], page: { title: p.title ?? "", url: p.url } };
            } catch (e) {}
        }
        const paths = (d.urls ?? []).map(u => rail.localPath(u.toString())).filter(p => p.startsWith("/"));
        return paths.length ? { paths: paths, page: null } : null;
    }
    function dropCarrying(p) {
        if (p.page) {
            const host = /^[a-z]+:\/\/([^/?#]+)/i.exec(p.page.url)?.[1] ?? "";
            return { label: p.page.title || host, lines: [Voice.facts(["from Thyris", host])], isFolder: false, path: "" };
        }
        const name = x => x.split("/").filter(s => s.length).pop() ?? x;
        return { label: p.paths.length === 1 ? name(p.paths[0]) : `${p.paths.length} files`,
                 lines: rail.provenance ? rail.provenance.lines(p.paths) : [], isFolder: false,
                 path: p.paths.length === 1 ? p.paths[0] : "" };
    }
    // the same path as a real drop, for the IPC and tests
    function dropStart(payload) {
        rail.startTargets("drop", rail.dropCarrying(payload), payload, false);
        if (payload.paths.length === 1) {
            dirCheck.path = payload.paths[0];
            dirCheck.running = false;
            dirCheck.running = true;
        }
    }
    // one directory dragged in: the Add slot shows once it is known to be one
    Process {
        id: dirCheck
        property string path: ""
        command: ["test", "-d", dirCheck.path]
        onExited: code => {
            if (code === 0 && targets.purpose === "drop" && (targets.carrying?.path ?? "") === dirCheck.path)
                targets.carrying = Object.assign({}, targets.carrying, { isFolder: true });
        }
    }
    Timer { id: dropLeave; interval: 260; onTriggered: if (!targets.active) rail.dragHold = false }

    // ── filters: words under the search field ──────────────────────────────
    readonly property var agentNames: ({ claude: "Claude Code", codex: "Codex", antigravity: "Antigravity", pi: "Pi", opencode: "OpenCode" })
    readonly property var wordList: [{ key: "needs", label: "Needs you", line: 0 }, { key: "running", label: "Working", line: 0 },
        { key: "today", label: "Today", line: 0 }, { key: "week", label: "This week", line: 0 }]
        .concat(rail.agents.length > 1 ? rail.agents.map(a => ({ key: "agent:" + a, label: rail.agentNames[a] ?? a, line: 1 })) : [])
    function wordOn(key) {
        const f = rail.filter;
        if (key === "needs") return f.needs;
        if (key === "running") return f.running;
        if (key === "today" || key === "week") return f.range === key;
        return f.agents.includes(key.slice(6));
    }
    // Needs you OR Running; Today and This week replace each other; agents OR; the lines AND
    function toggleWord(key) {
        const f = Object.assign({}, rail.filter);
        if (key === "needs") f.needs = !f.needs;
        else if (key === "running") f.running = !f.running;
        else if (key === "today" || key === "week") f.range = f.range === key ? "" : key;
        else {
            const a = key.slice(6);
            f.agents = f.agents.includes(a) ? f.agents.filter(x => x !== a) : f.agents.concat([a]);
        }
        rail.filter = f;
    }
    function clearFilter() { rail.filter = { needs: false, running: false, range: "", agents: [] }; }
    // the live line's parts: the one session, or search with that filter on
    function liveClicked(state) {
        const n = state === "waiting" ? rail.counts.waiting : rail.counts.working;
        const m = rail.marks.filter(x => x.state === state);
        if (n === 1 && m.length === 1) {
            rail.act("select", m[0].id, null);
            return;
        }
        rail.filter = { needs: state === "waiting", running: state === "working", range: "", agents: [] };
        field.forceActiveFocus();
    }
    function escapeSearch() {
        if (field.text.length) field.text = "";
        else if (rail.filtering) rail.clearFilter();
        else { rail.searchToggled = false; list.forceActiveFocus(); }
    }
    function dismissPeek() {
        if (field.text.length) field.text = "";
        if (rail.filtering) rail.clearFilter();
        rail.searchToggled = false;
        rail.renamingKey = "";
        rail.dragHold = false;
        if (targets.active) rail.endTargets();
        if (rail.cove && rail.cove.mode) rail.cove.close();
        if (field.activeFocus) list.forceActiveFocus();
    }

    // ── the keyboard, with the rail focused ────────────────────────────────
    property string cursorKey: ""
    function navigable(r) {
        return r.type === "session" || r.type === "hit" || r.type === "folder" || r.type === "more" || r.type === "undo" || r.key === "l:Folders";
    }
    function stepCursor(n) {
        const rows = rail.rows;
        let i = rail.indexOf(rail.cursorKey);
        if (i < 0) i = rows.findIndex(r => (r.type === "session" || r.type === "hit") && r.id === rail.currentId);
        if (i < 0) i = n > 0 ? -1 : rows.length;
        let to = -1;
        for (let j = i + n; j >= 0 && j < rows.length; j += n)
            if (rail.navigable(rows[j])) { to = j; break; }
        if (to < 0) return;
        const r = rows[to];
        if (rail.openBy === "keys") rail.fold();
        rail.cursorKey = r.key;
        list.positionViewAtIndex(to, ListView.Contain);
        if ((r.type === "session" || r.type === "hit") && !r.placeholder) {
            // opening a session hands the composer the keyboard (Conversation's closeFind): the rail keeps it
            rail.chosen(r.session);
            list.forceActiveFocus();
            rail.armDwell(r.key, "keys");
        }
    }
    function key(e) {
        const r = rail.rowOf(rail.cursorKey) ?? rail.rows.find(x => (x.type === "session" || x.type === "hit") && x.id === rail.currentId) ?? null;
        const mods = e.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.ShiftModifier | Qt.MetaModifier);
        const k = e.key;
        const session = !!r && (r.type === "session" || r.type === "hit") && !r.placeholder;
        e.accepted = true;
        if (mods === (Qt.AltModifier | Qt.ShiftModifier) && (k === Qt.Key_Up || k === Qt.Key_Down)) {
            if (r && r.type === "folder" && r.pinned) rail.act("shift", k === Qt.Key_Up ? -1 : 1, r);
        } else if (mods === Qt.ControlModifier && k === Qt.Key_Z) {
            rail.act("undo", "", null);
        } else if ((mods === Qt.ShiftModifier && k === Qt.Key_F10) || k === Qt.Key_Menu) {
            if (r && (session || r.type === "folder")) rail.openCove(r.key, "verbs", true, null, "rail");
        } else if (mods === 0 && (k === Qt.Key_Up || k === Qt.Key_Down)) {
            rail.stepCursor(k === Qt.Key_Up ? -1 : 1);
        } else if (mods === 0 && (k === Qt.Key_Left || k === Qt.Key_Right)) {
            if (r && r.type === "folder" && (k === Qt.Key_Left) !== r.collapsed) rail.toggleRows("fold", r.fkey, r);
        } else if (mods === 0 && (k === Qt.Key_Return || k === Qt.Key_Enter)) {
            if (!r || session) rail.typed(e);
            else if (r.type === "folder") rail.toggleRows("fold", r.fkey, r);
            else if (r.type === "more") rail.toggleRows("more", r.act, r);
            else if (r.type === "undo") rail.act("undo", r.id, r);
            else if (r.key === "l:Folders" && rail.shellUp) rail.act("pickFolder", "", r);
        } else if (mods === 0 && k === Qt.Key_Space) {
            // the cursor's row opens or folds at once, the open session included (↑↓ opens it)
            if (session) {
                if (rail.openKey === r.key) rail.fold();
                else rail.openNow(r.key, "keys");
            }
        } else if (mods === 0 && k === Qt.Key_F2) {
            if (r && (session || r.type === "folder")) rail.renameAsked(r);
        } else if (mods === 0 && k === Qt.Key_Delete) {
            if (session) rail.act("delete", r.id, r);
            else if (r && r.type === "folder" && !r.hidden) rail.act("hide", r.fkey, r);
        } else if (mods === 0 && k === Qt.Key_Escape) {
            rail.fold();
        } else {
            e.accepted = false;
            rail.typed(e);
        }
    }

    // The panel: when embedded inside claude.qml's unified Stratum railHost, railHost owns the
    // rounded floating sheet and width glide; standalone uses a rounded Stratum role-4 overlay slab.
    Item {
        id: panel
        width: rail.embeddedHeader ? parent.width : (rail.expanded ? rail.fullWidth : rail.compactWidth)
        height: parent.height
        Behavior on width { enabled: !rail.embeddedHeader; NumberAnimation { duration: S.DS.dur(260); easing.type: Easing.OutCubic } }
        S.MaterialSurface {
            anchors.fill: parent
            visible: !rail.embeddedHeader && rail.compact && rail.expanded
            role: 4
            radius: S.DS.rGroup
            fillColor: S.DS.floatingRailGround
            edgeColor: "transparent"
            shadowStrength: 0.90
        }
        clip: true
        // Passive pointer presence tracker only (freezes row order under pointer; never auto-expands folded rail)
        HoverHandler { id: panelHover }

        // One drop area for the rail and the folded strip: hover does not fire during a drag, so a
        // drag entering the strip opens the sheet at once; it closes 260 ms after the drag leaves.
        DropArea {
            id: dropArea
            anchors.fill: parent
            keys: ["text/uri-list", "application/x-tacit-page"]
            function point(x, y) {
                const p = dropArea.mapToItem(targets, x, y);
                targets.pointAt(p.y);
                targets.edgeScroll(p.y);
            }
            onEntered: d => {
                const payload = rail.dropPayload(d);
                if (!payload || targets.active) {
                    d.accepted = false;
                    return;
                }
                d.accept(Qt.CopyAction);
                dropLeave.stop();
                rail.dragHold = true;
                rail.dropStart(payload);
                dropArea.point(d.x, d.y);
            }
            onPositionChanged: d => {
                if (targets.purpose === "drop") dropArea.point(d.x, d.y);
            }
            onExited: {
                if (targets.purpose === "drop") targets.cancel();
                dropLeave.restart();
            }
            onDropped: d => {
                if (targets.purpose !== "drop") return;
                dropArea.point(d.x, d.y);
                d.accept(Qt.CopyAction);
                targets.commit();
            }
        }

        Item {
            id: content
            width: rail.fullWidth
            height: parent.height

            // Toggle button (hidden when claude.qml's unified Stratum rail header owns mode + fold)
            S.TButton {
                id: toggleButton
                visible: !rail.embeddedHeader
                anchors { top: parent.top; topMargin: 10; left: parent.left; leftMargin: 14 }
                icon: rail.compact ? "left_panel_open" : "left_panel_close"
                variant: "word"
                compact: true
                pill: true
                tooltip: rail.compact ? "Show the sessions" : "Fold the sessions"
                onClicked: rail.toggle()
            }

            // everything under the toggle gives way to target mode; never hidden, because a row being
            // dragged keeps the pointer only while it is visible
            Item {
                id: body
                anchors.fill: parent
                opacity: 1 - targets.shown

                // Arena rail action row: compact "+ New session" + quiet search toggle (zero stacked double-boxes!)
                Item {
                    id: newRow
                    anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: rail.embeddedHeader ? 4 : 48 }
                    height: 36

                    S.TButton {
                        visible: rail.expanded
                        anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                        text: "New session"
                        icon: "add"
                        variant: "word"
                        compact: true
                        tooltip: "New session (Ctrl+N)"
                        onClicked: rail.act("new", "", null)
                    }

                    S.TButton {
                        visible: rail.expanded
                        anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        icon: rail.searchOpen ? "close" : "search"
                        variant: rail.searchOpen ? "subtle" : "word"
                        compact: true
                        tooltip: rail.searchOpen ? "Close search (Esc)" : "Search sessions (Ctrl+P)"
                        onClicked: {
                            if (rail.searchOpen) { field.text = ""; rail.clearFilter(); rail.searchToggled = false; list.forceActiveFocus(); }
                            else rail.focusSearch();
                        }
                    }

                    // Folded rail: centered + icon aligned dead-center with railHeader fold toggle & search
                    S.TButton {
                        visible: !rail.expanded
                        x: Math.round((rail.compactWidth - width) * 0.5)
                        anchors.verticalCenter: parent.verticalCenter
                        icon: "add"
                        variant: "word"
                        compact: true
                        tooltip: "New session (Ctrl+N)"
                        onClicked: rail.act("new", "", null)
                    }
                }

                Item {
                    id: liveLine
                    readonly property bool on: false
                    anchors { left: parent.left; right: parent.right; top: newRow.bottom }
                    height: 0
                    visible: false
                }

                Item {
                    id: noticeLine
                    anchors { left: parent.left; right: parent.right; top: liveLine.bottom }
                    height: rail.expanded && rail.shownNotice.length ? noticeColumn.implicitHeight + 8 : 0
                    clip: true
                    Column {
                        id: noticeColumn
                        x: 16
                        y: 4
                        width: parent.width - 32
                        spacing: 6
                        S.TText {
                            id: noticeText
                            width: parent.width
                            text: rail.shownNotice
                            role: "meta"; size: 12; ink: "sec"
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }
                        S.TButton {
                            visible: rail.noticeAction !== null
                            text: rail.noticeAction?.word ?? ""
                            variant: "subtle"
                            compact: true
                            onClicked: {
                                const a = rail.noticeAction;
                                rail.noticeText = "";
                                rail.noticeAction = null;
                                a?.run();
                            }
                        }
                    }
                }

                // On-demand sleek Stratum Search Well (opens on search click, Ctrl+P, or active filter; keeps folded search icon!)
                Item {
                    id: fieldBox
                    readonly property bool showExpanded: rail.expanded && rail.searchOpen
                    anchors { left: parent.left; leftMargin: rail.expanded ? 10 : Math.round((rail.compactWidth - 36) * 0.5); top: noticeLine.bottom; topMargin: fieldBox.showExpanded || !rail.expanded ? 6 : 0 }
                    width: rail.expanded ? parent.width - 20 : 36
                    Behavior on width {
                        NumberAnimation {
                            duration: S.DS.dur(220)
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: S.DS.easeArrive
                        }
                    }
                    height: fieldBox.showExpanded || !rail.expanded ? 32 : 0
                    opacity: fieldBox.showExpanded || !rail.expanded ? 1 : 0
                    visible: height > 0 || field.activeFocus
                    clip: true

                    S.MaterialSurface {
                        anchors.fill: parent
                        radius: S.DS.rControl
                        role: 0
                        fillColor: S.DS.washWell
                        edgeColor: "transparent"
                        opacity: fieldBox.showExpanded ? 1.0 : (foldedSearch.containsMouse ? 0.9 : 0.0)
                    }
                    S.TGlyph {
                        id: fieldGlyph
                        anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                        text: "search"
                        size: 15
                        ink: field.activeFocus ? "main" : "meta"
                    }
                    StyledTextInput {
                        id: field
                        anchors { left: fieldGlyph.right; leftMargin: 7; right: clearSearchBtn.visible ? clearSearchBtn.left : parent.right; rightMargin: clearSearchBtn.visible ? 4 : 10; verticalCenter: parent.verticalCenter }
                        font.pixelSize: 13
                        color: S.DS.inkMain
                        clip: true
                        visible: rail.expanded
                        Keys.onDownPressed: rail.highlightMove(1)
                        Keys.onUpPressed: rail.highlightMove(-1)
                        Keys.onReturnPressed: rail.openHighlighted()
                        Keys.onEnterPressed: rail.openHighlighted()
                        Keys.onTabPressed: { words.cursor = 0; words.forceActiveFocus(); }
                        Keys.onEscapePressed: rail.escapeSearch()
                    }
                    S.TText {
                        anchors { left: fieldGlyph.right; leftMargin: 7; verticalCenter: parent.verticalCenter }
                        visible: fieldBox.showExpanded && field.text.length === 0
                        text: "Search sessions…"
                        role: "meta"; size: 12; ink: "faint"
                    }
                    Item {
                        id: clearSearchBtn
                        visible: fieldBox.showExpanded && field.text.length > 0
                        anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                        width: 22; height: 22
                        S.TGlyph { anchors.centerIn: parent; text: "close"; size: 14; ink: clearMa.containsMouse ? "main" : "meta" }
                        MouseArea { id: clearMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { field.text = ""; field.forceActiveFocus(); } }
                    }
                    MouseArea {
                        id: foldedSearch
                        anchors.fill: parent
                        visible: !rail.expanded
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: rail.focusSearch()
                    }
                    S.TTooltip { text: "Search sessions (Ctrl+P)"; hovered: !rail.expanded && foldedSearch.containsMouse; below: true }
                }

                // Filter chips (shown only while searching or filtering — avoids shouting waiting counts in 3 places at once)
                Item {
                    id: words
                    property int cursor: -1
                    readonly property bool on: rail.expanded && (rail.searchOpen || rail.filtering)
                    readonly property var shownWords: rail.wordList
                    anchors { left: parent.left; right: parent.right; top: fieldBox.bottom; topMargin: 4 }
                    height: words.on && words.shownWords.length > 0 ? wordFlow.implicitHeight + 8 : 0
                    visible: height > 0
                    clip: true
                    onActiveFocusChanged: if (!activeFocus) words.cursor = -1
                    Keys.onPressed: e => {
                        const n = words.shownWords.length;
                        e.accepted = true;
                        if (e.key === Qt.Key_Tab || e.key === Qt.Key_Right) words.cursor = Math.min(n - 1, words.cursor + 1);
                        else if (e.key === Qt.Key_Backtab || e.key === Qt.Key_Left) {
                            if (words.cursor <= 0) field.forceActiveFocus();
                            else words.cursor--;
                        } else if (e.key === Qt.Key_Space) {
                            if (words.cursor >= 0 && words.cursor < n) rail.toggleWord(words.shownWords[words.cursor].key);
                        } else if (e.key === Qt.Key_Escape) rail.escapeSearch();
                        else if (e.key === Qt.Key_Down || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) list.forceActiveFocus();
                        else e.accepted = false;
                    }
                    Flow {
                        id: wordFlow
                        x: 10
                        y: 4
                        width: parent.width - 20
                        spacing: 6
                        Repeater {
                            model: words.shownWords
                            delegate: S.TFilterChip {
                                id: wordChip
                                required property var modelData
                                readonly property bool on: rail.wordOn(wordChip.modelData.key)
                                label: wordChip.modelData.key === "needs" && rail.counts.waiting > 0 ? `Needs you · ${rail.counts.waiting}`
                                    : wordChip.modelData.key === "running" && rail.counts.working > 0 ? `Working · ${rail.counts.working}`
                                    : wordChip.modelData.label
                                active: wordChip.on
                                clearable: wordChip.on
                                onClicked: rail.toggleWord(wordChip.modelData.key)
                                onCleared: rail.toggleWord(wordChip.modelData.key)
                            }
                        }
                    }
                }

                // folded: Stratum marks for live/ended sessions, waiting first
                Column {
                    anchors { left: parent.left; top: fieldBox.bottom; topMargin: 16 }
                    width: rail.compactWidth
                    opacity: rail.expanded ? 0 : 1
                    visible: opacity > 0
                    Behavior on opacity { NumberAnimation { duration: S.DS.dur(140) } }
                    Repeater {
                        model: rail.markGroups
                        delegate: Item {
                            id: mark
                            required property var modelData
                            readonly property bool isCurrent: (mark.modelData.ids ?? []).includes(rail.currentId)
                            width: rail.compactWidth
                            height: 36
                            S.MaterialSurface {
                                anchors.centerIn: parent
                                width: 38
                                height: 32
                                radius: S.DS.rControl
                                role: 1
                                fillColor: mark.isCurrent ? S.DS.washActive : S.DS.washSubtle
                                hovered: markArea.containsMouse
                                pressed: markArea.pressed
                                opacity: mark.isCurrent ? 1.0 : (markArea.containsMouse ? 0.95 : 0.0)
                                Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                            }
                            Spinner { anchors.centerIn: parent; visible: mark.modelData.state === "working"; implicitSize: 15 }
                            S.TGlyph { anchors.centerIn: parent; visible: mark.modelData.state === "waiting"; text: "front_hand"; filled: true; size: 15; ink: "accent" }
                            S.TText {
                                visible: mark.modelData.count > 1
                                anchors { left: parent.horizontalCenter; leftMargin: 11; verticalCenter: parent.verticalCenter }
                                text: String(mark.modelData.count)
                                role: "meta"; size: 12; tabular: true; ink: "faint"
                            }
                            S.TGlyph {
                                visible: mark.modelData.state === "ended"
                                anchors.centerIn: parent
                                text: ({ stopped: "stop", failed: "close", limited: "hourglass_empty", unread: "fiber_manual_record" })[mark.modelData.ended ?? ""] ?? "check"
                                filled: mark.modelData.ended === "stopped" || mark.modelData.ended === "unread"
                                size: mark.modelData.ended === "unread" ? 10 : 16
                                ink: mark.modelData.ended === "failed" ? "risk" : "faint"
                            }
                            MouseArea {
                                id: markArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    const ids = mark.modelData.ids ?? [mark.modelData.id];
                                    const idx = ids.indexOf(rail.currentId);
                                    const nextId = ids[(idx + 1) % ids.length] ?? mark.modelData.id;
                                    rail.act("select", nextId, null);
                                }
                            }
                            S.TTooltip { text: mark.modelData.title; hovered: markArea.containsMouse; below: true }
                        }
                    }
                }

                StyledListView {
                    id: list
                    anchors { left: parent.left; right: parent.right; top: words.bottom; topMargin: 4; bottom: waitingBar.top; bottomMargin: 6 }
                    clip: true
                    opacity: rail.expanded ? 1 : 0
                    visible: opacity > 0
                    enabled: rail.expanded
                    Behavior on opacity { NumberAnimation { duration: 140 } }
                    // kept by key: a refresh updates rows in place instead of rebuilding them
                    model: ScriptModel { values: rail.rows; objectProp: "key" }
                    spacing: 0
                    animateAppearance: false
                    popin: false
                    keyNavigationEnabled: false
                    // rows come and go in place: StyledListView's transitions have no animations here, and
                    // with them a removed row stayed drawn under the row that took its place
                    add: null
                    remove: null
                    addDisplaced: null
                    displaced: null
                    move: null
                    moveDisplaced: null
                    FastWheel { view: list }
                    Keys.onPressed: e => rail.key(e)
                    onActiveFocusChanged: if (!activeFocus && rail.openBy === "keys") rail.fold()
                    HoverHandler {
                        id: listHover
                        onHoveredChanged: if (!listHover.hovered) { rail.hoverStale = false; if (rail.openBy === "pointer") rail.fold(); }
                        onPointChanged: if (rail.hoverStale) rail.pointerMoved()
                    }
                    // the menu follows its row
                    onContentYChanged: rail.followCove()

                    delegate: Item {
                        id: row
                        required property var modelData
                        required property int index
                        // ScriptModel leaves a moved row's modelData as it was: the row at this index is
                        // read instead while its key matches
                        readonly property var d: {
                            const r = rail.rows[row.index];
                            return r && r.key === row.modelData.key ? r : row.modelData;
                        }
                        readonly property string type: row.d.type
                        readonly property bool isSession: row.type === "session" || row.type === "hit"
                        readonly property bool current: row.isSession && (row.d.placeholder === true || (rail.currentId.length > 0 && row.d.id === rail.currentId))
                        readonly property bool hovered: hov.hovered
                        readonly property bool cursor: list.activeFocus && rail.cursorKey === row.d.key && !row.isSession
                        readonly property bool renaming: rail.renamingKey.length > 0 && rail.renamingKey === row.d.key
                        readonly property bool arrived: row.d.arrived === true
                        readonly property bool keyFocus: list.activeFocus && rail.cursorKey === row.d.key
                        readonly property bool held: rail.menuOpen && rail.coveKey === row.d.key   // its menu shows
                        // opening in place, as a tool line opens: height, clip and fade on one value
                        property real progress: rail.openKey === row.d.key ? 1 : 0
                        Behavior on progress {
                            NumberAnimation {
                                duration: rail.openKey === row.d.key ? S.DS.dur(220) : S.DS.dur(160)
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: rail.openKey === row.d.key ? S.DS.easeArrive : S.DS.easeLeave
                            }
                        }
                        // a search hit, a Now row, a session with a detail line, or one at its usage limit: two lines
                        readonly property bool twoLines: row.type === "hit" || row.d.now === true || (row.type === "session" && (!!rail.detailOf(row.d) || (row.d.limit ?? "").length > 0))
                        readonly property real base: row.d.now === true ? 48
                            : row.type === "session" && (rail.detailOf(row.d) || (row.d.limit ?? "").length > 0) ? 48
                            : row.type === "more" && rail.firstFooter(row.d) ? 46
                            : row.type === "folder" && rail.afterRows(rail.rows[row.index - 1]) ? 46
                            : ({ label: 38, folder: 34, session: 32, hit: 52, more: 30, undo: 30, pause: 14 })[row.type]
                            ?? (part.item ? part.item.implicitHeight : 32)
                        // in and out with a fold: non-overshooting arrival & exit curves
                        readonly property string rowKey: row.d.key ?? ""
                        readonly property bool going: rail.leaving[row.rowKey] === true
                        property real grow: 1
                        property real stay: 1
                        NumberAnimation {
                            id: growIn
                            target: row; property: "grow"; from: 0; to: 1
                            duration: S.DS.dur(240)
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: S.DS.easeArrive
                        }
                        NumberAnimation {
                            id: shrink
                            target: row; property: "stay"; to: 0
                            duration: S.DS.dur(180)
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: S.DS.easeLeave
                        }
                        onGoingChanged: {
                            if (row.going) { shrink.restart(); return; }
                            shrink.stop();
                            row.stay = 1;
                        }
                        onRowKeyChanged: {
                            shrink.stop();
                            row.stay = 1;
                            growIn.stop();
                            row.grow = 1;
                            if (rail.grows(row.rowKey)) growIn.start();
                        }
                        readonly property real fold: Math.max(0, row.grow) * Math.max(0, row.stay)
                        opacity: Math.min(1, row.fold)
                        clip: row.fold < 1 || (row.progress > 0 && row.progress < 1)
                        width: ListView.view ? ListView.view.width : 0
                        height: (row.base + (part.item?.rowGrowth ?? part.item?.grownH ?? 0) * row.progress) * row.fold
                        onYChanged: if (row.held) rail.followCove()
                        onHeightChanged: if (row.held) rail.followCove()

                        HoverHandler { id: hov; onHoveredChanged: rail.hoverRow(row.d.key, hov.hovered) }

                        Rectangle {
                            visible: row.isSession || row.cursor || row.type === "more"
                            anchors { fill: parent; leftMargin: 10; rightMargin: 10; topMargin: row.type === "more" && rail.firstFooter(row.d) ? 19 : 1; bottomMargin: 1 }
                            radius: S.DS.rControl
                            color: row.current ? S.DS.washActive
                                : row.cursor && row.type !== "more" ? Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.16)
                                : (row.isSession || row.type === "more") && (row.hovered || row.held || (row.cursor && !rail.isFooter(row.d))) && !rail.dragging ? S.DS.washSubtle : "transparent"
                            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                        }
                        // Active session sand tick inset cleanly inside the active pill
                        Rectangle {
                            readonly property var span: part.item?.barSpan ?? null
                            visible: row.current
                            x: 14
                            y: span ? span[0] : 10
                            width: 2.5
                            height: span ? Math.max(14, span[1] - span[0]) : 16
                            radius: 1.25
                            color: S.DS.accent
                        }
                        // a session from elsewhere (the notch, a fork, another client): sand, fading to clear
                        Rectangle {
                            id: arrivalWash
                            visible: row.isSession
                            anchors { fill: parent; leftMargin: 10; rightMargin: 10; topMargin: 1; bottomMargin: 1 }
                            radius: S.DS.rControl
                            color: "transparent"
                            ColorAnimation on color {
                                id: washOut
                                running: false
                                from: ColorUtils.transparentize(S.DS.accent, 0.84)
                                to: ColorUtils.transparentize(S.DS.accent, 1)
                                duration: S.DS.dur(1200)
                                easing.type: Easing.OutCubic
                            }
                        }
                        onArrivedChanged: if (row.arrived) washOut.restart()
                        Component.onCompleted: {
                            if (row.arrived) washOut.restart();
                            if (rail.grows(row.rowKey)) growIn.start();
                        }

                        MouseArea {
                            id: area
                            property point at
                            property bool dragged: false
                            anchors.fill: parent
                            enabled: row.isSession || row.type === "folder" || row.type === "more"
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            preventStealing: true   // a drag here is a move or a reorder, not a flick
                            cursorShape: row.type === "more" || row.type === "folder" ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onPressed: m => {
                                area.at = Qt.point(m.x, m.y);
                                area.dragged = false;
                                dwell.stop();
                            }
                            onPositionChanged: m => {
                                if (!area.pressed || !(m.buttons & Qt.LeftButton)) return;
                                if (!area.dragged) {
                                    const far = Math.hypot(m.x - area.at.x, m.y - area.at.y);
                                    if (row.type === "session" && !row.d.placeholder && far >= 8) rail.beginDrag("move", row.d);
                                    else if (row.type === "folder" && row.d.canPin && far >= 6) rail.beginDrag("reorder", row.d);
                                    else return;
                                    area.dragged = true;
                                }
                                rail.dragTo(area, m.x, m.y);
                            }
                            onReleased: if (area.dragged) rail.endDrag()
                            onCanceled: if (area.dragged) { rail.dragging = false; targets.cancel(); }
                            onClicked: m => {
                                if (area.dragged || rail.shifting()) return;
                                if (!rail.compact) list.forceActiveFocus();
                                rail.cursorKey = row.d.key;
                                if (m.button === Qt.RightButton) {
                                    if ((row.isSession && !row.d.placeholder) || row.type === "folder") rail.openCove(row.d.key, "verbs", false, null, "rail");
                                    return;
                                }
                                rail.fold();
                                if (row.type === "folder") rail.toggleRows("fold", row.d.fkey, row.d);
                                else if (row.type === "more") rail.toggleRows("more", row.d.act, row.d);
                                else if (!row.d.placeholder) rail.chosen(row.d.session);
                            }
                            onDoubleClicked: m => {
                                if (m.button === Qt.LeftButton && row.isSession && !row.d.placeholder) rail.renameAsked(row.d);
                            }
                        }

                        Loader {
                            id: part
                            readonly property Item rowItem: row
                            anchors.fill: parent
                            sourceComponent: row.isSession ? (row.d.now === true ? nowPart : sessionPart) : row.type === "folder" ? folderPart : row.type === "label" ? labelPart
                                : row.type === "more" ? morePart : row.type === "undo" ? undoPart : row.type === "note" ? notePart : null
                        }

                        // the rename box, for a session or a heading
                        Loader {
                            readonly property string key: row.d.key
                            active: row.renaming
                            // over the row's own wash, its words where the row's title was and in its size
                            readonly property int textSize: row.type === "folder" ? (row.d.quiet ? 14 : 15) : (row.d.now || row.type === "hit") ? 15 : 14
                            anchors { left: parent.left; leftMargin: 8; right: parent.right; rightMargin: 8 }
                            y: row.type === "hit" || row.base > 40 ? 5 : (row.base - 26) / 2
                            height: 26
                            sourceComponent: renameBox
                        }
                    }
                }

                S.TText {
                    anchors { horizontalCenter: parent.horizontalCenter; top: words.bottom; topMargin: 36 }
                    visible: rail.rows.length === 0 && rail.expanded
                    text: field.text.length ? "Nothing matches."
                        : !rail.connected ? (rail.hostNote === "unreachable" ? "Service offline" : "Connecting…")
                        : rail.loaded ? "No sessions yet"
                        : "Looking…"
                    role: "meta"; size: 13; ink: "meta"
                }

                // Revived sticky bottom Ctrl+J waiting bar whenever any session needs input
                Item {
                    id: waitingBar
                    anchors { left: parent.left; right: parent.right; bottom: settingsFooter.top; leftMargin: 10; rightMargin: 10; bottomMargin: height > 0 ? 6 : 0 }
                    height: rail.expanded && rail.counts.waiting > 0 ? 36 : 0
                    visible: height > 0
                    clip: true

                    S.MaterialSurface {
                        anchors.fill: parent
                        radius: S.DS.rControl
                        role: 1
                        fillColor: Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, waitMa.containsMouse ? 0.18 : 0.12)
                        edgeColor: "transparent"
                        hovered: waitMa.containsMouse
                        pressed: waitMa.pressed
                    }
                    LiveDot {
                        x: 12
                        anchors.verticalCenter: parent.verticalCenter
                        breathing: true
                        quiet: false
                    }
                    S.TText {
                        anchors { left: parent.left; leftMargin: 28; right: waitKey.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                        text: `${rail.counts.waiting} need${rail.counts.waiting === 1 ? "s" : ""} you`
                        role: "row"; size: 13; wght: 560; ink: "accent"
                        elide: Text.ElideRight
                    }
                    S.TText {
                        id: waitKey
                        anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        text: "Ctrl+J"
                        role: "meta"; size: 11; tabular: true; ink: "meta"
                    }
                    MouseArea {
                        id: waitMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: rail.jumpWaiting()
                    }
                }

                // Quiet bottom Settings row (identical anchor to AssistantRail footer; opens PrefsSheet / Ctrl+,)
                Item {
                    id: settingsFooter
                    anchors { left: parent.left; bottom: parent.bottom; bottomMargin: 10 }
                    width: rail.expanded ? parent.width : rail.compactWidth
                    height: Math.round(34 * Math.max(1.0, S.DS.fontScale))

                    S.TRailRow {
                        anchors.fill: parent
                        text: "Settings"
                        icon: "tune"
                        active: false
                        folded: !rail.expanded
                        showTick: false
                        expandProgress: rail.expanded ? 1.0 : 0.0
                        onClicked: rail.prefsRequested()
                    }
                }
            }

            // target mode, over the list; the folders are taken once as it opens
            RailTargets {
                id: targets
                y: rail.embeddedHeader ? 0 : 44
                width: parent.width
                height: parent.height - (rail.embeddedHeader ? 0 : 44)
                folders: rail.targetFolders
                onChosen: fkey => {
                    const p = rail.carryPurpose, payload = rail.carryPayload;
                    rail.endTargets();
                    if (p === "drop") rail.act("startIn", { fkey: fkey, drop: payload }, null);
                    // the list keeps the keys after a move: Ctrl+Z, its undo, went to the box and undid typing instead
                    else if (p === "move") { rail.act("refile", { id: payload.id, fkey: fkey }, null); list.forceActiveFocus(); }
                    else if (p === "new") rail.act("new", fkey, null);
                }
                onAddFolder: path => {
                    rail.endTargets();
                    rail.act("addFolder", path, null);
                }
                onReordered: (path, index) => {
                    rail.endTargets();
                    rail.act("reorder", { path: path, index: index }, null);
                }
                onCancelled: rail.endTargets()
            }
        }
    }

    // ── the rows' parts ─────────────────────────────────────────────────────
    // A session or a search hit: the mark, the title, and the context word that gives way to
    // pin and ⋯ under the pointer or the keyboard's cursor. Opened, its last reply and one fact
    // line grow under the title.
    Component {
        id: sessionPart
        Item {
            id: sp
            readonly property Item r: parent ? parent.rowItem : null
            readonly property var d: sp.r ? sp.r.d : ({})
            readonly property bool hit: sp.d.type === "hit"
            readonly property bool twoLines: sp.r?.twoLines ?? false
            readonly property bool hover: !!sp.r && (sp.r.hovered || sp.r.keyFocus || sp.r.held) && !sp.d.placeholder && !sp.r.renaming && !rail.dragging
            readonly property real progress: sp.r ? sp.r.progress : 0
            readonly property bool opened: sp.progress > 0
            // open, the title shows whole (up to three lines): what it adds is part of the growth
            readonly property real lineH: fullTitle.lineCount > 0 ? fullTitle.implicitHeight / fullTitle.lineCount : 20
            readonly property real titleExtra: Math.max(0, fullTitle.implicitHeight - sp.lineH)
            readonly property real grownH: (grown.item ? grown.item.implicitHeight + 2 : 0) + sp.titleExtra
            // open, what it adds takes the second line's place
            readonly property var detail: sp.hit ? null : rail.detailOf(sp.d)
            // crisp 1-line truncated titles at rest (matches Arena 07_praxis_dune ~48px rhythm); expands on open
            readonly property real wrapExtra: 0
            // hover actions always replace the single top-right timestamp slot cleanly
            readonly property bool actsBelow: false
            readonly property real rowGrowth: Math.max(0, sp.grownH - (sp.detail ? 22 : 0))
            // the open-session bar: vertically centered 22px tick on 48px 2-line pills, 16px on 1-line rows
            readonly property var barSpan: sp.twoLines ? [13, 35] : [title.y + sp.lineH / 2 - 8, title.y + sp.lineH / 2 + 8]
            StyledText {
                id: fullTitle
                visible: false
                width: title.width
                text: title.text
                textFormat: Text.PlainText
                font: title.font
                wrapMode: Text.Wrap
                maximumLineCount: 3
            }
            // Permanent harness glyph on every row (never erased by Working or Needs you);
            // live status tints the glyph and shows a crisp pulse/amber indicator beside the timestamp.
            readonly property bool live: sp.d.state === "working" || sp.d.state === "waiting"
            readonly property bool done: !!sp.d.done && !sp.live
            Item {
                x: 24
                y: sp.twoLines && !sp.opened ? Math.round((48 - height) / 2) : title.y + (sp.lineH - height) / 2
                width: 14
                height: 14
                S.TGlyph {
                    anchors.centerIn: parent
                    visible: (sp.d.tool ?? "").length > 0 && !sp.done && !sp.detail?.stopped
                    text: H.glyph(sp.d.tool)
                    size: 14
                    color: sp.d.state === "waiting" ? H.warnInk
                         : sp.d.state === "working" ? S.DS.accent
                         : (sp.r?.current ?? false) ? S.DS.accent
                         : (sp.r?.hovered ?? false) ? S.DS.inkSec : S.DS.inkMeta
                }
                Rectangle {
                    anchors.centerIn: parent
                    visible: !(sp.d.tool ?? "").length && !sp.live && !sp.done && !sp.detail?.stopped
                    width: 5; height: 5; radius: 2.5
                    color: (sp.r?.current ?? false) ? S.DS.inkSec : Qt.rgba(1, 1, 1, 0.22)
                }
                Rectangle { anchors.centerIn: parent; visible: !!sp.detail?.stopped && !sp.live && !sp.done; width: 7; height: 7; radius: 1; color: S.DS.inkFaint }
                S.TGlyph {
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: -1
                    visible: sp.done
                    text: "check"
                    size: 14
                    ink: "main"
                }
                HoverHandler { id: markHover; enabled: sp.live || sp.done || (sp.d.tool ?? "").length > 0 }
                StyledToolTip {
                    text: sp.done ? "Finished while you were away"
                        : sp.live ? ({ working: `${H.name(sp.d.tool)} · Working`, waiting: `${H.name(sp.d.tool)} · Needs you` })[sp.d.state] ?? ""
                        : H.name(sp.d.tool)
                    extraVisibleCondition: markHover.hovered
                }
            }
            StyledText {
                id: title
                visible: !(sp.r?.renaming ?? false)
                x: 44
                y: sp.twoLines ? 7 : (32 - sp.lineH) / 2
                width: Math.max(60, sp.width - 44 - (sp.opened || sp.hover ? 42 + 18 + 10 : ageRow.visible ? ageRow.implicitWidth + 18 + 10 : 18))
                text: sp.hit ? `<font color="${S.DS.inkFaint}">${rail.marked(rail.shownTitle(sp.d.title), field.text)}</font>` : sp.opened ? rail.shownTitle(sp.d.title) : rail.trimCut(titleFit.elidedText)
                TextMetrics { id: titleFit; font: title.font; elide: Text.ElideRight; elideWidth: title.width - 1; text: rail.shownTitle(sp.d.title) }
                textFormat: sp.hit ? Text.StyledText : Text.PlainText
                font.family: S.DS.fontMain
                font.hintingPreference: Font.PreferNoHinting
                font.variableAxes: ({ "wght": (sp.r?.current ?? false) ? 540 : 440 })
                elide: Text.ElideRight
                wrapMode: sp.opened ? Text.Wrap : Text.NoWrap
                maximumLineCount: sp.opened ? 3 : 1
                font.pixelSize: sp.d.compact === true ? 13 : 14
                color: (sp.r?.current ?? false) ? S.DS.inkMain : (sp.r?.hovered ?? false) ? S.DS.inkMain : S.DS.inkSec
            }
            // Single clean right-edge slot on line 1: live status dot + quiet timestamp (or Limited), replaced by hover actions
            readonly property bool ageBelow: false
            readonly property bool limited: { const l = rail.hostLive[sp.d.id ?? ""]; return !!l && (!!l.limited || (l.continueAt ?? 0) > 0); }
            Row {
                id: ageRow
                visible: !sp.hover && !sp.opened && !(sp.r?.renaming ?? false) && (ageBelowText.text.length > 0 || sp.live)
                anchors { right: parent.right; rightMargin: 18 }
                y: title.y + (sp.lineH - height) / 2
                spacing: 5
                Item {
                    visible: sp.d.state === "working"
                    anchors.verticalCenter: parent.verticalCenter
                    width: 11; height: 11
                    Rectangle {
                        anchors.centerIn: parent
                        width: 11; height: 11; radius: 5.5
                        color: ColorUtils.transparentize(S.DS.accent, 0.72)
                    }
                    Rectangle {
                        anchors.centerIn: parent
                        width: 5; height: 5; radius: 2.5
                        color: S.DS.accent
                        SequentialAnimation on opacity {
                            running: sp.d.state === "working" && sp.visible && (rail.Window.window?.visible ?? true) && Appearance.agentsMoving
                            loops: Animation.Infinite
                            alwaysRunToEnd: true
                            NumberAnimation { to: 0.4; duration: 1300; easing.type: Easing.InOutSine }
                            NumberAnimation { to: 1.0; duration: 1300; easing.type: Easing.InOutSine }
                        }
                    }
                }
                Rectangle {
                    visible: sp.d.state === "waiting"
                    anchors.verticalCenter: parent.verticalCenter
                    width: 6; height: 6; radius: 3
                    color: H.warnInk
                }
                StyledText {
                    id: ageBelowText
                    anchors.verticalCenter: parent.verticalCenter
                    text: sp.limited && !sp.live ? "Limited" : rail.ageText(sp.d.age)
                    font.family: S.DS.fontMain
                    font.hintingPreference: Font.PreferNoHinting
                    font.variableAxes: ({ "wght": 400 })
                    font.features: ({ "tnum": 1 })
                    font.pixelSize: 12
                    color: sp.d.state === "waiting" ? H.warnInk : (sp.limited && !sp.live ? S.DS.accent : S.DS.inkFaint)
                }
            }
            // Line 2: single clean full-width metadata line (Folder · preview), never repeating the harness icon on the left
            Item {
                id: detailLine
                visible: !!sp.detail && sp.progress === 0
                x: 44
                y: title.y + sp.lineH + 2
                width: Math.max(0, sp.width - 44 - 18)
                height: detailText.implicitHeight
                readonly property bool isDiff: sp.detail?.n !== undefined
                readonly property string rawText: {
                    if (!sp.detail) return "";
                    const ctx = String(sp.d.context ?? "").trim();
                    const place = String(sp.d.place ?? "").trim();
                    const loc = place.length ? place : ctx;
                    if (detailLine.isDiff) {
                        const add = sp.detail.add ?? 0, del = sp.detail.del ?? 0;
                        const counts = (add > 0 ? `+${add}` : "") + (del > 0 ? `${add > 0 ? " " : ""}−${del}` : "");
                        return [loc, "Changed " + Voice.count(sp.detail.n ?? 0, "file"), counts].filter(x => x.length).join(" · ");
                    }
                    return [loc, String(sp.detail.text ?? "").trim()].filter(x => x.length).join(" · ");
                }
                StyledText {
                    id: detailText
                    width: detailLine.width
                    readonly property string shownPlain: rail.trimCut(detailFit.elidedText)
                    textFormat: sp.detail?.needs ? Text.StyledText : Text.PlainText
                    text: {
                        if (!sp.detail?.needs) return shownPlain;
                        const esc = s => s.replace(/&/g, "&amp;").replace(/</g, "&lt;");
                        const tag = sp.detail.text ?? "Needs you";
                        const idx = shownPlain.lastIndexOf(tag);
                        if (idx < 0) return `<font color="${H.warnInk}">${esc(shownPlain)}</font>`;
                        return `<font color="${S.DS.inkMeta}">${esc(shownPlain.slice(0, idx))}</font><font color="${H.warnInk}">${esc(shownPlain.slice(idx))}</font>`;
                    }
                    TextMetrics { id: detailFit; font: detailText.font; elide: Text.ElideRight; elideWidth: Math.max(0, detailText.width - 1); text: detailLine.rawText }
                    maximumLineCount: 1
                    elide: Text.ElideRight
                    font.family: S.DS.fontMain
                    font.hintingPreference: Font.PreferNoHinting
                    font.variableAxes: ({ "wght": sp.detail?.needs ? 520 : 400 })
                    font.features: detailLine.isDiff ? ({ "tnum": 1 }) : ({})
                    font.pixelSize: 12
                    color: S.DS.inkFaint
                }
            }
            // Context moved onto line 2 (Folder · preview) so line 1 keeps full title + timestamp only
            Item {
                id: context
                visible: false
                width: 0; height: 0
                readonly property bool limited: sp.limited
            }
            Item {
                id: who
                visible: false
                width: 0; height: 0
            }
            // a hit's snippet, or a compact row's usage limit ("Limit reached · back at 14:00")
            StyledText {
                id: snippet
                visible: sp.hit || (!sp.detail && (sp.d.limit ?? "").length > 0)
                anchors { left: parent.left; leftMargin: 44; right: parent.right; rightMargin: 18 + (sp.ageBelow ? ageBelowText.implicitWidth + 10 : 0); top: title.bottom; topMargin: 2 }
                textFormat: sp.hit ? Text.StyledText : Text.PlainText
                // its folder, then where the words matched when they are not in the title
                text: !sp.hit ? (sp.d.limit ?? "")
                    : (sp.d.snippet ?? "").length ? rail.markedSnippet(sp.d.snippet, field.text)
                    : String(rail.detailOf(Object.assign({}, sp.d, { type: "session" }))?.text ?? "").replace(/&/g, "&amp;").replace(/</g, "&lt;")
                font.family: S.DS.fontMain
                font.hintingPreference: Font.PreferNoHinting
                font.variableAxes: ({ "wght": 400 })
                elide: Text.ElideRight
                font.pixelSize: 12
                color: S.DS.inkFaint
            }
            Loader {
                id: acts
                active: sp.hover
                anchors { right: parent.right; rightMargin: 18 }
                y: sp.actsBelow ? detailLine.y + (detailLine.height - height) / 2 : title.y + (sp.lineH - height) / 2
                sourceComponent: Row {
                    spacing: 10
                    Repeater {
                        model: [{ glyph: "push_pin", tip: sp.d.pinned ? "Unpin" : "Pin", fill: sp.d.pinned === true, verb: "pin" },
                                { glyph: "more_horiz", tip: "More", fill: false, verb: "" }]
                        delegate: S.TGlyph {
                            required property var modelData
                            text: modelData.glyph
                            filled: modelData.fill
                            size: 16
                            ink: actArea.containsMouse ? "main" : "meta"
                            MouseArea {
                                id: actArea
                                anchors { fill: parent; margins: -4 }
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (rail.shifting()) return;
                                    if (modelData.verb.length) rail.act(modelData.verb, sp.d.id, sp.d);
                                    else rail.openCove(sp.d.key, "verbs", false, null, "rail");
                                }
                            }
                            S.TTooltip { text: modelData.tip; hovered: actArea.containsMouse }
                        }
                    }
                }
            }
            // the quiet lines under the title, built only while the row is open or folding
            Item {
                id: grownBox
                visible: sp.progress > 0
                x: 44
                y: (sp.twoLines ? 54 : 32) - 3 + sp.titleExtra
                width: sp.width - 44 - 18
                height: Math.max(0, (sp.grownH - sp.titleExtra) * sp.progress)
                clip: true
                Loader {
                    id: grown
                    width: parent.width
                    active: sp.progress > 0
                    opacity: sp.progress
                    sourceComponent: Column {
                        readonly property string reply: rail.replyOf(sp.d)
                        readonly property var fact: rail.factOf(sp.d)
                        width: grown.width
                        StyledText {
                            visible: parent.reply.length > 0
                            width: parent.width
                            text: parent.reply
                            textFormat: Text.PlainText
                            font.family: S.DS.fontMain
                            font.hintingPreference: Font.PreferNoHinting
                            font.variableAxes: ({ "wght": 400 })
                            font.pixelSize: 13
                            lineHeight: 1.2
                            color: S.DS.inkSec
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }
                        // a repo's diff: "4 files · +120 −14" in the add/del tones
                        Row {
                            readonly property var f: parent.fact
                            visible: !!f && f.n !== undefined
                            width: parent.width
                            clip: true
                            StyledText {
                                text: parent.f ? Voice.count(parent.f.n, "file") + (parent.f.add + parent.f.del > 0 ? " · " : "") : ""
                                font.family: S.DS.fontMain
                                font.hintingPreference: Font.PreferNoHinting
                                font.features: ({ "tnum": 1 })
                                font.variableAxes: ({ "wght": 400 })
                                font.pixelSize: 12
                                color: S.DS.inkMeta
                            }
                            StyledText {
                                visible: !!parent.f && parent.f.add > 0
                                text: `+${parent.f?.add ?? 0}`
                                font.family: S.DS.fontMain
                                font.hintingPreference: Font.PreferNoHinting
                                font.features: ({ "tnum": 1 })
                                font.variableAxes: ({ "wght": 450 })
                                font.pixelSize: 12
                                color: S.DS.accent
                            }
                            StyledText {
                                visible: !!parent.f && parent.f.del > 0
                                text: `${parent.f?.add > 0 ? " " : ""}−${parent.f?.del ?? 0}`
                                font.family: S.DS.fontMain
                                font.hintingPreference: Font.PreferNoHinting
                                font.features: ({ "tnum": 1 })
                                font.variableAxes: ({ "wght": 400 })
                                font.pixelSize: 12
                                color: S.DS.inkMeta
                            }
                        }
                        // "Made N files", or what it waits on in the attention tone
                        StyledText {
                            visible: !!parent.fact && parent.fact.text !== undefined
                            width: parent.width
                            text: parent.fact?.text ?? ""
                            textFormat: Text.PlainText
                            font.family: S.DS.fontMain
                            font.hintingPreference: Font.PreferNoHinting
                            font.variableAxes: ({ "wght": parent.fact?.needs ? 520 : 400 })
                            font.pixelSize: 12
                            color: parent.fact?.needs ? H.warnInk : S.DS.inkMeta
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }
    }

    // A Now row: the mark, the title in the main ink and how long (a timer in the numbers' face); under it the state
    // in words and what it is on (the step agent-host reads from the running session, in AgentRow's words; what it
    // asks; how a finished one ended); under that, while some of its helpers work, how many (from agent-host's marks).
    Component {
        id: nowPart
        Item {
            id: np
            readonly property Item r: parent ? parent.rowItem : null
            readonly property var d: np.r ? np.r.d : ({})
            readonly property bool hover: !!np.r && (np.r.hovered || np.r.keyFocus || np.r.held) && !np.r.renaming && !rail.dragging
            readonly property var info: rail.nowInfo[np.d.id ?? ""] ?? null
            readonly property string marks: np.info?.helpers ?? ""
            readonly property var step: np.info?.step ?? null
            readonly property string stateWord: np.d.state === "waiting" ? "Needs you" : np.d.state === "working" ? "Working"
                : ({ stopped: "Stopped", failed: "Failed", limited: "Limited", unread: "Unread" })[np.d.ended] ?? "Done"
            readonly property int helping: np.d.state === "working" && !(np.r?.current ?? false) ? np.marks.split("r").length - 1 : 0
            readonly property var barSpan: [13, 35]
            readonly property string onIt: {
                if (np.d.state === "waiting") { const p = (rail.hostLive[np.d.id]?.pending ?? [])[0]; return p ? rail.ask(p) : ""; }
                if (np.d.state === "working") {
                    if (np.helping > 0) return "";
                    if (!np.step || !(np.step.tool ?? "").length) return "Writing the answer";
                    const k = Words.kind(np.step);
                    return k === "run" && (np.step.desc ?? "").length ? np.step.desc : Words.doing(k, [np.step]);
                }
                const result = rail.resultOf(np.d);
                if (result.length && np.d.ended !== "stopped") return result;
                const f = rail.factOf(np.d);
                if (f && f.n !== undefined) return `Changed ${Voice.count(f.n, "file")}${f.add + f.del > 0 ? ` · +${f.add} −${f.del}` : ""}`;
                if (f && f.text !== undefined) return f.text;
                const said = rail.plainLine(String(np.d.session?.lastReply ?? "").split("\n").map(l => l.trim()).find(l => l.length && !/^#{1,6}\s/.test(l)) ?? "")
                    || rail.plainLine(rail.hostLive[np.d.id ?? ""]?.said);
                const wrote = rail.hostLive[np.d.id ?? ""]?.wrote ?? 0;
                // stopped with no closing words: how far its answer got, or that it had not begun one
                if (np.d.ended === "stopped" && !said.length) return wrote > 0 ? `${wrote} ${wrote === 1 ? "word" : "words"} in` : "Before it answered";
                return /^done\.?$/i.test(said) ? "" : said;
            }
            // Permanent harness glyph on Now rows (never erased by Working/Needs you), tinted by live state
            Item {
                x: 24
                y: Math.round((48 - height) / 2)
                width: 14
                height: 14
                S.TGlyph {
                    anchors.centerIn: parent
                    visible: (np.d.tool ?? "").length > 0
                    text: H.glyph(np.d.tool)
                    size: 14
                    color: np.d.state === "waiting" ? H.warnInk
                         : np.d.state === "working" ? S.DS.accent
                         : np.d.ended === "failed" ? S.DS.risk
                         : (np.r?.current ?? false) ? S.DS.accent
                         : S.DS.inkMeta
                }
                Spinner { anchors.centerIn: parent; visible: !(np.d.tool ?? "").length && np.d.state === "working"; implicitSize: 14 }
                S.TGlyph { anchors.centerIn: parent; visible: !(np.d.tool ?? "").length && np.d.state === "waiting"; text: "front_hand"; filled: true; size: 14; color: H.warnInk }
            }
            StyledText {
                id: title
                visible: !(np.r?.renaming ?? false)
                x: 44
                y: 7
                width: Math.max(60, np.width - 44 - 18 - (np.hover ? 52 : timer.width + 10))
                text: rail.trimCut(nowFit.elidedText)
                TextMetrics { id: nowFit; font: title.font; elide: Text.ElideRight; elideWidth: title.width - 1; text: rail.shownTitle(np.d.title) }
                elide: Text.ElideRight
                font.family: S.DS.fontMain
                font.hintingPreference: Font.PreferNoHinting
                font.pixelSize: 14
                font.variableAxes: ({ "wght": (np.r?.current ?? false) ? 540 : 480 })
                color: S.DS.inkMain
            }
            StyledText {
                id: timer
                visible: !np.hover
                anchors { right: parent.right; rightMargin: 18; baseline: title.baseline }
                width: Math.min(implicitWidth, Math.max(48, np.width - 44 - 18 - 10 - nowFull.advanceWidth))
                TextMetrics { id: nowFull; font: title.font; text: rail.shownTitle(np.d.title) }
                elide: Text.ElideRight
                horizontalAlignment: Text.AlignRight
                text: np.d.folder ?? ""
                font.family: S.DS.fontMain
                font.hintingPreference: Font.PreferNoHinting
                font.variableAxes: ({ "wght": 400 })
                font.pixelSize: 12
                color: S.DS.inkFaint
            }
            Row {
                id: stateLine
                x: 44
                y: title.y + title.implicitHeight + 2
                width: Math.max(0, np.width - 44 - 18 - (nowAgeRow.implicitWidth > 0 ? nowAgeRow.implicitWidth + 10 : 0))
                spacing: 0
                StyledText {
                    id: word
                    text: np.stateWord
                    font.family: S.DS.fontMain
                    font.hintingPreference: Font.PreferNoHinting
                    font.pixelSize: 12
                    font.variableAxes: ({ "wght": np.d.state === "waiting" ? 560 : 500 })
                    color: np.d.state === "waiting" ? H.warnInk : np.d.state === "working" ? S.DS.inkSec : S.DS.inkMeta
                }
                StyledText {
                    id: onItText
                    visible: np.onIt.length > 0
                    readonly property real room: Math.max(0, parent.width - word.implicitWidth - (helpers.visible ? helpers.implicitWidth : 0))
                    width: Math.min(implicitWidth, room)
                    text: rail.trimCut(onItFit.elidedText)
                    TextMetrics { id: onItFit; font: onItText.font; elide: Text.ElideRight; elideWidth: Math.max(0, onItText.room - 1); text: ` · ${np.onIt}` }
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    font.family: S.DS.fontMain
                    font.hintingPreference: Font.PreferNoHinting
                    font.variableAxes: ({ "wght": 400 })
                    font.pixelSize: 12
                    color: S.DS.inkFaint
                }
                StyledText {
                    id: helpers
                    visible: np.helping > 0
                    text: ` · ${np.helping} ${np.helping === 1 ? "helper" : "helpers"}`
                    font.family: S.DS.fontMain
                    font.hintingPreference: Font.PreferNoHinting
                    font.variableAxes: ({ "wght": 400 })
                    font.pixelSize: 12
                    color: S.DS.inkFaint
                }
            }
            Row {
                id: nowAgeRow
                anchors { right: parent.right; rightMargin: 18 }
                y: stateLine.y + (stateLine.height - height) / 2
                spacing: 5
                Rectangle {
                    visible: np.d.state === "waiting" || np.d.state === "working"
                    anchors.verticalCenter: parent.verticalCenter
                    width: 6; height: 6; radius: 3
                    color: np.d.state === "waiting" ? H.warnInk : S.DS.accent
                }
                StyledText {
                    id: nowAge
                    anchors.verticalCenter: parent.verticalCenter
                    text: rail.ageText(np.d.age)
                    font.family: S.DS.fontMain
                    font.hintingPreference: Font.PreferNoHinting
                    font.variableAxes: ({ "wght": 400 })
                    font.features: ({ "tnum": 1 })
                    font.pixelSize: 12
                    color: np.d.state === "waiting" ? H.warnInk : S.DS.inkFaint
                }
            }
            Loader {
                active: np.hover
                anchors { right: parent.right; rightMargin: 18; verticalCenter: title.verticalCenter }
                sourceComponent: Row {
                    spacing: 10
                    Repeater {
                        model: [{ glyph: "push_pin", tip: np.d.pinned ? "Unpin" : "Pin", fill: np.d.pinned === true, verb: "pin" }, { glyph: "more_horiz", tip: "More", fill: false, verb: "" }]
                        delegate: S.TGlyph {
                            required property var modelData
                            text: modelData.glyph
                            filled: modelData.fill
                            size: 16
                            ink: nowAct.containsMouse ? "main" : "meta"
                            MouseArea {
                                id: nowAct
                                anchors { fill: parent; margins: -4 }
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: { if (rail.shifting()) return; if (modelData.verb.length) rail.act(modelData.verb, np.d.id, np.d); else rail.openCove(np.d.key, "verbs", false, null, "rail"); }
                            }
                            S.TTooltip { text: modelData.tip; hovered: nowAct.containsMouse }
                        }
                    }
                }
            }
        }
    }

    // A folder: a folder glyph in the marks' column (open while its rows show), the name on the titles' edge
    // ("here" a step up), where it lives when two share a name, the count when folded, the live mark; add and ⋯
    // under the pointer. The glyph and the step in keep it apart from the section labels above it.
    Component {
        id: folderPart
        Item {
            id: fp
            readonly property Item r: parent ? parent.rowItem : null
            readonly property var d: fp.r ? fp.r.d : ({})
            readonly property bool hover: !!fp.r && (fp.r.hovered || fp.r.cursor || fp.r.held) && !fp.r.renaming && !rail.dragging
            readonly property var live: fp.d.live ?? ({})
            readonly property bool lit: (fp.live.waiting ?? 0) + (fp.live.working ?? 0) + (fp.live.terminals ?? 0) + (fp.live.graphis ?? 0) + (fp.live.files ?? 0) > 0
            readonly property real tail: fp.hover
                ? icons.width + 18 + 10 + (mark.item ? mark.width + 10 : 0)
                : fp.lit
                    ? 18 + (mark.item ? mark.width + 10 : 0)
                    : (folderAge.visible ? 38 + folderAge.implicitWidth + 10 : 38)
            readonly property bool counted: !!fp.d.collapsed && (fp.d.count ?? 0) > 0
            S.TGlyph {
                visible: !(fp.r?.renaming ?? false)
                x: 24
                width: 14
                anchors.verticalCenter: nameRow.verticalCenter
                text: fp.d.collapsed ? "folder" : "folder_open"
                size: 15
                ink: fp.hover ? "main" : fp.d.quiet || fp.d.empty ? "faint" : "meta"
            }
            Row {
                id: nameRow
                visible: !(fp.r?.renaming ?? false)
                x: 44
                anchors { bottom: parent.bottom; bottomMargin: 8 }
                spacing: 7
                StyledText {
                    id: nameText
                    width: Math.min(implicitWidth, Math.max(40, fp.width - 44 - fp.tail - (suffix.visible ? suffix.implicitWidth + 7 : 0) - (count.visible ? count.implicitWidth + 7 : 0)))
                    text: fp.d.name ?? ""
                    textFormat: Text.PlainText
                    font.family: S.DS.fontMain
                    font.hintingPreference: Font.PreferNoHinting
                    elide: Text.ElideRight
                    // a folder heads its sessions a step under their titles: calibrated weight says "group"
                    font.pixelSize: 13
                    font.variableAxes: ({ "wght": 500 })
                    color: fp.hover ? S.DS.inkMain : fp.d.quiet || fp.d.empty ? S.DS.inkFaint : S.DS.inkMeta
                }
                StyledText {
                    id: suffix
                    anchors.baseline: nameText.baseline
                    visible: (fp.d.suffix ?? "").length > 0
                    text: fp.d.suffix ?? ""
                    font.family: S.DS.fontMain
                    font.hintingPreference: Font.PreferNoHinting
                    font.variableAxes: ({ "wght": 400 })
                    font.pixelSize: 12
                    color: S.DS.inkFaint
                }
                StyledText {
                    id: count
                    anchors.baseline: nameText.baseline
                    visible: fp.counted
                    text: String(fp.d.count ?? "")
                    font.family: S.DS.fontMain
                    font.hintingPreference: Font.PreferNoHinting
                    font.variableAxes: ({ "wght": 450 })
                    font.features: ({ "tnum": 1 })
                    font.pixelSize: 12
                    color: S.DS.inkFaint
                }
            }
            // closed: its newest session's age and a chevron, so the folder says how fresh it is and that it opens
            StyledText {
                id: folderAge
                visible: !!fp.d.collapsed && !fp.hover && !fp.lit && (fp.d.age ?? "").length > 0
                anchors { right: parent.right; rightMargin: 38; verticalCenter: nameRow.verticalCenter }
                text: fp.d.age ?? ""
                font.family: S.DS.fontMain
                font.hintingPreference: Font.PreferNoHinting
                font.variableAxes: ({ "wght": 400 })
                font.features: ({ "tnum": 1 })
                font.pixelSize: 12
                color: S.DS.inkFaint
            }
            S.TGlyph {
                visible: !fp.hover && !fp.lit
                anchors { right: parent.right; rightMargin: 18; verticalCenter: nameRow.verticalCenter }
                text: fp.d.collapsed ? "chevron_right" : "expand_more"
                size: 15
                ink: "faint"
            }
            Loader {
                id: mark
                active: fp.lit
                anchors { right: parent.right; rightMargin: fp.hover ? icons.width + 18 + 10 : 18; verticalCenter: nameRow.verticalCenter }
                sourceComponent: Row {
                    spacing: 10
                    Repeater {
                        model: [["terminal", fp.live.terminals ?? 0], ["code", fp.live.graphis ?? 0], ["folder", fp.live.files ?? 0]].filter(p => p[1] > 0)
                        delegate: Row {
                            id: livePart
                            required property var modelData
                            spacing: 3
                            S.TGlyph {
                                anchors.verticalCenter: parent.verticalCenter
                                text: livePart.modelData[0]
                                size: 14
                                ink: "meta"
                            }
                            StyledText {
                                visible: livePart.modelData[1] > 1
                                anchors.verticalCenter: parent.verticalCenter
                                text: String(livePart.modelData[1])
                                font.family: S.DS.fontMain
                                font.hintingPreference: Font.PreferNoHinting
                                font.variableAxes: ({ "wght": 450 })
                                font.features: ({ "tnum": 1 })
                                font.pixelSize: 12
                                color: S.DS.inkMeta
                            }
                        }
                    }
                }
                MouseArea {
                    anchors { fill: parent; margins: -4 }
                    cursorShape: Qt.PointingHandCursor
                    onClicked: rail.markClicked(fp.d)
                }
            }
            Loader {
                id: icons
                active: fp.hover
                anchors { right: parent.right; rightMargin: 18; verticalCenter: nameRow.verticalCenter }
                sourceComponent: Row {
                    spacing: 10
                    Repeater {
                        model: [{ glyph: "edit_square", tip: `New session in ${fp.d.name}`, verb: "new", show: fp.d.canStart === true },
                                { glyph: "more_horiz", tip: "More", verb: "", show: true }].filter(x => x.show)
                        delegate: S.TGlyph {
                            required property var modelData
                            text: modelData.glyph
                            size: 16
                            ink: iconArea.containsMouse ? "main" : "meta"
                            MouseArea {
                                id: iconArea
                                anchors { fill: parent; margins: -4 }
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (modelData.verb.length) rail.act(modelData.verb, fp.d.fkey, fp.d);
                                    else rail.openCove(fp.d.key, "verbs", false, null, "rail");
                                }
                            }
                            S.TTooltip { text: modelData.tip; hovered: iconArea.containsMouse }
                        }
                    }
                }
            }
        }
    }

    // Pinned / Recent / Folders / Sessions / In transcripts: Files' section label; "Folders" adds one
    Component {
        id: labelPart
        Item {
            id: lp
            readonly property Item r: parent ? parent.rowItem : null
            readonly property var d: lp.r ? lp.r.d : ({})
            Row {
                id: labelText
                anchors { left: parent.left; leftMargin: 20; bottom: parent.bottom; bottomMargin: 4 }
                spacing: 8
                // the list's own structure (Now, Pinned, Folders): small and quiet, so the places and the live rows
                // under them carry the weight
                StyledText {
                    text: lp.d.text ?? ""
                    font.family: S.DS.fontMain
                    font.hintingPreference: Font.PreferNoHinting
                    font.pixelSize: 12
                    font.variableAxes: ({ "wght": 520 })
                    font.letterSpacing: 0.2
                    color: S.DS.inkFaint
                }
                StyledText {
                    visible: (lp.d.count ?? 0) > 0
                    text: String(lp.d.count ?? "")
                    font.family: S.DS.fontMain
                    font.hintingPreference: Font.PreferNoHinting
                    font.variableAxes: ({ "wght": 450 })
                    font.features: ({ "tnum": 1 })
                    font.pixelSize: 12
                    color: S.DS.inkFaint
                }
            }
            // always there: shown on hover only, it came and went between pictures of the same list
            S.TGlyph {
                visible: lp.d.key === "l:Folders" && rail.shellUp
                anchors { right: parent.right; rightMargin: 18; verticalCenter: labelText.verticalCenter }
                text: "add"
                size: 16
                ink: addArea.containsMouse ? "main" : "meta"
                MouseArea { id: addArea; anchors { fill: parent; margins: -4 } hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: rail.act("pickFolder", "", lp.d) }
                S.TTooltip { text: "Add a folder (also pins in Pinax)"; hovered: addArea.containsMouse }
            }
        }
    }

    // "Show N more", "Start a session here", "Older folders N", "Hidden N", "Archived N"
    Component {
        id: morePart
        Item {
            id: mp
            readonly property Item r: parent ? parent.rowItem : null
            readonly property var d: mp.r?.d ?? ({})
            readonly property bool first: rail.firstFooter(mp.d)
            readonly property bool more: String(mp.d.act ?? "").startsWith("more:")
            readonly property string glyph: String(mp.d.act ?? "").startsWith("start:") ? "add"
                : mp.d.open ? "expand_more" : "chevron_right"
            // the footers (Older folders, Hidden, Archived) read as the list's own words, as the section words do:
            // with a glyph in the marks' column they read as one more folder
            readonly property bool foot: rail.isFooter(mp.d)
            // a fold at the list's foot (Older folders, Snoozed, Archived) says it opens, and whether it is open
            S.TGlyph {
                visible: mp.foot
                anchors { right: parent.right; rightMargin: 18; verticalCenter: moreText.verticalCenter }
                text: mp.d.open ? "expand_more" : "chevron_right"
                size: 15
                ink: mp.r?.hovered ?? false ? "main" : "faint"
            }
            S.TGlyph {
                visible: !mp.more && !mp.foot
                x: 24
                width: 14
                anchors.verticalCenter: moreText.verticalCenter
                text: mp.glyph
                size: 15
                ink: mp.r?.hovered ?? false ? "main" : "meta"
            }
            StyledText {
                id: moreText
                anchors { left: parent.left; leftMargin: mp.foot ? 20 : 44; bottom: parent.bottom; bottomMargin: 7 }
                text: mp.d.text ?? ""
                font.family: S.DS.fontMain
                font.hintingPreference: Font.PreferNoHinting
                font.pixelSize: mp.foot ? 12 : 13
                font.variableAxes: ({ "wght": mp.foot ? 520 : 440 })
                font.letterSpacing: mp.foot ? 0.2 : 0
                color: mp.r?.hovered ?? false ? S.DS.inkMain : mp.foot ? S.DS.inkFaint : mp.more ? S.DS.inkMeta : S.DS.inkSec
            }
            // a footer's count, as a folded folder's
            StyledText {
                visible: (mp.d.count ?? 0) > 0
                anchors { left: moreText.right; leftMargin: 7; baseline: moreText.baseline }
                text: String(mp.d.count ?? "")
                font.family: S.DS.fontMain
                font.hintingPreference: Font.PreferNoHinting
                font.variableAxes: ({ "wght": 450 })
                font.features: ({ "tnum": 1 })
                font.pixelSize: 12
                color: S.DS.inkFaint
            }
        }
    }

    // a delete waiting out its minute
    Component {
        id: undoPart
        Item {
            id: up
            readonly property Item r: parent ? parent.rowItem : null
            readonly property var d: up.r ? up.r.d : ({})
            StyledText {
                anchors { left: parent.left; leftMargin: 44; right: undoButton.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                text: `Deleted · ${up.d.title ?? ""}`
                font.family: S.DS.fontMain
                font.hintingPreference: Font.PreferNoHinting
                font.variableAxes: ({ "wght": 440 })
                font.pixelSize: 13
                color: S.DS.inkFaint
                elide: Text.ElideRight
            }
            S.TButton {
                id: undoButton
                anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                text: "Undo"
                variant: "subtle"
                compact: true
                onClicked: rail.act("undo", up.d.id, up.d)
            }
        }
    }

    // one line of plain words: the empty rail, or a filter that matched nothing
    Component {
        id: notePart
        Item {
            readonly property Item r: parent ? parent.rowItem : null
            implicitHeight: noteText.implicitHeight + 16
            StyledText {
                id: noteText
                x: 20
                y: 8
                width: parent.width - 38
                text: parent.r?.d?.text ?? ""
                font.family: S.DS.fontMain
                font.hintingPreference: Font.PreferNoHinting
                font.variableAxes: ({ "wght": 440 })
                font.pixelSize: 13
                color: S.DS.inkMeta
                wrapMode: Text.Wrap
            }
        }
    }

    Component {
        id: renameBox
        Rectangle {
            radius: S.DS.rControl
            color: S.DS.washWell
            StyledTextInput {
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 36; rightMargin: 10 }
                font.family: S.DS.fontMain
                font.hintingPreference: Font.PreferNoHinting
                font.pixelSize: parent.parent?.textSize ?? 14
                color: S.DS.inkMain
                selectionColor: ColorUtils.transparentize(S.DS.accent, 0.55)
                selectedTextColor: S.DS.inkMain
                clip: true
                // a box rebuilt in the middle of typing gets what was typed back, the caret after it
                Component.onCompleted: {
                    text = rail.renamingText;
                    if (rail.renameFresh) selectAll(); else cursorPosition = text.length;
                    rail.renameFresh = false;
                    forceActiveFocus();
                }
                onTextEdited: rail.renamingText = text
                Keys.onReturnPressed: rail.commitRename()
                Keys.onEnterPressed: rail.commitRename()
                Keys.onEscapePressed: { rail.renamingKey = ""; list.forceActiveFocus(); }
                onActiveFocusChanged: {
                    rail.renameFocused = activeFocus;
                    if (!activeFocus) renameBlur.restart();
                }
            }
        }
    }
}
