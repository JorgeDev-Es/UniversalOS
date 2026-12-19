import QtQuick
import QtQuick.Layouts
import qs.modules.stratum as S

// Quiet multi-step progress track (up to 8 steps, kit-v0 A2UI primitive: StepTrack).
// Uses matte alabaster/attention/risk bars directly on Plane 0 with zero card boxes.
// Supports both Rust compiler schema (steps[].status: done|active|waiting|halted|pending + detail)
// and QML-native schema (steps[].state / current / currentIndex).
Item {
    id: root

    property string nodeId: ""
    property string title: ""
    property string meta: ""
    property var steps: []
    property int currentIndex: -1
    property var a2uiModel: null

    readonly property var stepItems: {
        var raw = root.steps;
        if (typeof raw === "string" && raw.length > 0) {
            try { raw = JSON.parse(raw); } catch (e) { raw = []; }
        }
        var out = [];
        if (raw && typeof raw.count === "number" && typeof raw.get === "function") {
            var n = Math.min(8, raw.count);
            for (var i = 0; i < n; i++) out.push(raw.get(i));
        } else if (Array.isArray(raw)) {
            var m = Math.min(8, raw.length);
            for (var j = 0; j < m; j++) out.push(raw[j]);
        }
        return out;
    }

    readonly property int gridColumns: {
        var c = Array.isArray(root.stepItems) ? root.stepItems.length : 0;
        if (c <= 1) return 1;
        if (c <= 4) return c;
        return root.width >= (c * 108) ? c : Math.ceil(c / 2);
    }

    implicitWidth: parent ? parent.width : 560
    implicitHeight: col.implicitHeight

    ColumnLayout {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 10

        RowLayout {
            visible: root.title.length > 0 || root.meta.length > 0
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            spacing: 12

            S.TText {
                visible: root.title.length > 0
                Layout.fillWidth: true
                text: root.title
                role: "section"
                size: 16
                wght: 600
                ink: "main"
                elide: Text.ElideRight
            }

            S.TText {
                visible: root.meta.length > 0
                text: root.meta
                role: "meta"
                size: 13
                wght: 450
                ink: "meta"
                tabular: true
            }
        }

        GridLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            columns: root.gridColumns
            columnSpacing: 12
            rowSpacing: 12

            Repeater {
                model: root.stepItems

                ColumnLayout {
                    id: stepCol
                    required property var modelData
                    required property int index

                    readonly property bool isObj: modelData !== null && typeof modelData === "object"
                    readonly property string label: isObj ? String(modelData.label ?? modelData.title ?? "") : String(modelData ?? "")
                    readonly property string detailText: isObj ? String(modelData.detail ?? "") : ""
                    readonly property string rawState: isObj
                        ? String(modelData.status ?? modelData.state ?? "").trim().toLowerCase()
                        : ""
                    readonly property string stepState: {
                        if (rawState.length > 0) return rawState;
                        if (root.currentIndex >= 0) {
                            if (index < root.currentIndex) return "done";
                            if (index === root.currentIndex) return "active";
                        }
                        return "pending";
                    }
                    readonly property bool isDone: stepState === "done" || stepState === "complete" || stepState === "completed"
                    readonly property bool isTurn: stepState === "waiting" || stepState === "waiting_user" || stepState === "your_turn" || stepState === "attention"
                    readonly property bool isHalted: stepState === "halted" || stepState === "failed" || stepState === "stopped"
                    readonly property bool isActive: (isObj && Boolean(modelData.current))
                        || stepState === "active"
                        || stepState === "running"
                        || stepState === "in_progress"
                        || (root.currentIndex >= 0 && index === root.currentIndex)
                    readonly property bool isCurrent: isActive || isTurn || isHalted

                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.minimumWidth: 0
                    Layout.alignment: Qt.AlignTop
                    spacing: 6

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 3
                        radius: 2
                        color: stepCol.isHalted
                            ? S.DS.risk
                            : stepCol.isTurn
                                ? S.DS.attention
                                : (stepCol.isDone || stepCol.isActive)
                                    ? S.DS.inkMain
                                    : Qt.alpha(S.DS.inkMain, 0.18)
                        Behavior on color { ColorAnimation { duration: S.DS.dur(140) } }
                    }

                    S.TText {
                        Layout.fillWidth: true
                        text: stepCol.label
                        role: "meta"
                        size: 13
                        wght: stepCol.isCurrent ? 560 : (stepCol.isDone ? 480 : 440)
                        ink: stepCol.isHalted
                            ? "risk"
                            : stepCol.isTurn
                                ? "attention"
                                : stepCol.isActive
                                    ? "main"
                                    : stepCol.isDone
                                        ? "sec"
                                        : "meta"
                        elide: Text.ElideRight
                    }

                    S.TText {
                        visible: stepCol.detailText.length > 0
                        Layout.fillWidth: true
                        text: stepCol.detailText
                        role: "meta"
                        size: 13
                        wght: 430
                        ink: stepCol.isHalted ? "risk" : (stepCol.isTurn ? "attention" : "meta")
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }
}
