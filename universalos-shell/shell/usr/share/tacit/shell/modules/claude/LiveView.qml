import QtQuick
import QtQuick.Controls
import Quickshell.Io
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S
import "../ii/files"

/**
 * The live view (plan §6), for a session on a copy: one of its folders as Pinax draws it, as your agent's copy sees it.
 * Both sides are laid on one order (every name either side has), so a file sits at the same place in your folder and in
 * your agent's version; a slot is empty where one side has nothing. It opens on your agent's version; the seam is
 * pulled in from the left edge to show yours. A changed cell says what happened where its date was; gone ones are dimmed. It is read when
 * the agent's changes move (one request at a time, only while it shows); after Keep or Throw away it closes. Under
 * memory pressure it holds a still picture and lets the grid go.
 */
Item {
    id: live
    property var host: null
    property string sessionId: ""
    property string dir: ""            // the folder, from the session's folder ("" = the folder itself)
    property string home: ""           // the session's folder, by name
    property int beat: 0               // moves when the agent's changes or the copy's list move: read again
    signal closed()
    signal fileAsked(string rel)       // a file your agent changed: before and after
    signal fileOpened(string rel)      // a file it did not change: opened as it is
    signal dirAsked(string rel)        // a folder opened here, or one up the way

    property bool loaded: false
    property string failed: ""
    property int changed: 0
    property int nBefore: 0
    property int nAfter: 0
    property int nMoved: 0             // in this folder, moved here (a new folder says it once, in the line above)
    property int nFilesChanged: 0      // files only, in the Keep bar's noun (a new folder is not a file)
    property int moreBefore: 0
    property int moreAfter: 0
    property real seam: 0              // 0: your agent's version fills the frame
    readonly property bool differs: live.changed > 0
    readonly property bool seamed: live.differs && live.nBefore > 0 && live.nAfter > 0

    // memory pressure (the kernel's own figure), read when the file has loaded: past 5 % of the time stalled the view
    // keeps a still picture and lets its cells and thumbnails go
    property bool paused: false
    property int pauseGen: 0
    property url still: ""
    FileView {
        id: pressure
        path: "/proc/pressure/memory"
        printErrors: false
        onLoaded: { const m = /some avg10=([0-9.]+)/.exec(pressure.text()); live.paused = !!m && Number(m[1]) > 5; }
    }
    Timer { interval: 5000; repeat: true; running: live.visible && (live.Window.window?.visible ?? true); triggeredOnStart: true; onTriggered: pressure.reload() }
    onPausedChanged: {
        const g = ++live.pauseGen;
        if (live.paused) {
            live.seq++;
            live.inFlight = false;
            frame.grabToImage(r => {
                if (!live.paused || g !== live.pauseGen) return;
                live.still = r.url;
                beforeModel.clear();
                afterModel.clear();
            });
        } else {
            live.still = "";
            live.read();
        }
    }

    // one request at a time; a reply to an older one is dropped; a beat while one is out reads once more after it
    property int seq: 0
    property bool inFlight: false
    property bool again: false
    function read() {
        if (!live.visible || !live.host || !live.sessionId.length || live.paused) return;
        if (live.inFlight) { live.again = true; return; }
        const id = live.sessionId, d = live.dir, n = ++live.seq;
        live.inFlight = true;
        live.host.request({ op: "copy_list", id: id, dir: d }, m => {
            live.inFlight = false;
            if (live.paused || n !== live.seq || id !== live.sessionId || d !== live.dir) return;
            if (m.ev !== "copy_list") live.failed = m.message ?? "This folder can't be shown.";
            else live.take(m);
            if (live.again) { live.again = false; throttle.restart(); }
        });
    }
    Timer { id: throttle; interval: 500; onTriggered: live.read() }
    onBeatChanged: if (!throttle.running) throttle.restart()
    onVisibleChanged: if (visible) live.read()
    onDirChanged: live.restart()
    onSessionIdChanged: live.restart()
    function restart() { live.seq++; live.inFlight = false; beforeModel.clear(); afterModel.clear(); live.loaded = false; live.failed = ""; live.seam = 0; live.read(); }

    // folders first, then names as people count (n2 before n10), as agent-host sorts each side
    function order(a, b) {
        if (a.dir !== b.dir) return a.dir ? -1 : 1;
        return a.name.localeCompare(b.name, undefined, { numeric: true, sensitivity: "base" });
    }
    function take(m) {
        const before = m.before ?? [], after = m.after ?? [];
        const mine = {}, theirs = {};
        for (const e of before) mine[e.name] = e;
        for (const e of after) theirs[e.name] = e;
        const names = Object.keys(Object.assign({}, mine, theirs)).map(n => ({ name: n, dir: !!(theirs[n] ?? mine[n]).dir })).sort(live.order);
        live.sync(beforeModel, names.map(x => mine[x.name] ?? { name: x.name, dir: x.dir, absent: true }));
        live.sync(afterModel, names.map(x => theirs[x.name] ?? { name: x.name, dir: x.dir, absent: true }));
        live.failed = "";
        live.changed = after.filter(e => e.kind && e.kind !== "same").length + before.filter(e => e.kind === "gone").length;
        live.nBefore = before.length;
        live.nAfter = after.length;
        live.nMoved = after.filter(e => e.kind === "moved").length;
        live.nFilesChanged = after.filter(e => !e.dir && e.kind && e.kind !== "same").length + before.filter(e => !e.dir && e.kind === "gone").length;
        live.moreBefore = m.moreBefore ?? m.more ?? 0;
        live.moreAfter = m.moreAfter ?? m.more ?? 0;
        live.loaded = true;
    }
    // the model changed in place (removed, moved, inserted, set only what changed) so each cell glides to where it went;
    // a new file behind a name is a new row, so its thumbnail is asked for afresh. Runs in O(N) on sorted lists.
    function sync(model, list) {
        const makeRow = e => ({ fileName: e.name, filePath: e.thumb ?? e.path ?? "", fileIsDir: !!e.dir, fileSize: e.size ?? 0, mtime: e.mtime ?? 0, kind: e.kind ?? "same", absent: !!e.absent });
        const wantDir = new Map();
        for (const e of list) wantDir.set(e.name, !!e.dir);
        for (let i = model.count - 1; i >= 0; i--) {
            const cur = model.get(i);
            if (!wantDir.has(cur.fileName) || !!cur.fileIsDir !== wantDir.get(cur.fileName)) model.remove(i);
        }
        if (model.count === 0) {
            for (const e of list) model.append(makeRow(e));
            return;
        }
        // surviving items are already in live.order; walk them with a single pointer s
        const surviving = [];
        const survivingSet = new Set();
        for (let i = 0; i < model.count; i++) {
            const name = model.get(i).fileName;
            surviving.push(name);
            survivingSet.add(name);
        }
        let s = 0;
        for (let i = 0; i < list.length; i++) {
            const e = list[i];
            const row = makeRow(e);
            if (s < surviving.length && surviving[s] === e.name) {
                s++;
                const old = model.get(i);
                if (old.filePath !== row.filePath || old.absent !== row.absent) { model.remove(i); model.insert(i, row); }
                else if (old.kind !== row.kind || old.mtime !== row.mtime || old.fileSize !== row.fileSize) model.set(i, row);
                continue;
            }
            if (!survivingSet.has(e.name)) {
                if (i === model.count) model.append(row);
                else model.insert(i, row);
                continue;
            }
            // fallback for out-of-order surviving entry
            let k = surviving.indexOf(e.name, s);
            if (k >= 0) {
                const j = i + (k - s);
                model.move(j, i, 1);
                surviving.splice(k, 1);
                const old = model.get(i);
                if (old.filePath !== row.filePath || old.absent !== row.absent) { model.remove(i); model.insert(i, row); }
                else if (old.kind !== row.kind || old.mtime !== row.mtime || old.fileSize !== row.fileSize) model.set(i, row);
            }
        }
    }

    ListModel { id: beforeModel }
    ListModel { id: afterModel }

    Item {
        id: head
        anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 20; rightMargin: 20 }
        height: 40
        // the way up: the session's folder, then each folder down to this one; a deep path keeps its end in view
        Item {
            id: crumbBox
            anchors { left: parent.left; right: back.left; rightMargin: 16; verticalCenter: parent.verticalCenter }
            height: crumbs.implicitHeight
            clip: true
            Row {
                id: crumbs
                x: implicitWidth > crumbBox.width ? crumbBox.width - implicitWidth : 0
                spacing: 6
                Repeater {
                    model: [""].concat(live.dir.split("/").filter(x => x.length).map((x, i, a) => a.slice(0, i + 1).join("/")))
                    delegate: Row {
                        required property string modelData
                        required property int index
                        spacing: 6
                        S.TText { visible: index > 0; topPadding: 4; text: "›"; role: "section"; size: 15; ink: "faint" }
                        S.TText {
                            topPadding: modelData === live.dir ? 0 : 4
                            text: modelData.length ? modelData.split("/").pop() : (live.home || "Folder")
                            textFormat: Text.PlainText
                            role: "section"
                            size: modelData === live.dir ? 19 : 15
                            wght: modelData === live.dir ? 560 : 450
                            ink: modelData === live.dir || crumbArea.containsMouse ? "main" : "meta"
                            MouseArea { id: crumbArea; anchors { fill: parent; margins: -4 } enabled: modelData !== live.dir; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: live.dirAsked(modelData) }
                        }
                    }
                }
            }
        }
        // Back: one folder up, then out to the Map
        S.TText {
            id: back
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            text: "Back"
            role: "row"
            size: 14
            wght: 500
            ink: backArea.containsMouse ? "main" : "sec"
            MouseArea {
                id: backArea
                anchors { fill: parent; margins: -8 }
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: live.dir.length ? live.dirAsked(live.dir.includes("/") ? live.dir.substring(0, live.dir.lastIndexOf("/")) : "") : live.closed()
            }
        }
    }
    // what this is, and what holds it back
    S.TText {
        id: says
        anchors { left: parent.left; right: parent.right; top: head.bottom; topMargin: -6; leftMargin: 20; rightMargin: 20 }
        readonly property int more: Math.max(live.moreBefore, live.moreAfter)
        text: live.paused ? "Paused while memory is low. Your changes are still tracked."
            : live.failed.length ? live.failed
            : !live.loaded ? "" : !live.differs ? "Your agent has not changed this folder."
            : (live.nBefore === 0 ? "A new folder from your agent" + (live.nMoved ? ` · ${live.nMoved} moved here` : "") : live.nAfter === 0 ? "Removed by your agent"
               : live.seamed && live.seam >= 0.05 ? "Yours on the left · your agent's on the right"
               : `${live.nFilesChanged} ${live.nFilesChanged === 1 ? "file" : "files"} changed here · pull the edge to see yours`)
              + (says.more ? ` · ${says.more} more not shown` : "")
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        role: "meta"
        size: 13
        ink: live.paused || live.failed.length ? "attention" : "meta"
    }

    Item {
        id: frame
        anchors { left: parent.left; right: parent.right; top: says.bottom; bottom: parent.bottom; topMargin: 16; leftMargin: 8; rightMargin: 8 }
        clip: true
        readonly property real cell: Math.max(132, Math.floor(width / Math.max(1, Math.floor(width / 148))))

        // the two sides never overlap (the window is see-through): yours left of the seam, your agent's right of it,
        // both grids on the whole frame and one order, scrolled together, so a slot is at the same place in both
        readonly property real seamX: live.seamed ? Math.round(frame.width * live.seam) : live.loaded && live.nAfter === 0 ? frame.width : 0
        property real scrollY: 0
        readonly property real maxY: Math.max(0, Math.max(after.contentHeight, mine.contentHeight) - frame.height)
        onMaxYChanged: frame.scrollY = Math.min(frame.scrollY, frame.maxY)
        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: e => frame.scrollY = Math.max(0, Math.min(frame.maxY, frame.scrollY - (e.pixelDelta.y !== 0 ? e.pixelDelta.y : e.angleDelta.y / 120 * 88)))
        }
        // a still picture while memory is short
        Image { anchors.fill: parent; visible: live.paused && live.still.toString().length > 0; source: live.still; fillMode: Image.Pad; horizontalAlignment: Image.AlignLeft; verticalAlignment: Image.AlignTop }
        Item {
            id: theirsClip
            visible: !live.paused
            x: frame.seamX
            width: frame.width - frame.seamX
            height: frame.height
            clip: true
            GridView {
                id: after
                x: -frame.seamX
                width: frame.width; height: frame.height
                cellWidth: frame.cell
                cellHeight: 206   // the pictures lead: tiles at 1.3 (see slot)
                // only the side that shows is built
                model: theirsClip.width > 0 ? afterModel : null
                interactive: false
                contentY: frame.scrollY
                property bool theirs: true
                delegate: slotC
                add: Transition { NumberAnimation { properties: "opacity"; from: 0; to: 1; duration: 240; easing.type: Easing.OutCubic } NumberAnimation { properties: "scale"; from: 0.92; to: 1; duration: 240; easing.type: Easing.OutCubic } }
                remove: Transition { NumberAnimation { properties: "opacity"; to: 0; duration: 180; easing.type: Easing.OutCubic } }
                move: Transition { NumberAnimation { properties: "x,y"; duration: 320; easing.type: Easing.OutCubic } }
                displaced: Transition { NumberAnimation { properties: "x,y"; duration: 320; easing.type: Easing.OutCubic } }
            }
        }
        Item {
            id: mineClip
            visible: !live.paused
            width: frame.seamX
            height: frame.height
            clip: true
            GridView {
                id: mine
                width: frame.width; height: frame.height
                cellWidth: frame.cell
                cellHeight: 206   // the pictures lead: tiles at 1.3 (see slot)
                model: mineClip.width > 0 ? beforeModel : null
                interactive: false
                contentY: frame.scrollY
                property bool theirs: false
                delegate: slotC
                add: Transition { NumberAnimation { properties: "opacity"; from: 0; to: 1; duration: 240; easing.type: Easing.OutCubic } NumberAnimation { properties: "scale"; from: 0.92; to: 1; duration: 240; easing.type: Easing.OutCubic } }
                remove: Transition { NumberAnimation { properties: "opacity"; to: 0; duration: 180; easing.type: Easing.OutCubic } }
                move: Transition { NumberAnimation { properties: "x,y"; duration: 320; easing.type: Easing.OutCubic } }
                displaced: Transition { NumberAnimation { properties: "x,y"; duration: 320; easing.type: Easing.OutCubic } }
            }
        }
        // the seam: an accent guide and its grip, pulled in from the left edge (the line above says which side is which)
        Item {
            id: seamLine
            visible: live.seamed && !live.paused
            x: Math.max(0, mineClip.width - 1)
            width: 2; height: parent.height
            Rectangle { width: 2; height: parent.height; radius: 1; color: S.DS.accent; visible: mineClip.width > 0 }
            Rectangle {
                readonly property bool pulled: mineClip.width > 9
                readonly property bool held: seamDrag.pressed
                x: pulled ? -9 : 0
                anchors.verticalCenter: parent.verticalCenter
                width: 18; height: 44; radius: 9
                color: held ? S.DS.accent : S.DS.bgElevated
                S.TGlyph { anchors.centerIn: parent; text: "drag_indicator"; size: 14; ink: parent.held ? "onAccent" : "accent" }
            }
            MouseArea {
                id: seamDrag
                anchors { fill: parent; leftMargin: -14; rightMargin: -24 }
                cursorShape: Qt.SplitHCursor
                preventStealing: true
                onPositionChanged: m => { if (pressed) live.seam = Math.max(0, Math.min(1, mapToItem(frame, m.x, 0).x / frame.width)); }
            }
        }
    }

    // one slot: the file as Pinax draws it, with what happened to it in place of its date (dimmed when gone, on yours);
    // an empty borderless wash where this side has nothing under that name
    Component {
        id: slotC
        Item {
            id: slot
            required property string fileName
            required property string filePath
            required property bool fileIsDir
            required property double fileSize
            required property double mtime
            required property string kind
            required property bool absent
            required property int index
            readonly property bool theirs: GridView.view ? GridView.view.theirs : true
            width: GridView.view ? GridView.view.cellWidth : 148
            height: GridView.view ? GridView.view.cellHeight : 176
            // an empty borderless wash where this side has nothing; the name under it, where every other cell puts its name, quiet
            Rectangle {
                id: emptyFrame
                visible: slot.absent
                x: Math.round((parent.width - 156) / 2); y: 16   // the picture frame's own place, so captions line up
                width: 156; height: 130
                radius: S.DS.rCard
                color: S.DS.washWell
            }
            Column {
                visible: slot.absent
                anchors { left: parent.left; right: parent.right; top: emptyFrame.bottom; topMargin: 8; leftMargin: 8; rightMargin: 8 }
                spacing: 2
                S.TText {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: slot.fileName
                    textFormat: Text.PlainText
                    elide: Text.ElideMiddle
                    role: "row"
                    size: 14
                    ink: "meta"
                }
                S.TText {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: slot.theirs ? "not in your agent's" : "not in yours"
                    role: "meta"
                    size: 13
                    ink: "main"   // the seam's difference leads; the name under it stays quiet
                }
            }
            Loader {
                active: !slot.absent
                anchors.fill: parent
                sourceComponent: FilesCell {
                    width: slot.width
                    height: slot.height
                    // the pictures lead the view (Files' own zoom), and a folder's tile is a visible object, never a void
                    zoom: 1.3
                    tile: S.DS.washTray
                    ageInk: S.DS.inkFaint
                    nameInk: slot.kind === "same" ? S.DS.inkMeta : S.DS.inkMain   // what changed leads the grid
                    fileName: slot.fileName
                    filePath: slot.filePath
                    fileIsDir: slot.fileIsDir
                    fileSize: slot.fileSize
                    fileModified: new Date(slot.mtime)
                    index: slot.index
                    // what happened to it, where its date was (in a new folder everything is new: the line above says it)
                    note: !slot.theirs ? (slot.kind === "gone" ? "not in your agent's" : "")
                        : live.nBefore === 0 ? "" : ({ new: "new", moved: "moved here", edit: "changed" })[slot.kind] ?? ""
                    noteMark: slot.theirs && live.nBefore > 0
                    cut: !slot.theirs && slot.kind === "gone"
                    // a folder opens here; a file your agent changed opens before and after; any other file as it is
                    onClicked: (mouse, i) => {
                        const rel = (live.dir.length ? live.dir + "/" : "") + slot.fileName;
                        if (slot.fileIsDir) live.dirAsked(rel);
                        else if (slot.kind !== "same") live.fileAsked(rel);
                        else live.fileOpened(rel);
                    }
                }
            }
        }
    }
}
