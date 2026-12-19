import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S
import "ActivityWords.js" as Words

// A turn's steps between two pieces of prose, as plain lines by kind: "Ran 4 commands",
// "Edited notes.txt", "Read 5 files" (how Claude Desktop and ChatGPT show work). A line opens to
// its steps, commands and diffs as ToolLine and ThinkingLine draw them. While the agent works,
// the last line carries the ring and names the step it is on.
Item {
    id: group
    property var tools: []
    // Which lines are open is the conversation's to keep (by their first step's id): the group
    // is rebuilt whenever the turn updates.
    property var openIds: null
    property var selfOpen: ({})       // lines whose steps carry no ids
    signal toggled(string key)
    property bool runningLast: false   // the group's last step is the one running now
    property var runningIds: []        // or: the steps running now, by id (several can run at once)
    property bool asking: false        // ...and it waits for your answer (a permission or question card)
    property var viewer: null
    property var files: null
    property bool calm: false          // true: sand and meta (ToolLine, DiffView); the owner's choice is green and red
    property bool editsSaid: false     // the turn's changes line says its edits: their lines go
    // a lean row (agent-host "lean"): its steps carry what their lines show while closed; an opened line's steps are
    // drawn from the row as built (`full`, read when a line opens: anyOpen)
    property bool cut: false
    property var full: null
    readonly property bool anyOpen: group.lines.some(l => group.isOpen(l.key))
    // the step at `i` in tools, as built: its output, input and diff (the same step in `full`, else the step as sent; a
    // lean step says "thinking" or nothing: a tool)
    function fullAt(i, s) {
        const f = group.full ? group.full[i] : undefined;
        return f && (f.id ?? "") === (s.id ?? "") && (f.kind === "thinking") === (s.kind === "thinking") ? f : s;
    }

    // consecutive steps of one kind make one line. A finished thought folds into the step it leads to (the last
    // line when nothing follows it): shown as its own line it said what the agent's next sentence said again
    // (owner 2026-11-05: "fold them"); it opens with that line. Only a group of thoughts alone keeps a line.
    // `at`: each step's place in tools (QML hands back copies of these objects: the place finds it in `full`)
    readonly property var lines: {
        const out = [];
        let held = [], heldAt = [];
        const tools = group.tools;
        for (let i = 0; i < tools.length; i++) {
            const it = tools[i];
            if (it.kind === "thinking") { held.push(it); heldAt.push(i); continue; }
            const last = out[out.length - 1];
            // a step you said no to stands alone ("Push the fix · you said no"): inside "Ran 2 commands" it read as run
            const k = group.heldPush(it) ? "held" : group.refused(it) ? "no" : Words.kind(it);
            if (k === "no" || k === "held") { out.push({ k: k, steps: held.concat([it]), at: heldAt.concat([i]) }); held = []; heldAt = []; continue; }
            if (last && last.k === k) { last.steps = last.steps.concat(held, [it]); last.at = last.at.concat(heldAt, [i]); }
            else out.push({ k: k, steps: held.concat([it]), at: heldAt.concat([i]) });
            held = [];
            heldAt = [];
        }
        if (held.length) {
            const last = out[out.length - 1];
            if (last) { last.steps = last.steps.concat(held); last.at = last.at.concat(heldAt); }
            else out.push({ k: "think", steps: held, at: heldAt });
        }
        const shown = group.editsSaid ? out.filter(l => l.k !== "edit" || l.steps.some(s => s.error === true)) : out;
        return shown.map((l, i) => Object.assign(l, {
            key: (() => { const f = l.steps.find(s => s.kind !== "thinking") ?? l.steps[0]; return (f.id ?? "").length ? `line:${f.id}` : `line#${i}`; })(),
            // a denied or failed edit changed nothing
            add: l.steps.reduce((a, s) => a + (s.error === true ? 0 : (s.files ?? []).reduce((b, f) => b + (f.add ?? 0), 0)), 0),
            del: l.steps.reduce((a, s) => a + (s.error === true ? 0 : (s.files ?? []).reduce((b, f) => b + (f.del ?? 0), 0)), 0),
            // a step you said no to is not a failure: it is said as yours, without the error mark
            error: l.steps.some(s => s.error === true && !group.refused(s)),
            failed: l.steps.filter(s => s.error === true && !group.refused(s)).length,
            denied: l.steps.filter(s => group.refused(s) && !group.heldPush(s)).length,
            waits: l.steps.filter(s => group.heldPush(s)).length
        }));
    }
    // the last one: agent-host's own wording when the app sent none (every deny from Praxis before 11-08); a lean step says
    // it in `held` and `refused` (its result stays in the host)
    function heldPush(s) { return s.error === true && (s.held === true || /pushing waits until the person keeps/i.test(String(s.result ?? ""))); }
    function refused(s) { return s.error === true && (s.refused === true || /doesn't want to proceed|tool use was rejected|user denied|denied in the claude app|pushing waits until the person keeps/i.test(String(s.result ?? ""))); }
    function isOpen(key) { return group.openIds && !key.startsWith("line#") ? group.openIds[key] === true : group.selfOpen[key] === true; }
    function toggle(key) {
        if (group.openIds && !key.startsWith("line#")) group.toggled(key);
        else group.selfOpen = Object.assign({}, group.selfOpen, { [key]: !group.selfOpen[key] });
    }

    // no animation of its own: each line opens on its own progress, and the group's height follows
    implicitHeight: col.implicitHeight + 4

    Column {
        id: col
        width: parent.width
        Repeater {
            model: group.lines
            delegate: Column {
                id: lineCol
                required property var modelData
                required property int index
                readonly property bool open: group.isOpen(modelData.key)
                // opening and closing, as a tool line does: height, clip and fade on one value
                property real progress: open ? 1 : 0
                Behavior on progress { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
                readonly property bool shown: progress > 0
                // a thought folded into the line has no result of its own: it never makes the line live, nor is it the
                // step the line is on (a trailing one blanked the line's words)
                readonly property var acts: modelData.steps.filter(s => s.kind !== "thinking")
                readonly property var running: group.runningIds.length ? acts.filter(s => group.runningIds.includes(s.id)) : []
                readonly property bool live: (group.runningLast && index === group.lines.length - 1) || running.length > 0
                // the step it is on: the newest still running, else the newest
                readonly property var now: running.length ? running[running.length - 1] : acts.length ? acts[acts.length - 1] : modelData.steps[modelData.steps.length - 1]
                // one action whose words start with a verb: those words, in the line's tense ("Ran the tests")
                readonly property string own: modelData.k === "run" && acts.length === 1 ? Words.tensed(acts[0].desc ?? "", !live) : ""
                // plain-language descriptions of finished actions (never dump raw shell strings on collapsed rows)
                readonly property string runNotes: modelData.k === "run" && acts.length > 1
                    ? acts.map(s => String(s.desc ?? "").trim()).filter(c => c.length).slice(0, 3).join(" · ")
                    : ""
                width: col.width
                // the step a permission or question card holds: the card right above the box says it once
                visible: !(live && group.asking)

                Item {
                    id: lineRow
                    width: parent.width
                    height: 30
                    HoverHandler { id: hov }
                    activeFocusOnTab: true
                    Keys.onReturnPressed: group.toggle(lineCol.modelData.key)
                    Keys.onEnterPressed: group.toggle(lineCol.modelData.key)
                    Keys.onSpacePressed: group.toggle(lineCol.modelData.key)
                    Rectangle {
                        anchors { fill: parent; leftMargin: -6; rightMargin: -6 }
                        radius: S.DS.rControl
                        color: hov.hovered || lineRow.activeFocus ? S.DS.washHover : "transparent"
                        Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                    }
                    S.TFocusRing {
                        anchors { fill: parent; leftMargin: -6; rightMargin: -6 }
                        shown: lineRow.activeFocus && S.DS.keyboardNavActive
                        corner: S.DS.rControl
                    }
                    S.TGlyph {
                        id: mark
                        anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                        visible: !lineCol.live
                        text: hov.hovered || lineRow.activeFocus || lineCol.open ? (lineCol.open ? "expand_more" : "chevron_right") : (lineCol.modelData.error ? "error" : Words.glyph(lineCol.modelData.k))
                        size: 16
                        ink: lineCol.modelData.error && !hov.hovered && !lineRow.activeFocus ? "risk"
                           : (hov.hovered || lineRow.activeFocus || lineCol.open ? "main" : "meta")
                    }
                    LiveDot { anchors.centerIn: mark; visible: lineCol.live }
                    S.TText {
                        id: says
                        anchors { left: parent.left; leftMargin: 24; verticalCenter: parent.verticalCenter }
                        width: Math.max(0, Math.min(implicitWidth, parent.width - 24 - (counts.visible ? counts.implicitWidth + 8 : 0)))
                        textFormat: Text.PlainText
                        maximumLineCount: 1
                        elide: Text.ElideRight
                        // a failed or denied step is said, not only marked: its details are folded
                        readonly property string outcome: (lineCol.modelData.failed > 0 ? (lineCol.own.length ? " · failed" : ` · ${lineCol.modelData.failed} failed`) : "")
                            + (lineCol.modelData.denied > 0 ? " · you said no" : "") + (lineCol.modelData.waits > 0 ? " · waits until you keep" : "")
                        text: lineCol.own.length && !(lineCol.live && group.asking) ? lineCol.own + outcome
                            // one action whose words the tense cannot take: the agent's own words for it
                            : !lineCol.live ? (lineCol.modelData.k === "run" && lineCol.acts.length === 1 && String(lineCol.acts[0].desc ?? "").length
                                               ? lineCol.acts[0].desc : Words.says(lineCol.modelData.k, lineCol.modelData.steps)) + outcome
                            : group.asking ? "Waiting for you" : Words.doing(lineCol.modelData.k, lineCol.modelData.steps)
                        role: "row"
                        size: 13.5
                        wght: lineCol.live ? 500 : 450
                        ink: lineCol.live ? "main" : "sec"
                    }
                    Row {
                        id: counts
                        anchors { left: says.right; leftMargin: 8; verticalCenter: parent.verticalCenter }
                        spacing: 6
                        visible: lineCol.modelData.k === "edit" && (lineCol.modelData.add + lineCol.modelData.del) > 0
                        S.TText { text: `+${lineCol.modelData.add}`; visible: lineCol.modelData.add > 0; role: "mono"; size: 12.5; tabular: true; wght: 480; ink: group.calm ? "accent" : "success" }
                        S.TText { text: `−${lineCol.modelData.del}`; visible: lineCol.modelData.del > 0; role: "mono"; size: 12.5; tabular: true; wght: 480; ink: group.calm ? "meta" : "risk" }
                    }
                    // the step it is on, while it works; a thought's first words, as ThinkingLine has them
                    readonly property bool thought: lineCol.modelData.k === "think" && !lineCol.live
                    readonly property bool ran: lineCol.modelData.k === "run" && !lineCol.live && lineCol.runNotes.length > 0
                    S.TText {
                        anchors { left: counts.visible ? counts.right : says.right; leftMargin: 10; right: parent.right; verticalCenter: parent.verticalCenter }
                        visible: (lineCol.live || parent.thought || parent.ran) && text.length > 0 && !lineCol.open
                        elide: Text.ElideRight
                        text: lineCol.now.kind === "thinking" ? (parent.thought ? (lineCol.modelData.steps[0].text ?? "").replace(/\s+/g, " ").trim() : "")
                            : parent.ran ? lineCol.runNotes
                            : (lineCol.now.desc ?? lineCol.now.summary ?? "")
                        // plain text always so angle brackets in a step never render as markup
                        textFormat: Text.PlainText
                        maximumLineCount: 1
                        role: "meta"
                        size: 13
                        ink: parent.thought || parent.ran ? "meta" : "sec"
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onPressed: S.DS.markPointer()
                        onClicked: group.toggle(lineCol.modelData.key)
                    }
                }
                // the steps themselves, softly indented when the line is open (zero vertical hairline clutter)
                Item {
                    visible: lineCol.shown
                    clip: lineCol.progress < 1
                    opacity: lineCol.progress
                    width: parent.width
                    height: (steps.implicitHeight + 6) * lineCol.progress
                    Column {
                        id: steps
                        anchors { left: parent.left; leftMargin: 24; right: parent.right; top: parent.top; topMargin: 2 }
                        spacing: 2
                        Repeater {
                            // a lean row's steps once the row as built is in (a moment after the line opens)
                            model: lineCol.shown && (!group.cut || group.full !== null) ? lineCol.modelData.steps : []
                            delegate: Loader {
                                required property var modelData
                                required property int index
                                readonly property var step: group.fullAt(lineCol.modelData.at[index], modelData)
                                width: steps.width
                                sourceComponent: modelData.kind === "thinking" ? thinkStep : toolStep
                                Component { id: thinkStep; ThinkingLine { text: step.text ?? ""; bare: lineCol.modelData.k === "think"; openIds: group.openIds; onToggled: key => group.toggled(key) } }
                                Component { id: toolStep; ToolLine { item: step; alone: lineCol.acts.length === 1; openIds: group.openIds; onToggled: key => group.toggled(key); viewer: group.viewer; files: group.files; calm: group.calm; running: lineCol.live && (group.runningIds.length ? group.runningIds.includes(modelData.id) : index === lineCol.modelData.steps.length - 1) } }
                            }
                        }
                    }
                }
            }
        }
    }
}
