import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.modules.common.widgets
import qs.modules.stratum as S
import "../../Markdown.js" as Md
import "../.." as ClaudeRoot

// Document, image, table, archive, media, and text preview stage inside TDockedStage.
// Binds reactively to store.activePeek while keeping direct objectHandle fallbacks.
Item {
    id: root

    property var store: null
    property var objectHandle: null
    property string title: ""
    property string factsLine: ""
    property string previewHeading: ""
    property string previewText: ""
    property string content: ""
    property string kind: ""
    property var previewLines: []
    property url imageSource: ""
    property bool monospace: false
    property string openAppLabel: "Open in app"
    property bool _copied: false
    property string _lastPreviewKey: ""
    property bool _previewSyncQueued: false

    Timer {
        id: copyResetTimer
        interval: 1500
        repeat: false
        onTriggered: root._copied = false
    }

    readonly property string copyableText: {
        if (root.resolvedTextHead.length > 0)
            return root.resolvedTextHead;
        if (Array.isArray(root.resolvedLines) && root.resolvedLines.length > 0)
            return root.resolvedLines.join("\n");
        return "";
    }

    readonly property string localMarkdownPath: {
        if (!root.isSafeFileUri(root.resolvedUri))
            return "";
        let decoded = root.resolvedUri;
        try { decoded = decodeURIComponent(root.resolvedUri); } catch (e) {}
        const path = decoded.slice("file://".length);
        return /\.(md|markdown|txt)$/i.test(path) ? path : "";
    }

    readonly property string localSheetPath: {
        if (!root.isSafeFileUri(root.resolvedUri))
            return "";
        let decoded = root.resolvedUri;
        try { decoded = decodeURIComponent(root.resolvedUri); } catch (e) {}
        const path = decoded.slice("file://".length);
        return /\.(csv|tsv|xlsx?|ods)$/i.test(path) ? path : "";
    }

    readonly property string localMediaPath: {
        if (!root.isSafeFileUri(root.resolvedUri))
            return "";
        let decoded = root.resolvedUri;
        try { decoded = decodeURIComponent(root.resolvedUri); } catch (e) {}
        const path = decoded.slice("file://".length);
        if (/\.(pdf|png|jpe?g|webp|gif|bmp|avif)$/i.test(path))
            return path;
        if (root.resolvedKind === "pdf" || root.resolvedKind === "image")
            return path;
        return "";
    }

    readonly property string studioTargetPath: root.localSheetPath.length > 0 ? root.localSheetPath : root.localMediaPath
    readonly property string studioActionLabel: root.localSheetPath.length > 0 ? "Open in Sheet" : "Open in Studio"
    readonly property string studioActionIcon: root.localSheetPath.length > 0 ? "table_chart" : "open_in_new"

    signal openInAppRequested(var objectHandle)
    signal closeRequested()
    signal pageRequested(int page)

    readonly property var peek: (root.store && root.store.activePeek && typeof root.store.activePeek === "object")
        ? root.store.activePeek
        : null
    readonly property var h: (root.objectHandle && typeof root.objectHandle === "object") ? root.objectHandle : ({})
    readonly property var resolvedFactsObj: (peek && peek.facts && typeof peek.facts === "object")
        ? peek.facts
        : ((h.facts && typeof h.facts === "object") ? h.facts : ({}))

    readonly property string resolvedKind: {
        if (peek && peek.kind && String(peek.kind).length > 0) return String(peek.kind);
        if (root.kind.length > 0) return root.kind;
        return String(h.kind ?? "");
    }
    readonly property string resolvedTitle: {
        if (root.title.length > 0) return root.title;
        if (h.display_name || h.title) return String(h.display_name ?? h.title);
        if (peek && peek.uri) {
            const raw = String(peek.uri).replace(/^file:\/\//, "");
            const parts = raw.split("/");
            let base = parts[parts.length - 1];
            if (base && base.length > 0) {
                try { base = decodeURIComponent(base); } catch (e) {}
                return base;
            }
        }
        return "Preview";
    }

    readonly property string resolvedErrorCode: peek ? String(peek.errorCode ?? "") : ""
    readonly property string resolvedErrorMessage: {
        if (peek && peek.errorMessage && String(peek.errorMessage).length > 0)
            return String(peek.errorMessage);
        const code = root.resolvedErrorCode;
        if (code === "encrypted") return "This file is password-protected.";
        if (code === "changed_on_disk") return "This file changed on disk. Open preview again to refresh.";
        if (code === "symlink_blocked") return "Preview cannot open linked files outside this folder.";
        if (code === "too_large") return "This file is too large to preview here.";
        if (code === "timeout") return "Preview took too long to prepare.";
        if (code === "oom") return "This file needs too much memory to preview.";
        if (code === "corrupt") return "This file appears damaged and cannot be previewed.";
        if (code === "unsupported") return "Preview is not available for this file type.";
        if (code.length > 0) return "Preview is not available right now.";
        return "";
    }
    readonly property bool hasError: root.resolvedErrorCode.length > 0 || root.resolvedErrorMessage.length > 0

    readonly property string resolvedPreviewUrl: {
        if (peek && peek.previewPath && String(peek.previewPath).trim().length > 0)
            return root.safePreviewFileUrl(peek.previewPath);
        const s = String(root.imageSource ?? "").trim();
        return s.length > 0 ? root.safePreviewFileUrl(s) : "";
    }

    readonly property int resolvedPages: {
        if (peek && peek.pages !== undefined) return Math.max(0, Number(peek.pages));
        if (h.pages !== undefined) return Math.max(0, Number(h.pages));
        return 0;
    }
    readonly property int resolvedPage: peek && peek.page !== undefined ? Math.max(0, Number(peek.page)) : 0
    readonly property string resolvedRev: peek && peek.rev !== undefined ? String(peek.rev) : String(h.rev ?? "")

    readonly property string resolvedTextHead: {
        if (root.previewText.length > 0) return root.previewText;
        if (root.content.length > 0) return root.content;
        if (peek && peek.textHead && String(peek.textHead).length > 0) return String(peek.textHead);
        if (h && h.previewText && String(h.previewText).length > 0) return String(h.previewText);
        if (h && h.content && String(h.content).length > 0) return String(h.content);
        return "";
    }

    readonly property var resolvedTable: (peek && peek.table && typeof peek.table === "object")
        ? peek.table
        : ((h.table && typeof h.table === "object") ? h.table : null)

    readonly property var resolvedEntries: (peek && Array.isArray(peek.entries))
        ? peek.entries
        : (Array.isArray(h.entries) ? h.entries : [])

    readonly property int unsafeArchiveCount: {
        let count = 0;
        const list = root.resolvedEntries;
        for (let i = 0; i < list.length; i++) {
            const ent = list[i];
            if (ent && (ent.unsafe_path === true || ent.unsafePath === true))
                count++;
        }
        return count;
    }
    readonly property bool hasUnsafeArchiveEntry: root.unsafeArchiveCount > 0

    readonly property var resolvedLines: {
        let raw = root.previewLines;
        if (typeof raw === "string" && raw.length > 0) {
            try { raw = JSON.parse(raw); } catch (e) { raw = []; }
        }
        if (Array.isArray(raw) && raw.length > 0) return raw;
        if (h.previewLines && Array.isArray(h.previewLines)) return h.previewLines;
        return [];
    }

    readonly property string resolvedUri: {
        const raw = (peek && peek.uri && String(peek.uri).trim().length > 0)
            ? String(peek.uri).trim()
            : ((h && h.uri && String(h.uri).trim().length > 0) ? String(h.uri).trim() : "");
        return root.sanitizeDisplayUri(raw);
    }

    readonly property bool showImage: !root.hasError && root.resolvedPreviewUrl.length > 0
    readonly property bool showTable: !root.hasError && !root.showImage && root.resolvedTable !== null
    readonly property bool showArchive: !root.hasError && !root.showImage && !root.showTable && root.resolvedEntries.length > 0
    readonly property bool showTextOrEmpty: !root.hasError && !root.showImage && !root.showTable && !root.showArchive
    readonly property bool isMarkdownPreview: !root.monospace && root.resolvedKind === "markdown" && root.resolvedTextHead.length > 0
    readonly property bool isCodePreview: !root.isMarkdownPreview
        && root.resolvedTextHead.length > 0
        && (root.resolvedKind === "code" || root.resolvedKind === "json")
    readonly property string resolvedCodeLang: {
        if (root.resolvedKind === "json")
            return "json";
        const src = (root.resolvedUri.length > 0 ? root.resolvedUri : root.resolvedTitle).toLowerCase();
        const m = src.match(/\.([a-z0-9_+-]+)(?:[?#].*)?$/);
        const ext = m ? m[1] : "";
        const map = {
            "js": "javascript", "mjs": "javascript", "cjs": "javascript",
            "ts": "typescript", "tsx": "tsx", "jsx": "jsx",
            "py": "python", "rs": "rust", "go": "go", "sh": "bash", "bash": "bash", "zsh": "bash",
            "qml": "qml", "cpp": "cpp", "cc": "cpp", "cxx": "cpp", "c": "c", "h": "c", "hpp": "cpp",
            "json": "json", "yaml": "yaml", "yml": "yaml", "toml": "toml", "xml": "xml",
            "html": "html", "htm": "html", "css": "css", "scss": "scss", "sql": "sql",
            "java": "java", "kt": "kotlin", "rb": "ruby", "php": "php", "lua": "lua",
            "dockerfile": "dockerfile", "ini": "ini", "conf": "ini"
        };
        return ext.length > 0 ? (map[ext] || ext) : "";
    }
    readonly property var mdTokens: ({
        text: S.DS.inkSec.toString(),
        strong: S.DS.inkMain.toString(),
        dim: S.DS.inkMeta.toString(),
        link: S.DS.accent.toString(),
        code: S.DS.inkMain.toString(),
        codeBg: S.DS.washWell.toString(),
        rule: S.DS.washSubtle.toString(),
        mono: S.DS.fontCode,
        codeSize: Math.max(13, Math.round(13 * S.DS.fontScale)),
        lh: 148,
        gap: 10,
        itemGap: 4,
        h1: 20,
        h2: 17,
        h3: 15
    })
    readonly property var markdownSegments: root.isMarkdownPreview ? Md.splitMarkdownBlocks(root.resolvedTextHead) : []

    function _slugifyHeading(rawHeading) {
        return String(rawHeading ?? "")
            .replace(/[`*_~[\]()]/g, "")
            .trim()
            .toLowerCase()
            .replace(/[^\w\s-]/g, "")
            .replace(/\s+/g, "-")
            .replace(/-+/g, "-")
            .replace(/^-+|-+$/g, "");
    }

    function _scrollToAnchor(rawSlug) {
        let target = String(rawSlug ?? "").trim();
        try { target = decodeURIComponent(target); } catch (e) {}
        target = root._slugifyHeading(target);
        if (target.length === 0)
            return false;
        const segs = root.markdownSegments;
        for (let i = 0; i < segs.length; i++) {
            const seg = segs[i];
            if (!seg || seg.kind === "code" || seg.kind === "table")
                continue;
            const lines = String(seg.content ?? "").split("\n");
            for (let li = 0; li < lines.length; li++) {
                const m = lines[li].match(/^#{1,6}\s+(.+?)\s*#*$/);
                if (!m) continue;
                if (root._slugifyHeading(m[1]) === target) {
                    const item = (i < mdRep.count) ? mdRep.itemAt(i) : null;
                    if (item) {
                        const frac = lines.length > 1 ? (li / lines.length) : 0;
                        const yPos = mdCol.y + item.y + Math.round(item.height * frac);
                        const maxY = Math.max(0, docFlick.contentHeight - docFlick.height);
                        docFlick.contentY = Math.max(0, Math.min(maxY, yPos));
                        return true;
                    }
                }
            }
        }
        return false;
    }

    function _resolveRelativePath(relRaw) {
        let rel = String(relRaw ?? "").trim();
        if (rel.length === 0 || rel.indexOf("\0") >= 0 || rel.indexOf("\\") >= 0)
            return "";
        try { rel = decodeURIComponent(rel); } catch (e) {}
        let baseDir = "";
        if (root.isSafeFileUri(root.resolvedUri)) {
            let decodedBase = root.resolvedUri;
            try { decodedBase = decodeURIComponent(root.resolvedUri); } catch (e) {}
            const basePath = decodedBase.slice("file://".length);
            const slash = basePath.lastIndexOf("/");
            baseDir = slash >= 0 ? basePath.slice(0, slash) : "";
        }
        let combined = "";
        if (rel.startsWith("file:///")) {
            combined = rel.slice("file://".length);
        } else if (rel.startsWith("/")) {
            combined = rel;
        } else if (baseDir.length > 0) {
            combined = baseDir + "/" + rel;
        } else {
            return "";
        }
        const rawParts = combined.split("/");
        const norm = [];
        for (let i = 0; i < rawParts.length; i++) {
            const part = rawParts[i];
            if (part.length === 0 || part === ".") continue;
            if (part === "..") {
                if (norm.length > 0) norm.pop();
            } else {
                norm.push(part);
            }
        }
        return norm.length > 0 ? ("/" + norm.join("/")) : "";
    }

    function _openSafeExternalUrl(url) {
        const raw = String(url ?? "").trim();
        if (raw.length === 0)
            return;
        if (raw.startsWith("#")) {
            root._scrollToAnchor(raw.slice(1));
            return;
        }
        if (/^(https?|mailto):/i.test(raw)) {
            Qt.openUrlExternally(raw);
            return;
        }
        if (/^(javascript|data|vbscript):/i.test(raw))
            return;
        let pathPart = raw;
        let lineNum = 0;
        const hashIdx = raw.indexOf("#");
        if (hashIdx >= 0) {
            pathPart = raw.slice(0, hashIdx);
            const frag = raw.slice(hashIdx + 1);
            const lineM = frag.match(/^L(\d+)/i);
            if (lineM)
                lineNum = Math.max(0, Number(lineM[1]));
        }
        const resolvedPath = root._resolveRelativePath(pathPart);
        if (resolvedPath.length > 0 && root.store && typeof root.store.openPanelDocument === "function") {
            const baseName = resolvedPath.split("/").filter(Boolean).pop() || "Document";
            root.store.openPanelDocument(resolvedPath, baseName, lineNum, true);
        }
    }

    function _toList(v) {
        if (!v) return [];
        if (Array.isArray(v)) return v;
        if (typeof v.length === "number") {
            const out = [];
            for (let i = 0; i < v.length; i++) out.push(v[i]);
            return out;
        }
        return [];
    }

    function _computeMdTableColWidths(headers, rows, availW) {
        const cols = root._toList(headers);
        const body = root._toList(rows);
        const n = cols.length;
        if (n === 0) return [];
        const scale = Math.max(1.0, S.DS.fontScale);
        const prefs = [];
        let prefSum = 0;
        for (let c = 0; c < n; c++) {
            const hStr = String(cols[c] ?? "").replace(/[`*_~]/g, "");
            let maxWord = 4;
            let maxLen = Math.min(28, hStr.length);
            const hWords = hStr.split(/\s+/);
            for (let w = 0; w < hWords.length; w++) {
                if (hWords[w].length > maxWord) maxWord = Math.min(24, hWords[w].length);
            }
            const sampleN = Math.min(body.length, 32);
            for (let r = 0; r < sampleN; r++) {
                const cell = String((body[r] && body[r][c]) ?? "").replace(/[`*_~]/g, "");
                if (cell.length > maxLen) maxLen = Math.min(32, cell.length);
                const cWords = cell.split(/\s+/);
                for (let w = 0; w < cWords.length; w++) {
                    if (cWords[w].length > maxWord) maxWord = Math.min(24, cWords[w].length);
                }
            }
            const minW = Math.max(84, Math.ceil(maxWord * 8.6 * scale) + 20);
            const prefW = Math.max(minW, Math.min(240, Math.ceil(maxLen * 7.8 * scale) + 22));
            prefs.push(prefW);
            prefSum += prefW;
        }
        const padTotal = 20 + Math.max(0, n - 1) * 12;
        const innerAvail = Math.max(160, Number(availW || 320) - padTotal);
        if (prefSum < innerAvail && prefSum > 0) {
            const extra = innerAvail - prefSum;
            for (let c = 0; c < n; c++)
                prefs[c] = Math.round(prefs[c] + extra * (prefs[c] / prefSum));
        }
        return prefs;
    }

    readonly property var tableColDefs: {
        if (!root.resolvedTable)
            return [];
        const rawCols = Array.isArray(root.resolvedTable.columns) ? root.resolvedTable.columns : [];
        const rows = Array.isArray(root.resolvedTable.rows) ? root.resolvedTable.rows : [];
        let total = rawCols.length;
        if (total === 0 && rows.length > 0 && Array.isArray(rows[0]))
            total = rows[0].length;
        const vis = Math.min(5, total);
        const defs = [];
        let weightSum = 0;
        const numRe = /^[$€£₹¥+-]?\s*\d[\d,\s]*(?:\.\d+)?%?$/;
        for (let c = 0; c < vis; c++) {
            const label = c < rawCols.length ? String(rawCols[c] ?? "") : ("Col " + (c + 1));
            let maxLen = Math.max(4, Math.min(20, label.length));
            let sawNonEmpty = false;
            let allNumeric = true;
            const sampleN = Math.min(rows.length, 16);
            for (let r = 0; r < sampleN; r++) {
                const row = rows[r];
                const cell = Array.isArray(row) ? String(row[c] ?? "").trim() : (c === 0 ? String(row ?? "").trim() : "");
                if (cell.length > 0) {
                    sawNonEmpty = true;
                    if (!numRe.test(cell))
                        allNumeric = false;
                    if (cell.length > maxLen)
                        maxLen = Math.min(26, cell.length);
                }
            }
            const weight = Math.max(8, Math.min(24, Math.round(maxLen * 1.15)));
            weightSum += weight;
            defs.push({
                label: label,
                weight: weight,
                align: (sawNonEmpty && allNumeric) ? "right" : "left"
            });
        }
        for (let i = 0; i < defs.length; i++)
            defs[i].fraction = weightSum > 0 ? (defs[i].weight / weightSum) : (1.0 / Math.max(1, defs.length));
        return defs;
    }

    readonly property int tableColCount: tableColDefs.length
    readonly property int tableHiddenColCount: {
        if (!root.resolvedTable)
            return 0;
        const rawCols = Array.isArray(root.resolvedTable.columns) ? root.resolvedTable.columns : [];
        const rows = Array.isArray(root.resolvedTable.rows) ? root.resolvedTable.rows : [];
        const total = rawCols.length > 0 ? rawCols.length : ((rows.length > 0 && Array.isArray(rows[0])) ? rows[0].length : 0);
        return Math.max(0, total - 5);
    }

    function tableColLabel(idx) {
        return (idx >= 0 && idx < root.tableColDefs.length) ? String(root.tableColDefs[idx].label ?? "") : "";
    }

    function tableColAlign(idx) {
        return (idx >= 0 && idx < root.tableColDefs.length && root.tableColDefs[idx].align === "right")
            ? Text.AlignRight
            : Text.AlignLeft;
    }

    function tableColPrefW(idx, totalW) {
        if (idx < 0 || idx >= root.tableColDefs.length)
            return 0;
        const colsArea = Math.max(80, totalW - 22 - root.tableColCount * 8);
        return Math.max(24, Math.floor(colsArea * Number(root.tableColDefs[idx].fraction ?? 0.2)));
    }

    function isSafeHttpUri(uriStr) {
        const raw = String(uriStr ?? "").trim();
        if (raw.length === 0 || raw.indexOf("\0") >= 0 || /[\s\r\n]/.test(raw))
            return false;
        return /^https:\/\/[^\/\s?#]+(?:[\/?#].*)?$/i.test(raw);
    }

    function isSafeFileUri(uriStr) {
        const raw = String(uriStr ?? "").trim();
        if (!raw.startsWith("file:///"))
            return false;
        let decoded = raw;
        try { decoded = decodeURIComponent(raw); } catch (e) { return false; }
        if (decoded.indexOf("\0") >= 0 || decoded.indexOf("\\") >= 0)
            return false;
        const pathPart = decoded.slice("file://".length);
        const segs = pathPart.split("/");
        for (let i = 0; i < segs.length; i++) {
            if (segs[i] === "..")
                return false;
        }
        return pathPart.length > 1;
    }

    function safePreviewFileUrl(rawPathOrUri) {
        const raw = String(rawPathOrUri ?? "").trim();
        if (raw.length === 0 || raw.indexOf("\0") >= 0 || raw.indexOf("\\") >= 0)
            return "";
        if (/^(javascript|data|vbscript|http|https):/i.test(raw))
            return "";
        let candidate = "";
        if (raw.startsWith("file://")) {
            candidate = raw;
        } else if (raw.startsWith("/")) {
            candidate = "file://" + raw.split("/").map(encodeURIComponent).join("/");
        } else {
            return "";
        }
        return root.isSafeFileUri(candidate) ? candidate : "";
    }

    function sanitizeDisplayUri(rawUri) {
        const raw = String(rawUri ?? "").trim();
        if (raw.length === 0 || raw.indexOf("\0") >= 0 || /[\r\n]/.test(raw))
            return "";
        if (/^(javascript|data|vbscript):/i.test(raw))
            return "";
        if (raw.startsWith("file://"))
            return root.isSafeFileUri(raw) ? raw : "";
        if (raw.startsWith("/")) {
            const encoded = "file://" + raw.split("/").map(encodeURIComponent).join("/");
            return root.isSafeFileUri(encoded) ? encoded : "";
        }
        if (/^[a-zA-Z][a-zA-Z0-9+.-]*:/.test(raw))
            return raw;
        return "";
    }

    readonly property string resolvedFacts: {
        if (root.factsLine.length > 0) return root.factsLine;
        if (h.factsLine || h.beside) return String(h.factsLine ?? h.beside);
        const parts = [];
        const f = root.resolvedFactsObj;
        if (root.resolvedKind === "pdf" && root.resolvedPages > 0)
            parts.push(root.resolvedPages === 1 ? "1 page" : (root.resolvedPages + " pages"));
        else if (h.pages && Number(h.pages) > 0)
            parts.push(h.pages + " pages");
        if (Array.isArray(f.dims) && f.dims.length >= 2 && Number(f.dims[0]) > 0 && Number(f.dims[1]) > 0)
            parts.push(Math.round(Number(f.dims[0])) + " × " + Math.round(Number(f.dims[1])));
        if (f.duration_ms !== undefined && f.duration_ms !== null && Number(f.duration_ms) > 0)
            parts.push(root.formatDuration(Number(f.duration_ms)));
        if (root.showArchive) {
            const totalItems = Number(f.total_entries ?? root.resolvedEntries.length);
            parts.push(totalItems === 1 ? "1 item" : (totalItems + " items"));
        }
        const sz = Number(f.size_bytes ?? h.size_bytes ?? 0);
        if (Number.isFinite(sz) && sz > 0)
            parts.push(root.formatBytes(sz));
        return parts.join(" · ");
    }

    implicitWidth: parent ? parent.width : 360
    implicitHeight: parent ? parent.height : 520

    ListModel { id: lineModel }
    ListModel { id: tableRowModel }
    ListModel { id: archiveModel }

    function formatBytes(bytes) {
        const n = Number(bytes);
        if (!Number.isFinite(n) || n <= 0) return "";
        if (n < 1024) return Math.round(n) + " B";
        const kb = n / 1024;
        if (kb < 1024) return Math.round(kb) + " KB";
        const mb = kb / 1024;
        if (mb < 1024) return mb.toFixed(1) + " MB";
        return (mb / 1024).toFixed(1) + " GB";
    }

    function formatDuration(ms) {
        const totalSec = Math.max(0, Math.round(Number(ms) / 1000));
        const hrs = Math.floor(totalSec / 3600);
        const mins = Math.floor((totalSec % 3600) / 60);
        const secs = totalSec % 60;
        const pad = v => (v < 10 ? "0" + v : String(v));
        return hrs > 0 ? (hrs + ":" + pad(mins) + ":" + pad(secs)) : (mins + ":" + pad(secs));
    }

    function requestPageDelta(delta) {
        const next = Math.max(0, Math.min(root.resolvedPage + delta, Math.max(1, root.resolvedPages) - 1));
        if (root.store && typeof root.store.peekChangePage === "function")
            root.store.peekChangePage(delta);
        root.pageRequested(next);
    }

    function syncLines() {
        const src = Array.isArray(root.resolvedLines) ? root.resolvedLines : [];
        for (let i = 0; i < src.length; i++) {
            const lineText = String(src[i] ?? "");
            if (i < lineModel.count) {
                if (lineModel.get(i).textVal !== lineText) lineModel.setProperty(i, "textVal", lineText);
            } else {
                lineModel.append({ textVal: lineText });
            }
        }
        while (lineModel.count > src.length) lineModel.remove(lineModel.count - 1, 1);
    }

    function syncTable() {
        const rows = (root.resolvedTable && Array.isArray(root.resolvedTable.rows)) ? root.resolvedTable.rows : [];
        const limit = Math.min(rows.length, 50);
        for (let i = 0; i < limit; i++) {
            const cells = Array.isArray(rows[i]) ? rows[i].map(c => String(c ?? "")) : [String(rows[i] ?? "")];
            const entry = {
                rowNum: String(i + 1),
                c0: cells.length > 0 ? cells[0] : "",
                c1: cells.length > 1 ? cells[1] : "",
                c2: cells.length > 2 ? cells[2] : "",
                c3: cells.length > 3 ? cells[3] : "",
                c4: cells.length > 4 ? cells[4] : ""
            };
            if (i < tableRowModel.count) {
                const cur = tableRowModel.get(i);
                for (const k in entry) {
                    if (cur[k] !== entry[k]) tableRowModel.setProperty(i, k, entry[k]);
                }
            } else {
                tableRowModel.append(entry);
            }
        }
        while (tableRowModel.count > limit) tableRowModel.remove(tableRowModel.count - 1, 1);
    }

    function syncArchive() {
        const src = Array.isArray(root.resolvedEntries) ? root.resolvedEntries : [];
        const limit = Math.min(src.length, 500);
        for (let i = 0; i < limit; i++) {
            const ent = src[i] || ({});
            const nameVal = String(ent.name ?? "");
            const sizeVal = root.formatBytes(Number(ent.size ?? 0));
            const unsafeVal = Boolean(ent.unsafe_path === true || ent.unsafePath === true);
            if (i < archiveModel.count) {
                const cur = archiveModel.get(i);
                if (cur.entryName !== nameVal) archiveModel.setProperty(i, "entryName", nameVal);
                if (cur.entrySize !== sizeVal) archiveModel.setProperty(i, "entrySize", sizeVal);
                if (cur.entryUnsafe !== unsafeVal) archiveModel.setProperty(i, "entryUnsafe", unsafeVal);
            } else {
                archiveModel.append({ entryName: nameVal, entrySize: sizeVal, entryUnsafe: unsafeVal });
            }
        }
        while (archiveModel.count > limit) archiveModel.remove(archiveModel.count - 1, 1);
    }

    function syncPreviewImage() {
        const nextUrl = root.resolvedPreviewUrl;
        const key = nextUrl + "|" + root.resolvedPage + "|" + root.resolvedRev;
        if (key === root._lastPreviewKey && previewImg.source.toString() === nextUrl)
            return;
        root._lastPreviewKey = key;
        if (nextUrl.length === 0) {
            previewImg.source = "";
            return;
        }
        if (previewImg.source.toString() === nextUrl)
            previewImg.source = "";
        previewImg.source = nextUrl;
    }

    function schedulePreviewImageSync() {
        if (root._previewSyncQueued)
            return;
        root._previewSyncQueued = true;
        Qt.callLater(() => {
            if (!root)
                return;
            root._previewSyncQueued = false;
            root.syncPreviewImage();
        });
    }

    function syncAll() {
        syncLines();
        syncTable();
        syncArchive();
        syncPreviewImage();
    }

    Component.onCompleted: syncAll()
    onResolvedLinesChanged: syncLines()
    onResolvedTableChanged: syncTable()
    onResolvedEntriesChanged: syncArchive()
    onResolvedPreviewUrlChanged: schedulePreviewImageSync()
    onResolvedPageChanged: schedulePreviewImageSync()
    onResolvedRevChanged: schedulePreviewImageSync()

    focus: visible
    Keys.onPressed: event => {
        if (root.showImage && root.resolvedPages > 1) {
            if (event.key === Qt.Key_Left || event.key === Qt.Key_PageUp) {
                if (root.resolvedPage > 0)
                    root.requestPageDelta(-1);
                event.accepted = true;
                return;
            }
            if (event.key === Qt.Key_Right || event.key === Qt.Key_PageDown) {
                if (root.resolvedPage + 1 < root.resolvedPages)
                    root.requestPageDelta(1);
                event.accepted = true;
                return;
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 14

        RowLayout {
            visible: root.resolvedFacts.length > 0 || (!root.hasError && root.studioTargetPath.length > 0 && root.store !== null && typeof root.store.openPanelDocument === "function")
            Layout.fillWidth: true
            spacing: 8

            S.TText {
                Layout.fillWidth: true
                text: root.resolvedFacts
                textFormat: Text.PlainText
                role: "meta"
                size: 13
                wght: 450
                ink: "meta"
                tabular: true
                elide: Text.ElideRight
            }

            S.TButton {
                objectName: "peekOpenStudioBtn"
                visible: !root.hasError && root.studioTargetPath.length > 0 && root.store !== null && typeof root.store.openPanelDocument === "function"
                compact: true
                variant: "word"
                icon: root.studioActionIcon
                text: root.studioActionLabel
                onClicked: root.store.openPanelDocument(root.studioTargetPath, root.resolvedTitle, 0, true)
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            Rectangle {
                anchors.fill: parent
                radius: S.DS.rCard
                color: S.DS.washTray
            }

            // Honest plain-English error notice
            S.TEmptyState {
                visible: root.hasError
                anchors.centerIn: parent
                width: Math.min(340, parent.width - 32)
                icon: root.resolvedErrorCode === "encrypted" ? "lock" : "error_outline"
                title: root.resolvedTitle
                message: root.resolvedErrorMessage
            }

            // Raster preview (PDF page, image, or video poster)
            ColumnLayout {
                visible: root.showImage
                anchors.fill: parent
                anchors.margins: 12
                spacing: 10

                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    Image {
                        id: previewImg
                        anchors.fill: parent
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                        cache: false
                        sourceSize.width: 1024
                        sourceSize.height: 1024
                    }
                }

                RowLayout {
                    visible: root.resolvedPages > 1
                    Layout.fillWidth: true
                    spacing: 12

                    Item { Layout.fillWidth: true }

                    S.TButton {
                        variant: "elevated"
                        icon: "chevron_left"
                        tooltip: "Previous page"
                        enabled: root.resolvedPage > 0
                        onClicked: root.requestPageDelta(-1)
                    }

                    S.TText {
                        text: "Page " + (root.resolvedPage + 1) + " of " + root.resolvedPages
                        textFormat: Text.PlainText
                        role: "meta"
                        size: 13
                        wght: 500
                        ink: "meta"
                        tabular: true
                    }

                    S.TButton {
                        variant: "elevated"
                        icon: "chevron_right"
                        tooltip: "Next page"
                        enabled: root.resolvedPage + 1 < root.resolvedPages
                        onClicked: root.requestPageDelta(1)
                    }

                    Item { Layout.fillWidth: true }
                }
            }

            // Tabular preview (CSV / TSV / XLSX first rows with real aligned columns, up to 5 visible)
            ColumnLayout {
                id: tableColWrap
                visible: root.showTable
                anchors.fill: parent
                anchors.margins: 14
                spacing: 8

                RowLayout {
                    visible: root.tableColCount > 0
                    Layout.fillWidth: true
                    spacing: 8

                    Item { Layout.preferredWidth: 22 }

                    S.TText {
                        visible: root.tableColCount >= 1
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        Layout.preferredWidth: root.tableColPrefW(0, tableColWrap.width)
                        text: root.tableColLabel(0)
                        textFormat: Text.PlainText
                        role: "meta"
                        size: 13
                        wght: 600
                        ink: "meta"
                        horizontalAlignment: root.tableColAlign(0)
                        elide: Text.ElideRight
                    }

                    S.TText {
                        visible: root.tableColCount >= 2
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        Layout.preferredWidth: root.tableColPrefW(1, tableColWrap.width)
                        text: root.tableColLabel(1)
                        textFormat: Text.PlainText
                        role: "meta"
                        size: 13
                        wght: 600
                        ink: "meta"
                        horizontalAlignment: root.tableColAlign(1)
                        elide: Text.ElideRight
                    }

                    S.TText {
                        visible: root.tableColCount >= 3
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        Layout.preferredWidth: root.tableColPrefW(2, tableColWrap.width)
                        text: root.tableColLabel(2)
                        textFormat: Text.PlainText
                        role: "meta"
                        size: 13
                        wght: 600
                        ink: "meta"
                        horizontalAlignment: root.tableColAlign(2)
                        elide: Text.ElideRight
                    }

                    S.TText {
                        visible: root.tableColCount >= 4
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        Layout.preferredWidth: root.tableColPrefW(3, tableColWrap.width)
                        text: root.tableColLabel(3)
                        textFormat: Text.PlainText
                        role: "meta"
                        size: 13
                        wght: 600
                        ink: "meta"
                        horizontalAlignment: root.tableColAlign(3)
                        elide: Text.ElideRight
                    }

                    S.TText {
                        visible: root.tableColCount >= 5
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        Layout.preferredWidth: root.tableColPrefW(4, tableColWrap.width)
                        text: root.tableColLabel(4)
                        textFormat: Text.PlainText
                        role: "meta"
                        size: 13
                        wght: 600
                        ink: "meta"
                        horizontalAlignment: root.tableColAlign(4)
                        elide: Text.ElideRight
                    }
                }

                ListView {
                    visible: root.showTable && tableRowModel.count > 0
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    reuseItems: true
                    cacheBuffer: 240
                    boundsBehavior: Flickable.StopAtBounds
                    spacing: 6
                    model: visible ? tableRowModel : null
                    ScrollBar.vertical: StyledScrollBar {}

                    delegate: RowLayout {
                        required property string rowNum
                        required property string c0
                        required property string c1
                        required property string c2
                        required property string c3
                        required property string c4
                        width: ListView.view ? ListView.view.width : tableColWrap.width
                        spacing: 8

                        S.TText {
                            text: rowNum
                            textFormat: Text.PlainText
                            role: "meta"
                            size: 13
                            wght: 450
                            ink: "faint"
                            tabular: true
                            Layout.preferredWidth: 22
                        }

                        S.TText {
                            visible: root.tableColCount >= 1
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            Layout.preferredWidth: root.tableColPrefW(0, parent.width)
                            text: c0
                            textFormat: Text.PlainText
                            role: "row"
                            size: 13
                            wght: 500
                            ink: "main"
                            tabular: true
                            horizontalAlignment: root.tableColAlign(0)
                            elide: Text.ElideRight
                        }

                        S.TText {
                            visible: root.tableColCount >= 2
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            Layout.preferredWidth: root.tableColPrefW(1, parent.width)
                            text: c1
                            textFormat: Text.PlainText
                            role: "meta"
                            size: 13
                            wght: 440
                            ink: "sec"
                            tabular: true
                            horizontalAlignment: root.tableColAlign(1)
                            elide: Text.ElideRight
                        }

                        S.TText {
                            visible: root.tableColCount >= 3
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            Layout.preferredWidth: root.tableColPrefW(2, parent.width)
                            text: c2
                            textFormat: Text.PlainText
                            role: "meta"
                            size: 13
                            wght: 440
                            ink: "sec"
                            tabular: true
                            horizontalAlignment: root.tableColAlign(2)
                            elide: Text.ElideRight
                        }

                        S.TText {
                            visible: root.tableColCount >= 4
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            Layout.preferredWidth: root.tableColPrefW(3, parent.width)
                            text: c3
                            textFormat: Text.PlainText
                            role: "meta"
                            size: 13
                            wght: 460
                            ink: "main"
                            tabular: true
                            horizontalAlignment: root.tableColAlign(3)
                            elide: Text.ElideRight
                        }

                        S.TText {
                            visible: root.tableColCount >= 5
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            Layout.preferredWidth: root.tableColPrefW(4, parent.width)
                            text: c4
                            textFormat: Text.PlainText
                            role: "meta"
                            size: 13
                            wght: 440
                            ink: "sec"
                            tabular: true
                            horizontalAlignment: root.tableColAlign(4)
                            elide: Text.ElideRight
                        }
                    }
                }

                S.TText {
                    visible: root.tableHiddenColCount > 0
                    Layout.fillWidth: true
                    text: root.tableHiddenColCount === 1
                        ? "+1 more column"
                        : ("+" + root.tableHiddenColCount + " more columns")
                    textFormat: Text.PlainText
                    role: "meta"
                    size: 13
                    wght: 430
                    ink: "faint"
                }

                S.TEmptyState {
                    visible: root.showTable && tableRowModel.count === 0
                    Layout.fillWidth: true
                    icon: "table_chart"
                    title: root.resolvedTitle
                    message: "This table has no rows to display."
                }
            }

            // Archive preview (ZIP / TAR header listing with unsafe path notice)
            ColumnLayout {
                visible: root.showArchive
                anchors.fill: parent
                anchors.margins: 14
                spacing: 10

                RowLayout {
                    visible: root.hasUnsafeArchiveEntry
                    Layout.fillWidth: true
                    spacing: 6

                    S.TGlyph {
                        text: "warning"
                        size: 15
                        ink: "risk"
                    }

                    S.TText {
                        Layout.fillWidth: true
                        text: root.unsafeArchiveCount === 1
                            ? "1 item points outside this folder"
                            : (root.unsafeArchiveCount + " items point outside this folder")
                        textFormat: Text.PlainText
                        role: "meta"
                        size: 13
                        wght: 520
                        ink: "risk"
                        wrapMode: Text.WordWrap
                    }
                }

                ListView {
                    visible: root.showArchive && archiveModel.count > 0
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    reuseItems: true
                    cacheBuffer: 240
                    boundsBehavior: Flickable.StopAtBounds
                    spacing: 6
                    model: visible ? archiveModel : null
                    ScrollBar.vertical: StyledScrollBar {}

                    delegate: RowLayout {
                        required property string entryName
                        required property string entrySize
                        required property bool entryUnsafe
                        width: ListView.view ? ListView.view.width : 300
                        spacing: 10

                        S.TText {
                            Layout.fillWidth: true
                            text: entryName
                            textFormat: Text.PlainText
                            role: "mono"
                            size: 13
                            wght: entryUnsafe ? 550 : 430
                            ink: entryUnsafe ? "risk" : "main"
                            elide: Text.ElideMiddle
                        }

                        S.TText {
                            visible: entryUnsafe
                            text: "Outside folder"
                            textFormat: Text.PlainText
                            role: "meta"
                            size: 13
                            wght: 520
                            ink: "risk"
                        }

                        S.TText {
                            visible: !entryUnsafe && entrySize.length > 0
                            text: entrySize
                            textFormat: Text.PlainText
                            role: "meta"
                            size: 13
                            wght: 430
                            ink: "meta"
                            tabular: true
                        }
                    }
                }
            }

            // Formatted Markdown (.md/.docx/.pptx) + Plain text / code / legacy previewLines / empty fallback
            Flickable {
                id: docFlick
                visible: root.showTextOrEmpty
                anchors.fill: parent
                anchors.margins: 16
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                contentWidth: width
                contentHeight: docCol.implicitHeight
                ScrollBar.vertical: StyledScrollBar {}

                ColumnLayout {
                    id: docCol
                    width: parent.width
                    spacing: 10

                    S.TText {
                        visible: root.previewHeading.length > 0
                        Layout.fillWidth: true
                        text: root.previewHeading
                        textFormat: Text.PlainText
                        role: "section"
                        size: 15
                        wght: 600
                        ink: "main"
                        wrapMode: Text.WordWrap
                    }

                    Column {
                        id: mdCol
                        visible: root.isMarkdownPreview
                        Layout.fillWidth: true
                        spacing: 10

                        Repeater {
                            id: mdRep
                            model: root.markdownSegments

                            delegate: Item {
                                id: peekSeg
                                required property var modelData
                                readonly property real segW: mdCol.width > 0 ? mdCol.width : (docCol.width > 0 ? docCol.width : 360)
                                readonly property bool isCode: Boolean(modelData && modelData.kind === "code")
                                readonly property bool isTable: Boolean(modelData && modelData.kind === "table")
                                width: segW
                                implicitWidth: segW
                                implicitHeight: peekSeg.isCode ? peekCodeLoader.implicitHeight
                                              : peekSeg.isTable ? peekTableLoader.implicitHeight
                                              : mdRichTxt.height
                                height: implicitHeight

                                TextEdit {
                                    id: mdRichTxt
                                    visible: !peekSeg.isCode && !peekSeg.isTable
                                    width: parent.width
                                    height: visible ? Math.max(20, Math.ceil(contentHeight)) : 0
                                    readOnly: true
                                    selectByMouse: true
                                    activeFocusOnTab: false
                                    renderType: Text.NativeRendering
                                    font.hintingPreference: Font.PreferNoHinting
                                    text: visible ? Md.toHtml(String(peekSeg.modelData.content ?? ""), root.mdTokens) : ""
                                    textFormat: TextEdit.RichText
                                    color: S.DS.inkSec
                                    selectionColor: Qt.alpha(S.DS.accent, 0.28)
                                    selectedTextColor: S.DS.inkMain
                                    readonly property int _px: Math.max(13, Math.round(14 * S.DS.fontScale))
                                    font.family: S.DS.fontMain
                                    font.pixelSize: _px
                                    font.variableAxes: ({ "wght": 450 })
                                    font.letterSpacing: S.DS.darkOpticalTracking(_px)
                                    wrapMode: TextEdit.Wrap
                                    onLinkActivated: url => root._openSafeExternalUrl(url)

                                    MouseArea {
                                        anchors.fill: parent
                                        acceptedButtons: Qt.NoButton
                                        hoverEnabled: true
                                        cursorShape: mdRichTxt.hoveredLink !== "" ? Qt.PointingHandCursor : Qt.IBeamCursor
                                    }
                                }

                                Loader {
                                    id: peekTableLoader
                                    active: peekSeg.isTable
                                    width: peekSeg.segW
                                    height: item ? item.implicitHeight : 0
                                    sourceComponent: Component {
                                        Item {
                                            id: pTblCard
                                            readonly property var tblHeaders: root._toList(peekSeg.modelData ? peekSeg.modelData.headers : null)
                                            readonly property var tblAligns: root._toList(peekSeg.modelData ? peekSeg.modelData.alignments : null)
                                            readonly property var tblRows: root._toList(peekSeg.modelData ? peekSeg.modelData.rows : null)
                                            readonly property var colWidths: root._computeMdTableColWidths(tblHeaders, tblRows, peekSeg.segW)
                                            readonly property real innerWidth: {
                                                let sum = 20 + Math.max(0, colWidths.length - 1) * 12;
                                                for (let c = 0; c < colWidths.length; c++) sum += Number(colWidths[c] || 84);
                                                return Math.max(peekSeg.segW, sum);
                                            }
                                            width: peekSeg.segW
                                            implicitHeight: pTblFlick.implicitHeight + 2
                                            height: implicitHeight

                                            Rectangle {
                                                anchors.fill: parent
                                                radius: S.DS.rCard
                                                color: S.DS.washWell
                                            }

                                            Flickable {
                                                id: pTblFlick
                                                anchors.left: parent.left
                                                anchors.right: parent.right
                                                anchors.top: parent.top
                                                implicitHeight: pTblCol.implicitHeight + (contentWidth > width ? 10 : 2)
                                                height: implicitHeight
                                                contentWidth: pTblCard.innerWidth
                                                contentHeight: pTblCol.implicitHeight
                                                flickableDirection: Flickable.HorizontalFlick
                                                interactive: contentWidth > width
                                                boundsBehavior: Flickable.StopAtBounds
                                                clip: true
                                                ScrollBar.horizontal: ScrollBar {
                                                    policy: ScrollBar.AsNeeded
                                                    height: 6
                                                    background: Item {}
                                                    contentItem: Rectangle {
                                                        implicitHeight: 4
                                                        radius: 2
                                                        color: Qt.alpha(S.DS.inkMeta, 0.35)
                                                    }
                                                }

                                                Column {
                                                    id: pTblCol
                                                    width: pTblCard.innerWidth
                                                    spacing: 0

                                                    Rectangle {
                                                        width: pTblCol.width
                                                        height: pHdrRow.implicitHeight + 14
                                                        color: S.DS.washTray

                                                        Row {
                                                            id: pHdrRow
                                                            x: 10
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            spacing: 12

                                                            Repeater {
                                                                model: pTblCard.tblHeaders
                                                                delegate: Text {
                                                                    required property var modelData
                                                                    required property int index
                                                                    readonly property string colAlign: String(pTblCard.tblAligns[index] ?? "left")
                                                                    width: Number(pTblCard.colWidths[index] ?? 84)
                                                                    text: Md.toInlineHtml(String(modelData ?? ""), root.mdTokens)
                                                                    textFormat: Text.RichText
                                                                    renderType: Text.NativeRendering
                                                                    readonly property int _px: Math.max(13, Math.round(13 * S.DS.fontScale))
                                                                    font.family: S.DS.fontMain
                                                                    font.pixelSize: _px
                                                                    font.variableAxes: ({ "wght": 600 })
                                                                    font.letterSpacing: S.DS.darkOpticalTracking(_px)
                                                                    font.features: ({ "tnum": 1 })
                                                                    color: S.DS.inkMain
                                                                    wrapMode: Text.WordWrap
                                                                    horizontalAlignment: colAlign === "right" ? Text.AlignRight
                                                                        : (colAlign === "center" ? Text.AlignHCenter : Text.AlignLeft)
                                                                    onLinkActivated: url => root._openSafeExternalUrl(url)
                                                                }
                                                            }
                                                        }
                                                    }

                                                    Repeater {
                                                        model: pTblCard.tblRows
                                                        delegate: Rectangle {
                                                            id: pDataRow
                                                            required property var modelData
                                                            required property int index
                                                            width: pTblCol.width
                                                            height: pCellRow.implicitHeight + 12
                                                            color: (index % 2 === 1) ? S.DS.washTray : "transparent"

                                                            Row {
                                                                id: pCellRow
                                                                x: 10
                                                                anchors.verticalCenter: parent.verticalCenter
                                                                spacing: 12

                                                                Repeater {
                                                                    model: root._toList(pDataRow.modelData)
                                                                    delegate: Text {
                                                                        required property var modelData
                                                                        required property int index
                                                                        readonly property string colAlign: String(pTblCard.tblAligns[index] ?? "left")
                                                                        width: Number(pTblCard.colWidths[index] ?? 84)
                                                                        text: Md.toInlineHtml(String(modelData ?? ""), root.mdTokens)
                                                                        textFormat: Text.RichText
                                                                        renderType: Text.NativeRendering
                                                                        readonly property int _px: Math.max(13, Math.round(13 * S.DS.fontScale))
                                                                        font.family: S.DS.fontMain
                                                                        font.pixelSize: _px
                                                                        font.variableAxes: ({ "wght": 450 })
                                                                        font.letterSpacing: S.DS.darkOpticalTracking(_px)
                                                                        font.features: ({ "tnum": 1 })
                                                                        color: S.DS.inkSec
                                                                        wrapMode: Text.WordWrap
                                                                        horizontalAlignment: colAlign === "right" ? Text.AlignRight
                                                                            : (colAlign === "center" ? Text.AlignHCenter : Text.AlignLeft)
                                                                        onLinkActivated: url => root._openSafeExternalUrl(url)
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            Rectangle {
                                                visible: pTblFlick.contentWidth > pTblFlick.width + 2 && pTblFlick.contentX > 2
                                                anchors.left: pTblFlick.left
                                                anchors.leftMargin: 1
                                                anchors.top: pTblFlick.top
                                                anchors.topMargin: 1
                                                anchors.bottom: pTblFlick.bottom
                                                anchors.bottomMargin: 1
                                                width: 24
                                                z: 3
                                                gradient: Gradient {
                                                    orientation: Gradient.Horizontal
                                                    GradientStop { position: 0.0; color: S.DS.washWell }
                                                    GradientStop { position: 1.0; color: "transparent" }
                                                }
                                            }

                                            Rectangle {
                                                visible: pTblFlick.contentWidth > pTblFlick.width + 2 && (pTblFlick.contentX + pTblFlick.width) < (pTblFlick.contentWidth - 2)
                                                anchors.right: pTblFlick.right
                                                anchors.rightMargin: 1
                                                anchors.top: pTblFlick.top
                                                anchors.topMargin: 1
                                                anchors.bottom: pTblFlick.bottom
                                                anchors.bottomMargin: 1
                                                width: 24
                                                z: 3
                                                gradient: Gradient {
                                                    orientation: Gradient.Horizontal
                                                    GradientStop { position: 0.0; color: "transparent" }
                                                    GradientStop { position: 1.0; color: S.DS.washWell }
                                                }
                                            }
                                        }
                                    }
                                }

                                Loader {
                                    id: peekCodeLoader
                                    active: peekSeg.isCode
                                    width: peekSeg.segW
                                    sourceComponent: Component {
                                        ClaudeRoot.CodeBlock {
                                            width: peekSeg.segW
                                            lang: peekSeg.modelData ? String(peekSeg.modelData.lang ?? "") : ""
                                            code: peekSeg.modelData ? String(peekSeg.modelData.content ?? "") : ""
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Loader {
                        id: codePreviewLoader
                        visible: root.isCodePreview
                        active: root.isCodePreview
                        Layout.fillWidth: true
                        Layout.preferredHeight: visible && item ? item.implicitHeight : 0
                        sourceComponent: Component {
                            ClaudeRoot.CodeBlock {
                                width: docCol.width
                                lang: root.resolvedCodeLang
                                code: root.resolvedTextHead
                            }
                        }
                    }

                    Item {
                        visible: !root.isMarkdownPreview && !root.isCodePreview && root.resolvedTextHead.length > 0
                        Layout.fillWidth: true
                        implicitHeight: visible ? Math.max(20, Math.ceil(plainPreviewEdit.contentHeight)) : 0
                        Layout.preferredHeight: implicitHeight

                        TextEdit {
                            id: plainPreviewEdit
                            readonly property bool useMono: root.monospace || root.resolvedKind === "text" || root.resolvedKind === "code" || root.resolvedKind === "json"
                            width: parent.width
                            height: Math.max(20, Math.ceil(contentHeight))
                            readOnly: true
                            selectByMouse: true
                            activeFocusOnTab: false
                            renderType: Text.NativeRendering
                            font.hintingPreference: Font.PreferNoHinting
                            text: root.resolvedTextHead
                            textFormat: TextEdit.PlainText
                            color: S.DS.inkSec
                            selectionColor: Qt.alpha(S.DS.accent, 0.28)
                            selectedTextColor: S.DS.inkMain
                            readonly property int _px: Math.max(13, Math.round((useMono ? 13 : 14) * S.DS.fontScale))
                            font.family: useMono ? S.DS.fontCode : S.DS.fontMain
                            font.pixelSize: _px
                            font.variableAxes: ({ "wght": 450 })
                            font.letterSpacing: useMono ? (_px * 0.004) : S.DS.darkOpticalTracking(_px)
                            wrapMode: TextEdit.Wrap

                            MouseArea {
                                anchors.fill: parent
                                acceptedButtons: Qt.NoButton
                                cursorShape: Qt.IBeamCursor
                            }
                        }
                    }

                    ListView {
                        visible: root.showTextOrEmpty && lineModel.count > 0
                        Layout.fillWidth: true
                        Layout.preferredHeight: visible ? contentHeight : 0
                        implicitHeight: visible ? contentHeight : 0
                        interactive: false
                        reuseItems: true
                        cacheBuffer: 320
                        boundsBehavior: Flickable.StopAtBounds
                        spacing: 6
                        model: visible ? lineModel : null

                        delegate: S.TText {
                            required property string textVal
                            width: ListView.view ? ListView.view.width : docCol.width
                            text: textVal
                            textFormat: Text.PlainText
                            role: root.monospace ? "mono" : "row"
                            size: root.monospace ? 13 : 14
                            wght: 400
                            ink: "sec"
                            wrapMode: Text.WordWrap
                            lineHeight: 1.48
                        }
                    }

                    S.TEmptyState {
                        visible: root.previewHeading.length === 0 && root.resolvedTextHead.length === 0 && lineModel.count === 0
                        Layout.fillWidth: true
                        icon: root.resolvedKind === "audio" ? "audiotrack" : (root.resolvedKind === "video" ? "movie" : "description")
                        title: root.resolvedTitle
                        message: root.resolvedFacts.length > 0 ? root.resolvedFacts : "Ready to open in its native app."
                    }
                }
            }

            Rectangle {
                visible: S.DS.glassMode === "solid" && root.showTextOrEmpty && docFlick.contentY > 2
                anchors.left: docFlick.left
                anchors.right: docFlick.right
                anchors.top: docFlick.top
                height: 20
                z: 4
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Qt.alpha(S.DS.bgElevated, 0.96) }
                    GradientStop { position: 1.0; color: "transparent" }
                }
            }

            Rectangle {
                visible: S.DS.glassMode === "solid" && root.showTextOrEmpty && (docFlick.contentHeight - docFlick.height - docFlick.contentY) > 2
                anchors.left: docFlick.left
                anchors.right: docFlick.right
                anchors.bottom: docFlick.bottom
                height: 20
                z: 4
                gradient: Gradient {
                    GradientStop { position: 0.0; color: "transparent" }
                    GradientStop { position: 1.0; color: Qt.alpha(S.DS.bgElevated, 0.96) }
                }
            }
        }

        Flow {
            Layout.fillWidth: true
            spacing: 8

            S.TButton {
                visible: !root.hasError && root.localMarkdownPath.length > 0 && root.store !== null && typeof root.store.openStage === "function"
                compact: true
                variant: "elevated"
                icon: "edit_note"
                text: "Edit document"
                onClicked: {
                    root.store.openStage("doc_editor", root.resolvedTitle, "Document", {
                        docPath: root.localMarkdownPath,
                        docTitle: root.resolvedTitle
                    });
                }
            }

            S.TButton {
                visible: !root.hasError && root.localMediaPath.length > 0 && root.store !== null && typeof root.store.openStage === "function"
                compact: true
                variant: "elevated"
                icon: "draw"
                text: (/\.pdf$/i.test(root.localMediaPath) || root.resolvedKind === "pdf") ? "Edit document" : "Edit image"
                onClicked: {
                    const isPdfFile = /\.pdf$/i.test(root.localMediaPath) || root.resolvedKind === "pdf";
                    root.store.openStage("media_pdf", root.resolvedTitle, isPdfFile ? "PDF" : "Image", {
                        view: {
                            kind: isPdfFile ? "pdf" : "image",
                            path: root.localMediaPath,
                            title: root.resolvedTitle,
                            page: root.resolvedPage + 1
                        }
                    });
                }
            }

            S.TButton {
                visible: !root.hasError && root.copyableText.length > 0
                compact: true
                variant: "subtle"
                icon: root._copied ? "check" : "content_copy"
                text: root._copied ? "Copied" : "Copy"
                onClicked: {
                    Quickshell.clipboardText = root.copyableText;
                    root._copied = true;
                    copyResetTimer.restart();
                }
            }

            S.TButton {
                visible: !root.hasError && root.resolvedErrorCode !== "symlink_blocked" && !root.hasUnsafeArchiveEntry
                    && root.resolvedUri.length > 0
                    && (root.isSafeFileUri(root.resolvedUri) || root.isSafeHttpUri(root.resolvedUri))
                compact: true
                variant: "primary"
                icon: "open_in_new"
                text: root.openAppLabel
                onClicked: {
                    const target = root.objectHandle || root.peek;
                    if (root.isSafeFileUri(root.resolvedUri) || root.isSafeHttpUri(root.resolvedUri))
                        Qt.openUrlExternally(root.resolvedUri);
                    root.openInAppRequested(target);
                }
            }

            S.TButton {
                compact: true
                variant: (root.hasError || root.hasUnsafeArchiveEntry || root.resolvedErrorCode === "symlink_blocked") ? "primary" : "elevated"
                text: "Done"
                onClicked: {
                    const canBack = Boolean(root.store && (root.store.canGoBack === true || (root.store.stageStack && root.store.stageStack.canGoBack === true)));
                    if (canBack && typeof root.store.popStage === "function")
                        root.store.popStage();
                    else if (root.store && typeof root.store.closeStage === "function")
                        root.store.closeStage();
                    root.closeRequested();
                }
            }
        }
    }
}
