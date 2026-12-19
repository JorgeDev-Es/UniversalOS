import QtQuick
import QtQuick.Layouts
import qs.modules.stratum as S

// Overview sheet on Stratum Plane 0 (matching Settings & Stratum Activity reference):
// Hero + 3 typographic telemetry figures, reconciled 4-segment Memory bar (Available vs Unallocated),
// clean Stratum Processor + Live Activity rows (ZERO 6-card KPI wall, ZERO nested bento boxes), and 3-row top consumers.
Item {
    id: ov
    property var facts
    property bool showMemDetails: false
    signal inspectGroup(string key)
    signal openProcesses(string sortBy)

    readonly property var model: visible ? (facts?.overview ?? null) : null
    readonly property bool wide: width >= 740
    readonly property bool wideConsumers: width >= 820
    readonly property bool compactLists: flick.height > 0 && flick.height < 1020

    function segColor(tone) {
        if (tone === "accent") return S.DS.accent;
        if (tone === "sec") return Qt.rgba(Qt.color(S.DS.inkMain).r, Qt.color(S.DS.inkMain).g, Qt.color(S.DS.inkMain).b, 0.44);
        if (tone === "meta") return Qt.rgba(Qt.color(S.DS.inkMeta).r, Qt.color(S.DS.inkMeta).g, Qt.color(S.DS.inkMeta).b, 0.34);
        if (tone === "tint") return Qt.rgba(Qt.color(S.DS.inkMeta).r, Qt.color(S.DS.inkMeta).g, Qt.color(S.DS.inkMeta).b, 0.22);
        return "transparent";
    }

    Flickable {
        id: flick
        anchors.fill: parent
        anchors.bottomMargin: 8
        contentWidth: width
        contentHeight: body.implicitHeight + 48
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        Column {
            id: body
            x: 28
            y: 28
            width: Math.max(320, flick.width - 56)
            spacing: ov.compactLists ? 18 : 22

            // ── Stratum Hero + 3 Key Typographic Figures (exact activity_01_now Stratum signature — zero KPI boxes!)
            RowLayout {
                width: parent.width
                spacing: 24

                Column {
                    Layout.fillWidth: true
                    spacing: 6

                    S.TText {
                        width: parent.width
                        text: ov.facts?.readerFailed
                            ? "Activity can't read system data"
                            : (ov.model?.headline ?? "Reading system activity…")
                        role: "display"
                        size: 36
                        wght: 310
                        ink: (ov.model?.alarm ?? false) ? "attention" : "main"
                        wrapMode: Text.WordWrap
                    }

                    S.TText {
                        visible: (ov.model?.subline ?? "").length > 0
                        width: parent.width
                        text: ov.model ? `${ov.model.cpu.userProcCount ?? 0} running processes across ${ov.model.cpu.n ?? 0} cores` : ""
                        role: "row"
                        size: 14
                        wght: 420
                        ink: "meta"
                        wrapMode: Text.WordWrap
                    }
                }

                // 3 clean Stratum figures (Processor · Memory · Power)
                Row {
                    visible: !!ov.model
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 26

                    Column {
                        spacing: 2
                        S.TText {
                            text: ov.facts && ov.model ? ov.facts.fmtCpu(ov.model.cpu.busyPct ?? 0) : "—"
                            role: "section"
                            size: 20
                            wght: 580
                            tabular: true
                            ink: (ov.model?.cpu?.busyPct ?? 0) >= 85 ? "attention" : "main"
                        }
                        S.TText {
                            text: "Processor"
                            role: "meta"
                            size: 13
                            ink: "meta"
                        }
                    }

                    Column {
                        spacing: 2
                        S.TText {
                            text: ov.model?.memSummary?.usedLabel?.replace(" used", "") ?? "—"
                            role: "section"
                            size: 20
                            wght: 580
                            tabular: true
                            ink: (ov.facts?.memAlarm ?? false) ? "attention" : "main"
                        }
                        S.TText {
                            text: `of ${ov.model?.memSummary?.totalLabel ?? ""}`
                            role: "meta"
                            size: 13
                            tabular: true
                            ink: "meta"
                        }
                    }

                    Column {
                        spacing: 2
                        S.TText {
                            text: ov.model?.power?.value ?? "AC"
                            role: "section"
                            size: 20
                            wght: 580
                            tabular: true
                            ink: (ov.model?.power?.warn ?? false) ? "attention" : "main"
                        }
                        S.TText {
                            text: ov.model?.power?.sub ?? "Power"
                            role: "meta"
                            size: 13
                            tabular: true
                            ink: "meta"
                        }
                    }
                }
            }

            // ── Honest 4-Segment Memory Bar (Available vs Unallocated cleanly reconciled, visible ring swatch!)
            Column {
                visible: !!ov.model
                width: parent.width
                spacing: 10

                Gauge {
                    width: parent.width
                    segments: ov.model?.memSummary?.segments ?? []
                    word: ov.model?.memSummary?.availableLabel ?? ""
                    warn: ov.facts?.memAlarm ?? false
                }

                RowLayout {
                    width: parent.width
                    spacing: 16

                    Flow {
                        Layout.fillWidth: true
                        spacing: 16

                        Repeater {
                            model: ov.model?.memSummary?.rows ?? []

                            Row {
                                required property var modelData
                                spacing: 6

                                Rectangle {
                                    width: 8
                                    height: 8
                                    radius: 4
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: ov.segColor(modelData.tone)
                                    // Quiet subtle ring for Cached & Free so Free never visually shouts louder than System
                                    border.width: (modelData.tone === "well" || modelData.tone === "tint") ? 1 : 0
                                    border.color: modelData.tone === "well"
                                        ? Qt.rgba(Qt.color(S.DS.inkMeta).r, Qt.color(S.DS.inkMeta).g, Qt.color(S.DS.inkMeta).b, 0.48)
                                        : Qt.rgba(Qt.color(S.DS.inkMeta).r, Qt.color(S.DS.inkMeta).g, Qt.color(S.DS.inkMeta).b, 0.34)
                                }

                                S.TText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: `${modelData.label} ${modelData.value}`
                                    role: "meta"
                                    size: 13
                                    tabular: true
                                    ink: "sec"
                                }
                            }
                        }
                    }

                    // Consistent disclosure chevron: > collapsed, v expanded (flush right with content grid!)
                    S.TButton {
                        Layout.rightMargin: -11
                        icon: ov.showMemDetails ? "expand_more" : "chevron_right"
                        text: "Details"
                        variant: "word"
                        compact: true
                        onClicked: ov.showMemDetails = !ov.showMemDetails
                    }
                }

                // Progressive disclosure: full /proc/meminfo on click
                S.TSettingsGroup {
                    visible: ov.showMemDetails
                    width: parent.width

                    Repeater {
                        model: ov.showMemDetails ? (ov.model?.memRows ?? []) : []
                        S.TSpecRow {
                            required property var modelData
                            required property int index
                            compact: true
                            quietKey: true
                            softDivider: true
                            divider: index < (ov.model?.memRows?.length ?? 1) - 1
                            label: modelData.label
                            value: modelData.value
                        }
                    }
                }
            }

            Rectangle { visible: !!ov.model; width: parent.width; height: 1; color: S.DS.hairlineSoft }

            // ── Open 2-Column Hardware Instruments directly on Plane 0 (Processor | System activity)
            GridLayout {
                visible: !!ov.model
                width: parent.width
                columns: ov.wide ? 2 : 1
                columnSpacing: 32
                rowSpacing: 20

                // Left: Per-Core Processor Meter + Clock/GPU
                ColumnLayout {
                    id: cpuCol
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.alignment: Qt.AlignTop
                    spacing: 10
                    property int hoveredCoreIndex: -1

                    RowLayout {
                        Layout.fillWidth: true
                        S.TText { text: "Processor"; role: "section"; size: 15; wght: 560; ink: "main" }
                        Item { Layout.fillWidth: true }
                        S.TText {
                            text: {
                                const cores = ov.model?.cores ?? [];
                                if (cpuCol.hoveredCoreIndex >= 0 && cpuCol.hoveredCoreIndex < cores.length) {
                                    const hc = cores[cpuCol.hoveredCoreIndex];
                                    return `Core ${(hc.id ?? cpuCol.hoveredCoreIndex) + 1} · ${Math.round(hc.busyPct ?? 0)}%`;
                                }
                                const c = ov.model?.cpu;
                                if (!c || c.userPct === null || c.userPct === undefined) return "";
                                const tot = Math.round((c.busyPct ?? 0) * 10) / 10;
                                const usr = Math.min(tot, Math.round((c.userPct ?? 0) * 10) / 10);
                                const sys = Math.max(0, Math.round((tot - usr) * 10) / 10);
                                return `User ${usr.toFixed(1)}% · System ${sys.toFixed(1)}%`;
                            }
                            role: "meta"
                            size: 13
                            tabular: true
                            ink: cpuCol.hoveredCoreIndex >= 0 ? "main" : "meta"
                        }
                    }

                    // Adaptive Stratum per-core meter: full per-bar labels when <= 12 cores fit,
                    // compact skyline histogram + hover readout + clean range axis on 16/24/32/64+ cores.
                    Column {
                        id: coreBarsBox
                        Layout.fillWidth: true
                        spacing: 4
                        clip: true
                        readonly property int coreCount: Math.max(1, (ov.model?.cores ?? []).length)
                        readonly property bool compactCores: coreCount > 12 || width < coreCount * 30
                        readonly property int barSpacing: compactCores ? (coreCount > 32 ? 2 : 3) : 6
                        readonly property int barW: Math.max(2, Math.floor((Math.max(0, width) - (coreCount - 1) * barSpacing) / coreCount))
                        readonly property int totalBarsW: coreCount * barW + (coreCount - 1) * barSpacing

                        Row {
                            id: coreBarsRow
                            x: Math.max(0, Math.floor((coreBarsBox.width - coreBarsBox.totalBarsW) * 0.5))
                            width: Math.min(coreBarsBox.width, coreBarsBox.totalBarsW)
                            height: coreBarsBox.compactCores ? 68 : 92
                            spacing: coreBarsBox.barSpacing

                            Repeater {
                                model: ov.model?.cores ?? []

                                ColumnLayout {
                                    id: coreSlot
                                    required property var modelData
                                    required property int index
                                    width: coreBarsBox.barW
                                    height: coreBarsRow.height
                                    spacing: 4

                                    HoverHandler {
                                        onHoveredChanged: {
                                            if (hovered) cpuCol.hoveredCoreIndex = coreSlot.index;
                                            else if (cpuCol.hoveredCoreIndex === coreSlot.index) cpuCol.hoveredCoreIndex = -1;
                                        }
                                    }

                                    S.TText {
                                        visible: !coreBarsBox.compactCores
                                        Layout.alignment: Qt.AlignHCenter
                                        text: `${Math.round(coreSlot.modelData.busyPct ?? 0)}%`
                                        role: "meta"
                                        size: 13
                                        tabular: true
                                        ink: (coreSlot.modelData.busyPct ?? 0) >= 80 ? "attention" : "sec"
                                    }

                                    Item {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true

                                        Rectangle {
                                            anchors.fill: parent
                                            radius: Math.min(4, coreBarsBox.barW * 0.45)
                                            color: cpuCol.hoveredCoreIndex === coreSlot.index ? S.DS.washHover : S.DS.washWell
                                        }

                                        Rectangle {
                                            readonly property real pctVal: Math.max(0, Math.min(100, coreSlot.modelData.busyPct ?? 0))
                                            readonly property real frac: pctVal / 100.0
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.bottom: parent.bottom
                                            height: pctVal >= 0.5 ? Math.max(2, Math.round(parent.height * frac)) : 0
                                            radius: Math.min(4, Math.min(coreBarsBox.barW * 0.45, height * 0.5))
                                            color: pctVal >= 80 ? S.DS.attention : S.DS.accent
                                            opacity: cpuCol.hoveredCoreIndex === coreSlot.index ? 1.0 : (pctVal >= 50 ? 0.92 : 0.72)
                                            Behavior on height {
                                                NumberAnimation {
                                                    duration: S.DS.dur(220)
                                                    easing.type: Easing.BezierSpline
                                                    easing.bezierCurve: S.DS.easeArrive
                                                }
                                            }
                                        }
                                    }

                                    S.TText {
                                        visible: !coreBarsBox.compactCores
                                        Layout.alignment: Qt.AlignHCenter
                                        text: String((coreSlot.modelData.id ?? 0) + 1)
                                        role: "meta"
                                        size: 13
                                        tabular: true
                                        ink: "meta"
                                    }
                                }
                            }
                        }

                        // Quiet range ticks under compact high-core histograms (never collides or overflows)
                        Item {
                            visible: coreBarsBox.compactCores
                            width: parent.width
                            height: 18

                            S.TText {
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Core 1"
                                role: "meta"
                                size: 12
                                tabular: true
                                ink: "meta"
                            }
                            S.TText {
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.verticalCenter: parent.verticalCenter
                                text: String(Math.ceil(coreBarsBox.coreCount / 2))
                                role: "meta"
                                size: 12
                                tabular: true
                                ink: "faint"
                            }
                            S.TText {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                text: `Core ${coreBarsBox.coreCount}`
                                role: "meta"
                                size: 12
                                tabular: true
                                ink: "meta"
                            }
                        }
                    }

                    Column {
                        Layout.fillWidth: true
                        spacing: 0

                        S.TSpecRow {
                            compact: true; quietKey: true; softDivider: true
                            label: "Clock & temperature"
                            value: {
                                const c = ov.model?.cpu;
                                const parts = [];
                                if (c?.freqMhz) parts.push(`${(c.freqMhz / 1000).toFixed(2)} GHz`);
                                if (c?.tempC !== null && c?.tempC !== undefined) parts.push(`${Math.round(c.tempC)}°C`);
                                return parts.length > 0 ? parts.join(" · ") : "—";
                            }
                        }
                        S.TSpecRow {
                            compact: true; quietKey: true; divider: false
                            label: "Graphics"
                            value: {
                                const g = ov.model?.gpu;
                                if (!g) return "—";
                                const parts = [g.shortName];
                                if (g.memLabel) parts.push(`${g.memLabel} memory`);
                                if (g.tempC !== null && g.tempC !== undefined) parts.push(`${Math.round(g.tempC)}°C`);
                                return parts.join(" · ");
                            }
                        }
                    }
                }

                // Right: Live Disk & Network (instantaneous throughput rates only — Swap lives in Memory > Details)
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.alignment: Qt.AlignTop
                    spacing: 10

                    S.TText { text: "Live activity"; role: "section"; size: 15; wght: 560; ink: "main" }

                    Column {
                        Layout.fillWidth: true
                        spacing: 0

                        S.TSpecRow {
                            compact: true; quietKey: true; softDivider: true
                            label: "Disk reading"
                            value: ov.facts && ov.model ? ov.facts.fmtRate(ov.model.diskIo.readBps) : "0 B/s"
                        }
                        S.TSpecRow {
                            compact: true; quietKey: true; softDivider: true
                            label: "Disk writing"
                            value: ov.facts && ov.model ? ov.facts.fmtRate(ov.model.diskIo.writeBps) : "0 B/s"
                        }
                        S.TSpecRow {
                            compact: true; quietKey: true; softDivider: true
                            label: `${ov.model?.net?.label ?? "Network"} download`
                            value: ov.facts && ov.model ? ov.facts.fmtRate(ov.model.net.rxBps) : "0 B/s"
                        }
                        S.TSpecRow {
                            compact: true; quietKey: true; divider: false
                            label: `${ov.model?.net?.label ?? "Network"} upload`
                            value: ov.facts && ov.model ? ov.facts.fmtRate(ov.model.net.txBps) : "0 B/s"
                        }
                    }
                }
            }

            Rectangle { visible: !!ov.model; width: parent.width; height: 1; color: S.DS.hairlineSoft }

            // ── Ranked Top Consumers (stacks cleanly when <820px so process names & counts never double-truncate!)
            GridLayout {
                visible: !!ov.model
                width: parent.width
                columns: ov.wideConsumers ? 2 : 1
                columnSpacing: 32
                rowSpacing: 16

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.alignment: Qt.AlignTop
                    spacing: 4

                    RowLayout {
                        Layout.fillWidth: true
                        S.TText { text: "Top memory"; role: "section"; size: 15; wght: 560; ink: "main" }
                        Item { Layout.fillWidth: true }
                        S.TButton {
                            Layout.rightMargin: -10
                            text: "All processes →"
                            variant: "word"
                            compact: true
                            onClicked: ov.openProcesses("mem")
                        }
                    }

                    Band {
                        Layout.fillWidth: true
                        wrap: true
                        showDividers: true
                        rowHeight: 38
                        c1Width: 70
                        items: (ov.model?.topMem ?? []).slice(0, ov.compactLists ? 3 : 4)
                        onOpened: it => ov.inspectGroup(it.key)
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.alignment: Qt.AlignTop
                    spacing: 4

                    RowLayout {
                        Layout.fillWidth: true
                        S.TText { text: "Top processor"; role: "section"; size: 15; wght: 560; ink: "main" }
                        Item { Layout.fillWidth: true }
                        S.TButton {
                            Layout.rightMargin: -10
                            text: "All by processor →"
                            variant: "word"
                            compact: true
                            onClicked: ov.openProcesses("cpu")
                        }
                    }

                    Band {
                        visible: (ov.model?.topCpu?.length ?? 0) > 0
                        Layout.fillWidth: true
                        wrap: true
                        showDividers: true
                        rowHeight: 38
                        c1Width: 54
                        items: (ov.model?.topCpu ?? []).slice(0, ov.compactLists ? 3 : 4)
                        onOpened: it => ov.inspectGroup(it.key)
                    }

                    S.TText {
                        visible: (ov.model?.topCpu?.length ?? 0) === 0
                        topPadding: 8
                        text: "No processes currently above 0.1% processor load"
                        role: "meta"
                        size: 13
                        ink: "meta"
                    }
                }
            }

            // ── Windowless background apps (only genuine windowless apps)
            Band {
                visible: (ov.model?.backgroundApps?.length ?? 0) > 0
                width: parent.width
                label: "Running in background"
                wrap: true
                reserveLane: true
                showDividers: true
                items: ov.model?.backgroundApps ?? []
                onOpened: it => ov.inspectGroup(it.key)
                onAct: (it, what) => ov.facts.act(it, what)
            }
        }
    }

    // Soft bottom scroll fade ONLY when real content extends past the viewport edge (never dims clean fitting rows)
    Rectangle {
        visible: (body.y + body.implicitHeight) > (flick.contentY + flick.height - 2)
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 32
        gradient: Gradient {
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 1.0; color: Qt.rgba(S.DS.baseWarm.r, S.DS.baseWarm.g, S.DS.baseWarm.b, S.DS.sheetAlpha * 0.45) }
        }
    }
}
