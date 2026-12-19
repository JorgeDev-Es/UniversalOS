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
    id: aboutPage
    property var root
    property var pageScroll
    property var pageColumn
    property var faceCopy
    implicitHeight: about.implicitHeight

    ColumnLayout {
        id: about
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 0

        property string model: ""
        property int cores: 0
        property real memoryKb: 0
        property real diskSize: 0
        property real diskFree: 0
        property bool showSystemDetails: false
        property string releaseFileText: ""
        property string osReleaseFileText: ""
        FileView {
            id: tacitReleaseFile
            path: "/usr/share/tacit/release"
            printErrors: false
            onLoaded: about.releaseFileText = text()
        }
        FileView {
            id: tacitOsReleaseFile
            path: "/usr/lib/tacit/os-release"
            printErrors: false
            onLoaded: about.osReleaseFileText = text()
        }
        readonly property string tacitVersion: root.resolveTacitVersion(
            Updates.currentVersion,
            about.releaseFileText,
            about.osReleaseFileText
        )
        readonly property string tacitDisplayVersion: about.tacitVersion.split("-")[0]
        function scrollToSection(item) {
            if (!item)
                return;
            const y = item.mapToItem(pageColumn, 0, 0).y + pageColumn.y;
            pageScroll.contentY = Math.max(0, Math.min(pageScroll.contentHeight - pageScroll.height, y - 20));
        }
        // the probes run when About opens (the shell's Settings does the same), not at login
        Component.onCompleted: {
            if (SystemInfo.cpu === "")
                SystemInfo.refresh();
            about.takeAnchor(root.pageAnchor);
        }
        property bool toReset: false
        function takeAnchor(anchor) {
            if (anchor === "updates") {
                root.pageAnchor = "";
                Qt.callLater(() => root.showPage("updates"));
                return;
            }
            if (anchor === "reset") {
                about.toReset = true;
                toResetEnd.restart();
                Qt.callLater(about.showReset);
            }
            root.pageAnchor = "";
        }
        function showReset() {
            if (!about.toReset)
                return;
            const y = resetGroup.mapToItem(pageColumn, 0, 0).y + pageColumn.y;
            pageScroll.contentY = Math.max(0, Math.min(pageScroll.contentHeight - pageScroll.height, y - 20));
        }
        onImplicitHeightChanged: Qt.callLater(() => { about.showReset(); })
        Timer { id: toResetEnd; interval: 2000; onTriggered: { about.toReset = false; } }
        Connections {
            target: root
            function onAnchorAsked(anchor) { about.takeAnchor(anchor); }
        }
        Connections {
            target: pageScroll
            function onMovementStarted() { about.toReset = false; }
        }
        function gb(bytes) {
            return `${Math.round(bytes / 1e9)} GB`;
        }
        // The device tree names an ARM machine properly ("Samsung Galaxy Book4 Edge 15.6");
        // DMI is the x86 source, and some boards fill it with a placeholder.
        Process {
            running: true
            command: ["bash", "-c", `
                m=$(tr -d '\\0' < /proc/device-tree/model 2>/dev/null)
                [ -z "$m" ] && m=$(cat /sys/class/dmi/id/product_name 2>/dev/null | grep -vi 'o\\.e\\.m\\|default string')
                echo "model=$m"
                c=$(lscpu -p=core,socket 2>/dev/null | grep -v '^#' | sort -u | wc -l)
                echo "cores=$([ "$c" -gt 0 ] && echo "$c" || nproc)"
                echo "mem=$(awk '/MemTotal/ {print $2}' /proc/meminfo)"
                df -B1 --output=size,avail / | tail -1 | awk '{print "disk=" $1 " " $2}'
            `]
            stdout: SplitParser {
                onRead: data => {
                    const i = data.indexOf("=");
                    const k = data.slice(0, i), v = data.slice(i + 1).trim();
                    if (k === "model") about.model = v;
                    else if (k === "cores") about.cores = parseInt(v);
                    else if (k === "mem") about.memoryKb = parseFloat(v);
                    else if (k === "disk") {
                        const [size, free] = v.split(" ").map(Number);
                        about.diskSize = size;
                        about.diskFree = free;
                    }
                }
            }
        }

        // Arena About Hero — 66×66 live wallpaper emblem + thin Display title + calm machine line + 2 clean navigation buttons
        readonly property string wallThumbPath: /\.(mp4|webm|mkv|mov|avi)$/i.test(Config.options.background.wallpaperPath)
            ? Config.options.background.thumbnailPath : Config.options.background.wallpaperPath

        ColumnLayout {
            id: aboutHeroCard
            Layout.fillWidth: true
            spacing: 0

            RowLayout {
                Layout.fillWidth: true
                spacing: 22

                S.MediaSquircle {
                    id: aboutEmblem
                    Layout.preferredWidth: 66
                    Layout.preferredHeight: 66
                    Layout.alignment: Qt.AlignVCenter
                    radius: 16
                    rimAlpha: 0.14
                    fallbackColor: S.DS.washSubtle
                    sourceUrl: about.wallThumbPath.length > 0
                        ? "file://" + about.wallThumbPath.split("/").map(encodeURIComponent).join("/") : ""

                    S.TGlyph {
                        visible: !aboutEmblem.ready
                        anchors.centerIn: parent
                        text: "diamond"
                        size: 26
                        ink: "accent"
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 5

                    S.TText {
                        Layout.fillWidth: true
                        text: `${Product.name} ${about.tacitDisplayVersion}`
                        role: "display"
                        size: 36
                        wght: 310
                        ink: "main"
                        elide: Text.ElideRight
                    }

                    S.TText {
                        Layout.fillWidth: true
                        text: about.model.length > 0 ? about.model : SystemInfo.hostname
                        role: "meta"
                        size: 13.5
                        ink: "meta"
                        elide: Text.ElideRight
                    }
                }
            }

            Item { Layout.preferredHeight: 22 }

            Row {
                spacing: 10
                S.TButton {
                    text: "Software updates"
                    variant: "subtle"
                    onClicked: root.showPage("updates")
                }
                S.TButton {
                    text: "Restore points"
                    variant: "subtle"
                    onClicked: about.scrollToSection(resetGroup)
                }
            }
        }

        // Pure Arena borderless hardware spec table directly on the matte reading sheet (ZERO icon column, ZERO outer card!)
        ColumnLayout {
            Layout.fillWidth: true
            Layout.topMargin: 34
            Layout.bottomMargin: 28
            spacing: 0

            S.TSpecRow { Layout.fillWidth: true; visible: about.model.length > 0; quietKey: true; softDivider: true; label: "Model"; value: about.model }
            S.TSpecRow { Layout.fillWidth: true; visible: SystemInfo.cpu.length > 0; quietKey: true; softDivider: true; label: "Processor"; value: about.cores > 0 ? `${SystemInfo.cpu} · ${about.cores} cores` : SystemInfo.cpu }
            S.TSpecRow { Layout.fillWidth: true; visible: SystemInfo.gpu.length > 0; quietKey: true; softDivider: true; label: "Graphics"; value: root.humanizeGpu(SystemInfo.gpu) }
            S.TSpecRow { Layout.fillWidth: true; visible: about.memoryKb > 0; quietKey: true; softDivider: true; label: "Memory"; value: `${Math.ceil(about.memoryKb / 1048576)} GB` }
            S.TSpecRow { Layout.fillWidth: true; visible: about.diskSize > 0; quietKey: true; softDivider: true; label: "Storage"; value: `${about.gb(about.diskFree)} free of ${about.gb(about.diskSize)}` }
            S.TSpecRow { Layout.fillWidth: true; quietKey: true; softDivider: true; label: "Name"; value: SystemInfo.hostname }
            S.TSpecRow { Layout.fillWidth: true; quietKey: true; softDivider: true; label: "Running for"; value: DateTime.uptime }
            S.TSpecRow {
                Layout.fillWidth: true
                quietKey: true
                softDivider: true
                divider: about.showSystemDetails
                label: "System details"
                value: about.showSystemDetails ? "Hide" : `${SystemInfo.distroName}`
                interactive: true
                chevron: !about.showSystemDetails
                onClicked: about.showSystemDetails = !about.showSystemDetails
            }
            S.TSpecRow { Layout.fillWidth: true; visible: about.showSystemDetails; quietKey: true; softDivider: true; label: "System"; value: SystemInfo.distroName }
            S.TSpecRow { Layout.fillWidth: true; visible: about.showSystemDetails; quietKey: true; softDivider: true; divider: false; label: "Kernel"; value: `Linux ${SystemInfo.kernelVersion.split("-")[0]}` }
        }

        // Calm plain-words Reset & rollback:
        // shows the latest pre-update restore point and offers an in-place confirmed reset of
        // Tacit appearance/shell settings to defaults without ever touching user files or accounts.
        TonalGroup {
            id: resetGroup
            title: "Reset & rollback"
            property bool justReset: false
            readonly property var latestRestorePoint: root?.updatesSaved?.restorePoint ?? Updates.restorePoint
            SettingRow {
                clickable: false
                glyph: "history"
                label: "Pre-update restore point"
                description: {
                    const rp = resetGroup.latestRestorePoint;
                    if (!rp)
                        return "No restore point yet · one is saved automatically before each update.";
                    const ver = rp.version ? `Tacit ${`${rp.version}`.split("-")[0]}` : "Previous system";
                    const kind = rp.snapshotOk
                        ? (Updates.rollbackBootEntry ? "System snapshot ready in startup menu" : "System snapshot saved")
                        : "System list saved";
                    return `${ver} · ${kind}. Choose it from the startup menu if you ever need to go back.`;
                }
            }
            SettingRow {
                clickable: false
                glyph: "restart_alt"
                label: "Reset Tacit settings"
                description: resetGroup.justReset
                    ? "Appearance and shell settings are back to Tacit's defaults. Your files, apps, and accounts were not touched."
                    : "Puts appearance, desktop, and shell settings back to defaults. Your files, apps, and accounts stay untouched. Can't be undone."
                control: TextButton {
                    label: resetGroup.justReset ? "Reset again" : "Reset settings"
                    confirm: "Can't be undone · press again to reset"
                    onPressed: {
                        root.resetSettingsToDefaults();
                        resetGroup.justReset = true;
                    }
                }
            }
        }
        TonalGroup {
            id: moveInGroup
            title: "Move in"
            SettingRow {
                glyph: "drive_file_move"
                label: "Move in from Windows or Mac"
                description: "Bring your files, bookmarks, and saved passwords from a drive or USB stick"
                onActivated: root.openMoveIn()
                control: TextButton {
                    label: "Open Move in"
                    onPressed: root.openMoveIn()
                }
            }
        }
    }
}
