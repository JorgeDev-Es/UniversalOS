import QtQuick
import qs.modules.common
import qs.modules.common.primitives
import qs.modules.stratum as S

/**
 * Stratum editor tab strip:
 * Quiet borderless active tab pill, dirty dot,
 * hover/active close button, middle-click close, and twin-filename disambiguation.
 */
ListView {
    id: tabs

    property var docs: []            // [{ rel, doc }]
    property int current: -1
    property var glyphFor: name => "draft"
    signal picked(int index)
    signal closeRequested(int index)

    orientation: ListView.Horizontal
    spacing: 4
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    model: tabs.docs

    onCurrentChanged: if (tabs.current >= 0) Qt.callLater(tabs.follow)
    onCountChanged: if (tabs.current >= 0) Qt.callLater(tabs.follow)
    onWidthChanged: if (tabs.current >= 0) Qt.callLater(tabs.follow)
    function follow() {
        if (tabs.current >= 0 && tabs.current < tabs.count) tabs.positionViewAtIndex(tabs.current, ListView.Contain);
    }

    delegate: Item {
        id: tab
        required property var modelData
        required property int index
        readonly property bool isCurrent: tabs.current === tab.index
        readonly property bool dirty: tab.modelData.doc ? tab.modelData.doc.dirty : false
        readonly property bool missing: tab.modelData.doc ? tab.modelData.doc.missing : false
        readonly property string base: tab.modelData.rel.split("/").pop()
        readonly property string title: {
            const twin = tabs.docs.some((d, i) => i !== tab.index && d.rel.split("/").pop() === tab.base);
            const parts = tab.modelData.rel.split("/");
            return twin && parts.length > 1 ? `${parts[parts.length - 2]}/${tab.base}` : tab.base;
        }
        readonly property bool showSlot: tab.isCurrent || tab.dirty
        width: label.implicitWidth + 36
        height: ListView.view.height
        HoverHandler { id: tabHover }

        Rectangle {
            anchors.fill: parent
            anchors.topMargin: 6
            anchors.bottomMargin: 6
            radius: S.DS.rControl
            color: tab.isCurrent ? S.DS.washActive : (tabHover.hovered ? S.DS.washSubtle : "transparent")
            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
        }

        S.TText {
            id: label
            x: 11
            anchors.verticalCenter: parent.verticalCenter
            text: tab.title
            role: "meta"
            size: 13
            wght: tab.isCurrent ? 560 : 450
            font.strikeout: tab.missing
            ink: tab.isCurrent ? "main" : (tabHover.hovered ? "sec" : "meta")
        }

        Item {
            id: closer
            visible: tab.showSlot || tabHover.hovered
            anchors.right: parent.right
            anchors.rightMargin: 7
            anchors.verticalCenter: parent.verticalCenter
            width: 16; height: 16

            Rectangle {
                visible: tab.dirty && !tabHover.hovered
                anchors.centerIn: parent
                width: 5; height: 5; radius: 2.5
                color: S.DS.accent
            }
            S.TGlyph {
                visible: tabHover.hovered || (tab.isCurrent && !tab.dirty)
                anchors.centerIn: parent
                text: "close"
                size: 13
                ink: closeArea.containsMouse ? "main" : (tabHover.hovered ? "sec" : "meta")
            }
            MouseArea {
                id: closeArea
                anchors.fill: parent
                anchors.margins: -4
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: tabs.closeRequested(tab.index)
            }
            S.TTooltip { text: "Close (Ctrl+W)"; hovered: closeArea.containsMouse; below: true }
        }

        MouseArea {
            id: hover
            anchors.fill: parent
            anchors.rightMargin: closer.width + 4
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
            onClicked: mouse => mouse.button === Qt.MiddleButton ? tabs.closeRequested(tab.index) : tabs.picked(tab.index)
        }
    }
}
