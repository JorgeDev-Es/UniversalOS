import QtQuick
import QtQuick.Controls
import qs.modules.stratum as S

/**
 * Row overflow menu behind a quiet ⋯ button. Sizes dynamically to its longest label so items
 * never truncate prematurely, styled on Stratum Arena elevated surface grammar.
 */
Item {
    id: root
    property var items: []   // [{ label, run, checked (optional: a tick when true) }]

    implicitWidth: 32
    implicitHeight: 32
    activeFocusOnTab: true
    Keys.onReturnPressed: menu.open()
    Keys.onEnterPressed: menu.open()
    Keys.onSpacePressed: menu.open()

    FontMetrics {
        id: labelMetrics
        font.family: S.DS.fontMain
        font.pixelSize: Math.round(14 * S.DS.fontScale)
    }

    readonly property bool hasCheckedSlot: (root.items ?? []).some(it => it && it.checked !== undefined)
    readonly property real widestLabel: {
        let w = 0;
        for (const it of (root.items ?? [])) {
            if (!it || !it.label) continue;
            w = Math.max(w, labelMetrics.advanceWidth(String(it.label)));
        }
        return w;
    }

    S.MaterialSurface {
        id: triggerSurf
        anchors.fill: parent
        radius: S.DS.rControl
        role: 1
        fillColor: menu.opened ? S.DS.washActive : S.DS.washSubtle
        hovered: area.containsMouse
        pressed: area.pressed
        opacity: (area.containsMouse || area.pressed || menu.opened) ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
    }

    S.TFocusRing {
        anchors.fill: triggerSurf
        shown: root.activeFocus && S.DS.keyboardNavActive
        corner: S.DS.rControl
    }

    S.TGlyph {
        anchors.centerIn: parent
        text: "more_horiz"
        size: 18
        ink: (area.containsMouse || menu.opened) ? "main" : "meta"
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPressed: S.DS.markPointer()
        onClicked: menu.opened ? menu.close() : menu.open()
    }

    Popup {
        id: menu
        y: root.height + 6
        x: root.width - width
        width: Math.max(216, Math.min(380, Math.ceil(root.widestLabel) + (root.hasCheckedSlot ? 56 : 36)))
        padding: 6
        modal: false
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

        enter: Transition {
            NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: S.DS.dur(120); easing.type: Easing.OutCubic }
            NumberAnimation { property: "scale"; from: 0.96; to: 1.0; duration: S.DS.dur(140); easing.type: Easing.OutCubic }
        }
        exit: Transition {
            NumberAnimation { property: "opacity"; from: 1.0; to: 0.0; duration: S.DS.dur(90); easing.type: Easing.InCubic }
        }

        background: S.MaterialSurface {
            radius: S.DS.rGroup
            role: 2
            fillColor: Qt.alpha(S.DS.bgElevated, 0.97)
            edgeColor: "transparent"
        }

        onOpened: {
            menuList.currentIndex = 0;
            menuList.forceActiveFocus();
        }
        onClosed: root.forceActiveFocus()

        contentItem: ListView {
            id: menuList
            implicitHeight: Math.min(contentHeight, 320)
            clip: true
            interactive: contentHeight > 320
            boundsBehavior: Flickable.StopAtBounds
            spacing: 2
            model: root.items
            keyNavigationEnabled: true
            function runCurrent() {
                const it = root.items[menuList.currentIndex];
                if (it) {
                    menu.close();
                    it.run();
                }
            }
            Keys.onReturnPressed: menuList.runCurrent()
            Keys.onEnterPressed: menuList.runCurrent()
            delegate: Item {
                id: item
                required property var modelData
                required property int index
                readonly property bool lit: itemArea.containsMouse || (item.ListView.isCurrentItem && menuList.activeFocus)
                width: ListView.view ? ListView.view.width : 0
                height: 36

                S.MaterialSurface {
                    anchors.fill: parent
                    radius: S.DS.rControl
                    role: 1
                    fillColor: S.DS.washSubtle
                    hovered: itemArea.containsMouse
                    pressed: itemArea.pressed
                    opacity: item.lit ? 1.0 : 0.0
                    Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                }

                S.TText {
                    anchors.left: parent.left
                    anchors.leftMargin: 12
                    anchors.right: tick.visible ? tick.left : parent.right
                    anchors.rightMargin: tick.visible ? 8 : 12
                    anchors.verticalCenter: parent.verticalCenter
                    text: item.modelData.label
                    role: "row"
                    size: 14
                    wght: item.modelData.checked === true ? 540 : 460
                    ink: item.lit || item.modelData.checked === true ? "main" : "sec"
                    elide: Text.ElideRight
                }

                S.TGlyph {
                    id: tick
                    anchors.right: parent.right
                    anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    visible: item.modelData.checked === true
                    text: "check"
                    size: 16
                    ink: "accent"
                }

                MouseArea {
                    id: itemArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onPressed: S.DS.markPointer()
                    onClicked: {
                        menuList.currentIndex = item.index;
                        menuList.runCurrent();
                    }
                }
            }
        }
    }
}
