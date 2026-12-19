import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.modules.stratum as S

// Read-only chronological live findings stage payload for a single parallel worker.
// Single-composer invariant: ZERO TextInput or TextArea inside this panel — steering scopes the main composer.
Item {
    id: root

    property var store: null
    property string workerId: ""
    property string workerTitle: ""
    property string workerState: "running"
    property string workerStatus: ""
    property var findings: null

    signal steerInComposerRequested(string workerId, string workerTitle)
    signal stopWorkerRequested(string workerId)
    signal closeRequested()

    readonly property var workerObj: {
        var _rev = (root.store && root.store.workerModel) ? root.store.workerModel.rev : 0;
        if (root.store && root.store.workerModel && typeof root.store.workerModel.workerById === "function" && root.workerId.length > 0) {
            return root.store.workerModel.workerById(root.workerId);
        }
        return null;
    }

    readonly property string resolvedTitle: {
        if (workerObj && (workerObj.title || workerObj.name)) return String(workerObj.title ?? workerObj.name);
        return root.workerTitle;
    }
    readonly property string resolvedState: workerObj && workerObj.state ? String(workerObj.state) : root.workerState
    readonly property string resolvedStepText: workerObj && workerObj.stepText ? String(workerObj.stepText) : ""
    readonly property string resolvedStatus: {
        if (resolvedState === "done") return "Done";
        if (resolvedState === "stopped") return "Stopped";
        if (resolvedState === "failed") return "Needs attention";
        if (workerObj && Number(workerObj.progressTotal || 0) > 0) {
            return "Step " + Number(workerObj.progressDone || 0) + " / " + Number(workerObj.progressTotal || 0);
        }
        if (workerObj && (workerObj.progressLabel || workerObj.statusText || workerObj.status)) {
            return String(workerObj.progressLabel ?? workerObj.statusText ?? workerObj.status);
        }
        if (root.workerStatus.length > 0) return root.workerStatus;
        return "Running";
    }
    readonly property bool isDone: resolvedState === "done"
    readonly property bool isStopped: resolvedState === "stopped" || resolvedState === "failed"

    implicitWidth: parent ? parent.width : 360
    implicitHeight: parent ? parent.height : 520

    ListModel { id: feedModel }

    function formatTime(entry) {
        if (entry.timeText || entry.t) return String(entry.timeText ?? entry.t);
        var ms = Number(entry.ts_ms ?? entry.ts ?? 0);
        if (ms > 0) {
            var d = new Date(ms < 1e12 ? ms * 1000 : ms);
            return Qt.formatDateTime(d, "HH:mm");
        }
        return "";
    }

    function syncFeed() {
        var raw = null;
        if (root.findings !== null && root.findings !== undefined) {
            raw = root.findings;
        } else if (root.store && root.store.workerModel && typeof root.store.workerModel.feedFor === "function" && root.workerId.length > 0) {
            raw = root.store.workerModel.feedFor(root.workerId);
        }
        var src = [];
        if (raw && typeof raw.count === "number" && typeof raw.get === "function") {
            for (var r = 0; r < raw.count; r++) src.push(raw.get(r));
        } else if (Array.isArray(raw)) {
            src = raw;
        }
        for (var i = 0; i < src.length; i++) {
            var it = src[i] || {};
            var entry = {
                feedSeq: String(it.seq ?? i),
                timeLabel: formatTime(it),
                bodyText: String(it.text ?? it.body ?? it.b ?? "")
            };
            if (i < feedModel.count) {
                var cur = feedModel.get(i);
                if (cur.feedSeq !== entry.feedSeq) feedModel.setProperty(i, "feedSeq", entry.feedSeq);
                if (cur.timeLabel !== entry.timeLabel) feedModel.setProperty(i, "timeLabel", entry.timeLabel);
                if (cur.bodyText !== entry.bodyText) feedModel.setProperty(i, "bodyText", entry.bodyText);
            } else {
                feedModel.append(entry);
            }
        }
        while (feedModel.count > src.length) feedModel.remove(feedModel.count - 1, 1);
    }

    Connections {
        target: root.store ? root.store.workerModel : null
        ignoreUnknownSignals: true
        function onRevChanged() { root.syncFeed(); }
        function onWorkerFeedUpdated(wid) {
            if (!wid || wid === root.workerId) root.syncFeed();
        }
    }

    Component.onCompleted: syncFeed()
    onWorkerIdChanged: syncFeed()
    onFindingsChanged: syncFeed()
    onStoreChanged: syncFeed()

    ColumnLayout {
        anchors.fill: parent
        spacing: 14

        RowLayout {
            visible: root.resolvedStatus.length > 0 || root.resolvedStepText.length > 0
            Layout.fillWidth: true
            spacing: 8

            S.TText {
                visible: root.resolvedStepText.length > 0
                Layout.fillWidth: true
                text: root.resolvedStepText
                textFormat: Text.PlainText
                role: "meta"
                size: 13
                wght: 440
                ink: "sec"
                elide: Text.ElideRight
            }

            Item {
                visible: root.resolvedStepText.length === 0
                Layout.fillWidth: true
            }

            S.TText {
                visible: root.resolvedStatus.length > 0
                text: root.resolvedStatus
                textFormat: Text.PlainText
                role: "meta"
                size: 13
                wght: 520
                ink: root.isStopped ? "risk" : (root.isDone ? "success" : "accent")
                tabular: true
            }
        }

        ListView {
            id: findingsList
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            reuseItems: true
            cacheBuffer: 320
            boundsBehavior: Flickable.StopAtBounds
            spacing: 12
            model: feedModel
            ScrollBar.vertical: StyledScrollBar {}

            delegate: Item {
                id: fItem
                required property string feedSeq
                required property string timeLabel
                required property string bodyText

                width: ListView.view ? ListView.view.width : root.width
                implicitHeight: Math.max(24, bodyLbl.implicitHeight + 2)
                height: implicitHeight

                RowLayout {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    spacing: 10

                    S.TText {
                        visible: fItem.timeLabel.length > 0
                        Layout.preferredWidth: 42
                        Layout.alignment: Qt.AlignTop
                        Layout.topMargin: 1
                        text: fItem.timeLabel
                        role: "meta"
                        size: 13
                        wght: 440
                        ink: "meta"
                        tabular: true
                    }

                    S.TText {
                        id: bodyLbl
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignTop
                        text: fItem.bodyText
                        role: "row"
                        size: 14
                        wght: 440
                        ink: "sec"
                        wrapMode: Text.WordWrap
                        lineHeight: 1.5
                    }
                }
            }

            S.TEmptyState {
                visible: feedModel.count === 0
                anchors.centerIn: parent
                icon: "hub"
                title: "No findings yet"
                message: "Updates from this worker appear here as each step finishes."
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            S.TButton {
                visible: !root.isDone && !root.isStopped
                variant: "elevated"
                text: "Steer in composer"
                onClicked: {
                    root.steerInComposerRequested(root.workerId, root.resolvedTitle);
                    if (root.store && typeof root.store.steerWorker === "function") {
                        root.store.steerWorker(root.workerId, root.resolvedTitle);
                    }
                }
            }

            S.TButton {
                visible: !root.isDone && !root.isStopped
                variant: "risk"
                text: "Stop worker"
                onClicked: {
                    root.stopWorkerRequested(root.workerId);
                    if (root.store && typeof root.store.stopWorker === "function") {
                        root.store.stopWorker(root.workerId);
                    }
                }
            }

            S.TButton {
                visible: root.isDone || root.isStopped
                variant: "elevated"
                text: "Done"
                onClicked: {
                    const canBack = Boolean(root.store && (root.store.canGoBack === true || (root.store.stageStack && root.store.stageStack.canGoBack === true)));
                    if (canBack && typeof root.store.popStage === "function")
                        root.store.popStage();
                    else if (root.store && typeof root.store.closeStage === "function")
                        root.store.closeStage();
                    root.closeRequested();
                }
            }

            S.TText {
                visible: root.isStopped
                text: root.resolvedState === "failed" ? "Stopped — needs attention" : "Stopped"
                textFormat: Text.PlainText
                role: "meta"
                size: 13
                wght: 480
                ink: "meta"
            }

            Item { Layout.fillWidth: true }
        }
    }
}
