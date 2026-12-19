import QtQuick
import QtQuick.Effects
import qs.modules.common
import qs.modules.stratum as S

// Text with a soft band of light sweeping across it while `active` (OpenChamber's running-tool
// shine): the text in its own tone, a brighter copy masked by a moving gradient over it.
Item {
    id: shine
    property string text: ""
    property bool active: false
    // rests: the band sweeps only while agents' work moves (Appearance.agentsMoving); a sweep under way finishes
    property bool rests: false
    property int pixelSize: 15
    property int weight: Font.Normal
    property int wght: -1
    property string family: S.DS.fontMain
    property color color: S.DS.inkMain
    property color glowColor: Qt.lighter(S.DS.inkMain, 1.12)
    property int elide: Text.ElideRight
    readonly property int resolvedWght: shine.wght > 0 ? shine.wght
        : shine.weight === Font.DemiBold ? 600
        : shine.weight === Font.Bold ? 650
        : shine.weight === Font.Medium ? 520
        : 450
    readonly property real bandWidth: Math.max(40, base.width * 0.35)
    property real bandX: -bandWidth

    // TextMetrics keeps implicitWidth independent of shine.width so callers binding width: implicitWidth never loop
    TextMetrics { id: metrics; font: base.font; text: shine.text }
    implicitWidth: Math.ceil(metrics.advanceWidth)
    implicitHeight: base.implicitHeight

    S.TText {
        id: base
        width: shine.width
        text: shine.text
        textFormat: Text.PlainText
        maximumLineCount: 1
        elide: shine.elide
        size: shine.pixelSize
        wght: shine.resolvedWght
        font.family: shine.family
        color: shine.color
    }
    S.TText {
        id: bright
        visible: false
        layer.enabled: shine.active && !S.DS.reduceMotion
        width: shine.width
        text: shine.text
        textFormat: Text.PlainText
        maximumLineCount: 1
        elide: shine.elide
        size: shine.pixelSize
        wght: shine.resolvedWght
        font.family: shine.family
        color: shine.glowColor
    }
    Item {
        id: band
        visible: false
        layer.enabled: shine.active && !S.DS.reduceMotion
        width: base.width
        height: base.height
        Rectangle {
            x: shine.bandX
            y: 0
            width: shine.bandWidth
            height: parent.height
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "transparent" }
                GradientStop { position: 0.5; color: "white" }
                GradientStop { position: 1; color: "transparent" }
            }
        }
    }
    MultiEffect {
        visible: shine.active && !S.DS.reduceMotion
        width: base.width
        height: base.height
        source: bright
        maskEnabled: true
        maskSource: band
    }
    NumberAnimation on bandX {
        running: shine.active && shine.visible && (shine.Window.window?.visible ?? true) && (!shine.rests || Appearance.agentsMoving) && !S.DS.reduceMotion
        loops: Animation.Infinite
        alwaysRunToEnd: true
        from: -shine.bandWidth
        to: base.width + shine.bandWidth * 0.2
        duration: 1500
        easing.type: Easing.InOutQuad
    }
}
