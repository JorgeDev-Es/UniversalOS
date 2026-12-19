import QtQuick
import qs.modules.common
import qs.modules.common.functions
import qs.modules.stratum as S

/**
 * A workflow's phases as lanes, one line each: phase name, slim bar with a segment per agent
 * (a hair each past 40, one bar by state past 170), and done count (full breakdown on hover).
 */
Column {
    id: lanes
    property var phases: []           // [{ name, members: [member] }]
    property real now: Date.now()
    signal openAgent(string id)
    spacing: 8

    function tone(s) {
        return s === "done" ? ColorUtils.transparentize(S.DS.inkMain, 0.30)
             : s === "running" ? S.DS.washSubtle
             : s === "failed" ? S.DS.risk
             : s === "stopped" ? Qt.alpha(S.DS.inkFaint, 0.36)
             : S.DS.washWell;
    }

    function counts(ms) {
        const c = { done: 0, running: 0, failed: 0, stopped: 0, waiting: 0 };
        for (const m of ms) c[c[m.state] !== undefined ? m.state : "waiting"]++;
        return [`${c.done} of ${ms.length} done`, c.running ? `${c.running} running` : "", c.failed ? `${c.failed} failed` : "", c.stopped ? `${c.stopped} stopped` : "", c.waiting ? `${c.waiting} waiting` : ""].filter(x => x).join(" · ");
    }

    Repeater {
        model: lanes.phases
        Item {
            id: lane
            required property var modelData
            readonly property var ms: lane.modelData.members
            width: lanes.width
            height: 22

            S.TText {
                width: 80
                anchors.verticalCenter: parent.verticalCenter
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: lane.modelData.name
                role: "row"
                size: 13
                wght: 500
                ink: "sec"
            }

            S.TText {
                id: laneCount
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                text: `${lane.ms.filter(m => m.state === "done").length} of ${lane.ms.length}`
                role: "meta"
                size: 13
                tabular: true
                ink: "meta"
                S.TTooltip { text: lanes.counts(lane.ms); hovered: countArea.containsMouse }
                MouseArea { id: countArea; anchors.fill: parent; hoverEnabled: true }
            }

            Column {
                id: laneCol
                x: 90
                width: parent.width - 90 - laneCount.width - 14
                anchors.verticalCenter: parent.verticalCenter

                Row {
                    width: parent.width
                    height: 6
                    spacing: lane.ms.length > 40 ? 0 : 3

                    Repeater {
                        model: lane.ms.length <= 170 ? lane.ms : []
                        Rectangle {
                            id: seg
                            required property var modelData
                            width: (parent.width - parent.spacing * (lane.ms.length - 1)) / Math.max(1, lane.ms.length)
                            height: 6
                            radius: lane.ms.length > 40 ? 0 : 3
                            clip: true
                            color: lanes.tone(seg.modelData.state)

                            // Structural partial accent fill distinguishes running from solid done
                            Rectangle {
                                visible: seg.modelData.state === "running"
                                anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                                width: Math.max(6, parent.width * 0.52)
                                radius: parent.radius
                                color: S.DS.accent
                                SequentialAnimation on opacity {
                                    running: seg.modelData.state === "running" && seg.visible && (seg.Window.window?.visible ?? true) && Appearance.agentsMoving && !S.DS.reduceMotion
                                    loops: Animation.Infinite
                                    alwaysRunToEnd: true
                                    NumberAnimation { to: 0.45; duration: 1300; easing.type: Easing.InOutSine }
                                    NumberAnimation { to: 1.0; duration: 1300; easing.type: Easing.InOutSine }
                                }
                            }

                            MouseArea {
                                id: segArea
                                anchors { fill: parent; topMargin: -6; bottomMargin: -6 }
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: lanes.openAgent(seg.modelData.agent)
                            }
                            S.TTooltip { text: seg.modelData.label || "Agent"; hovered: segArea.containsMouse }
                        }
                    }

                    // past 170, one bar by state
                    Repeater {
                        model: lane.ms.length > 170 ? ["done", "running", "failed", "stopped", "waiting"] : []
                        Rectangle {
                            required property string modelData
                            readonly property int n: lane.ms.filter(m => m.state === modelData || (modelData === "waiting" && !["done", "running", "failed", "stopped"].includes(m.state))).length
                            width: parent.width * n / lane.ms.length
                            height: 6
                            color: modelData === "running" ? S.DS.accent : lanes.tone(modelData)
                        }
                    }
                }
            }
        }
    }
}
