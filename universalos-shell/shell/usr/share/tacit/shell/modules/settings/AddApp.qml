import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.common.functions
import qs.modules.stratum as S
import qs.services

/**
 * "Add a shortcut for an app": the row that ends the first group, and opened: a search of the installed apps, one line
 * of help, then the apps that match. Picking one hands it to the page, which takes its keys in a row of its own.
 */
ColumnLayout {
    id: add
    property bool open: false
    property string query: ""
    signal opened()
    signal closed()
    signal queryEdited(string q)
    signal picked(var app)
    spacing: 0

    readonly property var taken: Shortcuts.apps.map(a => a.name)
    readonly property var matching: {
        const q = add.query.trim().toLowerCase();
        const inName = e => e.name.toLowerCase().includes(q);
        return Array.from(DesktopEntries.applications.values)
            .filter(e => !e.noDisplay && !e.runInTerminal && e.command.length > 0 && !add.taken.includes(e.name)
                && (inName(e) || [e.genericName ?? "", ...(e.keywords ?? [])].some(w => w.toLowerCase().includes(q))))
            .sort((a, b) => (inName(b) - inName(a)) || a.name.localeCompare(b.name));
    }
    readonly property var found: add.matching.slice(0, 8)
    onOpenChanged: if (open) search.forceActiveFocus()

    Item {
        id: closedRow
        visible: !add.open
        Layout.fillWidth: true
        implicitHeight: 46
        activeFocusOnTab: visible
        readonly property bool keyboardFocus: closedRow.activeFocus && S.DS.keyboardNavActive
        Keys.onReturnPressed: add.opened()
        Keys.onEnterPressed: add.opened()
        Keys.onSpacePressed: add.opened()
        Rectangle {
            anchors.fill: parent
            anchors.leftMargin: -10
            anchors.rightMargin: -10
            radius: S.DS.rControl
            color: headArea.containsMouse ? S.DS.washHover : "transparent"
            Behavior on color { ColorAnimation { duration: 100 } }
        }
        S.TFocusRing { shown: closedRow.keyboardFocus; corner: S.DS.rControl }
        S.TGlyph { x: 4; anchors.verticalCenter: parent.verticalCenter; text: "add"; size: 18; ink: "meta" }
        S.TText {
            x: 34
            anchors.verticalCenter: parent.verticalCenter
            text: "Add a shortcut for an app"
            role: "row"
            size: 14.5
            wght: 450
            ink: "main"
        }
        MouseArea {
            id: headArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onPressed: S.DS.markPointer()
            onClicked: add.opened()
        }
    }

    Item {
        visible: add.open
        Layout.fillWidth: true
        implicitHeight: 48
        S.TGlyph { x: 4; anchors.verticalCenter: parent.verticalCenter; text: "add"; size: 18; ink: "meta" }
        Rectangle {
            x: 32
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(300, Math.max(180, parent.width - 40))
            height: 36
            radius: S.DS.rControl
            color: S.DS.washWell
            border.width: search.activeFocus ? 1.5 : 0
            border.color: search.activeFocus ? Qt.alpha(S.DS.accent, 0.55) : "transparent"
            TextInput {
                id: search
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                verticalAlignment: TextInput.AlignVCenter
                renderType: Text.NativeRendering
                font.pixelSize: 15
                font.family: S.DS.fontMain
                font.hintingPreference: Font.PreferNoHinting
                color: S.DS.inkMain
                selectionColor: ColorUtils.transparentize(S.DS.accent, 0.65)
                selectedTextColor: S.DS.inkMain
                clip: true
                text: add.query
                onTextEdited: add.queryEdited(search.text)
                Keys.onEscapePressed: add.closed()
                Keys.onReturnPressed: if (add.found.length > 0) add.picked(add.appOf(add.found[0]))
                Keys.onEnterPressed: if (add.found.length > 0) add.picked(add.appOf(add.found[0]))
                Keys.onDownPressed: list.itemAt(0)?.forceActiveFocus()
                S.TText {
                    visible: search.text.length === 0
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Search your apps"
                    role: "row"
                    size: 14.5
                    ink: "meta"
                }
            }
            S.TFocusRing { shown: search.activeFocus; corner: S.DS.rControl }
        }
    }
    S.TText {
        visible: add.open
        Layout.leftMargin: 34
        Layout.topMargin: 2
        Layout.bottomMargin: 6
        text: add.found.length === 0 ? "No app has that name."
            : add.matching.length > add.found.length ? "Pick the app, then press the keys that open it. Type to find more."
            : "Pick the app, then press the keys that open it."
        role: "meta"
        size: 13
        ink: "meta"
    }
    function appOf(e) {
        const icon = e.icon ?? "";
        return { name: e.name, run: Shortcuts.quote(e.command), icon, iconSource: icon !== "" ? Quickshell.iconPath(icon, true) : "" };
    }
    Repeater {
        id: list
        model: add.open ? add.found : []
        Item {
            id: line
            required property var modelData
            required property int index
            Layout.fillWidth: true
            implicitHeight: 44
            activeFocusOnTab: true
            Keys.onReturnPressed: add.picked(add.appOf(line.modelData))
            Keys.onEnterPressed: add.picked(add.appOf(line.modelData))
            Keys.onSpacePressed: add.picked(add.appOf(line.modelData))
            Keys.onEscapePressed: add.closed()
            Keys.onUpPressed: line.index === 0 ? search.forceActiveFocus() : line.nextItemInFocusChain(false).forceActiveFocus()
            Keys.onDownPressed: line.nextItemInFocusChain(true).forceActiveFocus()
            Rectangle {
                anchors.fill: parent
                anchors.leftMargin: -10
                anchors.rightMargin: -10
                radius: S.DS.rControl
                color: lineArea.containsMouse ? S.DS.washHover : "transparent"
                Behavior on color { ColorAnimation { duration: 100 } }
            }
            S.TFocusRing { shown: line.activeFocus; corner: S.DS.rControl }
            S.TGlyph {
                visible: !line.modelData.icon || Quickshell.iconPath(line.modelData.icon, true) === ""
                x: 4
                anchors.verticalCenter: parent.verticalCenter
                text: "apps"
                size: 18
                ink: "meta"
            }
            Image {
                x: 4
                anchors.verticalCenter: parent.verticalCenter
                width: 18
                height: 18
                sourceSize: Qt.size(36, 36)
                source: line.modelData.icon ? Quickshell.iconPath(line.modelData.icon, true) : ""
            }
            S.TText {
                x: 34
                anchors.verticalCenter: parent.verticalCenter
                text: line.modelData.name
                role: "row"
                size: 14.5
                wght: 450
                ink: "main"
            }
            MouseArea {
                id: lineArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onPressed: S.DS.markPointer()
                onClicked: add.picked(add.appOf(line.modelData))
            }
        }
    }
}
