import QtQuick
import QtQuick.Layouts

// Inline Stratum prompt/status banner (zero modal popups!).
Item {
    id: banner

    property bool shown: false
    property string text: ""
    property string tone: "accent"     // "accent" | "risk" | "neutral"
    property string primaryLabel: ""
    property string secondaryLabel: ""
    property real inset: 16
    signal primaryClicked()
    signal secondaryClicked()

    readonly property color toneCol: tone === "risk" ? DS.risk : tone === "neutral" ? DS.inkSec : DS.accent

    implicitHeight: shown ? Math.max(46, bannerRow.implicitHeight + 18) : 0
    height: implicitHeight
    clip: true
    visible: height > 1

    Behavior on implicitHeight {
        NumberAnimation {
            duration: DS.dur(banner.shown ? DS.msArrive : DS.msLeave)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: banner.shown ? DS.easeArrive : DS.easeLeave
        }
    }

    MaterialSurface {
        anchors.fill: parent
        anchors.leftMargin: banner.inset
        anchors.rightMargin: banner.inset
        anchors.topMargin: 2
        anchors.bottomMargin: 4
        radius: DS.rGroup
        role: 1
        fillColor: Qt.rgba(Qt.color(banner.toneCol).r, Qt.color(banner.toneCol).g, Qt.color(banner.toneCol).b, 0.12)
        edgeColor: "transparent"
    }

    RowLayout {
        id: bannerRow
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: -1
        anchors.leftMargin: banner.inset + 14
        anchors.rightMargin: banner.inset + 10
        spacing: 10

        TText {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            text: banner.text
            role: "row"
            size: 13
            wght: 470
            ink: "main"
            wrapMode: Text.WordWrap
            lineHeight: 1.28
        }

        TButton {
            visible: banner.secondaryLabel.length > 0
            text: banner.secondaryLabel
            variant: "word"
            compact: true
            onClicked: banner.secondaryClicked()
        }

        TButton {
            visible: banner.primaryLabel.length > 0
            text: banner.primaryLabel
            variant: banner.tone === "risk" ? "risk" : "primary"
            compact: true
            onClicked: banner.primaryClicked()
        }
    }
}
