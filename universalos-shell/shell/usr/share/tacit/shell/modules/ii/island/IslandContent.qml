pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Widgets
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S

/**
 * The quiet notch, after boring.notch (ContentView.swift). One 34px header docked into the
 * top edge, the time always in its centre; a sheet opens under it.
 *
 *   rest    [art]  time · glyph  [spectrum]      wings only while playing
 *   peek    [icon + name]  time  [bar + %]       width only, 1.5-4s, then back
 *   hover   the sheet opens (0.3s dwell) and closes 100ms after the pointer leaves
 *   click   opens too; a click on a peek dismisses it
 *
 * The sheet OVERLAYS windows like a menu (no reflow, nothing moves under the pointer); the
 * reserve is the header alone. Shape first, content after.
 */
Item {
    id: root

    // boring.notch: minimumHoverDuration 0.3s opens (Constants.swift:79, openNotchOnHover
    // default true); leaving closes after 100ms (ContentView.swift handleHover). While open,
    // peeks do not touch the header (their sneak peek is suppressed when open).
    property bool open: false
    // No tabs: the notch decides. A drag over it, or files already parked, and the sheet IS the
    // shelf; empty the shelf and the next open is the player. The choice is made when the sheet
    // opens and stays until it closes, so clearing the shelf or a drag leaving never swaps the
    // content under the pointer.
    property bool dragOver: false
    property bool droppedThisDrag: false
    property string view: "home"
    // the recording's sheet (states/IslandRecord.qml): "choose" from Super+Shift+R, "saved" when one has just ended
    property string recordMode: "choose"
    property bool recordActed: false
    // the screenshot's card (states/IslandScreenshot.qml): shown right after capture with live preview + Ask/Edit/Show
    property string screenshotPath: ""
    property bool screenshotActed: false
    // A tile being dragged OUT of the shelf keeps the sheet open until the drag ends, and a
    // sheet opened for a drop on the desktop stays until the pointer has visited it.
    property bool rowDragging: false  // a recents row being dragged out
    // the key last pressed to open this sheet (IslandController.openRequested: "space", "media"): pressed again, it
    // puts the sheet away; however else the sheet closes, it is forgotten
    property string keySheet: ""

    // Keyboard: the selected row while the sheet was opened from a key. Up/Down move over
    // sessions then arrivals, Enter does what a click does, Esc closes. Focus is released
    // the moment the sheet closes, however it closes.
    property int selected: -1
    readonly property var visibleRecents: root.copiedCleared ? [] : IslandController.openRecents.slice(0, 4)
    readonly property int rowCount: IslandController.openSessions.length + root.visibleRecents.length
    // Which screen this notch is on, and whether the keyboard belongs to it: a key-driven open
    // is one sheet on one monitor, and only that one may take the keyboard or give it back.
    property ShellScreen screenData: null
    readonly property bool keyScreen: root.screenData === null
        || IslandController.keyboardScreen === ""
        || IslandController.keyboardScreen === root.screenData.name
    // The Claude service reads the context again only when the sheet is not already up. One
    // Binding per screen would fight over the singleton - the last one installed wins and the
    // others could never report at all - so the screen the keyboard belongs to writes it.
    readonly property bool askOpen: root.open && root.view === "ask"
    onAskOpenChanged: if (root.keyScreen) Claude.sheetOpen = root.askOpen;
    // Another screen just took the keyboard: this notch's key-driven sheet is not the one being
    // typed into any more, so it does not stay open behind it.
    onKeyScreenChanged: if (!root.keyScreen && root.open && (root.view === "ask" || root.view === "address" || root.view === "record")) root.open = false;
    // Locking destroys this notch with the sheet still up, and the flag would stay set with
    // nothing left to clear it - Claude would never read its context again. An unplugged screen
    // does the same to the keyboard flag: the notch that comes back would take the keys on a hover.
    Component.onDestruction: {
        if (root.askOpen && root.keyScreen)
            Claude.sheetOpen = false;
        if (root.open && root.keyScreen)
            IslandController.keyboard = false;
    }
    onOpenChanged: {
        root.askUnfollow();
        root.addressFollow();
        if (!root.open && root.signinWaiting)
            signinBack.restart();
        if (!root.open) {
            root.selected = -1;
            root.keySheet = "";
            if (root.keyScreen)
                IslandController.keyboard = false;
            // the card went unused: it folds away into a line
            if (root.view === "record" && root.recordMode === "saved" && !root.recordActed && root.keyScreen) {
                const dir = Persistent.states.record.file.replace(/\/[^\/]*$/, "").replace(/^.*\//, "");
                IslandController.request("recordSaved", { "text": `Recording saved · in ${dir}`, "icon": "movie" }, 60);
            }
        } else {
            root.copiedCleared = false;
            if (IslandController.keyboard && root.view !== "ask" && root.view !== "address" && root.view !== "signin") {
                root.selected = root.nextRow(-1, 1);
                root.forceActiveFocus();
            }
        }
    }
    focus: IslandController.keyboard && root.open
    Keys.onPressed: event => {
        if (!IslandController.keyboard || !root.open)
            return;
        // Ask owns its own navigation keys, so the row handling below must stay out of its
        // way - but Escape has to work wherever focus sits inside the sheet (a question
        // card's own text field, for one), or the sheet cannot be closed at all. So does the
        // browser's address.
        if (root.view === "ask" || root.view === "address" || root.view === "record" || root.view === "screenshot") {
            if (event.key === Qt.Key_Escape) {
                root.pinnedUntilVisit = false;
                root.open = false;
                event.accepted = true;
            } else if ((root.view === "record" || root.view === "screenshot") && sheetLoader.item?.keyPressed) {
                sheetLoader.item.keyPressed(event);
            }
            return;
        }
        // the sign-in's ask field had the keys: Esc gives them back to the page
        if (root.view === "signin") {
            if (event.key === Qt.Key_Escape) {
                IslandController.keyboard = false;
                event.accepted = true;
            }
            return;
        }
        if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab) {
            if (root.rowCount > 0)
                root.selected = root.nextRow(root.selected, 1);
            event.accepted = true;
        } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab) {
            if (root.rowCount > 0)
                root.selected = root.nextRow(root.selected, -1);
            event.accepted = true;
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.activateSelected();
            event.accepted = true;
        } else if (event.key === Qt.Key_Escape) {
            root.pinnedUntilVisit = false;
            root.open = false;
            event.accepted = true;
        }
    }
    // The row after `from` in direction dir (wrapping) that Enter can do something with: a session whose
    // terminal has gone is greyed out and inert, so the keyboard walks past it. -1 when no row is left.
    function nextRow(from, dir) {
        const n = IslandController.openSessions.length, c = root.rowCount;
        for (let k = 1; k <= c; k++) {
            const i = (((from + dir * k) % c) + c) % c;
            if (i >= n || AgentSessions.sessions.some(x => x.id === IslandController.openSessions[i].id))
                return i;
        }
        return -1;
    }
    function activateSelected() {
        const n = IslandController.openSessions.length;
        if (root.selected < 0)
            return;
        if (root.selected < n) {
            // the session may have ended while the sheet was up: its row is greyed out and
            // there is no window left to focus, so the highlight moves on to a row that has one
            const s = AgentSessions.sessions.find(x => x.id === IslandController.openSessions[root.selected].id);
            if (!s) {
                root.selected = root.nextRow(root.selected, 1);
                return;
            }
            AgentSessions.focus(s);
        } else if ((root.selected - n) >= 0 && (root.selected - n) < root.visibleRecents.length) {
            Recents.activate(root.visibleRecents[root.selected - n]);
        } else {
            return;
        }
        root.pinnedUntilVisit = false;
        root.open = false;
    }
    readonly property bool draggingOut: (sheetLoader.item?.draggingOut ?? false) || (shelfLoader.item?.draggingOut ?? false) || root.rowDragging
    property bool copiedCleared: false
    readonly property bool wideSheet: root.view === "home" || root.view === "shelf"
    readonly property bool hasMedia: IslandController.mediaPresent
    readonly property bool hasLive: root.timerRunning || root.hasMedia
    readonly property bool showShelf: root.dragOver || root.textDragOver || DropShelf.items.length > 0
    readonly property bool hasSessions: IslandController.openSessions.length > 0
    readonly property bool hasCopied: root.visibleRecents.length > 0
    readonly property bool hasTray: root.showShelf || root.hasSessions || root.hasCopied
    readonly property bool twoColumns: root.hasLive && root.hasTray
    readonly property real compactSheetWidth: {
        const sw = root.screenData?.width ?? 1920;
        return Math.min(500, Math.max(360, sw - 48));
    }
    readonly property real singleSheetWidth: {
        const sw = root.screenData?.width ?? 1920;
        return Math.min(540, Math.max(380, sw - 48));
    }
    readonly property real wideSheetWidth: {
        const sw = root.screenData?.width ?? 1920;
        const winW = Math.min(960, sw);
        return Math.min(920, Math.max(480, sw - 48), winW - 24);
    }
    // Single-side notices (non-file "download" alerts like "Volume held back · ...", and non-copy
    // "copied" notices like "Handed to Praxis · ...") sit whole on the right of the clock:
    // widen the closed header so the unbroken message reads cleanly without truncating in a 150px wing.
    readonly property bool singleSideAlert: !root.open && root.peekShowing && (
        (root.headerState === "download" && !((IslandController.payload?.path ?? "") + "").length)
        || (root.headerState === "copied"
            && (IslandController.payload?.icon ?? "") !== "content_copy"
            && !/^Copied\b/.test(((IslandController.payload?.text ?? "") + "").trim())))
    property bool pinnedUntilVisit: false
    onDraggingOutChanged: {
        if (!root.draggingOut && !islandHover.hovered)
            leaveTimer.restart();
    }
    // One line per transition in ~/.cache/qs-startup.log; cheap, and the only way to tell a
    // stuck sheet from a spurious hover after the fact.

    readonly property bool peekShowing: IslandController.transientShowing && !root.open
    // A peek does not open the notch, so the dwell timer is not armed while one is up - and the
    // pointer arriving during one is an edge that never comes again. Watch the condition: when
    // the peek resolves and the pointer is still here, the dwell starts then.
    onPeekShowingChanged: {
        if (root.peekShowing)
            hoverTimer.stop();
        else if (islandHover.hovered && Config.options.island.hoverExpand && !IslandController.recording)
            hoverTimer.restart();
    }
    readonly property string headerState: root.open
        ? (root.view === "address" ? "address" : root.view === "signin" ? "signin" : root.view === "record" ? "recordSheet" : root.view === "screenshot" ? "screenshotSheet" : "open")
        : root.signinStage === "breath" ? "signinPeek"
        : (root.peekShowing ? IslandController.transientState : (root.signinWaiting ? "signinWait" : "idle"))

    readonly property var headerGeometry: IslandController.geometryFor(root.headerState)
    readonly property var openGeometry: IslandController.geometryFor("open")
    // Concentric Stratum geometry: 22px outer Plane -1 bezel minus 10px margin = 12px (S.DS.rGroup) Plane 0 sheet radius.
    property real radius: root.open
        ? (root.wideSheet || root.view === "ask" || root.view === "address" || root.view === "record" || root.view === "screenshot" ? 22 : root.openGeometry.r)
        : root.headerGeometry.r
    // Expanded notch sheets all share notch20's smooth 12 px concave bezel ears (address keeps 19 px; closed keeps 6 px).
    property real fillet: root.open ? (root.view === "address" ? 19 : 12) : root.headerGeometry.f

    // boring.notch: open = spring(response 0.42, damping 0.8) - a touch of overshoot; close =
    // spring(0.45, damping 1.0) - none (ContentView.swift:123-124). Peeks morph on the fast
    // spatial curve like every other width change in the shell.
    // Once the address sheet is open, its rows changing per keystroke move only its height,
    // on the browser card's StandardSmall.
    readonly property bool sheetSettled: root.addressSettled || (root.view === "signin" && root.signinStage === "settled")
    readonly property int geometryDuration: root.open
        ? (root.sheetSettled ? Appearance.animationCurves.smallDuration : Appearance.animationCurves.expressiveDefaultSpatialDuration)
        : (root.peekShowing || root.signinStage === "breath" ? Appearance.animationCurves.expressiveFastSpatialDuration : 450)
    readonly property list<real> geometryCurve: root.open
        ? (root.sheetSettled ? Appearance.animationCurves.standard : Appearance.animationCurves.expressiveDefaultSpatial)
        : (root.peekShowing || root.signinStage === "breath" ? Appearance.animationCurves.expressiveFastSpatial : Appearance.animationCurves.emphasizedDecel)

    implicitWidth: root.open ? (root.wideSheet ? (root.twoColumns ? root.wideSheetWidth : (root.hasLive || root.hasTray ? root.singleSheetWidth : root.compactSheetWidth)) : root.view === "ask" ? 600 : root.view === "address" ? 680 : root.view === "signin" ? IslandController.signinSheetWidth : root.view === "record" ? (root.recordMode === "saved" ? 520 : 620) : root.view === "screenshot" ? 560 : root.openGeometry.w) : (root.singleSideAlert ? Math.min(root.wideSheetWidth, Math.max(root.headerGeometry.w, 620)) : root.headerGeometry.w)
    // Ask's height follows its content (a field, suggestions, then a conversation), up to the
    // sheets' 440. It opens on the springs below; once open, a streaming answer changes it every
    // line, and a NumberAnimation restarts from rest at each new target (the notch stalled and
    // bounced per line), so from then on it follows a spring that keeps its velocity instead.
    // The room the sheet has: the sheets' 440 (Island.qml) less the 34 header. The sheet
    // keeps its own copy in IslandAsk.room.
    readonly property real askRoom: 406
    readonly property real askHeight: Math.min(root.askRoom, Math.max(96, sheetLoader.item && root.view === "ask" ? sheetLoader.item.implicitHeight : 150))
    property bool askFollowing: false
    property real askSmooth: root.askHeight
    Behavior on askSmooth {
        enabled: root.askFollowing
        SpringAnimation { spring: 0.9; damping: 0.2; epsilon: 0.25 }
    }
    Timer {
        id: askSettle
        interval: root.geometryDuration
        onTriggered: if (root.open && root.view === "ask") { heightBehavior.enabled = false; root.askFollowing = true; }
    }
    // The behaviour is switched here, before the height moves, so an open or close is never
    // written with it off (a binding for `enabled` could update after the height's).
    function askUnfollow() {
        heightBehavior.enabled = true;
        root.askFollowing = false;
        if (root.open && root.view === "ask") askSettle.restart();
        else askSettle.stop();
    }
    onViewChanged: { root.askUnfollow(); root.addressFollow(); }
    // The browser's address (states/IslandAddress.qml): its height is its item's; it stays opaque
    // (IslandController.addressOut) until the shape has folded back.
    readonly property real addressHeight: sheetLoader.item && root.view === "address" ? sheetLoader.item.implicitHeight : 312
    property bool addressSettled: false
    Timer {
        id: addressSettle
        interval: Appearance.animationCurves.expressiveDefaultSpatialDuration
        onTriggered: root.addressSettled = root.open && root.view === "address"
    }
    Timer {
        id: addressFold
        interval: 450
        onTriggered: if (!(root.open && root.view === "address")) IslandController.addressOut = false
    }
    function addressFollow() {
        root.addressSettled = false;
        if (root.open && root.view === "address") {
            addressSettle.restart();
            addressFold.stop();
        } else if (root.keyScreen) {
            addressFold.restart();
        }
    }
    // The browser's sign-in (states/IslandSignin.qml, IslandController's sign-in): the header breathes in at the
    // sheet's width, the sheet drops, and once it has settled the browser shows the page under the hole; on folding the
    // hole closes and the page goes first, then the sheet. Only the notch of the screen it asked for shows it.
    readonly property bool signinHere: root.screenData === null || IslandController.signinScreen === ""
        || IslandController.signinScreen === root.screenData.name
    readonly property bool signinShown: root.open && root.view === "signin"
    readonly property bool signinWaiting: root.signinHere && IslandController.signinPhase === "waiting"
    // "breath" (the header widens), "drop" (the sheet opening), "settled" (the page asked for), "fold" (the page going)
    property string signinStage: ""
    property bool holeOpen: false
    property var afterFold: null
    // the page in this item, flush under the header; the hole is 1 px inside it, so the page's square corners and edge
    // stay under the frost
    readonly property rect pageRect: Qt.rect(10, 36, IslandController.signinPageWidth, IslandController.signinPageHeight)
    readonly property rect holeRect: root.holeOpen && root.signinShown
        ? Qt.rect(root.pageRect.x + 1, root.pageRect.y + 1, root.pageRect.width - 2, root.pageRect.height - 2) : Qt.rect(0, 0, 0, 0)
    // for Island.qml's input mask: clicks and keys there reach the page window
    readonly property Item holeItem: hole
    Item {
        id: hole
        x: root.holeRect.x
        y: root.holeRect.y
        width: root.holeRect.width
        height: root.holeRect.height
    }
    function signinBegin() {
        if (!root.signinHere || IslandController.signinPhase === "" || root.signinStage !== "")
            return;
        // Ask, the shelf or the address in use: it waits as a wing; the home or media sheet from a hover: it takes it
        if (root.open && ["ask", "address", "shelf", "record"].includes(root.view)) {
            IslandController.signinWait("busy");
            return;
        }
        hoverTimer.stop();
        leaveTimer.stop();
        pinTimer.stop();
        root.pinnedUntilVisit = false;
        // the page takes the keys: a sheet opened from a key (Super+Space) gives up the island's hold on them
        if (root.keyScreen)
            IslandController.keyboard = false;
        IslandController.signinHold();
        root.view = "signin";
        if (root.open) {
            root.signinStage = "drop";
            signinSettle.restart();
        } else {
            root.signinStage = "breath";
            signinBreath.restart();
        }
    }
    // the width's spring, and the wings' crossfade (IslandHeader: 100 out, 80 held, 140 in) done, before the drop
    Timer {
        id: signinBreath
        interval: Appearance.animationCurves.expressiveFastSpatialDuration + 150
        onTriggered: {
            if (root.signinStage !== "breath")
                return;
            root.signinStage = "drop";
            root.open = true;
            signinSettle.restart();
        }
    }
    Timer {
        id: signinSettle
        interval: Appearance.animationCurves.expressiveDefaultSpatialDuration
        onTriggered: {
            if (root.signinStage !== "drop" || !root.signinShown)
                return;
            root.signinStage = "settled";
            root.signinMap();
        }
    }
    function signinMap() {
        IslandController.signinSend({ "op": "map", "width": root.pageRect.width, "height": root.pageRect.height });
    }
    // an ask under the page took room from it: the page again, at its new size
    onPageRectChanged: if (root.signinStage === "settled" && IslandController.signinPhase === "open") root.signinMap()
    // The page first: the hole closes (the frost covers the page), the browser hides it, then `then` folds or swaps
    // the sheet. The browser answers unmapped; 150 ms without it is as good.
    function signinFold(then) {
        root.afterFold = then;
        if (root.signinStage === "breath" || !root.signinShown) {
            root.signinStage = "";
            root.holeOpen = false;
            root.signinFolded();
            return;
        }
        root.signinStage = "fold";
        holeCover.opacity = 0;
        holeCoverIn.restart();
    }
    // covered: the hole closes under the cover (nothing changes on the screen) and the page goes
    function signinCovered() {
        if (root.signinStage !== "fold")
            return;
        root.holeOpen = false;
        IslandController.signinSend({ "op": "unmap" });
        signinUnmapLimit.restart();
    }
    Timer {
        id: signinUnmapLimit
        interval: 150
        onTriggered: root.signinFolded()
    }
    function signinFolded() {
        signinUnmapLimit.stop();
        holeCoverIn.stop();
        holeCover.opacity = 0;
        if (root.signinStage === "fold")
            root.signinStage = "";
        const then = root.afterFold;
        root.afterFold = null;
        if (then)
            then();
    }
    // the sheet goes to what you called up (Ask, the address) once the page has gone
    function signinYield(view) {
        root.view = view;
        root.open = true;
        if (sheetLoader.item && sheetLoader.item.focusInput)
            sheetLoader.item.focusInput();
    }
    function signinToWing(reason) {
        root.signinFold(() => {
            IslandController.signinWait(reason);
            if (root.view === "signin")
                root.open = false;
        });
    }
    // what was in the way of it has gone: it comes back (Ask closed, the shelf put away)
    Timer {
        id: signinBack
        interval: 450
        onTriggered: if (!root.open && root.signinWaiting && ["ask", "busy"].includes(IslandController.signinAside)) root.signinBegin()
    }
    Connections {
        target: IslandController
        function onSigninOpen() {
            root.signinBegin();
        }
        function onSigninDone(signed) {
            if (!root.signinHere)
                return;
            root.signinFold(() => {
                if (root.view === "signin")
                    root.open = false;
                IslandController.signinEnd(signed);
            });
        }
        function onSigninAsideRequested(reason) {
            if (root.signinHere && root.view === "signin" && (root.open || root.signinStage !== ""))
                root.signinToWing(reason);
        }
        function onSigninMapped() {
            if (root.signinShown && root.signinStage === "settled")
                root.holeOpen = true;
        }
        function onSigninUnmapped() {
            if (root.signinStage === "fold")
                root.signinFolded();
        }
    }

    readonly property bool timerRunning: IslandController.focusHeld
    // For the session rows' "since" column; ticks only while the sheet is up.
    property real now: Date.now()
    Timer {
        running: root.open && root.visible
        interval: 30000
        repeat: true
        triggeredOnStart: true
        onTriggered: root.now = Date.now()
    }
    function elapsed(since) {
        const m = Math.max(0, Math.round((root.now - since) / 60000));
        return m < 1 ? "now" : m < 60 ? `${m}m` : `${Math.floor(m / 60)}h ${m % 60}m`;
    }
    // Context-aware Fluid Notch heights: Media & Timer lead cleanly on the left; Kept files / Drop zone
    // appear ONLY when dragging or files are parked; Agents & Copied appear ONLY when present.
    // Pure idle stays a whisper-short 106px body with zero empty drop boxes or empty "Nothing copied" voids.
    readonly property real leftBodyHeight: (root.timerRunning ? 84 : 0)
        + (root.hasMedia ? Math.max(144, mediaLoader.height) : 0)
        + (root.timerRunning && root.hasMedia ? 14 : 0)
    readonly property real shelfBodyHeight: root.showShelf
        ? ((root.hasSessions || root.hasCopied) ? 134 : 138) : 0
    readonly property real sessionsBodyHeight: root.hasSessions
        ? 24 + IslandController.openSessions.length * 34 + IslandController.openAgentRows * 24 + IslandController.openAgentMore + (IslandController.sessionsHidden > 0 ? 20 : 0) : 0
    readonly property real copiedBodyHeight: root.hasCopied
        ? 24 + Math.min(4, root.visibleRecents.length) * 32 : 0
    readonly property int traySections: (root.showShelf ? 1 : 0) + (root.hasSessions ? 1 : 0) + (root.hasCopied ? 1 : 0)
    readonly property real rightBodyHeight: root.hasTray
        ? root.shelfBodyHeight + root.sessionsBodyHeight + root.copiedBodyHeight + Math.max(0, root.traySections - 1) * 16 : 0
    readonly property real contentBodyHeight: (!root.hasLive && !root.hasTray)
        ? 38
        : Math.max(root.leftBodyHeight, root.rightBodyHeight)
    // Chrome overhead: wideSheetBody margins (4 + 6) + askAgentRow & gap (42 + 6) + rightColumn margins (8 + 6) = 72px (+4px clearance).
    readonly property real wideBodyHeight: (!root.hasLive && !root.hasTray)
        ? 104
        : Math.min(406, Math.max(120, root.contentBodyHeight + 76))
    // an app not answering: the prompt's body under the header
    readonly property real promptHeight: root.peekShowing && root.headerState === "notAnswering" ? 116 : 0
    implicitHeight: root.askFollowing ? 34 + Math.min(root.askRoom, root.askSmooth) : 34 + root.promptHeight + (root.open ? (root.wideSheet ? root.wideBodyHeight : root.view === "ask" ? root.askHeight : root.view === "address" ? root.addressHeight : root.view === "signin" ? IslandController.signinSheetHeight - 34 : root.view === "record" ? (root.recordMode === "saved" ? 88 : 74) : root.view === "screenshot" ? 92 : root.openGeometry.h) : 0)

    Behavior on implicitWidth {
        NumberAnimation {
            duration: root.geometryDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.geometryCurve
        }
    }
    Behavior on implicitHeight {
        id: heightBehavior
        NumberAnimation {
            duration: root.geometryDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.geometryCurve
        }
    }
    Behavior on radius {
        NumberAnimation {
            duration: root.geometryDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.geometryCurve
        }
    }
    Behavior on fillet {
        NumberAnimation {
            duration: root.geometryDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.geometryCurve
        }
    }

    // Compile the sheets once at startup so the first open is never cold.
    property var warmStates: []
    Component.onCompleted: {
        const c = Qt.createComponent(Qt.resolvedUrl("states/IslandSheet.qml"), Component.Asynchronous);
        root.warmStates.push(c);
        const a = Qt.createComponent(Qt.resolvedUrl("states/IslandAsk.qml"), Component.Asynchronous);
        a.statusChanged.connect(() => { if (a.status === Component.Error) console.warn("[Island] Ask:", a.errorString()); });
        root.warmStates.push(a);
        // The shelf is the heaviest of the three and the one a drag always loads.
        root.warmStates.push(Qt.createComponent(Qt.resolvedUrl("states/IslandShelf.qml"), Component.Asynchronous));
        const d = Qt.createComponent(Qt.resolvedUrl("states/IslandAddress.qml"), Component.Asynchronous);
        d.statusChanged.connect(() => { if (d.status === Component.Error) console.warn("[Island] Address:", d.errorString()); });
        root.warmStates.push(d);
        const g = Qt.createComponent(Qt.resolvedUrl("states/IslandSignin.qml"), Component.Asynchronous);
        g.statusChanged.connect(() => { if (g.status === Component.Error) console.warn("[Island] Sign-in:", g.errorString()); });
        root.warmStates.push(g);
        const r = Qt.createComponent(Qt.resolvedUrl("states/IslandRecord.qml"), Component.Asynchronous);
        r.statusChanged.connect(() => { if (r.status === Component.Error) console.warn("[Island] Record:", r.errorString()); });
        root.warmStates.push(r);
        const sc = Qt.createComponent(Qt.resolvedUrl("states/IslandScreenshot.qml"), Component.Asynchronous);
        sc.statusChanged.connect(() => { if (sc.status === Component.Error) console.warn("[Island] Screenshot:", sc.errorString()); });
        root.warmStates.push(sc);
    }

    // The browser's address floats over the page (its render): a soft shadow under the sheet.
    RectangularShadow {
        x: 12
        y: 30
        width: Math.max(0, root.width - 24)
        height: Math.max(0, root.height - 30)
        radius: 24
        blur: 34
        offset: Qt.vector2d(0, 14)
        color: Qt.rgba(0, 0, 0, 0.36)
        visible: opacity > 0
        opacity: root.open && root.view === "address" ? 1 : 0
        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }
    }

    // Docked into the top edge as ONE silhouette (body + coves, one fill, one outline that
    // follows the coves) -- see DockedRect.qml. Plane -1 cool obsidian-slate bezel matching
    // Settings & Pinax, with a whisper-quiet concentric milled rim revealed only when expanded.
    DockedRect {
        id: background
        anchors.fill: parent
        visible: !GlobalStates.gridOver
        cornerRadius: root.radius
        fillet: root.fillet
        // the sign-in's page window shows through here
        hole: root.holeRect
        holeRadius: 15
        // Plane -1 cool architectural bezel ground (opaque while browser address floats over page)
        color: IslandController.addressOut && root.view === "address"
            ? S.DS.baseCool
            : S.DS.panelGround
        Behavior on color {
            ColorAnimation {
                duration: S.DS.dur(Appearance.animationCurves.expressiveDefaultEffectsDuration)
            }
        }
        // Warm borderless glass silhouette matching Tacit 1.2 (no 1px rim box).
        borderWidth: 0
        borderColor: "transparent"
    }
    // The fold's first step: the body's colour fades in over the page through the hole, so the page leaves without a
    // cut, and the fold follows as soon as it has gone (closed in one frame, then the empty sheet waited for the page:
    // the owner, 2026-10-02, "when it's dismissing it's not smooth")
    Rectangle {
        id: holeCover
        x: root.pageRect.x + 1
        y: root.pageRect.y + 1
        width: root.pageRect.width - 2
        height: root.pageRect.height - 2
        radius: 15
        color: background.color
        visible: opacity > 0 && root.signinShown
        opacity: 0
    }
    NumberAnimation {
        id: holeCoverIn
        target: holeCover
        property: "opacity"
        to: 1
        duration: Appearance.animationCurves.expressiveFastEffectsDuration
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Appearance.animationCurves.expressiveFastEffects
        onFinished: root.signinCovered()
    }

    // Hover lives on a handler, not on the MouseArea below: buttons in the strip and the sheet
    // would otherwise steal the hover and fold the notch as the pointer reaches them.
    HoverHandler {
        id: islandHover
        onHoveredChanged: {
            // a recording widens the notch for its Stop only while the hand is on it, so at rest the time keeps the
            // middle (IslandController.centreWidth)
            IslandController.notchHovered = islandHover.hovered;
            if (islandHover.hovered) {
                leaveTimer.stop();
                if (root.pinnedUntilVisit) {
                    root.pinnedUntilVisit = false;
                    pinTimer.stop();
                }
                // boring.notch: hovering a sneak peek does not open the notch. Nor does hovering a recording: the
                // resting notch is its Stop.
                if (Config.options.island.hoverExpand && !root.open && !root.peekShowing && !IslandController.recording)
                    hoverTimer.restart();
            } else {
                hoverTimer.stop();
                if (root.open)
                    leaveTimer.restart();
            }
        }
    }

    Timer {
        id: hoverTimer
        interval: 300
        repeat: false
        // a window held by its band on the way to the notch must not meet the sheet opening over it
        onTriggered: if (!IslandController.recording && !IslandController.recordArming && WindowBand.dragAddress === "") root.openSheet()
    }

    function openSheet() {
        // the sign-in is on its way into the sheet, or holds it
        if (root.signinStage !== "" || root.signinShown)
            return;
        if (!root.open) {
            root.view = (root.dragOver || DropShelf.items.length > 0) ? "shelf" : "home";
            IslandController.snapshotRows(!root.dragOver, root.view === "shelf");
        }
        root.open = true;
    }

    Timer {
        id: leaveTimer
        interval: 220
        repeat: false
        onTriggered: root.fold()
    }

    // Ask, the address and the recording's choice are held open for what is typed or chosen in them
    // (fold() keeps them too): a drag over the notch must not swap them for the shelf.
    readonly property bool sheetHeld: root.open && (root.view === "ask" || root.view === "address"
        || (root.view === "record" && root.recordMode === "choose"))

    function fold() {
        hoverTimer.stop();
        leaveTimer.stop();
        if (root.draggingOut || root.pinnedUntilVisit)
            return;
        if ((root.view === "ask" || root.view === "address" || root.view === "signin") && root.open)   // Ask, the address and the sign-in close when you say so (Esc, ↗, the shortcut, the way back), not on leave
            return;
        if (root.view === "record" && root.recordMode === "choose" && root.open)   // so does the recording's choice
            return;
        root.open = false;
    }

    // Files dropped on the desktop used to open a floating shelf window at the drop point; the
    // notch is the shelf now. Open here, pinned until the pointer comes and goes, or 6s.
    // The flag is a pulse, not a state: it is cleared here the moment it arrives. The old window
    // (dropover/DropShelfPanel) binds its visibility to the same flag, so the panel family loads
    // it only when the notch is off.
    Connections {
        target: GlobalStates

        function onDropShelfOpenChanged() {
            if (!GlobalStates.dropShelfOpen)
                return;
            // only the notch of the screen the files were dropped on opens, and it clears the flag. A screen Settings >
            // Notch leaves without a notch has nobody to clear it, so any notch does, opening nothing: left set, no later
            // drop could set it again and the shelf never opened until the next lock.
            if (GlobalStates.dropShelfScreen && root.screenData && GlobalStates.dropShelfScreen.name !== root.screenData.name) {
                const list = Config.options.island.screenList;
                if (list && list.length > 0 && !list.includes(GlobalStates.dropShelfScreen.name))
                    GlobalStates.dropShelfOpen = false;
                return;
            }
            GlobalStates.dropShelfOpen = false;
            // the files are on the shelf; the sign-in, Ask, the address and the recording's choice keep the sheet
            if (root.signinShown || root.signinStage !== "" || root.sheetHeld)
                return;
            root.view = "shelf";
            if (!root.open)
                IslandController.snapshotRows(false, true);
            root.open = true;
            root.pinnedUntilVisit = true;
            pinTimer.restart();
        }
    }

    Connections {
        id: requests
        target: IslandController

        function onOpenRequested(key) {
            if (!root.keyScreen)
                return;
            // Super+Space or Super+M again: the sheet that key opened goes (Ask, the address and the rest have their own keys)
            if (key && root.open && root.keySheet === key && (root.view === "home" || root.view === "shelf")) {
                pinTimer.stop();
                root.pinnedUntilVisit = false;
                root.open = false;
                return;
            }
            if (root.signinShown) {
                root.signinFold(() => {
                    IslandController.signinWait("ask");
                    root.view = "home";
                    root.open = false;
                    root.openSheet();
                    if (key && root.open)
                        root.keySheet = key;
                    root.pinnedUntilVisit = true;
                    pinTimer.restart();
                });
                return;
            }
            root.openSheet();
            if (key && root.open)
                root.keySheet = key;
            root.pinnedUntilVisit = true;
            pinTimer.restart();
        }

        function onCloseRequested() {
            pinTimer.stop();
            root.pinnedUntilVisit = false;
            root.open = false;
        }

        function onFoldRequested() {
            root.fold();
        }

        // the browser's Ctrl+L: the sheet as its address, with the keyboard
        function onAddressRequested() {
            if (!root.keyScreen)
                return;
            if (root.signinShown) {
                root.signinFold(() => { IslandController.signinWait("ask"); root.signinYield("address"); });
                return;
            }
            pinTimer.stop();
            root.pinnedUntilVisit = false;
            root.view = "address";
            root.open = true;
            if (sheetLoader.item && sheetLoader.item.focusInput)
                sheetLoader.item.focusInput();
        }

        // Super+Shift+R: the recording's choice, with the keyboard; the key again puts it away
        function onRecordRequested() {
            if (!root.keyScreen)
                return;
            pinTimer.stop();
            root.pinnedUntilVisit = false;
            if (root.signinShown || root.signinStage === "breath") {
                root.signinFold(() => { IslandController.signinWait("ask"); root.recordMode = "choose"; root.signinYield("record"); });
                return;
            }
            if (root.open && root.view === "record" && root.recordMode === "choose") {
                root.open = false;
                return;
            }
            root.recordMode = "choose";
            root.view = "record";
            root.open = true;
            root.forceActiveFocus();
        }

        // a recording ended: its card, until the pointer has come and gone (or 6 s); over another open sheet only the line
        function onRecordSaved() {
            if (!root.keyScreen)
                return;
            if (root.open || root.signinShown || root.signinStage !== "") {
                IslandController.request("recordSaved", { "text": "Recording saved", "icon": "movie" }, 60);
                return;
            }
            root.recordActed = false;
            root.recordMode = "saved";
            root.view = "record";
            root.open = true;
            root.pinnedUntilVisit = true;
            pinTimer.restart();
        }

        // a screenshot landed: drop out the live Stratum Screenshot Notch card with preview + Ask/Edit/Show
        function onScreenshotSaved(path) {
            if (!root.keyScreen)
                return;
            if (root.signinShown || root.signinStage !== "" || root.sheetHeld) {
                IslandController.request("copied", { "icon": "screenshot_monitor", "text": "Screenshot copied" }, 65);
                return;
            }
            root.screenshotActed = false;
            root.screenshotPath = path;
            root.view = "screenshot";
            root.open = true;
            root.pinnedUntilVisit = true;
            pinTimer.restart();
        }

        // the shortcut again, with nothing new to attach, puts Ask away
        function onAskRequested(fresh) {
            if (!root.keyScreen)
                return;
            // Ask is never pinned, and the pin's only expiry is pinTimer: leaving the flag set
            // with the timer stopped makes fold() refuse to close the notch until a pointer
            // visit clears it.
            pinTimer.stop();
            root.pinnedUntilVisit = false;
            // you win: the sign-in folds to its wing, and comes back when Ask closes
            if (root.signinShown || root.signinStage === "breath") {
                root.signinFold(() => { IslandController.signinWait("ask"); root.signinYield("ask"); });
                return;
            }
            if (root.open && root.view === "ask" && !fresh) {
                root.open = false;
                return;
            }
            root.view = "ask";
            root.open = true;
            if (sheetLoader.item && sheetLoader.item.focusInput)
                sheetLoader.item.focusInput();
        }
    }

    Timer {
        id: pinTimer
        interval: 6000
        repeat: false
        onTriggered: {
            root.pinnedUntilVisit = false;
            // a sheet that holds the keyboard closes with Esc, not under someone still arrowing
            if (!islandHover.hovered && !(IslandController.keyboard && root.keyScreen))
                root.fold();
        }
    }

    // Interactions sit under the content, so buttons inside the strip and the sheet win the click.
    MouseArea {
        id: islandMouseArea
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton

        // A wheel notch is 120; a touchpad sends many small deltas, so add them up and
        // step the volume once per notch's worth. The open address, Ask and recording sheets
        // keep their wheel to themselves.
        property real wheelDelta: 0
        onWheel: event => {
            if (!Config.options.island.scrollVolume || root.sheetHeld)
                return;
            islandMouseArea.wheelDelta += event.angleDelta.y;
            while (islandMouseArea.wheelDelta >= 120) {
                Audio.incrementVolume();
                islandMouseArea.wheelDelta -= 120;
            }
            while (islandMouseArea.wheelDelta <= -120) {
                Audio.decrementVolume();
                islandMouseArea.wheelDelta += 120;
            }
        }
        onClicked: event => {
            if (event.button === Qt.MiddleButton) {
                MprisController.togglePlaying();
                return;
            }
            // Clicking the top 34px header bar while open folds the sheet cleanly;
            // clicks inside the sheet body never close it accidentally.
            if (root.open && event.y <= header.height && root.view !== "signin") {
                pinTimer.stop();
                root.pinnedUntilVisit = false;
                root.open = false;
                return;
            }
            root.activate();
        }
    }

    function activate() {
        // A click on a peek dismisses it (a running job is told "not now" and keeps going in
        // the glyph slot). Otherwise a click opens without waiting for the dwell, or closes.
        if (root.peekShowing) {
            // A file that just arrived: the click opens it in Tacit's native app. Everything else: "not now".
            const path = IslandController.transientState === "download" ? (IslandController.payload?.path ?? "") : "";
            if (path.length > 0)
                Things.open(path);
            if (IslandController.transientState === "activity")
                IslandController.demoteActivity();
            // the not-answering prompt is answered with its buttons, never by a click beside them
            if (IslandController.transientState === "notAnswering")
                return;
            // memory full: Activity, on what holds it
            if (IslandController.transientState === "memory") {
                Quickshell.execDetached([`${Directories.tacitBin}/activity-open`, "now"]);
                IslandController.dismiss();
                return;
            }
            if (IslandController.transientState === "wallpaper") {
                IslandController.wallpaperUndo();
                return;
            }
            // Flow listening or writing: a click cancels it
            if (IslandController.transientState === "flow") {
                Dictation.cancel();
                IslandController.dismiss();
                return;
            }
            // Claude asking, done or failed: open that conversation (the notch or the app)
            const claudeId = IslandController.payload?.claudeId ?? "";
            if (claudeId.length > 0 && ["claudeAsk", "activityDone", "activityFail"].includes(IslandController.transientState)) {
                IslandController.dismiss();
                Claude.openSession(claudeId);
                return;
            }
            IslandController.dismiss();
            return;
        }
        // the sign-in waiting as a wing: a click brings it back
        if (!root.open && root.signinWaiting) {
            hoverTimer.stop();
            root.signinBegin();
            return;
        }
        // boring.notch: a tap only ever opens (ContentView.swift onTapGesture -> doOpen); an
        // open notch closes by leaving or Esc, never by a click that might have been aimed at
        // a control.
        hoverTimer.stop();
        root.openSheet();
    }

    // Files dragged over the notch: open on the shelf (boring.notch onChange(anyDropZoneTargeting)
    // -> currentView = .shelf; doOpen()). A drag that leaves without dropping closes the notch
    // 500ms later; a drop keeps it open until the pointer leaves as usual.
    // Files dropped here park on the shelf. TEXT dropped here (a sentence, a paragraph, a
    // link dragged out of Zen) becomes the task of a new Claude session: the notch is where
    // work is handed to an agent, not a place to store text.
    property bool textDragOver: false
    // the sheet's height is the controller's: it needs to know to keep the hint's band
    onTextDragOverChanged: IslandController.textDragOver = root.textDragOver
    function isOwn(item) {
        for (let p = item; p; p = p.parent)
            if (p === root)
                return true;
        return false;
    }
    function hasFiles(drag) {
        return drag.hasUrls && drag.urls.some(u => (u + "").startsWith("file://"));
    }
    DropArea {
        anchors.fill: parent
        keys: ["text/uri-list", "text/plain"]

        onEntered: drag => {
            // the sign-in, Ask, the address and the recording's choice hold the sheet: a file dragged onto the notch is ignored
            if (root.signinShown || root.signinStage !== "" || root.sheetHeld) {
                drag.accepted = false;
                return;
            }
            // a link or a picture dragged out of a browser comes as its https address beside its text: only file
            // addresses are files for the shelf (DropShelf.addItems parks nothing else), the rest is text for Praxis
            const files = root.hasFiles(drag);
            const text = !files && drag.hasText;
            drag.accepted = files || text;
            if (!drag.accepted)
                return;
            leaveTimer.stop();
            hoverTimer.stop();
            root.dragOver = files;
            root.textDragOver = text;
            root.droppedThisDrag = false;
            root.view = files ? "shelf" : "home";
            // Every other opening path snapshots the rows; without it the drag opens on the
            // rows the last open left behind - sessions that have ended, files that are gone.
            if (!root.open)
                IslandController.snapshotRows(false, files);
            root.open = true;
        }
        onExited: {
            root.dragOver = false;
            root.textDragOver = false;
            dragLeaveTimer.restart();
        }
        onDropped: drop => {
            // a drop sends no exited, so the drag state ends here, whatever the drop turns out to be
            root.dragOver = false;
            root.textDragOver = false;
            // A tile dragged off the shelf and let go on the notch itself: nothing to do, and
            // touching the list here would destroy the tile mid-drop.
            if (root.isOwn(drop.source)) {
                drop.accepted = false;
                return;
            }
            if (root.hasFiles(drop)) {
                // a WireGuard .conf is a VPN to add, not a file to park (an .ovpn is not taken: Vpn.qml)
                const vpnFiles = drop.urls.filter(u => (u + "").startsWith("file://") && Vpn.isVpnFile(u));
                for (const u of vpnFiles)
                    Vpn.importFile(u);
                const rest = drop.urls.filter(u => !vpnFiles.includes(u));
                if (rest.length > 0)
                    DropShelf.addItems(rest);
            } else if (drop.hasText && (drop.text + "").trim().length > 0) {
                Recents.handText(drop.text);
                root.pinnedUntilVisit = false;
                root.open = false;
            } else {
                drop.accepted = false;
                return;
            }
            drop.accept();
            root.droppedThisDrag = true;
        }
    }

    Timer {
        id: dragLeaveTimer
        interval: 500
        repeat: false
        onTriggered: {
            if (root.droppedThisDrag) {
                root.droppedThisDrag = false;
                return;
            }
            if (!islandHover.hovered)
                root.fold();
        }
    }

    // quickshell:islandCollapse (Esc). The island never takes keyboard focus, so Esc reaches it
    // through a compositor global shortcut owned by IslandController.
    Connections {
        target: IslandController

        function onCollapseExpansion() {
            // fold() refuses to close Ask on purpose, so that leaving with the pointer does
            // not throw away a half-typed question. Escape is an explicit ask to close, and
            // it is the only way out while the sheet holds the keyboard: close it here.
            if ((root.view === "ask" || root.view === "address" || root.view === "record" || root.view === "screenshot") && root.open) {
                root.pinnedUntilVisit = false;
                root.open = false;
                return;
            }
            // the sign-in's page has the keys: Esc is the page's, and the browser's when the page leaves it
            if (root.view === "signin" && (root.open || root.signinStage !== ""))
                return;
            // a sheet opened pinned (IPC, a corner, a drop) has no key held: Esc is its way out too
            if (root.open) {
                pinTimer.stop();
                root.pinnedUntilVisit = false;
            }
            root.fold();
        }
    }

    // Stencil/shader rounded clipping from Quickshell.Widgets. color must stay transparent -
    // ClippingRectangle paints its own background under the content and defaults to opaque white.
    ClippingRectangle {
        id: contentHolder
        anchors.fill: parent
        color: "transparent"
        radius: root.radius
        topLeftRadius: 0
        topRightRadius: 0

        // Flow listening: the voice as sand behind the time (SandLayer.qml). Without the component (an older shell
        // start), the load fails and the notch keeps Flow's level bars.
        Loader {
            id: sandLayer
            anchors.fill: parent
            active: Dictation.active
            source: "SandLayer.qml"
            onStatusChanged: IslandController.sandReady = status === Loader.Ready
        }

        // The header: the time in the centre, wings for the state. Always the top 34px.
        IslandHeader {
            id: header
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: 34
            notchState: root.headerState
            onCloseSheet: {
                pinTimer.stop();
                root.pinnedUntilVisit = false;
                root.open = false;
            }
            // the window's middle (the screen's), here: when hosted inside Island.qml's contentLoader,
            // read the PanelWindow's width/offset so date/time stay centered cleanly without shift.
            windowMid: root.parent && root.parent.parent
                ? root.parent.parent.width / 2 - root.parent.x - root.x
                : (root.parent ? root.parent.width / 2 - root.x : width / 2)
        }

        // An app stopped answering (Hyprland's detection, brought here by scripts/activity/hyprland-dialog):
        // lifted Plane 0 warm sheet inset inside the Plane -1 bezel.
        Item {
            id: promptBody
            anchors.top: header.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            height: 116
            readonly property var n: IslandController.notAnswering
            readonly property int secs: IslandController.notAnsweringFor
            visible: opacity > 0
            opacity: root.promptHeight > 0 ? 1 : 0
            Behavior on opacity {
                Anim {
                    type: Anim.DefaultEffects
                }
            }

            Item {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                anchors.topMargin: 6
                anchors.bottomMargin: 12

                Column {
                    x: 16
                    y: 12
                    width: parent.width - 32
                    spacing: 2
                    S.TText {
                        width: parent.width
                        elide: Text.ElideRight
                        text: `${promptBody.n?.name ?? ""} isn't answering`
                        role: "section"
                        size: 16
                        scalable: false
                        wght: 560
                        ink: "main"
                    }
                    S.TText {
                        width: parent.width
                        elide: Text.ElideRight
                        text: {
                            const s = Math.max(1, promptBody.secs);
                            if (s < 60)
                                return s === 1 ? "It stopped 1 second ago." : `It stopped ${s} seconds ago.`;
                            const m = Math.round(s / 60);
                            return m === 1 ? "It stopped 1 minute ago." : `It stopped ${m} minutes ago.`;
                        }
                        role: "meta"
                        size: 13
                        scalable: false
                        tabular: true
                        ink: "meta"
                    }
                }

                Row {
                    x: 16
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 12
                    spacing: 8
                    S.TButton {
                        text: "Wait"
                        variant: "subtle"
                        compact: true
                        pill: true
                        scalable: false
                        onClicked: IslandController.answerNotAnswering("wait")
                    }
                    S.TButton {
                        text: "Close it"
                        variant: "risk"
                        compact: true
                        pill: true
                        scalable: false
                        onClicked: IslandController.answerNotAnswering("close")
                    }
                }

                S.TButton {
                    anchors.right: parent.right
                    anchors.rightMargin: 12
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 12
                    text: "Details ›"
                    variant: "word"
                    compact: true
                    pill: true
                    scalable: false
                    onClicked: IslandController.notAnsweringDetails()
                }
            }
        }

        // The sheet, under the header. boring.notch: scale 0.8 from the top + opacity, 350ms.
        Item {
            id: sheetHolder
            anchors.top: header.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            opacity: root.open ? 1 : 0
            // the address's contents rise into place instead (states/IslandAddress.qml)
            scale: root.open || root.view === "address" ? 1 : 0.8
            transformOrigin: Item.Top
            Behavior on opacity {
                Anim {
                    type: Anim.DefaultEffects
                }
            }
            Behavior on scale {
                Anim {}
            }

            // One drag source for everything the notch hands out. The sheet is destroyed the
            // moment the notch folds, and Qt reads the source's mime data when the target asks
            // for the file: a tile whose sheet had gone took the shell down in
            // QWaylandDataSource::data_source_send. This item stays as long as the notch does.
            Item {
                id: dragProxy
                Drag.dragType: Drag.Automatic
                Drag.supportedActions: Qt.CopyAction
            }

            // Dedicated single-purpose sheets: Ask, browser Address, Sign-in, Screen recording, Screenshot card.
            Loader {
                id: sheetLoader
                anchors.fill: parent
                active: (root.open || sheetHolder.opacity > 0) && !root.wideSheet
                visible: active
                asynchronous: false
                source: root.view === "ask" ? "states/IslandAsk.qml" : root.view === "address" ? "states/IslandAddress.qml" : root.view === "signin" ? "states/IslandSignin.qml" : root.view === "record" ? "states/IslandRecord.qml" : root.view === "screenshot" ? "states/IslandScreenshot.qml" : ""
                onLoaded: {
                    if (root.view === "ask" || root.view === "address") {
                        item.close.connect(() => { root.pinnedUntilVisit = false; root.open = false; });
                        item.focusInput();
                    }
                    if (root.view === "record") {
                        item.mode = Qt.binding(() => root.recordMode);
                        item.screenName = root.screenData?.name ?? "";
                        item.dragProxy = dragProxy;
                        item.close.connect(() => { root.pinnedUntilVisit = false; root.open = false; });
                        item.acted.connect(() => root.recordActed = true);
                    }
                    if (root.view === "screenshot") {
                        item.file = Qt.binding(() => root.screenshotPath.length > 0 ? root.screenshotPath : IslandController.lastScreenshotPath);
                        item.dragProxy = dragProxy;
                        item.close.connect(() => { root.pinnedUntilVisit = false; root.open = false; });
                        item.acted.connect(() => root.screenshotActed = true);
                    }
                }
            }

            // Context-aware Media-first Fluid Notch:
            //  - Idle (!hasLive && !hasTray): whisper-short 500px strip with quiet drag hint + action bar.
            //  - Live Only (Media / Timer): focused 540px Hero Media Notch (104px cover art + controls).
            //  - Tray Only (Drop / Parked / Agents / Copied): focused 540px single-column showing ONLY active items.
            //  - Live + Tray (twoColumns): balanced 920px two-column sheet (Hero Media/Timer left, Kept/Agents/Copied right).
            // Drop outline appears ONLY when dragging or files are parked — zero permanent empty drop boxes!
            Item {
                id: wideSheetBody
                visible: root.wideSheet && (root.open || sheetHolder.opacity > 0)
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                anchors.topMargin: 4
                anchors.bottomMargin: 6

                // Exact 50/50 split centered directly under the header clock.
                readonly property real leftWidth: Math.round(width * 0.5)
                readonly property real rightWidth: Math.max(0, width - leftWidth)

                Item {
                    id: columnsArea
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.bottom: askAgentRow.top
                    anchors.bottomMargin: 6
                    clip: true

                // Quiet single-line idle cue when nothing is playing, parked, running, or copied (zero empty drop box!)
                Item {
                    id: idleCue
                    visible: !root.hasLive && !root.hasTray
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14

                    S.MaterialSurface {
                        anchors.fill: parent
                        anchors.topMargin: 2
                        anchors.bottomMargin: 4
                        role: 1
                        radius: S.DS.rControl
                        hovered: idleCueArea.containsMouse
                        pressed: idleCueArea.pressed
                        fillColor: idleCueArea.pressed ? S.DS.washActive
                            : idleCueArea.containsMouse ? S.DS.washHover
                            : "transparent"
                    }

                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: -2
                        spacing: 8
                        S.TGlyph {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "move_to_inbox"
                            size: 16
                            ink: idleCueArea.containsMouse ? "main" : "meta"
                        }
                        S.TText {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.verticalCenterOffset: opticalDy
                            opticalCenter: true
                            text: idleCueArea.containsMouse
                                ? "Drop files to keep · click to open Pinax"
                                : "Drop files to keep · text to ask your agent"
                            role: "meta"
                            size: 13
                            scalable: false
                            ink: idleCueArea.containsMouse ? "main" : "meta"
                        }
                    }

                    MouseArea {
                        id: idleCueArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onPressed: S.DS.markPointer()
                        onClicked: {
                            Files.openNew();
                            root.pinnedUntilVisit = false;
                            root.open = false;
                        }
                    }
                }

                // Whisper-thin architectural seam centered cleanly under the header clock (2-column mode only).
                Rectangle {
                    visible: root.twoColumns
                    x: wideSheetBody.leftWidth
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.topMargin: 10
                    anchors.bottomMargin: 16
                    width: 1
                    color: S.DS.hairlineSoft
                }

                // ── LEFT COLUMN: Hero Live Stage (Timer + Hero Media Player) ──
                Item {
                    id: leftSheet
                    visible: root.hasLive
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: root.twoColumns ? wideSheetBody.leftWidth : columnsArea.width

                    Column {
                        id: leftColumn
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: 14
                        anchors.rightMargin: root.twoColumns ? 20 : 14
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 14

                        // Active Timer FIRST (notch20): recessed Stratum washWell card with tabular countdown + quiet TButtons.
                        Item {
                            id: timerRow
                            width: parent.width
                            height: visible ? 80 : 0
                            visible: root.timerRunning

                            readonly property bool pomodoro: TimerService.pomodoroRunning || (!TimerService.countdownRunning && TimerService.pomodoroPaused)
                            readonly property bool running: pomodoro ? TimerService.pomodoroRunning : TimerService.countdownRunning
                            readonly property int secondsLeft: pomodoro ? TimerService.pomodoroSecondsLeft : TimerService.countdownSecondsLeft
                            readonly property int totalSeconds: pomodoro ? Math.max(1, TimerService.pomodoroLapDuration) : Math.max(1, TimerService.countdownDuration)
                            readonly property real progress: Math.max(0, Math.min(1, timerRow.secondsLeft / timerRow.totalSeconds))

                            S.MaterialSurface {
                                anchors.fill: parent
                                role: 0
                                radius: S.DS.rCard
                                fillColor: S.DS.washWell
                                edgeColor: S.DS.hairlineSoft
                            }

                            Item {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                anchors.topMargin: 9
                                anchors.bottomMargin: 10

                                Item {
                                    id: timerHead
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    height: 24

                                    Row {
                                        anchors.left: parent.left
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 6

                                        S.TGlyph {
                                            id: timerGlyph
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: timerRow.pomodoro && TimerService.pomodoroBreak ? "coffee" : "timer"
                                            size: 15
                                            ink: "accent"
                                        }
                                        S.TText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            anchors.verticalCenterOffset: opticalDy
                                            opticalCenter: true
                                            text: timerRow.pomodoro ? (TimerService.pomodoroBreak ? "Break" : "Focus") : "Timer"
                                            role: "meta"
                                            size: 13
                                            scalable: false
                                            wght: 520
                                            ink: "sec"
                                        }
                                        S.TText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            anchors.verticalCenterOffset: opticalDy
                                            opticalCenter: true
                                            text: `· of ${TimerService.formatSeconds(timerRow.totalSeconds)}`
                                            role: "meta"
                                            size: 13
                                            scalable: false
                                            tabular: true
                                            ink: "faint"
                                        }
                                    }

                                    Row {
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 4

                                        S.TButton {
                                            text: timerRow.running ? "Pause" : "Resume"
                                            variant: "subtle"
                                            compact: true
                                            pill: true
                                            scalable: false
                                            implicitHeight: 24
                                            onClicked: timerRow.pomodoro ? TimerService.togglePomodoro() : TimerService.toggleCountdown()
                                        }
                                        S.TButton {
                                            text: "Stop"
                                            variant: "word"
                                            compact: true
                                            pill: true
                                            scalable: false
                                            implicitHeight: 24
                                            onClicked: timerRow.pomodoro ? TimerService.resetPomodoro() : TimerService.resetCountdown()
                                        }
                                    }
                                }

                                S.TText {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: timerHead.bottom
                                    anchors.topMargin: 3
                                    text: `${TimerService.formatSeconds(Math.max(0, timerRow.secondsLeft))} left${timerRow.running ? "" : " · paused"}`
                                    role: "display"
                                    size: 20
                                    scalable: false
                                    wght: 440
                                    tabular: true
                                    ink: "main"
                                    elide: Text.ElideRight
                                }

                                Rectangle {
                                    id: timerTrack
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    height: 3
                                    radius: 1.5
                                    color: S.DS.washSubtle

                                    Rectangle {
                                        anchors.left: parent.left
                                        height: parent.height
                                        width: parent.width * timerRow.progress
                                        radius: parent.radius
                                        color: S.DS.accent
                                        Behavior on width {
                                            NumberAnimation {
                                                duration: S.DS.dur(140)
                                                easing.type: Easing.BezierSpline
                                                easing.bezierCurve: S.DS.easeArrive
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Playing media block (states/IslandSheet.qml) — Hero Media Player.
                        Loader {
                            id: mediaLoader
                            width: parent.width
                            height: active && item ? item.implicitHeight : 0
                            active: (root.open || sheetHolder.opacity > 0) && root.wideSheet && root.hasMedia
                            visible: active && item !== null
                            source: "states/IslandSheet.qml"
                            onLoaded: {
                                item.raise.connect(() => root.fold());
                                item.textDragOver = Qt.binding(() => root.textDragOver);
                            }
                        }
                    }
                }

                // ── RIGHT COLUMN: On-demand Kept for later (drag/parked ONLY), Active Agents, Copied ──
                Item {
                    id: rightSheet
                    visible: root.hasTray
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: root.twoColumns ? wideSheetBody.rightWidth : columnsArea.width

                    Item {
                        id: rightColumn
                        anchors.fill: parent
                        anchors.leftMargin: root.twoColumns ? 20 : 14
                        anchors.rightMargin: 14
                        anchors.topMargin: 8
                        anchors.bottomMargin: 6

                        Column {
                            id: rightStack
                            anchors.fill: parent
                            spacing: 16
                            clip: false

                            // Kept for later (states/IslandShelf.qml): appears ONLY while dragging or when files are parked!
                            Loader {
                                id: shelfLoader
                                width: parent.width
                                height: visible ? root.shelfBodyHeight : 0
                                active: (root.open || sheetHolder.opacity > 0) && root.wideSheet && root.showShelf
                                visible: active && item !== null
                                source: "states/IslandShelf.qml"
                                onLoaded: {
                                    item.dragProxy = dragProxy;
                                    item.dragOver = Qt.binding(() => root.dragOver);
                                    item.textDragOver = Qt.binding(() => root.textDragOver);
                                    item.openFile.connect(path => {
                                        if (path.length > 0)
                                            Things.open(path);
                                        root.pinnedUntilVisit = false;
                                        root.open = false;
                                    });
                                    DropShelf.prune();
                                }
                            }

                            // Active agent sessions (when any are running/waiting).
                            Column {
                                id: sessionRows
                                visible: IslandController.openSessions.length > 0
                                width: parent.width
                                spacing: 2

                                Item {
                                    width: parent.width
                                    height: 22
                                    S.TText {
                                        anchors.left: parent.left
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.verticalCenterOffset: opticalDy
                                        opticalCenter: true
                                        text: "Agents"
                                        role: "meta"
                                        size: 13
                                        scalable: false
                                        wght: 560
                                        ink: "sec"
                                    }
                                }

                                Repeater {
                                    model: IslandController.openSessions
                                    delegate: Item {
                                        id: sessionRow
                                        required property var modelData
                                        required property int index
                                        readonly property var live: {
                                            const s = AgentSessions.sessions.find(x => x.id === sessionRow.modelData.id);
                                            return s ? Object.assign({}, s) : null;
                                        }
                                        readonly property var shown: sessionRow.live ?? sessionRow.modelData
                                        readonly property bool gone: sessionRow.live === null
                                        readonly property bool waiting: sessionRow.shown.state === "waiting"
                                        readonly property bool working: sessionRow.shown.state === "working"
                                        readonly property bool doneState: sessionRow.shown.state === "done"
                                        readonly property bool selected: root.selected === sessionRow.index
                                        readonly property var agents: (modelData.agents ?? []).slice(0, 3)
                                        readonly property int agentsHidden: Math.max(0, (modelData.agents ?? []).length - 3)
                                        width: sessionRows.width
                                        height: 34 + agents.length * 24 + (agentsHidden > 0 ? 20 : 0)

                                        S.MaterialSurface {
                                            anchors.left: parent.left
                                            anchors.leftMargin: -8
                                            anchors.right: parent.right
                                            anchors.rightMargin: -8
                                            anchors.top: parent.top
                                            height: 34
                                            role: 1
                                            radius: S.DS.rControl
                                            hovered: sessionArea.containsMouse || sessionRow.selected
                                            pressed: sessionArea.pressed
                                            fillColor: sessionRow.selected ? S.DS.washActive
                                                : sessionArea.pressed ? S.DS.washActive
                                                : sessionArea.containsMouse ? S.DS.washHover
                                                : "transparent"
                                        }

                                        Column {
                                            id: agentColumn
                                            anchors.left: parent.left
                                            anchors.leftMargin: 24
                                            anchors.right: parent.right
                                            anchors.rightMargin: 0
                                            anchors.top: parent.top
                                            anchors.topMargin: 34
                                            Repeater {
                                                model: sessionRow.agents
                                                delegate: Item {
                                                    required property var modelData
                                                    width: agentColumn.width
                                                    height: 24
                                                    S.TGlyph {
                                                        id: agentGlyph
                                                        anchors.left: parent.left
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        text: "subdirectory_arrow_right"
                                                        size: 14
                                                        ink: "faint"
                                                    }
                                                    S.TText {
                                                        anchors.left: agentGlyph.right
                                                        anchors.leftMargin: 6
                                                        anchors.right: agentAge.left
                                                        anchors.rightMargin: 10
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        anchors.verticalCenterOffset: opticalDy
                                                        opticalCenter: true
                                                        text: modelData.desc
                                                        elide: Text.ElideRight
                                                        role: "meta"
                                                        size: 13
                                                        scalable: false
                                                        ink: "meta"
                                                    }
                                                    S.TText {
                                                        id: agentAge
                                                        anchors.right: parent.right
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        anchors.verticalCenterOffset: opticalDy
                                                        opticalCenter: true
                                                        text: root.elapsed(modelData.since)
                                                        role: "meta"
                                                        size: 13
                                                        scalable: false
                                                        tabular: true
                                                        ink: "faint"
                                                    }
                                                }
                                            }
                                            S.TText {
                                                visible: sessionRow.agentsHidden > 0
                                                height: visible ? 20 : 0
                                                leftPadding: 20
                                                verticalAlignment: Text.AlignVCenter
                                                text: `and ${sessionRow.agentsHidden} more`
                                                role: "meta"
                                                size: 13
                                                scalable: false
                                                ink: "faint"
                                            }
                                        }

                                        // Status dot flush on the 24px rail (aligned optically with 16px tray glyphs).
                                        Item {
                                            id: sessionDot
                                            x: 2
                                            y: 17 - height / 2
                                            width: 12
                                            height: 12
                                            Rectangle {
                                                visible: !sessionRow.gone && (sessionRow.waiting || sessionRow.working)
                                                anchors.centerIn: parent
                                                width: 12
                                                height: 12
                                                radius: 6
                                                color: Qt.alpha(sessionRow.waiting ? S.DS.accent : S.DS.agent, 0.20)
                                            }
                                            Rectangle {
                                                anchors.centerIn: parent
                                                width: 6
                                                height: 6
                                                radius: 3
                                                color: sessionRow.gone ? S.DS.inkMeta
                                                    : sessionRow.waiting ? S.DS.accent
                                                    : sessionRow.working ? S.DS.agent
                                                    : sessionRow.doneState ? S.DS.success
                                                    : S.DS.inkSec
                                            }
                                        }

                                        S.TText {
                                            anchors.left: parent.left
                                            anchors.leftMargin: 24
                                            anchors.right: sessionMeta.left
                                            anchors.rightMargin: 10
                                            y: 17 - height / 2 + opticalDy
                                            opticalCenter: true
                                            text: AgentSessions.label(sessionRow.shown)
                                            elide: Text.ElideRight
                                            size: 14
                                            scalable: false
                                            wght: sessionRow.waiting ? 540 : 480
                                            ink: sessionRow.gone ? "sec" : (sessionRow.waiting ? "accent" : "main")
                                        }

                                        S.TText {
                                            id: sessionMeta
                                            anchors.right: parent.right
                                            anchors.rightMargin: 0
                                            y: 17 - height / 2 + opticalDy
                                            opticalCenter: true
                                            width: Math.min(implicitWidth, 160)
                                            elide: Text.ElideRight
                                            horizontalAlignment: Text.AlignRight
                                            text: {
                                                const s = sessionRow.shown;
                                                const since = root.elapsed(s.since);
                                                const quiet = AgentSessions.quietMinutes(s);
                                                if (quiet > 0)
                                                    return `quiet ${quiet}m`;
                                                if (s.state === "working" && (s.activity ?? "").length > 0)
                                                    return `${s.activity} · ${since}`;
                                                const folder = (s.cwd + "").split("/").pop();
                                                return folder === AgentSessions.label(s) ? since : `${folder} · ${since}`;
                                            }
                                            role: "meta"
                                            size: 13
                                            scalable: false
                                            tabular: true
                                            ink: AgentSessions.quietMinutes(sessionRow.shown) > 0 ? "risk" : "meta"
                                        }

                                        MouseArea {
                                            id: sessionArea
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            height: 34
                                            enabled: !sessionRow.gone
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onPressed: S.DS.markPointer()
                                            onClicked: {
                                                AgentSessions.focus(sessionRow.live);
                                                root.fold();
                                            }
                                        }
                                    }
                                }

                                S.TText {
                                    visible: IslandController.sessionsHidden > 0
                                    height: visible ? 20 : 0
                                    leftPadding: 30
                                    verticalAlignment: Text.AlignVCenter
                                    text: `and ${IslandController.sessionsHidden} more sessions`
                                    role: "meta"
                                    size: 13
                                    scalable: false
                                    ink: "faint"
                                }
                            }

                            // Copied section (notch20): only shown when items exist (zero empty ghost void!)
                            Column {
                                id: copiedSection
                                visible: root.hasCopied
                                width: parent.width
                                spacing: 2

                                Item {
                                    width: parent.width
                                    height: 22

                                    S.TText {
                                        anchors.left: parent.left
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.verticalCenterOffset: opticalDy
                                        opticalCenter: true
                                        text: "Copied"
                                        role: "meta"
                                        size: 13
                                        scalable: false
                                        wght: 560
                                        ink: "sec"
                                    }

                                    S.TButton {
                                        visible: IslandController.openRecents.length > 0 && !root.copiedCleared
                                        anchors.right: parent.right
                                        anchors.rightMargin: -10
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "Clear"
                                        variant: "word"
                                        compact: true
                                        pill: true
                                        muted: true
                                        scalable: false
                                        implicitHeight: 24
                                        onClicked: {
                                            Recents.clear();
                                            root.copiedCleared = true;
                                            if (root.selected >= IslandController.openSessions.length)
                                                root.selected = root.rowCount > 0 ? root.nextRow(-1, 1) : -1;
                                        }
                                    }
                                }

                                Repeater {
                                    model: root.visibleRecents
                                    delegate: Item {
                                        id: recentRow
                                        required property var modelData
                                        required property int index
                                        readonly property var item: modelData
                                        property bool removed: false
                                        enabled: !recentRow.removed
                                        opacity: recentRow.removed ? 0.45 : 1
                                        readonly property bool downloading: item.kind === "downloading"
                                        readonly property bool draggable: item.kind !== "image" && item.kind !== "secret" && !downloading
                                        readonly property bool isOpenable: item.kind === "url" || item.kind === "path" || item.kind === "download" || item.kind === "screenshot"
                                        readonly property bool selected: root.selected === IslandController.openSessions.length + recentRow.index
                                        readonly property bool hovered: recentHover.hovered || recentRow.selected
                                        width: copiedSection.width
                                        height: 30

                                        HoverHandler { id: recentHover }

                                        Item {
                                            id: recentCard
                                            width: parent.width
                                            height: parent.height

                                            S.MaterialSurface {
                                                anchors.fill: parent
                                                anchors.leftMargin: -8
                                                anchors.rightMargin: -8
                                                role: 1
                                                radius: S.DS.rControl
                                                hovered: recentRow.hovered
                                                pressed: recentArea.pressed
                                                fillColor: recentRow.selected ? S.DS.washActive
                                                    : recentArea.pressed ? S.DS.washActive
                                                    : recentHover.hovered ? S.DS.washHover
                                                    : "transparent"
                                            }

                                            Drag.active: recentRow.draggable && recentArea.drag.active
                                            Drag.dragType: Drag.Automatic
                                            Component.onDestruction: if (recentCard.Drag.active) recentCard.Drag.cancel()
                                            Drag.mimeData: recentRow.item.path.length > 0
                                                ? { "text/uri-list": FileUtils.fileUrl(recentRow.item.path) }
                                                : { "text/plain": recentRow.item.text }
                                            Drag.supportedActions: Qt.CopyAction

                                            // Type: colour swatch (notch-colour-swatch.test.mjs) or Stratum glyph flush on 24px rail.
                                            Rectangle {
                                                id: swatch
                                                anchors.left: parent.left
                                                anchors.leftMargin: 0
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: 15
                                                height: 15
                                                radius: 4
                                                visible: recentRow.item.kind === "color"
                                                color: visible ? Recents.swatch(recentRow.item.text) : "transparent"
                                                border.width: 1
                                                border.color: S.DS.hairlineSoft
                                            }
                                            S.TGlyph {
                                                id: recentGlyph
                                                anchors.left: parent.left
                                                anchors.leftMargin: 0
                                                anchors.verticalCenter: parent.verticalCenter
                                                visible: recentRow.item.kind !== "color"
                                                text: Recents.glyphFor(recentRow.item.kind)
                                                size: 16
                                                ink: recentRow.item.kind === "error" ? "risk"
                                                    : recentRow.item.kind === "secret" ? "accent" : "sec"
                                            }
                                            S.TText {
                                                anchors.left: parent.left
                                                anchors.leftMargin: 24
                                                anchors.right: recentActions.visible ? recentActions.left : recentMeta.left
                                                anchors.rightMargin: 10
                                                anchors.verticalCenter: parent.verticalCenter
                                                anchors.verticalCenterOffset: opticalDy
                                                opticalCenter: true
                                                text: Recents.label(recentRow.item)
                                                horizontalAlignment: Text.AlignLeft
                                                elide: Text.ElideRight
                                                role: recentRow.item.kind === "command" || recentRow.item.kind === "error" ? "mono" : "row"
                                                size: recentRow.item.kind === "command" || recentRow.item.kind === "error" ? 13 : 14
                                                scalable: false
                                                wght: 460
                                                ink: "main"
                                            }
                                            Row {
                                                id: recentMeta
                                                visible: !recentActions.visible
                                                anchors.right: parent.right
                                                anchors.rightMargin: 0
                                                anchors.verticalCenter: parent.verticalCenter
                                                spacing: 6
                                                IconImage {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    visible: recentRow.item.app.length > 0
                                                    implicitSize: 14
                                                    source: recentRow.item.app.length > 0
                                                        ? Quickshell.iconPath(AppSearch.guessIcon(recentRow.item.app), "image-missing") : ""
                                                }
                                                S.TText {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    anchors.verticalCenterOffset: opticalDy
                                                    opticalCenter: true
                                                    text: Recents.age(recentRow.item)
                                                    role: "meta"
                                                    size: 13
                                                    scalable: false
                                                    tabular: true
                                                    ink: "meta"
                                                }
                                            }
                                            MouseArea {
                                                id: recentArea
                                                anchors.fill: parent
                                                property bool wasDragged: false
                                                acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                                                cursorShape: recentArea.drag.active ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                                                drag.target: recentRow.draggable ? parent : null
                                                drag.threshold: 8
                                                onPressed: event => {
                                                    S.DS.markPointer();
                                                    recentArea.wasDragged = false;
                                                    if (event.button === Qt.LeftButton && recentRow.draggable)
                                                        parent.grabToImage(() => {});
                                                }
                                                onReleased: {
                                                    if (parent.Drag.active)
                                                        parent.Drag.drop();
                                                    parent.x = 0;
                                                    parent.y = 0;
                                                }
                                                onClicked: event => {
                                                    if (recentArea.wasDragged || recentRow.downloading)
                                                        return;
                                                    if (event.button === Qt.LeftButton) {
                                                        Recents.activate(recentRow.item);
                                                        root.pinnedUntilVisit = false;
                                                        root.open = false;
                                                    } else if (event.button === Qt.MiddleButton) {
                                                        Recents.back(recentRow.item);
                                                        root.pinnedUntilVisit = false;
                                                        root.open = false;
                                                    } else {
                                                        Recents.remove(recentRow.item);
                                                        recentRow.removed = true;
                                                    }
                                                }
                                                drag.onActiveChanged: {
                                                    if (recentArea.drag.active)
                                                        recentArea.wasDragged = true;
                                                    root.rowDragging = recentArea.drag.active;
                                                }
                                            }
                                            // Hover Stratum action buttons (Copy again / Open · Ask · Remove).
                                            Row {
                                                id: recentActions
                                                visible: recentRow.hovered && !recentRow.removed && !recentRow.downloading
                                                anchors.right: parent.right
                                                anchors.rightMargin: 6
                                                anchors.verticalCenter: parent.verticalCenter
                                                spacing: 4

                                                S.TButton {
                                                    text: recentRow.item.kind === "command" ? "Run" : recentRow.isOpenable ? "Open" : "Copy again"
                                                    variant: "subtle"
                                                    compact: true
                                                    pill: true
                                                    scalable: false
                                                    implicitHeight: 24
                                                    onClicked: {
                                                        if (recentRow.item.kind === "command")
                                                            Recents.run(recentRow.item);
                                                        else
                                                            Recents.activate(recentRow.item);
                                                        root.pinnedUntilVisit = false;
                                                        root.open = false;
                                                    }
                                                }
                                                S.TButton {
                                                    visible: Recents.canHand(recentRow.item)
                                                    text: "Ask"
                                                    variant: "word"
                                                    compact: true
                                                    pill: true
                                                    scalable: false
                                                    implicitHeight: 24
                                                    onClicked: {
                                                        Recents.hand(recentRow.item);
                                                        root.pinnedUntilVisit = false;
                                                        root.open = false;
                                                    }
                                                }
                                                S.TButton {
                                                    text: "Remove"
                                                    variant: "word"
                                                    compact: true
                                                    pill: true
                                                    scalable: false
                                                    implicitHeight: 24
                                                    onClicked: {
                                                        Recents.remove(recentRow.item);
                                                        recentRow.removed = true;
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

                // Unified bottom Fluid Action Strip: Ask your agent + one-click Screenshot & Record.
                // Spans cleanly across both compact single-column and expanded two-column notch widths.
                Item {
                    id: askAgentRow
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    height: 42

                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        height: 1
                        color: S.DS.hairlineSoft
                    }

                    Item {
                        id: askTrigger
                        anchors.left: parent.left
                        anchors.right: quickActions.left
                        anchors.rightMargin: 8
                        anchors.top: parent.top
                        anchors.topMargin: 6
                        anchors.bottom: parent.bottom
                        scale: askAgentArea.pressed ? 0.99 : 1.0
                        Behavior on scale {
                            NumberAnimation {
                                duration: askAgentArea.pressed ? 0 : S.DS.dur(S.DS.msPress)
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: S.DS.easeArrive
                            }
                        }

                        S.MaterialSurface {
                            anchors.fill: parent
                            anchors.leftMargin: -6
                            role: 1
                            radius: S.DS.rControl
                            hovered: askAgentArea.containsMouse
                            pressed: askAgentArea.pressed
                            fillColor: askAgentArea.pressed ? S.DS.washActive
                                : askAgentArea.containsMouse ? S.DS.washHover
                                : "transparent"
                            edgeColor: "transparent"
                        }

                        Row {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 8

                            S.TGlyph {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "diamond"
                                size: 16
                                color: Tacit.accent
                            }
                            S.TText {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.verticalCenterOffset: opticalDy
                                opticalCenter: true
                                text: "Ask your agent"
                                size: 14
                                scalable: false
                                wght: 500
                                ink: "main"
                            }
                            S.TGlyph {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "arrow_forward"
                                size: 15
                                ink: askAgentArea.containsMouse ? "main" : "meta"
                            }
                        }

                        MouseArea {
                            id: askAgentArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onPressed: S.DS.markPointer()
                            onClicked: IslandController.openAsk("notch", [], "")
                        }
                    }

                    Row {
                        id: quickActions
                        anchors.right: parent.right
                        anchors.rightMargin: -11
                        anchors.top: parent.top
                        anchors.topMargin: 6
                        anchors.bottom: parent.bottom
                        spacing: 4

                        S.TButton {
                            anchors.verticalCenter: parent.verticalCenter
                            variant: "word"
                            compact: true
                            pill: true
                            scalable: false
                            icon: "screenshot_region"
                            text: "Capture"
                            onClicked: {
                                root.pinnedUntilVisit = false;
                                root.open = false;
                                IslandController.openScreenshotSoon();
                            }
                        }

                        S.TButton {
                            anchors.verticalCenter: parent.verticalCenter
                            variant: "word"
                            compact: true
                            pill: true
                            scalable: false
                            icon: "screen_record"
                            text: "Record"
                            onClicked: IslandController.openRecord()
                        }
                    }
                }
            }
        }
    }
}
