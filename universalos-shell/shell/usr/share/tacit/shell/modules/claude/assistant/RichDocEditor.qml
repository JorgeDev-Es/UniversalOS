import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S

/**
 * RichDocEditor v3 — Document Studio (Standalone Block-Based Markdown Editor in Stratum Arena grammar).
 * - Zero raw Markdown punctuation (`#`, `##`, `**`, `- [ ]`) while editing; clean Markdown round-trip on disk.
 * - Zero 1px content dividers; pure Stratum tonal washes (`S.DS.washTray`, `washWell`, `washBubble`).
 * - Universal Point -> Locus -> Steer -> Keep (`¶` gutter handle, text selection, `Ctrl+K` 0ms trigger).
 * - Stratum Mineral Inline Diff per block (`S.DS.washBubble` + temporary `2px` `S.DS.agent` left mark only while unkept,
 *   DynaVis `Brief | Balanced | Detailed` stepper, `Keep [Tab]` / `Put back [Esc]`).
 * - Per-block Human Lock (`focusedUid` & `humanLockedUids` are never clobbered by incoming agent updates).
 * - Standalone sub-drawers: Outline (TOC jump), `+ Block` (`/` inserter), Find & Replace (`Ctrl+F`), Margin Comments.
 */
Item {
    id: editor

    property var model: null
    property string docPath: ""
    property double syncedMtime: 0
    property real bottomInset: 0
    property string docTitle: "Document"
    property string markdown: ""
    property bool hideDone: false
    property string activeTool: ""       // "" | "outline" | "insert" | "find" | "comments"
    property string findQuery: ""
    property string replaceText: ""
    property int findMatchCursor: 0
    property int selectedUid: -1
    property int focusedUid: -1
    property int pendingFocusUid: -1
    property string pendingFocusEdge: "end"
    property int pendingFocusOffset: -1
    property int nextUid: 1
    property bool internalMutating: false
    property bool delegateUndoToHost: false
    property string lastSerialized: ""
    property var unifiedRedoStack: []
    property var _localUndoStack: []

    // Human keystroke supremacy & delta tracking
    property var humanLockedUids: ({})
    property bool hasHumanEdits: false
    property string userEditDelta: ""
    property bool hasPendingDiffs: false

    // Margin review comments / suggestions: [{ id, uid, blockLabel, text, fixText, severity }]
    property var comments: []

    // Slash menu & expandable bottom + Add state
    property bool slashMenuOpen: false
    property int slashTargetIndex: -1
    property bool addBarExpanded: false

    // Live telemetry metrics
    property int totalChecks: 0
    property int doneChecks: 0
    property int wordCount: 0
    property int sectionCount: 0
    property var outlineItems: []
    property var sectionStats: ({})
    property var checklistTailUids: ({})
    property var findMatchIndices: []
    property real fieldLabelColWidth: 112

    readonly property color warnTint: ColorUtils.mix(S.DS.accent, S.DS.risk, 0.72)
    readonly property color accentSelection: Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.28)

    signal edited(string newMarkdown)
    signal saveRequested()
    signal undoRequested()
    signal locusRequested(var locusObj, point anchorPt, real anchorH, bool byKeyboard)
    signal statusNotice(string message)
    signal slashTextCleared(int targetUid)
    signal prefixStripped(int targetUid, string strippedText, int nextCursorPos)

    function _pushDocUndoSnapshot(prevMd, label, keepRedo) {
        const snap = String(prevMd ?? "");
        const lbl = String(label ?? "Document edit");
        if (!keepRedo)
            editor.unifiedRedoStack = [];
        if (editor.model && typeof editor.model.pushUnifiedUndo === "function") {
            if (editor.docPath && editor.docPath.length > 0) {
                editor.model.pushUnifiedUndo({
                    domain: "doc",
                    op: "doc_restore",
                    path: editor.docPath,
                    prevContent: snap,
                    expectedMtime: Number(editor.syncedMtime || 0),
                    label: lbl
                });
            } else {
                editor.model.pushUnifiedUndo({
                    domain: "doc",
                    label: lbl,
                    undoFn: () => {
                        if (!editor || !editor.visible) return false;
                        editor.loadFromMarkdown(snap, false);
                        editor.emitMarkdown();
                        return true;
                    }
                });
            }
        } else {
            const next = Array.isArray(editor._localUndoStack) ? editor._localUndoStack.slice() : [];
            next.push({ md: snap, label: lbl });
            while (next.length > 32) next.shift();
            editor._localUndoStack = next;
        }
    }

    function _handleCtrlZ(inputItem, event) {
        const mods = event.modifiers;
        const isPureCtrlZ = (mods & Qt.ControlModifier)
            && !(mods & (Qt.ShiftModifier | Qt.AltModifier | Qt.MetaModifier))
            && event.key === Qt.Key_Z;
        if (!isPureCtrlZ)
            return false;
        // Let Qt's native TextEdit/TextInput undo stack run first while it has local entries.
        if (inputItem && inputItem.canUndo)
            return false;
        const hasModelStack = Boolean(editor.model && Array.isArray(editor.model.unifiedUndoStack) && editor.model.unifiedUndoStack.length > 0);
        const hasLocalStack = Array.isArray(editor._localUndoStack) && editor._localUndoStack.length > 0;
        if (!hasModelStack && !hasLocalStack)
            return false;
        event.accepted = true;
        const currentMd = editor.serializeMarkdownBlocks(editor.snapshotBlocks());
        const redoNext = Array.isArray(editor.unifiedRedoStack) ? editor.unifiedRedoStack.slice() : [];
        redoNext.push({ md: currentMd, label: "Redo edit" });
        while (redoNext.length > 32) redoNext.shift();
        editor.unifiedRedoStack = redoNext;
        if (hasModelStack) {
            if (editor.delegateUndoToHost) {
                editor.undoRequested();
            } else if (typeof editor.model.popUnifiedUndo === "function") {
                editor.model.popUnifiedUndo();
            } else if (typeof editor.model.undoLast === "function") {
                editor.model.undoLast();
            } else {
                editor.undoRequested();
            }
        } else {
            const loc = editor._localUndoStack.slice();
            const entry = loc.pop();
            editor._localUndoStack = loc;
            if (entry) {
                editor.loadFromMarkdown(entry.md, false);
                editor.emitMarkdown();
            }
        }
        return true;
    }

    function _handleCtrlRedo(inputItem, event) {
        const mods = event.modifiers;
        const noAltMeta = !(mods & (Qt.AltModifier | Qt.MetaModifier));
        const isCtrlY = (mods & Qt.ControlModifier) && !(mods & Qt.ShiftModifier) && noAltMeta && event.key === Qt.Key_Y;
        const isCtrlShiftZ = (mods & Qt.ControlModifier) && (mods & Qt.ShiftModifier) && noAltMeta && event.key === Qt.Key_Z;
        if (!isCtrlY && !isCtrlShiftZ)
            return false;
        if (inputItem && inputItem.canRedo)
            return false;
        const redoList = Array.isArray(editor.unifiedRedoStack) ? editor.unifiedRedoStack.slice() : [];
        if (redoList.length === 0)
            return false;
        event.accepted = true;
        const entry = redoList.pop();
        editor.unifiedRedoStack = redoList;
        const prevMd = editor.serializeMarkdownBlocks(editor.snapshotBlocks());
        editor._pushDocUndoSnapshot(prevMd, "Redo edit", true);
        editor.loadFromMarkdown(entry.md, false);
        editor.emitMarkdown();
        editor.statusNotice("Redid change");
        return true;
    }

    // ── Pure Markdown <-> Block parser & serializer (unit-tested in Node) ───
    function _isTableSeparatorLine(line) {
        const s = String(line ?? "").trim();
        if (s.indexOf("-") < 0 || s.indexOf("|") < 0)
            return false;
        return /^\|?\s*:?-{2,}:?\s*(?:\|\s*:?-{2,}:?\s*)*\|?$/.test(s);
    }

    function _hasTablePipe(line) {
        const s = String(line ?? "").trim();
        return s.length > 0 && s.indexOf("|") >= 0;
    }

    function _leadingIndentCols(ws) {
        return String(ws ?? "").replace(/\t/g, "  ").length;
    }

    function parseMarkdownBlocks(rawText) {
        const lines = String(rawText ?? "").replace(/\r\n/g, "\n").split("\n");
        const blocks = [];
        let i = 0;
        let inCode = false;
        let codeLang = "";
        let codeLines = [];

        while (i < lines.length) {
            const line = lines[i];
            if (inCode) {
                if (/^\s*```\s*$/.test(line)) {
                    blocks.push({ kind: "code", text: codeLines.join("\n"), label: codeLang, checked: false, num: 0, level: 0, indent: 0 });
                    inCode = false;
                    codeLang = "";
                    codeLines = [];
                } else {
                    codeLines.push(line);
                }
                i++;
                continue;
            }
            const fence = line.match(/^\s*```([a-zA-Z0-9_+-]*)\s*$/);
            if (fence) {
                inCode = true;
                codeLang = fence[1] || "";
                codeLines = [];
                i++;
                continue;
            }
            const trimmed = line.trim();
            if (trimmed.length === 0) {
                i++;
                continue;
            }
            // Contiguous GFM pipe table: keep header + delimiter + body rows intact as a single block
            if (editor._hasTablePipe(line) && i + 1 < lines.length && editor._isTableSeparatorLine(lines[i + 1])) {
                const tableLines = [line, lines[i + 1]];
                i += 2;
                while (i < lines.length) {
                    const tl = lines[i];
                    const tTrim = tl.trim();
                    if (tTrim.length === 0) break;
                    if (/^(-{3,}|\*{3,}|_{3,})$/.test(tTrim) || /^#{1,6}\s+/.test(tl) || /^\s*>/.test(tl) || /^\s*```/.test(tl)) break;
                    if (!editor._hasTablePipe(tl)) break;
                    tableLines.push(tl);
                    i++;
                }
                blocks.push({ kind: "table", text: tableLines.join("\n"), label: "", checked: false, num: 0, level: 0, indent: 0 });
                continue;
            }
            if (/^(-{3,}|\*{3,}|_{3,})$/.test(trimmed)) {
                blocks.push({ kind: "divider", text: "", label: "", checked: false, num: 0, level: 0, indent: 0 });
                i++;
                continue;
            }
            const hm = line.match(/^(#{1,6})\s+(.*)$/);
            if (hm) {
                const depth = hm[1].length;
                const hKind = depth === 1 ? "h1" : (depth === 2 ? "h2" : "h3");
                blocks.push({ kind: hKind, text: hm[2].trim(), label: "", checked: false, num: 0, level: depth, indent: 0 });
                i++;
                continue;
            }
            const chk = line.match(/^(\s*)[-*+]\s+\[([ xX])\]\s*(.*)$/);
            if (chk) {
                blocks.push({ kind: "check", text: chk[3], label: "", checked: chk[2].toLowerCase() === "x", num: 0, level: 0, indent: editor._leadingIndentCols(chk[1]) });
                i++;
                continue;
            }
            const fld = line.match(/^\*\*([^*\n]{1,42}?)(?::\*\*|\*\*:)\s*(.*)$/);
            if (fld) {
                blocks.push({ kind: "field", label: fld[1].trim(), text: fld[2].trim(), checked: false, num: 0, level: 0, indent: 0 });
                i++;
                continue;
            }
            const bul = line.match(/^(\s*)[-*+]\s*(.*)$/);
            if (bul) {
                blocks.push({ kind: "bullet", text: bul[2], label: "", checked: false, num: 0, level: 0, indent: editor._leadingIndentCols(bul[1]) });
                i++;
                continue;
            }
            const num = line.match(/^(\s*)(\d+)\.\s+(.*)$/);
            if (num) {
                blocks.push({ kind: "numbered", text: num[3], label: "", checked: false, num: Number(num[2]) || 1, level: 0, indent: editor._leadingIndentCols(num[1]) });
                i++;
                continue;
            }
            const qt = line.match(/^\s*>\s?(.*)$/);
            if (qt) {
                blocks.push({ kind: "quote", text: qt[1], label: "", checked: false, num: 0, level: 0, indent: 0 });
                i++;
                continue;
            }
            blocks.push({ kind: "paragraph", text: line, label: "", checked: false, num: 0, level: 0, indent: 0 });
            i++;
        }
        if (inCode) {
            blocks.push({ kind: "code", text: codeLines.join("\n"), label: codeLang, checked: false, num: 0, level: 0, indent: 0 });
        }
        if (blocks.length === 0) {
            blocks.push({ kind: "paragraph", text: "", label: "", checked: false, num: 0, level: 0, indent: 0 });
        }
        return blocks;
    }

    function serializeMarkdownBlocks(blocks) {
        const list = Array.isArray(blocks) ? blocks : [];
        const out = [];
        let prevKind = "";
        for (let i = 0; i < list.length; i++) {
            const b = list[i];
            if (!b) continue;
            const k = String(b.kind || "paragraph");
            const txt = String(b.text ?? "");
            const lbl = String(b.label ?? "");
            const pad = " ".repeat(Math.max(0, Number(b.indent || 0)));
            let line = "";
            if (k === "h1" || k === "h2" || k === "h3") {
                const defaultLvl = k === "h1" ? 1 : (k === "h2" ? 2 : 3);
                const lvl = Math.max(1, Math.min(6, Number(b.level || defaultLvl)));
                line = `${"#".repeat(lvl)} ${txt}`;
            } else if (k === "check") line = `${pad}- [${b.checked ? "x" : " "}] ${txt}`;
            else if (k === "field") line = txt.length > 0 ? `**${lbl}:** ${txt}` : `**${lbl}:**`;
            else if (k === "bullet") line = txt.length > 0 ? `${pad}- ${txt}` : `${pad}-`;
            else if (k === "numbered") line = `${pad}${b.num || 1}. ${txt}`;
            else if (k === "quote") line = `> ${txt}`;
            else if (k === "divider") line = "---";
            else if (k === "code") line = `\`\`\`${lbl}\n${txt}\n\`\`\``;
            else if (k === "table") line = txt;
            else line = txt;

            if (i > 0) {
                const isListKind = (kind) => (kind === "check" || kind === "bullet" || kind === "numbered");
                const sameTightList = (k === prevKind && (isListKind(k) || k === "field" || k === "quote"))
                    || (isListKind(k) && isListKind(prevKind) && Number(b.indent || 0) !== Number(list[i - 1]?.indent || 0));
                const headingToBody = (prevKind === "h2" || prevKind === "h3") && (isListKind(k) || k === "field");
                if (!sameTightList && !headingToBody) {
                    out.push("");
                }
            }
            out.push(line);
            prevKind = k;
        }
        return out.join("\n") + "\n";
    }

    function fieldPlaceholder(label) {
        const clean = String(label ?? "").trim().toLowerCase();
        if (!clean.length) return "Add value…";
        return `Add ${clean}…`;
    }

    function makeDynaVariants(prevText, nextText) {
        const clean = String(nextText ?? "").trim();
        const prev = String(prevText ?? "").trim();
        const words = clean.split(/\s+/).filter(Boolean);
        const brief = words.length > 12 ? words.slice(0, 11).join(" ") + "…" : clean;
        const detailed = prev.length > clean.length ? prev : clean;
        return { brief: brief, balanced: clean, detailed: detailed };
    }

    function handleEscape() {
        if (editor.slashMenuOpen) {
            editor.slashMenuOpen = false;
            editor.slashTargetIndex = -1;
            return true;
        }
        if (editor.activeTool.length > 0) {
            editor.activeTool = "";
            return true;
        }
        return false;
    }

    // ── Model management & reconciliation ───────────────────────────────────
    ListModel { id: blockModel }

    function resetForDocument() {
        editor.humanLockedUids = ({});
        editor.hasHumanEdits = false;
        editor.userEditDelta = "";
        editor.selectedUid = -1;
        editor.focusedUid = -1;
        editor.slashMenuOpen = false;
        editor.slashTargetIndex = -1;
        editor.unifiedRedoStack = [];
        editor._localUndoStack = [];
    }

    function recomputeMeta() {
        let tot = 0;
        let done = 0;
        let words = 0;
        let secs = 0;
        let pendingDiffs = false;
        const sec = {};
        const tails = {};
        const outline = [];
        const matches = [];
        const q = editor.findQuery.trim().toLowerCase();
        let curH2Uid = -1;
        let curH2Tot = 0;
        let curH2Done = 0;
        let runSeqByIndent = {};
        let maxFieldLen = 0;

        for (let i = 0; i < blockModel.count; i++) {
            const it = blockModel.get(i);
            const k = it.kind;
            const txt = String(it.text ?? "");
            const lbl = String(it.label ?? "");
            if (it.diffActive) pendingDiffs = true;
            if (txt.trim().length > 0) words += txt.trim().split(/\s+/).length;
            if (k === "field" && lbl.trim().length > 0) {
                words += lbl.trim().split(/\s+/).length;
                maxFieldLen = Math.max(maxFieldLen, lbl.length);
            }
            if (q.length > 0 && (txt.toLowerCase().includes(q) || lbl.toLowerCase().includes(q))) {
                matches.push(i);
            }
            if (k === "numbered") {
                const ind = Math.max(0, Number(it.indent || 0));
                for (const key in runSeqByIndent) {
                    if (Number(key) > ind) delete runSeqByIndent[key];
                }
                const seq = (runSeqByIndent[ind] || 0) + 1;
                runSeqByIndent[ind] = seq;
                if (it.num !== seq) blockModel.setProperty(i, "num", seq);
            } else if (k !== "bullet" && k !== "check") {
                runSeqByIndent = {};
            }
            if (k === "h1" || k === "h2" || k === "h3") {
                if (k === "h1" || k === "h2") {
                    if (curH2Uid >= 0 && curH2Tot > 0) sec[curH2Uid] = { done: curH2Done, total: curH2Tot };
                    curH2Uid = k === "h2" ? it.uid : -1;
                    curH2Tot = 0;
                    curH2Done = 0;
                }
                if (k === "h2") secs++;
                outline.push({ uid: it.uid, index: i, kind: k, title: txt || (k === "h1" ? "Untitled" : "Section") });
            } else if (k === "check") {
                tot++;
                if (it.checked) done++;
                if (curH2Uid >= 0) {
                    curH2Tot++;
                    if (it.checked) curH2Done++;
                }
                const next = (i + 1 < blockModel.count) ? blockModel.get(i + 1) : null;
                if (!next || next.kind !== "check") {
                    tails[it.uid] = true;
                }
            }
        }
        if (curH2Uid >= 0 && curH2Tot > 0) sec[curH2Uid] = { done: curH2Done, total: curH2Tot };
        editor.totalChecks = tot;
        editor.doneChecks = done;
        editor.wordCount = words;
        editor.sectionCount = secs;
        editor.outlineItems = outline;
        editor.sectionStats = sec;
        editor.checklistTailUids = tails;
        editor.findMatchIndices = matches;
        editor.hasPendingDiffs = pendingDiffs;
        if (editor.findMatchCursor >= matches.length) editor.findMatchCursor = 0;
        editor.fieldLabelColWidth = maxFieldLen > 0 ? Math.max(100, Math.min(166, Math.round(maxFieldLen * 7.6 + 10))) : 112;
    }

    onFindQueryChanged: editor.recomputeMeta()

    function snapshotBlocks() {
        const arr = [];
        for (let i = 0; i < blockModel.count; i++) {
            const it = blockModel.get(i);
            arr.push({ kind: it.kind, text: it.text, label: it.label, checked: it.checked, num: it.num, level: it.level, indent: it.indent });
        }
        return arr;
    }

    function emitMarkdown() {
        const md = editor.serializeMarkdownBlocks(editor.snapshotBlocks());
        if (md === editor.lastSerialized) return;
        editor.lastSerialized = md;
        editor.internalMutating = true;
        editor.markdown = md;
        editor.internalMutating = false;
        editor.edited(md);
    }

    function markHumanLock(idx, uid, newText) {
        const nextMap = Object.assign({}, editor.humanLockedUids);
        nextMap[uid] = true;
        editor.humanLockedUids = nextMap;
        editor.hasHumanEdits = true;
        editor.userEditDelta = `¶${idx + 1}: ${String(newText ?? "").slice(0, 120)}`;
        if (idx >= 0 && idx < blockModel.count) {
            blockModel.setProperty(idx, "editedByYou", true);
        }
        if (editor.model && typeof editor.model.recordUserEditDelta === "function") {
            editor.model.recordUserEditDelta({
                path: editor.docPath,
                blockId: String(uid),
                summary: editor.userEditDelta
            });
        }
    }

    function isBlockLocked(uid) {
        return uid === editor.focusedUid || !!editor.humanLockedUids[uid];
    }

    function loadFromMarkdown(rawText, fromAgent) {
        const parsed = editor.parseMarkdownBlocks(rawText);
        editor.lastSerialized = String(rawText ?? "");
        const agentMode = fromAgent === true;
        const common = Math.min(blockModel.count, parsed.length);
        let skippedLocked = 0;

        for (let i = 0; i < common; i++) {
            const cur = blockModel.get(i);
            const nxt = parsed[i];
            if (agentMode && editor.isBlockLocked(cur.uid)) {
                if (cur.text !== nxt.text || cur.kind !== nxt.kind) skippedLocked++;
                continue;
            }
            if (agentMode && cur.text !== nxt.text && cur.text.length > 0 && nxt.kind !== "divider") {
                const vars = editor.makeDynaVariants(cur.text, nxt.text);
                blockModel.setProperty(i, "prevText", cur.text);
                blockModel.setProperty(i, "diffActive", true);
                blockModel.setProperty(i, "dynaMode", "Balanced");
                blockModel.setProperty(i, "dynaBrief", vars.brief);
                blockModel.setProperty(i, "dynaBalanced", vars.balanced);
                blockModel.setProperty(i, "dynaDetailed", vars.detailed);
            }
            if (cur.kind !== nxt.kind) blockModel.setProperty(i, "kind", nxt.kind);
            if (cur.text !== nxt.text) blockModel.setProperty(i, "text", nxt.text);
            if (cur.label !== nxt.label) blockModel.setProperty(i, "label", nxt.label);
            if (cur.checked !== nxt.checked) blockModel.setProperty(i, "checked", nxt.checked);
            if (cur.num !== nxt.num) blockModel.setProperty(i, "num", nxt.num);
            if (cur.level !== (nxt.level || 0)) blockModel.setProperty(i, "level", Number(nxt.level || 0));
            if (cur.indent !== (nxt.indent || 0)) blockModel.setProperty(i, "indent", Number(nxt.indent || 0));
        }
        while (blockModel.count > parsed.length) {
            const last = blockModel.get(blockModel.count - 1);
            if (agentMode && editor.isBlockLocked(last.uid)) break;
            blockModel.remove(blockModel.count - 1);
        }
        for (let i = common; i < parsed.length; i++) {
            const nxt = parsed[i];
            const vars = editor.makeDynaVariants("", nxt.text);
            blockModel.append({
                uid: editor.nextUid++,
                kind: nxt.kind,
                text: nxt.text,
                label: nxt.label,
                checked: nxt.checked,
                num: nxt.num,
                level: Number(nxt.level || 0),
                indent: Number(nxt.indent || 0),
                editedByYou: false,
                diffActive: agentMode && nxt.text.length > 0 && nxt.kind !== "divider",
                prevText: "",
                dynaMode: "Balanced",
                dynaBrief: vars.brief,
                dynaBalanced: vars.balanced,
                dynaDetailed: vars.detailed
            });
        }
        editor.recomputeMeta();
        if (skippedLocked > 0) {
            editor.statusNotice(`Kept your edits in ${skippedLocked} paragraph${skippedLocked === 1 ? "" : "s"}`);
        }
    }

    onMarkdownChanged: {
        if (editor.internalMutating) return;
        editor.loadFromMarkdown(editor.markdown, false);
    }

    Component.onCompleted: {
        editor.loadFromMarkdown(editor.markdown, false);
    }

    function indexOfUid(uid) {
        for (let i = 0; i < blockModel.count; i++) {
            if (blockModel.get(i).uid === uid) return i;
        }
        return -1;
    }

    function scrollToBlockIndex(idx) {
        if (idx < 0 || idx >= blockModel.count) return;
        const item = blockRep.itemAt(idx);
        if (!item) return;
        const targetY = Math.max(0, Math.min(docScroll.contentHeight - docScroll.height, item.y - 24));
        docScroll.contentY = targetY;
        const it = blockModel.get(idx);
        editor.selectedUid = it.uid;
        editor.pendingFocusUid = it.uid;
    }

    function jumpToNextFindMatch(delta) {
        if (editor.findMatchIndices.length === 0) return;
        const next = (editor.findMatchCursor + delta + editor.findMatchIndices.length) % editor.findMatchIndices.length;
        editor.findMatchCursor = next;
        editor.scrollToBlockIndex(editor.findMatchIndices[next]);
    }

    function replaceCurrentMatch() {
        const q = editor.findQuery.trim();
        if (!q.length || editor.findMatchIndices.length === 0) return;
        const idx = editor.findMatchIndices[editor.findMatchCursor];
        if (idx < 0 || idx >= blockModel.count) return;
        const it = blockModel.get(idx);
        const curTxt = String(it.text ?? "");
        const curLbl = String(it.label ?? "");
        const re = new RegExp(q.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"), "i");
        const matchedText = re.test(curTxt);
        const matchedLabel = !matchedText && it.kind === "field" && re.test(curLbl);
        if (!matchedText && !matchedLabel) return;
        const prevMd = editor.serializeMarkdownBlocks(editor.snapshotBlocks());
        editor._pushDocUndoSnapshot(prevMd, `Replace "${q.slice(0, 20)}"`);
        if (matchedText) {
            const nextTxt = curTxt.replace(re, editor.replaceText);
            blockModel.setProperty(idx, "text", nextTxt);
            editor.markHumanLock(idx, it.uid, nextTxt);
        } else {
            const nextLbl = curLbl.replace(re, editor.replaceText);
            blockModel.setProperty(idx, "label", nextLbl);
            editor.markHumanLock(idx, it.uid, curTxt);
        }
        editor.recomputeMeta();
        editor.emitMarkdown();
    }

    function insertBlockAt(idx, kind, text, label, opts) {
        if (!(opts && opts.skipUndo)) {
            const prevMd = editor.serializeMarkdownBlocks(editor.snapshotBlocks());
            editor._pushDocUndoSnapshot(prevMd, `Insert ${kind}`);
        }
        const pos = Math.max(0, Math.min(idx, blockModel.count));
        const uid = editor.nextUid++;
        const txt = String(text ?? "");
        const vars = editor.makeDynaVariants("", txt);
        const defaultLvl = kind === "h1" ? 1 : (kind === "h2" ? 2 : (kind === "h3" ? 3 : 0));
        const levelVal = (opts && opts.level !== undefined) ? Number(opts.level) : defaultLvl;
        const indentVal = (opts && opts.indent !== undefined) ? Math.max(0, Number(opts.indent)) : 0;
        blockModel.insert(pos, {
            uid: uid,
            kind: kind,
            text: txt,
            label: String(label ?? ""),
            checked: false,
            num: 1,
            level: levelVal,
            indent: indentVal,
            editedByYou: true,
            diffActive: false,
            prevText: "",
            dynaMode: "Balanced",
            dynaBrief: vars.brief,
            dynaBalanced: vars.balanced,
            dynaDetailed: vars.detailed
        });
        editor.markHumanLock(pos, uid, txt);
        editor.recomputeMeta();
        editor.emitMarkdown();
        editor.pendingFocusOffset = -1;
        editor.pendingFocusEdge = (opts && opts.focusEdge) ? String(opts.focusEdge) : "end";
        editor.pendingFocusUid = uid;
        return uid;
    }

    function appendCitedQuote(quoteText, sourceLabel) {
        const clean = String(quoteText ?? "").trim();
        if (!clean.length) return;
        const line = sourceLabel && sourceLabel.length > 0 ? `"${clean}" — ${sourceLabel}` : clean;
        editor.insertBlockAt(blockModel.count, "quote", line, "");
    }

    function removeBlockAt(idx) {
        if (idx < 0 || idx >= blockModel.count) return;
        const prevMd = editor.serializeMarkdownBlocks(editor.snapshotBlocks());
        const removedItem = blockModel.get(idx);
        const removedSnippet = String(removedItem?.text ?? "").replace(/\s+/g, " ").trim().slice(0, 28);
        const undoLabel = removedSnippet.length > 0 ? `Remove "${removedSnippet}"` : `Remove ¶${idx + 1}`;
        const focusIdx = idx > 0 ? idx - 1 : (blockModel.count > 1 ? 1 : -1);
        const targetUid = focusIdx >= 0 ? blockModel.get(focusIdx).uid : -1;
        blockModel.remove(idx);
        if (editor.model && typeof editor.model.pushUnifiedUndo === "function") {
            if (editor.docPath && editor.docPath.length > 0) {
                editor.model.pushUnifiedUndo({
                    domain: "doc",
                    op: "doc_restore",
                    path: editor.docPath,
                    prevContent: prevMd,
                    expectedMtime: Number(editor.syncedMtime || 0),
                    label: undoLabel
                });
            } else {
                editor.model.pushUnifiedUndo({
                    domain: "doc",
                    label: undoLabel,
                    undoFn: () => {
                        if (!editor || !editor.visible) return false;
                        editor.loadFromMarkdown(prevMd, false);
                        editor.emitMarkdown();
                        return true;
                    }
                });
            }
        }
        if (blockModel.count === 0) {
            editor.insertBlockAt(0, "paragraph", "", "", { skipUndo: true });
            editor.statusNotice("Removed block — press Ctrl+Z to put back");
            return;
        }
        editor.recomputeMeta();
        editor.emitMarkdown();
        editor.statusNotice("Removed block — press Ctrl+Z to put back");
        if (targetUid >= 0) editor.pendingFocusUid = targetUid;
    }

    function focusNeighbor(idx, delta, edge) {
        const target = idx + delta;
        if (target >= 0 && target < blockModel.count) {
            editor.pendingFocusEdge = edge ? String(edge) : (delta > 0 ? "start" : "end");
            editor.pendingFocusUid = blockModel.get(target).uid;
        }
    }

    function toggleCheckAt(idx) {
        if (idx < 0 || idx >= blockModel.count) return;
        const prevMd = editor.serializeMarkdownBlocks(editor.snapshotBlocks());
        const it = blockModel.get(idx);
        editor._pushDocUndoSnapshot(prevMd, it.checked ? "Uncheck item" : "Check item");
        blockModel.setProperty(idx, "checked", !it.checked);
        editor.markHumanLock(idx, it.uid, it.text);
        editor.recomputeMeta();
        editor.emitMarkdown();
    }

    function updateBlockText(idx, newText, cursorPos) {
        if (idx < 0 || idx >= blockModel.count) return;
        const it = blockModel.get(idx);
        if (it.text === newText) return;
        // Slash `/` trigger on an empty paragraph
        if (it.kind === "paragraph" && newText === "/") {
            editor.slashTargetIndex = idx;
            editor.slashMenuOpen = true;
            blockModel.setProperty(idx, "text", "");
            editor.slashTextCleared(it.uid);
            return;
        } else if (editor.slashMenuOpen && editor.slashTargetIndex === idx) {
            editor.slashMenuOpen = false;
        }

        if (it.kind === "paragraph") {
            let newKind = "";
            let newLevel = 0;
            let prefixLen = 0;
            const chkMatch = newText.match(/^(\[\]\s|-\s\[\s?\]\s)/);
            if (chkMatch) {
                newKind = "check";
                prefixLen = chkMatch[0].length;
            } else if (newText.startsWith("# ")) {
                newKind = "h1";
                newLevel = 1;
                prefixLen = 2;
            } else if (newText.startsWith("## ")) {
                newKind = "h2";
                newLevel = 2;
                prefixLen = 3;
            } else if (newText.startsWith("### ")) {
                newKind = "h3";
                newLevel = 3;
                prefixLen = 4;
            } else if (newText.startsWith("- ") || newText.startsWith("* ")) {
                newKind = "bullet";
                prefixLen = 2;
            } else if (newText.startsWith("> ")) {
                newKind = "quote";
                prefixLen = 2;
            }
            if (newKind.length > 0) {
                const prevMd = editor.serializeMarkdownBlocks(editor.snapshotBlocks());
                editor._pushDocUndoSnapshot(prevMd, `Convert to ${newKind}`);
                const stripped = newText.slice(prefixLen);
                const nextPos = (cursorPos !== undefined && cursorPos !== null)
                    ? Math.max(0, Math.min(stripped.length, Number(cursorPos) - prefixLen))
                    : stripped.length;
                blockModel.setProperty(idx, "kind", newKind);
                if (newKind === "check") blockModel.setProperty(idx, "checked", false);
                if (newLevel > 0) blockModel.setProperty(idx, "level", newLevel);
                blockModel.setProperty(idx, "text", stripped);
                editor.markHumanLock(idx, it.uid, stripped);
                editor.recomputeMeta();
                editor.emitMarkdown();
                editor.prefixStripped(it.uid, stripped, nextPos);
                return;
            }
        }
        blockModel.setProperty(idx, "text", newText);
        editor.markHumanLock(idx, it.uid, newText);
        editor.recomputeMeta();
        editor.emitMarkdown();
    }

    function updateFieldLabel(idx, newLabel) {
        if (idx < 0 || idx >= blockModel.count) return;
        const it = blockModel.get(idx);
        if (it.label === newLabel) return;
        blockModel.setProperty(idx, "label", newLabel);
        editor.markHumanLock(idx, it.uid, it.text);
        editor.recomputeMeta();
        editor.emitMarkdown();
    }

    function handleReturnOnBlock(idx, cursorPos) {
        if (idx < 0 || idx >= blockModel.count) return;
        const it = blockModel.get(idx);
        const raw = String(it.text ?? "");
        const pos = (cursorPos !== undefined && cursorPos !== null)
            ? Math.max(0, Math.min(raw.length, Number(cursorPos)))
            : raw.length;
        const before = raw.slice(0, pos);
        const after = raw.slice(pos);

        if (it.kind === "field") {
            if (idx + 1 < blockModel.count && blockModel.get(idx + 1).kind === "field") {
                editor.focusNeighbor(idx, 1);
            } else {
                editor.insertBlockAt(idx + 1, "paragraph", "", "", { focusEdge: "start" });
            }
            return;
        }
        const prevMd = editor.serializeMarkdownBlocks(editor.snapshotBlocks());
        editor._pushDocUndoSnapshot(prevMd, "Split block");
        if (it.kind === "check" || it.kind === "bullet" || it.kind === "numbered") {
            if (raw.trim().length === 0) {
                blockModel.setProperty(idx, "kind", "paragraph");
                blockModel.setProperty(idx, "indent", 0);
                editor.recomputeMeta();
                editor.emitMarkdown();
                return;
            }
            if (pos < raw.length) {
                blockModel.setProperty(idx, "text", before);
                editor.markHumanLock(idx, it.uid, before);
            }
            editor.insertBlockAt(idx + 1, it.kind, after, "", { indent: it.indent || 0, focusEdge: "start", skipUndo: true });
            return;
        }
        if (it.kind === "h2" && after.length === 0 && idx + 1 < blockModel.count && blockModel.get(idx + 1).kind === "check") {
            editor.insertBlockAt(idx + 1, "check", "", "", { focusEdge: "start", skipUndo: true });
            return;
        }
        if (pos < raw.length) {
            blockModel.setProperty(idx, "text", before);
            editor.markHumanLock(idx, it.uid, before);
        }
        editor.insertBlockAt(idx + 1, "paragraph", after, "", { focusEdge: "start", skipUndo: true });
    }

    function mergeBlockWithPrevious(idx) {
        if (idx < 0 || idx >= blockModel.count) return;
        const cur = blockModel.get(idx);
        const curText = String(cur.text ?? "");
        if (curText.length === 0) {
            if (cur.kind !== "paragraph") {
                const prevMd = editor.serializeMarkdownBlocks(editor.snapshotBlocks());
                editor._pushDocUndoSnapshot(prevMd, "Clear block format");
                blockModel.setProperty(idx, "kind", "paragraph");
                blockModel.setProperty(idx, "level", 0);
                blockModel.setProperty(idx, "indent", 0);
                editor.recomputeMeta();
                editor.emitMarkdown();
            } else if (blockModel.count > 1) {
                editor.removeBlockAt(idx);
            }
            return;
        }
        if (idx === 0) {
            if (cur.kind !== "paragraph") {
                const prevMd = editor.serializeMarkdownBlocks(editor.snapshotBlocks());
                editor._pushDocUndoSnapshot(prevMd, "Clear block format");
                blockModel.setProperty(idx, "kind", "paragraph");
                blockModel.setProperty(idx, "level", 0);
                blockModel.setProperty(idx, "indent", 0);
                editor.recomputeMeta();
                editor.emitMarkdown();
            }
            return;
        }
        const prev = blockModel.get(idx - 1);
        const prevMergeable = prev && prev.kind !== "divider" && prev.kind !== "field" && prev.kind !== "code" && prev.kind !== "table";
        if (!prevMergeable) {
            if (cur.kind !== "paragraph") {
                const prevMd = editor.serializeMarkdownBlocks(editor.snapshotBlocks());
                editor._pushDocUndoSnapshot(prevMd, "Clear block format");
                blockModel.setProperty(idx, "kind", "paragraph");
                blockModel.setProperty(idx, "level", 0);
                blockModel.setProperty(idx, "indent", 0);
                editor.recomputeMeta();
                editor.emitMarkdown();
            }
            return;
        }
        if (cur.kind !== "paragraph" && cur.kind !== prev.kind) {
            const prevMd = editor.serializeMarkdownBlocks(editor.snapshotBlocks());
            editor._pushDocUndoSnapshot(prevMd, "Clear block format");
            blockModel.setProperty(idx, "kind", "paragraph");
            blockModel.setProperty(idx, "level", 0);
            blockModel.setProperty(idx, "indent", 0);
            editor.recomputeMeta();
            editor.emitMarkdown();
            return;
        }
        const prevMd = editor.serializeMarkdownBlocks(editor.snapshotBlocks());
        editor._pushDocUndoSnapshot(prevMd, "Merge paragraphs");
        const prevText = String(prev.text ?? "");
        const joinPos = prevText.length;
        const merged = prevText + curText;
        const prevUid = prev.uid;
        blockModel.setProperty(idx - 1, "text", merged);
        editor.markHumanLock(idx - 1, prevUid, merged);
        blockModel.remove(idx);
        editor.recomputeMeta();
        editor.emitMarkdown();
        editor.pendingFocusOffset = joinPos;
        editor.pendingFocusEdge = "offset";
        editor.pendingFocusUid = prevUid;
    }

    // ── Locus & Mineral Diff operations ─────────────────────────────────────
    function selectBlockLocus(idx, itemRef, byKeyboard, openPopover) {
        if (idx < 0 || idx >= blockModel.count) return;
        const it = blockModel.get(idx);
        editor.selectedUid = it.uid;
        const locus = {
            kind: "doc",
            id: String(it.uid),
            label: `${editor.docTitle || "Document"} · ¶${idx + 1}`,
            path: editor.docPath,
            meta: { uid: it.uid, index: idx, kind: it.kind, text: it.text, userEditDelta: editor.userEditDelta },
            quickChips: [
                { label: "Tighten", prompt: "Make this block tighter and clearer" },
                { label: "Checklist", prompt: "Turn this into actionable checklist items" },
                { label: "Expand", prompt: "Add key details and timing" }
            ]
        };
        if (editor.model && typeof editor.model.setLocus === "function") {
            editor.model.setLocus(locus);
        }
        if (openPopover) {
            const pt = itemRef ? itemRef.mapToItem(editor, 24, 0) : Qt.point(24, 60);
            const h = itemRef ? itemRef.height : 28;
            editor.locusRequested(locus, pt, h, !!byKeyboard);
        }
    }

    function stageBlockDiff(uid, newText) {
        const idx = editor.indexOfUid(uid);
        if (idx < 0) return;
        const prevMd = editor.serializeMarkdownBlocks(editor.snapshotBlocks());
        const it = blockModel.get(idx);
        const oldText = String(it.text ?? "");
        const next = String(newText ?? "");
        const vars = editor.makeDynaVariants(oldText, next);
        blockModel.setProperty(idx, "prevText", oldText);
        blockModel.setProperty(idx, "text", next);
        blockModel.setProperty(idx, "diffActive", true);
        blockModel.setProperty(idx, "dynaMode", "Balanced");
        blockModel.setProperty(idx, "dynaBrief", vars.brief);
        blockModel.setProperty(idx, "dynaBalanced", vars.balanced);
        blockModel.setProperty(idx, "dynaDetailed", vars.detailed);
        editor.recomputeMeta();
        if (editor.model && typeof editor.model.pushUnifiedUndo === "function") {
            if (editor.docPath && editor.docPath.length > 0) {
                editor.model.pushUnifiedUndo({
                    domain: "doc",
                    op: "doc_restore",
                    path: editor.docPath,
                    prevContent: prevMd,
                    expectedMtime: Number(editor.syncedMtime || 0),
                    label: `Edit ¶${idx + 1}`
                });
            } else {
                editor.model.pushUnifiedUndo({
                    domain: "doc",
                    label: `Edit ¶${idx + 1}`,
                    undoFn: () => { if (!editor || !editor.visible) return false; editor.revertBlockDiff(uid); return true; }
                });
            }
        }
    }

    function setBlockDynaMode(uid, mode) {
        const idx = editor.indexOfUid(uid);
        if (idx < 0) return;
        const it = blockModel.get(idx);
        blockModel.setProperty(idx, "dynaMode", mode);
        if (mode === "Brief") blockModel.setProperty(idx, "text", it.dynaBrief);
        else if (mode === "Detailed") blockModel.setProperty(idx, "text", it.dynaDetailed);
        else blockModel.setProperty(idx, "text", it.dynaBalanced);
        editor.recomputeMeta();
    }

    function keepBlockDiff(uid) {
        const idx = editor.indexOfUid(uid);
        if (idx < 0) return;
        blockModel.setProperty(idx, "diffActive", false);
        blockModel.setProperty(idx, "prevText", "");
        editor.recomputeMeta();
        editor.emitMarkdown();
        editor.statusNotice(`Kept update to ¶${idx + 1}`);
    }

    function revertBlockDiff(uid) {
        const idx = editor.indexOfUid(uid);
        if (idx < 0) return;
        const it = blockModel.get(idx);
        if (it.prevText !== undefined && it.prevText !== null) {
            blockModel.setProperty(idx, "text", it.prevText);
        }
        blockModel.setProperty(idx, "diffActive", false);
        blockModel.setProperty(idx, "prevText", "");
        editor.recomputeMeta();
        editor.emitMarkdown();
        editor.statusNotice(`Put back ¶${idx + 1}`);
    }

    function applyLocalQuickSteer(uid, instruction) {
        const idx = editor.indexOfUid(uid);
        if (idx < 0) return;
        const it = blockModel.get(idx);
        const prompt = String(instruction ?? "").trim();
        if (!prompt.length) return;
        if (editor.model && editor.model.connected && editor.model.anyAgentReady && typeof editor.model.submitScopedSteer === "function") {
            editor.model.submitScopedSteer(prompt);
            return;
        }
        // Offline / AI-off graceful standalone fallback for quick transforms
        const cur = String(it.text ?? "").trim();
        let next = cur;
        if (/short|brief|trim/i.test(prompt)) {
            const parts = cur.split(/(?<=[.!?])\s+/);
            next = parts.length > 1 ? parts[0] : cur.split(/\s+/).slice(0, 12).join(" ");
        } else if (/check|task/i.test(prompt)) {
            blockModel.setProperty(idx, "kind", "check");
        } else {
            next = cur.length > 0 ? `${cur} — ${prompt}` : prompt;
        }
        editor.stageBlockDiff(uid, next);
    }

    function addCommentForBlock(uid, text, fixText) {
        const idx = editor.indexOfUid(uid);
        const clean = String(text ?? "").trim();
        if (!clean.length) return;
        const next = (editor.comments ?? []).concat([{
            id: "c-" + Date.now(),
            uid: uid,
            blockLabel: idx >= 0 ? `¶${idx + 1}` : "Doc",
            text: clean,
            fixText: String(fixText ?? ""),
            severity: "note"
        }]);
        editor.comments = next;
    }

    function dismissComment(commentId) {
        editor.comments = (editor.comments ?? []).filter(c => c && c.id !== commentId);
    }

    function applyCommentFix(comment) {
        if (!comment) return;
        const targetUid = comment.uid > 0 ? comment.uid : (blockModel.count > 0 ? blockModel.get(0).uid : -1);
        if (targetUid >= 0 && comment.fixText && comment.fixText.length > 0) {
            editor.stageBlockDiff(targetUid, comment.fixText);
        }
        editor.dismissComment(comment.id);
    }

    // ── Layout ──────────────────────────────────────────────────────────────
    ColumnLayout {
        anchors.fill: parent
        spacing: 6

        // ── Contextual Sub-Drawer: Outline (TOC) ──
        Rectangle {
            visible: editor.activeTool === "outline"
            Layout.fillWidth: true
            Layout.leftMargin: 16
            Layout.rightMargin: 16
            implicitHeight: outlineFlow.implicitHeight + 18
            radius: S.DS.rCard
            color: S.DS.washTray

            Flow {
                id: outlineFlow
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 12 }
                spacing: 6

                S.TText {
                    visible: editor.outlineItems.length === 0
                    text: "No headings yet — click + Heading to add one."
                    role: "meta"
                    size: 13
                    ink: "meta"
                }

                Repeater {
                    model: editor.activeTool === "outline" ? editor.outlineItems : []
                    delegate: S.TButton {
                        required property var modelData
                        readonly property var st: modelData.kind === "h2" ? (editor.sectionStats[modelData.uid] ?? null) : null
                        compact: true
                        variant: editor.selectedUid === modelData.uid ? "primary" : "subtle"
                        text: st ? `${modelData.title} (${st.done}/${st.total})` : modelData.title
                        onClicked: editor.scrollToBlockIndex(modelData.index)
                    }
                }
            }
        }

        // ── Contextual Sub-Drawer: + Block Inserter ──
        Rectangle {
            visible: editor.activeTool === "insert" || editor.slashMenuOpen
            Layout.fillWidth: true
            Layout.leftMargin: 16
            Layout.rightMargin: 16
            implicitHeight: insertFlow.implicitHeight + 18
            radius: S.DS.rCard
            color: S.DS.washTray

            Flow {
                id: insertFlow
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 12 }
                spacing: 6

                Repeater {
                    model: [
                        { kind: "check", label: "Checklist", icon: "check_box" },
                        { kind: "h2", label: "Heading", icon: "title" },
                        { kind: "field", label: "Detail", icon: "table_rows" },
                        { kind: "table", label: "Table", icon: "table_chart" },
                        { kind: "bullet", label: "Bullet", icon: "format_list_bulleted" },
                        { kind: "numbered", label: "Numbered", icon: "format_list_numbered" },
                        { kind: "quote", label: "Note", icon: "format_quote" },
                        { kind: "code", label: "Code", icon: "code" },
                        { kind: "divider", label: "Divider", icon: "horizontal_rule" }
                    ]
                    delegate: S.TButton {
                        required property var modelData
                        compact: true
                        variant: "subtle"
                        icon: modelData.icon
                        text: modelData.label
                        onClicked: {
                            const targetPos = editor.slashMenuOpen && editor.slashTargetIndex >= 0
                                ? editor.slashTargetIndex
                                : (editor.selectedUid >= 0 ? editor.indexOfUid(editor.selectedUid) + 1 : blockModel.count);
                            const starterText = modelData.kind === "table"
                                ? "| Column 1 | Column 2 |\n| --- | --- |\n| Value 1 | Value 2 |"
                                : "";
                            if (editor.slashMenuOpen && editor.slashTargetIndex >= 0 && editor.slashTargetIndex < blockModel.count) {
                                const prevMd = editor.serializeMarkdownBlocks(editor.snapshotBlocks());
                                editor._pushDocUndoSnapshot(prevMd, `Convert to ${modelData.kind}`);
                                const targetUid = blockModel.get(editor.slashTargetIndex).uid;
                                blockModel.setProperty(editor.slashTargetIndex, "kind", modelData.kind);
                                if (modelData.kind === "field") blockModel.setProperty(editor.slashTargetIndex, "label", "Label");
                                blockModel.setProperty(editor.slashTargetIndex, "text", starterText);
                                editor.slashTextCleared(targetUid);
                                editor.pendingFocusUid = targetUid;
                                editor.recomputeMeta();
                                editor.emitMarkdown();
                            } else {
                                editor.insertBlockAt(targetPos, modelData.kind, starterText, modelData.kind === "field" ? "Label" : "");
                            }
                            editor.slashMenuOpen = false;
                            editor.slashTargetIndex = -1;
                            if (editor.activeTool === "insert") editor.activeTool = "";
                        }
                    }
                }
            }
        }

        // ── Contextual Sub-Drawer: Find & Replace (Ctrl+F) ──
        Rectangle {
            visible: editor.activeTool === "find"
            Layout.fillWidth: true
            Layout.leftMargin: 16
            Layout.rightMargin: 16
            implicitHeight: findCol.implicitHeight + 16
            radius: S.DS.rCard
            color: S.DS.washTray

            ColumnLayout {
                id: findCol
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 10; rightMargin: 10 }
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    S.SearchInput {
                        id: docFindField
                        Layout.fillWidth: true
                        placeholder: "Search in document…"
                        text: editor.findQuery
                        onEdited: v => editor.findQuery = v
                        onCleared: editor.findQuery = ""
                        onSubmitted: editor.jumpToNextFindMatch(1)
                        onDismissed: editor.activeTool = ""
                    }

                    S.TText {
                        text: editor.findQuery.trim().length > 0
                            ? `${editor.findMatchIndices.length > 0 ? editor.findMatchCursor + 1 : 0}/${editor.findMatchIndices.length}`
                            : ""
                        role: "meta"
                        size: 13
                        tabular: true
                        ink: "meta"
                    }

                    S.TButton {
                        compact: true
                        variant: "word"
                        icon: "keyboard_arrow_up"
                        enabled: editor.findMatchIndices.length > 0
                        onClicked: editor.jumpToNextFindMatch(-1)
                    }
                    S.TButton {
                        compact: true
                        variant: "word"
                        icon: "keyboard_arrow_down"
                        enabled: editor.findMatchIndices.length > 0
                        onClicked: editor.jumpToNextFindMatch(1)
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 28
                        radius: S.DS.rControl
                        color: S.DS.washTray

                        TextInput {
                            anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                            verticalAlignment: TextInput.AlignVCenter
                            renderType: Text.NativeRendering
                            color: S.DS.inkMain
                            selectionColor: editor.accentSelection
                            selectedTextColor: S.DS.inkMain
                            font.family: S.DS.fontMain
                            font.pixelSize: 13
                            text: editor.replaceText
                            onTextEdited: editor.replaceText = text
                            clip: true
                            Keys.onReturnPressed: event => {
                                editor.replaceCurrentMatch();
                                event.accepted = true;
                            }
                            Keys.onEnterPressed: event => {
                                editor.replaceCurrentMatch();
                                event.accepted = true;
                            }
                            Keys.onEscapePressed: event => {
                                editor.activeTool = "";
                                event.accepted = true;
                            }

                            S.TText {
                                visible: parent.text.length === 0
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Replace with…"
                                role: "meta"
                                size: 13
                                ink: "meta"
                            }
                        }
                    }

                    S.TButton {
                        compact: true
                        variant: "subtle"
                        text: "Replace"
                        enabled: editor.findMatchIndices.length > 0
                        onClicked: editor.replaceCurrentMatch()
                    }
                }
            }
        }

        // ── Contextual Sub-Drawer: Margin Comments & Review Notes ──
        Rectangle {
            visible: editor.activeTool === "comments"
            Layout.fillWidth: true
            Layout.leftMargin: 16
            Layout.rightMargin: 16
            implicitHeight: commentsCol.implicitHeight + 18
            radius: S.DS.rCard
            color: S.DS.washTray

            ColumnLayout {
                id: commentsCol
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 12 }
                spacing: 8

                Repeater {
                    model: editor.activeTool === "comments" ? editor.comments : []
                    delegate: RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 8

                        S.TGlyph {
                            text: "comment"
                            size: 14
                            ink: modelData.severity === "warn" ? "accent" : "meta"
                        }

                        S.TText {
                            Layout.fillWidth: true
                            text: `${modelData.blockLabel ? modelData.blockLabel + " · " : ""}${modelData.text}`
                            role: "meta"
                            size: 13
                            ink: "sec"
                            wrapMode: Text.Wrap
                        }

                        S.TButton {
                            visible: String(modelData.fixText ?? "").length > 0
                            compact: true
                            variant: "subtle"
                            text: "Apply fix"
                            onClicked: editor.applyCommentFix(modelData)
                        }

                        S.TButton {
                            compact: true
                            variant: "word"
                            text: "Dismiss"
                            onClicked: editor.dismissComment(modelData.id)
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 28
                        radius: S.DS.rControl
                        color: S.DS.washTray

                        TextInput {
                            id: newCommentIn
                            anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                            verticalAlignment: TextInput.AlignVCenter
                            renderType: Text.NativeRendering
                            color: S.DS.inkMain
                            selectionColor: editor.accentSelection
                            selectedTextColor: S.DS.inkMain
                            font.family: S.DS.fontMain
                            font.pixelSize: 13
                            clip: true
                            Keys.onReturnPressed: {
                                editor.addCommentForBlock(editor.selectedUid, text, "");
                                text = "";
                            }
                            Keys.onEnterPressed: {
                                editor.addCommentForBlock(editor.selectedUid, text, "");
                                text = "";
                            }
                            Keys.onEscapePressed: event => {
                                editor.activeTool = "";
                                event.accepted = true;
                            }

                            S.TText {
                                visible: parent.text.length === 0
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Add a note on this paragraph…"
                                role: "meta"
                                size: 13
                                ink: "meta"
                            }
                        }
                    }

                    S.TButton {
                        compact: true
                        variant: "subtle"
                        text: "Add"
                        enabled: newCommentIn.text.trim().length > 0
                        onClicked: {
                            editor.addCommentForBlock(editor.selectedUid, newCommentIn.text, "");
                            newCommentIn.text = "";
                        }
                    }
                }
            }
        }

        // ── Fallback inline checklist strip ONLY when checklist items exist without any section heading ──
        Item {
            visible: editor.totalChecks > 0 && Object.keys(editor.sectionStats || {}).length === 0
            Layout.fillWidth: true
            implicitHeight: 32

            RowLayout {
                anchors { fill: parent; leftMargin: 24; rightMargin: 24 }
                spacing: 10

                S.TText {
                    text: editor.doneChecks === editor.totalChecks
                        ? `All ${editor.totalChecks} done`
                        : `${editor.doneChecks} of ${editor.totalChecks} done`
                    role: "meta"
                    size: 13
                    tabular: true
                    ink: editor.doneChecks === editor.totalChecks ? "accent" : "meta"
                }

                Item {
                    Layout.preferredWidth: 64
                    implicitHeight: 4
                    Rectangle { anchors.fill: parent; radius: 2; color: S.DS.washSubtle }
                    Rectangle {
                        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                        width: editor.totalChecks > 0 ? Math.max(4, Math.round(64 * (editor.doneChecks / editor.totalChecks))) : 0
                        radius: 2
                        color: S.DS.accent
                        Behavior on width { NumberAnimation { duration: S.DS.dur(180); easing.type: Easing.OutCubic } }
                    }
                }

                Item { Layout.fillWidth: true }

                S.TButton {
                    visible: editor.doneChecks > 0
                    compact: true
                    variant: editor.hideDone ? "primary" : "subtle"
                    text: editor.hideDone ? "Show done" : "Hide done"
                    onClicked: editor.hideDone = !editor.hideDone
                }
            }
        }

        // ── Scrollable Rich Block Canvas (centered 780px editorial measure when expanded > 860px) ──
        Flickable {
            id: docScroll
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: width
            contentHeight: blocksCol.implicitHeight + 56 + editor.bottomInset
            flickableDirection: Flickable.VerticalFlick
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: StyledScrollBar {}

            ColumnLayout {
                id: blocksCol
                width: docScroll.width > 860 ? 780 : docScroll.width
                x: Math.round((docScroll.width - width) * 0.5)
                anchors { top: parent.top; topMargin: 12 }
                spacing: 3

                Repeater {
                    id: blockRep
                    model: blockModel
                    delegate: Item {
                        id: bRow
                        required property int index
                        required property int uid
                        required property string kind
                        required property string text
                        required property string label
                        required property bool checked
                        required property int num
                        required property int level
                        required property int indent
                        required property bool editedByYou
                        required property bool diffActive
                        required property string prevText
                        required property string dynaMode
                        required property string dynaBrief
                        required property string dynaBalanced
                        required property string dynaDetailed

                        readonly property bool hiddenByFilter: editor.hideDone && bRow.kind === "check" && bRow.checked
                        readonly property var h2Stat: bRow.kind === "h2" ? (editor.sectionStats[bRow.uid] ?? null) : null
                        readonly property bool isChecklistTail: !!editor.checklistTailUids[bRow.uid]
                        readonly property bool isSelected: editor.selectedUid === bRow.uid
                        readonly property bool isFindMatch: editor.findMatchIndices.includes(bRow.index)
                        readonly property real topGap: bRow.index === 0 ? 0
                            : bRow.kind === "h1" ? 10
                            : bRow.kind === "h2" ? 16
                            : bRow.kind === "h3" ? 10
                            : (bRow.kind === "paragraph" || bRow.kind === "quote" || bRow.kind === "code" || bRow.kind === "table") ? 5
                            : 0

                        visible: !bRow.hiddenByFilter
                        Layout.fillWidth: true
                        Layout.topMargin: bRow.visible ? bRow.topGap : 0
                        implicitHeight: bRow.visible
                            ? (bRow.kind === "divider" ? 20
                                : bRow.kind === "field" ? Math.max(36, fieldRow.implicitHeight + 10)
                                : bRow.kind === "code" ? codeWrap.implicitHeight + 8
                                : bRow.kind === "table" ? tableWrap.implicitHeight + 8
                                : bodyCol.implicitHeight + 6)
                            : 0

                        onTextChanged: {
                            if (fldValIn.text !== bRow.text) fldValIn.text = bRow.text;
                            if (blkEdit.text !== bRow.text) blkEdit.text = bRow.text;
                            if (codeEdit.text !== bRow.text) codeEdit.text = bRow.text;
                            if (tableEdit.text !== bRow.text) tableEdit.text = bRow.text;
                        }
                        onKindChanged: {
                            if (blkEdit.text !== bRow.text) blkEdit.text = bRow.text;
                        }
                        onLabelChanged: {
                            if (fldLabelIn.text !== bRow.label) fldLabelIn.text = bRow.label;
                        }

                        HoverHandler { id: rowHover }

                        // Block surface wash: Mineral Diff washBubble -> Selected washSubtle -> Hover washTray
                        Rectangle {
                            visible: bRow.kind !== "divider" && bRow.kind !== "code" && bRow.kind !== "table"
                            anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
                            radius: S.DS.rControl + 1
                            color: bRow.diffActive ? S.DS.washBubble
                                : bRow.isSelected ? S.DS.washSubtle
                                : bRow.isFindMatch ? S.DS.washActive
                                : (rowHover.hovered ? S.DS.washTray : "transparent")
                            Behavior on color { ColorAnimation { duration: S.DS.dur(90) } }
                        }

                        // Temporary 2px S.DS.agent left mark ONLY while a block has an unkept diff
                        Rectangle {
                            visible: bRow.diffActive
                            anchors { left: parent.left; leftMargin: 15; top: parent.top; bottom: parent.bottom; topMargin: 7; bottomMargin: 7 }
                            width: 2
                            radius: 1
                            color: S.DS.agent
                        }

                        // Left gutter `¶` locus handle (Point -> Locus -> Steer)
                        Item {
                            visible: bRow.kind !== "divider" && (rowHover.hovered || bRow.isSelected || gutterMa.containsMouse)
                            anchors { left: parent.left; leftMargin: 1; top: parent.top; topMargin: 6 }
                            width: 18
                            height: 20

                            S.TText {
                                anchors.centerIn: parent
                                text: "¶"
                                role: "meta"
                                size: 13
                                ink: gutterMa.containsMouse || bRow.isSelected ? "accent" : "faint"
                            }

                            MouseArea {
                                id: gutterMa
                                anchors { fill: parent; margins: -3 }
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onPressed: S.DS.markPointer()
                                onClicked: editor.selectBlockLocus(bRow.index, bRow, false, true)
                            }
                        }

                        // ── DIVIDER BLOCK (pure typographic ornament, zero 1px hairline) ──
                        Item {
                            visible: bRow.kind === "divider"
                            anchors { fill: parent; leftMargin: 24; rightMargin: 24 }
                            Rectangle {
                                anchors.centerIn: parent
                                width: 48
                                height: 3
                                radius: 1.5
                                color: S.DS.washActive
                            }
                        }

                        // ── STRUCTURED KEY-VALUE FIELD BLOCK (`**Venue:** North Hall`) ──
                        RowLayout {
                            id: fieldRow
                            visible: bRow.kind === "field"
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 24; rightMargin: 24 }
                            spacing: 12

                            TextInput {
                                id: fldLabelIn
                                Layout.preferredWidth: editor.fieldLabelColWidth
                                clip: true
                                Component.onCompleted: text = bRow.label
                                color: S.DS.inkSec
                                renderType: Text.NativeRendering
                                selectionColor: editor.accentSelection
                                selectedTextColor: S.DS.inkMain
                                font.family: S.DS.fontMain
                                font.pixelSize: 14
                                font.weight: Font.Medium
                                selectByMouse: true
                                onActiveFocusChanged: if (activeFocus) { editor.focusedUid = bRow.uid; editor.selectBlockLocus(bRow.index, bRow, false, false); } else if (editor.focusedUid === bRow.uid) editor.focusedUid = -1
                                onTextEdited: editor.updateFieldLabel(bRow.index, text)
                                Keys.onReturnPressed: fldValIn.forceActiveFocus()
                                Keys.onEnterPressed: fldValIn.forceActiveFocus()
                                Keys.onTabPressed: fldValIn.forceActiveFocus()
                                Keys.onPressed: event => {
                                    if (editor._handleCtrlZ(fldLabelIn, event)) return;
                                    if (editor._handleCtrlRedo(fldLabelIn, event)) return;
                                    if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_S) {
                                        editor.saveRequested();
                                        event.accepted = true;
                                    } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_K) {
                                        editor.selectBlockLocus(bRow.index, bRow, true, true);
                                        event.accepted = true;
                                    } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_F) {
                                        editor.activeTool = "find";
                                        docFindField.focusField();
                                        event.accepted = true;
                                    }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: Math.max(28, fldValIn.implicitHeight + 6)
                                radius: S.DS.rControl
                                color: fldValIn.activeFocus ? S.DS.washWell : (rowHover.hovered ? S.DS.washTray : "transparent")
                                Behavior on color { ColorAnimation { duration: S.DS.dur(90) } }

                                TextInput {
                                    id: fldValIn
                                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: fldValIn.activeFocus || rowHover.hovered ? 8 : 0; rightMargin: 8 }
                                    Component.onCompleted: {
                                        text = bRow.text;
                                        if (editor.pendingFocusUid === bRow.uid && bRow.kind === "field") {
                                            editor.pendingFocusUid = -1;
                                            forceActiveFocus();
                                            cursorPosition = text.length;
                                        }
                                    }
                                    color: S.DS.inkMain
                                    renderType: Text.NativeRendering
                                    selectionColor: editor.accentSelection
                                    selectedTextColor: S.DS.inkMain
                                    font.family: S.DS.fontMain
                                    font.pixelSize: 14
                                    selectByMouse: true
                                    onActiveFocusChanged: if (activeFocus) { editor.focusedUid = bRow.uid; editor.selectBlockLocus(bRow.index, bRow, false, false); } else if (editor.focusedUid === bRow.uid) editor.focusedUid = -1
                                    onTextEdited: editor.updateBlockText(bRow.index, text, cursorPosition)
                                    Keys.onReturnPressed: editor.handleReturnOnBlock(bRow.index)
                                    Keys.onEnterPressed: editor.handleReturnOnBlock(bRow.index)
                                    Keys.onUpPressed: editor.focusNeighbor(bRow.index, -1)
                                    Keys.onDownPressed: editor.focusNeighbor(bRow.index, 1)
                                    Keys.onPressed: event => {
                                        if (editor._handleCtrlZ(fldValIn, event))
                                            return;
                                        if (editor._handleCtrlRedo(fldValIn, event))
                                            return;
                                        if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_S) {
                                            editor.saveRequested();
                                            event.accepted = true;
                                        } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_K) {
                                            editor.selectBlockLocus(bRow.index, bRow, true, true);
                                            event.accepted = true;
                                        } else if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_F) {
                                            editor.activeTool = "find";
                                            docFindField.focusField();
                                            event.accepted = true;
                                        }
                                    }
                                    Connections {
                                        target: editor
                                        function onPendingFocusUidChanged() {
                                            if (editor.pendingFocusUid === bRow.uid && bRow.kind === "field") {
                                                editor.pendingFocusUid = -1;
                                                fldValIn.forceActiveFocus();
                                                fldValIn.cursorPosition = fldValIn.text.length;
                                            }
                                        }
                                    }
                                }

                                S.TText {
                                    visible: fldValIn.text.length === 0
                                    anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                                    text: editor.fieldPlaceholder(bRow.label)
                                    role: "row"
                                    size: 14
                                    ink: "meta"
                                }
                            }
                        }

                        // ── CODE FENCE BLOCK ──
                        Rectangle {
                            id: codeWrap
                            visible: bRow.kind === "code"
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 22; rightMargin: 22 }
                            implicitHeight: codeCol.implicitHeight + 18
                            radius: S.DS.rCard
                            color: S.DS.washWell

                            ColumnLayout {
                                id: codeCol
                                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 12 }
                                spacing: 4

                                RowLayout {
                                    Layout.fillWidth: true
                                    S.TText {
                                        text: bRow.label.length > 0 ? bRow.label : "code"
                                        role: "mono"
                                        size: 13
                                        ink: "meta"
                                    }
                                    Item { Layout.fillWidth: true }
                                    S.TButton {
                                        compact: true
                                        variant: "word"
                                        text: "Copy"
                                        onClicked: {
                                            Quickshell.clipboardText = codeEdit.text;
                                            editor.statusNotice("Copied code block");
                                        }
                                    }
                                }

                                TextEdit {
                                    id: codeEdit
                                    Layout.fillWidth: true
                                    Component.onCompleted: {
                                        text = bRow.text;
                                        if (editor.pendingFocusUid === bRow.uid && bRow.kind === "code") {
                                            const edge = editor.pendingFocusEdge;
                                            editor.pendingFocusUid = -1;
                                            editor.pendingFocusEdge = "end";
                                            editor.pendingFocusOffset = -1;
                                            forceActiveFocus();
                                            cursorPosition = edge === "start" ? 0 : text.length;
                                        }
                                    }
                                    color: S.DS.inkMain
                                    renderType: Text.NativeRendering
                                    selectionColor: editor.accentSelection
                                    selectedTextColor: S.DS.inkMain
                                    font.family: S.DS.fontCode
                                    font.pixelSize: Math.max(13, Math.round(13 * S.DS.fontScale))
                                    wrapMode: TextEdit.Wrap
                                    selectByMouse: true
                                    onActiveFocusChanged: if (activeFocus) { editor.focusedUid = bRow.uid; editor.selectBlockLocus(bRow.index, bRow, false, false); } else if (editor.focusedUid === bRow.uid) editor.focusedUid = -1
                                    onTextChanged: if (activeFocus) editor.updateBlockText(bRow.index, text)
                                    Keys.onPressed: event => {
                                        if (editor._handleCtrlZ(codeEdit, event))
                                            return;
                                        if (editor._handleCtrlRedo(codeEdit, event))
                                            return;
                                        if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_S) {
                                            editor.saveRequested();
                                            event.accepted = true;
                                            return;
                                        }
                                        if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_K) {
                                            editor.selectBlockLocus(bRow.index, bRow, true, true);
                                            event.accepted = true;
                                            return;
                                        }
                                        if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_F) {
                                            editor.activeTool = "find";
                                            docFindField.focusField();
                                            event.accepted = true;
                                            return;
                                        }
                                    }
                                    Connections {
                                        target: editor
                                        function onPendingFocusUidChanged() {
                                            if (editor.pendingFocusUid === bRow.uid && bRow.kind === "code") {
                                                const edge = editor.pendingFocusEdge;
                                                editor.pendingFocusUid = -1;
                                                editor.pendingFocusEdge = "end";
                                                editor.pendingFocusOffset = -1;
                                                codeEdit.forceActiveFocus();
                                                codeEdit.cursorPosition = edge === "start" ? 0 : codeEdit.text.length;
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // ── GFM PIPE TABLE BLOCK (preserved intact across round-trip edits) ──
                        Rectangle {
                            id: tableWrap
                            visible: bRow.kind === "table"
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 22; rightMargin: 22 }
                            implicitHeight: tableCol.implicitHeight + 18
                            radius: S.DS.rCard
                            color: S.DS.washTray

                            ColumnLayout {
                                id: tableCol
                                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 12 }
                                spacing: 4

                                RowLayout {
                                    Layout.fillWidth: true
                                    S.TText {
                                        text: "Table"
                                        role: "meta"
                                        size: 13
                                        ink: "meta"
                                    }
                                    Item { Layout.fillWidth: true }
                                    S.TButton {
                                        compact: true
                                        variant: "word"
                                        text: "Copy"
                                        onClicked: {
                                            Quickshell.clipboardText = tableEdit.text;
                                            editor.statusNotice("Copied table");
                                        }
                                    }
                                }

                                Item {
                                    Layout.fillWidth: true
                                    implicitHeight: tableFlick.implicitHeight
                                    Layout.preferredHeight: implicitHeight

                                    Flickable {
                                        id: tableFlick
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        implicitHeight: Math.max(44, Math.ceil(tableEdit.contentHeight) + (contentWidth > width ? 12 : 6))
                                        height: implicitHeight
                                        contentWidth: Math.max(width, Math.ceil(tableEdit.contentWidth) + 8)
                                        contentHeight: Math.max(44, Math.ceil(tableEdit.contentHeight) + 6)
                                        flickableDirection: Flickable.HorizontalFlick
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

                                        TextEdit {
                                            id: tableEdit
                                            width: Math.max(tableFlick.width, Math.ceil(implicitWidth) + 8)
                                            Component.onCompleted: {
                                                text = bRow.text;
                                                if (editor.pendingFocusUid === bRow.uid && bRow.kind === "table") {
                                                    const edge = editor.pendingFocusEdge;
                                                    editor.pendingFocusUid = -1;
                                                    editor.pendingFocusEdge = "end";
                                                    editor.pendingFocusOffset = -1;
                                                    forceActiveFocus();
                                                    cursorPosition = edge === "start" ? 0 : text.length;
                                                }
                                            }
                                            color: S.DS.inkMain
                                            renderType: Text.NativeRendering
                                            selectionColor: editor.accentSelection
                                            selectedTextColor: S.DS.inkMain
                                            font.family: S.DS.fontCode
                                            font.pixelSize: Math.max(13, Math.round(13 * S.DS.fontScale))
                                            wrapMode: TextEdit.NoWrap
                                            selectByMouse: true
                                            onActiveFocusChanged: if (activeFocus) { editor.focusedUid = bRow.uid; editor.selectBlockLocus(bRow.index, bRow, false, false); } else if (editor.focusedUid === bRow.uid) editor.focusedUid = -1
                                            onTextChanged: if (activeFocus) editor.updateBlockText(bRow.index, text)
                                            Keys.onPressed: event => {
                                                if (editor._handleCtrlZ(tableEdit, event))
                                                    return;
                                                if (editor._handleCtrlRedo(tableEdit, event))
                                                    return;
                                                if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_S) {
                                                    editor.saveRequested();
                                                    event.accepted = true;
                                                    return;
                                                }
                                                if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_K) {
                                                    editor.selectBlockLocus(bRow.index, bRow, true, true);
                                                    event.accepted = true;
                                                    return;
                                                }
                                                if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_F) {
                                                    editor.activeTool = "find";
                                                    docFindField.focusField();
                                                    event.accepted = true;
                                                    return;
                                                }
                                            }
                                            Connections {
                                                target: editor
                                                function onPendingFocusUidChanged() {
                                                    if (editor.pendingFocusUid === bRow.uid && bRow.kind === "table") {
                                                        const edge = editor.pendingFocusEdge;
                                                        editor.pendingFocusUid = -1;
                                                        editor.pendingFocusEdge = "end";
                                                        editor.pendingFocusOffset = -1;
                                                        tableEdit.forceActiveFocus();
                                                        tableEdit.cursorPosition = edge === "start" ? 0 : tableEdit.text.length;
                                                    }
                                                }
                                            }

                                            MouseArea {
                                                anchors.fill: parent
                                                acceptedButtons: Qt.NoButton
                                                hoverEnabled: true
                                                cursorShape: Qt.IBeamCursor
                                            }
                                        }
                                    }

                                    Rectangle {
                                        visible: tableFlick.contentWidth > tableFlick.width + 2 && tableFlick.contentX > 2
                                        anchors.left: parent.left
                                        anchors.top: parent.top
                                        anchors.bottom: parent.bottom
                                        width: 24
                                        z: 3
                                        gradient: Gradient {
                                            orientation: Gradient.Horizontal
                                            GradientStop { position: 0.0; color: S.DS.washWell }
                                            GradientStop { position: 1.0; color: "transparent" }
                                        }
                                    }

                                    Rectangle {
                                        visible: tableFlick.contentWidth > tableFlick.width + 2 && (tableFlick.contentX + tableFlick.width) < (tableFlick.contentWidth - 2)
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.bottom: parent.bottom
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

                        // ── HEADING / CHECKLIST / BULLET / NUMBERED / QUOTE / PARAGRAPH BLOCK ──
                        ColumnLayout {
                            id: bodyCol
                            visible: bRow.kind !== "divider" && bRow.kind !== "field" && bRow.kind !== "code" && bRow.kind !== "table"
                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 24; rightMargin: 24 }
                            spacing: 4

                            // Struck-through prior text when Mineral Inline Diff is active
                            S.TText {
                                visible: bRow.diffActive && bRow.prevText.length > 0
                                Layout.fillWidth: true
                                text: bRow.prevText
                                role: "meta"
                                size: 13
                                ink: "meta"
                                font.strikeout: true
                                wrapMode: Text.Wrap
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.leftMargin: (bRow.kind === "check" || bRow.kind === "bullet" || bRow.kind === "numbered") ? Math.min(48, Math.floor(bRow.indent / 2) * 16) : 0
                                spacing: bRow.kind === "check" ? 10 : (bRow.kind === "bullet" || bRow.kind === "numbered" || bRow.kind === "quote" ? 10 : 0)

                                // Interactive tactile Stratum checkbox (scale 0.95 on press!)
                                Item {
                                    visible: bRow.kind === "check"
                                    Layout.preferredWidth: 19
                                    Layout.preferredHeight: 19
                                    Layout.alignment: Qt.AlignTop
                                    Layout.topMargin: 4
                                    scale: chkMa.pressed ? 0.95 : 1.0
                                    Behavior on scale {
                                        NumberAnimation {
                                            duration: chkMa.pressed ? 0 : S.DS.dur(100)
                                            easing.type: Easing.BezierSpline
                                            easing.bezierCurve: S.DS.easeArrive
                                        }
                                    }

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: 5
                                        color: bRow.checked ? S.DS.accent : (chkMa.containsMouse ? S.DS.washHover : S.DS.washSubtle)
                                        Behavior on color { ColorAnimation { duration: S.DS.dur(110) } }
                                    }

                                    S.TGlyph {
                                        visible: bRow.checked
                                        anchors.centerIn: parent
                                        text: "check"
                                        size: 14
                                        ink: "onAccent"
                                    }

                                    MouseArea {
                                        id: chkMa
                                        anchors { fill: parent; margins: -5 }
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onPressed: S.DS.markPointer()
                                        onClicked: editor.toggleCheckAt(bRow.index)
                                    }
                                }

                                // Clean typographic bullet dot
                                Item {
                                    visible: bRow.kind === "bullet"
                                    Layout.preferredWidth: 14
                                    Layout.preferredHeight: 20
                                    Layout.alignment: Qt.AlignTop
                                    Layout.topMargin: 4
                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: 5
                                        height: 5
                                        radius: 2.5
                                        color: S.DS.inkMeta
                                    }
                                }

                                // Tabular numbered marker
                                S.TText {
                                    visible: bRow.kind === "numbered"
                                    Layout.alignment: Qt.AlignTop
                                    Layout.topMargin: 3
                                    text: `${bRow.num}.`
                                    role: "row"
                                    size: 14
                                    tabular: true
                                    ink: "meta"
                                }

                                // Soft tonal quote rule
                                Rectangle {
                                    visible: bRow.kind === "quote"
                                    Layout.preferredWidth: 2
                                    Layout.fillHeight: true
                                    Layout.topMargin: 3
                                    Layout.bottomMargin: 3
                                    radius: 1
                                    color: S.DS.washActive
                                }

                                // Directly editable rich block text
                                Item {
                                    Layout.fillWidth: true
                                    implicitHeight: Math.max(
                                        bRow.kind === "h1" ? 34 : 26,
                                        blkEdit.implicitHeight + (bRow.kind === "h1" ? 8 : 6)
                                    )

                                    TextEdit {
                                        id: blkEdit
                                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                                        Component.onCompleted: {
                                            text = bRow.text;
                                            if (editor.pendingFocusUid === bRow.uid && bRow.kind !== "field" && bRow.kind !== "divider" && bRow.kind !== "code" && bRow.kind !== "table") {
                                                const off = editor.pendingFocusOffset;
                                                const edge = editor.pendingFocusEdge;
                                                editor.pendingFocusUid = -1;
                                                editor.pendingFocusEdge = "end";
                                                editor.pendingFocusOffset = -1;
                                                forceActiveFocus();
                                                cursorPosition = off >= 0 ? Math.min(text.length, off) : (edge === "start" ? 0 : text.length);
                                            }
                                        }
                                        wrapMode: TextEdit.Wrap
                                        selectByMouse: true
                                        renderType: Text.NativeRendering
                                        color: bRow.kind === "check" && bRow.checked
                                            ? S.DS.inkMeta
                                            : (bRow.kind === "quote" ? S.DS.inkSec : S.DS.inkMain)
                                        selectionColor: editor.accentSelection
                                        selectedTextColor: S.DS.inkMain
                                        font.family: (bRow.kind === "h1" || bRow.kind === "h2") ? S.DS.fontDisplay : S.DS.fontMain
                                        font.pixelSize: bRow.kind === "h1" ? 22
                                            : bRow.kind === "h2" ? 17
                                            : bRow.kind === "h3" ? 15
                                            : 14
                                        font.weight: bRow.kind === "h1" || bRow.kind === "h2" ? Font.DemiBold
                                            : bRow.kind === "h3" ? Font.Medium
                                            : Font.Normal
                                        font.strikeout: bRow.kind === "check" && bRow.checked

                                        onActiveFocusChanged: {
                                            if (activeFocus) {
                                                editor.focusedUid = bRow.uid;
                                                editor.selectBlockLocus(bRow.index, bRow, false, false);
                                            } else if (editor.focusedUid === bRow.uid) {
                                                editor.focusedUid = -1;
                                            }
                                        }
                                        onSelectedTextChanged: {
                                            if (activeFocus && selectedText.trim().length > 0) {
                                                editor.selectBlockLocus(bRow.index, bRow, false, false);
                                            }
                                        }
                                        onTextChanged: {
                                            if (activeFocus) editor.updateBlockText(bRow.index, text, cursorPosition);
                                        }
                                        Keys.onReturnPressed: event => {
                                            if (event.modifiers & Qt.ShiftModifier) {
                                                event.accepted = false;
                                                return;
                                            }
                                            editor.handleReturnOnBlock(bRow.index, cursorPosition);
                                            event.accepted = true;
                                        }
                                        Keys.onEnterPressed: event => {
                                            if (event.modifiers & Qt.ShiftModifier) {
                                                event.accepted = false;
                                                return;
                                            }
                                            editor.handleReturnOnBlock(bRow.index, cursorPosition);
                                            event.accepted = true;
                                        }
                                        Keys.onPressed: event => {
                                            if (editor._handleCtrlZ(blkEdit, event))
                                                return;
                                            if (editor._handleCtrlRedo(blkEdit, event))
                                                return;
                                            if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_S) {
                                                editor.saveRequested();
                                                event.accepted = true;
                                                return;
                                            }
                                            if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_K) {
                                                editor.selectBlockLocus(bRow.index, bRow, true, true);
                                                event.accepted = true;
                                                return;
                                            }
                                            if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_F) {
                                                editor.activeTool = "find";
                                                docFindField.focusField();
                                                event.accepted = true;
                                                return;
                                            }
                                            if (bRow.diffActive && event.key === Qt.Key_Tab) {
                                                editor.keepBlockDiff(bRow.uid);
                                                event.accepted = true;
                                                return;
                                            }
                                            if (bRow.diffActive && event.key === Qt.Key_Escape) {
                                                editor.revertBlockDiff(bRow.uid);
                                                event.accepted = true;
                                                return;
                                            }
                                            if (event.key === Qt.Key_Up) {
                                                const lineThreshold = Math.max(4, cursorRectangle.height * 0.5);
                                                if (cursorRectangle.y <= lineThreshold) {
                                                    editor.focusNeighbor(bRow.index, -1, "end");
                                                    event.accepted = true;
                                                    return;
                                                }
                                            }
                                            if (event.key === Qt.Key_Down) {
                                                const lineThreshold = Math.max(4, cursorRectangle.height * 0.5);
                                                if ((cursorRectangle.y + cursorRectangle.height) >= (contentHeight - lineThreshold)) {
                                                    editor.focusNeighbor(bRow.index, 1, "start");
                                                    event.accepted = true;
                                                    return;
                                                }
                                            }
                                            if (event.key === Qt.Key_Backspace && cursorPosition === 0 && selectionStart === selectionEnd) {
                                                editor.mergeBlockWithPrevious(bRow.index);
                                                event.accepted = true;
                                            }
                                        }

                                        Connections {
                                            target: editor
                                            function onPendingFocusUidChanged() {
                                                if (editor.pendingFocusUid === bRow.uid && bRow.kind !== "field" && bRow.kind !== "divider" && bRow.kind !== "code" && bRow.kind !== "table") {
                                                    const off = editor.pendingFocusOffset;
                                                    const edge = editor.pendingFocusEdge;
                                                    editor.pendingFocusUid = -1;
                                                    editor.pendingFocusEdge = "end";
                                                    editor.pendingFocusOffset = -1;
                                                    blkEdit.forceActiveFocus();
                                                    blkEdit.cursorPosition = off >= 0 ? Math.min(blkEdit.text.length, off) : (edge === "start" ? 0 : blkEdit.text.length);
                                                }
                                            }
                                            function onSlashTextCleared(targetUid) {
                                                if (targetUid === bRow.uid && blkEdit.text === "/") {
                                                    blkEdit.text = "";
                                                    blkEdit.cursorPosition = 0;
                                                }
                                            }
                                            function onPrefixStripped(targetUid, strippedText, nextCursorPos) {
                                                if (targetUid === bRow.uid) {
                                                    if (blkEdit.text !== strippedText)
                                                        blkEdit.text = strippedText;
                                                    blkEdit.cursorPosition = Math.max(0, Math.min(blkEdit.text.length, Number(nextCursorPos || 0)));
                                                }
                                            }
                                        }
                                    }

                                    S.TText {
                                        visible: blkEdit.text.length === 0
                                        anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                                        text: bRow.kind === "h1" ? "Document title"
                                            : bRow.kind === "h2" ? "Section heading"
                                            : bRow.kind === "check" ? "Checklist item…"
                                            : bRow.kind === "bullet" ? "List item…"
                                            : bRow.kind === "quote" ? "Note…"
                                            : (bRow.index === 0 ? "Start writing, or type / to add…" : "Write something, or type / to add…")
                                        role: "row"
                                        size: bRow.kind === "h1" ? 20 : (bRow.kind === "h2" ? 16 : 14)
                                        ink: "meta"
                                    }
                                }

                                // Clean 2-item inline checklist status beside the checklist heading (no 3-item crowding)
                                RowLayout {
                                    visible: !!bRow.h2Stat && !(rowHover.hovered || delBlkMa.containsMouse)
                                    Layout.alignment: Qt.AlignVCenter
                                    spacing: 10

                                    S.TText {
                                        text: bRow.h2Stat
                                            ? (bRow.h2Stat.done === bRow.h2Stat.total
                                                ? `All ${bRow.h2Stat.total} done`
                                                : `${bRow.h2Stat.done} of ${bRow.h2Stat.total} done`)
                                            : ""
                                        role: "meta"
                                        size: 13
                                        tabular: true
                                        ink: (bRow.h2Stat && bRow.h2Stat.done === bRow.h2Stat.total) ? "accent" : "meta"
                                    }

                                    S.TButton {
                                        visible: editor.doneChecks > 0
                                        compact: true
                                        variant: editor.hideDone ? "primary" : "subtle"
                                        text: editor.hideDone ? "Show done" : "Hide done"
                                        onClicked: editor.hideDone = !editor.hideDone
                                    }
                                }

                                // Quiet "Edited by you" tag for human-locked blocks
                                S.TText {
                                    visible: bRow.editedByYou && !bRow.diffActive && !bRow.h2Stat && !(rowHover.hovered || delBlkMa.containsMouse)
                                    Layout.alignment: Qt.AlignVCenter
                                    text: "Edited by you"
                                    role: "meta"
                                    size: 13
                                    ink: "meta"
                                }
                            }

                            // ── Mineral Inline Diff Bar (DynaVis Brief|Balanced|Detailed + Keep [Tab] / Put back [Esc]) ──
                            RowLayout {
                                visible: bRow.diffActive
                                Layout.fillWidth: true
                                Layout.topMargin: 4
                                spacing: 8

                                S.TSegmented {
                                    model: ["Brief", "Balanced", "Detailed"]
                                    currentIndex: bRow.dynaMode === "Brief" ? 0 : (bRow.dynaMode === "Detailed" ? 2 : 1)
                                    onActivated: idx => {
                                        const modes = ["Brief", "Balanced", "Detailed"];
                                        editor.setBlockDynaMode(bRow.uid, modes[idx]);
                                    }
                                }

                                Item { Layout.fillWidth: true }

                                S.TButton {
                                    compact: true
                                    variant: "primary"
                                    text: "Keep [Tab]"
                                    onClicked: editor.keepBlockDiff(bRow.uid)
                                }

                                S.TButton {
                                    compact: true
                                    variant: "word"
                                    text: "Put back"
                                    onClicked: editor.revertBlockDiff(bRow.uid)
                                }
                            }

                            // Clear "+ Add checklist item" trigger at the end of each checklist group
                            Item {
                                visible: bRow.isChecklistTail
                                Layout.fillWidth: true
                                Layout.leftMargin: 28
                                implicitHeight: 28

                                S.TText {
                                    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                                    text: "+ Add checklist item"
                                    role: "meta"
                                    size: 13
                                    ink: addItemMa.containsMouse ? "main" : "meta"
                                }
                                MouseArea {
                                    id: addItemMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onPressed: S.DS.markPointer()
                                    onClicked: editor.insertBlockAt(bRow.index + 1, "check", "", "")
                                }
                            }
                        }

                        // Subtle hover-only remove block button on far right
                        Item {
                            visible: (rowHover.hovered || delBlkMa.containsMouse) && blockModel.count > 1 && !bRow.diffActive
                            anchors { right: parent.right; rightMargin: 16; top: parent.top; topMargin: 4 }
                            width: 22
                            height: 22
                            S.TGlyph {
                                anchors.centerIn: parent
                                text: "close"
                                size: 14
                                ink: delBlkMa.containsMouse ? "risk" : "meta"
                            }
                            MouseArea {
                                id: delBlkMa
                                anchors { fill: parent; margins: -3 }
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onPressed: S.DS.markPointer()
                                onClicked: editor.removeBlockAt(bRow.index)
                            }
                        }
                    }
                }

                // Single quiet "+ Add section" affordance flush with the 24px content margin (16 + 8px TButton padL = 24px)
                RowLayout {
                    Layout.leftMargin: 16
                    Layout.rightMargin: 22
                    Layout.topMargin: 10
                    spacing: 4

                    S.TButton {
                        compact: true
                        variant: editor.addBarExpanded ? "subtle" : "word"
                        icon: editor.addBarExpanded ? "close" : "add"
                        text: editor.addBarExpanded ? "Close" : "Add section"
                        onClicked: editor.addBarExpanded = !editor.addBarExpanded
                    }

                    Repeater {
                        model: editor.addBarExpanded ? [
                            { kind: "check", label: "Checklist" },
                            { kind: "h2", label: "Heading" },
                            { kind: "field", label: "Detail" },
                            { kind: "bullet", label: "Bullet" },
                            { kind: "quote", label: "Note" }
                        ] : []
                        delegate: S.TButton {
                            required property var modelData
                            compact: true
                            variant: "word"
                            text: modelData.label
                            onClicked: {
                                if (modelData.kind === "field")
                                    editor.insertBlockAt(blockModel.count, "field", "", "Detail");
                                else
                                    editor.insertBlockAt(blockModel.count, modelData.kind, "", "");
                                editor.addBarExpanded = false;
                            }
                        }
                    }

                    Item { Layout.fillWidth: true }
                }
            }
        }
    }
}
