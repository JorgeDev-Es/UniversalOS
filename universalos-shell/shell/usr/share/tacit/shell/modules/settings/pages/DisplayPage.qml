import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import Quickshell.Hyprland
import Quickshell.Services.UPower
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.primitives
import qs.modules.tacit
import qs.modules.stratum as S
// factory-allow: legacy-widget-regression — modules/settings/* primitives are migrated to Stratum
import ".."

Item {
    id: displayPage
    property var root
    property var pageScroll
    property var pageColumn
    property var faceCopy
    implicitHeight: dp.implicitHeight

    ColumnLayout {
        id: dp
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 0

        // Brightness and night light are the shell's: the level is left where this page watches
        // it as the keys and the control panel change it, and the night light is asked over
        // IPC, so the slider holds one value with the keys and there is one night-light schedule.
        property real brightness: root.cachedBrightness
        property real wantBrightness: -1
        // the shell answered -1: no screen it found can be driven (no backlight, no DDC answer), so no slider
        property bool cantDim: root.cachedCantDim
        property bool brightnessProbed: root.cachedBrightness >= 0 || root.cachedCantDim
        property bool nightOn: false
        // hyprctl monitors: name, description, width, height, refreshRate, x, y, scale, transform
        property var screens: root.cachedScreens
        property bool screensProbed: root.cachedScreens.length > 0
        // monitors.lua is also nwg-displays' file: written only when absent or ours
        property bool monitorsFileOurs: root.cachedMonitorsFileOurs
        property bool monitorsWriteFailed: false

        function setNight(on) {
            dp.nightOn = on;
            root.callShell(["nightLight", "set", on ? "true" : "false"], () => dp.nightOn = !on);
            nightCheck.restart();
        }
        function scaleOptions(m) {
            const base = [1, 1.25, 1.5, 1.75, 2];
            const cur = Number(m?.scale ?? 1);
            const hasCur = base.some(s => Math.abs(s - cur) < 0.005);
            const all = hasCur ? base : [...base, cur].sort((a, b) => a - b);
            const hiDpi = Math.max(m?.width ?? 0, m?.height ?? 0) >= 2560;
            return all.map(s => ({
                value: s,
                label: (hiDpi && Math.abs(s - 2) < 0.005) ? "200% · Extra sharp" : `${Math.round(s * 100)}%`
            }));
        }
        // A monitor's line is for the monitor, not the port: "desc:" and what Hyprland calls it (make, model,
        // serial), so one plugged into another dock port keeps its scale and place, and the next one on that port
        // does not take them. Hyprland matches the start of a description: one that is not the only screen it
        // starts (two alike with no serial), or that has none, goes by its connector as before. So does the
        // laptop's own panel, which never changes port, and whose lines general.lua's lid adds to by connector.
        function outputOf(m) {
            const d = m.description ?? "";
            return /^(eDP|LVDS|DSI)-/.test(m.name) || d.length === 0 || /["\\]/.test(d)
                || dp.screens.filter(o => (o.description ?? "").startsWith(d)).length > 1 ? m.name : `desc:${d}`;
        }
        // Every screen keeps its present mode, position, scale, rotation and mirroring; only what
        // was asked for on the one screen changes.
        function monitorLine(m, o) {
            const mode = o.mode ?? `${m.width}x${m.height}@${m.refreshRate.toFixed(3)}`;
            const position = o.position ?? `${m.x}x${m.y}`;
            const mirrorName = o.mirror !== undefined ? o.mirror : (m.mirrorOf && m.mirrorOf !== "none" ? m.mirrorOf : "");
            const source = dp.screens.find(x => x.name === mirrorName);
            const mirror = source ? dp.outputOf(source) : mirrorName;
            return `hl.monitor({ output = "${dp.outputOf(m)}", mode = "${mode}", position = "${position}", scale = ${o.scale ?? m.scale}${m.transform ? `, transform = ${m.transform}` : ""}${mirror ? `, mirror = "${mirror}"` : ""} })`;
        }
        // Positions are in logical pixels, so a new scale or mode on one screen moves the screens
        // that sat beyond its far edge by the change in its logical size (accounting for 90°/270° transforms).
        function shiftedPosition(m, name, change) {
            const c = dp.screens.find(x => x.name === name);
            if (!c || (change.scale === undefined && change.mode === undefined))
                return undefined;
            const md = change.mode ? change.mode.match(/^(\d+)x(\d+)@/) : null;
            const sc = change.scale ?? c.scale;
            const rot = [1, 3, 5, 7].includes(c.transform ?? 0);
            const oldW = Math.round((rot ? c.height : c.width) / c.scale);
            const oldH = Math.round((rot ? c.width : c.height) / c.scale);
            const rawNewW = md ? +md[1] : c.width;
            const rawNewH = md ? +md[2] : c.height;
            const newW = Math.round((rot ? rawNewH : rawNewW) / sc);
            const newH = Math.round((rot ? rawNewW : rawNewH) / sc);
            const dw = newW - oldW;
            const dh = newH - oldH;
            const x = m.x >= c.x + oldW ? m.x + dw : m.x;
            const y = m.y >= c.y + oldH ? m.y + dh : m.y;
            return `${x}x${y}`;
        }
        // A change picked while the last one is still being written (hyprctl reload can take a second) waits for it
        // and for the screens read after it, and is built on them: running = true on a running Process does
        // nothing, so it was dropped without a word.
        property bool settling: false
        property var waitingChanges: []
        function setMonitor(name, change) {
            if (dp.settling) {
                dp.waitingChanges = dp.waitingChanges.concat([{ name, change }]);
                return;
            }
            const lines = ["-- Written by Tacit Settings (Display & power). Delete it to go back to hyprland/general.lua."]
                .concat(dp.screens.map(m => dp.monitorLine(m, m.name === name ? change : { position: dp.shiftedPosition(m, name, change) })));
            // the file as it is now is put by for the Keep bar, unless an earlier change is still waiting on it
            // the lines of screens that are not plugged in now stay as they were, for when they are back; a line for
            // one that is, by its connector or its description, gives way to the new one (the last line that fits wins)
            const drop = dp.screens.map(m => `${m.name}\ndesc:${m.description ?? ""}`).join("\n");
            writeMonitors.command = ["bash", "-c", 'mode=$1; drop=$2; shift 2; f="${XDG_CONFIG_HOME:-$HOME/.config}/hypr/monitors.lua"; ' + root.displayBackupBase
                + 'if [ "$mode" = fresh ]; then rm -f "$b.previous" "$b.absent"; if [ -e "$f" ]; then cp -f "$f" "$b.previous"; else : > "$b.absent"; fi; fi; '
                + 'new=$(printf "%s\\n" "$@"); keep=$(grep -sE "^hl\\.monitor\\(" "$f" | while IFS= read -r l; do o=${l#*output = \\"}; o=${o%%\\"*}; printf "%s\\n" "$drop" | grep -qxF -- "$o" || printf "%s\\n" "$l"; done); mkdir -p "$(dirname "$f")" && { printf "%s\\n" "$new"; [ -z "$keep" ] || printf "%s\\n" "$keep"; } > "$f" && hyprctl reload >/dev/null', "_", root.displayKeepLeft > 0 ? "again" : "fresh", drop].concat(lines);
            dp.settling = true;
            writeMonitors.running = true;
        }

        Component.onCompleted: {
            readBrightness.running = true;
            readNight.running = true;
            readScreens.running = true;
            readMonitorsFile.running = true;
        }
        // Brightness keys and the night light are the shell's; read again when the window comes forward.
        Connections {
            target: root
            function onActiveChanged() {
                if (!root.active)
                    return;
                if (!brightnessSlider.pressed && !brightnessWrite.running)
                    readBrightness.running = true;
                readNight.running = true;
                if (!writeMonitors.running)
                    readScreens.running = true;
            }
        }
        // a screen plugged in or out while the page is open (Hyprland says so; no polling), and a reload, which is
        // how Go back and the Keep bar running out put the old file back (Hyprland applies the monitor lines
        // before it says configreloaded), so the next change is not built on the screens as refused; not while a
        // write is landing
        Connections {
            target: Hyprland
            function onRawEvent(event) {
                if (["monitoradded", "monitorremoved", "configreloaded"].includes(event.name) && !writeMonitors.running) {
                    readScreens.running = true;
                    readMonitorsFile.running = true;
                    if (event.name === "monitoradded" || event.name === "monitorremoved")
                        brightnessReprobe.restart();
                }
            }
        }
        Timer {
            id: brightnessReprobe
            interval: 2500
            onTriggered: readBrightness.running = true
        }
        property bool retriedBrightness: false
        Timer {
            id: brightnessWrite
            interval: 120
            // unanswered, the knob goes back to the shell's own level (the file below)
            onTriggered: root.callShell(["brightness", "set", String(dp.wantBrightness)], () => brightnessLevelFile.reload())
        }
        Timer {
            id: nightCheck
            interval: 1100
            onTriggered: readNight.running = true
        }
        // The shell's level as it changes - a brightness key, the control panel, this slider once
        // the write landed - so the knob follows while the page is open and does not fall back to
        // the level read before a drag.
        FileView {
            id: brightnessLevelFile
            path: Directories.brightnessLevelPath
            blockLoading: false
            watchChanges: true
            printErrors: false
            onFileChanged: reload()
            onLoaded: {
                const v = parseFloat(text());
                if (!isNaN(v) && v >= 0) {
                    dp.brightness = v;
                    dp.cantDim = false;
                    root.cachedBrightness = v;
                    root.cachedCantDim = false;
                    dp.brightnessProbed = true;
                }
            }
        }
        Process {
            id: readBrightness
            command: ["qs", "-p", Directories.shellFile, "ipc", "call", "brightness", "get"]
            stdout: SplitParser {
                onRead: data => {
                    const v = parseFloat(data);
                    if (!isNaN(v)) {
                        dp.brightness = v;
                        dp.cantDim = v < 0;
                        if (typeof root !== "undefined" && root) {
                            root.cachedBrightness = v;
                            root.cachedCantDim = v < 0;
                        }
                    }
                }
            }
            onExited: {
                dp.brightnessProbed = true;
                if (dp.brightness < 0 && !dp.retriedBrightness) {
                    dp.retriedBrightness = true;
                    brightnessReprobe.restart();
                }
            }
        }
        Process {
            id: readNight
            command: ["qs", "-p", Directories.shellFile, "ipc", "call", "nightLight", "active"]
            stdout: SplitParser { onRead: data => dp.nightOn = data.trim() === "true" }
        }
        Process {
            id: readScreens
            command: ["hyprctl", "monitors", "-j"]
            stdout: StdioCollector {
                onStreamFinished: {
                    try {
                        // mirrorOf names the source by its id in Hyprland's JSON; the rest of the page
                        // and monitors.lua go by name
                        const list = JSON.parse(text);
                        const nameOf = id => list.find(o => String(o.id) === String(id))?.name ?? id;
                        const next = list.map(m => ({ name: m.name, description: m.description, width: m.width, height: m.height, refreshRate: m.refreshRate, x: m.x, y: m.y, scale: m.scale, transform: m.transform ?? 0, modes: m.availableModes ?? [], mirrorOf: nameOf(m.mirrorOf ?? "none") }));
                        // the rows are rebuilt when the list is replaced, so only a change replaces it
                        if (JSON.stringify(next) !== JSON.stringify(dp.screens))
                            dp.screens = next;
                        root.cachedScreens = next;
                    } catch (e) {}
                    dp.screensProbed = true;
                    // the read after a write: the next change that waited for it
                    if (dp.settling && !writeMonitors.running) {
                        dp.settling = false;
                        const waited = dp.waitingChanges[0];
                        dp.waitingChanges = dp.waitingChanges.slice(1);
                        if (waited)
                            dp.setMonitor(waited.name, waited.change);
                    }
                }
            }
            onExited: dp.screensProbed = true
        }
        Process {
            id: readMonitorsFile
            command: ["bash", "-c", 'f="${XDG_CONFIG_HOME:-$HOME/.config}/hypr/monitors.lua"; [ -s "$f" ] && head -1 "$f" || echo absent']
            stdout: SplitParser {
                onRead: data => {
                    const ours = data === "absent" || data.startsWith("-- Written by Tacit Settings");
                    dp.monitorsFileOurs = ours;
                    root.cachedMonitorsFileOurs = ours;
                }
            }
        }
        Process {
            id: writeMonitors
            onExited: exitCode => {
                dp.monitorsWriteFailed = exitCode !== 0;
                if (exitCode === 0)
                    root.displayKeepLeft = 15;
                readScreens.running = true;
                readMonitorsFile.running = true;
            }
        }

        // the shell's battery times, asked as often as its Battery measures (root.shellBattery)
        Timer {
            interval: 20000
            repeat: true
            running: root.visible && root.hasBattery
            triggeredOnStart: true
            onTriggered: root.askBattery()
        }
        Summary {
            visible: root.hasBattery
            readonly property var b: root.batteryDevice
            readonly property int pct: Math.round((b?.percentage ?? 0) * 100)
            readonly property var times: root.shellBattery === undefined ? ({ timeToEmpty: 0, timeToFull: 0 })
                : root.shellBattery ?? { timeToEmpty: b?.timeToEmpty ?? 0, timeToFull: b?.timeToFull ?? 0 }
            // plugged in while the pack drains (a capped charger) is not charging, as the notch says
            readonly property bool charging: b?.state === UPowerDeviceState.Charging && !times.drainingOnAc
            title: "Battery"
            metric: `${pct}%`
            // The times are the shell's Battery's, from the pack's own energy over the last minutes, as the notch
            // shows them: UPower's swung between 3, 4 and 9 h. One shows once there are four minutes of it. A
            // trickle charge gives a day or more; past 12 h it is "slowly".
            subtitle: [times.drainingOnAc ? "Plugged in, not charging"
                    : charging ? (times.timeToFull > 43200 ? "Charging slowly"
                        : times.timeToFull > 0 ? `Charging · full in ${root.batteryTime(times.timeToFull)}` : "Charging")
                    : !UPower.onBattery ? "Plugged in"
                    : (times.timeToEmpty > 0 ? `${root.batteryTime(times.timeToEmpty)} left` : "On battery"),
                (b?.healthSupported ?? false) ? `health ${Math.round(b.healthPercentage)}%` : ""].filter(x => x.length > 0).join(" · ")
            live: charging
        }

        // the power mode for the charger and for the battery, as Windows has it (services/PowerMode.qml); the one in
        // use now says so. It asked power-profiles-daemon before, which Tacit does not install: it did nothing.
        Group {
            title: root.hasBattery ? "Power and battery" : "Power"
            visible: root.hasBattery || PowerMode.available
            ChoiceRow {
                visible: PowerMode.available
                label: root.hasBattery ? "On the charger" : "Power mode"
                description: PowerMode.refused ? "Only an administrator can change this" : (root.hasBattery && PowerMode.charging ? "In use now. " : "") + PowerMode.say(PowerMode.onCharger)
                options: PowerMode.modes
                current: PowerMode.onCharger
                onPicked: value => PowerMode.set("charger", value)
            }
            ChoiceRow {
                visible: PowerMode.available && root.hasBattery
                label: "On battery"
                description: PowerMode.refused ? "Only an administrator can change this" : (!PowerMode.charging ? "In use now. " : "") + PowerMode.say(PowerMode.onBattery)
                options: PowerMode.modes
                current: PowerMode.onBattery
                onPicked: value => PowerMode.set("battery", value)
            }
            SwitchRow {
                visible: root.hasBattery
                label: "Sleep before the battery runs out"
                checked: Config.options.battery.automaticSuspend
                onToggled: value => Config.options.battery.automaticSuspend = value
            }
        }
        Group {
            title: "Screen"
            note: dp.monitorsWriteFailed ? "The screen settings could not be saved."
                : dp.cantDim && dp.brightness < 0 ? `${dp.screens.length > 1 ? "These screens" : "This screen"} can't be dimmed from here. Use the monitor's own buttons, or turn on brightness control in its menu.` : ""
            S.TStratumBanner {
                Layout.fillWidth: true
                Layout.topMargin: shown ? 6 : 0
                Layout.bottomMargin: shown ? 8 : 0
                inset: 0
                shown: dp.screensProbed && dp.brightnessProbed && dp.screens.length === 0 && dp.brightness < 0
                tone: "accent"
                text: "Couldn't read your screens. Current display settings weren't changed."
                primaryLabel: "Try again"
                onPrimaryClicked: {
                    dp.screensProbed = false;
                    dp.brightnessProbed = false;
                    readScreens.running = true;
                    readBrightness.running = true;
                }
            }
            SettingRow {
                visible: dp.brightness >= 0
                clickable: false
                label: "Brightness"
                stacked: false
                control: Ruler {
                    fill: false
                    id: brightnessSlider
                    implicitWidth: 240
                    label: `${Math.round(brightnessSlider.value * 100)}%`
                    from: 0.01
                    to: 1
                    onMoved: {
                        dp.wantBrightness = brightnessSlider.value;
                        dp.brightness = brightnessSlider.value;
                        if (!brightnessWrite.running)
                            brightnessWrite.start();
                    }
                    Binding on value {
                        value: dp.brightness
                        when: !brightnessSlider.pressed
                    }
                }
            }
            Repeater {
                model: dp.screens
                ChoiceRow {
                    id: scaleRow
                    required property var modelData
                    readonly property bool rot: [1, 3, 5, 7].includes(modelData.transform ?? 0)
                    readonly property int logW: Math.round((rot ? modelData.height : modelData.width) / modelData.scale)
                    readonly property int logH: Math.round((rot ? modelData.width : modelData.height) / modelData.scale)
                    enabled: dp.monitorsFileOurs
                    label: dp.screens.length > 1 ? (modelData.description || modelData.name) : "Scale"
                    description: dp.monitorsFileOurs
                        ? `Looks like ${scaleRow.logW} × ${scaleRow.logH}`
                        : "Display layout is managed by another tool"
                    options: dp.scaleOptions(modelData)
                    current: {
                        const hit = scaleRow.options.find(o => Math.abs(o.value - modelData.scale) < 0.005);
                        return hit ? hit.value : modelData.scale;
                    }
                    onPicked: value => dp.setMonitor(modelData.name, { scale: value })
                }
            }
            ChoiceRow {
                suppressTopRule: dp.screens.length === 0 && dp.brightness < 0
                label: "Text size"
                description: "Make text smaller or larger across Tacit and your apps"
                options: root.textSizeOptions
                current: root.nearestTextScale()
                onPicked: value => root.setTextScale(value)
            }
            Repeater {
                model: dp.screens
                ChoiceRow {
                    id: resRow
                    required property var modelData
                    visible: (Array.isArray(modelData.modes) ? modelData.modes : (Array.isArray(modelData.availableModes) ? modelData.availableModes : [])).length > 1
                    enabled: dp.monitorsFileOurs
                    glyph: "aspect_ratio"
                    label: dp.screens.length > 1 ? `${modelData.description || modelData.name}: resolution` : "Resolution"
                    description: dp.monitorsFileOurs ? "" : "Display layout is managed by another tool"
                    // "1920x1080@60.00Hz" as Hyprland lists it: sorted with the native/preferred mode
                    // (highest pixel grid + highest refresh rate) FIRST and tagged "(recommended)".
                    // Rates of the same size that round to the same whole Hz get enough decimals to tell them apart.
                    options: {
                        const list = Array.isArray(modelData.modes) ? modelData.modes : (Array.isArray(modelData.availableModes) ? modelData.availableModes : []);
                        const all = list.filter((md, i, a) => a.indexOf(md) === i).map(md => {
                            const m = md.match(/^(\d+)x(\d+)@([\d.]+)Hz$/);
                            return { md, m, w: m ? +m[1] : 0, h: m ? +m[2] : 0, hz: m ? +m[3] : 0 };
                        });
                        all.sort((a, b) => (b.w * b.h - a.w * a.h) || (b.w - a.w) || (b.hz - a.hz));
                        return all.map(({ md, m }, idx) => {
                            if (!m)
                                return { value: md, label: md };
                            const twins = all.filter(o => o.m && o.m[1] === m[1] && o.m[2] === m[2] && Math.round(o.hz) === Math.round(+m[3]));
                            const d = [0, 1, 2, 3].find(prec => new Set(twins.map(o => o.hz.toFixed(prec))).size === twins.length) ?? 3;
                            const suffix = idx === 0 ? " (recommended)" : "";
                            return { value: `${m[1]}x${m[2]}@${m[3]}`, label: `${m[1]} × ${m[2]} · ${+(+m[3]).toFixed(d)} Hz${suffix}` };
                        });
                    }
                    current: {
                        const rate = Number(modelData.refreshRate ?? 60);
                        let best = null, bestDiff = 0.15;
                        for (const o of resRow.options) {
                            const m = String(o.value).match(/^(\d+)x(\d+)@([\d.]+)$/);
                            if (!m || +m[1] !== modelData.width || +m[2] !== modelData.height) continue;
                            const diff = Math.abs(+m[3] - rate);
                            if (diff < bestDiff) {
                                bestDiff = diff;
                                best = o.value;
                            }
                        }
                        return best ?? `${modelData.width}x${modelData.height}@${rate.toFixed(2)}`;
                    }
                    onPicked: value => dp.setMonitor(modelData.name, { mode: value })
                }
            }
            // Where each other screen sits against the first one, or mirrors it.
            Repeater {
                model: dp.screens.slice(1)
                ChoiceRow {
                    id: place
                    required property var modelData
                    readonly property var main: dp.screens[0]
                    readonly property bool mainRot: [1, 3, 5, 7].includes(place.main.transform ?? 0)
                    readonly property bool selfRot: [1, 3, 5, 7].includes(place.modelData.transform ?? 0)
                    readonly property int mainW: Math.round((place.mainRot ? place.main.height : place.main.width) / place.main.scale)
                    readonly property int mainH: Math.round((place.mainRot ? place.main.width : place.main.height) / place.main.scale)
                    readonly property int w: Math.round((place.selfRot ? place.modelData.height : place.modelData.width) / place.modelData.scale)
                    readonly property int h: Math.round((place.selfRot ? place.modelData.width : place.modelData.height) / place.modelData.scale)
                    readonly property string mainLabel: place.main.description || place.main.name
                    enabled: dp.monitorsFileOurs
                    glyph: "splitscreen_right"
                    label: `${place.modelData.description || place.modelData.name}: position`
                    description: dp.monitorsFileOurs ? "" : "Display layout is managed by another tool"
                    options: [
                        { value: "right", label: `Right of ${place.mainLabel}` }, { value: "left", label: `Left of ${place.mainLabel}` },
                        { value: "above", label: `Above ${place.mainLabel}` }, { value: "below", label: `Below ${place.mainLabel}` },
                        { value: "mirror", label: `Mirror ${place.mainLabel}` }
                    ]
                    current: place.modelData.mirrorOf === place.main.name ? "mirror"
                        : place.modelData.x >= place.main.x + place.mainW ? "right"
                        : place.modelData.x + place.w <= place.main.x ? "left"
                        : place.modelData.y + place.h <= place.main.y ? "above" : "below"
                    onPicked: value => {
                        const p = place.main;
                        const at = value === "right" ? `${p.x + place.mainW}x${p.y}`
                            : value === "left" ? `${p.x - place.w}x${p.y}`
                            : value === "above" ? `${p.x}x${p.y - place.h}`
                            : value === "below" ? `${p.x}x${p.y + place.mainH}` : "auto";
                        dp.setMonitor(place.modelData.name, { position: at, mirror: value === "mirror" ? p.name : "" });
                    }
                }
            }
        }

        Group {
            title: "Night light"
            // one choice where two switches overrode each other (on now, and on by the clock)
            ChoiceRow {
                label: "Night light"
                description: Config.options.light.night.automatic
                    ? (dp.nightOn ? `On now, until ${Config.options.light.night.to}` : `Comes on at ${Config.options.light.night.from}`)
                    : "Warmer colours, easier on the eyes in the evening"
                options: [{ value: "off", label: "Off" }, { value: "on", label: "On" }, { value: "auto", label: "By time of day" }]
                current: Config.options.light.night.automatic ? "auto" : (dp.nightOn ? "on" : "off")
                onPicked: value => {
                    Config.options.light.night.automatic = value === "auto";
                    Config.writeNow();
                    if (value !== "auto") dp.setNight(value === "on");
                    else nightCheck.restart();
                }
            }
            FieldRow {
                // set when what was typed is not a time, so the field's snap back has a reason
                property bool badTime: false
                visible: Config.options.light.night.automatic
                label: "From"
                description: badTime ? "Use 24-hour time, like 19:30" : ""
                fieldWidth: 80
                text: Config.options.light.night.from
                onCommitted: value => { const t = root.clockTime(value); badTime = !t; if (t) { Config.options.light.night.from = t; Config.writeNow(); nightCheck.restart(); } revert(); }
            }
            FieldRow {
                // set when what was typed is not a time, so the field's snap back has a reason
                property bool badTime: false
                visible: Config.options.light.night.automatic
                label: "Until"
                description: badTime ? "Use 24-hour time, like 19:30" : ""
                fieldWidth: 80
                text: Config.options.light.night.to
                onCommitted: value => { const t = root.clockTime(value); badTime = !t; if (t) { Config.options.light.night.to = t; Config.writeNow(); nightCheck.restart(); } revert(); }
            }
            SettingRow {
                clickable: false
                enabled: Config.options.light.night.automatic || dp.nightOn
                label: "Warmth"
                description: !enabled ? "Turn on Night light to adjust evening warmth"
                    : warmthSlider.value < 0.34 ? "Mild warmth" : warmthSlider.value < 0.67 ? "Balanced warmth" : "Deep amber"
                stacked: false
                control: Ruler {
                    fill: false
                    id: warmthSlider
                    enabled: Config.options.light.night.automatic || dp.nightOn
                    implicitWidth: 230
                    label: warmthSlider.value < 0.34 ? "Mild" : warmthSlider.value < 0.67 ? "Warm" : "Amber"
                    from: 0
                    to: 1
                    onMoved: Config.options.light.night.colorTemperature = Math.round((6500 - warmthSlider.value * 5300) / 100) * 100
                    Binding on value {
                        value: (6500 - Config.options.light.night.colorTemperature) / 5300
                        when: !warmthSlider.pressed
                    }
                }
            }
        }

        Advanced {
            visible: root.hasBattery
            StepperRow {
                visible: root.hasBattery
                label: "Warn when the battery falls to"
                value: Config.options.battery.low
                from: 5
                to: 50
                stepSize: 5
                suffix: "%"
                // the later steps never sit above the earlier ones: low >= critical >= suspend
                onMoved: value => {
                    Config.options.battery.low = value;
                    if (Config.options.battery.critical > value)
                        Config.options.battery.critical = value;
                    if (Config.options.battery.suspend > Config.options.battery.critical)
                        Config.options.battery.suspend = Config.options.battery.critical;
                }
            }
            StepperRow {
                visible: root.hasBattery
                label: "Warn again when it falls to"
                value: Config.options.battery.critical
                from: 1
                to: Math.min(30, Config.options.battery.low)
                suffix: "%"
                onMoved: value => {
                    Config.options.battery.critical = value;
                    if (Config.options.battery.suspend > value)
                        Config.options.battery.suspend = value;
                }
            }
            StepperRow {
                visible: root.hasBattery && Config.options.battery.automaticSuspend
                label: "Sleep when it falls to"
                value: Config.options.battery.suspend
                from: 1
                to: Math.min(20, Config.options.battery.critical)
                suffix: "%"
                onMoved: value => Config.options.battery.suspend = value
            }
        }
    }
}
