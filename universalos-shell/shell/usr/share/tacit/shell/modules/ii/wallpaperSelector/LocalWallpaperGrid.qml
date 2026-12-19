import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io


Item {
    id: root

    signal wallpaperSelected(string path)
    property real cellWidth: grid.cellWidth
    property real cellHeight: grid.cellHeight

    function moveSelection(delta) { grid.moveSelection(delta) }
    function activateCurrent() { grid.activateCurrent() }

    property int columns: Config.options.wallpaperSelector.columns || 4
    property real previewCellAspectRatio: 4 / 3

    Process {
        id: deleteProc
        property string filePath: ""
        function deleteFile(path) {
            filePath = path;
            command = ["gio", "trash", path];
            running = true;
        }
        onExited: (exitCode) => {
            if (exitCode === 0) return;
            // No gio, or a folder on a filesystem with no trash. The tile used to stay put with
            // the console as the only place that said why.
            Quickshell.execDetached(["notify-send",
                Translation.tr("Could not move it to the trash"),
                deleteProc.filePath, "-a", "Wallpaper switcher"
            ]);
        }
    }

    // ─── Context menu ───
    Item {
        id: contextMenu
        // A child of the grid's content, so it rides with the tile it belongs to. Positioned in
        // root coordinates it stayed where the tile had been and ended up over another picture.
        parent: grid.contentItem
        visible: false
        z: 3

        property string targetPath: ""
        property real targetX: 0
        property real targetY: 0
        property real targetWidth: grid.cellWidth
        property real targetHeight: grid.cellHeight

        x: targetX
        y: targetY
        width: targetWidth
        height: targetHeight

        S.MaterialSurface {
            anchors.fill: parent
            anchors.margins: 8
            radius: S.DS.rCard
            role: 2
            fillColor: Qt.alpha(S.DS.bgElevated, 0.90)
            edgeColor: S.DS.hairlineSoft
        }
        Row {
            anchors.centerIn: parent
            spacing: 10
            S.TButton {
                variant: "subtle"
                pill: true
                text: Translation.tr("Keep")
                onClicked: contextMenu.visible = false
            }
            // Risk ink action — never a thick filled red box
            S.TButton {
                variant: "risk"
                pill: true
                text: Translation.tr("Trash")
                onClicked: {
                    contextMenu.visible = false
                    deleteProc.deleteFile(contextMenu.targetPath)
                }
            }
        }
    }

    // ─── Progress bars ───
    StyledIndeterminateProgressBar {
        id: indeterminateProgressBar
        visible: Wallpapers.thumbnailGenerationRunning && value == 0
        anchors {
            bottom: grid.top
            left: parent.left
            right: parent.right
            leftMargin: 4
            rightMargin: 4
        }
    }

    StyledProgressBar {
        visible: Wallpapers.thumbnailGenerationRunning && value > 0
        value: Wallpapers.thumbnailGenerationProgress
        anchors.fill: indeterminateProgressBar
    }

    // ─── Grid ───
    GridView {
        id: grid
        anchors.fill: parent
        visible: Wallpapers.folderModel.count > 0

        readonly property int columns: root.columns
        readonly property int rows: Math.max(1, Math.ceil(count / columns))
        property int currentIndex: 0

        cellWidth: width / root.columns
        cellHeight: cellWidth / root.previewCellAspectRatio
        interactive: true
        clip: true
        keyNavigationWraps: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: StyledScrollBar {}

        function moveSelection(delta) {
            if (!grid.model || grid.model.count === 0) return;
            currentIndex = Math.max(0, Math.min(grid.model.count - 1, currentIndex + delta));
            positionViewAtIndex(currentIndex, GridView.Contain);
            const filePath = grid.model.get(currentIndex, "filePath");
            const isDir = grid.model.get(currentIndex, "fileIsDir");
            if (!isDir && filePath && Config.options.background.enableWallpaperPreview) Wallpapers.startPreview(filePath);
        }

        function activateCurrent() {
            if (!grid.model || grid.model.count === 0) return;
            const filePath = grid.model.get(currentIndex, "filePath");
            root.wallpaperSelected(filePath);
        }

        model: grid.visible ? Wallpapers.folderModel : null
        onModelChanged: { currentIndex = 0; Wallpapers.stopPreview(); contextMenu.visible = false; }

        delegate: WallpaperDirectoryItem {
            required property var modelData
            required property int index
            fileModelData: modelData
            width: grid.cellWidth
            height: grid.cellHeight
            colBackground: (index === grid?.currentIndex || containsMouse)
                ? S.DS.washActive
                : (fileModelData.filePath === Config.options.background.wallpaperPath)
                    ? S.DS.washSubtle
                    : "transparent"
            colText: (index === grid.currentIndex || containsMouse || fileModelData.filePath === Config.options.background.wallpaperPath)
                ? S.DS.inkMain
                : S.DS.inkSec

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.RightButton
                z: 2
                onClicked: event => {
                    if (event.button === Qt.RightButton) {
                        var pos = mapToItem(contextMenu.parent, 0, 0)
                        contextMenu.targetX = pos.x
                        contextMenu.targetY = pos.y
                        contextMenu.targetPath = modelData.filePath
                        contextMenu.visible = true
                    }
                }
            }

            onEntered: grid.currentIndex = index
            onPreviewRequested: {
                grid.currentIndex = index;
                if (!fileModelData.fileIsDir && Config.options.background.enableWallpaperPreview) Wallpapers.startPreview(fileModelData.filePath);
            }
            onActivated: root.wallpaperSelected(fileModelData.filePath)
        }
    }
}
