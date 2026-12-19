import QtQuick
import Quickshell

import qs
import qs.services
import qs.modules.common
import qs.modules.ii.background
import qs.modules.ii.bar
import qs.modules.ii.bluetooth
import qs.modules.ii.island
import qs.modules.ii.keyring
import qs.modules.ii.equalizer
import qs.modules.ii.lock
import qs.modules.ii.mediaControls
import qs.modules.ii.notificationPopup
import qs.modules.ii.onScreenDisplay
import qs.modules.ii.onScreenKeyboard
import qs.modules.ii.overview
import qs.modules.ii.polkit
import qs.modules.ii.settings
import qs.modules.ii.regionSelector
import qs.modules.ii.sharePicker
import qs.modules.ii.openWith
import qs.modules.ii.screenCorners
import qs.modules.ii.screenTranslator
import qs.modules.ii.sessionScreen
import qs.modules.ii.sidebarRight
import qs.modules.ii.overlay
import qs.modules.ii.verticalBar
import qs.modules.ii.wallpaperSelector
import qs.modules.ii.desktopMenu
import qs.modules.ii.desktopIcons
import qs.modules.ii.windowMenu
import qs.modules.ii.windowSwitcher
import qs.modules.ii.files
import qs.modules.ii.dropover
import qs.modules.ii.frame

