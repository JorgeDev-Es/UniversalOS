import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.modules.stratum as S

// Processes sheet on Stratum Plane 0 (matching Pinax's toolbar + table + split inspector 1:1):
// ONE native Stratum TSegmented category bar + unmistakable TFilterChip toggles + right-edge Inspector toggle,
// honest non-inflating footer counts, consistent > / v disclosure chevrons, and clean responsive column shedding.
Item {
    id: procPage

    property var facts
    property string selectedKey: ""
    property int selectedPid: 0
    property bool inspectorOpen: false
    property string categoryFilter: "all"   // "all" | "app" | "agent" | "user_service" | "system_service"
    property bool flatMode: false
    property bool showKernel: false
    property string sortKey: "mem"          // "name" | "cpu" | "mem" | "io" | "gpu" | "threads"
    property bool sortDesc: true
    property var expandedGroups: ({})
    property string query: ""

    readonly property var categoryKeys: ["all", "app", "agent", "user_service", "system_service"]
    readonly property var categoryLabels: ["All", "Apps", "Agents", "Services", "System"]

    // Strict responsive breakpoint: in split view (~642px wide), cleanly show Name | CPU | Memory
    readonly property bool narrow: width < 720
    readonly property bool showExtraCols: !procPage.narrow

    signal selectGroup(string key)
    signal selectPid(int pid, string groupKey)
    signal toggleInspector()

    function expandAndSelectGroup(key) {
        const next = Object.assign({}, procPage.expandedGroups);
        next[key] = true;
        procPage.expandedGroups = next;
        procPage.selectGroup(key);
    }

    function toggleExpand(key) {
        const next = Object.assign({}, procPage.expandedGroups);
        next[key] = !next[key];
        procPage.expandedGroups = next;
    }

    function toggleSort(col) {
        if (procPage.sortKey === col) {
            procPage.sortDesc = !procPage.sortDesc;
        } else {
            procPage.sortKey = col;
            procPage.sortDesc = (col !== "name");
        }
    }

    // Return both rows and exact non-inflating group/process counts (fixes 58 -> 81 double-count bug!)
    readonly property var tableData: {
        if (!procPage.visible || !procPage.facts?.snap) return { rows: [], groupCount: 0, procCount: 0 };
        const s = procPage.facts.snap;
        const groups = s.groups ?? [];
        const procs = s.processes ?? [];
        const q = procPage.query.trim().toLowerCase();
        const dir = procPage.sortDesc ? -1 : 1;

        const cmpProc = (a, b) => {
            let d = 0;
            switch (procPage.sortKey) {
                case "name": d = (a.friendlyName || a.comm || "").localeCompare(b.friendlyName || b.comm || ""); break;
                case "cpu": d = (a.cpuPctTotal ?? 0) - (b.cpuPctTotal ?? 0); break;
                case "io": d = ((a.ioReadBps ?? 0) + (a.ioWriteBps ?? 0)) - ((b.ioReadBps ?? 0) + (b.ioWriteBps ?? 0)); break;
                case "gpu": d = (a.gpuMem ?? 0) - (b.gpuMem ?? 0); break;
                case "threads": d = (a.threads ?? 0) - (b.threads ?? 0); break;
                default: d = (a.pss ?? 0) - (b.pss ?? 0); break;
            }
            return d !== 0 ? d * dir : (a.pid - b.pid);
        };

        const matchesProc = p => {
            if (!q) return true;
            return String(p.pid).includes(q)
                || (p.comm ?? "").toLowerCase().includes(q)
                || (p.friendlyName ?? "").toLowerCase().includes(q)
                || (p.roleLabel ?? "").toLowerCase().includes(q)
                || (p.cmdline ?? "").toLowerCase().includes(q)
                || (p.user ?? "").toLowerCase().includes(q)
                || (p.unit ?? "").toLowerCase().includes(q);
        };

        const catMatchCat = cat => {
            if (procPage.categoryFilter === "all") return procPage.showKernel || cat !== "kernel";
            if (procPage.categoryFilter === "system_service") {
                return cat === "system_service" || (procPage.showKernel && cat === "kernel");
            }
            return cat === procPage.categoryFilter;
        };

        if (procPage.flatMode) {
            const list = procs.filter(p => catMatchCat(p.category) && matchesProc(p));
            list.sort(cmpProc);
            return {
                rows: list.map(p => ({ rowType: "pid", rowKey: `p:${p.pid}`, proc: p, indent: false })),
                groupCount: 0,
                procCount: list.length
            };
        }

        const byGroup = {};
        for (const p of procs) {
            (byGroup[p.groupKey] ?? (byGroup[p.groupKey] = [])).push(p);
        }

        const filteredGroups = [];
        const autoExpand = {};
        let totalMatchedProcs = 0;
        for (const g of groups) {
            if (!catMatchCat(g.category)) continue;
            const kids = byGroup[g.key] ?? [];
            if (!q) {
                filteredGroups.push(g);
                totalMatchedProcs += kids.length;
                continue;
            }
            const gMatch = (procPage.facts.groupLabel(g)).toLowerCase().includes(q)
                || (g.id ?? "").toLowerCase().includes(q)
                || (g.unit ?? "").toLowerCase().includes(q);
            const matchedKids = kids.filter(matchesProc);
            if (gMatch || matchedKids.length > 0) {
                filteredGroups.push(g);
                totalMatchedProcs += gMatch ? kids.length : matchedKids.length;
                if (!gMatch && matchedKids.length > 0) autoExpand[g.key] = true;
            }
        }

        filteredGroups.sort((a, b) => {
            let d = 0;
            switch (procPage.sortKey) {
                case "name": d = procPage.facts.groupLabel(a).localeCompare(procPage.facts.groupLabel(b)); break;
                case "cpu": d = (a.cpuPctTotal ?? 0) - (b.cpuPctTotal ?? 0); break;
                case "io": d = ((a.ioReadBps ?? 0) + (a.ioWriteBps ?? 0)) - ((b.ioReadBps ?? 0) + (b.ioWriteBps ?? 0)); break;
                case "gpu": d = (a.gpuMem ?? 0) - (b.gpuMem ?? 0); break;
                case "threads": d = (a.threads ?? 0) - (b.threads ?? 0); break;
                default: d = (a.mem ?? 0) - (b.mem ?? 0); break;
            }
            return d !== 0 ? d * dir : procPage.facts.groupLabel(a).localeCompare(procPage.facts.groupLabel(b));
        });

        const rows = [];
        for (const g of filteredGroups) {
            const rawKids = byGroup[g.key] ?? [];
            const canExp = rawKids.length > 1;
            const isExp = canExp && (!!procPage.expandedGroups[g.key] || !!autoExpand[g.key]);
            rows.push({
                rowType: "group",
                rowKey: `g:${g.key}`,
                group: g,
                childCount: rawKids.length,
                canExpand: canExp,
                expanded: isExp
            });
            if (isExp) {
                const kids = rawKids.slice().sort(cmpProc);
                for (const p of kids) {
                    if (!q || !autoExpand[g.key] || matchesProc(p)) {
                        rows.push({
                            rowType: "pid",
                            rowKey: `p:${p.pid}`,
                            proc: p,
                            parentGroup: g,
                            indent: true
                        });
                    }
                }
            }
        }
        return { rows, groupCount: filteredGroups.length, procCount: totalMatchedProcs };
    }

    readonly property var flatRows: procPage.tableData.rows

    readonly property int colCpuW: 78
    readonly property int colMemW: 84
    readonly property int colIoW: 82
    readonly property int colGpuW: 76
    readonly property int colThrW: 60

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: 20
        anchors.rightMargin: 20
        anchors.topMargin: 19
        anchors.bottomMargin: 12
        spacing: 10

        // ── Live Action Notice / Error Banner (hidden at rest, 0px impact on normal layout)
        S.TStratumBanner {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            inset: 0
            shown: (procPage.facts?.problem ?? "").length > 0 || (procPage.facts?.notice ?? "").length > 0
            tone: (procPage.facts?.problem ?? "").length > 0 ? "risk" : "accent"
            text: (procPage.facts?.problem ?? "") || (procPage.facts?.notice ?? "")
        }

        // ── Stuck / Quit Confirmation Banner (native Stratum TStratumBanner)
        S.TStratumBanner {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            inset: 0
            shown: !!(procPage.facts?.quit && (procPage.facts.quit.phase === "stuck" || procPage.facts.quit.phase === "asking" || procPage.facts.quit.phase === "confirm"))
            tone: procPage.facts?.quit?.phase === "stuck" ? "risk" : "accent"
            text: {
                const q = procPage.facts?.quit;
                if (!q) return "";
                if (q.phase === "stuck") return `${q.name} is not answering. Wait or force quit now.`;
                if (q.phase === "asking") return `${q.name} has an open prompt. Answer it in the window or force quit.`;
                if (q.phase === "confirm") return `${q.name} hosts ${q.hosted}. Quitting closes them mid-work.`;
                return "";
            }
            primaryLabel: {
                const q = procPage.facts?.quit;
                if (!q) return "";
                if (q.phase === "confirm") return "Quit anyway";
                return "Force quit";
            }
            secondaryLabel: {
                const q = procPage.facts?.quit;
                if (!q) return "";
                return q.phase === "stuck" ? "Wait" : "Keep running";
            }
            onPrimaryClicked: {
                const q = procPage.facts?.quit;
                if (!q) return;
                if (q.phase === "confirm") procPage.facts.act({ key: q.key }, "quitAnyway");
                else procPage.facts.act({ key: q.key }, "forceQuit");
            }
            onSecondaryClicked: {
                const q = procPage.facts?.quit;
                if (!q) return;
                if (q.phase === "stuck") procPage.facts.act({}, "waitMore");
                else procPage.facts.act({}, "keep");
            }
        }

        // ── Stratum Sheet Toolbar (exact Pinax pattern: Category TSegmented + explicit Grouped|List TSegmented + View Options + Inspector)
        RowLayout {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            spacing: 8

            S.TSegmented {
                model: procPage.categoryLabels
                currentIndex: Math.max(0, procPage.categoryKeys.indexOf(procPage.categoryFilter))
                onActivated: idx => procPage.categoryFilter = procPage.categoryKeys[idx]
            }

            Item { Layout.fillWidth: true; Layout.minimumWidth: 0 }

            S.TSegmented {
                model: ["Grouped", "List"]
                currentIndex: procPage.flatMode ? 1 : 0
                onActivated: idx => procPage.flatMode = (idx === 1)
            }

            S.TFilterChip {
                id: viewOptsBtn
                icon: "more_horiz"
                Accessible.name: "View options"
                active: procPage.showKernel || viewOptsPopup.visible
                onClicked: viewOptsPopup.visible ? viewOptsPopup.close() : viewOptsPopup.open()

                S.TTooltip {
                    text: "View options"
                    hovered: viewOptsBtn.hovered && !viewOptsPopup.visible
                }

                Popup {
                    id: viewOptsPopup
                    x: parent.width - width
                    y: parent.height + 6
                    width: 212
                    padding: 8
                    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent

                    background: S.MaterialSurface {
                        radius: S.DS.rControl + 2
                        role: 2
                        fillColor: S.DS.bgElevated
                        edgeColor: S.DS.hairline
                    }

                    contentItem: Item {
                        implicitHeight: 34
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 6
                            anchors.rightMargin: 4
                            spacing: 10

                            S.TText {
                                Layout.fillWidth: true
                                text: "Show kernel tasks"
                                role: "row"
                                size: 13
                                ink: "main"
                            }
                            S.TSwitch {
                                checked: procPage.showKernel
                                onToggled: procPage.showKernel = !procPage.showKernel
                            }
                        }
                    }
                }
            }

            S.TFilterChip {
                id: inspToggleBtn
                icon: "dock_to_right"
                Accessible.name: procPage.inspectorOpen ? "Hide inspector" : "Show inspector"
                active: procPage.inspectorOpen
                onClicked: procPage.toggleInspector()

                S.TTooltip {
                    text: procPage.inspectorOpen ? "Hide inspector" : "Show inspector"
                    hovered: inspToggleBtn.hovered
                }
            }
        }

        // ── Pinned Sortable Column Headers
        Item {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            height: 28

            component ColHead: Item {
                id: ch
                property string colId: ""
                property string title: ""
                property bool alignRight: true
                readonly property bool active: procPage.sortKey === colId
                height: parent.height
                activeFocusOnTab: visible
                Accessible.role: Accessible.Button
                Accessible.name: `Sort by ${ch.title}`
                Keys.onReturnPressed: procPage.toggleSort(ch.colId)
                Keys.onEnterPressed: procPage.toggleSort(ch.colId)
                Keys.onSpacePressed: procPage.toggleSort(ch.colId)

                S.TFocusRing {
                    anchors.fill: parent
                    shown: ch.activeFocus
                    corner: S.DS.rControl
                }

                Row {
                    x: ch.alignRight ? Math.max(0, parent.width - width) : 0
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 3

                    S.TText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: ch.title
                        role: "meta"
                        size: 13
                        wght: ch.active ? 600 : 500
                        ink: ch.active ? "main" : (chMa.containsMouse ? "sec" : "meta")
                    }
                    S.TGlyph {
                        visible: ch.active
                        anchors.verticalCenter: parent.verticalCenter
                        text: procPage.sortDesc ? "arrow_downward" : "arrow_upward"
                        size: 13
                        ink: "accent"
                    }
                }
                MouseArea {
                    id: chMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onPressed: S.DS.markPointer()
                    onClicked: procPage.toggleSort(ch.colId)
                }
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                spacing: 8

                ColHead { Layout.fillWidth: true; Layout.minimumWidth: 120; colId: "name"; title: "Name"; alignRight: false }
                ColHead { Layout.preferredWidth: procPage.colCpuW; colId: "cpu"; title: "Processor" }
                ColHead { Layout.preferredWidth: procPage.colMemW; colId: "mem"; title: "Memory" }
                ColHead { visible: procPage.showExtraCols; Layout.preferredWidth: procPage.colIoW; colId: "io"; title: "Disk" }
                ColHead { visible: procPage.showExtraCols; Layout.preferredWidth: procPage.colGpuW; colId: "gpu"; title: "Graphics" }
                ColHead { visible: procPage.showExtraCols; Layout.preferredWidth: procPage.colThrW; colId: "threads"; title: "Threads" }
            }

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 1
                color: S.DS.hairlineSoft
            }
        }

        // ── Virtualized Stratum Process Table (ScriptModel keeps scroll & delegates stable; hover freezes reordering)
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumWidth: 0

            S.TEmptyState {
                visible: (procPage.facts?.readerFailed ?? false) || (!!procPage.facts?.snap && procPage.flatRows.length === 0)
                anchors.centerIn: parent
                width: Math.min(parent.width - 32, 340)
                icon: (procPage.facts?.readerFailed ?? false) ? "error" : "search_off"
                title: (procPage.facts?.readerFailed ?? false)
                    ? "Activity can't read running processes"
                    : "No matching processes"
                message: (procPage.facts?.readerFailed ?? false)
                    ? "The system monitor helper stopped responding."
                    : "Try clearing the search text or switching back to All."
                actionLabel: !(procPage.facts?.readerFailed ?? false) && (procPage.query.length > 0 || procPage.categoryFilter !== "all")
                    ? "Reset filters" : ""
                actionVariant: "subtle"
                onActionClicked: {
                    procPage.query = "";
                    procPage.categoryFilter = "all";
                }
            }

            ScriptModel {
                id: procModel
                values: (list.visible && procPage.visible) ? procPage.flatRows : []
                objectProp: "rowKey"
            }

            ListView {
                id: list
                visible: !(procPage.facts?.readerFailed ?? false) && (!procPage.facts?.snap || procPage.flatRows.length > 0)
                anchors.fill: parent
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                spacing: 0
                activeFocusOnTab: visible && count > 0
                keyNavigationEnabled: true
                keyNavigationWraps: false
                Accessible.role: Accessible.List
                Accessible.name: "Processes"

                function activateCurrent(toggleOnly) {
                    const row = procPage.flatRows[list.currentIndex];
                    if (!row) return;
                    if (row.rowType === "group") {
                        if (row.canExpand) procPage.toggleExpand(row.group.key);
                        if (!toggleOnly) procPage.selectGroup(row.group.key);
                    } else {
                        procPage.selectPid(row.proc.pid, row.proc.groupKey ?? "");
                    }
                }
                Keys.onUpPressed: { if (list.currentIndex > 0) list.currentIndex--; }
                Keys.onDownPressed: { if (list.currentIndex < list.count - 1) list.currentIndex++; }
                Keys.onReturnPressed: list.activateCurrent(false)
                Keys.onEnterPressed: list.activateCurrent(false)
                Keys.onSpacePressed: list.activateCurrent(false)
                Keys.onRightPressed: {
                    const row = procPage.flatRows[list.currentIndex];
                    if (row && row.rowType === "group" && row.canExpand && !row.expanded)
                        procPage.toggleExpand(row.group.key);
                }
                Keys.onLeftPressed: {
                    const row = procPage.flatRows[list.currentIndex];
                    if (row && row.rowType === "group" && row.canExpand && row.expanded)
                        procPage.toggleExpand(row.group.key);
                }

                model: list.visible ? procModel : null

                delegate: Item {
                    id: del
                    required property var modelData
                    required property int index

                    readonly property bool isGroup: modelData.rowType === "group"
                    readonly property var g: isGroup ? modelData.group : null
                    readonly property var p: !isGroup ? modelData.proc : null
                    readonly property bool indent: !isGroup && !!modelData.indent
                    readonly property bool canExp: isGroup && !!modelData.canExpand
                    readonly property bool isSel: isGroup
                        ? (procPage.selectedPid === 0 && procPage.selectedKey === (g?.key ?? ""))
                        : (procPage.selectedPid > 0 && procPage.selectedPid === (p?.pid ?? -1))
                    readonly property bool isKbCurrent: list.activeFocus && list.currentIndex === del.index

                    width: list.width
                    height: isGroup ? 39 : 34
                    Accessible.role: Accessible.ListItem
                    Accessible.name: isGroup
                        ? (procPage.facts?.groupLabel(del.g) ?? "")
                        : (del.p?.roleLabel || del.p?.friendlyName || del.p?.comm || "")
                    Component.onDestruction: {
                        if (Ink.pointerRow !== "" && Ink.pointerRow === (del.modelData?.rowKey ?? ""))
                            Ink.pointerRow = "";
                    }

                    S.MaterialSurface {
                        id: delSurf
                        anchors.fill: parent
                        anchors.topMargin: 1
                        anchors.bottomMargin: 1
                        radius: S.DS.rControl
                        role: 1
                        fillColor: del.isSel ? S.DS.washActive : (rowMa.containsMouse ? S.DS.washSubtle : "transparent")
                        edgeColor: del.isSel ? S.DS.hairlineSoft : "transparent"
                        hovered: rowMa.containsMouse
                        pressed: rowMa.pressed
                        opacity: (del.isSel || rowMa.containsMouse) ? 1.0 : 0.0
                    }

                    S.TFocusRing {
                        anchors.fill: delSurf
                        shown: del.isKbCurrent
                        corner: S.DS.rControl
                    }

                    Rectangle {
                        visible: !del.isSel && !rowMa.containsMouse
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: del.indent ? 32 : 10
                        anchors.rightMargin: 10
                        anchors.bottom: parent.bottom
                        height: 1
                        color: Qt.rgba(1, 1, 1, 0.04)
                    }

                    MouseArea {
                        id: rowMa
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onContainsMouseChanged: {
                            const rk = del.modelData?.rowKey ?? "";
                            if (containsMouse) Ink.pointerRow = rk;
                            else if (Ink.pointerRow === rk) Ink.pointerRow = "";
                        }
                        onPressed: S.DS.markPointer()
                        onClicked: {
                            list.currentIndex = del.index;
                            if (del.isGroup) {
                                if (del.canExp) procPage.toggleExpand(del.g.key);
                                procPage.selectGroup(del.g.key);
                            } else {
                                procPage.selectPid(del.p.pid, del.p.groupKey ?? "");
                            }
                        }
                    }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: del.indent ? 32 : 10
                    anchors.rightMargin: 10
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 120
                        spacing: 6

                        Item {
                            visible: del.isGroup
                            Layout.preferredWidth: 16
                            Layout.preferredHeight: 16
                            Layout.alignment: Qt.AlignVCenter

                            S.TGlyph {
                                visible: del.canExp
                                anchors.centerIn: parent
                                text: modelData.expanded ? "expand_more" : "chevron_right"
                                size: 16
                                ink: del.isSel ? "main" : "meta"
                            }
                        }

                        S.TGlyph {
                            visible: del.isGroup
                            Layout.alignment: Qt.AlignVCenter
                            text: procPage.facts ? procPage.facts.groupSym(del.g) : "memory"
                            size: 16
                            ink: del.g?.hitLimit ? "attention" : (del.isSel ? "main" : "sec")
                        }

                        S.TText {
                            Layout.alignment: Qt.AlignVCenter
                            text: {
                                if (del.isGroup) return procPage.facts?.groupLabel(del.g) ?? "";
                                if (del.p?.roleLabel && del.p.roleLabel.length > 0) return del.p.roleLabel;
                                return del.p?.friendlyName || del.p?.comm || "";
                            }
                            role: "row"
                            size: del.isGroup ? 14 : 13
                            wght: del.isGroup ? 530 : 470
                            ink: del.isSel ? "main" : (del.isGroup ? "main" : "sec")
                            elide: Text.ElideRight
                        }

                        S.TText {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            Layout.alignment: Qt.AlignVCenter
                            text: {
                                if (del.isGroup) {
                                    const bits = [];
                                    if (modelData.childCount > 1) bits.push(`${modelData.childCount} processes`);
                                    if ((del.g.windows?.length ?? 0) > 0) bits.push(`${del.g.windows.length} ${del.g.windows.length === 1 ? "window" : "windows"}`);
                                    if (del.g.selfApp) bits.push("This app");
                                    else if (del.g.background) bits.push("No window");
                                    else if (del.g.hitLimit) bits.push("At memory limit");
                                    else if (del.g.category !== "app") bits.push(procPage.facts.categoryLabel(del.g.category));
                                    return bits.join(" · ");
                                }
                                // Keep expanded child rows calm and human (PIDs live in Inspector Technical details unless Flat mode)
                                const bits = [];
                                if (del.p?.state && del.p.state !== "S" && del.p.state !== "I" && del.p.state !== "R")
                                    bits.push(procPage.facts.stateWord(del.p.state));
                                if (!del.indent && del.p?.groupLabel)
                                    bits.push(del.p.groupLabel);
                                if (procPage.flatMode && del.p?.pid)
                                    bits.push(`PID ${del.p.pid}`);
                                return bits.join(" · ");
                            }
                            role: "meta"
                            size: 13
                            wght: 430
                            ink: del.g?.hitLimit ? "attention" : "meta"
                            elide: Text.ElideRight
                        }
                    }

                    S.TText {
                        Layout.preferredWidth: procPage.colCpuW
                        horizontalAlignment: Text.AlignRight
                        readonly property real cv: del.isGroup ? (del.g?.cpuPctTotal ?? 0) : (del.p?.cpuPctTotal ?? 0)
                        text: procPage.facts ? procPage.facts.fmtCpu(cv) : "0.0%"
                        role: "meta"
                        size: 13
                        wght: cv >= 15 ? 560 : 460
                        tabular: true
                        ink: cv >= 40 ? "attention" : (cv >= 5 ? "main" : "sec")
                    }

                    S.TText {
                        Layout.preferredWidth: procPage.colMemW
                        horizontalAlignment: Text.AlignRight
                        readonly property real mv: del.isGroup ? (del.g?.mem ?? 0) : (del.p?.pss ?? 0)
                        text: mv > 0 && procPage.facts ? procPage.facts.gb(mv) : "—"
                        role: "row"
                        size: 13
                        wght: del.isGroup ? 530 : 460
                        tabular: true
                        ink: del.isSel ? "main" : (del.isGroup ? "main" : "sec")
                    }

                    S.TText {
                        visible: procPage.showExtraCols
                        Layout.preferredWidth: procPage.colIoW
                        horizontalAlignment: Text.AlignRight
                        readonly property real iov: del.isGroup
                            ? ((del.g?.ioReadBps ?? 0) + (del.g?.ioWriteBps ?? 0))
                            : ((del.p?.ioReadBps ?? 0) + (del.p?.ioWriteBps ?? 0))
                        text: iov >= 512 && procPage.facts ? procPage.facts.fmtRate(iov) : "—"
                        role: "meta"
                        size: 13
                        tabular: true
                        ink: iov >= 1048576 ? "main" : "meta"
                    }

                    S.TText {
                        visible: procPage.showExtraCols
                        Layout.preferredWidth: procPage.colGpuW
                        horizontalAlignment: Text.AlignRight
                        readonly property real gv: del.isGroup ? (del.g?.gpuMem ?? 0) : (del.p?.gpuMem ?? 0)
                        text: gv >= 1048576 && procPage.facts ? procPage.facts.gb(gv) : "—"
                        role: "meta"
                        size: 13
                        tabular: true
                        ink: gv >= 64 * 1048576 ? "sec" : "meta"
                    }

                    S.TText {
                        visible: procPage.showExtraCols
                        Layout.preferredWidth: procPage.colThrW
                        horizontalAlignment: Text.AlignRight
                        text: String(del.isGroup ? (del.g?.threads ?? 0) : (del.p?.threads ?? 1))
                        role: "meta"
                        size: 13
                        tabular: true
                        ink: "meta"
                    }
                }
            }
            }
        }

        // Crisp consistent footer hairline in BOTH full and split views (exact Pinax footer!)
        Rectangle {
            Layout.fillWidth: true
            height: 1
            color: S.DS.hairlineSoft
        }

        // Honest non-inflating footer counts (30px height aligns hairline & text baseline with Inspector action bar!)
        RowLayout {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.preferredHeight: 30
            spacing: 12

            S.TText {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                elide: Text.ElideRight
                text: {
                    if (!procPage.facts?.snap) return "Loading processes…";
                    const td = procPage.tableData;
                    if (procPage.flatMode)
                        return `${td.procCount} ${td.procCount === 1 ? "process" : "processes"}`;
                    return `${td.groupCount} ${td.groupCount === 1 ? "app & service" : "apps & services"} · ${td.procCount} processes`;
                }
                role: "meta"
                size: 13
                tabular: true
                ink: "meta"
            }

            S.TText {
                visible: !procPage.narrow
                text: procPage.flatMode ? "Select a process to inspect" : "Click a group to expand"
                role: "meta"
                size: 13
                ink: "meta"
            }
        }
    }
}
