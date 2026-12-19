import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import qs.modules.common
import qs.modules.stratum as S

// Stratum FolderOpening: a new session opens grounded in its folder, newest files first;
// clicking any file attaches it cleanly to your message.
Item {
    id: opening
    property string folder: ""
    property string name: ""
    signal picked(string path)
    signal folderEntered(string path)
    implicitHeight: col.implicitHeight

    property var entries: []
    function refreshEntries() {
        const n = Math.min(list.count, 6);
        const out = [];
        for (let i = 0; i < n; i++) {
            out.push({
                path: list.get(i, "filePath") ?? "",
                name: list.get(i, "fileName") ?? "",
                dir: list.get(i, "fileIsDir") === true,
                suffix: list.get(i, "fileSuffix") ?? "",
                changed: list.get(i, "fileModified")
            });
        }
        opening.entries = out;
    }

    FolderListModel {
        id: list
        folder: opening.folder.length ? "file://" + opening.folder.split("/").map(encodeURIComponent).join("/") : ""
        showDirs: true
        showFiles: true
        showHidden: false
        showDotAndDotDot: false
        sortField: FolderListModel.Time
        onCountChanged: opening.refreshEntries()
        onStatusChanged: if (list.status === FolderListModel.Ready) opening.refreshEntries()
        onFolderChanged: opening.entries = []
    }
    Connections {
        target: list
        ignoreUnknownSignals: true
        function onModelReset() { opening.refreshEntries(); }
        function onRowsInserted() { opening.refreshEntries(); }
        function onRowsRemoved() { opening.refreshEntries(); }
        function onRowsMoved() { opening.refreshEntries(); }
        function onDataChanged() { opening.refreshEntries(); }
    }
    function glyphOf(dir, suffix) {
        if (dir) return "folder";
        return ["jpg", "jpeg", "png", "heic", "webp", "gif", "tif", "tiff"].includes(String(suffix).toLowerCase()) ? "image" : "description";
    }

    Column {
        id: col
        width: parent.width
        spacing: 2

        S.TText {
            width: parent.width
            text: opening.name
            elide: Text.ElideRight
            role: "display"
            size: 28
            wght: 560
            ink: "main"
        }
        S.TText {
            topPadding: 4
            bottomPadding: 14
            text: list.status !== FolderListModel.Ready ? "" : list.count === 0 ? "Nothing in this folder yet"
                : "Recent files · click a file to attach or a folder to open"
            role: "meta"
            size: 13
            ink: "meta"
        }

        Repeater {
            model: opening.entries
            delegate: Item {
                id: entry
                required property int index
                required property var modelData
                readonly property string path: entry.modelData.path
                readonly property bool dir: entry.modelData.dir
                readonly property var changed: entry.modelData.changed
                width: col.width
                height: 36

                Rectangle {
                    anchors { fill: parent; leftMargin: -8; rightMargin: -8 }
                    radius: S.DS.rControl
                    color: area.containsMouse ? S.DS.washHover : "transparent"
                    Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                }

                S.TGlyph {
                    id: glyph
                    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                    text: opening.glyphOf(entry.dir, entry.modelData.suffix)
                    filled: entry.dir
                    size: 17
                    ink: entry.dir ? "accent" : "sec"
                }
                S.TText {
                    anchors { left: glyph.right; leftMargin: 10; right: age.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
                    text: entry.modelData.name
                    elide: Text.ElideMiddle
                    role: "row"
                    size: 14
                    wght: 460
                    ink: area.containsMouse ? "main" : "sec"
                }
                S.TText {
                    id: age
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    text: entry.changed ? Voice.age(entry.changed.getTime()) : ""
                    role: "meta"
                    size: 13
                    tabular: true
                    ink: "meta"
                }
                MouseArea {
                    id: area
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: entry.dir ? opening.folderEntered(entry.path) : opening.picked(entry.path)
                }
                S.TTooltip { text: entry.dir ? "Switch to this folder" : "Attach to message"; hovered: area.containsMouse; below: true }
            }
        }

        Item { visible: list.count > 6; width: 1; height: 10 }
        S.TButton {
            visible: list.count > 6
            text: `Show all ${list.count} in Files`
            icon: "folder_open"
            variant: "word"
            compact: true
            onClicked: Quickshell.execDetached(["qs", "-p", Directories.shellFile, "ipc", "call", "files", "reveal", opening.folder])
        }
    }
}
