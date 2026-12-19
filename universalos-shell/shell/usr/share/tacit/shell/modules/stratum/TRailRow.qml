import QtQuick

// Quiet navigation row on Stratum Plane -1 with optional 2.5px accent tick and folded tooltip.
Item {
    id: row

    property string text: ""
    property string subtext: ""
    property string icon: ""
    property string badge: ""
    property color dotColor: "transparent"
    property bool active: false
    property bool folded: false
    property real expandProgress: folded ? 0.0 : 1.0
    property bool showTick: true
    property bool showTickWhenFolded: false
    property bool fillIconOnActive: false
    property bool reserveLeadSlot: false
    readonly property real _exp: Math.max(0.0, Math.min(1.0, expandProgress))
    readonly property real _foldedPadX: Math.max(6, (DS.railFoldedW - 40) * 0.5)
    readonly property int _pillPadX: Math.round(_foldedPadX + (10 - _foldedPadX) * _exp)
    readonly property real _labelAlpha: Math.max(0.0, Math.min(1.0, (_exp - 0.15) / 0.60))
    readonly property real _trailAlpha: Math.max(0.0, Math.min(1.0, (width - 172) / 44))
    readonly property bool _animating: _exp > 0.005 && _exp < 0.995
    readonly property alias hovered: ma.containsMouse
    signal clicked()

    implicitHeight: Math.round((subtext.length > 0 && !folded ? 48 : 34) * Math.max(1.0, DS.fontScale))
    width: parent ? parent.width : 216
    clip: _animating

    activeFocusOnTab: visible
    Accessible.role: Accessible.ListItem
    Accessible.name: text

    Keys.onReturnPressed: event => { row.clicked(); event.accepted = true; }
    Keys.onEnterPressed:  event => { row.clicked(); event.accepted = true; }
    Keys.onSpacePressed:  event => { row.clicked(); event.accepted = true; }

    scale: ma.pressed ? 0.97 : 1.0
    Behavior on scale {
        NumberAnimation {
            duration: ma.pressed ? 0 : DS.dur(80)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: DS.easeArrive
        }
    }

    MaterialSurface {
        id: pill
        anchors.fill: parent
        anchors.leftMargin: row._pillPadX
        anchors.rightMargin: row._pillPadX
        radius: DS.rControl
        role: 1
        fillColor: row.active ? DS.washActive : DS.washSubtle
        hovered: ma.containsMouse
        pressed: ma.pressed
        opacity: row.active ? 1.0 : (ma.containsMouse ? 0.95 : 0.0)
        Behavior on opacity { NumberAnimation { duration: DS.dur(DS.msHover) } }
    }

    TFocusRing {
        anchors.fill: pill
        shown: row.activeFocus
        corner: DS.rControl
    }

    Rectangle {
        visible: row.active && row.showTick && (row.showTickWhenFolded || row._labelAlpha > 0.01)
        opacity: row.showTickWhenFolded ? 1.0 : row._labelAlpha
        x: Math.round(row._pillPadX + 3)
        width: 2.5
        height: 14
        radius: 1.25
        anchors.verticalCenter: parent.verticalCenter
        color: DS.accent
    }

    TGlyph {
        visible: row.icon.length > 0
        readonly property real compactX: (DS.railFoldedW - width) * 0.5
        x: compactX + (22 - compactX) * row._exp
        anchors.verticalCenter: parent.verticalCenter
        text: row.icon
        size: 16
        filled: row.active && row.fillIconOnActive
        ink: row.active ? "main" : ma.containsMouse ? "main" : "sec"
    }

    Rectangle {
        visible: row.dotColor.a > 0 && row.icon.length === 0
        readonly property real compactX: (DS.railFoldedW - width) * 0.5
        x: compactX + (25 - compactX) * row._exp
        anchors.verticalCenter: parent.verticalCenter
        width: 7
        height: 7
        radius: 3.5
        color: row.dotColor
    }

    Rectangle {
        id: foldedDot
        readonly property real foldAlpha: Math.max(0.0, Math.min(1.0, 1.0 - row._exp * 2.5))
        visible: foldAlpha > 0.01 && row.dotColor.a > 0 && row.icon.length > 0
        opacity: foldAlpha
        x: Math.round(DS.railFoldedW * 0.5 + 7)
        y: Math.round(row.height * 0.5 - 10)
        width: 5
        height: 5
        radius: 2.5
        color: row.dotColor
    }

    Column {
        visible: row._labelAlpha > 0.01
        opacity: row._labelAlpha
        readonly property real leadX: (row.icon.length > 0 || row.dotColor.a > 0 || row.reserveLeadSlot) ? 44 : 22
        readonly property real trailPad: (trailDot.visible || badgeText.visible)
            ? (10 + (trailDot.visible ? 12 : 0) + (badgeText.visible ? badgeText.width + 18 : 12))
            : 14
        x: leadX
        width: Math.max(0, (row._animating ? Math.max(row.width, DS.railExpandedW) : row.width) - leadX - trailPad)
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2

        TText {
            width: parent.width
            text: row.text
            role: "row"
            size: 13
            wght: row.active ? 540 : 440
            ink: row.active ? "main" : ma.containsMouse ? "main" : "sec"
            elide: Text.ElideRight
        }
        TText {
            visible: row.subtext.length > 0
            width: parent.width
            text: row.subtext
            role: "meta"
            size: 13
            wght: 420
            ink: "meta"
            elide: Text.ElideRight
        }
    }

    Rectangle {
        id: trailDot
        visible: row._trailAlpha > 0.01 && row.dotColor.a > 0 && row.icon.length > 0
        opacity: row._trailAlpha
        x: badgeText.visible ? (badgeText.x - width - 6) : (row.width - width - 18)
        anchors.verticalCenter: parent.verticalCenter
        width: 6
        height: 6
        radius: 3
        color: row.dotColor
    }

    TText {
        id: badgeText
        visible: row._trailAlpha > 0.01 && row.badge.length > 0
        opacity: row._trailAlpha
        width: Math.min(implicitWidth, Math.max(0, Math.floor(row.width * 0.34)))
        x: row.width - width - 18
        anchors.verticalCenter: parent.verticalCenter
        horizontalAlignment: Text.AlignRight
        elide: Text.ElideRight
        text: row.badge
        role: "meta"
        size: 13
        tabular: true
        wght: 450
        ink: "meta"
    }

    TTooltip {
        text: row.folded ? row.text : ""
        hovered: row.folded && ma.containsMouse && !ma.pressed
        below: true
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPressed: DS.markPointer()
        onClicked: row.clicked()
    }
}
