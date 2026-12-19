import QtQuick
import QtQuick.Layouts
import qs.modules.stratum as S

// Borderless Stratum Editorial Summary Band for Hardware/Connection Settings pages (Sound, Battery, Network).
// Sits directly on Plane 0 matte reading sheet separated by a single soft lower hairline (zero legacy card box!).
Item {
    id: root
    property string glyph: ""
    property string eyebrow: ""
    property string title: ""
    property string subtitle: ""
    property string metric: ""
    property bool live: true
    property alias trailing: trailSlot.data
    default property alias extra: below.data

    Layout.fillWidth: true
    Layout.topMargin: 16
    implicitHeight: column.implicitHeight + 24

    ColumnLayout {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.topMargin: 6
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            spacing: 14

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                S.TText {
                    Layout.fillWidth: true
                    visible: root.eyebrow.length > 0
                    text: root.eyebrow
                    role: "meta"
                    size: 12.5
                    wght: 520
                    ink: "meta"
                }
                S.TText {
                    Layout.fillWidth: true
                    text: root.title
                    role: "section"
                    size: 16
                    wght: 560
                    tabular: true
                    ink: "main"
                    elide: Text.ElideRight
                }
                S.TText {
                    Layout.fillWidth: true
                    visible: root.subtitle.length > 0
                    text: root.subtitle
                    role: "meta"
                    size: 13
                    wght: 420
                    ink: "meta"
                    elide: Text.ElideRight
                }
            }

            S.TText {
                visible: root.metric.length > 0
                Layout.alignment: Qt.AlignVCenter
                text: root.metric
                role: "display"
                size: 26
                wght: 420
                tabular: true
                ink: root.live ? "accent" : "main"
            }

            Row {
                id: trailSlot
                visible: children.length > 0
                Layout.alignment: Qt.AlignVCenter
                spacing: 8
            }
        }

        ColumnLayout {
            id: below
            Layout.fillWidth: true
            visible: children.length > 0
            spacing: 8
        }
    }

    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 1
        color: S.DS.hairlineSoft
    }
}
