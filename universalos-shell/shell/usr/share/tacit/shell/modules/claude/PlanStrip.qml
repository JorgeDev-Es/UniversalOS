import QtQuick
import qs.modules.common
import qs.modules.common.functions
import qs.modules.stratum as S

/**
 * The session's plan, pinned above the message box while a turn works through it: what is done,
 * what it is on now, what is next. A stopped turn, or one that ended with a task never marked done,
 * takes the plan with it; a later turn that updates the plan brings it back. Built from the conversation's own task calls (TaskCreate numbers a
 * task in its result, TaskUpdate moves or deletes it; the older TodoWrite sends the whole list).
 * Folded it is one line, the task in hand; a click unfolds the list.
 * The task in hand shows how long it has been going while the session works: its ring turns only while
 * agent-host reports something (Spinner rests), and a ring held still through a long quiet command read as
 * frozen (2026-10-11).
 */
Rectangle {
    id: strip
    property var items: []
    // the plan as agent-host read it off the items it holds (a lean host sends no items): { tasks, touched }
    property var plan: null
    property bool open: false
    property bool working: false
    property double turnStart: 0      // when the turn in progress began (Conversation.turnStartOf)
    property string sessionId: ""
    // Per session, the plan as it stood when the session last went quiet: not shown again until a task call
    // changes it. A message sent turns the session busy before its row arrives (turnStart is still the last
    // turn's then), and the last turn's plan came back for that moment, then went (2026-10-11).
    property var quiet: ({})
    onWorkingChanged: if (!strip.working) Qt.callLater(() => {
        if (strip.working) return;
        const q = Object.assign({}, strip.quiet);
        q[strip.sessionId] = strip.touched;
        strip.quiet = q;
    })

    readonly property var tasks: {
        if (strip.plan) return strip.plan.tasks;
        let list = [];
        const byId = {};
        for (const it of strip.items) {
            if (it.kind !== "tool" || !it.task) continue;
            if (it.tool === "TaskCreate") {
                const m = /Task #(\d+)/.exec(String(it.result ?? ""));
                const t = { id: m ? m[1] : `new${list.length}`, subject: it.task.subject ?? "", active: it.task.active ?? "", status: "pending", since: 0 };
                byId[t.id] = t;
                list.push(t);
            } else if (it.tool === "TaskUpdate") {
                const t = byId[String(it.task.id ?? "")];
                if (!t) continue;
                if (it.task.status && it.task.status !== t.status && it.task.status === "in_progress") t.since = it.ts ?? 0;
                if (it.task.status) t.status = it.task.status;
                if (it.task.subject) t.subject = it.task.subject;
            } else if (it.tool === "TodoWrite") {
                // the whole list again: a step still in hand keeps the time it started
                const was = list.find(t => t.status === "in_progress");
                list = (it.task.todos ?? []).map((td, i) => ({ id: `t${i}`, subject: td.content ?? "", active: td.activeForm ?? "", status: td.status ?? "pending",
                    since: td.status === "in_progress" ? (was && was.subject === (td.content ?? "") ? was.since : it.ts ?? 0) : 0 }));
            }
        }
        return list.filter(t => t.status !== "deleted");
    }
    // the newest task call: a plan this turn has not touched belongs to a turn that is over
    readonly property double touched: {
        if (strip.plan) return strip.plan.touched;
        for (let i = strip.items.length - 1; i >= 0; i--) {
            const it = strip.items[i];
            if (it.kind === "tool" && it.task) return it.ts ?? 0;
        }
        return 0;
    }
    readonly property int done: strip.tasks.filter(t => t.status === "completed").length
    readonly property var now: strip.tasks.find(t => t.status === "in_progress") ?? strip.tasks.find(t => t.status === "pending") ?? null
    // how long the task in hand has been going, while the session works ("" otherwise)
    property double clock: Date.now()
    Timer { running: strip.visible && (strip.Window.window?.visible ?? true) && strip.working && strip.now?.status === "in_progress"; interval: 1000; repeat: true; triggeredOnStart: true; onTriggered: strip.clock = Date.now() }
    function took(since) {
        if (!strip.working || !since) return "";
        const s = Math.max(0, Math.round((strip.clock - since) / 1000));
        return s < 60 ? `${s}s` : s < 3600 ? `${Math.floor(s / 60)}m ${s % 60}s` : `${Math.floor(s / 3600)}h ${Math.floor(s / 60) % 60}m`;
    }

    visible: strip.working && strip.touched >= strip.turnStart && strip.touched > (strip.quiet[strip.sessionId] ?? -1)
        && strip.tasks.length > 0 && strip.done < strip.tasks.length
    implicitHeight: visible ? (strip.open ? 44 + rows.implicitHeight + 12 : 44) : 0
    radius: S.DS.rGroup
    // Borderless quiet Stratum tray so passive status never competes with the outlined composer box
    color: area.containsMouse ? S.DS.washSubtle : S.DS.washTray
    border.width: 0
    Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }

    MouseArea { id: area; anchors { left: parent.left; right: parent.right; top: parent.top } height: 44; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: strip.open = !strip.open }
    Item {
        anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 16; rightMargin: 14 }
        height: 44
        S.TGlyph { id: glyph; anchors.verticalCenter: parent.verticalCenter; text: "checklist"; size: 17; ink: "accent" }
        S.TText {
            id: label
            anchors { left: glyph.right; leftMargin: 8; verticalCenter: parent.verticalCenter }
            text: "Plan"
            role: "row"
            size: 14
            wght: 500
            ink: "main"
        }
        S.TText {
            id: count
            anchors { left: label.right; leftMargin: 8; verticalCenter: parent.verticalCenter }
            text: `${strip.done} of ${strip.tasks.length} done`
            role: "meta"
            size: 13
            tabular: true
            ink: "sec"
        }
        // Compact segmented progress track: completed = calm muted ink, active = accent partial fill, pending = hairline
        Row {
            id: progBar
            anchors { left: count.right; leftMargin: 10; verticalCenter: parent.verticalCenter }
            spacing: 3
            Repeater {
                model: strip.tasks.slice(0, 10)
                Rectangle {
                    id: pSeg
                    required property var modelData
                    width: Math.max(8, Math.min(18, Math.floor(68 / Math.max(1, Math.min(strip.tasks.length, 10)))))
                    height: 4
                    radius: 2
                    clip: true
                    color: pSeg.modelData.status === "completed" ? ColorUtils.transparentize(S.DS.inkMain, 0.28)
                         : S.DS.washHover
                    Rectangle {
                        visible: pSeg.modelData.status === "in_progress"
                        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                        width: Math.max(4, parent.width * 0.55)
                        radius: parent.radius
                        color: S.DS.accent
                    }
                }
            }
        }
        S.TText {
            anchors { left: progBar.right; leftMargin: 12; right: nowTook.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
            visible: !strip.open && strip.now !== null
            elide: Text.ElideRight
            text: strip.now ? (strip.now.status === "in_progress" && strip.now.active.length ? strip.now.active : `Next: ${strip.now.subject}`) : ""
            role: "row"
            size: 14
            ink: "main"
        }
        S.TText {
            id: nowTook
            anchors { right: chevron.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
            visible: !strip.open && text.length > 0
            text: strip.now && strip.now.status === "in_progress" ? strip.took(strip.now.since) : ""
            role: "meta"
            size: 13
            tabular: true
            ink: "sec"
        }
        S.TGlyph { id: chevron; anchors { right: parent.right; verticalCenter: parent.verticalCenter } text: strip.open ? "expand_less" : "expand_more"; size: 18; ink: "sec" }
    }
    Column {
        id: rows
        visible: strip.open
        anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: 44; leftMargin: 10; rightMargin: 10 }
        spacing: 3
        Repeater {
            model: strip.tasks
            Item {
                id: taskItem
                required property var modelData
                readonly property bool active: taskItem.modelData.status === "in_progress"
                readonly property bool done: taskItem.modelData.status === "completed"
                width: rows.width
                height: 32
                Rectangle {
                    visible: taskItem.active
                    anchors.fill: parent
                    radius: S.DS.rControl
                    color: ColorUtils.transparentize(S.DS.accent, 0.89)
                }
                Item {
                    id: mark
                    x: 8
                    width: 16
                    height: 16
                    anchors.verticalCenter: parent.verticalCenter
                    // Active step: calm glowing accent dot matching SwarmPage working presence
                    Item {
                        visible: taskItem.active
                        anchors.centerIn: parent
                        width: 12; height: 12
                        Rectangle {
                            anchors.centerIn: parent
                            width: 12; height: 12; radius: 6
                            color: ColorUtils.transparentize(S.DS.accent, 0.72)
                        }
                        Rectangle {
                            anchors.centerIn: parent
                            width: 6; height: 6; radius: 3
                            color: S.DS.accent
                        }
                    }
                    S.TGlyph { anchors.centerIn: parent; visible: taskItem.done; text: "check"; size: 15; ink: "meta" }
                    Rectangle {
                        anchors.centerIn: parent
                        visible: !taskItem.active && !taskItem.done
                        width: 6; height: 6; radius: 3
                        color: S.DS.inkFaint
                    }
                }
                S.TText {
                    id: rowTook
                    anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    visible: text.length > 0
                    text: taskItem.active ? strip.took(taskItem.modelData.since) : ""
                    role: "meta"
                    size: 13
                    tabular: true
                    ink: "accent"
                }
                S.TText {
                    anchors { left: mark.right; leftMargin: 10; right: rowTook.visible ? rowTook.left : parent.right; rightMargin: rowTook.visible ? 10 : 8; verticalCenter: parent.verticalCenter }
                    elide: Text.ElideRight
                    text: taskItem.modelData.subject
                    role: "row"
                    size: 14
                    wght: taskItem.active ? 540 : 430
                    ink: taskItem.done ? "faint" : taskItem.active ? "main" : "sec"
                }
            }
        }
    }
}
