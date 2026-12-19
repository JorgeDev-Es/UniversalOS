//@ pragma UseQApplication
//@ pragma AppId help
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

// Tacit Help: 100% offline plain-words guide, its own process (bin/tacit-help).
// Two-plane Stratum window: Plane -1 topic rail + Plane 0 raised reading sheet.

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions
import qs.modules.stratum as S
import "modules/help/HelpContent.js" as HelpContent

ApplicationWindow {
    id: root

    visible: true
    Binding { target: Quickshell; property: "watchFiles"; value: false }
    title: "Tacit Help"
    minimumWidth: 720
    minimumHeight: 500
    width: 1100
    height: 720
    color: "transparent"

    property string query: ""
    property string currentId: "first-agent"

    function formatBody(raw) {
        const esc = String(raw ?? "")
            .replace(/&/g, "&amp;")
            .replace(/</g, "&lt;")
            .replace(/>/g, "&gt;");
        return esc.replace(/\*\*([^*]+)\*\*/g, `<span style="color:${S.DS.inkMain}; font-weight:500">$1</span>`);
    }

    function openAgentsInSettings() {
        const shell = Quickshell.shellDir;
        Quickshell.execDetached(["sh", "-c",
            `if [ -x "\${TACIT_BIN:-$HOME/.local/bin}/settings-open" ]; then exec "\${TACIT_BIN:-$HOME/.local/bin}/settings-open" agents; elif [ -x "$1/bin/settings-open" ]; then exec "$1/bin/settings-open" agents; else exec qs -p "$1/tacit-settings.qml"; fi`,
            "sh", shell]);
    }

    function openPraxis() {
        const shell = Quickshell.shellDir;
        Quickshell.execDetached(["sh", "-c",
            `if [ -x "\${TACIT_BIN:-$HOME/.local/bin}/tacit-app" ]; then "\${TACIT_BIN:-$HOME/.local/bin}/tacit-app" ensure praxis >/dev/null 2>&1; "\${TACIT_BIN:-$HOME/.local/bin}/tacit-app" call praxis present >/dev/null 2>&1; "\${TACIT_BIN:-$HOME/.local/bin}/tacit-app" focus praxis >/dev/null 2>&1; elif [ -x "$1/bin/tacit-app" ]; then "$1/bin/tacit-app" ensure praxis >/dev/null 2>&1; "$1/bin/tacit-app" call praxis present >/dev/null 2>&1; "$1/bin/tacit-app" focus praxis >/dev/null 2>&1; else exec qs -p "$1/claude.qml"; fi`,
            "sh", shell]);
    }

    readonly property var filteredTopics: HelpContent.filterTopics(root.query)
    readonly property bool noMatches: root.query.trim().length > 0 && root.filteredTopics.length === 0
    readonly property var currentTopic: {
        const match = root.filteredTopics.find(t => t.id === root.currentId);
        return match ?? (root.filteredTopics.length > 0 ? root.filteredTopics[0] : null);
    }

    function ensureTopicVisible(idx) {
        if (idx < 0 || idx >= topicRep.count) return;
        const item = topicRep.itemAt(idx);
        if (!item) return;
        const top = item.y;
        const bottom = item.y + item.height;
        if (top < topicFlick.contentY) topicFlick.contentY = top;
        else if (bottom > topicFlick.contentY + topicFlick.height)
            topicFlick.contentY = Math.max(0, bottom - topicFlick.height);
    }

    onQueryChanged: {
        if (root.filteredTopics.length > 0 && !root.filteredTopics.some(t => t.id === root.currentId)) {
            root.currentId = root.filteredTopics[0].id;
        }
    }
    onCurrentIdChanged: {
        articleScroll.contentY = 0;
        const idx = root.filteredTopics.findIndex(t => t.id === root.currentId);
        if (idx >= 0) Qt.callLater(() => root.ensureTopicVisible(idx));
    }

    function openTopic(topicId) {
        const id = String(topicId ?? "").trim();
        if (id.length > 0 && HelpContent.topics.some(t => t.id === id)) {
            root.query = "";
            searchInput.text = "";
            root.currentId = id;
        }
        root.visible = true;
        root.raise();
        root.requestActivate();
    }

    function stepTopic(delta) {
        const list = root.filteredTopics;
        if (!list.length) return;
        const idx = Math.max(0, list.findIndex(t => t.id === root.currentTopic.id));
        const next = Math.max(0, Math.min(list.length - 1, idx + delta));
        root.currentId = list[next].id;
    }

    Component.onCompleted: {
        MaterialThemeLoader.reapplyTheme();
        const envTopic = Quickshell.env("TACIT_HELP_TOPIC") ?? "";
        if (envTopic.length > 0) root.openTopic(envTopic);
        Qt.callLater(() => searchInput.focusField());
    }
    onClosing: Qt.quit()

    IpcHandler {
        target: "help"
        function open(topic: string): void { root.openTopic(topic); }
        function state(): string { return JSON.stringify({ visible: root.visible, topic: root.currentId }); }
    }

    Shortcut {
        sequence: "Ctrl+F"
        onActivated: searchInput.focusField()
    }
    Shortcut {
        sequence: "/"
        enabled: !searchInput.activeFocusInput
        onActivated: searchInput.focusField()
    }

    S.MaterialWindow {
        id: canvas
        anchors.fill: parent
        railWidth: 264
        inspectorWidth: 0
        radius: 0
        shadowStrength: 0.0

        // ── Plane -1: Quiet navigation rail ──────────────────────────────────
        Item {
            id: leftRail
            x: 0
            y: 0
            width: canvas.railWidth
            height: parent.height
            clip: true

            ColumnLayout {
                anchors.fill: parent
                anchors.topMargin: S.DS.cornerTopInset
                anchors.bottomMargin: 14
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 18
                    Layout.rightMargin: 16
                    spacing: 8
                    S.TGlyph {
                        text: "help"
                        size: 19
                        ink: "accent"
                    }
                    S.TText {
                        text: "Tacit Help"
                        role: "section"
                        size: 17
                        wght: 580
                        ink: "main"
                    }
                }

                S.SearchInput {
                    id: searchInput
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    placeholder: "Search help"
                    shortcutHint: "/"
                    onTextChanged: root.query = text
                    onCleared: root.query = ""
                    onDismissed: root.close()
                    Keys.onDownPressed: event => { root.stepTopic(1); event.accepted = true; }
                    Keys.onUpPressed: event => { root.stepTopic(-1); event.accepted = true; }
                }

                S.TText {
                    Layout.fillWidth: true
                    Layout.leftMargin: 18
                    Layout.rightMargin: 16
                    visible: root.filteredTopics.length === 0
                    text: `No help topic matches "${root.query.trim()}". Clear the search to see every topic.`
                    role: "meta"
                    size: 13
                    ink: "sec"
                    wrapMode: Text.Wrap
                    lineHeight: 1.35
                }

                Flickable {
                    id: topicFlick
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    contentWidth: width
                    contentHeight: topicList.implicitHeight + 8
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    Column {
                        id: topicList
                        width: topicFlick.width
                        spacing: 2

                        Repeater {
                            id: topicRep
                            model: root.filteredTopics
                            S.TRailRow {
                                id: topicRow
                                required property var modelData
                                required property int index
                                width: topicList.width
                                text: topicRow.modelData.title
                                icon: topicRow.modelData.glyph
                                active: root.currentTopic && root.currentTopic.id === topicRow.modelData.id
                                onClicked: root.currentId = topicRow.modelData.id
                                onActiveFocusChanged: if (activeFocus) root.ensureTopicVisible(topicRow.index)
                                Keys.onUpPressed: event => {
                                    const prev = topicRow.index - 1;
                                    if (prev >= 0) {
                                        const it = topicRep.itemAt(prev);
                                        if (it) it.forceActiveFocus();
                                        root.currentId = root.filteredTopics[prev].id;
                                    } else {
                                        searchInput.focusField();
                                    }
                                    event.accepted = true;
                                }
                                Keys.onDownPressed: event => {
                                    const next = topicRow.index + 1;
                                    if (next < root.filteredTopics.length) {
                                        const it = topicRep.itemAt(next);
                                        if (it) it.forceActiveFocus();
                                        root.currentId = root.filteredTopics[next].id;
                                    }
                                    event.accepted = true;
                                }
                                Keys.onEscapePressed: event => {
                                    if (searchInput.text.length > 0) {
                                        searchInput.text = "";
                                        searchInput.focusField();
                                    } else {
                                        root.close();
                                    }
                                    event.accepted = true;
                                }
                            }
                        }
                    }
                }

                S.TText {
                    Layout.fillWidth: true
                    Layout.leftMargin: 18
                    Layout.rightMargin: 16
                    text: "Works offline · no account required"
                    role: "meta"
                    size: 13
                    ink: "faint"
                }
            }
        }

        // ── Plane 0: Raised reading sheet ────────────────────────────────────
        Item {
            id: readingSheet
            x: canvas.railWidth
            y: canvas.sheetTop
            width: Math.max(0, parent.width - canvas.railWidth - S.DS.sheetInset)
            height: Math.max(0, parent.height - y - S.DS.sheetInset)
            clip: true

            Flickable {
                id: articleScroll
                anchors.fill: parent
                anchors.margins: 12
                contentWidth: width
                contentHeight: root.noMatches ? height : articleCol.implicitHeight + 64
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                Keys.onEscapePressed: event => {
                    if (searchInput.text.length > 0) {
                        searchInput.text = "";
                        searchInput.focusField();
                    } else {
                        root.close();
                    }
                    event.accepted = true;
                }

                S.TEmptyState {
                    visible: root.noMatches
                    anchors.centerIn: parent
                    width: Math.min(440, Math.max(240, articleScroll.width - 48))
                    icon: "search_off"
                    title: `No help topic matches "${root.query.trim()}"`
                    message: "Try another word, or clear your search to see all help topics."
                    actionLabel: "Clear search"
                    actionVariant: "subtle"
                    onActionClicked: {
                        searchInput.text = "";
                        searchInput.focusField();
                    }
                }

                ColumnLayout {
                    id: articleCol
                    visible: !root.noMatches && root.currentTopic !== null
                    width: Math.min(680, Math.max(240, articleScroll.width - 48))
                    x: Math.max(24, Math.floor((articleScroll.width - width) / 2))
                    y: 24
                    spacing: 22

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        S.TText {
                            Layout.fillWidth: true
                            text: root.currentTopic ? root.currentTopic.title : ""
                            role: "display"
                            size: 28
                            wght: 420
                            ink: "main"
                            wrapMode: Text.Wrap
                        }
                        S.TText {
                            Layout.fillWidth: true
                            text: root.currentTopic ? root.currentTopic.summary : ""
                            role: "row"
                            size: 15
                            ink: "sec"
                            lineHeight: 1.38
                            wrapMode: Text.Wrap
                        }
                    }

                    Repeater {
                        model: root.currentTopic ? root.currentTopic.sections : []
                        ColumnLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.topMargin: 6
                            spacing: 6

                            S.TText {
                                Layout.fillWidth: true
                                text: modelData.heading
                                role: "section"
                                size: 16
                                wght: 560
                                ink: "main"
                                wrapMode: Text.Wrap
                            }
                            S.TText {
                                Layout.fillWidth: true
                                text: root.formatBody(modelData.body)
                                textFormat: Text.RichText
                                role: "row"
                                size: 14.5
                                lineHeight: 1.44
                                ink: "sec"
                                wrapMode: Text.Wrap
                            }
                        }
                    }

                    Row {
                        id: firstTopicActions
                        visible: root.currentTopic && root.currentTopic.id === "first-agent"
                        Layout.topMargin: 10
                        spacing: 10

                        S.TButton {
                            text: "Open AI agents in Settings"
                            icon: "tune"
                            variant: "subtle"
                            onClicked: root.openAgentsInSettings()
                        }

                        S.TButton {
                            text: "Open Praxis"
                            icon: "diamond"
                            variant: "subtle"
                            onClicked: root.openPraxis()
                        }
                    }
                }
            }
        }
    }
}
