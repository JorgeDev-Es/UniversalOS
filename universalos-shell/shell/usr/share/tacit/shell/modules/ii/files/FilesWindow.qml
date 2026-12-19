import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Widgets
import qs
import qs.services
import qs.modules.common
import Tacit.Kit as K
import QtQuick.Effects
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.tacit
import qs.modules.stratum as S

/**
 * A Files window: rail | header, list or grid, the answer at the foot. One frost body, one hairline
 * under the header, no other chrome. The folder model lists and watches; selection, cursor,
 * history and the filter live here. Keys first: Enter opens, Backspace goes up, Alt+arrows
 * walk history, Ctrl+L edits the path, Ctrl+F filters this folder, Ctrl+Shift+F searches the
 * tree under it, Ctrl+H shows hidden files, Ctrl+1/2
 * list/grid, Ctrl+Shift+C copies the path, Ctrl+Shift+T opens a terminal here, Ctrl+W
 * closes; typing jumps to a name; Escape clears the filter, then the selection; Ctrl+. stops a
 * running copy or move (Escape does not: stopping removes what was half written).
 */
FloatingWindow {
    id: win

    property string folder: Files.home
    property string selectPath: ""
    property string reason: ""

    title: "Files"
    color: "transparent"
    // Opens the way it was left (services/Files.qml windowState): this size when floating;
    // tiled or maximised again through the compositor, a moment after it maps.
    implicitWidth: Files.windowState.w
    implicitHeight: Files.windowState.h
    minimumSize: Qt.size(640, 400)
    visible: true
    signal closing()
    onVisibleChanged: {
        if (!visible) {
            win.rememberShape();
            win.closing();
            Files.setWindowFolder(win.hyprAddress, "");
            // a pick window closed without Choose or Cancel: the pick is over, or the next
            // Files window would open as a picker
            if (win.forPick && Files.picking !== null)
                Files.pickDone([]);
            // A drag still out when the window goes: the source would die with it, and Qt reads
            // it when the target asks for the files. Cancelling does not stop a running drag,
            // so the window stays alive (already hidden) until the drop has been served.
            if (dragProxy.Drag.active)
                closeTimer.restart();
            else
                win.destroy();
        }
    }
    Timer {
        id: closeTimer
        interval: 150
        repeat: true
        property int tries: 0
        onTriggered: {
            if (!dragProxy.Drag.active || ++tries > 60) {   // 9s, then go anyway
                stop();
                win.destroy();
            }
        }
    }
    Component.onCompleted: {
        K.Kit.tokens = Tacit.kit;   // the kit's parts follow the wallpaper with the shell
        win.forPick = Files.picking !== null;
        Files.windows++;
        restoreTimer.restart();
        addressTimer.restart();
        existsProbe.running = true;
    }
    Component.onDestruction: {
        Files.windows--;
        Files.releaseAddress(win.hyprAddress);
    }

    // The compositor's view of this window: floating? maximised? This window is made by the
    // shell instance, so it carries the shell's own appId (Quickshell.appId) rather than one of
    // its own the way Praxis and Graphis do. Every Files window carries
    // the same class and title (the Hyprland rules match on them) and two of them open at the
    // same remembered size, so a size match could answer with the other window's client - and
    // then Super+E raised it and its floating state was written over ours. The address is
    // taken once instead, from the window that has just mapped, which is the focused one.
    property string hyprAddress: ""
    // what this window shows, for `files windows`
    onHyprAddressChanged: Files.setWindowFolder(win.hyprAddress, win.folder)
    onFolderChanged: {
        Files.setWindowFolder(win.hyprAddress, win.folder);
        folderIn.restart();
        freeProbe.running = false;
        freeProbe.running = true;   // the room left on this folder's disk
    }
    Anim { id: folderIn; target: filesArea; property: "opacity"; from: 0.3; to: 1; type: Anim.FastEffects }
    function client() {
        if (win.hyprAddress.length > 0)
            return HyprlandData.windowByAddress[win.hyprAddress] ?? null;
        const mine = ToplevelManager.toplevels.values.filter(t => (t.appId ?? "") === Quickshell.appId && t.title === win.title);
        for (const t of mine) {
            const c = HyprlandData.windowByAddress[`0x${t.HyprlandToplevel?.address ?? ""}`];
            if (c && Math.abs((c.size?.[0] ?? 0) - win.width) <= 2 && Math.abs((c.size?.[1] ?? 0) - win.height) <= 2)
                return c;
        }
        return mine.length === 1 ? HyprlandData.windowByAddress[`0x${mine[0].HyprlandToplevel?.address ?? ""}`] ?? null : null;
    }
    // this window inside a `hyprctl clients` list
    function meIn(list) {
        if (win.hyprAddress.length > 0)
            return list.find(x => x.address === win.hyprAddress) ?? null;
        return list.find(x => x.class === Quickshell.appId && x.title === win.title
            && Math.abs(x.size[0] - win.width) <= 2 && Math.abs(x.size[1] - win.height) <= 2) ?? null;
    }
    Timer {
        id: addressTimer
        interval: 150
        repeat: true
        property int tries: 0
        onTriggered: {
            if (win.hyprAddress.length > 0 || ++tries > 20) {
                stop();
                return;
            }
            const t = ToplevelManager.activeToplevel;
            const a = t?.HyprlandToplevel?.address ? `0x${t.HyprlandToplevel.address}` : "";
            if (a.length > 0 && (t.appId ?? "") === Quickshell.appId && t.title === win.title && !Files.addressTaken(a)) {
                win.hyprAddress = a;
                Files.takeAddress(a);
                stop();
            }
        }
    }
    function rememberShape() {
        // a pick window floats by its nature; its shape says nothing about how Files is kept
        if (win.forPick || Date.now() < win.settleUntil)
            return;
        const c = win.client();
        // hidden or closed by the window band: held on special:tacit-hidden/-closed, where the compositor gives it
        // Files' minimum (640 x 400); kept, every later Files window opened that small
        if ((c?.workspace?.name ?? "").startsWith("special:tacit-"))
            return;
        // the same from the band's own events (the window list above can lag behind a hide)
        if ((WindowBand.held[WindowBand.norm(win.hyprAddress)] ?? "").length > 0)
            return;
        if (win.dock?.tiled && c && c.floating)   // un-tiled by the keyboard (Super+Alt+Space)
            win.dock = null;
        if (win.dock?.tiled) {   // left as a tile: comes back as one (where there are tiles)
            Files.rememberWindow({ "floating": false, "maximised": false });
            return;
        }
        const floating = c ? !!c.floating : true;
        const maximised = c ? (c.fullscreen === 1 || c.fullscreen === true) : false;
        // the floating size is the one worth keeping; a tile's or a maximised size is the screen's
        if (floating && !maximised)
            Files.rememberWindow({ "w": win.width, "h": win.height, "floating": true, "maximised": false });
        else
            Files.rememberWindow({ "floating": floating, "maximised": maximised });
    }
    // ------------------------------------------------------------------ the drop
    // Super+drag is the compositor's; Files judges the drop the moment the button is let go
    // (the release bind calls `files drop`), or when Super is let go, if the window moved.
    //
    // At the left or right edge it joins the tiling layout on that side; nothing else on
    // the screen is touched - other windows are yours, and the compositor lays them out. A
    // tile dropped in the middle of the screen pulls out and floats at its own size, centred.
    // At the top edge it fills the screen.
    property var dragFrom: null
    property bool dragged: false
    property bool dropDone: false
    property var dock: null      // { side, tiled }: which half or side of the layout it holds
    property real settleUntil: 0   // no shape is remembered while windows are still gliding
    function moving(ms) { win.settleUntil = Date.now() + ms; }

    // Super pressed: one look at where the window is. Super released: one look at where it
    // is now; moved = a drag to judge. (No polling in between: a process every 150 ms on the
    // GUI thread was felt in the drag itself.)
    Connections {
        target: GlobalStates
        function onSuperDownChanged() {
            if (!win.visible)
                return;
            if (GlobalStates.superDown) {
                win.dragFrom = null;
                win.dragged = false;
                win.dropDone = false;
                dropProbe.judge = false;
                dropProbe.running = true;
            } else {
                dropTimer.restart();
                lateDropTimer.restart();
            }
        }
    }
    Connections {
        target: Files
        function onDragStartRequested() {
            if (win.visible) {
                dropProbe.judge = false;
                dropProbe.begin = true;
                dropProbe.running = true;
            }
        }
        function onDropRequested() {
            if (win.visible) {
                win.dragged = true;
                win.dropDone = false;
                dropProbe.judge = true;
                dropProbe.running = true;
            }
        }
        // the app that asked is gone (`files cancelpick`): a picker left open could only choose into the void
        function onPickingChanged() {
            if (win.forPick && Files.picking === null && win.visible)
                win.visible = false;
        }
        // the trash's root lists the other drives' trashes
        function onDriveTrashesChanged() {
            if (win.folder === win.trashDir)
                win.relist();
        }
    }
    Timer { id: dropTimer; interval: 60; onTriggered: { dropProbe.judge = true; dropProbe.running = true; } }
    Timer { id: lateDropTimer; interval: 800; onTriggered: { dropProbe.judge = true; dropProbe.running = true; } }
    Process {
        id: dropProbe
        property bool judge: false
        property bool begin: false
        command: ["bash", "-c", "hyprctl -j cursorpos; echo '@@'; hyprctl -j clients"]
        stdout: StdioCollector {
            onStreamFinished: {
                const b = dropProbe.begin;
                dropProbe.begin = false;
                if (b)
                    win.onDragBegin(text);
                else
                    win.onProbe(text, dropProbe.judge);
            }
        }
    }
    // Super + button down on a maximised Files window: the compositor will not drag it, so
    // it becomes a floating window first, its own size, under the cursor (the hand keeps
    // the same place across its width, as on every desktop that does this).
    // The monitor under a point, in Hyprland's global layout space (where the cursor and every
    // client's at/size live): its origin, its size in layout units and the bar's reserved top.
    function monitorAt(x, y) {
        for (const m of HyprlandData.monitors) {
            const w = m.width / (m.scale || 1), h = m.height / (m.scale || 1);
            if (x >= m.x && x < m.x + w && y >= m.y && y < m.y + h)
                return { "x": m.x, "y": m.y, "w": w, "h": h, "top": m.reserved?.[1] ?? 0 };
        }
        const s = Quickshell.screens[0];
        return { "x": 0, "y": 0, "w": s.width, "h": s.height, "top": HyprlandData.monitors[0]?.reserved?.[1] ?? 0 };
    }
    function onDragBegin(text) {
        let cursor = null, list = [];
        try {
            const parts = text.split("@@");
            cursor = JSON.parse(parts[0]);
            list = JSON.parse(parts[1]);
        } catch (e) { return; }
        const c = win.meIn(list);
        if (!c || c.fullscreen !== 1 || Attention.address !== c.address)
            return;
        const m = win.monitorAt(cursor.x, cursor.y);
        const w = Files.windowState.w, h = Files.windowState.h;
        win.moving(1500);
        Hyprland.dispatch('hl.dsp.window.fullscreen({ mode = "maximized", action = "unset" })');
        // NOTE: window.float "set" TOGGLES in this Lua API (verified 2026-09-10): only flip
        // a window that is not floating already. Unmaximising restores the mode it had.
        if (!c.floating)
            Hyprland.dispatch('hl.dsp.window.float({ action = "set" })');
        placeTimer.address = c.address;
        placeTimer.mon = m;
        placeTimer.at = [Math.round(cursor.x - w * ((cursor.x - m.x) / m.w)), Math.max(m.y + m.top, Math.round(cursor.y - 24))];
        placeTimer.restart();
    }

    function placeWindow(address, x, y, w, h) {
        Hyprland.dispatch(`hl.dsp.focus({ window = "address:${address}" })`);
        Hyprland.dispatch(`hl.dsp.window.resize({ x = ${w}, y = ${h}, "exact" })`);
        Hyprland.dispatch(`hl.dsp.window.move({ x = ${x}, y = ${y}, "exact" })`);
    }
    // Back to itself: Files at its own size in the middle.
    // (floatFirst: the window is tiled now; window.float "set" toggles, so it is called once.)
    function undock(floatFirst) {
        win.dock = null;
        win.moving(1500);
        const me = win.client();
        if (!me)
            return;
        Hyprland.dispatch(`hl.dsp.focus({ window = "address:${me.address}" })`);
        if (floatFirst)
            Hyprland.dispatch('hl.dsp.window.float({ action = "set" })');
        // the size and place a beat later: the float takes a frame, and a resize sent in
        // the same breath would land on the tile and be lost
        placeTimer.address = me.address;
        placeTimer.mon = win.monitorAt(me.at[0] + me.size[0] / 2, me.at[1] + me.size[1] / 2);
        placeTimer.restart();
    }
    Timer {
        id: placeTimer
        property string address: ""
        property var at: null    // a place to land; null = the centre
        property var mon: null   // the monitor the window is on (win.monitorAt)
        interval: 90
        onTriggered: {
            const m = mon ?? win.monitorAt(0, 0);
            const w = Files.windowState.w, h = Files.windowState.h;
            const p = at ?? [Math.round(m.x + (m.w - w) / 2), Math.round(m.y + m.top + (m.h - m.top - h) / 2)];
            at = null;
            mon = null;
            win.placeWindow(address, p[0], p[1], w, h);
        }
    }

    function onProbe(text, judge) {
        let cursor = null, list = [];
        try {
            const parts = text.split("@@");
            cursor = JSON.parse(parts[0]);
            list = JSON.parse(parts[1]);
        } catch (e) { return; }
        const c = win.meIn(list);
        if (!c)
            return;
        if (!judge) {
            win.dragFrom = c.at;
            return;
        }
        // the Super-release path: only a window that moved since Super went down is a drop
        if (!win.dragged && win.dragFrom !== null && (c.at[0] !== win.dragFrom[0] || c.at[1] !== win.dragFrom[1]))
            win.dragged = true;
        if (win.dropDone || !win.dragged || c.fullscreen || Attention.address !== c.address)
            return;
        // everything below is measured from the origin of the monitor the cursor is on
        const m = win.monitorAt(cursor.x, cursor.y);
        const W = m.w, top = m.top;
        const cursor_ = { "x": cursor.x - m.x, "y": cursor.y - m.y };
        const cat = [c.at[0] - m.x, c.at[1] - m.y];
        const edge = 14;
        const side = cat[0] <= edge ? "l" : cat[0] + c.size[0] >= W - edge ? "r" : "";

        // A tile: the compositor's drag already put it where it was dropped. Dropped in
        // the middle of the screen it pulls out and floats; anywhere else it stays a tile,
        // and Files only notes which side it landed on.
        if (!c.floating) {
            const third = W / 3;
            if (cursor_.x > third && cursor_.x < W - third && cursor_.y > top + edge) {
                win.dropDone = true;
                win.dragged = false;
                win.undock(true);
                return;
            }
            win.dock = { "side": side || (cat[0] + c.size[0] / 2 < W / 2 ? "l" : "r"), "tiled": true };
            return;
        }
        if (win.dock)   // floating again after a tile (Super+Alt+Space): a plain floating window now
            win.dock = null;
        if (side === "" && cat[1] <= top + edge) {
            win.dropDone = true;
            win.dragged = false;
            Hyprland.dispatch(`hl.dsp.focus({ window = "address:${c.address}" })`);
            Hyprland.dispatch('hl.dsp.window.fullscreen({ mode = "maximized", action = "set" })');
            return;
        }
        if (side === "")
            return;
        win.dropDone = true;
        win.dragged = false;
        win.moving(1500);
        // An edge: join the layout on that side. This is a tiling desktop; a tile beside the
        // others is what an edge means here. (Alone on a workspace it simply fills it.)
        win.dock = { "side": side, "tiled": true };
        Hyprland.dispatch(`hl.dsp.focus({ window = "address:${c.address}" })`);
        // One relayout only: dwindle splits on the side the cursor is on (force_split 0), and
        // the cursor is at that edge. Pushing the tile further with extra moves re-laid the
        // neighbours out several times in a few ms, and a terminal was left half-drawn.
        Hyprland.dispatch('hl.dsp.window.float({ action = "set" })');   // toggles: floating -> tiled
    }
    Timer {   // keep the shape current while open, so a crash or reload loses nothing
        interval: 2000
        running: win.visible
        repeat: true
        onTriggered: win.rememberShape()
    }
    Timer {
        id: restoreTimer
        interval: 350
        property int waits: 0
        onTriggered: {
            // a pick floats over the app that asked: it never goes back into the tiles
            if (win.forPick)
                return;
            // These act on a window, and without this one's address they acted on whichever had the keyboard: a
            // Files window opened without focus maximised or un-floated somebody else's. Wait for the address.
            if (win.hyprAddress.length === 0) {
                if (++waits < 12) restart();
                return;
            }
            const s = Files.windowState;
            if (s.floating && s.maximised)
                Hyprland.dispatch(`hl.dsp.window.fullscreen({ mode = "maximized", action = "set", window = "address:${win.hyprAddress}" })`);
            else if (!s.floating)
                restoreProbe.running = true;   // tiled last time: only if that would be visible now
        }
    }
    // A tile under a screen-sized floating window is invisible (floats sit above tiles). If
    // that is what the workspace looks like now, the window stays floating instead.
    Process {
        id: restoreProbe
        command: ["hyprctl", "-j", "clients"]
        stdout: StdioCollector {
            onStreamFinished: {
                let list = [];
                try { list = JSON.parse(text); } catch (e) { return; }
                const me = win.meIn(list);
                const m = win.monitorAt(me ? me.at[0] + me.size[0] / 2 : 0, me ? me.at[1] + me.size[1] / 2 : 0);
                const others = list.filter(x => x.mapped && x.address !== me?.address && x.workspace?.id === me?.workspace?.id);
                const tiles = others.filter(x => !x.floating);
                const bigFloat = others.some(x => x.floating && x.fullscreen === 0 && x.size[0] * x.size[1] >= m.w * m.h * 0.6);
                if (me && (tiles.length > 0 || !bigFloat))
                    Hyprland.dispatch(`hl.dsp.window.float({ action = "unset", window = "address:${me.address}" })`);
            }
        }
    }

    // ------------------------------------------------------------------ state
    property var history: [win.folder]
    property int historyIndex: 0
    property var selectedMap: ({})
    readonly property var selectedPaths: Object.keys(win.selectedMap)
    // The keyboard's row is held as a path, and the index derived from it. A download
    // landing or an agent writing a file shifts every index under the window, and a bare
    // index then sent Enter, F2 and the preview column to another file than the highlighted one.
    property string cursorPath: ""
    readonly property int cursor: win.cursorPath.length > 0 && win.cursorPath in win.rowByPath ? win.rowByPath[win.cursorPath] : -1
    // Shift's other end, held the same way: as a bare index, a file landing above it moved the range to another file
    property string anchorPath: ""
    readonly property int anchorIndex: win.anchorPath.length > 0 && win.anchorPath in win.rowByPath ? win.rowByPath[win.anchorPath] : -1
    property string query: ""
    property bool showHidden: false
    onShowHiddenChanged: win.relist()
    property string view: Files.viewFor(win.folder) || "list"   // "list" | "grid"; go() re-reads per folder
    property int sortField: FolderListModel.Name
    property bool sortReversed: false
    property string flashPath: ""
    // The filter is ours, not the model's: FolderListModel hands nameFilters to QDir
    // together with QDir::AllDirs, which is defined as never applying them to a directory
    // name, so every subfolder survived a filter and the box looked dead in a folder of
    // folders. The list keeps the hidden rows in the model and gives them no height; the
    // grid cannot leave a hole in its lattice, so there the model filters and drops
    // directories while a filter is on.
    readonly property string queryLower: win.query.toLowerCase()
    readonly property bool gridFiltering: win.view === "grid" && win.query.length > 0
    function nameShown(name) {
        return win.query.length === 0 || win.gridFiltering || (name + "").toLowerCase().includes(win.queryLower);
    }
    function rowShown(i) {
        return win.nameShown(folderModel.get(i, "fileName"));
    }
    // The next row the filter keeps, from i in direction dir; -1 past the end.
    function nextShown(i, dir) {
        let k = i;
        while (k >= 0 && k < folderModel.count && !win.rowShown(k))
            k += dir;
        return k >= 0 && k < folderModel.count ? k : -1;
    }
    // One walk of the listing, kept for the things that used to walk it themselves: the row
    // of a path (the cursor and the reveal resolve through it), the folder's names (the
    // rename field's "already here"), and how many rows the filter keeps.
    property var rowByPath: ({})
    property var dirPaths: ({})    // listed folders, for picking a folder
    property var names: ({})
    property int shownCount: 0
    // Unified 4-column labeled Stratum Grid across ALL folders (including Pictures — zero jarring label-less 2-col wall!)
    property bool pictureFolder: false
    readonly property bool pictures: false
    function relist(reread = true) {
        if (reread)
            folderModel.rebuild();
        const n = folderModel.count;
        let byPath = ({}), names = ({}), dirs = ({}), shown = 0, seen = 0;
        for (let i = 0; i < n; i++) {
            const name = folderModel.get(i, "fileName") + "";
            names[name] = true;
            byPath[folderModel.get(i, "filePath")] = i;
            if (folderModel.get(i, "fileIsDir"))
                dirs[folderModel.get(i, "filePath")] = true;
            else if (["image", "video"].includes(Things.kindOf(name)))
                seen++;
            if (win.nameShown(name))
                shown++;
        }
        win.rowByPath = byPath;
        win.dirPaths = dirs;
        win.names = names;
        win.shownCount = shown;
        if (!win.gridFiltering)
            win.pictureFolder = n > 0 && seen >= n * 0.6;
    }
    // The typed filter narrows the list by hiding non-matching rows in place; in grid/pictures view
    // folderModel.rebuild() filters in memory (keeping matching subfolders and avoiding disk reloads).
    onQueryChanged: {
        win.closeActions?.();
        win.relist(win.view === "grid");
        if (win.query.length > 0 && win.cursorPath.length > 0 && !win.nameShown(win.cursorPath.split("/").pop())) {
            win.clearSelection();
            win.cursorPath = "";
        }
    }
    onViewChanged: {
        win.editingFile = "";
        win.closeActions?.();
        if (win.query.length > 0)
            win.relist(true);
    }
    // Selected paths whose file is no longer listed: an external delete or rename would
    // otherwise leave "3 selected" naming files that are gone, and Delete would forward one.
    function pruneSelection() {
        if (actions.opened === true && actions.targetPath.length > 0 && !(actions.targetPath in win.rowByPath))
            win.closeActions?.();
        const keep = win.selectedPaths.filter(p => p in win.rowByPath);
        if (keep.length === win.selectedPaths.length)
            return;
        let next = ({});
        for (const p of keep)
            next[p] = true;
        win.selectedMap = next;
    }
    // Deep search: Enter in the box runs fd below this folder; the hits stream into their own
    // list as they arrive (the first rows show before the search ends), each with its place
    // under this folder. Escape brings the folder back.
    property bool searching: false
    property string searchQuery: ""
    property var hits: []          // [{ path, name, rel, isDir }]
    property bool searchRunning: false
    property int searchCursor: -1
    property bool editingPath: false
    property string jumpBuffer: ""
    readonly property string home: Files.home
    // The docked panel (kit v0): the selection's content, closed until Space opens it; it stays while the selection
    // moves, and Space or Esc closes it. Nothing selected, nothing to show: it closes with the selection.
    property bool panelOpen: false
    onSelectedPathsChanged: if (win.selectedPaths.length === 0) win.panelOpen = false
    // The rail folds to glyphs by its own toggle (Ctrl+B too), remembered; a very narrow
    // window folds it regardless.
    readonly property bool railCompact: Files.railPref === "compact" || win.width < win.railFoldWidth
    readonly property int barNeed: 520
    readonly property int railFoldWidth: 780
    readonly property bool panelShown: renameSheet.active
    // Option 1 (Pure 2-Pane Default): right Inspector stays closed by default so browsing gets full width;
    // pressing Space or clicking the Inspector toolbar button toggles it smoothly on demand.
    property bool previewToggled: false
    readonly property bool wide: win.width >= 1120 || (win.width >= 900 && win.height >= 800)
    readonly property bool previewOpen: !win.searching && !win.phoneShown && !renameSheet.active && win.previewToggled
    property string searchScope: "subfolders"   // "folder" | "subfolders" | "home"
    readonly property int activeFilterCount: win.fKinds.length + (win.fWhen !== "" ? 1 : 0) + (win.fSize !== "" ? 1 : 0)
    // what the files here add up to, left out (0) where that is not the folder's size: a subfolder's files are not
    // counted, nor rows past the first 2000 ("6,000 items, 4.1 GB" was the first 2,000's)
    readonly property double folderBytes: {
        if (folderModel.count > 2000)
            return 0;
        let total = 0;
        for (let i = 0; i < folderModel.count; i++) {
            if (folderModel.get(i, "fileIsDir"))
                return 0;
            total += folderModel.get(i, "fileSize");
        }
        return total;
    }
    property bool panelBefore: false      // open before renaming many took the panel over
    // The list narrows once when the panel opens, by the panel's width. Where that would leave too little list (a
    // window at half width), the panel covers the list from the right instead and the list is cut at its edge.
    readonly property bool panelCovers: headerBox.width - K.Kit.tokens.width.panel < Math.max(440, win.barNeed)
    readonly property real panelRoom: win.panelCovers ? 0 : panel.width
    readonly property string previewPath: win.cursor >= 0 && win.selectedPaths.length > 0 ? win.cursorPath : ""
    function notice(msg) {
        win.reason = msg;
        reasonTimer.restart();
    }
    function wrapThingAction(a) {
        if (!a || !a.run)
            return a;
        if (a.id === "wallpaper")
            return Object.assign({}, a, { "run": () => { a.run(); win.notice("Wallpaper updated"); } });
        if (a.id === "path")
            return Object.assign({}, a, { "run": () => { a.run(); win.notice("Copied the path"); } });
        if (a.id === "folderpath")
            return Object.assign({}, a, { "run": () => { a.run(); win.notice("Copied folder location"); } });
        if (a.id === "park")
            return Object.assign({}, a, { "run": () => { a.run(); win.notice("Parked on the shelf"); } });
        return a;
    }
    function actionsFor(i) {
        const p = win.pathAt(i);
        if (p.length === 0)
            return [];
        const isDir = folderModel.get(i, "fileIsDir");
        // a drive's trash, listed at the trash's root: only opened (it is the drive's, named after it)
        if (win.isDriveTrash(p))
            return [{ "id": "open", "label": "Open", "glyph": "folder_open", "run": () => win.go(p) }];
        if (win.inTrash) {
            const list = [];
            if (win.atTrashRoot)
                list.push({ "id": "restore", "label": "Put back", "glyph": "restore_from_trash", "run": () => { if (!win.selectedMap[p]) win.selectOnly(i); win.restoreSelection(); } });
            else if (isDir)
                list.push({ "id": "open", "label": "Open", "glyph": "folder_open", "run": () => win.go(p) });
            if (list.length > 0)
                list.push({ "rule": true });
            list.push({ "id": "delete", "label": "Delete for good", "glyph": "delete_forever", "risky": true, "run": () => { if (!win.selectedMap[p]) win.selectOnly(i); win.deleteSelection(); } });
            return list;
        }
        const ensure = () => { if (!win.selectedMap[p]) win.selectOnly(win.rowOf(p)); };
        if (!isDir) {
            const isArch = Things.kindOf(p) === "archive";
            const all = Things.actions(p).filter(a => a.id !== "show").map(a => {
                if (isArch && a.id === "open" && win.openFile)
                    return Object.assign({}, a, { "run": () => win.openFile(p) });
                if (isArch && a.id === "extract")
                    return Object.assign({}, a, { "run": () => win.run("extract", [p]) });
                return win.wrapThingAction ? win.wrapThingAction(a) : a;
            });
            const primary = all.filter(a => a.id === "open" || a.id === "start" || a.id === "wallpaper");
            if (isArch) {
                const extAct = all.find(a => a.id === "extract") ?? { "id": "extract", "label": "Unpack here", "glyph": "unarchive", "run": () => win.run("extract", [p]) };
                primary.splice(Math.min(1, primary.length), 0, extAct);
            }
            primary.splice(Math.min(isArch ? 2 : 1, primary.length), 0, { "id": "openwith", "label": "Open with…", "glyph": "apps", "run": () => win.openWith(p) });
            const extra = [
                { "id": "compress", "label": "Compress", "glyph": "folder_zip", "run": () => { ensure(); win.compressSelection(); } }
            ].concat(all.filter(a => !["open", "extract", "start", "wallpaper", "phone"].includes(a.id)),
                [{ "rule": true }, { "id": "delete", "label": "Delete for good", "glyph": "delete_forever", "risky": true, "run": () => { ensure(); win.deleteSelection(); } }]);
            const menu = primary.concat([{ "rule": true }], win.rowOps(p),
                [{ "rule": true }, { "id": "more", "label": "More", "glyph": "more_horiz", "chevron": true, "keepOpen": true, "run": () => win.openMoreActions(menu, extra) }]);
            return menu;
        }
        const dirPrimary = [
            { "id": "open", "label": "Open", "glyph": "folder_open", "run": () => win.go(p) },
            Files.pins.includes(p) ? { "id": "unpin", "label": "Unpin from the rail", "glyph": "keep_off", "run": () => Files.unpin(p) }
                                   : { "id": "pin", "label": "Pin to the rail", "glyph": "push_pin", "run": () => Files.pin(p) }
        ];
        const dirExtra = [
            { "id": "compress", "label": "Compress", "glyph": "folder_zip", "run": () => { ensure(); win.compressSelection(); } },
            { "id": "park", "label": "Park on the shelf", "glyph": "stacks", "run": () => { DropShelf.addItems([win.fileUrl(p) + "/"]); win.notice?.("Parked on the shelf"); } },
            { "id": "hand", "label": "Hand to Praxis", "glyph": "smart_toy", "run": () => Recents.launch(p, "Look around this folder. What is here, and what should I know about it?") },
            { "id": "terminal", "label": "Open in terminal", "glyph": "terminal", "run": () => win.terminalAt(p) },
            { "id": "path", "label": "Copy path", "glyph": "content_copy", "run": () => { Things.copyPath(p); win.notice?.("Copied the path"); } },
            { "rule": true },
            { "id": "delete", "label": "Delete for good", "glyph": "delete_forever", "risky": true, "run": () => { ensure(); win.deleteSelection(); } }
        ];
        const dirMenu = dirPrimary.concat([{ "rule": true }], win.rowOps(p),
            [{ "rule": true }, { "id": "more", "label": "More", "glyph": "more_horiz", "chevron": true, "keepOpen": true, "run": () => win.openMoreActions(dirMenu, dirExtra) }]);
        return dirMenu;
    }
    // Primary everyday operations on a single item; developer and permanent-delete actions live in More.
    function rowOps(p) {
        const ensure = () => { if (!win.selectedMap[p]) win.selectOnly(win.rowOf(p)); };
        return [
            { "id": "rename", "label": "Rename", "glyph": "edit", "run": () => win.renameAt(win.rowOf(p)) },
            { "id": "copy", "label": "Copy", "glyph": "content_copy", "run": () => { ensure(); win.copySelection(false); } },
            { "id": "cut", "label": "Cut", "glyph": "content_cut", "run": () => { ensure(); win.copySelection(true); } },
            { "id": "sendto", "label": "Send to…", "glyph": "send", "run": () => { ensure(); win.sendTo(); } },
            { "id": "trash", "label": "Move to trash", "glyph": "delete", "run": () => { ensure(); win.trashSelection(); } }
        ];
    }
    function rowOf(path) {
        return path in win.rowByPath ? win.rowByPath[path] : -1;
    }
    // Open with: the applications that take this file's type, from the desktop entries, the
    // system's default first. Nothing is remembered; the defaults stay yours.
    property real openWithX: 0
    property real openWithY: 0
    function openWith(path) {
        const ax = actions.anchorX > 0 ? actions.anchorX : actions.x;
        const ay = actions.anchorY > 0 ? actions.anchorY : actions.y;
        openWithX = ax > 0 ? ax : Math.round(body.width * 0.35);
        openWithY = ay > 0 ? ay : Math.round(body.height * 0.3);
        openWithProbe.path = path;
        openWithProbe.running = true;
    }
    Process {
        id: openWithProbe
        property string path: ""
        command: ["bash", "-c", `python3 - "$1" <<'PY'
import os, subprocess, sys
p = sys.argv[1]
def q(cmd):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=5).stdout.strip()
    except Exception:
        return ""
t = q(["xdg-mime", "query", "filetype", p])
d = q(["xdg-mime", "query", "default", t]) if t else ""
print(f"TYPE\\t{t}")
home = os.path.expanduser("~")
shell_dir = os.environ.get("TACIT_SHELL") or os.path.join(home, ".config/quickshell/tacit")
data_home = os.environ.get("XDG_DATA_HOME") or os.path.join(home, ".local/share")
data_dirs = [x for x in (os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":") if x]
dirs = [
    os.path.join(data_home, "applications"),
    os.path.join(shell_dir, "session/overrides/applications"),
    os.path.join(shell_dir, "session/applications"),
] + [os.path.join(x, "applications") for x in data_dirs]
seen, entries = set(), {}
for adir in dirs:
    if not os.path.isdir(adir):
        continue
    try:
        names = sorted(os.listdir(adir))
    except OSError:
        continue
    for fn in names:
        if not fn.endswith(".desktop") or fn in seen:
            continue
        seen.add(fn)
        fp = os.path.join(adir, fn)
        if not os.path.isfile(fp):
            continue
        in_e, kv = False, {}
        try:
            with open(fp, encoding="utf-8", errors="replace") as fh:
                for line in fh:
                    s = line.strip()
                    if not s or s.startswith("#"):
                        continue
                    if s.startswith("["):
                        in_e = (s == "[Desktop Entry]")
                        continue
                    if in_e and "=" in s:
                        k, v = s.split("=", 1)
                        kv.setdefault(k.strip(), v.strip())
        except OSError:
            continue
        entries[fn] = (fp, kv)
rows = []
for fn, (fp, kv) in entries.items():
    if kv.get("Hidden", "").lower() == "true":
        continue
    is_def = (fn == d and bool(d))
    if not is_def and kv.get("NoDisplay", "").lower() == "true":
        continue
    mimes = [m.strip() for m in kv.get("MimeType", "").split(";") if m.strip()]
    if not is_def and (not t or t not in mimes):
        continue
    name = kv.get("Name") or fn
    icon = kv.get("Icon") or ""
    rows.append((0 if is_def else 1, name.lower(), f"{1 if is_def else 0}\\t{name}\\t{icon}\\t{fp}"))
for _, _, line in sorted(rows):
    print(line)
PY`, "sh", openWithProbe.path]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.split("\n").filter(l => l.length > 0);
                let type = "";
                let apps = [];
                for (const l of lines) {
                    const f = l.split("\t");
                    if (f[0] === "TYPE") { type = f[1]; continue; }
                    if (f.length < 4) continue;
                    const file = f[3], pth = openWithProbe.path;
                    // another application calling itself "Files" (Nautilus does) goes by its id here
                    let name = f[1];
                    if (name === "Files" && !file.endsWith("/quiet-files.desktop"))
                        name = file.split("/").pop().replace(/\.desktop$/, "").split(".").pop().replace(/^./, c => c.toUpperCase());
                    apps.push({ "id": file, "label": f[0] === "1" ? `${name} · default` : name, "glyph": "apps", "icon": f[2], "run": () => Quickshell.execDetached(["gio", "launch", file, pth]) });
                }
                if (apps.length === 0)
                    apps = [{ "id": "none", "label": `Nothing here opens ${type || "this"}`, "glyph": "block", "run": () => {} }];
                actions.model = apps;
                win.openActionsAt(win.openWithX, win.openWithY);
            }
        }
    }
    // The sum of a multi-selection. A binding here walked the whole folder on every change
    // of the selection, open column or not; the column asks for it when it has a sum to show.
    // A selected folder's files are not counted, so then no sum is said (0) rather than its files' alone.
    function selectedBytesNow() {
        let total = 0;
        for (let k = 0; k < folderModel.count; k++) {
            if (!win.selectedMap[folderModel.get(k, "filePath")])
                continue;
            if (folderModel.get(k, "fileIsDir"))
                return 0;
            total += folderModel.get(k, "fileSize");
        }
        return total;
    }
    readonly property var selectionActions: {
        if (win.inTrash) {
            const list = win.atTrashRoot ? [{ "id": "restore", "label": "Put back", "glyph": "restore_from_trash", "run": () => win.restoreSelection() }, { "rule": true }] : [];
            return list.concat([{ "id": "delete", "label": "Delete for good", "glyph": "delete_forever", "risky": true, "run": () => win.deleteSelection() }]);
        }
        const extra = [
            { "id": "compress", "label": "Compress", "glyph": "folder_zip", "run": () => win.compressSelection() },
            { "id": "park", "label": "Park on the shelf", "glyph": "stacks", "run": () => { DropShelf.addItems(win.selectedPaths.map(p => win.fileUrl(p))); win.notice?.("Parked on the shelf"); } },
            { "id": "hand", "label": "Hand to Praxis", "glyph": "smart_toy", "run": () => Recents.launch(win.folder, `Look at these files: ${win.selectedPaths.join(", ")}. What are they, and what should I do with them?`) },
            { "id": "path", "label": "Copy paths", "glyph": "content_copy", "run": () => win.copyPaths() },
            { "rule": true },
            { "id": "delete", "label": "Delete for good", "glyph": "delete_forever", "risky": true, "run": () => win.deleteSelection() }
        ];
        const menu = [
            { "id": "renamemany", "label": "Rename…", "glyph": "edit", "run": () => win.renameMany() },
            { "id": "copy", "label": "Copy", "glyph": "content_copy", "run": () => win.copySelection(false) },
            { "id": "cut", "label": "Cut", "glyph": "content_cut", "run": () => win.copySelection(true) },
            { "id": "sendto", "label": "Send to…", "glyph": "send", "run": () => win.sendTo() },
            { "id": "trash", "label": "Move to trash", "glyph": "delete", "run": () => win.trashSelection() },
            { "rule": true },
            { "id": "more", "label": "More", "glyph": "more_horiz", "chevron": true, "keepOpen": true, "run": () => win.openMoreActions(menu, extra) }
        ];
        return menu;
    }
    readonly property var folderActions: {
        if (win.inTrash)
            return win.atTrashRoot && folderModel.count > 0
                ? [{ "id": "emptytrash", "label": "Empty the trash", "glyph": "delete_forever", "risky": true, "run": () => win.emptyTrash() }]
                : [];
        const extra = [
            { "id": "park", "label": "Park on the shelf", "glyph": "stacks", "run": () => { DropShelf.addItems([win.fileUrl(win.folder) + "/"]); win.notice?.("Parked on the shelf"); } },
            { "id": "hand", "label": "Hand to Praxis", "glyph": "smart_toy", "run": () => Recents.launch(win.folder, "Look around this folder. What is here, and what should I know about it?") },
            { "id": "terminal", "label": "Open in terminal", "glyph": "terminal", "run": () => win.terminalHere() },
            { "id": "path", "label": "Copy path", "glyph": "content_copy", "run": () => { Things.copyPath(win.folder); win.notice?.("Copied the path"); } }
        ].concat(Object.keys(Files.habits).length > 0 ? [{ "id": "forget", "label": "Forget where I file things", "glyph": "visibility_off", "run": () => Files.forgetHabits() }] : []);
        const menu = [
            { "id": "newfolder", "label": "New folder", "glyph": "create_new_folder", "run": () => win.newFolder() },
            { "id": "newfile", "label": "New file", "glyph": "note_add", "run": () => win.newFile() },
            { "id": "paste", "label": "Paste", "glyph": "content_paste", "run": () => win.paste() },
            { "rule": true },
            { "id": "more", "label": "More", "glyph": "more_horiz", "chevron": true, "keepOpen": true, "run": () => win.openMoreActions(menu, extra) }
        ];
        return menu;
    }

    // The folder as the window shows it: the model reads the directory, `folderModel` is what the views list, in the
    // order and grouping chosen and narrowed by the kind, date and size filter (Files' own sort: groups by kind need
    // an order Qt's model cannot give). Rows are { fileName, filePath, fileIsDir, fileSize, fileModified, kind }.
    QtObject {
        id: folderModel
        property var rows: []
        property int total: 0        // entries in the folder, before the filter
        property var kindCounts: ({})
        readonly property int count: rows.length
        readonly property int status: raw.status
        readonly property string folder: raw.folder
        function get(i, role) { return folderModel.rows[i]?.[role]; }
        function rebuild() {
            const kinds = ({}), all = [];
            let total = 0;
            // Compute from win.view & win.query directly (not dependent bindings) because onQueryChanged
            // calls relist(true) before gridFiltering / queryLower bindings finish re-evaluating.
            const q = win.query ?? "";
            const gridFilter = win.view === "grid" && q.length > 0;
            const qLower = q.toLowerCase();
            // Precompute date filter cutoff and grouping helpers once per rebuild (avoids 44,000+ Date allocs in sort)
            let filterSince = 0;
            const fWhen = win.fWhen ?? "";
            if (fWhen !== "") {
                const now = new Date(), day = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
                filterSince = ({ "today": day, "week": day - 6 * 86400000, "month": day - 29 * 86400000, "year": new Date(now.getFullYear(), 0, 1).getTime() })[fWhen] ?? 0;
            }
            const needDayKey = win.grouped === "date";
            const kindRankMap = win._kindRank ?? ({ "Folders": 0, "Pictures": 1, "Documents": 2, "Music": 3, "Videos": 4, "Archives": 5, "Code": 6, "Other": 7 });
            const hasFilter = (win.fKinds?.length ?? 0) > 0 || fWhen !== "" || (win.fSize ?? "") !== "";
            // none for a folder Qt can't list: what it gives there is another folder's (Files.cantList).
            // Also strictly filter FolderListModel entries to win.folder: on a missing directory Qt silently lists ~.
            const targetDir = win.folder.length > 1 ? win.folder.replace(/\/+$/, "") : win.folder;
            const listed = Files.cantList(win.folder).length > 0 ? 0 : raw.count;
            for (let i = 0; i < listed; i++) {
                const entryPath = FileUtils.listedPath(raw.get(i, "filePath"));
                if (Files.parent(entryPath) !== targetDir)
                    continue;
                const name = raw.get(i, "fileName") + "";
                const isDir = raw.get(i, "fileIsDir");
                const fileMod = raw.get(i, "fileModified");
                const mtime = fileMod.getTime();
                const kind = isDir ? "Folders" : win.kindGroup(Things.kindOf(name));
                const row = { "fileName": name, "filePath": entryPath, "fileIsDir": isDir,
                              "fileSize": raw.get(i, "fileSize"), "fileModified": fileMod,
                              "mtime": mtime, "kind": kind, "kindRank": kindRankMap[kind] ?? 7 };
                if (needDayKey)
                    row.dayKey = new Date(mtime).setHours(0, 0, 0, 0);
                total++;
                kinds[kind] = (kinds[kind] ?? 0) + 1;
                if ((!hasFilter || win.passesFilter(row, filterSince)) && (!gridFilter || name.toLowerCase().includes(qLower)))
                    all.push(row);
            }
            // at the trash's root, each other drive's trash, as a folder under the drive's name
            for (const t of win.folder === win.trashDir ? Files.driveTrashes : []) {
                const nowMs = Date.now();
                const row = { "fileName": t.name, "filePath": t.path, "fileIsDir": true, "fileSize": 0, "fileModified": new Date(nowMs),
                              "mtime": nowMs, "kind": "Folders", "kindRank": 0 };
                if (needDayKey)
                    row.dayKey = new Date(nowMs).setHours(0, 0, 0, 0);
                total++;
                kinds.Folders = (kinds.Folders ?? 0) + 1;
                if ((!hasFilter || win.passesFilter(row, filterSince)) && (!gridFilter || t.name.toLowerCase().includes(qLower)))
                    all.push(row);
            }
            all.sort(win.compareRows);
            folderModel.total = total;
            folderModel.kindCounts = kinds;
            folderModel.rows = all;
        }
    }
    FolderListModel {
        id: raw
        // a folder back after it was gone is read afresh: the model let go of it, and the same address is not news.
        // FileUtils.folderUrl: a #, ? or %XX in a name otherwise lists another folder
        readonly property string url: FileUtils.folderUrl(win.folder)
        folder: url.length > 0 ? url + (win.reloads % 2 === 1 ? "/" : "") : ""
        showDotAndDotDot: false
        showHidden: win.showHidden
        caseSensitive: false
        showDirs: true
        onStatusChanged: {
            if (status !== FolderListModel.Ready)
                return;
            win.relist();
            if (folderModel.count === 0) {
                win.probed = false;
                existsProbe.running = true;   // empty, or gone from under us? (raw.count > 0 if Qt silently listed ~)
            }
            win.pruneSelection();
            win.twins = ({});
            if (count > 1 && count <= 1500) { twinProc.running = false; twinProc.running = true; }
            win.decideView();
            if (win.selectPath.length > 0) {
                const want = win.selectPath;
                const idx = win.rowOf(want);
                win.selectPath = "";
                if (idx >= 0) {
                    win.selectOnly(idx);
                    if (!folderModel.get(idx, "fileIsDir") && Things.kindOf(want) === "archive"
                        && !(win.view === "columns" && filesArea.width >= 600))
                        win.previewToggled = true;
                    win.flashPath = win.pathAt(idx);
                    flashTimer.restart();
                    positionTimer.idx = idx;
                    positionTimer.restart();
                } else {
                    // "Show in folder" on a download that has since been moved or deleted: the
                    // folder opens either way, so the foot says why nothing is lit.
                    win.reason = `${Files.placeName(want)} is not here`;
                    reasonTimer.restart();
                }
            }
            // a rename changes no count, so this is the only place a queued reveal can run
            win.tryRevealEdit();
        }
    }
    // An empty listing is checked against the disk: a folder that cannot be read, or one deleted or unmounted under
    // the window (a drive pulled out). The page says which, with one way out (the page state); while it stays gone
    // the window looks again now and then, and reads it afresh when it is back (a drive plugged in again).
    property bool starting: true    // first folder check at window startup: fall back to Home once if missing
    property bool unreadable: false
    property string gone: ""        // the folder is gone: the nearest one above it that still exists
    property bool probed: false     // the probe has answered for this empty listing: it is really empty
    property int reloads: 0
    function reload() {
        win.reloads++;
    }
    function fallbackToHome() {
        existsProbe.running = false;
        win.starting = false;
        win.unreadable = false;
        win.gone = "";
        win.probed = false;
        win.closeActions?.();
        win.folder = win.home;
        win.history = [win.home];
        win.historyIndex = 0;
        win.selectedMap = ({});
        win.cursorPath = "";
        win.anchorPath = "";
        win.editingFile = "";
        win.viewBeforeRename = "";
        win.editingPath = false;
        win.query = "";
        Files.remember(win.home);
    }
    Process {
        id: existsProbe
        command: ["bash", "-c", `f='${StringUtils.shellSingleQuoteEscape(win.folder)}'; p="$f"; while [ ! -d "$p" ] && [ "$p" != "/" ]; do p=$(dirname "$p"); done; r=0; [ -d "$f" ] && [ ! -r "$f" ] && r=1; printf '%s\t%s\t%s' "$f" "$p" "$r"`]
        stdout: StdioCollector {
            onStreamFinished: {
                const f = text.split("\t");
                const probed = (f[0] ?? "").trim();
                const nearest = (f[1] ?? "").trim();
                // Discard stale probe results if the window already navigated to a different folder
                if (probed.length > 0 && probed !== win.folder)
                    return;
                // A brand-new home Trash directory may not exist yet on disk: show empty Trash, never "moved or deleted"
                if (win.folder === win.trashDir) {
                    win.starting = false;
                    win.unreadable = false;
                    win.gone = "";
                    win.probed = true;
                    return;
                }
                const missing = nearest.length > 0 && nearest !== win.folder;
                if (win.starting && missing) {
                    win.fallbackToHome();
                    return;
                }
                win.starting = false;
                win.unreadable = f[2] === "1";
                const wasGone = win.gone.length > 0;
                win.gone = missing ? nearest : "";
                win.probed = true;
                if (wasGone && win.gone.length === 0)
                    win.reload();
            }
        }
    }
    Timer {   // and while it stays empty, look again now and then (the model does not always say)
        interval: 30000
        running: folderModel.count === 0 && win.visible && win.query.length === 0
        repeat: true
        onTriggered: existsProbe.running = true
    }
    Timer {
        id: flashTimer
        interval: 1500
        onTriggered: win.flashPath = ""
    }
    Timer {
        id: positionTimer
        property int idx: 0
        interval: 30
        onTriggered: win.currentView()?.positionViewAtIndex(idx, ListView.Center)
    }
    Timer {
        id: reasonTimer
        interval: 8000
        running: win.reason.length > 0 && win.ejecting.length === 0
        onTriggered: win.reason = ""
    }
    Timer {
        id: jumpTimer
        interval: 800
        onTriggered: win.jumpBuffer = ""
    }

    // the selection's size, summed a beat after it changes (a folder of thousands is walked once, not per click)
    property real selectedBytes: 0
    onSelectedMapChanged: bytesLater.restart()
    Timer { id: bytesLater; interval: 90; onTriggered: win.selectedBytes = win.selectedPaths.length > 0 ? win.selectedBytesNow() : 0 }
    // the room left on this folder's disk, read when the folder changes
    property string freeLine: ""
    Process {
        id: freeProbe
        command: ["df", "--output=avail", "-B1", win.folder]
        stdout: StdioCollector {
            onStreamFinished: {
                const n = parseFloat((text.trim().split("\n").pop() || "").trim());
                win.freeLine = n > 0 ? `${Voice.size(n)} free` : "";
            }
        }
    }

    // The foot's one line, empty when there is nothing to say: a job running, a reason (a failure starts with
    // "Can't"), what a finished job did, how a search read its words.
    readonly property string footLine: {
        if (win.activeJob)
            return Jobs.label(win.activeJob);
        if (win.reason.length > 0)
            return win.reason;
        if (win.jobLine.length > 0)
            return win.jobLine;
        const p = win.searchPlan;
        if (win.searching && !win.recentShown && !win.shelfShown && !win.largeOld && p)
            return Voice.facts([p.kindWord || p.sourceWord || p.timeWord || p.sizeWord ? `Read as ${win.readAs(p)}` : "", win.hits.length >= 500 ? "the first 500" : ""]);
        return "";
    }
    // The status line under the list, as 1.1.7 had it: what just happened, or what is here and what is selected; the room
    // left on the drive sits at its right (freeLine).
    readonly property string statusLine: {
        if (win.footLine.length > 0)
            return win.footLine;
        if (win.phoneShown)
            return "";
        if (win.recentShown)
            return Voice.facts([`${win.hits.length >= 300 ? "300+ files" : Voice.count(win.hits.length, "file")} touched this week`, win.searchRunning ? "looking" : ""]);   // the newest 300 are listed
        if (win.shelfShown)
            return `${Voice.count(win.hits.length, "item")} parked on the notch`;
        if (win.largeOld)
            return Voice.facts([`${win.hits.length >= 100 ? "100+ files" : Voice.count(win.hits.length, "file")} over 100 MB not touched in 90 days`, win.diskLine, win.searchRunning ? "looking" : ""]);   // the biggest 100
        if (win.searching)
            return Voice.facts([`${Voice.count(win.hits.length, "match")} for “${win.searchQuery}” under ${Files.placeName(win.searchRoot)}`, win.searchRunning ? "searching" : ""]);
        const parts = [Voice.count(win.shownCount, "item")];
        if (win.selectedPaths.length > 0)
            parts.push(`${win.selectedPaths.length} selected` + (win.selectedBytes > 0 ? ` · ${Voice.size(win.selectedBytes)}` : ""));
        if (win.query.length > 0)
            parts.push(`matching “${win.query}”`);
        if (win.showHidden)
            parts.push("hidden shown");
        return Voice.facts(parts);
    }
    // A selection's count and size, "3 files, 2.9 GB" (kit-v0): the docked panel says it while it is open.
    readonly property string selectionLine: {
        const n = win.selectedPaths.length;
        if (n === 0)
            return "";
        const dirs = win.selectedPaths.filter(p => win.dirPaths[p] === true).length;
        const noun = dirs === n ? "folder" : dirs === 0 ? "file" : "item";
        return [Voice.count(n, noun), win.selectedBytes > 0 ? Voice.size(win.selectedBytes) : ""].filter(x => x.length > 0).join(", ");
    }

    // Recent: files touched under home in the last week, newest first, in day sections, with
    // what the desktop knows about where they came from. The same rows as a search.
    property bool recentShown: false
    // Large & old: a place that exists while the disk is nearly full - the biggest files
    // not touched in three months, biggest first, so the way out is one look away.
    property bool largeOld: false
    property string diskLine: ""
    function showLargeOld() {
        win.closeActions?.();
        win.editingFile = "";
        win.viewBeforeRename = "";
        win.phoneShown = false;
        win.shelfShown = false;
        win.searching = true;
        win.recentShown = false;
        win.largeOld = true;
        win.searchQuery = "";
        win.hits = [];
        win.searchCursor = -1;
        win.clearSelection();
        fdProc.running = false;
        recentProc.running = false;
        largeProc.running = false;
        largeProc.running = true;
    }
    Process {
        id: largeProc
        command: ["bash", "-c", `df -h --output=pcent,avail "$HOME" | tail -1; find "$HOME" -xdev \\( -name '.*' -o -name node_modules \\) -prune -o -type f -size +100M -mtime +90 -printf '%s\\t%T@\\t%p\\n' 2>/dev/null | sort -rn | head -100`]
        onRunningChanged: win.searchRunning = running
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.split("\n").filter(l => l.length > 0);
                const dfl = (lines.shift() ?? "").trim().split(/\s+/);
                win.diskLine = dfl.length >= 2 ? `Disk ${dfl[0]} · ${dfl[1]} free` : "";
                win.hits = lines.filter(l => l.includes("\t")).map(l => {
                    const f = l.split("\t");
                    const path = f.slice(2).join("\t");
                    const at = parseFloat(f[1]) * 1000;
                    return { "path": path, "name": path.split("/").pop(), "rel": Files.parent(path).replace(win.home + "/", "").replace(win.home, "Home"), "isDir": false, "at": at, "bytes": parseInt(f[0]), "day": "" };
                });
            }
        }
    }
    // The shelf as a list: what is parked on the notch, each with its place and origin;
    // take one off, or clear it. Drag a row out to carry it, as from a tile.
    property bool shelfShown: false
    function showShelf() {
        win.closeActions?.();
        win.editingFile = "";
        win.viewBeforeRename = "";
        win.phoneShown = false;
        win.searching = true;
        win.recentShown = false;
        win.largeOld = false;
        win.shelfShown = true;
        win.searchQuery = "";
        win.searchCursor = -1;
        win.clearSelection();
        fdProc.running = false;
        recentProc.running = false;
        largeProc.running = false;
        win.hits = DropShelf.items.map(p => ({ "path": p.replace(/\/$/, ""), "name": p.replace(/\/$/, "").split("/").pop(), "rel": Files.parent(p.replace(/\/$/, "")).replace(win.home + "/", "").replace(win.home, "Home"), "isDir": p.endsWith("/"), "at": 0, "day": "" }));
    }
    Connections {
        target: DropShelf
        function onItemsChanged() { if (win.shelfShown) win.showShelf(); }
    }
    // The phone's page (the rail's "Your phone"): a view of its own, in the list's place (services/PhoneLink.qml).
    property bool phoneShown: false
    function showPhone() {
        win.closeActions?.();
        win.editingFile = "";
        win.viewBeforeRename = "";
        win.shelfShown = false;
        win.largeOld = false;
        win.recentShown = false;
        win.searching = true;
        win.phoneShown = true;
        win.searchQuery = "";
        win.hits = [];
        win.searchCursor = -1;
        win.clearSelection();
        fdProc.running = false;
        recentProc.running = false;
        largeProc.running = false;
        Qt.callLater(() => phonePage.focusFirst());
    }
    function showRecent() {
        win.closeActions?.();
        win.editingFile = "";
        win.viewBeforeRename = "";
        win.phoneShown = false;
        win.shelfShown = false;
        win.largeOld = false;
        win.searching = true;
        win.recentShown = true;
        win.searchQuery = "";
        win.hits = [];
        win.searchCursor = -1;
        win.clearSelection();
        fdProc.running = false;
        largeProc.running = false;
        recentProc.running = false;
        recentProc.running = true;
    }
    Process {
        id: recentProc
        command: ["bash", "-c", `find "$HOME" -xdev \\( -name '.*' -o -name node_modules -o -name __pycache__ -o -name target -o -name build \\) -prune -o -type f -mtime -7 -printf '%T@\t%p\n' 2>/dev/null | sort -rn | head -300`]
        onRunningChanged: win.searchRunning = running
        stdout: StdioCollector {
            onStreamFinished: {
                const now = Date.now();
                const today = new Date(); today.setHours(0, 0, 0, 0);
                const dayName = t => {
                    const d = new Date(t); d.setHours(0, 0, 0, 0);
                    const days = Math.round((today.getTime() - d.getTime()) / 86400000);
                    if (days <= 0) return "Today";
                    if (days === 1) return "Yesterday";
                    if (days < 7) return ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"][d.getDay()];
                    return "Earlier";
                };
                const rows = text.split("\n").filter(l => l.includes("\t")).map(l => {
                    const i = l.indexOf("\t");
                    const at = parseFloat(l.substring(0, i)) * 1000;
                    const path = l.substring(i + 1);
                    const home = win.home;
                    const rel = Files.parent(path).replace(home + "/", "").replace(home, "Home");
                    return { "path": path, "name": path.split("/").pop(), "rel": rel, "isDir": false, "at": at, "day": dayName(at) };
                });
                win.hits = rows;
            }
        }
    }
    // The grammar: kinds (photos, videos, pdf, docs, code, archives, music), sources ("from
    // zen", "from phone", "screenshots", "from claude"), times (today, yesterday, this/last
    // week, last month, N days), sizes (big, small). The rest is the name. Resolved with fd
    // and the origin index; the foot says how the words were read.
    property var searchPlan: null
    function parseQuery(q) {
        const words = q.toLowerCase().split(/\s+/).filter(w => w.length > 0);
        let plan = { "exts": [], "kindWord": "", "source": "", "sourceWord": "", "within": "", "timeWord": "", "size": "", "sizeWord": "", "name": [] };
        const kinds = {
            "photo": "image", "photos": "image", "picture": "image", "pictures": "image", "image": "image", "images": "image", "screenshots": "image",
            "video": "video", "videos": "video", "movie": "video", "movies": "video",
            "pdf": "pdf", "pdfs": "pdf", "doc": "doc", "docs": "doc", "document": "doc", "documents": "doc",
            "code": "code", "archive": "archive", "archives": "archive", "zip": "archive", "zips": "archive",
            "music": "audio", "audio": "audio", "song": "audio", "songs": "audio"
        };
        for (let i = 0; i < words.length; i++) {
            const w = words[i], n = words[i + 1] ?? "";
            if (kinds[w] && !plan.kindWord) {
                const k = kinds[w];
                plan.exts = Things.kinds[k].concat(k === "doc" ? Things.kinds.text : []);
                plan.kindWord = w;
                if (w === "screenshots") { plan.source = "screenshot"; plan.sourceWord = "screenshots"; }
                continue;
            }
            if (w === "from" && n) {
                if (/^(phone|mobile|pixel)$/.test(n)) plan.source = "phone";
                else if (/^(zen|browser|firefox|chromium|thorium|web)$/.test(n)) plan.source = "browser";
                else if (/^(claude|codex|agent)$/.test(n)) plan.source = "agent";
                else if (/^screenshots?$/.test(n)) plan.source = "screenshot";
                if (plan.source) { plan.sourceWord = `from ${n}`; i++; continue; }
            }
            if (w === "today") { plan.within = "1d"; plan.timeWord = "today"; continue; }
            if (w === "yesterday") { plan.within = "2d"; plan.timeWord = "since yesterday"; continue; }
            if ((w === "this" || w === "last") && n === "week") { plan.within = "7d"; plan.timeWord = "last 7 days"; i++; continue; }
            if ((w === "this" || w === "last") && n === "month") { plan.within = "31d"; plan.timeWord = "last month"; i++; continue; }
            if (/^\d+$/.test(w) && /^days?$/.test(n)) { plan.within = `${w}d`; plan.timeWord = `last ${w} days`; i++; continue; }
            if (/^(big|large|huge)$/.test(w)) { plan.size = "+50M"; plan.sizeWord = "over 50 MB"; continue; }
            if (w === "small") { plan.size = "-1M"; plan.sizeWord = "under 1 MB"; continue; }
            if (w === "files" || w === "file") continue;
            plan.name.push(w);
        }
        return plan;
    }
    function readAs(plan) {
        return Voice.facts([plan.kindWord, plan.sourceWord, plan.timeWord, plan.sizeWord, plan.name.length > 0 ? `"${plan.name.join(" ")}"` : ""]);
    }
    function hitMatchesSource(path, source) {
        const o = Origins.originFor(path);
        if (!o)
            return false;
        if (source === "phone") return o.kind === "phone";
        if (source === "screenshot") return o.kind === "screenshot";
        if (source === "agent") return o.kind === "agent";
        if (source === "browser") return o.kind === "download" && (o.app ?? "").length > 0;
        return true;
    }
    function deepSearch(q) {
        win.closeActions?.();
        win.editingFile = "";
        win.viewBeforeRename = "";
        win.phoneShown = false;
        win.recentShown = false;
        win.shelfShown = false;
        win.largeOld = false;
        const query = (q ?? "").trim();
        if (query.length === 0)
            return;
        win.searchPlan = win.parseQuery(query);
        win.searching = true;
        win.searchQuery = query;
        if (search.text !== query)
            search.text = query;   // a search asked for from outside shows its words in the box
        win.hits = [];
        win.searchCursor = -1;
        win.clearSelection();
        recentProc.running = false;
        largeProc.running = false;
        fdProc.running = false;
        fdProc.buffer = [];
        fdProc.activeRoot = win.searchRoot || win.folder;
        fdProc.running = true;
    }
    function endSearch() {
        win.closeActions?.();
        win.editingFile = "";
        win.viewBeforeRename = "";
        recentProc.running = false;
        largeProc.running = false;
        win.recentShown = false;
        win.largeOld = false;
        win.shelfShown = false;
        win.phoneShown = false;
        fdProc.running = false;
        win.searching = false;
        win.hits = [];
        win.searchCursor = -1;
        win.query = "";
        keys.forceActiveFocus();
    }
    // fd's hits are the page only while the search itself is in front: a run stopped for the Shelf, Recent or
    // Large & old page (or ended) still delivers its exit, and must not put its partial hits over that page
    readonly property bool deepShown: win.searching && !win.recentShown && !win.shelfShown && !win.largeOld && !win.phoneShown
    readonly property string searchRoot: win.searchScope === "home" ? win.home : win.folder
    Process {
        id: fdProc
        property var buffer: []
        property string activeRoot: ""
        command: {
            const p = win.searchPlan ?? { "exts": [], "within": "", "size": "", "name": [win.searchQuery] };
            const wantsHidden = p.name.some(w => w.startsWith("."));
            const depthFlag = win.searchScope === "folder" ? "--max-depth 1 " : "";
            let args = `fd --color never --no-ignore ${depthFlag}${wantsHidden ? "--hidden " : ""}--exclude .git --exclude node_modules --exclude .cache --exclude .local/share/Trash --max-results 500`;
            for (const e of p.exts) args += ` -e ${e}`;
            if (p.within) args += ` --changed-within ${p.within}`;
            if (p.size) args += ` --size ${p.size}`;
            if (p.exts.length > 0 || p.within || p.size) args += " --type f";
            const pattern = p.name.length > 0 ? p.name.map(w => w.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")).join(".*") : ".";
            const rootDir = win.searchRoot || win.folder;
            return ["bash", "-c",
                `cd '${StringUtils.shellSingleQuoteEscape(rootDir)}' && ${args} -- '${StringUtils.shellSingleQuoteEscape(pattern)}' . 2>/dev/null | `
                + `while IFS= read -r rel; do [ -n "$rel" ] || continue; st=$(stat -L -c '%s\t%Y\t%F' -- "$rel" 2>/dev/null || echo '0\t0\tfile'); printf '%s\t%s\n' "$st" "$rel"; done`];
        }
        onRunningChanged: win.searchRunning = running
        stdout: SplitParser {
            onRead: line => {
                const parts = line.split("\t");
                if (parts.length < 4) return;
                const bytes = parseInt(parts[0]) || 0;
                const at = (parseInt(parts[1]) || 0) * 1000;
                const isDir = parts[2].includes("directory") || parts[3].trim().endsWith("/");
                const rel = parts.slice(3).join("\t").trim().replace(/^\.\//, "");
                if (rel.length === 0) return;
                const clean = rel.replace(/\/$/, "");
                const rootDir = fdProc.activeRoot || win.searchRoot || win.folder;
                const path = rootDir === "/" ? "/" + clean : rootDir + "/" + clean;
                if (win.searchPlan?.source && !win.hitMatchesSource(path, win.searchPlan.source))
                    return;
                fdProc.buffer.push({
                    "path": path,
                    "name": clean.split("/").pop(),
                    "rel": clean.includes("/") ? clean.substring(0, clean.lastIndexOf("/")) : "",
                    "isDir": isDir,
                    "bytes": isDir ? 0 : bytes,
                    "at": at
                });
                flush.restart();
            }
        }
        onExited: { flush.stop(); if (win.deepShown) win.hits = fdProc.buffer.slice(); }
    }
    Timer {
        id: flush
        interval: 40
        onTriggered: if (win.deepShown) win.hits = fdProc.buffer.slice()
    }
    function openHit(i) {
        const h = win.hits[i];
        if (!h)
            return;
        if (h.isDir) {
            win.endSearch();
            win.go(h.path);
        } else if (win.forPick && Files.picking !== null) {
            if (!Files.picking.dir)
                win.pickDone([h.path]);   // searching is how a file is found in a picker
        } else {
            win.openFile(h.path);
        }
    }
    function revealHit(i) {
        const h = win.hits[i];
        if (!h)
            return;
        win.endSearch();
        win.show(Files.parent(h.path), h.path, "");
    }
    function trashHit(i) {
        win.closeActions?.();
        const h = win.hits[i];
        if (!h)
            return;
        win.pendingTrash = [h.path];
        win.run("trash", [h.path]);
        win.hits = win.hits.filter((_, idx) => idx !== i);
        win.searchCursor = Math.min(win.searchCursor, win.hits.length - 1);
    }
    function deleteHit(i) {
        win.closeActions?.();
        const h = win.hits[i];
        if (!h)
            return;
        win.askDelete([h.path], "", () => {
            win.hits = win.hits.filter(x => x.path !== h.path);
            win.searchCursor = Math.min(win.searchCursor, win.hits.length - 1);
        });
    }
    function copyHit(i, cutting) {
        const h = win.hits[i];
        if (!h)
            return;
        const paths = [h.path];
        Files.clip = { "op": cutting ? "cut" : "copy", "paths": paths, "at": Date.now() };
        const urls = paths.map(x => win.fileUrl(x));
        const body = cutting ? ["cut"].concat(urls).join("\n") : urls.join("\r\n");
        const type = cutting ? "x-special/gnome-copied-files" : "text/uri-list";
        Quickshell.execDetached(["bash", "-c", `printf '%s' '${StringUtils.shellSingleQuoteEscape(body)}' | wl-copy --type ${type}`]);
        win.reason = `${cutting ? "Cut" : "Copied"} ${Voice.count(paths.length, "item")}`;
        reasonTimer.restart();
    }

    // A reveal into this window: go there (if not there already) and select the file.
    function show(folder, select, why) {
        win.selectPath = select ?? "";
        win.reason = why ?? "";
        if (win.searching)   // a search or Recent gives way to the folder asked for
            win.endSearch();
        if (Files.trim(folder) !== win.folder)
            win.go(folder);
        else if (win.selectPath.length > 0)
            raw.statusChanged();   // same folder: run the reveal now
    }

    // ------------------------------------------------------------------ navigation
    // A path typed into the path field (Ctrl+L) as an absolute one: "~" and "~/..." are home, anything else not starting
    // with "/" is under the folder shown, and "." and ".." are walked. "Downloads" went to go() as it was and was shown
    // as moved or deleted, and "~bob" became <home>bob.
    function typedPath(t) {
        const address = /^file:\/\/(?:localhost)?(\/.*)$/.exec(t);   // pasted from a browser or another app: encoded
        if (address) t = win.decodePath(address[1]);
        else if (t === "~" || t.startsWith("~/")) t = win.home + t.substring(1);
        else if (!t.startsWith("/")) t = win.folder + "/" + t;
        const out = [];
        for (const part of t.split("/")) {
            if (part === "..") out.pop();
            else if (part !== "" && part !== ".") out.push(part);
        }
        return "/" + out.join("/");
    }
    // A path typed or pasted into the path field may be a file's (Copy path gives one): its folder opens with the file
    // selected, as in other file managers. go() alone opened the file's path as a folder, empty (Discord, OYINOS, 2026-11-22).
    function goTyped(t) {
        typedProbe.path = win.typedPath(t);
        typedProbe.running = false;
        typedProbe.running = true;
    }
    function typedProbed(isFile, path) {
        if (isFile)
            win.show(Files.parent(path), path, "");
        else
            win.go(path);
    }
    Process {
        id: typedProbe
        property string path: ""
        command: ["test", "-f", path]
        onExited: (code, status) => win.typedProbed(code === 0, typedProbe.path)
    }
    function go(path, push) {
        win.closeActions?.();
        const p = Files.trim(path);
        if (win.searching) { fdProc.running = false; recentProc.running = false; largeProc.running = false; win.searching = false; win.recentShown = false; win.largeOld = false; win.shelfShown = false; win.phoneShown = false; win.hits = []; win.searchCursor = -1; win.query = ""; }
        if (p === win.folder) {
            if (win.gone.length > 0 || win.unreadable)   // asked for again (the drive mounted from the rail): look again
                existsProbe.running = true;
            return;
        }
        existsProbe.running = false;
        win.starting = false;
        win.folder = p;
        win.jobLine = "";
        if (win.ejecting.length === 0)
            win.reason = "";
        win.unreadable = false;
        win.gone = "";
        win.probed = false;
        win.query = "";
        win.selectedMap = ({});
        win.cursorPath = "";
        win.anchorPath = "";
        win.editingFile = "";
        win.viewBeforeRename = "";
        win.editingPath = false;
        win.view = win.view === "columns" ? "columns" : Files.viewFor(p) || "list";   // Columns goes down folders with you
        win.clearFilter();
        win.filterOpen = false;
        win.gridSize = Files.sizeFor(p) || 1;
        Files.remember(p);
        if (push !== false) {
            const h = win.history.slice(0, win.historyIndex + 1);
            h.push(p);
            win.history = h.slice(-50);
            win.historyIndex = win.history.length - 1;
        }
    }
    function back() {
        if (win.searching) {
            win.endSearch();
            return;
        }
        if (win.historyIndex <= 0)
            return;
        win.historyIndex--;
        win.go(win.history[win.historyIndex], false);
    }
    function forward() {
        if (win.historyIndex >= win.history.length - 1)
            return;
        win.historyIndex++;
        win.go(win.history[win.historyIndex], false);
    }
    function up() {
        win.closeActions?.();
        // Trash is a virtual root: never walk up into ~/.local/share/Trash or ~/.local/share
        if (win.folder === win.trashDir)
            return;
        // a drive's trash is under Trash, as its crumbs read
        if (win.atTrashRoot && win.folder !== win.trashDir)
            win.go(win.trashDir);
        else if (win.folder !== "/")
            win.go(Files.parent(win.folder));
    }
    readonly property var crumbs: {
        const p = win.folder;
        let base = "/";
        let parts = p.split("/").filter(s => s.length > 0);
        if (win.inTrash) {   // the trash's folder is called files on disk: it reads "Trash", nothing above it
            base = win.trashRoot;
            parts = p.substring(base.length).split("/").filter(s => s.length > 0);
        } else if (p === win.home || p.startsWith(win.home + "/")) {
            base = win.home;
            parts = p.substring(win.home.length).split("/").filter(s => s.length > 0);
        }
        let list = [{ "name": base === "/" ? "/" : win.inTrash ? "Trash" : "Home", "path": win.inTrash ? win.trashDir : base }];
        // a drive's trash: Trash, then the drive's name
        if (win.inTrash && base !== win.trashDir) {
            const dev = Files.driveOf(base);
            list.push({ "name": dev ? Devices.nameFor(dev) : Files.placeName(base.replace(/\/\.Trash.*$/, "")), "path": base });
        }
        let acc = base === "/" ? "" : base;
        for (const part of parts) {
            acc += "/" + part;
            list.push({ "name": part, "path": acc });
        }
        // deep paths: the root, an ellipsis (to the parent of the tail), the last two
        if (list.length > 4)
            list = [list[0], { "name": "…", "path": list[list.length - 3].path }].concat(list.slice(-2));
        return list;
    }

    // The grid, once, for a folder that is mostly pictures; remembered per folder after that.
    function decideView() {
        if (Files.viewFor(win.folder).length > 0 || folderModel.count === 0 || win.view === "columns")
            return;
        let images = 0;
        const n = Math.min(folderModel.count, 200);
        for (let i = 0; i < n; i++)
            if (!folderModel.get(i, "fileIsDir") && Things.kindOf(folderModel.get(i, "fileName")) === "image")
                images++;
        const v = images >= n * 0.6 ? "grid" : "list";
        win.view = v;
        if (v === "grid")   // a list is the default; remembering it for every folder visited would only grow the file
            Files.setView(win.folder, v);
    }
    // The grid's icon size: Ctrl+= and Ctrl+-, or a pinch on the touchpad; kept per folder like the view.
    readonly property var gridSizes: [0.75, 1, 1.25, 1.5, 2]
    property real gridSize: Files.sizeFor(win.folder) || 1
    function zoomGrid(step) {
        const i = win.gridSizes.indexOf(win.gridSize);
        const next = step === 0 ? 1 : win.gridSizes[Math.max(0, Math.min(win.gridSizes.length - 1, (i < 0 ? 1 : i) + step))];
        if (next === win.gridSize) return;
        win.gridSize = next;
        Files.setSize(win.folder, next);
        if (win.view !== "grid") win.setView("grid");   // a size is a grid's: asking for one shows it
    }
    // Columns: Left is the column before (the folder up, chosen), Right the next (the folder under the cursor)
    function columnsLeft() {
        if (win.folder === "/" || win.folder === win.trashDir) return;
        win.selectPath = win.folder;
        win.up();
    }
    function columnsRight() {
        if (win.cursor >= 0 && folderModel.get(win.cursor, "fileIsDir"))
            win.go(folderModel.get(win.cursor, "filePath"));
    }
    function setView(v) {
        win.closeActions?.();
        win.viewBeforeRename = "";
        win.view = v;
        Files.setView(win.folder, v);
        if (v === "gallery" && folderModel.count > 0) {
            // Prefer the first visible picture/video on stage rather than leaving an empty folder icon
            const curIsDir = win.cursor >= 0 && folderModel.get(win.cursor, "fileIsDir") === true;
            if (win.cursor < 0 || curIsDir) {
                let pick = -1;
                for (let k = 0; k < folderModel.count; k++) {
                    if (win.rowShown(k) && !folderModel.get(k, "fileIsDir") && ["image", "video"].includes(Things.kindOf(folderModel.get(k, "fileName")))) {
                        pick = k;
                        break;
                    }
                }
                if (pick < 0 && win.cursor < 0)
                    pick = win.nextShown(0, 1);
                if (pick >= 0) win.selectOnly(pick);
            }
        } else if (v === "columns" && win.cursor < 0 && folderModel.count > 0) {
            const first = win.nextShown(0, 1);
            if (first >= 0) win.selectOnly(first);
        }
    }

    // ------------------------------------------------------------------ selection
    function pathAt(i) {
        return i >= 0 && i < folderModel.count ? folderModel.get(i, "filePath") : "";
    }
    function selectOnly(i) {
        const p = win.pathAt(i);
        win.selectedMap = p.length > 0 ? ({ [p]: true }) : ({});
        win.cursorPath = p;
        win.anchorPath = p;
    }
    function toggle(i) {
        const p = win.pathAt(i);
        let next = Object.assign({}, win.selectedMap);
        if (next[p])
            delete next[p];
        else
            next[p] = true;
        win.selectedMap = next;
        win.cursorPath = win.pathAt(i);
        win.anchorPath = win.pathAt(i);
    }
    function selectRange(i) {
        const a = win.anchorIndex < 0 ? i : win.anchorIndex;
        let next = ({});
        for (let k = Math.min(a, i); k <= Math.max(a, i); k++)
            if (win.rowShown(k))
                next[win.pathAt(k)] = true;
        win.selectedMap = next;
        win.cursorPath = win.pathAt(i);
    }
    // A band started on a row (its blank part): the first point is the origin.
    property var bandOrigin: null
    function bandFromScene(sx, sy) {
        const p = filesArea.mapFromItem(null, sx, sy);
        if (win.bandOrigin === null) {
            win.bandOrigin = [p.x, p.y];
            ground.banding = true;
        }
        const ox = win.bandOrigin[0], oy = win.bandOrigin[1];
        const top = Math.min(oy, p.y), bottom = Math.max(oy, p.y);
        band.x = Math.min(ox, p.x); band.y = top;
        band.width = Math.abs(p.x - ox); band.height = bottom - top;
        win.selectBand(top, bottom, Math.min(ox, p.x), Math.max(ox, p.x));
    }
    function bandStop() {
        win.bandOrigin = null;
        ground.banding = false;
    }
    // The rows between two y positions of the list (a band drawn on the ground). The grid
    // takes the cells whose box crosses the band.
    function selectBand(top, bottom, left, right) {
        if (win.view === "columns")
            return;
        let next = ({});
        let first = -1, last = -1;
        const take = k => {
            if (!win.rowShown(k))
                return;
            next[win.pathAt(k)] = true;
            if (first < 0) first = k;
            last = k;
        };
        if (win.view === "list") {
            // an edge on no row is above the first or past the last: a band wholly in the ground under the rows (or in
            // the margin over them) takes none, where it used to take every file in the folder
            const ya = top - list.y + list.contentY, yb = bottom - list.y + list.contentY;
            const a = list.indexAt(10, ya), b = list.indexAt(10, yb);
            const from = a >= 0 ? a : ya < list.originY ? 0 : folderModel.count;
            const to = b >= 0 ? b : yb < list.originY ? -1 : folderModel.count - 1;
            for (let k = from; k <= to; k++)
                take(k);
        } else if (win.pictures) {
            for (const k of pics.indexesIn(top, bottom, left, right))
                take(k);
        } else {
            for (let k = 0; k < folderModel.count; k++) {
                const col = k % grid.columns, row = Math.floor(k / grid.columns);
                const cx = col * grid.cellWidth, cy = row * grid.cellHeight - grid.contentY;
                if (cx < right && cx + grid.cellWidth > left && cy < bottom && cy + grid.cellHeight > top)
                    take(k);
            }
        }
        win.selectedMap = next;
        // the keyboard follows the band, or Down after it would jump back to wherever the
        // cursor was before, collapsing the selection
        if (first >= 0) {
            win.anchorPath = win.pathAt(first);
            win.cursorPath = win.pathAt(last);
        }
    }
    function selectAll() {
        let next = ({});
        let first = "";
        for (let k = 0; k < folderModel.count; k++) {
            if (win.rowShown(k)) {
                const p = win.pathAt(k);
                next[p] = true;
                if (first.length === 0) first = p;
            }
        }
        win.selectedMap = next;
        if (first.length > 0 && !(win.cursorPath in next)) {
            win.cursorPath = first;
            win.anchorPath = first;
        }
    }
    function clearSelection() {
        win.selectedMap = ({});
    }
    // Mouse down on a row that is not selected selects it, alone, so a drag that follows
    // carries what the hand took. Modified presses wait for the release (clickAt).
    function pressAt(mouse, i) {
        win.closeActions?.();
        K.Kit.focusVisible = false;
        keys.forceActiveFocus();
        K.Kit.focusVisible = false;
        if (mouse.button !== Qt.LeftButton || (mouse.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)))
            return;
        if (!win.selectedMap[win.pathAt(i)])
            win.selectOnly(i);
    }
    function clickAt(mouse, i) {
        K.Kit.focusVisible = false;
        if (mouse.modifiers & Qt.ShiftModifier)
            win.selectRange(i);
        else if (mouse.modifiers & Qt.ControlModifier)
            win.toggle(i);
        else
            win.selectOnly(i);
    }
    function moveCursor(delta, extend) {
        if (folderModel.count === 0)
            return;
        const from = win.cursor < 0 ? (delta > 0 ? -1 : folderModel.count) : win.cursor;
        const want = Math.max(0, Math.min(folderModel.count - 1, from + delta));
        const dir = delta >= 0 ? 1 : -1;
        let i = win.nextShown(want, dir);   // the filter's hidden rows are still in the model
        if (i < 0)
            i = win.nextShown(want, -dir);
        if (i < 0)
            return;
        if (extend)
            win.selectRange(i);
        else
            win.selectOnly(i);
        win.currentView()?.positionViewAtIndex(i, ListView.Contain);
    }
    // the kit's focus ring on the keyboard's file: from the first key, gone at the next pointer press (K.Kit)
    readonly property bool keysShown: K.Kit.focusVisible && keys.Window.activeFocusItem === keys
    function currentView() {
        return win.pictures ? pics : win.view === "grid" ? grid : win.view === "columns" ? columnsView : list;
    }
    // Up and Down in the grid: a row of the lattice, or the nearest picture in the row above or below
    function gridStep(dir) {
        if (win.pictures)
            return win.cursor < 0 ? dir : pics.vertical(win.cursor, dir) - win.cursor;
        return dir * grid.columns;
    }
    // The mouse's back and forward buttons walk the history, as Alt+Left and Alt+Right do and as in a browser. Handlers
    // on an item under everything: a row or button that does not take these buttons lets them through to here.
    Item {
        anchors.fill: parent
        z: -1
        TapHandler { acceptedButtons: Qt.BackButton; onTapped: win.back() }
        TapHandler { acceptedButtons: Qt.ForwardButton; onTapped: win.forward() }
    }
    // One drag source for the whole window. A row or cell delegate can be destroyed while its
    // drag is still out (the folder changed under it, the window closed): Qt keeps a pointer to
    // the source item inside the drag's mime data and reads it when the target asks for the
    // files, which segfaulted the shell in QWaylandDataSource::data_source_send. This item
    // outlives every delegate, so the drag always has something alive behind it.
    Item {
        id: dragProxy
        Drag.dragType: Drag.Automatic
        Drag.supportedActions: Qt.CopyAction | Qt.MoveAction
    }
    function uriList(i) {
        const p = win.pathAt(i);
        const paths = win.selectedMap[p] ? win.selectedPaths : [p];
        // a drive's trash, at the Trash's root, is the drive's: dragged out, its whole trash went without its records
        return paths.filter(x => !win.isDriveTrash(x)).map(x => win.fileUrl(x)).join("\r\n");
    }

    // ------------------------------------------------------------------ changing things
    // Every change is a detached job (scripts/files/job.sh via Jobs): it outlives the window,
    // reports to the foot while it runs, and carries its own undo (Ctrl+Z, or the
    // Undo pill for a minute). Nothing is lost: Delete is the trash; for good only after a
    // sheet that says how many and where.
    // The row whose name is a field (F2), held by its path as the cursor is: as a row number, a file landing above it
    // moved the field to the neighbour, and the name typed renamed that one.
    property string editingFile: ""
    property string viewBeforeRename: ""
    signal focusInlineEdit()
    readonly property int editingIndex: win.editingFile.length > 0 && win.editingFile in win.rowByPath ? win.rowByPath[win.editingFile] : -1
    property var myJobs: ({})         // ids this window started
    property string undoJob: ""       // the last finished job with an undo
    property string jobLine: ""       // what just finished, for the foot
    readonly property var activeJob: Jobs.activeJobs.find(j => win.myJobs[j.id]) ?? null
    readonly property var cutMap: {   // (no Object.fromEntries in this engine)
        let m = ({});
        if (Files.clip?.op === "cut")
            for (const p of Files.clip.paths)
                m[p] = true;
        return m;
    }

    function run(op, args) {
        const id = Jobs.start(op, args);
        let m = Object.assign({}, win.myJobs);
        m[id] = true;
        win.myJobs = m;
        return id;
    }
    Connections {
        target: Jobs
        function onJobFinished(job) {
            if (!win.myJobs[job.id])
                return;
            if (job.state === "done" && job.op === "move" && job.undo?.to)
                for (const from of job.undo.to)   // where each came from -> where it went
                    Files.learnMove(from, job.dest);
            win.jobLine = Jobs.label(job);
            win.undoJob = job.undo ? job.id : "";   // a stopped or failed copy carries the undo of what it finished
            jobLineTimer.restart();
            // a trash that failed for want of a trash: offer to delete for good
            if (job.state === "failed" && job.op === "trash" && (job.error + "").startsWith("no trash")) {
                const paths = job.results.length > 0 ? [] : win.pendingTrash;
                if (paths.length > 0)
                    win.askDelete(paths, "There is no trash on this disk.");
            }
            // a Replace that stopped because the new one has no room beside the old one, kept until it is whole: ask
            const replaced = win.replacing[job.id];
            if (replaced) {
                let r = Object.assign({}, win.replacing);
                delete r[job.id];
                win.replacing = r;
                if (job.state === "failed" && (job.error + "").startsWith("not enough room to keep"))
                    win.askRoom(replaced, job.results);
            }
            if (job.state === "done" && job.op === "empty-trash" && win.inTrash)
                win.reload();
            // a new folder is named right away (the model may already show it, or not yet);
            // what was renamed, pasted or dropped into this folder is selected once it shows
            if (job.state === "done" && job.results.length > 0) {
                const here = job.results.filter(r => Files.parent(r) === win.folder);
                if (job.op === "mkdir" || job.op === "touch")
                    revealEdit.path = job.results[0];
                else if (here.length > 0 && ["rename", "renames", "compress", "extract", "copy", "move", "moveback"].includes(job.op))
                    revealEdit.select = here;
                // A compress or a copy writes the file here a piece at a time, so the model read the row
                // when it was empty, and nothing in the folder changes again while it fills: the row
                // would say 0 B for as long as this folder stays open. The job is whole now: read the
                // folder again, and leave the reveal to the read that follows (onStatusChanged).
                if (here.length > 0 && ["compress", "copy"].includes(job.op))
                    win.reload();
                else
                    win.tryRevealEdit();
            }
        }
    }
    property var pendingTrash: []
    property var replacing: ({})      // job id -> { op, dest, list } of a Replace this window started (askRoom)
    Timer { id: jobLineTimer; interval: 10000; onTriggered: win.jobLine = "" }
    // a path that should be selected and put into rename as soon as the model shows it
    QtObject {
        id: revealEdit
        property string path: ""       // select and rename
        property var select: []        // select, and scroll to the first
    }
    function tryRevealEdit() {
        if (revealEdit.select.length > 0) {
            const first = win.rowOf(revealEdit.select[0]);
            if (first >= 0) {
                const want = revealEdit.select;
                revealEdit.select = [];
                let next = ({});
                for (const q of want)
                    next[q] = true;
                win.selectedMap = next;
                win.cursorPath = win.pathAt(first);
                win.anchorPath = win.pathAt(first);
                win.currentView()?.positionViewAtIndex(first, ListView.Contain);
            }
        }
        // a new folder's name field waits while a search or the shelf is the view: it stays
        // queued rather than pulling the window out of what it is showing
        if (revealEdit.path.length === 0 || win.searching)
            return;
        const idx = win.rowOf(revealEdit.path);
        if (idx < 0)
            return;
        revealEdit.path = "";
        win.renameAt(idx);
        win.currentView()?.positionViewAtIndex(idx, ListView.Contain);
    }
    Connections {
        target: raw
        // Coalesce incremental count bursts during large-folder loads (10k+ files) so FolderListModel
        // never triggers O(N^2 log N) synchronous rebuilds or ScriptModel GC thrash while loading.
        // Always flush immediately when empty/Null (e.g., cantList folder switch) so stale rows clear at once.
        function onCountChanged() {
            if (raw.count === 0) {
                if (typeof rowsSoon.stop === "function") rowsSoon.stop();
                win.relist();
                win.pruneSelection();
                return;
            }
            if (raw.status === FolderListModel.Loading)
                return;
            rowsSoon.restart();
        }
        // a rename, a file growing: the rows are read again once the burst settles
        function onDataChanged() {
            if (raw.status === FolderListModel.Loading)
                return;
            rowsSoon.restart();
        }
        function onRowsMoved() {
            if (raw.status === FolderListModel.Loading)
                return;
            rowsSoon.restart();
        }
    }
    Timer {
        id: rowsSoon
        interval: 60
        onTriggered: {
            win.relist();
            win.pruneSelection();
            win.tryRevealEdit();
        }
    }

    // Same-as: files in this folder that are byte-for-byte another one here (same size,
    // same head and tail, then cmp over the whole of both); the newer is the copy. Found by a
    // process after the folder loads, only for folders of a reasonable size.
    property var twins: ({})   // copy path -> original name
    property var dismissed: ({})
    Process {
        id: twinProc
        command: ["nice", "-n", "19", "python3", "-I", Quickshell.shellPath("scripts/files/find-twins.py"), win.folder]
        stdout: StdioCollector {
            onStreamFinished: {
                let t = ({});
                for (const l of text.split("\n")) {
                    const f = l.split("\t");
                    if (f.length < 2) continue;
                    const orig = f[0].replace(/^\.\//, ""), copy = f[1].replace(/^\.\//, "");
                    t[win.folder + "/" + copy] = orig;
                }
                win.twins = t;
            }
        }
    }
    function offerFor(path) {
        if (win.dismissed[path])
            return null;
        // Duplicate hints live cleanly in the inspector (FilesPreview.qml) rather than floating pills in rows.
        const dest = Files.offerFor(path);
        if (dest.length > 0)
            return { "label": `→ ${Files.placeName(dest)}`, "glyph": "drive_file_move", "run": () => { win.run("move", ["keep", dest, path]); } };
        return null;
    }
    function dismissOffer(path) {
        let d = Object.assign({}, win.dismissed);
        d[path] = true;
        win.dismissed = d;
    }
    function nameTaken(name, except) {
        return name !== except && win.names[name] === true;
    }
    // "base", else "base 2", "base 3" ...; the number goes before ext ("Untitled 2.txt", not "Untitled.txt 2")
    function freeName(base, ext = "") {
        if (!win.nameTaken(base + ext, ""))
            return base + ext;
        for (let n = 2; n < 1000; n++)
            if (!win.nameTaken(`${base} ${n}${ext}`, ""))
                return `${base} ${n}${ext}`;
        return base + ext;
    }
    function renameAt(i) {
        win.closeActions?.();
        if (win.inTrash === true || i < 0 || i >= folderModel.count || !win.rowShown(i) || win.isDriveTrash(win.pathAt(i)))
            return;
        const targetPath = win.pathAt(i);
        if (targetPath.length === 0)
            return;
        if (win.searching)
            win.endSearch();
        if (win.view !== "list") {
            if (!win.viewBeforeRename)
                win.viewBeforeRename = win.view;
            win.view = "list";   // only a list row has a name field (not remembered: Ctrl+2 is still yours)
        }
        const nextIdx = win.rowOf ? win.rowOf(targetPath) : (win.rowByPath && targetPath in win.rowByPath ? win.rowByPath[targetPath] : i);
        if (nextIdx < 0) {
            win.finishInlineEdit?.();
            return;
        }
        win.selectOnly(nextIdx);
        win.editingFile = targetPath;
        if (typeof list !== "undefined" && list && list.positionViewAtIndex)
            list.positionViewAtIndex(nextIdx, ListView.Contain);
    }
    function finishInlineEdit() {
        win.editingFile = "";
        if (win.viewBeforeRename.length > 0) {
            const prev = win.viewBeforeRename;
            win.viewBeforeRename = "";
            if (win.view === "list" && prev !== "list")
                win.view = prev;
        }
        keys.forceActiveFocus();
    }
    // Preserve the original file extension when renaming with a bare stem ("Shopping.txt" -> "Groceries" => "Groceries.txt")
    function preserveExtension(oldName, newName, isDir) {
        const n = (newName ?? "").trim();
        if (isDir || n.length === 0 || n === "." || n === ".." || n.includes("/"))
            return n;
        const m = /^(.+?)(\.tar\.[^.\s]+|\.[^.\s]+)$/.exec(oldName ?? "");
        if (!m)
            return n;
        if (/^.+(\.[^.\s]+)$/.test(n))
            return n;
        const base = n.replace(/\.+$/, "");
        return base.length > 0 ? base + m[2] : n;
    }
    function rename(i, name) {
        const p = win.pathAt(i);
        if (p.length === 0)
            return;
        const oldName = p.split("/").pop();
        const finalName = win.preserveExtension ? win.preserveExtension(oldName, name, folderModel.get(i, "fileIsDir") === true) : name;
        if (finalName === oldName)
            return;
        // The selection and the cursor take the new name at once: the job's report can arrive
        // before the model lists it, and until then Delete or Ctrl+C would forward a path
        // that no longer exists.
        const dir = Files.parent(p);
        const to = (dir === "/" ? "" : dir) + "/" + finalName;
        if (win.selectedMap[p]) {
            let next = Object.assign({}, win.selectedMap);
            delete next[p];
            next[to] = true;
            win.selectedMap = next;
        }
        if (win.cursorPath === p)
            win.cursorPath = to;
        win.run("rename", [p, finalName]);
    }
    function newFolder() {
        if (win.inTrash === true)
            return;
        win.run("mkdir", [win.folder, win.freeName("New folder")]);
    }
    // an empty file, named in its row at once like a new folder (the stem selected, ".txt" kept)
    function newFile() {
        if (win.inTrash === true)
            return;
        win.run("touch", [win.folder, win.freeName("Untitled", ".txt")]);
    }
    // one .zip beside them: "name.zip" for one, "Archive.zip" for several
    function compressSelection() {
        const ps = win.selectedPaths;
        if (ps.length === 0) return;
        const name = ps.length === 1 ? ps[0].split("/").pop() + ".zip" : "Archive.zip";
        win.run("compress", [Files.parent(ps[0]), name].concat(ps));
    }
    // several selected: the panel's face renames them all (F2 on a selection of more than one)
    function renameMany() {
        win.closeActions?.();
        if (win.inTrash === true)
            return;
        const ps = win.selectedPaths.slice().sort((a, b) => win.rowOf(a) - win.rowOf(b));
        if (ps.length < 2) { win.renameAt(win.cursor); return; }
        if (!renameSheet.active)
            win.panelBefore = win.panelShown;
        renameSheet.takenNames = win.names;
        renameSheet.dirs = win.dirPaths;
        renameSheet.open(ps);
    }
    // the face is left (renamed or not): the panel goes back to what it was
    function leaveRename() {
        win.panelOpen = win.panelBefore && win.selectedPaths.length > 0;
        keys.forceActiveFocus();
    }
    // Space: the panel for any selection; again, it closes
    function togglePanel() {   // the third column (renaming many keeps the docked panel until it closes)
        if (renameSheet.active) renameSheet.close();
        else win.previewToggled = !win.previewToggled;
    }
    // for scripted checks (the test display): the sheet's fields and its Rename, as the keys would
    function presetRename(m, a, b) { renameSheet.preset(m, a, b); }
    function applyRenameSheet() { renameSheet.go(); }
    function renamePlan() { return JSON.stringify(renameSheet.plan.map(r => [r.old, r.name, r.bad])); }
    // ---- order, grouping, filter (the view bar, kit v0)
    // Newest first, largest first, A to Z are each field's first order; Reverse turns it. Date modified newest first
    // groups into days unless Group by says otherwise (groupMode "" is that default; "none", "date", "kind" are chosen).
    property string groupMode: ""
    property var fKinds: []          // kinds ticked in the filter (the people's names: Pictures, Documents ...)
    property string fWhen: ""        // "" | "today" | "week" | "month" | "year"
    property string fSize: ""        // "" | "small" | "mid" | "big"
    property bool filterOpen: false  // the filter's fields are showing
    readonly property bool filterActive: win.fKinds.length > 0 || win.fWhen !== "" || win.fSize !== ""
    onSortFieldChanged: win.relist()
    onSortReversedChanged: win.relist()
    onGroupModeChanged: win.relist()
    onFKindsChanged: win.relist()
    onFWhenChanged: win.relist()
    onFSizeChanged: win.relist()
    // what a filter that leaves nothing says: "No pictures changed in the last 7 days here."
    readonly property string filterSaid: {
        const kinds = win.fKinds.map(k => k.toLowerCase());
        const what = kinds.length === 0 ? "files" : kinds.length === 1 ? kinds[0] : kinds.slice(0, -1).join(", ") + " or " + kinds[kinds.length - 1];
        const when = ({ "today": " changed today", "week": " changed in the last 7 days", "month": " changed in the last 30 days", "year": " changed this year" })[win.fWhen] ?? "";
        const size = ({ "small": " under 1 MB", "mid": " of 1 to 100 MB", "big": " over 100 MB" })[win.fSize] ?? "";
        return `No ${what}${size}${when} here.`;
    }
    function clearFilter() { win.fKinds = []; win.fWhen = ""; win.fSize = ""; }
    readonly property var kindOrder: ["Folders", "Pictures", "Documents", "Music", "Videos", "Archives", "Code", "Other"]
    readonly property var _kindRank: ({ "Folders": 0, "Pictures": 1, "Documents": 2, "Music": 3, "Videos": 4, "Archives": 5, "Code": 6, "Other": 7 })
    function kindGroup(k) {
        switch (k) {
        case "image": return "Pictures";
        case "doc": case "pdf": case "text": return "Documents";
        case "audio": return "Music";
        case "video": return "Videos";
        case "archive": return "Archives";
        case "code": return "Code";
        }
        return "Other";
    }
    function passesFilter(row, preSince) {
        if (win.fKinds.length > 0 && !win.fKinds.includes(row.kind))
            return false;
        if (win.fWhen !== "") {
            let since = preSince;
            if (since === undefined) {
                const now = new Date(), day = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
                since = ({ "today": day, "week": day - 6 * 86400000, "month": day - 29 * 86400000, "year": new Date(now.getFullYear(), 0, 1).getTime() })[win.fWhen];
            }
            if (row.mtime < since)
                return false;
        }
        if (win.fSize !== "") {   // a folder has no size to speak of
            if (row.fileIsDir)
                return false;
            const mb = row.fileSize / 1000000;
            if (win.fSize === "small" ? mb >= 1 : win.fSize === "mid" ? (mb < 1 || mb > 100) : mb <= 100)
                return false;
        }
        return true;
    }
    readonly property string grouped: win.groupMode === "" ? (win.sortField === FolderListModel.Time && !win.sortReversed ? "date" : "") : win.groupMode === "none" ? "" : win.groupMode
    readonly property bool daySections: win.grouped === "date"
    // the first order of a field is the one the model gave: A to Z, newest, largest
    function compareRows(a, b) {
        const sign = win.sortReversed ? -1 : 1;
        const byName = (x, y) => (x.fileName + "").localeCompare(y.fileName + "");
        let r = 0;
        if (win.grouped === "kind") {
            // the groups in the people's order; sorted by Kind, in the order's direction
            r = win.sortField === FolderListModel.Type ? sign * a.kind.localeCompare(b.kind)
                : ((a.kindRank ?? win.kindOrder.indexOf(a.kind)) - (b.kindRank ?? win.kindOrder.indexOf(b.kind)));
            if (r !== 0) return r;
        } else if (win.grouped === "date") {
            const da = a.dayKey !== undefined ? a.dayKey : new Date(a.mtime).setHours(0, 0, 0, 0);
            const db = b.dayKey !== undefined ? b.dayKey : new Date(b.mtime).setHours(0, 0, 0, 0);
            r = (db - da) * (win.sortField === FolderListModel.Time ? sign : 1);
            if (r !== 0) return r;
        } else if (win.sortField !== FolderListModel.Type && a.fileIsDir !== b.fileIsDir) {
            return a.fileIsDir ? -1 : 1;   // folders first, as the model had them
        }
        switch (win.sortField) {
        case FolderListModel.Time: r = sign * (b.mtime - a.mtime); break;
        case FolderListModel.Size: r = sign * (b.fileSize - a.fileSize); break;
        case FolderListModel.Type: r = sign * a.kind.localeCompare(b.kind); break;
        default: r = sign * byName(a, b);
        }
        return r !== 0 ? r : byName(a, b);
    }
    // the order, as a menu: a field picked again turns its direction
    function sortBy(field) {
        win.editingFile = "";   // the rows are about to move under the field
        if (win.sortField === field) win.sortReversed = !win.sortReversed;
        else { win.sortField = field; win.sortReversed = false; }
    }
    function sortTo(field) {   // the menu's Sort by: a new field starts at its first order
        win.editingFile = "";
        if (win.sortField !== field) { win.sortField = field; win.sortReversed = false; }
    }
    readonly property string orderWord: {
        const r = win.sortReversed;
        switch (win.sortField) {
        case FolderListModel.Time: return r ? "Oldest first" : "Newest first";
        case FolderListModel.Size: return r ? "Smallest first" : "Largest first";
        }
        return r ? "Z to A" : "A to Z";
    }
    readonly property var orderWords: win.sortField === FolderListModel.Time ? ["Newest first", "Oldest first"]
        : win.sortField === FolderListModel.Size ? ["Largest first", "Smallest first"] : ["A to Z", "Z to A"]
    readonly property var viewWords: ["List", "Grid", "Gallery", "Columns"]
    readonly property var viewKeys: ["list", "grid", "gallery", "columns"]
    // the order button's menu: Sort by, Order (worded for the field), Group by, then what is the page's own
    readonly property var orderItems: [
        { "heading": true, "label": "Sort by" },
        { "label": "Name", "checked": win.sortField === FolderListModel.Name, "run": () => win.sortTo(FolderListModel.Name) },
        { "label": "Kind", "checked": win.sortField === FolderListModel.Type, "run": () => win.sortTo(FolderListModel.Type) },
        { "label": "Date modified", "checked": win.sortField === FolderListModel.Time, "run": () => win.sortTo(FolderListModel.Time) },
        { "label": "Size", "checked": win.sortField === FolderListModel.Size, "run": () => win.sortTo(FolderListModel.Size) },
        { "rule": true },
        { "heading": true, "label": "Order" },
        { "label": win.orderWords[0], "checked": !win.sortReversed, "run": () => { win.editingFile = ""; win.sortReversed = false; } },
        { "label": win.orderWords[1], "checked": win.sortReversed, "run": () => { win.editingFile = ""; win.sortReversed = true; } },
        { "rule": true },
        { "heading": true, "label": "Group by" },
        { "label": "None", "checked": win.grouped === "", "run": () => win.groupMode = "none" },
        { "label": "Date", "checked": win.grouped === "date", "run": () => win.groupMode = "date" },
        { "label": "Kind", "checked": win.grouped === "kind", "run": () => win.groupMode = "kind" },
        { "rule": true },
        { "label": "Show hidden files", "detail": "Ctrl+H", "checked": win.showHidden, "run": () => win.showHidden = !win.showHidden }]
    readonly property var kindItems: win.kindOrder.map(k => ({ "label": k, "checked": win.fKinds.includes(k), "detail": String(folderModel.kindCounts[k] ?? 0), "keepOpen": true,
        "run": () => { win.fKinds = win.fKinds.includes(k) ? win.fKinds.filter(x => x !== k) : win.fKinds.concat([k]); } }))
        .concat([{ "rule": true }, { "label": "Any kind", "run": () => win.fKinds = [] }])
    readonly property var whenChoices: [["", "Any time"], ["today", "Today"], ["week", "Last 7 days"], ["month", "Last 30 days"], ["year", "This year"]]
    readonly property var sizeChoices: [["", "Any"], ["small", "Under 1 MB"], ["mid", "1 to 100 MB"], ["big", "Over 100 MB"]]
    // A heading over each section's first row (a day, or a kind); folders sit among the files by their date in days.
    // Any other order has no sections and its rows say today's time, this week's day, or the date.
    function groupOf(i) {
        return win.grouped === "kind" ? folderModel.get(i, "kind") : Voice.day(folderModel.get(i, "fileModified"));
    }
    function headingAt(i) {
        const prev = win.nextShown(i - 1, -1);
        const g = win.groupOf(i);
        return g !== undefined && (prev < 0 || win.groupOf(prev) !== g) ? g : "";
    }
    // a run of selected rows is one wash: a row joins the shown row beside it when both are
    // selected and no heading falls between them
    function joinedTo(i, dir) {
        if (win.selectedMap[win.pathAt(i)] !== true)
            return false;
        const n = win.nextShown(i + dir, dir);
        if (n < 0 || win.selectedMap[win.pathAt(n)] !== true)
            return false;
        return win.grouped === "" || win.headingAt(dir > 0 ? n : i) === "";
    }
    // a picture shows itself in its row, when Qt can read it
    function pictureFor(path, isDir) {
        return !isDir && /\.(jpe?g|png|webp|gif|bmp)$/i.test(path) ? win.fileUrl(path) : "";
    }
    // One line of the actions menu, the space between its lines, and its width: the menu's height is counted from
    // these and the number of actions, never asked of the popup (its Repeater fills a frame after the model is set,
    // so the size it reports there is the last menu's) and never guessed (an empty folder's six actions are 221 px,
    // more than the 160 the ground kept for them, and the last lines fell off the window's bottom).
    readonly property int actionWidth: 236
    readonly property int actionLine: 34
    readonly property int actionGap: 1
    function closeActions() {
        if (actions.opened)
            actions.close();
    }
    function repositionActions() {
        const edge = 8;
        let h = 2 * actions.padding;
        for (let i = 0; i < actions.model.length; i++) {
            h += actions.model[i]?.rule ? 9 : win.actionLine;
            if (i > 0) h += win.actionGap;
        }
        const popW = actions.rowWidth + 2 * actions.padding;
        const popH = Math.min(h, Math.max(120, body.height - 2 * edge));
        actions.x = Math.max(edge, Math.min(actions.anchorX, body.width - popW - edge));
        actions.y = Math.max(edge, Math.min(actions.anchorY, body.height - popH - edge));
    }
    function openMoreActions(primary, extra) {
        const back = [{ "id": "back", "label": "Back", "glyph": "arrow_back", "keepOpen": true, "run": () => { actions.model = primary; win.repositionActions(); } }, { "rule": true }];
        actions.model = back.concat(extra);
        win.repositionActions();
    }
    // where the actions menu opens: from a point in the body, whole inside the window, 8 px from its edges. A menu
    // taller than the window keeps its head on screen rather than going off the top.
    function openActionsAt(px, py) {
        if (actions.model.length === 0)
            return;
        actions.anchorX = px;
        actions.anchorY = py;
        win.repositionActions();
        actions.open();
    }
    function openMenuAt(item, model) {
        actions.targetPath = "";
        actions.model = model;
        const p = item.mapToItem(body, 0, item.height + 6);
        win.openActionsAt(p.x, p.y);
    }
    readonly property string trashDir: Files.trashDir
    // The trash a path is in: the home one, or one gio made on another drive (<top>/.Trash-UID/files or
    // <top>/.Trash/UID/files), which the home one's root lists under the drive's name; "" for none.
    function trashOf(p) {
        if (p === win.trashDir || p.startsWith(win.trashDir + "/"))
            return win.trashDir;
        return /^(.*\/\.Trash(?:-\d+|\/\d+)\/files)(\/|$)/.exec(p)?.[1] ?? "";
    }
    readonly property string trashRoot: win.trashOf(win.folder)
    function isDriveTrash(p) {
        return win.folder === win.trashDir && Files.driveTrashes.some(t => t.path === p);
    }
    // Every folder inside the trash is in the trash: an exact match on the root offered
    // "Move to the trash" for items already there, which nested them instead of restoring.
    readonly property bool inTrash: win.trashRoot.length > 0
    readonly property bool atTrashRoot: win.inTrash && win.folder === win.trashRoot
    function trashSelection() {
        win.closeActions?.();
        if (win.selectedPaths.length === 0)
            return;
        if (win.inTrash) {   // already in the trash: the only way out is for good
            win.deleteSelection();
            return;
        }
        win.pendingTrash = win.selectedPaths.slice();
        win.run("trash", win.selectedPaths);
        win.clearSelection();
        win.cursorPath = "";
    }
    // In the Trash: put the selection back where it came from. Only at its root - the record
    // to restore is named after a direct child of Trash/files. The home trash's by name, a drive's by its path there;
    // a drive's own trash, listed at the home one's root, is not a thing to put back.
    function restoreSelection() {
        win.closeActions?.();
        const items = win.selectedPaths.filter(q => Files.parent(q) === win.folder);
        if (items.length === 0 || !win.atTrashRoot)
            return;
        win.run("restore", win.folder === win.trashDir ? items.map(q => q.split("/").pop()) : items);
        win.clearSelection();
        win.cursorPath = "";
    }
    function emptyTrash() {
        win.closeActions?.();
        if (!win.atTrashRoot)
            return;
        const targetRoot = win.trashRoot;
        if (targetRoot.length === 0)
            return;
        sheet.title = "Empty Trash?";
        sheet.lines = ["Everything in this trash will be deleted for good."];
        sheet.buttons = [
            { "label": "Empty Trash", "tone": "error", "run": () => { win.run("empty-trash", [targetRoot]); win.clearSelection(); } },
            { "label": "Keep", "run": () => {} }
        ];
        sheet.open();
    }
    function askDelete(paths, why, onConfirmed) {
        sheet.title = `Delete ${paths.length === 1 ? Files.placeName(paths[0]) : Voice.count(paths.length, "item")} for good?`;
        sheet.lines = [why || "This cannot be undone."];
        sheet.buttons = [
            { "label": "Delete", "tone": "error", "run": () => { win.run("delete", paths); win.clearSelection(); if (onConfirmed) onConfirmed(); } },
            { "label": "Keep", "run": () => {} }
        ];
        sheet.open();
    }
    // Replace for good what the Replace did not get to: the one with no room for both goes before the new one comes, the
    // rest keep their old ones in the trash where there is room
    function askRoom(r, made) {
        const rest = r.list.filter(x => !made.includes(`${r.dest}/${x.split("/").pop()}`));
        sheet.title = "Not enough room to keep the old copy";
        sheet.lines = ["Replace it for good?"];
        sheet.buttons = [
            { "label": "Replace", "tone": "error", "run": () => win.run(r.op, ["replace-for-good", r.dest].concat(rest)) },
            { "label": "Cancel", "run": () => {} }
        ];
        sheet.open();
    }
    function deleteSelection() {
        win.closeActions?.();
        const paths = win.selectedPaths.filter(q => !win.isDriveTrash(q) && (!win.rowByPath || q in win.rowByPath));
        if (paths.length > 0)
            win.askDelete(paths, "");
    }
    // A file:// URL another application can read back: percent-encoded segment by segment,
    // because a name may hold a space or a '%'.
    function fileUrl(path) {
        return "file://" + path.split("/").map(encodeURIComponent).join("/");
    }
    // And back. A name with a literal '%' is not valid encoding and decodeURIComponent throws
    // on it, which killed the whole paste without a word.
    function decodePath(url) {
        try {
            return decodeURIComponent(url);
        } catch (e) {
            return url;
        }
    }
    function copySelection(cutting) {
        const paths = win.selectedPaths.filter(q => !win.isDriveTrash(q));   // a drive's trash is not cut or copied, as in uriList
        if (paths.length === 0)
            return;
        Files.clip = { "op": cutting ? "cut" : "copy", "paths": paths, "at": Date.now() };
        // A cut goes out as x-special/gnome-copied-files, whose first line is the verb:
        // text/uri-list carries none, so another file manager pasted our cut as a copy.
        const urls = paths.map(x => win.fileUrl(x));
        const body = cutting ? ["cut"].concat(urls).join("\n") : urls.join("\r\n");
        const type = cutting ? "x-special/gnome-copied-files" : "text/uri-list";
        Quickshell.execDetached(["bash", "-c", `printf '%s' '${StringUtils.shellSingleQuoteEscape(body)}' | wl-copy --type ${type}`]);
        win.reason = `${cutting ? "Cut" : "Copied"} ${Voice.count(paths.length, "item")}`;
        reasonTimer.restart();
    }
    // Paste, or a drop: into a folder (this one, a folder row, a place), with the collisions
    // asked about once. Names already there are checked on disk when the target is not the
    // folder shown.
    function bring(op, paths, target, fromClip) {
        const dest = target ?? win.folder;
        const list = paths.filter(x => !(Files.parent(x) === dest && op === "move") && x !== dest && !dest.startsWith(x + "/"));
        if (list.length === 0) {
            // a folder into itself or one of its own: a copy said nothing, and a move said "Already here"
            const inside = paths.some(x => x === dest || dest.startsWith(x + "/"));
            if (op === "move")   // a cut pasted where it already is: the rows would stay faint
                Files.clip = null;
            if (op === "move" || inside) {
                win.reason = inside ? "A folder can't go inside itself" : "Already here";
                reasonTimer.restart();
            }
            return;
        }
        if (dest !== win.folder) {
            clashProbe.op = op; clashProbe.dest = dest; clashProbe.list = list; clashProbe.fromClip = fromClip === true;
            clashProbe.running = true;
            return;
        }
        win.bringChecked(op, list, dest, list.filter(x => win.nameTaken(x.split("/").pop(), "")), fromClip === true);
    }
    Process {
        id: clashProbe
        property string op: ""
        property string dest: ""
        property var list: []
        property bool fromClip: false
        command: ["bash", "-c", `d='${StringUtils.shellSingleQuoteEscape(clashProbe.dest)}'; for f in ${clashProbe.list.map(x => `'${StringUtils.shellSingleQuoteEscape(x)}'`).join(" ")}; do [ -e "$d/$(basename -- "$f")" ] && printf '%s\n' "$f"; done; true`]
        stdout: StdioCollector {
            onStreamFinished: win.bringChecked(clashProbe.op, clashProbe.list, clashProbe.dest, text.split("\n").filter(x => x.length > 0), clashProbe.fromClip)
        }
    }
    function bringChecked(op, list, dest, clashes, fromClip) {
        const go = policy => {
            const id = win.run(op, [policy, dest].concat(list));
            if (policy === "replace") {
                let r = Object.assign({}, win.replacing);
                r[id] = { "op": op, "dest": dest, "list": list };
                win.replacing = r;
            }
            if (op === "move")
                Files.clip = null;
            // a cut is pasted once, as in GNOME Files: left on the clipboard, a second paste moved files already gone
            if (op === "move" && fromClip)
                Quickshell.execDetached(["wl-copy", "--clear"]);
        };
        if (clashes.length === 0 || (op === "copy" && clashes.every(x => Files.parent(x) === dest))) {
            go("keep");
            return;
        }
        sheet.title = `${Voice.count(clashes.length, "item")} already here`;
        sheet.lines = clashes.slice(0, 6).map(x => x.split("/").pop()).concat(clashes.length > 6 ? [`and ${clashes.length - 6} more`] : []);
        sheet.buttons = [
            { "label": "Replace", "tone": "error", "run": () => go("replace") },
            { "label": "Keep both", "run": () => go("keep") },
            { "label": "Skip", "run": () => go("skip") }
        ];
        sheet.open();
    }
    // The clipboard decides: the last copy wins, made in this window, another or another app. Pinax's own copy only
    // stands in for it in the moment its wl-copy may not have taken the clipboard yet.
    function paste() {
        if (win.inTrash === true)
            return;
        if (!clipboardProbe.running)
            clipboardProbe.running = true;
    }
    function sameFiles(a, b) {
        return a.length === b.length && a.every((x, i) => x === b[i]);
    }
    Process {
        id: clipboardProbe
        // x-special/gnome-copied-files first: its first line says "cut" or "copy", which is
        // how every other file manager tells them apart. text/uri-list has no verb: a copy.
        command: ["bash", "-c", "t=$(wl-paste --list-types 2>/dev/null); case \"$t\" in *x-special/gnome-copied-files*) wl-paste -t x-special/gnome-copied-files 2>/dev/null;; *text/uri-list*) wl-paste -t text/uri-list 2>/dev/null;; esac; true"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.split(/\r?\n/).map(l => l.trim());
                const op = lines[0] === "cut" ? "move" : "copy";
                const paths = lines.filter(l => l.startsWith("file://")).map(u => FileUtils.trimFileProtocol(win.decodePath(u)));
                const own = Files.clip;
                if (paths.length > 0) {
                    // another copy came since Pinax's: its cut rows are not cut any more
                    if (own && !win.sameFiles(own.paths, paths))
                        Files.clip = null;
                    win.bring(op, paths, undefined, true);
                } else if (own && own.paths.length > 0 && Date.now() - own.at < 1500) {
                    win.bring(own.op === "cut" ? "move" : "copy", own.paths, undefined, true);
                } else {
                    Files.clip = null;
                    win.reason = "Nothing to paste";
                    reasonTimer.restart();
                }
            }
        }
    }
    // a drop from another window or app, into `dest`: Files' own drag moves, others copy;
    // Ctrl forces a copy, Shift a move
    function dropIn(urls, modifiers, internal, dest) {
        const paths = urls.map(u => FileUtils.trimFileProtocol(win.decodePath(u.toString()))).filter(x => x.length > 0);
        if (paths.length === 0)
            return;
        // the Trash, a folder in it or a drive's trash: a drop there is a trash, so the record Put back needs is written
        // (as a move into the folder it would come back with that folder, or not at all); what is in a trash stays
        if (win.trashOf(dest).length > 0) {
            const out = paths.filter(x => win.trashOf(x).length === 0);
            if (out.length > 0) {
                win.pendingTrash = out;
                win.run("trash", out);
            }
            return;
        }
        const op = (modifiers & Qt.ControlModifier) ? "copy" : (modifiers & Qt.ShiftModifier) ? "move" : (internal ? "move" : "copy");
        win.bring(op, paths, dest);
    }
    function undo() {
        if (win.undoJob.length === 0)
            return;
        const id = Jobs.undo(win.undoJob);
        win.undoJob = "";
        win.jobLine = "";
        if (id) {
            let m = Object.assign({}, win.myJobs);
            m[id] = true;
            win.myJobs = m;
        }
    }
    // Send to: the places a file can go from here - the phone when it is paired and on the
    // network, the shelf, a Claude session. Real targets only; none shown that would fail.
    function sendTo() {
        const paths = win.selectedPaths.slice();
        if (paths.length === 0)
            return;
        const what = paths.length === 1 ? paths[0].split("/").pop() : Voice.count(paths.length, "item");
        let list = [];
        if (PhoneLink.paired)
            list.push({ "id": "phone", "label": `${PhoneLink.phoneName} · on the network`, "glyph": "smartphone", "run": () => PhoneLink.send(paths) });
        list.push({ "id": "shelf", "label": "The shelf · carry it anywhere", "glyph": "stacks", "run": () => { DropShelf.addItems(paths.map(p => win.fileUrl(p))); win.notice?.("Parked on the shelf"); } });
        list.push({ "id": "claude", "label": "Praxis · a new session here", "glyph": "smart_toy", "run": () => Recents.launch(win.folder, `Look at ${paths.join(", ")}. What is this, and what should I do about it?`) });
        sheet.title = `Send ${what} to`;
        sheet.lines = [];
        sheet.buttons = [];
        sheet.rows = list;
        sheet.safe = -1;
        sheet.open();
    }
    function stopJob() {
        if (win.activeJob)
            Jobs.cancel(win.activeJob.id);
    }
    // Mounting and unmounting are fire-and-forget; only the notch heard them fail, far from
    // the rail that was clicked. The folder an eject stepped off is still there to go back to.
    property string ejectedFrom: ""
    // The drive an eject waits on: "Ejecting USB 14G" stays until it is done (a stick writes out what it holds first,
    // a minute after a big copy) and then says it is safe to pull out. It used to go after 8 s with nothing after it.
    property string ejecting: ""
    Connections {
        target: Devices
        function onUnmounted(dev) {
            if (dev.path !== win.ejecting)
                return;
            win.ejecting = "";
            win.reason = dev.usb ? `${Devices.nameFor(dev)} is safe to pull out` : `${Devices.nameFor(dev)} is unmounted`;
            reasonTimer.restart();
        }
        function onFailed(what) {
            win.ejecting = "";
            win.reason = `Can't: ${what}`;
            reasonTimer.restart();
            if (win.ejectedFrom.length > 0) {
                win.go(win.ejectedFrom);
                win.ejectedFrom = "";
            }
        }
        function onRemoved(dev) {
            if (dev.mountpoint === win.ejectedFrom)
                win.ejectedFrom = "";
        }
    }
    // Nothing could open the file: xdg-open is detached, so the reason is Things' to find
    // and this window's to say - otherwise a double-click looks like it never registered.
    Connections {
        target: Things
        function onOpenFailed(path, why) {
            win.reason = why;
            reasonTimer.restart();
        }
    }
    // The keys, by name: for `files act <name>` (a bind, a script, a test).
    function perform(name) {
        switch (name) {
        case "newFolder": win.newFolder(); break;
        case "rename": win.renameAt(win.cursor); break;
        case "trash": win.trashSelection(); break;
        case "delete": win.deleteSelection(); break;
        case "copy": win.copySelection(false); break;
        case "cut": win.copySelection(true); break;
        case "paste": win.paste(); break;
        case "undo": win.undo(); break;
        case "stop": win.stopJob(); break;
        case "selectAll": win.selectAll(); break;
        case "up": win.up(); break;
        case "back": win.back(); break;
        case "preview": win.togglePanel(); break;
        case "hidden": win.showHidden = !win.showHidden; break;
        case "largeold": win.showLargeOld(); break;
        case "recent": win.showRecent(); break;
        case "sendto": win.sendTo(); break;
        case "forgetHabits": Files.forgetHabits(); break;
        }
    }

    // ------------------------------------------------------------------ actions
    function openFile(path) {
        if (!path || path.length === 0)
            return;
        if (Things.kindOf(path) === "archive" && !Things.hasCustomUserHandler(path, "archive")) {
            if (win.searching || Files.parent(path) !== win.folder) {
                win.show(Files.parent(path), path, "");
                return;
            }
            const idx = win.rowOf(path);
            if (idx >= 0 && win.previewPath !== path)
                win.selectOnly(idx);
            const peeking = (win.previewOpen || inlineColPreview.visible) && win.previewPath === path;
            if (peeking)
                win.run("extract", [path]);
            else
                win.previewToggled = true;
            return;
        }
        Things.open(path);
    }
    function focusSearch() {
        headerBox.compactSearchOpen = true;
        Qt.callLater(() => search.focusField());
    }
    function openIndex(i) {
        if (i < 0 || i >= folderModel.count)
            return;
        if (folderModel.get(i, "fileIsDir"))
            win.go(folderModel.get(i, "filePath"));
        else if (win.forPick && Files.picking !== null) {
            // picking: a file opened is a file chosen; Enter on one of several selected files chooses them all,
            // as Choose does (it sent only the file under the cursor, so four files picked for an upload became one)
            const path = folderModel.get(i, "filePath");
            if (!Files.picking.dir)
                win.pickDone(win.selectedPaths.length > 1 && win.selectedPaths.includes(path) ? win.pickPaths : [path]);
        }
        else
            win.openFile(folderModel.get(i, "filePath"));
    }
    // a window opened for a pick closes when the pick is done
    property bool forPick: false
    // What Choose sends: the selection, or the hit the search cursor is on. Searching is the
    // normal way to find a file in a picker, and a hit never joins the selection.
    // Picking a folder: the selected folders, else the folder shown.
    readonly property var pickPaths: Files.picking?.dir === true
        ? (win.selectedPaths.filter(p => win.dirPaths[p] === true).length > 0 ? win.selectedPaths.filter(p => win.dirPaths[p] === true) : [win.folder])
        : win.selectedPaths.length > 0 ? win.selectedPaths
        : (win.searching && win.searchCursor >= 0 && win.hits[win.searchCursor] ? [win.hits[win.searchCursor].path] : [])
    function pickDone(paths) {
        Files.pickDone(paths);
        if (win.forPick)
            win.visible = false;
    }
    function openSelection() {
        if (win.cursor >= 0)
            win.openIndex(win.cursor);
    }
    function terminalHere() {
        win.terminalAt(win.folder);
    }
    // The terminal chosen in Settings > Default apps (apps.terminal, run as Recents runs it), started in the folder:
    // terminals open where they are started, and "foot -D" opened foot whatever was chosen.
    function terminalAt(path) {
        Quickshell.execDetached(["bash", "-c",
            'cd -- "$1" || exit 1; command -v "${0%% *}" >/dev/null || { notify-send -a Tacit "No terminal" "Nothing was opened: $0 is missing."; exit 1; }; exec $0',
            Config.options.apps.terminal, path]);
    }
    function copyPaths() {
        const paths = win.selectedPaths.length > 0 ? win.selectedPaths : [win.folder];
        Things.copyPath(paths.join("\n"));
        win.reason = `Copied ${paths.length === 1 ? "the path" : paths.length + " paths"}`;
        reasonTimer.restart();
    }
    function jump(ch) {
        win.jumpBuffer += ch.toLowerCase();
        jumpTimer.restart();
        const start = win.jumpBuffer.length === 1 ? win.cursor + 1 : 0;
        for (let k = 0; k < folderModel.count; k++) {
            const i = (start + k) % folderModel.count;
            if (win.rowShown(i) && (folderModel.get(i, "fileName") + "").toLowerCase().startsWith(win.jumpBuffer)) {
                win.selectOnly(i);
                win.currentView()?.positionViewAtIndex(i, ListView.Contain);
                return;
            }
        }
    }
    function showActions(i, x, y) {
        const p = win.pathAt(i);
        if (p.length === 0)
            return;
        if (!win.selectedMap[p])
            win.selectOnly(i);
        actions.targetPath = p;
        // a right-click inside a multi-selection acts on all of it, as the column beside it does
        actions.model = win.selectedPaths.length > 1 ? win.selectionActions : win.actionsFor(i);
        const pos = body.mapFromItem(null, x, y);
        win.openActionsAt(pos.x, pos.y);
    }

    // Shared Tacit window ground (eliminates synchronous startup disk read)
    readonly property color termBase: Tacit.windowGround

    // ------------------------------------------------------------------ body (3-Plane Stratum Architecture)
    S.MaterialWindow {
        id: body
        anchors.fill: parent
        readonly property color color: ColorUtils.transparentize(win.termBase, Appearance.solid ? 0 : Tacit.windowSeeThrough)
        readonly property real targetRailWidth: win.railCompact ? S.DS.railFoldedW : S.DS.railExpandedW
        readonly property bool railMoving: Math.abs(railWidth - targetRailWidth) > 0.5
        railWidth: targetRailWidth
        Behavior on railWidth {
            NumberAnimation {
                duration: S.DS.dur(280)
                easing.type: Easing.OutCubic
            }
        }
        readonly property real targetInspectorW: (win.previewOpen || renameSheet.active) ? (win.width < 780 ? 228 : win.width < 920 ? 256 : 296) : 0
        property real _lastInspectorW: 296
        readonly property real latchedInspectorW: targetInspectorW > 0 ? targetInspectorW : _lastInspectorW
        onTargetInspectorWChanged: if (targetInspectorW > 0) _lastInspectorW = targetInspectorW
        inspectorWidth: targetInspectorW
        Behavior on inspectorWidth {
            NumberAnimation {
                duration: S.DS.dur(280)
                easing.type: Easing.OutCubic
            }
        }
        radius: 0

        FocusScope {
            id: keys
            anchors.fill: parent
            focus: true

            Keys.onPressed: event => {
                K.Kit.focusVisible = true;
                if (actions.opened === true) {
                    if (event.key === Qt.Key_Escape) {
                        win.closeActions?.();
                        event.accepted = true;
                        return;
                    }
                    win.closeActions?.();
                }
                if (win.editingIndex >= 0) {
                    if (event.key === Qt.Key_Escape) {
                        win.finishInlineEdit();
                        event.accepted = true;
                    }
                    return;
                }
                const ctrl = event.modifiers & Qt.ControlModifier;
                const shift = event.modifiers & Qt.ShiftModifier;
                const alt = event.modifiers & Qt.AltModifier;
                if (ctrl && event.key === Qt.Key_W) { win.visible = false; event.accepted = true; return; }
                if (ctrl && event.key === Qt.Key_L) { win.editingPath = true; event.accepted = true; return; }
                if (ctrl && event.key === Qt.Key_B) { Files.setRailPref(win.railCompact ? "full" : "compact"); event.accepted = true; return; }
                if (ctrl && event.key === Qt.Key_Period) { win.stopJob(); event.accepted = true; return; }
                if (ctrl && event.key === Qt.Key_Z) { win.undo(); event.accepted = true; return; }
                if (win.searching) {
                    if (alt && event.key === Qt.Key_Left) { win.back(); event.accepted = true; return; }
                    if (ctrl && event.key === Qt.Key_C) { if (win.searchCursor >= 0) win.copyHit(win.searchCursor, false); event.accepted = true; return; }
                    if (ctrl && event.key === Qt.Key_X) { if (win.searchCursor >= 0) win.copyHit(win.searchCursor, true); event.accepted = true; return; }
                    if (event.key === Qt.Key_Delete) { if (win.searchCursor >= 0) { if (shift) win.deleteHit(win.searchCursor); else win.trashHit(win.searchCursor); } event.accepted = true; return; }
                    switch (event.key) {
                    case Qt.Key_Escape: win.endSearch(); event.accepted = true; return;
                    case Qt.Key_Down: win.searchCursor = Math.min(win.hits.length - 1, win.searchCursor + 1); hitList.positionViewAtIndex(win.searchCursor, ListView.Contain); event.accepted = true; return;
                    case Qt.Key_Up: win.searchCursor = Math.max(0, win.searchCursor - 1); hitList.positionViewAtIndex(win.searchCursor, ListView.Contain); event.accepted = true; return;
                    case Qt.Key_Return: case Qt.Key_Enter: win.openHit(win.searchCursor); event.accepted = true; return;
                    case Qt.Key_Space: win.revealHit(win.searchCursor); event.accepted = true; return;
                    }
                    if (ctrl && event.key === Qt.Key_F) { win.focusSearch(); event.accepted = true; }
                    return;
                }
                if (ctrl && shift && event.key === Qt.Key_C) { win.copyPaths(); event.accepted = true; return; }
                if (ctrl && shift && event.key === Qt.Key_T) { win.terminalHere(); event.accepted = true; return; }
                if (ctrl && shift && event.key === Qt.Key_F) {
                    if (win.query.trim().length > 0) win.deepSearch(win.query);
                    else win.focusSearch();
                    event.accepted = true; return;
                }
                if (ctrl && event.key === Qt.Key_F) { win.focusSearch(); event.accepted = true; return; }
                if (ctrl && event.key === Qt.Key_H) { win.showHidden = !win.showHidden; event.accepted = true; return; }
                if (ctrl && event.key === Qt.Key_A) { win.selectAll(); event.accepted = true; return; }
                if (ctrl && shift && event.key === Qt.Key_N) { win.newFolder(); event.accepted = true; return; }
                if (ctrl && shift && event.key === Qt.Key_S) { win.sendTo(); event.accepted = true; return; }
                if (ctrl && event.key === Qt.Key_C) { win.copySelection(false); event.accepted = true; return; }
                if (ctrl && event.key === Qt.Key_X) { win.copySelection(true); event.accepted = true; return; }
                if (ctrl && event.key === Qt.Key_V) { win.paste(); event.accepted = true; return; }
                if (event.key === Qt.Key_F2) { if (win.selectedPaths.length > 1) win.renameMany(); else win.renameAt(win.cursor); event.accepted = true; return; }
                if (event.key === Qt.Key_Delete) { if (shift) win.deleteSelection(); else win.trashSelection(); event.accepted = true; return; }
                if (ctrl && event.key === Qt.Key_1) { win.setView("list"); event.accepted = true; return; }
                if (ctrl && event.key === Qt.Key_2) { win.setView("grid"); event.accepted = true; return; }
                if (ctrl && event.key === Qt.Key_3) { win.setView("gallery"); event.accepted = true; return; }
                if (ctrl && event.key === Qt.Key_4) { win.setView("columns"); event.accepted = true; return; }
                if (ctrl && (event.key === Qt.Key_Equal || event.key === Qt.Key_Plus)) { win.zoomGrid(1); event.accepted = true; return; }
                if (ctrl && event.key === Qt.Key_Minus) { win.zoomGrid(-1); event.accepted = true; return; }
                if (ctrl && event.key === Qt.Key_0) { win.zoomGrid(0); event.accepted = true; return; }
                if (ctrl && alt && event.key === Qt.Key_N) { win.newFile(); event.accepted = true; return; }
                if (alt && event.key === Qt.Key_Left) { win.back(); event.accepted = true; return; }
                if (alt && event.key === Qt.Key_Right) { win.forward(); event.accepted = true; return; }
                if (alt && event.key === Qt.Key_Up) { win.up(); event.accepted = true; return; }
                switch (event.key) {
                case Qt.Key_Return:
                case Qt.Key_Enter:
                    win.openSelection(); event.accepted = true; return;
                case Qt.Key_Backspace:
                    // while a jump is being typed, Backspace corrects it instead of leaving the folder
                    if (win.jumpBuffer.length > 0) { win.jumpBuffer = win.jumpBuffer.slice(0, -1); jumpTimer.restart(); }
                    else win.up();
                    event.accepted = true; return;
                case Qt.Key_Down:
                    win.moveCursor(win.view === "grid" ? win.gridStep(1) : 1, shift); event.accepted = true; return;
                case Qt.Key_Up:
                    win.moveCursor(win.view === "grid" ? win.gridStep(-1) : -1, shift); event.accepted = true; return;
                case Qt.Key_Left:
                    if (win.view === "columns") { win.columnsLeft(); event.accepted = true; }
                    else if (win.view !== "list") { win.moveCursor(-1, shift); event.accepted = true; } return;
                case Qt.Key_Right:
                    if (win.view === "columns") { win.columnsRight(); event.accepted = true; }
                    else if (win.view !== "list") { win.moveCursor(1, shift); event.accepted = true; }
                    else if (win.cursor >= 0) { const o = win.offerFor(win.pathAt(win.cursor)); if (o) { o.run(); event.accepted = true; } }
                    return;
                case Qt.Key_Home:
                    win.moveCursor(-folderModel.count, shift); event.accepted = true; return;
                case Qt.Key_End:
                    win.moveCursor(folderModel.count, shift); event.accepted = true; return;
                case Qt.Key_PageDown:
                    win.moveCursor(12, shift); event.accepted = true; return;
                case Qt.Key_PageUp:
                    win.moveCursor(-12, shift); event.accepted = true; return;
                case Qt.Key_Space:
                    // a space inside a jump ("annual r") belongs to the name being typed
                    if (win.jumpBuffer.length > 0) win.jump(" ");
                    else win.previewToggled = !win.previewToggled;
                    event.accepted = true; return;
                case Qt.Key_Escape:
                    // the panel first: it is what is in front. A copy under way is never stopped here: stopping
                    // removes what was half written, so it has its own key (Ctrl+.)
                    if (renameSheet.active) renameSheet.close();
                    else if (win.panelShown) win.panelOpen = false;
                    else if (win.cursor >= 0 && win.offerFor(win.pathAt(win.cursor))) win.dismissOffer(win.pathAt(win.cursor));
                    else if (Files.clip?.op === "cut") Files.clip = null;
                    else if (win.query.length > 0) win.query = "";
                    else win.clearSelection();
                    event.accepted = true; return;
                }
                if (!ctrl && !alt && event.text.length === 1 && /[^\s]/.test(event.text)) {
                    win.jump(event.text);
                    event.accepted = true;
                }
            }

            RowLayout {
                id: page
                anchors.fill: parent
                spacing: 0

                FilesRail {
                    id: railView
                    Layout.fillHeight: true
                    Layout.preferredWidth: body.railWidth
                    folder: win.folder
                    compact: win.railCompact
                    ejectingPath: win.ejecting
                    inTrash: win.inTrash
                    onToggle: Files.setRailPref(win.railCompact ? "full" : "compact")
                    onGo: path => win.go(path)
                    onDroppedOn: (path, urls, mods, internal) => win.dropIn(urls, mods, internal, path)
                    onDevice: dev => {
                        if (dev.mountpoint.length > 0) { win.go(dev.mountpoint); return; }
                        if (dev.encrypted) {
                            unlockSheet.askFor(dev);
                            return;
                        }
                        win.reason = `Mounting ${Devices.nameFor(dev)}`;
                        reasonTimer.restart();
                        Devices.mount(dev.path, mp => { if (mp.length > 0) { win.go(mp); win.reason = ""; } });
                    }
                    onEject: dev => {
                        win.ejectedFrom = "";
                        if (win.folder === dev.mountpoint || win.folder.startsWith(dev.mountpoint + "/")) {
                            win.ejectedFrom = win.folder;
                            win.go(win.home);
                        }
                        Devices.unmount(dev);
                        win.ejecting = dev.path;
                        win.reason = `${dev.usb ? "Ejecting" : "Unmounting"} ${Devices.nameFor(dev)}`;
                    }
                    recentShown: win.recentShown
                    onRecent: win.showRecent()
                    shelfShown: win.shelfShown
                    onShelf: win.showShelf()
                    largeOldShown: win.largeOld
                    onLargeOld: win.showLargeOld()
                    phoneShown: win.phoneShown
                    onPhone: win.showPhone()
                    onNow: item => {
                        if (item.kind === "file") win.show(Files.parent(item.path), item.path, "");
                        else if (item.kind === "device") railView.device(item.dev);
                        else if (item.kind === "job" && item.job.kind === "job") Jobs.cancel(item.job.id);
                        else if (item.kind === "job" && item.job.kind === "download") win.show(Files.parent(item.job.path), item.job.path, "");
                    }
                    onDeviceActions: (dev, x, y) => {
                        actions.targetPath = "";
                        actions.model = [{ "id": "open", "label": `${dev.encrypted ? "Unlock" : "Open"} ${Devices.nameFor(dev)}`, "glyph": dev.encrypted ? "lock_open" : "folder_open", "run": () => railView.device(dev) }]
                            .concat(dev.mountpoint.length > 0 ? [{ "id": "eject", "label": dev.usb ? "Eject" : "Unmount", "glyph": "eject", "run": () => railView.eject(dev) }] : []);
                        const pos = railView.mapToItem(body, x, y);
                        win.openActionsAt(pos.x, pos.y);
                    }
                    onPlaceActions: (name, path, x, y) => {
                        actions.targetPath = "";
                        if (path === win.trashDir) {
                            actions.model = [{ "id": "open", "label": "Open Trash", "glyph": "delete", "run": () => win.go(path) }];
                        } else {
                            const extra = [
                                { "id": "terminal", "label": "Open in terminal", "glyph": "terminal", "run": () => win.terminalAt(path) },
                                { "id": "path", "label": "Copy path", "glyph": "content_copy", "run": () => { Things.copyPath(path); win.notice?.("Copied the path"); } }
                            ];
                            const menu = [{ "id": "open", "label": `Open ${name}`, "glyph": "folder_open", "run": () => win.go(path) }]
                                .concat(Files.pins.includes(path) ? [{ "id": "unpin", "label": "Unpin", "glyph": "keep_off", "run": () => Files.unpin(path) }] : [],
                                    [{ "rule": true }, { "id": "more", "label": "More", "glyph": "more_horiz", "chevron": true, "keepOpen": true, "run": () => win.openMoreActions(menu, extra) }]);
                            actions.model = menu;
                        }
                        const pos = railView.mapToItem(body, x, y);
                        win.openActionsAt(pos.x, pos.y);
                    }
                }

                // Plane 0: Main File Browser Sheet (sits cleanly inside MaterialWindow sheet insets)
                ColumnLayout {
                    id: pageColumn
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.leftMargin: S.DS.sheetInset
                    Layout.rightMargin: body.inspectorWidth > 0.5 ? S.DS.sheetGap : S.DS.sheetInset
                    Layout.topMargin: body.sheetTop
                    Layout.bottomMargin: S.DS.sheetInset
                    spacing: 0
                    // Exact settled width of Plane 0 independent of animating railWidth or inspectorWidth (zero mid-flight bounce!).
                    readonly property real targetPageW: Math.max(240, Math.round(body.width - body.targetRailWidth - body.targetInspectorW - S.DS.sheetInset - (body.targetInspectorW > 0 ? S.DS.sheetGap + S.DS.sheetInset : S.DS.sheetInset)))

                    // ---------------------------------------------------- Arena Single-Tier 52px Instrument Header
                    Item {
                        id: headerBox
                        objectName: "headerBox"
                        Layout.fillWidth: true
                        Layout.preferredHeight: S.DS.headerH
                        clip: true
                        readonly property real layoutW: pageColumn.targetPageW
                        readonly property int hPad: layoutW < 440 ? 8 : (layoutW < 520 ? 10 : 16)
                        property bool compactSearchOpen: false
                        readonly property bool showSearchField: headerBox.layoutW >= 780 || win.query.length > 0 || search.activeFocusInput || win.deepShown || headerBox.compactSearchOpen
                        readonly property bool aView: win.recentShown || win.largeOld || win.shelfShown || win.phoneShown
                        readonly property real activeScrollY: win.searching ? hitList.contentY
                            : win.view === "list" ? list.contentY
                            : win.view === "grid" && !win.pictures ? grid.contentY : 0

                        RowLayout {
                            id: headerRow
                            x: headerBox.hPad
                            width: Math.max(120, Math.round(headerBox.layoutW - 2 * headerBox.hPad))
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: headerBox.layoutW < 440 ? 2 : (headerBox.layoutW < 520 ? 4 : 8)

                            S.TButton {
                                icon: "chevron_left"
                                variant: "word"
                                compact: true
                                enabled: win.searching || win.historyIndex > 0
                                tooltip: "Back (Alt+Left)"
                                onClicked: win.back()
                            }
                            S.TButton {
                                visible: headerBox.layoutW >= 780
                                icon: "chevron_right"
                                variant: "word"
                                compact: true
                                enabled: win.historyIndex < win.history.length - 1
                                tooltip: "Forward (Alt+Right)"
                                onClicked: win.forward()
                            }

                            // Interactive single-line Breadcrumb Path as Title (or Ctrl+L editable path)
                            Item {
                                id: titleBlock
                                Layout.fillWidth: true
                                Layout.minimumWidth: headerBox.layoutW < 440 ? 44 : 72
                                Layout.rightMargin: 8
                                Layout.preferredHeight: 34
                                clip: true

                                Row {
                                    id: crumbRow
                                    visible: !win.editingPath && !headerBox.aView
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 4
                                    readonly property var shownCrumbs: {
                                        const all = win.crumbs;
                                        if (!all || all.length <= 1) return all ?? [];
                                        const avail = titleBlock.width;
                                        if (avail < 150) return [all[all.length - 1]];
                                        if (avail < 290 && all.length > 2)
                                            return [{ name: "…", path: all[all.length - 3].path }, all[all.length - 2], all[all.length - 1]];
                                        return all;
                                    }

                                    Repeater {
                                        model: crumbRow.shownCrumbs
                                        delegate: Row {
                                            required property var modelData
                                            required property int index
                                            readonly property bool isLast: index === crumbRow.shownCrumbs.length - 1
                                            spacing: 4

                                            S.TText {
                                                visible: index > 0
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "›"
                                                role: "meta"
                                                size: 14
                                                ink: "faint"
                                            }
                                            Item {
                                                anchors.verticalCenter: parent.verticalCenter
                                                readonly property real capW: crumbRow.shownCrumbs.length === 1
                                                    ? Math.max(24, titleBlock.width - 4)
                                                    : (parent.isLast
                                                        ? Math.max(48, titleBlock.width - (crumbRow.shownCrumbs.length - 1) * 72)
                                                        : Math.max(36, Math.min(110, titleBlock.width * 0.34)))
                                                width: Math.min(crumbText.implicitWidth + 6, capW)
                                                height: 26
                                                Rectangle {
                                                    anchors.fill: parent
                                                    radius: 6
                                                    color: crumbMa.containsMouse && !parent.parent.isLast ? S.DS.washHover : "transparent"
                                                }
                                                S.TText {
                                                    id: crumbText
                                                    anchors.left: parent.left
                                                    anchors.leftMargin: 3
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    width: Math.min(implicitWidth, Math.max(0, parent.width - 6))
                                                    elide: Text.ElideRight
                                                    text: modelData.name
                                                    role: "section"
                                                    size: 16
                                                    wght: parent.parent.isLast ? 540 : 460
                                                    ink: parent.parent.isLast ? "main" : (crumbMa.containsMouse ? "main" : "sec")
                                                }
                                                MouseArea {
                                                    id: crumbMa
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: parent.parent.isLast ? Qt.IBeamCursor : Qt.PointingHandCursor
                                                    onClicked: {
                                                        if (parent.parent.isLast) win.editingPath = true;
                                                        else win.go(modelData.path);
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // Special rail view title (Recent / Shelf / Large & old / Your phone)
                                Row {
                                    visible: !win.editingPath && headerBox.aView
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 10
                                    S.TText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: win.recentShown ? "Recent" : win.shelfShown ? "Shelf" : win.phoneShown ? (PhoneLink.paired ? PhoneLink.phoneName : "Your phone") : "Large & old"
                                        role: "section"; size: 16; wght: 540; ink: "main"
                                    }
                                    S.TText {
                                        visible: titleBlock.width >= 220
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: win.recentShown ? "Changed this week" : win.shelfShown ? "Parked on the notch" : win.phoneShown ? "Paired phone transfers" : "Large untouched files"
                                        role: "meta"; size: 13; ink: "meta"
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    z: -1
                                    visible: !win.editingPath && !headerBox.aView
                                    cursorShape: Qt.IBeamCursor
                                    onClicked: win.editingPath = true
                                }

                                // Editable path field (Ctrl+L)
                                Item {
                                    anchors.fill: parent
                                    visible: win.editingPath
                                    S.MaterialSurface {
                                        anchors.fill: parent
                                        radius: S.DS.rControl
                                        role: 0
                                        fillColor: S.DS.washWell
                                        edgeColor: S.DS.accent
                                    }
                                    TextInput {
                                        id: pathEdit
                                        anchors.fill: parent
                                        anchors.leftMargin: 10
                                        anchors.rightMargin: 10
                                        verticalAlignment: TextInput.AlignVCenter
                                        renderType: Text.NativeRendering
                                        font.family: S.DS.fontCode
                                        font.pixelSize: 13
                                        color: S.DS.inkMain
                                        selectionColor: Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.30)
                                        selectedTextColor: S.DS.inkMain
                                        property bool leftByFocus: false
                                        onActiveFocusChanged: if (!activeFocus && win.editingPath) { leftByFocus = true; win.editingPath = false; }
                                        onVisibleChanged: {
                                            if (visible) { text = win.folder; selectAll(); forceActiveFocus(); }
                                            else if (leftByFocus) { leftByFocus = false; }
                                            else { keys.forceActiveFocus(); }
                                        }
                                        Keys.onPressed: event => {
                                            if (event.key === Qt.Key_Escape) { win.editingPath = false; event.accepted = true; }
                                            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                                const t = text.trim();
                                                if (t.length > 0) win.goTyped(t);
                                                win.editingPath = false;
                                                event.accepted = true;
                                            }
                                        }
                                    }
                                }
                            }

                            // Arena Icon-Only View Switcher (List | Grid | Gallery | Columns)
                            S.TSegmented {
                                visible: !win.phoneShown && !win.searching
                                model: [
                                    { icon: "list",          tooltip: "List view (Ctrl+1)" },
                                    { icon: "grid_view",     tooltip: "Grid view (Ctrl+2)" },
                                    { icon: "photo_library", tooltip: "Gallery view (Ctrl+3)" },
                                    { icon: "view_column",   tooltip: "Columns view (Ctrl+4)" }
                                ]
                                currentIndex: Math.max(0, win.viewKeys.indexOf(win.view))
                                onActivated: idx => win.setView(win.viewKeys[idx])
                            }

                            // Compact Sort & View Options button
                            S.TButton {
                                id: sortWordButton
                                visible: !win.phoneShown && !win.searching
                                readonly property string fieldWord: win.sortField === FolderListModel.Time ? "Date"
                                    : win.sortField === FolderListModel.Size ? "Size" : win.sortField === FolderListModel.Type ? "Kind" : "Name"
                                icon: "swap_vert"
                                text: headerBox.layoutW >= 820 ? fieldWord : ""
                                variant: "word"
                                compact: true
                                tooltip: "Sort, group & hidden files"
                                onClicked: win.openMenuAt(sortWordButton, [
                                    { "id": "name", "label": "Name", "glyph": win.sortField === FolderListModel.Name ? "check" : "", "run": () => win.sortTo(FolderListModel.Name) },
                                    { "id": "time", "label": "Modified", "glyph": win.sortField === FolderListModel.Time ? "check" : "", "run": () => win.sortTo(FolderListModel.Time) },
                                    { "id": "size", "label": "Size", "glyph": win.sortField === FolderListModel.Size ? "check" : "", "run": () => win.sortTo(FolderListModel.Size) },
                                    { "id": "kind", "label": "Kind", "glyph": win.sortField === FolderListModel.Type ? "check" : "", "run": () => win.sortTo(FolderListModel.Type) },
                                    { "id": "flip", "label": win.sortReversed ? win.orderWords[0] : win.orderWords[1], "glyph": "swap_vert", "run": () => { win.editingFile = ""; win.sortReversed = !win.sortReversed; } },
                                    { "id": "gdate", "label": "Group by date", "glyph": win.grouped === "date" ? "check" : "", "run": () => win.groupMode = win.grouped === "date" ? "none" : "date" },
                                    { "id": "gkind", "label": "Group by kind", "glyph": win.grouped === "kind" ? "check" : "", "run": () => win.groupMode = win.grouped === "kind" ? "none" : "kind" },
                                    { "id": "hidden", "label": win.showHidden ? "Hide hidden files" : "Show hidden files", "glyph": win.showHidden ? "visibility" : "visibility_off", "run": () => win.showHidden = !win.showHidden }])
                            }

                            // Compact Filter toggle icon
                            S.TButton {
                                visible: !win.phoneShown && !win.searching
                                icon: "filter_alt"
                                variant: (win.filterOpen || win.filterActive) ? "subtle" : "word"
                                compact: true
                                tooltip: win.activeFilterCount > 0 ? `Filters (${win.activeFilterCount})` : "Toggle filters"
                                onClicked: win.filterOpen = !win.filterOpen
                            }

                            // Compact Inspector toggle icon
                            S.TButton {
                                visible: !win.phoneShown && !win.searching
                                icon: "splitscreen_right"
                                variant: win.previewOpen ? "subtle" : "word"
                                compact: true
                                tooltip: win.previewOpen ? "Hide inspector (Space)" : "Show inspector (Space)"
                                onClicked: win.togglePanel()
                            }

                            // Compact New (+) menu button (hidden at narrow compact widths when Inspector is open so Search never clips)
                            S.TButton {
                                id: newButton
                                visible: !win.phoneShown && !win.searching && !win.inTrash && !(win.previewOpen && headerBox.layoutW < 460)
                                icon: "add"
                                variant: "word"
                                compact: true
                                tooltip: "New folder or file"
                                onClicked: win.openMenuAt(newButton, [
                                    { "id": "newfolder", "label": "New folder", "glyph": "create_new_folder", "run": () => win.newFolder() },
                                    { "id": "newfile", "label": "New file", "glyph": "note_add", "run": () => win.newFile() }])
                            }

                            // Empty Trash action in Trash root header
                            S.TButton {
                                id: emptyTrashButton
                                visible: !win.phoneShown && !win.searching && win.atTrashRoot && folderModel.count > 0
                                text: "Empty Trash"
                                icon: "delete_forever"
                                variant: "risk"
                                compact: true
                                tooltip: "Empty Trash"
                                onClicked: win.emptyTrash()
                            }

                            // Compact Search trigger when Inspector narrows mainSheet (<720px)
                            S.TButton {
                                visible: !win.phoneShown && !headerBox.showSearchField
                                icon: "search"
                                variant: "word"
                                compact: true
                                tooltip: "Search files (Ctrl+F)"
                                onClicked: win.focusSearch()
                            }

                            // Compact Arena SearchInput (zero overflow into Inspector!)
                            S.SearchInput {
                                id: search
                                visible: !win.phoneShown && headerBox.showSearchField
                                Layout.preferredWidth: headerBox.layoutW < 780 ? 118 : 164
                                Layout.minimumWidth: 96
                                placeholder: win.deepShown ? `Search ${Files.placeName(win.searchRoot)}` : "Search"
                                text: win.query
                                onActiveFocusInputChanged: if (!activeFocusInput && text.length === 0) headerBox.compactSearchOpen = false
                                onTextChanged: {
                                    if (text === "" && win.searching && !win.recentShown && !win.shelfShown && !win.largeOld) win.endSearch();
                                    queryDebounce.restart();
                                }
                                onCleared: {
                                    win.query = "";
                                    headerBox.compactSearchOpen = false;
                                    if (win.deepShown) win.endSearch();
                                    keys.forceActiveFocus();
                                }
                                onDismissed: {
                                    headerBox.compactSearchOpen = false;
                                    keys.forceActiveFocus();
                                }
                                onSubmitted: val => {
                                    if (val.trim().length > 0) { win.deepSearch(val); keys.forceActiveFocus(); }
                                    else if (folderModel.count > 0) { win.selectOnly(0); keys.forceActiveFocus(); }
                                }
                                Timer {
                                    id: queryDebounce
                                    interval: 120
                                    onTriggered: win.query = search.text
                                }
                                Connections {
                                    target: win
                                    function onQueryChanged() { if (search.text !== win.query) search.text = win.query; }
                                }
                            }
                        }

                        // Scroll-activated optical horizon seam
                        Rectangle {
                            anchors.left: parent.left; anchors.right: parent.right
                            anchors.leftMargin: 16; anchors.rightMargin: 16
                            anchors.bottom: parent.bottom
                            height: 1
                            color: S.DS.hairlineSoft
                            opacity: Math.min(1.0, Math.max(0.0, (headerBox.activeScrollY - 2) / 14.0))
                        }
                    }

                    // Conditional Search Scope Strip (ONLY visible during deep search — zero 2-tier bloat in normal browsing!)
                    Item {
                        id: controlBand
                        Layout.fillWidth: true
                        Layout.preferredHeight: win.deepShown ? 40 : 0
                        visible: Layout.preferredHeight > 0
                        clip: true

                        RowLayout {
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 16; rightMargin: 16 }
                            spacing: 10

                            S.TSegmented {
                                model: ["In folder", "Subfolders", "Home"]
                                currentIndex: win.searchScope === "folder" ? 0 : win.searchScope === "home" ? 2 : 1
                                onActivated: idx => {
                                    win.searchScope = idx === 0 ? "folder" : idx === 2 ? "home" : "subfolders";
                                    if (win.searchQuery.length > 0) win.deepSearch(win.searchQuery);
                                }
                            }

                            S.TText {
                                text: win.searchRunning
                                    ? `Searching for “${win.searchQuery}”…`
                                    : `${Voice.count(win.hits.length, "match")} for “${win.searchQuery}”`
                                role: "meta"
                                size: 13
                                tabular: true
                                ink: "sec"
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }
                    }

                    // ---------------------------------------------------- 1-Click Stratum Filter Chip Tray
                    Item {
                        id: viewBar
                        objectName: "viewBar"
                        readonly property bool singleRowMode: win.height < 600 || pageColumn.width < 520
                        readonly property var allKinds: win.kindOrder.filter(k => (folderModel.kindCounts[k] ?? 0) > 0 || win.fKinds.includes(k))
                        // Fit only complete whole chips in single-row compact mode; overflow kinds route cleanly
                        // into a 1-click "More" menu chip so no pill is ever guillotined mid-word.
                        readonly property int maxInlineKinds: {
                            if (!viewBar.singleRowMode) return 99;
                            if (pageColumn.width < 525) return 2;
                            if (pageColumn.width < 630) return 3;
                            return 4;
                        }
                        readonly property var orderedKinds: {
                            const active = viewBar.allKinds.filter(k => win.fKinds.includes(k));
                            const rest = viewBar.allKinds.filter(k => !win.fKinds.includes(k));
                            return active.concat(rest);
                        }
                        readonly property var visibleKinds: viewBar.orderedKinds.slice(0, viewBar.maxInlineKinds)
                        readonly property var overflowKinds: viewBar.orderedKinds.slice(viewBar.maxInlineKinds)
                        readonly property bool foldSizeIntoMore: viewBar.singleRowMode && pageColumn.width < 530 && win.fSize === ""
                        readonly property bool hasMoreChip: viewBar.overflowKinds.length > 0 || viewBar.foldSizeIntoMore
                        Layout.fillWidth: true
                        Layout.leftMargin: 10
                        Layout.rightMargin: 10
                        Layout.preferredHeight: (win.filterOpen || win.filterActive) && !win.searching
                            ? (viewBar.singleRowMode ? 44 : Math.min(82, filterFlow.implicitHeight + 18)) : 0
                        Layout.minimumHeight: Layout.preferredHeight
                        visible: Layout.preferredHeight > 0
                        clip: true

                        Flickable {
                            id: filterFlick
                            anchors { fill: parent; leftMargin: 4; rightMargin: 4 }
                            flickableDirection: viewBar.singleRowMode ? Flickable.HorizontalFlick : Flickable.VerticalFlick
                            contentWidth: viewBar.singleRowMode ? Math.max(width, filterFlow.implicitWidth + 4) : width
                            contentHeight: viewBar.singleRowMode ? height : filterFlow.implicitHeight + 10
                            interactive: viewBar.singleRowMode ? (contentWidth > width + 2) : (contentHeight > height + 2)
                            boundsBehavior: Flickable.StopAtBounds
                            clip: true

                            Flow {
                                id: filterFlow
                                width: viewBar.singleRowMode ? 10000 : filterFlick.width
                                y: viewBar.singleRowMode ? Math.round((filterFlick.height - implicitHeight) / 2) : 6
                                spacing: 6

                            // 1-click chips for inline Kinds (always whole, zero mid-word clipping)
                            Repeater {
                                model: viewBar.visibleKinds
                                S.TFilterChip {
                                    required property string modelData
                                    readonly property int n: folderModel.kindCounts[modelData] ?? 0
                                    readonly property bool on: win.fKinds.includes(modelData)
                                    maxWidth: filterFlick.width
                                    label: n > 0 ? `${modelData} · ${n}` : modelData
                                    active: on
                                    clearable: on
                                    onClicked: {
                                        win.fKinds = on ? win.fKinds.filter(x => x !== modelData) : win.fKinds.concat([modelData]);
                                    }
                                    onCleared: win.fKinds = win.fKinds.filter(x => x !== modelData)
                                }
                            }

                            // Modified date facet chip
                            S.TFilterChip {
                                id: whenField
                                objectName: "whenField"
                                maxWidth: filterFlick.width
                                readonly property string curLabel: (win.whenChoices.find(c => c[0] === win.fWhen) ?? win.whenChoices[0])[1]
                                label: win.fWhen !== "" ? `Modified: ${curLabel}` : "Modified"
                                active: win.fWhen !== ""
                                dropdown: win.fWhen === ""
                                clearable: win.fWhen !== ""
                                onClicked: win.openMenuAt(whenField, win.whenChoices.map(c => ({
                                    "id": "when_" + c[0], "label": c[1], "glyph": win.fWhen === c[0] ? "check" : "",
                                    "run": () => { win.fWhen = c[0]; }
                                })))
                                onCleared: win.fWhen = ""
                            }

                            // Size facet chip (inline when space allows or active, otherwise cleanly inside More)
                            S.TFilterChip {
                                id: sizeField
                                objectName: "sizeField"
                                visible: !viewBar.foldSizeIntoMore
                                maxWidth: filterFlick.width
                                readonly property string curLabel: (win.sizeChoices.find(c => c[0] === win.fSize) ?? win.sizeChoices[0])[1]
                                label: win.fSize !== "" ? `Size: ${curLabel}` : "Size"
                                active: win.fSize !== ""
                                dropdown: win.fSize === ""
                                clearable: win.fSize !== ""
                                onClicked: win.openMenuAt(sizeField, win.sizeChoices.map(c => ({
                                    "id": "size_" + c[0], "label": c[1], "glyph": win.fSize === c[0] ? "check" : "",
                                    "run": () => { win.fSize = c[0]; }
                                })))
                                onCleared: win.fSize = ""
                            }

                            // Overflow filter menu chip (reaches every remaining Kind + Size with zero clipping)
                            S.TFilterChip {
                                id: moreFilterChip
                                visible: viewBar.hasMoreChip
                                maxWidth: filterFlick.width
                                label: viewBar.overflowKinds.length > 0 ? `+${viewBar.overflowKinds.length} more` : "More"
                                dropdown: true
                                onClicked: {
                                    const items = [];
                                    for (const k of viewBar.overflowKinds) {
                                        const n = folderModel.kindCounts[k] ?? 0;
                                        const on = win.fKinds.includes(k);
                                        items.push({
                                            "id": "kind_" + k,
                                            "label": n > 0 ? `${k} · ${n}` : k,
                                            "glyph": on ? "check" : "filter_list",
                                            "run": () => {
                                                win.fKinds = on ? win.fKinds.filter(x => x !== k) : win.fKinds.concat([k]);
                                            }
                                        });
                                    }
                                    if (viewBar.foldSizeIntoMore) {
                                        for (const c of win.sizeChoices) {
                                            if (c[0] === "") continue;
                                            items.push({
                                                "id": "size_" + c[0],
                                                "label": `Size: ${c[1]}`,
                                                "glyph": win.fSize === c[0] ? "check" : "straighten",
                                                "run": () => { win.fSize = c[0]; }
                                            });
                                        }
                                    }
                                    win.openMenuAt(moreFilterChip, items);
                                }
                            }

                            S.TButton {
                                visible: win.filterActive
                                implicitHeight: Math.max(28, Math.round(28 * Math.max(1.0, S.DS.fontScale)))
                                text: "Clear"
                                variant: "word"
                                compact: true
                                onClicked: { win.clearFilter(); win.filterOpen = false; }
                            }
                            }
                        }
                    }

                    // ---------------------------------------------------- List column headers
                    Item {
                        Layout.fillWidth: true
                        Layout.leftMargin: 12
                        Layout.rightMargin: 12
                        Layout.preferredHeight: win.view === "list" && !win.searching && !win.phoneShown ? 28 : 0
                        visible: Layout.preferredHeight > 0
                        clip: true
                        component SortLabel: S.TText {
                            required property int field
                            property bool alignRight: false
                            readonly property bool active: win.sortField === field
                            role: "meta"
                            size: 12
                            wght: active ? 560 : 480
                            ink: active ? "main" : "meta"
                            horizontalAlignment: alignRight ? Text.AlignRight : Text.AlignLeft
                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -4
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    win.editingFile = "";
                                    if (win.sortField === parent.field) win.sortReversed = !win.sortReversed;
                                    else win.sortTo(parent.field);
                                }
                            }
                        }
                        SortLabel { field: FolderListModel.Name; text: "Name" + (active ? (win.sortReversed ? " ↓" : " ↑") : ""); anchors.left: parent.left; anchors.leftMargin: 48; anchors.verticalCenter: parent.verticalCenter }
                        SortLabel { field: FolderListModel.Time; text: (active ? (win.sortReversed ? "↓ " : "↑ ") : "") + "Modified"; alignRight: true; width: 88; anchors.right: parent.right; anchors.rightMargin: 12 + 72 + 18; anchors.verticalCenter: parent.verticalCenter }
                        SortLabel { field: FolderListModel.Size; text: (active ? (win.sortReversed ? "↓ " : "↑ ") : "") + "Size"; alignRight: true; width: 72; anchors.right: parent.right; anchors.rightMargin: 12; anchors.verticalCenter: parent.verticalCenter }
                    }

                    // ---------------------------------------------------- the files
                    Item {
                        id: filesArea
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.leftMargin: 8
                        Layout.rightMargin: 8
                        clip: true
                        readonly property int ringSpace: 4

                        ListView {
                            id: list
                            anchors.fill: parent
                            anchors.leftMargin: filesArea.ringSpace
                            anchors.rightMargin: filesArea.ringSpace
                            topMargin: filesArea.ringSpace
                            bottomMargin: (win.forPick ? 64 : 0) + filesArea.ringSpace   // the last rows scroll clear of the pick bar
                            visible: win.view === "list" && !win.searching
                            model: ScriptModel { values: list.visible ? folderModel.rows : []; objectProp: "filePath" }
                            // rows touch: a run of selected rows is one wash
                            spacing: 0
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: StyledScrollBar { id: listBar }
                            GlideWheel { view: list }
                            function uriList(i) { return win.uriList(i); }
                            readonly property Item dragProxy: dragProxy
                            function nameTaken(name, except) { return win.nameTaken(name, except); }
                            function editNext(i) { const n = win.nextShown(i + 1, 1); if (n >= 0) win.renameAt(n); else win.finishInlineEdit(); }
                            function selectedCount() { return win.selectedPaths.length; }
                            delegate: FilesRow {
                                required property var modelData
                                fileName: modelData.fileName
                                filePath: modelData.filePath
                                fileIsDir: modelData.fileIsDir
                                fileSize: modelData.fileSize
                                fileModified: modelData.fileModified
                                hidden: !win.nameShown(fileName)
                                selected: win.selectedMap[filePath] === true
                                joinAbove: win.joinedTo(index, -1)
                                joinBelow: win.joinedTo(index, 1)
                                ring: win.cursor === index && keys.activeFocus
                                heading: win.grouped !== "" && !hidden ? win.headingAt(index) : ""
                                when: win.daySections ? Voice.clock(fileModified) : Voice.when(fileModified)
                                picture: win.pictureFor(filePath, fileIsDir)
                                flash: win.flashPath === filePath
                                // only a list row has a field, and only while the list is the view
                                editing: win.editingFile === filePath && win.view === "list" && !win.searching
                                Connections {
                                    target: win
                                    function onFocusInlineEdit() {
                                        if (editing)
                                            ensureEditFocus();
                                    }
                                }
                                cut: win.cutMap[filePath] === true
                                takesDrops: fileIsDir && !win.inTrash   // a drop anywhere in the Trash is a trash (dropIn)
                                canRename: !win.inTrash && !win.isDriveTrash(filePath)
                                offer: win.offerFor(filePath)
                                onOfferTaken: i => { const o = win.offerFor(win.pathAt(i)); if (o) o.run(); }
                                onOfferDismissed: i => win.dismissOffer(win.pathAt(i))
                                onRenamed: (i, name) => win.rename(i, name)
                                onRefused: why => { win.reason = why; reasonTimer.restart(); }
                                onEditDone: win.finishInlineEdit()
                                onDroppedInto: (i, urls, mods, internal) => win.dropIn(urls, mods, internal, win.pathAt(i))
                                onBand: (sx, sy) => win.bandFromScene(sx, sy)
                                onBandEnd: win.bandStop()
                                onMiddleClicked: i => { if (folderModel.get(i, "fileIsDir")) Files.openNewAt(win.pathAt(i)); }
                                onSlowClicked: i => { if (!win.inTrash) win.renameAt(i); }
                                onPressedAt: (mouse, i) => win.pressAt(mouse, i)
                                onClicked: (mouse, i) => win.clickAt(mouse, i)
                                onDoubleClicked: i => win.openIndex(i)
                                onContextRequested: (i, x, y) => win.showActions(i, x, y)
                            }
                        }
                        GridView {
                            id: grid
                            x: 8
                            y: 0
                            height: parent.height
                            // Closed-form target grid width (zero dependence on animating railWidth or RowLayout rounding):
                            // cards keep exact pixel dimensions with 0px shrink/bounce across every frame of rail expand/collapse.
                            width: Math.max(180, Math.round(pageColumn.targetPageW - 32))
                            topMargin: 6
                            bottomMargin: (win.forPick ? 64 : 18)
                            visible: win.view === "grid" && !win.searching && !win.pictures
                            model: ScriptModel { values: grid.visible ? folderModel.rows : []; objectProp: "filePath" }
                            readonly property real size: win.gridSize
                            readonly property int columns: Math.max(2, Math.floor(Math.max(180, width) / Math.round(184 * win.gridSize)))
                            cellWidth: Math.floor(Math.max(140, width) / columns)
                            cellHeight: Math.round((cellWidth - 18) * 0.64) + 46
                            Behavior on cellHeight { enabled: !body.railMoving; Anim { type: Anim.FastSpatial } }
                            readonly property real topFadeFrac: contentHeight > height + 4 && contentY > 2 ? Math.min(0.04, 18 / Math.max(1, height)) : 0.0
                            readonly property real botFadeFrac: contentHeight > height + 4 && (contentY + height) < (contentHeight - 2) ? Math.min(0.075, 42 / Math.max(1, height)) : 0.0
                            layer.enabled: !S.DS.softwareBackend && !body.railMoving && (topFadeFrac > 0.001 || botFadeFrac > 0.001)
                            layer.smooth: true
                            layer.effect: ShaderEffect {
                                property real u_topFade: grid.topFadeFrac
                                property real u_bottomFade: grid.botFadeFrac
                                fragmentShader: Qt.resolvedUrl("../../stratum/shaders/scroll_fade.frag.qsb")
                            }
                            PinchHandler {
                                target: null
                                property real from: 1
                                onActiveChanged: if (active) from = activeScale
                                onActiveScaleChanged: {
                                    if (activeScale / from > 1.25) { win.zoomGrid(1); from = activeScale; }
                                    else if (activeScale / from < 0.8) { win.zoomGrid(-1); from = activeScale; }
                                }
                            }
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: StyledScrollBar { id: gridBar }
                            GlideWheel { view: grid }
                            function uriList(i) { return win.uriList(i); }
                            readonly property Item dragProxy: dragProxy
                            delegate: FilesCell {
                                required property var modelData
                                fileName: modelData.fileName
                                filePath: modelData.filePath
                                fileIsDir: modelData.fileIsDir
                                fileSize: modelData.fileSize
                                fileModified: modelData.fileModified
                                selected: win.selectedMap[filePath] === true
                                current: win.cursor === index
                                focused: win.keysShown && win.cursor === index
                                flash: win.flashPath === filePath
                                cut: win.cutMap[filePath] === true
                                takesDrops: fileIsDir && !win.inTrash
                                onDroppedInto: (i, urls, mods, internal) => win.dropIn(urls, mods, internal, win.pathAt(i))
                                onPressedAt: (mouse, i) => win.pressAt(mouse, i)
                                onClicked: (mouse, i) => win.clickAt(mouse, i)
                                onDoubleClicked: i => win.openIndex(i)
                                onContextRequested: (i, x, y) => win.showActions(i, x, y)
                            }
                        }
                        // a folder of pictures in the grid: each at its own shape, in rows, by day when in time order
                        FilesPictures {
                            id: pics
                            anchors.fill: parent
                            visible: win.pictures && !win.searching
                            model: pics.visible ? folderModel : null
                            byDay: win.daySections || (win.groupMode === "" && win.sortField === FolderListModel.Time)
                            size: win.gridSize
                            inset: 14
                            bottomRoom: win.forPick ? 64 : 0   // the last rows scroll clear of the pick bar
                            selectedMap: win.selectedMap
                            cursor: win.cursor
                            keysShown: win.keysShown
                            flashPath: win.flashPath
                            cutMap: win.cutMap
                            dragProxy: dragProxy
                            uriList: i => win.uriList(i)
                            onPressedAt: (mouse, i) => win.pressAt(mouse, i)
                            onClicked: (mouse, i) => win.clickAt(mouse, i)
                            onDoubleClicked: i => win.openIndex(i)
                            onContextRequested: (i, x, y) => win.showActions(i, x, y)
                            onZoom: step => win.zoomGrid(step)
                        }
                        GalleryView {
                            id: galleryView
                            anchors.fill: parent
                            visible: win.view === "gallery" && !win.searching
                            model: galleryView.visible ? folderModel : null
                            cursor: win.cursor
                            selectedMap: win.selectedMap
                            keysShown: win.keysShown
                            shown: name => win.nameShown(name)
                            onPicked: (i, mouse) => { win.closeActions?.(); keys.forceActiveFocus(); win.clickAt(mouse, i); }
                            onOpened: i => win.openIndex(i)
                            onContextRequested: (i, x, y) => win.showActions(i, x, y)
                        }
                        FilesColumns {
                            id: columnsView
                            anchors { left: parent.left; top: parent.top; bottom: parent.bottom; right: inlineColPreview.visible ? inlineColPreview.left : parent.right }
                            visible: win.view === "columns" && !win.searching
                            folder: win.folder
                            home: win.home
                            trashDir: win.trashDir
                            trashRoot: win.trashRoot
                            rows: columnsView.visible ? folderModel.rows : []
                            selectedMap: win.selectedMap
                            cursor: win.cursor
                            keysShown: win.keysShown
                            showHidden: win.showHidden
                            showEndDivider: inlineColPreview.visible || !win.previewOpen
                            emptyText: Files.cantList(win.folder).length > 0 ? Files.cantList(win.folder)
                                : (!win.probed || win.shownCount > 0 || win.gone.length > 0 || win.unreadable || win.query.length > 0 || (win.filterActive && folderModel.total > 0)) ? ""
                                : (win.atTrashRoot === true || win.folder === win.trashDir) ? "Trash is empty." : "Nothing in this folder."
                            shown: name => win.nameShown(name)
                            pictureFor: (path, isDir) => win.pictureFor(path, isDir)
                            onGoTo: path => win.go(path)
                            onRevealIn: path => { win.selectPath = path; win.go(Files.parent(path)); }
                            onPicked: (i, m) => win.clickAt({ "modifiers": m, "button": Qt.LeftButton }, i)
                            onOpened: i => win.openIndex(i)
                            onContextRequested: (i, x, y) => win.showActions(i, x, y)
                        }
                        // Borderless inline Columns Preview pane (matches council_r7/06_pinax_columns_dune.png!)
                        FilesPreview {
                            id: inlineColPreview
                            anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
                            width: Math.min(308, Math.round(parent.width * 0.36))
                            visible: win.view === "columns" && !win.searching && !win.previewOpen && !renameSheet.active
                                && win.previewPath.length > 0 && win.selectedPaths.length <= 1
                                && !(folderModel.get(win.cursor, "fileIsDir") ?? false) && parent.width >= 600
                            showLook: true
                            path: win.previewPath
                            folder: win.folder
                            isDir: false
                            size: win.previewPath.length > 0 ? (folderModel.get(win.cursor, "fileSize") ?? 0) : 0
                            modified: win.previewPath.length > 0 ? (folderModel.get(win.cursor, "fileModified") ?? new Date(0)) : new Date(0)
                            count: folderModel.count
                            folderBytes: win.folderBytes
                            many: 0
                            manyBytes: 0
                            twinName: win.previewPath.length > 0 ? (win.twins[win.previewPath] ?? "") : ""
                            onTrashTwin: if (win.previewPath.length > 0) win.run("trash", [win.previewPath])
                            actions: win.previewPath.length > 0 ? win.actionsFor(win.cursor) : []
                            onMore: at => win.openMenuAt(at, inlineColPreview.overflowActs)
                        }
                        // the phone's page (rail: Your phone): connect it, then what was sent
                        FilesPhone {
                            id: phonePage
                            anchors.fill: parent
                            visible: win.phoneShown
                            z: 7   // over the ground (4) and its band (5): the page's own buttons take the click
                            inset: Tacit.space.page - filesArea.x   // the page inset: where a list's names start
                            outset: Tacit.space.page - 20           // and as far from the window's edge (less its 12 and the area's 8)
                        }
                        // deep search hits: name, its place under this folder, in Stratum rows
                        ListView {
                            id: hitList
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            topMargin: 6
                            bottomMargin: (win.forPick ? 64 : 12)
                            visible: win.searching && !win.phoneShown
                            model: hitList.visible ? win.hits : []
                            spacing: 2
                            boundsBehavior: Flickable.StopAtBounds
                            ScrollBar.vertical: StyledScrollBar { id: hitBar }
                            GlideWheel { view: hitList }
                            section.property: win.recentShown ? "day" : ""
                            section.delegate: Item {
                                required property string section
                                width: hitList.width
                                height: 28
                                S.TText {
                                    anchors.left: parent.left; anchors.leftMargin: 10
                                    anchors.bottom: parent.bottom; anchors.bottomMargin: 4
                                    text: section
                                    role: "meta"; size: 11; wght: 560; ink: "faint"
                                }
                            }
                            delegate: Item {
                                id: hit
                                required property var modelData
                                required property int index
                                readonly property var thing: Things.describe(modelData.path + (modelData.isDir ? "/" : ""))
                                readonly property bool sel: win.searchCursor === hit.index
                                readonly property string pic: win.pictureFor(hit.modelData.path, hit.modelData.isDir)
                                readonly property string relText: (hit.modelData.rel ?? "").split("/").filter(Boolean).join(" › ")
                                readonly property string whenText: !hit.modelData.at ? "" : win.recentShown && hit.modelData.day !== "Earlier" ? Voice.clock(hit.modelData.at) : Voice.when(hit.modelData.at)
                                readonly property string sizeText: hit.modelData.bytes ? Voice.size(hit.modelData.bytes) : "—"
                                width: hitList.width
                                height: 40

                                S.MaterialSurface {
                                    anchors.fill: parent
                                    radius: S.DS.rControl
                                    role: 1
                                    fillColor: hit.sel ? S.DS.washActive : S.DS.washSubtle
                                    edgeColor: hit.sel
                                        ? Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.28)
                                        : "transparent"
                                    hovered: hitArea.containsMouse
                                    pressed: hitArea.pressed && !hitArea.rightHeld
                                    opacity: hit.sel ? 1.0 : (hitArea.containsMouse ? 0.92 : 0.0)
                                    Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 12
                                    spacing: 10

                                    Item {
                                        Layout.preferredWidth: 26
                                        Layout.preferredHeight: 26
                                        S.MediaSquircle {
                                            id: hitThumb
                                            anchors.fill: parent
                                            visible: hit.pic.length > 0 && ready
                                            sourceUrl: hit.pic
                                            radius: 5
                                            rimAlpha: 0.14
                                        }
                                        S.TGlyph {
                                            anchors.centerIn: parent
                                            visible: !hitThumb.visible
                                            text: hit.thing.glyph
                                            size: 18
                                            filled: hit.modelData.isDir
                                            ink: hit.modelData.isDir ? "accent" : (hit.sel ? "main" : "sec")
                                        }
                                    }

                                    Row {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        clip: true
                                        S.TText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: hit.modelData.name
                                            role: "row"; size: 13
                                            wght: hit.sel ? 560 : 480
                                            ink: "main"
                                        }
                                        S.TText {
                                            visible: hit.relText.length > 0
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: hit.relText
                                            role: "meta"; size: 12; ink: "meta"
                                            elide: Text.ElideMiddle
                                        }
                                    }

                                    S.TText {
                                        Layout.preferredWidth: 96
                                        horizontalAlignment: Text.AlignRight
                                        text: hit.whenText
                                        role: "meta"; size: 12; tabular: true; ink: "meta"
                                    }

                                    S.TText {
                                        Layout.preferredWidth: 78
                                        horizontalAlignment: Text.AlignRight
                                        text: hit.sizeText
                                        role: "meta"; size: 12; tabular: true; ink: "sec"
                                    }
                                }
                                // The window's drag source, not this row's: the hits are
                                // replaced under a live drag (a search flushes every 40 ms, the
                                // shelf rebuilds on a change) and a destroyed source left Qt
                                // reading a dead item. See FilesRow.
                                MouseArea {
                                    id: hitArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    property bool rightHeld: false
                                    drag.target: hitArea.rightHeld ? null : dragProxy
                                    drag.threshold: 10
                                    onPressed: mouse => { K.Kit.focusVisible = false; hitArea.rightHeld = mouse.button !== Qt.LeftButton; }
                                    drag.onActiveChanged: {
                                        if (drag.active) {
                                            dragProxy.Drag.mimeData = { "text/uri-list": win.fileUrl(hit.modelData.path) };
                                            dragProxy.Drag.active = true;
                                        } else {
                                            dragProxy.Drag.active = false;
                                        }
                                    }
                                    onReleased: { if (dragProxy.Drag.active) dragProxy.Drag.drop(); }
                                    onClicked: mouse => {
                                        win.searchCursor = hit.index;
                                        if (mouse.button === Qt.RightButton) {
                                            actions.targetPath = "";
                                            let menu;
                                            const hitOps = [
                                                { "id": "copy", "label": "Copy", "glyph": "content_copy", "run": () => win.copyHit(hit.index, false) },
                                                { "id": "trash", "label": "Move to trash", "glyph": "delete", "run": () => win.trashHit(hit.index) },
                                                { "id": "delete", "label": "Delete for good", "glyph": "delete_forever", "risky": true, "run": () => win.deleteHit(hit.index) }
                                            ];
                                            if (hit.modelData.isDir) {
                                                menu = [{ "id": "open", "label": "Open", "glyph": "folder_open", "run": () => win.openHit(hit.index) },
                                                        { "id": "show", "label": "Show in its folder", "glyph": "folder", "run": () => win.revealHit(hit.index) },
                                                        { "rule": true }].concat(hitOps);
                                            } else {
                                                const isArch = Things.kindOf(hit.modelData.path) === "archive";
                                                const all = Things.actions(hit.modelData.path).filter(a => a.id !== "show" && a.id !== "park").map(a => {
                                                    if (isArch && a.id === "open")
                                                        return Object.assign({}, a, { "run": () => win.openFile(hit.modelData.path) });
                                                    if (isArch && a.id === "extract")
                                                        return Object.assign({}, a, { "run": () => win.run("extract", [hit.modelData.path]) });
                                                    return win.wrapThingAction(a);
                                                });
                                                const primary = [{ "id": "show", "label": "Show in its folder", "glyph": "folder", "run": () => win.revealHit(hit.index) }]
                                                    .concat(all.filter(a => ["open", "extract", "start", "wallpaper", "phone"].includes(a.id)), [{ "rule": true }], hitOps);
                                                const extra = all.filter(a => !["open", "extract", "start", "wallpaper", "phone"].includes(a.id));
                                                menu = extra.length > 0
                                                    ? primary.concat([{ "rule": true }, { "id": "more", "label": "More", "glyph": "more_horiz", "chevron": true, "keepOpen": true, "run": () => win.openMoreActions(menu, extra) }])
                                                    : primary;
                                            }
                                            if (win.shelfShown)
                                                menu = [{ "id": "unpark", "label": "Take off the shelf", "glyph": "remove", "run": () => DropShelf.remove(hit.modelData.path + (hit.modelData.isDir ? "/" : "")) },
                                                        { "id": "clear", "label": "Clear the shelf", "glyph": "delete_sweep", "run": () => DropShelf.clear() }, { "rule": true }].concat(menu);
                                            actions.model = menu;
                                            const pos = body.mapFromItem(null, hit.mapToItem(null, mouse.x, mouse.y).x, hit.mapToItem(null, mouse.x, mouse.y).y);
                                            win.openActionsAt(pos.x, pos.y);
                                        }
                                    }
                                    onDoubleClicked: mouse => { if (mouse.button === Qt.LeftButton) win.openHit(hit.index); }
                                }
                            }
                        }
                        // Files dropped here, from another window or another app: a move from
                        // Files' own drag, a copy from anywhere else; Ctrl forces a copy, Shift a move.
                        // Under the views (z -1), so a folder row's own DropArea takes a drop on it first: over
                        // them, this one took every drag and a drop on a folder landed in the folder shown.
                        DropArea {
                            id: dropZone
                            anchors.fill: parent
                            z: -1
                            keys: ["text/uri-list"]
                            onDropped: drop => {
                                drop.accept();
                                win.dropIn(drop.urls ?? [], drop.keyboardModifiers, drop.source !== null, win.folder);
                            }
                        }
                        Rectangle {   // the ground lights while something hovers over it
                            anchors.fill: parent
                            radius: 12
                            color: Appearance.colors.colPrimary
                            opacity: dropZone.containsDrag ? 0.06 : 0
                            Behavior on opacity { NumberAnimation { duration: 120 } }
                        }
                        // The empty ground: a click clears the selection, a drag draws a band, a
                        // right click gives the folder's actions. It sits above the views, not
                        // under them: a Flickable accepts every left press over its own area, so
                        // beneath one this area only ever saw right presses (which a Flickable
                        // does not accept) and the band from the ground was dead code. A press on
                        // a row or on the scroll bar is declined here and reaches its own handler.
                        MouseArea {
                            id: ground
                            anchors.fill: parent
                            z: 4
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            property real bandX: 0
                            property real bandY: 0
                            property bool banding: false
                            readonly property var bar: win.searching ? hitBar : win.pictures ? pics.bar : win.view === "grid" ? gridBar : listBar
                            function onGround(x, y) {
                                // the phone's page is not a folder: its buttons take their own presses (this area took
                                // them, and Set up your phone never answered; Discord 2026-10-29)
                                if (win.phoneShown)
                                    return false;
                                if (x >= ground.width - (ground.bar?.width ?? 0))
                                    return false;
                                if (win.searching)
                                    return hitList.indexAt(x - hitList.x, y - hitList.y + hitList.contentY) < 0;
                                if (win.pictures)
                                    return pics.indexAt(x, y) < 0;
                                if (win.view === "columns")
                                    return !columnsView.overRow(x, y);
                                if (win.view === "gallery")
                                    return false;   // the gallery answers its own presses; the hidden list says nothing of it
                                if (win.view === "grid")
                                    return grid.indexAt(x + grid.contentX, y + grid.contentY) < 0;
                                // a day's heading is ground too: only the row under it is the file
                                const ly = y - list.y + list.contentY;
                                const row = list.itemAt(x - list.x, ly);
                                return !row || ly - row.y < row.headingHeight;
                            }
                            onPressed: mouse => {
                                win.closeActions?.();
                                if (!ground.onGround(mouse.x, mouse.y)) {
                                    mouse.accepted = false;
                                    return;
                                }
                                K.Kit.focusVisible = false;
                                keys.forceActiveFocus();
                                K.Kit.focusVisible = false;
                                bandX = mouse.x; bandY = mouse.y; banding = false;
                            }
                            // a drag on the ground draws a band; rows under it are the selection
                            onPositionChanged: mouse => {
                                if (!pressed || !(pressedButtons & Qt.LeftButton))
                                    return;
                                if (!banding && Math.abs(mouse.x - bandX) + Math.abs(mouse.y - bandY) < 6)
                                    return;
                                banding = true;
                                const top = Math.min(bandY, mouse.y), bottom = Math.max(bandY, mouse.y);
                                band.x = Math.min(bandX, mouse.x); band.y = top;
                                band.width = Math.abs(mouse.x - bandX); band.height = bottom - top;
                                win.selectBand(top, bottom, Math.min(bandX, mouse.x), Math.max(bandX, mouse.x));
                            }
                            onReleased: mouse => {
                                if (banding) { banding = false; return; }
                                if (mouse.button === Qt.RightButton) {
                                    actions.targetPath = "";
                                    actions.model = win.folderActions;
                                    const pos = ground.mapToItem(body, mouse.x, mouse.y);
                                    win.openActionsAt(pos.x, pos.y);
                                } else if (mouse.button === Qt.LeftButton) {
                                    win.clearSelection();
                                }
                            }
                        }
                        Rectangle {
                            id: band
                            visible: ground.banding
                            color: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.85)
                            border.width: 1
                            border.color: Appearance.colors.colPrimary
                            radius: 4
                            z: 5
                        }
                        // What stands where the rows would be when there are none: one sentence, at most one action, the
                        // warning symbol for a failure; where the first row would start (the rows' symbols, 32 under the
                        // header's line), never centred. A folder still being read is not a state: the header's line is.
                        K.PageState {
                            id: pageState
                            // a removable drive's mount: /run/media/<user>/<label>, /media/<user>/<label>, /mnt/<label>
                            readonly property string drive: /^\/(?:run\/media\/[^/]+|media\/[^/]+|mnt)\/([^/]+)/.exec(win.folder)?.[1] ?? ""
                            x: Tacit.space.xl + Tacit.space.l - filesArea.x
                            y: Tacit.space.xxl   // under the view bar, as it was under the header's line
                            z: 6   // over the ground, so the action takes the click
                            maxWidth: Math.max(180, filesArea.width - x - 24)
                            visible: text.length > 0
                            failure: win.gone.length > 0 || win.unreadable
                            text: {
                                if (win.searching) {
                                    if (win.searchRunning || win.hits.length > 0 || win.phoneShown)
                                        return "";
                                    if (win.shelfShown)
                                        return "Nothing is parked on the shelf.";
                                    if (win.recentShown)
                                        return "Nothing in your home changed this week.";
                                    if (win.largeOld)
                                        return "No file over 100 MB has gone untouched for 90 days.";
                                    return `Nothing under ${Files.placeName(win.searchRoot)} matches “${win.searchQuery}”.`;
                                }
                                if (win.gone.length > 0)
                                    return pageState.drive.length > 0 ? `${pageState.drive} was removed. Plug it in again, then open it under Devices.`
                                        : `${Files.placeName(win.folder)} was moved or deleted.`;
                                if (win.unreadable)
                                    return `You don't have permission to look in ${Files.placeName(win.folder)}.`;
                                if (Files.cantList(win.folder).length > 0)   // in Columns its own column says it
                                    return win.view === "columns" ? "" : Files.cantList(win.folder);
                                if (folderModel.status !== FolderListModel.Ready || win.shownCount > 0)
                                    return "";
                                if (win.query.length > 0)
                                    return `Nothing here matches “${win.query}”.`;
                                if (win.filterActive && folderModel.total > 0)
                                    return win.filterSaid;
                                // in Columns the empty column says it, and the sentence, placed for the list, stood over the columns
                                if (!win.probed || win.view === "columns")
                                    return "";
                                if (win.atTrashRoot === true || win.folder === win.trashDir)
                                    return "Trash is empty.";
                                return win.inTrash === true ? "Nothing in this folder." : "Nothing in this folder. Drop files here to move them in.";
                            }
                            property string actionLabel: win.searching ? ""
                                : win.gone.length > 0 ? (pageState.drive.length > 0 ? "Go to Home" : `Go to ${Files.placeName(win.gone)}`)
                                : win.unreadable ? (win.historyIndex > 0 ? "Go back" : "Go to Home")
                                : win.query.length > 0 ? "Search the folders inside" : win.filterActive && folderModel.total > 0 && win.shownCount === 0 ? "Clear the filter" : ""
                            action: ""
                            onActivated: {
                                if (win.gone.length > 0)
                                    win.go(pageState.drive.length > 0 ? win.home : win.gone);
                                else if (win.unreadable)
                                    win.historyIndex > 0 ? win.back() : win.go(win.home);
                                else if (win.query.length > 0) {
                                    if (win.searchScope === "folder") win.searchScope = "subfolders";
                                    win.deepSearch(win.query);
                                }
                                else if (win.filterActive)
                                    win.clearFilter();
                            }
                        }
                        S.TButton {
                            id: pageStateAction
                            visible: pageState.visible && pageState.actionLabel.length > 0
                            x: pageState.x
                            y: pageState.y + pageState.implicitHeight + 14
                            z: 6
                            text: pageState.actionLabel
                            variant: "subtle"
                            onClicked: pageState.activated()
                        }
                    }

                    // ---------------------------------------------------- quiet 13px Stratum status footer
                    Rectangle {
                        visible: !win.phoneShown
                        Layout.fillWidth: true
                        Layout.leftMargin: 12
                        Layout.rightMargin: 12
                        height: 1
                        color: S.DS.hairlineSoft
                    }
                    RowLayout {
                        id: foot
                        Layout.fillWidth: true
                        Layout.leftMargin: 16
                        Layout.rightMargin: 16
                        Layout.preferredHeight: 32
                        spacing: 10
                        visible: !win.phoneShown
                        S.TText {
                            Layout.maximumWidth: parent.width - 140
                            text: win.statusLine
                            elide: Text.ElideRight
                            role: "meta"
                            size: 13
                            ink: win.activeJob?.state === "failed" || win.statusLine.startsWith("Can't") ? "risk" : "sec"
                        }
                        S.TButton { visible: win.activeJob !== null; text: "Stop"; variant: "word"; compact: true; onClicked: win.stopJob() }
                        S.TButton { visible: win.activeJob === null && win.undoJob.length > 0 && win.jobLine.length > 0; text: "Undo"; variant: "word"; compact: true; onClicked: win.undo() }
                        Item { Layout.fillWidth: true }
                        S.TText {
                            text: win.freeLine
                            role: "meta"
                            size: 12
                            tabular: true
                            ink: "meta"
                        }
                    }
                }

                // Plane 0-R: Stratum Inspector Sheet (FilesPreview or RenameSheet when batch renaming!)
                // Smooth 280ms OutCubic slide-reveal with latched inner width so preview content never reflow-thrashes mid-flight.
                Item {
                    id: inspectorPane
                    Layout.fillHeight: true
                    Layout.preferredWidth: Math.round(body.inspectorWidth)
                    Layout.rightMargin: body.inspectorWidth > 0.5 ? S.DS.sheetInset : 0
                    Layout.topMargin: body.sheetTop
                    Layout.bottomMargin: S.DS.sheetInset
                    visible: body.inspectorWidth > 0.5
                    clip: true

                    readonly property var multiMeta: {
                        if (!win.previewOpen || win.selectedPaths.length <= 1)
                            return { "summary": "", "thumb": "" };
                        const counts = ({});
                        let thumb = "";
                        for (let k = 0; k < folderModel.count; k++) {
                            const p = folderModel.get(k, "filePath");
                            if (!win.selectedMap[p]) continue;
                            const isD = folderModel.get(k, "fileIsDir");
                            const kd = isD ? "folder" : Things.kindOf(p);
                            const label = kd === "image" ? "image" : kd === "pdf" ? "PDF" : kd === "audio" ? "audio" : kd === "video" ? "video" : kd === "archive" ? "archive" : kd === "folder" ? "folder" : "file";
                            counts[label] = (counts[label] ?? 0) + 1;
                            if (thumb.length === 0 && kd === "image")
                                thumb = p;
                        }
                        const parts = Object.entries(counts)
                            .sort((a, b) => b[1] - a[1])
                            .slice(0, 3)
                            .map(([k, n]) => k === "audio" || k === "video" ? `${n} ${k}` : Voice.count(n, k));
                        return { "summary": parts.join(" · "), "thumb": thumb };
                    }
                    readonly property var twinStats: {
                        const keys = Object.keys(win.twins ?? ({}));
                        if (keys.length === 0) return { "count": 0, "bytes": 0, "first": "" };
                        let total = 0;
                        for (const p of keys) {
                            const idx = win.rowOf ? win.rowOf(p) : -1;
                            if (idx >= 0) total += (folderModel.get(idx, "fileSize") ?? 0);
                        }
                        return { "count": keys.length, "bytes": total, "first": keys[0] ?? "" };
                    }

                    FilesPreview {
                        id: previewColumn
                        width: Math.max(240, inspectorPane.width)
                        height: parent.height
                        readonly property real revealRatio: body.latchedInspectorW > 0
                            ? Math.max(0, Math.min(1, body.inspectorWidth / body.latchedInspectorW))
                            : 0
                        visible: !renameSheet.active && revealRatio > 0.78
                        opacity: Math.max(0, Math.min(1, (revealRatio - 0.78) / 0.22))
                        showLook: win.view !== "gallery"
                        path: win.previewPath
                        folder: win.folder
                        isDir: win.previewPath.length > 0 ? (folderModel.get(win.cursor, "fileIsDir") ?? false) : false
                        size: win.previewPath.length > 0 ? (folderModel.get(win.cursor, "fileSize") ?? 0) : 0
                        modified: win.previewPath.length > 0 ? (folderModel.get(win.cursor, "fileModified") ?? new Date(0)) : new Date(0)
                        count: folderModel.count
                        folderBytes: win.folderBytes
                        many: win.selectedPaths.length > 1 ? win.selectedPaths.length : 0
                        manyBytes: win.previewOpen && win.selectedPaths.length > 1 ? win.selectedBytesNow() : 0
                        selectedSummary: inspectorPane.multiMeta.summary
                        selectedThumb: inspectorPane.multiMeta.thumb
                        twinName: win.previewPath.length > 0 ? (win.twins[win.previewPath] ?? "") : ""
                        folderTwinCount: inspectorPane.twinStats.count
                        folderTwinBytes: inspectorPane.twinStats.bytes
                        onTrashTwin: if (win.previewPath.length > 0) win.run("trash", [win.previewPath])
                        onReviewTwin: {
                            const p = inspectorPane.twinStats.first;
                            if (p.length > 0) {
                                const idx = win.rowOf ? win.rowOf(p) : -1;
                                if (idx >= 0) { win.selectOnly(idx); win.currentView()?.positionViewAtIndex(idx, ListView.Contain); }
                            }
                        }
                        onParkCurrent: {
                            if (win.previewPath.length > 0) {
                                DropShelf.addItems([win.fileUrl(win.previewPath)]);
                                win.notice?.("Parked on the shelf");
                            }
                        }
                        onCompressMany: win.compressSelection()
                        actions: win.selectedPaths.length > 1 ? win.selectionActions : (win.previewPath.length > 0 ? win.actionsFor(win.cursor) : win.folderActions)
                        onMore: at => win.openMenuAt(at, previewColumn.overflowActs)
                    }

                    RenameSheet {
                        id: renameSheet
                        width: body.latchedInspectorW
                        height: parent.height
                        visible: active
                        opacity: Math.min(1, body.inspectorWidth / Math.max(80, body.latchedInspectorW * 0.65))
                        onApply: pairs => { win.run("renames", pairs.reduce((a, p) => a.concat(p), [])); win.leaveRename(); }
                        onCancelled: win.leaveRename()
                    }
                }
            }
        }

        // Hidden shim keeping legacy win.panelRoom binding zero-cost
        Item { id: panel; width: 0; height: 0; visible: false }

        // ---------------------------------------------------------------- actions
        // Click-away catcher under the context menu so any outside press closes it immediately
        MouseArea {
            id: awayCatcher
            anchors.fill: parent
            z: 25
            visible: actions.opened
            acceptedButtons: Qt.AllButtons
            onPressed: mouse => {
                win.closeActions();
                mouse.accepted = false;
            }
        }
        Popup {
            id: actions
            property var model: []
            property string targetPath: ""
            property real anchorX: 0
            property real anchorY: 0
            FontMetrics {
                id: actionsFm
                font.family: S.DS.fontMain
                font.pixelSize: Math.max(13, Math.round(14 * S.DS.fontScale))
            }
            readonly property real rowWidth: {
                let hasChevron = false;
                let maxW = 168;
                for (let i = 0; i < model.length; i++) {
                    const m = model[i];
                    if (!m || m.rule === true) continue;
                    if (m.chevron === true) hasChevron = true;
                    const trail = m.chevron === true ? 32 : 16;
                    const w = 38 + Math.ceil(actionsFm.advanceWidth(m.label ?? "")) + trail;
                    if (w > maxW) maxW = w;
                }
                const floorW = hasChevron ? win.actionWidth : 168;
                const avail = Math.max(150, body.width - 2 * padding - 16);
                return Math.min(Math.max(floorW, maxW), Math.min(380, avail));
            }
            padding: 6
            margins: 8
            focus: true
            closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
            onOpened: {
                const edge = 8;
                const maxX = Math.max(edge, body.width - actions.rowWidth - 2 * actions.padding - edge);
                if (actions.x > maxX) actions.x = maxX;
                actionsContent.forceActiveFocus();
            }
            onClosed: {
                actions.targetPath = "";
                if (win.editingIndex >= 0) {
                    win.focusInlineEdit();
                } else if (!win.editingPath && !renameSheet.active && !sheet.opened && !search.activeFocusInput) {
                    keys.forceActiveFocus();
                }
            }
            // it opens from the pointer, on the quick curves Praxis and Graphis use
            transformOrigin: Item.TopLeft
            enter: Transition {
                Anim { property: "opacity"; from: 0; to: 1; type: Anim.FastEffects }
                Anim { property: "scale"; from: 0.94; to: 1; type: Anim.FastSpatial }
            }
            exit: Transition { Anim { property: "opacity"; to: 0; type: Anim.FastEffects } }
            background: S.MaterialSurface {
                radius: S.DS.rGroup
                role: 2
                fillColor: Qt.alpha(S.DS.bgElevated, 0.96)
                edgeColor: "transparent"
            }
            contentItem: Column {
                id: actionsContent
                focus: true
                spacing: win.actionGap
                Keys.onEscapePressed: event => { actions.close(); event.accepted = true; }
                Repeater {
                    model: actions.model
                    delegate: Item {
                        required property var modelData
                        readonly property bool isRule: modelData.rule === true
                        readonly property bool risky: modelData.risky === true
                        width: actions.rowWidth
                        height: isRule ? 9 : win.actionLine
                        Rectangle {
                            visible: parent.isRule
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            height: 1
                            color: S.DS.hairlineSoft
                        }
                        Rectangle {
                            visible: !parent.isRule
                            anchors.fill: parent
                            radius: S.DS.rControl
                            color: actArea.pressed ? S.DS.washActive : actArea.containsMouse ? S.DS.washSubtle : "transparent"
                        }
                        S.TGlyph {
                            anchors.left: parent.left
                            anchors.leftMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            visible: !parent.isRule && !(modelData.icon ?? "")
                            text: modelData.glyph ?? ""
                            size: 17
                            ink: parent.risky ? "risk" : (actArea.containsMouse ? "main" : "sec")
                        }
                        IconImage {   // an application's own icon, when the row is an application
                            anchors.left: parent.left
                            anchors.leftMargin: 9
                            anchors.verticalCenter: parent.verticalCenter
                            visible: !parent.isRule && (modelData.icon ?? "").length > 0
                            implicitSize: 20
                            source: (modelData.icon ?? "").length > 0 ? Quickshell.iconPath(modelData.icon, "image-missing") : ""
                        }
                        S.TText {
                            visible: !parent.isRule
                            anchors.left: parent.left
                            anchors.leftMargin: 38
                            anchors.right: parent.right
                            anchors.rightMargin: modelData.chevron === true ? 28 : 10
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.label ?? ""
                            elide: Text.ElideRight
                            role: "row"
                            size: 14
                            wght: 460
                            ink: parent.risky ? "risk" : "main"
                        }
                        S.TGlyph {
                            visible: !parent.isRule && modelData.chevron === true
                            anchors.right: parent.right
                            anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            text: "chevron_right"
                            size: 16
                            ink: "meta"
                        }
                        MouseArea {
                            id: actArea
                            anchors.fill: parent
                            enabled: !parent.isRule
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onPressed: S.DS.markPointer()
                            onClicked: {
                                if (modelData.keepOpen !== true)
                                    actions.close();
                                modelData.run();
                            }
                        }
                    }
                }
            }
        }
    }

    // Picking for another app (Files.pick): a bar floating at the window's foot on a calm
    // elevated Stratum surface, not modal, so the list stays live. It names the app that asked;
    // Choose, the one primary button, appears once something is picked; Cancel sends an empty list.
    Item {
        id: pickBar
        parent: body
        z: 20
        visible: win.forPick && Files.picking !== null
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 40
        width: pickRow.implicitWidth + 36
        height: 52
        readonly property string asker: Files.picking?.asker ?? ""
        readonly property string wants: Files.picking?.dir === true ? "a folder" : "a file"

        S.MaterialSurface {
            anchors.fill: parent
            radius: S.DS.rGroup
            role: 2
            fillColor: Qt.alpha(S.DS.bgElevated, 0.96)
            edgeColor: S.DS.hairlineSoft
        }

        Row {
            id: pickRow
            anchors.centerIn: parent
            spacing: 12
            S.TGlyph {
                anchors.verticalCenter: parent.verticalCenter
                text: Files.picking?.dir === true ? "drive_folder_upload" : "upload_file"
                size: 19
                ink: "accent"
            }
            S.TText {
                anchors.verticalCenter: parent.verticalCenter
                text: pickBar.asker.length > 0 ? `${pickBar.asker} wants ${pickBar.wants}` : `Choose ${pickBar.wants}`
                role: "row"
                size: 14
                wght: 500
                ink: "main"
            }
            S.TText {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, 260)
                text: win.pickPaths.length === 0 ? (Files.picking?.dir === true ? "Pick a folder" : "Pick a file")
                    : win.pickPaths.length === 1 ? win.pickPaths[0].split("/").pop()
                    : `${win.pickPaths.length} files`
                elide: Text.ElideMiddle
                role: "row"
                size: 14
                ink: "sec"
                rightPadding: 4
            }
            Repeater {
                model: [{ "label": "Cancel", "accent": false }, { "label": "Choose", "accent": true }]
                delegate: S.TButton {
                    required property var modelData
                    // Choose appears once something is picked: never a faded button to read around
                    visible: !modelData.accent || win.pickPaths.length > 0
                    anchors.verticalCenter: parent.verticalCenter
                    text: modelData.label
                    variant: modelData.accent ? "primary" : "subtle"
                    pill: true
                    onClicked: win.pickDone(modelData.accent ? win.pickPaths : [])
                }
            }
        }
    }

    // A sheet at the foot of the list: one question, its lines, two or three answers. The
    // list stays readable behind it.
    Popup {
        id: sheet
        property string title: ""
        property var lines: []
        property var buttons: []
        property var rows: []       // choices as rows (Send to); empty for a question
        property int safe: 1        // the button Enter takes: never the one that destroys
        onAboutToShow: if (rows.length === 0 && buttons.length === 0) close()
        modal: true
        onOpened: sheetKeys.forceActiveFocus()
        onClosed: { keys.forceActiveFocus(); rows = []; safe = 1; }
        dim: false
        // a press beside it closes it as Esc does, answering nothing: Send to has no button to say no with
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        padding: 18
        x: Math.round((body.width - width) / 2)
        y: body.height - height - 48
        width: Math.min(460, body.width - 80)
        background: S.MaterialSurface {
            radius: S.DS.rGroup
            role: 2
            fillColor: Qt.alpha(S.DS.bgElevated, 0.96)
            edgeColor: S.DS.hairlineSoft
        }
        enter: Transition { NumberAnimation { property: "y"; from: body.height; duration: 220; easing.type: Easing.OutCubic } NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 160 } }
        exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: 120 } }
        contentItem: Column {
            id: sheetKeys
            spacing: 8
            focus: true
            Keys.onReturnPressed: { const b = sheet.buttons[sheet.safe]; sheet.close(); if (b) b.run(); }
            Keys.onEnterPressed: { const b = sheet.buttons[sheet.safe]; sheet.close(); if (b) b.run(); }
            S.TText {
                width: parent.width
                text: sheet.title
                wrapMode: Text.Wrap
                role: "section"
                size: 16
                wght: 580
                ink: "main"
            }
            Repeater {
                model: sheet.lines
                delegate: S.TText {
                    required property var modelData
                    width: parent.width
                    text: modelData
                    elide: Text.ElideMiddle
                    role: "row"
                    size: 14
                    ink: "sec"
                }
            }
            Repeater {
                model: sheet.rows
                delegate: Item {
                    required property var modelData
                    width: parent.width
                    height: 36
                    Rectangle {
                        anchors.fill: parent
                        radius: S.DS.rControl
                        color: rowArea.pressed ? S.DS.washActive : rowArea.containsMouse ? S.DS.washSubtle : "transparent"
                    }
                    S.TGlyph {
                        anchors.left: parent.left
                        anchors.leftMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData.glyph
                        size: 18
                        ink: rowArea.containsMouse ? "main" : "sec"
                    }
                    S.TText {
                        anchors.left: parent.left
                        anchors.leftMargin: 40
                        anchors.right: parent.right
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData.label
                        elide: Text.ElideRight
                        role: "row"
                        size: 14
                        wght: 460
                        ink: "main"
                    }
                    MouseArea {
                        id: rowArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onPressed: S.DS.markPointer()
                        onClicked: { sheet.close(); modelData.run(); }
                    }
                }
            }
            Item { width: 1; height: 6 }
            Row {
                anchors.right: parent.right
                spacing: 8
                Repeater {
                    model: sheet.buttons
                    delegate: S.TButton {
                        required property var modelData
                        text: modelData.label
                        variant: modelData.tone === "error" ? "risk" : "subtle"
                        pill: true
                        onClicked: { sheet.close(); modelData.run(); }
                    }
                }
            }
        }
    }

    // Unlock sheet for encrypted (BitLocker / LUKS) drives: borderless Stratum modal with inline error feedback.
    Popup {
        id: unlockSheet
        property var targetDev: null
        property bool revealSecret: false
        property bool unlocking: false
        property string errorText: ""
        property real shakeX: 0
        function askFor(dev) {
            targetDev = dev;
            revealSecret = false;
            unlocking = false;
            errorText = "";
            unlockInput.text = "";
            open();
            unlockInput.forceActiveFocus();
        }
        function submit() {
            const dev = targetDev;
            const key = unlockInput.text;
            if (!dev || key.length === 0 || unlocking)
                return;
            unlocking = true;
            errorText = "";
            Devices.unlock(dev.path, key, (mp, err) => {
                unlocking = false;
                if (mp && mp.length > 0) {
                    unlockInput.text = "";
                    close();
                    win.go(mp);
                    win.reason = "";
                } else {
                    errorText = (err && err.length > 0) ? err : "Could not unlock this drive.";
                    unlockInput.selectAll();
                    unlockInput.forceActiveFocus();
                    unlockShake.restart();
                }
            });
        }
        modal: true
        dim: true
        closePolicy: unlocking ? Popup.NoAutoClose : (Popup.CloseOnEscape | Popup.CloseOnPressOutside)
        onClosed: { unlockInput.text = ""; revealSecret = false; unlocking = false; errorText = ""; keys.forceActiveFocus(); }
        padding: 22
        x: Math.round((body.width - width) / 2)
        y: Math.round((body.height - height) * 0.42)
        width: Math.min(440, body.width - 80)
        Overlay.modal: Rectangle {
            color: Qt.alpha(Appearance.colors.colScrim, 0.42)
        }
        background: Rectangle {
            radius: S.DS.rGroup
            color: S.DS.bgElevated
            border.width: 0
        }
        enter: Transition {
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 150; easing.type: Easing.OutCubic }
            NumberAnimation { property: "scale"; from: 0.97; to: 1.0; duration: 180; easing.type: Easing.OutCubic }
        }
        exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: 110 } }
        SequentialAnimation {
            id: unlockShake
            NumberAnimation { target: unlockSheet; property: "shakeX"; to: -10; duration: 45 }
            NumberAnimation { target: unlockSheet; property: "shakeX"; to: 10; duration: 45 }
            NumberAnimation { target: unlockSheet; property: "shakeX"; to: -5; duration: 35 }
            NumberAnimation { target: unlockSheet; property: "shakeX"; to: 0; duration: 30 }
        }
        contentItem: Column {
            spacing: 14
            Row {
                width: parent.width
                spacing: 12
                S.TGlyph {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "lock"
                    size: 20
                    ink: unlockSheet.errorText.length > 0 ? "risk" : "accent"
                }
                Column {
                    width: parent.width - 32
                    spacing: 2
                    S.TText {
                        width: parent.width
                        text: unlockSheet.targetDev ? `Unlock ${Devices.nameFor(unlockSheet.targetDev)}` : "Unlock drive"
                        elide: Text.ElideRight
                        role: "section"
                        size: 16
                        wght: 560
                        ink: "main"
                    }
                    S.TText {
                        width: parent.width
                        text: unlockSheet.errorText.length > 0
                            ? unlockSheet.errorText
                            : (unlockSheet.targetDev && /^bitlocker$/i.test(unlockSheet.targetDev.fstype ?? "")
                                ? "Enter your BitLocker password or 48-digit recovery key."
                                : "Enter the password to unlock this drive.")
                        wrapMode: Text.Wrap
                        role: "row"
                        size: 13
                        ink: unlockSheet.errorText.length > 0 ? "risk" : "sec"
                    }
                }
            }
            Item {
                width: parent.width
                height: 44
                transform: Translate { x: unlockSheet.shakeX }
                Rectangle {
                    anchors.fill: parent
                    radius: S.DS.rControl
                    color: unlockSheet.errorText.length > 0
                        ? Qt.alpha(S.DS.risk, 0.14)
                        : (unlockInput.activeFocus ? S.DS.washHover : S.DS.washWell)
                    border.width: 0
                    Behavior on color { ColorAnimation { duration: 120 } }
                }
                TextInput {
                    id: unlockInput
                    enabled: !unlockSheet.unlocking
                    renderType: Text.NativeRendering
                    anchors.left: parent.left
                    anchors.leftMargin: 14
                    anchors.right: revealToggle.left
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    echoMode: unlockSheet.revealSecret ? TextInput.Normal : TextInput.Password
                    color: S.DS.inkMain
                    selectionColor: Qt.alpha(S.DS.accent, 0.28)
                    selectedTextColor: S.DS.inkMain
                    font.family: S.DS.fontMain
                    font.pixelSize: 14
                    clip: true
                    onTextChanged: if (unlockSheet.errorText.length > 0) unlockSheet.errorText = ""
                    Keys.onReturnPressed: unlockSheet.submit()
                    Keys.onEnterPressed: unlockSheet.submit()
                }
                S.TText {
                    anchors.left: unlockInput.left
                    anchors.verticalCenter: parent.verticalCenter
                    visible: unlockInput.text.length === 0
                    text: unlockSheet.targetDev && /^bitlocker$/i.test(unlockSheet.targetDev.fstype ?? "")
                        ? "Password or recovery key"
                        : "Password"
                    size: 14
                    ink: "faint"
                }
                S.TButton {
                    id: revealToggle
                    anchors.right: parent.right
                    anchors.rightMargin: 6
                    anchors.verticalCenter: parent.verticalCenter
                    icon: unlockSheet.revealSecret ? "visibility_off" : "visibility"
                    variant: "word"
                    compact: true
                    enabled: !unlockSheet.unlocking
                    tooltip: unlockSheet.revealSecret ? "Hide" : "Show"
                    onClicked: unlockSheet.revealSecret = !unlockSheet.revealSecret
                }
            }
            Row {
                anchors.right: parent.right
                spacing: 8
                S.TButton {
                    text: "Cancel"
                    variant: "word"
                    pill: true
                    enabled: !unlockSheet.unlocking
                    onClicked: unlockSheet.close()
                }
                S.TButton {
                    text: unlockSheet.unlocking ? "Unlocking…" : "Unlock"
                    variant: "primary"
                    pill: true
                    enabled: unlockInput.text.length > 0 && !unlockSheet.unlocking
                    onClicked: unlockSheet.submit()
                }
            }
        }
    }

    // a header tool: a glyph, on a wash while it is the one in use (the view) or on (hidden files)
    component ToolGlyph: Item {
        id: tg
        property string glyph: ""
        property string tip: ""
        property bool on: false
        signal activated()
        width: 30
        height: 30
        Rectangle {
            anchors.fill: parent
            radius: 8
            color: ColorUtils.transparentize(Appearance.m3colors.m3onSurface, tg.on ? 0.88 : tgArea.containsMouse ? 0.95 : 1)
            Behavior on color { ColorAnimation { duration: 90 } }
        }
        MaterialSymbol {
            anchors.centerIn: parent
            text: tg.glyph
            iconSize: 18
            color: tg.on || tgArea.containsMouse ? Tacit.inkMain : Tacit.inkSec
        }
        MouseArea { id: tgArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: tg.activated() }
        StyledToolTip { text: tg.tip; extraVisibleCondition: tgArea.containsMouse }
    }
    // a header tool that says its state in a word (the order); narrow, only its glyph
    component ToolWord: Item {
        id: tw
        property string text: ""
        property string glyph: ""
        property string tip: ""
        property bool compact: false
        signal activated()
        width: tw.compact ? 30 : twRow.implicitWidth + 18
        height: 30
        Rectangle {
            anchors.fill: parent
            radius: 8
            color: ColorUtils.transparentize(Appearance.m3colors.m3onSurface, twArea.containsMouse ? 0.95 : 1)
            Behavior on color { ColorAnimation { duration: 90 } }
        }
        Row {
            id: twRow
            anchors.centerIn: parent
            spacing: 6
            MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: tw.glyph; iconSize: 18; color: twArea.containsMouse ? Tacit.inkMain : Tacit.inkSec }
            StyledText { anchors.verticalCenter: parent.verticalCenter; visible: !tw.compact; text: tw.text; font.pixelSize: 14; color: twArea.containsMouse ? Tacit.inkMain : Tacit.inkSec }
        }
        MouseArea { id: twArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: tw.activated() }
        StyledToolTip { text: tw.compact ? `${tw.tip}: ${tw.text}` : tw.tip; extraVisibleCondition: twArea.containsMouse }
    }

    component HeaderButton: S.TButton {
        id: hb
        property string glyph: ""
        signal activated
        icon: hb.glyph
        variant: "word"
        pill: true
        onClicked: hb.activated()
    }
}
