import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S

/**
 * The Claude app's third column: Results and Agents (AgentsPane: what the agents found; sub-agents,
 * workflow runs, background commands) and Files (what the session touched, the project, a read-only
 * viewer). The review (ChangesPanel; Made for a session outside a git repository that only made new
 * files) opens from Results and from the conversation, with a way back to Results. Drag its left
 * edge to widen it; the width is remembered. Results and Agents are offered once the session has run
 * (a new one has nothing in them yet).
 */
Item {
    id: side

    property var changes: ({ files: [], add: 0, del: 0 })
    property var items: []
    property var derived: null        // agent-host's reading of the items (rows.rs derived), null with an older host
    // a lean host holds the items: a file's edits are read from it (fn(path, cwd, keys, done)), again at each new revision
    property var editsFn: null
    property int itemsRev: 0
    property string cwd: ""
    property string sessionId: ""
    property bool fresh: false
    property bool locked: false
    property var caps: null
    property string tab: "files"      // results | agents | files | review
    property var host: null
    property var livefs: null          // what the turn running now is changing (Files' map)
    property real livefsTurn: 0
    property var copyFiles: []
    property string copyOf: ""
    property string copyAfter: ""
    property bool copyKept: false
    property var chooseItems: []
    property var chosen: []
    signal chooseToggled(string path)
    property string running: ""       // the words of the step running now
    property var agentsInfo: null
    property bool canStop: false
    property real clock: Date.now()
    signal stopRequested(string task)
    property real maxWidth: 900
    property bool over: false          // opened over the conversation (no room beside it)
    property color base: "transparent"  // the window's ground, solid under the panel when it is over
    signal closeRequested()
    signal showRequested()
    property var sendFn: null           // the review's comments go through the conversation's send
    property string agentName: "Claude Code"
    signal attachRequested(string path)   // Made: a file for the next message
    signal pictureRequested(string path)  // Agents: a step's picture, in the window's viewer
    signal restartHostRequested()         // Results: the background service has no Results

    readonly property alias review: reviewPanel
    readonly property alias files: filesPane
    readonly property int resultsCount: (agentsPane.results?.findings ?? []).filter(f => f.status !== "fixed" && f.need !== "settled").length
    readonly property int agentsCount: {
        const info = side.agentsInfo;
        if (!info) return 0;
        const swarms = info.swarms ?? [];
        const swarmWorkers = swarms.length === 1 ? (swarms[0].agents ?? []).length : swarms.length;
        return (info.workflows ?? []).length + swarmWorkers + (info.agents ?? []).length + (info.shells ?? []).length;
    }
    readonly property int filesCount: (side.changes?.files ?? []).length
    readonly property bool supportsAgents: (side.caps?.helpers !== false)
        || !!side.agentsInfo?.runtime
        || ["codex", "opencode", "pi"].includes(side.agentsInfo?.tool ?? "")
        || ((side.agentsInfo?.agents?.length ?? 0) > 0)
        || ((side.agentsInfo?.workflows?.length ?? 0) > 0)
        || ((side.agentsInfo?.swarms?.length ?? 0) > 0)
    readonly property string fourthTabLabel: {
        const t = side.agentsInfo?.tool ?? "";
        if (t === "codex") return "Workspace";
        if (t === "opencode") return "OpenCode";
        if (t === "pi") return "Runtime";
        return "Activity";
    }
    readonly property var tabs: side.fresh ? [{ key: "files", label: "Files" }]
        : side.supportsAgents
            ? [{ key: "review", label: "Changes" }, { key: "files", label: "Files" }, { key: "results", label: "Results" }, { key: "agents", label: side.fourthTabLabel }]
            : [{ key: "review", label: "Changes" }, { key: "files", label: "Files" }, { key: "results", label: "Results" }]
    readonly property alias agents: agentsPane
    function openAgent(id) { side.tab = "agents"; agentsPane.openAgent(id); side.showRequested(); }
    function openRun(run) { side.tab = "agents"; agentsPane.openRun(run); side.showRequested(); }
    function openSwarm(swarm, opts) { side.tab = "agents"; agentsPane.openSwarm(swarm, opts); side.showRequested(); }
    readonly property string shownTab: side.fresh ? "files" : (!side.supportsAgents && side.tab === "agents" ? "results" : side.tab)

    // a file at a line (or at the first line holding `find`), from the conversation or Review
    function openFile(path, line, find) {
        side.tab = "files";
        filesPane.open(path, line, find);
        side.showRequested();
    }

    // Docked: rendered directly inside S.MaterialWindow's Plane 0-R raised reading sheet (zero hairline!).
    // Overlaid on narrow windows: raised Stratum floating sheet (role 4) with soft contact AO.
    S.MaterialSurface {
        visible: side.over
        anchors.fill: parent
        radius: S.DS.rGroup
        role: 4
        fillColor: S.DS.floatingRailGround
        edgeColor: "transparent"
        shadowStrength: 0.88
    }

    // ── width: dragged, remembered (async load — zero startup disk stall) ──
    PersistedState {
        id: widthState
        path: `${Directories.state}/user/claude-panel-width.txt`
        fallback: "420"
        onReady: val => {
            const n = Number(String(val || "").trim());
            if (isFinite(n) && n >= 320 && n <= 900) side.chosenWidth = n;
        }
    }
    property real chosenWidth: 420
    // a file on the Agents trail or a code Review diff gets room for full single-line diffs; Back gives it back
    readonly property bool wide: ((side.shownTab === "agents" || side.shownTab === "results") && agentsPane.wantsWide) || side.shownTab === "review"
    readonly property real targetWide: side.shownTab === "review" ? 500 : 640
    readonly property real targetWidth: Math.max(320, Math.min(side.chosenWidth + (side.wide ? Math.max(0, side.targetWide - side.chosenWidth) : 0), side.maxWidth))
    readonly property bool widening: wideAnim.running || (!grip.pressed && Math.abs(side.implicitWidth - side.targetWidth) > 0.5)
    property real wideBy: side.wide ? Math.max(0, (side.shownTab === "review" ? 500 : 640) - side.chosenWidth) : 0
    // not while the edge is dragged: eased, it swung the edge out past the pointer and back
    Behavior on wideBy {
        enabled: !grip.pressed
        NumberAnimation {
            id: wideAnim
            duration: S.DS.dur(180)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: S.DS.easeArrive
        }
    }
    implicitWidth: Math.max(320, Math.min(side.chosenWidth + side.wideBy, side.maxWidth))

    MouseArea {
        id: grip
        enabled: !side.over
        visible: !side.over
        anchors { left: parent.left; top: parent.top; bottom: parent.bottom; leftMargin: -3 }
        width: 7
        z: 10
        hoverEnabled: true
        cursorShape: Qt.SplitHCursor
        property real startX: 0
        property real startWidth: 0
        property real startChosen: 0
        onPressed: m => {
            S.DS.markPointer();
            const refItem = side.parent || side;
            startX = grip.mapToItem(refItem, m.x, 0).x;
            startWidth = side.implicitWidth;
            startChosen = side.chosenWidth;
        }
        // while a file page holds the panel at 640 (or Review at 500), only a width past that is yours: dragged no wider, it stays as you had it
        onPositionChanged: m => {
            if (!pressed) return;
            const refItem = side.parent || side;
            const curX = grip.mapToItem(refItem, m.x, 0).x;
            const w = Math.max(320, Math.min(side.maxWidth, startWidth - (curX - startX)));
            const floorW = side.shownTab === "review" ? 500 : 640;
            side.chosenWidth = side.wide && w <= floorW ? Math.min(startChosen, floorW) : w;
        }
        onReleased: widthState.save(Math.round(side.chosenWidth) + "\n")
    }
    Rectangle {   // where to drag: shown only while the grip is hovered or held
        visible: grip.visible
        anchors { left: parent.left; top: parent.top; bottom: parent.bottom; topMargin: 40; bottomMargin: 40 }
        width: 2
        radius: 1
        color: S.DS.accent
        opacity: grip.pressed ? 0.8 : grip.containsMouse ? 0.5 : 0
        Behavior on opacity { NumberAnimation { duration: S.DS.dur(140) } }
    }

    FilesPane {
        id: filesPane
        x: 0
        y: 10
        // Keep hidden FilesPane at a steady width while other tabs animate/widen (and lay out once at
        // targetWidth when narrowing back to Files): CodeTree lays out every project file on width changes.
        width: visible ? (side.widening ? side.targetWidth : parent.width) : side.chosenWidth
        height: Math.max(0, parent.height - 20)
        clip: true
        visible: side.shownTab === "files"
        cwd: side.cwd
        sessionId: side.sessionId
        items: side.items
        derived: side.derived
        changes: side.changes
        livefs: side.livefs
        livefsTurn: side.livefsTurn
        copyFiles: side.copyFiles
        copyOf: side.copyOf
        copyAfter: side.copyAfter
        copyKept: side.copyKept
        host: side.host
        chooseItems: side.chooseItems
        chosen: side.chosen
        onChooseToggled: p => side.chooseToggled(p)
        running: side.running
        tabs: side.tabs
        onTabPicked: key => side.tab = key
        onCloseRequested: side.closeRequested()
    }

    AgentsPane {
        id: agentsPane
        anchors { fill: parent; topMargin: 10; bottomMargin: 10 }
        visible: side.shownTab === "agents" || side.shownTab === "results"
        root: side.shownTab === "results" ? "results" : "agents"
        host: side.host
        sessionId: side.sessionId
        info: side.agentsInfo
        files: side
        cwd: side.cwd
        canStop: side.canStop
        now: side.clock
        tabs: side.tabs
        onTabPicked: key => side.tab = key
        onCloseRequested: side.closeRequested()
        onStopRequested: task => side.stopRequested(task)
        onPictureRequested: p => side.pictureRequested(p)
        onRestartHostRequested: side.restartHostRequested()
        onReviewRequested: { reviewPanel.showTurn(null); side.tab = "review"; }
    }
    ChangesPanel {
        id: reviewPanel
        x: 0
        y: 10
        width: visible ? (side.widening ? side.targetWidth : parent.width) : side.chosenWidth
        height: Math.max(0, parent.height - 20)
        clip: true
        visible: side.shownTab === "review"
        changes: side.changes
        derived: side.derived
        items: side.items
        editsFn: side.editsFn
        itemsRev: side.itemsRev
        locked: side.locked
        sessionId: side.sessionId
        cwd: side.cwd
        tabs: side.tabs
        backLabel: ""
        onBackRequested: side.tab = "results"
        onTabPicked: key => side.tab = key
        onOpenRequested: (abs, line) => side.openFile(abs, line, "")
        sendFn: side.sendFn
        agentName: side.agentName
        onAttachRequested: path => side.attachRequested(path)
        onCloseRequested: side.closeRequested()
    }
}
