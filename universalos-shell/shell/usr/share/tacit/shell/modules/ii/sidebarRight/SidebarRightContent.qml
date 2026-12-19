pragma ComponentBehavior: Bound

import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S
import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Bluetooth
import Quickshell.Services.Mpris
import qs.modules.ii.sidebarRight.bluetoothDevices
import qs.modules.ii.sidebarRight.vpn
import qs.modules.ii.sidebarRight.nightLight
import qs.modules.ii.sidebarRight.volumeMixer
import qs.modules.ii.sidebarRight.wifiNetworks
import qs.modules.ii.sidebarRight.powerMode
import "calendar/calendar_layout.js" as CalendarLayout

/**
 * The Control Panel (Stratum Arena): dual-plane architecture with a calm Plane -1 cool bed
 * (date, battery telemetry, recessed week strip, footer, ambient media bar) framing a lifted
 * Plane 0 warm mineral-stone sheet holding sculpted state tiles, canonical Stratum precision
 * sliders, everyday tools, and clean detail sub-pages.
 */
Item {
    id: root
    property int sidebarWidth: 416
    property real maxHeight: 900
    property bool panelVisible: true

    // Concentric Stratum insets (18px unified panel margin -> 380px measure -> 186px 2-col tiles)
    readonly property real panelWidth: width > 0 ? width : sidebarWidth
    readonly property real sheetMargin: panelWidth < 360 ? 8 : 10
    readonly property real sheetPad: panelWidth < 360 ? 8 : 8
    readonly property real sheetWidth: Math.max(260, panelWidth - sheetMargin * 2)
    readonly property real innerWidth: Math.max(232, sheetWidth - sheetPad * 2)
    readonly property real cellWidth: Math.floor((innerWidth - 8) / 2)

    // Stratum Arena token bridges (also consumed cleanly by extracted component contract tests)
    readonly property color sand: S.DS.accent
    readonly property color sandInk: S.DS.accent
    readonly property color tileInkMain: S.DS.inkMain
    readonly property color tileInkSec: S.DS.inkSec
    readonly property color tileInkMeta: S.DS.inkMeta
    readonly property color tileInkFaint: S.DS.inkFaint
    readonly property string tileFontMain: S.DS.fontMain
    readonly property real tileRadius: S.DS.rCard
    readonly property bool keyboardNav: S.DS.keyboardNavActive
    function markKeyboardNav() { S.DS.keyboardNavActive = true; }
    function markPointerNav() { S.DS.markPointer(); }

    // GPU-shaded borderless warm glass tile surface injected into StateCell (Tacit 1.2 warm tonal lift, zero box borders)
    readonly property Component stateCellSurface: Component {
        S.MaterialSurface {
            readonly property Item c: parent ? parent.parent : null
            anchors.fill: parent
            role: 1
            radius: S.DS.rCard
            hovered: c ? (c.hovered || c.keyboardFocus) : false
            pressed: c ? c.pressed : false
            fillColor: !c ? S.DS.washTray
                : (c.on && c.available)
                    ? Qt.rgba(S.DS.accent.r, S.DS.accent.g, S.DS.accent.b, S.DS.darkMode ? (c.hovered ? 0.25 : 0.19) : (c.hovered ? 0.18 : 0.13))
                    : (c.hovered ? S.DS.washHover : S.DS.washTray)
            edgeColor: "transparent"
        }
    }

    // Detail sub-pages (mutually exclusive; never float over the calendar).
    property bool showWifiDialog: false
    property bool showVpn: false
    property bool showBluetoothDialog: false
    property bool showAudioOutputDialog: false
    property bool showAudioInputDialog: false
    property bool showNightLightDialog: false
    property bool showPowerModeDialog: false
    property bool showCalendarPage: false
    property bool showTimerPage: false

    readonly property var sectionFlags: [
        "showWifiDialog",
        "showVpn",
        "showBluetoothDialog",
        "showAudioOutputDialog",
        "showAudioInputDialog",
        "showNightLightDialog",
        "showPowerModeDialog",
        "showCalendarPage",
        "showTimerPage"
    ]
    readonly property bool hasOpenPage: showWifiDialog || showVpn || showBluetoothDialog
        || showAudioOutputDialog || showAudioInputDialog || showNightLightDialog
        || showPowerModeDialog || showCalendarPage || showTimerPage

    // Unified Stratum drill-down transition state: latches the outgoing sub-page during
    // the 260ms Back glide so content crossfades cleanly instead of vanishing in 1 frame.
    readonly property string currentPageFlag: showWifiDialog ? "showWifiDialog"
        : showVpn ? "showVpn"
        : showBluetoothDialog ? "showBluetoothDialog"
        : showAudioOutputDialog ? "showAudioOutputDialog"
        : showAudioInputDialog ? "showAudioInputDialog"
        : showNightLightDialog ? "showNightLightDialog"
        : showPowerModeDialog ? "showPowerModeDialog"
        : showCalendarPage ? "showCalendarPage"
        : showTimerPage ? "showTimerPage"
        : ""
    property string _latchedPage: ""
    readonly property string displayPageFlag: root.hasOpenPage ? root.currentPageFlag : root._latchedPage
    property real drillProgress: root.hasOpenPage ? 1.0 : 0.0
    // Symmetric crossfade centered at 0.50: zero overlapping ghosting and identical brightness forward & back
    readonly property real mainPageOpacity: Math.max(0, Math.min(1, (0.48 - root.drillProgress) / 0.32))
    readonly property real subPageOpacity: Math.max(0, Math.min(1, (root.drillProgress - 0.52) / 0.32))
    Behavior on drillProgress {
        enabled: root.panelVisible
        NumberAnimation {
            duration: S.DS.dur(260)
            easing.type: Easing.OutCubic
        }
    }
    onCurrentPageFlagChanged: {
        if (root.currentPageFlag.length > 0) {
            root._latchedPage = root.currentPageFlag;
            if (typeof body !== "undefined")
                body.contentY = 0;
        }
    }
    onDrillProgressChanged: {
        if (!root.hasOpenPage && root.drillProgress <= 0.01)
            root._latchedPage = "";
    }
    onPanelVisibleChanged: {
        if (!root.panelVisible) {
            root._latchedPage = "";
            if (typeof body !== "undefined")
                body.contentY = 0;
        }
    }

    function only(flag) {
        for (const f of root.sectionFlags)
            if (f !== flag && root[f])
                root[f] = false;
    }
    function closePages() {
        for (const f of root.sectionFlags)
            if (root[f])
                root[f] = false;
        if (typeof body !== "undefined")
            body.forceActiveFocus();
    }

    onShowWifiDialogChanged: if (showWifiDialog) only("showWifiDialog")
    onShowVpnChanged: if (showVpn) only("showVpn")
    onShowBluetoothDialogChanged: if (showBluetoothDialog) only("showBluetoothDialog")
    onShowAudioOutputDialogChanged: if (showAudioOutputDialog) only("showAudioOutputDialog")
    onShowAudioInputDialogChanged: if (showAudioInputDialog) only("showAudioInputDialog")
    onShowNightLightDialogChanged: if (showNightLightDialog) only("showNightLightDialog")
    onShowPowerModeDialogChanged: if (showPowerModeDialog) only("showPowerModeDialog")
    onShowCalendarPageChanged: if (showCalendarPage) only("showCalendarPage")
    onShowTimerPageChanged: {
        if (showTimerPage) {
            only("showTimerPage");
            if (TimerService.countdownRunning || TimerService.countdownPaused || TimerService.countdownDuration > 0)
                root.timerTab = 0;
            else if (TimerService.pomodoroRunning || TimerService.pomodoroPaused)
                root.timerTab = 1;
            else if (TimerService.stopwatchRunning || TimerService.stopwatchTime > 0)
                root.timerTab = 2;
            else
                root.timerTab = 0;
        }
    }
    property int timerTab: 0 // 0 = Timer (countdown), 1 = Pomodoro, 2 = Stopwatch
    property string armedPower: "" // "", "reboot", or "poweroff" for inline double-click confirm
    Timer {
        id: armedPowerTimer
        interval: 4000
        onTriggered: root.armedPower = ""
    }
    function armOrRunPower(kind) {
        if (root.armedPower === kind) {
            root.armedPower = "";
            armedPowerTimer.stop();
            GlobalStates.sidebarRightOpen = false;
            if (kind === "reboot") Session.reboot();
            else if (kind === "poweroff") Session.poweroff();
            return;
        }
        root.armedPower = kind;
        armedPowerTimer.restart();
    }
    function adjustPomodoroMinutes(deltaSec) {
        if (TimerService.pomodoroRunning) return;
        const v = Math.max(300, Math.min(3600, Config.options.time.pomodoro.focus + deltaSec));
        Config.options.time.pomodoro.focus = v;
        if (!TimerService.pomodoroBreak)
            TimerService.pomodoroSecondsLeft = v;
    }
    property int customTimerMinutes: 5
    property int customTimerSeconds: 0
    function startCustomTimer() {
        const total = Math.max(0, root.customTimerMinutes) * 60 + Math.max(0, Math.min(59, root.customTimerSeconds));
        if (total > 0)
            TimerService.startCountdown(total);
    }

    // GlobalStates.sidebarRightSection: open directly on a sub-page (e.g. Sound shortcut, bar Bluetooth icon).
    function takeSection() {
        const f = GlobalStates.sidebarRightSection;
        if (f === "")
            return;
        if (root.sectionFlags.includes(f))
            root[f] = true;
        GlobalStates.sidebarRightSection = "";
    }

    Connections {
        target: GlobalStates
        function onSidebarRightSectionChanged() {
            root.takeSection();
        }
        function onSidebarRightOpenChanged() {
            if (!GlobalStates.sidebarRightOpen) {
                root.armedPower = "";
                armedPowerTimer.stop();
                for (const f of root.sectionFlags)
                    root[f] = false;
            }
        }
    }

    // ---------------------------------------------------------------- formatting helpers
    function formatDuration(secs) {
        const totalMin = Math.max(1, Math.round(secs / 60));
        const h = Math.floor(totalMin / 60);
        const m = totalMin % 60;
        if (h > 0 && m > 0)
            return Translation.tr("%1 h %2 min").arg(h).arg(m);
        if (h > 0)
            return Translation.tr("%1 h").arg(h);
        return Translation.tr("%1 min").arg(m);
    }

    function formatMediaTime(secs) {
        const s = Math.max(0, Math.floor(secs));
        const m = Math.floor(s / 60);
        const r = s % 60;
        return `${m}:${r.toString().padStart(2, "0")}`;
    }

    function batteryStatusText() {
        if (!Battery.available)
            return "";
        if (Battery.drainingOnAc)
            return Translation.tr("Plugged in · draining");
        if (Battery.isCharging)
            return Battery.timeToFull > 0
                ? Translation.tr("%1 to full").arg(root.formatDuration(Battery.timeToFull))
                : Translation.tr("Charging");
        if (Battery.isFull && Battery.isPluggedIn)
            return Translation.tr("Full");
        if (Battery.isPluggedIn)
            return Translation.tr("Plugged in");
        if (Battery.timeToEmpty > 0)
            return Translation.tr("%1 left").arg(root.formatDuration(Battery.timeToEmpty));
        return Translation.tr("On battery");
    }

    // ---------------------------------------------------------------- live state bindings
    property var brightnessMonitor: Brightness.getMonitorForScreen(root.QsWindow.window?.screen)
    property bool colorPickerAvailable: false
    property bool _pickerChecked: false
    Process {
        running: root.panelVisible && !root._pickerChecked
        command: ["sh", "-c", "command -v hyprpicker >/dev/null 2>&1"]
        onExited: exitCode => {
            root._pickerChecked = true;
            root.colorPickerAvailable = (exitCode === 0);
        }
    }

    // Handed to SidebarRight.qml so the timer survives panel unload and waits past the 400ms close animation.
    signal delayedToolRequested(string tool)

    // Calendar state (today + week strip + month page selection)
    readonly property date today: {
        const d = DateTime.clock.date;
        return new Date(d.getFullYear(), d.getMonth(), d.getDate());
    }
    property int monthShift: 0
    property int selectedDay: today.getDate()
    readonly property var currentMonthLayout: CalendarLayout.getCalendarLayout(today, true)
    readonly property int todayRow: {
        for (let r = 0; r < 6; r++)
            for (let c = 0; c < 7; c++)
                if (currentMonthLayout[r][c].today === 1)
                    return r;
        return 0;
    }
    readonly property var viewingDate: CalendarLayout.getDateInXMonthsTime(monthShift, today)
    readonly property var viewingLayout: CalendarLayout.getCalendarLayout(viewingDate, monthShift === 0)

    // Live derived state words for the 8-cell grid
    readonly property bool wifiOn: Network.wifiRadioPending ? Network.wifiRadioWanted : Network.wifiEnabled
    readonly property bool wifiAvailable: Network.ethernet || Network.wifiDevice.length > 0 || !Network.devicesKnown
    readonly property string wifiValue: !root.wifiAvailable
        ? Translation.tr("No adapter")
        : Network.ethernet ? Translation.tr("Wired")
        : Network.wifiConnecting ? Translation.tr("Connecting…")
        : !root.wifiOn ? Translation.tr("Off")
        : Network.networkName.length > 0 ? Network.networkName : Translation.tr("Not connected")

    readonly property string btValue: !BluetoothStatus.available
        ? Translation.tr("No adapter")
        : BluetoothStatus.enabled ? Translation.tr("On") : Translation.tr("Off")
    readonly property string btDevice: BluetoothStatus.enabled && BluetoothStatus.firstActiveDevice
        ? (BluetoothStatus.firstActiveDevice.name ?? "") + (BluetoothStatus.activeDeviceCount > 1 ? ` +${BluetoothStatus.activeDeviceCount - 1}` : "")
        : ""

    readonly property string vpnValue: Vpn.busy
        ? (Vpn.active ? Translation.tr("Disconnecting…") : Translation.tr("Connecting…"))
        : Vpn.active ? Vpn.active.name
        : Vpn.connections.length > 0 ? Translation.tr("Off") : Translation.tr("None set up")

    readonly property string nightLightValue: !Hyprsunset.temperatureActive
        ? Translation.tr("Off")
        : Config.options.light.night.automatic ? Translation.tr("Until %1").arg(Hyprsunset.to) : Translation.tr("On")

    readonly property string powerModeValue: !PowerMode.available
        ? Translation.tr("Unavailable")
        : Translation.tr(PowerMode.labelOf(PowerMode.current))

    readonly property bool micAvailable: (Audio.source?.audio ?? null) !== null
    readonly property bool micMuted: Audio.source?.audio?.muted ?? true
    readonly property string micValue: !root.micAvailable
        ? Translation.tr("No mic")
        : root.micMuted ? Translation.tr("Muted") : Translation.tr("On")
    readonly property string micApp: {
        if (!root.micAvailable || root.micMuted)
            return "";
        const apps = Audio.inputAppNodes.filter(n => ((n?.properties?.["application.name"] ?? "") + "").length > 0);
        return apps.length > 0 ? Audio.appNodeDisplayName(apps[0]) : "";
    }

    readonly property string activeTimerLine: {
        if (TimerService.countdownRunning)
            return `${Translation.tr("Timer")} · ${TimerService.formatSeconds(TimerService.countdownSecondsLeft)} ${Translation.tr("left")}`;
        if (TimerService.countdownPaused)
            return `${Translation.tr("Timer")} · ${Translation.tr("paused")} ${TimerService.formatSeconds(TimerService.countdownSecondsLeft)}`;
        if (TimerService.pomodoroRunning)
            return `${TimerService.pomodoroBreak ? Translation.tr("Break") : Translation.tr("Focus")} · ${TimerService.formatSeconds(TimerService.pomodoroSecondsLeft)}`;
        if (TimerService.pomodoroPaused)
            return `${TimerService.pomodoroBreak ? Translation.tr("Break") : Translation.tr("Focus")} · ${Translation.tr("paused")}`;
        if (TimerService.stopwatchRunning)
            return `${Translation.tr("Stopwatch")} · ${TimerService.formatSeconds(Math.floor(TimerService.stopwatchTime / 100))}`;
        if (TimerService.stopwatchTime > 0)
            return `${Translation.tr("Stopwatch")} · ${Translation.tr("paused")} ${TimerService.formatSeconds(Math.floor(TimerService.stopwatchTime / 100))}`;
        return "";
    }

    // Active sub-page header metadata (uses displayPageFlag so title/action stay intact while gliding Back)
    readonly property string pageTitle: displayPageFlag === "showWifiDialog" ? Translation.tr("Wi-Fi")
        : displayPageFlag === "showBluetoothDialog" ? Translation.tr("Bluetooth")
        : displayPageFlag === "showVpn" ? Translation.tr("VPN")
        : displayPageFlag === "showNightLightDialog" ? Translation.tr("Night light")
        : displayPageFlag === "showPowerModeDialog" ? Translation.tr("Power mode")
        : displayPageFlag === "showAudioOutputDialog" ? Translation.tr("Sound")
        : displayPageFlag === "showAudioInputDialog" ? Translation.tr("Microphone")
        : displayPageFlag === "showCalendarPage" ? root.viewingDate.toLocaleDateString(Qt.locale(), "MMMM")
        : displayPageFlag === "showTimerPage" ? Translation.tr("Timer")
        : ""

    readonly property string pageActionText: {
        const p = root.displayPageFlag;
        if (p === "showWifiDialog")
            return Network.wifiDevice.length > 0 ? (root.wifiOn ? Translation.tr("Turn off") : Translation.tr("Turn on")) : "";
        if (p === "showBluetoothDialog")
            return BluetoothStatus.available ? (BluetoothStatus.enabled ? Translation.tr("Turn off") : Translation.tr("Turn on")) : "";
        if (p === "showVpn")
            return Vpn.busy ? "" : (Vpn.connected ? Translation.tr("Disconnect") : "");
        if (p === "showNightLightDialog")
            return Hyprsunset.temperatureActive ? Translation.tr("Turn off") : Translation.tr("Turn on");
        if (p === "showPowerModeDialog")
            return PowerMode.charging ? Translation.tr("On charger") : Translation.tr("On battery");
        if (p === "showAudioOutputDialog")
            return Audio.sink?.audio ? (Audio.sink.audio.muted ? Translation.tr("Unmute") : Translation.tr("Mute")) : "";
        if (p === "showAudioInputDialog")
            return Audio.source?.audio ? (Audio.source.audio.muted ? Translation.tr("Unmute") : Translation.tr("Mute")) : "";
        if (p === "showCalendarPage")
            return CalendarLayout.getDateInXMonthsTime(root.monthShift + 1, root.today).toLocaleDateString(Qt.locale(), "MMM");
        return "";
    }

    readonly property string pagePrevText: displayPageFlag === "showCalendarPage"
        ? CalendarLayout.getDateInXMonthsTime(root.monthShift - 1, root.today).toLocaleDateString(Qt.locale(), "MMM")
        : ""

    readonly property bool pageActionInteractive: showWifiDialog || showBluetoothDialog
        || (showVpn && Vpn.connected && !Vpn.busy)
        || showNightLightDialog || showAudioOutputDialog || showAudioInputDialog || showCalendarPage

    function triggerPageAction() {
        if (showWifiDialog && Network.wifiDevice.length > 0) {
            Network.enableWifi(!root.wifiOn);
        } else if (showBluetoothDialog && BluetoothStatus.available) {
            bluetoothSectionLoader.item?.toggleAdapterPower();
        } else if (showVpn && Vpn.connected && !Vpn.busy) {
            Vpn.disconnect();
        } else if (showNightLightDialog) {
            nightLightSectionLoader.item?.toggleNightLight();
        } else if (showAudioOutputDialog && Audio.sink?.audio) {
            Audio.toggleMute();
        } else if (showAudioInputDialog && Audio.source?.audio) {
            Audio.toggleMicMute();
        } else if (showCalendarPage) {
            root.monthShift += 1;
        }
    }

    readonly property string pageSettingsLabel: displayPageFlag === "showWifiDialog" ? Translation.tr("Wi-Fi settings")
        : displayPageFlag === "showBluetoothDialog" ? Translation.tr("Bluetooth settings")
        : displayPageFlag === "showVpn" ? Translation.tr("Network settings")
        : displayPageFlag === "showNightLightDialog" ? Translation.tr("Display settings")
        : displayPageFlag === "showPowerModeDialog" ? Translation.tr("Battery settings")
        : (displayPageFlag === "showAudioOutputDialog" || displayPageFlag === "showAudioInputDialog") ? Translation.tr("Sound settings")
        : ""

    readonly property string pageSettingsKey: (showWifiDialog || showVpn) ? "network"
        : showBluetoothDialog ? "bluetooth"
        : (showNightLightDialog || showPowerModeDialog) ? "display"
        : (showAudioOutputDialog || showAudioInputDialog) ? "sound"
        : ""

    implicitWidth: sidebarWidth
    readonly property real footReserve: footRow.height + (footPicture.visible ? footPicture.height + 10 : 24) + 8
    readonly property real subNaturalHeight: subSheetCol.implicitHeight + root.sheetPad * 2 + 24
    readonly property real activeBodyNeed: (root.hasOpenPage ? subNaturalHeight : mainPageColumn.implicitHeight + 24)
    readonly property real targetPanelHeight: Math.min(Math.max(activeBodyNeed + footReserve, 490), root.maxHeight)
    implicitHeight: targetPanelHeight
    Behavior on implicitHeight {
        enabled: root.panelVisible
        NumberAnimation {
            duration: S.DS.dur(260)
            easing.type: Easing.OutCubic
        }
    }

    // ---------------------------------------------------------------- Warm Borderless Tacit Glass Panel
    Item {
        id: panelFrame
        anchors.fill: parent
        readonly property bool touchesTopEdge: {
            const win = root.QsWindow.window;
            const sh = win?.screen?.height ?? 0;
            return sh > 0 && root.height >= sh - 4;
        }

        DockedRect {
            id: dockedBg
            anchors.fill: parent
            edge: panelFrame.touchesTopEdge ? "right" : "bottom-right"
            cornerRadius: 24
            fillet: 12
            color: S.DS.panelGround
            borderWidth: 0
            borderColor: "transparent"
        }

        // Scrollable page body above the pinned Plane -1 footer & media bar
        StyledFlickable {
            id: body
            focus: true
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: footRow.top
            anchors.bottomMargin: 8
            contentHeight: root.hasOpenPage ? (subPageColumn.implicitHeight + 24) : (mainPageColumn.implicitHeight + 24)
            interactive: contentHeight > height
            clip: true

            // Esc closes an open detail sub-page first; on the main page it bubbles up to SidebarRight.qml to close the panel.
            Keys.onPressed: event => {
                if (event.key === Qt.Key_Escape) {
                    if (root.hasOpenPage) {
                        root.closePages();
                        event.accepted = true;
                    }
                }
            }

            // ============================================================ MAIN PAGE
            Column {
                id: mainPageColumn
                visible: !root.hasOpenPage || root.drillProgress < 0.49
                enabled: !root.hasOpenPage
                x: root.sheetMargin - Math.round(Math.min(1, root.drillProgress / 0.50) * 12)
                y: 14
                width: root.sheetWidth
                spacing: 10
                opacity: root.mainPageOpacity

                // ---------------------------------------- Plane -1 Architectural Header (aligned on unified 24px rail)
                Column {
                    x: root.sheetPad
                    width: root.innerWidth
                    spacing: 10

                    Item {
                        width: parent.width
                        height: Math.max(dateHeadingBtn.implicitHeight, Battery.available ? battColumn.implicitHeight : 0)

                        Item {
                            id: dateHeadingBtn
                            x: 0
                            width: parent.width - (Battery.available ? battColumn.width + 14 : 0)
                            implicitHeight: weekdayText.implicitHeight + dateLineText.implicitHeight + 2
                            height: implicitHeight
                            activeFocusOnTab: true

                            HoverHandler { id: dateHover; cursorShape: Qt.PointingHandCursor }
                            TapHandler {
                                onTapped: {
                                    S.DS.markPointer();
                                    root.monthShift = 0;
                                    root.selectedDay = root.today.getDate();
                                    root.showCalendarPage = true;
                                }
                            }
                            Keys.onPressed: event => {
                                S.DS.keyboardNavActive = true;
                                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                                    root.monthShift = 0;
                                    root.selectedDay = root.today.getDate();
                                    root.showCalendarPage = true;
                                    event.accepted = true;
                                }
                            }
                            Accessible.role: Accessible.Button
                            Accessible.name: `${weekdayText.text} ${dateLineText.text}`

                            S.MaterialSurface {
                                anchors.fill: parent
                                anchors.leftMargin: -6
                                anchors.rightMargin: -6
                                role: 1
                                radius: S.DS.rControl
                                hovered: dateHover.hovered
                                fillColor: dateHover.hovered ? S.DS.washHover : "transparent"
                            }

                            S.TText {
                                id: weekdayText
                                x: 0; y: 0
                                width: parent.width
                                elide: Text.ElideRight
                                text: Qt.locale().toString(DateTime.clock.date, "dddd")
                                role: "display"
                                size: 30
                                wght: 380
                                scalable: false
                                ink: dateHover.hovered ? "accent" : "main"
                            }
                            S.TText {
                                id: dateLineText
                                x: 0; y: weekdayText.implicitHeight - 4
                                width: parent.width
                                elide: Text.ElideRight
                                text: Qt.locale().toString(DateTime.clock.date, "d MMMM")
                                role: "display"
                                size: 18
                                wght: 400
                                scalable: false
                                ink: "sec"
                            }
                            S.TFocusRing {
                                shown: dateHeadingBtn.activeFocus
                                corner: S.DS.rControl
                            }
                        }

                        Column {
                            id: battColumn
                            visible: Battery.available
                            anchors.right: parent.right
                            anchors.rightMargin: 0
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 4

                            Row {
                                anchors.right: parent.right
                                spacing: 4

                                S.TGlyph {
                                    visible: Battery.isCharging
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "bolt"
                                    size: 14
                                    ink: "accent"
                                }

                                S.TText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: `${Math.round(Battery.percentage * 100)}%`
                                    role: "section"
                                    size: 20
                                    wght: 480
                                    tabular: true
                                    scalable: false
                                    ink: Battery.isLowAndNotCharging ? "risk" : "main"
                                }
                            }

                            Rectangle {
                                anchors.right: parent.right
                                width: 68
                                height: 4
                                radius: 2
                                color: S.DS.washWell

                                Rectangle {
                                    height: parent.height
                                    radius: 2
                                    width: Math.max(4, Math.round(parent.width * Math.max(0, Math.min(1, Battery.percentage))))
                                    color: Battery.isLowAndNotCharging ? S.DS.risk : S.DS.accent
                                }
                            }

                            S.TText {
                                anchors.right: parent.right
                                text: root.batteryStatusText()
                                role: "meta"
                                size: 13
                                wght: 420
                                ink: Battery.isLowAndNotCharging ? "risk" : "meta"
                            }
                        }
                    }

                    // Frameless editorial 7-day calendar strip directly on the monolithic panel ground
                    Item {
                        width: parent.width
                        height: 54

                        Row {
                            id: weekStrip
                            anchors.fill: parent
                            spacing: 2

                            Repeater {
                                model: 7
                                delegate: Item {
                                    id: dayItem
                                    required property int index
                                    readonly property var cellData: root.currentMonthLayout[root.todayRow][dayItem.index]
                                    readonly property bool isToday: cellData.today === 1
                                    readonly property string dayInitial: Translation.tr(CalendarLayout.weekDays[dayItem.index].day).slice(0, 1)
                                    width: (weekStrip.width - 12) / 7
                                    height: weekStrip.height
                                    activeFocusOnTab: true

                                    HoverHandler { id: dayHover; cursorShape: Qt.PointingHandCursor }
                                    TapHandler {
                                        onTapped: {
                                            S.DS.markPointer();
                                            root.monthShift = dayItem.cellData.today === -1 ? (dayItem.cellData.day > 15 ? -1 : 1) : 0;
                                            root.selectedDay = dayItem.cellData.day;
                                            root.showCalendarPage = true;
                                        }
                                    }
                                    Keys.onPressed: event => {
                                        S.DS.keyboardNavActive = true;
                                        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                                            root.monthShift = dayItem.cellData.today === -1 ? (dayItem.cellData.day > 15 ? -1 : 1) : 0;
                                            root.selectedDay = dayItem.cellData.day;
                                            root.showCalendarPage = true;
                                            event.accepted = true;
                                        }
                                    }
                                    Accessible.role: Accessible.Button
                                    Accessible.name: `${dayItem.dayInitial} ${dayItem.cellData.day}`

                                    S.MaterialSurface {
                                        anchors.fill: parent
                                        role: 1
                                        radius: S.DS.rThumb
                                        hovered: dayHover.hovered
                                        fillColor: dayItem.isToday
                                            ? (dayHover.hovered ? S.DS.washHover : S.DS.washActive)
                                            : (dayHover.hovered ? S.DS.washSubtle : "transparent")
                                        edgeColor: "transparent"
                                    }

                                    S.TText {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        y: 2
                                        text: dayItem.dayInitial
                                        role: "meta"
                                        size: 13
                                        wght: 500
                                        scalable: false
                                        ink: dayItem.isToday ? "accent" : "meta"
                                    }
                                    S.TText {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        y: 18
                                        text: String(dayItem.cellData.day)
                                        role: "row"
                                        size: 15
                                        wght: dayItem.isToday ? 600 : 440
                                        tabular: true
                                        scalable: false
                                        ink: dayItem.isToday ? "main"
                                            : dayHover.hovered ? "main"
                                            : dayItem.cellData.today === 0 ? "sec" : "faint"
                                    }
                                    Rectangle {
                                        visible: dayItem.isToday
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        y: 41
                                        width: 4
                                        height: 4
                                        radius: 2
                                        color: S.DS.accent
                                    }
                                    S.TFocusRing {
                                        shown: dayItem.activeFocus
                                        corner: S.DS.rCard - 2
                                    }
                                }
                            }
                        }
                    }

                    // Active timer pill when a timer, focus session, or stopwatch is live
                    Item {
                        id: liveTimerPill
                        visible: root.activeTimerLine.length > 0
                        width: parent.width
                        height: visible ? 34 : 0
                        activeFocusOnTab: visible

                        HoverHandler { id: timerBarHover; cursorShape: Qt.PointingHandCursor }
                        TapHandler {
                            onTapped: {
                                S.DS.markPointer();
                                root.showTimerPage = true;
                            }
                        }
                        Keys.onPressed: event => {
                            S.DS.keyboardNavActive = true;
                            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                                root.showTimerPage = true;
                                event.accepted = true;
                            }
                        }
                        Accessible.role: Accessible.Button
                        Accessible.name: root.activeTimerLine

                        S.MaterialSurface {
                            anchors.fill: parent
                            role: 1
                            radius: S.DS.rControl
                            hovered: timerBarHover.hovered
                            fillColor: timerBarHover.hovered ? S.DS.washHover : S.DS.washTray
                            edgeColor: "transparent"
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 8

                            S.TGlyph {
                                text: "timer"
                                size: 16
                                ink: "accent"
                            }
                            S.TText {
                                Layout.fillWidth: true
                                text: root.activeTimerLine
                                role: "row"
                                size: 13
                                wght: 500
                                tabular: true
                                ink: "main"
                                elide: Text.ElideRight
                            }
                            S.TGlyph {
                                visible: timerBarHover.hovered || liveTimerPill.activeFocus
                                text: "chevron_right"
                                size: 16
                                ink: "meta"
                            }
                        }

                        S.TFocusRing {
                            shown: liveTimerPill.activeFocus
                            corner: S.DS.rControl
                        }
                    }
                }

                // ---------------------------------------- Monolithic Control Body (zero nested floating box)
                Item {
                    id: mainSheet
                    width: parent.width
                    implicitHeight: mainSheetCol.implicitHeight + 8

                    Column {
                        id: mainSheetCol
                        x: root.sheetPad
                        y: 4
                        width: root.innerWidth
                        spacing: 16

                        // ---------------- 2x2 Primary State Tiles (Tacit 1.2 rhythm: 4 spacious borderless rounded tiles)
                        Grid {
                            id: stateGrid
                            width: parent.width
                            columns: 2
                            rowSpacing: 8
                            columnSpacing: 8

                            // 1. Wi-Fi (choice -> opens detail page)
                            StateCell {
                                width: root.cellWidth
                                icon: Network.ethernet ? "lan" : root.wifiOn ? "wifi" : "wifi_off"
                                label: Translation.tr("Wi-Fi")
                                value: root.wifiValue
                                on: Network.ethernet || (root.wifiOn && Network.networkName.length > 0)
                                available: root.wifiAvailable
                                choice: true
                                hasPage: true
                                onPageRequested: root.showWifiDialog = true
                                onToggleRequested: if (Network.wifiDevice.length > 0) Network.toggleWifi()
                            }

                            // 2. Bluetooth (on/off switch -> toggles on click; label/alt opens detail page)
                            StateCell {
                                width: root.cellWidth
                                icon: BluetoothStatus.connected ? "bluetooth_connected" : BluetoothStatus.enabled ? "bluetooth" : "bluetooth_disabled"
                                label: Translation.tr("Bluetooth")
                                value: root.btValue
                                device: root.btDevice
                                act: BluetoothStatus.enabled ? Translation.tr("Turn off") : Translation.tr("Turn on")
                                on: BluetoothStatus.enabled
                                available: BluetoothStatus.available
                                choice: false
                                hasPage: true
                                onToggleRequested: BluetoothStatus.togglePower()
                                onPageRequested: root.showBluetoothDialog = true
                            }

                            // 3. VPN (choice -> opens detail page)
                            StateCell {
                                width: root.cellWidth
                                icon: Vpn.connected ? "vpn_key" : "vpn_key_off"
                                label: Translation.tr("VPN")
                                value: root.vpnValue
                                on: Vpn.connected
                                available: true
                                choice: true
                                hasPage: true
                                onPageRequested: root.showVpn = true
                                onToggleRequested: {
                                    if (Vpn.connected)
                                        Vpn.disconnect();
                                    else if (Vpn.autoVpn.length > 0)
                                        Vpn.connect(Vpn.autoVpn);
                                    else if (Vpn.connections.length > 0)
                                        Vpn.connect(Vpn.connections[0].name);
                                }
                            }

                            // 4. Night light (choice -> opens detail page)
                            StateCell {
                                width: root.cellWidth
                                icon: Config.options.light.night.automatic ? "night_sight_auto" : "dark_mode"
                                label: Translation.tr("Night light")
                                value: root.nightLightValue
                                on: Hyprsunset.temperatureActive
                                available: true
                                choice: true
                                hasPage: true
                                onPageRequested: root.showNightLightDialog = true
                                onToggleRequested: Hyprsunset.toggleTemperature()
                            }
                        }

                        // ---------------- Compact Restraint Quick-Toggle Strip (original 1.2 understated 36px discs + labels)
                        RowLayout {
                            id: quickStrip
                            width: parent.width
                            spacing: 4

                            Column {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 1
                                spacing: 5
                                QuickCircle {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    pillHeight: 36
                                    icon: root.micMuted ? "mic_off" : "mic"
                                    tooltip: `${Translation.tr("Microphone")} · ${root.micValue}`
                                    active: root.micAvailable && !root.micMuted
                                    enabled: root.micAvailable
                                    onActivated: Audio.toggleMicMute()
                                    onAlternateActivated: root.showAudioInputDialog = true
                                }
                                S.TText {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: Translation.tr("Mic")
                                    role: "meta"
                                    size: 12
                                    wght: (root.micAvailable && !root.micMuted) ? 540 : 440
                                    ink: !root.micAvailable ? "faint" : !root.micMuted ? "main" : "meta"
                                }
                            }
                            Column {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 1
                                spacing: 5
                                QuickCircle {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    pillHeight: 36
                                    icon: Notifications.silent ? "do_not_disturb_on" : "notifications"
                                    tooltip: `${Translation.tr("Do not disturb")} · ${Notifications.silent ? Translation.tr("On") : Translation.tr("Off")}`
                                    active: Notifications.silent
                                    onActivated: Notifications.silent = !Notifications.silent
                                }
                                S.TText {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: Translation.tr("Quiet")
                                    role: "meta"
                                    size: 12
                                    wght: Notifications.silent ? 540 : 440
                                    ink: Notifications.silent ? "main" : "meta"
                                }
                            }
                            Column {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 1
                                spacing: 5
                                QuickCircle {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    pillHeight: 36
                                    icon: "coffee"
                                    tooltip: `${Translation.tr("Keep awake")} · ${Idle.inhibit ? Translation.tr("On") : Translation.tr("Off")}`
                                    active: Idle.inhibit
                                    onActivated: Idle.toggleInhibit()
                                }
                                S.TText {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: Translation.tr("Awake")
                                    role: "meta"
                                    size: 12
                                    wght: Idle.inhibit ? 540 : 440
                                    ink: Idle.inhibit ? "main" : "meta"
                                }
                            }
                            Column {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 1
                                spacing: 5
                                QuickCircle {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    pillHeight: 36
                                    icon: PowerMode.glyphOf(PowerMode.current)
                                    tooltip: `${Translation.tr("Power mode")} · ${root.powerModeValue}`
                                    active: PowerMode.available && PowerMode.current !== "balanced"
                                    enabled: PowerMode.available
                                    onActivated: root.showPowerModeDialog = true
                                    onAlternateActivated: if (PowerMode.available) PowerMode.cycleCurrent()
                                }
                                S.TText {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: Translation.tr("Power")
                                    role: "meta"
                                    size: 12
                                    wght: (PowerMode.available && PowerMode.current !== "balanced") ? 540 : 440
                                    ink: !PowerMode.available ? "faint" : PowerMode.current !== "balanced" ? "main" : "meta"
                                }
                            }
                        }

                        // ---------------- Sound & Brightness Levels (frameless directly on the panel ground)
                        Item {
                            width: parent.width
                            implicitHeight: levelsBlock.implicitHeight + 8

                            Column {
                                id: levelsBlock
                                anchors.left: parent.left
                                anchors.right: parent.right
                                y: 4
                                spacing: 10

                                Column {
                                    width: parent.width
                                    visible: root.brightnessMonitor?.ready ?? false
                                    spacing: 4

                                    LevelHead {
                                        width: parent.width
                                        icon: "light_mode"
                                        label: Translation.tr("Brightness")
                                        valueText: `${Math.round((root.brightnessMonitor?.brightness ?? 0) * 100)}%`
                                        hasPage: false
                                    }

                                    LineSlider {
                                        width: parent.width
                                        showGlyph: false
                                        glyph: "light_mode"
                                        label: Translation.tr("Brightness")
                                        visible: root.brightnessMonitor?.ready ?? false
                                        value: root.brightnessMonitor?.brightness ?? 0
                                        onMoved: v => {
                                            if (Hyprsunset.gamma !== 100 && (root.brightnessMonitor?.brightness ?? 1) < 0.01)
                                                Hyprsunset.setGamma(100);
                                            root.brightnessMonitor?.setBrightness(Math.max(0.02, v));
                                        }
                                    }
                                }

                                Column {
                                    width: parent.width
                                    spacing: 4

                                    LevelHead {
                                        width: parent.width
                                        icon: (Audio.sink?.audio?.muted ?? false) ? "volume_off"
                                            : ((Audio.sink?.audio?.volume ?? 0) < 0.34 ? "volume_down" : "volume_up")
                                        label: Translation.tr("Sound")
                                        where: Audio.sink ? Audio.friendlyDeviceName(Audio.sink) : Translation.tr("No output")
                                        valueText: Audio.sink?.audio ? `${Math.round((Audio.sink.audio.volume ?? 0) * 100)}%` : ""
                                        hasPage: true
                                        onActivated: root.showAudioOutputDialog = true
                                    }

                                    LineSlider {
                                        width: parent.width
                                        showGlyph: false
                                        glyph: (Audio.sink?.audio?.muted ?? false) ? "volume_off"
                                            : ((Audio.sink?.audio?.volume ?? 0) < 0.34 ? "volume_down" : "volume_up")
                                        label: Translation.tr("Volume")
                                        value: Audio.sink?.audio?.volume ?? 0
                                        enabled: Audio.sink?.audio != null
                                        onMoved: v => {
                                            if (Audio.sink?.audio) {
                                                Audio.setVolume(v);
                                                if (v > 0 && Audio.sink.audio.muted)
                                                    Audio.sink.audio.muted = false;
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // ---------------- Compact Restraint Everyday Tools Row (original 1.2 crisp 34px discs)
                        RowLayout {
                            id: toolsGrid
                            width: parent.width
                            spacing: 0

                            QuickCircle {
                                pillHeight: 34
                                icon: "screenshot_region"
                                tooltip: Translation.tr("Take screenshot")
                                onActivated: {
                                    GlobalStates.sidebarRightOpen = false;
                                    root.delayedToolRequested("screenshot");
                                }
                            }
                            Item { Layout.fillWidth: true }
                            QuickCircle {
                                pillHeight: 34
                                icon: Persistent.states.record.enable ? "stop_circle" : "screen_record"
                                tooltip: IslandController.recordStopping ? Translation.tr("Saving…")
                                    : Persistent.states.record.enable ? Translation.tr("Stop recording") : Translation.tr("Record screen")
                                active: Persistent.states.record.enable
                                enabled: !IslandController.recordStopping
                                onActivated: {
                                    GlobalStates.sidebarRightOpen = false;
                                    IslandController.openRecordSoon();
                                }
                            }
                            Item { Layout.fillWidth: true }
                            QuickCircle {
                                pillHeight: 34
                                icon: "colorize"
                                tooltip: Translation.tr("Pick a colour")
                                enabled: root.colorPickerAvailable
                                onActivated: {
                                    GlobalStates.sidebarRightOpen = false;
                                    root.delayedToolRequested("colorpicker");
                                }
                            }
                            Item { Layout.fillWidth: true }
                            QuickCircle {
                                pillHeight: 34
                                icon: "imagesmode"
                                tooltip: Translation.tr("Set wallpaper")
                                active: GlobalStates.wallpaperSelectorOpen
                                onActivated: {
                                    GlobalStates.sidebarRightOpen = false;
                                    GlobalStates.wallpaperSelectorOpen = !GlobalStates.wallpaperSelectorOpen;
                                }
                            }
                            Item { Layout.fillWidth: true }
                            QuickCircle {
                                pillHeight: 34
                                icon: "timer"
                                tooltip: root.activeTimerLine.length > 0 ? root.activeTimerLine : Translation.tr("Timer")
                                active: TimerService.countdownRunning || TimerService.pomodoroRunning || TimerService.stopwatchRunning
                                onActivated: root.showTimerPage = true
                            }
                            Item { Layout.fillWidth: true }
                            QuickCircle {
                                pillHeight: 34
                                icon: "browse_activity"
                                tooltip: Translation.tr("Activity")
                                onActivated: {
                                    GlobalStates.sidebarRightOpen = false;
                                    Session.launchTaskManager();
                                }
                            }
                            Item { Layout.fillWidth: true }
                            QuickCircle {
                                pillHeight: 34
                                icon: GlobalStates.oskOpen ? "keyboard_hide" : "keyboard"
                                tooltip: GlobalStates.oskOpen ? Translation.tr("Hide keyboard") : Translation.tr("Show keyboard")
                                active: GlobalStates.oskOpen
                                onActivated: GlobalStates.oskOpen = !GlobalStates.oskOpen
                            }
                        }
                    }
                }
            }

            // ============================================================ DETAIL SUB-PAGE (monolithic panel surface)
            ColumnLayout {
                id: subPageColumn
                visible: root.hasOpenPage || root.drillProgress > 0.51
                enabled: root.hasOpenPage
                x: root.sheetMargin + Math.round(Math.max(0, (1.0 - root.drillProgress) / 0.50) * 12)
                y: 12
                width: root.sheetWidth
                spacing: 0
                opacity: root.subPageOpacity

                Item {
                    Layout.fillWidth: true
                    implicitHeight: Math.max(subSheetCol.implicitHeight + root.sheetPad * 2, Math.max(0, body.height - 20))

                    ColumnLayout {
                        id: subSheetCol
                        x: root.sheetPad
                        y: root.sheetPad
                        width: root.innerWidth
                        spacing: 0

                        PageHead {
                            Layout.fillWidth: true
                            title: root.pageTitle
                            stateText: root.pageActionText
                            prevText: root.pagePrevText
                            stateInteractive: root.pageActionInteractive
                            onBackClicked: root.closePages()
                            onStateClicked: root.triggerPageAction()
                            onPrevClicked: if (root.showCalendarPage) root.monthShift -= 1
                            onTitleClicked: if (root.showCalendarPage && root.monthShift !== 0) { root.monthShift = 0; root.selectedDay = root.today.getDate(); }
                        }

                        Item { Layout.preferredHeight: 12 }

                        Loader {
                            Layout.fillWidth: true
                            active: root.displayPageFlag === "showWifiDialog"
                            visible: active
                            sourceComponent: Component {
                                WifiSection {
                                    embedded: true
                                    shown: root.showWifiDialog
                                    displayed: root.displayPageFlag === "showWifiDialog"
                                    onFocusRestoreRequested: body.forceActiveFocus()
                                }
                            }
                        }
                        Loader {
                            id: bluetoothSectionLoader
                            Layout.fillWidth: true
                            active: root.displayPageFlag === "showBluetoothDialog"
                            visible: active
                            sourceComponent: Component {
                                BluetoothSection {
                                    embedded: true
                                    shown: root.showBluetoothDialog
                                    displayed: root.displayPageFlag === "showBluetoothDialog"
                                }
                            }
                        }
                        Loader {
                            Layout.fillWidth: true
                            active: root.displayPageFlag === "showVpn"
                            visible: active
                            sourceComponent: Component {
                                VpnSection {
                                    embedded: true
                                    shown: root.showVpn
                                    displayed: root.displayPageFlag === "showVpn"
                                }
                            }
                        }
                        Loader {
                            id: nightLightSectionLoader
                            Layout.fillWidth: true
                            active: root.displayPageFlag === "showNightLightDialog"
                            visible: active
                            sourceComponent: Component {
                                NightLightSection {
                                    embedded: true
                                    shown: root.showNightLightDialog
                                    displayed: root.displayPageFlag === "showNightLightDialog"
                                }
                            }
                        }
                        Loader {
                            Layout.fillWidth: true
                            active: root.displayPageFlag === "showPowerModeDialog"
                            visible: active
                            sourceComponent: Component {
                                PowerModeSection {
                                    embedded: true
                                    shown: root.showPowerModeDialog
                                    displayed: root.displayPageFlag === "showPowerModeDialog"
                                }
                            }
                        }
                        Loader {
                            Layout.fillWidth: true
                            active: root.displayPageFlag === "showAudioOutputDialog"
                            visible: active
                            sourceComponent: Component {
                                AudioSection {
                                    input: false
                                    embedded: true
                                    shown: root.showAudioOutputDialog
                                    displayed: root.displayPageFlag === "showAudioOutputDialog"
                                }
                            }
                        }
                        Loader {
                            Layout.fillWidth: true
                            active: root.displayPageFlag === "showAudioInputDialog"
                            visible: active
                            sourceComponent: Component {
                                AudioSection {
                                    input: true
                                    embedded: true
                                    shown: root.showAudioInputDialog
                                    displayed: root.displayPageFlag === "showAudioInputDialog"
                                }
                            }
                        }

                        // ---------------------------------------- Calendar month sub-page (lazy-loaded on drill-in)
                        Loader {
                            Layout.fillWidth: true
                            active: root.displayPageFlag === "showCalendarPage"
                            visible: active
                            sourceComponent: Component {
                                ColumnLayout {
                                    spacing: 12

                            Item {
                                Layout.fillWidth: true
                                implicitHeight: calGrid.implicitHeight + 16

                                S.MaterialSurface {
                                    anchors.fill: parent
                                    role: 0
                                    radius: S.DS.rGroup
                                    fillColor: S.DS.washWell
                                    edgeColor: "transparent"
                                }

                                Grid {
                                    id: calGrid
                                    x: 8; y: 8
                                    width: parent.width - 16
                                    columns: 7
                                    rowSpacing: 4
                                    columnSpacing: 0

                                    Repeater {
                                        model: CalendarLayout.weekDays
                                        delegate: S.TText {
                                            required property var modelData
                                            width: calGrid.width / 7
                                            height: 24
                                            horizontalAlignment: Text.AlignHCenter
                                            verticalAlignment: Text.AlignVCenter
                                            text: Translation.tr(modelData.day).slice(0, 1)
                                            role: "meta"
                                            size: 13
                                            wght: 500
                                            scalable: false
                                            ink: "meta"
                                        }
                                    }

                                    Repeater {
                                        model: 42
                                        delegate: Item {
                                            id: mDay
                                            required property int index
                                            readonly property int r: Math.floor(index / 7)
                                            readonly property int c: index % 7
                                            readonly property var d: root.viewingLayout[r][c]
                                            readonly property bool isToday: d.today === 1
                                            readonly property bool inMonth: d.today >= 0
                                            readonly property bool isSelected: inMonth && d.day === root.selectedDay
                                            width: calGrid.width / 7
                                            height: 36
                                            activeFocusOnTab: inMonth

                                            HoverHandler { id: mDayHover; enabled: mDay.inMonth; cursorShape: Qt.PointingHandCursor }
                                            TapHandler {
                                                enabled: mDay.inMonth
                                                onTapped: {
                                                    S.DS.markPointer();
                                                    root.selectedDay = mDay.d.day;
                                                }
                                            }
                                            Keys.onPressed: event => {
                                                S.DS.keyboardNavActive = true;
                                                if (mDay.inMonth && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space)) {
                                                    root.selectedDay = mDay.d.day;
                                                    event.accepted = true;
                                                }
                                            }

                                            S.MaterialSurface {
                                                anchors.centerIn: parent
                                                width: 32
                                                height: 32
                                                role: 1
                                                radius: 16
                                                hovered: mDayHover.hovered
                                                fillColor: mDay.isToday
                                                    ? (mDayHover.hovered ? S.DS.washHover : S.DS.washActive)
                                                    : mDay.isSelected ? S.DS.washHover
                                                    : mDayHover.hovered ? S.DS.washSubtle
                                                    : "transparent"
                                                edgeColor: "transparent"
                                            }

                                            S.TText {
                                                anchors.centerIn: parent
                                                text: String(mDay.d.day)
                                                role: "row"
                                                size: 14
                                                wght: (mDay.isToday || mDay.isSelected) ? 600 : 440
                                                tabular: true
                                                scalable: false
                                                ink: mDay.isToday ? "accent"
                                                    : mDay.isSelected ? "main"
                                                    : mDay.inMonth ? "sec" : "faint"
                                            }
                                            S.TFocusRing {
                                                shown: mDay.activeFocus
                                                corner: S.DS.rControl
                                            }
                                        }
                                    }
                                }
                            }

                            S.TText {
                                Layout.topMargin: 2
                                text: {
                                    const y = root.viewingDate.getFullYear();
                                    const m = root.viewingDate.getMonth();
                                    const clamped = Math.max(1, Math.min(root.selectedDay, CalendarLayout.getMonthDays(m + 1, y)));
                                    return Qt.locale().toString(new Date(y, m, clamped), "dddd d MMMM");
                                }
                                role: "meta"
                                size: 13
                                wght: 520
                                ink: "meta"
                            }

                            // Quick-add reminder right from the Calendar sub-page
                            S.MaterialSurface {
                                id: addTaskBox
                                Layout.fillWidth: true
                                Layout.preferredHeight: 38
                                role: 0
                                radius: S.DS.rControl
                                fillColor: S.DS.washWell
                                edgeColor: "transparent"

                                function submitTask() {
                                    const text = addTaskInput.text.trim();
                                    if (text.length === 0 || Todo.broken)
                                        return;
                                    Todo.addTask(text);
                                    addTaskInput.text = "";
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 6
                                    spacing: 6

                                    TextInput {
                                        id: addTaskInput
                                        Layout.fillWidth: true
                                        Layout.alignment: Qt.AlignVCenter
                                        enabled: !Todo.broken
                                        color: S.DS.inkMain
                                        selectionColor: ColorUtils.transparentize(S.DS.accent, 0.65)
                                        selectedTextColor: S.DS.inkMain
                                        font.family: S.DS.fontMain
                                        font.pixelSize: 14
                                        clip: true
                                        selectByMouse: true
                                        renderType: Text.NativeRendering
                                        onAccepted: addTaskBox.submitTask()

                                        S.TText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            visible: addTaskInput.text.length === 0
                                            text: Translation.tr("Add a reminder…")
                                            size: 14
                                            ink: "faint"
                                        }
                                    }

                                    S.TButton {
                                        icon: "add"
                                        variant: addTaskInput.text.trim().length > 0 ? "primary" : "subtle"
                                        compact: true
                                        enabled: addTaskInput.text.trim().length > 0 && !Todo.broken
                                        tooltip: Translation.tr("Add reminder")
                                        onClicked: addTaskBox.submitTask()
                                    }
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 4
                                readonly property var openTasks: Todo.list.map((t, i) => Object.assign({}, t, { originalIndex: i })).filter(t => !t.done)

                                Repeater {
                                    model: parent.openTasks
                                    delegate: Item {
                                        id: taskItem
                                        required property var modelData
                                        Layout.fillWidth: true
                                        implicitHeight: Math.max(36, taskRow.implicitHeight + 8)

                                        S.MaterialSurface {
                                            anchors.fill: parent
                                            role: 1
                                            radius: S.DS.rControl
                                            hovered: taskHover.hovered
                                            fillColor: taskHover.hovered ? S.DS.washHover : "transparent"
                                        }
                                        HoverHandler { id: taskHover }

                                        RowLayout {
                                            id: taskRow
                                            anchors.fill: parent
                                            anchors.leftMargin: 8
                                            anchors.rightMargin: 4
                                            spacing: 8
                                            S.TText {
                                                Layout.fillWidth: true
                                                text: taskItem.modelData.content
                                                textFormat: Text.PlainText
                                                wrapMode: Text.WordWrap
                                                role: "row"
                                                size: 14
                                                ink: "main"
                                            }
                                            S.TButton {
                                                variant: "word"
                                                compact: true
                                                text: Translation.tr("Done")
                                                onClicked: Todo.markDone(taskItem.modelData.originalIndex)
                                            }
                                        }
                                    }
                                }

                                S.TText {
                                    visible: Todo.broken
                                    Layout.fillWidth: true
                                    text: Translation.tr("Could not read your reminders file. Nothing was changed.")
                                    wrapMode: Text.WordWrap
                                    role: "meta"
                                    size: 13
                                    ink: "risk"
                                }

                                S.TText {
                                    visible: !Todo.broken && parent.openTasks.length === 0
                                    text: Translation.tr("Nothing scheduled")
                                    role: "meta"
                                    size: 13
                                    ink: "meta"
                                }
                            }
                                }
                            }
                        }

                        // ---------------------------------------- Timer / Focus / Stopwatch sub-page (lazy-loaded on drill-in)
                        Loader {
                            Layout.fillWidth: true
                            active: root.displayPageFlag === "showTimerPage"
                            visible: active
                            sourceComponent: Component {
                                ColumnLayout {
                                    id: timerPageCol
                                    spacing: 14

                            readonly property bool hasCountdown: TimerService.countdownDuration > 0
                            readonly property real countdownProgress: hasCountdown
                                ? Math.max(0, Math.min(1, TimerService.countdownSecondsLeft / Math.max(1, TimerService.countdownDuration)))
                                : 0
                            readonly property real focusProgress: TimerService.pomodoroLapDuration > 0
                                ? Math.max(0, Math.min(1, TimerService.pomodoroSecondsLeft / Math.max(1, TimerService.pomodoroLapDuration)))
                                : 0
                            readonly property string focusPhaseLabel: TimerService.pomodoroLongBreak
                                ? Translation.tr("Long break")
                                : TimerService.pomodoroBreak
                                    ? Translation.tr("Short break")
                                    : Translation.tr("Focus · session %1 of %2").arg(TimerService.pomodoroCycle + 1).arg(Math.max(1, TimerService.cyclesBeforeLongBreak))

                            S.TSegmented {
                                Layout.alignment: Qt.AlignHCenter
                                model: [Translation.tr("Timer"), Translation.tr("Pomodoro"), Translation.tr("Stopwatch")]
                                currentIndex: root.timerTab
                                onActivated: idx => root.timerTab = idx
                            }

                            // ---------------- TAB 0: COUNTDOWN TIMER
                            ColumnLayout {
                                visible: root.timerTab === 0
                                Layout.fillWidth: true
                                spacing: 12

                                ColumnLayout {
                                    visible: !timerPageCol.hasCountdown
                                    Layout.fillWidth: true
                                    spacing: 12

                                    S.MaterialSurface {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 82
                                        role: 0
                                        radius: S.DS.rGroup
                                        fillColor: S.DS.washWell
                                        edgeColor: "transparent"

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 12
                                            anchors.rightMargin: 12
                                            spacing: 10

                                            S.TButton {
                                                icon: "remove"
                                                variant: "subtle"
                                                pill: true
                                                enabled: root.customTimerMinutes > 1 || (root.customTimerMinutes === 1 && root.customTimerSeconds > 0)
                                                tooltip: Translation.tr("Subtract 1 minute")
                                                onClicked: {
                                                    if (minInput.activeFocus || secInput.activeFocus)
                                                        body.forceActiveFocus();
                                                    if (root.customTimerMinutes > 0)
                                                        root.customTimerMinutes = Math.max(root.customTimerSeconds > 0 ? 0 : 1, root.customTimerMinutes - 1);
                                                }
                                            }

                                            Item { Layout.fillWidth: true }

                                            Connections {
                                                target: root
                                                function onCustomTimerMinutesChanged() {
                                                    if (!minInput.activeFocus)
                                                        minInput.text = String(root.customTimerMinutes).padStart(2, "0");
                                                }
                                                function onCustomTimerSecondsChanged() {
                                                    if (!secInput.activeFocus)
                                                        secInput.text = String(root.customTimerSeconds).padStart(2, "0");
                                                }
                                            }

                                            Row {
                                                spacing: 6
                                                Layout.alignment: Qt.AlignVCenter

                                                Column {
                                                    spacing: 1
                                                    TextInput {
                                                        id: minInput
                                                        width: 68
                                                        horizontalAlignment: Text.AlignHCenter
                                                        validator: IntValidator { bottom: 0; top: 999 }
                                                        color: S.DS.inkMain
                                                        selectionColor: ColorUtils.transparentize(S.DS.accent, 0.65)
                                                        selectedTextColor: S.DS.inkMain
                                                        font.family: S.DS.fontDisplay
                                                        font.pixelSize: 38
                                                        font.weight: Font.Light
                                                        font.features: ({ "tnum": 1 })
                                                        selectByMouse: true
                                                        renderType: Text.NativeRendering
                                                        Component.onCompleted: text = String(root.customTimerMinutes).padStart(2, "0")
                                                        onTextEdited: {
                                                            if (text.trim() === "") {
                                                                root.customTimerMinutes = 0;
                                                                return;
                                                            }
                                                            const n = parseInt(text, 10);
                                                            if (!isNaN(n))
                                                                root.customTimerMinutes = Math.max(0, Math.min(999, n));
                                                        }
                                                        onEditingFinished: text = String(root.customTimerMinutes).padStart(2, "0")
                                                        onAccepted: root.startCustomTimer()
                                                    }
                                                    S.TText {
                                                        anchors.horizontalCenter: parent.horizontalCenter
                                                        text: Translation.tr("min")
                                                        size: 13
                                                        ink: "meta"
                                                    }
                                                }

                                                S.TText {
                                                    y: 2
                                                    text: ":"
                                                    role: "display"
                                                    size: 34
                                                    wght: 340
                                                    ink: "meta"
                                                }

                                                Column {
                                                    spacing: 1
                                                    TextInput {
                                                        id: secInput
                                                        width: 58
                                                        horizontalAlignment: Text.AlignHCenter
                                                        validator: IntValidator { bottom: 0; top: 59 }
                                                        color: S.DS.inkMain
                                                        selectionColor: ColorUtils.transparentize(S.DS.accent, 0.65)
                                                        selectedTextColor: S.DS.inkMain
                                                        font.family: S.DS.fontDisplay
                                                        font.pixelSize: 38
                                                        font.weight: Font.Light
                                                        font.features: ({ "tnum": 1 })
                                                        selectByMouse: true
                                                        renderType: Text.NativeRendering
                                                        Component.onCompleted: text = String(root.customTimerSeconds).padStart(2, "0")
                                                        onTextEdited: {
                                                            if (text.trim() === "") {
                                                                root.customTimerSeconds = 0;
                                                                return;
                                                            }
                                                            const n = parseInt(text, 10);
                                                            if (!isNaN(n))
                                                                root.customTimerSeconds = Math.max(0, Math.min(59, n));
                                                        }
                                                        onEditingFinished: text = String(root.customTimerSeconds).padStart(2, "0")
                                                        onAccepted: root.startCustomTimer()
                                                    }
                                                    S.TText {
                                                        anchors.horizontalCenter: parent.horizontalCenter
                                                        text: Translation.tr("sec")
                                                        size: 13
                                                        ink: "meta"
                                                    }
                                                }
                                            }

                                            Item { Layout.fillWidth: true }

                                            S.TButton {
                                                icon: "add"
                                                variant: "subtle"
                                                pill: true
                                                enabled: root.customTimerMinutes < 999
                                                tooltip: Translation.tr("Add 1 minute")
                                                onClicked: {
                                                    if (minInput.activeFocus || secInput.activeFocus)
                                                        body.forceActiveFocus();
                                                    root.customTimerMinutes = Math.min(999, root.customTimerMinutes + 1);
                                                }
                                            }
                                        }
                                    }

                                    S.TButton {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 38
                                        text: Translation.tr("Start timer")
                                        icon: "play_arrow"
                                        variant: "primary"
                                        enabled: (root.customTimerMinutes * 60 + root.customTimerSeconds) > 0
                                        onClicked: root.startCustomTimer()
                                    }

                                    S.TText {
                                        Layout.topMargin: 2
                                        text: Translation.tr("Quick start")
                                        role: "meta"
                                        size: 13
                                        wght: 520
                                        ink: "meta"
                                    }

                                    GridLayout {
                                        Layout.fillWidth: true
                                        columns: 3
                                        columnSpacing: 8
                                        rowSpacing: 8

                                        Repeater {
                                            model: [1, 3, 5, 10, 15, 30]
                                            delegate: S.TButton {
                                                required property int modelData
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: 34
                                                text: Translation.tr("%1 min").arg(modelData)
                                                variant: "subtle"
                                                onClicked: {
                                                    if (minInput.activeFocus || secInput.activeFocus)
                                                        body.forceActiveFocus();
                                                    root.customTimerMinutes = modelData;
                                                    root.customTimerSeconds = 0;
                                                    minInput.text = String(modelData).padStart(2, "0");
                                                    secInput.text = "00";
                                                    TimerService.startCountdown(modelData * 60);
                                                }
                                            }
                                        }
                                    }
                                }

                                ColumnLayout {
                                    visible: timerPageCol.hasCountdown
                                    Layout.fillWidth: true
                                    spacing: 12

                                    S.TText {
                                        Layout.alignment: Qt.AlignHCenter
                                        Layout.topMargin: 6
                                        text: TimerService.formatSeconds(TimerService.countdownSecondsLeft)
                                        role: "display"
                                        size: 46
                                        wght: 380
                                        tabular: true
                                        scalable: false
                                        ink: "main"
                                    }

                                    S.TText {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: TimerService.countdownRunning
                                            ? Translation.tr("Running · visible in notch")
                                            : Translation.tr("Paused")
                                        role: "meta"
                                        size: 13
                                        ink: "meta"
                                    }

                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 4
                                        radius: 2
                                        color: S.DS.washWell
                                        Rectangle {
                                            height: parent.height
                                            width: parent.width * timerPageCol.countdownProgress
                                            radius: 2
                                            color: S.DS.accent
                                            Behavior on width { NumberAnimation { duration: 180 } }
                                        }
                                    }

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8

                                        S.TButton {
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 36
                                            text: TimerService.countdownRunning ? Translation.tr("Pause") : Translation.tr("Resume")
                                            icon: TimerService.countdownRunning ? "pause" : "play_arrow"
                                            variant: "primary"
                                            onClicked: TimerService.toggleCountdown()
                                        }
                                        S.TButton {
                                            Layout.preferredHeight: 36
                                            text: Translation.tr("+1 min")
                                            variant: "subtle"
                                            onClicked: TimerService.addCountdownMinutes(1)
                                        }
                                        S.TButton {
                                            Layout.preferredHeight: 36
                                            text: Translation.tr("Cancel")
                                            variant: "subtle"
                                            onClicked: TimerService.resetCountdown()
                                        }
                                    }
                                }
                            }

                            // ---------------- TAB 1: POMODORO
                            ColumnLayout {
                                visible: root.timerTab === 1
                                Layout.fillWidth: true
                                spacing: 12

                                // Circular progress ring with live countdown inside
                                Item {
                                    Layout.alignment: Qt.AlignHCenter
                                    Layout.topMargin: 4
                                    implicitWidth: 164
                                    implicitHeight: 164

                                    Canvas {
                                        id: pomoRing
                                        anchors.fill: parent
                                        property real progress: timerPageCol.focusProgress
                                        property color trackColor: S.DS.washWell
                                        property color fillColor: TimerService.pomodoroBreak ? S.DS.success : S.DS.accent
                                        onProgressChanged: requestPaint()
                                        onTrackColorChanged: requestPaint()
                                        onFillColorChanged: requestPaint()
                                        onPaint: {
                                            const ctx = getContext("2d");
                                            ctx.reset();
                                            const cx = width / 2, cy = height / 2, r = Math.min(cx, cy) - 6;
                                            ctx.lineWidth = 4;
                                            ctx.lineCap = "round";
                                            ctx.strokeStyle = trackColor;
                                            ctx.beginPath();
                                            ctx.arc(cx, cy, r, 0, Math.PI * 2);
                                            ctx.stroke();
                                            if (progress > 0.001) {
                                                ctx.strokeStyle = fillColor;
                                                ctx.beginPath();
                                                ctx.arc(cx, cy, r, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * Math.min(1, progress));
                                                ctx.stroke();
                                            }
                                        }
                                    }

                                    Column {
                                        anchors.centerIn: parent
                                        spacing: 2
                                        S.TText {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            text: TimerService.formatSeconds(TimerService.pomodoroSecondsLeft)
                                            role: "display"
                                            size: 36
                                            wght: 400
                                            tabular: true
                                            scalable: false
                                            ink: "main"
                                        }
                                        S.TText {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            text: TimerService.pomodoroBreak ? Translation.tr("Break") : Translation.tr("Focus")
                                            role: "meta"
                                            size: 13
                                            ink: TimerService.pomodoroBreak ? "success" : "accent"
                                        }
                                    }
                                }

                                S.TText {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: timerPageCol.focusPhaseLabel
                                    role: "meta"
                                    size: 13
                                    ink: "meta"
                                }

                                // Focus duration stepper (5–60 min in 5 min steps, editable when paused/stopped)
                                RowLayout {
                                    Layout.alignment: Qt.AlignHCenter
                                    spacing: 10

                                    S.TButton {
                                        icon: "remove"
                                        variant: "subtle"
                                        compact: true
                                        pill: true
                                        enabled: !TimerService.pomodoroRunning && Config.options.time.pomodoro.focus > 300
                                        tooltip: Translation.tr("5 minutes less")
                                        onClicked: root.adjustPomodoroMinutes(-300)
                                    }
                                    S.TText {
                                        text: Translation.tr("%1 min focus").arg(Math.round(Config.options.time.pomodoro.focus / 60))
                                        role: "row"
                                        size: 13
                                        tabular: true
                                        ink: TimerService.pomodoroRunning ? "meta" : "sec"
                                    }
                                    S.TButton {
                                        icon: "add"
                                        variant: "subtle"
                                        compact: true
                                        pill: true
                                        enabled: !TimerService.pomodoroRunning && Config.options.time.pomodoro.focus < 3600
                                        tooltip: Translation.tr("5 minutes more")
                                        onClicked: root.adjustPomodoroMinutes(300)
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    S.TButton {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 36
                                        text: TimerService.pomodoroRunning
                                            ? Translation.tr("Pause")
                                            : TimerService.pomodoroPaused
                                                ? Translation.tr("Resume")
                                                : Translation.tr("Start Pomodoro")
                                        icon: TimerService.pomodoroRunning ? "pause" : "play_arrow"
                                        variant: "primary"
                                        onClicked: TimerService.togglePomodoro()
                                    }
                                    S.TButton {
                                        visible: TimerService.pomodoroRunning || TimerService.pomodoroPaused
                                        Layout.preferredHeight: 36
                                        text: Translation.tr("Reset")
                                        variant: "subtle"
                                        onClicked: TimerService.resetPomodoro()
                                    }
                                }
                            }

                            // ---------------- TAB 2: STOPWATCH
                            ColumnLayout {
                                visible: root.timerTab === 2
                                Layout.fillWidth: true
                                spacing: 12

                                S.TText {
                                    Layout.alignment: Qt.AlignHCenter
                                    Layout.topMargin: 6
                                    text: TimerService.formatTenths(TimerService.stopwatchTime)
                                    role: "display"
                                    size: 42
                                    wght: 380
                                    tabular: true
                                    scalable: false
                                    ink: "main"
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8

                                    S.TButton {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 36
                                        text: TimerService.stopwatchRunning ? Translation.tr("Pause") : (TimerService.stopwatchTime > 0 ? Translation.tr("Resume") : Translation.tr("Start"))
                                        icon: TimerService.stopwatchRunning ? "pause" : "play_arrow"
                                        variant: "primary"
                                        onClicked: TimerService.toggleStopwatch()
                                    }
                                    S.TButton {
                                        visible: TimerService.stopwatchRunning
                                        Layout.preferredHeight: 36
                                        text: Translation.tr("Lap")
                                        variant: "subtle"
                                        onClicked: TimerService.stopwatchRecordLap()
                                    }
                                    S.TButton {
                                        visible: TimerService.stopwatchTime > 0
                                        Layout.preferredHeight: 36
                                        text: Translation.tr("Reset")
                                        variant: "subtle"
                                        onClicked: TimerService.stopwatchReset()
                                    }
                                }

                                ColumnLayout {
                                    visible: (TimerService.stopwatchLaps?.length ?? 0) > 0
                                    Layout.fillWidth: true
                                    spacing: 6

                                    Repeater {
                                        model: (TimerService.stopwatchLaps ?? []).slice(-5).reverse()
                                        delegate: RowLayout {
                                            required property var modelData
                                            required property int index
                                            Layout.fillWidth: true
                                            S.TText {
                                                text: Translation.tr("Lap %1").arg((TimerService.stopwatchLaps?.length ?? 0) - index)
                                                role: "meta"
                                                size: 13
                                                ink: "meta"
                                            }
                                            Item { Layout.fillWidth: true }
                                            S.TText {
                                                text: TimerService.formatTenths(modelData)
                                                role: "row"
                                                size: 14
                                                tabular: true
                                                ink: "sec"
                                            }
                                        }
                                    }
                                }
                            }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ------------------------------------------------------------ Plane -1 Footer Row (synchronized opacity & 24px rail)
        Item {
            id: footRow
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: footPicture.visible ? footPicture.top : parent.bottom
            anchors.bottomMargin: footPicture.visible ? 10 : 24
            height: 30

            // Single non-overlapping RowLayout on the main page so Settings and Lock/Sleep/Restart/Shut down
            // never collide at any font scale or while confirming Restart / Shut down.
            RowLayout {
                visible: !root.hasOpenPage || root.drillProgress < 0.49
                enabled: !root.hasOpenPage
                opacity: root.mainPageOpacity
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: root.sheetMargin + root.sheetPad - 8
                anchors.rightMargin: root.sheetMargin + root.sheetPad - 8
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4

                S.TButton {
                    id: mainSettingsBtn
                    icon: "settings"
                    text: root.panelWidth >= 360 ? Translation.tr("Settings") : ""
                    tooltip: root.panelWidth < 360 ? Translation.tr("Settings") : ""
                    variant: "word"
                    compact: true
                    scalable: false
                    onClicked: {
                        GlobalStates.sidebarRightOpen = false;
                        SettingsApp.open("");
                    }
                }

                Item {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 6
                }

                Row {
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 0

                    S.TButton {
                        visible: root.armedPower === ""
                        text: Translation.tr("Lock")
                        variant: "word"
                        compact: true
                        scalable: false
                        onClicked: {
                            root.armedPower = "";
                            GlobalStates.sidebarRightOpen = false;
                            Session.lock();
                        }
                    }
                    S.TButton {
                        visible: root.armedPower === ""
                        text: Translation.tr("Sleep")
                        variant: "word"
                        compact: true
                        scalable: false
                        onClicked: {
                            root.armedPower = "";
                            GlobalStates.sidebarRightOpen = false;
                            Session.suspend();
                        }
                    }
                    S.TButton {
                        visible: root.armedPower !== ""
                        text: Translation.tr("Cancel")
                        variant: "word"
                        compact: true
                        scalable: false
                        onClicked: root.armedPower = ""
                    }
                    S.TButton {
                        visible: root.armedPower === "" || root.armedPower === "reboot"
                        text: root.armedPower === "reboot" ? Translation.tr("Click to restart") : Translation.tr("Restart")
                        variant: root.armedPower === "reboot" ? "primary" : "word"
                        compact: true
                        scalable: false
                        pill: root.armedPower === "reboot"
                        onClicked: root.armOrRunPower("reboot")
                    }
                    S.TButton {
                        visible: root.armedPower === "" || root.armedPower === "poweroff"
                        text: root.armedPower === "poweroff" ? Translation.tr("Click to shut down") : Translation.tr("Shut down")
                        variant: "risk"
                        compact: true
                        scalable: false
                        pill: root.armedPower === "poweroff"
                        onClicked: root.armOrRunPower("poweroff")
                    }
                }
            }

            Item {
                visible: (root.hasOpenPage || root.drillProgress > 0.51) && root.pageSettingsLabel.length > 0
                enabled: root.hasOpenPage
                opacity: root.subPageOpacity
                x: root.sheetMargin + root.sheetPad - 8
                anchors.verticalCenter: parent.verticalCenter
                width: subSettingsBtn.implicitWidth
                height: subSettingsBtn.implicitHeight

                S.TButton {
                    id: subSettingsBtn
                    icon: "open_in_new"
                    text: root.pageSettingsLabel
                    variant: "word"
                    compact: true
                    scalable: false
                    onClicked: {
                        GlobalStates.sidebarRightOpen = false;
                        SettingsApp.open(root.pageSettingsKey);
                    }
                }
            }
        }

        // ------------------------------------------------------------ Stratum Media Foot
        FootPicture {
            id: footPicture
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
        }
    }

    // ================================================================ SHARED STRATUM PRIMITIVE ALIASES

    // Canonical Stratum aliases used by extracted contract-test components (StateCell, PageHead, WordAction, LineSlider)
    component Symbol: S.TGlyph { }
    component FocusRing: S.TFocusRing { }

    // Canonical Stratum precision slider adapter (wraps S.TSlider cleanly while honoring LineSlider test contract)
    component PanelSlider: Item {
        id: ps
        property bool showNumber: false
        property real from: 0
        property real to: 1
        property real value: 0
        property string label: ""
        property real _movedValue: value
        signal moved()

        implicitWidth: 200
        implicitHeight: 24
        opacity: ps.enabled ? 1.0 : 0.64

        S.TSlider {
            anchors.fill: parent
            from: ps.from
            to: ps.to
            value: ps.value
            trackHeight: 6
            accessibleLabel: ps.Accessible.name.length > 0 ? ps.Accessible.name : ps.label
            onMoved: newValue => {
                ps._movedValue = newValue;
                ps.moved();
            }
        }
    }

    // Quiet clickable Stratum word button (used in PageHead actions)
    component WordAction: Item {
        id: wa
        property string text: ""
        property string ink: "sec"
        property string hoverInk: "main"
        property int pixelSize: 13
        signal activated()

        implicitWidth: waText.implicitWidth + 16
        implicitHeight: Math.max(28, waText.implicitHeight + 8)
        activeFocusOnTab: true
        readonly property bool keyboardFocus: activeFocus && (root.keyboardNav ?? false)

        HoverHandler { id: waHover; cursorShape: Qt.PointingHandCursor }
        TapHandler {
            onTapped: {
                if (root.markPointerNav) root.markPointerNav();
                wa.activated();
            }
        }
        Keys.onPressed: event => {
            if (root.markKeyboardNav) root.markKeyboardNav();
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                wa.activated();
                event.accepted = true;
            }
        }
        Accessible.role: Accessible.Button
        Accessible.name: wa.text

        S.MaterialSurface {
            anchors.fill: parent
            role: 1
            radius: S.DS.rControl
            hovered: waHover.hovered
            fillColor: waHover.hovered ? S.DS.washHover : "transparent"
        }

        S.TText {
            id: waText
            anchors.centerIn: parent
            text: wa.text
            role: "row"
            size: wa.pixelSize
            wght: 480
            ink: waHover.hovered ? wa.hoverInk : wa.ink
        }
        FocusRing {
            shown: wa.keyboardFocus
            corner: S.DS.rControl
        }
    }

    // Sculpted Stratum Arena state tile in the 2x4 grid (cp25 split-by-kind):
    // - On/off switches (choice: false) toggle directly on click; if hasPage is true, hovering reveals › next to the label
    //   and clicking the upper label (or right-click / Right / Menu) opens its detail sub-page.
    // - Choice states (choice: true: Wi-Fi, VPN, Night light, Power mode) open their detail sub-page from anywhere in the tile.
    // - No resting › anywhere; active signal is borderless washActive tonal lift + Ceramic Alabaster glyph.
    component StateCell: Item {
        id: cell
        property string icon: ""
        property string label: ""
        property string value: ""
        property string device: ""
        property string act: ""
        property bool on: false
        property bool available: true
        property bool choice: false
        property bool hasPage: false
        signal toggleRequested()
        signal pageRequested()

        implicitWidth: 156
        implicitHeight: 54
        height: 54
        activeFocusOnTab: true
        readonly property bool hovered: cellHover.hovered
        readonly property bool pressed: cellMa.pressed
        readonly property bool keyboardFocus: activeFocus && (root.keyboardNav ?? false)
        readonly property bool labelHovered: cell.hasPage && !cell.choice && cell.hovered && cellHover.point.position.y < 24
        readonly property bool showAct: cell.hovered && !cell.choice && cell.available && cell.act.length > 0 && !cell.labelHovered

        scale: cell.pressed ? 0.985 : 1.0
        Behavior on scale { NumberAnimation { duration: cell.pressed ? 0 : 90 } }

        HoverHandler { id: cellHover; cursorShape: Qt.PointingHandCursor }

        MouseArea {
            id: cellMa
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            hoverEnabled: false
            onPressed: {
                if (root.markPointerNav) root.markPointerNav();
            }
            onClicked: mouse => {
                if (mouse.button === Qt.RightButton) {
                    if (cell.hasPage && !cell.choice)
                        cell.pageRequested();
                    else if (cell.choice && cell.available)
                        cell.toggleRequested();
                    return;
                }
                if (cell.choice) {
                    cell.pageRequested();
                } else if (cell.hasPage && mouse.y < 24) {
                    cell.pageRequested();
                } else if (cell.available) {
                    cell.toggleRequested();
                } else if (cell.hasPage) {
                    cell.pageRequested();
                }
            }
        }

        Keys.onPressed: event => {
            if (root.markKeyboardNav) root.markKeyboardNav();
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                if (cell.choice)
                    cell.pageRequested();
                else if (cell.available)
                    cell.toggleRequested();
                else if (cell.hasPage)
                    cell.pageRequested();
                event.accepted = true;
            } else if (cell.hasPage && (event.key === Qt.Key_Right || event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier)))) {
                cell.pageRequested();
                event.accepted = true;
            }
        }

        Accessible.role: Accessible.Button
        Accessible.name: `${cell.label}, ${cell.value}${cell.device.length > 0 ? ", " + cell.device : ""}`

        // Genuine GPU Stratum MaterialSurface (role: 1, rCard, top catchlight bevel)
        Loader {
            anchors.fill: parent
            active: root.stateCellSurface !== undefined && root.stateCellSurface !== null
            sourceComponent: root.stateCellSurface ?? null
        }

        Symbol {
            x: 12
            anchors.verticalCenter: parent.verticalCenter
            text: cell.icon
            size: 20
            color: !cell.available ? (root.tileInkFaint ?? Tacit.inkFaint)
                : cell.on ? root.sand
                : (root.tileInkMeta ?? Tacit.inkMeta)
        }
        Text {
            id: cellLabel
            x: 38; y: 8
            width: Math.min(implicitWidth, Math.max(0, cell.width - 58))
            elide: Text.ElideRight
            text: cell.label
            color: cell.labelHovered ? (root.tileInkMain ?? Tacit.inkMain)
                : cell.available ? (root.tileInkSec ?? Tacit.inkSec)
                : (root.tileInkMeta ?? Tacit.inkMeta)
            font.family: root.tileFontMain ?? Tacit.font.main
            font.pixelSize: 13
            font.variableAxes: ({ "wght": (!cell.on && cell.available) ? 480 : 440 })
            renderType: Text.NativeRendering
        }
        // Protected rule: NEVER visible at rest — only under pointer or keyboard focus on cells that have a detail page.
        Symbol {
            visible: cell.hasPage && (cell.hovered || cell.keyboardFocus)
            anchors.left: cellLabel.right
            anchors.leftMargin: 2
            anchors.verticalCenter: cellLabel.verticalCenter
            text: "chevron_right"
            size: 15
            color: cell.labelHovered ? root.sandInk : (root.tileInkMeta ?? Tacit.inkMeta)
        }
        Text {
            id: cellValue
            x: 38; y: 26
            width: Math.min(implicitWidth, Math.max(0, cell.width - 48))
            elide: Text.ElideRight
            readonly property bool compactDevice: !cell.showAct && cell.device.length > 0 && cell.value === Translation.tr("On")
            text: cell.showAct ? cell.act : (compactDevice ? cell.device : cell.value)
            color: !cell.available ? (root.tileInkFaint ?? Tacit.inkFaint)
                : (cell.hovered && !cell.labelHovered && (cell.available || cell.hasPage)) ? (root.tileInkMain ?? Tacit.inkMain)
                : cell.on ? (root.tileInkMain ?? Tacit.inkMain)
                : (root.tileInkMeta ?? Tacit.inkMeta)
            font.family: root.tileFontMain ?? Tacit.font.main
            font.pixelSize: 14
            font.variableAxes: ({ "wght": (cell.on && cell.available) ? 520 : 440 })
            renderType: Text.NativeRendering
        }
        Text {
            visible: cell.device.length > 0 && !cell.showAct && !cellValue.compactDevice
            x: cellValue.x + cellValue.implicitWidth + 5
            anchors.baseline: cellValue.baseline
            width: Math.max(0, cell.width - x - 10)
            elide: Text.ElideRight
            text: "· " + cell.device
            color: root.tileInkMeta ?? Tacit.inkMeta
            font.family: root.tileFontMain ?? Tacit.font.main
            font.pixelSize: 13
            renderType: Text.NativeRendering
        }
        FocusRing {
            shown: cell.keyboardFocus
            corner: root.tileRadius ?? 10
        }
    }

    // Level heading above Sound / Brightness sliders: Stratum glyph, label, optional device, hover-only ›, tabular value.
    component LevelHead: Item {
        id: lh
        property string icon: ""
        property string label: ""
        property string where: ""
        property string valueText: ""
        property bool hasPage: false
        signal activated()

        implicitHeight: 28
        height: 28
        activeFocusOnTab: lh.hasPage

        HoverHandler { id: lhHover; enabled: lh.hasPage; cursorShape: Qt.PointingHandCursor }
        TapHandler {
            enabled: lh.hasPage
            onTapped: {
                S.DS.markPointer();
                lh.activated();
            }
        }
        Keys.onPressed: event => {
            if (!lh.hasPage) return;
            S.DS.keyboardNavActive = true;
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                lh.activated();
                event.accepted = true;
            }
        }
        Accessible.role: lh.hasPage ? Accessible.Button : Accessible.StaticText
        Accessible.name: `${lh.label} ${lh.valueText}`

        S.MaterialSurface {
            visible: lh.hasPage
            anchors.fill: parent
            role: 1
            radius: S.DS.rControl
            hovered: lhHover.hovered
            fillColor: lhHover.hovered ? S.DS.washHover : "transparent"
        }

        S.TText {
            id: lhNum
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: lh.valueText
            role: "row"
            size: 14
            wght: 520
            tabular: true
            ink: "main"
        }
        S.TGlyph {
            x: 0
            anchors.verticalCenter: parent.verticalCenter
            text: lh.icon
            size: 18
            ink: (lh.hasPage && lhHover.hovered) ? "accent" : "sec"
        }
        S.TText {
            id: lhLabel
            x: 24
            anchors.verticalCenter: parent.verticalCenter
            text: lh.label
            role: "row"
            size: 14
            wght: 500
            ink: (lh.hasPage && lhHover.hovered) ? "main" : "sec"
        }
        S.TText {
            id: lhWhere
            visible: lh.where.length > 0
            anchors.left: lhLabel.right
            anchors.leftMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, Math.max(0, lhNum.x - x - 24))
            elide: Text.ElideRight
            text: "· " + lh.where
            role: "meta"
            size: 13
            ink: "meta"
        }
        S.TGlyph {
            visible: lh.hasPage && (lhHover.hovered || lh.activeFocus)
            anchors.left: lhWhere.visible ? lhWhere.right : lhLabel.right
            anchors.leftMargin: 2
            anchors.verticalCenter: parent.verticalCenter
            text: "chevron_right"
            size: 16
            ink: "sec"
        }
        S.TFocusRing {
            shown: lh.activeFocus
            corner: S.DS.rControl
        }
    }

    // One-line precision slider unified on canonical Stratum S.TSlider (via PanelSlider adapter)
    component LineSlider: RowLayout {
        id: line
        property string glyph: "tune"
        property string label: ""
        property bool showGlyph: true
        property real value: 0
        signal moved(real value)
        spacing: 8

        Symbol {
            visible: line.showGlyph
            text: line.glyph
            size: 18
            color: root.tileInkMain ?? Tacit.inkMain
        }
        PanelSlider {
            id: slider
            Layout.fillWidth: true
            showNumber: false
            from: 0
            to: 1
            value: Math.min(1, line.value)
            label: `${Math.round(line.value * 100)}%`
            Accessible.name: line.label
            onMoved: line.moved(slider._movedValue !== undefined ? slider._movedValue : slider.value)
        }
    }

    // Compact borderless rounded pill button for secondary toggles & everyday tools (Tacit 1.2 rhythm)
    component QuickCircle: Item {
        id: qc
        property string icon: ""
        property string tooltip: ""
        property bool active: false
        property int pillHeight: 42
        signal activated()
        signal alternateActivated()

        implicitWidth: qc.pillHeight
        implicitHeight: qc.pillHeight
        width: qc.pillHeight
        height: qc.pillHeight
        activeFocusOnTab: enabled

        scale: (qcMa.pressed && enabled) ? 0.95 : 1.0
        Behavior on scale { NumberAnimation { duration: qcMa.pressed ? 0 : 90 } }

        HoverHandler { id: qcHover; enabled: qc.enabled; cursorShape: Qt.PointingHandCursor }
        MouseArea {
            id: qcMa
            anchors.fill: parent
            enabled: qc.enabled
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onPressed: S.DS.markPointer()
            onClicked: mouse => {
                if (mouse.button === Qt.RightButton)
                    qc.alternateActivated();
                else
                    qc.activated();
            }
        }
        Keys.onPressed: event => {
            if (!qc.enabled) return;
            S.DS.keyboardNavActive = true;
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                qc.activated();
                event.accepted = true;
            } else if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier))) {
                qc.alternateActivated();
                event.accepted = true;
            }
        }
        Accessible.role: Accessible.Button
        Accessible.name: qc.tooltip

        S.MaterialSurface {
            anchors.fill: parent
            role: 1
            radius: S.DS.rControl
            hovered: qcHover.hovered && qc.enabled
            pressed: qcMa.pressed && qc.enabled
            fillColor: !qc.enabled ? S.DS.washTray
                : qc.active ? Qt.rgba(S.DS.accent.r, S.DS.accent.g, S.DS.accent.b, qcHover.hovered ? 0.25 : 0.19)
                : qcHover.hovered ? S.DS.washHover : S.DS.washTray
            edgeColor: "transparent"
        }

        S.TGlyph {
            anchors.centerIn: parent
            text: qc.icon
            size: 17
            ink: !qc.enabled ? "faint" : qc.active ? "accent" : qcHover.hovered ? "main" : "sec"
        }

        S.TTooltip {
            text: qc.tooltip
            hovered: qcHover.hovered && !qcMa.pressed && qc.tooltip.length > 0
            below: false
        }

        S.TFocusRing {
            shown: qc.activeFocus
            corner: S.DS.rControl
        }
    }

    // Compact Stratum Arena sub-page header: quiet "‹ Control panel" back link + poised section title + action
    component PageHead: Column {
        id: ph
        property string title: ""
        property string stateText: ""
        property string prevText: ""
        property bool stateInteractive: true
        signal backClicked()
        signal stateClicked()
        signal prevClicked()
        signal titleClicked()

        spacing: 6

        Item {
            id: backBtn
            width: parent.width
            height: 28
            activeFocusOnTab: true
            readonly property bool keyboardFocus: activeFocus && (root.keyboardNav ?? false)

            HoverHandler { id: backHover; cursorShape: Qt.PointingHandCursor }
            TapHandler {
                onTapped: {
                    if (root.markPointerNav) root.markPointerNav();
                    ph.backClicked();
                }
            }
            Keys.onPressed: event => {
                if (root.markKeyboardNav) root.markKeyboardNav();
                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                    ph.backClicked();
                    event.accepted = true;
                }
            }
            Accessible.role: Accessible.Button
            Accessible.name: Translation.tr("Control panel")

            S.MaterialSurface {
                anchors.fill: parent
                anchors.leftMargin: -8
                anchors.rightMargin: -8
                role: 1
                radius: S.DS.rControl
                hovered: backHover.hovered
                fillColor: backHover.hovered ? S.DS.washHover : "transparent"
            }

            Symbol {
                x: -5
                anchors.verticalCenter: parent.verticalCenter
                text: "chevron_left"
                size: 18
                color: backHover.hovered ? S.DS.inkMain : S.DS.inkMeta
            }
            S.TText {
                x: 15
                anchors.verticalCenter: parent.verticalCenter
                text: Translation.tr("Control panel")
                role: "meta"
                size: 13
                wght: 480
                ink: backHover.hovered ? "main" : "meta"
            }
            FocusRing {
                shown: backBtn.keyboardFocus
                corner: S.DS.rControl
            }
        }

        Item {
            width: parent.width
            height: 32

            S.TText {
                id: phTitle
                x: 0
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(0, parent.width - (phActions.visible ? phActions.width + 6 : 0))
                elide: Text.ElideRight
                text: ph.title
                role: "section"
                size: 18
                wght: 540
                scalable: false
                ink: "main"

                TapHandler { onTapped: ph.titleClicked() }
            }

            Row {
                id: phActions
                visible: ph.stateText.length > 0 || ph.prevText.length > 0
                anchors.right: parent.right
                anchors.rightMargin: -8
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4

                WordAction {
                    visible: ph.prevText.length > 0
                    text: ph.prevText
                    ink: "sec"
                    onActivated: ph.prevClicked()
                }
                WordAction {
                    visible: ph.stateText.length > 0 && ph.stateInteractive
                    text: ph.stateText
                    ink: "main"
                    onActivated: ph.stateClicked()
                }
                S.TText {
                    visible: ph.stateText.length > 0 && !ph.stateInteractive
                    anchors.verticalCenter: parent.verticalCenter
                    text: ph.stateText
                    role: "meta"
                    size: 13
                    ink: "meta"
                }
            }
        }
    }

    // Stratum Arena media bar: subtle MultiEffect cover-art glow + crisp MediaSquircle thumb + TButton transport + progress track
    component FootPicture: Item {
        id: fp
        readonly property MprisPlayer player: MprisController.activePlayer
        readonly property var track: MprisController.activeTrack
        readonly property string artUrl: player?.trackArtUrl ?? ""
        readonly property string artFilePath: artUrl.length > 0 ? `${Directories.coverArt}/${Qt.md5(artUrl)}` : ""
        property bool downloaded: false
        readonly property string displayedArtSource: {
            if (!fp.downloaded || fp.artUrl.length === 0)
                return "";
            if (fp.artUrl.startsWith("file://"))
                return fp.artUrl;
            return Qt.resolvedUrl(fp.artFilePath);
        }
        property real livePosition: 0
        readonly property real trackLength: (player?.lengthSupported ?? false) ? (player?.length ?? 0) : 0
        readonly property real progress: trackLength > 0 ? Math.max(0, Math.min(1, livePosition / trackLength)) : 0
        readonly property string subtitle: {
            const parts = [];
            const artist = String(fp.player?.trackArtist ?? "");
            const app = String(fp.player?.identity ?? "");
            if (artist.length > 0) parts.push(artist);
            if (app.length > 0) parts.push(app);
            return parts.join(" · ");
        }

        visible: player !== null
        height: visible ? (fp.trackLength > 0 ? 110 : 86) : 0

        function updateArt() {
            if (!fp.artUrl || fp.artUrl.length === 0) {
                fp.downloaded = false;
                return;
            }
            if (fp.artUrl.startsWith("file://")) {
                fp.downloaded = true;
                return;
            }
            fp.downloaded = false;
            if (!root.panelVisible || coverArtDownloader.running)
                return;
            coverArtDownloader.targetFile = fp.artUrl;
            coverArtDownloader.artFilePath = fp.artFilePath;
            coverArtDownloader.running = true;
        }

        Connections {
            target: root
            function onPanelVisibleChanged() {
                if (root.panelVisible && !fp.downloaded)
                    fp.updateArt();
            }
        }

        onArtFilePathChanged: fp.updateArt()
        onPlayerChanged: {
            fp.livePosition = fp.player?.position ?? 0;
            fp.updateArt();
        }
        Component.onCompleted: {
            fp.livePosition = fp.player?.position ?? 0;
            fp.updateArt();
        }

        Process {
            id: coverArtDownloader
            property string targetFile: ""
            property string artFilePath: ""
            command: ["bash", "-c",
                `[ -f "$2" ] || { mkdir -p "$(dirname "$2")" && curl -fsSL --max-time 15 -o "$2.$$.tmp" -- "$1" && mv -f "$2.$$.tmp" "$2"; } || { rm -f "$2.$$.tmp"; [ -f "$2" ]; }`,
                "_", targetFile, artFilePath]
            onExited: exitCode => {
                if (artFilePath !== fp.artFilePath)
                    fp.updateArt();
                else
                    fp.downloaded = exitCode === 0;
            }
        }

        // Hidden-window stillness: only tick position while panel is visible and media is playing.
        Timer {
            interval: 1000
            repeat: true
            running: root.panelVisible && fp.visible && MprisController.isPlaying
            triggeredOnStart: true
            onTriggered: {
                if (fp.player) {
                    fp.player.positionChanged();
                    fp.livePosition = fp.player.position;
                }
            }
        }

        // Ambient cover art backdrop (hidden source fed into MultiEffect fade)
        Image {
            id: fpImg
            anchors.fill: parent
            visible: false
            source: fp.displayedArtSource
            sourceSize.width: 512
            fillMode: Image.PreserveAspectCrop
            verticalAlignment: Image.AlignVCenter
            asynchronous: true
        }

        Item {
            id: fpMask
            anchors.fill: parent
            visible: false
            layer.enabled: root.panelVisible && fp.visible
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    GradientStop { position: 0.0; color: "transparent" }
                    GradientStop { position: 0.22; color: "transparent" }
                    GradientStop { position: 0.62; color: "white" }
                    GradientStop { position: 0.90; color: "white" }
                    GradientStop { position: 1.0; color: "transparent" }
                }
            }
        }

        // Soft heavily-blurred cover fade (owner rule: maskThresholdMin: 0.5; maskSpreadAtMin: 1.0)
        // Heavy blur + low opacity keeps track title and scrubber 100% crisp with zero raw art bleed.
        MultiEffect {
            anchors.fill: parent
            visible: fpImg.status === Image.Ready
            opacity: 0.14
            source: fpImg
            blurEnabled: true
            blur: 0.88
            blurMax: 48
            maskEnabled: true
            maskSource: fpMask
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1.0
        }

        // Foreground media strip directly over the ambient cover fade (zero nested card box)
        Item {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: root.sheetMargin + root.sheetPad
            anchors.rightMargin: root.sheetMargin + root.sheetPad
            anchors.bottomMargin: 16
            height: fp.trackLength > 0 ? 78 : 56

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.topMargin: -10
                height: 1
                color: S.DS.hairlineSoft
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.topMargin: 4
                anchors.bottomMargin: 4
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    Item {
                        Layout.preferredWidth: 42
                        Layout.preferredHeight: 42

                        S.MediaSquircle {
                            id: artSq
                            anchors.fill: parent
                            sourceUrl: fp.displayedArtSource
                            radius: S.DS.rThumb
                            fallbackColor: S.DS.washSubtle
                        }
                        S.TGlyph {
                            visible: !artSq.ready
                            anchors.centerIn: parent
                            text: "music_note"
                            size: 18
                            ink: "meta"
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1

                        S.TText {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: fp.player?.trackTitle || Translation.tr("Playing")
                            textFormat: Text.PlainText
                            role: "row"
                            size: 14
                            wght: 540
                            ink: "main"
                        }
                        S.TText {
                            visible: fp.subtitle.length > 0
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: fp.subtitle
                            textFormat: Text.PlainText
                            role: "meta"
                            size: 13
                            wght: 420
                            ink: "sec"
                        }
                    }

                    Row {
                        spacing: 2

                        S.TButton {
                            icon: "skip_previous"
                            variant: "word"
                            compact: true
                            pill: true
                            enabled: MprisController.canGoPrevious
                            tooltip: Translation.tr("Previous")
                            onClicked: MprisController.previous()
                        }
                        S.TButton {
                            icon: MprisController.isPlaying ? "pause" : "play_arrow"
                            variant: "primary"
                            compact: true
                            pill: true
                            enabled: MprisController.canTogglePlaying
                            tooltip: MprisController.isPlaying ? Translation.tr("Pause") : Translation.tr("Play")
                            onClicked: MprisController.togglePlaying()
                        }
                        S.TButton {
                            icon: "skip_next"
                            variant: "word"
                            compact: true
                            pill: true
                            enabled: MprisController.canGoNext
                            tooltip: Translation.tr("Next")
                            onClicked: MprisController.next()
                        }
                    }
                }

                // Seekable progress track + tabular time (when track publishes length)
                RowLayout {
                    visible: fp.trackLength > 0
                    Layout.fillWidth: true
                    spacing: 10

                    Item {
                        id: seekArea
                        Layout.fillWidth: true
                        Layout.preferredHeight: 16

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width
                            height: (seekMa.containsMouse || seekMa.pressed) ? 6 : 4
                            radius: height * 0.5
                            color: Qt.alpha(S.DS.inkMain, S.DS.darkMode ? 0.36 : 0.24)
                            Behavior on height { NumberAnimation { duration: S.DS.dur(100) } }
                        }
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: fp.progress <= 0.002 ? 0 : Math.max(height, Math.round(parent.width * fp.progress))
                            height: (seekMa.containsMouse || seekMa.pressed) ? 6 : 4
                            radius: height * 0.5
                            color: S.DS.accent
                            Behavior on height { NumberAnimation { duration: S.DS.dur(100) } }
                        }
                        MouseArea {
                            id: seekMa
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: fp.player?.canSeek ?? false
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onPressed: mouse => {
                                S.DS.markPointer();
                                if (fp.player?.canSeek && fp.trackLength > 0) {
                                    const frac = Math.max(0, Math.min(1, mouse.x / width));
                                    fp.player.position = frac * fp.trackLength;
                                    fp.livePosition = fp.player.position;
                                }
                            }
                            onPositionChanged: mouse => {
                                if (pressed && fp.player?.canSeek && fp.trackLength > 0) {
                                    const frac = Math.max(0, Math.min(1, mouse.x / width));
                                    fp.player.position = frac * fp.trackLength;
                                    fp.livePosition = fp.player.position;
                                }
                            }
                        }
                    }

                    S.TText {
                        text: `${root.formatMediaTime(fp.livePosition)} / ${root.formatMediaTime(fp.trackLength)}`
                        role: "meta"
                        size: 13
                        tabular: true
                        ink: "meta"
                    }
                }
            }
        }
    }

    Component.onCompleted: {
        root.takeSection();
    }
}
