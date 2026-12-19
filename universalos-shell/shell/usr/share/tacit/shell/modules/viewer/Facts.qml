import QtQuick
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.primitives
import qs.modules.stratum as S

// Borderless Arena Info facts list — bare TSpecRows directly on the floating Plane 0-R Info sheet
// (matches Pinax borderless Inspector and Settings editorial restraint; zero nested card boxes!).
Column {
    id: root
    property var info: ({ sections: [], lines: [], more: [] })
    property bool moreOn: true
    property real colWidth: 280
    signal moreToggled()
    signal copyPath()
    spacing: 12

    // Primary facts directly on the surface
    Column {
        visible: (root.info.sections ?? []).length > 0 || (root.info.lines ?? []).length > 0
        width: root.colWidth
        spacing: 0

        Repeater {
            model: root.info.sections ?? []
            S.TSpecRow {
                required property var modelData
                required property int index
                width: root.colWidth
                compact: true
                quietKey: true
                softDivider: true
                divider: index < (root.info.sections?.length ?? 1) - 1
                label: modelData[0]
                value: modelData[2] && modelData[2].length > 0 ? `${modelData[1]} · ${modelData[2]}` : modelData[1]
            }
        }
        Repeater {
            model: root.info.sections ? [] : root.info.lines
            S.TText {
                required property string modelData
                required property int index
                width: root.colWidth
                wrapMode: Text.WordWrap
                text: modelData
                role: index === 0 ? "row" : "meta"
                size: index === 0 ? 14 : 13
                wght: index === 0 ? 540 : 420
                ink: index === 0 ? "main" : "sec"
            }
        }
    }

    // Technical details directly on the surface
    Column {
        visible: (root.info.more ?? []).length > 0
        width: root.colWidth
        spacing: 6

        Rectangle { width: parent.width; height: 1; color: S.DS.hairlineSoft }

        Item {
            width: parent.width
            height: 28
            S.TText { anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; text: "Details"; role: "meta"; size: 13; wght: 520; ink: "meta" }
            S.TGlyph { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; text: root.moreOn ? "expand_less" : "expand_more"; size: 16; ink: "meta" }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.moreToggled() }
        }

        Column {
            id: rows
            visible: root.moreOn
            width: root.colWidth
            spacing: 0

            Repeater {
                model: root.info.more ?? []
                S.TSpecRow {
                    required property var modelData
                    required property int index
                    width: rows.width
                    compact: true
                    quietKey: true
                    softDivider: true
                    divider: index < (root.info.more?.length ?? 1) - 1
                    label: modelData[0]
                    value: modelData[1]
                }
            }

            Item { width: 1; height: 8 }

            Item {
                width: rows.width
                height: 30
                Rectangle {
                    anchors { fill: parent; leftMargin: -8; rightMargin: -8 }
                    radius: S.DS.rControl
                    color: copyHov.hovered ? S.DS.washSubtle : "transparent"
                }
                Row {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8
                    S.TGlyph { text: "content_copy"; size: 16; ink: copyHov.hovered ? "main" : "sec"; anchors.verticalCenter: parent.verticalCenter }
                    S.TText { text: "Copy path"; role: "row"; size: 13; wght: 480; ink: copyHov.hovered ? "main" : "sec"; anchors.verticalCenter: parent.verticalCenter }
                }
                HoverHandler { id: copyHov; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: root.copyPath() }
            }
        }
    }
}
