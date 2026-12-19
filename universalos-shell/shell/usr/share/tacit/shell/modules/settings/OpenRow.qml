import QtQuick
import qs.modules.stratum as S

/**
 * A row that opens a section of its page as a sub-page: label, optional short state, and chevron.
 */
SettingRow {
    id: open
    property string value: ""
    control: Row {
        spacing: 8
        S.TText {
            anchors.verticalCenter: parent.verticalCenter
            visible: open.value.length > 0
            text: open.value
            role: "meta"
            size: 13
            wght: 460
            ink: "meta"
        }
        S.TGlyph {
            anchors.verticalCenter: parent.verticalCenter
            text: "chevron_right"
            size: 17
            ink: open.hovered ? "main" : "meta"
        }
    }
}
