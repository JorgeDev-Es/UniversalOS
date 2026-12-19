import QtQuick
import QtQuick.Effects
import Quickshell.Widgets
import qs.modules.common
import qs.modules.common.functions
import qs.modules.stratum as S

/**
 * One look of the see-through setting as a picture: a small window over the real wallpaper at that
 * transparency, its name under it. Built in Stratum grammar with calm concentric selection.
 */
Column {
    id: gl
    property string word: ""
    property string wallpaper: ""
    property color ground: S.DS.baseWarm
    property real seeThrough: 0.15
    property bool blurred: true
    property bool chosen: false
    signal picked()
    spacing: 8

    activeFocusOnTab: true
    readonly property bool keyboardFocus: gl.activeFocus && S.DS.keyboardNavActive
    Keys.onReturnPressed: gl.picked()
    Keys.onEnterPressed: gl.picked()
    Keys.onSpacePressed: gl.picked()

    Item {
        id: frame
        width: 124
        height: 78

        S.MaterialSurface {
            anchors.fill: parent
            radius: S.DS.rCard + 2
            role: gl.chosen ? 2 : 0
            fillColor: gl.chosen ? S.DS.washActive : S.DS.washWell
            edgeColor: gl.chosen ? Qt.alpha(S.DS.accent, 0.72) : "transparent"
            hovered: ma.containsMouse
            pressed: ma.pressed
        }

        S.TFocusRing {
            anchors.fill: parent
            shown: gl.keyboardFocus
            corner: S.DS.rCard + 2
        }

        ClippingRectangle {
            id: pic
            anchors.fill: parent
            anchors.margins: 4
            radius: S.DS.rThumb
            color: S.DS.baseCool

            Image {
                id: wall
                anchors.fill: parent
                source: gl.wallpaper.length > 0 ? "file://" + gl.wallpaper.split("/").map(encodeURIComponent).join("/") : ""
                sourceSize.width: 256
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
            }

            Item {
                id: pane
                x: 16
                y: 12
                width: parent.width - 32
                height: parent.height - 24
                Item {
                    anchors.fill: parent
                    anchors.margins: 1
                    clip: true
                    MultiEffect {
                        visible: !S.DS.softwareBackend && wall.status === Image.Ready
                        x: -pane.x - 1
                        y: -pane.y - 1
                        width: pic.width
                        height: pic.height
                        source: wall
                        blurEnabled: true
                        blur: gl.blurred ? 1 : 0
                        blurMax: 24
                    }
                }
                Rectangle {
                    anchors.fill: parent
                    radius: 6
                    color: ColorUtils.transparentize(gl.ground, gl.seeThrough)
                    border.width: 0
                }
                Column {
                    x: 8
                    y: 9
                    spacing: 5
                    Repeater {
                        model: [44, 32, 50]
                        Rectangle {
                            required property int modelData
                            width: modelData
                            height: 3
                            radius: 1.5
                            color: Qt.alpha(S.DS.inkMain, 0.32)
                        }
                    }
                }
            }
        }

        MouseArea {
            id: ma
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onPressed: S.DS.markPointer()
            onClicked: gl.picked()
        }
    }

    S.TText {
        anchors.horizontalCenter: parent.horizontalCenter
        text: gl.word
        role: "row"
        size: 13
        wght: gl.chosen ? 540 : 440
        ink: gl.chosen ? "main" : (ma.containsMouse ? "sec" : "meta")
    }
}
