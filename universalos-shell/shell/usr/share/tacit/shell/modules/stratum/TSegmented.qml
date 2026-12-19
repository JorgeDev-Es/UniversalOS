import QtQuick
import QtQuick.Layouts

// Quiet, slim Stratum segmented control with reactive thumb geometry and keyboard arrow navigation.
Item {
    id: seg

    property var model: []
    property int currentIndex: 0
    property bool frameless: false
    property bool scalable: true
    property bool accentActive: false
    signal activated(int index)

    readonly property int pad: 2
    readonly property Item activeItem: {
        const _n = rep.count;
        const _w = row.width;
        if (_n <= 0 || currentIndex < 0 || currentIndex >= _n) return null;
        return rep.itemAt(currentIndex);
    }

    implicitHeight: Math.round(32 * (scalable ? Math.max(1.0, DS.fontScale) : 1.0))
    implicitWidth: row.implicitWidth + pad * 2

    activeFocusOnTab: (visible && rep.count > 0) || activeFocus
    Accessible.role: Accessible.PageTabList

    Keys.onLeftPressed: event => {
        if (rep.count > 0) {
            seg.activated((seg.currentIndex - 1 + rep.count) % rep.count);
            event.accepted = true;
        }
    }
    Keys.onRightPressed: event => {
        if (rep.count > 0) {
            seg.activated((seg.currentIndex + 1) % rep.count);
            event.accepted = true;
        }
    }

    MaterialSurface {
        visible: !seg.frameless
        anchors.fill: parent
        radius: DS.rControl
        role: 0
        fillColor: DS.washWell
        edgeColor: "transparent"
    }

    MaterialSurface {
        id: activeThumb
        y: seg.pad
        height: seg.height - seg.pad * 2
        radius: Math.max(4, DS.rControl - seg.pad)
        role: seg.accentActive ? 2 : 1
        fillColor: seg.accentActive ? DS.accent : DS.washActive
        edgeColor: "transparent"
        visible: seg.activeItem !== null && width > 2
        x: seg.activeItem ? seg.activeItem.x + seg.pad : seg.pad
        width: seg.activeItem ? seg.activeItem.width : 0
        Behavior on x {
            enabled: activeThumb.width > 2
            NumberAnimation {
                duration: DS.keyboardNavActive ? 0 : DS.dur(200)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: DS.easeArrive
            }
        }
        Behavior on width {
            enabled: activeThumb.width > 2
            NumberAnimation {
                duration: DS.keyboardNavActive ? 0 : DS.dur(200)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: DS.easeArrive
            }
        }
    }

    TFocusRing {
        shown: seg.activeFocus
        corner: DS.rControl
    }

    RowLayout {
        id: row
        x: seg.pad
        y: seg.pad
        width: Math.max(0, seg.width - seg.pad * 2)
        height: Math.max(0, seg.height - seg.pad * 2)
        spacing: 2

        Repeater {
            id: rep
            model: seg.model

            Item {
                id: tabItem
                required property var modelData
                required property int index

                readonly property bool isObj: typeof modelData === "object"
                readonly property string label: isObj ? (modelData.label || "") : String(modelData)
                readonly property string icon: isObj ? (modelData.icon || "") : ""
                readonly property string tip: isObj ? (modelData.tooltip || "") : ""
                readonly property bool active: index === seg.currentIndex
                readonly property real iconW: icon.length > 0 ? 15 : 0
                readonly property real gapW: (icon.length > 0 && label.length > 0) ? 5 : 0
                readonly property real padW: (icon.length > 0 && label.length === 0) ? 16 : 20
                readonly property real prefW: Math.ceil(iconW + gapW + (label.length > 0 ? lblMetrics.advanceWidth : 0) + padW)

                Layout.fillHeight: true
                Layout.fillWidth: true
                Layout.preferredWidth: prefW
                Layout.minimumWidth: (icon.length > 0 && label.length === 0) ? 26 : Math.min(prefW, 44)

                scale: ma.pressed ? 0.97 : 1.0
                Behavior on scale {
                    NumberAnimation {
                        duration: ma.pressed ? 0 : DS.dur(DS.msPress)
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: DS.easeArrive
                    }
                }

                TextMetrics {
                    id: lblMetrics
                    font: tabLbl.font
                    text: tabItem.label
                }

                Row {
                    id: content
                    anchors.centerIn: parent
                    spacing: 5
                    TGlyph {
                        visible: tabItem.icon.length > 0
                        anchors.verticalCenter: parent.verticalCenter
                        text: tabItem.icon; size: 15
                        ink: tabItem.active ? (seg.accentActive ? "onAccent" : "main") : ma.containsMouse ? "sec" : "meta"
                    }
                    TText {
                        id: tabLbl
                        visible: tabItem.label.length > 0
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: opticalDy
                        opticalCenter: true
                        readonly property real availW: Math.max(0, tabItem.width - (tabItem.icon.length > 0 ? 32 : 12))
                        width: Math.min(Math.ceil(lblMetrics.advanceWidth) + 1, availW)
                        elide: Text.ElideRight
                        text: tabItem.label
                        role: "row"
                        size: 13
                        scalable: seg.scalable
                        wght: tabItem.active ? (seg.accentActive ? 560 : 540) : 440
                        ink: tabItem.active ? (seg.accentActive ? "onAccent" : "main") : ma.containsMouse ? "sec" : "meta"
                    }
                }

                TTooltip {
                    text: tabItem.tip.length > 0 ? tabItem.tip : (tabLbl.truncated ? tabItem.label : "")
                    hovered: ma.containsMouse && !ma.pressed
                    below: true
                }

                MouseArea {
                    id: ma
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onPressed: DS.markPointer()
                    onClicked: seg.activated(tabItem.index)
                }
            }
        }
    }
}
