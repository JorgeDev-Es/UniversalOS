import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.modules.stratum as S
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import Quickshell.Hyprland

/**
 * Top right: what happened. ONE panel flush in the corner (DockedRect corner mode), the same
 * Stratum Plane -1 silhouette family as the notch and the controls, holding Plane 0 sculpted cards.
 *
 *   arrivals   rows drop out of the corner as notifications come, and leave on their own
 *   centre     opened via the corner door, corner toggle, IPC, or clicking a row's edge: shows
 *              every notification (or a quiet empty state), silent toggle, and clear all. Closes
 *              on click-outside (awayCatcher), Escape (blurring reply first), corner toggle, or close.
 */
Scope {
    id: notificationPopup

    // The window exists only while something shows here, and while it folds away: an empty window kept a renderer of
    // its own (39-77 MB on a 1080p test computer, 2026-11-04). The corner door, the edge that opens the centre when
    // nothing shows, lives in the top and bottom strips of ScreenCorners, which are always there.
    readonly property bool showing: GlobalStates.notificationCenterOpen || Notifications.popupList.length > 0
    property bool folding: false
    // The monitor in use when the panel opened; latched until the window unloads so
    // crossing monitors never yanks an open popup or center across displays.
    property var openScreen: null
    function latchScreen() {
        notificationPopup.openScreen = Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name)
            ?? Quickshell.screens.find(s => s.name === WM.focusedMonitor?.name)
            ?? Quickshell.screens[0] ?? null;
    }
    onShowingChanged: {
        if (showing && !notificationPopup.folding)
            notificationPopup.latchScreen();
    }
    Component.onCompleted: {
        if (showing)
            notificationPopup.latchScreen();
    }

    LazyLoader {
        active: !GlobalStates.screenLocked && (notificationPopup.showing || notificationPopup.folding)
        onActiveChanged: {
            if (!active)
                notificationPopup.openScreen = null;
        }

        PanelWindow {
            id: root
            visible: true
            screen: notificationPopup.openScreen

            Component.onCompleted: {
                if (!notificationPopup.openScreen)
                    notificationPopup.latchScreen();
            }

            property string position: {
                const raw = Config.options.notifications.position ?? "top_right"
                if (raw === "top") return "top_right"
                if (raw === "bottom") return "bottom_right"
                return raw
            }
            property bool isTop: position.startsWith("top")
            property bool isBottom: position.startsWith("bottom")
            property bool isCenter: position.endsWith("center")
            property bool isLeft: position.endsWith("left")
            property bool isRight: position.endsWith("right")

            readonly property bool centerOpen: GlobalStates.notificationCenterOpen
            // Notifications are this panel's alone: the notch never shows them (the owner, 2026-11-13), so a saved
            // island.states.notification from before 1.2.15 no longer stands the pop-ups down
            readonly property bool hasPopups: Notifications.popupList.length > 0
            readonly property bool showing: root.hasPopups || root.centerOpen

            WlrLayershell.namespace: "quickshell:notificationPopup"
            WlrLayershell.layer: WlrLayer.Overlay
            // Typing a reply needs the keyboard: on demand (a click in the field) while the centre
            // is open or a popup carries a reply field; never taken otherwise. Once a field has
            // focus the layer holds the keyboard (exclusive): with focus following the mouse, an
            // on-demand layer lost it the moment the pointer crossed a window. Enter or Escape
            // ends it.
            readonly property bool replying: root.showing && Notifications.list.some(n => n.replyActive)
            WlrLayershell.keyboardFocus: root.replying ? WlrKeyboardFocus.Exclusive
                : (root.centerOpen || Notifications.popupList.some(n => n.hasInlineReply)) ? WlrKeyboardFocus.OnDemand
                : WlrKeyboardFocus.None
            // Ignore other layers' reserved zones (the notch reserves 38px at the top), so the
            // panel really starts at the screen edge like the notch does.
            exclusionMode: ExclusionMode.Ignore
            exclusiveZone: 0

            // The panel's own corner, at a fixed size, not the whole screen: the compositor blends
            // every mapped layer over every damaged pixel it overlaps, and a full-screen
            // transparent layer taxed every frame of everything (a video, the notch's motion).
            // Fixed so it never resizes (a resizing layer reads as jank).
            anchors {
                top: root.isTop
                bottom: root.isBottom
                left: root.isLeft
                right: root.isRight
            }
            implicitWidth: Appearance.sizes.notificationPopupWidth + 40
            implicitHeight: Math.round(dock.cap) + 36 + dock.pad * 2 + 40

            // Input only where the panel is
            mask: Region {
                item: dock
            }

            color: "transparent"

            function clearReplyActive() {
                for (const n of Notifications.list) {
                    if (n && n.replyActive)
                        n.replyActive = false;
                }
            }
            function openCenter() {
                GlobalStates.notificationCenterOpen = true;
            }
            function closeCenter() {
                root.clearReplyActive();
                GlobalStates.notificationCenterOpen = false;
            }

            onShowingChanged: {
                if (!showing)
                    root.clearReplyActive();
            }
            Component.onDestruction: root.clearReplyActive()

            // Esc blurs an active inline reply field first; on a second press (or when not replying)
            // it folds the centre through the same compositor shortcut the notch uses.
            Connections {
                target: IslandController
                function onCollapseExpansion() {
                    if (root.replying) {
                        if (Notifications.markReplyEscape)
                            Notifications.markReplyEscape();
                        root.clearReplyActive();
                        dock.forceActiveFocus();
                        return;
                    }
                    if (Date.now() - (Notifications.lastReplyEscapeMs ?? 0) < 200)
                        return;
                    root.closeCenter();
                }
            }

            // Click away: while the centre is open, a transparent window covers the rest of the screen
            // on WlrLayer.Top (below root's Overlay layer unless over a fullscreen app) with a hole where
            // dock sits, so dock tooltips and 12px coves are never blocked.
            LazyLoader {
                active: root.centerOpen
                PanelWindow {
                    id: awayCatcher
                    screen: root.screen
                    visible: true
                    WlrLayershell.namespace: "quickshell:notificationAway"
                    WlrLayershell.layer: WM.fullscreenOnMonitor(root.screen?.name ?? "") ? WlrLayer.Overlay : WlrLayer.Top
                    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
                    exclusionMode: ExclusionMode.Ignore
                    anchors {
                        top: true
                        bottom: true
                        left: true
                        right: true
                    }
                    color: "transparent"
                    mask: Region {
                        width: awayCatcher.width
                        height: awayCatcher.height
                        Region {
                            // the panel's window sits in its corner of this one
                            x: (root.isLeft ? 0 : root.isRight ? awayCatcher.width - root.width : (awayCatcher.width - root.width) / 2) + dock.x
                            y: (root.isBottom ? awayCatcher.height - root.height : 0) + dock.y
                            width: dock.width
                            height: dock.height
                            intersection: Intersection.Subtract
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.AllButtons
                        onPressed: root.closeCenter()
                        onWheel: root.closeCenter()
                    }
                }
            }

            // Plane -1 docked silhouette OUTSIDE the clip: true content frame so both 12px concave
            // coves flare cleanly into the screen edges without clipping (matching SearchWidget.qml).
            DockedRect {
                id: dockSilhouette
                anchors.fill: dock
                visible: dock.visible && dock.height > 0.5
                edge: dock.dockEdge
                cornerRadius: 24
                fillet: Math.min(12, dock.height * 0.5)
                color: S.DS.panelGround
                borderWidth: 0
                borderColor: "transparent"
            }

            Item {
                id: dock
                readonly property int pad: 10
                readonly property int headerH: 36
                readonly property int emptyH: 124
                readonly property int sideMargin: 0
                readonly property string dockEdge: root.isCenter
                    ? (root.isBottom ? "bottom" : "top")
                    : `${root.isBottom ? "bottom" : "top"}-${root.isLeft ? "left" : "right"}`
                readonly property real cap: root.screen ? root.screen.height * 0.55 : 600
                // Popups too: a burst does not take the screen; the newest rows show, the rest
                // wait in the centre (the dock clips).
                readonly property real centerBodyHeight: Notifications.list.length > 0
                    ? Math.min(centerListLoader.item ? centerListLoader.item.contentHeight : 0, dock.cap - dock.headerH - pad * 2)
                    : dock.emptyH
                readonly property real listHeight: root.centerOpen
                    ? dock.centerBodyHeight
                    : popupList.rowsHeight

                width: Appearance.sizes.notificationPopupWidth
                // starts folded and unfolds once made; critically damped curve ensures dock.height
                // never overshoots past 0 and destroys the window mid-fold.
                property bool made: false
                Component.onCompleted: Qt.callLater(() => dock.made = true)
                onHeightChanged: notificationPopup.folding = dock.height > 0
                Component.onDestruction: notificationPopup.folding = false
                height: root.showing && dock.made ? (root.centerOpen ? dock.headerH : 0) + dock.listHeight + pad * 2 : 0
                visible: root.showing || height > 0
                clip: true

                Behavior on height {
                    // Arrivals and stacks unfolding animate here; a single row expanding animates
                    // in the row, and the panel follows it exactly (Notifications.expanding).
                    enabled: !Notifications.expanding || !root.showing
                    NumberAnimation {
                        duration: S.DS.dur(root.showing ? S.DS.msArrive : S.DS.msLeave)
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: root.showing ? S.DS.easeArrive : S.DS.easeLeave
                    }
                }

                // Local Escape handler when focus lives inside the panel (replyField blurs first;
                // otherwise closes the open Notification Center).
                Keys.onEscapePressed: event => {
                    if (root.replying) {
                        if (Notifications.markReplyEscape)
                            Notifications.markReplyEscape();
                        root.clearReplyActive();
                        dock.forceActiveFocus();
                        event.accepted = true;
                        return;
                    }
                    if (root.centerOpen) {
                        root.closeCenter();
                        event.accepted = true;
                    }
                }

                x: root.isLeft ? sideMargin
                    : root.isRight ? Math.max(0, (parent ? parent.width : 0) - width - sideMargin)
                    : Math.round(((parent ? parent.width : 0) - width) / 2)
                y: root.isBottom ? Math.max(0, (parent ? parent.height : 0) - height) : 0

                // The panel itself is a handle: a click on its edge or padding opens the centre.
                // Rows sit above this and keep their own clicks.
                MouseArea {
                    anchors.fill: parent
                    onClicked: root.openCenter()
                }

                // Centre header: count, clear all, silent, close.
                Item {
                    id: centerHeader
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.margins: dock.pad
                    anchors.leftMargin: dock.pad + 8
                    anchors.rightMargin: dock.pad + 2
                    height: root.centerOpen ? dock.headerH : 0
                    opacity: root.centerOpen ? 1.0 : 0.0
                    visible: opacity > 0
                    clip: true
                    Behavior on opacity {
                        NumberAnimation { duration: S.DS.dur(S.DS.msLeave) }
                    }

                    S.TText {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: opticalDy
                        opticalCenter: true
                        text: Notifications.list.length > 0
                            ? Translation.tr("Notifications · %1").arg(Notifications.list.length)
                            : Translation.tr("Notifications")
                        role: "meta"
                        size: 13
                        wght: 540
                        tabular: true
                        ink: "sec"
                    }
                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4

                        // Clear all sits to the LEFT of Silent so hiding it on clear never shifts the bell under the pointer
                        HeaderAction {
                            id: clearAllAction
                            glyph: "delete_sweep"
                            tip: Translation.tr("Clear all")
                            visible: Notifications.list.length > 0
                            onClicked: Notifications.discardAllNotifications()
                        }
                        HeaderAction {
                            id: silentAction
                            glyph: Notifications.silent ? "notifications_paused" : "notifications"
                            active: Notifications.silent
                            tip: Notifications.silent ? Translation.tr("Resume pop-ups") : Translation.tr("Silent")
                            onClicked: Notifications.silent = !Notifications.silent
                        }
                        HeaderAction {
                            id: closeCenterAction
                            glyph: "close"
                            tip: Translation.tr("Close")
                            onClicked: root.closeCenter()
                        }
                    }
                }

                // Arrivals: the popup rows (when bottom-docked, align bottom flush inside dock so bursts clip oldest at top, never newest/critical at bottom).
                NotificationPopupList {
                    id: popupList
                    x: dock.pad
                    y: root.isBottom ? (dock.height - height - dock.pad) : dock.pad
                    width: dock.width - dock.pad * 2
                    visible: !root.centerOpen
                    reverse: root.isBottom
                    slideLeft: root.isLeft
                    maxHeight: dock.cap - dock.pad * 2
                }

                // Quiet Stratum empty state when the Centre is open with 0 notifications.
                Item {
                    id: centerEmpty
                    visible: root.centerOpen && Notifications.list.length === 0
                    anchors.top: centerHeader.bottom
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: dock.pad
                    anchors.topMargin: 4
                    anchors.bottomMargin: 16

                    Column {
                        anchors.centerIn: parent
                        width: Math.min(parent.width - 24, 300)
                        spacing: 6

                        S.TGlyph {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: Notifications.silent ? "notifications_paused" : "notifications_none"
                            size: 22
                            ink: "meta"
                        }
                        S.TText {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: Notifications.silent
                                ? Translation.tr("Notifications are silent")
                                : Translation.tr("No notifications")
                            role: "row"
                            size: 14
                            wght: 520
                            ink: "sec"
                        }
                        S.TText {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            text: Notifications.silent
                                ? Translation.tr("Arrivals wait here without popping up.")
                                : Translation.tr("Arrivals stay here until you dismiss them.")
                            role: "meta"
                            size: 13
                            wght: 450
                            ink: "sec"
                        }
                    }
                }

                // The centre: lazy-mounted only while open with notifications (saves delegate allocations while idle).
                Loader {
                    id: centerListLoader
                    active: (root.centerOpen || opacity > 0) && Notifications.list.length > 0
                    anchors.top: centerHeader.bottom
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: dock.pad
                    anchors.topMargin: 0
                    visible: (root.centerOpen || opacity > 0) && Notifications.list.length > 0
                    opacity: root.centerOpen ? 1.0 : 0.0
                    Behavior on opacity {
                        NumberAnimation { duration: S.DS.dur(S.DS.msLeave) }
                    }
                    sourceComponent: NotificationListView {
                        popup: false
                        flat: false
                        slideLeft: root.isLeft
                        clip: true
                    }
                }
            }

            component HeaderAction: Item {
                id: action
                property string glyph: ""
                property string tip: ""
                property bool active: false
                signal clicked()
                implicitWidth: 30
                implicitHeight: 30
                activeFocusOnTab: action.visible || action.activeFocus
                Accessible.role: Accessible.Button
                Accessible.name: action.tip
                Keys.onReturnPressed: event => { action.clicked(); event.accepted = true; }
                Keys.onEnterPressed:  event => { action.clicked(); event.accepted = true; }
                Keys.onSpacePressed:  event => { action.clicked(); event.accepted = true; }

                scale: actionMa.pressed ? 0.97 : 1.0
                Behavior on scale { NumberAnimation { duration: actionMa.pressed ? 0 : S.DS.dur(S.DS.msPress) } }

                S.MaterialSurface {
                    anchors.fill: parent
                    radius: S.DS.rControl
                    role: 1
                    fillColor: actionMa.pressed ? S.DS.washActive
                        : (actionMa.containsMouse || action.activeFocus) ? S.DS.washHover
                        : "transparent"
                    edgeColor: "transparent"
                    hovered: actionMa.containsMouse || action.activeFocus
                    pressed: actionMa.pressed
                }
                S.TFocusRing {
                    shown: action.activeFocus
                    corner: S.DS.rControl
                }
                S.TGlyph {
                    anchors.centerIn: parent
                    text: action.glyph
                    size: 17
                    ink: action.active ? "accent" : (actionMa.containsMouse || action.activeFocus) ? "main" : "sec"
                }
                MouseArea {
                    id: actionMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onPressed: S.DS.markPointer()
                    onClicked: action.clicked()
                }
                S.TTooltip {
                    text: action.tip
                    hovered: actionMa.containsMouse && !actionMa.pressed
                    below: !root.isBottom
                }
            }
        }
    }

    IpcHandler {
        target: "notifications"

        function expand(appName: string): void {
            Notifications.expandRequested(appName);
        }
        function open(): void { GlobalStates.notificationCenterOpen = true; }
        function close(): void { GlobalStates.notificationCenterOpen = false; }
        function toggle(): void { GlobalStates.notificationCenterOpen = !GlobalStates.notificationCenterOpen; }
        // The lock screen asks how much waited: qs -c tacit ipc call notifications count
        function count(): int { return Notifications.unread; }
        // Do not disturb, for the Settings app: it runs in its own process and cannot hold a
        // second notification server to flip this on.
        function silent(): bool { return Notifications.silent; }
        function setSilent(on: bool): void { Notifications.silent = on; }
    }
}
