import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.stratum as S

/**
 * Pinax Stratum Grid Cell:
 * Uses single-pass G2 MediaSquircle selection ring + 1px luminance-adaptive inner rim
 * (eliminates negative-margin double rings and renders cleanly on both GPU and software backends).
 */
Item {
    id: cell

    required property string fileName
    required property string filePath
    required property bool fileIsDir
    required property double fileSize
    required property date fileModified
    property color tile: S.DS.washTray
    property string note: ""
    property bool noteMark: true
    property color nameInk: S.DS.inkMain
    property color ageInk: S.DS.inkMeta
    required property int index

    property bool selected: false
    property bool current: false
    property bool focused: false
    property bool flash: false
    property bool cut: false
    property bool bare: false
    property bool takesDrops: cell.fileIsDir
    property Item dragProxy: cell.GridView.view?.dragProxy ?? null
    property var uriList: i => cell.GridView.view.uriList(i)
    property real zoom: cell.GridView.view?.size ?? 1
    readonly property var thing: Things.describe(cell.filePath + (cell.fileIsDir ? "/" : ""))
    readonly property bool shows: cell.thing.kind === "image" || cell.thing.kind === "video"
    readonly property url picUrl: cell.thing.kind === "image" ? FileUtils.fileUrl(cell.filePath)
        : (thumbLoader.item && thumbLoader.item.status === Image.Ready ? thumbLoader.item.thumbnailPath : "")
    readonly property bool hasMedia: cell.shows && (cell.thing.kind === "image" || (thumbLoader.item && thumbLoader.item.status === Image.Ready))

    signal pressedAt(var mouse, int index)
    signal clicked(var mouse, int index)
    signal doubleClicked(int index)
    signal contextRequested(int index, real x, real y)
    signal droppedInto(int index, var urls, int modifiers, bool internal)

    width: GridView.view ? GridView.view.cellWidth : 156
    height: GridView.view ? GridView.view.cellHeight : 176

    Item {
        id: box
        anchors.fill: parent
        anchors.margins: cell.bare ? 0 : 6
    }

    // Background video thumbnail generator (images load directly in MediaSquircle asynchronously at exact DPR!)
    Loader {
        id: thumbLoader
        active: cell.thing.kind === "video"
        visible: false
        sourceComponent: ThumbnailImage {
            sourcePath: cell.filePath
            sourceSize.width: cell.bare || cell.zoom > 1.3 ? 512 : 256
            sourceSize.height: cell.bare || cell.zoom > 1.3 ? 512 : 256
        }
    }

    // Arena Borderless Grid Tile directly on Plane 0 matte sheet (ZERO outer grey card box! Matches council_r7/04 & 11)
    Item {
        id: art
        x: cell.bare ? 0 : 9
        y: cell.bare ? 0 : 6
        width: cell.bare ? cell.width : Math.max(40, cell.width - 18)
        height: cell.bare ? cell.height : Math.round(width * 0.64)
        opacity: cell.cut ? 0.5 : 1
        scale: area.pressed ? 0.985 : 1.0
        Behavior on scale { NumberAnimation { duration: area.pressed ? 0 : S.DS.dur(S.DS.msPress) } }

        S.MaterialSurface {
            anchors.fill: parent
            visible: !cell.hasMedia
            radius: S.DS.rThumb
            role: 1
            fillColor: cell.selected ? S.DS.washActive : (area.containsMouse ? S.DS.washHover : S.DS.washTray)
            edgeColor: cell.selected ? S.DS.accent : "transparent"
        }
        S.TGlyph {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: cell.bare ? -12 : 0
            visible: !cell.hasMedia
            text: cell.thing.glyph
            filled: cell.fileIsDir
            size: Math.round(40 * cell.zoom)
            ink: cell.fileIsDir || cell.selected ? "accent" : "sec"
        }

        S.MediaSquircle {
            anchors.fill: parent
            visible: cell.hasMedia
            sourceUrl: cell.picUrl
            radius: S.DS.rThumb
            selected: cell.selected
            ringWidth: 2.0
            ringColor: S.DS.accent
            rimAlpha: area.containsMouse ? 0.18 : 0.11
            fallbackColor: S.DS.washSubtle
        }
    }

    // Centered clean filename right beneath the borderless artwork (zero noisy timestamp line!)
    Column {
        visible: !cell.bare || !cell.hasMedia
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: 10
        anchors.rightMargin: 10
        y: cell.bare ? Math.round(art.height / 2 + 18 * cell.zoom) : art.y + art.height + 9
        spacing: 2

        S.TText {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: cell.fileName
            role: "meta"
            size: 13
            wght: cell.selected ? 540 : 440
            ink: cell.cut ? "faint" : (cell.selected || area.containsMouse) ? "main" : "sec"
            elide: Text.ElideMiddle
        }
        S.TText {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: !cell.bare && cell.note.length > 0
            horizontalAlignment: Text.AlignHCenter
            text: cell.note
            role: "meta"
            size: 11
            tabular: true
            ink: cell.noteMark ? "accent" : "meta"
        }
    }

    // Subtle bare hover tint + reveal flash
    Rectangle {
        anchors.fill: box
        radius: S.DS.rThumb
        color: S.DS.inkMain
        opacity: !cell.bare ? 0 : area.pressed && !area.rightHeld ? 0.12 : area.containsMouse ? 0.06 : 0
        Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
    }
    Rectangle {
        anchors.fill: box
        radius: cell.bare ? S.DS.rThumb : S.DS.rGroup
        color: S.DS.accent
        opacity: cell.flash ? 0.18 : 0
        Behavior on opacity { NumberAnimation { duration: 1000; easing.type: Easing.OutCubic } }
    }
    S.TFocusRing {
        anchors.fill: box
        shown: cell.focused
        corner: cell.bare ? S.DS.rThumb : S.DS.rGroup
    }

    DropArea {
        id: into
        anchors.fill: box
        enabled: cell.takesDrops
        keys: ["text/uri-list"]
        onDropped: drop => {
            drop.accept();
            cell.droppedInto(cell.index, drop.urls ?? [], drop.keyboardModifiers, drop.source !== null);
        }
    }
    Rectangle {
        anchors.fill: art
        radius: S.DS.rThumb
        color: Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.14)
        border.width: 2
        border.color: S.DS.accent
        opacity: into.containsDrag ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
    }

    MouseArea {
        id: area
        anchors.fill: box
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        property bool rightHeld: false
        drag.target: rightHeld || !cell.dragProxy ? null : cell.dragProxy
        drag.threshold: 10
        property real pressX: 0
        property real pressY: 0
        property bool grabbed: false
        onPressed: mouse => {
            S.DS.markPointer();
            rightHeld = mouse.button !== Qt.LeftButton;
            pressX = mouse.x; pressY = mouse.y; grabbed = false;
            cell.pressedAt(mouse, cell.index);
        }
        onPositionChanged: mouse => {
            if (!pressed || rightHeld || grabbed) return;
            if (Math.abs(mouse.x - pressX) + Math.abs(mouse.y - pressY) < 4) return;
            grabbed = true;
            art.grabToImage(result => { if (cell.dragProxy) cell.dragProxy.Drag.imageSource = result.url; });
        }
        drag.onActiveChanged: {
            if (!cell.dragProxy) return;
            if (drag.active) {
                cell.dragProxy.Drag.mimeData = { "text/uri-list": cell.uriList(cell.index) };
                cell.dragProxy.Drag.active = true;
            } else {
                cell.dragProxy.Drag.active = false;
            }
        }
        onReleased: { if (cell.dragProxy && cell.dragProxy.Drag.active) cell.dragProxy.Drag.drop(); }
        onClicked: mouse => {
            if (mouse.button === Qt.RightButton) {
                const p = cell.mapToItem(null, mouse.x, mouse.y);
                cell.contextRequested(cell.index, p.x, p.y);
            } else {
                cell.clicked(mouse, cell.index);
            }
        }
        onDoubleClicked: mouse => { if (mouse.button === Qt.LeftButton) cell.doubleClicked(cell.index); }
    }
}
