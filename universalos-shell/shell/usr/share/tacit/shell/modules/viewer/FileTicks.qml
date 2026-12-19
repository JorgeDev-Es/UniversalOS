import QtQuick
import qs.modules.common
import qs.modules.stratum as S

// Borderless Arena Roll pager: clickable < and > chevrons framing crisp vertical hairline ticks
// (matches council_r7/12_viewer_roll_dune.png — zero capsule box, zero duplicate counter).
Item {
    id: root
    required property var v
    readonly property int n: v.entries.length
    readonly property bool few: n <= 24
    readonly property int lo: few ? 0 : Math.max(0, Math.min(n - 25, Math.round(v.pos) - 12))
    readonly property int hi: few ? n : Math.min(n, lo + 25)
    height: 28
    width: scrubRow.implicitWidth

    Row {
        id: scrubRow
        anchors.centerIn: parent
        spacing: 14

        S.TButton {
            visible: root.n > 1
            anchors.verticalCenter: parent.verticalCenter
            icon: "chevron_left"
            variant: "word"
            compact: true
            enabled: root.v.cur > 0
            tooltip: "Previous (←)"
            onClicked: root.v.step(-1)
        }

        Item {
            id: track
            width: tickRow.implicitWidth
            height: 22
            anchors.verticalCenter: parent.verticalCenter

            Row {
                id: tickRow
                anchors.centerIn: parent
                spacing: root.few ? 14 : 7
                Repeater {
                    model: root.hi - root.lo
                    Item {
                        required property int index
                        readonly property int i: root.lo + index
                        readonly property real w: Math.max(0, 1 - Math.abs(i - root.v.pos))
                        width: 4
                        height: 20
                        Rectangle {
                            width: parent.w > 0.5 ? 2 : 1.5
                            height: Math.round(8 + 9 * parent.w)
                            anchors.centerIn: parent
                            radius: width / 2
                            color: parent.w > 0.5 ? S.DS.accent : Qt.rgba(1, 1, 1, 0.26 + 0.34 * parent.w)
                        }
                    }
                }
            }

            MouseArea {
                anchors.fill: parent
                anchors.margins: -6
                cursorShape: Qt.PointingHandCursor
                function scrubTo(mx) {
                    const count = Math.max(1, root.hi - root.lo);
                    const frac = Math.max(0, Math.min(0.9999, mx / Math.max(1, track.width)));
                    root.v.goTo(root.lo + Math.floor(frac * count));
                }
                onPressed: mouse => scrubTo(mouse.x)
                onPositionChanged: mouse => { if (pressed) scrubTo(mouse.x); }
            }
        }

        S.TButton {
            visible: root.n > 1
            anchors.verticalCenter: parent.verticalCenter
            icon: "chevron_right"
            variant: "word"
            compact: true
            enabled: root.v.cur < root.n - 1
            tooltip: "Next (→)"
            onClicked: root.v.step(1)
        }
    }
}
