import QtQuick
import qs.modules.stratum as S

// Stratum action button for Activity rows (subtle/elevated by default; primary only on explicit confirmation).
Item {
    id: v
    property string text: ""
    property int px: 13
    property bool primary: false
    property bool later: false
    property int padH: 10
    property int padV: 4
    signal clicked()

    implicitWidth: btn.implicitWidth
    implicitHeight: btn.implicitHeight
    width: implicitWidth
    height: implicitHeight

    S.TButton {
        id: btn
        text: v.text
        variant: v.primary ? "primary" : "subtle"
        compact: true
        enabled: !v.later
        onClicked: v.clicked()
    }
}
