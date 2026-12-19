pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions

// Tacit OS — Production Stratum Design System Tokens
// Live bridge to Appearance, Tacit, and Config so Stratum adapts to the user's wallpaper,
// dark/light polarity, accent, scale, and reduced-motion preferences while maintaining APCA discipline.
QtObject {
    id: ds

    // 0 = Velvet Relief, 1 = Horizon Veil, 2 = Stratum (flagship raised reading sheet over calm rail)
    property int depthMode: 2
    property bool keyboardNavActive: false
    property double lastPointerMs: 0
    property double lastTooltipMs: 0
    function markKeyboard() {
        keyboardNavActive = true;
    }
    function markPointer() {
        lastPointerMs = Date.now();
        keyboardNavActive = false;
    }

    readonly property bool softwareBackend: Quickshell.env("QT_QUICK_BACKEND") === "software"
    readonly property bool darkMode: Appearance?.m3colors.darkmode ?? true

    readonly property real fontScale: {
        const sc = Config?.options?.appearance?.fonts?.textScale ?? Config?.options?.appearance?.fontScale;
        if (sc && sc > 0.7 && sc < 1.8) return sc;
        return 1.0;
    }
    readonly property bool _reduceMotionOpt: Config.options.appearance.reduceMotion
    readonly property bool _hyprAnimEnabled: Config.options.hyprland.animations.enable
    readonly property bool reduceMotion: _reduceMotionOpt || !_hyprAnimEnabled

    // Reactive window-controls state + top-left inset: 36px ONLY when user chose "Buttons" mode
    // (and did not turn window controls off); calm 12px in default Headband and Off modes!
    property string windowControlsMode: "headband"
    readonly property bool cornerButtonsActive: windowControlsMode === "buttons"
    readonly property int cornerTopInset: cornerButtonsActive ? 36 : 12
    readonly property int sheetTopInset: cornerButtonsActive ? 32 : (windowControlsMode === "headband" ? 14 : 0)
    property FileView _controlsModeView: FileView {
        path: FileUtils.trimFileProtocol(`${Directories.state}/user/window-controls-mode`)
        watchChanges: true
        printErrors: false
        onLoaded: ds._syncCornerButtons()
        onFileChanged: reload()
        onLoadFailed: ds._syncCornerButtons()
    }
    property FileView _controlsOffView: FileView {
        path: FileUtils.trimFileProtocol(`${Directories.state}/user/window-line-off`)
        watchChanges: true
        printErrors: false
        onLoaded: ds._syncCornerButtons()
        onFileChanged: reload()
        onLoadFailed: ds._syncCornerButtons()
    }
    function _syncCornerButtons() {
        const off = _controlsOffView.loaded;
        const mode = (_controlsModeView.text() || "").trim().toLowerCase();
        windowControlsMode = off ? "off" : (mode === "buttons" ? "buttons" : "headband");
    }

    readonly property int sheetInset: 0
    readonly property int sheetGap: 0
    readonly property int railExpandedW: 228
    readonly property int railFoldedW: 82
    readonly property int headerH: 54

    readonly property string fontMain: Appearance?.font.family.main ?? "Tacit Sans"
    readonly property string fontDisplay: Appearance?.font.family.display ?? "Tacit Sans Display"
    readonly property string fontCompact: Appearance?.font.family.compact ?? fontMain
    readonly property string fontCode: Appearance?.font.family.monospace ?? "JetBrainsMono Nerd Font"
    readonly property string fontSymbol: Appearance?.font.family.iconMaterial ?? "Material Symbols Rounded"

    readonly property string rawWallPath: {
        const wp = Config?.options?.background?.wallpaperPath ?? "";
        const isVid = /\.(mp4|webm|mkv|avi|mov)$/i.test(wp);
        return FileUtils.trimFileProtocol(isVid ? (Config?.options?.background?.thumbnailPath ?? "") : wp);
    }
    readonly property url wallUrl: rawWallPath.length > 0
        ? "file://" + rawWallPath.split("/").map(encodeURIComponent).join("/")
        : ""

    readonly property color accent: Appearance?.colors.colPrimary ?? "#eceae6"
    // Named accentInk (never onAccent — QML treats on<ExistingProp> as a signal handler and leaves the color #000000!)
    readonly property color accentInk: Appearance?.colors.colOnPrimary ?? (darkMode ? "#141416" : "#f7f6f4")
    readonly property color agent: Tacit?.agent ?? "#82bca2"
    readonly property color risk: Tacit?.risk ?? "#ee9d9b"
    readonly property color success: Tacit?.success ?? "#88bf91"
    readonly property color attention: darkMode ? "#d8a863" : "#9c6718"

    // Four genuinely distinct, APCA-solved ink tiers (Lc 100 / 82 / 68 / 52) — clear title/body/meta spread
    readonly property color inkMain: Appearance?.colors.colInkMain ?? (darkMode ? "#f5f0eb" : "#1b1918")
    readonly property color inkSec: Appearance?.colors.colInkSecondary ?? ColorUtils.mix(inkMain, baseWarm, darkMode ? 0.84 : 0.78)
    readonly property color inkMeta: Appearance?.colors.colInkMeta ?? ColorUtils.mix(inkMain, baseWarm, darkMode ? 0.72 : 0.64)
    readonly property color inkFaint: Appearance?.colors.colInkFaint ?? ColorUtils.mix(inkMain, baseWarm, darkMode ? 0.56 : 0.50)

    // Warm Matugen architectural planes: rich wallpaper-tinted containers matching Original Tacit 1.2's
    // luminous frosted warmth (never crushed into dark mud or cold jet black).
    readonly property color baseCool: darkMode
        ? (Appearance?.m3colors.m3surfaceContainerLow ?? "#201b18")
        : (Appearance?.m3colors.m3surfaceContainer ?? "#ebe6e1")
    readonly property color baseWarm: darkMode
        ? (Appearance?.m3colors.m3surfaceContainer ?? "#27211e")
        : (Appearance?.m3colors.m3surfaceContainerLowest ?? "#f7f4f0")
    readonly property color bgElevated: darkMode
        ? (Appearance?.m3colors.m3surfaceContainerHigh ?? "#312b27")
        : (Appearance?.m3colors.m3surfaceContainerLowest ?? "#ffffff")
    // Plane +1 live Matugen container for floating overlay rails/drawers over Plane 0 reading sheets
    readonly property color floatingRailGround: darkMode
        ? ColorUtils.mix(Appearance?.m3colors.m3surfaceContainerHigh ?? "#2d2724", baseWarm, 0.72)
        : (Appearance?.m3colors.m3surfaceContainerLow ?? "#f7f4f0")
    readonly property color horizonCol: accent

    // Luminous warm translucent glass matching Tacit 1.2 soul: real wallpaper warmth breathes through
    // compositor blur across shell frost (panelBase = m3surfaceContainerHigh, exact 1.2 colPanelFrost family)
    // and two-plane app windows with bright-wallpaper legibility protection.
    readonly property bool _transEnabled: Config.options.appearance.transparency.enable
    readonly property bool _transAuto: Config.options.appearance.transparency.automatic
    readonly property real _transBg: Config.options.appearance.transparency.backgroundTransparency
    readonly property string glassMode: (!Appearance.blurBehind || !_transEnabled) ? "solid"
        : (_transAuto ? "frosted" : "clear")
    readonly property real _brightWallCap: Appearance.wallpaperLightness > 0.55
        ? Math.max(0.35, 1.0 - (Appearance.wallpaperLightness - 0.50) * 1.65)
        : 1.0
    readonly property real _effScale: Math.min(Appearance.seeThroughScale, _brightWallCap)
    readonly property real seeThroughRaw: {
        if (glassMode === "solid") return 0.0;
        if (glassMode === "frosted") return 0.30 * _effScale * _effScale;
        return Math.max(0.28, Math.min(0.42, _transBg + 0.18)) * _effScale * _effScale;
    }
    readonly property real bedAlpha: Math.max(0.64, Math.min(1.0, 1.0 - seeThroughRaw))
    readonly property real sheetAlpha: glassMode === "solid" ? 1.0
        : Math.max(0.75, Math.min(0.93, bedAlpha + 0.09))
    readonly property real panelAlpha: glassMode === "solid" ? 1.0
        : Math.max(0.75, Math.min(0.92, 0.92 - (glassMode === "frosted" ? 0.14 : 0.18) * _effScale * _effScale))
    readonly property color _panelBase: darkMode
        ? (Appearance?.m3colors.m3surfaceContainerHigh ?? baseWarm)
        : baseWarm
    readonly property color panelGround: Qt.rgba(_panelBase.r, _panelBase.g, _panelBase.b, panelAlpha)
    readonly property color panelSheetGround: Qt.rgba(baseWarm.r, baseWarm.g, baseWarm.b, sheetAlpha)

    // Seamless luminous tonal washes (Original Tacit 1.2 inkMain-over-ground ladder — ZERO dark black cutouts,
    // ZERO chalky 1px white outline borders).
    readonly property color _washTint: ColorUtils.mix(inkMain, accent, 0.78)
    readonly property color _activeTint: ColorUtils.mix(inkMain, accent, 0.54)
    readonly property color washWell: darkMode ? Qt.rgba(_washTint.r, _washTint.g, _washTint.b, 0.06) : Qt.rgba(0, 0, 0, 0.048)
    readonly property color washTray: darkMode ? Qt.rgba(_washTint.r, _washTint.g, _washTint.b, 0.07) : Qt.rgba(0, 0, 0, 0.042)
    readonly property color washSubtle: darkMode ? Qt.rgba(_washTint.r, _washTint.g, _washTint.b, 0.095) : Qt.rgba(0, 0, 0, 0.062)
    readonly property color washHover: darkMode ? Qt.rgba(_washTint.r, _washTint.g, _washTint.b, 0.135) : Qt.rgba(0, 0, 0, 0.095)
    readonly property color washActive: darkMode ? Qt.rgba(_activeTint.r, _activeTint.g, _activeTint.b, 0.18) : Qt.rgba(0, 0, 0, 0.125)
    readonly property color washBubble: darkMode ? Qt.rgba(_activeTint.r, _activeTint.g, _activeTint.b, 0.095) : Qt.rgba(0, 0, 0, 0.085)
    readonly property color hairline: darkMode ? Qt.rgba(_washTint.r, _washTint.g, _washTint.b, 0.08) : Qt.rgba(0, 0, 0, 0.09)
    readonly property color hairlineSoft: darkMode ? Qt.rgba(_washTint.r, _washTint.g, _washTint.b, 0.055) : Qt.rgba(0, 0, 0, 0.06)
    readonly property color hairlineAccent: darkMode ? Qt.rgba(_activeTint.r, _activeTint.g, _activeTint.b, 0.14) : Qt.rgba(0, 0, 0, 0.11)

    // Original crisp architectural Tacit radii (sharp-yet-soft controls, exact inner-sheet concentricity rPanel: 12)
    readonly property int rWindow: 22
    readonly property int rPanel: 12
    readonly property int rGroup: 12
    readonly property int rCard: 10
    readonly property int rControl: 7
    readonly property int rThumb: 8
    readonly property int rChip: 6
    readonly property int rPill: 999

    readonly property int msHover: 80
    readonly property int msPress: 100
    readonly property int msArrive: 260
    readonly property int msLeave: 200
    readonly property var easeArrive: [0.05, 0.7, 0.1, 1.0, 1.0, 1.0]
    readonly property var easeLeave: [0.0, 0.0, 0.2, 1.0, 1.0, 1.0]
    readonly property var easeSpring: [0.22, 1.0, 0.36, 1.0, 1.0, 1.0]

    function dur(ms) { return reduceMotion ? 0 : ms; }

    function darkOpticalTracking(px) {
        if (px <= 13) return px * 0.015;
        if (px <= 15) return px * 0.004;
        if (px <= 24) return 0.0;
        return px * 0.006;
    }

    function opticalTracking(px) { return darkOpticalTracking(px); }

    function snap(v, dpr) {
        const d = (dpr && dpr > 0) ? dpr : 1.0;
        return Math.round(v * d) / d;
    }
}
