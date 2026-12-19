import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import qs.modules.stratum as S

// Unified 52px single-tier Stratum header matching Projects' Conversation header pixel-for-pixel:
// left-aligned 15px wght 520 title + quiet inline context, inline Ctrl+F Find well,
// optional task tabs / reopen chip, and top-right dock_to_right stage toggle.
Item {
    id: header

    property string activePlace: "today"
    property string taskId: ""
    property string taskTitle: ""
    property string metaLabel: ""
    property var tabs: []
    property string activeTab: ""
    property bool running: false
    property bool stageOpen: false
    property string reversibleAppLabel: ""
    property string activeSessionId: ""
    property string reopenStageLabel: ""
    property string reopenStageIcon: "open_in_new"
    property bool finding: false
    property string findQuery: ""
    property int findMatchCount: 0
    property int findMatchIndex: -1
    property bool compact: false
    property int horizontalPad: 24

    signal tabSelected(string tabId)
    signal backToPlaceRequested(string place)
    signal openReversibleRequested()
    signal openInProjectsRequested()
    signal reopenStageRequested()
    signal toggleStageRequested()
    signal findStepRequested(int delta)
    signal findClosed()

    function openFind() {
        header.finding = true;
        Qt.callLater(() => {
            findField.forceActiveFocus();
            findField.selectAll();
        });
    }

    function setFindText(q) {
        const clean = String(q ?? "");
        if (findField.text !== clean)
            findField.text = clean;
        header.findQuery = clean;
    }

    function closeFind() {
        if (!header.finding && header.findQuery.length === 0)
            return;
        header.finding = false;
        if (findField.text.length > 0)
            findField.text = "";
        header.findQuery = "";
        header.findClosed();
    }

    onActivePlaceChanged: {
        if (activePlace !== "task" && header.finding)
            header.closeFind();
    }
    onTaskIdChanged: {
        if (header.finding)
            header.closeFind();
    }

    readonly property bool hasTrailingControls: _tabLabels.length > 1
        || (!stageOpen && reopenStageLabel.length > 0)
        || reversibleAppLabel.length > 0
        || (activePlace === "task" && activeSessionId.length > 0)
    readonly property bool narrow: width > 0 && width < (hasTrailingControls ? 580 : 460)

    readonly property var _tabLabels: {
        const list = Array.isArray(tabs) ? tabs : [];
        const out = [];
        for (let i = 0; i < list.length; i++) {
            const t = list[i];
            out.push(typeof t === "object" && t ? String(t.label ?? t.title ?? t.id ?? "") : String(t));
        }
        return out;
    }

    readonly property int _activeTabIdx: {
        const list = Array.isArray(tabs) ? tabs : [];
        for (let i = 0; i < list.length; i++) {
            const t = list[i];
            const idVal = typeof t === "object" && t ? String(t.id ?? "") : String(t);
            if (idVal === activeTab)
                return i;
        }
        return 0;
    }

    readonly property string _placeTitle: activePlace === "tasks" ? "Tasks"
                                        : activePlace === "connections" ? "Connections"
                                        : activePlace === "memory" ? "Memory"
                                        : "Today"

    property real _progressPhase: 0.0
    readonly property bool _animActive: header.running && header.visible && (header.Window.window?.visible ?? true) && !S.DS.reduceMotion

    implicitHeight: 52
    implicitWidth: 780

    // Left: calm 15px wght 520 title + quiet inline workspace/folder whisper (identical to Conversation.qml)
    RowLayout {
        id: headLeft
        anchors {
            left: parent.left
            leftMargin: 24
            right: header.finding ? findBox.left : toolsRow.left
            rightMargin: 14
            verticalCenter: parent.verticalCenter
        }
        spacing: 8

        S.TText {
            visible: header.activePlace !== "task"
            text: header._placeTitle
            role: "section"
            size: 15
            wght: 520
            ink: "main"
            elide: Text.ElideRight
        }

        S.TButton {
            visible: header.activePlace === "task"
            variant: "word"
            compact: true
            icon: header.narrow ? "arrow_back" : ""
            text: header.narrow ? "" : "Tasks"
            tooltip: header.narrow ? "Back to Tasks" : ""
            muted: true
            onClicked: header.backToPlaceRequested("tasks")
        }

        S.TText {
            visible: header.activePlace === "task" && !header.narrow
            text: "›"
            role: "meta"
            size: 15
            wght: 440
            ink: "faint"
        }

        S.TText {
            visible: header.activePlace === "task"
            Layout.fillWidth: true
            Layout.minimumWidth: 64
            text: header.taskTitle.length > 0 ? header.taskTitle : "Task"
            textFormat: Text.PlainText
            role: "section"
            size: 15
            wght: 520
            ink: "main"
            elide: Text.ElideRight
        }

        S.TText {
            visible: header.metaLabel.length > 0 && header.width >= 580 && !header.finding
            text: header.metaLabel
            textFormat: Text.PlainText
            role: "meta"
            size: 13
            wght: 440
            ink: "meta"
            elide: Text.ElideMiddle
            Layout.maximumWidth: 180
        }

        Item {
            visible: header.activePlace !== "task"
            Layout.fillWidth: true
        }
    }

    // Inline Find in task (Stratum Role 0 recessed well — identical to Projects' Conversation Find)
    Item {
        id: findBox
        visible: header.finding
        anchors {
            right: toolsRow.left
            rightMargin: 10
            verticalCenter: parent.verticalCenter
        }
        width: Math.min(280, Math.max(170, header.width - toolsRow.width - 140))
        height: 30

        Rectangle {
            anchors.fill: parent
            radius: S.DS.rControl
            color: findField.activeFocus ? S.DS.washSubtle : S.DS.washTray
            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
        }

        S.TGlyph {
            id: findGlyph
            anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
            text: "search"
            size: 15
            ink: "meta"
        }

        TextInput {
            id: findField
            renderType: Text.NativeRendering
            font.hintingPreference: Font.PreferNoHinting
            anchors {
                left: findGlyph.right
                leftMargin: 6
                right: findCountText.left
                rightMargin: 6
                verticalCenter: parent.verticalCenter
            }
            font.family: S.DS.fontMain
            font.pixelSize: Math.max(13, Math.round(13 * S.DS.fontScale))
            color: S.DS.inkMain
            selectionColor: Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.28)
            selectedTextColor: S.DS.inkMain
            clip: true
            onTextChanged: header.findQuery = text
            Keys.onReturnPressed: e => header.findStepRequested((e.modifiers & Qt.ShiftModifier) ? -1 : 1)
            Keys.onEnterPressed: e => header.findStepRequested((e.modifiers & Qt.ShiftModifier) ? -1 : 1)
            Keys.onEscapePressed: header.closeFind()
        }

        S.TText {
            anchors { left: findField.left; leftMargin: 1; verticalCenter: parent.verticalCenter }
            visible: findField.text.length === 0
            text: "Find in task…"
            role: "meta"
            size: 13
            ink: "faint"
        }

        S.TText {
            id: findCountText
            anchors { right: findButtons.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
            text: header.findQuery.trim().length < 2
                ? ""
                : (header.findMatchCount === 0
                    ? "0"
                    : (header.findMatchIndex < 0 ? String(header.findMatchCount) : ((header.findMatchIndex + 1) + "/" + header.findMatchCount)))
            role: "meta"
            size: 13
            tabular: true
            ink: "meta"
        }

        Row {
            id: findButtons
            anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
            spacing: 2

            Repeater {
                model: [
                    ["keyboard_arrow_up", "Previous (Shift+Enter)", -1],
                    ["keyboard_arrow_down", "Next (Enter)", 1],
                    ["close", "Close (Esc)", 0]
                ]
                delegate: Item {
                    id: fb
                    required property var modelData
                    readonly property bool usable: fb.modelData[2] === 0 || header.findMatchCount > 0
                    width: 22
                    height: 22

                    Rectangle {
                        anchors.fill: parent
                        radius: 5
                        color: fb.usable && fbArea.containsMouse ? S.DS.washHover : "transparent"
                    }

                    S.TGlyph {
                        anchors.centerIn: parent
                        text: fb.modelData[0]
                        size: 15
                        ink: fb.usable ? "sec" : "faint"
                    }

                    MouseArea {
                        id: fbArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: fb.usable ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onPressed: S.DS.markPointer()
                        onClicked: {
                            if (fb.modelData[2] === 0)
                                header.closeFind();
                            else if (fb.usable)
                                header.findStepRequested(fb.modelData[2]);
                        }
                    }

                    S.TTooltip {
                        text: fb.modelData[1]
                        hovered: fbArea.containsMouse
                        below: true
                    }
                }
            }
        }
    }

    // Right: quiet frameless tools anchored cleanly to top-right (mirrors Projects' Conversation tools)
    Row {
        id: toolsRow
        anchors {
            right: parent.right
            rightMargin: 16
            verticalCenter: parent.verticalCenter
        }
        spacing: 4

        S.TSegmented {
            visible: header._tabLabels.length > 1 && !header.finding
            anchors.verticalCenter: parent.verticalCenter
            model: header._tabLabels
            currentIndex: header._activeTabIdx
            onActivated: idx => {
                const list = Array.isArray(header.tabs) ? header.tabs : [];
                if (idx >= 0 && idx < list.length) {
                    const t = list[idx];
                    header.tabSelected(typeof t === "object" && t ? String(t.id ?? "") : String(t));
                }
            }
        }

        S.TButton {
            visible: !header.stageOpen && header.reopenStageLabel.length > 0 && !header.finding
            anchors.verticalCenter: parent.verticalCenter
            variant: "subtle"
            compact: true
            icon: header.reopenStageIcon
            text: header.narrow ? "" : header.reopenStageLabel
            tooltip: "Reopen " + header.reopenStageLabel
            onClicked: header.reopenStageRequested()
        }

        S.TButton {
            visible: header.reversibleAppLabel.length > 0 && !header.finding
            anchors.verticalCenter: parent.verticalCenter
            variant: "word"
            compact: true
            icon: "open_in_new"
            text: header.narrow ? "" : ("Open in " + header.reversibleAppLabel)
            tooltip: "Open in " + header.reversibleAppLabel
            onClicked: header.openReversibleRequested()
        }

        S.TButton {
            visible: header.activePlace === "task" && header.activeSessionId.length > 0 && !header.finding
            anchors.verticalCenter: parent.verticalCenter
            variant: "word"
            compact: true
            icon: "folder_code"
            text: header.narrow ? "" : "Open in Projects"
            tooltip: "Open this task in Projects"
            onClicked: header.openInProjectsRequested()
        }

        S.TButton {
            visible: header.activePlace === "task" && !header.finding
            anchors.verticalCenter: parent.verticalCenter
            icon: "search"
            variant: "word"
            compact: true
            tooltip: "Find in task (Ctrl+F)"
            onClicked: header.openFind()
        }

        S.TButton {
            anchors.verticalCenter: parent.verticalCenter
            icon: "dock_to_right"
            variant: header.stageOpen ? "subtle" : "word"
            compact: true
            tooltip: header.stageOpen ? "Hide panel (Ctrl+Alt+B)" : "Show panel (Ctrl+Alt+B)"
            onClicked: header.toggleStageRequested()
        }
    }

    // 2px Ceramic Alabaster progress stretch along bottom of header while task is running
    Item {
        id: progressTrack
        visible: header.running
        anchors {
            left: parent.left
            right: parent.right
            leftMargin: 20
            rightMargin: 20
            bottom: parent.bottom
        }
        height: 2
        clip: true

        Rectangle {
            id: progressBar
            readonly property real barSpan: S.DS.reduceMotion ? 0.38 : 0.34
            x: S.DS.reduceMotion
                ? 0
                : Math.round((progressTrack.width + width) * header._progressPhase - width)
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: Math.max(48, Math.round(progressTrack.width * barSpan))
            radius: 1
            color: Qt.rgba(S.DS.accent.r, S.DS.accent.g, S.DS.accent.b, 0.85)
        }

        SequentialAnimation {
            id: progressAnim
            running: header._animActive
            loops: Animation.Infinite

            NumberAnimation {
                target: header
                property: "_progressPhase"
                from: 0.0
                to: 1.0
                duration: 1650
                easing.type: Easing.InOutCubic
            }
        }
    }
}
