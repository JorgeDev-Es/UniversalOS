import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.primitives
import qs.modules.tacit
import qs.modules.stratum as S
import "Info.js" as Info

// True multi-row Stratum Contact Sheet (Fold view):
// Auto-fitting responsive GridView, single-pass MediaSquircle selection ring,
// every tile captioned, vertical scroll + 4-way arrow navigation, single-click select, double-click/Enter opens.
Item {
    id: fg
    required property var v

    readonly property int cols: Math.max(2, Math.min(6, Math.floor(Math.max(260, width - 64) / 228)))

    function stepGrid(dx, dy) {
        const n = v.entries.length;
        if (n === 0) return;
        const next = Math.max(0, Math.min(n - 1, v.cur + dx + dy * fg.cols));
        v.cur = next;
        v.pos = next;
        grid.positionViewAtIndex(next, GridView.Contain);
    }

    Connections {
        target: fg.v
        function onFoldedChanged() {
            if (fg.v.folded && fg.v.cur >= 0)
                grid.positionViewAtIndex(fg.v.cur, GridView.Contain);
        }
    }

    // Arena Fold Contact Sheet Header (matches council_r7/14_viewer_fold_dune.png!)
    Item {
        id: fgHead
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: 76

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 32
            anchors.rightMargin: 32
            anchors.topMargin: 10
            spacing: 12

            Column {
                Layout.fillWidth: true
                spacing: 3
                S.TText {
                    text: "Folder contact sheet"
                    role: "display"
                    size: 28
                    wght: 340
                    ink: "main"
                }
                S.TText {
                    text: `${fg.v.folderTitle} · Click to focus, double-click for Bare view`
                    role: "meta"
                    size: 13
                    ink: "meta"
                }
            }
            S.TText {
                Layout.alignment: Qt.AlignBottom
                Layout.bottomMargin: 6
                text: `${fg.v.listTotal} ${fg.v.listTotal === 1 ? "file" : "files"}`
                role: "meta"
                size: 13
                tabular: true
                ink: "meta"
            }
        }
    }

    // Responsive multi-row contact sheet (borderless 5-up MediaSquircle grid directly on matte sheet)
    GridView {
        id: grid
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: fgHead.bottom
        anchors.bottom: parent.bottom
        anchors.leftMargin: 24
        anchors.rightMargin: 24
        anchors.bottomMargin: 8
        topMargin: 12
        bottomMargin: 24
        clip: true
        model: fg.visible ? fg.v.entries : []
        cellWidth: Math.floor(width / fg.cols)
        cellHeight: Math.round((cellWidth - 16) * 0.62) + 52
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: StyledScrollBar {}
        GlideWheel { view: grid; gain: 1.5; gainPerSpeed: 2.5; gainMax: 5 }

        delegate: Item {
            id: tile
            required property var modelData
            required property int index
            readonly property bool selected: index === fg.v.cur
            readonly property string picUrl: modelData.kind === "image" ? fg.v.urlOf(modelData.path) : fg.v.thumbOf(modelData.path)
            readonly property string kindGlyph: modelData.kind === "pdf" ? "picture_as_pdf"
                : modelData.kind === "video" ? "movie"
                : modelData.kind === "audio" ? "music_note" : "description"

            width: grid.cellWidth
            height: grid.cellHeight

            Item {
                anchors.fill: parent
                anchors.margins: 8

                S.MediaSquircle {
                    id: sq
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    height: parent.height - 40
                    sourceUrl: tile.picUrl
                    radius: S.DS.rCard
                    selected: tile.selected
                    ringWidth: 2.5
                    ringColor: S.DS.accent
                    rimAlpha: tileMa.containsMouse ? 0.22 : 0.14
                    fallbackColor: S.DS.washTray

                    S.TGlyph {
                        visible: !sq.ready
                        anchors.centerIn: parent
                        text: tile.kindGlyph
                        size: 32
                        ink: tile.selected ? "accent" : "meta"
                    }
                }

                Column {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: sq.bottom
                    anchors.topMargin: 7
                    spacing: 1

                    S.TText {
                        width: parent.width
                        text: Info.title(tile.modelData.name, tile.modelData.kind, tile.modelData.at)
                        role: "row"
                        size: 13
                        wght: tile.selected ? 560 : 460
                        ink: tile.selected ? "main" : "sec"
                        elide: Text.ElideRight
                    }
                    S.TText {
                        width: parent.width
                        text: fg.v.detailOf(tile.index) || Info.bytes(tile.modelData.size)
                        role: "meta"
                        size: 11
                        tabular: true
                        ink: "meta"
                        elide: Text.ElideRight
                    }
                }

                MouseArea {
                    id: tileMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        fg.v.cur = tile.index;
                        fg.v.pos = tile.index;
                        fg.v.land();
                    }
                    onDoubleClicked: {
                        fg.v.cur = tile.index;
                        fg.v.pos = tile.index;
                        fg.v.settleNow(true);
                    }
                }
            }
        }
    }
}
