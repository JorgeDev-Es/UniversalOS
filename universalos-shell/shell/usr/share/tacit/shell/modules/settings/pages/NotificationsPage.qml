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
    id: notificationsPage
    property var root
    property var pageScroll
    property var pageColumn
    property var faceCopy
    implicitHeight: np.implicitHeight

    ColumnLayout {
        id: np
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 0
        // Do not disturb is the shell's; asked over IPC, since a second notification server
        // cannot run in this process.
        property bool silent: false
        Process {
            id: readSilent
            running: true
            command: ["qs", "-p", Directories.shellFile, "ipc", "call", "notifications", "silent"]
            // a reply that was already on its way when the switch moved would flip it back; and with
            // no shell to answer, the state is not Do not disturb
            stdout: SplitParser { onRead: data => { if (!writeSilent.running) np.silent = data.trim() === "true"; } }
            onExited: exitCode => { if (exitCode !== 0) np.silent = false; }
        }
        Process {
            id: writeSilent
            property bool was: false
            stdout: StdioCollector { id: writeSilentOut }
            stderr: StdioCollector { id: writeSilentErr }
            // not answered (root.shellAnswered): Do not disturb is as it was, until the shell's own answer
            onExited: (code, status) => {
                if (!root.shellAnswered(status === 0 ? code : -1, writeSilentOut.text + writeSilentErr.text))
                    np.silent = writeSilent.was;
                readSilent.running = true;
            }
            readonly property Timer patience: Timer {
                interval: 5000
                running: writeSilent.running
                onTriggered: writeSilent.running = false
            }
        }
        Connections {
            target: root
            function onActiveChanged() {
                if (root.active)
                    readSilent.running = true;
            }
        }
        Group {
            SwitchRow {
                glyph: "do_not_disturb_on"
                label: "Do not disturb"
                description: "Notifications arrive without a pop-up and wait in the notification centre"
                checked: np.silent
                onToggled: value => {
                    writeSilent.was = np.silent;
                    np.silent = value;
                    writeSilent.command = ["qs", "-p", Directories.shellFile, "ipc", "call", "notifications", "setSilent", value ? "true" : "false"];
                    writeSilent.running = true;
                }
            }
        }
        Group {
            title: "Pop-ups"
            ChoiceRow {
                glyph: "timer"
                label: "How long a pop-up stays"
                options: [3000, 5000, 7000, 10000].concat([3000, 5000, 7000, 10000].includes(Config.options.notifications.timeout) ? [] : [Config.options.notifications.timeout])
                    .map(ms => ({ value: ms, label: `${ms / 1000} s` }))
                current: Config.options.notifications.timeout
                onPicked: value => Config.options.notifications.timeout = value
            }
            ChoiceRow {
                glyph: "picture_in_picture"
                label: "Where pop-ups appear"
                options: root.notificationCorners
                current: root.notificationCorner
                onPicked: value => Config.options.notifications.position = value
            }
        }
    }
}
