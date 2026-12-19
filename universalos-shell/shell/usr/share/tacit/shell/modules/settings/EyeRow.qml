import QtQuick
import qs.modules.stratum as S

/**
 * Show/hide toggle row using Stratum visibility glyph.
 */
SettingRow {
    id: root
    property bool checked: false
    signal toggled(bool value)
    muted: !root.checked
    onActivated: root.toggled(!root.checked)

    control: S.TGlyph {
        text: root.checked ? "visibility" : "visibility_off"
        size: 18
        ink: root.checked ? "main" : "faint"
    }
}
