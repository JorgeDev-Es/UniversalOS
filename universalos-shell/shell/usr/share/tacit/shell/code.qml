//@ pragma UseQApplication
//@ pragma AppId graphis
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

// The code editor: an ordinary tiled window on the shell's own design language.
// Run as its own instance (`qs -p ~/.config/quickshell/tacit/code.qml`), so a
// fault here never touches the bar, island or lock. CODE_PROJECT picks the
// project; without it the window opens on the project picker.

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.primitives
import qs.modules.common.functions
import qs.modules.stratum as S
import "modules/code"

ApplicationWindow {
    id: root

    property var docs: []          // [{ rel, doc }]
    property int current: -1
    readonly property var cur: root.current >= 0 && root.current < root.docs.length ? root.docs[root.current].doc : null
    property bool treeShown: true
    readonly property int railWidth: Math.round(Math.max(228, Math.min(276, root.width * 0.24)))
    property var ask: null         // { text, buttons: [{ label, run, accent }], doc: the file it is about }
    // a file's own question (changed on disk, couldn't save, gone from disk) arriving while another is asked waits here:
    // it used to replace the one showing, and that file stayed in conflict with no question and a Save that did nothing.
    // It is the same question only for the same file (two open index.js shared one, and the second never came), and
    // one whose file was closed while it waited is dropped.
    property var waitingAsks: []
    function askLater(q) {
        if (root.ask === null) { root.ask = q; return; }
        const same = w => w.doc === q.doc && w.text === q.text;
        if (same(root.ask) || root.waitingAsks.some(same)) return;
        root.waitingAsks = root.waitingAsks.concat([q]);
    }
    function nextAsk() {
        if (root.ask !== null) return;
        const open = root.waitingAsks.filter(w => !w.doc || root.docs.some(d => d.doc === w.doc));
        root.waitingAsks = open.slice(1);
        if (open.length) root.ask = open[0];
    }
    // a file's name in its question: with its folder when another open file has the same name, as its tab shows it
    function nameOf(rel) {
        const parts = rel.split("/"), base = parts[parts.length - 1];
        const twin = root.docs.some(d => d.rel !== rel && d.rel.split("/").pop() === base);
        return twin && parts.length > 1 ? `${parts[parts.length - 2]}/${base}` : base;
    }
    property int askAt: 0          // the button the keyboard is on
    // what is true of the open file besides its name, in one line
    readonly property string curState: !root.cur ? ""
        : root.cur.problem.length ? root.cur.problem
        : root.cur.missing ? "Gone from disk"
        : root.cur.conflicted ? "Changed on disk — answer below"
        : root.cur.held ? "Typing out change — Esc to stop" : ""
    property var typed: ({})       // files whose change was typed out in full this session: they open as written
    // Type out changes: a changed file opens as it was and each key brings the change back.
    // Off by default (a changed file opens as it is, with the diff gutter); Ctrl+Alt+T or the
    // status line turns it on, and `f` in the tree still types one change on request.
    FileView {
        id: typingFile
        path: FileUtils.trimFileProtocol(`${Directories.state}/user/code-typing.txt`)
        blockLoading: false
        printErrors: false
        onLoaded: {
            const t = (text() || "").trim();
            root.typingAllowed = t.length > 0;
            root.typing = root.typingAllowed && t === "on";
        }
    }
    // The owner's alone (2026-10-15: "typing feature exclusive to me only"): the switch, its key and `f` in the tree
    // exist only where this file does. A new install has none, so nobody else sees it; `ipc call code setTyping` makes it.
    property bool typingAllowed: false
    property bool typing: false
    function setTyping(on) {
        typingFile.setText(on ? "on\n" : "off\n");
        root.typingAllowed = true;
        root.typing = on;
        // a file already half typed out would otherwise stay stuck holding the keyboard
        if (!on) for (const d of root.docs) if (d.doc) d.doc.abandon();
    }

    visible: true
    // An app does not reload itself when a file in the shared config changes: a reload rebuilt the
    // window as visible, so every deploy (even one only for the shell) popped a closed app back up.
    // New code arrives the next time the app starts.
    Binding { target: Quickshell; property: "watchFiles"; value: false }
    minimumWidth: 640
    minimumHeight: 400
    // The window is this editor by name, and window rules can match the suffix or its
    // appId (`graphis`).
    title: project.root.length ? `${project.name} — Graphis` : "Graphis"
    color: "transparent"

    // ── the window's own shape, as Files remembers its own (services/Files.qml windowState) ──
    property bool _shapeApplied: false
    FileView {
        id: shapeFile
        path: FileUtils.trimFileProtocol(`${Directories.state}/user/code-window.txt`)
        blockLoading: false
        printErrors: false
        onLoaded: {
            if (root._shapeApplied) return;
            root._shapeApplied = true;
            const s = (text() || "").trim().split(/\s+/).map(Number);
            if (s.length === 2 && s[0] >= 640 && s[1] >= 400) {
                root.width = s[0];
                root.height = s[1];
            }
        }
    }
    width: 1280
    height: 820
    function rememberShape() {
        if (root.width >= 640 && root.height >= 400)
            shapeFile.setText(`${Math.round(root.width)} ${Math.round(root.height)}\n`);
    }

    Component.onCompleted: {
        MaterialThemeLoader.reapplyTheme();
        const dir = Quickshell.env("CODE_PROJECT");
        if (dir && dir.length) root.openProject(dir);
        else { picker.refresh(); picker.focusFilter(); }
    }

    // the project's language servers (only those installed); each open file tells its own
    LspClient {
        id: lspClient
        root: project.root
    }
    // F12 / Ctrl+click landed: a file of this project opens there; anything outside it is said, not opened
    function openAt(path, line, ch) {
        if (path.startsWith(project.root + "/")) {
            root.openFile(path.substring(project.root.length + 1), false);
            if (root.cur) root.cur.goToLineCol(line, ch);
        } else root.tell(`Defined outside this project, in ${path.replace(Quickshell.env("HOME"), "~")}`);
    }

    CodeProject {
        id: project
        awake: root.visible          // a closed window only hides: stop asking git while it is away
    }
    onActiveChanged: if (root.active) project.quicken()

    // Shared Tacit window ground (eliminates synchronous startup disk read)
    readonly property color material: ColorUtils.transparentize(Tacit.windowGround, Tacit.windowSeeThrough)

    // ── the text size, Ctrl+= and Ctrl+-, kept between runs ─────────────────
    FileView {
        id: zoomFile
        path: FileUtils.trimFileProtocol(`${Directories.state}/user/code-zoom.txt`)
        blockLoading: false
        printErrors: false
        onLoaded: {
            const n = parseInt(text());
            if (n >= 10 && n <= 32) root.fontSize = n;
        }
    }
    property int fontSize: 15
    function zoom(d) {
        root.fontSize = d === 0 ? 15 : Math.max(10, Math.min(32, root.fontSize + d));
        zoomFile.setText(`${root.fontSize}\n`);
    }
    Shortcut { sequences: ["Ctrl+=", "Ctrl++"]; onActivated: root.zoom(1) }
    Shortcut { sequence: "Ctrl+-"; onActivated: root.zoom(-1) }
    Shortcut { sequence: "Ctrl+0"; onActivated: root.zoom(0) }

    // a right click in the text: the clipboard, then the line commands
    function textMenu(d, x, y) {
        const items = [];
        if (d.hasSelection) items.push({ label: "Cut", key: "Ctrl+X", run: () => d.cut() }, { label: "Copy", key: "Ctrl+C", run: () => d.copy() });
        items.push({ label: "Paste", key: "Ctrl+V", run: () => d.paste() },
            { label: "Select All", key: "Ctrl+A", run: () => d.selectAll() },
            { label: "Comment Line", key: "Ctrl+/", line: true, run: () => d.toggleComment() },
            { label: "Duplicate Line", key: "Ctrl+Shift+D", run: () => d.duplicateLines() },
            { label: d.wrap ? "Don't Wrap Lines" : "Wrap Lines", key: "Alt+Z", run: () => d.wrapSet = !d.wrap },
            { label: "Find", key: "Ctrl+F", line: true, run: () => find.open("find", d.selection) });
        const at = d.mapToItem(menu, x, y);
        menu.open(at.x, at.y, items);
    }

    // ── recent projects ─────────────────────────────────────────────────────
    FileView {
        id: recentFile
        path: `${Directories.state}/user/code-projects.txt`
        blockLoading: false
        printErrors: false
        onLoaded: {
            root.recentsCache = (text() || "").split("\n").filter(l => l.length);
            if (!project.root.length) picker.refresh();
        }
    }
    property var recentsCache: []
    function recents() { return root.recentsCache; }
    function remember(dir) {
        const list = [dir].concat(root.recents().filter(p => p !== dir)).slice(0, 20);
        root.recentsCache = list;
        recentFile.setText(list.join("\n") + "\n");
    }

    // ── projects and files ──────────────────────────────────────────────────
    // A tab restored from the last session has no doc until it is shown (materialize): opening a project with
    // twenty tabs builds one editor, not twenty.
    // `within`, when given, narrows it to the tabs it accepts
    function unsavedDocs(within) { return root.docs.filter(d => d.doc && d.doc.dirty && !d.doc.session && (!within || within(d))); }

    // Nothing that throws away every open buffer happens without asking first. The answer
    // arrives later, so `then` carries the rest of the work.
    function guardUnsaved(then, within) {
        const unsaved = root.unsavedDocs(within);
        if (unsaved.length === 0) { then(); return; }
        if (root.ask !== null) { if (typeof askBar !== "undefined") askBar.focusAnswer(); return; }
        root.ask = { text: unsaved.length === 1 ? `Save changes to ${unsaved[0].rel.split("/").pop()}?`
            : `${Voice.count(unsaved.length, "file")} have unsaved changes.`, buttons: [
            { label: unsaved.length === 1 ? "Save" : "Save all", accent: true, run: () => {
                let ok = true;
                for (const d of unsaved) if (root.docs.indexOf(d) >= 0 && !d.doc.save()) ok = false;
                if (ok) then();      // a write that failed says so and keeps the file open
            } },
            { label: "Don't save", risk: true, run: () => then() },
            { label: "Cancel", run: () => {} }] };
    }

    function openProject(dir) { root.guardUnsaved(() => root.setProject(dir)); }
    // Switching: the project's name at the top of the files (or Ctrl+O) brings the picker over the editor; the open
    // files stay until another project is chosen, and Esc goes back to them.
    property bool picking: false
    function pickProject() { if (project.root.length) { picker.clearFilter(); root.picking = true; picker.focusFilter(); } }
    function chooseProject(dir) {
        picker.clearFilter();
        root.picking = false;
        if (dir === project.root) root.refocus();
        else root.openProject(dir);
    }
    function setProject(dir) {
        dir = dir.replace(/\/+$/, "");
        root.picking = false;      // the picker would stay over the project that was just opened (code-open)
        root.saveSession();
        // saved or let go on purpose (guardUnsaved asked first): nothing kept to offer when this project opens again
        for (const d of root.docs) if (d.doc) { root.dropKept(d.doc.abs); d.doc.destroy(); }
        root.docs = []; root.current = -1;
        project.setRoot(dir);
        root.remember(dir);
        tree.forceActiveFocus();
        root.restoreSession(dir);
        root.offerKept(dir);
    }
    function clearProject() {
        root.saveSession();
        for (const d of root.docs) if (d.doc) d.doc.destroy();
        root.docs = []; root.current = -1;
        project.setRoot("");
    }

    // Wherever the keyboard should go when a surface closes or hides.
    function refocus() {
        // the picker over the open files keeps the keys: typing there went into the file hidden under it
        if (root.picking || !project.root.length) picker.focusFilter();
        else if (root.cur) root.cur.focusEditor();
        else if (root.treeShown) tree.forceActiveFocus();
    }

    function openFile(rel, watch) {
        root.picking = false;      // a file opened from outside (code-file) is not left behind the picker
        let i = root.docs.findIndex(d => d.rel === rel);
        if (i >= 0 && watch) { if (root.docs[i].doc) root.docs[i].doc.destroy(); root.docs = root.docs.filter((_, j) => j !== i); i = -1; }
        if (i < 0) {
            const doc = docComp.createObject(stack, { rel: rel, abs: project.root + "/" + rel, project: project,
                status: (root.typing || watch) && !root.typed[rel] ? (project.changes[rel] || "") : "", watchOnOpen: !!watch });
            root.docs = root.docs.concat([{ rel: rel, doc: doc }]);
            i = root.docs.length - 1;
        }
        root.show(i);
    }

    function show(i) {
        root.materialize(i);
        root.current = i;
        if (root.cur) { project.reveal(root.docs[i].rel); root.refocus(); }
        sessionLater.restart();
    }
    function materialize(i) {
        const e = root.docs[i];
        if (!e || e.doc) return;
        e.doc = docComp.createObject(stack, { rel: e.rel, abs: project.root + "/" + e.rel, project: project, status: "", watchOnOpen: false });
        if (e.cursor || e.y) e.doc.restoreView(e.cursor || 0, e.y || 0);
        root.docs = root.docs.slice();
    }

    function closeDoc(i, force) {
        const d = root.docs[i];
        if (!d) return;
        if (!force && d.doc && d.doc.dirty && !d.doc.session) {
            if (root.ask !== null) { if (typeof askBar !== "undefined") askBar.focusAnswer(); return; }
            // the doc, not the index: closing another tab while the question is up renumbers them
            root.ask = { text: `Save changes to ${d.rel.split("/").pop()}?`, buttons: [
                { label: "Save", accent: true, run: () => { if (d.doc.save()) root.closeDoc(root.docs.indexOf(d), true); } },
                { label: "Don't save", risk: true, run: () => root.closeDoc(root.docs.indexOf(d), true) },
                { label: "Cancel", run: () => {} }] };
            return;
        }
        if (d.doc) { root.dropKept(d.doc.abs); d.doc.destroy(); }
        const was = root.current;
        root.docs = root.docs.filter((_, j) => j !== i);
        sessionLater.restart();
        // closing a tab behind the one being edited keeps that one: only its number moves down
        if (i === was) root.show(Math.min(i, root.docs.length - 1));
        else if (i < was) root.current = was - 1;
        if (root.docs.length === 0) { root.current = -1; project.active = ""; tree.forceActiveFocus(); }
    }

    function answer(i) {
        if (!root.ask) return;
        if (i < 0) { root.ask = null; root.nextAsk(); return; }      // Esc on a question that can wait
        const b = root.ask.buttons[i];
        if (!b) return;
        root.ask = null;
        b.run();
        root.nextAsk();
    }
    onAskChanged: {
        if (root.ask === null) root.refocus();
        // a second question arriving over the first keeps the keyboard on it
        else if (askBar.visible) { root.askAt = 0; askBar.forceActiveFocus(); }
    }

    function quit() {
        root.rememberShape();
        root.saveSession();
        // saved or let go on purpose: nothing kept to offer next time
        root.guardUnsaved(() => { for (const d of root.docs) if (d.doc) root.dropKept(d.doc.abs); Qt.quit(); });
    }

    // ── the session: open files, the cursor and scroll in each, per project ──
    property var sessionsCache: ({})
    property bool sessionsLoaded: false
    property string pendingSessionDir: ""
    FileView {
        id: sessionFile
        path: FileUtils.trimFileProtocol(`${Directories.state}/user/code-sessions.json`)
        blockLoading: false
        printErrors: false
        onLoaded: {
            try { root.sessionsCache = JSON.parse(text() || "{}"); } catch (e) { root.sessionsCache = ({}); }
            root.sessionsLoaded = true;
            if (root.pendingSessionDir.length && root.pendingSessionDir === project.root && root.docs.length === 0) {
                const dir = root.pendingSessionDir;
                root.pendingSessionDir = "";
                root._applySession(dir);
            }
        }
        onLoadFailed: {
            root.sessionsCache = ({});
            root.sessionsLoaded = true;
            root.pendingSessionDir = "";
        }
    }
    Timer { id: sessionLater; interval: 800; onTriggered: root.saveSession() }
    Connections { target: root.cur; function onLineChanged() { sessionLater.restart(); } }
    function sessions() { return Object.assign({}, root.sessionsCache); }
    function saveSession() {
        if (!project.root.length) return;
        const all = root.sessions();
        all[project.root] = { current: root.current, at: Date.now(), tabs: root.docs.map(d =>
            d.doc ? { rel: d.rel, cursor: d.doc.cursorPos(), y: Math.round(d.doc.scrollY()) } : { rel: d.rel, cursor: d.cursor || 0, y: d.y || 0 }) };
        const out = {};
        for (const k of Object.keys(all).sort((a, b) => (all[b].at || 0) - (all[a].at || 0)).slice(0, 30)) out[k] = all[k];
        root.sessionsCache = out;
        sessionFile.setText(JSON.stringify(out) + "\n");
    }
    function restoreSession(dir) {
        if (!root.sessionsLoaded) {
            root.pendingSessionDir = dir;
            return;
        }
        root.pendingSessionDir = "";
        root._applySession(dir);
    }
    function _applySession(dir) {
        const s = root.sessionsCache[dir];
        if (!s || !s.tabs || !s.tabs.length) return;
        root.docs = s.tabs.map(t => ({ rel: t.rel, doc: null, cursor: t.cursor, y: t.y }));
        root.show(s.current >= 0 && s.current < root.docs.length ? s.current : 0);
        // a file deleted since the last session is not brought back as an empty tab
        if (root.cur && root.cur.missing) root.closeDoc(root.current, true);
    }

    // ── unsaved work kept aside: a crash or a power cut loses nothing ────────
    // Every file with unsaved changes is written, two seconds after its last change, to its own record in the
    // state folder; a save, a close or a quit that let the changes go removes it. A project that opens with records
    // asks once for all of them.
    readonly property string keptDir: FileUtils.trimFileProtocol(`${Directories.state}/user/graphis-unsaved`)
    function keptPath(abs) { return `${root.keptDir}/${Qt.md5(abs)}.json`; }
    property var keptText: ({})        // abs -> the text last written for it
    property bool keptDirEnsured: false
    Process {
        id: keptDirMaker
        command: ["mkdir", "-p", root.keptDir]
        onExited: {
            root.keptDirEnsured = true;
            root._writeKept();
        }
    }
    Timer { id: keepLater; interval: 2000; onTriggered: root.keep() }
    Component { id: keepWriter; FileView { blockWrites: true; printErrors: false } }
    function keep() {
        if (!root.keptDirEnsured) {
            if (!keptDirMaker.running) keptDirMaker.running = true;
            return;
        }
        root._writeKept();
    }
    function _writeKept() {
        const now = {};
        for (const d of root.docs) {
            if (!d.doc || d.doc.session || d.doc.problem.length || !d.doc.dirty) continue;
            const t = d.doc.text();
            now[d.doc.abs] = t;
            if (root.keptText[d.doc.abs] === t) continue;
            const w = keepWriter.createObject(root, { path: root.keptPath(d.doc.abs) });
            w.setText(JSON.stringify({ abs: d.doc.abs, text: t, at: Date.now() }) + "\n");
            w.destroy();
        }
        const gone = Object.keys(root.keptText).filter(a => now[a] === undefined);
        if (gone.length) Quickshell.execDetached(["rm", "-f"].concat(gone.map(a => root.keptPath(a))));
        root.keptText = now;
    }
    function dropKept(abs) {
        const k = Object.assign({}, root.keptText); delete k[abs]; root.keptText = k;
        Quickshell.execDetached(["rm", "-f", root.keptPath(abs)]);
    }
    function offerKept(dir) {
        project.exec(["sh", "-c", 'cat "$1"/*.json 2>/dev/null', "sh", root.keptDir], (code, out) => {
            if (project.root !== dir) return;
            const recs = out.split("\n").filter(l => l.length).map(l => { try { return JSON.parse(l); } catch (e) { return null; } })
                .filter(r => r && r.abs && r.abs.startsWith(dir + "/") && typeof r.text === "string");
            if (!recs.length) return;
            const one = recs.length === 1 ? recs[0].abs.split("/").pop() : "";
            root.ask = { text: one.length ? `${one} has changes from before Graphis last closed.`
                    : `${recs.length} files have changes from before Graphis last closed.`, esc: -1, buttons: [
                { label: "Restore", accent: true, run: () => {
                    // known to the keeper, so a save or a close removes these records as it does its own
                    const k = Object.assign({}, root.keptText);
                    for (const r of recs) k[r.abs] = r.text;
                    root.keptText = k;
                    for (const r of recs) {
                        const rel = r.abs.substring(dir.length + 1);
                        const t = Object.assign({}, root.typed); t[rel] = true; root.typed = t;   // as written, never typed out
                        root.openFile(rel, false);
                        if (root.cur) root.cur.takeKept(r.text);
                    }
                } },
                { label: "Discard", risk: true, run: () => Quickshell.execDetached(["rm", "-f"].concat(recs.map(r => root.keptPath(r.abs)))) }] };
        });
    }

    // ── files in the project: new, rename, to the Trash ─────────────────────
    // A short line in the status bar says what happened, with the way back where there is one; it never takes
    // the keyboard, so several files can go in a row.
    property var note: null            // { text, label, run }
    property var lastNote: null        // what the line says while it fades out
    onNoteChanged: if (root.note) root.lastNote = root.note
    Timer { id: noteTimer; interval: 10000; onTriggered: root.note = null }
    function tell(text, label, run) { root.note = { text: text, label: label || "", run: run || null }; noteTimer.restart(); }
    function folderOf(row) {
        if (!row) return "";
        if (row.dir) return row.path;
        return row.path.includes("/") ? row.path.substring(0, row.path.lastIndexOf("/")) : "";
    }
    // where Ctrl+N makes a file: the folder of the tree's row, else of the open file
    function here() {
        const r = tree.model[tree.currentIndex];
        if (tree.activeFocus && r && !r.draft) return root.folderOf(r);
        if (root.cur) return root.folderOf({ dir: false, path: root.docs[root.current].rel });
        return "";
    }
    function startNew(parent, kind) {
        if (!project.root.length) return;
        root.treeShown = true;
        project.startDraft(parent, kind);
    }
    function inside(rel) { const parts = rel.split("/"); return rel.length > 0 && !rel.startsWith("/") && !parts.includes("..") && !parts.includes("."); }
    function create(name) {
        const d = project.draft;
        project.endDraft();
        if (!d) return;
        const rel = (d.parent.length ? d.parent + "/" : "") + name.replace(/\/+$/, "");
        const base = rel.split("/").pop();
        if (!root.inside(rel)) { root.tell("A name stays inside the project."); return; }
        const abs = project.root + "/" + rel;
        const argv = d.kind === "folder"
            ? ["sh", "-c", '[ -e "$1" ] && exit 3; mkdir -p -- "$1"', "sh", abs]
            : ["sh", "-c", '[ -e "$1" ] && exit 3; mkdir -p -- "$(dirname -- "$1")" && : > "$1"', "sh", abs];
        project.exec(argv, code => {
            if (code === 3) { root.tell(`There is already something named ${base} there.`); return; }
            if (code !== 0) { root.tell(Voice.cant(`make ${base}`)); return; }
            if (d.kind === "folder") {
                project.made = project.made.concat([rel]);
                const o = Object.assign({}, project.open); o[rel] = true; project.open = o;
                project.rebuild();
            } else root.openFile(rel, false);
            project.quicken();
        });
    }
    function rename(path, name) {
        const parent = path.includes("/") ? path.substring(0, path.lastIndexOf("/")) : "";
        const to = (parent.length ? parent + "/" : "") + name.replace(/\/+$/, "");
        if (!root.inside(to)) { root.tell("A name stays inside the project."); return; }
        project.exec(["sh", "-c", '[ -e "$2" ] && exit 3; mkdir -p -- "$(dirname -- "$2")" && mv -- "$1" "$2"', "sh",
                      project.root + "/" + path, project.root + "/" + to], code => {
            if (code === 3) { root.tell(`There is already something named ${to.split("/").pop()} there.`); return; }
            if (code !== 0) { root.tell(Voice.cant(`rename ${path.split("/").pop()}`)); return; }
            // open files go with it, unsaved edits and all
            for (const d of root.docs) if (d.rel === path || d.rel.startsWith(path + "/")) {
                d.rel = to + d.rel.substring(path.length);
                if (d.doc) { root.dropKept(d.doc.abs); d.doc.rel = d.rel; d.doc.abs = project.root + "/" + d.rel; }
            }
            project.made = project.made.map(m => m === path || m.startsWith(path + "/") ? to + m.substring(path.length) : m);
            root.docs = root.docs.slice();
            if (root.cur) project.reveal(root.docs[root.current].rel);
            project.quicken();
        });
    }
    function trash(row) {
        const abs = project.root + "/" + row.path, name = row.path.split("/").pop();
        const under = d => d.rel === row.path || d.rel.startsWith(row.path + "/");
        // edits in a tab under it are saved or let go on purpose: closing it below drops the kept copy too
        root.guardUnsaved(() => project.exec(["gio", "trash", "--", abs], code => {
            if (code !== 0) { root.tell(Voice.cant(`move ${name} to the Trash`)); return; }
            for (let i = root.docs.length - 1; i >= 0; i--) if (under(root.docs[i])) root.closeDoc(i, true);
            project.made = project.made.filter(m => m !== row.path && !m.startsWith(row.path + "/"));
            project.quicken();
            root.tell(`${name} is in the Trash.`, "Put back", () => root.putBack(abs, name));
        }), under);
    }
    // the newest thing in the Trash that came from `abs` goes back where it was
    function putBack(abs, name) {
        project.exec(["gio", "trash", "--list"], (code, out) => {
            const uri = out.split("\n").map(l => l.split("\t")).filter(f => f.length === 2 && f[1] === abs).map(f => f[0]).pop();
            if (!uri) { root.tell(Voice.cant(`find ${name} in the Trash`)); return; }
            project.exec(["gio", "trash", "--restore", uri], c => {
                root.tell(c === 0 ? `${name} is back.` : Voice.cant(`put ${name} back — something else is in its place`));
                project.quicken();
            });
        });
    }
    function menuFor(row, x, y) {
        if (row && row.draft) return;
        const items = [
            { label: "New File", key: "Ctrl+N", run: () => root.startNew(root.folderOf(row), "file") },
            { label: "New Folder", key: "Ctrl+Shift+N", run: () => root.startNew(root.folderOf(row), "folder") }];
        if (row && row.status !== "D") items.push(
            { label: "Rename", key: "F2", line: true, run: () => tree.renaming = row.path },
            { label: "Move to Trash", key: "Delete", run: () => root.trash(row) });
        const abs = project.root + (row ? "/" + row.path : "");
        items.push(
            { label: "Copy Path", line: true, run: () => Quickshell.clipboardText = abs },
            { label: "Show in Files", run: () => Quickshell.execDetached(["qs", "-p", Directories.shellFile, "ipc", "call", "files", "reveal", abs]) });
        const at = tree.mapToItem(menu, x, y);
        menu.open(at.x, at.y, items);
    }
    // Closing ends the app, asking about unsaved files first (the window stays for the question): it used to hide and
    // keep its language servers and file watchers running with nothing on screen (Discord, Axy). The session is saved
    // by quit(), so the next start opens the same files.
    onClosing: close => { if (root.unsavedDocs().length > 0) close.accepted = false; root.quit(); }

    Component {
        id: docComp
        CodeDoc {
            id: docItem
            anchors.fill: parent
            visible: root.cur === docItem
            onTypedOut: { const t = Object.assign({}, root.typed); t[docItem.rel] = true; root.typed = t; }
            onEdited: if (!keepLater.running) keepLater.start()
            fontSize: root.fontSize
            onMenuAt: (x, y) => root.textMenu(docItem, x, y)
            lsp: lspClient
            onOpenAt: (path, line, ch) => root.openAt(path, line, ch)
            onConflict: root.askLater({ doc: docItem, text: `${root.nameOf(docItem.rel)} changed on disk.`, buttons: [
                { label: "Reload", accent: true, run: () => docItem.reloadFromDisk() },
                { label: "Keep mine", run: () => docItem.keepMine() }] })
            onWriteFailed: reason => root.askLater({ doc: docItem, text: Voice.cant(`save ${root.nameOf(docItem.rel)} — ${reason}`), buttons: [
                { label: "Dismiss", accent: true, run: () => {} }] })
            onMissingOnSave: root.askLater({ doc: docItem, text: `${root.nameOf(docItem.rel)} is no longer on disk.`, buttons: [
                { label: "Save anyway", accent: true, run: () => docItem.save(true) },
                { label: "Cancel", run: () => {} }] })
        }
    }

    IpcHandler {
        target: "code"
        // no caller out here can answer a Save prompt, so unsaved work refuses the switch
        function open(dir: string): string {
            if (root.unsavedDocs().length > 0) return JSON.stringify({ opened: false, reason: "unsaved", root: project.root });
            root.setProject(dir);
            return JSON.stringify({ opened: true, root: project.root });
        }
        function root(): string { return project.root; }
        function file(rel: string): void { if (project.root.length) root.openFile(rel, false); }
        // a file at a line (the Claude app's edits and review): 0 = where it opens
        function fileAt(rel: string, line: int): void {
            if (!project.root.length) return;
            root.openFile(rel, false);
            if (line > 0 && root.cur) root.cur.goToLine(line);
        }
        function present(): void { root.visible = true; root.raise(); root.requestActivate(); }
        // the dock's Quit: the process ends, asking about unsaved files first, in the window, which is shown for it
        function quit(): void { if (root.unsavedDocs().length > 0) root.visible = true; root.quit(); }
        function setTyping(on: bool): void { root.setTyping(on); }
        function setTree(on: bool): void { root.treeShown = on; }
        // the open file as JSON, for scripts and checks
        function state(): string { return JSON.stringify(root.cur ? root.cur.snapshot() : { rel: "" }); }
        // every open file, for Praxis's "Open here"
        function docs(): string {
            return JSON.stringify({ root: project.root, current: root.cur ? root.docs[root.current].rel : "",
                docs: root.docs.map(d => ({ rel: d.rel, dirty: !!d.doc && d.doc.dirty === true })) });
        }
        // scripted checks drive the same paths the keys do, without touching focus
        function steps(n: int): string { for (let i = 0; i < n && root.cur; i++) root.cur.step(); return state(); }
        function leave(): string { if (root.cur) root.cur.release(); return state(); }
        function search(q: string): void { finder.searchFor(q); }
        function pick(i: int): string { finder.choose(i); return state(); }
        function finderState(): string { return JSON.stringify({ shown: finder.visible, mode: finder.mode, results: finder.results.length, rg: finder.rgInfo,
            first: finder.results.length ? finder.results[0] : null }); }
        function save(): string { if (root.cur) root.cur.save(); return state(); }
        // the file actions, as the tree's keys and menu run them
        function make(parent: string, kind: string, name: string): void { project.startDraft(parent === "/" ? "" : parent, kind); root.create(name); }
        function move(path: string, name: string): void { root.rename(path, name); }
        function toTrash(path: string): void { root.trash({ path: path }); }
        function noted(): string { return JSON.stringify(root.note ? { text: root.note.text, label: root.note.label } : null); }
        function takeNote(): void { const n = root.note; root.note = null; if (n && n.run) n.run(); }
        function rows(): string { return JSON.stringify(project.rows.map(r => (r.ignored ? "~" : "") + r.path + (r.dir ? "/" : ""))); }
        function toggle(dir: string): void { project.toggle(dir); }
        function pickerType(t: string): void { root.pickProject(); picker.typeFilter(t); }
        function pickerBack(): void { picker.back(); }
        function picking(): bool { return root.picking; }
        function rowHeights(): string { let out = []; for (let i = 0; i < Math.min(tree.count, 4); i++) { const it = tree.itemAtIndex(i); out.push(it ? Math.round(it.height) : -1); } return JSON.stringify(out); }
        function pickerChoose(i: int): void { picker.chosen(picker.all[i]); }
        function pickerHits(): string { return JSON.stringify(picker.all.slice(0, 6)); }
        function docs2(): string { return JSON.stringify(root.docs.map(d => d.rel + "|" + (d.doc ? d.doc.abs : "-"))); }
        function sel(a: int, b: int): void { if (root.cur) root.cur.selectRange(a, b); }
        function cmd(name: string): string {
            const d = root.cur;
            if (!d) return "";
            if (name === "comment") d.toggleComment(); else if (name === "dup") d.duplicateLines();
            else if (name === "up") d.moveLines(true); else if (name === "down") d.moveLines(false); else if (name === "home") d.home(false);
            return JSON.stringify({ text: d.text(), cursor: d.cursorPos() });
        }
        function shot(path: string): void { ground.grabToImage(r => r.saveToFile(path)); }
        function treeMenu(i: int): void { const r = project.rows[i]; const it = tree.itemAtIndex(i); if (r && it) root.menuFor(r, 120, it.y - tree.contentY + 20); }
        function textMenuAt(x: int, y: int): void { if (root.cur) root.textMenu(root.cur, x, y); }
        function draft(parent: string): void { menu.close(); root.startNew(parent === "/" ? "" : parent, "file"); }
        function problems(): string { return root.cur ? JSON.stringify({ line: root.cur.diagLine, n: root.cur.diags.length, servers: Object.keys(lspClient.installed) }) : ""; }
        function completeAt(offset: int): void { if (root.cur) { root.cur.selectRange(offset, offset); root.cur.maybeComplete(true); } }
        function completions(): string { return root.cur ? JSON.stringify(root.cur.compShown.slice(0, 8).map(c => c.label)) : "[]"; }
        function acceptFirst(): string { if (root.cur) root.cur.acceptCompletion(); return root.cur ? root.cur.text().substring(0, 200) : ""; }
        function definitionAt(offset: int): void { if (root.cur) root.cur.goDefinition(offset); }
        function bench(n: int): int { return root.cur ? root.cur.bench(n) : -1; }
        function key(t: string): string { if (root.cur) root.cur.typeKey(t); return JSON.stringify({ text: root.cur.text(), cursor: root.cur.cursorPos() }); }
        function asked(): string { return root.ask ? root.ask.text + " | " + root.ask.buttons.map(b => b.label).join(", ") : ""; }
        function answerAsk(i: int): void { root.answer(i); }
        function quitNow(): void { root.saveSession(); Qt.quit(); }                 // a quit with no questions, as a crash would leave it
        function typeAt(t: string): void { if (root.cur) root.cur.takeKept(root.cur.text() + t); }
        function replaceAll(needle: string, with_: string): int { return root.cur ? root.cur.replaceAll(needle, with_, true) : 0; }
        function undo(): string { if (root.cur) root.cur.undo(); return state(); }
        function closeTab(): string {
            if (root.current < 0) return JSON.stringify({ closed: false, reason: "no file open" });
            const d = root.docs[root.current];
            if (d.doc && d.doc.dirty && !d.doc.session) return JSON.stringify({ closed: false, reason: "unsaved" });
            root.closeDoc(root.current, true);
            return JSON.stringify({ closed: true });
        }
    }

    // ── keys every editor has ───────────────────────────────────────────────
    Shortcut { sequence: "Ctrl+S"; enabled: root.ask === null && !root.covered; onActivated: if (root.cur) root.cur.save() }
    // what draws over the editor: keys that act on the open file wait until it is gone
    readonly property bool covered: root.picking || finder.visible || menu.visible
    Shortcut { sequence: "Ctrl+W"; enabled: root.ask === null && !root.covered; onActivated: if (root.current >= 0) root.closeDoc(root.current) }
    Shortcut { sequence: "Ctrl+B"; enabled: root.ask === null; onActivated: { root.treeShown = !root.treeShown; root.refocus(); } }
    // Ctrl+Shift+T is "a terminal here" in Files and "reopen the closed tab" in most editors,
    // so the typing switch sits on a chord of its own.
    Shortcut { sequence: "Ctrl+Alt+T"; enabled: root.typingAllowed && root.ask === null; onActivated: root.setTyping(!root.typing) }
    Shortcut { sequence: "Ctrl+PgDown"; enabled: root.ask === null; onActivated: if (root.docs.length) root.show((root.current + 1) % root.docs.length) }
    Shortcut { sequence: "Ctrl+PgUp"; enabled: root.ask === null; onActivated: if (root.docs.length) root.show((root.current - 1 + root.docs.length) % root.docs.length) }
    Shortcut { sequence: "Ctrl+O"; enabled: root.ask === null; onActivated: root.pickProject() }
    Shortcut { sequence: "Ctrl+Q"; enabled: root.ask === null; onActivated: root.quit() }
    Shortcut { sequence: "Ctrl+N"; enabled: project.root.length > 0 && root.ask === null && !root.picking; onActivated: root.startNew(root.here(), "file") }
    Shortcut { sequence: "Ctrl+Shift+N"; enabled: project.root.length > 0 && root.ask === null && !root.picking; onActivated: root.startNew(root.here(), "folder") }
    Shortcut { sequence: "Ctrl+P"; enabled: project.root.length > 0 && root.ask === null && !root.picking; onActivated: finder.open("files") }
    Shortcut { sequence: "Ctrl+Shift+F"; enabled: project.root.length > 0 && root.ask === null && !root.picking; onActivated: finder.open("search") }
    Shortcut { sequence: "Ctrl+F"; enabled: root.cur !== null && root.ask === null && !root.covered; onActivated: find.open("find", root.cur.selection) }
    Shortcut { sequence: "Ctrl+H"; enabled: root.cur !== null && root.ask === null && !root.covered; onActivated: find.open("replace", root.cur.selection) }
    Shortcut { sequence: "Ctrl+G"; enabled: root.cur !== null && root.ask === null && !root.covered; onActivated: find.open("line", "") }
    Shortcut { sequence: "F3"; enabled: root.cur !== null && root.ask === null && !root.covered; onActivated: find.visible ? find.step(false) : find.open("find", root.cur.selection) }
    Shortcut { sequence: "Shift+F3"; enabled: root.cur !== null && root.ask === null; onActivated: if (find.visible) find.step(true) }
    // straight to a tab, however far the strip has scrolled
    function showTab(n) { if (n >= 0 && n < root.docs.length) root.show(n); }
    Shortcut { sequence: "Alt+1"; enabled: root.ask === null; onActivated: root.showTab(0) }
    Shortcut { sequence: "Alt+2"; enabled: root.ask === null; onActivated: root.showTab(1) }
    Shortcut { sequence: "Alt+3"; enabled: root.ask === null; onActivated: root.showTab(2) }
    Shortcut { sequence: "Alt+4"; enabled: root.ask === null; onActivated: root.showTab(3) }
    Shortcut { sequence: "Alt+5"; enabled: root.ask === null; onActivated: root.showTab(4) }
    Shortcut { sequence: "Alt+6"; enabled: root.ask === null; onActivated: root.showTab(5) }
    Shortcut { sequence: "Alt+7"; enabled: root.ask === null; onActivated: root.showTab(6) }
    Shortcut { sequence: "Alt+8"; enabled: root.ask === null; onActivated: root.showTab(7) }
    Shortcut { sequence: "Alt+9"; enabled: root.ask === null; onActivated: root.showTab(8) }

    // ── the window (2-Plane Stratum Studio Editor) ──────────────────────────
    S.MaterialWindow {
        id: ground
        anchors.fill: parent
        railWidth: project.root.length > 0 && !root.picking && root.treeShown ? root.railWidth : 0
        inspectorWidth: 0

        // ── Plane -1: Code Explorer Rail ────────────────────────────────────
        Item {
            id: railBox
            x: 0
            y: 0
            width: ground.railWidth
            height: parent.height
            visible: project.root.length > 0 && !root.picking && root.treeShown
            clip: true

            // Project Switcher + Fold Toggle (optically aligned on exact tabBarRow baseline)
            Item {
                id: projectHead
                anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: ground.sheetTop }
                height: 42

                Rectangle {
                    anchors {
                        left: parent.left; leftMargin: 10
                        right: foldBtn.left; rightMargin: 6
                        verticalCenter: parent.verticalCenter
                    }
                    height: 32
                    radius: S.DS.rControl
                    color: headArea.pressed ? S.DS.washActive : (headArea.containsMouse ? S.DS.washSubtle : "transparent")
                    Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                }

                Row {
                    anchors {
                        left: parent.left; leftMargin: 18
                        right: foldBtn.left; rightMargin: 10
                        verticalCenter: parent.verticalCenter
                    }
                    spacing: 4
                    S.TText {
                        id: projectName
                        width: Math.min(implicitWidth, Math.max(40, parent.width - switchGlyph.width - 4))
                        anchors.verticalCenter: parent.verticalCenter
                        text: project.name
                        elide: Text.ElideRight
                        role: "section"
                        size: 15
                        wght: 550
                        ink: "main"
                    }
                    S.TGlyph {
                        id: switchGlyph
                        anchors.verticalCenter: parent.verticalCenter
                        text: "unfold_more"
                        size: 14
                        ink: headArea.containsMouse ? "sec" : "faint"
                    }
                }

                MouseArea {
                    id: headArea
                    anchors { left: parent.left; right: foldBtn.left; rightMargin: 6; top: parent.top; bottom: parent.bottom }
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.pickProject()
                }
                S.TTooltip { text: "Switch project (Ctrl+O)"; hovered: headArea.containsMouse; below: true }

                S.TButton {
                    id: foldBtn
                    anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    icon: "left_panel_close"
                    variant: "word"
                    compact: true
                    tooltip: "Fold files (Ctrl+B)"
                    onClicked: { root.treeShown = false; root.refocus(); }
                }
            }

            // Frameless [Files (N) | Changed (M)] Toggle (optically aligned with project header & file rows)
            Item {
                id: modeRow
                anchors { left: parent.left; right: parent.right; top: projectHead.bottom; topMargin: 2 }
                height: 32

                S.TSegmented {
                    id: modeSeg
                    x: 10
                    anchors.verticalCenter: parent.verticalCenter
                    frameless: true
                    scalable: false
                    model: project.repo
                        ? [`Files (${project.files.length})`, `Changed (${project.changedCount})`]
                        : [`Files (${project.files.length})`]
                    currentIndex: (project.repo && project.changesOnly) ? 1 : 0
                    onActivated: idx => { if (project.repo) project.changesOnly = (idx === 1); }
                }
            }

            // Plain-folder / Empty-changes quiet note
            Item {
                id: treeNotice
                readonly property bool showPlain: project.loaded && !project.repo
                readonly property bool showClean: project.repo && project.changesOnly && project.changedCount === 0
                anchors { left: parent.left; right: parent.right; top: modeRow.bottom; leftMargin: 20; rightMargin: 16; topMargin: 4 }
                height: showPlain || showClean ? 26 : 0
                visible: height > 0
                S.TText {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    elide: Text.ElideRight
                    text: treeNotice.showClean ? "Working tree clean"
                        : project.plainFailed ? "Install fd to list this folder"
                        : project.plainCut ? `First ${project.files.length} files shown`
                        : "Folder · no git tracking"
                    role: "meta"; size: 12; ink: "meta"
                }
            }

            CodeTree {
                id: tree
                anchors { left: parent.left; right: parent.right; top: treeNotice.bottom; topMargin: 6; bottom: parent.bottom; bottomMargin: 8 }
                project: project
                onOpenFile: rel => root.openFile(rel, false)
                onWatchFile: rel => { if (root.typingAllowed) root.openFile(rel, true); }
                onOpenElsewhere: rel => Quickshell.execDetached(["xdg-open", project.root + "/" + rel])
                onMenuFor: (row, x, y) => root.menuFor(row, x, y)
                onNamed: name => root.create(name)
                onRenamed: (path, name) => root.rename(path, name)
                onTrash: row => root.trash(row)
            }
        }

        // ── Plane 0: Raised Editor Sheet (exact shader bounds: sheetT=20 in Headband, 32 in Buttons) ──
        Item {
            id: editorSheet
            x: ground.railWidth > 0 ? ground.railWidth : ground.sheetInset
            y: ground.sheetTop
            width: Math.max(0, parent.width - x - ground.sheetInset)
            height: Math.max(0, parent.height - y - ground.sheetInset)
            clip: true

            ColumnLayout {
                anchors.fill: parent
                spacing: 0
                visible: project.root.length > 0 && !root.picking

                // ── Stratum Integrated Tab Strip (lives cleanly inside Plane 0 below crown in both Headband & Buttons) ──
                RowLayout {
                    id: tabBarRow
                    readonly property int barH: 42
                    Layout.fillWidth: true
                    Layout.fillHeight: false
                    Layout.preferredHeight: barH
                    Layout.minimumHeight: barH
                    Layout.maximumHeight: barH
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    spacing: 6

                    S.TButton {
                        visible: !root.treeShown
                        icon: "left_panel_open"
                        variant: "word"
                        compact: true
                        tooltip: "Show files (Ctrl+B)"
                        onClicked: root.treeShown = true
                    }

                    CodeTabs {
                        Layout.fillWidth: true
                        Layout.preferredHeight: tabBarRow.barH
                        Layout.minimumHeight: tabBarRow.barH
                        Layout.maximumHeight: tabBarRow.barH
                        docs: root.docs
                        current: root.current
                        glyphFor: tree.glyphFor
                        onPicked: i => root.show(i)
                        onCloseRequested: i => root.closeDoc(i)
                    }

                    S.TButton {
                        icon: "search"
                        variant: find.visible || finder.visible ? "subtle" : "word"
                        compact: true
                        tooltip: "Find or search project (Ctrl+P / Ctrl+Shift+F)"
                        onClicked: finder.open("files")
                    }
                    S.TButton {
                        icon: "add"
                        variant: "word"
                        compact: true
                        tooltip: "New file (Ctrl+N)"
                        onClicked: root.startNew(root.here(), "file")
                    }
                    S.TButton {
                        icon: "chat_bubble"
                        text: "Ask"
                        variant: "word"
                        compact: true
                        tooltip: "Open this project in Praxis"
                        onClicked: Quickshell.execDetached([`${Directories.tacitBin}/claude-hand`, "new", project.root, ""])
                    }
                }

                // ── Whisper Breadcrumb & Diagnostics Strip (30px, borderless separation) ──
                Item {
                    id: crumbBar
                    Layout.fillWidth: true
                    Layout.preferredHeight: root.cur ? 30 : 0
                    visible: root.cur !== null
                    readonly property string relPath: root.cur ? root.docs[root.current].rel : ""
                    readonly property var parts: relPath.length ? relPath.split("/") : []
                    readonly property string gitSt: relPath.length ? (project.changes[relPath] || "") : ""
                    readonly property bool hasDiag: !!root.cur && root.cur.diagLine.length > 0

                    RowLayout {
                        anchors { fill: parent; leftMargin: 22; rightMargin: 20 }
                        spacing: 6

                        Row {
                            spacing: 4
                            clip: true
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            Layout.alignment: Qt.AlignVCenter

                            Repeater {
                                model: crumbBar.parts
                                delegate: Row {
                                    required property string modelData
                                    required property int index
                                    readonly property bool isLast: index === crumbBar.parts.length - 1
                                    spacing: 4
                                    S.TText {
                                        visible: index > 0
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "›"
                                        role: "meta"; size: 13; ink: "faint"
                                    }
                                    S.TText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: modelData
                                        role: "meta"; size: 13
                                        wght: isLast ? 500 : 420
                                        ink: isLast ? "sec" : (segMa.containsMouse ? "sec" : "meta")
                                        MouseArea {
                                            id: segMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                if (isLast) {
                                                    Quickshell.execDetached(["qs", "-p", Directories.shellFile, "ipc", "call", "files", "reveal", project.root + "/" + crumbBar.relPath]);
                                                } else {
                                                    root.treeShown = true;
                                                    project.reveal(crumbBar.relPath);
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Diagnostics status dot (• 0 errors sage dot, or live error/warning click-to-jump!)
                        Item {
                            Layout.preferredWidth: diagRow.implicitWidth
                            Layout.preferredHeight: 22
                            Layout.alignment: Qt.AlignVCenter

                            Row {
                                id: diagRow
                                anchors.centerIn: parent
                                spacing: 6
                                Rectangle {
                                    width: 6; height: 6; radius: 3
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: !crumbBar.hasDiag ? S.DS.success
                                        : (root.cur && root.cur.diagIsError ? S.DS.risk : S.DS.accent)
                                }
                                S.TText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: crumbBar.hasDiag ? root.cur.diagLine : "0 errors"
                                    role: "meta"; size: 13; ink: "meta"
                                }
                            }
                            MouseArea {
                                anchors.fill: parent
                                enabled: crumbBar.hasDiag
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: if (root.cur) root.cur.nextProblem(false)
                            }
                        }
                    }
                }

                // ── Editor Stack + Studio Welcome Empty State + Floating FindBar ──
                Item {
                    id: stack
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    // Calm Studio Welcome when no tab is open
                    Column {
                        anchors.centerIn: parent
                        visible: root.docs.length === 0
                        spacing: 14
                        width: Math.min(400, parent.width - 48)

                        S.TText {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: project.name.length ? project.name : "Graphis"
                            role: "title"; size: 22; wght: 600; ink: "main"
                        }
                        S.TText {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: project.loaded && project.files.length === 0
                                ? "This folder is empty. Start a new file to begin."
                                : `${Voice.count(project.files.length, "file")}${project.branch.length ? " · " + project.branch : ""}`
                            role: "meta"; size: 13; ink: "meta"
                        }
                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            spacing: 8
                            S.TButton {
                                text: "Find file"
                                icon: "search"
                                variant: "subtle"
                                compact: true
                                onClicked: finder.open("files")
                            }
                            S.TButton {
                                text: "Search text"
                                icon: "manage_search"
                                variant: "subtle"
                                compact: true
                                onClicked: finder.open("search")
                            }
                            S.TButton {
                                text: "New file"
                                icon: "note_add"
                                variant: "subtle"
                                compact: true
                                onClicked: root.startNew(root.here(), "file")
                            }
                        }
                    }

                    // Floating top-right Find / Replace card (never shifts status bar!)
                    FindBar {
                        id: find
                        z: 20
                        anchors { top: parent.top; topMargin: 10; right: parent.right; rightMargin: 16 }
                        doc: root.cur
                        onClosed: root.refocus()
                    }
                }

                // ── Clean Status Footer (32px, borderless) ──
                Item {
                    id: statusLine
                    Layout.fillWidth: true
                    Layout.preferredHeight: 32
                    readonly property bool narrow: statusLine.width < 640

                    RowLayout {
                        anchors { fill: parent; leftMargin: 22; rightMargin: 20 }
                        spacing: 12

                        // Left: Branch · N modified
                        S.TText {
                            visible: project.repo && project.branch.length > 0
                            text: project.changedCount > 0 ? `${project.branch} · ${project.changedCount} modified` : project.branch
                            role: "meta"; size: 13; ink: "meta"
                        }

                        S.TText {
                            id: stateText
                            readonly property bool problems: root.curState.length === 0 && !!root.cur && root.cur.diagLine.length > 0
                            visible: root.note === null && root.curState.length > 0
                            text: root.curState
                            elide: Text.ElideRight
                            role: "meta"; size: 13; ink: "accent"
                            Layout.fillWidth: true
                        }

                        RowLayout {
                            visible: root.note !== null
                            spacing: 10
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            S.TText {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                Layout.maximumWidth: implicitWidth
                                Layout.alignment: Qt.AlignVCenter
                                text: root.lastNote ? root.lastNote.text : ""
                                elide: Text.ElideRight
                                role: "meta"; size: 13; ink: "sec"
                            }
                            S.TText {
                                Layout.alignment: Qt.AlignVCenter
                                visible: !!root.lastNote && root.lastNote.label.length > 0
                                text: root.lastNote ? root.lastNote.label : ""
                                role: "meta"; size: 13; wght: 600
                                ink: noteArea.containsMouse ? "main" : "accent"
                                MouseArea {
                                    id: noteArea
                                    anchors { fill: parent; margins: -4 }
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: { const n = root.note; root.note = null; if (n && n.run) n.run(); }
                                }
                            }
                            Item { Layout.fillWidth: true; Layout.minimumWidth: 0 }
                        }

                        Item { Layout.fillWidth: true; visible: !stateText.visible && root.note === null }

                        S.TText {
                            id: position
                            visible: !!root.cur && !root.cur.problem.length
                            text: root.cur
                                ? [
                                    `Ln ${root.cur.line}, Col ${root.cur.column}`,
                                    "UTF-8",
                                    root.cur.languageName || ""
                                  ].filter(x => x.length > 0).join("  ·  ")
                                : ""
                            role: "meta"; size: 13; tabular: true; ink: "meta"
                        }
                    }
                }
            }

            // Full-sheet Project Picker when no project is open (or overlay when switching)
            ProjectPicker {
                id: picker
                anchors.fill: parent
                readonly property bool shown: project.root.length === 0 || root.picking
                opacity: shown ? 1 : 0
                Behavior on opacity { Anim { type: Anim.FastEffects } }
                visible: opacity > 0
                enabled: shown
                recents: root.recents()
                canGoBack: root.picking
                onChosen: dir => root.chooseProject(dir)
                onBack: { root.picking = false; root.refocus(); }
            }
        }

        // Command Palette Overlay (Ctrl+P / Ctrl+Shift+F)
        Finder {
            id: finder
            anchors.fill: parent
            leftOffset: ground.railWidth
            z: 40
            project: project
            glyphFor: tree.glyphFor
            typing: root.typing
            typed: root.typed
            onChosen: (rel, line) => { root.openFile(rel, false); if (line > 0 && root.cur) root.cur.goToLine(line); }
            onClosed: root.refocus()
        }

        CodeMenu {
            id: menu
            z: 50
            onClosed: root.refocus()
        }

        // Question Banner (Save changes / Conflict / Restore) on Stratum Surface
        Item {
            id: askBar
            z: 45
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 44 }
            visible: root.ask !== null
            width: askRow.implicitWidth + 36
            height: 54
            function focusAnswer() { const b = answers.itemAt(root.askAt); if (b) b.forceActiveFocus(); else askBar.forceActiveFocus(); }
            onVisibleChanged: if (askBar.visible) { root.askAt = 0; askBar.focusAnswer(); askIn.restart(); }
            ParallelAnimation {
                id: askIn
                Anim { target: askBar; property: "opacity"; from: 0; to: 1; type: Anim.FastEffects }
                Anim { target: askBar; property: "anchors.bottomMargin"; from: 30; to: 44; type: Anim.FastSpatial }
            }
            Keys.onReturnPressed: root.answer(root.askAt)
            Keys.onEnterPressed: root.answer(root.askAt)
            Keys.onEscapePressed: root.answer(root.ask ? (root.ask.esc ?? root.ask.buttons.length - 1) : 0)
            Keys.onLeftPressed: { root.askAt = Math.max(0, root.askAt - 1); askBar.focusAnswer(); }
            Keys.onRightPressed: { if (root.ask) root.askAt = Math.min(root.ask.buttons.length - 1, root.askAt + 1); askBar.focusAnswer(); }

            S.MaterialSurface {
                anchors.fill: parent
                radius: S.DS.rGroup
                role: 3
                fillColor: S.DS.bgElevated
                edgeColor: "transparent"
                shadowStrength: 0.35
            }

            Row {
                id: askRow
                anchors.centerIn: parent
                spacing: 10
                S.TText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.ask ? root.ask.text : ""
                    role: "row"; size: 14; ink: "main"
                    rightPadding: 6
                }
                Repeater {
                    id: answers
                    model: root.ask ? root.ask.buttons : []
                    delegate: S.TButton {
                        required property var modelData
                        required property int index
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData.label
                        variant: modelData.accent ? "primary" : modelData.risk ? "risk" : "subtle"
                        compact: true
                        onClicked: root.answer(index)
                    }
                }
            }
        }
    }
}
