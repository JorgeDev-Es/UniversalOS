import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import Quickshell
import qs.modules.stratum as S
import "../.." as ClaudeRoot
import "../../Markdown.js" as Md

// Unified conversational turn block on Plane 0:
// - Full mouse selection across assistant prose, user prompts, and code blocks (zero RowLayout feedback loops)
// - Syntax-highlighted fenced code blocks via ClaudeRoot.CodeBlock (Copy/Copied + Tacit Stratum Dark)
// - Hover Copy & Try again actions on finished assistant turns, plus explicit Error + Retry state
Item {
    id: root

    property var store: null
    property var blockData: ({})
    property bool compactColumns: false
    property string findQuery: ""
    property bool findMatched: false
    property bool findCurrent: false

    function _escapeRegex(s) {
        return String(s ?? "").replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    }

    function _escapeHtml(s) {
        return String(s ?? "")
            .replace(/&/g, "&amp;")
            .replace(/</g, "&lt;")
            .replace(/>/g, "&gt;")
            .replace(/\n/g, "<br/>");
    }

    function _markStyle() {
        const bg = root.findCurrent ? Qt.alpha(S.DS.attention, 0.34).toString() : Qt.alpha(S.DS.attention, 0.18).toString();
        return "background-color:" + bg + ";color:" + S.DS.inkMain.toString() + ";";
    }

    // Highlight matches strictly inside HTML text nodes (never inside tags or HTML entities)
    function _highlightHtml(html, q) {
        const needle = String(q ?? "").trim();
        if (needle.length < 2 || !html || html.length === 0)
            return html;
        const re = new RegExp("(" + root._escapeRegex(needle) + ")", "gi");
        const style = root._markStyle();
        const parts = String(html).split(/(<[^>]+>|&[A-Za-z0-9#]+;)/g);
        for (let i = 0; i < parts.length; i++) {
            if (parts[i].length === 0)
                continue;
            const c0 = parts[i].charAt(0);
            if (c0 === "<" || c0 === "&")
                continue;
            parts[i] = parts[i].replace(re, '<span style="' + style + '">$1</span>');
        }
        return parts.join("");
    }

    function _highlightPlain(raw, q) {
        const escaped = root._escapeHtml(raw);
        const needle = String(q ?? "").trim();
        if (needle.length < 2)
            return escaped;
        return root._highlightHtml(escaped, needle);
    }

    property string turnId: ""
    property string role: "compact"       // "compact" | "user" | "assistant"
    property string promptText: ""
    property string replyText: ""
    property bool undoable: false
    property bool undone: false

    signal undoRequested(string turnId)

    readonly property var d: (root.blockData && typeof root.blockData === "object") ? root.blockData : ({})
    readonly property string resolvedTurnId: root.turnId.length > 0 ? root.turnId : String(d.turnId ?? d.id ?? "")
    readonly property string resolvedRole: {
        if (d.role) return String(d.role);
        return root.role;
    }
    readonly property string resolvedStatus: String(d.status ?? "")
    readonly property bool isErrorTurn: resolvedStatus === "error"
    readonly property bool isStreamingTurn: resolvedStatus === "streaming"
    readonly property string resolvedPrompt: root.promptText.length > 0 ? root.promptText : String(d.prompt ?? d.question ?? d.q ?? d.userText ?? (resolvedRole === "user" ? (d.body ?? d.text ?? "") : ""))
    readonly property string resolvedReply: root.replyText.length > 0 ? root.replyText : String(d.reply ?? d.answer ?? d.a ?? (resolvedRole !== "user" ? (d.body ?? d.text ?? "") : ""))
    readonly property bool resolvedUndoable: d.undoable !== undefined ? Boolean(d.undoable) : root.undoable
    readonly property bool resolvedUndone: d.undone !== undefined ? Boolean(d.undone) : (String(d.meta ?? "") === "Undone" || root.undone)
    readonly property bool isCompact: (resolvedRole === "compact") || (resolvedPrompt.length > 0 && resolvedReply.length > 0)
    readonly property string assistantRawBody: root.resolvedUndone
        ? "Reverted"
        : (root.resolvedReply.length > 0 ? root.resolvedReply : root.resolvedPrompt)
    readonly property bool renderRichMarkdown: !root.isCompact && root.resolvedRole !== "user" && !root.resolvedUndone && !root.isErrorTurn
    readonly property var mdTokens: ({
        text: S.DS.inkMain.toString(),
        strong: S.DS.inkMain.toString(),
        dim: S.DS.inkMeta.toString(),
        link: S.DS.accent.toString(),
        code: S.DS.inkMain.toString(),
        codeBg: S.DS.washWell.toString(),
        rule: S.DS.washSubtle.toString(),
        mono: S.DS.fontCode,
        codeSize: 13,
        lh: 148,
        gap: 9,
        itemGap: 4,
        h1: 20,
        h2: 18,
        h3: 16
    })
    readonly property var parsedSegments: root.renderRichMarkdown ? Md.splitMarkdownBlocks(root.assistantRawBody) : []
    readonly property real outerContentW: Math.max(200, (root.width > 0 ? root.width : 640) - 24)
    property bool copiedTurn: false
    readonly property Item _focusedItem: Window.window ? Window.window.activeFocusItem : null
    readonly property bool _hasActionFocus: {
        let cur = root._focusedItem;
        while (cur && cur !== root) {
            if (cur === turnActions)
                return true;
            cur = cur.parent;
        }
        return false;
    }
    readonly property bool _canShowActions: root.renderRichMarkdown && !root.isStreamingTurn && root.assistantRawBody.length > 0
    readonly property bool _actionsRevealed: root._canShowActions && (turnHover.hovered || actionsHover.hovered || root.copiedTurn || root._hasActionFocus)

    function _normalizeJoinedPath(baseDir, relPath) {
        const raw = String(relPath ?? "").trim();
        let combined = raw;
        if (raw.startsWith("~/")) {
            const hm = (root.store && root.store.home) ? String(root.store.home).replace(/\/+$/, "") : "";
            combined = hm.length > 0 ? (hm + raw.slice(1)) : raw;
        } else if (!raw.startsWith("/")) {
            const base = String(baseDir ?? "").replace(/\/+$/, "");
            combined = (base.length > 0 && base.startsWith("/")) ? (base + "/" + raw) : raw;
        }
        if (!combined.startsWith("/"))
            return combined;
        const trailingSlash = combined.length > 1 && combined.endsWith("/");
        const parts = combined.split("/");
        const stack = [];
        for (let i = 0; i < parts.length; i++) {
            const p = parts[i];
            if (p === "" || p === ".")
                continue;
            if (p === "..") {
                if (stack.length > 0)
                    stack.pop();
            } else {
                stack.push(p);
            }
        }
        return "/" + stack.join("/") + (trailingSlash && stack.length > 0 ? "/" : "");
    }

    function _looksLikeDirectory(pathStr, hadTrailingSlash, lineNum) {
        if (hadTrailingSlash)
            return true;
        if (lineNum > 0)
            return false;
        const clean = String(pathStr ?? "").replace(/\/+$/, "");
        if (clean.length === 0 || clean === "/")
            return true;
        if (root.store) {
            const wd = String(root.store.workingDir ?? "").replace(/\/+$/, "");
            const hm = String(root.store.home ?? "").replace(/\/+$/, "");
            if ((wd.length > 0 && clean === wd) || (hm.length > 0 && clean === hm))
                return true;
        }
        const base = clean.split("/").pop() || "";
        if (base.indexOf(".") >= 0)
            return false;
        const knownFiles = {
            "Makefile": true, "Dockerfile": true, "LICENSE": true, "README": true,
            "CHANGELOG": true, "Gemfile": true, "Rakefile": true, "Justfile": true,
            "Procfile": true, "CMakeLists": true, "Vagrantfile": true, "Brewfile": true
        };
        return !knownFiles[base];
    }

    implicitWidth: parent ? parent.width : 640
    implicitHeight: frame.implicitHeight

    HoverHandler { id: turnHover }

    Timer {
        id: copiedReset
        interval: 1400
        onTriggered: root.copiedTurn = false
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
                const rowCells = root._toList(body[r]);
                const cell = String(rowCells[c] ?? "").replace(/[`*_~]/g, "");
                if (cell.length > maxLen)
                    maxLen = Math.min(34, cell.length);
                const cWords = cell.split(/\s+/);
                for (let w = 0; w < cWords.length; w++) {
                    if (cWords[w].length > maxWord)
                        maxWord = Math.min(24, cWords[w].length);
                }
            }
            const compactNarrow = Number(availW || 360) < 480;
            const minW = compactNarrow
                ? Math.max(58, Math.min(112, Math.ceil(maxWord * 7.2 * scale) + 14))
                : Math.max(88, Math.ceil(maxWord * 8.6 * scale) + 22);
            const prefW = compactNarrow
                ? Math.max(minW, Math.min(165, Math.ceil(maxLen * 6.8 * scale) + 16))
                : Math.max(minW, Math.min(260, Math.ceil(maxLen * 7.8 * scale) + 24));
            prefs.push(prefW);
            prefSum += prefW;
        }
        const padTotal = 20 + Math.max(0, n - 1) * 12;
        const innerAvail = Math.max(180, Number(availW || 360) - padTotal);
        if (prefSum > innerAvail && Number(availW || 360) < 480 && prefSum > 0) {
            const ratio = innerAvail / prefSum;
            for (let c = 0; c < n; c++)
                prefs[c] = Math.max(54, Math.floor(prefs[c] * ratio));
        } else if (prefSum < innerAvail && prefSum > 0) {
            const extra = innerAvail - prefSum;
            for (let c = 0; c < n; c++)
                prefs[c] = Math.round(prefs[c] + extra * (prefs[c] / prefSum));
        }
        return prefs;
    }

    function _openMarkdownLink(link) {
        const raw = String(link ?? "").trim();
        if (raw.length === 0 || raw.startsWith("#"))
            return;
        if (/^(https?|mailto):/i.test(raw)) {
            Qt.openUrlExternally(raw);
            return;
        }
        if (!root.store)
            return;
        let localPath = raw;
        let lineNum = 0;
        const lineMatch = localPath.match(/#L(\d+)(?:-L?\d+)?$/i);
        if (lineMatch) {
            lineNum = Number(lineMatch[1]) || 0;
            localPath = localPath.slice(0, lineMatch.index);
        }
        localPath = localPath.replace(/[?#].*$/, "");
        if (/^file:\/\//i.test(localPath)) {
            localPath = localPath.replace(/^file:\/\/(?:localhost)?/i, "");
            try { localPath = decodeURIComponent(localPath); } catch (e) {}
        }
        if (localPath.startsWith("~/") && root.store.home)
            localPath = String(root.store.home).replace(/\/+$/, "") + localPath.slice(1);
        const hadTrailingSlash = localPath.length > 1 && localPath.endsWith("/");
        localPath = root._normalizeJoinedPath(root.store.workingDir ?? "", localPath);
        if (localPath.startsWith("/")) {
            const cleanPath = localPath.length > 1 ? localPath.replace(/\/+$/, "") : localPath;
            const title = cleanPath.split("/").filter(s => s.length > 0).pop() || (hadTrailingSlash ? "Files" : "Document");
            if (root._looksLikeDirectory(localPath, hadTrailingSlash, lineNum) && typeof root.store.openPanelFiles === "function") {
                root.store.openPanelFiles(cleanPath, title);
            } else if (typeof root.store.openPanelDocument === "function") {
                root.store.openPanelDocument(cleanPath, title, lineNum, true);
            }
        }
    }

    function triggerUndo() {
        if (!S.DS.reduceMotion)
            impactAnim.restart();
        root.undoRequested(root.resolvedTurnId);
        if (root.store && typeof root.store.undoTurn === "function" && root.resolvedTurnId.length > 0) {
            root.store.undoTurn(root.resolvedTurnId);
        }
    }

    Component {
        id: codeBlockComp
        ClaudeRoot.CodeBlock {
            readonly property Item hostSeg: parent ? parent.parent : null
            width: hostSeg ? hostSeg.width : 560
            lang: hostSeg ? hostSeg.segLang : ""
            code: hostSeg ? hostSeg.segText : ""
        }
    }

    Component {
        id: tableBlockComp
        Item {
            id: tblCard
            readonly property Item hostSeg: parent ? parent.parent : null
            readonly property var segData: hostSeg ? hostSeg.modelData : null
            readonly property var tblHeaders: root._toList(segData ? segData.headers : null)
            readonly property var tblAligns: root._toList(segData ? segData.alignments : null)
            readonly property var tblRows: root._toList(segData ? segData.rows : null)
            readonly property real cardW: hostSeg ? hostSeg.width : 560
            readonly property var colWidths: root._computeTableColWidths(tblHeaders, tblRows, cardW)
            readonly property real innerWidth: {
                let sum = 20 + Math.max(0, colWidths.length - 1) * 12;
                for (let c = 0; c < colWidths.length; c++) sum += Number(colWidths[c] || 96);
                return Math.max(cardW, sum);
            }
            width: cardW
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
                                    id: hdrCell
                                    required property var modelData
                                    required property int index
                                    readonly property string colAlign: String(tblCard.tblAligns[index] ?? "left")
                                    readonly property int _px: Math.max(13, Math.round(13 * S.DS.fontScale))
                                    width: Number(tblCard.colWidths[index] ?? 96)
                                    height: Math.max(18, Math.ceil(contentHeight))
                                    readOnly: true
                                    selectByMouse: true
                                    text: root._highlightHtml(Md.toInlineHtml(String(modelData ?? ""), root.mdTokens), root.findQuery)
                                    textFormat: TextEdit.RichText
                                    renderType: Text.NativeRendering
                                    font.family: S.DS.fontMain
                                    font.pixelSize: _px
                                    font.weight: Font.DemiBold
                                    font.letterSpacing: S.DS.darkOpticalTracking(_px)
                                    font.features: ({ "tnum": 1 })
                                    color: S.DS.inkMain
                                    selectionColor: Qt.rgba(S.DS.accent.r, S.DS.accent.g, S.DS.accent.b, 0.28)
                                    selectedTextColor: S.DS.inkMain
                                    wrapMode: TextEdit.Wrap
                                    horizontalAlignment: colAlign === "right" ? TextEdit.AlignRight
                                        : (colAlign === "center" ? TextEdit.AlignHCenter : TextEdit.AlignLeft)
                                    onLinkActivated: link => root._openMarkdownLink(link)

                                    MouseArea {
                                        anchors.fill: parent
                                        acceptedButtons: Qt.NoButton
                                        hoverEnabled: true
                                        cursorShape: hdrCell.hoveredLink !== "" ? Qt.PointingHandCursor : Qt.IBeamCursor
                                    }
                                }
                            }
                        }
                    }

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
                                        id: dataCell
                                        required property var modelData
                                        required property int index
                                        readonly property string colAlign: String(tblCard.tblAligns[index] ?? "left")
                                        readonly property int _px: Math.max(13, Math.round(13.5 * S.DS.fontScale))
                                        width: Number(tblCard.colWidths[index] ?? 96)
                                        height: Math.max(18, Math.ceil(contentHeight))
                                        readOnly: true
                                        selectByMouse: true
                                        text: root._highlightHtml(Md.toInlineHtml(String(modelData ?? ""), root.mdTokens), root.findQuery)
                                        textFormat: TextEdit.RichText
                                        renderType: Text.NativeRendering
                                        font.family: S.DS.fontMain
                                        font.pixelSize: _px
                                        font.letterSpacing: S.DS.darkOpticalTracking(_px)
                                        font.features: ({ "tnum": 1 })
                                        color: S.DS.inkSec
                                        selectionColor: Qt.rgba(S.DS.accent.r, S.DS.accent.g, S.DS.accent.b, 0.28)
                                        selectedTextColor: S.DS.inkMain
                                        wrapMode: TextEdit.Wrap
                                        horizontalAlignment: colAlign === "right" ? TextEdit.AlignRight
                                            : (colAlign === "center" ? TextEdit.AlignHCenter : TextEdit.AlignLeft)
                                        onLinkActivated: link => root._openMarkdownLink(link)

                                        MouseArea {
                                            anchors.fill: parent
                                            acceptedButtons: Qt.NoButton
                                            hoverEnabled: true
                                            cursorShape: dataCell.hoveredLink !== "" ? Qt.PointingHandCursor : Qt.IBeamCursor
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

    // Match Projects' UserBubble geometry: right-aligned content-hugging bubble (max 85% width, radius 14, hairlineAccent)
    readonly property string _userBubbleText: root.resolvedPrompt.length > 0 ? root.resolvedPrompt : root.resolvedReply
    readonly property bool isUserBubble: !root.isCompact && !root.isErrorTurn && root.resolvedRole === "user"
    readonly property real _userMaxW: Math.max(160, Math.min(600, Math.round(root.outerContentW * 0.85)))
    readonly property int _userPx: Math.max(14, Math.round(15 * S.DS.fontScale))
    TextMetrics {
        id: userMeasure
        font.family: S.DS.fontMain
        font.pixelSize: root._userPx
        font.variableAxes: ({ "wght": 450 })
        font.letterSpacing: S.DS.darkOpticalTracking(root._userPx)
        text: root.isUserBubble ? root._userBubbleText.split("\n").reduce((a, b) => a.length >= b.length ? a : b, "") : ""
    }
    readonly property real _frameW: root.isUserBubble
        ? Math.max(48, Math.min(root._userMaxW, Math.ceil(userMeasure.advanceWidth) + 40))
        : root.outerContentW

    Item {
        id: frame
        x: root.isUserBubble ? Math.max(12, 12 + root.outerContentW - root._frameW) : 12
        width: root._frameW
        implicitHeight: root.isCompact
            ? Math.max(40, compactRow.implicitHeight + 18)
            : (root.isErrorTurn
                ? Math.max(46, errorBox.implicitHeight + 20)
                : (proseCol.implicitHeight + (root.isUserBubble ? 24 : 6)))
        height: implicitHeight

        // Quiet non-reflowing left accent indicator for Find hits on assistant prose turns
        Rectangle {
            visible: root.findMatched && !root.isUserBubble && !root.isCompact && !root.isErrorTurn
            x: -8
            y: 4
            width: 2
            height: Math.max(16, parent.height - 8)
            radius: 1
            color: root.findCurrent ? S.DS.attention : Qt.alpha(S.DS.attention, 0.45)
        }

        Rectangle {
            visible: root.isCompact || root.isUserBubble || root.isErrorTurn
            anchors.fill: parent
            radius: root.isUserBubble ? 14 : 10
            color: root.findCurrent
                ? Qt.alpha(S.DS.attention, 0.20)
                : root.findMatched
                    ? Qt.alpha(S.DS.attention, 0.12)
                    : root.isErrorTurn
                        ? Qt.alpha(S.DS.risk, 0.10)
                        : S.DS.washBubble
        }

        Rectangle {
            id: impactOverlay
            anchors.fill: parent
            radius: 10
            color: Qt.alpha(S.DS.accent, 0.22)
            opacity: 0.0

            SequentialAnimation {
                id: impactAnim
                PauseAnimation { duration: S.DS.dur(36) }
                PropertyAction { target: impactOverlay; property: "opacity"; value: 1.0 }
                NumberAnimation {
                    target: impactOverlay
                    property: "opacity"
                    from: 1.0
                    to: 0.0
                    duration: S.DS.dur(110)
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: S.DS.easeArrive
                }
            }
        }

        RowLayout {
            id: compactRow
            visible: root.isCompact
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: 14
            anchors.rightMargin: 10
            spacing: 12

            S.TText {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: root.resolvedPrompt + "  →  " + (root.resolvedUndone ? "Reverted" : root.resolvedReply)
                role: "row"
                size: 14
                wght: 450
                ink: root.resolvedUndone ? "meta" : "sec"
                wrapMode: Text.Wrap
                lineHeight: 1.45
            }

            S.TButton {
                visible: root.resolvedUndoable && !root.resolvedUndone
                variant: "elevated"
                compact: true
                text: "Undo"
                onClicked: root.triggerUndo()
            }

            S.TText {
                visible: root.resolvedUndone
                text: "Put back"
                textFormat: Text.PlainText
                role: "meta"
                size: 13
                wght: 500
                ink: "meta"
            }
        }

        Item {
            id: errorBox
            visible: !root.isCompact && root.isErrorTurn
            x: 14
            y: 10
            width: Math.max(160, frame.width - 26)
            implicitHeight: Math.max(retryErrBtn.implicitHeight, errEdit.height)
            height: implicitHeight

            S.TGlyph {
                id: errIcon
                x: 0
                anchors.verticalCenter: parent.verticalCenter
                text: "error_outline"
                size: 17
                ink: "risk"
            }

            TextEdit {
                id: errEdit
                x: 27
                width: Math.max(80, errorBox.width - 27 - retryErrBtn.implicitWidth - 10)
                height: Math.max(20, Math.ceil(contentHeight))
                anchors.verticalCenter: parent.verticalCenter
                readOnly: true
                selectByMouse: true
                text: root.isErrorTurn ? root.assistantRawBody : ""
                textFormat: TextEdit.PlainText
                wrapMode: TextEdit.Wrap
                renderType: Text.NativeRendering
                readonly property int _px: Math.max(13, Math.round(14 * S.DS.fontScale))
                font.family: S.DS.fontMain
                font.pixelSize: _px
                font.variableAxes: ({ "wght": 450 })
                font.letterSpacing: S.DS.darkOpticalTracking(_px)
                font.hintingPreference: Font.PreferNoHinting
                color: S.DS.inkMain
                selectionColor: Qt.rgba(S.DS.accent.r, S.DS.accent.g, S.DS.accent.b, 0.28)
                selectedTextColor: S.DS.inkMain

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.NoButton
                    hoverEnabled: true
                    cursorShape: Qt.IBeamCursor
                }
            }

            S.TButton {
                id: retryErrBtn
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                variant: "elevated"
                compact: true
                icon: "refresh"
                text: "Retry"
                onClicked: {
                    if (root.store && typeof root.store.retryLastTurn === "function")
                        root.store.retryLastTurn(root.resolvedTurnId);
                }
            }
        }

        Column {
            id: proseCol
            visible: !root.isCompact && !root.isErrorTurn
            readonly property real padX: root.isUserBubble ? 18 : 0
            readonly property real innerW: Math.max(36, frame.width - padX * 2)
            readonly property real rightMetaW: undoBtn.visible ? (undoBtn.implicitWidth + 12) : (putBackBadge.visible ? (putBackBadge.implicitWidth + 12) : 0)
            readonly property real bodyW: Math.max(36, innerW - rightMetaW)
            x: padX
            y: root.isUserBubble ? 12 : 3
            width: innerW
            spacing: 0

            Item {
                id: proseArea
                width: proseCol.innerW
                implicitHeight: Math.max(
                    undoBtn.visible ? undoBtn.implicitHeight : 0,
                    root.renderRichMarkdown ? richCol.implicitHeight : plainEdit.height
                )
                height: implicitHeight

                // Selectable user message or reverted assistant reply (matches UserBubble wght 450 + inline Find highlight)
                TextEdit {
                    id: plainEdit
                    visible: !root.renderRichMarkdown
                    readonly property string _rawPlain: root.resolvedRole === "user"
                        ? (root.resolvedPrompt.length > 0 ? root.resolvedPrompt : root.resolvedReply)
                        : root.assistantRawBody
                    readonly property bool _hasFind: root.findQuery.trim().length >= 2 && root.findMatched
                    x: 0
                    y: 0
                    width: proseCol.bodyW
                    height: visible ? Math.max(20, Math.ceil(contentHeight)) : 0
                    readOnly: true
                    selectByMouse: true
                    text: visible ? root._highlightPlain(_rawPlain, _hasFind ? root.findQuery : "") : ""
                    textFormat: TextEdit.RichText
                    wrapMode: TextEdit.Wrap
                    renderType: Text.NativeRendering
                    readonly property int _px: Math.max(14, Math.round(15 * S.DS.fontScale))
                    font.family: S.DS.fontMain
                    font.pixelSize: _px
                    font.variableAxes: ({ "wght": 450 })
                    font.letterSpacing: S.DS.darkOpticalTracking(_px)
                    font.hintingPreference: Font.PreferNoHinting
                    color: root.resolvedRole === "user" ? S.DS.inkMain : (root.resolvedUndone ? S.DS.inkMeta : S.DS.inkMain)
                    selectionColor: Qt.rgba(S.DS.accent.r, S.DS.accent.g, S.DS.accent.b, 0.28)
                    selectedTextColor: S.DS.inkMain

                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.NoButton
                        hoverEnabled: true
                        cursorShape: Qt.IBeamCursor
                    }
                }

                // Rich selectable Markdown + syntax-highlighted CodeBlock segments
                Column {
                    id: richCol
                    visible: root.renderRichMarkdown
                    x: 0
                    y: 0
                    width: proseCol.bodyW
                    spacing: 10

                    Repeater {
                        model: root.parsedSegments

                        delegate: Item {
                            id: segItem
                            required property var modelData
                            readonly property bool isCode: Boolean(modelData && modelData.kind === "code")
                            readonly property bool isTable: Boolean(modelData && modelData.kind === "table")
                            readonly property string segLang: modelData ? String(modelData.lang ?? "") : ""
                            readonly property string segText: modelData ? String(modelData.content ?? "") : ""

                            width: proseCol.bodyW
                            implicitWidth: width
                            height: segItem.isCode ? codeLoader.implicitHeight
                                  : segItem.isTable ? tableLoader.implicitHeight
                                  : proseTxt.height
                            implicitHeight: height

                            TextEdit {
                                id: proseTxt
                                visible: !segItem.isCode && !segItem.isTable
                                width: segItem.width
                                height: visible ? Math.max(20, Math.ceil(contentHeight)) : 0
                                readOnly: true
                                selectByMouse: true
                                text: visible ? root._highlightHtml(Md.toHtml(segItem.segText, root.mdTokens), root.findQuery) : ""
                                textFormat: TextEdit.RichText
                                color: S.DS.inkMain
                                selectionColor: Qt.rgba(S.DS.accent.r, S.DS.accent.g, S.DS.accent.b, 0.28)
                                selectedTextColor: S.DS.inkMain
                                renderType: Text.NativeRendering
                                readonly property int _px: Math.max(14, Math.round(15 * S.DS.fontScale))
                                font.family: S.DS.fontMain
                                font.pixelSize: _px
                                font.letterSpacing: S.DS.darkOpticalTracking(_px)
                                font.hintingPreference: Font.PreferNoHinting
                                wrapMode: TextEdit.Wrap
                                onLinkActivated: link => root._openMarkdownLink(link)

                                MouseArea {
                                    anchors.fill: parent
                                    acceptedButtons: Qt.NoButton
                                    hoverEnabled: true
                                    cursorShape: proseTxt.hoveredLink !== "" ? Qt.PointingHandCursor : Qt.IBeamCursor
                                }
                            }

                            Loader {
                                id: tableLoader
                                active: segItem.isTable
                                width: segItem.width
                                height: item ? item.implicitHeight : 0
                                sourceComponent: tableBlockComp
                            }

                            Loader {
                                id: codeLoader
                                active: segItem.isCode
                                width: segItem.width
                                sourceComponent: codeBlockComp
                            }
                        }
                    }
                }

                S.TButton {
                    id: undoBtn
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    visible: root.resolvedRole !== "user" && root.resolvedUndoable && !root.resolvedUndone
                    variant: "elevated"
                    compact: true
                    text: "Undo"
                    onClicked: root.triggerUndo()
                }

                S.TText {
                    id: putBackBadge
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    visible: root.resolvedRole !== "user" && root.resolvedUndone
                    text: "Put back"
                    textFormat: Text.PlainText
                    role: "meta"
                    size: 13
                    wght: 500
                    ink: "meta"
                }
            }

            // Quiet hover Copy / Listen / Try again bar on finished assistant replies (zero-height overlay — never shifts layout)
            Item {
                id: turnActionsWrap
                visible: root._canShowActions
                width: proseCol.innerW
                height: 0
                z: 2

                Row {
                    id: turnActions
                    x: 0
                    y: -2
                    z: 2
                    spacing: 4
                    visible: opacity > 0.01 || root._actionsRevealed
                    enabled: root._actionsRevealed
                    opacity: root._actionsRevealed ? 1.0 : 0.0
                    Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }

                    HoverHandler { id: actionsHover }

                    S.TButton {
                        variant: "word"
                        compact: true
                        enabled: root._actionsRevealed
                        activeFocusOnTab: (root._actionsRevealed && visible) || activeFocus
                        icon: root.copiedTurn ? "check" : "content_copy"
                        text: root.copiedTurn ? "Copied" : "Copy"
                        tooltip: "Copy reply"
                        onClicked: {
                            Quickshell.clipboardText = root.assistantRawBody;
                            root.copiedTurn = true;
                            copiedReset.restart();
                        }
                    }

                    S.TButton {
                        visible: root.store !== null && !root.store.taskRunning && root.assistantRawBody.length >= 280
                            && typeof root.store.requestAudioBriefing === "function"
                        variant: "word"
                        compact: true
                        enabled: root._actionsRevealed
                        activeFocusOnTab: (root._actionsRevealed && visible) || activeFocus
                        icon: "volume_up"
                        text: "Listen"
                        tooltip: "Create an audio summary of this reply"
                        onClicked: {
                            if (root.store && typeof root.store.requestAudioBriefing === "function")
                                root.store.requestAudioBriefing(root.resolvedTurnId, root.assistantRawBody);
                        }
                    }

                    S.TButton {
                        visible: root.store !== null && !root.store.taskRunning
                        variant: "word"
                        compact: true
                        enabled: root._actionsRevealed
                        activeFocusOnTab: (root._actionsRevealed && visible) || activeFocus
                        icon: "refresh"
                        text: "Try again"
                        tooltip: "Try this message again"
                        onClicked: {
                            if (root.store && typeof root.store.retryLastTurn === "function")
                                root.store.retryLastTurn(root.resolvedTurnId);
                        }
                    }
                }
            }
        }
    }
}
