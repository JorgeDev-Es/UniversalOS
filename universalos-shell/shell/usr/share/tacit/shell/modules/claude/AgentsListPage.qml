import QtQuick
import Quickshell
import qs.modules.stratum as S

/**
 * The trail's first level: what needs you (failures; a workflow with more than two failures is one
 * row), what runs (on one soft ground: the page's focal point), and what finished in this session, newest
 * first: the newest five on one quiet line each, the rest behind "Show all N". Rows keep the order they had
 * when you arrived: what finishes while you look updates in place and settles into Done when you
 * come back, so a row never slides away from the pointer.
 */
PanelPage {
    id: lp
    bodyHeight: col.implicitHeight

    readonly property var p: lp.pane
    readonly property string home: Quickshell.env("HOME") ?? ""
    // the session list's label style: small and quiet over what it heads
    readonly property color labelInk: S.DS.inkMeta

    // ids by section, taken when the page is drawn fresh and kept while you are on it
    function orderNow() {
        // agent-host works the order out with each reply (agents_order); an older host does not
        if (lp.p.info?.order) return lp.p.info.order;
        const needs = [], running = [], done = [];
        for (const sw of lp.p.swarms ?? []) {
            const hasAttn = (sw.attention ?? []).length > 0;
            if (sw.state === "running") {
                if (hasAttn) needs.push(`swarm_attn:${sw.swarm}`);
                running.push(`swarm:${sw.swarm}`);
            } else if (sw.state === "failed" || hasAttn) {
                needs.push(`swarm:${sw.swarm}`);
            } else if (sw.state === "waiting") {
                running.push(`swarm:${sw.swarm}`);
            } else {
                done.push(`swarm:${sw.swarm}`);
            }
        }
        for (const r of lp.p.runs) {
            const failed = (r.agents ?? []).filter(m => m.state === "failed");
            if (failed.length > 2) needs.push(`fails:${r.run}`);
            else for (const m of failed) needs.push(`agent:${m.agent}`);
            (r.state === "running" ? running : done).push(`run:${r.run}`);
        }
        for (const a of lp.p.tree.roots) {
            if (a.state === "failed") needs.push(`agent:${a.agent}`);
            else (lp.p.tree.busy[a.agent] ? running : done).push(`agent:${a.agent}`);
        }
        for (const s of lp.p.shells) (s.state === "running" ? running : done).push(`shell:${s.task ?? s.call}`);
        const at = k => { const [t, id] = [k.split(":")[0], k.slice(k.indexOf(":") + 1)];
            const x = t === "run" ? lp.p.runs.find(r => r.run === id) : t === "swarm" ? (lp.p.swarms ?? []).find(s => s.swarm === id) : t === "agent" ? lp.p.findAgent(lp.p.info, id) : null;
            return x ? (x.ended || x.started || 0) : 0; };
        done.sort((a, b) => at(b) - at(a));
        return { needs: needs, running: running, done: done };
    }
    // taken once the session's agents have been read, not before
    property var order: null
    function take() { lp.entry.order = lp.orderNow(); lp.order = lp.entry.order; }
    function begin() { if (lp.entry.order) lp.order = lp.entry.order; else if (lp.p.loaded) lp.take(); lp.came = lp.entry.came ?? ""; lp.cursorKey = lp.entry.f.cursor ?? ""; }
    Connections { target: lp.p; function onLoadedChanged() { if (lp.p.loaded && !lp.order && lp.entry.k) lp.take(); } }
    // what failed, started or finished after you arrived joins its section and is kept there: one that started
    // while you looked and then finished was in neither the kept order nor the running ones, and its row went
    readonly property var fresh: {
        const o = lp.order; if (!o) return { needs: [], running: [], done: [], stopped: [] };
        const seen = new Set([...o.needs, ...o.running, ...(o.finished ?? o.done ?? []), ...(o.stopped ?? [])]);
        const n = lp.orderNow();
        return { needs: n.needs.filter(k => !seen.has(k)), running: n.running.filter(k => !seen.has(k)),
                 done: (n.finished ?? n.done).filter(k => !seen.has(k)),
                 stopped: (n.stopped ?? []).filter(k => !seen.has(k)) };
    }
    onFreshChanged: {
        const o = lp.order, f = lp.fresh;
        if (!o || !(f.needs.length || f.running.length || f.done.length || f.stopped.length)) return;
        const done = f.done.concat(o.finished ?? o.done ?? []);
        const stopped = f.stopped.concat(o.stopped ?? []);
        lp.entry.order = { needs: o.needs.concat(f.needs), running: o.running.concat(f.running), done: done, finished: done, stopped: stopped };
        lp.order = lp.entry.order;
    }
    readonly property int settled: {
        const o = lp.order; if (!o) return 0;
        return o.running.filter(k => { const s = lp.stateOf(k); return s && s !== "running"; }).length;
    }
    function stateOf(k) {
        const t = k.split(":")[0], id = k.slice(k.indexOf(":") + 1);
        if (t === "run") return lp.p.runs.find(r => r.run === id)?.state ?? "";
        if (t === "swarm") return (lp.p.swarms ?? []).find(s => s.swarm === id)?.state ?? "";
        if (t === "swarm_attn") return ((lp.p.swarms ?? []).find(s => s.swarm === id)?.attention ?? []).length ? "failed" : "";
        if (t === "agent") return lp.p.findAgent(lp.p.info, id)?.state ?? "";
        if (t === "shell") return lp.p.shells.find(s => (s.task ?? s.call) === id)?.state ?? "";
        return "failed";
    }
    // the kept order, without rows whose item is gone (a background command that ended folds into the count below)
    function here(keys) { return keys.filter(k => k.startsWith("fails:") || lp.stateOf(k) !== ""); }
    readonly property var needsKeys: lp.here([...(lp.order?.needs ?? []), ...lp.fresh.needs])
    readonly property var runningKeys: lp.here([...(lp.order?.running ?? []), ...lp.fresh.running])
    readonly property var doneAll: lp.order ? lp.here([...lp.fresh.done, ...(lp.order.finished ?? lp.order.done ?? [])]) : []
    // stopped helpers (agent-host keeps them apart) come first under Done, in the rows' full type
    readonly property var stoppedKeys: lp.order ? lp.here([...lp.fresh.stopped, ...(lp.order.stopped ?? [])]) : []
    readonly property var doneShown: {
        if (!lp.order) return [];
        const all = [...lp.fresh.done, ...(lp.order.finished ?? lp.order.done ?? [])].filter(k => k.startsWith("fails:") || lp.stateOf(k) !== "");
        return lp.entry.f.allDone ? all : all.slice(0, 5);
    }
    // a Repeater gets a new list only when its keys change: the same keys in a new array rebuilt every row each time
    // the agents reported (every 2 s while helpers run, about a second of the drawing thread with long chats open)
    function same(a, b) { return a.length === b.length && a.every((k, i) => k === b[i]); }
    property var needsNow: []
    property var runningNow: []
    property var stoppedNow: []
    property var doneNow: []
    onNeedsKeysChanged: if (!lp.same(lp.needsNow, lp.needsKeys)) lp.needsNow = lp.needsKeys
    onRunningKeysChanged: if (!lp.same(lp.runningNow, lp.runningKeys)) lp.runningNow = lp.runningKeys
    onStoppedKeysChanged: if (!lp.same(lp.stoppedNow, lp.stoppedKeys)) lp.stoppedNow = lp.stoppedKeys
    onDoneShownChanged: if (!lp.same(lp.doneNow, lp.doneShown)) lp.doneNow = lp.doneShown
    Component.onCompleted: { lp.needsNow = lp.needsKeys; lp.runningNow = lp.runningKeys; lp.stoppedNow = lp.stoppedKeys; lp.doneNow = lp.doneShown; }
    // the rows the keys move through, in order
    readonly property var navList: {
        if (!lp.order) return [];
        const keep = ks => ks.filter(k => k.startsWith("fails:") || lp.stateOf(k) !== "");
        return [...keep([...lp.order.needs, ...lp.fresh.needs]), ...keep([...lp.order.running, ...lp.fresh.running]), ...keep([...lp.fresh.stopped, ...(lp.order.stopped ?? [])]), ...lp.doneShown];
    }
    function navKey(k) {
        const n = lp.navList.length;
        if (!n) return false;
        const at = lp.navList.indexOf(lp.entry.f.cursor ?? "");
        if (k === Qt.Key_Down || k === Qt.Key_Up) { lp.entry.f.cursor = lp.navList[Math.max(0, Math.min(n - 1, at < 0 ? 0 : at + (k === Qt.Key_Down ? 1 : -1)))]; lp.cursorChanged(); return true; }
        if ((k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Right) && at >= 0) { lp.openKey(lp.navList[at]); return true; }
        return false;
    }
    signal cursorChanged()
    property string cursorKey: ""
    onCursorChanged: lp.cursorKey = lp.entry.f.cursor ?? ""
    function openKey(k) {
        const t = k.split(":")[0], id = k.slice(k.indexOf(":") + 1);
        if (t === "run") lp.p.openRun(id);
        else if (t === "swarm" || t === "swarm_attn") lp.p.openSwarm(id);
        else if (t === "agent") lp.p.openAgent(id);
        else if (t === "fails") lp.p.openRunFailed(id);
    }
    // the row you came back from wears the wash a moment
    property string came: ""
    Timer { running: lp.came.length > 0; interval: 1600; onTriggered: lp.came = "" }

    component Entry: Item {
        id: en
        property string k: ""
        property bool compact: false
        property int titleSize: 15
        property int titleWeight: Font.Medium
        property int lineSize: 13
        readonly property string t: en.k.split(":")[0]
        readonly property string id: en.k.slice(en.k.indexOf(":") + 1)
        readonly property var run: en.t === "run" || en.t === "fails" ? lp.p.runs.find(r => r.run === en.id) ?? null : null
        readonly property var swarm: en.t === "swarm" || en.t === "swarm_attn" ? (lp.p.swarms ?? []).find(s => s.swarm === en.id) ?? null : null
        readonly property var agent: en.t === "agent" ? lp.p.findAgent(lp.p.info, en.id) : null
        readonly property var shell: en.t === "shell" ? lp.p.shells.find(s => (s.task ?? s.call) === en.id) ?? null : null
        readonly property var members: en.run?.agents ?? []
        readonly property var swarmWorkers: (en.swarm?.agents ?? []).filter(m => m.role !== "coordinator" && !m.roleWorker && m.swarmStatus !== "killed")
        readonly property string stops: en.shell ? lp.p.stopShows(en.shell) : ""
        width: parent ? parent.width : 0
        height: row.implicitHeight
        PanelRow {
            id: row
            anchors { left: parent.left; right: stopPill.visible ? stopPill.left : parent.right; rightMargin: stopPill.visible ? 10 : 0 }
            // the session list's inks: the second line and the time a step under the name
            lineInk: row.tone === "bad" ? S.DS.risk : S.DS.inkMeta
            metaInk: S.DS.inkFaint
            metaSize: 13
            metaTabular: false
            mark: en.t === "fails" || en.t === "swarm_attn" ? "failed" : (en.swarm?.state ?? en.run?.state ?? en.agent?.state ?? en.shell?.state ?? "done")
            glyph: en.t === "shell" ? "terminal"
                 : en.t === "swarm" ? "hub"
                 : en.t === "run" ? "stacks"
                 : ""
            title: en.t === "fails" ? `${en.members.filter(m => m.state === "failed").length} agents failed`
                 : en.t === "swarm_attn" ? ((en.swarm?.attention ?? [])[0]?.title || "Swarm needs attention")
                 : en.swarm ? (en.swarm.title || "Swarm")
                 : en.run ? lp.p.runName(en.run) : en.agent ? (en.agent.description || en.agent.label || "Agent") : (en.shell?.desc || en.shell?.command || "")
            line: {
                if (en.t === "fails") return `in ${lp.p.runName(en.run)}`;
                if (en.t === "swarm_attn") {
                    const n = (en.swarm?.attention ?? []).length;
                    return n > 1 ? `in ${en.swarm?.title || "Swarm"} · +${n - 1} more` : `in ${en.swarm?.title || "Swarm"}`;
                }
                if (en.swarm) {
                    const c = en.swarm.counts ?? {};
                    const attn = (en.swarm.attention ?? [])[0];
                    const active = en.swarmWorkers.find(m => m.state === "running" && (m.activity ?? "").length > 0);
                    const posts = en.swarm.postCount ?? 0;
                    const parts = [];
                    if (en.swarm.state === "failed" && attn?.title) parts.push(attn.title);
                    if (en.swarm.state === "running" && (c.working ?? 0) > 0) parts.push(`${c.working} working`);
                    if ((c.done ?? 0) > 0 && (c.total ?? 0) > 0) parts.push(`${c.done} of ${c.total} done`);
                    else if ((c.total ?? 0) > 0) parts.push(`${c.total} ${c.total === 1 ? "member" : "members"}`);
                    if (posts > 0) parts.push(`${posts} ${posts === 1 ? "post" : "posts"}`);
                    if (active) parts.push(`${active.name}: ${active.activity}`);
                    return parts.join(" · ");
                }
                if (en.run) {
                    const n = s => en.members.filter(m => m.state === s).length;
                    const d = n("done"), f = n("failed"), st = n("stopped");
                    const ph = en.members.find(m => m.state === "running")?.phase ?? "";
                    return [en.run.state === "running" && ph ? ph : "", `${d} of ${en.members.length} done`, f ? `${f} failed` : "", st ? `${st} stopped` : ""].filter(x => x).join(" · ");
                }
                // under the Stopped heading the word is said once, there: the line keeps how far it got
                // a helper's words name paths from the home folder down, as the rest of Praxis does ("~/Pictures")
                if (en.agent) {
                    const text = en.agent.state === "stopped" ? (en.agent.outcome ?? "") : lp.p.lineOf(en.agent);
                    return lp.home.length ? text.split(lp.home + "/").join("~/") : text;
                }
                if (en.stops === "refused") return lp.p.refusal(en.shell);
                return en.shell?.state === "running" ? "running" : "ended";
            }
            tone: en.t === "fails" || en.t === "swarm_attn" || en.swarm?.state === "failed" || en.agent?.state === "failed" ? "bad"
                : (en.swarm?.state ?? en.run?.state ?? en.agent?.state) === "running" ? "live" : ""
            meta: en.t === "fails" || en.t === "swarm_attn" ? "" : lp.p.took(en.swarm ?? en.run ?? en.agent ?? en.shell)
            chevron: en.t !== "shell"
            compact: en.compact
            titleSize: en.titleSize
            titleWeight: en.titleWeight
            lineSize: en.lineSize
            cursor: lp.cursorKey === en.k
            // the keys' row is scrolled into view, as on the Results page
            onCursorChanged: if (cursor) lp.reveal(en)
            cameFrom: lp.came === en.k
            extra: Item {
                readonly property bool showBar: (!!en.run && en.t === "run") || (!!en.swarm && en.t === "swarm" && en.swarmWorkers.length > 0)
                visible: showBar
                width: parent ? parent.width : 0
                height: showBar ? 10 : 0
                RunBar {
                    y: 6
                    width: parent.width
                    states: en.t === "swarm" ? en.swarmWorkers.map(m => m.state) : en.members.map(m => m.state)
                }
            }
            onClicked: lp.openKey(en.k)
        }
        S.TButton {
            id: stopPill
            visible: !!en.shell && lp.p.canStop && en.shell.state === "running" && (en.shell.task ?? "").length > 0
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            variant: "subtle"
            compact: true
            pill: true
            text: en.stops === "stopping" ? "Stopping…" : "Stop"
            onClicked: lp.p.stop(en.shell)
        }
    }

    readonly property bool hasRuntime: !!lp.p.runtime || ["codex", "opencode", "pi"].includes(lp.p.info?.tool ?? "")

    Column {
        id: col
        width: parent.width
        spacing: 1

        // Harness-native right-panel inspector for Codex, OpenCode, and Pi
        HarnessInspector {
            visible: lp.p.loaded && lp.hasRuntime
            width: parent.width
            host: lp.p.host
            sessionId: lp.p.sessionId
            tool: lp.p.info?.tool ?? ""
            cwd: lp.p.cwd
            runtime: lp.p.runtime ?? ({})
            subagents: lp.p.info?.agents ?? []
            onReviewRequested: lp.p.reviewRequested()
            onOpenAgent: id => lp.p.openAgent(id)
        }

        S.TText {
            readonly property string says: lp.p.loaded ? (!lp.p.readable && !lp.hasRuntime ? `${lp.p.toolName(lp.p.info?.tool ?? "")}'s agents can't be read yet. Its results still show in the conversation.`
                : "")
                : lp.p.listError.length ? lp.p.listError
                : !(lp.p.host?.connected ?? false) ? "Lost the connection to the background service. Praxis keeps trying to reconnect." : "Reading…"
            visible: says.length > 0
            width: parent.width
            topPadding: 16
            wrapMode: Text.Wrap
            text: says
            role: "row"
            size: 14
            ink: says === "Reading…" ? "meta" : "sec"
        }
        // nothing running or waiting on you: one calm line, and under it what shows here (or what ran earlier)
        Column {
            // only when the list is empty: above a list of ended helpers it said what the list already shows
            visible: lp.p.loaded && lp.p.readable && !lp.hasRuntime && lp.needsNow.length === 0 && lp.runningNow.length === 0 && lp.doneAll.length + lp.stoppedNow.length === 0
            width: parent.width
            topPadding: 16
            bottomPadding: lp.doneAll.length + lp.stoppedNow.length > 0 ? 6 : 0
            spacing: 4
            S.TText { text: "Nothing running"; role: "meta"; size: 13; ink: "faint" }
            S.TText {
                visible: lp.doneAll.length + lp.stoppedNow.length === 0
                width: parent.width
                wrapMode: Text.Wrap
                readonly property int ended: lp.p.info?.shellsEnded ?? 0
                text: ended > 0 ? `${ended} background ${ended === 1 ? "action" : "actions"} ran earlier and ended.`
                    : "Helpers and background actions this session starts show here while they work."
                role: "meta"
                size: 13
                ink: "meta"
            }
        }
        PanelSection { textSize: 13; textInk: S.DS.inkMeta; visible: !lp.hasRuntime && lp.needsNow.length > 0; text: "Needs you"; count: lp.needsNow.length }
        Item {
            visible: !lp.hasRuntime && lp.needsNow.length > 0
            width: parent.width
            height: needsCol.implicitHeight + 8
            Rectangle {
                anchors { fill: parent; leftMargin: -10; rightMargin: -10 }
                radius: S.DS.rCard
                color: S.DS.washTray
            }
            Column {
                id: needsCol
                y: 4
                width: parent.width
                spacing: 1
                Repeater { model: !lp.hasRuntime ? lp.needsNow : []; Entry { required property string modelData; k: modelData } }
            }
        }
        PanelSection { textSize: 13; textInk: lp.labelInk; visible: !lp.hasRuntime && lp.runningNow.length > 0; text: lp.settled < lp.runningNow.length ? "Working" : lp.runningNow.every(k => lp.stateOf(k) === "stopped") ? "Stopped" : "Just ended"
                       count: lp.runningNow.length - lp.settled > 1 ? lp.runningNow.length - lp.settled : -1 }
        // what runs, on one soft ground (no frame): what the eye finds first
        Item {
            visible: !lp.hasRuntime && lp.runningNow.length > 0
            width: parent.width
            height: runCol.implicitHeight + 8
            Rectangle {
                anchors { fill: parent; leftMargin: -10; rightMargin: -10 }
                radius: S.DS.rCard
                color: S.DS.washTray
            }
            Column {
                id: runCol
                y: 4
                width: parent.width
                spacing: 1
                Repeater { model: !lp.hasRuntime ? lp.runningNow : []; Entry { required property string modelData; k: modelData } }
            }
        }
        // what finished: consistent count + quiet borderless tonal tray
        PanelSection { textSize: 13; textInk: lp.labelInk; visible: !lp.hasRuntime && lp.stoppedNow.length > 0; text: "Stopped"; count: lp.stoppedNow.length }
        Repeater { model: !lp.hasRuntime ? lp.stoppedNow : []; Entry { required property string modelData; k: modelData; titleWeight: Font.Normal } }
        PanelSection { textSize: 13; textInk: lp.labelInk; visible: !lp.hasRuntime && lp.doneNow.length > 0; text: "Done"; count: lp.doneAll.length }
        Item {
            visible: !lp.hasRuntime && lp.doneNow.length > 0
            width: parent.width
            height: doneCol.implicitHeight + 8
            Rectangle {
                anchors { fill: parent; leftMargin: -10; rightMargin: -10 }
                radius: S.DS.rCard
                color: S.DS.washSubtle
            }
            Column {
                id: doneCol
                y: 4
                width: parent.width
                spacing: 1
                Repeater { model: !lp.hasRuntime ? lp.doneNow : []; Entry { required property string modelData; k: modelData; compact: true } }
            }
        }
        S.TText {
            visible: !lp.hasRuntime && lp.doneAll.length > 5
            height: 34
            leftPadding: 34
            verticalAlignment: Text.AlignVCenter
            text: lp.entry.f.allDone ? "Show fewer" : `Show all ${lp.doneAll.length}`
            role: "row"
            size: 13
            ink: allArea.containsMouse ? "main" : "meta"
            MouseArea { id: allArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { lp.entry.f.allDone = !lp.entry.f.allDone; lp.entryChanged(); } }
        }
        Row {
            readonly property int ended: lp.p.info?.shellsEnded ?? 0
            visible: !lp.hasRuntime && ended > 0 && (lp.doneAll.length > 0 || lp.needsNow.length > 0 || lp.runningNow.length > 0)
            topPadding: 6
            leftPadding: 34
            spacing: 4
            S.TText {
                anchors.verticalCenter: parent.verticalCenter
                text: `${parent.ended} older ${parent.ended === 1 ? "action" : "actions"}`
                role: "meta"
                size: 13
                ink: "meta"
            }
        }
    }
}
