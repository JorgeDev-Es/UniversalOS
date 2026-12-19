import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

/**
 * The session menu as the control panel's question: it rises in the same bottom-right
 * corner, in the same silhouette, over a light frosted scrim. Four big choices, four small
 * ones as text, warnings only when true. Arrows and Enter, Esc or a click outside cancels.
 */
Scope {
    id: root

    property string focusedScreenName: WM.compositor === "niri"
        ? (NiriBackend.focusedMonitor?.name ?? "")
        : (Hyprland.focusedMonitor?.name ?? "")

    property var focusedScreen: Quickshell.screens.find(s => s.name === root.focusedScreenName)
        ?? Quickshell.screens[0]
    // The screen the sheet opened on, kept while it is open: with focus following the pointer, the window and its
    // keyboard went to whichever screen the pointer crossed to, an armed Shut down with them
    property var sessionScreen: null
    Binding {
        target: root
        property: "sessionScreen"
        value: root.focusedScreen
        when: !GlobalStates.sessionOpen
        restoreMode: Binding.RestoreNone
    }

    Loader {
        id: sessionLoader
        active: GlobalStates.sessionOpen
        onActiveChanged: {
            if (sessionLoader.active) {
                SessionWarnings.refresh();
                Session.refreshCapabilities();
                // Opened from the control panel's footer: the panel hands over its corner.
                GlobalStates.sidebarRightOpen = false;
            }
        }

        Connections {
            target: GlobalStates
            function onScreenLockedChanged() {
                if (GlobalStates.screenLocked) {
                    GlobalStates.sessionOpen = false;
                }
            }
        }

        sourceComponent: PanelWindow {
            id: sessionRoot
            screen: root.sessionScreen
            visible: true

            function hide() {
                GlobalStates.sessionOpen = false;
            }

            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: "quickshell:session"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            // A light scrim, blurred by the layer rule: the desktop stays readable behind
            // a question about it.
            color: ColorUtils.transparentize(Appearance.colors.colScrim, 0.55)

            anchors {
                top: true
                left: true
                right: true
            }

            implicitWidth: root.sessionScreen?.width ?? 0
            implicitHeight: root.sessionScreen?.height ?? 0

            // The eight actions, in reading order. The first four are the big row. `busy` is the
            // word the screen waits under, and only the twoPress five carry one: they are the
            // ones that stay on screen after the press.
            readonly property var actions: [
                { "icon": "power_settings_new", "label": Translation.tr("Shut down"), "armText": Translation.tr("Press again to shut down"), "busy": Translation.tr("Shutting down"), "run": () => Session.poweroff() },
                { "icon": "restart_alt", "label": Translation.tr("Restart"), "armText": Translation.tr("Press again to restart"), "busy": Translation.tr("Restarting"), "run": () => Session.reboot() },
                { "icon": "dark_mode", "label": Translation.tr("Sleep"), "run": () => Session.suspend() },
                { "icon": "lock", "label": Translation.tr("Lock"), "run": () => Session.lock() },
                { "icon": "logout", "label": Translation.tr("Log out"), "armText": Translation.tr("Press again to log out"), "busy": Translation.tr("Logging out"), "run": () => Session.logout() },
                { "icon": "downloading", "label": Translation.tr("Hibernate"), "armText": Translation.tr("Press again to hibernate"), "busy": Translation.tr("Hibernating"), "run": () => Session.hibernate() },
                { "icon": "settings_applications", "label": Translation.tr("System setup"), "armText": Translation.tr("Press again to open system setup"), "busy": Translation.tr("Restarting"), "run": () => Session.rebootToFirmware() },
                { "icon": "browse_activity", "label": Translation.tr("Activity"), "run": () => Session.launchTaskManager() }
            ]
            readonly property string armedText: armedIndex >= 0 && actions[armedIndex]
                ? (actions[armedIndex].armText ?? Translation.tr("Press again")) : ""
            property int focusIndex: 3 // Lock: the one that cannot hurt
            onFocusIndexChanged: {
                if (sessionRoot.armedIndex >= 0 && sessionRoot.armedIndex !== sessionRoot.focusIndex)
                    sessionRoot.armedIndex = -1;
            }
            // Shut down, Restart, Log out, Hibernate and Firmware (a restart into the firmware's setup) take every open
            // window with them and there is no undo: they ask a second time. The other three run on the first press.
            readonly property var twoPress: [0, 1, 4, 5, 6]
            property int armedIndex: -1
            onArmedIndexChanged: {
                if (sessionRoot.armedIndex < 0)
                    disarmTimer.stop();
            }
            // when it was armed: a second press as quick as a double click's is that click, not a "Press again"
            property double armedAt: 0
            function shown(i) {
                return (i !== 5 || Session.canHibernate) && (i !== 6 || Session.canRebootToFirmware);
            }
            // systemctl queues the job and returns at once, so there is no exit code to wait for:
            // the session going away is the only success a power action has. The screen therefore
            // stays up under the word for it and gets out of the way only when the session dies or
            // the command comes back refused - it never delays the action itself.
            property string waitingFor: ""
            property string failedText: ""

            function activate(i) {
                const action = sessionRoot.actions[i];
                if (!action || sessionRoot.waitingFor.length > 0)
                    return;
                if (sessionRoot.twoPress.includes(i) && sessionRoot.armedIndex !== i) {
                    sessionRoot.armedIndex = i;
                    sessionRoot.armedAt = Date.now();
                    sessionRoot.focusIndex = i;
                    disarmTimer.restart();
                    return;
                }
                if (sessionRoot.armedIndex === i && Date.now() - sessionRoot.armedAt < Qt.styleHints.mouseDoubleClickInterval)
                    return;
                sessionRoot.armedIndex = -1;
                sessionRoot.failedText = "";
                if (sessionRoot.twoPress.includes(i)) {
                    sessionRoot.waitingFor = action.busy;
                    action.run();
                    return;
                }
                sessionRoot.hide();
                action.run();
            }

            Connections {
                target: Session
                function onActionFailed(label, code) {
                    sessionRoot.waitingFor = "";
                    sessionRoot.failedText = Translation.tr("%1 was refused. Nothing happened.").arg(label);
                }
            }

            // An armed action left alone goes back to asking.
            Timer {
                id: disarmTimer
                interval: 5000
                onTriggered: sessionRoot.armedIndex = -1
            }
            // Failsafe if a queued power action stalls without exiting or emitting an error.
            Timer {
                id: waitingFailsafe
                interval: 10000
                running: sessionRoot.waitingFor.length > 0
                onTriggered: {
                    const label = sessionRoot.waitingFor;
                    sessionRoot.waitingFor = "";
                    sessionRoot.failedText = Translation.tr("%1 did not finish. Nothing happened.").arg(label);
                }
            }
            // Opened from the palette's Restart or Shut down: already armed on it, so the palette's Enter asks the same
            // second question the screen asks, and a second Enter (or a click on "Press again") runs it.
            Component.onCompleted: {
                const i = GlobalStates.sessionArm;
                GlobalStates.sessionArm = -1;
                if (i >= 0 && sessionRoot.twoPress.includes(i)) {
                    sessionRoot.focusIndex = i;
                    sessionRoot.armedIndex = i;
                    sessionRoot.armedAt = Date.now();
                    disarmTimer.restart();
                }
            }

            MouseArea {
                anchors.fill: parent
                onClicked: sessionRoot.hide()
            }

            Item {
                id: keys
                focus: true
                Keys.onPressed: event => {
                    const n = sessionRoot.actions.length;
                    const back = event.key === Qt.Key_Left || event.key === Qt.Key_Backtab;
                    if (event.key === Qt.Key_Escape) {
                        if (sessionRoot.armedIndex >= 0) {
                            sessionRoot.armedIndex = -1;
                            event.accepted = true;
                            return;
                        }
                        // hide() tears this window down: nothing below may touch it again
                        sessionRoot.hide();
                        event.accepted = true;
                        return;
                    } else if (event.key === Qt.Key_Right || event.key === Qt.Key_Tab) {
                        sessionRoot.focusIndex = (sessionRoot.focusIndex + 1) % n;
                    } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Backtab) {
                        sessionRoot.focusIndex = (sessionRoot.focusIndex + n - 1) % n;
                    } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Up) {
                        // Two rows of four: up and down are the same jump between them.
                        sessionRoot.focusIndex = (sessionRoot.focusIndex + 4) % n;
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                        sessionRoot.activate(sessionRoot.focusIndex);
                        event.accepted = true;
                        return;
                    } else {
                        return;
                    }
                    // Hibernate and Firmware are left out where they cannot work: the focus steps over them
                    while (!sessionRoot.shown(sessionRoot.focusIndex))
                        sessionRoot.focusIndex = (sessionRoot.focusIndex + (back ? n - 1 : 1)) % n;
                    if (sessionRoot.armedIndex >= 0 && sessionRoot.armedIndex !== sessionRoot.focusIndex)
                        sessionRoot.armedIndex = -1;
                    event.accepted = true;
                }
            }

            // The panel: the control panel's corner, silhouette and rise.
            Item {
                id: entranceWrapper
                readonly property int cove: 12
                readonly property real contentHeight: column.implicitHeight + 2 * 20 + cove
                anchors.right: parent.right
                width: Math.max(Appearance.sizes.sidebarWidth, column.implicitWidth + 40) + cove
                height: contentHeight
                property real offsetScale: 1
                y: parent.height - contentHeight + contentHeight * offsetScale
                Behavior on offsetScale {
                    Anim {}
                }
                Component.onCompleted: offsetScale = 0

                // Clicks on the panel itself must not reach the scrim's MouseArea.
                MouseArea {
                    anchors.fill: parent
                }

                DockedRect {
                    anchors.fill: parent
                    edge: "bottom-right"
                    cornerRadius: S.DS.rWindow
                    fillet: entranceWrapper.cove
                    color: S.DS.panelGround
                    borderWidth: 0
                    borderColor: "transparent"
                }

                ColumnLayout {
                    id: column
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.leftMargin: entranceWrapper.cove + 20
                    anchors.rightMargin: 20
                    anchors.topMargin: entranceWrapper.cove + 20
                    spacing: 18

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        S.TText {
                            text: Translation.tr("Session")
                            role: "section"
                            size: 16
                            wght: 540
                            ink: "main"
                        }
                        Item { Layout.fillWidth: true }
                        S.TGlyph {
                            visible: sessionRoot.waitingFor.length === 0 && sessionRoot.armedText.length > 0
                            text: "warning"
                            size: 15
                            ink: "risk"
                        }
                        S.TText {
                            id: statusText
                            text: sessionRoot.waitingFor.length > 0
                                ? `${sessionRoot.waitingFor}…`
                                : sessionRoot.armedText.length > 0
                                    ? sessionRoot.armedText
                                    : Translation.tr("Esc to cancel")
                            role: "meta"
                            size: 13
                            wght: sessionRoot.armedText.length > 0 && sessionRoot.waitingFor.length === 0 ? 540 : 450
                            ink: sessionRoot.armedText.length > 0 && sessionRoot.waitingFor.length === 0 ? "risk" : "meta"
                        }
                    }

                    // Four big: glyph disc, label under.
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Repeater {
                            model: 4
                            delegate: Item {
                                required property int index
                                Layout.fillWidth: true
                                implicitWidth: bigColumn.implicitWidth
                                implicitHeight: bigColumn.implicitHeight
                                ColumnLayout {
                                    id: bigColumn
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    spacing: 6
                                    BigAction {
                                        id: bigAction
                                        Layout.alignment: Qt.AlignHCenter
                                        actionIndex: index
                                        surfFill: S.DS.washSubtle
                                        surfHover: S.DS.washHover
                                        accentFill: S.DS.accent
                                        onAccentInk: S.DS.accentInk
                                        mainInk: S.DS.inkMain
                                        riskInk: S.DS.risk
                                    }
                                    S.TText {
                                        Layout.alignment: Qt.AlignHCenter
                                        text: sessionRoot.armedIndex === index
                                            ? Translation.tr("Press again")
                                            : sessionRoot.actions[index].label
                                        role: "meta"
                                        size: 13
                                        wght: sessionRoot.armedIndex === index ? 540 : 450
                                        ink: sessionRoot.armedIndex === index
                                            ? "risk"
                                            : (sessionRoot.focusIndex === index || bigAction.hovered) ? "main" : "sec"
                                    }
                                }
                            }
                        }
                    }

                    // Four small: text pills in one row.
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Repeater {
                            model: 4
                            delegate: SmallAction {
                                required property int index
                                Layout.fillWidth: true
                                visible: sessionRoot.shown(actionIndex)
                                actionIndex: index + 4
                                surfActive: S.DS.washActive
                                surfHover: S.DS.washHover
                                accentInk: S.DS.accent
                                mainInk: S.DS.inkMain
                                secInk: S.DS.inkSec
                                riskInk: S.DS.risk
                            }
                        }
                    }

                    // Warnings, text only, only when true.
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        visible: SessionWarnings.downloadRunning || SessionWarnings.packageManagerRunning || SessionWarnings.agentWorking || IslandController.workUnsaved || sessionRoot.failedText.length > 0
                        Warning {
                            visible: sessionRoot.failedText.length > 0
                            text: sessionRoot.failedText
                        }
                        Warning {
                            visible: IslandController.workUnsaved
                            text: Translation.tr("Uncommitted work: %1").arg(IslandController.unsavedLine)
                        }
                        Warning {
                            visible: SessionWarnings.agentWorking
                            text: (SessionWarnings.agentTitles.length > 1 ? Translation.tr("Agents are still working: %1") : Translation.tr("An agent is still working: %1"))
                                .arg(SessionWarnings.agentTitles.join(", "))
                        }
                        Warning {
                            visible: SessionWarnings.downloadRunning
                            text: Translation.tr("A download may be in progress")
                        }
                        Warning {
                            visible: SessionWarnings.packageManagerRunning
                            text: Translation.tr("The package manager is running")
                        }
                    }
                }
            }

            // Stratum action disc (self-contained without qs.modules.stratum type refs for session-screen-keys.test.mjs).
            component BigAction: Item {
                id: big
                property int actionIndex: 0
                property color surfFill: ColorUtils.transparentize(Appearance.colors.colOnSurface, 0.92)
                property color surfHover: ColorUtils.transparentize(Appearance.colors.colOnSurface, 0.86)
                property color accentFill: Appearance.colors.colPrimary
                property color onAccentInk: Appearance.colors.colOnPrimary
                property color mainInk: Appearance.colors.colOnSurface
                property color riskInk: Appearance.colors.colError ?? Appearance.colors.colPrimary
                readonly property bool current: sessionRoot.focusIndex === actionIndex
                readonly property bool armed: sessionRoot.armedIndex === actionIndex
                readonly property bool hovered: bigMa.containsMouse
                implicitWidth: 56
                implicitHeight: 56
                // One action at a time: while the session is on its way out the rest go quiet.
                enabled: sessionRoot.waitingFor.length === 0
                scale: (bigMa.pressed && enabled) ? 0.97 : 1.0
                Behavior on scale { NumberAnimation { duration: bigMa.pressed ? 0 : 100 } }

                // Armed uses a calm dark disc + subtle risk ring & glyph (never a thick filled red box).
                Rectangle {
                    anchors.fill: parent
                    radius: height / 2
                    color: big.armed
                        ? ColorUtils.transparentize(big.riskInk, 0.86)
                        : big.current ? big.accentFill
                        : big.hovered ? big.surfHover : big.surfFill
                    border.width: big.armed ? 2 : 0
                    border.color: big.riskInk
                    Behavior on color { ColorAnimation { duration: 100 } }
                }
                MaterialSymbol {
                    anchors.centerIn: parent
                    text: sessionRoot.actions[big.actionIndex].icon
                    iconSize: 25
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    color: big.armed ? big.riskInk : big.current ? big.onAccentInk : big.mainInk
                }
                MouseArea {
                    id: bigMa
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: big.enabled
                    cursorShape: big.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: sessionRoot.activate(big.actionIndex)
                }
            }

            // Stratum action pill (self-contained without qs.modules.stratum type refs for session-screen-keys.test.mjs).
            component SmallAction: Item {
                id: small
                property int actionIndex: 0
                property color surfActive: ColorUtils.transparentize(Appearance.colors.colOnSurface, 0.89)
                property color surfHover: ColorUtils.transparentize(Appearance.colors.colOnSurface, 0.92)
                property color accentInk: Appearance.colors.colPrimary
                property color mainInk: Appearance.colors.colOnSurface
                property color secInk: Appearance.colors.colSubtext
                property color riskInk: Appearance.colors.colError ?? Appearance.colors.colPrimary
                readonly property bool current: sessionRoot.focusIndex === actionIndex
                readonly property bool armed: sessionRoot.armedIndex === actionIndex
                readonly property bool hovered: smallMa.containsMouse
                implicitWidth: Math.max(64, smallLbl.implicitWidth + 18)
                implicitHeight: 32
                enabled: sessionRoot.waitingFor.length === 0
                scale: (smallMa.pressed && enabled) ? 0.97 : 1.0
                Behavior on scale { NumberAnimation { duration: smallMa.pressed ? 0 : 100 } }

                Rectangle {
                    anchors.fill: parent
                    radius: height / 2
                    color: small.armed
                        ? ColorUtils.transparentize(small.riskInk, 0.86)
                        : small.current ? small.surfActive
                        : small.hovered ? small.surfHover : "transparent"
                    border.width: small.armed ? 1 : 0
                    border.color: ColorUtils.transparentize(small.riskInk, 0.45)
                    Behavior on color { ColorAnimation { duration: 100 } }
                }
                StyledText {
                    id: smallLbl
                    anchors.centerIn: parent
                    text: small.armed
                        ? (typeof Translation !== "undefined" ? Translation.tr("Press again") : "Press again")
                        : sessionRoot.actions[small.actionIndex].label
                    font.pixelSize: 13
                    font.weight: (small.armed || small.current) ? Font.Medium : Font.Normal
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    color: small.armed ? small.riskInk : (small.current || small.hovered) ? small.mainInk : small.secInk
                }
                MouseArea {
                    id: smallMa
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: small.enabled
                    cursorShape: small.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: sessionRoot.activate(small.actionIndex)
                }
            }

            component Warning: RowLayout {
                property alias text: warningText.text
                spacing: 6
                S.TGlyph {
                    text: "warning"
                    size: 16
                    ink: "risk"
                }
                S.TText {
                    id: warningText
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    role: "meta"
                    size: 13
                    ink: "risk"
                }
            }
        }
    }

    IpcHandler {
        target: "session"

        function toggle(): void {
            GlobalStates.sessionOpen = !GlobalStates.sessionOpen;
        }

        function close(): void {
            GlobalStates.sessionOpen = false;
        }

        function open(): void {
            GlobalStates.sessionOpen = true;
        }
    }

    CompositorGlobalShortcut {
        name: "sessionToggle"
        description: "Toggles session screen on press"

        onPressed: {
            GlobalStates.sessionOpen = !GlobalStates.sessionOpen;
        }
    }

    CompositorGlobalShortcut {
        name: "sessionOpen"
        description: "Opens session screen on press"

        onPressed: {
            GlobalStates.sessionOpen = true;
        }
    }

    CompositorGlobalShortcut {
        name: "sessionClose"
        description: "Closes session screen on press"

        onPressed: {
            GlobalStates.sessionOpen = false;
        }
    }
}
