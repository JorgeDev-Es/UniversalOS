import QtQuick
import QtQuick.Layouts
import qs.modules.stratum as S
import "../a2ui"

// Parallel workers inline block (1..6 live workers in tabular scan grid with hover-revealed Steer/Stop).
// Backed directly by store.workerModel.workers ListModel (zero live Repeater reassignment).
Item {
    id: root

    property var store: null
    property var blockData: ({})
    property bool compactColumns: false

    property string title: "Parallel workers"
    property var workersModel: null

    signal workerSelected(string workerId, string title)
    signal workerSteerRequested(string workerId, string title)
    signal workerStopRequested(string workerId)

    readonly property var d: (root.blockData && typeof root.blockData === "object") ? root.blockData : ({})
    readonly property var resolvedModel: root.workersModel
        ? root.workersModel
        : (root.store && root.store.workerModel ? root.store.workerModel.workers : fallbackWorkers)
    readonly property string selectedId: (root.store && root.store.workerModel)
        ? String(root.store.workerModel.selectedWorkerId ?? "")
        : ((root.store && root.store.scopedWorkerId) ? String(root.store.scopedWorkerId) : "")
    readonly property var summaryFacts: {
        var f = d.summaryFacts ?? d.facts ?? [];
        if (typeof f === "string" && f.length > 0) {
            try { return JSON.parse(f); } catch (e) { return []; }
        }
        return Array.isArray(f) ? f : [];
    }
    readonly property string summaryMeta: String(d.summaryMeta ?? "")

    readonly property string liveCountSummary: {
        var m = root.resolvedModel;
        if (!m || typeof m.count !== "number") return "";
        var _rev = (root.store && root.store.workerModel) ? root.store.workerModel.rev : 0;
        var running = 0;
        var done = 0;
        var stopped = 0;
        for (var i = 0; i < m.count; i++) {
            var it = m.get(i);
            if (!it) continue;
            var st = String(it.state ?? "");
            if (st === "done") done++;
            else if (st === "stopped" || st === "failed") stopped++;
            else if (st === "running" || st === "waiting") running++;
        }
        var parts = [];
        if (running > 0) parts.push(running + " running");
        if (done > 0) parts.push(done + " done");
        if (stopped > 0) parts.push(stopped + " stopped");
        return parts.length > 0 ? parts.join(" · ") : (m.count + " total");
    }

    implicitWidth: parent ? parent.width : 640
    implicitHeight: col.implicitHeight

    ListModel { id: fallbackWorkers }

    function syncFallback() {
        if (root.workersModel || (root.store && root.store.workerModel)) return;
        var data = (root.blockData && typeof root.blockData === "object") ? root.blockData : ({});
        var raw = data.workers ?? [];
        if (typeof raw === "string" && raw.length > 0) {
            try { raw = JSON.parse(raw); } catch (e) { raw = []; }
        }
        var arr = Array.isArray(raw) ? raw : [];
        for (var i = 0; i < arr.length; i++) {
            var w = arr[i] || {};
            var entry = {
                workerId: String(w.workerId ?? w.worker_id ?? w.id ?? ("w_" + i)),
                icon: String(w.icon ?? "hub"),
                title: String(w.title ?? w.name ?? ""),
                stepText: String(w.stepText ?? w.step_text ?? w.step ?? ""),
                statusText: String(w.statusText ?? w.status ?? ""),
                state: String(w.state ?? "running")
            };
            if (i < fallbackWorkers.count) {
                var cur = fallbackWorkers.get(i);
                for (var k in entry) {
                    if (cur[k] !== entry[k]) fallbackWorkers.setProperty(i, k, entry[k]);
                }
            } else {
                fallbackWorkers.append(entry);
            }
        }
        while (fallbackWorkers.count > arr.length) fallbackWorkers.remove(fallbackWorkers.count - 1, 1);
    }

    function iconForWorker(connectorId, title, kind) {
        var c = String(connectorId ?? "").toLowerCase();
        var t = String(title ?? "").toLowerCase();
        if (t.indexOf("flight") >= 0) return "flight";
        if (t.indexOf("hotel") >= 0 || t.indexOf("ryokan") >= 0) return "hotel";
        if (c.indexOf("cal") >= 0 || t.indexOf("calendar") >= 0) return "calendar_month";
        if (t.indexOf("budget") >= 0 || t.indexOf("sheet") >= 0) return "table_chart";
        if (c === "web" || kind === "async_http") return "language";
        return "hub";
    }

    function openWorkerFindings(wid, wtitle, wstatus, allowSteer) {
        root.workerSelected(wid, wtitle);
        if (root.store && root.store.workerModel && root.store.workerModel.selectedWorkerId !== undefined) {
            root.store.workerModel.selectedWorkerId = wid;
        }
        if (allowSteer !== false && root.store && typeof root.store.steerWorker === "function") {
            root.store.steerWorker(wid, wtitle);
        }
        if (root.store && typeof root.store.openStage === "function") {
            root.store.openStage("worker_findings", wtitle, (wstatus.length > 0 ? wstatus + " · " : "") + "Live findings", {
                workerId: wid,
                workerTitle: wtitle
            });
        }
    }

    function handleSteer(wid, wtitle, wstatus) {
        root.workerSteerRequested(wid, wtitle);
        openWorkerFindings(wid, wtitle, wstatus, true);
    }

    function handleStop(wid) {
        root.workerStopRequested(wid);
        if (root.store && typeof root.store.stopWorker === "function") {
            root.store.stopWorker(wid);
        }
    }

    Component.onCompleted: syncFallback()
    onBlockDataChanged: syncFallback()

    ColumnLayout {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 18

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 12
                Layout.rightMargin: 12
                spacing: 12

                S.TText {
                    Layout.fillWidth: true
                    text: String(d.title ?? root.title)
                    role: "section"
                    size: 16
                    wght: 600
                    ink: "main"
                    elide: Text.ElideRight
                }

                S.TText {
                    visible: root.liveCountSummary.length > 0
                    text: root.liveCountSummary
                    role: "meta"
                    size: 13
                    wght: 450
                    ink: "meta"
                    tabular: true
                }
            }

            ListView {
                id: workersList
                Layout.fillWidth: true
                Layout.preferredHeight: contentHeight
                implicitHeight: contentHeight
                interactive: false
                reuseItems: true
                cacheBuffer: 320
                boundsBehavior: Flickable.StopAtBounds
                spacing: 2
                model: root.resolvedModel

                delegate: Item {
                    id: wDel

                    readonly property string wid: String(model.workerId ?? model.worker_id ?? model.id ?? "")
                    readonly property string wTitle: String(model.title ?? model.name ?? "")
                    readonly property string wIcon: String(model.icon ?? root.iconForWorker(model.connectorId, wTitle, model.kind))
                    readonly property string wStep: String(model.stepText ?? model.step_text ?? model.step ?? "")
                    readonly property string wState: String(model.state ?? "running")
                    readonly property string wStatus: {
                        if (wState === "done") return "Done";
                        if (wState === "stopped") return "Stopped";
                        if (wState === "failed") return "Needs attention";
                        var doneN = Number(model.progressDone ?? 0);
                        var totalN = Number(model.progressTotal ?? 0);
                        if (totalN > 0) return "Step " + doneN + " / " + totalN;
                        var explicit = String(model.progressLabel ?? model.statusText ?? model.status ?? "");
                        if (explicit.length > 0) return explicit;
                        return "Working";
                    }
                    readonly property bool isSelected: root.selectedId.length > 0 && root.selectedId === wid
                    readonly property bool isStopped: wState === "stopped" || wState === "failed"
                    readonly property bool isDone: wState === "done"

                    width: ListView.view ? ListView.view.width : root.width
                    implicitHeight: workerRow.implicitHeight
                    height: implicitHeight

                    S.TEntityRow {
                        id: workerRow
                        anchors.left: parent.left
                        anchors.right: parent.right
                        entityId: wDel.wid
                        icon: wDel.wIcon
                        title: wDel.wTitle
                        beside: wDel.wStep
                        trailingText: wDel.wStatus
                        riskTone: wDel.isStopped
                        selected: wDel.isSelected
                        revealActionsOnHover: !wDel.isDone && !wDel.isStopped
                        compactColumns: root.compactColumns
                        onActivated: root.openWorkerFindings(wDel.wid, wDel.wTitle, wDel.wStatus, !wDel.isDone && !wDel.isStopped)

                        S.TButton {
                            visible: !wDel.isDone && !wDel.isStopped
                            variant: "elevated"
                            compact: true
                            text: "Steer"
                            onClicked: root.handleSteer(wDel.wid, wDel.wTitle, wDel.wStatus)
                        }

                        S.TButton {
                            visible: !wDel.isDone && !wDel.isStopped
                            variant: "elevated"
                            compact: true
                            text: "Stop"
                            onClicked: root.handleStop(wDel.wid)
                        }
                    }
                }
            }
        }

        A2UIFacts {
            visible: root.summaryFacts.length > 0
            Layout.fillWidth: true
            title: String(d.summaryTitle ?? "Summary")
            meta: root.summaryMeta
            facts: root.summaryFacts
        }
    }
}
