pragma ComponentBehavior: Bound

import qs
import qs.services
import qs.modules.common
import qs.modules.stratum as S
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import "WindowSwitcherLogic.js" as Logic

/**
 * Tacit-native Alt+Tab window switcher.
 *
 * Dedicated, borderless Stratum overlay on WlrLayer.Overlay backed by LazyLoader
 * (0 idle Wayland surfaces, 0% idle CPU). Steps through open windows in true MRU
 * (focusHistoryID) order, supports rapid double-tap via optimistic head promotion,
 * arrow/Shift+Tab navigation, Escape cancel, and triple-redundant Alt-release commit.
 */
Scope {
    id: root

    property var session: Logic.createSession()
    readonly property bool open: root.session.active
    readonly property var items: root.session.items
    readonly property int selectedIndex: root.session.selectedIndex
    readonly property int activeWorkspaceId: root.session.activeWorkspaceId
    property var targetScreen: null

    Binding {
        target: GlobalStates
        property: "windowSwitcherOpen"
        value: root.open
    }

    function resolveEntryName(cls) {
        if (!cls)
            return "";
        const entry = DesktopEntries.byId(cls) ?? DesktopEntries.heuristicLookup(cls);
        return entry?.name ?? "";
    }

    function resolveIconPath(cls) {
        if (!cls)
            return "";
        const icon = AppSearch.guessIcon(cls);
        if (!icon || icon === "image-missing" || icon === "application-x-executable")
            return "";
        return Quickshell.iconPath(icon, true);
    }

    function currentActiveWorkspaceId() {
        const mon = WM.focusedMonitor?.name ?? Hyprland.focusedMonitor?.name ?? "";
        const monWs = mon.length > 0 ? WM.activeWorkspaceForMonitor(mon) : null;
        const id = monWs?.id ?? WM.activeWorkspace?.id ?? HyprlandData.activeWorkspace?.id ?? 1;
        return (id >= 1 && id <= 100) ? id : 1;
    }

    function pickScreen() {
        const mon = WM.focusedMonitor?.name ?? Hyprland.focusedMonitor?.name ?? "";
        root.targetScreen = Quickshell.screens.find(s => s.name === mon) ?? Quickshell.screens[0] ?? null;
    }

    function step(dir) {
        if (GlobalStates.screenLocked)
            return;
        if (!root.session.active) {
            const opts = {
                heldMap: WindowBand.held,
                activeWorkspaceId: root.currentActiveWorkspaceId(),
                resolveEntryName: root.resolveEntryName,
                resolveIconPath: root.resolveIconPath,
                nowMs: Date.now()
            };
            const next = Logic.stepSession(root.session, dir, HyprlandData.windowList, opts);
            if (!next.active)
                return;
            if (GlobalStates.overviewOpen)
                GlobalStates.overviewOpen = false;
            root.pickScreen();
            root.session = next;
            return;
        }
        root.session = Logic.stepSession(root.session, dir, null, null);
    }

    function commit() {
        if (!root.session.active)
            return;
        const res = Logic.commitSession(root.session, Date.now());
        root.session = res.session;
        if (res.address.length > 0) {
            WM.focusWindow(res.address);
            HyprlandData.updateWindowList();
        }
    }

    function cancel() {
        if (!root.session.active)
            return;
        root.session = Logic.cancelSession(root.session);
    }

    function pickAndCommit(index) {
        if (!root.session.active)
            return;
        root.session = Logic.selectIndex(root.session, index);
        root.commit();
    }

    Connections {
        target: GlobalStates
        function onScreenLockedChanged() {
            if (GlobalStates.screenLocked)
                root.cancel();
        }
    }

    LazyLoader {
        id: switcherLoader
        active: root.open

        component: PanelWindow {
            id: switcherWin
            screen: root.targetScreen ?? Quickshell.screens[0]
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            exclusiveZone: 0
            WlrLayershell.namespace: "quickshell:windowSwitcher"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            // Click outside the switcher card cancels without changing focus
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onPressed: root.cancel()
            }

            WindowSwitcherCard {
                id: card
                anchors.centerIn: parent
                items: root.items
                selectedIndex: root.selectedIndex
                activeWorkspaceId: root.activeWorkspaceId
                maxWidth: Math.min(960, Math.max(320, switcherWin.width - 64))
                focus: true
                scale: 0.975
                opacity: 0

                Component.onCompleted: {
                    card.scale = 1.0;
                    card.opacity = 1.0;
                    card.forceActiveFocus();
                }

                Behavior on scale {
                    NumberAnimation {
                        duration: S.DS.dur(95)
                        easing.type: Easing.OutCubic
                    }
                }
                Behavior on opacity {
                    NumberAnimation {
                        duration: S.DS.dur(80)
                        easing.type: Easing.OutCubic
                    }
                }

                onPicked: index => root.pickAndCommit(index)

                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Escape) {
                        root.cancel();
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        root.commit();
                    } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Right || event.key === Qt.Key_Down) {
                        root.step(1);
                    } else if (event.key === Qt.Key_Backtab || event.key === Qt.Key_Left || event.key === Qt.Key_Up) {
                        root.step(-1);
                    } else {
                        return;
                    }
                    event.accepted = true;
                }

                Keys.onReleased: event => {
                    if (event.key === Qt.Key_Alt) {
                        root.commit();
                        event.accepted = true;
                    }
                }
            }
        }
    }

    CompositorGlobalShortcut {
        name: "altTabNext"
        description: "Alt+Tab: open window switcher and step forward"
        onPressed: root.step(1)
    }

    CompositorGlobalShortcut {
        name: "altTabPrev"
        description: "Alt+Shift+Tab: step backward in window switcher"
        onPressed: root.step(-1)
    }

    CompositorGlobalShortcut {
        name: "altTabCancel"
        description: "Alt+Escape: cancel window switcher without switching"
        onPressed: root.cancel()
    }

    CompositorGlobalShortcut {
        name: "altTabEnd"
        description: "Alt released: commit focused window and close switcher"
        onPressed: root.commit()
        onReleased: root.commit()
    }

    IpcHandler {
        target: "windowSwitcher"

        function next(): void {
            root.step(1);
        }
        function prev(): void {
            root.step(-1);
        }
        function commit(): void {
            root.commit();
        }
        function cancel(): void {
            root.cancel();
        }
        function isOpen(): bool {
            return root.open;
        }
        function state(): string {
            return JSON.stringify({
                open: root.open,
                selectedIndex: root.selectedIndex,
                count: root.items.length,
                choice: root.items[root.selectedIndex]?.address ?? ""
            });
        }
    }
}
