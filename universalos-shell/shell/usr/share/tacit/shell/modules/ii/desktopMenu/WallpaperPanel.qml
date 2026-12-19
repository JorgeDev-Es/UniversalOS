import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.stratum as S

// Wallpaper & style, beside the desktop menu: the nine colour schemes and the change effect.
Item {
    id: root
    implicitHeight: col.implicitHeight + 28

    readonly property var schemes: [
        { "value": "auto", "name": "Auto", "icon": "tune" },
        { "value": "scheme-content", "name": "Content", "icon": "image" },
        { "value": "scheme-expressive", "name": "Expressive", "icon": "palette" },
        { "value": "scheme-fidelity", "name": "Fidelity", "icon": "equal" },
        { "value": "scheme-fruit-salad", "name": "Fruit Salad", "icon": "nutrition" },
        { "value": "scheme-monochrome", "name": "Monochrome", "icon": "invert_colors" },
        { "value": "scheme-neutral", "name": "Neutral", "icon": "tonality" },
        { "value": "scheme-rainbow", "name": "Rainbow", "icon": "gradient" },
        { "value": "scheme-tonal-spot", "name": "Tonal Spot", "icon": "lens" }
    ]
    readonly property var effects: [
        { "value": "", "name": "None", "icon": "block" },
        { "value": "magic", "name": "Magic", "icon": "blur_on" },
        { "value": "stripes", "name": "Stripes", "icon": "texture_minus" },
        { "value": "random", "name": "Random", "icon": "shuffle" }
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

        S.TText {
            text: Translation.tr("Colour scheme")
            role: "meta"
            size: 13
            wght: 520
            ink: "meta"
        }
        GridLayout {
            Layout.fillWidth: true
            columns: 3
            rowSpacing: 4
            columnSpacing: 4
            Repeater {
                model: root.schemes
                MenuTile {
                    required property var modelData
                    glyph: modelData.icon
                    label: Translation.tr(modelData.name)
                    on: Config.options.appearance.palette.type === modelData.value
                    onClicked: {
                        Config.options.appearance.palette.type = modelData.value;
                        // The script reads the type back with jq, and Config's write to
                        // config.json is debounced, so it would read the previous scheme.
                        // --type wins on the command line.
                        Quickshell.execDetached([Directories.wallpaperSwitchScriptPath, "--noswitch", "--type", modelData.value]);
                    }
                }
            }
        }
        MenuHairline {}
        S.TText {
            text: Translation.tr("When the picture changes")
            role: "meta"
            size: 13
            wght: 520
            ink: "meta"
        }
        GridLayout {
            Layout.fillWidth: true
            columns: 4
            rowSpacing: 4
            columnSpacing: 4
            Repeater {
                model: root.effects
                MenuTile {
                    required property var modelData
                    glyph: modelData.icon
                    label: Translation.tr(modelData.name)
                    on: Config.options.background.wallpaperAnimation === modelData.value
                    onClicked: Config.options.background.wallpaperAnimation = modelData.value
                }
            }
        }
    }
}
