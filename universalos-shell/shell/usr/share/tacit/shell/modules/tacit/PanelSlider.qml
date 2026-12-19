import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.primitives
import QtQuick
import QtQuick.Controls

// The control panel's slider (TacitSlider stays as it was, for Settings and the rest). The design kit's slider
// (https://design.tacitos.co/slider.html): a slim 6 px
// track, the reached part in the secondary ink over the track (main ink at 12 %),
// the 14 px knob shown only while the pointer is on it or a drag holds it, and
// the value as a word at its end in the secondary ink with tabular figures. The
// knob takes the shell's 14 px rest and 18 px held sizes so the drag range never
// changes. Plain component, no services: the login lock's tree may load it.
// `label` replaces the percentage; `showNumber: false` for rows that print the value themselves.
Slider {
    id: root
    property bool showNumber: true
    property string label: ""

    readonly property bool engaged: root.hovered || root.pressed || root.activeFocus
    readonly property real numberArea: showNumber ? 34 + 8 : 0

    implicitHeight: 28
    rightPadding: numberArea
    hoverEnabled: true
    opacity: root.enabled ? 1 : 0.45

    Behavior on value {
        SmoothedAnimation {
            velocity: Appearance.animation.elementMoveFast.velocity
        }
    }

    MouseArea {
        anchors.fill: parent
        onPressed: mouse => mouse.accepted = false
        cursorShape: root.pressed ? Qt.ClosedHandCursor : Qt.PointingHandCursor
    }

    background: Item {
        implicitHeight: 28
        Rectangle {
            id: track
            anchors.left: parent.left
            anchors.leftMargin: root.leftPadding
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(0, root.availableWidth)
            height: root.engaged ? 8 : 6
            radius: height / 2
            color: Qt.rgba(Tacit.inkMain.r, Tacit.inkMain.g, Tacit.inkMain.b, 0.22)
            Behavior on height { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

            Rectangle {
                height: parent.height
                width: root.visualPosition <= 0.002
                    ? 0
                    : Math.max(parent.height, Math.round(parent.width * root.visualPosition))
                radius: height / 2
                color: Tacit.accent
            }
        }
        StyledText {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 34
            visible: root.showNumber
            horizontalAlignment: Text.AlignRight
            text: root.label.length > 0 ? root.label : `${Math.round(root.visualPosition * 100)}%`
            font.family: Appearance.font.family.numbers
            font.pixelSize: 13
            color: Tacit.inkSec
        }
    }

    // Pure knobless pill slider (Tacit 1.2 calm aesthetic — zero Linux circular thumb)
    handle: Item {
        width: 0
        height: 0
    }
}
