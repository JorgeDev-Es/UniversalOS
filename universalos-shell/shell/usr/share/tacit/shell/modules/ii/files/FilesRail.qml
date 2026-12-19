import QtQuick
import Quickshell.Io
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.stratum as S

/**
 * Pinax Stratum Plane -1 Rail (228px expanded / 56px compact):
 * Ancestor-aware place highlighting, drag-and-drop pin/move targets, live devices with eject,
 * and Trash anchored cleanly at the foot.
 */
Item {
    id: rail

    property string folder: ""
    property bool compact: false
    property string ejectingPath: ""
    property bool inTrash: false
    signal go(string path)
    signal placeActions(string name, string path, real x, real y)
    signal toggle()
    signal droppedOn(string path, var urls, int modifiers, bool internal)
    signal device(var dev)
    signal eject(var dev)
    signal deviceActions(var dev, real x, real y)
    signal recent()
    property bool recentShown: false
    signal shelf()
    property bool shelfShown: false
    signal now(var item)
    signal largeOld()
    property bool largeOldShown: false
    signal phone()
    property bool phoneShown: false

    property int arrivalsTick: 0
    Connections { target: Recents; function onItemsChanged() { rail.arrivalsTick++; } }

    property bool diskTight: false
    readonly property int diskPct: IslandController.diskPct
    onDiskPctChanged: { if (diskPct >= 85) diskTight = true; else if (diskPct < 80) diskTight = false; }
    Component.onCompleted: diskTight = IslandController.diskPct >= 85

    // What is happening this minute
    property int nowTick: 0
    property var nowItems: {
        rail.nowTick;
        const t = Date.now();
        let items = [];
        for (const j of Jobs.running)
            items.push({ "kind": "job", "glyph": j.kind === "download" ? "downloading" : "sync", "text": Jobs.label(j), "job": j });
        for (const r of Recents.items)
            if ((r.kind === "download" || r.kind === "screenshot") && t - r.at < 90000 && !Jobs.running.some(j => j.kind === "download" && j.name === r.text))
                items.push({ "kind": "file", "glyph": r.kind === "screenshot" ? "screenshot_monitor" : "download_done", "text": r.text, "path": r.path });
        for (const d of Devices.list)
            if (d.at && t - d.at < 90000)
                items.push({ "kind": "device", "glyph": Devices.glyphFor(d), "text": `${Devices.nameFor(d)} appeared`, "dev": d });
        return items.slice(0, 4);
    }
    Timer { interval: 15000; running: (rail.Window.window?.visible ?? true) && rail.nowItems.length > 0; repeat: true; onTriggered: rail.nowTick++ }

    readonly property var ownPins: Files.pins.filter(p => !Files.places.some(x => x.path === p))

    // Longest-prefix active place resolution so nested folders (/home/u/Documents/Studio) highlight Documents!
    readonly property string activePlacePath: {
        if (rail.phoneShown || rail.recentShown || rail.shelfShown || rail.largeOldShown || rail.inTrash)
            return "";
        const f = (rail.folder ?? "").replace(/\/+$/, "");
        if (!f) return "";
        const candidates = Files.places.map(x => x.path).concat(rail.ownPins);
        let best = "";
        for (const p of candidates) {
            const c = (p ?? "").replace(/\/+$/, "");
            if (!c) continue;
            if (f === c || f.startsWith(c + "/")) {
                if (c.length > best.length) best = c;
            }
        }
        return best;
    }

    implicitWidth: rail.compact ? S.DS.railFoldedW : S.DS.railExpandedW
    readonly property real expandT: Math.max(0.0, Math.min(1.0, (width - S.DS.railFoldedW) / Math.max(1, S.DS.railExpandedW - S.DS.railFoldedW)))
    readonly property real labelAlpha: Math.max(0.0, Math.min(1.0, (expandT - 0.15) / 0.60))
    readonly property real compactAlpha: Math.max(0.0, Math.min(1.0, 1.0 - expandT * 2.5))
    clip: expandT > 0.005 && expandT < 0.995

    // Constant 24px height prevents ANY vertical reflow/drift of icons during horizontal rail expansion
    component SectionLabel: Item {
        property string text: ""
        width: parent.width
        height: visible ? 24 : 0
        clip: true
        Rectangle {
            visible: rail.compactAlpha > 0.01
            opacity: rail.compactAlpha * 0.75
            x: Math.round((S.DS.railFoldedW - width) * 0.5)
            anchors.verticalCenter: parent.verticalCenter
            width: 16
            height: 1
            radius: 0.5
            color: S.DS.hairlineSoft
        }
        S.TText {
            visible: rail.labelAlpha > 0.01
            opacity: rail.labelAlpha
            x: 22
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 4
            text: parent.text
            role: "meta"
            size: 11
            wght: 560
            ink: "meta"
        }
    }

    component Place: Item {
        id: place
        property string glyph: ""
        property string label: ""
        property string context: ""
        property bool current: false
        property bool fresh: false
        property string dropPath: ""
        property bool dropParks: false
        readonly property bool hovered: rowItem.hovered
        readonly property bool folded: rail.compact
        signal picked()
        signal menu(real x, real y)

        width: parent.width
        height: rowItem.implicitHeight

        S.TRailRow {
            id: rowItem
            anchors.fill: parent
            icon: place.glyph
            text: place.label
            badge: place.context
            dotColor: place.fresh ? S.DS.accent : "transparent"
            active: place.current
            folded: rail.compact
            expandProgress: rail.expandT
            onClicked: place.picked()
        }

        // Right-click context menu handler
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.RightButton
            onClicked: mouse => {
                const p = place.mapToItem(rail, mouse.x, mouse.y);
                place.menu(p.x, p.y);
            }
        }

        DropArea {
            id: drop
            anchors.fill: parent
            enabled: place.dropPath.length > 0 || place.dropParks
            keys: ["text/uri-list"]
            onDropped: d => {
                d.accept();
                if (place.dropParks) DropShelf.addItems(d.urls ?? []);
                else rail.droppedOn(place.dropPath, d.urls ?? [], d.keyboardModifiers, d.source !== null);
            }
        }

        Rectangle {
            anchors { fill: parent; leftMargin: 8; rightMargin: 8; topMargin: 1; bottomMargin: 1 }
            visible: drop.containsDrag
            radius: S.DS.rControl
            color: Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.12)
            border.width: 1.5
            border.color: S.DS.accent
        }
    }

    // Drop folder onto rail background to pin
    Process {
        id: dropped
        stdout: StdioCollector {
            onStreamFinished: {
                for (const p of text.split("\n"))
                    if (p.length > 0) Files.pin(p);
            }
        }
    }
    DropArea {
        anchors.fill: parent
        keys: ["text/uri-list"]
        onDropped: drop => {
            drop.accept();
            const paths = (drop.urls ?? []).map(u => {
                const s = u.toString();
                try { return FileUtils.trimFileProtocol(decodeURIComponent(s)); }
                catch (e) { return FileUtils.trimFileProtocol(s); }
            });
            dropped.running = false;
            dropped.command = ["sh", "-c", 'for p in "$@"; do [ -d "$p" ] && echo "$p"; done', "sh"].concat(paths);
            dropped.running = true;
        }
    }

    // Arena Rail header: quiet Places label + fold toggle (adapts cleanly to Headband vs corner Buttons)
    Item {
        id: railTop
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.topMargin: S.DS.cornerTopInset
        height: 36

        S.TText {
            visible: rail.labelAlpha > 0.01
            opacity: rail.labelAlpha
            x: 22
            anchors.verticalCenter: parent.verticalCenter
            text: "Files"
            role: "section"
            size: 16
            wght: 560
            ink: "main"
        }

        S.TButton {
            // Centered in folded rail (82px) directly under middle disc; 14px right inset when expanded
            x: rail.compact ? Math.round((parent.width - width) * 0.5) : Math.round(parent.width - width - 14)
            anchors.verticalCenter: parent.verticalCenter
            icon: rail.compact ? "left_panel_open" : "left_panel_close"
            variant: "word"
            compact: true
            tooltip: rail.compact ? "Expand sidebar (Ctrl+B)" : "Collapse sidebar (Ctrl+B)"
            onClicked: rail.toggle()
        }
    }

    // Scrollable main places list
    Flickable {
        id: railFlick
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: railTop.bottom
        anchors.bottom: foot.top
        anchors.bottomMargin: 8
        contentWidth: width
        contentHeight: upper.implicitHeight + 12
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: upper
            width: railFlick.width
            spacing: 2

            SectionLabel { visible: rail.nowItems.length > 0; text: "Now" }
            Repeater {
                model: rail.nowItems
                delegate: Place {
                    required property var modelData
                    glyph: modelData.glyph
                    label: modelData.text
                    onPicked: rail.now(modelData)
                }
            }

            Place {
                glyph: "schedule"
                label: "Recent"
                current: rail.recentShown
                onPicked: rail.recent()
            }
            Place {
                visible: DropShelf.items.length > 0 || rail.shelfShown
                glyph: "stacks"
                label: "Shelf"
                context: DropShelf.items.length > 0 ? String(DropShelf.items.length) : ""
                current: rail.shelfShown
                dropParks: true
                onPicked: rail.shelf()
            }

            SectionLabel { text: "Places" }
            Repeater {
                model: Files.places
                delegate: Place {
                    required property var modelData
                    readonly property string normPath: (modelData.path ?? "").replace(/\/+$/, "")
                    glyph: modelData.glyph
                    label: Files.placeName(modelData.path)
                    current: rail.activePlacePath === normPath && normPath.length > 0
                    fresh: !current && rail.arrivalsTick >= 0 && Files.hasNew(modelData.path)
                    dropPath: modelData.path
                    onPicked: rail.go(modelData.path)
                    onMenu: (x, y) => rail.placeActions(label, modelData.path, x, y)
                }
            }

            SectionLabel { visible: rail.ownPins.length > 0; text: "Pinned" }
            Repeater {
                model: rail.ownPins
                delegate: Place {
                    required property var modelData
                    readonly property string normPath: (modelData ?? "").replace(/\/+$/, "")
                    glyph: "folder"
                    label: Files.placeName(modelData)
                    current: rail.activePlacePath === normPath && normPath.length > 0
                    fresh: !current && rail.arrivalsTick >= 0 && Files.hasNew(modelData)
                    dropPath: modelData
                    onPicked: rail.go(modelData)
                    onMenu: (x, y) => rail.placeActions(label, modelData, x, y)
                }
            }

            SectionLabel { text: "Devices" }
            Repeater {
                model: Devices.list
                delegate: Place {
                    id: drive
                    required property var modelData
                    readonly property bool mounted: modelData.mountpoint.length > 0
                    readonly property bool busy: rail.ejectingPath.length > 0 && rail.ejectingPath === modelData.path
                    property string free: ""
                    glyph: Devices.glyphFor(modelData)
                    label: Devices.nameFor(modelData)
                    context: drive.busy ? (modelData.usb ? "Ejecting…" : "Unmounting…") : (modelData.encrypted ? "Locked" : (ejectBtn.visible ? "" : free))
                    current: !rail.phoneShown && mounted && (rail.folder === modelData.mountpoint || rail.folder.startsWith(modelData.mountpoint + "/"))
                    dropPath: drive.mounted ? modelData.mountpoint : ""
                    onPicked: if (!ejectBtn.hovered && !drive.busy) rail.device(modelData)
                    onMenu: (x, y) => rail.deviceActions(modelData, x, y)

                    function readFree() { if (drive.mounted) freeProbe.running = true; }
                    Component.onCompleted: readFree()
                    Connections { target: rail; function onFolderChanged() { drive.readFree(); } }
                    Process {
                        id: freeProbe
                        command: ["df", "--output=avail", "-B1", drive.modelData.mountpoint]
                        stdout: StdioCollector {
                            onStreamFinished: {
                                const n = parseFloat((text.trim().split("\n").pop() || "").trim());
                                drive.free = n > 0 ? `${Voice.size(n)}` : "";
                            }
                        }
                    }
                    S.TButton {
                        id: ejectBtn
                        readonly property bool hovered: ejHover.hovered
                        anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                        visible: drive.mounted && !drive.busy && !drive.folded && (drive.hovered || ejHover.hovered)
                        icon: "eject"
                        variant: "word"
                        compact: true
                        tooltip: drive.modelData.usb ? "Eject safely" : "Unmount"
                        onClicked: rail.eject(drive.modelData)
                        HoverHandler { id: ejHover }
                    }
                }
            }

            Place {
                glyph: "smartphone"
                label: PhoneLink.paired ? PhoneLink.phoneName : "Your phone"
                current: rail.phoneShown
                onPicked: rail.phone()
            }
        }
    }

    // Pinned foot: Large & old (when disk tight) + Trash
    Column {
        id: foot
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 10
        spacing: 2

        Place {
            visible: rail.diskTight || rail.largeOldShown
            glyph: "data_usage"
            label: "Large & old"
            context: rail.diskPct > 0 ? `${rail.diskPct}%` : ""
            current: rail.largeOldShown
            onPicked: rail.largeOld()
        }
        Place {
            glyph: "delete"
            label: "Trash"
            context: Files.trashCount > 0 ? String(Files.trashCount) : ""
            current: !rail.phoneShown && (rail.inTrash || rail.folder === Files.trashDir)
            dropPath: Files.trashDir
            onPicked: rail.go(Files.trashDir)
            onMenu: (x, y) => rail.placeActions("Trash", Files.trashDir, x, y)
        }
    }
}
