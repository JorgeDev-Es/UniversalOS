import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import qs
import qs.modules.stratum as S

MouseArea {
    id: root

    required property var fileModelData
    property bool isDirectory: fileModelData.fileIsDir
    property bool useThumbnail: Images.isValidImageByName(fileModelData.fileName)
    property alias colBackground: background.color
    property alias colText: wallpaperItemName.color
    property alias radius: background.radius
    property alias margins: background.anchors.margins
    property bool showLabel: true
    property alias padding: wallpaperItemColumnLayout.anchors.margins

    signal activated()
    signal previewRequested()

    margins: Appearance.sizes.wallpaperSelectorItemMargins
    padding: Appearance.sizes.wallpaperSelectorItemPadding
    hoverEnabled: true
    onClicked: {
        if (GlobalStates.wallpaperSelectorTarget === "lockWall" || !Config.options.background.enableWallpaperPreview)
            root.activated()
        else
            root.previewRequested()
    }
    onDoubleClicked: root.activated()

    Rectangle {
        id: background

        anchors.fill: parent
        radius: S.DS.rCard

        ColumnLayout {
            id: wallpaperItemColumnLayout

            anchors.fill: parent
            spacing: 4

            Item {
                id: wallpaperItemImageContainer

                Layout.fillHeight: true
                Layout.fillWidth: true

                Loader {
                    id: thumbnailImageLoader

                    anchors.fill: parent
                    active: root.useThumbnail

                    sourceComponent: Item {
                        anchors.fill: parent

                        ThumbnailImage {
                            id: thumbnailImage
                            anchors.fill: parent
                            visible: false

                            generateThumbnail: false
                            sourcePath: fileModelData.filePath
                            cache: false
                            fillMode: Image.PreserveAspectCrop
                            clip: true
                            sourceSize.width: wallpaperItemColumnLayout.width
                            sourceSize.height: wallpaperItemColumnLayout.height - wallpaperItemColumnLayout.spacing - wallpaperItemName.height

                            Connections {
                                function onThumbnailGenerated(directory) {
                                    if (thumbnailImage.status !== Image.Error)
                                        return;

                                    if (FileUtils.parentDirectory(thumbnailImage.sourcePath) !== FileUtils.trimFileProtocol(directory))
                                        return;

                                    thumbnailImage.source = "";
                                    thumbnailImage.source = thumbnailImage.thumbnailPath;
                                }

                                function onThumbnailGeneratedFile(filePath) {
                                    if (thumbnailImage.status !== Image.Error)
                                        return;

                                    if (Qt.resolvedUrl(thumbnailImage.sourcePath) !== Qt.resolvedUrl(filePath))
                                        return;

                                    thumbnailImage.source = "";
                                    thumbnailImage.source = thumbnailImage.thumbnailPath;
                                }

                                target: Wallpapers
                            }
                        }

                        Rectangle {
                            id: thumbMask
                            anchors.fill: parent
                            radius: S.DS.rThumb
                            visible: false
                            layer.enabled: true
                        }

                        MultiEffect {
                            anchors.fill: parent
                            source: thumbnailImage
                            maskEnabled: true
                            maskSource: thumbMask
                        }
                    }
                }

                Loader {
                    id: iconLoader

                    active: !root.useThumbnail
                    anchors.fill: parent

                    sourceComponent: DirectoryIcon {
                        fileModelData: root.fileModelData
                        sourceSize.width: wallpaperItemColumnLayout.width
                        sourceSize.height: wallpaperItemColumnLayout.height - wallpaperItemColumnLayout.spacing - wallpaperItemName.height
                    }
                }
            }

            S.TText {
                id: wallpaperItemName

                visible: root.showLabel
                Layout.fillWidth: true
                Layout.leftMargin: 8
                Layout.rightMargin: 8
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                role: "meta"
                size: 13
                text: fileModelData.fileName

                Behavior on color {
                    ColorAnimation { duration: S.DS.dur(S.DS.msHover) }
                }
            }
        }

        Behavior on color {
            ColorAnimation { duration: S.DS.dur(S.DS.msHover) }
        }
    }
}
