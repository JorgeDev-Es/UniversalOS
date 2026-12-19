import QtQuick
import Quickshell
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.tacit
import qs.modules.stratum as S
import Tacit.Kit as K

/**
 * Arena Pinax Gallery View: framed hero photo above a crisp single-pass G2 MediaSquircle thumbnail strip.
 * Defaults to the first item when no cursor is set yet so opening Gallery never shows a blank stage.
 */
Item {
    id: gallery

    property var model                    // the window's folder model
    property int cursor: -1
    property var selectedMap: ({})
    property bool keysShown: false        // the keyboard's focus ring is showing
    property var shown: name => true      // the window's filter
    signal picked(int index, var mouse)
    signal opened(int index)
    signal contextRequested(int index, real x, real y)

    readonly property int activeIndex: !!gallery.model && gallery.model.count > 0
        ? (gallery.cursor >= 0 && gallery.cursor < gallery.model.count ? gallery.cursor : 0) : -1
    readonly property bool has: gallery.activeIndex >= 0
    readonly property string path: gallery.has ? gallery.model.get(gallery.activeIndex, "filePath") : ""
    readonly property bool isDir: gallery.has && gallery.model.get(gallery.activeIndex, "fileIsDir")
    readonly property var thing: gallery.path.length > 0 ? Things.describe(gallery.path + (gallery.isDir ? "/" : "")) : null
    readonly property bool picture: !!gallery.thing && gallery.thing.kind === "image"
    readonly property bool video: !!gallery.thing && gallery.thing.kind === "video"
    function kindWord(k) {
        return ({ folder: "Folder", image: "Picture", video: "Video", audio: "Audio", pdf: "PDF", doc: "Document",
                  archive: "Archive", code: "Code", text: "Text" })[k] ?? "File";
    }
    readonly property string facts: {
        if (!gallery.has)
            return "";
        const parts = [gallery.kindWord(gallery.thing?.kind ?? "")];
        if (!gallery.isDir)
            parts.push(Voice.size(gallery.model.get(gallery.activeIndex, "fileSize")));
        parts.push(Voice.age(gallery.model.get(gallery.activeIndex, "fileModified").getTime()));
        return Voice.facts(parts);
    }
    Timer {
        id: posTimer
        property int mode: ListView.Contain
        interval: 0
        onTriggered: if (gallery.activeIndex >= 0 && gallery.activeIndex < strip.count) strip.positionViewAtIndex(gallery.activeIndex, posTimer.mode)
    }
    onCursorChanged: if (gallery.cursor >= 0) { posTimer.mode = ListView.Contain; posTimer.restart(); }
    onVisibleChanged: if (visible && gallery.activeIndex >= 0) { posTimer.mode = ListView.Center; posTimer.restart(); }

    // Hero Stage (Arena framed MediaSquircle with 10px corners & subtle rim)
    Item {
        id: stage
        anchors { left: parent.left; right: parent.right; top: parent.top; bottom: caption.top; topMargin: 12; bottomMargin: 14; leftMargin: 28; rightMargin: 28 }

        Image {
            id: bigProbe
            visible: false
            source: gallery.picture ? FileUtils.fileUrl(gallery.path) : ""
            asynchronous: true
            cache: false
            autoTransform: true
            sourceSize.width: 1600
            sourceSize.height: 1600
        }

        readonly property real imgAspect: bigProbe.implicitWidth > 0 && bigProbe.implicitHeight > 0
            ? (bigProbe.implicitWidth / bigProbe.implicitHeight) : (16.0 / 9.0)
        readonly property real fitW: Math.min(stage.width, stage.height * imgAspect)
        readonly property real fitH: fitW / imgAspect

        S.MediaSquircle {
            id: bigFrame
            anchors.centerIn: parent
            width: Math.max(120, Math.round(stage.fitW))
            height: Math.max(80, Math.round(stage.fitH))
            visible: gallery.picture && bigProbe.status === Image.Ready
            sourceUrl: gallery.picture ? FileUtils.fileUrl(gallery.path) : ""
            radius: 10
            rimAlpha: 0.14
        }

        Loader {
            id: videoPoster
            anchors.fill: parent
            active: gallery.video
            visible: active && item !== null && item.status === Image.Ready
            sourceComponent: ThumbnailImage {
                sourcePath: gallery.path
                sourceSize.width: 1024
                sourceSize.height: 1024
                fillMode: Image.PreserveAspectFit
                smooth: true
            }
        }
        S.TGlyph {
            anchors.centerIn: parent
            visible: gallery.has && !bigFrame.visible && !videoPoster.visible
            text: gallery.thing?.glyph ?? "draft"
            filled: gallery.isDir
            size: 56
            ink: gallery.isDir ? "accent" : "meta"
        }

        MouseArea {
            anchors.fill: parent
            enabled: gallery.has
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor
            onPressed: S.DS.markPointer()
            onClicked: mouse => {
                if (mouse.button === Qt.RightButton) {
                    const p = mapToItem(null, mouse.x, mouse.y);
                    gallery.contextRequested(gallery.activeIndex, p.x, p.y);
                } else {
                    gallery.picked(gallery.activeIndex, mouse);
                }
            }
            onDoubleClicked: mouse => {
                if (mouse.button === Qt.LeftButton)
                    gallery.opened(gallery.activeIndex);
            }
        }
    }

    // Caption: crisp filename + quiet tabular facts
    Column {
        id: caption
        anchors { left: parent.left; right: parent.right; bottom: strip.top; bottomMargin: 14; leftMargin: 24; rightMargin: 24 }
        spacing: 3
        S.TText {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: gallery.thing?.name ?? ""
            elide: Text.ElideMiddle
            role: "row"
            size: 15
            wght: 540
            ink: "main"
        }
        S.TText {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: gallery.facts
            role: "meta"
            size: 13
            tabular: true
            ink: "meta"
        }
    }

    // Bottom Arena Thumbnail Strip (16:10 MediaSquircle tiles with single-pass G2 accent selection ring)
    ListView {
        id: strip
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: 12; leftMargin: 16; rightMargin: 16 }
        height: 76
        orientation: ListView.Horizontal
        spacing: 10
        clip: true
        model: ScriptModel { values: gallery.visible && gallery.model ? gallery.model.rows : []; objectProp: "filePath" }
        boundsBehavior: Flickable.StopAtBounds
        GlideWheel { view: strip }
        delegate: Item {
            id: tile
            required property int index
            required property var modelData
            readonly property string fileName: tile.modelData.fileName
            readonly property string filePath: tile.modelData.filePath
            readonly property bool fileIsDir: tile.modelData.fileIsDir
            readonly property bool shownHere: gallery.shown(tile.fileName)
            readonly property bool here: tile.index === gallery.activeIndex
            readonly property bool chosen: gallery.selectedMap[tile.filePath] === true || (gallery.cursor < 0 && tile.index === 0)
            readonly property var thing: Things.describe(tile.filePath + (tile.fileIsDir ? "/" : ""))
            readonly property url picUrl: tile.thing.kind === "image"
                ? FileUtils.fileUrl(tile.filePath)
                : (videoThumb.item && videoThumb.item.status === Image.Ready ? videoThumb.item.thumbnailPath : "")
            readonly property bool hasVisual: tile.picUrl.toString().length > 0
            width: tile.shownHere ? 104 : 0
            height: 68
            y: 4
            visible: tile.shownHere

            Loader {
                id: videoThumb
                active: tile.thing.kind === "video"
                visible: false
                sourceComponent: ThumbnailImage {
                    sourcePath: tile.filePath
                    sourceSize.width: 256
                    sourceSize.height: 256
                }
            }

            S.MediaSquircle {
                anchors.fill: parent
                visible: tile.hasVisual
                sourceUrl: tile.picUrl
                radius: 8
                selected: tile.chosen
                ringWidth: 1.75
                rimAlpha: tileArea.containsMouse ? 0.18 : 0.12
            }

            S.MaterialSurface {
                anchors.fill: parent
                visible: !tile.hasVisual
                radius: 8
                role: 1
                fillColor: tile.chosen ? S.DS.washActive : S.DS.washTray
                edgeColor: tile.chosen ? S.DS.accent : S.DS.hairlineSoft
                hovered: tileArea.containsMouse
                S.TGlyph {
                    anchors.centerIn: parent
                    text: tile.thing.glyph
                    filled: tile.fileIsDir
                    size: 24
                    ink: tile.fileIsDir ? "accent" : "sec"
                }
            }

            S.TFocusRing {
                shown: gallery.keysShown && tile.here
                corner: 8
            }

            MouseArea {
                id: tileArea
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onPressed: S.DS.markPointer()
                onClicked: mouse => {
                    if (mouse.button === Qt.RightButton) {
                        const p = tileArea.mapToItem(null, mouse.x, mouse.y);
                        gallery.contextRequested(tile.index, p.x, p.y);
                    } else gallery.picked(tile.index, mouse);
                }
                onDoubleClicked: gallery.opened(tile.index)
            }
            S.TTooltip { text: tile.fileName; hovered: tileArea.containsMouse }
        }
    }

    // Smooth horizontal edge fades so overflowing filmstrip thumbnails dissolve cleanly instead of hard-clipping
    Rectangle {
        anchors { left: strip.left; top: strip.top; bottom: strip.bottom }
        width: 28
        visible: strip.contentX > 2
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: S.DS.baseWarm }
            GradientStop { position: 1.0; color: Qt.rgba(Qt.color(S.DS.baseWarm).r, Qt.color(S.DS.baseWarm).g, Qt.color(S.DS.baseWarm).b, 0.0) }
        }
    }
    Rectangle {
        anchors { right: strip.right; top: strip.top; bottom: strip.bottom }
        width: 34
        visible: strip.contentWidth > strip.width + 2 && (strip.contentX + strip.width) < (strip.contentWidth - 2)
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: Qt.rgba(Qt.color(S.DS.baseWarm).r, Qt.color(S.DS.baseWarm).g, Qt.color(S.DS.baseWarm).b, 0.0) }
            GradientStop { position: 1.0; color: S.DS.baseWarm }
        }
    }
}
