import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.services
import qs.modules.stratum as S
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

Item {
    id: root

    property string provider: "wallhaven"
    property string resolution: "1080p"
    property string colorGroup: ""
    property int columns: Config.options.wallpaperSelector.columns || 4
    property real previewCellAspectRatio: 4 / 3
    property var hoveredItem: null

    signal wallpaperSelected(string path)
    signal updateThumbnailsRequested()

    readonly property bool unsplashMissingKey:
        root.provider === "unsplash" &&
        (KeyringStorage.keyringData?.apiKeys?.unsplash ?? "").length === 0

    readonly property bool pexelsMissingKey:
        root.provider === "pexels" &&
        (KeyringStorage.keyringData?.apiKeys?.pexels ?? "").length === 0

    readonly property bool missingKey: root.unsplashMissingKey || root.pexelsMissingKey

    onProviderChanged:   { root.hoveredItem = null; _syncAndFetch() }
    onResolutionChanged: _syncAndFetch()
    onColorGroupChanged: { if (root.provider === "naive" || root.provider === "blapples") _syncAndFetch() }

    function _syncAndFetch() {
        if (root.missingKey) return
        OnlineWallpapers.provider   = root.provider
        OnlineWallpapers.resolution = root.resolution
        OnlineWallpapers.colorGroup = root.colorGroup
        OnlineWallpapers.fetch()
    }

    function moveSelection(delta) {
        grid.currentIndex = Math.max(0, Math.min(wallpaperModel.count - 1, grid.currentIndex + delta))
        grid.positionViewAtIndex(grid.currentIndex, GridView.Contain)
    }

    function downloadItem(item, apply) {
        if (!item || downloadProc.running) return
        const url = String(item.full)
        // The url and the id come verbatim out of a provider's JSON, so they are treated as
        // data throughout: refuse anything that is not an https url, keep the id to characters
        // that are safe in a file name, and hand curl its arguments as argv, never as a
        // shell string (a single quote in either used to end up as shell words).
        if (!/^https:\/\//.test(url)) {
            Quickshell.execDetached(["notify-send",
                Translation.tr("Download failed"),
                Translation.tr("Not an https address: %1").arg(url), "-a", "Shell"
            ])
            return
        }
        const urlLower = url.toLowerCase().split("?")[0]
        const ext = urlLower.includes(".png") ? "png"
            : urlLower.includes(".webp") ? "webp"
            : urlLower.includes(".jpeg") ? "jpg"
            : "jpg"
        const safeId = String(item.id).replace(/[^A-Za-z0-9_-]/g, "_")
        const fileName = `${item.provider}-${safeId}.${ext}`
        const picturesPath = Directories.pictures.toString().replace("file://", "")
        const fullPath = `${picturesPath}/Wallpapers/${fileName}`
        downloadProc.filePath = fullPath
        downloadProc.applyAfter = apply
        downloadProc.command = ["bash", "-c",
            'mkdir -p "$(dirname -- "$1")" || exit 1; exec curl -L --silent --fail -o "$1" -- "$2"',
            "wallpaper-download", fullPath, url
        ]
        downloadProc.running = true
    }

    function activateCurrent() {
        const item = wallpaperModel.get(grid.currentIndex)
        root.downloadItem(item, true)
    }

    Component.onCompleted: _syncAndFetch()

    ListModel { id: wallpaperModel }

    Connections {
        target: OnlineWallpapers
        function onFetched() {
            if (!OnlineWallpapers.appending) {
                wallpaperModel.clear()
                root.hoveredItem = null
            }
            const startIndex = wallpaperModel.count
            for (const item of OnlineWallpapers.results.slice(startIndex)) {
                wallpaperModel.append(item)
            }
        }
        function onFetchError(message) {
            console.log("[OnlineWallpaperGrid] Error:", message)
        }
    }

    Process {
        id: downloadProc
        property string filePath: ""
        property bool applyAfter: false

        stdout: SplitParser {
            onRead: data => console.log("[download]", data)
        }

        onExited: (exitCode) => {
            if (exitCode === 0) {
                if (applyAfter) root.wallpaperSelected(filePath)
                Wallpapers.setDirectory(Wallpapers.effectiveDirectory)
                Qt.callLater(() => root.updateThumbnailsRequested())
                Quickshell.execDetached(["notify-send",
                    applyAfter ? Translation.tr("Wallpaper applied") : Translation.tr("Download complete"),
                    filePath, "-a", "Shell"
                ])
            } else {
                Quickshell.execDetached(["notify-send",
                    Translation.tr("Download failed"), filePath, "-a", "Shell"
                ])
            }
        }
    }

    // Missing key
    Item {
        anchors.fill: parent
        visible: root.missingKey

        ColumnLayout {
            anchors.centerIn: parent
            spacing: 12

            S.TGlyph {
                Layout.alignment: Qt.AlignHCenter
                text: "key_off"
                size: 40
                ink: "sec"
            }

            S.TText {
                Layout.alignment: Qt.AlignHCenter
                horizontalAlignment: Text.AlignHCenter
                text: root.unsplashMissingKey
                    ? Translation.tr("Unsplash API key not set")
                    : Translation.tr("Pexels API key not set")
                role: "section"
                size: 16
                wght: 540
                ink: "main"
            }

            S.TText {
                Layout.alignment: Qt.AlignHCenter
                horizontalAlignment: Text.AlignHCenter
                text: root.unsplashMissingKey
                    ? Translation.tr("Open the launcher and run:\n/unsplash YOUR_API_KEY")
                    : Translation.tr("Open the launcher and run:\n/pexels YOUR_API_KEY")
                role: "row"
                size: 14
                ink: "sec"
            }

            S.TText {
                Layout.alignment: Qt.AlignHCenter
                horizontalAlignment: Text.AlignHCenter
                text: root.unsplashMissingKey
                    ? Translation.tr("Get your free key at unsplash.com/developers")
                    : Translation.tr("Get your free key at pexels.com/api")
                role: "meta"
                size: 13
                ink: "meta"
            }
        }
    }

    // Loading
    StyledIndeterminateProgressBar {
        visible: OnlineWallpapers.loading
        anchors {
            top: parent.top
            left: parent.left
            right: parent.right
            leftMargin: 4
            rightMargin: 4
        }
    }

    // Grid online
    Item {
        id: gridContainer
        anchors.fill: parent
        visible: !root.missingKey

        GridView {
            id: grid
            anchors.fill: parent
            visible: wallpaperModel.count > 0

            property int currentIndex: 0

            cellWidth: width / root.columns
            cellHeight: cellWidth / root.previewCellAspectRatio
            interactive: true
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            model: grid.visible ? wallpaperModel : null

            delegate: Item {
                id: delegateItem
                required property var model
                required property int index

                width: grid.cellWidth
                height: grid.cellHeight

                Item {
                    id: thumbBox
                    anchors.fill: parent
                    anchors.margins: Appearance.sizes.wallpaperSelectorItemMargins

                    Rectangle {
                        anchors.fill: parent
                        radius: S.DS.rCard
                        color: S.DS.washWell
                    }

                    Image {
                        id: thumb
                        anchors.fill: parent
                        visible: false
                        source: delegateItem.model.thumb
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: true
                    }

                    Rectangle {
                        id: thumbMask
                        anchors.fill: parent
                        radius: S.DS.rCard
                        visible: false
                        layer.enabled: true
                    }

                    MultiEffect {
                        anchors.fill: parent
                        source: thumb
                        maskEnabled: true
                        maskSource: thumbMask
                    }

                    S.TGlyph {
                        anchors.centerIn: parent
                        visible: thumb.status !== Image.Ready
                        text: "image"
                        size: 28
                        ink: "meta"
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: S.DS.rCard
                        color: delegateItem.index === grid.currentIndex ? S.DS.washHover : "transparent"
                        border.width: 1
                        border.color: delegateItem.index === grid.currentIndex ? Qt.alpha(S.DS.accent, 0.72) : S.DS.hairlineSoft
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onEntered: {
                        grid.currentIndex = delegateItem.index
                        root.hoveredItem = delegateItem.model
                        root.forceActiveFocus()
                    }
                    onExited: {
                        if (root.hoveredItem === delegateItem.model)
                            root.hoveredItem = null
                    }
                    onClicked: event => {
                        root.downloadItem(delegateItem.model, event.button === Qt.LeftButton)
                    }
                }

                RowLayout {
                    id: hoverActions
                    anchors {
                        bottom: thumbBox.bottom
                        right: thumbBox.right
                        margins: 6
                    }
                    z: 10
                    spacing: 4

                    S.TButton {
                        variant: "subtle"
                        pill: true
                        compact: true
                        icon: "download"
                        tooltip: Translation.tr("Download")
                        onClicked: root.downloadItem(delegateItem.model, false)
                    }

                    S.TButton {
                        variant: "subtle"
                        pill: true
                        compact: true
                        icon: "wallpaper"
                        tooltip: Translation.tr("Download and Set as Wallpaper")
                        onClicked: root.downloadItem(delegateItem.model, true)
                    }
                }
            }

            onContentYChanged: {
                if (!OnlineWallpapers.loading
                    && contentY + height >= contentHeight - cellHeight * 1.5) {
                    OnlineWallpapers.nextPage()
                }
            }
        }

        // Empty state
        ColumnLayout {
            anchors.centerIn: parent
            visible: wallpaperModel.count === 0 && !OnlineWallpapers.loading
            spacing: 12

            S.TGlyph {
                Layout.alignment: Qt.AlignHCenter
                text: "cloud_off"
                size: 40
                ink: "meta"
            }

            S.TText {
                Layout.alignment: Qt.AlignHCenter
                horizontalAlignment: Text.AlignHCenter
                text: Translation.tr("No results — try fetching again")
                role: "row"
                size: 14
                ink: "sec"
            }

            S.TButton {
                Layout.alignment: Qt.AlignHCenter
                variant: "subtle"
                pill: true
                icon: "refresh"
                text: Translation.tr("Retry")
                onClicked: OnlineWallpapers.fetch()
            }
        }
    }
}
