import QtQuick
import qs.modules.common
import qs.modules.stratum as S
import qs.services

/**
 * One shortcut in the list: its mark, what it does, "Changed" when modified, its keys at the right.
 * Clicking selects it; selected rows show their actions underneath. Taking new keys, clash recovery,
 * and Undo all happen inline in Stratum Arena styling.
 */
FocusScope {
    id: r
    property string glyph: ""
    property string iconSource: ""
    property string name: ""
    property var keys: []
    property string mode: ""
    property string held: ""
    property bool changed: false
    property bool canChange: true
    property bool canReset: false
    property string resetWords: "Back to Tacit's keys"
    property string hint: "Press the new keys"
    property string clashText: ""
    property string takeText: ""
    property string takeNote: ""
    property string noticeText: ""
    signal selectedBy()
    signal change()
    signal reset()
    signal capturedKeys(string combo, string held)
    signal capturedHeld(string held)
    signal cancelled()
    signal takeIt()
    signal chooseOther()
    signal undone()
    signal moved(int by)

    readonly property real indent: 34
    readonly property bool capturing: mode === "listening" || mode === "clash"
    readonly property bool hasTake: takeText.length > 0
    readonly property bool strip: (mode === "selected" && (canChange || canReset)) || mode === "clash"
    readonly property real stripH: strip ? extra.height + 8 : 0
    readonly property real slotH: mode === "done" ? 56 : 0
    implicitHeight: row.height + stripH + slotH
    height: implicitHeight

    function listen() { capture.forceActiveFocus(); }
    function focusRow() { row.forceActiveFocus(); }

    Item {
        id: row
        width: parent.width
        height: 46
        activeFocusOnTab: !r.capturing
        readonly property bool keyboardFocus: row.activeFocus && S.DS.keyboardNavActive
        Keys.onReturnPressed: if (r.canChange) { if (r.mode !== "selected") r.selectedBy(); r.change(); }
        Keys.onEnterPressed: if (r.canChange) { if (r.mode !== "selected") r.selectedBy(); r.change(); }
        Keys.onSpacePressed: r.selectedBy()
        Keys.onUpPressed: r.moved(-1)
        Keys.onDownPressed: r.moved(1)
        onActiveFocusChanged: if (activeFocus && r.mode === "") r.selectedBy()

        Rectangle {
            anchors.fill: parent
            anchors.leftMargin: -10
            anchors.rightMargin: -10
            radius: S.DS.rControl
            color: r.mode !== "" ? S.DS.washActive : area.containsMouse ? S.DS.washHover : "transparent"
            Behavior on color { ColorAnimation { duration: 100 } }
        }
        S.TFocusRing { shown: row.keyboardFocus; corner: S.DS.rControl }
        MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onPressed: S.DS.markPointer()
            onClicked: { row.forceActiveFocus(); r.selectedBy(); }
        }
        S.TGlyph {
            visible: r.glyph.length > 0
            x: 4
            anchors.verticalCenter: parent.verticalCenter
            text: r.glyph
            size: 18
            ink: r.mode !== "" ? "main" : "meta"
        }
        Image {
            visible: r.glyph.length === 0 && r.iconSource.length > 0
            x: 4
            anchors.verticalCenter: parent.verticalCenter
            width: 18
            height: 18
            sourceSize: Qt.size(36, 36)
            source: r.iconSource
        }
        Row {
            x: r.indent
            anchors.verticalCenter: parent.verticalCenter
            spacing: 10
            S.TText {
                text: r.name
                role: "row"
                size: 14.5
                wght: r.mode !== "" ? 520 : 450
                ink: "main"
            }
            S.TText {
                visible: r.changed
                text: "Changed"
                role: "meta"
                size: 13
                ink: "meta"
            }
        }
        KeyCombos {
            visible: !r.capturing
            anchors.right: parent.right
            anchors.rightMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            list: r.keys
        }
    }

    FocusScope {
        id: capture
        visible: r.capturing
        anchors.right: parent.right
        anchors.rightMargin: 4
        y: (row.height - height) / 2
        width: Math.min(270, Math.max(190, parent.width * 0.48))
        height: 34
        Keys.onPressed: event => {
            event.accepted = true;
            if (r.mode === "clash") { if (event.key === Qt.Key_Escape) r.chooseOther(); return; }
            const bare = !(event.modifiers & (Qt.MetaModifier | Qt.ControlModifier | Qt.AltModifier | Qt.ShiftModifier));
            if (event.key === Qt.Key_Escape && bare) { r.cancelled(); return; }
            const key = Shortcuts.keyName(event.key, event.nativeScanCode, event.modifiers);
            let mods = Shortcuts.modsOf(event.modifiers);
            if (event.key === Qt.Key_Meta && !mods.includes("Super")) mods = ["Super", mods].filter(x => x !== "").join("+");
            if (key === "" && [Qt.Key_Meta, Qt.Key_Shift, Qt.Key_Control, Qt.Key_Alt, Qt.Key_AltGr].includes(event.key)) { r.capturedHeld(mods); return; }
            r.capturedKeys(key === "" ? "" : mods === "" ? key : `${mods}+${key}`, mods);
        }
        Keys.onReleased: event => { if (r.mode === "listening") r.capturedHeld(Shortcuts.modsOf(event.modifiers)); }
        Rectangle {
            anchors.fill: parent
            radius: S.DS.rControl
            color: S.DS.washWell
            border.width: 1.5
            border.color: r.mode === "clash" ? S.DS.risk : S.DS.accent
            S.TText {
                visible: r.held === ""
                x: 10
                anchors.verticalCenter: parent.verticalCenter
                text: r.mode === "clash" ? "" : r.hint
                role: "row"
                size: 13.5
                ink: "meta"
            }
            KeyCaps {
                visible: r.held !== ""
                x: 6
                anchors.verticalCenter: parent.verticalCenter
                combo: r.held
                ink: S.DS.inkMain
            }
            S.TText {
                anchors.right: parent.right
                anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                text: "Esc cancels"
                role: "meta"
                size: 12.5
                ink: "meta"
            }
        }
    }

    Column {
        id: extra
        visible: r.strip
        y: row.height + 2
        x: r.indent - 12
        spacing: 4
        Row {
            visible: r.mode === "selected"
            KeyWord { visible: r.canChange; text: "Change the keys"; onActivated: r.change() }
            KeyWord { visible: r.canReset; text: r.resetWords; onActivated: r.reset() }
        }
        S.TText {
            visible: r.mode === "clash"
            leftPadding: 12
            text: r.clashText
            role: "row"
            size: 13.5
            ink: "risk"
        }
        Row {
            visible: r.mode === "clash" && r.hasTake
            leftPadding: 12
            spacing: 10
            S.TButton {
                id: take
                text: r.takeText
                variant: "primary"
                compact: true
                onClicked: r.takeIt()
            }
            S.TText {
                anchors.verticalCenter: take.verticalCenter
                text: r.takeNote
                role: "meta"
                size: 13
                ink: "meta"
            }
        }
        KeyWord { visible: r.mode === "clash"; text: "Choose other keys"; onActivated: r.chooseOther() }
    }

    Item {
        id: slot
        visible: r.mode === "done"
        y: row.height
        width: parent.width
        height: r.slotH
        S.MaterialSurface {
            id: bubble
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 6
            height: 44
            width: undoRow.implicitWidth + 24
            role: 3
            radius: S.DS.rGroup
            fillColor: S.DS.bgElevated
            edgeColor: "transparent"
            Row {
                id: undoRow
                anchors.centerIn: parent
                spacing: 12
                S.TText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: r.noticeText
                    role: "row"
                    size: 13.5
                    ink: "main"
                }
                S.TButton {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Undo"
                    variant: "primary"
                    compact: true
                    onClicked: r.undone()
                }
            }
        }
    }
}
