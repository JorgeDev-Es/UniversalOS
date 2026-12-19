.pragma library

// Pure MRU window-ordering, filtering, state-machine, and display helpers for
// Tacit's dedicated borderless Stratum Alt+Tab window switcher.

const TACIT_APPS = {
    "org.quickshell": { name: "Pinax", symbol: "folder" },
    "quiet-files": { name: "Pinax", symbol: "folder" },
    "files": { name: "Pinax", symbol: "folder" },
    "praxis": { name: "Praxis", symbol: "diamond" },
    "claude": { name: "Praxis", symbol: "diamond" },
    "claude-app": { name: "Praxis", symbol: "diamond" },
    "browser": { name: "Thyris", symbol: "globe" },
    "browser-cef": { name: "Thyris", symbol: "globe" },
    "thyris": { name: "Thyris", symbol: "globe" },
    "viewer": { name: "Viewer", symbol: "photo" },
    "tacit-viewer": { name: "Viewer", symbol: "photo" },
    "graphis": { name: "Graphis", symbol: "code" },
    "graphis-file": { name: "Graphis", symbol: "code" },
    "code": { name: "Graphis", symbol: "code" },
    "settings": { name: "Settings", symbol: "tune" },
    "tacit-settings": { name: "Settings", symbol: "tune" },
    "activity": { name: "Activity", symbol: "pulse" },
    "store": { name: "Apps", symbol: "grid_view" },
    "tacit-store": { name: "Apps", symbol: "grid_view" },
    "help": { name: "Help", symbol: "help" },
    "tacit-help": { name: "Help", symbol: "help" },
    "foot": { name: "Terminal", symbol: "terminal" },
    "footclient": { name: "Terminal", symbol: "terminal" },
    "kitty": { name: "Terminal", symbol: "terminal" }
};

const IGNORED_CLASSES = {
    "browser-signin": true,
    "plasma-changeicons": true,
    "xwaylandvideobridge": true
};

const GENERIC_TITLES = {
    "files": true,
    "browser": true
};

function normalizeAddress(addr) {
    return String(addr || "").replace(/^0x/i, "").toLowerCase();
}

function appMeta(cls, entryName) {
    const rawCls = String(cls || "").trim();
    const key = rawCls.toLowerCase();
    const known = TACIT_APPS[key];
    if (known)
        return { name: known.name, symbol: known.symbol, isTacit: true };
    const cleanEntry = String(entryName || "").trim();
    if (cleanEntry.length > 0)
        return { name: cleanEntry, symbol: "", isTacit: false };
    if (rawCls.length > 0) {
        const tail = rawCls.includes(".") ? rawCls.split(".").pop() : rawCls;
        const label = tail.length > 0 ? tail.charAt(0).toUpperCase() + tail.slice(1) : rawCls;
        return { name: label, symbol: "", isTacit: false };
    }
    return { name: "Window", symbol: "layers", isTacit: true };
}

function formatWindowTitle(title, cls, entryName) {
    const cleanTitle = String(title || "").trim();
    const meta = appMeta(cls, entryName);
    const app = meta.name;
    if (cleanTitle.length === 0)
        return app;
    if (meta.isTacit && GENERIC_TITLES[cleanTitle.toLowerCase()])
        return app;
    if (String(cls || "").toLowerCase() === "org.quickshell")
        return cleanTitle;
    if (cleanTitle.toLowerCase().includes(app.toLowerCase()))
        return cleanTitle;
    return cleanTitle + " · " + app;
}

function isSwitchableWindow(win, heldMap) {
    if (!win || typeof win !== "object")
        return false;
    const addr = String(win.address || "").trim();
    if (addr.length === 0)
        return false;
    if (win.mapped === false || win.hidden === true)
        return false;
    const wsId = typeof win.workspace?.id === "number" ? win.workspace.id : -1;
    const wsName = String(win.workspace?.name || "");
    if (wsId < 1 || wsId > 100 || wsName.startsWith("special:"))
        return false;
    if (heldMap) {
        const state = heldMap[normalizeAddress(addr)] || "";
        if (state === "hidden" || state === "closed")
            return false;
    }
    const cls = String(win.class || win.initialClass || "").trim();
    const title = String(win.title || win.initialTitle || "").trim();
    if (IGNORED_CLASSES[cls.toLowerCase()])
        return false;
    if (cls.length === 0 && title.length === 0)
        return false;
    if (Array.isArray(win.size) && (win.size[0] <= 0 || win.size[1] <= 0))
        return false;
    return true;
}

