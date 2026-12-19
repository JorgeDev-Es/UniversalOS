import QtQuick

// Compact inline non-modal confirmation / undo bar (never blocks the user with a modal dialog).
Row {
    id: bar

    property string prompt: ""
    property string confirmLabel: "Confirm"
    property string cancelLabel: "Cancel"
    property bool destructive: false
    property bool busy: false
    signal confirmed()
    signal cancelled()

    spacing: 8

    TText {
        visible: bar.prompt.length > 0
        anchors.verticalCenter: parent.verticalCenter
        text: bar.prompt
        role: "meta"
        size: 13
        wght: 460
        ink: "sec"
    }

    TButton {
        anchors.verticalCenter: parent.verticalCenter
        text: bar.confirmLabel
        variant: bar.destructive ? "risk" : "primary"
        compact: true
        enabled: !bar.busy
        onClicked: bar.confirmed()
    }

    TButton {
        anchors.verticalCenter: parent.verticalCenter
        text: bar.cancelLabel
        variant: "word"
        compact: true
        enabled: !bar.busy
        onClicked: bar.cancelled()
    }
}
