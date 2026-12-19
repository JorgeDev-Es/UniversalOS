import QtQuick
import Quickshell
import qs.modules.common.functions
import qs.modules.stratum as S

/**
 * Spatial swarm topology + weighted handoff ledger for Antigravity Swarms in Praxis.
 * Stratum Arena visual language: Plane 0 warm sheet, borderless tonal washes, APCA typography,
 * Ceramic Alabaster active emphasis, and zero decorative borders or extra accent strips.
 */
Column {
    id: sg
    property var swarm: null
    property var allMembers: []
    property var workers: []
    property var retired: []
    property var roleWorkers: []
    property var coordinator: null
    property var boardMessages: []
    property color accentInk: S.DS.accent
    property color alertInk: S.DS.risk
    property real now: Date.now()
    property string selectedMember: ""
    property int selectedSeq: 0
    property bool showRetired: sg.workers.length === 0 && sg.retired.length > 0
    property bool showSupport: false
    property bool showAllFlows: false
    property string hoveredMember: ""

    signal openAgent(string agentId)
    signal filterBoard(string memberName)
    signal jumpToSeq(int seq)

    width: parent ? parent.width : 416
    spacing: 12

    readonly property string focusMember: sg.hoveredMember.length > 0 ? sg.hoveredMember : sg.selectedMember
    readonly property int headSeq: sg.swarm?.head ?? 0
    readonly property string homeDir: Quickshell.env("HOME") ?? ""
    readonly property color alertWash: Qt.rgba(Qt.color(sg.alertInk).r, Qt.color(sg.alertInk).g, Qt.color(sg.alertInk).b, 0.12)
    readonly property color alertHover: Qt.rgba(Qt.color(sg.alertInk).r, Qt.color(sg.alertInk).g, Qt.color(sg.alertInk).b, 0.18)

    function cleanShort(s) {
        let out = String(s ?? "");
        if (sg.homeDir.length) out = out.split(sg.homeDir + "/").join("~/");
        return out
            .replace(/~\/dev\/tacit-fix\//g, "")
            .replace(/`|\*\*/g, "")
            .replace(/\b([0-9a-f]{7})[0-9a-f]{33}\b/g, "$1")
            .replace(/\s*\([^()]{24,}\)/g, "")
            .replace(/\s*\(`?[0-9a-f]{7,10}`?(?:,\s*`?[0-9a-f]{7,10}`?)+\)/g, "")
            .replace(/\s+([,.;:])/g, "$1")
            .trim();
    }

    function memberByName(n) {
        return sg.allMembers.find(m => m.name === n) ?? null;
    }

    function isStarting(m) {
        return !!m && m.state === "running" && (m.steps ?? 0) === 0 && (m.posts ?? 0) === 0;
    }

    function stateWord(m) {
        if (!m) return "";
        if (sg.isStarting(m)) return "Starting";
        if (m.state === "running") return "Working";
        if (m.state === "failed") {
            if (m.failure?.kind === "quota") return "Limit reached";
            if (m.failure?.kind === "stuck") {
                const since = m.failure?.since ?? 0;
                if (since > 0) {
                    const mins = Math.max(1, Math.round(Math.max(0, sg.now - since) / 60000));
                    return mins < 60 ? `Paused ${mins}m` : `Paused ${Math.floor(mins / 60)}h ${mins % 60}m`;
                }
                return "Paused";
            }
            return "Stopped";
        }
        if (m.state === "done") return "Finished";
        if (m.swarmStatus === "killed") return "Earlier";
        return "Waiting";
    }

    // Aggregate directional handoff edges from swarm.edges (backend) or boardMessages/relay fallback
    readonly property var allEdges: {
        const raw = sg.swarm?.edges;
        if (Array.isArray(raw) && raw.length > 0) return raw;
        const map = {};
        const addEdge = (from, to, seq, ts, done, summary) => {
            if (!from || !to || from === to) return;
            const k = `${from}\u0000${to}`;
            const cur = map[k] ?? { from, to, count: 0, lastSeq: 0, lastTs: 0, done: false, lastSummary: "" };
            cur.count += 1;
            if ((seq ?? 0) >= cur.lastSeq) {
                cur.lastSeq = seq ?? 0;
                cur.lastTs = ts ?? 0;
                cur.done = !!done;
                if (summary && summary.length) cur.lastSummary = summary;
            }
            map[k] = cur;
        };
        const msgs = sg.boardMessages ?? [];
        if (msgs.length > 0) {
            for (const m of msgs) {
                if (m.kind === "control" || m.roleOnly) continue;
                const recips = Array.isArray(m.to) && m.to.length > 0 ? m.to : (m.mentions ?? []);
                for (const r of recips) addEdge(m.agent, r, m.seq, m.ts, m.done, m.summary || m.body || m.text || "");
            }
        } else {
            for (const r of (sg.swarm?.relay ?? [])) {
                for (const t of (r.to ?? [])) addEdge(r.from, t, r.seq, r.ts, r.done, r.summary || "");
            }
        }
        return Object.values(map).sort((a, b) => (b.lastSeq - a.lastSeq) || (b.count - a.count));
    }

    // Group flows sharing (from, lastSeq) so multi-recipient broadcasts never duplicate
    readonly property var groupedFlows: {
        const list = sg.selectedMember.length > 0
            ? sg.allEdges.filter(e => e.from === sg.selectedMember || e.to === sg.selectedMember)
            : sg.allEdges;
        const out = [];
        const byFromSeq = {};
        for (const e of list) {
            const k = `${e.from}#${e.lastSeq}`;
            if (byFromSeq[k]) {
                const g = byFromSeq[k];
                if (!g.tos.includes(e.to)) g.tos.push(e.to);
                g.count = Math.max(g.count, e.count);
                g.totalCount += e.count;
            } else {
                const g = {
                    from: e.from,
                    tos: [e.to],
                    count: e.count,
                    totalCount: e.count,
                    lastSeq: e.lastSeq,
                    lastTs: e.lastTs,
                    done: !!e.done,
                    lastSummary: e.lastSummary ?? ""
                };
                byFromSeq[k] = g;
                out.push(g);
            }
        }
        return out;
    }

    readonly property int maxEdgeCount: {
        let best = 1;
        for (const e of sg.allEdges) if ((e.count ?? 0) > best) best = e.count;
        return best;
    }

    // Two-column architectural split: Builders/Worktrees (Left) <-> Verifiers/Reviewers (Right)
    readonly property var workerColumns: {
        const activeNames = new Set(sg.workers.map(w => w.name));
        const primaries = sg.workers.filter(w => !w.addedBy || w.addedBy === "coordinator" || !activeNames.has(w.addedBy));
        const isReviewer = m => /(verif|review|audit|skeptic|check|qa)/i.test(m.name ?? "");
        const isWorktree = m => m.workspaceMode === "share" || m.workspaceMode === "branch";
        const rank = m => m.state === "failed" ? 0 : (m.state === "running" && !sg.isStarting(m)) ? 1 : m.state === "done" ? 2 : sg.isStarting(m) ? 4 : 3;
        let left = primaries.filter(m => isWorktree(m) && !isReviewer(m));
        let right = primaries.filter(m => !left.includes(m));
        if (left.length === 0 || right.length === 0) {
            left = primaries.filter(m => !isReviewer(m));
            right = primaries.filter(m => isReviewer(m));
        }
        if (left.length === 0 || right.length === 0) {
            const sorted = primaries.slice().sort((a, b) => rank(a) - rank(b) || (b.posts ?? 0) - (a.posts ?? 0));
            const half = Math.ceil(sorted.length / 2);
            left = sorted.slice(0, half);
            right = sorted.slice(half);
        } else {
            left.sort((a, b) => rank(a) - rank(b) || (b.posts ?? 0) - (a.posts ?? 0));
            right.sort((a, b) => (b.posts ?? 0) - (a.posts ?? 0) || rank(a) - rank(b));
        }
        return { left, right };
    }
    readonly property var helperWorkers: {
        const activeNames = new Set(sg.workers.map(w => w.name));
        return sg.workers.filter(w => w.addedBy && w.addedBy !== "coordinator" && activeNames.has(w.addedBy));
    }

    readonly property var layout: {
        const W = Math.max(320, sg.width);
        const outerGutter = 6;
        const midGap = 14;
        const colW = Math.min(200, Math.max(136, Math.floor((W - outerGutter * 2 - midGap) / 2)));
        const leftX = outerGutter;
        const rightX = W - outerGutter - colW;
        const nodeH = 34;
        const coordW = Math.min(198, W - outerGutter * 2);
        const coordH = 32;
        const topGap = 52;
        const rowGap = 64;
        const nodes = [];
        const byName = {};
        let y = 18;

        const place = (m, x, py, w, h, tier, col, row) => {
            const n = {
                m, name: m.name, x, y: py, w, h,
                cx: x + w / 2, cy: py + h / 2,
                tier, col, row
            };
            nodes.push(n);
            byName[m.name] = n;
        };

        if (sg.coordinator) {
            place(sg.coordinator, Math.round((W - coordW) / 2), y, coordW, coordH, 0, -1, 0);
            y += coordH + topGap;
        }

        const L = sg.workerColumns.left;
        const R = sg.workerColumns.right;
        const rows = Math.max(L.length, R.length);
        for (let r = 0; r < rows; r++) {
            if (r < L.length && r < R.length) {
                place(L[r], leftX, y, colW, nodeH, 1, 0, r);
                place(R[r], rightX, y, colW, nodeH, 1, 1, r);
            } else if (r < L.length) {
                const w = Math.min(colW + 14, W - outerGutter * 2);
                place(L[r], Math.round((W - w) / 2), y, w, nodeH, 1, -1, r);
            } else if (r < R.length) {
                const w = Math.min(colW + 14, W - outerGutter * 2);
                place(R[r], Math.round((W - w) / 2), y, w, nodeH, 1, -1, r);
            }
            y += nodeH + rowGap;
        }

        const placePairs = (list, tier) => {
            for (let i = 0; i < list.length; i += 2) {
                const pair = list.slice(i, i + 2);
                if (pair.length === 1) {
                    const w = Math.min(colW + 14, W - outerGutter * 2);
                    place(pair[0], Math.round((W - w) / 2), y, w, nodeH, tier, -1, i);
                } else {
                    place(pair[0], leftX, y, colW, nodeH, tier, 0, i);
                    place(pair[1], rightX, y, colW, nodeH, tier, 1, i);
                }
                y += nodeH + rowGap;
            }
        };

        if (sg.helperWorkers.length > 0) placePairs(sg.helperWorkers, 2);
        if (sg.showSupport && sg.roleWorkers.length > 0) placePairs(sg.roleWorkers, 3);

        let retiredSepY = -1;
        if (sg.showRetired && sg.retired.length > 0) {
            if (nodes.length > (sg.coordinator ? 1 : 0)) {
                retiredSepY = y - Math.round(rowGap / 2) + 2;
                y += 16;
            }
            placePairs(sg.retired, 4);
        }

        const stageH = Math.max(120, y - rowGap + 20);
        return { nodes, byName, stageH, retiredSepY, centerX: W / 2, stageW: W, outerGutter };
    }

    readonly property var visibleEdges: {
        const map = sg.layout.byName;
        return sg.allEdges.filter(e => map[e.from] && map[e.to]);
    }
    readonly property int newestEdgeSeq: {
        let best = 0;
        for (const e of sg.visibleEdges) if ((e.lastSeq ?? 0) > best) best = e.lastSeq;
        return best;
    }
    readonly property int activeEdgeSeq: sg.selectedSeq > 0 ? sg.selectedSeq : sg.newestEdgeSeq
    readonly property var activeEndpoints: {
        const set = {};
        if (sg.focusMember.length > 0) {
            set[sg.focusMember] = true;
            for (const e of sg.visibleEdges) {
                if (e.from === sg.focusMember || e.to === sg.focusMember) { set[e.from] = true; set[e.to] = true; }
            }
            return set;
        }
        for (const e of sg.visibleEdges) {
            if (e.lastSeq > 0 && e.lastSeq === sg.activeEdgeSeq) {
                set[e.from] = true;
                set[e.to] = true;
            }
        }
        return set;
    }

    readonly property var shownFlows: sg.showAllFlows ? sg.groupedFlows : sg.groupedFlows.slice(0, 8)

    onLayoutChanged: Qt.callLater(() => graphCanvas.requestPaint())
    onVisibleEdgesChanged: Qt.callLater(() => graphCanvas.requestPaint())
    onFocusMemberChanged: Qt.callLater(() => graphCanvas.requestPaint())
    onActiveEdgeSeqChanged: Qt.callLater(() => graphCanvas.requestPaint())
    onShowRetiredChanged: Qt.callLater(() => graphCanvas.requestPaint())
    onShowSupportChanged: Qt.callLater(() => graphCanvas.requestPaint())
    onAccentInkChanged: Qt.callLater(() => graphCanvas.requestPaint())
    onAlertInkChanged: Qt.callLater(() => graphCanvas.requestPaint())

    Connections {
        target: S.DS
        function onDarkModeChanged() { Qt.callLater(() => graphCanvas.requestPaint()); }
    }

    // ── Team map heading + scope controls + spatial stage ──
    Column {
        width: parent.width
        spacing: 8
        Item {
            width: parent.width
            height: 28
            S.TText {
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                text: "Team map"
                textFormat: Text.PlainText
                role: "section"
                size: 14
                wght: 560
                ink: "sec"
            }
            Row {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: 6
                Item {
                    visible: sg.retired.length > 0
                    width: retLbl.implicitWidth + 16
                    height: 26
                    Rectangle {
                        anchors.fill: parent
                        radius: S.DS.rControl
                        color: sg.showRetired ? S.DS.washActive : retArea.containsMouse ? S.DS.washHover : S.DS.washSubtle
                        Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                    }
                    S.TText {
                        id: retLbl
                        anchors.centerIn: parent
                        text: sg.showRetired ? `Earlier · ${sg.retired.length}` : `Show earlier · ${sg.retired.length}`
                        role: "meta"
                        size: 13
                        wght: sg.showRetired ? 540 : 440
                        ink: sg.showRetired ? "accent" : retArea.containsMouse ? "main" : "sec"
                    }
                    MouseArea {
                        id: retArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: sg.showRetired = !sg.showRetired
                    }
                }
                Item {
                    visible: sg.roleWorkers.length > 0
                    width: supLbl.implicitWidth + 16
                    height: 26
                    Rectangle {
                        anchors.fill: parent
                        radius: S.DS.rControl
                        color: sg.showSupport ? S.DS.washActive : supArea.containsMouse ? S.DS.washHover : S.DS.washSubtle
                        Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                    }
                    S.TText {
                        id: supLbl
                        anchors.centerIn: parent
                        text: sg.showSupport ? `Background · ${sg.roleWorkers.length}` : `Show background · ${sg.roleWorkers.length}`
                        role: "meta"
                        size: 13
                        wght: sg.showSupport ? 540 : 440
                        ink: sg.showSupport ? "accent" : supArea.containsMouse ? "main" : "sec"
                    }
                    MouseArea {
                        id: supArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: sg.showSupport = !sg.showSupport
                    }
                }
                Item {
                    visible: sg.selectedMember.length > 0 || sg.selectedSeq > 0
                    width: clrLbl.implicitWidth + 16
                    height: 26
                    Rectangle {
                        anchors.fill: parent
                        radius: S.DS.rControl
                        color: clrArea.containsMouse ? S.DS.washHover : S.DS.washSubtle
                        Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                    }
                    S.TText {
                        id: clrLbl
                        anchors.centerIn: parent
                        text: "Show all"
                        role: "meta"
                        size: 13
                        ink: clrArea.containsMouse ? "main" : "sec"
                    }
                    MouseArea {
                        id: clrArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { sg.selectedMember = ""; sg.selectedSeq = 0; }
                    }
                }
            }
        }

        // ── Spatial Team Stage ───────────────────────────────────────────────
        Item {
            id: stage
            width: parent.width
            height: sg.layout.stageH

            Rectangle {
                anchors.fill: parent
                radius: S.DS.rGroup
                color: S.DS.washTray
            }

            MouseArea {
                anchors.fill: parent
                onClicked: { sg.selectedMember = ""; sg.selectedSeq = 0; }
            }

            Item {
                visible: sg.layout.retiredSepY > 0
                x: 14
                y: Math.max(0, sg.layout.retiredSepY - 9)
                width: parent.width - 28
                height: 18
                S.TText {
                    id: retBandLbl
                    anchors.centerIn: parent
                    text: "Earlier"
                    role: "meta"
                    size: 13
                    wght: 520
                    ink: "meta"
                }
            }

            Canvas {
                id: graphCanvas
                anchors.fill: parent
                antialiasing: true
                renderStrategy: Canvas.Cooperative

                function rgbaStr(c, a) {
                    const col = Qt.color(c);
                    return `rgba(${Math.round(col.r * 255)}, ${Math.round(col.g * 255)}, ${Math.round(col.b * 255)}, ${a.toFixed(3)})`;
                }

                function drawCubicArrow(ctx, x1, y1, c1x, c1y, c2x, c2y, x2, y2, strokeStyle, lineW) {
                    ctx.save();
                    ctx.strokeStyle = strokeStyle;
                    ctx.fillStyle = strokeStyle;
                    ctx.lineWidth = lineW;
                    ctx.lineCap = "round";
                    const tx = x2 - c2x;
                    const ty = y2 - c2y;
                    const len = Math.max(1, Math.hypot(tx, ty));
                    const ux = tx / len;
                    const uy = ty / len;
                    const tipX = x2 - ux * 4.0;
                    const tipY = y2 - uy * 4.0;
                    const headLen = Math.max(7.2, Math.min(10.0, lineW * 2.4 + 4.0));
                    const lineEndX = tipX - ux * (headLen * 0.65);
                    const lineEndY = tipY - uy * (headLen * 0.65);

                    ctx.beginPath();
                    ctx.moveTo(x1, y1);
                    ctx.bezierCurveTo(c1x, c1y, c2x, c2y, lineEndX, lineEndY);
                    ctx.stroke();

                    const ang = Math.atan2(ty, tx);
                    ctx.beginPath();
                    ctx.moveTo(tipX, tipY);
                    ctx.lineTo(tipX - headLen * Math.cos(ang - 0.42), tipY - headLen * Math.sin(ang - 0.42));
                    ctx.lineTo(tipX - headLen * Math.cos(ang + 0.42), tipY - headLen * Math.sin(ang + 0.42));
                    ctx.closePath();
                    ctx.fill();
                    ctx.restore();
                }

                function routeEdge(a, b, hasReverse, stageW) {
                    const sameRow = Math.abs(a.cy - b.cy) < 12;
                    const sameCol = Math.abs(a.cx - b.cx) < 16;

                    if (sameRow) {
                        const goRight = b.cx > a.cx;
                        const x1 = goRight ? (a.x + a.w) : a.x;
                        const x2 = goRight ? b.x : (b.x + b.w);
                        const yOff = hasReverse ? (goRight ? 6 : -6) : 0;
                        const y1 = a.cy + yOff;
                        const y2 = b.cy + yOff;
                        const mx = (x1 + x2) / 2;
                        const arcLift = hasReverse ? (goRight ? 10 : -26) : -14;
                        return { x1, y1, c1x: mx, c1y: y1 + arcLift, c2x: mx, c2y: y2 + arcLift, x2, y2, midX: mx, midY: (y1 + y2) / 2 + arcLift * 0.72 };
                    }
                    if (a.tier === 0 && b.row === 0 && b.tier === 1) {
                        const goRight = b.cx > a.cx;
                        const x1 = a.cx + (goRight ? 54 : -54);
                        const y1 = a.y + a.h;
                        const x2 = b.cx + (goRight ? 10 : -10) + (hasReverse ? (goRight ? 7 : -7) : 0);
                        const y2 = b.y;
                        return { x1, y1, c1x: x1 + (goRight ? 14 : -14), c1y: y1 + 16, c2x: x2, c2y: y2 - 16, x2, y2, midX: (x1 + x2) / 2, midY: (y1 + y2) / 2 };
                    }
                    if (b.tier === 0 && a.row === 0 && a.tier === 1) {
                        const fromRight = a.cx > b.cx;
                        const x1 = a.cx + (fromRight ? -10 : 10) + (hasReverse ? (fromRight ? -7 : 7) : 0);
                        const y1 = a.y;
                        const x2 = b.cx + (fromRight ? 34 : -34);
                        const y2 = b.y + b.h;
                        return { x1, y1, c1x: x1, c1y: y1 - 16, c2x: x2 + (fromRight ? 10 : -10), c2y: y2 + 16, x2, y2, midX: (x1 + x2) / 2, midY: (y1 + y2) / 2 };
                    }
                    if (a.tier === 0 && b.y - (a.y + a.h) > 80) {
                        const goLeft = b.col === 0;
                        const gutterX = goLeft ? 14 : (stageW - 14);
                        const x1 = goLeft ? a.x : (a.x + a.w);
                        const y1 = a.cy + (hasReverse ? -3 : 0);
                        const x2 = goLeft ? b.x : (b.x + b.w);
                        const y2 = b.cy + (hasReverse ? 4 : 0);
                        return { x1, y1, c1x: gutterX, c1y: y1, c2x: gutterX, c2y: y2, x2, y2, midX: gutterX, midY: (y1 + y2) / 2 };
                    }
                    if (b.tier === 0 && a.y - (b.y + b.h) > 80) {
                        const fromLeft = a.col === 0;
                        const gutterX = fromLeft ? 20 : (stageW - 20);
                        const x1 = fromLeft ? a.x : (a.x + a.w);
                        const y1 = a.cy - 4;
                        const x2 = fromLeft ? b.x : (b.x + b.w);
                        const y2 = b.cy + 4;
                        return { x1, y1, c1x: gutterX, c1y: y1, c2x: gutterX, c2y: y2, x2, y2, midX: gutterX, midY: (y1 + y2) / 2 };
                    }
                    if (sameCol) {
                        const goDown = b.cy > a.cy;
                        const xOff = hasReverse ? (goDown ? -18 : 18) : 0;
                        const x1 = a.cx + xOff;
                        const x2 = b.cx + xOff;
                        const y1 = goDown ? (a.y + a.h) : a.y;
                        const y2 = goDown ? b.y : (b.y + b.h);
                        const my = (y1 + y2) / 2;
                        return { x1, y1, c1x: x1, c1y: my, c2x: x2, c2y: my, x2, y2, midX: x1, midY: my };
                    }
                    const goDown = b.cy > a.cy;
                    const goRight = b.cx > a.cx;
                    const portShift = hasReverse ? (goDown ? -8 : 8) : 0;
                    const x1 = a.cx + (goRight ? 36 : -36) + portShift;
                    const y1 = goDown ? (a.y + a.h) : a.y;
                    const x2 = b.cx + (goRight ? -36 : 36) + portShift;
                    const y2 = goDown ? b.y : (b.y + b.h);
                    const my = (y1 + y2) / 2;
                    return { x1, y1, c1x: x1, c1y: my, c2x: x2, c2y: my, x2, y2, midX: (x1 + x2) / 2, midY: my };
                }

                onPaint: {
                    const ctx = getContext("2d");
                    ctx.clearRect(0, 0, width, height);
                    const byName = sg.layout.byName;
                    const edges = sg.visibleEdges;
                    const focus = sg.focusMember;
                    const primary = sg.accentInk;
                    const sec = S.DS.inkSec;
                    const meta = S.DS.inkMeta;
                    const alert = sg.alertInk;
                    const divider = S.DS.inkFaint;

                    const hasAnyEdge = {};
                    for (const e of edges) { hasAnyEdge[e.from] = true; hasAnyEdge[e.to] = true; }
                    for (const n of sg.layout.nodes) {
                        if (n.tier === 0) continue;
                        const parentName = n.m.forkedFrom || n.m.addedBy || "coordinator";
                        const p = byName[parentName];
                        if (!p) continue;
                        const isHelperOrFork = parentName !== "coordinator" || (n.m.forkedFrom ?? "").length > 0;
                        if (!isHelperOrFork && hasAnyEdge[n.name]) continue;
                        const r = routeEdge(p, n, false, sg.layout.stageW);
                        const dim = focus.length > 0 && focus !== n.name && focus !== parentName;
                        ctx.save();
                        ctx.strokeStyle = rgbaStr(isHelperOrFork ? primary : S.DS.inkSec, dim ? 0.16 : isHelperOrFork ? 0.72 : 0.56);
                        ctx.lineWidth = isHelperOrFork ? 1.5 : 1.25;
                        ctx.setLineDash([4, 4]);
                        ctx.beginPath();
                        ctx.moveTo(r.x1, r.y1);
                        ctx.bezierCurveTo(r.c1x, r.c1y, r.c2x, r.c2y, r.x2, r.y2);
                        ctx.stroke();
                        ctx.restore();
                    }

                    const pairSet = {};
                    for (const e of edges) pairSet[`${e.from}\u0000${e.to}`] = true;
                    const hasExplicitFocus = focus.length > 0 || sg.selectedSeq > 0;
                    const maxC = Math.max(1, sg.maxEdgeCount);
                    const ordered = edges.slice().sort((a, b) => {
                        const aTop = (a.lastSeq === sg.activeEdgeSeq) || (focus.length > 0 && (a.from === focus || a.to === focus));
                        const bTop = (b.lastSeq === sg.activeEdgeSeq) || (focus.length > 0 && (b.from === focus || b.to === focus));
                        return (aTop ? 1 : 0) - (bTop ? 1 : 0) || (a.count - b.count);
                    });

                    for (const e of ordered) {
                        const a = byName[e.from];
                        const b = byName[e.to];
                        if (!a || !b) continue;
                        const hasRev = !!pairSet[`${e.to}\u0000${e.from}`];
                        const r = routeEdge(a, b, hasRev, sg.layout.stageW);
                        const isActiveSeq = e.lastSeq > 0 && e.lastSeq === sg.activeEdgeSeq;
                        const touchesFocus = focus.length > 0 && (e.from === focus || e.to === focus);
                        const isHero = touchesFocus || (focus.length === 0 && isActiveSeq);
                        const touchesStall = a.m.state === "failed" || b.m.state === "failed";
                        const dimmed = hasExplicitFocus && !isHero;
                        const ratio = Math.min(1, (e.count ?? 1) / maxC);

                        let col = ratio >= 0.55 ? sec : meta;
                        let alpha = 0.20 + ratio * 0.36;
                        let lw = 1.05 + ratio * 1.65;

                        if (dimmed) {
                            alpha = 0.11;
                            lw = 1.0;
                        } else if (isHero) {
                            col = touchesStall ? alert : primary;
                            alpha = 0.96;
                            lw = 2.8;
                        } else if (touchesStall) {
                            col = alert;
                            alpha = 0.50;
                        }

                        drawCubicArrow(ctx, r.x1, r.y1, r.c1x, r.c1y, r.c2x, r.c2y, r.x2, r.y2, rgbaStr(col, alpha), lw);
                    }
                }
            }

            // Floating update badge above the highlighted link (single borderless surface)
            Rectangle {
                id: heroHalo
                readonly property var heroEdge: {
                    if (sg.focusMember.length > 0) return null;
                    return sg.visibleEdges.find(e => e.lastSeq > 0 && e.lastSeq === sg.activeEdgeSeq) ?? null;
                }
                readonly property var pos: {
                    const e = heroHalo.heroEdge;
                    if (!e) return null;
                    const a = sg.layout.byName[e.from];
                    const b = sg.layout.byName[e.to];
                    if (!a || !b) return null;
                    const hasRev = sg.visibleEdges.some(x => x.from === e.to && x.to === e.from);
                    const r = graphCanvas.routeEdge(a, b, hasRev, sg.layout.stageW);
                    const sameRow = Math.abs(a.cy - b.cy) < 12;
                    return { x: Math.round(r.midX - width / 2), y: Math.round(r.midY - height / 2 - (sameRow ? 14 : 0)) };
                }
                visible: !!heroHalo.pos
                x: heroHalo.pos ? heroHalo.pos.x : 0
                y: heroHalo.pos ? heroHalo.pos.y : 0
                width: heroBadgeLbl.implicitWidth + 16
                height: 24
                radius: S.DS.rPill
                color: S.DS.bgElevated
                S.TText {
                    id: heroBadgeLbl
                    anchors.centerIn: parent
                    text: heroHalo.heroEdge ? `#${heroHalo.heroEdge.lastSeq}` : ""
                    role: "meta"
                    size: 13
                    wght: 600
                    tabular: true
                    color: sg.accentInk
                }
            }

            // Capsule member nodes (borderless tonal hierarchy — zero 1px outlines)
            Repeater {
                model: sg.layout.nodes
                Item {
                    id: nodeCard
                    required property var modelData
                    readonly property var m: modelData.m
                    readonly property bool isStalled: m.state === "failed"
                    readonly property bool isStarting: sg.isStarting(m)
                    readonly property bool isWorking: m.state === "running" && !isStarting
                    readonly property bool isDone: m.state === "done"
                    readonly property bool isRetired: m.swarmStatus === "killed"
                    readonly property bool isSelected: sg.selectedMember === m.name
                    readonly property bool isActivePeer: !!sg.activeEndpoints[m.name]
                    readonly property bool isHovered: nodeArea.containsMouse

                    x: modelData.x
                    y: modelData.y
                    width: modelData.w
                    height: modelData.h
                    opacity: (sg.focusMember.length > 0 && !nodeCard.isActivePeer) ? 0.42
                           : (nodeCard.isRetired && !nodeCard.isSelected && !nodeCard.isHovered ? 0.78 : 1.0)
                    Behavior on opacity { NumberAnimation { duration: S.DS.dur(140) } }

                    Rectangle {
                        anchors.fill: parent
                        radius: S.DS.rPill
                        color: nodeCard.isStalled ? (nodeCard.isSelected || nodeCard.isHovered ? sg.alertHover : sg.alertWash)
                             : nodeCard.isSelected ? S.DS.washActive
                             : nodeCard.isHovered ? S.DS.washHover
                             : nodeCard.isActivePeer ? S.DS.washHover
                             : S.DS.washSubtle
                        Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                    }

                    Row {
                        anchors.centerIn: parent
                        spacing: 6
                        Item {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 14; height: 14
                            Rectangle {
                                visible: nodeCard.isWorking
                                anchors.centerIn: parent
                                width: 12; height: 12; radius: 6
                                color: ColorUtils.transparentize(sg.accentInk, 0.72)
                            }
                            Rectangle {
                                visible: nodeCard.isWorking
                                anchors.centerIn: parent
                                width: 7; height: 7; radius: 3.5
                                color: sg.accentInk
                            }
                            Rectangle {
                                visible: !nodeCard.isWorking && !nodeCard.isStarting && !nodeCard.isDone && !nodeCard.isStalled && !nodeCard.isRetired && nodeCard.m.role !== "coordinator"
                                anchors.centerIn: parent
                                width: 7; height: 7; radius: 3.5
                                color: S.DS.inkFaint
                            }
                            S.TGlyph {
                                visible: nodeCard.m.role === "coordinator" || nodeCard.isStalled || nodeCard.isDone || nodeCard.isRetired || nodeCard.isStarting
                                anchors.centerIn: parent
                                text: nodeCard.isStalled ? "warning"
                                    : nodeCard.m.role === "coordinator" ? "hub"
                                    : nodeCard.isStarting ? "donut_large"
                                    : nodeCard.isDone ? "check"
                                    : "history"
                                size: 14
                                color: nodeCard.isStalled ? sg.alertInk
                                     : nodeCard.isDone || nodeCard.m.role === "coordinator" ? sg.accentInk
                                     : nodeCard.isStarting ? S.DS.inkSec
                                     : S.DS.inkMeta
                            }
                        }
                        S.TText {
                            id: nodeNameText
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(implicitWidth, Math.max(28, nodeCard.width - 56 - nodeCountText.implicitWidth))
                            elide: Text.ElideRight
                            text: nodeCard.m.name ?? ""
                            textFormat: Text.PlainText
                            role: "meta"
                            size: 13
                            wght: nodeCard.isWorking || nodeCard.isStalled || nodeCard.m.role === "coordinator" ? 580 : 480
                            ink: nodeCard.isRetired ? "sec"
                               : nodeCard.isWorking || nodeCard.isStalled || nodeCard.isActivePeer || nodeCard.m.role === "coordinator" ? "main"
                               : "sec"
                        }
                        S.TText {
                            id: nodeCountText
                            anchors.verticalCenter: parent.verticalCenter
                            text: {
                                const n = nodeCard.m.posts ?? 0;
                                return nodeCard.m.role === "coordinator" ? `· ${n} ${n === 1 ? "update" : "updates"}` : `· ${n}`;
                            }
                            role: "meta"
                            size: 13
                            tabular: true
                            color: nodeCard.isStalled ? sg.alertInk : S.DS.inkMeta
                        }
                    }

                    MouseArea {
                        id: nodeArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: sg.hoveredMember = nodeCard.m.name
                        onExited: if (sg.hoveredMember === nodeCard.m.name) sg.hoveredMember = ""
                        onClicked: {
                            if (sg.selectedMember === nodeCard.m.name) {
                                if ((nodeCard.m.agent ?? "").length > 0) sg.openAgent(nodeCard.m.agent);
                            } else {
                                sg.selectedSeq = 0;
                                sg.selectedMember = nodeCard.m.name;
                            }
                        }
                        onDoubleClicked: {
                            if ((nodeCard.m.agent ?? "").length > 0) sg.openAgent(nodeCard.m.agent);
                        }
                    }
                }
            }
        }
    }

    // ── Contextual action bar when a helper is selected ──────────────────────
    Item {
        id: selBar
        readonly property var sel: sg.selectedMember.length > 0 ? sg.memberByName(sg.selectedMember) : null
        visible: !!selBar.sel
        width: parent.width
        height: 36
        Rectangle {
            anchors.fill: parent
            radius: S.DS.rCard
            color: S.DS.washActive
        }
        Row {
            anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
            spacing: 6
            S.TText {
                anchors.verticalCenter: parent.verticalCenter
                text: selBar.sel?.name ?? ""
                role: "meta"
                size: 13
                wght: 600
                ink: "main"
            }
            S.TText {
                anchors.verticalCenter: parent.verticalCenter
                text: selBar.sel ? `· ${sg.stateWord(selBar.sel)} · ${selBar.sel.posts ?? 0} ${(selBar.sel.posts ?? 0) === 1 ? "update" : "updates"}` : ""
                role: "meta"
                size: 13
                color: selBar.sel?.state === "failed" ? sg.alertInk : S.DS.inkSec
            }
        }
        Row {
            anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
            spacing: 12
            S.TText {
                anchors.verticalCenter: parent.verticalCenter
                text: "Messages ›"
                role: "meta"
                size: 13
                wght: 500
                ink: fbArea.containsMouse ? "main" : "sec"
                MouseArea {
                    id: fbArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: sg.filterBoard(sg.selectedMember)
                }
            }
            S.TText {
                visible: (selBar.sel?.agent ?? "").length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: "Open details ›"
                role: "meta"
                size: 13
                wght: 580
                color: otArea.containsMouse ? S.DS.inkMain : sg.accentInk
                MouseArea {
                    id: otArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        const cid = selBar.sel?.agent ?? "";
                        if (cid.length) sg.openAgent(cid);
                    }
                }
            }
        }
    }

    // ── Updates between helpers (single flat tray, zero nested box-in-box) ───
    Column {
        visible: sg.shownFlows.length > 0
        width: parent.width
        spacing: 6
        S.TText {
            text: sg.selectedMember.length > 0
                ? `Recent updates · ${sg.selectedMember} · ${sg.groupedFlows.length}`
                : `Updates between helpers · ${sg.groupedFlows.length}`
            textFormat: Text.PlainText
            role: "meta"
            size: 13
            wght: 540
            tabular: true
            ink: "meta"
        }
        Item {
            width: parent.width
            height: flowListCol.implicitHeight + 8
            Rectangle {
                anchors.fill: parent
                radius: S.DS.rGroup
                color: S.DS.washTray
            }
            Column {
                id: flowListCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 4 }
                spacing: 2
                Repeater {
                    model: sg.shownFlows
                    Item {
                        id: flowCard
                        required property var modelData
                        readonly property bool isActive: modelData.lastSeq > 0 && modelData.lastSeq === sg.activeEdgeSeq && sg.selectedMember.length === 0
                        readonly property string snippet: sg.cleanShort(modelData.lastSummary ?? "")
                        readonly property string toText: (modelData.tos ?? []).join(", ")
                        width: parent.width
                        height: flowCol.implicitHeight + (flowCard.isActive ? 14 : 10)

                        Rectangle {
                            anchors.fill: parent
                            radius: S.DS.rCard
                            color: flowCard.isActive ? (flowArea.containsMouse ? S.DS.washActive : S.DS.washSubtle)
                                 : flowArea.containsMouse ? S.DS.washHover : "transparent"
                            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                        }

                        MouseArea {
                            id: flowArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: sg.hoveredMember = flowCard.modelData.from
                            onExited: if (sg.hoveredMember === flowCard.modelData.from) sg.hoveredMember = ""
                            onClicked: {
                                sg.selectedMember = "";
                                sg.selectedSeq = (sg.selectedSeq === flowCard.modelData.lastSeq) ? 0 : flowCard.modelData.lastSeq;
                            }
                        }

                        Column {
                            id: flowCol
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 10; rightMargin: 8 }
                            spacing: 3

                            Item {
                                width: parent.width
                                height: 22
                                Row {
                                    id: pairRow
                                    anchors { left: parent.left; right: flowMeta.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                                    spacing: 5
                                    clip: true
                                    S.TText {
                                        id: fFrom
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: flowCard.modelData.from ?? ""
                                        textFormat: Text.PlainText
                                        role: "meta"
                                        size: 13
                                        wght: 580
                                        ink: "main"
                                    }
                                    S.TText {
                                        id: fArr
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "→"
                                        role: "meta"
                                        size: 13
                                        color: flowCard.isActive ? sg.accentInk : S.DS.inkMeta
                                    }
                                    S.TText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: Math.max(20, pairRow.width - fFrom.implicitWidth - fArr.implicitWidth - 10)
                                        text: flowCard.toText
                                        textFormat: Text.PlainText
                                        elide: Text.ElideRight
                                        role: "meta"
                                        size: 13
                                        ink: "sec"
                                    }
                                }
                                Row {
                                    id: flowMeta
                                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                    spacing: 10
                                    S.TText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 24
                                        horizontalAlignment: Text.AlignRight
                                        text: `${flowCard.modelData.count}×`
                                        textFormat: Text.PlainText
                                        role: "meta"
                                        size: 13
                                        tabular: true
                                        color: flowCard.isActive ? sg.accentInk : S.DS.inkMeta
                                    }
                                    Row {
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 2
                                        S.TGlyph {
                                            visible: !!flowCard.modelData.done
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "check"
                                            size: 13
                                            color: sg.accentInk
                                        }
                                        S.TText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: `#${flowCard.modelData.lastSeq}`
                                            role: "meta"
                                            size: 13
                                            wght: 520
                                            tabular: true
                                            color: flowCard.isActive || seqJumpArea.containsMouse ? sg.accentInk : S.DS.inkSec
                                        }
                                        S.TGlyph {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "chevron_right"
                                            size: 14
                                            color: flowCard.isActive || seqJumpArea.containsMouse ? sg.accentInk : S.DS.inkFaint
                                        }
                                        MouseArea {
                                            id: seqJumpArea
                                            anchors { fill: parent; margins: -4 }
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: if (flowCard.modelData.lastSeq > 0) sg.jumpToSeq(flowCard.modelData.lastSeq)
                                        }
                                    }
                                }
                            }

                            S.TText {
                                visible: flowCard.isActive && flowCard.snippet.length > 0
                                width: parent.width
                                text: flowCard.snippet
                                textFormat: Text.PlainText
                                wrapMode: Text.WordWrap
                                elide: Text.ElideRight
                                maximumLineCount: 2
                                role: "meta"
                                size: 13
                                ink: "sec"
                            }
                        }
                    }
                }
            }
        }
        S.TText {
            visible: sg.groupedFlows.length > 8
            topPadding: 2
            text: sg.showAllFlows ? "Show fewer" : `Show all ${sg.groupedFlows.length} updates`
            role: "meta"
            size: 13
            ink: allFlowsArea.containsMouse ? "main" : "meta"
            MouseArea {
                id: allFlowsArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: sg.showAllFlows = !sg.showAllFlows
            }
        }
    }
}
