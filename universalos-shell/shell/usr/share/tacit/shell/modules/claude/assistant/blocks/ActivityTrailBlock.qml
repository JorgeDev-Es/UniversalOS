import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import qs.modules.stratum as S

// Calm, collapsible plain-English tool activity trail directly on Plane 0.
// Groups consecutive assistant steps (Read, Browser, Bash, Edit, Mail, etc.) into one
// quiet line instead of flooding the stream with user-styled bubbles.
Item {
    id: root

    property var store: null
    property var blockData: ({})
    property bool compactColumns: false
    property bool expanded: false

    readonly property var d: (root.blockData && typeof root.blockData === "object") ? root.blockData : ({})
    readonly property var steps: Array.isArray(d.steps) ? d.steps : []
    readonly property bool isRunning: String(d.status ?? "") === "running" || steps.some(s => s && (s.done === false || String(s.status ?? "") === "running"))
    readonly property bool hasError: steps.some(s => s && s.error === true)
    property double _startedMs: 0
    property int _elapsedSec: 0

    onIsRunningChanged: {
        if (root.isRunning) {
            if (root._startedMs <= 0)
                root._startedMs = Date.now();
            root._elapsedSec = Math.max(0, Math.floor((Date.now() - root._startedMs) / 1000));
        } else {
            root._startedMs = 0;
            root._elapsedSec = 0;
        }
    }

    Component.onCompleted: {
        if (root.isRunning)
            root._startedMs = Date.now();
    }

    Timer {
        interval: 1000
        repeat: true
        running: root.isRunning && root.visible && (root.Window.window?.visible ?? true)
        onTriggered: {
            if (root._startedMs <= 0)
                root._startedMs = Date.now();
            root._elapsedSec = Math.max(0, Math.floor((Date.now() - root._startedMs) / 1000));
        }
    }

    readonly property string elapsedLabel: {
        if (!root.isRunning || root._elapsedSec < 2)
            return "";
        if (root._elapsedSec < 60)
            return root._elapsedSec + "s";
        const m = Math.floor(root._elapsedSec / 60);
        const s = root._elapsedSec % 60;
        return m + "m " + (s < 10 ? "0" : "") + s + "s";
    }

    readonly property string summaryText: {
        if (steps.length === 0)
            return String(d.title ?? "Worked on steps");
        if (root.isRunning) {
            let activeStep = null;
            for (let i = steps.length - 1; i >= 0; i--) {
                if (steps[i] && (steps[i].done === false || String(steps[i].status ?? "") === "running")) {
                    activeStep = steps[i];
                    break;
                }
            }
            if (!activeStep)
                activeStep = steps[steps.length - 1] || {};
            const av = String(activeStep.verb ?? "Working").trim();
            const al = String(activeStep.label ?? "").trim();
            const head = al.length > 0 ? (av + " " + al) : av;
            return steps.length > 1 ? (head + " · " + steps.length + " steps") : head;
        }
        if (steps.length === 1) {
            const s = steps[0] || {};
            const v = String(s.verb ?? "Step").trim();
            const l = String(s.label ?? "").trim();
            return l.length > 0 ? (v + " " + l) : v;
        }
        // Group consecutive/similar verbs into a concise human summary with concrete targets
        const counts = ({});
        const order = [];
        for (let i = 0; i < steps.length; i++) {
            const s = steps[i] || {};
            const k = String(s.kind ?? "other");
            if (!counts[k]) {
                counts[k] = { count: 0, last: s };
                order.push(k);
            }
            counts[k].count++;
            counts[k].last = s;
        }
        const parts = [];
        for (let i = 0; i < order.length && parts.length < 3; i++) {
            const k = order[i];
            const info = counts[k];
            const n = info.count;
            const lv = String(info.last.verb ?? "").trim();
            const ll = String(info.last.label ?? "").trim();
            if (k === "read") parts.push(n === 1 ? ("Checked " + (ll || "file")) : ("Checked " + n + " files"));
            else if (k === "edit") parts.push(n === 1 ? ((lv || "Edited") + " " + (ll || "file")) : ("Edited " + n + " files"));
            else if (k === "run") parts.push(n === 1 ? ((lv || "Ran") + (ll ? (" " + ll) : " action")) : ("Ran " + n + " actions"));
            else if (k === "search") parts.push(n === 1 ? ((lv || "Searched") + (ll ? (" " + ll) : "")) : ("Searched " + n + " times"));
            else if (k === "web") parts.push(n === 1 ? ((lv || "Browsed") + (ll ? (" " + ll) : "")) : (n + " browser steps"));
            else if (k === "mail") parts.push(n === 1 ? ("Checked mail" + (ll && ll !== "inbox" ? (" " + ll) : "")) : ("Checked mail (" + n + ")"));
            else if (k === "view") parts.push(ll ? ("Updated " + ll) : "Updated view");
            else parts.push(n === 1 ? ((lv || "Step") + (ll ? (" " + ll) : "")) : (n + " steps"));
        }
        return parts.join(" · ");
    }
    readonly property bool summaryIncludesStepCount: root.steps.length > 1
        && new RegExp("(^|[^0-9A-Za-z_])" + root.steps.length + "([^0-9A-Za-z_]|$)").test(root.summaryText)

    implicitWidth: parent ? parent.width : 640
    implicitHeight: col.implicitHeight + 4

    Column {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        spacing: 4

        Item {
            id: headerRow
            width: parent.width
            height: Math.max(26, headerLayout.implicitHeight + 6)
            activeFocusOnTab: (visible && root.steps.length > 0) || activeFocus
            Accessible.role: Accessible.Button
            Accessible.name: root.summaryText
            Keys.onReturnPressed: event => {
                if (root.steps.length > 0) {
                    root.expanded = !root.expanded;
                    event.accepted = true;
                }
            }
            Keys.onEnterPressed: event => {
                if (root.steps.length > 0) {
                    root.expanded = !root.expanded;
                    event.accepted = true;
                }
            }
            Keys.onPressed: event => {
                if (event.key === Qt.Key_Space && !event.isAutoRepeat && root.steps.length > 0) {
                    root.expanded = !root.expanded;
                    event.accepted = true;
                }
            }

            scale: (headerMa.pressed && root.steps.length > 0) ? 0.97 : 1.0
            Behavior on scale {
                NumberAnimation {
                    duration: headerMa.pressed ? 0 : S.DS.dur(S.DS.msPress)
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: S.DS.easeArrive
                }
            }

            Rectangle {
                anchors.fill: parent
                radius: S.DS.rThumb
                color: (headerMa.pressed && root.steps.length > 0) ? S.DS.washActive : S.DS.washHover
                opacity: (headerMa.containsMouse || headerRow.activeFocus || headerMa.pressed) && root.steps.length > 0 ? 1.0 : 0.0
                visible: opacity > 0.005
                Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
            }

            S.TFocusRing {
                shown: headerRow.activeFocus
                corner: S.DS.rThumb
                outset: 0
            }

            RowLayout {
                id: headerLayout
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 4
                anchors.rightMargin: 4
                spacing: 8

                S.TGlyph {
                    visible: root.hasError
                    text: "error_outline"
                    size: 14
                    ink: "risk"
                    Layout.alignment: Qt.AlignVCenter
                }

                Rectangle {
                    visible: !root.hasError
                    width: 6
                    height: 6
                    radius: 3
                    Layout.alignment: Qt.AlignVCenter
                    color: root.isRunning ? S.DS.accent : S.DS.inkFaint

                    SequentialAnimation on opacity {
                        running: root.isRunning && root.visible && (root.Window.window?.visible ?? true) && !S.DS.reduceMotion
                        loops: Animation.Infinite
                        NumberAnimation { from: 1.0; to: 0.35; duration: 750; easing.type: Easing.InOutSine }
                        NumberAnimation { from: 0.35; to: 1.0; duration: 750; easing.type: Easing.InOutSine }
                    }
                }

                S.TText {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: root.summaryText + (root.isRunning ? "…" : "")
                    textFormat: Text.PlainText
                    role: "meta"
                    size: 13
                    wght: 480
                    ink: root.isRunning ? "sec" : "meta"
                    elide: Text.ElideRight
                }

                S.TText {
                    visible: root.elapsedLabel.length > 0
                    text: root.elapsedLabel
                    textFormat: Text.PlainText
                    role: "meta"
                    size: 13
                    tabular: true
                    wght: 480
                    ink: "faint"
                }

                S.TText {
                    visible: root.steps.length > 1 && !root.summaryIncludesStepCount
                    text: String(root.steps.length)
                    textFormat: Text.PlainText
                    role: "meta"
                    size: 13
                    tabular: true
                    wght: 500
                    ink: "faint"
                }

                S.TGlyph {
                    visible: root.steps.length > 0
                    text: root.expanded ? "expand_less" : "expand_more"
                    size: 15
                    ink: "faint"
                }
            }

            MouseArea {
                id: headerMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: root.steps.length > 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
                onPressed: S.DS.markPointer()
                onClicked: {
                    if (root.steps.length > 0)
                        root.expanded = !root.expanded;
                }
            }
        }

        Column {
            id: detailsCol
            visible: root.expanded && root.steps.length > 0
            width: parent.width
            leftPadding: 18
            topPadding: 2
            bottomPadding: 4
            spacing: 4

            Repeater {
                model: root.steps
                delegate: RowLayout {
                    required property var modelData
                    width: detailsCol.width - 18
                    spacing: 8

                    S.TGlyph {
                        text: (modelData && modelData.error === true)
                            ? "error_outline"
                            : ((modelData && modelData.done === false) ? "pending" : "check")
                        size: 13
                        ink: (modelData && modelData.error === true)
                            ? "risk"
                            : ((modelData && modelData.done === false) ? "accent" : "faint")
                    }

                    S.TText {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: {
                            if (!modelData) return "";
                            const v = String(modelData.verb ?? "").trim();
                            const l = String(modelData.label ?? "").trim();
                            return l.length > 0 ? (v + " · " + l) : v;
                        }
                        textFormat: Text.PlainText
                        role: "meta"
                        size: 13
                        wght: 440
                        ink: (modelData && modelData.error === true) ? "risk" : "meta"
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }
}
