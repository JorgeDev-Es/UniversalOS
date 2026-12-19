import QtQuick

// Alpha-only 1-pass scroll-edge fade Flickable (scroll_fade.frag.qsb on GPU; clean clip on software backend).
Item {
    id: root

    default property alias content: innerCol.data
    property real fadePx: 20
    property real contentPaddingTop: 0
    property real contentPaddingBottom: 24
    property alias contentY: flick.contentY
    property alias contentHeight: flick.contentHeight
    property alias flickable: flick
    readonly property bool scrolled: flick.contentY > 2

    readonly property real topFadeNorm: Math.min(fadePx, Math.max(0, flick.contentY)) / Math.max(1, flick.height)
    readonly property real bottomRem: Math.max(0, flick.contentHeight - flick.contentY - flick.height)
    readonly property real botFadeNorm: Math.min(fadePx, bottomRem) / Math.max(1, flick.height)
    readonly property bool needsFade: !DS.softwareBackend && (topFadeNorm > 0.0005 || botFadeNorm > 0.0005)

    Flickable {
        id: flick
        anchors.fill: parent
        clip: true
        pixelAligned: true
        boundsBehavior: Flickable.StopAtBounds
        contentWidth: width
        contentHeight: innerCol.implicitHeight + root.contentPaddingTop + root.contentPaddingBottom

        layer.enabled: root.needsFade && root.visible && flick.width > 0 && flick.height > 0
        layer.smooth: true
        layer.effect: ShaderEffect {
            readonly property real u_topFade: root.topFadeNorm
            readonly property real u_bottomFade: root.botFadeNorm
            fragmentShader: Qt.resolvedUrl("shaders/scroll_fade.frag.qsb")
        }

        Column {
            id: innerCol
            y: root.contentPaddingTop
            width: flick.width
            spacing: 0
        }
    }
}
