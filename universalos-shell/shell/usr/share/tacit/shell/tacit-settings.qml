//@ pragma UseQApplication
//@ pragma AppId settings
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

// Tacit's settings: an ordinary window, its own process
// (`qs -p ~/.config/quickshell/tacit/tacit-settings.qml`), so a fault here cannot take the
// notch or the panels with it - the same rule Praxis and Graphis follow.
//
// The categories are what a person is looking for ("the screen", "sound"), not which file the
// setting lives in. End4's pages were named after their implementation; the settings themselves
// are carried over unchanged.

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import Quickshell.Bluetooth
import Quickshell.Hyprland
import Quickshell.Services.UPower
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.primitives
import qs.modules.tacit
import qs.modules.stratum as S
// factory-allow: legacy-widget-regression — modules/settings/* primitives are migrated to Stratum
import "modules/settings"

ApplicationWindow {
    id: root

    visible: true
    // An app does not reload itself when a file in the shared config changes: a reload rebuilt the
    // window as visible, so every deploy (even one only for the shell) popped a closed app back up.
    // New code arrives the next time the app starts.
    Binding { target: Quickshell; property: "watchFiles"; value: false }
    title: "Settings"
    minimumWidth: 760
    minimumHeight: 540
    width: 1120
    height: 780
    // Transparent window with the shell's own layer colour painted inside it: the compositor
    // blurs what is behind, so this window sits on the wallpaper the way the panels do instead
    // of being an opaque grey box on a frosted desktop.
    color: "transparent"

    property int current: 0
    // bumped when ~/.face has been copied over, so the rail's picture and the account page's read it again
    property int faceVersion: 0
    Process {
        id: faceCopy
        onExited: root.faceVersion += 1
    }
    // A page switch: the new page is built and laid out unseen (its rows settled over the first
    // frames, a flicker), then comes in from the top of the scroll, rising 6 px as it fades in.
    // Clear rail hover and briefly disable page hover while settling so stale row highlights never stick.
    property int railHovered: -1
    property bool pageSettling: false
    readonly property string currentKey: root.categories[root.current]?.key ?? ""
    // Defer non-critical rail badges & page-specific probes past first paint so opening
    // Settings never spawns 50+ Network/Bluetooth/systemd/xkb/fontconfig probes on frame 0.
    property bool railBadgesReady: false
    property bool lockFilesReady: false
    property bool inputFilesReady: false
    property bool appsEntriesReady: false
    property bool powerReady: false
    function ensurePageResources(key) {
        if (key === "lock") {
            root.lockFilesReady = true;
        } else if (key === "input") {
            if (!root.inputFilesReady) {
                root.inputFilesReady = true;
                flowCheckProc.running = true;
            }
            root.powerReady = true;
        } else if (key === "desktop" || key === "apps") {
            root.appsEntriesReady = true;
        } else if (key === "display") {
            root.powerReady = true;
        } else if (key === "network" || key === "bluetooth") {
            root.railBadgesReady = true;
        }
    }
    property bool _firstFrameDone: false
    Connections {
        target: root
        function onFrameSwapped() {
            if (root._firstFrameDone) return;
            root._firstFrameDone = true;
            if (!root.railBadgesReady) railBadgeTimer.restart();
            if (!root._fontOptionsCache && root.currentKey === "look") fontProbeTimer.restart();
        }
    }
    Timer {
        id: railBadgeTimer
        interval: 250
        running: false
        onTriggered: root.railBadgesReady = true
    }
    Timer {
        id: fontProbeTimer
        interval: 60
        running: false
        onTriggered: root.ensureFontOptions()
    }
    onCurrentChanged: {
        root.railHovered = -1;
        root.desktopSilent = false;
        if (typeof root.ensurePageResources === "function")
            root.ensurePageResources(root.currentKey);
        if (typeof root.ensureFontOptions === "function" && root.currentKey === "look" && !root._fontOptionsCache)
            fontProbeTimer.restart();
        root.revealPage();
        Qt.callLater(root.revealInRail);
    }
    // The open place stays in view in the rail: a page opened from outside (a link to About, Down
    // from the search) used to light a row that was scrolled out of sight.
    function revealInRail() {
        const row = railRepeater.itemAt(root.current);
        if (!row || !row.visible)
            return;
        const max = Math.max(0, railScroll.contentHeight - railScroll.height);
        if (row.y < railScroll.contentY)
            railScroll.contentY = Math.max(0, row.y - 12);
        else if (row.y + row.height > railScroll.contentY + railScroll.height - 28)
            railScroll.contentY = Math.min(max, row.y + row.height - railScroll.height + 36);
    }
    function revealPage() {
        pageScroll.contentY = 0;
        pageIn.stop();
        if (!root.activeFocusItem && pageColumn)
            pageColumn.forceActiveFocus(Qt.OtherFocusReason);
        if (S.DS.reduceMotion) {
            root.pageSettling = false;
            pageColumn.opacity = 1;
            pageRise.y = 0;
            return;
        }
        // Keep page content guaranteed visible (never drop to opacity 0) while settling smoothly.
        root.pageSettling = true;
        pageColumn.opacity = 0.92;
        pageRise.y = 4;
        pageReveal.restart();
    }
    Timer { id: pageReveal; interval: 16; onTriggered: { root.pageSettling = false; pageIn.restart(); } }

    // Text size presets (Feature Request #13): persisted in Config.options.appearance.fonts.textScale
    // and synced to GTK/desktop text-scaling-factor so both Tacit and apps scale together cleanly.
    readonly property var textSizeOptions: [
        { value: 0.9,  label: "Smaller" },
        { value: 1.0,  label: "Standard" },
        { value: 1.15, label: "Larger" },
        { value: 1.3,  label: "Largest" }
    ]
    readonly property real textScale: {
        const s = Number(Config.options.appearance.fonts.textScale);
        return isFinite(s) && s >= 0.85 && s <= 1.5 ? s : 1.0;
    }
    function sp(px) { return Math.round(px * root.textScale); }
    function nearestTextScale() {
        const cur = root.textScale;
        return root.textSizeOptions.reduce((best, o) => Math.abs(o.value - cur) < Math.abs(best - cur) ? o.value : best, 1.0);
    }
    function setTextScale(scale) {
        const clamped = Math.max(0.85, Math.min(1.5, Number(scale) || 1.0));
        Config.options.appearance.fonts.textScale = clamped;
        Quickshell.execDetached(["gsettings", "set", "org.gnome.desktop.interface", "text-scaling-factor", String(clamped)]);
    }
    // Reset Tacit appearance & shell settings back to defaults without touching user documents, apps, or accounts.
    function resetSettingsToDefaults() {
        const o = Config.options;
        // Appearance
        o.appearance.fonts.main = "Tacit Sans";
        o.appearance.fonts.numbers = "Tacit Sans";
        o.appearance.fonts.title = "Tacit Sans";
        o.appearance.fonts.monospace = "Tacit Code";
        o.appearance.fonts.reading = "Tacit Sans";
        o.appearance.fonts.expressive = "Tacit Sans";
        o.appearance.fonts.textScale = 1.0;
        o.appearance.reduceMotion = false;
        o.appearance.dimInactive = true;
        o.appearance.fakeScreenRounding = 2;
        o.appearance.transparency.enable = true;
        o.appearance.transparency.automatic = true;
        o.appearance.transparency.backgroundTransparency = 0.2;
        o.appearance.palette.type = "auto";
        o.appearance.palette.accentColor = "";
        o.appearance.wallpaperTheming.enableAppsAndShell = true;
        o.appearance.wallpaperTheming.enableQtApps = true;
        o.appearance.wallpaperTheming.enableTerminal = true;
        o.wallpaperSelector.changeInterval = 0;
        o.background.showBlur = false;
        o.background.lockWall = "";
        o.background.widgetsLocked = false;
        o.background.hideWhenFullscreen = true;
        o.bar.showFrame = false;
        // Desktop
        o.sidebar.cornerOpen.enable = true;
        o.sidebar.cornerOpen.clickless = false;
        o.sidebar.cornerOpen.topLeftAction = "overviewOpen";
        o.sidebar.cornerOpen.topRightAction = "notificationCenterOpen";
        o.sidebar.cornerOpen.bottomLeftAction = "overviewOpen";
        o.sidebar.cornerOpen.bottomRightAction = "sidebarRightOpen";
        o.overview.enable = true;
        o.osd.timeout = 1000;
        // Notch
        o.island.hoverExpand = true;
        o.island.scrollVolume = true;
        o.island.showInFullscreenWhilePlaying = true;
        o.island.topMargin = 0;
        o.island.notificationQueueDepth = 3;
        o.island.greeting.enable = true;
        o.island.media.enable = true;
        o.island.media.waveform = true;
        o.island.media.keepWhenPaused = true;
        o.island.media.keepPausedMinutes = 5;
        o.island.states.power = true;
        o.island.states.network = true;
        o.island.states.workspace = true;
        o.island.states.focus = true;
        o.island.states.download = true;
        o.island.states.activity = true;
        o.island.hold.meter = 1300;
        o.island.hold.activityDone = 2000;
        o.island.hold.download = 3000;
        // Windows
        o.hyprland.general.layout = "dwindle";
        o.hyprland.general.gapsIn = 2;
        o.hyprland.general.gapsOut = 5;
        o.hyprland.general.borderSize = 1;
        o.hyprland.decoration.rounding = 22;
        o.hyprland.decoration.inactiveOpacity = 0.82;
        o.hyprland.decoration.blur.enabled = true;
        o.hyprland.decoration.blur.size = 18;
        o.hyprland.animations.enable = true;
        // Lock
        o.lock.materialShapeChars = true;
        o.lock.showMedia = true;
        o.lock.security.requirePasswordToPower = false;
        // Input
        o.hyprland.input.keymapStyle = "standard";
        o.hyprland.input.numlock = true;
        o.hyprland.input.repeatDelay = 250;
        o.hyprland.input.repeatRate = 35;
        o.hyprland.input.followMouse = 1;
        o.hyprland.input.sensitivity = 0;
        o.hyprland.input.mouseProfile = "tacit";
        o.hyprland.input.naturalScroll = false;
        o.hyprland.input.scrollFactor = 1.0;
        o.hyprland.input.touchpad.profile = "tacit";
        o.hyprland.input.touchpad.speed = 0;
        o.hyprland.input.touchpad.naturalScroll = true;
        o.hyprland.input.touchpad.disableWhileTyping = true;
        o.hyprland.input.touchpad.clickfingerBehavior = true;
        o.hyprland.input.touchpad.scrollFactor = 0.7;
        o.hyprland.input.touchpad.tapToClick = true;
        // Palette & Search
        for (const k of ["apps", "files", "calculator", "clipboard", "emoji", "system", "keybinds", "settings", "windows", "symbols", "actions", "flow", "command", "claude", "web"])
            o.commandPalette.sections[k] = true;
        o.commandPalette.files.enable = true;
        o.search.sloppy = false;
        o.search.engineBaseUrl = "https://www.google.com/search?q=";
        o.search.prefix.action = "/";
        o.search.prefix.app = ">";
        o.search.prefix.clipboard = ";";
        o.search.prefix.dictation = "'";
        o.search.prefix.emojis = ":";
        o.search.prefix.files = "~";
        o.search.prefix.keybinds = "<";
        o.search.prefix.symbols = ".";
        o.search.prefix.math = "=";
        o.search.prefix.shellCommand = "$";
        o.search.prefix.webSearch = "?";
        o.search.prefix.windows = "@";
        // Night light
        o.light.night.automatic = false;
        o.light.night.from = "19:00";
        o.light.night.to = "06:30";
        o.light.night.colorTemperature = 5800;
        // Sound
        o.audio.protection.enable = true;
        o.audio.protection.maxAllowedIncrease = 10;
        o.audio.protection.maxAllowed = 100;
        o.sounds.battery = true;
        o.sounds.pomodoro = false;
        // Notifications & Updates
        o.notifications.position = "top_right";
        o.notifications.timeout = 7000;
        o.updates.enableCheck = true;
        // Flush config.json first before spawning switchwall.sh to eliminate any write race
        Config.writeNow();
        HyprlandConfig.setMany({
            "animations:enabled": 1,
            "decoration:dim_inactive": 1,
            "decoration:dim_strength": 0.18,
            "decoration:blur:enabled": 1,
            "decoration:blur:size": 18,
            "decoration:blur:passes": 3,
            "decoration:rounding": 22,
            "decoration:inactive_opacity": 0.82,
            "general:layout": "dwindle",
            "general:gaps_in": 2,
            "general:gaps_out": 5,
            "general:border_size": 1,
            "input:numlock_by_default": 1,
            "input:repeat_delay": 250,
            "input:repeat_rate": 35,
            "input:follow_mouse": 1,
            "input:sensitivity": 0,
            "input:accel_profile": "[[EMPTY]]",
            "input:natural_scroll": 0,
            "input:scroll_factor": 1.0,
            "input:kb_variant": "[[EMPTY]]",
            "input:kb_options": "[[EMPTY]]",
            "input:touchpad:natural_scroll": 1,
            "input:touchpad:tap_to_click": 1,
            "input:touchpad:disable_while_typing": 1,
            "input:touchpad:clickfinger_behavior": 1,
            "input:touchpad:scroll_factor": 0.7
        });
        if (typeof Directories !== "undefined" && Directories.config) {
            const devFile = FileUtils.trimFileProtocol(`${Directories.config}/hypr/hyprland/shellOverrides/devices.lua`);
            Quickshell.execDetached(["rm", "-f", devFile]);
        }
        if (typeof Directories !== "undefined" && Directories.wallpaperSwitchScriptPath)
            Quickshell.execDetached(["bash", "-c", 'sleep 0.25 && exec "$1" --noswitch --color clear', "_", Directories.wallpaperSwitchScriptPath]);
        Quickshell.execDetached(["gsettings", "set", "org.gnome.desktop.interface", "text-scaling-factor", "1.0"]);
        Quickshell.execDetached(["gsettings", "set", "org.gnome.desktop.interface", "enable-animations", "true"]);
        Quickshell.execDetached(["gsettings", "set", "org.gnome.desktop.interface", "cursor-size", "24"]);
        Quickshell.execDetached(["hyprctl", "setcursor", "Bibata-Modern-Classic", "24"]);
    }
    // Tacit's unified agent mark (exact Praxis diamond path from PaletteDock.qml)
    readonly property string praxisMarkPath: "M11 3 L19 11 L11 19 L3 11 Z M11 10.4 L11 11.6"
    function openMoveIn() {
        Quickshell.execDetached(["qs", "-n", "-d", "-p", FileUtils.trimFileProtocol(Quickshell.shellPath("welcome.qml"))]);
    }
    // Humanize raw Linux DRM kernel driver names so About > Graphics never leaks module strings.
    function humanizeGpu(raw) {
        const s = String(raw ?? "").trim();
        if (!s.length)
            return "";
        const key = s.toLowerCase();
        const map = {
            "msm_dpu": "Qualcomm Adreno Graphics",
            "msm": "Qualcomm Adreno Graphics",
            "adreno": "Qualcomm Adreno Graphics",
            "amdgpu": "AMD Radeon Graphics",
            "radeon": "AMD Radeon Graphics",
            "i915": "Intel Graphics",
            "xe": "Intel Graphics",
            "virtio_gpu": "Virtual GPU",
            "virtio-gpu": "Virtual GPU",
            "virtio": "Virtual GPU",
            "virgl": "Virtual GPU",
            "qxl": "Virtual GPU",
            "bochs": "Virtual GPU",
            "bochs-drm": "Virtual GPU",
            "vmwgfx": "Virtual GPU",
            "nouveau": "NVIDIA Graphics",
            "nvidia": "NVIDIA Graphics",
            "nvidia-drm": "NVIDIA Graphics",
            "simpledrm": "Basic Display Graphics",
            "llvmpipe": "Basic Display Graphics",
            "softpipe": "Basic Display Graphics"
        };
        if (map[key])
            return map[key];
        return s;
    }
    // Resolve installed Tacit version from Updates, /usr/share/tacit/release, or /usr/lib/tacit/os-release;
    // never fall back to legacy 0.1.0, defaulting cleanly to 1.3 in a dev worktree.
    function resolveTacitVersion(updatesVer, releaseText, osReleaseText) {
        const clean = v => String(v ?? "").trim().replace(/^["']|["']$/g, "");
        const fromUpdates = clean(updatesVer);
        if (fromUpdates.length > 0 && fromUpdates !== "0.1.0")
            return fromUpdates;
        for (const text of [releaseText, osReleaseText]) {
            const raw = String(text ?? "");
            if (!raw.trim().length)
                continue;
            const m = raw.match(/^\s*VERSION_ID\s*=\s*"?([^"\n]+)"?/m)
                ?? raw.match(/^\s*VERSION\s*=\s*"?([^"\n]+)"?/m)
                ?? raw.match(/^\s*([0-9]+\.[0-9]+(?:\.[0-9]+)?)\s*$/m);
            const found = clean(m ? m[1] : "");
            if (found.length > 0 && found !== "0.1.0")
                return found;
        }
        return "1.3.1";
    }
    ParallelAnimation {
        id: pageIn
        Anim { target: pageColumn; property: "opacity"; to: 1; type: Anim.DefaultEffects }
        Anim { target: pageRise; property: "y"; to: 0; type: Anim.FastSpatial }
    }

    // Singletons are lazy: nothing here referenced the theme loader, so this process never read
    // the generated palette and drew everything in Appearance.qml's grey defaults. Starting it
    // also watches the palette file, so a wallpaper change reaches Settings the way it reaches
    // the shell.
    // open.sh passes the page to start on when it has to start Settings
    Component.onCompleted: {
        MaterialThemeLoader.reapplyTheme();
        if (root.width < 920) {
            root._wasNarrow = true;
            root.railFolded = true;
        }
        root.showPage(Quickshell.env("TACIT_SETTINGS_PAGE") ?? "");
        root.ensurePageResources(root.currentKey);
    }
    // Closing ends the process. ApplicationWindow only hides on close, so each closed Settings
    // left a quickshell instance running with nothing on screen, and a relaunch added another.
    // Graphis ends itself the same way (code.qml).
    onClosing: {
        // a Files window still open for a pick would answer a Settings that is gone: it is closed with us
        if (root.pickDone !== null)
            Quickshell.execDetached(["qs", "-p", Directories.shellFile, "ipc", "call", "files", "cancelpick", "settingsApp"]);
        // a display change not kept yet goes back, as when the countdown ends: the countdown ends with this process
        if (root.displayKeepLeft > 0)
            root.restoreDisplay();
        Qt.quit();
    }
    property string query: ""
    // Lazy-loaded installed font families (populated outside property bindings to avoid QML binding loops)
    property var _fontOptionsCache: null
    function ensureFontOptions() {
        const curKey = root.categories[root.current]?.key ?? "";
        if (!root._fontOptionsCache && curKey === "look")
            root._fontOptionsCache = [...new Set(Qt.fontFamilies())].map(f => ({ value: f, label: f }));
    }
    readonly property var fontOptions: root._fontOptionsCache
        ?? [{ value: "Tacit Sans", label: "Tacit Sans" }, { value: "Tacit Code", label: "Tacit Code" }]

    // Cached Display & power probes so switching back never blanks Brightness/Scale or flashes errors
    property real cachedBrightness: -1
    property bool cachedCantDim: false
    property var cachedScreens: []
    property bool cachedMonitorsFileOurs: true

    readonly property var categories: SettingsCatalog.categories

    // ── the frame ────────────────────────────────────────────────────────────
    // The photo editor mock's Studio form: the window's ground, a top line with the name and the
    // search, the places on an inset slab, the page beside it. The ground is Praxis's
    // (claude.qml): the terminal's own background, which the compositor blurs the wallpaper through.
    // Shared Tacit window ground (eliminates synchronous startup disk read)
    readonly property color termBase: Tacit.windowGround
    // the apps' window ground as See-through has it (Tacit.windowSeeThrough): the apps keep one look
    readonly property real seeThrough: Tacit.windowSeeThrough
    // what See-through is set to, for the notch and panels (the Appearance preview shows it); none while the blur is off,
    // when everything is solid (Windows' switch or Game mode)
    readonly property real seeThroughSetting: !Appearance.blurBehind || !Config.options.appearance.transparency.enable ? 0
        : Config.options.appearance.transparency.automatic ? Tacit.frostedSeeThrough
        : Math.min(Config.options.appearance.transparency.backgroundTransparency, Tacit.clearSeeThrough)
    S.MaterialWindow {
        id: stratumFrame
        anchors.fill: parent
        railWidth: rail.width
        radius: 0
        shadowStrength: 0.0
    }
    // Passive pointer observer above all controls: clears keyboardNavActive before click-focus changes.
    MouseArea {
        anchors.fill: parent
        z: 999999
        acceptedButtons: Qt.AllButtons
        onPressed: mouse => {
            S.DS.markPointer();
            mouse.accepted = false;
        }
    }

    readonly property var clusterNames: ["Look and feel", "Connections", "This computer", "Apps and accounts"]

    function matches(cat) {
        const q = root.query.trim().toLowerCase();
        return q.length === 0 || `${cat.name} ${cat.note} ${cat.words ?? ""}`.toLowerCase().includes(q);
    }
    property int searchHitIndex: 0
    function stepSearchHit(by) {
        const n = pageColumn.searchHits.length;
        if (n === 0) return;
        root.searchHitIndex = Math.max(0, Math.min(n - 1, root.searchHitIndex + by));
        const row = searchHitsRepeater.itemAt(root.searchHitIndex);
        if (row) {
            const y = row.mapToItem(pageColumn, 0, 0).y + pageColumn.y;
            if (y < pageScroll.contentY + 20)
                pageScroll.contentY = Math.max(0, y - 40);
            else if (y + row.height > pageScroll.contentY + pageScroll.height - 20)
                pageScroll.contentY = Math.min(Math.max(0, pageScroll.contentHeight - pageScroll.height), y + row.height - pageScroll.height + 40);
        }
    }
    function openPage(page, section) {
        const s = String(section ?? "").trim().toLowerCase();
        const sectionAnchors = {
            tells: "tells",
            reminders: "reminders",
            music: "music",
            corners: "corners",
            overview: "overview",
            widgets: "widgets",
            shortcuts: "shortcuts",
            keys: "keys",
            "api keys": "keys",
            updates: "updates",
            "updates & rollback": "updates",
            reset: "reset",
            "reset & rollback": "reset"
        };
        const anchor = sectionAnchors[s] ?? "";
        root.showPage(anchor.length > 0 ? `${page}:${anchor}` : page);
    }
    function activateSearchHit() {
        const hits = pageColumn.searchHits;
        if (hits.length === 0) return;
        const hit = hits[Math.max(0, Math.min(hits.length - 1, root.searchHitIndex))];
        if (!hit) return;
        root.query = "";
        root.openPage(hit.page, hit.anchor || hit.section);
    }
    function handleEscape() {
        if (root.query.trim().length > 0) {
            root.query = "";
        } else if (pageLoader.item && pageLoader.item.viewing !== undefined && pageLoader.item.viewing !== "") {
            pageLoader.item.viewing = "";
        } else {
            root.close();
        }
    }
    // Typing filters the rail and lists setting hits without mutating root.current,
    // so clearing the search bar returns cleanly to the page the user was already viewing.
    onQueryChanged: {
        root.railHovered = -1;
        root.searchHitIndex = 0;
        if (searchBox.text !== root.query) searchBox.text = root.query;
    }

    // ── no top bar: you and the search head the rail; the reading sheet sits beside it on Plane 0
    Item {
        id: topLine
        height: S.DS.sheetInset
    }

    // ── Stratum Plane -1 navigation rail (Arena calm index rail, collapsible, live status badges)
    property bool railFolded: false
    property bool _wasNarrow: false
    onWidthChanged: {
        const narrow = root.width < 920;
        if (narrow !== root._wasNarrow) {
            root._wasNarrow = narrow;
            root.railFolded = narrow;
        }
    }
    readonly property bool effFolded: root.railFolded

    Shortcut {
        sequence: "Ctrl+B"
        onActivated: root.railFolded = !root.railFolded
    }

    Item {
        id: rail
        x: 0
        y: 0
        width: root.effFolded ? S.DS.railFoldedW : 228
        height: parent.height
        readonly property real expandT: Math.max(0.0, Math.min(1.0, (width - S.DS.railFoldedW) / Math.max(1, 228 - S.DS.railFoldedW)))
        readonly property real labelAlpha: Math.max(0.0, Math.min(1.0, (expandT - 0.30) / 0.55))
        clip: expandT > 0.005 && expandT < 0.995
        Keys.onEscapePressed: root.handleEscape()
        Behavior on width { NumberAnimation { duration: S.DS.dur(280); easing.type: Easing.OutCubic } }

        Item {
            id: railHead
            x: 0
            y: S.DS.cornerTopInset
            width: rail.width
            height: 36

            S.SearchInput {
                id: searchBox
                visible: !root.effFolded
                anchors.left: parent.left
                anchors.leftMargin: 10
                anchors.right: foldRailBtn.left
                anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                placeholder: "Search"
                onTextChanged: if (root.query !== text) root.query = text
                onCleared: root.query = ""
                onDismissed: rail.forceActiveFocus()
                onSubmitted: if (pageColumn.searching) root.activateSearchHit()
                Keys.onDownPressed: if (pageColumn.searching) root.stepSearchHit(1); else root.stepPage(1)
                Keys.onUpPressed: if (pageColumn.searching) root.stepSearchHit(-1); else root.stepPage(-1)
            }

            S.TButton {
                id: foldRailBtn
                anchors.right: parent.right
                anchors.rightMargin: root.effFolded ? Math.round((rail.width - width) * 0.5) : 10
                anchors.verticalCenter: parent.verticalCenter
                icon: root.effFolded ? "left_panel_open" : "left_panel_close"
                tooltip: root.effFolded ? "Show rail · Ctrl+B" : "Fold rail · Ctrl+B"
                variant: "word"
                compact: true
                onClicked: root.railFolded = !root.railFolded
            }
        }

        S.TButton {
            id: foldedSearchBtn
            visible: root.effFolded
            anchors.horizontalCenter: parent.horizontalCenter
            y: railHead.y + railHead.height + 6
            icon: "search"
            tooltip: "Search · Ctrl+F"
            variant: "word"
            compact: true
            onClicked: {
                root.railFolded = false;
                Qt.callLater(() => searchBox.focusField());
            }
        }

        Shortcut {
            sequence: "Ctrl+F"
            onActivated: {
                if (root.railFolded) root.railFolded = false;
                Qt.callLater(() => searchBox.focusField());
            }
        }
        Shortcut {
            sequence: "Escape"
            enabled: root.displayKeepLeft === 0 && !root.activeFocusItem
            onActivated: root.handleEscape()
        }

        Flickable {
            id: railScroll
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.top: root.effFolded ? foldedSearchBtn.bottom : railHead.bottom
            anchors.topMargin: 8
            anchors.bottomMargin: 16
            topMargin: 0
            bottomMargin: 4
            contentHeight: railList.implicitHeight + 8
            onContentHeightChanged: Qt.callLater(root.revealInRail)
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentHeight > height
            readonly property real topFadeFrac: contentHeight > height + 4 && contentY > 2 ? Math.min(0.04, 18 / Math.max(1, height)) : 0.0
            readonly property real botFadeFrac: !atYEnd && contentHeight > height + 4 && (contentY + height) < (contentHeight - 8) ? Math.min(0.06, 26 / Math.max(1, height)) : 0.0
            layer.enabled: !S.DS.softwareBackend && !rail.clip && (topFadeFrac > 0.001 || botFadeFrac > 0.001)
            layer.smooth: true
            layer.effect: ShaderEffect {
                property real u_topFade: railScroll.topFadeFrac
                property real u_bottomFade: railScroll.botFadeFrac
                fragmentShader: Qt.resolvedUrl("modules/stratum/shaders/scroll_fade.frag.qsb")
            }

            Column {
                id: railList
                width: railScroll.width
                spacing: 0

                Repeater {
                    id: railRepeater
                    model: root.categories
                    Column {
                        id: catRow
                        required property var modelData
                        required property int index
                        readonly property bool isCurrent: root.current === index
                        readonly property bool opensCluster: root.query.length === 0
                            && (catRow.index === 0 || root.categories[catRow.index - 1].cluster !== catRow.modelData.cluster)
                        visible: root.query.trim().length === 0 || root.matches(catRow.modelData)
                        width: railList.width

                        Item {
                            visible: catRow.opensCluster && rail.expandT > 0.01
                            width: parent.width
                            height: Math.round((catRow.index === 0 ? 20 : 28) * rail.expandT)
                            clip: true
                            S.TText {
                                opacity: rail.labelAlpha
                                x: 22
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 4
                                text: root.clusterNames[catRow.modelData.cluster] ?? ""
                                role: "meta"
                                size: 13
                                wght: 500
                                ink: "meta"
                            }
                        }

                        S.TRailRow {
                            width: parent.width
                            implicitHeight: Math.round(31 * Math.max(1.0, S.DS.fontScale))
                            folded: root.effFolded
                            expandProgress: rail.expandT
                            text: catRow.modelData.name
                            badge: catRow.modelData.key === "network"
                                ? (root.railBadgesReady ? (Network.ethernet ? "Wired" : (Network.wifiEnabled ? ((() => { const s = Network.active?.ssid || Network.networkName || ""; return s.length > 0 ? (s.length <= 10 ? s : "Connected") : "On"; })()) : "Off")) : "")
                                : catRow.modelData.key === "bluetooth"
                                ? (root.railBadgesReady ? ((Bluetooth.defaultAdapter?.enabled ?? false) ? "On" : "Off") : "")
                                : catRow.modelData.key === "updates" ? root.updatesRailBadge
                                : catRow.modelData.key === "agents" ? root.agentsRailBadge : ""
                            icon: catRow.modelData.glyph
                            active: root.query.trim().length === 0 && catRow.isCurrent
                            onClicked: {
                                root.query = "";
                                root.current = catRow.index;
                            }
                        }
                    }
                }
            }
        }
    }

    // ── Display changes are kept only when asked. A scale, resolution or position is written to monitors.lua and
    // loaded at once; a mode the monitor or cable cannot carry leaves a blank screen with nothing to click, so the
    // old file waits in the runtime folder for 15 s and comes back unless Keep is pressed (the way other desktops
    // ask). It lives here and not on the Display page, so leaving the page does not lose the way back.
    property int displayKeepLeft: 0
    readonly property string displayBackupBase: 'b="${XDG_RUNTIME_DIR:-/tmp}/tacit-monitors"; '
    // factory-allow: ungated-repeating-timer — 15s display-mode safety revert must finish even if window hides
    Timer {
        interval: 1000
        repeat: true
        running: root.displayKeepLeft > 0
        onTriggered: {
            root.displayKeepLeft -= 1;
            if (root.displayKeepLeft === 0)
                root.restoreDisplay();
        }
    }
    function keepDisplay() {
        root.displayKeepLeft = 0;
        Quickshell.execDetached(["bash", "-c", root.displayBackupBase + 'rm -f "$b.previous" "$b.absent"']);
    }
    // the file as it was, or none when there was none (then Hyprland's own monitor lines apply again)
    function restoreDisplay() {
        root.displayKeepLeft = 0;
        Quickshell.execDetached(["bash", "-c", 'f="${XDG_CONFIG_HOME:-$HOME/.config}/hypr/monitors.lua"; ' + root.displayBackupBase
            + 'if [ -e "$b.previous" ]; then mkdir -p "$(dirname "$f")" && cp -f "$b.previous" "$f"; elif [ -e "$b.absent" ]; then rm -f "$f"; else exit 0; fi; '
            + 'rm -f "$b.previous" "$b.absent"; hyprctl reload >/dev/null']);
    }
    // Esc goes back, as the bar says
    Shortcut {
        sequence: "Escape"
        enabled: root.displayKeepLeft > 0
        onActivated: root.restoreDisplay()
    }
    S.MaterialSurface {
        z: 10
        visible: root.displayKeepLeft > 0
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 32
        width: keepRow.implicitWidth + 32
        height: 52
        role: 3
        radius: S.DS.rGroup
        fillColor: S.DS.bgElevated
        edgeColor: "transparent"
        Row {
            id: keepRow
            anchors.centerIn: parent
            spacing: 12
            S.TGlyph {
                anchors.verticalCenter: parent.verticalCenter
                text: "desktop_windows"
                size: 19
                ink: "accent"
            }
            S.TText {
                anchors.verticalCenter: parent.verticalCenter
                text: `Keep these display settings? Going back in ${root.displayKeepLeft} s`
                role: "row"
                size: 14.5
                wght: 450
                ink: "main"
            }
            S.TButton {
                anchors.verticalCenter: parent.verticalCenter
                text: "Go back"
                variant: "word"
                compact: true
                onClicked: root.restoreDisplay()
            }
            S.TButton {
                anchors.verticalCenter: parent.verticalCenter
                text: "Keep"
                variant: "primary"
                compact: true
                onClicked: root.keepDisplay()
            }
        }
    }

    // ── Stratum Plane 0 lifted reading sheet: exact shader sheet bounds (sheetT=32 Buttons, 20 Headband, 8 Off)
    Flickable {
        id: pageScroll
        x: rail.width
        y: S.DS.sheetTopInset
        width: parent.width - rail.width - S.DS.sheetInset
        height: parent.height - y - S.DS.sheetInset
        contentHeight: pageColumn.implicitHeight + 96
        bottomMargin: 16
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        readonly property real topFadeFrac: contentHeight > height + 4 && contentY > 2 ? Math.min(0.04, 22 / Math.max(1, height)) : 0.0
        readonly property real botFadeFrac: contentHeight > height + 4 && (contentY + height) < (contentHeight - 2) ? Math.min(0.07, 44 / Math.max(1, height)) : 0.0

        ColumnLayout {
            id: pageColumn
            focus: true
            transform: Translate { id: pageRise }
            Keys.onEscapePressed: root.handleEscape()
            x: Math.max(28, Math.floor((pageScroll.width - width) / 2))
            y: 28
            width: Math.min(620, pageScroll.width - 72)
            spacing: 0

            readonly property bool searching: root.query.trim().length > 0
            readonly property bool showHeader: pageColumn.searching || root.categories[root.current].key !== "about"
            readonly property var searchHits: {
                const q = root.query.trim().toLowerCase();
                if (!q) return [];
                return (SettingsCatalog.settingItems ?? []).filter(it =>
                    `${it.label} ${it.note} ${it.section} ${it.words}`.toLowerCase().includes(q)
                );
            }

            S.TText {
                visible: pageColumn.showHeader
                Layout.fillWidth: true
                text: pageColumn.searching ? `Results for “${root.query.trim()}”` : root.categories[root.current].name
                role: "display"
                size: 36
                wght: 310
                ink: "main"
            }
            S.TText {
                visible: pageColumn.showHeader
                Layout.fillWidth: true
                Layout.topMargin: 6
                text: pageColumn.searching
                    ? (pageColumn.searchHits.length > 0
                        ? `${pageColumn.searchHits.length} matching ${pageColumn.searchHits.length === 1 ? "setting" : "settings"}`
                        : "Try a shorter word like wallpaper, blur, sound, or touchpad.")
                    : root.categories[root.current].note
                role: "row"
                size: 14
                wght: 420
                ink: "meta"
                wrapMode: Text.Wrap
            }

            // Setting-level live search results with breadcrumb pills (Page › Section)
            Group {
                visible: pageColumn.searching && pageColumn.searchHits.length > 0
                Layout.topMargin: 20
                Repeater {
                    id: searchHitsRepeater
                    model: pageColumn.searchHits
                    SettingRow {
                        required property var modelData
                        required property int index
                        readonly property var cat: root.categories.find(c => c.key === modelData.page)
                        glyph: modelData.glyph || cat?.glyph || "tune"
                        label: modelData.label
                        description: modelData.note
                        selected: root.searchHitIndex === index
                        highlighted: root.searchHitIndex === index
                        onActivated: {
                            const key = modelData.page;
                            const sec = modelData.anchor || modelData.section;
                            root.query = "";
                            root.openPage(key, sec);
                        }
                        control: Row {
                            spacing: 6
                            S.TText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: `${cat?.name ?? modelData.page} › ${modelData.section}`
                                role: "meta"
                                size: 13
                                ink: "meta"
                            }
                            S.TGlyph {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "chevron_right"
                                size: 16
                                ink: "faint"
                            }
                        }
                    }
                }
            }

            S.TEmptyState {
                visible: pageColumn.searching && pageColumn.searchHits.length === 0
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: 48
                icon: "search"
                title: `Nothing matches “${root.query.trim()}”`
                message: "Clear the search to browse all settings."
                actionLabel: "Clear search"
                actionVariant: "subtle"
                onActionClicked: root.query = ""
            }

            S.TStratumBanner {
                Layout.fillWidth: true
                Layout.topMargin: 14
                inset: 0
                shown: !pageColumn.searching && root.desktopSilent
                tone: "accent"
                text: "The desktop isn't answering. Try again in a moment."
            }
            S.TStratumBanner {
                Layout.fillWidth: true
                Layout.topMargin: 10
                inset: 0
                shown: !pageColumn.searching && Config.fileBroken
                tone: "risk"
                text: Config.backupUsable
                    ? "Your settings file has an error. Restore puts back the last good copy."
                    : `Your settings file has an error and changes aren't saved: ${Config.filePath}`
                primaryLabel: Config.backupUsable ? "Restore" : ""
                onPrimaryClicked: Config.restoreBackup()
            }

            Loader {
                id: pageLoader
                visible: !pageColumn.searching
                Layout.fillWidth: true
                Layout.topMargin: 10
                enabled: !root.pageSettling
                readonly property var pageFiles: ({
                    look: "LookPage.qml",
                    desktop: "DesktopPage.qml",
                    bluetooth: "BluetoothPage.qml",
                    sound: "SoundPage.qml",
                    network: "NetworkPage.qml",
                    notch: "NotchPage.qml",
                    windows: "WindowsPage.qml",
                    notifications: "NotificationsPage.qml",
                    access: "AccessPage.qml",
                    updates: "UpdatesPage.qml",
                    palette: "PalettePage.qml",
                    time: "TimePage.qml",
                    account: "AccountPage.qml",
                    agents: "AccountsPage.qml",
                    display: "DisplayPage.qml",
                    lock: "LockPage.qml",
                    input: "InputPage.qml",
                    apps: "AppsPage.qml",
                    about: "AboutPage.qml",
                })
                readonly property string pageUrl: Qt.resolvedUrl("modules/settings/pages/" + (pageFiles[root.categories[root.current].key] ?? "SoonPage.qml"))
                function syncPage() {
                    setSource(pageUrl, {
                        root: root,
                        pageScroll: pageScroll,
                        pageColumn: pageColumn,
                        faceCopy: faceCopy,
                    });
                }
                Component.onCompleted: Qt.callLater(syncPage)
                onPageUrlChanged: syncPage()
            }
        }
    }

    // A sound device in plain words: "Built-in Audio Speaker playback" is Speakers, a bracketed
    // kind ("(echo cancelled)") goes to the second line, and the card's own device beside a tuned or
    // echo-cancelled one says what it lacks. Only beside one: where no such chain is set up (only the
    // Book4 Edge's package sets one up) the card's own device is all there is and lacks nothing.
    function soundName(d, alone) {
        let s = (d.description || d.nickname || d.name || "").replace(/^Built-in Audio\s+/i, "");
        let line = "";
        const m = /\s*\(([^)]+)\)\s*$/.exec(s);
        if (m) { line = m[1].charAt(0).toUpperCase() + m[1].slice(1); s = s.slice(0, m.index); }
        s = s.replace(/\s+(playback|capture)$/i, "");
        if (/^speakers?$/i.test(s)) s = "Speakers";
        else if (/^(internal )?microphones?$/i.test(s)) s = "Microphones";
        // the chain: another device of the same name, not the card's, with a kind of its own ("Speakers (tuned)")
        const chain = list => !alone && list.some(o => o !== d && !/^alsa_/.test(o.name ?? "")
            && root.soundName(o, true).label === s && root.soundName(o, true).line !== "");
        if (!line && /^alsa_output/.test(d.name ?? "") && s === "Speakers" && chain(Audio.outputDevices)) line = "Without tuning";
        if (!line && /^alsa_input/.test(d.name ?? "") && s === "Microphones" && chain(Audio.inputDevices)) line = "Without echo cancelling";
        return { label: s, line: line };
    }

    // The Lock page's times, read from hypridle.conf rather than written into this file: they were
    // literals that stayed "5 min" whatever the config said. A listener is told apart by what its
    // on-timeout runs.
    property var idleTimes: ({})
    // where notifications open, the pop-ups and the centre (Notifications); "top" and "bottom" are older files' words for
    // the right-hand corners
    readonly property var notificationCorners: [
        { value: "top_right", label: "Top right" }, { value: "top_center", label: "Top centre" },
        { value: "top_left", label: "Top left" }, { value: "bottom_right", label: "Bottom right" },
        { value: "bottom_center", label: "Bottom centre" }, { value: "bottom_left", label: "Bottom left" }
    ]
    readonly property string notificationCorner: Config.options.notifications.position === "top" ? "top_right"
        : Config.options.notifications.position === "bottom" ? "bottom_right" : Config.options.notifications.position
    // a few durations in minutes as choices, plus the current one when the config holds another
    function minuteOptions(list, now) {
        return (list.includes(now) ? list : [...list, now].sort((x, y) => x - y)).map(m => ({ value: m, label: root.durationText(m * 60) }));
    }
    function durationText(secs) {
        return secs < 60 ? `${secs} s` : secs < 3600 ? `${Math.round(secs / 60)} min` : `${+(secs / 3600).toFixed(1)} h`;
    }
    // the offered times, plus the current one when the file holds a value not among them; never: Never (0) after them,
    // which turns the listener off (setIdleTime)
    function idleOptions(kind, times, never = false) {
        const cur = root.idleTimes[kind];
        const all = cur !== undefined && cur !== 0 && !times.includes(cur) ? [...times, cur].sort((a, b) => a - b) : times;
        return all.map(t => ({ value: t, label: root.durationText(t) })).concat(never || cur === 0 ? [{ value: 0, label: "Never" }] : []);
    }
    function idleKind(run) {
        return /suspend|hibernate/.test(run) ? "sleep" : /dpms/.test(run) ? "screen" : /lock/.test(run) ? "lock" : "";
    }
    // The first line of the copy Settings makes: at each login the rest of a copy so marked is brought up to the packaged
    // file, the times kept (scripts/hyprland/hypridle_refresh.py, its MARK), so a later fix to that file still reaches it
    readonly property string idleMark: "# Made by Settings > Lock & sleep from Tacit's hypridle.conf, with your times: the rest is Tacit's again at each login. Delete this line to keep edits of your own."
    readonly property string defaultIdleTemplate: [
        "$lock_cmd = qs -p $TACIT_SHELL ipc call lock activate || pidof hyprlock || hyprlock",
        "$suspend_cmd = systemctl suspend || loginctl suspend",
        "",
        "general {",
        "    lock_cmd = $lock_cmd",
        "    before_sleep_cmd = loginctl lock-session",
        "    after_sleep_cmd = hyprctl dispatch 'hl.dsp.dpms({ action = \"on\" })' ; qs -p $TACIT_SHELL ipc call lock focus ; (setsid $TACIT_SHELL/scripts/network/wifi-after-sleep.sh > /dev/null 2>&1 &)",
        "    inhibit_sleep = 3",
        "}",
        "",
        "listener {",
        "    timeout = 300",
        "    on-timeout = $lock_cmd",
        "}",
        "",
        "listener {",
        "    timeout = 600",
        "    on-timeout = hyprctl dispatch 'hl.dsp.dpms({ action = \"off\" })'",
        "    on-resume = hyprctl dispatch 'hl.dsp.dpms({ action = \"on\" })'",
        "}",
        "",
        "listener {",
        "    timeout = 900",
        "    on-timeout = $suspend_cmd",
        "}"
    ].join("\n")
    // Rewrites one listener's timeout line and nothing else, comments and commands kept, then
    // restarts hypridle, which reads its config only when it starts. Never (0) turns the listener off instead: each of
    // its lines behind "#off ", which hypridle reads as a comment and hypridle_refresh.py keeps so at login (its OFF);
    // a time turns it on again.
    function setIdleTime(kind, secs) {
        // a fresh install has only the packaged file: the edited copy becomes the user's own, which hypridle reads first
        const own = idleFile.text().trim() !== "";
        const sourceText = own ? idleFile.text() : (idlePackaged.text().trim() !== "" ? idlePackaged.text() : (root.defaultIdleTemplate ?? ""));
        const lines = sourceText.split("\n");
        let inBlock = false, at = -1, run = "", start = -1;
        for (let i = 0; i < lines.length; i++) {
            const l = lines[i].replace(/^#off /, "");
            if (/^\s*listener\s*\{/.test(l)) {
                inBlock = true;
                at = -1;
                run = "";
                start = i;
                continue;
            }
            if (!inBlock)
                continue;
            if (/^\s*timeout\s*=/.test(l))
                at = i;
            const m = l.match(/^\s*on-timeout\s*=\s*(.*)$/);
            if (m)
                run = m[1];
            if (/^\s*\}/.test(l)) {
                inBlock = false;
                if (root.idleKind(run) !== kind || at < 0)
                    continue;
                for (let j = start; j <= i; j++)
                    lines[j] = (secs > 0 ? "" : "#off ") + lines[j].replace(/^#off /, "");
                if (secs > 0)
                    lines[at] = `${lines[at].match(/^\s*/)[0]}timeout = ${secs}`;
                const restart = "if systemctl --user -q is-active hypridle; then systemctl --user restart hypridle; else pkill -x hypridle; hyprctl dispatch 'hl.dsp.exec_cmd(\"hypridle\")'; fi";
                root.idleTimes = Object.assign({}, root.idleTimes, { [kind]: secs });
                if (own) {
                    // the write is asynchronous: idleFile's onSaved restarts hypridle once the new timeout is in the file
                    idleFile.setText(lines.join("\n"));
                } else {
                    Quickshell.execDetached(["bash", "-c", 'mkdir -p "$(dirname "$1")" && printf "%s" "$2" > "$1" && ' + restart, "_", FileUtils.trimFileProtocol(`${Directories.config}/hypr/hypridle.conf`), [root.idleMark, ...lines].join("\n")]);
                    idleReload.restart();
                }
                return;
            }
        }
    }
    // each listener's time; 0 for one Never turned off (its lines behind "#off "). split gives the "#off " it found, and
    // for a listener without one Qt's JavaScript gives "" (node gives undefined), so only a found one counts.
    function parseIdle(text) {
        const t = {};
        const parts = text.split(/^(#off )?\s*listener\s*\{/m);
        for (let i = 1; i + 1 < parts.length; i += 2) {
            const block = parts[i + 1].replace(/^#off /gm, "");
            const secs = parseInt((block.match(/^\s*timeout\s*=\s*(\d+)/m) ?? [])[1]);
            const run = (block.match(/^\s*on-timeout\s*=\s*(.*)$/m) ?? [])[1] ?? "";
            const kind = root.idleKind(run);
            if (kind && !isNaN(secs) && !(kind in t)) t[kind] = parts[i] ? 0 : secs;
        }
        return t;
    }
    // Resolve hypridle.conf from ~/.config/hypr/hypridle.conf -> $XDG_CONFIG_DIRS -> bundled shellPath -> /usr/share/tacit/xdg/hypr/hypridle.conf
    readonly property var idleTemplateCandidates: {
        const out = [];
        const xdgDirs = (Quickshell.env("XDG_CONFIG_DIRS") ?? "").split(":").filter(d => d.trim().length > 0);
        for (const d of xdgDirs)
            out.push(`${d.replace(/\/+$/, "")}/hypr/hypridle.conf`);
        const bundled = FileUtils.trimFileProtocol(Quickshell.shellPath("session/xdg/hypr/hypridle.conf"));
        if (bundled && !out.includes(bundled))
            out.push(bundled);
        if (!out.includes("/usr/share/tacit/xdg/hypr/hypridle.conf"))
            out.push("/usr/share/tacit/xdg/hypr/hypridle.conf");
        return out;
    }
    property int idleTemplateIndex: 0
    readonly property string idleTemplatePath: root.idleTemplateCandidates[root.idleTemplateIndex] ?? ""
    FileView {
        id: idlePackaged
        path: root.lockFilesReady ? root.idleTemplatePath : ""
        printErrors: false
        onLoaded: {
            if (idleFile.text().trim() === "")
                root.idleTimes = root.parseIdle(idlePackaged.text());
        }
        onLoadFailed: {
            if (root.idleTemplateIndex + 1 < root.idleTemplateCandidates.length)
                root.idleTemplateIndex += 1;
            else if (idleFile.text().trim() === "" && Object.keys(root.idleTimes).length === 0)
                root.idleTimes = root.parseIdle(root.defaultIdleTemplate);
        }
    }
    // the user's copy was just created: read it, so the next change edits it and not the packaged one again
    Timer {
        id: idleReload
        interval: 400
        onTriggered: idleFile.reload()
    }
    FileView {
        id: idleFile
        path: root.lockFilesReady ? FileUtils.trimFileProtocol(`${Directories.config}/hypr/hypridle.conf`) : ""
        watchChanges: root.lockFilesReady
        printErrors: false
        onFileChanged: idleFile.reload()
        // the write is asynchronous: hypridle is restarted once the new timeout is in the file
        onSaved: Quickshell.execDetached(["bash", "-c", "if systemctl --user -q is-active hypridle; then systemctl --user restart hypridle; else pkill -x hypridle; hyprctl dispatch 'hl.dsp.exec_cmd(\"hypridle\")'; fi"]);
        onLoaded: {
            const txt = idleFile.text();
            if (txt.trim() !== "")
                root.idleTimes = root.parseIdle(txt);
            else if (idlePackaged.text().trim() !== "")
                root.idleTimes = root.parseIdle(idlePackaged.text());
            else
                root.idleTimes = root.parseIdle(root.defaultIdleTemplate);
        }
        onLoadFailed: {
            if (Object.keys(root.idleTimes).length === 0) {
                const tmpl = idlePackaged.text().trim() !== "" ? idlePackaged.text() : root.defaultIdleTemplate;
                root.idleTimes = root.parseIdle(tmpl);
            }
        }
    }

    // The battery, read from UPower here for its level and health, chosen the way the shell's Battery
    // service chooses it (services/Battery.qml). Its times are the shell's Battery's, asked of the shell, as
    // the notch shows them: that service's copy in this process starts with no samples each time Settings
    // opens, and had none for four minutes. Undefined until the shell answers; null when it does not, and
    // then UPower's own, as 1.2.14 showed them.
    readonly property var batteryDevice: root.powerReady
        ? (UPower.devices.values.find(d => d.isLaptopBattery && (d.nativePath ?? "").includes("book4-ec")) ?? UPower.displayDevice)
        : null
    readonly property bool hasBattery: root.batteryDevice?.isLaptopBattery ?? false
    property var shellBattery: undefined
    function askBattery() {
        root.callShell(["battery", "times"], () => root.shellBattery = null, out => {
            try {
                root.shellBattery = JSON.parse(out);
            } catch (e) {
                root.shellBattery = null;
            }
        });
    }
    function batteryTime(secs) {
        const t = Math.round(secs / 60), h = Math.floor(t / 60), m = t % 60;
        return h > 0 ? `${h} h ${m} min` : `${m} min`;
    }
    // "7:5" or "19.30" to "07:05" / "19:30"; null when it is not a time of day
    function clockTime(text) {
        const m = String(text).trim().match(/^(\d{1,2})[:.](\d{2})$/);
        if (!m || +m[1] > 23 || +m[2] > 59)
            return null;
        return `${m[1].padStart(2, "0")}:${m[2]}`;
    }

    // Startup apps are {cmd, workspace, delay}; scripts/hyprland/autostart.py runs them at login.
    readonly property var appEntries: root.appsEntriesReady
        ? Array.from(DesktopEntries.applications.values).filter(e => !e.noDisplay).sort((a, b) => a.name.localeCompare(b.name))
        : []
    readonly property var appOptions: root.appEntries.map(e => ({ value: e.id, label: e.name }))
    function plainExec(entry) {
        return (entry?.execString ?? "").replace(/\s*%[fFuUdDnNickvm]/g, "").trim();
    }
    function appName(cmd) {
        const e = root.appEntries.find(x => root.plainExec(x) === cmd);
        return e ? e.name : (cmd.split(" ")[0].split("/").pop() || cmd);
    }
    function startupList() {
        return Config.options.hyprland.autostartApps.apps.map(o => ({ cmd: o.cmd, workspace: o.workspace ?? 1, delay: o.delay ?? 0 }));
    }
    function addStartup(id) {
        const e = root.appEntries.find(x => x.id === id);
        if (!e)
            return;
        Config.options.hyprland.autostartApps.apps = [...root.startupList(), { cmd: root.plainExec(e), workspace: 1, delay: 0 }];
    }
    function setStartup(index, workspace) {
        const list = root.startupList();
        list[index].workspace = workspace;
        Config.options.hyprland.autostartApps.apps = list;
    }
    function removeStartup(index) {
        Config.options.hyprland.autostartApps.apps = root.startupList().filter((o, i) => i !== index);
    }

    // Dictation: Flow's words (~/.config/flow/words.txt, one per line, # for comments kept as they
    // are) and the key bound to quickshell:flowHold.
    // Flow is not packaged (session/flow/README.md): without flowd's user service the Dictation group, a word list and a
    // key for a dictation that is not there, is hidden. Unknown is installed, as Dictation.qml has it.
    property bool flowInstalled: false
    Process {
        id: flowCheckProc
        running: false
        command: ["systemctl", "--user", "show", "-P", "LoadState", "flowd.service"]
        stdout: StdioCollector { onStreamFinished: root.flowInstalled = text.trim() !== "not-found" }
    }
    readonly property string flowWordsPath: FileUtils.trimFileProtocol(`${Directories.config}/flow/words.txt`)
    property var flowWords: []
    property string flowWordsHeader: ""
    FileView {
        id: flowWordsFile
        path: root.inputFilesReady ? root.flowWordsPath : ""
        printErrors: false
        watchChanges: root.inputFilesReady
        onFileChanged: flowWordsFile.reload()
        onLoaded: {
            const lines = flowWordsFile.text().split("\n");
            root.flowWordsHeader = lines.filter(l => l.trim().startsWith("#")).join("\n");
            root.flowWords = lines.map(l => l.trim()).filter(l => l.length > 0 && !l.startsWith("#"));
        }
        // the list on show is the saved one: it takes the new words only once they are written
        onSaved: root.flowWords = root.flowWordsPending
    }
    // FileView does not create missing folders, so make the flow folder first and write when mkdir is done.
    property var flowWordsPending: []
    Process {
        id: flowDirMaker
        command: ["mkdir", "-p", FileUtils.trimFileProtocol(`${Directories.config}/flow`)]
        onExited: {
            const head = root.flowWordsHeader.length > 0 ? root.flowWordsHeader : "# One term per line: Flow spells these exactly.";
            flowWordsFile.setText(`${head}\n${root.flowWordsPending.join("\n")}\n`);
        }
    }
    function setFlowWords(words) {
        root.flowWordsPending = words;
        flowDirMaker.running = false;
        flowDirMaker.running = true;
    }
    // The key: Tacit's binds (session/hypr/tacit/keybinds.lua, in the flow submap too) are on TACIT_FLOW_KEY where
    // Settings' block in custom/variables.lua sets it, else on the Copilot key. A copy appended to custom/keybinds.lua
    // before they were packaged binds a key of its own, so where there is one it goes along to the same key.
    readonly property string flowDefaultKey: "SUPER + SHIFT + F23"
    property string flowKeyChosen: ""
    property string flowKeyOld: ""
    readonly property string flowKey: root.flowKeyChosen || root.flowKeyOld || root.flowDefaultKey
    readonly property var flowKeyOptions: {
        const known = [
            { value: "SUPER + SHIFT + F23", label: "Copilot key (tap)" },
            { value: "SUPER + SHIFT + D", label: "Super + Shift + D" },
            { value: "SUPER + ALT + D", label: "Super + Alt + D" }
        ];
        return known.some(k => k.value === root.flowKey) || root.flowKey.length === 0 ? known
            : [...known, { value: root.flowKey, label: root.flowKey }];
    }
    FileView {
        id: customKeybinds
        path: root.inputFilesReady ? FileUtils.trimFileProtocol(`${Directories.config}/hypr/custom/keybinds.lua`) : ""
        printErrors: false
        watchChanges: root.inputFilesReady
        onFileChanged: customKeybinds.reload()
        // the write is asynchronous: Hyprland reloads once the new key is in the file
        onSaved: Quickshell.execDetached(["hyprctl", "reload"])
        onLoaded: {
            const m = customKeybinds.text().match(/hl\.bind\("([^"]+)", hl\.dsp\.global\("quickshell:flowHold"\)/);
            root.flowKeyOld = m ? m[1] : "";
        }
    }
    FileView {
        id: customVariables
        path: root.inputFilesReady ? FileUtils.trimFileProtocol(`${Directories.config}/hypr/custom/variables.lua`) : ""
        printErrors: false
        watchChanges: root.inputFilesReady
        onFileChanged: customVariables.reload()
        onLoaded: root.flowKeyChosen = customVariables.text().match(/^TACIT_FLOW_KEY = "([^"]+)"$/m)?.[1] ?? ""
        onLoadFailed: root.flowKeyChosen = ""
    }
    function setFlowKey(key) {
        if (root.flowKeyOld.length > 0 && root.flowKeyOld !== key) {
            customKeybinds.setText(customKeybinds.text().split(`hl.bind("${root.flowKeyOld}", hl.dsp.global("quickshell:flowHold")`)
                .join(`hl.bind("${key}", hl.dsp.global("quickshell:flowHold")`));
            root.flowKeyOld = key;
        }
        // the Copilot key is Tacit's own: no block
        root.flowKeyChosen = key === root.flowDefaultKey ? "" : key;
        Quickshell.execDetached(["bash", "-c", 'python3 "$@" && hyprctl reload >/dev/null', "_", `${Directories.scriptPath}/settings/managed_block.py`,
            FileUtils.trimFileProtocol(`${Directories.config}/hypr/custom/variables.lua`), "flowkey"].concat(root.flowKeyChosen ? [`TACIT_FLOW_KEY = "${key}"`] : []));
    }

    // Files and folders are picked in Tacit's own Files (Pinax), the pick mode Praxis attaches
    // with (services/Files.qml pick): a Files window with a Choose bar, whose choice comes back
    // through `settingsApp picked`. The callback gets the first path; Cancel calls nothing.
    // A folder is `pickdir`: Choose with nothing selected takes the folder the window shows, where
    // `pick` waits for a file to be selected and would hand back a picture for a wallpaper folder.
    readonly property string selfPath: FileUtils.trimFileProtocol(Quickshell.shellPath("tacit-settings.qml"))
    property var pickDone: null
    property bool pickImages: false
    function startPick(folder, label, images, dir, done) {
        root.pickDone = done;
        root.pickImages = images;
        // unanswered, no Files window comes, so nothing waits for its pick
        root.callShell(["files", dir ? "pickdir" : "pick", folder || Quickshell.env("HOME"), root.selfPath, "settingsApp", label],
            () => { if (root.pickDone === done) root.pickDone = null; });
    }
    function pickFile(label, folder, done, imagesOnly) {
        root.startPick(folder, label, imagesOnly !== false, false, done);
    }
    function pickFolder(label, folder, done) {
        root.startPick(folder, `${label} · select it, then Choose`, false, true, done);
    }
    // A pick's callback runs long after it was made, so it must not reach for a page's ids: a page is
    // built only while it is shown, and the wallpaper tile's callback calls this, not the page
    function applyWallpaper(path) {
        root.callShell(["wallpapers", "apply", path]);
    }

    // What the desktop itself carries out (a wallpaper, a file pick, Do not disturb, brightness, night light) is asked of
    // the shell with `qs ipc call`, which goes unanswered while the shell reloads or after it stopped. qs exits 255 when
    // no shell runs, but 0 with the shell's refusal ("Not ready to accept queries yet." while it reloads, "Target not
    // found."), printed on stdout as all its words are (Quickshell 0.3.2's LogManager), and waits for good on a shell
    // that hangs. Each call is read: one not answered in 5 s, or refused, puts its setting back (failed) and the top of
    // the page says so, until a call goes through or another page opens. A call that asks the shell something
    // (answered, given what it printed) is no setting: it leaves the line as it is.
    property bool desktopSilent: false
    function shellAnswered(code, said, asking) {
        // qs's own words for a call the shell did not take (Quickshell's src/io/ipccomm.cpp and src/ipc/ipc.cpp)
        const refused = ["Target not found", "Function not found", "Not ready to accept queries", "Unable to parse argument",
            "arguments provided", "invalid IPC response", "Socket Error"];
        const ok = code === 0 && !refused.some(w => said.includes(w));
        if (!asking)
            root.desktopSilent = !ok;
        return ok;
    }
    Component {
        id: shellCall
        Process {
            id: call
            property var failed: null
            property var answered: null
            stdout: StdioCollector { id: callOut }
            stderr: StdioCollector { id: callErr }
            // a call killed for taking too long crashed: its code says nothing
            onExited: (code, status) => {
                if (!root.shellAnswered(status === 0 ? code : -1, callOut.text + callErr.text, call.answered !== null)) {
                    if (call.failed)
                        call.failed();
                } else if (call.answered) {
                    call.answered(callOut.text);
                }
                call.destroy();
            }
            readonly property Timer patience: Timer { interval: 5000; running: true; onTriggered: call.running = false }
        }
    }
    function callShell(args, failed, answered) {
        const call = shellCall.createObject(root, { command: ["qs", "-p", Directories.shellFile, "ipc", "call"].concat(args),
            failed: failed ?? null, answered: answered ?? null });
        call.running = true;
    }
    // the list arrives as JSON text, as one path, or already unwrapped (claude.qml's picked)
    function receivePick(json) {
        let paths;
        try {
            paths = JSON.parse(json);
        } catch (e) {
            paths = json;
        }
        if (typeof paths === "string")
            paths = paths.split("\n");
        const path = (paths ?? []).map(p => String(p).trim()).find(p => p.length > 0
            && (!root.pickImages || /\.(png|jpe?g|webp|avif|gif|bmp)$/i.test(p)));
        const done = root.pickDone;
        root.pickDone = null;
        if (path && done)
            done(path);
    }

    // xkb's own list of layouts and Mac variants, code and name, for the keyboard page
    property var xkbLayouts: []
    property var xkbMacLayouts: ["ara", "at", "de", "dk", "fi", "fr", "gb", "is", "it", "jp", "nl", "no", "pt", "ru", "se", "us"]
    function macVariantFor(layoutCsv) {
        const codes = String(layoutCsv ?? "").split(",").map(s => s.trim()).filter(s => s.length > 0);
        const supported = root.xkbMacLayouts ?? [];
        const vars = codes.map(c => supported.includes(c) ? "mac" : "");
        return vars.some(v => v.length > 0) ? vars.join(",") : "";
    }
    FileView {
        id: xkbRules
        path: root.inputFilesReady ? "/usr/share/X11/xkb/rules/base.lst" : ""
        printErrors: false
        onLoaded: {
            const out = [];
            const macs = [];
            let section = "";
            for (const l of xkbRules.text().split("\n")) {
                if (l.startsWith("!")) {
                    section = l.trim();
                    continue;
                }
                if (section === "! layout") {
                    const m = l.match(/^\s+(\S+)\s+(.+)$/);
                    if (m)
                        out.push({ value: m[1], label: m[2].trim() });
                } else if (section === "! variant") {
                    const mv = l.match(/^\s+mac\s+([^:\s]+):/);
                    if (mv && !macs.includes(mv[1]))
                        macs.push(mv[1]);
                }
            }
            root.xkbLayouts = out.sort((a, b) => a.label.localeCompare(b.label));
            if (macs.length > 0)
                root.xkbMacLayouts = macs;
        }
    }
    // Layouts that cannot type Latin letters (a Wi-Fi name, the password at the lock), as Setup has them (setupd.py's
    // NON_LATIN): Setup puts US before one, with Alt + Shift to switch, and so does the keyboard page
    readonly property var nonLatinLayouts: ["af", "am", "ara", "bd", "bg", "bt", "by", "eg", "et", "ge", "gr", "il", "in", "iq", "ir",
        "kg", "kh", "kz", "la", "lk", "ma", "mk", "mm", "mn", "mv", "my", "np", "pk", "rs", "ru", "sy", "th", "tj", "ua", "uz"]
    // the layout typed in, of the ones Hyprland has: the second of Setup's US + non-Latin pair, else the first
    function typedLayout(codes) {
        return codes.length > 1 && codes[0] === "us" && root.nonLatinLayouts.includes(codes[1]) ? codes[1] : codes[0];
    }
    // The layouts once that one is replaced by the one picked, the ones after it kept: { layout, options }. A non-Latin
    // pick comes after US with Alt + Shift to switch (options), or a Latin password could not be typed at the lock.
    function pickLayout(codes, value) {
        const rest = codes.slice(root.typedLayout(codes) === codes[0] ? 1 : 2).filter(c => c !== value);
        if (!root.nonLatinLayouts.includes(value))
            return { layout: [value, ...rest].join(","), options: "" };
        return { layout: ["us", value, ...rest.filter(c => c !== "us")].join(","), options: "grp:alt_shift_toggle" };
    }

    // Pairs asked for on the Bluetooth page, by address. Held here, not on the row: the row leaves
    // the Nearby list the moment the device bonds, before it could trust and connect it.
    property var pendingPairs: []
    // when each was asked, in ms: a row that is gone before its own 15 s timer fires (the page closed, the device
    // left the scan) leaves its pair here, which would read "Pairing…" for ever and trust the device on a later pair
    property var pairAsked: ({})
    Timer {
        interval: 5000
        running: root.pendingPairs.length > 0 && root.visible
        repeat: true
        onTriggered: root.pendingPairs = root.pendingPairs.filter(a => Date.now() - (root.pairAsked[a] ?? 0) < 20000)
    }
    Variants {
        model: root.pendingPairs.length > 0 ? Bluetooth.devices.values : []
        Connections {
            required property var modelData
            target: modelData
            function onPairedChanged() {
                if (!modelData.paired || !root.pendingPairs.includes(modelData.address))
                    return;
                root.pendingPairs = root.pendingPairs.filter(a => a !== modelData.address);
                modelData.trusted = true;
                modelData.connect();
            }
        }
    }

    // Opening a given page from outside: scripts/settings/open.sh calls this for every way into
    // Settings (the keys, the control panel, the palette), so they land where the thing is.
    IpcHandler {
        target: "settingsApp"
        function page(key: string): void {
            root.showPage(key);
            root.raise();
            root.requestActivate();
        }
        function close(): void {
            root.close();
        }
        // Files' pick mode answers here
        function picked(json: string): void {
            root.receivePick(json);
        }
    }
    // "de_DE" as its speakers write it: "Deutsch (Deutschland)"; the code when Qt has no name
    function languageName(code) {
        const l = Qt.locale(code);
        if (l.name === "C" || !l.nativeLanguageName)
            return code;
        return l.nativeTerritoryName ? `${l.nativeLanguageName} (${l.nativeTerritoryName})` : l.nativeLanguageName;
    }
    function stepPage(by) {
        const shown = root.categories.map((c, i) => i).filter(i => root.matches(root.categories[i]));
        const at = shown.indexOf(root.current);
        const next = shown[Math.max(0, Math.min(shown.length - 1, at + by))];
        if (next !== undefined)
            root.current = next;
    }
    // Tab moves through the page's rows; the page scrolls to keep the focused one in view.
    // Never jump pageScroll.contentY when focus is restored by window activation / mouseover
    // focus switching or pointer clicks — only on genuine keyboard Tab / Backtab navigation.
    property bool hadFocusItem: false
    property double lastWindowActiveMs: 0
    onActiveChanged: {
        if (root.active)
            root.lastWindowActiveMs = Date.now();
    }
    onActiveFocusItemChanged: {
        const item = root.activeFocusItem;
        const returning = !root.hadFocusItem;
        root.hadFocusItem = item !== null;
        if (!item || !root.active)
            return;
        if (Date.now() - root.lastWindowActiveMs < 250)
            return;
        if (!returning && Date.now() - S.DS.lastPointerMs > 120)
            S.DS.markKeyboard();
        if (returning || !pageColumn || item === pageColumn || !root.isInside(item, pageColumn))
            return;
        // QQuickItem has no focusReason property in Qt 6; use Stratum's keyboard-nav detector instead.
        if (!S.DS.keyboardNavActive)
            return;
        const y = item.mapToItem(pageColumn, 0, 0).y + pageColumn.y;
        if (y < pageScroll.contentY + 20)
            pageScroll.contentY = Math.max(0, y - 40);
        else if (y + item.height > pageScroll.contentY + pageScroll.height - 20)
            pageScroll.contentY = Math.max(0, Math.min(Math.max(0, pageScroll.contentHeight - pageScroll.height), y + item.height - pageScroll.height + 40));
    }
    function isInside(item, ancestor) {
        for (let p = item; p; p = p.parent)
            if (p === ancestor)
                return true;
        return false;
    }
    // A page, or a place on it after a colon ("accounts:keys:openai"): the Accounts page scrolls to
    // that row, opens what it names and washes it once.
    property string pageAnchor: ""
    signal anchorAsked(string anchor)
    signal anchorArrived(string anchor)
    function showPage(key) {
        // a page's key, or the old panel's name for it, in any case ("Network" from a script written for the old panel)
        const parts = (key ?? "").split(":");
        let head = SettingsApp.keyFor(parts[0]);
        let anchor = parts.slice(1).join(":");
        // Backward compatibility: "about:updates" now lands directly on the dedicated Software updates page
        if (head === "about" && parts[1] === "updates") {
            head = "updates";
            anchor = parts.slice(2).join(":");
        }
        const i = root.categories.findIndex(c => c.key === head);
        if (i < 0)
            return;
        root.pageAnchor = anchor;
        root.current = i;
        if (root.pageAnchor.length > 0)
            root.anchorAsked(root.pageAnchor);
    }

    // Passive read of updates.json so the rail badge never spawns a process or instantiates Updates on startup.
    property var updatesSaved: null
    property string updatesLiveBadge: ""
    property string updatesLiveSummary: ""
    FileView {
        id: updatesStateFile
        path: `${Directories.userStateDir}/updates.json`
        watchChanges: true
        printErrors: false
        onFileChanged: updatesStateFile.reload()
        onLoaded: {
            try {
                root.updatesSaved = JSON.parse(updatesStateFile.text());
            } catch (e) {
                root.updatesSaved = null;
            }
        }
        onLoadFailed: root.updatesSaved = null
    }
    readonly property string updatesRailBadge: {
        if (root.updatesLiveBadge.length > 0)
            return root.updatesLiveBadge;
        const u = root.updatesSaved;
        if (!u || typeof u !== "object")
            return "";
        if (u.ready === true)
            return "Ready";
        if ((u.count ?? 0) > 0)
            return "Ready";
        return "";
    }

    // What agent-host last wrote about the agents' accounts (accounts.json, which holds no secret):
    // the rail's line, and the Accounts page's rows while the host does not answer. A watched file,
    // so the rail runs no command to say it.
    property var accountsSaved: null
    FileView {
        id: accountsFile
        path: FileUtils.trimFileProtocol(`${Directories.config}/agent-host/accounts.json`)
        watchChanges: true
        printErrors: false
        onFileChanged: accountsFile.reload()
        onLoaded: {
            try {
                root.accountsSaved = JSON.parse(accountsFile.text());
            } catch (e) {
                root.accountsSaved = null;
            }
        }
        onLoadFailed: root.accountsSaved = null
    }
    readonly property var agentNames: ({ claude: "Claude Code", codex: "Codex", antigravity: "Antigravity", pi: "pi", opencode: "opencode" })
    // what an agent's default account needs before it can start a session, or ""
    function agentNeed(agent, step) {
        const name = root.agentNames[agent] ?? agent;
        switch (step) {
        case "notInstalled": return `${name} is not installed`;
        case "needsNode": return `${name} needs one more install first`;
        case "installing": return `Installing ${name}`;
        case "signedOut": return agent === "pi" || agent === "opencode" ? `${name} needs a provider` : `${name} needs a sign-in`;
        case "noProvider": return `${name} needs a provider connected here`;
        case "expired": return `${name} needs to sign in again`;
        case "noKey": return `${name} needs a key`;
        case "keyRefused": return `${name}'s key was refused`;
        case "signingIn": return `${name} is signing in`;
        }
        return "";
    }
    // Synthesize built-in personal accounts present in status map even when absent from accounts[]
    function savedAgentAccounts(f, agent) {
        const list = Array.isArray(f?.accounts) ? f.accounts.filter(a => a.agent === agent) : [];
        const pid = `${agent}-personal`;
        if (f?.status && f.status[pid] && !list.some(a => a.id === pid)) {
            return [{ id: pid, agent: agent, label: "Personal", home: "" }].concat(list);
        }
        return list;
    }
    // "3 ready", or the first thing an agent needs
    readonly property string accountsLine: {
        const f = root.accountsSaved;
        if (!f || (!Array.isArray(f.accounts) && !f.status))
            return "";
        let ready = 0;
        let need = "";
        for (const agent of ["claude", "codex", "antigravity", "pi", "opencode"]) {
            const own = root.savedAgentAccounts(f, agent);
            if (!own.length)
                continue;
            const id = f.default?.[agent] ?? (own.find(a => !(a.home ?? "").includes("/agent-host/accounts/")) ?? own[0]).id;
            const state = f.status?.[id]?.state ?? "";
            if (state === "ready")
                ready++;
            else if (!need)
                need = root.agentNeed(agent, state);
        }
        return ready > 0 ? `${ready} ready` : need;
    }
    // Concise badge for the 228px left rail (never spills full sentences over the AI agents label/glyph)
    readonly property string agentsRailBadge: {
        const f = root.accountsSaved;
        if (!f || (!Array.isArray(f.accounts) && !f.status))
            return "";
        let ready = 0;
        let needState = "";
        for (const agent of ["claude", "codex", "antigravity", "pi", "opencode"]) {
            const own = root.savedAgentAccounts(f, agent);
            if (!own.length)
                continue;
            const id = f.default?.[agent] ?? (own.find(a => !(a.home ?? "").includes("/agent-host/accounts/")) ?? own[0]).id;
            const state = f.status?.[id]?.state ?? "";
            if (state === "ready")
                ready++;
            else if (!needState && state)
                needState = state;
        }
        if (ready > 0)
            return `${ready} ready`;
        switch (needState) {
        case "signedOut":
        case "expired": return "Sign in";
        case "noProvider":
        case "noKey": return "Setup";
        case "keyRefused": return "Key";
        case "signingIn": return "Signing in";
        }
        return "";
    }

}
