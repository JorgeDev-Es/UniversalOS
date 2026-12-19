import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import Qt.labs.synchronizer
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: overviewScope
    property bool dontAutoCancelSearch: false
    // Which prefix hotkey opened the palette, if any. One shared "opened by a hotkey" flag
    // made each of the four hotkeys read every other one as "pressed again, so close".
    property string prefixMode: ""
    // The palette (Super) and the workspace grid (Super+Tab) share this window but
    // never show at the same time.
    property bool paletteMode: true
    // The workspace sheet lives from its opening until it has shrunk back into the notch, so the
    // Loader keeps it (it used to follow overviewOpen and destroyed the sheet before the close ran).
    property bool gridAlive: false
    // shrinking back: the window stays up, without input, until OverviewWidget says it is closed
    readonly property bool gridClosing: gridAlive && !GlobalStates.overviewOpen
    // Back in the notch: the notch is shown again first, the sheet goes two frames later and its
    // window after that. Unmapped at once, the screen showed one empty frame before the notch.
    property bool sheetHome: false
    // The palette slides back into the bottom edge after a close: the window stays up, without
    // input, until SearchWidget says it is in (its `closed`), and the query is cleared only then,
    // so the results ride down with it instead of vanishing first.
    property bool paletteAlive: false
    // The dock: up while the bottom edge is touched (dockEdge below), or while the active desktop
    // is empty (owner 11-05 decision: dock shows while no window covers the desktop); dockAlive keeps
    // the window up while it slides back into the edge.
    property bool dockShown: false
    property bool dockAlive: false
    readonly property string focusedMonitorName: WM.focusedMonitor?.name ?? Hyprland.focusedMonitor?.name ?? ""
    readonly property bool desktopEmpty: {
        if (GlobalStates.screenLocked)
            return false;
        const fallbackWs = WM.activeWorkspace;
        const mon = WM.focusedMonitor?.name ?? Hyprland.focusedMonitor?.name ?? "";
        const ws = (mon.length > 0 ? WM.activeWorkspaceForMonitor(mon) : null) ?? fallbackWs;
        if (!ws || ws.id === undefined || ws.id === null)
            return false;
        if (WM.windowList.some(w => {
            if (w.workspaceId !== ws.id)
                return false;
            const held = WindowBand.held[WindowBand.norm(w.address)] ?? "";
            if (held === "hidden" || held === "closed")
                return false;
            const raw = HyprlandData.windowByAddress[w.address];
            if (raw && (raw.mapped === false || raw.hidden))
                return false;
            return true;
        })) {
            return false;
        }
        // Fallback while HyprlandData's initial async hyprctl poll is still in flight: if a live
        // Wayland toplevel is already mapped on this workspace, never treat the desktop as empty.
        if (WM.windowList.length === 0 && typeof ToplevelManager !== "undefined") {
            const tls = ToplevelManager.toplevels?.values;
            if (tls && typeof tls.length === "number" && tls.length > 0) {
                for (let i = 0; i < tls.length; i++) {
                    const held = typeof WindowBand.heldAs === "function" ? WindowBand.heldAs(tls[i]) : "";
                    if (held !== "hidden" && held !== "closed")
                        return false;
                }
            }
        }
        return true;
    }
    readonly property bool dockVisibleByDesktop: overviewScope.desktopEmpty && !overviewScope.gridAlive && !GlobalStates.screenLocked && (!GlobalStates.overviewOpen || overviewScope.paletteMode)
    readonly property bool effectiveDockShown: overviewScope.dockShown || overviewScope.dockVisibleByDesktop
    readonly property bool specialWorkspaceOpen: {
        const name = overviewScope.focusedMonitorName;
        const list = HyprlandData.monitors ?? [];
        const mon = name.length > 0 ? list.find(m => m.name === name) : list[0];
        return (mon?.specialWorkspace?.name ?? "") !== "";
    }
    readonly property bool otherShellKeyboardOpen: GlobalStates.sidebarRightOpen
        || GlobalStates.notificationCenterOpen
        || GlobalStates.settingsOpen
        || GlobalStates.dropShelfOpen
        || GlobalStates.desktopMenuOpen
        || GlobalStates.desktopWidgetKeyboardFocus
        || GlobalStates.sessionOpen
        || GlobalStates.overlayOpen
        || GlobalStates.wallpaperSelectorOpen
        || GlobalStates.regionSelectorOpen
        || GlobalStates.screenTranslatorOpen
        || GlobalStates.equalizerOpen
        || GlobalStates.mediaControlsOpen
        || GlobalStates.oskOpen
        || GlobalStates.windowSwitcherOpen
        || IslandController.keyboard
        || DesktopIcons.selected.length > 0
        || DesktopIcons.editing !== ""
        || (Notifications.popupList ?? []).some(n => n.hasInlineReply)
        || (Notifications.list ?? []).some(n => n.replyActive)
        || WindowBand.menu !== null
        || PolkitService.active
        || BluetoothAgent.asking
        || DialogBridge.asking
        || Files.picking !== null
    readonly property bool emptyDesktopReady: overviewScope.dockVisibleByDesktop
        && !GlobalStates.overviewOpen
        && !overviewScope.specialWorkspaceOpen
        && !overviewScope.otherShellKeyboardOpen
        && !searchWidget.dockMenuOpen
    // Hyprland 0.56.2 locks wl_pointer globally while any layer holds WlrKeyboardFocus.Exclusive,
    // blocking hover on Control Panel, Notch, Notifications, and Screen Corners. Pulse Exclusive
    // for 60 ms on focus entry so wl_keyboard enters immediately, then settle on OnDemand so
    // typing works immediately AND pointer routing stays 100% unlocked everywhere.
    readonly property bool wantsKeyboardFocus: GlobalStates.overviewOpen || overviewScope.emptyDesktopReady || searchWidget.dockMenuOpen
    property bool kbFocusPulse: false
    function triggerKbFocusPulse() {
        if (!overviewScope.wantsKeyboardFocus)
            return;
        overviewScope.kbFocusPulse = true;
        kbFocusPulseTimer.restart();
    }
    Timer {
        id: kbFocusPulseTimer
        interval: 60
        onTriggered: overviewScope.kbFocusPulse = false
    }
    onWantsKeyboardFocusChanged: {
        if (overviewScope.wantsKeyboardFocus) {
            overviewScope.triggerKbFocusPulse();
        } else {
            kbFocusPulseTimer.stop();
            overviewScope.kbFocusPulse = false;
        }
    }
    function syncEmptyDesktopDock() {
        if (overviewScope.dockVisibleByDesktop && !GlobalStates.overviewOpen) {
            overviewScope.moveToFocusedScreen();
            overviewScope.paletteMode = true;
            overviewScope.dockAlive = true;
        } else if (!overviewScope.dockVisibleByDesktop && overviewScope.dockShown && !GlobalStates.overviewOpen && !searchWidget.dockBusy) {
            searchWidget.dockDone();
        }
    }
    // When both monitors have empty desktops, follow focus onto the newly focused empty monitor
    // unless the user is actively interacting with the dock/menu/palette.
    function moveEmptyDesktopDockToFocused() {
        if (!overviewScope.dockVisibleByDesktop || GlobalStates.overviewOpen || overviewScope.dockShown || searchWidget.dockBusy)
            return;
        const target = Quickshell.screens.find(s => s.name === overviewScope.focusedMonitorName);
        if (target && panelWindow.screen !== target)
            panelWindow.screen = target;
    }
    // Returning from Search to an empty-desktop dock keeps SearchWidget.out false so onOutChanged
    // will not fire `closed`: clear paletteAlive immediately and cancel the search query once the
    // 450 ms search-to-dock travel morph settles.
    function handleEmptyDesktopSearchClose() {
        if (overviewScope.effectiveDockShown && overviewScope.paletteAlive) {
            overviewScope.paletteAlive = false;
            searchMorphClear.restart();
            return true;
        }
        return false;
    }
    Timer {
        id: searchMorphClear
        interval: 460
        onTriggered: {
            if (!GlobalStates.overviewOpen)
                searchWidget.cancelSearch();
        }
    }
    onDockVisibleByDesktopChanged: overviewScope.syncEmptyDesktopDock()
    onFocusedMonitorNameChanged: overviewScope.moveEmptyDesktopDockToFocused()
    onOtherShellKeyboardOpenChanged: {
        if (overviewScope.otherShellKeyboardOpen && overviewScope.dockShown && !GlobalStates.overviewOpen && !WindowBand.holdDock)
            overviewScope.dockShown = false;
    }
    onEffectiveDockShownChanged: {
        if (!overviewScope.effectiveDockShown && overviewScope.dockAlive && !GlobalStates.overviewOpen)
            searchWidget.ensureClosed();
    }
    Connections {
        target: GlobalStates
        function onScreenLockedChanged() {
            if (GlobalStates.screenLocked) {
                overviewScope.dockByKeys = false;
                overviewScope.dockShown = false;
            }
        }
    }
    property int _lastWorkspaceId: WM.activeWorkspace?.id ?? -1
    Connections {
        target: WM
        function onActiveWorkspaceChanged() {
            const wsId = WM.activeWorkspace?.id ?? -1;
            const changed = wsId >= 0 && overviewScope._lastWorkspaceId >= 0 && wsId !== overviewScope._lastWorkspaceId;
            overviewScope._lastWorkspaceId = wsId;
            if (changed && overviewScope.dockShown && !GlobalStates.overviewOpen && !WindowBand.holdDock)
                overviewScope.dockShown = false;
            if (changed && overviewScope.emptyDesktopReady)
                overviewScope.triggerKbFocusPulse();
        }
    }
    onEmptyDesktopReadyChanged: {
        if (overviewScope.emptyDesktopReady) {
            Qt.callLater(() => {
                if (overviewScope.emptyDesktopReady)
                    searchWidget.focusSearchInput();
            });
        }
    }
    Component.onCompleted: {
        overviewScope.syncEmptyDesktopDock();
        if (overviewScope.wantsKeyboardFocus)
            overviewScope.triggerKbFocusPulse();
        if (overviewScope.emptyDesktopReady) {
            Qt.callLater(() => {
                if (overviewScope.emptyDesktopReady)
                    searchWidget.focusSearchInput();
            });
        }
    }
    // Super raises the dock holding the keyboard (dockByKeys); the first letter typed turns it into
    // the search (searchActive). A prefix hotkey, the disc, or IPC open go straight to the search.
    property bool searchActive: true
    property bool dockByKeys: false
    function openDock() {
        if (GlobalStates.overviewOpen) {
            GlobalStates.overviewOpen = false;
            return;
        }
        if (overviewScope.dockVisibleByDesktop) {
            overviewScope.openPalette(false);
            return;
        }
        overviewScope.paletteMode = true;
        overviewScope.prefixMode = "";
        overviewScope.searchActive = false;
        searchWidget.cancelSearch();
        overviewScope.moveToFocusedScreen(true);
        overviewScope.dockByKeys = true;
        overviewScope.dockAlive = true;
        overviewScope.dockShown = true;
        GlobalStates.overviewOpen = true;
    }
    // the window band holds the dock up while a window is carried down to it (WindowBand.holdDock)
    Connections {
        target: WindowBand
        function onHoldDockChanged() {
            if (WindowBand.holdDock)
                overviewScope.showDock();
        }
    }
    // `target` is the screen whose bottom edge was touched; without one (IPC, a carried window)
    // the dock comes up on the focused screen.
    function showDock(target) {
        if (GlobalStates.overviewOpen || GlobalStates.screenLocked)
            return;
        if (target)
            overviewScope.moveToScreen(target, true);
        else
            overviewScope.moveToFocusedScreen(true);
        overviewScope.paletteMode = true;
        overviewScope.dockAlive = true;
        overviewScope.dockShown = true;
    }
    Binding {
        target: GlobalStates
        property: "gridOver"
        value: overviewScope.gridAlive && !overviewScope.paletteMode && !overviewScope.sheetHome
    }
    function handBack() {
        if (GlobalStates.overviewOpen || overviewScope.sheetHome)
            return;
        overviewScope.sheetHome = true;
        sheetHide.restart();
    }
    Timer {
        id: sheetHide
        interval: 34
        onTriggered: {
            if (overviewLoader.item)
                overviewLoader.item.bodyHidden = true;
            sheetGone.restart();
        }
    }
    Timer {
        id: sheetGone
        interval: 50
        onTriggered: {
            if (!GlobalStates.overviewOpen)
                overviewScope.gridAlive = false;
            overviewScope.sheetHome = false;
        }
    }

    // The window is a single instance, so it stays wherever it was last shown. Background syncs
    // (empty-desktop dock) skip moving while visible so an open surface is never yanked out from
    // under the pointer; explicit user opens pass `force = true` to follow the focused/touched screen.
    function moveToFocusedScreen(force) {
        const focusedName = WM.focusedMonitor?.name ?? Hyprland.focusedMonitor?.name;
        overviewScope.moveToScreen(Quickshell.screens.find(s => s.name === focusedName), force);
    }

    function moveToScreen(target, force) {
        if (!force && panelWindow.visible)
            return;
        if (target && panelWindow.screen !== target)
            panelWindow.screen = target;
    }

    function openPalette(toggle) {
        if (toggle && GlobalStates.overviewOpen && overviewScope.paletteMode) {
            GlobalStates.overviewOpen = false;
            return;
        }
        overviewScope.paletteMode = true;
        overviewScope.prefixMode = "";
        overviewScope.searchActive = true;
        // Cleared here and not left to onOverviewOpenChanged: opening the palette over the
        // already-open workspace grid does not change overviewOpen, so nothing fired.
        searchWidget.cancelSearch();
        overviewScope.moveToFocusedScreen(true);
        GlobalStates.overviewOpen = true;
    }

    function openWorkspaces() {
        if (GlobalStates.overviewOpen && !overviewScope.paletteMode) {
            GlobalStates.overviewOpen = false;
            return;
        }
        // switched off in Settings: nothing to show, and the scrim and the keyboard grab would stay
        if (!(Config?.options.overview.enable ?? true))
            return;
        HyprlandData.updateAll();
        overviewScope.paletteMode = false;
        overviewScope.paletteAlive = false;
        overviewScope.dockShown = false;
        overviewScope.dockByKeys = false;
        overviewScope.dockAlive = false;
        overviewScope.prefixMode = "";
        searchWidget.cancelSearch();
        overviewScope.moveToFocusedScreen(true);
        overviewScope.gridRequested = true;
        // already open (the palette or dock): overviewOpen does not change, so the handler never brings the grid up
        if (GlobalStates.overviewOpen)
            overviewScope.gridAlive = true;
        GlobalStates.overviewOpen = true;
        // no change when it was already open (the palette): cleared here, not only in the handler
        overviewScope.gridRequested = false;
    }

    // Only SUPER+Tab opens the grid. The corners and the dock set overviewOpen directly, and
    // after one SUPER+Tab they opened the grid instead of the palette: paletteMode stayed false.
    property bool gridRequested: false
    Connections {
        target: GlobalStates
        function onOverviewOpenChanged() {
            if (GlobalStates.overviewOpen && !overviewScope.gridRequested) {
                overviewScope.paletteMode = true;
                // Opened by the corner, the launcher button or a corner action (they set overviewOpen directly): the
                // search, not the dock. Super then Esc left searchActive false, so the next such open slid nothing
                // out and still held the keyboard. Super's own dock (openDock) is opened with dockByKeys already set.
                if (!overviewScope.dockByKeys)
                    overviewScope.searchActive = true;
            }
        }
    }

    // Palette open state, as declared in GlobalStates.qml; it stays on while the palette slides out
    Binding {
        target: GlobalStates
        property: "searchOpen"
        value: (GlobalStates.overviewOpen || overviewScope.paletteAlive) && overviewScope.paletteMode
    }

    // factory-allow: eager-hidden-panelwindow — shared persistent dock/overview/palette layer surface keeps instant Super and empty-desktop dock without surface re-creation flicker
    PanelWindow {
        id: panelWindow
        property string searchingText: ""
        readonly property HyprlandMonitor monitor: Hyprland.monitorFor(panelWindow.screen)
        property bool monitorIsFocused: (Hyprland.focusedMonitor?.id == monitor?.id)
        // gridAlive, not gridClosing: gridClosing is derived from overviewOpen, and read while
        // overviewOpen changes it can still be stale, which unmapped the window for a frame
        visible: GlobalStates.overviewOpen || overviewScope.gridAlive || overviewScope.paletteAlive || overviewScope.dockAlive || overviewScope.dockVisibleByDesktop

        WlrLayershell.namespace: "quickshell:overview"
        // Hyprland buries the Top layer under a fullscreen window: opened there (Super, Super+Tab), the palette, the dock
        // and the grid took the keyboard unseen. While open over a fullscreen window they come up on Overlay, as the
        // notch does for its media
        readonly property bool overFullscreen: WM.fullscreenOnMonitor(panelWindow.monitor?.name)
        onOverFullscreenChanged: {
            if (panelWindow.overFullscreen && overviewScope.dockShown && !GlobalStates.overviewOpen && !WindowBand.holdDock)
                overviewScope.dockShown = false;
        }
        WlrLayershell.layer: GlobalStates.overviewOpen && panelWindow.overFullscreen ? WlrLayer.Overlay : WlrLayer.Top
        WlrLayershell.keyboardFocus: (GlobalStates.overviewOpen || overviewScope.emptyDesktopReady || searchWidget.dockMenuOpen)
            ? (overviewScope.kbFocusPulse ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.OnDemand)
            : WlrKeyboardFocus.None
        // The workspace sheet docks into the top edge over the notch, so the window must not start
        // below the notch's reserved band.
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"

        // Mask ONLY the visible dock silhouette using static rest coordinates in palette mode so
        // Translate slide animations never thrash wl_surface.set_input_region at 60Hz.
        mask: Region {
            x: (GlobalStates.overviewOpen || overviewScope.effectiveDockShown)
                ? (overviewScope.paletteMode
                    ? Math.round(columnLayout.x + searchWidget.x + (searchWidget.searching ? searchWidget.dockInputItem.x : searchWidget.dockRestX))
                    : Math.round(columnLayout.x))
                : 0
            y: (GlobalStates.overviewOpen || overviewScope.effectiveDockShown)
                ? (overviewScope.paletteMode
                    ? Math.round(panelWindow.height - searchWidget.dockInputItem.height)
                    : Math.round(columnLayout.y))
                : 0
            width: (GlobalStates.overviewOpen || overviewScope.effectiveDockShown)
                ? (overviewScope.paletteMode
                    ? Math.round(searchWidget.searching ? searchWidget.dockInputItem.width : searchWidget.dockRestWidth)
                    : Math.round(columnLayout.width))
                : 0
            height: (GlobalStates.overviewOpen || overviewScope.effectiveDockShown)
                ? (overviewScope.paletteMode
                    ? Math.round(searchWidget.dockInputItem.height)
                    : Math.round(columnLayout.height))
                : 0
            Region {
                x: Math.round(columnLayout.x + searchWidget.x + searchWidget.peekRestX)
                y: Math.round(panelWindow.height - searchWidget.dockInputItem.height - searchWidget.peekRestHeight)
                width: overviewScope.paletteMode && (GlobalStates.overviewOpen || overviewScope.effectiveDockShown) && searchWidget.peekInputItem.visible
                    ? Math.round(searchWidget.peekRestWidth) : 0
                height: overviewScope.paletteMode && (GlobalStates.overviewOpen || overviewScope.effectiveDockShown) && searchWidget.peekInputItem.visible
                    ? Math.round(searchWidget.peekRestHeight) : 0
            }
            Region {
                x: Math.round(columnLayout.x + searchWidget.x + searchWidget.menuInputItem.x)
                y: Math.round(panelWindow.height - searchWidget.dockInputItem.height - searchWidget.menuInputItem.height)
                width: overviewScope.paletteMode && (GlobalStates.overviewOpen || overviewScope.effectiveDockShown) && searchWidget.menuInputItem.visible
                    ? Math.round(searchWidget.menuInputItem.width) : 0
                height: overviewScope.paletteMode && (GlobalStates.overviewOpen || overviewScope.effectiveDockShown) && searchWidget.menuInputItem.visible
                    ? Math.round(searchWidget.menuInputItem.height) : 0
            }
            Region {
                x: Math.round(columnLayout.x + searchWidget.x + searchWidget.undoInputItem.x)
                y: Math.round(panelWindow.height - searchWidget.dockInputItem.height - searchWidget.undoInputItem.height)
                width: overviewScope.paletteMode && (GlobalStates.overviewOpen || overviewScope.effectiveDockShown) && searchWidget.undoInputItem.visible
                    ? Math.round(searchWidget.undoInputItem.width) : 0
                height: overviewScope.paletteMode && (GlobalStates.overviewOpen || overviewScope.effectiveDockShown) && searchWidget.undoInputItem.visible
                    ? Math.round(searchWidget.undoInputItem.height) : 0
            }
        }

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        Connections {
            target: GlobalStates
            function onOverviewOpenChanged() {
                if (!GlobalStates.overviewOpen) {
                    const sheet = overviewLoader.item;
                    if (overviewScope.gridAlive && sheet && typeof sheet.close === "function") {
                        sheet.close();
                        closeLimit.restart();
                    } else {
                        overviewScope.gridAlive = false;
                    }
                    searchWidget.disableExpandAnimation();
                    overviewScope.dontAutoCancelSearch = false;
                    overviewScope.prefixMode = "";
                    // Any explicit close of the overlay also clears a transient hover/Super dock
                    // (empty-desktop dock stays visible via dockVisibleByDesktop, not dockShown).
                    overviewScope.dockByKeys = false;
                    if (!WindowBand.holdDock)
                        overviewScope.dockShown = false;
                    // The query used to survive the close, which left every section binding
                    // live on it for the rest of the session. In palette mode it is cleared once
                    // the palette is back in the edge (onClosed below), or immediately when
                    // morphing back to an empty-desktop dock where SearchWidget.out stays false.
                    if (!overviewScope.handleEmptyDesktopSearchClose() && !overviewScope.paletteAlive)
                        searchWidget.cancelSearch();
                } else {
                    searchMorphClear.stop();
                    closeLimit.stop();
                    sheetHide.stop();
                    sheetGone.stop();
                    overviewScope.sheetHome = false;
                    if (overviewLoader.item)
                        overviewLoader.item.bodyHidden = false;
                    if (overviewScope.paletteMode) {
                        overviewScope.gridAlive = false;
                        overviewScope.paletteAlive = true;
                        Qt.callLater(() => {
                            if (GlobalStates.overviewOpen && overviewScope.paletteMode)
                                searchWidget.focusSearchInput();
                        });
                    } else if (overviewScope.gridAlive && overviewLoader.item && typeof overviewLoader.item.reopen === "function") {
                        // opened again while it was going back into the notch: it grows out again
                        overviewLoader.item.reopen();
                        Qt.callLater(() => {
                            if (GlobalStates.overviewOpen && !overviewScope.paletteMode)
                                columnLayout.forceActiveFocus();
                        });
                    } else {
                        overviewScope.gridAlive = true;
                        Qt.callLater(() => {
                            if (GlobalStates.overviewOpen && !overviewScope.paletteMode)
                                columnLayout.forceActiveFocus();
                        });
                    }
                    if (!overviewScope.dontAutoCancelSearch) {
                        searchWidget.cancelSearch();
                    }
                }
            }
        }
        // the close never stays up longer than its animation, whatever happens to the sheet
        Timer {
            id: closeLimit
            interval: 700
            onTriggered: overviewScope.handBack()
        }
        Connections {
            target: overviewLoader.item
            ignoreUnknownSignals: true
            function onClosed() {
                closeLimit.stop();
                overviewScope.handBack();
            }
        }
        implicitWidth: columnLayout.implicitWidth
        implicitHeight: columnLayout.implicitHeight

        function setSearchingText(text) {
            searchWidget.setSearchingText(text);
            searchWidget.focusFirstItem();
        }

        Rectangle {
            // Subtle scrim behind the workspace grid. Deliberately outside the input mask, so
            // clicks still fall through to whatever is underneath and the focus grab dismisses
            // as before. The palette has none: it is part of the edge, not a dialog.
            anchors.fill: parent
            color: ColorUtils.transparentize(Appearance.m3colors.m3scrim, 0.38)
            opacity: GlobalStates.overviewOpen && !overviewScope.paletteMode ? 1 : 0
            Behavior on opacity {
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
            }
        }

        Column {
            id: columnLayout
            visible: GlobalStates.overviewOpen || overviewScope.gridAlive || overviewScope.paletteAlive || overviewScope.dockAlive || overviewScope.dockVisibleByDesktop
            anchors.horizontalCenter: parent.horizontalCenter
            // The palette sits on the bottom edge and slides up by a transform in
            // SearchWidget.qml. It used to slide by animating a bottomMargin from below the
            // window; the column (and with it the input mask) then started outside the surface,
            // and on 2026-09-29 the palette stopped reaching the screen although the shell drew
            // it. The workspace overview keeps its place at the top.
            // Placed by y, not by switching top/bottom anchors: when the two anchor bindings
            // changed in the wrong order the column was briefly anchored to both edges, kept the
            // full window height after, and the dock drew at the top of the screen (2026-10-02).
            y: overviewScope.paletteMode ? parent.height - columnLayout.height : 0
            spacing: -8

            // The handler below only runs while something in this window holds active focus,
            // and in palette mode the search input holds it.
            focus: GlobalStates.overviewOpen && !overviewScope.paletteMode

            Keys.onPressed: event => {
                // Left and Right already move to the workspace; Enter stays on the one shown
                if (event.key === Qt.Key_Escape || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    GlobalStates.overviewOpen = false;
                } else if (event.key === Qt.Key_Left) {
                    if (!panelWindow.searchingText)
                        Hyprland.dispatch('hl.dsp.focus({workspace = "r-1"})');
                } else if (event.key === Qt.Key_Right) {
                    if (!panelWindow.searchingText)
                        Hyprland.dispatch('hl.dsp.focus({workspace = "r+1"})');
                }
            }

            SearchWidget {
                id: searchWidget
                visible: overviewScope.paletteMode
                paletteMode: overviewScope.paletteMode
                dockShown: overviewScope.effectiveDockShown
                dockPinnedOpen: overviewScope.dockVisibleByDesktop
                emptyDesktopKeys: overviewScope.emptyDesktopReady
                searchActive: overviewScope.searchActive
                anchors.horizontalCenter: parent.horizontalCenter
                Synchronizer on searchingText {
                    property alias source: panelWindow.searchingText
                }
                onClosed: {
                    if (!GlobalStates.overviewOpen) {
                        overviewScope.paletteAlive = false;
                        searchWidget.cancelSearch();
                    }
                    if (GlobalStates.overviewOpen || overviewScope.effectiveDockShown)
                        return;
                    overviewScope.dockAlive = false;
                }
                onSearchRequested: {
                    if (GlobalStates.overviewOpen) {
                        overviewScope.searchActive = true;
                    } else if (searchWidget.searchFromDockKeys) {
                        overviewScope.dontAutoCancelSearch = true;
                        overviewScope.paletteMode = true;
                        overviewScope.prefixMode = "";
                        overviewScope.searchActive = true;
                        overviewScope.dockByKeys = true;
                        overviewScope.moveToFocusedScreen(true);
                        GlobalStates.overviewOpen = true;
                    } else {
                        overviewScope.openPalette(false);
                    }
                }
                onBackToDock: {
                    searchWidget.searchFromDockKeys = false;
                    if (overviewScope.desktopEmpty) {
                        searchWidget.cancelSearch();
                        overviewScope.searchActive = false;
                        overviewScope.dockByKeys = false;
                        GlobalStates.overviewOpen = false;
                    } else if (overviewScope.dockByKeys) {
                        searchWidget.cancelSearch();
                        overviewScope.searchActive = false;
                    } else {
                        GlobalStates.overviewOpen = false;
                    }
                }
                onDockDone: {
                    overviewScope.dockShown = false;
                    overviewScope.dockByKeys = false;
                    GlobalStates.overviewOpen = false;
                    dockEdgeCooldown.restart();
                }
            }

            Loader {
                id: overviewLoader
                active: overviewScope.gridAlive && !overviewScope.paletteMode && (Config?.options.overview.enable ?? true)
                // A Loader keeps its last item's height after it unloads; left visible, the column
                // counted that height and the dock sat 205 px above the edge after any workspace
                // grid (2026-10-02). Hidden, the Column skips it.
                visible: overviewLoader.active
                sourceComponent: (Config?.options.overview.style ?? "default") === "niri" ? niriComponent : defaultComponent

                Component {
                    id: defaultComponent
                    OverviewWidget {
                        screen: panelWindow.screen
                        visible: !overviewScope.paletteMode
                    }
                }

                Component {
                    id: niriComponent
                    NiriOverview {
                        screen: panelWindow.screen
                        panelWindow: panelWindow
                        visible: !overviewScope.paletteMode
                    }
                }
            }
        }
    }

    // Transparent click-outside catcher for opened dock/search/grid or right-click dock menu.
    // Never active during passive emptyDesktopReady so clicks on empty desktop icons and wallpaper
    // pass straight through while empty-workspace type-to-search holds Exclusive keyboard focus.
    readonly property bool clickAway: GlobalStates.overviewOpen || searchWidget.dockMenuOpen
    function dismissAway() {
        searchWidget.dismissDockMenu();
        overviewScope.dockByKeys = false;
        if (!WindowBand.holdDock)
            overviewScope.dockShown = false;
        GlobalStates.overviewOpen = false;
    }
    LazyLoader {
        active: overviewScope.clickAway
        PanelWindow {
            id: awayCatcher
            screen: panelWindow.screen
            visible: overviewScope.clickAway
            WlrLayershell.namespace: "quickshell:overviewAway"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }
            color: "transparent"
            mask: Region {
                width: awayCatcher.width
                height: awayCatcher.height
                Region {
                    x: overviewScope.paletteMode ? (columnLayout.x + searchWidget.x + searchWidget.dockInputItem.x) : columnLayout.x
                    y: overviewScope.paletteMode ? (columnLayout.y + searchWidget.y + searchWidget.dockInputItem.y) : columnLayout.y
                    width: overviewScope.paletteMode ? searchWidget.dockInputItem.width : columnLayout.width
                    height: overviewScope.paletteMode ? searchWidget.dockInputItem.height : columnLayout.height
                    intersection: Intersection.Subtract
                }
                Region {
                    x: columnLayout.x + searchWidget.x + searchWidget.peekInputItem.x
                    y: columnLayout.y + searchWidget.y + searchWidget.peekInputItem.y
                    width: overviewScope.paletteMode && searchWidget.peekInputItem.visible ? searchWidget.peekInputItem.width : 0
                    height: overviewScope.paletteMode && searchWidget.peekInputItem.visible ? searchWidget.peekInputItem.height : 0
                    intersection: Intersection.Subtract
                }
                Region {
                    x: columnLayout.x + searchWidget.x + searchWidget.menuInputItem.x
                    y: columnLayout.y + searchWidget.y + searchWidget.slabsY + searchWidget.menuInputItem.y
                    width: overviewScope.paletteMode && searchWidget.menuInputItem.visible ? searchWidget.menuInputItem.width : 0
                    height: overviewScope.paletteMode && searchWidget.menuInputItem.visible ? searchWidget.menuInputItem.height : 0
                    intersection: Intersection.Subtract
                }
                Region {
                    x: columnLayout.x + searchWidget.x + searchWidget.undoInputItem.x
                    y: columnLayout.y + searchWidget.y + searchWidget.slabsY + searchWidget.undoInputItem.y
                    width: overviewScope.paletteMode && searchWidget.undoInputItem.visible ? searchWidget.undoInputItem.width : 0
                    height: overviewScope.paletteMode && searchWidget.undoInputItem.visible ? searchWidget.undoInputItem.height : 0
                    intersection: Intersection.Subtract
                }
            }
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onPressed: overviewScope.dismissAway()
            }
        }
    }
    Variants {
        model: overviewScope.clickAway ? Quickshell.screens.filter(s => s.name !== panelWindow.screen?.name) : []
        PanelWindow {
            required property ShellScreen modelData
            screen: modelData
            WlrLayershell.namespace: "quickshell:overviewAway"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }
            color: "transparent"
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onPressed: overviewScope.dismissAway()
            }
        }
    }

    // Brief cooldown after the dock dismisses so dockEdge cannot immediately re-trigger mid-exit
    // or ping-pong if the pointer rested near the bottom edge.
    Timer {
        id: dockEdgeCooldown
        interval: 420
    }

    // The bottom edge of every screen, under the dock's place: resting the pointer on it raises the
    // dock on that screen. Never active while the dock is still sliding away (dockAlive) or cooling down.
    Variants {
        model: Quickshell.screens
        LazyLoader {
            id: dockEdgeLoader
            required property var modelData
            readonly property bool fullscreenHere: WM.fullscreenOnMonitor(modelData.name)
            active: !GlobalStates.screenLocked && !GlobalStates.overviewOpen && !dockEdgeCooldown.running
                && ((!overviewScope.effectiveDockShown && !overviewScope.dockAlive) || panelWindow.screen !== dockEdgeLoader.modelData)
                && !dockEdgeLoader.fullscreenHere
            component: PanelWindow {
                id: dockEdge
                readonly property var modelData: dockEdgeLoader.modelData
                screen: dockEdge.modelData
                WlrLayershell.namespace: "quickshell:dockEdge"
                WlrLayershell.layer: WlrLayer.Top
                exclusionMode: ExclusionMode.Ignore
                color: "transparent"
                anchors.bottom: true
                implicitWidth: Math.min(880, dockEdge.modelData.width)
                implicitHeight: 2
                // Match hot-zone width to actual resting dock width so hovering beside a short dock
                // cannot ping-pong open/dismiss/open.
                MouseArea {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: Math.max(460, Math.min(parent.width, Math.round(searchWidget.dockRestWidth)))
                    hoverEnabled: true
                    onEntered: revealTimer.restart()
                    onExited: revealTimer.stop()
                }
                Timer {
                    id: revealTimer
                    interval: 110
                    onTriggered: overviewScope.showDock(dockEdge.modelData)
                }
            }
        }
    }

    /**
     * A prefix hotkey: opens the palette on one section, and closes it only when the same
     * hotkey is pressed again. Pressing a different one switches section, which is what the
     * shared dontAutoCancelSearch test used to get wrong.
     */
    function togglePrefix(mode, prefix) {
        if (GlobalStates.overviewOpen && overviewScope.prefixMode === mode) {
            GlobalStates.overviewOpen = false;
            return;
        }
        overviewScope.dontAutoCancelSearch = true;
        overviewScope.prefixMode = mode;
        overviewScope.paletteMode = true;
        overviewScope.searchActive = true;
        overviewScope.moveToFocusedScreen(true);
        panelWindow.setSearchingText(prefix);
        GlobalStates.overviewOpen = true;
    }

    function toggleClipboard() {
        overviewScope.togglePrefix("clipboard", Config.options.search.prefix.clipboard);
    }

    function toggleEmojis() {
        overviewScope.togglePrefix("emoji", Config.options.search.prefix.emojis);
    }

    function toggleSymbols() {
        overviewScope.togglePrefix("symbols", Config.options.search.prefix.symbols);
    }

    // SUPER+/ was bound to "quickshell:cheatsheetToggle", which nothing in this build
    // registers - the separate cheatsheet panel does not exist here, so the key was dead
    // while still being listed as "Shell: Toggle cheatsheet". The palette already indexes
    // every Hyprland bind behind the `<` prefix, so the key now opens that.
    function toggleKeybinds() {
        overviewScope.togglePrefix("keybinds", Config.options.search.prefix.keybinds);
    }

    IpcHandler {
        target: "search"

        function toggle() {
            overviewScope.openDock();
        }
        function workspacesToggle() {
            overviewScope.openWorkspaces();
        }
        function close() {
            GlobalStates.overviewOpen = false;
        }
        function open() {
            overviewScope.openPalette(false);
        }
        function toggleReleaseInterrupt() {
            GlobalStates.superReleaseMightTrigger = false;
        }
        function clipboardToggle() {
            overviewScope.toggleClipboard();
        }

        function keybindsToggle() {
            overviewScope.toggleKeybinds();
        }
        // Opens the palette with a query in it, as if typed (scripts, and checking the palette
        // without sending keys)
        // Raises the dock as touching the bottom edge does
        function dock(): void {
            overviewScope.showDock();
        }
        function query(text: string): void {
            overviewScope.openPalette(false);
            searchWidget.setSearchingText(text);
        }
    }

    CompositorGlobalShortcut {
        name: "searchToggle"
        description: "Raises the dock (type to search) on press"

        onPressed: {
            overviewScope.openDock();
        }
    }
    CompositorGlobalShortcut {
        name: "searchOpenToggle"
        description: "Opens or closes Search directly on press (Super+S)"

        onPressed: {
            overviewScope.openPalette(true);
        }
    }
    CompositorGlobalShortcut {
        name: "overviewWorkspacesClose"
        description: "Closes overview on press"

        onPressed: {
            GlobalStates.overviewOpen = false;
        }
    }
    CompositorGlobalShortcut {
        name: "overviewWorkspacesToggle"
        description: "Toggles overview on press"

        onPressed: {
            overviewScope.openWorkspaces();
        }
    }
    CompositorGlobalShortcut {
        name: "searchToggleRelease"
        description: "Toggles search on release"

        onPressed: {
            GlobalStates.superReleaseMightTrigger = true;
        }

        onReleased: {
            if (!GlobalStates.superReleaseMightTrigger) {
                GlobalStates.superReleaseMightTrigger = true;
                return;
            }
            overviewScope.openDock();
        }
    }
    CompositorGlobalShortcut {
        name: "searchToggleReleaseInterrupt"
        description: "Interrupts possibility of search being toggled on release. " + "This is necessary because GlobalShortcut.onReleased in quickshell triggers whether or not you press something else while holding the key. " + "To make sure this works consistently, use binditn = MODKEYS, catchall in an automatically triggered submap that includes everything."

        onPressed: {
            GlobalStates.superReleaseMightTrigger = false;
        }
    }
    CompositorGlobalShortcut {
        name: "overviewClipboardToggle"
        description: "Toggle clipboard query on overview widget"

        onPressed: {
            overviewScope.toggleClipboard();
        }
    }

    CompositorGlobalShortcut {
        name: "overviewEmojiToggle"
        description: "Toggle emoji query on overview widget"

        onPressed: {
            overviewScope.toggleEmojis();
        }
    }

    CompositorGlobalShortcut {
        name: "overviewSymbolsToggle"
        description: "Toggle material symbols search on overview widget"

        onPressed: {
            overviewScope.toggleSymbols();
        }
    }

    // Keeps the historical name so the existing SUPER+/ bind ("quickshell:cheatsheetToggle")
    // starts working again without touching every keybind list that mentions it.
    CompositorGlobalShortcut {
        name: "cheatsheetToggle"
        description: "Open the palette on the keybinds section"

        onPressed: {
            overviewScope.toggleKeybinds();
        }
    }
}
