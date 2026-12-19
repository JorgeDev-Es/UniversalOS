import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S

/**
 * Workspace 3: Precision Spreadsheet & Chart View (`kind: "table"`).
 * - Compact single-row toolbar: inline Search table…, labeled + Row / + Column, Table | Chart switch.
 * - Right-aligned tabular numerals for numeric columns + single-hue proportional share bar.
 * - Integrated Total row directly beneath the data (click to cycle Total / Average / Range / Rows) + inline + Add row.
 * - Quiet Source line + Copy table / Export, inline double-click editing, transparent EUR -> SEK conversion.
 */
Item {
    id: sheetRoot

    property var model: null
    property var view: null
    property var savedState: null
    property real bottomInset: 0
    property bool syncingView: false
    property bool _emittingSnapshot: false
    property var _lastEmittedSnapshot: null
    property string _syncedViewKey: ""
    property bool _hasLocalEdits: false

    property var columns: []
    property var rows: []
    property var rowProofs: []
    property var cellDiffs: ({})

    property string searchQuery: ""
    property string quickFilter: "all"    // "all" | "eur" | "high"
    property int sortCol: -1
    property bool sortAsc: true
    property int studioMode: 0            // 0 = Table, 1 = Chart
    property int chartType: 0             // 0 = Horizontal Bar, 1 = Share %
    property int summaryMode: 0           // 0 = Total, 1 = Average, 2 = Min-Max, 3 = Count
    property real eurToSekRate: 11.50
    property int selectedOrigRow: -1
    property int editingRow: -1
    property int editingCol: -1
    property bool addColOpen: false
    property string newColName: ""
    property int newColFormulaIdx: 0      // 0 = Text, 1 = VAT 25%, 2 = Notes
    property bool copiedCsv: false
    property bool exportingXlsx: false
    property string lastExportPath: ""
    property real swapBlur: 0.0

    readonly property bool hasPendingDiffs: Object.keys(sheetRoot.cellDiffs || {}).length > 0
    readonly property color accentSelection: Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.28)
    readonly property real minTableWidth: {
        const cols = Array.isArray(sheetRoot.columns) ? sheetRoot.columns : [];
        if (cols.length === 0) return 0;
        let w = 44; // row margins + quiet delete action slot
        for (let i = 0; i < cols.length; i++) {
            w += (i === 0 ? 156 : (i === sheetRoot.primaryNumericCol ? 132 : 104));
        }
        w += Math.max(0, cols.length) * 12;
        return w;
    }

    Connections {
        target: sheetRoot.model
        ignoreUnknownSignals: true
        function onRpcCompleted(op, reply) {
            if (String(op ?? "") !== "studio_generate" || !sheetRoot.exportingXlsx) return;
            sheetRoot.exportingXlsx = false;
            if (reply && (reply.ev === "studio_generated" || reply.ok === true) && reply.ok !== false) {
                const outPath = String(reply.path ?? "").trim();
                if (outPath.length > 0) sheetRoot.lastExportPath = outPath;
                const base = outPath.split("/").filter(s => s.length > 0).pop() || "table.xlsx";
                sheetRoot.statusNotice(`Exported ${base}`);
            } else if (reply && (reply.ev === "error" || reply.ok === false)) {
                sheetRoot.statusNotice(String(reply.message || "Could not export Excel file."));
            }
        }
    }

    signal statusNotice(string message)
    signal locusRequested(var locusObj, point anchorPt, real anchorH, bool byKeyboard)
    signal stateSnapshotChanged(var snapshot)

    onEurToSekRateChanged: {
        if (!sheetRoot.syncingView) sheetRoot.emitStateSnapshot();
    }
    onSearchQueryChanged: {
        if (!sheetRoot.syncingView) sheetRoot.emitStateSnapshot();
    }
    onQuickFilterChanged: {
        if (!sheetRoot.syncingView) sheetRoot.emitStateSnapshot();
    }
    onSortColChanged: {
        if (!sheetRoot.syncingView) sheetRoot.emitStateSnapshot();
    }
    onSortAscChanged: {
        if (!sheetRoot.syncingView) sheetRoot.emitStateSnapshot();
    }
    onStudioModeChanged: {
        if (!sheetRoot.syncingView) sheetRoot.emitStateSnapshot();
    }
    onSummaryModeChanged: {
        if (!sheetRoot.syncingView) sheetRoot.emitStateSnapshot();
    }
    onChartTypeChanged: {
        if (!sheetRoot.syncingView) sheetRoot.emitStateSnapshot();
    }
    onSelectedOrigRowChanged: {
        if (!sheetRoot.syncingView) sheetRoot.emitStateSnapshot();
    }

    Timer {
        id: scrollSaveTimer
        interval: 220
        repeat: false
        onTriggered: if (!sheetRoot.syncingView) sheetRoot.emitStateSnapshot()
    }

    Timer {
        id: csvCopiedReset
        interval: 1800
        onTriggered: sheetRoot.copiedCsv = false
    }

    SequentialAnimation {
        id: blurBridgeAnim
        NumberAnimation {
            target: sheetRoot
            property: "swapBlur"
            to: 0.28
            duration: S.DS.dur(70)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: S.DS.easeArrive
        }
        NumberAnimation {
            target: sheetRoot
            property: "swapBlur"
            to: 0.0
            duration: S.DS.dur(80)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: S.DS.easeArrive
        }
    }

    function switchStudioMode(idx) {
        if (sheetRoot.studioMode === idx) return;
        sheetRoot.studioMode = idx;
        if (!S.DS.reduceMotion && sheetRoot.visible) {
            blurBridgeAnim.restart();
        }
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

    function tableStateKey(v) {
        const title = String(v?.title ?? "Table").trim() || "Table";
        const sess = String(v?.session ?? "").trim();
        const rev = String(v?.rev ?? v?.revision ?? "").trim();
        return rev.length > 0 ? `${title}::${sess}::${rev}` : `${title}::${sess}`;
    }

    function emitStateSnapshot() {
        if (sheetRoot.syncingView || !sheetRoot.view) return;
        const snap = {
            key: sheetRoot.tableStateKey(sheetRoot.view),
            title: String(sheetRoot.view.title ?? "Table"),
            session: String(sheetRoot.view.session ?? ""),
            columns: sheetRoot.columns.map(c => String(c ?? "")),
            rows: sheetRoot.rows.map(r => r.map(c => String(c ?? ""))),
            rowProofs: sheetRoot.rowProofs.slice(),
            cellDiffs: Object.assign({}, sheetRoot.cellDiffs || {}),
            eurToSekRate: sheetRoot.eurToSekRate,
            summaryMode: sheetRoot.summaryMode,
            studioMode: sheetRoot.studioMode,
            chartType: sheetRoot.chartType,
            searchQuery: sheetRoot.searchQuery,
            quickFilter: sheetRoot.quickFilter,
            sortCol: sheetRoot.sortCol,
            sortAsc: sheetRoot.sortAsc,
            selectedOrigRow: sheetRoot.selectedOrigRow,
            scrollY: Math.round(sheetScroll.contentY)
        };
        sheetRoot._lastEmittedSnapshot = snap;
        sheetRoot._emittingSnapshot = true;
        try {
            sheetRoot.stateSnapshotChanged(snap);
        } finally {
            sheetRoot._emittingSnapshot = false;
        }
    }

    function syncFromView(forceRestoreSaved) {
        const v = sheetRoot.view;
        const key = v ? sheetRoot.tableStateKey(v) : "";
        // Guard against clobbering unsaved local edits / sort / filter when view object identity refreshes (e.g. Expand/Split)
        if (!forceRestoreSaved && key.length > 0 && key === sheetRoot._syncedViewKey && (sheetRoot._hasLocalEdits || sheetRoot.rows.length > 0)) {
            return;
        }
        sheetRoot.syncingView = true;
        sheetRoot._syncedViewKey = key;
        const saved = (key.length > 0 && sheetRoot.savedState && typeof sheetRoot.savedState === "object"
            && (!sheetRoot.savedState.key || sheetRoot.savedState.key === key)) ? sheetRoot.savedState : null;
        const savedCols = saved ? sheetRoot.toPlainArray(saved.columns) : [];
        if (saved && savedCols.length > 0) {
            sheetRoot.columns = savedCols.map(c => String(c ?? ""));
            sheetRoot.rows = sheetRoot.toPlainArray(saved.rows).map(r => sheetRoot.toPlainArray(r).map(c => String(c ?? "")));
            sheetRoot.rowProofs = sheetRoot.toPlainArray(saved.rowProofs);
            sheetRoot.cellDiffs = Object.assign({}, saved.cellDiffs || {});
            sheetRoot._hasLocalEdits = true;
        } else {
            const cols = sheetRoot.toPlainArray(v?.columns).map(c => String(c ?? ""));
            const rawRows = sheetRoot.toPlainArray(v?.rows);
            const normRows = [];
            for (let i = 0; i < rawRows.length; i++) {
                const r = rawRows[i];
                const arr = sheetRoot.toPlainArray(r);
                if (arr.length > 0 || Array.isArray(r)) {
                    normRows.push(cols.map((_, ci) => arr[ci] === undefined || arr[ci] === null ? "" : String(arr[ci])));
                } else if (r && typeof r === "object") {
                    normRows.push(cols.map(c => r[c] === undefined || r[c] === null ? "" : String(r[c])));
                }
            }
            sheetRoot.columns = cols;
            sheetRoot.rows = normRows;
            sheetRoot.rowProofs = sheetRoot.toPlainArray(v?.rowProofs);
            sheetRoot.cellDiffs = ({});
            sheetRoot._hasLocalEdits = false;
        }
        if (saved) {
            if (isFinite(Number(saved.eurToSekRate)) && Number(saved.eurToSekRate) > 0) {
                sheetRoot.eurToSekRate = Number(saved.eurToSekRate);
            }
            if (typeof saved.summaryMode === "number") sheetRoot.summaryMode = saved.summaryMode;
            if (typeof saved.studioMode === "number") sheetRoot.studioMode = saved.studioMode;
            if (typeof saved.chartType === "number") sheetRoot.chartType = saved.chartType;
            sheetRoot.searchQuery = String(saved.searchQuery ?? "");
            sheetRoot.quickFilter = String(saved.quickFilter ?? "all");
            sheetRoot.sortCol = typeof saved.sortCol === "number" ? saved.sortCol : -1;
            sheetRoot.sortAsc = saved.sortAsc !== undefined ? Boolean(saved.sortAsc) : true;
            sheetRoot.selectedOrigRow = typeof saved.selectedOrigRow === "number" ? saved.selectedOrigRow : -1;
            if (typeof saved.scrollY === "number" && isFinite(saved.scrollY) && saved.scrollY >= 0) {
                const restoreY = saved.scrollY;
                Qt.callLater(() => {
                    if (!sheetRoot || !sheetScroll) return;
                    const maxY = Math.max(0, sheetScroll.contentHeight - sheetScroll.height);
                    sheetScroll.contentY = Math.max(0, Math.min(maxY, restoreY));
                });
            }
        } else {
            sheetRoot.searchQuery = "";
            sheetRoot.quickFilter = "all";
            sheetRoot.sortCol = -1;
            sheetRoot.sortAsc = true;
            sheetRoot.selectedOrigRow = -1;
        }
        sheetRoot.editingRow = -1;
        sheetRoot.editingCol = -1;
        sheetRoot.syncingView = false;
    }

    onViewChanged: syncFromView(false)
    onSavedStateChanged: {
        if (sheetRoot.syncingView || sheetRoot._emittingSnapshot)
            return;
        if (sheetRoot.savedState === sheetRoot._lastEmittedSnapshot)
            return;
        if (sheetRoot.view && sheetRoot.savedState && typeof sheetRoot.savedState === "object")
            sheetRoot.syncFromView(true);
    }
    Component.onCompleted: syncFromView(false)

    function parseNumericValue(cellText) {
        const s = String(cellText ?? "").trim();
        if (!s.length) return NaN;
        const isEur = /€|\bEUR\b/i.test(s);
        let cleaned = s.replace(/[€$£¥]|EUR|SEK|USD|kr/gi, "").replace(/\s+/g, "").trim();
        if (/^\d{1,3}(,\d{3})+(\.\d+)?$/.test(cleaned)) {
            cleaned = cleaned.replace(/,/g, "");
        } else if (/^\d+(,\d{1,2})$/.test(cleaned)) {
            cleaned = cleaned.replace(",", ".");
        } else {
            cleaned = cleaned.replace(/,/g, "");
        }
        const m = cleaned.match(/^-?\d+(\.\d+)?/);
        if (!m) return NaN;
        const n = Number(m[0]);
        if (!isFinite(n)) return NaN;
        return isEur ? n * sheetRoot.eurToSekRate : n;
    }

    function parseRawNumber(cellText) {
        const s = String(cellText ?? "").trim();
        let cleaned = s.replace(/[€$£¥]|EUR|SEK|USD|kr/gi, "").replace(/\s+/g, "").trim();
        if (/^\d{1,3}(,\d{3})+(\.\d+)?$/.test(cleaned)) cleaned = cleaned.replace(/,/g, "");
        else cleaned = cleaned.replace(/,/g, "");
        const m = cleaned.match(/^-?\d+(\.\d+)?/);
        return m ? Number(m[0]) : NaN;
    }

    function isEurCell(cellText) {
        return /€|\bEUR\b/i.test(String(cellText ?? ""));
    }

    function formatSek(n) {
        if (!isFinite(n)) return "0 kr";
        const rounded = Math.round(n);
        return `${String(rounded).replace(/\B(?=(\d{3})+(?!\d))/g, ",")} kr`;
    }

    function formatPlainNumber(n) {
        if (!isFinite(n)) return "0";
        const isInt = Math.abs(n - Math.round(n)) < 1e-6;
        if (isInt) {
            return String(Math.round(n)).replace(/\B(?=(\d{3})+(?!\d))/g, ",");
        }
        const parts = n.toFixed(2).replace(/\.?0+$/, "").split(".");
        parts[0] = parts[0].replace(/\B(?=(\d{3})+(?!\d))/g, ",");
        return parts.join(".");
    }

    function detectColumnUnit(colIdx) {
        const hdr = String(sheetRoot.columns[colIdx] ?? "");
        const rs = sheetRoot.rows;
        let sawSek = false;
        let sawEur = false;
        let sawUsd = false;
        let sawGbp = false;
        let sawPct = false;
        if (/\bSEK\b|\bkr\b/i.test(hdr)) sawSek = true;
        if (/€|\bEUR\b/i.test(hdr)) sawEur = true;
        if (/\$|\bUSD\b/i.test(hdr)) sawUsd = true;
        if (/£|\bGBP\b/i.test(hdr)) sawGbp = true;
        if (/%|\bshare\b|\bpercent\b/i.test(hdr)) sawPct = true;
        for (let r = 0; r < rs.length; r++) {
            const s = String(rs[r]?.[colIdx] ?? "");
            if (/\bSEK\b|\bkr\b/i.test(s)) sawSek = true;
            if (/€|\bEUR\b/i.test(s)) sawEur = true;
            if (/\$|\bUSD\b/i.test(s)) sawUsd = true;
            if (/£|\bGBP\b/i.test(s)) sawGbp = true;
            if (/%/.test(s)) sawPct = true;
        }
        if (sawSek) return "SEK";
        if (sawEur) return "EUR";
        if (sawUsd) return "USD";
        if (sawGbp) return "GBP";
        if (sawPct) return "%";
        return "";
    }

    readonly property string primaryUnit: sheetRoot.detectColumnUnit(sheetRoot.primaryNumericCol)

    function parseValueForUnit(cellText, unit) {
        if (unit === "SEK") return sheetRoot.parseNumericValue(cellText);
        return sheetRoot.parseRawNumber(cellText);
    }

    function formatValueForUnit(n, unit) {
        if (!isFinite(n)) return "0";
        if (unit === "SEK") return sheetRoot.formatSek(n);
        if (unit === "EUR") return `€${sheetRoot.formatPlainNumber(n)}`;
        if (unit === "USD") return `$${sheetRoot.formatPlainNumber(n)}`;
        if (unit === "GBP") return `£${sheetRoot.formatPlainNumber(n)}`;
        if (unit === "%") return `${sheetRoot.formatPlainNumber(n)}%`;
        return sheetRoot.formatPlainNumber(n);
    }

    function formatPrimaryValue(n) {
        return sheetRoot.formatValueForUnit(n, sheetRoot.primaryUnit);
    }

    function displayColumnHeader(colIdx) {
        const raw = String(sheetRoot.columns[colIdx] ?? "");
        if (sheetRoot.detectColumnUnit(colIdx) === "SEK") {
            return raw.replace(/\(\s*SEK\s*\)/gi, "(kr)").replace(/\bSEK\b/g, "kr");
        }
        return raw;
    }

    function footerEntityLabel(count) {
        const c0 = String(sheetRoot.columns[0] ?? "").trim().toLowerCase();
        if (c0.length > 0 && /^[a-z]+$/.test(c0) && c0 !== "name" && c0 !== "item") {
            const base = c0.endsWith("s") ? c0.slice(0, -1) : c0;
            return `${count} ${count === 1 ? base : base + "s"}`;
        }
        return `${count} row${count === 1 ? "" : "s"}`;
    }

    function isColumnNumeric(colIdx) {
        if (colIdx <= 0) return false;
        const colName = String(sheetRoot.columns[colIdx] ?? "");
        if (/amount|price|cost|total|sek|eur|usd|quote|budget|fee|seat|qty|count|vat/i.test(colName)) return true;
        const rs = sheetRoot.rows;
        let numHits = 0;
        for (let r = 0; r < rs.length; r++) {
            if (isFinite(sheetRoot.parseNumericValue(rs[r][colIdx]))) numHits++;
        }
        return rs.length > 0 && numHits * 2 >= rs.length;
    }

    readonly property int primaryNumericCol: {
        const cols = sheetRoot.columns;
        for (let c = 0; c < cols.length; c++) {
            if (/\b(total|amount|sum|subtotal|grand)\b/i.test(cols[c])) return c;
        }
        for (let c = 0; c < cols.length; c++) {
            if (/\b(cost|budget|quote|sek|eur|usd|fee|price)\b/i.test(cols[c]) && !/\bunit\b/i.test(cols[c])) return c;
        }
        for (let c = 0; c < cols.length; c++) {
            if (/price|rate/i.test(cols[c])) return c;
        }
        const rs = sheetRoot.rows;
        for (let c = cols.length - 1; c >= 1; c--) {
            for (let r = 0; r < rs.length; r++) {
                if (isFinite(sheetRoot.parseNumericValue(rs[r][c]))) return c;
            }
        }
        return cols.length > 1 ? cols.length - 1 : 0;
    }

    readonly property bool hasEurRows: {
        const rs = sheetRoot.rows;
        for (let r = 0; r < rs.length; r++) {
            for (let c = 0; c < rs[r].length; c++) {
                if (sheetRoot.isEurCell(rs[r][c])) return true;
            }
        }
        return false;
    }

    readonly property real highFilterThreshold: {
        const rs = sheetRoot.rows;
        const numCol = sheetRoot.primaryNumericCol;
        const unit = sheetRoot.primaryUnit;
        let sum = 0;
        let count = 0;
        let maxV = -Infinity;
        for (let i = 0; i < rs.length; i++) {
            const row = rs[i];
            if (!Array.isArray(row)) continue;
            const v = sheetRoot.parseValueForUnit(row[numCol], unit);
            if (isFinite(v)) {
                sum += v;
                count++;
                if (v > maxV) maxV = v;
            }
        }
        if (unit === "SEK" && maxV > 15000) return 15000;
        return count > 0 ? (sum / count) : 0;
    }

    readonly property var displayEntries: {
        const rs = sheetRoot.rows;
        const q = sheetRoot.searchQuery.trim().toLowerCase();
        const numCol = sheetRoot.primaryNumericCol;
        const unit = sheetRoot.primaryUnit;
        const highCutoff = sheetRoot.highFilterThreshold;
        const out = [];
        for (let i = 0; i < rs.length; i++) {
            const row = rs[i];
            if (!Array.isArray(row)) continue;
            if (q.length > 0 && !row.some(c => String(c ?? "").toLowerCase().includes(q))) continue;
            if (sheetRoot.quickFilter === "eur" && !row.some(c => sheetRoot.isEurCell(c))) continue;
            if (sheetRoot.quickFilter === "high") {
                const v = sheetRoot.parseValueForUnit(row[numCol], unit);
                if (!isFinite(v) || v <= highCutoff) continue;
            }
            out.push({ origIdx: i, cells: row });
        }
        const sc = sheetRoot.sortCol;
        if (sc >= 0 && sc < sheetRoot.columns.length) {
            const dir = sheetRoot.sortAsc ? 1 : -1;
            out.sort((a, b) => {
                const av = String(a.cells[sc] ?? "");
                const bv = String(b.cells[sc] ?? "");
                const an = sheetRoot.parseNumericValue(av);
                const bn = sheetRoot.parseNumericValue(bv);
                if (isFinite(an) && isFinite(bn) && an !== bn) return (an - bn) * dir;
                return av.localeCompare(bv, undefined, { numeric: true, sensitivity: "base" }) * dir;
            });
        }
        return out;
    }

    readonly property var summaryStats: {
        const entries = sheetRoot.displayEntries;
        const col = sheetRoot.primaryNumericCol;
        let sum = 0;
        let absSum = 0;
        let count = 0;
        let minV = Infinity;
        let maxV = -Infinity;
        for (let i = 0; i < entries.length; i++) {
            const v = sheetRoot.parseValueForUnit(entries[i].cells[col], sheetRoot.primaryUnit);
            if (isFinite(v)) {
                sum += v;
                absSum += Math.abs(v);
                count++;
                if (v < minV) minV = v;
                if (v > maxV) maxV = v;
            }
        }
        return {
            sum: sum,
            absSum: absSum,
            avg: count > 0 ? sum / count : 0,
            min: count > 0 ? minV : 0,
            max: count > 0 ? maxV : 0,
            hasNegative: count > 0 && minV < 0,
            count: entries.length,
            numericCount: count
        };
    }

    readonly property string summaryModeTitle: {
        if (sheetRoot.summaryMode === 0) return "Total";
        if (sheetRoot.summaryMode === 1) return "Average";
        if (sheetRoot.summaryMode === 2) return "Range";
        return "Rows";
    }

    readonly property string summaryModeValue: {
        const s = sheetRoot.summaryStats;
        if (sheetRoot.summaryMode === 0) return sheetRoot.formatPrimaryValue(s.sum);
        if (sheetRoot.summaryMode === 1) return sheetRoot.formatPrimaryValue(s.avg);
        if (sheetRoot.summaryMode === 2) return `${sheetRoot.formatPrimaryValue(s.min)} – ${sheetRoot.formatPrimaryValue(s.max)}`;
        return `${s.count}`;
    }

    function handleEscape() {
        if (sheetRoot.editingRow >= 0 || sheetRoot.editingCol >= 0) {
            sheetRoot.editingRow = -1;
            sheetRoot.editingCol = -1;
            return true;
        }
        if (sheetRoot.hasPendingDiffs) {
            sheetRoot.revertAllDiffs();
            return true;
        }
        if (sheetRoot.addColOpen) {
            sheetRoot.addColOpen = false;
            return true;
        }
        return false;
    }

    readonly property var activeRowProof: {
        const idx = sheetRoot.selectedOrigRow;
        if (idx < 0 || idx >= sheetRoot.rows.length) return null;
        const row = sheetRoot.rows[idx];
        const explicit = sheetRoot.rowProofs[idx];
        if (explicit && typeof explicit === "object") return explicit;
        let sourceText = "";
        let pathGuess = "";
        for (let c = 0; c < sheetRoot.columns.length; c++) {
            const cn = sheetRoot.columns[c].toLowerCase();
            const val = String(row[c] ?? "").trim();
            if (/source|origin|file|pdf|link|url/.test(cn) && val.length > 0) {
                sourceText = val;
                if (/\.(pdf|png|jpe?g|md)$/i.test(val) || val.startsWith("/") || val.startsWith("http")) pathGuess = val;
            }
        }
        const label = String(row[0] ?? `Row ${idx + 1}`);
        const numVal = String(row[sheetRoot.primaryNumericCol] ?? "");
        return {
            label: label,
            source: sourceText || (sheetRoot.view?.summary || "Added in this table"),
            path: pathGuess,
            quote: numVal.length > 0 ? `${sheetRoot.columns[sheetRoot.primaryNumericCol] || "Amount"}: ${numVal}` : "",
            kind: /\.pdf$/i.test(pathGuess) ? "pdf" : (/\.(png|jpe?g|webp)$/i.test(pathGuess) ? "image" : (/^https?:\/\//i.test(pathGuess) ? "web" : ""))
        };
    }

    // ── Sheet Mutations (100% local + unified Ctrl+Z) ───────────────────────
    function commitCellEdit(origRowIdx, colIdx, newVal) {
        if (origRowIdx < 0 || origRowIdx >= sheetRoot.rows.length) return;
        const prev = String(sheetRoot.rows[origRowIdx][colIdx] ?? "");
        const nextVal = String(newVal ?? "");
        sheetRoot.editingRow = -1;
        sheetRoot.editingCol = -1;
        if (prev === nextVal) return;
        const nextRows = sheetRoot.rows.map((r, ri) => ri === origRowIdx ? r.map((c, ci) => ci === colIdx ? nextVal : c) : r);
        sheetRoot.rows = nextRows;
        sheetRoot._hasLocalEdits = true;
        sheetRoot.emitStateSnapshot();
        if (sheetRoot.model && typeof sheetRoot.model.pushUnifiedUndo === "function") {
            sheetRoot.model.pushUnifiedUndo({
                domain: "table",
                label: `Edit cell (${sheetRoot.columns[colIdx] || "Col"})`,
                undoFn: () => {
                    if (!sheetRoot || !sheetRoot.visible) return false;
                    sheetRoot.rows = sheetRoot.rows.map((r, ri) => ri === origRowIdx ? r.map((c, ci) => ci === colIdx ? prev : c) : r);
                    sheetRoot.emitStateSnapshot();
                    return true;
                }
            });
        }
    }

    function addRow() {
        const blank = sheetRoot.columns.map((_, ci) => ci === 0 ? `Item ${sheetRoot.rows.length + 1}` : "");
        const prevLen = sheetRoot.rows.length;
        sheetRoot.rows = sheetRoot.rows.concat([blank]);
        sheetRoot.selectedOrigRow = prevLen;
        sheetRoot.editingRow = prevLen;
        sheetRoot.editingCol = 0;
        sheetRoot._hasLocalEdits = true;
        sheetRoot.emitStateSnapshot();
        Qt.callLater(() => {
            if (sheetScroll && sheetScroll.contentHeight > sheetScroll.height)
                sheetScroll.contentY = Math.max(0, sheetScroll.contentHeight - sheetScroll.height);
        });
        if (sheetRoot.model && typeof sheetRoot.model.pushUnifiedUndo === "function") {
            sheetRoot.model.pushUnifiedUndo({
                domain: "table",
                label: "Add table row",
                undoFn: () => { if (!sheetRoot || !sheetRoot.visible) return false; sheetRoot.rows = sheetRoot.rows.slice(0, prevLen); sheetRoot.emitStateSnapshot(); return true; }
            });
        }
    }

    function deleteRow(origRowIdx) {
        if (origRowIdx < 0 || origRowIdx >= sheetRoot.rows.length) return;
        const prevRows = sheetRoot.rows.map(r => r.slice());
        const prevDiffs = Object.assign({}, sheetRoot.cellDiffs || {});
        const rowLabel = String(sheetRoot.rows[origRowIdx]?.[0] ?? `Row ${origRowIdx + 1}`).trim() || `Row ${origRowIdx + 1}`;
        const nextRows = sheetRoot.rows.filter((_, ri) => ri !== origRowIdx);
        const nextDiffs = {};
        const dKeys = Object.keys(prevDiffs);
        for (let i = 0; i < dKeys.length; i++) {
            const parts = dKeys[i].split(":");
            const rIdx = Number(parts[0]);
            const cIdx = Number(parts[1]);
            if (!isFinite(rIdx) || !isFinite(cIdx) || rIdx === origRowIdx) continue;
            const mappedR = rIdx > origRowIdx ? rIdx - 1 : rIdx;
            nextDiffs[`${mappedR}:${cIdx}`] = prevDiffs[dKeys[i]];
        }
        sheetRoot.editingRow = -1;
        sheetRoot.editingCol = -1;
        sheetRoot.rows = nextRows;
        sheetRoot.cellDiffs = nextDiffs;
        if (sheetRoot.selectedOrigRow === origRowIdx)
            sheetRoot.selectedOrigRow = nextRows.length > 0 ? Math.min(origRowIdx, nextRows.length - 1) : -1;
        else if (sheetRoot.selectedOrigRow > origRowIdx)
            sheetRoot.selectedOrigRow = sheetRoot.selectedOrigRow - 1;
        sheetRoot._hasLocalEdits = true;
        sheetRoot.emitStateSnapshot();
        if (sheetRoot.model && typeof sheetRoot.model.pushUnifiedUndo === "function") {
            sheetRoot.model.pushUnifiedUndo({
                domain: "table",
                label: `Remove row ${rowLabel}`,
                undoFn: () => {
                    if (!sheetRoot || !sheetRoot.visible) return false;
                    sheetRoot.rows = prevRows;
                    sheetRoot.cellDiffs = prevDiffs;
                    sheetRoot.emitStateSnapshot();
                    return true;
                }
            });
        }
        sheetRoot.statusNotice(`Removed "${rowLabel}"`);
    }

    function deleteColumn(colIdx) {
        if (sheetRoot.columns.length <= 1 || colIdx < 0 || colIdx >= sheetRoot.columns.length) return;
        const prevCols = sheetRoot.columns.slice();
        const prevRows = sheetRoot.rows.map(r => r.slice());
        const prevDiffs = Object.assign({}, sheetRoot.cellDiffs || {});
        const prevSortCol = sheetRoot.sortCol;
        const colName = String(sheetRoot.columns[colIdx] ?? `Column ${colIdx + 1}`);
        const nextCols = sheetRoot.columns.filter((_, ci) => ci !== colIdx);
        const nextRows = sheetRoot.rows.map(r => r.filter((_, ci) => ci !== colIdx));
        const nextDiffs = {};
        const dKeys = Object.keys(prevDiffs);
        for (let i = 0; i < dKeys.length; i++) {
            const parts = dKeys[i].split(":");
            const rIdx = Number(parts[0]);
            const cIdx = Number(parts[1]);
            if (!isFinite(rIdx) || !isFinite(cIdx) || cIdx === colIdx) continue;
            const mappedC = cIdx > colIdx ? cIdx - 1 : cIdx;
            nextDiffs[`${rIdx}:${mappedC}`] = prevDiffs[dKeys[i]];
        }
        sheetRoot.editingRow = -1;
        sheetRoot.editingCol = -1;
        if (sheetRoot.sortCol === colIdx) sheetRoot.sortCol = -1;
        else if (sheetRoot.sortCol > colIdx) sheetRoot.sortCol = sheetRoot.sortCol - 1;
        sheetRoot.columns = nextCols;
        sheetRoot.rows = nextRows;
        sheetRoot.cellDiffs = nextDiffs;
        sheetRoot._hasLocalEdits = true;
        sheetRoot.emitStateSnapshot();
        if (sheetRoot.model && typeof sheetRoot.model.pushUnifiedUndo === "function") {
            sheetRoot.model.pushUnifiedUndo({
                domain: "table",
                label: `Remove column ${colName}`,
                undoFn: () => {
                    if (!sheetRoot || !sheetRoot.visible) return false;
                    sheetRoot.columns = prevCols;
                    sheetRoot.rows = prevRows;
                    sheetRoot.cellDiffs = prevDiffs;
                    sheetRoot.sortCol = prevSortCol;
                    sheetRoot.emitStateSnapshot();
                    return true;
                }
            });
        }
        sheetRoot.statusNotice(`Removed column "${colName}"`);
    }

    function addColumn() {
        const fType = sheetRoot.newColFormulaIdx;
        const name = sheetRoot.newColName.trim() || (fType === 1 ? "VAT (25%)" : (fType === 2 ? "Notes" : `Column ${sheetRoot.columns.length + 1}`));
        const prevCols = sheetRoot.columns.slice();
        const prevRows = sheetRoot.rows.map(r => r.slice());
        const numCol = sheetRoot.primaryNumericCol;
        const nextCols = sheetRoot.columns.concat([name]);
        const nextRows = sheetRoot.rows.map(r => {
            let val = "";
            if (fType === 1) {
                const n = sheetRoot.parseValueForUnit(r[numCol], sheetRoot.primaryUnit);
                val = isFinite(n) ? sheetRoot.formatPrimaryValue(n * 0.25) : "—";
            } else if (fType === 2) {
                val = "Review";
            }
            return r.concat([val]);
        });
        sheetRoot.columns = nextCols;
        sheetRoot.rows = nextRows;
        sheetRoot.newColName = "";
        sheetRoot.addColOpen = false;
        sheetRoot._hasLocalEdits = true;
        sheetRoot.emitStateSnapshot();
        if (sheetRoot.model && typeof sheetRoot.model.pushUnifiedUndo === "function") {
            sheetRoot.model.pushUnifiedUndo({
                domain: "table",
                label: `Add column ${name}`,
                undoFn: () => { if (!sheetRoot || !sheetRoot.visible) return false; sheetRoot.columns = prevCols; sheetRoot.rows = prevRows; sheetRoot.emitStateSnapshot(); return true; }
            });
        }
        sheetRoot.statusNotice(`Added column "${name}"`);
    }

    function normalizeEurToSek() {
        const diffs = {};
        let changed = 0;
        const prevRows = sheetRoot.rows.map(r => r.slice());
        const nextRows = sheetRoot.rows.map((r, ri) => r.map((cell, ci) => {
            if (!sheetRoot.isEurCell(cell)) return cell;
            const rawNum = sheetRoot.parseRawNumber(cell);
            if (!isFinite(rawNum)) return cell;
            const converted = sheetRoot.formatSek(rawNum * sheetRoot.eurToSekRate);
            diffs[`${ri}:${ci}`] = { oldVal: cell, newVal: converted };
            changed++;
            return converted;
        }));
        if (changed === 0) {
            sheetRoot.statusNotice("All amounts are already in SEK.");
            return;
        }
        sheetRoot.rows = nextRows;
        sheetRoot.cellDiffs = diffs;
        sheetRoot._hasLocalEdits = true;
        sheetRoot.emitStateSnapshot();
        if (sheetRoot.model && typeof sheetRoot.model.pushUnifiedUndo === "function") {
            sheetRoot.model.pushUnifiedUndo({
                domain: "table",
                label: `Convert ${changed} EUR amount${changed === 1 ? "" : "s"} to SEK`,
                undoFn: () => { if (!sheetRoot || !sheetRoot.visible) return false; sheetRoot.rows = prevRows; sheetRoot.cellDiffs = ({}); sheetRoot.emitStateSnapshot(); return true; }
            });
        }
        sheetRoot.statusNotice(`Previewing ${changed} EUR → SEK conversion${changed === 1 ? "" : "s"} (Tab to keep)`);
    }

    function keepAllDiffs() {
        sheetRoot.cellDiffs = ({});
        sheetRoot.emitStateSnapshot();
        sheetRoot.statusNotice("Kept SEK amounts");
    }

    function revertAllDiffs() {
        const diffs = sheetRoot.cellDiffs || {};
        const nextRows = sheetRoot.rows.map((r, ri) => r.map((cell, ci) => {
            const d = diffs[`${ri}:${ci}`];
            return d ? d.oldVal : cell;
        }));
        sheetRoot.rows = nextRows;
        sheetRoot.cellDiffs = ({});
        sheetRoot.emitStateSnapshot();
        sheetRoot.statusNotice("Put back original EUR amounts");
    }

    function buildCsvText() {
        const esc = v => {
            const s = String(v ?? "");
            return /[",\n\r]/.test(s) ? `"${s.replace(/"/g, "\"\"")}"` : s;
        };
        const lines = [sheetRoot.columns.map(esc).join(",")];
        for (let i = 0; i < sheetRoot.displayEntries.length; i++) {
            const r = sheetRoot.displayEntries[i].cells;
            lines.push(sheetRoot.columns.map((_, ci) => esc(r[ci] ?? "")).join(","));
        }
        return lines.join("\n") + "\n";
    }

    function exportCsvFile() {
        const csv = sheetRoot.buildCsvText();
        Quickshell.clipboardText = csv;
        if (!sheetRoot.model?.host || !sheetRoot.model?.connected) {
            sheetRoot.statusNotice("Copied table to clipboard");
            return;
        }
        const modelRef = sheetRoot.model;
        const docs = modelRef.scopeDir ? modelRef.scopeDir("documents", null) : `${modelRef.home}/Documents`;
        const slug = String(sheetRoot.view?.title ?? "table").toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "") || "table";
        const tryExport = attempt => {
            if (!modelRef?.host) return;
            const name = attempt <= 1
                ? `${slug}.csv`
                : (attempt <= 50 ? `${slug} (${attempt}).csv` : `${slug}-${Date.now()}.csv`);
            const dest = `${docs}/${name}`;
            modelRef.host.request({ op: "file_read", path: dest }, rd => {
                if ((rd?.ev === "file_read" || rd?.ok === true) && attempt <= 50) {
                    tryExport(attempt + 1);
                    return;
                }
                if (!modelRef?.host) return;
                modelRef.host.request({
                    op: "file_write",
                    path: dest,
                    content: csv,
                    create_dirs: true,
                    force: false,
                    actor: "you",
                    label: "Export table"
                }, r => {
                    if ((r?.ev === "file_conflict" || r?.conflict === true) && attempt <= 50) {
                        tryExport(attempt + 1);
                        return;
                    }
                    if (!sheetRoot) return;
                    if (r?.ev === "file_written" || r?.ok) {
                        sheetRoot.lastExportPath = String(r.path || dest);
                        sheetRoot.statusNotice(`Saved table to Documents/${name}`);
                    } else {
                        sheetRoot.statusNotice("Copied table to clipboard");
                    }
                });
            });
        };
        tryExport(1);
    }

    function exportXlsxFile() {
        if (sheetRoot.exportingXlsx) return;
        const headers = sheetRoot.columns.slice();
        const rowsOut = sheetRoot.displayEntries.map(e => headers.map((_, ci) => String(e.cells[ci] ?? "")));
        const title = String(sheetRoot.view?.title ?? "Table").trim() || "Table";
        const payload = {
            op: "studio_generate",
            format: "xlsx",
            title: title,
            headers: headers,
            rows: rowsOut
        };
        if (sheetRoot.model?.host && sheetRoot.model?.connected !== false && typeof sheetRoot.model.host.request === "function") {
            sheetRoot.exportingXlsx = true;
            sheetRoot.statusNotice("Exporting Excel workbook…");
            sheetRoot.model.host.request(payload, r => {
                if (!sheetRoot) return;
                sheetRoot.exportingXlsx = false;
                if (r && (r.ev === "studio_generated" || r.ok === true) && r.ok !== false) {
                    const outPath = String(r.path ?? "").trim();
                    if (outPath.length > 0) sheetRoot.lastExportPath = outPath;
                    const base = outPath.split("/").filter(s => s.length > 0).pop() || `${title}.xlsx`;
                    sheetRoot.statusNotice(`Exported ${base}`);
                } else {
                    sheetRoot.statusNotice(String(r?.message || "Could not export Excel workbook."));
                }
            });
            return;
        }
        if (sheetRoot.model && typeof sheetRoot.model.commandDispatched === "function") {
            sheetRoot.exportingXlsx = true;
            sheetRoot.statusNotice("Exporting Excel workbook…");
            sheetRoot.model.commandDispatched("studio_generate", payload);
            return;
        }
        sheetRoot.statusNotice("Reconnect to export Excel workbook");
    }

    function openAsk() {
        const idx = (sheetRoot.selectedOrigRow >= 0 && sheetRoot.selectedOrigRow < sheetRoot.rows.length)
            ? sheetRoot.selectedOrigRow
            : (sheetRoot.rows.length > 0 ? 0 : -1);
        sheetRoot.requestRowLocus(idx, 0, studioBody, true);
    }

    function openSourceProof() {
        const proof = sheetRoot.activeRowProof;
        if (!proof || !sheetRoot.model) return;
        sheetRoot.emitStateSnapshot();
        if (proof.path && proof.path.length > 0) {
            const kind = proof.kind || (/\.pdf$/i.test(proof.path) ? "pdf" : "image");
            if (typeof sheetRoot.model.openPanelFromSpec === "function") {
                sheetRoot.model.openPanelFromSpec({
                    kind: kind,
                    path: proof.path,
                    title: proof.source || proof.label,
                    page: Number(proof.page ?? 0) || 0,
                    summary: proof.quote || ""
                }, sheetRoot.view?.session || "", true);
                return;
            }
        }
        sheetRoot.statusNotice(`From: ${proof.source}`);
    }

    function requestRowLocus(origRowIdx, colIdx, anchorItem, byKeyboard) {
        const hasRow = typeof origRowIdx === "number" && origRowIdx >= 0 && origRowIdx < sheetRoot.rows.length;
        const row = hasRow ? sheetRoot.rows[origRowIdx] : null;
        const cIdx = (typeof colIdx === "number" && colIdx >= 0 && colIdx < sheetRoot.columns.length) ? colIdx : 0;
        const title = String(sheetRoot.view?.title ?? "Table");
        const rowName = hasRow ? String(row?.[0] ?? `Row ${origRowIdx + 1}`).trim() : "";
        const colName = String(sheetRoot.columns[cIdx] ?? "").trim();
        const label = hasRow
            ? `${title} · ${rowName || ("Row " + (origRowIdx + 1))}${colName.length > 0 && cIdx > 0 ? (" · " + colName) : ""}`
            : title;
        const locus = {
            kind: "table",
            id: hasRow ? `${origRowIdx}:${cIdx}` : `table:${title}`,
            label: label,
            path: "",
            meta: hasRow
                ? { row: origRowIdx, col: cIdx, value: String(row?.[cIdx] ?? ""), cells: row ? row.slice() : [] }
                : { rows: sheetRoot.rows.length, columns: sheetRoot.columns.slice() },
            quickChips: [
                { label: "Explain", prompt: "Explain this row and its numbers" },
                { label: "Check math", prompt: "Verify the numbers and totals here" },
                { label: "Compare", prompt: "Compare this against the other rows" }
            ]
        };
        if (sheetRoot.model && typeof sheetRoot.model.setLocus === "function")
            sheetRoot.model.setLocus(locus);
        const pt = (anchorItem && typeof anchorItem.mapToItem === "function")
            ? anchorItem.mapToItem(sheetRoot, 16, 0)
            : Qt.point(24, 96);
        const h = (anchorItem && anchorItem.height > 0) ? anchorItem.height : 32;
        sheetRoot.locusRequested(locus, pt, h, !!byKeyboard);
    }

    Keys.onPressed: event => {
        if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_K) {
            sheetRoot.openAsk();
            event.accepted = true;
            return;
        }
        if (sheetRoot.hasPendingDiffs && event.key === Qt.Key_Tab) {
            sheetRoot.keepAllDiffs();
            event.accepted = true;
        } else if (sheetRoot.hasPendingDiffs && event.key === Qt.Key_Escape) {
            sheetRoot.revertAllDiffs();
            event.accepted = true;
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: 4
        anchors.rightMargin: 4
        anchors.topMargin: 6
        anchors.bottomMargin: 14 + sheetRoot.bottomInset
        spacing: 10

        // ── Compact Spreadsheet Toolbar: inline search + quick filters + Column + Table|Chart (Add row lives once inline below Total) ──
        Flow {
            Layout.fillWidth: true
            spacing: 6

            S.SearchInput {
                width: Math.min(200, Math.max(120, sheetRoot.width - 340))
                placeholder: "Search table…"
                text: sheetRoot.searchQuery
                onEdited: v => sheetRoot.searchQuery = v
                onCleared: sheetRoot.searchQuery = ""
            }

            S.TFilterChip {
                objectName: "sheetFilterAll"
                label: "All"
                active: sheetRoot.quickFilter === "all"
                onClicked: sheetRoot.quickFilter = "all"
            }

            S.TFilterChip {
                objectName: "sheetFilterEur"
                visible: sheetRoot.hasEurRows || sheetRoot.quickFilter === "eur"
                label: "EUR"
                active: sheetRoot.quickFilter === "eur"
                onClicked: sheetRoot.quickFilter = (sheetRoot.quickFilter === "eur" ? "all" : "eur")
            }

            S.TFilterChip {
                objectName: "sheetFilterHigh"
                visible: sheetRoot.rows.length > 1
                label: "High"
                active: sheetRoot.quickFilter === "high"
                onClicked: sheetRoot.quickFilter = (sheetRoot.quickFilter === "high" ? "all" : "high")
            }

            S.TButton {
                compact: true
                variant: sheetRoot.addColOpen ? "subtle" : "word"
                icon: "add"
                text: "Column"
                tooltip: "Add column"
                onClicked: sheetRoot.addColOpen = !sheetRoot.addColOpen
            }

            S.TSegmented {
                model: ["Table", "Chart"]
                currentIndex: sheetRoot.studioMode
                onActivated: idx => sheetRoot.switchStudioMode(idx)
            }
        }

        // ── + Column Drawer (appears only on click) ──
        Rectangle {
            visible: sheetRoot.addColOpen
            Layout.fillWidth: true
            implicitHeight: addColRow.implicitHeight + 16
            radius: S.DS.rCard
            color: S.DS.washWell

            RowLayout {
                id: addColRow
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 10; rightMargin: 10 }
                spacing: 8

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 28
                    radius: S.DS.rControl
                    color: S.DS.washTray
                    TextInput {
                        anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                        verticalAlignment: TextInput.AlignVCenter
                        renderType: Text.NativeRendering
                        color: S.DS.inkMain
                        selectionColor: sheetRoot.accentSelection
                        selectedTextColor: S.DS.inkMain
                        font.family: S.DS.fontMain
                        font.pixelSize: 13
                        text: sheetRoot.newColName
                        onTextEdited: sheetRoot.newColName = text
                        Keys.onReturnPressed: event => { event.accepted = true; sheetRoot.addColumn(); }
                        Keys.onEnterPressed: event => { event.accepted = true; sheetRoot.addColumn(); }
                        Keys.onEscapePressed: event => { event.accepted = true; sheetRoot.addColOpen = false; }
                        clip: true

                        S.TText {
                            visible: parent.text.length === 0
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Column name…"
                            role: "meta"
                            size: 13
                            ink: "meta"
                        }
                    }
                }

                S.TSegmented {
                    model: ["Text", "VAT 25%", "Notes"]
                    currentIndex: sheetRoot.newColFormulaIdx
                    onActivated: idx => sheetRoot.newColFormulaIdx = idx
                }

                S.TButton {
                    compact: true
                    variant: "primary"
                    text: "Add"
                    onClicked: sheetRoot.addColumn()
                }
            }
        }

        // ── Currency Conversion Strip (visible ONLY when mixed EUR/SEK or diffs staged; editable rate) ──
        Rectangle {
            visible: sheetRoot.hasEurRows || sheetRoot.hasPendingDiffs
            Layout.fillWidth: true
            implicitHeight: currBarFlow.implicitHeight + 14
            radius: S.DS.rCard
            color: sheetRoot.hasPendingDiffs ? S.DS.washBubble : S.DS.washWell

            Flow {
                id: currBarFlow
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 10 }
                spacing: 8

                S.TText {
                    height: 28
                    verticalAlignment: Text.AlignVCenter
                    text: sheetRoot.hasPendingDiffs
                        ? `Previewing SEK conversion · 1 EUR =`
                        : `Mixed currencies · 1 EUR =`
                    role: "meta"
                    size: 13
                    tabular: true
                    ink: sheetRoot.hasPendingDiffs ? "agent" : "sec"
                }

                Rectangle {
                    visible: !sheetRoot.hasPendingDiffs
                    width: 66
                    height: 28
                    radius: S.DS.rControl
                    color: S.DS.washTray

                    TextInput {
                        anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                        verticalAlignment: TextInput.AlignVCenter
                        horizontalAlignment: TextInput.AlignRight
                        renderType: Text.NativeRendering
                        color: S.DS.inkMain
                        selectionColor: sheetRoot.accentSelection
                        selectedTextColor: S.DS.inkMain
                        font.family: S.DS.fontMain
                        font.pixelSize: 13
                        text: sheetRoot.eurToSekRate.toFixed(2)
                        onEditingFinished: {
                            const v = Number(text.replace(",", "."));
                            if (isFinite(v) && v > 0) sheetRoot.eurToSekRate = v;
                            else text = sheetRoot.eurToSekRate.toFixed(2);
                        }
                        Keys.onReturnPressed: event => {
                            event.accepted = true;
                            const v = Number(text.replace(",", "."));
                            if (isFinite(v) && v > 0) sheetRoot.eurToSekRate = v;
                            else text = sheetRoot.eurToSekRate.toFixed(2);
                            focus = false;
                        }
                        Keys.onEnterPressed: event => {
                            event.accepted = true;
                            const v = Number(text.replace(",", "."));
                            if (isFinite(v) && v > 0) sheetRoot.eurToSekRate = v;
                            else text = sheetRoot.eurToSekRate.toFixed(2);
                            focus = false;
                        }
                        Keys.onEscapePressed: event => {
                            event.accepted = true;
                            text = sheetRoot.eurToSekRate.toFixed(2);
                            focus = false;
                        }
                        clip: true
                    }
                }

                S.TText {
                    height: 28
                    verticalAlignment: Text.AlignVCenter
                    text: sheetRoot.hasPendingDiffs ? `${sheetRoot.eurToSekRate.toFixed(2)} kr` : "kr"
                    role: "meta"
                    size: 13
                    tabular: true
                    ink: "sec"
                }

                S.TButton {
                    visible: !sheetRoot.hasPendingDiffs
                    compact: true
                    variant: "primary"
                    text: "Convert EUR → SEK"
                    onClicked: sheetRoot.normalizeEurToSek()
                }

                S.TButton {
                    visible: sheetRoot.hasPendingDiffs
                    compact: true
                    variant: "primary"
                    text: "Keep all [Tab]"
                    onClicked: sheetRoot.keepAllDiffs()
                }

                S.TButton {
                    visible: sheetRoot.hasPendingDiffs
                    compact: true
                    variant: "word"
                    text: "Put back"
                    onClicked: sheetRoot.revertAllDiffs()
                }
            }
        }

        // ── Blur-Bridged Spreadsheet | Chart Body ──
        Item {
            id: studioBody
            Layout.fillWidth: true
            Layout.fillHeight: true
            layer.enabled: sheetRoot.swapBlur > 0.01
            layer.effect: MultiEffect {
                blurEnabled: sheetRoot.swapBlur > 0.01
                blur: sheetRoot.swapBlur
                blurMax: 8
            }

            // ═══════════════════════════════════════════════════════════════
            // VIEW A: NATIVE PRECISION TABLE DIRECTLY ON THE RAISED SHEET
            // ═══════════════════════════════════════════════════════════════
            Flickable {
                id: tableHorizFlick
                visible: sheetRoot.studioMode === 0
                anchors.fill: parent
                clip: true
                flickableDirection: Flickable.HorizontalFlick
                contentWidth: Math.max(width, sheetRoot.minTableWidth)
                contentHeight: height
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.horizontal: ScrollBar {
                    id: hTableBar
                    policy: ScrollBar.AsNeeded
                    active: hovered || pressed
                    background: Item {}
                    contentItem: Rectangle {
                        implicitHeight: 4
                        radius: 2
                        color: S.DS.inkMeta
                        opacity: (hTableBar.active && hTableBar.size < 1.0) ? 0.45 : 0
                        Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                    }
                }

                ColumnLayout {
                    width: tableHorizFlick.contentWidth
                    height: tableHorizFlick.height
                    spacing: 0

                    // Native Column Header Band (directly on sheet, subtle tonal rule underneath)
                    Item {
                        Layout.fillWidth: true
                        implicitHeight: 34

                        RowLayout {
                            anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                            spacing: 12

                            Repeater {
                                model: sheetRoot.columns
                                delegate: Item {
                                    id: colHdr
                                    required property string modelData
                                    required property int index
                                    readonly property bool activeSort: sheetRoot.sortCol === colHdr.index
                                    readonly property bool numericCol: sheetRoot.isColumnNumeric(colHdr.index)
                                    readonly property bool canRemoveCol: sheetRoot.columns.length > 1
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: colHdr.index === 0 ? 150 : (colHdr.index === sheetRoot.primaryNumericCol ? 130 : 88)
                                    implicitHeight: 34
                                    activeFocusOnTab: true
                                    Accessible.role: Accessible.Button
                                    Accessible.name: sheetRoot.displayColumnHeader(colHdr.index)
                                    Keys.onReturnPressed: {
                                        if (sheetRoot.sortCol === colHdr.index) sheetRoot.sortAsc = !sheetRoot.sortAsc;
                                        else { sheetRoot.sortCol = colHdr.index; sheetRoot.sortAsc = true; }
                                    }
                                    Keys.onEnterPressed: {
                                        if (sheetRoot.sortCol === colHdr.index) sheetRoot.sortAsc = !sheetRoot.sortAsc;
                                        else { sheetRoot.sortCol = colHdr.index; sheetRoot.sortAsc = true; }
                                    }
                                    Keys.onSpacePressed: {
                                        if (sheetRoot.sortCol === colHdr.index) sheetRoot.sortAsc = !sheetRoot.sortAsc;
                                        else { sheetRoot.sortCol = colHdr.index; sheetRoot.sortAsc = true; }
                                    }

                                    HoverHandler { id: colHdrHover }

                                    S.TFocusRing {
                                        shown: colHdr.activeFocus
                                        corner: S.DS.rChip
                                        outset: 0
                                    }

                                    Row {
                                        anchors {
                                            left: colHdr.numericCol ? undefined : parent.left
                                            right: colHdr.numericCol ? parent.right : undefined
                                            rightMargin: colHdr.numericCol && colDelBtn.visible ? 18 : 0
                                            verticalCenter: parent.verticalCenter
                                        }
                                        spacing: 4

                                        S.TText {
                                            text: sheetRoot.displayColumnHeader(colHdr.index)
                                            role: "meta"
                                            size: 13
                                            wght: 560
                                            ink: colHdr.activeSort || hdrMa.containsMouse || colHdrHover.hovered ? "main" : "meta"
                                            elide: Text.ElideRight
                                            width: Math.min(implicitWidth, Math.max(36, colHdr.width - (colDelBtn.visible ? 32 : 14)))
                                        }
                                        S.TText {
                                            visible: colHdr.activeSort
                                            text: sheetRoot.sortAsc ? "↑" : "↓"
                                            role: "meta"
                                            size: 13
                                            ink: "accent"
                                        }
                                    }

                                    MouseArea {
                                        id: hdrMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onPressed: S.DS.markPointer()
                                        onClicked: {
                                            if (sheetRoot.sortCol === colHdr.index) sheetRoot.sortAsc = !sheetRoot.sortAsc;
                                            else { sheetRoot.sortCol = colHdr.index; sheetRoot.sortAsc = true; }
                                        }
                                    }

                                    Item {
                                        id: colDelBtn
                                        visible: colHdr.canRemoveCol && (colHdrHover.hovered || colDelMa.containsMouse)
                                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                        width: 18
                                        height: 18
                                        z: 2

                                        S.TGlyph {
                                            anchors.centerIn: parent
                                            text: "close"
                                            size: 13
                                            ink: colDelMa.containsMouse ? "risk" : "meta"
                                        }

                                        MouseArea {
                                            id: colDelMa
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onPressed: S.DS.markPointer()
                                            onClicked: sheetRoot.deleteColumn(colHdr.index)
                                        }
                                    }
                                }
                            }

                            Item {
                                implicitWidth: 24
                                implicitHeight: 1
                            }
                        }

                        Rectangle {
                            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                            height: 2
                            radius: 1
                            color: S.DS.washSubtle
                        }
                    }

                    // Borderless Data Rows + Clean Total Row directly beneath
                    Flickable {
                        id: sheetScroll
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.topMargin: 4
                        clip: true
                        flickableDirection: Flickable.VerticalFlick
                        contentWidth: width
                        contentHeight: sheetRowsCol.implicitHeight + 12
                        boundsBehavior: Flickable.StopAtBounds
                        ScrollBar.vertical: StyledScrollBar {}
                        onMovementEnded: if (!sheetRoot.syncingView) scrollSaveTimer.restart()
                        onContentYChanged: if (!sheetRoot.syncingView && moving) scrollSaveTimer.restart()

                        ColumnLayout {
                            id: sheetRowsCol
                            width: sheetScroll.width
                            spacing: 2

                            Repeater {
                                model: sheetRoot.studioMode === 0 ? sheetRoot.displayEntries : []
                                delegate: Rectangle {
                                    id: tRow
                                    required property var modelData
                                    required property int index
                                    readonly property int origIdx: modelData.origIdx
                                    readonly property bool isSel: sheetRoot.selectedOrigRow === origIdx
                                    readonly property real rowNumVal: {
                                        const v = sheetRoot.parseValueForUnit(modelData.cells[sheetRoot.primaryNumericCol], sheetRoot.primaryUnit);
                                        return isFinite(v) ? v : 0;
                                    }
                                    readonly property real shareFrac: sheetRoot.summaryStats.absSum > 0 ? Math.min(1, Math.abs(rowNumVal) / sheetRoot.summaryStats.absSum) : 0

                                    Layout.fillWidth: true
                                    implicitHeight: Math.max(44, rowInner.implicitHeight + 16)
                                    radius: S.DS.rControl
                                    activeFocusOnTab: true
                                    Keys.onReturnPressed: sheetRoot.selectedOrigRow = tRow.origIdx
                                    Keys.onEnterPressed: sheetRoot.selectedOrigRow = tRow.origIdx
                                    Keys.onSpacePressed: sheetRoot.selectedOrigRow = tRow.origIdx
                                    Keys.onPressed: event => {
                                        if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_K) {
                                            sheetRoot.requestRowLocus(tRow.origIdx, 0, tRow, true);
                                            event.accepted = true;
                                        }
                                    }
                                    color: tRow.isSel ? S.DS.washSubtle
                                        : (tRowHover.hovered ? S.DS.washTray : "transparent")
                                    Behavior on color { ColorAnimation { duration: S.DS.dur(80) } }

                                    HoverHandler { id: tRowHover }

                                    S.TFocusRing {
                                        shown: tRow.activeFocus
                                        corner: S.DS.rControl
                                        outset: 0
                                    }

                                    RowLayout {
                                        id: rowInner
                                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 8; rightMargin: 8 }
                                        spacing: 12

                                        Repeater {
                                            model: sheetRoot.columns.length
                                            delegate: Item {
                                                id: cellBox
                                                required property int index
                                                readonly property string cellText: String(tRow.modelData.cells[cellBox.index] ?? "")
                                                readonly property var cellDiff: sheetRoot.cellDiffs[`${tRow.origIdx}:${cellBox.index}`] ?? null
                                                readonly property bool isEditing: sheetRoot.editingRow === tRow.origIdx && sheetRoot.editingCol === cellBox.index
                                                readonly property bool numericCol: sheetRoot.isColumnNumeric(cellBox.index) || /^[\s$€£¥+-]*\d/.test(cellText)
                                                readonly property bool isPrimaryAmt: cellBox.index === sheetRoot.primaryNumericCol && tRow.shareFrac > 0.01

                                                Layout.fillWidth: true
                                                Layout.preferredWidth: cellBox.index === 0 ? 150 : (cellBox.index === sheetRoot.primaryNumericCol ? 130 : 88)
                                                implicitHeight: Math.max(26, cellCol.implicitHeight + 4)

                                                Rectangle {
                                                    visible: !!cellBox.cellDiff || cellBox.isEditing
                                                    anchors { fill: parent; margins: -3 }
                                                    radius: S.DS.rChip
                                                    color: cellBox.isEditing ? S.DS.washWell : S.DS.washBubble
                                                }

                                                ColumnLayout {
                                                    id: cellCol
                                                    visible: !cellBox.isEditing
                                                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                                                    spacing: 3

                                                    S.TText {
                                                        visible: !!cellBox.cellDiff
                                                        Layout.fillWidth: true
                                                        horizontalAlignment: cellBox.numericCol ? Text.AlignRight : Text.AlignLeft
                                                        text: cellBox.cellDiff ? cellBox.cellDiff.oldVal : ""
                                                        role: "meta"
                                                        size: 13
                                                        tabular: true
                                                        ink: "meta"
                                                        font.strikeout: true
                                                        elide: Text.ElideRight
                                                    }

                                                    S.TText {
                                                        Layout.fillWidth: true
                                                        horizontalAlignment: cellBox.numericCol ? Text.AlignRight : Text.AlignLeft
                                                        text: cellBox.cellText
                                                        role: "row"
                                                        size: 14
                                                        tabular: cellBox.numericCol
                                                        wght: cellBox.index === 0 ? 540 : (cellBox.cellDiff ? 560 : 450)
                                                        ink: cellBox.cellDiff ? "agent" : (cellBox.index === 0 ? "main" : "sec")
                                                        elide: Text.ElideRight
                                                    }

                                                    // Small proportional share bar directly under primary numeric value
                                                    Item {
                                                        visible: cellBox.isPrimaryAmt && !cellBox.cellDiff
                                                        Layout.fillWidth: true
                                                        implicitHeight: 5

                                                        Rectangle {
                                                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                                            width: 56
                                                            height: 5
                                                            radius: 2.5
                                                            color: S.DS.washWell

                                                            Rectangle {
                                                                anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
                                                                width: Math.max(6, Math.round(56 * tRow.shareFrac))
                                                                radius: 2.5
                                                                color: tRow.rowNumVal < 0 ? S.DS.attention : S.DS.accent
                                                            }
                                                        }
                                                    }
                                                }

                                                TextInput {
                                                    id: cellEdit
                                                    visible: cellBox.isEditing
                                                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                                                    horizontalAlignment: cellBox.numericCol ? TextInput.AlignRight : TextInput.AlignLeft
                                                    renderType: Text.NativeRendering
                                                    color: S.DS.inkMain
                                                    selectionColor: sheetRoot.accentSelection
                                                    selectedTextColor: S.DS.inkMain
                                                    font.family: S.DS.fontMain
                                                    font.pixelSize: 13
                                                    text: cellBox.cellText
                                                    clip: true
                                                    Component.onCompleted: {
                                                        if (cellBox.isEditing) {
                                                            text = cellBox.cellText;
                                                            Qt.callLater(() => {
                                                                if (cellEdit && cellBox.isEditing) {
                                                                    cellEdit.forceActiveFocus();
                                                                    cellEdit.selectAll();
                                                                }
                                                            });
                                                        }
                                                    }
                                                    onVisibleChanged: {
                                                        if (visible) {
                                                            text = cellBox.cellText;
                                                            forceActiveFocus();
                                                            selectAll();
                                                        }
                                                    }
                                                    Keys.onReturnPressed: event => {
                                                        event.accepted = true;
                                                        sheetRoot.commitCellEdit(tRow.origIdx, cellBox.index, text);
                                                    }
                                                    Keys.onEnterPressed: event => {
                                                        event.accepted = true;
                                                        sheetRoot.commitCellEdit(tRow.origIdx, cellBox.index, text);
                                                    }
                                                    Keys.onEscapePressed: event => {
                                                        event.accepted = true;
                                                        sheetRoot.editingRow = -1;
                                                        sheetRoot.editingCol = -1;
                                                    }
                                                    Keys.onPressed: event => {
                                                        if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_K) {
                                                            sheetRoot.requestRowLocus(tRow.origIdx, cellBox.index, cellBox, true);
                                                            event.accepted = true;
                                                        }
                                                    }
                                                    onEditingFinished: if (cellBox.isEditing) sheetRoot.commitCellEdit(tRow.origIdx, cellBox.index, text)
                                                }

                                                MouseArea {
                                                    visible: !cellBox.isEditing
                                                    anchors.fill: parent
                                                    cursorShape: Qt.PointingHandCursor
                                                    onPressed: S.DS.markPointer()
                                                    onClicked: {
                                                        sheetRoot.selectedOrigRow = tRow.origIdx;
                                                        if (sheetRoot.model && typeof sheetRoot.model.setLocus === "function") {
                                                            sheetRoot.model.setLocus({
                                                                kind: "table",
                                                                id: `${tRow.origIdx}:${cellBox.index}`,
                                                                label: `${sheetRoot.view?.title || "Table"} · ${sheetRoot.columns[cellBox.index] || "Col"}`,
                                                                path: "",
                                                                meta: { row: tRow.origIdx, col: cellBox.index, value: cellBox.cellText }
                                                            });
                                                        }
                                                    }
                                                    onDoubleClicked: {
                                                        sheetRoot.selectedOrigRow = tRow.origIdx;
                                                        sheetRoot.editingRow = tRow.origIdx;
                                                        sheetRoot.editingCol = cellBox.index;
                                                    }
                                                }
                                            }
                                        }

                                        Item {
                                            implicitWidth: 24
                                            implicitHeight: 24

                                            S.TButton {
                                                visible: tRowHover.hovered || tRow.isSel
                                                anchors.centerIn: parent
                                                compact: true
                                                variant: "word"
                                                icon: "close"
                                                tooltip: "Remove row"
                                                onClicked: sheetRoot.deleteRow(tRow.origIdx)
                                            }
                                        }
                                    }
                                }
                            }

                            // Subtle rule above Total row (native table grammar directly on sheet)
                            Rectangle {
                                visible: sheetRoot.displayEntries.length > 0
                                Layout.fillWidth: true
                                Layout.topMargin: 4
                                implicitHeight: 2
                                radius: 1
                                color: S.DS.washSubtle
                            }

                            // Integrated Total Row directly on sheet (click to change Total / Average / Range / Rows)
                            Rectangle {
                                visible: sheetRoot.displayEntries.length > 0
                                Layout.fillWidth: true
                                implicitHeight: 40
                                radius: S.DS.rControl
                                color: totalRowMa.containsMouse ? S.DS.washSubtle : "transparent"
                                Behavior on color { ColorAnimation { duration: S.DS.dur(80) } }

                                RowLayout {
                                    anchors { fill: parent; leftMargin: 8; rightMargin: 40 }
                                    spacing: 12

                                    S.TText {
                                        text: `${sheetRoot.summaryModeTitle} · ${sheetRoot.displayEntries.length} row${sheetRoot.displayEntries.length === 1 ? "" : "s"}`
                                        role: "row"
                                        size: 13
                                        wght: 560
                                        ink: "sec"
                                    }

                                    Item { Layout.fillWidth: true }

                                    S.TText {
                                        text: sheetRoot.summaryModeValue
                                        role: "row"
                                        size: 14
                                        wght: 620
                                        tabular: true
                                        ink: "main"
                                    }
                                }

                                MouseArea {
                                    id: totalRowMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onPressed: S.DS.markPointer()
                                    onClicked: sheetRoot.summaryMode = (sheetRoot.summaryMode + 1) % 4
                                }
                            }

                            // Inline + Add row affordance + calm dimmed helper copy
                            RowLayout {
                                visible: sheetRoot.displayEntries.length > 0
                                Layout.fillWidth: true
                                Layout.maximumWidth: Math.max(240, tableHorizFlick.width - 16)
                                Layout.topMargin: 4
                                spacing: 8

                                S.TButton {
                                    objectName: "sheetAddRowBtn"
                                    compact: true
                                    variant: "word"
                                    icon: "add"
                                    text: "Add row"
                                    onClicked: sheetRoot.addRow()
                                }

                                S.TText {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    horizontalAlignment: Text.AlignRight
                                    text: "Double-click cell to edit · click Total to cycle"
                                    role: "meta"
                                    size: 13
                                    ink: "sec"
                                    elide: Text.ElideRight
                                }
                            }

                            ColumnLayout {
                                visible: sheetRoot.displayEntries.length === 0
                                Layout.fillWidth: true
                                Layout.topMargin: 28
                                spacing: 10

                                S.TText {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: sheetRoot.rows.length === 0 ? "This table has no rows yet." : "No rows match your search."
                                    role: "meta"
                                    size: 13
                                    ink: "sec"
                                }

                                S.TButton {
                                    objectName: "sheetAddFirstRowBtn"
                                    visible: sheetRoot.rows.length === 0 && sheetRoot.columns.length > 0
                                    Layout.alignment: Qt.AlignHCenter
                                    compact: true
                                    variant: "subtle"
                                    icon: "add"
                                    text: "Add first row"
                                    onClicked: sheetRoot.addRow()
                                }

                                S.TButton {
                                    visible: sheetRoot.rows.length > 0 && (sheetRoot.searchQuery.length > 0 || sheetRoot.quickFilter !== "all")
                                    Layout.alignment: Qt.AlignHCenter
                                    compact: true
                                    variant: "word"
                                    text: "Clear search"
                                    onClicked: {
                                        sheetRoot.searchQuery = "";
                                        sheetRoot.quickFilter = "all";
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ═══════════════════════════════════════════════════════════════
            // VIEW B: CHART VIEW (Horizontal Bar & Share %)
            // ═══════════════════════════════════════════════════════════════
            ColumnLayout {
                visible: sheetRoot.studioMode === 1
                anchors.fill: parent
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    S.TSegmented {
                        model: ["Horizontal Bar", "Share %"]
                        currentIndex: sheetRoot.chartType
                        onActivated: idx => sheetRoot.chartType = idx
                    }
                    Item { Layout.fillWidth: true }
                    S.TText {
                        text: sheetRoot.formatPrimaryValue(sheetRoot.summaryStats.sum)
                        role: "row"
                        size: 14
                        tabular: true
                        wght: 580
                        ink: "accent"
                    }
                }

                Flickable {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    contentWidth: width
                    contentHeight: chartCol.implicitHeight + 12
                    boundsBehavior: Flickable.StopAtBounds
                    ScrollBar.vertical: StyledScrollBar {}

                    ColumnLayout {
                        id: chartCol
                        width: parent.width
                        spacing: 10

                        Repeater {
                            model: sheetRoot.studioMode === 1 ? sheetRoot.displayEntries : []
                            delegate: ColumnLayout {
                                id: chartRow
                                required property var modelData
                                required property int index
                                readonly property real val: {
                                    const v = sheetRoot.parseValueForUnit(modelData.cells[sheetRoot.primaryNumericCol], sheetRoot.primaryUnit);
                                    return isFinite(v) ? v : 0;
                                }
                                readonly property bool isNeg: val < 0
                                readonly property bool signedAxis: sheetRoot.chartType === 0 && sheetRoot.summaryStats.hasNegative
                                readonly property real minBound: Math.min(0, sheetRoot.summaryStats.min)
                                readonly property real maxBound: Math.max(0, sheetRoot.summaryStats.max)
                                readonly property real span: Math.max(1e-6, maxBound - minBound)
                                readonly property real zeroFrac: signedAxis ? (Math.abs(minBound) / span) : 0
                                readonly property real maxVal: Math.max(1e-6, sheetRoot.summaryStats.max)
                                readonly property real absTotal: Math.max(1e-6, sheetRoot.summaryStats.absSum)
                                readonly property real ratio: sheetRoot.chartType === 0
                                    ? (signedAxis ? (Math.abs(val) / span) : (val > 0 ? Math.min(1, val / maxVal) : 0))
                                    : (Math.abs(val) / absTotal)
                                readonly property real pct: (Math.abs(val) / absTotal) * 100

                                Layout.fillWidth: true
                                spacing: 4

                                RowLayout {
                                    Layout.fillWidth: true
                                    S.TText {
                                        Layout.fillWidth: true
                                        text: String(chartRow.modelData.cells[0] ?? `Row ${chartRow.index + 1}`)
                                        role: "row"
                                        size: 13
                                        wght: 520
                                        ink: "main"
                                        elide: Text.ElideRight
                                    }
                                    S.TText {
                                        text: sheetRoot.chartType === 1
                                            ? `${chartRow.isNeg ? "-" : ""}${chartRow.pct.toFixed(1)}% · ${sheetRoot.formatPrimaryValue(chartRow.val)}`
                                            : sheetRoot.formatPrimaryValue(chartRow.val)
                                        role: "meta"
                                        size: 13
                                        tabular: true
                                        ink: chartRow.isNeg ? "risk" : "sec"
                                    }
                                }

                                Item {
                                    id: barTrack
                                    Layout.fillWidth: true
                                    implicitHeight: 16
                                    readonly property real zeroX: Math.round(width * chartRow.zeroFrac)
                                    readonly property real barW: chartRow.val === 0
                                        ? 0
                                        : Math.max(4, Math.round(width * chartRow.ratio))

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: S.DS.rChip
                                        color: S.DS.washWell
                                    }
                                    Rectangle {
                                        visible: barTrack.barW > 0
                                        x: chartRow.signedAxis
                                            ? (chartRow.isNeg ? Math.max(0, barTrack.zeroX - barTrack.barW) : barTrack.zeroX)
                                            : 0
                                        anchors { top: parent.top; bottom: parent.bottom }
                                        width: chartRow.signedAxis
                                            ? (chartRow.isNeg
                                                ? Math.min(barTrack.barW, barTrack.zeroX)
                                                : Math.min(barTrack.barW, Math.max(0, barTrack.width - barTrack.zeroX)))
                                            : Math.min(barTrack.barW, barTrack.width)
                                        radius: S.DS.rChip
                                        color: chartRow.isNeg ? S.DS.attention : S.DS.accent
                                        Behavior on width {
                                            NumberAnimation {
                                                duration: S.DS.dur(180)
                                                easing.type: Easing.BezierSpline
                                                easing.bezierCurve: S.DS.easeArrive
                                            }
                                        }
                                    }
                                    // Zero-baseline reference tick when negative values are present
                                    Rectangle {
                                        visible: chartRow.signedAxis
                                        x: Math.max(0, Math.min(parent.width - 1, barTrack.zeroX))
                                        anchors { top: parent.top; bottom: parent.bottom }
                                        width: 1
                                        color: S.DS.inkMeta
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ── Quiet Source Line + Copy table / Export ──
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            S.TText {
                Layout.fillWidth: true
                text: {
                    if (sheetRoot.activeRowProof && sheetRoot.activeRowProof.path && sheetRoot.activeRowProof.path.length > 0) {
                        return `Source: ${sheetRoot.activeRowProof.source || sheetRoot.activeRowProof.label}`;
                    }
                    const countLbl = sheetRoot.footerEntityLabel(sheetRoot.displayEntries.length);
                    return sheetRoot.summaryStats.numericCount > 0
                        ? `${countLbl} · Total ${sheetRoot.formatPrimaryValue(sheetRoot.summaryStats.sum)}`
                        : countLbl;
                }
                role: "meta"
                size: 13
                tabular: true
                ink: "meta"
                elide: Text.ElideRight
            }

            S.TButton {
                id: sheetAskBtn
                visible: sheetRoot.rows.length > 0
                compact: true
                variant: "word"
                text: "Ask"
                tooltip: "Ask about this selection (Ctrl+K)"
                onClicked: sheetRoot.requestRowLocus(sheetRoot.selectedOrigRow, 0, sheetAskBtn, false)
            }

            S.TButton {
                visible: !!(sheetRoot.activeRowProof?.path && sheetRoot.activeRowProof.path.length > 0)
                compact: true
                variant: "word"
                text: "View file →"
                onClicked: sheetRoot.openSourceProof()
            }

            S.TButton {
                compact: true
                variant: "word"
                text: sheetRoot.copiedCsv ? "Copied table" : "Copy table"
                onClicked: {
                    Quickshell.clipboardText = sheetRoot.buildCsvText();
                    sheetRoot.copiedCsv = true;
                    csvCopiedReset.restart();
                }
            }

            S.TButton {
                compact: true
                variant: "word"
                icon: "download"
                text: "Export CSV"
                tooltip: "Save as CSV"
                onClicked: sheetRoot.exportCsvFile()
            }

            S.TButton {
                objectName: "sheetExportXlsxBtn"
                compact: true
                variant: "word"
                icon: "table_view"
                enabled: !sheetRoot.exportingXlsx && sheetRoot.columns.length > 0
                text: sheetRoot.exportingXlsx ? "Exporting…" : "Export XLSX"
                tooltip: "Save as Excel workbook (.xlsx)"
                onClicked: sheetRoot.exportXlsxFile()
            }
        }
    }
}
