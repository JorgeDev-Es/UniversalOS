import QtQuick
import QtQuick.Layouts
import qs.modules.stratum as S

// Collapsible Advanced tray in Stratum grammar.
ColumnLayout {
    id: adv
    property bool open: false
    default property alias rows: panel.rows

    Layout.fillWidth: true
    Layout.topMargin: 24
    spacing: 0

    S.TButton {
        text: "Advanced"
        icon: adv.open ? "expand_less" : "expand_more"
        variant: "word"
        compact: true
        onClicked: adv.open = !adv.open
    }

    Group {
        id: panel
        visible: adv.open
        Layout.topMargin: 8
    }
}