function focusRank(win) {
    const id = win?.focusHistoryID;
    return (typeof id === "number" && isFinite(id) && id >= 0) ? id : 999999;
}

// Build MRU window items sorted newest-first by focusHistoryID.
// When a rapid Alt+Tab fires before HyprlandData finishes its async hyprctl refresh,
// `optimistic` ({ address, prevAddress, at }) promotes the just-committed window to
// index 0 and its predecessor to index 1 so quick double-taps flip cleanly A -> B -> A.
function buildMruItems(windowList, opts) {
    const options = opts || {};
    const heldMap = options.heldMap || null;
    const activeWorkspaceId = typeof options.activeWorkspaceId === "number" ? options.activeWorkspaceId : -1;
    const resolveEntryName = typeof options.resolveEntryName === "function" ? options.resolveEntryName : null;
    const resolveIconPath = typeof options.resolveIconPath === "function" ? options.resolveIconPath : null;
    const optimistic = options.optimistic || null;
    const nowMs = typeof options.nowMs === "number" ? options.nowMs : 0;
    const optimisticWindowMs = typeof options.optimisticWindowMs === "number" ? options.optimisticWindowMs : 450;

    const list = Array.isArray(windowList) ? windowList : [];
    const eligible = [];
    for (let i = 0; i < list.length; i++) {
        const w = list[i];
        if (isSwitchableWindow(w, heldMap))
            eligible.push(w);
    }

    eligible.sort((a, b) => {
        const ra = focusRank(a);
        const rb = focusRank(b);
        if (ra !== rb)
            return ra - rb;
        const aHere = (a.workspace?.id ?? -1) === activeWorkspaceId ? 0 : 1;
        const bHere = (b.workspace?.id ?? -1) === activeWorkspaceId ? 0 : 1;
        if (aHere !== bHere)
            return aHere - bHere;
        const wa = a.workspace?.id ?? 999;
        const wb = b.workspace?.id ?? 999;
        if (wa !== wb)
            return wa - wb;
        return String(a.address || "").localeCompare(String(b.address || ""));
    });

    if (optimistic && optimistic.address && nowMs > 0 && (nowMs - (optimistic.at || 0)) <= optimisticWindowMs) {
        const headNorm = normalizeAddress(optimistic.address);
        if (eligible.length >= 2 && normalizeAddress(eligible[0].address) !== headNorm) {
            const idx = eligible.findIndex(w => normalizeAddress(w.address) === headNorm);
            if (idx > 0) {
                const picked = eligible.splice(idx, 1)[0];
                eligible.unshift(picked);
                if (optimistic.prevAddress) {
                    const prevNorm = normalizeAddress(optimistic.prevAddress);
                    const prevIdx = eligible.findIndex((w, j) => j > 0 && normalizeAddress(w.address) === prevNorm);
                    if (prevIdx > 1) {
                        const prevWin = eligible.splice(prevIdx, 1)[0];
                        eligible.splice(1, 0, prevWin);
                    }
                }
            }
        }
    }

    return eligible.map(w => {
        const cls = String(w.class || w.initialClass || "").trim();
        const title = String(w.title || w.initialTitle || "").trim();
        const entryName = resolveEntryName ? (resolveEntryName(cls) || "") : "";
        const meta = appMeta(cls, entryName);
        const iconPath = (!meta.isTacit && resolveIconPath) ? (resolveIconPath(cls) || "") : "";
        const wsId = w.workspace?.id ?? -1;
        return {
            address: String(w.address),
            className: cls,
            appName: meta.name,
            symbol: meta.symbol,
            iconPath: iconPath,
            title: title,
            caption: formatWindowTitle(title, cls, entryName),
            workspaceId: wsId,
            focusHistoryID: focusRank(w),
            floating: w.floating === true
        };
    });
}

