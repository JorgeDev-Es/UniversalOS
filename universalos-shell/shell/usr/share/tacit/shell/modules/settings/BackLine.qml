import QtQuick
import QtQuick.Layouts
import qs.modules.stratum as S

/**
 * Back navigation from a sub-page in Stratum editorial grammar.
 */
Item {
    id: back
    property string text: ""
    signal clicked()
    Layout.leftMargin: -6
    Layout.topMargin: 8
    implicitWidth: backRow.implicitWidth + 16
    implicitHeight: 32
    activeFocusOnTab: true
    Keys.onReturnPressed: back.clicked()
    Keys.onEnterPressed: back.clicked()
    Keys.onSpacePressed: back.clicked()

    S.MaterialSurface {
        anchors.fill: parent
        radius: S.DS.rControl
        role: 1
        fillColor: S.DS.washSubtle
        hovered: backArea.containsMouse
        pressed: backArea.pressed
        opacity: (backArea.containsMouse || backArea.pressed) ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
    }
    S.TFocusRing {
        anchors.fill: parent
        shown: back.activeFocus && S.DS.keyboardNavActive
        corner: S.DS.rControl
    }
    Row {
        id: backRow
        x: 6
        anchors.verticalCenter: parent.verticalCenter
        spacing: 4
        S.TGlyph { anchors.verticalCenter: parent.verticalCenter; text: "chevron_left"; size: 18; ink: backArea.containsMouse ? "main" : "sec" }
        S.TText { anchors.verticalCenter: parent.verticalCenter; text: back.text; role: "row"; size: 14; wght: 500; ink: backArea.containsMouse ? "main" : "sec" }
    }
    MouseArea {
        id: backArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPressed: S.DS.markPointer()
        onClicked: back.clicked()
    }
}
