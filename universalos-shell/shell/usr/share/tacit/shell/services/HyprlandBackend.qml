pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

Scope {
    id: root
    property var windowList: []
    property var workspaces: []
    property var workspaceById: ({})
    property var activeWorkspace: null
    property var monitors: []
    property var focusedMonitor: Hyprland.focusedMonitor

    function switchWorkspaceRelative(direction) {
        Hyprland.dispatch(`hl.dsp.focus({workspace = "r${direction === "next" ? "+1" : "-1"}"})`);
    }
    function normalizeWindow(w) {
        return {
            id: w.address,
            address: w.address,
            title: w.title,
            appId: w.class,
            workspaceId: w.workspace?.id ?? -1,
            focused: w.address === HyprlandData.activeWorkspace?.lastwindow
        };
    }

    function focusWindow(id) {
        const win = HyprlandData.windowByAddress[id];
        if ((win?.workspace?.name ?? "") === "special:tacit-hidden") {
            WindowBand.command("reopen", id);
            return;
        }
        if (win?.floating && Array.isArray(win.at) && Array.isArray(win.size)) {
            const mon = (HyprlandData.monitors ?? []).find(m => m.id === win.monitor)
                ?? (HyprlandData.monitors ?? [])[0];
            if (mon) {
                const scale = Math.max(0.5, mon.scale ?? 1);
                const rot = ((mon.transform ?? 0) & 1) === 1;
                const logW = (rot ? (mon.height ?? 0) : (mon.width ?? 0)) / scale;
                const logH = (rot ? (mon.width ?? 0) : (mon.height ?? 0)) / scale;
                const res = mon.reserved ?? [0, 0, 0, 0];
                const minX = (mon.x ?? 0) + (res[0] ?? 0);
                const minY = (mon.y ?? 0) + (res[1] ?? 0);
                const maxRight = (mon.x ?? 0) + logW - (res[2] ?? 0);
                const maxBottom = (mon.y ?? 0) + logH - (res[3] ?? 0);
                const w = win.size[0] ?? 0;
                const h = win.size[1] ?? 0;
                const x = win.at[0] ?? 0;
                const y = win.at[1] ?? 0;
                const offScreen = x > maxRight - 48 || y > maxBottom - 48 || (x + w) < minX + 48 || (y + h) < minY + 48;
                if (offScreen && logW > 100 && logH > 100) {
                    const cx = Math.round(Math.max(minX + 8, Math.min(x, Math.max(minX + 8, maxRight - w - 8))));
                    const cy = Math.round(Math.max(minY + 8, Math.min(y, Math.max(minY + 8, maxBottom - h - 8))));
                    Hyprland.dispatch(`hl.dsp.window.move({ x = "${cx}", y = "${cy}", window = "address:${id}" })`);
                }
            }
        }
        Hyprland.dispatch(`hl.dsp.focus({ window = "address:${id}" })`);
    }
    function closeWindow(id) {
        Hyprland.dispatch(`hl.dsp.window.close({ window = "address:${id}" })`);
    }
    function switchWorkspace(id) {
        Hyprland.dispatch(`hl.dsp.focus({ workspace = ${id} })`);
    }
    function moveWindowToWorkspace(id, wsId) {
        Hyprland.dispatch(`hl.dsp.window.move({ workspace = ${wsId}, follow = false, window = "address:${id}" })`);
    }

    function monitorFor(screen) {
        return Hyprland.monitorFor(screen);
    }

    function activeWorkspaceForMonitor(monitorName) {
        const m = Hyprland.monitors.values.find(mm => mm.name === monitorName);
        if (m?.activeWorkspace && m.activeWorkspace.id !== undefined)
            return { id: m.activeWorkspace.id };
        const dm = (root.monitors ?? []).find(mm => mm.name === monitorName);
        return dm?.activeWorkspace && dm.activeWorkspace.id !== undefined ? { id: dm.activeWorkspace.id } : null;
    }

    function biggestWindowForWorkspace(wsId) {
        return HyprlandData.biggestWindowForWorkspace(wsId);
    }

    function fullscreenOnMonitor(monitorName) {
        const wsList = Hyprland.workspaces.values.filter(ws => ws.monitor && ws.monitor.name === monitorName);
        return wsList.some(ws => ws.active && ws.toplevels.values.some(w => w.wayland?.fullscreen));
    }

    function monitorGeometry(screen) {
        const m = Hyprland.monitorFor(screen);
        if (!m) return { x: 0, y: 0, scale: 1 };
        return { x: m.x, y: m.y, scale: m.scale };
    }

    Component.onCompleted: refresh()

    function syncWindows() {
        windowList = HyprlandData.windowList.map(normalizeWindow);
    }

    function syncWorkspaces() {
        workspaces = HyprlandData.workspaces;
        workspaceById = HyprlandData.workspaceById;
    }

    function syncActiveWorkspace() {
        const nextWs = HyprlandData.activeWorkspace;
        const focusChanged = nextWs?.lastwindow !== activeWorkspace?.lastwindow;
        if (nextWs?.id !== activeWorkspace?.id || nextWs?.name !== activeWorkspace?.name || focusChanged) {
            activeWorkspace = nextWs;
            if (focusChanged)
                syncWindows();
        }
    }

    function syncMonitors() {
        monitors = HyprlandData.monitors;
    }

    function refresh() {
        syncWindows();
        syncWorkspaces();
        syncActiveWorkspace();
        syncMonitors();
    }

    Connections {
        target: HyprlandData
        function onWindowListChanged() { root.syncWindows() }
        function onWorkspacesChanged() { root.syncWorkspaces() }
        function onActiveWorkspaceChanged() { root.syncActiveWorkspace() }
        function onMonitorsChanged() { root.syncMonitors() }
    }
}
