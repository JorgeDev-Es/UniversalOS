//@ pragma UseQApplication
//@ pragma AppId store
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

// Apps: editorial Stratum storefront for Tacit OS.
// Scrollable Magazine Discover (framed Hero Stage with Ambient Editorial Plate fallback, 10-Job strip above the fold,
// Featured Picks, Everyday Web Apps, Essential Open-Source), 2-up Job Showcase with peer chips, truthful query-synced
// Search with source filters, 980px Installed manager with facet chips, and seamless Detail sheet with 5-cell Access strip.

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.primitives
import qs.modules.tacit
import qs.modules.stratum as S

ApplicationWindow {
    id: root

    visible: true
    title: "Apps"
    width: Math.max(minimumWidth, Math.min(1380, Screen.width - 48))
    height: Math.max(minimumHeight, Math.min(880, Screen.height - 64))
    minimumWidth: 860
    minimumHeight: 620
    color: "transparent"
    // Warm hide-on-close: stops idle searchProc on hide and auto-quits after 10 min idle (never while work runs).
    onClosing: close => {
        close.accepted = false;
        root.visible = false;
    }
    onVisibleChanged: {
        if (!visible) {
            if (searchProc.running) searchProc.running = false;
        } else if (root.home && !root.work) {
            root.refresh();
        }
    }
    Timer {
        id: idleQuit
        interval: 600000
        running: !root.visible && !root.work
        onTriggered: Qt.quit()
    }
    Binding { target: Quickshell; property: "watchFiles"; value: false }

    readonly property real gutter: width >= 1320 ? 36 : width >= 1020 ? 28 : 20
    readonly property real cw: Math.min(1260, width - 2 * gutter)
    readonly property real cx: Math.floor((width - cw) / 2)
    readonly property string backend: Quickshell.shellPath("scripts/store/stored.py")
    readonly property string renderDir: Quickshell.env("STORE_RENDER") ?? ""
    readonly property var editorialCovers: [
        "Copper.jpg", "Cells.jpg", "Dune.jpg", "Moss.jpg",
        "Ember.jpg", "Terracotta.jpg", "Frost.jpg", "Gills.jpg",
        "Leaf.jpg", "Rust.jpg", "Marble.jpg"
    ]
    function coverForIndex(idx) {
        const name = root.editorialCovers[Math.abs(idx) % root.editorialCovers.length];
        return Qt.resolvedUrl(Quickshell.shellPath(`assets/wallpapers/horizons/${name}`));
    }
    function coverForKey(key) {
        const s = String(key ?? "");
        let h = 0;
        for (let i = 0; i < s.length; i++) h = ((h * 31) + s.charCodeAt(i)) & 0x7fffffff;
        const name = root.editorialCovers[h % root.editorialCovers.length];
        return Qt.resolvedUrl(Quickshell.shellPath(`assets/wallpapers/horizons/${name}`));
    }
    function artUrlFor(srcPath, fallbackKey) {
        if (srcPath && String(srcPath).length > 0)
            return String(srcPath).startsWith("file://") ? srcPath : ("file://" + srcPath);
        return root.coverForKey(fallbackKey);
    }

    // ---- navigation & data state: discover | categories | job | search | app | yours
    property string page: "discover"
    property var history: []
    property var home: null
    property bool homeFailed: false
    property var job: null
    property var found: null
    property var appInfo: null
    property int heroIndex: 0
    property string searchFilter: "all"       // "all" | "bundle" | "webapp" | "installed"
    property string installedFilter: "all"    // "all" | "added" | "included" | "webapp"
    property var jobHero: ({})
    property var jobTone: ({})
    property var heroWork: ({})
    property var heroAspect: ({})
    property var heroWant: []
    property string query: ""
    property var work: null
    property var outcome: ({})
    property string justGot: ""
    property var settled: ({})
    property string opening: ""
    property string openingId: ""
    property bool restartNeeded: root.home?.restartNeeded === true
    property bool restartArmed: false
    property string notOpened: ""
    property var askUpdate: null
    property var askFlathub: null
    property string confirmRemove: ""
    property string installedQuery: ""
    property bool installedFilterFocused: false
    property string lightboxSrc: ""

    readonly property var issue: home?.issue ?? []
    readonly property var curSpread: issue.length > 0 ? issue[Math.max(0, Math.min(issue.length - 1, heroIndex))] : null
    readonly property var allAppsList: {
        const map = root.home?.apps ?? ({});
        return Object.keys(map).map(k => map[k]).filter(x => !!x);
    }
    readonly property int installedCount: (root.home?.installed ?? []).length
    readonly property var webApps: allAppsList.filter(a => a.source === "thyris_webapp")
    readonly property var featuredPicks: {
        const out = [];
        const seen = ({});
        for (const p of (root.home?.picks ?? [])) {
            const a = root.appOf(p.pkg ?? p);
            if (a && !seen[a.pkg]) { seen[a.pkg] = true; out.push(a); }
        }
        for (const sp of root.issue) {
            const a = root.spreadApp(sp);
            if (a && !seen[a.pkg]) { seen[a.pkg] = true; out.push(a); }
        }
        return out.slice(0, 8);
    }
    readonly property var issueShelfApps: {
        const cur = root.spreadApp(root.curSpread);
        const curPkg = cur?.pkg ?? "";
        return root.featuredPicks.filter(a => a.pkg !== curPkg).slice(0, 4);
    }
    readonly property var essentialApps: {
        const featuredPkgs = ({});
        for (const a of root.featuredPicks) featuredPkgs[a.pkg] = true;
        // Prefer curated task apps first so More apps never fills with duplicate Flathub fallbacks or ARM-unavailable stubs.
        const curated = [];
        const seen = ({});
        for (const j of (root.home?.jobs ?? [])) {
            for (const p of (j.pkgs ?? [])) {
                const a = root.appOf(p);
                if (a && a.available && a.source !== "thyris_webapp" && !featuredPkgs[a.pkg] && !seen[a.pkg]) {
                    seen[a.pkg] = true;
                    curated.push(a);
                }
            }
        }
        if (curated.length >= 6) return curated.slice(0, 6);
        for (const a of root.allAppsList) {
            if (curated.length >= 6) break;
            if (!a.available || a.source === "thyris_webapp" || a.source === "system" || featuredPkgs[a.pkg] || seen[a.pkg]) continue;
            if (a.source === "flathub" && a.pkg.endsWith("-flathub") && root.appOf(a.pkg.slice(0, -8))?.available) continue;
            if ((a.line ?? "").length === 0) continue;
            seen[a.pkg] = true;
            curated.push(a);
        }
        return curated;
    }
    readonly property bool quickIntentOpen: root.page !== "yours" && searchBox.activeFocusInput && searchBox.text.trim().length === 0

    onHomeChanged: {
        if (!root.home) return;
        // Pre-seed hero artwork already computed by `stored.py home` so Featured cards never flash placeholders.
        const seeded = Object.assign({}, root.jobHero);
        let seededAny = false;
        for (const p of (root.home.picks ?? [])) {
            if (p?.pkg && p?.picture && !seeded[p.pkg]) { seeded[p.pkg] = p.picture; seededAny = true; }
        }
        for (const sp of (root.home.issue ?? [])) {
            if (sp?.pkg && sp?.picture && !seeded[sp.pkg]) { seeded[sp.pkg] = sp.picture; seededAny = true; }
        }
        if (seededAny) root.jobHero = seeded;

        const pkgs = [];
        for (const sp of (root.home.issue ?? []).slice(0, 4)) {
            const a = root.spreadApp(sp);
            if (a?.pkg && !sp.picture && !seeded[a.pkg]) pkgs.push(a.pkg);
        }
        for (const a of root.featuredPicks.slice(0, 6)) {
            if (a?.pkg && !seeded[a.pkg]) pkgs.push(a.pkg);
        }
        if (pkgs.length > 0) root.wantHeroes(pkgs);
    }

    function wantHeroes(pkgs) {
        const need = (pkgs ?? []).filter(p => p && jobHero[p] === undefined && !heroWant.includes(p) && !heroProc.batch.includes(p));
        if (need.length === 0) return;
        heroWant = heroWant.concat(need);
        nextHero();
    }
    function nextHero() {
        if (heroProc.running || heroWant.length === 0) return;
        const batch = heroWant.slice(0, 6);
        heroWant = heroWant.slice(batch.length);
        heroProc.batch = batch;
        heroProc.command = ["python3", "-I", root.backend, "heroes"].concat(batch);
        heroProc.running = true;
    }

    onPageChanged: {
        confirmRemove = "";
        lightboxSrc = "";
        if (page === "job" && job?.pkgs) wantHeroes(job.pkgs);
        if (page === "search" && found?.job?.pkgs) wantHeroes(found.job.pkgs);
        reveal();
    }
    onJobChanged: { if (job?.pkgs) wantHeroes(job.pkgs); }

    function pushHistory() {
        history = history.concat([{ page: page, job: job, appInfo: appInfo, found: found, query: query }]);
    }
    function go(p) {
        pushHistory();
        if (p === page) reveal(); else page = p;
    }
    function back() {
        if (history.length === 0) {
            if (page === "search") {
                query = "";
                if (searchBox.text !== "") searchBox.text = "";
            }
            page = "discover";
            return;
        }
        const h = history[history.length - 1];
        history = history.slice(0, -1);
        job = h.job; appInfo = h.appInfo; found = h.found; page = h.page;
        if (page === "search") {
            const restored = h.query ?? h.found?.query ?? "";
            query = restored;
            if (searchBox.text !== restored) searchBox.text = restored;
        } else {
            query = "";
            if (searchBox.text !== "") searchBox.text = "";
        }
    }
    function openApp(pkg) {
        pushHistory();
        const known = appOf(pkg) ?? (found?.apps ?? []).find(x => x.pkg === pkg) ?? null;
        const seededHero = root.jobHero[pkg] ?? "";
        appInfo = known ? Object.assign({ hero: seededHero, shots: [], description: [], whatsNew: [], loading: true }, known) : null;
        if (page === "app") reveal(); else page = "app";
        loadApp(pkg);
    }
    function loadApp(pkg) { appProc.pkg = pkg; if (appProc.running) appProc.again = true; else appProc.running = true; }
    function openJob(j) {
        pushHistory();
        job = j;
        if (page === "job") reveal(); else page = "job";
        wantHeroes(j.pkgs);
    }
    function launch(a) {
        if (opening === a?.pkg) return;
        opening = a?.pkg ?? "";
        openingTimer.interval = a?.source === "thyris_webapp" ? 1800 : 15000;
        openingTimer.restart();
        const id = (a?.desktop || "").replace(/\.desktop$/, "");
        openingId = id;
        const entry = id ? DesktopEntries.byId(id) : null;
        if (entry) entry.execute();
        else if (id) { if (!openProc.running) { openProc.pkg = a.pkg; openProc.command = ["gtk-launch", id]; openProc.running = true; } }
        else notOpen(a?.pkg ?? "");
    }
    function notOpen(pkg) { notOpened = pkg; notOpenedTimer.restart(); if (opening === pkg) opening = ""; }
    function get(pkg) {
        if (work) return;
        if (appInfo?.pkg === pkg && appInfo?.plan?.why === "update" && appInfo.plan.updates !== undefined) {
            askUpdate = Object.assign({ pkg: pkg, name: appInfo.name }, appInfo.plan); return;
        }
        if (appInfo?.pkg === pkg && appInfo?.plan?.why === "flathub_optin") {
            askFlathub = Object.assign({ pkg: pkg, name: appInfo.name }, appInfo.plan); return;
        }
        work = { pkg: pkg, kind: "install", progress: 0, phase: "Starting", from: whereAmI() };
        const o = Object.assign({}, outcome); delete o[pkg]; outcome = o;
        workProc.command = ["python3", "-I", backend, "install", pkg]; workProc.running = true;
    }
    function getFromFlathub(pkg) {
        if (work) return;
        work = { pkg: pkg, kind: "install", progress: 0, phase: "Connecting to Flathub", from: whereAmI() };
        const o = Object.assign({}, outcome); delete o[pkg]; outcome = o;
        workProc.command = ["python3", "-I", backend, "install", pkg, "--allow-flathub"]; workProc.running = true;
    }
    function getEverything(pkg) {
        if (work) return;
        work = { pkg: pkg, kind: "install", progress: 0, phase: "Starting", everything: true, from: whereAmI() };
        const o = Object.assign({}, outcome); delete o[pkg]; outcome = o;
        workProc.command = ["python3", "-I", backend, "install", pkg, "--everything"]; workProc.running = true;
    }
    function askRemove(pkg) { confirmRemove = confirmRemove === pkg ? "" : pkg; }
    function removeApp(pkg) {
        if (work) return;
        confirmRemove = "";
        work = { pkg: pkg, kind: "remove", progress: 0.5, phase: "Removing" };
        const o = Object.assign({}, outcome); delete o[pkg]; outcome = o;
        workProc.command = ["python3", "-I", backend, "remove", pkg]; workProc.running = true;
    }
    function whereAmI() { return page + ":" + (page === "app" ? appInfo?.pkg : page === "job" ? job?.name : page === "search" ? found?.query : ""); }
    function failedInstall(w) {
        if (outcome[w.pkg] === "stopped") return;
        if (!visible) { notice(w.pkg, outcome[w.pkg]); return; }
        if (whereAmI() !== w.from) notice(w.pkg, outcome[w.pkg]);
        else if (!(page === "app" && appInfo?.pkg === w.pkg)) openApp(w.pkg);
    }
    function endHidden(w) {
        if (root.askFlathub || root.askUpdate) {
            root.visible = true;
            root.raise();
            root.requestActivate();
            return;
        }
        const r = outcome[w.pkg] ?? "failed", name = appOf(w.pkg)?.name ?? w.pkg;
        if (r === "ok") Quickshell.execDetached(["notify-send", "-a", "Apps", w.kind === "remove" ? `${name} is removed` : `${name} is in your apps now`,
                                                 ...(w.everything ? ["Restart to finish the updates."] : [])]);
        else if (w.kind === "remove") notice(w.pkg, r);
        if (homeProc.running) homeProc.quitAfter = true; else Qt.quit();
    }
    function sayRestart(pkg) {
        Quickshell.execDetached(["notify-send", "-a", "Apps", `${appOf(pkg)?.name ?? pkg} is in your apps now`, "Restart to finish the updates."]);
    }
    function notice(pkg, result) {
        const name = appOf(pkg)?.name ?? pkg;
        const w = outcomeWords[result] ?? ["Couldn't finish", ""];
        Quickshell.execDetached(["notify-send", "-a", "Apps", w[0], `${name}. ${w[1]}`]);
    }
    function restart() {
        if (!restartArmed) { restartArmed = true; disarmTimer.restart(); }
        else Session.reboot();
    }
    function act(a) { const st = stateOf(a); if (st === "installed") launch(a); else if (st === "get") get(a.pkg); else if (st === "getting") stop(); }
    readonly property bool canStop: work !== null && work.kind === "install" && work.stop !== false && !work.stopping
    function stop() {
        if (!canStop) return;
        work = Object.assign({}, work, { stopping: true, phase: "Stopping" });
        workProc.signal(15);
    }
    function loadHome() { homeFailed = false; homeProc.ask(); }
    function refresh() {
        homeProc.ask();
        if (page === "app" && appInfo) loadApp(appInfo.pkg);
        if (found?.query && searchProc.running) searchProc.write(JSON.stringify({ op: "search", q: found.query }) + "\n");
    }
    function runSearch(q) {
        const raw = String(q ?? "");
        query = raw;
        if (searchBox.text !== raw) searchBox.text = raw;
        const s = raw.trim().toLowerCase();
        if (s.length < 2) {
            if (page === "search") {
                if (s.length === 0) {
                    found = null;
                    back();
                } else {
                    found = { query: s, apps: [], job: null, done: true };
                }
            }
            return;
        }
        if (page !== "search") pushHistory();
        searchFilter = "all";
        const j = (home?.jobs ?? []).find(j => j.name.toLowerCase() === s || (j.words ?? []).some(w => w === s || (s.length > 3 && w.startsWith(s))));
        found = { query: s, apps: [], job: j ?? null, done: false };
        if (j) wantHeroes(j.pkgs);
        if (page !== "search") page = "search";
        if (!searchProc.running) {
            searchProc.pendingQuery = s;
            searchProc.running = true;
        } else {
            searchProc.write(JSON.stringify({ op: "search", q: s }) + "\n");
        }
    }
    function clearSearchAndHome() {
        query = "";
        searchBox.text = "";
        leaveSearch();
        history = [];
        page = "discover";
    }
    function titleCase(raw) {
        const s = String(raw ?? "").trim();
        if (!s) return "";
        if (/[A-Z]/.test(s)) return s;
        const known = ({ vlc: "VLC", gimp: "GIMP", obs: "OBS", kde: "KDE", gtk: "GTK", pdf: "PDF" });
        return s.split(/[-_]+/).filter(x => x).map(w => known[w.toLowerCase()] ?? (w.charAt(0).toUpperCase() + w.slice(1))).join(" ");
    }
    function displayName(a) { return root.titleCase(a?.name || a?.pkg || ""); }
    function appOf(pkg) { return home?.apps?.[pkg] ?? null; }
    function jobOf(pkg) { return (home?.jobs ?? []).find(j => (j.pkgs ?? []).includes(pkg)) ?? null; }
    function stateOf(a) {
        if (!a) return "none";
        if (work && work.pkg === a.pkg) return work.kind === "install" ? "getting" : "removing";
        if (settled[a.pkg] ?? a.installed) return "installed";
        if (!a.available) return "unavailable";
        return "get";
    }
    function unavailableWord(a) {
        const r = a?.unavailableReason ?? "";
        if (r === "offline") return "Offline";
        if (r === "arch") return "Not on ARM";
        return "Unavailable";
    }
    function cleanSourceLabel(a, cardMode) {
        if (!a) return "";
        if (a.source === "thyris_webapp") return cardMode ? "Web app" : "Standalone web app";
        if (a.source === "flathub") return "Flathub";
        if (a.source === "system") return "System app";
        if (a.source === "arch_bundle" || a.source === "maker_recipe") return cardMode ? "" : "Desktop app";
        return cardMode ? "" : (a.sourceLabel || "");
    }
    function formatAccess(list) {
        if (!list || list.length === 0) return "Sandboxed";
        const nice = ({ "the network": "Network", "your home folder": "Home folder", "camera": "Camera", "microphone": "Microphone" });
        return list.map(x => nice[String(x).toLowerCase()] ?? (String(x).charAt(0).toUpperCase() + String(x).slice(1))).join(", ");
    }
    function costWords(a) {
        if (!a) return "";
        if (settled[a.pkg] ?? a.installed) return root.cleanSourceLabel(a, false) || "On this computer";
        return [a.source === "thyris_webapp" || a.source === "flathub" ? root.cleanSourceLabel(a, false) : "",
                a.free === false ? "Free to use" : "Free", a.download ? `${a.download} MB download` : ""].filter(x => x).join(" · ");
    }
    function monogramOf(name) {
        const words = String(name ?? "").trim().split(/[\s\-_]+/).filter(x => /[A-Za-z0-9]/.test(x));
        if (words.length === 0) return "";
        if (words.length === 1) return words[0].slice(0, 2);
        return (words[0][0] + words[1][0]).toUpperCase();
    }
    function spreadApp(sp) {
        if (!sp) return null;
        if (sp.pkg) return root.appOf(sp.pkg);
        const first = (sp.say ?? []).find(x => x[1]);
        return first ? root.appOf(first[1]) : null;
    }
    function spreadHeadline(sp) {
        if (!sp) return "";
        if (sp.line) return sp.line;
        if (sp.say) return sp.say.map(pt => (pt[0] ?? "") + (pt[1] ? root.displayName(root.appOf(pt[1])) : "")).join("");
        return "";
    }
    readonly property var outcomeWords: ({
        "cancelled": ["Not installed", "The password was not given, so nothing changed."],
        "denied": ["Not installed", "The password was not accepted, or this account can't install apps."],
        "stopped": ["Stopped", "You stopped it, so nothing was installed."],
        "busy": ["Another update is running", "Try again when it has finished."],
        "offline": ["No internet connection", "Connect to the internet, then try again."],
        "space": ["Not enough space", "Free up some space, then try again."],
        "checksum": ["Package check failed", "The downloaded file did not match its expected checksum, so nothing was installed."],
        "arch": ["Not available on ARM", "There is no version of this app for this computer's processor yet."],
        "flathub_optin": ["Available from Flathub", "This app isn't packaged as a Tacit bundle yet. Turn on Flathub fallback to install it."],
        "flathub_unavailable": ["Flathub isn't set up", "Flatpak is not installed on this computer, so Flathub fallback isn't available."],
        "update": ["Needs a system update first", "Update everything, and this app installs in the same step."],
        "failed": ["Couldn't install it", "Nothing was changed. Try again in a moment."],
        "needed": ["Other apps use it", "It can't be removed while they need it."],
        "r-cancelled": ["Not removed", "The password was not given, so nothing changed."],
        "r-denied": ["Not removed", "The password was not accepted, or this account can't remove apps."],
        "r-busy": ["Another update is running", "Try again when it has finished."],
        "r-failed": ["Couldn't remove it", "Nothing was changed. Try again in a moment."],
        "r-not-removable": ["Not removed", "Apps removes only what it installed itself."],
        "r-running": ["Still open", "Close the app first, then remove it."],
        "unavailable": ["Unavailable right now", "This app is not available for this computer right now."]
    })

    // ---- backend processes & seed caches
    Process { id: homeProc; running: true; command: ["python3", "-I", root.backend, "home"]
        property bool again: false
        property bool quitAfter: false
        function ask() { root.homeFailed = false; if (running) again = true; else running = true; }
        onExited: (code, status) => {
            if (again) { again = false; running = true; }
            else {
                if ((typeof code === "number" && code !== 0) || !root.home) root.homeFailed = true;
                if (quitAfter) { quitAfter = false; if (!root.visible && !root.work) Qt.quit(); }
            }
        }
        stdout: SplitParser { onRead: line => { try { root.homeFromSeed = false; root.home = JSON.parse(line); root.homeFailed = false; } catch (e) { console.warn("store: home", e); } } } }
    Process { id: appProc; property string pkg: ""; property bool again: false; command: ["python3", "-I", root.backend, "app", pkg]
        stdout: SplitParser { onRead: line => { try {
            const j = JSON.parse(line);
            if (j.pkg && j.hero) {
                const h = Object.assign({}, root.jobHero); h[j.pkg] = j.hero; root.jobHero = h;
            }
            if (root.appInfo && j.pkg === root.appInfo.pkg) root.appInfo = j;
        } catch (e) { console.warn("store: app", e); } } }
        onExited: if (again) { again = false; running = true; } }
    Process { id: heroProc; property var batch: []
        stdout: SplitParser { onRead: line => { try {
            const a = JSON.parse(line);
            const h = Object.assign({}, root.jobHero); h[a.pkg] = a.hero || (a.shots?.[0]?.path ?? ""); root.jobHero = h;
            const t = Object.assign({}, root.jobTone); t[a.pkg] = a.tone ?? ""; root.jobTone = t;
            const w = Object.assign({}, root.heroWork); w[a.pkg] = !!a.heroWork; root.heroWork = w;
            const r = Object.assign({}, root.heroAspect); r[a.pkg] = a.heroAspect ?? 1.6; root.heroAspect = r;
        } catch (e) {} } }
        onExited: { heroProc.batch = []; root.nextHero(); } }
    Process { id: searchProc; running: false; property string pendingQuery: ""; command: ["python3", "-I", root.backend, "serve"]; stdinEnabled: true
        onStarted: {
            if (pendingQuery.length >= 2) {
                const q = pendingQuery;
                pendingQuery = "";
                write(JSON.stringify({ op: "search", q: q }) + "\n");
            }
        }
        stdout: SplitParser { onRead: line => { try {
            const r = JSON.parse(line);
            if (root.found && r.query === root.found.query) root.found = Object.assign({}, root.found, { apps: r.apps, done: true });
        } catch (e) {} } }
        onExited: if (root.found && !root.found.done) root.found = Object.assign({}, root.found, { done: true }) }
    Process { id: workProc
        stdout: SplitParser { onRead: line => {
            let msg = null; try { msg = JSON.parse(line); } catch (e) { return; }
            if (msg.progress !== undefined && root.work) root.work = Object.assign({}, root.work, { progress: msg.progress, phase: root.work.stopping ? "Stopping" : msg.phase }, msg.stop === false ? { stop: false } : {});
            if (msg.result !== undefined && root.work) {
                if (msg.result === "update" && msg.plan) {
                    root.askUpdate = Object.assign({ pkg: root.work.pkg, name: root.appOf(root.work.pkg)?.name ?? root.appInfo?.name ?? "" }, msg.plan);
                    if (!root.visible) root.notice(root.work.pkg, "update");
                } else if (msg.result === "flathub_optin" && msg.plan) {
                    root.askFlathub = Object.assign({ pkg: root.work.pkg, name: root.appOf(root.work.pkg)?.name ?? root.appInfo?.name ?? "" }, msg.plan);
                } else {
                    const o = Object.assign({}, root.outcome);
                    o[root.work.pkg] = root.work.kind === "remove" && !["ok", "needed"].includes(msg.result) ? (["cancelled", "denied", "busy", "not-removable", "running"].includes(msg.result) ? "r-" + msg.result : "r-failed") : msg.result;
                    root.outcome = o;
                    if (msg.result !== "ok" && root.work.kind === "install") root.failedInstall(root.work);
                }
                if (msg.result === "ok" && msg.restart) { root.restartNeeded = true; if (root.visible) root.sayRestart(root.work.pkg); }
                if (msg.result === "ok") { const s = Object.assign({}, root.settled); s[root.work.pkg] = root.work.kind === "install"; root.settled = s; }
                if (msg.result === "ok" && root.work.kind === "install") { root.justGot = root.work.pkg; tickTimer.restart(); }
            }
        } }
        onExited: {
            const w = root.work;
            if (w && root.outcome[w.pkg] === undefined && !(w.kind === "install" && root.justGot === w.pkg) && !root.askUpdate && !root.askFlathub) {
                const o = Object.assign({}, root.outcome); o[w.pkg] = w.kind === "remove" ? "r-failed" : w.stopping ? "stopped" : "failed"; root.outcome = o;
                if (w.kind === "install") root.failedInstall(w);
            }
            root.work = null; root.refresh();
            if (!root.visible && w) root.endHidden(w);
        } }
    Timer { id: openingTimer; interval: 15000; onTriggered: root.opening = "" }
    Connections {
        target: ToplevelManager.toplevels
        function onValuesChanged() {
            if (root.opening && ToplevelManager.toplevels.values.some(t => DesktopEntries.heuristicLookup(t.appId)?.id === root.openingId))
                root.opening = "";
        }
    }
    Timer { id: tickTimer; interval: 2600; onTriggered: root.justGot = "" }
    Timer { id: disarmTimer; interval: 5000; onTriggered: root.restartArmed = false }
    Process { id: openProc; property string pkg: ""; onExited: code => { if (code !== 0) root.notOpen(pkg); } }
    Timer { id: notOpenedTimer; interval: 3200; onTriggered: root.notOpened = "" }

    property bool homeFromSeed: false
    FileView {
        id: homeKept
        path: `${Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache"}/tacit-store/home.json`
        blockLoading: false; printErrors: false
        onLoaded: {
            if (root.home && !root.homeFromSeed) return;
            try { const kept = JSON.parse(text()); if (kept && kept.apps) { root.homeFromSeed = false; root.home = kept; } } catch (e) {}
        }
    }
    FileView {
        id: editorialSeed
        path: Quickshell.shellPath("assets/store/editorial.json")
        blockLoading: false; printErrors: false
        onLoaded: {
            if (root.home) return;
            try {
                const ed = JSON.parse(text());
                if (ed && ed.apps) {
                    const seededApps = {};
                    for (const [k, v] of Object.entries(ed.apps)) {
                        seededApps[k] = { pkg: k, name: root.titleCase(v.name ?? k), line: v.line ?? "", like: v.like ?? "", developer: "", icon: "", glyph: "",
                                          desktop: "", available: true, unavailableReason: "", installed: false, installedAs: "", version: "",
                                          download: 0, size: 0, free: true, removable: false, source: "arch_bundle", sourceLabel: "Tacit bundle", can: [] };
                    }
                    root.homeFromSeed = true;
                    root.home = { arch: "", feature: ed.feature ?? {}, picks: (ed.picks ?? []).map(p => ({ pkg: p, picture: "", tone: "" })),
                                  issue: ed.issue ?? [], jobs: ed.jobs ?? [], apps: seededApps, windows: null, installed: [], restartNeeded: false, waiting: [] };
                }
            } catch (e) {}
        }
    }

    Component.onCompleted: {
        MaterialThemeLoader.reapplyTheme();
        const sq = Quickshell.env("STORE_SEARCH") ?? "";
        const sp = Quickshell.env("STORE_PAGE") ?? "";
        if (sq.length > 0) root.runSearch(sq);
        else if (sp === "yours" || sp === "installed") root.page = "yours";
    }

    function leaveSearch() { keys.forceActiveFocus(); }
    function reveal() {
        pageIn.stop();
        pages.opacity = 0;
        pages.y = 8;
        scroller.contentY = 0;
        pageIn.restart();
    }
    ParallelAnimation {
        id: pageIn
        NumberAnimation { target: pages; property: "opacity"; to: 1; duration: S.DS.dur(220); easing.type: Easing.OutCubic }
        NumberAnimation { target: pages; property: "y"; to: 0; duration: S.DS.dur(240); easing.type: Easing.OutCubic }
    }

    // ---- Reusable Stratum Store components
    component AppIcon: Item {
        id: ic
        property string src: ""
        property string glyph: ""
        property string label: ""
        property bool well: true
        readonly property bool loaded: ic.src.length > 0 && icImg.status === Image.Ready
        readonly property string mono: root.monogramOf(ic.label)

        S.MaterialSurface {
            visible: !ic.loaded
            anchors.fill: parent
            radius: Math.round(Math.min(width, height) * 0.24)
            role: 1
            fillColor: (!ic.loaded && ic.glyph.length === 0 && ic.mono.length > 0)
                ? Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.11)
                : S.DS.washSubtle
            edgeColor: "transparent"
        }
        S.TText {
            visible: !ic.loaded && ic.glyph.length === 0 && ic.mono.length > 0
            anchors.centerIn: parent
            text: ic.mono
            role: "section"
            size: Math.max(12, Math.round(Math.min(ic.width, ic.height) * 0.36))
            wght: 600
            ink: "accent"
        }
        S.TGlyph {
            visible: !ic.loaded && (ic.glyph.length > 0 || ic.mono.length === 0)
            anchors.centerIn: parent
            text: ic.glyph || "apps"
            size: Math.round(Math.min(ic.width, ic.height) * 0.52)
            ink: "sec"
        }
        Image {
            id: icImg
            anchors.fill: parent
            anchors.margins: 2
            source: ic.src ? "file://" + ic.src : ""
            sourceSize: Qt.size(192, 192)
            smooth: true; mipmap: true; asynchronous: true
        }
    }

    // Unified Stratum action button (rControl 7px geometry matching Hero & Detail — zero oversized 999px pill flood!)
    component Capsule: Item {
        id: cap
        property var a
        property bool large: false
        property bool primary: false
        readonly property string st: root.stateOf(a)
        readonly property bool ready: st === "get" && !root.work
        readonly property bool got: root.justGot !== "" && root.justGot === a?.pkg
        readonly property real prog: st === "getting" ? Math.max(0, Math.min(1, root.work?.progress ?? 0)) : 0
        readonly property bool stoppable: st === "getting" && root.canStop
        property real fill: prog
        Behavior on fill { SmoothedAnimation { velocity: 0.35 } }
        readonly property string word: st === "getting" ? (root.work?.stopping ? "Stopping" : stoppable && ca.containsMouse ? "Stop" : a?.source === "thyris_webapp" ? "Adding" : prog < 0.04 ? "Waiting" : `${Math.round(prog * 100)}%`)
            : st === "removing" ? "Removing"
            : st === "installed" ? (!a?.desktop ? "Installed" : root.notOpened === a?.pkg ? "Didn't open" : root.opening === a?.pkg ? "Opening…" : "Open")
            : st === "unavailable" ? root.unavailableWord(a)
            : ready ? (a?.source === "thyris_webapp" ? "Add" : "Get") : "Wait"
        readonly property bool actionable: ready || stoppable || (st === "installed" && !!a?.desktop)

        visible: st !== "none"
        height: large ? 36 : 28
        width: Math.max(large ? 88 : 52, ct.implicitWidth + (got ? 20 : 0) + (large ? 30 : 20), st === "getting" ? (large ? 104 : 76) : 0)
        scale: ca.pressed && actionable ? 0.96 : 1.0
        Behavior on scale { NumberAnimation { duration: S.DS.dur(90) } }

        S.MaterialSurface {
            anchors.fill: parent
            radius: S.DS.rControl
            role: (cap.primary && cap.ready) ? 2 : 1
            fillColor: cap.st === "getting"
                ? Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.16)
                : (cap.primary && cap.ready) ? S.DS.accent
                : (ca.containsMouse && cap.actionable) ? S.DS.washHover : S.DS.washSubtle
            edgeColor: "transparent"
            hovered: ca.containsMouse && cap.actionable
            pressed: ca.pressed && cap.actionable
        }
        Rectangle {
            visible: cap.st === "getting"
            height: parent.height
            width: Math.max(S.DS.rControl * 2, parent.width * cap.fill)
            radius: S.DS.rControl
            color: S.DS.accent
            clip: true
            S.TText {
                x: (cap.width - width) / 2
                anchors.verticalCenter: parent.verticalCenter
                text: cap.word
                role: "row"
                size: cap.large ? 14 : 12.5
                wght: 560
                ink: "onAccent"
            }
        }
        Row {
            anchors.centerIn: parent
            spacing: 5
            S.TGlyph {
                visible: cap.got
                anchors.verticalCenter: parent.verticalCenter
                text: "check"
                size: cap.large ? 16 : 14
                ink: "accent"
            }
            S.TText {
                id: ct
                anchors.verticalCenter: parent.verticalCenter
                text: cap.word
                role: "row"
                size: cap.large ? 14 : 12.5
                wght: (cap.primary && cap.ready) ? 580 : 520
                ink: cap.st === "getting" ? "accent"
                    : (cap.primary && cap.ready) ? "onAccent"
                    : cap.st === "unavailable" || (cap.st === "get" && !cap.ready) ? "meta" : "main"
            }
        }
        MouseArea {
            id: ca
            anchors.fill: parent
            anchors.margins: -3
            hoverEnabled: true
            enabled: cap.actionable
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onPressed: S.DS.markPointer()
            onClicked: root.act(cap.a)
        }
    }

    // Full-name primary CTA for Discover Hero & App Detail (mirrors Capsule state/enabled/hover-Stop behavior)
    component PrimaryActionButton: Item {
        id: pab
        property var a
        readonly property string st: root.stateOf(a)
        readonly property bool ready: st === "get" && !root.work
        readonly property real prog: st === "getting" ? Math.max(0, Math.min(1, root.work?.progress ?? 0)) : 0
        readonly property bool stoppable: st === "getting" && root.canStop
        readonly property bool actionable: ready || stoppable || (st === "installed" && !!a?.desktop)
        readonly property string name: root.displayName(a)
        readonly property string label: st === "getting"
            ? (root.work?.stopping ? "Stopping" : stoppable && pabHov.hovered ? "Stop" : a?.source === "thyris_webapp" ? "Adding…" : prog < 0.04 ? "Waiting" : `Installing ${Math.round(prog * 100)}%`)
            : st === "removing" ? "Removing"
            : st === "installed" ? (!a?.desktop ? "Installed" : root.notOpened === a?.pkg ? "Didn't open" : root.opening === a?.pkg ? "Opening…" : `Open ${name}`)
            : st === "unavailable" ? root.unavailableWord(a)
            : ready ? (a?.source === "thyris_webapp" ? "Add web app" : `Get ${name}`) : "Wait"

        visible: st !== "none"
        implicitWidth: pabBtn.implicitWidth
        implicitHeight: pabBtn.implicitHeight
        width: implicitWidth
        height: implicitHeight

        HoverHandler { id: pabHov }
        S.TButton {
            id: pabBtn
            text: pab.label
            variant: (pab.stoppable && pabHov.hovered) ? "risk"
                : (pab.st === "unavailable" || pab.st === "removing" || (pab.st === "get" && !pab.ready)) ? "subtle"
                : "primary"
            enabled: pab.actionable
            onClicked: root.act(pab.a)
        }
    }

    // Arena Editorial Media Frame: renders real app screenshot OR curated Horizons photographic artwork
    // inside single-pass G2 MediaSquircle with optional multiplicative APCA-safe veil.
    component MediaStage: Item {
        id: ms
        property string src: ""
        property var app: null
        property string fallbackKey: ""
        property int fallbackIndex: -1
        property string kicker: ""
        property real corner: 12
        property real veilStrength: 0.0
        property bool heroScrim: false
        property bool tileScrim: false
        property bool clickable: true
        signal opened()

        readonly property bool hasRealMedia: ms.src && String(ms.src).length > 0
        readonly property bool useIconFallback: !hasRealMedia && ms.app !== null && ms.fallbackIndex < 0
        readonly property url resolvedUrl: hasRealMedia
            ? (String(ms.src).startsWith("file://") ? ms.src : ("file://" + ms.src))
            : (useIconFallback ? "" : (ms.fallbackIndex >= 0 ? root.coverForIndex(ms.fallbackIndex) : root.coverForKey(ms.fallbackKey || ms.app?.pkg || ms.app?.name || "tacit")))

        S.MediaSquircle {
            visible: !ms.useIconFallback
            anchors.fill: parent
            sourceUrl: ms.resolvedUrl
            radius: ms.corner
            rimAlpha: 0.0
            veilStrength: ms.veilStrength
            fallbackColor: S.DS.washTray
        }

        // Honest app icon stage when an app screenshot is offline/uncached (never show unrelated wallpapers!)
        S.MaterialSurface {
            visible: ms.useIconFallback
            anchors.fill: parent
            radius: ms.corner
            role: 1
            fillColor: S.DS.washTray
            edgeColor: "transparent"
            AppIcon {
                anchors.centerIn: parent
                width: 56; height: 56
                src: ms.app?.icon ?? ""
                glyph: ms.app?.glyph ?? ""
                label: ms.app ? root.displayName(ms.app) : ""
            }
        }

        // Left-to-right editorial scrim + subtle bottom vignette for guaranteed contrast over bright hero art
        Rectangle {
            visible: ms.heroScrim
            anchors.fill: parent
            radius: ms.corner
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.00; color: Qt.rgba(14 / 255, 13 / 255, 12 / 255, 0.84) }
                GradientStop { position: 0.44; color: Qt.rgba(14 / 255, 13 / 255, 12 / 255, 0.48) }
                GradientStop { position: 0.72; color: Qt.rgba(14 / 255, 13 / 255, 12 / 255, 0.04) }
                GradientStop { position: 1.00; color: Qt.rgba(14 / 255, 13 / 255, 12 / 255, 0.0) }
            }
        }
        Rectangle {
            visible: ms.heroScrim || ms.tileScrim
            anchors.fill: parent
            radius: ms.corner
            gradient: Gradient {
                orientation: Gradient.Vertical
                GradientStop { position: 0.00; color: Qt.rgba(14 / 255, 13 / 255, 12 / 255, 0.0) }
                GradientStop { position: ms.tileScrim ? 0.28 : 0.68; color: Qt.rgba(14 / 255, 13 / 255, 12 / 255, ms.tileScrim ? 0.30 : 0.0) }
                GradientStop { position: 1.00; color: Qt.rgba(14 / 255, 13 / 255, 12 / 255, ms.tileScrim ? 0.84 : 0.56) }
            }
        }

        MouseArea {
            id: msArea
            anchors.fill: parent
            enabled: ms.clickable
            hoverEnabled: true
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onPressed: S.DS.markPointer()
            onClicked: ms.opened()
        }
    }

    // Borderless Arena Editorial List Row (for Installed, Search, and secondary shelves — ZERO outer grey boxes!)
    component AppCard: Item {
        id: ac
        property var a
        property bool removable: false
        property bool hideSystemLabel: false
        property bool updateWaits: false
        property bool divider: true
        readonly property bool confirming: removable && !!a?.pkg && root.confirmRemove === a.pkg
        readonly property string said: a ? (root.outcome[a.pkg] ?? "") : ""
        readonly property string subLine: {
            const parts = [];
            if (!(ac.hideSystemLabel && (ac.a?.source ?? "") === "system")) {
                const sl = root.cleanSourceLabel(ac.a, true);
                if (sl) parts.push(sl);
            }
            const like = String(ac.a?.like ?? "").trim();
            const lineLower = String(ac.a?.line ?? "").toLowerCase();
            const likeCore = like.replace(/^(?:like|for)\s+/i, "").trim().toLowerCase();
            if (like && (!likeCore || !lineLower.includes(likeCore))) parts.push(like);
            return parts.join(" · ");
        }

        visible: !!a
        implicitHeight: Math.max(ac.confirming ? 104 : 74, acCol.implicitHeight + 20)
        height: implicitHeight

        S.MaterialSurface {
            anchors.fill: parent
            anchors.leftMargin: -12
            anchors.rightMargin: -12
            anchors.topMargin: 2
            anchors.bottomMargin: 2
            radius: S.DS.rControl + 2
            role: 1
            fillColor: S.DS.washSubtle
            opacity: acArea.containsMouse ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
        }

        MouseArea {
            id: acArea
            anchors.fill: parent
            anchors.leftMargin: -12
            anchors.rightMargin: -12
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onPressed: S.DS.markPointer()
            onClicked: if (ac.a?.pkg) root.openApp(ac.a.pkg)
        }

        ColumnLayout {
            id: acCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                spacing: 14

                AppIcon {
                    width: 44; height: 44
                    src: ac.a?.icon ?? ""
                    glyph: ac.a?.glyph ?? ""
                    label: root.displayName(ac.a)
                    well: true
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    S.TText {
                        Layout.fillWidth: true
                        text: root.displayName(ac.a)
                        role: "row"
                        size: 15
                        wght: 540
                        ink: "main"
                        elide: Text.ElideRight
                    }
                    S.TText {
                        Layout.fillWidth: true
                        text: ac.a?.line || ac.subLine
                        role: "meta"
                        size: 13
                        ink: "meta"
                        maximumLineCount: 1
                        elide: Text.ElideRight
                    }
                    S.TText {
                        Layout.fillWidth: true
                        visible: ac.said !== "" && ac.said !== "ok"
                        text: (root.outcomeWords[ac.said] ?? ["", ""]).join(". ")
                        role: "meta"
                        size: 12
                        ink: "risk"
                        elide: Text.ElideRight
                    }
                    S.TText {
                        Layout.fillWidth: true
                        visible: !(ac.said !== "" && ac.said !== "ok") && (ac.updateWaits || (ac.subLine.length > 0 && ac.subLine !== (ac.a?.line ?? "")))
                        text: ac.updateWaits ? "Updates when next opened" : ac.subLine
                        role: "meta"
                        size: 12
                        ink: "faint"
                        elide: Text.ElideRight
                    }
                }

                Row {
                    spacing: 8
                    visible: !ac.confirming
                    S.TButton {
                        visible: ac.removable
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Remove"
                        variant: "risk"
                        compact: true
                        enabled: !root.work
                        onClicked: root.askRemove(ac.a.pkg)
                    }
                    Capsule { a: ac.a; primary: false; anchors.verticalCenter: parent.verticalCenter }
                }
            }

            // Inline confirmed removal bar (never a modal popup)
            RowLayout {
                Layout.fillWidth: true
                visible: ac.confirming
                spacing: 8
                S.TText {
                    Layout.fillWidth: true
                    text: `Remove ${root.displayName(ac.a)}?`
                    role: "meta"
                    size: 13
                    wght: 500
                    ink: "sec"
                }
                S.TButton {
                    text: "Cancel"
                    variant: "word"
                    compact: true
                    onClicked: root.confirmRemove = ""
                }
                S.TButton {
                    text: "Remove"
                    variant: "risk"
                    compact: true
                    enabled: !root.work
                    onClicked: root.removeApp(ac.a.pkg)
                }
            }
        }

        Rectangle {
            visible: ac.divider
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 1
            color: S.DS.hairlineSoft
        }
    }

    // Borderless Arena Visual Editorial Card (for Job Showcase — 16:10 artwork directly on sheet + Title/subtitle + CTA!)
    component ShowcaseCard: Item {
        id: sc
        property var a
        readonly property string pkg: a?.pkg ?? ""
        readonly property string pic: root.jobHero[pkg] ?? ""

        visible: !!a
        implicitHeight: scCol.implicitHeight
        height: implicitHeight

        ColumnLayout {
            id: scCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            spacing: 12

            Item {
                Layout.fillWidth: true
                implicitHeight: 204
                scale: scHover.hovered && scPress.pressed ? 0.985 : 1.0
                Behavior on scale { NumberAnimation { duration: S.DS.dur(S.DS.msPress) } }

                MediaStage {
                    anchors.fill: parent
                    src: sc.pic
                    app: sc.a
                    fallbackKey: sc.pkg || root.displayName(sc.a)
                    corner: 12
                    onOpened: if (sc.pkg) root.openApp(sc.pkg)
                }
                HoverHandler { id: scHover }
                MouseArea {
                    id: scPress
                    anchors.fill: parent
                    z: -1
                    cursorShape: Qt.PointingHandCursor
                    onClicked: if (sc.pkg) root.openApp(sc.pkg)
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    S.TText {
                        Layout.fillWidth: true
                        text: root.displayName(sc.a)
                        role: "row"
                        size: 16
                        wght: 540
                        ink: "main"
                        elide: Text.ElideRight
                    }
                    S.TText {
                        Layout.fillWidth: true
                        text: sc.a?.line || [sc.a?.like, root.costWords(sc.a)].filter(x => x).join(" · ")
                        role: "meta"
                        size: 13
                        ink: "meta"
                        elide: Text.ElideRight
                    }
                }

                Capsule { a: sc.a; primary: false }
            }
        }
    }

    // ---- Stratum Window Root
    S.MaterialWindow {
        id: canvas
        anchors.fill: parent
        railWidth: 0
        inspectorWidth: 0
        radius: 0

        // Keyboard catch-all (type anywhere to search)
        Item {
            id: keys
            anchors.fill: parent
            focus: true
            Keys.onPressed: e => {
                if (searchBox.activeFocusInput || root.installedFilterFocused || root.askUpdate || root.askFlathub || !!root.lightboxSrc) return;
                if (e.text.length === 1 && e.text.charCodeAt(0) >= 32 && e.text.charCodeAt(0) !== 127
                        && !(e.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
                    searchBox.focusField();
                    searchBox.text = e.text;
                    e.accepted = true;
                }
            }
        }
        Shortcut { sequences: ["Ctrl+F", "Ctrl+K"]; onActivated: searchBox.focusField() }
        Shortcut {
            sequence: "Escape"
            enabled: !searchBox.activeFocusInput && !root.installedFilterFocused
            onActivated: {
                if (root.lightboxSrc) root.lightboxSrc = "";
                else if (root.askFlathub) root.askFlathub = null;
                else if (root.askUpdate) root.askUpdate = null;
                else if (root.confirmRemove) root.confirmRemove = "";
                else if (root.page !== "discover") root.back();
            }
        }

        // ---- Unified Stratum Header inside Plane 0 (sits cleanly below Headband 20px / Buttons 32px crown)
        Item {
            id: topRow
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.topMargin: canvas.sheetTop
            height: 46
            z: 10

            Rectangle {
                anchors.left: parent.left; anchors.right: parent.right
                anchors.leftMargin: root.cx; anchors.rightMargin: root.cx
                anchors.bottom: parent.bottom
                height: 1
                color: S.DS.hairlineSoft
                opacity: Math.min(1.0, Math.max(0.0, (scroller.contentY - 4) / 16.0))
            }

            RowLayout {
                x: root.cx
                width: root.cw
                height: parent.height
                spacing: 12

                // Left slot: matched width to right slot so center switcher stays dead-center
                Item {
                    Layout.fillWidth: true
                    Layout.minimumWidth: leftSlotRow.implicitWidth
                    Layout.preferredWidth: root.width >= 1060 ? 240 : leftSlotRow.implicitWidth
                    Layout.fillHeight: true

                    Row {
                        id: leftSlotRow
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 10

                        S.TButton {
                            visible: root.page === "job" || root.page === "search" || root.page === "app"
                            icon: "chevron_left"
                            text: "Back"
                            variant: "word"
                            compact: true
                            onClicked: root.back()
                        }
                        Item {
                            visible: root.page === "discover" || root.page === "categories" || root.page === "yours"
                            width: brandLbl.implicitWidth
                            height: 32
                            S.TText {
                                id: brandLbl
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Apps"
                                role: "section"
                                size: 17
                                wght: 580
                                ink: "main"
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.clearSearchAndHome()
                            }
                        }
                    }
                }

                // Center: Arena [Discover | By task | Installed] floating segmented pill (fixed width, zero layout shift)
                S.TSegmented {
                    Layout.alignment: Qt.AlignVCenter
                    model: ["Discover", "By task", "Installed"]
                    currentIndex: root.page === "search" ? -1
                        : (root.page === "categories" || root.page === "job") ? 1
                        : root.page === "yours" ? 2 : 0
                    onActivated: idx => {
                        if (idx === 0) {
                            root.installedQuery = "";
                            root.clearSearchAndHome();
                        } else if (idx === 1) {
                            root.installedQuery = "";
                            root.query = "";
                            searchBox.text = "";
                            root.leaveSearch();
                            root.history = [];
                            root.page = "categories";
                        } else {
                            root.query = "";
                            searchBox.text = "";
                            root.installedQuery = "";
                            root.leaveSearch();
                            root.history = [];
                            root.page = "yours";
                        }
                    }
                }

                // Right slot: live install pill + single contextual search field
                Item {
                    Layout.fillWidth: true
                    Layout.minimumWidth: rightSlotRow.implicitWidth
                    Layout.preferredWidth: root.width >= 1060 ? 240 : rightSlotRow.implicitWidth
                    Layout.fillHeight: true

                    Row {
                        id: rightSlotRow
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8

                        S.MaterialSurface {
                            visible: root.work !== null
                            width: 112
                            height: 30
                            anchors.verticalCenter: parent.verticalCenter
                            radius: S.DS.rControl
                            role: 1
                            fillColor: S.DS.washSubtle
                            edgeColor: "transparent"
                            Row {
                                anchors.centerIn: parent
                                spacing: 6
                                Rectangle { width: 6; height: 6; radius: 3; anchors.verticalCenter: parent.verticalCenter; color: S.DS.accent }
                                S.TText {
                                    text: root.work ? `${Math.round((root.work.progress ?? 0) * 100)}%` : ""
                                    role: "meta"; size: 13; tabular: true; ink: "main"
                                }
                            }
                        }

                        S.SearchInput {
                            id: searchBox
                            width: root.width < 1000 ? 176 : 220
                            anchors.verticalCenter: parent.verticalCenter
                            placeholder: root.page === "yours" ? "Search installed apps" : "Search apps"
                            onActiveFocusInputChanged: {
                                if (activeFocusInput && root.page !== "yours" && !searchProc.running)
                                    searchProc.running = true;
                            }
                            onTextChanged: {
                                if (root.page === "yours") {
                                    root.installedQuery = text;
                                    return;
                                }
                                const trimmed = text.trim();
                                if (trimmed.length >= 2) {
                                    searchDelay.restart();
                                } else {
                                    searchDelay.stop();
                                    if (root.page === "search") {
                                        if (trimmed.length === 0) {
                                            root.query = "";
                                            root.found = null;
                                            root.back();
                                        } else {
                                            root.query = text;
                                            root.found = { query: trimmed, apps: [], job: null, done: true };
                                        }
                                    }
                                }
                            }
                            onSubmitted: val => {
                                if (root.page === "yours") { root.installedQuery = val; return; }
                                searchDelay.stop();
                                if (val.trim().length >= 2) root.runSearch(val);
                            }
                            onDismissed: root.leaveSearch()
                            onCleared: {
                                if (root.page === "yours") { root.installedQuery = ""; return; }
                                searchDelay.stop();
                                root.leaveSearch();
                                if (root.page === "search") {
                                    root.query = "";
                                    root.found = null;
                                    root.back();
                                } else {
                                    root.query = "";
                                }
                            }
                            Timer {
                                id: searchDelay
                                interval: 110
                                onTriggered: if (root.page !== "yours" && searchBox.text.trim().length >= 2) root.runSearch(searchBox.text)
                            }
                        }
                    }
                }
            }
        }

        // ---- Floating Quick-Browse Intent Popover (when Search focused & empty — never blanks Discover!)
        MouseArea {
            anchors.fill: parent
            z: 14
            visible: root.quickIntentOpen
            onClicked: root.leaveSearch()
        }
        Item {
            z: 15
            visible: root.quickIntentOpen && (root.home?.jobs?.length ?? 0) > 0
            width: Math.min(620, root.cw)
            x: Math.floor((root.width - width) / 2)
            y: topRow.y + topRow.height + 6
            height: quickCol.implicitHeight + 28

            S.MaterialSurface {
                anchors.fill: parent
                radius: S.DS.rGroup
                role: 2
                fillColor: S.DS.bgElevated
                edgeColor: "transparent"
            }
            ColumnLayout {
                id: quickCol
                anchors.fill: parent
                anchors.margins: 14
                spacing: 10
                S.TText {
                    text: "Jump to a task"
                    role: "meta"
                    size: 12
                    wght: 540
                    ink: "meta"
                }
                Flow {
                    Layout.fillWidth: true
                    spacing: 8
                    Repeater {
                        model: root.quickIntentOpen ? (root.home?.jobs ?? []) : []
                        S.TFilterChip {
                            required property var modelData
                            label: modelData.name
                            icon: modelData.glyph ?? "apps"
                            onClicked: { root.leaveSearch(); root.openJob(modelData); }
                        }
                    }
                }
            }
        }

        // ---- Main Scrollable Content (all 5 pages)
        Flickable {
            id: scroller
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: topRow.bottom
            anchors.bottom: parent.bottom
            anchors.bottomMargin: S.DS.sheetInset
            contentWidth: width
            contentHeight: pages.childrenRect.height + 56
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: StyledScrollBar {}
            GlideWheel { view: scroller; gain: 1.5; gainPerSpeed: 2.5; gainMax: 5 }
            readonly property real topFadeFrac: contentHeight > height + 4 && contentY > 2 ? Math.min(0.05, 22 / Math.max(1, height)) : 0.0
            readonly property real bottomFadeFrac: contentHeight > height + 4 && (contentY + height) < (contentHeight - 2) ? Math.min(0.075, 44 / Math.max(1, height)) : 0.0
            layer.enabled: !S.DS.softwareBackend && (topFadeFrac > 0.001 || bottomFadeFrac > 0.001)
            layer.smooth: true
            layer.effect: ShaderEffect {
                property real u_topFade: scroller.topFadeFrac
                property real u_bottomFade: scroller.bottomFadeFrac
                fragmentShader: Qt.resolvedUrl("modules/stratum/shaders/scroll_fade.frag.qsb")
            }

            Item {
                id: pages
                width: root.width

                // Loading / offline state before home arrives
                S.TEmptyState {
                    visible: !root.home && root.page === "discover"
                    width: Math.min(440, root.cw)
                    x: Math.floor((root.width - width) / 2)
                    y: 120
                    icon: root.homeFailed ? "cloud_off" : "apps"
                    title: root.homeFailed ? "Couldn't load the app catalogue" : "Loading apps…"
                    message: root.homeFailed ? "Check your connection and try again." : "Fetching curated picks and installed apps."
                    actionLabel: root.homeFailed ? "Try again" : ""
                    actionVariant: "primary"
                    onActionClicked: root.loadHome()
                }

                // =============================================================
                // PAGE 1: DISCOVER — Arena Full-Bleed Magazine Spread + 4-Up Borderless Visual Shelf
                // =============================================================
                ColumnLayout {
                    id: discoverPage
                    visible: root.page === "discover" && !!root.home
                    x: root.cx
                    y: 10
                    width: root.cw
                    spacing: 28

                    // Restart banner when system updates finished alongside an install
                    S.TStratumBanner {
                        Layout.fillWidth: true
                        inset: 0
                        shown: root.restartNeeded
                        tone: "accent"
                        text: "System updates were installed alongside your app. Restart to finish."
                        primaryLabel: root.restartArmed ? "Press again to restart" : "Restart"
                        onPrimaryClicked: root.restart()
                    }

                    // 1. Full-Bleed Cinematic Editorial Spread (EXACT match to council_r7/10_store_moss.png!)
                    Item {
                        id: heroStage
                        Layout.fillWidth: true
                        implicitHeight: Math.max(412, heroCol.implicitHeight + 124)
                        readonly property var sp: root.curSpread
                        readonly property var app: root.spreadApp(sp)
                        readonly property string st: root.stateOf(app)

                        MediaStage {
                            anchors.fill: parent
                            corner: 14
                            veilStrength: 0.72
                            heroScrim: true
                            clickable: false
                            src: heroStage.sp?.picture || (heroStage.app?.pkg ? (root.jobHero[heroStage.app.pkg] ?? "") : "")
                            app: heroStage.app
                            fallbackKey: heroStage.app?.pkg || ("issue-" + root.heroIndex)
                        }

                        // Left Editorial Typography Column (38px Display)
                        Column {
                            id: heroCol
                            anchors.left: parent.left
                            anchors.leftMargin: 42
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(500, parent.width * 0.56)
                            spacing: 14

                            S.TText {
                                text: {
                                    const jobName = root.jobOf(heroStage.app?.pkg ?? "")?.name ?? "";
                                    const raw = String(heroStage.sp?.kicker ?? "").trim();
                                    const tag = jobName ? jobName : (raw.includes("·") ? raw.split("·")[0].trim() : (raw || "Featured"));
                                    return tag.toUpperCase();
                                }
                                role: "meta"
                                size: 12.5
                                allCaps: true
                                wght: 560
                                ink: "accent"
                            }

                            S.TText {
                                width: parent.width
                                text: root.spreadHeadline(heroStage.sp)
                                role: "display"
                                size: 38
                                wght: 380
                                ink: "main"
                                wrapMode: Text.WordWrap
                                maximumLineCount: 3
                                elide: Text.ElideRight
                                lineHeight: 1.08
                            }

                            S.TText {
                                width: parent.width
                                visible: !!(heroStage.sp?.quote || heroStage.app?.line)
                                text: heroStage.sp?.quote ? heroStage.sp.quote : (heroStage.app?.line ?? "")
                                role: "row"
                                size: 15
                                wght: 420
                                ink: "sec"
                                wrapMode: Text.WordWrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                                lineHeight: 1.28
                            }

                            Item { width: 1; height: 6 }

                            Row {
                                visible: !!heroStage.app
                                spacing: 12

                                PrimaryActionButton { a: heroStage.app }

                                Item {
                                    width: readStoryBtn.implicitWidth
                                    height: readStoryBtn.implicitHeight
                                    S.MaterialSurface {
                                        anchors.fill: parent
                                        radius: S.DS.rControl
                                        role: 1
                                        fillColor: Qt.alpha(S.DS.baseWarm, 0.78)
                                        edgeColor: "transparent"
                                    }
                                    S.TButton {
                                        id: readStoryBtn
                                        text: "Details"
                                        variant: "word"
                                        onClicked: if (heroStage.app?.pkg) root.openApp(heroStage.app.pkg)
                                    }
                                }
                            }
                        }

                        // Bottom-right Floating Story Selector Pills (• 01 Krita  02 ...  03 ...  04 ...)
                        Row {
                            visible: root.issue.length > 1
                            anchors.right: parent.right
                            anchors.rightMargin: 24
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 20
                            spacing: 6

                            Repeater {
                                model: Math.min(4, root.issue.length)
                                Item {
                                    id: dotPill
                                    required property int index
                                    readonly property var pillApp: root.spreadApp(root.issue[index])
                                    readonly property bool act: root.heroIndex === index
                                    width: pillRow.implicitWidth + 20
                                    height: 28
                                    activeFocusOnTab: true
                                    Keys.onReturnPressed: root.heroIndex = dotPill.index
                                    Keys.onSpacePressed: root.heroIndex = dotPill.index

                                    S.MaterialSurface {
                                        anchors.fill: parent
                                        radius: S.DS.rControl
                                        role: dotPill.act ? 3 : 1
                                        fillColor: dotPill.act ? S.DS.bgElevated : Qt.alpha(S.DS.baseCool, 0.78)
                                        edgeColor: "transparent"
                                    }
                                    S.TFocusRing { shown: dotPill.activeFocus; corner: S.DS.rControl }

                                    Row {
                                        id: pillRow
                                        anchors.centerIn: parent
                                        spacing: 6
                                        Rectangle {
                                            visible: dotPill.act
                                            width: 5; height: 5; radius: 2.5
                                            anchors.verticalCenter: parent.verticalCenter
                                            color: S.DS.accent
                                        }
                                        S.TText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: root.width < 1020
                                                ? `0${dotPill.index + 1}`
                                                : `0${dotPill.index + 1}  ${root.displayName(dotPill.pillApp)}`
                                            role: "meta"
                                            size: 13
                                            tabular: true
                                            wght: dotPill.act ? 580 : 440
                                            ink: dotPill.act ? "main" : "sec"
                                        }
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onPressed: S.DS.markPointer()
                                        onClicked: root.heroIndex = dotPill.index
                                    }
                                }
                            }
                        }
                    }

                    // 2. "In this issue" — 4-Column Borderless Visual Editorial Shelf (EXACT council_r7/10!)
                    ColumnLayout {
                        Layout.fillWidth: true
                        visible: root.issueShelfApps.length > 0
                        spacing: 14

                        RowLayout {
                            Layout.fillWidth: true
                            S.TText { text: "Featured apps"; role: "section"; size: 17; wght: 540; ink: "main" }
                            Item { Layout.fillWidth: true }
                            S.TButton {
                                Layout.rightMargin: -14
                                text: "Browse by task  ›"
                                variant: "word"
                                onClicked: { root.history = []; root.page = "categories"; }
                            }
                        }

                        GridLayout {
                            Layout.fillWidth: true
                            columns: root.cw >= 960 ? 4 : 2
                            columnSpacing: 18
                            rowSpacing: 22

                            Repeater {
                                model: root.issueShelfApps
                                Item {
                                    id: edCard
                                    required property var modelData
                                    Layout.fillWidth: true
                                    implicitHeight: 148 + 12 + 54
                                    height: implicitHeight
                                    activeFocusOnTab: true
                                    Keys.onReturnPressed: root.openApp(edCard.modelData.pkg)
                                    Keys.onSpacePressed: root.openApp(edCard.modelData.pkg)

                                    S.TFocusRing { shown: edCard.activeFocus; corner: 12 }

                                    Column {
                                        anchors.fill: parent
                                        spacing: 12

                                        Item {
                                            width: parent.width
                                            height: 148
                                            scale: edMa.pressed ? 0.985 : 1.0
                                            Behavior on scale { NumberAnimation { duration: edMa.pressed ? 0 : S.DS.dur(S.DS.msPress) } }

                                            MediaStage {
                                                anchors.fill: parent
                                                corner: 12
                                                src: root.jobHero[edCard.modelData.pkg] ?? ""
                                                app: edCard.modelData
                                                fallbackKey: edCard.modelData.pkg
                                                clickable: false
                                            }
                                        }

                                        RowLayout {
                                            width: parent.width
                                            spacing: 8

                                            Column {
                                                Layout.fillWidth: true
                                                spacing: 2
                                                S.TText {
                                                    width: parent.width
                                                    text: root.displayName(edCard.modelData)
                                                    role: "row"; size: 15; wght: 540; ink: "main"
                                                    elide: Text.ElideRight
                                                }
                                                S.TText {
                                                    width: parent.width
                                                    text: edCard.modelData.line || edCard.modelData.like || ""
                                                    role: "meta"; size: 13; ink: "meta"
                                                    wrapMode: Text.WordWrap
                                                    maximumLineCount: 2
                                                    elide: Text.ElideRight
                                                }
                                            }

                                            Capsule { Layout.alignment: Qt.AlignTop; Layout.topMargin: 2; a: edCard.modelData; primary: false }
                                        }
                                    }

                                    MouseArea {
                                        id: edMa
                                        anchors.fill: parent
                                        z: -1
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onPressed: S.DS.markPointer()
                                        onClicked: root.openApp(edCard.modelData.pkg)
                                    }
                                }
                            }
                        }
                    }

                    // 3. Everyday Web Apps Shelf (Clean borderless editorial rows directly on sheet)
                    ColumnLayout {
                        Layout.fillWidth: true
                        visible: root.webApps.length > 0
                        spacing: 10

                        RowLayout {
                            Layout.fillWidth: true
                            S.TText { text: "Everyday web apps"; role: "section"; size: 17; wght: 540; ink: "main" }
                            S.TText { text: "Open in their own window"; role: "meta"; size: 13; ink: "meta" }
                            Item { Layout.fillWidth: true }
                        }
                        GridLayout {
                            Layout.fillWidth: true
                            columns: root.cw >= 860 ? 2 : 1
                            columnSpacing: 28
                            rowSpacing: 0
                            Repeater {
                                model: root.webApps
                                AppCard { required property var modelData; Layout.fillWidth: true; a: modelData }
                            }
                        }
                    }

                    // 4. Essential Open-Source Apps
                    ColumnLayout {
                        Layout.fillWidth: true
                        visible: root.essentialApps.length > 0
                        spacing: 10

                        S.TText { text: "More apps"; role: "section"; size: 17; wght: 540; ink: "main" }
                        GridLayout {
                            Layout.fillWidth: true
                            columns: root.cw >= 860 ? 2 : 1
                            columnSpacing: 28
                            rowSpacing: 0
                            Repeater {
                                model: root.essentialApps
                                AppCard { required property var modelData; Layout.fillWidth: true; a: modelData }
                            }
                        }
                    }
                }

                // =============================================================
                // PAGE 1B: BY TASK (CATEGORIES) — Visual 2-Up Editorial Topic Spreads
                // =============================================================
                ColumnLayout {
                    id: categoriesPage
                    visible: root.page === "categories" && !!root.home
                    x: root.cx
                    y: 16
                    width: root.cw
                    spacing: 22

                    S.TText {
                        text: "What do you want to do?"
                        role: "display"
                        size: 34
                        wght: 320
                        ink: "main"
                    }

                    GridLayout {
                        Layout.fillWidth: true
                        columns: root.cw >= 780 ? 2 : 1
                        columnSpacing: 18
                        rowSpacing: 18

                        Repeater {
                            model: categoriesPage.visible ? (root.home?.jobs ?? []) : []
                            Item {
                                id: topicCard
                                required property var modelData
                                required property int index
                                Layout.fillWidth: true
                                implicitHeight: 176
                                activeFocusOnTab: true
                                Keys.onReturnPressed: root.openJob(topicCard.modelData)
                                Keys.onSpacePressed: root.openJob(topicCard.modelData)

                                MediaStage {
                                    anchors.fill: parent
                                    corner: 14
                                    veilStrength: 0.55
                                    tileScrim: true
                                    clickable: false
                                    fallbackIndex: topicCard.index
                                    fallbackKey: topicCard.modelData.name
                                }
                                S.TFocusRing { shown: topicCard.activeFocus; corner: 14 }

                                Column {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    anchors.margins: 24
                                    spacing: 4

                                    S.TText {
                                        text: `${(topicCard.modelData.pkgs ?? []).length} ${(topicCard.modelData.pkgs ?? []).length === 1 ? "APP" : "APPS"}`
                                        role: "meta"; size: 13; allCaps: true; wght: 540; ink: "accent"
                                    }
                                    S.TText {
                                        width: parent.width
                                        text: topicCard.modelData.name ?? ""
                                        role: "display"; size: 28; wght: 340; ink: "main"
                                        elide: Text.ElideRight
                                    }
                                    S.TText {
                                        width: parent.width
                                        text: (topicCard.modelData.pkgs ?? []).map(p => root.displayName(root.appOf(p))).filter(x => x).join(" · ")
                                        role: "meta"; size: 13; ink: "sec"
                                        elide: Text.ElideRight
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onPressed: S.DS.markPointer()
                                    onClicked: root.openJob(topicCard.modelData)
                                }
                            }
                        }
                    }
                }

                // =============================================================
                // PAGE 2: JOB CATEGORY — Peer Job Chips + Borderless 2-Up Visual Showcase Cards
                // =============================================================
                ColumnLayout {
                    id: jobPage
                    visible: root.page === "job" && root.job !== null
                    x: root.cx
                    y: 16
                    width: root.cw
                    spacing: 22

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        S.TText {
                            text: "BY TASK"
                            role: "meta"; size: 13; allCaps: true; wght: 540; ink: "accent"
                        }
                        S.TText {
                            Layout.fillWidth: true
                            text: root.job?.name ?? ""
                            role: "display"; size: 36; wght: 310; ink: "main"
                        }
                        S.TText {
                            Layout.fillWidth: true
                            visible: (root.job?.advice ?? "").length > 0
                            text: root.job?.advice ?? ""
                            role: "row"; size: 14; ink: "meta"
                            wrapMode: Text.Wrap
                        }
                    }

                    // Borderless 2-up Showcase Cards
                    GridLayout {
                        Layout.fillWidth: true
                        columns: root.cw >= 820 ? 2 : 1
                        columnSpacing: 22
                        rowSpacing: 26

                        Repeater {
                            model: jobPage.visible ? (root.job?.pkgs ?? []) : []
                            ShowcaseCard {
                                required property string modelData
                                Layout.fillWidth: true
                                a: root.appOf(modelData)
                            }
                        }
                    }
                }

                // =============================================================
                // PAGE 3: SEARCH — Arena Centered 780px Borderless Editorial Table
                // =============================================================
                ColumnLayout {
                    id: searchPage
                    visible: root.page === "search" && root.found !== null
                    width: Math.min(820, root.cw)
                    x: Math.floor((root.width - width) / 2)
                    y: 16
                    spacing: 20

                    readonly property var jobPkgs: root.found?.job?.pkgs ?? []
                    readonly property var allMatches: root.found?.apps ?? []
                    readonly property var filteredMatches: allMatches.filter(a => {
                        if (root.searchFilter === "bundle") return a.source !== "thyris_webapp";
                        if (root.searchFilter === "webapp") return a.source === "thyris_webapp";
                        if (root.searchFilter === "installed") return !!(root.settled[a.pkg] ?? a.installed);
                        return true;
                    })
                    readonly property var otherMatches: filteredMatches.filter(x => !jobPkgs.includes(x.pkg))

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        S.TText {
                            Layout.fillWidth: true
                            text: `Results for “${root.query.trim() || root.found?.query || ""}”`
                            role: "display"
                            size: 32
                            wght: 330
                            ink: "main"
                        }
                        S.TText {
                            Layout.fillWidth: true
                            text: (root.query.trim().length < 2 && (root.found?.query ?? "").length < 2)
                                ? "Type at least 2 characters to search."
                                : !root.found?.done ? "Searching catalogue…"
                                : searchPage.allMatches.length > 0
                                    ? (root.searchFilter === "all"
                                        ? `${searchPage.allMatches.length} ${searchPage.allMatches.length === 1 ? "app" : "apps"} found`
                                        : `${searchPage.filteredMatches.length} of ${searchPage.allMatches.length} ${searchPage.allMatches.length === 1 ? "app" : "apps"} shown`)
                                    : (root.found?.job ? root.found.job.advice : "No matching apps found.")
                            role: "meta"
                            size: 13
                            ink: "meta"
                        }
                    }

                    // Unified recessed Stratum segmented source filter (matches Installed)
                    S.TSegmented {
                        visible: searchPage.allMatches.length > 0
                        model: [`All (${searchPage.allMatches.length})`, "Desktop apps", "Web apps", "Installed"]
                        currentIndex: root.searchFilter === "bundle" ? 1
                            : root.searchFilter === "webapp" ? 2
                            : root.searchFilter === "installed" ? 3 : 0
                        onActivated: idx => {
                            root.searchFilter = idx === 1 ? "bundle" : idx === 2 ? "webapp" : idx === 3 ? "installed" : "all";
                        }
                    }

                    // Compact Matching Job Shelf
                    ColumnLayout {
                        Layout.fillWidth: true
                        visible: !!root.found?.job && root.searchFilter === "all"
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            S.TText {
                                Layout.fillWidth: true
                                text: `Recommended for ${root.found?.job?.name ?? ""}`
                                role: "meta"; size: 13; wght: 520; ink: "meta"
                                elide: Text.ElideRight
                            }
                            S.TButton {
                                text: "See category ›"
                                variant: "word"
                                compact: true
                                onClicked: if (root.found?.job) root.openJob(root.found.job)
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            Repeater {
                                model: searchPage.visible ? searchPage.jobPkgs : []
                                AppCard {
                                    required property string modelData
                                    required property int index
                                    Layout.fillWidth: true
                                    a: root.appOf(modelData)
                                    divider: index < searchPage.jobPkgs.length - 1
                                }
                            }
                        }
                    }

                    // Individual matching apps list
                    ColumnLayout {
                        Layout.fillWidth: true
                        visible: (root.searchFilter === "all" ? searchPage.otherMatches : searchPage.filteredMatches).length > 0
                        spacing: 6

                        S.TText {
                            visible: !!root.found?.job && root.searchFilter === "all"
                            text: "Matching apps"
                            role: "meta"; size: 13; wght: 520; ink: "meta"
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            readonly property var rows: root.searchFilter === "all" ? searchPage.otherMatches : searchPage.filteredMatches
                            Repeater {
                                model: searchPage.visible ? parent.rows : []
                                AppCard {
                                    required property var modelData
                                    required property int index
                                    Layout.fillWidth: true
                                    a: modelData
                                    divider: index < parent.rows.length - 1
                                }
                            }
                        }
                    }

                    S.TEmptyState {
                        Layout.fillWidth: true
                        Layout.topMargin: 28
                        visible: !!root.found?.done && (root.query.trim().length >= 2 || (root.found?.query ?? "").length >= 2) && searchPage.filteredMatches.length === 0 && (!root.found?.job || root.searchFilter !== "all")
                        icon: "search"
                        title: root.searchFilter !== "all" ? "No apps in this filter" : `Nothing matches “${root.query.trim()}”`
                        message: root.searchFilter !== "all" ? "Switch back to All to see every result." : "Try describing what you want to do, like edit photos or write."
                        actionLabel: root.searchFilter !== "all" ? "Show all results" : "Back to Discover"
                        actionVariant: "subtle"
                        onActionClicked: {
                            if (root.searchFilter !== "all") root.searchFilter = "all";
                            else root.clearSearchAndHome();
                        }
                    }
                }

                // =============================================================
                // PAGE 4: APP DETAIL — EXACT Arena council_r7/15_store_detail_moss.png!
                // Centered 780px borderless editorial story + wide hero + bare TSpecRow table!
                // =============================================================
                ColumnLayout {
                    id: appPage
                    visible: root.page === "app"
                    width: Math.min(780, root.cw)
                    x: Math.floor((root.width - width) / 2)
                    y: 14
                    spacing: 24

                    readonly property var a: root.appInfo
                    readonly property string st: root.stateOf(a)
                    readonly property string said: a ? (root.outcome[a.pkg] ?? "") : ""
                    readonly property string w: said && said !== "ok" ? said : (st === "unavailable" ? (a?.unavailableReason || "unavailable")
                        : (a?.plan?.can === false && !["installed", "update", "flathub_optin"].includes(a?.plan?.why) ? (a?.plan?.why ?? "") : ""))
                    readonly property int dlMb: appPage.a?.plan?.download || appPage.a?.download || appPage.a?.plan?.appMB || 0
                    readonly property int instMb: appPage.a?.plan?.need || appPage.a?.size || 0

                    // Wide rounded editorial hero showcase (shown only when real artwork exists; never an empty dark box)
                    MediaStage {
                        Layout.fillWidth: true
                        visible: (appPage.a?.hero ?? "").length > 0
                        implicitHeight: visible ? 264 : 0
                        src: appPage.visible ? (appPage.a?.hero ?? "") : ""
                        app: appPage.visible ? appPage.a : null
                        fallbackKey: appPage.a?.pkg || "detail"
                        corner: 14
                        clickable: (appPage.a?.hero ?? "").length > 0
                        onOpened: if (appPage.a?.hero) root.lightboxSrc = root.artUrlFor(appPage.a.hero, appPage.a.pkg)
                    }

                    // Clean Arena Title + Subtitle + Primary CTA Row (shows compact app icon when no hero screenshot)
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 16

                        AppIcon {
                            visible: (appPage.a?.hero ?? "").length === 0
                            Layout.preferredWidth: 56
                            Layout.preferredHeight: 56
                            Layout.alignment: Qt.AlignVCenter
                            src: appPage.a?.icon ?? ""
                            glyph: appPage.a?.glyph ?? ""
                            label: appPage.a ? root.displayName(appPage.a) : ""
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 4

                            S.TText {
                                Layout.fillWidth: true
                                text: appPage.a ? root.displayName(appPage.a) : "…"
                                role: "display"
                                size: 34
                                wght: 330
                                ink: "main"
                            }
                            S.TText {
                                Layout.fillWidth: true
                                text: appPage.a?.line || [root.jobOf(appPage.a?.pkg ?? "")?.name, appPage.a?.like].filter(x => x).join(" · ") || ""
                                role: "meta"
                                size: 14
                                ink: "meta"
                                wrapMode: Text.Wrap
                            }
                        }

                        ColumnLayout {
                            Layout.alignment: Qt.AlignTop | Qt.AlignRight
                            spacing: 6

                            Row {
                                Layout.alignment: Qt.AlignRight
                                spacing: 10
                                S.TButton {
                                    visible: appPage.st === "installed" && !!appPage.a?.removable && root.confirmRemove !== appPage.a?.pkg
                                    text: "Remove"
                                    variant: "risk"
                                    enabled: !root.work
                                    onClicked: root.askRemove(appPage.a.pkg)
                                }
                                PrimaryActionButton { a: appPage.a }
                            }

                            Row {
                                Layout.alignment: Qt.AlignRight
                                visible: appPage.st === "installed" && !!appPage.a?.removable && root.confirmRemove === appPage.a?.pkg
                                spacing: 8
                                S.TText { anchors.verticalCenter: parent.verticalCenter; text: `Remove ${root.displayName(appPage.a)}?`; role: "meta"; size: 13; ink: "sec" }
                                S.TButton { text: "Remove now"; variant: "risk"; compact: true; enabled: !root.work; onClicked: root.removeApp(appPage.a.pkg) }
                                S.TButton { text: "Cancel"; variant: "word"; compact: true; onClicked: root.confirmRemove = "" }
                            }
                        }
                    }

                    // Inline failure / warning banner
                    S.TStratumBanner {
                        Layout.fillWidth: true
                        inset: 0
                        shown: appPage.w !== "" && !["getting", "removing"].includes(appPage.st)
                        tone: "risk"
                        text: (root.outcomeWords[appPage.w] ?? ["", ""]).filter(x => x).join(" — ")
                        primaryLabel: ["cancelled", "denied", "stopped", "busy", "offline", "failed", "checksum"].includes(appPage.w) ? "Try again" : ""
                        onPrimaryClicked: if (appPage.a?.pkg) root.get(appPage.a.pkg)
                    }

                    // Honest web app notice so ARM/web-app users always know it's a standalone web window, not a native binary download
                    S.TStratumBanner {
                        Layout.fillWidth: true
                        inset: 0
                        shown: appPage.a?.source === "thyris_webapp" && appPage.w === ""
                        tone: "neutral"
                        text: (appPage.a?.nativeX86Only && (root.home?.arch ?? "").startsWith("aarch64"))
                            ? `Web app on ARM — ${root.displayName(appPage.a)} doesn't publish a native Linux ARM build yet. Opens in its own standalone window.`
                            : `Standalone web app — opens in its own clean window with no browser clutter. No desktop download required.`
                    }

                    // Editorial Summary / About copy directly on the reading sheet
                    S.TText {
                        Layout.fillWidth: true
                        visible: (appPage.a?.description?.length ?? 0) > 0
                        text: (appPage.a?.description ?? []).slice(0, 2).join("\n\n")
                        role: "row"
                        size: 15
                        ink: "sec"
                        wrapMode: Text.Wrap
                        lineHeight: 1.38
                    }

                    // Pure Arena Borderless TSpecRow Specification Table (ZERO 5-cell card box!)
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0

                        S.TSpecRow { Layout.fillWidth: true; visible: appPage.dlMb > 0; quietKey: true; softDivider: true; label: "Download size"; value: `${appPage.dlMb} MB` }
                        S.TSpecRow { Layout.fillWidth: true; visible: appPage.instMb > 0; quietKey: true; softDivider: true; label: "Install size"; value: `${appPage.instMb} MB` }
                        S.TSpecRow { Layout.fillWidth: true; quietKey: true; softDivider: true; label: "Format"; value: root.cleanSourceLabel(appPage.a, false) || "Tacit bundle" }
                        S.TSpecRow { Layout.fillWidth: true; quietKey: true; softDivider: true; label: "License"; value: appPage.a ? (appPage.a.free ? "Open source" : "Closed source") : "–" }
                        S.TSpecRow { Layout.fillWidth: true; visible: (appPage.a?.version ?? "").length > 0; quietKey: true; softDivider: true; label: "Version"; value: appPage.a?.version ?? "" }
                        S.TSpecRow { Layout.fillWidth: true; visible: (appPage.a?.developer ?? "").length > 0; quietKey: true; softDivider: true; label: "Made by"; value: appPage.a?.developer ?? "" }
                        S.TSpecRow { Layout.fillWidth: true; visible: !!appPage.a && !appPage.a.loading; quietKey: true; softDivider: true; divider: false; label: "Access"; value: root.formatAccess(appPage.a?.can) }
                    }

                    // Screenshots gallery (only when additional screenshots exist beyond the hero)
                    Item {
                        Layout.fillWidth: true
                        visible: (appPage.a?.shots?.length ?? 0) > (appPage.a?.heroWork ? 0 : 1)
                        implicitHeight: visible ? 250 : 0
                        clip: true

                        Flickable {
                            anchors.fill: parent
                            contentWidth: shotRow.width
                            contentHeight: height
                            flickableDirection: Flickable.HorizontalFlick
                            boundsBehavior: Flickable.StopAtBounds
                            Row {
                                id: shotRow
                                spacing: 14
                                Repeater {
                                    model: appPage.visible ? (appPage.a?.shots ?? []) : []
                                    S.MediaSquircle {
                                        required property var modelData
                                        width: 400; height: 246
                                        sourceUrl: modelData.path ? "file://" + modelData.path : ""
                                        radius: 12
                                        rimAlpha: shotMa.containsMouse ? 0.24 : 0.14
                                        MouseArea {
                                            id: shotMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onPressed: S.DS.markPointer()
                                            onClicked: if (modelData.path) root.lightboxSrc = "file://" + modelData.path
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // What's new + Visit website
                    ColumnLayout {
                        Layout.fillWidth: true
                        visible: (appPage.a?.whatsNew?.length ?? 0) > 0
                        spacing: 6
                        S.TText { text: `What's new in ${appPage.a?.version ?? ""}`; role: "meta"; size: 13; wght: 520; ink: "meta" }
                        S.TText {
                            Layout.fillWidth: true
                            text: (appPage.a?.whatsNew ?? []).join(" ")
                            role: "row"; size: 14; ink: "sec"
                            wrapMode: Text.Wrap
                            maximumLineCount: 6
                            elide: Text.ElideRight
                            lineHeight: 1.38
                        }
                    }

                    S.TButton {
                        visible: !!appPage.a?.homepage
                        text: "Visit website"
                        icon: "open_in_new"
                        variant: "subtle"
                        onClicked: Qt.openUrlExternally(appPage.a.homepage)
                    }
                }

                // =============================================================
                // PAGE 5: INSTALLED — Arena Centered 780px Pure Editorial Typographic Table
                // =============================================================
                ColumnLayout {
                    id: yoursPage
                    visible: root.page === "yours"
                    width: Math.min(780, root.cw)
                    x: Math.floor((root.width - width) / 2)
                    y: 16
                    spacing: 18

                    function matchesQuery(a) {
                        const q = root.installedQuery.trim().toLowerCase();
                        if (!q) return true;
                        return [a?.name, a?.pkg, a?.line, a?.like, a?.sourceLabel].some(s => (s ?? "").toLowerCase().includes(q));
                    }
                    readonly property var addedList: yoursPage.visible ? (root.home?.installed ?? []).map(p => root.appOf(p)).filter(x => x?.removable) : []
                    readonly property var includedList: yoursPage.visible ? (root.home?.installed ?? []).map(p => root.appOf(p)).filter(x => x && !x.removable) : []
                    readonly property var allInstalled: addedList.concat(includedList)
                    readonly property var webInstalled: allInstalled.filter(x => x.source === "thyris_webapp")
                    onWebInstalledChanged: if (yoursPage.visible && webInstalled.length === 0 && root.installedFilter === "webapp") root.installedFilter = "all"
                    readonly property var visibleApps: {
                        const base = root.installedFilter === "added" ? addedList
                            : root.installedFilter === "included" ? includedList
                            : (root.installedFilter === "webapp" && webInstalled.length > 0) ? webInstalled
                            : allInstalled;
                        return base.filter(x => matchesQuery(x));
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 16

                        ColumnLayout {
                            spacing: 4
                            S.TText { text: "Installed on this computer"; role: "display"; size: 32; wght: 380; ink: "main" }
                            S.TText {
                                text: !root.home ? ""
                                    : `${yoursPage.allInstalled.length} apps · ${yoursPage.addedList.length} added by you`
                                role: "meta"; size: 13; ink: "meta"
                            }
                        }

                        Item { Layout.fillWidth: true }

                        S.TSegmented {
                            Layout.alignment: Qt.AlignVCenter | Qt.AlignRight
                            model: yoursPage.webInstalled.length > 0 ? ["All", "Yours", "Included", "Web"] : ["All", "Yours", "Included"]
                            currentIndex: root.installedFilter === "added" ? 1
                                : root.installedFilter === "included" ? 2
                                : (root.installedFilter === "webapp" && yoursPage.webInstalled.length > 0) ? 3 : 0
                            onActivated: idx => {
                                root.installedFilter = idx === 1 ? "added" : idx === 2 ? "included" : (idx === 3 && yoursPage.webInstalled.length > 0) ? "webapp" : "all";
                            }
                        }
                    }

                    // Quiet one-line whisper above populated list (reserve full empty state strictly for empty Yours)
                    RowLayout {
                        Layout.fillWidth: true
                        visible: !!root.home && yoursPage.addedList.length === 0 && yoursPage.visibleApps.length > 0 && root.installedFilter !== "included"
                        spacing: 10
                        S.TText {
                            Layout.fillWidth: true
                            text: "Apps you install from Discover will appear here and update with Tacit."
                            role: "meta"; size: 13; ink: "meta"
                            elide: Text.ElideRight
                        }
                        S.TButton {
                            text: "Browse Discover  ›"
                            variant: "word"
                            compact: true
                            onClicked: root.clearSearchAndHome()
                        }
                    }

                    // Pure borderless editorial app table directly on sheet
                    ColumnLayout {
                        Layout.fillWidth: true
                        visible: yoursPage.visibleApps.length > 0
                        spacing: 0

                        Repeater {
                            model: yoursPage.visibleApps
                            AppCard {
                                required property var modelData
                                required property int index
                                Layout.fillWidth: true
                                a: modelData
                                removable: !!modelData.removable
                                hideSystemLabel: !modelData.removable
                                updateWaits: (root.home?.waiting ?? []).includes(modelData.pkg)
                                divider: index < yoursPage.visibleApps.length - 1
                            }
                        }
                    }

                    S.TEmptyState {
                        Layout.fillWidth: true
                        Layout.topMargin: 24
                        visible: !!root.home && yoursPage.visibleApps.length === 0
                        icon: "apps"
                        title: root.installedQuery.trim().length > 0 ? `No installed apps match “${root.installedQuery.trim()}”` : "Nothing here yet"
                        message: root.installedQuery.trim().length > 0 ? "Clear the filter to see all installed apps." : "Explore Discover to add new apps."
                        actionLabel: root.installedQuery.trim().length > 0 ? "Clear filter" : "Browse Discover"
                        actionVariant: "subtle"
                        onActionClicked: {
                            if (root.installedQuery.trim().length > 0) { root.installedQuery = ""; searchBox.text = ""; }
                            else root.clearSearchAndHome();
                        }
                    }
                }
            }
        }

        // ---- Inline confirmation sheets (Updates required & Flathub opt-in)
        MouseArea {
            anchors.fill: parent; z: 20
            visible: !!root.askUpdate || !!root.askFlathub
            Rectangle { anchors.fill: parent; color: Qt.rgba(0, 0, 0, 0.45) }
            onClicked: { root.askUpdate = null; root.askFlathub = null; }
        }
        Item {
            z: 21
            visible: !!root.askUpdate
            width: Math.min(540, root.width - 64)
            height: updSheetCol.implicitHeight + 48
            anchors.centerIn: parent

            S.MaterialSurface {
                anchors.fill: parent
                radius: S.DS.rGroup
                role: 2
                fillColor: S.DS.bgElevated
                edgeColor: "transparent"
            }
            ColumnLayout {
                id: updSheetCol
                anchors.fill: parent
                anchors.margins: 24
                spacing: 14
                S.TText {
                    Layout.fillWidth: true
                    text: `${root.askUpdate?.name ?? ""} comes with Tacit's latest updates`
                    role: "section"; size: 18; wght: 600; ink: "main"; wrapMode: Text.Wrap
                }
                S.TText {
                    Layout.fillWidth: true
                    readonly property real leftMB: root.askUpdate?.toDownloadMB ?? ((root.askUpdate?.updatesMB ?? 0) + (root.askUpdate?.appMB ?? 0))
                    readonly property string leftWords: leftMB >= 1000 ? (leftMB / 1000).toFixed(1) + " GB" : Math.max(1, Math.round(leftMB)) + " MB"
                    text: `There are ${root.askUpdate?.updates ?? 0} updates waiting for Tacit and your apps. They install first, then ${root.askUpdate?.name ?? "this app"}. `
                        + (leftMB < 50 ? "They're already downloaded." : `${leftWords} to download.`)
                        + " Restart afterwards to finish."
                    role: "row"; size: 14; ink: "sec"; wrapMode: Text.Wrap; lineHeight: 1.35
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 6
                    spacing: 10
                    S.TButton {
                        text: `Get ${root.askUpdate?.name ?? ""} and updates`
                        variant: "primary"; pill: true
                        onClicked: { const pk = root.askUpdate?.pkg; root.askUpdate = null; if (pk) root.getEverything(pk); }
                    }
                    S.TButton { text: "Not now"; variant: "word"; onClicked: root.askUpdate = null }
                }
            }
        }
        Item {
            z: 21
            visible: !!root.askFlathub
            width: Math.min(540, root.width - 64)
            height: fhSheetCol.implicitHeight + 48
            anchors.centerIn: parent

            S.MaterialSurface {
                anchors.fill: parent
                radius: S.DS.rGroup
                role: 2
                fillColor: S.DS.bgElevated
                edgeColor: "transparent"
            }
            ColumnLayout {
                id: fhSheetCol
                anchors.fill: parent
                anchors.margins: 24
                spacing: 14
                S.TText {
                    Layout.fillWidth: true
                    text: `${root.askFlathub?.name ?? "This app"} is available from Flathub`
                    role: "section"; size: 18; wght: 600; ink: "main"; wrapMode: Text.Wrap
                }
                S.TText {
                    Layout.fillWidth: true
                    text: `${root.askFlathub?.name ?? "This app"} isn't available as a Tacit bundle yet. Turning on Flathub lets Apps install it from Flathub as a fallback.`
                    role: "row"; size: 14; ink: "sec"; wrapMode: Text.Wrap; lineHeight: 1.35
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 6
                    spacing: 10
                    S.TButton {
                        text: "Install from Flathub"
                        variant: "primary"; pill: true
                        onClicked: { const pk = root.askFlathub?.pkg; root.askFlathub = null; if (pk) root.getFromFlathub(pk); }
                    }
                    S.TButton { text: "Not now"; variant: "word"; onClicked: root.askFlathub = null }
                }
            }
        }

        // ---- Click-to-zoom screenshot lightbox overlay (dismiss on click or Esc)
        Item {
            id: lightboxOverlay
            anchors.fill: parent
            z: 25
            visible: root.lightboxSrc.length > 0

            Rectangle {
                anchors.fill: parent
                color: Qt.rgba(0, 0, 0, 0.80)
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.lightboxSrc = ""
            }
            Image {
                anchors.centerIn: parent
                width: Math.min(parent.width - 96, implicitWidth > 0 ? implicitWidth : parent.width - 96)
                height: Math.min(parent.height - 96, implicitHeight > 0 ? implicitHeight : parent.height - 96)
                source: root.lightboxSrc
                fillMode: Image.PreserveAspectFit
                smooth: true
                mipmap: true
                asynchronous: true
            }
            S.TButton {
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.margins: 20
                icon: "close"
                tooltip: "Close · Esc"
                variant: "subtle"
                onClicked: root.lightboxSrc = ""
            }
        }
    }

    IpcHandler {
        target: "store"
        function present(): void { root.visible = true; root.raise(); root.requestActivate(); }
        function page(name: string): void {
            root.history = [];
            if (name === "yours" || name === "installed") root.page = "yours";
            else root.page = "discover";
            present();
        }
        function search(words: string): void { root.runSearch(words); present(); }
        function quit(): void { if (!root.work) Qt.quit(); else root.visible = false; }
        function state(): string { return JSON.stringify({ page: root.page, loaded: !!root.home, work: root.work, outcome: root.outcome }); }
    }

    property int renderStep: 0
    Timer {
        running: root.visible && root.renderDir !== "" && !!root.home
        interval: 3000; repeat: true
        onTriggered: {
            const steps = [
                () => { root.page = "discover"; root.heroIndex = 0; },
                () => { root.openJob(root.home.jobs[0]); },
                () => { root.runSearch("photo"); },
                () => root.openApp("krita"),
                () => { root.history = []; root.go("yours"); }
            ];
            const next = () => { if (root.renderStep >= steps.length) { Qt.quit(); return; } steps[root.renderStep](); root.renderStep++; };
            if (root.renderStep === 0) { next(); return; }
            const n = String(root.renderStep).padStart(2, "0");
            canvas.grabToImage(g => { g.saveToFile(`${root.renderDir}/${n}.png`); next(); });
        }
    }
}
