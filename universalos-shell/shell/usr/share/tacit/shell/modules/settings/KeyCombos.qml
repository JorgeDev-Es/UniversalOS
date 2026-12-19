import QtQuick
import qs.modules.stratum as S

/** The key combinations of a shortcut, "or" between them; "No shortcut" when it has none. */
Row {
    id: combos
    property var list: []
    spacing: 8
    Repeater {
        model: combos.list
        Row {
            required property string modelData
            required property int index
            spacing: 8
            S.TText {
                visible: index > 0
                anchors.verticalCenter: parent.verticalCenter
                text: "or"
                role: "meta"
                size: 13
                ink: "faint"
            }
            KeyCaps { anchors.verticalCenter: parent.verticalCenter; combo: parent.modelData }
        }
    }
    S.TText {
        visible: combos.list.length === 0
        anchors.verticalCenter: parent.verticalCenter
        text: "No shortcut"
        role: "row"
        size: 14
        ink: "meta"
    }
}
