import QtQuick
import QtQuick.Layouts
import qs.modules.stratum as S

// Unified Plane -1 Praxis navigation rail matching Projects' exact 260px/82px geometry,
// top-right collapse button beside [Assistant | Projects], compact + New ask / Search row,
// Today / Tasks / Connections / Memory places, max 4 Recent tasks, and bottom Settings entry.
Item {
    id: rail

    property var store: null
    property string mode: "assistant"
    property bool folded: false
    property real expandProgress: folded ? 0.0 : 1.0
    property int topClearance: 36
    property int expandedWidth: 260
    property bool projectsHasWaiting: false

    signal modeSelected(string nextMode)
    signal toggleFoldRequested()
    signal newAskRequested()
    signal searchRequested()
    signal settingsRequested()

    readonly property real _exp: Math.max(0.0, Math.min(1.0, expandProgress))
    readonly property real _expandedAlpha: Math.max(0.0, Math.min(1.0, (_exp - 0.30) / 0.55))
    readonly property real _foldedAlpha: Math.max(0.0, Math.min(1.0, 1.0 - _exp * 2.5))
    readonly property bool compactVisual: _exp < 0.25
    readonly property string activePlace: store ? store.activePlace : "today"
    readonly property int needsYouCount: {
        if (!store)
            return 0;
        if ("effectiveNeedsYouCount" in store)
            return Number(store.effectiveNeedsYouCount || 0);
        return store.needsYou ? store.needsYou.count : 0;
    }
    readonly property bool assistantHasDot: needsYouCount > 0 || Boolean(store && store.taskRunning)
    readonly property bool activeTaskInTopRecent: {
        if (!store || store.activePlace !== "task" || !store.activeTaskId)
            return false;
        const tid = String(store.activeTaskId);
        for (let i = 0; i < topRecentModel.count; i++) {
            const row = topRecentModel.get(i);
            if (row && String(row.taskId ?? "") === tid)
                return true;
        }
        return false;
    }

    ListModel { id: topRecentModel }

    function _syncTopRecent() {
        const src = (rail.store && rail.store.recentItems) ? rail.store.recentItems : null;
        const filtered = [];
        if (src) {
            for (let i = 0; i < src.count && filtered.length < 4; i++) {
                const row = src.get(i);
                if (!row || row.isRoutine)
                    continue;
                filtered.push({
                    taskId: String(row.taskId ?? row.entityId ?? ""),
                    title: String(row.title ?? ""),
                    icon: String(row.icon ?? "description"),
                    state: String(row.state ?? ""),
                    riskTone: Boolean(row.riskTone ?? false)
                });
            }
        }
        for (let i = 0; i < filtered.length; i++) {
            const e = filtered[i];
            if (i < topRecentModel.count) {
                const cur = topRecentModel.get(i);
                for (const k in e) {
                    if (cur[k] !== e[k])
                        topRecentModel.setProperty(i, k, e[k]);
                }
            } else {
                topRecentModel.append(e);
            }
        }
        while (topRecentModel.count > filtered.length)
            topRecentModel.remove(topRecentModel.count - 1, 1);
    }

    Component.onCompleted: _syncTopRecent()
    onStoreChanged: _syncTopRecent()

    Connections {
        target: (rail.store && rail.store.recentItems) ? rail.store.recentItems : null
        ignoreUnknownSignals: true
        function onCountChanged() { rail._syncTopRecent(); }
        function onDataChanged() { rail._syncTopRecent(); }
        function onModelReset() { rail._syncTopRecent(); }
        function onRowsInserted() { rail._syncTopRecent(); }
        function onRowsRemoved() { rail._syncTopRecent(); }
        function onRowsMoved() { rail._syncTopRecent(); }
    }

    implicitWidth: folded ? S.DS.railFoldedW : rail.expandedWidth
    implicitHeight: 720
    clip: true

    ColumnLayout {
        anchors.fill: parent
        anchors.topMargin: rail.topClearance
        anchors.bottomMargin: 10
        spacing: 4

        // Pixel-identical mode switcher header matching Projects' railHeader (height 44, top-right collapse)
        Item {
            id: railHeader
            Layout.fillWidth: true
            Layout.preferredHeight: 44

            RowLayout {
                visible: rail._expandedAlpha > 0.01
                opacity: rail._expandedAlpha
                enabled: rail._exp >= 0.35
                anchors { top: parent.top; bottom: parent.bottom; left: parent.left; leftMargin: 10 }
                width: Math.max(180, rail.expandedWidth - 20)
                spacing: 6

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 30
                    radius: S.DS.rControl
                    color: S.DS.washTray

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 2
                        spacing: 2

                        Repeater {
                            model: [
                                { id: "assistant", label: "Assistant", dot: rail.assistantHasDot },
                                { id: "projects", label: "Projects", dot: rail.projectsHasWaiting }
                            ]
                            delegate: Item {
                                id: modeTab
                                required property var modelData
                                readonly property bool activeTab: rail.mode === modeTab.modelData.id
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                activeFocusOnTab: true
                                Accessible.role: Accessible.PageTab
                                Accessible.name: modeTab.modelData.label
                                Keys.onReturnPressed: rail.modeSelected(modeTab.modelData.id)
                                Keys.onEnterPressed: rail.modeSelected(modeTab.modelData.id)

                                Rectangle {
                                    anchors.fill: parent
                                    radius: Math.max(4, S.DS.rControl - 2)
                                    color: modeTab.activeTab ? S.DS.washActive : S.DS.washHover
                                    opacity: modeTab.activeTab ? 1.0 : (modeMa.containsMouse ? 0.65 : 0.0)
                                    visible: opacity > 0.005
                                    Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                                }

                                S.TFocusRing {
                                    shown: modeTab.activeFocus && S.DS.keyboardNavActive
                                    corner: S.DS.rControl
                                }

                                Row {
                                    anchors.centerIn: parent
                                    spacing: 5

                                    S.TText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: modeTab.modelData.label
                                        role: "row"
                                        size: 13
                                        wght: modeTab.activeTab ? 560 : 450
                                        ink: modeTab.activeTab ? "main" : (modeMa.containsMouse ? "sec" : "meta")
                                    }

                                    Rectangle {
                                        visible: modeTab.modelData.dot
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 5
                                        height: 5
                                        radius: 2.5
                                        color: S.DS.accent
                                    }
                                }

                                MouseArea {
                                    id: modeMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onPressed: S.DS.markPointer()
                                    onClicked: rail.modeSelected(modeTab.modelData.id)
                                }
                            }
                        }
                    }
                }

                S.TButton {
                    icon: "left_panel_close"
                    variant: "word"
                    compact: true
                    tooltip: "Collapse sidebar (Ctrl+B)"
                    onClicked: rail.toggleFoldRequested()
                }
            }

            // Folded rail: centered left_panel_open matching Projects' folded toggle pixel-for-pixel
            S.TButton {
                visible: rail._foldedAlpha > 0.01
                opacity: rail._foldedAlpha
                enabled: rail._exp < 0.35
                x: Math.round((S.DS.railFoldedW - width) * 0.5)
                anchors.verticalCenter: parent.verticalCenter
                icon: "left_panel_open"
                variant: "word"
                compact: true
                tooltip: "Expand sidebar (Ctrl+B)"
                onClicked: rail.toggleFoldRequested()
            }
        }

        // Action row: compact "+ New ask" + quiet Search icon (identical geometry to Projects' SessionList newRow)
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 36

            Item {
                anchors.fill: parent
                opacity: rail._expandedAlpha
                visible: opacity > 0.01
                enabled: rail._exp >= 0.35

                S.TButton {
                    anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                    variant: "word"
                    compact: true
                    icon: "add"
                    text: "New ask"
                    tooltip: "New ask (Ctrl+N)"
                    onClicked: rail.newAskRequested()
                }

                S.TButton {
                    anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    variant: "word"
                    compact: true
                    icon: "search"
                    tooltip: "Search tasks (Ctrl+P)"
                    onClicked: rail.searchRequested()
                }
            }

            S.TButton {
                visible: rail._foldedAlpha > 0.01
                opacity: rail._foldedAlpha
                enabled: rail._exp < 0.35
                x: Math.round((S.DS.railFoldedW - width) * 0.5)
                anchors.verticalCenter: parent.verticalCenter
                variant: "word"
                compact: true
                icon: "folder_code"
                tooltip: "Switch to Projects (Ctrl+2)"
                onClicked: rail.modeSelected("projects")
            }
        }

        // Folded 82px strip quick New Ask & Search icons (identical order to Projects: [unfold, mode, +, search])
        Column {
            visible: rail._foldedAlpha > 0.01
            opacity: rail._foldedAlpha
            enabled: rail._exp < 0.35
            Layout.fillWidth: true
            spacing: 2

            S.TButton {
                x: Math.round((S.DS.railFoldedW - width) * 0.5)
                variant: "word"
                compact: true
                icon: "add"
                tooltip: "New ask (Ctrl+N)"
                onClicked: rail.newAskRequested()
            }

            S.TButton {
                x: Math.round((S.DS.railFoldedW - width) * 0.5)
                variant: "word"
                compact: true
                icon: "search"
                tooltip: "Search tasks (Ctrl+P)"
                onClicked: rail.searchRequested()
            }
        }

        // Primary Assistant places: Today, Tasks, Connections, Memory (smooth glide via expandProgress)
        Column {
            Layout.fillWidth: true
            Layout.topMargin: 4
            spacing: 2

            S.TRailRow {
                id: todayRow
                width: parent.width
                text: "Today"
                icon: "wb_sunny"
                badge: rail.needsYouCount > 0 ? String(rail.needsYouCount) : ""
                dotColor: rail.needsYouCount > 0 ? S.DS.attention : "transparent"
                active: rail.activePlace === "today"
                folded: rail.compactVisual
                showTick: true
                expandProgress: rail.expandProgress
                onClicked: if (rail.store) rail.store.openPlace("today")
            }

            S.TRailRow {
                id: tasksRow
                width: parent.width
                text: "Tasks"
                icon: "checklist"
                active: rail.activePlace === "tasks"
                    || (rail.activePlace === "task" && (rail.compactVisual || !rail.activeTaskInTopRecent))
                folded: rail.compactVisual
                showTick: true
                expandProgress: rail.expandProgress
                onClicked: if (rail.store) rail.store.openPlace("tasks")
            }

            S.TRailRow {
                id: connectionsRow
                width: parent.width
                text: "Connections"
                icon: "hub"
                active: rail.activePlace === "connections"
                folded: rail.compactVisual
                showTick: true
                expandProgress: rail.expandProgress
                onClicked: if (rail.store) rail.store.openPlace("connections")
            }

            S.TRailRow {
                id: memoryRow
                width: parent.width
                text: "Memory"
                icon: "psychology"
                active: rail.activePlace === "memory"
                folded: rail.compactVisual
                showTick: true
                expandProgress: rail.expandProgress
                onClicked: if (rail.store) rail.store.openPlace("memory")
            }
        }

        // Recent tasks (max 4, routines filtered before slicing so zero invisible delegate gaps exist)
        ColumnLayout {
            visible: rail._expandedAlpha > 0.01 && topRecentModel.count > 0
            opacity: rail._expandedAlpha
            Layout.fillWidth: true
            Layout.topMargin: 8
            spacing: 4

            S.TText {
                Layout.fillWidth: true
                leftPadding: 20
                rightPadding: 14
                text: "Recent"
                role: "meta"
                size: 13
                wght: 560
                ink: "meta"
            }

            ListView {
                id: recentList
                Layout.fillWidth: true
                Layout.preferredHeight: contentHeight + topMargin + bottomMargin
                visible: rail._expandedAlpha > 0.01 && topRecentModel.count > 0
                model: recentList.visible ? topRecentModel : null
                interactive: false
                clip: true
                topMargin: 2
                bottomMargin: 2
                spacing: 2
                cacheBuffer: 160
                boundsBehavior: Flickable.StopAtBounds
                reuseItems: false

                delegate: Item {
                    id: recentDel
                    required property int index
                    required property string taskId
                    required property string title
                    required property string icon
                    required property string state
                    required property bool riskTone

                    readonly property bool isWorking: state === "running" || state === "working"
                    readonly property bool isWaiting: state === "needs_you" || state === "waiting_user" || state === "paused_drift"
                    readonly property bool isFailed: state === "failed" || state === "interrupted"

                    width: ListView.view ? ListView.view.width : rail.width
                    height: recentRow.implicitHeight

                    S.TRailRow {
                        id: recentRow
                        width: parent.width
                        text: recentDel.title
                        icon: recentDel.icon.length > 0 ? recentDel.icon : "description"
                        dotColor: recentDel.isFailed ? S.DS.risk
                                : (recentDel.isWaiting ? S.DS.attention
                                : (recentDel.isWorking ? S.DS.accent : "transparent"))
                        active: rail.store !== null
                            && rail.store.activePlace === "task"
                            && rail.store.activeTaskId === recentDel.taskId
                        folded: rail.compactVisual
                        showTick: true
                        expandProgress: rail.expandProgress
                        onClicked: {
                            if (rail.store)
                                rail.store.openTask(recentDel.taskId, recentDel.title);
                        }
                    }
                }
            }
        }

        Item {
            Layout.fillHeight: true
        }

        // Quiet bottom Settings row (shared placement with Projects rail footer; opens PrefsSheet / Ctrl+,)
        S.TRailRow {
            id: settingsRow
            Layout.fillWidth: true
            text: "Settings"
            icon: "tune"
            active: false
            folded: rail.compactVisual
            showTick: false
            expandProgress: rail.expandProgress
            onClicked: rail.settingsRequested()
        }
    }
}
