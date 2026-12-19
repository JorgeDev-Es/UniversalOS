import QtQuick
import QtQuick.Window

// Production Stratum Window Canvas — calm lifted matte reading sheet over a quiet rail.
// Runs real depth_window.frag.qsb + contact_ao.frag.qsb on GPU; falls back cleanly on software backends.
Item {
    id: root

    property real radius: 0
    property real railWidth: 0
    property real inspectorWidth: 0
    property real topHeaderHeight: DS.sheetTopInset
    property real shadowStrength: 0.0
    property url wallpaperUrl: DS.wallUrl
    property bool seeThrough: true
    property bool respectGlass: seeThrough
    property bool paintBackdrop: true

    readonly property int sheetInset: DS.sheetInset
    readonly property int sheetGap: DS.sheetGap
    // Internal top clearance for Headband (14px) / Buttons (32px) / Off (0px) inside the seamless full-bleed window.
    readonly property real sheetTop: topHeaderHeight
    readonly property real dpr: (Window.window && Window.window.devicePixelRatio > 0) ? Window.window.devicePixelRatio : 1.0
    readonly property real shadowPad: 44
    readonly property real effBedAlpha: root.respectGlass ? DS.bedAlpha : 1.0
    readonly property real effSheetAlpha: root.respectGlass ? DS.sheetAlpha : 1.0

    default property alias content: contentLayer.data

    property vector4d uvRect: Qt.vector4d(0.04, 0.04, 0.92, 0.90)

    // Hidden source image wrapped in a manual-update ShaderEffectSource so changing wallpaper/theme
    // atomically uploads the new GPU texture without ever dropping u_blurWall to black.
    Image {
        id: blurTex
        width: 96
        height: 60
        smooth: true
        asynchronous: true
        cache: false
        fillMode: Image.PreserveAspectCrop
        source: root.paintBackdrop ? root.wallpaperUrl : ""
        sourceSize.width: 96
        onStatusChanged: {
            if (status === Image.Ready)
                blurWallSrc.scheduleUpdate();
        }
        Component.onCompleted: {
            if (status === Image.Ready)
                blurWallSrc.scheduleUpdate();
        }
    }

    ShaderEffectSource {
        id: blurWallSrc
        visible: false
        sourceItem: root.paintBackdrop ? blurTex : null
        hideSource: true
        live: false
        smooth: true
        textureSize: Qt.size(96, 60)
    }

    onWallpaperUrlChanged: {
        if (blurTex.status === Image.Ready)
            blurWallSrc.scheduleUpdate();
    }

    Connections {
        target: DS
        function onBaseCoolChanged() { if (blurTex.status === Image.Ready) blurWallSrc.scheduleUpdate(); }
        function onHorizonColChanged() { if (blurTex.status === Image.Ready) blurWallSrc.scheduleUpdate(); }
    }

    // Software fallback (headless CI smoke tests with QT_QUICK_BACKEND=software):
    // non-overlapping sibling planes match depth_window.frag's exact per-plane alpha (zero double-compositing).
    Item {
        visible: root.paintBackdrop && DS.softwareBackend
        anchors.fill: parent
        Rectangle {
            visible: root.railWidth > 0
            x: 0
            y: 0
            width: Math.min(parent.width, root.railWidth)
            height: parent.height
            radius: 0
            color: Qt.rgba(DS.baseCool.r, DS.baseCool.g, DS.baseCool.b, root.effBedAlpha)
        }
        Rectangle {
            x: root.railWidth > 0 ? root.railWidth : 0
            y: 0
            width: Math.max(0, parent.width - x - (root.inspectorWidth > 0 ? root.inspectorWidth : 0))
            height: parent.height
            radius: (root.railWidth <= 0 && root.inspectorWidth <= 0) ? root.radius : 0
            color: Qt.rgba(DS.baseWarm.r, DS.baseWarm.g, DS.baseWarm.b, root.effSheetAlpha)
        }
        Rectangle {
            visible: root.inspectorWidth > 0
            anchors.right: parent.right
            y: 0
            width: Math.min(parent.width, root.inspectorWidth)
            height: parent.height
            radius: 0
            color: Qt.rgba(DS.baseCool.r, DS.baseCool.g, DS.baseCool.b, root.effSheetAlpha)
        }
    }

    // Lazily allocate window contact_ao GPU node only when shadowStrength > 0.01
    Loader {
        active: root.paintBackdrop && !DS.softwareBackend && root.shadowStrength > 0.01
        x: -root.shadowPad
        y: -root.shadowPad
        width: root.width + root.shadowPad * 2
        height: root.height + root.shadowPad * 2
        sourceComponent: Component {
            ShaderEffect {
                anchors.fill: parent
                readonly property vector2d u_size: Qt.vector2d(width, height)
                readonly property vector2d u_boxSize: Qt.vector2d(root.width, root.height)
                readonly property real u_radius: root.radius
                readonly property real u_strength: root.shadowStrength
                fragmentShader: Qt.resolvedUrl("shaders/contact_ao.frag.qsb")
            }
        }
    }

    ShaderEffect {
        visible: root.paintBackdrop && !DS.softwareBackend
        anchors.fill: parent
        readonly property variant u_blurWall: blurWallSrc
        readonly property vector2d u_size: Qt.vector2d(width, height)
        readonly property real u_radius: root.radius
        readonly property real u_sheetRadius: DS.rPanel
        readonly property real u_dpr: root.dpr
        readonly property real u_mode: DS.depthMode
        readonly property real u_railW: root.railWidth
        readonly property real u_inspW: root.inspectorWidth
        readonly property vector4d u_uvRect: root.uvRect

        readonly property color u_baseCool: DS.baseCool
        readonly property color u_baseWarm: DS.baseWarm
        readonly property color u_horizonCol: DS.horizonCol
        readonly property color u_accent: DS.accent
        readonly property real u_bedAlpha: root.effBedAlpha
        readonly property real u_sheetAlpha: root.effSheetAlpha
        readonly property real u_topH: root.topHeaderHeight

        fragmentShader: Qt.resolvedUrl("shaders/depth_window.frag.qsb")
    }

    Item {
        id: contentLayer
        anchors.fill: parent
    }
}
