import QtQuick
import QtQml
import QtQuick.Controls
import Quickshell.Widgets
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.stratum as S

/**
 * The agent asks you something (its AskUserQuestion tool), in the installer's language and Tacit's kit: one question
 * at a time; its choices as setup's rings (the chosen one with a dot of the accent), the words on one edge; your own
 * answer in a soft well; one ring, the way forward, on the right, and Back and Skip as words. Submit sends the answers
 * back the way Claude Code expects ({question: "label, label"}); Skip declines.
 * Choose (Tacit's own tool, agent-host's tacit MCP server): the choices are the files themselves, photos as pictures,
 * picked on the thing; the answer goes back as { chosen: [paths], note }.
 * Every question stacked with Material radios, a box each and an outline filled the window and read as a stock Linux
 * form (2026-10-10, "too big", "not premium").
 */
Item {
    id: card
    property var pending: ({})        // { request, tool: "AskUserQuestion", input: { questions } } | { request, tool: "Choose", input: { question, items, header, multiSelect, verb } }
    property var picked: ({})         // question -> [labels]
    property var typed: ({})          // question -> an answer written in the message box
    property var attachedFiles: ([])  // [{ name, uri, path, isImage }]
    property string agentName: "the agent"   // who decides when the person leaves the question to it
    // the most the card may take; past it the choices scroll and the actions stay in view
    property real maxHeight: 100000
    signal answered(var input)
    signal skipped()
    signal attachFileRequested()

    readonly property bool choosing: String(card.pending?.tool ?? "").toLowerCase() === "choose"
    readonly property var questions: card.choosing
        ? [{ question: card.pending?.input?.question ?? "", header: card.pending?.input?.header || "A choice", options: [],
             multiSelect: card.pending?.input?.multiSelect ?? true, items: card.pending?.input?.items ?? [], verb: card.pending?.input?.verb ?? "" }]
        : (card.pending?.input?.questions ?? card.pending?.questions ?? [])
    function isPicture(p) { return /\.(jpe?g|png|webp|gif|avif|heic|bmp|tiff?)$/i.test(String(p)); }
    function normalizeOptions(raw) {
        const arr = Array.isArray(raw) ? raw : [];
        const out = [];
        for (let i = 0; i < arr.length; i++) {
            const o = arr[i];
            if (typeof o === "string") {
                const lbl = o.trim();
                if (lbl.length > 0)
                    out.push({ label: lbl, description: "" });
            } else if (o && typeof o === "object") {
                out.push({ label: String(o.label ?? ""), description: String(o.description ?? "") });
            }
        }
        return out;
    }
    function _pendingKey(p) {
        if (!p || typeof p !== "object")
            return "";
        const req = String(p.request ?? "").trim();
        if (req.length > 0)
            return "req:" + req;
        try { return "raw:" + JSON.stringify(p); } catch (e) { return ""; }
    }
    property string _lastPendingKey: ""
    property int step: 0
    // Half an answer, kept by the conversation while another session is open (the card is made anew on the way back,
    // and its picks, words and question went): `half` is what to keep, `kept` what was kept, put back once made.
    readonly property var half: ({ picked: card.picked, typed: card.typed, step: card.shown })
    property var kept: null
    function restore(k) {
        card.picked = k.picked ?? ({});
        card.typed = k.typed ?? ({});
        card.shown = card.step = Math.max(0, Math.min(k.step ?? 0, Math.max(0, card.questions.length - 1)));
    }
    Component.onCompleted: if (card.kept) card.restore(card.kept)
    // the question on screen: updates immediately and settles via an interruptible Behavior (0ms for keyboard/reduceMotion)
    property int shown: 0
    readonly property var current: card.questions[Math.min(card.shown, Math.max(0, card.questions.length - 1))] ?? ({ question: "", options: [] })
    readonly property var normalizedOptions: card.normalizeOptions(card.current?.options)
    readonly property bool multi: card.current?.multiSelect ?? false
    readonly property bool allowsCustom: !card.choosing && card.current?.custom !== false
    readonly property bool freeTextOnly: !card.choosing && card.questions.length > 0 && card.normalizedOptions.length === 0
    readonly property bool wantsFileAttachment: Boolean(
        card.pending?.input?.allowFiles === true
        || card.current?.allowFiles === true
        || /\b(cv|resume|r\u00e9sum\u00e9|file|pdf|document|upload|attach|spreadsheet|csv|image|screenshot)\b/i.test(
            String(card.current?.question ?? "") + " " + String(card.current?.header ?? "")
        )
    )
    function _shouldAutoOpenCustom() {
        return !card.choosing && card.questions.length > 0 && card.normalizedOptions.length === 0 && card.current?.custom !== false;
    }
    property bool editingCustom: card._shouldAutoOpenCustom()
    readonly property int _swapAnimMs: (S.DS.keyboardNavActive || S.DS.reduceMotion) ? 0 : S.DS.dur(140)
    onPendingChanged: {
        const k = card._pendingKey(card.pending);
        if (k.length > 0 && k === card._lastPendingKey)
            return;
        card._lastPendingKey = k;
        card.sent = false;
        card.picked = ({});
        card.typed = ({});
        card.step = 0;
        card.shown = 0;
        card.attachedFiles = [];
        if (card.kept)
            card.restore(card.kept);
        card.editingCustom = card._shouldAutoOpenCustom();
        if (typeof customEdit !== "undefined" && customEdit) {
            customEdit.text = card.editingCustom ? String(card.typed[card.current.question] ?? "") : "";
            if (card.editingCustom)
                Qt.callLater(() => { if (customEdit && customEdit.visible) customEdit.forceActiveFocus(); });
        }
    }
    onShownChanged: {
        card.editingCustom = card._shouldAutoOpenCustom();
        if (typeof customEdit !== "undefined" && customEdit) {
            customEdit.text = card.editingCustom ? String(card.typed[card.current.question] ?? "") : "";
            if (card.editingCustom)
                Qt.callLater(() => { if (customEdit && customEdit.visible) customEdit.forceActiveFocus(); });
        }
    }
    onStepChanged: {
        card.shown = card.step;
        if (card._swapAnimMs > 0) {
            contentFade.enabled = false;
            content.opacity = 0.0;
            contentFade.enabled = true;
            content.opacity = 1.0;
        } else {
            content.opacity = 1.0;
        }
    }
    readonly property bool last: card.shown >= Math.max(0, card.questions.length - 1)
    function addAttachedFile(name, uri, isImage) {
        const cleanName = String(name ?? "").trim();
        const rawUri = String(uri ?? "").trim();
        let cleanPath = rawUri.replace(/^file:\/\//i, "");
        try { cleanPath = decodeURIComponent(cleanPath); } catch (e) {}
        const finalName = cleanName.length > 0 ? cleanName : (cleanPath.split("/").filter(s => s.length > 0).pop() || cleanPath);
        const finalUri = rawUri.length > 0 ? rawUri : (cleanPath.startsWith("/") ? ("file://" + cleanPath) : cleanPath);
        if (finalName.length === 0 || finalUri.length === 0)
            return;
        const next = Array.isArray(card.attachedFiles) ? card.attachedFiles.slice() : [];
        for (let i = 0; i < next.length; i++) {
            if (next[i] && (next[i].uri === finalUri || next[i].path === cleanPath))
                return;
        }
        next.push({ name: finalName, uri: finalUri, path: cleanPath, isImage: Boolean(isImage) });
        card.attachedFiles = next;
    }
    function removeAttachedFileAt(idx) {
        const cur = Array.isArray(card.attachedFiles) ? card.attachedFiles.slice() : [];
        if (idx < 0 || idx >= cur.length)
            return;
        cur.splice(idx, 1);
        card.attachedFiles = cur;
    }
    function firstUnansweredStep() {
        for (let i = 0; i < card.questions.length; i++) {
            if (!card.answeredQ(card.questions[i]))
                return i;
        }
        return -1;
    }
    function answeredQ(q) {
        if (!q || typeof q !== "object")
            return false;
        if (card.choosing)
            return true;
        if ((card.picked[q.question] ?? []).length > 0)
            return true;
        if ((card.typed[q.question] ?? "").trim().length > 0)
            return true;
        if (Array.isArray(card.attachedFiles) && card.attachedFiles.length > 0
                && (card.questions.length === 1 || q.question === card.current.question))
            return true;
        return false;
    }
    readonly property bool complete: card.questions.length > 0 && card.questions.every(q => card.answeredQ(q))
    readonly property bool ready: card.questions.length > 0 && (card.last ? card.complete : card.answeredQ(card.current))
    // answered or skipped: the card stays until the host takes the request away; a second click answered a
    // closed request and put up "That request had already closed". Uses semantic surface/ink tokens (no opacity dimming).
    property bool sent: false
    // still here well after the answer (it did not reach the host): it can be answered again
    Timer { running: card.sent; interval: 5000; onTriggered: card.sent = false }
    enabled: !card.sent

    // the card on top answers to the keys the box hands it while nothing is typed there (Composer.cardKey), the set
    // every card has: 1-9 picks a choice of the question shown, Enter goes on (sends after the last), Esc skips
    property bool keys: true
    readonly property bool keyed: card.keys && card.visible && !card.sent
    function key(k) {
        if (!card.keyed) return false;
        if (k === "enter") { card.next(); return true; }
        if (k === "esc") { card.sent = true; card.skipped(); return true; }
        const rawOpt = (card.current.options ?? [])[k - 1];
        const optLabel = typeof rawOpt === "string" ? rawOpt : String(rawOpt?.label ?? "");
        const pick = card.choosing ? (card.current.items ?? [])[k - 1] : (optLabel.length > 0 ? optLabel : "");
        if (!pick) return false;
        card.toggle(card.current.question, pick, card.multi);
        return true;
    }

    Keys.onPressed: event => {
        if (!card.keyed || (typeof customEdit !== "undefined" && customEdit && customEdit.activeFocus)) {
            event.accepted = false;
            return;
        }
        if ((event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) !== 0) {
            event.accepted = false;
            return;
        }
        if (/^[1-9]$/.test(event.text)) {
            if (!event.isAutoRepeat && card.key(Number(event.text))) {
                event.accepted = true;
                return;
            }
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            if (!event.isAutoRepeat && card.key("enter")) {
                event.accepted = true;
                return;
            }
        } else if (event.key === Qt.Key_Escape) {
            if (!event.isAutoRepeat && card.key("esc")) {
                event.accepted = true;
                return;
            }
        }
        event.accepted = false;
    }

    function toggle(q, label, multi) {
        const p = Object.assign({}, card.picked);
        const cur = p[q] ?? [];
        p[q] = multi ? (cur.includes(label) ? cur.filter(l => l !== label) : cur.concat([label])) : [label];
        card.picked = p;
        if (!multi) {
            const t = Object.assign({}, card.typed);
            delete t[q];
            card.typed = t;
            advance.restart();
        }
    }
    // a pick in a one-answer question moves on to the next one still open
    Timer {
        id: advance
        interval: 220
        onTriggered: {
            const i = card.questions.findIndex((q, k) => k > card.shown && !card.answeredQ(q));
            if (i >= 0) card.step = i;
        }
    }
    // the message box's words as the answer to the question on screen (the box answers while the card is open)
    function answerTyped(text) {
        if (card.questions.length === 0)
            return;
        const q = card.current.question;
        const v = String(text ?? "").trim();
        if (v.length === 0)
            return;
        const t = Object.assign({}, card.typed);
        t[q] = v;
        card.typed = t;
        if (!card.multi) { const p = Object.assign({}, card.picked); delete p[q]; card.picked = p; }
        if (card.last) {
            const missing = card.firstUnansweredStep();
            if (missing >= 0) {
                card.step = missing;
                return;
            }
        }
        card.next();
    }
    function clearTyped(q) {
        const t = Object.assign({}, card.typed);
        delete t[q];
        card.typed = t;
        if (!card.freeTextOnly)
            card.editingCustom = false;
    }
    function setTyped(q, text, keepEditing) {
        const v = String(text ?? "").trim();
        if (!v.length) { card.clearTyped(q); return; }
        const t = Object.assign({}, card.typed);
        t[q] = v;
        card.typed = t;
        if (!card.multi) { const p = Object.assign({}, card.picked); delete p[q]; card.picked = p; }
        if (!keepEditing && !card.freeTextOnly)
            card.editingCustom = false;
    }
    function next() {
        if (card.editingCustom && typeof customEdit !== "undefined" && customEdit && customEdit.text.trim().length > 0)
            card.setTyped(card.current.question, customEdit.text, card.freeTextOnly);
        if (!card.ready) {
            if (card.last) {
                const missing = card.firstUnansweredStep();
                if (missing >= 0 && missing !== card.shown)
                    card.step = missing;
            }
            return;
        }
        if (card.last) card.submit();
        else card.step = card.shown + 1;
    }
    function submit() {
        if (card.questions.length === 0)
            return;
        const filesSnap = Array.isArray(card.attachedFiles) ? card.attachedFiles.slice() : [];
        const filePaths = filesSnap.map(f => {
            if (!f) return "";
            const p = String(f.path ?? "").trim();
            if (p.length > 0) return p;
            let raw = String(f.uri ?? "").trim().replace(/^file:\/\//i, "");
            try { raw = decodeURIComponent(raw); } catch (e) {}
            return raw.length > 0 ? raw : String(f.name ?? "").trim();
        }).filter(p => p.length > 0);
        const attachNote = filePaths.length > 0 ? ("Attached: " + filePaths.join(", ")) : "";
        if (card.choosing) {
            const q = card.questions[0];
            card.sent = true;
            const chosen = (card.picked[q.question] ?? []).slice();
            const rawNote = (card.typed[q.question] ?? "").trim();
            const note = attachNote.length > 0 ? (rawNote.length > 0 ? (rawNote + "\n" + attachNote) : attachNote) : rawNote;
            card.attachedFiles = [];
            card.answered({ chosen: chosen, note: note, none: !chosen.length && !note.length });
            return;
        }
        const answers = {};
        let attachTargetQ = "";
        for (let i = 0; i < card.questions.length; i++) {
            const q = card.questions[i];
            const parts = (card.picked[q.question] ?? []).slice();
            const other = (card.typed[q.question] ?? "").trim();
            if (other.length) parts.push(other);
            answers[q.question] = parts.join(", ");
            if (attachTargetQ.length === 0 && (q.allowFiles === true || q.question === card.current.question))
                attachTargetQ = q.question;
        }
        if (attachNote.length > 0) {
            const key = attachTargetQ.length > 0 ? attachTargetQ : card.questions[card.questions.length - 1].question;
            const existing = String(answers[key] ?? "").trim();
            answers[key] = existing.length > 0 ? (existing + "\n" + attachNote) : attachNote;
        }
        card.attachedFiles = [];
        card.sent = true;
        card.answered(Object.assign({}, card.pending.input, { answers: answers }));
    }

    readonly property int pad: 20
    readonly property real _chromeH: card.pad + top.height + 16 + 18 + footer.height + card.pad
    readonly property real _maxBodyH: Math.max(48, card.maxHeight - card._chromeH)
    implicitHeight: Math.min(card.maxHeight, card._chromeH + body.height)
    clip: true

    Rectangle {
        anchors.fill: parent
        radius: S.DS.rCard
        color: card.sent ? S.DS.washWell : S.DS.washTray
    }

    // where you are: the question's name, and how many there are
    Item {
        id: top
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: card.pad }
        height: 20
        S.TText {
            anchors.verticalCenter: parent.verticalCenter
            text: card.current.header || "A question"
            role: "row"
            size: 14
            wght: 520
            ink: "sec"
        }
        S.TText {
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            visible: card.questions.length > 1
            text: `${card.shown + 1} of ${card.questions.length}`
            role: "meta"
            size: 13
            tabular: true
            wght: 460
            ink: "meta"
        }
    }

    Flickable {
        id: body
        anchors { left: parent.left; right: parent.right; top: top.bottom; topMargin: 16 }
        height: Math.min(content.implicitHeight, card._maxBodyH)
        contentWidth: width
        contentHeight: content.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height
        ScrollBar.vertical: StyledScrollBar {}
        Column {
            id: content
            x: card.pad
            width: body.width - 2 * card.pad
            Behavior on opacity {
                id: contentFade
                NumberAnimation {
                    duration: card._swapAnimMs
                    easing.type: Easing.OutCubic
                }
            }
                S.TText {
                    width: parent.width
                    text: card.current.question
                    wrapMode: Text.Wrap
                    role: "section"
                    size: 16
                    wght: 540
                    ink: card.sent ? "meta" : "main"
                    lineHeight: 1.35
                }
            S.TText {
                visible: card.multi
                topPadding: 4
                text: "Choose any"
                role: "meta"
                size: 13
                ink: "meta"
            }
            Item { width: 1; height: card.freeTextOnly ? 12 : 18 }
            Column {
                visible: card.normalizedOptions.length > 0
                width: parent.width
                spacing: 14
                Repeater {
                    model: card.normalizedOptions
                    // Stratum Choice option: calm ring + accent dot, optional 1-9 key hint, keyboard TFocusRing
                    delegate: Item {
                        id: opt
                        required property var modelData
                        required property int index
                        readonly property string optLabel: String(opt.modelData?.label ?? "")
                        readonly property string optDesc: String(opt.modelData?.description ?? "")
                        readonly property bool on: (card.picked[card.current.question] ?? []).includes(opt.optLabel)
                        readonly property bool suggested: /\s*\(recommended\)\s*$/i.test(opt.optLabel)
                        width: content.width
                        height: Math.max(24, optText.height)
                        activeFocusOnTab: visible || activeFocus
                        Keys.onReturnPressed: event => { card.toggle(card.current.question, opt.optLabel, card.multi); event.accepted = true; }
                        Keys.onEnterPressed: event => { card.toggle(card.current.question, opt.optLabel, card.multi); event.accepted = true; }
                        Keys.onSpacePressed: event => { card.toggle(card.current.question, opt.optLabel, card.multi); event.accepted = true; }
                        scale: optArea.pressed ? 0.985 : 1.0
                        Behavior on scale {
                            NumberAnimation {
                                duration: optArea.pressed ? 0 : S.DS.dur(S.DS.msPress)
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: S.DS.easeArrive
                            }
                        }

                        Rectangle {
                            anchors { fill: parent; margins: -6 }
                            radius: S.DS.rThumb
                            color: opt.on ? S.DS.washActive : S.DS.washHover
                            opacity: (opt.on || optArea.containsMouse || opt.activeFocus) ? 1.0 : 0.0
                            Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                        }

                        S.TFocusRing {
                            anchors { fill: parent; margins: -6 }
                            shown: opt.activeFocus
                            corner: S.DS.rThumb
                            outset: 0
                        }

                        Rectangle {
                            y: 2
                            width: 18; height: 18
                            radius: card.multi ? 5 : 9
                            color: opt.on
                                ? S.DS.accent
                                : (optArea.containsMouse || opt.activeFocus ? S.DS.washHover : S.DS.washSubtle)
                            Behavior on color { ColorAnimation { duration: S.DS.dur(140) } }
                            S.TGlyph {
                                visible: card.multi && opt.on
                                anchors.centerIn: parent
                                text: "check"
                                size: 13
                                ink: "onAccent"
                            }
                            Rectangle {
                                visible: !card.multi
                                anchors.centerIn: parent
                                width: 8; height: 8
                                radius: 4
                                color: S.DS.accentInk
                                scale: opt.on ? 1.0 : 0.8
                                opacity: opt.on ? 1.0 : 0.0
                                Behavior on scale { NumberAnimation { duration: S.DS.dur(140); easing.type: Easing.OutCubic } }
                                Behavior on opacity { NumberAnimation { duration: S.DS.dur(120); easing.type: Easing.OutCubic } }
                            }
                        }
                        Column {
                            id: optText
                            x: 34
                            width: Math.max(80, parent.width - 34 - (numHint.visible ? 24 : 0))
                            spacing: 3
                            Row {
                                spacing: 10
                                S.TText {
                                    id: name
                                    width: Math.min(implicitWidth, optText.width - (opt.suggested ? hint.implicitWidth + 10 : 0))
                                    text: opt.optLabel.replace(/\s*\(recommended\)\s*$/i, "")
                                    wrapMode: Text.Wrap
                                    role: "row"
                                    size: 14
                                    wght: opt.on ? 540 : 460
                                    ink: "main"
                                }
                                S.TText {
                                    id: hint
                                    visible: opt.suggested
                                    anchors.baseline: name.baseline
                                    text: "Recommended"
                                    role: "meta"
                                    size: 13
                                    ink: "meta"
                                }
                            }
                            S.TText {
                                width: parent.width
                                visible: text.length > 0
                                text: opt.optDesc
                                wrapMode: Text.Wrap
                                lineHeight: 1.35
                                role: "meta"
                                size: 13
                                ink: "sec"
                            }
                        }
                        S.TText {
                            id: numHint
                            visible: card.keyed && opt.index < 9
                            anchors { right: parent.right; top: parent.top; topMargin: 2 }
                            text: String(opt.index + 1)
                            role: "mono"
                            size: 13
                            tabular: true
                            ink: "faint"
                        }
                        MouseArea {
                            id: optArea
                            anchors { fill: parent; margins: -6 }
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onPressed: S.DS.markPointer()
                            onClicked: card.toggle(card.current.question, opt.optLabel, card.multi)
                        }
                    }
                }
            }
            // Choose items: pictures or file cards with single accent selection ring
            Flow {
                visible: (card.current.items ?? []).length > 0
                width: parent.width
                topPadding: 4
                bottomPadding: 4
                spacing: 12
                Repeater {
                    model: card.current.items ?? []
                    delegate: Item {
                        id: tile
                        required property string modelData
                        readonly property bool on: (card.picked[card.current.question] ?? []).includes(tile.modelData)
                        readonly property bool picture: card.isPicture(tile.modelData) && pic.status !== Image.Error
                        readonly property string name: tile.modelData.replace(/\/+$/, "").split("/").pop()
                        width: 128; height: 96
                        activeFocusOnTab: visible || activeFocus
                        Keys.onReturnPressed: event => { card.toggle(card.current.question, tile.modelData, card.multi); event.accepted = true; }
                        Keys.onEnterPressed: event => { card.toggle(card.current.question, tile.modelData, card.multi); event.accepted = true; }
                        Keys.onSpacePressed: event => { card.toggle(card.current.question, tile.modelData, card.multi); event.accepted = true; }
                        scale: tileArea.pressed ? 0.985 : 1.0
                        Behavior on scale {
                            NumberAnimation {
                                duration: tileArea.pressed ? 0 : S.DS.dur(S.DS.msPress)
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: S.DS.easeArrive
                            }
                        }
                        ClippingRectangle {
                            visible: tile.picture
                            anchors.fill: parent
                            radius: S.DS.rThumb
                            color: S.DS.washWell
                            Image {
                                id: pic
                                anchors.fill: parent
                                source: card.isPicture(tile.modelData) ? "file://" + encodeURI(tile.modelData).replace(/#/g, "%23").replace(/\?/g, "%3F") : ""
                                fillMode: Image.PreserveAspectCrop
                                sourceSize: Qt.size(256, 192)
                                asynchronous: true
                            }
                        }
                        Rectangle {
                            visible: !tile.picture
                            anchors.fill: parent
                            radius: S.DS.rThumb
                            color: tile.on ? S.DS.washActive : S.DS.washWell
                            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                            S.TGlyph { id: tileGlyph; anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 20 } text: /\.[^/.]+$/.test(tile.name) ? "description" : "folder"; size: 26; ink: tile.on ? "accent" : "sec" }
                            S.TText {
                                anchors { left: parent.left; right: parent.right; top: tileGlyph.bottom; topMargin: 8; margins: 10 }
                                text: tile.name
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideMiddle
                                role: "meta"
                                size: 13
                                ink: "main"
                            }
                        }
                        Rectangle {
                            anchors.fill: parent
                            radius: S.DS.rThumb
                            color: tile.on ? S.DS.accent : S.DS.inkMain
                            opacity: tile.on ? 0.16 : tileArea.pressed ? 0.14 : (tileArea.containsMouse || tile.activeFocus) ? 0.08 : 0.0
                            Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                        }
                        Rectangle {
                            anchors { right: parent.right; top: parent.top; margins: 6 }
                            width: 20; height: 20
                            radius: 10
                            color: S.DS.accent
                            opacity: tile.on ? 1.0 : 0.0
                            scale: tile.on ? 1.0 : 0.85
                            Behavior on opacity { NumberAnimation { duration: S.DS.dur(120) } }
                            Behavior on scale { NumberAnimation { duration: S.DS.dur(140); easing.type: Easing.OutCubic } }
                            S.TGlyph {
                                anchors.centerIn: parent
                                text: "check"
                                size: 13
                                ink: "onAccent"
                            }
                        }
                        S.TFocusRing {
                            shown: tile.activeFocus && !tile.on
                            corner: S.DS.rThumb
                        }
                        MouseArea {
                            id: tileArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onPressed: S.DS.markPointer()
                            onClicked: card.toggle(card.current.question, tile.modelData, card.multi)
                        }
                        S.TTooltip { text: tile.name; hovered: tile.picture && tileArea.containsMouse && !tileArea.pressed }
                    }
                }
            }
            // Always-accessible custom answer trigger & inline entry (respecting custom !== false and secret === true)
            Column {
                x: card.freeTextOnly ? 0 : 34
                width: card.freeTextOnly ? parent.width : (parent.width - 34)
                topPadding: card.freeTextOnly ? 2 : 14
                spacing: 8
                visible: card.allowsCustom

                S.TButton {
                    visible: !card.editingCustom && !card.freeTextOnly && (card.typed[card.current.question] ?? "").length === 0
                    variant: "word"
                    compact: true
                    icon: "edit"
                    text: "Type another answer…"
                    onClicked: {
                        customEdit.text = "";
                        card.editingCustom = true;
                        Qt.callLater(() => customEdit.forceActiveFocus());
                    }
                }

                Row {
                    visible: !card.editingCustom && (card.typed[card.current.question] ?? "").length > 0
                    width: parent.width
                    spacing: 10
                    S.TText {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(40, parent.width - customActions.implicitWidth - 10)
                        text: card.current.secret === true
                            ? "Your answer: ••••••••"
                            : `Your answer: ${card.typed[card.current.question] ?? ""}`
                        wrapMode: Text.Wrap
                        role: "row"
                        size: 14
                        ink: "main"
                    }
                    Row {
                        id: customActions
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4
                        S.TButton {
                            variant: "word"
                            compact: true
                            text: "Edit"
                            onClicked: {
                                customEdit.text = card.typed[card.current.question] ?? "";
                                card.editingCustom = true;
                                Qt.callLater(() => customEdit.forceActiveFocus());
                            }
                        }
                        S.TButton {
                            variant: "word"
                            compact: true
                            muted: true
                            text: "Clear"
                            onClicked: card.clearTyped(card.current.question)
                        }
                    }
                }

                Row {
                    visible: card.editingCustom
                    width: parent.width
                    spacing: 8
                    Item {
                        readonly property real btnsW: (editSaveBtn.visible ? (editSaveBtn.implicitWidth + 8) : 0)
                            + (editCancelBtn.visible ? (editCancelBtn.implicitWidth + 8) : 0)
                        width: Math.max(80, parent.width - btnsW)
                        height: 32
                        Rectangle {
                            anchors.fill: parent
                            radius: S.DS.rControl
                            color: customEdit.activeFocus ? S.DS.washSubtle : S.DS.washWell
                            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                        }
                        S.TFocusRing {
                            shown: customEdit.activeFocus
                            corner: S.DS.rControl
                            outset: 0
                        }
                        S.TText {
                            anchors { left: parent.left; leftMargin: 10; right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                            visible: customEdit.text.length === 0
                            text: card.freeTextOnly ? "Type your answer…" : "Type another answer…"
                            elide: Text.ElideRight
                            role: "meta"
                            size: 13
                            ink: "faint"
                        }
                        TextInput {
                            id: customEdit
                            anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                            verticalAlignment: TextInput.AlignVCenter
                            echoMode: card.current.secret === true ? TextInput.Password : TextInput.Normal
                            renderType: Text.NativeRendering
                            font.hintingPreference: Font.PreferNoHinting
                            font.family: S.DS.fontMain
                            font.pixelSize: Math.max(13, Math.round(14 * S.DS.fontScale))
                            color: S.DS.inkMain
                            selectionColor: Qt.alpha(S.DS.accent, 0.30)
                            selectedTextColor: S.DS.inkMain
                            clip: true
                            activeFocusOnTab: (card.editingCustom && visible) || activeFocus
                            onVisibleChanged: {
                                if (visible && card.freeTextOnly)
                                    Qt.callLater(() => { if (customEdit && customEdit.visible) customEdit.forceActiveFocus(); });
                            }
                            onTextEdited: {
                                if (card.freeTextOnly)
                                    card.setTyped(card.current.question, customEdit.text, true);
                            }
                            Keys.onReturnPressed: event => {
                                card.setTyped(card.current.question, customEdit.text, card.freeTextOnly);
                                if (card.freeTextOnly || !card.multi)
                                    card.next();
                                event.accepted = true;
                            }
                            Keys.onEnterPressed: event => {
                                card.setTyped(card.current.question, customEdit.text, card.freeTextOnly);
                                if (card.freeTextOnly || !card.multi)
                                    card.next();
                                event.accepted = true;
                            }
                            Keys.onEscapePressed: event => {
                                if (!card.freeTextOnly)
                                    card.editingCustom = false;
                                else
                                    customEdit.focus = false;
                                event.accepted = true;
                            }

                            MouseArea {
                                anchors.fill: parent
                                acceptedButtons: Qt.NoButton
                                hoverEnabled: true
                                cursorShape: Qt.IBeamCursor
                            }
                        }
                    }
                    S.TButton {
                        id: editSaveBtn
                        visible: !card.freeTextOnly
                        anchors.verticalCenter: parent.verticalCenter
                        variant: "elevated"
                        compact: true
                        text: "Save"
                        onClicked: card.setTyped(card.current.question, customEdit.text, false)
                    }
                    S.TButton {
                        id: editCancelBtn
                        visible: !card.freeTextOnly
                        anchors.verticalCenter: parent.verticalCenter
                        variant: "word"
                        compact: true
                        muted: true
                        text: "Cancel"
                        onClicked: card.editingCustom = false
                    }
                }
            }

            // Inline file / CV chips when files are attached (Attach file button lives in footer so it stays visible without scrolling)
            Column {
                x: card.freeTextOnly ? 0 : 34
                width: card.freeTextOnly ? parent.width : (parent.width - 34)
                topPadding: 10
                spacing: 8
                visible: !card.choosing && Array.isArray(card.attachedFiles) && card.attachedFiles.length > 0

                Flow {
                    width: parent.width
                    spacing: 6

                    Repeater {
                        model: card.attachedFiles
                        delegate: S.LocusChip {
                            required property var modelData
                            required property int index
                            glyph: modelData && modelData.isImage ? "image" : "description"
                            label: String(modelData?.name ?? "")
                            clearable: true
                            maxWidth: Math.min(260, Math.max(140, parent.width))
                            onCleared: card.removeAttachedFileAt(index)
                        }
                    }
                }
            }
        }
    }

    // Footer: Back / Attach file on left; Skip (word) + Primary Send/Next on right
    Item {
        id: footer
        anchors { left: parent.left; right: parent.right; top: body.bottom; topMargin: 18; leftMargin: card.pad; rightMargin: card.pad }
        height: Math.max(forwardBtn.implicitHeight, skipBtn.implicitHeight, attachFileBtn.implicitHeight, 32)

        S.TButton {
            id: backBtn
            anchors.verticalCenter: parent.verticalCenter
            visible: card.shown > 0
            variant: "word"
            compact: true
            icon: "arrow_back"
            text: "Back"
            onClicked: card.step = card.shown - 1
        }

        S.TButton {
            id: attachFileBtn
            anchors {
                left: backBtn.visible ? backBtn.right : parent.left
                leftMargin: backBtn.visible ? 8 : 0
                verticalCenter: parent.verticalCenter
            }
            visible: !card.choosing
            variant: card.wantsFileAttachment ? "elevated" : "word"
            compact: true
            muted: !card.wantsFileAttachment
            icon: "attach_file"
            text: card.width < 520 ? "Attach" : "Attach file…"
            onClicked: card.attachFileRequested()
        }

        S.TText {
            anchors { left: attachFileBtn.visible ? attachFileBtn.right : backBtn.right; leftMargin: 10; right: footRow.left; rightMargin: 14; verticalCenter: parent.verticalCenter }
            visible: card.shown > 0 && (footRow.x - (attachFileBtn.visible ? (attachFileBtn.x + attachFileBtn.width) : (backBtn.x + backBtn.width))) > 110
            text: "You chose: " + card.questions.slice(0, card.shown).map(q => {
                const rawTyped = (card.typed[q.question] ?? "").trim();
                const shownTyped = rawTyped.length > 0 ? (q.secret === true ? "••••" : rawTyped) : "";
                return [...(card.picked[q.question] ?? []), shownTyped].filter(x => x.length).join(", ") || "nothing yet";
            }).join(" · ")
            elide: Text.ElideRight
            role: "meta"
            size: 13
            ink: "meta"
        }

        Row {
            id: footRow
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            spacing: 16

            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4

                S.TButton {
                    id: skipBtn
                    anchors.verticalCenter: parent.verticalCenter
                    variant: "word"
                    muted: true
                    text: `Let ${card.agentName} choose`
                    tooltip: card.keyed ? "Skip (Esc)" : ""
                    onClicked: {
                        card.sent = true;
                        card.skipped();
                    }
                }

                S.TText {
                    visible: card.keyed
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Esc"
                    role: "mono"
                    size: 13
                    ink: "faint"
                }
            }

            S.TButton {
                id: forwardBtn
                anchors.verticalCenter: parent.verticalCenter
                variant: card.ready ? "primary" : "subtle"
                pill: true
                enabled: card.ready && !card.sent
                text: card.choosing
                    ? ((card.picked[card.current.question] ?? []).length
                        ? (card.current.verb ? `${card.current.verb} ${(card.picked[card.current.question] ?? []).length}` : "Send")
                        : (card.typed[card.current.question] ?? "").trim().length ? "Send" : "None of these")
                    : (card.last ? "Send answers" : "Next")
                tooltip: card.keyed && card.ready ? "Confirm (Enter)" : ""
                onClicked: card.next()
            }
        }
    }
}
