import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import qs.modules.common.widgets
import qs.modules.stratum as S
import "../blocks"
import "../a2ui"

// Universal open-ended task stream composing ANY mix of inline blocks and conversational turns
// inside one virtualized ListView with heterogeneous delegates (reuseItems: false) and a
// deterministic 3-state sticky-bottom scroll latch (zero scroll-jacking).
Item {
    id: root

    property var store: null
    property bool compactColumns: false

    property bool pinnedToBottom: true
    property int unreadTailCount: 0
    property int delegateCreatedCount: 0
    property string findQuery: ""
    property var findHits: []
    property int findMatchIndex: -1
    property string _findMatchBlockId: ""
    readonly property int findMatchCount: Array.isArray(findHits) ? findHits.length : 0

    readonly property alias listView: streamList

    function _blockSearchText(row) {
        if (!row)
            return "";
        const parts = [
            row.title, row.subtitle, row.body, row.text,
            row.prompt, row.reply, row.meta
        ];
        let out = parts.filter(p => p !== undefined && p !== null && String(p).length > 0).join(" ");
        if (typeof row.payloadJson === "string" && row.payloadJson.length > 0) {
            try {
                const parsed = JSON.parse(row.payloadJson);
                if (parsed && typeof parsed === "object") {
                    for (const k of ["prompt", "reply", "body", "text", "title", "subtitle", "summary", "answer", "question"]) {
                        if (typeof parsed[k] === "string" && parsed[k].length > 0)
                            out += " " + parsed[k];
                    }
                }
            } catch (e) {}
        }
        return out.toLowerCase();
    }

    function _recomputeFindHits(jumpToMatch) {
        const needle = root.findQuery.trim().toLowerCase();
        if (needle.length < 2 || !root.blocksModel || typeof root.blocksModel.count !== "number") {
            root.findHits = [];
            root.findMatchIndex = -1;
            root._findMatchBlockId = "";
            if (!jumpToMatch)
                return;
            const distFromBottom = streamList.contentHeight - streamList.height - streamList.contentY;
            if (distFromBottom < 12) {
                root.pinnedToBottom = true;
                root.unreadTailCount = 0;
            }
            return;
        }
        const hits = [];
        let preservedIdx = -1;
        for (let i = 0; i < root.blocksModel.count; i++) {
            const r = root.blocksModel.get(i);
            if (root._blockSearchText(r).indexOf(needle) >= 0) {
                if (root._findMatchBlockId.length > 0 && String(r.blockId ?? r.id ?? "") === root._findMatchBlockId)
                    preservedIdx = hits.length;
                hits.push(i);
            }
        }
        root.findHits = hits;
        if (hits.length === 0) {
            root.findMatchIndex = -1;
            root._findMatchBlockId = "";
            return;
        }
        if (!jumpToMatch && preservedIdx >= 0) {
            root.findMatchIndex = preservedIdx;
            return;
        }
        const nextIdx = preservedIdx >= 0 ? preservedIdx : (hits.length - 1);
        root.findMatchIndex = nextIdx;
        const targetRow = root.blocksModel.get(hits[nextIdx]);
        root._findMatchBlockId = targetRow ? String(targetRow.blockId ?? targetRow.id ?? "") : "";
        if (jumpToMatch) {
            trailingSnapTimer.stop();
            root.pinnedToBottom = false;
            streamList.positionViewAtIndex(hits[nextIdx], ListView.Center);
        }
    }

    function setFindQuery(q) {
        const clean = String(q ?? "");
        root.findQuery = clean;
        if (clean.trim().length < 2)
            root._findMatchBlockId = "";
        root._recomputeFindHits(true);
    }

    function stepFind(delta) {
        const hits = Array.isArray(root.findHits) ? root.findHits : [];
        if (hits.length === 0)
            return;
        const d = Number(delta || 1);
        const cur = root.findMatchIndex < 0 ? 0 : root.findMatchIndex;
        const next = (cur + (d < 0 ? -1 : 1) + hits.length) % hits.length;
        root.findMatchIndex = next;
        const targetRow = root.blocksModel ? root.blocksModel.get(hits[next]) : null;
        root._findMatchBlockId = targetRow ? String(targetRow.blockId ?? targetRow.id ?? "") : "";
        trailingSnapTimer.stop();
        root.pinnedToBottom = false;
        streamList.positionViewAtIndex(hits[next], ListView.Center);
    }

    readonly property var blocksModel: (root.store && root.store.streamModel) ? root.store.streamModel.blocks : null

    property bool _autoScrolling: false
    property bool _snapQueued: false
    property double _snapWindowMs: 0
    property int _snapBurstCount: 0
    property real _lastSnappedContentH: -1
    property real _lastContentY: 0
    property var _seenBlockIds: ({})

    implicitWidth: parent ? parent.width : 720
    implicitHeight: parent ? parent.height : 600

    function parsePayload(raw) {
        if (typeof raw === "string" && raw.length > 0) {
            try { return JSON.parse(raw); } catch (e) { return {}; }
        }
        return (raw && typeof raw === "object") ? raw : {};
    }

    function snapToBottom() {
        if (root._autoScrolling || !root.pinnedToBottom || streamList.count <= 0 || streamList.dragging || streamList.moving) return;
        root._autoScrolling = true;
        streamList.positionViewAtEnd();
        root._lastContentY = streamList.contentY;
        root._lastSnappedContentH = streamList.contentHeight;
        root._autoScrolling = false;
    }

    function _streamHasUndoableTurn() {
        const m = root.blocksModel;
        if (!m || typeof m.count !== "number")
            return false;
        for (let i = m.count - 1; i >= 0; i--) {
            const r = m.get(i);
            if (r && r.undoable === true && r.undone !== true)
                return true;
        }
        return false;
    }

    property bool _destroyed: false
    Component.onDestruction: root._destroyed = true

    Timer {
        id: trailingSnapTimer
        interval: 120
        repeat: false
        onTriggered: {
            if (!root._destroyed && root.pinnedToBottom && !streamList.moving && !streamList.dragging) {
                root._snapBurstCount = 0;
                root.snapToBottom();
            }
        }
    }

    function _runQueuedSnap() {
        if (root._destroyed)
            return;
        root._snapQueued = false;
        if (!streamList || !root.pinnedToBottom || streamList.count <= 0 || streamList.moving || streamList.dragging)
            return;
        const now = Date.now();
        if (now - root._snapWindowMs > 250) {
            root._snapWindowMs = now;
            root._snapBurstCount = 1;
        } else {
            root._snapBurstCount++;
            if (root._snapBurstCount > 8) {
                trailingSnapTimer.restart();
                return;
            }
        }
        root.snapToBottom();
    }

    function scheduleSnapToBottom(force) {
        if (!root.pinnedToBottom || streamList.count <= 0)
            return;
        if (root._autoScrolling && !force)
            return;
        if (!force && Math.abs(streamList.contentHeight - root._lastSnappedContentH) < 1.0)
            return;
        if (force)
            root._snapBurstCount = 0;
        else if (Date.now() - root._snapWindowMs <= 250 && root._snapBurstCount >= 8) {
            trailingSnapTimer.restart();
            return;
        }
        if (root._snapQueued)
            return;
        root._snapQueued = true;
        Qt.callLater(root._runQueuedSnap);
    }

    function jumpToLatest() {
        root.pinnedToBottom = true;
        root.unreadTailCount = 0;
        root._snapBurstCount = 0;
        root.snapToBottom();
    }

    function handleTailAppended(addedCount) {
        var n = Math.max(1, Number(addedCount || 1));
        if (root.pinnedToBottom) {
            root.scheduleSnapToBottom(true);
        } else {
            root.unreadTailCount += n;
        }
    }

    Connections {
        target: root.blocksModel
        ignoreUnknownSignals: true

        function onRowsInserted(parent, first, last) {
            root.handleTailAppended(last - first + 1);
            if (root.findQuery.trim().length >= 2)
                root._recomputeFindHits(false);
        }

        function onRowsRemoved(parent, first, last) {
            if (root.findQuery.trim().length >= 2)
                root._recomputeFindHits(false);
        }

        function onDataChanged(topLeft, bottomRight) {
            if (root.findQuery.trim().length >= 2)
                root._recomputeFindHits(false);
        }

        function onModelReset() {
            root.pinnedToBottom = true;
            root.unreadTailCount = 0;
            root._snapQueued = false;
            root._snapBurstCount = 0;
            root._lastSnappedContentH = -1;
            root._lastContentY = 0;
            root._seenBlockIds = ({});
            root.findHits = [];
            root.findMatchIndex = -1;
            root._findMatchBlockId = "";
            if (root.findQuery.trim().length >= 2)
                root._recomputeFindHits(false);
        }
    }

    readonly property bool showRecoveryBar: root.store !== null
        && root.store.activeTaskId.length > 0
        && (root.store.activeTaskState === "interrupted" || root.store.activeTaskState === "failed")
    readonly property bool activeTaskReversible: {
        if (!root.store)
            return false;
        const activeTid = String(root.store.activeTaskId ?? "").trim();
        if (activeTid.length === 0)
            return false;
        if ("activeTaskReversible" in root.store)
            return Boolean(root.store.activeTaskReversible);
        const lens = root.store.activeLensSession;
        if (lens && typeof lens === "object") {
            const lensTid = String(lens.task_id ?? lens.taskId ?? "").trim();
            const lensSid = String(lens.session_id ?? lens.sessionId ?? "").trim();
            if ((lensTid.length > 0 && lensTid === activeTid)
                    || (lensSid.length > 0 && lensSid === String(root.store.activeSessionId ?? "").trim()))
                return true;
        }
        if (Array.isArray(root.store.unifiedUndoStack)) {
            for (let i = 0; i < root.store.unifiedUndoStack.length; i++) {
                const entry = root.store.unifiedUndoStack[i];
                if (!entry || typeof entry !== "object")
                    continue;
                const eTid = String(entry.taskId ?? entry.task_id ?? "").trim();
                if (eTid.length > 0 && eTid === activeTid)
                    return true;
            }
        }
        return root._streamHasUndoableTurn();
    }

    Item {
        id: recoveryWrap
        visible: root.showRecoveryBar
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.topMargin: visible ? 10 : 0
        height: visible ? (recoverySurface.implicitHeight + 6) : 0
        z: 10

        Rectangle {
            id: recoverySurface
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            width: Math.min(780, Math.max(240, parent.width))
            implicitHeight: Math.max(44, recoveryRow.implicitHeight + 16)
            height: implicitHeight
            radius: S.DS.rThumb
            color: S.DS.washSubtle

            RowLayout {
                id: recoveryRow
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 10
                spacing: 8

                S.TGlyph {
                    text: "error_outline"
                    size: 16
                    ink: "attention"
                }

                S.TText {
                    Layout.fillWidth: true
                    text: (root.store && root.store.activeTaskReason && root.store.activeTaskReason.length > 0)
                        ? ("Task stopped early · " + root.store.activeTaskReason)
                        : "This task stopped before finishing."
                    textFormat: Text.PlainText
                    role: "row"
                    size: 13
                    wght: 460
                    ink: "main"
                    wrapMode: Text.WordWrap
                }

                S.TButton {
                    variant: "primary"
                    compact: true
                    text: "Continue"
                    onClicked: {
                        if (!root.store)
                            return;
                        if (typeof root.store.recoverTask === "function")
                            root.store.recoverTask("continue");
                        else if (typeof root.store.recoverActiveTask === "function")
                            root.store.recoverActiveTask("continue");
                    }
                }

                S.TButton {
                    variant: "elevated"
                    compact: true
                    text: root.activeTaskReversible ? "Undo" : "Start fresh"
                    onClicked: {
                        if (!root.store)
                            return;
                        if (root.activeTaskReversible) {
                            if (typeof root.store.recoverTask === "function")
                                root.store.recoverTask("undo");
                            else if (typeof root.store.recoverActiveTask === "function")
                                root.store.recoverActiveTask("undo");
                        } else {
                            if (typeof root.store.recoverTask === "function")
                                root.store.recoverTask("leave");
                            else if (typeof root.store.recoverActiveTask === "function")
                                root.store.recoverActiveTask("leave");
                            if (typeof root.store.startNewAsk === "function")
                                root.store.startNewAsk();
                        }
                    }
                }
            }
        }
    }

    ListView {
        id: streamList
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: recoveryWrap.bottom
        anchors.bottom: parent.bottom
        clip: true
        reuseItems: false
        cacheBuffer: 320
        boundsBehavior: Flickable.StopAtBounds
        topMargin: root.compactColumns ? 16 : 24
        bottomMargin: 56
        spacing: 16
        model: root.blocksModel
        ScrollBar.vertical: StyledScrollBar {}
        onDraggingChanged: {
            if (dragging)
                trailingSnapTimer.stop();
        }

        footer: Item {
            id: streamFooter
            readonly property bool liveWorking: root.store !== null
                && root.store.activePlace === "task"
                && Boolean(root.store.taskRunning)
            readonly property bool hasPendingAsk: root.store !== null
                && root.store.activePlace === "task"
                && Array.isArray(root.store.pendingAsks)
                && root.store.pendingAsks.length > 0
            readonly property bool pendingAskIsQuestion: {
                if (!hasPendingAsk || !root.store)
                    return false;
                const t = String((root.store.pendingAsks[0] && root.store.pendingAsks[0].tool) ?? "").trim().toLowerCase();
                return t === "askuserquestion" || t === "question" || t === "ask_question" || t === "request_user_input" || t === "choose";
            }
            readonly property bool hasTrailingActivityTrail: {
                const m = root.blocksModel;
                const _c = streamList.count;
                if (!m || _c <= 0)
                    return false;
                for (let i = _c - 1; i >= 0; i--) {
                    const row = m.get(i);
                    if (!row) continue;
                    const bk = String(row.blockKind ?? row.kind ?? "");
                    const rl = String(row.role ?? "");
                    if (bk === "turn" && rl === "user")
                        break;
                    if (bk === "activity_trail" && String(row.status ?? "") === "running")
                        return true;
                }
                return false;
            }
            readonly property bool showPlanApproveBar: root.store !== null
                && root.store.activePlace === "task"
                && Boolean(root.store.planModeExitOffered)
                && !liveWorking
                && !hasPendingAsk
            readonly property string liveText: {
                if (hasPendingAsk)
                    return pendingAskIsQuestion ? "Waiting for your answer" : "Waiting for your OK";
                if (!liveWorking || !root.store)
                    return "";
                const think = String(root.store.streamingThinking ?? "").trim();
                if (think.length > 0) {
                    const lastLine = think.split(/\r?\n/).filter(x => x.trim().length > 0).pop() || "Thinking…";
                    return lastLine.length > 110 ? (lastLine.slice(0, 107) + "…") : lastLine;
                }
                if (hasTrailingActivityTrail)
                    return "";
                if (String(root.store.streamingText ?? "").trim().length > 0)
                    return "";
                const calls = Array.isArray(root.store.liveToolCalls) ? root.store.liveToolCalls : [];
                for (let i = calls.length - 1; i >= 0; i--) {
                    const c = calls[i];
                    if (c && !c.done) {
                        const v = String(c.verb ?? "").trim();
                        const l = String(c.label ?? "").trim();
                        if (v.length > 0)
                            return (l.length > 0 ? (v + " " + l) : v) + "…";
                    }
                }
                return "Working…";
            }
            readonly property bool showStatusRow: (hasPendingAsk || liveWorking) && liveText.length > 0
            width: streamList.width
            height: showStatusRow ? 38 : (showPlanApproveBar ? 50 : 0)
            visible: height > 0

            RowLayout {
                visible: streamFooter.showStatusRow
                width: Math.min(780, Math.max(240, parent.width)) - 24
                x: Math.max(12, Math.round((parent.width - width) * 0.5))
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8

                Rectangle {
                    width: 7
                    height: 7
                    radius: 4
                    color: streamFooter.hasPendingAsk ? S.DS.attention : S.DS.accent
                    Layout.alignment: Qt.AlignVCenter
                    SequentialAnimation on opacity {
                        running: streamFooter.showStatusRow && !streamFooter.hasPendingAsk && visible && (root.Window.window?.visible ?? true) && !S.DS.reduceMotion
                        loops: Animation.Infinite
                        NumberAnimation { from: 1.0; to: 0.3; duration: 700; easing.type: Easing.InOutSine }
                        NumberAnimation { from: 0.3; to: 1.0; duration: 700; easing.type: Easing.InOutSine }
                    }
                }

                S.TText {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: streamFooter.liveText
                    textFormat: Text.PlainText
                    role: "meta"
                    size: 13
                    wght: 480
                    ink: streamFooter.hasPendingAsk ? "attention" : "meta"
                    elide: Text.ElideRight
                }
            }

            RowLayout {
                visible: streamFooter.showPlanApproveBar && !streamFooter.showStatusRow
                width: Math.min(780, Math.max(240, parent.width)) - 24
                x: Math.max(12, Math.round((parent.width - width) * 0.5))
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8

                S.TText {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: "Plan ready — start when it looks good."
                    textFormat: Text.PlainText
                    role: "meta"
                    size: 13
                    wght: 480
                    ink: "sec"
                    elide: Text.ElideRight
                }

                S.TButton {
                    variant: "primary"
                    compact: true
                    text: "Start on this plan"
                    onClicked: {
                        if (root.store && typeof root.store.approveCurrentPlan === "function")
                            root.store.approveCurrentPlan();
                    }
                }

                S.TButton {
                    variant: "word"
                    compact: true
                    text: "Keep planning"
                    onClicked: {
                        if (root.store && typeof root.store.keepPlanningCurrentPlan === "function")
                            root.store.keepPlanningCurrentPlan();
                    }
                }
            }
        }

        onContentYChanged: {
            var distFromBottom = contentHeight - height - contentY;
            var movedUp = contentY < root._lastContentY - 0.5;
            root._lastContentY = contentY;
            if (root._autoScrolling) return;
            if (contentHeight > height && distFromBottom >= 12 && (movedUp || moving || dragging)) {
                root.pinnedToBottom = false;
                trailingSnapTimer.stop();
            } else if (distFromBottom < 12 && !movedUp && !root.pinnedToBottom) {
                root.pinnedToBottom = true;
                root.unreadTailCount = 0;
            }
        }

        onContentHeightChanged: {
            if (root.pinnedToBottom && !moving && !dragging && !root._autoScrolling) {
                root.scheduleSnapToBottom(false);
            }
        }

        Keys.onUpPressed: event => {
            var nextY = Math.max(0, streamList.contentY - 48);
            if (nextY < streamList.contentY) {
                streamList.contentY = nextY;
                event.accepted = true;
            }
        }

        Keys.onDownPressed: event => {
            var maxY = Math.max(0, streamList.contentHeight - streamList.height);
            var nextY = Math.min(maxY, streamList.contentY + 48);
            if (nextY > streamList.contentY) {
                streamList.contentY = nextY;
                event.accepted = true;
            }
        }

        Keys.onPressed: event => {
            var maxY = Math.max(0, streamList.contentHeight - streamList.height);
            if (event.key === Qt.Key_PageUp) {
                var nextY = Math.max(0, streamList.contentY - Math.max(120, streamList.height * 0.75));
                if (nextY < streamList.contentY) {
                    streamList.contentY = nextY;
                    event.accepted = true;
                }
            } else if (event.key === Qt.Key_PageDown) {
                var nextD = Math.min(maxY, streamList.contentY + Math.max(120, streamList.height * 0.75));
                if (nextD > streamList.contentY) {
                    streamList.contentY = nextD;
                    event.accepted = true;
                }
            } else if (event.key === Qt.Key_Home) {
                streamList.contentY = 0;
                event.accepted = true;
            } else if (event.key === Qt.Key_End) {
                root.jumpToLatest();
                event.accepted = true;
            }
        }

        delegate: Item {
            id: blockDel

            readonly property int blockIndex: index
            readonly property string bid: String(model.blockId ?? model.id ?? "")
            readonly property string bKind: String(model.blockKind ?? model.kind ?? "turn")
            readonly property var bData: {
                var parsed = root.parsePayload(model.payloadJson ?? model.dataJson ?? model.payload ?? model.data);
                var merged = {};
                for (var k in parsed) merged[k] = parsed[k];
                if (model.title !== undefined && merged.title === undefined) merged.title = model.title;
                if (model.subtitle !== undefined && merged.subtitle === undefined) merged.subtitle = model.subtitle;
                if (model.body !== undefined && merged.body === undefined) merged.body = model.body;
                if (model.status !== undefined && merged.status === undefined) merged.status = model.status;
                if (model.meta !== undefined && merged.meta === undefined) merged.meta = model.meta;
                if (model.text !== undefined && merged.text === undefined) merged.text = model.text;
                if (model.prompt !== undefined && merged.prompt === undefined) merged.prompt = model.prompt;
                if (model.reply !== undefined && merged.reply === undefined) merged.reply = model.reply;
                if (model.role !== undefined && merged.role === undefined) merged.role = model.role;
                if (model.undoable !== undefined && merged.undoable === undefined) merged.undoable = model.undoable;
                if (model.undone !== undefined && merged.undone === undefined) merged.undone = model.undone;
                if (model.turnId !== undefined && merged.turnId === undefined) merged.turnId = model.turnId;
                if (merged.id === undefined && bid.length > 0) merged.id = bid;
                return merged;
            }

            width: ListView.view ? ListView.view.width : root.width
            implicitHeight: blockLoader.implicitHeight
            height: implicitHeight

            Component.onCompleted: {
                root.delegateCreatedCount++;
                if (bid.length > 0) {
                    if (root._seenBlockIds[bid] && root.store && root.store.streamModel) {
                        root.store.streamModel.delegateRecreations = root.store.streamModel.delegateRecreations + 1;
                    }
                    root._seenBlockIds[bid] = true;
                }
            }

            Rectangle {
                visible: blockDel.bKind !== "turn" && root.findHits.indexOf(blockDel.blockIndex) >= 0
                x: Math.max(0, blockLoader.x - 6)
                y: 4
                width: 2
                height: Math.max(16, blockLoader.height - 8)
                radius: 1
                color: (root.findMatchIndex >= 0 && root.findHits[root.findMatchIndex] === blockDel.blockIndex)
                    ? S.DS.accent
                    : Qt.alpha(S.DS.accent, 0.45)
            }

            Loader {
                id: blockLoader
                readonly property var host: blockDel
                width: Math.min(760, Math.max(240, blockDel.width - 8))
                x: Math.max(0, Math.round((blockDel.width - width) * 0.5))
                sourceComponent: {
                    switch (blockDel.bKind) {
                    case "object_lens":      return objectLensComp;
                    case "worker_group":     return workerGroupComp;
                    case "browser_progress": return browserProgressComp;
                    case "routine_steps":    return routineStepsComp;
                    case "deliverable":      return deliverableComp;
                    case "meeting_capture":  return meetingCaptureComp;
                    case "a2ui":             return a2uiComp;
                    case "activity_trail":   return activityTrailComp;
                    case "turn":
                    default:                 return turnRowComp;
                    }
                }
            }
        }

        S.TEmptyState {
            visible: streamList.count === 0 && !(root.store && root.store.taskRunning)
            anchors.centerIn: parent
            icon: "article"
            title: "Ready when you are"
            message: "Ask a question, drop a file, or type below."
        }
    }

    // Top scroll-edge fade when scrolled down into stream history (solid mode only)
    Rectangle {
        visible: S.DS.glassMode === "solid" && streamList.contentY > 2
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: recoveryWrap.bottom
        height: 22
        z: 6
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.alpha(S.DS.baseWarm, 0.96) }
            GradientStop { position: 1.0; color: "transparent" }
        }
    }

    // Bottom fade scrim when content extends below viewport or floating Latest pill is shown (solid mode only)
    Rectangle {
        readonly property bool hasMoreBelow: (streamList.contentHeight - streamList.height - streamList.contentY) > 2
        visible: S.DS.glassMode === "solid" && (hasMoreBelow || (!root.pinnedToBottom && root.unreadTailCount > 0))
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: (!root.pinnedToBottom && (root.unreadTailCount > 0 || hasMoreBelow)) ? 52 : 22
        z: 6
        gradient: Gradient {
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 1.0; color: Qt.alpha(S.DS.baseWarm, 0.94) }
        }
    }

    S.TButton {
        id: latestBtn
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 10
        z: 8
        variant: "elevated"
        compact: true
        tabular: true
        icon: "arrow_downward"
        text: root.unreadTailCount > 0 ? ("Latest (" + root.unreadTailCount + ")") : "Latest"
        visible: !root.pinnedToBottom && (root.unreadTailCount > 0 || (streamList.contentHeight - streamList.height - streamList.contentY) > 120)
        onClicked: root.jumpToLatest()
    }

    Component {
        id: activityTrailComp
        ActivityTrailBlock {
            readonly property var h: parent ? parent.host : null
            width: parent ? parent.width : 640
            store: root.store
            blockData: h ? h.bData : ({})
            compactColumns: root.compactColumns
        }
    }

    Component {
        id: objectLensComp
        ObjectLensBlock {
            readonly property var h: parent ? parent.host : null
            width: parent ? parent.width : 640
            store: root.store
            blockData: h ? h.bData : ({})
            compactColumns: root.compactColumns
            onActionTriggered: (actId, spec) => {
                if (!root.store) return;
                var s = (spec && typeof spec === "object") ? spec : ({});
                if ((s.action || s.action_id) && typeof root.store.commandDispatched === "function") {
                    root.store.commandDispatched("run", {
                        action: String(s.action ?? s.action_id),
                        values: s.values ?? s.params ?? ({}),
                        expected_rev: s.expected_rev ?? undefined
                    });
                } else if (s.path && typeof root.store.openPanelDocument === "function") {
                    root.store.openPanelDocument(String(s.path), String(s.title ?? s.label ?? ""), 0, true);
                } else if ((s.objectHandle || s.uri) && typeof root.store.peekObject === "function") {
                    root.store.peekObject(s.objectHandle || { uri: String(s.uri), display_name: String(s.title ?? s.label ?? "Preview") });
                } else if (typeof root.store.submitComposer === "function") {
                    var label = String(s.prompt ?? s.label ?? s.title ?? actId ?? "").trim();
                    if (label.length > 0)
                        root.store.submitComposer(label);
                }
            }
        }
    }

    Component {
        id: workerGroupComp
        WorkerGroupBlock {
            readonly property var h: parent ? parent.host : null
            width: parent ? parent.width : 640
            store: root.store
            blockData: h ? h.bData : ({})
            compactColumns: root.compactColumns
        }
    }

    Component {
        id: browserProgressComp
        BrowserProgressBlock {
            readonly property var h: parent ? parent.host : null
            width: parent ? parent.width : 640
            store: root.store
            blockData: h ? h.bData : ({})
            compactColumns: root.compactColumns
            liveLease: root.store ? root.store.activeBrowserLease : null
            stageOpen: root.store ? root.store.stageStack.open : false
            onFillVaultRequested: { if (root.store) root.store.authorizeVaultFill(); }
            onHandBackRequested: { if (root.store) root.store.handBackWeb(); }
            onReloadRequested: { if (root.store) root.store.reloadWebTab(); }
            onRevokeLeaseConfirmed: { if (root.store) root.store.revokeOriginLease(); }
        }
    }

    Component {
        id: routineStepsComp
        RoutineStepsBlock {
            readonly property var h: parent ? parent.host : null
            width: parent ? parent.width : 640
            store: root.store
            blockData: h ? h.bData : ({})
            compactColumns: root.compactColumns
            onRepairStepRequested: stepIdx => {
                if (!root.store || typeof root.store.commandDispatched !== "function") return;
                var d = h ? (h.bData || ({})) : ({});
                var rid = String(d.routine_id ?? d.routineId ?? d.id ?? root.store.activeTaskId ?? "");
                if (resolvedDriftReason.length > 0) {
                    var stepList = Array.isArray(d.steps) ? d.steps : [];
                    var targetStep = (stepIdx >= 0 && stepIdx < stepList.length && stepList[stepIdx] && typeof stepList[stepIdx] === "object")
                        ? stepList[stepIdx]
                        : null;
                    if (targetStep && (targetStep.action || targetStep.kind)) {
                        var repairedStep = Object.assign({}, targetStep, {
                            action: String(targetStep.action ?? targetStep.kind ?? "click")
                        });
                        root.store.commandDispatched("routine_repair_step", {
                            routine_id: rid,
                            step_index: stepIdx + 1,
                            step: repairedStep
                        });
                    } else if (typeof root.store.openStage === "function") {
                        var lease = root.store.activeBrowserLease;
                        root.store.openStage("browser", "Show step " + (stepIdx + 1), lease ? String(lease.allowedOrigin ?? "") : "", {
                            allowedOrigin: lease ? String(lease.allowedOrigin ?? "") : "",
                            pagePath: lease ? String(lease.pagePath ?? "") : "",
                            state: "your_turn",
                            yourTurnEdge: true
                        });
                        root.store.actionHint = "Show Assistant step " + (stepIdx + 1) + " on the page to update this routine.";
                    }
                } else {
                    root.store.commandDispatched("routine_run", { routine_id: rid, unattended: false });
                }
            }
            onRunSafeStepsRequested: {
                if (!root.store || typeof root.store.commandDispatched !== "function") return;
                var d = h ? (h.bData || ({})) : ({});
                var rid = String(d.routine_id ?? d.routineId ?? d.id ?? root.store.activeTaskId ?? "");
                root.store.commandDispatched("routine_run", { routine_id: rid, unattended: false, stop_before_step: resolvedDriftIndex });
            }
            onPauseRoutineRequested: {
                if (!root.store) return;
                var d = h ? (h.bData || ({})) : ({});
                var rid = String(d.routine_id ?? d.routineId ?? d.id ?? root.store.activeTaskId ?? "");
                var isRec = Boolean(d.recording === true || String(d.state ?? "") === "recording");
                if (isRec) {
                    if (typeof root.store.commandDispatched === "function")
                        root.store.commandDispatched("routine_record_cancel", { routine_id: rid, session_id: String(d.session_id ?? "") });
                } else if (typeof root.store.pauseRoutine !== "function" && typeof root.store.commandDispatched === "function" && rid.length > 0) {
                    root.store.commandDispatched("routine_pause", { routine_id: rid });
                }
            }
            onResumeRoutineRequested: {
                if (!root.store) return;
                var d = h ? (h.bData || ({})) : ({});
                var rid = String(d.routine_id ?? d.routineId ?? d.id ?? root.store.activeTaskId ?? "");
                if (typeof root.store.resumeRoutine !== "function" && typeof root.store.commandDispatched === "function" && rid.length > 0) {
                    root.store.commandDispatched("routine_resume", { routine_id: rid });
                }
            }
        }
    }

    Component {
        id: deliverableComp
        DeliverableBlock {
            readonly property var h: parent ? parent.host : null
            width: parent ? parent.width : 640
            store: root.store
            blockData: h ? h.bData : ({})
            compactColumns: root.compactColumns
        }
    }

    Component {
        id: meetingCaptureComp
        MeetingCaptureBlock {
            readonly property var h: parent ? parent.host : null
            width: parent ? parent.width : 640
            store: root.store
            blockData: h ? h.bData : ({})
            compactColumns: root.compactColumns
            onFinishRequested: notes => {
                if (!root.store || typeof root.store.submitComposer !== "function")
                    return;
                if (!isRecording) {
                    var clean = String(notes ?? "").trim();
                    var prompt = clean.length > 0
                        ? ("Organize these meeting notes into decisions and next steps:\n\n" + clean)
                        : ("Organize the notes from " + resolvedTitle + " into decisions and next steps.");
                    root.store.submitComposer(prompt);
                }
            }
            onPointAtScreenRequested: {
                if (root.store && typeof root.store.requestScreenRegionCapture === "function") {
                    root.store.requestScreenRegionCapture("meeting");
                }
            }
        }
    }

    Component {
        id: a2uiComp
        A2UIListView {
            readonly property var h: parent ? parent.host : null
            readonly property var d: (h && h.bData) ? h.bData : ({})
            width: parent ? parent.width : 640
            a2uiModel: (root.store && typeof root.store.a2uiModelFor === "function")
                ? root.store.a2uiModelFor(String(d.artifact_id ?? ""))
                : (root.store ? root.store.a2uiModel : null)
            store: root.store
            compactColumns: root.compactColumns
            embedded: true
            onActionTriggered: (nid, actId, payload) => {
                if (!root.store || typeof root.store.commandDispatched !== "function") return;
                var artId = String(d.artifact_id ?? "");
                if (artId.length === 0 && a2uiModel && a2uiModel.artifactId)
                    artId = String(a2uiModel.artifactId);
                if (artId.length === 0)
                    artId = String(nid);
                if (actId === "install_app") {
                    if (typeof root.store.installA2uiApp === "function")
                        root.store.installA2uiApp(artId, String(d.title ?? ""), null);
                    else
                        root.store.commandDispatched("app_install", { tier: 2, app_id: artId, artifact_id: artId, task_id: root.store.activeTaskId || "" });
                } else if (actId === "remove_app") {
                    if (typeof root.store.uninstallA2uiApp === "function")
                        root.store.uninstallA2uiApp(artId, "");
                    else
                        root.store.commandDispatched("app_uninstall", { uuid: artId });
                } else if (actId === "export_sheet") {
                    var sheetPayload = typeof root.store.buildA2uiSheetPayload === "function"
                        ? root.store.buildA2uiSheetPayload(artId, String(d.title ?? "Export"), payload || ({}), null)
                        : ({ format: "xlsx", app_id: artId, values: payload || ({}) });
                    root.store.commandDispatched("studio_generate", sheetPayload);
                } else if (actId === "submit_choice") {
                    var pickLabel = (payload && typeof payload === "object") ? String(payload.label ?? "").trim() : "";
                    if (pickLabel.length > 0 && typeof root.store.submitComposer === "function")
                        root.store.submitComposer(pickLabel);
                } else {
                    root.store.commandDispatched("a2ui_action", {
                        task_id: root.store.activeTaskId || "",
                        artifact_id: artId,
                        node_id: nid,
                        action: actId,
                        payload: payload || ({})
                    });
                }
            }
            onEntityActivated: (nid, eid, obj) => {
                if (root.store && typeof root.store.peekObject === "function" && obj) {
                    root.store.peekObject(obj);
                }
            }
        }
    }

    Component {
        id: turnRowComp
        TurnRowBlock {
            readonly property var h: parent ? parent.host : null
            readonly property int rowIdx: h ? Number(h.blockIndex) : -1
            width: parent ? parent.width : 640
            store: root.store
            blockData: h ? h.bData : ({})
            compactColumns: root.compactColumns
            findQuery: root.findQuery
            findMatched: rowIdx >= 0 && root.findHits.indexOf(rowIdx) >= 0
            findCurrent: rowIdx >= 0 && root.findMatchIndex >= 0 && root.findHits[root.findMatchIndex] === rowIdx
        }
    }
}
