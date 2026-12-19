import QtQuick

// Pure typographic Stratum spec / settings row with symmetric alignment and optional interactive wash.
Item {
    id: row

    property string label: ""
    property string description: ""
    property string value: ""
    property string icon: ""
    property bool divider: true
    property bool softDivider: false
    property bool interactive: false
    property bool chevron: false
    property bool quietKey: false
    property bool compact: false
    default property alias trailing: trailSlot.data
    signal clicked()

    implicitHeight: row.compact
        ? Math.round(30 * Math.max(1.0, DS.fontScale))
        : Math.max(Math.round((description.length > 0 ? 60 : 48) * Math.max(1.0, DS.fontScale)), leftCol.implicitHeight + 22)
    width: parent ? parent.width : 500

    activeFocusOnTab: interactive && visible
    Accessible.role: interactive ? Accessible.Button : Accessible.Grouping
    Accessible.name: label

    Keys.onReturnPressed: event => { if (row.interactive) { row.clicked(); event.accepted = true; } }
    Keys.onEnterPressed:  event => { if (row.interactive) { row.clicked(); event.accepted = true; } }
    Keys.onSpacePressed:  event => { if (row.interactive) { row.clicked(); event.accepted = true; } }

    scale: (row.interactive && ma.pressed) ? 0.97 : 1.0
    Behavior on scale {
        NumberAnimation {
            duration: ma.pressed ? 0 : DS.dur(80)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: DS.easeArrive
        }
    }

    MaterialSurface {
        id: hovSurf
        visible: row.interactive
        anchors.fill: parent
        anchors.leftMargin: -10
        anchors.rightMargin: -10
        radius: DS.rControl
        role: 1
        fillColor: DS.washSubtle
        hovered: ma.containsMouse
        pressed: ma.pressed
        opacity: ma.containsMouse ? 1.0 : 0.0
        Behavior on opacity { NumberAnimation { duration: DS.dur(DS.msHover) } }
    }

    TFocusRing {
        anchors.fill: hovSurf
        shown: row.interactive && row.activeFocus
        corner: DS.rControl
    }

    TGlyph {
        id: leadGlyph
        visible: row.icon.length > 0
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        text: row.icon
        size: 18
        ink: "sec"
    }

    Column {
        id: leftCol
        anchors.left: row.icon.length > 0 ? leadGlyph.right : parent.left
        anchors.leftMargin: row.icon.length > 0 ? 12 : 0
        anchors.right: rightRow.left
        anchors.rightMargin: 16
        anchors.verticalCenter: parent.verticalCenter
        spacing: 3

        TText {
            id: labelText
            width: parent.width
            text: row.label
            role: "row"
            size: row.compact ? 13 : 14
            wght: row.quietKey ? 440 : 490
            ink: row.quietKey ? "meta" : "main"
            elide: Text.ElideRight
        }
        TText {
            visible: row.description.length > 0
            width: parent.width
            text: row.description
            role: "meta"
            size: 13
            wght: 420
            ink: "meta"
            wrapMode: Text.WordWrap
            maximumLineCount: 2
            elide: Text.ElideRight
        }
    }

    Row {
        id: rightRow
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 10

        TText {
            id: valText
            visible: row.value.length > 0
            width: Math.min(implicitWidth, Math.max(40, row.width
                - (row.icon.length > 0 ? leadGlyph.implicitWidth + 12 : 0)
                - Math.min(labelText.implicitWidth, row.width * 0.45) - 16
                - (trailSlot.implicitWidth > 0 ? trailSlot.implicitWidth + 10 : 0)
                - (row.chevron ? 26 : 0)))
            anchors.verticalCenter: parent.verticalCenter
            text: row.value
            role: "row"
            size: row.compact ? 13 : 14
            wght: 450
            tabular: true
            ink: row.quietKey ? "main" : "sec"
            horizontalAlignment: Text.AlignRight
            elide: Text.ElideMiddle
        }

        Row {
            id: trailSlot
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8
        }

        TGlyph {
            visible: row.chevron
            anchors.verticalCenter: parent.verticalCenter
            text: "chevron_right"
            size: 16
            ink: "faint"
        }
    }

    Rectangle {
        visible: row.divider
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 1
        color: row.softDivider ? DS.hairlineSoft : DS.hairline
    }

    MouseArea {
        id: ma
        visible: row.interactive
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPressed: DS.markPointer()
        onClicked: row.clicked()
    }
}
