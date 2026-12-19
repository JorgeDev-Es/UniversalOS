pragma ComponentBehavior: Bound
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Widgets
import "SwitcherCaption.js" as SwitcherCaption

/**
 * The Tacit Stratum Arena Spatial Stage (Super+Tab & Alt+Tab):
 * Grows cleanly out of the top notch via DockedRect, showcasing generous living wallpaper
 * workspace stages (up to 380px wide) with single-pass G2 squircle framing, unobtrusive live
 * window tiles, hover close controls, drag-to-move affordance, and focused Alt+Tab dimming.
 */
Item {
    id: root
    required property var screen
    readonly property HyprlandMonitor monitor: Hyprland.monitorFor(screen)
    // Clamp to avoid lock-screen temp workspace (2147483647 - N) leaking into UI
    readonly property int effectiveActiveWorkspaceId: Math.max(1, Math.min(100, monitor?.activeWorkspace?.id ?? 1))
    property var windows: HyprlandData.windowList
    property var windowByAddress: HyprlandData.windowByAddress
    property var monitorData: HyprlandData.monitors.find(m => m.id === root.monitor?.id)

    // The workspaces in use (a window on it, or shown on a monitor), then the lowest free number.
    readonly property var workspaceIds: {
        const used = new Set([root.effectiveActiveWorkspaceId]);
        for (const m of HyprlandData.monitors) {
            const id = m.activeWorkspace?.id ?? -1;
            if (id >= 1 && id <= 100)
                used.add(id);
        }
        for (const w of root.windows) {
            const id = w.workspace?.id ?? -1;
            if (id >= 1 && id <= 100)
                used.add(id);
        }
        for (const t of ToplevelManager.toplevels.values) {
            const id = root.homeId(t);
            if (id >= 1 && id <= 100)
                used.add(id);
        }
        let free = 1;
        while (used.has(free))
            free++;
        if (free <= 100)
            used.add(free);
        return Array.from(used).sort((a, b) => a - b);
    }
    // A window hidden into the dock is drawn faded on the desktop it was on (WindowBand.homeOf), one hidden before the
    // shell started on this one, and a click sends it back there; -1 for any other window.
    function homeId(toplevel) {
        const home = WindowBand.homeOf(toplevel);
        return home ? (home.workspace?.id ?? root.effectiveActiveWorkspaceId) : -1;
    }
    function shown(toplevel) {
        const win = root.windowByAddress[`0x${toplevel.HyprlandToplevel?.address}`];
        return root.workspaceIds.includes(win?.workspace?.id) || root.workspaceIds.includes(root.homeId(toplevel));
    }
    function choose(address, hidden) {
        GlobalStates.overviewOpen = false;
        if (hidden)
            WindowBand.reopenAll([address]);
        else
            Hyprland.dispatch(`hl.dsp.focus({ window = "address:${address}" })`);
    }
    function closeWorkspace(wsId) {
        const closedAddrs = {};
        for (const w of root.windows) {
            if ((w.workspace?.id ?? -1) === wsId && w.address) {
                closedAddrs[w.address] = true;
                Hyprland.dispatch(`hl.dsp.window.close({ window = "address:${w.address}" })`);
            }
        }
        for (const t of ToplevelManager.toplevels.values) {
            if (root.homeId(t) === wsId) {
                const addr = WindowBand.addressOf(t);
                if (addr && !closedAddrs[addr]) {
                    closedAddrs[addr] = true;
                    WindowBand.command("close", addr);
                }
            }
        }
        if (wsId === root.effectiveActiveWorkspaceId) {
            const idx = root.workspaceIds.indexOf(wsId);
            const fallback = idx > 0 ? root.workspaceIds[idx - 1]
                : (idx >= 0 && idx + 1 < root.workspaceIds.length ? root.workspaceIds[idx + 1]
                : (wsId > 1 ? wsId - 1 : 1));
            if (fallback !== wsId)
                Hyprland.dispatch(`hl.dsp.focus({ workspace = ${fallback} })`);
        }
    }
    function windowCountFor(wsId) {
        let n = 0;
        const toplevels = ToplevelManager.toplevels.values;
        if (toplevels.length > 0) {
            for (const t of toplevels) {
                const addr = `0x${t.HyprlandToplevel?.address}`;
                const home = root.homeId(t);
                const w = root.windowByAddress[addr];
                const id = home >= 1 ? home : (w?.workspace?.id ?? -1);
                if (id === wsId)
                    n++;
            }
            return n;
        }
        for (const w of root.windows)
            if ((w?.workspace?.id ?? -1) === wsId)
                n++;
        return n;
    }
    readonly property int totalShownWindows: {
        const toplevels = ToplevelManager.toplevels.values;
        if (toplevels.length > 0) {
            let n = 0;
            for (const t of toplevels)
                if (root.shown(t))
                    n++;
            return n;
        }
        let n = 0;
        for (const w of root.windows)
            if (root.workspaceIds.includes(w?.workspace?.id ?? -1))
                n++;
        return n;
    }

    // Generous Stratum spatial proportions: cards breathe up to 380px when 2-3 spaces exist
    // Concentric outer/inner math: openRadius (28) - sidePadding/bottomPadding (16) = 12px card radius.
    readonly property real stripHeight: 34
    readonly property real sidePadding: 16
    readonly property real cardGap: 14
    readonly property real numeralHeight: 24
    readonly property real numeralGap: 8
    readonly property real bottomPadding: 16
    readonly property real closedFillet: 6
    readonly property real openFillet: 12
    readonly property real fillet: root.closedFillet + (root.openFillet - root.closedFillet) * root.openness
    readonly property real openRadius: 28
    readonly property int count: root.workspaceIds.length
    readonly property real maxCardWidth: root.count <= 3 ? 380 : (root.count === 4 ? 320 : 264)
    readonly property real minCardWidth: 112
    readonly property real screenWidth: root.screen?.width ?? 1920
    property real workspaceImplicitWidth: Math.max(root.minCardWidth, Math.min(root.maxCardWidth,
        (root.screenWidth - 2 * root.openFillet - 2 * root.sidePadding - (root.count - 1) * root.cardGap - 32) / root.count))

    // The monitor's work area (what a maximised window fills), in the card's proportions. The monitor's size is in
    // physical pixels, the reserved edges in layout pixels, so they are scaled up before they are taken off.
    readonly property var reserved: root.monitorData?.reserved ?? [0, 0, 0, 0]
    readonly property bool rotated: (root.monitorData?.transform ?? 0) % 2 === 1
    readonly property real monScale: Math.max(0.5, (root.monitorData?.scale > 0 ? root.monitorData.scale : 0) || (root.monitor?.scale > 0 ? root.monitor.scale : 0) || 1.0)
    readonly property real monWidth: (root.monitorData?.width > 0 ? root.monitorData.width : 0)
        || (root.monitor?.width > 0 ? root.monitor.width : 0)
        || (root.screen?.width > 0 ? root.screen.width * monScale : 1920)
    readonly property real monHeight: (root.monitorData?.height > 0 ? root.monitorData.height : 0)
        || (root.monitor?.height > 0 ? root.monitor.height : 0)
        || (root.screen?.height > 0 ? root.screen.height * monScale : 1080)
    readonly property real workWidth: Math.max(320, (rotated ? monHeight : monWidth) - (reserved[0] + reserved[2]) * monScale)
    readonly property real workHeight: Math.max(200, (rotated ? monWidth : monHeight) - (reserved[1] + reserved[3]) * monScale)
    // Card pixels per work-area pixel, as OverviewWindow reads `scale` (it sizes a tile from the
    // window's own size).
    property real scale: root.workspaceImplicitWidth * monScale / root.workWidth
    property real workspaceImplicitHeight: root.workHeight * root.scale / monScale

    // Alt+Tab: the same sheet, a choice ring on one window and its caption capsule under the cards. Set by Overview.qml.
    property bool switching: false
    property string choiceAddress: ""
    // The caption's room stays once it has been shown, so the sheet does not change height while it shrinks back
    // (switching is already off by then); reopen() and a new switching run set it again.
    property bool captioned: false
    onSwitchingChanged: if (root.switching) root.captioned = true
    readonly property real captionHeight: root.captioned ? 14 + 34 : 0
    property string choiceCaption: ""
    property string choiceIcon: ""
    property int choiceWorkspace: 0
    property rect ringRect: Qt.rect(0, 0, 0, 0)
    readonly property var choiceData: root.windowByAddress[root.choiceAddress] ?? null
    onChoiceDataChanged: {
        if (!root.choiceData)
            return;
        const cls = root.choiceData.class ?? "";
        const e = DesktopEntries.byId(cls) ?? DesktopEntries.heuristicLookup(cls);
        root.choiceCaption = SwitcherCaption.caption(root.choiceData.title, cls, e?.name ?? "");
        root.choiceIcon = Quickshell.iconPath(AppSearch.guessIcon(cls), true);
        root.choiceWorkspace = root.choiceData.workspace?.id ?? root.effectiveActiveWorkspaceId;
    }

    property int draggingFromWorkspace: -1
    property int draggingTargetWorkspace: -1
    property int windowZ: 1
    property int windowDraggingZ: 99999

    readonly property real cardsWidth: root.count * root.workspaceImplicitWidth + (root.count - 1) * root.cardGap
    readonly property real cardsTop: root.stripHeight + 14 + root.numeralHeight + root.numeralGap
    readonly property real fullWidth: Math.max(540, root.cardsWidth + 2 * root.sidePadding)
    readonly property real fullHeight: root.cardsTop + root.workspaceImplicitHeight + root.captionHeight + root.bottomPadding

    // When 2+ floating or minimized windows in a workspace card overlap significantly, arrange them
    // into clean non-overlapping aspect-preserved preview slots so every window remains legible.
    readonly property var workspaceLayouts: {
        const out = ({});
        const cardW = root.workspaceImplicitWidth;
        const cardH = root.workspaceImplicitHeight;
        if (!(cardW > 20) || !(cardH > 20))
            return out;
        const byWs = ({});
        const tls = ToplevelManager.toplevels?.values ?? [];
        for (let i = 0; i < tls.length; i++) {
            const tl = tls[i];
            if (!root.shown(tl))
                continue;
            const addr = `0x${tl.HyprlandToplevel.address}`;
            const raw = root.windowByAddress[addr];
            if (!raw)
                continue;
            const home = WindowBand.homeOf(tl);
            const wsId = home ? root.homeId(tl) : (raw.workspace?.id ?? -1);
            if (wsId < 0)
                continue;
            const mon = HyprlandData.monitors.find(m => m.id == (raw.monitor ?? -1)) ?? root.monitorData;
            const w = Math.min(cardW, Math.max(24, (raw.size?.[0] ?? 400) * root.scale));
            const h = Math.min(cardH, Math.max(20, (raw.size?.[1] ?? 300) * root.scale));
            const rx = Math.max(0, Math.min(cardW - w, ((raw.at?.[0] ?? 0) - (mon?.x ?? 0) - (mon?.reserved?.[0] ?? 0)) * root.scale));
            const ry = Math.max(0, Math.min(cardH - h, ((raw.at?.[1] ?? 0) - (mon?.y ?? 0) - (mon?.reserved?.[1] ?? 0)) * root.scale));
            if (!byWs[wsId])
                byWs[wsId] = [];
            byWs[wsId].push({ addr, rx, ry, w, h, held: home !== null, aspect: (raw.size?.[0] > 0 && raw.size?.[1] > 0) ? (raw.size[0] / raw.size[1]) : 1.45 });
        }
        for (const wsId in byWs) {
            const list = byWs[wsId];
            if (list.length < 2)
                continue;
            let overlaps = false;
            for (let a = 0; a < list.length && !overlaps; a++) {
                for (let b = a + 1; b < list.length; b++) {
                    const A = list[a], B = list[b];
                    const ix = Math.max(0, Math.min(A.rx + A.w, B.rx + B.w) - Math.max(A.rx, B.rx));
                    const iy = Math.max(0, Math.min(A.ry + A.h, B.ry + B.h) - Math.max(A.ry, B.ry));
                    const minArea = Math.max(1, Math.min(A.w * A.h, B.w * B.h));
                    if ((ix * iy) / minArea > 0.20) {
                        overlaps = true;
                        break;
                    }
                }
            }
            if (!overlaps)
                continue;
            list.sort((a, b) => (a.held === b.held ? (a.rx - b.rx) : (a.held ? 1 : -1)));
            const pad = 10;
            const gap = 8;
            const cols = list.length === 2 ? 2 : Math.ceil(Math.sqrt(list.length));
            const rows = Math.ceil(list.length / cols);
            const cellW = Math.max(24, (cardW - pad * 2 - gap * (cols - 1)) / cols);
            const cellH = Math.max(20, (cardH - pad * 2 - gap * (rows - 1)) / rows);
            for (let i = 0; i < list.length; i++) {
                const it = list[i];
                const col = i % cols;
                const row = Math.floor(i / cols);
                let w = cellW;
                let h = w / Math.max(0.5, Math.min(2.6, it.aspect));
                if (h > cellH) {
                    h = cellH;
                    w = h * Math.max(0.5, Math.min(2.6, it.aspect));
                }
                const cx = pad + col * (cellW + gap) + (cellW - w) / 2;
                const cy = pad + row * (cellH + gap) + (cellH - h) / 2;
                out[it.addr] = { x: Math.round(cx), y: Math.round(cy), w: Math.round(w), h: Math.round(h) };
            }
        }
        return out;
    }

    // 0 is the closed notch, 1 the open sheet. The notch's open spring (IslandContent.qml
    // geometryCurve), so the sheet grows out of the notch and settles the way its own sheets do.
    property real openness: 0
    // Closing runs the opening backwards, on the notch's own close (IslandContent: 450 ms,
    // emphasizedDecel, no overshoot), so the sheet goes back into the notch it came out of.
    property bool closing: false
    // set by Overview.qml once the notch is drawn again under the closed sheet
    property bool bodyHidden: false
    signal closed()
    function close() {
        root.closing = true;
        root.openness = 0;
    }
    function reopen() {
        root.captioned = root.switching;
        root.closing = false;
        root.openness = 1;
    }
    Behavior on openness {
        NumberAnimation {
            id: openAnimation
            duration: root.closing ? 450 : Appearance.animationCurves.expressiveDefaultSpatialDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.closing ? Appearance.animationCurves.emphasizedDecel : Appearance.animationCurves.expressiveDefaultSpatial
            onRunningChanged: if (!running && root.closing && root.openness === 0) root.closed()
        }
    }
    Component.onCompleted: {
        root.captioned = root.switching;
        root.openness = 1;
    }

    readonly property var closedGeometry: IslandController.geometryFor("idle")

    readonly property int highlightedWorkspaceId: root.switching && root.choiceWorkspace > 0
        ? root.choiceWorkspace : root.effectiveActiveWorkspaceId

    implicitWidth: root.fullWidth + 2 * root.openFillet
    implicitHeight: root.fullHeight

    DockedRect {
        id: sheet
        visible: !root.bodyHidden
        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        width: root.closedGeometry.w + (root.fullWidth - root.closedGeometry.w) * root.openness
        height: root.closedGeometry.h + (root.fullHeight - root.closedGeometry.h) * root.openness
        edge: "top"
        cornerRadius: root.closedGeometry.r + (root.openRadius - root.closedGeometry.r) * root.openness
        fillet: root.fillet
        // Unified luminous warm frosted panel ground (exact match to Control Center, Dock, Notifications, Lock).
        color: S.DS.panelGround

        // The notch's centre, held still and never faded: exact zero-jump continuity with the closed notch.
        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            width: centreTime.width
            height: root.stripHeight
            z: 2
            S.TText {
                id: centreTime
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: 1
                text: DateTime.time
                size: 16
                wght: 500
                tabular: true
                color: IslandController.contentColor
            }
            S.TGlyph {
                readonly property string glyphName: IslandController.ambientGlyph
                readonly property bool isDot: glyphName === "circle"
                readonly property bool attention: ["fiber_manual_record", "mic", "battery_alert", "circle", "progress_activity", "back_hand", "rate_review"].includes(glyphName)
                x: Math.round(centreTime.width / 2 + root.closedGeometry.w / 2 - 12 - width)
                anchors.verticalCenter: parent.verticalCenter
                visible: glyphName !== ""
                text: glyphName
                filled: isDot
                size: isDot ? 8 : 18
                color: isDot ? S.DS.accent : attention ? S.DS.inkMain : S.DS.inkMeta
            }
        }

        // Content laid out at final size; clips only while animating so dragged tiles cross freely.
        Item {
            id: viewport
            anchors.fill: parent
            clip: openAnimation.running

            Item {
                id: contents
                anchors.horizontalCenter: parent.horizontalCenter
                width: root.fullWidth
                height: root.fullHeight
                opacity: Math.max(0, Math.min(1, (root.openness - 0.4) / 0.4))

                // Left header anchor: architectural mode label + live open window count
                Row {
                    anchors.left: parent.left
                    anchors.leftMargin: root.sidePadding
                    y: Math.round((root.stripHeight - height) / 2)
                    spacing: 8

                    S.TGlyph {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: -1
                        text: root.switching ? "layers" : "space_dashboard"
                        size: 15
                        color: S.DS.inkSec
                    }
                    S.TText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.switching ? "Switch window" : "Spaces"
                        role: "meta"
                        size: 13
                        wght: 540
                        ink: "main"
                    }
                    S.TText {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.totalShownWindows > 0
                        text: `·  ${root.totalShownWindows} open`
                        role: "meta"
                        size: 13
                        wght: 430
                        ink: "meta"
                        tabular: true
                    }
                }

                // Right header anchor: quiet keyboard hints
                Row {
                    anchors.right: parent.right
                    anchors.rightMargin: root.sidePadding
                    y: Math.round((root.stripHeight - height) / 2) + 1
                    spacing: 12

                    S.TText {
                        visible: !root.switching
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Drag to move"
                        role: "meta"
                        size: 13
                        wght: 430
                        ink: "meta"
                    }

                    Row {
                        spacing: 5
                        anchors.verticalCenter: parent.verticalCenter
                        Rectangle {
                            width: escCap.implicitWidth + 10
                            height: 20
                            radius: S.DS.rChip
                            color: S.DS.washWell
                            border.width: 0
                            anchors.verticalCenter: parent.verticalCenter
                            S.TText {
                                id: escCap
                                anchors.centerIn: parent
                                text: "Esc"
                                role: "meta"
                                size: 13
                                wght: 480
                                ink: "sec"
                            }
                        }
                        S.TText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "close"
                            role: "meta"
                            size: 13
                            wght: 430
                            ink: "meta"
                        }
                    }
                }

                // Workspace stage row
                Row {
                    id: workspaceRow
                    x: Math.round((root.fullWidth - root.cardsWidth) / 2)
                    y: root.stripHeight + 14
                    spacing: root.cardGap

                    Repeater {
                        model: ScriptModel {
                            values: root.workspaceIds
                        }
                        delegate: Column {
                            id: column
                            required property int modelData
                            readonly property bool current: column.modelData === root.highlightedWorkspaceId
                            readonly property int winCount: root.windowCountFor(column.modelData)
                            readonly property bool emptySpace: winCount === 0 && !current
                            spacing: root.numeralGap

                            // Architectural workspace header: numeral + count + warm-sand active bar (zero dot slop)
                            Item {
                                width: root.workspaceImplicitWidth
                                height: root.numeralHeight

                                Row {
                                    anchors.left: parent.left
                                    anchors.leftMargin: 2
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 8

                                    S.TText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: String(column.modelData)
                                        role: "meta"
                                        size: 14
                                        wght: column.current ? 600 : 500
                                        tabular: true
                                        ink: column.current ? "accent" : "sec"
                                    }

                                    S.TText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: !column.emptySpace
                                        text: column.winCount === 0 ? "Desktop"
                                            : column.winCount === 1 ? "1 window"
                                            : `${column.winCount} windows`
                                        role: "meta"
                                        size: 13
                                        wght: 430
                                        ink: column.current ? "sec" : "meta"
                                        tabular: true
                                    }
                                }

                                // Quiet close-space control on occupied spaces (visible on hover; closes windows & dismisses space)
                                Item {
                                    id: closeSpaceBtn
                                    visible: !column.emptySpace && column.winCount > 0
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 24
                                    height: 24
                                    opacity: (workspaceArea.containsMouse || closeSpaceArea.containsMouse) ? 1.0 : 0.42
                                    Behavior on opacity { NumberAnimation { duration: S.DS.dur(120) } }

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: 12
                                        color: closeSpaceArea.containsMouse ? Qt.alpha(S.DS.risk, 0.22) : "transparent"
                                        Behavior on color { ColorAnimation { duration: S.DS.dur(100) } }
                                    }
                                    S.TGlyph {
                                        anchors.centerIn: parent
                                        text: "close"
                                        size: 14
                                        color: closeSpaceArea.containsMouse ? S.DS.risk : S.DS.inkMeta
                                    }
                                    MouseArea {
                                        id: closeSpaceArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.closeWorkspace(column.modelData)
                                    }
                                }
                            }

                            // Living desktop card: wallpaper inside G2 squircle with refined accent rim (concentric r=12)
                            Item {
                                id: workspace
                                property int workspaceValue: column.modelData
                                property bool hoveredWhileDragging: false

                                implicitWidth: root.workspaceImplicitWidth
                                implicitHeight: root.workspaceImplicitHeight

                                S.MediaSquircle {
                                    anchors.fill: parent
                                    sourceUrl: S.DS.wallUrl
                                    radius: 12
                                    rimAlpha: 0.0
                                    veilStrength: column.current ? 0.04 : 0.42
                                    selected: workspace.hoveredWhileDragging
                                    ringWidth: workspace.hoveredWhileDragging ? 1.5 : 0.0
                                    ringColor: S.DS.accent
                                    fallbackColor: S.DS.baseCool
                                }

                                // Subtle dark toning scrim: active space shines cleanly, empty/inactive recedes
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: workspace.hoveredWhileDragging ? 1.5 : 0
                                    radius: 12
                                    color: workspace.hoveredWhileDragging
                                        ? Qt.rgba(S.DS.accent.r, S.DS.accent.g, S.DS.accent.b, 0.12)
                                        : workspaceArea.containsMouse
                                            ? Qt.rgba(S.DS.baseCool.r, S.DS.baseCool.g, S.DS.baseCool.b, 0.10)
                                            : Qt.rgba(S.DS.baseCool.r, S.DS.baseCool.g, S.DS.baseCool.b, column.emptySpace ? 0.46 : (column.current ? 0.08 : 0.28))
                                    Behavior on color { ColorAnimation { duration: S.DS.dur(120) } }
                                }

                                // Calm invitation inside the trailing empty space (or drop target caption)
                                Column {
                                    visible: column.emptySpace || workspace.hoveredWhileDragging
                                    anchors.centerIn: parent
                                    spacing: 4
                                    z: 2

                                    S.TGlyph {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: workspace.hoveredWhileDragging ? "move_down" : "add"
                                        size: 20
                                        color: workspace.hoveredWhileDragging ? S.DS.accent
                                            : workspaceArea.containsMouse ? S.DS.inkMain : S.DS.inkMeta
                                    }
                                    S.TText {
                                        visible: root.workspaceImplicitWidth >= 180
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: workspace.hoveredWhileDragging ? `Move to space ${workspace.workspaceValue}` : "New space"
                                        role: "meta"
                                        size: 13
                                        wght: workspace.hoveredWhileDragging ? 540 : 450
                                        ink: workspace.hoveredWhileDragging ? "accent" : (workspaceArea.containsMouse ? "main" : "meta")
                                    }
                                }

                                MouseArea {
                                    id: workspaceArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    acceptedButtons: Qt.LeftButton
                                    onPressed: {
                                        if (root.draggingTargetWorkspace === -1) {
                                            GlobalStates.overviewOpen = false
                                            Hyprland.dispatch(`hl.dsp.focus({ workspace = ${workspace.workspaceValue} })`)
                                        }
                                    }
                                }

                                DropArea {
                                    anchors.fill: parent
                                    onEntered: {
                                        root.draggingTargetWorkspace = workspace.workspaceValue
                                        if (root.draggingFromWorkspace == root.draggingTargetWorkspace) return;
                                        workspace.hoveredWhileDragging = true
                                    }
                                    onExited: {
                                        workspace.hoveredWhileDragging = false
                                        if (root.draggingTargetWorkspace == workspace.workspaceValue) root.draggingTargetWorkspace = -1
                                    }
                                }
                            }
                        }
                    }
                }

                Item { // Windows, over the cards
                    id: windowSpace
                    x: workspaceRow.x
                    y: workspaceRow.y + root.numeralHeight + root.numeralGap
                    width: root.cardsWidth
                    height: root.workspaceImplicitHeight
                    clip: root.draggingFromWorkspace < 0

                    Repeater { // Window repeater
                        model: ScriptModel {
                            values: ToplevelManager.toplevels.values.filter(toplevel => root.shown(toplevel))
                        }
                        delegate: OverviewWindow {
                            id: window
                            required property var modelData
                            property int monitorId: windowData?.monitor ?? -1
                            property var monitor: HyprlandData.monitors.find(m => m.id == monitorId)
                            property var address: `0x${modelData.HyprlandToplevel.address}`
                            toplevel: modelData
                            sheetSettled: !openAnimation.running && !root.closing
                            monitorData: this.monitor
                            scale: root.scale
                            widgetMonitor: HyprlandData.monitors.find(m => m.id == root.monitor?.id)
                            readonly property var home: WindowBand.homeOf(modelData)
                            held: window.home !== null
                            windowData: window.home ? Object.assign({}, root.windowByAddress[address], { "workspace": { "id": root.homeId(modelData) } }) : root.windowByAddress[address]

                            // Offset and bounds on the canvas (clamps floating/minimized windows inside their workspace card)
                            workspaceWidth: root.workspaceImplicitWidth
                            workspaceHeight: root.workspaceImplicitHeight
                            slotRect: root.workspaceLayouts[window.address] ?? null
                            xOffset: (root.workspaceImplicitWidth + root.cardGap) * Math.max(0, root.workspaceIds.indexOf(windowData?.workspace?.id))
                            yOffset: 0

                            chosen: root.switching && window.address === root.choiceAddress
                            dimmed: root.switching && root.choiceData !== null && !window.chosen
                            Binding {
                                target: root
                                property: "ringRect"
                                value: Qt.rect(window.x, window.y, window.width, window.height)
                                when: window.chosen
                            }

                            readonly property real tileRadius: Math.min(S.DS.rThumb, Math.min(targetWindowWidth, targetWindowHeight) / 4)
                            topLeftRadius: tileRadius
                            topRightRadius: tileRadius
                            bottomLeftRadius: tileRadius
                            bottomRightRadius: tileRadius

                            onCloseRequested: {
                                if (!windowData) return;
                                Hyprland.dispatch(`hl.dsp.window.close({ window = "address:${windowData.address}" })`);
                            }

                            Timer {
                                id: updateWindowPosition
                                interval: Config.options.hacks.arbitraryRaceConditionDelay
                                repeat: false
                                running: false
                                // Back to its place as a binding, not a plain write: a write ends the binding for good and the
                                // tile would stop following its window when Hyprland's data changes. The tile's own place, which
                                // scales a window from a monitor of another size to this one's cards.
                                onTriggered: {
                                    window.x = Qt.binding(() => Math.round(window.initX))
                                    window.y = Qt.binding(() => Math.round(window.initY))
                                }
                            }

                            z: Drag.active ? root.windowDraggingZ : (root.windowZ + (window.chosen ? 10 : 0) + (windowData?.floating ? 1 : 0) + (windowData?.fullscreen ? 2 : 0))
                            Drag.hotSpot.x: width / 2
                            Drag.hotSpot.y: height / 2
                            MouseArea {
                                id: dragArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: window.Drag.active ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                                onEntered: hovered = true
                                onExited: hovered = false
                                acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                                // a hidden window is not moved: a click sends it back, to the place the band keeps for it
                                drag.target: window.held ? null : parent
                                onPressed: (mouse) => {
                                    if (mouse.button !== Qt.LeftButton || window.held || !window.windowData)
                                        return;
                                    root.draggingFromWorkspace = window.windowData.workspace?.id ?? -1;
                                    window.pressed = true;
                                    window.Drag.active = true;
                                    window.Drag.source = window;
                                    window.Drag.hotSpot.x = mouse.x;
                                    window.Drag.hotSpot.y = mouse.y;
                                }
                                onCanceled: {
                                    window.pressed = false;
                                    window.Drag.active = false;
                                    root.draggingFromWorkspace = -1;
                                    root.draggingTargetWorkspace = -1;
                                    updateWindowPosition.restart();
                                }
                                onReleased: (mouse) => {
                                    if (mouse.button !== Qt.LeftButton || window.held)
                                        return;
                                    const targetWorkspace = root.draggingTargetWorkspace;
                                    window.pressed = false;
                                    window.Drag.active = false;
                                    root.draggingFromWorkspace = -1;
                                    root.draggingTargetWorkspace = -1;
                                    const data = window.windowData;
                                    if (!data) {
                                        updateWindowPosition.restart();
                                        return;
                                    }
                                    const currentWorkspace = data.workspace?.id ?? -1;
                                    if (targetWorkspace !== -1 && targetWorkspace !== currentWorkspace) {
                                        Hyprland.dispatch(`hl.dsp.window.move({ workspace = ${targetWorkspace}, follow = false, window = "address:${data.address}" })`);
                                        updateWindowPosition.restart();
                                        return;
                                    }
                                    // Dropping outside any workspace card snaps cleanly back; tiled windows also return to their slot
                                    if (targetWorkspace === -1 || !data.floating || !window.monitorData) {
                                        updateWindowPosition.restart();
                                        return;
                                    }
                                    // a click, or a drag that went nowhere, leaves the floating window where it is
                                    if (Math.abs(window.x - window.initX) < 1 && Math.abs(window.y - window.initY) < 1) {
                                        updateWindowPosition.restart();
                                        return;
                                    }
                                    // the tile's place undone: card pixels to layout pixels, clamped to the target monitor's work area
                                    const mon = window.monitorData;
                                    const res = mon.reserved ?? [0, 0, 0, 0];
                                    const monScale = Math.max(0.5, mon.scale ?? 1);
                                    const rotated = ((mon.transform ?? 0) & 1) === 1;
                                    const logicalW = (rotated ? (mon.height ?? 0) : (mon.width ?? 0)) / monScale;
                                    const logicalH = (rotated ? (mon.width ?? 0) : (mon.height ?? 0)) / monScale;
                                    const minX = (mon.x ?? 0) + (res[0] ?? 0);
                                    const minY = (mon.y ?? 0) + (res[1] ?? 0);
                                    const winW = data.size?.[0] ?? 0;
                                    const winH = data.size?.[1] ?? 0;
                                    const maxX = Math.max(minX, (mon.x ?? 0) + logicalW - (res[2] ?? 0) - winW);
                                    const maxY = Math.max(minY, (mon.y ?? 0) + logicalH - (res[3] ?? 0) - winH);
                                    const denomX = window.widthRatio * root.scale;
                                    const denomY = window.heightRatio * root.scale;
                                    if (denomX > 0 && denomY > 0) {
                                        const rawX = minX + (window.x - window.xOffset) / denomX;
                                        const rawY = minY + (window.y - window.yOffset) / denomY;
                                        const layoutX = Math.max(minX, Math.min(maxX, rawX));
                                        const layoutY = Math.max(minY, Math.min(maxY, rawY));
                                        Hyprland.dispatch(`hl.dsp.window.move({ x = "${Math.round(layoutX)}", y = "${Math.round(layoutY)}", window = "address:${data.address}" })`);
                                    }
                                    updateWindowPosition.restart();
                                }
                                onClicked: (event) => {
                                    if (!windowData) return;

                                    if (event.button === Qt.LeftButton) {
                                        root.choose(windowData.address, window.held)
                                        event.accepted = true
                                    } else if (event.button === Qt.MiddleButton) {
                                        Hyprland.dispatch(`hl.dsp.window.close({ window = "address:${windowData.address}" })`)
                                        event.accepted = true
                                    }
                                }
                            }
                        }
                    }

                    // Smooth gliding Alt+Tab selection ring (Stratum single-pass warm-sand focus frame)
                    Rectangle {
                        id: choiceRing
                        visible: root.switching && root.choiceData !== null && root.ringRect.width > 0 && root.ringRect.height > 0
                        x: root.ringRect.x - 3
                        y: root.ringRect.y - 3
                        width: root.ringRect.width + 6
                        height: root.ringRect.height + 6
                        radius: Math.min(S.DS.rThumb, Math.min(root.ringRect.width, root.ringRect.height) / 4) + 3
                        color: "transparent"
                        border.width: 2
                        border.color: S.DS.accent
                        z: root.windowDraggingZ + 1
                        Behavior on x { animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this) }
                        Behavior on y { animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this) }
                        Behavior on width { animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this) }
                        Behavior on height { animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this) }
                    }
                }

                // Elevated Alt+Tab caption capsule: chosen app icon + full title + space badge
                Item {
                    visible: root.captioned
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: windowSpace.y + root.workspaceImplicitHeight + 14
                    width: Math.min(captionRow.implicitWidth + 24, root.fullWidth - 2 * root.sidePadding)
                    height: 34

                    S.MaterialSurface {
                        anchors.fill: parent
                        role: 0
                        radius: S.DS.rControl
                        fillColor: S.DS.washWell
                        edgeColor: "transparent"
                    }

                    Row {
                        id: captionRow
                        anchors.centerIn: parent
                        spacing: 9

                        Image {
                            visible: root.choiceIcon.length > 0
                            width: 18
                            height: 18
                            anchors.verticalCenter: parent.verticalCenter
                            source: root.choiceIcon
                            sourceSize: Qt.size(36, 36)
                            smooth: true
                            mipmap: true
                            asynchronous: true
                        }
                        S.TGlyph {
                            visible: root.choiceIcon.length === 0
                            anchors.verticalCenter: parent.verticalCenter
                            text: "layers"
                            size: 16
                            color: S.DS.accent
                        }

                        S.TText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.choiceCaption
                            role: "row"
                            size: 14
                            wght: 520
                            ink: "main"
                            elide: Text.ElideRight
                            width: Math.min(implicitWidth, root.fullWidth * 0.56)
                        }

                        S.TText {
                            visible: root.choiceWorkspace > 0
                            anchors.verticalCenter: parent.verticalCenter
                            text: `·  Space ${root.choiceWorkspace}`
                            role: "meta"
                            size: 13
                            wght: 430
                            ink: "meta"
                            tabular: true
                        }
                    }
                }
            }
        }
    }
}
