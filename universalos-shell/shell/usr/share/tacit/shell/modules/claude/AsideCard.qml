import QtQuick
import QtQuick.Controls
import qs.modules.stratum as S

/**
 * Asked aside: questions about the work put to the session without touching its conversation.
 * It answers from what it knows so far, even mid-turn, and nothing is added to the transcript.
 * Follow-ups carry the earlier questions and answers.
 * Above the message box, in a borderless tonal tray; close puts the thread away.
 */
Rectangle {
    id: card
    property var thread: []          // [{ question, response, pending, error }]
    signal closed()

    visible: card.thread.length > 0
    implicitHeight: visible ? Math.min(head.height + 10 + body.implicitHeight, 320) + 24 : 0
    radius: S.DS.rCard
    color: S.DS.washTray

    Item {
        id: head
        anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: 10; leftMargin: 14; rightMargin: 8 }
        height: 28

        Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8
            S.TGlyph { text: "chat"; size: 16; ink: "meta"; anchors.verticalCenter: parent.verticalCenter }
            S.TText { text: "Aside"; role: "row"; size: 14; wght: 540; ink: "main"; anchors.verticalCenter: parent.verticalCenter }
            S.TText { text: "Not added to the conversation"; role: "meta"; size: 13; ink: "meta"; anchors.verticalCenter: parent.verticalCenter }
        }

        S.TButton {
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            icon: "close"
            variant: "word"
            compact: true
            muted: true
            tooltip: "Close aside"
            onClicked: card.closed()
        }
    }

    Flickable {
        id: flick
        anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: parent.bottom; topMargin: 8; leftMargin: 14; rightMargin: 14; bottomMargin: 12 }
        contentHeight: body.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }
        // the newest answer stays in view as it arrives
        onContentHeightChanged: flick.contentY = Math.max(0, flick.contentHeight - flick.height)

        Column {
            id: body
            width: flick.width
            spacing: 12

            Repeater {
                model: card.thread
                Column {
                    required property var modelData
                    width: body.width
                    spacing: 4

                    S.TText {
                        width: parent.width
                        wrapMode: Text.Wrap
                        text: modelData.question
                        role: "row"
                        size: 14
                        wght: 520
                        ink: "main"
                    }

                    Row {
                        visible: modelData.pending === true
                        spacing: 8
                        Spinner { implicitSize: 14; colShape: S.DS.accent; anchors.verticalCenter: parent.verticalCenter }
                        S.TText { text: "Thinking…"; role: "row"; size: 14; ink: "sec"; anchors.verticalCenter: parent.verticalCenter }
                    }

                    S.TText {
                        visible: (modelData.error ?? "").length > 0
                        width: parent.width
                        wrapMode: Text.Wrap
                        text: modelData.error ?? ""
                        role: "meta"
                        size: 13
                        ink: "risk"
                    }

                    ClaudeText {
                        visible: (modelData.response ?? "").length > 0
                        width: parent.width
                        markdown: modelData.response ?? ""
                    }
                }
            }
        }
    }
}
