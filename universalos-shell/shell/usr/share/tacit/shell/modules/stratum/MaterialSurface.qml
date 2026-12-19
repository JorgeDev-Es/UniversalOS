import QtQuick
import QtQuick.Window

// Tactile Stratum control surface (zero gimmicky cursor glow!).
// Runs depth_surface.frag.qsb on GPU; degrades cleanly to Rectangle on software backend.
Item {
    id: surf

    // 0=recessed well, 1=subtle lift/hover/active, 2=primary soft-accent, 3=floating pill, 4=floating rail/sheet
    property int role: 1
    property real radius: DS.rControl
    property bool hovered: false
    property bool pressed: false
    property real shadowStrength: 0.0
    property color fillColor: role === 0 ? DS.washWell
                            : role === 2 ? DS.accent
                            : role === 3 ? DS.baseWarm
                            : role === 4 ? DS.floatingRailGround
                            : DS.washSubtle
    property color edgeColor: "transparent"

    readonly property real dpr: (Window.window && Window.window.devicePixelRatio > 0) ? Window.window.devicePixelRatio : 1.0
    readonly property real shadowPad: 40
    property real u_hover: hovered ? 1.0 : 0.0
    property real u_pressed: pressed ? 1.0 : 0.0

    Behavior on u_hover { enabled: surf.visible; NumberAnimation { duration: DS.dur(DS.msHover) } }
    Behavior on u_pressed { enabled: surf.visible; NumberAnimation { duration: surf.pressed ? 0 : DS.dur(DS.msPress) } }

    // Lazily allocate contact_ao GPU node only when elevation shadowStrength > 0.01
    Loader {
        active: !DS.softwareBackend && surf.visible && surf.shadowStrength > 0.01 && surf.width > 0 && surf.height > 0
        x: -surf.shadowPad
        y: -surf.shadowPad
        width: surf.width + surf.shadowPad * 2
        height: surf.height + surf.shadowPad * 2
        sourceComponent: Component {
            ShaderEffect {
                anchors.fill: parent
                readonly property vector2d u_size: Qt.vector2d(width, height)
                readonly property vector2d u_boxSize: Qt.vector2d(surf.width, surf.height)
                readonly property real u_radius: surf.radius
                readonly property real u_strength: surf.shadowStrength
                fragmentShader: Qt.resolvedUrl("shaders/contact_ao.frag.qsb")
            }
        }
    }

    Rectangle {
        visible: DS.softwareBackend
        anchors.fill: parent
        radius: Math.min(surf.radius, Math.min(width, height) * 0.5)
        color: surf.fillColor
        border.width: surf.edgeColor.a > 0.005 ? 1 : 0
        border.color: surf.edgeColor
    }

    ShaderEffect {
        visible: !DS.softwareBackend
        anchors.fill: parent
        readonly property vector2d u_size: Qt.vector2d(width, height)
        readonly property real u_radius: surf.radius
        readonly property real u_dpr: surf.dpr
        readonly property real u_mode: DS.depthMode
        readonly property real u_role: surf.role
        readonly property real u_hover: surf.u_hover
        readonly property real u_pressed: surf.u_pressed
        readonly property color u_fillColor: surf.fillColor
        readonly property color u_edgeColor: surf.edgeColor
        readonly property color u_horizonCol: DS.horizonCol

        fragmentShader: Qt.resolvedUrl("shaders/depth_surface.frag.qsb")
    }
}
