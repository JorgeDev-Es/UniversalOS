import QtQuick
import QtQuick.Controls
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S

/**
 * The work as a map, at the top of Files: the session's folders and what changed in each ("112 moved here",
 * "2 changed"), from what its commands changed per turn (agent-host's snapshots), what they are changing now (while a
 * turn runs), the agent's own edits, and what it noted from your words (Tacit's mark tool: the note stands on the
 * folder's row). The folder the agent is working in wears the conversation's working dot and its step's words, with
 * the newest pictures that arrived there. Rows keep the order they first appeared in, so a row never jumps under the
 * pointer. Picking a row narrows the conversation to it and lists its files.
 *
 * agent-host builds the rows (map.rs, feature "map") and sends only the ones that changed; this list only draws them,
 * and asks only while it shows: hidden (another tab, a file open) it marks itself stale and asks once when it shows
 * again. A ListView, so only the rows on screen exist; it is also Files' scroller (the panel's other parts are its
 * footer).
 */
ListView {
    id: map
    property var host: null
    property string sessionId: ""
    property string cwd: ""
    // what the rows are built from (agent-host holds them too): here only a sign to ask again
    property var changes: ({ files: [] })
    property var derived: null
    property var livefs: null          // agent-host "livefs" for this session, null between turns
    property real livefsTurn: 0
    // a session on a copy of a folder (a layer): what is not kept yet, between turns (during one, livefs says it)
    property var copyFiles: []
    property bool compares: false      // a session on a copy: a removed file opens yours, beside nothing
    property bool kept: false          // just kept: these rows are in your folder now
    property string layerRoot: ""      // a session on a layer: your agent's versions (moved, new) are here until kept
    property string running: ""        // the words of the step running now, "" when none
    property string picked: ""         // the picked row's folder (relative to cwd)
    property string flash: ""          // a row named in the conversation: washed for a moment, as PanelRow's came-from row
    Timer { running: map.flash.length > 0; interval: 1400; onTriggered: map.flash = "" }
    // an open Choose: the files it asks about that are on the map can be picked here too, the same picks as the card
    property var chooseItems: []       // absolute paths
    property var chosen: []            // absolute paths picked so far
    signal chooseToggled(string path)
    signal rowPicked(string rel, string name)
    signal liveAsked(string rel)       // a session on a copy: the folder as the agent's copy sees it (LiveView)
    signal fileOpened(string path)

    readonly property string home: Quickshell.env("HOME")
    readonly property bool canMap: (map.host?.features ?? []).includes("map")
    property real rev: 0               // the host's revision of the rows in the model
    property int total: 0              // files on the map
    property bool stale: true

    // ── the rows, from agent-host ────────────────────────────────────────────────────────────────────────────
    ListModel { id: rowsModel }
    model: rowsModel
    function ask(full) {
        if (!map.canMap || !map.sessionId.length) { rowsModel.clear(); map.rev = 0; map.total = 0; return; }
        if (!map.visible) { map.stale = true; return; }
        map.stale = false;
        const sid = map.sessionId, cwd = map.cwd;
        map.host.request({ op: "map", id: sid, base: map.rev, full: !!full,
                           opts: { cwd: cwd, home: map.home, running: map.running.length > 0, layerRoot: map.layerRoot,
                                   copy: map.livefs ? null : (map.copyFiles ?? []) } }, m => {
            if (m.ev !== "map" || sid !== map.sessionId || cwd !== map.cwd) return;
            if (!m.reset && m.base !== map.rev) { map.ask(true); return; }
            const wasEmpty = rowsModel.count === 0;
            // a row that changed is set in place: its delegate stays, the others are not touched
            for (const x of m.set) {
                if (x[0] < rowsModel.count) rowsModel.setProperty(x[0], "json", x[1]);
                else rowsModel.append({ json: x[1] });
            }
            while (rowsModel.count > m.n) rowsModel.remove(rowsModel.count - 1);
            map.rev = m.rev;
            map.total = m.total;
            // the title grows in with the first rows: from the top, so it is not left above the view
            if (wasEmpty && rowsModel.count > 0) Qt.callLater(map.positionViewAtBeginning);   // once the title has its height
        });
    }
    // what they depend on changed: asked at most four times a second, and only while shown
    Timer { id: soon; interval: 250; onTriggered: map.ask(false) }
    function changed() { if (map.visible) { if (!soon.running) soon.start(); } else map.stale = true; }
    onChangesChanged: map.changed()
    onDerivedChanged: map.changed()
    onLivefsChanged: map.changed()
    onCopyFilesChanged: map.changed()
    onLayerRootChanged: map.changed()
    readonly property bool runningOn: map.running.length > 0
    onRunningOnChanged: map.changed()
    onVisibleChanged: if (map.visible && map.stale) map.ask(false)
    onCanMapChanged: map.changed()
    onSessionIdChanged: { rowsModel.clear(); map.rev = 0; map.total = 0; map.changed(); }
    onCwdChanged: { rowsModel.clear(); map.rev = 0; map.total = 0; map.changed(); }
    Component.onCompleted: map.changed()

    // a file on the map, as the host listed it (a copy session's compare page): null when it is not on the map
    function fileOf(rel) {
        for (let i = 0; i < rowsModel.count; i++) {
            const f = JSON.parse(rowsModel.get(i).json).files.find(x => x.rel === rel);
            if (f) return f;
        }
        return null;
    }

    function url(p) { return "file://" + encodeURI(p).replace(/#/g, "%23").replace(/\?/g, "%3F"); }
    function abs(p) { return p.startsWith("~/") ? map.home + p.substring(1) : p.startsWith("/") ? p : `${map.cwd}/${p}`; }
    function dirOf(r) { const i = r.lastIndexOf("/"); return i < 0 ? "" : r.substring(0, i); }
    function baseOf(r) { return r.replace(/\/+$/, "").split("/").pop(); }
    // where the session works, as words: "Pictures › 2024"
    readonly property string placeName: {
        const r = map.cwd.startsWith(map.home + "/") ? map.cwd.substring(map.home.length + 1) : map.cwd;
        return r.split("/").filter(x => x.length).join(" › ");
    }

    clip: true
    boundsBehavior: Flickable.StopAtBounds
    ScrollBar.vertical: StyledScrollBar {}
    FastWheel { view: map }

    // the folder the job works in, as "Edited" and "Read" are labelled
    // the same title line as the live view's and the compare page's (they sit 10 px higher in the panel)
    header: Column {
        width: map.width
        Item { width: map.width; height: 6 }
        Item {
            visible: rowsModel.count > 0
            width: map.width
            height: rowsModel.count > 0 ? 54 : 0
            // the path, as the live view and the compare page draw it: the folders above in meta, this one in the main ink
            Row {
                anchors { left: parent.left; leftMargin: 20; top: parent.top; topMargin: 4 }
                width: Math.min(implicitWidth, parent.width - 20 - total.implicitWidth - 34)
                clip: true
                spacing: 6
                Repeater {
                    model: map.placeName.split(" › ")
                    delegate: Row {
                        required property string modelData
                        required property int index
                        spacing: 6
                        readonly property bool last: index === map.placeName.split(" › ").length - 1
                        S.TText { visible: index > 0; topPadding: 3; text: "›"; role: "section"; size: 15; ink: "faint" }
                        S.TText {
                            topPadding: parent.last ? 0 : 3
                            text: modelData
                            textFormat: Text.PlainText
                            role: "section"
                            size: parent.last ? 18 : 14
                            wght: parent.last ? 560 : 450
                            ink: parent.last ? "main" : "meta"
                        }
                    }
                }
            }
            S.TText {
                id: total
                readonly property int n: map.total
                anchors { right: parent.right; rightMargin: 20; top: parent.top; topMargin: 8 }
                // the Keep bar's noun
                text: !n || map.kept || map.compares ? "" : `${n} ${n === 1 ? "file" : "files"}`
                role: "meta"
                size: 13
                tabular: true
                ink: "meta"
            }
            S.TText {
                anchors { left: parent.left; leftMargin: 20; bottom: parent.bottom; bottomMargin: 2 }
                text: "Changed in session"
                role: "section"
                size: 13
                wght: 560
                ink: "meta"
            }
        }
    }

    delegate: Column {
        id: entry
        required property string json
        required property int index
        readonly property var m: JSON.parse(entry.json)
        readonly property bool isPicked: map.picked.length > 0 && map.picked === entry.m.rel
        // a few files show under their folder; all when it is picked, or when the open ask is about some of them
        readonly property bool asking: map.chooseItems.length > 0 && entry.m.files.some(f => map.chooseItems.includes(map.abs(f.rel)))
        readonly property bool listed: entry.isPicked || entry.asking || (entry.m.nfiles > 0 && entry.m.nfiles <= 3)
        width: map.width
        Item { width: 1; height: entry.index > 0 ? 10 : 6 }   // calm spacing matching CodeTree
        Item {
            id: head
            width: map.width
            height: Math.max(36, col.implicitHeight + 12)
            Rectangle {
                anchors { fill: parent; leftMargin: 8; rightMargin: 8; topMargin: 1; bottomMargin: 1 }
                radius: S.DS.rControl
                color: map.flash.length && map.flash === entry.m.rel ? ColorUtils.transparentize(S.DS.accent, 0.80)
                     : entry.isPicked ? S.DS.washActive
                     : area.containsMouse ? S.DS.washSubtle : "transparent"
                Behavior on color { ColorAnimation { duration: S.DS.dur(140) } }
            }
            // Unified with CodeTree: 15px filled accent folder glyph or live working dot
            Item {
                x: 20; y: 10
                width: 16; height: 16
                S.TGlyph { anchors.centerIn: parent; visible: !entry.m.live; text: entry.listed ? "folder_open" : "folder"; filled: true; size: 15; ink: "accent" }
                LiveDot { anchors.centerIn: parent; visible: entry.m.live }
            }
            Column {
                id: col
                x: 42; y: 6
                width: parent.width - 42 - 20 - (seeIt.visible ? seeIt.width : stat.width) - 12
                spacing: 2
                S.TText { width: parent.width; textFormat: Text.PlainText; text: entry.m.name; elide: Text.ElideMiddle; role: "row"; size: 14; wght: 520; ink: "main" }
                // a live row says the step running now (Praxis has its words; the host only knows where it is)
                ShineText {
                    visible: entry.m.live
                    width: parent.width
                    text: map.running
                    pixelSize: 13
                    color: S.DS.inkSec
                    active: visible
                    rests: true
                }
                S.TText {
                    visible: !entry.m.live && entry.m.line.length > 0
                    width: parent.width
                    text: entry.m.line
                    elide: Text.ElideRight
                    role: "meta"
                    size: 13
                    ink: "meta"
                }
                // what it took from your words, in the main ink: the one line that is yours. Changed after the note:
                // said in risk ink, the way a failed step is
                Repeater {
                    model: entry.m.notes
                    delegate: S.TText {
                        required property var modelData
                        width: col.width
                        text: modelData.text
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        role: "meta"
                        size: 13
                        ink: modelData.flagged ? "risk" : "main"
                    }
                }
                // the newest pictures it put here, as they arrive (only pictures that are there: the host checks)
                Row {
                    visible: entry.m.thumbs.length > 0
                    topPadding: 6
                    spacing: 6
                    Repeater {
                        model: entry.m.thumbs
                        delegate: Rectangle {
                            required property string modelData
                            width: 56; height: 42
                            radius: S.DS.rChip
                            clip: true
                            color: S.DS.washTray
                            Image { anchors.fill: parent; source: map.url(modelData); fillMode: Image.PreserveAspectCrop; sourceSize.width: 112; asynchronous: true; smooth: true }
                        }
                    }
                }
            }
            Row {
                id: stat
                // on a copy (working or just kept) the rows say what happened; no line counts in the folder column
                visible: !seeIt.visible && !map.kept
                anchors { right: parent.right; rightMargin: 20; top: parent.top; topMargin: 8 }
                spacing: 7
                S.TText { visible: entry.m.add > 0; text: `+${entry.m.add}`; role: "meta"; size: 13; tabular: true; ink: "success" }
                S.TText { visible: entry.m.del > 0; text: `−${entry.m.del}`; role: "meta"; size: 13; tabular: true; ink: "risk" }
                S.TText { visible: entry.m.add === 0 && entry.m.del === 0; text: entry.m.count; role: "meta"; size: 13; tabular: true; ink: "meta" }
            }
            MouseArea {
                id: area
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: map.rowPicked(entry.isPicked ? "" : entry.m.rel, entry.isPicked ? "" : entry.m.name)
            }
            // on a copy: the folder itself, as it will be
            Rectangle {
                id: seeIt
                // only folders inside the session's folder (a row for ~/... is outside the copy)
                visible: map.compares && !entry.m.rel.startsWith("~") && !entry.m.rel.startsWith("/")
                anchors { right: parent.right; rightMargin: 14; top: parent.top; topMargin: 5 }
                width: seeLbl.implicitWidth + 14
                height: 26
                radius: S.DS.rControl
                color: seeArea.pressed ? S.DS.washActive : seeArea.containsMouse ? S.DS.washHover : "transparent"
                Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                S.TText {
                    id: seeLbl
                    anchors.centerIn: parent
                    text: "See it ›"
                    role: "row"
                    size: 13
                    wght: 500
                    ink: seeArea.containsMouse ? "main" : "sec"
                }
                MouseArea { id: seeArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: map.liveAsked(entry.m.rel) }
            }
        }
        // its files: name, and what happened to it
        Repeater {
            model: entry.listed ? entry.m.files.slice(0, entry.isPicked || entry.asking ? 200 : 3) : []
            delegate: Item {
                id: fileRow
                required property var modelData
                readonly property var f: modelData
                readonly property string path: map.abs(fileRow.f.rel)
                // the open ask is about this file: borderless tonal check box synced with the card
                readonly property bool choice: map.chooseItems.includes(fileRow.path)
                readonly property bool chosenHere: fileRow.choice && map.chosen.includes(fileRow.path)
                width: map.width
                height: 32
                Rectangle {
                    anchors { fill: parent; leftMargin: 8; rightMargin: 8; topMargin: 1; bottomMargin: 1 }
                    radius: S.DS.rControl
                    color: fileArea.containsMouse && fileArea.enabled ? S.DS.washSubtle : "transparent"
                    Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                }
                Rectangle {
                    visible: fileRow.choice
                    x: 34
                    anchors.verticalCenter: parent.verticalCenter
                    width: 16; height: 16
                    radius: 5
                    color: fileRow.chosenHere ? S.DS.accent : fileArea.containsMouse ? S.DS.washHover : S.DS.washSubtle
                    Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                    S.TGlyph {
                        anchors.centerIn: parent
                        text: "check"
                        size: 12
                        ink: "onAccent"
                        opacity: fileRow.chosenHere ? 1 : 0
                        scale: fileRow.chosenHere ? 1 : 0.6
                        Behavior on opacity { NumberAnimation { duration: S.DS.dur(120) } }
                        Behavior on scale { NumberAnimation { duration: S.DS.dur(140); easing.type: Easing.OutCubic } }
                    }
                }
                S.TGlyph {
                    visible: !fileRow.choice
                    x: 36
                    anchors.verticalCenter: parent.verticalCenter
                    text: /\.(frag|vert|glsl|wgsl)$/i.test(fileRow.f.rel) ? "deployed_code"
                        : /\.(qml|js|ts|tsx|py|rs|go|c|cpp|h|css|html|json)$/i.test(fileRow.f.rel) ? "code"
                        : "description"
                    size: 15
                    ink: "meta"
                }
                S.TText {
                    id: fileName
                    x: 58
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, parent.width - 58 - 20 - fileWhatRow.width - 12)
                    textFormat: Text.PlainText
                    text: map.baseOf(fileRow.f.rel)
                    elide: Text.ElideMiddle
                    role: "row"
                    size: 13
                    ink: fileRow.f.kind === "removed" ? "meta" : "main"
                }
                Row {
                    id: fileWhatRow
                    anchors { right: parent.right; rightMargin: 20; verticalCenter: parent.verticalCenter }
                    spacing: 7
                    readonly property bool hasDiff: !map.compares && !map.kept && fileRow.f.kind !== "moved" && fileRow.f.kind !== "new" && fileRow.f.kind !== "removed" && (fileRow.f.add > 0 || fileRow.f.del > 0)
                    S.TText { visible: fileWhatRow.hasDiff && fileRow.f.add > 0; text: `+${fileRow.f.add}`; role: "meta"; size: 13; tabular: true; ink: "success" }
                    S.TText { visible: fileWhatRow.hasDiff && fileRow.f.del > 0; text: `−${fileRow.f.del}`; role: "meta"; size: 13; tabular: true; ink: "risk" }
                    S.TText {
                        visible: !fileWhatRow.hasDiff
                        text: fileRow.f.kind === "moved" ? `from ${map.dirOf(fileRow.f.from).length ? map.baseOf(map.dirOf(fileRow.f.from)) : map.baseOf(map.cwd)}`
                            : fileRow.f.kind === "new" ? "new" : fileRow.f.kind === "removed" ? "removed"
                            : (map.compares || map.kept) && (fileRow.f.add || fileRow.f.del) ? [fileRow.f.add ? `${fileRow.f.add} ${fileRow.f.add === 1 ? "line" : "lines"} added` : "", fileRow.f.del ? `${fileRow.f.del} removed` : ""].filter(x => x.length).join(", ")
                            : "changed"
                        role: "meta"
                        size: 13
                        tabular: true
                        ink: fileRow.f.kind === "removed" ? "main" : "meta"
                    }
                }
                MouseArea {
                    id: fileArea
                    anchors.fill: parent
                    enabled: fileRow.f.kind !== "removed" || map.compares
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: fileRow.choice ? map.chooseToggled(fileRow.path) : map.fileOpened(fileRow.path)
                }
            }
        }
        // more than three: the rest are a click away (the row picked lists them all)
        Item {
            visible: !entry.isPicked && !entry.asking && entry.m.nfiles > 3
            width: map.width
            height: visible ? 30 : 0
            Rectangle {
                anchors { fill: parent; leftMargin: 8; rightMargin: 8; topMargin: 1; bottomMargin: 1 }
                radius: S.DS.rControl
                color: moreArea.containsMouse ? S.DS.washSubtle : "transparent"
                Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
            }
            S.TText {
                x: 58
                anchors.verticalCenter: parent.verticalCenter
                text: `${entry.m.nfiles} files ›`
                role: "meta"
                size: 13
                wght: 500
                tabular: true
                ink: moreArea.containsMouse ? "main" : "sec"
            }
            MouseArea { id: moreArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: map.rowPicked(entry.m.rel, entry.m.name) }
        }
    }
}
