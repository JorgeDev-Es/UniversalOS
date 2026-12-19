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
    id: inputPage
    property var root
    property var pageScroll
    property var pageColumn
    property var faceCopy
    property alias viewing: inputCol.viewing
    implicitHeight: inputCol.implicitHeight

    ColumnLayout {
        id: inputCol
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 0
        // "shortcuts" opens the Shortcuts page in place of the groups, as the Notch page opens its sections
        property string viewing: ""
        onViewingChanged: root.revealPage()
        function takeAnchor(anchor) {
            if (anchor === "shortcuts") inputCol.viewing = "shortcuts";
            root.pageAnchor = "";
        }
        Component.onCompleted: inputCol.takeAnchor(root.pageAnchor)
        Connections {
            target: root
            function onAnchorAsked(anchor) { inputCol.takeAnchor(anchor); }
        }
        // The pointer runs on a custom curve (slow moves under 1:1, swipes faster), and libinput ignores the speed
        // setting under a custom curve, so a speed scales the curve itself: -1 halves it, +1 doubles it.
        function curve(speed) {
            const points = [];
            for (let i = 0; i <= 12; i++) {
                const v = i * 0.5;
                points.push(Number((v * (0.6 + 1.6 * Math.pow(v / 6, 1.2)) * Math.pow(2, speed)).toFixed(3)));
            }
            return `custom 0.5 ${points.join(" ")}`;
        }
        // a speed said as a word, by how it compares with the usual one (1)
        function speedWord(ratio) {
            return ratio < 0.6 ? "Slowest" : ratio < 0.9 ? "Slower" : ratio <= 1.12 ? "Normal" : ratio <= 1.6 ? "Faster" : "Fastest";
        }
        // Hyprland gives a speed to every pointer, or to one device by its name, not to touchpads as such: the
        // touchpads are the devices named so ("...-touchpad", Apple's "...-trackpad"). Every pointer is written
        // here as its own, mouse and touchpad alike, per Hyprland 0.57, which refuses a curve on
        // input:accel_profile but takes one per device - and so a mouse plugged in later has its class's
        // Settings (the hotplug layer in tacit/general.lua reads the resolutions the configurator keeps).
        property var pointers: []
        readonly property var touchpads: pointers.filter(p => p.touch).map(p => p.name)
        // the device list has been read once; until then the Touchpad group shows as it always did
        property bool devicesKnown: false
        // the layout the keyboard is running now: Setup's, from /etc/vconsole.conf, is not in the config
        property string liveLayout: ""
        // resampled while the page is open: a mouse plugged in after it is one of the
        // pointers, not the ones a setting already named
        Process {
            id: devicesProcess
            running: root.visible
            command: ["hyprctl", "devices", "-j"]
            stdout: StdioCollector {
                onStreamFinished: {
                    try {
                        const devices = JSON.parse(text);
                        const rawPointers = (devices.mice ?? []).map(m => ({
                            name: m.name,
                            touch: /touchpad|trackpad|synaptics|elan|alps|bcm5974|applespi|cirque|cypress|goodix/i.test(m.name)
                        }));
                        // Fallback for laptop touchpads that carry a bare HID/ACPI name (no "touchpad"/"trackpad" token):
                        // treat non-mouse internal pointers (or the sole pointer on a laptop) as touchpads so Touchpad
                        // speed and acceleration apply input.touchpad.profile instead of Mouse profile.
                        let pointers = rawPointers;
                        if (root.hasBattery && rawPointers.length > 0 && !rawPointers.some(p => p.touch)) {
                            const guessed = rawPointers.map(p => ({ name: p.name, touch: !/mouse|receiver|dongle|gaming/i.test(p.name) }));
                            if (guessed.some(p => p.touch))
                                pointers = guessed;
                            else if (rawPointers.length === 1)
                                pointers = [{ name: rawPointers[0].name, touch: true }];
                        }
                        // a replaced list is a changed one: only a real change reaches the rows
                        if (JSON.stringify(pointers) !== JSON.stringify(inputCol.pointers))
                            inputCol.pointers = pointers;
                        // the first read only: later the choice made here is ahead of what Hyprland reports
                        if (!inputCol.devicesKnown)
                            inputCol.liveLayout = (devices.keyboards.find(k => k.main) ?? devices.keyboards[0])?.layout ?? "";
                        inputCol.devicesKnown = true;
                    } catch (e) {}
                }
            }
        }
        Timer {
            interval: 5000
            running: root.visible
            repeat: true
            onTriggered: {
                devicesProcess.running = false;
                devicesProcess.running = true;
            }
        }
        function writeSpeeds() {
            const input = Config.options.hyprland.input;
            // input:sensitivity is the mouse's own; the compositor refuses a curve on the global
            // input:accel_profile (0.57), so every pointer is said as its device instead - the reset
            // takes the one the old generator left in a main.lua the GUI already owns the feel through
            const entries = {
                "input:sensitivity": input.sensitivity,
                "input:accel_profile": input.mouseProfile === "tacit" ? inputCol.curve(input.sensitivity) : input.mouseProfile
            };
            for (const pointer of inputCol.pointers) {
                const profile = pointer.touch ? input.touchpad.profile : input.mouseProfile;
                const speed = pointer.touch ? input.touchpad.speed : input.sensitivity;
                entries[`device:${pointer.name}:accel_profile`] = profile === "tacit" ? inputCol.curve(speed) : profile;
                // the curve carries the speed itself; flat and adaptive read the device's sensitivity, and a
                // curve can take an old one back
                entries[`device:${pointer.name}:sensitivity`] = profile === "tacit" ? "[[EMPTY]]" : speed;
            }
            HyprlandConfig.setMany(entries);
        }
        Group {
            visible: inputCol.viewing === ""
            title: "Keyboard"
            ChoiceRow {
                id: layoutRow
                label: "Layout"
                readonly property var codes: (inputCol.liveLayout || Config.options.hyprland.input.kbLayout || HyprlandXkb.layoutCodes.join(",") || "us").split(",")
                options: root.xkbLayouts
                current: root.typedLayout(layoutRow.codes)
                // with several layouts this replaces the one typed in and keeps the ones after it (root.pickLayout)
                onPicked: value => {
                    const wasNonLatin = layoutRow.codes.some(c => root.nonLatinLayouts.includes(c));
                    const v = root.pickLayout(layoutRow.codes, value);
                    const macOn = (Config.options.hyprland.input.keymapStyle ?? "standard") === "mac";
                    const entries = { "input:kb_layout": v.layout };
                    if (v.options) {
                        entries["input:kb_options"] = macOn ? `${v.options},altwin:swap_lalt_lwin` : v.options;
                    } else if (wasNonLatin || macOn) {
                        entries["input:kb_options"] = macOn ? "altwin:swap_lalt_lwin" : "[[EMPTY]]";
                    }
                    if (macOn) {
                        const macVar = typeof root.macVariantFor === "function" ? root.macVariantFor(v.layout) : "";
                        entries["input:kb_variant"] = macVar.length > 0 ? macVar : "[[EMPTY]]";
                    }
                    Config.options.hyprland.input.kbLayout = v.layout;
                    inputCol.liveLayout = v.layout;
                    HyprlandConfig.setMany(entries);
                }
            }
            ChoiceRow {
                id: keymapStyleRow
                label: "Keyboard style"
                description: (Config.options.hyprland.input.keymapStyle ?? "standard") === "mac"
                    ? "Swaps Left Alt and Super (Command) and applies Mac symbol keys where available"
                    : "Standard Windows and Linux modifier and symbol keys"
                options: [
                    { value: "standard", label: "Standard (Windows / Linux)" },
                    { value: "mac", label: "Mac" }
                ]
                current: Config.options.hyprland.input.keymapStyle ?? "standard"
                onPicked: value => {
                    Config.options.hyprland.input.keymapStyle = value;
                    const codes = layoutRow.codes;
                    const isNonLatin = codes.some(c => root.nonLatinLayouts.includes(c));
                    const opts = [];
                    if (isNonLatin) opts.push("grp:alt_shift_toggle");
                    if (value === "mac") opts.push("altwin:swap_lalt_lwin");
                    const macVar = value === "mac" && typeof root.macVariantFor === "function"
                        ? root.macVariantFor(codes.join(",")) : "";
                    HyprlandConfig.setMany({
                        "input:kb_options": opts.length > 0 ? opts.join(",") : "[[EMPTY]]",
                        "input:kb_variant": macVar.length > 0 ? macVar : "[[EMPTY]]"
                    });
                }
            }
            OpenRow {
                label: "Shortcuts"
                value: Object.keys(Shortcuts.changed).length + Shortcuts.apps.length > 0 ? "Some are yours" : ""
                description: "What each key combination does, and your own"
                onActivated: inputCol.viewing = "shortcuts"
            }
            // delay and rate together; Normally is Tacit's own 250 ms / 35 a second
            ChoiceRow {
                readonly property var speeds: [
                    { value: "slow", label: "Slowly", delay: 500, rate: 20 },
                    { value: "normal", label: "Normally", delay: 250, rate: 35 },
                    { value: "quick", label: "Quickly", delay: 180, rate: 50 }
                ]
                readonly property string now: (speeds.find(o => o.delay === Config.options.hyprland.input.repeatDelay
                    && o.rate === Config.options.hyprland.input.repeatRate) ?? { value: "own" }).value
                label: "Held keys repeat"
                options: speeds.concat(now === "own" ? [{ value: "own", label: "Your own" }] : [])
                current: now
                onPicked: value => {
                    const o = speeds.find(x => x.value === value);
                    if (!o) return;
                    Config.options.hyprland.input.repeatDelay = o.delay;
                    Config.options.hyprland.input.repeatRate = o.rate;
                    HyprlandConfig.setMany({ "input:repeat_delay": o.delay, "input:repeat_rate": o.rate });
                }
            }
            SwitchRow {
                label: "Num Lock on at start"
                checked: Config.options.hyprland.input.numlock
                onToggled: value => {
                    Config.options.hyprland.input.numlock = value;
                    HyprlandConfig.set("input:numlock_by_default", value ? 1 : 0);
                }
            }
        }
        Group {
            // none on a desktop with a mouse. The name is how a touchpad is told (touchpad, trackpad), and some
            // are named otherwise, so a laptop keeps the group whatever the names say.
            visible: inputCol.viewing === "" && (!inputCol.devicesKnown || inputCol.touchpads.length > 0 || root.hasBattery)
            title: "Touchpad"
            SwitchRow {
                label: "Tap to click"
                checked: Config.options.hyprland.input.touchpad.tapToClick
                onToggled: value => {
                    Config.options.hyprland.input.touchpad.tapToClick = value;
                    HyprlandConfig.set("input:touchpad:tap_to_click", value ? 1 : 0);
                }
            }
            ChoiceRow {
                label: "Scrolling"
                description: Config.options.hyprland.input.touchpad.naturalScroll ? "Natural: the page follows your fingers" : "Traditional: the page moves against your fingers"
                options: [{ value: true, label: "Natural" }, { value: false, label: "Traditional" }]
                current: Config.options.hyprland.input.touchpad.naturalScroll
                onPicked: value => {
                    Config.options.hyprland.input.touchpad.naturalScroll = value;
                    HyprlandConfig.set("input:touchpad:natural_scroll", value ? 1 : 0);
                }
            }
            SettingRow {
                visible: inputCol.touchpads.length > 0
                clickable: false
                label: "Pointer speed"
                // written once settled (released, or the keys at rest): every write reloads Hyprland
                stacked: false
                control: Ruler {
                    fill: false
                    id: touchpadSpeedSlider
                    implicitWidth: 240
                    label: inputCol.speedWord(Math.pow(2, touchpadSpeedSlider.value))
                    from: -1
                    to: 1
                    onSettled: {
                        Config.options.hyprland.input.touchpad.speed = Math.round(touchpadSpeedSlider.value * 20) / 20;
                        inputCol.writeSpeeds();
                    }
                    Binding on value {
                        value: Config.options.hyprland.input.touchpad.speed
                        when: !touchpadSpeedSlider.pressed
                    }
                }
            }
            SettingRow {
                clickable: false
                label: "Scroll speed"
                stacked: false
                control: Ruler {
                    fill: false
                    id: scrollSlider
                    implicitWidth: 240
                    label: inputCol.speedWord(scrollSlider.value / 0.7)   // 0.7: Tacit's usual scroll
                    from: 0.1
                    to: 3
                    stepSize: 0.1
                    onSettled: {
                        const v = Math.round(scrollSlider.value * 10) / 10;
                        Config.options.hyprland.input.touchpad.scrollFactor = v;
                        HyprlandConfig.set("input:touchpad:scroll_factor", v);
                    }
                    Binding on value {
                        value: Config.options.hyprland.input.touchpad.scrollFactor
                        when: !scrollSlider.pressed
                    }
                }
            }
            SwitchRow {
                label: "Two fingers click to right-click"
                checked: Config.options.hyprland.input.touchpad.clickfingerBehavior
                onToggled: value => {
                    Config.options.hyprland.input.touchpad.clickfingerBehavior = value;
                    HyprlandConfig.set("input:touchpad:clickfinger_behavior", value ? 1 : 0);
                }
            }
            SwitchRow {
                label: "Ignore the touchpad while typing"
                checked: Config.options.hyprland.input.touchpad.disableWhileTyping
                onToggled: value => {
                    Config.options.hyprland.input.touchpad.disableWhileTyping = value;
                    HyprlandConfig.set("input:touchpad:disable_while_typing", value ? 1 : 0);
                }
            }
            // the profile: Tacit's curve (slow moves land precisely, quick moves travel far), flat sends
            // each movement 1:1, adaptive is libinput's usual acceleration
            ChoiceRow {
                label: "Pointer acceleration"
                description: Config.options.hyprland.input.touchpad.profile === "flat" ? "Moves 1:1 with your finger speed"
                    : Config.options.hyprland.input.touchpad.profile === "adaptive" ? "Standard system pointer acceleration"
                    : "Slow moves land precisely; quick swipes travel further"
                options: [
                    { value: "tacit", label: "Tacit curve" },
                    { value: "flat", label: "Flat" },
                    { value: "adaptive", label: "Adaptive" }
                ]
                current: Config.options.hyprland.input.touchpad.profile
                onPicked: value => {
                    Config.options.hyprland.input.touchpad.profile = value;
                    inputCol.writeSpeeds();
                }
            }
        }
        Group {
            visible: inputCol.viewing === ""
            title: "Mouse"
            ChoiceRow {
                label: "Acceleration"
                options: [
                    { value: "tacit", label: "Tacit curve" },
                    { value: "flat", label: "Flat" },
                    { value: "adaptive", label: "Adaptive" }
                ]
                current: Config.options.hyprland.input.mouseProfile
                onPicked: value => {
                    Config.options.hyprland.input.mouseProfile = value;
                    inputCol.writeSpeeds();
                }
            }
            SettingRow {
                clickable: false
                label: "Speed"
                // written once settled (released, or the keys at rest): every write reloads Hyprland
                stacked: true
                control: Ruler {
                    fill: true
                    id: speedSlider
                    implicitWidth: 260
                    label: inputCol.speedWord(Math.pow(2, speedSlider.value))   // the curve is scaled by 2^value
                    from: -1
                    to: 1
                    onSettled: {
                        Config.options.hyprland.input.sensitivity = Math.round(speedSlider.value * 20) / 20;
                        inputCol.writeSpeeds();
                    }
                    Binding on value {
                        value: Config.options.hyprland.input.sensitivity
                        when: !speedSlider.pressed
                    }
                }
            }
            // the mouse scrolls like the touchpad does: the same choices, said globally, where the
            // touchpad's own touchpad-scoped keys keep winning for it
            ChoiceRow {
                label: "Scrolling"
                description: Config.options.hyprland.input.naturalScroll ? "Natural: the page follows your fingers" : "Traditional: the page moves against your fingers"
                options: [{ value: true, label: "Natural" }, { value: false, label: "Traditional" }]
                current: Config.options.hyprland.input.naturalScroll
                onPicked: value => {
                    Config.options.hyprland.input.naturalScroll = value;
                    HyprlandConfig.set("input:natural_scroll", value ? 1 : 0);
                }
            }
            SettingRow {
                clickable: false
                label: "Scroll speed"
                stacked: false
                control: Ruler {
                    fill: false
                    id: mouseScrollSlider
                    implicitWidth: 240
                    label: inputCol.speedWord(mouseScrollSlider.value)   // the pointer's usual scroll is 1
                    from: 0.1
                    to: 3
                    stepSize: 0.1
                    onSettled: {
                        const v = Math.round(mouseScrollSlider.value * 10) / 10;
                        Config.options.hyprland.input.scrollFactor = v;
                        HyprlandConfig.set("input:scroll_factor", v);
                    }
                    Binding on value {
                        value: Config.options.hyprland.input.scrollFactor
                        when: !mouseScrollSlider.pressed
                    }
                }
            }
            // Hyprland's follow_mouse 0-3, each said by what it does (3 was "Only on click", the
            // opposite of what it is: a click does not move the typing)
            ChoiceRow {
                label: "Focus follows the pointer"
                description: ({
                    0: "Click a window to type in it",
                    1: "Moving the pointer onto a window lets you type in it",
                    2: "Scrolling reaches the window under the pointer; click to type in it",
                    3: "Clicking a window does not move your typing to it"
                })[Config.options.hyprland.input.followMouse] ?? ""
                options: [
                    { value: 0, label: "Off" },
                    { value: 1, label: "Always" },
                    { value: 2, label: "For scrolling only" },
                    { value: 3, label: "Keyboard stays put" }
                ]
                current: Config.options.hyprland.input.followMouse
                onPicked: value => {
                    Config.options.hyprland.input.followMouse = value;
                    HyprlandConfig.set("input:follow_mouse", value);
                }
            }
        }

        // Flow reads words.txt at the start of every dictation, so an edit counts from the next.
        Group {
            visible: inputCol.viewing === "" && root.flowInstalled
            title: "Dictation"
            note: "Words Flow always spells exactly as written here: names, products, places."
            ChoiceRow {
                glyph: "mic"
                label: "Dictation key"
                options: root.flowKeyOptions
                current: root.flowKey
                onPicked: value => root.setFlowKey(value)
            }
            Repeater {
                model: root.flowWords
                SettingRow {
                    required property var modelData
                    required property int index
                    clickable: false
                    label: modelData
                    control: RowMenu {
                        items: [{ label: "Remove", run: () => root.setFlowWords(root.flowWords.filter((w, i) => i !== index)) }]
                    }
                }
            }
            SettingRow {
                id: wordRow
                property string said: ""
                clickable: false
                glyph: "add"
                label: "Add a word"
                description: wordRow.said
                control: RowLayout {
                    spacing: 6
                    LineField {
                        id: newWord
                        placeholder: "Word or name"
                        onAccepted: addWord.pressed()
                        onTextChanged: wordRow.said = ""
                    }
                    TextButton {
                        id: addWord
                        label: "Add"
                        // a refused word stays in the box, with the reason under the label
                        onPressed: {
                            const w = newWord.text.trim();
                            if (w.length === 0)
                                return;
                            if (w.startsWith("#")) {
                                wordRow.said = "A word can't start with #";
                                return;
                            }
                            if (root.flowWords.includes(w)) {
                                wordRow.said = "Already in the list";
                                return;
                            }
                            root.setFlowWords([...root.flowWords, w]);
                            newWord.text = "";
                        }
                    }
                }
            }
        }
        Advanced {
            visible: inputCol.viewing === ""
            StepperRow {
                label: "Wait before a held key repeats"
                value: Config.options.hyprland.input.repeatDelay
                from: 100
                to: 1000
                stepSize: 50
                suffix: " ms"
                onMoved: value => {
                    Config.options.hyprland.input.repeatDelay = value;
                    HyprlandConfig.set("input:repeat_delay", value);
                }
            }
            StepperRow {
                label: "Repeats per second"
                value: Config.options.hyprland.input.repeatRate
                from: 10
                to: 100
                stepSize: 5
                onMoved: value => {
                    Config.options.hyprland.input.repeatRate = value;
                    HyprlandConfig.set("input:repeat_rate", value);
                }
            }
        }
        BackLine {
            visible: inputCol.viewing !== ""
            text: "Keyboard & touchpad"
            onClicked: inputCol.viewing = ""
        }
        Loader {
            Layout.fillWidth: true
            active: inputCol.viewing === "shortcuts"
            visible: active
            sourceComponent: ShortcutsPage {}
        }
    }
}
