import QtQuick
import QtQuick.Layouts
import qs.modules.stratum as S

// Editorial 22px prompt with full-width 52px stacked monochrome key-cap rows (zero radio dots).
// Supports both Rust compiler schema (question, mode: single|multi, up to 12 options with key_cap/hint,
// selected_ids, grading: {correct_ids, explanation, citation}, reveal_grading)
// and legacy QML-native schema (prompt, correctKey, explanation, selectedKey, a2uiModel local "selected").
Item {
    id: root

    property string nodeId: ""
    property string questionMeta: ""
    property string scoreMeta: ""
    property string prompt: ""
    property string question: ""
    property string mode: "single"          // "single" | "multi"
    property var options: []
    property string correctKey: ""
    property var grading: null
    property bool revealGrading: true
    property string explanation: ""
    property string citation: ""
    property string wrongExplanation: "Not quite — review the notes or try another option."
    property string selectedKey: ""
    property var selectedIds: []
    property var questions: []
    property bool showNavigation: false
    property bool canPrevious: false
    property bool isLast: false
    property var a2uiModel: null
    property var store: null
    property bool offlineMode: false

    signal optionSelected(string nodeId, string key)
    signal selectionChanged(string nodeId, string optionId, var selectedIds)
    signal choiceSubmitted(string nodeId, var selectedIds, string summaryText)
    signal previousRequested()
    signal nextRequested()
    signal resetRequested()

    property int _localTick: 0
    property var _localSelectedIds: null
    property bool _preferLegacySelected: false
    property bool _inLocalWrite: false
    property string _lastSubmitSummary: ""
    property double _lastSubmitMs: 0
    property bool _submittedMulti: false

    readonly property var questionList: {
        var raw = root.questions;
        if (typeof raw === "string" && raw.length > 0) {
            try { raw = JSON.parse(raw); } catch (e) { raw = []; }
        }
        return Array.isArray(raw) ? raw : [];
    }

    readonly property int resolvedChoiceIndex: {
        var _t = root._localTick;
        var _ls = root.a2uiModel ? root.a2uiModel.localState : null;
        var idx = 0;
        if (root.a2uiModel && typeof root.a2uiModel.getLocal === "function" && root.nodeId.length > 0) {
            var locIdx = root.a2uiModel.getLocal(root.nodeId, "choice_index", undefined);
            if (locIdx !== undefined && locIdx !== null && isFinite(Number(locIdx)))
                idx = Math.floor(Number(locIdx));
        } else if (_ls && root.nodeId.length > 0 && _ls[root.nodeId] && isFinite(Number(_ls[root.nodeId].choice_index))) {
            idx = Math.floor(Number(_ls[root.nodeId].choice_index));
        }
        if (root.questionList.length > 0)
            return Math.max(0, Math.min(root.questionList.length - 1, idx));
        return Math.max(0, idx);
    }

    readonly property var activeQuestionObj: {
        var qs = root.questionList;
        if (qs.length === 0) return null;
        var item = qs[root.resolvedChoiceIndex];
        return (item && typeof item === "object") ? item : null;
    }

    readonly property bool resolvedCanPrevious: {
        var _t = root._localTick;
        var _ls = root.a2uiModel ? root.a2uiModel.localState : null;
        if (root.a2uiModel && typeof root.a2uiModel.getLocal === "function" && root.nodeId.length > 0) {
            var locPrev = root.a2uiModel.getLocal(root.nodeId, "can_previous", undefined);
            if (locPrev !== undefined && locPrev !== null)
                return Boolean(locPrev);
        } else if (_ls && root.nodeId.length > 0 && _ls[root.nodeId] && _ls[root.nodeId].can_previous !== undefined) {
            return Boolean(_ls[root.nodeId].can_previous);
        }
        if (root.questionList.length > 0)
            return root.resolvedChoiceIndex > 0;
        return root.canPrevious;
    }

    readonly property bool resolvedIsLast: {
        var _t = root._localTick;
        var _ls = root.a2uiModel ? root.a2uiModel.localState : null;
        if (root.a2uiModel && typeof root.a2uiModel.getLocal === "function" && root.nodeId.length > 0) {
            var locLast = root.a2uiModel.getLocal(root.nodeId, "is_last", undefined);
            if (locLast !== undefined && locLast !== null)
                return Boolean(locLast);
        } else if (_ls && root.nodeId.length > 0 && _ls[root.nodeId] && _ls[root.nodeId].is_last !== undefined) {
            return Boolean(_ls[root.nodeId].is_last);
        }
        if (root.questionList.length > 0)
            return root.resolvedChoiceIndex >= (root.questionList.length - 1);
        return root.isLast;
    }

    readonly property bool resolvedShowNavigation: root.showNavigation || root.questionList.length > 1

    readonly property bool multiMode: {
        var aq = root.activeQuestionObj;
        var m = String((aq && aq.mode !== undefined) ? aq.mode : (root.mode ?? "single")).trim().toLowerCase();
        return m === "multi" || m === "multiple";
    }

    readonly property string resolvedPrompt: {
        var aq = root.activeQuestionObj;
        if (aq) {
            var qStr = String(aq.question ?? aq.prompt ?? aq.title ?? "").trim();
            if (qStr.length > 0) return qStr;
        }
        return root.question.length > 0 ? root.question : root.prompt;
    }

    readonly property string resolvedQuestionMeta: {
        var aq = root.activeQuestionObj;
        if (aq) {
            var qm = String(aq.questionMeta ?? aq.question_meta ?? "").trim();
            if (qm.length > 0) return qm;
        }
        if (root.questionMeta.length > 0) return root.questionMeta;
        if (root.questionList.length > 1)
            return "Question " + (root.resolvedChoiceIndex + 1) + " of " + root.questionList.length + (root.multiMode ? " · Select all that apply" : "");
        return root.multiMode ? "Select all that apply" : "";
    }

    readonly property var choiceOptions: {
        var aq = root.activeQuestionObj;
        var raw = (aq && (aq.options !== undefined || aq.choices !== undefined))
            ? (aq.options ?? aq.choices)
            : root.options;
        if (typeof raw === "string" && raw.length > 0) {
            try { raw = JSON.parse(raw); } catch (e) { raw = []; }
        }
        var out = [];
        var letters = ["A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K", "L"];
        if (raw && typeof raw.count === "number" && typeof raw.get === "function") {
            var n = Math.min(12, raw.count);
            for (var i = 0; i < n; i++) {
                var item = raw.get(i) || {};
                var fallbackL = letters[i] || String(i + 1);
                var oid = String(item.id ?? item.key ?? item.k ?? fallbackL);
                var cap = String(item.key_cap ?? item.keyCap ?? item.key ?? item.k ?? fallbackL);
                out.push({
                    id: oid,
                    key: cap,
                    label: String(item.label ?? item.text ?? ""),
                    hint: String(item.hint ?? "")
                });
            }
        } else if (Array.isArray(raw)) {
            var m = Math.min(12, raw.length);
            for (var j = 0; j < m; j++) {
                var o = raw[j];
                var fallbackM = letters[j] || String(j + 1);
                if (o !== null && typeof o === "object") {
                    var oid2 = String(o.id ?? o.key ?? o.k ?? fallbackM);
                    var cap2 = String(o.key_cap ?? o.keyCap ?? o.key ?? o.k ?? fallbackM);
                    out.push({
                        id: oid2,
                        key: cap2,
                        label: String(o.label ?? o.text ?? ""),
                        hint: String(o.hint ?? "")
                    });
                } else {
                    out.push({ id: fallbackM, key: fallbackM, label: String(o ?? ""), hint: "" });
                }
            }
        }
        return out;
    }

    readonly property var resolvedGrading: {
        var aq = root.activeQuestionObj;
        var g = (aq && aq.grading !== undefined) ? aq.grading : root.grading;
        if (typeof g === "string" && g.length > 0) {
            try { g = JSON.parse(g); } catch (e) { g = null; }
        }
        return (g && typeof g === "object") ? g : null;
    }

    readonly property var resolvedCorrectIds: {
        var g = root.resolvedGrading;
        if (g && Array.isArray(g.correct_ids) && g.correct_ids.length > 0) {
            var arr = [];
            for (var i = 0; i < g.correct_ids.length; i++) {
                var s = String(g.correct_ids[i] ?? "").trim();
                if (s.length > 0) arr.push(s);
            }
            if (arr.length > 0) return arr;
        }
        var aq = root.activeQuestionObj;
        if (aq) {
            var aqKey = String(aq.correctKey ?? aq.correct ?? "").trim();
            if (aqKey.length > 0) return [aqKey];
        }
        if (root.correctKey.length > 0) return [root.correctKey];
        return [];
    }

    readonly property string resolvedExplanation: {
        var g = root.resolvedGrading;
        if (g && g.explanation !== undefined && g.explanation !== null && String(g.explanation).length > 0) {
            return String(g.explanation);
        }
        var aq = root.activeQuestionObj;
        if (aq) {
            var aqExp = String(aq.explanation ?? aq.explain ?? "").trim();
            if (aqExp.length > 0) return aqExp;
        }
        return root.explanation;
    }

    readonly property string resolvedCitation: {
        var g = root.resolvedGrading;
        if (g && g.citation !== undefined && g.citation !== null && String(g.citation).length > 0) {
            return String(g.citation);
        }
        var aq = root.activeQuestionObj;
        if (aq && aq.citation !== undefined && aq.citation !== null && String(aq.citation).length > 0) {
            return String(aq.citation);
        }
        return root.citation;
    }

    function _normalizeIdArray(raw) {
        var parsed = raw;
        if (typeof parsed === "string" && parsed.length > 0) {
            try { parsed = JSON.parse(parsed); } catch (e) { parsed = []; }
        }
        var out = [];
        if (Array.isArray(parsed)) {
            for (var i = 0; i < parsed.length; i++) {
                var s = String(parsed[i] ?? "").trim();
                if (s.length > 0 && out.indexOf(s) < 0) out.push(s);
            }
        }
        return out;
    }

    readonly property var currentSelectedIds: {
        var _tick = root._localTick;
        var _reactiveMap = root.a2uiModel ? root.a2uiModel.localState : null;
        if (root.a2uiModel && typeof root.a2uiModel.getLocal === "function" && root.nodeId.length > 0) {
            var leg = root.a2uiModel.getLocal(root.nodeId, "selected", undefined);
            if (root._preferLegacySelected && leg !== undefined && leg !== null && String(leg).length > 0) {
                return [String(leg)];
            }
            var sIds = root.a2uiModel.getLocal(root.nodeId, "selected_ids", undefined);
            if (Array.isArray(sIds)) return root._normalizeIdArray(sIds);
            var st = root.a2uiModel.getLocal(root.nodeId, "state", null);
            if (st && typeof st === "object" && Array.isArray(st.selected_ids)) {
                return root._normalizeIdArray(st.selected_ids);
            }
            if (leg !== undefined && leg !== null && String(leg).length > 0) {
                return [String(leg)];
            }
        }
        if (_reactiveMap && root.nodeId.length > 0 && _reactiveMap[root.nodeId]) {
            var nodeLoc = _reactiveMap[root.nodeId];
            if (Array.isArray(nodeLoc.selected_ids)) return root._normalizeIdArray(nodeLoc.selected_ids);
            if (nodeLoc.selected !== undefined && String(nodeLoc.selected).length > 0) {
                return [String(nodeLoc.selected)];
            }
        }
        if (Array.isArray(root._localSelectedIds)) return root._localSelectedIds;
        var propIds = root._normalizeIdArray(root.selectedIds);
        if (propIds.length > 0) return propIds;
        if (root.selectedKey.length > 0) return [root.selectedKey];
        return [];
    }

    readonly property string currentSelected: currentSelectedIds.length > 0 ? String(currentSelectedIds[0]) : ""
    readonly property bool hasSelection: currentSelectedIds.length > 0
    readonly property bool hasAnswerKey: resolvedCorrectIds.length > 0
    readonly property bool showGradingFeedback: hasSelection && hasAnswerKey && root.revealGrading && (!root.multiMode || root._submittedMulti)

    readonly property bool isCorrect: {
        if (!hasSelection || !hasAnswerKey) return false;
        var sel = root.currentSelectedIds;
        var cor = root.resolvedCorrectIds;
        if (root.multiMode) {
            if (sel.length !== cor.length) return false;
            for (var i = 0; i < sel.length; i++) {
                if (cor.indexOf(sel[i]) < 0) return false;
            }
            return true;
        }
        return sel.length === 1 && cor.indexOf(sel[0]) >= 0;
    }

    function isOptionSelected(optId, optKey) {
        var sel = root.currentSelectedIds;
        if (optId.length > 0 && sel.indexOf(optId) >= 0) return true;
        if (optKey.length > 0 && optKey === optId && sel.indexOf(optKey) >= 0) return true;
        return false;
    }

    function isOptionCorrect(optId, optKey) {
        var cor = root.resolvedCorrectIds;
        if (optId.length > 0 && cor.indexOf(optId) >= 0) return true;
        if (optKey.length > 0 && cor.indexOf(optKey) >= 0) return true;
        return false;
    }

    function _labelsForIds(ids) {
        var opts = root.choiceOptions;
        var out = [];
        for (var i = 0; i < ids.length; i++) {
            var want = String(ids[i] ?? "");
            var matched = "";
            for (var j = 0; j < opts.length; j++) {
                if (opts[j].id === want || opts[j].key === want) {
                    matched = String(opts[j].label ?? "").trim() || want;
                    break;
                }
            }
            out.push(matched.length > 0 ? matched : want);
        }
        return out;
    }

    function _emitChoiceSubmit(ids) {
        if (!Array.isArray(ids) || ids.length === 0) return;
        var summary = root._labelsForIds(ids).join(", ").trim();
        if (summary.length === 0) return;
        var now = Date.now();
        if (summary === root._lastSubmitSummary && (now - root._lastSubmitMs) < 800) return;
        root._lastSubmitSummary = summary;
        root._lastSubmitMs = now;
        if (root.multiMode) root._submittedMulti = true;
        root.choiceSubmitted(root.nodeId, ids, summary);
    }

    function selectOption(idOrKey) {
        var raw = String(idOrKey ?? "").trim();
        if (!raw.length) return;

        // Resolve canonical option id (accepts either option.id or option.key_cap/key for backward compat).
        var targetId = raw;
        var opts = root.choiceOptions;
        var matchedById = false;
        for (var i = 0; i < opts.length; i++) {
            if (opts[i].id === raw) {
                matchedById = true;
                break;
            }
        }
        if (!matchedById) {
            for (var j = 0; j < opts.length; j++) {
                if (opts[j].key === raw) {
                    targetId = opts[j].id;
                    break;
                }
            }
        }

        var nextIds = [];
        if (root.multiMode) {
            var cur = root.currentSelectedIds;
            var existed = false;
            for (var k = 0; k < cur.length; k++) {
                if (cur[k] === targetId) {
                    existed = true;
                } else {
                    nextIds.push(cur[k]);
                }
            }
            if (!existed) nextIds.push(targetId);
        } else {
            nextIds = [targetId];
        }

        var primaryVal = nextIds.length > 0 ? nextIds[0] : "";
        root._localSelectedIds = nextIds;
        root._preferLegacySelected = false;
        root._submittedMulti = false;
        root.selectedKey = primaryVal;

        if (root.a2uiModel && typeof root.a2uiModel.setLocal === "function" && root.nodeId.length > 0) {
            root._inLocalWrite = true;
            root.a2uiModel.setLocal(root.nodeId, "selected_ids", nextIds);
            root.a2uiModel.setLocal(root.nodeId, "selected", primaryVal);
            root._inLocalWrite = false;
        }
        root._localTick++;
        root.optionSelected(root.nodeId, primaryVal.length > 0 ? primaryVal : targetId);
        root.selectionChanged(root.nodeId, targetId, nextIds);
        if (!S.DS.reduceMotion) scorePulse.restart();
        // Conversational single-choice pickers (no answer key) send the user's pick straight to the assistant when online.
        if (!root.offlineMode && !root.hasAnswerKey && !root.multiMode && nextIds.length > 0) {
            root._emitChoiceSubmit(nextIds);
        }
    }

    function handleKeyCapEvent(event) {
        if (!event || event.isAutoRepeat) return false;
        if ((event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) !== 0) return false;
        var keyChar = String(event.text ?? "").trim().toLowerCase();
        if (keyChar.length !== 1) {
            if (event.key >= Qt.Key_0 && event.key <= Qt.Key_9) {
                keyChar = String.fromCharCode(48 + (event.key - Qt.Key_0));
            } else if (event.key >= Qt.Key_A && event.key <= Qt.Key_Z) {
                keyChar = String.fromCharCode(97 + (event.key - Qt.Key_A));
            }
        }
        if (keyChar.length !== 1) return false;
        var opts = root.choiceOptions;
        for (var i = 0; i < opts.length; i++) {
            var cap = String(opts[i].key ?? "").trim().toLowerCase();
            if (cap === keyChar) {
                root.selectOption(opts[i].id);
                return true;
            }
        }
        return false;
    }

    Keys.onPressed: event => {
        if (root.handleKeyCapEvent(event)) {
            event.accepted = true;
        }
    }

    Connections {
        target: root.a2uiModel
        ignoreUnknownSignals: true
        function onLocalStateUpdated(nid, k) {
            if (root._inLocalWrite) return;
            if (nid && nid !== root.nodeId) return;
            var keyStr = String(k ?? "");
            if (keyStr === "selected") {
                root._localSelectedIds = null;
                root._preferLegacySelected = true;
            } else if (keyStr === "selected_ids" || keyStr === "state") {
                root._localSelectedIds = null;
                root._preferLegacySelected = false;
            } else if (keyStr === "choice_index") {
                root._localSelectedIds = null;
                root._submittedMulti = false;
            }
            root._localTick++;
        }
    }

    implicitWidth: parent ? parent.width : 640
    implicitHeight: col.implicitHeight

    ColumnLayout {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 18

        RowLayout {
            visible: root.resolvedQuestionMeta.length > 0 || root.scoreMeta.length > 0
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            spacing: 12

            S.TText {
                visible: root.resolvedQuestionMeta.length > 0
                Layout.fillWidth: true
                text: root.resolvedQuestionMeta
                role: "meta"
                size: 13
                wght: 450
                ink: "meta"
                tabular: true
            }

            Item {
                visible: root.scoreMeta.length > 0
                implicitWidth: scoreLbl.implicitWidth + 10
                implicitHeight: scoreLbl.implicitHeight + 4

                Rectangle {
                    id: scoreImpact
                    anchors.fill: parent
                    radius: S.DS.rChip
                    color: Qt.alpha(S.DS.accent, 0.24)
                    opacity: 0.0

                    SequentialAnimation {
                        id: scorePulse
                        PauseAnimation { duration: S.DS.dur(36) }
                        PropertyAction { target: scoreImpact; property: "opacity"; value: 1.0 }
                        NumberAnimation {
                            target: scoreImpact
                            property: "opacity"
                            from: 1.0
                            to: 0.0
                            duration: S.DS.dur(110)
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: S.DS.easeArrive
                        }
                    }
                }

                S.TText {
                    id: scoreLbl
                    anchors.centerIn: parent
                    text: root.scoreMeta
                    role: "meta"
                    size: 13
                    wght: 560
                    ink: "main"
                    tabular: true
                }
            }
        }

        S.TText {
            visible: root.resolvedPrompt.length > 0
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            text: root.resolvedPrompt
            role: "section"
            size: 22
            wght: 540
            ink: "main"
            wrapMode: Text.WordWrap
            lineHeight: 1.38
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6

            Repeater {
                model: root.choiceOptions

                Item {
                    id: choiceRow
                    required property var modelData
                    required property int index

                    readonly property string optId: String(modelData.id ?? "")
                    readonly property string optKey: String(modelData.key ?? "")
                    readonly property string optLabel: String(modelData.label ?? "")
                    readonly property string optHint: String(modelData.hint ?? "")
                    readonly property bool picked: {
                        var _t = root._localTick;
                        return root.isOptionSelected(optId, optKey);
                    }
                    readonly property bool optRight: root.isOptionCorrect(optId, optKey)
                    readonly property string verdictText: (picked && root.showGradingFeedback)
                        ? (optRight ? "Correct" : "Try again")
                        : ""

                    Layout.fillWidth: true
                    implicitHeight: Math.max(
                        Math.round(52 * Math.max(1.0, S.DS.fontScale)),
                        choiceLabelCol.implicitHeight + 20
                    )

                    activeFocusOnTab: visible
                    Accessible.role: Accessible.Button
                    Accessible.name: optKey + ". " + optLabel

                    Keys.onReturnPressed: event => { root.selectOption(choiceRow.optId); event.accepted = true; }
                    Keys.onEnterPressed: event => { root.selectOption(choiceRow.optId); event.accepted = true; }
                    Keys.onPressed: event => {
                        if (event.key === Qt.Key_Space && !event.isAutoRepeat) {
                            root.selectOption(choiceRow.optId);
                            event.accepted = true;
                            return;
                        }
                        if (root.handleKeyCapEvent(event)) {
                            event.accepted = true;
                        }
                    }

                    scale: rowMa.pressed ? 0.985 : 1.0
                    Behavior on scale {
                        NumberAnimation {
                            duration: rowMa.pressed ? 0 : S.DS.dur(S.DS.msPress)
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: S.DS.easeArrive
                        }
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: 9
                        color: rowMa.pressed ? S.DS.washActive : (choiceRow.picked ? S.DS.washActive : S.DS.washHover)
                        opacity: (choiceRow.picked || rowMa.containsMouse || choiceRow.activeFocus) ? 1.0 : 0.0
                        visible: opacity > 0.005
                        Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                    }

                    S.TFocusRing {
                        shown: choiceRow.activeFocus
                        corner: 9
                        outset: 0
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        spacing: 16

                        Rectangle {
                            Layout.minimumWidth: 28
                            Layout.preferredWidth: Math.max(28, keyCapLbl.implicitWidth + 12)
                            Layout.preferredHeight: 28
                            Layout.alignment: Qt.AlignVCenter
                            radius: S.DS.rControl
                            color: choiceRow.picked ? S.DS.accent : S.DS.washSubtle

                            S.TText {
                                id: keyCapLbl
                                anchors.centerIn: parent
                                anchors.verticalCenterOffset: opticalDy
                                opticalCenter: true
                                text: choiceRow.optKey
                                role: "meta"
                                size: 13
                                wght: 600
                                ink: choiceRow.picked ? "onAccent" : "sec"
                            }
                        }

                        ColumnLayout {
                            id: choiceLabelCol
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            spacing: 2

                            S.TText {
                                id: choiceText
                                Layout.fillWidth: true
                                text: choiceRow.optLabel
                                role: "row"
                                size: 15
                                wght: 480
                                ink: (choiceRow.picked || rowMa.containsMouse) ? "main" : "sec"
                                wrapMode: Text.WordWrap
                                lineHeight: 1.4
                            }

                            S.TText {
                                visible: choiceRow.optHint.length > 0
                                Layout.fillWidth: true
                                text: choiceRow.optHint
                                role: "meta"
                                size: 13
                                wght: 430
                                ink: "meta"
                                wrapMode: Text.WordWrap
                                lineHeight: 1.35
                            }
                        }

                        S.TGlyph {
                            visible: root.multiMode && choiceRow.picked && choiceRow.verdictText.length === 0
                            Layout.alignment: Qt.AlignVCenter
                            text: "check"
                            size: 16
                            ink: "main"
                        }

                        S.TText {
                            visible: choiceRow.verdictText.length > 0
                            Layout.alignment: Qt.AlignVCenter
                            text: choiceRow.verdictText
                            role: "meta"
                            size: 13
                            wght: 520
                            ink: choiceRow.optRight ? "success" : "risk"
                        }
                    }

                    MouseArea {
                        id: rowMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onPressed: S.DS.markPointer()
                        onClicked: root.selectOption(choiceRow.optId)
                    }
                }
            }
        }

        ColumnLayout {
            visible: root.showGradingFeedback && (
                (root.isCorrect && root.resolvedExplanation.length > 0)
                || (!root.isCorrect && ((root.resolvedGrading && root.resolvedExplanation.length > 0) || root.wrongExplanation.length > 0))
                || root.resolvedCitation.length > 0
            )
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            spacing: 6

            S.TText {
                readonly property bool useCanonicalExp: root.isCorrect || (root.resolvedGrading !== null && root.resolvedExplanation.length > 0)
                visible: useCanonicalExp ? root.resolvedExplanation.length > 0 : root.wrongExplanation.length > 0
                Layout.fillWidth: true
                text: useCanonicalExp ? root.resolvedExplanation : root.wrongExplanation
                role: "row"
                size: 14
                wght: 430
                ink: useCanonicalExp ? "sec" : "risk"
                wrapMode: Text.WordWrap
                lineHeight: 1.55
            }

            S.TText {
                visible: root.resolvedCitation.length > 0
                Layout.fillWidth: true
                text: root.resolvedCitation
                role: "meta"
                size: 13
                wght: 440
                ink: "meta"
                wrapMode: Text.WordWrap
                lineHeight: 1.4
            }
        }

        RowLayout {
            visible: root.hasAnswerKey && root.multiMode && root.currentSelectedIds.length > 0
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            spacing: 8

            S.TButton {
                variant: root._submittedMulti ? "subtle" : "primary"
                compact: true
                icon: root._submittedMulti ? (root.isCorrect ? "check" : "refresh") : "check_circle"
                text: root._submittedMulti ? (root.isCorrect ? "Correct" : "Checked") : "Check answer"
                enabled: !root._submittedMulti
                onClicked: root._submittedMulti = true
            }

            Item { Layout.fillWidth: true }
        }

        RowLayout {
            visible: !root.hasAnswerKey && root.multiMode && root.currentSelectedIds.length > 0
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            spacing: 8

            S.TButton {
                variant: root._submittedMulti ? "subtle" : "primary"
                compact: true
                icon: root._submittedMulti ? "check" : ""
                text: root._submittedMulti ? (root.offlineMode ? "Saved" : "Sent") : (root.offlineMode ? "Save selection" : "Continue")
                enabled: !root._submittedMulti
                onClicked: root._emitChoiceSubmit(root.currentSelectedIds)
            }

            Item { Layout.fillWidth: true }
        }

        RowLayout {
            visible: root.resolvedShowNavigation
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            spacing: 8

            S.TButton {
                variant: "primary"
                text: root.resolvedIsLast ? "Start over" : "Next question"
                onClicked: {
                    if (root.resolvedIsLast) root.resetRequested();
                    else root.nextRequested();
                }
            }

            S.TButton {
                visible: root.resolvedCanPrevious
                variant: "elevated"
                text: "Previous"
                onClicked: root.previousRequested()
            }

            Item { Layout.fillWidth: true }
        }
    }
}
