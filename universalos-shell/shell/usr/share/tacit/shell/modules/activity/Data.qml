import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.SystemTray
import qs.modules.common

// Activity's live telemetry store and truthful view-model layer.
// Talks to scripts/activity/sample.py over JSON lines while the window is visible (0% CPU when hidden).
Item {
    id: d

    property bool active: true
    property bool paused: false
    property bool frozen: false
    property int intervalMs: 2000
    readonly property string intervalLabel: `${Math.round(d.intervalMs / 1000)}s`

    property var raw: null          // latest sample from sample.py
    property var snap: null         // sample rendered by views (paused freezes updates)
    property real snapAt: 0
    property var disk: null
    property bool diskScanning: false
    property string diskBusy: ""      // "" | "trashOld" | "clearCaches"
    property string diskConfirm: ""   // "" | "trashOld" | "clearCaches"
    property bool memAlarm: false
    property var quit: null
    property var letFinish: ({})

    // Live per-PID inspector state (on-demand inspectPid RPC)
    property int inspectedPid: 0
    property var pidDetail: null
    property bool pidDetailLoading: false
    property string pidDetailError: ""

    // Smoothed telemetry (strictly separated: dischargeWatts only records Discharging draw!)
    property real dischargeWatts: 0
    property var dischargeWattsSeen: []
    property var cpuShare: ({})     // groupKey -> smoothed 1-min CPU % (0..100*NCPU)
    property real clock: Date.now()
    signal stuck(string key)

    readonly property string fixture: Quickshell.env("ACTIVITY_FIXTURE") ?? ""
    readonly property string home: Quickshell.env("HOME")
    readonly property real gib: 1073741824
    readonly property real mib: 1048576
    readonly property real kib: 1024

    property int readerFails: 0
    readonly property bool readerFailed: readerFails >= 3
    property bool diskRequested: false

    function ensureDisk() {
        if (d.diskRequested || d.fixture !== "") return;
        d.diskRequested = true;
        d.send({ op: "diskEnsure" });
    }

    function togglePaused() {
        d.paused = !d.paused;
        d.send({ op: "pause", paused: d.paused });
        if (!d.paused && d.raw) {
            d.apply();
        }
    }

    function cycleInterval() {
        const next = d.intervalMs <= 1000 ? 2000 : (d.intervalMs <= 2000 ? 5000 : 1000);
        d.intervalMs = next;
        d.send({ op: "interval", ms: next });
    }

    function requestInspectPid(pid) {
        const p = parseInt(pid || 0);
        if (!p || p <= 0) {
            d.inspectedPid = 0;
            d.pidDetail = null;
            d.pidDetailLoading = false;
            d.pidDetailError = "";
            return;
        }
        d.inspectedPid = p;
        d.pidDetailLoading = true;
        d.pidDetailError = "";
        if (d.fixture === "") {
            d.send({ op: "inspectPid", pid: p });
        }
    }

    function signalPid(pid, sig) {
        const p = parseInt(pid || 0);
        if (!p || p <= 0) return;
        d.send({ op: "signalPid", pid: p, sig: sig });
    }

    function copyText(text) {
        const s = String(text ?? "");
        if (!s.length) return;
        Quickshell.execDetached(["sh", "-c", 'printf %s "$1" | wl-copy', "sh", s]);
        d.say("", "Copied to clipboard.");
    }

    Process {
        id: sampler
        running: d.fixture === "" && d.active
        command: ["python3", "-I", Quickshell.shellPath("scripts/activity/sample.py"), "--lazy-disk"]
        stdinEnabled: true
        onRunningChanged: {
            if (running) {
                if (d.intervalMs !== 2000) d.send({ op: "interval", ms: d.intervalMs });
                if (d.paused) d.send({ op: "pause", paused: true });
                if (d.diskRequested) d.send({ op: "diskEnsure" });
                if (d.inspectedPid > 0) d.send({ op: "inspectPid", pid: d.inspectedPid });
            }
        }
        stdout: SplitParser { onRead: line => d.receive(line) }
        onExited: {
            if (!d.active) return;
            d.readerFails++;
            restartReader.restart();
        }
    }

    onActiveChanged: {
        if (!active) {
            restartReader.stop();
            problemGone.stop();
        }
    }

    Timer {
        id: restartReader
        interval: 2000
        onTriggered: if (d.active && d.fixture === "") sampler.running = true
    }

    function send(obj) {
        if (d.fixture === "" && sampler.running)
            sampler.write(JSON.stringify(obj) + "\n");
    }

    function receive(line) {
        let m;
        try { m = JSON.parse(line); } catch (e) { return; }
        if (m.ev === "sample") {
            d.readerFails = 0;
            d.raw = m;
            d.smooth(m);
            if (!d.paused && (d.snap === null || !d.frozen || d.quit !== null)) {
                d.apply();
            }
            if (!d.paused && d.inspectedPid > 0 && d.active) {
                d.send({ op: "inspectPid", pid: d.inspectedPid });
            }
        } else if (m.ev === "pidDetail") {
            if (m.pid === d.inspectedPid) {
                d.pidDetailLoading = false;
                if (m.ok) {
                    d.pidDetail = m.detail;
                    d.pidDetailError = "";
                } else {
                    d.pidDetail = null;
                    d.pidDetailError = m.error ?? "Process is no longer running.";
                }
            }
        } else if (m.ev === "disk") {
            d.disk = m.disk;
            d.diskScanning = m.scanning === true;
        } else if (m.ev === "done") {
            if (m.op === "trashOld" || m.op === "clearCaches") {
                d.diskBusy = "";
                if (m.ok !== false) d.diskScanning = true;
            }
            if (m.ok === false) d.failed(m);
            else d.finished(m);
        } else if (m.ev === "error") {
            d.say(m.message || "That action could not be finished.", "");
        }
    }

    property string problem: ""
    property string notice: ""
    Timer {
        id: problemGone
        interval: 7000
        onTriggered: { d.problem = ""; d.notice = ""; }
    }
    function say(problem, notice) {
        d.problem = problem;
        d.notice = notice;
        if (d.active) problemGone.restart();
    }
    function failed(m) {
        if (m.op === "signalPid") {
            d.say(m.reason || "Could not update that process.", "");
        } else if (m.op === "quit") {
            const g = m.key ? d.group(m.key) : null;
            const mine = d.quit !== null && d.quit.key === m.key;
            const name = mine ? d.quit.name : (g ? d.groupLabel(g) : "That app");
            if (mine) d.quit = null;
            d.say(`${name} could not be closed from here.`, "");
        } else if (m.op === "trashOld") {
            d.say("The old downloads could not be moved to the trash.", "");
        } else if (m.op === "clearCaches") {
            d.say("The caches could not be cleared. Another clean-up may still be running.", "");
        } else if (m.op === "interrupt" || m.op === "close") {
            d.say("The session could not be stopped. Praxis may not be running.", "");
        }
    }
    function finished(m) {
        if (m.op === "signalPid") {
            const verbs = { TERM: "Sent close request to process.", KILL: "Force-quit process.", STOP: "Paused process.", CONT: "Resumed process." };
            d.say("", verbs[m.sig] ?? "Updated process.");
            if (d.inspectedPid === m.pid && d.active)
                d.send({ op: "inspectPid", pid: m.pid });
        } else if (m.op === "trashOld" && m.n > 0) {
            d.say("", m.n === 1 ? "Moved 1 file to the trash." : `Moved ${m.n} files to the trash.`);
        } else if (m.op === "clearCaches") {
            d.say("", "Caches cleared.");
        }
    }

    function smooth(m) {
        const b = m.battery;
        // Strictly track discharging draw only — never mix AC charging input watts into discharge estimates!
        if (b && b.discharging && b.watts !== null && b.watts !== undefined && b.watts > 0.1) {
            const seen = d.dischargeWattsSeen.concat([b.watts]).slice(-20);
            d.dischargeWattsSeen = seen;
            const sorted = seen.slice().sort((x, y) => x - y);
            d.dischargeWatts = sorted[Math.floor(sorted.length / 2)];
        } else if (b && !b.discharging) {
            d.dischargeWatts = 0;
            d.dischargeWattsSeen = [];
        }
        if (m.cpu?.busy === null || m.cpu?.busy === undefined)
            return;
        const share = Object.assign({}, d.cpuShare);
        for (const g of m.groups ?? []) {
            const pctTot = g.cpuPctTotal ?? ((g.cpu ?? 0) * 100);
            share[g.key] = (share[g.key] ?? pctTot) * 0.90 + pctTot * 0.10;
        }
        d.cpuShare = share;
    }

    Timer {
        interval: 1000
        repeat: true
        running: d.active && !d.paused
        onTriggered: {
            d.clock = Date.now();
            if (d.raw !== null && d.raw !== d.snap && !d.frozen)
                d.apply();
        }
    }
    onFrozenChanged: if (!frozen && !paused && raw !== snap && raw !== null) apply()

    function apply() {
        const s = d.raw;
        if (!s) return;
        d.snap = s;
        d.snapAt = Date.now();
        const total = s.mem.total || 1;
        const avail = s.mem.available ?? s.mem.avail ?? 0;
        const free = avail / total;
        const psiMem = s.mem.psiMemSome10 ?? s.psi?.mem ?? 0;
        d.memAlarm = d.memAlarm ? !(psiMem < 2 && free > 0.15) : (psiMem >= 10 || free < 0.10);
        if (d.quit !== null)
            d.followQuit(s);
    }

    // ------------------------------------------------------------------ closing & actions
    function group(key) {
        return (d.snap?.groups ?? []).find(g => g.key === key) ?? null;
    }
    function procByPid(pid) {
        return (d.snap?.processes ?? []).find(p => p.pid === pid) ?? null;
    }
    function procsInGroup(key) {
        return (d.snap?.processes ?? []).filter(p => p.groupKey === key);
    }
    function hostedIn(g) {
        const addrs = (g?.windows ?? []).map(w => w.address);
        return (d.snap?.groups ?? []).filter(x => x.kind === "cli" && addrs.includes(x.session?.window ?? ""));
    }
    function startQuit(item, anyway) {
        const g = d.group(item.key);
        if (!g || g.selfApp || g.id === "activity") return;
        const name = d.groupLabel(g);
        const hosted = d.hostedIn(g);
        if (hosted.length > 0 && !anyway) {
            const tool = d.toolNames[hosted[0].tool] ?? hosted[0].tool;
            d.quit = {
                key: item.key, name: name, item: item, phase: "confirm", at: Date.now(), mem: g.mem,
                hosted: hosted.length === 1 ? `a ${tool} session` : `${hosted.length} ${tool} sessions`
            };
            return;
        }
        d.quit = {
            key: item.key, name: name, mem: g.mem, at: Date.now(), phase: "closing",
            hadWindows: (g.windows?.length ?? 0) > 0, left: g.kind === "left", background: g.background ?? false
        };
        const tray = d.trayOf(g);
        if (tray && g.background)
            d.quitViaTray({ key: g.key, tray: tray });
        else
            d.send({ op: "quit", key: g.key });
    }
    function quitViaTray(item) {
        const o = trayQuitter.createObject(d, { item: item });
        if (!o) d.send({ op: "quit", key: item.key });
    }
    Component {
        id: trayQuitter
        Item {
            id: o
            property var item
            property bool done: false
            function settle(last) {
                if (o.done) return;
                const e = (opener.children?.values ?? []).find(x => !x.isSeparator && x.enabled && /^(quit|exit)\b/i.test((x.text ?? "").replace(/[_&]/g, "")));
                if (!e && !last) return;
                o.done = true;
                if (e) e.triggered();
                else d.send({ op: "quit", key: o.item.key });
                o.destroy();
            }
            QsMenuOpener {
                id: opener
                menu: o.item.tray.menu
                onChildrenChanged: o.settle(false)
            }
            Connections {
                target: opener.children
                function onValuesChanged() { o.settle(false); }
            }
            Timer {
                running: true
                interval: 1500
                onTriggered: o.settle(true)
            }
        }
    }
    function trayOf(g) {
        return g?.tray ? (SystemTray.items.values.find(t => t.id === g.tray) ?? null) : null;
    }
    function forceQuit(key) {
        d.send({ op: "quit", key: key, force: true });
        if (d.quit && d.quit.key === key)
            d.quit = Object.assign({}, d.quit, { phase: "closing", forced: true });
    }
    function keepRunning() { d.quit = null; }
    function waitMore() {
        if (d.quit)
            d.quit = Object.assign({}, d.quit, { phase: "closing", at: Date.now() });
    }
    function followQuit(s) {
        const q = d.quit;
        if (!q || q.phase === "confirm") return;
        const g = (s.groups ?? []).find(x => x.key === q.key);
        const t = (Date.now() - q.at) / 1000;
        if (!g) {
            if (q.phase !== "freed") {
                d.quit = Object.assign({}, q, { phase: "freed", freedAt: Date.now() });
                d.say("", `Closed ${q.name} (freed ${d.gb(q.mem)}).`);
            } else if (Date.now() - q.freedAt > 5000) {
                d.quit = null;
            }
            return;
        }
        if (q.phase === "closing" && !q.forced && q.hadWindows && (g.windows?.length ?? 0) > 0 && t > 2.5)
            d.quit = Object.assign({}, q, { phase: "asking", confirmForce: false });
        else if (q.phase === "asking" && (g.windows?.length ?? 0) === 0)
            d.quit = Object.assign({}, q, { phase: "closing", confirmForce: false });
        else if (q.phase === "closing" && (g.windows?.length ?? 0) === 0 && t > 6 && !q.background) {
            d.quit = Object.assign({}, q, { phase: "stuck" });
            d.stuck(q.key);
        }
    }
    function stuckFromPid(pid, seconds) {
        const g = (d.raw?.groups ?? []).find(x => (x.pids ?? []).includes(pid));
        if (!g) return "";
        if (d.snap !== d.raw) d.apply();
        d.quit = {
            key: g.key, pid: pid, name: d.groupLabel(g), mem: g.mem,
            at: Date.now() - seconds * 1000, phase: "stuck", hadWindows: true, frozenApp: true
        };
        return g.key;
    }

    function act(item, what) {
        if (what === "quit") {
            if (item.kind === "agent" || item.kind === "cli") {
                if (item.session?.id) d.send({ op: "close", id: item.session.id });
                else if (item.unit) d.send({ op: "closeScope", unit: item.unit });
            } else {
                d.startQuit(item, false);
            }
        } else if (what === "quitAnyway") {
            if (d.quit?.item) d.startQuit(d.quit.item, true);
        } else if (what === "forceQuit") {
            d.forceQuit(item.key);
        } else if (what === "keep") {
            d.keepRunning();
        } else if (what === "waitMore") {
            d.waitMore();
        } else if (what === "focus") {
            const g = d.group(item.key);
            const w = g?.windows?.[g.windows.length - 1];
            if (w?.address)
                Quickshell.execDetached(["hyprctl", "dispatch", `hl.dsp.focus({ window = "address:${w.address}" })`]);
        } else if (what === "showWindow") {
            if (item.address)
                Quickshell.execDetached(["hyprctl", "dispatch", `hl.dsp.focus({ window = "address:${item.address}" })`]);
        } else if (what === "closeWindow") {
            if (item.address)
                Quickshell.execDetached(["hyprctl", "dispatch", `hl.dsp.window.close({ window = "address:${item.address}" })`]);
        } else if (what === "openTray") {
            item.tray?.activate();
        } else if (what === "letFinish") {
            const l = Object.assign({}, d.letFinish);
            l[item.key] = true;
            d.letFinish = l;
        } else if (what === "stop") {
            d.send({ op: "interrupt", id: item.id || item.session?.id || "" });
        } else if (what === "closeSession") {
            if (item.id || item.session?.id) d.send({ op: "close", id: item.id || item.session.id });
            else if (item.unit) d.send({ op: "closeScope", unit: item.unit });
        } else if (what === "praxis") {
            const sid = item.id || item.session?.id || "";
            if (sid)
                Quickshell.execDetached(["sh", "-c", `"\${TACIT_BIN:-$HOME/.local/bin}/tacit-app" ensure praxis >/dev/null && "\${TACIT_BIN:-$HOME/.local/bin}/tacit-app" call praxis open "$1" >/dev/null; "\${TACIT_BIN:-$HOME/.local/bin}/tacit-app" call praxis present >/dev/null; "\${TACIT_BIN:-$HOME/.local/bin}/tacit-app" focus praxis`, "sh", sid]);
        } else if (what === "dim" || what === "brighten") {
            const delta = what === "brighten" ? "+ 0.15" : "- 0.15";
            const ctlArg = what === "brighten" ? "15%+" : "15%-";
            Quickshell.execDetached(["sh", "-c",
                'v=$(qs -p "$1" ipc call brightness get 2>/dev/null); '
                + 'if [ -n "$v" ] && awk "BEGIN { exit !($v >= 0) }"; then '
                + `nv=$(awk "BEGIN { x = $v ${delta}; if (x < 0.05) x = 0.05; if (x > 1.0) x = 1.0; printf \\"%.2f\\", x }"); `
                + 'qs -p "$1" ipc call brightness set "$nv" >/dev/null 2>&1 && exit 0; fi; '
                + `sh "$2" set ${ctlArg}`, "sh", Directories.shellFile, `${Directories.scriptPath}/backlight-ctrl.sh`]);
        } else if (what === "openFolder") {
            if (item.path)
                Quickshell.execDetached([`${Directories.tacitBin}/files-open`, item.path]);
        } else if (what === "askTrashOld") {
            d.diskConfirm = "trashOld";
        } else if (what === "askClearCaches") {
            d.diskConfirm = "clearCaches";
        } else if (what === "cancelDiskConfirm") {
            d.diskConfirm = "";
        } else if (what === "confirmTrashOld" || what === "trashOld") {
            if (d.diskBusy !== "") return;
            d.diskConfirm = "";
            d.diskBusy = "trashOld";
            d.send({ op: "trashOld" });
        } else if (what === "confirmClearCaches" || what === "clearCaches") {
            if (d.diskBusy !== "") return;
            d.diskConfirm = "";
            d.diskBusy = "clearCaches";
            d.send({ op: "clearCaches" });
        } else if (what === "rescanDisk") {
            if (d.diskScanning) return;
            d.diskScanning = true;
            d.send({ op: "rescanDisk" });
        }
    }

    // ------------------------------------------------------------------ consistent everyday unit formatters (exact binary 1024-base, SI kB matching Pinax)
    function gb(bytes) {
        const b = Math.max(0, Number(bytes) || 0);
        if (b >= 1073741824)
            return `${(b / 1073741824).toFixed(b >= 10 * 1073741824 ? 1 : 2)} GB`;
        if (b >= 1048576)
            return `${(b / 1048576).toFixed(b >= 100 * 1048576 ? 0 : 1)} MB`;
        if (b >= 1024)
            return `${Math.round(b / 1024)} kB`;
        return `${Math.round(b)} B`;
    }
    // Self-contained (no outer `d.` refs) for standalone unit test extraction
    function diskGb(bytes) {
        const b = Math.max(0, Number(bytes) || 0);
        if (b >= 1073741824)
            return `${(b / 1073741824).toFixed(b >= 100 * 1073741824 ? 0 : 1)} GB`;
        if (b >= 1048576)
            return `${Math.max(1, Math.round(b / 1048576))} MB`;
        if (b >= 1024)
            return `${Math.round(b / 1024)} kB`;
        return `${Math.round(b)} B`;
    }
    function fmtRate(bps) {
        const b = Math.max(0, Number(bps) || 0);
        if (b < 512) return "0 B/s";
        if (b >= 1073741824) return `${(b / 1073741824).toFixed(1)} GB/s`;
        if (b >= 1048576) return `${(b / 1048576).toFixed(1)} MB/s`;
        return `${Math.round(b / 1024)} kB/s`;
    }
    function fmtProcIo(readBps, writeBps) {
        const r = Math.max(0, Number(readBps) || 0);
        const w = Math.max(0, Number(writeBps) || 0);
        if (r < 512 && w < 512) return "Idle";
        if (r >= 512 && w >= 512) return `${d.fmtRate(r)} read · ${d.fmtRate(w)} write`;
        return w >= 512 ? `Writing ${d.fmtRate(w)}` : `Reading ${d.fmtRate(r)}`;
    }
    function fmtCpu(pct) {
        const v = Math.max(0, Number(pct) || 0);
        return v >= 100 ? `${Math.round(v)}%` : `${v.toFixed(1)}%`;
    }
    function pct(f) {
        return `${Math.round((Number(f) || 0) * 100)}%`;
    }
    function fmtCpuTime(sec) {
        const s = Math.max(0, Math.round(Number(sec) || 0));
        if (s < 60) return `${s}s`;
        const m = Math.floor(s / 60), rs = s % 60;
        if (m < 60) return `${m}m ${rs}s`;
        const h = Math.floor(m / 60), rm = m % 60;
        return `${h}h ${rm}m`;
    }
    function dur(sec) {
        const m = Math.round(sec / 60);
        if (m < 1) return `${Math.round(sec)} seconds`;
        if (m < 60) return m === 1 ? "1 minute" : `${m} minutes`;
        const h = Math.floor(m / 60), r = m % 60;
        return r === 0 ? `${h} h` : `${h} h ${r} min`;
    }
    function stateWord(st) {
        const map = { R: "Active", S: "Idle", D: "Waiting on disk", T: "Paused", t: "Tracing", I: "Idle", Z: "Ended" };
        return map[st] ?? (st || "Unknown");
    }

    // ------------------------------------------------------------------ names & icons
    readonly property var appNames: ({
        zen: "Zen", foot: "Terminal", chromium: "Chromium", praxis: "Praxis", graphis: "Graphis",
        viewer: "Viewer", settings: "Settings", opsis: "Thyris", activity: "Activity",
        welcome: "Welcome", store: "Apps", help: "Help", setup: "Setup", antigravity: "Antigravity"
    })
    readonly property var toolNames: ({
        claude: "Claude", codex: "Codex", antigravity: "Antigravity", opencode: "OpenCode", pi: "pi"
    })
    readonly property var syms: ({
        praxis: "forum", graphis: "code", settings: "settings", opsis: "public", chromium: "public",
        zen: "public", files: "folder", foot: "terminal", viewer: "image", store: "apps",
        help: "help", activity: "monitoring", antigravity: "code",
        hyprland: "desktop_windows", quickshell: "layers",
        pipewire: "volume_up", "pipewire-pulse": "volume_up", wireplumber: "tune",
        "agent-host": "smart_toy", praxisd: "hub", grammad: "mic", "gramma-praxis-bridge": "mic",
        "tacit-cef-host": "language", kdeconnectd: "smartphone", calendard: "calendar_today",
        "tacit-memsaver": "memory", "tacit-dusk": "brightness_4", flowd: "mic",
        "dbus-broker": "swap_horiz", "gnome-keyring-daemon": "key", "gvfs-daemon": "folder_shared",
        "at-spi-dbus-bus": "accessibility_new", "xdg-desktop-portal": "open_in_new",
        "xdg-desktop-portal-hyprland": "open_in_new", "xdg-desktop-portal-gtk": "open_in_new",
        "xdg-document-portal": "description",
        NetworkManager: "wifi", bluetooth: "bluetooth", polkit: "shield",
        "systemd-udevd": "developer_board", "systemd-journald": "description", "systemd-resolved": "dns",
        "systemd-logind": "person", "systemd-timesyncd": "schedule", "systemd-userdbd": "badge",
        "power-profiles-daemon": "speed", upower: "bolt", "book4-charge": "battery_charging_full",
        earlyoom: "health_and_safety", sddm: "login", kthreads: "memory", session: "window",
        "cma-watch": "chip"
    })
    function netLabel(iface) {
        const n = String(iface ?? "").toLowerCase();
        if (!n) return "Network";
        if (n.startsWith("wl")) return "Wi-Fi";
        if (n.startsWith("en") || n.startsWith("eth")) return "Ethernet";
        if (n.startsWith("usb")) return "USB";
        if (n.startsWith("ww")) return "Cellular";
        if (n.startsWith("wg") || n.startsWith("tun") || n.startsWith("tailscale")) return "VPN";
        return iface;
    }
    function mountLabel(mnt) {
        if (mnt === "/") return "System drive";
        if (mnt === "/home") return "Home drive";
        if (mnt === "/boot" || mnt === "/boot/efi" || mnt === "/efi") return "Boot partition";
        const parts = String(mnt ?? "").split("/").filter(Boolean);
        return parts.length > 0 ? parts[parts.length - 1] : mnt;
    }
    function diskDevLabel(devName) {
        const n = String(devName ?? "").toLowerCase();
        if (n.startsWith("nvme")) return "NVMe drive";
        if (n.startsWith("sd")) return "Internal drive";
        if (n.startsWith("mmcblk")) return "Flash storage";
        if (n.startsWith("vd")) return "Virtual drive";
        return devName || "Storage drive";
    }
    function shortGpuName(name) {
        const n = String(name ?? "").trim();
        if (!n || n === "GPU") return "Integrated";
        return n.replace(/^Qualcomm\s+/i, "").replace(/^AMD\s+/i, "").replace(/^Intel\s+/i, "").replace(/^NVIDIA\s+/i, "");
    }
    function entryOf(id) {
        return DesktopEntries.heuristicLookup(id) ?? DesktopEntries.heuristicLookup(String(id).replace(/_/g, "-"));
    }
    function groupLabel(g) {
        if (!g) return "";
        if (g.label && g.label.length > 0) return g.label;
        if (g.kind === "app") {
            const n = d.appNames[g.id] ?? d.entryOf(g.id)?.name ?? String(g.id).replace(/[_-]+/g, " ");
            return n.charAt(0).toUpperCase() + n.slice(1);
        }
        return g.id || g.key || "";
    }
    function groupSym(g) {
        if (!g) return "memory";
        if (d.syms[g.id]) return d.syms[g.id];
        if (g.category === "app") return "apps";
        if (g.category === "agent") return "smart_toy";
        if (g.category === "user_service") return "settings_suggest";
        if (g.category === "system_service") return "dns";
        return "memory";
    }
    function categoryLabel(cat) {
        if (cat === "app") return "App";
        if (cat === "agent") return "Agent";
        if (cat === "user_service") return "User service";
        if (cat === "system_service") return "System service";
        return "Kernel";
    }

    // Quiet live badges for the Stratum Plane -1 navigation rail (matches Settings/Pinax rail)
    readonly property string cpuRailBadge: d.snap?.cpu?.busyPct !== null && d.snap?.cpu?.busyPct !== undefined
        ? `${Math.round(d.snap.cpu.busyPct)}%` : ""
    readonly property string procsRailBadge: d.snap?.cpu?.userProcCount
        ? String(d.snap.cpu.userProcCount) : ""
    readonly property string storageRailBadge: d.disk ? d.diskGb(d.disk.free) : ""
    readonly property string powerRailBadge: {
        const b = d.snap?.battery;
        if (!b || b.pct === null || b.pct === undefined) return "";
        return `${Math.round(b.pct)}%`;
    }
    readonly property bool powerWarn: !!(d.snap?.battery?.discharging && (d.snap.battery.pct ?? 100) <= 15)
    readonly property bool storageWarn: !!(d.disk && (d.disk.total ?? 0) > 0 && ((d.disk.free ?? 0) / d.disk.total) < 0.15)
    readonly property string powerTabBadge: powerRailBadge
    readonly property string storageTabBadge: storageRailBadge

    // ------------------------------------------------------------------ Overview model (ZERO fudge factors!)
    readonly property var overview: d.snap ? d.makeOverview() : null
    function makeOverview() {
        const s = d.snap;
        const _entries = DesktopEntries.applications.values.length;
        const mem = s.mem ?? {};
        const cpu = s.cpu ?? {};
        const gpu = s.gpu ?? {};
        const dio = s.diskIo ?? { readBps: 0, writeBps: 0, readIops: 0, writeIops: 0, devices: [] };
        const net = s.net ?? { rxBps: 0, txBps: 0, rxTotal: 0, txTotal: 0, interfaces: [] };
        const bat = s.battery;

        const total = mem.total || 1;
        const avail = mem.available ?? mem.avail ?? 0;
        const used = mem.used ?? Math.max(0, total - avail);
        const busy = cpu.busy ?? 0;
        const busyPct = cpu.busyPct ?? (busy * 100);

        const groups = (s.groups ?? []).filter(g => g.category !== "kernel");
        const byMem = groups.slice().sort((a, b) => (b.mem ?? 0) - (a.mem ?? 0));
        const byCpu = groups.slice().sort((a, b) => (b.cpuPctTotal ?? ((b.cpu ?? 0) * 100)) - (a.cpuPctTotal ?? ((a.cpu ?? 0) * 100)) || (a.key < b.key ? -1 : 1));

        // Honest status headline (no trailing period; never repeats KPI values verbatim)
        let mode = "calm";
        let alarm = false;
        let headline = "System running calmly";
        let subline = `${cpu.n ?? 0} cores · ${d.gb(total)} usable memory · ${cpu.userProcCount ?? groups.length} running processes`;

        const throttled = groups.filter(g => g.hitLimit || (g.psiFull ?? 0) >= 25)
            .sort((a, b) => (b.psiFull ?? 0) - (a.psiFull ?? 0) || b.mem - a.mem);
        const topCpu = byCpu[0] ?? null;

        if (d.quit && d.quit.phase === "stuck") {
            mode = "stuck"; alarm = true;
            headline = `${d.quit.name} is not answering`;
            subline = "Open Processes to wait or force quit";
        } else if (d.memAlarm) {
            mode = "memory"; alarm = true;
            if (throttled.length > 0 && (avail / total) >= 0.15) {
                const c = throttled[0];
                headline = `${d.groupLabel(c)} hit its memory limit`;
                subline = `Slowed at its memory cap while ${d.gb(avail)} of ${d.gb(total)} stays free`;
            } else {
                headline = "Memory pressure is high";
                subline = `${d.gb(avail)} free of ${d.gb(total)} usable memory`;
            }
        } else if (topCpu && (topCpu.cpu ?? 0) >= 0.5 && (topCpu.busyFor ?? 0) >= 20 && busy >= 0.75 && !d.letFinish[topCpu.key]) {
            mode = "cpu"; alarm = true;
            headline = `${d.groupLabel(topCpu)} is using heavy processor load`;
            subline = `Sustaining ${d.fmtCpu(topCpu.cpuPctTotal ?? (topCpu.cpu * 100))} of total CPU for ${d.dur(topCpu.busyFor)}`;
        } else if (busyPct >= 80) {
            mode = "busy"; alarm = false;
            headline = "System under heavy load";
        }

        // Exact 4-part memory reconciliation (uniform 1-decimal GB so every displayed sum holds literally:
        // Apps + System === Used, Cached + Free === Available, Used + Available === Total!)
        const appsBytes = Math.min(used, (mem.anon ?? 0) + (mem.shmem ?? 0));
        const sysBytes = Math.max(0, used - appsBytes);
        const freeBytes = Math.min(avail, mem.free ?? 0);
        const cacheBytes = Math.max(0, avail - freeBytes);
        const swapUsed = mem.swapUsed ?? Math.max(0, (mem.swapTotal ?? 0) - (mem.swapFree ?? 0));
        const psiSome = mem.psiMemSome10 ?? 0;
        const pressureWord = psiSome >= 10 ? "High" : (psiSome >= 2 ? "Elevated" : "Normal");

        const totalG = Math.round((total / 1073741824) * 10) / 10;
        const usedG = Math.min(totalG, Math.round((used / 1073741824) * 10) / 10);
        const availG = Math.max(0, Math.round((totalG - usedG) * 10) / 10);
        const appsG = Math.min(usedG, Math.round((appsBytes / 1073741824) * 10) / 10);
        const sysG = Math.max(0, Math.round((usedG - appsG) * 10) / 10);
        const cacheG = Math.min(availG, Math.round((cacheBytes / 1073741824) * 10) / 10);
        const freeG = Math.max(0, Math.round((availG - cacheG) * 10) / 10);
        const fmtG1 = v => `${v.toFixed(1)} GB`;

        const memSummary = {
            segments: [
                { key: "apps", label: "Apps", bytes: appsBytes, value: fmtG1(appsG), frac: appsBytes / total, tone: "accent" },
                { key: "sys", label: "System", bytes: sysBytes, value: fmtG1(sysG), frac: sysBytes / total, tone: "sec" },
                { key: "cache", label: "Cached", bytes: cacheBytes, value: fmtG1(cacheG), frac: cacheBytes / total, tone: "tint" },
            ],
            rows: [
                { key: "apps", label: "Apps", value: fmtG1(appsG), tone: "accent" },
                { key: "sys", label: "System", value: fmtG1(sysG), tone: "sec" },
                { key: "cache", label: "Cached", value: fmtG1(cacheG), tone: "tint" },
                { key: "free", label: "Free", value: fmtG1(freeG), tone: "well" },
            ],
            availableLabel: `${fmtG1(availG)} available`,
            usedLabel: `${fmtG1(usedG)} used`,
            totalLabel: fmtG1(totalG),
            swapLabel: (mem.swapTotal ?? 0) > 0 ? `${d.gb(swapUsed)} of ${d.gb(mem.swapTotal)}` : "None",
            pressureWord: pressureWord,
            pressureWarn: psiSome >= 10
        };

        // Full exact /proc/meminfo breakdown preserved for progressive Technical details disclosure
        const memRows = [
            { key: "anon", label: "Anonymous (apps & heaps)", value: d.gb(mem.anon ?? 0), desc: "Active + Inactive anonymous pages" },
            { key: "shmem", label: "Shared memory (Shmem)", value: d.gb(mem.shmem ?? 0), desc: "tmpfs, IPC, and graphics buffers" },
            { key: "fileCache", label: "File cache (reclaimable)", value: d.gb(mem.fileCache ?? 0), desc: "Buffers + page cache + reclaimable slab" },
            { key: "slab", label: "Kernel slab (unreclaimable)", value: d.gb(mem.kernelSlab ?? 0), desc: "SUnreclaim kernel allocations" },
            { key: "pt", label: "Page tables", value: d.gb(mem.pageTables ?? 0), desc: "Virtual-to-physical translation tables" },
            { key: "free", label: "Free (unallocated RAM)", value: d.gb(mem.free ?? 0), desc: "Immediately free physical pages" },
        ];
        if ((mem.unevictable ?? 0) > 0) {
            memRows.splice(5, 0, { key: "unev", label: "Unevictable (mlocked)", value: d.gb(mem.unevictable), desc: "Pinned pages that cannot be paged out" });
        }
        if ((mem.swapTotal ?? 0) > 0) {
            const zInfo = (mem.zramComp ?? 0) > 0
                ? `${d.gb(mem.zramComp)} in RAM · ${(mem.zramRatio ?? 0).toFixed(2)}× ZRAM`
                : "Disk/swap backed";
            memRows.push({
                key: "swap", label: "Swap / ZRAM",
                value: `${d.gb(swapUsed)} / ${d.gb(mem.swapTotal)}`,
                desc: zInfo
            });
        }
        memRows.push({
            key: "psi", label: "Memory pressure (PSI 10s)",
            value: `some ${psiSome.toFixed(1)}% · full ${(mem.psiMemFull10 ?? 0).toFixed(1)}%`,
            desc: "Kernel stall pressure average"
        });

        // Honest power vital (unsigned magnitude paired with directional word — never double negative!)
        let powerVal = "On AC";
        let powerSub = "Power adapter";
        if (bat) {
            powerVal = `${bat.pct ?? 0}%`;
            if (bat.charging) {
                powerSub = bat.watts !== null && bat.watts !== undefined ? `Charging · ${Math.abs(bat.watts).toFixed(1)} W` : "Charging";
            } else if (bat.discharging) {
                powerSub = bat.watts !== null && bat.watts !== undefined ? `Battery · ${Math.abs(bat.watts).toFixed(1)} W` : "On battery";
            } else {
                powerSub = bat.ac ? "Plugged in" : (bat.status || "Idle");
            }
        }

        const primaryNet = (net.interfaces ?? []).find(i => i.up) ?? (net.interfaces ?? [])[0] ?? null;
        const gpuVal = (gpu.busyPct ?? 0) >= 0.5
            ? d.fmtCpu(gpu.busyPct)
            : ((gpu.memResident ?? 0) > 0 ? d.gb(gpu.memResident) : (gpu.freqMhz ? `${gpu.freqMhz} MHz` : "Idle"));
        const gpuSub = [
            d.shortGpuName(gpu.name),
            (gpu.tempC !== null && gpu.tempC !== undefined) ? `${Math.round(gpu.tempC)}°C` : ""
        ].filter(Boolean).join(" · ") || "Graphics";

        const vitals = [
            {
                key: "cpu", label: "CPU", value: d.fmtCpu(busyPct),
                sub: [
                    cpu.tempC !== null && cpu.tempC !== undefined ? `${Math.round(cpu.tempC)}°C` : "",
                    cpu.freqMhz ? `${(cpu.freqMhz / 1000).toFixed(2)} GHz` : ""
                ].filter(Boolean).join(" · ") || `Load ${(cpu.load1 ?? 0).toFixed(2)}`,
                warn: busyPct >= 85
            },
            {
                key: "mem", label: "Memory", value: `${d.gb(used)}`,
                sub: `${d.gb(avail)} free`,
                warn: d.memAlarm
            },
            {
                key: "gpu", label: "GPU",
                value: gpuVal,
                sub: gpuSub,
                warn: false
            },
            {
                key: "disk", label: "Disk I/O",
                value: d.fmtRate((dio.readBps ?? 0) + (dio.writeBps ?? 0)),
                sub: `R ${d.fmtRate(dio.readBps)} · W ${d.fmtRate(dio.writeBps)}`,
                warn: false
            },
            {
                key: "net", label: "Network",
                value: `↓ ${d.fmtRate(net.rxBps)}`,
                sub: `↑ ${d.fmtRate(net.txBps)}${primaryNet ? " · " + d.netLabel(primaryNet.name) : ""}`,
                warn: false
            },
            {
                key: "power", label: "Power", value: powerVal, sub: powerSub,
                warn: !!(bat && bat.discharging && (bat.pct ?? 100) <= 15)
            }
        ];

        const mapConsumer = (g, isCpu) => {
            const pctTot = g.cpuPctTotal ?? ((g.cpu ?? 0) * 100);
            const detail = g.n > 1
                ? `${g.n} processes`
                : d.categoryLabel(g.category);
            return {
                key: g.key,
                n: d.groupLabel(g),
                detail: detail,
                sym: d.groupSym(g),
                c1: isCpu ? d.fmtCpu(pctTot) : d.gb(g.mem ?? 0),
                c2: "",
                open: true,
                quit: "",
                group: g
            };
        };

        const backgroundApps = groups.filter(g => g.kind === "app" && g.background).map(g => ({
            key: g.key,
            n: d.groupLabel(g),
            detail: "No open window",
            sym: d.groupSym(g),
            c1: d.gb(g.mem ?? 0),
            open: true,
            quit: g.selfApp ? "" : "Quit",
            group: g
        }));

        return {
            mode, alarm, headline, subline, vitals,
            memGauge: { value: used / total, word: `${d.gb(avail)} available`, warn: d.memAlarm },
            memSummary,
            memRows,
            cpu,
            gpu: {
                shortName: d.shortGpuName ? d.shortGpuName(gpu.name) : (gpu.name || "GPU"),
                memLabel: (gpu.memResident ?? 0) > 0 ? d.gb(gpu.memResident) : "",
                busyPct: gpu.busyPct ?? 0,
                tempC: gpu.tempC,
                freqMhz: gpu.freqMhz
            },
            diskIo: dio,
            net: {
                rxBps: net.rxBps ?? 0,
                txBps: net.txBps ?? 0,
                label: primaryNet ? (d.netLabel ? d.netLabel(primaryNet.name) : primaryNet.name) : "Network"
            },
            power: {
                value: powerVal,
                sub: powerSub,
                warn: !!(bat && bat.discharging && (bat.pct ?? 100) <= 15)
            },
            cores: cpu.cores ?? [],
            topMem: byMem.slice(0, 5).map(g => mapConsumer(g, false)),
            topCpu: byCpu.filter(g => (g.cpuPctTotal ?? ((g.cpu ?? 0) * 100)) >= 0.1).slice(0, 5).map(g => mapConsumer(g, true)),
            backgroundApps
        };
    }

    // Preserved truthful summary helper (zero fake "Graphics and kernel" residual, zero Math.ceil)
    function makeNow() {
        return d.makeOverview();
    }

    // ------------------------------------------------------------------ Power page (ZERO fabricated watts!)
    function powerPage() {
        const s = d.snap;
        const b = s?.battery;
        const groups = (s?.groups ?? []).filter(g => g.category !== "kernel");

        // Rank apps, agents, and services strictly by normalized total-system CPU % & cumulative CPU time
        const impact = groups.map(g => {
            const liveCpu = g.cpuPctTotal ?? ((g.cpu ?? 0) * 100);
            const avgCpu = d.cpuShare[g.key] ?? liveCpu;
            const cpuSec = g.cpuTimeSec ?? 0;
            return {
                key: g.key,
                n: d.groupLabel(g),
                category: g.category,
                detail: `${d.categoryLabel(g.category)} · ${d.fmtCpuTime(cpuSec)} processor time`,
                sym: d.groupSym(g),
                liveCpu: liveCpu,
                avgCpu: avgCpu,
                cpuSec: cpuSec,
                c1: d.fmtCpu(liveCpu),
                c2: d.fmtCpu(avgCpu),
                open: true,
                quit: (g.kind === "app" && !g.selfApp) ? "Quit" : "",
                group: g
            };
        }).filter(x => x.liveCpu >= 0.1 || x.avgCpu >= 0.1 || x.cpuSec >= 5.0)
          .sort((a, b2) => (b2.avgCpu - a.avgCpu) || (b2.liveCpu - a.liveCpu) || (b2.cpuSec - a.cpuSec));

        if (!b) {
            return {
                hasBattery: false,
                headline: "Running on external power",
                rest: "No battery detected on this computer",
                gauge: null,
                healthSpecs: [],
                powerSpecs: [],
                techSpecs: [],
                specs: [],
                canDim: false,
                canDimInline: false,
                impact: impact.slice(0, 20)
            };
        }

        const charging = !!b.charging;
        const discharging = !!b.discharging;
        const full = b.status === "Full" || (b.status === "Not charging" && (b.pct ?? 0) >= 95);
        const watts = b.watts ?? 0;
        const drawW = discharging ? (d.dischargeWatts || watts) : 0;

        let headline = `${b.pct ?? 0}%`;
        let rest = "";
        if (full) {
            headline = "Fully charged";
            rest = "Plugged in · battery full";
        } else if (charging) {
            const eta = (b.whFull && b.wh !== null && b.wh !== undefined && watts > 0.5 && b.whFull > b.wh)
                ? `Full in about ${d.dur((b.whFull - b.wh) / watts * 3600)} · `
                : "";
            headline = `Charging · ${b.pct ?? 0}%`;
            rest = watts > 0.2 ? `${eta}Charging at ${Math.abs(watts).toFixed(1)} W` : `${eta}Power adapter`;
        } else if (discharging) {
            const eta = (b.wh && drawW > 0.3) ? `About ${d.dur(b.wh / drawW * 3600)} remaining` : `${b.pct ?? 0}% remaining`;
            headline = eta;
            rest = drawW > 0.2 ? `Drawing ${Math.abs(drawW).toFixed(1)} W from battery` : "Running on battery power";
        } else {
            headline = `${b.pct ?? 0}% · ${b.status || "Plugged in"}`;
            rest = b.ac ? "Plugged in on external power" : "Battery idle";
        }

        const healthSpecs = [];
        if (b.healthPct !== null && b.healthPct !== undefined) {
            healthSpecs.push({ label: "Battery health", value: `${b.healthPct.toFixed(1)}%` });
        }
        if (b.whFull && b.whDesign) {
            healthSpecs.push({ label: "Full capacity", value: `${b.whFull.toFixed(1)} of ${b.whDesign.toFixed(1)} Wh` });
        }
        if (b.wh !== null && b.wh !== undefined && b.whFull) {
            healthSpecs.push({ label: "Current energy", value: `${b.wh.toFixed(1)} Wh` });
        }
        if (b.cycles !== null && b.cycles !== undefined) {
            healthSpecs.push({ label: "Cycle count", value: `${b.cycles} cycles` });
        }

        const powerSpecs = [
            { label: "Power source", value: charging ? "External power (charging)" : discharging ? "Battery" : (b.ac ? "External power" : (b.status || "Idle")) },
            {
                label: charging ? "Charger input" : "Battery power",
                value: watts > 0.05
                    ? (charging ? `+${watts.toFixed(1)} W` : (discharging ? `-${watts.toFixed(1)} W` : `${watts.toFixed(1)} W`))
                    : "0.0 W"
            }
        ];
        if (b.profile) {
            const profNice = b.profile.charAt(0).toUpperCase() + b.profile.slice(1).replace(/-/g, " ");
            powerSpecs.push({ label: "Power profile", value: profNice });
        }
        const lightPct = (b.light !== null && b.light !== undefined) ? Math.round(b.light * 100) : null;
        if (lightPct !== null) {
            powerSpecs.push({ label: "Display brightness", value: `${lightPct}%`, isBrightness: true });
        }

        const techSpecs = [];
        if (b.voltageV !== null && b.voltageV !== undefined) {
            const curStr = (b.currentA !== null && b.currentA !== undefined)
                ? ` · ${b.currentA >= 0 ? "+" : ""}${b.currentA.toFixed(2)} A`
                : "";
            techSpecs.push({ label: "Voltage & current", value: `${b.voltageV.toFixed(2)} V${curStr}` });
        }
        if (b.technology) {
            techSpecs.push({ label: "Chemistry", value: b.technology });
        }

        const specs = healthSpecs.concat(powerSpecs).concat(techSpecs);

        return {
            hasBattery: true,
            pct: b.pct ?? 0,
            charging,
            discharging,
            headline,
            rest,
            gauge: { value: (b.pct ?? 0) / 100, word: `${b.pct ?? 0}%`, warn: discharging && (b.pct ?? 100) <= 15 },
            healthSpecs,
            powerSpecs,
            techSpecs,
            specs,
            canDim: discharging && (b.light ?? 0) > 0.2,
            canDimInline: (b.light ?? 0) > 0.2,
            lightPct,
            impact: impact.slice(0, 24)
        };
    }

    // ------------------------------------------------------------------ Storage & I/O page
    readonly property var folderSyms: ({
        Videos: "movie", Downloads: "download", Pictures: "image", Music: "music_note",
        Documents: "description", Desktop: "desktop_windows", Caches: "folder_special",
        "App data": "inventory_2", "Tacit and apps": "deployed_code", "Tacit bundles": "deployed_code",
        "System & apps": "hard_drive", "Other accounts, root & unindexed": "history",
        dev: "code", Projects: "code"
    })
    function diskPage() {
        const k = d.disk;
        if (!k) return null;
        const total = k.total || 1;
        const free = k.free ?? 0;
        const reserved = k.reserved ?? 0;
        const used = k.used ?? Math.max(0, total - free - reserved);
        const order = (k.folders ?? []).slice().sort((a, b) => b.size - a.size);
        const folders = order.filter(f => f.size >= 1e8).map(f => {
            const kids = f.children ?? [];
            const rawName = f.name === "System & packages" ? "System & apps" : (f.name ?? "");
            const displayName = rawName ? (rawName.charAt(0).toUpperCase() + rawName.slice(1)) : "";
            const pathVal = (f.path ?? "") || (rawName === "App data" ? d.home : "");
            const canOpen = (pathVal !== "") || kids.length > 0;
            const detail = rawName === "Caches" ? "All cache folders · inspect before removing"
                : rawName === "App data" ? (kids.length > 0 ? `${kids.length} hidden folders` : "Hidden app settings")
                : rawName === "System & apps" ? "OS files, services & installed apps"
                : "";
            return {
                key: `dir:${rawName}`, n: displayName, detail: detail, path: pathVal, children: kids,
                sym: d.folderSyms[rawName] ?? d.folderSyms[displayName] ?? "folder",
                c1: d.diskGb(f.size), size: f.size,
                mine: (f.path ?? "") !== "" && (!f.hidden || rawName === "Caches"),
                quit: "", open: canOpen
            };
        });
        const shownMine = folders.filter(f => f.mine);
        const isPlural = name => name.includes(" and ") || name.includes(" & ") || name.endsWith("s");
        const top = folders[0] ?? null;
        const rest = d.diskScanning
            ? "Measuring folder sizes on your system drive…"
            : shownMine.length >= 2 ? `${shownMine[0].n} and ${shownMine[1].n} take the most of your files.`
            : shownMine.length === 1 ? `${shownMine[0].n} takes the most of your files.`
            : top ? `${top.n} ${isPlural(top.n) ? "use" : "uses"} the most space on this drive.`
            : "";

        const can = [];
        const old = k.old ?? { n: 0, size: 0 };
        const caches = k.caches ?? { size: 0 };
        // Safest cleanup (temporary caches) first with calm elevated action; personal files second with subtle action
        if (caches.size >= 1e8) {
            const cacheVerbs = d.diskBusy === "clearCaches"
                ? [{ text: "Clearing…", later: true, act: "" }]
                : d.diskConfirm === "clearCaches"
                ? [{ text: "Delete caches", primary: true, act: "confirmClearCaches" }, { text: "Cancel", act: "cancelDiskConfirm" }]
                : [{ text: "Clear", primary: false, later: d.diskBusy !== "", act: "askClearCaches" }];
            can.push({
                key: "caches", n: "Temporary app & system caches", sym: "cleaning_services",
                c1: d.diskGb(caches.size), quit: "", open: false, size: caches.size, verbs: cacheVerbs
            });
        }
        if (old.n > 0 && old.size >= 5e7) {
            const oldVerbs = d.diskBusy === "trashOld"
                ? [{ text: "Moving…", later: true, act: "" }]
                : d.diskConfirm === "trashOld"
                ? [{ text: "Move now", primary: true, act: "confirmTrashOld" }, { text: "Cancel", act: "cancelDiskConfirm" }]
                : [{ text: "Move to trash", primary: false, later: d.diskBusy !== "", act: "askTrashOld" }];
            can.push({
                key: "old", n: "Downloads older than a month", sym: "download",
                c1: d.diskGb(old.size), quit: "", open: false, size: old.size, verbs: oldVerbs
            });
        }

        const dio = d.snap?.diskIo ?? { readBps: 0, writeBps: 0, swapReadBps: 0, swapWriteBps: 0, readIops: 0, writeIops: 0, devices: [] };
        const allProcs = d.snap?.processes ?? [];
        const topIoProcs = allProcs
            .filter(p => ((p.ioReadBps ?? 0) + (p.ioWriteBps ?? 0)) > 0)
            .sort((a, b) => ((b.ioReadBps + b.ioWriteBps) - (a.ioReadBps + a.ioWriteBps)))
            .slice(0, 6)
            .map(p => {
                const gl = p.groupLabel || "";
                const rl = p.roleLabel || "";
                const glLow = gl.toLowerCase(), rlLow = rl.toLowerCase();
                const dupRole = !rl || rl === "Main process" || rlLow.startsWith(glLow) || (glLow.includes("shell") && rlLow.includes("shell"));
                const dn = (gl && !dupRole) ? `${gl} · ${rl}` : (gl || p.friendlyName || p.comm);
                return Object.assign({}, p, { displayName: dn });
            });
        // Reconcile physical drive throughput against visible top process rows (rounded consistently so kB sums match!)
        const visProcs = topIoProcs.slice(0, 2);
        const visRead = visProcs.reduce((acc, p) => acc + (p.ioReadBps ?? 0), 0);
        const visWrite = visProcs.reduce((acc, p) => acc + (p.ioWriteBps ?? 0), 0);
        const rawRemR = Math.max(0, (dio.readBps ?? 0) - visRead);
        const rawRemW = Math.max(0, (dio.writeBps ?? 0) - visWrite);
        const remRead = (dio.readBps ?? 0) < 1048576
            ? Math.max(0, Math.round((dio.readBps ?? 0) / 1024) - visProcs.reduce((acc, p) => acc + ((p.ioReadBps ?? 0) >= 512 ? Math.round((p.ioReadBps ?? 0) / 1024) : 0), 0)) * 1024
            : rawRemR;
        const remWrite = (dio.writeBps ?? 0) < 1048576
            ? Math.max(0, Math.round((dio.writeBps ?? 0) / 1024) - visProcs.reduce((acc, p) => acc + ((p.ioWriteBps ?? 0) >= 512 ? Math.round((p.ioWriteBps ?? 0) / 1024) : 0), 0)) * 1024
            : rawRemW;
        const ioResidual = (remRead + remWrite) >= 262144
            ? { label: "System & cache", readBps: remRead, writeBps: remWrite }
            : null;

        const labelMount = mnt => d.mountLabel ? d.mountLabel(mnt) : (mnt === "/" ? "System drive" : mnt);
        const allMounts = (k.mounts ?? []).map(m => Object.assign({}, m, {
            friendlyName: labelMount(m.mount),
            usedPct: m.total > 0 ? Math.round((m.used / m.total) * 100) : 0,
            isSystemPart: m.mount === "/boot" || m.mount === "/boot/efi" || m.mount === "/efi" || (m.mount !== "/" && m.mount !== "/home" && (m.total ?? 0) < 8 * 1073741824)
        }));
        const primaryMounts = allMounts.filter(m => !m.isSystemPart);
        const systemMounts = allMounts.filter(m => m.isSystemPart);

        return {
            headline: `${d.diskGb(free)} free of ${d.diskGb(total)}`,
            rest,
            lowSpace: total > 0 && (free / total) < 0.15,
            freeBytes: free,
            usedBytes: used,
            reservedBytes: reserved,
            mounts: allMounts,
            primaryMounts: primaryMounts.length > 0 ? primaryMounts : allMounts,
            systemMounts,
            diskIo: dio,
            topIoProcs,
            ioResidual,
            gauge: {
                value: used / total,
                word: `${Math.round((used / total) * 100)}% full`,
                warn: free / total < 0.15,
                freeWord: `${d.diskGb(free)} free`
            },
            folders,
            can
        };
    }

    function feed(lines) {
        for (const l of lines)
            d.receive(l);
        if (d.raw)
            d.apply();
    }
}
