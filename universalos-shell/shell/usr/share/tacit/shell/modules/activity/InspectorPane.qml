import QtQuick
import QtQuick.Layouts
import qs.modules.stratum as S

// Stratum Plane 0 Right Split Inspector (exact architectural twin of Pinax pinax_08_inspector.png!):
// Clean top summary, honest Active/Idle status + full metrics incl. GPU, consistent > / v Technical details,
// and bottom-anchored uniform Stratum S.TButton action bar (eliminating the empty bottom void!).
Item {
    id: insp

    property var facts
    property string selectedKey: ""
    property int selectedPid: 0
    property bool showTech: false
    signal closed()
    signal pickPid(int pid, string groupKey)

    readonly property var selGroup: (insp.selectedKey && insp.facts?.snap) ? insp.facts.group(insp.selectedKey) : null
    readonly property var selProc: (insp.selectedPid > 0 && insp.facts?.snap) ? insp.facts.procByPid(insp.selectedPid) : null
    readonly property var detail: (insp.selectedPid > 0 && insp.facts?.inspectedPid === insp.selectedPid) ? insp.facts.pidDetail : null
    readonly property var groupChildren: insp.selGroup ? insp.facts.procsInGroup(insp.selGroup.key).slice(0, 10) : []
    readonly property bool isStuckTarget: !!(insp.facts?.quit && insp.facts.quit.phase === "stuck"
        && (insp.facts.quit.key === insp.selectedKey || (insp.selectedPid > 0 && insp.facts.quit.pid === insp.selectedPid)))

    // Honest live activity state: never report "Idle" when actively reading/writing disk or using CPU!
    readonly property string liveStatus: {
        if (insp.isStuckTarget) return "Not responding";
        const st = insp.selProc?.state ?? insp.detail?.state ?? "";
        if (st === "T" || st === "t") return "Paused";
        if (st === "D") return "Waiting on disk";
        const ioBps = insp.selectedPid > 0
            ? ((insp.selProc?.ioReadBps ?? 0) + (insp.selProc?.ioWriteBps ?? 0))
            : ((insp.selGroup?.ioReadBps ?? 0) + (insp.selGroup?.ioWriteBps ?? 0));
        const cpuPct = insp.selectedPid > 0
            ? (insp.selProc?.cpuPctTotal ?? 0)
            : (insp.selGroup?.cpuPctTotal ?? 0);
        if (st === "R" || ioBps >= 1024 || cpuPct >= 0.5) return "Active";
        return "Idle";
    }

    readonly property bool canSigPid: !!(insp.detail ? insp.detail.canSignal : (insp.selProc?.canSignal ?? false))
    readonly property bool canQuitGroup: !!(insp.selGroup && (insp.selGroup.kind === "app" || insp.selGroup.kind === "left" || insp.selGroup.kind === "agent" || insp.selGroup.kind === "cli") && !insp.selGroup.selfApp)
    readonly property string procRawState: insp.selProc?.state ?? insp.detail?.state ?? "S"

    property string confirmAction: ""   // "" | "term" | "kill" | "quitGroup" | "forceGroup"
    onSelectedKeyChanged: confirmAction = ""
    onSelectedPidChanged: confirmAction = ""

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: 18
        anchors.rightMargin: 18
        anchors.topMargin: 16
        anchors.bottomMargin: 12
        spacing: 12

        // ── Header (each fact said once: category only in subtitle; status lives in Status row below!)
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Column {
                Layout.fillWidth: true
                spacing: 2

                S.TText {
                    width: parent.width
                    text: {
                        if (insp.selectedPid > 0) {
                            const gName = insp.selGroup ? insp.facts.groupLabel(insp.selGroup) : "";
                            const role = insp.selProc?.roleLabel ?? "";
                            if (gName && role && role !== "Main process") return `${gName} · ${role}`;
                            if (gName) return gName;
                            return insp.selProc?.friendlyName || insp.selProc?.comm || insp.detail?.comm || `Process ${insp.selectedPid}`;
                        }
                        if (insp.selGroup) return insp.facts.groupLabel(insp.selGroup);
                        return "Inspector";
                    }
                    role: "section"
                    size: 16
                    wght: 580
                    ink: "main"
                    elide: Text.ElideRight
                }

                S.TText {
                    width: parent.width
                    text: {
                        if (insp.selectedPid > 0) {
                            const cat = insp.selGroup ? insp.facts.categoryLabel(insp.selGroup.category) : "Process";
                            return `${cat} · Process`;
                        }
                        if (insp.selGroup)
                            return `${insp.facts.categoryLabel(insp.selGroup.category)} · ${insp.selGroup.n} ${insp.selGroup.n === 1 ? "process" : "processes"}`;
                        return "Select an app or process";
                    }
                    role: "meta"
                    size: 13
                    ink: "meta"
                    elide: Text.ElideRight
                }
            }

            S.TButton {
                Layout.rightMargin: -8
                icon: "close"
                variant: "word"
                compact: true
                tooltip: "Close inspector"
                onClicked: insp.closed()
            }
        }

        Rectangle {
            Layout.fillWidth: true
            height: 1
            color: S.DS.hairlineSoft
        }

        // ── Empty Selection State
        Item {
            visible: insp.selectedPid === 0 && !insp.selGroup
            Layout.fillWidth: true
            Layout.fillHeight: true

            S.TEmptyState {
                anchors.centerIn: parent
                width: parent.width - 16
                icon: "manage_search"
                title: "Nothing selected"
                message: "Select any app, service, or process to view resource usage and controls."
            }
        }

        // ── Scrollable Metrics + Technical Details
        Flickable {
            visible: insp.selectedPid > 0 || !!insp.selGroup
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: inspBody.implicitHeight + 12
            boundsBehavior: Flickable.StopAtBounds
            clip: true

            Column {
                id: inspBody
                width: parent.width
                spacing: 14

                // ======================== PID METRICS ========================
                Column {
                    visible: insp.selectedPid > 0
                    width: parent.width
                    spacing: 12

                    Column {
                        width: parent.width
                        spacing: 0

                        S.TSpecRow {
                            compact: true; quietKey: true; softDivider: true
                            label: "Status"
                            value: insp.liveStatus
                        }
                        S.TSpecRow {
                            compact: true; quietKey: true; softDivider: true
                            label: "Memory"
                            value: insp.facts ? insp.facts.gb(insp.selProc?.pss ?? insp.detail?.pss ?? 0) : ""
                        }
                        S.TSpecRow {
                            compact: true; quietKey: true; softDivider: true
                            label: "Processor"
                            value: insp.facts ? insp.facts.fmtCpu(insp.selProc?.cpuPctTotal ?? 0) : ""
                        }
                        S.TSpecRow {
                            compact: true; quietKey: true; softDivider: true
                            label: "Graphics memory"
                            value: {
                                const gm = insp.selProc?.gpuMem ?? 0;
                                return gm >= 1048576 && insp.facts ? insp.facts.gb(gm) : "None";
                            }
                        }
                        S.TSpecRow {
                            compact: true; quietKey: true; softDivider: true
                            label: "Disk"
                            value: insp.facts ? insp.facts.fmtProcIo(insp.selProc?.ioReadBps ?? 0, insp.selProc?.ioWriteBps ?? 0) : ""
                        }
                        S.TSpecRow {
                            compact: true; quietKey: true; softDivider: true
                            label: "Threads"
                            value: String(insp.selProc?.threads ?? insp.detail?.threads ?? 1)
                        }
                        S.TSpecRow {
                            compact: true; quietKey: true; divider: false
                            label: "Processor time"
                            value: insp.facts ? insp.facts.fmtCpuTime(insp.selProc?.cpuTimeSec ?? insp.detail?.cpuTimeSec ?? 0) : ""
                        }
                    }

                    // Open Windows (if parent group has windows)
                    Column {
                        visible: (insp.selGroup?.windows?.length ?? 0) > 0
                        width: parent.width
                        spacing: 6

                        Rectangle { width: parent.width; height: 1; color: S.DS.hairlineSoft }
                        S.TText { text: `Windows (${insp.selGroup?.windows?.length ?? 0})`; role: "meta"; size: 13; wght: 540; ink: "meta" }
                        Repeater {
                            model: insp.selGroup?.windows ?? []
                            RowLayout {
                                required property var modelData
                                width: parent.width
                                spacing: 6
                                S.TText {
                                    Layout.fillWidth: true
                                    text: modelData.title || modelData.class || "Window"
                                    role: "meta"
                                    size: 13
                                    ink: "sec"
                                    elide: Text.ElideRight
                                }
                                S.TButton {
                                    text: "Show"
                                    variant: "word"
                                    compact: true
                                    onClicked: insp.facts.act({ address: modelData.address }, "showWindow")
                                }
                            }
                        }
                    }

                    // Consistent Disclosure: > collapsed, v expanded
                    Column {
                        width: parent.width
                        spacing: 8

                        Rectangle { width: parent.width; height: 1; color: S.DS.hairlineSoft }

                        // Consistent Disclosure: > collapsed, v expanded (keyboard accessible!)
                        Item {
                            id: techDisclosure
                            width: parent.width
                            height: 28
                            activeFocusOnTab: visible
                            Accessible.role: Accessible.Button
                            Accessible.name: insp.showTech ? "Hide technical details" : "Show technical details"
                            Keys.onReturnPressed: insp.showTech = !insp.showTech
                            Keys.onEnterPressed: insp.showTech = !insp.showTech
                            Keys.onSpacePressed: insp.showTech = !insp.showTech

                            S.TFocusRing {
                                anchors.fill: parent
                                shown: techDisclosure.activeFocus
                                corner: S.DS.rControl
                            }

                            RowLayout {
                                anchors.fill: parent
                                spacing: 6

                                S.TGlyph {
                                    text: insp.showTech ? "expand_more" : "chevron_right"
                                    size: 16
                                    ink: techMa.containsMouse ? "main" : "meta"
                                }
                                S.TText {
                                    text: "Technical details"
                                    role: "meta"
                                    size: 13
                                    wght: 540
                                    ink: techMa.containsMouse ? "main" : "sec"
                                    Layout.fillWidth: true
                                }
                            }

                            MouseArea {
                                id: techMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onPressed: S.DS.markPointer()
                                onClicked: insp.showTech = !insp.showTech
                            }
                        }

                        S.TText {
                            visible: insp.selectedPid > 0 && (insp.facts?.pidDetailError ?? "").length > 0
                            width: parent.width
                            text: insp.facts?.pidDetailError ?? ""
                            role: "meta"
                            size: 13
                            ink: "attention"
                            wrapMode: Text.WordWrap
                        }

                        Column {
                            visible: insp.showTech
                            width: parent.width
                            spacing: 10

                            Column {
                                width: parent.width
                                spacing: 0

                                S.TSpecRow {
                                    compact: true; quietKey: true; softDivider: true
                                    label: "PID / Parent PID"
                                    value: `${insp.selectedPid} / ${insp.selProc?.ppid ?? insp.detail?.ppid ?? 0}`
                                }
                                S.TSpecRow {
                                    compact: true; quietKey: true; softDivider: true
                                    label: "User"
                                    value: insp.selProc?.user ?? insp.detail?.user ?? ""
                                }
                                S.TSpecRow {
                                    compact: true; quietKey: true; softDivider: true
                                    label: "Single-core CPU"
                                    value: insp.facts ? insp.facts.fmtCpu(insp.selProc?.cpuPctCore ?? 0) : ""
                                }
                                S.TSpecRow {
                                    compact: true; quietKey: true; softDivider: true
                                    label: "Memory (" + ((insp.selProc?.memSource ?? insp.detail?.memSource ?? "rss").toUpperCase()) + " / RSS)"
                                    value: insp.facts ? `${insp.facts.gb(insp.selProc?.pss ?? insp.detail?.pss ?? 0)} / ${insp.facts.gb(insp.selProc?.rss ?? insp.detail?.rss ?? 0)}` : ""
                                }
                                S.TSpecRow {
                                    compact: true; quietKey: true; softDivider: true
                                    label: "Swap"
                                    value: insp.facts ? insp.facts.gb(insp.selProc?.swap ?? insp.detail?.swap ?? 0) : ""
                                }
                                S.TSpecRow {
                                    compact: true; quietKey: true; softDivider: true
                                    label: "Open files / OOM"
                                    value: insp.detail ? `${insp.detail.fdCount ?? 0} FDs · score ${insp.detail.oomScore ?? 0}` : (insp.facts?.pidDetailLoading ? "Reading…" : "—")
                                }
                                S.TSpecRow {
                                    visible: (insp.detail?.memMax ?? 0) > 0
                                    compact: true; quietKey: true; softDivider: true
                                    label: "Memory cap"
                                    value: insp.detail && insp.facts ? `${insp.facts.gb(insp.detail.memMax)} · ${insp.detail.oomKills ?? 0} kills` : ""
                                }
                                S.TSpecRow {
                                    visible: (insp.detail?.exe ?? "").length > 0
                                    compact: true; quietKey: true; softDivider: true
                                    label: "Executable"
                                    value: insp.detail?.exe ?? ""
                                }
                                S.TSpecRow {
                                    visible: (insp.detail?.cwd ?? "").length > 0
                                    compact: true; quietKey: true; softDivider: true
                                    label: "Working folder"
                                    value: insp.detail?.cwd ?? ""
                                }
                                S.TSpecRow {
                                    visible: (insp.detail?.cgroup ?? "").length > 0
                                    compact: true; quietKey: true; divider: false
                                    label: "Control group"
                                    value: insp.detail?.cgroup ?? ""
                                }
                            }

                            Column {
                                width: parent.width
                                spacing: 4

                                RowLayout {
                                    width: parent.width
                                    S.TText { text: "Command line"; role: "meta"; size: 13; wght: 540; ink: "meta" }
                                    Item { Layout.fillWidth: true }
                                    S.TButton {
                                        text: "Copy"
                                        variant: "word"
                                        compact: true
                                        onClicked: insp.facts.copyText(insp.detail?.cmdline || insp.selProc?.cmdline || "")
                                    }
                                }

                                S.MaterialSurface {
                                    width: parent.width
                                    implicitHeight: cmdText.implicitHeight + 16
                                    radius: S.DS.rControl
                                    role: 0
                                    fillColor: S.DS.washWell
                                    edgeColor: "transparent"

                                    S.TText {
                                        id: cmdText
                                        anchors.fill: parent
                                        anchors.margins: 8
                                        text: insp.detail?.cmdline || insp.selProc?.cmdline || "—"
                                        role: "mono"
                                        size: 13
                                        ink: "sec"
                                        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                                    }
                                }
                            }

                            Column {
                                visible: (insp.detail?.sockets?.length ?? 0) > 0
                                width: parent.width
                                spacing: 4

                                S.TText {
                                    text: `Open sockets (${insp.detail?.sockets?.length ?? 0})`
                                    role: "meta"
                                    size: 13
                                    wght: 540
                                    ink: "meta"
                                }

                                Repeater {
                                    model: insp.detail?.sockets ?? []
                                    S.TText {
                                        required property var modelData
                                        width: parent.width
                                        text: modelData.state === "LISTEN"
                                            ? `${modelData.proto} ${modelData.local} (LISTEN)`
                                            : `${modelData.proto} ${modelData.local} → ${modelData.remote} (${modelData.state})`
                                        role: "mono"
                                        size: 13
                                        ink: "sec"
                                        elide: Text.ElideMiddle
                                    }
                                }
                            }

                            Column {
                                visible: (insp.detail?.parentChain?.length ?? 0) > 1
                                width: parent.width
                                spacing: 4

                                S.TText { text: "Parent chain"; role: "meta"; size: 13; wght: 540; ink: "meta" }

                                Flow {
                                    width: parent.width
                                    spacing: 4
                                    Repeater {
                                        model: insp.detail?.parentChain ?? []
                                        Row {
                                            required property var modelData
                                            required property int index
                                            spacing: 4

                                            S.TText {
                                                visible: index > 0
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "›"
                                                role: "meta"
                                                size: 14
                                                ink: "meta"
                                            }
                                            S.TButton {
                                                text: `${modelData.comm} (${modelData.pid})`
                                                variant: modelData.pid === insp.selectedPid ? "elevated" : "subtle"
                                                compact: true
                                                onClicked: insp.pickPid(modelData.pid, insp.facts?.procByPid(modelData.pid)?.groupKey ?? "")
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ======================== GROUP METRICS ========================
                Column {
                    visible: insp.selectedPid === 0 && !!insp.selGroup
                    width: parent.width
                    spacing: 12

                    Column {
                        width: parent.width
                        spacing: 0

                        S.TSpecRow {
                            compact: true; quietKey: true; softDivider: true
                            label: "Status"
                            value: insp.liveStatus
                        }
                        S.TSpecRow {
                            compact: true; quietKey: true; softDivider: true
                            label: "Memory"
                            value: insp.facts && insp.selGroup ? insp.facts.gb(insp.selGroup.mem) : ""
                        }
                        S.TSpecRow {
                            visible: (insp.selGroup?.swap ?? 0) >= 1048576
                            compact: true; quietKey: true; softDivider: true
                            label: "Swap"
                            value: insp.facts && insp.selGroup ? insp.facts.gb(insp.selGroup.swap) : ""
                        }
                        S.TSpecRow {
                            compact: true; quietKey: true; softDivider: true
                            label: "Processor"
                            value: insp.facts && insp.selGroup ? insp.facts.fmtCpu(insp.selGroup.cpuPctTotal ?? 0) : ""
                        }
                        S.TSpecRow {
                            compact: true; quietKey: true; softDivider: true
                            label: "Graphics memory"
                            value: {
                                const gm = insp.selGroup?.gpuMem ?? 0;
                                return gm >= 1048576 && insp.facts ? insp.facts.gb(gm) : "None";
                            }
                        }
                        S.TSpecRow {
                            compact: true; quietKey: true; softDivider: true
                            label: "Disk"
                            value: insp.facts && insp.selGroup ? insp.facts.fmtProcIo(insp.selGroup.ioReadBps ?? 0, insp.selGroup.ioWriteBps ?? 0) : ""
                        }
                        S.TSpecRow {
                            compact: true; quietKey: true; divider: false
                            label: "Threads"
                            value: String(insp.selGroup?.threads ?? 0)
                        }
                    }

                    Column {
                        visible: (insp.selGroup?.windows?.length ?? 0) > 0
                        width: parent.width
                        spacing: 6

                        Rectangle { width: parent.width; height: 1; color: S.DS.hairlineSoft }
                        S.TText { text: `Windows (${insp.selGroup?.windows?.length ?? 0})`; role: "meta"; size: 13; wght: 540; ink: "meta" }
                        Repeater {
                            model: insp.selGroup?.windows ?? []
                            RowLayout {
                                required property var modelData
                                width: parent.width
                                spacing: 6
                                S.TText {
                                    Layout.fillWidth: true
                                    text: modelData.title || modelData.class || "Window"
                                    role: "meta"
                                    size: 13
                                    ink: "sec"
                                    elide: Text.ElideRight
                                }
                                S.TButton {
                                    text: "Show"
                                    variant: "word"
                                    compact: true
                                    onClicked: insp.facts.act({ address: modelData.address }, "showWindow")
                                }
                            }
                        }
                    }

                    Column {
                        visible: insp.groupChildren.length > 0
                        width: parent.width
                        spacing: 4

                        Rectangle { width: parent.width; height: 1; color: S.DS.hairlineSoft }
                        S.TText { text: `Processes (${insp.selGroup?.n ?? 0})`; role: "meta"; size: 13; wght: 540; ink: "meta" }

                        Repeater {
                            model: insp.groupChildren
                            S.TSpecRow {
                                required property var modelData
                                required property int index
                                compact: true
                                interactive: true
                                chevron: true
                                softDivider: true
                                divider: index < insp.groupChildren.length - 1
                                label: modelData.roleLabel || modelData.friendlyName || modelData.comm
                                value: insp.facts ? `${insp.facts.gb(modelData.pss)} · ${insp.facts.fmtCpu(modelData.cpuPctTotal ?? 0)}` : ""
                                onClicked: insp.pickPid(modelData.pid, insp.selGroup.key)
                            }
                        }
                    }
                }
            }
        }

        // ── Bottom-Anchored Stratum Action Bar (exact Pinax Inspector pattern — eliminates empty bottom void!)
        Column {
            visible: insp.selectedPid > 0 || !!insp.selGroup
            Layout.fillWidth: true
            spacing: 10

            Rectangle { width: parent.width; height: 1; color: S.DS.hairlineSoft }

            // PID Actions (30px height matches Processes footer hairline & baseline across the gutter!)
            RowLayout {
                visible: insp.selectedPid > 0 && insp.canSigPid && insp.confirmAction === ""
                width: parent.width
                height: 30
                spacing: 8

                S.TButton {
                    text: insp.procRawState === "T" ? "Resume" : "Pause"
                    variant: "subtle"
                    compact: true
                    onClicked: insp.facts.signalPid(insp.selectedPid, insp.procRawState === "T" ? "CONT" : "STOP")
                }
                S.TButton {
                    text: "Quit"
                    variant: "elevated"
                    compact: true
                    onClicked: insp.confirmAction = "term"
                }
                Item { Layout.fillWidth: true }
                S.TButton {
                    Layout.rightMargin: -10
                    text: "Force quit"
                    variant: "risk"
                    compact: true
                    onClicked: insp.confirmAction = "kill"
                }
            }

            RowLayout {
                visible: insp.selectedPid > 0 && insp.canSigPid && (insp.confirmAction === "term" || insp.confirmAction === "kill")
                width: parent.width
                height: 30
                spacing: 8

                S.TButton {
                    text: insp.confirmAction === "kill" ? "Force quit now" : "Confirm quit"
                    variant: "risk"
                    compact: true
                    onClicked: {
                        const sig = insp.confirmAction === "kill" ? "KILL" : "TERM";
                        insp.confirmAction = "";
                        insp.facts.signalPid(insp.selectedPid, sig);
                    }
                }
                Item { Layout.fillWidth: true }
                S.TButton {
                    Layout.rightMargin: -10
                    text: "Cancel"
                    variant: "word"
                    compact: true
                    onClicked: insp.confirmAction = ""
                }
            }

            // Group Actions
            RowLayout {
                visible: insp.selectedPid === 0 && !!insp.selGroup && insp.confirmAction === "" && (insp.canQuitGroup || (insp.selGroup?.windows?.length ?? 0) > 0)
                width: parent.width
                height: 30
                spacing: 8

                S.TButton {
                    visible: (insp.selGroup?.windows?.length ?? 0) > 0
                    text: "Focus"
                    variant: "subtle"
                    compact: true
                    onClicked: insp.facts.act(insp.selGroup, "focus")
                }
                S.TButton {
                    visible: insp.selGroup?.kind === "agent" && !!(insp.selGroup?.session?.id)
                    text: "Open in Praxis"
                    variant: "subtle"
                    compact: true
                    onClicked: insp.facts.act(insp.selGroup, "praxis")
                }
                S.TButton {
                    visible: insp.canQuitGroup
                    text: (insp.selGroup?.kind === "agent" || insp.selGroup?.kind === "cli") ? "Close session" : "Quit"
                    variant: "elevated"
                    compact: true
                    onClicked: insp.confirmAction = "quitGroup"
                }
                Item { Layout.fillWidth: true }
                S.TButton {
                    Layout.rightMargin: -10
                    visible: insp.canQuitGroup && insp.selGroup?.kind !== "agent" && insp.selGroup?.kind !== "cli"
                    text: "Force quit"
                    variant: "risk"
                    compact: true
                    onClicked: insp.confirmAction = "forceGroup"
                }
            }

            RowLayout {
                visible: insp.selectedPid === 0 && (insp.confirmAction === "quitGroup" || insp.confirmAction === "forceGroup")
                width: parent.width
                height: 30
                spacing: 8
                S.TButton {
                    text: insp.confirmAction === "forceGroup"
                        ? "Force quit now"
                        : ((insp.selGroup?.kind === "agent" || insp.selGroup?.kind === "cli") ? "Close now" : "Confirm quit")
                    variant: "risk"
                    compact: true
                    onClicked: {
                        const act = insp.confirmAction === "forceGroup" ? "forceQuit" : "quit";
                        insp.confirmAction = "";
                        insp.facts.act(insp.selGroup, act);
                    }
                }
                Item { Layout.fillWidth: true }
                S.TButton {
                    Layout.rightMargin: -10
                    text: "Cancel"
                    variant: "word"
                    compact: true
                    onClicked: insp.confirmAction = ""
                }
            }

            S.TText {
                visible: (insp.selectedPid > 0 && !insp.canSigPid) || (insp.selectedPid === 0 && !!insp.selGroup && !insp.canQuitGroup && (insp.selGroup?.windows?.length ?? 0) === 0)
                width: parent.width
                text: insp.selGroup?.selfApp
                    ? "Activity cannot quit itself while monitoring."
                    : insp.selectedPid === 0 && insp.selGroup
                    ? "Background service — select an individual process to inspect."
                    : (insp.detail?.protectedReason || "Protected core process — read-only inspection.")
                role: "meta"
                size: 13
                ink: "meta"
                wrapMode: Text.WordWrap
            }
        }
    }
}
