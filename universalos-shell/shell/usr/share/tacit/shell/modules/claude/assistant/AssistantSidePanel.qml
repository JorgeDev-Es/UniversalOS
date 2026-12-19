import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S
import ".."

/**
 * Peer Split Canvas Host inside Praxis Assistant — 100% Stratum Arena compliance.
 * Hosts all 5 Full-Depth Standalone Workspaces via lazy Loaders (0 MB/CPU for hidden workspaces):
 *   1. `document` -> RichDocEditor v3 + Versions scrubber + Export (.md/.docx/.pdf/Graphis/Promote)
 *   2. `web`      -> ThyrisWebWorkspace (Pure Stratum QML: Reader | Claims & Diffs | DOM Tables | Watch Page)
 *   3. `table`    -> SheetChartStudio (Formulas, Currency Diffs, Row Proof, Blur-Bridged Sheet | Chart)
 *   4. `image`/`pdf` -> MediaPdfStudio (Lazy QtQuick.Pdf, Spatial Pins, GPU Tone, Matte #121112 Redact)
 *   5. `files`    -> FilesBatchStudio (Breadcrumbs, 4 Views, Pattern Rename, Collisions, QuickLook Peek, Batch Apply)
 * Plus `brief` fallback view and unified S.InlineTellPopover (Ctrl+K 0ms instant).
 */
