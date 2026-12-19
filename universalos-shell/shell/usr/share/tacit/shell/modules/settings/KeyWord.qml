import QtQuick
import qs.modules.stratum as S

/**
 * An action as words, in a list of them under a row ("Change the keys"): wash on hover,
 * Stratum focus ring for keyboard navigation. Enter or Space activates.
 */
Item {
    id: word
    property string text: ""
    signal activated()
    readonly property real wordsWidth: label.implicitWidth
    width: label.implicitWidth + 24
    height: 36
    activeFocusOnTab: visible
    readonly property bool keyboardFocus: word.activeFocus && S.DS.keyboardNavActive
    Keys.onReturnPressed: word.activated()
    Keys.onEnterPressed: word.activated()
    Keys.onSpacePressed: word.activated()
    Rectangle {
        anchors.fill: parent
        anchors.topMargin: 2
        anchors.bottomMargin: 2
        radius: S.DS.rControl
        color: tap.containsMouse ? S.DS.washHover : "transparent"
        Behavior on color { ColorAnimation { duration: 100 } }
    }
    S.TFocusRing {
        shown: word.keyboardFocus
        corner: S.DS.rControl
    }
    S.TText {
        id: label
        anchors.centerIn: parent
        text: word.text
        role: "row"
        size: 14
        wght: 480
        ink: tap.containsMouse ? "main" : "sec"
    }
    MouseArea {
        id: tap
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPressed: S.DS.markPointer()
        onClicked: word.activated()
    }
}
