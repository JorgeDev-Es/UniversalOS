import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S

/**
 * Workspace 4: PDF & Visual Media Reader (`kind: "image"` & `kind: "pdf"`).
 * - Centered typographic page stepper (`‹  Page 1 of 2  ›`) over fit-to-width warm archival paper `#edeae3`.
 * - Quiet inline note strip (`Note ① · Page 1 ×`) synced with the single left composer (zero duplicate input boxes).
 * - Unboxed single-line footer directly on the raised sheet (`Add note`, `Black out`, `Keep for later`, `Open in app`, plus `Tone` for photos).
 * - Irreversible solid matte `#121112` redaction staged on a `-redacted.png` copy (original file untouched).
 */
Item {
    id: mediaRoot

    property var model: null
    property var view: null
    property var savedState: null
    property real bottomInset: 0
    property bool syncingMedia: false
    property bool _emittingSnapshot: false
    property var _lastEmittedSnapshot: null
    property real _pendingScrollY: 0

    function isPdfView(v, p) {
        const kind = String(v?.kind ?? "").trim().toLowerCase();
        const path = String(p ?? v?.path ?? "").trim();
        if (kind === "image") return false;
        return kind === "pdf" || /\.pdf$/i.test(path);
    }

    readonly property string mediaPath: String(mediaRoot.view?.path ?? "").trim()
    readonly property bool isPdf: mediaRoot.isPdfView(mediaRoot.view, mediaRoot.mediaPath)
    readonly property bool softwareRendering: S.DS.softwareBackend
        || GraphicsInfo.api === GraphicsInfo.Software
        || GraphicsInfo.api === GraphicsInfo.Unknown

    property int imgRev: 0
    property int pdfPageCount: 0
    property int currentPage: 0
    property string pdfError: ""
    property var pdfLazyObj: null
    property bool redactingPdf: false
    property bool _pdfRedactQueued: false
    property string pendingPdfRedactDest: ""
    property string _lastViewPageKey: ""

    readonly property real _imgFitW: {
        if (mediaRoot.isPdf || previewImg.implicitWidth <= 0 || previewImg.implicitHeight <= 0
                || spatialCanvas.width <= 0 || spatialCanvas.height <= 0)
            return Math.max(1, spatialCanvas.width);
        const scale = Math.min(spatialCanvas.width / previewImg.implicitWidth, spatialCanvas.height / previewImg.implicitHeight);
        return Math.max(1, Math.round(previewImg.implicitWidth * scale));
    }
    readonly property real _imgFitH: {
        if (mediaRoot.isPdf || previewImg.implicitWidth <= 0 || previewImg.implicitHeight <= 0
                || spatialCanvas.width <= 0 || spatialCanvas.height <= 0)
            return Math.max(1, spatialCanvas.height);
        const scale = Math.min(spatialCanvas.width / previewImg.implicitWidth, spatialCanvas.height / previewImg.implicitHeight);
        return Math.max(1, Math.round(previewImg.implicitHeight * scale));
    }
    readonly property real _imgZoomW: Math.max(1, Math.round(mediaRoot._imgFitW * mediaRoot.zoomLevel))
    readonly property real _imgZoomH: Math.max(1, Math.round(mediaRoot._imgFitH * mediaRoot.zoomLevel))
    readonly property bool imgScrollable: !mediaRoot.isPdf && (imgFlick.contentWidth > imgFlick.width + 1 || imgFlick.contentHeight > imgFlick.height + 1)

    readonly property real contentRectX: {
        if (mediaRoot.isPdf && mediaRoot.pdfLazyObj && mediaRoot.pdfLazyObj.sheetW > 0)
            return Number(mediaRoot.pdfLazyObj.sheetX || 0);
        if (!mediaRoot.isPdf && previewImg.implicitWidth > 0)
            return mediaExportLayer.x - imgFlick.contentX;
        return 0;
    }
    readonly property real contentRectY: {
        if (mediaRoot.isPdf && mediaRoot.pdfLazyObj && mediaRoot.pdfLazyObj.sheetH > 0)
            return Number(mediaRoot.pdfLazyObj.sheetY || 0);
        if (!mediaRoot.isPdf && previewImg.implicitHeight > 0)
            return mediaExportLayer.y - imgFlick.contentY;
        return 0;
    }
    readonly property real contentRectW: {
        if (mediaRoot.isPdf && mediaRoot.pdfLazyObj && mediaRoot.pdfLazyObj.sheetW > 0)
            return Number(mediaRoot.pdfLazyObj.sheetW);
        if (!mediaRoot.isPdf && previewImg.implicitWidth > 0)
            return mediaRoot._imgZoomW;
        return Math.max(1, spatialCanvas.width);
    }
    readonly property real contentRectH: {
        if (mediaRoot.isPdf && mediaRoot.pdfLazyObj && mediaRoot.pdfLazyObj.sheetH > 0)
            return Number(mediaRoot.pdfLazyObj.sheetH);
        if (!mediaRoot.isPdf && previewImg.implicitHeight > 0)
            return mediaRoot._imgZoomH;
        return Math.max(1, spatialCanvas.height);
    }

    readonly property var selectedPinObj: {
        if (mediaRoot.selectedPinId < 0 || !Array.isArray(mediaRoot.pins)) return null;
        for (let i = 0; i < mediaRoot.pins.length; i++) {
            if (mediaRoot.pins[i] && mediaRoot.pins[i].id === mediaRoot.selectedPinId)
                return mediaRoot.pins[i];
        }
        return null;
    }

    property string activeDrawer: ""      // "" | "pins" | "adjust"
    property real warmthVal: 0.0
    property real contrastVal: 0.0
    property real zoomLevel: 1.0
    property bool holdingOrig: false

    // Spatial notes: [{ id, num, page, nx, ny, title, note, resolved }]
    property var pins: []
    property int nextPinNum: 1
    property int selectedPinId: -1

    // Matte #121112 redaction rects
    property var redactions: []
    property string lastRedactedPath: ""

    // Region drag selection state
    property bool lassoDragging: false
    property bool lassoActive: false
    property real lassoStartX: 0
    property real lassoStartY: 0
    property real lassoX: 0
    property real lassoY: 0
    property real lassoW: 0
    property real lassoH: 0

    readonly property var ocrRegions: {
        const list = mediaRoot.view?.ocrRegions;
        if (!Array.isArray(list)) return [];
        return list.filter(r => r && (r.page === undefined || Number(r.page) === mediaRoot.currentPage));
    }
    readonly property bool hasSpatialOcr: mediaRoot.ocrRegions.some(r => r && r.nx !== undefined && r.ny !== undefined)

    // Exact solid matte #121112 (RGB 18, 17, 18, opaque 1.0)
    readonly property color matteRedactColor: Qt.rgba(18 / 255, 17 / 255, 18 / 255, 1.0)
    readonly property color lassoFill: Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.10)
    readonly property color pinShadowRing: Qt.rgba(20 / 255, 17 / 255, 15 / 255, 0.92)
    readonly property color accentSelection: Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.28)

    signal statusNotice(string message)
    signal locusRequested(var locusObj, point anchorPt, real anchorH, bool byKeyboard)
    signal stateSnapshotChanged(var snapshot)

    function emitMediaSnapshot() {
        if (mediaRoot.syncingMedia || !mediaRoot.mediaPath.length) return;
        const snap = {
            path: mediaRoot.mediaPath,
            pins: mediaRoot.pins.map(p => Object.assign({}, p)),
            nextPinNum: mediaRoot.nextPinNum,
            selectedPinId: mediaRoot.selectedPinId,
            activeDrawer: mediaRoot.activeDrawer,
            redactions: mediaRoot.redactions.map(r => Object.assign({}, r)),
            warmthVal: mediaRoot.warmthVal,
            contrastVal: mediaRoot.contrastVal,
            zoomLevel: mediaRoot.zoomLevel,
            currentPage: mediaRoot.currentPage,
            scrollY: (mediaRoot.pdfLazyObj && mediaRoot.pdfLazyObj.scrollY !== undefined)
                ? Math.round(Number(mediaRoot.pdfLazyObj.scrollY || 0))
                : Math.round(mediaRoot._pendingScrollY),
            lastRedactedPath: mediaRoot.lastRedactedPath
        };
        mediaRoot._lastEmittedSnapshot = snap;
        mediaRoot._emittingSnapshot = true;
        try {
            mediaRoot.stateSnapshotChanged(snap);
        } finally {
            mediaRoot._emittingSnapshot = false;
        }
    }

    Timer {
        id: mediaScrollSaveTimer
        interval: 220
        repeat: false
        onTriggered: if (!mediaRoot.syncingMedia) mediaRoot.emitMediaSnapshot()
    }

    onWarmthValChanged: if (!mediaRoot.syncingMedia) mediaRoot.emitMediaSnapshot()
    onContrastValChanged: if (!mediaRoot.syncingMedia) mediaRoot.emitMediaSnapshot()
    onZoomLevelChanged: if (!mediaRoot.syncingMedia) mediaRoot.emitMediaSnapshot()
    onCurrentPageChanged: if (!mediaRoot.syncingMedia) mediaRoot.emitMediaSnapshot()
    onSelectedPinIdChanged: if (!mediaRoot.syncingMedia) mediaRoot.emitMediaSnapshot()

    function textInLasso() {
        const regions = mediaRoot.ocrRegions;
        if (!regions || regions.length === 0) return { text: "", scoped: true };
        if (mediaRoot.hasSpatialOcr) {
            const cw = Math.max(1, mediaRoot.contentRectW);
            const ch = Math.max(1, mediaRoot.contentRectH);
            const lx1 = (mediaRoot.lassoX - mediaRoot.contentRectX) / cw;
            const ly1 = (mediaRoot.lassoY - mediaRoot.contentRectY) / ch;
            const lx2 = (mediaRoot.lassoX + mediaRoot.lassoW - mediaRoot.contentRectX) / cw;
            const ly2 = (mediaRoot.lassoY + mediaRoot.lassoH - mediaRoot.contentRectY) / ch;
            const hits = regions.filter(r => {
                if (r.nx === undefined || r.ny === undefined) return false;
                const rx1 = Number(r.nx);
                const ry1 = Number(r.ny);
                const rx2 = rx1 + Math.max(0.02, Number(r.nw ?? 0.15));
                const ry2 = ry1 + Math.max(0.02, Number(r.nh ?? 0.05));
                return rx2 >= lx1 && rx1 <= lx2 && ry2 >= ly1 && ry1 <= ly2;
            });
            return {
                text: hits.map(r => String(r.text ?? "").trim()).filter(Boolean).join(" ").trim(),
                scoped: true
            };
        }
        return {
            text: regions.map(r => String(r.text ?? "").trim()).filter(Boolean).join(" ").trim(),
            scoped: false
        };
    }

    function isOcrRedacted(region) {
        if (!region || !Array.isArray(mediaRoot.redactions) || mediaRoot.redactions.length === 0) return false;
        const rPage = Number(region.page ?? mediaRoot.currentPage);
        const rTxt = String(region.text ?? "").trim();
        const rx1 = Number(region.nx ?? 0.1);
        const ry1 = Number(region.ny ?? 0.1);
        const rx2 = rx1 + Math.max(0.02, Number(region.nw ?? 0.15));
        const ry2 = ry1 + Math.max(0.02, Number(region.nh ?? 0.05));
        for (let i = 0; i < mediaRoot.redactions.length; i++) {
            const b = mediaRoot.redactions[i];
            if (!b || Number(b.page ?? 0) !== rPage) continue;
            if (rTxt.length > 0 && b.term && String(b.term).trim() === rTxt) return true;
            const bx1 = Number(b.nx ?? 0);
            const by1 = Number(b.ny ?? 0);
            const bx2 = bx1 + Math.max(0.02, Number(b.nw ?? 0));
            const by2 = by1 + Math.max(0.02, Number(b.nh ?? 0));
            if (bx2 >= rx1 && bx1 <= rx2 && by2 >= ry1 && by1 <= ry2) return true;
        }
        return false;
    }

    function encodeFileUrl(p, rev) {
        const clean = String(p ?? "");
        if (!clean.length) return "";
        const encoded = clean.split("/").map(seg => encodeURIComponent(seg)).join("/");
        return rev ? `file://${encoded}?r=${rev}` : `file://${encoded}`;
    }

    function circledNumber(n) {
        const glyphs = ["①", "②", "③", "④", "⑤", "⑥", "⑦", "⑧", "⑨", "⑩"];
        return (n >= 1 && n <= glyphs.length) ? glyphs[n - 1] : String(n);
    }

    function redactedDestPath(origPath) {
        const p = String(origPath ?? "").trim();
        if (!p.length) return "";
        const dot = p.lastIndexOf(".");
        const stem = dot > p.lastIndexOf("/") ? p.slice(0, dot) : p;
        return mediaRoot.isPdfView(mediaRoot.view, p) ? `${stem}-redacted.pdf` : `${stem}-redacted.png`;
    }

    function destroyPdfObject() {
        if (mediaRoot.pdfLazyObj) {
            mediaRoot.pdfLazyObj.destroy();
            mediaRoot.pdfLazyObj = null;
        }
        mediaRoot.pdfPageCount = 0;
        mediaRoot.pdfError = "";
    }

    function loadPdfLazily() {
        mediaRoot.destroyPdfObject();
        if (!mediaRoot.isPdfView(mediaRoot.view, mediaRoot.mediaPath) || !mediaRoot.mediaPath.length) return;
        const urlStr = mediaRoot.encodeFileUrl(mediaRoot.mediaPath, 0);
        const qmlSrc = `
            import QtQuick
            import QtQuick.Pdf
            import QtQuick.Window
            Item {
                id: pdfWrap
                anchors.fill: parent
                property int currentPage: 0
                property real zoomLevel: 1.0
                property int pageCount: pdfDoc.pageCount
                property string errorText: pdfDoc.status === PdfDocument.Error ? "Could not load PDF." : ""
                readonly property real scrollY: pdfFlick.contentY
                readonly property bool scrollable: pdfFlick.contentHeight > pdfFlick.height + 1 || pdfFlick.contentWidth > pdfFlick.width + 1
                function scrollBy(dx, dy) {
                    const maxX = Math.max(0, pdfFlick.contentWidth - pdfFlick.width);
                    const maxY = Math.max(0, pdfFlick.contentHeight - pdfFlick.height);
                    const nextX = Math.max(0, Math.min(maxX, pdfFlick.contentX + Number(dx || 0)));
                    const nextY = Math.max(0, Math.min(maxY, pdfFlick.contentY + Number(dy || 0)));
                    const moved = (Math.abs(nextX - pdfFlick.contentX) > 0.5) || (Math.abs(nextY - pdfFlick.contentY) > 0.5);
                    pdfFlick.contentX = nextX;
                    pdfFlick.contentY = nextY;
                    return moved;
                }
                function setScrollY(y) {
                    const maxY = Math.max(0, pdfFlick.contentHeight - pdfFlick.height);
                    pdfFlick.contentY = Math.max(0, Math.min(maxY, Number(y || 0)));
                }
                PdfDocument {
                    id: pdfDoc
                    source: ${JSON.stringify(urlStr)}
                }
                function pageSizeFor(pg) {
                    if (pdfDoc.status === PdfDocument.Ready && pdfDoc.pageCount > 0) {
                        const idx = Math.max(0, Math.min(pdfDoc.pageCount - 1, Number(pg || 0)));
                        return pdfDoc.pagePointSize(idx);
                    }
                    return Qt.size(612, 792);
                }
                readonly property size pagePts: pdfDoc.status === PdfDocument.Ready && pdfDoc.pageCount > 0
                    ? pdfDoc.pagePointSize(Math.max(0, Math.min(pdfDoc.pageCount - 1, pdfWrap.currentPage)))
                    : Qt.size(612, 792)
                readonly property real pageAspect: pagePts.width > 0 ? (pagePts.height / pagePts.width) : 1.294
                readonly property real availW: Math.max(160, width - 4)
                readonly property real effZoom: Math.max(0.5, Math.min(4.0, Number(pdfWrap.zoomLevel || 1.0)))
                readonly property real paperW: Math.round(Math.min(availW, 880) * effZoom)
                readonly property real paperH: Math.round(paperW * pageAspect)
                readonly property real sheetX: paperSheet.x - pdfFlick.contentX
                readonly property real sheetY: paperSheet.y - pdfFlick.contentY
                readonly property real sheetW: paperSheet.width
                readonly property real sheetH: paperSheet.height
                Flickable {
                    id: pdfFlick
                    anchors.fill: parent
                    clip: true
                    contentWidth: Math.max(width, pdfWrap.paperW + 8)
                    contentHeight: Math.max(height, pdfWrap.paperH + 8)
                    flickableDirection: Flickable.AutoFlickIfNeeded
                    boundsBehavior: Flickable.StopAtBounds
                    Rectangle {
                        id: paperSheet
                        x: pdfWrap.paperW < pdfFlick.width ? Math.round((pdfFlick.width - width) * 0.5) : 4
                        y: pdfWrap.paperH < pdfFlick.height ? Math.round((pdfFlick.height - height) * 0.5) : 4
                        width: pdfWrap.paperW
                        height: pdfWrap.paperH
                        radius: 6
                        color: Qt.rgba(237 / 255, 234 / 255, 227 / 255, 1.0)
                        clip: true
                        visible: pdfDoc.status === PdfDocument.Ready && pdfDoc.pageCount > 0
                        PdfPageImage {
                            id: pageImg
                            anchors.fill: parent
                            document: pdfDoc
                            currentFrame: Math.max(0, Math.min(Math.max(0, pdfDoc.pageCount - 1), pdfWrap.currentPage))
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true
                            sourceSize.width: Math.min(4096, Math.round(Math.max(paperSheet.width > 520 ? 1400 : 1000, paperSheet.width * 1.4) * (Screen.devicePixelRatio || 1)))
                            sourceSize.height: 0
                            smooth: true
                        }
                    }
                }
            }
        `;
        try {
            const obj = Qt.createQmlObject(qmlSrc, pdfContainer, "LazyPdfStudioView");
            mediaRoot.pdfLazyObj = obj;
            obj.currentPage = Qt.binding(() => mediaRoot.currentPage);
            obj.zoomLevel = Qt.binding(() => mediaRoot.zoomLevel);
            mediaRoot.pdfPageCount = Number(obj.pageCount || 0);
            mediaRoot.pdfError = String(obj.errorText || "");
            obj.pageCountChanged.connect(() => {
                if (mediaRoot.pdfLazyObj === obj) {
                    mediaRoot.pdfPageCount = Number(obj.pageCount || 0);
                    if (mediaRoot._pendingScrollY > 0 && typeof obj.setScrollY === "function") {
                        const targetY = mediaRoot._pendingScrollY;
                        Qt.callLater(() => {
                            if (mediaRoot && mediaRoot.pdfLazyObj === obj)
                                obj.setScrollY(targetY);
                        });
                    }
                }
            });
            obj.errorTextChanged.connect(() => {
                if (mediaRoot.pdfLazyObj === obj) mediaRoot.pdfError = String(obj.errorText || "");
            });
            if (obj.scrollYChanged) {
                obj.scrollYChanged.connect(() => {
                    if (mediaRoot && mediaRoot.pdfLazyObj === obj && !mediaRoot.syncingMedia)
                        mediaScrollSaveTimer.restart();
                });
            }
            if (mediaRoot._pendingScrollY > 0 && typeof obj.setScrollY === "function") {
                const targetY = mediaRoot._pendingScrollY;
                Qt.callLater(() => {
                    if (mediaRoot && mediaRoot.pdfLazyObj === obj)
                        obj.setScrollY(targetY);
                });
            }
        } catch (e) {
            mediaRoot.pdfError = "PDF renderer unavailable on this system.";
        }
    }

    function initialPageIndex() {
        const raw = Number(mediaRoot.view?.page ?? 1);
        if (!isFinite(raw) || raw <= 1) return 0;
        return Math.max(0, Math.floor(raw) - 1);
    }

    function handleEscape() {
        if (mediaRoot.lassoActive) {
            mediaRoot.lassoActive = false;
            return true;
        }
        if (mediaRoot.activeDrawer.length > 0) {
            mediaRoot.activeDrawer = "";
            return true;
        }
        return false;
    }

    function toPlainArray(v) {
        if (Array.isArray(v)) return v;
        if (v && typeof v.length === "number" && typeof v !== "string") {
            const out = [];
            for (let i = 0; i < v.length; i++) out.push(v[i]);
            return out;
        }
        return [];
    }

    function restoreSavedOrReset() {
        const p = mediaRoot.mediaPath;
        const s = (p.length > 0 && mediaRoot.savedState && typeof mediaRoot.savedState === "object"
            && (!mediaRoot.savedState.path || mediaRoot.savedState.path === p)) ? mediaRoot.savedState : null;
        mediaRoot.syncingMedia = true;
        if (s) {
            const restoredPins = mediaRoot.toPlainArray(s.pins).map(x => Object.assign({}, x));
            let maxPinNum = 0;
            for (let i = 0; i < restoredPins.length; i++)
                maxPinNum = Math.max(maxPinNum, Number(restoredPins[i]?.num || 0));
            mediaRoot.pins = restoredPins;
            mediaRoot.nextPinNum = Math.max(1, Number(s.nextPinNum || 0), maxPinNum + 1);
            mediaRoot.selectedPinId = (s.selectedPinId !== undefined && s.selectedPinId !== null) ? Number(s.selectedPinId) : -1;
            if (typeof s.activeDrawer === "string")
                mediaRoot.activeDrawer = s.activeDrawer;
            mediaRoot.redactions = mediaRoot.toPlainArray(s.redactions).map(x => Object.assign({}, x));
            mediaRoot.warmthVal = Number(s.warmthVal ?? 0);
            mediaRoot.contrastVal = Number(s.contrastVal ?? 0);
            mediaRoot.zoomLevel = Number(s.zoomLevel ?? 1.0) || 1.0;
            mediaRoot.lastRedactedPath = String(s.lastRedactedPath ?? "");
            const viewPage = Number(mediaRoot.view?.page ?? 0);
            mediaRoot.currentPage = (s.currentPage !== undefined && s.currentPage !== null)
                ? Math.max(0, Number(s.currentPage))
                : ((viewPage > 1) ? mediaRoot.initialPageIndex() : 0);
            const savedY = Math.max(0, Number(s.scrollY ?? 0));
            mediaRoot._pendingScrollY = isFinite(savedY) ? savedY : 0;
            if (mediaRoot.pdfLazyObj && typeof mediaRoot.pdfLazyObj.setScrollY === "function") {
                const targetObj = mediaRoot.pdfLazyObj;
                const targetY = mediaRoot._pendingScrollY;
                Qt.callLater(() => {
                    if (mediaRoot && mediaRoot.pdfLazyObj === targetObj)
                        targetObj.setScrollY(targetY);
                });
            }
        } else {
            mediaRoot.currentPage = mediaRoot.initialPageIndex();
            mediaRoot.pins = [];
            mediaRoot.nextPinNum = 1;
            mediaRoot.selectedPinId = -1;
            mediaRoot.redactions = [];
            mediaRoot.warmthVal = 0;
            mediaRoot.contrastVal = 0;
            mediaRoot.zoomLevel = 1.0;
            mediaRoot.lastRedactedPath = "";
            mediaRoot._pendingScrollY = 0;
        }
        mediaRoot.lassoActive = false;
        mediaRoot.syncingMedia = false;
    }

    onSavedStateChanged: {
        if (mediaRoot.syncingMedia || mediaRoot._emittingSnapshot)
            return;
        if (mediaRoot.savedState === mediaRoot._lastEmittedSnapshot)
            return;
        if (mediaRoot.mediaPath.length > 0 && mediaRoot.savedState && typeof mediaRoot.savedState === "object")
            mediaRoot.restoreSavedOrReset();
    }

    onViewChanged: {
        if (mediaRoot.isPdfView(mediaRoot.view, mediaRoot.mediaPath) && !mediaRoot.syncingMedia) {
            const explicitPage = Number(mediaRoot.view?.page ?? 0);
            const nextKey = `${mediaRoot.mediaPath}::${explicitPage}`;
            if (explicitPage > 0 && nextKey !== mediaRoot._lastViewPageKey) {
                mediaRoot._lastViewPageKey = nextKey;
                mediaRoot.currentPage = mediaRoot.initialPageIndex();
            }
        }
    }

    onMediaPathChanged: {
        mediaRoot.imgRev++;
        const explicitPage = Number(mediaRoot.view?.page ?? 0);
        mediaRoot._lastViewPageKey = `${mediaRoot.mediaPath}::${explicitPage}`;
        mediaRoot.restoreSavedOrReset();
        if (mediaRoot.isPdfView(mediaRoot.view, mediaRoot.mediaPath)) mediaRoot.loadPdfLazily();
        else mediaRoot.destroyPdfObject();
    }

    onIsPdfChanged: {
        if (mediaRoot.isPdf && mediaRoot.mediaPath.length > 0 && !mediaRoot.pdfLazyObj) {
            mediaRoot.loadPdfLazily();
        } else if (!mediaRoot.isPdf) {
            mediaRoot.destroyPdfObject();
        }
    }

    Connections {
        target: mediaRoot.model
        ignoreUnknownSignals: true
        function onRpcCompleted(op, reply) {
            if (String(op ?? "") !== "pdf_redact" || !mediaRoot.redactingPdf) return;
            mediaRoot.handlePdfRedactReply(reply, mediaRoot.pendingPdfRedactDest);
        }
    }

    Component.onCompleted: {
        const explicitPage = Number(mediaRoot.view?.page ?? 0);
        mediaRoot._lastViewPageKey = `${mediaRoot.mediaPath}::${explicitPage}`;
        mediaRoot.restoreSavedOrReset();
        if (mediaRoot.isPdfView(mediaRoot.view, mediaRoot.mediaPath) && mediaRoot.mediaPath.length > 0) mediaRoot.loadPdfLazily();
    }
    Component.onDestruction: mediaRoot.destroyPdfObject()

    function setZoom(nextZ) {
        const clamped = Math.max(0.5, Math.min(4.0, Number(nextZ || 1.0)));
        mediaRoot.zoomLevel = Math.round(clamped * 100) / 100;
    }

    function zoomIn() {
        mediaRoot.setZoom(mediaRoot.zoomLevel + 0.25);
    }

    function zoomOut() {
        mediaRoot.setZoom(mediaRoot.zoomLevel - 0.25);
    }

    function resetZoom() {
        mediaRoot.setZoom(1.0);
        if (!mediaRoot.isPdf && imgFlick) {
            imgFlick.contentX = 0;
            imgFlick.contentY = 0;
        }
    }

    function prevPage() {
        if (mediaRoot.isPdf && mediaRoot.currentPage > 0)
            mediaRoot.currentPage = Math.max(0, mediaRoot.currentPage - 1);
    }

    function nextPage() {
        if (mediaRoot.isPdf && mediaRoot.pdfPageCount > 1 && mediaRoot.currentPage < mediaRoot.pdfPageCount - 1)
            mediaRoot.currentPage = Math.min(mediaRoot.pdfPageCount - 1, mediaRoot.currentPage + 1);
    }

    function scrollImageBy(dx, dy) {
        if (mediaRoot.isPdf || !imgFlick) return false;
        const maxX = Math.max(0, imgFlick.contentWidth - imgFlick.width);
        const maxY = Math.max(0, imgFlick.contentHeight - imgFlick.height);
        const nextX = Math.max(0, Math.min(maxX, imgFlick.contentX + Number(dx || 0)));
        const nextY = Math.max(0, Math.min(maxY, imgFlick.contentY + Number(dy || 0)));
        const moved = (Math.abs(nextX - imgFlick.contentX) > 0.5) || (Math.abs(nextY - imgFlick.contentY) > 0.5);
        imgFlick.contentX = nextX;
        imgFlick.contentY = nextY;
        return moved;
    }

    function handleCanvasWheel(wheel) {
        if ((wheel.modifiers & Qt.ControlModifier) !== 0) {
            const dy = wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.pixelDelta.y;
            if (dy > 0) mediaRoot.zoomIn();
            else if (dy < 0) mediaRoot.zoomOut();
            wheel.accepted = true;
            return;
        }
        const dx = -(wheel.pixelDelta.x !== 0 ? wheel.pixelDelta.x : wheel.angleDelta.x);
        const dy = -(wheel.pixelDelta.y !== 0 ? wheel.pixelDelta.y : wheel.angleDelta.y);
        if (dx !== 0 || dy !== 0) {
            if (mediaRoot.isPdf && mediaRoot.pdfLazyObj && typeof mediaRoot.pdfLazyObj.scrollBy === "function") {
                wheel.accepted = mediaRoot.pdfLazyObj.scrollBy(dx, dy);
                return;
            }
            if (!mediaRoot.isPdf && mediaRoot.imgScrollable) {
                wheel.accepted = mediaRoot.scrollImageBy(dx, dy);
                return;
            }
        }
        wheel.accepted = false;
    }

    function openAsk() {
        const title = String(mediaRoot.view?.title || mediaRoot.mediaPath.split("/").pop() || (mediaRoot.isPdf ? "PDF" : "Image"));
        const activePin = mediaRoot.selectedPinObj;
        const label = activePin
            ? `Note ${mediaRoot.circledNumber(activePin.num)}${mediaRoot.isPdf ? (" · Page " + (Number(activePin.page ?? 0) + 1)) : ""}`
            : (mediaRoot.isPdf ? `${title} · Page ${mediaRoot.currentPage + 1}` : title);
        const locus = {
            kind: "image",
            id: activePin ? `pin-${activePin.num}` : `media-${mediaRoot.currentPage}`,
            label: label,
            path: mediaRoot.mediaPath,
            meta: activePin
                ? Object.assign({}, activePin)
                : { page: mediaRoot.currentPage, pageCount: mediaRoot.pdfPageCount, zoom: mediaRoot.zoomLevel },
            quickChips: [
                { label: "Explain", prompt: mediaRoot.isPdf ? `Explain page ${mediaRoot.currentPage + 1} of this document` : "Explain what is shown in this image" },
                { label: "Extract notes", prompt: mediaRoot.isPdf ? `Extract key points from page ${mediaRoot.currentPage + 1}` : "Extract key text and details from this image" },
                { label: "Check private info", prompt: "Identify any sensitive personal data visible here" }
            ]
        };
        if (mediaRoot.model && typeof mediaRoot.model.setLocus === "function")
            mediaRoot.model.setLocus(locus);
        mediaRoot.locusRequested(locus, Qt.point(24, 60), 28, true);
    }

    function removeStaleRedactedCopy(stalePath) {
        const clean = String(stalePath ?? "").trim();
        const expected = mediaRoot.redactedDestPath(mediaRoot.mediaPath);
        if (!clean.length || !expected.length || clean !== expected || clean === mediaRoot.mediaPath)
            return;
        Quickshell.execDetached(["rm", "-f", "--", clean]);
    }

    focus: visible
    Keys.onPressed: event => {
        if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_K) {
            mediaRoot.openAsk();
            event.accepted = true;
            return;
        }
        if (mediaRoot.isPdf) {
            if (event.key === Qt.Key_Left || event.key === Qt.Key_PageUp) {
                mediaRoot.prevPage();
                event.accepted = true;
                return;
            }
            if (event.key === Qt.Key_Right || event.key === Qt.Key_PageDown) {
                mediaRoot.nextPage();
                event.accepted = true;
                return;
            }
        }
    }

    Shortcut {
        sequence: "Ctrl+="
        enabled: mediaRoot.visible
        onActivated: mediaRoot.zoomIn()
    }
    Shortcut {
        sequence: "Ctrl++"
        enabled: mediaRoot.visible
        onActivated: mediaRoot.zoomIn()
    }
    Shortcut {
        sequence: "Ctrl+-"
        enabled: mediaRoot.visible
        onActivated: mediaRoot.zoomOut()
    }
    Shortcut {
        sequence: "Ctrl+0"
        enabled: mediaRoot.visible
        onActivated: mediaRoot.resetZoom()
    }

    FileView {
        id: imgDiskWatch
        path: mediaRoot.visible && !mediaRoot.isPdf && mediaRoot.mediaPath.length > 0 ? mediaRoot.mediaPath : ""
        watchChanges: true
        printErrors: false
        onFileChanged: mediaRoot.imgRev++
    }

    // ── Spatial Notes, Selection & Irreversible Matte Redaction ─────────────
    function dropPinAt(px, py) {
        const w = Math.max(1, mediaRoot.contentRectW);
        const h = Math.max(1, mediaRoot.contentRectH);
        const nx = Math.max(0.02, Math.min(0.98, (px - mediaRoot.contentRectX) / w));
        const ny = Math.max(0.02, Math.min(0.98, (py - mediaRoot.contentRectY) / h));
        const num = mediaRoot.nextPinNum;
        mediaRoot.nextPinNum = num + 1;
        const id = Date.now() + num;
        const shortNoteLabel = `Note ${mediaRoot.circledNumber(num)}`;
        const humanTitle = mediaRoot.isPdf
            ? `${shortNoteLabel} · Page ${mediaRoot.currentPage + 1}`
            : shortNoteLabel;
        const pinObj = {
            id: id,
            num: num,
            page: mediaRoot.currentPage,
            nx: nx,
            ny: ny,
            title: humanTitle,
            note: "",
            resolved: false
        };
        const prevPins = mediaRoot.pins.slice();
        mediaRoot.pins = mediaRoot.pins.concat([pinObj]);
        mediaRoot.selectedPinId = id;
        mediaRoot.activeDrawer = "pins";
        mediaRoot.emitMediaSnapshot();

        // Keep composer chip concise (`Note ①`) so `Note ① · Page 1` appears strictly once in the Note drawer
        const locus = {
            kind: "image",
            id: `pin-${num}`,
            label: shortNoteLabel,
            path: mediaRoot.mediaPath,
            meta: { pin: num, page: mediaRoot.currentPage, nx: nx, ny: ny }
        };
        if (mediaRoot.model && typeof mediaRoot.model.setLocus === "function") {
            mediaRoot.model.setLocus(locus);
        }
        if (mediaRoot.model && typeof mediaRoot.model.pushUnifiedUndo === "function") {
            mediaRoot.model.pushUnifiedUndo({
                domain: "image",
                label: `Add ${shortNoteLabel}`,
                undoFn: () => { if (!mediaRoot || !mediaRoot.visible) return false; mediaRoot.pins = prevPins; mediaRoot.emitMediaSnapshot(); return true; }
            });
        }
    }

    function updatePinNote(pinId, newNote) {
        mediaRoot.pins = mediaRoot.pins.map(p => p.id === pinId ? Object.assign({}, p, { note: newNote }) : p);
        mediaRoot.emitMediaSnapshot();
    }

    function removePin(pinId) {
        mediaRoot.pins = mediaRoot.pins.filter(p => p.id !== pinId);
        if (mediaRoot.pins.length === 0 && mediaRoot.activeDrawer === "pins") mediaRoot.activeDrawer = "";
        mediaRoot.emitMediaSnapshot();
    }

    function addRedactionBox(nx, ny, nw, nh, label, term) {
        const prev = mediaRoot.redactions.slice();
        const item = {
            id: "red-" + Date.now() + "-" + prev.length,
            page: mediaRoot.currentPage,
            nx: Math.max(0, Math.min(1, nx)),
            ny: Math.max(0, Math.min(1, ny)),
            nw: Math.max(0.02, Math.min(1, nw)),
            nh: Math.max(0.02, Math.min(1, nh)),
            label: label || "Hidden area",
            term: String(term ?? "").trim()
        };
        mediaRoot.redactions = prev.concat([item]);
        mediaRoot.lassoActive = false;
        mediaRoot.emitMediaSnapshot();
        if (mediaRoot.model && typeof mediaRoot.model.pushUnifiedUndo === "function") {
            mediaRoot.model.pushUnifiedUndo({
                domain: "image",
                label: `Hide ${item.label}`,
                undoFn: () => {
                    if (!mediaRoot || !mediaRoot.visible) return false;
                    const stale = mediaRoot.lastRedactedPath;
                    mediaRoot.redactions = prev;
                    mediaRoot.lastRedactedPath = "";
                    mediaRoot.emitMediaSnapshot();
                    if (prev.length > 0)
                        mediaRoot.stageRedactedCopy();
                    else if (typeof mediaRoot.removeStaleRedactedCopy === "function")
                        mediaRoot.removeStaleRedactedCopy(stale);
                    return true;
                }
            });
        }
        mediaRoot.stageRedactedCopy();
    }

    function autoRedactPii() {
        const piiRe = /pass|code|pin|iban|@|\+?\d[\d\s-]{6,}|ssn|secret/i;
        const hits = mediaRoot.ocrRegions.filter(r => r.pii === true || piiRe.test(String(r.text ?? "")));
        if (hits.length === 0) {
            mediaRoot.statusNotice("Drag over any area on the page, then click Black out.");
            return;
        }
        const prev = mediaRoot.redactions.slice();
        const added = hits.map((h, i) => ({
            id: `pii-${Date.now()}-${i}`,
            page: mediaRoot.currentPage,
            nx: Number(h.nx ?? 0.5),
            ny: Number(h.ny ?? 0.3),
            nw: Number(h.nw ?? 0.28),
            nh: Number(h.nh ?? 0.08),
            label: "Private info",
            term: String(h.text ?? "").trim()
        }));
        mediaRoot.redactions = prev.concat(added);
        mediaRoot.emitMediaSnapshot();
        if (mediaRoot.model && typeof mediaRoot.model.pushUnifiedUndo === "function") {
            mediaRoot.model.pushUnifiedUndo({
                domain: "image",
                label: `Hide ${added.length} private area${added.length === 1 ? "" : "s"}`,
                undoFn: () => {
                    if (!mediaRoot || !mediaRoot.visible) return false;
                    const stale = mediaRoot.lastRedactedPath;
                    mediaRoot.redactions = prev;
                    mediaRoot.lastRedactedPath = "";
                    mediaRoot.emitMediaSnapshot();
                    if (prev.length > 0)
                        mediaRoot.stageRedactedCopy();
                    else if (typeof mediaRoot.removeStaleRedactedCopy === "function")
                        mediaRoot.removeStaleRedactedCopy(stale);
                    return true;
                }
            });
        }
        mediaRoot.stageRedactedCopy();
    }

    function handlePdfRedactReply(reply, fallbackDest) {
        if (!mediaRoot) return;
        mediaRoot.redactingPdf = false;
        mediaRoot.pendingPdfRedactDest = "";
        const queued = mediaRoot._pdfRedactQueued;
        mediaRoot._pdfRedactQueued = false;
        if (mediaRoot.redactions.length === 0) {
            const stale = String(reply?.output_path || fallbackDest || mediaRoot.lastRedactedPath || "");
            mediaRoot.lastRedactedPath = "";
            mediaRoot.emitMediaSnapshot();
            mediaRoot.removeStaleRedactedCopy(stale);
            return;
        }
        if (queued) {
            mediaRoot.stageRedactedCopy();
            return;
        }
        if (reply && (reply.ok === true || reply.ev === "pdf_redacted")) {
            const saved = String(reply.output_path || fallbackDest || "");
            mediaRoot.lastRedactedPath = saved;
            mediaRoot.emitMediaSnapshot();
            const base = saved.split("/").pop();
            mediaRoot.statusNotice(base.length > 0
                ? `Saved clean copy: ${base} (original untouched)`
                : "Saved clean PDF copy (original untouched)");
        } else {
            mediaRoot.lastRedactedPath = "";
            mediaRoot.emitMediaSnapshot();
            mediaRoot.statusNotice(String(reply?.message || "Could not create redacted PDF. Original untouched."));
        }
    }

    function stageRedactedCopy() {
        const dest = mediaRoot.redactedDestPath(mediaRoot.mediaPath);
        if (!dest.length) {
            mediaRoot.statusNotice("Hidden area applied");
            return;
        }
        if (mediaRoot.isPdfView(mediaRoot.view, mediaRoot.mediaPath)) {
            if (mediaRoot.redactingPdf) {
                mediaRoot._pdfRedactQueued = true;
                return;
            }
            const boxes = [];
            const terms = [];
            const seenTerms = ({});
            for (let i = 0; i < mediaRoot.redactions.length; i++) {
                const r = mediaRoot.redactions[i];
                if (!r) continue;
                const pg = Math.max(0, Math.floor(Number(r.page ?? 0)));
                const pts = (mediaRoot.pdfLazyObj && typeof mediaRoot.pdfLazyObj.pageSizeFor === "function")
                    ? mediaRoot.pdfLazyObj.pageSizeFor(pg)
                    : Qt.size(612, 792);
                const ptW = (pts && pts.width > 0) ? Number(pts.width) : 612;
                const ptH = (pts && pts.height > 0) ? Number(pts.height) : 792;
                const x0 = Math.max(0, Math.min(ptW, Number(r.nx ?? 0) * ptW));
                const y0 = Math.max(0, Math.min(ptH, Number(r.ny ?? 0) * ptH));
                const x1 = Math.max(x0 + 1, Math.min(ptW, (Number(r.nx ?? 0) + Number(r.nw ?? 0.02)) * ptW));
                const y1 = Math.max(y0 + 1, Math.min(ptH, (Number(r.ny ?? 0) + Number(r.nh ?? 0.02)) * ptH));
                boxes.push({ page: pg, x0: x0, y0: y0, x1: x1, y1: y1 });
                const t = String(r.term ?? "").trim();
                if (t.length > 0 && !seenTerms[t]) {
                    seenTerms[t] = true;
                    terms.push(t);
                }
            }
            const payload = {
                op: "pdf_redact",
                source_path: mediaRoot.mediaPath,
                output_path: dest,
                explicit_boxes: boxes,
                literal_tokens: terms
            };
            const hostRpc = (mediaRoot.model?.host && typeof mediaRoot.model.host.request === "function")
                ? mediaRoot.model.host
                : (mediaRoot.model?.hostBridge && typeof mediaRoot.model.hostBridge.request === "function")
                    ? mediaRoot.model.hostBridge
                    : (mediaRoot.model && typeof mediaRoot.model.request === "function" ? mediaRoot.model : null);
            if (hostRpc) {
                mediaRoot.redactingPdf = true;
                mediaRoot.pendingPdfRedactDest = dest;
                mediaRoot.statusNotice("Creating clean PDF copy…");
                hostRpc.request(payload, r => mediaRoot.handlePdfRedactReply(r, dest));
                return;
            }
            if (mediaRoot.model && typeof mediaRoot.model.commandDispatched === "function") {
                mediaRoot.redactingPdf = true;
                mediaRoot.pendingPdfRedactDest = dest;
                mediaRoot.statusNotice("Creating clean PDF copy…");
                mediaRoot.model.commandDispatched("pdf_redact", payload);
                return;
            }
            mediaRoot.lastRedactedPath = "";
            mediaRoot.statusNotice("Reconnect to save a clean PDF copy (original untouched).");
            return;
        }
        const natW = previewImg.implicitWidth > 0 ? previewImg.implicitWidth : mediaRoot.contentRectW;
        const natH = previewImg.implicitHeight > 0 ? previewImg.implicitHeight : mediaRoot.contentRectH;
        const maxDim = 4096;
        const capScale = Math.min(1.0, maxDim / Math.max(1, natW, natH));
        const grabW = Math.max(1, Math.round(natW * capScale));
        const grabH = Math.max(1, Math.round(natH * capScale));
        mediaExportLayer.grabToImage(result => {
            if (result && result.saveToFile(dest)) {
                mediaRoot.lastRedactedPath = dest;
                mediaRoot.emitMediaSnapshot();
                const base = dest.split("/").pop();
                mediaRoot.statusNotice(`Saved clean copy: ${base} (original untouched)`);
            } else {
                mediaRoot.statusNotice("Hidden area applied");
            }
        }, Qt.size(grabW, grabH));
    }

    function revertRedactions() {
        const stale = mediaRoot.lastRedactedPath;
        mediaRoot._pdfRedactQueued = false;
        mediaRoot.redactions = [];
        mediaRoot.lastRedactedPath = "";
        mediaRoot.emitMediaSnapshot();
        mediaRoot.removeStaleRedactedCopy(stale);
        mediaRoot.statusNotice("Put back original view");
    }

    function resetAllEdits() {
        const stale = mediaRoot.lastRedactedPath;
        mediaRoot.syncingMedia = true;
        mediaRoot._pdfRedactQueued = false;
        mediaRoot.warmthVal = 0;
        mediaRoot.contrastVal = 0;
        mediaRoot.zoomLevel = 1.0;
        mediaRoot.lassoActive = false;
        mediaRoot.redactions = [];
        mediaRoot.pins = [];
        mediaRoot.nextPinNum = 1;
        mediaRoot.selectedPinId = -1;
        mediaRoot.activeDrawer = "";
        mediaRoot.lastRedactedPath = "";
        mediaRoot.syncingMedia = false;
        mediaRoot.emitMediaSnapshot();
        mediaRoot.removeStaleRedactedCopy(stale);
        mediaRoot.statusNotice("Reset view and edits");
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: 4
        anchors.rightMargin: 4
        anchors.topMargin: 4
        anchors.bottomMargin: 16 + mediaRoot.bottomInset
        spacing: 8

        // ── Top Toolbar: Page Stepper / Image Dimensions + Quiet Zoom Controls (- / 100% / + / Fit) ──
        Item {
            visible: mediaRoot.mediaPath.length > 0
            Layout.fillWidth: true
            implicitHeight: 30

            Row {
                visible: mediaRoot.isPdf && mediaRoot.pdfPageCount >= 1
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                spacing: 4

                S.TButton {
                    visible: mediaRoot.pdfPageCount > 1
                    compact: true
                    variant: "word"
                    icon: "chevron_left"
                    tooltip: "Previous page (Left / PageUp)"
                    enabled: mediaRoot.currentPage > 0
                    onClicked: mediaRoot.prevPage()
                }

                S.TText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: `Page ${mediaRoot.currentPage + 1} of ${mediaRoot.pdfPageCount}`
                    role: "meta"
                    size: 13
                    wght: 520
                    tabular: true
                    ink: "sec"
                }

                S.TButton {
                    visible: mediaRoot.pdfPageCount > 1
                    compact: true
                    variant: "word"
                    icon: "chevron_right"
                    tooltip: "Next page (Right / PageDown)"
                    enabled: mediaRoot.currentPage < mediaRoot.pdfPageCount - 1
                    onClicked: mediaRoot.nextPage()
                }
            }

            S.TText {
                visible: !mediaRoot.isPdf && previewImg.status === Image.Ready && previewImg.implicitWidth > 0
                anchors { left: parent.left; leftMargin: 4; verticalCenter: parent.verticalCenter }
                text: `${previewImg.implicitWidth} × ${previewImg.implicitHeight}`
                role: "meta"
                size: 13
                tabular: true
                ink: "meta"
            }

            Row {
                id: zoomToolbarRow
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                spacing: 2

                S.TButton {
                    objectName: "mediaZoomOutBtn"
                    compact: true
                    variant: "word"
                    icon: "remove"
                    tooltip: "Zoom out (Ctrl+-)"
                    enabled: mediaRoot.zoomLevel > 0.501
                    onClicked: mediaRoot.zoomOut()
                }

                S.TButton {
                    objectName: "mediaZoomResetBtn"
                    compact: true
                    variant: "word"
                    text: `${Math.round(mediaRoot.zoomLevel * 100)}%`
                    tooltip: "Reset zoom to 100% (Ctrl+0)"
                    onClicked: mediaRoot.resetZoom()
                }

                S.TButton {
                    objectName: "mediaZoomInBtn"
                    compact: true
                    variant: "word"
                    icon: "add"
                    tooltip: "Zoom in (Ctrl+=)"
                    enabled: mediaRoot.zoomLevel < 3.999
                    onClicked: mediaRoot.zoomIn()
                }

                S.TButton {
                    objectName: "mediaZoomFitBtn"
                    compact: true
                    variant: Math.abs(mediaRoot.zoomLevel - 1.0) <= 0.01 ? "subtle" : "word"
                    text: "Fit"
                    tooltip: "Fit to view (Ctrl+0)"
                    onClicked: mediaRoot.resetZoom()
                }
            }
        }

        // ── Quiet Inline Note Strip + Editable Selected Pin Note ──
        ColumnLayout {
            visible: mediaRoot.activeDrawer === "pins" || mediaRoot.pins.length > 0
            Layout.fillWidth: true
            spacing: 6

            Flow {
                Layout.fillWidth: true
                spacing: 8

                S.TText {
                    visible: mediaRoot.pins.length === 0
                    height: 26
                    verticalAlignment: Text.AlignVCenter
                    text: "Click anywhere on the page to place a numbered note (①, ②…)."
                    role: "meta"
                    size: 13
                    ink: "meta"
                }

                Repeater {
                    model: mediaRoot.pins
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool activePin: mediaRoot.selectedPinId === modelData.id
                        readonly property string noteSnippet: String(modelData.note ?? "").trim()
                        implicitWidth: Math.min(280, pinChipRow.implicitWidth + 14)
                        implicitHeight: 28
                        radius: S.DS.rPill
                        color: activePin ? S.DS.washSubtle : S.DS.washTray

                        Row {
                            id: pinChipRow
                            anchors.centerIn: parent
                            spacing: 6

                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 20
                                height: 20
                                radius: 10
                                color: S.DS.accent
                                S.TText {
                                    anchors.centerIn: parent
                                    text: String(modelData.num)
                                    role: "meta"
                                    size: 13
                                    wght: 680
                                    ink: "onAccent"
                                }
                            }

                            S.TText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: {
                                    const base = mediaRoot.isPdf ? `Note · Page ${Number(modelData.page ?? 0) + 1}` : "Note";
                                    return noteSnippet.length > 0 ? `${base}: ${noteSnippet}` : base;
                                }
                                width: Math.min(implicitWidth, 210)
                                elide: Text.ElideRight
                                role: "meta"
                                size: 13
                                wght: 540
                                ink: activePin ? "main" : "sec"

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onPressed: S.DS.markPointer()
                                    onClicked: {
                                        const pg = Number(modelData.page ?? 0);
                                        if (mediaRoot.isPdf && isFinite(pg) && pg >= 0 && pg < Math.max(1, mediaRoot.pdfPageCount))
                                            mediaRoot.currentPage = pg;
                                        mediaRoot.selectedPinId = modelData.id;
                                        const shortLbl = `Note ${mediaRoot.circledNumber(modelData.num)}`;
                                        if (mediaRoot.model && typeof mediaRoot.model.setLocus === "function") {
                                            mediaRoot.model.setLocus({
                                                kind: "image",
                                                id: `pin-${modelData.num}`,
                                                label: shortLbl,
                                                path: mediaRoot.mediaPath,
                                                meta: modelData
                                            });
                                        }
                                    }
                                }
                            }

                            S.TGlyph {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "close"
                                size: 13
                                ink: rmPinMa.containsMouse ? "main" : "meta"

                                MouseArea {
                                    id: rmPinMa
                                    anchors { fill: parent; margins: -4 }
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onPressed: S.DS.markPointer()
                                    onClicked: mediaRoot.removePin(modelData.id)
                                }
                            }
                        }
                    }
                }
            }

            // Quiet inline editable note field for the currently selected pin
            Rectangle {
                visible: mediaRoot.selectedPinObj !== null
                Layout.fillWidth: true
                implicitHeight: 30
                radius: S.DS.rControl
                color: S.DS.washWell

                RowLayout {
                    anchors { fill: parent; leftMargin: 10; rightMargin: 8 }
                    spacing: 8

                    S.TText {
                        text: mediaRoot.selectedPinObj
                            ? `Note ${mediaRoot.circledNumber(mediaRoot.selectedPinObj.num)}:`
                            : ""
                        role: "meta"
                        size: 13
                        wght: 560
                        ink: "accent"
                    }

                    TextInput {
                        id: pinNoteInput
                        Layout.fillWidth: true
                        verticalAlignment: TextInput.AlignVCenter
                        renderType: Text.NativeRendering
                        color: S.DS.inkMain
                        selectionColor: mediaRoot.accentSelection
                        selectedTextColor: S.DS.inkMain
                        font.family: S.DS.fontMain
                        font.pixelSize: 13
                        clip: true
                        property int _syncedPinId: -1
                        function _syncNoteText() {
                            const pin = mediaRoot.selectedPinObj;
                            const want = String(pin?.note ?? "");
                            const pid = pin ? Number(pin.id ?? -1) : -1;
                            if (pid !== _syncedPinId || (!activeFocus && text !== want)) {
                                _syncedPinId = pid;
                                text = want;
                            }
                        }
                        Component.onCompleted: _syncNoteText()
                        Connections {
                            target: mediaRoot
                            function onSelectedPinObjChanged() { pinNoteInput._syncNoteText(); }
                        }
                        onTextEdited: {
                            if (mediaRoot.selectedPinObj)
                                mediaRoot.updatePinNote(mediaRoot.selectedPinObj.id, text);
                        }
                        Keys.onReturnPressed: event => { event.accepted = true; focus = false; }
                        Keys.onEnterPressed: event => { event.accepted = true; focus = false; }
                        Keys.onEscapePressed: event => { event.accepted = true; focus = false; }

                        S.TText {
                            visible: parent.text.length === 0
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Add a short note for this pin…"
                            role: "meta"
                            size: 13
                            ink: "meta"
                        }
                    }
                }
            }
        }

        // ── Sub-Drawer 2: Tone Adjustments & Black Out Private Info (photos/images only) ──
        Rectangle {
            visible: !mediaRoot.isPdf && mediaRoot.activeDrawer === "adjust"
            Layout.fillWidth: true
            implicitHeight: adjCol.implicitHeight + 18
            radius: S.DS.rCard
            color: S.DS.washWell

            ColumnLayout {
                id: adjCol
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 12 }
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    S.TText { text: "Warmth"; role: "meta"; size: 13; ink: "sec" }
                    S.TSlider {
                        Layout.fillWidth: true
                        from: -0.30
                        to: 0.40
                        value: mediaRoot.warmthVal
                        accessibleLabel: "Warmth"
                        onMoved: v => mediaRoot.warmthVal = v
                    }

                    S.TText { text: "Contrast"; role: "meta"; size: 13; ink: "sec" }
                    S.TSlider {
                        Layout.fillWidth: true
                        from: -0.25
                        to: 0.45
                        value: mediaRoot.contrastVal
                        accessibleLabel: "Contrast"
                        onMoved: v => mediaRoot.contrastVal = v
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    S.TButton {
                        compact: true
                        variant: "subtle"
                        icon: "shield"
                        text: "Black out private info"
                        onClicked: mediaRoot.autoRedactPii()
                    }

                    S.TButton {
                        visible: mediaRoot.redactions.length > 0
                        compact: true
                        variant: "word"
                        text: "Put back"
                        onClicked: mediaRoot.revertRedactions()
                    }

                    Item { Layout.fillWidth: true }

                    Item {
                        implicitWidth: holdLbl.implicitWidth + 16
                        implicitHeight: 26
                        Rectangle {
                            anchors.fill: parent
                            radius: S.DS.rControl
                            color: mediaRoot.holdingOrig ? S.DS.washActive : (holdMa.containsMouse ? S.DS.washHover : S.DS.washSubtle)
                        }
                        S.TText {
                            id: holdLbl
                            anchors.centerIn: parent
                            text: mediaRoot.holdingOrig ? "Showing original" : "Hold original"
                            role: "meta"
                            size: 13
                            ink: mediaRoot.holdingOrig ? "accent" : "sec"
                        }
                        MouseArea {
                            id: holdMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onPressed: { S.DS.markPointer(); mediaRoot.holdingOrig = true; }
                            onReleased: mediaRoot.holdingOrig = false
                            onCanceled: mediaRoot.holdingOrig = false
                        }
                    }
                }
            }
        }

        // ── Open Borderless Reading Canvas (directly on raised sheet, zero outer dark box!) ──
        Item {
            id: spatialCanvas
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true

            // PDF lazy container (contains its own scrollable pdfFlick with zoomLevel in [0.5, 4.0])
            Item {
                id: pdfContainer
                visible: mediaRoot.isPdf
                anchors.fill: parent
                z: 0
            }

            // Scrollable Flickable for zoomed image viewing (mirrors PDF zoom + pan)
            Flickable {
                id: imgFlick
                visible: !mediaRoot.isPdf
                anchors.fill: parent
                clip: true
                contentWidth: Math.max(width, mediaRoot._imgZoomW + 8)
                contentHeight: Math.max(height, mediaRoot._imgZoomH + 8)
                flickableDirection: Flickable.AutoFlickIfNeeded
                boundsBehavior: Flickable.StopAtBounds
                z: 0

                Item {
                    id: mediaExportLayer
                    x: mediaRoot._imgZoomW < imgFlick.width ? Math.round((imgFlick.width - mediaRoot._imgZoomW) * 0.5) : 4
                    y: mediaRoot._imgZoomH < imgFlick.height ? Math.round((imgFlick.height - mediaRoot._imgZoomH) * 0.5) : 4
                    width: Math.max(1, mediaRoot._imgZoomW)
                    height: Math.max(1, mediaRoot._imgZoomH)
                    clip: true

                    Item {
                        id: toneContainer
                        anchors.fill: parent
                        layer.enabled: !mediaRoot.isPdf && !mediaRoot.softwareRendering && !mediaRoot.holdingOrig && (Math.abs(mediaRoot.contrastVal) > 0.005 || Math.abs(mediaRoot.warmthVal) > 0.005)
                        layer.effect: MultiEffect {
                            contrast: mediaRoot.holdingOrig ? 0.0 : mediaRoot.contrastVal
                            colorization: mediaRoot.holdingOrig ? 0.0 : Math.min(0.28, Math.abs(mediaRoot.warmthVal) * 0.45)
                            colorizationColor: mediaRoot.warmthVal >= 0 ? S.DS.accent : S.DS.agent
                        }

                        Image {
                            id: previewImg
                            visible: !mediaRoot.isPdf
                            anchors.fill: parent
                            source: !mediaRoot.isPdf && mediaRoot.mediaPath.length > 0
                                ? mediaRoot.encodeFileUrl(mediaRoot.mediaPath, mediaRoot.imgRev)
                                : ""
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true
                            cache: false
                            smooth: true
                        }

                        // Software-renderer fallback tint so Tone sliders never blank the image without GPU shaders
                        Rectangle {
                            visible: mediaRoot.softwareRendering && !mediaRoot.isPdf && !mediaRoot.holdingOrig
                                && previewImg.status === Image.Ready
                                && (Math.abs(mediaRoot.warmthVal) > 0.005 || Math.abs(mediaRoot.contrastVal) > 0.005)
                            anchors.fill: parent
                            color: {
                                const baseCol = mediaRoot.warmthVal >= 0 ? Qt.color(S.DS.accent) : Qt.color(S.DS.agent);
                                const strength = Math.min(0.16, Math.abs(mediaRoot.warmthVal) * 0.25 + Math.abs(mediaRoot.contrastVal) * 0.12);
                                return Qt.rgba(baseCol.r, baseCol.g, baseCol.b, strength);
                            }
                        }
                    }

                    // Image-only export layer redactions (baked into letterbox-free PNG copy by grabToImage at native res)
                    Repeater {
                        model: !mediaRoot.isPdf ? mediaRoot.redactions : []
                        delegate: Rectangle {
                            required property var modelData
                            visible: !mediaRoot.isPdf && Number(modelData.page ?? 0) === mediaRoot.currentPage
                            x: Math.round(modelData.nx * mediaExportLayer.width)
                            y: Math.round(modelData.ny * mediaExportLayer.height)
                            width: Math.max(24, Math.round(modelData.nw * mediaExportLayer.width))
                            height: Math.max(16, Math.round(modelData.nh * mediaExportLayer.height))
                            radius: 2
                            color: mediaRoot.matteRedactColor
                            z: 10
                        }
                    }
                }
            }

            S.TText {
                visible: (!mediaRoot.isPdf && previewImg.status === Image.Error) || (mediaRoot.isPdf && mediaRoot.pdfError.length > 0)
                anchors.centerIn: parent
                text: mediaRoot.isPdf ? mediaRoot.pdfError : "Could not load image."
                role: "row"
                size: 14
                ink: "meta"
            }

            MouseArea {
                id: spatialMa
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                preventStealing: false
                propagateComposedEvents: true
                cursorShape: panDragging ? Qt.ClosedHandCursor : (mediaRoot.activeDrawer === "pins" ? Qt.PointingHandCursor : Qt.CrossCursor)
                z: 5
                property bool panDragging: false
                property real panLastX: 0
                property real panLastY: 0
                onWheel: wheel => mediaRoot.handleCanvasWheel(wheel)
                onPressed: mouse => {
                    S.DS.markPointer();
                    const canScroll = mediaRoot.isPdf
                        ? Boolean(mediaRoot.pdfLazyObj && mediaRoot.pdfLazyObj.scrollable)
                        : mediaRoot.imgScrollable;
                    const outsideContent = mouse.x < mediaRoot.contentRectX
                        || mouse.x > (mediaRoot.contentRectX + mediaRoot.contentRectW)
                        || mouse.y < mediaRoot.contentRectY
                        || mouse.y > (mediaRoot.contentRectY + mediaRoot.contentRectH);
                    const wantPan = canScroll && (
                        mouse.button === Qt.MiddleButton
                        || (mouse.modifiers & (Qt.AltModifier | Qt.ShiftModifier)) !== 0
                        || outsideContent
                    );
                    if (wantPan) {
                        panDragging = true;
                        panLastX = mouse.x;
                        panLastY = mouse.y;
                        mediaRoot.lassoDragging = false;
                        return;
                    }
                    if (mouse.button !== Qt.LeftButton) {
                        mouse.accepted = false;
                        return;
                    }
                    panDragging = false;
                    mediaRoot.lassoStartX = mouse.x;
                    mediaRoot.lassoStartY = mouse.y;
                    mediaRoot.lassoX = mouse.x;
                    mediaRoot.lassoY = mouse.y;
                    mediaRoot.lassoW = 0;
                    mediaRoot.lassoH = 0;
                    mediaRoot.lassoDragging = true;
                    mediaRoot.lassoActive = false;
                }
                onPositionChanged: mouse => {
                    if (panDragging) {
                        if (mediaRoot.isPdf && mediaRoot.pdfLazyObj && typeof mediaRoot.pdfLazyObj.scrollBy === "function") {
                            mediaRoot.pdfLazyObj.scrollBy(panLastX - mouse.x, panLastY - mouse.y);
                        } else if (!mediaRoot.isPdf) {
                            mediaRoot.scrollImageBy(panLastX - mouse.x, panLastY - mouse.y);
                        }
                        panLastX = mouse.x;
                        panLastY = mouse.y;
                        return;
                    }
                    if (!mediaRoot.lassoDragging) return;
                    const x0 = Math.min(mediaRoot.lassoStartX, mouse.x);
                    const y0 = Math.min(mediaRoot.lassoStartY, mouse.y);
                    const x1 = Math.max(mediaRoot.lassoStartX, mouse.x);
                    const y1 = Math.max(mediaRoot.lassoStartY, mouse.y);
                    mediaRoot.lassoX = Math.max(0, x0);
                    mediaRoot.lassoY = Math.max(0, y0);
                    mediaRoot.lassoW = Math.min(spatialCanvas.width - mediaRoot.lassoX, x1 - x0);
                    mediaRoot.lassoH = Math.min(spatialCanvas.height - mediaRoot.lassoY, y1 - y0);
                }
                onReleased: mouse => {
                    if (panDragging) {
                        panDragging = false;
                        return;
                    }
                    mediaRoot.lassoDragging = false;
                    if (mediaRoot.lassoW >= 14 && mediaRoot.lassoH >= 14) {
                        mediaRoot.lassoActive = true;
                    } else {
                        mediaRoot.lassoActive = false;
                        if (mediaRoot.activeDrawer === "pins")
                            mediaRoot.dropPinAt(mouse.x, mouse.y);
                    }
                }
                onCanceled: {
                    panDragging = false;
                    mediaRoot.lassoDragging = false;
                }
            }

            // Selectable OCR suggestion chips — strictly BELOW redaction boxes (z: 8 < z: 10)
            Repeater {
                model: mediaRoot.ocrRegions
                delegate: Rectangle {
                    required property var modelData
                    visible: !mediaRoot.isOcrRedacted(modelData)
                    x: Math.round(mediaRoot.contentRectX + Number(modelData.nx ?? 0.1) * mediaRoot.contentRectW)
                    y: Math.round(mediaRoot.contentRectY + Number(modelData.ny ?? 0.1) * mediaRoot.contentRectH)
                    width: Math.min(Math.max(40, mediaRoot.contentRectX + mediaRoot.contentRectW - x - 8), ocrLbl.implicitWidth + 14)
                    height: ocrLbl.implicitHeight + 8
                    radius: S.DS.rChip
                    color: ocrMa.containsMouse ? S.DS.washActive : S.DS.bgElevated
                    z: 8

                    S.TText {
                        id: ocrLbl
                        anchors.centerIn: parent
                        width: Math.max(0, parent.width - 10)
                        horizontalAlignment: Text.AlignHCenter
                        text: String(modelData.text ?? "")
                        role: "meta"
                        size: 13
                        ink: "main"
                        elide: Text.ElideRight
                    }

                    MouseArea {
                        id: ocrMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.IBeamCursor
                        onWheel: wheel => mediaRoot.handleCanvasWheel(wheel)
                        onPressed: S.DS.markPointer()
                        onClicked: {
                            const txt = String(modelData.text ?? "");
                            Quickshell.clipboardText = txt;
                            if (mediaRoot.model && typeof mediaRoot.model.setLocus === "function") {
                                mediaRoot.model.setLocus({
                                    kind: "image",
                                    id: `ocr-${txt.slice(0, 16)}`,
                                    label: `Text: ${txt.slice(0, 28)}`,
                                    path: mediaRoot.mediaPath,
                                    meta: modelData
                                });
                            }
                            mediaRoot.statusNotice(`Copied text: "${txt}"`);
                        }
                    }
                }
            }

            // Irreversible Solid Matte #121112 Redaction Blocks in paperSheet / painted-image space (z: 10 > OCR z: 8)
            Repeater {
                model: mediaRoot.redactions
                delegate: Rectangle {
                    required property var modelData
                    visible: Number(modelData.page ?? 0) === mediaRoot.currentPage
                    x: Math.round(mediaRoot.contentRectX + modelData.nx * mediaRoot.contentRectW)
                    y: Math.round(mediaRoot.contentRectY + modelData.ny * mediaRoot.contentRectH)
                    width: Math.max(24, Math.round(modelData.nw * mediaRoot.contentRectW))
                    height: Math.max(16, Math.round(modelData.nh * mediaRoot.contentRectH))
                    radius: 2
                    color: mediaRoot.matteRedactColor
                    z: 10

                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        onWheel: wheel => mediaRoot.handleCanvasWheel(wheel)
                    }
                }
            }

            // Numbered Spatial Pins (160ms non-overshooting S.DS.easeArrive settle from scale 0.92 -> 1.0)
            Repeater {
                model: mediaRoot.pins
                delegate: Item {
                    id: pinBadge
                    required property var modelData
                    visible: Number(modelData.page ?? 0) === mediaRoot.currentPage
                    x: Math.round(mediaRoot.contentRectX + modelData.nx * mediaRoot.contentRectW - width * 0.5)
                    y: Math.round(mediaRoot.contentRectY + modelData.ny * mediaRoot.contentRectH - height * 0.5)
                    width: 26
                    height: 26
                    z: 20
                    scale: 0.92
                    Component.onCompleted: scale = 1.0
                    Behavior on scale {
                        NumberAnimation {
                            duration: S.DS.dur(160)
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: S.DS.easeArrive
                        }
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: 13
                        color: mediaRoot.pinShadowRing
                    }

                    Rectangle {
                        anchors { fill: parent; margins: 2 }
                        radius: 11
                        color: S.DS.accent
                    }

                    S.TText {
                        anchors.centerIn: parent
                        text: String(modelData.num)
                        role: "meta"
                        size: 13
                        wght: 680
                        ink: "onAccent"
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onPressed: S.DS.markPointer()
                        onClicked: {
                            mediaRoot.selectedPinId = modelData.id;
                            mediaRoot.activeDrawer = "pins";
                        }
                    }
                }
            }

            // Calm Region Selection + anchored action strip (borderless tonal wash)
            Rectangle {
                visible: mediaRoot.lassoDragging || mediaRoot.lassoActive
                x: mediaRoot.lassoX
                y: mediaRoot.lassoY
                width: mediaRoot.lassoW
                height: mediaRoot.lassoH
                radius: S.DS.rControl
                color: mediaRoot.lassoFill
                z: 18
            }

            Rectangle {
                visible: mediaRoot.lassoActive
                x: Math.max(8, Math.min(spatialCanvas.width - width - 8, mediaRoot.lassoX))
                y: Math.max(8, Math.min(spatialCanvas.height - height - 8, mediaRoot.lassoY + mediaRoot.lassoH + 6))
                width: lassoBarRow.implicitWidth + 12
                height: lassoBarRow.implicitHeight + 10
                radius: S.DS.rControl + 1
                color: S.DS.bgElevated
                z: 25

                Row {
                    id: lassoBarRow
                    anchors.centerIn: parent
                    spacing: 4

                    S.TButton {
                        compact: true
                        variant: "primary"
                        text: "Ask"
                        onClicked: {
                            const cw = Math.max(1, mediaRoot.contentRectW);
                            const ch = Math.max(1, mediaRoot.contentRectH);
                            const nx = Math.max(0, Math.min(1, (mediaRoot.lassoX - mediaRoot.contentRectX) / cw));
                            const ny = Math.max(0, Math.min(1, (mediaRoot.lassoY - mediaRoot.contentRectY) / ch));
                            const nw = Math.max(0.02, Math.min(1 - nx, mediaRoot.lassoW / cw));
                            const nh = Math.max(0.02, Math.min(1 - ny, mediaRoot.lassoH / ch));
                            const locus = {
                                kind: "image",
                                id: `region-${Date.now()}`,
                                label: mediaRoot.isPdf ? `Selected area · Page ${mediaRoot.currentPage + 1}` : "Selected area",
                                path: mediaRoot.mediaPath,
                                meta: { nx: nx, ny: ny, nw: nw, nh: nh, page: mediaRoot.currentPage },
                                quickChips: [
                                    { label: "Explain", prompt: "Explain what stands out in this selected area" },
                                    { label: "Extract notes", prompt: "Extract key items from this selected area" },
                                    { label: "Summarize", prompt: "Summarize this selected area" }
                                ]
                            };
                            if (mediaRoot.model && typeof mediaRoot.model.setLocus === "function") mediaRoot.model.setLocus(locus);
                            const mappedPt = spatialCanvas.mapToItem(mediaRoot, mediaRoot.lassoX, mediaRoot.lassoY);
                            const anchorH = mediaRoot.lassoH;
                            mediaRoot.lassoActive = false;
                            mediaRoot.locusRequested(locus, mappedPt, anchorH, false);
                        }
                    }
                    S.TButton {
                        objectName: "mediaCopyTextBtn"
                        compact: true
                        variant: "subtle"
                        text: mediaRoot.hasSpatialOcr || mediaRoot.ocrRegions.length === 0 ? "Copy text" : "Copy page text"
                        onClicked: {
                            const res = mediaRoot.textInLasso();
                            mediaRoot.lassoActive = false;
                            if (res.text.length > 0) {
                                Quickshell.clipboardText = res.text;
                                mediaRoot.statusNotice(res.scoped ? "Copied selected text" : "Copied page text");
                            } else {
                                mediaRoot.statusNotice("No selectable text in that area");
                            }
                        }
                    }
                    S.TButton {
                        compact: true
                        variant: "subtle"
                        text: "Black out"
                        onClicked: {
                            const cw = Math.max(1, mediaRoot.contentRectW);
                            const ch = Math.max(1, mediaRoot.contentRectH);
                            const nx = Math.max(0, Math.min(1, (mediaRoot.lassoX - mediaRoot.contentRectX) / cw));
                            const ny = Math.max(0, Math.min(1, (mediaRoot.lassoY - mediaRoot.contentRectY) / ch));
                            const nw = Math.max(0.02, Math.min(1 - nx, mediaRoot.lassoW / cw));
                            const nh = Math.max(0.02, Math.min(1 - ny, mediaRoot.lassoH / ch));
                            const found = mediaRoot.textInLasso();
                            mediaRoot.addRedactionBox(nx, ny, nw, nh, "Selection", found.scoped ? found.text : "");
                        }
                    }
                }
            }
        }

        // ── High-Contrast Quiet Hint Directly Under the Page (APCA >= Lc 65, complements left subtitle) ──
        S.TText {
            Layout.fillWidth: true
            Layout.topMargin: 2
            horizontalAlignment: Text.AlignHCenter
            text: mediaRoot.lastRedactedPath.length > 0
                ? `Clean copy saved (${mediaRoot.lastRedactedPath.split("/").pop()})`
                : "Drag over text or numbers to select an area"
            role: "meta"
            size: 13
            ink: mediaRoot.lastRedactedPath.length > 0 ? "success" : "sec"
            elide: Text.ElideRight
        }

        // ── ONE Unboxed Footer Action Line Directly on the Sheet (uniform icon+text controls, fits 1 line at 1360px) ──
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 2
            spacing: 2

            Flow {
                id: dockFlow
                Layout.fillWidth: true
                spacing: 2

                S.TButton {
                    id: dockNoteBtn
                    compact: true
                    variant: "word"
                    icon: "edit_note"
                    text: mediaRoot.pins.length > 0 ? `Notes (${mediaRoot.pins.length})` : "Add note"
                    onClicked: mediaRoot.activeDrawer = (mediaRoot.activeDrawer === "pins" ? "" : "pins")
                }

                S.TButton {
                    id: dockRedactBtn
                    compact: true
                    variant: "word"
                    icon: "visibility_off"
                    text: "Black out"
                    onClicked: mediaRoot.autoRedactPii()
                }

                S.TButton {
                    id: dockPutBackRedactionsBtn
                    objectName: "mediaPutBackRedactionsBtn"
                    visible: mediaRoot.redactions.length > 0
                    compact: true
                    variant: "word"
                    icon: "undo"
                    text: "Put back"
                    tooltip: "Remove redactions and restore original view"
                    onClicked: mediaRoot.revertRedactions()
                }

                S.TButton {
                    id: dockToneBtn
                    visible: !mediaRoot.isPdf
                    compact: true
                    variant: mediaRoot.activeDrawer === "adjust" ? "subtle" : "word"
                    icon: "tune"
                    text: "Tone"
                    onClicked: mediaRoot.activeDrawer = (mediaRoot.activeDrawer === "adjust" ? "" : "adjust")
                }

                S.TButton {
                    id: dockKeepBtn
                    objectName: "mediaAttachBtn"
                    compact: true
                    variant: "word"
                    icon: "attach_file"
                    text: "Attach to message"
                    tooltip: "Attach this file to your next message"
                    enabled: mediaRoot.mediaPath.length > 0
                    onClicked: {
                        if (mediaRoot.model && typeof mediaRoot.model.addAttachedPaths === "function") {
                            mediaRoot.model.addAttachedPaths([mediaRoot.mediaPath]);
                        }
                        mediaRoot.statusNotice(`Attached ${mediaRoot.view?.title || "file"} to next message`);
                    }
                }

                S.TButton {
                    visible: Math.abs(mediaRoot.zoomLevel - 1.0) > 0.01
                    compact: true
                    variant: "word"
                    icon: "zoom_out_map"
                    text: "Reset zoom"
                    onClicked: {
                        mediaRoot.zoomLevel = 1.0;
                        mediaRoot.statusNotice("Reset zoom to 100%");
                    }
                }

                S.TButton {
                    visible: mediaRoot.pins.length > 0 || mediaRoot.redactions.length > 0 || Math.abs(mediaRoot.warmthVal) > 0.01 || Math.abs(mediaRoot.contrastVal) > 0.01
                    compact: true
                    variant: "word"
                    icon: "restart_alt"
                    text: "Reset edits"
                    onClicked: mediaRoot.resetAllEdits()
                }
            }

            S.TButton {
                visible: mediaRoot.mediaPath.length > 0
                Layout.alignment: Qt.AlignVCenter
                compact: true
                variant: "word"
                icon: "open_in_new"
                text: "Open"
                tooltip: "Open in app"
                onClicked: Quickshell.execDetached([`${Directories.tacitBin}/viewer-open`, mediaRoot.mediaPath])
            }
        }
    }
}