Scope {
    id: family

    // Secondary panels that register global shortcuts/IPC or DialogBridge claims compile
    // asynchronously right after Config.ready so the notch, background, and overview land
    // first without blocking cold shell startup on 25+ closed overlays.
    property bool secondaryReady: false
    Timer {
        id: secondaryTimer
        interval: 60
        running: Config.ready
        repeat: false
        onTriggered: family.secondaryReady = true
    }

    // Latch-on-first-trigger helper: panels with zero IPC/shortcuts stay completely uninstantiated
    // until first requested, then stay loaded so their own close animations finish cleanly.
    component LatchedPanelLoader: LazyLoader {
        property bool extraCondition: true
        property bool _triggered: false
        onExtraConditionChanged: {
            if (extraCondition)
                _triggered = true;
        }
        Component.onCompleted: {
            if (extraCondition)
                _triggered = true;
        }
        active: Config.ready && _triggered
    }

    // Async post-first-frame helper: secondary IPC/shortcut panels incubate asynchronously right
    // after Config.ready so the notch, background, and overview land without blocking frame 1.
    component AsyncPanelLoader: LazyLoader {
        property bool extraCondition: true
        activeAsync: Config.ready && extraCondition
    }

    // Tacit's experience is fixed (owner, 2026-09-30: no end-4 options). These values are held at
    // the source, so every reader stays as it is; Settings has no switch for them, and the old
    // panel, a preset or a hand edit that changes one is turned back:
    //   the notch on, showing volume and brightness (off, end-4's on-screen meter loaded);
    //   the grid on SUPER+Tab, not end-4's stacked layout; Tacit's lock, not hyprlock
    //   (hyprlock stays the fallback for a crashed shell, keybinds.lua).
    function holdTacit() {
        if (!Config.ready)
            return;
        const o = Config.options;
        if (!o.island.enable)
            o.island.enable = true;
        if (!o.island.states.volume)
            o.island.states.volume = true;
        if (!o.island.states.brightness)
            o.island.states.brightness = true;
        if (o.overview.style !== "default")
            o.overview.style = "default";
        if (o.lock.useHyprlock)
            o.lock.useHyprlock = false;
    }
    Component.onCompleted: family.holdTacit()
    Connections {
        target: Config
        function onReadyChanged() { family.holdTacit(); }
    }
    Connections {
        target: Config.options.island
        function onEnableChanged() { family.holdTacit(); }
    }
    Connections {
        target: Config.options.island.states
        function onVolumeChanged() { family.holdTacit(); }
        function onBrightnessChanged() { family.holdTacit(); }
    }
    Connections {
        target: Config.options.overview
        function onStyleChanged() { family.holdTacit(); }
    }
    Connections {
        target: Config.options.lock
        function onUseHyprlockChanged() { family.holdTacit(); }
    }

    // The bar and the vertical bar have their own switch, bar.enable, off and in no Settings row: the
    // notch replaced them, and turning the notch off used to bring the end-4 bar back.
    PanelLoader { extraCondition: Config.options.bar.enable && !Config.options.bar.vertical && !(Config.options.island.enable && Config.options.island.hideBar); component: Bar {} }
    PanelLoader { extraCondition: Config.options.bar.enable && Config.options.bar.vertical; component: VerticalBar {} }

    // Core first-frame desktop surfaces
    PanelLoader { extraCondition: Config.options.island.enable; component: Island {} }
    PanelLoader { component: Background {} }
    PanelLoader { component: Overview {} }
    PanelLoader { component: WindowSwitcher {} }
    PanelLoader { component: Lock {} }
    PanelLoader { component: ScreenCorners {} }
    PanelLoader { component: ScreenFrame {} }
    // Always loaded: this panel owns the notification centre and the `notifications` IPC as well as
    // the popup, and the shipped defaults (island on, its notification state on) meant a fresh
    // install had no centre at all. The popup itself stands down for the island inside the file.
    PanelLoader { component: NotificationPopup {} }
    PanelLoader { component: SidebarRight {} }

    // Purely on-demand overlays (zero IPC, zero shortcuts): stay uninstantiated until first triggered.
    LatchedPanelLoader { extraCondition: GlobalStates.equalizerOpen; component: EqualizerPopup {} }
    LatchedPanelLoader { extraCondition: GlobalStates.desktopMenuOpen; component: DesktopMenu {} }
    LatchedPanelLoader { extraCondition: PolkitService.active; component: Polkit {} }
    // Pairing questions from BlueZ, in the polkit window's shape. Needs quiet-btagent running;
    // with no agent, the sheet simply never appears and BlueZ refuses the pairing itself.
    LatchedPanelLoader { extraCondition: BluetoothAgent.asking; component: BluetoothPairing {} }
    // The notch is the shelf: IslandContent catches GlobalStates.dropShelfOpen and opens on its
    // shelf view. This floating panel is the pre-notch surface, kept only for a machine running
    // without the notch.
    PanelLoader { extraCondition: !Config.options.island.enable; component: DropShelfPanel {} }
    PanelLoader { extraCondition: WM.compositor === "niri"; component: NiriBackdrop {} }

    // Secondary surfaces owning IPC / global shortcuts / DialogBridge claims: instantiate asynchronously
    // right after Config.ready so the notch & desktop land first without delaying shortcut registration.
    AsyncPanelLoader { extraCondition: family.secondaryReady; component: FilesPanel {} }
    AsyncPanelLoader { extraCondition: family.secondaryReady; component: Dusk {} }
    // Loaded, but no longer the surface SUPER+M reaches: MediaControls.qml hands the toggle and
    // the `mediaControls` IPC to the notch whenever the island owns media.
    AsyncPanelLoader { extraCondition: family.secondaryReady; component: MediaControls {} }
    // Always loaded: the notch is suppressed on the lock and session screens, and the volume and
    // brightness keys would give no feedback there.
    AsyncPanelLoader { extraCondition: family.secondaryReady; component: OnScreenDisplay {} }
    AsyncPanelLoader { extraCondition: family.secondaryReady; component: OnScreenKeyboard {} }
    AsyncPanelLoader { extraCondition: family.secondaryReady; component: Overlay {} }
    // Keyring unlock / new password / confirm from tacit-keyring-prompter through DialogBridge.
    AsyncPanelLoader { extraCondition: family.secondaryReady; component: Keyring {} }
    AsyncPanelLoader { extraCondition: family.secondaryReady; component: RegionSelector {} }
    // Screen-share picker for xdph's custom_picker_binary (tacit-share-picker); also keeps DialogBridge connected.
    AsyncPanelLoader { extraCondition: family.secondaryReady; component: SharePicker {} }
    // "Open with" menu for tacit-portal's AppChooser (DialogBridge kind open.choose).
    AsyncPanelLoader { extraCondition: family.secondaryReady; component: OpenWith {} }
    AsyncPanelLoader { extraCondition: family.secondaryReady; component: ScreenTranslator {} }
    AsyncPanelLoader { extraCondition: family.secondaryReady; component: SessionScreen {} }
    AsyncPanelLoader { extraCondition: family.secondaryReady; component: WallpaperSelector {} }
    AsyncPanelLoader { extraCondition: family.secondaryReady; component: Settings {} }
    // the Desktop folder's files as tags on the wallpaper
    AsyncPanelLoader { extraCondition: family.secondaryReady; component: DesktopTags {} }
    // the window band's menu (a right click on a window's top edge); loading it also starts WindowBand, which
    // listens for the band's events from the moment the shell starts
    AsyncPanelLoader { extraCondition: family.secondaryReady; component: WindowMenu {} }
}
