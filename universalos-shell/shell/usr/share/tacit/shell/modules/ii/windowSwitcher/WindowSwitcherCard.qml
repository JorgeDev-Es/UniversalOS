pragma ComponentBehavior: Bound

import QtQuick
import qs.modules.stratum as S
import "WindowSwitcherLogic.js" as Logic

/**
 * Dedicated borderless Stratum Alt+Tab window switcher surface.
 *
 * Pure visual presentation: zero 1px outlines, zero heavy shadows, zero opacity-dimmed text.
 * Uses Stratum frosted panel ground (S.DS.panelGround), luminous tonal selection wash
 * (S.DS.washActive), APCA-solved ink tiers, and a quiet workspace pill when windows span spaces.
 */
Item {
    id: root

    property var items: []
    property int selectedIndex: 0
    property int activeWorkspaceId: 1
    property real maxWidth: 960

    signal picked(int index)
    signal hoveredIndex(int index)

    readonly property int itemCount: Array.isArray(root.items) ? root.items.length : 0
    readonly property int clampedIndex: root.itemCount > 0 ? Math.max(0, Math.min(root.itemCount - 1, root.selectedIndex)) : 0
    readonly property var selectedItem: root.itemCount > 0 ? root.items[root.clampedIndex] : null
    readonly property bool multiWorkspace: Logic.hasMultipleWorkspaces(root.items, root.activeWorkspaceId)
    readonly property bool crossWorkspaceChoice: root.selectedItem !== null
        && root.selectedItem.workspaceId >= 1
        && root.selectedItem.workspaceId !== root.activeWorkspaceId

    readonly property real padX: 16
    readonly property real padTop: 14
    readonly property real padBottom: 14
    readonly property real tileWidth: 112
    readonly property real tileHeight: 98
    readonly property real tileSpacing: 8
    readonly property real footerGap: 10
    readonly property real footerHeight: 26

    readonly property real naturalStripWidth: root.itemCount > 0
        ? (root.itemCount * root.tileWidth + Math.max(0, root.itemCount - 1) * root.tileSpacing)
        : 232
    readonly property real stripWidth: Math.min(Math.max(232, root.naturalStripWidth), Math.max(232, root.maxWidth - root.padX * 2))

    implicitWidth: Math.round(root.stripWidth + root.padX * 2)
    implicitHeight: Math.round(root.padTop + root.tileHeight + root.footerGap + root.footerHeight + root.padBottom)

    S.MaterialSurface {
        anchors.fill: parent
        role: 3
        radius: S.DS.rWindow
        fillColor: S.DS.panelGround
        edgeColor: "transparent"
        shadowStrength: 0.0
    }

    // Horizontal MRU window strip (centered symmetrically when narrower than stripWidth; scrolls on 8+ windows)
    ListView {
        id: stripView
        width: Math.min(root.stripWidth, root.naturalStripWidth)
        x: root.padX + Math.round((root.stripWidth - width) / 2)
        y: root.padTop
        height: root.tileHeight
        orientation: ListView.Horizontal
        spacing: root.tileSpacing
        clip: true
        interactive: contentWidth > width
        boundsBehavior: Flickable.StopAtBounds
        currentIndex: root.clampedIndex
        highlightMoveDuration: S.DS.dur(110)
        highlightRangeMode: ListView.ApplyRange
        preferredHighlightBegin: Math.max(0, (width - root.tileWidth) * 0.35)
        preferredHighlightEnd: Math.min(width, (width + root.tileWidth) * 0.65)
        model: root.items

        delegate: Item {
            id: tile
            required property var modelData
            required property int index

            readonly property bool selected: tile.index === root.clampedIndex
            readonly property bool onOtherSpace: tile.modelData.workspaceId >= 1
                && tile.modelData.workspaceId !== root.activeWorkspaceId
            readonly property bool hasThemeIcon: (tile.modelData.iconPath ?? "").length > 0

            width: root.tileWidth
            height: root.tileHeight

            Rectangle {
                anchors.fill: parent
                radius: 14
                border.width: 0
                color: tile.selected
                    ? S.DS.washActive
                    : (tileMouse.containsMouse ? S.DS.washHover : "transparent")
                Behavior on color {
                    ColorAnimation {
                        duration: S.DS.dur(90)
                        easing.type: Easing.OutCubic
                    }
                }
            }

            // App icon or native Tacit symbol (zero nested box-in-box clutter)
            Item {
                id: iconBox
                anchors.horizontalCenter: parent.horizontalCenter
                y: 16
                width: 44
                height: 44

                Image {
                    id: iconImg
                    anchors.centerIn: parent
                    width: 40
                    height: 40
                    visible: tile.hasThemeIcon && status === Image.Ready
                    source: tile.hasThemeIcon ? tile.modelData.iconPath : ""
                    sourceSize: Qt.size(80, 80)
                    smooth: true
                    mipmap: true
                    asynchronous: true
                }

                S.TGlyph {
                    anchors.centerIn: parent
                    visible: !tile.hasThemeIcon || iconImg.status !== Image.Ready
                    text: (tile.modelData.symbol ?? "").length > 0 ? tile.modelData.symbol : "layers"
                    size: 28
                    ink: tile.selected ? "main" : "sec"
                }
            }

            // App label
            S.TText {
                anchors.horizontalCenter: parent.horizontalCenter
                y: 66
                width: parent.width - 14
                horizontalAlignment: Text.AlignHCenter
                text: tile.modelData.appName ?? ""
                role: "meta"
                size: 13
                wght: tile.selected ? 560 : 450
                ink: tile.selected ? "main" : "sec"
                elide: Text.ElideRight
            }

            MouseArea {
                id: tileMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: root.hoveredIndex(tile.index)
                onClicked: root.picked(tile.index)
            }
        }
    }

    // Calm footer: full window title + gentle workspace pill + tabular index
    Item {
        id: footerRow
        x: root.padX + 4
        y: root.padTop + root.tileHeight + root.footerGap
        width: root.stripWidth - 8
        height: root.footerHeight

        S.TText {
            id: titleText
            anchors.left: parent.left
            anchors.right: metaCluster.left
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            text: root.selectedItem ? (root.selectedItem.caption ?? "") : ""
            role: "row"
            size: 14
            wght: 520
            ink: "main"
            elide: Text.ElideRight
        }

        Row {
            id: metaCluster
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 10

            Rectangle {
                visible: root.multiWorkspace && root.selectedItem !== null && root.selectedItem.workspaceId >= 1
                anchors.verticalCenter: parent.verticalCenter
                width: spacePillText.implicitWidth + 14
                height: 24
                radius: S.DS.rChip
                border.width: 0
                color: S.DS.washWell

                S.TText {
                    id: spacePillText
                    anchors.centerIn: parent
                    text: root.selectedItem ? `Space ${root.selectedItem.workspaceId}` : ""
                    role: "meta"
                    size: 13
                    wght: 500
                    ink: root.crossWorkspaceChoice ? "accent" : "sec"
                    tabular: true
                }
            }

            S.TText {
                visible: root.itemCount > 1
                anchors.verticalCenter: parent.verticalCenter
                text: `${root.clampedIndex + 1} / ${root.itemCount}`
                role: "meta"
                size: 13
                wght: 430
                ink: "meta"
                tabular: true
            }
        }
    }
}
