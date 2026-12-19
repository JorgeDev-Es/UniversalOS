import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.primitives
import qs.modules.common.widgets
import qs.modules.tacit
import qs.modules.stratum as S
// factory-allow: legacy-widget-regression — modules/settings/* primitives are migrated to Stratum
import ".."

Item {
    id: desktopPage
    property var root
    property var pageScroll
    property var pageColumn
    property var faceCopy
    property alias viewing: dk.viewing
    implicitHeight: dk.implicitHeight

    ColumnLayout {
        id: dk
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 0
        // the page shows its sections as rows; one opened shows only that section
        property string viewing: ""
        onViewingChanged: root.revealPage()
        // desktop:<section>; spent once the page has taken it, as the Notch page does
        function takeAnchor(anchor) {
            if (["corners", "overview", "widgets"].includes(anchor)) dk.viewing = anchor;
            root.pageAnchor = "";
        }
        Component.onCompleted: dk.takeAnchor(root.pageAnchor)
        Connections {
            target: root
            function onAnchorAsked(anchor) { dk.takeAnchor(anchor); }
        }
        readonly property var widgetList: [
            { key: "clock", label: "Clock", glyph: "schedule" },
            { key: "weather", label: "Weather", glyph: "partly_cloudy_day" },
            { key: "worldClock", label: "World clock", glyph: "public" },
            { key: "resources", label: "System resources", glyph: "monitor_heart" },
            { key: "timers", label: "Timers", glyph: "timer" },
            { key: "images", label: "Image converter", glyph: "photo_library" },
            { key: "customImage", label: "Custom image", glyph: "image" },
            { key: "userCard", label: "Your name and picture", glyph: "person" }
        ]
        readonly property var widgetKeys: dk.widgetList.map(w => w.key)
        readonly property int widgetsShown: dk.widgetKeys.filter(k => Config.options.background.widgets[k]?.enable).length
        function cornerName(v) { return CornerActions.list.find(o => o.value === v)?.displayName ?? ""; }
        Group {
            visible: dk.viewing === ""
            OpenRow {
                label: "Corners of the screen"
                value: Config.options.sidebar.cornerOpen.enable ? "On" : "Off"
                description: Config.options.sidebar.cornerOpen.enable
                    ? `Top left ${dk.cornerName(Config.options.sidebar.cornerOpen.topLeftAction)} · top right ${dk.cornerName(Config.options.sidebar.cornerOpen.topRightAction)} · bottom left ${dk.cornerName(Config.options.sidebar.cornerOpen.bottomLeftAction)} · bottom right ${dk.cornerName(Config.options.sidebar.cornerOpen.bottomRightAction)}`
                    : (Config.options.sidebar.cornerOpen.clickless ? "Move the pointer into a corner to open something" : "Click a corner of the screen to open something")
                onActivated: dk.viewing = "corners"
            }
            OpenRow {
                label: "Workspace overview"
                value: Config.options.overview.enable ? "On" : "Off"
                description: "Super + Tab shows every workspace"
                onActivated: dk.viewing = "overview"
            }
            OpenRow {
                label: "Widgets"
                value: dk.widgetsShown > 0 ? `${dk.widgetsShown} shown` : "None shown"
                description: "On the desktop, and the weather they show"
                onActivated: dk.viewing = "widgets"
            }
        }
        BackLine {
            visible: dk.viewing !== ""
            text: "Desktop"
            onClicked: dk.viewing = ""
        }
        // Hidden: end-4's dock options. That dock is gone; Tacit's dock is the palette's (PaletteDock.qml).
        Group {
            visible: false
            title: "The dock"
            SwitchRow {
                label: "Show the dock"
                checked: Config.options.dock.enable
                onToggled: value => Config.options.dock.enable = value
            }
            SwitchRow {
                label: "Hide until the pointer reaches the edge"
                enabled: Config.options.dock.enable
                checked: Config.options.dock.hoverToReveal
                onToggled: value => Config.options.dock.hoverToReveal = value
            }
            SwitchRow {
                label: "Background behind the icons"
                enabled: Config.options.dock.enable
                checked: Config.options.dock.showBackground
                onToggled: value => Config.options.dock.showBackground = value
            }
            SwitchRow {
                label: "Icons in one colour"
                enabled: Config.options.dock.enable
                checked: Config.options.dock.monochromeIcons
                onToggled: value => Config.options.dock.monochromeIcons = value
            }
            SwitchRow {
                label: "Stay shown after login"
                enabled: Config.options.dock.enable
                checked: Config.options.dock.pinnedOnStartup
                onToggled: value => Config.options.dock.pinnedOnStartup = value
            }
            SwitchRow {
                label: "Pin button"
                enabled: Config.options.dock.enable
                checked: Config.options.dock.showPinButton
                onToggled: value => Config.options.dock.showPinButton = value
            }
            SwitchRow {
                label: "All-apps button"
                enabled: Config.options.dock.enable
                checked: Config.options.dock.showAppsButton
                onToggled: value => Config.options.dock.showAppsButton = value
            }
            SwitchRow {
                label: "What is playing"
                enabled: Config.options.dock.enable
                checked: Config.options.dock.showMedia
                onToggled: value => Config.options.dock.showMedia = value
            }
            // pinnedApps holds desktop entry ids, the dock's own pins
            Repeater {
                model: Config.options.dock.enable ? Config.options.dock.pinnedApps : []
                SettingRow {
                    required property var modelData
                    required property int index
                    clickable: false
                    glyph: "keep"
                    label: root.appEntries.find(e => e.id === modelData)?.name ?? modelData
                    control: RowMenu {
                        items: [{ label: "Unpin", run: () => Config.options.dock.pinnedApps = Config.options.dock.pinnedApps.filter((a, i) => i !== index) }]
                    }
                }
            }
            ChoiceRow {
                visible: Config.options.dock.enable
                glyph: "add"
                label: "Pin an app"
                options: root.appOptions.filter(o => !Config.options.dock.pinnedApps.includes(o.value))
                current: ""
                onPicked: value => Config.options.dock.pinnedApps = [...Config.options.dock.pinnedApps, value]
            }
        }

        Group {
            visible: dk.viewing === "corners"
            title: "Corners of the screen"
            // each corner its own row, saying what it opens: before, a note had to explain which
            SwitchRow {
                label: "Use the corners"
                description: Config.options.sidebar.cornerOpen.clickless
                    ? "Hover a top corner, or click any corner, to open something"
                    : "Click a corner of the screen to open something"
                checked: Config.options.sidebar.cornerOpen.enable
                onToggled: value => Config.options.sidebar.cornerOpen.enable = value
            }
            ChoiceRow {
                label: "Top left"
                enabled: Config.options.sidebar.cornerOpen.enable
                options: CornerActions.list.map(o => ({ value: o.value, label: o.displayName }))
                current: Config.options.sidebar.cornerOpen.topLeftAction
                onPicked: value => Config.options.sidebar.cornerOpen.topLeftAction = value
            }
            ChoiceRow {
                label: "Top right"
                enabled: Config.options.sidebar.cornerOpen.enable
                options: CornerActions.list.map(o => ({ value: o.value, label: o.displayName }))
                current: Config.options.sidebar.cornerOpen.topRightAction
                onPicked: value => Config.options.sidebar.cornerOpen.topRightAction = value
            }
            SwitchRow {
                label: "Top corners open on hover"
                description: "Off: click a corner to open it, as the bottom corners always need"
                enabled: Config.options.sidebar.cornerOpen.enable
                checked: Config.options.sidebar.cornerOpen.clickless
                onToggled: value => Config.options.sidebar.cornerOpen.clickless = value
            }
            ChoiceRow {
                label: "Bottom left"
                enabled: Config.options.sidebar.cornerOpen.enable
                options: CornerActions.list.map(o => ({ value: o.value, label: o.displayName }))
                current: Config.options.sidebar.cornerOpen.bottomLeftAction
                onPicked: value => Config.options.sidebar.cornerOpen.bottomLeftAction = value
            }
            ChoiceRow {
                label: "Bottom right"
                enabled: Config.options.sidebar.cornerOpen.enable
                options: CornerActions.list.map(o => ({ value: o.value, label: o.displayName }))
                current: Config.options.sidebar.cornerOpen.bottomRightAction
                onPicked: value => Config.options.sidebar.cornerOpen.bottomRightAction = value
            }
            // the rounding drawn on the screen's corners, after what they open, as "Use the corners" does not govern
            // it. Off draws none; on is the default, round whenever not fullscreen (QuickConfig's third choice)
            SwitchRow {
                label: "Round the screen corners"
                description: "Off: they stay square"
                checked: Config.options.appearance.fakeScreenRounding !== 0
                onToggled: value => Config.options.appearance.fakeScreenRounding = value ? 2 : 0
            }
        }


        // Super+Tab (modules/ii/overview/Overview.qml)
        Group {
            visible: dk.viewing === "overview"
            title: "Workspace overview"
            SwitchRow {
                glyph: "grid_view"
                label: "Overview on Super + Tab"
                checked: Config.options.overview.enable
                onToggled: value => Config.options.overview.enable = value
            }
            // Hidden: SUPER+Tab is always the grid; "Stacked" was end-4's niri layout (held,
            // panelFamilies/IllogicalImpulseFamily.qml).
            ChoiceRow {
                visible: false
                glyph: "view_quilt"
                label: "Layout"
                options: [{ value: "default", label: "Grid" }, { value: "niri", label: "Stacked" }]
                current: Config.options.overview.style
                onPicked: value => Config.options.overview.style = value
            }
        }
        Group {
            visible: dk.viewing === "widgets"
            title: "Desktop widgets"
            note: "Drag a widget to move it, or let it find a calm or busy spot on the wallpaper from ⋯, unless they are kept in place."
            Repeater {
                model: dk.widgetList
                SettingRow {
                    id: wRow
                    required property var modelData
                    readonly property var cfg: Config.options.background.widgets[modelData.key]
                    readonly property bool isShown: cfg?.enable ?? false
                    readonly property string strategy: cfg?.placementStrategy ?? "free"
                    glyph: modelData.glyph
                    label: modelData.label
                    description: strategy === "leastBusy" ? "Calm spot"
                        : strategy === "mostBusy" ? "Busy spot" : "Free to drag"
                    muted: !isShown
                    onActivated: if (cfg) cfg.enable = !isShown
                    control: Row {
                        spacing: 4
                        RowMenu {
                            items: [
                                { label: "Free to drag", checked: wRow.strategy === "free", run: () => { if (wRow.cfg) wRow.cfg.placementStrategy = "free"; } },
                                { label: "Calm spot", checked: wRow.strategy === "leastBusy", run: () => { if (wRow.cfg) wRow.cfg.placementStrategy = "leastBusy"; } },
                                { label: "Busy spot", checked: wRow.strategy === "mostBusy", run: () => { if (wRow.cfg) wRow.cfg.placementStrategy = "mostBusy"; } }
                            ]
                        }
                        Item {
                            width: 32
                            height: 32
                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: wRow.isShown ? "visibility" : "visibility_off"
                                iconSize: 18
                                color: wRow.isShown ? Appearance.colors.colInkMain : Appearance.colors.colInkFaint
                            }
                        }
                    }
                }
            }
            SwitchRow {
                label: "Keep them in place"
                checked: Config.options.background.widgetsLocked
                onToggled: value => Config.options.background.widgetsLocked = value
            }
            SwitchRow {
                label: "Hide them behind full-screen windows"
                checked: Config.options.background.hideWhenFullscreen
                onToggled: value => Config.options.background.hideWhenFullscreen = value
            }
        }
        Group {
            id: weatherGroup
            visible: dk.viewing === "widgets"
            property bool _counted: false
            function syncViewer(want) {
                if (want === _counted) return;
                _counted = want;
                Weather.viewers += want ? 1 : -1;
                if (want && Weather.keySet) Weather.getData();
            }
            onVisibleChanged: syncViewer(visible)
            Component.onCompleted: syncViewer(visible)
            Component.onDestruction: syncViewer(false)
            title: "Weather"
            note: (Config.options.bar.weather.apiKey ?? "").trim().length === 0
                ? "Weather needs your own free OpenWeather key. Nothing is shown without one."
                : Weather.failureReason.length > 0
                    ? Weather.failureReason
                    : (Config.options.bar.weather.enableGPS && (Config.options.bar.weather.city ?? "").trim().length === 0
                        ? "Uses your location when available. Add a fallback city in case location isn't reachable."
                        : "Ready for the Weather desktop widget.")
            FieldRow {
                label: "OpenWeather key"
                placeholder: "Paste your key"
                secret: true
                text: Config.options.bar.weather.apiKey
                onCommitted: value => Config.options.bar.weather.apiKey = value
            }
            SwitchRow {
                label: "Use my location"
                checked: Config.options.bar.weather.enableGPS
                onToggled: value => Config.options.bar.weather.enableGPS = value
            }
            FieldRow {
                label: Config.options.bar.weather.enableGPS ? "Fallback city" : "City"
                description: Config.options.bar.weather.enableGPS ? "Used if location isn't available" : ""
                placeholder: "Stockholm"
                text: Config.options.bar.weather.city
                onCommitted: value => Config.options.bar.weather.city = value
            }
            SwitchRow {
                label: "US units"
                description: "°F, mph, miles, inches"
                checked: Config.options.bar.weather.useUSCS
                onToggled: value => Config.options.bar.weather.useUSCS = value
            }
            ChoiceRow {
                label: "Check every"
                options: root.minuteOptions([10, 15, 30, 60], Config.options.bar.weather.fetchInterval)
                current: Config.options.bar.weather.fetchInterval
                onPicked: value => Config.options.bar.weather.fetchInterval = value
            }
        }

        Advanced {
            visible: dk.viewing === "" && !(Config.options.island.enable && Config.options.island.states.volume && Config.options.island.states.brightness)
            // the on-screen meters run whenever the notch does not show both volume and brightness
            // (panelFamilies/IllogicalImpulseFamily.qml, the OnScreenDisplay loader)
            StepperRow {
                visible: !(Config.options.island.enable && Config.options.island.states.volume && Config.options.island.states.brightness)
                label: "On-screen volume and brightness stay for"
                value: Config.options.osd.timeout
                from: 500
                to: 5000
                stepSize: 250
                format: v => `${v / 1000} s`
                onMoved: value => Config.options.osd.timeout = value
            }
        }
    }
}
