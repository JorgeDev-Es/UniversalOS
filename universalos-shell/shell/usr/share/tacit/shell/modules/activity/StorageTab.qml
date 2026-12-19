import QtQuick
import QtQuick.Layouts
import qs.modules.stratum as S

// Storage sheet on Stratum Plane 0:
// Hero + 3-segment truthful Used/Reserved/Free bar, calm Stratum low-space notice,
// compact balanced Disk + Active Processes strip (ZERO 54px empty void, ZERO dark nested boxes),
// safe-first cleanup (subtle Stratum buttons — ZERO screaming peach trash CTA!), and 4+ Largest folders above the fold.
Item {
    id: stPage

    property var facts
    property string expandedBucket: ""
    property bool showAllFolders: false
    property bool showOtherVolumes: false
    property bool showDriveTech: false
    signal inspectPid(int pid, string groupKey)

    readonly property var model: visible ? (facts?.diskPage() ?? null) : null
    readonly property var primaryMount: (stPage.model?.primaryMounts ?? [])[0] ?? null

    Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: width
        contentHeight: body.implicitHeight + 40
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        Column {
            id: body
            x: 28
            y: 26
            width: Math.max(320, flick.width - 56)
            spacing: 15

            // ── Storage Hero + Truthful 3-Segment Capacity Bar (Used | Reserved | Free)
            Column {
                width: parent.width
                spacing: 8

                RowLayout {
                    width: parent.width
                    spacing: 16

                    Column {
                        Layout.fillWidth: true
                        spacing: 4

                        S.TText {
                            width: parent.width
                            text: stPage.facts?.readerFailed
                                ? "Activity can't read storage data"
                                : (stPage.model?.headline ?? "Measuring storage…")
                            role: "display"
                            size: 28
                            wght: 430
                            ink: "main"
                            wrapMode: Text.WordWrap
                        }

                        S.TText {
                            visible: (stPage.model?.rest ?? "").length > 0
                            width: parent.width
                            text: stPage.model?.rest ?? ""
                            role: "row"
                            size: 14
                            ink: "sec"
                            wrapMode: Text.WordWrap
                        }

                        S.TText {
                            visible: (stPage.facts?.problem ?? "").length > 0 || (stPage.facts?.notice ?? "").length > 0
                            width: parent.width
                            text: (stPage.facts?.problem ?? "") || (stPage.facts?.notice ?? "")
                            role: "meta"
                            size: 13
                            ink: (stPage.facts?.problem ?? "").length > 0 ? "risk" : "accent"
                        }
                    }

                    S.TButton {
                        Layout.alignment: Qt.AlignTop
                        icon: "refresh"
                        text: stPage.facts?.diskScanning ? "Scanning…" : "Rescan"
                        enabled: !(stPage.facts?.diskScanning ?? false)
                        variant: "subtle"
                        compact: true
                        onClicked: stPage.facts.act({}, "rescanDisk")
                    }
                }

                // 3-segment truthful bar: Used (accent/attention) + Reserved (meta stone) + Free (recessed well)
                Gauge {
                    visible: !!stPage.primaryMount
                    width: parent.width
                    segments: {
                        const m = stPage.primaryMount;
                        if (!m || m.total <= 0) return [];
                        return [
                            { frac: m.used / m.total, tone: stPage.model?.lowSpace ? "attention" : "accent" },
                            { frac: (m.reserved ?? 0) / m.total, tone: "meta" }
                        ];
                    }
                    word: stPage.primaryMount ? `${stPage.primaryMount.usedPct}% used` : ""
                    warn: !!(stPage.model?.lowSpace)
                }

                RowLayout {
                    visible: !!stPage.primaryMount
                    width: parent.width
                    spacing: 12

                    S.TText {
                        text: {
                            const m = stPage.primaryMount;
                            if (!m || !stPage.facts) return "";
                            const res = (m.reserved ?? 0) >= 104857600 ? ` · ${stPage.facts.diskGb(m.reserved)} reserved by system` : "";
                            return `${stPage.facts.diskGb(m.used)} used${res}`;
                        }
                        role: "meta"
                        size: 13
                        tabular: true
                        ink: "meta"
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                    }

                    S.TButton {
                        visible: (stPage.model?.systemMounts?.length ?? 0) > 0
                        icon: stPage.showOtherVolumes ? "expand_more" : "chevron_right"
                        text: `Partitions (${stPage.model?.systemMounts?.length ?? 0})`
                        variant: "word"
                        compact: true
                        onClicked: stPage.showOtherVolumes = !stPage.showOtherVolumes
                    }

                    S.TButton {
                        Layout.rightMargin: -11
                        icon: stPage.showDriveTech ? "expand_more" : "chevron_right"
                        text: "Drive details"
                        variant: "word"
                        compact: true
                        onClicked: stPage.showDriveTech = !stPage.showDriveTech
                    }
                }

                S.TSettingsGroup {
                    visible: stPage.showDriveTech || stPage.showOtherVolumes
                    width: parent.width

                    Repeater {
                        model: stPage.showDriveTech ? (stPage.model?.primaryMounts ?? []) : []
                        S.TSpecRow {
                            required property var modelData
                            compact: true; quietKey: true; softDivider: true
                            label: `${modelData.friendlyName} (${modelData.mount})`
                            value: `${modelData.device} · ${modelData.fstype}`
                        }
                    }

                    Repeater {
                        model: stPage.showOtherVolumes ? (stPage.model?.systemMounts ?? []) : []
                        S.TSpecRow {
                            required property var modelData
                            required property int index
                            compact: true; quietKey: true; softDivider: true
                            divider: index < (stPage.model?.systemMounts?.length ?? 1) - 1
                            label: stPage.showDriveTech ? `${modelData.friendlyName} (${modelData.mount} · ${modelData.device} · ${modelData.fstype})` : modelData.friendlyName
                            value: stPage.facts ? `${stPage.facts.diskGb(modelData.used)} of ${stPage.facts.diskGb(modelData.total)} (${modelData.usedPct}%)` : ""
                        }
                    }
                }
            }

            // ── Calm Stratum Low-Space Banner (no duplicated button!)
            S.TStratumBanner {
                width: parent.width
                inset: 0
                shown: stPage.model?.lowSpace ?? false
                tone: "accent"
                text: "Storage is running low — clear temporary caches or inspect your largest folders below."
            }

            // ── Compact Balanced Live Disk + Active Processes Strip directly on Plane 0 (ZERO empty void!)
            GridLayout {
                width: parent.width
                columns: stPage.width >= 660 ? 2 : 1
                columnSpacing: 32
                rowSpacing: 14

                Column {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.alignment: Qt.AlignTop
                    spacing: 4

                    RowLayout {
                        width: parent.width
                        S.TText { text: "Drive throughput"; role: "section"; size: 15; wght: 560; ink: "main" }
                        Item { Layout.fillWidth: true }
                        S.TText {
                            text: {
                                const dev = (stPage.model?.diskIo?.devices ?? [])[0] ?? null;
                                return dev && stPage.facts ? stPage.facts.diskDevLabel(dev.name) : "Internal drive";
                            }
                            role: "meta"
                            size: 13
                            ink: "meta"
                        }
                    }

                    S.TSpecRow {
                        compact: true; quietKey: true; softDivider: true
                        label: "Reading"
                        value: stPage.facts && stPage.model ? stPage.facts.fmtRate(stPage.model.diskIo.readBps) : "0 B/s"
                    }
                    S.TSpecRow {
                        compact: true; quietKey: true; divider: false
                        label: "Writing"
                        value: stPage.facts && stPage.model ? stPage.facts.fmtRate(stPage.model.diskIo.writeBps) : "0 B/s"
                    }
                }

                Column {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.alignment: Qt.AlignTop
                    spacing: 4

                    S.TText { text: "Active apps & services"; role: "section"; size: 15; wght: 560; ink: "main" }

                    Column {
                        visible: (stPage.model?.topIoProcs?.length ?? 0) > 0 || !!(stPage.model?.ioResidual)
                        width: parent.width
                        spacing: 0
                        readonly property int maxProcRows: stPage.model?.ioResidual ? 2 : 3
                        Repeater {
                            model: (stPage.model?.topIoProcs ?? []).slice(0, parent.maxProcRows)
                            Item {
                                id: ioProcRow
                                required property var modelData
                                required property int index
                                readonly property bool showDiv: index < Math.min(parent.maxProcRows, stPage.model?.topIoProcs?.length ?? 1) - 1 || !!(stPage.model?.ioResidual)
                                width: parent.width
                                implicitHeight: Math.round(30 * Math.max(1.0, S.DS.fontScale))
                                height: implicitHeight
                                activeFocusOnTab: visible
                                Keys.onReturnPressed: stPage.inspectPid(ioProcRow.modelData.pid, ioProcRow.modelData.groupKey ?? "")
                                Keys.onEnterPressed: stPage.inspectPid(ioProcRow.modelData.pid, ioProcRow.modelData.groupKey ?? "")
                                Keys.onSpacePressed: stPage.inspectPid(ioProcRow.modelData.pid, ioProcRow.modelData.groupKey ?? "")

                                S.MaterialSurface {
                                    id: ioSurf
                                    anchors.fill: parent
                                    anchors.leftMargin: -10
                                    anchors.rightMargin: -10
                                    radius: S.DS.rControl
                                    role: 1
                                    fillColor: S.DS.washSubtle
                                    hovered: ioMa.containsMouse
                                    pressed: ioMa.pressed
                                    opacity: ioMa.containsMouse ? 1.0 : 0.0
                                    Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                                }
                                S.TFocusRing {
                                    anchors.fill: ioSurf
                                    shown: ioProcRow.activeFocus
                                    corner: S.DS.rControl
                                }
                                RowLayout {
                                    anchors.fill: parent
                                    spacing: 8
                                    S.TText {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 48
                                        text: ioProcRow.modelData.displayName || ioProcRow.modelData.comm
                                        role: "row"
                                        size: 13
                                        wght: 480
                                        ink: "main"
                                        elide: Text.ElideRight
                                    }
                                    S.TText {
                                        text: stPage.facts
                                            ? stPage.facts.fmtProcIo(ioProcRow.modelData.ioReadBps, ioProcRow.modelData.ioWriteBps)
                                            : ""
                                        role: "row"
                                        size: 13
                                        wght: 450
                                        tabular: true
                                        ink: "sec"
                                        elide: Text.ElideNone
                                    }
                                    S.TGlyph {
                                        text: "chevron_right"
                                        size: 16
                                        ink: ioMa.containsMouse ? "main" : "faint"
                                    }
                                }
                                Rectangle {
                                    visible: ioProcRow.showDiv
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    height: 1
                                    color: S.DS.hairlineSoft
                                }
                                MouseArea {
                                    id: ioMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onPressed: S.DS.markPointer()
                                    onClicked: stPage.inspectPid(ioProcRow.modelData.pid, ioProcRow.modelData.groupKey ?? "")
                                }
                            }
                        }
                        // Reconciles physical drive throughput (kernel writeback, journal & root services) with ZERO numeric elision!
                        Item {
                            visible: !!(stPage.model?.ioResidual)
                            width: parent.width
                            implicitHeight: Math.round(30 * Math.max(1.0, S.DS.fontScale))
                            height: implicitHeight

                            RowLayout {
                                anchors.fill: parent
                                spacing: 8

                                S.TText {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 60
                                    text: stPage.model?.ioResidual?.label ?? ""
                                    role: "row"
                                    size: 13
                                    wght: 440
                                    ink: "meta"
                                    elide: Text.ElideRight
                                }
                                S.TText {
                                    text: stPage.facts && stPage.model?.ioResidual
                                        ? stPage.facts.fmtProcIo(stPage.model.ioResidual.readBps, stPage.model.ioResidual.writeBps)
                                        : ""
                                    role: "row"
                                    size: 13
                                    wght: 450
                                    tabular: true
                                    ink: "main"
                                    elide: Text.ElideNone
                                }
                                // Reserve identical 16px trailing chevron gutter so all 3 rows lock to the exact right column!
                                Item { Layout.preferredWidth: 16; implicitHeight: 16 }
                            }
                        }
                    }

                    S.TText {
                        visible: (stPage.model?.topIoProcs?.length ?? 0) === 0 && !(stPage.model?.ioResidual)
                        topPadding: 6
                        text: "No active disk reads or writes right now"
                        role: "meta"
                        size: 13
                        ink: "meta"
                    }
                }
            }

            Rectangle { width: parent.width; height: 1; color: S.DS.hairlineSoft }

            // ── Safe Cleanup (consistent 15px heading, safe caches first, calm Stratum buttons!)
            Band {
                visible: (stPage.model?.can?.length ?? 0) > 0
                width: parent.width
                label: "Safe cleanup"
                wrap: true
                showDividers: true
                rowHeight: 37
                items: stPage.model?.can ?? []
                onAct: (it, what) => stPage.facts.act(it, what)
            }

            // ── Largest Folders (top 4 cleanly framed above fold + Show all toggle matching Overview)
            Column {
                width: parent.width
                spacing: 4

                RowLayout {
                    width: parent.width
                    S.TText { text: "Largest folders"; role: "section"; size: 15; wght: 560; ink: "main" }
                    Item { Layout.fillWidth: true }
                    S.TButton {
                        Layout.rightMargin: -10
                        visible: !(stPage.facts?.diskScanning ?? false) && (stPage.model?.folders?.length ?? 0) > 4
                        text: stPage.showAllFolders ? "Show top 4" : `Show all (${stPage.model?.folders?.length ?? 0}) →`
                        variant: "word"
                        compact: true
                        onClicked: stPage.showAllFolders = !stPage.showAllFolders
                    }
                }

                Repeater {
                    readonly property var shownFolders: stPage.showAllFolders
                        ? (stPage.model?.folders ?? [])
                        : (stPage.model?.folders ?? []).slice(0, 4)
                    model: shownFolders

                    Column {
                        required property var modelData
                        required property int index
                        width: parent.width
                        spacing: 0

                        readonly property bool hasKids: (modelData.children?.length ?? 0) > 0
                        readonly property bool isExp: hasKids && stPage.expandedBucket === modelData.key
                        readonly property int folderCount: stPage.showAllFolders
                            ? (stPage.model?.folders?.length ?? 1)
                            : Math.min(4, stPage.model?.folders?.length ?? 1)

                        Line {
                            width: parent.width
                            item: modelData
                            baseHeight: 37
                            reserveLane: true
                            showDivider: index < parent.folderCount - 1 && !parent.isExp
                            onOpened: it => {
                                if ((it.children?.length ?? 0) > 0) {
                                    stPage.expandedBucket = (stPage.expandedBucket === it.key) ? "" : it.key;
                                } else if (it.path) {
                                    stPage.facts.act(it, "openFolder");
                                }
                            }
                        }

                        Column {
                            visible: parent.isExp
                            x: 24
                            width: parent.width - 24
                            spacing: 0

                            Repeater {
                                model: parent.parent.isExp ? (modelData.children ?? []) : []
                                S.TSpecRow {
                                    required property var modelData
                                    required property int index
                                    compact: true
                                    interactive: (modelData.path ?? "").length > 0
                                    chevron: (modelData.path ?? "").length > 0
                                    softDivider: true
                                    label: modelData.name ?? ""
                                    value: stPage.facts ? stPage.facts.diskGb(modelData.size ?? 0) : ""
                                    onClicked: if (modelData.path) stPage.facts.act({ path: modelData.path }, "openFolder")
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
