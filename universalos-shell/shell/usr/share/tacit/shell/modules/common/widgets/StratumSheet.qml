import QtQuick
import qs.modules.common

// Stratum Plane 0 lifted matte reading/work sheet over the recessed atmospheric rail bed.
// Calm architectural stillness: subtle overhead micro-bevel + dark OFF-channel crease, zero gimmicky mouse glow.
Rectangle {
    id: sheet

    property bool elevated: true

    color: elevated ? Tacit.sheetGround : Tacit.windowGround
    radius: Tacit.radius.panel
    border.width: 1
    border.color: Tacit.sheetCrease

    // Overhead 1px analytical sky catchlight along top inner lip
    Rectangle {
        visible: sheet.elevated
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.leftMargin: Math.max(1, sheet.radius * 0.5)
        anchors.rightMargin: Math.max(1, sheet.radius * 0.5)
        anchors.topMargin: 1
        height: 1
        color: Tacit.sheetEdge
        z: 100
    }
}
