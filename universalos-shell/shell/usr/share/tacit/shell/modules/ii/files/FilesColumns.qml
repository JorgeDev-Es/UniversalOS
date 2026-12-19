import QtQuick
import QtQuick.Controls
import Qt.labs.folderlistmodel
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.tacit
import qs.modules.stratum as S

/**
 * Pinax Stratum Columns View:
 * Responsive column width + whole-column scroll snapping (ZERO clipped left column!),
 * sticky 28px column folder header, and crisp Stratum 36px rows.
 */
Item {
    id: columns

    property string folder: ""
    property string home: ""
    property string trashDir: ""
    property string trashRoot: ""
    property var rows: []
    property var selectedMap: ({})
    property int cursor: -1
    property bool keysShown: false
    property bool showHidden: false
    property bool showEndDivider: false
    property string emptyText: ""
    property double lastDirNavAt: 0
    property var shown: name => true
    property var pictureFor: (path, isDir) => ""
    readonly property alias lastList: last

    signal goTo(string path)
    signal revealIn(string path)
    signal picked(int index, int modifiers)
    signal opened(int index)
    signal contextRequested(int index, real x, real y)

    readonly property var levels: {
        const norm = p => (p && p.length > 1 ? p.replace(/\/+$/, "") : (p || ""));
        const f = norm(columns.folder), h = norm(columns.home);
        const td = norm(columns.trashDir) || (h.length > 0 ? h + "/.local/share/Trash/files" : "");
        const driveMatch = /^(.*\/\.Trash(?:-\d+|\/\d+)\/files)(\/|$)/.exec(f);
        const tRoot = norm(columns.trashRoot)
            || ((td.length > 0 && (f === td || f.startsWith(td + "/"))) ? td : (driveMatch ? driveMatch[1] : ""));
        const root = tRoot.length > 0 ? tRoot : (h.length > 0 && (f === h || f.startsWith(h + "/")) ? h : "/");
        const out = [root];
        let acc = root === "/" ? "" : root;
        if (f.length > acc.length && (root === "/" || f.startsWith(acc + "/"))) {
            for (const part of f.substring(acc.length).split("/").filter(s => s.length > 0)) {
                acc += "/" + part;
                if (out[out.length - 1] !== acc) out.push(acc);
            }
        }
        return out;
    }
    readonly property int count: columns.levels.length
    // Responsive whole-column sizing: fits cleanly into available width without clipping leftmost visible column
    readonly property int visibleCols: Math.max(1, Math.min(Math.max(1, columns.count), Math.floor(Math.max(220, columns.width) / 220)))
    readonly property real columnWidth: columns.count <= columns.visibleCols
        ? Math.max(210, Math.min(276, Math.floor(columns.width / Math.max(1, columns.count))))
        : Math.max(210, Math.floor(columns.width / columns.visibleCols))

    function colLabel(path) {
        if (path === columns.home) return "Home";
        if (path === columns.trashDir) return "Trash";
        if (path === "/") return "Computer";
        return Files.placeName(path);
    }

    function positionViewAtIndex(i, mode) { last.positionViewAtIndex(i, mode); }
    function overRow(x, y) {
        const cx = x + strip.contentX;
        const c = Math.floor(cx / columns.columnWidth);
        if (c < 0 || c >= columns.count) return false;
        const lx = cx - c * columns.columnWidth;
        const lv = c === columns.count - 1 ? last : ancestors.itemAt(c)?.list;
        return !!lv && lv.indexAt(lx, y + lv.contentY) >= 0;
    }
    // Snap strictly to whole-column boundary so left column NEVER clips halfway (no stray ">" chevron sliver)!
    function follow() {
        const firstCol = Math.max(0, columns.count - columns.visibleCols);
        const maxX = Math.max(0, strip.contentWidth - strip.width);
        strip.contentX = Math.min(maxX, firstCol * columns.columnWidth);
    }
    function snapToColumn() {
        if (columns.columnWidth <= 0)
            return;
        const maxX = Math.max(0, strip.contentWidth - strip.width);
        const snapped = Math.round(strip.contentX / columns.columnWidth) * columns.columnWidth;
        strip.contentX = Math.max(0, Math.min(maxX, snapped));
    }
    onCountChanged: followSoon.restart()
    onWidthChanged: followSoon.restart()
    onColumnWidthChanged: followSoon.restart()
    Timer { id: followSoon; interval: 0; onTriggered: columns.follow() }

    component ColRow: Item {
        id: cr
        property string name: ""
        property string sizeText: ""
        property string glyph: "description"
        property bool isDir: false
        property url picture: ""
        property bool selected: false
        property bool ancestor: false
        property bool activeFocusRow: false
        signal rowClicked(int modifiers)
        signal rowActivated()
        signal rowMenu(real x, real y)

        implicitHeight: 34
        height: implicitHeight

        // Clear Stratum selection hierarchy:
        // - Active leaf column: crisp borderless washActive (primary focus)
        // - Ancestor path columns: quiet subordinate washSubtle trail (never same weight as active leaf!)
        // - Zero accent box borders on list/column rows
        S.MaterialSurface {
            anchors.fill: parent
            radius: S.DS.rControl
            role: 1
            fillColor: cr.selected ? (cr.ancestor ? S.DS.washSubtle : S.DS.washActive) : S.DS.washSubtle
            hovered: ma.containsMouse
            pressed: ma.pressed
            opacity: cr.selected ? (cr.ancestor ? 0.88 : 1.0) : (ma.containsMouse ? 0.78 : 0.0)
            Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
        }
        S.TFocusRing { shown: cr.activeFocusRow; corner: S.DS.rControl }

        S.TGlyph {
            visible: !pic.visible
            x: 10; anchors.verticalCenter: parent.verticalCenter
            text: cr.glyph
            filled: cr.isDir
            size: 16
            ink: cr.isDir ? (cr.selected && !cr.ancestor ? "accent" : "meta") : (cr.selected && !cr.ancestor ? "main" : "meta")
        }
        S.MediaSquircle {
            id: pic
            visible: cr.picture.toString().length > 0 && ready
            x: 8; anchors.verticalCenter: parent.verticalCenter
            width: 22; height: 16
            sourceUrl: cr.picture
            radius: 4
            rimAlpha: 0.14
        }
        S.TText {
            anchors.left: parent.left
            anchors.leftMargin: 36
            anchors.right: chev.visible ? chev.left : (sizeLbl.visible ? sizeLbl.left : parent.right)
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            text: cr.name
            role: "row"
            size: 13
            wght: cr.selected ? (cr.ancestor ? 480 : 540) : 440
            ink: cr.selected ? (cr.ancestor ? "sec" : "main") : "sec"
            elide: Text.ElideMiddle
        }
        S.TText {
            id: sizeLbl
            visible: !cr.isDir && cr.sizeText.length > 0
            anchors.right: parent.right
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            text: cr.sizeText
            role: "meta"
            size: 11.5
            tabular: true
            ink: cr.selected && !cr.ancestor ? "sec" : "meta"
        }
        S.TGlyph {
            id: chev
            visible: cr.isDir
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            text: "chevron_right"
            size: 15
            ink: cr.selected && !cr.ancestor ? "sec" : "faint"
        }
        MouseArea {
            id: ma
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor
            onClicked: mouse => {
                if (mouse.button === Qt.RightButton) {
                    const p = cr.mapToItem(null, mouse.x, mouse.y);
                    cr.rowMenu(p.x, p.y);
                } else {
                    cr.rowClicked(mouse.modifiers);
                }
            }
            onDoubleClicked: mouse => { if (mouse.button === Qt.LeftButton) cr.rowActivated(); }
        }
    }

    Flickable {
        id: strip
        anchors.fill: parent
        contentWidth: columns.count * columns.columnWidth
        contentHeight: height
        clip: true
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.StopAtBounds
        onMovementEnded: columns.snapToColumn()
        Behavior on contentX {
            enabled: !strip.moving && !strip.dragging
            NumberAnimation { duration: S.DS.dur(180); easing.type: Easing.OutCubic }
        }

        Repeater {
            id: ancestors
            model: ScriptModel { values: columns.visible ? columns.levels.slice(0, -1) : [] }
            delegate: Item {
                id: col
                required property string modelData
                required property int index
                readonly property alias list: lv
                readonly property string chosen: columns.levels[col.index + 1] ?? ""
                readonly property string cantList: Files.cantList(col.modelData)
                x: col.index * columns.columnWidth
                width: columns.columnWidth
                height: strip.height

                FolderListModel {
                    id: dir
                    folder: FileUtils.folderUrl(col.modelData)
                    showDirsFirst: true
                    showDotAndDotDot: false
                    showHidden: columns.showHidden
                    caseSensitive: false
                    onStatusChanged: if (status === FolderListModel.Ready) bring.restart()
                }
                Timer {
                    id: bring; interval: 0
                    onTriggered: {
                        for (let i = 0; i < dir.count; i++)
                            if (FileUtils.listedPath(dir.get(i, "filePath")) === col.chosen) { lv.positionViewAtIndex(i, ListView.Contain); return; }
                    }
                }
                ListView {
                    id: lv
                    anchors.left: parent.left; anchors.right: parent.right
                    anchors.top: parent.top; anchors.bottom: parent.bottom
                    anchors.leftMargin: 10; anchors.rightMargin: 10
                    topMargin: 8; bottomMargin: 10; spacing: 2
                    clip: true
                    model: col.cantList.length > 0 ? null : dir
                    boundsBehavior: Flickable.StopAtBounds
                    GlideWheel { view: lv }
                    delegate: ColRow {
                        id: line
                        required property string fileName
                        required property string filePath
                        required property bool fileIsDir
                        readonly property string path: FileUtils.listedPath(line.filePath)
                        readonly property bool ownEntry: Files.parent(line.path) === (col.modelData.length > 1 ? col.modelData.replace(/\/+$/, "") : col.modelData)
                        readonly property var thing: Things.describe(line.path + (line.fileIsDir ? "/" : ""))
                        width: lv ? lv.width : 0
                        height: line.ownEntry ? 34 : 0
                        visible: line.ownEntry
                        name: line.fileName
                        glyph: line.thing.glyph
                        isDir: line.fileIsDir
                        picture: columns.pictureFor(line.path, line.fileIsDir)
                        selected: line.path === col.chosen
                        ancestor: true
                        onRowClicked: {
                            if (line.fileIsDir) { columns.lastDirNavAt = Date.now(); columns.goTo(line.path); }
                            else columns.revealIn(line.path);
                        }
                        onRowActivated: {
                            if (!line.fileIsDir) columns.revealIn(line.path);
                        }
                    }
                }
                S.TText {
                    visible: col.cantList.length > 0
                    property real maxWidth: Math.max(80, parent.width - 28)
                    anchors.centerIn: parent
                    width: maxWidth
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    text: col.cantList
                    role: "meta"
                    size: 13
                    ink: "meta"
                }
                Rectangle { anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom; anchors.topMargin: 8; anchors.bottomMargin: 8; width: 1; color: S.DS.hairlineSoft }
            }
        }

        // Deepest active column
        Item {
            x: (columns.count - 1) * columns.columnWidth
            width: columns.columnWidth
            height: strip.height

            ListView {
                id: last
                anchors.left: parent.left; anchors.right: parent.right
                anchors.top: parent.top; anchors.bottom: parent.bottom
                anchors.leftMargin: 10; anchors.rightMargin: 10
                topMargin: 8; bottomMargin: 10; spacing: 2
                clip: true
                model: ScriptModel { values: columns.rows; objectProp: "filePath" }
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: StyledScrollBar {}
                GlideWheel { view: last }
                delegate: ColRow {
                    id: item
                    required property var modelData
                    required property int index
                    readonly property var thing: Things.describe(item.modelData.filePath + (item.modelData.fileIsDir ? "/" : ""))
                    readonly property bool here: columns.shown(item.modelData.fileName)
                    width: last.width
                    height: item.here ? 34 : 0
                    visible: item.here
                    name: item.modelData.fileName
                    sizeText: item.modelData.fileIsDir ? "" : Voice.size(item.modelData.fileSize)
                    glyph: item.thing.glyph
                    isDir: item.modelData.fileIsDir
                    picture: columns.pictureFor(item.modelData.filePath, item.modelData.fileIsDir)
                    selected: columns.selectedMap[item.modelData.filePath] === true
                    ancestor: false
                    activeFocusRow: columns.cursor === item.index && columns.keysShown
                    onRowClicked: m => {
                        if (item.modelData.fileIsDir && m === 0) {
                            columns.lastDirNavAt = Date.now();
                            columns.goTo(item.modelData.filePath);
                        } else {
                            columns.picked(item.index, m);
                        }
                    }
                    onRowActivated: {
                        if (!item.modelData.fileIsDir && Date.now() - columns.lastDirNavAt > 450)
                            columns.opened(item.index);
                    }
                    onRowMenu: (x, y) => columns.contextRequested(item.index, x, y)
                }
            }
            S.TText {
                visible: columns.emptyText.length > 0 && last.count === 0
                anchors.centerIn: parent
                width: Math.max(80, parent.width - 28)
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: columns.emptyText
                role: "meta"
                size: 13
                ink: "meta"
            }
            Rectangle { visible: columns.showEndDivider; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom; anchors.topMargin: 8; anchors.bottomMargin: 8; width: 1; color: S.DS.hairlineSoft }
        }
    }
}
