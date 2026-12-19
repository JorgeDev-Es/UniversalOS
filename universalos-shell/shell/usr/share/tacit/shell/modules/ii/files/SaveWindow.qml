import QtQuick
import QtQuick.Layouts
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.stratum as S

/**
 * Save As for another app (the file-chooser portal, `files save` / `files savefolder`): a strip
 * docked into the bottom edge, grown and folded like the wallpaper filmstrip (WallpaperStrip.qml). The name with the part before the extension selected, the
 * folders Save As used last as chips, "Other folder" for a folder browser inside the window, and
 * Save. A name already in the folder asks Replace / Keep both. The answer goes back over the pick
 * protocol (Files.pickDone): the full path, or [] on Cancel or close. Files writes nothing.
 * The owner's pick 2026-09-30: the save card's parts, "like the one when changing wallpaper".
 * A layer surface: it grows upward when the folder browser opens (a toplevel keeps its first size).
 */
PanelWindow {
    id: win

    property string folder: Files.home
    readonly property bool forFolder: Files.picking?.dir === true
    property string name: Files.picking?.name ?? ""
    property bool browsing: false
    property bool asking: false
    property bool answered: false

    anchors.bottom: true
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell:saveAs"
    // the answer is asked for: the keys stay here until Save or Cancel, as the password request's do
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    color: "transparent"
    // One fixed surface, as large as the strip can grow (plus the coves the DockedRect draws outside
    // its width); only the strip takes input. Resizing the surface itself on every change was janky.
    implicitWidth: strip.wideWidth + 2 * strip.fillet
    implicitHeight: 700
    mask: Region { item: strip }
    visible: true
    signal closing()

    // the folder the request named first, then where Save As went lately, then the usual places
    readonly property var chips: {
        const seen = new Set(), out = [];
        for (const f of [win.startFolder].concat(Files.saveFolders, [Files.places[2].path, Files.places[1].path, Files.places[6].path])) {
            const p = Files.trim(f ?? "");
            if (p.length > 0 && !seen.has(p)) { seen.add(p); out.push(p); }
        }
        return out.slice(0, 4);
    }
    property string startFolder: ""

    readonly property string trimmed: win.name.trim()
    readonly property bool nameOk: win.trimmed.length > 0 && win.trimmed !== "." && win.trimmed !== ".." && !win.trimmed.includes("/")
    // what is already in the folder, for "already here"
    property var names: ({})
    property var dirs: ({})
    readonly property bool taken: win.nameOk && win.names[win.trimmed] === true
    readonly property bool isFolder: win.nameOk && win.dirs[win.trimmed] === true
    readonly property bool ready: win.forFolder || (win.nameOk && !win.isFolder)
    readonly property string target: (win.folder === "/" ? "" : win.folder) + "/" + win.trimmed

    FolderListModel {
        id: here
        folder: FileUtils.folderUrl(win.folder)   // a #, ? or %XX in a name otherwise lists another folder
        showDirs: true
        showDirsFirst: true
        showDotAndDotDot: false
        showHidden: true
        onStatusChanged: if (status === FolderListModel.Ready) win.relist()
        onCountChanged: win.relist()
    }
    function relist() {
        let n = ({}), d = ({});
        for (let i = 0; i < here.count; i++) {
            const nm = here.get(i, "fileName") + "";
            n[nm] = true;
            if (here.get(i, "fileIsDir"))
                d[nm] = true;
        }
        win.names = n;
        win.dirs = d;
    }

    // "name 2", "name 3" ... as the job runner's keep_name does (scripts/files/job.sh): before a file's extension, its last
    // dot-word or .tar.<x> as Rename many takes it ("notes 2.markdown", "x 2.tar.gz"); a folder has none
    function keepName(nm) {
        if (win.names[nm] !== true)
            return nm;
        const m = win.dirs[nm] === true ? null : /^(.+?)(\.tar\.[^.\s]+|\.[^.\s]+)$/.exec(nm);
        const stem = m ? m[1] : nm, ext = m ? m[2] : "";
        let k = 2;
        while (win.names[`${stem} ${k}${ext}`] === true)
            k++;
        return `${stem} ${k}${ext}`;
    }
    function go(path) {
        win.folder = Files.trim(path);
        win.asking = false;
    }
    function answer(paths) {
        if (win.answered)
            return;
        win.answered = true;
        if (paths.length > 0)
            Files.savedIn(win.folder);
        Files.pickDone(paths);
        strip.shown = false;   // folds back, then the window goes
        foldTimer.restart();
    }
    Timer {
        id: foldTimer
        interval: 450
        onTriggered: win.visible = false
    }
    function accept() {
        if (!win.ready)
            return;
        if (win.forFolder)
            win.answer([win.folder]);
        else if (win.taken)
            win.asking = true;
        else
            win.answerFree(win.target, false);
    }
    function keepBoth() {
        win.answerFree((win.folder === "/" ? "" : win.folder) + "/" + win.keepName(win.trimmed), true);
    }
    // A name goes back only once the disk says it is free: the list is the folder model's, which still holds the last
    // folder's names while a slow one is read and none where Files can't list it (Files.cantList), and the app writes
    // over whatever is at the path it is given. A name found taken joins the list's: Save asks Replace / Keep both,
    // Keep both takes its next number.
    function answerFree(path, keeping) {
        if (onDisk.running)
            return;
        onDisk.path = path;
        onDisk.keeping = keeping;
        onDisk.running = true;
    }
    Process {
        id: onDisk
        property string path: ""
        property bool keeping: false
        command: ["bash", "-c", '[ -d "$1" ] && exit 2; { [ -e "$1" ] || [ -L "$1" ]; } && exit 1; exit 0', "_", onDisk.path]
        onExited: (code, status) => {
            if (code === 0) {
                win.answer([onDisk.path]);
                return;
            }
            const nm = onDisk.path.slice(onDisk.path.lastIndexOf("/") + 1);
            win.names = Object.assign({}, win.names, { [nm]: true });
            if (code === 2)
                win.dirs = Object.assign({}, win.dirs, { [nm]: true });
            if (onDisk.keeping)
                win.keepBoth();
            else
                win.asking = code !== 2;
        }
    }

    Component.onCompleted: {
        win.folder = win.startFolder.length > 0 ? win.startFolder : (win.chips[0] ?? Files.home);
        focusTimer.restart();
    }
    onVisibleChanged: {
        if (!visible) {
            if (!win.answered) {
                win.answered = true;
                Files.pickDone([]);
            }
            win.closing();
            win.destroy();
        }
    }
    // a moment late: the window takes its own focus as it maps
    Timer {
        id: focusTimer
        interval: 250
        onTriggered: {
            if (win.forFolder)
                return;
            field.forceActiveFocus();
            const dot = win.name.lastIndexOf(".");
            field.select(0, dot > 0 ? dot : win.name.length);
        }
    }

    // Action pill backed by Stratum TButton (signature preserved for save-as-taken.test.mjs).
    component Pill: S.TButton {
        id: pill
        property string label
        property bool main: false
        property bool danger: false
        property bool enabledPill: true
        text: pill.label
        pill: true
        variant: pill.main ? "primary" : pill.danger ? "risk" : "word"
        enabled: pill.enabledPill
    }
    // Folder destination chip using Stratum TFilterChip (borderless washActive selection, no indicator dot).
    component Chip: S.TFilterChip {
        id: chip
        property bool on: false
        active: chip.on
    }
    // Folder browser row backed by Stratum borderless washActive / washHover (name preserved for files-cant-list.test.mjs).
    component Row2: Item {
        id: r
        property string glyph
        property string label
        property bool on: false
        property bool dim: false
        signal clicked()
        width: parent?.width ?? 0
        height: 36

        S.MaterialSurface {
            anchors.fill: parent
            radius: S.DS.rControl
            role: 1
            fillColor: r.on ? S.DS.washActive : (rArea.containsMouse && !r.dim ? S.DS.washHover : "transparent")
            hovered: rArea.containsMouse && !r.dim
            pressed: rArea.pressed && !r.dim
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            spacing: 8
            S.TGlyph { text: r.glyph; size: 17; ink: r.on ? "accent" : r.dim ? "faint" : "sec" }
            S.TText {
                Layout.fillWidth: true
                text: r.label
                elide: Text.ElideRight
                role: "row"
                size: 14
                wght: r.on ? 540 : 450
                ink: r.dim ? "meta" : "main"
            }
        }
        MouseArea {
            id: rArea
            anchors.fill: parent
            hoverEnabled: !r.dim
            cursorShape: r.dim ? Qt.ArrowCursor : Qt.PointingHandCursor
            onPressed: S.DS.markPointer()
            onClicked: r.clicked()
        }
    }

    Item {
        id: strip
        property bool shown: false
        readonly property real fillet: 12
        readonly property real compactWidth: 720
        // the space other folders need: wide enough for real names, tall enough for a folder's worth
        readonly property real wideWidth: 1040
        readonly property real fullWidth: win.browsing ? strip.wideWidth : strip.compactWidth
        readonly property real fullHeight: column.implicitHeight + 40
        // Grows out of the bottom edge as the wallpaper filmstrip does (WallpaperStrip.qml): the
        // notch's spring to open and to widen for other folders, its close curve to fold back; the
        // content follows the strip's width and is uncovered as it grows.
        width: strip.shown ? strip.fullWidth : 360
        height: strip.shown ? strip.fullHeight : 0
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        focus: true
        readonly property int duration: strip.shown ? Appearance.animationCurves.expressiveDefaultSpatialDuration : 450
        readonly property list<real> curve: strip.shown ? Appearance.animationCurves.expressiveDefaultSpatial : Appearance.animationCurves.emphasizedDecel
        Behavior on width {
            NumberAnimation { duration: strip.duration; easing.type: Easing.BezierSpline; easing.bezierCurve: strip.curve }
        }
        Behavior on height {
            NumberAnimation { duration: strip.duration; easing.type: Easing.BezierSpline; easing.bezierCurve: strip.curve }
        }
        Component.onCompleted: strip.shown = true

        Keys.onPressed: event => {   // Escape, and Enter for a folder, without a name field to take them
            if (event.key === Qt.Key_Escape) {
                if (win.asking) win.asking = false;
                else win.answer([]);
                event.accepted = true;
            } else if (win.forFolder && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) {
                win.accept();
                event.accepted = true;
            }
        }

        DockedRect {
            anchors.fill: parent
            edge: "bottom"
            cornerRadius: S.DS.rWindow
            fillet: strip.fillet
            // solid Stratum warm surface: sits over another app's own glass
            color: Qt.alpha(S.DS.baseWarm, 0.96)
        }

        Item {
            id: clipper
            anchors.fill: parent
            clip: true
            Item {
                width: strip.width
                height: strip.fullHeight
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                opacity: strip.shown ? 1 : 0
                Behavior on opacity {
                    SequentialAnimation {
                        PauseAnimation { duration: strip.shown ? 120 : 0 }
                        NumberAnimation { duration: S.DS.dur(S.DS.msLeave); easing.type: Easing.BezierSpline; easing.bezierCurve: S.DS.easeArrive }
                    }
                }

        ColumnLayout {
            id: column
            anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 26; rightMargin: 26; topMargin: 20 }
            spacing: 14

            RowLayout {   // what is asked, and for whom; the folder browser on request
                spacing: 10
                S.TGlyph { text: win.forFolder ? "drive_folder_upload" : "download"; size: 20; ink: "accent" }
                S.TText { text: win.forFolder ? "Save here" : "Save"; role: "section"; size: 16; wght: 540; ink: "main" }
                S.TText {
                    Layout.fillWidth: true
                    text: (Files.picking?.asker ?? "").length > 0 ? `for ${Files.picking.asker}` : ""
                    elide: Text.ElideRight
                    role: "row"
                    size: 14
                    ink: "meta"
                }
                S.TButton {
                    variant: "word"
                    compact: true
                    text: win.browsing ? "Fewer" : "Other folder"
                    icon: win.browsing ? "expand_less" : "expand_more"
                    onClicked: win.browsing = !win.browsing
                }
            }

            RowLayout {   // the name, and the answer
                spacing: 8
                Item {
                    visible: !win.forFolder
                    Layout.fillWidth: true
                    Layout.preferredHeight: 42

                    S.MaterialSurface {
                        anchors.fill: parent
                        radius: S.DS.rControl
                        role: 0
                        fillColor: S.DS.washWell
                        edgeColor: (win.taken || win.isFolder)
                            ? Qt.alpha(S.DS.risk, 0.65)
                            : field.activeFocus ? Qt.rgba(1, 1, 1, 0.16) : S.DS.hairlineSoft
                        hovered: field.activeFocus
                    }

                    S.TFocusRing {
                        shown: field.activeFocus && !win.taken && !win.isFolder
                        corner: S.DS.rControl
                    }

                    TextInput {
                        id: field
                        renderType: Text.NativeRendering
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        verticalAlignment: TextInput.AlignVCenter
                        font.family: S.DS.fontMain
                        font.pixelSize: 15
                        font.hintingPreference: Font.PreferNoHinting
                        clip: true
                        text: win.name
                        color: (win.taken || win.isFolder) ? S.DS.risk : S.DS.inkMain
                        selectionColor: Qt.alpha(S.DS.accent, 0.28)
                        selectedTextColor: S.DS.inkMain
                        onTextChanged: {
                            if (win.name !== text) {
                                win.name = text;
                                win.asking = false;
                            }
                        }
                        Keys.onPressed: event => {
                            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                win.accept();
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Escape) {
                                if (win.asking) win.asking = false;
                                else win.answer([]);
                                event.accepted = true;
                            }
                        }
                    }
                }
                S.TText {   // a folder only: where it goes, in place of a name
                    visible: win.forFolder
                    Layout.fillWidth: true
                    text: win.folder === Files.home ? "Home"
                        : win.folder.startsWith(Files.home + "/") ? "Home › " + win.folder.substring(Files.home.length + 1).split("/").join(" › ")
                        : Files.placeName(win.folder)
                    elide: Text.ElideMiddle
                    role: "row"
                    size: 15
                    ink: "main"
                }
                Pill { label: "Cancel"; onClicked: win.asking ? (win.asking = false) : win.answer([]) }
                Pill { visible: win.asking; label: "Keep both"; onClicked: win.keepBoth() }
                Pill { visible: win.asking; label: "Replace"; main: true; onClicked: win.answer([win.target]) }
                Pill { visible: !win.asking; label: "Save"; main: true; enabledPill: win.ready; onClicked: win.accept() }
            }

            RowLayout {   // where: the folders Save As used last, or the clash
                spacing: 8
                Flow {
                    visible: !win.asking
                    Layout.fillWidth: true
                    Layout.preferredHeight: 30
                    spacing: 8
                    Repeater {
                        model: win.chips
                        Chip {
                            required property string modelData
                            label: Files.placeName(modelData)
                            on: win.folder === modelData
                            onClicked: win.go(modelData)
                        }
                    }
                    Chip {   // the folder shown when it is none of the chips
                        visible: !win.chips.includes(win.folder)
                        label: Files.placeName(win.folder)
                        on: true
                    }
                }
                RowLayout {
                    visible: win.asking
                    Layout.fillWidth: true
                    Layout.preferredHeight: 34
                    spacing: 8
                    S.TGlyph { text: "error"; size: 18; ink: "risk" }
                    S.TText {
                        Layout.fillWidth: true
                        text: `${win.trimmed} is already in ${Files.placeName(win.folder)}`
                        elide: Text.ElideMiddle
                        role: "row"
                        size: 14
                        ink: "risk"
                    }
                }
            }

            Item {   // the folder browser, only when asked for
                visible: win.browsing
                Layout.fillWidth: true
                Layout.preferredHeight: 360
                Rectangle {   // a hairline between the question and the folders
                    anchors.left: parent.left
                    anchors.right: parent.right
                    height: 1
                    color: S.DS.hairlineSoft
                }
                RowLayout {
                    anchors.fill: parent
                    anchors.topMargin: 10
                    spacing: 8
                    ListView {   // places and your pinned folders
                        Layout.preferredWidth: 200
                        Layout.fillHeight: true
                        clip: true
                        spacing: 2
                        model: Files.places.map(p => ({ "path": p.path, "name": Files.placeName(p.path), "glyph": p.glyph })).concat(Files.pins.filter(p => !Files.places.some(x => x.path === p)).map(p => ({ "path": p, "name": Files.placeName(p), "glyph": "push_pin" })))
                        delegate: Row2 {
                            required property var modelData
                            glyph: modelData.glyph
                            label: modelData.name
                            on: win.folder === modelData.path
                            onClicked: win.go(modelData.path)
                        }
                    }
                    ListView {   // this folder: folders to go into; files shown dim, a click takes the name
                        id: listing
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        spacing: 2
                        header: Row2 {
                            width: listing.width
                            visible: win.folder !== "/"
                            height: visible ? 34 : 0
                            glyph: "arrow_upward"
                            label: `Up to ${Files.placeName(Files.parent(win.folder))}`
                            onClicked: win.go(Files.parent(win.folder))
                        }
                        model: Files.cantList(win.folder).length > 0 ? null : here   // Qt gives another folder's there, or none
                        footer: StyledText {   // a folder Qt can't list (Files.cantList), where its rows would be
                            width: listing.width
                            height: visible ? 38 : 0
                            visible: text.length > 0
                            leftPadding: 10
                            verticalAlignment: Text.AlignVCenter
                            text: Files.cantList(win.folder)
                            elide: Text.ElideRight
                            font.pixelSize: 14
                            color: Appearance.colors.colSubtext
                        }
                        delegate: Row2 {
                            required property string fileName
                            required property string filePath
                            required property bool fileIsDir
                            width: listing.width
                            glyph: fileIsDir ? "folder" : "draft"
                            label: fileName
                            dim: !fileIsDir
                            onClicked: {
                                if (fileIsDir)
                                    win.go(FileUtils.listedPath(filePath));
                                else if (!win.forFolder) {
                                    win.name = fileName;
                                    focusTimer.restart();
                                }
                            }
                        }
                    }
                }
            }
        }
            }
        }
    }
}
