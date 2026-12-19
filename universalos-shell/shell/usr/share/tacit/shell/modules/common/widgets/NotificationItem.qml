import qs
import qs.modules.common
import qs.services
import qs.modules.common.functions
import qs.modules.stratum as S
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Notifications

Item { // Notification item area
    id: root
    // Close, mute and copy show on the row the pointer is on (or focused); at rest a row carries only the
    // app's own actions, without ever reflowing body text or shifting buttons.
    HoverHandler { id: toolsHover }
    property bool groupHovered: false
    property bool secondaryPreview: false
    property int itemIndex: 0
    readonly property bool toolsShown: toolsHover.hovered || (root.onlyNotification && root.groupHovered)
    readonly property bool toolFocused: muteButton.activeFocus || copyButton.activeFocus || closeButton.activeFocus
    property var notificationObject
    property bool expanded: false
    property bool onlyNotification: false
    property bool heightAnimated: true   // off while a popup that arrives expanded takes its place
    property real fontSize: 13
    property real padding: onlyNotification ? 0 : 7
    property real summaryElideRatio: 0.85
    readonly property bool message: NotificationUtils.isMessage(notificationObject)
    readonly property bool critical: {
        const u = notificationObject?.urgency;
        return u === NotificationUrgency.Critical || String(u ?? "").toLowerCase() === "critical" || String(u ?? "") === "2";
    }

    property real dragConfirmThreshold: 70 // Drag further to discard notification
    property real dismissOvershoot: notificationIcon.implicitWidth + 20 // Account for gaps and animations
    property var qmlParent: root?.parent
    property var parentDragIndex: qmlParent?.dragIndex ?? -1
    property var parentDragDistance: qmlParent?.dragDistance ?? 0
    property int dragIndexDiff: (typeof index === "number" && parentDragIndex >= 0) ? Math.abs(parentDragIndex - index) : -1
    property real xOffset: dragIndexDiff < 0 ? 0 :
        dragIndexDiff == 0 ? parentDragDistance :
        Math.abs(parentDragDistance) > dragConfirmThreshold ? 0 :
        dragIndexDiff == 1 ? (parentDragDistance * 0.3) :
        dragIndexDiff == 2 ? (parentDragDistance * 0.1) : 0

    implicitHeight: background.implicitHeight

    onExpandedChanged: {
        if (!expanded && replyField.activeFocus) {
            if (notificationObject)
                notificationObject.replyActive = false;
            replyField.focus = false;
        }
    }

    function destroyWithAnimation(left = false) {
        if (root.qmlParent && typeof root.qmlParent.resetDrag === "function")
            root.qmlParent.resetDrag();
        if (notificationObject && notificationObject.replyActive)
            notificationObject.replyActive = false;
        background.anchors.leftMargin = background.anchors.leftMargin; // Break binding
        destroyAnimation.left = left;
        destroyAnimation.running = true;
    }

    TextMetrics {
        id: summaryTextMetrics
        font.family: S.DS.fontMain
        font.pixelSize: Math.max(13, Math.round(root.fontSize * S.DS.fontScale))
        text: root.notificationObject?.summary || ""
    }

    SequentialAnimation { // Drag finish animation
        id: destroyAnimation
        property bool left: true
        running: false

        NumberAnimation {
            target: background.anchors
            property: "leftMargin"
            to: (root.width + root.dismissOvershoot) * (destroyAnimation.left ? -1 : 1)
            duration: S.DS.dur(S.DS.msLeave)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: S.DS.easeLeave
        }
        onFinished: () => {
            Notifications.discardNotification(notificationObject?.notificationId);
        }
    }

    DragManager { // Drag manager
        id: dragManager
        anchors.fill: root
        anchors.leftMargin: root.expanded ? -notificationIcon.implicitWidth : 0
        interactive: expanded
        automaticallyReset: false
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton

        property bool dragged: false   // a drag that moved is not a click
        onPressed: dragged = false
        onClicked: (mouse) => {
            if (dragged)
                return;
            if (mouse.button === Qt.MiddleButton) {
                root.destroyWithAnimation();
                return;
            }
            if (mouse.button === Qt.LeftButton) {
                const actions = notificationObject?.actions ?? [];
                const action = actions.find(a => a.identifier === "default") ?? (actions.length === 1 ? actions[0] : null);
                if (action) {
                    // the app takes the action but cannot raise its own window on Wayland (it has no activation
                    // token): the window comes forward from here, then the app shows what was clicked
                    Notifications.focusApp(notificationObject);
                    Notifications.attemptInvokeAction(notificationObject?.notificationId, action.identifier);
                    GlobalStates.notificationCenterOpen = false;
                }
                else if (Notifications.open(notificationObject)) {   // no action: its link, else the app
                    GlobalStates.notificationCenterOpen = false;
                    root.destroyWithAnimation();
                }
                else if (root.expanded && notificationObject?.hasInlineReply)   // a chat: the reply is the action
                    replyField.forceActiveFocus();
            }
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

    NotificationAppIcon { // App icon
        id: notificationIcon
        // a row's own picture in an opened stack; the app's glyph is the stack's icon already
        opacity: (!onlyNotification && (notificationObject?.image ?? "") !== "" && (notificationObject?.iconKind ?? "") !== "glyph" && expanded) ? 1 : 0
        visible: opacity > 0

        Behavior on opacity {
            NumberAnimation {
                duration: S.DS.dur(S.DS.msLeave)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: S.DS.easeArrive
            }
        }

        // ?? "": the Notif is destroyed a frame before this delegate, and undefined here lands in
        // NotificationAppIcon's string property, which Qt refuses - the disc then draws nothing
        image: notificationObject?.image ?? ""
        urgency: notificationObject?.urgency ?? NotificationUrgency.Normal
        anchors.right: background.left
        anchors.top: background.top
        anchors.rightMargin: 10
    }

    Item { // Background of notification item
        id: background
        width: parent.width
        anchors.left: parent.left
        anchors.leftMargin: root.xOffset

        Behavior on anchors.leftMargin {
            enabled: !dragManager.dragging
            NumberAnimation {
                duration: S.DS.dur(S.DS.msLeave)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: S.DS.easeArrive
            }
        }

        implicitHeight: expanded ? (contentColumn.implicitHeight + padding * 2) : summaryRow.implicitHeight
        // One critically damped motion per row; margins and spacing snap cleanly.
        Behavior on implicitHeight {
            enabled: root.heightAnimated
            NumberAnimation {
                duration: S.DS.dur(S.DS.msArrive)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: S.DS.easeArrive
            }
        }

        // Calm hairline divider between rows in an expanded multi-notification group (zero nested box-in-box cards).
        Rectangle {
            visible: root.expanded && !root.onlyNotification && root.itemIndex > 0
            anchors {
                top: parent.top
                left: parent.left
                right: parent.right
            }
            height: 1
            color: S.DS.hairlineSoft
            opacity: 0.55
        }

        // Hover-only quiet tonal wash inside an expanded group (zero resting nested boxes).
        S.MaterialSurface {
            anchors.fill: parent
            anchors.topMargin: root.itemIndex > 0 ? 2 : 0
            visible: root.expanded && !root.onlyNotification
            radius: S.DS.rControl
            role: 1
            fillColor: toolsHover.hovered
                ? (root.critical ? Qt.alpha(S.DS.risk, 0.12) : S.DS.washHover)
                : "transparent"
            edgeColor: "transparent"
            hovered: toolsHover.hovered
        }

        ColumnLayout { // Content column
            id: contentColumn
            anchors.fill: parent
            anchors.leftMargin: 0
            anchors.rightMargin: 0
            anchors.topMargin: expanded ? root.padding : 0
            anchors.bottomMargin: expanded ? root.padding : 0
            spacing: 4

            RowLayout { // Summary row
                id: summaryRow
                visible: !root.onlyNotification || !root.expanded
                Layout.fillWidth: true
                spacing: 6
                // a lone notification's text may take two lines (its title is the group's header)
                implicitHeight: Math.max(
                    summaryText.visible ? summaryText.implicitHeight : 0,
                    collapsedBody.visible ? collapsedBody.implicitHeight : 0,
                    collapsedCloseButton.visible ? collapsedCloseButton.implicitHeight : 0
                )

                S.TText {
                    id: summaryText
                    Layout.fillWidth: summaryTextMetrics.width >= root.width * root.summaryElideRatio
                    visible: !root.onlyNotification
                    role: "row"
                    size: root.fontSize
                    ink: root.secondaryPreview ? "meta" : "main"
                    wght: root.critical ? 580 : (root.message ? 540 : 500)
                    elide: Text.ElideRight
                    text: root.notificationObject?.summary || ""
                }

                S.TText {
                    id: collapsedBody
                    opacity: !root.expanded ? 1.0 : 0.0
                    visible: opacity > 0
                    Layout.fillWidth: true
                    Behavior on opacity {
                        NumberAnimation { duration: S.DS.dur(S.DS.msHover) }
                    }
                    role: "row"
                    size: root.fontSize
                    wght: 450
                    ink: root.secondaryPreview ? "faint" : (root.message ? "sec" : "meta")
                    elide: Text.ElideRight
                    wrapMode: Text.Wrap
                    // two lines alone, as phones show before a row is opened; one in a stack, after its title
                    maximumLineCount: root.onlyNotification ? 2 : 1
                    // the words alone, as the copy button reads them: a picture at the start of the body took these lines
                    // and the message under it was cut off, in a stack the rows below it too; opened, the row shows it
                    textFormat: Text.PlainText
                    text: NotificationUtils.plainBody(notificationObject?.body, notificationObject?.appName || notificationObject?.summary)
                }

                // Quiet 1-click hover/focus dismiss X on collapsed rows (fixed slot: zero text reflow on hover).
                Item {
                    id: collapsedCloseButton
                    visible: !root.expanded
                    enabled: !root.expanded
                    Layout.alignment: Qt.AlignTop
                    Layout.fillWidth: false
                    implicitWidth: 22
                    implicitHeight: 22
                    activeFocusOnTab: !root.expanded && root.visible
                    Accessible.role: Accessible.Button
                    Accessible.name: Translation.tr("Dismiss")
                    opacity: (root.toolsShown || collapsedCloseButton.activeFocus) ? 1.0 : 0.0
                    Behavior on opacity {
                        NumberAnimation { duration: S.DS.dur(S.DS.msHover) }
                    }
                    scale: (collapsedCloseMa.pressed && enabled) ? 0.97 : 1.0
                    Behavior on scale {
                        NumberAnimation { duration: collapsedCloseMa.pressed ? 0 : S.DS.dur(S.DS.msPress) }
                    }
                    Keys.onReturnPressed: event => { root.destroyWithAnimation(); event.accepted = true; }
                    Keys.onEnterPressed:  event => { root.destroyWithAnimation(); event.accepted = true; }
                    Keys.onSpacePressed:  event => { root.destroyWithAnimation(); event.accepted = true; }

                    S.MaterialSurface {
                        anchors.fill: parent
                        radius: S.DS.rControl
                        role: 1
                        fillColor: collapsedCloseMa.pressed ? S.DS.washActive
                            : (collapsedCloseMa.containsMouse || collapsedCloseButton.activeFocus) ? S.DS.washHover
                            : "transparent"
                        edgeColor: "transparent"
                        hovered: collapsedCloseMa.containsMouse || collapsedCloseButton.activeFocus
                        pressed: collapsedCloseMa.pressed
                    }
                    S.TFocusRing {
                        shown: collapsedCloseButton.activeFocus
                        corner: S.DS.rControl
                    }
                    S.TGlyph {
                        anchors.centerIn: parent
                        text: "close"
                        size: 14
                        ink: (collapsedCloseMa.containsMouse || collapsedCloseButton.activeFocus) ? "main" : "meta"
                    }
                    S.TTooltip {
                        text: Translation.tr("Dismiss")
                        hovered: collapsedCloseButton.opacity > 0.01 && collapsedCloseMa.containsMouse && !collapsedCloseMa.pressed
                        below: true
                    }
                    MouseArea {
                        id: collapsedCloseMa
                        anchors.fill: parent
                        enabled: !root.expanded
                        hoverEnabled: true
                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onPressed: S.DS.markPointer()
                        onClicked: root.destroyWithAnimation()
                    }
                }
            }

            ColumnLayout { // Expanded content
                id: expandedContentColumn
                Layout.fillWidth: true
                spacing: 8
                opacity: root.expanded ? 1.0 : 0.0
                // Counts for layout as soon as the row is expanded, while it still fades in:
                // the popup list measures a row once, when it places it, so a row that arrives
                // expanded must already be its full height then (or it overlaps the row below).
                visible: root.expanded || opacity > 0

                // Expanded body always spans full width; actions stay in a stable row below so hover
                // never switches column count, reflows text, or jumps buttons under the pointer.
                S.TText { // Notification body (expanded)
                    id: notificationBodyText
                    readonly property string bodyMarkup: NotificationUtils.preview(
                        NotificationUtils.processNotificationBody(notificationObject?.body, notificationObject?.appName || notificationObject?.summary)
                    )
                    visible: bodyMarkup.length > 0
                    Layout.fillWidth: true
                    role: "row"
                    size: root.fontSize
                    wght: 450
                    ink: root.message ? "main" : "sec"
                    wrapMode: Text.Wrap
                    elide: Text.ElideRight
                    textFormat: Text.RichText
                    text: `<style>img{max-width:${Math.max(120, Math.round(expandedContentColumn.width))}px;}</style>${bodyMarkup.replace(/\n/g, "<br/>")}`

                    onLinkActivated: (link) => {
                        Notifications.openLink(link)   // opens, then brings the browser forward
                        GlobalStates.notificationCenterOpen = false
                        root.destroyWithAnimation()
                    }

                    PointingHandLinkHover {}
                }

                // Stable action row below the body: app actions + Open on the left, fixed-width quiet tools on the right.
                // Collapses cleanly to 0px at rest when a notification has no app actions/links/files/window so stacked
                // notifications never carry a 28px empty void; stays constant 28px when actions exist (zero hover reflow).
                Item {
                    id: actionsBar
                    readonly property bool hasAppActions: (notificationObject?.actions?.length ?? 0) > 0
                        || openButton.visible || revealButton.visible
                    readonly property bool barActive: hasAppActions || root.toolsShown || root.toolFocused
                    Layout.fillWidth: true
                    Layout.preferredHeight: implicitHeight
                    implicitHeight: barActive ? 28 : 0
                    visible: implicitHeight > 0
                    clip: true
                    Behavior on implicitHeight {
                        enabled: !actionsBar.hasAppActions
                        NumberAnimation {
                            duration: S.DS.dur(S.DS.msHover)
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: S.DS.easeArrive
                        }
                    }

                    RowLayout {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        height: 28
                        spacing: 6

                        Flickable { // Scrollable app actions strip (plain clip, no dark shadow bars)
                        id: actionsFlickable
                        Layout.fillWidth: true
                        Layout.preferredHeight: 28
                        implicitHeight: 28
                        contentWidth: actionRowLayout.implicitWidth
                        contentHeight: height
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        interactive: contentWidth > width

                        RowLayout {
                            id: actionRowLayout
                            height: parent.height
                            spacing: 4

                            Repeater {
                                id: actionRepeater
                                model: notificationObject?.actions
                                NotificationActionButton {
                                    id: notifAction
                                    required property var modelData
                                    Layout.fillWidth: false
                                    implicitHeight: 26
                                    buttonText: modelData.text
                                    urgency: notificationObject?.urgency ?? ""
                                    onClicked: {
                                        Notifications.focusApp(notificationObject);
                                        Notifications.attemptInvokeAction(notificationObject?.notificationId, modelData.identifier);
                                        GlobalStates.notificationCenterOpen = false;
                                    }
                                }
                            }

                            // Open: the downloaded file, else the body's link, else the sender's
                            // window (a reply, when the sender is a person)
                            NotificationActionButton {
                                id: openButton
                                Layout.fillWidth: false
                                readonly property string file: Notifications.fileFor(notificationObject)
                                readonly property string link: Notifications.linkFor(notificationObject)
                                readonly property string glyph: file !== "" ? "file_open" : link !== "" ? "link" : root.message ? "reply" : "open_in_new"
                                visible: file !== "" || link !== "" || Notifications.windowFor(notificationObject) !== null
                                urgency: notificationObject?.urgency ?? ""
                                tip: file !== "" ? Translation.tr("Open file") : link !== "" ? Translation.tr("Open link") : root.message ? Translation.tr("Reply") : Translation.tr("Open app")
                                onClicked: {
                                    Notifications.open(notificationObject);
                                    GlobalStates.notificationCenterOpen = false;
                                    root.destroyWithAnimation();
                                }
                                implicitHeight: 26
                                leftPadding: 8
                                rightPadding: 8
                                contentItem: S.TGlyph {
                                    size: 16
                                    ink: root.critical ? "risk" : "main"
                                    text: openButton.glyph
                                }
                            }
                            // Show the downloaded file in its folder
                            NotificationActionButton {
                                id: revealButton
                                Layout.fillWidth: false
                                visible: openButton.file !== ""
                                tip: Translation.tr("Show in folder")
                                urgency: notificationObject?.urgency ?? ""
                                onClicked: {
                                    Notifications.revealFile(openButton.file);
                                    GlobalStates.notificationCenterOpen = false;
                                    root.destroyWithAnimation();
                                }
                                implicitHeight: 26
                                leftPadding: 8
                                rightPadding: 8
                                contentItem: S.TGlyph {
                                    size: 16
                                    ink: root.critical ? "risk" : "main"
                                    text: "folder_open"
                                }
                            }
                        }
                    }

                    // Fixed-width tool slot at right end: fades smoothly on hover/focus without changing layout width.
                    RowLayout {
                        id: toolRow
                        Layout.fillWidth: false
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 4
                        opacity: (root.toolsShown || root.toolFocused) ? 1.0 : 0.0
                        enabled: root.expanded
                        Behavior on opacity {
                            NumberAnimation { duration: S.DS.dur(S.DS.msHover) }
                        }

                        // Mute this app: its notifications go to the centre only. Not when the app
                        // brought its own Mute (a phone chat does): one mute per row.
                        NotificationActionButton {
                            id: muteButton
                            Layout.fillWidth: false
                            visible: !(notificationObject?.actions ?? []).some(a => /^mute$/i.test((a.text ?? "").trim()))
                            urgency: notificationObject?.urgency ?? ""
                            tip: Notifications.isMuted(notificationObject?.appName) ? Translation.tr("Show pop-ups from this app") : Translation.tr("Mute this app")
                            onClicked: Notifications.toggleMute(notificationObject?.appName)
                            implicitHeight: 26
                            leftPadding: 7
                            rightPadding: 7
                            contentItem: S.TGlyph {
                                size: 16
                                ink: Notifications.isMuted(notificationObject?.appName) ? "accent" : (root.critical ? "risk" : "sec")
                                text: Notifications.isMuted(notificationObject?.appName) ? "notifications_active" : "notifications_off"
                            }
                        }
                        NotificationActionButton {
                            id: copyButton
                            Layout.fillWidth: false
                            urgency: notificationObject?.urgency ?? ""
                            tip: copyIcon.text === "inventory" ? Translation.tr("Copied") : Translation.tr("Copy text")

                            onClicked: {
                                Quickshell.clipboardText = NotificationUtils.plainBody(notificationObject?.body, notificationObject?.appName || notificationObject?.summary)
                                copyIcon.text = "inventory"
                                copyIconTimer.restart()
                            }

                            Timer {
                                id: copyIconTimer
                                interval: 1500
                                repeat: false
                                onTriggered: {
                                    copyIcon.text = "content_copy"
                                }
                            }

                            implicitHeight: 26
                            leftPadding: 7
                            rightPadding: 7
                            contentItem: S.TGlyph {
                                id: copyIcon
                                size: 16
                                ink: copyIcon.text === "inventory" ? "success" : (root.critical ? "risk" : "sec")
                                text: "content_copy"
                            }
                        }
                        // Hover dismiss sits at the right end AFTER openButton so revealing it never shifts Open or steals its coordinates
                        NotificationActionButton {
                            id: closeButton
                            Layout.fillWidth: false
                            buttonText: Translation.tr("Close")
                            tip: Translation.tr("Dismiss")
                            urgency: notificationObject?.urgency ?? ""

                            onClicked: {
                                root.destroyWithAnimation()
                            }

                            implicitHeight: 26
                            leftPadding: 7
                            rightPadding: 7
                            contentItem: S.TGlyph {
                                size: 16
                                ink: root.critical ? "risk" : "sec"
                                text: "close"
                            }
                        }
                    }
                    }
                }

                // Inline reply: recessed Stratum well (role: 0, washWell). Type, Enter sends, Escape blurs first.
                Item {
                    id: replyFieldBox
                    visible: notificationObject?.hasInlineReply ?? false
                    Layout.fillWidth: true
                    implicitHeight: 34

                    S.MaterialSurface {
                        anchors.fill: parent
                        radius: S.DS.rControl
                        role: 0
                        fillColor: S.DS.washWell
                        edgeColor: replyField.activeFocus ? Qt.alpha(S.DS.accent, 0.55) : "transparent"
                        hovered: replyField.activeFocus
                    }

                    S.TFocusRing {
                        shown: replyField.activeFocus
                        corner: S.DS.rControl
                    }

                    S.TText {
                        visible: replyField.text.length === 0
                        anchors.left: parent.left
                        anchors.leftMargin: 10
                        anchors.right: parent.right
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: opticalDy
                        opticalCenter: true
                        elide: Text.ElideRight
                        role: "meta"
                        size: 13
                        wght: 450
                        ink: "faint"
                        text: {
                            const given = (notificationObject?.inlineReplyPlaceholder ?? "").trim();
                            if (given.length > 0 && !/^reply$/i.test(given))
                                return given;
                            return root.message ? Translation.tr("Reply to %1").arg(notificationObject?.summary) : Translation.tr("Reply");
                        }
                    }

                    TextInput {
                        id: replyField
                        property var _replyNotif: null
                        renderType: Text.NativeRendering
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        verticalAlignment: TextInput.AlignVCenter
                        font.family: S.DS.fontMain
                        font.pixelSize: Math.max(13, Math.round(13 * S.DS.fontScale))
                        font.hintingPreference: Font.PreferNoHinting
                        color: S.DS.inkMain
                        selectionColor: S.DS.accent
                        selectedTextColor: S.DS.accentInk
                        clip: true
                        function clearReplyFlag() {
                            if (replyField._replyNotif && replyField._replyNotif.replyActive)
                                replyField._replyNotif.replyActive = false;
                            replyField._replyNotif = null;
                            if (notificationObject && notificationObject.replyActive)
                                notificationObject.replyActive = false;
                        }
                        // A popup being typed into does not time out; the clock resumes when focus leaves.
                        onActiveFocusChanged: {
                            if (activeFocus) {
                                if (replyField._replyNotif && replyField._replyNotif !== notificationObject)
                                    replyField._replyNotif.replyActive = false;
                                replyField._replyNotif = notificationObject;
                                if (notificationObject)
                                    notificationObject.replyActive = true;
                            } else {
                                replyField.clearReplyFlag();
                            }
                            if (!notificationObject?.popup)
                                return;
                            if (activeFocus)
                                Notifications.cancelTimeout(notificationObject?.notificationId);
                            else
                                // Not timeoutNotification: that dismisses on the spot, taking a
                                // half-typed reply with it. The popup's own clock is what was stopped,
                                // so restarting it is what "resumes" means. A notification that never
                                // had a clock keeps standing, as it does anyway.
                                notificationObject?.timer?.restart();
                        }
                        Component.onDestruction: replyField.clearReplyFlag()
                        Keys.onEscapePressed: event => {
                            if (Notifications.markReplyEscape)
                                Notifications.markReplyEscape();
                            replyField.clearReplyFlag();
                            replyField.focus = false;
                            event.accepted = true;
                        }
                        onAccepted: {
                            if (text.trim().length === 0)
                                return;
                            notificationObject?.reply(text);
                            text = "";
                            replyField.clearReplyFlag();
                            replyField.focus = false;
                            root.destroyWithAnimation();
                        }
                    }
                }
            }
        }
    }
}
