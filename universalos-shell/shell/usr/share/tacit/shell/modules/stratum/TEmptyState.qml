import QtQuick

// Calm, honest Stratum empty / loading / offline / error state (never fabricates reassurance).
Item {
    id: emp

    property string icon: ""
    property string title: ""
    property string message: ""
    property string actionLabel: ""
    property string actionIcon: ""
    property string actionVariant: "primary"
    signal actionClicked()

    implicitHeight: col.implicitHeight + 32
    implicitWidth: Math.min(380, parent ? parent.width - 48 : 360)

    Column {
        id: col
        anchors.centerIn: parent
        width: Math.min(360, emp.width)
        spacing: 8

        TGlyph {
            visible: emp.icon.length > 0
            anchors.horizontalCenter: parent.horizontalCenter
            text: emp.icon
            size: 26
            ink: "meta"
        }

        TText {
            visible: emp.title.length > 0
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: emp.title
            role: "section"
            size: 16
            wght: 520
            ink: "main"
        }

        TText {
            visible: emp.message.length > 0
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: emp.message
            role: "row"
            size: 13
            wght: 420
            ink: "sec"
            lineHeight: 1.35
        }

        Item { visible: emp.actionLabel.length > 0; width: 1; height: 8 }

        TButton {
            visible: emp.actionLabel.length > 0
            anchors.horizontalCenter: parent.horizontalCenter
            text: emp.actionLabel
            icon: emp.actionIcon
            variant: emp.actionVariant
            pill: emp.actionVariant === "primary"
            onClicked: emp.actionClicked()
        }
    }
}
