import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S

/**
 * User-owned Assistant Memory page — pure Tacit borderless open list grammar:
 * - Borderless PageHeader (72 px), no subtitle under title.
 * - Open borderless note rows with Stratum switches and plain word actions (Edit / Remove).
 * - Inline add/edit, per-note pause, master Use in tasks switch, Undo on delete, Copy all.
 */
ColumnLayout {
    id: page

    property var model: null
    signal taskSelected(string sourceTitle)

    property string editingId: ""
    property string editingKey: ""
    property string editingText: ""
    property bool adding: false
    property string searchQuery: ""
    property bool exportedFlash: false

    readonly property var exampleNotes: [
        "Never delete installers — move them into a folder instead",
        "Keep replies short, plain, and free of technical jargon",
        "Keep receipts grouped by year inside Documents"
    ]
    readonly property var filteredMemory: {
        const list = page.model?.memory ?? [];
        const q = page.searchQuery.trim().toLowerCase();
        if (!q.length) return list;
        return list.filter(m => {
            const v = String(m?.value ?? m?.text ?? "").toLowerCase();
            const s = String(m?.source ?? "").toLowerCase();
            return v.includes(q) || s.includes(q);
        });
    }

    Timer { id: exportFlashTimer; interval: 1800; onTriggered: page.exportedFlash = false }

    spacing: 0

    function startEdit(item) {
        page.adding = false;
        page.editingId = item.id ?? "";
        page.editingKey = item.key ?? "";
        page.editingText = item.value ?? item.text ?? "";
    }
    function cancelEdit() {
        page.editingId = "";
        page.editingKey = "";
        page.editingText = "";
    }
    function commitEdit() {
        if (!page.model || !page.editingText.trim().length) return;
        if (page.model.saveMemory(page.editingId, page.editingKey, page.editingText))
            page.cancelEdit();
    }

    // ── Borderless Tacit Stratum PageHeader (no hairlines, no subtitle) ──
    Item {
        Layout.fillWidth: true
        implicitHeight: Tacit.height.header

        RowLayout {
            anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 28; rightMargin: 28 }
            height: Tacit.height.header
            spacing: 20

            S.TText {
                text: "Memory"
                role: "display"
                size: Tacit.size.headline
                wght: 580
                ink: "main"
            }

            Item { Layout.fillWidth: true }

            // Bare quiet search when notes exceed 3
            Row {
                visible: (page.model?.memory ?? []).length > 3
                Layout.alignment: Qt.AlignVCenter
                spacing: 6
                S.TGlyph { anchors.verticalCenter: parent.verticalCenter; text: "search"; size: 17; ink: "meta" }
                TextInput {
                    id: memSearchField
                    anchors.verticalCenter: parent.verticalCenter
                    width: 150
                    text: page.searchQuery
                    onTextChanged: page.searchQuery = text
                    renderType: Text.NativeRendering
                    font.family: S.DS.fontMain
                    font.pixelSize: 14
                    font.hintingPreference: Font.PreferNoHinting
                    color: S.DS.inkMain
                    selectionColor: S.DS.washActive
                    clip: true
                    S.TText {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: memSearchField.text.length === 0
                        text: "Search notes"
                        role: "row"
                        size: 14
                        ink: "meta"
                    }
                }
            }

            // Master "Use in tasks" Stratum borderless switch
            Row {
                readonly property bool on: page.model?.memoryEnabled ?? true
                Layout.alignment: Qt.AlignVCenter
                spacing: 10

                S.TText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: parent.on ? "Use in tasks" : "Paused"
                    role: "row"
                    size: 14
                    ink: parent.on ? "sec" : "meta"
                }

                S.TSwitch {
                    anchors.verticalCenter: parent.verticalCenter
                    checked: parent.on
                    accessibleLabel: "Use memory in tasks"
                    onToggled: val => { if (page.model) page.model.setMemoryEnabled(val); }
                }
            }

            // Plain word Copy all action
            S.TButton {
                visible: (page.model?.memory ?? []).length > 0
                Layout.alignment: Qt.AlignVCenter
                text: page.exportedFlash ? "Copied" : "Copy all"
                variant: "word"
                onClicked: {
                    if (!page.model) return;
                    const exported = page.model.exportMemoryText();
                    if (exported.length > 0) {
                        Quickshell.clipboardText = exported;
                        page.exportedFlash = true;
                        exportFlashTimer.restart();
                        page.model.notice(`Copied ${(page.model.memory ?? []).length} note${(page.model.memory ?? []).length === 1 ? "" : "s"} to clipboard.`);
                    }
                }
            }

            // Primary borderless Stratum button
            S.TButton {
                Layout.alignment: Qt.AlignVCenter
                text: page.adding ? "Cancel" : "Add a note"
                variant: page.adding ? "word" : "primary"
                onClicked: {
                    page.cancelEdit();
                    page.adding = !page.adding;
                    if (page.adding) addField.forceActiveFocus();
                }
            }
        }
    }

    // ── Open content area directly on window ground (flush with PageHeader margins) ──
    ColumnLayout {
        Layout.fillWidth: true
        Layout.leftMargin: 28
        Layout.rightMargin: 28
        Layout.topMargin: 16
        spacing: 16

        // Paused state line (open, zero box)
        S.TText {
            visible: !(page.model?.memoryEnabled ?? true)
            Layout.fillWidth: true
            text: "Memory is paused. Your notes stay on this computer and won't be used until you turn this back on."
            wrapMode: Text.Wrap
            role: "row"
            size: 14
            ink: "sec"
        }

        // Inline Undo row after removing a note (open line + word action)
        RowLayout {
            visible: !!page.model?.deletedMemoryUndo
            Layout.fillWidth: true
            spacing: 12
            S.TText {
                Layout.fillWidth: true
                text: `Removed "${page.model?.deletedMemoryUndo?.item?.value ?? page.model?.deletedMemoryUndo?.item?.text ?? ""}"`
                elide: Text.ElideRight
                role: "row"
                size: 14
                ink: "sec"
            }
            S.TText {
                text: "Undo"
                role: "row"
                size: 14
                wght: 540
                ink: undoMa.containsMouse ? "main" : "accent"
                MouseArea {
                    id: undoMa
                    anchors { fill: parent; margins: -6 }
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: if (page.model) page.model.undoDeleteMemory()
                }
            }
        }

        // Inline add field (borderless tonal well + focus ring + word Cancel + primary Save)
        ColumnLayout {
            visible: page.adding
            Layout.fillWidth: true
            spacing: 12

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: Math.max(44, addField.implicitHeight + 16)
                radius: S.DS.rCard
                color: addField.activeFocus ? S.DS.washSubtle : S.DS.washWell
                Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                S.TFocusRing { shown: addField.activeFocus; corner: S.DS.rCard }

                TextField {
                    id: addField
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 14; rightMargin: 14 }
                    placeholderText: "For example: Keep receipts sorted by year in Documents"
                    font.family: S.DS.fontMain
                    color: S.DS.inkMain
                    placeholderTextColor: S.DS.inkMeta
                    font.pixelSize: 15
                    padding: 0
                    background: Rectangle { color: "transparent" }
                    Keys.onReturnPressed: saveAddBtn.clicked()
                    Keys.onEscapePressed: { page.adding = false; addField.text = ""; }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                Item { Layout.fillWidth: true }
                S.TButton {
                    text: "Cancel"
                    variant: "word"
                    onClicked: { page.adding = false; addField.text = ""; }
                }
                S.TButton {
                    id: saveAddBtn
                    text: "Save"
                    variant: "primary"
                    onClicked: {
                        if (page.model && page.model.saveMemory("", "", addField.text)) {
                            addField.text = "";
                            page.adding = false;
                        }
                    }
                }
            }
        }

        // Empty state: one calm sentence + open clickable example rows (no box, no illustration)
        ColumnLayout {
            visible: (page.model?.memory ?? []).length === 0 && !page.adding
            Layout.fillWidth: true
            spacing: 14

            S.TText {
                Layout.fillWidth: true
                text: "Nothing remembered yet. Notes stay on this computer only and guide your Assistant across tasks."
                wrapMode: Text.Wrap
                role: "row"
                size: 15
                ink: "sec"
            }

            S.TText {
                Layout.topMargin: 4
                text: "Examples"
                role: "meta"
                size: 13
                wght: 540
                ink: "meta"
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4
                Repeater {
                    model: page.exampleNotes
                    delegate: Item {
                        id: exRow
                        required property string modelData
                        Layout.fillWidth: true
                        implicitHeight: 44

                        Rectangle {
                            anchors { fill: parent; leftMargin: -12; rightMargin: -12 }
                            radius: S.DS.rCard
                            color: exMa.containsMouse ? S.DS.washHover : "transparent"
                            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                        }

                        RowLayout {
                            anchors.fill: parent
                            spacing: 12
                            S.TText {
                                Layout.fillWidth: true
                                text: exRow.modelData
                                role: "row"
                                size: 15
                                ink: exMa.containsMouse ? "main" : "sec"
                                elide: Text.ElideRight
                            }
                            S.TText {
                                text: "Add"
                                role: "row"
                                size: 14
                                ink: exMa.containsMouse ? "main" : "meta"
                            }
                        }

                        MouseArea {
                            id: exMa
                            anchors { fill: parent; leftMargin: -12; rightMargin: -12 }
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: if (page.model) page.model.saveMemory("", "", exRow.modelData)
                        }
                    }
                }
            }
        }

        // Open borderless Memory rows directly on window ground
        ColumnLayout {
            visible: (page.model?.memory ?? []).length > 0
            Layout.fillWidth: true
            spacing: 4

            S.TText {
                visible: page.filteredMemory.length === 0 && page.searchQuery.trim().length > 0
                text: `No notes matching "${page.searchQuery.trim()}".`
                role: "row"
                size: 14
                ink: "meta"
            }

            Repeater {
                model: page.filteredMemory
                delegate: Item {
                    id: row
                    required property var modelData
                    required property int index
                    readonly property bool editing: page.editingId === (row.modelData?.id ?? "")
                    readonly property bool noteEnabled: row.modelData?.enabled !== false
                    readonly property bool activeInTasks: (page.model?.memoryEnabled ?? true) && row.noteEnabled
                    readonly property bool fromTask: {
                        const s = String(row.modelData?.source ?? "user").trim();
                        return s.length > 0 && s !== "user";
                    }
                    readonly property string sourceLabel: !row.noteEnabled
                        ? `Paused  ·  ${row.fromTask ? `From ${String(row.modelData?.source ?? "")}` : "Added by you"}`
                        : (row.fromTask ? `From ${String(row.modelData?.source ?? "")}` : "Added by you")
                    onEditingChanged: if (row.editing) editField.forceActiveFocus()

                    Layout.fillWidth: true
                    implicitHeight: rowCol.implicitHeight + 22

                    Rectangle {
                        anchors { fill: parent; leftMargin: -12; rightMargin: -12 }
                        radius: S.DS.rCard
                        color: row.editing ? S.DS.washActive
                             : rowHover.hovered ? S.DS.washHover
                             : "transparent"
                        Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                    }
                    HoverHandler { id: rowHover }

                    ColumnLayout {
                        id: rowCol
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                        spacing: 8

                        RowLayout {
                            visible: !row.editing
                            Layout.fillWidth: true
                            spacing: 14

                            // Per-note borderless Stratum switch
                            S.TSwitch {
                                id: noteSwitch
                                Layout.alignment: Qt.AlignVCenter
                                checked: row.noteEnabled
                                enabled: page.model?.memoryEnabled ?? true
                                accessibleLabel: row.noteEnabled ? "Pause this note" : "Resume this note"
                                onToggled: if (page.model) page.model.toggleMemoryItem(row.modelData)
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                S.TText {
                                    Layout.fillWidth: true
                                    text: row.modelData?.value ?? row.modelData?.text ?? ""
                                    textFormat: Text.PlainText
                                    wrapMode: Text.Wrap
                                    lineHeight: 1.2
                                    role: "row"
                                    size: 15
                                    ink: row.activeInTasks ? "main" : "meta"
                                }
                                S.TText {
                                    text: row.sourceLabel
                                    role: "meta"
                                    size: 13
                                    ink: row.fromTask && srcMa.containsMouse ? "main" : "meta"
                                    MouseArea {
                                        id: srcMa
                                        anchors { fill: parent; margins: -4 }
                                        enabled: row.fromTask
                                        hoverEnabled: true
                                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                        onClicked: page.taskSelected(String(row.modelData?.source ?? ""))
                                    }
                                }
                            }

                            // Plain word actions (no pill boxes, no icons)
                            Row {
                                Layout.alignment: Qt.AlignVCenter
                                spacing: 16

                                S.TText {
                                    text: "Edit"
                                    role: "row"
                                    size: 14
                                    ink: editMa.containsMouse ? "main" : "sec"
                                    MouseArea {
                                        id: editMa
                                        anchors { fill: parent; margins: -6 }
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: page.startEdit(row.modelData)
                                    }
                                }

                                S.TText {
                                    text: "Remove"
                                    role: "row"
                                    size: 14
                                    ink: remMa.containsMouse ? "risk" : "meta"
                                    MouseArea {
                                        id: remMa
                                        anchors { fill: parent; margins: -6 }
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: if (page.model) page.model.deleteMemory(row.modelData.id)
                                    }
                                }
                            }
                        }

                        ColumnLayout {
                            visible: row.editing
                            Layout.fillWidth: true
                            spacing: 10
                            TextField {
                                id: editField
                                Layout.fillWidth: true
                                text: page.editingText
                                onTextEdited: page.editingText = text
                                font.family: S.DS.fontMain
                                color: S.DS.inkMain
                                font.pixelSize: 15
                                padding: 0
                                background: Rectangle { color: "transparent" }
                                Keys.onReturnPressed: page.commitEdit()
                                Keys.onEscapePressed: page.cancelEdit()
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12
                                Item { Layout.fillWidth: true }
                                S.TButton {
                                    text: "Cancel"
                                    variant: "word"
                                    onClicked: page.cancelEdit()
                                }
                                S.TButton { text: "Save"; variant: "primary"; onClicked: page.commitEdit() }
                            }
                        }
                    }
                }
            }
        }
    }
}
