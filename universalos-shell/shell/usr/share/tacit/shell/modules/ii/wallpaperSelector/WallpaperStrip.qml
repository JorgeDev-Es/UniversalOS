import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S

/**
 * The wallpaper selector (CTRL+SUPER+T): a strip docked into the bottom edge, and behind it the
 * whole screen showing the picture pointed at. Enter or a click keeps it (switchwall.sh recolours
 * the desktop from it); Esc, or a click outside the strip, puts back what you had.
 * Dragging the picture on the screen moves the part of it that is shown (kept with the wallpaper, Wallpapers.setFocus).
 * Sources: Yours (pictures used as the wallpaper before, Wallpapers.used), Pictures and Downloads
 * (newest first), Online (OnlineWallpapers; the full picture is downloaded when kept).
 */
Item {
    id: root
    signal closeRequested()

    property bool shown: false
    // Image.sourceSize is in device pixels, so a screen at 1.5x or 2x needs the picture decoded larger
    readonly property real pixelRatio: root.Window.window?.devicePixelRatio ?? 1
    property string source: "yours"
    property int pointed: 0
    property bool searching: false
    property string filter: ""
    readonly property var sources: [
        { "key": "yours", "label": Translation.tr("Yours") },
        { "key": "pictures", "label": Translation.tr("Pictures") },
        { "key": "downloads", "label": Translation.tr("Downloads") },
        { "key": "online", "label": Translation.tr("Online") }
    ]

    // ------------------------------------------------------------------ the pictures
    property var picturesList: []
    property var downloadsList: []
    property var yoursList: []   // Wallpapers.used without the pictures that are gone
    property string onlineState: ""   // "", "looking", or what went wrong
    readonly property var localList: root.source === "yours" ? root.yoursList
        : root.source === "pictures" ? root.picturesList
        : root.source === "downloads" ? root.downloadsList : []
    readonly property var items: {
        if (root.source === "online")
            return OnlineWallpapers.results.map(r => ({ "thumb": r.thumb, "online": r }));
        const f = root.filter.toLowerCase();
        const list = f.length > 0 ? root.localList.filter(p => p.split("/").pop().toLowerCase().includes(f)) : root.localList;
        return list.map(p => ({ "path": p }));
    }
    readonly property var current: root.items[root.pointed] ?? null
    readonly property string previewSource: !root.current ? ""
        : root.current.path ? FileUtils.fileUrl(root.current.path) : (root.current.thumb ?? "")
    readonly property string pointedName: {
        const c = root.current;
        if (!c)
            return "";
        if (c.online)
            return `${c.online.provider} · ${c.online.id}`;
        const parts = c.path.split("/");
        return `${parts.pop()} · ${parts.pop() ?? ""}`;
    }
    // the part of the pointed picture the screen shows, 0..1 (0.5 = the middle); a picture online has none to choose
    readonly property string currentPath: root.current?.path ?? ""
    property real panX: 0.5
    property real panY: 0.5
    function storedFocus() {
        return root.currentPath.length > 0 ? Wallpapers.focusFor(root.currentPath) : Qt.point(0.5, 0.5);
    }
    onCurrentPathChanged: {
        root.panX = root.storedFocus().x;
        root.panY = root.storedFocus().y;
    }
    readonly property string wallpaperNow: Config.options.background.wallpaperPath ?? ""

    // Newest first; Screenshots and Martida (screen captures and review sheets) are not wallpapers.
    Process {
        id: picturesScan
        command: ["bash", "-c", 'find "$1" -maxdepth 3 -type f \\( -iname "*.jpg" -o -iname "*.jpeg" -o -iname "*.png" -o -iname "*.webp" \\) -not -path "*/.*" -not -path "$1/Screenshots/*" -not -path "$1/Martida/*" -printf "%T@\\t%p\\n" | sort -rn | head -150 | cut -f2-', "scan",
            FileUtils.trimFileProtocol(Directories.pictures)]
        stdout: StdioCollector {
            onStreamFinished: {
                root.picturesList = text.split("\n").filter(l => l.length > 0);
                root.picturesLoaded = true;
            }
        }
    }
    Process {
        id: downloadsScan
        command: ["bash", "-c", 'find "$1" -maxdepth 1 -type f \\( -iname "*.jpg" -o -iname "*.jpeg" -o -iname "*.png" -o -iname "*.webp" \\) -printf "%T@\\t%p\\n" | sort -rn | head -150 | cut -f2-', "scan",
            FileUtils.trimFileProtocol(Directories.downloads)]
        stdout: StdioCollector {
            onStreamFinished: {
                root.downloadsList = text.split("\n").filter(l => l.length > 0);
                root.downloadsLoaded = true;
            }
        }
    }
    // Wallpapers.used is never pruned, so a picture deleted or moved since stays in it
    Process {
        id: yoursScan
        stdout: StdioCollector {
            onStreamFinished: {
                root.yoursList = text.split("\n").filter(l => l.length > 0);
                root.yoursLoaded = true;
                if (root.source === "yours")
                    root.pointed = Math.max(0, root.yoursList.indexOf(root.wallpaperNow));
            }
        }
    }
    // the folders are only walked once their tab is first shown
    function scanSource() {
        if (root.source === "pictures" && !picturesScan.running && !root.picturesScanned) {
            root.picturesScanned = true;
            picturesScan.running = true;
        } else if (root.source === "downloads" && !downloadsScan.running && !root.downloadsScanned) {
            root.downloadsScanned = true;
            downloadsScan.running = true;
        }
    }
    property bool picturesScanned: false
    property bool downloadsScanned: false
    property bool picturesLoaded: false
    property bool downloadsLoaded: false
    property bool yoursLoaded: false
    // the empty message waits for the first scan of the tab being shown
    readonly property bool scanning: (root.source === "yours" && !root.yoursLoaded) || (root.source === "pictures" && !root.picturesLoaded) || (root.source === "downloads" && !root.downloadsLoaded)
    Component.onCompleted: {
        root.syncTiles();
        root.scanSource();
        yoursScan.command = ["bash", "-c", 'for p in "$@"; do [ -f "$p" ] && printf "%s\\n" "$p"; done', "scan"].concat(Wallpapers.used);
        yoursScan.running = true;
        strip.forceActiveFocus();
    }

    Connections {
        target: OnlineWallpapers
        function onFetched() {
            root.onlineState = "";
        }
        function onFetchError(message) {
            root.onlineState = message.startsWith("No API key") ? Translation.tr("Needs an API key: %1 in search").arg(Config.options.search.prefix.action + OnlineWallpapers.provider)
                : message.startsWith("curl") ? Translation.tr("Could not reach %1").arg(OnlineWallpapers.provider)
                : Translation.tr("Could not read %1").arg(OnlineWallpapers.provider);
        }
    }
    onSourceChanged: {
        root.scanSource();
        root.pointed = 0;
        root.filter = "";
        root.searching = false;
        if (root.source === "online" && OnlineWallpapers.results.length === 0) {
            root.onlineState = "looking";
            OnlineWallpapers.fetch();
        }
    }

    // the pointed index was for the old list: a new filter starts at its first match
    onFilterChanged: root.pointed = 0

    // What the list shows. A new array as the model would reset the view (back to the start, every
    // tile arriving again) each time more online results come, so only what differs is changed here.
    ListModel { id: tiles }
    function syncTiles() {
        const list = root.items;
        let same = 0;
        while (same < tiles.count && same < list.length
                && tiles.get(same).path === (list[same].path ?? "") && tiles.get(same).thumb === (list[same].thumb ?? ""))
            same++;
        if (same < tiles.count)
            tiles.remove(same, tiles.count - same);
        for (let i = same; i < list.length; i++)
            tiles.append({ "path": list[i].path ?? "", "thumb": list[i].thumb ?? "" });
    }
    onItemsChanged: root.syncTiles()

    // A tile sliding under a resting pointer (the keys scrolled the strip, or it just opened) also
    // sends enter, and would take the pointing from the keys. Only a pointer that moved, seen in
    // the strip's own coordinates, points; the first sighting only notes where it is.
    property point pointerAt: Qt.point(-1, -1)
    function pointerMoved(area) {
        const p = area.mapToItem(strip, area.mouseX, area.mouseY);
        const moved = root.pointerAt.x >= 0 && (p.x !== root.pointerAt.x || p.y !== root.pointerAt.y);
        root.pointerAt = p;
        return moved;
    }

    function move(delta) {
        if (root.items.length === 0)
            return;
        root.pointed = Math.max(0, Math.min(root.items.length - 1, root.pointed + delta));
        list.positionViewAtIndex(root.pointed, ListView.Contain);
        if (root.source === "online" && root.pointed >= root.items.length - 4 && !OnlineWallpapers.loading)
            OnlineWallpapers.nextPage();
    }
    function nextSource(delta) {
        const i = root.sources.findIndex(s => s.key === root.source);
        root.source = root.sources[(i + delta + root.sources.length) % root.sources.length].key;
    }
    function shuffle() {
        if (root.items.length > 1)
            root.pointed = Math.floor(Math.random() * root.items.length);
        list.positionViewAtIndex(root.pointed, ListView.Center);
    }
    function keep() {
        const c = root.current;
        if (!c)
            return;
        if (c.online) {
            const applyTarget = GlobalStates.wallpaperSelectorTarget;
            GlobalStates.wallpaperSelectorTarget = "wallpaper";
            Wallpapers.downloadAndApply(c.online, Appearance.m3colors.darkmode, applyTarget);
        } else if (GlobalStates.wallpaperSelectorTarget === "lockWall") {
            // the old settings panel's "lock screen wallpaper" choice
            Wallpapers.select(c.path, Appearance.m3colors.darkmode, finalPath => {
                Config.options.background.lockWall = finalPath;
                Config.writeNow();
            });
            GlobalStates.wallpaperSelectorTarget = "wallpaper";
        } else {
            const was = root.storedFocus();
            if (Math.abs(root.panX - was.x) > 0.001 || Math.abs(root.panY - was.y) > 0.001)
                Wallpapers.setFocus(c.path, root.panX, root.panY);
            IslandController.wallpaperSet(c.path);
        }
        root.closeRequested();
    }

    // ------------------------------------------------------------------ the screen shows the picture
    Item {
        id: curtain
        anchors.fill: parent
        opacity: root.shown ? 1 : 0
        scale: root.shown ? 1 : 1.03
        Behavior on scale {
            NumberAnimation { duration: Appearance.animationCurves.expressiveSlowSpatialDuration; easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animationCurves.expressiveSlowSpatial }
        }
        Behavior on opacity {
            NumberAnimation { duration: S.DS.dur(S.DS.msLeave) }
        }
        Rectangle {
            anchors.fill: parent
            color: S.DS.baseCool
        }
        // two pictures, the new one fading in over the last, so moving along never flashes empty
        property bool useA: true
        // a picture covering the screen, moved inside it to show the chosen part (WallpaperImage.qml does the same
        // for the desktop); the shape is read from a tiny copy first so the real one is decoded at the covering size
        component PanPic: Item {
            id: pane
            property string src: ""
            property real fx: 0.5
            property real fy: 0.5
            readonly property alias status: img.status
            readonly property real coverW: img.width
            readonly property real coverH: img.height
            anchors.fill: parent
            clip: true
            Image {
                id: probe
                visible: false
                asynchronous: true
                source: pane.src
                sourceSize: Qt.size(64, 64)
            }
            Image {
                id: img
                readonly property real aspect: probe.status === Image.Ready && probe.implicitHeight > 0 ? probe.implicitWidth / probe.implicitHeight : 0
                readonly property bool wide: img.aspect > root.width / root.height
                asynchronous: true
                source: img.aspect > 0 ? pane.src : ""
                sourceSize: Qt.size(Math.ceil(width * root.pixelRatio), Math.ceil(height * root.pixelRatio))
                width: img.wide ? root.height * img.aspect : root.width
                height: img.aspect <= 0 ? root.height : img.wide ? root.height : root.width / img.aspect
                x: -(width - root.width) * pane.fx
                y: -(height - root.height) * pane.fy
            }
        }
        PanPic {
            id: picA
            opacity: curtain.useA ? 1 : 0
            Behavior on opacity {
                NumberAnimation { duration: S.DS.dur(S.DS.msLeave) }
            }
            onStatusChanged: if (status === Image.Ready && !curtain.useA && src === root.previewSource) curtain.useA = true
        }
        PanPic {
            id: picB
            opacity: curtain.useA ? 0 : 1
            Behavior on opacity {
                NumberAnimation { duration: S.DS.dur(S.DS.msLeave) }
            }
            onStatusChanged: if (status === Image.Ready && curtain.useA && src === root.previewSource) curtain.useA = false
        }
        Connections {
            target: root
            function onPreviewSourceChanged() {
                if (root.previewSource.length === 0) {
                    picA.src = "";
                    picB.src = "";
                    return;
                }
                const into = curtain.useA ? picB : picA;
                into.fx = root.storedFocus().x;
                into.fy = root.storedFocus().y;
                into.src = root.previewSource;
                // stepping back to the picture the idle one still holds loads nothing, so no status change comes
                if (into.status === Image.Ready)
                    curtain.useA = into === picA;
            }
        }
        Component.onCompleted: {
            picA.fx = root.storedFocus().x;
            picA.fy = root.storedFocus().y;
            picA.src = root.previewSource;
        }
        // a click outside the strip puts back what you had; a drag moves the picture instead
        MouseArea {
            id: dragArea
            property real downX: 0
            property real downY: 0
            property real fx0: 0.5
            property real fy0: 0.5
            property bool moved: false
            anchors.fill: parent
            cursorShape: dragArea.pressed && dragArea.moved ? Qt.ClosedHandCursor : Qt.ArrowCursor
            onPressed: mouse => {
                dragArea.downX = mouse.x;
                dragArea.downY = mouse.y;
                dragArea.fx0 = root.panX;
                dragArea.fy0 = root.panY;
                dragArea.moved = false;
            }
            onPositionChanged: mouse => {
                if (!dragArea.pressed || root.currentPath.length === 0)
                    return;
                if (!dragArea.moved && Math.hypot(mouse.x - dragArea.downX, mouse.y - dragArea.downY) < 6)
                    return;
                dragArea.moved = true;
                const pane = curtain.useA ? picA : picB;
                const spanX = pane.coverW - root.width;
                const spanY = pane.coverH - root.height;
                // the picture follows the pointer, so the part shown moves the other way
                if (spanX > 1)
                    root.panX = Math.max(0, Math.min(1, dragArea.fx0 - (mouse.x - dragArea.downX) / spanX));
                if (spanY > 1)
                    root.panY = Math.max(0, Math.min(1, dragArea.fy0 - (mouse.y - dragArea.downY) / spanY));
                pane.fx = root.panX;
                pane.fy = root.panY;
            }
            onClicked: if (!dragArea.moved) root.closeRequested()
        }
    }

    // ------------------------------------------------------------------ the strip
    Item {
        id: strip
        readonly property real fillet: 12
        readonly property real fullWidth: Math.min(1180, root.width - 96)
        readonly property real fullHeight: 220
        // Grows out of the bottom edge the way the notch opens out of the top one
        // (IslandContent.qml:153-158): the expressive spatial spring to open, the notch's close
        // curve to fold back. The content is laid out at full size and uncovered as it grows.
        width: root.shown ? strip.fullWidth : 360
        height: root.shown ? strip.fullHeight : 0
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        focus: true
        readonly property int duration: root.shown ? Appearance.animationCurves.expressiveDefaultSpatialDuration : 450
        readonly property list<real> curve: root.shown ? Appearance.animationCurves.expressiveDefaultSpatial : Appearance.animationCurves.emphasizedDecel
        Behavior on width {
            NumberAnimation { duration: strip.duration; easing.type: Easing.BezierSpline; easing.bezierCurve: strip.curve }
        }
        Behavior on height {
            NumberAnimation { duration: strip.duration; easing.type: Easing.BezierSpline; easing.bezierCurve: strip.curve }
        }

        function cancelSearch() {
            root.searching = false;
            root.filter = "";
            searchField.text = "";
            if (root.source === "online" && OnlineWallpapers.query !== "") {
                OnlineWallpapers.query = "";
                root.onlineState = "looking";
                root.pointed = 0;
                OnlineWallpapers.fetch();
            }
            strip.forceActiveFocus();
        }

        Keys.onPressed: event => {
            if (event.key === Qt.Key_Escape) {
                if (root.searching) {
                    strip.cancelSearch();
                } else {
                    root.closeRequested();
                }
            } else if (event.key === Qt.Key_Left) {
                root.move(-1);
            } else if (event.key === Qt.Key_Right) {
                root.move(1);
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                root.keep();
            } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
                root.nextSource(event.key === Qt.Key_Backtab ? -1 : 1);
            } else if (event.text.length === 1 && event.text.trim().length === 1 && !(event.modifiers & Qt.ControlModifier)) {
                root.searching = true;
                searchField.text = event.text;
                searchField.forceActiveFocus();
            } else {
                return;
            }
            event.accepted = true;
        }

        MouseArea {   // the strip keeps its clicks off the curtain
            anchors.fill: parent
            // a mouse wheel notch is 120; a touchpad sends many small ones, a step for each 120
            property real wheelSum: 0
            onWheel: wheel => {
                wheelSum -= wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.angleDelta.x;
                const steps = Math.trunc(wheelSum / 120);
                if (steps !== 0) {
                    wheelSum -= steps * 120;
                    root.move(steps);
                }
            }
        }

        DockedRect {
            anchors.fill: parent
            edge: "bottom"
            cornerRadius: S.DS.rWindow
            fillet: strip.fillet
            color: Qt.alpha(S.DS.baseWarm, 0.96)
        }

        Item {
            id: clipper
            anchors.fill: parent
            clip: true
        Item {
            id: body
            width: strip.fullWidth
            height: strip.fullHeight
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            opacity: root.shown ? 1 : 0
            Behavior on opacity {
                SequentialAnimation {
                    PauseAnimation { duration: root.shown ? 120 : 0 }
                    NumberAnimation { duration: S.DS.dur(S.DS.msLeave); easing.type: Easing.BezierSpline; easing.bezierCurve: S.DS.easeArrive }
                }
            }

        // Source switcher on Stratum TSegmented (no 4px dot indicators under text)
        S.TSegmented {
            x: 22
            y: 14
            model: root.sources
            currentIndex: Math.max(0, root.sources.findIndex(s => s.key === root.source))
            onActivated: idx => {
                if (root.sources[idx])
                    root.source = root.sources[idx].key;
            }
        }

        // the picture pointed at, or the recessed Stratum search; then search & shuffle
        Row {
            anchors.right: parent.right
            anchors.rightMargin: 22
            y: 14
            height: 30
            spacing: 10
            S.TText {
                visible: !root.searching
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, 420)
                elide: Text.ElideMiddle
                text: root.pointedName
                role: "meta"
                size: 13
                ink: "meta"
            }
            Item {
                visible: root.searching
                anchors.verticalCenter: parent.verticalCenter
                width: 300
                height: 30

                S.MaterialSurface {
                    anchors.fill: parent
                    radius: S.DS.rControl
                    role: 0
                    fillColor: S.DS.washWell
                    edgeColor: searchField.activeFocus ? Qt.rgba(1, 1, 1, 0.16) : S.DS.hairlineSoft
                    hovered: searchField.activeFocus
                }

                S.TText {
                    visible: searchField.text.length === 0
                    anchors.left: parent.left
                    anchors.leftMargin: 10
                    anchors.right: parent.right
                    anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.verticalCenterOffset: opticalDy
                    opticalCenter: true
                    elide: Text.ElideRight
                    text: root.source === "online" ? Translation.tr("Search online, Enter to look") : Translation.tr("Search by name")
                    role: "meta"
                    size: 13
                    ink: "faint"
                }

                TextInput {
                    id: searchField
                    renderType: Text.NativeRendering
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    verticalAlignment: TextInput.AlignVCenter
                    font.family: S.DS.fontMain
                    font.pixelSize: 13
                    font.hintingPreference: Font.PreferNoHinting
                    color: S.DS.inkMain
                    selectionColor: Qt.alpha(S.DS.accent, 0.28)
                    selectedTextColor: S.DS.inkMain
                    clip: true
                    onTextChanged: if (root.source !== "online") root.filter = text
                    onAccepted: {
                        if (root.source === "online") {
                            OnlineWallpapers.query = text;
                            root.onlineState = "looking";
                            root.pointed = 0;   // the new results start at the first, as a new filter does
                            root.searching = false;
                            OnlineWallpapers.fetch();
                        }
                        strip.forceActiveFocus();
                    }
                    Keys.onEscapePressed: strip.cancelSearch()
                }
            }
            S.TButton {
                anchors.verticalCenter: parent.verticalCenter
                variant: root.searching ? "subtle" : "word"
                pill: true
                compact: true
                icon: "search"
                onClicked: {
                    if (root.searching) {
                        strip.cancelSearch();
                    } else {
                        root.searching = true;
                        searchField.forceActiveFocus();
                    }
                }
            }
            S.TButton {
                anchors.verticalCenter: parent.verticalCenter
                variant: "word"
                pill: true
                compact: true
                icon: "shuffle"
                onClicked: root.shuffle()
            }
        }

        // the pictures
        ListView {
            id: list
            x: 12
            y: 58
            width: strip.fullWidth - 24
            height: 124
            clip: true
            orientation: ListView.Horizontal
            spacing: 14
            leftMargin: 12
            rightMargin: 12
            model: tiles
            boundsBehavior: Flickable.StopAtBounds
            delegate: Item {
                id: cell
                required property string path
                required property string thumb
                required property int index
                readonly property bool isPointed: cell.index === root.pointed
                width: 184
                height: 124
                opacity: 0
                transform: Translate { id: arrive; y: 10 }
                Component.onCompleted: arriveAnim.start()
                SequentialAnimation {
                    id: arriveAnim
                    PauseAnimation { duration: 160 + Math.min(cell.index, 8) * 35 }
                    ParallelAnimation {
                        NumberAnimation { target: cell; property: "opacity"; to: 1; duration: Appearance.animationCurves.expressiveEffectsDuration; easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animationCurves.expressiveEffects }
                        NumberAnimation { target: arrive; property: "y"; to: 0; duration: Appearance.animationCurves.expressiveDefaultSpatialDuration; easing.type: Easing.BezierSpline; easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial }
                    }
                }
                Item {
                    id: frame
                    width: 184
                    height: 104
                    anchors.verticalCenter: parent.verticalCenter
                    scale: cell.isPointed ? 1.05 : 1.0
                    Behavior on scale {
                        NumberAnimation { duration: S.DS.dur(160); easing.type: Easing.BezierSpline; easing.bezierCurve: S.DS.easeArrive }
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: S.DS.rCard
                        color: S.DS.washWell
                    }
                    Loader {
                        id: picture
                        anchors.fill: parent
                        visible: false
                        // decoded at card size, straight from the picture (JPEG decodes scaled)
                        sourceComponent: Image {
                            source: cell.path ? FileUtils.fileUrl(cell.path) : cell.thumb
                            asynchronous: true
                            sourceSize: Qt.size(368, 208)
                            fillMode: Image.PreserveAspectCrop
                        }
                    }
                    Rectangle {
                        id: pictureMask
                        anchors.fill: parent
                        radius: S.DS.rCard
                        visible: false
                        layer.enabled: true
                    }
                    MultiEffect {
                        anchors.fill: parent
                        source: picture
                        maskEnabled: true
                        maskSource: pictureMask
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: S.DS.rCard
                        color: "transparent"
                        border.width: 1
                        border.color: cell.isPointed ? Qt.alpha(S.DS.accent, 0.78) : S.DS.hairlineSoft
                    }
                    // the wallpaper you have now
                    Rectangle {
                        visible: cell.path === root.wallpaperNow
                        anchors.left: parent.left
                        anchors.bottom: parent.bottom
                        anchors.margins: 7
                        width: 22
                        height: 22
                        radius: 11
                        color: S.DS.accent
                        S.TGlyph {
                            anchors.centerIn: parent
                            text: "check"
                            size: 14
                            ink: "onAccent"
                        }
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: if (root.pointerMoved(this))
                        root.pointed = cell.index
                    onPositionChanged: if (root.pointerMoved(this))
                        root.pointed = cell.index
                    onClicked: {
                        root.pointed = cell.index;
                        root.keep();
                    }
                }
            }
        }

        // nothing to show
        Column {
            visible: root.items.length === 0 && !root.scanning
            anchors.centerIn: list
            spacing: 10
            S.TText {
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.source === "online"
                    ? (root.onlineState === "looking" || OnlineWallpapers.loading ? Translation.tr("Looking…") : root.onlineState || Translation.tr("Nothing found"))
                    : root.filter.length > 0 ? Translation.tr("No picture is called that") : Translation.tr("No pictures here")
                role: "row"
                size: 14
                ink: "sec"
            }
            S.TButton {
                visible: root.source === "online" && root.onlineState !== "" && root.onlineState !== "looking" && !OnlineWallpapers.loading
                anchors.horizontalCenter: parent.horizontalCenter
                variant: "subtle"
                pill: true
                compact: true
                text: Translation.tr("Retry")
                onClicked: {
                    root.onlineState = "looking";
                    OnlineWallpapers.fetch();
                }
            }
        }

        S.TText {
            x: 24
            y: 190
            text: Translation.tr("Enter keeps it · Esc goes back · ← → to look through · Tab for the next source")
                + (root.currentPath.length > 0 ? " · " + Translation.tr("Drag the picture to choose the part") : "")
            role: "meta"
            size: 13
            ink: "meta"
        }
        }
        }
    }
}
