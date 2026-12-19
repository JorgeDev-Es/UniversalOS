import QtQuick
import qs.modules.stratum as S

/**
 * Floating Stratum popover menu above the message box (agent, model & effort, mode, folder,
 * attach, `/` and `@`). `Line` is its row, shared with AgentChooser and ModelChooser, supporting
 * an optional leading monochrome glyph (`glyph`), trailing check, detail, step word, and note.
 */
Item {
    id: slab
    property bool open: false
    property bool instant: false
    property int originEdge: Item.BottomLeft
    property color ground: S.DS.bgElevated
    readonly property int pad: 4
    property real shown: slab.open ? 1 : 0
    Behavior on shown {
        NumberAnimation {
            duration: slab.instant ? 0 : S.DS.dur(slab.open ? 180 : 120)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: slab.open ? S.DS.easeArrive : S.DS.easeLeave
        }
    }
    property real rise: slab.open ? 0 : 1
    Behavior on rise {
        NumberAnimation {
            duration: slab.instant ? 0 : S.DS.dur(slab.open ? 180 : 120)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: slab.open ? S.DS.easeArrive : S.DS.easeLeave
        }
    }
    readonly property bool settled: slab.open && slab.shown === 1
    visible: slab.shown > 0
    opacity: slab.shown
    scale: 0.98 + 0.02 * (1 - slab.rise)
    transformOrigin: slab.originEdge
    transform: Translate { y: 8 * slab.rise }

    S.MaterialSurface {
        anchors.fill: parent
        radius: S.DS.rGroup
        role: 3
        fillColor: slab.ground
        edgeColor: "transparent"
        shadowStrength: 0.35
    }

    // its own ground takes clicks and wheels: none reach the conversation under it
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onWheel: w => w.accepted = true
    }

    component Line: Item {
        id: ln
        property string glyph: ""          // optional leading monochrome glyph
        property string label: ""
        property string after: ""          // beside the label, elided
        property bool middle: false        // elide `after` in the middle (paths)
        property string detail: ""         // at the right, in tabular figures
        property string note: ""
        property string why: ""            // why it can't be used: its note, and the label faint
        property string tail: ""           // a step word at the right
        property bool dot: false           // the 6 px accent dot before the tail
        property bool on: false            // the current one
        property bool picked: false        // under the pointer or the keyboard
        property bool strong: false
        property bool still: false         // a fact, not a choice: no fill, no pointer
        property color ink: S.DS.inkMain
        readonly property bool inert: ln.why !== "" || ln.still
        readonly property string sub: ln.why !== "" ? ln.why : ln.note
        readonly property real leadW: ln.glyph !== "" ? 24 : 0
        readonly property real rightW: (ln.on ? 24 : 0) + (ln.detail ? detailText.implicitWidth + 12 : 0) + (ln.tail ? tailRow.implicitWidth + 12 : 0)
        readonly property real want: Math.max(10 + ln.leadW + labelText.implicitWidth + (ln.after ? 10 + afterText.implicitWidth : 0) + ln.rightW + 10,
                                              ln.sub ? 10 + ln.leadW + Math.min(subText.implicitWidth, 300) + 10 : 0)
        signal clicked()
        signal entered()
        implicitHeight: ln.sub ? 27 + subText.implicitHeight + 8 : 34

        Rectangle {
            anchors.fill: parent
            radius: S.DS.rControl
            color: ln.inert ? "transparent"
                 : lnArea.pressed ? S.DS.washActive
                 : ln.on ? S.DS.washActive
                 : ln.picked ? S.DS.washHover
                 : "transparent"
            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
        }
        S.TGlyph {
            visible: ln.glyph !== ""
            x: 10
            y: (34 - height) / 2
            text: ln.glyph
            size: 16
            ink: ln.on ? "accent" : ln.why !== "" ? "faint" : "sec"
        }
        S.TText {
            id: labelText
            x: 10 + ln.leadW
            y: (34 - height) / 2
            width: Math.min(implicitWidth, ln.width - 20 - ln.leadW - ln.rightW)
            text: ln.label
            textFormat: Text.PlainText
            elide: Text.ElideRight
            role: "row"
            size: 14
            wght: ln.strong || ln.on ? 540 : 440
            color: ln.why !== "" ? S.DS.inkFaint : ln.ink
        }
        S.TText {
            id: afterText
            visible: ln.after !== "" && width > 12
            anchors { left: labelText.right; leftMargin: 10; verticalCenter: labelText.verticalCenter }
            width: Math.min(implicitWidth, ln.width - labelText.width - 30 - ln.leadW - ln.rightW)
            text: ln.after
            textFormat: Text.PlainText
            elide: ln.middle ? Text.ElideMiddle : Text.ElideRight
            role: "meta"
            size: 13
            ink: "meta"
        }
        S.TText {
            id: detailText
            visible: ln.detail !== ""
            anchors { right: parent.right; rightMargin: 10 + (ln.on ? 24 : 0) + (ln.tail ? tailRow.implicitWidth + 12 : 0); verticalCenter: labelText.verticalCenter }
            text: ln.detail
            role: "meta"
            size: 13
            tabular: true
            ink: "meta"
        }
        Row {
            id: tailRow
            visible: ln.tail !== ""
            anchors { right: parent.right; rightMargin: 10 + (ln.on ? 24 : 0); verticalCenter: labelText.verticalCenter }
            spacing: 6
            Rectangle {
                visible: ln.dot
                anchors.verticalCenter: parent.verticalCenter
                width: 6
                height: 6
                radius: 3
                color: S.DS.accent
            }
            S.TText {
                anchors.verticalCenter: parent.verticalCenter
                text: ln.tail
                role: "meta"
                size: 13
                wght: 520
                ink: "main"
            }
        }
        S.TGlyph {
            visible: ln.on
            anchors { right: parent.right; rightMargin: 8; verticalCenter: labelText.verticalCenter }
            text: "check"
            size: 17
            ink: "accent"
        }
        S.TText {
            id: subText
            visible: ln.sub !== ""
            x: 10 + ln.leadW
            y: 27
            width: ln.width - 20 - ln.leadW
            text: ln.sub
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            role: "meta"
            size: 13
            ink: "meta"
        }
        MouseArea {
            id: lnArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: ln.inert ? Qt.ArrowCursor : Qt.PointingHandCursor
            onEntered: if (!ln.inert) ln.entered()
            onClicked: if (!ln.inert) ln.clicked()
        }
    }
}
