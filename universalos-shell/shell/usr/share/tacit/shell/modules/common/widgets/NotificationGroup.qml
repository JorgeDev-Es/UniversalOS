import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.stratum as S
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Notifications

/**
 * A group of notifications from the same app.
 * Plane 0 sculpted Stratum card inside the Plane -1 docked notification bed.
 */
Item { // Notification group area
    id: root
    property var notificationGroup
    property var notifications: notificationGroup?.notifications ?? []
    property int notificationCount: notifications.length
    property bool multipleNotifications: notificationCount > 1
    function isCritical(n) {
        if (!n) return false;
        const u = n.urgency;
        return u === NotificationUrgency.Critical || String(u ?? "").toLowerCase() === "critical" || String(u ?? "") === "2";
    }
    readonly property bool groupCritical: (root.notifications ?? []).some(n => root.isCritical(n))
    property bool expanded: false
    property bool popup: false
    property bool flat: false
    property bool slideLeft: false
    readonly property bool leaveLeft: root.slideLeft
        || (typeof Config !== "undefined" && (Config?.options?.notifications?.position ?? "top_right").endsWith("left"))
    property real padding: 12
    implicitHeight: background.implicitHeight

    property real dragConfirmThreshold: 70 // Drag further to discard notification
    property real dismissOvershoot: 20 // Account for gaps and animations
    property var qmlParent: root?.parent?.parent
    property var parentDragIndex: qmlParent?.dragIndex ?? -1
    property var parentDragDistance: qmlParent?.dragDistance ?? 0
    property int dragIndexDiff: (typeof index === "number" && parentDragIndex >= 0) ? Math.abs(parentDragIndex - index) : -1
    property real xOffset: dragIndexDiff < 0 ? 0 :
        dragIndexDiff == 0 ? parentDragDistance :
        Math.abs(parentDragDistance) > dragConfirmThreshold ? 0 :
        dragIndexDiff == 1 ? (parentDragDistance * 0.3) :
        dragIndexDiff == 2 ? (parentDragDistance * 0.1) : 0

    function destroyWithAnimation(left = false) {
        if (root.qmlParent && typeof root.qmlParent.resetDrag === "function")
            root.qmlParent.resetDrag();
        background.anchors.leftMargin = background.anchors.leftMargin; // Break binding
        destroyAnimation.left = left;
        destroyAnimation.running = true;
    }

    // Subtree hover: HoverHandler stays hovered even when the pointer moves onto child buttons
    // (Expand, Open, Mute, Copy, Close, actions), unlike MouseArea.containsMouse which drops to false.
    HoverHandler {
        id: groupHover
    }
    readonly property bool groupHovered: groupHover.hovered
    onGroupHoveredChanged: {
        if (!root.popup) return;
        if (root.groupHovered) root.notifications.forEach(notif => {
            Notifications.cancelTimeout(notif.notificationId);
        });
        else root.notifications.forEach(notif => {
            if (!notif.replyActive)
                notif.timer?.restart();
        });
    }

    SequentialAnimation { // Drag finish animation
        id: destroyAnimation
        property bool left: true
        running: false

        ParallelAnimation {
            NumberAnimation {
                target: background.anchors
                property: "leftMargin"
                to: (root.width + root.dismissOvershoot) * (destroyAnimation.left ? -1 : 1)
                duration: S.DS.dur(S.DS.msLeave)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: S.DS.easeLeave
            }
            // a popup row also gives its height back while it slides, so the rows below and
            // the panel move with it instead of jumping when it is gone
            NumberAnimation {
                target: root
                property: "height"
                to: root.popup ? 0 : root.height
                duration: S.DS.dur(S.DS.msLeave)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: S.DS.easeLeave
            }
        }
        onFinished: () => {
            root.notifications.forEach((notif) => {
                Qt.callLater(() => {
                    Notifications.discardNotification(notif.notificationId);
                });
            });
        }
    }

    // A left click invokes the notification's action when it has exactly one (or a "default" one);
    // a group of several expands instead.
    function activate() {
        if (root.multipleNotifications) {
            root.toggleExpanded();
            return;
        }
        const notif = root.notifications[0];
        if (!notif)
            return;
        const actions = notif.actions ?? [];
        const action = actions.find(a => a.identifier === "default") ?? (actions.length === 1 ? actions[0] : null);
        if (action) {
            Notifications.focusApp(notif);
            Notifications.attemptInvokeAction(notif.notificationId, action.identifier);
            GlobalStates.notificationCenterOpen = false;
        } else if (Notifications.open(notif)) {
            GlobalStates.notificationCenterOpen = false;
            root.destroyWithAnimation();
        } else if (root.popup)
            GlobalStates.notificationCenterOpen = true;   // nothing to invoke: open the centre
    }

    // A popup with something to do right away (its own buttons, a reply field, a file to open)
    // arrives with that visible: an action behind an expand is not a quick action.
    // It takes its full height at once (no height animation on the way in), so the panel
    // grows once, to the right size.
    property bool heightAnimated: true
    // A popup whose notifications have all timed out: slide off toward its screen edge and collapse,
    // then the service drops it (NotificationPopupList leaves it out of the panel's height at once).
    readonly property bool leaving: root.popup && root.notifications.length > 0 && root.notifications.every(n => n.leaving)
    property int _lastNotificationCount: 0

    function resetLeaveState() {
        if (leaveAnimation.running)
            leaveAnimation.stop();
        if (arriveFade.running)
            arriveFade.stop();
        root.x = 0;
        root.opacity = 1;
        root.height = Qt.binding(() => root.implicitHeight);
    }

    onLeavingChanged: {
        if (root.leaving) {
            if (arriveFade.running)
                arriveFade.stop();
            leaveAnimation.start();
        } else {
            root.resetLeaveState();
        }
    }

    // Delegate-owned popup arrival fade so Column move: transitions on burst arrivals can never
    // cancel opacity midway and strand a popup card below full contrast.
    NumberAnimation {
        id: arriveFade
        target: root
        property: "opacity"
        from: 0
        to: 1
        duration: S.DS.dur(S.DS.msArrive)
        easing.type: Easing.BezierSpline
        easing.bezierCurve: S.DS.easeArrive
    }

    ParallelAnimation {
        id: leaveAnimation
        NumberAnimation {
            target: root
            property: "x"
            to: (root.width + root.dismissOvershoot) * (root.leaveLeft ? -1 : 1)
            duration: S.DS.dur(S.DS.msLeave)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: S.DS.easeLeave
        }
        NumberAnimation {
            target: root
            property: "opacity"
            to: 0
            duration: S.DS.dur(S.DS.msLeave)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: S.DS.easeLeave
        }
        NumberAnimation {
            target: root
            property: "height"
            to: 0
            duration: S.DS.dur(S.DS.msLeave)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: S.DS.easeLeave
        }
    }

    // Expanded by arrival, not by the user: folds back to the compact stack when a second
    // notification joins (five chats with five reply fields would fill the popup's cap and
    // hide every other group). A group the user opened stays open.
    property bool autoExpanded: false
    Component.onCompleted: {
        root._lastNotificationCount = root.notificationCount;
        if (root.popup && !root.leaving)
            arriveFade.start();
        const n = root.notifications[0];
        if (root.popup && root.notifications.length === 1 && n
            && ((n.actions ?? []).length > 0 || n.hasInlineReply || Notifications.fileFor(n) !== "")) {
            root.heightAnimated = false;
            root.expanded = true;
            root.autoExpanded = true;
            settleTimer.start();
        }
    }
    onNotificationCountChanged: {
        if (root.notificationCount > root._lastNotificationCount) {
            root.resetLeaveState();
            if (root.popup && root.groupHovered) {
                root.notifications.forEach(notif => Notifications.cancelTimeout(notif.notificationId));
            }
        }
        root._lastNotificationCount = root.notificationCount;
        if (root.popup && root.autoExpanded && root.expanded && root.notificationCount > 1) {
            root.autoExpanded = false;
            root.expanded = false;
        }
    }
    Timer {
        id: settleTimer
        interval: 500
        onTriggered: root.heightAnimated = true
    }

    Connections {
        target: Notifications
        function onExpandRequested(appName) {
            if (!root.expanded && (root.notificationGroup?.appName ?? "") === appName)
                root.toggleExpanded();
        }
    }

    function toggleExpanded() {
        // The group never tweens its own height: a stack unfolding is animated by the panel
        // around it, a row expanding by the row itself. Two tweens on one height raced.
        Notifications.bumpExpanding();
        root.autoExpanded = false;
        root.expanded = !root.expanded;
    }

    DragManager { // Drag manager
        id: dragManager
        anchors.fill: parent
        interactive: !expanded
        automaticallyReset: false
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton

        // A drag that moved is not a click: the release must not activate the row (a popup
        // with nothing to open would open the centre under the hand that just dismissed it).
        property bool dragged: false
        onPressed: {
            dragged = false;
            if (mouse.button === Qt.RightButton)
                root.toggleExpanded();
        }

        onClicked: (mouse) => {
            if (dragged)
                return;
            if (mouse.button === Qt.MiddleButton) {
                root.destroyWithAnimation();
                return;
            }
            if (mouse.button === Qt.LeftButton)
                root.activate();
        }

        onDraggingChanged: () => {
            if (dragging && root.qmlParent) {
                root.qmlParent.dragIndex = root.index ?? (root.parent ? root.parent.children.indexOf(root) : -1);
            }
        }

        onDragDiffXChanged: () => {
            if (Math.abs(dragDiffX) > 8)
                dragged = true;
            if (root.qmlParent)
                root.qmlParent.dragDistance = dragDiffX;
        }

        onDragReleased: (diffX, diffY) => {
            if (Math.abs(diffX) > root.dragConfirmThreshold)
                root.destroyWithAnimation(diffX < 0);
            else
                dragManager.resetDrag();
        }
    }

    // Plane 0 sculpted Stratum card over the Plane -1 docked bed.
    Item { // Background of the notification group
        id: background
        anchors.left: parent.left
        width: parent.width
        anchors.leftMargin: root.xOffset

        Behavior on anchors.leftMargin {
            enabled: !dragManager.dragging
            NumberAnimation {
                duration: S.DS.dur(S.DS.msLeave)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: S.DS.easeArrive
            }
        }

        clip: true
        implicitHeight: root.expanded
            ? row.implicitHeight + root.padding * 2
            : Math.min(Math.round(108 * Math.max(1.0, S.DS.fontScale)), row.implicitHeight + root.padding * 2)

        S.MaterialSurface {
            anchors.fill: parent
            radius: S.DS.rCard
            role: 1
            fillColor: root.groupCritical
                ? (root.groupHovered
                    ? Qt.alpha(S.DS.risk, S.DS.darkMode ? 0.14 : 0.10)
                    : Qt.alpha(S.DS.risk, S.DS.darkMode ? 0.09 : 0.06))
                : (root.groupHovered ? S.DS.washHover : S.DS.washTray)
            edgeColor: "transparent"
            hovered: root.groupHovered
        }

        // Restrained architectural urgency bar on the left edge (replaces full-box red outline).
        Rectangle {
            visible: root.groupCritical
            anchors {
                left: parent.left
                leftMargin: 3
                top: parent.top
                topMargin: 10
                bottom: parent.bottom
                bottomMargin: 10
            }
            width: 3
            radius: 1.5
            color: S.DS.risk
            opacity: 0.85
        }

        RowLayout { // Left column for icon, right column for content
            id: row
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: root.padding
            anchors.leftMargin: root.groupCritical ? root.padding + 3 : root.padding
            spacing: 12

            NotificationAppIcon { // Icons
                Layout.alignment: Qt.AlignTop
                Layout.fillWidth: false
                image: root.multipleNotifications ? "" : (notificationGroup?.notifications[0]?.image ?? "")
                appIcon: root.notificationGroup?.appIcon ?? ""
                appName: root.notificationGroup?.appName ?? ""
                iconKind: root.multipleNotifications ? "" : (notificationGroup?.notifications[0]?.iconKind ?? "")
                glyph: Notifications.appGlyphs[root.notificationGroup?.appName ?? ""] ?? ""
                summary: root.notificationCount > 0 ? (notificationGroup?.notifications[root.notificationCount - 1]?.summary ?? "") : ""
                message: root.notificationCount > 0 && NotificationUtils.isMessage(notificationGroup?.notifications[root.notificationCount - 1])
                urgency: root.groupCritical ? NotificationUrgency.Critical : NotificationUrgency.Normal
            }

            ColumnLayout { // Content
                Layout.fillWidth: true
                // Clean vertical rhythm between header line and notification rows (null-safe).
                spacing: root.expanded ? (root.multipleNotifications ? 4 : 4) : 2

                Item { // Quiet app/meta header line (single-item summary sits full-width below so headlines never crush)
                    id: topRow
                    Layout.fillWidth: true
                    readonly property string singleSummary: notificationGroup?.notifications[0]?.summary ?? ""
                    readonly property string groupApp: notificationGroup?.appName ?? ""
                    readonly property bool separateSingleTitle: !root.multipleNotifications
                        && groupApp.length > 0 && singleSummary.length > 0 && groupApp !== singleSummary
                    property bool showAppName: root.multipleNotifications || separateSingleTitle
                    implicitHeight: Math.max(topTextRow.implicitHeight, expandButton.implicitHeight)

                    RowLayout {
                        id: topTextRow
                        anchors.left: parent.left
                        anchors.right: expandButton.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6
                        S.TText {
                            id: appName
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                            text: (topRow.showAppName
                                ? topRow.groupApp
                                : topRow.singleSummary) || ""
                            role: topRow.showAppName ? "meta" : "row"
                            size: topRow.showAppName ? 12 : 14
                            // a person's name carries weight; an app's status line stays calm
                            wght: (!topRow.showAppName && (root.groupCritical || NotificationUtils.isMessage(notificationGroup?.notifications[0]))) ? 560 : 500
                            ink: topRow.showAppName ? "sec" : "main"
                        }
                        // Calm urgent cue: Stratum S.DS.risk ink (replaces legacy Appearance.colors.colError / red pills).
                        S.TGlyph {
                            id: urgentGlyph
                            visible: root.groupCritical
                            text: "warning"
                            size: 13
                            ink: "risk"
                        }
                        S.TText {
                            id: timeText
                            Layout.rightMargin: 8
                            horizontalAlignment: Text.AlignLeft
                            tabular: true
                            text: {
                                const now = typeof DateTime !== "undefined" ? DateTime.clock.date : new Date();
                                const when = NotificationUtils.getFriendlyNotifTimeString(notificationGroup?.time, now);
                                return root.groupCritical ? `${Translation.tr("Urgent")} · ${when}` : when;
                            }
                            role: "meta"
                            size: 12
                            wght: root.groupCritical ? 520 : 450
                            ink: root.groupCritical ? "risk" : "meta"
                        }
                    }

                    NotificationGroupExpandButton {
                        id: expandButton
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        count: root.notificationCount
                        expanded: root.expanded
                        fontSize: 13
                        onClicked: root.toggleExpanded()
                        altAction: () => root.toggleExpanded()

                        S.TTooltip {
                            text: root.expanded
                                ? Translation.tr("Collapse")
                                : Translation.tr("Expand (or right-click)")
                            hovered: expandButton.hovered && !expandButton.pressed
                            below: true
                        }
                    }
                }

                // Full-width single-notification headline below the quiet app/time header so titles never truncate to 8 chars.
                S.TText {
                    id: singleSummaryText
                    visible: topRow.separateSingleTitle
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: topRow.singleSummary
                    role: "row"
                    size: 14
                    wght: (root.groupCritical || NotificationUtils.isMessage(notificationGroup?.notifications[0])) ? 580 : 520
                    ink: "main"
                }

                // Inner Column + Repeater (never nested ListView/Flickable) so wheel scrolling works seamlessly in Center.
                Column {
                    id: notificationsColumn
                    Layout.fillWidth: true
                    spacing: root.expanded ? 2 : 3
                    property int dragIndex: -1
                    property real dragDistance: 0
                    function resetDrag() {
                        notificationsColumn.dragIndex = -1;
                        notificationsColumn.dragDistance = 0;
                    }

                    Repeater {
                        model: ScriptModel {
                            values: root.expanded
                                ? root.notifications.slice().reverse()
                                : root.notifications.slice().reverse().slice(0, 2)
                        }
                        delegate: NotificationItem {
                            required property int index
                            required property var modelData
                            itemIndex: index
                            width: notificationsColumn.width
                            qmlParent: notificationsColumn
                            notificationObject: modelData
                            expanded: root.expanded
                            heightAnimated: root.heightAnimated
                            onlyNotification: root.notificationCount === 1
                            groupHovered: root.groupHovered
                            secondaryPreview: !root.expanded && index === 1 && root.notificationCount > 2
                            visible: root.expanded || (index < 2)
                        }
                    }
                }
            }
        }
    }
}
