import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.services
import qs
import qs.modules.stratum as S
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland

Scope {
    id: root

    LazyLoader {
        active: GlobalStates.dropShelfOpen

        PanelWindow {
            id: shelfRoot
            screen: GlobalStates.dropShelfScreen ?? Quickshell.screens[0]
            visible: true
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "quickshell:dropshelf"
            color: "transparent"

            // x and y are the shelf's screen's own; the panel is kept 20 px inside every edge of it
            anchors { top: true; left: true }
            margins {
                left: Math.max(20, Math.min(GlobalStates.dropShelfX - implicitWidth / 2, (shelfRoot.screen?.width ?? 0) - implicitWidth - 20))
                top: Math.max(20, Math.min(GlobalStates.dropShelfY - implicitHeight - 30, (shelfRoot.screen?.height ?? 0) - implicitHeight - 20))
            }

            implicitWidth: 360
            implicitHeight: contentColumn.implicitHeight + 24

            // Click away to close, through the grab every other click-opened surface uses, and Escape
            // through the notch's compositor shortcut (the notification centre listens to the same one).
            Component.onCompleted: GlobalFocusGrab.addDismissable(shelfRoot)
            Component.onDestruction: GlobalFocusGrab.removeDismissable(shelfRoot)
            Connections {
                target: GlobalFocusGrab
                function onDismissed() {
                    DropShelf.hide();
                }
            }
            Connections {
                target: IslandController
                function onCollapseExpansion() {
                    DropShelf.hide();
                }
            }

            DropArea {
                anchors.fill: parent
                keys: ["text/uri-list"]

                onEntered: (drag) => {
                    drag.accepted = drag.hasUrls
                }

                onDropped: (drop) => {
                    if (!drop.hasUrls) {
                        drop.accepted = false
                        return
                    }
                    DropShelf.addItems(drop.urls)
                    drop.accept()
                }
            }

            StyledRectangularShadow {
                target: shelfBg
            }

            Item {
                id: shelfBg
                readonly property real radius: S.DS.rWindow
                anchors.fill: parent

                S.MaterialSurface {
                    anchors.fill: parent
                    radius: shelfBg.radius
                    role: 2
                    fillColor: Qt.alpha(S.DS.bgElevated, 0.94)
                    edgeColor: S.DS.hairlineSoft
                }

                ColumnLayout {
                    id: contentColumn
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 10

                    Carousel {
                        id: shelfCarousel
                        Layout.fillWidth: true
                        Layout.preferredHeight: 140
                        showCurrentIndicator: false
                        // the list's own flick would take a tile's drag
                        dragEnabled: false
                        model: DropShelf.items
                        largeItemWidthRatio: 0.42
                        mediumItemWidthRatio: 0.28
                        smallItemWidthRatio: 0.12

                        delegate: Loader {
                            id: shelfItemLoader
                            property string entryPath: modelData
                            property real fixedWidth: parent?.fixedWidth ?? width
                            property real fixedHeight: parent?.fixedHeight ?? height
                            sourceComponent: /\.(png|jpe?g|webp|bmp|gif)$/i.test(shelfItemLoader.entryPath)
                                ? imageDelegate
                                : fileDelegate

                            Component {
                                id: imageDelegate
                                Item {
                                    anchors.fill: parent
                                    StyledImage {
                                        id: shelfImg
                                        anchors.fill: parent
                                        source: FileUtils.fileUrl(shelfItemLoader.entryPath)
                                        fillMode: Image.PreserveAspectCrop
                                        cache: true
                                        asynchronous: true
                                        sourceSize.width: shelfItemLoader.fixedWidth * 1.5
                                        sourceSize.height: shelfItemLoader.fixedHeight * 1.5

                                        Drag.active: dragArea.drag.active
                                        Drag.dragType: Drag.Automatic
                                        Drag.mimeData: { "text/uri-list": FileUtils.fileUrl(shelfItemLoader.entryPath) }
                                        Drag.supportedActions: Qt.CopyAction

                                        MouseArea {
                                            id: dragArea
                                            anchors.fill: parent
                                            drag.target: parent
                                            cursorShape: Qt.OpenHandCursor
                                            onPressed: parent.grabToImage(() => {})
                                            onReleased: {
                                                if (parent.Drag.active) {
                                                    parent.Drag.drop()
                                                }
                                                parent.x = 0
                                                parent.y = 0
                                            }
                                        }
                                    }
                                }
                            }

                            Component {
                                id: fileDelegate
                                Item {
                                    anchors.fill: parent
                                    Item {
                                        id: fileBg
                                        anchors.fill: parent

                                        S.MaterialSurface {
                                            anchors.fill: parent
                                            radius: S.DS.rCard
                                            role: 1
                                            fillColor: S.DS.washSubtle
                                            edgeColor: S.DS.hairlineSoft
                                        }

                                        Drag.active: fileDragArea.drag.active
                                        Drag.dragType: Drag.Automatic
                                        Drag.mimeData: { "text/uri-list": FileUtils.fileUrl(shelfItemLoader.entryPath) }
                                        Drag.supportedActions: Qt.CopyAction

                                        ColumnLayout {
                                            anchors.centerIn: parent
                                            spacing: 4
                                            S.TGlyph {
                                                Layout.alignment: Qt.AlignHCenter
                                                text: shelfItemLoader.entryPath.endsWith("/") ? "folder" : "draft"
                                                size: 28
                                                ink: "sec"
                                            }
                                            S.TText {
                                                Layout.alignment: Qt.AlignHCenter
                                                Layout.maximumWidth: 90
                                                elide: Text.ElideMiddle
                                                text: shelfItemLoader.entryPath.replace(/\/$/, "").split("/").pop()
                                                role: "meta"
                                                size: 13
                                                ink: "main"
                                            }
                                        }

                                        MouseArea {
                                            id: fileDragArea
                                            anchors.fill: parent
                                            drag.target: parent
                                            cursorShape: Qt.OpenHandCursor
                                            onReleased: {
                                                if (parent.Drag.active) {
                                                    parent.Drag.drop()
                                                }
                                                parent.x = 0
                                                parent.y = 0
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    S.TText {
                        Layout.alignment: Qt.AlignHCenter
                        text: DropShelf.items.length === 0 ? Translation.tr("Drop files here")
                            : DropShelf.items.length === 1 ? Translation.tr("1 item")
                            : Translation.tr("%1 items").arg(DropShelf.items.length)
                        role: "row"
                        size: 14
                        tabular: true
                        ink: "sec"
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: 2
                        spacing: 8

                        S.TButton {
                            Layout.fillWidth: true
                            variant: "primary"
                            pill: true
                            text: Translation.tr("Copy")
                            enabled: DropShelf.items.length > 0
                            onClicked: DropShelf.copyAll()
                        }

                        S.TButton {
                            Layout.fillWidth: true
                            variant: "subtle"
                            pill: true
                            text: Translation.tr("Clear")
                            enabled: DropShelf.items.length > 0
                            onClicked: DropShelf.clear()
                        }

                        S.TButton {
                            Layout.fillWidth: true
                            variant: "word"
                            pill: true
                            text: Translation.tr("Close")
                            onClicked: DropShelf.hide()
                        }
                    }
                }
            }
        }
    }
}
