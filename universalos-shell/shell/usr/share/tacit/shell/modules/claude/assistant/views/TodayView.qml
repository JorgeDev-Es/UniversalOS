import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S

// Top-level Today place: Needs you (shown only when non-empty) + Upcoming calendar events + Recent living items,
// with task fallback so Today never lies empty when tasks need input, plus honest zero-agent onboarding.
Item {
    id: root

    property var store: null
    property bool compactColumns: false
    property bool showAllNeeds: false
    property bool interruptedExpanded: false

    readonly property int needsCount: (root.store && root.store.needsYou) ? root.store.needsYou.count : 0
    readonly property int interruptedCount: (root.store && root.store.interruptedItems) ? root.store.interruptedItems.count : 0
    readonly property int upcomingCount: (root.store && root.store.upcomingEvents) ? root.store.upcomingEvents.count : 0
    readonly property int recentCount: (root.store && root.store.recentItems) ? root.store.recentItems.count : 0
    readonly property int effectiveNeedsCount: root.needsCount > 0 ? root.needsCount : fallbackNeedsModel.count
    readonly property int effectiveInterruptedCount: root.interruptedCount > 0 ? root.interruptedCount : fallbackInterruptedModel.count
    readonly property int effectiveRecentCount: root.recentCount > 0 ? root.recentCount : fallbackRecentModel.count
    readonly property var effectiveNeedsModel: root.needsCount > 0
        ? (root.store ? root.store.needsYou : null)
        : fallbackNeedsModel
    readonly property var effectiveInterruptedModel: root.interruptedCount > 0
        ? (root.store ? root.store.interruptedItems : null)
        : fallbackInterruptedModel
    readonly property var effectiveRecentModel: root.recentCount > 0
        ? (root.store ? root.store.recentItems : null)
        : fallbackRecentModel
    readonly property bool noAgentReady: {
        if (!root.store)
            return false;
        if ("hasAnySignedInAgent" in root.store)
            return !Boolean(root.store.hasAnySignedInAgent);
        const acc = root.store.accountsModel;
        if (acc && acc.available)
            return !Boolean(acc.anyReady);
        const hb = root.store.hostBridge;
        if (hb && hb.greeted && hb.agents && typeof hb.agents === "object" && !Array.isArray(hb.agents)) {
            const keys = Object.keys(hb.agents);
            if (keys.length > 0)
                return !keys.some(k => hb.agents[k] && hb.agents[k].installed && hb.agents[k].signedIn);
        }
        return false;
    }
    readonly property bool isQuietToday: root.effectiveNeedsCount === 0 && root.effectiveRecentCount <= 2 && !root.noAgentReady
    readonly property var starterIdeas: [
        { id: "idea_downloads", icon: "folder_open", title: "Organize my Downloads folder", beside: "Sort files cleanly and flag duplicates", prompt: "Look at my Downloads folder and suggest a clean way to organize it before moving anything.", mode: "prefill" },
        { id: "idea_doc", icon: "description", title: "Summarize a document or PDF", beside: "Pull out key points and next steps", prompt: "Summarize the key points and open questions from ", mode: "prefill" },
        { id: "idea_mail", icon: "mail", title: "Check my inbox for anything urgent", beside: "Scan recent messages and highlight replies needed", prompt: "Check my recent emails and list anything urgent that needs a reply.", mode: "prefill" },
        { id: "idea_routine", icon: "schedule", title: "Teach a recurring routine", beside: "Run a check automatically on a schedule", prompt: "", mode: "teach" }
    ]
    readonly property bool showContent: root.effectiveNeedsCount > 0 || root.upcomingCount > 0 || root.effectiveRecentCount > 0 || root.effectiveInterruptedCount > 0 || root.noAgentReady || root.isQuietToday
    readonly property int hPad: compactColumns ? 18 : 28

    implicitWidth: parent ? parent.width : 720
    implicitHeight: parent ? parent.height : 600

    ListModel { id: fallbackNeedsModel }
    ListModel { id: fallbackInterruptedModel }
    ListModel { id: fallbackRecentModel }
    ListModel { id: visibleNeedsModel }

    function _isNeedsState(st) {
        const s = String(st ?? "").trim().toLowerCase();
        return s === "needs_you" || s === "waiting" || s === "waiting_user" || s === "waiting_input" || s === "paused_drift";
    }

    function _isInterruptedState(st) {
        const s = String(st ?? "").trim().toLowerCase();
        return s === "interrupted" || s === "failed";
    }

    function _syncVisibleNeeds() {
        const src = root.effectiveNeedsModel;
        const total = src ? src.count : 0;
        const cap = root.showAllNeeds ? total : Math.min(4, total);
        for (let i = 0; i < cap; i++) {
            const r = src.get(i);
            if (!r) continue;
            const entry = {
                entityId: String(r.entityId ?? r.id ?? r.taskId ?? ""),
                taskId: String(r.taskId ?? r.id ?? ""),
                icon: String(r.icon ?? "notifications"),
                title: String(r.title ?? ""),
                beside: String(r.beside ?? r.subtitle ?? r.summary ?? ""),
                trailingText: String(r.trailingText ?? r.trailing ?? r.status ?? ""),
                riskTone: Boolean(r.riskTone ?? false),
                peekable: Boolean(r.peekable ?? false),
                objectHandleJson: String(r.objectHandleJson ?? ""),
                stageKind: String(r.stageKind ?? ""),
                state: String(r.state ?? "")
            };
            if (i < visibleNeedsModel.count) {
                const cur = visibleNeedsModel.get(i);
                for (const k in entry) {
                    if (cur[k] !== entry[k])
                        visibleNeedsModel.setProperty(i, k, entry[k]);
                }
            } else {
                visibleNeedsModel.append(entry);
            }
        }
        while (visibleNeedsModel.count > cap)
            visibleNeedsModel.remove(visibleNeedsModel.count - 1, 1);
    }

    function _syncFallbackFromTasks() {
        fallbackNeedsModel.clear();
        fallbackInterruptedModel.clear();
        fallbackRecentModel.clear();
        if (!root.store || !root.store.tasks) {
            _syncVisibleNeeds();
            return;
        }
        const needFallback = root.needsCount === 0;
        const intFallback = root.interruptedCount === 0;
        const recentFallback = root.recentCount === 0;
        if (needFallback || intFallback || recentFallback) {
            const src = root.store.tasks;
            for (let i = 0; i < src.count; i++) {
                const r = src.get(i);
                if (!r)
                    continue;
                const st = String(r.state ?? "").trim().toLowerCase();
                const tid = String(r.taskId ?? r.entityId ?? "");
                if (tid.length === 0)
                    continue;
                const entry = {
                    entityId: String(r.entityId ?? tid),
                    taskId: tid,
                    icon: String(r.icon ?? (root._isNeedsState(st) ? "notifications" : (root._isInterruptedState(st) ? "error_outline" : "task_alt"))),
                    title: String(r.title ?? "Task"),
                    beside: String(r.beside ?? ""),
                    trailingText: String(r.trailingText || (root._isNeedsState(st) ? "Needs you" : (root._isInterruptedState(st) ? "Needs retry" : (st === "running" || st === "working" ? "Running" : "")))),
                    riskTone: Boolean(r.riskTone ?? (root._isNeedsState(st) || root._isInterruptedState(st))),
                    peekable: false,
                    objectHandleJson: "",
                    stageKind: "",
                    state: st
                };
                if (needFallback && root._isNeedsState(st)) {
                    fallbackNeedsModel.append(entry);
                } else if (intFallback && root._isInterruptedState(st)) {
                    fallbackInterruptedModel.append(entry);
                } else if (recentFallback && !root._isNeedsState(st) && !root._isInterruptedState(st) && fallbackRecentModel.count < 6) {
                    fallbackRecentModel.append(entry);
                }
            }
        }
        _syncVisibleNeeds();
    }

    Component.onCompleted: _syncFallbackFromTasks()
    onStoreChanged: _syncFallbackFromTasks()
    onNeedsCountChanged: _syncFallbackFromTasks()
    onInterruptedCountChanged: _syncFallbackFromTasks()
    onRecentCountChanged: _syncFallbackFromTasks()
    onShowAllNeedsChanged: _syncVisibleNeeds()

    Connections {
        target: (root.store && root.store.needsYou) ? root.store.needsYou : null
        ignoreUnknownSignals: true
        function onCountChanged() { root._syncVisibleNeeds(); }
        function onDataChanged() { root._syncVisibleNeeds(); }
        function onModelReset() { root._syncVisibleNeeds(); }
        function onRowsInserted() { root._syncVisibleNeeds(); }
        function onRowsRemoved() { root._syncVisibleNeeds(); }
    }

    Connections {
        target: (root.store && root.store.tasks) ? root.store.tasks : null
        ignoreUnknownSignals: true
        function onCountChanged() { root._syncFallbackFromTasks(); }
        function onDataChanged() { root._syncFallbackFromTasks(); }
        function onModelReset() { root._syncFallbackFromTasks(); }
        function onRowsInserted() { root._syncFallbackFromTasks(); }
        function onRowsRemoved() { root._syncFallbackFromTasks(); }
    }

    function parseHandle(raw) {
        if (typeof raw === "string" && raw.length > 0) {
            try { return JSON.parse(raw); } catch (e) { return null; }
        }
        return (raw && typeof raw === "object") ? raw : null;
    }

    function _formatAddress(val) {
        if (!val) return "";
        if (typeof val === "string") return val.trim();
        if (Array.isArray(val)) {
            const parts = [];
            for (let i = 0; i < val.length; i++) {
                const s = _formatAddress(val[i]);
                if (s.length > 0) parts.push(s);
            }
            return parts.join(", ");
        }
        if (typeof val === "object") {
            const name = String(val.name ?? "").trim();
            const addr = String(val.address ?? val.email ?? "").trim();
            if (name.length > 0 && addr.length > 0 && name !== addr)
                return name + " <" + addr + ">";
            return addr || name;
        }
        return String(val);
    }

    function openMailAlertPreview(uriStr, title, stageSub, handleObj) {
        if (!root.store || typeof root.store.openStage !== "function")
            return;
        const h = (handleObj && typeof handleObj === "object") ? handleObj : ({ uri: uriStr, display_name: title });
        const trust = (h.trust && typeof h.trust === "object") ? h.trust : ({});
        const lines = [];
        const warning = String(stageSub || trust.provenance_banner || "").trim();
        if (warning.length > 0)
            lines.push(warning);
        const fromStr = _formatAddress(h.from);
        if (fromStr.length > 0)
            lines.push("From: " + fromStr);
        const replyToStr = _formatAddress(h.reply_to ?? h.replyTo);
        if (replyToStr.length > 0)
            lines.push("Reply-To: " + replyToStr);
        const bodyText = String(h.snippet ?? h.body_text ?? h.body ?? "").trim();
        if ("activePeek" in root.store)
            root.store.activePeek = null;
        root.store.openStage("peek", title || "Unverified email", "Email review", {
            objectHandle: h,
            title: title || "Unverified email",
            factsLine: warning,
            previewHeading: title || "Unverified email",
            previewText: bodyText,
            previewLines: lines
        });
    }

    function activateItem(entityId, taskId, title, stageKind, stageSub, handleObj) {
        if (!root.store) return;
        const eid = String(entityId ?? "");
        const tid = String(taskId ?? "");
        if (eid.startsWith("mail://") || tid.startsWith("mail://") || eid.startsWith("mail_phish_")) {
            openMailAlertPreview(eid || tid, title, stageSub, handleObj);
            return;
        }
        if (handleObj && (stageKind === "peek" || eid.startsWith("cal://") || tid.length === 0) && typeof root.store.peekObject === "function") {
            root.store.peekObject(handleObj);
            return;
        }
        if (tid.length > 0 && typeof root.store.openTask === "function") {
            root.store.openTask(tid, title);
        }
        if (stageKind && stageKind.length > 0 && typeof root.store.openStage === "function") {
            root.store.openStage(stageKind, title, stageSub || "", handleObj ? { objectHandle: handleObj } : {});
        }
    }

    Flickable {
        id: sheetFlick
        visible: root.showContent
        anchors.fill: parent
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        contentWidth: width
        contentHeight: contentCol.implicitHeight + 44
        ScrollBar.vertical: StyledScrollBar {}

        ColumnLayout {
            id: contentCol
            width: Math.min(780, Math.max(240, sheetFlick.width - 8))
            x: Math.max(4, Math.round((sheetFlick.width - width) * 0.5))
            y: root.compactColumns ? 16 : 24
            spacing: 24

            // Honest onboarding card when zero agents are installed or signed in
            Item {
                visible: root.noAgentReady
                Layout.fillWidth: true
                Layout.leftMargin: 12
                Layout.rightMargin: 12
                implicitHeight: onboardCol.implicitHeight + 32
                Layout.preferredHeight: visible ? implicitHeight : 0

                Rectangle {
                    anchors.fill: parent
                    radius: S.DS.rGroup
                    color: S.DS.washTray
                }

                ColumnLayout {
                    id: onboardCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 16
                    spacing: 12

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        S.TGlyph {
                            text: "account_circle"
                            size: 20
                            ink: "accent"
                        }

                        S.TText {
                            Layout.fillWidth: true
                            text: "Connect an assistant to get started"
                            role: "section"
                            size: 16
                            wght: 600
                            ink: "main"
                            wrapMode: Text.WordWrap
                        }
                    }

                    S.TText {
                        Layout.fillWidth: true
                        text: "Sign in to an assistant in Settings to run tasks. You can still browse files, write notes, or review connections locally right now."
                        role: "row"
                        size: 14
                        wght: 430
                        ink: "sec"
                        wrapMode: Text.WordWrap
                        lineHeight: 1.45
                    }

                    Flow {
                        Layout.fillWidth: true
                        spacing: 8

                        S.TButton {
                            variant: "primary"
                            icon: "settings"
                            text: "Open Setup"
                            onClicked: {
                                if (root.store && root.store.accountsModel && typeof root.store.accountsModel.openSettings === "function")
                                    root.store.accountsModel.openSettings();
                                else
                                    Quickshell.execDetached([FileUtils.trimFileProtocol(Quickshell.shellPath("scripts/settings/open.sh")), "accounts"]);
                            }
                        }

                        S.TButton {
                            variant: "elevated"
                            icon: "folder_open"
                            text: "Open Files"
                            onClicked: {
                                if (root.store && typeof root.store.openPanelFiles === "function")
                                    root.store.openPanelFiles(root.store.workingDir || root.store.home, "Files");
                            }
                        }

                        S.TButton {
                            variant: "elevated"
                            icon: "note_add"
                            text: "New Note"
                            onClicked: {
                                if (root.store && typeof root.store.openStage === "function")
                                    root.store.openStage("rich_doc", "Untitled note", "", { docTitle: "Untitled note", markdown: "" });
                            }
                        }

                        S.TButton {
                            variant: "word"
                            icon: "hub"
                            text: "Connections"
                            onClicked: {
                                if (root.store && typeof root.store.openPlace === "function")
                                    root.store.openPlace("connections");
                            }
                        }
                    }
                }
            }

            ColumnLayout {
                visible: root.effectiveNeedsCount > 0
                Layout.fillWidth: true
                spacing: 4

                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    spacing: 12

                    S.TText {
                        Layout.fillWidth: true
                        text: "Needs you"
                        role: "meta"
                        size: 13
                        wght: 560
                        ink: "meta"
                    }

                    S.TText {
                        text: String(root.effectiveNeedsCount)
                        role: "meta"
                        size: 13
                        wght: 460
                        ink: "attention"
                        tabular: true
                    }
                }

                ListView {
                    id: needsList
                    Layout.fillWidth: true
                    Layout.preferredHeight: contentHeight
                    implicitHeight: contentHeight
                    interactive: false
                    reuseItems: true
                    cacheBuffer: 320
                    boundsBehavior: Flickable.StopAtBounds
                    spacing: 2
                    model: visibleNeedsModel.count > 0 ? visibleNeedsModel : null

                    delegate: Item {
                        id: nDel

                        readonly property string eid: String(model.entityId ?? model.id ?? model.taskId ?? "")
                        readonly property string tid: String(model.taskId ?? model.id ?? "")
                        readonly property string rowIcon: String(model.icon ?? "notifications")
                        readonly property string rowTitle: String(model.title ?? "")
                        readonly property string rowBeside: String(model.beside ?? model.subtitle ?? model.summary ?? "")
                        readonly property string rowTrailing: String(model.trailingText ?? model.trailing ?? model.status ?? "")
                        readonly property bool rowRisk: Boolean(model.riskTone ?? false)
                        readonly property bool rowPeekable: Boolean(model.peekable ?? false)
                        readonly property var rowHandle: root.parseHandle(model.objectHandleJson ?? model.objectHandle)
                        readonly property string stageKind: String(model.stageKind ?? "")

                        width: ListView.view ? ListView.view.width : contentCol.width
                        implicitHeight: nRow.implicitHeight
                        height: implicitHeight

                        S.TEntityRow {
                            id: nRow
                            anchors.left: parent.left
                            anchors.right: parent.right
                            entityId: nDel.eid
                            icon: nDel.rowIcon
                            title: nDel.rowTitle
                            beside: nDel.rowBeside
                            trailingText: nDel.rowTrailing
                            riskTone: nDel.rowRisk
                            peekable: nDel.rowPeekable
                            objectHandle: nDel.rowHandle
                            compactColumns: root.compactColumns
                            onActivated: root.activateItem(nDel.eid, nDel.tid, nDel.rowTitle, nDel.stageKind, nDel.rowBeside, nDel.rowHandle)
                            onPeekRequested: obj => {
                                if (root.store && typeof root.store.peekObject === "function" && obj) {
                                    root.store.peekObject(obj);
                                }
                            }
                        }
                    }
                }

                S.TButton {
                    visible: root.effectiveNeedsCount > 4
                    Layout.leftMargin: 12
                    Layout.topMargin: 2
                    variant: "word"
                    compact: true
                    text: root.showAllNeeds
                        ? "Show fewer"
                        : ("Show " + (root.effectiveNeedsCount - 4) + " more")
                    onClicked: root.showAllNeeds = !root.showAllNeeds
                }
            }

            ColumnLayout {
                visible: root.upcomingCount > 0
                Layout.fillWidth: true
                spacing: 4

                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    spacing: 12

                    S.TText {
                        Layout.fillWidth: true
                        text: "Upcoming"
                        role: "meta"
                        size: 13
                        wght: 560
                        ink: "meta"
                    }

                    S.TText {
                        text: String(root.upcomingCount)
                        role: "meta"
                        size: 13
                        wght: 460
                        ink: "meta"
                        tabular: true
                    }
                }

                ListView {
                    id: upcomingList
                    Layout.fillWidth: true
                    Layout.preferredHeight: contentHeight
                    implicitHeight: contentHeight
                    interactive: false
                    reuseItems: true
                    cacheBuffer: 240
                    boundsBehavior: Flickable.StopAtBounds
                    spacing: 2
                    model: (root.upcomingCount > 0 && root.store) ? root.store.upcomingEvents : null

                    delegate: Item {
                        id: uDel

                        readonly property string eid: String(model.entityId ?? model.id ?? "")
                        readonly property string rowIcon: String(model.icon ?? "calendar_today")
                        readonly property string rowTitle: String(model.title ?? "")
                        readonly property string rowBeside: String(model.beside ?? model.subtitle ?? "")
                        readonly property string rowTrailing: String(model.trailingText ?? "Peek")
                        readonly property var rowHandle: root.parseHandle(model.objectHandleJson ?? model.objectHandle)

                        width: ListView.view ? ListView.view.width : contentCol.width
                        implicitHeight: uRow.implicitHeight
                        height: implicitHeight

                        S.TEntityRow {
                            id: uRow
                            anchors.left: parent.left
                            anchors.right: parent.right
                            entityId: uDel.eid
                            icon: uDel.rowIcon
                            title: uDel.rowTitle
                            beside: uDel.rowBeside
                            trailingText: uDel.rowTrailing
                            peekable: true
                            objectHandle: uDel.rowHandle
                            compactColumns: root.compactColumns
                            onActivated: {
                                if (root.store && typeof root.store.peekObject === "function")
                                    root.store.peekObject(uDel.rowHandle || { uri: uDel.eid, display_name: uDel.rowTitle, subtitle: uDel.rowBeside });
                            }
                            onPeekRequested: obj => {
                                if (root.store && typeof root.store.peekObject === "function" && obj)
                                    root.store.peekObject(obj);
                            }
                        }
                    }
                }
            }

            ColumnLayout {
                visible: root.effectiveRecentCount > 0
                Layout.fillWidth: true
                spacing: 4

                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    spacing: 12

                    S.TText {
                        Layout.fillWidth: true
                        text: "Recent"
                        role: "meta"
                        size: 13
                        wght: 560
                        ink: "meta"
                    }
                }

                ListView {
                    id: recentList
                    Layout.fillWidth: true
                    Layout.preferredHeight: contentHeight
                    implicitHeight: contentHeight
                    interactive: false
                    reuseItems: true
                    cacheBuffer: 320
                    boundsBehavior: Flickable.StopAtBounds
                    spacing: 2
                    model: root.effectiveRecentCount > 0 ? root.effectiveRecentModel : null

                    delegate: Item {
                        id: rDel

                        readonly property string eid: String(model.entityId ?? model.id ?? model.taskId ?? "")
                        readonly property string tid: String(model.taskId ?? model.id ?? "")
                        readonly property string rowIcon: String(model.icon ?? "description")
                        readonly property string rowTitle: String(model.title ?? "")
                        readonly property string rowBeside: String(model.beside ?? model.subtitle ?? model.summary ?? "")
                        readonly property string rowTrailing: String(model.trailingText ?? model.trailing ?? model.status ?? "")
                        readonly property bool rowRisk: Boolean(model.riskTone ?? false)
                        readonly property var rowHandle: root.parseHandle(model.objectHandleJson ?? model.objectHandle)
                        readonly property bool rowPeekable: Boolean(model.peekable ?? (rowHandle !== null))
                        readonly property string stageKind: String(model.stageKind ?? "")

                        width: ListView.view ? ListView.view.width : contentCol.width
                        implicitHeight: rRow.implicitHeight
                        height: implicitHeight

                        S.TEntityRow {
                            id: rRow
                            anchors.left: parent.left
                            anchors.right: parent.right
                            entityId: rDel.eid
                            icon: rDel.rowIcon
                            title: rDel.rowTitle
                            beside: rDel.rowBeside
                            trailingText: rDel.rowTrailing
                            riskTone: rDel.rowRisk
                            peekable: rDel.rowPeekable
                            objectHandle: rDel.rowHandle
                            compactColumns: root.compactColumns
                            onActivated: root.activateItem(rDel.eid, rDel.tid, rDel.rowTitle, rDel.stageKind, rDel.rowBeside, rDel.rowHandle)
                            onPeekRequested: obj => {
                                if (root.store && typeof root.store.peekObject === "function" && obj) {
                                    root.store.peekObject(obj);
                                }
                            }
                        }
                    }
                }
            }

            // Quiet interrupted / stopped-early tasks summary BELOW Recent so stale failures never hijack Today
            ColumnLayout {
                visible: root.effectiveInterruptedCount > 0
                Layout.fillWidth: true
                spacing: 4

                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    spacing: 8

                    S.TGlyph {
                        text: "history"
                        size: 15
                        ink: "meta"
                    }

                    S.TText {
                        Layout.fillWidth: true
                        text: root.effectiveInterruptedCount === 1
                            ? "1 earlier task stopped early"
                            : (root.effectiveInterruptedCount + " earlier tasks stopped early")
                        textFormat: Text.PlainText
                        role: "meta"
                        size: 13
                        wght: 560
                        ink: "meta"
                        elide: Text.ElideRight
                    }

                    S.TButton {
                        visible: root.effectiveInterruptedCount > 3 || root.interruptedExpanded
                        variant: "word"
                        compact: true
                        text: root.interruptedExpanded ? "Hide" : "Show"
                        onClicked: root.interruptedExpanded = !root.interruptedExpanded
                    }

                    S.TButton {
                        variant: "word"
                        compact: true
                        text: "Clear all"
                        onClicked: {
                            if (root.store && typeof root.store.clearAllInterrupted === "function")
                                root.store.clearAllInterrupted();
                        }
                    }
                }

                ListView {
                    id: interruptedList
                    visible: root.effectiveInterruptedCount <= 3 || root.interruptedExpanded
                    Layout.fillWidth: true
                    Layout.preferredHeight: visible ? contentHeight : 0
                    implicitHeight: visible ? contentHeight : 0
                    interactive: false
                    reuseItems: true
                    cacheBuffer: 240
                    boundsBehavior: Flickable.StopAtBounds
                    spacing: 2
                    model: visible ? root.effectiveInterruptedModel : null

                    delegate: Item {
                        id: iDel

                        readonly property string eid: String(model.entityId ?? model.id ?? model.taskId ?? "")
                        readonly property string tid: String(model.taskId ?? model.id ?? "")
                        readonly property string rowTitle: String(model.title ?? "Task")
                        readonly property string rowBeside: String(model.beside ?? model.subtitle ?? "Stopped early")

                        width: ListView.view ? ListView.view.width : contentCol.width
                        implicitHeight: iRow.implicitHeight
                        height: implicitHeight

                        S.TEntityRow {
                            id: iRow
                            anchors.left: parent.left
                            anchors.right: parent.right
                            entityId: iDel.eid
                            icon: "error_outline"
                            title: iDel.rowTitle
                            beside: iDel.rowBeside
                            trailingText: ""
                            riskTone: false
                            compactColumns: root.compactColumns
                            revealActionsOnHover: false
                            onActivated: root.activateItem(iDel.eid, iDel.tid, iDel.rowTitle, "", iDel.rowBeside, null)

                            S.TButton {
                                variant: "elevated"
                                compact: true
                                text: "Retry"
                                onClicked: {
                                    if (root.store && typeof root.store.retryInterruptedTask === "function")
                                        root.store.retryInterruptedTask(iDel.tid, iDel.rowTitle);
                                    else
                                        root.activateItem(iDel.eid, iDel.tid, iDel.rowTitle, "", iDel.rowBeside, null);
                                }
                            }

                            S.TButton {
                                variant: "word"
                                compact: true
                                text: "Dismiss"
                                onClicked: {
                                    if (root.store && typeof root.store.dismissInterruptedTask === "function")
                                        root.store.dismissInterruptedTask(iDel.tid, iDel.rowTitle);
                                }
                            }
                        }
                    }
                }
            }

            // Calm starter ideas when Today is quiet
            ColumnLayout {
                visible: root.isQuietToday
                Layout.fillWidth: true
                Layout.topMargin: (root.effectiveRecentCount === 0 && root.upcomingCount === 0 && root.effectiveInterruptedCount === 0) ? 24 : 4
                spacing: 4

                S.TText {
                    visible: root.effectiveRecentCount === 0 && root.upcomingCount === 0 && root.effectiveInterruptedCount === 0
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    text: "Nothing waiting on you"
                    textFormat: Text.PlainText
                    role: "display"
                    size: 28
                    wght: 500
                    ink: "main"
                }

                S.TText {
                    visible: root.effectiveRecentCount === 0 && root.upcomingCount === 0 && root.effectiveInterruptedCount === 0
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    Layout.bottomMargin: 22
                    text: "Ask anything below, or start from one of these."
                    textFormat: Text.PlainText
                    role: "meta"
                    size: 13.5
                    wght: 420
                    ink: "meta"
                }

                S.TText {
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    Layout.bottomMargin: 4
                    text: "Try asking"
                    textFormat: Text.PlainText
                    role: "meta"
                    size: 13
                    wght: 560
                    ink: "meta"
                }

                Repeater {
                    model: root.starterIdeas
                    delegate: Item {
                        id: ideaRow
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: Math.round(54 * Math.max(1.0, S.DS.fontScale))
                        activeFocusOnTab: true
                        Accessible.role: Accessible.Button
                        Accessible.name: modelData.title

                        function triggerIdea() {
                            if (!root.store)
                                return;
                            if (modelData.mode === "teach" && typeof root.store.startTeachTask === "function") {
                                root.store.startTeachTask("schedule");
                                return;
                            }
                            if (typeof root.store.draftRestoreRequested === "function")
                                root.store.draftRestoreRequested(modelData.prompt, []);
                            if (typeof root.store.teachTaskPromptRequested === "function")
                                root.store.teachTaskPromptRequested(modelData.prompt);
                        }

                        Keys.onReturnPressed: triggerIdea()
                        Keys.onEnterPressed: triggerIdea()

                        Rectangle {
                            anchors.fill: parent
                            radius: S.DS.rThumb
                            color: ideaMa.pressed ? S.DS.washActive : S.DS.washHover
                            opacity: (ideaMa.containsMouse || ideaRow.activeFocus) ? 1.0 : 0.0
                            visible: opacity > 0.005
                            Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                        }

                        S.TFocusRing {
                            shown: ideaRow.activeFocus && S.DS.keyboardNavActive
                            corner: S.DS.rThumb
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 12

                            S.TGlyph {
                                text: modelData.icon
                                size: 18
                                ink: ideaMa.containsMouse ? "main" : "meta"
                                Layout.alignment: Qt.AlignVCenter
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                spacing: 2

                                S.TText {
                                    Layout.fillWidth: true
                                    text: modelData.title
                                    textFormat: Text.PlainText
                                    role: "row"
                                    size: 14
                                    wght: 500
                                    ink: "main"
                                    elide: Text.ElideRight
                                }

                                S.TText {
                                    Layout.fillWidth: true
                                    text: modelData.beside
                                    textFormat: Text.PlainText
                                    role: "meta"
                                    size: 13
                                    wght: 430
                                    ink: "meta"
                                    elide: Text.ElideRight
                                }
                            }

                            S.TGlyph {
                                text: "arrow_forward"
                                size: 15
                                ink: (ideaMa.containsMouse || ideaRow.activeFocus) ? "sec" : "faint"
                                Layout.alignment: Qt.AlignVCenter
                            }
                        }

                        MouseArea {
                            id: ideaMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onPressed: S.DS.markPointer()
                            onClicked: ideaRow.triggerIdea()
                        }
                    }
                }
            }
        }
    }

    // Zero-VRAM top & bottom 20px scroll-edge gradient strips (solid mode only — never paint opaque bands over translucent glass)
    Rectangle {
        visible: S.DS.glassMode === "solid" && root.showContent && sheetFlick.contentY > 2
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 20
        z: 4
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.alpha(S.DS.baseWarm, 0.96) }
            GradientStop { position: 1.0; color: "transparent" }
        }
    }

    Rectangle {
        visible: S.DS.glassMode === "solid" && root.showContent && (sheetFlick.contentHeight - sheetFlick.contentY - sheetFlick.height) > 2
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: 20
        z: 4
        gradient: Gradient {
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 1.0; color: Qt.alpha(S.DS.baseWarm, 0.96) }
        }
    }

    S.TEmptyState {
        visible: !root.showContent
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -16
        width: Math.min(440, Math.max(220, root.width - 32))
        icon: "wb_sunny"
        title: "Nothing waiting on you"
        message: "Start a task below, or open a recent file, email, or schedule item."
    }
}
