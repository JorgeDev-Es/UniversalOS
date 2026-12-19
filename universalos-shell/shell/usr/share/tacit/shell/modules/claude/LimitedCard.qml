import QtQuick
import qs.modules.common
import qs.modules.stratum as S
import "Limits.js" as Limits

/**
 * The plan's limit is used up (Claude Code's rate_limit_event, remembered per account by agent-host): above the box,
 * in the asks' card, which limit and when it comes back; Continue then (the session carries on by itself at the reset,
 * with "Continue"), or another account of the same agent at once (agent-host `set_account`).
 */
Rectangle {
    id: card
    property var limits: null          // agent-host's entry for the session's account
    property var others: []            // [{ id, label }] the agent's other ready accounts
    property bool armed: false         // Continue at the reset is set
    signal armAsked(bool on)
    signal accountAsked(string id, string label)

    readonly property var w: Limits.worst(card.limits)
    readonly property string at: card.w ? Limits.resetWords(card.w.resetsAt) : ""
    readonly property bool wanted: Limits.limited(card.limits)
    visible: card.wanted
    implicitHeight: row.height + 28
    radius: S.DS.rCard
    color: S.DS.washTray

    Item {
        id: row
        anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: 14; leftMargin: 16; rightMargin: 14 }
        height: 32
        S.TGlyph {
            id: glyph
            anchors.verticalCenter: parent.verticalCenter
            text: "schedule"
            size: 17
            ink: card.armed ? "sec" : "attention"
        }
        S.TText {
            anchors { left: glyph.right; leftMargin: 10; right: acts.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
            text: card.armed ? `Your agent will continue at ${card.at}` : Limits.line(card.limits)
            textFormat: Text.PlainText
            elide: Text.ElideRight
            role: "row"
            size: 14
            wght: 520
            ink: "main"
        }
        Row {
            id: acts
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            spacing: 8
            S.TButton {
                visible: card.at.length > 0
                anchors.verticalCenter: parent.verticalCenter
                variant: card.others.length === 0 && !card.armed ? "subtle" : "word"
                compact: true
                muted: card.armed
                text: card.armed ? "Cancel" : `Continue at ${card.at}`
                onClicked: card.armAsked(!card.armed)
            }
            S.TButton {
                visible: card.others.length > 0 && !card.armed
                anchors.verticalCenter: parent.verticalCenter
                variant: "primary"
                pill: true
                compact: true
                text: card.others.length ? `Use ${card.others[0].label}` : ""
                onClicked: card.accountAsked(card.others[0].id, card.others[0].label)
            }
        }
    }
}
