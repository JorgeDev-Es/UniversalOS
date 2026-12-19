import QtQuick
import qs.modules.common
import qs.modules.common.primitives
import qs.modules.stratum as S

/**
 * A right click's choices, drawn at the pointer inside the window (never a window of its own):
 * Stratum elevated popover with dynamic width, APCA ink hierarchy, borderless active wash,
 * and keyboard navigation (Arrows move, Enter picks, Esc or click outside closes).
 * items: [{ label, key, run, line }] - `line` adds subtle vertical spacing above that row.
 */
Item {
    id: menu

    property var items: []
    property int at: 0
    signal closed()

    anchors.fill: parent
    visible: false

    TextMetrics { id: wordWidth; font.pixelSize: 14; font.family: S.DS.fontMain }
    TextMetrics { id: keyWidth; font.pixelSize: 13; font.family: S.DS.fontMain }
    property real needed: 200
    function open(x, y, list) {
        menu.items = list.filter(i => !!i);
        let w = 0;
        for (const it of menu.items) {
            wordWidth.text = it.label; keyWidth.text = it.key || "";
            w = Math.max(w, wordWidth.advanceWidth + keyWidth.advanceWidth + 32 + 20 + 16);
        }
        menu.needed = Math.max(200, Math.min(380, Math.ceil(w)));
        menu.at = 0;
        panel.x = Math.max(8, Math.min(x, menu.width - panel.width - 8));
        panel.y = Math.max(8, Math.min(y, menu.height - panel.height - 8));
        menu.visible = true;
        appear.restart();
        panel.forceActiveFocus();
    }
    function close() { if (!menu.visible) return; menu.visible = false; menu.closed(); }
    function pick(i) {
        const it = menu.items[i];
        if (!it) return;
        menu.close();
        it.run();
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onPressed: menu.close()
    }

    ParallelAnimation {
        id: appear
        Anim { target: panel; property: "opacity"; from: 0; to: 1; type: Anim.FastEffects }
        Anim { target: panel; property: "scale"; from: 0.94; to: 1; type: Anim.FastSpatial }
    }

    Item {
        id: panel
        transformOrigin: Item.TopLeft
        width: menu.needed
        height: col.implicitHeight + 12
        Keys.onEscapePressed: menu.close()
        Keys.onUpPressed: menu.at = (menu.at - 1 + menu.items.length) % menu.items.length
        Keys.onDownPressed: menu.at = (menu.at + 1) % menu.items.length
        Keys.onReturnPressed: menu.pick(menu.at)
        Keys.onEnterPressed: menu.pick(menu.at)

        S.MaterialSurface {
            anchors.fill: parent
            role: 3
            radius: S.DS.rGroup
            fillColor: S.DS.bgElevated
            edgeColor: "transparent"
            shadowStrength: 0.35
        }

        Column {
            id: col
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6 }
            Repeater {
                model: menu.items
                delegate: Item {
                    id: entry
                    required property var modelData
                    required property int index
                    width: col.width
                    height: 32 + (modelData.line ? 8 : 0)
                    Rectangle {
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                        height: 32
                        radius: S.DS.rControl
                        color: menu.at === entry.index ? S.DS.washActive : "transparent"
                        Behavior on color { ColorAnimation { duration: 80 } }
                        S.TText {
                            id: label
                            anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                            text: entry.modelData.label
                            role: "row"
                            size: 14
                            wght: menu.at === entry.index ? 500 : 450
                            ink: "main"
                        }
                        S.TText {
                            id: key
                            anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                            text: entry.modelData.key || ""
                            role: "meta"
                            size: 13
                            tabular: true
                            ink: "meta"
                        }
                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: menu.at = entry.index
                            onClicked: menu.pick(entry.index)
                        }
                    }
                }
            }
        }
    }
}
