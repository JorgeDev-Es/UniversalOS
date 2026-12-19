import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import Qt.labs.folderlistmodel
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.primitives
import qs.modules.tacit
import qs.modules.stratum as S
// factory-allow: legacy-widget-regression — modules/settings/* primitives are migrated to Stratum
import ".."

Item {
    id: lookPage
    property var root
    property var pageScroll
    property var pageColumn
    property var faceCopy
    implicitHeight: look.implicitHeight

    ColumnLayout {
        id: look
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 0

        readonly property string folder: Config.options.wallpaperSelector.userPath.length > 0
            ? Config.options.wallpaperSelector.userPath : `${FileUtils.trimFileProtocol(Directories.pictures)}/Wallpapers`
        readonly property string wallPath: Config.options.background.wallpaperPath
        // where a pick starts: the folder the last picture came from (Discord, Axy: it always went back to Pictures)
        readonly property string pickFrom: Config.options.wallpaperSelector.userPath.length > 0
            ? Config.options.wallpaperSelector.userPath : FileUtils.trimFileProtocol(Directories.pictures)
        // a video wallpaper is drawn from its still
        readonly property string stillPath: /\.(mp4|webm|mkv|mov|avi)$/i.test(look.wallPath)
            ? Config.options.background.thumbnailPath : look.wallPath
        property bool showAll: false
        // The accent eyedropper is hyprpicker, run by switchwall.sh. Without it Pick ended at once and said
        // nothing, so the button is shown only where it is installed (as the control panel's picker is), and a
        // second press waits for the first picker to end instead of stacking another.
        property bool pickerFound: false
        Process {
            id: pickerCheckProc
            running: false
            command: ["bash", "-c", "command -v hyprpicker"]
            onExited: code => look.pickerFound = code === 0
        }
        Timer {
            interval: 180
            running: root._firstFrameDone && !look.pickerFound
            onTriggered: pickerCheckProc.running = true
        }
        Process {
            id: accentPicker
            command: [Directories.wallpaperSwitchScriptPath, "--noswitch", "--color"]
        }
        FolderListModel {
            id: wallFiles
            // each part encoded: a # or % in the folder's name would cut or change the url
            folder: "file://" + look.folder.split("/").map(encodeURIComponent).join("/")
            nameFilters: ["*.jpg", "*.jpeg", "*.png", "*.webp", "*.avif"]
            caseSensitive: false
            showDirs: false
            sortField: FolderListModel.Time
        }
        // the picture in use first, then the folder's; the last tile adds one from elsewhere.
        // Only files inside the folder: for a folder that does not exist FolderListModel lists
        // the working directory instead, which offered stray PNGs from ~ as wallpapers.
        readonly property var pictures: {
            const out = look.stillPath.length > 0 ? [look.stillPath] : [];
            for (let i = 0; i < wallFiles.count; i++) {
                const f = wallFiles.get(i, "filePath");
                if (f && f.startsWith(`${look.folder}/`) && f !== look.wallPath && f !== look.stillPath)
                    out.push(f);
            }
            return out;
        }
        // 14 pictures and the add tile make five full rows of three: the Horizons Tacit gives every account (14) show in
        // full, and only a bigger folder waits behind "All". With 5 it looked as if the others did not exist.
        readonly property int shownPictures: 14
        readonly property var tiles: [...(look.showAll ? look.pictures : look.pictures.slice(0, look.shownPictures)), ""]

        // see-through as three looks: Solid is off, Frosted decides itself per wallpaper,
        // Clear is a hand-set amount (Tacit.clearSeeThrough when picked, twice Frosted; How clear lowers it).
        // One setting with Windows' blur switch: while the blur is off (that switch, or Game mode) everything is solid,
        // so Solid shows as chosen, and Clear or Frosted picked turns the blur on as the switch does. Before, the three
        // looked alike with the blur off and seemed to do nothing (Discord, OYINOS, 2026-11-22, on 1.2.19).
        readonly property string glass: !Appearance.blurBehind || !Config.options.appearance.transparency.enable ? "solid"
            : Config.options.appearance.transparency.automatic ? "frosted" : "clear"
        readonly property real clearAmount: look.glass === "clear" ? root.seeThroughSetting : Tacit.clearSeeThrough
        property string pendingGlass: ""
        Timer {
            id: pendingGlassTimer
            interval: 700
            onTriggered: look.pendingGlass = ""
        }
        onGlassChanged: {
            if (look.pendingGlass !== "" && look.glass === look.pendingGlass) {
                look.pendingGlass = "";
                pendingGlassTimer.stop();
            }
        }
        function setGlass(kind) {
            const t = Config.options.appearance.transparency;
            t.enable = kind !== "solid";
            if (kind === "frosted")
                t.automatic = true;
            if (kind === "clear") {
                t.automatic = false;
                t.backgroundTransparency = Tacit.clearSeeThrough;
            }
            if (kind !== "solid" && !Appearance.blurBehind) {
                look.pendingGlass = kind;
                pendingGlassTimer.restart();
                Config.options.hyprland.decoration.blur.enabled = true;
                HyprlandConfig.set("decoration:blur:enabled", 1);
            } else {
                look.pendingGlass = "";
                pendingGlassTimer.stop();
            }
        }

        // Arena 4-across captioned wallpaper gallery directly on the matte reading sheet (zero box-in-box!)
        ColumnLayout {
            Layout.fillWidth: true
            Layout.topMargin: 22
            spacing: 14

            function wallTitle(path) {
                const base = String(path || "").split("/").pop().replace(/\.[^.]+$/, "");
                const clean = base.replace(/[_-]+/g, " ").trim();
                return clean.length > 0 ? clean.charAt(0).toUpperCase() + clean.slice(1) : "Wallpaper";
            }

            Grid {
                id: wallGrid
                Layout.fillWidth: true
                columns: 4
                columnSpacing: 16
                rowSpacing: 16
                readonly property real tileW: Math.max(96, Math.floor((width - 48) / 4))

                Repeater {
                    model: look.showAll ? look.pictures : look.pictures.slice(0, 4)
                    Item {
                        id: tile
                        required property string modelData
                        readonly property bool inUse: modelData === look.stillPath
                        readonly property bool keyboardFocus: tile.activeFocus && S.DS.keyboardNavActive
                        width: wallGrid.tileW
                        height: 112
                        activeFocusOnTab: true
                        function choose() {
                            if (!tile.inUse)
                                root.applyWallpaper(tile.modelData);
                        }
                        Keys.onReturnPressed: tile.choose()
                        Keys.onEnterPressed: tile.choose()
                        Keys.onSpacePressed: tile.choose()

                        Column {
                            anchors.fill: parent
                            spacing: 10
                            Item {
                                width: parent.width
                                height: 82
                                scale: tileArea.pressed ? 0.985 : 1.0
                                Behavior on scale { NumberAnimation { duration: tileArea.pressed ? 0 : S.DS.dur(S.DS.msPress) } }

                                S.MediaSquircle {
                                    anchors.fill: parent
                                    sourceUrl: tile.modelData.length > 0 ? "file://" + tile.modelData.split("/").map(encodeURIComponent).join("/") : ""
                                    radius: 10
                                    selected: tile.inUse
                                    ringWidth: 2.0
                                    ringColor: S.DS.accent
                                    rimAlpha: 0.0
                                    fallbackColor: S.DS.washSubtle
                                }
                                S.TFocusRing {
                                    shown: tile.keyboardFocus
                                    corner: 10
                                    outset: 4
                                }
                            }
                            S.TText {
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                text: wallGrid.parent.wallTitle(tile.modelData)
                                role: "meta"
                                size: 13
                                wght: tile.inUse ? 540 : 430
                                ink: (tile.inUse || tileArea.containsMouse) ? "main" : "meta"
                                elide: Text.ElideRight
                            }
                        }
                        MouseArea {
                            id: tileArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onPressed: S.DS.markPointer()
                            onClicked: tile.choose()
                        }
                    }
                }
            }

            S.TText {
                visible: look.pictures.length === 0
                Layout.fillWidth: true
                text: `Your ${look.folder.split("/").filter(x => x).pop() ?? "wallpaper"} folder has no pictures yet`
                role: "meta"
                size: 13
                ink: "meta"
                wrapMode: Text.Wrap
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                S.TButton {
                    visible: look.pictures.length > 4
                    Layout.leftMargin: -11
                    icon: look.showAll ? "expand_less" : "expand_more"
                    text: look.showAll ? "Show fewer" : `Show all ${look.pictures.length}`
                    variant: "word"
                    compact: true
                    onClicked: look.showAll = !look.showAll
                }
                Item { Layout.fillWidth: true }
                S.TButton {
                    icon: "folder_open"
                    text: "Choose folder…"
                    variant: "word"
                    compact: true
                    onClicked: root.pickFolder("Your wallpaper folder", look.pickFrom, path => Config.options.wallpaperSelector.userPath = path)
                }
                S.TButton {
                    icon: "add_photo_alternate"
                    text: "Add photo…"
                    variant: "word"
                    compact: true
                    onClicked: root.pickFile("A picture for the desktop", look.pickFrom, path => {
                        root.applyWallpaper(path);
                    })
                }
            }
        }

        TonalGroup {
            Layout.topMargin: 16
            ChoiceRow {
                label: "Change automatically"
                description: "Rotate through pictures in your wallpaper folder"
                readonly property int now: Config.options.wallpaperSelector.changeInterval
                options: {
                    const base = [
                        { value: 0, label: "Never" },
                        { value: 900000, label: "Every 15 min" },
                        { value: 1800000, label: "Every 30 min" },
                        { value: 3600000, label: "Every hour" },
                        { value: 10800000, label: "Every 3 hours" },
                        { value: 86400000, label: "Every day" }
                    ];
                    return base.some(o => o.value === now) ? base : [...base, { value: now, label: root.durationText(now / 1000) }];
                }
                current: now
                onPicked: value => Config.options.wallpaperSelector.changeInterval = value
            }
        }

        TonalGroup {
            title: "Colour"
            ChoiceRow {
                label: "Colour style"
                enabled: Config.options.appearance.wallpaperTheming.enableAppsAndShell
                readonly property string _curType: Config.options.appearance.palette.type === "scheme-content"
                    ? "scheme-monochrome" : Config.options.appearance.palette.type
                description: !enabled
                    ? "Turn on 'Colours follow the wallpaper' in Advanced to customise colours"
                    : ({
                        "auto": "Automatic — chooses a balanced palette for each wallpaper",
                        "scheme-fidelity": "True to the picture — keeps richer colours from the image",
                        "scheme-monochrome": "One tone — quiet monochrome wash from the wallpaper"
                    })[_curType] ?? ""
                options: [
                    { value: "auto", label: "Automatic" },
                    { value: "scheme-fidelity", label: "True to the picture" },
                    { value: "scheme-monochrome", label: "One tone" }
                ]
                current: _curType
                onPicked: value => {
                    Config.options.appearance.palette.type = value;
                    Quickshell.execDetached([Directories.wallpaperSwitchScriptPath, "--noswitch", "--type", value]);
                }
            }
            SettingRow {
                label: "Accent colour"
                enabled: Config.options.appearance.wallpaperTheming.enableAppsAndShell
                description: !enabled
                    ? "Turn on 'Colours follow the wallpaper' in Advanced to customise colours"
                    : accentPicker.running ? "Click any colour on the screen, or press Esc"
                    : (Config.options.appearance.palette.accentColor ?? "").length > 0 ? "Custom accent colour" : "Matched automatically from your wallpaper"
                clickable: false
                control: Row {
                    id: swatchRow
                    spacing: 8
                    readonly property string curHex: (Config.options.appearance.palette.accentColor ?? "").toLowerCase()
                    readonly property var presetSwatches: [
                        { hex: "", col: Appearance.colors.colPrimary, tip: "From wallpaper" },
                        { hex: "#dfc2a5", col: "#dfc2a5", tip: "Warm Sand" },
                        { hex: "#82bca2", col: "#82bca2", tip: "Sage" },
                        { hex: "#9db8d4", col: "#9db8d4", tip: "Mist Blue" },
                        { hex: "#c6a8d4", col: "#c6a8d4", tip: "Dusk" },
                        { hex: "#d99f94", col: "#d99f94", tip: "Clay" }
                    ]
                    readonly property bool isCustomHex: swatchRow.curHex.length > 0
                        && !swatchRow.presetSwatches.some(s => s.hex === swatchRow.curHex)
                    Repeater {
                        model: swatchRow.presetSwatches
                        Item {
                            id: swatchItem
                            required property var modelData
                            readonly property bool chosen: modelData.hex === "" ? swatchRow.curHex === "" : swatchRow.curHex === modelData.hex
                            readonly property bool keyboardFocus: swatchItem.activeFocus && S.DS.keyboardNavActive
                            function pick() {
                                if (!Config.options.appearance.wallpaperTheming.enableAppsAndShell)
                                    return;
                                if (modelData.hex === "")
                                    Quickshell.execDetached([Directories.wallpaperSwitchScriptPath, "--noswitch", "--color", "clear"]);
                                else
                                    Quickshell.execDetached([Directories.wallpaperSwitchScriptPath, "--noswitch", "--color", modelData.hex]);
                            }
                            anchors.verticalCenter: parent.verticalCenter
                            width: 24; height: 24
                            activeFocusOnTab: Config.options.appearance.wallpaperTheming.enableAppsAndShell
                            Keys.onReturnPressed: swatchItem.pick()
                            Keys.onEnterPressed: swatchItem.pick()
                            Keys.onSpacePressed: swatchItem.pick()
                            Rectangle {
                                anchors.centerIn: parent
                                width: swatchItem.chosen ? 24 : 20
                                height: width
                                radius: width * 0.5
                                color: "transparent"
                                border.width: swatchItem.chosen ? 2 : 0
                                border.color: S.DS.inkMain
                            }
                            Rectangle {
                                anchors.centerIn: parent
                                width: swatchItem.chosen ? 16 : 20
                                height: width
                                radius: width * 0.5
                                color: modelData.col
                                border.width: 1
                                border.color: Qt.rgba(1, 1, 1, 0.16)
                                S.TGlyph {
                                    visible: modelData.hex === ""
                                    anchors.centerIn: parent
                                    text: "image"
                                    size: swatchItem.chosen ? 11 : 12
                                    ink: "onAccent"
                                }
                            }
                            S.TFocusRing {
                                shown: swatchItem.keyboardFocus
                                corner: 12
                                outset: 3
                            }
                            S.TTooltip {
                                text: swatchItem.modelData.tip
                                hovered: swatchArea.containsMouse && !swatchArea.pressed
                                below: true
                            }
                            MouseArea {
                                id: swatchArea
                                anchors.fill: parent
                                enabled: Config.options.appearance.wallpaperTheming.enableAppsAndShell
                                hoverEnabled: true
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onPressed: S.DS.markPointer()
                                onClicked: swatchItem.pick()
                            }
                        }
                    }
                    Item {
                        id: customSwatch
                        visible: swatchRow.isCustomHex
                        anchors.verticalCenter: parent.verticalCenter
                        width: 24; height: 24
                        Rectangle {
                            anchors.centerIn: parent
                            width: 24; height: 24; radius: 12
                            color: "transparent"
                            border.width: 2
                            border.color: S.DS.inkMain
                        }
                        Rectangle {
                            anchors.centerIn: parent
                            width: 16; height: 16; radius: 8
                            color: swatchRow.isCustomHex ? swatchRow.curHex : S.DS.accent
                            border.width: 1
                            border.color: Qt.rgba(1, 1, 1, 0.16)
                        }
                        S.TTooltip {
                            text: `Custom (${swatchRow.curHex.toUpperCase()})`
                            hovered: customSwatchArea.containsMouse
                            below: true
                        }
                        MouseArea {
                            id: customSwatchArea
                            anchors.fill: parent
                            hoverEnabled: true
                        }
                    }
                    S.TButton {
                        visible: look.pickerFound
                        anchors.verticalCenter: parent.verticalCenter
                        enabled: Config.options.appearance.wallpaperTheming.enableAppsAndShell && !accentPicker.running
                        icon: "colorize"
                        text: "Pick"
                        variant: "subtle"
                        compact: true
                        onClicked: accentPicker.running = true
                    }
                }
            }
            Item {
                Layout.fillWidth: true
                implicitHeight: 138
                Rectangle {
                    anchors { top: parent.top; left: parent.left; right: parent.right }
                    height: 1
                    color: S.DS.hairlineSoft
                }
                Column {
                    x: 0
                    y: 16
                    width: Math.max(120, parent.width - glassRow.width - 20)
                    spacing: 3
                    S.TText {
                        text: "See-through"
                        role: "row"
                        size: 14
                        wght: 490
                        ink: "main"
                    }
                    S.TText {
                        width: parent.width
                        text: !Appearance.blurBehind
                            ? "Window blur is currently off — picking Clear or Frosted turns it back on"
                            : "How much of the wallpaper shows behind the notch and the panels"
                        role: "meta"
                        size: 12.5
                        ink: "meta"
                        wrapMode: Text.Wrap
                    }
                }
                Row {
                    id: glassRow
                    anchors.right: parent.right
                    anchors.rightMargin: 0
                    y: 14
                    spacing: 12
                    Repeater {
                        model: [
                            { kind: "clear", word: "Clear", see: look.clearAmount, blur: true },
                            { kind: "frosted", word: "Frosted", see: Tacit.frostedSeeThrough, blur: true },
                            { kind: "solid", word: "Solid", see: 0, blur: true }
                        ]
                        TonalGlassChoice {
                            required property var modelData
                            kind: modelData.kind
                            word: modelData.word
                            wallpaper: look.stillPath
                            ground: root.termBase
                            seeThrough: modelData.see
                            blurred: modelData.blur
                            chosen: (look.pendingGlass !== "" ? look.pendingGlass : look.glass) === modelData.kind
                            onPicked: look.setGlass(modelData.kind)
                        }
                    }
                }
            }
        }

        TonalGroup {
            title: "Type"
            ChoiceRow {
                glyph: "format_size"
                label: "Text size"
                description: "Make text smaller or larger across Tacit and your apps"
                options: root.textSizeOptions
                current: root.nearestTextScale()
                onPicked: value => root.setTextScale(value)
            }
            ChoiceRow {
                label: "Interface"
                options: root.fontOptions
                current: Config.options.appearance.fonts.main
                onPicked: value => {
                    const f = Config.options.appearance.fonts;
                    f.main = value;
                    f.title = value;
                    f.numbers = value;
                    f.reading = value;
                    f.expressive = value;
                }
            }
            ChoiceRow {
                label: "Monospace"
                options: root.fontOptions
                current: Config.options.appearance.fonts.monospace
                onPicked: value => Config.options.appearance.fonts.monospace = value
            }
        }

        TonalAdvanced {
            SwitchRow {
                label: "Blur the wallpaper"
                description: "A soft picture behind the desktop instead of a sharp one"
                checked: Config.options.background.showBlur
                onToggled: value => Config.options.background.showBlur = value
            }
            // the bar's frame (modules/ii/frame/ScreenFrame.qml), which lost its switch with the Bar page
            SwitchRow {
                label: "Screen frame"
                description: "A thin band round the edges of the screen, with the windows inside it"
                checked: Config.options.bar.showFrame
                onToggled: value => Config.options.bar.showFrame = value
            }
            SwitchRow {
                label: "Dim windows behind"
                description: "Slightly darkens windows that aren't in focus"
                checked: Config.options.appearance.dimInactive
                onToggled: value => {
                    Config.options.appearance.dimInactive = value;
                    HyprlandConfig.setDimInactive(value);
                }
            }
            SettingRow {
                label: "Lock screen picture"
                description: Config.options.background.lockWall.length > 0
                    ? `${Config.options.background.lockWall.split("/").pop()} · shows after sign-in` : "The same picture as the desktop"
                clickable: false
                control: Row {
                    spacing: 2
                    TextButton {
                        visible: Config.options.background.lockWall.length > 0
                        label: "Use the desktop's"
                        onPressed: Config.options.background.lockWall = ""
                    }
                    TextButton {
                        label: "Choose"
                        onPressed: root.pickFile("A picture for the lock screen", look.pictures.length > 1 ? look.folder : FileUtils.trimFileProtocol(Directories.pictures),
                            path => Config.options.background.lockWall = path)
                    }
                }
            }
            StepperRow {
                visible: look.glass === "clear"
                label: "How clear"
                description: "The share of the wallpaper that shows through when see-through is Clear"
                value: Math.max(10, Math.round(root.seeThroughSetting * 100))
                from: 10
                to: Math.round(Tacit.clearSeeThrough * 100)
                stepSize: 5
                suffix: "%"
                onMoved: value => Config.options.appearance.transparency.backgroundTransparency = value / 100
            }
            // switchwall.sh reads these each time the wallpaper changes
            SwitchRow {
                label: "Colours follow the wallpaper"
                description: "The desktop and apps are recoloured each time the wallpaper changes"
                checked: Config.options.appearance.wallpaperTheming.enableAppsAndShell
                onToggled: value => Config.options.appearance.wallpaperTheming.enableAppsAndShell = value
            }
            SwitchRow {
                visible: Config.options.appearance.wallpaperTheming.enableAppsAndShell
                label: "Other apps follow too"
                description: "Applies your wallpaper colours to other apps on this computer"
                checked: Config.options.appearance.wallpaperTheming.enableQtApps || Config.options.appearance.wallpaperTheming.enableTerminal
                onToggled: value => {
                    Config.options.appearance.wallpaperTheming.enableQtApps = value;
                    Config.options.appearance.wallpaperTheming.enableTerminal = value;
                }
            }
        }
    }
}
