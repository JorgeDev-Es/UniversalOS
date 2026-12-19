pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.stratum as S

/**
 * Stratum Screenshot Notch card (shown immediately when a screenshot is captured):
 * Live draggable G2 squircle thumbnail, pixel dimensions + folder, and 1-click Ask / Edit / Show
 * actions on the unified Matugen obsidian notch ground. Clicking the thumbnail opens it in Viewer;
 * dragging hands the PNG file directly to any window or conversation.
 */
Item {
    id: root

    property string file: IslandController.lastScreenshotPath
    property Item dragProxy: null
    property bool draggingOut: false
    signal close()
    signal acted()

    implicitWidth: 560
    implicitHeight: 92

    readonly property string folderPath: root.file.replace(/\/[^\/]*$/, "")
    readonly property string folderName: {
        const name = root.folderPath.replace(/^.*\//, "");
        return name.length > 0 ? name : "Screenshots";
    }
    readonly property bool isSavedFile: root.file.length > 0 && !root.file.startsWith(Directories.screenshotTemp + "/")
    readonly property string dimsText: shotMetaImg.implicitWidth > 0 && shotMetaImg.implicitHeight > 0
        ? `${shotMetaImg.implicitWidth}×${shotMetaImg.implicitHeight}`
        : ""

    function focusInput() {
    }

    function openEditor() {
        root.acted();
        const tool = Config.options.regionSelector.annotation.useSatty ? "satty" : "swappy";
        const fileQ = StringUtils.shellSingleQuoteEscape(root.file);
        const viewerOpen = StringUtils.shellSingleQuoteEscape(`${Directories.tacitBin}/viewer-open`);
        Quickshell.execDetached(["bash", "-c",
            `if command -v ${tool} >/dev/null 2>&1; then ${tool} -f '${fileQ}'; `
            + `elif [ -x '${viewerOpen}' ]; then '${viewerOpen}' '${fileQ}'; `
            + `else xdg-open '${fileQ}'; fi`]);
        root.close();
    }

    function askAboutShot() {
        root.acted();
        if (root.file.length > 0)
            IslandController.openAsk("capture", [Claude.fileChip(root.file)], "");
        else
            IslandController.openAsk("capture", [], "");
    }

    function openInAssistant() {
        root.acted();
        if (root.file.length > 0)
            Claude.hand("assistantAttach", JSON.stringify([root.file]), root.folderPath);
        else
            Claude.hand("show");
        root.close();
    }

    function revealShot() {
        root.acted();
        if (root.isSavedFile)
            Files.reveal(root.file);
        else if (root.file.length > 0)
            Things.open(root.file);
        root.close();
    }

    function keyPressed(event) {
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.revealShot();
            event.accepted = true;
        } else if (event.key === Qt.Key_A && (event.modifiers & Qt.ShiftModifier)) {
            root.openInAssistant();
            event.accepted = true;
        } else if (event.key === Qt.Key_A) {
            root.askAboutShot();
            event.accepted = true;
        } else if (event.key === Qt.Key_E) {
            root.openEditor();
            event.accepted = true;
        }
    }

    // Hidden lightweight probe to read real PNG dimensions without shelling out.
    Image {
        id: shotMetaImg
        visible: false
        asynchronous: true
        cache: false
        source: root.file.length > 0 ? FileUtils.fileUrl(root.file) : ""
    }

    Item {
        x: 16
        y: 10
        width: parent.width - 32
        height: 72

        // Live draggable G2 squircle thumbnail
        Item {
            id: thumbBox
            y: 2
            width: 118
            height: 68

            S.MediaSquircle {
                id: shotThumb
                anchors.fill: parent
                radius: S.DS.rCard
                rimAlpha: 0.16
                fallbackColor: S.DS.washTray
                sourceUrl: root.file.length > 0 ? FileUtils.fileUrl(root.file) : ""
            }

            S.TGlyph {
                anchors.centerIn: parent
                visible: !shotThumb.ready
                text: "screenshot_monitor"
                size: 22
                ink: "meta"
            }

            // Subtle corner camera/capture badge over the preview
            Item {
                visible: shotThumb.ready
                x: 6
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 6
                width: 22
                height: 22

                S.MaterialSurface {
                    anchors.fill: parent
                    radius: S.DS.rPill
                    role: 1
                    fillColor: Qt.rgba(0.06, 0.06, 0.07, 0.72)
                    edgeColor: S.DS.hairlineSoft
                }

                S.TGlyph {
                    anchors.centerIn: parent
                    text: "screenshot_monitor"
                    size: 13
                    ink: "main"
                }
            }

            MouseArea {
                id: thumbArea
                anchors.fill: parent
                drag.target: root.dragProxy && root.file.length > 0 ? parent : null
                cursorShape: Qt.OpenHandCursor
                onPressed: if (root.dragProxy) parent.grabToImage(result => root.dragProxy.Drag.imageSource = result.url)
                onReleased: {
                    if (root.dragProxy && root.dragProxy.Drag.active)
                        root.dragProxy.Drag.drop();
                    parent.x = 0;
                    parent.y = 2;
                }
                onClicked: {
                    root.acted();
                    if (root.file.length > 0)
                        Things.open(root.file);
                    root.close();
                }
                drag.onActiveChanged: {
                    root.draggingOut = thumbArea.drag.active;
                    if (!root.dragProxy)
                        return;
                    if (thumbArea.drag.active && root.file.length > 0) {
                        root.acted();
                        root.dragProxy.Drag.mimeData = { "text/uri-list": FileUtils.fileUrl(root.file) };
                        root.dragProxy.Drag.active = true;
                    } else {
                        root.dragProxy.Drag.active = false;
                    }
                }
            }
        }

        // Title + dimensions / folder metadata
        Column {
            anchors.left: thumbBox.right
            anchors.leftMargin: 14
            anchors.right: actionsRow.left
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4

            Row {
                spacing: 6
                S.TGlyph {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "check_circle"
                    size: 15
                    ink: "accent"
                }
                S.TText {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.verticalCenterOffset: opticalDy
                    opticalCenter: true
                    text: "Screenshot copied"
                    size: 15
                    scalable: false
                    wght: 560
                    ink: "main"
                }
            }

            S.TText {
                width: parent.width
                text: (root.dimsText.length > 0 ? `${root.dimsText} · ` : "")
                    + (root.isSavedFile ? `in ${root.folderName}` : "on clipboard")
                role: "meta"
                size: 13
                scalable: false
                tabular: true
                wght: 440
                ink: "meta"
                elide: Text.ElideRight
            }
        }

        // One-click Stratum action pills: Ask (Matugen primary CTA), Edit, Show
        Row {
            id: actionsRow
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6

            S.TButton {
                variant: "primary"
                compact: true
                pill: true
                scalable: false
                icon: "diamond"
                text: "Ask"
                onClicked: root.askAboutShot()
            }

            S.TButton {
                variant: "subtle"
                compact: true
                pill: true
                scalable: false
                text: "Edit"
                onClicked: root.openEditor()
            }

            S.TButton {
                visible: root.isSavedFile
                variant: "word"
                compact: true
                pill: true
                scalable: false
                text: "Show"
                onClicked: root.revealShot()
            }
        }
    }
}
