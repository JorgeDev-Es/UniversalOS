import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.modules.stratum as S

// User-owned Assistant Memory place backed 100% by agent-host SQLite memory_list / memory_set / memory_delete.
// Preserves pause state and scope on edit, clears drafts strictly on host ack, shows honest loading/offline states,
// never traps active search filters on 4->3 deletion, and shares store-owned 6s Undo expiry.
Item {
    id: root

    property var store: null
    property bool compactColumns: false

    property string searchQuery: ""
    property string editingId: ""
    property string editingText: ""
    property string editingScope: "global"
    property bool editingEnabled: true
    property string newNoteText: ""
    property string newNoteScope: "global"
    property bool _pendingAddAck: false
    property bool _pendingEditAck: false

    readonly property var rawItems: (root.store && Array.isArray(root.store.memoryItems)) ? root.store.memoryItems : []
    readonly property bool isConnected: Boolean(root.store && root.store.connected)
    readonly property bool isLoaded: Boolean(root.store && root.store.memoryLoaded)
    readonly property string loadError: (root.store && root.store.memoryError) ? String(root.store.memoryError) : ""
    readonly property string statusNote: (root.store && root.store.memoryStatusNote) ? String(root.store.memoryStatusNote) : ""
    readonly property string effectiveStatusNote: root.statusNote.length > 0
        ? root.statusNote
        : ((root.store && root.store.actionHint) ? String(root.store.actionHint).trim() : "")
    readonly property bool hasUndo: Boolean(root.store && root.store.deletedMemoryUndo && root.store.deletedMemoryUndo.item)
    readonly property var filteredItems: {
        const list = root.rawItems;
        const q = root.searchQuery.trim().toLowerCase();
        if (q.length === 0)
            return list;
        return list.filter(it => {
            const val = String(it?.value ?? it?.text ?? "").toLowerCase();
            const key = String(it?.key ?? "").toLowerCase();
            const sc = String(it?.scope ?? "").toLowerCase();
            return val.indexOf(q) >= 0 || key.indexOf(q) >= 0 || sc.indexOf(q) >= 0;
        });
    }

    ListModel { id: filteredMemModel }

    function _syncFilteredMemModel() {
        const src = Array.isArray(root.filteredItems) ? root.filteredItems : [];
        const keepIds = {};
        const idxById = {};
        for (let i = 0; i < filteredMemModel.count; i++)
            idxById[String(filteredMemModel.get(i).itemId ?? "")] = i;
        for (let i = 0; i < src.length; i++) {
            const it = src[i] || {};
            const iid = String(it.id ?? ("mem_" + i));
            keepIds[iid] = true;
            const entry = {
                itemId: iid,
                itemText: String(it.value ?? it.text ?? ""),
                itemScope: String(it.scope ?? "global") || "global",
                itemEnabled: it.enabled !== false,
                itemKey: String(it.key ?? "")
            };
            const existing = idxById[iid];
            if (existing !== undefined && existing >= 0 && existing < filteredMemModel.count) {
                const cur = filteredMemModel.get(existing);
                for (const k in entry) {
                    if (k !== "itemId" && cur[k] !== entry[k])
                        filteredMemModel.setProperty(existing, k, entry[k]);
                }
            } else {
                idxById[iid] = filteredMemModel.count;
                filteredMemModel.append(entry);
            }
        }
        for (let i = filteredMemModel.count - 1; i >= 0; i--) {
            if (!keepIds[String(filteredMemModel.get(i).itemId ?? "")])
                filteredMemModel.remove(i, 1);
        }
    }

    onFilteredItemsChanged: _syncFilteredMemModel()
    readonly property var scopeOptions: [
        { id: "global", label: "Always" },
        { id: "writing", label: "Writing" },
        { id: "downloads", label: "Files" },
        { id: "tables", label: "Tables" }
    ]

    function scopeLabel(id) {
        const s = String(id ?? "global").trim().toLowerCase();
        if (s === "writing") return "Writing";
        if (s === "downloads" || s === "files") return "Files";
        if (s === "tables") return "Tables";
        return "Always";
    }

    function nextScopeId(cur) {
        const opts = root.scopeOptions;
        for (let i = 0; i < opts.length; i++) {
            if (opts[i].id === cur)
                return opts[(i + 1) % opts.length].id;
        }
        return opts[0].id;
    }

    function submitNewNote() {
        const clean = root.newNoteText.trim();
        if (clean.length === 0 || !root.store || typeof root.store.saveMemory !== "function")
            return;
        root._pendingAddAck = true;
        if (!root.store.saveMemory("", "", clean, root.newNoteScope, true))
            root._pendingAddAck = false;
    }

    function beginEdit(item) {
        if (!item)
            return;
        root.editingId = String(item.id ?? "");
        root.editingText = String(item.value ?? item.text ?? "");
        root.editingScope = String(item.scope ?? "global") || "global";
        root.editingEnabled = item.enabled !== false;
        root._pendingEditAck = false;
    }

    function commitEdit() {
        const clean = root.editingText.trim();
        if (clean.length === 0 || root.editingId.length === 0 || !root.store) {
            root.editingId = "";
            return;
        }
        root._pendingEditAck = true;
        if (!root.store.saveMemory(root.editingId, "", clean, root.editingScope, root.editingEnabled))
            root._pendingEditAck = false;
    }

    Connections {
        target: root.store
        ignoreUnknownSignals: true

        function onMemorySaved(savedId) {
            if (root._pendingAddAck) {
                root._pendingAddAck = false;
                root.newNoteText = "";
                newInput.text = "";
            }
            if (root._pendingEditAck && (savedId === root.editingId || root.editingId.length > 0)) {
                root._pendingEditAck = false;
                root.editingId = "";
                root.editingText = "";
            }
        }

        function onMemoryStatusNoteChanged() {
            if (root.store && root.store.memoryStatusNote.length > 0) {
                root._pendingAddAck = false;
                root._pendingEditAck = false;
            }
        }
    }

    Component.onCompleted: {
        _syncFilteredMemModel();
        if (root.store && typeof root.store.loadMemory === "function")
            root.store.loadMemory();
    }

    Flickable {
        id: scroll
        anchors.fill: parent
        contentWidth: width
        contentHeight: contentCol.implicitHeight + 48
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: StyledScrollBar {}

        ColumnLayout {
            id: contentCol
            width: Math.min(780, Math.max(240, scroll.width - 8))
            x: Math.max(4, Math.round((scroll.width - width) * 0.5))
            y: root.compactColumns ? 16 : 24
            spacing: 24

            ColumnLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 12
                Layout.rightMargin: 12
                spacing: 10

                S.TText {
                    Layout.fillWidth: true
                    text: "Notes you keep here guide how Assistant writes, organizes files, and answers your questions. You can edit, pause, or remove any note at any time."
                    textFormat: Text.PlainText
                    role: "meta"
                    size: 13
                    wght: 450
                    ink: "meta"
                    wrapMode: Text.WordWrap
                }

                // Add a new memory note
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: addRow.implicitHeight + 14
                    radius: S.DS.rCard
                    color: newInput.activeFocus ? S.DS.washSubtle : S.DS.washTray
                    Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.IBeamCursor
                        onPressed: S.DS.markPointer()
                        onClicked: newInput.forceActiveFocus()
                    }

                    RowLayout {
                        id: addRow
                        anchors {
                            left: parent.left
                            right: parent.right
                            verticalCenter: parent.verticalCenter
                            leftMargin: 12
                            rightMargin: 8
                        }
                        spacing: 8

                        TextInput {
                            id: newInput
                            Layout.fillWidth: true
                            renderType: Text.NativeRendering
                            font.hintingPreference: Font.PreferNoHinting
                            font.family: S.DS.fontMain
                            font.pixelSize: Math.max(13, Math.round(14 * S.DS.fontScale))
                            color: S.DS.inkMain
                            selectionColor: Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.28)
                            selectedTextColor: S.DS.inkMain
                            selectByMouse: true
                            clip: true
                            onTextChanged: root.newNoteText = text
                            Keys.onReturnPressed: root.submitNewNote()
                            Keys.onEnterPressed: root.submitNewNote()
                            Keys.onEscapePressed: event => {
                                if (newInput.text.length > 0) {
                                    newInput.text = "";
                                } else {
                                    newInput.focus = false;
                                }
                                event.accepted = true;
                            }

                            MouseArea {
                                anchors.fill: parent
                                acceptedButtons: Qt.NoButton
                                hoverEnabled: true
                                cursorShape: Qt.IBeamCursor
                            }

                            S.TText {
                                anchors { left: parent.left; leftMargin: 1; verticalCenter: parent.verticalCenter }
                                visible: newInput.text.length === 0
                                text: "Add a preference or note to remember…"
                                role: "meta"
                                size: 13
                                ink: "faint"
                            }
                        }

                        S.TButton {
                            variant: "word"
                            compact: true
                            text: root.scopeLabel(root.newNoteScope)
                            tooltip: "Cycle when this note applies"
                            onClicked: root.newNoteScope = root.nextScopeId(root.newNoteScope)
                        }

                        S.TButton {
                            variant: "primary"
                            compact: true
                            text: "Remember"
                            enabled: root.newNoteText.trim().length > 0 && root.isConnected && !root._pendingAddAck
                            onClicked: root.submitNewNote()
                        }
                    }
                }
            }

            // Honest notice banner (e.g., secret blocked, redacted, action hints, or offline error)
            Rectangle {
                visible: root.effectiveStatusNote.length > 0
                Layout.fillWidth: true
                Layout.leftMargin: 12
                Layout.rightMargin: 12
                Layout.preferredHeight: noteRow.implicitHeight + 14
                radius: S.DS.rThumb
                color: Qt.alpha(S.DS.attention, 0.12)

                RowLayout {
                    id: noteRow
                    anchors {
                        left: parent.left
                        right: parent.right
                        verticalCenter: parent.verticalCenter
                        leftMargin: 12
                        rightMargin: 8
                    }
                    spacing: 8

                    S.TGlyph { text: "info"; size: 15; ink: "attention" }
                    S.TText {
                        Layout.fillWidth: true
                        text: root.effectiveStatusNote
                        textFormat: Text.PlainText
                        role: "meta"
                        size: 13
                        ink: "main"
                        wrapMode: Text.WordWrap
                    }
                    S.TButton {
                        variant: "word"
                        compact: true
                        text: "Dismiss"
                        onClicked: {
                            if (root.store) {
                                root.store.memoryStatusNote = "";
                                if ("actionHint" in root.store)
                                    root.store.actionHint = "";
                            }
                        }
                    }
                }
            }

            // Store-owned 6s Undo bar (survives consecutive deletes cleanly)
            Rectangle {
                visible: root.hasUndo
                Layout.fillWidth: true
                Layout.leftMargin: 12
                Layout.rightMargin: 12
                Layout.preferredHeight: undoRow.implicitHeight + 14
                radius: S.DS.rThumb
                color: S.DS.washSubtle

                RowLayout {
                    id: undoRow
                    anchors {
                        left: parent.left
                        right: parent.right
                        verticalCenter: parent.verticalCenter
                        leftMargin: 12
                        rightMargin: 8
                    }
                    spacing: 8

                    S.TText {
                        Layout.fillWidth: true
                        text: "Memory note removed."
                        role: "meta"
                        size: 13
                        ink: "sec"
                    }

                    S.TButton {
                        variant: "elevated"
                        compact: true
                        text: "Undo"
                        onClicked: {
                            if (root.store && typeof root.store.undoDeleteMemory === "function")
                                root.store.undoDeleteMemory();
                        }
                    }
                }
            }

            // Search box (stays visible whenever an active query is typed so 4->3 deletion never traps results)
            Rectangle {
                visible: root.rawItems.length > 3 || root.searchQuery.length > 0
                Layout.fillWidth: true
                Layout.leftMargin: 12
                Layout.rightMargin: 12
                Layout.preferredHeight: 34
                radius: S.DS.rControl
                color: searchInput.activeFocus ? S.DS.washSubtle : S.DS.washTray
                Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.IBeamCursor
                    onPressed: S.DS.markPointer()
                    onClicked: searchInput.forceActiveFocus()
                }

                RowLayout {
                    anchors {
                        left: parent.left
                        right: parent.right
                        verticalCenter: parent.verticalCenter
                        leftMargin: 10
                        rightMargin: 8
                    }
                    spacing: 6

                    S.TGlyph { text: "search"; size: 15; ink: "meta" }
                    TextInput {
                        id: searchInput
                        Layout.fillWidth: true
                        renderType: Text.NativeRendering
                        font.hintingPreference: Font.PreferNoHinting
                        font.family: S.DS.fontMain
                        font.pixelSize: Math.max(13, Math.round(13 * S.DS.fontScale))
                        color: S.DS.inkMain
                        selectionColor: Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.28)
                        selectedTextColor: S.DS.inkMain
                        selectByMouse: true
                        clip: true
                        onTextChanged: root.searchQuery = text
                        Keys.onEscapePressed: event => {
                            if (searchInput.text.length > 0) {
                                searchInput.text = "";
                                event.accepted = true;
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.NoButton
                            hoverEnabled: true
                            cursorShape: Qt.IBeamCursor
                        }

                        S.TText {
                            anchors { left: parent.left; leftMargin: 1; verticalCenter: parent.verticalCenter }
                            visible: searchInput.text.length === 0
                            text: "Search saved notes…"
                            role: "meta"
                            size: 13
                            ink: "faint"
                        }
                    }
                    S.TButton {
                        visible: root.searchQuery.length > 0
                        variant: "word"
                        compact: true
                        icon: "close"
                        tooltip: "Clear search"
                        onClicked: searchInput.text = ""
                    }
                }
            }

            // Saved memory list (keyed ListModel updated in place so background refreshes preserve editInput focus)
            ColumnLayout {
                visible: filteredMemModel.count > 0
                Layout.fillWidth: true
                spacing: 4

                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    spacing: 12

                    S.TText {
                        Layout.fillWidth: true
                        text: root.searchQuery.trim().length > 0 ? "Matching notes" : "Saved notes"
                        role: "meta"
                        size: 13
                        wght: 560
                        ink: "meta"
                    }

                    S.TText {
                        text: String(filteredMemModel.count)
                        role: "meta"
                        size: 13
                        wght: 460
                        ink: "meta"
                        tabular: true
                    }
                }

                ListView {
                    id: memList
                    visible: filteredMemModel.count > 0
                    Layout.fillWidth: true
                    Layout.preferredHeight: contentHeight
                    implicitHeight: contentHeight
                    interactive: false
                    reuseItems: false
                    cacheBuffer: 320
                    boundsBehavior: Flickable.StopAtBounds
                    spacing: 2
                    model: memList.visible ? filteredMemModel : null

                    delegate: Item {
                        id: memRow
                        required property string itemId
                        required property string itemText
                        required property string itemScope
                        required property bool itemEnabled
                        required property string itemKey
                        readonly property bool isEditing: root.editingId === itemId && itemId.length > 0
                        readonly property var itemObj: ({ id: itemId, key: itemKey, value: itemText, scope: itemScope, enabled: itemEnabled })

                        width: ListView.view ? ListView.view.width : contentCol.width
                        implicitHeight: Math.max(46, rowContent.implicitHeight + 16)
                        height: implicitHeight

                        HoverHandler { id: rowHover }

                        Rectangle {
                            anchors.fill: parent
                            radius: S.DS.rControl
                            color: memRow.isEditing ? S.DS.washWell : (rowHover.hovered ? S.DS.washHover : "transparent")
                            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                        }

                    RowLayout {
                        id: rowContent
                        anchors {
                            left: parent.left
                            right: parent.right
                            verticalCenter: parent.verticalCenter
                            leftMargin: 12
                            rightMargin: 8
                        }
                        spacing: 10

                        ColumnLayout {
                            visible: !memRow.isEditing
                            Layout.fillWidth: true
                            spacing: 2

                            S.TText {
                                Layout.fillWidth: true
                                text: memRow.itemText
                                textFormat: Text.PlainText
                                role: "row"
                                size: 14
                                wght: 450
                                ink: memRow.itemEnabled ? "main" : "meta"
                                wrapMode: Text.WordWrap
                            }

                            S.TText {
                                Layout.fillWidth: true
                                text: root.scopeLabel(memRow.itemScope) + (memRow.itemEnabled ? "" : " · Paused")
                                textFormat: Text.PlainText
                                role: "meta"
                                size: 13
                                ink: "meta"
                            }
                        }

                        TextInput {
                            id: editInput
                            visible: memRow.isEditing
                            Layout.fillWidth: true
                            renderType: Text.NativeRendering
                            font.hintingPreference: Font.PreferNoHinting
                            font.family: S.DS.fontMain
                            font.pixelSize: Math.max(13, Math.round(14 * S.DS.fontScale))
                            color: S.DS.inkMain
                            selectionColor: Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.28)
                            selectedTextColor: S.DS.inkMain
                            selectByMouse: true
                            clip: true
                            Component.onCompleted: {
                                if (memRow.isEditing)
                                    editInput.text = root.editingText;
                            }
                            onTextChanged: if (memRow.isEditing) root.editingText = text
                            Keys.onReturnPressed: root.commitEdit()
                            Keys.onEnterPressed: root.commitEdit()
                            Keys.onEscapePressed: event => {
                                root.editingId = "";
                                event.accepted = true;
                            }
                            onVisibleChanged: {
                                if (visible && !editInput.activeFocus) {
                                    editInput.text = root.editingText;
                                    Qt.callLater(() => {
                                        if (memRow.isEditing) {
                                            editInput.forceActiveFocus();
                                            editInput.cursorPosition = editInput.text.length;
                                        }
                                    });
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                acceptedButtons: Qt.NoButton
                                hoverEnabled: true
                                cursorShape: Qt.IBeamCursor
                            }
                        }

                        Row {
                            visible: !memRow.isEditing
                            spacing: 2

                            S.TButton {
                                variant: "word"
                                compact: true
                                enabled: root.isConnected
                                text: memRow.itemEnabled ? "Pause" : "Resume"
                                onClicked: if (root.store) root.store.toggleMemoryEnabled(memRow.itemObj)
                            }

                            S.TButton {
                                variant: "word"
                                compact: true
                                text: "Edit"
                                onClicked: root.beginEdit(memRow.itemObj)
                            }

                            S.TButton {
                                variant: "word"
                                compact: true
                                enabled: root.isConnected
                                text: "Remove"
                                onClicked: if (root.store) root.store.deleteMemory(memRow.itemId)
                            }
                        }

                        Row {
                            visible: memRow.isEditing
                            spacing: 4

                            S.TButton {
                                variant: "word"
                                compact: true
                                text: root.scopeLabel(root.editingScope)
                                tooltip: "Cycle when this note applies"
                                onClicked: root.editingScope = root.nextScopeId(root.editingScope)
                            }

                            S.TButton {
                                variant: "primary"
                                compact: true
                                enabled: root.editingText.trim().length > 0 && root.isConnected && !root._pendingEditAck
                                text: "Save"
                                onClicked: root.commitEdit()
                            }

                            S.TButton {
                                variant: "word"
                                compact: true
                                text: "Cancel"
                                onClicked: root.editingId = ""
                            }
                        }
                    }
                }
                }
            }

            ColumnLayout {
                visible: root.filteredItems.length === 0
                Layout.fillWidth: true
                Layout.topMargin: 28
                spacing: 12

                S.TEmptyState {
                    Layout.fillWidth: true
                    icon: root.loadError.length > 0
                        ? "error_outline"
                        : (!root.isConnected && !root.isLoaded ? "cloud_off" : "psychology")
                    title: root.searchQuery.trim().length > 0
                        ? "No matching notes"
                        : (root.loadError.length > 0
                            ? "Could not load saved memory"
                            : (!root.isConnected && !root.isLoaded
                                ? "Offline — saved notes unavailable"
                                : (!root.isLoaded
                                    ? "Loading saved memory…"
                                    : "No saved memory yet")))
                    message: root.searchQuery.trim().length > 0
                        ? "Try a different keyword or clear the search."
                        : (root.loadError.length > 0
                            ? root.loadError
                            : (!root.isConnected && !root.isLoaded
                                ? "Saved notes will be available once Assistant reconnects."
                                : (!root.isLoaded
                                    ? "Loading your saved preferences."
                                    : "Add a preference above — for example, how you like drafts formatted or where files belong.")))
                }

                S.TButton {
                    visible: root.loadError.length > 0 && root.searchQuery.trim().length === 0
                    Layout.alignment: Qt.AlignHCenter
                    variant: "elevated"
                    compact: true
                    icon: "refresh"
                    text: "Try again"
                    onClicked: if (root.store && typeof root.store.loadMemory === "function") root.store.loadMemory()
                }
            }
        }
    }

    // Zero-VRAM top & bottom 20px scroll-edge gradient strips (solid mode only)
    Rectangle {
        visible: S.DS.glassMode === "solid" && scroll.contentY > 2
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 20
        z: 4
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.alpha(S.DS.baseWarm, 0.96) }
            GradientStop { position: 1.0; color: "transparent" }
        }
    }

    Rectangle {
        visible: S.DS.glassMode === "solid" && (scroll.contentHeight - scroll.contentY - scroll.height) > 2
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: 20
        z: 4
        gradient: Gradient {
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 1.0; color: Qt.alpha(S.DS.baseWarm, 0.96) }
        }
    }
}
