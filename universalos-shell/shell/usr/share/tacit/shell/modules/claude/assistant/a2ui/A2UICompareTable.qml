import QtQuick
import QtQuick.Layouts
import qs.modules.stratum as S

// Virtualized borderless comparison table (up to 8 columns, proportional widths, interactive
// numeric-aware header sorting, kit-v0 A2UI primitive: CompareTable).
Item {
    id: root

    property string nodeId: ""
    property string title: ""
    property string meta: ""
    property var columns: []
    property var rows: []
    property bool sortable: true
    property int maxHeight: 360
    property var a2uiModel: null
    property var store: null
    property bool offlineMode: false

    property int sortColumn: -1
    property bool sortAscending: true
    property string selectedRowId: ""
    property string _chosenRowId: ""
    property var _colWeights: []
    property int _localTick: 0
    property bool _inLocalWrite: false

    signal rowActivated(string rowId, var rowData)
    signal rowSelected(string rowId, var selectedIds)
    signal choiceConfirmed(string nodeId, string rowId, string label)

    readonly property var colDefs: {
        var raw = root.columns;
        if (typeof raw === "string" && raw.length > 0) {
            try { raw = JSON.parse(raw); } catch (e) { raw = []; }
        }
        var out = [];
        if (Array.isArray(raw)) {
            var n = Math.min(8, raw.length);
            for (var i = 0; i < n; i++) {
                var c = raw[i];
                if (c !== null && typeof c === "object") {
                    out.push({
                        key: String(c.key ?? c.id ?? ("c" + i)),
                        label: String(c.label ?? c.title ?? ""),
                        align: String(c.align ?? (i === n - 1 ? "right" : "left")).toLowerCase()
                    });
                } else {
                    out.push({
                        key: "c" + i,
                        label: String(c ?? ""),
                        align: i === n - 1 ? "right" : "left"
                    });
                }
            }
        }
        return out;
    }

    readonly property string effectiveSelectedRowId: {
        var _t = root._localTick;
        if (root.a2uiModel && typeof root.a2uiModel.getLocal === "function" && root.nodeId.length > 0) {
            var sIds = root.a2uiModel.getLocal(root.nodeId, "selected_ids", undefined);
            if (Array.isArray(sIds)) return sIds.length > 0 ? String(sIds[0] ?? "") : "";
        }
        return root.selectedRowId;
    }

    readonly property string selectedRowLabel: {
        var rid = root.effectiveSelectedRowId;
        if (rid.length === 0) return "";
        for (var i = 0; i < rowModel.count; i++) {
            var r = rowModel.get(i);
            if (r && r.rowId === rid) return String(r.c0 ?? rid);
        }
        return rid;
    }

    function _resolveStore() {
        if (root.store) return root.store;
        var p = root.parent;
        for (var depth = 0; p && depth < 12; depth++) {
            if ("store" in p && p.store && typeof p.store.submitComposer === "function")
                return p.store;
            p = p.parent;
        }
        return null;
    }

    function confirmSelectedChoice() {
        var rid = root.effectiveSelectedRowId;
        if (rid.length === 0) return;
        var lbl = root.selectedRowLabel || rid;
        root._chosenRowId = rid;
        root.choiceConfirmed(root.nodeId, rid, lbl);
        var st = root._resolveStore();
        if (!root.offlineMode && st && typeof st.submitComposer === "function" && lbl.length > 0) {
            st.submitComposer("Choose " + lbl);
        }
    }

    implicitWidth: parent ? parent.width : 560
    implicitHeight: col.implicitHeight

    ListModel { id: rowModel }

    function colWeight(idx) {
        if (Array.isArray(root._colWeights) && idx >= 0 && idx < root._colWeights.length) {
            var w = Number(root._colWeights[idx]);
            if (isFinite(w) && w > 0) return w;
        }
        return 14;
    }

    function minColWidth(idx) {
        var w = root.colWeight(idx);
        return Math.max(64, Math.min(150, Math.round(w * 7.5)));
    }

    readonly property int colSpacing: root.colDefs.length > 4 ? 12 : 16
    readonly property real minTableWidth: {
        var cols = root.colDefs;
        if (!Array.isArray(cols) || cols.length <= 4) return 0;
        var sum = 24 + Math.max(0, cols.length - 1) * root.colSpacing;
        for (var i = 0; i < cols.length; i++) sum += root.minColWidth(i);
        return sum;
    }
    readonly property bool needsHorizontalScroll: root.colDefs.length > 4 && tableScroll.width > 0 && root.minTableWidth > tableScroll.width
    readonly property real resolvedTableWidth: root.needsHorizontalScroll ? root.minTableWidth : Math.max(1, tableScroll.width)

    // Parse currency, percentages, thousands-grouped numbers, and k/M/B suffixes for numeric-aware sorting.
    function parseSortableNumber(rawVal) {
        var s = String(rawVal ?? "").trim();
        if (s.length === 0) return NaN;
        var norm = s.replace(/\u2212/g, "-").replace(/[\u00a0\u202f]/g, " ");
        var curPat = "(?:[$€£¥₹]|(?:SEK|EUR|USD|GBP|NOK|DKK|CHF|kr))";
        var leadSign = "";
        var body = norm;
        var leadM = body.match(/^([+-])\s*(.*)$/);
        if (leadM) {
            leadSign = leadM[1];
            body = leadM[2].trim();
        }
        body = body.replace(new RegExp("^" + curPat + "\\s*", "i"), "").trim();
        if (!leadSign) {
            var innerSignM = body.match(/^([+-])\s*(.*)$/);
            if (innerSignM) {
                leadSign = innerSignM[1];
                body = innerSignM[2].trim();
            }
        }
        body = body.replace(new RegExp("\\s*" + curPat + "$", "i"), "").trim();
        var magM = body.match(/^(.*?)\s*([kKmMbB%])$/);
        var suf = "";
        if (magM) {
            body = magM[1].trim();
            suf = magM[2].toLowerCase();
        }
        body = body.replace(new RegExp("\\s*" + curPat + "$", "i"), "").trim();
        var numClean = "";
        if (/^\d{1,3}(?:[,\s]\d{3})+(?:\.\d+)?$/.test(body)) {
            numClean = body.replace(/[,\s]/g, "");
        } else if (/^\d{1,3}(?:\.\d{3})+(?:,\d+)?$/.test(body)) {
            numClean = body.replace(/\./g, "").replace(",", ".");
        } else if (/^\d+,\d{1,2}$/.test(body)) {
            numClean = body.replace(",", ".");
        } else if (/^(?:\d+(?:\.\d+)?|\.\d+)$/.test(body)) {
            numClean = body;
        } else {
            return NaN;
        }
        var val = Number(numClean);
        if (!isFinite(val)) return NaN;
        if (leadSign === "-") val = -val;
        if (suf === "k") val *= 1e3;
        else if (suf === "m") val *= 1e6;
        else if (suf === "b") val *= 1e9;
        return val;
    }

    function toggleSort(colIdx) {
        if (!root.sortable) return;
        var cols = Array.isArray(root.colDefs) ? root.colDefs : [];
        if (colIdx < 0 || colIdx >= cols.length) return;
        if (root.sortColumn === colIdx) {
            root.sortAscending = !root.sortAscending;
        } else {
            root.sortColumn = colIdx;
            root.sortAscending = true;
        }
        if (root.a2uiModel && typeof root.a2uiModel.setLocal === "function" && root.nodeId.length > 0) {
            root._inLocalWrite = true;
            root.a2uiModel.setLocal(root.nodeId, "sort_col", root.sortColumn);
            root.a2uiModel.setLocal(root.nodeId, "sort_asc", root.sortAscending);
            root._inLocalWrite = false;
        }
        syncRows();
    }

    function selectRow(rowId, cellsArr) {
        var rid = String(rowId ?? "");
        var nextSel = (root.effectiveSelectedRowId === rid) ? "" : rid;
        var selIds = nextSel.length > 0 ? [nextSel] : [];
        root.selectedRowId = nextSel;
        if (root._chosenRowId !== nextSel) root._chosenRowId = "";
        if (root.a2uiModel && typeof root.a2uiModel.setLocal === "function" && root.nodeId.length > 0) {
            root._inLocalWrite = true;
            root.a2uiModel.setLocal(root.nodeId, "selected_ids", selIds);
            root._inLocalWrite = false;
        }
        root._localTick++;
        root.rowSelected(rid, selIds);
        root.rowActivated(rid, { id: rid, cells: cellsArr });
    }

    function syncRows() {
        var raw = root.rows;
        if (typeof raw === "string" && raw.length > 0) {
            try { raw = JSON.parse(raw); } catch (e) { raw = []; }
        }
        var src = [];
        if (raw && typeof raw.count === "number" && typeof raw.get === "function") {
            for (var r = 0; r < raw.count; r++) src.push(raw.get(r));
        } else if (Array.isArray(raw)) {
            src = raw;
        }
        var cols = Array.isArray(root.colDefs) ? root.colDefs : [];
        var colCount = cols.length;

        var parsedRows = [];
        var maxLens = [];
        var numCounts = [];
        var nonEmptyCounts = [];
        for (var ci = 0; ci < colCount; ci++) {
            maxLens.push(String(cols[ci].label ?? "").length);
            numCounts.push(0);
            nonEmptyCounts.push(0);
        }

        for (var i = 0; i < src.length; i++) {
            var item = src[i] || {};
            var cellsArr = Array.isArray(item) ? item : (Array.isArray(item.cells) ? item.cells : null);
            var cellsObj = (!cellsArr && item.cells && typeof item.cells === "object") ? item.cells : item;
            var cells = [];
            for (var c = 0; c < 8; c++) {
                var val = "";
                if (cellsArr) {
                    val = String(cellsArr[c] ?? "");
                } else if (cols[c]) {
                    var k = cols[c].key;
                    if (cellsObj[k] !== undefined && cellsObj[k] !== null) val = String(cellsObj[k]);
                    else if (item[k] !== undefined && item[k] !== null) val = String(item[k]);
                }
                cells.push(val);
                if (c < colCount) {
                    var trimmed = val.trim();
                    if (trimmed.length > maxLens[c]) maxLens[c] = trimmed.length;
                    if (trimmed.length > 0) {
                        nonEmptyCounts[c]++;
                        if (isFinite(parseSortableNumber(trimmed))) numCounts[c]++;
                    }
                }
            }
            parsedRows.push({
                origIdx: i,
                rowId: String(item.id ?? ("row_" + i)),
                cells: cells,
                highlighted: Boolean(item.highlight ?? item.selected ?? false),
                riskTone: Boolean(item.riskTone ?? false)
            });
        }

        // Compute proportional column weights: compact for right-aligned/numeric columns, wider for text columns.
        var weights = [];
        for (var cw = 0; cw < colCount; cw++) {
            var isNumCol = cols[cw].align === "right"
                || (nonEmptyCounts[cw] > 0 && (numCounts[cw] / nonEmptyCounts[cw]) >= 0.7);
            var effLen = Math.max(5, Math.min(34, maxLens[cw]));
            if (isNumCol && effLen <= 14) {
                weights.push(Math.max(7, Math.min(13, effLen + 2)));
            } else {
                weights.push(Math.max(11, Math.min(34, Math.round(effLen * 1.15) + 2)));
            }
        }
        root._colWeights = weights;

        if (root.sortable && root.sortColumn >= 0 && root.sortColumn < colCount) {
            var sc = root.sortColumn;
            var asc = root.sortAscending;
            parsedRows.sort(function(a, b) {
                var va = String(a.cells[sc] ?? "").trim();
                var vb = String(b.cells[sc] ?? "").trim();
                if (va.length === 0 && vb.length === 0) return a.origIdx - b.origIdx;
                if (va.length === 0) return 1;
                if (vb.length === 0) return -1;
                var na = root.parseSortableNumber(va);
                var nb = root.parseSortableNumber(vb);
                var cmp = 0;
                if (isFinite(na) && isFinite(nb)) {
                    cmp = na - nb;
                } else {
                    cmp = va.toLowerCase().localeCompare(vb.toLowerCase());
                }
                if (cmp === 0) return a.origIdx - b.origIdx;
                return asc ? cmp : -cmp;
            });
        }

        for (var j = 0; j < parsedRows.length; j++) {
            var pr = parsedRows[j];
            var entry = {
                rowId: pr.rowId,
                c0: pr.cells[0],
                c1: pr.cells[1],
                c2: pr.cells[2],
                c3: pr.cells[3],
                c4: pr.cells[4],
                c5: pr.cells[5],
                c6: pr.cells[6],
                c7: pr.cells[7],
                highlighted: pr.highlighted,
                riskTone: pr.riskTone
            };
            if (j < rowModel.count) {
                var cur = rowModel.get(j);
                if (cur.rowId !== entry.rowId) rowModel.setProperty(j, "rowId", entry.rowId);
                if (cur.c0 !== entry.c0) rowModel.setProperty(j, "c0", entry.c0);
                if (cur.c1 !== entry.c1) rowModel.setProperty(j, "c1", entry.c1);
                if (cur.c2 !== entry.c2) rowModel.setProperty(j, "c2", entry.c2);
                if (cur.c3 !== entry.c3) rowModel.setProperty(j, "c3", entry.c3);
                if (cur.c4 !== entry.c4) rowModel.setProperty(j, "c4", entry.c4);
                if (cur.c5 !== entry.c5) rowModel.setProperty(j, "c5", entry.c5);
                if (cur.c6 !== entry.c6) rowModel.setProperty(j, "c6", entry.c6);
                if (cur.c7 !== entry.c7) rowModel.setProperty(j, "c7", entry.c7);
                if (cur.highlighted !== entry.highlighted) rowModel.setProperty(j, "highlighted", entry.highlighted);
                if (cur.riskTone !== entry.riskTone) rowModel.setProperty(j, "riskTone", entry.riskTone);
            } else {
                rowModel.append(entry);
            }
        }
        while (rowModel.count > parsedRows.length) {
            rowModel.remove(rowModel.count - 1, 1);
        }
    }

    Connections {
        target: root.a2uiModel
        ignoreUnknownSignals: true
        function onLocalStateUpdated(nid, k) {
            if (root._inLocalWrite) return;
            if (nid && nid !== root.nodeId) return;
            var keyStr = String(k ?? "");
            if (keyStr === "selected_ids" || keyStr === "state") {
                root._localTick++;
            } else if (keyStr === "sort_col" || keyStr === "sort_asc") {
                var sc = root.a2uiModel.getLocal(root.nodeId, "sort_col", -1);
                var sa = root.a2uiModel.getLocal(root.nodeId, "sort_asc", true);
                if (Number(sc) !== root.sortColumn || Boolean(sa) !== root.sortAscending) {
                    root.sortColumn = Number(sc);
                    root.sortAscending = Boolean(sa);
                    root.syncRows();
                }
            }
        }
    }

    Component.onCompleted: {
        if (root.a2uiModel && typeof root.a2uiModel.getLocal === "function" && root.nodeId.length > 0) {
            var sc = root.a2uiModel.getLocal(root.nodeId, "sort_col", -1);
            var sa = root.a2uiModel.getLocal(root.nodeId, "sort_asc", true);
            if (sc !== undefined && sc !== null && Number(sc) >= 0) {
                root.sortColumn = Number(sc);
                root.sortAscending = Boolean(sa);
            }
        }
        syncRows();
    }
    onRowsChanged: syncRows()
    onColumnsChanged: {
        var cols = Array.isArray(root.colDefs) ? root.colDefs : [];
        if (root.sortColumn >= cols.length) root.sortColumn = -1;
        syncRows();
    }
    onSortableChanged: syncRows()

    ColumnLayout {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 6

        RowLayout {
            visible: root.title.length > 0 || root.meta.length > 0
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

            S.TText {
                visible: root.meta.length > 0
                text: root.meta
                role: "meta"
                size: 13
                wght: 450
                ink: "meta"
                tabular: true
            }
        }

        Flickable {
            id: tableScroll
            Layout.fillWidth: true
            Layout.preferredHeight: tableInner.implicitHeight
            implicitHeight: tableInner.implicitHeight
            clip: true
            contentWidth: root.resolvedTableWidth
            contentHeight: tableInner.implicitHeight
            interactive: root.needsHorizontalScroll
            flickableDirection: Flickable.HorizontalFlick
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: tableInner
                width: root.resolvedTableWidth
                spacing: 6

                RowLayout {
                    id: hdrRow
                    visible: root.colDefs.length > 0
                    x: 12
                    width: Math.max(0, tableInner.width - 24)
                    spacing: root.colSpacing

                    Repeater {
                        model: root.colDefs

                        Item {
                            id: hdrCell
                            required property var modelData
                            required property int index

                            readonly property bool isRight: modelData.align === "right"
                            readonly property bool isSorted: root.sortable && root.sortColumn === index

                            Layout.fillWidth: true
                            Layout.preferredWidth: root.needsHorizontalScroll ? root.minColWidth(index) : Math.round(root.colWeight(index) * 10)
                            Layout.minimumWidth: root.colDefs.length > 4 ? root.minColWidth(index) : 36
                            implicitHeight: Math.round(28 * Math.max(1.0, S.DS.fontScale))

                            activeFocusOnTab: root.sortable && visible
                            Accessible.role: root.sortable ? Accessible.Button : Accessible.StaticText
                            Accessible.name: String(modelData.label ?? "")

                            scale: (root.sortable && hdrMa.pressed) ? 0.97 : 1.0
                            Behavior on scale {
                                NumberAnimation {
                                    duration: hdrMa.pressed ? 0 : S.DS.dur(S.DS.msPress)
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: S.DS.easeArrive
                                }
                            }

                            onActiveFocusChanged: {
                                if (activeFocus && root.needsHorizontalScroll) {
                                    var left = hdrCell.x;
                                    var right = hdrCell.x + hdrCell.width + 24;
                                    if (left < tableScroll.contentX) tableScroll.contentX = left;
                                    else if (right > tableScroll.contentX + tableScroll.width)
                                        tableScroll.contentX = Math.max(0, right - tableScroll.width);
                                }
                            }

                            Keys.onReturnPressed: event => {
                                if (root.sortable) {
                                    root.toggleSort(hdrCell.index);
                                    event.accepted = true;
                                }
                            }
                            Keys.onEnterPressed: event => {
                                if (root.sortable) {
                                    root.toggleSort(hdrCell.index);
                                    event.accepted = true;
                                }
                            }
                            Keys.onPressed: event => {
                                if (root.sortable && event.key === Qt.Key_Space && !event.isAutoRepeat) {
                                    root.toggleSort(hdrCell.index);
                                    event.accepted = true;
                                }
                            }

                            Rectangle {
                                anchors.fill: parent
                                anchors.leftMargin: -4
                                anchors.rightMargin: -4
                                radius: S.DS.rChip
                                color: (root.sortable && (hdrMa.containsMouse || hdrCell.activeFocus)) ? S.DS.washHover : "transparent"
                                Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                            }

                            S.TFocusRing {
                                shown: root.sortable && hdrCell.activeFocus
                                corner: S.DS.rChip
                                outset: 0
                                anchors.leftMargin: -4
                                anchors.rightMargin: -4
                            }

                            RowLayout {
                                anchors.fill: parent
                                spacing: 4

                                Item {
                                    visible: hdrCell.isRight
                                    Layout.fillWidth: true
                                }

                                S.TText {
                                    Layout.fillWidth: !hdrCell.isRight
                                    Layout.maximumWidth: Math.max(0, hdrCell.width - (hdrCell.isSorted ? 18 : 0))
                                    text: String(hdrCell.modelData.label ?? "")
                                    role: "meta"
                                    size: 13
                                    wght: hdrCell.isSorted ? 600 : 500
                                    ink: hdrCell.isSorted ? "main" : ((root.sortable && (hdrMa.containsMouse || hdrCell.activeFocus)) ? "main" : "meta")
                                    horizontalAlignment: hdrCell.isRight ? Text.AlignRight : Text.AlignLeft
                                    elide: Text.ElideRight
                                }

                                S.TGlyph {
                                    visible: hdrCell.isSorted
                                    Layout.alignment: Qt.AlignVCenter
                                    text: root.sortAscending ? "arrow_upward" : "arrow_downward"
                                    size: 13
                                    ink: "main"
                                }
                            }

                            MouseArea {
                                id: hdrMa
                                anchors.fill: parent
                                enabled: root.sortable
                                hoverEnabled: true
                                cursorShape: root.sortable ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onPressed: S.DS.markPointer()
                                onClicked: root.toggleSort(hdrCell.index)
                            }
                        }
                    }
                }

                ListView {
                    id: tableList
                    width: tableInner.width
                    height: root.maxHeight > 0 ? Math.min(contentHeight, root.maxHeight) : contentHeight
                    implicitHeight: height
                    clip: contentHeight > height
                    interactive: contentHeight > height
                    reuseItems: true
                    cacheBuffer: 320
                    boundsBehavior: Flickable.StopAtBounds
                    spacing: 2
                    model: rowModel

                    delegate: Item {
                        id: tRow
                        required property string rowId
                        required property string c0
                        required property string c1
                        required property string c2
                        required property string c3
                        required property string c4
                        required property string c5
                        required property string c6
                        required property string c7
                        required property bool highlighted
                        required property bool riskTone

                        readonly property bool isRecommended: tRow.highlighted
                        readonly property bool isUserSelected: tRow.rowId.length > 0 && tRow.rowId === root.effectiveSelectedRowId

                        function activateRow() {
                            var allCells = [tRow.c0, tRow.c1, tRow.c2, tRow.c3, tRow.c4, tRow.c5, tRow.c6, tRow.c7];
                            var visibleCells = allCells.slice(0, root.colDefs.length);
                            root.selectRow(tRow.rowId, visibleCells);
                        }

                        width: ListView.view ? ListView.view.width : tableInner.width
                        implicitHeight: Math.round(42 * Math.max(1.0, S.DS.fontScale))
                        height: implicitHeight

                        activeFocusOnTab: visible
                        Accessible.role: Accessible.ListItem
                        Accessible.name: tRow.c0

                        scale: rowMa.pressed ? 0.97 : 1.0
                        Behavior on scale {
                            NumberAnimation {
                                duration: rowMa.pressed ? 0 : S.DS.dur(S.DS.msPress)
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: S.DS.easeArrive
                            }
                        }

                        Keys.onReturnPressed: event => { tRow.activateRow(); event.accepted = true; }
                        Keys.onEnterPressed: event => { tRow.activateRow(); event.accepted = true; }
                        Keys.onPressed: event => {
                            if (event.key === Qt.Key_Space && !event.isAutoRepeat) {
                                tRow.activateRow();
                                event.accepted = true;
                            }
                        }

                        Rectangle {
                            anchors.fill: parent
                            radius: S.DS.rThumb
                            color: tRow.isUserSelected
                                ? S.DS.washActive
                                : (rowMa.containsMouse || tRow.activeFocus)
                                    ? S.DS.washHover
                                    : "transparent"
                            Behavior on color { ColorAnimation { duration: S.DS.dur(S.DS.msHover) } }
                        }

                        S.TFocusRing {
                            shown: tRow.activeFocus
                            corner: S.DS.rThumb
                            outset: 0
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: root.colSpacing

                            Repeater {
                                model: root.colDefs

                                Item {
                                    id: cellWrap
                                    required property var modelData
                                    required property int index

                                    readonly property bool isFirst: index === 0
                                    readonly property bool isLast: index === (root.colDefs.length - 1)
                                    readonly property string cellStr: index === 0 ? tRow.c0
                                        : index === 1 ? tRow.c1
                                        : index === 2 ? tRow.c2
                                        : index === 3 ? tRow.c3
                                        : index === 4 ? tRow.c4
                                        : index === 5 ? tRow.c5
                                        : index === 6 ? tRow.c6
                                        : tRow.c7

                                    Layout.fillWidth: true
                                    Layout.preferredWidth: root.needsHorizontalScroll ? root.minColWidth(index) : Math.round(root.colWeight(index) * 10)
                                    Layout.minimumWidth: root.colDefs.length > 4 ? root.minColWidth(index) : 36
                                    implicitHeight: cellRowInner.implicitHeight

                                    RowLayout {
                                        id: cellRowInner
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 6

                                        S.TText {
                                            Layout.fillWidth: true
                                            text: cellWrap.cellStr
                                            role: "row"
                                            size: 14
                                            wght: cellWrap.isFirst ? 500 : (cellWrap.isLast ? (tRow.riskTone ? 520 : 480) : 440)
                                            ink: (cellWrap.isLast && tRow.riskTone) ? "risk"
                                               : (cellWrap.isFirst || cellWrap.isLast) ? "main"
                                               : "sec"
                                            tabular: true
                                            horizontalAlignment: cellWrap.modelData.align === "right" ? Text.AlignRight : Text.AlignLeft
                                            elide: Text.ElideRight
                                        }

                                        Rectangle {
                                            visible: cellWrap.isFirst && tRow.isRecommended
                                            implicitWidth: recLbl.implicitWidth + 10
                                            implicitHeight: recLbl.implicitHeight + 4
                                            radius: S.DS.rChip
                                            color: S.DS.washSubtle

                                            S.TText {
                                                id: recLbl
                                                anchors.centerIn: parent
                                                text: "Recommended"
                                                role: "meta"
                                                size: 13
                                                wght: 520
                                                ink: "accent"
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        MouseArea {
                            id: rowMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onPressed: S.DS.markPointer()
                            onClicked: tRow.activateRow()
                        }
                    }
                }
            }
        }

        RowLayout {
            visible: root.effectiveSelectedRowId.length > 0
            Layout.fillWidth: true
            Layout.topMargin: 4
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            spacing: 8

            S.TButton {
                readonly property bool chosenNow: root._chosenRowId.length > 0 && root._chosenRowId === root.effectiveSelectedRowId
                variant: chosenNow ? "subtle" : "primary"
                compact: true
                icon: chosenNow ? "check" : ""
                text: chosenNow ? "Chosen" : "Choose selected"
                enabled: !chosenNow
                onClicked: root.confirmSelectedChoice()
            }

            S.TText {
                Layout.fillWidth: true
                text: root.selectedRowLabel
                role: "meta"
                size: 13
                wght: 450
                ink: "meta"
                elide: Text.ElideRight
            }
        }
    }
}
