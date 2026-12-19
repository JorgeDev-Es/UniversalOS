import QtQuick
import qs.modules.common
import qs.modules.stratum as S
import qs.services

/**
 * One key combination as caps, a cap for each key ("Super", "Shift", "S"). Small caps sit in a row of a list, big ones
 * hold what is being pressed.
 */
Row {
    id: caps
    property string combo: ""          // "Super+Shift+S"
    property bool big: false
    property color ink: S.DS.inkSec
    spacing: 4
    Repeater {
        model: caps.combo === "" ? [] : caps.combo.split("+")
        Rectangle {
            required property string modelData
            height: caps.big ? 34 : 26
            width: Math.max(height, label.implicitWidth + 14)
            radius: S.DS.rControl
            color: S.DS.washWell
            border.width: 0
            S.TText {
                id: label
                anchors.centerIn: parent
                text: Shortcuts.capName(parent.modelData)
                role: "meta"
                size: caps.big ? 13.5 : 12.5
                wght: 520
                color: caps.ink
            }
        }
    }
}