Item {
    id: panel

    property var model: null
    property real maxWidth: 760
    property bool over: false
    property bool expanded: false
    property color base: "transparent"

    signal toggleExpandRequested()

    readonly property real floatingPillInset: (panel.expanded && !panel.over) ? 84 : 0

    readonly property var view: panel.model?.panelView ?? null
    readonly property string kind: String(panel.view?.kind ?? "")
    readonly property bool open: !!panel.view && panel.kind.length > 0
    readonly property bool canGoBack: (panel.model?.panelBackStack?.length ?? 0) > 0

    visible: panel.open
    clip: true

    // Remembered workspace specs per tab so the S.TSegmented workspace switcher swaps smoothly
    property var workspaceCache: ({})
    // Preserved live studio edits across tab switches and View file -> Back
    property var tableStateStore: ({})
    property var mediaStateStore: ({})

    function tableKeyOf(v) {
        const title = String(v?.title ?? "Table").trim() || "Table";
        const sess = String(v?.session ?? "").trim();
        return `${title}::${sess}`;
    }

    function tableStateFor(v) {
        if (!v || v.kind !== "table") return null;
        return panel.tableStateStore[panel.tableKeyOf(v)] ?? null;
    }

    function saveTableSnapshot(snap) {
        if (!snap || !snap.key) return;
        const nextStore = Object.assign({}, panel.tableStateStore);
        nextStore[snap.key] = snap;
        panel.tableStateStore = nextStore;
        if (panel.workspaceCache["table"]) {
            const nextCache = Object.assign({}, panel.workspaceCache);
            nextCache["table"] = Object.assign({}, nextCache["table"], {
                columns: snap.columns,
                rows: snap.rows
            });
            panel.workspaceCache = nextCache;
        }
    }

    function mediaStateFor(p) {
        const clean = String(p ?? "").trim();
        if (!clean.length) return null;
        return panel.mediaStateStore[clean] ?? null;
    }

    function saveMediaSnapshot(snap) {
        if (!snap || !snap.path) return;
        const nextStore = Object.assign({}, panel.mediaStateStore);
        nextStore[snap.path] = snap;
        panel.mediaStateStore = nextStore;
        if (panel.workspaceCache["media"] && String(panel.workspaceCache["media"].path ?? "") === snap.path) {
            const nextCache = Object.assign({}, panel.workspaceCache);
            nextCache["media"] = Object.assign({}, nextCache["media"], {
                page: Number(snap.currentPage ?? 0) + 1
            });
            panel.workspaceCache = nextCache;
        }
    }
    readonly property var availableWorkspaces: {
        const order = [
            { key: "document", label: "Document" },
            { key: "web", label: (panel.model?.webSources?.length ?? 0) > 0 ? `Web (${panel.model.webSources.length})` : "Web" },
            { key: "table", label: "Sheet" },
            { key: "media", label: "Media" },
            { key: "files", label: "Files" }
        ];
        const activeKey = (panel.kind === "image" || panel.kind === "pdf") ? "media" : panel.kind;
        const out = [];
        for (let i = 0; i < order.length; i++) {
            const w = order[i];
            const hasWeb = w.key === "web" && (panel.model?.webSources?.length ?? 0) > 0;
            if (w.key === activeKey || !!panel.workspaceCache[w.key] || hasWeb) {
                out.push(w);
            }
        }
        return out;
    }

    readonly property int activeWorkspaceIdx: {
        const activeKey = (panel.kind === "image" || panel.kind === "pdf") ? "media" : panel.kind;
        const list = panel.availableWorkspaces;
        for (let i = 0; i < list.length; i++) {
            if (list[i].key === activeKey) return i;
        }
        return 0;
    }

    // ── Remembered width with draggable left grip ──
    FileView {
        id: widthFile
        path: `${Directories.state}/user/assistant-panel-width.txt`
        printErrors: false
        onLoaded: {
            const n = Number((widthFile.text() || "").trim());
            if (n >= 360) panel.chosenWidth = n;
        }
    }
    property real chosenWidth: 540
    implicitWidth: panel.open ? ((panel.over || panel.expanded) ? panel.maxWidth : Math.max(360, Math.min(panel.chosenWidth, panel.maxWidth))) : 0
    Behavior on implicitWidth {
        enabled: !grip.pressed
        NumberAnimation { duration: S.DS.dur(180); easing.type: Easing.OutCubic }
    }

    // Warm Stratum lift in dark mode (+5–7 luminance steps over recessed bed on Moss & Dusk)
    readonly property color liftedSheetTone: S.DS.darkMode
        ? ColorUtils.mix(S.DS.inkMain, S.DS.baseWarm, 0.035)
        : S.DS.baseWarm

    // Surface plane: 100% opaque lifted sheet in narrow full-sheet takeover (panel.over); 0.97 lifted sheet in split/expanded view
    Rectangle {
        anchors.fill: parent
        radius: S.DS.rCard
        color: panel.over
            ? Qt.rgba(panel.liftedSheetTone.r, panel.liftedSheetTone.g, panel.liftedSheetTone.b, 1.0)
            : Qt.rgba(panel.liftedSheetTone.r, panel.liftedSheetTone.g, panel.liftedSheetTone.b, 0.97)
    }

    // Draggable left resize grip (split mode only — hidden during narrow takeover or expanded focus mode)
    MouseArea {
        id: grip
        visible: !panel.over && !panel.expanded
        anchors { left: parent.left; top: parent.top; bottom: parent.bottom; leftMargin: -3 }
        width: 7
        z: 10
        hoverEnabled: true
        cursorShape: Qt.SplitHCursor
        property real startX: 0
        property real startWidth: 0
        onPressed: m => { startX = mapToGlobal(m.x, 0).x; startWidth = panel.implicitWidth; }
        onPositionChanged: m => {
            if (!pressed) return;
            panel.chosenWidth = Math.max(360, Math.min(panel.maxWidth, startWidth - (mapToGlobal(m.x, 0).x - startX)));
        }
        onReleased: widthFile.setText(Math.round(panel.chosenWidth) + "\n")
    }

    // ── Quiet panel status toast ──
    property string toastMessage: ""
    Timer {
        id: toastFade
        interval: 2800
        onTriggered: panel.toastMessage = ""
    }
    function showToast(msg) {
        const s = String(msg ?? "").trim();
        if (!s.length) return;
        panel.toastMessage = s;
        toastFade.restart();
    }

    // ── Shared path helpers ──
    function fileExt(p) {
        const name = String(p ?? "").split("/").pop() || "";
        const i = name.lastIndexOf(".");
        return i >= 0 ? name.slice(i + 1).toLowerCase() : "";
    }

    function isCodePath(p) {
        return ["js", "ts", "tsx", "jsx", "mjs", "cjs", "py", "rs", "go", "c", "h", "cpp", "hpp",
            "qml", "json", "yaml", "yml", "toml", "sh", "bash", "zsh", "css", "html", "xml",
            "sql", "csv", "tsv", "ini", "conf", "env", "log"].includes(panel.fileExt(p));
    }

    function parentDirOf(p) {
        const clean = String(p ?? "").replace(/\/+$/, "");
        const idx = clean.lastIndexOf("/");
        if (idx <= 0) return "/";
        return clean.slice(0, idx);
    }

    function encodeFileUrl(p) {
        const clean = String(p ?? "");
        return clean.length > 0 ? "file://" + clean.split("/").map(encodeURIComponent).join("/") : "";
    }

    function slugifyName(title, ext) {
        const base = String(title ?? "note").toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "") || "note";
        return `${base}.${ext}`;
    }

    function friendlyTitle(rawTitle, viewKind) {
        let s = String(rawTitle ?? "").trim();
        if (!s.length) return "";
        if (viewKind === "document" || viewKind === "pdf" || viewKind === "image") {
            s = s.replace(/\.(md|markdown|txt|pdf|png|jpe?g|webp|gif)$/i, "").replace(/[-_]+/g, " ").replace(/\s+/g, " ").trim();
        }
        return s;
    }

    // ── Document Studio state (co-editing, versions, export, conflict safety) ──
    property string docPath: ""
    property string docTab: "rich"          // "rich" | "source"
    property string docTool: ""             // "" | "outline" | "insert" | "versions" | "comments" | "find"
    property bool docExportOpen: false
    property string docText: ""
    property double docSyncedMtime: 0
    property bool docWriteInFlight: false
    property string docLastWrittenText: ""
    property bool docDirty: false
    readonly property bool hasUnsavedChanges: panel.docDirty || panel.docWriteInFlight
    property bool docSuppressChange: false
    property string docSyncLabel: ""
    property string docError: ""
    property bool docHasConflict: false
    property string docConflictContent: ""
    property double docConflictMtime: 0
    property bool docCopied: false

    // Document versions scrubber state
    property var docVersions: []
    property int docPreviewVersion: -1
    property int docPreviewLoadedVersion: -1
    property bool docPreviewLoading: false
    property string docPreviewContent: ""
    property string docPreviewMeta: ""

    function isNotFoundMessage(msg) {
        const s = String(msg ?? "").toLowerCase();
        return s.includes("no such file") || s.includes("not found") || s.includes("os error 2") || s.includes("enoent");
    }

    function isCreatableNotePath(p) {
        const e = panel.fileExt(p);
        return e === "md" || e === "markdown" || e === "txt" || e === "org" || e === "";
    }

    function handleEscape() {
        if (inlineTell.visible) {
            inlineTell.dismiss();
            return true;
        }
        if (panel.docExportOpen) {
            panel.docExportOpen = false;
            return true;
        }
        if (panel.docTool.length > 0) {
            panel.docTool = "";
            panel.docPreviewVersion = -1;
            panel.docPreviewLoadedVersion = -1;
            panel.docPreviewLoading = false;
            return true;
        }
        if (panel.kind === "document" && docStudioLoader.item?.richEditor && typeof docStudioLoader.item.richEditor.handleEscape === "function") {
            if (docStudioLoader.item.richEditor.handleEscape()) return true;
        }
        if (panel.kind === "files" && filesStudioLoader.item && typeof filesStudioLoader.item.handleEscape === "function") {
            if (filesStudioLoader.item.handleEscape()) return true;
        }
        if (panel.kind === "table" && sheetStudioLoader.item && typeof sheetStudioLoader.item.handleEscape === "function") {
            if (sheetStudioLoader.item.handleEscape()) return true;
        }
        if ((panel.kind === "image" || panel.kind === "pdf") && mediaStudioLoader.item && typeof mediaStudioLoader.item.handleEscape === "function") {
            if (mediaStudioLoader.item.handleEscape()) return true;
        }
        if (panel.kind === "web" && webStudioLoader.item && typeof webStudioLoader.item.handleEscape === "function") {
            if (webStudioLoader.item.handleEscape()) return true;
        }
        if (panel.canGoBack && panel.model && typeof panel.model.panelGoBack === "function") {
            panel.model.panelGoBack();
            return true;
        }
        return false;
    }

    Keys.onEscapePressed: event => {
        if (panel.handleEscape()) {
            event.accepted = true;
        }
    }

    Timer { id: docCopiedReset; interval: 1800; onTriggered: panel.docCopied = false }
    Timer {
        id: docSyncFade
        interval: 3200
        onTriggered: {
            if (!panel.docDirty && !panel.docHasConflict) {
                const ed = docStudioLoader.item?.richEditor;
                panel.docSyncLabel = ed && ed.hasHumanEdits ? "Saved · Edited by you" : "Saved";
            }
        }
    }
    Timer {
        id: docSaveTimer
        interval: 450
        onTriggered: panel.saveDocument(false)
    }

    FileView {
        id: docDiskWatch
        path: panel.open && panel.kind === "document" && panel.docPath.length > 0 ? panel.docPath : ""
        watchChanges: true
        blockLoading: false
        printErrors: false
        onFileChanged: panel.onDocDiskChanged()
        onLoaded: {
            if (panel.kind === "document" && panel.docPath.length > 0 && (!panel.model?.host || !panel.model?.connected) && !panel.docDirty) {
                panel.applyDocText(docDiskWatch.text(), 0, "Saved", false);
            }
        }
    }

    Connections {
        target: panel.model
        function onDocContentPatched(path, content, mtime) {
            const p = String(path ?? "").trim();
            if (!panel.docPath.length || p !== panel.docPath) return;
            docSaveTimer.stop();
            const hasFullContent = typeof content === "string" && typeof mtime === "number" && mtime > 0;
            if (hasFullContent) {
                panel.docWriteInFlight = false;
                panel.docLastWrittenText = content;
                panel.applyDocText(content, mtime, "Put back", false);
                panel.refreshDocVersions();
                return;
            }
            if (panel.model?.host && panel.model?.connected) {
                const targetPath = panel.docPath;
                panel.model.host.request({ op: "file_read", path: targetPath }, r => {
                    if (!panel || panel.docPath !== targetPath || (r?.ev !== "file_read" && !r?.ok)) return;
                    const incoming = String(r.content ?? "");
                    const diskMtime = Number(r.mtime ?? 0);
                    panel.docWriteInFlight = false;
                    panel.docLastWrittenText = incoming;
                    panel.applyDocText(incoming, diskMtime, "Updated", false);
                    panel.refreshDocVersions();
                });
            }
        }
    }

    function applyDocText(content, mtime, note, fromAgent) {
        const str = String(content ?? "");
        panel.docSuppressChange = true;
        panel.docText = str;
        const studio = docStudioLoader.item;
        if (studio) {
            if (studio.sourceArea && studio.sourceArea.text !== str) studio.sourceArea.text = str;
            if (studio.richEditor) {
                if (fromAgent) studio.richEditor.loadFromMarkdown(str, true);
                else studio.richEditor.markdown = str;
            }
        }
        panel.docSuppressChange = false;
        panel.docSyncedMtime = Number(mtime ?? 0);
        panel.docDirty = false;
        panel.docHasConflict = false;
        panel.docConflictContent = "";
        panel.docError = "";
        panel.docSyncLabel = note || "Saved";
        if (note === "Updated from chat") docSyncFade.restart();
    }

    function loadDocument(path) {
        const clean = String(path ?? "").trim();
        docSaveTimer.stop();
        panel.docPath = clean;
        panel.docTab = panel.isCodePath(clean) ? "source" : "rich";
        panel.docTool = "";
        panel.docExportOpen = false;
        panel.docDirty = false;
        panel.docHasConflict = false;
        panel.docConflictContent = "";
        panel.docError = "";
        panel.docSyncedMtime = 0;
        panel.docWriteInFlight = false;
        panel.docLastWrittenText = "";
        panel.docVersions = [];
        panel.docPreviewVersion = -1;
        panel.docPreviewLoadedVersion = -1;
        panel.docPreviewLoading = false;
        panel.docPreviewContent = "";
        panel.docSyncLabel = clean.length > 0 ? "Loading…" : "";
        if (docStudioLoader.item?.richEditor) docStudioLoader.item.richEditor.resetForDocument();
        if (!clean.length) return;
        if (panel.model?.host && panel.model?.connected) {
            panel.model.host.request({ op: "file_read", path: clean }, r => {
                if (!panel || panel.docPath !== clean) return;
                if (r?.ev === "file_read" || r?.ok) {
                    panel.applyDocText(r.content ?? "", r.mtime ?? 0, "Saved", false);
                    panel.refreshDocVersions();
                } else if (panel.isNotFoundMessage(r?.message) && panel.isCreatableNotePath(clean)) {
                    panel.applyDocText("", 0, "New note", false);
                } else {
                    panel.docError = r?.message || "Could not open file.";
                    panel.docSyncLabel = "";
                }
            });
        } else {
            panel.applyDocText("", 0, "Offline · Not saved yet", false);
            docDiskWatch.reload();
        }
    }

    function refreshDocVersions() {
        if (!panel.docPath.length || !panel.model?.host || !panel.model?.connected) return;
        const targetPath = panel.docPath;
        panel.model.host.request({ op: "doc_versions_list", path: targetPath }, r => {
            if (!panel || panel.docPath !== targetPath) return;
            if (Array.isArray(r?.versions)) {
                panel.docVersions = r.versions;
            }
        });
    }

    function previewDocVersion(verNum) {
        if (!panel.docPath.length || !panel.model?.host || !panel.model?.connected) return;
        const targetPath = panel.docPath;
        panel.docPreviewVersion = verNum;
        panel.docPreviewLoadedVersion = -1;
        panel.docPreviewLoading = true;
        panel.docPreviewContent = "";
        panel.docPreviewMeta = `Loading v${verNum}…`;
        panel.model.host.request({ op: "doc_version_get", path: targetPath, version: verNum }, r => {
            if (!panel || panel.docPath !== targetPath || panel.docPreviewVersion !== verNum) return;
            panel.docPreviewLoading = false;
            if (r?.ok || r?.content !== undefined) {
                panel.docPreviewContent = String(r.content ?? "");
                panel.docPreviewLoadedVersion = verNum;
                panel.docPreviewMeta = `v${verNum} · ${r.actor || "saved"}${r.label ? " · " + r.label : ""}`;
            } else {
                panel.docPreviewMeta = `Could not load v${verNum}`;
            }
        });
    }

    function restorePreviewedVersion() {
        if (panel.docPreviewVersion < 0 || panel.docPreviewLoading || panel.docPreviewLoadedVersion !== panel.docPreviewVersion) return;
        const restoredVer = panel.docPreviewVersion;
        panel.applyDocText(panel.docPreviewContent, panel.docSyncedMtime, `Restored v${restoredVer}`, false);
        panel.docDirty = true;
        panel.docPreviewVersion = -1;
        panel.docPreviewLoadedVersion = -1;
        panel.docPreviewLoading = false;
        panel.saveDocument(false);
        panel.showToast(`Restored version v${restoredVer}`);
    }

    function exportDocument(format) {
        panel.docExportOpen = false;
        if (!panel.docPath.length) return;
        if (format === "md") {
            if (!panel.model?.host || !panel.model?.connected) {
                panel.showToast("Offline — reconnect to save note");
                return;
            }
            docSaveTimer.stop();
            panel.saveDocument(false, (ok, errMsg) => {
                if (!panel) return;
                panel.showToast(ok ? "Saved note" : (errMsg || "Could not save note"));
            });
            return;
        }
        if (format === "graphis") {
            Quickshell.execDetached([`${Directories.tacitBin}/code-open`, panel.docPath]);
            panel.showToast("Opened in editor");
            return;
        }
        if (format === "promote") {
            Quickshell.execDetached([`${Directories.tacitBin}/code-open`, panel.parentDirOf(panel.docPath)]);
            panel.showToast("Opened folder as a coding project");
            return;
        }
        const ext = format === "docx" ? "docx" : (format === "pdf" ? "pdf" : "html");
        const dot = panel.docPath.lastIndexOf(".");
        const stem = dot > panel.docPath.lastIndexOf("/") ? panel.docPath.slice(0, dot) : panel.docPath;
        const dest = `${stem}.${ext}`;
        const exportPath = panel.docPath;
        const modelRef = panel.model;
        const runExport = () => {
            if (!modelRef?.host) return;
            modelRef.host.request({ op: "doc_export", path: exportPath, format: ext, dest: dest }, r => {
                if (!panel) return;
                if (r?.ok || r?.dest) {
                    const outBase = String(r.dest || dest).split("/").pop();
                    panel.showToast(`Exported ${outBase}`);
                } else {
                    panel.showToast(r?.message || `Could not export .${ext}`);
                }
            });
        };
        if (panel.model?.host && panel.model?.connected) {
            if (panel.docDirty || docSaveTimer.running) {
                docSaveTimer.stop();
                panel.saveDocument(false, (ok, errMsg) => {
                    if (!ok) {
                        if (panel) panel.showToast(errMsg || `Could not save before exporting .${ext}`);
                        return;
                    }
                    runExport();
                });
            } else {
                runExport();
            }
        } else {
            Quickshell.clipboardText = panel.docText;
            panel.showToast(`Copied text (offline; reconnect to save as .${ext})`);
        }
    }

    function onDocDiskChanged() {
        if (panel.kind !== "document" || !panel.docPath.length) return;
        if (panel.docWriteInFlight) return;
        const targetPath = panel.docPath;
        if (panel.model?.host && panel.model?.connected) {
            panel.model.host.request({ op: "file_read", path: targetPath }, r => {
                if (!panel || panel.docPath !== targetPath || (r?.ev !== "file_read" && !r?.ok)) return;
                const incoming = String(r.content ?? "");
                const diskMtime = Number(r.mtime ?? 0);
                // Reconcile strictly by mtime + content instead of a blind time window
                if (diskMtime > 0 && diskMtime === panel.docSyncedMtime && incoming === panel.docText) return;
                if (!panel.docDirty && incoming === panel.docLastWrittenText && incoming === panel.docText) {
                    if (diskMtime > 0) panel.docSyncedMtime = diskMtime;
                    return;
                }
                if (panel.docDirty && incoming !== panel.docText) {
                    panel.docConflictContent = incoming;
                    panel.docConflictMtime = diskMtime;
                    panel.docHasConflict = true;
                    panel.docSyncLabel = "Changed on disk";
                } else {
                    // Use block-safe reconciliation so active human blocks stay locked while changes show Mineral Diffs
                    panel.applyDocText(incoming, diskMtime, "Updated from chat", true);
                    panel.refreshDocVersions();
                }
            });
        }
    }

    function flushPendingSaves() {
        docSaveTimer.stop();
        if (panel.docPath.length > 0 && panel.docDirty) {
            return panel.saveDocument(false);
        }
        return false;
    }

    function flushPendingDocumentSave() {
        return panel.flushPendingSaves();
    }

    function saveDocument(forceWrite, onDone) {
        if (!panel.docPath.length) {
            if (typeof onDone === "function") onDone(false, "No document open.");
            return false;
        }
        if (!panel.model?.host || !panel.model?.connected) {
            panel.docDirty = true;
            panel.docSyncLabel = "Offline · Not saved yet";
            if (typeof onDone === "function") onDone(false, "Offline — reconnect to save.");
            return false;
        }
        const modelRef = panel.model;
        const targetPath = panel.docPath;
        const payload = panel.docText;
        const expMtime = forceWrite ? 0 : panel.docSyncedMtime;
        const ed = docStudioLoader.item?.richEditor;
        const editLabel = ed && ed.userEditDelta ? ed.userEditDelta.slice(0, 48) : "Edited document";
        panel.docSyncLabel = "Saving…";
        panel.docWriteInFlight = true;
        panel.docLastWrittenText = payload;
        modelRef.host.request({
            op: "file_write",
            path: targetPath,
            content: payload,
            create_dirs: true,
            expected_mtime: expMtime,
            force: !!forceWrite,
            actor: "you",
            label: editLabel
        }, r => {
            if (r?.ev === "file_written" || r?.ok) {
                const newMtime = Number(r.mtime ?? 0);
                if (newMtime > 0 && modelRef) {
                    if (typeof modelRef.updateDocRestoreMtime === "function") {
                        modelRef.updateDocRestoreMtime(targetPath, newMtime);
                    } else if (Array.isArray(modelRef.unifiedUndoStack)) {
                        let updated = false;
                        modelRef.unifiedUndoStack = modelRef.unifiedUndoStack.map(u => {
                            if (!updated && u && u.op === "doc_restore" && u.path === targetPath) {
                                updated = true;
                                return Object.assign({}, u, { expectedMtime: newMtime });
                            }
                            return u;
                        });
                    }
                }
                if (panel && panel.docPath === targetPath) {
                    panel.docWriteInFlight = false;
                    panel.docSyncedMtime = newMtime;
                    panel.docLastWrittenText = payload;
                    panel.docDirty = false;
                    panel.docHasConflict = false;
                    panel.docConflictContent = "";
                    const curEd = docStudioLoader.item?.richEditor;
                    panel.docSyncLabel = curEd && curEd.hasHumanEdits ? "Saved · Edited by you" : "Saved";
                    panel.refreshDocVersions();
                }
                if (typeof onDone === "function") onDone(true, "");
            } else if (r?.ev === "file_conflict" || r?.conflict === true) {
                if (panel && panel.docPath === targetPath) {
                    panel.docWriteInFlight = false;
                    panel.docConflictContent = String(r.disk_content ?? "");
                    panel.docConflictMtime = Number(r.disk_mtime ?? 0);
                    panel.docHasConflict = true;
                    panel.docSyncLabel = "Changed on disk";
                }
                if (typeof onDone === "function") onDone(false, "This file was updated while you were typing.");
            } else {
                const msg = r?.message || "Save failed";
                if (panel && panel.docPath === targetPath) {
                    panel.docWriteInFlight = false;
                    panel.docSyncLabel = msg;
                }
                if (typeof onDone === "function") onDone(false, msg);
            }
        });
        return true;
    }

    // ── Brief helper ──
    property bool briefCopied: false
    Timer { id: briefCopiedReset; interval: 1800; onTriggered: panel.briefCopied = false }

    function saveNoteAndOpen(title, content, ext) {
        if (!panel.model?.host || !panel.model?.connected) {
            panel.showToast("Offline — copied note to clipboard instead.");
            Quickshell.clipboardText = content;
            return;
        }
        const modelRef = panel.model;
        const docsDir = modelRef.scopeDir ? modelRef.scopeDir("documents", null) : (modelRef.home + "/Documents");
        const slugName = panel.slugifyName(title, ext);
        const target = `${docsDir}/${slugName}`;
        modelRef.host.request({
            op: "file_write",
            path: target,
            content: content,
            create_dirs: true,
            force: true,
            actor: "you",
            label: "Saved from brief"
        }, r => {
            if (r?.ev === "file_written" || r?.ok) {
                if (modelRef) modelRef.openPanelDocument(r.path || target, title || slugName, 0, true);
                if (panel) panel.showToast(`Saved to Documents/${slugName}`);
            } else if (panel) {
                panel.showToast(r?.message || "Could not save note.");
            }
        });
    }

    // ── Workspace switching & view sync ──
    function switchWorkspaceTab(key) {
        if (!panel.model) return;
        const activeKey = (panel.kind === "image" || panel.kind === "pdf") ? "media" : panel.kind;
        if (key === activeKey) return;
        panel.flushPendingSaves();
        const cached = panel.workspaceCache[key];
        if (cached) {
            panel.model.openPanelFromSpec(cached, cached.session || "", false);
            return;
        }
        if (key === "web" && (panel.model.webSources?.length ?? 0) > 0) {
            const first = panel.model.webSources[0];
            panel.model.openPanelFromSpec(Object.assign({ kind: "web" }, first), "", false);
        }
    }

    onViewChanged: {
        panel.docExportOpen = false;
        const nextDocPath = (panel.view && panel.view.kind === "document") ? String(panel.view.path ?? "").trim() : "";
        if (panel.docPath.length > 0 && panel.docPath !== nextDocPath && (panel.docDirty || docSaveTimer.running)) {
            panel.flushPendingSaves();
        }
        if (!panel.view) {
            docSaveTimer.stop();
            panel.docPath = "";
            return;
        }
        const cacheKey = (panel.view.kind === "image" || panel.view.kind === "pdf") ? "media" : panel.view.kind;
        if (cacheKey) {
            const nextCache = Object.assign({}, panel.workspaceCache);
            nextCache[cacheKey] = panel.view;
            panel.workspaceCache = nextCache;
        }
        if (panel.view.kind === "document") {
            if (nextDocPath !== panel.docPath) panel.loadDocument(nextDocPath);
        }
    }

    Component.onDestruction: panel.flushPendingSaves()

    // ── Unified InlineTellPopover summoning ──
    property var pendingTellLocus: null
    function openInlineTellFrom(senderItem, locusObj, localPt, anchorH, byKeyboard) {
        panel.pendingTellLocus = locusObj;
        const pt = senderItem ? senderItem.mapToItem(panel, localPt.x, localPt.y) : Qt.point(24, 96);
        const customChips = (locusObj && Array.isArray(locusObj.quickChips) && locusObj.quickChips.length > 0)
            ? locusObj.quickChips
            : null;
        const chips = customChips ? customChips
            : (locusObj?.kind === "doc"
                ? [
                    { label: "Tighten", prompt: "Make this block tighter and clearer" },
                    { label: "Checklist", prompt: "Turn this into actionable checklist items" },
                    { label: "Expand", prompt: "Add key details and timing" }
                  ]
                : locusObj?.kind === "web"
                ? [
                    { label: "Summarize", prompt: "Summarize this passage in two sentences" },
                    { label: "Verify claim", prompt: "Cross-check this claim against our other sources" }
                  ]
                : [
                    { label: "Explain", prompt: "Explain what stands out here" },
                    { label: "Extract notes", prompt: "Extract key items into our Document" }
                  ]);
        inlineTell.summon(pt, anchorH, !!byKeyboard, locusObj?.label || "Selection", chips);
    }

    // ═══════════════════════════════════════════════════════════════════════
    // MAIN COLUMN LAYOUT (Responsive 52px header — close ALWAYS pinned right + Lazy Workspace Loaders)
    // ═══════════════════════════════════════════════════════════════════════
    readonly property bool compactDocHeader: panel.width < 560 || panel.availableWorkspaces.length > 1 || panel.over
    readonly property bool isDocPinned: {
        const _dep = panel.model?.pinnedDocs;
        if (panel.kind !== "document" || !panel.docPath.length || !panel.model) return false;
        if (typeof panel.model.isDocumentPinned === "function") return panel.model.isDocumentPinned(panel.docPath);
        return Array.isArray(_dep) && _dep.some(d => d && d.path === panel.docPath);
    }

    Item {
        anchors.fill: parent
        clip: true

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            // ── Quiet 52px Stratum Header (zero 1px hairlines, zero overflow at 720px/820px!) ──
            Item {
                Layout.fillWidth: true
                implicitHeight: 52

                RowLayout {
                    anchors { fill: parent; leftMargin: 14; rightMargin: 12 }
                    spacing: 8

                    S.TButton {
                        visible: panel.canGoBack
                        compact: true
                        variant: "word"
                        icon: "arrow_back"
                        tooltip: "Back"
                        onClicked: if (panel.model) panel.model.panelGoBack()
                    }

                    S.TButton {
                        visible: panel.over && !panel.canGoBack
                        compact: true
                        variant: "word"
                        icon: "arrow_back"
                        text: "Conversation"
                        onClicked: {
                            if (panel.kind === "document" && panel.docDirty) panel.saveDocument(false);
                            if (panel.model) panel.model.closePanel(false);
                        }
                    }

                    // Workspace Switcher in a clipped horizontal Flickable so it NEVER pushes close off-window
                    Flickable {
                        visible: panel.availableWorkspaces.length > 1
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        implicitHeight: 32
                        contentWidth: wsSwitcher.implicitWidth
                        contentHeight: 32
                        clip: true
                        flickableDirection: Flickable.HorizontalFlick
                        boundsBehavior: Flickable.StopAtBounds

                        S.TSegmented {
                            id: wsSwitcher
                            anchors.verticalCenter: parent.verticalCenter
                            model: panel.availableWorkspaces
                            currentIndex: panel.activeWorkspaceIdx
                            onActivated: idx => {
                                const target = panel.availableWorkspaces[idx];
                                if (target) panel.switchWorkspaceTab(target.key);
                            }
                        }
                    }

                    S.TText {
                        visible: panel.availableWorkspaces.length <= 1
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: panel.friendlyTitle(panel.view?.title ?? "", panel.kind)
                        role: "section"
                        size: 16
                        wght: 580
                        ink: "main"
                        elide: Text.ElideRight
                    }

                    S.TText {
                        visible: panel.kind === "document" && panel.docSyncLabel.length > 0 && !panel.compactDocHeader
                        text: panel.docSyncLabel
                        role: "meta"
                        size: 13
                        ink: panel.docHasConflict ? "risk" : (panel.docSyncLabel === "Updated from chat" ? "agent" : "meta")
                    }

                    S.TSegmented {
                        visible: panel.kind === "document" && !panel.isCodePath(panel.docPath) && !panel.compactDocHeader
                        model: ["Formatted", "Plain text"]
                        currentIndex: panel.docTab === "source" ? 1 : 0
                        onActivated: idx => {
                            panel.docTab = idx === 1 ? "source" : "rich";
                            const studio = docStudioLoader.item;
                            if (panel.docTab === "rich" && studio?.richEditor && studio.richEditor.markdown !== panel.docText) {
                                studio.richEditor.markdown = panel.docText;
                            } else if (panel.docTab === "source" && studio?.sourceArea && studio.sourceArea.text !== panel.docText) {
                                studio.sourceArea.text = panel.docText;
                            }
                        }
                    }

                    S.TButton {
                        objectName: "panelPinDocBtn"
                        visible: panel.kind === "document" && panel.docPath.length > 0
                        compact: true
                        variant: panel.isDocPinned ? "subtle" : "word"
                        icon: "push_pin"
                        tooltip: panel.isDocPinned ? "Unpin from Desk" : "Pin to Desk"
                        onClicked: {
                            if (!panel.model || !panel.docPath.length) return;
                            if (panel.isDocPinned) {
                                if (typeof panel.model.unpinDocument === "function") {
                                    panel.model.unpinDocument(panel.docPath);
                                    panel.showToast("Unpinned from Desk");
                                }
                            } else {
                                if (typeof panel.model.pinDocument === "function") {
                                    const title = panel.friendlyTitle(panel.view?.title ?? "", "document") || panel.docPath.split("/").pop() || "Document";
                                    panel.model.pinDocument(panel.docPath, title);
                                    panel.showToast("Pinned to Desk");
                                }
                            }
                        }
                    }

                    S.TButton {
                        objectName: "panelExpandBtn"
                        visible: !panel.over
                        compact: true
                        variant: "word"
                        icon: panel.expanded ? "close_fullscreen" : "open_in_full"
                        tooltip: panel.expanded ? "Back to split view" : "Expand to full view"
                        onClicked: panel.toggleExpandRequested()
                    }

                    S.TButton {
                        compact: true
                        variant: "word"
                        icon: "close"
                        tooltip: "Close panel"
                        onClicked: {
                            panel.flushPendingSaves();
                            if (panel.model) panel.model.closePanel(false);
                        }
                    }
                }
            }

        // ═══════════════════════════════════════════════════════════════════
        // WORKSPACE 1: DOCUMENT STUDIO (Lazy Loader -> 0 MB/CPU when inactive)
        // ═══════════════════════════════════════════════════════════════════
        Loader {
            id: docStudioLoader
            active: panel.open && panel.kind === "document"
            visible: active
            Layout.fillWidth: true
            Layout.fillHeight: true
            sourceComponent: docStudioComp
        }

        // ═══════════════════════════════════════════════════════════════════
        // WORKSPACE 2: THYRIS WEB WORKSPACE (Pure Stratum QML, Lazy Loader)
        // ═══════════════════════════════════════════════════════════════════
        Loader {
            id: webStudioLoader
            active: panel.open && panel.kind === "web"
            visible: active
            Layout.fillWidth: true
            Layout.fillHeight: true
            source: "ThyrisWebWorkspace.qml"
            onLoaded: {
                item.model = Qt.binding(() => panel.model);
                item.view = Qt.binding(() => panel.view);
                item.bottomInset = Qt.binding(() => panel.floatingPillInset);
                item.statusNotice.connect(msg => panel.showToast(msg));
                item.locusRequested.connect((locus, pt, h, kb) => panel.openInlineTellFrom(item, locus, pt, h, kb));
            }
        }

        // ═══════════════════════════════════════════════════════════════════
        // WORKSPACE 3: SHEET & CHART STUDIO (Lazy Loader)
        // ═══════════════════════════════════════════════════════════════════
        Loader {
            id: sheetStudioLoader
            active: panel.open && panel.kind === "table"
            visible: active
            Layout.fillWidth: true
            Layout.fillHeight: true
            source: "SheetChartStudio.qml"
            onLoaded: {
                item.model = Qt.binding(() => panel.model);
                item.savedState = Qt.binding(() => panel.tableStateFor(panel.view));
                item.view = Qt.binding(() => panel.view);
                item.bottomInset = Qt.binding(() => panel.floatingPillInset);
                item.statusNotice.connect(msg => panel.showToast(msg));
                item.locusRequested.connect((locus, pt, h, kb) => panel.openInlineTellFrom(item, locus, pt, h, kb));
                item.stateSnapshotChanged.connect(snap => panel.saveTableSnapshot(snap));
            }
        }

        // ═══════════════════════════════════════════════════════════════════
        // WORKSPACE 4: PDF & MEDIA STUDIO (Lazy Loader + Lazy QtQuick.Pdf)
        // ═══════════════════════════════════════════════════════════════════
        Loader {
            id: mediaStudioLoader
            active: panel.open && (panel.kind === "image" || panel.kind === "pdf")
            visible: active
            Layout.fillWidth: true
            Layout.fillHeight: true
            source: "MediaPdfStudio.qml"
            onLoaded: {
                item.model = Qt.binding(() => panel.model);
                item.savedState = Qt.binding(() => panel.mediaStateFor(panel.view?.path));
                item.view = Qt.binding(() => panel.view);
                item.bottomInset = Qt.binding(() => panel.floatingPillInset);
                item.statusNotice.connect(msg => panel.showToast(msg));
                item.locusRequested.connect((locus, pt, h, kb) => panel.openInlineTellFrom(item, locus, pt, h, kb));
                item.stateSnapshotChanged.connect(snap => panel.saveMediaSnapshot(snap));
            }
        }

        // ═══════════════════════════════════════════════════════════════════
        // WORKSPACE 5: FILES & BATCH STUDIO (Lazy Loader)
        // ═══════════════════════════════════════════════════════════════════
        Loader {
            id: filesStudioLoader
            active: panel.open && panel.kind === "files"
            visible: active
            Layout.fillWidth: true
            Layout.fillHeight: true
            source: "FilesBatchStudio.qml"
            onLoaded: {
                item.model = Qt.binding(() => panel.model);
                item.view = Qt.binding(() => panel.view);
                item.bottomInset = Qt.binding(() => panel.floatingPillInset);
                item.statusNotice.connect(msg => panel.showToast(msg));
                item.locusRequested.connect((locus, pt, h, kb) => panel.openInlineTellFrom(item, locus, pt, h, kb));
            }
        }

            // ═══════════════════════════════════════════════════════════════════
            // STRUCTURED BRIEF VIEW (Lazy Loader)
            // ═══════════════════════════════════════════════════════════════════
            Loader {
                id: briefStudioLoader
                active: panel.open && panel.kind === "brief"
                visible: active
                Layout.fillWidth: true
                Layout.fillHeight: true
                sourceComponent: briefStudioComp
            }
        }
    }

    // ── Document Studio Component (instantiated ONLY when panel.kind === "document") ──
    Component {
        id: docStudioComp

        ColumnLayout {
            id: docShell
            spacing: 6

            readonly property var richEditor: richEdLoader.item
            property alias sourceArea: srcArea

            // ONE calm editorial toolbar (uniform quiet word style so it never competes with Formatted | Plain text above)
            Flow {
                Layout.fillWidth: true
                Layout.leftMargin: 16
                Layout.rightMargin: 16
                spacing: 4

                S.TButton {
                    visible: panel.docTab === "rich" && !panel.isCodePath(panel.docPath)
                    compact: true
                    variant: panel.docTool === "outline" ? "subtle" : "word"
                    text: "Outline"
                    onClicked: panel.docTool = (panel.docTool === "outline" ? "" : "outline")
                }
                S.TButton {
                    compact: true
                    variant: panel.docTool === "versions" ? "subtle" : "word"
                    text: panel.docVersions.length > 0 ? `Versions (${panel.docVersions.length})` : "Versions"
                    onClicked: {
                        panel.docTool = (panel.docTool === "versions" ? "" : "versions");
                        if (panel.docTool === "versions") panel.refreshDocVersions();
                    }
                }
                S.TButton {
                    visible: panel.docTab === "rich" && !panel.isCodePath(panel.docPath)
                    compact: true
                    variant: panel.docTool === "comments" ? "subtle" : "word"
                    readonly property int commentCount: richEdLoader.item?.comments?.length ?? 0
                    text: commentCount > 0 ? `Comments (${commentCount})` : "Comments"
                    onClicked: panel.docTool = (panel.docTool === "comments" ? "" : "comments")
                }
                S.TButton {
                    visible: panel.docTab === "rich" && !panel.isCodePath(panel.docPath)
                    compact: true
                    variant: panel.docTool === "find" ? "subtle" : "word"
                    text: "Find"
                    onClicked: panel.docTool = (panel.docTool === "find" ? "" : "find")
                }

                S.TSegmented {
                    visible: panel.compactDocHeader && !panel.isCodePath(panel.docPath)
                    model: ["Formatted", "Plain text"]
                    currentIndex: panel.docTab === "source" ? 1 : 0
                    onActivated: idx => {
                        panel.docTab = idx === 1 ? "source" : "rich";
                        const studio = docStudioLoader.item;
                        if (panel.docTab === "rich" && studio?.richEditor && studio.richEditor.markdown !== panel.docText) {
                            studio.richEditor.markdown = panel.docText;
                        } else if (panel.docTab === "source" && studio?.sourceArea && studio.sourceArea.text !== panel.docText) {
                            studio.sourceArea.text = panel.docText;
                        }
                    }
                }

                S.TButton {
                    compact: true
                    variant: panel.docExportOpen ? "subtle" : "word"
                    text: "Export ▾"
                    onClicked: panel.docExportOpen = !panel.docExportOpen
                }

                S.TText {
                    visible: panel.compactDocHeader && panel.docSyncLabel.length > 0
                    height: 28
                    verticalAlignment: Text.AlignVCenter
                    text: panel.docSyncLabel
                    role: "meta"
                    size: 13
                    ink: panel.docHasConflict ? "risk" : (panel.docSyncLabel === "Updated from chat" ? "agent" : "meta")
                }
            }

            // Export Drawer (Markdown / Word .docx / Clean PDF / Graphis / Promote to Project)
            Rectangle {
                visible: panel.docExportOpen
                Layout.fillWidth: true
                Layout.leftMargin: 14
                Layout.rightMargin: 14
                implicitHeight: expFlow.implicitHeight + 16
                radius: S.DS.rCard
                color: S.DS.washWell

                Flow {
                    id: expFlow
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 10; rightMargin: 10 }
                    spacing: 6

                    S.TButton { compact: true; variant: "subtle"; text: "Save now"; onClicked: panel.exportDocument("md") }
                    S.TButton { compact: true; variant: "subtle"; text: "Word (.docx)"; onClicked: panel.exportDocument("docx") }
                    S.TButton { compact: true; variant: "subtle"; text: "PDF (.pdf)"; onClicked: panel.exportDocument("pdf") }
                    S.TButton { compact: true; variant: "word"; icon: "open_in_new"; text: "Open in editor"; onClicked: panel.exportDocument("graphis") }
                    S.TButton { compact: true; variant: "word"; icon: "rocket_launch"; text: "Start coding project"; onClicked: panel.exportDocument("promote") }
                }
            }

            // Versions Scrubber Drawer (`doc_versions_list` / `doc_version_get` + Restore)
            Rectangle {
                visible: panel.docTool === "versions"
                Layout.fillWidth: true
                Layout.leftMargin: 14
                Layout.rightMargin: 14
                implicitHeight: verCol.implicitHeight + 18
                radius: S.DS.rCard
                color: S.DS.washWell

                ColumnLayout {
                    id: verCol
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 12 }
                    spacing: 8

                    Flow {
                        Layout.fillWidth: true
                        spacing: 6

                        S.TText {
                            visible: panel.docVersions.length === 0
                            text: "No earlier versions yet — each save adds one here."
                            role: "meta"
                            size: 13
                            ink: "meta"
                        }

                        Repeater {
                            model: panel.docTool === "versions" ? panel.docVersions.slice(-8) : []
                            delegate: S.TFilterChip {
                                required property var modelData
                                label: `v${modelData.version} · ${modelData.actor || "edit"}`
                                active: panel.docPreviewVersion === Number(modelData.version)
                                onClicked: panel.previewDocVersion(Number(modelData.version))
                            }
                        }
                    }

                    RowLayout {
                        visible: panel.docPreviewVersion >= 0
                        Layout.fillWidth: true
                        spacing: 8

                        S.TText {
                            Layout.fillWidth: true
                            text: panel.docPreviewMeta
                            role: "meta"
                            size: 13
                            ink: "sec"
                            elide: Text.ElideRight
                        }

                        S.TButton {
                            compact: true
                            variant: "primary"
                            text: panel.docPreviewLoading ? "Loading…" : `Restore v${panel.docPreviewVersion}`
                            enabled: !panel.docPreviewLoading && panel.docPreviewVersion >= 0 && panel.docPreviewLoadedVersion === panel.docPreviewVersion
                            onClicked: panel.restorePreviewedVersion()
                        }

                        S.TButton {
                            compact: true
                            variant: "word"
                            text: "Cancel"
                            onClicked: {
                                panel.docPreviewVersion = -1;
                                panel.docPreviewLoadedVersion = -1;
                                panel.docPreviewLoading = false;
                                panel.docPreviewContent = "";
                            }
                        }
                    }
                }
            }

            // Conflict bar — appears ONLY on expected_mtime mismatch while user has unsaved edits
            Rectangle {
                visible: panel.docHasConflict
                Layout.fillWidth: true
                Layout.leftMargin: 14
                Layout.rightMargin: 14
                implicitHeight: 40
                radius: S.DS.rControl
                color: S.DS.washBubble

                RowLayout {
                    anchors { fill: parent; leftMargin: 12; rightMargin: 10 }
                    spacing: 10

                    S.TText {
                        Layout.fillWidth: true
                        text: "This file was updated while you were typing."
                        role: "meta"
                        size: 13
                        ink: "main"
                        elide: Text.ElideRight
                    }
                    S.TButton {
                        compact: true
                        variant: "subtle"
                        text: "Keep updates"
                        onClicked: panel.applyDocText(panel.docConflictContent, panel.docConflictMtime, "Updated from chat", true)
                    }
                    S.TButton {
                        compact: true
                        variant: "word"
                        text: "Keep mine"
                        onClicked: panel.saveDocument(true)
                    }
                }
            }

            // Quiet error state
            Item {
                visible: panel.docError.length > 0
                Layout.fillWidth: true
                Layout.fillHeight: true
                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 10
                    S.TText { text: panel.docError; role: "row"; size: 14; ink: "sec" }
                    S.TButton {
                        Layout.alignment: Qt.AlignHCenter
                        variant: "subtle"
                        text: "Open in app"
                        onClicked: if (panel.docPath.length > 0) Qt.openUrlExternally(panel.encodeFileUrl(panel.docPath))
                    }
                }
            }

            // Rich Block-Based WYSIWYG Document Editor (lazy Loader matches Workspaces 2-5)
            Loader {
                id: richEdLoader
                active: panel.docError.length === 0 && panel.docTab === "rich" && !panel.isCodePath(panel.docPath)
                visible: active
                Layout.fillWidth: true
                Layout.fillHeight: true
                source: "RichDocEditor.qml"
                onLoaded: {
                    item.model = Qt.binding(() => panel.model);
                    item.docPath = Qt.binding(() => panel.docPath);
                    item.syncedMtime = Qt.binding(() => panel.docSyncedMtime);
                    item.bottomInset = Qt.binding(() => panel.floatingPillInset);
                    item.docTitle = Qt.binding(() => String(panel.view?.title ?? "Document"));
                    item.activeTool = Qt.binding(() => (panel.docTool === "outline" || panel.docTool === "insert" || panel.docTool === "find" || panel.docTool === "comments") ? panel.docTool : "");
                    item.markdown = panel.docText;
                    item.activeToolChanged.connect(() => {
                        if (item && item.activeTool !== panel.docTool && panel.docTool !== "versions") {
                            panel.docTool = item.activeTool;
                        }
                    });
                    item.edited.connect(newMd => {
                        if (panel.docSuppressChange || !panel.docPath.length) return;
                        panel.docSuppressChange = true;
                        panel.docText = newMd;
                        if (srcArea.text !== newMd) srcArea.text = newMd;
                        panel.docSuppressChange = false;
                        panel.docDirty = true;
                        panel.docSyncLabel = "Editing…";
                        docSaveTimer.restart();
                    });
                    item.saveRequested.connect(() => {
                        docSaveTimer.stop();
                        panel.saveDocument(false);
                    });
                    item.locusRequested.connect((locus, pt, h, kb) => panel.openInlineTellFrom(item, locus, pt, h, kb));
                    item.statusNotice.connect(msg => panel.showToast(msg));
                }
            }

            // Raw Source Editor (for code files or optional Markdown source mode)
            Flickable {
                id: docFlick
                visible: panel.docError.length === 0 && (panel.docTab === "source" || panel.isCodePath(panel.docPath))
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: width
                contentHeight: Math.max(height, srcArea.implicitHeight + 36 + panel.floatingPillInset)
                flickableDirection: Flickable.VerticalFlick
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: StyledScrollBar {}

                TextArea {
                    id: srcArea
                    width: docFlick.width > 860 ? 780 : docFlick.width
                    x: Math.round((docFlick.width - width) * 0.5)
                    leftPadding: 20
                    rightPadding: 20
                    topPadding: 14
                    bottomPadding: 24 + panel.floatingPillInset
                    wrapMode: TextEdit.Wrap
                    selectByMouse: true
                    renderType: Text.NativeRendering
                    color: S.DS.inkMain
                    selectionColor: Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.28)
                    selectedTextColor: S.DS.inkMain
                    font.family: S.DS.fontCode
                    font.pixelSize: 13
                    background: null
                    placeholderText: "Start typing… changes save automatically."
                    placeholderTextColor: S.DS.inkMeta
                    Component.onCompleted: text = panel.docText
                    onTextChanged: {
                        if (panel.docSuppressChange || !panel.docPath.length) return;
                        panel.docText = text;
                        panel.docDirty = true;
                        panel.docSyncLabel = "Editing…";
                        docSaveTimer.restart();
                    }
                    Keys.onPressed: event => {
                        if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_S) {
                            docSaveTimer.stop();
                            panel.saveDocument(false);
                            event.accepted = true;
                        }
                    }
                }
            }

            // Quiet Standalone Telemetry Footer (clears floating bottom AI pill when expanded)
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 16
                Layout.rightMargin: 16
                Layout.bottomMargin: 10 + panel.floatingPillInset
                spacing: 10

                S.TText {
                    readonly property int words: richEdLoader.item?.wordCount ?? (panel.docText.trim().length > 0 ? panel.docText.trim().split(/\s+/).length : 0)
                    text: `${words} word${words === 1 ? "" : "s"}`
                    role: "meta"
                    size: 13
                    tabular: true
                    ink: "meta"
                }

                Item { Layout.fillWidth: true }

                S.TButton {
                    visible: panel.docPath.length > 0
                    compact: true
                    variant: "word"
                    text: "Show in folder"
                    onClicked: if (panel.model) panel.model.openPanelFiles(panel.parentDirOf(panel.docPath), "", "list", true)
                }

                S.TButton {
                    compact: true
                    variant: "word"
                    text: panel.docCopied ? "Copied" : "Copy"
                    onClicked: {
                        Quickshell.clipboardText = panel.docText;
                        panel.docCopied = true;
                        docCopiedReset.restart();
                    }
                }

                S.TButton {
                    visible: panel.docPath.length > 0
                    compact: true
                    variant: "word"
                    icon: "open_in_new"
                    text: "Open in app"
                    onClicked: Qt.openUrlExternally(panel.encodeFileUrl(panel.docPath))
                }
            }
        }
    }

    // ── Brief View Component (instantiated ONLY when panel.kind === "brief") ──
    Component {
        id: briefStudioComp

        ColumnLayout {
            spacing: 8

            Flickable {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: width
                contentHeight: briefMd.implicitHeight + 44 + panel.floatingPillInset
                flickableDirection: Flickable.VerticalFlick
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: StyledScrollBar {}

                ClaudeText {
                    id: briefMd
                    anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 20; rightMargin: 20; topMargin: 14 }
                    markdown: String(panel.view?.markdown ?? "")
                    compact: false
                    codeColor: S.DS.inkSec
                    font.pixelSize: 15
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 16
                Layout.rightMargin: 16
                Layout.bottomMargin: 10 + panel.floatingPillInset
                spacing: 8

                Item { Layout.fillWidth: true }

                S.TButton {
                    compact: true
                    variant: "word"
                    text: panel.briefCopied ? "Copied" : "Copy"
                    onClicked: {
                        Quickshell.clipboardText = String(panel.view?.markdown ?? "");
                        panel.briefCopied = true;
                        briefCopiedReset.restart();
                    }
                }
                S.TButton {
                    compact: true
                    variant: "primary"
                    text: "Save as note"
                    onClicked: panel.saveNoteAndOpen(panel.view?.title || "note", String(panel.view?.markdown ?? "") + "\n", "md")
                }
            }
        }
    }

    // ── Non-displacing bottom status toast pill ──
    Rectangle {
        visible: panel.toastMessage.length > 0
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 46 + panel.floatingPillInset }
        width: Math.min(panel.width - 32, toastTxt.implicitWidth + 24)
        height: 30
        radius: S.DS.rPill
        color: S.DS.bgElevated
        z: 45

        S.TText {
            id: toastTxt
            anchors.centerIn: parent
            width: Math.min(implicitWidth, parent.width - 20)
            text: panel.toastMessage
            role: "meta"
            size: 13
            ink: "main"
            elide: Text.ElideRight
        }
    }

    // ── Unified Origin-Anchored InlineTellPopover (Ctrl+K 0ms instant!) ──
    S.InlineTellPopover {
        id: inlineTell
        onSubmitted: instruction => {
            const locus = panel.pendingTellLocus;
            if (panel.model && panel.model.connected && panel.model.anyAgentReady && typeof panel.model.submitScopedSteer === "function") {
                panel.model.submitScopedSteer(instruction);
                panel.showToast(`Asked about ${locus?.label || "selection"}`);
            } else if (panel.kind === "document" && docStudioLoader.item?.richEditor && locus?.meta?.uid) {
                docStudioLoader.item.richEditor.applyLocalQuickSteer(locus.meta.uid, instruction);
            } else {
                panel.showToast("Connect an assistant in Settings to run this instruction.");
            }
        }
    }
}
