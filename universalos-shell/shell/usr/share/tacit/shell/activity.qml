//@ pragma UseQApplication
//@ pragma AppId activity
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

// Activity: Stratum Arena 3-plane system & process monitor (matching Settings & Pinax 1:1).
// Plane -1 left navigation rail (auto-folds to 82px when the right Inspector opens) + Plane 0 raised reading sheet
// + collapsible Plane 0 right Inspector sheet. Preserves all IPC, warm hide-on-close, and 0% hidden-window CPU contracts.

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.activity
import qs.modules.stratum as S

ApplicationWindow {
    id: root

    visible: true
    Binding { target: Quickshell; property: "watchFiles"; value: false }
    title: "Activity"

    width: 1040
    height: 720
    minimumWidth: 640
    minimumHeight: 460
    color: "transparent"

    onClosing: close => {
        close.accepted = false;
        root.visible = false;
    }
    Timer {
        id: idleQuit
        interval: 600000
        running: !root.visible
        onTriggered: Qt.quit()
    }

    Component.onCompleted: {
        MaterialThemeLoader.reapplyTheme();
        root.show(Quickshell.env("ACTIVITY_PAGE") ?? "");
    }

    readonly property alias factsData: facts
    Data {
        id: facts
        active: root.visible
        frozen: Ink.pointerRow !== ""
        onStuck: key => {
            root.tab = "Processes";
            root.selectGroup(key, true);
        }
    }

    // Navigation & Split Inspector state
    property string tab: "Overview"       // "Overview" | "Processes" | "Storage & I/O" | "Power"
    property bool inspectorOpen: false
    property bool manualRailFolded: false
    readonly property bool showInspector: root.inspectorOpen && root.tab === "Processes"
    readonly property bool railFolded: root.showInspector || root.manualRailFolded || root.width < 880
    readonly property int railW: root.railFolded ? S.DS.railFoldedW : S.DS.railExpandedW
    readonly property int inspectorW: 312
    property string selectedKey: ""
    property int selectedPid: 0
    property var pendingStuck: null
    property string procQuery: ""
    property string procSortKey: "mem"
    property bool procSortDesc: true
    property string pendingExpandKey: ""
    property bool procEverOpened: false
    property bool storageEverOpened: false
    property bool powerEverOpened: false
    property bool inspectorEverOpened: false

    onShowInspectorChanged: {
        if (showInspector) root.inspectorEverOpened = true;
        else facts.requestInspectPid(0);
    }
    onTabChanged: {
        facts.diskConfirm = "";
        if (root.tab === "Processes") root.procEverOpened = true;
        else if (root.tab === "Storage & I/O") {
            root.storageEverOpened = true;
            facts.ensureDisk();
        } else if (root.tab === "Power") {
            root.powerEverOpened = true;
        }
    }

    function selectGroup(key, openPanel) {
        root.selectedKey = key;
        root.selectedPid = 0;
        facts.requestInspectPid(0);
        if (openPanel !== false) root.inspectorOpen = true;
    }

    function selectPid(pid, groupKey, openPanel) {
        if (groupKey) root.selectedKey = groupKey;
        root.selectedPid = pid;
        facts.requestInspectPid(pid);
        if (openPanel !== false) root.inspectorOpen = true;
    }

    function jumpToGroup(key) {
        root.tab = "Processes";
        if (procTabLoader.item) procTabLoader.item.expandAndSelectGroup(key);
        else root.pendingExpandKey = key;
        root.selectGroup(key, true);
    }

    function jumpToPid(pid, groupKey) {
        root.tab = "Processes";
        if (groupKey) {
            if (procTabLoader.item) procTabLoader.item.expandAndSelectGroup(groupKey);
            else root.pendingExpandKey = groupKey;
        }
        root.selectPid(pid, groupKey, true);
    }

    function show(page) {
        const p = (page ?? "").trim().toLowerCase();
        if (p === "battery" || p === "power") {
            root.tab = "Power";
        } else if (p === "disk" || p === "storage") {
            root.tab = "Storage & I/O";
            facts.ensureDisk();
        } else if (p === "processes" || p === "procs") {
            root.tab = "Processes";
        } else if (p.startsWith("stuck:")) {
            const parts = p.split(":");
            root.pendingStuck = { pid: parseInt(parts[1] || "0"), secs: parseInt(parts[2] || "0"), at: Date.now() };
            root.tab = "Processes";
            root.tryStuck();
        } else {
            root.tab = "Overview";
        }
    }

    function tryStuck() {
        const s = root.pendingStuck;
        if (!s || !facts.raw) return;
        root.pendingStuck = null;
        const key = facts.stuckFromPid(s.pid, s.secs + (Date.now() - s.at) / 1000);
        if (key !== "") {
            root.jumpToPid(s.pid, key);
        }
    }

    Connections {
        target: facts
        function onRawChanged() { root.tryStuck(); }
    }

    IpcHandler {
        target: "activity"
        function page(name: string): void {
            root.show(name);
            root.visible = true;
            root.raise();
            root.requestActivate();
        }
        function present(): void {
            root.visible = true;
            root.raise();
            root.requestActivate();
        }
        function quit(): void { Qt.quit(); }
        function state(): string {
            return JSON.stringify({
                tab: root.tab,
                mode: facts.overview?.mode ?? "",
                paused: facts.paused,
                intervalMs: facts.intervalMs,
                inspectorOpen: root.showInspector,
                selectedKey: root.selectedKey,
                selectedPid: root.selectedPid,
                width: root.width,
                height: root.height
            });
        }
    }

    Item {
        id: shot
        anchors.fill: parent
        focus: true

        Shortcut { sequences: ["Ctrl+W", "Ctrl+Q"]; onActivated: root.close() }
        Shortcut {
            sequence: "Ctrl+F"
            onActivated: {
                if (root.railFolded) {
                    root.inspectorOpen = false;
                    root.manualRailFolded = false;
                }
                Qt.callLater(() => railSearch.focusField());
            }
        }
        Shortcut {
            sequence: "Ctrl+B"
            onActivated: {
                if (root.showInspector) root.inspectorOpen = false;
                else root.manualRailFolded = !root.manualRailFolded;
            }
        }
        Shortcut { sequence: "Ctrl+1"; onActivated: root.tab = "Overview" }
        Shortcut { sequence: "Ctrl+2"; onActivated: root.tab = "Processes" }
        Shortcut { sequence: "Ctrl+3"; onActivated: root.tab = "Storage & I/O" }
        Shortcut { sequence: "Ctrl+4"; onActivated: root.tab = "Power" }
        Keys.onEscapePressed: {
            if (facts.diskConfirm !== "") facts.diskConfirm = "";
            else if (inspectorLoader.item && inspectorLoader.item.confirmAction !== "") inspectorLoader.item.confirmAction = "";
            else if (root.showInspector) root.inspectorOpen = false;
            else root.close();
        }

        // Signature Stratum Arena 3-Plane Window Canvas (exact sibling of Settings & Pinax!)
        S.MaterialWindow {
            id: matWin
            anchors.fill: parent
            railWidth: root.railW
            inspectorWidth: root.showInspector ? root.inspectorW : 0
            radius: 0
            shadowStrength: 0.0

            Behavior on railWidth {
                NumberAnimation {
                    duration: S.DS.dur(220)
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: S.DS.easeArrive
                }
            }
            Behavior on inspectorWidth {
                NumberAnimation {
                    duration: S.DS.dur(220)
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: S.DS.easeArrive
                }
            }
        }

        // ── Plane -1 Left Navigation Rail (Concept C window-disc clearance top 38px)
        Item {
            id: railPane
            x: 0
            y: 0
            width: matWin.railWidth
            height: shot.height
            clip: true

            readonly property real exp: Math.max(0.0, Math.min(1.0, (width - S.DS.railFoldedW) / (S.DS.railExpandedW - S.DS.railFoldedW)))

            // Top search pill + manual rail fold toggle (unified S.DS.cornerTopInset matching Settings & Pinax)
            Item {
                id: railHead
                x: 0
                y: S.DS.cornerTopInset
                width: railPane.width
                height: 34

                S.SearchInput {
                    id: railSearch
                    visible: railPane.exp > 0.4
                    opacity: railPane.exp
                    anchors.left: parent.left
                    anchors.leftMargin: 12
                    anchors.right: foldRailBtn.left
                    anchors.rightMargin: 4
                    anchors.verticalCenter: parent.verticalCenter
                    placeholder: "Search"
                    onTextChanged: {
                        if (root.procQuery !== text) {
                            root.procQuery = text;
                            if (procTabLoader.item) procTabLoader.item.query = text;
                            if (text.trim().length > 0 && root.tab !== "Processes")
                                root.tab = "Processes";
                        }
                    }
                    onCleared: {
                        root.procQuery = "";
                        if (procTabLoader.item) procTabLoader.item.query = "";
                    }
                    onDismissed: shot.forceActiveFocus()
                }

                S.TButton {
                    id: foldRailBtn
                    anchors.right: parent.right
                    anchors.rightMargin: root.railFolded ? Math.round((railPane.width - width) * 0.5) : 10
                    anchors.verticalCenter: parent.verticalCenter
                    icon: root.railFolded ? "left_panel_open" : "left_panel_close"
                    tooltip: root.railFolded ? "Show sidebar · Ctrl+B" : "Hide sidebar · Ctrl+B"
                    variant: "word"
                    compact: true
                    onClicked: {
                        if (root.showInspector) root.inspectorOpen = false;
                        else root.manualRailFolded = !root.manualRailFolded;
                    }
                }
            }

            S.TButton {
                visible: railPane.exp <= 0.4
                anchors.horizontalCenter: parent.horizontalCenter
                y: railHead.y + 42
                icon: "search"
                variant: "word"
                compact: true
                tooltip: "Search processes · Ctrl+F"
                onClicked: {
                    root.inspectorOpen = false;
                    root.manualRailFolded = false;
                    Qt.callLater(() => railSearch.focusField());
                }
            }

            // Section header
            S.TText {
                visible: railPane.exp > 0.5
                opacity: railPane.exp
                x: 20
                y: railHead.y + 44
                text: "Activity"
                role: "meta"
                size: 13
                wght: 560
                ink: "meta"
            }

            // Primary Navigation (native Stratum TRailRow with warm-sand 2.5px tick preserved when folded)
            Column {
                x: 0
                y: railHead.y + 68
                width: railPane.width
                spacing: 3

                S.TRailRow {
                    width: railPane.width
                    text: "Overview"
                    icon: "monitoring"
                    badge: facts.cpuRailBadge
                    active: root.tab === "Overview"
                    folded: root.railFolded
                    expandProgress: railPane.exp
                    showTickWhenFolded: true
                    onClicked: root.tab = "Overview"
                }

                S.TRailRow {
                    width: railPane.width
                    text: "Processes"
                    icon: "list_alt"
                    badge: facts.procsRailBadge
                    active: root.tab === "Processes"
                    folded: root.railFolded
                    expandProgress: railPane.exp
                    showTickWhenFolded: true
                    onClicked: root.tab = "Processes"
                }

                S.TRailRow {
                    width: railPane.width
                    text: "Storage"
                    icon: "hard_drive"
                    badge: facts.storageRailBadge
                    dotColor: facts.storageWarn ? S.DS.attention : "transparent"
                    active: root.tab === "Storage & I/O"
                    folded: root.railFolded
                    expandProgress: railPane.exp
                    showTickWhenFolded: true
                    onClicked: root.tab = "Storage & I/O"
                }

                S.TRailRow {
                    width: railPane.width
                    text: "Power"
                    icon: facts.snap?.battery?.charging ? "battery_charging_full" : "bolt"
                    badge: facts.powerRailBadge
                    dotColor: facts.powerWarn ? S.DS.attention : "transparent"
                    active: root.tab === "Power"
                    folded: root.railFolded
                    expandProgress: railPane.exp
                    showTickWhenFolded: true
                    onClicked: root.tab = "Power"
                }
            }

            // Bottom stationary sampling controls (hairline aligned to Plane 0 sheet footer across the seam!)
            Column {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: root.railFolded ? 12 : 14
                anchors.rightMargin: root.railFolded ? 12 : 14
                anchors.bottomMargin: S.DS.sheetInset + 12
                spacing: 10

                Rectangle {
                    width: parent.width
                    height: 1
                    color: S.DS.hairlineSoft
                }

                RowLayout {
                    visible: !root.railFolded
                    width: parent.width
                    height: 30
                    spacing: 6

                    Item {
                        id: liveRowBtn
                        Layout.fillWidth: true
                        implicitHeight: 30
                        activeFocusOnTab: visible
                        Accessible.role: Accessible.Button
                        Accessible.name: facts.paused ? "Resume live updates" : "Pause live updates"
                        Keys.onReturnPressed: facts.togglePaused()
                        Keys.onEnterPressed: facts.togglePaused()
                        Keys.onSpacePressed: facts.togglePaused()

                        S.MaterialSurface {
                            anchors.fill: parent
                            radius: S.DS.rControl
                            role: 1
                            fillColor: liveMa.containsMouse ? S.DS.washSubtle : "transparent"
                            opacity: liveMa.containsMouse ? 1.0 : 0.0
                        }
                        S.TFocusRing {
                            anchors.fill: parent
                            shown: liveRowBtn.activeFocus
                            corner: S.DS.rControl
                        }

                        Row {
                            anchors.left: parent.left
                            anchors.leftMargin: 6
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 6

                            S.TGlyph {
                                anchors.verticalCenter: parent.verticalCenter
                                text: facts.paused ? "play_arrow" : "pause"
                                size: 15
                                ink: facts.paused ? "attention" : "meta"
                            }
                            S.TText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: facts.paused ? "Paused" : "Live"
                                role: "meta"
                                size: 13
                                wght: 500
                                ink: facts.paused ? "main" : "sec"
                            }
                        }

                        MouseArea {
                            id: liveMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onPressed: S.DS.markPointer()
                            onClicked: facts.togglePaused()
                        }
                    }

                    S.TButton {
                        text: facts.intervalLabel
                        variant: "subtle"
                        compact: true
                        tabular: true
                        tooltip: "Refresh rate (1s / 2s / 5s)"
                        onClicked: facts.cycleInterval()
                    }
                }

                // Single-row 30px folded footer: locks rail hairline at y=658 (0px step across ALL 3 panes!)
                Row {
                    visible: root.railFolded
                    anchors.horizontalCenter: parent.horizontalCenter
                    height: 30
                    spacing: 4

                    Item {
                        id: foldedLiveBtn
                        anchors.verticalCenter: parent.verticalCenter
                        width: 22
                        height: 28
                        activeFocusOnTab: visible
                        Accessible.role: Accessible.Button
                        Accessible.name: facts.paused ? "Resume live updates" : "Pause live updates"
                        Keys.onReturnPressed: facts.togglePaused()
                        Keys.onEnterPressed: facts.togglePaused()
                        Keys.onSpacePressed: facts.togglePaused()

                        S.MaterialSurface {
                            anchors.fill: parent
                            radius: S.DS.rControl
                            role: 1
                            fillColor: foldedLiveMa.containsMouse ? S.DS.washSubtle : "transparent"
                            opacity: foldedLiveMa.containsMouse ? 1.0 : 0.0
                        }
                        S.TFocusRing {
                            anchors.fill: parent
                            shown: foldedLiveBtn.activeFocus
                            corner: S.DS.rControl
                        }

                        S.TGlyph {
                            anchors.centerIn: parent
                            text: facts.paused ? "play_arrow" : "pause"
                            size: 15
                            ink: facts.paused ? "attention" : "meta"
                        }

                        S.TTooltip {
                            text: facts.paused ? "Paused — click to resume" : "Live — click to pause"
                            hovered: foldedLiveMa.containsMouse && !foldedLiveMa.pressed
                            below: false
                        }

                        MouseArea {
                            id: foldedLiveMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onPressed: S.DS.markPointer()
                            onClicked: facts.togglePaused()
                        }
                    }

                    S.TButton {
                        anchors.verticalCenter: parent.verticalCenter
                        text: facts.intervalLabel
                        variant: "subtle"
                        compact: true
                        tabular: true
                        tooltip: "Refresh rate (1s / 2s / 5s)"
                        onClicked: facts.cycleInterval()
                    }
                }
            }
        }

        // ── Plane 0 Center Raised Reading Sheet (exact shader bounds: sheetT=32 in Buttons mode, 20 in Headband)
        Item {
            id: mainSheet
            x: matWin.railWidth
            y: matWin.sheetTop
            width: Math.max(360, shot.width - x - S.DS.sheetInset - (matWin.inspectorWidth > 0 ? matWin.inspectorWidth + S.DS.sheetGap : 0))
            height: Math.max(200, shot.height - y - S.DS.sheetInset)
            clip: true

            OverviewTab {
                id: overviewTab
                anchors.fill: parent
                visible: root.tab === "Overview"
                facts: root.factsData
                onInspectGroup: key => root.jumpToGroup(key)
                onOpenProcesses: sortBy => {
                    root.procSortKey = sortBy;
                    root.procSortDesc = true;
                    if (procTabLoader.item) {
                        procTabLoader.item.sortKey = sortBy;
                        procTabLoader.item.sortDesc = true;
                    }
                    root.tab = "Processes";
                }
            }

            Loader {
                id: procTabLoader
                anchors.fill: parent
                active: root.tab === "Processes" || root.procEverOpened
                visible: root.tab === "Processes"
                sourceComponent: Component {
                    ProcessesTab {
                        facts: root.factsData
                        query: root.procQuery
                        sortKey: root.procSortKey
                        sortDesc: root.procSortDesc
                        selectedKey: root.selectedKey
                        selectedPid: root.selectedPid
                        inspectorOpen: root.inspectorOpen
                        onToggleInspector: root.inspectorOpen = !root.inspectorOpen
                        onSelectGroup: key => root.selectGroup(key, true)
                        onSelectPid: (pid, gk) => root.selectPid(pid, gk, true)
                    }
                }
                onLoaded: {
                    if (root.pendingExpandKey !== "") {
                        const k = root.pendingExpandKey;
                        root.pendingExpandKey = "";
                        item.expandAndSelectGroup(k);
                    }
                }
            }

            Loader {
                id: storageTabLoader
                anchors.fill: parent
                active: root.tab === "Storage & I/O" || root.storageEverOpened
                visible: root.tab === "Storage & I/O"
                sourceComponent: Component {
                    StorageTab {
                        facts: root.factsData
                        onInspectPid: (pid, gk) => root.jumpToPid(pid, gk)
                    }
                }
            }

            Loader {
                id: powerTabLoader
                anchors.fill: parent
                active: root.tab === "Power" || root.powerEverOpened
                visible: root.tab === "Power"
                sourceComponent: Component {
                    PowerTab {
                        facts: root.factsData
                        onInspectGroup: key => root.jumpToGroup(key)
                    }
                }
            }
        }

        // ── Plane 0 Collapsible Right Split Inspector Sheet (strictly scoped to Processes)
        Loader {
            id: inspectorLoader
            active: root.showInspector || root.inspectorEverOpened
            visible: matWin.inspectorWidth > 20
            x: shot.width - S.DS.sheetInset - matWin.inspectorWidth
            y: matWin.sheetTop
            width: root.inspectorW
            height: Math.max(200, shot.height - y - S.DS.sheetInset)
            clip: true
            sourceComponent: Component {
                InspectorPane {
                    facts: root.factsData
                    selectedKey: root.selectedKey
                    selectedPid: root.selectedPid
                    onClosed: root.inspectorOpen = false
                    onPickPid: (pid, gk) => root.selectPid(pid, gk, true)
                }
            }
        }
    }

    // ── Render harness: ACTIVITY_RENDER=<dir> with ACTIVITY_FIXTURE=<json>
    readonly property string renderDir: Quickshell.env("ACTIVITY_RENDER") ?? ""
    FileView {
        id: fixture
        path: root.renderDir !== "" ? facts.fixture : ""
        blockLoading: false
        printErrors: false
    }
    property var states: []
    property int si: 0
    Timer {
        id: renderStep
        interval: 900
        running: root.renderDir !== "" && root.visible
        onTriggered: {
            if (root.states.length === 0) {
                root.states = JSON.parse(fixture.text());
                root.si = 0;
                root.load(root.states[0]);
                renderStep.restart();
                return;
            }
            shot.grabToImage(g => {
                g.saveToFile(`${root.renderDir}/activity-${root.states[root.si].name}.png`);
                root.si++;
                if (root.si >= root.states.length) Qt.quit();
                else {
                    root.load(root.states[root.si]);
                    renderStep.restart();
                }
            });
        }
    }
    function load(st) {
        facts.quit = null;
        facts.memAlarm = false;
        facts.letFinish = ({});
        facts.snap = null;
        facts.raw = null;
        facts.dischargeWatts = 0;
        facts.cpuShare = ({});
        if (st.disk) facts.disk = st.disk;
        facts.feed((st.lines ?? []).map(l => JSON.stringify(l)));
        root.show(st.tab ?? "Overview");
        Ink.previewHover = st.hover ?? "";
    }
}
