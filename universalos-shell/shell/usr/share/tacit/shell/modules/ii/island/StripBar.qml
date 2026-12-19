import QtQuick
import qs.modules.common
import qs.modules.stratum as S

// A level in the strip (notch20): recessed Stratum well track + Ceramic Alabaster accent fill, said once.
Item {
    id: bar
    property real value: 0
    implicitWidth: 84
    implicitHeight: 4

    S.MaterialSurface {
        anchors.fill: parent
        role: 0
        radius: height / 2
        fillColor: S.DS.washWell
        edgeColor: "transparent"
    }

    Rectangle {
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: parent.width * Math.max(0, Math.min(1, bar.value))
        radius: height / 2
        // Live Ceramic Alabaster accent (Tacit.accent === S.DS.accent)
        color: Tacit.accent

        Behavior on width {
            NumberAnimation {
                duration: S.DS.dur(120)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: S.DS.easeArrive
            }
        }
    }
}
