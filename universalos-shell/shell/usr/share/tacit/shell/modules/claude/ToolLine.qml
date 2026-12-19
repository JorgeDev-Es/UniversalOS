import QtQuick
import QtQuick.Controls
import Quickshell
import qs.modules.common
import qs.modules.tacit
import qs.modules.stratum as S
import "ActivityWords.js" as Words

// One tool call as a single quiet line (icon, name, muted detail).
// A call with something to show turns its icon into a chevron on hover; a click opens it in
// a borderless tonal well: the diff for an edit, the start of the output otherwise. Edits carry
// their line counts in success/risk tones and, on hover or focus, a button to open the file.
Item {
    id: line
    property var item: ({})
    // Whether the output is open is the conversation's to keep (by call id): this line is rebuilt
    // whenever the group updates and dropped when it scrolls far out of view.
    property var openIds: null
    property bool selfOpen: false      // a call the transcript gave no id to
    readonly property string callId: line.openIds ? (line.item.id ?? "") : ""
    property bool alone: false        // the only step of its line: opening the line opens it
    readonly property bool open: line.alone || (line.callId.length ? line.openIds[line.callId] === true : line.selfOpen)
    signal toggled(string key)
    property bool running: false       // the step the agent is on right now
    property var viewer: null          // MediaViewer for images
    property var files: null           // the side panel, where a file opens (Ctrl: in editor)
    property bool calm: false          // true: accent for added, meta for removed; default is success and risk
    readonly property bool chose: line.item.tool === "mcp__tacit__choose"     // Tacit's Choose: the things themselves, picked
    readonly property bool marked: line.item.tool === "mcp__tacit__mark"      // what the agent took from your words, on a place
    readonly property bool claimed: line.item.tool === "mcp__tacit__claim"    // what its work makes true, checked by you
    readonly property bool waited: line.item.tool === "mcp__tacit__wait"      // waiting for its helpers
    readonly property bool asked: line.item.tool === "AskUserQuestion" || line.chose
    readonly property string headline: line.waited ? (line.item.error ? "Couldn't wait for its helpers" : line.hasResult ? "Its helpers finished" : line.running ? "Waiting for its helpers" : "Stopped waiting") : line.claimed ? String(line.item.claim?.words ?? line.item.summary ?? "") : line.marked ? `Noted on ${String(line.item.mark?.path ?? "").replace(/\/+$/, "").split("/").pop()}`
        : line.asked ? (line.item.summary ?? "") : (line.item.desc ?? "")
    // a question's answer, from the tool result: "…"="Blue"
    readonly property string answer: {
        if (!line.asked) return "";
        if (line.chose) {
            const r = line.item.result ?? "";
            const n = /chose these (\d+)/.exec(r);
            return n ? `${line.item.choose?.verb ? line.item.choose.verb + " " : "You chose "}${n[1]}` : /left this choice to you/.test(r) ? "Left to the agent" : /chose none/.test(r) ? "None" : "";
        }
        const out = [];
        const re = /"[^"]*"="([^"]*)"/g;
        let m;
        while ((m = re.exec(line.item.result ?? "")) !== null) out.push(m[1]);
        return out.join(" · ");
    }
    readonly property var pictures: line.item.images ?? []
    readonly property bool hasDiff: (line.item.old ?? "").length > 0 || (line.item.new ?? "").length > 0 || (line.item.patch ?? "").length > 0
    readonly property bool hasResult: (line.item.result ?? "").length > 0
    readonly property bool opens: line.hasDiff || line.hasResult
    readonly property string file: line.item.files && line.item.files.length === 1 ? line.item.files[0].path
        : line.item.tool === "Read" && (line.item.summary ?? "").length ? line.item.summary.replace(/^~(?=\/)/, Quickshell.env("HOME")) : ""
    readonly property int added: (line.item.files ?? []).reduce((n, f) => n + (f.add ?? 0), 0)
    readonly property int removed: (line.item.files ?? []).reduce((n, f) => n + (f.del ?? 0), 0)
    // Opening and closing run on this one value: the body's height, its clip and its fade all follow
    // it, so the lines below move with the content. It changes only on a click; a body that grows
    // while open (a result coming in) grows at once.
    property real progress: line.open ? 1 : 0
    Behavior on progress { NumberAnimation { duration: S.DS.dur(240); easing.type: Easing.OutCubic } }
    readonly property bool shown: line.progress > 0
    // a question still waiting for its answer: the card above the box asks it, so the line waits unseen until
    // the answer comes (then it says "Asked" and the answer)
    readonly property bool held: line.asked && line.running && !line.hasResult
    visible: !line.held
    implicitHeight: line.held ? 0 : row.height + (line.pictures.length ? thumbs.height + 8 : 0) + (body.height + 6) * line.progress

    function toggle() {
        if (!line.opens) return;
        if (line.callId.length) line.toggled(line.callId);
        else line.selfOpen = !line.selfOpen;
    }
    // at the edit: the first line of what was written is found in the file
    function openFile(ctrl) {
        const find = ((line.item.new ?? "").split("\n").find(l => l.trim().length) ?? "").trim();
        if (line.files && !ctrl) line.files.openFile(line.file, 0, find);
        else Quickshell.execDetached([`${Directories.tacitBin}/code-file`, line.file, "0", find]);
    }

    function glyph(t) {
        switch (t) {
        case "Bash": case "shell": case "shell_command": case "exec_command": case "TaskOutput": case "TaskStop": case "manage_task": return "terminal";
        case "Edit": case "MultiEdit": case "NotebookEdit": case "apply_patch": case "patch": return "edit_note";
        case "Write": return "note_add";
        case "Read": case "view_image": return "description";
        case "Grep": case "Glob": case "grep": case "find": case "ls": case "list": return "manage_search";
        case "WebSearch": case "WebFetch": case "websearch": case "codesearch": return "language";
        case "Agent": case "Task": return "subdirectory_arrow_right";
        case "Workflow": return "account_tree";
        case "Swarm": return "hub";
        case "SwarmPost": return "forum";
        case "SwarmBoard": return "inbox";
        case "SwarmWait": return "schedule";
        case "Skill": return "bolt";
        case "TodoWrite": case "update_plan": return "checklist";
        case "AskUserQuestion": case "mcp__tacit__choose": return "help";
        case "mcp__tacit__mark": return "push_pin";
        case "mcp__tacit__claim": return "checklist";
        case "mcp__tacit__wait": return "schedule";
        case "mcp__tacit__hand_over": case "mcp__tacit__children": return Words.glyph("tool:" + t);
        }
        return "build";
    }
    function label(t) {
        switch (t) {
        case "Bash": case "shell": case "shell_command": case "exec_command": case "TaskOutput": case "TaskStop": return "Command";
        case "manage_task": return "Task";
        case "Grep": case "Glob": case "WebSearch": case "grep": case "find": case "ls": case "list": case "websearch": case "codesearch": return "Search";
        case "WebFetch": return "Fetch";
        case "apply_patch": case "patch": case "MultiEdit": return "Edit";
        case "TodoWrite": case "update_plan": return "Plan";
        case "Agent": case "Task": return "Agent";
        case "Workflow": return "Workflow";
        case "Swarm": return "Swarm";
        case "SwarmPost": return "Board";
        case "SwarmBoard": return "Board";
        case "SwarmWait": return "Swarm";
        case "AskUserQuestion": case "mcp__tacit__choose": return "Asked";
        case "mcp__tacit__mark": return "Noted";
        case "mcp__tacit__claim": return "To check";
        case "mcp__tacit__wait": return "Waited";
        }
        return Words.label(t);
    }

    Item {
        id: row
        width: parent.width
        height: 34
        HoverHandler { id: hover }
        activeFocusOnTab: line.opens || line.file.length > 0
        Keys.onReturnPressed: e => { if (line.opens) line.toggle(); else if (line.file.length) line.openFile(e.modifiers & Qt.ControlModifier); }
        Keys.onEnterPressed: e => { if (line.opens) line.toggle(); else if (line.file.length) line.openFile(e.modifiers & Qt.ControlModifier); }
        Keys.onSpacePressed: if (line.opens) line.toggle()

        Rectangle {
            anchors { fill: parent; leftMargin: -6; rightMargin: -6 }
            radius: S.DS.rControl
            color: (hover.hovered || row.activeFocus) && line.opens ? S.DS.washHover : "transparent"
            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
        }
        S.TGlyph {
            id: icon
            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
            visible: !line.running
            text: line.item.error ? "error" : (line.opens && (hover.hovered || row.activeFocus || line.open) ? (line.open ? "expand_more" : "chevron_right") : line.glyph(line.item.tool))
            size: 17
            ink: line.item.error ? "risk" : "sec"
        }
        LiveDot {
            visible: line.running
            anchors { horizontalCenter: icon.horizontalCenter; verticalCenter: parent.verticalCenter }
        }
        ShineText {
            id: name
            anchors { left: icon.right; leftMargin: 6; verticalCenter: parent.verticalCenter }
            width: Math.max(0, Math.min(implicitWidth, row.width * (line.headline.length ? 0.62 : 0.3), row.width - 23 - trailing.width - (trailing.width > 0 ? 8 : 0)))
            text: line.headline.length ? line.headline : line.label(line.item.tool)
            pixelSize: 14
            wght: 520
            active: line.running
            rests: true
            color: line.running ? S.DS.inkMain : S.DS.inkSec
        }
        S.TText {
            anchors { left: name.right; leftMargin: 8; right: trailing.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
            text: line.waited ? "" : line.asked ? (line.answer.length ? `→ ${line.answer}` : "") : line.marked ? (line.item.mark?.note ?? line.item.summary ?? "") : line.claimed ? String(line.item.claim?.check ?? "") : (line.item.summary ?? "")
            // a command, never markup: as rich text a "<h1>" in a grep became a heading and the lines spilled over the rows around
            textFormat: Text.PlainText
            maximumLineCount: 1
            elide: Text.ElideRight
            role: line.headline.length && !line.asked && !line.marked ? "mono" : "row"
            size: line.headline.length ? 13 : 14
            ink: "meta"
        }
        MouseArea {
            anchors.fill: parent
            cursorShape: line.opens ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: line.toggle()
        }
        Row {
            id: trailing
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            spacing: 6
            S.TText {
                visible: line.added > 0
                anchors.verticalCenter: parent.verticalCenter
                text: `+${line.added}`
                role: "mono"
                size: 13
                tabular: true
                ink: line.calm ? "accent" : "success"
            }
            S.TText {
                visible: line.removed > 0
                anchors.verticalCenter: parent.verticalCenter
                text: `−${line.removed}`
                role: "mono"
                size: 13
                tabular: true
                ink: line.calm ? "meta" : "risk"
            }
            S.TGlyph {
                id: openIcon
                visible: line.file.length > 0 && (hover.hovered || line.open || row.activeFocus || openIcon.activeFocus)
                anchors.verticalCenter: parent.verticalCenter
                text: "open_in_new"
                size: 15
                activeFocusOnTab: true
                Keys.onReturnPressed: e => line.openFile(e.modifiers & Qt.ControlModifier)
                Keys.onEnterPressed: e => line.openFile(e.modifiers & Qt.ControlModifier)
                Keys.onSpacePressed: e => line.openFile(e.modifiers & Qt.ControlModifier)
                ink: openArea.containsMouse || openIcon.activeFocus ? "main" : "sec"
                MouseArea {
                    id: openArea
                    anchors { fill: parent; margins: -6 }
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: m => line.openFile(m.modifiers & Qt.ControlModifier)
                }
                S.TTooltip { text: line.files ? "Open (Ctrl: in editor)" : "Open in editor"; hovered: openArea.containsMouse }
            }
        }
    }

    Thumbs {
        id: thumbs
        visible: line.pictures.length > 0
        anchors { top: row.bottom; topMargin: 4; left: parent.left; leftMargin: 23; right: parent.right }
        paths: line.pictures
        viewer: line.viewer
    }

    Item {
        id: reveal
        visible: line.shown
        clip: line.progress < 1
        anchors { top: line.pictures.length ? thumbs.bottom : row.bottom; topMargin: line.pictures.length ? 6 : 4; left: parent.left; right: parent.right }
        height: body.height * line.progress

        Item {
            id: body
            opacity: line.progress
            anchors { top: parent.top; left: parent.left; leftMargin: 12; right: parent.right }
            height: line.hasDiff ? diffView.implicitHeight + 6 : Math.min(outCol.implicitHeight, 320) + 20

            Rectangle {
                visible: !line.hasDiff
                anchors.fill: parent
                radius: S.DS.rControl
                color: S.DS.washWell
            }

            DiffView {
                id: diffView
                visible: line.hasDiff
                anchors { left: parent.left; right: parent.right; top: parent.top }
                height: implicitHeight
                item: line.shown && line.hasDiff ? line.item : ({})
                calm: line.calm
            }

            Flickable {
                id: resultFlick
                visible: !line.hasDiff
                anchors { fill: parent; leftMargin: 12; rightMargin: 12; topMargin: 10; bottomMargin: 10 }
                clip: true
                contentHeight: outCol.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
                GlideWheel { view: resultFlick; chain: true; gain: 1.6; gainPerSpeed: 3; gainMax: 6 }

                Column {
                    id: outCol
                    width: parent.width
                    spacing: 8
                    // the whole command as written, when the row's one line could not hold it
                    S.TText {
                        visible: text.length > 0
                        width: parent.width
                        text: line.shown && (line.item.input ?? "").length ? line.item.input : ""
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        role: "mono"
                        size: 13
                        ink: "main"
                    }
                    S.TText {
                        id: resultText
                        width: parent.width
                        text: line.shown ? (line.item.result ?? "") : ""
                        textFormat: Text.PlainText   // what the tool printed, as printed (a fetched page is not rendered)
                        wrapMode: Text.Wrap
                        role: "mono"
                        size: 13
                        ink: "sec"
                    }
                }
            }
        }
    }
}
