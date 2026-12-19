pragma Singleton
import qs
import qs.modules.common
import qs.modules.common.functions
import QtQuick
import Quickshell
import Quickshell.Io

/*
 * Tacit's updates as the person sees them (2026-10-16, "like a Mac"): tacit-fetch-updates keeps the package list fresh
 * and downloads what is waiting (session/updates). Once all of it is here the notch says so once, with Tonight and
 * Restart, and the next start installs it (tacit-update). After that start the notch says how it went. Settings reads
 * the same state from updates.json.
 */
Singleton {
    id: root

    property bool available: true
    // A read or a check in progress (the two Processes below set it; a binding to them here read as undefined on reload)
    property bool checking: false
    property int count: 0
    property bool downloaded: false
    // Tacit's own new version when it is among them ("" when only other parts change)
    property string tacitVersion: ""
    property bool lastCheckFailed: false
    property bool asked: false          // this download was asked for in Settings: its failure is shown
    property bool fetchFailed: false
    // what stopped the last check, and the download before a restart, from what pacman said (failureCause): Settings
    // and the notch name it, where they used to say "check the connection" for every failure
    property string checkCause: ""
    property string restartCause: ""
    function failureCause(log: string): string {
        const t = log + "";
        if (/^tacit: live USB/m.test(t)) return "live";
        if (/^tacit: battery/m.test(t)) return "battery";
        if (/^tacit: disk full|not enough free disk space|No space left on device/im.test(t)) return "disk_full";
        if (/^tacit: busy|unable to lock database|could not lock database/m.test(t)) return "busy";
        if (/conflict|could not satisfy dependencies|breaks dependency|unable to satisfy dependency/i.test(t)) return "conflict";
        if (/failed retrieving file|failed to synchronize|could not resolve|download library error|timed out|couldn't connect|network is unreachable/i.test(t))
            return "offline";
        return "";
    }
    // Canonical systemd unit names & command builder shared by Settings, Panel pop-up, Notch, and Session.reboot()
    readonly property string nowUnit: "tacit-update@now.service"
    readonly property string cancelUnit: "tacit-update@cancel.service"
    readonly property string tonightUnit: "tacit-update@tonight.service"
    readonly property string cancelTonightUnit: "tacit-update@cancel-tonight.service"
    function rebootScript(withUpdates) {
        const update = withUpdates ? `systemctl start ${root.nowUnit}; ` : "";
        const undo = withUpdates ? ` || { c=$?; systemctl start ${root.cancelUnit}; exit $c; }` : "";
        return update + "reboot || loginctl reboot" + undo;
    }
    // Track A2: waiting age (>7 days keeps reminder visible), Tonight-by-default preference, separated System/Apps list,
    // pre-update restore point metadata, and last update summary. Migrates cleanly from 1.2.x state without these fields.
    property double firstSeenAt: 0
    property bool overdue: false
    readonly property bool reminderSticky: root.ready && root.overdue
    property int daysWaiting: 0
    property bool autoTonight: true
    property bool tonightAuto: false
    property string tonightCancelledKey: ""
    property string autoTonightTriedKey: ""
    property string lastWaitingKey: ""
    property string savedWaitingKey: ""
    property var systemUpdates: []
    property var systemGroups: []
    property var appUpdates: []
    readonly property int systemUpdateCount: root.systemUpdates.length
    readonly property int appUpdateCount: root.appUpdates.length
    readonly property int externalAppUpdateCount: root.appUpdates.filter(a => a.external).length
    property var restorePoint: null
    property var lastUpdateResult: null
    property bool savedReady: false
    function summarizeRestorePoint(rp) {
        if (!rp || typeof rp !== "object")
            return null;
        return {
            "at": rp.at ?? 0,
            "version": rp.version ?? "",
            "fsType": rp.fsType ?? "",
            "snapshotType": rp.snapshotType ?? "",
            "snapshot": rp.snapshot ?? "",
            "snapshotOk": rp.snapshotOk === true,
            "packageCount": rp.packageCount ?? (Array.isArray(rp.packages) ? rp.packages.length : 0)
        };
    }
    readonly property string lastChangeSummary: {
        const r = root.lastUpdateResult;
        if (!r || !r.ok || r.untouched)
            return "";
        const n = r.changedCount ?? (Array.isArray(r.changed) ? r.changed.length : 0);
        if (r.version && n > 0)
            return `Updated to Tacit ${`${r.version}`.split("-")[0]} · ${n} ${n === 1 ? "item" : "items"} changed`;
        if (r.version)
            return `Updated to Tacit ${`${r.version}`.split("-")[0]}`;
        if (n > 0)
            return `${n} ${n === 1 ? "item" : "items"} updated`;
        return "";
    }
    function isOverdue(firstSeen, now) {
        return firstSeen > 0 && (now - firstSeen) > 7 * 86400000;
    }
    function prettyPackageName(pkg) {
        const known = {
            "tacit": "Tacit", "tacit-session": "Tacit desktop", "tacit-shell": "Tacit shell",
            "tacit-settings": "Settings", "tacit-agent-host": "Agent host",
            "tacit-thyris": "Thyris", "tacit-pinax": "Pinax", "tacit-store": "Apps",
            "tacit-praxis": "Praxis", "tacit-mail": "Mail", "tacit-code": "Code", "tacit-activity": "Activity",
            "linux": "Linux kernel", "linux-lts": "Linux kernel (LTS)", "linux-zen": "Linux kernel (Zen)",
            "mesa": "Graphics drivers", "vulkan-radeon": "AMD graphics", "vulkan-intel": "Intel graphics",
            "nvidia": "NVIDIA graphics", "nvidia-open": "NVIDIA graphics",
            "pipewire": "Sound system", "wireplumber": "Sound routing",
            "networkmanager": "Networking", "bluez": "Bluetooth", "hyprland": "Window manager",
            "firefox": "Firefox", "chromium": "Chromium", "discord": "Discord", "spotify": "Spotify",
            "code": "VS Code", "obsidian": "Obsidian", "vlc": "VLC", "gimp": "GIMP",
            "libreoffice-fresh": "LibreOffice", "libreoffice-still": "LibreOffice", "steam": "Steam",
        };
        const low = `${pkg}`.toLowerCase();
        if (known[low])
            return known[low];
        const clean = `${pkg}`.replace(/^(flatpak|flathub|aur):/, "").replace(/-(bin|git|appimage)$/i, "");
        return clean.split(/[-_]+/).filter(Boolean).map(w => w.charAt(0).toUpperCase() + w.slice(1)).join(" ");
    }
    function classifyWaiting(waitingLines, appLines, repoLines, foreignLines) {
        const appsWithDesktop = new Set((appLines ?? []).map(s => s.trim()).filter(Boolean));
        const foreign = new Set((foreignLines ?? []).map(s => s.trim()).filter(Boolean));
        const repos = {};
        for (const l of (repoLines ?? [])) {
            const parts = l.trim().split(/\s+/);
            if (parts.length >= 2)
                repos[parts[0]] = parts[1];
        }
        const officialRepos = new Set(["tacit", "core", "extra", "multilib"]);
        const tacitApps = new Set(["tacit-thyris", "tacit-pinax", "tacit-store", "tacit-praxis", "tacit-mail", "tacit-code", "tacit-activity"]);
        const systemOnlyRe = /^(tacit$|tacit-session$|tacit-shell$|tacit-settings$|tacit-agent-host$|linux($|-)|systemd($|-)|hyprland($|-)|mesa($|-)|nvidia($|-)|vulkan-|pipewire($|-)|wireplumber|networkmanager|bluez($|-)|polkit($|-)|glibc|qt6-|quickshell($|-)|xdg-desktop-portal|pacman($|-)|btrfs-progs|mkinitcpio|grub|efibootmgr|lib[a-z0-9]|python-|perl-|fontconfig|noto-fonts|ttf-)/i;
        const system = [], apps = [];
        for (const line of (waitingLines ?? [])) {
            const m = `${line}`.trim().match(/^(\S+)\s+(\S+)\s+->\s+(\S+)$/);
            if (!m)
                continue;
            const name = m[1], from = m[2].split("-")[0], to = m[3].split("-")[0];
            const repo = repos[name] ?? "";
            const isForeign = foreign.has(name) || /^(flatpak|flathub|aur):/i.test(name);
            const isExternalRepo = repo.length > 0 && !officialRepos.has(repo);
            const isExternal = isForeign || isExternalRepo;
            const isApp = tacitApps.has(name) || (!systemOnlyRe.test(name) && (appsWithDesktop.has(name) || isExternal));
            const entry = { "name": name, "label": root.prettyPackageName(name), "from": from, "to": to };
            if (isApp) {
                entry.external = isExternal;
                entry.source = isExternal ? (repo && !officialRepos.has(repo) ? repo : "Outside Tacit") : "Tacit";
                apps.push(entry);
            } else {
                system.push(entry);
            }
        }
        return { "system": system, "apps": apps };
    }
    function loadSavedState(raw) {
        let parsed = null;
        try {
            parsed = JSON.parse(raw || "{}");
        } catch (e) {
            return;
        }
        if (!parsed || typeof parsed !== "object")
            return;
        root.savedReady = parsed.ready === true;
        if (typeof parsed.waitingKey === "string")
            root.savedWaitingKey = parsed.waitingKey;
        if (typeof parsed.firstSeenAt === "number" && parsed.firstSeenAt > 0)
            root.firstSeenAt = parsed.firstSeenAt;
        if (Array.isArray(parsed.systemUpdates))
            root.systemUpdates = parsed.systemUpdates;
        if (Array.isArray(parsed.appUpdates))
            root.appUpdates = parsed.appUpdates;
        if (parsed.restorePoint && typeof parsed.restorePoint === "object")
            root.restorePoint = root.summarizeRestorePoint(parsed.restorePoint);
        const nowMs = Date.now();
        const cnt = root.count > 0 ? root.count : (typeof parsed.count === "number" ? parsed.count : 0);
        root.overdue = root.isOverdue(root.firstSeenAt, nowMs);
        root.daysWaiting = root.firstSeenAt > 0 && cnt > 0 ? Math.max(0, Math.floor((nowMs - root.firstSeenAt) / 86400000)) : 0;
    }
    // User update preferences live in their own watched file so Settings (says=false) never overwrites
    // the shell's updates.json state and the shell immediately picks up toggles/cancellations.
    function loadPrefs(raw) {
        let parsed = null;
        try {
            parsed = JSON.parse(raw || "{}");
        } catch (e) {
            return;
        }
        if (!parsed || typeof parsed !== "object")
            return;
        if (typeof parsed.autoTonight === "boolean")
            root.autoTonight = parsed.autoTonight;
        else
            root.autoTonight = true;
        if (typeof parsed.tonightCancelledKey === "string")
            root.tonightCancelledKey = parsed.tonightCancelledKey;
    }
    function writePrefs() {
        prefsFile.setText(JSON.stringify({
            "autoTonight": root.autoTonight,
            "tonightCancelledKey": root.tonightCancelledKey ?? ""
        }));
    }
    function setAutoTonight(enabled) {
        const next = !!enabled;
        root.autoTonight = next;
        if (next) {
            root.tonightCancelledKey = "";
            root.autoTonightTriedKey = "";
        }
        root.writePrefs();
        if (next && (root.ready || root.savedReady) && !root.tonightSet)
            root.tonight();
        else if (!next && root.tonightSet)
            root.cancelTonight();
    }
    property bool ending: false         // the download is over and its list is being read: the progress stays till then
    readonly property bool ready: root.count > 0 && root.downloaded
    // A check, from the press (2026-10-20, Discord: "Check for updates" said "Looking now" for minutes with nothing to
    // show, and afterwards nobody could tell whether anything had come): "looking" while the list is fetched, then
    // "downloading" with how far it is, then "" again and the answer.
    property string phase: ""
    property real progress: 0
    property int totalMB: 0
    property int doneMB: 0
    property double lastChecked: 0
    // the Tacit this computer runs (/usr/share/tacit/release, the tacit package's), and what changed in it and in the one
    // waiting (notes.json in the tacit package: in the downloaded package before the restart, installed after)
    property string currentVersion: ""
    property var notes: []          // [{ version, date, changes: [..] }], newest first, installed
    property var nextNotes: []      // the same for the releases waiting, newer than this one
    // the Tacit this computer ran before this one (updates-version), and what changed since: every release it got with
    // the last update, not only the newest (from 1.2.9 to 1.2.14, the five)
    property string versionBefore: ""
    readonly property var installedNotes: root.notes.filter(r => r.version === root.currentVersion
        || (root.versionBefore.length > 0 && root.newer(r.version, root.versionBefore) && !root.newer(r.version, root.currentVersion)))
    // turned on in Settings: look now, not at the next half hour
    readonly property bool enabled: Config.options.updates.enableCheck
    onEnabledChanged: if (root.enabled) root.refresh()

    readonly property bool updateAdvised: available && count > Config.options.updates.adviseUpdateThreshold
    readonly property bool updateStronglyAdvised: available && count > Config.options.updates.stronglyAdviseUpdateThreshold

    function load() {}
    function refresh() {
        if (!waitingProc.running && !fetchProc.running)
            waitingProc.running = true;
        restartDueProc.running = true;
        thyrisStaleProc.running = true;
    }
    // Apps brought the whole system up to date under the running desktop (Get X and the updates): a restart finishes it.
    // Its backend marks that with this start's boot id (stored.py's restart-needed), so it holds until the computer
    // restarts; the notch keeps a quiet mark at rest for it. Read with every look, and so after every pacman transaction.
    property bool restartDue: false
    Process {
        id: restartDueProc
        command: ["bash", "-c", '[ "$(cat "$1" 2>/dev/null)" = "$(cat /proc/sys/kernel/random/boot_id)" ]', "_",
            `${FileUtils.trimFileProtocol(Directories.home)}/.local/state/tacit/restart-needed`]   // home is a file:// url
        onExited: (code, status) => root.restartDue = code === 0
    }
    // A Thyris still running from before tacit-thyris was updated under it (Apps' "update everything", pacman in a
    // terminal): its new pages start the new engine's helper, and reopening it finishes the update. Its program was
    // replaced, so /proc names it "(deleted)". The notch says so once and keeps the quiet mark at rest that the restart
    // above has, until that Thyris is gone (the owner, 2026-11-13). Read with every look and, while it holds, every
    // 15 s, so the mark goes soon after Thyris is reopened.
    property bool thyrisStale: false
    Process {
        id: thyrisStaleProc
        command: ["bash", "-c", 'for p in $(pgrep -x "${1##*/}"); do [ "$(readlink "/proc/$p/exe")" = "$1 (deleted)" ] && exit 0; done; exit 1', "_",
            "/usr/lib/tacit/thyris/browser"]
        onExited: (code, status) => {
            const was = root.thyrisStale;
            root.thyrisStale = code === 0;
            if (root.thyrisStale && !was)
                root.say("note", { "icon": "restart_alt", "text": "Thyris was updated · reopen it to finish" }, () => {});
        }
    }
    Timer {
        interval: 15000
        repeat: true
        running: root.thyrisStale
        onTriggered: thyrisStaleProc.running = true
    }
    // Check now is the download too: the package list is otherwise only as fresh as the last timer run, so a check
    // could not find a release published an hour ago.
    function checkNow() {
        if (!root.available || root.phase !== "")
            return;
        root.phase = "looking";
        root.lastCheckFailed = false;
        root.fetchFailed = false;
        root.checkCause = "";
        root.asked = true;
        root.progress = 0;
        fetchProc.running = true;
    }
    // Restart: the download for the install is made first, then the computer restarts; when a step fails nothing
    // restarts, and the notch and Settings' row say so. "" for neither, "prepare", "reboot", or "battery": tacit-update
    // refuses on a battery under 20 % that is not charging, and restartBattery is what it read.
    property string restartFailed: ""
    property double restartFailedAt: 0  // when: a look after it that finds the update here leaves it behind (Settings)
    property int restartBattery: 0
    readonly property bool restarting: restartProc.running
    // What a restart would cut off (the session screen's warnings): said once, and the next Restart goes through, as
    // the session screen's "press again" does. It goes back to asking after fifteen seconds, when the notch's card that
    // says it and offers Restart anyway is gone (IslandController.holdFor): at ten its last five seconds asked again.
    property string restartWarning: ""
    property bool guarding: false       // the warnings are being read
    // Tonight was chosen: the night's timer is waiting (read with the list, and set at once when chosen)
    property bool tonightSet: false
    // Tonight or Cancel tonight that systemctl refused (no rights, no timer): "set" or "cancel", for Settings' row, which
    // the notch's note does not reach from Settings' own process
    property string tonightFailed: ""
    // Why the last night did not install while Tonight stays set: Settings said "Tonight, on the charger" every morning
    // after nights that skipped without a word. "" when no night has come since it was chosen, or it went ahead.
    property string nightSkipped: ""
    readonly property var nightWords: ({ "asleep": "it was asleep", "battery": "it wasn't plugged in", "caffeine": "Caffeine was on",
        "unlocked": "the screen wasn't locked", "agent": "an agent was working", "download": "the download failed",
        "disk_full": "the disk was almost full" })
    // the last three o'clock after Tonight was chosen: what the night wrote of it (tacit-update night), or, with nothing
    // written, a computer started after it was off then. key: said once for it
    function lastNight(night, chosen, booted, now) {
        const three = new Date(now);
        three.setHours(3, 0, 0, 0);
        if (three.getTime() > now)
            three.setDate(three.getDate() - 1);
        const at = three.getTime();
        if (!(chosen > 0) || chosen > at)
            return { "why": "", "key": "" };
        if (night && night.at * 1000 >= at)
            return { "why": root.nightWords[night.skipped] ?? "", "key": `${night.at}` };
        return booted > at ? { "why": "it was switched off", "key": `off ${at / 1000}` } : { "why": "", "key": "" };
    }
    // the next start installs them; no password (50-tacit-updates.rules)
    function restartNow() {
        if (root.restarting || root.guarding)
            return;
        root.restartFailed = "";
        root.tonightFailed = "";
        if (root.restartWarning.length > 0) {
            root.go();
            return;
        }
        root.guarding = true;
        // uncommitted work is the shell's to know (its IslandController looks every five minutes): outside the shell
        // it is asked of the shell first, then the session's own warnings
        if (root.says)
            SessionWarnings.refresh();
        else
            unsavedProc.running = true;
    }
    // Settings' Restart read the IslandController of its own process, which that read made and which had looked at no
    // folder yet, so the "Uncommitted work" step never came and the computer restarted at once. No answer from the shell
    // (none running, or none in 3 s) is no warning, as before. The notch's lines below are the shell's alone too: an
    // IslandController made in Settings has no notch, and starts a second copy of the notch's watchers (Jobs, Recents).
    property bool shellUnsaved: false
    Process {
        id: unsavedProc
        command: ["timeout", "3", "qs", "-p", Directories.shellFile, "ipc", "call", "updates", "unsaved"]
        stdout: StdioCollector { id: unsavedOut }
        onExited: (code, status) => {
            root.shellUnsaved = code === 0 && unsavedOut.text.trim() === "true";
            SessionWarnings.refresh();
        }
    }
    function go() {
        root.restartWarning = "";
        disarmTimer.stop();
        // from the first press the notch says so: the download can take minutes, and the install at the start minutes more
        if (root.says)
            IslandController.request("update", { "icon": "system_update", "text": "Getting ready to restart · this takes a few minutes", "restarting": true }, 60);
        restartProc.running = true;
    }
    Connections {
        target: SessionWarnings
        function onChecked() {
            if (!root.guarding)
                return;
            root.guarding = false;
            const warning = (root.says ? IslandController.workUnsaved : root.shellUnsaved) ? "Uncommitted work"
                : SessionWarnings.agentWorking ? `${SessionWarnings.agentTitles.length > 1 ? "Agents are" : "An agent is"} still working: ${SessionWarnings.agentTitles.join(", ")}`
                : SessionWarnings.packageManagerRunning ? "The package manager is running"
                : SessionWarnings.downloadRunning ? "A download may be in progress" : "";
            if (warning.length === 0) {
                root.go();
                return;
            }
            root.restartWarning = warning;
            disarmTimer.restart();
            if (root.says)
                IslandController.request("update", { "icon": "warning", "text": warning, "warning": true }, 60);
        }
    }
    // plugged in, the refusal no longer holds: the row goes back to offering Restart
    Connections {
        target: Battery
        function onIsPluggedInChanged() {
            if (Battery.isPluggedIn && root.restartFailed === "battery")
                root.restartFailed = "";
        }
    }
    Timer {
        id: disarmTimer
        interval: 15000
        onTriggered: root.restartWarning = ""
    }
    Process {
        id: restartProc
        // a download that failed leaves pacman's words in tacit-update's download.log
        command: ["bash", "-c", "systemctl start tacit-update@now.service || { tail -n 40 /var/lib/tacit/download.log 2>/dev/null; exit 1; }; systemctl reboot || { systemctl start tacit-update@cancel.service; exit 3; }"]
        stdout: StdioCollector { id: restartOut }
        onExited: (code, status) => {
            if (code !== 0) {
                root.restartFailedAt = Date.now();
                root.restartCause = code === 3 ? "" : root.failureCause(restartOut.text);
                if (root.restartCause === "battery") {
                    root.restartBattery = parseInt(restartOut.text.match(/^tacit: battery (\d+)/m)?.[1]) || 0;
                    root.restartFailed = "battery";
                    if (root.says)
                        IslandController.request("note", { "icon": "battery_alert", "text": `Plug in to restart · the battery is at ${root.restartBattery}%` }, 65);
                    return;
                }
                if (root.restartCause === "disk_full") {
                    root.restartFailed = "disk_full";
                    if (root.says)
                        IslandController.request("note", { "icon": "hard_drive", "text": "Not enough free disk space · nothing changed", "wide": true }, 65);
                    return;
                }
                root.restartFailed = code === 3 ? "reboot" : "prepare";
                const why = ({ "busy": "the package manager is busy", "conflict": "a conflicting update", "live": "on the live USB",
                               "offline": "check the connection", "disk_full": "not enough free disk space" })[root.restartCause];
                if (root.says)
                    IslandController.request("note", { "icon": "error", "text": code === 3 ? "Couldn't restart" : why ? `Couldn't download the update · ${why}` : "Couldn't download the update", "wide": code !== 3 }, 65);
            }
        }
    }
    // what changed: Settings' dedicated Software updates page
    function openNotes() {
        Quickshell.execDetached(["bash", "-c", '"${TACIT_BIN:-$HOME/.local/bin}"/settings-open updates 2>/dev/null || settings-open updates']);
    }
    // said only once systemctl has taken it: a start that failed (no rights) set nothing for the night
    function tonight(auto) {
        const isAuto = auto === true;
        root.tonightAuto = isAuto;
        if (!isAuto) {
            root.tonightFailed = "";
            if (typeof root.tonightCancelledKey === "string") {
                root.tonightCancelledKey = "";
                if (typeof root.writePrefs === "function")
                    root.writePrefs();
            }
        }
        if (!tonightProc.running)
            tonightProc.running = true;
    }
    Process {
        id: tonightProc
        command: ["systemctl", "start", "tacit-update@tonight.service"]
        onExited: (code, status) => {
            const wasAuto = root.tonightAuto === true;
            root.tonightAuto = false;
            root.tonightSet = code === 0;
            root.tonightFailed = (code === 0 || wasAuto) ? "" : "set";
            // Manual Tonight says the time and conditions; background auto-tonight stays quiet so it never
            // preempts root.announce()'s "Tacit X is ready" or bypasses the boot lock.
            if (!root.says || wasAuto)
                return;
            if (code === 0)
                IslandController.request("updated", { "icon": "schedule", "text": "Tonight at 03:00 if left on · plugged in, locked, Caffeine off", "wide": true }, 65);
            else
                IslandController.request("note", { "icon": "error", "text": "Couldn't set the update · for tonight", "wide": true }, 65);
        }
    }
    // Settings' Cancel beside Tonight: the timer off again (tacit-update cancel-tonight). There was no way back but
    // Restart, or a screen left unlocked at three.
    function cancelTonight() {
        root.tonightFailed = "";
        if (!cancelTonightProc.running)
            cancelTonightProc.running = true;
    }
    Process {
        id: cancelTonightProc
        command: ["systemctl", "start", "tacit-update@cancel-tonight.service"]
        onExited: (code, status) => {
            root.tonightFailed = code === 0 ? "" : "cancel";
            if (code === 0) {
                root.tonightSet = false;
                if (typeof root.lastWaitingKey === "string" && root.lastWaitingKey.length > 0)
                    root.tonightCancelledKey = root.lastWaitingKey;
                else if (typeof root.savedWaitingKey === "string" && root.savedWaitingKey.length > 0)
                    root.tonightCancelledKey = root.savedWaitingKey;
                if (typeof root.writePrefs === "function")
                    root.writePrefs();
            } else if (root.says)
                IslandController.request("copied", { "icon": "error", "text": "Couldn't cancel tonight's update" }, 65);
        }
    }

    // a first look a few seconds after start: until a read, Settings showed the updates.json the last start left, so
    // after an install it offered the update just installed, with Restart and Tonight, for two minutes
    Timer {
        interval: 5000
        running: Config.ready
        onTriggered: root.refresh()
    }
    // a look two minutes after start (the night's result, and what the last download left) and every half hour
    Timer {
        interval: 2 * 60 * 1000
        running: Config.ready
        onTriggered: {
            resultFile.reload();
            root.refresh();
        }
    }
    Timer {
        interval: 30 * 60 * 1000
        repeat: true
        running: Config.ready
        onTriggered: root.refresh()
    }
    // and after anything else installs: Apps' "update everything" or pacman in a terminal put the waiting updates in
    // while this still said they were ready (Restart then ran an empty install and a second restart). Every pacman
    // transaction writes its log, so the list is read again once the log has been quiet a moment. The log is only
    // watched, never read in (preload off); the reads here run as the person, and those write nothing to it.
    FileView {
        path: "/var/log/pacman.log"
        preload: false
        watchChanges: true
        printErrors: false
        onFileChanged: pacmanQuiet.restart()
    }
    Timer {
        id: pacmanQuiet
        interval: 5000
        // a read under way may have begun mid-transaction: this one comes after it
        onTriggered: waitingProc.running || fetchProc.running ? pacmanQuiet.restart() : root.refresh()
    }

    Process {
        id: waitingProc
        // pacman's words untranslated: the " [ignored]" below is "[Ignoriert]" in German, and a held package counted
        environment: ({ "LC_ALL": "C" })
        // what is waiting ("name old -> new"), then where each of its files is: file:// once downloaded
        // (only where Tacit installs its updates itself, tacit-session's tacit-update: not on a computer set up by hand,
        // as the owner's Book4 with its held Qt)
        command: ["bash", "-c", "[ -x /usr/lib/tacit/tacit-update ] || { echo unmanaged; exit 0; }; qu=$(pacman -Qu 2>/dev/null); printf '%s\\n' \"$qu\"; echo ---; pacman -Sup --print-format %l 2>/dev/null; echo ---; stat -c %Y /var/lib/pacman/sync/*.db /var/lib/tacit/updates-checked 2>/dev/null | sort -n | tail -1; echo ---; systemctl is-active tacit-update-night.timer; "
            // and the last night's word, when Tonight was chosen, when this start began
            + "echo ---; cat /var/lib/tacit/night 2>/dev/null; echo ---; stat -c %Y /var/lib/tacit/tonight 2>/dev/null; echo ---; awk '/^btime /{print $2}' /proc/stat; "
            // waiting package classification (desktop apps, repo origin, foreign/external packages) + restore point record
            + "pkgs=$(printf '%s\\n' \"$qu\" | awk '/ -> / && !/ \\[ignored\\]$/ {print $1}'); "
            + "echo ---; [ -n \"$pkgs\" ] && pacman -Ql $pkgs 2>/dev/null | awk '$2 ~ /^\\/usr\\/share\\/applications\\/.*\\.desktop$/ {print $1}' | sort -u; "
            + "echo ---; [ -n \"$pkgs\" ] && pacman -Si $pkgs 2>/dev/null | awk '/^Repository/{r=$3} /^Name/{print $3, r}'; "
            + "echo ---; pacman -Qm 2>/dev/null | awk '{print $1}'; "
            + "echo ---; cat /var/lib/tacit/restore-point.json 2>/dev/null || true"]
        stdout: StdioCollector {
            onStreamFinished: {
                if (text.trim() === "unmanaged") {
                    root.available = false;
                    return;
                }
                const halves = text.split("---\n");
                if (halves.length < 2) {
                    root.lastCheckFailed = true;
                    return;
                }
                // a failed check is said once, by the read that ends it: a later read only knows what is on disk
                root.lastCheckFailed = root.fetchFailed;
                root.fetchFailed = false;
                // when the package list was really fetched (a read of the local list is not a check), and Tonight's timer
                const synced = parseInt((halves[2] ?? "").trim()) * 1000;
                if (synced > 0)
                    root.lastChecked = synced;
                root.tonightSet = (halves[3] ?? "").trim() === "active";
                let night = null;
                try {
                    night = JSON.parse((halves[4] ?? "").trim() || "null");
                } catch (e) {}
                const last = root.lastNight(night, parseInt(halves[5]) * 1000, parseInt(halves[6]) * 1000, Date.now());
                root.nightSkipped = root.tonightSet ? last.why : "";
                if (root.nightSkipped.length > 0 && nightSeenFile.text().trim() !== last.key)
                    root.say("updated", { "icon": "schedule", "text": `Didn't install last night · ${last.why}`, "wide": true }, () => nightSeenFile.setText(last.key));
                // pacman -Qu lists a held package (IgnorePkg) with " [ignored]"; -Sup never downloads it
                const waiting = halves[0].split("\n").filter(l => l.includes(" -> ") && !l.endsWith(" [ignored]"));
                const files = halves[1].split("\n").filter(l => l.length > 0 && !l.startsWith(":"));
                root.count = waiting.length;
                root.downloaded = files.length > 0 && files.every(f => f.startsWith("file://"));
                const tacit = waiting.find(l => l.startsWith("tacit "));
                const ver = tacit ? tacit.split(" ") : [];
                // only a new Tacit release counts (1.4 over 1.3), not a rebuild of the same one
                root.tacitVersion = ver.length === 4 && ver[1].split("-")[0] !== ver[3].split("-")[0] ? ver[3].split("-")[0] : "";
                const nowMs = Date.now();
                if (root.count > 0) {
                    if (!(root.firstSeenAt > 0))
                        root.firstSeenAt = nowMs;
                } else {
                    root.firstSeenAt = 0;
                    root.tonightCancelledKey = "";
                    root.autoTonightTriedKey = "";
                }
                root.overdue = root.firstSeenAt > 0 && (nowMs - root.firstSeenAt) > 7 * 86400000;
                root.daysWaiting = root.firstSeenAt > 0 && root.count > 0
                    ? Math.max(0, Math.floor((nowMs - root.firstSeenAt) / 86400000)) : 0;
                const waitingKey = waiting.join("\n");
                root.lastWaitingKey = waitingKey;
                if (typeof root.loadPrefs === "function" && typeof prefsFile !== "undefined")
                    root.loadPrefs(prefsFile.text());
                if (root.count === 0 && (root.tonightCancelledKey ?? "").length > 0) {
                    root.tonightCancelledKey = "";
                    if (typeof root.writePrefs === "function")
                        root.writePrefs();
                }
                if (typeof root.classifyWaiting === "function") {
                    const grouped = root.classifyWaiting(
                        waiting,
                        (halves[7] ?? "").split("\n"),
                        (halves[8] ?? "").split("\n"),
                        (halves[9] ?? "").split("\n")
                    );
                    root.systemUpdates = grouped.system;
                    root.appUpdates = grouped.apps;
                }
                if (halves.length > 10) {
                    try {
                        const rp = (halves[10] ?? "").trim();
                        const parsedRp = rp.length > 0 ? JSON.parse(rp) : null;
                        root.restorePoint = typeof root.summarizeRestorePoint === "function"
                            ? root.summarizeRestorePoint(parsedRp) : parsedRp;
                    } catch (e) {
                        root.restorePoint = null;
                    }
                }
                // Only write updates.json from the shell (or legacy unit tests where says is unset),
                // so Settings never clobbers the shell's update snapshot.
                if (root.says !== false) {
                    stateFile.setText(JSON.stringify({
                        "count": root.count, "ready": root.ready, "tacitVersion": root.tacitVersion,
                        "checked": root.lastChecked, "firstSeenAt": root.firstSeenAt, "overdue": root.overdue,
                        "waitingKey": waitingKey,
                        "systemUpdates": root.systemUpdates ?? [], "appUpdates": root.appUpdates ?? [],
                        "restorePoint": root.restorePoint ?? null
                    }));
                }
                if (root.ready && root.tacitVersion.length > 0)
                    nextNotesProc.running = true;
                else
                    root.nextNotes = [];
                if (root.ready) {
                    root.announce(waitingKey);
                    if (root.says && root.autoTonight !== false && !root.tonightSet
                        && (root.tonightCancelledKey ?? "") !== waitingKey
                        && (root.autoTonightTriedKey ?? "") !== waitingKey
                        && typeof root.tonight === "function") {
                        root.autoTonightTriedKey = waitingKey;
                        root.tonight(true);
                    }
                }
            }
        }
        onRunningChanged: {
            root.checking = waitingProc.running || fetchProc.running;
            if (!waitingProc.running && root.ending) {
                root.ending = false;
                root.phase = "";
            }
        }
    }

    // What the timer runs, now: refresh the list and download what is waiting, never install (no password: the polkit
    // rule allows wheel to start it). A start that fails says so, instead of reading the old list as "up to date".
    Process {
        id: fetchProc
        command: ["systemctl", "start", "--no-block", "tacit-fetch-updates-now.service"]
        onExited: (code, status) => {
            if (code !== 0) {
                root.phase = "";
                root.lastCheckFailed = true;
                return;
            }
            watchTimer.restart();
        }
        onRunningChanged: root.checking = waitingProc.running || fetchProc.running || root.phase !== ""
    }
    onPhaseChanged: {
        root.checking = waitingProc.running || fetchProc.running || root.phase !== "";
        // a check or download that starts leaves the last restart's failure behind
        if (root.phase !== "")
            root.restartFailed = "";
    }

    // How far a download is: what is waiting and its size, against what of it is here already (file://), while either
    // download runs. Pieces finish one package at a time, so it goes up in steps.
    Timer {
        id: watchTimer
        interval: 1200
        repeat: true
        running: root.phase !== "" && !root.ending
        triggeredOnStart: true
        // the size look (two pacman database reads) only every 4th tick; the ticks between just ask whether a download runs
        property int tick: 0
        onRunningChanged: if (!running) tick = 0
        onTriggered: {
            if (watchProc.running)
                return;
            watchProc.full = tick++ % 4 === 0;
            watchProc.running = true;
        }
    }
    property int quietTicks: 0
    Process {
        id: watchProc
        property bool full: true
        environment: ({ "LC_ALL": "C" })   // the " [ignored]" it leaves out, as waitingProc
        // a oneshot is "activating" while it runs, never "active", and one waiting to start is "inactive" with a job queued
        command: ["bash", "-c", "a=0; systemctl is-active tacit-fetch-updates-now.service tacit-fetch-updates.service | grep -qxE 'activating|active' && a=1; "
            + "[ -n \"$(systemctl list-jobs --no-legend tacit-fetch-updates-now.service tacit-fetch-updates.service)\" ] && a=1; "
            + "echo \"active $a\"; r=$(systemctl show -P Result tacit-fetch-updates-now.service); echo \"result $r\"; "
            + (full ? "echo \"waiting $(pacman -Qu 2>/dev/null | grep -vc ' \\[ignored\\]$')\"; pacman -Sup --print-format '%s %l' 2>/dev/null | grep -v '^:'" : "true")
            // a check that failed: what it said (tacit-fetch-updates' fetch.log), for what stopped it
            + "; [ \"$r\" = success ] || { echo ---log; tail -n 40 /var/lib/tacit/fetch.log 2>/dev/null; }"]
        stdout: StdioCollector {
            onStreamFinished: {
                const [watched, log = ""] = text.split("---log\n");
                const lines = watched.split("\n");
                const active = lines.some(l => l === "active 1");
                const waiting = parseInt((lines.find(l => l.startsWith("waiting ")) ?? "waiting 0").split(" ")[1]) || 0;
                let total = 0, done = 0;
                const sized = lines.some(l => l.startsWith("waiting "));
                for (const l of lines) {
                    const m = l.match(/^(\d+) (\S+)$/);
                    if (!m)
                        continue;
                    total += parseInt(m[1]);
                    if (m[2].startsWith("file://"))
                        done += parseInt(m[1]);
                }
                if (sized) {
                    if (waiting > 0 && total > 0 && done < total) {
                        root.phase = "downloading";
                        root.count = waiting;
                    }
                    root.totalMB = Math.round(total / 1e6);
                    root.doneMB = Math.round(done / 1e6);
                    root.progress = total > 0 ? done / total : 0;
                }
                // over once nothing runs (a few looks, so a start that has not shown up yet is not taken for the end)
                root.quietTicks = active ? 0 : root.quietTicks + 1;
                if (root.quietTicks >= 3) {
                    root.quietTicks = 0;
                    // offline, the asked-for download fails at once: say so rather than show the old list
                    root.fetchFailed = root.asked && !lines.includes("result success");
                    root.checkCause = root.fetchFailed ? root.failureCause(log) : "";
                    root.asked = false;
                    root.lastChecked = Date.now();
                    // the phase ends with the new list read, not before (the old "to download" showed for a second)
                    root.ending = true;
                    root.refresh();
                    if (!waitingProc.running) {
                        root.ending = false;
                        root.phase = "";
                    }
                }
            }
        }
    }
    // a download already running in the background (its timer's) shows its progress too
    function follow() {
        if (root.available && root.phase === "")
            followProc.running = true;
    }
    Process {
        id: followProc
        command: ["bash", "-c", "systemctl is-active tacit-fetch-updates.service tacit-fetch-updates-now.service | grep -q activating"]
        onExited: (code, status) => {
            if (code === 0 && root.phase === "")
                root.phase = "looking";
        }
    }

    // ---- the version and what changed in it
    FileView {
        path: "/usr/share/tacit/release"
        printErrors: false
        onLoaded: {
            const m = text().match(/^VERSION="?([^"\n]+)"?/m);
            root.currentVersion = m ? m[1] : "";
            // a version not seen before: the one seen last is the one before it
            let seen = null;
            try {
                seen = JSON.parse(versionFile.text());
            } catch (e) {}
            if (root.currentVersion.length === 0)
                return;
            if (seen?.version === root.currentVersion) {
                root.versionBefore = seen.before ?? "";
                return;
            }
            root.versionBefore = seen?.version ?? "";
            versionFile.setText(JSON.stringify({ "version": root.currentVersion, "before": root.versionBefore }));
        }
    }
    // factory-allow: sync-fileview-blockloading — small state marker read synchronously on version check
    FileView {
        id: versionFile
        blockLoading: true
        path: `${Directories.userStateDir}/updates-version`
        printErrors: false
    }
    FileView {
        path: "/usr/share/tacit/notes.json"
        printErrors: false
        onLoaded: {
            try {
                root.notes = JSON.parse(text()).releases ?? [];
            } catch (e) {
                root.notes = [];
            }
        }
    }
    function newer(a, b) {      // a newer than b, as release versions (1.0.10 over 1.0.9)
        const x = `${a}`.split(/[.-]/).map(n => parseInt(n) || 0), y = `${b}`.split(/[.-]/).map(n => parseInt(n) || 0);
        for (let i = 0; i < Math.max(x.length, y.length); i++)
            if ((x[i] ?? 0) !== (y[i] ?? 0))
                return (x[i] ?? 0) > (y[i] ?? 0);
        return false;
    }
    // the waiting release's notes, out of its downloaded package (signed with the rest of it)
    Process {
        id: nextNotesProc
        // tacit's own package: -Sp lists the new things it needs first (playerctl before tacit-1.1.0), and the first line
        // had no notes, so the waiting release showed the installed one's
        command: ["bash", "-c", "f=$(pacman -Sp --print-format %l tacit 2>/dev/null | grep -E '^file://.*/tacit-[0-9][^/]*-any\\.pkg\\.tar' | tail -1); [ -n \"$f\" ] && bsdtar -xOf \"${f#file://}\" usr/share/tacit/notes.json 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const all = JSON.parse(text).releases ?? [];
                    root.nextNotes = all.filter(r => root.newer(r.version, root.currentVersion));
                } catch (e) {
                    root.nextNotes = [];
                }
            }
        }
    }

    // said once for each set of waiting updates
    // factory-allow: sync-fileview-blockloading — small state marker read synchronously before announcing
    FileView {
        id: announcedFile
        blockLoading: true
        path: `${Directories.userStateDir}/updates-announced`
        printErrors: false
    }
    function announce(key) {
        if (!Config.options.updates.enableCheck || announcedFile.text().trim() === key.trim())
            return;
        root.say("update", {
            "icon": "system_update",
            "text": root.tacitVersion.length > 0 ? `Tacit ${root.tacitVersion} is ready` : "Updates are ready"
        }, () => announcedFile.setText(key));
    }

    // A line waits until the notch can say it: it drops lines while the screen is locked, and the first look runs about
    // when the boot lock is still up (the VM install test: the result was marked said and never shown). Marked said only
    // once it is handed over.
    property var pending: []
    // Only the shell says them (shell.qml sets says): Settings loads this file too, and a line it handed to a notch it
    // does not have was marked said, so the shell's notch never said "Tacit X is ready".
    property bool says: false
    function say(name, data, mark) {
        if (!root.says)
            return;
        root.pending = root.pending.filter(p => p.name !== name).concat([{ "name": name, "data": data, "mark": mark }]);
        root.flush();
    }
    function flush() {
        if (root.pending.length === 0 || !IslandController.enabled || IslandController.suppressed || !IslandController.warmedUp)
            return;
        if (!bootLockProc.running)
            bootLockProc.running = true;
    }
    // the boot lock is a program of its own, so the shell's own lock state misses it: a line handed over under it was
    // never seen (the VM test, "Updated"). It leaves martida-lock-ready once someone has signed in (bootlock.qml); [b] keeps pgrep off this very
    // command line.
    Process {
        id: bootLockProc
        command: ["bash", "-c", '[ -e "$XDG_RUNTIME_DIR/martida-lock-ready" ] || ! pgrep -f "[b]ootlock[.]qml" >/dev/null']
        onExited: (code, status) => {
            if (code !== 0 || root.pending.length === 0)
                return;
            const lines = root.pending;
            root.pending = [];
            for (const p of lines) {
                p.mark();
                IslandController.request(p.name, p.data, 60);
            }
        }
    }
    Timer {
        interval: 15000
        repeat: true
        running: root.pending.length > 0
        onTriggered: root.flush()
    }

    // factory-allow: sync-fileview-blockloading — small state file loaded once on startup before first update check
    FileView {
        id: stateFile
        blockLoading: true
        path: `${Directories.userStateDir}/updates.json`
        printErrors: false
        onLoaded: root.loadSavedState(stateFile.text())
    }
    // factory-allow: sync-fileview-blockloading — small prefs file loaded once on startup before first update check
    FileView {
        id: prefsFile
        blockLoading: true
        watchChanges: true
        path: `${Directories.userStateDir}/update-prefs.json`
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.loadPrefs(prefsFile.text())
    }

    // how the last install went (tacit-update install), said once
    FileView {
        id: resultFile
        path: "/var/lib/tacit/update-result"
        printErrors: false
        onLoaded: {
            let r = null;
            try {
                r = JSON.parse(resultFile.text());
            } catch (e) {
                return;
            }
            root.lastUpdateResult = r;
            if (!r || `${r.at}` === seenFile.text().trim())
                return;
            if (r.ok && r.untouched) {
                seenFile.setText(`${r.at}`);
                return;     // there was nothing to install
            }
            // a failed one is offered again when it is downloaded again
            if (!r.ok)
                announcedFile.setText("");
            const okText = r.version ? `Updated to Tacit ${r.version.split("-")[0]}`
                : (r.changedCount > 0 ? `Updated · ${r.changedCount} ${r.changedCount === 1 ? "item" : "items"} changed` : "Updated");
            const untouchedText = r.cause === "disk_full"
                ? "Not enough free disk space · nothing changed"
                : "The update didn't install · nothing changed";
            // nothing tries again by itself after one that stopped partway: its card has the Restart that does
            root.say("updated", {
                "icon": r.ok ? "check" : "error",
                "notes": r.ok,
                "retry": !r.ok && !r.untouched,
                "wide": !r.ok && !r.untouched,
                "text": r.ok ? okText : r.untouched ? untouchedText : "Didn't install. Restart to try again."
            }, () => seenFile.setText(`${r.at}`));
        }
    }
    // Track 5: Built-in system & package updater details (works honestly on both managed Tacit installs
    // and custom/dev hosts where /usr/lib/tacit/tacit-update is not installed).
    property bool detailsLoaded: false
    property bool detailsLoading: false
    property bool managed: true
    property double downloadTotalBytes: 0
    property double downloadRemainingBytes: 0
    property double cacheTotalBytes: 0
    property double cacheReclaimableBytes: 0
    property int cacheReclaimableFiles: 0
    property int foreignCount: 0
    property int orphanCount: 0
    property var orphans: []
    property var heldPackages: []
    property int safeUpdateCount: 0
    property double safeDownloadBytes: 0
    property var flatpakUpdates: []
    property int flatpakRuntimeCount: 0
    property var recentHistory: []
    property string channel: "unconfigured"
    property bool rollbackBootEntry: false
    property bool diskLow: false
    property string conflictWarning: ""
    property bool maintenanceBusy: false
    property string cacheNotice: ""
    property string orphanNotice: ""
    property string channelNotice: ""
    property string liveInstallNotice: ""
    property bool liveInstalling: false
    property string liveInstallPhase: ""
    property real liveInstallProgress: 0
    property string liveInstallError: ""
    property var liveInstallLog: []
    property string updatingFlatpakId: ""
    readonly property string updaterHelper: FileUtils.trimFileProtocol(Quickshell.shellPath("session/updates/tacit-updater-info"))

    function updaterCmd(args) {
        return ["sh", "-c", 'h="$1"; shift; for b in /usr/lib/tacit/tacit-updater-info "$h"; do [ -x "$b" ] && exec python3 -I "$b" "$@"; done; exit 127', "sh", root.updaterHelper].concat(args);
    }

    function formatSizeMB(bytes) {
        const b = Number(bytes) || 0;
        if (b <= 0) return "0 MB";
        if (b >= 1073741824) return `${(b / 1073741824).toFixed(1)} GB`;
        if (b >= 1048576) return `${Math.max(1, Math.round(b / 1048576))} MB`;
        return `${Math.max(1, Math.round(b / 1024))} KB`;
    }

    function applyDetails(d) {
        if (!d || typeof d !== "object")
            return;
        root.detailsLoaded = true;
        root.managed = d.managed !== false;
        // On unmanaged installs (no /usr/lib/tacit/tacit-update), clear the optimistic managed flag immediately
        // so opening Settings before waitingProc finishes still populates real counts instead of stalling at 0.
        if (!root.managed) {
            root.available = false;
            root.lastCheckFailed = false;
            root.lastChecked = Date.now();
        }
        root.downloadTotalBytes = Number(d.totalDownloadBytes) || 0;
        root.downloadRemainingBytes = Number(d.remainingDownloadBytes) || 0;
        root.cacheTotalBytes = Number(d.cacheTotalBytes) || 0;
        root.cacheReclaimableBytes = Number(d.cacheReclaimableBytes) || 0;
        root.cacheReclaimableFiles = Number(d.cacheReclaimableFiles) || 0;
        root.foreignCount = Number(d.foreignCount) || 0;
        root.orphanCount = Number(d.orphanCount) || 0;
        if (Array.isArray(d.orphans))
            root.orphans = d.orphans;
        if (Array.isArray(d.heldPackages))
            root.heldPackages = d.heldPackages;
        else
            root.heldPackages = [];
        root.safeUpdateCount = Number(d.safeUpdateCount) || 0;
        root.safeDownloadBytes = Number(d.safeTotalDownloadBytes) || 0;
        if (Array.isArray(d.flatpakUpdates))
            root.flatpakUpdates = d.flatpakUpdates;
        else
            root.flatpakUpdates = [];
        root.flatpakRuntimeCount = Number(d.flatpakRuntimeCount) || 0;
        if (Array.isArray(d.recentHistory))
            root.recentHistory = d.recentHistory;
        if (typeof d.channel === "string" && d.channel.length > 0)
            root.channel = d.channel;
        root.rollbackBootEntry = d.rollbackBootEntry === true;
        root.diskLow = d.diskLow === true;
        root.conflictWarning = typeof d.conflictWarning === "string" ? d.conflictWarning : "";
        if (Array.isArray(d.systemUpdates))
            root.systemUpdates = d.systemUpdates;
        if (Array.isArray(d.systemGroups))
            root.systemGroups = d.systemGroups;
        if (Array.isArray(d.appUpdates))
            root.appUpdates = d.appUpdates;
        if (d.restorePoint && typeof d.restorePoint === "object")
            root.restorePoint = root.summarizeRestorePoint(d.restorePoint);
        if ((!root.available || !root.managed) && typeof d.waitingCount === "number")
            root.count = d.waitingCount;
    }

    function refreshDetails(sync = false) {
        if (detailsProc.running)
            return;
        root.detailsLoading = true;
        detailsProc.command = sync
            ? root.updaterCmd(["status", "--sync"])
            : root.updaterCmd(["status"]);
        detailsProc.running = true;
    }

    function cleanPackageCache() {
        if (root.maintenanceBusy || root.liveInstalling || maintProc.running || liveInstallProc.running)
            return;
        root.maintenanceBusy = true;
        root.cacheNotice = "Clearing old update files…";
        maintProc.kind = "clean-cache";
        maintProc.command = root.updaterCmd(["clean-cache"]);
        maintProc.running = true;
    }

    function removeOrphanPackages() {
        if (root.maintenanceBusy || root.liveInstalling || maintProc.running || liveInstallProc.running)
            return;
        root.maintenanceBusy = true;
        root.orphanNotice = "Cleaning up unused items…";
        maintProc.kind = "remove-orphans";
        maintProc.command = root.updaterCmd(["remove-orphans"]);
        maintProc.running = true;
    }

    function setUpdateChannel(target) {
        if ((target !== "stable" && target !== "beta")
            || root.maintenanceBusy || root.liveInstalling || maintProc.running || liveInstallProc.running)
            return;
        root.maintenanceBusy = true;
        root.channelNotice = `Switching to ${target === "beta" ? "Beta" : "Stable"} updates…`;
        maintProc.kind = "set-channel";
        maintProc.command = root.updaterCmd(["set-channel", target]);
        maintProc.running = true;
    }

    function installLiveNow(ignorePkgs, withFlatpak) {
        if (root.liveInstalling || root.maintenanceBusy || liveInstallProc.running || maintProc.running)
            return;
        const ignores = Array.isArray(ignorePkgs) ? ignorePkgs.filter(p => typeof p === "string" && p.length > 0) : [];
        const includeFp = withFlatpak !== false && (root.flatpakUpdates.length > 0 || root.flatpakRuntimeCount > 0);
        root.liveInstalling = true;
        root.updatingFlatpakId = "";
        root.liveInstallError = "";
        root.liveInstallNotice = "";
        root.liveInstallLog = [];
        root.liveInstallPhase = ignores.length > 0 ? `Starting compatible update (${ignores.length} held)` : "Starting update";
        root.liveInstallProgress = 0.04;
        const args = ["install-live"];
        if (ignores.length > 0)
            args.push("--ignore", ignores.join(","));
        if (includeFp)
            args.push("--with-flatpak");
        liveInstallProc.command = root.updaterCmd(args);
        liveInstallProc.running = true;
    }

    function updateFlatpak(appId) {
        if (root.liveInstalling || root.maintenanceBusy || liveInstallProc.running || maintProc.running)
            return;
        const target = typeof appId === "string" ? appId.trim() : "";
        root.liveInstalling = true;
        root.updatingFlatpakId = target || "__all__";
        root.liveInstallError = "";
        root.liveInstallNotice = "";
        root.liveInstallLog = [];
        root.liveInstallPhase = target ? `Updating ${target.split(".").pop()}` : "Updating Flatpak apps";
        root.liveInstallProgress = 0.08;
        const args = target ? ["install-flatpak", target] : ["install-flatpak"];
        liveInstallProc.command = root.updaterCmd(args);
        liveInstallProc.running = true;
    }

    function openTerminalUpdater(ignorePkgs) {
        const ignores = Array.isArray(ignorePkgs) ? ignorePkgs.filter(p => typeof p === "string" && p.length > 0) : [];
        const args = ["interactive"];
        if (ignores.length > 0)
            args.push("--ignore", ignores.join(","));
        Quickshell.execDetached([
            "sh", "-c",
            'h="$1"; shift; helper="$h"; [ -x /usr/lib/tacit/tacit-updater-info ] && helper=/usr/lib/tacit/tacit-updater-info; exec foot -T "Tacit Software Update" -e python3 -I "$helper" "$@"',
            "sh", root.updaterHelper
        ].concat(args));
    }

    function rebootAfterUpdate() {
        Quickshell.execDetached(["sh", "-c", "systemctl reboot || loginctl reboot"]);
    }

    function maintenanceFailureText(cause) {
        if (cause === "cancelled")
            return "Cancelled · nothing changed";
        if (cause === "busy")
            return "Another update is already running · try again in a moment";
        if (cause === "missing_helper")
            return "Release channel switching isn't set up on this install";
        return "Couldn't finish · nothing changed";
    }

    function liveFailureText(cause) {
        if (cause === "cancelled")
            return "Cancelled · nothing changed";
        if (cause === "busy")
            return "Another update is already running · try again in a moment";
        if (cause === "conflict")
            return "Some updates are waiting on a compatible system release; nothing was changed";
        if (cause === "disk_full")
            return "Not enough free disk space · nothing changed";
        if (cause === "offline")
            return "Check that this computer is online, then try again";
        return "Update didn't finish · nothing changed";
    }

    Process {
        id: detailsProc
        command: ["python3", "-I", root.updaterHelper, "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.applyDetails(JSON.parse(text.trim() || "{}"));
                } catch (e) {}
            }
        }
        onExited: root.detailsLoading = false
    }

    Process {
        id: maintProc
        property string kind: ""
        stdout: StdioCollector {
            onStreamFinished: {
                let res = null;
                try { res = JSON.parse(text.trim() || "{}"); } catch (e) {}
                if (res && res.ok) {
                    if (maintProc.kind === "clean-cache")
                        root.cacheNotice = res.freedBytes > 0
                            ? `Freed ${root.formatSizeMB(res.freedBytes)} of old update files`
                            : "Old update files are already cleared";
                    else if (maintProc.kind === "remove-orphans")
                        root.orphanNotice = res.removed > 0
                            ? `Removed ${res.removed} unused ${res.removed === 1 ? "item" : "items"}`
                            : "Nothing left to clean up";
                    else if (maintProc.kind === "set-channel") {
                        root.channel = res.channel ?? root.channel;
                        root.channelNotice = `Switched to ${root.channel === "beta" ? "Beta" : "Stable"} updates`;
                    }
                } else {
                    const errText = root.maintenanceFailureText(res?.cause ?? "");
                    if (maintProc.kind === "clean-cache")
                        root.cacheNotice = errText;
                    else if (maintProc.kind === "remove-orphans")
                        root.orphanNotice = errText;
                    else if (maintProc.kind === "set-channel")
                        root.channelNotice = errText;
                }
            }
        }
        onExited: {
            root.maintenanceBusy = false;
            root.refresh();
            root.refreshDetails();
        }
    }

    Process {
        id: liveInstallProc
        property bool markedRestartDue: false
        stdout: SplitParser {
            onRead: line => {
                let msg = null;
                try { msg = JSON.parse(line); } catch (e) { return; }
                if (typeof msg.log === "string" && msg.log.length > 0) {
                    const next = root.liveInstallLog.concat([msg.log]);
                    root.liveInstallLog = next.length > 120 ? next.slice(next.length - 120) : next;
                }
                if (typeof msg.phase === "string")
                    root.liveInstallPhase = msg.phase;
                if (typeof msg.progress === "number")
                    root.liveInstallProgress = Math.max(0, Math.min(1, msg.progress));
                if (msg.result === "ok")
                    liveInstallProc.markedRestartDue = msg.restartDue === true;
                if (msg.result === "failed")
                    root.liveInstallError = root.liveFailureText(msg.cause ?? "");
            }
        }
        onExited: code => {
            root.liveInstalling = false;
            root.updatingFlatpakId = "";
            if (code === 0 && root.liveInstallError.length === 0) {
                root.liveInstallPhase = "";
                root.liveInstallProgress = 0;
                root.liveInstallNotice = liveInstallProc.markedRestartDue
                    ? "Updates installed · restart when ready"
                    : "Updates installed";
            } else if (code !== 0 && root.liveInstallError.length === 0) {
                root.liveInstallError = "Update didn't finish · nothing changed";
            }
            liveInstallProc.markedRestartDue = false;
            root.refresh();
            root.refreshDetails();
        }
    }

    // factory-allow: sync-fileview-blockloading — small state marker read synchronously to dedupe update notices
    FileView {
        id: seenFile
        blockLoading: true
        path: `${Directories.userStateDir}/updates-seen`
        printErrors: false
    }
    // factory-allow: sync-fileview-blockloading — small state marker read synchronously to dedupe nightly skip notices
    FileView {
        id: nightSeenFile
        blockLoading: true
        path: `${Directories.userStateDir}/updates-night-seen`
        printErrors: false
    }
}
