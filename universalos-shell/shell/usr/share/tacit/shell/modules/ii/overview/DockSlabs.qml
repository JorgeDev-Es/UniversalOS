pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S

/**
 * The dock's slabs (dock18): the right-click menu and the inline Undo note after removing a
 * pinned program. Both grow out of the dock's top edge with concave coves (r: 10, cove: 16),
 * centered on their program and padded 24 px inside the dock's width clamp, with no rim or
 * divider line between slab and dock.
 */
Item {
    id: root

    required property Item dock
    required property Item frame
    required property bool dockMode
    property bool menuFocus: false
    property int menuIndex: -1
    property real outerMargin: 16
    property real outerWidth: width

    focus: root.menuFocus
    onMenuFocusChanged: {
        if (root.menuFocus)
            root.forceActiveFocus();
    }
    function moveMenu(delta) {
        const count = menuSlab.actions.length;
        if (count === 0)
            return;
        if (root.menuIndex < 0)
            root.menuIndex = delta > 0 ? 0 : count - 1;
        else
            root.menuIndex = ((root.menuIndex + delta) % count + count) % count;
    }
    function activateMenu() {
        const actions = menuSlab.actions;
        if (root.menuIndex >= 0 && root.menuIndex < actions.length) {
            const act = actions[root.menuIndex].act;
            root.menuIndex = -1;
            root.dock.menuAct(act);
        }
    }
    function closeMenu() {
        root.menuIndex = -1;
        root.dock.menuEntry = null;
    }
    function handleMenuKey(event) {
        if (root.dock.menuEntry === null)
            return false;
        if (event.key === Qt.Key_Escape) {
            root.closeMenu();
            return true;
        }
        if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab) {
            root.moveMenu(1);
            return true;
        }
        if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab) {
            root.moveMenu(-1);
            return true;
        }
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.activateMenu();
            return true;
        }
        return false;
    }
    Keys.onEscapePressed: event => {
        if (root.dock.menuEntry !== null) {
            root.menuIndex = -1;
            root.dock.menuEntry = null;
            event.accepted = true;
        }
    }
    Keys.onPressed: event => {
        if (root.handleMenuKey(event))
            event.accepted = true;
    }

    readonly property real activeHeight: Math.max(menuSlab.height, undoSlab.height)
    readonly property bool hovered: (menuSlab.visible && menuHover.hovered) || (undoSlab.visible && undoHover.hovered)
    readonly property alias menuTarget: menuSlab
    readonly property alias undoTarget: undoSlab
    height: root.activeHeight

    // Center a slab of width `w` over `centre` (in parent coordinates), padded 24 px inside the
    // dock's width clamp; falls back cleanly to the outer window bounds if the dock is narrower.
    function clampSlabX(centre, w) {
        const left = root.frame.x + 24;
        const right = root.frame.x + root.frame.width - 24 - w;
        if (right < left)
            return Math.max(root.outerMargin, Math.min(root.outerWidth - root.outerMargin - w, centre - w / 2));
        return Math.max(left, Math.min(right, centre - w / 2));
    }

    // ------------------------------------------------------------ right-click menu slab
    Item {
        id: menuSlab
        readonly property var entry: root.dockMode ? root.dock.menuEntry : null
        readonly property var actions: menuSlab.entry ? root.dock.menuActionsFor(menuSlab.entry) : []
        onEntryChanged: root.menuIndex = (menuSlab.entry && root.dock.dockKeys) ? 0 : -1
        onActionsChanged: {
            if (root.menuIndex >= menuSlab.actions.length)
                root.menuIndex = menuSlab.actions.length - 1;
        }
        readonly property int padX: 20
        readonly property int padY: 14
        readonly property real targetHeight: menuSlab.actions.length > 0 ? menuCol.implicitHeight + menuSlab.padY * 2 : 0
        readonly property real pillCentre: root.frame.x + root.dock.x + root.dock.menuPill.x + root.dock.menuPill.width / 2

        width: Math.max(168, menuCol.implicitWidth + menuSlab.padX * 2)
        height: menuSlab.entry ? menuSlab.targetHeight : 0
        Behavior on height {
            Anim {
                type: Anim.EmphasizedSmall
            }
        }
        x: root.clampSlabX(menuSlab.pillCentre, menuSlab.width)
        anchors.bottom: parent.bottom
        visible: menuSlab.height > 0.5

        HoverHandler {
            id: menuHover
            enabled: menuSlab.visible
        }

        DockedRect {
            anchors.fill: parent
            edge: "bottom"
            cornerRadius: 10
            fillet: 16
            borderWidth: 0
            color: S.DS.panelGround
        }

        // Uncovered from the dock up as the slab rises (the outer item stays unclipped for its coves)
        Item {
            anchors.fill: parent
            clip: true

            Column {
                id: menuCol
                x: menuSlab.padX
                anchors.bottom: parent.bottom
                anchors.bottomMargin: menuSlab.padY
                spacing: 4

                Repeater {
                    model: menuSlab.actions
                    Item {
                        id: menuRow
                        required property var modelData
                        required property int index
                        readonly property bool isQuit: menuRow.modelData.act === "quit"
                        readonly property bool highlighted: wordArea.containsMouse || root.menuIndex === menuRow.index
                        readonly property real topGap: menuRow.modelData.separated ? 14 : 0
                        width: Math.max(menuWord.implicitWidth + 16, menuSlab.width - menuSlab.padX * 2)
                        height: 32 + menuRow.topGap

                        S.MaterialSurface {
                            x: -8
                            y: menuRow.topGap
                            width: parent.width + 16
                            height: 32
                            role: 1
                            radius: S.DS.rControl
                            hovered: menuRow.highlighted
                            pressed: wordArea.pressed
                            fillColor: wordArea.pressed ? S.DS.washActive
                                : menuRow.highlighted ? S.DS.washHover
                                : "transparent"
                        }

                        S.TText {
                            id: menuWord
                            x: 0
                            y: menuRow.topGap + (32 - height) / 2
                            text: menuRow.modelData.word
                            size: 14
                            wght: 500
                            ink: menuRow.highlighted ? (menuRow.isQuit ? "risk" : "main") : "sec"
                        }

                        MouseArea {
                            id: wordArea
                            x: -8
                            y: menuRow.topGap
                            width: parent.width + 16
                            height: 32
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: root.menuIndex = menuRow.index
                            onClicked: root.dock.menuAct(menuRow.modelData.act)
                        }
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------ inline Undo note slab
    Item {
        id: undoSlab
        readonly property var info: root.dockMode && !root.dock.menuEntry ? root.dock.undoRemoved : null
        readonly property int padX: 24
        readonly property int fullHeight: 54
        readonly property real pillCentre: root.frame.x + root.dock.x + root.dock.undoPill.x + root.dock.undoPill.width / 2

        width: undoRow.implicitWidth + undoSlab.padX * 2
        height: undoSlab.info ? undoSlab.fullHeight : 0
        Behavior on height {
            Anim {
                type: Anim.EmphasizedSmall
            }
        }
        x: root.clampSlabX(undoSlab.pillCentre, undoSlab.width)
        anchors.bottom: parent.bottom
        visible: undoSlab.height > 0.5

        HoverHandler {
            id: undoHover
            enabled: undoSlab.visible
        }

        DockedRect {
            anchors.fill: parent
            edge: "bottom"
            cornerRadius: 10
            fillet: 16
            borderWidth: 0
            color: S.DS.panelGround
        }

        Item {
            anchors.fill: parent
            clip: true

            Row {
                id: undoRow
                x: undoSlab.padX
                anchors.bottom: parent.bottom
                anchors.bottomMargin: (undoSlab.fullHeight - undoRow.height) / 2
                spacing: 12

                S.TText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: undoSlab.info ? Translation.tr("%1 removed from the dock").arg(undoSlab.info.name) : ""
                    size: 14
                    ink: "meta"
                }
                S.TText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "·"
                    size: 14
                    ink: "faint"
                }
                Item {
                    anchors.verticalCenter: parent.verticalCenter
                    implicitWidth: undoAction.implicitWidth + 14
                    implicitHeight: 28

                    S.MaterialSurface {
                        anchors.fill: parent
                        role: 1
                        radius: S.DS.rControl
                        hovered: undoArea.containsMouse
                        pressed: undoArea.pressed
                        fillColor: undoArea.pressed ? S.DS.washActive : undoArea.containsMouse ? S.DS.washHover : "transparent"
                    }

                    S.TText {
                        id: undoAction
                        anchors.centerIn: parent
                        text: Translation.tr("Undo")
                        size: 14
                        wght: 540
                        ink: undoArea.containsMouse ? "accent" : "main"
                    }

                    MouseArea {
                        id: undoArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.dock.undoRemove()
                    }
                }
            }
        }
    }
}
