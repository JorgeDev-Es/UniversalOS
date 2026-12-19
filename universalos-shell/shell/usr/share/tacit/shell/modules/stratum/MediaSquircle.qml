import QtQuick
import QtQuick.Window

// Single-pass G2 continuous squircle media frame (n=3.6) + luminance-adaptive 1-phys-px inner rim
// + single-pass solid G2 selection frame (eliminates double-ring moire!).
// Degrades cleanly to rounded Rectangle + Image on software backends.
Item {
    id: root

    property url sourceUrl
    property real radius: DS.rThumb
    property real rimAlpha: 0.12
    property real veilStrength: 0.0
    property bool selected: false
    property real ringWidth: 2.0
    property color ringColor: DS.accent
    property int fillMode: Image.PreserveAspectCrop
    property bool asynchronous: true
    property color fallbackColor: DS.washTray
    readonly property int status: img.status
    readonly property bool ready: img.status === Image.Ready
    readonly property real naturalAspect: img.implicitHeight > 0 ? img.implicitWidth / img.implicitHeight : 1.0

    readonly property real dpr: (Window.window && Window.window.devicePixelRatio > 0) ? Window.window.devicePixelRatio : 1.0
    // Quantize decode resolution into discrete mipmap buckets so smooth rail/window resize never
    // triggers per-frame JPEG re-decodes or blank fallback flashes during animation.
    readonly property real _rawDecodeW: Math.max(root.width, root.height * 1.8) * root.dpr
    readonly property int decodeWidth: _rawDecodeW <= 480 ? 512 : (_rawDecodeW <= 960 ? 1024 : 1600)

    Rectangle {
        visible: !root.ready || DS.softwareBackend
        anchors.fill: parent
        radius: root.radius
        color: root.fallbackColor
        border.width: root.selected ? root.ringWidth : (root.rimAlpha > 0 ? 1 : 0)
        border.color: root.selected ? root.ringColor : DS.hairlineSoft
        clip: true

        Image {
            visible: DS.softwareBackend && root.sourceUrl.toString().length > 0
            anchors.fill: parent
            anchors.margins: root.selected ? root.ringWidth : 0
            smooth: true
            mipmap: true
            asynchronous: root.asynchronous
            source: DS.softwareBackend ? root.sourceUrl : ""
            fillMode: root.fillMode
            sourceSize.width: root.decodeWidth
        }
    }

    Image {
        id: img
        anchors.fill: parent
        visible: false
        smooth: true
        mipmap: true
        asynchronous: root.asynchronous
        source: root.sourceUrl
        fillMode: root.fillMode
        sourceSize.width: root.decodeWidth
        layer.enabled: !DS.softwareBackend && root.visible && root.ready && root.width > 0 && root.height > 0
        layer.smooth: true
    }

    ShaderEffect {
        visible: !DS.softwareBackend && root.visible && root.ready && root.width > 0 && root.height > 0
        anchors.fill: parent
        readonly property variant source: img
        readonly property vector2d u_size: Qt.vector2d(width, height)
        readonly property real u_radius: root.radius
        readonly property real u_dpr: root.dpr
        readonly property real u_rimAlpha: root.rimAlpha
        readonly property real u_veilStrength: root.veilStrength
        readonly property real u_ringWidth: root.selected ? root.ringWidth : 0.0
        readonly property color u_ringColor: root.ringColor

        fragmentShader: Qt.resolvedUrl("shaders/media_squircle.frag.qsb")
    }
}
