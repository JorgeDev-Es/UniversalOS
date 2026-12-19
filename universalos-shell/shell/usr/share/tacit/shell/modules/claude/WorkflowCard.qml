import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.functions
import qs.modules.stratum as S
import "ActivityWords.js" as Words

/**
 * A Claude Code workflow run in the conversation: Stratum borderless card with its name, standing,
 * Stop control, phase-grouped RunBar, 4-state phase pipeline, and 1-line live/failure ticker.
 * Clicking opens the run in the side panel's Agents tab once the host has read it.
 */
Item {
    id: card
    property var item: null           // the Workflow tool item
    property var run: null            // agent-host "agents" workflows[] entry for this call
    property bool open: false
    property bool canStop: false
    property real now: Date.now()
    property bool pending: false      // the host may still say how it stands (see AgentsGroup)
    signal opened()
    signal stopRequested(string task)

    readonly property bool windowShown: card.Window.window?.visible ?? true
    property real graceNow: Date.now()
    Timer { running: (card.visible ?? true) && (card.windowShown ?? true) && (card.item?.ts ?? 0) > 0 && card.graceNow - card.item.ts < 30000; interval: 1000; repeat: true; onTriggered: card.graceNow = Date.now() }
    readonly property bool waiting: card.pending || ((card.item?.ts ?? 0) > 0 && card.graceNow - card.item.ts < 30000)
    readonly property string status: card.run?.state
        ?? (card.item?.cut ? (card.item.status === "running" && !card.waiting ? "ended" : card.item.status)
            : card.item && (card.item.result === undefined || /^(Async agent launched|Workflow launched)/.test(String(card.item.result))) ? (card.waiting ? "running" : "ended") : "done")

    function nice(t) {
        const x = String(t ?? "").trim();
        if (!x.length || /\s/.test(x)) return x;
        const w = x.replace(/[-_]+/g, " ").replace(/\s+/g, " ").trim();
        return w.charAt(0).toUpperCase() + w.substring(1);
    }

    readonly property var members: card.run?.agents ?? []
    readonly property int doneCount: card.members.filter(m => m.state === "done").length
    readonly property int badCount: card.members.filter(m => m.state === "failed").length
    readonly property var phases: {
        const declared = card.run?.phases ?? [];
        const seen = declared.slice();
        for (const m of card.members) if (m.phase && !seen.includes(m.phase)) seen.push(m.phase);
        return seen;
    }
    function phaseMembers(p) { return card.members.filter(m => m.phase === p); }
    function phaseStatus(p) {
        if (!card.members.some(m => m.phase)) return card.status === "done" ? "done" : "waiting";
        const ms = card.phaseMembers(p);
        if (ms.length && ms.every(m => m.state === "done")) return "done";
        if (ms.some(m => m.state === "running")) return "running";
        if (ms.some(m => m.state === "failed")) return "failed";
        if (ms.length && ms.every(m => m.state === "waiting")) return "waiting";
        return ms.length ? "stopped" : "waiting";
    }
    function phaseHasFailed(p) { return card.phaseMembers(p).some(m => m.state === "failed"); }

    // 1-line live ticker: surface failure first so blocked work is never hidden, else active running agent
    readonly property var focusAgent: card.members.find(m => m.state === "failed")
        ?? card.members.find(m => m.state === "running")
        ?? null
    readonly property string tickerText: {
        const a = card.focusAgent;
        if (!a) return "";
        const who = a.label || a.phase || "Agent";
        const detail = a.state === "failed"
            ? (String(a.error ?? "").split("\n")[0] || "Failed")
            : (a.activity || a.outcome || "Working…");
        return `${who} — ${detail}`;
    }

    property var stopPress: null      // { state, at, refusedBefore }
    readonly property string stopShows: {
        const s = card.run?.stop?.state ?? "";
        const p = card.stopPress;
        const mine = p !== null && p.state === card.status;
        if (s === "refused" && !(mine && p.refusedBefore && card.now - p.at < 3000)) return "refused";
        return mine || s === "stopping" ? "stopping" : "";
    }
    onRunChanged: if (card.stopPress && card.run?.stop?.state === "stopping") card.stopPress = Object.assign({}, card.stopPress, { refusedBefore: false })

    readonly property color riskWash: Qt.rgba(Qt.color(S.DS.risk).r, Qt.color(S.DS.risk).g, Qt.color(S.DS.risk).b, 0.10)

    implicitHeight: col.implicitHeight + 28
    activeFocusOnTab: card.run !== null
    Keys.onReturnPressed: card.opened()
    Keys.onEnterPressed: card.opened()
    Keys.onSpacePressed: card.opened()

    Rectangle {
        anchors.fill: parent
        radius: S.DS.rGroup
        color: card.open ? S.DS.washActive
             : card.badCount > 0 ? card.riskWash
             : area.pressed ? S.DS.washActive
             : area.containsMouse || card.activeFocus ? S.DS.washHover
             : S.DS.washTray
        Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
    }
    S.TFocusRing { shown: card.activeFocus; corner: S.DS.rGroup }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: card.run !== null
        cursorShape: card.run !== null ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: if (card.run) card.opened()
    }

    Column {
        id: col
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14; leftMargin: 16; rightMargin: 14 }
        spacing: 10

        RowLayout {
            width: parent.width
            spacing: 10
            S.TGlyph {
                text: "stacks"
                size: 17
                ink: card.badCount > 0 && !card.open ? "risk"
                   : card.open || card.status === "running" ? "accent"
                   : "sec"
            }
            S.TText {
                Layout.fillWidth: true
                elide: Text.ElideRight
                textFormat: Text.PlainText
                maximumLineCount: 1
                text: card.run?.name && card.run.name !== card.run.run ? card.nice(card.run.name) : (card.item?.summary || "Workflow")
                role: "row"
                size: 15
                wght: 580
                ink: "main"
            }
            S.TText {
                text: [card.status === "running" ? (card.members.length ? `${card.doneCount}/${card.members.length}` : "")
                       : card.status === "done" || card.status === "failed" ? "Finished" : "",
                       card.run?.started ? Words.span((card.status === "running" ? card.now : (card.run.ended || card.run.started)) - card.run.started) : "",
                       card.status === "stopped" ? "stopped" : ""].filter(x => x.length).join(" · ")
                role: "meta"
                size: 13
                tabular: true
                ink: "sec"
            }
            S.TButton {
                visible: card.canStop && card.status === "running" && (card.run?.task ?? "").length > 0
                variant: "subtle"
                compact: true
                text: card.stopShows === "stopping" ? "Stopping…" : "Stop"
                onClicked: {
                    if (card.stopShows === "stopping") return;
                    card.stopPress = { state: card.status, at: Date.now(), refusedBefore: card.stopShows === "refused" };
                    card.stopRequested(card.run.task);
                }
            }
            S.TGlyph {
                visible: card.run !== null
                text: "chevron_right"
                size: 17
                ink: area.containsMouse || card.open ? "main" : "faint"
            }
        }

        // Phase-grouped progress bar
        RunBar {
            visible: card.members.length > 0
            width: parent.width
            states: card.members.map(m => m.state)
            groups: card.phases.length > 1 ? card.phases.map(p => card.phaseMembers(p).length).filter(n => n > 0) : []
        }

        // Phase pipeline: distinct marks for done, running, failed, and waiting
        Flow {
            visible: card.phases.length > 0
            width: parent.width
            spacing: 6
            Repeater {
                model: card.phases
                Row {
                    id: phaseRow
                    required property var modelData
                    required property int index
                    readonly property string st: card.phaseStatus(phaseRow.modelData)
                    readonly property bool hasFail: card.phaseHasFailed(phaseRow.modelData)
                    readonly property var ms: card.phaseMembers(phaseRow.modelData)
                    spacing: 6

                    Row {
                        height: 24
                        spacing: 5
                        S.TGlyph {
                            visible: phaseRow.st === "done"
                            anchors.verticalCenter: parent.verticalCenter
                            text: "check"
                            size: 14
                            ink: "sec"
                        }
                        Item {
                            visible: phaseRow.st === "running" && !phaseRow.hasFail
                            anchors.verticalCenter: parent.verticalCenter
                            width: 12; height: 12
                            Rectangle {
                                anchors.centerIn: parent
                                width: 12; height: 12; radius: 6
                                color: ColorUtils.transparentize(S.DS.accent, 0.72)
                                SequentialAnimation on opacity {
                                    running: phaseRow.st === "running" && !phaseRow.hasFail && card.visible && (card.Window.window?.visible ?? true) && Appearance.agentsMoving
                                    loops: Animation.Infinite
                                    alwaysRunToEnd: true
                                    NumberAnimation { to: 0.35; duration: 1200; easing.type: Easing.InOutSine }
                                    NumberAnimation { to: 1.0; duration: 1200; easing.type: Easing.InOutSine }
                                }
                            }
                            Rectangle {
                                anchors.centerIn: parent
                                width: 6; height: 6; radius: 3
                                color: S.DS.accent
                            }
                        }
                        S.TGlyph {
                            visible: phaseRow.st === "failed" || phaseRow.st === "stopped" || (phaseRow.st === "running" && phaseRow.hasFail)
                            anchors.verticalCenter: parent.verticalCenter
                            text: (phaseRow.st === "failed" || phaseRow.hasFail) ? "error" : "stop"
                            size: 14
                            ink: (phaseRow.st === "failed" || phaseRow.hasFail) ? "risk" : "sec"
                        }
                        Rectangle {
                            visible: phaseRow.st === "waiting"
                            anchors.verticalCenter: parent.verticalCenter
                            width: 7; height: 7; radius: 3.5
                            color: S.DS.inkFaint
                            opacity: 0.55
                        }
                        S.TText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: phaseRow.modelData
                            role: "meta"
                            size: 13
                            wght: phaseRow.st === "running" || phaseRow.st === "failed" ? 540 : 440
                            ink: phaseRow.st === "failed" ? "risk"
                               : phaseRow.st === "running" ? "main"
                               : phaseRow.st === "done" ? "sec"
                               : "meta"
                        }
                        S.TText {
                            visible: card.status === "running" && phaseRow.st !== "done" && phaseRow.ms.length > 0
                            anchors.verticalCenter: parent.verticalCenter
                            text: `${phaseRow.ms.filter(m => m.state === "done").length}/${phaseRow.ms.length}`
                            role: "meta"
                            size: 13
                            tabular: true
                            ink: phaseRow.hasFail ? "risk" : "meta"
                        }
                    }
                    S.TGlyph {
                        visible: phaseRow.index < card.phases.length - 1
                        anchors.verticalCenter: parent.verticalCenter
                        text: "chevron_right"
                        size: 14
                        ink: "faint"
                    }
                }
            }
        }

        // 1-line live activity or failure ticker
        RowLayout {
            visible: card.tickerText.length > 0
            width: parent.width
            spacing: 6
            S.TGlyph {
                visible: card.focusAgent?.state === "failed"
                text: "error"
                size: 14
                ink: "risk"
            }
            S.TText {
                Layout.fillWidth: true
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: card.tickerText
                role: "meta"
                size: 13
                ink: card.focusAgent?.state === "failed" ? "risk" : "sec"
            }
        }

        S.TText {
            visible: card.status === "running" && card.stopShows === "refused"
            width: parent.width
            elide: Text.ElideRight
            text: `Couldn't stop: ${String(card.run?.stop?.message ?? "").split("\n")[0]}`
            role: "meta"
            size: 13
            ink: "sec"
        }
    }
}
