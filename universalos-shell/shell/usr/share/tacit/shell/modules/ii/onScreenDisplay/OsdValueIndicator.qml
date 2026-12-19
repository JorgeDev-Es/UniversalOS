import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.stratum as S

Item {
    id: root
    required property real value
    required property string icon
    required property string name
    property bool rotateIcon: false
    property bool scaleIcon: false
    property real from: 0.0
    property real to: 1.0

    readonly property real norm: Math.max(0, Math.min(1, (root.value - root.from) / Math.max(0.0001, root.to - root.from)))

    implicitWidth: Appearance.sizes.osdWidth + 4 * Appearance.sizes.elevationMargin + 80
    implicitHeight: valueIndicator.implicitHeight + 2 * Appearance.sizes.elevationMargin

    Item {
        id: valueIndicator
        anchors {
            fill: parent
            margins: Appearance.sizes.elevationMargin
        }
        implicitWidth: valueRow.implicitWidth + 16
        implicitHeight: 44

        S.MaterialSurface {
            anchors.fill: parent
            radius: S.DS.rPill
            role: 1
            fillColor: S.DS.panelGround
            edgeColor: "transparent"
        }

        RowLayout {
            id: valueRow
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 16
            spacing: 12

            Item {
                Layout.preferredWidth: 28
                Layout.preferredHeight: 28
                Layout.alignment: Qt.AlignVCenter

                S.MaterialSurface {
                    anchors.fill: parent
                    radius: S.DS.rPill
                    role: 1
                    fillColor: S.DS.washSubtle
                }

                S.TGlyph {
                    id: iconSymbol
                    anchors.centerIn: parent
                    ink: "accent"
                    text: root.icon
                    size: 17
                    rotation: 180 * (root.rotateIcon ? root.value : 0)

                    Behavior on rotation {
                        NumberAnimation { duration: S.DS.dur(180); easing.type: Easing.BezierSpline; easing.bezierCurve: S.DS.easeArrive }
                    }
                }
            }

            // Stratum precision level track (clearly readable unfilled groove + Ceramic Alabaster fill)
            Item {
                id: valueProgressBar
                Layout.fillWidth: true
                Layout.preferredHeight: 6
                Layout.alignment: Qt.AlignVCenter

                Rectangle {
                    anchors.fill: parent
                    radius: 3
                    color: S.DS.darkMode ? Qt.rgba(1, 1, 1, 0.14) : Qt.rgba(0, 0, 0, 0.12)
                }

                Rectangle {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: Math.max(6, parent.width * root.norm)
                    radius: 3
                    color: S.DS.accent

                    Behavior on width {
                        NumberAnimation { duration: S.DS.dur(120); easing.type: Easing.BezierSpline; easing.bezierCurve: S.DS.easeArrive }
                    }
                }
            }

            S.TText {
                id: valueText
                Layout.preferredWidth: 38
                Layout.alignment: Qt.AlignVCenter
                horizontalAlignment: Text.AlignRight
                role: "row"
                size: 14
                wght: 540
                tabular: true
                ink: "main"
                text: `${Math.round(root.value * 100)}%`
            }
        }
    }
}
