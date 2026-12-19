import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import Quickshell.Services.Pipewire
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.primitives
import qs.modules.tacit
import qs.modules.stratum as S
// factory-allow: legacy-widget-regression — modules/settings/* primitives are migrated to Stratum
import ".."

Item {
    id: soundPage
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

        // Bind all PipeWire nodes while the page is visible so HDMI/TV/USB sinks appear with full names immediately.
        PwObjectTracker {
            objects: root.visible ? Pipewire.nodes.values : []
        }

        // where sound plays now and how loud, before the lists: borderless summary row
        Summary {
            readonly property var now: Audio.sink ? root.soundName(Audio.sink) : ({ label: "No speakers or headphones connected", line: "Plug in audio or connect Bluetooth headphones" })
            glyph: !Audio.sink ? "volume_off" : (Audio.sink?.audio.muted ?? false) ? "volume_off" : "volume_up"
            eyebrow: Audio.sink ? "Playing through" : "Output"
            title: now.label
            subtitle: now.line
            live: !!Audio.sink && !(Audio.sink?.audio.muted ?? false)
            trailing: S.TButton {
                visible: !Audio.sink
                icon: "bluetooth"
                text: "Open Bluetooth"
                variant: "subtle"
                compact: true
                onClicked: root.showPage("bluetooth")
            }
            RowLayout {
                visible: !!Audio.sink
                Layout.fillWidth: true
                spacing: 10
                S.TButton {
                    icon: (Audio.sink?.audio.muted ?? false) ? "volume_off" : "volume_up"
                    variant: "word"
                    compact: true
                    tooltip: (Audio.sink?.audio.muted ?? false) ? "Unmute" : "Mute"
                    onClicked: if (Audio.sink) Audio.sink.audio.muted = !Audio.sink.audio.muted
                }
                Ruler {
                    id: volumeSlider
                    Layout.fillWidth: true
                    label: (Audio.sink?.audio.muted ?? false) ? "Muted" : `${Math.round(volumeSlider.value * 100)}%`
                    from: 0
                    to: Config.options.audio.protection.enable
                        ? Math.max(0.1, Math.min(1.5, Config.options.audio.protection.maxAllowed / 100))
                        : 1.0
                    enabled: !!Audio.sink
                    onMoved: {
                        if (Audio.sink && Audio.sink.audio.muted && volumeSlider.value > 0)
                            Audio.sink.audio.muted = false;
                        Audio.setVolume(volumeSlider.value);
                    }
                    Binding on value {
                        value: Audio.sink?.audio.volume ?? 0
                        when: !volumeSlider.pressed
                    }
                }
            }
        }

        Group {
            title: "Output"
            SettingRow {
                visible: Audio.outputDevices.length === 0
                clickable: false
                muted: false
                label: "No speakers or headphones found"
                description: "Plug in speakers, headphones, or a display with audio, or connect via Bluetooth"
            }
            Repeater {
                model: Audio.outputDevices
                SettingRow {
                    id: outRow
                    required property var modelData
                    readonly property bool inUse: modelData.name === (Audio.sink?.name ?? "")
                    glyph: /head|ear|bluez/i.test(`${modelData.name} ${modelData.description}`) ? "headphones"
                        : /hdmi|displayport|usb/i.test(`${modelData.name} ${modelData.description}`) ? "tv" : "laptop"
                    label: root.soundName(modelData).label
                    description: root.soundName(modelData).line
                    selected: inUse
                    onActivated: if (!inUse) Audio.setDefaultSink(modelData)
                    control: MaterialSymbol {
                        visible: outRow.inUse
                        text: "check"
                        iconSize: 18
                        color: Appearance.colors.colPrimary
                    }
                }
            }
        }
        // the microphone's level and mute, as the speakers' are above: a recording that comes out too loud is
        // turned down here, through the source like the mic key (Audio.toggleMicMute)
        Summary {
            visible: !!Audio.source
            readonly property var now: Audio.source ? root.soundName(Audio.source) : ({ label: "", line: "" })
            glyph: (Audio.source?.audio.muted ?? false) ? "mic_off" : "mic"
            eyebrow: "Listening through"
            title: now.label
            subtitle: now.line
            live: !(Audio.source?.audio.muted ?? false)
            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                S.TButton {
                    icon: (Audio.source?.audio.muted ?? false) ? "mic_off" : "mic"
                    variant: "word"
                    compact: true
                    tooltip: (Audio.source?.audio.muted ?? false) ? "Unmute microphone" : "Mute microphone"
                    onClicked: Audio.toggleMicMute()
                }
                Ruler {
                    id: micSlider
                    Layout.fillWidth: true
                    label: (Audio.source?.audio.muted ?? false) ? "Muted" : `${Math.round(micSlider.value * 100)}%`
                    from: 0
                    to: 1
                    enabled: !!Audio.source
                    onMoved: {
                        if (Audio.source) {
                            if (Audio.source.audio.muted && micSlider.value > 0)
                                Audio.source.audio.muted = false;
                            Audio.source.audio.volume = micSlider.value;
                        }
                    }
                    Binding on value {
                        value: Audio.source?.audio.volume ?? 0
                        when: !micSlider.pressed
                    }
                }
            }
        }
        Group {
            title: "Input"
            SettingRow {
                visible: Audio.inputDevices.length === 0
                clickable: false
                muted: false
                label: "No microphone found"
                description: "Plug in a headset or USB microphone, or connect via Bluetooth"
            }
            Repeater {
                model: Audio.inputDevices
                SettingRow {
                    id: inRow
                    required property var modelData
                    readonly property bool inUse: modelData.name === (Audio.source?.name ?? "")
                    glyph: /head|bluez/i.test(`${modelData.name} ${modelData.description}`) ? "headset_mic" : "mic"
                    label: root.soundName(modelData).label
                    description: root.soundName(modelData).line
                    selected: inUse
                    onActivated: if (!inUse) Audio.setDefaultSource(modelData)
                    control: MaterialSymbol {
                        visible: inRow.inUse
                        text: "check"
                        iconSize: 18
                        color: Appearance.colors.colPrimary
                    }
                }
            }
        }
        Group {
            title: "Protecting your ears"
            SwitchRow {
                label: "Stop sudden jumps in volume"
                description: "When a device changes or an app misbehaves"
                checked: Config.options.audio.protection.enable
                onToggled: value => Config.options.audio.protection.enable = value
            }
        }
        Group {
            title: "Sounds the desktop makes"
            SwitchRow {
                label: "Battery and charger sounds"
                checked: Config.options.sounds.battery
                onToggled: value => Config.options.sounds.battery = value
            }
            SwitchRow {
                label: "A timer finishing"
                checked: Config.options.sounds.pomodoro
                onToggled: value => Config.options.sounds.pomodoro = value
            }
        }
        Advanced {
            StepperRow {
                label: "Largest jump allowed at once"
                enabled: Config.options.audio.protection.enable
                value: Config.options.audio.protection.maxAllowedIncrease
                from: 1
                to: 50
                suffix: "%"
                onMoved: value => Config.options.audio.protection.maxAllowedIncrease = value
            }
            StepperRow {
                label: "Loudest allowed"
                enabled: Config.options.audio.protection.enable
                value: Config.options.audio.protection.maxAllowed
                from: 10
                to: 150
                stepSize: 5
                suffix: "%"
                onMoved: value => Config.options.audio.protection.maxAllowed = value
            }
        }
    }
}
