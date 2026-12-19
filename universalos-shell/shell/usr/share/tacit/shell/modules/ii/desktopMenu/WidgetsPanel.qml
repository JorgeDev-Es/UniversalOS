import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S

// Widgets, beside the desktop menu: lock, then the widgets kept on the desktop (the same
// list as Settings > Desktop widgets).
Item {
    id: root
    implicitHeight: col.implicitHeight + 28

    readonly property var widgetList: [
        { "key": "clock", "name": "Clock", "icon": "schedule" },
        { "key": "weather", "name": "Weather", "icon": "partly_cloudy_day" },
        { "key": "worldClock", "name": "World clock", "icon": "public" },
        { "key": "resources", "name": "System resources", "icon": "monitor_heart" },
        { "key": "timers", "name": "Timers", "icon": "timer" },
        { "key": "images", "name": "Image converter", "icon": "photo_library" },
        { "key": "customImage", "name": "Custom image", "icon": "image" },
        { "key": "userCard", "name": "You card", "icon": "person" }
    ]

    S.MaterialSurface {
        anchors.fill: parent
        radius: S.DS.rWindow
        role: 2
        fillColor: Qt.alpha(S.DS.bgElevated, 0.94)
        edgeColor: "transparent"
    }

    ColumnLayout {
        id: col
        anchors { fill: parent; margins: 14 }
        spacing: 8

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2
            MenuSwitch {
                glyph: Config.options.background.widgetsLocked ? "lock" : "lock_open"
                label: Translation.tr("Lock positions")
                on: Config.options.background.widgetsLocked
                onFlipped: value => Config.options.background.widgetsLocked = value
            }
        }
        MenuHairline {}
        S.TText {
            text: Translation.tr("On the desktop")
            role: "meta"
            size: 13
            wght: 520
            ink: "meta"
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2
            Repeater {
                model: root.widgetList
                MenuSwitch {
                    required property var modelData
                    glyph: modelData.icon
                    label: Translation.tr(modelData.name)
                    on: Config.options.background.widgets[modelData.key].enable
                    onFlipped: value => Config.options.background.widgets[modelData.key].enable = value
                }
            }
        }
    }
}
