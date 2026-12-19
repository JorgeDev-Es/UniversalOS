import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: screenCorners
    readonly property Toplevel activeWindow: ToplevelManager.activeToplevel

    property var actionForCorner: ({
        // The bottom corners take their action from the settings; the top ones do too (2026-11-09:
        // they were hard-wired to the palette and the notification centre).
        [RoundCorner.CornerEnum.TopLeft]: () => GlobalStates.toggleState(Config.options.sidebar.cornerOpen.topLeftAction),
        [RoundCorner.CornerEnum.TopRight]: () => GlobalStates.toggleState(Config.options.sidebar.cornerOpen.topRightAction),
        [RoundCorner.CornerEnum.BottomLeft]: () => GlobalStates.toggleState(Config.options.sidebar.cornerOpen.bottomLeftAction),
        [RoundCorner.CornerEnum.BottomRight]: () => GlobalStates.toggleState(Config.options.sidebar.cornerOpen.bottomRightAction)
    })

    // The four corners of a screen in two windows, a strip along the top and one along the bottom: each window has a
    // renderer of its own, and four of them were a third of the shell's memory (313 MB of 960 on a 1080p test
    // computer, 2026-11-04). Wrapped in LazyLoader so fullscreen/disabled strips allocate 0 idle Wayland surfaces.
    component CornerStrip: LazyLoader {
        id: stripLoader
        required property var screen
        property bool top
        property bool fullscreen

        readonly property bool decorationVisible: (Config.options.appearance.fakeScreenRounding === 1 || (Config.options.appearance.fakeScreenRounding === 2 && !fullscreen))
        readonly property bool cornersActive: Config.options.sidebar.cornerOpen.enable && !fullscreen
        readonly property string notificationPosition: {
            const raw = Config.options.notifications.position ?? "top_right"
            if (raw === "top") return "top_right"
            if (raw === "bottom") return "bottom_right"
            return raw
        }
        // NotificationPopup's `showing`, for the window that is not there
        readonly property bool panelShowing: GlobalStates.notificationCenterOpen || Notifications.popupList.length > 0
        readonly property bool doorEdgeMatches: stripLoader.top === stripLoader.notificationPosition.startsWith("top")
            && stripLoader.screen?.name === Hyprland.focusedMonitor?.name && !stripLoader.panelShowing

        active: stripLoader.decorationVisible || stripLoader.cornersActive || stripLoader.doorEdgeMatches

        PanelWindow {
            id: strip
            screen: stripLoader.screen
            visible: true
            readonly property bool top: stripLoader.top
            readonly property bool fullscreen: stripLoader.fullscreen
            readonly property bool deadPixel: Config.options.interactions.deadPixelWorkaround.enable
            readonly property bool decorationVisible: stripLoader.decorationVisible
            readonly property string notificationPosition: stripLoader.notificationPosition

            exclusionMode: ExclusionMode.Ignore
            mask: Region {
                Region { item: leftArea.active ? leftArea : null }
                Region { item: rightArea.active ? rightArea : null }
                Region { item: door.active ? door : null }
            }
            WlrLayershell.namespace: "quickshell:screenCorners"
            WlrLayershell.layer: WlrLayer.Overlay
            color: "transparent"

            anchors {
                top: strip.top
                bottom: !strip.top
                left: true
                right: true
            }
            margins {
                right: strip.deadPixel * -1
                bottom: (strip.deadPixel && !strip.top) * -1
            }

            implicitHeight: Math.max(Appearance.rounding.screenRounding, leftArea.implicitHeight, rightArea.implicitHeight)

            RoundCorner {
                id: leftCorner
                x: 0
                y: strip.top ? 0 : Math.max(0, strip.height - height)
                visible: strip.decorationVisible
                corner: strip.top ? RoundCorner.CornerEnum.TopLeft : RoundCorner.CornerEnum.BottomLeft
                bottomVisualMargin: (strip.deadPixel && !strip.top) * 1
                implicitSize: Appearance.rounding.screenRounding
            }
            RoundCorner {
                id: rightCorner
                x: Math.max(0, strip.width - width)
                y: strip.top ? 0 : Math.max(0, strip.height - height)
                visible: strip.decorationVisible
                corner: strip.top ? RoundCorner.CornerEnum.TopRight : RoundCorner.CornerEnum.BottomRight
                rightVisualMargin: strip.deadPixel * 1
                bottomVisualMargin: (strip.deadPixel && !strip.top) * 1
                implicitSize: Appearance.rounding.screenRounding
            }

            // The notification centre's door: sits along the non-overlapping segment adjacent to
            // the corner gesture area so rightArea/leftArea never overlap door destructively
            // (and positioned via explicit x/y rather than undefined anchor toggles).
            Item {
                id: door
                readonly property bool isLeftPos: strip.notificationPosition.endsWith("left")
                readonly property bool isRightPos: strip.notificationPosition.endsWith("right")
                readonly property real cornerInset: isRightPos && rightArea.active
                    ? Math.max(rightArea.width, Config.options.sidebar.cornerOpen.cornerRegionWidth)
                    : isLeftPos && leftArea.active
                        ? Math.max(leftArea.width, Config.options.sidebar.cornerOpen.cornerRegionWidth)
                        : 0
                readonly property real spanWidth: Math.max(0, Appearance.sizes.notificationPopupWidth - cornerInset)
                readonly property bool active: stripLoader.doorEdgeMatches && spanWidth > 0

                visible: door.active
                width: door.spanWidth
                height: 3
                x: door.isLeftPos
                    ? door.cornerInset
                    : door.isRightPos
                        ? Math.max(0, strip.width - door.cornerInset - width - (strip.deadPixel ? 1 : 0))
                        : Math.round((strip.width - width) / 2)
                y: strip.top
                    ? 0
                    : Math.max(0, strip.height - height - (strip.deadPixel ? 1 : 0))

                Timer {
                    id: doorTimer
                    interval: 300
                    onTriggered: GlobalStates.notificationCenterOpen = true
                }
                HoverHandler {
                    onHoveredChanged: hovered ? doorTimer.restart() : doorTimer.stop()
                }
                // A click opens at once; the hover above is for the hand that only lingers.
                MouseArea {
                    anchors.fill: parent
                    onClicked: GlobalStates.notificationCenterOpen = true
                }
            }

            // Siblings of the corners, not children: an invisible parent takes no pointer input.
            CornerArea { id: leftArea; cornerItem: leftCorner; fullscreen: strip.fullscreen; stripWidth: strip.width; stripHeight: strip.height }
            CornerArea { id: rightArea; cornerItem: rightCorner; fullscreen: strip.fullscreen; stripWidth: strip.width; stripHeight: strip.height }
        }
    }

    // A corner's gesture area: its action on a press (or on arrival, when clickless), brightness or volume on a scroll
    component CornerArea: Loader {
        id: area
        required property RoundCorner cornerItem
        property bool fullscreen
        property real stripWidth: 0
        property real stripHeight: 0
        active: {
            if (!Config.options.sidebar.cornerOpen.enable) return false;
            if (area.fullscreen) return false;
            if (area.cornerItem.isTop && !area.cornerItem.isLeft && GlobalStates.notificationCenterOpen) return false;
            return true;
        }
        width: active ? Config.options.sidebar.cornerOpen.cornerRegionWidth : 0
        height: active ? Config.options.sidebar.cornerOpen.cornerRegionHeight : 0
        x: area.cornerItem.isLeft ? 0 : Math.max(0, area.stripWidth - width)
        y: area.cornerItem.isTop ? 0 : Math.max(0, area.stripHeight - height)

        sourceComponent: FocusedScrollMouseArea {
            id: mouseArea
            implicitWidth: Config.options.sidebar.cornerOpen.cornerRegionWidth
            implicitHeight: Config.options.sidebar.cornerOpen.cornerRegionHeight
            hoverEnabled: true
            // The corner actions toggle, so a hover fires once per visit: entering and then moving along
            // the edge strip would otherwise open the surface and shut it again.
            property bool clicklessFired: false
            onPositionChanged: {
                if (area.cornerItem.isBottom || mouseArea.clicklessFired) return;
                if (!Config.options.sidebar.cornerOpen.clicklessCornerEnd || !Config.options.sidebar.cornerOpen.clickless) return;
                const verticalOffset = Config.options.sidebar.cornerOpen.clicklessCornerVerticalOffset;
                const correctX = (area.cornerItem.isRight && mouseArea.mouseX >= mouseArea.width - 2) || (area.cornerItem.isLeft && mouseArea.mouseX <= 2);
                const correctY = (area.cornerItem.isTop && mouseArea.mouseY > verticalOffset || area.cornerItem.isBottom && mouseArea.mouseY < mouseArea.height - verticalOffset);
                if (correctX && correctY) {
                    mouseArea.clicklessFired = true;
                    screenCorners.actionForCorner[area.cornerItem.corner]();
                }
            }
            onEntered: {
                if (area.cornerItem.isBottom || mouseArea.clicklessFired) return;
                if (Config.options.sidebar.cornerOpen.clickless) {
                    mouseArea.clicklessFired = true;
                    screenCorners.actionForCorner[area.cornerItem.corner]();
                }
            }
            onExited: mouseArea.clicklessFired = false
            onPressed: {
                screenCorners.actionForCorner[area.cornerItem.corner]();
            }
            onScrollDown: {
                if (!Config.options.sidebar.cornerOpen.valueScroll)
                    return;
                if (area.cornerItem.isLeft)
                    Brightness.decreaseBrightness()
                else
                    Audio.decrementVolume()
            }
            onScrollUp: {
                if (!Config.options.sidebar.cornerOpen.valueScroll)
                    return;
                if (area.cornerItem.isLeft)
                    Brightness.increaseBrightness()
                else
                    Audio.incrementVolume()
            }
            onMovedAway: {
                if (!Config.options.sidebar.cornerOpen.valueScroll)
                    return;
                if (area.cornerItem.isLeft)
                    GlobalStates.osdBrightnessOpen = false;
                else
                    GlobalStates.osdVolumeOpen = false;
            }

            Loader {
                active: Config.options.sidebar.cornerOpen.visualize
                anchors.fill: parent
                sourceComponent: Rectangle {
                    color: Appearance.colors.colPrimary
                }
            }
        }
    }

    Variants {
        model: Quickshell.screens

        Scope {
            id: monitorScope
            required property var modelData
            property HyprlandMonitor monitor: Hyprland.monitorFor(modelData)

            // Hide when fullscreen
            property list<HyprlandWorkspace> workspacesForMonitor: Hyprland.workspaces.values.filter(workspace => workspace.monitor && workspace.monitor.name == (monitor?.name ?? modelData.name))
            property var activeWorkspaceWithFullscreen: workspacesForMonitor.filter(workspace => ((workspace.toplevels.values.filter(window => window.wayland?.fullscreen)[0] != undefined) && workspace.active))[0]
            property bool fullscreen: activeWorkspaceWithFullscreen != undefined
            // A special workspace open on top of the fullscreen window should bring corners back,
            // same reasoning as the bar's layer fix: fullscreen only buries them when nothing else is above it.
            property var thisMonitorData: HyprlandData.monitors.find(m => m.name === (monitor?.name ?? modelData.name))
            property bool specialOpen: (thisMonitorData?.specialWorkspace?.name ?? "") !== ""

            CornerStrip {
                screen: modelData
                top: true
                fullscreen: monitorScope.fullscreen && !monitorScope.specialOpen
            }
            CornerStrip {
                screen: modelData
                top: false
                fullscreen: monitorScope.fullscreen && !monitorScope.specialOpen
            }
        }
    }
}
