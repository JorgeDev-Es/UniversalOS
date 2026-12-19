import QtQuick
import QtQuick.Layouts
import qs.modules.stratum as S

// Routine steps & fail-closed drift halt block (zero thick risk pills, calm Plane 0 steps).
Item {
    id: root

    property var store: null
    property var blockData: ({})
    property bool compactColumns: false

    property string title: ""
    property string scheduleLabel: ""
    property string driftReason: ""
    property int driftStepIndex: -1
    property var steps: null

    signal repairStepRequested(int stepIndex)
    signal runSafeStepsRequested()
    signal pauseRoutineRequested()
    signal resumeRoutineRequested()
    signal deleteRoutineRequested()

    property bool _hasLocalPaused: false
    property bool _localPaused: false

    function parseVal(raw, fallback) {
        if (typeof raw === "string" && raw.length > 0) {
            try { return JSON.parse(raw); } catch (e) { return fallback; }
        }
        return (raw !== null && raw !== undefined) ? raw : fallback;
    }

    readonly property var d: (root.blockData && typeof root.blockData === "object") ? root.blockData : ({})
    readonly property string resolvedRoutineId: String(d.routine_id ?? d.routineId ?? d.id ?? (root.store ? root.store.activeTaskId : ""))
    readonly property bool isRecordingRoutine: Boolean(d.recording === true || String(d.state ?? "") === "recording")
    readonly property bool isPaused: root._hasLocalPaused
        ? root._localPaused
        : Boolean(d.paused === true || String(d.state ?? "") === "paused")
    readonly property string resolvedTitle: root.title.length > 0 ? root.title : String(d.title ?? "Routine steps")
    readonly property string resolvedSchedule: root.scheduleLabel.length > 0 ? root.scheduleLabel : String(d.scheduleLabel ?? d.schedule_label ?? "")
    readonly property string resolvedDriftReason: root.driftReason.length > 0 ? root.driftReason : String(d.driftReason ?? d.drift_reason ?? "")
    readonly property int resolvedDriftIndex: root.driftStepIndex >= 0 ? root.driftStepIndex : Number(d.driftStepIndex ?? d.drift_step_index ?? -1)

    implicitWidth: parent ? parent.width : 640
    implicitHeight: col.implicitHeight

    ListModel { id: stepModel }

    function syncSteps() {
        var data = (root.blockData && typeof root.blockData === "object") ? root.blockData : ({});
        var raw = root.parseVal(root.steps !== null ? root.steps : (data.steps ?? []), []);
        var src = Array.isArray(raw) ? raw : [];
        for (var i = 0; i < src.length; i++) {
            var s = src[i] || {};
            var drifted = (root.resolvedDriftIndex > 0 && (i + 1) === root.resolvedDriftIndex) || Boolean(s.drifted ?? s.changed ?? false);
            var entry = {
                stepId: String(s.id ?? ("step_" + i)),
                stepNum: String(i + 1),
                stepTitle: String(s.title ?? s.label ?? ""),
                stepDetail: String(s.detail ?? s.beside ?? ""),
                stepBadge: String(s.badge ?? s.mode ?? (drifted ? "Changed" : "Automatic")),
                isDrifted: drifted
            };
            if (i < stepModel.count) {
                var cur = stepModel.get(i);
                for (var k in entry) {
                    if (cur[k] !== entry[k]) stepModel.setProperty(i, k, entry[k]);
                }
            } else {
                stepModel.append(entry);
            }
        }
        while (stepModel.count > src.length) stepModel.remove(stepModel.count - 1, 1);
    }

    Connections {
        target: root.store
        ignoreUnknownSignals: true

        function onRoutineToggleFailed(routineId) {
            const rid = String(routineId ?? "").trim();
            if (rid.length === 0 || rid === root.resolvedRoutineId)
                root._hasLocalPaused = false;
        }
    }

    Component.onCompleted: syncSteps()
    onBlockDataChanged: {
        root._hasLocalPaused = false;
        syncSteps();
    }
    onStepsChanged: syncSteps()
    onDriftStepIndexChanged: syncSteps()

    ColumnLayout {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 14

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 12
                Layout.rightMargin: 12
                spacing: 12

                S.TText {
                    Layout.fillWidth: true
                    text: root.resolvedTitle
                    role: "section"
                    size: 16
                    wght: 600
                    ink: "main"
                    elide: Text.ElideRight
                }

                S.TText {
                    visible: root.resolvedSchedule.length > 0
                    text: root.resolvedSchedule
                    role: "meta"
                    size: 13
                    wght: 450
                    ink: "meta"
                }
            }

            RowLayout {
                visible: root.resolvedDriftReason.length > 0
                Layout.fillWidth: true
                Layout.leftMargin: 12
                Layout.rightMargin: 12
                spacing: 8

                S.TGlyph {
                    Layout.alignment: Qt.AlignTop
                    Layout.topMargin: 2
                    text: "warning"
                    size: 16
                    ink: "risk"
                }

                S.TText {
                    Layout.fillWidth: true
                    text: root.resolvedDriftReason
                    role: "row"
                    size: 14
                    wght: 450
                    ink: "risk"
                    wrapMode: Text.WordWrap
                    lineHeight: 1.5
                }
            }
        }

        ColumnLayout {
            visible: stepModel.count > 0
            Layout.fillWidth: true
            spacing: 4

            S.TText {
                Layout.fillWidth: true
                Layout.leftMargin: 12
                Layout.rightMargin: 12
                text: "Steps"
                role: "section"
                size: 15
                wght: 600
                ink: "main"
            }

            ListView {
                Layout.fillWidth: true
                Layout.preferredHeight: contentHeight
                implicitHeight: contentHeight
                interactive: false
                reuseItems: true
                cacheBuffer: 320
                boundsBehavior: Flickable.StopAtBounds
                spacing: 2
                model: stepModel

                delegate: Item {
                    id: sDel
                    required property string stepId
                    required property string stepNum
                    required property string stepTitle
                    required property string stepDetail
                    required property string stepBadge
                    required property bool isDrifted

                    width: ListView.view ? ListView.view.width : root.width
                    implicitHeight: stepRow.implicitHeight
                    height: implicitHeight

                    S.TEntityRow {
                        id: stepRow
                        anchors.left: parent.left
                        anchors.right: parent.right
                        entityId: sDel.stepId
                        icon: sDel.isDrifted ? "warning" : "chevron_right"
                        title: sDel.stepNum + ". " + sDel.stepTitle
                        beside: sDel.stepDetail
                        trailingText: sDel.stepBadge
                        riskTone: sDel.isDrifted
                        compactColumns: root.compactColumns
                        onActivated: {
                            if (sDel.isDrifted) root.repairStepRequested(Number(sDel.stepNum) - 1);
                        }
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            spacing: 8

            S.TButton {
                variant: "primary"
                text: root.resolvedDriftReason.length > 0 ? "Show updated button" : "Run now"
                onClicked: root.repairStepRequested(Math.max(0, root.resolvedDriftIndex - 1))
            }

            S.TButton {
                visible: root.resolvedDriftIndex > 1
                variant: "elevated"
                text: root.resolvedDriftIndex === 2 ? "Run step 1" : ("Run steps 1–" + (root.resolvedDriftIndex - 1))
                onClicked: root.runSafeStepsRequested()
            }

            S.TButton {
                variant: "word"
                text: root.isRecordingRoutine
                    ? "Cancel recording"
                    : (root.isPaused ? "Resume routine" : "Pause routine")
                onClicked: {
                    const rid = root.resolvedRoutineId;
                    if (root.isRecordingRoutine) {
                        root.pauseRoutineRequested();
                        return;
                    }
                    if (root.isPaused) {
                        root._hasLocalPaused = true;
                        root._localPaused = false;
                        root.resumeRoutineRequested();
                        if (root.store && rid.length > 0 && typeof root.store.resumeRoutine === "function")
                            root.store.resumeRoutine(rid);
                    } else {
                        root._hasLocalPaused = true;
                        root._localPaused = true;
                        root.pauseRoutineRequested();
                        if (root.store && rid.length > 0 && typeof root.store.pauseRoutine === "function")
                            root.store.pauseRoutine(rid);
                    }
                }
            }

            S.THoldAction {
                visible: !root.isRecordingRoutine && root.resolvedRoutineId.length > 0
                compact: true
                text: "Delete"
                tooltip: "Hold to delete routine"
                onConfirmed: {
                    const rid = root.resolvedRoutineId;
                    root.deleteRoutineRequested();
                    if (root.store && rid.length > 0) {
                        if (typeof root.store.deleteRoutine === "function")
                            root.store.deleteRoutine(rid);
                        else if (typeof root.store.commandDispatched === "function")
                            root.store.commandDispatched("routine_delete", { routine_id: rid });
                    }
                }
            }

            Item { Layout.fillWidth: true }
        }
    }
}
