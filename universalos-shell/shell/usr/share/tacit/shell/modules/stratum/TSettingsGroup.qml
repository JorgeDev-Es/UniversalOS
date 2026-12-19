import QtQuick

// Unified Stratum Tonal Group Tray for Settings and structured inspector sections.
Column {
    id: grp

    property string title: ""
    property string subtitle: ""
    property color edgeColor: "transparent"
    default property alias rows: bodyCol.data

    width: parent ? parent.width : 640
    spacing: 10

    Row {
        visible: grp.title.length > 0
        width: parent.width
        spacing: 10
        leftPadding: 4

        TText {
            id: grpTitle
            anchors.verticalCenter: parent.verticalCenter
            text: grp.title
            role: "section"
            size: 15
            wght: 540
            ink: "main"
        }
        TText {
            visible: grp.subtitle.length > 0
            anchors.verticalCenter: parent.verticalCenter
            text: grp.subtitle
            role: "meta"
            size: 13
            wght: 420
            ink: "meta"
        }
    }

    Item {
        width: parent.width
        implicitHeight: bodyCol.implicitHeight + 8

        MaterialSurface {
            anchors.fill: parent
            radius: DS.rGroup
            role: 1
            fillColor: DS.washTray
            edgeColor: grp.edgeColor
        }

        Column {
            id: bodyCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            y: 4
            spacing: 0
        }
    }
}
