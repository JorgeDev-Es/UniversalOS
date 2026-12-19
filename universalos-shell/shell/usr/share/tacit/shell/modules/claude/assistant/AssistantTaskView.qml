import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S
import ".."

/**
 * Stratum Arena Task Detail & Live Conversation view inside Praxis Assistant:
 * - Zero 1px hairlines, zero raw Text/MaterialSymbol/StyledText, zero thick risk pills.
 * - Compact 2-line scoped steer bubbles (with LocusChip) + 1-line delta receipts (Show · Put back).
 * - Live streaming Markdown, expandable steps tray, helper agent progress, recovery & changed files.
 * - Preserves Wave 0 QuestionCard + OutboxCard task-scoped approvals.
 */
ColumnLayout {
    id: detail

    property var model: null
    property var task: null
    property string backLabel: "Desk"
    property bool showHeader: false

    signal backRequested()
    signal openInProjects(string sessionId)
    signal routineRequested(var task)
    signal automationRequested(var task)

    function whenLabel(ts) {
        const ms = (ts > 0 && ts < 1e12) ? ts * 1000 : (ts || 0);
        if (!ms) return "";
        const d = new Date(ms);
        const now = new Date();
        const sameDay = d.getFullYear() === now.getFullYear() && d.getMonth() === now.getMonth() && d.getDate() === now.getDate();
        if (sameDay) return Qt.formatDateTime(d, "HH:mm");
        return Qt.formatDateTime(d, "MMM d, HH:mm");
    }

    readonly property string sid: detail.model && detail.task ? detail.model.sessionIdOf(detail.task) : ""
    readonly property bool isWorking: detail.task?.state === "working" || detail.task?.state === "needs_you"
    readonly property bool isFailed: detail.task?.state === "failed"
    readonly property var changedFiles: {
        const raw = detail.task?.files_changed;
        const n = raw ? (raw.length ?? 0) : 0;
        const out = [];
        for (let i = 0; i < n; i++) out.push(String(raw[i] ?? ""));
        return out.filter(Boolean);
    }
    readonly property int changedTotal: Math.max(detail.changedFiles.length, Number(detail.task?.files_total ?? 0))
    readonly property var taskNeeds: {
        const tid = detail.task?.id ?? "";
        if (!tid.length) return [];
        return (detail.model?.needsYouItems ?? []).filter(x => (x.task_id ?? "") === tid || (detail.sid.length > 0 && (x.sessionId ?? "") === detail.sid));
    }
    readonly property var shownItems: {
        const items = detail.model?.threadItems ?? [];
        if (items.length > 0) return items;
        const out = [];
        const p = String(detail.task?.prompt ?? "").trim();
        if (p.length > 0) out.push({ role: "user", text: p });
        const body = String(detail.task?.detail || detail.task?.outcome || "").trim();
        if (body.length > 0) out.push({ role: "assistant", text: body });
        return out;
    }
    readonly property var taskAgents: detail.model?.openTaskAgents ?? []
    readonly property int workingAgentsCount: (detail.taskAgents ?? []).filter(a => a && a.state === "working").length
    readonly property var liveSteps: (detail.model?.activeWatchId ?? "") === detail.sid ? (detail.model?.liveSteps ?? []) : []
    readonly property var taskReceipts: {
        const tid = String(detail.task?.id ?? "");
        const all = detail.model?.turnReceipts ?? [];
        if (!tid.length) return all.slice(-6);
        return all.filter(r => r && (!r.taskId || r.taskId === tid)).slice(-6);
    }

    function durationLabel(startMs, endMs, isRunning) {
        if (!startMs || startMs <= 0) return isRunning ? "Working" : "Done";
        const end = isRunning ? (detail.model?.clock || Date.now()) : (endMs > 0 ? endMs : startMs);
        const s = Math.max(0, Math.round((end - startMs) / 1000));
        if (s < 1) return isRunning ? "Just started" : "<1s";
        if (s < 60) return `${s}s`;
        const m = Math.floor(s / 60);
        return `${m}m ${s % 60}s`;
    }

    function agentLabel(id) {
        return ({ claude: "Claude Code", codex: "Codex", antigravity: "Antigravity", opencode: "OpenCode", pi: "Pi" })[id] ?? (id || "Claude Code");
    }

    function fileGlyphOf(path) {
        const p = String(path ?? "").toLowerCase();
        if (/\.pdf$/.test(p)) return "picture_as_pdf";
        if (/\.(png|jpg|jpeg|webp|gif|svg|bmp|heic|avif)$/.test(p)) return "image";
        if (/\.(csv|tsv|xlsx?)$/.test(p)) return "table_chart";
        if (/\.(tar\.gz|tgz|tar\.xz|tar\.bz2|zip|tar|gz|xz|7z|rar|iso|deb|rpm|appimage)$/.test(p)) return "inventory_2";
        if (/\.(mp4|mov|mkv|webm|avi)$/.test(p)) return "movie";
        if (/\.(mp3|wav|flac|ogg|m4a)$/.test(p)) return "audio_file";
        return "description";
    }

    function locusGlyphOf(kind) {
        if (kind === "web") return "public";
        if (kind === "table") return "table_chart";
        if (kind === "image" || kind === "pdf") return "image";
        if (kind === "files") return "folder";
        return "target";
    }

    property bool allFilesOpen: false
    onTaskChanged: detail.allFilesOpen = false

    spacing: 0

    // Optional standalone header (hidden when embedded under AssistantView's single-tier 52px header)
    Item {
        visible: detail.showHeader
        Layout.fillWidth: true
        implicitHeight: 52

        RowLayout {
            anchors { fill: parent; leftMargin: 24; rightMargin: 24 }
            spacing: 10

            S.TButton {
                icon: "arrow_back"
                text: detail.backLabel
                variant: "word"
                compact: true
                onClicked: detail.backRequested()
            }

            S.TText {
                Layout.fillWidth: true
                text: {
                    const t = String(detail.task?.title ?? "").trim();
                    return t.length > 0 ? (t.charAt(0).toUpperCase() + t.slice(1)) : "";
                }
                role: "section"
                size: 15
                wght: 580
                ink: "main"
                elide: Text.ElideRight
            }

            S.TButton {
                visible: detail.isWorking
                icon: "stop_circle"
                text: "Stop"
                variant: "risk"
                compact: true
                onClicked: if (detail.model && detail.task) detail.model.stopTask(detail.task)
            }

            S.TButton {
                visible: !!detail.task?.id && detail.task?.state === "done" && !detail.task?.routine
                icon: "bolt"
                text: "Save routine"
                variant: "word"
                compact: true
                onClicked: detail.automationRequested(detail.task)
            }
        }
    }

    // ── Open conversation column on Plane 0 sheet (centered 760px reading spine) ──
    ColumnLayout {
        Layout.fillWidth: true
        Layout.maximumWidth: 760
        Layout.alignment: Qt.AlignHCenter
        Layout.leftMargin: 24
        Layout.rightMargin: 24
        Layout.topMargin: 14
        Layout.bottomMargin: 16
        spacing: 16

        // Quiet single-line provenance & task actions strip
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            LiveDot {
                visible: detail.isWorking
            }

            S.TText {
                Layout.fillWidth: true
                text: {
                    const st = detail.task?.state ?? "";
                    let statusWord = "Done";
                    if (st === "working") {
                        const since = detail.task?.updated_at || detail.task?.created_at || 0;
                        const nowT = detail.model?.clock || Date.now();
                        const ageMs = since > 0 ? Math.max(0, nowT - (since < 1e12 ? since * 1000 : since)) : 0;
                        const age = (detail.model && ageMs >= 3000) ? detail.model.elapsedWords(ageMs) : "";
                        statusWord = age.length > 0 ? `Working · ${age}` : "Working";
                    } else if (st === "needs_you") statusWord = "Needs your answer";
                    else if (st === "failed") statusWord = detail.task?.reason || "Could not finish";
                    else if (st === "stopped") statusWord = "Stopped";
                    else if (st === "paused") statusWord = detail.task?.reason || "Paused";
                    else if (detail.task?.confirmed === "requested") statusWord = "Requested · not confirmed yet";
                    const place = detail.model ? detail.model.folderOrServiceOf(detail.task) : (detail.task?.service || "Home");
                    const ag = detail.agentLabel(detail.task?.agent);
                    const stamp = !detail.isWorking ? detail.whenLabel(detail.task?.updated_at || detail.task?.created_at || 0) : "";
                    return [statusWord, place, ag, stamp].filter(Boolean).join("  ·  ");
                }
                role: "meta"
                size: 13
                ink: detail.isFailed ? "risk" : "meta"
                elide: Text.ElideRight
            }

            S.TButton {
                visible: detail.isWorking
                icon: "stop_circle"
                text: "Stop"
                variant: "risk"
                compact: true
                onClicked: if (detail.model && detail.task) detail.model.stopTask(detail.task)
            }

            S.TButton {
                visible: !!detail.task?.id && !(detail.model?.panelView)
                text: "Open in Projects"
                variant: "word"
                compact: true
                muted: true
                onClicked: {
                    if (detail.model && detail.task) {
                        detail.model.moveTask(detail.task.id, "project");
                        detail.openInProjects(detail.sid);
                    }
                }
            }
        }

        // Task-scoped Needs-you attention band (Wave 0 QuestionCard + OutboxCard preserved)
        QuestionCard {
            id: taskQuestionCard
            readonly property var topNeed: detail.taskNeeds[0] ?? ({})
            visible: detail.taskNeeds.length > 0 && topNeed.isQuestion === true
            Layout.fillWidth: true
            pending: topNeed.pending ?? ({})
            agentName: detail.agentLabel(detail.task?.agent)
            onAnswered: input => {
                if (detail.model && taskQuestionCard.topNeed) detail.model.answerNeed(taskQuestionCard.topNeed, true, input);
            }
            onSkipped: {
                if (detail.model && taskQuestionCard.topNeed) detail.model.answerNeed(taskQuestionCard.topNeed, false);
            }
        }

        OutboxCard {
            id: taskOutboxCard
            property int needIdx: 0
            property bool slipOpenState: false
            property string draftEditState: ""
            readonly property int clampedIdx: detail.taskNeeds.length > 0 ? Math.max(0, Math.min(taskOutboxCard.needIdx, detail.taskNeeds.length - 1)) : 0
            readonly property var topNeed: detail.taskNeeds[taskOutboxCard.clampedIdx] ?? ({})
            readonly property string topNeedId: String(topNeed?.id ?? "")
            readonly property var driftInfo: detail.model?.driftedOutbox?.[taskOutboxCard.topNeedId] ?? null
            onTopNeedIdChanged: {
                taskOutboxCard.slipOpenState = false;
                taskOutboxCard.draftEditState = String(topNeed?.draft || topNeed?.summary || topNeed?.detail || topNeed?.body || topNeed?.title || "");
            }
            visible: detail.taskNeeds.length > 0 && !taskQuestionCard.visible
            Layout.fillWidth: true
            item: taskOutboxCard.topNeed
            stackIndex: taskOutboxCard.clampedIdx
            stackTotal: detail.taskNeeds.length
            slipOpen: taskOutboxCard.slipOpenState
            draftText: taskOutboxCard.draftEditState
            driftWarning: String(taskOutboxCard.driftInfo?.message ?? "")
            driftTargetPath: String(taskOutboxCard.driftInfo?.target_path ?? "")
            driftMissing: Boolean(taskOutboxCard.driftInfo?.missing)
            onStepRequested: delta => {
                const n = detail.taskNeeds.length;
                if (n > 1) taskOutboxCard.needIdx = Math.max(0, Math.min(n - 1, taskOutboxCard.clampedIdx + delta));
            }
            onReviewDriftTarget: path => {
                if (detail.model && path.length > 0)
                    detail.model.openPanelDocument(path, path.split("/").pop() || "Updated file", 0, false);
            }
            onToggleSlipRequested: {
                taskOutboxCard.slipOpenState = !taskOutboxCard.slipOpenState;
                if (taskOutboxCard.slipOpenState && taskOutboxCard.draftEditState.trim().length === 0) {
                    const it = taskOutboxCard.topNeed;
                    taskOutboxCard.draftEditState = String(it?.draft || it?.summary || it?.detail || it?.body || it?.title || "");
                }
            }
            onDraftEdited: txt => taskOutboxCard.draftEditState = txt
            onApproved: id => {
                const top = taskOutboxCard.topNeed;
                if (detail.model && top) detail.model.answerNeed(top, true, taskOutboxCard.draftEditState, false);
            }
            onApprovedForTask: id => {
                const top = taskOutboxCard.topNeed;
                if (detail.model && top) detail.model.answerNeed(top, true, { scope: "task" }, false);
            }
            onForceApproved: id => {
                const top = taskOutboxCard.topNeed;
                if (detail.model && top) detail.model.answerNeed(top, true, taskOutboxCard.draftEditState, true);
            }
            onDiscarded: id => {
                const top = taskOutboxCard.topNeed;
                if (detail.model && top) detail.model.answerNeed(top, false);
            }
            Connections {
                target: detail.model
                function onOutboxActionFailed(id) {
                    if (taskOutboxCard.topNeedId === id) taskOutboxCard.sent = false;
                }
            }
        }

        // Conversation thread (compact scoped steer bubbles + steps tray + bare ClaudeText)
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 14

            Repeater {
                model: detail.shownItems
                delegate: Item {
                    id: msgItem
                    required property var modelData
                    required property int index
                    readonly property string role: String(msgItem.modelData?.role ?? "assistant")
                    readonly property string locusLabel: String(msgItem.modelData?.locusLabel ?? "")
                    readonly property string locusKind: String(msgItem.modelData?.locusKind ?? "doc")
                    readonly property bool isScopedSteer: msgItem.role === "user" && msgItem.locusLabel.length > 0
                    readonly property bool isLastAssistant: msgItem.role === "assistant" && msgItem.index === (detail.shownItems.length - 1)
                    Layout.fillWidth: true
                    implicitHeight: role === "user" ? userWrap.implicitHeight
                        : role === "steps" ? stepsRow.implicitHeight
                        : astCol.implicitHeight

                    // Right-aligned tonal Stratum user bubble (or compact 2-line scoped steer bubble)
                    Item {
                        id: userWrap
                        property bool expandedSteer: false
                        visible: msgItem.role === "user"
                        width: parent.width
                        implicitHeight: bubbleBox.implicitHeight

                        Item {
                            id: bubbleBox
                            anchors.right: parent.right
                            readonly property real maxW: Math.min(parent.width * 0.86, 560)
                            implicitWidth: Math.min(maxW, Math.max(bubbleCol.implicitWidth + 24, msgItem.isScopedSteer ? 220 : 64))
                            width: implicitWidth
                            implicitHeight: bubbleCol.implicitHeight + 18

                            Rectangle {
                                anchors.fill: parent
                                radius: S.DS.rGroup
                                color: msgItem.isScopedSteer ? S.DS.washBubble : S.DS.washSubtle
                            }

                            ColumnLayout {
                                id: bubbleCol
                                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 12 }
                                spacing: 5

                                S.LocusChip {
                                    visible: msgItem.isScopedSteer
                                    glyph: detail.locusGlyphOf(msgItem.locusKind)
                                    label: msgItem.locusLabel
                                    clearable: false
                                    maxWidth: bubbleBox.maxW - 28
                                    onClicked: {
                                        if (detail.model) {
                                            detail.model.setLocus({
                                                kind: msgItem.locusKind,
                                                label: msgItem.locusLabel,
                                                path: String(msgItem.modelData?.locusPath ?? "")
                                            });
                                        }
                                    }
                                }

                                S.TText {
                                    Layout.fillWidth: true
                                    text: String(msgItem.modelData?.text ?? "")
                                    role: "row"
                                    size: 14
                                    wght: 450
                                    ink: "main"
                                    wrapMode: Text.Wrap
                                    maximumLineCount: (msgItem.isScopedSteer && !userWrap.expandedSteer) ? 2 : 999
                                    elide: Text.ElideRight
                                }
                            }

                            MouseArea {
                                visible: msgItem.isScopedSteer
                                anchors.fill: parent
                                z: -1
                                cursorShape: Qt.PointingHandCursor
                                onClicked: userWrap.expandedSteer = !userWrap.expandedSteer
                            }
                        }
                    }

                    // Expandable tonal Steps tray (zero 1px hairlines)
                    ColumnLayout {
                        id: stepsRow
                        property bool expanded: false
                        readonly property var stepParts: {
                            if (Array.isArray(msgItem.modelData?.steps) && msgItem.modelData.steps.length > 0)
                                return msgItem.modelData.steps;
                            return String(msgItem.modelData?.text ?? "").split(/\s*·\s*/).filter(Boolean);
                        }
                        readonly property int helperCount: Number(msgItem.modelData?.helperCount ?? 0)
                        readonly property string summaryLabel: {
                            if (stepsRow.helperCount > 0) {
                                const hWord = `${stepsRow.helperCount} helper agent${stepsRow.helperCount === 1 ? "" : "s"}`;
                                return stepsRow.stepParts.length > stepsRow.helperCount
                                    ? `${hWord} · ${stepsRow.stepParts.length} steps`
                                    : hWord;
                            }
                            if (stepsRow.stepParts.length === 1) return String(stepsRow.stepParts[0]);
                            return `Completed ${stepsRow.stepParts.length} steps`;
                        }
                        visible: msgItem.role === "steps" && stepParts.length > 0
                        width: parent.width
                        spacing: 4

                        Item {
                            id: stepsTrigger
                            Layout.fillWidth: true
                            implicitHeight: 32
                            activeFocusOnTab: visible
                            Accessible.role: Accessible.Button
                            Accessible.name: stepsRow.summaryLabel

                            Keys.onReturnPressed: event => { stepsRow.expanded = !stepsRow.expanded; event.accepted = true; }
                            Keys.onEnterPressed: event => { stepsRow.expanded = !stepsRow.expanded; event.accepted = true; }
                            Keys.onSpacePressed: event => { stepsRow.expanded = !stepsRow.expanded; event.accepted = true; }

                            Rectangle {
                                anchors.fill: parent
                                radius: S.DS.rControl
                                color: (stepsMa.containsMouse || stepsTrigger.activeFocus) ? S.DS.washHover : S.DS.washTray
                                opacity: (stepsMa.containsMouse || stepsTrigger.activeFocus || stepsRow.expanded) ? 1.0 : 0.72
                                Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                            }

                            S.TFocusRing {
                                shown: stepsTrigger.activeFocus
                                corner: S.DS.rControl
                            }

                            RowLayout {
                                anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                                spacing: 7

                                S.TGlyph {
                                    text: stepsRow.expanded ? "expand_more" : "chevron_right"
                                    size: 15
                                    ink: (stepsMa.containsMouse || stepsTrigger.activeFocus) ? "main" : "meta"
                                }

                                S.TText {
                                    Layout.fillWidth: true
                                    text: stepsRow.summaryLabel
                                    role: "meta"
                                    size: 13
                                    wght: 480
                                    ink: (stepsMa.containsMouse || stepsTrigger.activeFocus) ? "main" : "sec"
                                    elide: Text.ElideRight
                                }
                            }

                            MouseArea {
                                id: stepsMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onPressed: S.DS.markPointer()
                                onClicked: stepsRow.expanded = !stepsRow.expanded
                            }
                        }

                        Item {
                            visible: stepsRow.expanded && stepsRow.stepParts.length > 0
                            Layout.fillWidth: true
                            implicitHeight: stepExpCol.implicitHeight + 16

                            Rectangle {
                                anchors.fill: parent
                                radius: S.DS.rControl
                                color: S.DS.washWell
                            }

                            ColumnLayout {
                                id: stepExpCol
                                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 12; rightMargin: 12 }
                                spacing: 5

                                Repeater {
                                    model: stepsRow.stepParts
                                    delegate: S.TText {
                                        required property string modelData
                                        Layout.fillWidth: true
                                        text: modelData
                                        role: "meta"
                                        size: 13
                                        ink: "sec"
                                        wrapMode: Text.Wrap
                                    }
                                }
                            }
                        }
                    }

                    // Assistant reply: bare ClaudeText Markdown + quiet Stratum word actions
                    ColumnLayout {
                        id: astCol
                        property bool copied: false
                        property bool savedMem: false
                        visible: msgItem.role === "assistant"
                        width: parent.width
                        spacing: 10

                        Timer { id: copyReset; interval: 1800; onTriggered: astCol.copied = false }
                        Timer { id: memReset; interval: 2200; onTriggered: astCol.savedMem = false }

                        ClaudeText {
                            Layout.fillWidth: true
                            markdown: msgItem.modelData?.text ?? ""
                            compact: false
                            codeColor: S.DS.inkSec
                            font.pixelSize: 15
                        }

                        Flow {
                            visible: !detail.isWorking && (msgItem.modelData?.text ?? "").length > 0
                            Layout.fillWidth: true
                            spacing: 8

                            S.TButton {
                                visible: msgItem.isLastAssistant && (detail.model?.planMode ?? false) && detail.task?.state === "done"
                                text: "Run this plan"
                                variant: "primary"
                                compact: true
                                onClicked: if (detail.model && detail.task) detail.model.runPlanForTask(detail.task)
                            }

                            S.TButton {
                                text: astCol.copied ? "Copied" : "Copy"
                                variant: "word"
                                compact: true
                                muted: !astCol.copied
                                onClicked: {
                                    Quickshell.clipboardText = String(msgItem.modelData?.text ?? "");
                                    astCol.copied = true;
                                    copyReset.restart();
                                }
                            }

                            S.TButton {
                                visible: msgItem.isLastAssistant
                                text: astCol.savedMem ? "Saved to Memory" : "Remember preference"
                                variant: "word"
                                compact: true
                                muted: !astCol.savedMem
                                onClicked: {
                                    if (!detail.model) return;
                                    const summary = detail.model.cleanMarkdownPreview(detail.task?.outcome || msgItem.modelData?.text || "").slice(0, 140);
                                    if (summary.length > 0 && detail.model.saveMemoryFromTask(summary, detail.task?.title || "Assistant")) {
                                        astCol.savedMem = true;
                                        memReset.restart();
                                    }
                                }
                            }

                            S.TButton {
                                visible: msgItem.isLastAssistant && !!detail.task?.id && detail.task?.state === "done" && !detail.task?.routine
                                icon: "bolt"
                                text: "Turn into a routine"
                                variant: "word"
                                compact: true
                                onClicked: detail.automationRequested(detail.task)
                            }
                        }
                    }
                }
            }

            // 1-Line Delta Receipts (Show · Put back) for scoped edits, quotes, and file batches
            ColumnLayout {
                visible: detail.taskReceipts.length > 0
                Layout.fillWidth: true
                spacing: 6

                Repeater {
                    model: detail.taskReceipts
                    delegate: Item {
                        id: rcptRow
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: 34

                        Rectangle {
                            anchors.fill: parent
                            radius: S.DS.rControl
                            color: S.DS.washTray
                        }

                        RowLayout {
                            anchors { fill: parent; leftMargin: 10; rightMargin: 8 }
                            spacing: 8

                            S.TGlyph {
                                text: rcptRow.modelData.domain === "doc" ? "description"
                                    : rcptRow.modelData.domain === "table" ? "table_chart"
                                    : rcptRow.modelData.domain === "fs" ? "folder"
                                    : "check"
                                size: 15
                                ink: "agent"
                            }

                            S.TText {
                                Layout.fillWidth: true
                                text: rcptRow.modelData.detail
                                    ? `${rcptRow.modelData.label}  ·  ${rcptRow.modelData.detail}`
                                    : String(rcptRow.modelData.label ?? "")
                                role: "meta"
                                size: 13
                                wght: 480
                                ink: "sec"
                                elide: Text.ElideRight
                            }

                            S.TButton {
                                visible: !!rcptRow.modelData.panelSpec
                                text: "Show"
                                variant: "word"
                                compact: true
                                onClicked: {
                                    if (detail.model && rcptRow.modelData.panelSpec)
                                        detail.model.openPanelFromSpec(rcptRow.modelData.panelSpec, detail.sid, false);
                                }
                            }

                            S.TButton {
                                readonly property string rowUndoId: String(rcptRow.modelData?.undoId ?? "")
                                readonly property bool undoStillAvailable: rcptRow.modelData.canUndo === true
                                    && rcptRow.modelData.undone !== true
                                    && (rowUndoId.length > 0
                                        ? (detail.model ? detail.model.hasUndoEntry(rowUndoId) : false)
                                        : (detail.model?.unifiedUndoStack?.length ?? 0) > 0)
                                visible: undoStillAvailable
                                text: "Put back"
                                variant: "word"
                                compact: true
                                onClicked: {
                                    if (!detail.model) return;
                                    if (rowUndoId.length > 0) detail.model.triggerUnifiedUndoById(rowUndoId);
                                    else detail.model.triggerUnifiedUndo();
                                }
                            }
                        }
                    }
                }
            }

            // Live streaming text & tonal Stratum Live Activity tray
            ColumnLayout {
                visible: detail.isWorking || ((detail.model?.activeWatchId ?? "") === detail.sid && (detail.model?.streamText ?? "").length > 0)
                Layout.fillWidth: true
                spacing: 10

                ClaudeText {
                    visible: (detail.model?.activeWatchId ?? "") === detail.sid && (detail.model?.streamText ?? "").length > 0
                    Layout.fillWidth: true
                    markdown: detail.model?.streamText ?? ""
                    compact: false
                    codeColor: S.DS.inkSec
                    font.pixelSize: 15
                }

                Item {
                    visible: detail.isWorking
                    Layout.fillWidth: true
                    implicitHeight: liveActCol.implicitHeight + 20

                    Rectangle {
                        anchors.fill: parent
                        radius: S.DS.rGroup
                        color: S.DS.washTray
                    }

                    ColumnLayout {
                        id: liveActCol
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 14; rightMargin: 14 }
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            LiveDot {}
                            S.TText {
                                Layout.fillWidth: true
                                text: ((detail.model?.activeWatchId ?? "") === detail.sid && (detail.model?.streamStep ?? "").length > 0)
                                    ? detail.model.streamStep
                                    : (detail.model ? detail.model.liveStepOf(detail.task, detail.model.liveNow, detail.model.clock) : "Working…")
                                role: "row"
                                size: 13
                                wght: 520
                                ink: "main"
                                elide: Text.ElideRight
                            }
                            S.TText {
                                visible: detail.workingAgentsCount > 0
                                text: `${detail.workingAgentsCount} helper${detail.workingAgentsCount === 1 ? "" : "s"} working`
                                role: "meta"
                                size: 13
                                ink: "meta"
                            }
                        }

                        S.TText {
                            visible: (detail.model?.activeWatchId ?? "") === detail.sid && (detail.model?.streamThinking ?? "").length > 0
                            Layout.fillWidth: true
                            text: detail.model?.streamThinking ?? ""
                            role: "meta"
                            size: 13
                            ink: "meta"
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }

                        ColumnLayout {
                            visible: detail.liveSteps.length > 0
                            Layout.fillWidth: true
                            Layout.topMargin: 2
                            spacing: 4

                            Repeater {
                                model: detail.liveSteps.slice(-6)
                                delegate: RowLayout {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    spacing: 8

                                    S.TGlyph {
                                        text: modelData.error ? "close" : (modelData.done ? "check" : "more_horiz")
                                        size: 14
                                        ink: modelData.error ? "risk" : (modelData.done ? "meta" : "accent")
                                    }

                                    S.TText {
                                        Layout.fillWidth: true
                                        text: String(modelData.label ?? "")
                                        role: "meta"
                                        size: 13
                                        ink: modelData.done ? "sec" : "main"
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Helper Agents section (pure Stratum tonal tray)
            ColumnLayout {
                visible: detail.taskAgents.length > 0
                Layout.fillWidth: true
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    LiveDot { visible: detail.workingAgentsCount > 0 }

                    S.TText {
                        text: detail.workingAgentsCount > 0
                            ? `Helper agents · ${detail.workingAgentsCount} working`
                            : `Helper agents · ${detail.taskAgents.length} finished`
                        role: "section"
                        size: 14
                        wght: 580
                        ink: "main"
                    }

                    Item { Layout.fillWidth: true }

                    S.TText {
                        text: "Click to inspect"
                        role: "meta"
                        size: 13
                        ink: "faint"
                    }
                }

                Item {
                    Layout.fillWidth: true
                    implicitHeight: helpersListCol.implicitHeight + 10

                    Rectangle {
                        anchors.fill: parent
                        radius: S.DS.rGroup
                        color: S.DS.washTray
                    }

                    ColumnLayout {
                        id: helpersListCol
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 6; rightMargin: 6 }
                        spacing: 2

                        Repeater {
                            model: detail.taskAgents
                            delegate: Item {
                                id: helperRow
                                required property var modelData
                                property bool expanded: false
                                readonly property bool isWork: modelData?.state === "working"
                                readonly property bool isFail: modelData?.state === "failed"
                                readonly property string fullOut: String(modelData?.output ?? "").trim()
                                readonly property string previewTxt: isWork
                                    ? (String(modelData?.step ?? "").trim() || "Working on its part…")
                                    : (String(modelData?.outcome ?? "").trim() || (isFail ? "Could not finish" : "Finished"))
                                Layout.fillWidth: true
                                implicitHeight: helperInner.implicitHeight + 14

                                Rectangle {
                                    anchors.fill: parent
                                    radius: S.DS.rControl
                                    color: S.DS.washHover
                                    opacity: helperMa.containsMouse && helperRow.fullOut.length > 0 ? 0.9 : 0.0
                                    visible: opacity > 0.005
                                    Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                                }

                                ColumnLayout {
                                    id: helperInner
                                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 8; rightMargin: 8 }
                                    spacing: 4

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8

                                        Item {
                                            Layout.preferredWidth: 16
                                            Layout.preferredHeight: 16
                                            LiveDot { anchors.centerIn: parent; visible: helperRow.isWork }
                                            S.TGlyph {
                                                anchors.centerIn: parent
                                                visible: !helperRow.isWork
                                                text: helperRow.isFail ? "close" : "check"
                                                size: 14
                                                ink: helperRow.isFail ? "risk" : "success"
                                            }
                                        }

                                        S.TText {
                                            Layout.fillWidth: true
                                            text: String(helperRow.modelData?.name ?? "Helper agent")
                                            role: "row"
                                            size: 13
                                            wght: 520
                                            ink: "main"
                                            elide: Text.ElideRight
                                        }

                                        S.TText {
                                            text: detail.durationLabel(helperRow.modelData?.started ?? 0, helperRow.modelData?.ended ?? 0, helperRow.isWork)
                                            role: "meta"
                                            size: 13
                                            tabular: true
                                            ink: "meta"
                                        }
                                    }

                                    S.TText {
                                        visible: !helperRow.expanded && helperRow.previewTxt.length > 0
                                        Layout.fillWidth: true
                                        Layout.leftMargin: 24
                                        text: helperRow.previewTxt
                                        role: "meta"
                                        size: 13
                                        ink: "sec"
                                        wrapMode: Text.Wrap
                                        maximumLineCount: 2
                                        elide: Text.ElideRight
                                    }

                                    Item {
                                        visible: helperRow.expanded && helperRow.fullOut.length > 0
                                        Layout.fillWidth: true
                                        Layout.leftMargin: 24
                                        Layout.topMargin: 4
                                        implicitHeight: helperOutMd.implicitHeight + 16

                                        Rectangle {
                                            anchors.fill: parent
                                            radius: S.DS.rControl
                                            color: S.DS.washWell
                                        }

                                        ClaudeText {
                                            id: helperOutMd
                                            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 10; rightMargin: 10 }
                                            markdown: helperRow.fullOut
                                            compact: true
                                            codeColor: S.DS.inkSec
                                            font.pixelSize: 13
                                        }
                                    }
                                }

                                MouseArea {
                                    id: helperMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: helperRow.fullOut.length > 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
                                    onClicked: if (helperRow.fullOut.length > 0) helperRow.expanded = !helperRow.expanded
                                }
                            }
                        }
                    }
                }
            }
        }

        // Recovery tray when failed / paused / stopped
        Item {
            readonly property bool canRecover: detail.task?.state === "failed" || detail.task?.state === "paused" || detail.task?.state === "stopped"
            visible: canRecover && !!detail.task?.id
            Layout.fillWidth: true
            implicitHeight: recRow.implicitHeight + 20

            Rectangle {
                anchors.fill: parent
                radius: S.DS.rGroup
                color: S.DS.washTray
            }

            RowLayout {
                id: recRow
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 14; rightMargin: 12 }
                spacing: 10

                S.TText {
                    Layout.fillWidth: true
                    text: detail.task?.state === "paused"
                        ? (detail.task?.reason || "Paused before finishing.")
                        : detail.task?.state === "failed"
                            ? (detail.task?.reason || "Stopped before finishing. Nothing was changed.")
                            : "Stopped before finishing."
                    role: "row"
                    size: 13
                    ink: detail.isFailed ? "risk" : "sec"
                    wrapMode: Text.Wrap
                }

                S.TButton {
                    readonly property string nextAgName: (detail.model && typeof detail.model.nextReadyAgentName === "function") ? detail.model.nextReadyAgentName(detail.task?.agent) : ""
                    visible: nextAgName.length > 0
                    text: `Continue with ${nextAgName}`
                    variant: "subtle"
                    compact: true
                    onClicked: if (detail.model && detail.task) detail.model.switchAgentForTask(detail.task)
                }

                S.TButton {
                    text: "Try again"
                    variant: "primary"
                    compact: true
                    onClicked: {
                        if (detail.model && detail.task)
                            detail.model.continueTask(detail.task, detail.task.prompt || detail.task.title);
                    }
                }
            }
        }

        // Changed Files & Proof tray (zero 1px hairlines; opens directly in Canvas studios)
        Item {
            visible: detail.changedFiles.length > 0 || detail.task?.undo_available === true
            Layout.fillWidth: true
            implicitHeight: filesProofCol.implicitHeight + 22

            Rectangle {
                anchors.fill: parent
                radius: S.DS.rGroup
                color: S.DS.washTray
            }

            ColumnLayout {
                id: filesProofCol
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 14; rightMargin: 14 }
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        S.TText {
                            Layout.fillWidth: true
                            text: detail.changedTotal > 0
                                ? `${detail.changedTotal} file${detail.changedTotal === 1 ? "" : "s"} changed on this computer`
                                : "Files changed on this computer"
                            role: "section"
                            size: 14
                            wght: 580
                            ink: "main"
                        }

                        S.TText {
                            Layout.fillWidth: true
                            text: detail.task?.undo_available === true
                                ? (detail.changedTotal === 1
                                    ? "Saved safely · put back anytime (Ctrl+Z)."
                                    : `All ${detail.changedTotal} changes can be put back while keeping newer edits.`)
                                : "Saved in your history."
                            role: "meta"
                            size: 13
                            ink: "meta"
                        }
                    }

                    S.TButton {
                        visible: detail.task?.undo_available === true
                        icon: "undo"
                        text: "Put back"
                        variant: "subtle"
                        compact: true
                        onClicked: if (detail.model && detail.task) detail.model.putBackTask(detail.task)
                    }
                }

                ColumnLayout {
                    visible: detail.changedFiles.length > 0
                    Layout.fillWidth: true
                    spacing: 2

                    Repeater {
                        model: detail.allFilesOpen ? detail.changedFiles : detail.changedFiles.slice(0, 6)
                        delegate: Item {
                            id: fileRowItem
                            required property string modelData
                            readonly property string absPath: {
                                const p = String(fileRowItem.modelData ?? "");
                                if (p.startsWith("/")) return p;
                                const base = String(detail.task?.cwd || detail.model?.home || "");
                                return base.length > 0 ? `${base}/${p}` : p;
                            }
                            Layout.fillWidth: true
                            implicitHeight: 32

                            Rectangle {
                                anchors.fill: parent
                                radius: S.DS.rControl
                                color: S.DS.washHover
                                opacity: fileRowMa.containsMouse ? 0.9 : 0.0
                                visible: opacity > 0.005
                                Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                            }

                            RowLayout {
                                anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                                spacing: 8

                                S.TGlyph {
                                    text: detail.fileGlyphOf(fileRowItem.modelData)
                                    size: 16
                                    ink: fileRowMa.containsMouse ? "main" : "meta"
                                }

                                S.TText {
                                    Layout.fillWidth: true
                                    text: fileRowItem.modelData
                                    role: "mono"
                                    size: 13
                                    ink: fileRowMa.containsMouse ? "main" : "sec"
                                    elide: Text.ElideMiddle
                                }

                                S.TText {
                                    visible: fileRowMa.containsMouse
                                    text: "Open"
                                    role: "meta"
                                    size: 13
                                    ink: "accent"
                                }
                            }

                            MouseArea {
                                id: fileRowMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    const abs = fileRowItem.absPath;
                                    if (!abs.length) return;
                                    const isPdf = /\.pdf$/i.test(abs);
                                    const isBin = /\.(zip|tar|gz|tgz|xz|bz2|7z|rar|iso|deb|rpm|mp4|mov|mkv|webm|avi|mp3|wav|flac|ogg|m4a|docx?|xlsx?|pptx?)$/i.test(abs);
                                    if (detail.model && isPdf) {
                                        detail.model.openPanelPdf(abs, "", 1, false);
                                    } else if (detail.model && !isBin) {
                                        detail.model.openPanelDocument(abs, "", 0, false);
                                    } else {
                                        Quickshell.execDetached([`${Directories.tacitBin}/files-open`, abs]);
                                    }
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: 4
                        spacing: 12

                        S.TButton {
                            visible: detail.changedTotal > Math.min(6, detail.changedFiles.length)
                            text: detail.allFilesOpen ? "Show fewer files" : `Show all ${detail.changedTotal} files`
                            variant: "word"
                            compact: true
                            onClicked: {
                                if (detail.changedFiles.length > 6)
                                    detail.allFilesOpen = !detail.allFilesOpen;
                                else
                                    Quickshell.execDetached([`${Directories.tacitBin}/files-open`, detail.task?.cwd || detail.model?.home || ""]);
                            }
                        }

                        S.TButton {
                            visible: String(detail.task?.cwd ?? "").length > 0
                            icon: "folder_open"
                            text: "Browse folder"
                            variant: "word"
                            compact: true
                            onClicked: {
                                const dir = String(detail.task?.cwd || detail.model?.home || "");
                                if (detail.model && dir.length > 0) detail.model.openPanelFiles(dir, "", "list", false);
                                else if (dir.length > 0) Quickshell.execDetached([`${Directories.tacitBin}/files-open`, dir]);
                            }
                        }

                        Item { Layout.fillWidth: true }
                    }
                }
            }
        }
    }
}
