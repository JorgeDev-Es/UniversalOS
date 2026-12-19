import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S
import qs.services
import QtQuick

// Top docked notch strip shown while selecting a screenshot region: keeps the signature
// DockedRect silhouette over the notch with time centered, mode hint in the left wing,
// and shape selector + close in the right wing (switching to release verb + live size on drag).
Item {
    id: root

    property bool shown: false
    property bool dragging: false
    property string glyph: ""
    property string hint: ""
    property string releaseText: ""
    property string sizeText: ""
    property string timeText: ""
    // 0 rectangle, 1 circle
    property int shapeIndex: 0
    property real closedWidth: 108
    property real fullWidth: 800
    property real topMargin: 0
    property color ground: S.DS.panelGround
    signal shapeChosen(int index)
    signal closeRequested()

    readonly property real edgeInset: 20
    // Clear of the centered time, including 12-hour strings ("10:33 AM").
    readonly property real centreHalf: Math.max(42, IslandController.clockWidth / 2 + 12)
    readonly property real targetWidth: root.shown ? Math.max(root.fullWidth, root.closedWidth) : root.closedWidth

    x: parent ? Math.round((parent.width - width) / 2) : 0
    y: topMargin
    width: parent ? Math.min(Math.max(root.closedWidth, parent.width - 24), root.targetWidth) : root.targetWidth
    height: 34

    readonly property int duration: S.DS.dur(Appearance.animationCurves.expressiveDefaultSpatialDuration)
    readonly property list<real> curve: Appearance.animationCurves.expressiveDefaultSpatial
    Behavior on width {
        NumberAnimation {
            duration: root.duration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.curve
        }
    }

    DockedRect {
        anchors.fill: parent
        edge: "top"
        cornerRadius: 16
        fillet: 10
        color: root.ground
        borderWidth: 1
        borderColor: S.DS.hairlineSoft
    }

    // Presses on the strip must not start a selection underneath it.
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
    }

    S.TText {
        anchors.centerIn: parent
        anchors.verticalCenterOffset: opticalDy
        opticalCenter: true
        text: root.timeText
        size: 16
        scalable: false
        wght: 500
        tabular: true
        ink: "main"
    }

    // -- left wing
    Item {
        anchors {
            left: parent.left
            leftMargin: root.edgeInset
            right: parent.horizontalCenter
            rightMargin: root.centreHalf
            top: parent.top
            bottom: parent.bottom
        }
        opacity: root.shown ? 1 : 0
        Behavior on opacity {
            NumberAnimation { duration: S.DS.dur(140) }
        }

        S.TGlyph {
            id: modeGlyph
            visible: root.glyph.length > 0
            anchors.verticalCenter: parent.verticalCenter
            text: root.glyph
            size: 16
            ink: root.dragging ? "main" : "sec"
        }

        S.TText {
            anchors {
                left: modeGlyph.visible ? modeGlyph.right : parent.left
                leftMargin: modeGlyph.visible ? 8 : 0
                right: parent.right
                verticalCenter: parent.verticalCenter
                verticalCenterOffset: opticalDy
            }
            opticalCenter: true
            text: root.hint
            elide: Text.ElideRight
            size: 14
            scalable: false
            wght: 460
            ink: "sec"
            opacity: root.dragging ? 0 : 1
            Behavior on opacity {
                NumberAnimation { duration: S.DS.dur(S.DS.msHover) }
            }
        }

        S.TText {
            anchors {
                left: modeGlyph.visible ? modeGlyph.right : parent.left
                leftMargin: modeGlyph.visible ? 8 : 0
                right: parent.right
                verticalCenter: parent.verticalCenter
                verticalCenterOffset: opticalDy
            }
            opticalCenter: true
            text: root.releaseText
            elide: Text.ElideRight
            size: 14
            scalable: false
            wght: 520
            ink: "main"
            opacity: root.dragging ? 1 : 0
            Behavior on opacity {
                NumberAnimation { duration: S.DS.dur(S.DS.msHover) }
            }
        }
    }

    // -- right wing
    Item {
        anchors {
            right: parent.right
            rightMargin: root.edgeInset
            left: parent.horizontalCenter
            leftMargin: root.centreHalf
            top: parent.top
            bottom: parent.bottom
        }
        opacity: root.shown ? 1 : 0
        Behavior on opacity {
            NumberAnimation { duration: S.DS.dur(140) }
        }

        // While dragging: live tabular dimensions.
        S.TText {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: opticalDy
            opticalCenter: true
            text: root.sizeText
            size: 14
            scalable: false
            wght: 520
            tabular: true
            ink: "main"
            opacity: root.dragging && root.sizeText.length > 0 ? 1 : 0
            Behavior on opacity {
                NumberAnimation { duration: S.DS.dur(S.DS.msHover) }
            }
        }

        // Before dragging: Stratum segmented shape switcher + compact close button.
        Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8
            enabled: !root.dragging
            opacity: root.dragging ? 0 : 1
            Behavior on opacity {
                NumberAnimation { duration: S.DS.dur(S.DS.msHover) }
            }

            S.TSegmented {
                anchors.verticalCenter: parent.verticalCenter
                height: 26
                scalable: false
                accentActive: true
                model: [Translation.tr("Rectangle"), Translation.tr("Circle")]
                currentIndex: root.shapeIndex
                onActivated: index => root.shapeChosen(index)
            }

            S.TButton {
                anchors.verticalCenter: parent.verticalCenter
                width: 24
                height: 24
                compact: true
                pill: true
                scalable: false
                variant: "word"
                icon: "close"
                tooltip: Translation.tr("Cancel")
                onClicked: root.closeRequested()
            }
        }
    }
}
