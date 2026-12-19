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
    id: appsPage
    property var root
    property var pageScroll
    property var pageColumn
    property var faceCopy
    implicitHeight: ap.implicitHeight

    ColumnLayout {
        id: ap
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 0

        // default apps come from scripts/settings/default_apps.py, which reads the .desktop
        // files and mimeapps.list and writes both
        readonly property string defaultsScript: `${Directories.scriptPath}/settings/default_apps.py`
        property var roles: ({})
        Process {
            id: listDefaults
            running: true
            command: ["python3", ap.defaultsScript, "list"]
            stdout: StdioCollector {
                onStreamFinished: {
                    try {
                        ap.roles = JSON.parse(text);
                    } catch (e) {}
                }
            }
        }
        // Picks made while one is still applying wait here; running them together would race on the files.
        property var queuedDefaults: []
        property string defaultError: ""
        Process {
            id: setDefault
            property string errText: ""
            onRunningChanged: if (running) errText = ""
            stderr: StdioCollector {
                onStreamFinished: setDefault.errText = text.trim()
            }
            onExited: code => {
                if (code !== 0)
                    ap.defaultError = setDefault.errText || "Couldn't save that default app.";
                else
                    ap.defaultError = "";
                if (ap.queuedDefaults.length > 0) {
                    setDefault.command = ap.queuedDefaults[0];
                    ap.queuedDefaults = ap.queuedDefaults.slice(1);
                    setDefault.running = true;
                } else {
                    listDefaults.running = true;
                }
            }
        }

        Group {
            title: "Open at login"
            actions: S.TButton {
                visible: Config.options.hyprland.autostartApps.enable && Config.options.hyprland.autostartApps.apps.length > 0
                icon: "play_arrow"
                text: "Run now"
                variant: "subtle"
                compact: true
                onClicked: {
                    Config.writeNow();
                    Quickshell.execDetached(["python3", Quickshell.shellPath("scripts/hyprland/autostart.py"), "--now"]);
                }
            }
            SwitchRow {
                glyph: "login"
                label: "Open apps when you log in"
                checked: Config.options.hyprland.autostartApps.enable
                onToggled: value => Config.options.hyprland.autostartApps.enable = value
            }
            Repeater {
                model: Config.options.hyprland.autostartApps.enable ? Config.options.hyprland.autostartApps.apps : []
                SettingRow {
                    id: sa
                    required property var modelData
                    required property int index
                    clickable: false
                    glyph: "apps"
                    label: root.appName(sa.modelData.cmd)
                    description: `On workspace ${sa.modelData.workspace ?? 1}`
                    control: RowMenu {
                        items: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10].map(w => ({ label: `On workspace ${w}`, checked: (sa.modelData.workspace ?? 1) === w, run: () => root.setStartup(sa.index, w) }))
                            .concat([{ label: "Do not open at login", run: () => root.removeStartup(sa.index) }])
                    }
                }
            }
            ChoiceRow {
                id: addStartupRow
                asList: true
                visible: Config.options.hyprland.autostartApps.enable && addStartupRow.options.length > 0
                glyph: "add"
                label: "Add an app"
                // the ones already on the list are left out, as the dock's Pin an app does
                options: root.appOptions.filter(o => !root.startupList().some(s => s.cmd === root.plainExec(root.appEntries.find(e => e.id === o.value))))
                current: ""
                onPicked: value => root.addStartup(value)
            }
        }

        Group {
            title: "Default apps"
            visible: Object.values(ap.roles).some(r => r.options.length > 0)
            S.TStratumBanner {
                Layout.fillWidth: true
                Layout.bottomMargin: shown ? 6 : 0
                inset: 0
                shown: ap.defaultError.length > 0
                tone: "risk"
                text: ap.defaultError
            }
            Repeater {
                model: [
                    { role: "browser", label: "Web browser", glyph: "public" },
                    { role: "files", label: "Files", glyph: "folder" },
                    { role: "terminal", label: "Terminal", glyph: "terminal" },
                    { role: "mail", label: "Mail", glyph: "mail" },
                    { role: "images", label: "Pictures", glyph: "image" },
                    { role: "video", label: "Video", glyph: "movie" },
                    { role: "music", label: "Music", glyph: "music_note" },
                    { role: "pdf", label: "PDF documents", glyph: "picture_as_pdf" },
                    { role: "text", label: "Text", glyph: "description" }
                ]
                ChoiceRow {
                    id: da
                    required property var modelData
                    readonly property var info: ap.roles[da.modelData.role] ?? { current: "", options: [] }
                    visible: da.info.options.length > 0
                    asList: true
                    glyph: da.modelData.glyph
                    label: da.modelData.label
                    options: da.info.options.map(o => ({ value: o.id, label: o.name }))
                    // the terminal has no MIME type: its current value is the shell's apps.terminal
                    current: da.modelData.role !== "terminal" ? da.info.current
                        : (da.info.options.find(o => o.exec.split(" ")[0] === Config.options.apps.terminal.split(" ")[0])?.id ?? Config.options.apps.terminal)
                    onPicked: value => {
                        if (da.modelData.role === "terminal") {
                            const o = da.info.options.find(x => x.id === value);
                            if (o)
                                Config.options.apps.terminal = o.exec;
                        }
                        const cmd = ["python3", ap.defaultsScript, "set", da.modelData.role, value];
                        if (setDefault.running) {
                            ap.queuedDefaults = [...ap.queuedDefaults, cmd];
                        } else {
                            setDefault.command = cmd;
                            setDefault.running = true;
                        }
                    }
                }
            }
        }
        function expandHome(p) {
            const s = String(p ?? "").trim();
            if (s === "~") return Quickshell.env("HOME");
            if (s.startsWith("~/")) return `${Quickshell.env("HOME")}${s.slice(1)}`;
            return s;
        }
        Advanced {
            SettingRow {
                id: snipPathRow
                property bool missing: false
                readonly property string resolvedPath: ap.expandHome(Config.options.screenSnip.savePath)
                onResolvedPathChanged: {
                    if (resolvedPath.length === 0) { missing = false; return; }
                    snipPathCheck.running = false;
                    snipPathCheck.running = true;
                }
                clickable: false
                activeFocusOnTab: false
                label: "Screenshots"
                description: resolvedPath.length === 0 ? "Only copied to the clipboard"
                    : snipPathRow.missing ? "Folder doesn't exist yet" : ""
                Process {
                    id: snipPathCheck
                    running: snipPathRow.resolvedPath.length > 0
                    command: ["test", "-d", snipPathRow.resolvedPath]
                    onExited: code => snipPathRow.missing = code !== 0
                }
                control: RowLayout {
                    spacing: 6
                    LineField {
                        id: snipField
                        implicitWidth: 210
                        clearOnEscape: false
                        placeholder: "Only copy them"
                        text: Config.options.screenSnip.savePath
                        onAccepted: Config.options.screenSnip.savePath = ap.expandHome(text)
                        onEditingFinished: {
                            const expanded = ap.expandHome(text);
                            if (expanded !== Config.options.screenSnip.savePath)
                                Config.options.screenSnip.savePath = expanded;
                        }
                    }
                    S.TButton {
                        icon: "folder_open"
                        text: "Choose…"
                        variant: "subtle"
                        compact: true
                        onClicked: root.pickFolder("Screenshots folder", snipPathRow.resolvedPath || FileUtils.trimFileProtocol(Directories.pictures),
                            path => { Config.options.screenSnip.savePath = path; })
                    }
                }
            }
            SettingRow {
                id: recordPathRow
                property bool missing: false
                readonly property string resolvedPath: ap.expandHome(Config.options.screenRecord.savePath)
                onResolvedPathChanged: {
                    if (resolvedPath.length === 0) { missing = false; return; }
                    recordPathCheck.running = false;
                    recordPathCheck.running = true;
                }
                clickable: false
                activeFocusOnTab: false
                label: "Screen recordings"
                description: recordPathRow.missing ? "Folder doesn't exist yet" : ""
                Process {
                    id: recordPathCheck
                    running: recordPathRow.resolvedPath.length > 0
                    command: ["test", "-d", recordPathRow.resolvedPath]
                    onExited: code => recordPathRow.missing = code !== 0
                }
                control: RowLayout {
                    spacing: 6
                    LineField {
                        id: recordField
                        implicitWidth: 210
                        clearOnEscape: false
                        placeholder: "Videos folder"
                        text: Config.options.screenRecord.savePath
                        onAccepted: Config.options.screenRecord.savePath = ap.expandHome(text)
                        onEditingFinished: {
                            const expanded = ap.expandHome(text);
                            if (expanded !== Config.options.screenRecord.savePath)
                                Config.options.screenRecord.savePath = expanded;
                        }
                    }
                    S.TButton {
                        icon: "folder_open"
                        text: "Choose…"
                        variant: "subtle"
                        compact: true
                        onClicked: root.pickFolder("Screen recordings folder", recordPathRow.resolvedPath || FileUtils.trimFileProtocol(Directories.videos),
                            path => { Config.options.screenRecord.savePath = path; })
                    }
                }
            }
        }
    }
}
