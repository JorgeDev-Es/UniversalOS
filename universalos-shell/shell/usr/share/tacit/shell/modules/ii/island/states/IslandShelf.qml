pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S

/**
 * Kept for later (notch20): the protected dashed drop outline holding parked files,
 * newest first, inset as a recessed Stratum pocket inside the Left Plane 0 sheet.
 * Plain heads ("Kept for later", "Copy", "Remove all") and plain per-tile actions
 * ("Open", "Remove"). Draggable back out via dragProxy; backed by DropShelf.
 */
Item {
    id: root

    property bool dragOver: false
    property bool textDragOver: false
    property bool draggingOut: false
    // The notch's drag source, handed in by the loader: a tile is destroyed the moment the
    // sheet folds, and Qt reads the source when the target asks for the file.
    property Item dragProxy: null
    readonly property bool empty: DropShelf.items.length === 0
    signal openFile(string path)

    implicitWidth: 420
    implicitHeight: 140

    FontMetrics {
        id: tileFontMetrics
        font.family: S.DS.fontMain
        font.pixelSize: 13
        font.weight: Font.Medium
    }

    // Pixel-accurate middle elision with typographic ellipsis (U+2026) that preserves extensions.
    function fitCaption(str, maxW) {
        if (!str || maxW <= 0 || tileFontMetrics.advanceWidth(str) <= maxW)
            return str;
        const dot = str.lastIndexOf(".");
        const ext = (dot > 0 && str.length - dot <= 6) ? str.slice(dot) : "";
        const stem = ext.length > 0 ? str.slice(0, dot) : str;
        const ell = "\u2026";
        let lo = 1, hi = stem.length - 1, best = stem.slice(0, 1) + ell + ext;
        while (lo <= hi) {
            const mid = (lo + hi) >> 1;
            const head = Math.ceil(mid * 0.65);
            const tail = mid - head;
            const cand = stem.slice(0, head) + ell + (tail > 0 ? stem.slice(stem.length - tail) : "") + ext;
            if (tileFontMetrics.advanceWidth(cand) <= maxW) {
                best = cand;
                lo = mid + 1;
            } else {
                hi = mid - 1;
            }
        }
        return best;
    }

    // Header row: plain "Kept for later" head + quiet Stratum "Copy" / "Remove all" buttons.
    Item {
        id: headRow
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: 22

        S.TText {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: opticalDy
            opticalCenter: true
            text: "Kept for later"
            role: "meta"
            size: 13
            scalable: false
            wght: 560
            ink: "sec"
        }

        Row {
            anchors.right: parent.right
            anchors.rightMargin: -10
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            visible: !root.empty

            S.TButton {
                text: "Copy files"
                variant: "word"
                compact: true
                pill: true
                muted: true
                scalable: false
                implicitHeight: 24
                onClicked: DropShelf.copyAll()
            }
            S.TButton {
                text: "Remove all"
                variant: "word"
                compact: true
                pill: true
                muted: true
                scalable: false
                implicitHeight: 24
                onClicked: DropShelf.clear()
            }
        }
    }

    // Protected owner decision (DESIGN.md §3): dashed drop outline around the kept-files strip,
    // seated over a subtle recessed Stratum washWell pocket so it feels intentional on Plane 0.
    // The Shape sits in its own 4x MSAA layer sibling behind content so straight edges & rounded
    // corners stay smoothly anti-aliased without double-FBO'ing text or nested MediaSquircle shaders.
    Item {
        id: zone
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: headRow.bottom
        anchors.topMargin: 6
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root.empty ? 6 : 0

        Shape {
            id: zoneBorder
            anchors.fill: parent
            antialiasing: true
            preferredRendererType: Shape.GeometryRenderer
            layer.enabled: !S.DS.softwareBackend && root.visible && zone.width > 0 && zone.height > 0
            layer.samples: 4
            layer.smooth: true

            ShapePath {
                fillColor: root.dragOver || root.textDragOver
                    ? Qt.rgba(S.DS.accent.r, S.DS.accent.g, S.DS.accent.b, 0.09)
                    : emptyDropArea.containsMouse
                    ? S.DS.washTray
                    : S.DS.washWell
                strokeColor: root.dragOver || root.textDragOver
                    ? S.DS.accent
                    : emptyDropArea.containsMouse
                    ? S.DS.inkMeta
                    : ColorUtils.transparentize(S.DS.inkMain, 0.68)
                strokeWidth: root.dragOver || root.textDragOver ? 1.5 : 1.15
                strokeStyle: ShapePath.DashLine
                dashPattern: [4, 4]
                capStyle: ShapePath.RoundCap
                startX: 11
                startY: 2
                PathLine { x: Math.max(11, zone.width - 11); y: 2 }
                PathArc { x: Math.max(11, zone.width - 2); y: 11; radiusX: 9; radiusY: 9 }
                PathLine { x: Math.max(11, zone.width - 2); y: Math.max(11, zone.height - 11) }
                PathArc { x: Math.max(11, zone.width - 11); y: Math.max(11, zone.height - 2); radiusX: 9; radiusY: 9 }
                PathLine { x: 11; y: Math.max(11, zone.height - 2) }
                PathArc { x: 2; y: Math.max(11, zone.height - 11); radiusX: 9; radiusY: 9 }
                PathLine { x: 2; y: 11 }
                PathArc { x: 11; y: 2; radiusX: 9; radiusY: 9 }
            }
        }

        // Empty / text-drag state inside the dashed outline: clicking empty zone opens Pinax.
        MouseArea {
            id: emptyDropArea
            anchors.fill: parent
            enabled: root.empty && !root.textDragOver
            hoverEnabled: true
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onPressed: S.DS.markPointer()
            onClicked: {
                Files.openNew();
                root.openFile("");
            }
        }
        Row {
            anchors.centerIn: parent
            spacing: 8
            visible: root.empty || root.textDragOver
            S.TGlyph {
                anchors.verticalCenter: parent.verticalCenter
                text: root.textDragOver ? "diamond" : "move_to_inbox"
                size: 17
                ink: root.dragOver || root.textDragOver ? "accent" : (emptyDropArea.containsMouse ? "main" : "faint")
            }
            S.TText {
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: opticalDy
                opticalCenter: true
                text: root.textDragOver ? "Drop to hand this to your agent"
                    : root.dragOver ? "Drop files here"
                    : emptyDropArea.containsMouse ? "Drop files here · Open Pinax" : "Drop files here"
                role: "meta"
                size: 13
                scalable: false
                wght: root.dragOver || root.textDragOver ? 500 : 440
                ink: root.dragOver || root.textDragOver || emptyDropArea.containsMouse ? "main" : "faint"
            }
        }

        // Kept files strip: newest first, up to 4 slots (3 + "+N" when more than 4).
        ListView {
            id: tiles
            anchors.fill: parent
            anchors.margins: 10
            orientation: ListView.Horizontal
            spacing: 10
            clip: true
            visible: !root.empty && !root.textDragOver
            readonly property int maxSlots: Math.max(2, Math.floor((tiles.width + 10) / 102))
            readonly property bool overflow: DropShelf.items.length > tiles.maxSlots
            readonly property int shown: tiles.overflow ? Math.max(1, tiles.maxSlots - 1) : DropShelf.items.length
            model: visible ? DropShelf.items.slice(DropShelf.items.length - shown).reverse().concat(tiles.overflow ? [`+${DropShelf.items.length - shown}`] : []) : []
            interactive: false

            delegate: Item {
                id: tile
                required property string modelData
                readonly property string path: modelData
                readonly property bool more: tile.path.startsWith("+")
                readonly property bool isImage: !more && /\.(png|jpe?g|webp|bmp|gif)$/i.test(tile.path)
                readonly property bool isDoc: !more && /\.(pdf|docx?|odt|txt|md)$/i.test(tile.path)
                readonly property bool isDir: tile.path.endsWith("/")
                readonly property string name: tile.path.replace(/\/$/, "").split("/").pop()
                readonly property string friendlyName: {
                    if (tile.more) return "All in Files";
                    const m = /^screenshot-\d{4}-\d{2}-\d{2}_(\d{2})\.(\d{2})\.\d{2}\.\w+$/i.exec(tile.name);
                    if (m) return `Screenshot ${m[1]}:${m[2]}`;
                    return tile.name;
                }
                readonly property bool hovered: tileHover.hovered
                width: Math.min(122, Math.max(92, Math.floor((tiles.width - Math.max(0, tiles.count - 1) * tiles.spacing) / Math.max(1, Math.min(tiles.maxSlots, tiles.count)))))
                height: tiles.height

                HoverHandler { id: tileHover }

                Column {
                    anchors.fill: parent
                    spacing: 5

                    Item {
                        id: previewBox
                        width: parent.width
                        height: Math.max(44, tiles.height - 23)

                        // Unified obsidian card frame for every parked item (images, documents, folders, overflow).
                        S.MaterialSurface {
                            anchors.fill: parent
                            role: 1
                            radius: S.DS.rThumb
                            hovered: tile.hovered
                            fillColor: tile.hovered ? S.DS.washHover : S.DS.washTray
                            edgeColor: S.DS.hairlineSoft

                            // Uncropped aspect-preserving image thumbnail via single-pass G2 MediaSquircle.
                            S.MediaSquircle {
                                id: thumb
                                readonly property real maxW: Math.max(24, parent.width - 10)
                                readonly property real maxH: Math.max(24, parent.height - 8)
                                readonly property real fitW: Math.min(maxW, Math.round(maxH * Math.max(0.45, thumb.naturalAspect)))
                                readonly property real fitH: Math.min(maxH, Math.round(fitW / Math.max(0.45, thumb.naturalAspect)))
                                anchors.centerIn: parent
                                width: fitW
                                height: fitH
                                visible: tile.isImage
                                sourceUrl: tile.isImage ? FileUtils.fileUrl(tile.path) : ""
                                radius: 5
                                rimAlpha: 0.08
                                fallbackColor: "transparent"
                            }

                            S.TGlyph {
                                anchors.centerIn: parent
                                visible: (!tile.isImage || !thumb.ready) && !tile.more
                                text: tile.isDir ? "folder" : tile.isDoc ? "description" : "draft"
                                size: 22
                                ink: tile.hovered ? "main" : "sec"
                            }
                            S.TText {
                                anchors.centerIn: parent
                                anchors.verticalCenterOffset: opticalDy
                                opticalCenter: true
                                visible: tile.more
                                text: tile.path
                                size: 17
                                scalable: false
                                wght: 540
                                tabular: true
                                ink: "accent"
                            }
                        }

                        // Center stays freely draggable out to other apps; clicking opens the item.
                        MouseArea {
                            id: cardArea
                            anchors.fill: parent
                            property bool wasDragged: false
                            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                            drag.target: tile.more || !root.dragProxy ? null : previewBox
                            drag.threshold: 6
                            cursorShape: tile.more ? Qt.PointingHandCursor : (cardArea.drag.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor)
                            Accessible.role: Accessible.Button
                            Accessible.name: tile.more ? "All in Files" : "Open"
                            onPressed: event => {
                                S.DS.markPointer();
                                cardArea.wasDragged = false;
                                if (event.button === Qt.LeftButton && root.dragProxy)
                                    previewBox.grabToImage(result => root.dragProxy.Drag.imageSource = result.url);
                            }
                            onReleased: {
                                if (root.dragProxy && root.dragProxy.Drag.active)
                                    root.dragProxy.Drag.drop();
                                previewBox.x = 0;
                                previewBox.y = 0;
                            }
                            onClicked: event => {
                                if (cardArea.wasDragged)
                                    return;
                                if (tile.more) {
                                    Files.openShelf();
                                    root.openFile("");
                                } else if (event.button === Qt.LeftButton) {
                                    root.openFile(tile.path);
                                } else {
                                    DropShelf.remove(tile.path);
                                }
                            }
                            drag.onActiveChanged: {
                                if (cardArea.drag.active)
                                    cardArea.wasDragged = true;
                                root.draggingOut = cardArea.drag.active;
                                if (!root.dragProxy || tile.more)
                                    return;
                                if (cardArea.drag.active) {
                                    root.dragProxy.Drag.mimeData = { "text/uri-list": FileUtils.fileUrl(tile.path) };
                                    root.dragProxy.Drag.active = true;
                                } else {
                                    root.dragProxy.Drag.active = false;
                                }
                            }
                        }

                        // Compact top-right corner remove pill on hover: keeps the center of every tile draggable.
                        Item {
                            visible: !tile.more && (tile.hovered || removeTileArea.containsMouse)
                            anchors.top: parent.top
                            anchors.right: parent.right
                            anchors.margins: 4
                            width: 20
                            height: 20
                            Accessible.role: Accessible.Button
                            Accessible.name: "Remove"

                            S.MaterialSurface {
                                anchors.fill: parent
                                role: 3
                                radius: S.DS.rPill
                                hovered: removeTileArea.containsMouse
                                pressed: removeTileArea.pressed
                                fillColor: removeTileArea.containsMouse
                                    ? S.DS.baseCool
                                    : Qt.rgba(S.DS.baseCool.r, S.DS.baseCool.g, S.DS.baseCool.b, 0.84)
                                edgeColor: S.DS.hairlineSoft
                            }

                            S.TGlyph {
                                anchors.centerIn: parent
                                text: "close"
                                size: 12
                                ink: removeTileArea.containsMouse ? "risk" : "main"
                            }
                            MouseArea {
                                id: removeTileArea
                                anchors.fill: parent
                                anchors.margins: -2
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onPressed: S.DS.markPointer()
                                onClicked: DropShelf.remove(tile.path)
                            }
                            S.TTooltip {
                                text: "Remove"
                                hovered: removeTileArea.containsMouse && !removeTileArea.pressed
                                below: true
                            }
                        }
                    }

                    S.TText {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: root.fitCaption(tile.friendlyName, parent.width - 4)
                        maximumLineCount: 1
                        role: "meta"
                        size: 12.5
                        scalable: false
                        wght: 450
                        ink: tile.hovered ? "main" : "sec"
                    }
                }
            }
        }
    }
}
