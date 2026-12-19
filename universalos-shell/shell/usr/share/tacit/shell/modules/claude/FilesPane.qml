import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions
import qs.modules.stratum as S
import "../code"

/**
 * Files, in the side panel: the work as a map (WorkMap: its folders, what changed in each, where the agent is),
 * then what this session read (newest first, from the
 * conversation), then the project's tree when the session runs in a git repository (Code's tree,
 * with its change colours). A file opens here read-only (FileViewer), as a chip beside the
 * others; the conversation's file links open here at their line too. Ctrl+click anywhere, or
 * the header's button, opens the file in Code instead.
 */
Item {
    id: pane
    readonly property color addFill: Qt.rgba(108 / 255, 186 / 255, 134 / 255, 0.11)
    readonly property color delFill: Qt.rgba(218 / 255, 102 / 255, 96 / 255, 0.12)
    readonly property color addInk: S.DS.inkMain
    readonly property color delInk: S.DS.inkMain
    readonly property color addMark: S.DS.success
    readonly property color delMark: S.DS.risk

    property string cwd: ""
    property string sessionId: ""
    property var items: []            // the conversation (its loaded part)
    property var derived: null        // what agent-host read off the items (rows.rs derived): no walk over them here
    property var changes: ({ files: [] })   // every file the session changed (the host's list)
    property var tabs: []
    property var livefs: null
    property real livefsTurn: 0
    property var copyFiles: []
    // a session on a copy: where your files are and where your agent's versions are (copy_state of + upper or work)
    property string copyOf: ""
    property string copyAfter: ""
    property bool copyLayer: false
    property var compare: null         // { name, before, after } while a changed file is compared
    property var host: null
    property string liveDir: ""        // a session on a copy: the folder shown as the agent's copy sees it (LiveView)
    property bool liveOpen: false
    // what the live view reads again on: the agent's live changes and the copy's list (Keep, Throw away, Undo)
    property int liveBeat: 0
    onLivefsChanged: pane.liveBeat++
    onCopyFilesChanged: {
        pane.liveBeat++;
        if ((pane.copyFiles ?? []).length) pane.lastCopyFiles = pane.copyFiles;
        else if (pane.liveOpen && !pane.running.length) pane.liveOpen = false;
    }
    // just kept: the map keeps showing what went into your folder, marked kept, until the next message (the Keep bar
    // says "Kept" as long); the panel never drops to its empty line beside "Kept 5 files"
    property bool copyKept: false
    property var lastCopyFiles: []
    readonly property bool showingKept: pane.copyKept && !(pane.copyFiles ?? []).length && pane.lastCopyFiles.length > 0
    onCopyAfterChanged: if (!pane.copyAfter.length) pane.liveOpen = false
    // a file on the map of a copy session: yours beside your agent's, not the agent's copy alone
    function openCompare(abs) {
        const rel = abs.startsWith(pane.cwd + "/") ? abs.substring(pane.cwd.length + 1) : abs;
        // the copy's own word for it; until the copy's list has it, what the map knows (moved, new, removed)
        const m = (pane.copyFiles ?? []).find(f => f.path === rel) ? null : workMap.fileOf(rel);
        const c = (pane.copyFiles ?? []).find(f => f.path === rel)
            ?? (m ? { path: rel, kind: ({ removed: "deleted", changed: "edit" })[m.kind] ?? m.kind, from: m.from ?? "" } : null);
        const theirs = c?.kind === "deleted" || c?.kind === "gone" ? "" : `${pane.copyAfter}/${rel}`;
        const mine = c?.kind === "new" ? "" : `${pane.copyOf}/${c?.kind === "moved" && c.from ? c.from : rel}`;
        pane.active = "";
        pane.compare = { name: rel.split("/").pop(), before: mine, after: theirs, kind: c?.kind ?? "", from: c?.from ?? "",
                         added: c?.add ?? 0, removed: c?.del ?? 0,
                         place: rel.includes("/") ? rel.substring(0, rel.lastIndexOf("/")) : "" };
    }
    property var chooseItems: []
    property var chosen: []
    signal chooseToggled(string path)
    property string running: ""
    // the map's picked row: the conversation narrows to it (claude.qml)
    property string mapPicked: ""
    property string mapPickedName: ""
    // a place named in the conversation: its row shows, washed for a moment, without narrowing the conversation
    function revealPlace(rel) { pane.active = ""; workMap.flash = ""; workMap.flash = rel; }
    // "" clears; the folder the session works in has no single place to narrow to (its row lists its files only)
    function pickPlace(rel) {
        pane.active = "";
        pane.mapPicked = rel;
        pane.mapPickedName = rel.length ? rel.split("/").pop() : "";
    }
    signal tabPicked(string key)
    signal closeRequested()

    readonly property string home: Quickshell.env("HOME")
    property var opened: []           // paths, as chips
    property string active: ""        // the file showing; "" = the list

    function full(p) { return p.startsWith("~/") ? pane.home + p.substring(1) : p; }
    function short(p) { return p.startsWith(pane.home + "/") ? "~" + p.substring(pane.home.length) : p; }
    // a file you pick stops following Claude; one the follow opens does not
    function open(path, line, find, byFollow) {
        const p = pane.full(path);
        if (!byFollow) pane.follow = false;
        if (!pane.opened.includes(p)) pane.opened = pane.opened.concat([p]);
        pane.active = p;
        viewer.goTo(line, find);
    }
    function show(p) { pane.follow = pane.follow && p === pane.active; pane.active = p; }
    function close(p) {
        const i = pane.opened.indexOf(p);
        pane.opened = pane.opened.filter(x => x !== p);
        if (pane.active === p) pane.active = pane.opened[Math.min(i, pane.opened.length - 1)] ?? "";
    }
    // where a path lives, said short: inside the project from its root, else from ~
    function place(dir) {
        if (pane.repo.length && (dir === pane.repo || dir.startsWith(pane.repo + "/"))) return project.name + dir.substring(pane.repo.length);
        return pane.short(dir);
    }

    // ── follow: this turn's edits open as Claude makes them ───────────────
    property bool follow: true
    readonly property var lastEdit: {
        if (pane.derived) return pane.derived.lastEdit;
        for (let i = pane.items.length - 1; i >= 0; i--) {
            const it = pane.items[i];
            if (it.role === "user" && it.kind === "text") return null;
            if (it.kind === "tool" && (it.files ?? []).length === 1)
                return { key: `${it.ts ?? i}|${it.files[0].path}`, path: it.files[0].path,
                         find: ((it.new ?? "").split("\n").find(l => l.trim().length) ?? "").trim() };
        }
        return null;
    }
    property string lastEditKey: ""
    property bool primed: false      // the session's edits so far are history: only new ones are followed
    onLastEditChanged: {
        const e = pane.lastEdit;
        if (!e || e.key === pane.lastEditKey) return;
        pane.lastEditKey = e.key;
        // not over the live view: it is what the person chose to watch
        if (pane.primed && pane.follow && !pane.liveOpen) pane.open(e.path, 0, e.find, true);
    }
    onSessionIdChanged: { pane.compare = null; pane.liveOpen = false; pane.liveDir = ""; pane.mapPicked = ""; pane.mapPickedName = ""; pane.opened = []; pane.active = ""; pane.follow = true; pane.primed = false; pane.lastEditKey = pane.lastEdit ? pane.lastEdit.key : ""; primeLater.restart(); }
    Timer { id: primeLater; interval: 1500; onTriggered: { pane.lastEditKey = pane.lastEdit ? pane.lastEdit.key : ""; pane.primed = true; } }
    function setFollow(on) {
        pane.follow = on;
        if (on && pane.lastEdit) pane.open(pane.lastEdit.path, 0, pane.lastEdit.find, true);
    }

    function openInCode(p, line) {
        Quickshell.execDetached([`${Directories.tacitBin}/code-file`, p, String(line ?? 0)]);
    }

    // ── what the session touched: edits, new files, reads; newest first ────
    // The loaded conversation gives the order and the reads; the host's list the totals and the
    // files changed earlier than what is loaded (after the rest, latest first).
    // (built only while Files shows: hidden, it costs nothing; shown again, it is built once)
    readonly property var touched: {
        if (!pane.visible) return [];
        const seen = {}, out = [], total = {};
        for (const f of pane.changes.files ?? []) total[f.path] = f;
        if (pane.derived) for (const t of pane.derived.touched) { const f = Object.assign({}, t); seen[f.path] = f; out.push(f); }
        else for (let i = pane.items.length - 1; i >= 0; i--) {
            const it = pane.items[i];
            if (it.kind !== "tool") continue;
            let list = [];
            if ((it.files ?? []).length) list = it.files.map(f => ({ path: f.path, kind: f.kind === "write" ? "write" : "edit", add: f.add ?? 0, del: f.del ?? 0 }));
            // Codex reads a picture with view_image, its summary the full path
            else if ((it.tool === "Read" || it.tool === "view_image") && (it.summary ?? "").length) list = [{ path: pane.full(it.summary), kind: "read", add: 0, del: 0 }];
            for (const f of list) {
                const e = seen[f.path];
                if (e) { if (e.kind === "read" && f.kind !== "read") e.kind = f.kind; e.add += f.add; e.del += f.del; continue; }
                seen[f.path] = f;
                out.push(f);
            }
        }
        for (const f of out) if (total[f.path]) { f.add = total[f.path].add ?? f.add; f.del = total[f.path].del ?? f.del; }
        for (const f of (pane.changes.files ?? []).slice().reverse())
            if (!seen[f.path]) out.push({ path: f.path, kind: f.created ? "write" : "edit", add: f.add ?? 0, del: f.del ?? 0 });
        return out;
    }

    // the list's rows: what the session edited, newest first, each with its folder beside it; what it
    // only read folds into one line (a session reads dozens of files and pictures it never changes)
    property bool showRead: false
    readonly property var touchedRows: {
        const edited = pane.touched.filter(f => f.kind !== "read");
        const read = pane.touched.filter(f => f.kind === "read");
        const out = [];
        if (edited.length) {
            out.push({ dir: true, label: "Edited" });
            for (const f of edited) out.push(Object.assign({ dir: false }, f));
        }
        if (read.length) {
            out.push({ dir: true, label: "Read", more: pane.showRead ? "Hide" : `${read.length} ${read.length === 1 ? "file" : "files"}` });
            if (pane.showRead) for (const f of read) out.push(Object.assign({ dir: false }, f));
        }
        return out;
    }

    // ── the project: the git repository the session runs in, if any ────────
    // Deferred until FilesPane is actually shown so switching sessions on Results/Activity never
    // spawns git or builds an offscreen CodeTree for the whole repository.
    property string repo: ""
    property bool repoChecked: false
    onCwdChanged: { pane.repo = ""; pane.repoChecked = false; if (pane.visible) pane.findRepo(); }
    onVisibleChanged: { if (pane.visible && !pane.repoChecked && pane.cwd.length) pane.findRepo(); }
    Component.onCompleted: { if (pane.visible) pane.findRepo(); primeLater.start(); }
    // the command is set here, not bound: a binding could still hold the last folder when it starts
    function findRepo() {
        pane.repo = "";
        pane.repoChecked = true;
        topProc.running = false;
        if (!pane.cwd.length) return;
        topProc.command = ["git", "-C", pane.cwd, "rev-parse", "--show-toplevel"];
        topProc.running = true;
    }
    Process {
        id: topProc
        stdout: StdioCollector { onStreamFinished: { const t = this.text.trim(); pane.repo = t; if (t.length && project.root !== t) project.setRoot(t); } }
    }
    CodeProject { id: project }
    readonly property var codeProject: project

    // ── header: the panel's tabs; for a file, Graphis and Files ────────────
    component Act: Rectangle {
        id: actBtn
        property string text: ""
        property int size: 16
        property string tip: ""
        signal clicked()
        width: 28
        height: 28
        radius: S.DS.rControl
        color: actArea.pressed ? S.DS.washActive : actArea.containsMouse ? S.DS.washHover : "transparent"
        Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
        S.TGlyph {
            anchors.centerIn: parent
            text: actBtn.text
            size: actBtn.size
            ink: actArea.containsMouse ? "main" : "sec"
        }
        MouseArea { id: actArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: actBtn.clicked() }
        S.TTooltip { text: actBtn.tip; hovered: actArea.containsMouse && !actArea.pressed }
    }
    Item {
        id: header
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 56
        PanelTabs {
            anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
            names: pane.tabs
            current: "files"
            onPicked: key => pane.tabPicked(key)
        }
        Row {
            anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
            spacing: 4
            S.TButton {
                visible: pane.lastEdit !== null
                anchors.verticalCenter: parent.verticalCenter
                text: "Follow"
                variant: pane.follow ? "subtle" : "word"
                compact: true
                tooltip: pane.follow ? "Following your agent's edits" : "Follow your agent's edits"
                onClicked: pane.setFollow(!pane.follow)
            }
            Act { visible: pane.active.length > 0; anchors.verticalCenter: parent.verticalCenter; text: "folder_open"; tip: "Show in Files"; onClicked: Quickshell.execDetached(["qs", "-p", Directories.shellFile, "ipc", "call", "files", "reveal", pane.active]) }
            Act { visible: pane.active.length > 0; anchors.verticalCenter: parent.verticalCenter; text: "open_in_new"; tip: "Open in Graphis"; onClicked: pane.openInCode(pane.active, 0) }
            Act { anchors.verticalCenter: parent.verticalCenter; text: "close"; size: 18; tip: "Close (Ctrl+Alt+B)"; onClicked: pane.closeRequested() }
        }
    }

    // the list, then one chip per open file (the composer's chip)
    component Chip: Rectangle {
        id: chip
        property string label: ""
        property string glyph: ""
        property bool on: false
        property bool closable: false
        signal clicked()
        signal closed()
        width: chipInner.implicitWidth + 20
        height: 28
        radius: S.DS.rPill
        color: chip.on ? S.DS.washActive : chipArea.containsMouse ? S.DS.washHover : "transparent"
        Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
        MouseArea { id: chipArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; acceptedButtons: Qt.LeftButton | Qt.MiddleButton
            onClicked: m => { if (m.button === Qt.MiddleButton && chip.closable) chip.closed(); else chip.clicked(); } }
        Row {
            id: chipInner
            anchors.centerIn: parent
            spacing: 5
            S.TGlyph { visible: chip.glyph.length > 0; text: chip.glyph; size: 15; anchors.verticalCenter: parent.verticalCenter; ink: chip.on ? "main" : "sec" }
            S.TText { visible: chip.label.length > 0; text: chip.label; role: "row"; size: 13; wght: chip.on ? 520 : 450; anchors.verticalCenter: parent.verticalCenter; ink: chip.on ? "main" : "sec" }
            S.TGlyph {
                visible: chip.closable && (chip.on || chipArea.containsMouse)
                text: "close"
                size: 13
                anchors.verticalCenter: parent.verticalCenter
                ink: xArea.containsMouse ? "main" : "meta"
                MouseArea { id: xArea; anchors { fill: parent; margins: -4 } hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: chip.closed() }
            }
        }
    }
    Item {
        id: chipRow
        visible: pane.opened.length > 0
        anchors { left: parent.left; leftMargin: 12; right: parent.right; rightMargin: 12; top: header.bottom; topMargin: 4 }
        height: 28
    }
    ListView {
        id: chips
        visible: pane.opened.length > 0
        anchors { left: chipRow.left; right: chipRow.right; top: chipRow.top }
        height: 28
        orientation: ListView.Horizontal
        spacing: 4
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: pane.opened.length > 0 ? [""].concat(pane.opened) : []
        delegate: Chip {
            required property string modelData
            glyph: modelData.length ? "" : "list"
            label: modelData.length ? modelData.split("/").pop() : ""
            on: pane.active === modelData
            closable: modelData.length > 0
            onClicked: pane.show(modelData)
            onClosed: pane.close(modelData)
        }
    }
    // the open file's place, quietly
    Item {
        id: where
        visible: pane.active.length > 0
        anchors { left: parent.left; leftMargin: 20; right: parent.right; rightMargin: 16; top: chipRow.bottom; topMargin: 8 }
        height: 24
        S.TText {
            anchors { left: parent.left; right: previewAction.visible ? previewAction.left : htmlAction.visible ? htmlAction.left : parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
            text: pane.place(pane.active.substring(0, pane.active.lastIndexOf("/"))) + (viewer.isImage || !viewer.loaded || viewer.problem.length ? "" : `  ·  ${viewer.lineCount} lines`)
            elide: Text.ElideMiddle
            role: "meta"
            size: 13
            tabular: true
            ink: "meta"
        }
        Rectangle {
            id: previewAction
            visible: viewer.isMarkdown
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            width: previewLbl.implicitWidth + 14
            height: 24
            radius: S.DS.rControl
            color: mdArea.pressed ? S.DS.washActive : mdArea.containsMouse ? S.DS.washHover : "transparent"
            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
            S.TText {
                id: previewLbl
                anchors.centerIn: parent
                text: viewer.showSource ? "Preview" : "Source"
                role: "row"
                size: 13
                wght: 500
                ink: mdArea.containsMouse ? "main" : "sec"
            }
            MouseArea { id: mdArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: viewer.showSource = !viewer.showSource }
        }
        Rectangle {
            id: htmlAction
            visible: viewer.ext === "html" || viewer.ext === "htm"
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            width: htmlLbl.implicitWidth + 14
            height: 24
            radius: S.DS.rControl
            color: htmlArea.pressed ? S.DS.washActive : htmlArea.containsMouse ? S.DS.washHover : "transparent"
            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
            S.TText {
                id: htmlLbl
                anchors.centerIn: parent
                text: "Open preview"
                role: "row"
                size: 13
                wght: 500
                ink: htmlArea.containsMouse ? "main" : "sec"
            }
            MouseArea { id: htmlArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Qt.openUrlExternally(FileUtils.fileUrl(pane.active)) }
        }
    }

    FileViewer {
        id: viewer
        visible: pane.active.length > 0
        anchors { left: parent.left; right: parent.right; top: where.bottom; topMargin: 8; bottom: parent.bottom }
        path: pane.active
        onOpenInCode: line => pane.openInCode(pane.active, line)
    }

    // the live view exists only while it is open (it asks agent-host for the folder while it shows)
    Loader {
        active: pane.liveOpen
        visible: pane.liveOpen && pane.compare === null && pane.active.length === 0
        anchors { left: parent.left; right: parent.right; top: header.bottom; bottom: parent.bottom }
        sourceComponent: LiveView {
            host: pane.host
            sessionId: pane.sessionId
            dir: pane.liveDir
            home: pane.cwd.split("/").filter(x => x.length).pop() ?? ""
            beat: pane.liveBeat
            onDirAsked: rel => pane.liveDir = rel
            onClosed: pane.liveOpen = false
            onFileAsked: rel => pane.openCompare(`${pane.cwd}/${rel}`)
            onFileOpened: rel => pane.open(`${pane.cwd}/${rel}`, 0, "")
        }
    }

    Loader {
        active: pane.compare !== null
        visible: pane.compare !== null
        anchors { left: parent.left; right: parent.right; top: header.bottom; bottom: parent.bottom }
        sourceComponent: ComparePage {
            name: pane.compare?.name ?? ""
            before: pane.compare?.before ?? ""
            after: pane.compare?.after ?? ""
            kind: pane.compare?.kind ?? ""
            from: pane.compare?.from ?? ""
            home: pane.cwd.split("/").filter(x => x.length).pop() ?? ""
            place: pane.compare?.place ?? ""
            added: pane.compare?.added ?? 0
            removed: pane.compare?.removed ?? 0
            onClosed: pane.compare = null
        }
    }

    // ── the list: the map, then what the session read and the project's tree, in one scroller ──
    WorkMap {
        id: workMap
        visible: pane.active.length === 0 && pane.compare === null && !pane.liveOpen
        anchors { left: parent.left; right: parent.right; top: chipRow.visible ? chipRow.bottom : header.bottom; topMargin: 4; bottom: parent.bottom }
        host: pane.host
        sessionId: pane.sessionId
        cwd: pane.cwd
        changes: pane.changes
        derived: pane.derived
        livefs: pane.livefs
        livefsTurn: pane.livefsTurn
        copyFiles: pane.showingKept ? pane.lastCopyFiles : pane.copyFiles
        kept: pane.showingKept
        compares: pane.copyOf.length > 0 && pane.copyAfter.length > 0 && !pane.showingKept
        layerRoot: pane.showingKept ? "" : pane.copyAfter
        chooseItems: pane.chooseItems
        chosen: pane.chosen
        onChooseToggled: p => pane.chooseToggled(p)
        running: pane.running
        picked: pane.mapPicked
        onRowPicked: (rel, name) => { pane.mapPicked = rel; pane.mapPickedName = rel.length ? name : ""; }
        onFileOpened: p => pane.copyOf.length && pane.copyAfter.length ? pane.openCompare(p) : pane.open(p, 0, "")
        onLiveAsked: rel => { pane.liveDir = rel; pane.liveOpen = true; }
        footer: Column {
            id: column
            width: workMap.width
            Item { visible: workMap.count > 0; width: 1; height: 10 }
            Repeater {
                // the map lists what changed; only what the session read stays here
                model: workMap.count > 0 ? pane.touchedRows.filter(r => r.label === "Read" || (!r.dir && r.kind === "read")) : pane.touchedRows
                delegate: Item {
                    id: row
                    required property var modelData
                    width: workMap.width
                    height: row.modelData.dir ? 32 : 36
                    Rectangle {
                        visible: !row.modelData.dir || (row.modelData.more ?? "").length > 0
                        anchors { fill: parent; leftMargin: 8; rightMargin: 8; topMargin: 1; bottomMargin: 1 }
                        radius: S.DS.rControl
                        color: !row.modelData.dir && pane.active === row.modelData.path ? S.DS.washActive
                             : rowArea.containsMouse ? S.DS.washSubtle : "transparent"
                        Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                    }
                    S.TText {
                        visible: row.modelData.dir
                        anchors { left: parent.left; leftMargin: 20; right: parent.right; rightMargin: 20; verticalCenter: parent.verticalCenter }
                        text: row.modelData.label ?? ""
                        elide: Text.ElideMiddle
                        role: "section"
                        size: 13
                        wght: 560
                        ink: "meta"
                    }
                    S.TText {
                        visible: row.modelData.dir && (row.modelData.more ?? "").length > 0
                        anchors { right: parent.right; rightMargin: 20; verticalCenter: parent.verticalCenter }
                        text: `${row.modelData.more ?? ""} ›`
                        role: "meta"
                        size: 13
                        tabular: true
                        ink: rowArea.containsMouse ? "main" : "sec"
                    }
                    S.TGlyph {
                        id: rowGlyph
                        visible: !row.modelData.dir
                        anchors { left: parent.left; leftMargin: 20; verticalCenter: parent.verticalCenter }
                        text: row.modelData.dir ? "" : tree.glyphFor(row.modelData.path.split("/").pop())
                        size: 16
                        ink: "meta"
                    }
                    Row {
                        id: rowName
                        visible: !row.modelData.dir
                        anchors { left: rowGlyph.right; leftMargin: 10; right: rowStat.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        spacing: 8
                        clip: true
                        S.TText { id: fileName; text: row.modelData.dir ? "" : row.modelData.path.split("/").pop(); role: "row"; size: 14; wght: 470; ink: "main" }
                        S.TText {
                            anchors.baseline: fileName.baseline
                            width: Math.max(0, parent.width - fileName.width - 8)
                            // the folder by its last part: the full path is in the tooltip and one click away
                            text: row.modelData.dir ? "" : pane.place(row.modelData.path.substring(0, row.modelData.path.lastIndexOf("/"))).split("/").slice(-1)[0]
                            elide: Text.ElideMiddle
                            role: "meta"
                            size: 13
                            ink: "meta"
                        }
                    }
                    Row {
                        id: rowStat
                        visible: !row.modelData.dir
                        anchors { right: parent.right; rightMargin: 20; verticalCenter: parent.verticalCenter }
                        spacing: 8
                        S.TText { visible: row.modelData.kind === "read"; text: "read"; role: "meta"; size: 13; ink: "meta" }
                        S.TText { visible: row.modelData.add > 0; text: `+${row.modelData.add}`; role: "meta"; size: 13; tabular: true; ink: "success" }
                        S.TText { visible: row.modelData.del > 0; text: `−${row.modelData.del}`; role: "meta"; size: 13; tabular: true; ink: "risk" }
                    }
                    MouseArea {
                        id: rowArea
                        enabled: !row.modelData.dir || (row.modelData.more ?? "").length > 0
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: m => row.modelData.dir ? (pane.showRead = !pane.showRead)
                            : (m.modifiers & Qt.ControlModifier) ? pane.openInCode(row.modelData.path, 0) : pane.open(row.modelData.path, 0, "")
                    }
                }
            }

            Item {
                visible: pane.repo.length > 0
                width: parent.width
                height: workMap.count > 0 ? 44 : 32
                Row {
                    anchors { left: parent.left; leftMargin: 20; bottom: parent.bottom; bottomMargin: 6 }
                    spacing: 8
                    S.TText { text: "Project files"; role: "section"; size: 13; wght: 560; ink: "meta"; anchors.verticalCenter: parent.verticalCenter }
                    S.TText { text: `·  ${project.name}`; role: "meta"; size: 13; wght: 500; ink: "sec"; anchors.verticalCenter: parent.verticalCenter }
                }
            }
            CodeTree {
                id: tree
                visible: pane.repo.length > 0
                width: workMap.width
                height: contentHeight
                interactive: false
                project: pane.codeProject   // (inside the list's footer a bare `project` is the tree's own property)
                onOpenFile: rel => pane.open(project.root + "/" + rel, 0, "")
                onWatchFile: rel => pane.open(project.root + "/" + rel, 0, "")
                onOpenElsewhere: rel => {
                    const abs = project.root + "/" + rel;
                    const ext = rel.includes(".") ? rel.split(".").pop().toLowerCase() : "";
                    if (["png", "jpg", "jpeg", "gif", "webp", "svg", "bmp", "avif"].includes(ext))
                        pane.open(abs, 0, "");
                    else if (["pdf", "mp4", "mkv", "webm", "mov", "mp3", "flac", "ogg", "wav", "m4a", "ico"].includes(ext))
                        Quickshell.execDetached([`${Directories.tacitBin}/viewer-open`, abs]);
                    else
                        Qt.openUrlExternally(FileUtils.fileUrl(abs));
                }
            }

            S.TText {
                visible: pane.touched.length === 0 && pane.repo.length === 0 && workMap.count === 0
                x: 20
                width: workMap.width - 40
                topPadding: 12
                text: "Files this session reads or changes show up here."
                wrapMode: Text.Wrap
                role: "row"
                size: 14
                ink: "meta"
            }
            Item { width: 1; height: 16 }
        }
    }
}
