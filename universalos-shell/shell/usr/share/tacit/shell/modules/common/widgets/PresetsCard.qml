import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Effects
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S

Item {
    id: root

    property string imageSource: ""
    property string title: ""
    property string description: ""
    property var onApply: () => {}
    property var onRemove: () => {}
    property var onOverwrite: () => {}
    property var onExportZip: () => {}

    implicitWidth: 293
    implicitHeight: contentColumn.implicitHeight + 24

    S.MaterialSurface {
        anchors.fill: parent
        radius: S.DS.rGroup
        role: 2
        fillColor: Qt.alpha(S.DS.baseWarm, 0.94)
        edgeColor: S.DS.hairlineSoft
    }

    ColumnLayout {
        id: contentColumn
        anchors {
            top: parent.top
            left: parent.left
            right: parent.right
            margins: 12
        }
        spacing: 10

        // Header
        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            Item {
                Layout.preferredWidth: 34
                Layout.preferredHeight: 34
                Layout.alignment: Qt.AlignVCenter
                S.MaterialSurface {
                    anchors.fill: parent
                    radius: S.DS.rPill
                    role: 1
                    fillColor: S.DS.washActive
                    edgeColor: S.DS.hairlineSoft
                }
                S.TText {
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: opticalDy
                    opticalCenter: true
                    text: root.title.length > 0 ? root.title.charAt(0).toUpperCase() : "?"
                    role: "section"
                    size: 15
                    wght: 560
                    ink: "accent"
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1
                S.TText {
                    Layout.fillWidth: true
                    text: root.title
                    role: "section"
                    size: 15
                    wght: 560
                    ink: "main"
                    elide: Text.ElideRight
                    wrapMode: Text.NoWrap
                }

                // Description
                S.TText {
                    Layout.fillWidth: true
                    visible: root.description.length > 0
                    text: root.description
                    role: "meta"
                    size: 13
                    ink: "meta"
                    elide: Text.ElideRight
                }
            }

            Item {
                Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                implicitWidth: 30
                implicitHeight: 30

                S.TButton {
                    id: menuBtn
                    anchors.centerIn: parent
                    icon: "more_vert"
                    variant: "word"
                    pill: true
                    compact: true
                    onClicked: menuPopup.visible = !menuPopup.visible
                }
                PresetPopup {
                    id: menuPopup
                    // a press on the more_vert button is not outside: the button's own click then closes the menu,
                    // where a press outside the popup closed it first and the click opened it again
                    closePolicy: Popup.CloseOnPressOutsideParent | Popup.CloseOnEscape
                    y: menuBtn.height + 4
                    x: menuBtn.width - width + 8
                    onOverwrite: root.onOverwrite
                    onExportZip: root.onExportZip
                }
            }
        }

        // Wall preview
        Item {
            id: imageRect
            Layout.fillWidth: true
            implicitHeight: 130

            S.MaterialSurface {
                anchors.fill: parent
                radius: S.DS.rCard
                role: 0
                fillColor: S.DS.washWell
                edgeColor: S.DS.hairlineSoft
            }

            StyledImage {
                id: wallImg
                anchors.fill: parent
                fillMode: Image.PreserveAspectCrop
                source: root.imageSource
                cache: false
                antialiasing: true
                sourceSize.width: imageRect.width * 2
                sourceSize.height: imageRect.height * 2
                visible: false
            }

            Rectangle {
                id: wallMask
                anchors.fill: parent
                radius: S.DS.rCard
                visible: false
                layer.enabled: true
            }

            MultiEffect {
                anchors.fill: parent
                visible: root.imageSource !== ""
                source: wallImg
                maskEnabled: true
                maskSource: wallMask
            }

            S.TGlyph {
                anchors.centerIn: parent
                visible: root.imageSource === ""
                text: "wallpaper"
                size: 28
                ink: "meta"
            }
        }

        // Buttons
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Item { Layout.fillWidth: true }

            S.TButton {
                id: removeBtn
                variant: "risk"
                pill: true
                text: Translation.tr("Remove")
                onClicked: root.onRemove()
            }

            S.TButton {
                id: applyBtn
                variant: "primary"
                pill: true
                text: Translation.tr("Apply")
                onClicked: root.onApply()
            }
        }
    }
}
