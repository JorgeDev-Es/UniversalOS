import QtQuick
import QtQuick.Layouts
import qs.modules.stratum as S

// Closed 10-primitive native kit-v0 declarative UI ListView.
// Dispatches strictly on nodeType across:
//   List, Facts, StepTrack, Checklist, ChoicePrompt, SliderCalc, CompareTable, PrivacyDiff, EntityRow, ActionRow.
// MUST keep reuseItems: false because delegates are heterogeneous.
Item {
    id: root

    property var a2uiModel: null
    property var store: null
    property bool offlineMode: false
    property bool compactColumns: false
    property bool embedded: false
    property bool showActions: true
    property int delegateCreatedCount: 0
    property var _seenNodeIds: ({})

    readonly property alias listView: nodeList

    signal actionTriggered(string nodeId, string actionId, var payload)
    signal entityActivated(string nodeId, string entityId, var objectHandle)
    signal peekRequested(var objectHandle)

    implicitWidth: parent ? parent.width : 640
    implicitHeight: embedded ? nodeList.contentHeight : 420

    function parseJson(raw, fallback) {
        if (typeof raw === "string" && raw.length > 0) {
            try { return JSON.parse(raw); } catch (e) { return fallback; }
        }
        return (raw !== null && raw !== undefined) ? raw : fallback;
    }

    function firstStr() {
        for (var i = 0; i < arguments.length; i++) {
            var v = arguments[i];
            if (v !== undefined && v !== null) {
                var s = String(v);
                if (s.length > 0) return s;
            }
        }
        return "";
    }

    function isValidActionId(raw) {
        var s = String(raw ?? "").trim();
        return s.length > 0 && s.length <= 96 && s.indexOf("..") < 0 && /^[A-Za-z0-9_.-]+$/.test(s);
    }

    function synthesizeHandle(rawHandle, extra, fallbackTitle, fallbackSubtitle) {
        var parsed = parseJson(rawHandle, null);
        if (parsed && typeof parsed === "object" && Object.keys(parsed).length > 0) {
            return parsed;
        }
        var e = (extra && typeof extra === "object") ? extra : {};
        var uri = String(e.uri ?? "").trim();
        if (uri.length === 0) return null;
        var name = firstStr(e.label, e.title, fallbackTitle);
        if (name.length === 0) {
            var cleanPath = uri.replace(/^file:\/\//i, "").split(/[?#]/)[0];
            var slash = cleanPath.lastIndexOf("/");
            name = slash >= 0 ? cleanPath.slice(slash + 1) : cleanPath;
            try { name = decodeURIComponent(name); } catch (err) {}
        }
        var sub = firstStr(e.meta, e.subtitle, fallbackSubtitle);
        return {
            uri: uri,
            rev: String(e.rev ?? ""),
            kind: String(e.kind ?? "file"),
            display_name: name,
            title: name,
            subtitle: sub,
            meta: sub
        };
    }

    function dispatchPeek(handle) {
        root.peekRequested(handle);
        if (root.store && typeof root.store.peekObject === "function" && handle) {
            root.store.peekObject(handle);
        }
    }

    ListView {
        id: nodeList
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: root.embedded ? contentHeight : parent.height
        clip: !root.embedded
        interactive: !root.embedded
        reuseItems: false
        cacheBuffer: 320
        boundsBehavior: Flickable.StopAtBounds
        spacing: 18
        model: root.a2uiModel ? root.a2uiModel.nodes : null

        delegate: Item {
            id: nodeDelegate

            readonly property string nid: root.firstStr(model.nodeId, model.node_id, model.id)
            readonly property string ntype: root.firstStr(model.nodeType, model.type)
            readonly property var extraProps: {
                var p = root.parseJson(model.propsJson ?? model.payloadJson ?? model.fieldsJson ?? model.props ?? model.fields, {});
                return (p && typeof p === "object") ? p : {};
            }
            readonly property string titleText: root.firstStr(model.title, extraProps.title, extraProps.label)
            readonly property string subtitleText: root.firstStr(model.subtitle, extraProps.subtitle)
            readonly property string metaText: root.firstStr(model.meta, extraProps.meta)
            readonly property string promptText: root.firstStr(extraProps.question, extraProps.prompt, model.prompt, model.body)
            readonly property string iconName: root.firstStr(model.icon, extraProps.icon, extraProps.glyph)
            readonly property string besideText: root.firstStr(model.beside, extraProps.beside, extraProps.detail)
            readonly property string trailingVal: root.firstStr(model.trailingText, model.trailing, extraProps.trailingText, extraProps.trailing)
            readonly property bool riskFlag: Boolean(model.riskTone ?? extraProps.riskTone ?? false)
            readonly property bool selectedFlag: Boolean(model.selected ?? extraProps.selected ?? false)
            readonly property bool checkableFlag: Boolean(model.checkable ?? extraProps.checkable ?? false)
            readonly property bool checkedFlag: {
                var _ls = root.a2uiModel ? root.a2uiModel.localState : null;
                if (root.a2uiModel && typeof root.a2uiModel.getLocal === "function" && nid.length > 0) {
                    var loc = root.a2uiModel.getLocal(nid, "checked", undefined);
                    if (loc !== undefined && loc !== null)
                        return Boolean(loc);
                    var st = root.a2uiModel.getLocal(nid, "state", null);
                    if (st && typeof st === "object" && typeof st.checked === "boolean")
                        return st.checked;
                }
                return Boolean(model.checked ?? model.done ?? extraProps.checked ?? false);
            }
            readonly property bool peekableFlag: Boolean(model.peekable ?? extraProps.peekable ?? false)
            readonly property var handleObj: root.synthesizeHandle(
                model.objectHandleJson ?? model.objectHandle ?? extraProps.objectHandle,
                extraProps,
                titleText,
                root.firstStr(metaText, subtitleText)
            )

            width: ListView.view ? ListView.view.width : root.width
            implicitHeight: nodeLoader.implicitHeight
            height: implicitHeight

            Component.onCompleted: {
                root.delegateCreatedCount++;
                if (nid.length > 0) {
                    if (root._seenNodeIds[nid] && root.a2uiModel && root.a2uiModel.delegateRecreations !== undefined) {
                        root.a2uiModel.delegateRecreations = root.a2uiModel.delegateRecreations + 1;
                    }
                    root._seenNodeIds[nid] = true;
                }
            }

            Loader {
                id: nodeLoader
                readonly property var host: nodeDelegate
                anchors.left: parent.left
                anchors.right: parent.right
                sourceComponent: {
                    switch (nodeDelegate.ntype) {
                    case "List":         return listComp;
                    case "Facts":        return factsComp;
                    case "StepTrack":    return stepTrackComp;
                    case "Checklist":    return checklistComp;
                    case "ChoicePrompt": return choicePromptComp;
                    case "SliderCalc":   return sliderCalcComp;
                    case "CompareTable": return compareTableComp;
                    case "PrivacyDiff":  return privacyDiffComp;
                    case "EntityRow":    return entityRowComp;
                    case "ActionRow":    return actionRowComp;
                    default:             return fallbackRowComp;
                    }
                }
            }
        }
    }

    Component {
        id: listComp
        ColumnLayout {
            id: listRoot
            readonly property var h: parent ? parent.host : null
            readonly property var extra: h ? h.extraProps : ({})
            width: parent ? parent.width : 560
            spacing: 6

            ListModel { id: subRows }

            function syncSubRows() {
                var raw = root.parseJson(extra.items ?? extra.rows, []);
                var src = Array.isArray(raw) ? raw : [];
                for (var i = 0; i < src.length; i++) {
                    var it = src[i] || {};
                    var itTitle = root.firstStr(it.title, it.label);
                    var itBeside = root.firstStr(it.beside, it.detail, it.subtitle);
                    var itHandle = root.synthesizeHandle(it.objectHandle, it, itTitle, itBeside);
                    var entry = {
                        eid: String(it.entityId ?? it.id ?? ("sub_" + i)),
                        rowIcon: root.firstStr(it.icon, it.glyph),
                        rowTitle: itTitle,
                        rowBeside: itBeside,
                        rowTrailing: root.firstStr(it.trailingText, it.trailing, it.meta),
                        rowRiskTone: Boolean(it.riskTone ?? (String(it.tone ?? "") === "risk")),
                        rowSelected: Boolean(it.selected ?? false),
                        rowPeekable: Boolean(it.peekable ?? false),
                        handleJson: itHandle ? JSON.stringify(itHandle) : ""
                    };
                    if (i < subRows.count) {
                        var cur = subRows.get(i);
                        for (var k in entry) {
                            if (cur[k] !== entry[k]) subRows.setProperty(i, k, entry[k]);
                        }
                    } else {
                        subRows.append(entry);
                    }
                }
                while (subRows.count > src.length) subRows.remove(subRows.count - 1, 1);
            }

            Component.onCompleted: syncSubRows()
            onExtraChanged: syncSubRows()

            RowLayout {
                visible: h && (h.titleText.length > 0 || h.metaText.length > 0)
                Layout.fillWidth: true
                Layout.leftMargin: 12
                Layout.rightMargin: 12
                spacing: 12

                S.TText {
                    visible: h && h.titleText.length > 0
                    Layout.fillWidth: true
                    text: h ? h.titleText : ""
                    role: "section"
                    size: 16
                    wght: 600
                    ink: "main"
                    elide: Text.ElideRight
                }

                S.TText {
                    visible: h && h.metaText.length > 0
                    text: h ? h.metaText : ""
                    role: "meta"
                    size: 13
                    wght: 450
                    ink: "meta"
                    tabular: true
                }
            }

            ListView {
                Layout.fillWidth: true
                Layout.preferredHeight: contentHeight
                implicitHeight: contentHeight
                interactive: false
                reuseItems: true
                cacheBuffer: 320
                boundsBehavior: Flickable.StopAtBounds
                spacing: 2
                model: subRows

                delegate: Item {
                    id: subDel
                    required property string eid
                    required property string rowIcon
                    required property string rowTitle
                    required property string rowBeside
                    required property string rowTrailing
                    required property bool rowRiskTone
                    required property bool rowSelected
                    required property bool rowPeekable
                    required property string handleJson

                    width: ListView.view ? ListView.view.width : listRoot.width
                    implicitHeight: subRow.implicitHeight
                    height: implicitHeight

                    S.TEntityRow {
                        id: subRow
                        anchors.left: parent.left
                        anchors.right: parent.right
                        entityId: subDel.eid
                        icon: subDel.rowIcon
                        title: subDel.rowTitle
                        beside: subDel.rowBeside
                        trailingText: subDel.rowTrailing
                        riskTone: subDel.rowRiskTone
                        selected: subDel.rowSelected
                        peekable: subDel.rowPeekable
                        objectHandle: root.parseJson(subDel.handleJson, null)
                        compactColumns: root.compactColumns
                        onActivated: root.entityActivated(listRoot.h ? listRoot.h.nid : "", subDel.eid, objectHandle)
                        onPeekRequested: obj => root.dispatchPeek(obj)
                    }
                }
            }
        }
    }

    Component {
        id: factsComp
        A2UIFacts {
            readonly property var h: parent ? parent.host : null
            readonly property var extra: h ? h.extraProps : ({})
            width: parent ? parent.width : 560
            nodeId: h ? h.nid : ""
            title: h ? h.titleText : ""
            meta: h ? h.metaText : ""
            facts: extra.facts ?? extra.items ?? []
            compact: Boolean(extra.compact ?? false)
            alignValueRight: Boolean(extra.alignValueRight ?? false)
            a2uiModel: root.a2uiModel
        }
    }

    Component {
        id: stepTrackComp
        A2UIStepTrack {
            readonly property var h: parent ? parent.host : null
            readonly property var extra: h ? h.extraProps : ({})
            width: parent ? parent.width : 560
            nodeId: h ? h.nid : ""
            title: h ? h.titleText : ""
            meta: h ? h.metaText : ""
            steps: extra.steps ?? extra.items ?? []
            currentIndex: Number(extra.currentIndex ?? -1)
            a2uiModel: root.a2uiModel
        }
    }

    Component {
        id: checklistComp
        A2UIChecklist {
            readonly property var h: parent ? parent.host : null
            readonly property var extra: h ? h.extraProps : ({})
            width: parent ? parent.width : 560
            nodeId: h ? h.nid : ""
            title: (h && h.titleText.length > 0) ? h.titleText : "Open milestones"
            fileLabel: root.firstStr(extra.fileLabel, extra.file_label)
            sourceUri: root.firstStr(extra.source_uri, extra.sourceUri)
            items: extra.items ?? []
            collapseCompleted: extra.collapseCompleted !== undefined
                ? Boolean(extra.collapseCompleted)
                : (extra.collapse_completed !== undefined ? Boolean(extra.collapse_completed) : true)
            showActionsAlways: Boolean(extra.showActionsAlways ?? false)
            compactColumns: root.compactColumns
            a2uiModel: root.a2uiModel
            onItemToggled: (itemId, done) => root.actionTriggered(h ? h.nid : "", "toggle", { item_id: itemId, checked: done })
            onSaveRequested: (nid, snap) => root.actionTriggered(nid, "save", { items: snap })
            onRevertRequested: nid => root.actionTriggered(nid, "revert", ({}))
        }
    }

    Component {
        id: choicePromptComp
        A2UIChoicePrompt {
            readonly property var h: parent ? parent.host : null
            readonly property var extra: h ? h.extraProps : ({})
            width: parent ? parent.width : 560
            nodeId: h ? h.nid : ""
            questionMeta: root.firstStr(extra.questionMeta, extra.question_meta)
            scoreMeta: (h && h.metaText.length > 0) ? h.metaText : root.firstStr(extra.scoreMeta, extra.score_meta)
            question: root.firstStr(extra.question)
            prompt: (h && h.promptText.length > 0) ? h.promptText : (h ? h.titleText : "")
            mode: String(extra.mode ?? "single")
            options: extra.options ?? extra.choices ?? []
            correctKey: root.firstStr(extra.correctKey, extra.correct)
            grading: extra.grading ?? null
            revealGrading: extra.reveal_grading !== undefined
                ? Boolean(extra.reveal_grading)
                : (extra.revealGrading !== undefined ? Boolean(extra.revealGrading) : true)
            explanation: root.firstStr(extra.explanation, extra.explain)
            citation: root.firstStr(extra.citation)
            selectedKey: root.firstStr(extra.selected)
            selectedIds: extra.selected_ids ?? extra.selectedIds ?? []
            questions: extra.questions ?? []
            showNavigation: Boolean(extra.showNavigation ?? false)
            canPrevious: Boolean(extra.canPrevious ?? false)
            isLast: Boolean(extra.isLast ?? false)
            a2uiModel: root.a2uiModel
            store: root.store
            offlineMode: root.offlineMode
            onSelectionChanged: (nid, optId, selIds) => root.actionTriggered(nid, "select", { option_id: optId, selected_ids: selIds })
            onChoiceSubmitted: (nid, selIds, summaryText) => root.actionTriggered(nid, "submit_choice", { selected_ids: selIds, label: summaryText })
            onNextRequested: root.actionTriggered(h ? h.nid : "", "next_choice", null)
            onPreviousRequested: root.actionTriggered(h ? h.nid : "", "prev_choice", null)
            onResetRequested: root.actionTriggered(h ? h.nid : "", "reset_choice", null)
        }
    }

    Component {
        id: sliderCalcComp
        A2UISliderCalc {
            readonly property var h: parent ? parent.host : null
            readonly property var extra: h ? h.extraProps : ({})
            width: parent ? parent.width : 560
            nodeId: h ? h.nid : ""
            artifactId: (root.a2uiModel && root.a2uiModel.artifactId) ? String(root.a2uiModel.artifactId) : ""
            title: h ? h.titleText : ""
            subtitle: h ? h.subtitleText : ""
            controls: extra.controls ?? null
            outputs: extra.outputs ?? null
            sliders: extra.sliders ?? []
            formula: extra.formula ?? null
            totalLabel: String(extra.totalLabel ?? "Estimated total")
            unit: String(extra.unit ?? "SEK")
            installed: Boolean(extra.installed ?? false)
            showActions: root.showActions && (extra.showActions !== undefined ? Boolean(extra.showActions) : true)
            a2uiModel: root.a2uiModel
            store: root.store
            onValueChanged: (sliderKey, newValue) => root.actionTriggered(h ? h.nid : "", "slider", { control_id: sliderKey, value: newValue })
            onInstallRequested: nid => root.actionTriggered(nid, "install_app", null)
            onRemoveRequested: nid => root.actionTriggered(nid, "remove_app", null)
            onExportRequested: (nid, vals) => root.actionTriggered(nid, "export_sheet", vals)
        }
    }

    Component {
        id: compareTableComp
        A2UICompareTable {
            readonly property var h: parent ? parent.host : null
            readonly property var extra: h ? h.extraProps : ({})
            width: parent ? parent.width : 560
            nodeId: h ? h.nid : ""
            title: h ? h.titleText : ""
            meta: h ? h.metaText : ""
            columns: extra.columns ?? extra.headers ?? []
            rows: extra.rows ?? []
            sortable: extra.sortable !== undefined ? Boolean(extra.sortable) : true
            a2uiModel: root.a2uiModel
            store: root.store
            offlineMode: root.offlineMode
            onRowSelected: (rowId, selIds) => {
                if (root.isValidActionId(rowId)) {
                    root.actionTriggered(h ? h.nid : "", "select", { option_id: rowId, selected_ids: selIds });
                }
            }
            onChoiceConfirmed: (nid, rowId, lbl) => root.actionTriggered(nid || (h ? h.nid : ""), "confirm_choice", { row_id: rowId, label: lbl })
        }
    }

    Component {
        id: privacyDiffComp
        A2UIPrivacyDiff {
            readonly property var h: parent ? parent.host : null
            readonly property var extra: h ? h.extraProps : ({})
            width: parent ? parent.width : 560
            nodeId: h ? h.nid : ""
            title: (h && h.titleText.length > 0) ? h.titleText : "Privacy review"
            summary: root.firstStr(extra.summary)
            warningLine: root.firstStr(extra.warning_line, extra.warningLine)
            destination: root.firstStr(extra.destination)
            recipientCanonical: root.firstStr(extra.recipient_canonical, extra.recipientCanonical)
            level: String(extra.level ?? extra.taint ?? "clean")
            fields: extra.fields ?? []
            a2uiModel: root.a2uiModel
        }
    }

    Component {
        id: entityRowComp
        S.TEntityRow {
            readonly property var h: parent ? parent.host : null
            readonly property var extra: h ? h.extraProps : ({})
            width: parent ? parent.width : 560
            entityId: h ? h.nid : ""
            icon: root.firstStr(extra.glyph, h ? h.iconName : "")
            title: root.firstStr(extra.label, h ? h.titleText : "")
            beside: root.firstStr(h ? h.besideText : "", extra.meta, h ? h.subtitleText : "")
            trailingText: root.firstStr(h ? h.trailingVal : "", extra.trust_label)
            riskTone: (h ? h.riskFlag : false) || String(extra.trust_tone ?? "") === "risk"
            selected: h ? h.selectedFlag : false
            checkable: h ? h.checkableFlag : false
            checked: h ? h.checkedFlag : false
            peekable: h ? h.peekableFlag : false
            objectHandle: h ? h.handleObj : null
            compactColumns: root.compactColumns
            onActivated: root.entityActivated(h ? h.nid : "", h ? h.nid : "", h ? h.handleObj : null)
            onPeekRequested: obj => root.dispatchPeek(obj)
            onToggled: chk => {
                if (h && root.a2uiModel && typeof root.a2uiModel.setLocal === "function") {
                    root.a2uiModel.setLocal(h.nid, "checked", chk);
                }
                root.actionTriggered(h ? h.nid : "", "toggle_entity", { checked: chk });
            }
        }
    }

    Component {
        id: actionRowComp
        Flow {
            id: actFlow
            readonly property var h: parent ? parent.host : null
            readonly property var extra: h ? h.extraProps : ({})
            readonly property var actionSpecs: {
                var raw = root.parseJson(extra.actions ?? extra.moves ?? extra.buttons, []);
                return Array.isArray(raw) ? raw.slice(0, 6) : [];
            }

            width: parent ? parent.width : 560
            leftPadding: 12
            rightPadding: 12
            spacing: 8

            Component {
                id: holdActionComp
                S.THoldAction {
                    readonly property var spec: parent ? parent.specObj : ({})
                    text: String(spec.label ?? spec.text ?? "")
                    riskHint: root.firstStr(spec.risk_note, spec.riskHint, spec.canonical_target_display)
                    enabled: spec.enabled !== undefined ? Boolean(spec.enabled) : true
                    onConfirmed: root.actionTriggered(actFlow.h ? actFlow.h.nid : "", String(spec.id ?? spec.actionId ?? ""), spec)
                }
            }

            Component {
                id: stdButtonComp
                S.TButton {
                    readonly property var spec: parent ? parent.specObj : ({})
                    readonly property string r: String(spec.risk ?? "reads").trim().toLowerCase()
                    readonly property string st: String(spec.style ?? "").trim().toLowerCase()
                    text: String(spec.label ?? spec.text ?? "")
                    icon: String(spec.icon ?? "")
                    variant: String(spec.variant ?? ((st === "primary" || r === "changes") ? "primary" : "elevated"))
                    enabled: spec.enabled !== undefined ? Boolean(spec.enabled) : true
                    onClicked: root.actionTriggered(actFlow.h ? actFlow.h.nid : "", String(spec.id ?? spec.actionId ?? ""), spec)
                }
            }

            Repeater {
                model: actFlow.actionSpecs

                Loader {
                    required property var modelData
                    readonly property var specObj: modelData || ({})
                    readonly property string specStyle: String(specObj.style ?? "").trim().toLowerCase()
                    readonly property string specRisk: String(specObj.risk ?? "reads").trim().toLowerCase()
                    // INV-6: destructive/external/hold actions ALWAYS render S.THoldAction.
                    readonly property bool requiresHold: specStyle === "hold"
                        || specRisk === "removes"
                        || specRisk === "outside"
                        || specRisk === "irreversible"
                    sourceComponent: requiresHold ? holdActionComp : stdButtonComp
                }
            }
        }
    }

    Component {
        id: fallbackRowComp
        S.TEntityRow {
            readonly property var h: parent ? parent.host : null
            width: parent ? parent.width : 560
            entityId: h ? h.nid : ""
            icon: h ? h.iconName : "description"
            title: h ? h.titleText : ""
            beside: h ? h.besideText : ""
            trailingText: h ? h.trailingVal : ""
            compactColumns: root.compactColumns
            onActivated: root.entityActivated(h ? h.nid : "", h ? h.nid : "", h ? h.handleObj : null)
        }
    }
}
