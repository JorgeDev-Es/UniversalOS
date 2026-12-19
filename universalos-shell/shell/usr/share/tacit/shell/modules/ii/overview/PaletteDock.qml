pragma ComponentBehavior: Bound

import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets

/**
 * The dock (dock18): the palette's bottom row while nothing is searched (SearchWidget.qml).
 * Programs as symbol + name pills, open ones on a 36 px wash, the one you are in stepped brighter
 * with Praxis's sand tick traveling in the tray beneath it; a filled "Search" pill as tall as a
 * wash waits at the end (SearchWidget draws and morphs it). Pointer over a closed program lights
 * its ink only — a pill wash always means open.
 *
 * Right-click opens a docked slab menu over its pill (DockSlabs.qml): closed apps offer Open +
 * Remove from dock; open apps offer New window, Remove from dock (or Keep in dock), and Quit.
 * Removing a pinned app keeps its gap briefly while an inline Undo note waits right over it.
 *
 * Pinned programs never shift when an unpinned program starts: `baseWidth` exposes the pinned
 * section + Search pill width so SearchWidget anchors the left edge and grows rightward.
 */
Item {
    id: root

    property real maxWidth: 880
    // how far the dock still is from where it rests while it slides in (SearchWidget's slide), so the window band can
    // name a button's place before the dock has arrived
    property real restOffset: 0
    // where the search pill stands, in this item's x: programs fade where it has passed over them
    property real discX: width
    // width of the circular search cap at the dock's end (supplied by SearchWidget's disc)
    property real searchPillWidth: 36
    // whether the dock currently holds keyboard focus (keeps the tray tick at full brightness)
    property bool dockKeys: false
    // the peek, above the row (SearchWidget draws it)
    readonly property bool peeking: root.peekEntry !== null
    signal opened

    readonly property real rowHeight: 62
    readonly property int tile: 44
    readonly property real insetX: 13
    readonly property real insetY: 9
    readonly property real pillSpacing: root.tier === 2 ? 6 : 12
    readonly property real looseGap: 24
    readonly property real discSpace: root.searchPillWidth + 14
    readonly property real leftOpticalTrim: 11

    implicitWidth: programRow.width + root.insetX * 2 + root.discSpace - root.leftOpticalTrim
    implicitHeight: root.rowHeight

    // Width of the pinned section + Search pill + insets, excluding unpinned running programs.
    // SearchWidget centers this width so pinned pills stay fixed when an unpinned app starts.
    readonly property real pinnedRowWidth: {
        let w = 0, n = 0;
        for (let i = 0; i < measures.count; i++) {
            const m = measures.itemAt(i);
            if (!m || !m.pinned)
                continue;
            if (n > 0)
                w += root.pillSpacing;
            w += m.shownWidth;
            n++;
        }
        return w;
    }
    readonly property real baseWidth: root.pinnedRowWidth + root.insetX * 2 + root.discSpace - root.leftOpticalTrim

    function pillGeometryFor(appId) {
        for (let i = 0; i < programRow.children.length; i++) {
            const child = programRow.children[i];
            if (child.appId && child.appId === appId)
                return { "x": programRow.x + child.x + child.bodyX, "width": child.bodyWidth };
        }
        return { "x": root.width / 2 - 22, "width": 44 };
    }

    // where the program peeked sits, in this item's x: the peek grows out of it and sinks back into it
    readonly property var peekPill: root.shownEntry ? root.pillGeometryFor(root.shownEntry.appId) : ({ "x": root.width / 2 - 22, "width": 44 })

    // ------------------------------------------------------------- programs
    // While an inline Undo note is active after removing a pinned app, keep a transparent gap
    // placeholder at its exact pinned slot so neighbors stay still until Undo expires or restores it.
    readonly property var programs: {
        const list = TaskbarApps.apps.filter(app => app.appId !== "SEPARATOR");
        if (!root.undoRemoved)
            return list;
        const out = list.slice();
        let pinnedCount = 0;
        for (let i = 0; i < out.length; i++) {
            if (out[i].pinned)
                pinnedCount++;
        }
        const at = Math.max(0, Math.min(root.undoRemoved.index, pinnedCount));
        out.splice(at, 0, {
            "appId": "__undo_gap__",
            "pinned": true,
            "toplevels": [],
            "undoGap": true,
            "gapWidth": root.undoRemoved.pillWidth
        });
        return out;
    }

    // the pills are kept by program, not rebuilt, when a window opens or closes and programs is a new array
    ScriptModel {
        id: programModel
        values: root.programs
        objectProp: "appId"
    }

    // Tacit's own programs carry Tacit's names and native TacitSymbols glyphs; any other program shows its own icon
    readonly property var known: ({
            "org.quickshell": { "name": "Pinax", "symbol": "folder" },
            "quiet-files": { "name": "Pinax", "symbol": "folder" },
            "files": { "name": "Pinax", "symbol": "folder" },
            "praxis": { "name": "Praxis", "symbol": "diamond" },
            "claude": { "name": "Praxis", "symbol": "diamond" },
            "claude-app": { "name": "Praxis", "symbol": "diamond" },
            "browser": { "name": "Thyris", "symbol": "globe" },
            "browser-cef": { "name": "Thyris", "symbol": "globe" },
            "thyris": { "name": "Thyris", "symbol": "globe" },   // the package's entry id (installed systems)
            "viewer": { "name": "Viewer", "symbol": "photo" },
            "tacit-viewer": { "name": "Viewer", "symbol": "photo" },
            "graphis": { "name": "Graphis", "symbol": "code" },
            "graphis-file": { "name": "Graphis", "symbol": "code" },
            "settings": { "name": "Settings", "symbol": "tune" },
            "tacit-settings": { "name": "Settings", "symbol": "tune" },
            "activity": { "name": "Activity", "symbol": "pulse" },
            "store": { "name": "Apps", "symbol": "grid_view" },
            "tacit-store": { "name": "Apps", "symbol": "grid_view" },
            "help": { "name": "Help", "symbol": "help" },
            "tacit-help": { "name": "Help", "symbol": "help" },
            "foot": { "name": "Terminal", "symbol": "terminal" }
        })

    // A program's menu entry as the entries are now. A lookup is a plain call, so a name bound to it alone kept what it
    // first found for the whole session: the id made readable when the dock was made before the entries were first
    // read (at sign-in), the old name after the app was reinstalled or an Apps launcher took its place. The revision
    // is read only to tie each name to every new read.
    property int entriesRead: 0
    Connections {
        target: DesktopEntries
        function onApplicationsChanged() {
            root.entriesRead++;
        }
    }
    function entryFor(appId) {
        const revision = root.entriesRead;
        const exact = DesktopEntries.byId(appId);
        if (exact)
            return exact;
        // a window's class that two launchers declare (an app and its URL handler): the one in the menus, the shorter
        // id first, where Quickshell's lookup gave whichever its table held first
        const cls = String(appId).toLowerCase();
        const shown = Array.from(DesktopEntries.applications.values).filter(e => (e.startupClass ?? "").toLowerCase() === cls)
            .sort((a, b) => a.id.length - b.id.length || (a.id < b.id ? -1 : 1));
        return shown[0] ?? DesktopEntries.heuristicLookup(appId);
    }
    // Quickshell reads the menu entries only when something first asks for their list, and a lookup before that
    // finds nothing: on a fresh session the first click on a closed program did nothing (2026-10-29). Asked at start.
    readonly property int entryCount: DesktopEntries.applications.values.length
    // A program's own name; when its menu entry cannot be found, its id made readable ("brave-browser" is Brave,
    // "app.zen_browser.zen" is Zen), never the raw id
    function nameFor(appId) {
        const known = root.known[appId]?.name ?? root.entryFor(appId)?.name;
        if (known) return known;
        const words = String(appId).split(".").pop().split(/[-_]+/).filter(w => w.length && !/^(browser|desktop|app|bin|stable)$/i.test(w));
        const pretty = (words.length ? words : [String(appId)]).map(w => w.charAt(0).toUpperCase() + w.slice(1)).join(" ");
        return pretty;
    }

    // Whether a closed program has a launcher we can start (built-ins or a desktop entry, or before entries load)
    function canOpen(entry) {
        if (!entry || entry.undoGap)
            return false;
        const id = entry.appId;
        if (id === "org.quickshell" || id === "settings")
            return true;
        if (root.entryCount === 0)
            return true;
        return root.entryFor(id) !== null;
    }

    // the program just asked to start, until its window is there (or a minute at most)
    property string launching: ""
    Timer { id: launchTimer; interval: 60000; onTriggered: root.launching = "" }
    Connections {
        target: AppScope
        function onStartFailed(entryId) {
            if (root.launching !== "" && root.entryFor(root.launching)?.id === entryId) {
                root.launching = "";
                launchTimer.stop();
            }
        }
    }
    // 0 every name, 1 open programs only, 2 symbols only
    readonly property int tier: {
        const room = root.maxWidth - root.insetX * 2 - root.discSpace;
        let full = 0, openOnly = 0, looseSeen = false;
        for (let i = 0; i < measures.count; i++) {
            const m = measures.itemAt(i);
            if (!m)
                continue;
            const gap = (!m.pinned && !looseSeen && i > 0) ? root.looseGap : 0;
            if (!m.pinned)
                looseSeen = true;
            const sp = i > 0 ? 12 : 0;
            full += sp + gap + m.fullWidth;
            openOnly += sp + gap + (m.open || m.undoGap ? m.fullWidth : root.tile);
        }
        return full <= room ? 0 : (openOnly <= room ? 1 : 2);
    }
    Repeater {
        id: measures
        model: programModel
        S.TText {
            required property var modelData
            readonly property bool undoGap: Boolean(modelData.undoGap)
            readonly property bool pinned: Boolean(modelData.pinned)
            readonly property bool open: !undoGap && modelData.toplevels.length > 0
            readonly property bool named: !undoGap && (root.tier === 0 || (root.tier === 1 && open))
            readonly property real fullWidth: undoGap ? (modelData.gapWidth ?? root.tile) : (22 + 8 + implicitWidth + 24)
            readonly property real shownWidth: undoGap ? (modelData.gapWidth ?? root.tile) : (named ? fullWidth : root.tile)
            visible: false
            text: undoGap ? "" : root.nameFor(modelData.appId)
            role: "row"
            size: 14
            wght: 500
        }
    }

    // Per-app last-activated window tracking so multi-window cycling works even when the Dock
    // holds keyboard focus and Wayland reports `t.activated === false` on every toplevel.
    property var lastActivatedByApp: ({})
    property string lastCycleAppId: ""
    property double lastCycleAt: 0

    function activate(app) {
        if (!app || app.undoGap)
            return;
        // the windows the window band hid come back, all of them, each to its own place (the last one in front); held
        // windows are never cycled through
        const hidden = app.toplevels.filter(t => WindowBand.heldAs(t) === "hidden" || WindowBand.strayHidden(t));
        // a window still on its way into the dock comes back out as soon as it lands
        const folding = app.toplevels.filter(t => WindowBand.heldAs(t) === "folding");
        if (hidden.length > 0 || folding.length > 0) {
            if (hidden.length > 0)
                WindowBand.reopenAll(hidden.map(t => WindowBand.addressOf(t)));
            for (const t of folding)
                WindowBand.reopenWhenHidden(WindowBand.addressOf(t));
            root.opened();
            return;
        }
        const windows = app.toplevels.filter(t => WindowBand.heldAs(t) === "");
        if (windows.length === 0) {
            root.launch(app.appId);
            return;
        }
        // again: the next window of the same program. When Dock holds keyboard focus, Wayland
        // clears `t.activated`; fall back to HyprlandData focusHistoryID and per-app tracking.
        const active = windows.findIndex(t => t.activated);
        const now = Date.now();
        const addrOf = t => {
            if (typeof WindowBand === "undefined" || typeof WindowBand.addressOf !== "function")
                return "";
            const a = WindowBand.addressOf(t);
            return typeof a === "string" ? a : "";
        };
        const hasHypr = typeof HyprlandData !== "undefined" && Array.isArray(HyprlandData?.windowList);
        let mruIdx = -1;
        let mruId = Number.MAX_SAFE_INTEGER;
        if (hasHypr) {
            for (let i = 0; i < windows.length; i++) {
                const c = HyprlandData.clientForToplevel(windows[i]);
                if (c && typeof c.focusHistoryID === "number" && c.focusHistoryID >= 0 && c.focusHistoryID < mruId) {
                    mruId = c.focusHistoryID;
                    mruIdx = i;
                }
            }
        }
        let targetIdx = 0;
        if (active >= 0) {
            targetIdx = (active + 1) % windows.length;
        } else if (windows.length > 1) {
            const trackedMap = typeof root.lastActivatedByApp === "object" && root.lastActivatedByApp !== null ? root.lastActivatedByApp : null;
            const trackedAddr = trackedMap ? (trackedMap[app.appId] ?? "") : "";
            const trackedIdx = trackedAddr.length > 0 ? windows.findIndex(t => addrOf(t) === trackedAddr) : -1;
            const rapidSameApp = root.lastCycleAppId === app.appId && (now - (root.lastCycleAt || 0)) < 250;
            if (rapidSameApp && trackedIdx >= 0) {
                targetIdx = (trackedIdx + 1) % windows.length;
            } else if (mruId === 0 && mruIdx >= 0) {
                targetIdx = (mruIdx + 1) % windows.length;
            } else if (root.lastHereAppId === app.appId && (trackedIdx >= 0 || mruIdx >= 0)) {
                const base = trackedIdx >= 0 ? trackedIdx : mruIdx;
                targetIdx = (base + 1) % windows.length;
            } else if (mruIdx >= 0) {
                targetIdx = mruIdx;
            } else if (trackedIdx >= 0) {
                targetIdx = trackedIdx;
            }
        }
        const chosen = windows[targetIdx];
        const chosenAddr = addrOf(chosen) || (hasHypr ? (HyprlandData.clientForToplevel(chosen)?.address ?? "") : "");
        if (typeof root.lastActivatedByApp === "object" && root.lastActivatedByApp !== null) {
            if (chosenAddr.length > 0)
                root.lastActivatedByApp[app.appId] = chosenAddr;
        }
        root.lastCycleAppId = app.appId;
        root.lastCycleAt = now;
        root.reset();
        root.opened();
        if (chosenAddr.length > 0 && typeof WM !== "undefined" && typeof WM.focusWindow === "function")
            WM.focusWindow(chosenAddr);
        else
            chosen.activate();
    }

    function launch(appId) {
        root.launching = appId;
        launchTimer.restart();
        if (appId === "org.quickshell")
            Files.openNew();
        else if (appId === "settings")
            SettingsApp.open("");
        else {
            const entry = root.entryFor(appId);
            if (entry) {
                PaletteFrecency.record(`app:${entry.id}`);
                AppScope.launch(entry);
            } else {
                root.launching = "";
                launchTimer.stop();
                // nothing to start it with (removed in Apps): a closed pin opens its menu, "Remove from dock", where the
                // click did nothing. Once the entries are read only, since every lookup fails before; the keys keep their place.
                const app = root.programs.find(a => a.appId === appId);
                if (app && app.pinned && app.toplevels.length === 0 && root.entryCount > 0) {
                    const at = root.focusIndex;
                    root.openMenu(app);
                    root.focusIndex = at;
                    return;
                }
            }
        }
        root.opened();
    }

    // ------------------------------------------------------------- the keyboard
    // Opened with Super, the dock takes the keyboard: Left/Right move a soft sand wash across the
    // programs, Enter opens the one it is on. -1 is none (typing goes to the search instead).
    property int focusIndex: -1
    function moveFocus(delta) {
        const count = root.programs.length;
        if (count === 0)
            return;
        let next = root.focusIndex < 0 ? (delta > 0 ? 0 : count - 1) : root.focusIndex + delta;
        while (next >= 0 && next < count && root.programs[next]?.undoGap)
            next += delta > 0 ? 1 : -1;
        if (next < 0 || next >= count || root.programs[next]?.undoGap)
            return;
        root.focusIndex = next;
        root.rest(root.programs[root.focusIndex]);
    }
    function openFocused() {
        const app = root.programs[root.focusIndex];
        if (app && !app.undoGap)
            root.activate(app);
    }
    // The keys for what the pointer does with a pill: Shift+Enter is the middle click (a new window), Ctrl+P the
    // right click (pin or unpin), Alt+Left/Right the drag. The wash stays on the program when the row re-forms.
    function keepFocusOn(appId) {
        const was = root.focusIndex;
        Qt.callLater(() => {
            const at = root.programs.findIndex(app => app.appId === appId);
            root.focusIndex = at >= 0 ? at : Math.min(was, root.programs.length - 1);
        });
    }
    function launchFocused() {
        const app = root.programs[root.focusIndex];
        if (app && !app.undoGap)
            root.launch(app.appId);
    }
    function togglePinFocused() {
        const app = root.programs[root.focusIndex];
        if (!app || app.undoGap)
            return;
        TaskbarApps.togglePin(app.appId);
        root.keepFocusOn(app.appId);
    }
    function openMenuFocused() {
        const app = root.programs[root.focusIndex];
        if (!app || app.undoGap)
            return;
        const at = root.focusIndex;
        root.openMenu(app);
        root.focusIndex = at;
    }
    function moveFocusedBy(delta) {
        const app = root.programs[root.focusIndex];
        if (!app || app.undoGap || !app.pinned)
            return;
        const pins = (Config.options.dock.pinnedApps ?? []).slice();
        const from = pins.findIndex(id => id.toLowerCase() === app.appId);
        const to = from + delta;
        if (from < 0 || to < 0 || to >= pins.length)
            return;
        pins.splice(to, 0, pins.splice(from, 1)[0]);
        Config.options.dock.pinnedApps = pins;
        root.keepFocusOn(app.appId);
    }

    // ------------------------------------------------------------- reordering
    // A pinned pill is carried by the pointer. The row makes its room as it goes: the pills between it and
    // the place it would take slide over by its own width, so it is not laid on top of them. Let go, and it
    // settles into that place before the order is written. The pills are kept, not rebuilt, so writing it moves
    // them to their new places in the row: they take them at once, since each is already shown there.
    property string draggingId: ""
    property real dragOffset: 0
    property int dragFrom: -1      // its place among the pinned programs
    property int dragTo: -1        // the place it would take
    property real dragHome: 0      // its centre where it rests, in the row
    property real dragWidth: 0     // its width: the room the others make for it
    property bool landing: false   // let go: it is going into dragTo now
    property bool settling: false  // the order is written: the row takes it without moving anything again

    // Arrive, small (the guide's motion): it decelerates and ends still, so the pill reads as put down
    NumberAnimation {
        id: land
        target: root
        property: "dragOffset"
        duration: Appearance.animationCurves.smallDuration
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Appearance.animationCurves.emphasizedDecel
        onFinished: {
            if (root.landing)
                root.finishDrag();
        }
    }

    function beginDrag(appId, homeX, width) {
        root.reset();
        root.draggingId = appId;
        const pins = Config.options.dock.pinnedApps ?? [];
        root.dragFrom = pins.findIndex(id => id.toLowerCase() === appId.toLowerCase());
        root.dragTo = root.dragFrom;
        root.dragHome = homeX;
        root.dragWidth = width;
    }

    // The place the carried pill has reached: the other pinned pills it has come past. Half the way to a
    // neighbour's centre already counts, so a pill a little short of the neighbour is in its place; laid
    // exactly on the neighbour's centre was the whole way, and the hand had to overshoot to change the row.
    function slotFor(x) {
        let to = 0;
        for (let i = 0; i < programRow.children.length; i++) {
            const child = programRow.children[i];
            if (!child.appId || child.undoGap || !child.pinned || child.appId === root.draggingId)
                continue;
            const centre = child.x + child.width / 2;
            const reach = (root.dragWidth + child.width) / 2 + programRow.spacing;
            // the side the pill rests on: the room it gives is on the side it is coming from
            const bias = root.dragHome <= centre ? -reach / 2 : reach / 2;
            if (x > centre + bias)
                to++;
        }
        return to;
    }

    // the carried pill's centre where it comes to rest: the slots of the pills that keep their place up to
    // dragTo, then half its own width
    function landingOffset() {
        let x = 0, kept = 0;
        for (let i = 0; i < programRow.children.length; i++) {
            const child = programRow.children[i];
            if (!child.appId || child.undoGap || !child.pinned || child.appId === root.draggingId)
                continue;
            if (kept === root.dragTo)
                break;
            x += child.width + programRow.spacing;
            kept++;
        }
        return x + root.dragWidth / 2 - root.dragHome;
    }

    function cancelDrag() {
        land.stop();
        root.landing = false;
        root.draggingId = "";
        root.dragFrom = -1;
        root.dragTo = -1;
        root.dragHome = 0;
        root.dragWidth = 0;
        root.dragOffset = 0;
    }

    function finishDrag() {
        const appId = root.draggingId;
        const from = root.dragFrom;
        const to = root.dragTo;
        const pins = (Config.options.dock.pinnedApps ?? []).slice();
        const at = pins.findIndex(id => id.toLowerCase() === appId.toLowerCase());
        const write = appId.length > 0 && from >= 0 && to >= 0 && from !== to && at >= 0;
        root.settling = write;
        root.cancelDrag();
        if (!write)
            return;
        pins.splice(to, 0, pins.splice(at, 1)[0]);
        Config.options.dock.pinnedApps = pins;
    }

    // ------------------------------------------------------------- the menu & inline Undo
    // A right click (a two-finger tap) on a program raises a docked slab over its pill (DockSlabs.qml):
    // - closed installed app: Open, then (set apart) Remove from dock
    // - closed gone app (removed in Apps): Remove from dock
    // - open pinned app: New window, then (set apart) Remove from dock + Quit
    // - open unpinned app: New window + Keep in dock, then (set apart) Quit
    // Removing a pinned app keeps its gap briefly while an inline Undo note waits over it.
    property var menuEntry: null
    property var undoRemoved: null
    Timer {
        id: undoTimer
        interval: Tacit.motion.notice.ms
        onTriggered: root.commitUndo()
    }
    readonly property var menuPill: root.menuEntry ? root.pillGeometryFor(root.menuEntry.appId) : ({ "x": root.width / 2 - 22, "width": 44 })
    readonly property var undoPill: {
        if (!root.undoRemoved)
            return { "x": root.width / 2 - 22, "width": 44 };
        for (let i = 0; i < programRow.children.length; i++) {
            const child = programRow.children[i];
            if (child.undoGap)
                return { "x": programRow.x + child.x + child.bodyX, "width": child.bodyWidth };
        }
        return { "x": root.undoRemoved.pillX, "width": root.undoRemoved.pillWidth };
    }
    function menuActionsFor(entry) {
        if (!entry || entry.undoGap)
            return [];
        const appOpen = (entry.toplevels?.length ?? 0) > 0;
        const launchable = root.canOpen(entry);
        if (appOpen) {
            if (entry.pinned) {
                const items = [];
                if (launchable)
                    items.push({ "word": Translation.tr("New window"), "act": "new", "separated": false });
                items.push({ "word": Translation.tr("Remove from dock"), "act": "unpin", "separated": launchable });
                items.push({ "word": Translation.tr("Quit"), "act": "quit", "separated": false });
                return items;
            }
            const items = [];
            if (launchable)
                items.push({ "word": Translation.tr("New window"), "act": "new", "separated": false });
            items.push({ "word": Translation.tr("Keep in dock"), "act": "pin", "separated": false });
            items.push({ "word": Translation.tr("Quit"), "act": "quit", "separated": true });
            return items;
        }
        if (launchable) {
            return [
                { "word": Translation.tr("Open"), "act": "open", "separated": false },
                { "word": Translation.tr("Remove from dock"), "act": "unpin", "separated": true }
            ];
        }
        return [
            { "word": Translation.tr("Remove from dock"), "act": "unpin", "separated": false }
        ];
    }
    function commitUndo() {
        undoTimer.stop();
        root.undoRemoved = null;
    }
    function undoRemove() {
        const info = root.undoRemoved;
        if (!info)
            return;
        undoTimer.stop();
        root.undoRemoved = null;
        const pins = (Config.options.dock.pinnedApps ?? []).slice();
        const target = info.appId.toLowerCase();
        if (!pins.some(id => id.toLowerCase() === target)) {
            const at = Math.max(0, Math.min(info.index, pins.length));
            pins.splice(at, 0, info.rawId);
            Config.options.dock.pinnedApps = pins;
        }
    }
    function openMenu(app) {
        if (!app || app.undoGap)
            return;
        root.reset();
        root.menuEntry = app;
    }
    function menuAct(act) {
        const app = root.menuEntry;
        root.menuEntry = null;
        if (!app)
            return;
        if (act === "open") {
            root.activate(app);
        } else if (act === "new") {
            root.launch(app.appId);
        } else if (act === "quit") {
            // Graphis, the Viewer and Praxis only hide when closed and stay running: they quit themselves, asking about
            // unsaved work in their own window
            const own = ({ "graphis": "graphis", "viewer": "viewer", "praxis": "praxis" })[String(app.appId).toLowerCase()];
            if (own)
                Quickshell.execDetached([`${Directories.tacitBin}/tacit-app`, "call", own, "quit"]);
            else
                app.toplevels.slice().forEach(t => t.close());
        } else if (act === "pin") {
            TaskbarApps.togglePin(app.appId);
        } else if (act === "unpin") {
            const pins = typeof Config !== "undefined" ? (Config.options?.dock?.pinnedApps ?? []) : [];
            const idx = pins.findIndex(id => id.toLowerCase() === app.appId.toLowerCase());
            if (idx >= 0 && typeof undoTimer !== "undefined") {
                const geom = typeof root.pillGeometryFor === "function" ? root.pillGeometryFor(app.appId) : { "x": 0, "width": 44 };
                root.undoRemoved = {
                    "appId": app.appId,
                    "rawId": pins[idx],
                    "name": typeof root.nameFor === "function" ? root.nameFor(app.appId) : app.appId,
                    "index": idx,
                    "pillX": geom.x,
                    "pillWidth": geom.width
                };
                undoTimer.restart();
            }
            TaskbarApps.togglePin(app.appId);
        }
    }

    // ------------------------------------------------------------- the peek
    property var peekEntry: null
    property var peekCandidate: null
    property var shownEntry: null
    onPeekEntryChanged: {
        if (root.peekEntry !== null)
            root.shownEntry = root.peekEntry;
    }
    Timer {
        id: peekTimer
        interval: 300
        onTriggered: root.peekEntry = root.peekCandidate
    }
    // already peeking: another program is followed after a beat, so crossing one on the way up to
    // the peek does not take it over
    Timer {
        id: followTimer
        interval: 140
        onTriggered: root.peekEntry = root.peekCandidate
    }
    Timer {
        id: unpeekTimer
        interval: 260
        onTriggered: {
            root.peekEntry = null;
            root.peekCandidate = null;
        }
    }
    function rest(app) {
        unpeekTimer.stop();
        // a pill being carried (or settling) is arranging the row, not asking for a program's windows; an open menu stays
        // the one thing over the dock until it is put away
        if (root.draggingId !== "" || root.landing || root.menuEntry !== null)
            return;
        if (!app || app.undoGap || app.toplevels.length === 0) {
            peekTimer.stop();
            followTimer.stop();
            root.peekCandidate = null;
            if (root.peekEntry !== null)
                unpeekTimer.restart();
            return;
        }
        root.peekCandidate = app;
        if (root.peekEntry === app)
            followTimer.stop();
        else if (root.peekEntry !== null)
            followTimer.restart();
        else
            peekTimer.restart();
    }
    function leave() {
        peekTimer.stop();
        followTimer.stop();
        unpeekTimer.restart();
    }
    function hold() {
        unpeekTimer.stop();
    }
    function reset() {
        peekTimer.stop();
        followTimer.stop();
        unpeekTimer.stop();
        root.peekEntry = null;
        root.peekCandidate = null;
        root.focusIndex = -1;
        root.menuEntry = null;
        if (typeof root.commitUndo === "function")
            root.commitUndo();
        root.cancelDrag();
    }

    // Stratum Arena open washes (open subtle lift vs visibly stepped active-in-use wash, zero legacy M3 colors)
    readonly property color colWash: S.DS.washSubtle
    readonly property color colWashLit: S.DS.washActive
    readonly property color colSandWash: Qt.alpha(S.DS.accent, 0.16)

    // APCA-calibrated Stratum inks on Plane -1 cool dock bed: closed quiet, open a step up, hovered/in-use brightest.
    readonly property color groundDock: S.DS.baseCool
    readonly property color inkClosed: S.DS.inkMeta
    readonly property color inkClosedName: S.DS.inkSec
    readonly property color inkOpen: S.DS.inkSec
    readonly property color inkLit: S.DS.inkMain
    readonly property color inkHot: S.DS.inkMain

    // Track the last-used open program so the sand tick remains in the tray while the dock/menu holds focus
    property string lastHereAppId: ""
    readonly property string activeHereAppId: {
        for (let i = 0; i < root.programs.length; i++) {
            const p = root.programs[i];
            if (!p.undoGap && p.toplevels.some(t => t.activated && WindowBand.heldAs(t) === ""))
                return p.appId;
        }
        return "";
    }
    onActiveHereAppIdChanged: {
        if (root.activeHereAppId.length > 0) {
            root.lastHereAppId = root.activeHereAppId;
            const match = root.programs.find(p => !p.undoGap && p.appId === root.activeHereAppId);
            const activeTl = match?.toplevels.find(t => t.activated && WindowBand.heldAs(t) === "");
            if (activeTl && typeof WindowBand.addressOf === "function") {
                const addr = WindowBand.addressOf(activeTl);
                if (typeof addr === "string" && addr.length > 0)
                    root.lastActivatedByApp[root.activeHereAppId] = addr;
            }
        }
    }
    onProgramsChanged: {
        if (root.lastHereAppId.length === 0)
            return;
        const match = root.programs.find(p => !p.undoGap && p.appId === root.lastHereAppId);
        const stillLive = match && match.toplevels.some(t => WindowBand.heldAs(t) === "" && !WindowBand.strayHidden(t));
        if (!stillLive)
            root.lastHereAppId = "";
    }

    // the keyboard's place: a sculpted Stratum sand lift that slides between the programs
    S.MaterialSurface {
        id: focusWash
        readonly property Item over: root.focusIndex >= 0 ? (programRow.children[root.focusIndex] ?? null) : null
        x: programRow.x + (focusWash.over ? focusWash.over.x + focusWash.over.bodyX + 2 : 0)
        y: programRow.y + 4
        width: focusWash.over ? Math.max(0, focusWash.over.bodyWidth - 4) : root.tile - 4
        height: root.tile - 8
        role: 1
        radius: 18
        fillColor: root.colSandWash
        edgeColor: "transparent"
        hovered: true
        opacity: focusWash.over && !focusWash.over.undoGap ? 1 : 0
        Behavior on x {
            enabled: focusWash.opacity > 0
            Anim {
                type: Anim.EmphasizedSmall
            }
        }
        Behavior on width {
            Anim {
                type: Anim.EmphasizedSmall
            }
        }
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
        }
    }

    // Where you are (dock18): refined Ceramic Alabaster tick in the tray under the active (or last-used open) program.
    // One mark that travels to the program you go to, follows a dragged pill, and fades where Search sweeps.
    Rectangle {
        id: tick
        readonly property Item herePill: {
            for (let i = 0; i < programRow.children.length; i++)
                if (programRow.children[i].here)
                    return programRow.children[i];
            return null;
        }
        readonly property Item lastPill: {
            if (tick.herePill || root.lastHereAppId.length === 0)
                return null;
            for (let i = 0; i < programRow.children.length; i++) {
                const c = programRow.children[i];
                if (!c.undoGap && c.appId === root.lastHereAppId && c.open && !c.allHidden)
                    return c;
            }
            return null;
        }
        readonly property Item under: tick.herePill ?? tick.lastPill
        readonly property bool isCurrent: tick.herePill !== null
        // set at its first place, then it travels (it does not fly in from the dock's edge)
        property bool placed: false
        onUnderChanged: if (tick.under) Qt.callLater(() => tick.placed = true)
        z: 1
        width: 24
        height: 2.5
        radius: 1.25
        color: Tacit.accent
        y: programRow.y + root.tile + 3
        opacity: !tick.under ? 0 : tick.under.swept * (tick.isCurrent || root.dockKeys || root.menuEntry !== null ? 1 : 0.65)
        Binding on x {
            when: tick.under !== null
            value: tick.under
                ? programRow.x + tick.under.x + tick.under.bodyX + tick.under.bodyWidth / 2
                    + (tick.under.dragging ? root.dragOffset : 0) - tick.width / 2
                : 0
            restoreMode: Binding.RestoreNone
        }
        Behavior on x {
            enabled: tick.placed && !(tick.under?.dragging ?? false) && !root.settling
            Anim {
                type: Anim.Emphasized
            }
        }
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
        }
    }

    // the row (trimmed by leftOpticalTrim so first closed glyph aligns optically symmetric with the right Search pill margin)
    Row {
        id: programRow
        x: Math.max(2, root.insetX - root.leftOpticalTrim)
        y: root.insetY
        spacing: root.pillSpacing
        onPositioningComplete: root.settling = false
        move: Transition {
            enabled: !root.settling
            Anim {
                properties: "x"
                type: Anim.Emphasized
            }
        }

        Repeater {
            model: programModel
            Item {
                id: pill
                required property var modelData
                required property int index

                readonly property bool undoGap: Boolean(modelData.undoGap)
                readonly property string appId: modelData.appId
                readonly property bool pinned: Boolean(modelData.pinned)
                // the first program that is running but not pinned: a quiet hairline and generous gap before it
                readonly property bool firstLoose: !pill.undoGap && !pill.pinned && pill.index > 0 && Boolean(root.programs[pill.index - 1]?.pinned)
                readonly property bool here: !pill.undoGap && pill.modelData.toplevels.some(t => t.activated && WindowBand.heldAs(t) === "")
                readonly property bool starting: !pill.undoGap && root.launching === pill.appId && !pill.open
                readonly property bool hovered: !pill.undoGap && pillArea.containsMouse
                readonly property bool menuOpen: !pill.undoGap && root.menuEntry !== null && root.menuEntry.appId === pill.appId
                onOpenChanged: if (pill.open && root.launching === pill.appId) root.launching = ""
                // a window being closed by the window band is gone already; a hidden one still counts
                readonly property bool open: !pill.undoGap && modelData.toplevels.some(t => WindowBand.heldAs(t) !== "closed")
                // a window of it hidden by the band: a hollow tick says it is there to come back
                readonly property bool hasHidden: !pill.undoGap && modelData.toplevels.some(t => WindowBand.heldAs(t) === "hidden" || WindowBand.strayHidden(t))
                readonly property bool allHidden: pill.open && modelData.toplevels.every(t => WindowBand.heldAs(t) === "hidden" || WindowBand.heldAs(t) === "closed" || WindowBand.strayHidden(t))
                readonly property bool named: !pill.undoGap && (root.tier === 0 || (root.tier === 1 && pill.open))
                readonly property string symbol: pill.undoGap ? "" : (root.known[pill.appId]?.symbol ?? "")
                readonly property bool dragging: !pill.undoGap && root.draggingId === pill.appId
                readonly property real bodyX: pill.firstLoose ? root.looseGap : 0
                readonly property real bodyWidth: pill.undoGap ? (modelData.gapWidth ?? root.tile) : (pill.named ? pillContent.implicitWidth + 24 : root.tile)
                // fades where the Search pill has passed over it
                readonly property real swept: Math.max(0, Math.min(1, (root.discX + 22 - (pill.x + pill.bodyX + pill.bodyWidth / 2 - 30 + programRow.x)) / 60))

                width: pill.bodyWidth + pill.bodyX
                height: root.tile

                // the program whose windows the peek shows is lit a step brighter: the pill and the tab read as one
                readonly property bool peeked: !pill.undoGap && root.peeking && root.shownEntry?.appId === pill.appId
                // the window band's window is heading for this button: it opens as the slot that takes it
                readonly property bool bandTarget: !pill.undoGap && WindowBand.dropInto.length > 0 && WindowBand.dropInto === pill.appId
                onBandTargetChanged: if (pill.bandTarget) pill.reportBand()
                Component.onDestruction: if (pill.dragging) root.cancelDrag()
                Component.onCompleted: if (pill.bandTarget) pill.reportBand()
                // where it will rest, at once, and again once the dock has arrived
                function reportBand() {
                    const p = pillBody.mapToItem(null, 0, 0);
                    WindowBand.reportHide(p.x, p.y - root.restOffset, pillBody.width, pillBody.height, pill.QsWindow.window?.screen);
                    bandReport.restart();
                }
                // the window has landed in it: the button takes it with a small swell, and settles
                property bool taking: false
                Connections {
                    target: WindowBand
                    function onLanded(appId) {
                        if (!pill.undoGap && appId.length > 0 && appId === pill.appId) {
                            pill.taking = true;
                            takeEnd.restart();
                        }
                    }
                }
                Timer {
                    id: takeEnd
                    interval: 110
                    onTriggered: pill.taking = false
                }
                Timer {
                    id: bandReport
                    // once the dock has risen, so the place is where it will be
                    interval: 320
                    onTriggered: {
                        const p = pillBody.mapToItem(null, 0, 0);
                        WindowBand.reportHide(p.x, p.y, pillBody.width, pillBody.height, pill.QsWindow.window?.screen);
                    }
                }

                // dock18 hover & state rule:
                // - Pointer (or open menu) over a closed program lights its INK only — NO pill wash.
                // - A pill wash ALWAYS means open (or carried/drop-target during drag/window-band).
                // - In-use (here) or peeked steps up visibly in both wash and ink.
                readonly property bool carryHot: pill.dragging || pill.bandTarget
                readonly property bool closedLit: !pill.open && (pill.hovered || pill.menuOpen)
                readonly property bool lit: pill.open && (pill.here || pill.peeked || pill.menuOpen)
                readonly property color ink: pill.carryHot ? root.inkHot
                    : pill.lit ? root.inkLit
                    : pill.closedLit ? root.inkLit
                    : pill.open ? root.inkOpen
                    : root.inkClosed
                readonly property color labelInk: pill.carryHot ? root.inkHot
                    : pill.lit ? root.inkLit
                    : pill.closedLit ? root.inkLit
                    : pill.open ? root.inkOpen
                    : root.inkClosedName

                opacity: pill.undoGap ? 0 : pill.swept
                z: pill.dragging ? 2 : 0
                // the row makes room: the pills the carried one has passed slide over by its width
                readonly property real reorderShift: {
                    if (root.draggingId === "" || pill.dragging || pill.undoGap || !pill.pinned || root.dragTo < 0)
                        return 0;
                    const step = root.dragWidth + programRow.spacing;
                    if (root.dragTo > root.dragFrom && pill.index > root.dragFrom && pill.index <= root.dragTo)
                        return -step;
                    if (root.dragTo < root.dragFrom && pill.index >= root.dragTo && pill.index < root.dragFrom)
                        return step;
                    return 0;
                }
                transform: Translate {
                    x: pill.dragging ? root.dragOffset : pill.reorderShift
                    // carried, it follows the pointer with nothing in between; otherwise the room it made arrives
                    Behavior on x {
                        enabled: !pill.dragging && !root.settling
                        NumberAnimation {
                            duration: Appearance.animationCurves.smallDuration
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Appearance.animationCurves.emphasizedDecel
                        }
                    }
                    y: pill.dragging ? -Tacit.space.xs : 0
                    Behavior on y {
                        NumberAnimation {
                            duration: Appearance.animationCurves.smallDuration
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Appearance.animationCurves.emphasizedDecel
                        }
                    }
                }
                Behavior on width {
                    Anim {
                        type: Anim.Emphasized
                    }
                }

                // quiet hairline separating pinned programs from running unpinned ones (dock18)
                Rectangle {
                    visible: pill.firstLoose
                    x: (root.looseGap - root.pillSpacing) / 2
                    anchors.verticalCenter: parent.verticalCenter
                    width: 1
                    height: 18
                    color: S.DS.hairlineSoft
                }

                // the pill itself (sits after looseGap on firstLoose)
                Item {
                    id: pillBody
                    x: pill.bodyX
                    width: pill.bodyWidth
                    height: root.tile
                    visible: !pill.undoGap
                    // sunk a little while pressed, a hair raised while carried
                    scale: (0.92 + 0.08 * pill.swept) * (pill.dragging ? 1.06 : (pillArea.pressed ? 0.95 : 1)) * (pill.taking ? 1.08 : 1)
                    Behavior on scale { Anim { type: Anim.FastSpatial } }

                    // The wash (dock18): 36 px tall (4 px top/bottom inset), same height as the Search pill.
                    // Always transparent for closed programs (hover lights ink only).
                    Rectangle {
                        id: washRect
                        anchors.fill: parent
                        anchors.topMargin: 4
                        anchors.bottomMargin: 4
                        anchors.leftMargin: 2
                        anchors.rightMargin: 2
                        radius: 18
                        opacity: 0
                        color: pill.carryHot ? root.colSandWash
                            : pill.lit ? root.colWashLit
                            : pill.open ? root.colWash
                            : "transparent"
                        Behavior on color {
                            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                        }
                    }

                    // Borderless warm glass pill for open/carried apps (never painted on closed pills)
                    S.MaterialSurface {
                        anchors.fill: washRect
                        visible: pill.open || pill.carryHot
                        role: 1
                        radius: 18
                        fillColor: washRect.color
                        edgeColor: "transparent"
                        hovered: pill.lit || pill.hovered
                        pressed: pillArea.pressed
                    }

                    // hidden by the window band: the tick's hollow outline in the tray so the window has a way back
                    Rectangle {
                        visible: pill.hasHidden && !pill.here
                        x: (pillBody.width - width) / 2
                        y: root.tile + 2.5
                        width: 24
                        height: 2.5
                        radius: 1.25
                        color: "transparent"
                        border.width: 1
                        border.color: Tacit.accent
                    }

                    Row {
                        id: pillContent
                        anchors.centerIn: parent
                        spacing: 8
                        // a program starting breathes until its window is there (gated on window visibility)
                        opacity: pill.starting ? breath : 1
                        property real breath: 1
                        SequentialAnimation on breath {
                            running: pill.starting && root.visible && (pillContent.Window.window?.visible ?? true)
                            loops: Animation.Infinite
                            NumberAnimation { to: 0.45; duration: 650; easing.type: Easing.InOutSine }
                            NumberAnimation { to: 1; duration: 650; easing.type: Easing.InOutSine }
                        }
                        Item {
                            id: mark
                            width: 22
                            height: 22
                            anchors.verticalCenter: parent.verticalCenter
                            readonly property string iconPath: pill.symbol.length === 0 ? Quickshell.iconPath(AppSearch.guessIcon(pill.appId), true) : ""
                            S.TGlyph {
                                anchors.centerIn: parent
                                visible: pill.symbol.length > 0
                                text: pill.symbol
                                size: 21
                                color: pill.ink
                                Behavior on color {
                                    animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                                }
                            }
                            IconImage {
                                id: appIcon
                                anchors.centerIn: parent
                                visible: pill.symbol.length === 0 && mark.iconPath.length > 0
                                source: visible ? mark.iconPath : ""
                                implicitSize: 20
                            }
                            // no icon to be found: the program's initial, not an empty tile
                            S.TText {
                                anchors.centerIn: parent
                                visible: pill.symbol.length === 0 && mark.iconPath.length === 0
                                text: root.nameFor(pill.appId).charAt(0).toUpperCase()
                                role: "row"
                                size: 15
                                wght: 600
                                color: pill.ink
                            }
                        }
                        S.TText {
                            id: label
                            visible: pill.named
                            anchors.verticalCenter: parent.verticalCenter
                            opticalCenter: true
                            text: root.nameFor(pill.appId)
                            role: "row"
                            size: 14
                            // constant Medium weight (dock18) so opening or focusing never changes pill width
                            wght: 500
                            color: pill.labelInk
                            Behavior on color {
                                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                            }
                        }
                    }

                    // a closed program's name, above it while pointed at once names have had to go
                    Item {
                        id: nameTag
                        readonly property bool wanted: (pill.hovered || root.focusIndex === pill.index) && !pill.open && !pill.named && !pill.dragging
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.top
                        anchors.bottomMargin: 12
                        width: tagText.implicitWidth + 22
                        height: 28
                        opacity: 0
                        visible: opacity > 0
                        states: State { when: nameTag.wanted; PropertyChanges { nameTag.opacity: 1 } }
                        transitions: Transition {
                            SequentialAnimation {
                                PauseAnimation { duration: nameTag.wanted ? 250 : 0 }
                                Anim { property: "opacity"; type: Anim.FastEffects }
                            }
                        }
                        S.MaterialSurface {
                            anchors.fill: parent
                            role: 3
                            radius: S.DS.rControl
                            fillColor: S.DS.bgElevated
                            edgeColor: S.DS.hairlineSoft
                        }
                        S.TText {
                            id: tagText
                            anchors.centerIn: parent
                            text: root.nameFor(pill.appId)
                            role: "meta"
                            size: 13
                            wght: 500
                            ink: "main"
                        }
                    }

                    HoverHandler {
                        enabled: !pill.undoGap
                        cursorShape: pill.dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                    }

                    MouseArea {
                        id: pillArea
                        anchors.fill: parent
                        anchors.topMargin: -10
                        anchors.bottomMargin: -10
                        enabled: !pill.undoGap
                        hoverEnabled: true
                        cursorShape: pill.dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                        property real pressX: 0
                        property bool moved: false
                        onEntered: root.rest(pill.modelData)
                        onExited: root.leave()
                        onPressed: mouse => {
                            // the last one put down is still settling: let it land, and this press does nothing
                            if (root.landing) {
                                pillArea.moved = true;
                                root.finishDrag();
                                return;
                            }
                            // the pointer's place in the dock, not in the pill: once the pill is being dragged
                            // it is moved under the pointer, and its own coordinates subtract that move
                            pillArea.pressX = pillArea.mapToItem(root, mouse.x, mouse.y).x;
                            pillArea.moved = false;
                        }
                        onPositionChanged: mouse => {
                            if (!(pillArea.pressedButtons & Qt.LeftButton) || !pill.pinned)
                                return;
                            // measured in the pill's coordinates, the far end of the drag took the drag itself
                            // off and the sign flipped on every event: the pill ran left and right and left the
                            // dock. Mapped into the dock, the pointer's move is the move.
                            const dx = pillArea.mapToItem(root, mouse.x, mouse.y).x - pillArea.pressX;
                            if (!pillArea.moved && Math.abs(dx) > 6) {
                                pillArea.moved = true;
                                root.beginDrag(pill.appId, pill.x + pill.width / 2, pill.width);
                            }
                            if (!pillArea.moved)
                                return;
                            root.dragOffset = dx;
                            // the row opens the place the pill's centre has reached, while it is still carried
                            root.dragTo = root.slotFor(pill.x + pill.width / 2 + dx);
                        }
                        onReleased: mouse => {
                            if (!pill.dragging)
                                return;
                            // let go: it goes into that place first, then the order is written
                            root.landing = true;
                            land.to = root.landingOffset();
                            land.start();
                        }
                        onCanceled: root.cancelDrag()
                        onClicked: mouse => {
                            if (pillArea.moved)
                                return;
                            // a right click (a two-finger tap on a touchpad) opens the program's menu
                            if (mouse.button === Qt.RightButton) {
                                root.openMenu(pill.modelData);
                                return;
                            }
                            root.menuEntry = null;
                            root.commitUndo();
                            if (mouse.button === Qt.MiddleButton)
                                root.launch(pill.appId);
                            else
                                root.activate(pill.modelData);
                        }
                    }
                }
            }
        }
    }
}
