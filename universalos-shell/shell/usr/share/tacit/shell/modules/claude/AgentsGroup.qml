import QtQuick
import qs.modules.stratum as S

/**
 * The conversation's agents: one or more Agent calls in a row, as one group under the prose
 * that started them. Each line follows its agent as the host reads it from disk (agent-host
 * "agents"); the agents an agent started of its own sit indented under it, theirs under them.
 * A click opens the agent in the side panel's Agents tab.
 */
Column {
    id: group
    property var calls: []            // the Agent/Task tool items, in order
    property var info: null           // agent-host "agents" reply for this session
    property string openAgent: ""     // the agent the side panel shows
    property real now: Date.now()
    // the host may still say how the calls stand: the session runs, or the host is there and has not read its agents yet
    property bool pending: false
    signal opened(string agent)

    function agentOf(call) {
        return (group.info?.agents ?? []).find(a => a.call === call.id) ?? null;
    }
    // parent -> the agents it started, built once per reply
    readonly property var kids: {
        const m = {};
        for (const a of group.info?.agents ?? []) if (a.parent) (m[a.parent] = m[a.parent] ?? []).push(a);
        return m;
    }
    // everything under an agent, each with its depth (1: started by it)
    function below(a) {
        const out = [];
        const walk = (p, d) => { for (const k of group.kids[p] ?? []) { out.push({ a: k, depth: d }); walk(k.agent, d + 1); } };
        if (a) walk(a.agent, 1);
        return out;
    }
    // an agent the host has not read yet (its files appear a moment after the call): the call stands
    // in. A background launch answers at once ("Async agent launched"): still running. Once the host
    // has answered and the session is idle, a call it has no record of (pruned, another machine, the
    // host died) is over as far as anyone can tell: "ended", not running for ever.
    // The 30 s are counted on a clock of their own: the window's (`now`) ticks only while something runs, so a call made
    // after its last tick stayed "running" once the turn was over.
    property real graceNow: Date.now()
    readonly property bool inGrace: group.calls.some(c => c.ts > 0 && group.graceNow - c.ts < 30000)
    readonly property bool windowShown: group.Window.window?.visible ?? true
    Timer { running: group.inGrace && (group.visible ?? true) && (group.windowShown ?? true); interval: 1000; repeat: true; onTriggered: group.graceNow = Date.now() }
    function statusOf(call, a) {
        if (a) return a.state;
        const waiting = group.pending || (call.ts > 0 && group.graceNow - call.ts < 30000);
        if (call.cut) return call.status === "running" && !waiting ? "ended" : call.status;   // a lean call: the state its result told, read in the host
        if (call.error) return group.refused(call) ? "stopped" : "failed";
        if (call.result === undefined) return waiting ? "running" : "ended";
        return /^(Async agent launched|Workflow launched)/.test(String(call.result ?? "")) ? (waiting ? "running" : "ended") : "done";
    }
    // stopped by the person (or refused): Claude Code answers the call as refused; that note is no report
    function refused(call) { return call.error === true && /doesn't want to proceed|tool use was rejected|user denied|denied in the claude app/i.test(String(call.result ?? "")); }
    readonly property int runningCount: group.calls.filter(c => group.statusOf(c, group.agentOf(c)) === "running").length

    spacing: 2

    // at the scale of the turn's step lines (ActivityGroup)
    Item {
        width: parent.width
        height: 32
        S.TGlyph { anchors { left: parent.left; verticalCenter: parent.verticalCenter } text: "subdirectory_arrow_right"; size: 16; ink: group.runningCount ? "accent" : "meta" }
        S.TText {
            anchors { left: parent.left; leftMargin: 26; verticalCenter: parent.verticalCenter }
            text: (group.calls.length === 1 ? "Agent" : `${group.calls.length} agents`) + (group.runningCount ? ` · ${group.runningCount} working` : "")
            role: "meta"
            size: 13
            wght: 500
            tabular: true
            ink: group.runningCount ? "main" : "meta"
        }
    }
    Repeater {
        model: group.calls
        Column {
            id: entry
            required property var modelData
            readonly property var agent: group.agentOf(entry.modelData)
            readonly property var under: group.below(entry.agent)
            width: group.width
            spacing: 2
            AgentRow {
                width: parent.width
                title: entry.agent?.description || entry.modelData.summary || "Agent"
                kind: entry.agent?.type ?? ""
                status: group.statusOf(entry.modelData, entry.agent)
                started: entry.agent?.started ?? entry.modelData.ts ?? 0
                ended: entry.agent?.ended ?? 0
                steps: entry.agent?.steps ?? -1
                last: entry.agent?.last ?? null
                now: group.now
                open: entry.agent !== null && group.openAgent === entry.agent.agent
                chevron: entry.agent !== null
                outcome: {
                    if (entry.modelData.cut) return entry.modelData.outcome;   // a lean call: its report's first line
                    const r = String(entry.modelData.result ?? "");
                    if (/^(Async agent launched|Workflow launched)/.test(r) || group.refused(entry.modelData)) return "";
                    // Claude Code's own note when the report came as a message of its own (a hand-back): its words and
                    // an agent id are not the report (they showed on the row, council r16)
                    if (/^This agent's report was delivered|SubagentHandback/.test(r)) return "Reported back";
                    return (r.split("\n").map(s => s.replace(/^[#>*\-\s]+/, "").replace(/\*\*/g, "").trim()).find(s => s.length) ?? "");
                }
                onClicked: if (entry.agent) group.opened(entry.agent.agent)
            }
            Repeater {
                model: entry.under
                AgentRow {
                    required property var modelData
                    width: entry.width
                    indent: 28 + 14 * (modelData.depth - 1)
                    title: modelData.a.description || "Agent"
                    kind: modelData.a.type ?? ""
                    status: modelData.a.state
                    started: modelData.a.started ?? 0
                    ended: modelData.a.ended ?? 0
                    steps: modelData.a.steps ?? -1
                    last: modelData.a.last ?? null
                    now: group.now
                    open: group.openAgent === modelData.a.agent
                    onClicked: group.opened(modelData.a.agent)
                }
            }
        }
    }
}
