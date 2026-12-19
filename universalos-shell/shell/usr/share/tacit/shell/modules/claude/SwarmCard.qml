import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.common.functions
import qs.modules.stratum as S
import "ActivityWords.js" as Words

/**
 * An Antigravity native swarm in the conversation: borderless Stratum card with title,
 * truthful live standing, roster strip with distinct semantic marks (working = accent halo dot,
 * done = check, waiting = hollow ring, stalled = risk warning, retired = history), and a single
 * priority line (stalled diagnosis > latest board handoff > active worker step > goal).
 */
Item {
    id: card
    property var item: null           // the first Swarm tool item in the session
    property var swarm: null          // agent-host "agents" swarms[] entry
    property bool open: false
    property real now: Date.now()
    signal opened()

    readonly property color accentInk: S.DS.accent
    readonly property color alertInk: S.DS.risk
    readonly property color alertWash: Qt.rgba(Qt.color(S.DS.risk).r, Qt.color(S.DS.risk).g, Qt.color(S.DS.risk).b, 0.10)
    readonly property color alertHover: Qt.rgba(Qt.color(S.DS.risk).r, Qt.color(S.DS.risk).g, Qt.color(S.DS.risk).b, 0.14)
    readonly property color quietHover: ColorUtils.transparentize(Appearance.m3colors.m3onSurface, 0.935)
    readonly property string homeDir: Quickshell.env("HOME") ?? ""

    function cleanLine(s) {
        let out = String(s ?? "");
        if (card.homeDir.length) out = out.split(card.homeDir + "/").join("~/");
        out = out.replace(/~\/dev\/tacit-fix\//g, "");
        out = out.replace(/`|\*\*/g, "");
        out = out.replace(/\b([0-9a-f]{7})[0-9a-f]{33}\b/g, "$1");
        out = out.replace(/\s*\([^()]{40,}\)/g, "");
        return out;
    }

    readonly property var workers: (card.swarm?.agents ?? []).filter(m => m.role !== "coordinator" && !m.roleWorker && m.swarmStatus !== "killed")
    readonly property var retired: (card.swarm?.agents ?? []).filter(m => m.role !== "coordinator" && !m.roleWorker && m.swarmStatus === "killed")
    readonly property var rosterStrip: {
        const list = card.workers.length > 0 ? card.workers.slice() : card.retired.slice();
        const rank = m => m.state === "failed" ? 0 : (m.state === "running" && !card.isStarting(m)) ? 1 : m.state === "done" ? 2 : card.isStarting(m) ? 4 : 3;
        return list.sort((a, b) => rank(a) - rank(b));
    }
    readonly property string status: card.swarm?.state ?? (card.item?.status ?? "running")
    readonly property var attention: card.swarm?.attention ?? []
    readonly property var topAttention: card.attention.length > 0 ? card.attention[0] : null
    readonly property var stalledWorker: card.workers.find(m => m.state === "failed") ?? null
    readonly property var relay: card.swarm?.relay ?? []
    readonly property var latestRelay: card.relay.length ? card.relay[card.relay.length - 1] : null
    readonly property var activeWorker: {
        const running = card.workers.filter(m => m.state === "running" && !card.isStarting(m));
        if (!running.length) return null;
        const lowSignal = s => /^(reading the board|waiting|checked the board|working|starting)$/i.test(String(s ?? "").trim());
        return running.find(m => (m.activity ?? "").length > 0 && !lowSignal(m.activity)) ?? running[0];
    }
    readonly property bool preferRelay: !card.stallLine.length && !!card.latestRelay
    readonly property string titleText: {
        if (card.swarm?.title) return card.swarm.title;
        const s = String(card.item?.summary ?? card.item?.desc ?? "");
        return s.replace(/^Named swarm:\s*/i, "");
    }
    readonly property string spanText: {
        if (!card.swarm || !(card.swarm.started > 0)) return "";
        const end = (card.status === "running" || !(card.swarm.ended > card.swarm.started)) ? card.now : card.swarm.ended;
        return Words.span(Math.max(0, end - card.swarm.started));
    }
    readonly property string stallLine: {
        if (!card.topAttention) return "";
        const m = card.stalledWorker;
        if (m && m.failure?.kind === "stuck") {
            const mins = m.failure?.since > 0 ? Math.max(1, Math.round(Math.max(0, card.now - m.failure.since) / 60000)) : 0;
            const age = mins >= 60 ? `${Math.floor(mins / 60)}h ${mins % 60}m` : mins > 0 ? `${mins}m` : "";
            const lastAct = card.cleanLine(m.last?.summary || m.last?.desc || "");
            const tail = lastAct.length ? ` · ${lastAct}` : "";
            return `Waiting${age ? " for " + age : ""}${tail}`;
        }
        return card.topAttention.title ?? "";
    }
    function isStarting(m) {
        return !!m && m.state === "running" && (m.steps ?? 0) === 0 && (m.posts ?? 0) === 0;
    }

    readonly property string standingHtml: {
        if (!card.swarm) return card.status === "running" ? "Starting" : "";
        const c = card.swarm.counts ?? {};
        const ws = card.workers;
        const nTotal = ws.length;
        const nFail = ws.length > 0 ? ws.filter(m => m.state === "failed").length : (c.failed ?? 0);
        const nRet = card.retired.length > 0 ? card.retired.length : (c.retired ?? 0);
        const nAttn = Math.max(card.attention.length, nFail);
        const posts = card.swarm.postCount ?? 0;
        const parts = [];
        if (nAttn > 0) {
            parts.push(`<font color="${card.alertInk}">${nAttn} ${nAttn === 1 ? "needs" : "need"} a look</font>`);
        } else if (nTotal > 0) {
            parts.push(nRet > 0 ? `${nTotal} active` : `${nTotal} ${nTotal === 1 ? "helper" : "helpers"}`);
        } else if (card.status === "done") {
            parts.push("Finished");
        } else if (nRet > 0) {
            parts.push(`${nRet} earlier`);
        }
        if (posts > 0) parts.push(`${posts} ${posts === 1 ? "update" : "updates"}`);
        if (card.spanText.length) parts.push(card.spanText);
        return parts.join(" · ");
    }

    implicitHeight: col.implicitHeight + 30
    activeFocusOnTab: card.swarm !== null
    Keys.onReturnPressed: if (card.swarm) card.opened()
    Keys.onEnterPressed: if (card.swarm) card.opened()
    Keys.onSpacePressed: if (card.swarm) card.opened()

    Rectangle {
        anchors.fill: parent
        radius: S.DS.rGroup
        color: card.attention.length > 0 ? (area.containsMouse ? card.alertHover : card.alertWash)
             : card.open ? S.DS.washActive
             : area.containsMouse || card.activeFocus ? card.quietHover
             : S.DS.washTray
        Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
    }
    S.TFocusRing { shown: card.activeFocus; corner: S.DS.rGroup }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: card.swarm !== null
        cursorShape: card.swarm !== null ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: if (card.swarm) card.opened()
    }

    Column {
        id: col
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 16; rightMargin: 14 }
        spacing: 11

        // Header: Swarm glyph + Title + Truthful standing + Chevron
        Item {
            width: parent.width
            height: 22
            S.TGlyph {
                id: glyph
                anchors.verticalCenter: parent.verticalCenter
                text: "hub"
                size: 17
                ink: card.attention.length > 0 ? "risk"
                   : card.open ? "accent" : "sec"
            }
            S.TText {
                anchors { left: glyph.right; leftMargin: 9; right: standing.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
                elide: Text.ElideRight
                textFormat: Text.PlainText
                maximumLineCount: 1
                text: card.titleText
                role: "row"
                size: 15
                wght: 580
                ink: "main"
            }
            S.TText {
                id: standing
                anchors { right: chev.left; rightMargin: 9; verticalCenter: parent.verticalCenter }
                textFormat: Text.StyledText
                text: card.standingHtml
                role: "meta"
                size: 13
                tabular: true
                ink: "sec"
            }
            S.TGlyph {
                id: chev
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                text: "chevron_right"
                size: 17
                ink: area.containsMouse || card.open ? "main" : "faint"
            }
        }

        // Live roster strip matching Team & Graph
        Flow {
            visible: card.rosterStrip.length > 0
            width: parent.width
            spacing: 14
            Repeater {
                model: card.rosterStrip.slice(0, 10)
                Row {
                    id: memberPill
                    required property var modelData
                    readonly property bool isRetired: memberPill.modelData.swarmStatus === "killed"
                    readonly property bool isStarting: card.isStarting(memberPill.modelData)
                    readonly property bool isWorking: memberPill.modelData.state === "running" && !isStarting
                    height: 20
                    spacing: 6
                    Item {
                        visible: memberPill.isWorking
                        anchors.verticalCenter: parent.verticalCenter
                        width: 12; height: 12
                        Rectangle {
                            anchors.centerIn: parent
                            width: 12; height: 12; radius: 6
                            color: ColorUtils.transparentize(card.accentInk, 0.72)
                        }
                        Rectangle {
                            anchors.centerIn: parent
                            width: 7; height: 7; radius: 3.5
                            color: card.accentInk
                            SequentialAnimation on opacity {
                                running: memberPill.isWorking && memberPill.visible && (memberPill.Window.window?.visible ?? true) && Appearance.agentsMoving
                                loops: Animation.Infinite
                                alwaysRunToEnd: true
                                NumberAnimation { to: 0.55; duration: 1300; easing.type: Easing.InOutSine }
                                NumberAnimation { to: 1; duration: 1300; easing.type: Easing.InOutSine }
                            }
                        }
                    }
                    Rectangle {
                        visible: !memberPill.isRetired && !memberPill.isWorking && !memberPill.isStarting && memberPill.modelData.state !== "done" && memberPill.modelData.state !== "failed"
                        anchors.verticalCenter: parent.verticalCenter
                        width: 7; height: 7; radius: 3.5
                        color: S.DS.inkFaint
                    }
                    S.TGlyph {
                        visible: memberPill.isRetired || memberPill.isStarting || memberPill.modelData.state === "done" || memberPill.modelData.state === "failed"
                        anchors.verticalCenter: parent.verticalCenter
                        text: memberPill.modelData.state === "failed" ? "warning"
                            : memberPill.isStarting ? "donut_large"
                            : memberPill.modelData.state === "done" ? "check"
                            : "history"
                        size: 14
                        ink: memberPill.modelData.state === "failed" ? "risk"
                           : memberPill.modelData.state === "done" ? "accent"
                           : memberPill.isStarting ? "sec"
                           : "meta"
                    }
                    S.TText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: memberPill.modelData.name ?? ""
                        textFormat: Text.PlainText
                        role: "meta"
                        size: 13
                        wght: memberPill.isWorking || memberPill.modelData.state === "failed" ? 580 : 440
                        ink: memberPill.modelData.state === "failed" ? "risk"
                           : memberPill.isWorking ? "main"
                           : memberPill.modelData.state === "done" ? "sec"
                           : "meta"
                    }
                }
            }
            S.TText {
                visible: card.rosterStrip.length > 10
                height: 20
                verticalAlignment: Text.AlignVCenter
                text: `+${card.rosterStrip.length - 10} more`
                role: "meta"
                size: 13
                ink: "meta"
            }
            Row {
                visible: card.workers.length > 0 && card.retired.length > 0
                height: 20
                spacing: 4
                S.TGlyph { anchors.verticalCenter: parent.verticalCenter; text: "history"; size: 14; ink: "meta" }
                S.TText { anchors.verticalCenter: parent.verticalCenter; text: `${card.retired.length} earlier`; role: "meta"; size: 13; ink: "meta" }
            }
        }

        // Priority line: 1. Waiting diagnosis  2. Latest update  3. Active helper step  4. Goal
        Item {
            visible: card.stallLine.length > 0 || !!card.activeWorker || !!card.latestRelay || (card.swarm?.goal?.line ?? "").length > 0
            width: parent.width
            height: 22

            S.TText {
                visible: card.stallLine.length > 0
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                textFormat: Text.StyledText
                text: {
                    const s = card.stallLine;
                    const esc = t => String(t).replace(/&/g, "&amp;").replace(/</g, "&lt;");
                    const prefix = "Waiting";
                    return s.startsWith(prefix)
                        ? `<font color="${card.alertInk}"><b>${prefix}</b></font><font color="${S.DS.inkMain}">${esc(s.slice(prefix.length))}</font>`
                        : `<font color="${card.alertInk}">${esc(s)}</font>`;
                }
                elide: Text.ElideRight
                maximumLineCount: 1
                role: "meta"
                size: 13
                ink: "main"
            }

            Item {
                visible: card.preferRelay
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: 20
                readonly property string toStr: {
                    const r = card.latestRelay;
                    if (!r) return "";
                    if (r.all) return "everyone";
                    const t = r.to ?? [];
                    return t.length ? t.slice(0, 2).join(", ") : "";
                }
                S.TText {
                    id: relayFrom
                    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                    text: parent.toStr.length ? `${card.latestRelay?.from ?? ""} → ${parent.toStr}:` : `${card.latestRelay?.from ?? ""}:`
                    textFormat: Text.PlainText
                    role: "meta"
                    size: 13
                    wght: 580
                    ink: "main"
                }
                S.TText {
                    anchors { left: relayFrom.right; leftMargin: 5; right: parent.right; verticalCenter: parent.verticalCenter }
                    text: {
                        const s = card.cleanLine(card.latestRelay?.summary ?? "");
                        const ci = s.indexOf(": ");
                        return (ci > 22 && s.length - ci > 28) ? s.slice(ci + 2) : s;
                    }
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    role: "meta"
                    size: 13
                    ink: "sec"
                }
            }

            Row {
                visible: card.stallLine.length === 0 && !card.preferRelay && !!card.activeWorker
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                spacing: 6
                S.TText {
                    id: activeWho
                    anchors.verticalCenter: parent.verticalCenter
                    text: card.activeWorker?.name ?? ""
                    textFormat: Text.PlainText
                    role: "meta"
                    size: 13
                    wght: 540
                    ink: "accent"
                }
                S.TText {
                    id: activeDot
                    anchors.verticalCenter: parent.verticalCenter
                    text: "·"
                    role: "meta"
                    size: 13
                    ink: "meta"
                }
                S.TText {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(40, parent.width - activeWho.implicitWidth - activeDot.implicitWidth - 12)
                    text: card.cleanLine(card.activeWorker?.activity || card.activeWorker?.taskTitle || "Working")
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    role: "meta"
                    size: 13
                    ink: "sec"
                }
            }

            S.TText {
                visible: card.stallLine.length === 0 && !card.preferRelay && !card.activeWorker && (card.swarm?.goal?.line ?? "").length > 0
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                text: card.swarm?.goal?.line ?? ""
                textFormat: Text.PlainText
                elide: Text.ElideRight
                maximumLineCount: 1
                role: "meta"
                size: 13
                ink: "meta"
            }
        }
    }
}
