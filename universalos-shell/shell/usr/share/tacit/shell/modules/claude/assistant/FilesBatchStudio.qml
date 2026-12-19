import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S
import ".."

/**
 * Workspace 5: Native File Organizer (`kind: "files"`).
 * - Clean breadcrumb bar (`↑ Home › Downloads`), icon-only List/Grid toggle, quiet `Organize` drawer.
 * - Quiet summary strip (`2 items · 1 document, 1 app installer`) + borderless inline search.
 * - `Organize` drawer holds Rename all (`Date` / `Where from` / `Name` + Tab preview), Group by source, Find duplicates.
 * - Kind-specific icons per row (document, app installer, image, table, folder), `kind · size` meta, quiet hover actions (`Preview`, `Ask`),
 *   contiguous selection wash, inline Space preview, folder overview + file summary card, and atomic `files_apply_batch` + 1-click `Put back`.
 */
Item {
    id: filesRoot

    // Read-only local provenance index (never imports qs.services / Origins singleton)
    Provenance { id: localProvenance }
    property var _originCache: ({})
    property bool _originRefreshQueued: false

    function _scheduleOriginRefresh() {
        if (filesRoot._originRefreshQueued) return;
        filesRoot._originRefreshQueued = true;
        Qt.callLater(() => {
            if (!filesRoot) return;
            filesRoot._originRefreshQueued = false;
            filesRoot.refreshOriginCache();
        });
    }

    function refreshOriginCache() {
        const src = Array.isArray(filesRoot.rawEntries) ? filesRoot.rawEntries : [];
        const prev = filesRoot._originCache || {};
        const next = {};
        let changed = false;
        for (let i = 0; i < src.length; i++) {
            const e = src[i];
            if (!e || !e.path || (e.origin && String(e.origin).length > 0)) continue;
            const p = String(e.path);
            const line = localProvenance.describe(p) || "";
            let label = "";
            if (line.length > 0) {
                const dash = line.indexOf(" — ");
                label = dash >= 0 ? line.slice(dash + 3) : line;
            }
            if (label.length > 0) {
                next[p] = label;
                if (prev[p] !== label) changed = true;
            } else if (prev[p] !== undefined) {
                changed = true;
            }
        }
        if (!changed && Object.keys(next).length === Object.keys(prev).length) return;
        filesRoot._originCache = next;
    }

    onRawEntriesChanged: filesRoot._scheduleOriginRefresh()

    Connections {
        target: localProvenance
        function onOriginsIndexChanged() {
            if (localProvenance.originsIndex === null) filesRoot._scheduleOriginRefresh();
        }
        function onDownloadsIndexChanged() {
            if (localProvenance.downloadsIndex === null) filesRoot._scheduleOriginRefresh();
        }
    }

    property var model: null
    property var view: null
    property var savedState: null
    property real bottomInset: 0
    property bool syncingView: false
    property bool _emittingSnapshot: false
    property var _lastEmittedSnapshot: null
    property real _pendingScrollY: -1
    property string _syncedViewKey: ""

    property string dirPath: ""
    property string parentPath: ""
    property var entries: []
    property bool truncated: false
    property string errorText: ""

    property int viewMode: 0              // 0=List, 1=Grid, 2=Where from, 3=Already exists
    property bool organizeOpen: false
    property string searchQuery: ""
    property var selectedPaths: ({})
    property int lastClickedIdx: -1
    property string peekPath: ""

    // Batch Rename Builder state
    property bool renameOpen: false
    property bool tokDate: true
    property bool tokOrigin: true
    property bool tokTitle: true
    property bool patternAccepted: false
    property string conflictPolicy: "ask" // "ask" | "keep_both" | "skip"

    property var lastBatchUndo: null
    property bool applyingBatch: false
    property bool moveDrawerOpen: false
    property string moveTargetFolder: ""
    property bool trashingBatch: false
    property var _pendingTrashPaths: []

    readonly property bool isResultsMode: filesRoot.view?.mode === "results"
    readonly property var rawEntries: filesRoot.isResultsMode ? (filesRoot.view?.entries ?? []) : filesRoot.entries
    readonly property color warnTint: ColorUtils.mix(S.DS.accent, S.DS.risk, 0.72)
    readonly property color warnWash: Qt.rgba(warnTint.r, warnTint.g, warnTint.b, 0.10)
    readonly property color accentSelection: Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.28)

    signal statusNotice(string message)
    signal locusRequested(var locusObj, point anchorPt, real anchorH, bool byKeyboard)
    signal stateSnapshotChanged(var snapshot)

    function filesStateKey(v) {
        if (!v || typeof v !== "object") return "";
        const path = String(v.path ?? "").trim();
        const mode = String(v.mode ?? v.view ?? "").trim();
        const sess = String(v.session ?? "").trim();
        return `${path}::${mode}::${sess}`;
    }

    function emitStateSnapshot() {
        if (filesRoot.syncingView || !filesRoot.view) return;
        const activeScrollY = filesRoot.viewMode === 1 ? filesGrid.contentY : filesList.contentY;
        const snap = {
            key: filesRoot.filesStateKey(filesRoot.view),
            path: filesRoot.dirPath,
            viewMode: filesRoot.viewMode,
            searchQuery: filesRoot.searchQuery,
            organizeOpen: filesRoot.organizeOpen,
            renameOpen: filesRoot.renameOpen,
            tokDate: filesRoot.tokDate,
            tokOrigin: filesRoot.tokOrigin,
            tokTitle: filesRoot.tokTitle,
            patternAccepted: filesRoot.patternAccepted,
            conflictPolicy: filesRoot.conflictPolicy,
            selectedPaths: Object.assign({}, filesRoot.selectedPaths || {}),
            peekPath: filesRoot.peekPath,
            lastClickedIdx: filesRoot.lastClickedIdx,
            scrollY: Math.round(activeScrollY)
        };
        filesRoot._lastEmittedSnapshot = snap;
        filesRoot._emittingSnapshot = true;
        try {
            filesRoot.stateSnapshotChanged(snap);
        } finally {
            filesRoot._emittingSnapshot = false;
        }
    }

    function _applyPendingScroll() {
        if (filesRoot._pendingScrollY < 0)
            return;
        const targetY = filesRoot._pendingScrollY;
        Qt.callLater(() => {
            if (!filesRoot)
                return;
            const flick = filesRoot.viewMode === 1 ? filesGrid : filesList;
            if (!flick)
                return;
            const maxY = Math.max(0, flick.contentHeight - flick.height);
            flick.contentY = Math.max(0, Math.min(maxY, targetY));
            if (maxY > 0 || targetY === 0)
                filesRoot._pendingScrollY = -1;
        });
    }

    Timer {
        id: filesScrollSaveTimer
        interval: 220
        repeat: false
        onTriggered: if (!filesRoot.syncingView) filesRoot.emitStateSnapshot()
    }

    onViewModeChanged: if (!filesRoot.syncingView) filesRoot.emitStateSnapshot()
    onSearchQueryChanged: if (!filesRoot.syncingView) filesRoot.emitStateSnapshot()
    onSelectedPathsChanged: if (!filesRoot.syncingView) filesRoot.emitStateSnapshot()
    onRenameOpenChanged: if (!filesRoot.syncingView) filesRoot.emitStateSnapshot()
    onOrganizeOpenChanged: if (!filesRoot.syncingView) filesRoot.emitStateSnapshot()
    onConflictPolicyChanged: if (!filesRoot.syncingView) filesRoot.emitStateSnapshot()
    onTokDateChanged: if (!filesRoot.syncingView) filesRoot.emitStateSnapshot()
    onTokOriginChanged: if (!filesRoot.syncingView) filesRoot.emitStateSnapshot()
    onTokTitleChanged: if (!filesRoot.syncingView) filesRoot.emitStateSnapshot()
    onPatternAcceptedChanged: if (!filesRoot.syncingView) filesRoot.emitStateSnapshot()
    onPeekPathChanged: if (!filesRoot.syncingView) filesRoot.emitStateSnapshot()

    function fileExt(p) {
        const name = String(p ?? "").split("/").pop() || "";
        const i = name.lastIndexOf(".");
        return i >= 0 ? name.slice(i + 1).toLowerCase() : "";
    }

    function fileStem(name) {
        const s = String(name ?? "");
        const i = s.lastIndexOf(".");
        return i > 0 ? s.slice(0, i) : s;
    }

    function isInlineTextPath(p) {
        const e = filesRoot.fileExt(p);
        return ["", "txt", "md", "markdown", "org", "rst", "js", "ts", "tsx", "jsx", "mjs", "py", "rs", "go",
            "qml", "json", "yaml", "yml", "toml", "sh", "css", "html", "xml", "sql", "csv", "tsv", "log"].includes(e);
    }

    function fileCategory(entry) {
        if (entry?.is_dir) return "folder";
        if (entry?.is_image) return "image";
        const e = String(entry?.ext ?? filesRoot.fileExt(entry?.path ?? "")).toLowerCase();
        if (["appimage", "deb", "rpm", "dmg", "pkg", "flatpak", "exe", "msi", "run"].includes(e)) return "app";
        if (["csv", "tsv", "xlsx", "xls", "ods"].includes(e)) return "sheet";
        if (["pdf", "doc", "docx", "md", "txt", "rtf", "odt"].includes(e)) return "document";
        if (["tar", "gz", "tgz", "xz", "bz2", "zip", "7z", "rar", "iso"].includes(e)) return "archive";
        if (["mp4", "mov", "mkv", "webm", "avi"].includes(e)) return "video";
        if (["mp3", "wav", "flac", "ogg", "m4a"].includes(e)) return "audio";
        return "file";
    }

    function fileKindLabel(entry) {
        if (entry?.is_dir) return "Folder";
        const e = String(entry?.ext ?? filesRoot.fileExt(entry?.path ?? "")).toLowerCase();
        if (e === "pdf") return "PDF document";
        if (["appimage", "deb", "rpm", "flatpak", "dmg", "pkg", "run"].includes(e)) return "App installer";
        if (entry?.is_image) return e ? `${e.toUpperCase()} image` : "Image";
        if (["csv", "tsv", "xlsx", "xls"].includes(e)) return "Table";
        if (["md", "txt", "doc", "docx"].includes(e)) return "Document";
        if (["zip", "tar", "gz", "7z", "rar"].includes(e)) return "Archive";
        return e ? e.toUpperCase() : "File";
    }

    function fileGlyph(entry) {
        if (entry?.is_dir) return "folder";
        if (entry?.is_image) return "image";
        const e = String(entry?.ext ?? filesRoot.fileExt(entry?.path ?? "")).toLowerCase();
        if (e === "pdf") return "picture_as_pdf";
        if (["appimage", "deb", "rpm", "flatpak", "dmg", "pkg", "exe", "msi", "run"].includes(e)) return "inventory_2";
        if (["csv", "tsv", "xlsx", "xls", "ods"].includes(e)) return "table_chart";
        if (["tar", "gz", "tgz", "xz", "bz2", "zip", "7z", "rar", "iso"].includes(e)) return "folder_zip";
        if (["mp4", "mov", "mkv", "webm", "avi"].includes(e)) return "movie";
        if (["mp3", "wav", "flac", "ogg", "m4a"].includes(e)) return "audio_file";
        return "description";
    }

    function fileGlyphInk(item) {
        if (item.hasCollision) return "risk";
        if (item.is_dir) return "accent";
        const cat = item.category;
        if (cat === "app") return "agent";
        if (cat === "sheet") return "success";
        if (cat === "document") return "accent";
        return "sec";
    }

    function formatSize(bytes) {
        const n = Number(bytes ?? 0);
        if (!n || n <= 0) return "";
        if (n < 1024) return "< 1 KB";
        if (n < 1024 * 1024) return `${(n / 1024).toFixed(n < 10240 ? 1 : 0)} KB`;
        if (n < 1024 * 1024 * 1024) return `${(n / (1024 * 1024)).toFixed(1)} MB`;
        return `${(n / (1024 * 1024 * 1024)).toFixed(1)} GB`;
    }

    function formatShortDate(ms) {
        const n = Number(ms ?? 0);
        if (!n || n <= 0) return "";
        const d = new Date(n);
        const now = new Date();
        if (d.getFullYear() === now.getFullYear() && d.getMonth() === now.getMonth() && d.getDate() === now.getDate())
            return Qt.formatDateTime(d, "HH:mm");
        if (d.getFullYear() === now.getFullYear())
            return Qt.formatDateTime(d, "MMM d");
        return Qt.formatDateTime(d, "MMM yyyy");
    }

    function encodeFileUrl(p) {
        const clean = String(p ?? "");
        return clean.length > 0 ? "file://" + clean.split("/").map(encodeURIComponent).join("/") : "";
    }

    function originLabelOf(entry) {
        if (!entry) return "";
        if (entry.origin && String(entry.origin).length > 0) return String(entry.origin);
        if (entry.path) {
            const cached = filesRoot._originCache ? filesRoot._originCache[String(entry.path)] : "";
            if (cached && cached.length > 0) return String(cached);
        }
        return "";
    }

    function originTokenOf(entry) {
        const desc = filesRoot.originLabelOf(entry);
        if (!desc.length) return "Local";
        const cleaned = desc.replace(/^from\s+/i, "").split("·")[0].trim();
        return cleaned.replace(/[^a-zA-Z0-9]+/g, "-").replace(/^-+|-+$/g, "") || "Local";
    }

    function computeTargetName(entry) {
        if (!entry || entry.is_dir) return "";
        if (entry.target_name && String(entry.target_name).length > 0 && !filesRoot.renameOpen) {
            return String(entry.target_name);
        }
        if (!filesRoot.renameOpen && !filesRoot.patternAccepted) return "";
        const parts = [];
        if (filesRoot.tokDate) {
            const ms = Number(entry.mtime ?? 0);
            const d = ms > 0 ? new Date(ms) : new Date();
            const ym = `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}`;
            parts.push(ym);
        }
        if (filesRoot.tokOrigin) {
            parts.push(filesRoot.originTokenOf(entry));
        }
        if (filesRoot.tokTitle) {
            const stem = filesRoot.fileStem(entry.name).replace(/^\d{4}-\d{2}[_-]?/, "").replace(/[^a-zA-Z0-9-]+/g, "_").replace(/^_+|_+$/g, "");
            parts.push(stem || "file");
        }
        if (parts.length === 0) return "";
        const ext = filesRoot.fileExt(entry.name);
        return ext.length > 0 ? `${parts.join("_")}.${ext}` : parts.join("_");
    }

    readonly property var enrichedFiles: {
        const src = Array.isArray(filesRoot.rawEntries) ? filesRoot.rawEntries : [];
        const existingNames = {};
        for (let i = 0; i < src.length; i++) {
            if (src[i] && src[i].name) existingNames[String(src[i].name).toLowerCase()] = String(src[i].path ?? "");
        }
        const targetCounts = {};
        const staged = [];
        for (let i = 0; i < src.length; i++) {
            const e = src[i];
            if (!e) continue;
            const tName = filesRoot.computeTargetName(e);
            const origin = filesRoot.originLabelOf(e);
            if (tName.length > 0 && tName !== e.name) {
                const key = tName.toLowerCase();
                targetCounts[key] = (targetCounts[key] || 0) + 1;
            }
            staged.push({
                entry: e,
                path: String(e.path ?? ""),
                name: String(e.name ?? ""),
                is_dir: e.is_dir === true,
                is_image: e.is_image === true,
                category: filesRoot.fileCategory(e),
                kindLabel: filesRoot.fileKindLabel(e),
                size: Number(e.size ?? 0),
                mtime: Number(e.mtime ?? 0),
                origin: origin,
                targetName: tName,
                targetPath: tName.length > 0 && e.path ? `${String(e.path).slice(0, String(e.path).lastIndexOf("/") + 1)}${tName}` : "",
                explicitCollision: e.collision === true
            });
        }
        for (let i = 0; i < staged.length; i++) {
            const s = staged[i];
            const tk = s.targetName.toLowerCase();
            const hitsExisting = tk.length > 0 && s.targetName !== s.name && existingNames[tk] && existingNames[tk] !== s.path;
            const hitsDuplicate = tk.length > 0 && (targetCounts[tk] || 0) > 1;
            s.hasCollision = s.explicitCollision || hitsExisting || hitsDuplicate;
        }
        return staged;
    }

    readonly property var visibleFiles: {
        const q = filesRoot.searchQuery.trim().toLowerCase();
        let list = filesRoot.enrichedFiles;
        if (q.length > 0) {
            list = list.filter(item =>
                item.name.toLowerCase().includes(q) ||
                item.origin.toLowerCase().includes(q) ||
                item.kindLabel.toLowerCase().includes(q) ||
                item.targetName.toLowerCase().includes(q)
            );
        }
        if (filesRoot.viewMode === 2) {
            list = list.slice().sort((a, b) => (b.origin || "").localeCompare(a.origin || "") || a.name.localeCompare(b.name));
        } else if (filesRoot.viewMode === 3) {
            list = list.filter(item => item.hasCollision);
        }
        return list;
    }

    // Quiet folder summary strip: e.g. "2 items · 1 document, 1 app installer"
    readonly property string folderSummaryText: {
        if (filesRoot.errorText.length > 0) return "Folder unavailable";
        const list = filesRoot.visibleFiles;
        const total = list.length;
        if (total === 0) return "Empty folder";
        const counts = { folder: 0, document: 0, image: 0, app: 0, sheet: 0, archive: 0, other: 0 };
        for (let i = 0; i < list.length; i++) {
            const c = list[i].category;
            if (counts[c] !== undefined) counts[c]++;
            else counts.other++;
        }
        const parts = [];
        const pushPart = (n, sg, pl) => { if (n > 0) parts.push(`${n} ${n === 1 ? sg : pl}`); };
        pushPart(counts.folder, "folder", "folders");
        pushPart(counts.document, "document", "documents");
        pushPart(counts.image, "image", "images");
        pushPart(counts.sheet, "table", "tables");
        pushPart(counts.app, "app installer", "app installers");
        pushPart(counts.archive, "archive", "archives");
        pushPart(counts.other, "file", "files");
        const head = `${total}${filesRoot.truncated ? "+" : ""} item${total === 1 ? "" : "s"}`;
        return parts.length > 0 ? `${head} · ${parts.slice(0, 3).join(", ")}` : head;
    }

    readonly property var kindBreakdown: {
        const list = filesRoot.visibleFiles;
        if (list.length === 0) return [];
        const groups = [
            { key: "document", label: "Documents", count: 0, bytes: 0 },
            { key: "app", label: "App installers", count: 0, bytes: 0 },
            { key: "image", label: "Images", count: 0, bytes: 0 },
            { key: "sheet", label: "Tables", count: 0, bytes: 0 },
            { key: "folder", label: "Folders", count: 0, bytes: 0 },
            { key: "archive", label: "Archives", count: 0, bytes: 0 },
            { key: "other", label: "Other files", count: 0, bytes: 0 }
        ];
        const byKey = {};
        let totalBytes = 0;
        for (let i = 0; i < groups.length; i++) byKey[groups[i].key] = groups[i];
        for (let i = 0; i < list.length; i++) {
            const it = list[i];
            const g = byKey[it.category] || byKey.other;
            g.count += 1;
            const b = Number(it.size || 0);
            g.bytes += b;
            totalBytes += b;
        }
        const out = [];
        for (let i = 0; i < groups.length; i++) {
            if (groups[i].count > 0) {
                out.push({
                    label: groups[i].label,
                    count: groups[i].count,
                    bytes: groups[i].bytes,
                    frac: totalBytes > 0 ? (groups[i].bytes / totalBytes) : (groups[i].count / Math.max(1, list.length))
                });
            }
        }
        out.sort((a, b) => (b.bytes - a.bytes) || (b.count - a.count));
        return out;
    }

    readonly property var focusedFileItem: {
        if (filesRoot.peekItem) return filesRoot.peekItem;
        const keys = Object.keys(filesRoot.selectedPaths || {});
        if (keys.length > 0) {
            const hit = filesRoot.visibleFiles.find(it => it.path === keys[0]);
            if (hit) return hit;
        }
        if (filesRoot.lastClickedIdx >= 0 && filesRoot.lastClickedIdx < filesRoot.visibleFiles.length) {
            return filesRoot.visibleFiles[filesRoot.lastClickedIdx];
        }
        return filesRoot.visibleFiles.length > 0 ? filesRoot.visibleFiles[0] : null;
    }

    function handleEscape() {
        if (filesRoot.peekPath.length > 0) {
            filesRoot.peekPath = "";
            return true;
        }
        if (filesRoot.moveDrawerOpen) {
            filesRoot.moveDrawerOpen = false;
            return true;
        }
        if (filesRoot.renameOpen) {
            filesRoot.renameOpen = false;
            return true;
        }
        if (filesRoot.organizeOpen) {
            filesRoot.organizeOpen = false;
            return true;
        }
        return false;
    }

    readonly property var collisionItems: filesRoot.enrichedFiles.filter(item => item.hasCollision)
    readonly property int selectedCount: Object.keys(filesRoot.selectedPaths || {}).length

    readonly property var plannedMoves: {
        const candidates = [];
        const hasSel = filesRoot.selectedCount > 0;
        const movingSources = {};
        const targetCounts = {};
        for (let i = 0; i < filesRoot.enrichedFiles.length; i++) {
            const it = filesRoot.enrichedFiles[i];
            if (it.is_dir) continue;
            if (hasSel && !filesRoot.selectedPaths[it.path]) continue;
            if (!it.targetName || it.targetName === it.name || !it.targetPath) continue;
            const tk = String(it.targetPath).toLowerCase();
            targetCounts[tk] = (targetCounts[tk] || 0) + 1;
            movingSources[String(it.path).toLowerCase()] = true;
            candidates.push(it);
        }
        const existingByPath = {};
        for (let i = 0; i < filesRoot.enrichedFiles.length; i++) {
            const it = filesRoot.enrichedFiles[i];
            if (!it || !it.path) continue;
            existingByPath[String(it.path).toLowerCase()] = it.path;
        }
        const out = [];
        for (let i = 0; i < candidates.length; i++) {
            const it = candidates[i];
            const tk = String(it.targetPath).toLowerCase();
            const hitsExisting = !!(existingByPath[tk] && existingByPath[tk] !== it.path && !movingSources[tk]);
            const hitsPlannedDup = (targetCounts[tk] || 0) > 1;
            out.push({
                from: it.path,
                to: it.targetPath,
                name: it.name,
                targetName: it.targetName,
                path: it.path,
                hasCollision: it.explicitCollision === true || hitsExisting || hitsPlannedDup,
                on_conflict: filesRoot.conflictPolicy === "keep_both" ? "keep_both" : "skip"
            });
        }
        return out;
    }

    readonly property var plannedCollisions: filesRoot.plannedMoves.filter(m => m.hasCollision)
    readonly property var activeCollisions: filesRoot.selectedCount > 0 ? filesRoot.plannedCollisions : filesRoot.collisionItems

    readonly property var peekItem: {
        if (!filesRoot.peekPath.length) return null;
        return filesRoot.enrichedFiles.find(it => it.path === filesRoot.peekPath) ?? null;
    }

    readonly property var breadcrumbs: {
        const p = String(filesRoot.dirPath || filesRoot.view?.path || "").trim();
        if (!p.length) return [];
        const home = String(filesRoot.model?.home ?? "").trim();
        const out = [];
        if (home.length > 1 && (p === home || p.startsWith(home + "/"))) {
            out.push({ label: "Home", path: home });
            const rel = p.slice(home.length).split("/").filter(Boolean);
            let acc = home;
            for (const seg of rel) {
                acc += "/" + seg;
                out.push({ label: seg, path: acc });
            }
            return out.slice(-4);
        }
        const parts = p.split("/").filter(Boolean);
        let acc = "";
        out.push({ label: "/", path: "/" });
        for (const seg of parts) {
            acc += "/" + seg;
            out.push({ label: seg, path: acc });
        }
        return out.slice(-4);
    }

    function loadFolder(targetDir) {
        const clean = String(targetDir ?? "").trim();
        filesRoot.dirPath = clean;
        filesRoot.errorText = "";
        if (!clean.length) return;
        if (!filesRoot.model?.host || !filesRoot.model?.connected) {
            filesRoot.entries = [];
            filesRoot.errorText = "Offline — cannot read this folder right now.";
            return;
        }
        filesRoot.model.host.request({ op: "dir_list", path: clean }, r => {
            if (!filesRoot || filesRoot.dirPath !== clean) return;
            if (r?.ev === "dir_list") {
                filesRoot.dirPath = String(r.path ?? clean);
                filesRoot.parentPath = String(r.parent ?? "");
                filesRoot.entries = Array.isArray(r.entries) ? r.entries : [];
                filesRoot.truncated = r.truncated === true;
                filesRoot.errorText = "";
                filesRoot._applyPendingScroll();
            } else if (r?.ev === "error") {
                filesRoot.errorText = r.message || "Cannot open folder.";
            }
        });
    }

    function syncFromView(forceRestoreSaved) {
        if (!filesRoot.view || filesRoot.view.kind !== "files") return;
        const nextKey = filesRoot.filesStateKey(filesRoot.view);
        const targetPath = String(filesRoot.view.path ?? filesRoot.model?.home ?? "").trim();
        if (!forceRestoreSaved && nextKey.length > 0 && nextKey === filesRoot._syncedViewKey && (filesRoot.dirPath === targetPath || filesRoot.view.mode === "results")) {
            return;
        }
        const alreadyLoadedDir = (filesRoot.dirPath === targetPath && filesRoot.entries.length > 0);
        filesRoot.syncingView = true;
        filesRoot._syncedViewKey = nextKey;
        const saved = (nextKey.length > 0 && filesRoot.savedState && typeof filesRoot.savedState === "object"
            && (!filesRoot.savedState.key || filesRoot.savedState.key === nextKey)) ? filesRoot.savedState : null;
        if (saved) {
            filesRoot.viewMode = typeof saved.viewMode === "number" ? saved.viewMode : ((filesRoot.view.view === "grid" || filesRoot.view.mode === "grid") ? 1 : 0);
            filesRoot.searchQuery = String(saved.searchQuery ?? "");
            filesRoot.selectedPaths = Object.assign({}, saved.selectedPaths || {});
            filesRoot.organizeOpen = Boolean(saved.organizeOpen ?? false);
            filesRoot.renameOpen = Boolean(saved.renameOpen ?? false);
            filesRoot.tokDate = saved.tokDate !== undefined ? Boolean(saved.tokDate) : true;
            filesRoot.tokOrigin = saved.tokOrigin !== undefined ? Boolean(saved.tokOrigin) : true;
            filesRoot.tokTitle = saved.tokTitle !== undefined ? Boolean(saved.tokTitle) : true;
            filesRoot.patternAccepted = Boolean(saved.patternAccepted ?? false);
            filesRoot.conflictPolicy = String(saved.conflictPolicy ?? "ask");
            filesRoot.peekPath = String(saved.peekPath ?? "");
            filesRoot.lastClickedIdx = typeof saved.lastClickedIdx === "number" ? saved.lastClickedIdx : -1;
            filesRoot._pendingScrollY = (typeof saved.scrollY === "number" && isFinite(saved.scrollY) && saved.scrollY >= 0)
                ? saved.scrollY
                : -1;
        } else {
            filesRoot.searchQuery = "";
            filesRoot.selectedPaths = ({});
            filesRoot.lastClickedIdx = -1;
            filesRoot.peekPath = "";
            filesRoot.conflictPolicy = "ask";
            filesRoot.viewMode = (filesRoot.view.view === "grid" || filesRoot.view.mode === "grid") ? 1 : 0;
            filesRoot._pendingScrollY = -1;
        }
        if (filesRoot.view.mode !== "results" && (!forceRestoreSaved || !alreadyLoadedDir)) {
            filesRoot.loadFolder(targetPath);
        } else {
            filesRoot._applyPendingScroll();
        }
        filesRoot.syncingView = false;
    }

    onViewChanged: syncFromView(false)
    onSavedStateChanged: {
        if (filesRoot.syncingView || filesRoot._emittingSnapshot)
            return;
        if (filesRoot.savedState === filesRoot._lastEmittedSnapshot)
            return;
        if (filesRoot.view && filesRoot.view.kind === "files" && filesRoot.savedState && typeof filesRoot.savedState === "object")
            filesRoot.syncFromView(true);
    }
    Component.onCompleted: {
        syncFromView(false);
        filesRoot._scheduleOriginRefresh();
    }

    Timer {
        id: liveFolderPoll
        running: filesRoot.visible && (filesRoot.Window.window?.visible ?? true) && !filesRoot.isResultsMode && !!(filesRoot.model?.anyActive) && !!(filesRoot.model?.connected)
        interval: 2500
        repeat: true
        onTriggered: if (filesRoot.dirPath.length > 0) filesRoot.loadFolder(filesRoot.dirPath)
    }

    function toggleSelectIndex(idx, shiftHeld) {
        const list = filesRoot.visibleFiles;
        if (idx < 0 || idx >= list.length) return;
        const target = list[idx];
        const next = Object.assign({}, filesRoot.selectedPaths);
        if (shiftHeld && filesRoot.lastClickedIdx >= 0 && filesRoot.lastClickedIdx < list.length) {
            const lo = Math.min(filesRoot.lastClickedIdx, idx);
            const hi = Math.max(filesRoot.lastClickedIdx, idx);
            for (let i = lo; i <= hi; i++) next[list[i].path] = true;
        } else {
            if (next[target.path]) delete next[target.path];
            else next[target.path] = true;
        }
        filesRoot.selectedPaths = next;
        filesRoot.lastClickedIdx = idx;
    }

    function openItemEntry(item) {
        if (!item || !item.path || !filesRoot.model) return;
        if (item.is_dir) {
            filesRoot.searchQuery = "";
            filesRoot.model.openPanelFiles(item.path, item.name, filesRoot.viewMode === 1 ? "grid" : "list", true);
            return;
        }
        if (item.is_image || filesRoot.fileExt(item.path) === "pdf") {
            const k = filesRoot.fileExt(item.path) === "pdf" ? "pdf" : "image";
            filesRoot.model.openPanelFromSpec({ kind: k, path: item.path, title: item.name }, filesRoot.view?.session || "", true);
            return;
        }
        if (filesRoot.isInlineTextPath(item.path)) {
            filesRoot.model.openPanelDocument(item.path, item.name, 0, true);
            return;
        }
        Qt.openUrlExternally(filesRoot.encodeFileUrl(item.path));
    }

    function askAboutFile(item) {
        if (!item || !item.path || !filesRoot.model) return;
        if (typeof filesRoot.model.addAttachedPaths === "function") {
            filesRoot.model.addAttachedPaths([item.path]);
        }
        if (typeof filesRoot.model.setLocus === "function") {
            filesRoot.model.setLocus({
                kind: "files",
                id: item.path,
                label: item.name,
                path: item.path,
                meta: { kind: item.kindLabel, size: item.size }
            });
        }
        filesRoot.statusNotice(`Attached ${item.name} — ask below`);
    }

    function toggleQuickLookPeek(optPath) {
        const explicit = String(optPath ?? "").trim();
        if (explicit.length > 0) {
            filesRoot.peekPath = (filesRoot.peekPath === explicit) ? "" : explicit;
            return;
        }
        if (filesRoot.peekPath.length > 0) {
            filesRoot.peekPath = "";
            return;
        }
        const keys = Object.keys(filesRoot.selectedPaths || {});
        if (keys.length > 0) {
            filesRoot.peekPath = keys[0];
        } else if (filesRoot.lastClickedIdx >= 0 && filesRoot.lastClickedIdx < filesRoot.visibleFiles.length) {
            filesRoot.peekPath = filesRoot.visibleFiles[filesRoot.lastClickedIdx].path;
        } else if (filesRoot.visibleFiles.length > 0) {
            filesRoot.peekPath = filesRoot.visibleFiles[0].path;
        }
    }

    function selectAllVisible() {
        const list = filesRoot.visibleFiles;
        const next = {};
        for (let i = 0; i < list.length; i++) {
            if (list[i] && list[i].path)
                next[list[i].path] = true;
        }
        filesRoot.selectedPaths = next;
    }

    function clearSelection() {
        filesRoot.selectedPaths = ({});
        filesRoot.moveDrawerOpen = false;
    }

    function selectedItemsList() {
        const sel = filesRoot.selectedPaths || {};
        return filesRoot.enrichedFiles.filter(it => it && it.path && sel[it.path]);
    }

    function openAsk() {
        const sel = filesRoot.selectedItemsList();
        const target = sel.length > 0 ? sel[0] : filesRoot.focusedFileItem;
        if (!target) {
            const dirLabel = String(filesRoot.view?.title || filesRoot.dirPath.split("/").filter(Boolean).pop() || "Files");
            const locus = {
                kind: "files",
                id: filesRoot.dirPath || "files",
                label: dirLabel,
                path: filesRoot.dirPath,
                meta: { count: filesRoot.visibleFiles.length },
                quickChips: [
                    { label: "Summarize folder", prompt: "Summarize what is in this folder" },
                    { label: "Suggest cleanup", prompt: "Suggest how to organize the files in this folder" }
                ]
            };
            if (filesRoot.model && typeof filesRoot.model.setLocus === "function")
                filesRoot.model.setLocus(locus);
            filesRoot.locusRequested(locus, Qt.point(24, 60), 28, true);
            return;
        }
        const paths = sel.length > 0 ? sel.map(it => it.path) : [target.path];
        if (filesRoot.model && typeof filesRoot.model.addAttachedPaths === "function")
            filesRoot.model.addAttachedPaths(paths);
        const label = sel.length > 1 ? `${sel.length} selected files` : target.name;
        const locus = {
            kind: "files",
            id: paths.length > 1 ? paths.join(",") : target.path,
            label: label,
            path: target.path,
            meta: { paths: paths, kind: target.kindLabel, size: target.size },
            quickChips: [
                { label: "Summarize", prompt: sel.length > 1 ? "Summarize these selected files" : `Summarize ${target.name}` },
                { label: "Compare", prompt: sel.length > 1 ? "Compare these selected files" : `Inspect ${target.name}` },
                { label: "Suggest names", prompt: "Suggest clean filenames for these files" }
            ]
        };
        if (filesRoot.model && typeof filesRoot.model.setLocus === "function")
            filesRoot.model.setLocus(locus);
        filesRoot.locusRequested(locus, Qt.point(24, 60), 28, true);
    }

    function moveSelectedToFolder(rawDestDir) {
        const items = filesRoot.selectedItemsList().filter(it => !it.is_dir);
        if (items.length === 0) {
            filesRoot.statusNotice("Select at least one file to move.");
            return;
        }
        let dest = String(rawDestDir ?? "").trim();
        if (dest.startsWith("file://"))
            dest = decodeURIComponent(dest.slice(7));
        while (dest.length > 1 && dest.endsWith("/"))
            dest = dest.slice(0, -1);
        if (!dest.length) {
            filesRoot.statusNotice("Enter or choose a destination folder.");
            return;
        }
        if (!dest.startsWith("/") && !dest.startsWith("~")) {
            if (!filesRoot.dirPath.length) {
                filesRoot.statusNotice("Enter a full destination folder path.");
                return;
            }
            const base = filesRoot.dirPath.endsWith("/") ? filesRoot.dirPath.slice(0, -1) : filesRoot.dirPath;
            dest = `${base}/${dest}`;
        }
        if (dest === filesRoot.dirPath) {
            filesRoot.statusNotice("Files are already in that folder.");
            return;
        }
        if (!filesRoot.model?.host || !filesRoot.model?.connected) {
            filesRoot.statusNotice("Reconnecting — try moving files again in a moment.");
            return;
        }
        const moves = items.map(it => ({
            from: it.path,
            to: `${dest}/${it.name}`,
            on_conflict: filesRoot.conflictPolicy === "keep_both" ? "keep_both" : "skip"
        }));
        const modelRef = filesRoot.model;
        filesRoot.applyingBatch = true;
        modelRef.host.request({
            op: "files_apply_batch",
            task_id: modelRef.activeTaskId || modelRef.openTaskId || "",
            moves: moves
        }, r => {
            if (r?.ok || r?.ev === "files_apply_batch") {
                const applied = Array.isArray(r.applied) ? r.applied : moves;
                const undoMeta = {
                    session: String(r.snap_session ?? ""),
                    turn: r.snap_turn ?? "",
                    count: applied.length,
                    moves: applied
                };
                if (modelRef && typeof modelRef.pushUnifiedUndo === "function") {
                    modelRef.pushUnifiedUndo({
                        domain: "fs",
                        op: "undo_fs",
                        sessionId: undoMeta.session,
                        turn: undoMeta.turn,
                        label: `Move ${applied.length} file${applied.length === 1 ? "" : "s"}`
                    });
                }
                if (!filesRoot) return;
                filesRoot.applyingBatch = false;
                filesRoot.lastBatchUndo = undoMeta;
                filesRoot.moveDrawerOpen = false;
                filesRoot.moveTargetFolder = "";
                filesRoot.selectedPaths = ({});
                if (filesRoot.dirPath.length > 0) filesRoot.loadFolder(filesRoot.dirPath);
                const destName = dest.split("/").filter(Boolean).pop() || dest;
                filesRoot.statusNotice(`Moved ${applied.length} file${applied.length === 1 ? "" : "s"} to ${destName} — you can put them back anytime`);
            } else if (filesRoot) {
                filesRoot.applyingBatch = false;
                filesRoot.statusNotice(r?.message || "Could not move files.");
            }
        });
    }

    function trashSelectedFiles() {
        if (filesRoot.trashingBatch) return;
        const items = filesRoot.selectedItemsList();
        const home = String(filesRoot.model?.home ?? "").trim();
        const paths = items
            .map(it => String(it.path ?? "").trim())
            .filter(p => p.startsWith("/") && p !== "/" && (!home.length || (p !== home && p.startsWith(home + "/"))));
        if (paths.length === 0) {
            filesRoot.statusNotice("Select files inside your home folder to move to trash.");
            return;
        }
        filesRoot._pendingTrashPaths = paths;
        filesRoot.trashingBatch = true;
        trashProc.command = [
            "bash", "-c",
            'sf="$1"; shift; joined=$(printf "%s\\n" "$@"); qs -p "$sf" ipc call jobs start trash "$joined" >/dev/null 2>&1 || gio trash -- "$@"',
            "sh",
            Directories.shellFile
        ].concat(paths);
        trashProc.running = true;
    }

    FolderDialog {
        id: moveFolderDlg
        title: "Choose destination folder"
        currentFolder: filesRoot.dirPath.length > 0 ? filesRoot.encodeFileUrl(filesRoot.dirPath) : ""
        onAccepted: {
            const raw = String(selectedFolder || "");
            const clean = raw.startsWith("file://") ? decodeURIComponent(raw.slice(7)) : raw;
            if (clean.length > 0) {
                filesRoot.moveTargetFolder = clean;
                filesRoot.moveDrawerOpen = true;
            }
        }
    }

    Process {
        id: trashProc
        onExited: (code, status) => {
            const count = filesRoot._pendingTrashPaths.length;
            filesRoot._pendingTrashPaths = [];
            filesRoot.trashingBatch = false;
            if (code === 0) {
                filesRoot.selectedPaths = ({});
                filesRoot.moveDrawerOpen = false;
                if (filesRoot.dirPath.length > 0) filesRoot.loadFolder(filesRoot.dirPath);
                filesRoot.statusNotice(`Moved ${count} item${count === 1 ? "" : "s"} to trash`);
            } else {
                filesRoot.statusNotice("Could not move selected items to trash.");
            }
        }
    }

    function applyBatchMoves() {
        const moves = filesRoot.plannedMoves;
        if (moves.length === 0) {
            filesRoot.statusNotice("Turn on Rename all to preview new filenames first.");
            return;
        }
        if (filesRoot.plannedCollisions.length > 0 && filesRoot.conflictPolicy === "ask") {
            filesRoot.statusNotice("Choose Keep both or Skip for existing filenames first.");
            return;
        }
        if (!filesRoot.model?.host || !filesRoot.model?.connected) {
            filesRoot.statusNotice("Reconnecting — try applying moves again in a moment.");
            return;
        }
        const modelRef = filesRoot.model;
        filesRoot.applyingBatch = true;
        const payloadMoves = moves.map(m => ({ from: m.from, to: m.to, on_conflict: m.on_conflict }));
        modelRef.host.request({
            op: "files_apply_batch",
            task_id: modelRef.activeTaskId || modelRef.openTaskId || "",
            moves: payloadMoves
        }, r => {
            if (r?.ok || r?.ev === "files_apply_batch") {
                const applied = Array.isArray(r.applied) ? r.applied : payloadMoves;
                const undoMeta = {
                    session: String(r.snap_session ?? ""),
                    turn: r.snap_turn ?? "",
                    count: applied.length,
                    moves: applied
                };
                if (modelRef && typeof modelRef.pushUnifiedUndo === "function") {
                    modelRef.pushUnifiedUndo({
                        domain: "fs",
                        op: "undo_fs",
                        sessionId: undoMeta.session,
                        turn: undoMeta.turn,
                        label: `Move ${applied.length} file${applied.length === 1 ? "" : "s"}`
                    });
                }
                if (!filesRoot) return;
                filesRoot.applyingBatch = false;
                filesRoot.lastBatchUndo = undoMeta;
                filesRoot.renameOpen = false;
                filesRoot.patternAccepted = false;
                filesRoot.selectedPaths = ({});
                if (filesRoot.dirPath.length > 0) filesRoot.loadFolder(filesRoot.dirPath);
                filesRoot.statusNotice(`Moved ${applied.length} file${applied.length === 1 ? "" : "s"} — you can put them back anytime`);
            } else if (filesRoot) {
                filesRoot.applyingBatch = false;
                filesRoot.statusNotice(r?.message || "Could not move files.");
            }
        });
    }

    function undoLastBatch() {
        const u = filesRoot.lastBatchUndo;
        if (!u) return false;
        if (!filesRoot.model?.host || !filesRoot.model?.connected) {
            filesRoot.statusNotice("Reconnect to put these files back.");
            return false;
        }
        const modelRef = filesRoot.model;
        modelRef.host.request({
            op: "undo_fs",
            id: u.session,
            turn: u.turn
        }, r => {
            if (r?.ok || r?.ev === "undone" || r?.ev === "undo_fs") {
                if (modelRef && Array.isArray(modelRef.unifiedUndoStack)) {
                    const filtered = modelRef.unifiedUndoStack.filter(e =>
                        !(e && e.op === "undo_fs" && String(e.sessionId ?? "") === String(u.session ?? "") && String(e.turn ?? "") === String(u.turn ?? ""))
                    );
                    if (filtered.length !== modelRef.unifiedUndoStack.length) {
                        modelRef.unifiedUndoStack = filtered;
                    }
                }
                if (modelRef && typeof modelRef.refreshRecord === "function") modelRef.refreshRecord();
                if (!filesRoot) return;
                filesRoot.lastBatchUndo = null;
                if (filesRoot.dirPath.length > 0) filesRoot.loadFolder(filesRoot.dirPath);
                const restored = Number(r?.restored ?? 0);
                const refused = Array.isArray(r?.refused) ? r.refused : [];
                if (refused.length > 0) {
                    const keptNames = refused
                        .map(item => String((item && typeof item === "object" ? item.path : item) ?? "").split("/").pop())
                        .filter(Boolean);
                    const shown = keptNames.slice(0, 3).map(n => `'${n}'`).join(", ")
                        + (keptNames.length > 3 ? ` and ${keptNames.length - 3} more` : "");
                    const pron = keptNames.length === 1 ? "it" : "them";
                    const keptClause = shown.length > 0
                        ? `Kept ${shown} because you edited ${pron}.`
                        : `Kept ${refused.length} edited file${refused.length === 1 ? "" : "s"} safe.`;
                    filesRoot.statusNotice(restored > 0
                        ? `Put back ${restored} file${restored === 1 ? "" : "s"}. ${keptClause}`
                        : keptClause);
                } else {
                    const count = restored > 0 ? restored : Number(u.count ?? 0);
                    filesRoot.statusNotice(`Put back ${count} file${count === 1 ? "" : "s"}`);
                }
            } else {
                filesRoot.statusNotice(r?.message || "Could not put files back.");
            }
        });
        return true;
    }

    Connections {
        target: filesRoot.model
        function onUnifiedUndoStackChanged() {
            const u = filesRoot.lastBatchUndo;
            if (!u || !filesRoot.model || !Array.isArray(filesRoot.model.unifiedUndoStack)) return;
            const stillThere = filesRoot.model.unifiedUndoStack.some(e =>
                e && e.op === "undo_fs" && String(e.sessionId ?? "") === String(u.session ?? "") && String(e.turn ?? "") === String(u.turn ?? "")
            );
            if (!stillThere) {
                filesRoot.lastBatchUndo = null;
                if (filesRoot.dirPath.length > 0) filesRoot.loadFolder(filesRoot.dirPath);
            }
        }
    }

    focus: visible
    Keys.onPressed: event => {
        if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_K) {
            filesRoot.openAsk();
            event.accepted = true;
            return;
        }
        if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_A) {
            filesRoot.selectAllVisible();
            event.accepted = true;
            return;
        }
    }
    Keys.onSpacePressed: event => {
        filesRoot.toggleQuickLookPeek();
        event.accepted = true;
    }
    Keys.onTabPressed: event => {
        if (filesRoot.renameOpen) {
            filesRoot.patternAccepted = true;
            filesRoot.statusNotice(`Previewing new names for ${filesRoot.plannedMoves.length} files`);
            event.accepted = true;
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: 4
        anchors.rightMargin: 4
        anchors.topMargin: 6
        anchors.bottomMargin: 14 + filesRoot.bottomInset
        spacing: 10

        // ── Clean Breadcrumb Bar + Icon-Only List/Grid Toggle + Organize… ──
        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            S.TButton {
                visible: !filesRoot.isResultsMode && filesRoot.parentPath.length > 0 && filesRoot.parentPath !== filesRoot.dirPath
                compact: true
                variant: "word"
                icon: "arrow_upward"
                tooltip: "Parent folder"
                onClicked: if (filesRoot.model) filesRoot.model.openPanelFiles(filesRoot.parentPath, "", filesRoot.viewMode === 1 ? "grid" : "list", false)
            }

            Row {
                visible: !filesRoot.isResultsMode
                spacing: 4
                Repeater {
                    model: filesRoot.breadcrumbs
                    delegate: Row {
                        required property var modelData
                        required property int index
                        spacing: 4
                        S.TText {
                            visible: index > 0
                            anchors.verticalCenter: parent.verticalCenter
                            text: "›"
                            role: "meta"
                            size: 13
                            ink: "meta"
                        }
                        S.TButton {
                            compact: true
                            variant: "word"
                            text: String(modelData.label ?? "")
                            onClicked: {
                                if (modelData.path && modelData.path !== filesRoot.dirPath && filesRoot.model) {
                                    filesRoot.model.openPanelFiles(modelData.path, modelData.label, filesRoot.viewMode === 1 ? "grid" : "list", false);
                                }
                            }
                        }
                    }
                }
            }

            Item { Layout.fillWidth: true }

            // Icon-only List / Grid toggle
            S.TSegmented {
                model: [
                    { icon: "view_list", tooltip: "List view" },
                    { icon: "grid_view", tooltip: "Grid view" }
                ]
                currentIndex: filesRoot.viewMode === 1 ? 1 : 0
                onActivated: idx => filesRoot.viewMode = idx
            }

            S.TButton {
                compact: true
                variant: filesRoot.organizeOpen || filesRoot.renameOpen ? "subtle" : "word"
                icon: "auto_fix_high"
                text: filesRoot.organizeOpen || filesRoot.renameOpen ? "Organize" : "Organize…"
                onClicked: {
                    if (filesRoot.organizeOpen || filesRoot.renameOpen) {
                        filesRoot.organizeOpen = false;
                        filesRoot.renameOpen = false;
                    } else {
                        filesRoot.organizeOpen = true;
                    }
                }
            }
        }

        // ── Quiet Summary Strip (`2 items · 1 document, 1 app installer`) + Selection & Inline Search ──
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            S.TText {
                Layout.fillWidth: true
                text: filesRoot.selectedCount > 0
                    ? `${filesRoot.selectedCount} selected · Space to preview`
                    : filesRoot.folderSummaryText
                role: "meta"
                size: 13
                tabular: true
                ink: "meta"
                elide: Text.ElideRight
            }

            S.TButton {
                objectName: "filesSelectAllBtn"
                visible: filesRoot.visibleFiles.length > 0 && filesRoot.selectedCount < filesRoot.visibleFiles.length
                compact: true
                variant: "word"
                text: "Select all"
                onClicked: filesRoot.selectAllVisible()
            }

            S.TButton {
                objectName: "filesClearSelBtn"
                visible: filesRoot.selectedCount > 0
                compact: true
                variant: "word"
                text: "Clear"
                onClicked: filesRoot.clearSelection()
            }

            S.SearchInput {
                Layout.preferredWidth: Math.min(200, Math.max(130, filesRoot.width * 0.34))
                placeholder: "Search files…"
                text: filesRoot.searchQuery
                onEdited: v => filesRoot.searchQuery = v
                onCleared: filesRoot.searchQuery = ""
            }
        }

        // ── Quiet Selection Action Strip (visible only when files are selected) ──
        Flow {
            visible: filesRoot.selectedCount > 0
            Layout.fillWidth: true
            spacing: 6

            S.TButton {
                objectName: "filesMoveToBtn"
                compact: true
                variant: filesRoot.moveDrawerOpen ? "subtle" : "word"
                icon: "drive_file_move"
                text: "Move to folder…"
                enabled: !filesRoot.applyingBatch && !filesRoot.trashingBatch
                onClicked: filesRoot.moveDrawerOpen = !filesRoot.moveDrawerOpen
            }

            S.TButton {
                objectName: "filesTrashBtn"
                compact: true
                variant: "word"
                icon: "delete"
                text: filesRoot.trashingBatch ? "Moving to trash…" : "Move to trash"
                enabled: !filesRoot.applyingBatch && !filesRoot.trashingBatch
                onClicked: filesRoot.trashSelectedFiles()
            }

            S.TButton {
                compact: true
                variant: "word"
                icon: "chat_bubble_outline"
                text: "Ask"
                tooltip: "Ask about selected files (Ctrl+K)"
                onClicked: filesRoot.openAsk()
            }
        }

        // ── Collapsible Move-to-Folder Drawer ──
        Rectangle {
            visible: filesRoot.moveDrawerOpen && filesRoot.selectedCount > 0
            Layout.fillWidth: true
            implicitHeight: moveDrawerRow.implicitHeight + 14
            radius: S.DS.rCard
            color: S.DS.washWell

            RowLayout {
                id: moveDrawerRow
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 10; rightMargin: 10 }
                spacing: 8

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 28
                    radius: S.DS.rControl
                    color: S.DS.washTray

                    TextInput {
                        id: moveDestInput
                        anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                        verticalAlignment: TextInput.AlignVCenter
                        renderType: Text.NativeRendering
                        color: S.DS.inkMain
                        selectionColor: filesRoot.accentSelection
                        selectedTextColor: S.DS.inkMain
                        font.family: S.DS.fontMain
                        font.pixelSize: 13
                        text: filesRoot.moveTargetFolder
                        onTextEdited: filesRoot.moveTargetFolder = text
                        Keys.onReturnPressed: event => { event.accepted = true; filesRoot.moveSelectedToFolder(text); }
                        Keys.onEnterPressed: event => { event.accepted = true; filesRoot.moveSelectedToFolder(text); }
                        Keys.onEscapePressed: event => { event.accepted = true; filesRoot.moveDrawerOpen = false; }
                        clip: true

                        S.TText {
                            visible: parent.text.length === 0
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Subfolder name or full path…"
                            role: "meta"
                            size: 13
                            ink: "meta"
                        }
                    }
                }

                S.TButton {
                    compact: true
                    variant: "subtle"
                    icon: "folder_open"
                    text: "Browse…"
                    onClicked: moveFolderDlg.open()
                }

                S.TButton {
                    compact: true
                    variant: "primary"
                    enabled: !filesRoot.applyingBatch && filesRoot.moveTargetFolder.trim().length > 0
                    text: filesRoot.applyingBatch ? "Moving…" : `Move ${filesRoot.selectedCount}`
                    onClicked: filesRoot.moveSelectedToFolder(filesRoot.moveTargetFolder)
                }
            }
        }

        // ── Collapsible Organize Strip (directly on the raised sheet, zero extra box!) ──
        ColumnLayout {
            id: orgCol
            visible: filesRoot.organizeOpen || filesRoot.renameOpen
            Layout.fillWidth: true
            spacing: 8

            Flow {
                Layout.fillWidth: true
                spacing: 6

                S.TFilterChip {
                    label: "Rename all"
                    icon: "drive_file_rename_outline"
                    active: filesRoot.renameOpen
                    onClicked: filesRoot.renameOpen = !filesRoot.renameOpen
                }
                S.TFilterChip {
                    label: "Group by source"
                    icon: "public"
                    active: filesRoot.viewMode === 2
                    onClicked: filesRoot.viewMode = (filesRoot.viewMode === 2 ? 0 : 2)
                }
                S.TFilterChip {
                    label: filesRoot.collisionItems.length > 0 ? `Find duplicates (${filesRoot.collisionItems.length})` : "Find duplicates"
                    icon: "content_copy"
                    active: filesRoot.viewMode === 3
                    onClicked: filesRoot.viewMode = (filesRoot.viewMode === 3 ? 0 : 3)
                }
            }

            // Batch Rename Name-Style Chips (Flow so nothing clips at 820px)
            Flow {
                visible: filesRoot.renameOpen
                Layout.fillWidth: true
                spacing: 6

                S.TText {
                    height: 28
                    verticalAlignment: Text.AlignVCenter
                    text: "Name style:"
                    role: "meta"
                    size: 13
                    ink: "meta"
                }

                S.TFilterChip {
                    label: "Date"
                    active: filesRoot.tokDate
                    onClicked: filesRoot.tokDate = !filesRoot.tokDate
                }
                S.TFilterChip {
                    label: "Where from"
                    active: filesRoot.tokOrigin
                    onClicked: filesRoot.tokOrigin = !filesRoot.tokOrigin
                }
                S.TFilterChip {
                    label: "Name"
                    active: filesRoot.tokTitle
                    onClicked: filesRoot.tokTitle = !filesRoot.tokTitle
                }

                S.TButton {
                    compact: true
                    variant: "primary"
                    text: `Preview all [Tab] (${filesRoot.plannedMoves.length})`
                    enabled: filesRoot.plannedMoves.length > 0
                    onClicked: {
                        filesRoot.patternAccepted = true;
                        filesRoot.statusNotice(`Ready to rename ${filesRoot.plannedMoves.length} files`);
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 2
                radius: 1
                color: S.DS.washSubtle
            }
        }

        // ── Honest Duplicate Name Banner (Flow actions so narrow windows never clip) ──
        Rectangle {
            visible: filesRoot.activeCollisions.length > 0
            Layout.fillWidth: true
            implicitHeight: collCol.implicitHeight + 16
            radius: S.DS.rCard
            color: filesRoot.warnWash

            ColumnLayout {
                id: collCol
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 10 }
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    S.TGlyph { text: "warning"; size: 15; ink: "accent" }
                    S.TText {
                        Layout.fillWidth: true
                        text: `${filesRoot.activeCollisions.length} duplicate name${filesRoot.activeCollisions.length === 1 ? "" : "s"} found: ${filesRoot.activeCollisions[0]?.targetName || filesRoot.activeCollisions[0]?.name || ""}`
                        role: "meta"
                        size: 13
                        wght: 540
                        ink: "accent"
                        elide: Text.ElideRight
                    }
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 6

                    S.TButton {
                        compact: true
                        variant: filesRoot.conflictPolicy === "keep_both" ? "primary" : "subtle"
                        text: "Keep both"
                        onClicked: filesRoot.conflictPolicy = "keep_both"
                    }
                    S.TButton {
                        compact: true
                        variant: filesRoot.conflictPolicy === "skip" ? "primary" : "word"
                        text: "Skip"
                        onClicked: filesRoot.conflictPolicy = "skip"
                    }
                    S.TButton {
                        compact: true
                        variant: "word"
                        text: "Preview"
                        onClicked: if (filesRoot.activeCollisions.length > 0) filesRoot.peekPath = filesRoot.activeCollisions[0].path
                    }
                }
            }
        }

        // ── Inline QuickLook Preview (Space to toggle) ──
        Rectangle {
            visible: !!filesRoot.peekItem
            Layout.fillWidth: true
            implicitHeight: peekRow.implicitHeight + 20
            radius: S.DS.rCard
            color: S.DS.washWell

            RowLayout {
                id: peekRow
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 10 }
                spacing: 12

                Item {
                    Layout.preferredWidth: 44
                    Layout.preferredHeight: 44
                    Rectangle {
                        visible: !filesRoot.peekItem?.is_image || peekThumb.status !== Image.Ready
                        anchors.fill: parent
                        radius: S.DS.rThumb
                        color: S.DS.washSubtle
                    }
                    Image {
                        id: peekThumb
                        visible: filesRoot.peekItem?.is_image === true && status === Image.Ready
                        anchors.fill: parent
                        source: filesRoot.visible && filesRoot.peekItem?.is_image === true ? filesRoot.encodeFileUrl(filesRoot.peekItem.path) : ""
                        sourceSize.width: 128
                        sourceSize.height: 128
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                    }
                    S.TGlyph {
                        visible: !filesRoot.peekItem?.is_image || peekThumb.status !== Image.Ready
                        anchors.centerIn: parent
                        text: filesRoot.fileGlyph(filesRoot.peekItem?.entry)
                        size: 22
                        ink: "accent"
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    S.TText {
                        Layout.fillWidth: true
                        text: filesRoot.peekItem?.name || ""
                        role: "row"
                        size: 14
                        wght: 560
                        ink: "main"
                        elide: Text.ElideMiddle
                    }
                    S.TText {
                        Layout.fillWidth: true
                        text: [
                            filesRoot.peekItem?.kindLabel || "",
                            filesRoot.formatSize(filesRoot.peekItem?.size),
                            filesRoot.formatShortDate(filesRoot.peekItem?.mtime),
                            filesRoot.peekItem?.origin || ""
                        ].filter(Boolean).join(" · ")
                        role: "meta"
                        size: 13
                        tabular: true
                        ink: "sec"
                        elide: Text.ElideRight
                    }
                }

                S.TButton {
                    compact: true
                    variant: "subtle"
                    text: "Open"
                    onClicked: filesRoot.openItemEntry(filesRoot.peekItem)
                }
                S.TButton {
                    compact: true
                    variant: "word"
                    text: "Close"
                    onClicked: filesRoot.peekPath = ""
                }
            }
        }

        // ── Open Borderless File Canvas (List / Grid — no heavy dark container slab!) ──
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            S.TText {
                visible: filesRoot.errorText.length > 0 || filesRoot.visibleFiles.length === 0
                anchors.centerIn: parent
                text: filesRoot.errorText.length > 0 ? filesRoot.errorText
                    : (filesRoot.viewMode === 3 ? "No duplicate filenames found."
                    : (filesRoot.searchQuery.length > 0 ? "No matching files." : "This folder is empty."))
                role: "row"
                size: 14
                ink: "meta"
            }

            // LIST VIEW (kind-specific icons, kind · size meta, quiet Preview & Ask hover actions)
            ListView {
                id: filesList
                visible: filesRoot.viewMode !== 1 && filesRoot.errorText.length === 0 && filesRoot.visibleFiles.length > 0
                anchors.fill: parent
                clip: true
                spacing: 2
                model: visible ? filesRoot.visibleFiles : []
                ScrollBar.vertical: StyledScrollBar {}
                onMovementEnded: if (!filesRoot.syncingView) filesScrollSaveTimer.restart()
                onContentYChanged: if (!filesRoot.syncingView && moving) filesScrollSaveTimer.restart()

                delegate: Item {
                    id: fRow
                    required property var modelData
                    required property int index

                    readonly property bool isSel: !!filesRoot.selectedPaths[modelData.path]
                    readonly property bool isFocused: !!filesRoot.focusedFileItem && filesRoot.focusedFileItem.path === modelData.path
                    readonly property bool prevSel: index > 0 && !!filesRoot.selectedPaths[filesRoot.visibleFiles[index - 1]?.path]
                    readonly property bool nextSel: (index + 1 < filesRoot.visibleFiles.length) && !!filesRoot.selectedPaths[filesRoot.visibleFiles[index + 1]?.path]
                    readonly property bool showGhostRename: modelData.targetName.length > 0 && modelData.targetName !== modelData.name

                    width: filesList.width
                    height: showGhostRename || modelData.origin.length > 0 ? 54 : 46
                    activeFocusOnTab: true
                    Keys.onReturnPressed: filesRoot.openItemEntry(fRow.modelData)
                    Keys.onSpacePressed: event => {
                        filesRoot.lastClickedIdx = fRow.index;
                        filesRoot.toggleQuickLookPeek(fRow.modelData.path);
                        event.accepted = true;
                    }

                    // Passive HoverHandler keeps row hovered smoothly while pointer moves onto Preview/Ask buttons (zero flicker).
                    HoverHandler { id: fRowHover }

                    S.TFocusRing {
                        shown: fRow.activeFocus
                        corner: S.DS.rControl
                        outset: 0
                    }

                    // Contiguous selection wash + subtle focused-row coupling with bottom inspector
                    Rectangle {
                        anchors { fill: parent; topMargin: (fRow.isSel && fRow.prevSel) ? 0 : 1; bottomMargin: (fRow.isSel && fRow.nextSel) ? 0 : 1 }
                        radius: fRow.isSel
                            ? ((fRow.prevSel && fRow.nextSel) ? 2 : S.DS.rControl)
                            : S.DS.rControl
                        color: fRow.isSel ? S.DS.washActive
                            : (fRow.isFocused ? S.DS.washSubtle : (fRowHover.hovered ? S.DS.washTray : "transparent"))
                        Behavior on color { ColorAnimation { duration: S.DS.dur(80) } }

                        Rectangle {
                            visible: fRow.isSel && fRow.prevSel
                            anchors { left: parent.left; right: parent.right; top: parent.top }
                            height: S.DS.rControl
                            color: parent.color
                        }
                        Rectangle {
                            visible: fRow.isSel && fRow.nextSel
                            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                            height: S.DS.rControl
                            color: parent.color
                        }
                    }

                    MouseArea {
                        id: fRowMa
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onPressed: S.DS.markPointer()
                        onClicked: mouse => {
                            fRow.forceActiveFocus();
                            filesRoot.toggleSelectIndex(fRow.index, !!(mouse.modifiers & Qt.ShiftModifier));
                        }
                        onDoubleClicked: filesRoot.openItemEntry(fRow.modelData)
                    }

                    RowLayout {
                        anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                        spacing: 12

                        // Kind-specific icon or soft 24px framed photo thumbnail (falls back cleanly if image fails or is loading)
                        Item {
                            Layout.preferredWidth: 28
                            Layout.preferredHeight: 28
                            Rectangle {
                                visible: fRow.modelData.is_image && rowThumb.status === Image.Ready
                                anchors.centerIn: parent
                                width: 24
                                height: 24
                                radius: 6
                                color: S.DS.washSubtle
                                clip: true
                                Image {
                                    id: rowThumb
                                    anchors { fill: parent; margins: 2 }
                                    source: filesRoot.visible && fRow.modelData.is_image ? filesRoot.encodeFileUrl(fRow.modelData.path) : ""
                                    sourceSize.width: 64
                                    sourceSize.height: 64
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    opacity: 0.88
                                }
                            }
                            S.TGlyph {
                                visible: !fRow.modelData.is_image || rowThumb.status !== Image.Ready
                                anchors.centerIn: parent
                                text: filesRoot.fileGlyph(fRow.modelData.entry)
                                size: 20
                                ink: filesRoot.fileGlyphInk(fRow.modelData)
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 1

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                S.TText {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: fRow.modelData.name
                                    role: "row"
                                    size: 14
                                    wght: fRow.modelData.is_dir ? 540 : 460
                                    ink: fRow.showGhostRename ? "meta" : "main"
                                    elide: Text.ElideMiddle
                                }
                                S.TText {
                                    visible: fRow.showGhostRename
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: `→ ${fRow.modelData.targetName}`
                                    role: "mono"
                                    size: 13
                                    ink: fRow.modelData.hasCollision ? "risk" : "agent"
                                    elide: Text.ElideMiddle
                                }
                            }

                            S.TText {
                                visible: fRow.modelData.origin.length > 0
                                Layout.fillWidth: true
                                text: fRow.modelData.origin
                                role: "meta"
                                size: 13
                                ink: "meta"
                                elide: Text.ElideRight
                            }
                        }

                        // Quiet hover actions (Preview, Ask)
                        S.TButton {
                            visible: fRowHover.hovered && !fRow.modelData.is_dir
                            compact: true
                            variant: "word"
                            text: "Preview"
                            onClicked: filesRoot.peekPath = (filesRoot.peekPath === fRow.modelData.path ? "" : fRow.modelData.path)
                        }

                        S.TButton {
                            visible: fRowHover.hovered && !fRow.modelData.is_dir
                            compact: true
                            variant: "word"
                            text: "Ask"
                            onClicked: filesRoot.askAboutFile(fRow.modelData)
                        }

                        // Kind · Size metadata
                        S.TText {
                            visible: !fRowHover.hovered
                            text: [
                                fRow.modelData.kindLabel,
                                (!fRow.modelData.is_dir && fRow.modelData.size > 0) ? filesRoot.formatSize(fRow.modelData.size) : ""
                            ].filter(Boolean).join(" · ")
                            role: "meta"
                            size: 13
                            tabular: true
                            ink: "meta"
                        }
                    }
                }
            }

            // PHOTO / FILE GRID VIEW
            GridView {
                id: filesGrid
                visible: filesRoot.viewMode === 1 && filesRoot.errorText.length === 0 && filesRoot.visibleFiles.length > 0
                anchors.fill: parent
                clip: true
                readonly property int cols: width >= 820 ? 4 : (width >= 500 ? 3 : 2)
                cellWidth: Math.floor(width / cols)
                cellHeight: Math.round(cellWidth * 0.90)
                model: visible ? filesRoot.visibleFiles : []
                ScrollBar.vertical: StyledScrollBar {}
                onMovementEnded: if (!filesRoot.syncingView) filesScrollSaveTimer.restart()
                onContentYChanged: if (!filesRoot.syncingView && moving) filesScrollSaveTimer.restart()

                delegate: Item {
                    id: gCell
                    required property var modelData
                    required property int index
                    readonly property bool isSel: !!filesRoot.selectedPaths[modelData.path]

                    width: filesGrid.cellWidth
                    height: filesGrid.cellHeight
                    activeFocusOnTab: true
                    Keys.onReturnPressed: filesRoot.openItemEntry(gCell.modelData)
                    Keys.onSpacePressed: event => {
                        filesRoot.lastClickedIdx = gCell.index;
                        filesRoot.toggleQuickLookPeek(gCell.modelData.path);
                        event.accepted = true;
                    }

                    Rectangle {
                        anchors { fill: parent; margins: 4 }
                        radius: S.DS.rCard
                        color: gCell.isSel ? S.DS.washActive : (gMa.containsMouse ? S.DS.washSubtle : "transparent")
                        Behavior on color { ColorAnimation { duration: S.DS.dur(80) } }
                    }

                    S.TFocusRing {
                        shown: gCell.activeFocus
                        corner: S.DS.rCard
                        outset: 0
                        anchors.margins: 4
                    }

                    MouseArea {
                        id: gMa
                        anchors { fill: parent; margins: 4 }
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onPressed: S.DS.markPointer()
                        onClicked: mouse => {
                            gCell.forceActiveFocus();
                            filesRoot.toggleSelectIndex(gCell.index, !!(mouse.modifiers & Qt.ShiftModifier));
                        }
                        onDoubleClicked: filesRoot.openItemEntry(gCell.modelData)
                    }

                    ColumnLayout {
                        anchors { fill: parent; margins: 10 }
                        spacing: 6

                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true

                            Rectangle {
                                visible: !gCell.modelData.is_image || gridThumb.status !== Image.Ready
                                anchors.fill: parent
                                radius: S.DS.rThumb
                                color: S.DS.washTray
                            }
                            Image {
                                id: gridThumb
                                visible: gCell.modelData.is_image && status === Image.Ready
                                anchors.fill: parent
                                source: filesRoot.visible && gCell.modelData.is_image ? filesRoot.encodeFileUrl(gCell.modelData.path) : ""
                                sourceSize.width: 320
                                sourceSize.height: 240
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                smooth: true
                            }
                            S.TGlyph {
                                visible: !gCell.modelData.is_image || gridThumb.status !== Image.Ready
                                anchors.centerIn: parent
                                text: filesRoot.fileGlyph(gCell.modelData.entry)
                                size: 28
                                ink: filesRoot.fileGlyphInk(gCell.modelData)
                            }
                        }

                        S.TText {
                            Layout.fillWidth: true
                            text: gCell.modelData.name
                            role: "meta"
                            size: 13
                            ink: gMa.containsMouse || gCell.isSel ? "main" : "sec"
                            elide: Text.ElideMiddle
                        }
                    }
                }
            }
        }

        // ── Unboxed Folder Breakdown & Selected File Strip (directly on the raised sheet, proportional byte bars) ──
        ColumnLayout {
            id: overviewCol
            visible: filesRoot.viewMode !== 1 && filesRoot.errorText.length === 0 && filesRoot.visibleFiles.length > 0 && !filesRoot.peekItem
            Layout.fillWidth: true
            spacing: 10

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 2
                radius: 1
                color: S.DS.washSubtle
            }

            // Folder breakdown by kind with real byte-proportional bars
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6

                S.TText {
                    text: "In this folder"
                    role: "meta"
                    size: 13
                    wght: 560
                    ink: "sec"
                }

                Repeater {
                    model: filesRoot.visible ? filesRoot.kindBreakdown.slice(0, 4) : []
                    delegate: RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 10

                        S.TText {
                            Layout.preferredWidth: 108
                            text: modelData.label
                            role: "meta"
                            size: 13
                            ink: "sec"
                            elide: Text.ElideRight
                        }

                        Item {
                            Layout.preferredWidth: 80
                            Layout.preferredHeight: 6
                            Rectangle {
                                anchors.fill: parent
                                radius: 3
                                color: S.DS.washSubtle
                            }
                            Rectangle {
                                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                                width: Math.max(4, Math.round(80 * Math.min(1, modelData.frac)))
                                height: 6
                                radius: 3
                                color: S.DS.accent
                            }
                        }

                        S.TText {
                            Layout.fillWidth: true
                            text: `${modelData.count} item${modelData.count === 1 ? "" : "s"}${modelData.bytes > 0 ? " · " + filesRoot.formatSize(modelData.bytes) : ""}`
                            role: "meta"
                            size: 13
                            tabular: true
                            ink: "meta"
                            horizontalAlignment: Text.AlignRight
                            elide: Text.ElideRight
                        }
                    }
                }
            }

            // Subtle tonal separator between folder breakdown and selected-file inspector
            Rectangle {
                visible: !!filesRoot.focusedFileItem
                Layout.fillWidth: true
                Layout.topMargin: 2
                implicitHeight: 2
                radius: 1
                color: S.DS.washSubtle
            }

            // Selected (or top) file action strip — directly on the sheet (zero nested card!)
            RowLayout {
                id: selSummaryRow
                visible: !!filesRoot.focusedFileItem
                Layout.fillWidth: true
                spacing: 10

                S.TGlyph {
                    text: filesRoot.fileGlyph(filesRoot.focusedFileItem?.entry)
                    size: 18
                    ink: filesRoot.focusedFileItem ? filesRoot.fileGlyphInk(filesRoot.focusedFileItem) : "sec"
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 1

                    S.TText {
                        Layout.fillWidth: true
                        text: filesRoot.focusedFileItem?.name || ""
                        role: "row"
                        size: 13
                        wght: 540
                        ink: "main"
                        elide: Text.ElideMiddle
                    }

                    S.TText {
                        Layout.fillWidth: true
                        text: [
                            filesRoot.focusedFileItem?.kindLabel || "",
                            (!filesRoot.focusedFileItem?.is_dir && (filesRoot.focusedFileItem?.size ?? 0) > 0) ? filesRoot.formatSize(filesRoot.focusedFileItem?.size) : "",
                            filesRoot.formatShortDate(filesRoot.focusedFileItem?.mtime),
                            filesRoot.focusedFileItem?.origin || ""
                        ].filter(Boolean).join(" · ")
                        role: "meta"
                        size: 13
                        tabular: true
                        ink: "meta"
                        elide: Text.ElideRight
                    }
                }

                S.TButton {
                    compact: true
                    variant: "subtle"
                    text: "Open"
                    onClicked: if (filesRoot.focusedFileItem) filesRoot.openItemEntry(filesRoot.focusedFileItem)
                }

                S.TButton {
                    visible: !!filesRoot.focusedFileItem && !filesRoot.focusedFileItem.is_dir
                    compact: true
                    variant: "word"
                    text: "Ask"
                    onClicked: if (filesRoot.focusedFileItem) filesRoot.askAboutFile(filesRoot.focusedFileItem)
                }
            }
        }

        // ── Quiet Footer: Open in Files (left) + Apply Moves / Put back (right) ──
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            S.TButton {
                visible: !filesRoot.isResultsMode && filesRoot.dirPath.length > 0
                compact: true
                variant: "word"
                icon: "open_in_new"
                text: "Open in Files"
                onClicked: Quickshell.execDetached([`${Directories.tacitBin}/files-open`, filesRoot.dirPath])
            }

            Item { Layout.fillWidth: true }

            S.TButton {
                visible: !!filesRoot.lastBatchUndo
                compact: true
                variant: "subtle"
                icon: "undo"
                text: "Put back"
                onClicked: filesRoot.undoLastBatch()
            }

            S.TButton {
                visible: filesRoot.plannedMoves.length > 0
                compact: true
                variant: "primary"
                enabled: !filesRoot.applyingBatch
                text: filesRoot.applyingBatch ? "Applying…" : `Apply ${filesRoot.plannedMoves.length} move${filesRoot.plannedMoves.length === 1 ? "" : "s"}`
                onClicked: filesRoot.applyBatchMoves()
            }
        }
    }
}
