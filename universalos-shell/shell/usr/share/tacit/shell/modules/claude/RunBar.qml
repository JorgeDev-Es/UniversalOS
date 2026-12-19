import QtQuick
import qs.modules.common
import qs.modules.common.functions
import qs.modules.stratum as S

/**
 * How far a set of workflow agents is, as one thin bar: a segment per agent while they fit
 * (up to 40, with optional inter-phase gaps via `groups`), one bar split by state beyond that.
 * Accomplished ink for done, partial Ceramic Alabaster accent fill for running, Stratum risk for
 * failed, faint for stopped, and quiet track for waiting.
 */
Item {
    id: bar
    property var states: []           // "done" | "running" | "failed" | "waiting" | "stopped"
    property var groups: []           // optional phase sizes e.g. [2, 3, 3, 2] for clear inter-phase gaps
    implicitHeight: 4
    height: 4

    readonly property var breakAfter: {
        const set = ({});
        let acc = 0;
        for (let i = 0; i < bar.groups.length - 1; i++) {
            acc += bar.groups[i];
            set[acc - 1] = true;
        }
        return set;
    }
    readonly property int groupGaps: Math.max(0, bar.groups.length - 1)

    function tone(s) {
        return s === "done" ? ColorUtils.transparentize(S.DS.inkMain, 0.30)
             : s === "running" ? S.DS.washActive
             : s === "failed" ? S.DS.risk
             : s === "stopped" ? ColorUtils.transparentize(S.DS.inkFaint, 0.55)
             : S.DS.washActive;
    }

    readonly property var counts: {
        const c = { done: 0, running: 0, failed: 0, stopped: 0, waiting: 0 };
        for (const s of bar.states) c[c[s] !== undefined ? s : "waiting"]++;
        return c;
    }

    Row {
        visible: bar.states.length <= 40
        anchors.fill: parent
        spacing: 2
        Repeater {
            model: bar.states.length <= 40 ? bar.states : []
            Row {
                id: segWrap
                required property string modelData
                required property int index
                readonly property bool phaseEnd: !!bar.breakAfter[segWrap.index]
                readonly property real segW: Math.max(2, (bar.width - 2 * (bar.states.length - 1) - 10 * bar.groupGaps) / Math.max(1, bar.states.length))
                spacing: 0
                Rectangle {
                    id: segBar
                    width: segWrap.segW
                    height: 4
                    radius: 2
                    clip: true
                    color: bar.tone(segWrap.modelData)
                    Rectangle {
                        visible: segWrap.modelData === "running"
                        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                        width: Math.max(4, parent.width * 0.55)
                        radius: parent.radius
                        color: S.DS.accent
                        SequentialAnimation on opacity {
                            running: modelData === "running" && bar.visible && (bar.Window.window?.visible ?? true) && Appearance.agentsMoving
                            loops: Animation.Infinite
                            alwaysRunToEnd: true
                            NumberAnimation { to: 0.45; duration: 1300; easing.type: Easing.InOutSine }
                            NumberAnimation { to: 1.0; duration: 1300; easing.type: Easing.InOutSine }
                        }
                    }
                }
                Item { visible: segWrap.phaseEnd; width: 10; height: 4 }
            }
        }
    }

    Row {
        visible: bar.states.length > 40
        anchors.fill: parent
        Repeater {
            model: bar.states.length > 40 ? ["done", "running", "failed", "stopped", "waiting"].filter(k => bar.counts[k] > 0) : []
            Rectangle {
                required property string modelData
                width: bar.width * bar.counts[modelData] / Math.max(1, bar.states.length)
                height: 4
                color: modelData === "running" ? S.DS.accent : bar.tone(modelData)
            }
        }
    }
}
