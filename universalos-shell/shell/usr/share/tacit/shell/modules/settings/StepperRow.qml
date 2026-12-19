import QtQuick
import QtQuick.Layouts
import qs.modules.stratum as S

/** A number with a floor and a ceiling: two quiet Stratum buttons and a tabular value between them. */
SettingRow {
    id: root
    property int value: 0
    property int from: 0
    property int to: 100
    property int stepSize: 1
    property string suffix: ""
    property var format: null           // value => text, for a unit the value is not stored in
    signal moved(int value)
    clickable: false
    Keys.onLeftPressed: if (root.value > root.from) root.moved(Math.max(root.from, root.value - root.stepSize))
    Keys.onRightPressed: if (root.value < root.to) root.moved(Math.min(root.to, root.value + root.stepSize))

    control: S.MaterialSurface {
        implicitWidth: stepRow.implicitWidth + 6
        implicitHeight: 32
        radius: S.DS.rControl
        role: 0
        fillColor: S.DS.washWell
        edgeColor: "transparent"

        RowLayout {
            id: stepRow
            anchors.centerIn: parent
            spacing: 2
            Step {
                glyph: "remove"
                enabled: root.enabled && root.value > root.from
                onPressed: root.moved(Math.max(root.from, root.value - root.stepSize))
            }
            S.TText {
                Layout.preferredWidth: 64
                horizontalAlignment: Text.AlignHCenter
                text: root.format ? root.format(root.value) : `${root.value}${root.suffix}`
                role: "row"
                size: 13
                wght: 500
                tabular: true
                ink: root.enabled ? "main" : "faint"
            }
            Step {
                glyph: "add"
                enabled: root.enabled && root.value < root.to
                onPressed: root.moved(Math.min(root.to, root.value + root.stepSize))
            }
        }
    }

    component Step: Item {
        id: step
        property string glyph: ""
        signal pressed()
        implicitWidth: 26
        implicitHeight: 26
        opacity: step.enabled ? 1 : 0.35

        S.MaterialSurface {
            anchors.fill: parent
            radius: S.DS.rControl - 2
            role: 1
            fillColor: S.DS.washSubtle
            hovered: stepArea.containsMouse && step.enabled
            pressed: stepArea.pressed && step.enabled
            opacity: (stepArea.containsMouse && step.enabled) ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: S.DS.dur(S.DS.msHover) } }
        }
        S.TGlyph {
            anchors.centerIn: parent
            text: step.glyph
            size: 16
            ink: step.enabled ? "main" : "faint"
        }
        MouseArea {
            id: stepArea
            anchors.fill: parent
            enabled: step.enabled
            hoverEnabled: true
            cursorShape: step.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onPressed: S.DS.markPointer()
            onClicked: step.pressed()
        }
    }
}
