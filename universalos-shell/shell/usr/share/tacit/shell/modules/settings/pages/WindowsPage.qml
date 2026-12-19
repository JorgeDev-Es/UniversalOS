import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import Quickshell.Hyprland
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.primitives
import qs.modules.tacit
import qs.modules.stratum as S
// factory-allow: legacy-widget-regression — modules/settings/* primitives are migrated to Stratum
import ".."

Item {
    id: windowsPage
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
        TonalGroup {
            title: "Window layout"
            // Visual schematic cards showing how Split, Main, and Scrolling arrange open windows
            Item {
                Layout.fillWidth: true
                implicitHeight: layoutCardsRow.implicitHeight + 16
                RowLayout {
                    id: layoutCardsRow
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: 0
                    anchors.rightMargin: 0
                    spacing: 12

                    Repeater {
                        model: [
                            { value: "dwindle", label: "Split", caption: "Splits the focused space" },
                            { value: "master", label: "Main", caption: "One main + side stack" },
                            { value: "scrolling", label: "Scrolling", caption: "Side-by-side strip" }
                        ]
                        delegate: Item {
                            id: layCard
                            required property var modelData
                            readonly property bool chosen: Config.options.hyprland.general.layout === layCard.modelData.value
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            implicitHeight: layCol.implicitHeight + 24
                            activeFocusOnTab: true
                            Keys.onReturnPressed: layArea.clicked(null)
                            Keys.onSpacePressed: layArea.clicked(null)

                            S.MaterialSurface {
                                anchors.fill: parent
                                radius: S.DS.rCard
                                role: 1
                                fillColor: layCard.chosen
                                    ? Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.22)
                                    : (layArea.containsMouse ? S.DS.washHover : S.DS.washTray)
                                edgeColor: "transparent"
                            }
                            ColumnLayout {
                                id: layCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                spacing: 8

                                // Mini window geometry schematic
                                Item {
                                    Layout.fillWidth: true
                                    implicitHeight: 54
                                    readonly property color paneBg: layCard.chosen
                                        ? Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.34)
                                        : Qt.rgba(S.DS.inkMain.r, S.DS.inkMain.g, S.DS.inkMain.b, S.DS.darkMode ? 0.10 : 0.13)
                                    readonly property color paneSec: layCard.chosen
                                        ? Qt.rgba(Qt.color(S.DS.accent).r, Qt.color(S.DS.accent).g, Qt.color(S.DS.accent).b, 0.18)
                                        : Qt.rgba(S.DS.inkMain.r, S.DS.inkMain.g, S.DS.inkMain.b, S.DS.darkMode ? 0.06 : 0.08)

                                    // Split (dwindle): left 50%, right top 50%, right bottom 25%+25%
                                    Item {
                                        anchors.fill: parent
                                        visible: layCard.modelData.value === "dwindle"
                                        Rectangle { x: 0; y: 0; width: parent.width * 0.48; height: parent.height; radius: 4; color: parent.parent.paneBg }
                                        Rectangle { x: parent.width * 0.51; y: 0; width: parent.width * 0.49; height: parent.height * 0.47; radius: 4; color: parent.parent.paneSec }
                                        Rectangle { x: parent.width * 0.51; y: parent.height * 0.53; width: parent.width * 0.23; height: parent.height * 0.47; radius: 4; color: parent.parent.paneSec }
                                        Rectangle { x: parent.width * 0.77; y: parent.height * 0.53; width: parent.width * 0.23; height: parent.height * 0.47; radius: 4; color: parent.parent.paneSec }
                                    }
                                    // Main (master): 62% main left, 3 equal stacked right
                                    Item {
                                        anchors.fill: parent
                                        visible: layCard.modelData.value === "master"
                                        Rectangle { x: 0; y: 0; width: parent.width * 0.60; height: parent.height; radius: 4; color: parent.parent.paneBg }
                                        Rectangle { x: parent.width * 0.63; y: 0; width: parent.width * 0.37; height: (parent.height - 6) / 3; radius: 4; color: parent.parent.paneSec }
                                        Rectangle { x: parent.width * 0.63; y: (parent.height - 6) / 3 + 3; width: parent.width * 0.37; height: (parent.height - 6) / 3; radius: 4; color: parent.parent.paneSec }
                                        Rectangle { x: parent.width * 0.63; y: 2 * ((parent.height - 6) / 3 + 3); width: parent.width * 0.37; height: (parent.height - 6) / 3; radius: 4; color: parent.parent.paneSec }
                                    }
                                    // Scrolling: 3 side-by-side columns with slight right peek
                                    Item {
                                        anchors.fill: parent
                                        clip: true
                                        visible: layCard.modelData.value === "scrolling"
                                        Rectangle { x: 0; y: 0; width: parent.width * 0.42; height: parent.height; radius: 4; color: parent.parent.paneBg }
                                        Rectangle { x: parent.width * 0.45; y: 0; width: parent.width * 0.42; height: parent.height; radius: 4; color: parent.parent.paneSec }
                                        Rectangle { x: parent.width * 0.90; y: 0; width: parent.width * 0.22; height: parent.height; radius: 4; color: parent.parent.paneSec }
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1
                                    S.TText {
                                        Layout.fillWidth: true
                                        text: layCard.modelData.label
                                        role: "row"
                                        size: 13
                                        wght: layCard.chosen ? 580 : 480
                                        ink: layCard.chosen ? "main" : "sec"
                                        elide: Text.ElideRight
                                    }
                                    S.TText {
                                        Layout.fillWidth: true
                                        text: layCard.modelData.caption
                                        role: "meta"
                                        size: 11.5
                                        ink: layCard.chosen ? "sec" : "meta"
                                        wrapMode: Text.Wrap
                                        maximumLineCount: 2
                                    }
                                }
                            }
                            S.TFocusRing { shown: layCard.activeFocus; corner: S.DS.rCard }
                            MouseArea {
                                id: layArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onPressed: S.DS.markPointer()
                                onClicked: {
                                    Config.options.hyprland.general.layout = layCard.modelData.value;
                                    HyprlandConfig.set("general:layout", layCard.modelData.value);
                                }
                            }
                        }
                    }
                }
            }
            // the two gaps together; Snug is Tacit's own 2 px between, 5 px at the edge (Config.qml)
            ChoiceRow {
                readonly property var spaces: [
                    { value: "none", label: "None", inner: 0, outer: 0 },
                    { value: "snug", label: "Snug", inner: 2, outer: 5 },
                    { value: "roomy", label: "Roomy", inner: 8, outer: 12 }
                ]
                readonly property string now: (spaces.find(o => o.inner === Config.options.hyprland.general.gapsIn
                    && o.outer === Config.options.hyprland.general.gapsOut) ?? { value: "own" }).value
                label: "Space around windows"
                options: spaces.concat(now === "own" ? [{ value: "own", label: "Your own" }] : [])
                current: now
                onPicked: value => {
                    const o = spaces.find(x => x.value === value);
                    if (!o) return;
                    Config.options.hyprland.general.gapsIn = o.inner;
                    Config.options.hyprland.general.gapsOut = o.outer;
                    HyprlandConfig.setMany({ "general:gaps_in": o.inner, "general:gaps_out": o.outer });
                }
            }
        }
        TonalGroup {
            title: "Look and motion"
            // Window controls style (tacit-frame): Headband (Tacit's original drag-and-drop bar, default),
            // Buttons (top-left close/hide/fill), or Off (unloads tacit-frame cleanly).
            ChoiceRow {
                id: lineRow
                readonly property string homeDir: FileUtils.trimFileProtocol(Directories.home)
                property string plugin: "/usr/lib/tacit/hyprland/tacit-frame.so"
                readonly property string offFlag: FileUtils.trimFileProtocol(`${Directories.state}/user/window-line-off`)
                readonly property string modeFile: FileUtils.trimFileProtocol(`${Directories.state}/user/window-controls-mode`)
                property bool installed: false
                property string mode: S.DS.windowControlsMode
                Connections {
                    target: S.DS
                    function onWindowControlsModeChanged() { lineRow.mode = S.DS.windowControlsMode; }
                }
                visible: installed
                glyph: "select_window"
                label: "Window controls"
                description: "Headband drag bar or corner buttons. Off also disables three-finger swipes."
                options: [
                    { value: "headband", label: "Headband" },
                    { value: "buttons", label: "Buttons" },
                    { value: "off", label: "Off" }
                ]
                current: lineRow.mode
                onPicked: value => {
                    lineRow.mode = value;
                    const gtkLayout = value === "buttons" ? "close,minimize,maximize:" : ":";
                    const syncGtk = 'for d in gtk-3.0 gtk-4.0; do f="${XDG_CONFIG_HOME:-$HOME/.config}/$d/settings.ini"; mkdir -p "$(dirname "$f")"; [ -f "$f" ] || ([ -f "/etc/xdg/$d/settings.ini" ] && cp "/etc/xdg/$d/settings.ini" "$f" || printf "[Settings]\\n" > "$f"); if grep -q "^gtk-decoration-layout=" "$f"; then sed -i "s|^gtk-decoration-layout=.*|gtk-decoration-layout=$5|" "$f"; else printf "\\ngtk-decoration-layout=%s\\n" "$5" >> "$f"; fi; done; command -v gsettings >/dev/null 2>&1 && gsettings set org.gnome.desktop.wm.preferences button-layout "$5" 2>/dev/null || true';
                    if (value === "off") {
                        Quickshell.execDetached(["sh", "-c",
                            'mkdir -p "$(dirname "$1")" && : > "$1"; hyprctl plugin unload "$2"; ' + syncGtk,
                            "sh", lineRow.offFlag, lineRow.plugin, lineRow.modeFile, value, gtkLayout]);
                    } else {
                        Quickshell.execDetached(["sh", "-c",
                            'mkdir -p "$(dirname "$3")" && printf "%s\\n" "$4" > "$3"; rm -f "$1"; hyprctl plugin list | grep -q "tacit-frame" || hyprctl plugin load "$2"; hyprctl tacitgrip style "$4"; ' + syncGtk,
                            "sh", lineRow.offFlag, lineRow.plugin, lineRow.modeFile, value, gtkLayout]);
                    }
                }
                Process {
                    running: true
                    command: ["sh", "-c",
                        'found=""; for p in "$1" "$2"; do if [ -e "$p" ]; then found="$p"; break; fi; done; if [ -z "$found" ] && hyprctl plugin list 2>/dev/null | grep -qi "tacit-frame"; then found="$1"; fi; if [ -n "$found" ]; then printf "%s\\n" "$found"; if [ -e "$3" ]; then echo off; elif [ -r "$4" ] && grep -qi "^buttons$" "$4"; then echo buttons; else echo headband; fi; fi',
                        "sh", "/usr/lib/tacit/hyprland/tacit-frame.so", `${lineRow.homeDir}/book4-edge/tacit-frame/tacit-frame.so`, lineRow.offFlag, lineRow.modeFile]
                    stdout: StdioCollector {
                        onStreamFinished: {
                            const lines = this.text.trim().split("\n").filter(Boolean);
                            if (lines.length >= 2) {
                                lineRow.plugin = lines[0];
                                lineRow.installed = true;
                                lineRow.mode = lines[1];
                            }
                        }
                    }
                }
            }
            SwitchRow {
                label: "Blur behind see-through windows"
                checked: Config.options.hyprland.decoration.blur.enabled
                onToggled: value => {
                    Config.options.hyprland.decoration.blur.enabled = value;
                    HyprlandConfig.set("decoration:blur:enabled", value ? 1 : 0);
                }
            }
            SwitchRow {
                label: "Dim windows behind"
                description: "Slightly darkens windows that aren't in focus"
                checked: Config.options.appearance.dimInactive
                onToggled: value => {
                    Config.options.appearance.dimInactive = value;
                    HyprlandConfig.setDimInactive(value);
                }
            }
            SwitchRow {
                label: "Animate windows"
                description: "Opening, closing, moving and switching workspaces"
                checked: Config.options.hyprland.animations.enable && !Config.options.appearance.reduceMotion
                onToggled: value => {
                    Config.options.hyprland.animations.enable = value;
                    Config.options.appearance.reduceMotion = !value;
                    HyprlandConfig.set("animations:enabled", value ? 1 : 0);
                    // the same switch as Reduce motion (Accessibility), so apps follow it too
                    Quickshell.execDetached(["gsettings", "set", "org.gnome.desktop.interface", "enable-animations", value ? "true" : "false"]);
                }
            }
        }
        TonalAdvanced {
            StepperRow {
                glyph: "width_normal"
                label: "Space between windows"
                value: Config.options.hyprland.general.gapsIn
                from: 0
                to: 40
                suffix: " px"
                onMoved: value => {
                    Config.options.hyprland.general.gapsIn = value;
                    HyprlandConfig.set("general:gaps_in", value);
                }
            }
            StepperRow {
                glyph: "fit_screen"
                label: "Space at the screen edge"
                value: Config.options.hyprland.general.gapsOut
                from: 0
                to: 60
                suffix: " px"
                onMoved: value => {
                    Config.options.hyprland.general.gapsOut = value;
                    HyprlandConfig.set("general:gaps_out", value);
                }
            }
            StepperRow {
                glyph: "rounded_corner"
                label: "Corner rounding"
                value: Config.options.hyprland.decoration.rounding
                from: 0
                to: 30
                suffix: " px"
                onMoved: value => {
                    Config.options.hyprland.decoration.rounding = value;
                    HyprlandConfig.set("decoration:rounding", value);
                }
            }
            StepperRow {
                glyph: "border_style"
                label: "Border"
                value: Config.options.hyprland.general.borderSize
                from: 0
                to: 10
                suffix: " px"
                onMoved: value => {
                    Config.options.hyprland.general.borderSize = value;
                    HyprlandConfig.set("general:border_size", value);
                }
            }
            StepperRow {
                glyph: "opacity"
                label: "Windows not in use"
                description: "How solid the windows you are not typing in are"
                value: Math.round(Config.options.hyprland.decoration.inactiveOpacity * 100)
                from: 50
                to: 100
                stepSize: 5
                suffix: "%"
                onMoved: value => {
                    Config.options.hyprland.decoration.inactiveOpacity = value / 100;
                    HyprlandConfig.set("decoration:inactive_opacity", value / 100);
                }
            }
            StepperRow {
                visible: Config.options.hyprland.decoration.blur.enabled
                glyph: "blur_medium"
                label: "Blur strength"
                value: Config.options.hyprland.decoration.blur.size
                from: 1
                to: 20
                onMoved: value => {
                    Config.options.hyprland.decoration.blur.size = value;
                    HyprlandConfig.set("decoration:blur:size", value);
                }
            }
        }
    }
}
