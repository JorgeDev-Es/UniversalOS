import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.stratum as S
import QtQuick
import Quickshell.Io
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Tacit.Kit

Scope {
    id: root
    // Control panel measure: 416 px wide (unified with Notification Center).
    property int sidebarWidth: 416
    readonly property bool centerOnly: Config.options.bar.layouts.leftLayout.length === 0 && Config.options.bar.layouts.rightLayout.length === 0 && !Config.options.bar.vertical

    property string pendingDelayedTool: ""
    function scheduleDelayedTool(tool) {
        root.pendingDelayedTool = tool;
        delayedToolTimer.restart();
    }
    Timer {
        id: delayedToolTimer
        // Wait past the panel exit animation so the closing panel is never frozen into screenshots or hyprpicker.
        interval: S.DS.dur(260)
        repeat: false
        onTriggered: {
            const tool = root.pendingDelayedTool;
            root.pendingDelayedTool = "";
            if (tool === "screenshot") {
                Quickshell.execDetached(["qs", "-p", Quickshell.shellPath(""), "ipc", "call", "region", "screenshot"]);
            } else if (tool === "colorpicker") {
                IslandController.pickColor();
            }
        }
    }

    // factory-allow: eager-hidden-panelwindow — keeps layer surface through the 400ms slide-out exit animation
    PanelWindow {
        id: panelWindow

        readonly property bool animatedEntrance: WM.compositor !== "hyprland"
        property bool reallyVisible: false
        // Keeping the panel built waits until the shell has settled, so building it does not
        // block the first bar frames.
        property bool settled: false
        Timer {
            interval: 5000
            running: true
            onTriggered: panelWindow.settled = true
        }
        visible: reallyVisible
        // The monitor in use when the panel was opened; fixed until the next open so a
        // focus change does not carry the open panel to another screen.
        property var openScreen: null
        screen: openScreen

        Component.onCompleted: reallyVisible = GlobalStates.sidebarRightOpen

        Connections {
            target: GlobalStates
            function onSidebarRightOpenChanged() {
                if (GlobalStates.sidebarRightOpen) {
                    delayedToolTimer.stop();
                    root.pendingDelayedTool = "";
                    // only while it is down: opened again during the exit slide it stays where it is, since
                    // moving a mapped layer surface would carry it out from under the pointer
                    if (!panelWindow.reallyVisible)
                        panelWindow.openScreen = Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name)
                            ?? Quickshell.screens.find(s => s.name === WM.focusedMonitor?.name)
                            ?? Quickshell.screens[0] ?? null;
                    closeAnimTimer.stop();
                    panelWindow.reallyVisible = true;
                    // Opened again during the exit slide, `visible` never changes, and a click-away has emptied the grab
                    GlobalFocusGrab.addDismissable(panelWindow);
                } else {
                    // The shell owns the exit slide on every compositor now (Hyprland's
                    // layer animation is off for this namespace), so always let it finish.
                    closeAnimTimer.restart();
                }
            }
        }

        Timer {
            id: closeAnimTimer
            // Matches the exit slide duration so the layer unmaps immediately once tucked away.
            interval: S.DS.dur(220)
            onTriggered: panelWindow.reallyVisible = false
        }

        function hide() {
            GlobalStates.sidebarRightOpen = false;
        }

        onVisibleChanged: {
            if (visible) {
                GlobalFocusGrab.addDismissable(panelWindow);
            } else {
                GlobalFocusGrab.removeDismissable(panelWindow);
            }
        }

        Connections {
            target: GlobalFocusGrab
            function onDismissed() {
                panelWindow.hide();
            }
        }

        exclusiveZone: 0
        // Bottom-right corner, sized to its content (see SidebarRightContent.qml). The window
        // is the body plus one cove on the left and one above (DockedRect corner mode).
        readonly property int cove: 12
        implicitWidth: Math.min(sidebarWidth, Math.max(320, (screen?.width ?? 1920) - cove)) + cove
        // What the panel may never exceed: the screen minus the notch's reserved band, its height and its distance from
        // the top (Island.qml's exclusiveZone). Past it the panel scrolls
        // its own content (SidebarRightContent.qml), because anything above the window's top
        // edge is outside the layer surface, where nothing is drawn and nothing is clickable.
        readonly property real panelMaxHeight: (screen?.height ?? 1080)
            - Config.options.island.reservedHeight - Config.options.island.topMargin - cove
        // Constant, like the notch's window: a layer surface cannot animate a resize, so the
        // window is as tall as the panel can ever get and the panel animates inside it. The
        // mask keeps the empty part click-through.
        implicitHeight: panelMaxHeight + cove
        // The click area is the part of the panel still inside the window. It is its own item
        // because a slide is a transform on entranceWrapper, and the mask must never leave the
        // surface.
        mask: Region {
            item: maskBox
        }
        WlrLayershell.namespace: "quickshell:sidebarRight"
        // under a fullscreen window the Top layer is buried: the panel took the keyboard unseen. Overlay while open there
        readonly property bool overFullscreen: WM.fullscreenOnMonitor(Hyprland.monitorFor(panelWindow.screen)?.name)
        WlrLayershell.layer: GlobalStates.sidebarRightOpen && panelWindow.overFullscreen ? WlrLayer.Overlay : WlrLayer.Top
        WlrLayershell.keyboardFocus: GlobalStates.sidebarRightOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        color: "transparent"

        anchors {
            right: true
            bottom: true
        }

        Item {
            anchors.fill: parent

            MouseArea {
                id: outsideClickArea
                anchors.fill: parent
                enabled: panelWindow.animatedEntrance
                visible: panelWindow.animatedEntrance
                onClicked: panelWindow.hide()
            }

            Item {
                id: maskBox
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: Math.max(0, Math.min(entranceWrapper.contentHeight * (1 - entranceWrapper.offsetScale), parent.height))
            }

            Item {
                id: entranceWrapper
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                clip: true

                readonly property bool open: GlobalStates.sidebarRightOpen
                readonly property real contentHeight: (sidebarContentLoader.item?.implicitHeight ?? 0) + panelWindow.cove
                // The palette's motion, turned to this edge: the whole panel rises out of the
                // bottom edge as one piece. A standard curve, not the overshooting spatial one:
                // a docked silhouette that overshoots lifts off the edge it docks into.
                property real offsetScale: open ? 0 : 1
                height: contentHeight
                transform: Translate { y: entranceWrapper.contentHeight * entranceWrapper.offsetScale }

                Behavior on offsetScale {
                    NumberAnimation {
                        duration: S.DS.dur(entranceWrapper.open ? 280 : 210)
                        easing.type: entranceWrapper.open ? Easing.OutCubic : Easing.InCubic
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: (mouse) => { mouse.accepted = true }
                    z: -1
                }

                Loader {
                    id: sidebarContentLoader
                    // The body sits flush in the corner; the cove to its left and the cove
                    // above it are drawn by the DockedRect inside SidebarRightContent.qml.
                    active: panelWindow.reallyVisible || (panelWindow.settled && Config?.options.sidebar.keepRightSidebarLoaded)
                    visible: active
                    anchors {
                        left: parent.left
                        right: parent.right
                        bottom: parent.bottom
                        leftMargin: panelWindow.cove
                    }
                    height: item?.implicitHeight ?? 0

                    focus: GlobalStates.sidebarRightOpen
                    Keys.onPressed: event => {
                        if (event.key === Qt.Key_Escape) {
                            if (sidebarContentLoader.item?.hasOpenPage) {
                                sidebarContentLoader.item.closePages();
                            } else {
                                panelWindow.hide();
                            }
                            event.accepted = true;
                        }
                    }

                    sourceComponent: SidebarRightContent {
                        sidebarWidth: root.sidebarWidth
                        maxHeight: panelWindow.panelMaxHeight
                        panelVisible: panelWindow.reallyVisible
                        onDelayedToolRequested: tool => root.scheduleDelayedTool(tool)
                    }
                }
            }
        }

        IpcHandler {
            target: "sidebarRight"

            function toggle(): void {
                GlobalStates.sidebarRightOpen = !GlobalStates.sidebarRightOpen;
            }

            function close(): void {
                GlobalStates.sidebarRightOpen = false;
            }

            function open(): void {
                GlobalStates.sidebarRightOpen = true;
            }

            // the panel on its sound section
            function openSound(): void {
                GlobalStates.sidebarRightSection = "showAudioOutputDialog";
                GlobalStates.sidebarRightOpen = true;
            }
        }

        CompositorGlobalShortcut {
            name: "sidebarRightToggle"
            description: "Toggles right sidebar on press"

            onPressed: {
                GlobalStates.sidebarRightOpen = !GlobalStates.sidebarRightOpen;
            }
        }
        CompositorGlobalShortcut {
            name: "sidebarRightOpen"
            description: "Opens right sidebar on press"

            onPressed: {
                GlobalStates.sidebarRightOpen = true;
            }
        }
        CompositorGlobalShortcut {
            name: "sidebarRightClose"
            description: "Closes right sidebar on press"

            onPressed: {
                GlobalStates.sidebarRightOpen = false;
            }
        }
    }
}
