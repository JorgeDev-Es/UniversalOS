import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.stratum as S
import "../../Markdown.js" as Md
import ".." as AssistantParent
import "../.." as ClaudeRoot

// Docked Document stage with dual Read (horizontally scrollable native GFM tables, links,
// selectable prose, syntax-highlighted CodeBlock) and Edit (RichDocEditor via Loader) modes,
// live disk watch, race-free debounced autosave, Ctrl+S, Copy, Export, Versions, and disk conflict recovery.
Item {
    id: root

    property var store: null
    property var model: null
    property var hostBridge: null
    property var praxisClient: null
    property var view: null
    property string docPath: ""
    property string docTitle: "Document"
    property string markdown: ""
    property string initialMarkdown: ""

    property string docText: ""
    property string viewMode: "read"        // "read" | "edit"
    property bool _userPickedMode: false
    property bool _everEdited: false
    property int _pendingJumpLine: 0
    property double syncedMtime: 0
    property bool docDirty: false
    property bool docWriteInFlight: false
    property bool docHasConflict: false
    property string docConflictContent: ""
    property double docConflictMtime: 0
    property string docError: ""
    property string syncLabel: ""
    property bool _suppressEdit: false
    property bool _suppressPathReload: false
    property bool _ready: false
    property bool _copied: false
    property int _editGen: 0
    property string _lastWrittenText: ""
    property bool _hasWrittenOnce: false
    property bool _expectingUndoPatch: false
    property bool _exportOpen: false
    property bool _versionsOpen: false
    property var _docVersions: []
    property int _previewVersion: -1
    property int _previewLoadedVersion: -1
    property bool _previewLoading: false
    property string _previewContent: ""
    property string _previewMeta: ""
    property var _aliveRef: ({ alive: true })

    signal locusRequested(var locusObj, point anchorPt, real anchorH, bool byKeyboard)
    signal statusNotice(string message)

    readonly property var _host: root.hostBridge ? root.hostBridge : (root.store ? root.store.hostBridge : null)
    readonly property bool _hostConnected: Boolean(root._host && (root._host.connected !== undefined ? root._host.connected : (root.store ? root.store.connected : false)))
    readonly property bool _compactToolbar: width > 0 && width < 680
    readonly property var richEd: richEdLoader.item
    readonly property string _activeTool: (root.richEd && root.richEd.activeTool) ? String(root.richEd.activeTool) : ""
    readonly property bool hasUnsavedChanges: root.docDirty || root.docWriteInFlight
    readonly property int _wordCount: {
        const s = String(root.docText ?? "").trim();
        if (s.length === 0)
            return 0;
        return s.split(/\s+/).length;
    }
    readonly property int _commentCount: (root.richEd && Array.isArray(root.richEd.comments)) ? root.richEd.comments.length : 0

    readonly property var _mdTokens: ({
        text: S.DS.inkMain.toString(),
        strong: S.DS.inkMain.toString(),
        dim: S.DS.inkMeta.toString(),
        link: S.DS.accent.toString(),
        code: S.DS.inkMain.toString(),
        codeBg: S.DS.washWell.toString(),
        rule: S.DS.washSubtle.toString(),
        mono: S.DS.fontCode,
        codeSize: Math.max(13, Math.round(13 * S.DS.fontScale)),
        lh: 148,
        gap: 12,
        itemGap: 5,
        h1: 22,
        h2: 18,
        h3: 16
    })
    readonly property var _readSegments: root.viewMode === "read" ? Md.splitMarkdownBlocks(root.docText) : []

    implicitWidth: parent ? parent.width : 560
    implicitHeight: parent ? parent.height : 600

    function saveNow() {
        return root.flushPendingSave();
    }

    function _parentDirOf(p) {
        const clean = String(p ?? "").replace(/\/+$/, "");
        const idx = clean.lastIndexOf("/");
        return idx > 0 ? clean.slice(0, idx) : (idx === 0 ? "/" : "");
    }

    function _resolveRelativePath(baseDir, relPath) {
        const baseSegs = String(baseDir ?? "").split("/").filter(s => s.length > 0);
        const relSegs = String(relPath ?? "").split("/").filter(s => s.length > 0);
        const out = baseSegs.slice();
        for (let i = 0; i < relSegs.length; i++) {
            const seg = relSegs[i];
            if (seg === ".")
                continue;
            if (seg === "..") {
                if (out.length > 0)
                    out.pop();
            } else {
                out.push(seg);
            }
        }
        return "/" + out.join("/");
    }

    function _slugifyHeading(text) {
        return String(text ?? "")
            .toLowerCase()
            .replace(/[^a-z0-9\s-]/g, "")
            .trim()
            .replace(/\s+/g, "-");
    }

    function _jumpToHeadingAnchor(anchorRaw) {
        const want = root._slugifyHeading(String(anchorRaw ?? "").replace(/^#/, ""));
        if (want.length === 0)
            return;
        if (root.viewMode === "edit" && root.richEd && Array.isArray(root.richEd.outlineItems)) {
            const items = root.richEd.outlineItems;
            for (let i = 0; i < items.length; i++) {
                if (root._slugifyHeading(items[i].title) === want) {
                    root.richEd.scrollToBlockIndex(items[i].index);
                    return;
                }
            }
        }
        const segs = root._readSegments;
        for (let i = 0; i < segs.length; i++) {
            const seg = segs[i];
            if (!seg || seg.kind !== "prose")
                continue;
            const lines = String(seg.content ?? "").split("\n");
            for (let j = 0; j < lines.length; j++) {
                const hm = lines[j].match(/^#{1,6}\s+(.*?)(?:\s+#+)?\s*$/);
                if (hm && root._slugifyHeading(hm[1]) === want) {
                    const delItem = readRep.itemAt(i);
                    if (delItem) {
                        const frac = lines.length > 1 ? (j / lines.length) : 0;
                        const targetY = delItem.y + Math.round(delItem.height * frac) - 12;
                        const maxY = Math.max(0, readFlick.contentHeight - readFlick.height);
                        readFlick.contentY = Math.max(0, Math.min(maxY, targetY));
                        return;
                    }
                }
            }
        }
        root.statusNotice(`Heading "#${want}" not found in this document.`);
    }

    function _jumpToLine(lineNum) {
        const target = Math.floor(Number(lineNum || 0));
        if (target <= 0)
            return;
        const rawLines = String(root.docText ?? "").replace(/\r\n/g, "\n").split("\n");
        const totalLines = Math.max(1, rawLines.length);
        const clamped = Math.max(1, Math.min(totalLines, target));

        if (root.viewMode === "edit" && root.richEd && typeof root.richEd.scrollToBlockIndex === "function") {
            const parsed = typeof root.richEd.parseMarkdownBlocks === "function"
                ? root.richEd.parseMarkdownBlocks(root.docText)
                : [];
            if (parsed.length > 0) {
                const approxIdx = Math.max(0, Math.min(parsed.length - 1, Math.floor(((clamped - 1) / totalLines) * parsed.length)));
                root.richEd.scrollToBlockIndex(approxIdx);
            }
            return;
        }

        const segs = root._readSegments;
        let lineCursor = 1;
        for (let i = 0; i < segs.length; i++) {
            const seg = segs[i];
            let segLines = 1;
            if (seg && seg.kind === "code") {
                segLines = String(seg.content ?? "").split("\n").length + 2;
            } else if (seg && seg.kind === "table") {
                segLines = (Array.isArray(seg.rows) ? seg.rows.length : 0) + 2;
            } else if (seg) {
                segLines = String(seg.content ?? "").split("\n").length;
            }
            if (clamped <= lineCursor + segLines || i === segs.length - 1) {
                const delItem = readRep.itemAt(i);
                if (delItem) {
                    const frac = segLines > 1 ? Math.max(0, Math.min(1, (clamped - lineCursor) / segLines)) : 0;
                    const targetY = delItem.y + Math.round(delItem.height * frac) - 16;
                    const maxY = Math.max(0, readFlick.contentHeight - readFlick.height);
                    readFlick.contentY = Math.max(0, Math.min(maxY, targetY));
                }
                return;
            }
            lineCursor += segLines + 1;
        }
        const ratio = (clamped - 1) / totalLines;
        const maxY = Math.max(0, readFlick.contentHeight - readFlick.height);
        readFlick.contentY = Math.max(0, Math.min(maxY, Math.round(readFlick.contentHeight * ratio)));
    }

    function openAsk() {
        if (root.viewMode === "edit" && root.richEd && typeof root.richEd.selectBlockLocus === "function") {
            const ed = root.richEd;
            let idx = 0;
            if (ed.focusedUid >= 0 && typeof ed.indexOfUid === "function")
                idx = Math.max(0, ed.indexOfUid(ed.focusedUid));
            else if (ed.selectedUid >= 0 && typeof ed.indexOfUid === "function")
                idx = Math.max(0, ed.indexOfUid(ed.selectedUid));
            ed.selectBlockLocus(idx, null, true, true);
            return;
        }
        const locus = {
            kind: "doc",
            id: root.docPath || root.docTitle || "doc",
            label: root.docTitle || "Document",
            path: root.docPath,
            meta: {
                mode: root.viewMode,
                snippet: String(root.docText ?? "").slice(0, 600)
            },
            quickChips: [
                { label: "Summarize", prompt: "Summarize this document concisely" },
                { label: "Action items", prompt: "Extract key action items from this document" },
                { label: "Tighten", prompt: "Tighten and improve clarity across this document" }
            ]
        };
        const storeRef = root.store || root.model;
        if (storeRef && typeof storeRef.setLocus === "function")
            storeRef.setLocus(locus);
        root.locusRequested(locus, Qt.point(24, 52), 28, true);
    }

    function _toList(v) {
        if (!v)
            return [];
        if (Array.isArray(v))
            return v;
        if (typeof v.length === "number") {
            const out = [];
            for (let i = 0; i < v.length; i++)
                out.push(v[i]);
            return out;
        }
        return [];
    }

    function _computeTableColWidths(headers, rows, availW) {
        const cols = root._toList(headers);
        const body = root._toList(rows);
        const n = cols.length;
        if (n === 0)
            return [];
        const scale = Math.max(1.0, S.DS.fontScale);
        const mins = [];
        const prefs = [];
        let prefSum = 0;
        for (let c = 0; c < n; c++) {
            const hStr = String(cols[c] ?? "").replace(/[`*_~]/g, "");
            let maxWord = 4;
            let maxLen = Math.min(30, hStr.length);
            const hWords = hStr.split(/\s+/);
            for (let w = 0; w < hWords.length; w++) {
                if (hWords[w].length > maxWord)
                    maxWord = Math.min(24, hWords[w].length);
            }
            const sampleN = Math.min(body.length, 40);
            for (let r = 0; r < sampleN; r++) {
                const cell = String((body[r] && body[r][c]) ?? "").replace(/[`*_~]/g, "");
                if (cell.length > maxLen)
                    maxLen = Math.min(34, cell.length);
                const cWords = cell.split(/\s+/);
                for (let w = 0; w < cWords.length; w++) {
                    if (cWords[w].length > maxWord)
                        maxWord = Math.min(24, cWords[w].length);
                }
            }
            const minW = Math.max(88, Math.ceil(maxWord * 8.6 * scale) + 22);
            const prefW = Math.max(minW, Math.min(260, Math.ceil(maxLen * 7.8 * scale) + 24));
            mins.push(minW);
            prefs.push(prefW);
            prefSum += prefW;
        }
        const padTotal = 20 + Math.max(0, n - 1) * 12;
        const innerAvail = Math.max(180, Number(availW || 360) - padTotal);
        if (prefSum < innerAvail && prefSum > 0) {
            const extra = innerAvail - prefSum;
            for (let c = 0; c < n; c++) {
                prefs[c] = Math.round(prefs[c] + extra * (prefs[c] / prefSum));
            }
        }
        return prefs;
    }

    function _shouldPreferReadMode(content) {
        const s = String(content ?? "");
        if (s.trim().length === 0)
            return false;
        // Reports with GFM tables or rich inline formatting render cleanly in Read mode
        if (/\n\|[^\n]+\|\s*\n\|\s*:?-{2,}/.test("\n" + s))
            return true;
        if (s.length > 260 && (/\[[^\]]+\]\([^)]+\)/.test(s) || /\*\*[^*\n]+\*\*/.test(s)))
            return true;
        return false;
    }

    function _openMarkdownLink(link) {
        const raw = String(link ?? "").trim();
        if (raw.length === 0)
            return;
        if (/^(javascript|data|vbscript):/i.test(raw))
            return;
        if (/^(https?|mailto):/i.test(raw)) {
            Qt.openUrlExternally(raw);
            return;
        }
        if (raw.startsWith("#")) {
            root._jumpToHeadingAnchor(raw);
            return;
        }
        if (!root.store || typeof root.store.openPanelDocument !== "function")
            return;
        let localPath = raw.replace(/[?#].*$/, "");
        if (/^file:\/\//i.test(localPath)) {
            localPath = localPath.replace(/^file:\/\//i, "");
            try { localPath = decodeURIComponent(localPath); } catch (e) {}
        } else if (!localPath.startsWith("/")) {
            if (root.docPath.length === 0)
                return;
            try { localPath = decodeURIComponent(localPath); } catch (e) {}
            const baseDir = root._parentDirOf(root.docPath);
            if (baseDir.length === 0)
                return;
            localPath = root._resolveRelativePath(baseDir, localPath);
        }
        if (localPath.startsWith("/")) {
            root.store.openPanelDocument(localPath, localPath.split("/").filter(s => s.length > 0).pop() || "Document", 0);
        }
    }

    function handleEscape() {
        if (root._exportOpen) {
            root._exportOpen = false;
            return true;
        }
        if (root._versionsOpen) {
            root._versionsOpen = false;
            root._previewVersion = -1;
            root._previewLoadedVersion = -1;
            root._previewLoading = false;
            return true;
        }
        if (root.viewMode === "edit" && root.richEd && typeof root.richEd.handleEscape === "function")
            return root.richEd.handleEscape();
        return false;
    }

    function _focusChildSearchInput(item) {
        if (!item || !item.children)
            return false;
        for (let i = 0; i < item.children.length; i++) {
            const c = item.children[i];
            if (!c || !c.visible)
                continue;
            if (typeof c.focusField === "function" && String(c.placeholder ?? "").indexOf("Search in document") >= 0) {
                c.focusField();
                return true;
            }
            if (root._focusChildSearchInput(c))
                return true;
        }
        return false;
    }

    function openFind() {
        if (root.viewMode !== "edit") {
            root.viewMode = "edit";
            root._userPickedMode = true;
        }
        if (root.richEd) {
            root.richEd.activeTool = "find";
            Qt.callLater(() => {
                if (root.richEd)
                    root._focusChildSearchInput(root.richEd);
            });
        } else {
            Qt.callLater(() => {
                if (root.richEd) {
                    root.richEd.activeTool = "find";
                    Qt.callLater(() => {
                        if (root.richEd)
                            root._focusChildSearchInput(root.richEd);
                    });
                }
            });
        }
    }

    function _toggleTool(toolName) {
        if (root.viewMode !== "edit") {
            root.viewMode = "edit";
            root._userPickedMode = true;
        }
        if (!root.richEd)
            return;
        root.richEd.activeTool = root._activeTool === toolName ? "" : toolName;
    }

    function _syncRichEditorProps() {
        const ed = root.richEd;
        if (!ed)
            return;
        ed.model = root.store || root.model;
        ed.docPath = root.docPath;
        ed.syncedMtime = root.syncedMtime;
        ed.docTitle = root.docTitle;
        if ("delegateUndoToHost" in ed)
            ed.delegateUndoToHost = true;
    }

    function _updateUndoStackMtime(targetPath, newMtime) {
        if (newMtime <= 0 || !targetPath || targetPath.length === 0)
            return;
        const storeRef = root.store || root.model;
        if (!storeRef)
            return;
        if (typeof storeRef.updateDocRestoreMtime === "function") {
            storeRef.updateDocRestoreMtime(targetPath, newMtime);
        } else if (Array.isArray(storeRef.unifiedUndoStack)) {
            let changed = false;
            const next = storeRef.unifiedUndoStack.map(u => {
                if (u && (u.op === "doc_restore" || u.kind === "doc_restore") && String(u.path ?? u.docPath ?? "") === targetPath) {
                    changed = true;
                    return Object.assign({}, u, { expectedMtime: newMtime });
                }
                return u;
            });
            if (changed)
                storeRef.unifiedUndoStack = next;
        }
    }

    function _triggerUnifiedUndo() {
        const storeRef = root.store || root.model;
        if (!storeRef || !Array.isArray(storeRef.unifiedUndoStack) || storeRef.unifiedUndoStack.length === 0)
            return false;
        saveTimer.stop();
        root._expectingUndoPatch = true;
        undoPatchGuardTimer.restart();
        let handled = false;
        if (typeof storeRef.popUnifiedUndo === "function")
            handled = Boolean(storeRef.popUnifiedUndo());
        else if (typeof storeRef.undoLast === "function")
            handled = Boolean(storeRef.undoLast());
        if (!handled) {
            undoPatchGuardTimer.stop();
            root._expectingUndoPatch = false;
        }
        return handled;
    }

    function _applyLoadedContent(content, mtime, note, fromExternal) {
        const str = String(content ?? "");
        root._suppressEdit = true;
        root.docText = str;
        root.syncedMtime = Number(mtime ?? 0);
        root.docDirty = false;
        root.docHasConflict = false;
        root.docConflictContent = "";
        root.docError = "";
        root.syncLabel = note || "Saved";
        if (!root._userPickedMode)
            root.viewMode = root._shouldPreferReadMode(str) ? "read" : "edit";
        const ed = root.richEd;
        if (ed) {
            if (fromExternal && typeof ed.loadFromMarkdown === "function") {
                ed.loadFromMarkdown(str, true);
            } else {
                if (typeof ed.resetForDocument === "function")
                    ed.resetForDocument();
                ed.markdown = str;
            }
            root._syncRichEditorProps();
        }
        root._suppressEdit = false;
        const jumpLine = root._pendingJumpLine > 0
            ? root._pendingJumpLine
            : Number((root.view && root.view.line) ? root.view.line : 0);
        if (jumpLine > 0 && !fromExternal) {
            root._pendingJumpLine = 0;
            Qt.callLater(() => root._jumpToLine(jumpLine));
        }
    }

    function _refreshVersions() {
        const clean = String(root.docPath ?? "").trim();
        if (clean.length === 0 || !root._host || !root._hostConnected || typeof root._host.request !== "function") {
            root._docVersions = [];
            return;
        }
        const aliveRef = root._aliveRef;
        root._host.request({ op: "doc_versions_list", path: clean }, r => {
            if (!aliveRef.alive || !root || root.docPath !== clean)
                return;
            root._docVersions = Array.isArray(r && r.versions) ? r.versions : [];
        });
    }

    function _previewDocVersion(verNum) {
        const clean = String(root.docPath ?? "").trim();
        if (clean.length === 0 || !root._host || !root._hostConnected || typeof root._host.request !== "function")
            return;
        root._previewVersion = verNum;
        root._previewLoadedVersion = -1;
        root._previewLoading = true;
        root._previewContent = "";
        root._previewMeta = `Loading v${verNum}…`;
        const aliveRef = root._aliveRef;
        root._host.request({ op: "doc_version_get", path: clean, version: verNum }, r => {
            if (!aliveRef.alive || !root || root.docPath !== clean || root._previewVersion !== verNum)
                return;
            root._previewLoading = false;
            if (r && (r.ok || r.content !== undefined)) {
                root._previewContent = String(r.content ?? "");
                root._previewLoadedVersion = verNum;
                root._previewMeta = `v${verNum} · ${r.actor || "saved"}${r.label ? " · " + r.label : ""}`;
            } else {
                root._previewMeta = `Could not load v${verNum}`;
            }
        });
    }

    function _restorePreviewedVersion() {
        if (root._previewVersion < 0 || root._previewLoading || root._previewLoadedVersion !== root._previewVersion)
            return;
        const ver = root._previewVersion;
        root._applyLoadedContent(root._previewContent, root.syncedMtime, `Restored v${ver}`, false);
        root._editGen++;
        root.docDirty = true;
        root._previewVersion = -1;
        root._previewLoadedVersion = -1;
        root._previewLoading = false;
        root._versionsOpen = false;
        root.saveDocument(false);
        root.statusNotice(`Restored version v${ver}`);
    }

    function _handleDiskChanged() {
        const clean = String(root.docPath ?? "").trim();
        if (clean.length === 0 || root.docWriteInFlight)
            return;
        if (root._host && root._hostConnected && typeof root._host.request === "function") {
            const aliveRef = root._aliveRef;
            root._host.request({ op: "file_read", path: clean }, r => {
                if (!aliveRef.alive || !root || root.docPath !== clean)
                    return;
                if (!r || (r.ev !== "file_read" && r.ok !== true))
                    return;
                const incoming = String(r.content ?? "");
                const diskMtime = Number(r.mtime ?? 0);
                // Ignore self-autosave / own write echoes even if the user kept typing (docDirty === true).
                if ((diskMtime > 0 && root.syncedMtime > 0 && diskMtime <= root.syncedMtime)
                        || (root._hasWrittenOnce && incoming === root._lastWrittenText)) {
                    if (diskMtime > 0 && diskMtime > root.syncedMtime)
                        root.syncedMtime = diskMtime;
                    return;
                }
                if (root.docDirty && incoming !== root.docText) {
                    root.docConflictContent = incoming;
                    root.docConflictMtime = diskMtime;
                    root.docHasConflict = true;
                    root.syncLabel = "Changed on disk";
                } else if (incoming !== root.docText) {
                    root._applyLoadedContent(incoming, diskMtime, "Updated", true);
                    root._refreshVersions();
                } else if (diskMtime > 0) {
                    root.syncedMtime = diskMtime;
                }
            });
        } else {
            docDiskWatch.reload();
        }
    }

    function _saveDraftToDocuments() {
        if (!root._host || !root._hostConnected || typeof root._host.request !== "function") {
            root.statusNotice("Offline — reconnect to save to Documents.");
            return;
        }
        const docsDir = (root.store && typeof root.store.scopeDir === "function")
            ? root.store.scopeDir("documents", null)
            : ((root.store && root.store.home) ? `${root.store.home}/Documents` : `${Quickshell.env("HOME") || ""}/Documents`);
        const slug = String(root.docTitle || "note")
            .toLowerCase()
            .replace(/[^a-z0-9]+/g, "-")
            .replace(/^-+|-+$/g, "") || "note";
        const content = root.docText;
        const trySave = attempt => {
            if (!root || !root._host)
                return;
            const fname = attempt <= 1
                ? `${slug}.md`
                : (attempt <= 50 ? `${slug}-${attempt}.md` : `${slug}-${Date.now()}.md`);
            const dest = `${docsDir}/${fname}`;
            root._host.request({ op: "file_read", path: dest }, rd => {
                if (!root || !root._host)
                    return;
                if ((rd && (rd.ev === "file_read" || rd.ok === true)) && attempt <= 50) {
                    trySave(attempt + 1);
                    return;
                }
                root._host.request({
                    op: "file_write",
                    path: dest,
                    content: content,
                    create_dirs: true,
                    force: false,
                    actor: "you",
                    label: "Saved draft"
                }, r => {
                    if (!root)
                        return;
                    if ((r && (r.ev === "file_conflict" || r.conflict === true)) && attempt <= 50) {
                        trySave(attempt + 1);
                        return;
                    }
                    if (r && (r.ev === "file_written" || r.ok === true)) {
                        const savedPath = String(r.path || dest);
                        const newMtime = Number(r.mtime ?? 0);
                        root._lastWrittenText = content;
                        root._hasWrittenOnce = true;
                        root.syncedMtime = newMtime;
                        if (root.docText === content) {
                            root.docDirty = false;
                            root.syncLabel = "Saved";
                        } else {
                            root.docDirty = true;
                            root.syncLabel = "Unsaved";
                        }
                        // Promote draft path to saved path without triggering a redundant file_read reload.
                        root._suppressPathReload = true;
                        root.docPath = savedPath;
                        root._suppressPathReload = false;
                        root._syncRichEditorProps();
                        root._updateUndoStackMtime(savedPath, newMtime);
                        root._refreshVersions();
                        if (root.docDirty)
                            saveTimer.restart();
                        root.statusNotice(`Saved to Documents/${fname}`);
                    } else {
                        root.statusNotice(String((r && r.message) || "Could not save draft."));
                    }
                });
            });
        };
        trySave(1);
    }

    function _exportDocument(format) {
        root._exportOpen = false;
        const clean = String(root.docPath ?? "").trim();
        if (clean.length === 0) {
            root.statusNotice("Save this document to Documents first before exporting.");
            return;
        }
        if (format === "editor") {
            if (root._host && root._hostConnected && typeof root._host.request === "function") {
                root._host.request({ op: "open_in_editor", path: clean }, r => {
                    if (r && r.ok === true) {
                        if (root) root.statusNotice("Opened in editor");
                    } else {
                        Quickshell.execDetached([`${Directories.tacitBin}/code-open`, clean]);
                        if (root) root.statusNotice("Opened in editor");
                    }
                });
            } else {
                Quickshell.execDetached([`${Directories.tacitBin}/code-open`, clean]);
                root.statusNotice("Opened in editor");
            }
            return;
        }
        const ext = format === "docx" ? "docx" : (format === "pdf" ? "pdf" : "html");
        const dot = clean.lastIndexOf(".");
        const stem = dot > clean.lastIndexOf("/") ? clean.slice(0, dot) : clean;
        const dest = `${stem}.${ext}`;
        const runExport = () => {
            if (!root || !root._host)
                return;
            root._host.request({ op: "doc_export", path: clean, format: ext, dest: dest }, r => {
                if (!root)
                    return;
                if (r && (r.ok === true || r.ev === "doc_exported" || r.dest)) {
                    const outBase = String(r.dest || dest).split("/").pop();
                    root.statusNotice(`Exported ${outBase}`);
                } else {
                    root.statusNotice(String((r && r.message) || `Could not export .${ext}.`));
                }
            });
        };
        if (root._host && root._hostConnected && typeof root._host.request === "function") {
            if (root.docDirty || saveTimer.running) {
                saveTimer.stop();
                root.saveDocument(false, (ok, errMsg) => {
                    if (!ok) {
                        if (root) root.statusNotice(errMsg || `Could not save before exporting .${ext}.`);
                        return;
                    }
                    runExport();
                });
            } else {
                runExport();
            }
        } else {
            Quickshell.clipboardText = root.docText;
            root.statusNotice(`Copied text — reconnect to export .${ext}.`);
        }
    }

    function loadDocument(path) {
        const clean = String(path ?? "").trim();
        saveTimer.stop();
        root._userPickedMode = false;
        root._exportOpen = false;
        root._versionsOpen = false;
        root._previewVersion = -1;
        root._previewLoadedVersion = -1;
        root._previewLoading = false;
        root._docVersions = [];
        root._editGen = 0;
        root._lastWrittenText = "";
        root._hasWrittenOnce = false;
        root._expectingUndoPatch = false;
        undoPatchGuardTimer.stop();
        root.docDirty = false;
        root.docHasConflict = false;
        root.docConflictContent = "";
        root.docError = "";
        root.syncedMtime = 0;
        root.docWriteInFlight = false;

        const seedMd = root.markdown.length > 0 ? root.markdown : root.initialMarkdown;
        if (clean.length === 0) {
            root._applyLoadedContent(seedMd, 0, seedMd.length > 0 ? "Draft" : "New note", false);
            return;
        }
        root.syncLabel = "Loading…";
        if (root._host && root._hostConnected && typeof root._host.request === "function") {
            const aliveRef = root._aliveRef;
            root._host.request({ op: "file_read", path: clean }, r => {
                if (!aliveRef.alive || !root || root.docPath !== clean)
                    return;
                if (r && (r.ev === "file_read" || r.ok === true)) {
                    root._applyLoadedContent(r.content ?? "", r.mtime ?? 0, "Saved", false);
                    root._refreshVersions();
                } else {
                    const msg = String((r && r.message) || "");
                    if (/no such file|not found|enoent/i.test(msg)) {
                        root._applyLoadedContent(seedMd, 0, "New note", false);
                    } else {
                        root.docError = msg.length > 0 ? msg : "Could not open this document.";
                        root.syncLabel = "";
                    }
                }
            });
        } else {
            diskFallback.path = clean;
            diskFallback.reload();
        }
    }

    function saveDocument(forceWrite, callback) {
        const clean = String(root.docPath ?? "").trim();
        if (clean.length === 0) {
            if (typeof callback === "function") callback(false, "No file path yet.");
            return false;
        }
        if (!root._host || !root._hostConnected || typeof root._host.request !== "function") {
            root.docDirty = true;
            root.syncLabel = "Offline · Unsaved";
            if (typeof callback === "function") callback(false, "Offline — reconnect to save.");
            return false;
        }
        const sentGen = root._editGen;
        const payload = root.docText;
        const expMtime = forceWrite ? 0 : root.syncedMtime;
        const ed = root.richEd;
        const deltaLabel = (ed && ed.userEditDelta) ? String(ed.userEditDelta).slice(0, 48) : "Edited document";
        root.docWriteInFlight = true;
        root.syncLabel = "Saving…";
        const aliveRef = root._aliveRef;
        root._host.request({
            op: "file_write",
            path: clean,
            content: payload,
            create_dirs: true,
            expected_mtime: expMtime,
            force: Boolean(forceWrite),
            actor: "you",
            label: deltaLabel
        }, r => {
            if (!aliveRef.alive || !root || root.docPath !== clean)
                return;
            root.docWriteInFlight = false;
            if (r && (r.ev === "file_written" || r.ok === true)) {
                const newMtime = Number(r.mtime ?? 0);
                if (newMtime > 0)
                    root.syncedMtime = newMtime;
                root._lastWrittenText = payload;
                root._hasWrittenOnce = true;
                root.docHasConflict = false;
                root.docConflictContent = "";
                if (root._editGen === sentGen) {
                    root.docDirty = false;
                    root.syncLabel = "Saved";
                    if (root.richEd)
                        root.richEd.humanLockedUids = ({});
                } else {
                    root.docDirty = true;
                    root.syncLabel = "Unsaved";
                    saveTimer.restart();
                }
                root._updateUndoStackMtime(clean, newMtime);
                root._syncRichEditorProps();
                root._refreshVersions();
                if (typeof callback === "function") callback(true, "");
            } else if (r && (r.ev === "file_conflict" || r.conflict === true)) {
                root.docConflictContent = String(r.disk_content ?? "");
                root.docConflictMtime = Number(r.disk_mtime ?? 0);
                root.docHasConflict = true;
                root.syncLabel = "Changed on disk";
                if (typeof callback === "function") callback(false, "Changed on disk");
            } else {
                root.syncLabel = "Save failed";
                const err = String((r && r.message) || "Could not save changes.");
                root.statusNotice(err);
                if (typeof callback === "function") callback(false, err);
            }
        });
        return true;
    }

    function flushPendingSave() {
        saveTimer.stop();
        if (root.docDirty && root.docPath.length > 0)
            return root.saveDocument(false);
        return true;
    }

    FileView {
        id: docDiskWatch
        path: root.visible && root.docPath.length > 0 ? root.docPath : ""
        watchChanges: true
        printErrors: false
        onFileChanged: root._handleDiskChanged()
        onLoaded: {
            if (!root._hostConnected && !root.docDirty && root.docPath.length > 0) {
                const incoming = text();
                if (incoming !== root.docText)
                    root._applyLoadedContent(incoming, 0, "Updated", true);
            }
        }
    }

    FileView {
        id: diskFallback
        watchChanges: false
        onLoaded: {
            if (root.docPath.length > 0 && !root._hostConnected)
                root._applyLoadedContent(text(), 0, "Read only (offline)", false);
        }
        onLoadFailed: {
            if (root.docPath.length > 0 && !root._hostConnected) {
                const seedMd = root.markdown.length > 0 ? root.markdown : root.initialMarkdown;
                root._applyLoadedContent(seedMd, 0, "New note", false);
            }
        }
    }

    Timer {
        id: saveTimer
        interval: 1200
        repeat: false
        onTriggered: {
            if (root.docDirty && root.docPath.length > 0)
                root.saveDocument(false);
        }
    }

    Timer {
        id: copyResetTimer
        interval: 1500
        repeat: false
        onTriggered: root._copied = false
    }

    Timer {
        id: undoPatchGuardTimer
        interval: 3500
        repeat: false
        onTriggered: root._expectingUndoPatch = false
    }

    Shortcut {
        sequence: "Ctrl+S"
        enabled: root.visible && root.docPath.length > 0
        onActivated: {
            saveTimer.stop();
            root.saveDocument(false);
        }
    }

    Component.onCompleted: {
        root._ready = true;
        if (root.view && Number(root.view.line || 0) > 0)
            root._pendingJumpLine = Number(root.view.line);
        root.loadDocument(root.docPath);
    }
    onViewChanged: {
        const line = Number((root.view && root.view.line) ? root.view.line : 0);
        if (line > 0) {
            if (root._ready && root.docText.length > 0 && String((root.view && root.view.path) || "") === root.docPath) {
                Qt.callLater(() => root._jumpToLine(line));
            } else {
                root._pendingJumpLine = line;
            }
        }
    }
    onDocPathChanged: {
        if (!root._ready || root._suppressPathReload)
            return;
        root.loadDocument(root.docPath);
    }
    onViewModeChanged: {
        if (root.viewMode === "edit")
            root._everEdited = true;
    }
    onMarkdownChanged: {
        if (root.docPath.length === 0 && root.markdown.length > 0 && root.markdown !== root.docText)
            root._applyLoadedContent(root.markdown, 0, "Draft", false);
    }
    onDocTitleChanged: root._syncRichEditorProps()
    Component.onDestruction: {
        if (root._aliveRef)
            root._aliveRef.alive = false;
        root.flushPendingSave();
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        // Compact toolbar: Read | Edit toggle + edit tools + Versions + Export + Copy + Save
        RowLayout {
            Layout.fillWidth: true
            spacing: 4

            S.TSegmented {
                model: ["Read", "Edit"]
                currentIndex: root.viewMode === "read" ? 0 : 1
                onActivated: idx => {
                    root._userPickedMode = true;
                    root.viewMode = idx === 0 ? "read" : "edit";
                }
            }

            S.TButton {
                visible: root.viewMode === "edit"
                variant: root._activeTool === "outline" ? "elevated" : "word"
                compact: true
                icon: "toc"
                text: root._compactToolbar ? "" : "Outline"
                tooltip: "Outline"
                onClicked: root._toggleTool("outline")
            }

            S.TButton {
                visible: root.viewMode === "edit"
                variant: root._activeTool === "insert" ? "elevated" : "word"
                compact: true
                icon: "add"
                text: root._compactToolbar ? "" : "Block"
                tooltip: "Insert block"
                onClicked: root._toggleTool("insert")
            }

            S.TButton {
                visible: root.viewMode === "edit"
                variant: root._activeTool === "find" ? "elevated" : "word"
                compact: true
                icon: "search"
                text: root._compactToolbar ? "" : "Find"
                tooltip: "Find and replace (Ctrl+F)"
                onClicked: root._toggleTool("find")
            }

            S.TButton {
                visible: root.viewMode === "edit" && root._commentCount > 0
                variant: root._activeTool === "comments" ? "elevated" : "word"
                compact: true
                icon: "comment"
                text: root._compactToolbar ? "" : ("Comments (" + root._commentCount + ")")
                tooltip: "Comments"
                onClicked: root._toggleTool("comments")
            }

            Item { Layout.fillWidth: true }

            S.TText {
                visible: root._wordCount > 0 && !root._compactToolbar
                text: (root._wordCount === 1 ? "1 word" : (root._wordCount + " words")) + (root.syncLabel.length > 0 ? " ·" : "")
                textFormat: Text.PlainText
                role: "meta"
                size: 13
                wght: 440
                ink: "meta"
                tabular: true
            }

            S.TText {
                visible: root.syncLabel.length > 0
                text: root.syncLabel
                textFormat: Text.PlainText
                role: "meta"
                size: 13
                wght: 480
                ink: root.docHasConflict ? "attention" : (root.docDirty ? "sec" : "meta")
            }

            S.TButton {
                visible: root.docPath.length > 0 && root._docVersions.length > 0
                variant: root._versionsOpen ? "elevated" : "word"
                compact: true
                icon: "history"
                text: root._compactToolbar ? "" : "Versions"
                tooltip: "Earlier versions"
                onClicked: {
                    root._versionsOpen = !root._versionsOpen;
                    if (root._versionsOpen) {
                        root._exportOpen = false;
                        root._refreshVersions();
                    }
                }
            }

            S.TButton {
                visible: root.docPath.length > 0 && root.docText.length > 0
                variant: root._exportOpen ? "elevated" : "word"
                compact: true
                icon: "ios_share"
                text: root._compactToolbar ? "" : "Export"
                tooltip: "Export or open in editor"
                onClicked: {
                    root._exportOpen = !root._exportOpen;
                    if (root._exportOpen)
                        root._versionsOpen = false;
                }
            }

            S.TButton {
                visible: root.docPath.length === 0 && root.docText.trim().length > 0
                variant: "elevated"
                compact: true
                icon: "save"
                text: root._compactToolbar ? "Save…" : "Save to Documents…"
                tooltip: "Save draft to Documents"
                onClicked: root._saveDraftToDocuments()
            }

            S.TButton {
                visible: root.docText.length > 0
                variant: "word"
                compact: true
                icon: root._copied ? "check" : "content_copy"
                text: root._compactToolbar ? "" : (root._copied ? "Copied" : "Copy")
                tooltip: "Copy document"
                onClicked: {
                    Quickshell.clipboardText = root.docText;
                    root._copied = true;
                    copyResetTimer.restart();
                }
            }

            S.TButton {
                visible: root.docPath.length > 0 && root.viewMode === "edit"
                enabled: root.docDirty && !root.docWriteInFlight
                variant: root.docDirty ? "elevated" : "word"
                compact: true
                icon: "save"
                text: root._compactToolbar ? "" : "Save"
                tooltip: "Save changes (Ctrl+S)"
                onClicked: {
                    saveTimer.stop();
                    root.saveDocument(false);
                }
            }
        }

        // Compact Export drawer
        Rectangle {
            visible: root._exportOpen
            Layout.fillWidth: true
            implicitHeight: exportFlow.implicitHeight + 16
            radius: S.DS.rCard
            color: S.DS.washTray

            Flow {
                id: exportFlow
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 10; rightMargin: 10 }
                spacing: 6

                S.TButton {
                    compact: true
                    variant: "subtle"
                    icon: "picture_as_pdf"
                    text: "Export PDF"
                    onClicked: root._exportDocument("pdf")
                }
                S.TButton {
                    compact: true
                    variant: "subtle"
                    icon: "description"
                    text: "Export Word (.docx)"
                    onClicked: root._exportDocument("docx")
                }
                S.TButton {
                    compact: true
                    variant: "subtle"
                    icon: "code"
                    text: "Export HTML"
                    onClicked: root._exportDocument("html")
                }
                S.TButton {
                    compact: true
                    variant: "word"
                    icon: "open_in_new"
                    text: "Open in editor"
                    onClicked: root._exportDocument("editor")
                }
            }
        }

        // Versions drawer (only shown when earlier versions exist and toggled)
        Rectangle {
            visible: root._versionsOpen && root._docVersions.length > 0
            Layout.fillWidth: true
            implicitHeight: versionsCol.implicitHeight + 16
            radius: S.DS.rCard
            color: S.DS.washTray

            ColumnLayout {
                id: versionsCol
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 10; rightMargin: 10 }
                spacing: 8

                Flow {
                    Layout.fillWidth: true
                    spacing: 6

                    Repeater {
                        model: root._versionsOpen ? root._docVersions.slice(-8) : []
                        delegate: S.TButton {
                            required property var modelData
                            readonly property int verNum: Number(modelData.version ?? modelData.v ?? 0)
                            compact: true
                            variant: root._previewVersion === verNum ? "primary" : "subtle"
                            text: "v" + verNum + (modelData.label ? (" · " + String(modelData.label).slice(0, 20)) : "")
                            onClicked: root._previewDocVersion(verNum)
                        }
                    }
                }

                RowLayout {
                    visible: root._previewVersion >= 0
                    Layout.fillWidth: true
                    spacing: 8

                    S.TText {
                        Layout.fillWidth: true
                        text: root._previewMeta.length > 0 ? root._previewMeta : ("Version v" + root._previewVersion)
                        role: "meta"
                        size: 13
                        ink: "sec"
                        elide: Text.ElideRight
                    }

                    S.TButton {
                        compact: true
                        variant: "primary"
                        text: root._previewLoading ? "Loading…" : "Restore"
                        enabled: !root._previewLoading && root._previewVersion >= 0 && root._previewLoadedVersion === root._previewVersion
                        onClicked: root._restorePreviewedVersion()
                    }

                    S.TButton {
                        compact: true
                        variant: "word"
                        text: "Close"
                        onClicked: {
                            root._previewVersion = -1;
                            root._previewLoadedVersion = -1;
                            root._previewLoading = false;
                        }
                    }
                }
            }
        }

        // Disk conflict recovery bar
        Rectangle {
            visible: root.docHasConflict
            Layout.fillWidth: true
            Layout.preferredHeight: visible ? Math.max(40, conflictRow.implicitHeight + 12) : 0
            radius: S.DS.rControl
            color: Qt.alpha(S.DS.attention, 0.14)

            RowLayout {
                id: conflictRow
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 8
                spacing: 8

                S.TText {
                    Layout.fillWidth: true
                    text: "This document changed elsewhere while you were editing."
                    textFormat: Text.PlainText
                    role: "meta"
                    size: 13
                    wght: 480
                    ink: "main"
                    wrapMode: Text.WordWrap
                }

                S.TButton {
                    variant: "elevated"
                    compact: true
                    text: "Reload"
                    onClicked: root._applyLoadedContent(root.docConflictContent, root.docConflictMtime, "Reloaded", false)
                }

                S.TButton {
                    variant: "primary"
                    compact: true
                    text: "Keep mine"
                    onClicked: root.saveDocument(true)
                }
            }
        }

        // Honest error fallback
        S.TEmptyState {
            visible: root.docError.length > 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            icon: "description"
            title: root.docTitle
            message: root.docError
        }

        // Formatted GFM Markdown Reading View (prose, horizontally scrollable tables, syntax-highlighted code)
        Item {
            visible: root.docError.length === 0 && root.viewMode === "read"
            Layout.fillWidth: true
            Layout.fillHeight: true

            Flickable {
                id: readFlick
                anchors.fill: parent
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                contentWidth: width
                contentHeight: readCol.implicitHeight + 36
                ScrollBar.vertical: StyledScrollBar {}

            Column {
                id: readCol
                x: Math.max(4, Math.round((readFlick.width - width) * 0.5))
                y: 6
                width: Math.min(720, Math.max(220, readFlick.width - 12))
                spacing: 12

                Repeater {
                    id: readRep
                    model: root._readSegments

                    delegate: Item {
                        id: rSeg
                        required property var modelData
                        readonly property bool isCode: Boolean(modelData && modelData.kind === "code")
                        readonly property bool isTable: Boolean(modelData && modelData.kind === "table")
                        width: readCol.width
                        implicitWidth: width
                        height: rSeg.isCode ? rCodeLoader.implicitHeight
                              : rSeg.isTable ? rTableLoader.implicitHeight
                              : rProse.height
                        implicitHeight: height

                        TextEdit {
                            id: rProse
                            visible: !rSeg.isCode && !rSeg.isTable
                            width: rSeg.width
                            height: visible ? Math.max(20, Math.ceil(contentHeight)) : 0
                            readOnly: true
                            selectByMouse: true
                            activeFocusOnTab: false
                            renderType: Text.NativeRendering
                            font.hintingPreference: Font.PreferNoHinting
                            text: visible ? Md.toHtml(String(rSeg.modelData.content ?? ""), root._mdTokens) : ""
                            textFormat: TextEdit.RichText
                            color: S.DS.inkMain
                            selectionColor: Qt.alpha(S.DS.accent, 0.28)
                            selectedTextColor: S.DS.inkMain
                            readonly property int _px: Math.max(13, Math.round(14 * S.DS.fontScale))
                            font.family: S.DS.fontMain
                            font.pixelSize: _px
                            font.letterSpacing: S.DS.darkOpticalTracking(_px)
                            wrapMode: TextEdit.Wrap
                            onLinkActivated: link => root._openMarkdownLink(link)

                            MouseArea {
                                anchors.fill: parent
                                acceptedButtons: Qt.NoButton
                                hoverEnabled: true
                                cursorShape: rProse.hoveredLink !== "" ? Qt.PointingHandCursor : Qt.IBeamCursor
                            }
                        }

                        Loader {
                            id: rTableLoader
                            active: rSeg.isTable
                            width: rSeg.width
                            height: item ? item.implicitHeight : 0
                            sourceComponent: Component {
                                Item {
                                    id: tblCard
                                    readonly property var tblHeaders: root._toList(rSeg.modelData ? rSeg.modelData.headers : null)
                                    readonly property var tblAligns: root._toList(rSeg.modelData ? rSeg.modelData.alignments : null)
                                    readonly property var tblRows: root._toList(rSeg.modelData ? rSeg.modelData.rows : null)
                                    readonly property var colWidths: root._computeTableColWidths(tblHeaders, tblRows, rSeg.width)
                                    readonly property real innerWidth: {
                                        let sum = 20 + Math.max(0, colWidths.length - 1) * 12;
                                        for (let c = 0; c < colWidths.length; c++) sum += Number(colWidths[c] || 96);
                                        return Math.max(rSeg.width, sum);
                                    }
                                    width: rSeg.width
                                    implicitHeight: tblFlick.implicitHeight + 2
                                    height: implicitHeight

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: S.DS.rCard
                                        color: S.DS.washWell
                                    }

                                    Flickable {
                                        id: tblFlick
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        implicitHeight: tblCol.implicitHeight + (contentWidth > width ? 10 : 2)
                                        height: implicitHeight
                                        contentWidth: tblCard.innerWidth
                                        contentHeight: tblCol.implicitHeight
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
                                            id: tblCol
                                            width: tblCard.innerWidth
                                            spacing: 0

                                            // Header row
                                            Rectangle {
                                                width: tblCol.width
                                                height: hdrGridRow.implicitHeight + 16
                                                color: S.DS.washTray

                                                Row {
                                                    id: hdrGridRow
                                                    x: 10
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    spacing: 12

                                                    Repeater {
                                                        model: tblCard.tblHeaders
                                                        delegate: TextEdit {
                                                            id: tblHdrCell
                                                            required property var modelData
                                                            required property int index
                                                            readonly property string colAlign: String(tblCard.tblAligns[index] ?? "left")
                                                            width: Number(tblCard.colWidths[index] ?? 96)
                                                            height: Math.max(18, Math.ceil(contentHeight))
                                                            readOnly: true
                                                            selectByMouse: true
                                                            activeFocusOnTab: false
                                                            text: Md.toInlineHtml(String(modelData ?? ""), root._mdTokens)
                                                            textFormat: TextEdit.RichText
                                                            renderType: Text.NativeRendering
                                                            readonly property int _px: Math.max(13, Math.round(13 * S.DS.fontScale))
                                                            font.family: S.DS.fontMain
                                                            font.pixelSize: _px
                                                            font.weight: Font.DemiBold
                                                            font.letterSpacing: S.DS.darkOpticalTracking(_px)
                                                            font.features: ({ "tnum": 1 })
                                                            color: S.DS.inkMain
                                                            selectionColor: Qt.alpha(S.DS.accent, 0.28)
                                                            selectedTextColor: S.DS.inkMain
                                                            wrapMode: TextEdit.Wrap
                                                            horizontalAlignment: colAlign === "right" ? TextEdit.AlignRight
                                                                : (colAlign === "center" ? TextEdit.AlignHCenter : TextEdit.AlignLeft)
                                                            onLinkActivated: link => root._openMarkdownLink(link)

                                                            MouseArea {
                                                                anchors.fill: parent
                                                                acceptedButtons: Qt.NoButton
                                                                hoverEnabled: true
                                                                cursorShape: tblHdrCell.hoveredLink !== "" ? Qt.PointingHandCursor : Qt.IBeamCursor
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            // Data rows
                                            Repeater {
                                                model: tblCard.tblRows
                                                delegate: Rectangle {
                                                    id: tblDataRow
                                                    required property var modelData
                                                    required property int index
                                                    width: tblCol.width
                                                    height: dataGridRow.implicitHeight + 14
                                                    color: (index % 2 === 1) ? S.DS.washTray : "transparent"

                                                    Row {
                                                        id: dataGridRow
                                                        x: 10
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        spacing: 12

                                                        Repeater {
                                                            model: root._toList(tblDataRow.modelData)
                                                            delegate: TextEdit {
                                                                id: tblDataCell
                                                                required property var modelData
                                                                required property int index
                                                                readonly property string colAlign: String(tblCard.tblAligns[index] ?? "left")
                                                                width: Number(tblCard.colWidths[index] ?? 96)
                                                                height: Math.max(18, Math.ceil(contentHeight))
                                                                readOnly: true
                                                                selectByMouse: true
                                                                activeFocusOnTab: false
                                                                text: Md.toInlineHtml(String(modelData ?? ""), root._mdTokens)
                                                                textFormat: TextEdit.RichText
                                                                renderType: Text.NativeRendering
                                                                readonly property int _px: Math.max(13, Math.round(13.5 * S.DS.fontScale))
                                                                font.family: S.DS.fontMain
                                                                font.pixelSize: _px
                                                                font.letterSpacing: S.DS.darkOpticalTracking(_px)
                                                                font.features: ({ "tnum": 1 })
                                                                color: S.DS.inkSec
                                                                selectionColor: Qt.alpha(S.DS.accent, 0.28)
                                                                selectedTextColor: S.DS.inkMain
                                                                wrapMode: TextEdit.Wrap
                                                                horizontalAlignment: colAlign === "right" ? TextEdit.AlignRight
                                                                    : (colAlign === "center" ? TextEdit.AlignHCenter : TextEdit.AlignLeft)
                                                                onLinkActivated: link => root._openMarkdownLink(link)

                                                                MouseArea {
                                                                    anchors.fill: parent
                                                                    acceptedButtons: Qt.NoButton
                                                                    hoverEnabled: true
                                                                    cursorShape: tblDataCell.hoveredLink !== "" ? Qt.PointingHandCursor : Qt.IBeamCursor
                                                                }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    Rectangle {
                                        visible: tblFlick.contentWidth > tblFlick.width + 2 && tblFlick.contentX > 2
                                        anchors.left: tblFlick.left
                                        anchors.leftMargin: 1
                                        anchors.top: tblFlick.top
                                        anchors.topMargin: 1
                                        anchors.bottom: tblFlick.bottom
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
                                        visible: tblFlick.contentWidth > tblFlick.width + 2 && (tblFlick.contentX + tblFlick.width) < (tblFlick.contentWidth - 2)
                                        anchors.right: tblFlick.right
                                        anchors.rightMargin: 1
                                        anchors.top: tblFlick.top
                                        anchors.topMargin: 1
                                        anchors.bottom: tblFlick.bottom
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
                            id: rCodeLoader
                            active: rSeg.isCode
                            width: rSeg.width
                            sourceComponent: Component {
                                ClaudeRoot.CodeBlock {
                                    width: rSeg.width
                                    lang: rSeg.modelData ? String(rSeg.modelData.lang ?? "") : ""
                                    code: rSeg.modelData ? String(rSeg.modelData.content ?? "") : ""
                                }
                            }
                        }
                    }
                }
            }
            }

            Rectangle {
                visible: S.DS.glassMode === "solid" && readFlick.contentY > 2
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                height: 20
                z: 4
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Qt.alpha(S.DS.baseWarm, 0.94) }
                    GradientStop { position: 1.0; color: "transparent" }
                }
            }

            Rectangle {
                visible: S.DS.glassMode === "solid" && (readFlick.contentHeight - readFlick.height - readFlick.contentY) > 2
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 20
                z: 4
                gradient: Gradient {
                    GradientStop { position: 0.0; color: "transparent" }
                    GradientStop { position: 1.0; color: Qt.alpha(S.DS.baseWarm, 0.94) }
                }
            }
        }

        // Rich Block-Based WYSIWYG Editor (lazy until Edit mode is entered, kept loaded after first edit)
        Loader {
            id: richEdLoader
            visible: root.docError.length === 0 && root.viewMode === "edit"
            Layout.fillWidth: true
            Layout.fillHeight: true
            active: root.docError.length === 0 && (root.viewMode === "edit" || root._everEdited)
            asynchronous: false
            sourceComponent: Component { AssistantParent.RichDocEditor {} }
            onLoaded: {
                root._syncRichEditorProps();
                if (item && root.docText.length > 0) {
                    root._suppressEdit = true;
                    item.markdown = root.docText;
                    root._suppressEdit = false;
                }
            }
        }
    }

    Connections {
        target: root.store || root.model
        ignoreUnknownSignals: true

        function onDocContentPatched(path, content, mtime) {
            if (root.docPath.length === 0 || String(path ?? "") !== root.docPath)
                return;
            if (content === undefined || content === null)
                return;
            const incoming = String(content);
            const diskMtime = Number(mtime ?? 0);
            const wasUndo = root._expectingUndoPatch;
            undoPatchGuardTimer.stop();
            root._expectingUndoPatch = false;

            // Guard against stale or duplicate patches.
            if (diskMtime > 0 && root.syncedMtime > 0 && diskMtime < root.syncedMtime)
                return;
            if (diskMtime > 0 && root.syncedMtime > 0 && diskMtime === root.syncedMtime && incoming === root.docText)
                return;

            if (incoming === root.docText) {
                if (diskMtime > 0 && diskMtime >= root.syncedMtime) {
                    root.syncedMtime = diskMtime;
                    root._lastWrittenText = incoming;
                    root._hasWrittenOnce = true;
                    root._updateUndoStackMtime(root.docPath, diskMtime);
                    root._syncRichEditorProps();
                }
                return;
            }

            if (root.docDirty && !wasUndo) {
                root.docConflictContent = incoming;
                root.docConflictMtime = diskMtime;
                root.docHasConflict = true;
                root.syncLabel = "Changed on disk";
            } else {
                saveTimer.stop();
                root._lastWrittenText = incoming;
                root._hasWrittenOnce = true;
                root._applyLoadedContent(incoming, diskMtime, wasUndo ? "Put back" : "Updated", !wasUndo);
                if (diskMtime > 0)
                    root._updateUndoStackMtime(root.docPath, diskMtime);
                root._refreshVersions();
            }
        }
    }

    Connections {
        target: root.richEd
        ignoreUnknownSignals: true

        function onEdited(newMd) {
            if (root._suppressEdit)
                return;
            root._editGen++;
            root.docText = newMd;
            root.docDirty = true;
            root.syncLabel = "Unsaved";
            if (root.docPath.length > 0)
                saveTimer.restart();
        }
        function onSaveRequested() {
            saveTimer.stop();
            root.saveDocument(false);
        }
        function onUndoRequested() {
            root._triggerUnifiedUndo();
        }
        function onLocusRequested(locus, pt, h, kb) {
            const ed = root.richEd;
            const mapped = (ed && typeof ed.mapToItem === "function")
                ? ed.mapToItem(root, pt.x, pt.y)
                : pt;
            root.locusRequested(locus, mapped, h, kb);
        }
        function onStatusNotice(msg) {
            root.statusNotice(msg);
        }
    }
}
