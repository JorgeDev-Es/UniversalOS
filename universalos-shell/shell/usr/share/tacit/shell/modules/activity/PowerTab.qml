import QtQuick
import QtQuick.Layouts
import qs.modules.stratum as S

// Power sheet on Stratum Plane 0:
// Hero + non-redundant Gauge, pixel-aligned 2-column Battery & Display specs (identical baselines & divider colors,
// reversible -/+ brightness controls, consistent > / v Electrical disclosure), and Recent Processor Activity.
Item {
    id: pwPage

    property var facts
    property bool showElectrical: false
    signal inspectGroup(string key)

    readonly property var model: visible ? (facts?.powerPage() ?? null) : null

    Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: width
        contentHeight: body.implicitHeight + 48
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        Column {
            id: body
            x: 28
            y: 26
            width: Math.max(320, flick.width - 56)
            spacing: 20

            // ── Power Hero + Non-Redundant Gauge (each fact said once!)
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
                            text: pwPage.facts?.readerFailed
                                ? "Activity can't read power data"
                                : (pwPage.model?.headline ?? "Reading power status…")
                            role: "display"
                            size: 28
                            wght: 430
                            ink: "main"
                            wrapMode: Text.WordWrap
                        }

                        S.TText {
                            visible: (pwPage.model?.rest ?? "").length > 0
                            width: parent.width
                            text: pwPage.model?.rest ?? ""
                            role: "row"
                            size: 14
                            ink: "sec"
                            wrapMode: Text.WordWrap
                        }
                    }

                    S.TButton {
                        visible: pwPage.model?.canDim ?? false
                        Layout.alignment: Qt.AlignTop
                        icon: "brightness_6"
                        text: "Lower brightness"
                        variant: "subtle"
                        compact: true
                        onClicked: pwPage.facts.act({}, "dim")
                    }
                }

                Gauge {
                    visible: !!(pwPage.model?.gauge)
                    width: parent.width
                    value: pwPage.model?.gauge?.value ?? 0
                    word: pwPage.model?.charging ? "Charging" : (pwPage.model?.discharging ? "On battery" : (pwPage.model?.gauge?.word ?? ""))
                    warn: pwPage.model?.gauge?.warn ?? false
                }
            }

            Rectangle {
                visible: (pwPage.model?.healthSpecs?.length ?? 0) > 0 || (pwPage.model?.powerSpecs?.length ?? 0) > 0
                width: parent.width
                height: 1
                color: S.DS.hairlineSoft
            }

            // ── Pixel-Aligned 2-Column Hardware Specs directly on Plane 0 (identical headers, baselines, dividers!)
            GridLayout {
                visible: (pwPage.model?.healthSpecs?.length ?? 0) > 0 || (pwPage.model?.powerSpecs?.length ?? 0) > 0
                width: parent.width
                columns: pwPage.width >= 660 ? 2 : 1
                columnSpacing: 32
                rowSpacing: 16

                // Left: Battery Health, Capacity & Electrical Details (semantically unified!)
                Column {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.alignment: Qt.AlignTop
                    spacing: 6

                    S.TText { text: "Battery"; role: "section"; size: 15; wght: 560; ink: "main" }

                    Column {
                        width: parent.width
                        spacing: 0
                        Repeater {
                            model: pwPage.model?.healthSpecs ?? []
                            S.TSpecRow {
                                required property var modelData
                                required property int index
                                compact: true
                                quietKey: true
                                softDivider: true
                                divider: index < (pwPage.model?.healthSpecs?.length ?? 1) - 1 || (pwPage.model?.techSpecs?.length ?? 0) > 0
                                label: modelData.label === "Battery health" ? "Health" : (modelData.label ?? "")
                                value: modelData.value ?? ""
                            }
                        }

                        // Consistent left-chevron inline disclosure (> collapsed, v expanded — matches Inspector & Overview)
                        Item {
                            id: elecDisclosure
                            visible: (pwPage.model?.techSpecs?.length ?? 0) > 0
                            width: parent.width
                            implicitHeight: Math.round(30 * Math.max(1.0, S.DS.fontScale))
                            height: implicitHeight
                            activeFocusOnTab: visible
                            Keys.onReturnPressed: pwPage.showElectrical = !pwPage.showElectrical
                            Keys.onEnterPressed: pwPage.showElectrical = !pwPage.showElectrical
                            Keys.onSpacePressed: pwPage.showElectrical = !pwPage.showElectrical

                            S.MaterialSurface {
                                id: elecSurf
                                anchors.fill: parent
                                anchors.leftMargin: -10
                                anchors.rightMargin: -10
                                radius: S.DS.rControl
                                role: 1
                                fillColor: S.DS.washSubtle
                                hovered: elecMa.containsMouse
                                pressed: elecMa.pressed
                                opacity: elecMa.containsMouse ? 1.0 : 0.0
                                Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
                            }

                            S.TFocusRing {
                                anchors.fill: elecSurf
                                shown: elecDisclosure.activeFocus
                                corner: S.DS.rControl
                            }

                            RowLayout {
                                anchors.fill: parent
                                spacing: 6

                                S.TGlyph {
                                    text: pwPage.showElectrical ? "expand_more" : "chevron_right"
                                    size: 16
                                    ink: elecMa.containsMouse ? "main" : "meta"
                                }
                                S.TText {
                                    text: "Electrical details"
                                    role: "row"
                                    size: 13
                                    wght: 440
                                    ink: elecMa.containsMouse ? "main" : "meta"
                                    Layout.fillWidth: true
                                }
                                S.TText {
                                    text: pwPage.showElectrical ? "Hide" : "Voltage & chemistry"
                                    role: "row"
                                    size: 13
                                    wght: 450
                                    ink: "sec"
                                }
                            }

                            Rectangle {
                                visible: pwPage.showElectrical
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                height: 1
                                color: S.DS.hairlineSoft
                            }

                            MouseArea {
                                id: elecMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onPressed: S.DS.markPointer()
                                onClicked: pwPage.showElectrical = !pwPage.showElectrical
                            }
                        }

                        Repeater {
                            model: pwPage.showElectrical ? (pwPage.model?.techSpecs ?? []) : []
                            S.TSpecRow {
                                required property var modelData
                                required property int index
                                compact: true
                                quietKey: true
                                softDivider: true
                                divider: index < (pwPage.model?.techSpecs?.length ?? 1) - 1
                                label: modelData.label ?? ""
                                value: modelData.value ?? ""
                            }
                        }
                    }
                }

                // Right: Power & Display (always 3 balanced rows — zero orphaned header!)
                Column {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.alignment: Qt.AlignTop
                    spacing: 6

                    S.TText { text: "Power & display"; role: "section"; size: 15; wght: 560; ink: "main" }

                    Column {
                        width: parent.width
                        spacing: 0

                        S.TSpecRow {
                            compact: true
                            quietKey: true
                            softDivider: true
                            label: "Power source"
                            value: pwPage.model?.charging
                                ? "Power adapter (charging)"
                                : pwPage.model?.discharging ? "Battery"
                                : "Power adapter"
                        }

                        S.TSpecRow {
                            compact: true
                            quietKey: true
                            softDivider: true
                            divider: pwPage.model?.lightPct !== null && pwPage.model?.lightPct !== undefined
                            label: "Power profile"
                            value: {
                                const p = pwPage.facts?.snap?.battery?.profile ?? "";
                                return p ? (p.charAt(0).toUpperCase() + p.slice(1).replace(/-/g, " ")) : "Automatic";
                            }
                        }

                        S.TSpecRow {
                            visible: pwPage.model?.lightPct !== null && pwPage.model?.lightPct !== undefined
                            implicitHeight: Math.round(38 * Math.max(1.0, S.DS.fontScale))
                            compact: true
                            quietKey: true
                            divider: false
                            label: "Display brightness"
                            value: `${pwPage.model?.lightPct ?? 0}%`

                            Row {
                                spacing: 4
                                S.TButton {
                                    icon: "remove"
                                    variant: "subtle"
                                    compact: true
                                    enabled: (pwPage.model?.lightPct ?? 0) > 10
                                    tooltip: "Decrease brightness 15%"
                                    onClicked: pwPage.facts.act({}, "dim")
                                }
                                S.TButton {
                                    icon: "add"
                                    variant: "subtle"
                                    compact: true
                                    enabled: (pwPage.model?.lightPct ?? 100) < 100
                                    tooltip: "Increase brightness 15%"
                                    onClicked: pwPage.facts.act({}, "brighten")
                                }
                            }
                        }
                    }
                }
            }

            Rectangle { width: parent.width; height: 1; color: S.DS.hairlineSoft }

            // ── Recent Processor Activity (explicit headers + uniform chevrons + flush grid alignment)
            Column {
                width: parent.width
                spacing: 6

                S.TText { text: "Recent processor activity"; role: "section"; size: 15; wght: 560; ink: "main" }

                Item {
                    visible: (pwPage.model?.impact?.length ?? 0) > 0
                    width: parent.width
                    height: 26

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 0
                        anchors.rightMargin: 0
                        spacing: 10

                        S.TText { text: "Item"; role: "meta"; size: 13; wght: 500; ink: "meta"; Layout.fillWidth: true }
                        S.TText { Layout.preferredWidth: 74; horizontalAlignment: Text.AlignRight; text: "1-min avg"; role: "meta"; size: 13; wght: 500; ink: "meta" }
                        S.TText { Layout.preferredWidth: 64; horizontalAlignment: Text.AlignRight; text: "Now"; role: "meta"; size: 13; wght: 500; ink: "meta" }
                        Item { Layout.preferredWidth: 22 }
                    }

                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        height: 1
                        color: S.DS.hairlineSoft
                    }
                }

                Band {
                    visible: (pwPage.model?.impact?.length ?? 0) > 0
                    width: parent.width
                    wrap: true
                    reserveLane: true
                    showDividers: true
                    rowHeight: 38
                    c2Width: 74
                    c1Width: 64
                    items: (pwPage.model?.impact ?? []).slice(0, 6)
                    onOpened: it => pwPage.inspectGroup(it.key)
                    onAct: (it, what) => pwPage.facts.act(it, what)
                }

                S.TText {
                    visible: (pwPage.model?.impact?.length ?? 0) === 0
                    topPadding: 6
                    text: "No active processor consumers measured yet"
                    role: "meta"
                    size: 13
                    ink: "meta"
                }
            }
        }
    }
}