function hasMultipleWorkspaces(items, activeWorkspaceId) {
    if (!Array.isArray(items) || items.length === 0)
        return false;
    const seen = {};
    let count = 0;
    for (let i = 0; i < items.length; i++) {
        const ws = items[i]?.workspaceId ?? -1;
        if (ws >= 1 && !seen[ws]) {
            seen[ws] = true;
            count++;
            if (count > 1)
                return true;
        }
    }
    if (typeof activeWorkspaceId === "number" && activeWorkspaceId >= 1) {
        for (let i = 0; i < items.length; i++) {
            const ws = items[i]?.workspaceId ?? -1;
            if (ws >= 1 && ws !== activeWorkspaceId)
                return true;
        }
    }
    return false;
}

// Stateless transition engine for deterministic Alt+Tab behavior and exhaustive unit tests.
function createSession() {
    return {
        active: false,
        items: [],
        selectedIndex: 0,
        activeWorkspaceId: 1,
        optimistic: null
    };
}

function stepSession(session, dir, windowList, opts) {
    const options = opts || {};
    const delta = dir < 0 ? -1 : 1;
    if (!session.active) {
        const activeWs = typeof options.activeWorkspaceId === "number" ? options.activeWorkspaceId : 1;
        const items = buildMruItems(windowList, Object.assign({}, options, {
            activeWorkspaceId: activeWs,
            optimistic: session.optimistic
        }));
        if (items.length < 2) {
            return {
                active: false,
                items: items,
                selectedIndex: 0,
                activeWorkspaceId: activeWs,
                optimistic: session.optimistic
            };
        }
        return {
            active: true,
            items: items,
            selectedIndex: delta < 0 ? items.length - 1 : 1,
            activeWorkspaceId: activeWs,
            optimistic: session.optimistic
        };
    }

    const n = session.items.length;
    if (n === 0) {
        return {
            active: false,
            items: [],
            selectedIndex: 0,
            activeWorkspaceId: session.activeWorkspaceId,
            optimistic: session.optimistic
        };
    }
    const nextIndex = (session.selectedIndex + delta + n) % n;
    return {
        active: true,
        items: session.items,
        selectedIndex: nextIndex,
        activeWorkspaceId: session.activeWorkspaceId,
        optimistic: session.optimistic
    };
}

function selectIndex(session, index) {
    if (!session.active || !Array.isArray(session.items) || session.items.length === 0)
        return session;
    const clamped = Math.max(0, Math.min(session.items.length - 1, index));
    return {
        active: true,
        items: session.items,
        selectedIndex: clamped,
        activeWorkspaceId: session.activeWorkspaceId,
        optimistic: session.optimistic
    };
}

function commitSession(session, nowMs) {
    if (!session.active) {
        return { session: session, address: "", workspaceId: -1, changed: false };
    }
    const chosen = session.items[session.selectedIndex] || null;
    const current = session.items[0] || null;
    const address = chosen ? chosen.address : "";
    const workspaceId = chosen ? chosen.workspaceId : -1;
    const changed = Boolean(chosen && current && normalizeAddress(chosen.address) !== normalizeAddress(current.address));
    const nextOptimistic = address.length > 0
        ? {
            address: address,
            prevAddress: current && normalizeAddress(current.address) !== normalizeAddress(address) ? current.address : "",
            at: typeof nowMs === "number" ? nowMs : 0
        }
        : session.optimistic;
    return {
        session: {
            active: false,
            items: [],
            selectedIndex: 0,
            activeWorkspaceId: workspaceId >= 1 ? workspaceId : session.activeWorkspaceId,
            optimistic: nextOptimistic
        },
        address: address,
        workspaceId: workspaceId,
        changed: changed
    };
}

function cancelSession(session) {
    if (!session.active)
        return session;
    return {
        active: false,
        items: [],
        selectedIndex: 0,
        activeWorkspaceId: session.activeWorkspaceId,
        optimistic: session.optimistic
    };
}
