import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.primitives
import qs.modules.tacit
import qs.modules.stratum as S
// factory-allow: legacy-widget-regression — modules/settings/* primitives are migrated to Stratum
import ".."

Item {
    id: lockPage
    property var root
    property var pageScroll
    property var pageColumn
    property var faceCopy
    implicitHeight: _col.implicitHeight

    ColumnLayout {
        id: _col
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 0
        Group {
            title: "The lock screen"
            SwitchRow {
                label: "Varied shapes for the password dots"
                checked: Config.options.lock.materialShapeChars
                onToggled: value => Config.options.lock.materialShapeChars = value
            }
            SwitchRow {
                label: "Music controls"
                checked: Config.options.lock.showMedia
                onToggled: value => Config.options.lock.showMedia = value
            }
        }
        Group {
            title: "Security"
            SwitchRow {
                glyph: "power_settings_new"
                label: "Ask for the password to shut down or restart"
                checked: Config.options.lock.security.requirePasswordToPower
                onToggled: value => Config.options.lock.security.requirePasswordToPower = value
            }
        }
        Group {
            title: "When you step away"
            note: Object.keys(root.idleTimes).length > 0 ? "" : "No time is set for locking or sleeping, so nothing happens when you step away."
            ChoiceRow {
                visible: root.idleTimes.lock !== undefined
                glyph: "lock_clock"
                label: "Lock the screen after"
                options: root.idleOptions("lock", [60, 120, 180, 300, 600, 900, 1800, 3600])
                current: root.idleTimes.lock ?? 0
                onPicked: value => root.setIdleTime("lock", value)
            }
            ChoiceRow {
                visible: root.idleTimes.screen !== undefined
                glyph: "monitor"
                label: "Turn the screen off after"
                options: root.idleOptions("screen", [60, 120, 180, 300, 600, 900, 1800, 3600], true)
                current: root.idleTimes.screen ?? 0
                onPicked: value => root.setIdleTime("screen", value)
            }
            ChoiceRow {
                visible: root.idleTimes.sleep !== undefined
                glyph: "bedtime"
                label: "Sleep after"
                options: root.idleOptions("sleep", [300, 600, 900, 1800, 3600, 7200], true)
                current: root.idleTimes.sleep ?? 0
                onPicked: value => root.setIdleTime("sleep", value)
            }
        }
    }
}
