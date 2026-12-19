import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.primitives
import qs.modules.stratum as S

ColumnLayout {
    id: tadv
    property bool open: false
    property real maxWidth: 720
    default property alias rows: tadvPanel.rows

    Layout.fillWidth: true
    Layout.maximumWidth: tadv.maxWidth
    Layout.topMargin: 24
    spacing: 0

    S.TButton {
        text: "Advanced"
        icon: tadv.open ? "expand_less" : "expand_more"
        variant: "word"
        compact: true
        onClicked: tadv.open = !tadv.open
    }

    TonalGroup {
        id: tadvPanel
        visible: tadv.open
        maxWidth: tadv.maxWidth
        Layout.topMargin: 8
    }
}
