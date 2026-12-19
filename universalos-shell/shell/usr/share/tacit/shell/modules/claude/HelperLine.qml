import QtQuick
import qs.modules.stratum as S

/**
 * A helper your agent handed work to (agent-host runs it as a session of its own): its title,
 * what it is doing now (working, needs you, done, stopped), and a click that opens its session,
 * where its asks are answered. While it works, the conversation's working dot; when it needs you,
 * the needs-you words in accent ink.
 */
Item {
    id: line
    property var item: null            // the hand_over step
    property var live: null            // agent-host's summary of the helper's session, while it runs
    signal opened(string id)
    signal stopAsked(string id)

    readonly property string childId: line.item?.handOver?.id || (/\(([0-9a-f]{8}-[0-9a-f-]{27,})\)/.exec(String(line.item?.result ?? ""))?.[1] ?? "")
    readonly property string title: line.item?.handOver?.title || line.item?.summary || "Helper"
    readonly property string state: !line.childId.length ? (line.item?.result === undefined ? "starting" : line.item?.error ? "unstarted" : "")
        : (line.live?.pending ?? []).length ? "needs" : line.live?.state === "working" ? "working"
        : (line.live?.outcome ?? "") || (line.live ? "done" : "ended")
    readonly property string words: ({ starting: "Starting", unstarted: "Couldn't start", needs: "Needs you", working: "Working", done: "Finished",
                                       failed: "Couldn't finish", stopped: "Stopped", ended: "Not running",
                                       limited: `Paused${line.live?.limited?.resetsAt ? " until " + Qt.formatTime(new Date(line.live.limited.resetsAt * 1000), "HH:mm") : ""}` })[line.state] ?? ""

    implicitHeight: 34
    width: parent ? parent.width : 0

    Rectangle {
        anchors { fill: parent; leftMargin: -6; rightMargin: -6 }
        radius: S.DS.rControl
        color: rowArea.containsMouse && line.childId.length > 0 ? S.DS.washHover : "transparent"
        Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
    }

    Item {
        id: mark
        width: 17; height: 17
        anchors.verticalCenter: parent.verticalCenter
        S.TGlyph {
            anchors.centerIn: parent
            visible: line.state !== "working"
            text: line.state === "failed" || line.state === "unstarted" ? "error" : "subdirectory_arrow_right"
            size: 17
            ink: line.state === "failed" || line.state === "unstarted" ? "risk" : "sec"
        }
        LiveDot { anchors.centerIn: parent; visible: line.state === "working" }
    }

    S.TText {
        id: name
        anchors { left: mark.right; leftMargin: 8; verticalCenter: parent.verticalCenter }
        width: Math.min(implicitWidth, parent.width * 0.6)
        text: line.title
        textFormat: Text.PlainText
        elide: Text.ElideRight
        role: "row"
        size: 14
        wght: 520
        ink: "main"
    }

    S.TText {
        anchors { left: name.right; leftMargin: 10; right: stopBtn.visible ? stopBtn.left : parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
        text: line.words
        elide: Text.ElideRight
        role: "meta"
        size: 13
        wght: line.state === "needs" ? 520 : 450
        ink: line.state === "needs" ? "accent"
           : (line.state === "failed" || line.state === "unstarted") ? "risk"
           : "meta"
    }

    // while it works: Stop, here, without opening it
    S.TButton {
        id: stopBtn
        visible: line.state === "working" || line.state === "needs"
        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
        text: "Stop"
        variant: "word"
        compact: true
        z: 1
        onClicked: line.stopAsked(line.childId)
    }

    MouseArea {
        id: rowArea
        anchors.fill: parent
        enabled: line.childId.length > 0
        hoverEnabled: true
        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: line.opened(line.childId)
    }
}
