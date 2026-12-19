import QtQuick
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

// The way forward: Tacit warm sand fill + dark charcoal ink for Continue, bright warm horizon light for Install,
// and risk ink + warning glyph for Erase. Zero outlined borders.
Item {
    id: a
    property string text
    property bool later: false
    property bool prominent: false
    property bool destructive: false
    signal clicked()
    width: Math.max(Look.px(240), contentRow.width + Look.px(72))
    height: Look.px(58)
    activeFocusOnTab: !later
    // a held key's repeats are not presses: one held Enter went through two pages, the second of them Erase
    Keys.onReturnPressed: event => { if (!later && !event.isAutoRepeat) clicked(); }
    Keys.onEnterPressed: event => { if (!later && !event.isAutoRepeat) clicked(); }
    Keys.onSpacePressed: event => { if (!later && !event.isAutoRepeat) clicked(); }
    scale: ma.pressed && !later ? 0.97 : 1
    Behavior on scale { Anim { type: Anim.FastEffects } }
    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: a.later ? Qt.rgba(1, 1, 1, 0.06)
             : a.destructive ? Qt.rgba(1, 1, 1, a.activeFocus ? 0.16 : ma.containsMouse ? 0.13 : 0.10)
             : a.prominent ? (a.activeFocus ? "#f9d8b8" : ma.containsMouse ? "#f6cfa9" : Look.light)
             : (a.activeFocus ? ColorUtils.mix("#ffffff", Tacit.accent, 0.18) : ma.containsMouse ? ColorUtils.mix("#ffffff", Tacit.accent, 0.10) : Tacit.accent)
        Behavior on color { ColorAnimation { duration: 160 } }
    }
    Row {
        id: contentRow
        anchors.centerIn: parent
        spacing: Look.px(10)
        MaterialSymbol {
            visible: a.destructive && !a.later
            anchors.verticalCenter: parent.verticalCenter
            text: "warning"
            iconSize: Look.fs(20)
            color: Appearance.colors.colError
        }
        T {
            id: at
            anchors.verticalCenter: parent.verticalCenter
            text: a.text
            font.pixelSize: Look.fs(19)
            font.weight: a.prominent || a.destructive ? Font.DemiBold : Font.Medium
            color: a.later ? Look.meta
                 : a.destructive ? Appearance.colors.colError
                 : a.prominent ? "#12100e"
                 : Tacit.inkOnAccent
        }
    }
    MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; cursorShape: a.later ? Qt.ArrowCursor : Qt.PointingHandCursor; onClicked: if (!a.later) a.clicked() }
}
