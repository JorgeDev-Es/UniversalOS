import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell.Widgets
import qs.modules.common
import qs.modules.common.primitives
import qs.modules.stratum as S

Column {
    id: tgl
    property string kind: ""
    property string word: ""
    property string wallpaper: ""
    property color ground: S.DS.baseWarm
    property real seeThrough: 0.15
    property bool blurred: true
    property bool chosen: false
    signal picked()
    spacing: 7

    activeFocusOnTab: true
    readonly property bool keyboardFocus: tgl.activeFocus && S.DS.keyboardNavActive
    Keys.onReturnPressed: tgl.picked()
    Keys.onEnterPressed: tgl.picked()
    Keys.onSpacePressed: tgl.picked()

    Item {
        width: 112
        height: 70

        S.MediaSquircle {
            anchors.fill: parent
            sourceUrl: tgl.wallpaper.length > 0 ? "file://" + tgl.wallpaper.split("/").map(encodeURIComponent).join("/") : ""
            radius: S.DS.rThumb
            selected: tgl.chosen
            ringWidth: 2.0
            ringColor: S.DS.accent
            rimAlpha: 0.0
            fallbackColor: S.DS.baseCool
        }
        // Dual-plane Stratum glass preview: Clear (luminous translucent glass), Frosted (soft diffused veil),
        // and Solid (opaque obsidian) with single-pass calibrated alpha so all three states read unmistakably.
        Item {
            id: miniPane
            x: 14
            y: 11
            width: parent.width - 28
            height: parent.height - 22
            readonly property bool isSolid: tgl.kind === "solid" || (tgl.kind === "" && tgl.seeThrough <= 0.001)
            readonly property bool isFrosted: tgl.kind === "frosted" || (tgl.kind === "" && !isSolid && tgl.seeThrough <= 0.16)
            readonly property real paneA: isSolid ? 1.0 : (isFrosted ? 0.72 : 0.42)
            readonly property real sheetA: isSolid ? 1.0 : (isFrosted ? 0.56 : 0.34)
            ClippingRectangle {
                anchors.fill: parent
                radius: 6
                color: "transparent"
                Image {
                    id: miniWall
                    x: -miniPane.x
                    y: -miniPane.y
                    width: 112
                    height: 70
                    source: tgl.wallpaper.length > 0 ? "file://" + tgl.wallpaper.split("/").map(encodeURIComponent).join("/") : ""
                    sourceSize.width: 160
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    visible: false
                    layer.enabled: !S.DS.softwareBackend && !miniPane.isSolid
                }
                MultiEffect {
                    anchors.fill: miniWall
                    visible: !S.DS.softwareBackend && !miniPane.isSolid && miniWall.status === Image.Ready
                    source: miniWall
                    blurEnabled: true
                    blur: tgl.blurred ? (miniPane.isFrosted ? 0.92 : 0.38) : 0
                    blurMax: miniPane.isFrosted ? 24 : 12
                }
                Rectangle {
                    anchors.fill: parent
                    radius: 6
                    color: Qt.rgba(S.DS.baseCool.r, S.DS.baseCool.g, S.DS.baseCool.b, miniPane.paneA)
                    border.width: 0
                }
            }
            // Mini left rail indicator lines
            Column {
                x: 5
                y: 7
                spacing: 4
                Repeater {
                    model: [11, 9, 12]
                    Rectangle {
                        required property int modelData
                        width: modelData
                        height: 2
                        radius: 1
                        color: Qt.rgba(1, 1, 1, 0.28)
                    }
                }
            }
            // Lifted Plane 0 reading sheet (calibrated alpha so it never double-opaques Clear/Frosted)
            Rectangle {
                x: 22
                y: 4
                width: parent.width - 26
                height: parent.height - 8
                radius: 4
                color: Qt.rgba(S.DS.baseWarm.r, S.DS.baseWarm.g, S.DS.baseWarm.b, miniPane.sheetA)
                border.width: 0
                Column {
                    x: 6
                    y: 6
                    spacing: 4
                    Repeater {
                        model: [30, 20, 34]
                        Rectangle {
                            required property int modelData
                            width: modelData
                            height: 2.5
                            radius: 1.25
                            color: Qt.rgba(1, 1, 1, 0.34)
                        }
                    }
                }
            }
        }
        S.TFocusRing {
            shown: tgl.keyboardFocus
            corner: S.DS.rThumb
        }
        MouseArea {
            id: tglArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onPressed: S.DS.markPointer()
            onClicked: tgl.picked()
        }
    }
    S.TText {
        anchors.horizontalCenter: parent.horizontalCenter
        text: tgl.word
        role: "meta"
        size: 13
        wght: tgl.chosen ? 540 : 440
        ink: tgl.chosen ? "main" : "meta"
    }
}
