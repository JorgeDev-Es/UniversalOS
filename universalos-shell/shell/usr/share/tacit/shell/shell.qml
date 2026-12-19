//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
// Tacit.Kit, Tacit.Sand and Tacit.Edit are in /usr/lib/qt6/qml on an install (Qt finds them there); a copy built here
// (the kit linked to tacit-kit, the sand built by native/sand/build.sh) is installed in ~/.local/lib/qml, which the
// launchers (qs-supervise, tacit-app, the session) put on QML_IMPORT_PATH
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000
// Remove two slashes below and adjust the value to change the UI scale
////@ pragma Env QT_SCALE_FACTOR=1
import "modules/common"
import "modules/common/functions"
import "services"
import "panelFamilies"
import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Services.SystemTray

ShellRoot {
    id: root

    ReloadPopup {}

    // pacman changing the shell's own files: no reload at each one, one once they are all in (ShellUpdate)
    Binding { target: Quickshell; property: "watchFiles"; value: !ShellUpdate.holding }

    // Tacit draws no tray, but Discord, Steam and the like register a tray icon only when some
    // process owns org.kde.StatusNotifierWatcher. Quickshell creates it in the process that first
    // uses SystemTray; a binding on the root is evaluated when the shell starts, so this
    // process always does (Activity reads the items as a host).
    readonly property var trayHost: SystemTray.items

    Process {
        id: autostartProc
        command: ["python3", `${Directories.scriptPath}/hyprland/autostart.py`]
    }

    Connections {
        target: Config
        function onReadyChanged() {
            if (!Config.ready) return

            if (WM.compositor === "niri") {
                Config.options.background.lockWall = ""
                Config.options.overview.enable = false
            }

            if (Config.options.hyprland.autostartApps.enable &&
                Config.options.hyprland.autostartApps.apps.length > 0) {
                autostartProc.running = true
            }

            Quickshell.execDetached(["bash", Quickshell.shellPath("scripts/colors/glass-look.sh"), "--start"])
        }
    }

    // Settings > Appearance's See-through to Hyprland and the terminals (scripts/colors/glass-look.sh) whenever it
    // changes, by Settings, a preset or config.json by hand: Solid left the browsers, the terminals and windows not in
    // use see-through, and a look reached the terminals only with the next wallpaper (Discord, OYINOS, 2026-11-22). Once
    // config.json is written (Config's 50 ms) and a stepper's clicks have settled.
    Timer {
        id: glassLook
        interval: 300
        onTriggered: Quickshell.execDetached(["bash", Quickshell.shellPath("scripts/colors/glass-look.sh")])
    }
    Connections {
        target: Config.options.appearance.transparency
        enabled: Config.ready
        function onEnableChanged() { glassLook.restart() }
        function onAutomaticChanged() { glassLook.restart() }
        function onBackgroundTransparencyChanged() { glassLook.restart() }
    }

    // Keep GlobalStates' hotCornerOptions synced to CornerActions without GlobalStates importing qs.services.
    Binding { target: GlobalStates; property: "hotCornerOptions"; value: CornerActions.list }

    Component.onCompleted: {
        // Wire shell-only service hooks onto shared common singletons.
        GlobalStates._islandController = IslandController
        GlobalStates._notifications = Notifications
        NotificationUtils.trFn = s => Translation.tr(s)
        Session.trFn = s => Translation.tr(s)
        Session.updatesService = Updates
        // the desktop is the one Tacit program that says config.json cannot be read (Config.reportsProblems)
        Config.reportsProblems = true
        Battery.suspends = true // the desktop alone suspends on a low battery; the lock and apps load Battery too
        Audio.handsOver = true // ... and alone hands the output to a headset and back
        Updates.says = true // ... and alone says in the notch that updates are ready and how they went
        // ... and alone clears the cache and runtime folders of what the last session left
        Directories.cleanTemporary()
        MaterialThemeLoader.reapplyTheme()
        Hyprsunset.load()
        Files.load() // built now, so a reload hands it the Files windows' folders it kept
    }

    // Defer non-frame-critical background service startups past the first rendered frame so
    // cold boot does not contend with a burst of helper subprocesses while painting the notch.
    Timer {
        id: deferredServicesTimer
        interval: 600
        running: true
        repeat: false
        onTriggered: {
            FirstRunExperience.load()
            ConflictKiller.load()
            Cliphist.refresh()
            Wallpapers.load()
            Updates.load()
            AppScope.load()
        }
    }
    
    // GlobalStates' shortcuts and IPC, here so only the shell holds them. GlobalStates is also
    // read in the Settings app's process (DateTime and BluetoothAgent watch screenLocked), where
    // they registered a second time: a key press reached both processes, and the wallpaper toggle
    // flipped the config twice.
    CompositorGlobalShortcut {
        name: "workspaceNumber"
        description: "Held while dragging a Files window: it snaps to an edge or maximises"
        onPressed: GlobalStates.superDown = true
        onReleased: GlobalStates.superDown = false
    }
    CompositorGlobalShortcut {
        name: "centeredWallpaperToggle"
        description: "Toggles centered wallpaper"
        onPressed: Config.options.background.centeredWallpaper = !Config.options.background.centeredWallpaper
    }
    IpcHandler {
        target: "background"
        function toggleCenteredWallpaper(): void {
            Config.options.background.centeredWallpaper = !Config.options.background.centeredWallpaper
        }
    }
    // Dictation global shortcuts & IPC live in shell.qml so standalone apps importing services never double-register them.
    CompositorGlobalShortcut {
        name: "flowHold"
        description: "Flow: hold to dictate; tap twice for hands-free"
        onPressed: Dictation.press()
        onReleased: Dictation.release()
    }
    CompositorGlobalShortcut {
        name: "flowCancel"
        description: "Flow: cancel the dictation"
        onPressed: Dictation.cancel()
    }
    IpcHandler {
        target: "dictation"
        function toggle(): void { Dictation.press(); Dictation.release(); }
        function cancel(): void { Dictation.cancel(); }
    }

    // Settings' Restart asks the shell whether work is uncommitted (Updates.restartNow): the shell's IslandController
    // looks every five minutes, a copy made in Settings had looked at nothing
    IpcHandler {
        target: "updates"
        function unsaved(): bool {
            return IslandController.workUnsaved
        }
    }

    PanelFamilyLoader {
        identifier: "ii"
        component: IllogicalImpulseFamily {}
    }

    component PanelFamilyLoader: LazyLoader {
        required property string identifier
        // config.json has the last word on panelFamily and panelFamilies/ ships one family, so
        // this loader also answers for a string that names no family: a typo or a preset used to
        // leave the shell running with nothing on screen at all - no island, no background, no
        // launcher - and no way back but editing JSON from a TTY. A second family means listing
        // it here too, and then only one of them may take the unknown case.
        readonly property var knownFamilies: ["ii"]
        active: Config.ready && (Config.options.panelFamily === identifier
            || !knownFamilies.includes(Config.options.panelFamily))
    }
}
