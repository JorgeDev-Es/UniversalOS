import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.modules.common.widgets
import qs.modules.stratum as S

Popup {
    id: root
    property var onOverwrite: () => {}
    property var onExportZip: () => {}

    width: Math.max(196, menuCol.implicitWidth + 16)
    padding: 8
    modal: false
    closePolicy: Popup.CloseOnPressOutside | Popup.CloseOnEscape

    background: Item {
        id: popupBg
        readonly property real radius: S.DS.rGroup
        StyledRectangularShadow { target: popupBg }
        S.MaterialSurface {
            anchors.fill: parent
            radius: S.DS.rGroup
            role: 2
            fillColor: Qt.alpha(S.DS.bgElevated, 0.96)
            edgeColor: S.DS.hairlineSoft
        }
    }

    contentItem: ColumnLayout {
        id: menuCol
        spacing: 2

        PopupActionRow {
            glyph: "save_as"
            label: Translation.tr("Overwrite")
            onTriggered: { root.close(); root.onOverwrite() }
        }
        PopupActionRow {
            glyph: "folder_zip"
            label: Translation.tr("Export ZIP")
            onTriggered: { root.close(); root.onExportZip() }
        }
    }

    component PopupActionRow: Item {
        id: row
        property string glyph: ""
        property string label: ""
        signal triggered()

        Layout.fillWidth: true
        implicitWidth: rowInner.implicitWidth + 24
        implicitHeight: 36

        scale: ma.pressed ? 0.97 : 1.0
        Behavior on scale { NumberAnimation { duration: ma.pressed ? 0 : S.DS.dur(S.DS.msPress) } }

        S.MaterialSurface {
            anchors.fill: parent
            radius: S.DS.rControl
            role: 1
            fillColor: ma.pressed ? S.DS.washActive : ma.containsMouse ? S.DS.washHover : "transparent"
            hovered: ma.containsMouse
            pressed: ma.pressed
        }

        RowLayout {
            id: rowInner
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 12
            spacing: 10
            S.TGlyph {
                text: row.glyph
                size: 17
                ink: ma.containsMouse ? "main" : "sec"
            }
            S.TText {
                Layout.fillWidth: true
                text: row.label
                role: "row"
                size: 14
                ink: "main"
            }
        }

        MouseArea {
            id: ma
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onPressed: S.DS.markPointer()
            onClicked: row.triggered()
        }
    }
}
