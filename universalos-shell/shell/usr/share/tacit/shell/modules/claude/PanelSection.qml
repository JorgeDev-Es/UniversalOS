import QtQuick
import qs.modules.stratum as S

/**
 * A section's name on the side panel's pages, with how many it holds and an optional right-side
 * action or trailing slot. Built on Stratum typography and borderless tonal hover.
 */
Item {
    id: sec
    property string text: ""
    property int count: -1            // shown after the name when 0 or more
    property string actionText: ""    // a quiet action at the right
    property string actionGlyph: ""
    property alias trailing: trail.data
    signal action()
    property int topPadding: 24
    property int textSize: 13
    property color textInk: S.DS.inkMeta
    width: parent ? parent.width : 0
    implicitHeight: topPadding + 22 + 6
    Row {
        y: sec.topPadding
        height: 22
        spacing: 8
        S.TText {
            anchors.verticalCenter: parent.verticalCenter
            text: sec.text
            role: "section"
            size: Math.max(13, sec.textSize)
            wght: 580
            color: sec.textInk
        }
        S.TText {
            visible: sec.count >= 0
            anchors.verticalCenter: parent.verticalCenter
            text: String(sec.count)
            role: "meta"
            size: 13
            tabular: true
            ink: "faint"
        }
    }
    Item {
        id: trail
        anchors { right: parent.right; top: parent.top; topMargin: sec.topPadding }
        width: childrenRect.width
        height: 22
    }
    Item {
        visible: sec.actionText.length > 0
        anchors { right: parent.right; rightMargin: -8; top: parent.top; topMargin: sec.topPadding - 4 }
        width: actRow.implicitWidth + 16
        height: 30
        S.MaterialSurface {
            anchors.fill: parent
            radius: S.DS.rControl
            role: 1
            fillColor: actArea.pressed ? S.DS.washActive : actArea.containsMouse ? S.DS.washHover : "transparent"
            hovered: actArea.containsMouse
            pressed: actArea.pressed
        }
        Row {
            id: actRow
            x: 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            S.TGlyph {
                visible: sec.actionGlyph.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: sec.actionGlyph
                size: 16
                ink: actArea.containsMouse ? "main" : "sec"
            }
            S.TText {
                anchors.verticalCenter: parent.verticalCenter
                text: sec.actionText
                role: "row"
                size: 13
                wght: 480
                ink: actArea.containsMouse ? "main" : "sec"
            }
        }
        MouseArea { id: actArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: sec.action() }
    }
}
