import QtQuick
import qs.modules.stratum as S

// Stratum tactile pill action (for Stop on running agents/workflows, Restart, Retry, Undo).
Item {
    id: button
    property string text: ""
    property bool quiet: false         // a word: no fill at rest, a soft wash on hover
    signal clicked()

    implicitWidth: label.implicitWidth + 26
    implicitHeight: 28

    activeFocusOnTab: true
    Keys.onReturnPressed: button.clicked()
    Keys.onEnterPressed: button.clicked()
    Keys.onSpacePressed: button.clicked()

    S.MaterialSurface {
        anchors.fill: parent
        radius: S.DS.rPill
        role: 1
        fillColor: area.pressed ? S.DS.washActive
                 : area.containsMouse || button.activeFocus ? (button.quiet ? S.DS.washHover : S.DS.washActive)
                 : button.quiet ? "transparent" : S.DS.washSubtle
        hovered: area.containsMouse || button.activeFocus
        pressed: area.pressed
    }
    S.TFocusRing { shown: button.activeFocus; corner: S.DS.rPill }

    S.TText {
        id: label
        anchors.centerIn: parent
        text: button.text
        role: "meta"
        size: 13
        wght: 500
        ink: button.quiet && !area.containsMouse && !button.activeFocus ? "sec" : "main"
    }
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: button.clicked()
    }
}
