import QtQuick
import QtQuick.Controls
import qs.modules.stratum as S

// Stratum tactile switch wrapped as QtQuick.Controls Switch for drop-in SwitchRow compatibility.
Switch {
    id: sw
    implicitWidth: 38
    implicitHeight: 22
    padding: 0
    background: null
    contentItem: null

    indicator: Item {
        implicitWidth: 38
        implicitHeight: 22

        scale: sw.down ? 0.96 : 1.0
        Behavior on scale { NumberAnimation { duration: sw.down ? 0 : S.DS.dur(S.DS.msPress) } }

        S.MaterialSurface {
            anchors.fill: parent
            radius: S.DS.rPill
            role: sw.checked ? 2 : 0
            fillColor: sw.checked ? S.DS.accent : S.DS.washSubtle
            edgeColor: "transparent"
            hovered: sw.hovered || sw.visualFocus
            pressed: sw.down
        }

        Rectangle {
            readonly property real kw: sw.down ? 18 : 16
            width: kw
            height: 16
            radius: 8
            y: 3
            x: sw.checked ? parent.width - width - 3 : 3
            color: sw.checked ? S.DS.accentInk : (sw.hovered ? S.DS.inkMain : S.DS.inkSec)
            Behavior on x { NumberAnimation { duration: S.DS.dur(210); easing.type: Easing.BezierSpline; easing.bezierCurve: S.DS.easeSpring } }
            Behavior on width { NumberAnimation { duration: sw.down ? 0 : S.DS.dur(S.DS.msPress) } }
            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
        }
    }
}
