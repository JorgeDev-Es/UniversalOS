import QtQuick
import QtQuick.Layouts
import qs.modules.stratum as S

// Calm Stratum typographic row used in Overview/Storage/Power lists (zero opacity-dimmed text, critically damped motion).
Item {
    id: r
    property var item: ({})
    property bool expanded: false
    property bool reserveLane: false
    property bool showDivider: false
    property int c1Width: 0
    property int c2Width: 0
    property int baseHeight: 40
    signal toggleExpand(string key)
    signal opened(var item)
    signal act(var item, string what)

    readonly property bool canExpand: !!(item.canExpand ?? false)
    readonly property bool canOpen: item.open ?? false
    readonly property string quitText: item.quit ?? ""
    readonly property var verbs: item.verbs ?? []
    readonly property bool verbsOnHover: item.verbsOnHover ?? false
    readonly property bool hot: item.hot ?? false
    readonly property bool dim: item.dim ?? false
    readonly property bool more: item.fold ?? false
    readonly property bool hovered: hov.hovered || (Ink.previewHover !== "" && Ink.previewHover === (item.key ?? ""))
    property bool confirming: false
    readonly property bool open: r.canExpand && r.expanded
    readonly property bool interactiveRow: r.canExpand || r.canOpen || r.quitText !== "" || r.verbs.length > 0
    readonly property bool lit: (hovered && r.interactiveRow) || activeFocus || confirming || r.open
    readonly property bool showQuit: quitText !== "" && (verbs.length === 0 || verbsOnHover) && (hovered || activeFocus || confirming || r.open)
    readonly property bool showVerbs: !verbsOnHover || hovered || activeFocus || confirming || r.open

    readonly property int collapsedH: Math.round(r.baseHeight * Math.max(1.0, S.DS.fontScale))
    readonly property int expandedH: Math.round(98 * Math.max(1.0, S.DS.fontScale))
    height: r.open ? r.expandedH : r.collapsedH
    clip: r.canExpand
    Behavior on height {
        NumberAnimation {
            duration: S.DS.dur(200)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: S.DS.easeArrive
        }
    }

    activeFocusOnTab: canExpand || canOpen || quitText !== ""
    onActiveFocusChanged: if (!activeFocus && !quitVerb.activeFocus) confirming = false
    function triggerRow() {
        if (r.canExpand) r.toggleExpand(r.item.key ?? "");
        else if (r.canOpen) r.opened(r.item);
    }
    Keys.onReturnPressed: r.triggerRow()
    Keys.onEnterPressed: r.triggerRow()
    Keys.onSpacePressed: r.triggerRow()
    Keys.onDeletePressed: if (quitText !== "") { r.confirming = true; confirmQuitBtn.forceActiveFocus(); }
    Keys.onEscapePressed: event => { if (r.confirming) { r.confirming = false; r.forceActiveFocus(); } else event.accepted = false; }

    Component.onDestruction: if (Ink.pointerRow !== "" && Ink.pointerRow === (r.item.key ?? "")) Ink.pointerRow = ""

    S.MaterialSurface {
        id: rowSurf
        anchors.fill: parent
        anchors.leftMargin: -10
        anchors.rightMargin: -10
        radius: S.DS.rControl + 1
        role: 1
        fillColor: r.open ? S.DS.washTray : S.DS.washSubtle
        edgeColor: r.open ? S.DS.hairlineSoft : "transparent"
        hovered: r.hovered && r.interactiveRow
        pressed: press.pressed
        opacity: r.open ? 1.0 : (r.lit ? 0.9 : 0.0)
        Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
    }

    S.TFocusRing {
        anchors.fill: rowSurf
        shown: r.activeFocus
        corner: S.DS.rControl + 1
    }

    HoverHandler {
        id: hov
        cursorShape: (r.canExpand || r.canOpen) ? Qt.PointingHandCursor : Qt.ArrowCursor
        onHoveredChanged: {
            if (hovered) Ink.pointerRow = r.item.key ?? "";
            else if (Ink.pointerRow === (r.item.key ?? "")) Ink.pointerRow = "";
        }
    }

    Item {
        width: parent.width
        height: r.collapsedH

        MouseArea {
            id: press
            anchors.fill: parent
            anchors.rightMargin: r.showQuit || r.confirming ? 96 : 0
            enabled: r.canExpand || r.canOpen
            onPressed: S.DS.markPointer()
            onClicked: r.triggerRow()
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 0
            anchors.rightMargin: 0
            spacing: 10

            S.TGlyph {
                visible: (r.item.sym ?? "") !== ""
                Layout.alignment: Qt.AlignVCenter
                text: r.item.sym ?? ""
                size: 16
                ink: r.hot ? "accent" : (r.lit ? "main" : "sec")
            }

            RowLayout {
                id: nameBand
                Layout.fillWidth: true
                Layout.minimumWidth: 100
                spacing: 8

                S.TText {
                    id: nameText
                    Layout.alignment: Qt.AlignBaseline
                    Layout.fillWidth: !detailText.visible
                    Layout.minimumWidth: 72
                    Layout.maximumWidth: detailText.visible
                        ? Math.max(96, nameBand.width - Math.min(detailText.implicitWidth, 120) - nameBand.spacing)
                        : nameBand.width
                    text: r.item.n ?? ""
                    role: "row"
                    size: 14
                    wght: r.open ? 560 : (r.lit || !r.dim ? 490 : 450)
                    ink: r.lit ? "main" : r.more ? (r.hot ? "main" : "sec") : r.dim ? "sec" : "main"
                    elide: Text.ElideRight
                }

                S.TText {
                    id: detailText
                    visible: (r.item.detail ?? "") !== "" && nameBand.width >= 180
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.alignment: Qt.AlignBaseline
                    text: r.item.detail ?? ""
                    role: "meta"
                    size: 13
                    wght: 430
                    ink: (r.item.detailHot ?? false) ? "accent" : "meta"
                    elide: Text.ElideRight
                }

                Item {
                    visible: !detailText.visible
                    Layout.fillWidth: true
                }
            }

            Row {
                spacing: 10
                Layout.alignment: Qt.AlignVCenter

                Repeater {
                    model: r.verbs
                    Verb {
                        required property var modelData
                        anchors.verticalCenter: parent.verticalCenter
                        visible: r.showVerbs
                        text: modelData.text
                        primary: modelData.primary ?? false
                        later: modelData.later ?? false
                        px: 13
                        onClicked: r.act(r.item, modelData.act)
                    }
                }

                S.TText {
                    visible: (r.item.c2 ?? "") !== ""
                    anchors.verticalCenter: parent.verticalCenter
                    width: r.c2Width > 0 ? r.c2Width : implicitWidth
                    horizontalAlignment: Text.AlignRight
                    text: r.item.c2 ?? ""
                    role: "meta"
                    size: 13
                    wght: 460
                    tabular: true
                    ink: "meta"
                }

                S.TText {
                    anchors.verticalCenter: parent.verticalCenter
                    width: r.c1Width > 0 ? r.c1Width : implicitWidth
                    horizontalAlignment: Text.AlignRight
                    text: r.item.c1 ?? ""
                    role: "row"
                    size: 14
                    wght: 520
                    tabular: true
                    ink: r.hot && !r.more ? "accent" : (r.open || r.lit) ? "main" : r.dim ? "meta" : "main"
                }

                Item {
                    visible: r.reserveLane || r.canExpand || r.quitText !== "" || r.canOpen
                    readonly property bool hasQuitLane: r.reserveLane || r.canExpand || r.quitText !== ""
                    width: r.confirming ? confirmRow.implicitWidth
                        : (r.showQuit ? Math.round(52 * Math.max(1.0, S.DS.fontScale))
                        : (hasQuitLane && r.reserveLane ? 22 : 18))
                    height: Math.round(28 * Math.max(1.0, S.DS.fontScale))
                    anchors.verticalCenter: parent.verticalCenter

                    S.TButton {
                        id: quitVerb
                        visible: r.quitText !== "" && !r.confirming && r.showQuit
                        enabled: r.showQuit && !r.confirming
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: r.quitText
                        variant: "risk"
                        compact: true
                        onClicked: { r.confirming = true; confirmQuitBtn.forceActiveFocus(); tapHide.restart(); }
                    }

                    Row {
                        id: confirmRow
                        visible: r.confirming && r.quitText !== ""
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4
                        S.TButton {
                            id: confirmQuitBtn
                            anchors.verticalCenter: parent.verticalCenter
                            text: r.quitText === "Stop" ? "Stop now" : "Quit now"
                            variant: "risk"
                            compact: true
                            onClicked: { r.confirming = false; r.act(r.item, "quit"); }
                            Keys.onEscapePressed: { r.confirming = false; r.forceActiveFocus(); }
                        }
                        S.TButton {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Cancel"
                            variant: "word"
                            compact: true
                            onClicked: { r.confirming = false; }
                        }
                    }

                    // Show consistent trailing chevron on EVERY interactive openable row at rest (swaps cleanly to Quit on hover)
                    S.TGlyph {
                        visible: !r.canExpand && r.canOpen && !r.showQuit && !r.confirming
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: "chevron_right"
                        size: 16
                        ink: r.hovered ? "main" : "meta"
                    }
                }
            }
        }
    }

    Rectangle {
        visible: r.showDivider && !r.lit
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: 0
        anchors.rightMargin: 0
        anchors.bottom: parent.bottom
        height: 1
        color: S.DS.hairlineSoft
    }

    RowLayout {
        visible: r.open
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        y: r.collapsedH + 2
        height: r.expandedH - r.collapsedH - 8
        spacing: 24

        Column {
            spacing: 2
            S.TText { text: r.item.altLabel ?? "CPU"; role: "meta"; size: 13; ink: "meta" }
            S.TText { text: r.item.altValue ?? "—"; role: "row"; size: 13; wght: 500; tabular: true; ink: "main" }
        }
        Column {
            spacing: 2
            S.TText { text: r.item.secLabel ?? "Processes"; role: "meta"; size: 13; ink: "meta" }
            S.TText { text: r.item.secValue ?? "—"; role: "row"; size: 13; wght: 500; tabular: true; ink: "main" }
        }
        Item { Layout.fillWidth: true }
        S.TButton {
            visible: r.canOpen
            text: "Inspect"
            variant: "subtle"
            compact: true
            onClicked: r.opened(r.item)
        }
    }

    Timer {
        id: tapHide
        interval: 6000
        onTriggered: r.confirming = false
    }
}
