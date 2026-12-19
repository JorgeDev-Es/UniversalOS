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
    id: accessPage
    property var root
    property var pageScroll
    property var pageColumn
    property var faceCopy
    implicitHeight: acc.implicitHeight

    ColumnLayout {
        id: acc
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 0
        property int cursorSize: 24
        Process {
            running: true
            command: ["gsettings", "get", "org.gnome.desktop.interface", "cursor-size"]
            stdout: SplitParser { onRead: data => acc.cursorSize = parseInt(data.replace(/^int32 /, "")) || 24 }
        }

        Group {
            title: "Text"
            note: "Adjusts text size across Tacit and your apps without changing screen scale."
            ChoiceRow {
                glyph: "format_size"
                label: "Text size"
                options: root.textSizeOptions
                current: root.nearestTextScale()
                onPicked: value => root.setTextScale(value)
            }
        }
        Group {
            title: "Motion"
            SwitchRow {
                glyph: "motion_mode"
                label: "Reduce motion"
                description: "Stops animations across windows, apps, and Tacit surfaces."
                checked: Config.options.appearance.reduceMotion || !Config.options.hyprland.animations.enable
                onToggled: value => {
                    Config.options.appearance.reduceMotion = value;
                    Config.options.hyprland.animations.enable = !value;
                    HyprlandConfig.set("animations:enabled", value ? 0 : 1);
                    Quickshell.execDetached(["gsettings", "set", "org.gnome.desktop.interface", "enable-animations", value ? "false" : "true"]);
                }
            }
        }
        Group {
            title: "Pointer"
            // Hyprland takes the size from XCURSOR_SIZE at login and from setcursor while
            // running; apps take it from gsettings. All three are set.
            ChoiceRow {
                glyph: "arrow_selector_tool"
                label: "Cursor size"
                options: [{ value: 24, label: "Default" }, { value: 32, label: "Larger" }, { value: 48, label: "Largest" }]
                current: acc.cursorSize
                onPicked: value => {
                    acc.cursorSize = value;
                    const lines = value === 24 ? [] : [`hl.env("XCURSOR_SIZE", "${value}")`, `hl.env("HYPRCURSOR_SIZE", "${value}")`];
                    Quickshell.execDetached(["bash", "-c",
                        'theme=$(gsettings get org.gnome.desktop.interface cursor-theme | tr -d "\x27"); hyprctl setcursor "$theme" "$1" >/dev/null; gsettings set org.gnome.desktop.interface cursor-size "$1"; shift; python3 "$@"',
                        "_", String(value), `${Directories.scriptPath}/settings/managed_block.py`, FileUtils.trimFileProtocol(`${Directories.config}/hypr/custom/variables.lua`), "cursor"].concat(lines));
                }
            }
        }
    }
}
