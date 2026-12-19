import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.stratum as S

// Stratum notification group expand pill: calm tonal wash, tabular count, rotating chevron.
Item {
    id: root
    required property int count
    required property bool expanded
    property real fontSize: 13
    property real iconSize: 16
    property var altAction: null
    readonly property alias hovered: ma.containsMouse
    readonly property alias pressed: ma.pressed
    signal clicked()

    implicitHeight: Math.max(24, contentRow.implicitHeight + 6)
    implicitWidth: Math.max(contentRow.implicitWidth + 14, 28)
    Layout.alignment: Qt.AlignVCenter
    Layout.fillHeight: false

    activeFocusOnTab: (root.enabled && root.visible) || root.activeFocus
    Accessible.role: Accessible.Button
    Accessible.name: root.expanded ? "Collapse notifications" : "Expand notifications"
    Keys.onReturnPressed: event => { if (root.enabled) { root.clicked(); event.accepted = true; } }
    Keys.onEnterPressed:  event => { if (root.enabled) { root.clicked(); event.accepted = true; } }
    Keys.onSpacePressed:  event => { if (root.enabled) { root.clicked(); event.accepted = true; } }

    scale: (ma.pressed && root.enabled) ? 0.97 : 1.0
    Behavior on scale { NumberAnimation { duration: ma.pressed ? 0 : S.DS.dur(S.DS.msPress) } }

    S.MaterialSurface {
        anchors.fill: parent
        radius: S.DS.rControl
        role: 1
        fillColor: ma.pressed ? S.DS.washActive : (ma.containsMouse || root.activeFocus) ? S.DS.washHover : S.DS.washSubtle
        edgeColor: "transparent"
        hovered: ma.containsMouse || root.activeFocus
        pressed: ma.pressed
    }

    S.TFocusRing {
        shown: root.activeFocus
        corner: S.DS.rControl
    }

    RowLayout {
        id: contentRow
        anchors.centerIn: parent
        spacing: 3
        S.TText {
            Layout.leftMargin: 2
            visible: root.count > 1
            text: root.count
            role: "meta"
            size: Math.max(13, root.fontSize)
            tabular: true
            wght: 520
            ink: "main"
        }
        S.TGlyph {
            text: "keyboard_arrow_down"
            size: root.iconSize
            ink: (ma.containsMouse || root.activeFocus) ? "main" : "sec"
            rotation: root.expanded ? 180 : 0
            Behavior on rotation {
                NumberAnimation { duration: S.DS.dur(160); easing.type: Easing.BezierSpline; easing.bezierCurve: S.DS.easeArrive }
            }
        }
    }

    MouseArea {
        id: ma
        anchors.fill: parent
        enabled: root.enabled
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onPressed: S.DS.markPointer()
        onClicked: mouse => {
            if (mouse.button === Qt.RightButton && root.altAction)
                root.altAction();
            else
                root.clicked();
        }
    }
}
