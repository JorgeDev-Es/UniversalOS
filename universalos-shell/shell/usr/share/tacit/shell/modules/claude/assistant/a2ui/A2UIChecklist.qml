import QtQuick
import QtQuick.Layouts
import qs.modules.stratum as S

// Interactive checklist with collapsed "N completed" disclosure (zero strikethrough clutter at rest)
// and explicit Save to file / Revert actions when dirty (kit-v0 A2UI primitive: Checklist).
// Supports both Rust compiler schema (source_uri, collapse_completed, items[].meta/checked,
// SetLocalState checked.<id>/dirty/reverted) and legacy QML-native schema (fileLabel, due, doneMap).
Item {
    id: root

    property string nodeId: ""
    property string title: "Open milestones"
    property string fileLabel: ""
    property string sourceUri: ""
    property var items: []
    property bool collapseCompleted: true
    property bool showActionsAlways: false
    property bool compactColumns: false
    property var a2uiModel: null

    signal itemToggled(string itemId, bool done)
    signal saveRequested(string nodeId, var snapshot)
    signal revertRequested(string nodeId)

    property var _savedDoneMap: ({})
    property var _localDoneMap: ({})
    property var _pendingSavedMap: null
    property bool _expandedCompleted: false
    property bool _saving: false
    property bool _inLocalWrite: false
    property string _savedNotice: ""
    property int _rev: 0

    readonly property string resolvedFileLabel: {
        if (root.fileLabel.length > 0) return root.fileLabel;
        if (root.sourceUri.length === 0) return "";
        var cleaned = root.sourceUri.replace(/^file:\/\//i, "").split(/[?#]/)[0];
        var slash = cleaned.lastIndexOf("/");
        var base = slash >= 0 ? cleaned.slice(slash + 1) : cleaned;
        try { base = decodeURIComponent(base); } catch (e) {}
        return base;
    }

    readonly property bool expandedCompleted: {
        var _r = root._rev;
        if (root.a2uiModel && typeof root.a2uiModel.getLocal === "function" && root.nodeId.length > 0) {
            var v = root.a2uiModel.getLocal(root.nodeId, "expandedCompleted", undefined);
            if (v !== undefined) return Boolean(v);
        }
        return root._expandedCompleted;
    }

    readonly property int openCount: openModel.count
    readonly property int completedCount: doneModel.count
    property bool dirty: false

    function recomputeDirty(src) {
        var list = Array.isArray(src) ? src : normalizeItems();
        var isDirty = false;
        for (var i = 0; i < list.length; i++) {
            var it = list[i];
            var cur = effectiveDone(it.id, it.done);
            var saved = (root._savedDoneMap && root._savedDoneMap[it.id] !== undefined)
                ? Boolean(root._savedDoneMap[it.id])
                : Boolean(it.done);
            if (cur !== saved) {
                isDirty = true;
                break;
            }
        }
        if (root.dirty !== isDirty) root.dirty = isDirty;
    }

    readonly property bool hasSourceFile: root.sourceUri.trim().length > 0

    readonly property string headerMeta: {
        if (root.hasSourceFile && root._saving) return "Saving…";
        if (root.hasSourceFile && root.dirty) return "Unsaved changes";
        if (root.hasSourceFile && root._savedNotice.length > 0) return root._savedNotice;
        return root.openCount + " remaining";
    }

    implicitWidth: parent ? parent.width : 560
    implicitHeight: col.implicitHeight

    ListModel { id: openModel }
    ListModel { id: doneModel }

    // Non-repeating safety guard: if backend rejects save (no SetLocalState dirty=false arrives),
    // leave dirty=true instead of getting stuck in "Saving…" or falsely showing "Saved".
    Timer {
        id: saveGuardTimer
        interval: 4500
        repeat: false
        onTriggered: {
            if (root._saving) {
                root._saving = false;
                root._pendingSavedMap = null;
                root._rev++;
            }
        }
    }

    function normalizeItems() {
        var raw = root.items;
        if (typeof raw === "string" && raw.length > 0) {
            try { raw = JSON.parse(raw); } catch (e) { raw = []; }
        }
        var out = [];
        if (raw && typeof raw.count === "number" && typeof raw.get === "function") {
            for (var i = 0; i < raw.count; i++) {
                var r = raw.get(i) || {};
                out.push({
                    id: String(r.id ?? ("item_" + i)),
                    title: String(r.title ?? r.label ?? ""),
                    due: String(r.due ?? r.meta ?? r.trailing ?? r.trailingText ?? ""),
                    done: Boolean(r.done ?? r.checked ?? false)
                });
            }
        } else if (Array.isArray(raw)) {
            for (var j = 0; j < raw.length; j++) {
                var o = raw[j] || {};
                out.push({
                    id: String(o.id ?? ("item_" + j)),
                    title: String(o.title ?? o.label ?? ""),
                    due: String(o.due ?? o.meta ?? o.trailing ?? o.trailingText ?? ""),
                    done: Boolean(o.done ?? o.checked ?? false)
                });
            }
        }
        return out;
    }

    function effectiveDone(itemId, fallbackDone) {
        if (root.a2uiModel && typeof root.a2uiModel.getLocal === "function" && root.nodeId.length > 0) {
            var ck = root.a2uiModel.getLocal(root.nodeId, "checked." + itemId, undefined);
            if (ck !== undefined && ck !== null) return Boolean(ck);
            var dm = root.a2uiModel.getLocal(root.nodeId, "doneMap", null);
            if (dm && dm[itemId] !== undefined) return Boolean(dm[itemId]);
            var st = root.a2uiModel.getLocal(root.nodeId, "state", null);
            if (st && st.checked && st.checked[itemId] !== undefined) return Boolean(st.checked[itemId]);
        }
        if (root._localDoneMap && root._localDoneMap[itemId] !== undefined) {
            return Boolean(root._localDoneMap[itemId]);
        }
        return Boolean(fallbackDone);
    }

    function syncModels(resetSaved) {
        var src = normalizeItems();
        if (resetSaved) {
            var sm = {};
            for (var s = 0; s < src.length; s++) sm[src[s].id] = Boolean(src[s].done);
            root._savedDoneMap = sm;
            if (root._saving) {
                saveGuardTimer.stop();
                root._saving = false;
                root._pendingSavedMap = null;
            }
        }
        var openArr = [];
        var doneArr = [];
        for (var i = 0; i < src.length; i++) {
            var it = src[i];
            var isDone = effectiveDone(it.id, it.done);
            var rowObj = {
                itemId: it.id,
                rowTitle: it.title,
                rowDue: isDone ? "Done" : it.due,
                rowDone: isDone
            };
            if (isDone && root.collapseCompleted) doneArr.push(rowObj);
            else openArr.push(rowObj);
        }
        patchListModel(openModel, openArr);
        patchListModel(doneModel, doneArr);
        recomputeDirty(src);
        root._rev++;
    }

    function patchListModel(lm, arr) {
        for (var i = 0; i < arr.length; i++) {
            var entry = arr[i];
            if (i < lm.count) {
                var cur = lm.get(i);
                if (cur.itemId !== entry.itemId) lm.setProperty(i, "itemId", entry.itemId);
                if (cur.rowTitle !== entry.rowTitle) lm.setProperty(i, "rowTitle", entry.rowTitle);
                if (cur.rowDue !== entry.rowDue) lm.setProperty(i, "rowDue", entry.rowDue);
                if (cur.rowDone !== entry.rowDone) lm.setProperty(i, "rowDone", entry.rowDone);
            } else {
                lm.append(entry);
            }
        }
        while (lm.count > arr.length) {
            lm.remove(lm.count - 1, 1);
        }
    }

    function toggleItem(itemId) {
        var src = normalizeItems();
        var nextMap = {};
        var baseMap = (root.a2uiModel && typeof root.a2uiModel.getLocal === "function" && root.nodeId.length > 0)
            ? (root.a2uiModel.getLocal(root.nodeId, "doneMap", null) || root._localDoneMap)
            : root._localDoneMap;
        for (var k in baseMap) nextMap[k] = baseMap[k];

        var nextVal = true;
        for (var i = 0; i < src.length; i++) {
            if (src[i].id === itemId) {
                nextVal = !effectiveDone(itemId, src[i].done);
                break;
            }
        }
        nextMap[itemId] = nextVal;
        root._localDoneMap = nextMap;
        root._saving = false;
        root._pendingSavedMap = null;
        root._savedNotice = "";
        saveGuardTimer.stop();
        if (root.a2uiModel && typeof root.a2uiModel.setLocal === "function" && root.nodeId.length > 0) {
            root._inLocalWrite = true;
            root.a2uiModel.setLocal(root.nodeId, "checked." + itemId, nextVal);
            root.a2uiModel.setLocal(root.nodeId, "doneMap", nextMap);
            root._inLocalWrite = false;
        }
        syncModels(false);
        root.itemToggled(itemId, nextVal);
        if (!S.DS.reduceMotion) metaPulse.restart();
    }

    function toggleCompletedDisclosure() {
        var next = !root.expandedCompleted;
        root._expandedCompleted = next;
        if (root.a2uiModel && typeof root.a2uiModel.setLocal === "function" && root.nodeId.length > 0) {
            root._inLocalWrite = true;
            root.a2uiModel.setLocal(root.nodeId, "expandedCompleted", next);
            root._inLocalWrite = false;
        }
        root._rev++;
    }

    function _commitSaveConfirmed() {
        saveGuardTimer.stop();
        var src = normalizeItems();
        var sm = {};
        if (root._pendingSavedMap) {
            for (var pk in root._pendingSavedMap) sm[pk] = Boolean(root._pendingSavedMap[pk]);
        } else {
            for (var i = 0; i < src.length; i++) {
                sm[src[i].id] = effectiveDone(src[i].id, src[i].done);
            }
        }
        root._savedDoneMap = sm;
        root._pendingSavedMap = null;
        root._saving = false;
        root._savedNotice = "Saved";
        root.dirty = false;
        root._rev++;
        if (!S.DS.reduceMotion) metaPulse.restart();
    }

    function _applyLocalRevert() {
        saveGuardTimer.stop();
        var src = normalizeItems();
        var restored = {};
        for (var i = 0; i < src.length; i++) {
            var id = src[i].id;
            restored[id] = (root._savedDoneMap && root._savedDoneMap[id] !== undefined)
                ? Boolean(root._savedDoneMap[id])
                : Boolean(src[i].done);
        }
        root._localDoneMap = restored;
        root._saving = false;
        root._pendingSavedMap = null;
        root._savedNotice = "";
        if (root.a2uiModel && typeof root.a2uiModel.setLocal === "function" && root.nodeId.length > 0) {
            root._inLocalWrite = true;
            root.a2uiModel.setLocal(root.nodeId, "doneMap", restored);
            for (var r = 0; r < src.length; r++) {
                root.a2uiModel.setLocal(root.nodeId, "checked." + src[r].id, restored[src[r].id]);
            }
            root._inLocalWrite = false;
        }
        syncModels(false);
    }

    function save() {
        var src = normalizeItems();
        var snap = [];
        var sm = {};
        for (var i = 0; i < src.length; i++) {
            var isDone = effectiveDone(src[i].id, src[i].done);
            sm[src[i].id] = isDone;
            snap.push({ id: src[i].id, title: src[i].title, due: src[i].due, done: isDone });
        }
        // Do NOT claim "Saved" optimistically before backend confirms via SetLocalState(dirty=false).
        root._pendingSavedMap = sm;
        root._saving = true;
        root._savedNotice = "";
        root._rev++;
        saveGuardTimer.restart();
        root.saveRequested(root.nodeId, snap);
    }

    function revert() {
        _applyLocalRevert();
        root.revertRequested(root.nodeId);
    }

    Connections {
        target: root.a2uiModel
        ignoreUnknownSignals: true
        function onLocalStateUpdated(nid, k) {
            if (root._inLocalWrite) return;
            if (nid && nid !== root.nodeId) return;
            var keyStr = String(k ?? "");
            if (keyStr === "dirty") {
                var dVal = root.a2uiModel.getLocal(root.nodeId, "dirty", true);
                if (dVal === false) {
                    root._commitSaveConfirmed();
                    return;
                }
            } else if (keyStr === "reverted") {
                var rVal = root.a2uiModel.getLocal(root.nodeId, "reverted", false);
                if (rVal === true) {
                    root._applyLocalRevert();
                    return;
                }
            } else if (keyStr === "state") {
                var st = root.a2uiModel.getLocal(root.nodeId, "state", null);
                if (st && typeof st === "object") {
                    if (st.checked && typeof st.checked === "object") {
                        var nextLoc = {};
                        for (var ck in st.checked) nextLoc[ck] = Boolean(st.checked[ck]);
                        root._localDoneMap = nextLoc;
                        root._inLocalWrite = true;
                        root.a2uiModel.setLocal(root.nodeId, "doneMap", nextLoc);
                        for (var ck2 in nextLoc) {
                            root.a2uiModel.setLocal(root.nodeId, "checked." + ck2, nextLoc[ck2]);
                        }
                        root._inLocalWrite = false;
                    } else {
                        root._localDoneMap = ({});
                    }
                    if (st.dirty === false && root._saving) {
                        root._commitSaveConfirmed();
                        return;
                    }
                }
            }
            root.syncModels(false);
        }
    }

    Component.onCompleted: syncModels(true)
    onItemsChanged: syncModels(true)
    onCollapseCompletedChanged: syncModels(false)

    ColumnLayout {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 6

        RowLayout {
            visible: root.title.length > 0 || root.headerMeta.length > 0
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            spacing: 12

            S.TText {
                visible: root.title.length > 0
                Layout.fillWidth: true
                text: root.title
                role: "section"
                size: 16
                wght: 600
                ink: "main"
                elide: Text.ElideRight
            }

            Item {
                implicitWidth: metaLbl.implicitWidth + 10
                implicitHeight: metaLbl.implicitHeight + 4

                Rectangle {
                    id: metaImpact
                    anchors.fill: parent
                    radius: S.DS.rChip
                    color: Qt.alpha(S.DS.accent, 0.24)
                    opacity: 0.0

                    SequentialAnimation {
                        id: metaPulse
                        PauseAnimation { duration: S.DS.dur(36) }
                        PropertyAction { target: metaImpact; property: "opacity"; value: 1.0 }
                        NumberAnimation {
                            target: metaImpact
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
                    id: metaLbl
                    anchors.centerIn: parent
                    text: root.headerMeta
                    role: "meta"
                    size: 13
                    wght: (root.hasSourceFile && root.dirty && !root._saving) ? 520 : 450
                    ink: (root.hasSourceFile && root._saving) ? "meta"
                       : (root.hasSourceFile && root.dirty) ? "attention"
                       : (root.hasSourceFile && root._savedNotice === "Saved" ? "success" : "meta")
                    tabular: true
                }
            }
        }

        S.TText {
            visible: root.resolvedFileLabel.length > 0 && !(root.dirty || root.showActionsAlways)
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            text: root.resolvedFileLabel
            role: "meta"
            size: 13
            wght: 440
            ink: "meta"
            elide: Text.ElideMiddle
        }

        ListView {
            id: openList
            Layout.fillWidth: true
            Layout.preferredHeight: contentHeight
            implicitHeight: contentHeight
            interactive: false
            reuseItems: true
            cacheBuffer: 320
            boundsBehavior: Flickable.StopAtBounds
            spacing: 2
            model: openModel

            delegate: Item {
                id: openDel
                required property string itemId
                required property string rowTitle
                required property string rowDue
                required property bool rowDone

                width: ListView.view ? ListView.view.width : root.width
                implicitHeight: openRow.implicitHeight
                height: implicitHeight

                S.TEntityRow {
                    id: openRow
                    anchors.left: parent.left
                    anchors.right: parent.right
                    entityId: openDel.itemId
                    title: openDel.rowTitle
                    trailingText: openDel.rowDue
                    checkable: true
                    checked: openDel.rowDone
                    compactColumns: root.compactColumns
                    onToggled: root.toggleItem(openDel.itemId)
                    onActivated: root.toggleItem(openDel.itemId)
                }
            }
        }

        Item {
            visible: root.collapseCompleted && root.completedCount > 0
            Layout.fillWidth: true
            implicitHeight: discBtn.implicitHeight + 4

            S.TButton {
                id: discBtn
                x: 4
                anchors.verticalCenter: parent.verticalCenter
                variant: "word"
                muted: true
                text: root.completedCount + " completed " + (root.expandedCompleted ? "▾" : "▸")
                onClicked: root.toggleCompletedDisclosure()
            }
        }

        ListView {
            id: doneList
            visible: root.collapseCompleted && root.expandedCompleted && root.completedCount > 0
            Layout.fillWidth: true
            Layout.preferredHeight: visible ? contentHeight : 0
            implicitHeight: visible ? contentHeight : 0
            interactive: false
            reuseItems: true
            cacheBuffer: 320
            boundsBehavior: Flickable.StopAtBounds
            spacing: 2
            model: (root.collapseCompleted && root.expandedCompleted) ? doneModel : null

            delegate: Item {
                id: doneDel
                required property string itemId
                required property string rowTitle
                required property string rowDue
                required property bool rowDone

                width: ListView.view ? ListView.view.width : root.width
                implicitHeight: doneRow.implicitHeight
                height: implicitHeight

                S.TEntityRow {
                    id: doneRow
                    anchors.left: parent.left
                    anchors.right: parent.right
                    entityId: doneDel.itemId
                    title: doneDel.rowTitle
                    trailingText: doneDel.rowDue
                    checkable: true
                    checked: doneDel.rowDone
                    compactColumns: root.compactColumns
                    onToggled: root.toggleItem(doneDel.itemId)
                    onActivated: root.toggleItem(doneDel.itemId)
                }
            }
        }

        RowLayout {
            visible: root.hasSourceFile && (root.dirty || root._saving || root.showActionsAlways)
            Layout.fillWidth: true
            Layout.topMargin: 6
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            spacing: 8

            S.TButton {
                variant: "primary"
                text: root._saving ? "Saving…" : "Save to file"
                enabled: !root._saving && (root.dirty || root.showActionsAlways)
                onClicked: root.save()
            }

            S.TButton {
                variant: "elevated"
                text: "Revert"
                enabled: !root._saving && root.dirty
                onClicked: root.revert()
            }

            S.TText {
                visible: root.resolvedFileLabel.length > 0
                Layout.leftMargin: 6
                Layout.fillWidth: true
                text: root.resolvedFileLabel
                role: "meta"
                size: 13
                wght: 440
                ink: "meta"
                elide: Text.ElideMiddle
            }
        }
    }
}
