pragma ComponentBehavior: Bound
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import qs
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

MouseArea {
    id: root
    property bool vertical: Config.options.bar.vertical
    property bool isMaterial: Config.options.bar.cornerStyle === 3
    property bool borderless: Config.options.bar.borderless
    property bool hovered: containsMouse
    // Stays visible in the panel once updates have waited more than 7 days so people do not forget them
    readonly property bool stickyReminder: Updates.reminderSticky
    readonly property string readyHeadline: Updates.tacitVersion.length > 0
        ? `Tacit ${Updates.tacitVersion} is ready`
        : (Updates.count === 1 ? "1 update is ready" : `${Updates.count} updates are ready`)
    readonly property string barReminderText: Updates.count === 1 ? "1 update ready" : `${Updates.count} updates ready`

    implicitWidth: vertical ? Appearance.sizes.verticalBarWidth : (contentLoader.item?.implicitWidth ?? 0)
    implicitHeight: vertical ? (contentLoader.item?.implicitHeight ?? 0) : Appearance.sizes.barHeight

    hoverEnabled: Updates.available && !Config.options.bar.tooltips.clickToShow
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton

    onClicked: (mouse) => {
        if (mouse.button === Qt.LeftButton) {
            if (Updates.available) {
                if (!Config.options.bar.tooltips.clickToShow) {
                    if (GlobalStates.latchedPopup === updatesPopup)
                        root.closePopup()
                    else
                        GlobalStates.latchedPopup = updatesPopup
                }
            } else {
                Updates.openNotes()
            }
        }
    }

    onPressed: (mouse) => {
        if (mouse.button === Qt.RightButton) {
            Updates.refresh()
            mouse.accepted = false
        }
    }

    // Fallback for unmanaged non-Tacit-update systems (!Updates.available) only; managed Tacit installs use updatesPopup + Updates.qml.
    Process {
        id: updateProc
        command: ["bash", "-c", 'exec setsid -f -w bash -c "$1" </dev/null >/dev/null 2>&1', "_",
            `command_not_found_handle() { unset -f command_not_found_handle; notify-send '${StringUtils.shellSingleQuoteEscape(Translation.tr("Update didn't start"))}' '${StringUtils.shellSingleQuoteEscape(Translation.tr("Could not run the update command in the config file (apps.update)."))}' -a 'Shell'; return 127; }; ${Config.options.apps.update}`]
        onExited: (exitCode, exitStatus) => {
            if (exitCode === 127)
                return
            Updates.refresh()
            notifyTimer.restart()
        }
    }

    Timer {
        id: notifyTimer
        interval: 5000
        repeat: false
        onTriggered: {
            if (Updates.count === 0) {
                Quickshell.execDetached(["notify-send",
                    Translation.tr("Updates"),
                    Translation.tr("System up to date"),
                    "-a", "Shell"
                ])
            } else {
                Quickshell.execDetached(["notify-send",
                    Translation.tr("Updates"),
                    Translation.tr("Update cancelled — %1 updates still pending").arg(Updates.count),
                    "-a", "Shell", "-u", "normal"
                ])
            }
        }
    }

    Component {
        id: textComp
        StyledText {
            leftPadding: 5
            rightPadding: 3
            font.pixelSize: Appearance.font.pixelSize.small
            font.weight: root.stickyReminder ? Font.Medium : Font.Normal
            font.features: ({ "tnum": 1 })
            color: root.stickyReminder ? Tacit.accent
                : root.isMaterial ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer1
            text: root.stickyReminder && !root.vertical ? root.barReminderText : `${Updates.count}`
        }
    }

    Component {
        id: spinnerComp
        MaterialSymbol {
            id: updSpin
            leftPadding: 5
            rightPadding: 3
            text: "progress_activity"
            iconSize: Appearance.font.pixelSize.normal
            color: root.isMaterial ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer1
            RotationAnimation on rotation {
                from: 0; to: 360
                duration: 1000
                loops: Animation.Infinite
                running: updSpin.visible && (updSpin.Window.window?.visible ?? true)
            }
        }
    }

    Loader {
        id: contentLoader
        anchors.centerIn: parent
        sourceComponent: root.vertical ? colContent : rowContent
    }

    Component {
        id: rowContent
        RowLayout {
            spacing: 4

            MaterialSymbol {
                visible: !root.isMaterial
                Layout.alignment: Qt.AlignVCenter
                text: "system_update"
                iconSize: Appearance.font.pixelSize.normal
                color: root.stickyReminder ? Tacit.accent
                    : Updates.updateStronglyAdvised ? Tacit.risk
                    : Updates.updateAdvised ? Tacit.accent
                    : Appearance.colors.colOnLayer1
            }

            Rectangle {
                visible: root.isMaterial
                width: 24
                height: 24
                radius: Appearance.rounding.full
                color: root.stickyReminder ? Tacit.accent
                    : Updates.updateStronglyAdvised ? Appearance.m3colors.m3error
                    : Updates.updateAdvised ? Appearance.colors.colTertiary
                    : Appearance.colors.colPrimary

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "system_update"
                    iconSize: Appearance.font.pixelSize.normal
                    color: Appearance.colors.colOnPrimary
                }
            }

            AnimLoader {
                Layout.alignment: Qt.AlignVCenter
                sourceComp: Updates.checking ? spinnerComp : textComp
            }
        }
    }

    Component {
        id: colContent
        ColumnLayout {
            spacing: 4

            MaterialSymbol {
                visible: !root.isMaterial
                Layout.alignment: Qt.AlignHCenter
                text: "system_update"
                iconSize: Appearance.font.pixelSize.normal
                color: root.stickyReminder ? Tacit.accent
                    : Updates.updateStronglyAdvised ? Tacit.risk
                    : Updates.updateAdvised ? Tacit.accent
                    : Appearance.colors.colOnLayer1
            }

            Rectangle {
                visible: root.isMaterial
                width: 24
                height: 24
                radius: Appearance.rounding.full
                color: root.stickyReminder ? Tacit.accent
                    : Updates.updateStronglyAdvised ? Appearance.m3colors.m3error
                    : Updates.updateAdvised ? Appearance.colors.colTertiary
                    : Appearance.colors.colPrimary
                Layout.alignment: Qt.AlignHCenter

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "system_update"
                    iconSize: Appearance.font.pixelSize.normal
                    color: Appearance.colors.colOnPrimary
                }
            }

            AnimLoader {
                Layout.alignment: Qt.AlignHCenter
                sourceComp: Updates.checking ? spinnerComp : textComp
            }
        }
    }

    // Calm panel pop-up notice sharing the exact same Updates.qml actions as Settings and Session.reboot()
    property bool hoverBridge: false
    property bool confirmRestart: false
    readonly property bool manuallyLatched: !updatesPopup.clickToShow && GlobalStates.latchedPopup === updatesPopup
    readonly property bool popupContentHovered: popupHover.hovered

    Timer {
        id: confirmRestartTimer
        interval: 4000
        repeat: false
        onTriggered: root.confirmRestart = false
    }

    function triggerRestartNow() {
        if (Updates.restartWarning.length > 0 || root.confirmRestart) {
            confirmRestartTimer.stop()
            root.confirmRestart = false
            Updates.restartNow()
            return
        }
        root.confirmRestart = true
        confirmRestartTimer.restart()
    }

    function closePopup() {
        hoverCloseTimer.stop()
        confirmRestartTimer.stop()
        root.confirmRestart = false
        root.hoverBridge = false
        if (GlobalStates.latchedPopup === updatesPopup)
            GlobalStates.latchedPopup = null
    }

    function syncManualDismiss() {
        if (!updatesPopup.item)
            return
        if (root.manuallyLatched) {
            GlobalFocusGrab.addDismissable(updatesPopup.item)
            popupContent.forceActiveFocus()
        } else if (!updatesPopup.clickToShow) {
            GlobalFocusGrab.removeDismissable(updatesPopup.item)
        }
    }

    onContainsMouseChanged: {
        if (containsMouse) {
            hoverCloseTimer.stop()
            hoverBridge = true
        } else if (!popupContentHovered && !manuallyLatched) {
            hoverCloseTimer.restart()
        }
    }

    onPopupContentHoveredChanged: {
        if (popupContentHovered) {
            hoverCloseTimer.stop()
            hoverBridge = true
        } else if (!containsMouse && !manuallyLatched) {
            hoverCloseTimer.restart()
        }
    }

    onManuallyLatchedChanged: {
        if (!root.manuallyLatched && !root.containsMouse && !root.popupContentHovered) {
            hoverCloseTimer.stop()
            root.hoverBridge = false
        }
        syncManualDismiss()
    }
    Component.onDestruction: {
        if (updatesPopup.item && !updatesPopup.clickToShow)
            GlobalFocusGrab.removeDismissable(updatesPopup.item)
    }

    Timer {
        id: hoverCloseTimer
        interval: 220
        repeat: false
        onTriggered: {
            if (!root.containsMouse && !root.popupContentHovered)
                root.hoverBridge = false
        }
    }

    Connections {
        target: GlobalFocusGrab
        enabled: root.manuallyLatched
        function onDismissed() { root.closePopup() }
    }

    Connections {
        target: IslandController
        enabled: root.manuallyLatched
        function onCollapseExpansion() { root.closePopup() }
    }

    Connections {
        target: Updates
        function onRestartingChanged() {
            if (Updates.restarting)
                root.closePopup()
        }
    }

    StyledPopup {
        id: updatesPopup
        hoverTarget: root
        active: Updates.available && hoverTarget && (
            GlobalStates.latchedPopup === updatesPopup
            || (!clickToShow && (hoverTarget.containsMouse || root.hoverBridge || root.popupContentHovered))
        )
        onItemChanged: root.syncManualDismiss()

        Item {
            id: popupContent
            implicitWidth: popupCol.implicitWidth
            implicitHeight: popupCol.implicitHeight
            width: popupCol.implicitWidth
            height: popupCol.implicitHeight
            focus: true
            Keys.onEscapePressed: root.closePopup()

            HoverHandler {
                id: popupHover
            }

            ColumnLayout {
                id: popupCol
                implicitWidth: 292
                width: 292
                spacing: 10

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                MaterialSymbol {
                    text: Updates.restartFailed === "disk_full" ? "hard_drive"
                        : Updates.restartWarning.length > 0 ? "warning"
                        : "system_update"
                    iconSize: Appearance.font.pixelSize.larger
                    color: Updates.restartWarning.length > 0 || Updates.restartFailed.length > 0
                        ? Tacit.risk
                        : root.stickyReminder || Updates.ready ? Tacit.accent : Tacit.inkSec
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    StyledText {
                        Layout.fillWidth: true
                        text: Updates.ready ? root.readyHeadline
                            : Updates.count > 0 ? `${Updates.count} ${Updates.count === 1 ? "update" : "updates"} waiting`
                            : "Tacit is up to date"
                        font.pixelSize: Appearance.font.pixelSize.normal
                        font.weight: Font.Medium
                        color: Tacit.inkMain
                        wrapMode: Text.Wrap
                    }

                    StyledText {
                        Layout.fillWidth: true
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Updates.restartWarning.length > 0 || Updates.restartFailed.length > 0
                            ? Tacit.risk : Tacit.inkMeta
                        wrapMode: Text.Wrap
                        text: Updates.restarting ? "Getting ready to restart"
                            : Updates.restartWarning.length > 0 ? `${Updates.restartWarning} · update anyway, or wait`
                            : Updates.restartFailed === "battery" ? `Plug in to update · battery is at ${Updates.restartBattery}%`
                            : Updates.restartFailed === "disk_full" ? "Not enough free disk space · nothing changed"
                            : Updates.restartFailed === "reboot" ? "Couldn't restart · someone else may be signed in"
                            : Updates.tonightSet ? (Updates.nightSkipped.length > 0
                                ? `Didn't install last night · ${Updates.nightSkipped}`
                                : "Scheduled for tonight at 03:00 when plugged in and locked")
                            : root.stickyReminder ? `Waiting ${Updates.daysWaiting} days · installs while you restart`
                            : Updates.ready ? "Installs while the computer restarts"
                            : Updates.lastChangeSummary.length > 0 ? Updates.lastChangeSummary
                            : "Nothing waiting right now"
                    }
                }
            }

            // Separated plain counts (System vs Apps, marking outside-Tacit apps clearly)
            StyledText {
                visible: Updates.ready && (Updates.systemUpdateCount > 0 || Updates.appUpdateCount > 0)
                Layout.fillWidth: true
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Tacit.inkSec
                wrapMode: Text.Wrap
                text: {
                    const parts = [];
                    if (Updates.systemUpdateCount > 0)
                        parts.push(`System (${Updates.systemUpdateCount})`);
                    if (Updates.appUpdateCount > 0) {
                        const ext = Updates.externalAppUpdateCount > 0
                            ? `, ${Updates.externalAppUpdateCount} from outside Tacit` : "";
                        parts.push(`Apps (${Updates.appUpdateCount}${ext})`);
                    }
                    return parts.join(" · ");
                }
            }

            RowLayout {
                visible: (Updates.ready || Updates.tonightSet) && !Updates.restarting
                Layout.fillWidth: true
                spacing: 12

                // Primary/secondary text-ink actions (no thick filled red pills)
                Item {
                    id: tonightAction
                    visible: !Updates.tonightSet && Updates.ready
                    implicitWidth: tonightLbl.implicitWidth + 12
                    implicitHeight: 28
                    activeFocusOnTab: true
                    Keys.onReturnPressed: { Updates.tonight(); root.closePopup(); }
                    Keys.onSpacePressed: { Updates.tonight(); root.closePopup(); }

                    StyledText {
                        id: tonightLbl
                        anchors.centerIn: parent
                        text: "Update tonight"
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.Medium
                        color: tonightMa.containsMouse || tonightAction.activeFocus ? Tacit.inkMain : Tacit.inkSec
                    }
                    MouseArea {
                        id: tonightMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { Updates.tonight(); root.closePopup(); }
                    }
                }

                Item {
                    id: cancelTonightAction
                    visible: Updates.tonightSet
                    implicitWidth: cancelLbl.implicitWidth + 12
                    implicitHeight: 28
                    activeFocusOnTab: true
                    Keys.onReturnPressed: { Updates.cancelTonight(); root.closePopup(); }
                    Keys.onSpacePressed: { Updates.cancelTonight(); root.closePopup(); }

                    StyledText {
                        id: cancelLbl
                        anchors.centerIn: parent
                        text: "Cancel tonight"
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.Medium
                        color: cancelMa.containsMouse || cancelTonightAction.activeFocus ? Tacit.inkMain : Tacit.inkSec
                    }
                    MouseArea {
                        id: cancelMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { Updates.cancelTonight(); root.closePopup(); }
                    }
                }

                Item {
                    id: nowAction
                    visible: Updates.ready
                    implicitWidth: nowLbl.implicitWidth + 12
                    implicitHeight: 28
                    activeFocusOnTab: true
                    Keys.onReturnPressed: root.triggerRestartNow()
                    Keys.onSpacePressed: root.triggerRestartNow()

                    StyledText {
                        id: nowLbl
                        anchors.centerIn: parent
                        text: Updates.restartWarning.length > 0
                            ? "Restart anyway"
                            : (root.confirmRestart ? "Press again to restart" : "Update now")
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.Medium
                        color: Updates.restartWarning.length > 0 || root.confirmRestart ? Tacit.risk : Tacit.accent
                    }
                    MouseArea {
                        id: nowMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.triggerRestartNow()
                    }
                }

                Item { Layout.fillWidth: true }

                Item {
                    id: detailsAction
                    implicitWidth: detailsLbl.implicitWidth + 8
                    implicitHeight: 28
                    activeFocusOnTab: true
                    Keys.onReturnPressed: { Updates.openNotes(); root.closePopup(); }
                    Keys.onSpacePressed: { Updates.openNotes(); root.closePopup(); }

                    StyledText {
                        id: detailsLbl
                        anchors.centerIn: parent
                        text: "Details"
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: detailsMa.containsMouse || detailsAction.activeFocus ? Tacit.inkMain : Tacit.inkMeta
                    }
                    MouseArea {
                        id: detailsMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { Updates.openNotes(); root.closePopup(); }
                    }
                }
            }
            }
        }
    }
}
