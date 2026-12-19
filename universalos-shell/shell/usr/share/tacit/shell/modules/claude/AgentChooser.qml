import QtQuick
import Quickshell
import qs.modules.tacit
import qs.modules.stratum as S
import "Limits.js" as Limits
import "Harness.js" as H

/**
 * The agent menu's content: one line per account, with harness glyph, tagline, facts, limits,
 * and setup step word. Used by the message box and the preferences sheet.
 */
FocusScope {
    id: ch
    property var model: null           // AccountsModel
    property var current: ({ agent: "", account: "" })
    property var limits: ({})         // account id -> the plan's limits (agent-host)
    property string keepFolder: ""     // "" leaves out the keep line
    property bool setup: false
    property bool fixed: false         // only the current account (a started session's), on its step
    property bool walledOnly: false    // Assistant mode: mark non-walledReady accounts (e.g. keyring-only Personal Antigravity, Pi)
    property real maxHeight: 420
    signal chosen(string agent, string account, bool keep)
    signal closed()
    signal settingsRequested(string anchor)

    readonly property string currentId: ch.current.account || (ch.model?.defaultAccount(ch.current.agent)?.id ?? "")
    property string expanded: ""
    property int pick: -1
    property bool inSteps: false

    readonly property var lines: {
        const m = ch.model;
        if (!m) return [];
        const splitDots = s => String(s ?? "").split("·").map(t => t.trim()).filter(Boolean);
        const joinDots = arr => {
            const seen = new Set();
            const kept = [];
            for (const t of arr) {
                const k = t.toLowerCase();
                if (!seen.has(k)) { seen.add(k); kept.push(t); }
            }
            return kept.join("\u00A0· ");
        };
        const out = [];
        for (const a of m.agentOrder) {
            if (!m.agents[a] || (ch.fixed && a !== ch.current.agent)) continue;
            const list = m.accountsOf(a);
            for (const x of (list.length ? list : [{ id: "", label: "" }])) {
                if (ch.fixed && x.id !== ch.currentId) continue;
                const step = m.stepOf(a, x.id);
                const ready = step === "ready" || step === "";
                const walledBlocked = ch.walledOnly && ready && (a === "pi" || x.walledReady === false);
                const effectiveReady = ready && !walledBlocked;
                const factParts = splitDots(m.factsOf(a, x.id));
                const rawFactParts = effectiveReady ? factParts : (a === "claude" ? ["Recommended"] : []).concat(factParts);
                let factLine = joinDots(rawFactParts);
                if (rawFactParts.length >= 2 && factLine.length > 26 && rawFactParts[rawFactParts.length - 1].indexOf("@") >= 0) {
                    factLine = joinDots(rawFactParts.slice(0, -1)) + "\n" + rawFactParts[rawFactParts.length - 1];
                }
                const limLine = effectiveReady ? joinDots(splitDots(Limits.line(ch.limits[x.id] ?? null))) : "";
                const walledLine = walledBlocked
                    ? String(x.walledReason || m.walledReasonOf(a, x.id) || (a === "pi" ? "Available in Projects mode." : "Set up another account in Settings."))
                    : "";
                const baseLine = walledLine || factLine || (effectiveReady ? joinDots(splitDots(H.tagline(a))) : "");
                out.push({ agent: a, account: x.id, key: `${a}|${x.id}`,
                           glyph: H.glyph(a),
                           label: H.name(a) + (list.length > 1 ? ` · ${x.label}` : ""),
                           note: [baseLine, limLine].filter(Boolean).join("\n"),
                           word: walledBlocked ? (a === "antigravity" ? "Set up" : "Projects only") : m.stepWord(step),
                           ready: effectiveReady,
                           walledBlocked: walledBlocked,
                           on: a === ch.current.agent && x.id === ch.currentId });
            }
        }
        return out;
    }
    readonly property bool kept: {
        const f = ch.model?.defaults?.folders?.[ch.keepFolder];
        if (!f || f.agent !== ch.current.agent) return false;
        const acct = f.run?.[ch.current.agent]?.account;
        return (acct || (ch.model?.defaultAccount(ch.current.agent)?.id ?? "")) === ch.currentId;
    }
    readonly property bool showKeep: !ch.fixed && !ch.setup && ch.keepFolder.startsWith("/")
    readonly property string folderName: ch.keepFolder === Quickshell.env("HOME") ? "Home" : (ch.keepFolder.split("/").filter(s => s.length).pop() ?? "")
    readonly property int count: ch.lines.length + (ch.fixed ? 0 : (ch.showKeep ? 2 : 1))

    function reset() {
        const i = ch.lines.findIndex(l => l.on);
        ch.pick = Math.max(0, i);
        ch.inSteps = false;
        ch.expanded = ch.fixed && ch.lines.length ? ch.lines[0].key : "";
        flick.contentY = 0;
    }
    function openStep(agent, account) {
        const l = ch.lines.find(x => x.agent === agent && (!account || x.account === account)) ?? null;
        if (!l) return;
        ch.pick = ch.lines.indexOf(l);
        ch.expanded = l.ready ? "" : l.key;
    }
    function choose(i, keep) {
        if (i < ch.lines.length) {
            const l = ch.lines[i];
            ch.pick = i;
            if (l.walledBlocked) {
                ch.expanded = "";
                ch.inSteps = false;
                if (l.agent === "antigravity")
                    ch.settingsRequested("accounts");
                return;
            }
            ch.expanded = l.ready ? "" : l.key;
            ch.inSteps = false;
            if (!ch.fixed) ch.chosen(l.agent, l.account, keep);
        } else if (ch.showKeep && i === ch.lines.length) {
            if (!ch.kept) ch.chosen(ch.current.agent, ch.currentId, true);
        } else {
            ch.settingsRequested("");
        }
    }
    function usable(i) { return !(ch.showKeep && ch.kept && i === ch.lines.length); }
    function stepsAt(i) { return rows.itemAt(i)?.steps ?? null; }
    function reveal() {
        const it = ch.pick < ch.lines.length ? rows.itemAt(ch.pick) : (ch.pick === ch.lines.length && ch.showKeep ? keepLine : settingsLine);
        if (!it || flick.height <= 0) return;
        const y = it.mapToItem(col, 0, 0).y, h = it.height;
        const max = Math.max(0, flick.contentHeight - flick.height);
        if (y + h > flick.contentY + flick.height) flick.contentY = Math.min(max, y + h - flick.height);
        if (y < flick.contentY) flick.contentY = Math.max(0, y);
    }
    onPickChanged: Qt.callLater(ch.reveal)
    onExpandedChanged: Qt.callLater(ch.reveal)
    function move(d) {
        const s = ch.stepsAt(ch.pick);
        if (ch.inSteps && s) {
            if (s.move(d)) return;
            ch.inSteps = false;
            if (d < 0) return;
        } else if (d > 0 && s && s.choices.length && s.move(1)) {
            ch.inSteps = true;
            return;
        }
        let next = ch.pick + d;
        while (next >= 0 && next < ch.count && !ch.usable(next)) next += d;
        if (next < 0 || next >= ch.count) return;
        if (d < 0 && next !== ch.pick) {
            const t = ch.stepsAt(next);
            if (t && t.choices.length && t.move(-1)) ch.inSteps = true;
        }
        ch.pick = next;
    }

    readonly property int _pxRow: Math.max(13, Math.round(14 * S.DS.fontScale))
    readonly property int _pxMeta: Math.max(13, Math.round(13 * S.DS.fontScale))
    FontMetrics { id: big; font.family: S.DS.fontMain; font.pixelSize: ch._pxRow; font.letterSpacing: S.DS.darkOpticalTracking(ch._pxRow); font.variableAxes: ({ "wght": 540 }) }
    FontMetrics { id: small; font.family: S.DS.fontMain; font.pixelSize: ch._pxMeta; font.letterSpacing: S.DS.darkOpticalTracking(ch._pxMeta) }
    FontMetrics { id: num; font.family: S.DS.fontMain; font.pixelSize: ch._pxMeta; font.letterSpacing: S.DS.darkOpticalTracking(ch._pxMeta); font.features: ({ "tnum": 1 }) }
    readonly property real want: {
        let w = ch.fixed ? 0 : 20 + big.advanceWidth("AI agents in Settings");
        if (ch.showKeep) w = Math.max(w, 20 + big.advanceWidth(`Use by default in ${ch.folderName}`) + 12 + num.advanceWidth("Ctrl+↵") + 20);
        for (const l of ch.lines) {
            const noteW = l.note ? Math.max(...l.note.split("\n").map(s => small.advanceWidth(s))) : 0;
            w = Math.max(w, 44 + big.advanceWidth(l.label) + (l.word ? 24 + small.advanceWidth(l.word) : 0) + (l.on ? 24 : 0),
                         44 + Math.min(noteW, 320));
        }
        return Math.ceil(w);
    }
    implicitWidth: Math.max(ch.want, ch.expanded ? 300 : 0)
    implicitHeight: Math.min(col.implicitHeight + 4, ch.maxHeight)

    Keys.onPressed: e => {
        e.accepted = true;
        if (e.key === Qt.Key_Escape) ch.closed();
        else if (e.key === Qt.Key_Down || e.key === Qt.Key_Tab) ch.move(1);
        else if (e.key === Qt.Key_Up || e.key === Qt.Key_Backtab) ch.move(-1);
        else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
            const s = ch.stepsAt(ch.pick);
            if (ch.inSteps && s) s.activate();
            else ch.choose(ch.pick, (e.modifiers & Qt.ControlModifier) !== 0);
        } else e.accepted = false;
    }

    Flickable {
        id: flick
        anchors.fill: parent
        contentHeight: col.implicitHeight
        interactive: contentHeight > height + 1
        clip: interactive
        boundsBehavior: Flickable.StopAtBounds
        GlideWheel { view: flick; gain: 1.6; gainPerSpeed: 3; gainMax: 6 }
        Column {
            id: col
            width: flick.width
            Repeater {
                id: rows
                model: ch.lines.length
                delegate: Column {
                    id: row
                    required property int index
                    readonly property var modelData: ch.lines[row.index] ?? ({ key: "", glyph: "", label: "", note: "", word: "", on: false })
                    readonly property var steps: stepsLoader.item
                    width: col.width
                    onHeightChanged: if (ch.pick === row.index) Qt.callLater(ch.reveal)
                    BoxShape.Line {
                        id: line
                        width: parent.width
                        glyph: row.modelData.glyph ?? ""
                        label: row.modelData.label
                        note: row.modelData.note
                        tail: ch.expanded === row.modelData.key ? "" : row.modelData.word
                        dot: false
                        on: row.modelData.on && row.modelData.ready
                        picked: ch.pick === row.index && !ch.inSteps
                        onEntered: { ch.pick = row.index; ch.inSteps = false; }
                        onClicked: ch.choose(row.index, false)
                    }
                    Loader {
                        id: stepsLoader
                        active: ch.expanded === row.modelData.key
                        width: parent.width
                        height: stepsLoader.item ? stepsLoader.item.implicitHeight : 0
                        sourceComponent: AgentSteps {
                            width: row.width
                            model: ch.model
                            agent: row.modelData.agent
                            account: row.modelData.account
                            setup: ch.setup
                            inset: 10
                            onSettingsRequested: anchor => ch.settingsRequested(anchor)
                            onDone: ch.fixed ? ch.closed() : ch.chosen(row.modelData.agent, row.modelData.account, false)
                        }
                    }
                }
            }
            Item {
                visible: !ch.fixed
                width: parent.width
                height: 6
            }
            BoxShape.Line {
                id: keepLine
                visible: ch.showKeep
                width: parent.width
                label: ch.kept ? `Default in ${ch.folderName}` : `Use by default in ${ch.folderName}`
                detail: ch.kept ? "" : "Ctrl+↵"
                still: ch.kept
                ink: ch.kept ? S.DS.inkMeta : S.DS.inkSec
                picked: !ch.kept && ch.pick === ch.lines.length
                onEntered: if (!ch.kept) { ch.pick = ch.lines.length; ch.inSteps = false; }
                onClicked: if (!ch.kept) ch.choose(ch.lines.length, true)
            }
            BoxShape.Line {
                id: settingsLine
                visible: !ch.fixed
                width: parent.width
                label: "AI agents in Settings"
                ink: S.DS.inkSec
                picked: ch.pick === ch.count - 1
                onEntered: { ch.pick = ch.count - 1; ch.inSteps = false; }
                onClicked: ch.choose(ch.count - 1, false)
            }
        }
    }
}
