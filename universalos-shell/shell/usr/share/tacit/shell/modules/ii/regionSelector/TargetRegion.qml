pragma ComponentBehavior: Bound
import qs.modules.common
import qs.modules.stratum as S
import qs.services
import QtQuick
import Quickshell
import Quickshell.Widgets

// Target window/layer/content highlight over the region selector: soft translucent wash +
// crisp Ceramic Alabaster hairline, with a calm frosted Stratum label chip.
Rectangle {
    id: root
    required property var clientDimensions

    property color colBackground: Qt.alpha(S.DS.bgElevated, 0.88)
    property color colForeground: S.DS.inkMain
    property bool showLabel: Config.options.regionSelector.targetRegions.showLabel
    property bool showIcon: false
    property bool targeted: false
    property color borderColor: S.DS.accent
    property color fillColor: "transparent"
    property string text: ""
    property real textPadding: 10

    z: 2
    color: root.fillColor.a > 0
        ? root.fillColor
        : (root.targeted ? Qt.rgba(S.DS.accent.r, S.DS.accent.g, S.DS.accent.b, 0.045) : "transparent")
    border.color: root.borderColor
    border.width: root.targeted ? 1.5 : 1
    radius: S.DS.rCard

    Behavior on color {
        ColorAnimation { duration: S.DS.dur(120) }
    }
    Behavior on border.color {
        ColorAnimation { duration: S.DS.dur(120) }
    }

    visible: opacity > 0
    Behavior on opacity {
        NumberAnimation { duration: S.DS.dur(140) }
    }

    x: clientDimensions.at[0]
    y: clientDimensions.at[1]
    width: clientDimensions.size[0]
    height: clientDimensions.size[1]

    Loader {
        anchors {
            top: parent.top
            left: parent.left
            topMargin: root.textPadding
            leftMargin: root.textPadding
        }

        active: root.showLabel && root.text.length > 0
        sourceComponent: Item {
            implicitWidth: regionInfoRow.implicitWidth + 20
            implicitHeight: Math.max(26, regionInfoRow.implicitHeight + 8)

            S.MaterialSurface {
                anchors.fill: parent
                radius: S.DS.rPill
                role: 1
                fillColor: root.colBackground
                edgeColor: S.DS.hairlineSoft
            }

            Row {
                id: regionInfoRow
                anchors.centerIn: parent
                spacing: 6

                Loader {
                    id: regionIconLoader
                    active: root.showIcon
                    visible: active
                    anchors.verticalCenter: parent.verticalCenter
                    sourceComponent: IconImage {
                        implicitSize: 16
                        source: Quickshell.iconPath(AppSearch.guessIcon(root.text), "image-missing")
                    }
                }

                S.TText {
                    id: regionText
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.verticalCenterOffset: opticalDy
                    opticalCenter: true
                    text: root.text
                    role: "meta"
                    size: 13
                    scalable: false
                    wght: root.targeted ? 540 : 460
                    ink: root.targeted ? "main" : "sec"
                }
            }
        }
    }
}
