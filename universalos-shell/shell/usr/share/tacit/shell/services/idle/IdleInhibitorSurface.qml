import QtQuick
import Quickshell
import Quickshell.Wayland

// Lazy-loaded Wayland idle inhibitor surface: only allocated when Caffeine or active video holds the screen awake.
IdleInhibitor {
    enabled: true
    window: PanelWindow {
        implicitWidth: 0
        implicitHeight: 0
        color: "transparent"
        anchors {
            right: true
            bottom: true
        }
        mask: Region {
            item: null
        }
    }
}
