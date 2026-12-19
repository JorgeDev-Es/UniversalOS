import QtQuick
import QtQuick.Layouts
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs.modules.common
import qs.modules.common.primitives
import qs.modules.common.functions
import qs.modules.stratum as S
import "Info.js" as Info

// The viewer's surface. One motion carries everything:
//   Roll  - the open file framed, its neighbours (of any kind) peeking in at both edges, a caption under
//           it and one row of ticks. Horizontal swipe or an arrow steps to the next file.
//   Bare  - when stepping stops (a short dwell, a click or Enter) the framed file grows to fill the window
//           and the chrome shrinks to plain text; the next swipe or arrow shrinks it back into the roll.
//   Fold  - the roll pulled back to the whole folder (Tab or a pinch).
// `settle` (0 roll .. 1 bare) and `fold` are the only things that animate the layout; every frame and
// every caption derives from them and from `pos`, the roll's place in files, so nothing jumps.
Item {
    id: vw

    // ---- tokens
    property bool externalInspectorSheet: false // true when hosted in S.MaterialWindow driving inspectorWidth
    property color ground: S.DS.baseCool // unified dark Stratum gallery ground across Roll, Fold, and Facts
    readonly property color main: Appearance.colors.colInkMain
    readonly property color sec: Appearance.colors.colInkSecondary
    readonly property color meta: Appearance.colors.colInkMeta
    readonly property color faint: Appearance.colors.colInkFaint
    readonly property color hair: Appearance.colors.colInkDivider
    readonly property color hit: Appearance.m3colors.m3primary    // search matches on the dark ground (ticks, ruler, strip)
    property bool animate: true               // off for stills of one frame of the motion
    property bool muted: false
    property real volume: 0.8
    readonly property real dimOthers: 0.55 * (1 - fold) + 0.35 * fold

    // ---- what is open
    property string folder: ""
    property string wantPath: ""
    property var entries: []                  // [{ path, name, kind, size, at }]
    property int cur: 0                       // the framed file
    property string asked: ""                 // the file the last open named, kept in the list even when the filters miss it
    // A folder past maxListed is read in a window of that many files around the framed one, which moves with it:
    // listStart is the window's first file in the folder, listTotal the folder's whole count (the counters)
    readonly property int maxListed: 5000
    property int listStart: 0
    property int listTotal: 0
    property string aimPath: ""               // a file Home or End asked for, beyond the window
    property int landed: -1                   // the file the player and reader belong to
    property real pos: 0                      // the roll's place in files; = cur at rest
    property real settle: 0
    property real fold: 0
    property real facts: 0
    property bool factsOn: false
    property bool folded: false
    property bool touching: false
    property bool stayInRoll: false
    property bool pendingAutoPlay: false
    readonly property var entry: entries[landed] ?? null
    readonly property string kind: entry?.kind ?? ""
    readonly property bool bare: settle > 0.5

    Behavior on pos { enabled: vw.animate && !vw.touching; Anim { type: Anim.SlowEffects } }
    Behavior on settle { enabled: vw.animate; Anim { type: Anim.Emphasized } }
    Behavior on fold { enabled: vw.animate; Anim { type: Anim.Emphasized } }
    Behavior on facts { enabled: vw.animate; Anim { type: Anim.DefaultEffects } }
    onFactsOnChanged: facts = factsOn ? 1 : 0
    onFoldedChanged: {
        fold = folded ? 1 : 0;
        if (folded) {
            const cap = Math.min(entries.length, 40);
            for (let k = 0; k < cap; k++) ensureProbe(entries[k].path);
        }
    }

    // ---- size, calibrated to Arena Roll / Bare / Fold theater proportions
    readonly property real topClearance: vw.fullscreen ? 0 : S.DS.sheetTopInset
    readonly property real cx: width / 2
    readonly property real capW: Math.min(width * 0.62, 780)
    readonly property real ry: Math.round(S.DS.headerH + vw.topClearance + Math.max(18, (height - S.DS.headerH - vw.topClearance - 122 - rhRest) * 0.5))
    readonly property real factsW: Math.min(830, width - 48)
    readonly property real rhRest: Math.max(220, Math.min(height * 0.58, height - S.DS.headerH - vw.topClearance - 168))
    readonly property real rhFacts: Math.max(height * 0.32, Math.min(height * 0.52, height - S.DS.headerH - vw.topClearance - 180))
    property real searchLift: searchOpen && kind === "pdf" ? 1 : 0
    Behavior on searchLift { enabled: vw.animate; Anim { type: Anim.DefaultEffects } }
    readonly property real rh: lerp(lerp(rhRest, rhFacts, facts), height * 0.403, fold) - 64 * searchLift
    function lerp(a, b, t) { return a + (b - a) * t; }

    // ---- geometry of the roll
    function aspectOf(i) {
        const e = entries[i];
        if (!e) return 1;
        aspectVer;
        return aspects[e.path] ?? (e.kind === "pdf" ? 0.707 : e.kind === "video" ? 1.778 : e.kind === "audio" ? 1 : 1.5);
    }
    // one map by path, changed in place (a copy per picture is O(folder)); `aspectVer` is what bindings watch
    readonly property var aspects: ({})
    property int aspectVer: 0
    function setAspectOf(path, a) {
        if (a > 0 && Math.abs((aspects[path] ?? 0) - a) > 0.001) { aspects[path] = a; aspectVer++; }
    }
    function setImageSize(path, w, h) { setAspectOf(path, w / h); }
    function rollSize(i) {
        const e = entries[i];
        if (!e) return Qt.size(0, 0);
        if (e.kind === "audio") { const q = rh * lerp(0.8, 1, fold); return Qt.size(q, q); }
        const a = aspectOf(i);
        let w = a * rh, h = rh;
        const cap = capW + fold * 4 * width;
        if (w > cap) { w = cap; h = w / a; }
        return Qt.size(w, h);
    }
    // centre of file i from the window's centre, with the roll at `pos`
    function rollOffset(i) {
        const n = entries.length, f = Math.max(0, Math.min(n - 1, Math.floor(pos))), t = pos - f, gap = lerp(18, 22, fold);
        let d = 0;
        if (i >= f) for (let k = f; k < i; k++) d += (rollSize(k).width + rollSize(k + 1).width) / 2 + gap;
        else for (let k = f; k > i; k--) d -= (rollSize(k).width + rollSize(k - 1).width) / 2 + gap;
        const next = f + 1 < n ? (rollSize(f).width + rollSize(f + 1).width) / 2 + gap : 0;
        return d - t * next;
    }
    readonly property int curF: Math.max(0, Math.min(entries.length - 1, Math.floor(pos)))
    readonly property real curT: pos - curF
    readonly property real curW: entries.length ? lerp(rollSize(curF).width, rollSize(Math.min(entries.length - 1, curF + 1)).width, curT) : 0
    readonly property real curH: entries.length ? lerp(rollSize(curF).height, rollSize(Math.min(entries.length - 1, curF + 1)).height, curT) : 0
    readonly property real fx: cx - curW / 2
    // 1 while the roll rests on a file, 0 half way between two: what is written about a file dips as the roll passes
    readonly property real still: Math.max(0, 1 - 2 * Math.abs(pos - cur)) * (landed === cur ? 1 : 0)
    readonly property real rollOp: Math.max(0, 1 - settle * 1.8) * Math.max(0, 1 - 2.5 * fold)
    // a PDF: one page is fitted to the window's height; pages in a column to its width, up to a reading width
    readonly property real stripW: 104
    readonly property real pdfLeft: kind === "pdf" && pdfMulti ? stripW : 0
    readonly property real pdfRight: leafReserve
    property real pdfBase: 600
    function relayPdf() {
        pdfBase = pdfMulti ? Math.min(900, width - stripW - 24 - 34) : Math.min((height - pdfHead - 36) * pdfAspect, width - 24 - 34);
    }
    onWidthChanged: relayPdf()
    onHeightChanged: relayPdf()
    onPdfMultiChanged: relayPdf()
    onPdfAspectChanged: relayPdf()
    Component.onCompleted: relayPdf()
    readonly property real pdfPageW: Math.min(width - pdfLeft - pdfRight - 24, pdfBase * pdfZoom)
    readonly property real pdfHead: 104
    // the framed file's width over height; set by handlers, so the layout does not read what its own frames report
    property real pdfAspect: 0.707
    property bool pdfMulti: false
    onPdfPagesChanged: Qt.callLater(() => {   // after the reader that reports it has finished laying out
        pdfMulti = pdfPages > 1;
        if (reader && resumePage >= 0 && pdfPages > 0) { reader.goTo(resumePage, false); resumePage = -1; }
    })
    function syncAspect() { if (landed >= 0) pdfAspect = aspectOf(landed); }
    onAspectVerChanged: syncAspect()
    onLandedChanged: syncAspect()
    readonly property real leafW: 320
    readonly property real leafK: kind !== "audio" ? facts * Math.min(1, Math.max(0, (settle - 0.5) * 2)) : 0
    readonly property real leafShownW: leafW * leafK
    // Matches depth_window.frag's exact dual-sheet split (hasInsp = step(12.0, u_inspW), sheetGap = 6px)
    readonly property real leafReserve: leafShownW >= 12 ? (leafShownW + S.DS.sheetGap) : 0
    readonly property real stageW: Math.max(0, width - leafReserve)
    function bareRect(kind) {
        if (kind === "audio") { const q = Math.min(0.3 * width, 0.5 * height); return Qt.rect(0.097 * width, 0.201 * height, q, q); }
        if (kind === "pdf") return Qt.rect(pdfLeft + (stageW - pdfLeft - pdfPageW) / 2, pdfHead - 8, pdfPageW, pdfPageW / Math.max(0.3, pdfAspect));
        // Arena Bare darkroom viewport: clean framed breathing room between 54px top bar and quiet bottom footer!
        const padX = 36;
        const padTop = S.DS.headerH + vw.topClearance + 10;
        const padBot = 50;
        return Qt.rect(padX, padTop, Math.max(240, stageW - padX * 2), Math.max(180, height - padTop - padBot));
    }

    // ---- opening
    function urlOf(path) { return "file://" + path.split("/").map(encodeURIComponent).join("/"); }
    function open(path) {
        released = false;
        const dir = path.replace(/\/[^\/]*$/, "") || "/";
        wantPath = path;
        loadOrigins();
        // the folder as a path, not as a QUrl: its string is the decoded form, which never equals folderUrl's
        const same = folder === dir;
        folder = dir;
        if (!same) entriesFor.folder = FileUtils.folderUrl(dir);   // a #, ? or %XX in a name otherwise lists another folder
        // where Qt's model can't list it (folderUrl ""), the framed file alone
        if (same && entriesFor.status === FolderListModel.Ready || entriesFor.folder.toString() === "") relist();
    }
    FolderListModel {
        id: entriesFor
        showDirs: false
        showDotAndDotDot: false
        showHidden: false
        caseSensitive: false
        sortField: FolderListModel.Name
        nameFilters: Info.patterns()
        onStatusChanged: if (status === FolderListModel.Ready) vw.relist()
        onCountChanged: if (status === FolderListModel.Ready) relistLater.restart()
    }
    // a big folder reports its count in many steps; read it once it has stopped growing
    Timer { id: relistLater; interval: 120; onTriggered: vw.relist() }
    // the list again, keeping the framed file framed; a file the filters miss is added in its place
    function relist() {
        if (released) return;     // hidden: the folder model still reports changes, but nothing is to be framed
        const aim = aimPath;
        aimPath = "";
        const keep = aim.length ? aim : wantPath.length ? wantPath : (entries[cur]?.path ?? "");
        const total = entriesFor.count;
        let from = 0, to = total;
        if (total > maxListed) {
            // the framed file's place in the folder (or where it sorts, when the filters miss it), then the window
            const nameOf = p => p.slice(p.lastIndexOf("/") + 1).toLowerCase();
            const kn = nameOf(keep);
            let at = -1, after = total;
            for (let i = 0; i < total && at < 0; i++) {
                const p = FileUtils.listedPath(entriesFor.get(i, "filePath"));
                if (p === keep) at = i;
                else if (after === total && nameOf(p) > kn) after = i;
            }
            from = Math.max(0, Math.min(total - maxListed, (at >= 0 ? at : after) - maxListed / 2));
            to = from + maxListed;
        }
        const list = [];
        for (let i = from; i < to; i++) {
            const p = FileUtils.listedPath(entriesFor.get(i, "filePath"));
            list.push({ path: p, name: p.split("/").pop(), kind: Info.kindOf(p), size: entriesFor.get(i, "fileSize"), at: entriesFor.get(i, "fileModified") });
        }
        let counted = total;
        // a file the filters miss is added in its place, and kept while it is the framed one (the folder reports
        // its count again a moment later, and the list rebuilt without it showed the neighbour instead);
        // a framed file that has since been deleted or renamed is not kept as a ghost
        let ghost = false;
        if ((wantPath.length || keep === asked) && !list.some(e => e.path === keep) && keep.startsWith(folder + "/")) {
            ghost = true;
            const e = { path: keep, name: keep.split("/").pop(), kind: Info.kindOf(keep), size: -1, at: new Date() };
            let at = list.findIndex(x => x.name.toLowerCase() > e.name.toLowerCase());
            list.splice(at < 0 ? list.length : at, 0, e);
            counted++;
        }
        const wasFirst = landed < 0;
        const found = list.findIndex(e => e.path === keep);
        const gone = found < 0 && !wasFirst && !wantPath.length && landed >= 0;   // the framed file went away
        asked = ghost ? keep : "";   // kept only while the list lacks it; once the folder lists it, it is an ordinary file
        // the window moved along the folder: the same files now stand at other places in the list
        const shift = listStart - from;
        const slid = shift !== 0 && found >= 0 && aim.length === 0 && !wantPath.length;
        const stays = slid && landed >= 0 && list[landed + shift]?.path === entries[landed]?.path;
        listStart = from;
        listTotal = counted;
        entries = list;
        if (stays) landed += shift;
        const i = found >= 0 ? found : Math.max(0, Math.min(list.length - 1, cur));   // else its nearest neighbour
        const moved = wasFirst || i !== cur || gone;
        cur = i;
        if (gone) landed = -1;
        if (wantPath.length) {
            wantPath = "";
            if ("stayInRoll" in vw) vw.stayInRoll = false;
            if ("pendingAutoPlay" in vw) vw.pendingAutoPlay = false;
            const on = animate;
            animate = false;
            pos = i;
            settle = 1;
            animate = on;
            land();
            if (resume && resume.path === keep) applyResume();
            resume = null;
            if (kind === "video" || kind === "audio") wantPlay = true;
        } else if (slid) {
            // the same place in the new list, then on to the framed file: written with the Behavior off, pos stopped
            // where its animation was, short of cur, so the roll never landed and the picture never filled the window
            const on = animate;
            animate = false;
            pos += shift;
            animate = on;
            if (!touching) pos = i;   // under the fingers the roll is theirs until they lift
            land();
        } else if (moved) { pos = i; land(); }
        if (!bare && !vw.stayInRoll) dwell.restart();
    }
    // the window follows the framed file before the roll reaches its end
    onCurChanged: {
        if (listTotal > entries.length && ((cur < 400 && listStart > 0) || (cur > entries.length - 400 && listStart + entries.length < listTotal)))
            relistLater.restart();
    }
    // Home and End: the folder's first and last file, beyond the window too
    function goToEnd(last) {
        const here = last ? listStart + entries.length >= listTotal : listStart === 0;
        if (here) { goTo(last ? entries.length - 1 : 0, bare && !folded); return; }
        if (!folded && settle > 0) settle = 0;
        aimPath = FileUtils.listedPath(entriesFor.get(last ? entriesFor.count - 1 : 0, "filePath"));
        relist();
    }

    function land() {
        if (entries.length === 0 || cur < 0 || cur >= entries.length) {
            pause();
            landed = -1;
            lockedDoc = null;
            mediaError = "";
            peaks = [];
            return;
        }
        if (landed === cur && entry) return;
        zoomEase = false; zoom = 1; zoomTo = 1; zoomEase = true; panX = 0; panY = 0; rotEase = false; rot = 0; rotEase = true;
        pdfPage = 0; pdfPages = 0; pdfCounts = []; pdfMarks = []; pdfZoom = 1; pdfTop = 0; pdfSpan = 1;
        pdfPaper = ""; lockedDoc = null;
        query = ""; searchOpen = false; played = false;
        mediaError = "";
        peaks = [];
        landed = cur;     // after the resets: a PDF's reader reports its pages the moment it exists
        if (pendingAutoPlay) {
            pendingAutoPlay = false;
            if (kind === "video" || kind === "audio") wantPlay = true;
        }
        ensureProbe(entries[cur].path);     // first, so an idle probe starts on the landed file and not on cur-2
        const span = entries.length <= 24 ? entries.length : 5;
        const lo = entries.length <= 24 ? 0 : Math.max(0, cur - 2);
        const hi = entries.length <= 24 ? entries.length - 1 : Math.min(entries.length - 1, cur + 2);
        for (let k = lo; k <= hi; k++) ensureProbe(entries[k].path);
        if (kind === "audio" && entry) { peaksProc.command = ["python3", probeScript, "peaks", entry.path, "120"]; peaksProc.running = false; peaksProc.running = true; }
        forceActiveFocus();
    }

    // ---- stepping
    function step(d, autoPlay) {
        if (entries.length < 2) return;
        const t = Math.max(0, Math.min(entries.length - 1, cur + d));
        if (t === cur) return;
        pendingAutoPlay = autoPlay === true || (mediaOn && playing);
        goTo(t, bare && !folded);
    }
    function goTo(i, keepBare) {
        i = Math.max(0, Math.min(entries.length - 1, i));
        if (folded === false && settle > 0 && !keepBare) settle = 0;
        if (i !== cur && searchOpen) closeSearch();
        cur = i;
        if (keepBare) {
            const on = animate;
            animate = false;
            pos = i;
            animate = on;
            settle = 1;
            dwell.stop();
            land();
            showChrome();
            return;
        }
        pos = i;
        if (!stayInRoll) dwell.restart();
    }
    onPosChanged: if (!touching && pos === cur) land()
    // stepping has stopped: the framed file fills the window
    Timer {
        id: dwell
        interval: 900
        onTriggered: if (!vw.stayInRoll && !vw.touching && !vw.folded && !vw.bare && vw.landed === vw.cur && !vw.searchOpen && !vw.factsOn && vw.pos === vw.cur) vw.settleNow(false)
    }
    function settleNow(play) {
        stayInRoll = false;
        if (folded) folded = false;
        dwell.stop();
        if (landed !== cur) land();
        if (kind === "pdf" && reader && query.length === 0 && settle < 0.5) reader.goTo(pdfPage, false);   // the page the frame shows
        settle = 1;
        if (play && (kind === "video" || kind === "audio")) { if (mediaL.item) mediaL.item.playIfReady(); else wantPlay = true; }
        showChrome();
    }
    function unsettle() { settle = 0; zoomTo = 1; zoom = 1; panX = 0; panY = 0; rotEase = false; rot = 0; rotEase = true; }
    function toggleFold() { folded = !folded; if (folded) { settle = 0; dwell.stop(); } else if (!stayInRoll) dwell.restart(); }

    // ---- touchpad: the roll follows the fingers, then settles on the nearest file, leaning with the flick
    property var swipeSamples: []
    function swipe(dx, phase, now) {
        if (folded) folded = false;
        if (phase === Qt.ScrollBegin || !touching) {
            if (settle > 0) unsettle();
            touching = true;
            swipeSamples = [];
            dwell.stop();
        }
        swipeIdle.restart();
        if (dx !== 0) {
            const stride = Math.max(200, curW + 18);
            pos = Math.max(-0.4, Math.min(entries.length - 0.6, pos - dx * 1.6 / stride));
            cur = Math.round(Math.max(0, Math.min(entries.length - 1, pos)));
            swipeSamples = swipeSamples.filter(s => now - s[0] <= 80).concat([[now, dx]]);
        }
        if (phase === Qt.ScrollEnd) swipeEnd();
    }
    function swipeEnd() {
        if (!touching) return;
        const rec = swipeSamples;
        const span = rec.length > 1 ? Math.max(16, rec[rec.length - 1][0] - rec[0][0]) : 0;
        const vel = span > 0 ? rec.reduce((a, s) => a + s[1], 0) / span : 0;   // px per ms, fingers' direction
        const lean = Math.max(-1.5, Math.min(1.5, -vel * 140 * 1.6 / Math.max(200, curW + 18)));
        touching = false;
        swipeSamples = [];
        goTo(Math.round(Math.max(0, Math.min(entries.length - 1, pos + lean))));
    }
    Timer { id: swipeIdle; interval: 150; onTriggered: vw.swipeEnd() }

    // ---- pinch: out pulls the roll back to the folder, in opens it; on a picture or a page it zooms
    property real zoomAtPinch: 1
    property bool pinching: false
    function pinch(scale, active) {
        if (active && !pinching) { pinching = true; zoomAtPinch = kind === "pdf" ? pdfZoom : zoom; }
        if (!active) { pinching = false; return; }
        const z = zoomAtPinch * scale;
        if (!folded && (bare || z > 1.15) && (kind === "image" || kind === "pdf") && !(scale < 0.8 && zoomAtPinch <= 1.01)) {
            if (!bare) settleNow(false);
            if (kind === "pdf") pdfZoom = Math.max(0.6, Math.min(1.8, z)); else setZoom(z);
        } else if (!folded && scale < 0.8) { folded = true; settle = 0; dwell.stop(); }
        else if (folded && scale > 1.2) { folded = false; if (!stayInRoll) dwell.restart(); }
    }

    // ---- pictures: zoom and pan
    property real zoom: 1
    property real panX: 0
    property real panY: 0
    property real zoomTo: 1                   // where `zoom` is going: clicks compound from this, not from the eased value
    property bool zoomEase: true
    Behavior on zoom { enabled: vw.animate && !vw.pinching && vw.zoomEase; Anim { type: Anim.DefaultEffects } }
    function setZoom(z) {
        zoomTo = Math.max(1, Math.min(8, z));
        zoom = zoomTo;
        clampPan();
    }
    function imageBoxMetrics() {
        const br = bareRect("image");
        const a = aspectOf(landed);
        const fa = br.height > 0 ? br.width / br.height : 1;
        const bw = a > fa ? br.width : br.height * a;
        const bh = a > fa ? br.width / a : br.height;
        const swapped = (Math.abs(rot) % 180) !== 0;
        const bs = (bw <= 0 || bh <= 0 || !swapped) ? 1 : Math.min(br.width / bh, br.height / bw);
        return { br: br, bw: bw, bh: bh, scale: Math.max(0.01, bs), rad: rot * Math.PI / 180 };
    }
    function panBy(dx, dy) {
        const m = imageBoxMetrics();
        const c = Math.cos(m.rad), s = Math.sin(m.rad);
        panX += (dx * c + dy * s) / m.scale;
        panY += (-dx * s + dy * c) / m.scale;
        clampPan();
    }
    // the picture is fitted inside bareRect("image") by its own shape, so its edges are not the window's: a pan
    // stops at the picture's edge, and follows the eased zoom out back to the middle (at 1, nowhere to pan)
    function clampPan() {
        const m = imageBoxMetrics();
        const mx = Math.max(0, m.bw * (zoom - 1) / 2);
        const my = Math.max(0, m.bh * (zoom - 1) / 2);
        panX = Math.max(-mx, Math.min(mx, panX));
        panY = Math.max(-my, Math.min(my, panY));
    }
    onZoomChanged: clampPan()
    onRotChanged: clampPan()

    // turning a picture turns the view only; the file is never written
    property int rot: 0                       // quarter turns, in degrees, counted on (so 270 -> 360 keeps turning)
    property bool rotEase: true
    property real rotAnim: rot
    Behavior on rotAnim { enabled: vw.animate && vw.rotEase; Anim { type: Anim.Emphasized } }

    // ---- what the title row does (the same as the keys)
    function zoomBy(dir) {
        if (kind === "pdf") { if (!bare) settleNow(false); pdfZoom = Math.max(0.6, Math.min(1.8, pdfZoom + dir * 0.15)); }
        else if (kind === "image") { if (!bare) settleNow(false); setZoom(dir > 0 ? zoomTo * 1.25 : zoomTo / 1.25); }
        showChrome();
    }
    function fit() {
        if (kind === "pdf") { if (!bare) settleNow(false); pdfZoom = 1; if (reader) reader.goTo(pdfPage, true); }
        else if (kind === "image") { if (!bare) settleNow(false); setZoom(1); }
        showChrome();
    }
    function turn() { if (kind !== "image") return; if (!bare) settleNow(false); rot += 90; showChrome(); }
    function toggleInfo() { factsOn = !factsOn; if (factsOn) dwell.stop(); showChrome(); }
    // the file onto the clipboard as a file (text/uri-list) and, for a picture, as the picture too
    function copyFile() {
        if (!entry) return;
        if (copyProc.running) return;
        copyProc.command = ["nice", "-n", "10", "sh", copyScript, entry.path, kind];
        copyProc.running = true;
    }
    // viewer-clip and wl-copy put themselves in the background once the clipboard is set, so the exit is the answer
    Process {
        id: copyProc
        onExited: code => toast(code === 0 ? "Copied" : code === 3 ? "Copied the file, not the picture" : code === 4 ? "Copied the picture, not the file" : "Couldn't copy")
    }
    readonly property string copyScript: FileUtils.trimFileProtocol(Qt.resolvedUrl("../../scripts/viewer/viewer-copy"))
    function copyPath() {
        if (!entry) return;
        if (pathProc.running) return;
        pathProc.command = ["sh", "-c", 'printf %s "$1" | wl-copy', "sh", entry.path];
        pathProc.running = true;
    }
    Process {
        id: pathProc
        onExited: code => toast(code === 0 ? "Path copied" : "Couldn't copy")
    }
    function showInPinax() { if (entry) Quickshell.execDetached(["qs", "-p", Directories.shellFile, "ipc", "call", "files", "reveal", entry.path]); }
    function setAsWallpaper() {
        if (!entry || kind !== "image") return;
        Quickshell.execDetached(["qs", "-p", Directories.shellFile, "ipc", "call", "wallpapers", "apply", entry.path]);
        toast("Wallpaper updated");
    }
    function trashCurrent() {
        if (!entry || trashProc.running) return;
        const target = entry.path;
        pause();
        trashProc.target = target;
        trashProc.command = ["bash", "-c", 'qs -p "$1" ipc call jobs start trash "$2" >/dev/null 2>&1 || gio trash -- "$2"', "sh", Directories.shellFile, target];
        trashProc.running = true;
    }
    Process {
        id: trashProc
        property string target: ""
        onExited: code => {
            if (code !== 0) {
                vw.toast("Couldn't move to trash");
                return;
            }
            vw.toast("Moved to trash");
            const idx = vw.entries.findIndex(e => e.path === trashProc.target);
            if (idx >= 0) {
                const next = vw.entries.slice();
                next.splice(idx, 1);
                vw.entries = next;
                vw.listTotal = Math.max(0, vw.listTotal - 1);
                if (vw.asked === trashProc.target) vw.asked = "";
                const ni = Math.min(idx, next.length - 1);
                vw.landed = -1;
                if (next.length === 0) {
                    vw.cur = 0;
                    vw.pos = 0;
                    vw.land();
                } else {
                    const on = vw.animate;
                    vw.animate = false;
                    vw.cur = ni;
                    vw.pos = ni;
                    vw.animate = on;
                    vw.land();
                }
            }
        }
    }
    // Open with: the applications that take this file's type, the default first; nothing is remembered
    function openWith(x, y) {
        if (!entry) return;
        openMenu.menuX = x;
        openMenu.menuY = y;
        openProbe.path = entry.path;
        openProbe.running = true;
    }
    Process {
        id: openProbe
        property string path: ""
        command: ["bash", "-c", `python3 - "$1" <<'PY'
import os, subprocess, sys
p = sys.argv[1]
def q(cmd):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=5).stdout.strip()
    except Exception:
        return ""
t = q(["xdg-mime", "query", "filetype", p])
d = q(["xdg-mime", "query", "default", t]) if t else ""
print(f"TYPE\\t{t}")
home = os.path.expanduser("~")
shell_dir = os.environ.get("TACIT_SHELL") or os.path.join(home, ".config/quickshell/tacit")
data_home = os.environ.get("XDG_DATA_HOME") or os.path.join(home, ".local/share")
data_dirs = [x for x in (os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":") if x]
dirs = [
    os.path.join(data_home, "applications"),
    os.path.join(shell_dir, "session/overrides/applications"),
    os.path.join(shell_dir, "session/applications"),
] + [os.path.join(x, "applications") for x in data_dirs]
seen, entries = set(), {}
for adir in dirs:
    if not os.path.isdir(adir):
        continue
    try:
        names = sorted(os.listdir(adir))
    except OSError:
        continue
    for fn in names:
        if not fn.endswith(".desktop") or fn in seen:
            continue
        seen.add(fn)
        fp = os.path.join(adir, fn)
        if not os.path.isfile(fp):
            continue
        in_e, kv = False, {}
        try:
            with open(fp, encoding="utf-8", errors="replace") as fh:
                for line in fh:
                    s = line.strip()
                    if not s or s.startswith("#"):
                        continue
                    if s.startswith("["):
                        in_e = (s == "[Desktop Entry]")
                        continue
                    if in_e and "=" in s:
                        k, v = s.split("=", 1)
                        kv.setdefault(k.strip(), v.strip())
        except OSError:
            continue
        entries[fn] = (fp, kv)
rows = []
for fn, (fp, kv) in entries.items():
    if kv.get("Hidden", "").lower() == "true":
        continue
    is_def = (fn == d and bool(d))
    if not is_def and kv.get("NoDisplay", "").lower() == "true":
        continue
    mimes = [m.strip() for m in kv.get("MimeType", "").split(";") if m.strip()]
    if not is_def and (not t or t not in mimes):
        continue
    name = kv.get("Name") or fn
    gname = kv.get("GenericName") or ""
    icon = kv.get("Icon") or ""
    rows.append((0 if is_def else 1, name.lower(), f"{1 if is_def else 0}\\t{name}\\t{icon}\\t{fp}\\t{gname}"))
for _, _, line in sorted(rows):
    print(line)
PY`, "sh", openProbe.path]
        stdout: StdioCollector {
            onStreamFinished: {
                let apps = [], type = "";
                for (const l of text.split("\n").filter(l => l.length > 0)) {
                    const f = l.split("\t");
                    if (f[0] === "TYPE") { type = f[1]; continue; }
                    if (f.length < 4 || f[3].endsWith("/viewer.desktop")) continue;   // not this window again
                    apps.push({ file: f[3], label: /^[a-z0-9-]+$/.test(f[1]) && (f[4] ?? "").length ? f[4] : f[1], def: f[0] === "1", icon: f[2] });   // a command name like imv-dir reads as its kind
                }
                if (apps.length === 0) apps = [{ file: "", label: "Nothing else opens this", icon: "" }];
                openMenu.apps = apps;
                openMenu.path = openProbe.path;
                openMenu.open();
            }
        }
    }

    // ---- PDF
    property int pdfPage: 0
    property int pdfPages: 0
    property var pdfCounts: []
    property var pdfMarks: []
    property real pdfTop: 0
    property real pdfSpan: 1
    property real pdfZoom: 1
    property string pdfPaper: ""
    property var reader: null
    property string query: ""
    property bool searchOpen: false
    property var fallback: ({})
    property var fallbackFailed: ({})         // paths poppler could not render either
    function fallbackPages(path) { return fallback[path] ?? []; }
    function needFallback(path) {
        if (fallback[path] !== undefined) return;
        const n = Object.assign({}, fallback); n[path] = []; fallback = n;
        pagesComp.createObject(vw, { target: path });
    }
    function pdfGoTo(p) { if (reader) reader.goTo(p, true); else pdfPage = p; if (!bare && !searchOpen) pdfPage = p; }
    function pdfGoToFraction(f) { if (reader) reader.scrollTo(f * reader.total - reader.head - reader.list.height * 0.4 + 8, false); }
    function openSearch() {
        if (kind !== "pdf" || !reader || !reader.searchable) return;
        searchOpen = true;
        dwell.stop();
        searchField.forceActiveFocus();
        searchField.selectAll();
    }
    function setQuery(t) { searchField.text = t; }
    function closeSearch() { searchOpen = false; query = ""; searchField.text = ""; forceActiveFocus(); showChrome(); }

    // ---- media (lazy-loaded so QtMultimedia + FFmpeg never load when viewing images or PDFs)
    property Item videoSink: null
    property bool wantPlay: false
    property bool played: false               // a video frame has been drawn: the poster steps aside
    property string mediaError: ""
    property var peaks: []
    property real rate: 1
    readonly property bool mediaOn: kind === "video" || kind === "audio"
    readonly property real position: mediaL.item ? mediaL.item.position : 0
    readonly property real duration: mediaL.item ? mediaL.item.duration : 1
    readonly property bool playing: mediaL.item ? mediaL.item.playing : false
    readonly property bool subtitleOn: mediaL.item ? mediaL.item.subtitleOn : false
    Loader {
        id: mediaL
        active: vw.mediaOn
        source: Qt.resolvedUrl("lazy/MediaEngine.qml")
        onLoaded: item.vw = vw
    }
    function togglePlay() {
        if (!mediaOn || !mediaL.item) return;
        mediaL.item.togglePlay();
        showChrome();
    }
    function pause() { if (mediaL.item) mediaL.item.pause(); }
    // hidden: let go of the list, so the decoded pictures and the player go with it; the next open() lists and lands again
    property bool released: false
    property var resume: null                 // how the file was left, for a reopen of the same file
    property int resumeMs: 0
    property int resumePage: -1
    function release() {
        pause();
        resume = landed >= 0 && entry ? { path: entry.path, zoom: zoomTo, rot: rot, page: pdfPage, ms: position } : null;
        released = true;
        wantPath = ""; asked = ""; landed = -1; cur = 0; pos = 0; entries = []; probed = ({}); probeQueue = []; peaks = [];
    }
    function applyResume() {
        const r = resume;
        zoomEase = false; setZoom(r.zoom); zoomEase = true;
        rotEase = false; rot = r.rot; rotEase = true;
        resumeMs = r.ms;      // the player takes it once the file has loaded
        resumePage = r.page;  // the reader takes it once it reports its pages
    }
    function seekTo(f) { if (mediaL.item) mediaL.item.seekTo(f); showChrome(); }
    function seekBy(ms) { if (!mediaL.item) return; toast(Info.clock(mediaL.item.seekBy(ms))); }
    function setVolume(x) { volume = Math.max(0, Math.min(1, x)); muted = false; toast("Volume " + Math.round(volume * 100)); }
    function toggleMute() { muted = !muted; toast(muted ? "Muted" : "Volume " + Math.round(volume * 100)); }
    function cycleRate() {
        const r = [0.5, 0.75, 1, 1.25, 1.5, 2], i = r.indexOf(rate);
        rate = r[(i + 1) % r.length];
        toast(rate + "×");
    }
    function cycleSubtitles() { if (mediaL.item) toast(mediaL.item.cycleSubtitles()); }
    function cycleAudioTrack() { if (mediaL.item) toast(mediaL.item.cycleAudioTrack()); }

    // ---- what is known about each file: probe.py (EXIF, ffprobe, posters), the origins index
    property var probed: ({})
    property var probeQueue: []
    readonly property string probeScript: FileUtils.trimFileProtocol(Qt.resolvedUrl("../../scripts/viewer/probe.py"))
    function ensureProbe(path) {
        if (probed[path] !== undefined) return;
        const n = Object.assign({}, probed); n[path] = null; probed = n;
        probeQueue = probeQueue.concat([path]);
        pump();
    }
    function pump() {
        if (probe.running || probeQueue.length === 0) return;
        // the file landed on goes first; in Fold mode (or small folders) probe all visible tiles so every card shows dimensions
        const near = {};
        if (vw.folded || entries.length <= 24) {
            const cap = Math.min(entries.length, 40);
            for (let k = 0; k < cap; k++) near[entries[k].path] = true;
        } else {
            for (let k = Math.max(0, cur - 2); k <= Math.min(entries.length - 1, cur + 2); k++) near[entries[k].path] = true;
        }
        const stale = probeQueue.filter(p => !near[p]);
        if (stale.length > 0) { const n = Object.assign({}, probed); for (const p of stale) delete n[p]; probed = n; }
        const q = probeQueue.filter(p => near[p]);
        if (q.length === 0) { probeQueue = []; return; }
        const here = entries[cur]?.path;
        const first = q.indexOf(here) >= 0 ? here : q[0];
        probe.command = ["nice", "-n", "10", "python3", probeScript, "facts", first];
        probeQueue = q.filter(p => p !== first);
        probe.running = true;
    }
    Process {
        id: probe
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const r = JSON.parse(text); const n = Object.assign({}, vw.probed); n[r.path] = r; vw.probed = n;
                    // a video's shape comes only from the probe (turned by its rotation there); without this every
                    // video was framed 16:9 and a vertical one sat in a landscape box over its own cropped poster
                    if (r.w > 0 && r.h > 0 && vw.aspects[r.path] === undefined) vw.setAspectOf(r.path, r.w / r.h);
                } catch (e) {}
            }
        }
        onExited: vw.pump()
    }
    Process {
        id: peaksProc
        stdout: StdioCollector { onStreamFinished: { try { vw.peaks = JSON.parse(text).peaks ?? []; } catch (e) {} } }
    }
    // one Process per path: documents that fail together each keep their own command and result
    Component {
      id: pagesComp
      Process {
        id: pagesProc
        property string target: ""
        command: ["python3", vw.probeScript, "pages", target, "60"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                let pages = [];
                try { pages = JSON.parse(text).pages.map(p => "file://" + p); } catch (e) {}
                if (pages.length > 0) { const n = Object.assign({}, vw.fallback); n[pagesProc.target] = pages; vw.fallback = n; }
                else { const n = Object.assign({}, vw.fallbackFailed); n[pagesProc.target] = true; vw.fallbackFailed = n; }
                pagesProc.destroy();
            }
        }
      }
    }
    function metaOf(path) { return probed[path] ?? null; }
    function thumbOf(path) { const t = probed[path]?.thumb; return t ? "file://" + t : ""; }
    function dimsOf(path) { const m = probed[path]; return m && m.w ? [m.w, m.h] : null; }

    property var originMap: ({})
    FileView {
        id: originsFile
        path: `${Directories.state}/user/files/origins.json`
        blockLoading: false
        printErrors: false
        onLoaded: vw.loadOrigins()
    }
    function loadOrigins() { try { originMap = JSON.parse(originsFile.text() || "{}"); } catch (e) { originMap = ({}); } }
    // services/Origins.qml's appName, for the one place that needs it here
    function appName(id) {
        const a = (id ?? "").toLowerCase();
        if (a === "browser" || a === "browser-cef" || a.includes("thyris")) return "Thyris";
        if (a.startsWith("zen")) return "zen";
        if (a.includes("firefox")) return "firefox";
        if (a.includes("chrom") || a.includes("thorium")) return a.includes("thorium") ? "thorium" : "chromium";
        return a.split(".").pop();
    }
    function infoFor(e) {
        const m = metaOf(e.path);
        return { m: m, o: { home: Quickshell.env("HOME"), origin: originMap[e.path] ?? null, appName: appName, dims: dimsOf(e.path),
                 pages: e.path === entry?.path ? pdfPages : 0, paper: e.path === entry?.path ? pdfPaper : "" } };
    }
    readonly property var info: entry ? Info.facts(entry, metaOf(entry.path), infoFor(entry).o) : ({ lines: [], more: [] })
    readonly property string lineText: entry ? Info.line(entry, metaOf(entry.path), infoFor(entry).o) : ""
    readonly property string titleText: entry ? Info.title(entry.name, entry.kind, entry.at) : ""
    readonly property string captionTitle: entry ? entry.name : ""
    readonly property string captionMeta: {
        if (!entry) return "";
        const parts = [];
        if (lineText.length > 0) parts.push(lineText);
        const sz = Info.bytes(entry.size);
        if (sz.length > 0 && !lineText.includes(sz)) parts.push(sz);
        return parts.join(" · ");
    }
    readonly property string kindText: entry ? Info.kindWord(entry, metaOf(entry.path), infoFor(entry).o) : ""
    readonly property string pageText: kind === "pdf" ? Info.pageCounter(pdfPage, pdfPages) : ""
    property bool moreOn: true
    function detailOf(i) {
        const e = entries[i];
        if (!e) return "";
        const m = metaOf(e.path);
        if (e.kind === "video" || e.kind === "audio") return m ? Info.clock((m.duration ?? 0) * 1000) : "";
        if (e.kind === "image") { const d = dimsOf(e.path); return d ? d[0] + " × " + d[1] : ""; }
        if (e.kind === "pdf") return e.path === entry?.path && pdfPages > 1 ? Info.pagesOf(pdfPages) : "PDF";
        return "";
    }
    readonly property var tags: probed[entry?.path ?? ""]?.tags ?? ({})
    readonly property string folderTitle: Info.folderTitle(folder)
    readonly property string folderWhere: { const h = Quickshell.env("HOME"); return h && (folder === h || folder.indexOf(h + "/") === 0) ? "~" + folder.slice(h.length) : folder; }

    // ---- chrome on demand (bare): plain text, shown by any movement and gone after a pause
    property bool fullscreen: false
    signal toggleFullscreenRequested()
    readonly property bool videoFullscreenPlaying: fullscreen && kind === "video" && playing
    onVideoFullscreenPlayingChanged: if (videoFullscreenPlaying) { chromeOn = false; chromeIdle.stop(); }
    property bool chromeOn: true
    // only the wish for chrome eases; what shows is that times `settle`, so it leaves and returns with the picture
    property real hold: chromeOn || (mediaOn && !playing) || searchOpen || factsOn ? 1 : 0
    Behavior on hold { enabled: vw.animate; Anim { type: Anim.DefaultEffects } }
    readonly property real chrome: settle * hold
    function showChrome() { chromeOn = true; chromeIdle.restart(); }
    Timer { id: chromeIdle; interval: 2600; onTriggered: if (top.held || ctl.hovered || openMenu.shown) restart(); else vw.chromeOn = false }
    property string note: ""
    function toast(t) { note = t; noteTimer.restart(); }
    Timer { id: noteTimer; interval: 1400; onTriggered: vw.note = "" }

    // ---- keys
    focus: true
    signal closeRequested()
    function hide() { closeRequested(); }
    function key(e) {
        const shift = (e.modifiers & Qt.ShiftModifier) !== 0, ctrl = (e.modifiers & Qt.ControlModifier) !== 0;
        showChrome();
        if (openMenu.shown && openMenu.keys(e)) { e.accepted = true; return; }
        switch (e.key) {
        case Qt.Key_Left:
            if (folded) foldGrid.stepGrid(-1, 0);
            else if (shift && mediaOn) seekBy(-5000);
            else if (shift && kind === "pdf") { if (reader) reader.goTo(pdfPage - 1, true); }
            else if (kind === "image" && zoom > 1) panBy(60, 0);
            else step(-1);
            break;
        case Qt.Key_Right:
            if (folded) foldGrid.stepGrid(1, 0);
            else if (shift && mediaOn) seekBy(5000);
            else if (shift && kind === "pdf") { if (reader) reader.goTo(pdfPage + 1, true); }
            else if (kind === "image" && zoom > 1) panBy(-60, 0);
            else step(1);
            break;
        case Qt.Key_Home: goToEnd(false); break;
        case Qt.Key_End: goToEnd(true); break;
        case Qt.Key_Return: case Qt.Key_Enter:
            if (!bare || folded) settleNow(true); break;
        case Qt.Key_Up:
            if (folded) foldGrid.stepGrid(0, -1);
            else if (mediaOn) setVolume(volume + 0.05); else if (kind === "pdf") { settleNow(false); if (reader) reader.scrollBy(-90); } else if (zoom > 1) panBy(0, 60);
            break;
        case Qt.Key_Down:
            if (folded) foldGrid.stepGrid(0, 1);
            else if (mediaOn) setVolume(volume - 0.05); else if (kind === "pdf") { settleNow(false); if (reader) reader.scrollBy(90); } else if (zoom > 1) panBy(0, -60);
            break;
        case Qt.Key_PageUp: if (kind === "pdf") { settleNow(false); if (reader) reader.pageStep(-1); } break;
        case Qt.Key_PageDown: if (kind === "pdf") { settleNow(false); if (reader) reader.pageStep(1); } break;
        case Qt.Key_Space:
            if (mediaOn) togglePlay(); else if (kind === "pdf") { settleNow(false); if (reader) reader.scrollBy(reader.list.height * 0.85); }
            break;
        case Qt.Key_Tab: toggleFold(); break;
        case Qt.Key_I: toggleInfo(); break;
        case Qt.Key_Slash: openSearch(); break;
        case Qt.Key_F: if (ctrl) openSearch(); else if (kind === "video") toggleFullscreenRequested(); break;
        case Qt.Key_F11: toggleFullscreenRequested(); break;
        case Qt.Key_N: if (reader && query.length) reader.next(shift ? -1 : 1); break;
        case Qt.Key_C: if (ctrl && kind === "pdf" && reader && reader.hasSelection) { reader.copy(); toast("Copied"); } else if (ctrl) copyFile(); else if (mediaOn) cycleSubtitles(); break;
        case Qt.Key_R: turn(); break;
        case Qt.Key_O: if (entry) openWith(width - 14, 60); break;
        case Qt.Key_A: if (mediaOn) cycleAudioTrack(); break;
        case Qt.Key_M: if (mediaOn) toggleMute(); break;
        case Qt.Key_BracketLeft: if (mediaOn) { rate = Math.max(0.5, rate - 0.25); toast(rate + "×"); } break;
        case Qt.Key_BracketRight: if (mediaOn) { rate = Math.min(2, rate + 0.25); toast(rate + "×"); } break;
        case Qt.Key_Plus: case Qt.Key_Equal:
            zoomBy(1); break;
        case Qt.Key_Minus: zoomBy(-1); break;
        case Qt.Key_0: fit(); break;
        case Qt.Key_Delete: trashCurrent(); break;
        case Qt.Key_Escape:
            if (openMenu.shown) openMenu.close();
            else if (searchOpen) closeSearch();
            else if (factsOn) factsOn = false;
            else if (zoom > 1) setZoom(1);
            else if (folded) { folded = false; if (!stayInRoll) dwell.restart(); }
            else if (fullscreen) toggleFullscreenRequested();
            else hide();
            break;
        case Qt.Key_Q: hide(); break;
        default: return;
        }
        e.accepted = true;
    }
    Keys.onPressed: e => key(e)

    // ---- pointer
    HoverHandler { onPointChanged: if (vw.bare) vw.showChrome() }
    MouseArea {
        id: bg
        anchors.fill: parent
        z: -1
        hoverEnabled: false
        property real lx: 0
        property real ly: 0
        // A touchpad gesture keeps the direction it starts with until the fingers lift, as a browser
        // does: a two-finger scroll down a page is never quite straight, and a sideways sample would
        // otherwise swipe the roll mid-read. Reading a page column or a zoomed picture, sideways must
        // be clearly sideways.
        property string axis: ""
        property real ax: 0
        property real ay: 0
        Timer { id: axisIdle; interval: 150; onTriggered: { bg.axis = ""; bg.ax = 0; bg.ay = 0; } }
        onClicked: {
            vw.forceActiveFocus();
            if (vw.folded) return;
            if (vw.bare) { if (vw.mediaOn) vw.togglePlay(); else vw.chromeOn = !vw.chromeOn; }
        }
        onPressed: m => { lx = m.x; ly = m.y; }
        onPositionChanged: m => { if (pressed && vw.zoom > 1) vw.panBy(m.x - lx, m.y - ly); lx = m.x; ly = m.y; }
        onDoubleClicked: if (vw.kind === "image") vw.setZoom(vw.zoom > 1 ? 1 : 2.5)
        onWheel: w => {
            const px = w.pixelDelta, ang = w.angleDelta;
            let dx = px.x !== 0 ? px.x : ang.x / 120 * 80, dy = px.y !== 0 ? px.y : ang.y / 120 * 80;
            const touch = w.phase !== Qt.NoScrollPhase || px.x !== 0 || px.y !== 0;
            let sideways = Math.abs(dx) > Math.abs(dy);
            if (touch) {
                if (w.phase === Qt.ScrollBegin) { axis = ""; ax = 0; ay = 0; }
                axisIdle.restart();
                if (axis === "") {
                    ax += dx; ay += dy;
                    if (Math.abs(ax) + Math.abs(ay) < 6 && w.phase !== Qt.ScrollEnd) { w.accepted = true; return; }
                    const strict = vw.bare && (vw.kind === "pdf" || vw.zoom > 1);
                    axis = Math.abs(ax) > Math.abs(ay) * (strict ? 2 : 1) ? "x" : "y";
                    dx = ax; dy = ay;   // what was held back while the direction was open
                }
                sideways = axis === "x";
                if (w.phase === Qt.ScrollEnd) { axisIdle.stop(); axis = ""; ax = 0; ay = 0; }
            }
            if ((w.modifiers & Qt.ControlModifier) && vw.kind === "image") { if (!vw.bare) vw.settleNow(false); vw.setZoom(vw.zoom * Math.pow(1.002, dy)); }
            else if ((w.modifiers & Qt.ControlModifier) && vw.kind === "pdf") vw.pdfZoom = Math.max(0.6, Math.min(1.8, vw.pdfZoom * Math.pow(1.002, dy)));
            else if (sideways) {
                if (vw.zoom > 1) vw.panBy(dx, 0);
                else if (touch) vw.swipe(dx, w.phase, Date.now());
                else vw.step(dx > 0 ? -1 : 1);
            } else if (dy !== 0) vw.inside(dy, touch);
            w.accepted = true;
        }
    }
    // vertical is inside the file: a page column scrolls, a mouse wheel zooms a picture (touch pans when zoomed), a recording scrubs
    function inside(dy, touch) {
        if (folded) return;
        if (kind === "pdf") { if (!bare) settleNow(false); if (reader) reader.scrollBy(-dy); }
        else if (kind === "image") {
            if (!touch) { if (!bare) settleNow(false); zoomBy(dy > 0 ? 1 : -1); }
            else if (zoom > 1) panBy(0, dy);
        }
        else if (mediaOn) { if (touch) seekBy(-dy * 30); else seekBy(dy > 0 ? -5000 : 5000); }
    }
    PinchHandler {
        target: null
        onActiveChanged: vw.pinch(1, active)
        onActiveScaleChanged: if (active) vw.pinch(activeScale, true)
    }
    // A finger, as a touchpad's two: sideways steps the roll (or pans a zoomed picture), up and down is inside the file
    // (a page column scrolls, a zoomed picture pans). Pages and the roll took only the wheel, so on a touch screen a
    // drag moved nothing.
    DragHandler {
        id: finger
        target: null
        acceptedDevices: PointerDevice.TouchScreen
        maximumPointCount: 1              // two are the pinch
        property real lx: 0
        property real ly: 0
        property string axis: ""
        onActiveChanged: {
            lx = 0; ly = 0; axis = "";
            if (!active) vw.swipeEnd();
        }
        onActiveTranslationChanged: {
            if (!active) return;
            const t = activeTranslation, dx = t.x - lx, dy = t.y - ly;
            lx = t.x; ly = t.y;
            if (axis === "") {
                const strict = vw.bare && (vw.kind === "pdf" || vw.zoom > 1);   // as the touchpad decides it
                axis = Math.abs(t.x) > Math.abs(t.y) * (strict ? 2 : 1) ? "x" : "y";
            }
            if (axis === "y") vw.inside(dy, true);
            else if (vw.zoom > 1) { if (vw.panBy) vw.panBy(dx, 0); else { vw.panX += dx; vw.clampPan(); } }
            else vw.swipe(dx / 1.6, Qt.ScrollUpdate, Date.now());   // the roll under the finger: a touchpad moves it 1.6 times
        }
    }

    // Bare-mode matte darkroom ground (seamless full-bleed stage, zero inner picture frame)
    S.MaterialSurface {
        x: 0
        y: 0
        width: vw.stageW
        height: vw.height
        z: -2
        radius: 0
        role: 1
        fillColor: Qt.darker(S.DS.baseCool, 1.32)
        edgeColor: "transparent"
        opacity: vw.settle * (1 - vw.fold) * 0.96
    }

    // ================================================================ the frames
    // only the files near the roll (what Frame shows is within 5 of pos) and the landed one have a frame
    readonly property int centre: Math.max(0, Math.min(entries.length - 1, Math.round(pos)))
    readonly property var windowed: {
        const w = [], n = entries.length;
        for (let i = Math.max(0, centre - 5); i <= Math.min(n - 1, centre + 5); i++) w.push(i);
        if (landed >= 0 && landed < n && w.indexOf(landed) < 0) { w.push(landed); w.sort((a, b) => a - b); }
        return w;
    }
    property int framesMade: 0
    Repeater {
        model: ScriptModel { values: vw.windowed }
        Frame { v: vw }
    }

    // ================================================================ the roll's own text
    // Arena centered editorial caption directly above hairline scrub ticks (matches council_r7/12!)
    Column {
        id: caption
        anchors.horizontalCenter: parent.horizontalCenter
        y: vw.height - 114
        width: Math.min(vw.width - 64, 560)
        spacing: 3
        opacity: vw.rollOp * vw.still * Math.max(0, 1 - 3 * vw.settle)
        visible: opacity > 0.01 && vw.entry !== null && vw.kind !== "audio"

        S.TText {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(implicitWidth, parent.width)
            elide: Text.ElideMiddle
            text: vw.captionTitle
            role: "section"
            size: 16
            wght: 540
            ink: "main"
        }
        S.TText {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(implicitWidth, parent.width)
            elide: Text.ElideRight
            text: vw.searchLift > 0.5 ? "Page " + (vw.pdfPage + 1) + " of " + vw.pdfPages : vw.captionMeta
            role: "meta"
            size: 13
            tabular: true
            ink: "meta"
        }
    }
    Item {
        x: vw.fx
        y: vw.ry + vw.curH + 24
        width: vw.curW
        opacity: vw.rollOp * vw.still
        visible: opacity > 0.01 && vw.kind === "audio"
        VT { text: vw.tags.title || vw.titleText; font.pixelSize: 28; font.weight: Font.DemiBold; width: parent.width; elide: Text.ElideRight }
        VT { y: 40; ink: 1; font.pixelSize: 16; width: parent.width; elide: Text.ElideRight; text: Info.join([vw.tags.artist, vw.tags.album, vw.tags.date]) }
        VT { y: 72; ink: 2; font.pixelSize: 13; width: parent.width; elide: Text.ElideRight; text: vw.lineText }
    }
    // facts pulled up under the frame (i)
    Facts {
        id: rollFacts
        x: Math.max(24, Math.min(vw.width - vw.factsW - 24, vw.fx))
        y: vw.ry + vw.curH + 26 + 44
        colWidth: Math.min(420, vw.factsW)
        info: vw.kind === "audio" ? ({ lines: [], more: [] }) : vw.info
        moreOn: vw.moreOn
        onMoreToggled: vw.moreOn = !vw.moreOn
        onCopyPath: vw.copyPath()
        opacity: vw.facts * vw.facts * vw.rollOp * vw.still
        visible: opacity > 0.01
    }
    // one row of ticks, whose meaning follows the file
    FileTicks {
        v: vw
        x: vw.cx - width / 2
        y: vw.height - 52
        opacity: vw.rollOp * vw.still * (vw.kind === "image" || vw.kind === "file" || vw.kind === "" ? 1 : 0)
        visible: opacity > 0.01
    }
    PdfTicks {
        v: vw
        x: vw.fx
        width: vw.curW
        y: vw.height - 72
        opacity: vw.rollOp * vw.still * (vw.kind === "pdf" && vw.pdfPages > 1 ? 1 : 0)
        visible: opacity > 0.01
    }

    // ================================================================ one transport for video and audio, roll to bare
    Rectangle {
        // under the bare video transport: the picture's own bottom edge fades to the ground
        x: 0
        y: vw.height - 190
        width: vw.stageW
        height: 190
        radius: S.DS.rPanel
        opacity: vw.hold * Math.min(1, vw.settle * 2.5) * (vw.kind === "video" ? 1 : 0)
        visible: opacity > 0.01
        gradient: Gradient {
            GradientStop { position: 0; color: "transparent" }
            GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.7) }
        }
    }
    Transport {
        v: vw
        audio: vw.kind === "audio"
        readonly property real brx: vw.kind === "audio" ? vw.bareRect("audio").x : 0
        x: vw.lerp(vw.fx, brx, vw.settle)
        y: vw.kind === "audio" ? vw.lerp(vw.height - 124, vw.height * 0.805, vw.settle) : vw.height - 86
        width: vw.lerp(vw.curW, (vw.kind === "audio" ? vw.width : vw.stageW) - 2 * brx, vw.settle)
        pad: vw.kind === "audio" ? 0 : 28 * vw.settle
        opacity: vw.mediaOn ? Math.max(vw.rollOp * vw.still, vw.hold * Math.min(1, vw.settle * 2.5) * (vw.landed === vw.cur ? 1 : 0)) : 0
        visible: opacity > 0.01
    }

    // ================================================================ the search: the caption turns into it
    Item {
        id: search
        // bare: centred, 420 wide, but never over the controls or their counter; narrower and to the left when the window is
        readonly property real room: ctl.x - 16
        readonly property real bw: Math.max(200, Math.min(420, room - 24 - 120))
        readonly property real bx: Math.max(24, Math.min((vw.stageW - bw) / 2, room - bw))
        x: vw.lerp(vw.fx, bx, vw.settle)
        y: vw.lerp(vw.ry + vw.curH + 20, 24, vw.settle)
        width: vw.lerp(vw.curW, bw, vw.settle)
        height: 40
        opacity: vw.searchOpen ? 1 : 0
        visible: opacity > 0.01
        z: 25
        Behavior on opacity { enabled: vw.animate; Anim { type: Anim.FastEffects } }
        VGlyph { y: 3; text: "search"; ink: 2 }
        TextInput {
            id: searchField
            x: 32
            y: 3
            width: parent.width - 32 - 130
            color: vw.main
            selectionColor: vw.hit
            selectedTextColor: vw.ground
            font.family: Appearance.font.family.main
            font.pixelSize: 18
            renderType: Text.NativeRendering
            clip: true
            cursorDelegate: Rectangle { width: 1.5; color: vw.main }
            onTextChanged: vw.query = text
            Keys.onPressed: e => {
                if (e.key === Qt.Key_Escape) { vw.closeSearch(); e.accepted = true; }
                else if (e.key === Qt.Key_Tab || e.key === Qt.Key_Backtab) { e.accepted = true; }
                else if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && vw.reader) { vw.reader.next((e.modifiers & Qt.ShiftModifier) ? -1 : 1); e.accepted = true; }
            }
        }
        VT {
            x: parent.width - width
            y: 6
            ink: 1
            text: vw.query.length === 0 ? "" : !vw.reader || vw.reader.search.count === 0 ? "No matches" : (vw.reader.search.currentResult + 1) + " of " + vw.reader.search.count
        }
        Rectangle { y: 36; width: parent.width; height: 1; color: vw.hair; opacity: vw.settle }
    }

    // ================================================================ Stratum Top Theater Bar
    // Sits cleanly inside Plane 0 below the 20px Headband / 32px Buttons crown (zero collision).
    readonly property alias titleBar: top
    Item {
        id: top
        y: vw.topClearance
        readonly property alias controls: ctlRow
        readonly property bool held: hov.hovered
        readonly property bool hiddenForVideo: vw.videoFullscreenPlaying && !vw.searchOpen && !vw.factsOn && !openMenu.shown
        width: vw.stageW
        height: 44
        opacity: hiddenForVideo ? 0 : 1
        visible: !hiddenForVideo
        z: 35

        HoverHandler { id: hov; onHoveredChanged: if (hovered) vw.showChrome() }

        // Left: Viewer wordmark + live counter
        Row {
            anchors.left: parent.left
            anchors.leftMargin: 20
            anchors.verticalCenter: parent.verticalCenter
            spacing: 10

            S.TText {
                anchors.verticalCenter: parent.verticalCenter
                text: "Viewer"
                role: "section"
                size: 16
                wght: 580
                ink: "main"
            }
            Rectangle {
                visible: vw.listTotal > 0
                width: 1; height: 13
                anchors.verticalCenter: parent.verticalCenter
                color: S.DS.hairlineSoft
            }
            S.TText {
                visible: vw.listTotal > 0
                anchors.verticalCenter: parent.verticalCenter
                text: vw.kind === "pdf" && vw.pdfPages > 1
                    ? `Page ${Info.pageCounter(vw.pdfPage, vw.pdfPages)}`
                    : `${vw.listStart + Math.max(0, vw.landed) + 1} of ${vw.listTotal}`
                role: "meta"
                size: 13
                tabular: true
                ink: "meta"
            }
        }

        // Exact center-anchored spatial mode switcher: Roll | Bare | Fold
        S.TSegmented {
            visible: vw.entries.length > 0 && !(vw.searchOpen && vw.bare)
            anchors.centerIn: parent
            model: ["Roll", "Bare", "Fold"]
            currentIndex: vw.folded ? 2 : vw.bare ? 1 : 0
            onActivated: idx => {
                if (idx === 0) { vw.stayInRoll = true; vw.folded = false; vw.unsettle(); dwell.stop(); }
                else if (idx === 1) { vw.stayInRoll = false; vw.folded = false; vw.settleNow(false); }
                else { vw.folded = true; vw.settle = 0; dwell.stop(); }
            }
        }

        // Right: Zoom (- 100% +) + Rotate + Info (clean Arena controls!)
        Item {
            id: ctl
            readonly property bool hovered: hovC.hovered
            anchors.right: parent.right
            anchors.rightMargin: 20
            anchors.verticalCenter: parent.verticalCenter
            width: ctlRow.implicitWidth
            height: 32
            HoverHandler { id: hovC; onHoveredChanged: if (hovered) vw.showChrome() }

            Row {
                id: ctlRow
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                readonly property bool pic: vw.kind === "image"
                readonly property bool paged: vw.kind === "pdf"
                readonly property bool inFile: !vw.folded && (pic || paged)

                S.TButton {
                    visible: ctlRow.inFile
                    icon: "remove"; variant: "word"; compact: true
                    tooltip: "Zoom out (-)"
                    enabled: ctlRow.paged ? vw.pdfZoom > 0.65 : vw.zoom > 1.01
                    onClicked: vw.zoomBy(-1)
                }
                S.TButton {
                    visible: ctlRow.inFile
                    text: Math.round((ctlRow.paged ? vw.pdfZoom : vw.zoom) * 100) + "%"
                    variant: "word"; compact: true
                    tooltip: "Reset zoom (0)"
                    onClicked: vw.fit()
                }
                S.TButton {
                    visible: ctlRow.inFile
                    icon: "add"; variant: "word"; compact: true
                    tooltip: "Zoom in (+)"
                    onClicked: vw.zoomBy(1)
                }
                S.TButton {
                    visible: !vw.folded && ctlRow.pic
                    icon: "refresh"; variant: "word"; compact: true
                    tooltip: "Rotate 90° (R)"
                    onClicked: vw.turn()
                }
                S.TButton {
                    icon: "info"
                    variant: vw.factsOn ? "subtle" : "word"
                    compact: true
                    tooltip: vw.factsOn ? "Hide info (I)" : "File info (I)"
                    onClicked: vw.toggleInfo()
                }
            }
        }
    }

    // Bare Mode Ultra-Quiet Footer Strip (matches council_r7/13_viewer_bare_moss.png!)
    RowLayout {
        id: bareFooter
        visible: vw.bare && !vw.folded && !top.hiddenForVideo && vw.entry !== null && vw.kind !== "video" && vw.kind !== "audio"
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.rightMargin: 28 + vw.leafReserve
        anchors.leftMargin: 28
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 12
        spacing: 12
        z: 22

        S.TText {
            text: vw.captionTitle
            role: "row"
            size: 13
            wght: 520
            ink: "main"
            elide: Text.ElideMiddle
        }
        S.TText {
            Layout.fillWidth: true
            text: vw.captionMeta
            role: "meta"
            size: 13
            tabular: true
            ink: "meta"
            elide: Text.ElideRight
        }
        S.TButton {
            visible: vw.entries.length > 1
            icon: "chevron_left"; variant: "word"; compact: true
            tooltip: "Previous (←)"
            enabled: vw.cur > 0
            onClicked: vw.step(-1)
        }
        S.TButton {
            visible: vw.entries.length > 1
            icon: "chevron_right"; variant: "word"; compact: true
            tooltip: "Next (→)"
            enabled: vw.cur < vw.entries.length - 1
            onClicked: vw.step(1)
        }
    }
    // Stratum action list inside Facts footer (flush-aligned with Size/Pixels labels, zero duplicate Rotate)
    component Actions: Column {
        width: parent.width
        spacing: 2
        Repeater {
            model: (vw.kind === "image" ? [["wallpaper", "Set as wallpaper"]] : [])
                .concat([["open_in_new", "Open with…"], ["folder_open", "Show in Files"], ["content_copy", "Copy"], ["delete", "Move to trash"]])
            Item {
                id: act
                required property var modelData
                required property int index
                width: parent.width
                height: 32
                Rectangle {
                    anchors { fill: parent; leftMargin: -8; rightMargin: -8 }
                    radius: S.DS.rControl
                    color: actHov.hovered ? S.DS.washSubtle : "transparent"
                }
                Row {
                    id: actRow
                    x: 0
                    spacing: 10
                    anchors.verticalCenter: parent.verticalCenter
                    S.TGlyph { text: act.modelData[0]; size: 17; ink: actHov.hovered ? "main" : "sec"; anchors.verticalCenter: parent.verticalCenter }
                    S.TText { text: act.modelData[1]; role: "row"; size: 13; wght: 480; ink: actHov.hovered ? "main" : "sec"; anchors.verticalCenter: parent.verticalCenter }
                }
                HoverHandler { id: actHov; cursorShape: Qt.PointingHandCursor }
                TapHandler {
                    onTapped: {
                        const g = act.modelData[0];
                        if (g === "open_in_new") { const p = act.mapToItem(vw, 0, act.height + 6); vw.openWith(p.x + act.width, p.y); }
                        else if (g === "folder_open") vw.showInPinax();
                        else if (g === "wallpaper") vw.setAsWallpaper();
                        else if (g === "delete") vw.trashCurrent();
                        else vw.copyFile();
                    }
                }
            }
        }
    }
    // a PDF's pages down the left edge, when there is more than one
    Item {
        id: strip
        x: 0
        y: 0
        width: vw.stripW
        height: vw.height
        z: 10
        opacity: vw.settle * vw.settle * vw.settle * (vw.kind === "pdf" && vw.landed === vw.cur && vw.pdfPages > 1 && vw.reader !== null ? 1 : 0)
        visible: opacity > 0.01
        ListView {
            id: thumbs
            anchors.fill: parent
            anchors.topMargin: vw.pdfHead - 8
            anchors.leftMargin: 16
            anchors.bottomMargin: 8
            clip: true
            model: vw.pdfPages
            spacing: 10
            boundsBehavior: Flickable.StopAtBounds
            bottomMargin: 16
            Connections { target: vw; function onPdfPageChanged() { if (!thumbs.dragging) thumbs.positionViewAtIndex(vw.pdfPage, ListView.Contain); } }
            delegate: Item {
                id: th
                required property int index
                readonly property bool cur: index === vw.pdfPage
                readonly property real ratio: vw.reader ? (vw.reader.searchable ? vw.reader.sizeOf(index).height / vw.reader.sizeOf(index).width : vw.reader.firstRatio) : 1.414
                width: 64
                height: 58 * ratio + 24
                ClippingRectangle {
                    width: 58
                    height: 58 * th.ratio
                    radius: 4
                    color: Qt.rgba(0.984, 0.980, 0.973, 1.0)
                    opacity: 1
                    Behavior on opacity { enabled: vw.animate; Anim { type: Anim.FastEffects } }
                    Loader {
                        anchors.fill: parent
                        source: vw.reader && vw.reader.images.length > 0 ? "" : Qt.resolvedUrl("lazy/PdfThumbTile.qml")
                        sourceComponent: vw.reader && vw.reader.images.length > 0 ? thImg : null
                        onLoaded: if (item && "vw" in item) { item.vw = vw; item.pageIndex = Qt.binding(() => th.index); }
                    }
                    Component { id: thImg; Image { source: vw.reader ? (vw.reader.images[th.index] ?? "") : ""; asynchronous: true; fillMode: Image.PreserveAspectFit; smooth: true; sourceSize.width: 128 } }
                    Rectangle { anchors.fill: parent; radius: 4; color: "transparent"; border.width: th.cur ? 2 : 0; border.color: S.DS.accent }
                }
                VT { y: 58 * th.ratio + 4; width: 58; horizontalAlignment: Text.AlignHCenter; text: th.index + 1; font.pixelSize: 12; ink: th.cur ? 0 : 1 }
                Rectangle { visible: (vw.pdfCounts[th.index] ?? 0) > 0; x: 58 + 3; y: 4; width: 6; height: 6; radius: 3; color: vw.hit }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: vw.pdfGoTo(th.index) }
            }
        }
    }
    // the document down the right edge
    PdfRuler {
        v: vw
        x: vw.stageW - 34
        y: vw.height * 0.12
        height: vw.height * 0.76
        opacity: vw.chrome * (vw.kind === "pdf" && vw.pdfMarks.length > 0 ? 1 : 0)
        visible: opacity > 0.01
        z: 20
    }
    // Plane 0-R Stratum Inspector Sheet (rendered by MaterialWindow depth_window.frag when hosted in viewer.qml;
    // falls back to a rounded MaterialSurface when embedded standalone without MaterialWindow).
    Item {
        id: leaf
        x: vw.width - width
        y: 0
        width: Math.max(0, Math.round(vw.leafShownW))
        height: vw.height - y
        visible: width >= 12
        clip: true
        z: 30

        S.MaterialSurface {
            visible: !vw.externalInspectorSheet
            anchors.fill: parent
            radius: S.DS.rPanel
            role: 1
            fillColor: S.DS.baseWarm
            edgeColor: "transparent"
        }

        Item {
            id: leafBody
            x: 0
            y: 0
            width: vw.leafW
            height: parent.height

            // Drawer header (54px — aligns flush with Plane 0's top theater bar)
            Item {
                id: leafHead
                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                height: S.DS.headerH
                S.TText {
                    x: 20; anchors.verticalCenter: parent.verticalCenter
                    text: "Info"
                    role: "section"; size: 15; wght: 580; ink: "main"
                }
                S.TButton {
                    anchors.right: parent.right; anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "close"
                    variant: "word"
                    compact: true
                    tooltip: "Close info (I)"
                    onClicked: vw.factsOn = false
                }
                Rectangle {
                    anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                    anchors.leftMargin: 20; anchors.rightMargin: 20
                    height: 1; color: S.DS.hairlineSoft
                }
            }

            // Cohesive scrollable body: 8px side clearance inside clip so row hover washes stay smoothly rounded
            Flickable {
                id: leafFlick
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: leafHead.bottom
                anchors.bottom: parent.bottom
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                anchors.topMargin: 14
                anchors.bottomMargin: 14
                contentWidth: width
                contentHeight: leafCol.implicitHeight + 8
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: leafCol
                    x: 8
                    width: leafFlick.width - 16
                    spacing: 16

                    Facts {
                        id: leafFacts
                        colWidth: leafCol.width
                        info: vw.info
                        moreOn: vw.moreOn
                        onMoreToggled: vw.moreOn = !vw.moreOn
                        onCopyPath: vw.copyPath()
                    }

                    Rectangle {
                        width: leafCol.width
                        height: 1
                        color: S.DS.hairlineSoft
                    }

                    Item {
                        width: leafCol.width
                        height: leafActs.implicitHeight
                        Actions { id: leafActs }
                    }
                }
            }
        }
    }
    // audio, bare: the track beside its cover
    Item {
        x: vw.width * 0.447
        y: vw.height * 0.227
        width: vw.width * 0.447 - 60
        opacity: vw.kind === "audio" ? vw.settle * vw.still * (vw.landed === vw.cur ? 1 : 0) : 0
        visible: opacity > 0.01
        VT { width: parent.width; elide: Text.ElideRight; text: vw.tags.title || vw.titleText; font.pixelSize: 44; font.weight: Font.DemiBold }
        VT { y: 62; width: parent.width; elide: Text.ElideRight; ink: 1; font.pixelSize: 22; text: vw.tags.artist ?? "" }
        VT { y: 98; width: parent.width; elide: Text.ElideRight; ink: 2; font.pixelSize: 16; text: Info.join([vw.tags.album, vw.tags.date]) }
        Facts {
            id: songFacts
            y: 150
            colWidth: 360
            opacity: vw.facts
            visible: opacity > 0.01
            info: vw.info
            moreOn: vw.moreOn
            onMoreToggled: vw.moreOn = !vw.moreOn
            onCopyPath: vw.copyPath()
        }
        Actions { y: 150 + songFacts.height + 28; opacity: vw.facts; visible: opacity > 0.01 }
    }

    // ================================================================ true multi-row Contact Sheet (Fold)
    FoldGrid {
        id: foldGrid
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.rightMargin: vw.leafReserve
        anchors.top: top.bottom
        anchors.bottom: parent.bottom
        v: vw
        z: 28
        opacity: vw.fold
        visible: opacity > 0.01
    }

    // ================================================================ small things
    S.MaterialSurface {
        visible: vw.note.length > 0
        x: Math.round((vw.stageW - width) / 2)
        y: vw.height - 150
        z: 40
        width: noteLabel.implicitWidth + 28
        height: noteLabel.implicitHeight + 14
        radius: S.DS.rPill
        role: 2
        fillColor: Qt.alpha(Qt.darker(S.DS.baseCool, 1.45), 0.90)
        edgeColor: S.DS.hairlineSoft
        S.TText {
            id: noteLabel
            anchors.centerIn: parent
            text: vw.note
            role: "row"
            size: 14
            wght: 500
            ink: "main"
        }
    }
    // Open with: the applications that take this file, the system's default first
    Item {
        id: openMenu
        property var apps: []
        property string path: ""
        property bool shown: false
        property real menuX: 0
        property real menuY: 0
        property int sel: -1                  // the row the keys are on
        FontMetrics {
            id: openMenuFm
            font.family: S.DS.fontMain
            font.pixelSize: Math.max(13, Math.round(14 * S.DS.fontScale))
        }
        readonly property real rowW: {
            let maxW = 208;
            for (let i = 0; i < apps.length; i++) {
                const a = apps[i];
                const lead = a.file.length > 0 ? 38 : 12;
                const w = lead + Math.ceil(openMenuFm.advanceWidth(a.label ?? "")) + 20;
                if (w > maxW) maxW = w;
            }
            return Math.min(maxW, Math.max(208, vw.width - 36));
        }
        function open() { sel = apps.length > 0 && apps[0].file.length > 0 ? 0 : -1; shown = true; }
        function close() { shown = false; }
        function launch(a) { close(); Quickshell.execDetached(["gio", "launch", a.file, path]); }
        // Up and Down move, Enter opens, Escape (handled with the other keys) closes
        function keys(e) {
            const n = apps.filter(a => a.file.length > 0).length;
            if (e.key === Qt.Key_Down && n > 0) sel = (sel + 1) % n;
            else if (e.key === Qt.Key_Up && n > 0) sel = (sel - 1 + n) % n;
            else if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && sel >= 0 && sel < n) launch(apps[sel]);
            else return e.key !== Qt.Key_Escape;
            return true;
        }
        anchors.fill: parent
        z: 60
        opacity: shown ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { enabled: vw.animate; Anim { type: Anim.FastEffects } }
        MouseArea { anchors.fill: parent; enabled: openMenu.shown; onPressed: openMenu.close() }
        Item {
            id: openMenuCard
            x: Math.max(12, Math.min(vw.width - width - 12, openMenu.menuX - width))
            y: Math.max(12, Math.min(vw.height - height - 12, openMenu.menuY))
            width: openMenu.rowW + 12
            height: appList.implicitHeight + 12

            S.MaterialSurface {
                anchors.fill: parent
                radius: S.DS.rGroup
                role: 2
                fillColor: Qt.alpha(S.DS.bgElevated, 0.96)
                edgeColor: S.DS.hairlineSoft
            }
            Column {
                id: appList
                x: 6; y: 6
                spacing: 2
                Repeater {
                    model: openMenu.apps
                    delegate: Item {
                        required property var modelData
                        required property int index
                        width: openMenu.rowW
                        height: 34
                        Rectangle {
                            anchors.fill: parent
                            radius: S.DS.rControl
                            color: !modelData.file.length ? "transparent"
                                 : pick.pressed ? S.DS.washActive
                                 : (pick.containsMouse || index === openMenu.sel) ? S.DS.washSubtle : "transparent"
                        }
                        readonly property string iconFile: modelData.icon.length > 0 ? Quickshell.iconPath(modelData.icon, true) : ""
                        IconImage {
                            anchors.left: parent.left
                            anchors.leftMargin: 9
                            anchors.verticalCenter: parent.verticalCenter
                            visible: parent.iconFile.length > 0
                            implicitSize: 20
                            source: parent.iconFile
                        }
                        // an app with no icon in the theme gets a Tacit symbol, never a placeholder dot
                        S.TGlyph {
                            anchors.left: parent.left
                            anchors.leftMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            visible: modelData.file.length > 0 && parent.iconFile.length === 0
                            text: "apps"
                            size: 18
                            ink: "sec"
                        }
                        S.TText {
                            anchors.left: parent.left
                            anchors.leftMargin: modelData.file.length > 0 ? 38 : 12
                            anchors.right: parent.right
                            anchors.rightMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.label
                            elide: Text.ElideRight
                            role: "row"
                            size: 14
                            wght: 460
                            ink: modelData.file.length ? "main" : "meta"
                        }
                        MouseArea {
                            id: pick
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: modelData.file.length > 0
                            cursorShape: Qt.PointingHandCursor
                            onPressed: S.DS.markPointer()
                            onClicked: openMenu.launch(modelData)
                        }
                    }
                }
            }
        }
    }
    // a locked PDF
    property var lockedDoc: null
    Item {
        id: lock
        readonly property bool shown: vw.kind === "pdf" && vw.lockedDoc !== null && !vw.folded
        visible: shown
        x: Math.round((vw.stageW - width) / 2)
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(384, Math.max(280, vw.stageW - 48))
        height: lockCol.implicitHeight + 36
        z: 50
        property bool tried: false
        property bool wrong: false
        Connections { target: vw.lockedDoc; function onPasswordRequired() { if (lock.tried) lock.wrong = true; } }
        onShownChanged: { if (shown) pass.forceActiveFocus(); else { tried = false; wrong = false; } }

        S.MaterialSurface {
            anchors.fill: parent
            radius: S.DS.rGroup
            role: 2
            fillColor: Qt.alpha(S.DS.bgElevated, 0.96)
            edgeColor: S.DS.hairlineSoft
        }

        Column {
            id: lockCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 18
            spacing: 12

            Row {
                spacing: 8
                S.TGlyph { anchors.verticalCenter: parent.verticalCenter; text: "lock"; size: 18; ink: "sec" }
                S.TText { anchors.verticalCenter: parent.verticalCenter; text: "This file is locked"; role: "section"; size: 15; wght: 560; ink: "main" }
            }

            Item {
                width: parent.width
                height: 36

                S.MaterialSurface {
                    anchors.fill: parent
                    radius: S.DS.rControl
                    role: 0
                    fillColor: S.DS.washWell
                    edgeColor: pass.activeFocus ? Qt.alpha(S.DS.accent, 0.55) : "transparent"
                    hovered: pass.activeFocus
                }
                TextInput {
                    id: pass
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    verticalAlignment: TextInput.AlignVCenter
                    color: S.DS.inkMain
                    selectionColor: Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.28)
                    selectedTextColor: S.DS.inkMain
                    echoMode: TextInput.Password
                    font.family: S.DS.fontMain
                    font.pixelSize: Math.max(13, Math.round(14 * S.DS.fontScale))
                    font.hintingPreference: Font.PreferNoHinting
                    renderType: Text.NativeRendering
                    clip: true
                    cursorDelegate: Rectangle { width: 1.5; color: S.DS.inkMain }
                    onAccepted: { if (vw.lockedDoc && text.length) { lock.tried = true; vw.lockedDoc.password = text; } text = ""; }
                    Keys.onEscapePressed: vw.forceActiveFocus()
                    Keys.onTabPressed: e => { e.accepted = true; }
                    Keys.onBacktabPressed: e => { e.accepted = true; }
                }
                S.TText {
                    anchors.left: parent.left
                    anchors.leftMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    visible: pass.text.length === 0
                    text: "Password"
                    role: "row"
                    size: 13
                    ink: "faint"
                }
            }

            S.TText {
                width: parent.width
                wrapMode: Text.WordWrap
                role: "meta"
                size: 13
                ink: lock.wrong ? "risk" : "meta"
                text: lock.wrong ? "That password didn't open it. Try again." : "Type the password and press Enter."
            }
        }
    }
    VT {
        visible: vw.entries.length === 0
        anchors.centerIn: parent
        ink: 2
        text: "Nothing to show"
    }

    function state() {
        return JSON.stringify({ path: entry?.path ?? "", kind: kind, index: cur, count: entries.length, mode: folded ? "fold" : bare ? "bare" : "roll",
            settle: settle, page: pdfPage, pages: pdfPages, query: query, matches: reader?.search.count ?? 0,
            position: position, duration: mediaL.item ? mediaL.item.rawDuration : 0, playing: playing });
    }
}
