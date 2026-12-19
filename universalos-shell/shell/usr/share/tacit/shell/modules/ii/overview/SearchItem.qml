pragma ComponentBehavior: Bound

import qs
import qs.services
import qs.modules.common
import qs.modules.common.models
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S
import QtQuick
import Quickshell
import Quickshell.Widgets

/**
 * One palette row, one line: a 34 px tile (a symbol, the app's icon, or the picture itself),
 * the title on the left, and what it is or where it lives at the row's end in the meta ink (the
 * name stands alone; a path crowded against it was hard to read). The chosen row shows its verbs there instead, the
 * active one in the sand wash that marks what Enter will do; → and ← step through them. A
 * symbol tile turns sand on the chosen row for the same reason. The palette draws the row's
 * wash itself and slides it between rows (SearchWidget.qml).
 */
MouseArea {
    id: root

    property LauncherSearchResult entry
    // Driven by the ListView's currentIndex, not by focus: the input keeps keyboard focus.
    property bool current: false
    // Which verb Enter runs on the chosen row: 0 = the row's own, n = its nth action
    property int verbIndex: 0
    signal picked
    signal verbPicked(int index)
    // the pointer is over a verb: it becomes the one the sand wash marks, so the button under the
    // pointer is the one Enter and a click run
    signal verbHovered(int index)
    // the pointer moved over the row (not the row moving under a resting pointer)
    signal pointerMoved(point at)

    onPositionChanged: mouse => root.pointerMoved(root.mapToGlobal(mouse.x, mouse.y))
    readonly property string itemName: entry?.name ?? ""
    readonly property string itemComment: entry?.comment ?? ""
    readonly property string itemType: entry?.type ?? ""
    readonly property var iconType: entry?.iconType ?? LauncherSearchResult.IconType.None
    readonly property string iconName: entry?.iconName ?? ""
    readonly property string cliphistRawString: entry?.rawValue ?? ""

    readonly property bool isKeybind: root.itemType === PaletteSearch.sectionTitles.keybinds
    readonly property bool isClipImage: root.itemType === PaletteSearch.sectionTitles.clipboard && root.cliphistRawString !== "" && Cliphist.entryIsImage(root.cliphistRawString)
    // A picture shows itself in the tile: files found or opened recently, by extension
    readonly property bool isPicture: (root.itemType === PaletteSearch.sectionTitles.files || root.itemType === PaletteSearch.sectionTitles.recent)
        && /\.(png|jpe?g|webp|gif|bmp|avif|svg)$/i.test(root.cliphistRawString)

    // A clipboard row says what it holds in its tile, and an image says it is one
    readonly property bool isClip: root.itemType === PaletteSearch.sectionTitles.clipboard
    readonly property string clipGlyph: {
        const text = root.itemName.trim();
        if (/^https?:\/\//.test(text))
            return "link";
        if (/^(~|\/)[^\s]*$/.test(text) || /^file:\/\//.test(text))
            return "description";
        return "content_copy";
    }
    readonly property string titleText: {
        if (root.isClipImage) {
            const size = /(\d+)x(\d+)/.exec(root.itemName);
            return size ? `${Translation.tr("Picture")} · ${size[1]}×${size[2]}` : Translation.tr("Picture");
        }
        return root.itemName;
    }

    readonly property var verbs: {
        const own = (root.entry?.verb ?? "").length > 0 ? root.entry.verb : Translation.tr("Open");
        return [own].concat((root.entry?.actions ?? []).map(action => action.name).filter(name => name !== own));
    }

    // The grey word: what the row is, or where it lives, in one short phrase
    readonly property string word: {
        if (root.isKeybind)
            return "";
        const type = root.itemType;
        if (type === PaletteSearch.sectionTitles.apps)
            return "";                   // its icon says it is a program
        if (type === PaletteSearch.sectionTitles.files && root.itemComment.length > 0) {
            const home = FileUtils.trimFileProtocol(Directories.home);
            const dir = root.itemComment.slice(0, root.itemComment.lastIndexOf("/"));
            return dir === home ? "~" : dir.startsWith(home + "/") ? `~/${dir.slice(home.length + 1)}` : dir;
        }
        if (type === PaletteSearch.sectionTitles.claude)
            return Translation.tr("Ask Praxis");
        if (type === PaletteSearch.sectionTitles.web)
            return Translation.tr("search the web");
        if (type === PaletteSearch.sectionTitles.command)
            return Translation.tr("run in a shell");
        if (root.itemComment.length > 0 && root.itemComment.length <= 48 && !root.isClipImage)
            return root.itemComment;
        // one kind on screen: naming it on every row would only repeat it
        if (PaletteSearch.activeSectionTitle === type)
            return "";
        return type;
    }

    readonly property color colWash: S.DS.washSubtle
    readonly property color colSandWash: S.DS.washActive
    readonly property color colQuiet: S.DS.inkSec

    implicitHeight: 52
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: root.picked()

    // First-party Tacit apps render crisp Material Symbols so they never fall back to broken theme icons.
    readonly property string tacitAppGlyph: {
        if (root.itemType !== PaletteSearch.sectionTitles.apps)
            return "";
        const n = root.itemName.trim().toLowerCase();
        const ic = root.iconName.trim().toLowerCase();
        if (n === "pinax" || n === "files" || ic === "folder" || ic === "system-file-manager") return "folder";
        if (n === "praxis") return "diamond";
        if (n === "thyris") return "globe";
        if (n === "graphis" || n === "code") return "code";
        if (n === "viewer") return "photo";
        if (n === "settings") return "tune";
        if (n === "activity") return "pulse";
        if (n === "apps" || n === "store") return "grid_view";
        if (n === "help") return "help";
        if (n === "terminal" || ic === "utilities-terminal") return "terminal";
        return "";
    }
    readonly property string resolvedSystemIcon: root.iconType === LauncherSearchResult.IconType.System && root.tacitAppGlyph === ""
        ? Quickshell.iconPath(root.iconName, true)
        : ""
    readonly property bool useGlyphIcon: !root.isPicture && !root.isClipImage && (
        root.iconType === LauncherSearchResult.IconType.Material
        || (root.isClip && root.iconType === LauncherSearchResult.IconType.None)
        || (root.iconType === LauncherSearchResult.IconType.System && root.resolvedSystemIcon === "")
    )

    // the tile: sculpted Stratum squircle well (only the piece a row needs is created)
    Item {
        id: tile
        x: 14
        anchors.verticalCenter: parent.verticalCenter
        width: 34
        height: 34
        readonly property bool sand: root.current && root.useGlyphIcon
        readonly property bool showsPicture: root.isPicture || root.isClipImage

        S.MaterialSurface {
            anchors.fill: parent
            visible: !tile.showsPicture
            radius: S.DS.rThumb
            role: tile.sand ? 2 : 0
            fillColor: tile.sand ? S.DS.accent : S.DS.washWell
            edgeColor: "transparent"
        }

        Loader {
            anchors.fill: parent
            active: root.isPicture
            sourceComponent: S.MediaSquircle {
                sourceUrl: root.isPicture ? "file://" + root.cliphistRawString.split("/").map(encodeURIComponent).join("/") : ""
                radius: S.DS.rThumb
                rimAlpha: 0.14
                fallbackColor: S.DS.washTray
            }
        }
        Loader {
            anchors.fill: parent
            active: !root.isPicture && root.isClipImage
            sourceComponent: ClippingRectangle {
                radius: S.DS.rThumb
                color: S.DS.washTray
                CliphistImage {
                    anchors.fill: parent
                    entry: root.cliphistRawString
                    maxWidth: 34
                    maxHeight: 34
                    blur: root.entry?.blurImage ?? false
                }
            }
        }
        Loader {
            anchors.centerIn: parent
            active: !tile.showsPicture && root.resolvedSystemIcon !== ""
            sourceComponent: IconImage {
                source: root.resolvedSystemIcon
                implicitSize: 22
                asynchronous: true
            }
        }
        S.TGlyph {
            anchors.centerIn: parent
            visible: root.useGlyphIcon
            text: visible ? (root.tacitAppGlyph !== "" ? root.tacitAppGlyph
                  : root.isClip && root.iconType === LauncherSearchResult.IconType.None ? root.clipGlyph
                  : root.iconType === LauncherSearchResult.IconType.Material ? root.iconName : "apps") : ""
            size: 18
            ink: tile.sand ? "onAccent" : "sec"
        }
        Text {
            anchors.centerIn: parent
            visible: root.iconType === LauncherSearchResult.IconType.Text
            text: visible ? root.iconName : ""
            renderType: Text.NativeRendering
            font.pixelSize: 19
            font.family: "Noto Color Emoji"
            color: S.DS.inkMain
        }
    }

    // the title on the left; what it is or where it lives at the end (the verbs take that place on the chosen row)
    readonly property real endRoom: verbRow.visible ? verbRow.width + 26 : (keyChip.visible ? keyChip.width + 26 : (wordText.text.length ? wordText.width + 26 : 18))
    S.TText {
        id: title
        x: 60
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(40, parent.width - 60 - root.endRoom)
        elide: Text.ElideRight
        text: root.titleText
        role: root.entry?.fontType === LauncherSearchResult.FontType.Monospace ? "mono" : "row"
        size: 15
        wght: root.current ? 540 : 440
        ink: "main"
    }
    S.TText {
        id: wordText
        anchors.right: parent.right
        anchors.rightMargin: 16
        anchors.verticalCenter: parent.verticalCenter
        visible: !verbRow.visible && !keyChip.visible
        // Give descriptive subtitles the real remaining horizontal room; preserve middle-elide only for file paths
        readonly property bool isPathWord: root.word.startsWith("~") || root.word.startsWith("/")
        width: Math.min(implicitWidth, Math.max(120, parent.width - 60 - Math.min(title.implicitWidth, (parent.width - 60) * 0.45) - 36))
        horizontalAlignment: Text.AlignRight
        elide: isPathWord ? Text.ElideMiddle : Text.ElideRight
        text: root.word
        role: "meta"
        size: 13
        ink: "meta"
    }

    // a keybind's keys, where other rows have their verbs
    Item {
        id: keyChip
        visible: root.isKeybind && !root.current
        anchors.right: parent.right
        anchors.rightMargin: 16
        anchors.verticalCenter: parent.verticalCenter
        implicitHeight: 22
        implicitWidth: keyLabel.implicitWidth + 14
        S.MaterialSurface {
            anchors.fill: parent
            role: 0
            radius: S.DS.rChip
            fillColor: S.DS.washWell
            edgeColor: "transparent"
        }
        S.TText {
            id: keyLabel
            anchors.centerIn: parent
            text: root.itemComment
            role: "meta"
            size: 13
            wght: 500
            ink: "sec"
        }
    }

    // the chosen row's verbs: the active one in the sand wash; → while there are more
    Row {
        id: verbRow
        // fades in on the chosen row rather than appearing at once
        opacity: root.current ? 1 : 0
        visible: opacity > 0
        Behavior on opacity {
            NumberAnimation {
                duration: Appearance.animationCurves.expressiveEffectsDuration
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Appearance.animationCurves.expressiveEffects
            }
        }
        anchors.right: parent.right
        anchors.rightMargin: 14
        anchors.verticalCenter: parent.verticalCenter
        spacing: 4

        Repeater {
            // The row's own verb and up to two more; the active one always shows. Built for the
            // chosen row only.
            model: root.current ? root.verbs.slice(0, Math.max(3, root.verbIndex + 1)) : []
            Item {
                id: verbChip
                required property string modelData
                required property int index
                readonly property bool active: index === root.verbIndex
                implicitWidth: verbLabel.implicitWidth + 20
                // The button is the row's whole height. A 28 px pill left 12 px of row above and
                // below it, and a click there ran the row's own verb: Delete copied.
                implicitHeight: root.height
                S.MaterialSurface {
                    id: verbPill
                    anchors.centerIn: parent
                    width: verbChip.implicitWidth
                    height: 28
                    role: 1
                    radius: S.DS.rControl
                    visible: verbChip.active && root.verbs.length > 1
                    fillColor: S.DS.washActive
                    edgeColor: "transparent"
                }
                S.TText {
                    id: verbLabel
                    anchors.centerIn: parent
                    text: verbChip.modelData
                    role: "meta"
                    size: 13
                    wght: verbChip.active ? 540 : 450
                    ink: verbChip.active ? "main" : "sec"
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    hoverEnabled: true
                    onContainsMouseChanged: if (containsMouse) root.verbHovered(verbChip.index)
                    // a press picks the verb too: the pointer may have arrived by a warp, which
                    // sends no hover
                    onPressed: root.verbHovered(verbChip.index)
                    onClicked: root.verbPicked(verbChip.index)
                }
            }
        }
        Item {
            anchors.verticalCenter: parent.verticalCenter
            implicitHeight: 22
            implicitWidth: chipLabel.implicitWidth + 14
            S.MaterialSurface {
                anchors.fill: parent
                role: 0
                radius: S.DS.rChip
                fillColor: S.DS.washWell
                edgeColor: "transparent"
            }
            S.TText {
                id: chipLabel
                anchors.centerIn: parent
                text: root.verbIndex < root.verbs.length - 1 ? "→" : "↵"
                role: "meta"
                size: 13
                wght: 500
                ink: "sec"
            }
        }
    }
}
