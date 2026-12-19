import QtQuick
import Quickshell
import qs.modules.stratum as S

/**
 * What Praxis needs before it can hold a conversation, said plainly where the conversation would
 * be. With a host that keeps accounts nothing is drawn here: the line above the box says what an
 * agent needs, and its Set up opens the agent cove. With an older host, which runs every
 * conversation through Claude Code: Claude Code installed, and signed in.
 * The parent shows this while `shown`; `form` "claude" stands in for the conversation and its box.
 */
Item {
    id: notice
    property var accounts: null       // AccountsModel
    property string need: ""          // missing | signedOut: Claude Code, read when the host keeps no accounts
    property string hostNote: ""      // reconnecting | unreachable | outdated, as the window's host line
    property real reserve: 0          // the height the box and its open cove take at the bottom
    property bool checking: false     // the CLI is being asked now (the window asks by itself every few seconds too)
    property bool asked: false        // ...and it was asked by "Check again"
    onCheckingChanged: if (!notice.checking) notice.asked = false
    signal recheck()

    readonly property var link: notice.accounts?.link ?? null
    // the host has said which agents there are, on this connection or before it dropped
    readonly property bool heard: Object.keys(notice.accounts?.agents ?? {}).length > 0
    // every agent-host hello carries its version: none yet means no host has answered since start
    readonly property bool answered: (notice.link?.hostVersion ?? "").length > 0
    // While the host is away or reconnecting its last word stands, until it answers as an older host.
    readonly property bool managed: !!notice.accounts && (notice.accounts.available
        || (notice.heard && !(notice.link?.connected && notice.link?.protoMismatch)))
    // With an AccountsModel, Claude Code alone counts only once a host has answered without
    // accounts or none can be reached; until then whether the host keeps accounts is not known.
    readonly property bool claudeOnly: !notice.accounts || notice.answered || notice.hostNote === "unreachable"
    // With a host that keeps accounts nothing is drawn here: the line above the box says it, once (owner, 2026-11-05)
    readonly property string want: notice.managed ? ""
        : notice.need.length > 0 && notice.claudeOnly ? "claude" : ""
    // `want` once the event that changed it is over: the model takes a state push one property at
    // a time, and between its agents and its accounts no agent is ready
    property string settled: ""
    readonly property string form: notice.settled     // claude | ""
    onWantChanged: Qt.callLater(notice.settle)
    function settle() { notice.settled = notice.want; }
    readonly property bool shown: notice.form === "claude"
    // Managed host with no ready agent yet: Assistant & Projects both show ONE clean line above the composer
    readonly property bool needsAgentSetup: notice.managed && !!notice.accounts && !notice.accounts.anyReady
    readonly property string oneLineSetup: notice.needsAgentSetup ? "No agent is set up yet · Set up" : ""
    Component.onCompleted: Qt.callLater(notice.settle)

    readonly property string installCommand: "curl -fsSL https://claude.ai/install.sh | bash"
    property bool copied: false

    Column {
        visible: notice.form === "claude"
        anchors.centerIn: parent
        width: Math.min(460, parent.width - 48)
        spacing: 14

        S.TGlyph {
            text: notice.need === "missing" ? "download" : "login"
            size: 28
            ink: "sec"
        }

        S.TText {
            width: parent.width
            wrapMode: Text.Wrap
            text: notice.need === "missing" ? "Claude Code isn't installed" : "Sign in to Claude"
            role: "section"
            size: 18
            wght: 560
            ink: "main"
        }

        S.TText {
            width: parent.width
            wrapMode: Text.Wrap
            lineHeight: 1.35
            text: notice.need === "missing"
                ? "Install Claude Code with this command, then check again."
                : "Claude Code is installed but not signed in. Sign in once and Praxis will detect it automatically."
            role: "row"
            size: 14
            ink: "sec"
        }

        // Borderless tonal install command line with click-to-copy
        Rectangle {
            visible: notice.need === "missing"
            width: parent.width
            height: 40
            radius: S.DS.rCard
            color: copyArea.containsMouse ? S.DS.washSubtle : S.DS.washTray
            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }

            S.TText {
                anchors { left: parent.left; leftMargin: 14; right: copyGlyph.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                elide: Text.ElideRight
                text: notice.installCommand
                role: "mono"
                size: 13
                ink: "main"
            }

            S.TGlyph {
                id: copyGlyph
                anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                text: notice.copied ? "check" : "content_copy"
                size: 16
                ink: notice.copied ? "accent" : copyArea.containsMouse ? "main" : "sec"
            }

            MouseArea {
                id: copyArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: { Quickshell.clipboardText = notice.installCommand; notice.copied = true; copiedReset.restart(); }
            }

            S.TTooltip { text: notice.copied ? "Copied" : "Copy command"; hovered: copyArea.containsMouse }
            Timer { id: copiedReset; interval: 1500; onTriggered: notice.copied = false }
        }

        Row {
            spacing: 8
            S.TButton {
                visible: notice.need === "signedOut"
                variant: "primary"
                pill: true
                text: "Sign in"
                // a login that fails (no network, a port in use) leaves its words up until Enter; the window closed with it
                onClicked: Quickshell.execDetached(["foot", "-T", "Sign in to Claude", "-e", "sh", "-c",
                    "claude auth login || { echo; echo 'Sign-in did not finish. Press Enter to close.'; read _; }"])
            }
            S.TButton {
                variant: notice.need === "signedOut" ? "subtle" : "primary"
                pill: true
                enabled: !(notice.asked && notice.checking)
                text: notice.asked && notice.checking ? "Checking…" : "Check again"
                onClicked: if (!(notice.asked && notice.checking)) { notice.asked = true; notice.recheck(); }
            }
        }
    }
}
