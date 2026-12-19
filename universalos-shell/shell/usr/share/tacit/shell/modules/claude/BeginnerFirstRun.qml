import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S

/**
 * First-Run & Starter suggestions for Praxis Assistant — purified Stratum Arena layout:
 * - Zero 1px hairlines, zero raw Text/MaterialSymbol/StyledText, zero continuous idle loops.
 * - Guided setup recommending ONE agent ("Claude Code · Recommended") with "Other agents" tucked quietly.
 * - Calm starter rows with subtle leading icons and live first-task receipt with "Put back".
 */
ColumnLayout {
    id: firstRun

    property var model: null
    property var accounts: null
    property bool setupExpanded: false
    property bool otherAgentsOpen: false

    signal setupRequested(string agent)
    signal starterChosen(var starter)
    signal putBackRequested(var task)

    readonly property bool anyReady: !!firstRun.model?.anyAgentReady
    readonly property bool antigravityNeedsSetup: {
        const ag = firstRun.accounts?.agents?.antigravity;
        if (ag && ag.walledReady === false) return true;
        const list = (firstRun.accounts?.accounts ?? []).filter(x => x && x.agent === "antigravity" && x.state === "ready");
        return list.length > 0 && list.every(x => x.walledReady === false);
    }
    readonly property string recommendedAgent: {
        const ag = firstRun.accounts?.agents ?? ({});
        if (ag.claude?.installed) return "claude";
        for (const cand of ["opencode", "codex", "antigravity"]) {
            if (ag[cand]?.installed && ag[cand]?.walledReady !== false) return cand;
        }
        return "claude";
    }
    readonly property var agentCatalog: ({
        claude: {
            id: "claude",
            name: "Claude Code",
            recommendedTitle: "Claude Code · Recommended",
            recommendedNote: "Works on your files in plain words, explains every step, and lets you put changes back. Free account available.",
            note: "Uses your Anthropic account.",
            cta: "Sign in to Claude Code",
            signupUrl: "https://claude.ai"
        },
        opencode: {
            id: "opencode",
            name: "OpenCode",
            recommendedTitle: "OpenCode · Free models available",
            recommendedNote: "Works on your files in plain words with free options ready to try — no paid plan needed.",
            note: "Includes free options — works with several AI providers.",
            cta: "Set up OpenCode",
            signupUrl: "https://opencode.ai"
        },
        antigravity: {
            id: "antigravity",
            name: "Antigravity",
            recommendedTitle: "Antigravity · Recommended",
            recommendedNote: "Uses your Google account to work on your files in plain words and lets you put changes back.",
            note: firstRun.antigravityNeedsSetup
                ? "Needs another Google account or access key in Settings."
                : "Uses your Google account.",
            cta: firstRun.antigravityNeedsSetup ? "Manage accounts" : "Sign in to Antigravity",
            signupUrl: ""
        },
        codex: {
            id: "codex",
            name: "Codex",
            recommendedTitle: "Codex · Recommended",
            recommendedNote: "Uses your ChatGPT or OpenAI account to work on your files in plain words and lets you put changes back.",
            note: "Uses your ChatGPT or OpenAI account.",
            cta: "Sign in to Codex",
            signupUrl: "https://chatgpt.com"
        }
    })
    readonly property var recommendedInfo: firstRun.agentCatalog[firstRun.recommendedAgent] ?? firstRun.agentCatalog.claude
    readonly property var otherAgents: ["claude", "opencode", "antigravity", "codex"]
        .filter(id => id !== firstRun.recommendedAgent)
        .map(id => firstRun.agentCatalog[id])

    spacing: 16

    // Guided setup (zero 1px hairlines)
    ColumnLayout {
        visible: !firstRun.anyReady && firstRun.setupExpanded
        Layout.fillWidth: true
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            spacing: 12
            S.TText {
                Layout.fillWidth: true
                text: "Set up an agent to get started"
                role: "section"
                size: 15
                wght: 580
                ink: "main"
            }
            S.TButton {
                text: "Close"
                variant: "word"
                compact: true
                onClicked: firstRun.setupExpanded = false
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: recCardCol.implicitHeight + 28
            radius: S.DS.rCard
            color: S.DS.washWell

            ColumnLayout {
                id: recCardCol
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 16; rightMargin: 16 }
                spacing: 6
                S.TText {
                    text: firstRun.recommendedInfo.recommendedTitle
                    role: "row"
                    size: 14
                    wght: 560
                    ink: "main"
                }
                S.TText {
                    Layout.fillWidth: true
                    text: firstRun.recommendedInfo.recommendedNote
                    wrapMode: Text.Wrap
                    role: "meta"
                    size: 13
                    ink: "sec"
                }
                Flow {
                    Layout.fillWidth: true
                    Layout.topMargin: 4
                    spacing: 8
                    S.TButton {
                        text: firstRun.recommendedInfo.cta
                        variant: "primary"
                        compact: true
                        onClicked: firstRun.setupRequested(firstRun.recommendedAgent)
                    }
                    S.TButton {
                        visible: firstRun.recommendedInfo.signupUrl.length > 0
                        text: "Create a free account"
                        variant: "word"
                        compact: true
                        onClicked: Qt.openUrlExternally(firstRun.recommendedInfo.signupUrl)
                    }
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6

            S.TButton {
                text: firstRun.otherAgentsOpen ? "Hide other agents" : "Other agents"
                variant: "word"
                compact: true
                onClicked: firstRun.otherAgentsOpen = !firstRun.otherAgentsOpen
            }

            ColumnLayout {
                visible: firstRun.otherAgentsOpen
                Layout.fillWidth: true
                spacing: 2
                Repeater {
                    model: firstRun.otherAgents
                    delegate: Item {
                        id: othRow
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: 46

                        Rectangle {
                            anchors.fill: parent
                            radius: S.DS.rControl
                            color: S.DS.washHover
                            opacity: othRowHover.hovered ? 0.9 : 0.0
                            Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                        }
                        HoverHandler { id: othRowHover }

                        RowLayout {
                            anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                            spacing: 12
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                S.TText { text: othRow.modelData.name; role: "row"; size: 13; wght: 540; ink: "main" }
                                S.TText { Layout.fillWidth: true; text: othRow.modelData.note; role: "meta"; size: 13; ink: "meta"; elide: Text.ElideRight }
                            }
                            S.TButton {
                                text: (othRow.modelData.id === "antigravity" && firstRun.antigravityNeedsSetup) ? "Manage accounts" : "Set up"
                                variant: "subtle"
                                compact: true
                                onClicked: {
                                    if (othRow.modelData.id === "antigravity" && firstRun.antigravityNeedsSetup && firstRun.accounts)
                                        firstRun.accounts.openSettings();
                                    else
                                        firstRun.setupRequested(othRow.modelData.id);
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Calm starter rows on the person's own files
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 8

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2
            S.TText {
                text: "Start with your own files"
                role: "section"
                size: 14
                wght: 580
                ink: "main"
            }
            S.TText {
                Layout.fillWidth: true
                text: "Everything stays inside the folder you pick, and file changes can be put back."
                wrapMode: Text.Wrap
                role: "meta"
                size: 13
                ink: "meta"
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            Repeater {
                model: firstRun.model ? firstRun.model.starterTasks() : []
                delegate: Item {
                    id: starterRow
                    required property var modelData
                    readonly property string scopeName: String(starterRow.modelData?.folder || "Home")
                    readonly property bool hot: starterMa.containsMouse || starterRow.activeFocus
                    Layout.fillWidth: true
                    implicitHeight: starterRowInner.implicitHeight + 16
                    activeFocusOnTab: true
                    Keys.onReturnPressed: firstRun.starterChosen(starterRow.modelData)
                    Keys.onEnterPressed: firstRun.starterChosen(starterRow.modelData)
                    Keys.onSpacePressed: firstRun.starterChosen(starterRow.modelData)

                    Rectangle {
                        anchors.fill: parent
                        radius: S.DS.rControl
                        color: starterMa.pressed ? S.DS.washActive : S.DS.washHover
                        opacity: starterRow.hot ? 0.95 : 0.0
                        Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                    }

                    RowLayout {
                        id: starterRowInner
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 8; rightMargin: 8 }
                        spacing: 12

                        S.TGlyph {
                            text: String(starterRow.modelData.icon || "folder_open")
                            size: 18
                            ink: starterRow.hot ? "accent" : "meta"
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            S.TText {
                                Layout.fillWidth: true
                                text: starterRow.modelData.title
                                role: "row"
                                size: 13
                                wght: 530
                                ink: "main"
                                elide: Text.ElideRight
                            }
                            S.TText {
                                Layout.fillWidth: true
                                text: starterRow.modelData.summary
                                role: "meta"
                                size: 13
                                ink: "meta"
                                wrapMode: Text.Wrap
                            }
                        }

                        S.TText {
                            Layout.alignment: Qt.AlignVCenter
                            text: starterRow.scopeName
                            role: "meta"
                            size: 13
                            ink: starterRow.hot ? "sec" : "faint"
                        }
                    }

                    MouseArea {
                        id: starterMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: firstRun.starterChosen(starterRow.modelData)
                    }
                }
            }
        }
    }

    // Live receipt for a task started on First-Run
    ColumnLayout {
        visible: !!firstRun.model?.activeFirstTask
        Layout.fillWidth: true
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            LiveDot {
                visible: firstRun.model?.activeFirstTask?.state === "working" || firstRun.model?.activeFirstTask?.state === "needs_you"
            }
            S.TGlyph {
                visible: !(firstRun.model?.activeFirstTask?.state === "working" || firstRun.model?.activeFirstTask?.state === "needs_you")
                text: firstRun.model?.activeFirstTask?.state === "failed" ? "warning" : "check"
                size: 16
                ink: firstRun.model?.activeFirstTask?.state === "failed" ? "risk" : "success"
            }
            S.TText {
                Layout.fillWidth: true
                text: firstRun.model?.activeFirstTask?.title ?? ""
                role: "row"
                size: 13
                wght: 540
                ink: "main"
                wrapMode: Text.Wrap
            }
            S.TButton {
                visible: firstRun.model?.activeFirstTask?.undoAvailable === true
                text: "Put back"
                variant: "word"
                compact: true
                onClicked: firstRun.putBackRequested(firstRun.model.activeFirstTask)
            }
        }

        RowLayout {
            visible: (firstRun.model?.activeFirstTask?.state === "working" || firstRun.model?.activeFirstTask?.state === "needs_you")
                && (firstRun.model?.activeFirstTask?.doing ?? "").length > 0
            Layout.fillWidth: true
            spacing: 12
            S.TText { Layout.preferredWidth: 118; text: "What it is doing"; role: "meta"; size: 13; ink: "faint" }
            S.TText { Layout.fillWidth: true; text: firstRun.model?.activeFirstTask?.doing ?? ""; role: "row"; size: 13; ink: "sec"; wrapMode: Text.Wrap }
        }

        RowLayout {
            visible: (firstRun.model?.activeFirstTask?.did ?? "").length > 0
            Layout.fillWidth: true
            spacing: 12
            S.TText { Layout.preferredWidth: 118; text: "What it did"; role: "meta"; size: 13; ink: "faint" }
            S.TText { Layout.fillWidth: true; text: firstRun.model?.activeFirstTask?.did ?? ""; role: "row"; size: 13; ink: "main"; wrapMode: Text.Wrap }
        }
    }
}
