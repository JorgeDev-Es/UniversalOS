import QtQuick
import qs.modules.stratum as S

// A key and what it does: borderless subtle tonal keycap with its plain action word beside it.
Row {
    id: cap
    property string key: ""
    property string label: ""
    spacing: 6

    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        height: 22
        width: Math.max(22, keyText.implicitWidth + 10)
        radius: S.DS.rChip
        color: S.DS.washSubtle

        S.TText {
            id: keyText
            anchors.centerIn: parent
            text: cap.key
            role: "mono"
            size: 13
            wght: 520
            ink: "meta"
        }
    }

    S.TText {
        visible: text !== ""
        anchors.verticalCenter: parent.verticalCenter
        text: cap.label
        role: "meta"
        size: 13
        ink: "meta"
    }
}
